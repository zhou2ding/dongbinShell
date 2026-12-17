import Foundation

private func sshCommandsPreserveOpenSSHConfigAndKeepalive() throws {
    var connection = ConnectionProfile()
    connection.host = "lab"
    connection.jumpHosts = "admin@10.0.0.1:2222, root@[2001:db8::7]"
    connection.identityFile = "/tmp/a key"
    connection.persistentShell = true
    let validated = try connection.validated()
    let command = try validated.terminalCommand(socket: "/tmp/example/ssh")
    try expect(command.executable == "/usr/bin/ssh")
    try expect(command.arguments.contains("ServerAliveInterval=25"))
    try expect(command.arguments.contains("ServerAliveCountMax=3"))
    try expect(command.arguments.contains("TCPKeepAlive=yes"))
    try expect(command.arguments.contains("admin@10.0.0.1:2222,root@[2001:db8::7]"))
    try expect(command.arguments.contains("/tmp/a key"))
    try expect(!command.arguments.contains("Port=22"))
    try expect(command.arguments.suffix(7).prefix(4) == ["lab", "exec", "tmux", "new-session"])
    try expect(command.arguments.last?.hasPrefix("harbor-") == true)
    let channel = validated.fileChannel(socket: "/tmp/example/ssh")
    try expect(channel.arguments.suffix(3) == ["--", "lab", "sftp"])
    try expect(channel.arguments.contains("ProxyCommand=/usr/bin/false"))
}

private func forwardingDefaultsToLoopbackAndRejectsInvalidTargets() throws {
    var connection = ConnectionProfile()
    connection.kind = .tunnel
    connection.host = "host.example"
    connection.targetHost = "2001:db8::2"
    try expect(try connection.validated().terminalCommand().arguments.contains("127.0.0.1:8080:[2001:db8::2]:80"))
    connection.host = "-bad"
    try expectFailure(ConnectionError.self) { _ = try connection.validated() }
    connection.host = "lab"
    connection.jumpHosts = "a,,-bad"
    try expectFailure(ConnectionError.self) { _ = try connection.validated() }
    try expect(!validHost(":/"))
    try expect(!validHost("host\nnew-option"))
}

private func profileStoreRoundTripsAndRejectsDuplicates() throws {
    let directory = try scratchDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = ProfileStore(file: directory.appendingPathComponent("connections.json"))
    var profile = ConnectionProfile()
    profile.host = "alias"
    try expect(try store.load().isEmpty)
    try store.save([profile])
    try expect(try store.load() == [profile])
    let bad = try JSONEncoder().encode([profile, profile])
    try expectFailure(ConnectionError.self) { _ = try store.decode(bad) }
}

private func sftpListsAndTransfersPipelinedBytesWithoutOverwriting() throws {
    let directory = try scratchDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let server = LaunchCommand("/usr/libexec/sftp-server", ["-d", directory.path])
    let source = directory.appendingPathComponent("source.bin")
    let copy = directory.appendingPathComponent("copy.bin")
    let name = "测试 ' 文件.bin"
    let bytes = Data((0..<1_600_123).map { UInt8(truncatingIfNeeded: $0 ^ ($0 >> 10)) })
    try bytes.write(to: source)

    let client = try SFTP(command: server)
    let root = try client.absolutePath(".")
    let folder = remoteChild(root, "sub folder")
    try client.makeDirectory(folder)
    let original = remoteChild(folder, name)
    try client.upload(source, to: original)
    let entries = try client.list(folder)
    try expect(entries.map(\.name) == [name])
    try expect(entries.first?.size == UInt64(bytes.count))
    try client.download(original, to: copy)
    try expect(try Data(contentsOf: copy) == bytes)

    try Data([1, 2, 3]).write(to: source)
    try expectFailure(FileChannelError.self) { try client.upload(source, to: original) }
    try expect(try client.list(folder).map(\.name) == [name])
    try client.download(original, to: copy)
    try expect(try Data(contentsOf: copy) == bytes)
    let renamed = remoteChild(folder, "renamed")
    try client.rename(original, to: renamed)
    try client.remove(renamed, directory: false)
    try client.remove(folder, directory: true)
}

private func sftpEditsTextAndChecksOriginalBeforeReplacing() throws {
    let directory = try scratchDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("配置.txt")
    let original = Data([0xef, 0xbb, 0xbf]) + Data("alpha".utf8)
    try original.write(to: file)
    try FileManager.default.setAttributes([.posixPermissions: 0o640], ofItemAtPath: file.path)
    let client = try SFTP(command: LaunchCommand("/usr/libexec/sftp-server", ["-d", directory.path]))
    let initial = try client.readText(file.path)
    let saved = try client.saveText("beta", to: file.path, replacing: initial)
    try expect(Data(contentsOf: file) == Data([0xef, 0xbb, 0xbf]) + Data("beta".utf8))
    try expect(saved == client.readText(file.path))
    let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
    try expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o640)
    // A different editor changes the contents before Harbor saves its draft.
    try Data("race".utf8).write(to: file)
    try expectFailure(FileChannelError.self) { _ = try client.saveText("draft", to: file.path, replacing: saved) }
    try expect(Data(contentsOf: file) == Data("race".utf8))
    try expect(client.list(directory.path).map(\.name) == [file.lastPathComponent])
}

private func sshLoginPrompts() throws {
    try expect(PasswordStore.isLoginPrompt("root@host's password: "))
    try expect(PasswordStore.isLoginPrompt("(root@192.0.2.1) Password: "))
    try expect(PasswordStore.isLoginPrompt("(user@2001:db8::1) password:"))
    for prompt in ["(root@host) Verification code: ", "(root@host) One-time password: ",
                   "(root@host) New password: ", "Enter passphrase for key '/tmp/id': ",
                   "Password: ", "(root@host) Password: \nOTP: ", "Continue (yes/no)? "] {
        try expect(!PasswordStore.isLoginPrompt(prompt))
    }
}

private func savedPasswordsStayLocal() throws {
    let dir = try scratchDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let db = PasswordStore(file: dir.appendingPathComponent("Private/passwords.sqlite3"))
    let store = ProfileStore(file: dir.appendingPathComponent("connections.json"))
    var profile = ConnectionProfile()
    profile.host = "example.net"
    profile.username = "user"
    let secret = "  測試' $ &  "
    try expect(!db.contains(profile))
    try db.save(profile, password: secret) { try store.save([profile]) }
    let attrs = try FileManager.default.attributesOfItem(atPath: db.file.path)
    try expect((attrs[.posixPermissions] as? NSNumber)?.intValue == 0o600)
    try expect(!String(contentsOf: store.file, encoding: .utf8).contains(secret))
    try expect(db.password(id: profile.id, scope: profile.passwordScope) == secret)
    var changed = profile
    changed.host = "another.example.net"
    try expect(!db.contains(changed))
    changed = profile
    changed.username = "other"
    try expect(!db.contains(changed))
    changed = profile
    changed.port = 2222
    try expect(!db.contains(changed))
    try expectFailure(ConnectionError.self) {
        try db.save(profile, password: "replacement") { throw ConnectionError.invalid("模拟保存失败") }
    }
    try expect(db.password(id: profile.id, scope: profile.passwordScope) == secret)
    try db.save(profile, password: "updated") {}
    try expect(db.password(id: profile.id, scope: profile.passwordScope) == "updated")
    try db.save(profile, password: nil) {}
    try expect(!db.contains(profile))
}

private func scratchDirectory() throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("HarborTests-\(UUID())")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
    return dir
}

private struct CheckFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ actual: @autoclosure () throws -> Bool, line: UInt = #line) throws {
    guard try actual() else { throw CheckFailure(description: "Check failed at line \(line)") }
}

private func expectFailure<Failure: Error>(_ failure: Failure.Type, line: UInt = #line,
                                            _ operation: () throws -> Void) throws {
    do { try operation() } catch is Failure { return }
    throw CheckFailure(description: "Expected \(failure) at line \(line)")
}

private func paneSizes() throws {
    let left = Pane.connections
    try expect(left.extent(saved: nil, available: 1139) == 242)
    let width = left.extent(saved: nil, available: 1139, drag: 93)
    try expect(width == 335)
    let saved = left.preference(for: width, available: 1139)
    try expect(left.extent(saved: saved, available: 759, reserve: 223) == 251)
    try expect(left.extent(saved: saved, available: 1139, reserve: 223) == 335)
    try expect(left.extent(saved: saved, available: 1139, drag: 200) == 356)
    try expect(Pane.connectionsAboveFiles.extent(saved: 310, available: 416) == 250)
    for pane in [Pane.filesLeft, .filesRight] {
        try expect(pane.extent(saved: 280, available: 800) == 280)
        try expect(pane.extent(saved: 280, available: 508) == 223)
    }
    for pane in [Pane.columns, .rows, .gridRows, .gridTop, .gridBottom] {
        let ratio = pane.preference(for: 320, available: 800)
        try expect(pane.extent(saved: ratio, available: 500) == 200)
        try expect(pane.extent(saved: nil, available: 500) == 250)
        try expect(pane.extent(saved: .nan, available: 500) == 250)
        try expect(pane.extent(saved: ratio, available: 500, drag: -500) == pane.minimumContent)
    }
}

private func connectionOrdering() throws {
    var list = ["C", "A", "B", "D", "E"].map { name in
        var profile = ConnectionProfile()
        profile.name = name
        profile.group = name < "D" ? "A/Sub" : "B"
        return profile
    }
    let ids = list.map(\.id)
    var order = ConnectionOrder()
    try expect(order.sorted(Array(list.prefix(3))).map(\.name) == ["A", "B", "C"])
    order.place(ids[4], at: .before(ids[3]), in: list)
    order.place(ids[0], at: .before(ids[1]), in: list)
    try expect(order.ids == [ids[4], ids[3], ids[0], ids[1], ids[2]])
    order.place(ids[1], at: .after(ids[2]), in: list)
    order.place(ids[0], at: .before(ids[3]), in: list)
    list[0].name = "Zulu"
    let restored = ConnectionOrder(saved: order.ids)
    try expect(restored.sorted(Array(list.prefix(3))).map(\.name) == ["Zulu", "B", "A"])
    try expect(restored.sorted(Array(list.suffix(2))).map(\.name) == ["E", "D"])
    order.place(ids[0], at: .before(ids[1]), in: list)
    try expect(order.sorted(Array(list.prefix(3))).map(\.name) == ["B", "Zulu", "A"])
    order.place(ids[1], at: .after(ids[2]), in: list)
    try expect(order.sorted(Array(list.prefix(3))).map(\.name) == ["B", "A", "Zulu"])
    var tree = ConnectionFolders(profiles: list)
    try tree.move(ids[0], to: "B", profiles: &list)
    order.place(ids[0], at: .end, in: list)
    try expect(order.sorted(list.filter { $0.group == "B" }).map(\.name) == ["E", "D", "Zulu"])
}

private func folderOrdering() throws {
    var profiles: [ConnectionProfile] = []
    var tree = ConnectionFolders(extra: ["A/one", "A/two", "B/one", "C"])
    try tree.moveFolder("C", to: "", at: .before("A"), profiles: &profiles)
    try tree.moveFolder("A/one", to: "A", at: .after("A/two"), profiles: &profiles)
    try expect(tree.ordered == ["", "C", "A", "A/two", "A/one", "B", "B/one"])
    try tree.moveFolder("A", to: "", at: .after("B"), profiles: &profiles)
    try tree.moveFolder("B/one", to: "B", at: .before("A/one"), profiles: &profiles)
    try tree.moveFolder("", to: "", at: .after("C"), profiles: &profiles)
    try tree.rename("A", to: "D", profiles: &profiles)
    let restored = ConnectionFolders(extra: Array(tree.paths), order: tree.manualOrder)
    try expect(restored.ordered == ["C", "", "B", "B/one", "D", "D/two", "D/one"])
    tree.remove("B", profiles: &profiles)
    try tree.create(in: "", name: "AA")
    try expect(tree.ordered == ["C", "", "D", "D/two", "D/one", "AA"])

    var item = ConnectionProfile()
    item.group = "D/two"
    item.host = "test.invalid"
    profiles.append(item)
    tree.collapsed = ["C", "D/two"]
    try tree.moveFolder("D", to: "C", at: .end, profiles: &profiles)
    try expect(tree.ordered == ["C", "C/D", "C/D/two", "C/D/one", "", "AA"])
    try expect(tree.collapsed == ["C/D/two"] && profiles[0].group == "C/D/two")
    try expect(profiles[0].id == item.id && profiles[0].passwordScope == item.passwordScope)
    let original = tree
    try tree.moveFolder("C", to: "C/D/one", at: .end, profiles: &profiles)
    try tree.moveFolder("", to: "C", at: .end, profiles: &profiles)
    try expect(tree == original)
    try tree.moveFolder("C/D", to: "", at: .before("AA"), profiles: &profiles)
    try expect(tree.ordered == ["C", "", "D", "D/two", "D/one", "AA"])
    try expect(profiles == [item])
    try tree.create(in: "C", name: "D")
    let withConflict = tree
    try expectFailure(ConnectionError.self) {
        try tree.moveFolder("D", to: "C", at: .end, profiles: &profiles)
    }
    try expect(tree == withConflict && profiles == [item])
}

private func folderManagement() throws {
    let root = try scratchDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let store = ProfileStore(file: root.appendingPathComponent("connections.json"))
    var a = ConnectionProfile()
    a.host = "example"
    a.group = "dev"
    var b = ConnectionProfile()
    b.kind = .local
    b.localDirectory = root.path
    b.group = "devops"
    try store.save([a, b])
    var list = try store.load()
    var tree = ConnectionFolders(profiles: list)
    try expect(tree.paths == ["", "dev", "devops"])
    try tree.create(in: "dev", name: " 测试 ")
    try tree.create(in: "dev/测试", name: "空目录")
    try expectFailure(ConnectionError.self) { try tree.create(in: "dev", name: "测试") }
    try expectFailure(ConnectionError.self) { try tree.create(in: "dev", name: "bad/name") }
    try expectFailure(ConnectionError.self) { try tree.rename("dev", to: "devops", profiles: &list) }
    tree.collapsed.insert("dev")
    try expect(!tree.visible("dev/测试/空目录") && tree.visible("devops"))
    try tree.move(a.id, to: "dev/测试", profiles: &list)
    try expect(tree.visible("dev/测试") && list[0].passwordScope == a.passwordScope)
    tree.collapsed.insert("dev/测试")
    try tree.rename("dev", to: "开发", profiles: &list)
    try expect(tree.collapsed == ["开发/测试"] && tree.paths.contains("开发/测试/空目录"))
    try expect(list[0].group == "开发/测试" && list[1] == b)
    let export = root.appendingPathComponent("export.json")
    try store.save(list, folders: tree, to: export)
    let archive = try store.readExport(Data(contentsOf: export))
    try expect(archive.profiles == list)
    try expect(ConnectionFolders(profiles: list, extra: archive.folders).paths == tree.paths)
    tree.remove("开发", profiles: &list)
    a.group = ""
    try expect(list == [a, b] && tree.paths == ["", "devops"] && tree.collapsed.isEmpty)
    try expectFailure(ConnectionError.self) { try tree.move(b.id, to: "gone", profiles: &list) }
    tree.remove("", profiles: &list)
    try expect(list == [a, b])
}

private func localProfiles() throws {
    let root = try scratchDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let directory = root.appendingPathComponent("项目 A & B; $HOME")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    let store = ProfileStore(file: root.appendingPathComponent("connections.json"))
    var remote = ConnectionProfile()
    remote.host = "lab"
    var draft = remote
    draft.id = UUID()
    draft.kind = .local
    draft.localDirectory = directory.path
    let local = try draft.validated()
    try expect(local.title == directory.lastPathComponent && local.host.isEmpty && !local.supportsPassword)
    try expect(try local.startingDirectory() == directory.path)
    try expect(try local.terminalCommand().arguments == ["-l"])
    try store.save([remote, local])
    try FileManager.default.removeItem(at: directory)
    try expect(try store.load() == [remote, local])
    try expectFailure(ConnectionError.self) { _ = try local.startingDirectory() }
    draft.localDirectory = store.file.path
    try expectFailure(ConnectionError.self) { _ = try draft.validated().startingDirectory() }
    draft.localDirectory = "~"
    try expect(try draft.validated().startingDirectory() == FileManager.default.homeDirectoryForCurrentUser.path)
    draft.localDirectory = "relative"
    try expectFailure(ConnectionError.self) { _ = try draft.validated() }
}

private func serverInfo() throws {
    for address in ["10.0.0.1", "172.16.0.1", "172.31.255.255", "192.168.1.1", "100.64.0.1", "fd12::1"] {
        try expect(ServerAddress(address)?.isPublic == false)
    }
    for address in ["8.8.8.8", "172.15.0.1", "172.32.0.1", "2606:4700:4700::1111"] {
        try expect(ServerAddress(address)?.isPublic == true)
    }
    for address in ["127.0.0.1", "::1", "::", "0.0.0.0", "fe80::1", "169.254.169.254", "224.0.0.1",
                    "2001:db8::1", "192.0.2.3", "node", "1.1.1.1\n", "1.1.1.1\0extra"] {
        try expect(ServerAddress(address) == nil)
    }
    let linux = try ServerInfo(output: """
        login banner
        DBS-INFO-1
        os Linux
        name node-01.example
        ip 10.0.0.8
        ip ::ffff:10.0.0.8
        ip 127.0.0.1
        ip 2606:4700:4700:0:0:0:0:1111
        cpu 100 0 50 300 10 0 0 0 50 0
        MemTotal: 8000 kB
        MemFree: 100 kB
        MemAvailable: 3200 kB
        cpu 120 0 60 365 15 0 0 0 62 0
        disk\t234\t1000\t/mnt/my data
        disk\t90\t100\t/
        disk\t90\t100\t/
        DBS-END
        ip 1.1.1.1
        """)
    try expect(linux.system == "Linux" && linux.hostname == "node-01.example")
    try expect(linux.addresses.map(\.value) == ["10.0.0.8", "2606:4700:4700::1111"])
    try expect(linux.cpu == 0.3 && linux.memory?.fraction == 0.6)
    try expect(linux.disks.map(\.mount) == ["/", "/mnt/my data"])
    try expect(linux.disks.first?.usage.fraction == 0.9)
    let mac = try ServerInfo(output: "DBS-INFO-1\nos Darwin\nidle 91.5\nMemTotal: 20\nMemAvailable: 8\nDBS-END")
    try expect(mac.cpu == 0.085 && mac.memory?.usedKiB == 12)
    let partial = try ServerInfo(output: """
        DBS-INFO-1
        os Linux
        name node;bad
        cpu 5 0 1 2
        cpu 4 0 1 4
        MemTotal: 100
        MemFree: 10
        Cached: 20
        Buffers: 5
        SReclaimable: 3
        Shmem: 1
        disk\t123\t0\t/
        disk\t1\t18446744073709551615\t/data
        DBS-END
        """)
    try expect(partial.hostname == nil && partial.cpu == nil && partial.disks.isEmpty)
    try expect(partial.memory?.usedKiB == 63)
    try expectFailure(ServerProbeError.self) { _ = try ServerInfo(output: "DBS-INFO-1\nos Linux\n") }
}

private func serverProbeChannel() async throws {
    let probe = ServerProbe(host: "qa-alias", socket: "/tmp/example/ssh")
    let command = probe.channel(script: ServerProbe.snapshotScript)
    try expect(command.arguments.contains("ProxyCommand=/usr/bin/false"))
    try expect(command.arguments.contains("BatchMode=yes"))
    try expect(command.arguments.contains("ControlMaster=no"))
    try expect(command.arguments.contains("/tmp/example/ssh"))
    try expect(!ServerProbe.snapshotScript.contains("ipify") && !ServerProbe.snapshotScript.contains("curl"))
    let text = try await ServerProbe.run(LaunchCommand("/bin/echo", ["ok"]))
    try expect(text == "ok\n")
    do {
        _ = try await ServerProbe.run(LaunchCommand("/bin/sleep", ["3"]), timeout: .milliseconds(100))
        throw CheckFailure(description: "Expected timeout")
    } catch ServerProbeError.timedOut {}
    let task = Task { try await ServerProbe.run(LaunchCommand("/bin/sleep", ["3"])) }
    try await Task.sleep(for: .milliseconds(100))
    task.cancel()
    do {
        _ = try await task.value
        throw CheckFailure(description: "Expected cancellation")
    } catch is CancellationError {}
}

private func releaseComparison() throws {
    func release(_ tag: String, draft: Bool = false, preview: Bool = false) throws -> Release {
        let json = #"{"tag_name":"\#(tag)","draft":\#(draft),"prerelease":\#(preview)}"#
        return try JSONDecoder().decode(Release.self, from: Data(json.utf8))
    }
    try expect(try release("v1.0.10").compare(to: "1.0.3") == .orderedDescending)
    try expect(try release("v1.1.0").compare(to: "1.0.4") == .orderedDescending)
    try expect(try release("v1.1.0").compare(to: "1.0.5") == .orderedDescending)
    try expect(try release("v1.1.0").compare(to: "1.1.0") == .orderedSame)
    try expect(try release("v1.2.0").compare(to: "1.1.0") == .orderedDescending)
    try expect(try release("1.0.3").compare(to: "1.0.3") == .orderedSame)
    try expect(try release("v1.0.1").compare(to: "1.0.3") == .orderedAscending)
    try expect(try release("v2.0.0").compare(to: "1.10.9") == .orderedDescending)
    for invalid in try [release("v1.0.4-rc1"), release("v1..4"), release("v2.0.0", draft: true),
                        release("v2.0.0", preview: true), release("v1.0.4/other")] {
        try expectFailure(URLError.self) { _ = try invalid.compare(to: "1.0.3") }
    }
}

@main
private enum Check {
    static func main() async throws {
        try serverInfo()
        try await serverProbeChannel()
        try paneSizes()
        try folderOrdering()
        try connectionOrdering()
        try folderManagement()
        try localProfiles()
        try releaseComparison()
        try sshCommandsPreserveOpenSSHConfigAndKeepalive()
        try forwardingDefaultsToLoopbackAndRejectsInvalidTargets()
        try profileStoreRoundTripsAndRejectsDuplicates()
        try sshLoginPrompts()
        try savedPasswordsStayLocal()
        try sftpListsAndTransfersPipelinedBytesWithoutOverwriting()
        try sftpEditsTextAndChecksOriginalBeforeReplacing()
        print("PASS: server info, multiplexing options, timeout and cancellation, pane sizes, folders, local directories, release comparison, local password storage, SSH options, loopback forwarding, profiles, SFTP integrity, edit write-back, mode/BOM preservation, and conflicting edits.")
    }
}
