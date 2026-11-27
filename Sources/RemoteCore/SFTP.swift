import Foundation
import Darwin

public struct RemoteEntry: Identifiable, Equatable, Sendable {
    public let name: String
    public let mode: UInt32?
    public let size: UInt64?
    public let modified: Date?
    fileprivate let owner: UInt32?
    fileprivate let group: UInt32?
    public var id: String { name }
    public var isDirectory: Bool { (mode ?? 0) & 0o170000 == 0o040000 }
    public var isLink: Bool { (mode ?? 0) & 0o170000 == 0o120000 }

    public var isRegularFile: Bool { (mode ?? 0) & 0o170000 == 0o100000 }
}

public struct RemoteTextDocument: Equatable, Sendable {
    public let text: String
    fileprivate let contents: Data
    fileprivate let metadata: RemoteEntry

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.contents == rhs.contents && lhs.metadata == rhs.metadata
    }
}

public enum FileChannelError: LocalizedError {
    case closed
    case invalidPacket
    case failed(UInt32, String)
    case local(String)

    public var errorDescription: String? {
        switch self {
        case .closed: return "文件连接已关闭。请检查 SSH 连接和服务器的 SFTP 设置。"
        case .invalidPacket: return "服务器返回了无法读取的 SFTP 数据。"
        case .failed(let code, let detail):
            switch code {
            case 2: return "远程文件或目录不存在。"
            case 3: return "服务器拒绝访问此文件或目录。"
            case 8: return "服务器不支持此操作。"
            default: return detail.isEmpty ? "服务器无法完成此操作。" : detail
            }
        case .local(let detail): return detail
        }
    }
}

private struct Reader {
    var bytes: Data
    var offset = 0
    var remaining: Int { bytes.count - offset }

    mutating func take(_ count: Int) throws -> Data {
        guard count <= remaining else { throw FileChannelError.invalidPacket }
        let start = offset
        offset += count
        return bytes.subdata(in: start..<offset)
    }

    mutating func byte() throws -> UInt8 {
        guard remaining > 0 else { throw FileChannelError.invalidPacket }
        defer { offset += 1 }
        return bytes[offset]
    }

    mutating func integer<T: FixedWidthInteger>() throws -> T {
        let count = MemoryLayout<T>.size
        guard count <= remaining else { throw FileChannelError.invalidPacket }
        defer { offset += count }
        return bytes.withUnsafeBytes { T(bigEndian: $0.loadUnaligned(fromByteOffset: offset, as: T.self)) }
    }

    mutating func stringData() throws -> Data {
        let count: UInt32 = try integer()
        return try take(Int(count))
    }

    mutating func string() throws -> String {
        let bytes = try stringData()
        guard let value = String(data: bytes, encoding: .utf8) else {
            throw FileChannelError.local("远程路径含有非 UTF-8 字符。请在终端中操作这个目录。")
        }
        return value
    }

    mutating func attributes(name: String) throws -> RemoteEntry {
        let flags: UInt32 = try integer()
        let size: UInt64? = flags & 1 == 1 ? try integer() : nil
        let owner: UInt32? = flags & 2 != 0 ? try integer() : nil
        let group: UInt32? = flags & 2 != 0 ? try integer() : nil
        let mode: UInt32? = flags & 4 != 0 ? try integer() : nil
        var modified: Date?
        if flags & 8 != 0 {
            _ = try take(4)
            let timestamp: UInt32 = try integer()
            modified = Date(timeIntervalSince1970: Double(timestamp))
        }
        if flags & 0x80000000 != 0 {
            let count: UInt32 = try integer()
            guard Int(count) <= remaining / 8 else { throw FileChannelError.invalidPacket }
            for _ in 0..<count {
                _ = try stringData()
                _ = try stringData()
            }
        }
        return RemoteEntry(name: name, mode: mode, size: size, modified: modified, owner: owner, group: group)
    }
}

private extension Data {
    mutating func add<T: FixedWidthInteger>(_ value: T) {
        var be = value.bigEndian
        Swift.withUnsafeBytes(of: &be) { append(contentsOf: $0) }
    }

    mutating func addString(_ bytes: Data) {
        add(UInt32(bytes.count))
        append(bytes)
    }

    mutating func addString(_ string: String) { addString(Data(string.utf8)) }
}

public final class SFTP {
    private enum Code: UInt8 {
        case initRequest = 1, version = 2, open = 3, close = 4, read = 5, write = 6
        case lstat = 7, fstat = 8, setstat = 9, opendir = 11, readdir = 12, remove = 13, mkdir = 14, rmdir = 15
        case realpath = 16, rename = 18
        case status = 101, handle = 102, data = 103, name = 104, attrs = 105, extended = 200
    }

    private let process = Process()
    private let input: FileHandle
    private let output: FileHandle
    private var requestID: UInt32 = 0
    private var extensions = Set<String>()
    private let block = UInt32(32 * 1024)
    private let window = 32

    public init(command: LaunchCommand) throws {
        let toServer = Pipe()
        let fromServer = Pipe()
        input = toServer.fileHandleForWriting
        output = fromServer.fileHandleForReading
        guard fcntl(input.fileDescriptor, F_SETNOSIGPIPE, 1) != -1 else {
            throw FileChannelError.local("无法配置 SFTP 传输管道。")
        }
        process.executableURL = URL(fileURLWithPath: command.executable)
        process.arguments = command.arguments
        process.standardInput = toServer
        process.standardOutput = fromServer
        process.standardError = FileHandle.nullDevice
        process.environment = ProcessInfo.processInfo.environment.merging(command.environment) { _, new in new }
        try process.run()
        var payload = Data([Code.initRequest.rawValue])
        payload.add(UInt32(3))
        try writePacket(payload)
        var packet = try readPacket()
        guard try packet.byte() == Code.version.rawValue, try packet.integer() as UInt32 == 3 else {
            throw FileChannelError.invalidPacket
        }
        while packet.remaining > 0 {
            extensions.insert(try packet.string())
            _ = try packet.stringData()
        }
    }

    deinit {
        try? input.close()
        try? output.close()
        if process.isRunning { process.terminate() }
    }

    public func absolutePath(_ path: String) throws -> String {
        var body = Data()
        body.addString(path)
        var (code, packet) = try exchange(.realpath, body)
        try expect(code, .name, &packet)
        guard try packet.integer() as UInt32 == 1 else { throw FileChannelError.invalidPacket }
        return try packet.string()
    }

    public func list(_ path: String) throws -> [RemoteEntry] {
        let handle = try openHandle(.opendir, path)
        var entries: [RemoteEntry] = []
        var body = Data()
        body.addString(handle)
        while true {
            var (code, packet) = try exchange(.readdir, body)
            if code == .status {
                let status: UInt32 = try packet.integer()
                if status == 1 { break }
                throw FileChannelError.failed(status, try packet.string())
            }
            try expect(code, .name, &packet)
            let count: UInt32 = try packet.integer()
            guard Int(count) <= packet.remaining / 12 else { throw FileChannelError.invalidPacket }
            for _ in 0..<count {
                let name = try packet.string()
                _ = try packet.stringData()
                let entry = try packet.attributes(name: name)
                if name != ".", name != "..", !name.contains("/"), !name.isEmpty { entries.append(entry) }
            }
        }
        try closeHandle(handle)
        return entries.sorted {
            if $0.isDirectory != $1.isDirectory { return $0.isDirectory }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    public func makeDirectory(_ path: String) throws {
        var body = Data()
        body.addString(path)
        body.add(UInt32(0))
        try status(.mkdir, body)
    }

    public func remove(_ path: String, directory: Bool) throws {
        var body = Data()
        body.addString(path)
        try status(directory ? .rmdir : .remove, body)
    }

    public func rename(_ old: String, to new: String, replace: Bool = false) throws {
        var body = Data()
        if replace {
            guard extensions.contains("posix-rename@openssh.com") else {
                throw FileChannelError.local("服务器不支持原子替换。请将文件另存为新文件。")
            }
            body.addString("posix-rename@openssh.com")
        }
        body.addString(old)
        body.addString(new)
        try status(replace ? .extended : .rename, body)
    }

    public func download(_ path: String, to destination: URL, maximumBytes: UInt64? = nil,
                         progress: (UInt64, UInt64) -> Void = { _, _ in }) throws {
        let handle = try openHandle(.open, path, flags: 1)
        var stat = Data()
        stat.addString(handle)
        var (code, attrs) = try exchange(.fstat, stat)
        try expect(code, .attrs, &attrs)
        guard let size = try attrs.attributes(name: path).size else {
            throw FileChannelError.local("服务器没有返回文件大小。")
        }
        if let maximumBytes, size > maximumBytes {
            throw FileChannelError.local("内置编辑器支持 2 MB 以内的 UTF-8 文件。")
        }
        let partial = destination.deletingLastPathComponent().appendingPathComponent(".harbor-\(UUID().uuidString)")
        guard FileManager.default.createFile(atPath: partial.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
            throw FileChannelError.local("无法在选定目录创建下载文件。")
        }
        defer { if FileManager.default.fileExists(atPath: partial.path) { try? FileManager.default.removeItem(at: partial) } }
        let file = try FileHandle(forWritingTo: partial)
        defer { try? file.close() }
        var pending: [UInt32: (offset: UInt64, count: UInt32)] = [:]
        var next: UInt64 = 0
        var written: UInt64 = 0

        func ask(_ offset: UInt64, _ count: UInt32) throws {
            var body = Data()
            body.addString(handle)
            body.add(offset)
            body.add(count)
            let id = try send(.read, body)
            pending[id] = (offset, count)
        }

        while next < size || !pending.isEmpty {
            while next < size && pending.count < window {
                let count = UInt32(min(UInt64(block), size - next))
                try ask(next, count)
                next += UInt64(count)
            }
            var (response, id, packet) = try receive()
            guard let request = pending.removeValue(forKey: id) else { throw FileChannelError.invalidPacket }
            try expect(response, .data, &packet)
            let data = try packet.stringData()
            guard !data.isEmpty, data.count <= Int(request.count) else { throw FileChannelError.invalidPacket }
            try file.seek(toOffset: request.offset)
            try file.write(contentsOf: data)
            written += UInt64(data.count)
            if data.count < Int(request.count) {
                try ask(request.offset + UInt64(data.count), request.count - UInt32(data.count))
            }
            progress(written, size)
        }
        try closeHandle(handle)
        try file.close()
        if Darwin.rename(partial.path, destination.path) != 0 {
            throw FileChannelError.local("无法保存下载文件：\(String(cString: strerror(errno)))")
        }
        progress(size, size)
    }

    public func upload(_ source: URL, to destination: String, progress: (UInt64, UInt64) -> Void = { _, _ in }) throws {
        try uploadFile(source, to: destination, beforeReplace: nil, progress: progress)
    }

    public func readText(_ path: String) throws -> RemoteTextDocument {
        let metadata = try attributes(at: path)
        guard metadata.isRegularFile else { throw FileChannelError.local("只能编辑普通文件。") }
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("harbor-read-\(UUID())")
        defer { try? FileManager.default.removeItem(at: temporary) }
        try download(path, to: temporary, maximumBytes: 2_000_000)
        let bytes = try Data(contentsOf: temporary)
        guard metadata == (try attributes(at: path)) else { throw editConflict() }
        guard !bytes.contains(0), let text = String(data: bytes, encoding: .utf8) else {
            throw FileChannelError.local("此文件无法作为 UTF-8 文本编辑。")
        }
        return RemoteTextDocument(text: text, contents: bytes, metadata: metadata)
    }

    public func saveText(_ text: String, to path: String, replacing original: RemoteTextDocument) throws -> RemoteTextDocument {
        guard extensions.contains("posix-rename@openssh.com") else {
            throw FileChannelError.local("服务器不支持原子替换。请下载副本，或上传为新文件。")
        }
        guard let mode = original.metadata.mode, let owner = original.metadata.owner,
              let group = original.metadata.group, mode & 0o7000 == 0 else {
            throw FileChannelError.local("无法保留原文件的所有权或特殊权限。请上传为新文件。")
        }
        var data = Data(text.utf8)
        let bom = Data([0xef, 0xbb, 0xbf])
        if original.contents.starts(with: bom), !data.starts(with: bom) {
            data.insert(contentsOf: bom, at: 0)
        }
        guard data.count <= 2_000_000, !data.contains(0) else {
            throw FileChannelError.local("内置编辑器支持 2 MB 以内的 UTF-8 文件。")
        }
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("harbor-write-\(UUID())")
        defer { try? FileManager.default.removeItem(at: temporary) }
        guard FileManager.default.createFile(atPath: temporary.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
            throw FileChannelError.local("无法创建用于保存的本地临时文件。")
        }

        var metadata = original.metadata
        try uploadFile(temporary, to: path, beforeReplace: { partial in
            let staging = try self.attributes(at: partial)
            var body = Data()
            body.addString(partial)
            let sameOwner = staging.owner == owner && staging.group == group
            body.add(UInt32(sameOwner ? 4 : 6))
            if !sameOwner { body.add(owner); body.add(group) }
            body.add(mode & 0o777)
            try self.status(.setstat, body)
            let written = try self.attributes(at: partial)
            metadata = RemoteEntry(name: path, mode: written.mode, size: written.size, modified: written.modified,
                                   owner: written.owner, group: written.group)
            guard try self.readText(path) == original else { throw self.editConflict() }
        }, progress: { _, _ in })
        return RemoteTextDocument(text: text, contents: data, metadata: metadata)
    }

    private func attributes(at path: String) throws -> RemoteEntry {
        var body = Data()
        body.addString(path)
        var (code, packet) = try exchange(.lstat, body)
        try expect(code, .attrs, &packet)
        return try packet.attributes(name: path)
    }

    private func editConflict() -> FileChannelError {
        .local("远程文件已被修改。你的编辑仍在窗口里，请另存或重新打开远程文件。")
    }

    private func uploadFile(_ source: URL, to destination: String, beforeReplace: ((String) throws -> Void)?,
                            progress: (UInt64, UInt64) -> Void) throws {
        let file = try FileHandle(forReadingFrom: source)
        defer { try? file.close() }
        let size = try file.seekToEnd()
        try file.seek(toOffset: 0)
        let directory = remoteParent(destination)
        let partial = remoteChild(directory, ".harbor-\(UUID().uuidString)")
        let handle = try openHandle(.open, partial, flags: 0x2a, permissions: 0o600)
        var pending: [UInt32: Int] = [:]
        var sent: UInt64 = 0
        var confirmed: UInt64 = 0
        do {
            while sent < size || !pending.isEmpty {
                while sent < size && pending.count < window {
                    let count = Int(min(UInt64(block), size - sent))
                    guard let chunk = try file.read(upToCount: count), !chunk.isEmpty else {
                        throw FileChannelError.local("上传期间本地文件发生了变化。")
                    }
                    var body = Data()
                    body.addString(handle)
                    body.add(sent)
                    body.addString(chunk)
                    pending[try send(.write, body)] = chunk.count
                    sent += UInt64(chunk.count)
                }
                var (response, id, packet) = try receive()
                guard let count = pending.removeValue(forKey: id) else { throw FileChannelError.invalidPacket }
                try checkStatus(response, &packet)
                confirmed += UInt64(count)
                progress(confirmed, size)
            }
            try closeHandle(handle)
            try beforeReplace?(partial)
            try rename(partial, to: destination, replace: beforeReplace != nil)
            progress(size, size)
        } catch {
            // Drain pipelined replies before sending cleanup requests.
            for _ in pending {
                if (try? receive()) == nil { break }
            }
            try? closeHandle(handle)
            try? remove(partial, directory: false)
            throw error
        }
    }

    private func openHandle(_ code: Code, _ path: String, flags: UInt32? = nil, permissions: UInt32? = nil) throws -> Data {
        var body = Data()
        body.addString(path)
        if let flags {
            body.add(flags)
            body.add(UInt32(permissions == nil ? 0 : 4))
            if let permissions { body.add(permissions) }
        }
        var (response, packet) = try exchange(code, body)
        try expect(response, .handle, &packet)
        return try packet.stringData()
    }

    private func closeHandle(_ handle: Data) throws {
        var body = Data()
        body.addString(handle)
        try status(.close, body)
    }

    private func status(_ code: Code, _ body: Data) throws {
        var (response, packet) = try exchange(code, body)
        try checkStatus(response, &packet)
    }

    private func checkStatus(_ response: Code, _ packet: inout Reader) throws {
        guard response == .status else { throw FileChannelError.invalidPacket }
        let status: UInt32 = try packet.integer()
        if status != 0 { throw FileChannelError.failed(status, try packet.string()) }
    }

    private func expect(_ response: Code, _ expected: Code, _ packet: inout Reader) throws {
        if response == expected { return }
        if response == .status { try checkStatus(response, &packet) }
        throw FileChannelError.invalidPacket
    }

    private func exchange(_ code: Code, _ body: Data) throws -> (Code, Reader) {
        let id = try send(code, body)
        let (response, receivedID, packet) = try receive()
        guard id == receivedID else { throw FileChannelError.invalidPacket }
        return (response, packet)
    }

    private func send(_ code: Code, _ body: Data) throws -> UInt32 {
        requestID &+= 1
        var message = Data([code.rawValue])
        message.add(requestID)
        message.append(body)
        try writePacket(message)
        return requestID
    }

    private func receive() throws -> (Code, UInt32, Reader) {
        var packet = try readPacket()
        guard let code = Code(rawValue: try packet.byte()) else { throw FileChannelError.invalidPacket }
        let id: UInt32 = try packet.integer()
        return (code, id, packet)
    }

    private func readPacket() throws -> Reader {
        var size = Reader(bytes: try readExactly(4))
        let length: UInt32 = try size.integer()
        guard (1...1_048_576).contains(length) else { throw FileChannelError.invalidPacket }
        return Reader(bytes: try readExactly(Int(length)))
    }

    private func readExactly(_ count: Int) throws -> Data {
        var data = Data()
        while data.count < count {
            guard let chunk = try output.read(upToCount: count - data.count), !chunk.isEmpty else {
                throw FileChannelError.closed
            }
            data.append(chunk)
        }
        return data
    }

    private func writePacket(_ payload: Data) throws {
        var message = Data()
        message.add(UInt32(payload.count))
        message.append(payload)
        try input.write(contentsOf: message)
    }
}

public func remoteChild(_ directory: String, _ name: String) -> String {
    directory == "/" ? "/" + name : directory + "/" + name
}

public func remoteParent(_ path: String) -> String {
    guard let slash = path.lastIndex(of: "/"), slash != path.startIndex else { return "/" }
    return String(path[..<slash])
}
