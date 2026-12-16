import AppKit
import RemoteCore
import SwiftTerm
import SwiftUI

@MainActor
final class HarborTerminalView: LocalProcessTerminalView {
    var paneClicked: (() -> Void)?
    var committedText: ((String) -> Void)?
    var pastedText: ((String) -> Void)?
    var forwardedKeyTime: TimeInterval?
    private var replaying = false

    override func mouseDown(with event: NSEvent) {
        paneClicked?()
        super.mouseDown(with: event)
    }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        super.insertText(string, replacementRange: replacementRange)
        guard !replaying else { return }
        if let forwardedKeyTime, NSApp.currentEvent?.type == .keyDown,
           NSApp.currentEvent?.timestamp == forwardedKeyTime { return }
        if let text = string as? String { committedText?(text) }
    }

    override func paste(_ sender: Any) {
        let text = NSPasteboard.general.string(forType: .string)
        super.paste(sender)
        if let text { pastedText?(text) }
    }

    func replay(_ event: NSEvent) {
        replaying = true
        defer { replaying = false }
        if event.type == .keyUp { keyUp(with: event) }
        else { keyDown(with: event) }
    }
}

enum TerminalLayout {
    case single, horizontal, vertical, grid

    var capacity: Int {
        switch self {
        case .single: return 1
        case .horizontal, .vertical: return 2
        case .grid: return 4
        }
    }
}

@MainActor
final class TerminalSession: ObservableObject, Identifiable, LocalProcessTerminalViewDelegate, TerminalViewDelegate {
    enum State: Equatable {
        case waiting, connecting, running, stopping, retrying(Int), finished(Int32?), stopped
        var label: String {
            switch self {
            case .waiting: return "等待启动"
            case .connecting: return "正在连接"
            case .running: return "运行中"
            case .retrying(let seconds): return "\(seconds) 秒后重连"
            case .finished(let code): return code == 0 ? "已结束" : "连接中断"
            case .stopping: return "正在断开"
            case .stopped: return "已断开"
            }
        }
        var canSend: Bool { self == .running }
    }

    let id = UUID()
    let profile: ConnectionProfile?
    let view: HarborTerminalView
    let socket: String?
    var onExit: (() -> Void)?
    @Published private(set) var state: State = .waiting {
        didSet { if oldValue.canSend && !state.canSend { onExit?() } }
    }
    @Published private(set) var currentPath: String?
    var remoteFilePath = "."
    @Published private(set) var failure: String?
    private(set) var followsDefaultFont = true

    func applyFontSize(_ points: Int, followDefault: Bool) {
        followsDefaultFont = followDefault
        if view.font.pointSize != CGFloat(points) {
            view.font = .monospacedSystemFont(ofSize: CGFloat(points), weight: .regular)
        }
    }

    private let socketDirectory: String?
    private let passwordSource: ConnectionProfile?
    private let workingDirectory: String?
    private let presetCommand: LaunchCommand?
    private let label: String
    private var monitor: Task<Void, Never>?
    private var retries = 0
    private var established = false
    private var manualStop = false

    var title: String { profile?.title ?? label }
    var isLocalShell: Bool { profile?.kind == .local || (profile == nil && presetCommand == nil) }

    func directoryToSave() -> String? {
        // Read the actual local shell cwd, even when the prompt does not emit OSC 7.
        guard isLocalShell, state.canSend, let pid = view.process?.shellPid, pid > 0 else { return nil }
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout.size(ofValue: info))
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: &info.pvi_cdir.vip_path) {
            String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
        }
        return path.hasPrefix("/") ? path : nil
    }

    var canSync: Bool {
        state.canSend && (profile?.kind == .ssh || isLocalShell)
    }

    var fileAccess: Bool {
        (profile?.kind == .ssh || profile?.kind == .sftp) && state == .running && socket != nil
    }

    init(fontSize: Int, profile: ConnectionProfile? = nil, passwordSource: ConnectionProfile? = nil, name: String = "本地终端", command: LaunchCommand? = nil, directory: String? = nil) {
        self.profile = profile
        self.passwordSource = passwordSource ?? profile
        label = name
        presetCommand = command
        workingDirectory = directory
        if let profile, [.ssh, .sftp, .tunnel].contains(profile.kind) {
            var template = Array("/tmp/harbor-XXXXXX".utf8CString)
            let result = template.withUnsafeMutableBufferPointer { buffer in
                mkdtemp(buffer.baseAddress!).map { String(cString: $0) }
            }
            socketDirectory = result
            socket = result.map { $0 + "/ssh" }
        } else {
            socketDirectory = nil
            socket = nil
        }

        view = HarborTerminalView(frame: CGRect(x: 0, y: 0, width: 800, height: 500),
                                        font: .monospacedSystemFont(ofSize: CGFloat(fontSize), weight: .regular),
                                        options: TerminalOptions(scrollback: 10_000, maximumOscBytes: 1_048_576))
        view.highlightsAllSearchMatches = true
        view.resolvesLinksAgainstShellDirectory = (profile == nil || profile?.kind == .local) && command == nil
        view.processDelegate = self
        view.terminalDelegate = self
    }

    deinit {
        if let socketDirectory { try? FileManager.default.removeItem(atPath: socketDirectory) }
    }

    func start() {
        guard state == .waiting else { return }
        launch()
    }

    private func launch() {
        monitor?.cancel()
        established = false
        manualStop = false
        failure = nil
        currentPath = nil
        do {
            var command: LaunchCommand
            if let profile {
                if [.ssh, .sftp, .tunnel].contains(profile.kind), socket == nil {
                    throw ConnectionError.invalid("无法创建 SSH 连接需要的本地套接字。")
                }
                var display = ProcessInfo.processInfo.environment["DISPLAY"]
                if profile.x11 && display?.isEmpty != false {
                    let query = Process()
                    let output = Pipe()
                    query.executableURL = URL(fileURLWithPath: "/bin/launchctl")
                    query.arguments = ["getenv", "DISPLAY"]
                    query.standardOutput = output
                    try query.run()
                    query.waitUntilExit()
                    display = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if display?.isEmpty == true { display = nil }
                }
                command = try profile.terminalCommand(socket: socket, display: display)
                if let socketDirectory, let passwordSource, try PasswordStore.local.contains(passwordSource) {
                    let helper = Bundle.main.executableURL!.deletingLastPathComponent().appendingPathComponent("SSHAskPass")
                    command = try command.withSavedPassword(for: passwordSource, helper: helper, directory: socketDirectory)
                }
            } else if let presetCommand {
                command = presetCommand
            } else {
                let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
                command = LaunchCommand(shell, ["-l"])
            }
            var env = ProcessInfo.processInfo.environment.merging(command.environment) { _, new in new }
            env["TERM"] = "xterm-256color"
            env["COLORTERM"] = "truecolor"
            env["TERM_PROGRAM"] = "dongbinShell"
            env["PATH"] = ([env["PATH"]] .compactMap { $0 } + toolSearchPath).joined(separator: ":")
            if env["LANG"]?.uppercased().contains("UTF-8") != true { env["LANG"] = "en_US.UTF-8" }
            let directory = try profile?.kind == .local ? profile?.startingDirectory() : workingDirectory
            if isLocalShell { env.removeValue(forKey: "PWD") }
            state = socket == nil ? .running : .connecting
            view.startProcess(executable: command.executable, args: command.arguments,
                              environment: env.map { "\($0.key)=\($0.value)" },
                              currentDirectory: directory ?? FileManager.default.homeDirectoryForCurrentUser.path)
            if let socket {
                monitor = Task { [weak self] in
                    while !Task.isCancelled {
                        try? await Task.sleep(for: .milliseconds(300))
                        guard let self, !Task.isCancelled else { return }
                        if FileManager.default.fileExists(atPath: socket) {
                            self.state = .running
                            self.established = true
                            self.retries = 0
                            return
                        }
                    }
                }
            }
        } catch {
            state = .finished(nil)
            failure = error.localizedDescription
        }
    }

    func stop() {
        manualStop = true
        monitor?.cancel()
        state = view.process.running ? .stopping : .stopped
        view.terminate()
    }

    func reconnect() {
        switch state {
        case .finished, .stopped, .retrying:
            retries = 0
            launch()
        default: break
        }
    }

    func focus() { view.window?.makeFirstResponder(view) }

    func userCommand(_ command: String) {
        guard state.canSend else { return }
        view.send(source: view, data: (Array(command.utf8) + [13])[...])
    }

    func sftpCommand() throws -> LaunchCommand {
        guard let profile, let socket, fileAccess else { throw FileChannelError.closed }
        return profile.fileChannel(socket: socket)
    }

    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}

    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {
        guard let directory, let url = URL(string: directory), url.scheme == "file",
              url.path.hasPrefix("/") else { return }
        currentPath = url.path
    }

    func processFailedToStart(source: TerminalView, error: LocalProcessError) {
        monitor?.cancel()
        failure = "无法启动连接。\(error.localizedDescription)"
        state = .finished(nil)
    }

    func processTerminated(source: TerminalView, exitCode: Int32?) {
        monitor?.cancel()
        if manualStop { state = .stopped; return }
        if let socket, FileManager.default.fileExists(atPath: socket) {
            _ = unlink(socket)
        }
        state = .finished(exitCode)
        guard let profile, profile.autoReconnect,
              (profile.kind == .ssh && profile.persistentShell) || profile.kind == .tunnel,
              exitCode == 255, established || retries > 0 else { return }
        retries += 1
        guard retries <= 5 else {
            failure = "自动重连已尝试 5 次。网络恢复后可以手动重连。"
            return
        }
        let delay = min(30, 1 << retries)
        state = .retrying(delay)
        monitor = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.launch()
        }
    }

    func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
        view.sizeChanged(source: source, newCols: newCols, newRows: newRows)
    }

    func setTerminalTitle(source: TerminalView, title: String) {}
    func send(source: TerminalView, data: ArraySlice<UInt8>) { view.send(source: source, data: data) }
    func scrolled(source: TerminalView, position: Double) {}
    func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
    func programStatusChanged(source: TerminalView, records: [TerminalProgramStatus]) {}
    func selectionFinished(source: TerminalView) {}
    func clipboardCopy(source: TerminalView, content: Data) {}
    func clipboardRead(source: TerminalView) -> Data? { nil }
    func kittyClipboardCapabilities(source: TerminalView) -> KittyClipboardCapabilities { [] }
    func kittyClipboardAvailableMimeTypes(source: TerminalView, location: KittyClipboardLocation) -> [String]? { nil }
    func kittyClipboardRead(source: TerminalView, location: KittyClipboardLocation, mimeType: String) -> KittyClipboardReadResult? { nil }
    func kittyClipboardWrite(source: TerminalView, location: KittyClipboardLocation, content: KittyClipboardWriteContent) -> KittyClipboardWriteResult { .unsupported }
    func kittyClipboardRequestPermission(source: TerminalView, request: KittyClipboardPermissionRequest) -> KittyClipboardPermissionResult { .deny }
    func requestOpenLink(source: TerminalView, request: TerminalLinkRequest) {
        if profile != nil && !isLocalShell {
            guard let url = URL(string: request.link), ["https", "http"].contains(url.scheme?.lowercased() ?? "") else { return }
        }
        view.requestOpenLink(source: source, request: request)
    }
}

@MainActor
final class Workspace: ObservableObject {
    weak var window: NSWindow?
    private var resetWindowFrame: NSRect?
    private var waitingForWindowedMode = false

    func didExitFullScreen(_ notification: Notification) {
        guard waitingForWindowedMode, notification.object as? NSWindow === window else { return }
        restoreWindowSize()
    }

    func restoreWindowSize() {
        guard let window, let screen = window.screen else { return }
        waitingForWindowedMode = window.styleMask.contains(.fullScreen)
        guard !waitingForWindowedMode else { return }
        let area = screen.visibleFrame
        let width = min(HarborApp.workspaceSize.width, area.width)
        let height = min(HarborApp.workspaceSize.height, area.height)
        let x = min(max(window.frame.minX, area.minX), area.maxX - width)
        let y = min(max(window.frame.maxY - height, area.minY), area.maxY - height)
        window.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
        resetWindowFrame = window.frame
    }

    static let fontRange = 9...28
    @Published var terminalFontSize: Int = {
        let saved = UserDefaults.standard.integer(forKey: "terminalFontSize")
        return Workspace.fontRange.contains(saved) ? saved : 15
    }() {
        didSet {
            UserDefaults.standard.set(terminalFontSize, forKey: "terminalFontSize")
            for session in sessions where session.followsDefaultFont {
                session.applyFontSize(terminalFontSize, followDefault: true)
            }
        }
    }

    func zoomTerminal(by delta: Int) {
        guard let session = visibleSession else { return }
        let size = Int(session.view.font.pointSize) + delta
        guard Self.fontRange.contains(size) else { return }
        session.applyFontSize(size, followDefault: size == terminalFontSize)
    }

    func resetTerminalFont() {
        visibleSession?.applyFontSize(terminalFontSize, followDefault: true)
    }

    @Published private(set) var connectionOrder = ConnectionOrder()
    @Published private(set) var folders = ConnectionFolders()
    @Published private(set) var profiles: [ConnectionProfile] = []
    @Published private(set) var sessions: [TerminalSession] = []
    @Published var selected: UUID?
    @Published private(set) var layout: TerminalLayout = .single
    @Published private var paneIDs: [UUID] = []
    @Published private(set) var syncIDs: Set<UUID> = []
    private var keyMonitor: Any?
    @Published var checkingUpdates = false
    @Published var error: String?
    @Published var edit: ConnectionProfile?
    @Published var showsHome = true {
        didSet { if showsHome && !syncIDs.isEmpty { stopSync() } }
    }
    @Published var showingFiles: Bool = UserDefaults.standard.object(forKey: "showsRemoteFiles") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showingFiles, forKey: "showsRemoteFiles") }
    }
    @Published var keepMacAwake = false {
        didSet { updatePowerAssertion() }
    }

    let store: ProfileStore
    private var powerAssertion: NSObjectProtocol?
    private var externalProcesses: [Process] = []
    private var launchHistory: [String]
    private let folderKey = "connection-folder-paths"
    private let connectionOrderKey = "connection-display-order"
    private let orderKey = "connection-folder-order"
    private let collapsedKey = "collapsed-connection-folders"
    private let workspaceKey = "last-opened-profiles"

    var active: TerminalSession? { sessions.first { $0.id == selected } }
    var visibleSession: TerminalSession? { showsHome ? nil : active }
    var recentProfiles: [ConnectionProfile] {
        var added = Set<String>()
        let ids = sessions.reversed().compactMap { $0.profile?.id.uuidString } + launchHistory
        return ids.filter { added.insert($0).inserted }.compactMap { id in
            profiles.first { $0.id.uuidString == id }
        }
    }
    var visiblePanes: [TerminalSession] {
        if layout == .single { return visibleSession.map { [$0] } ?? [] }
        return paneIDs.compactMap { id in sessions.first { $0.id == id } }
    }

    func runningTunnel(_ profile: ConnectionProfile) -> TerminalSession? {
        sessions.last { $0.profile?.id == profile.id && $0.profile?.kind == .tunnel }
    }

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        store = ProfileStore(file: base.appendingPathComponent("Harbor/connections.json"))
        launchHistory = UserDefaults.standard.stringArray(forKey: workspaceKey) ?? []
        do {
            profiles = try store.load()
            let saved = UserDefaults.standard.stringArray(forKey: connectionOrderKey) ?? []
            connectionOrder = ConnectionOrder(saved: saved.compactMap(UUID.init(uuidString:)))
            folders = ConnectionFolders(profiles: profiles,
                                        extra: UserDefaults.standard.stringArray(forKey: folderKey) ?? [],
                                        order: UserDefaults.standard.stringArray(forKey: orderKey) ?? [])
            folders.collapsed = Set(UserDefaults.standard.stringArray(forKey: collapsedKey) ?? []).intersection(folders.paths)
        } catch { self.error = error.localizedDescription }
    }

    func toggleFolder(_ path: String) {
        if !folders.collapsed.insert(path).inserted { folders.collapsed.remove(path) }
        UserDefaults.standard.set(Array(folders.collapsed), forKey: collapsedKey)
    }

    private func rememberFolders(_ next: ConnectionFolders) {
        folders = next
        UserDefaults.standard.set(Array(next.paths), forKey: folderKey)
        UserDefaults.standard.set(next.manualOrder, forKey: orderKey)
        UserDefaults.standard.set(Array(next.collapsed), forKey: collapsedKey)
    }

    func moveFolder(_ path: String, to parent: String, at position: Insertion<String>) {
        do {
            try editFolders { try $0.moveFolder(path, to: parent, at: position, profiles: &$1) }
        } catch { self.error = error.localizedDescription }
    }

    func editFolders(_ change: (inout ConnectionFolders, inout [ConnectionProfile]) throws -> Void) throws {
        var next = folders
        var list = profiles
        try change(&next, &list)
        // Moving profiles keeps their IDs and authentication scopes unchanged.
        if list != profiles {
            try store.save(list)
            profiles = list
        }
        rememberFolders(next)
    }

    func moveConnection(_ id: UUID, to path: String, at position: Insertion<UUID> = .end) {
        do {
            if profiles.first(where: { $0.id == id })?.group != path {
                try editFolders { try $0.move(id, to: path, profiles: &$1) }
            }
            connectionOrder.place(id, at: position, in: profiles)
            UserDefaults.standard.set(connectionOrder.ids.map(\.uuidString), forKey: connectionOrderKey)
        } catch { self.error = error.localizedDescription }
    }

    func update(_ draft: ConnectionProfile, password: String?) throws {
        let profile = try draft.validated()
        var list = profiles
        if let index = list.firstIndex(where: { $0.id == profile.id }) { list[index] = profile }
        else { list.append(profile) }
        try PasswordStore.local.save(profile, password: password) { try store.save(list) }
        profiles = list
        var next = folders
        next.include(profile.group)
        next.reveal(profile.group)
        rememberFolders(next)
    }

    func merge(_ archive: ProfileStore.Export) throws {
        let imported = archive.profiles
        let existing = Set(profiles.map(\.id))
        let merged = profiles + imported.filter { !existing.contains($0.id) }
        try store.save(merged)
        profiles = merged
        var next = folders
        for path in archive.folders + merged.map(\.group) { next.include(path) }
        rememberFolders(next)
    }

    func remove(_ profile: ConnectionProfile) throws {
        let list = profiles.filter { $0.id != profile.id }
        try PasswordStore.local.save(profile, password: nil) { try store.save(list) }
        rememberFolders(folders)
        profiles = list
    }

    func saveLocalDirectory(_ session: TerminalSession) {
        var draft = ConnectionProfile()
        draft.kind = .local
        draft.localDirectory = session.directoryToSave()
        edit = draft
    }

    func openLocal(directory: String? = nil) {
        add(TerminalSession(fontSize: terminalFontSize, directory: directory))
    }

    func open(_ profile: ConnectionProfile) throws {
        let profile = try profile.validated()
        switch profile.kind {
        case .tunnel:
            if let session = runningTunnel(profile) {
                switch session.state {
                case .stopped, .finished:
                    if session.profile != profile { close(session) }
                    else { select(session.id); session.reconnect(); return }
                default:
                    select(session.id)
                    session.reconnect()
                    return
                }
            }
            add(TerminalSession(fontSize: terminalFontSize, profile: profile))
        case .vnc:
            guard let url = profile.vncURL(), NSWorkspace.shared.open(url) else {
                throw ConnectionError.missingTool("无法打开 macOS 的屏幕共享。")
            }
        case .rdp, .xdmcp:
            let command = try profile.terminalCommand()
            let process = Process()
            process.executableURL = URL(fileURLWithPath: command.executable)
            process.arguments = command.arguments
            try process.run()
            externalProcesses.removeAll { !$0.isRunning }
            externalProcesses.append(process)
        default:
            add(TerminalSession(fontSize: terminalFontSize, profile: profile))
        }
    }

    func openFiles(for profile: ConnectionProfile) {
        var files = profile
        files.id = UUID()
        files.kind = .sftp
        files.name = "\(profile.title) · SFTP"
        add(TerminalSession(fontSize: terminalFontSize, profile: files, passwordSource: profile))
    }

    func openTool(_ executable: String, _ args: [String], title: String) {
        add(TerminalSession(fontSize: terminalFontSize, name: title, command: LaunchCommand(executable, args)))
    }

    private func add(_ session: TerminalSession, selectNew: Bool = true) {
        let id = session.id
        session.view.paneClicked = { [weak self] in
            guard let self, self.selected != id, self.paneIDs.contains(id) else { return }
            self.select(id)
        }
        session.view.committedText = { [weak self] text in
            self?.syncPeers(from: id).forEach { $0.view.send(txt: text) }
        }
        session.view.pastedText = { [weak self] text in
            self?.syncPeers(from: id).forEach { $0.view.pasteText(text) }
        }
        session.onExit = { [weak self] in
            guard let self, self.syncIDs.contains(id) else { return }
            self.stopSync()
        }
        sessions.append(session)
        if selectNew { select(id) }
        session.start()
        if let id = session.profile?.id, profiles.contains(where: { $0.id == id }) { saveWorkspace() }
    }

    func select(_ id: UUID) {
        if !syncIDs.isEmpty && !syncIDs.contains(id) { stopSync() }
        if layout != .single, !paneIDs.contains(id) {
            if let selected, let index = paneIDs.firstIndex(of: selected) { paneIDs[index] = id }
            else if paneIDs.count < layout.capacity { paneIDs.append(id) }
        }
        selected = id
        showsHome = false
    }

    func setLayout(_ next: TerminalLayout) {
        guard let active = visibleSession else { return }
        stopSync()
        guard next != .single else {
            layout = .single
            paneIDs = []
            return
        }
        var ids = [active.id]
        for id in paneIDs + sessions.reversed().map(\.id) where !ids.contains(id) && ids.count < next.capacity {
            ids.append(id)
        }
        while ids.count < next.capacity {
            let local = TerminalSession(fontSize: terminalFontSize)
            add(local, selectNew: false)
            ids.append(local.id)
        }
        paneIDs = ids
        layout = next
    }

    func setCompanion(_ id: UUID) {
        guard let active = visibleSession, active.id != id else { return }
        stopSync()
        paneIDs = [active.id, id]
        if layout != .vertical { layout = .horizontal }
    }

    var canToggleBroadcast: Bool {
        !syncIDs.isEmpty || (!showsHome && visiblePanes.count >= 2)
    }

    func toggleBroadcast() {
        if !syncIDs.isEmpty {
            stopSync()
        } else if canToggleBroadcast {
            startSync(Set(visiblePanes.map(\.id)))
        }
    }

    func startSync(_ selectedIDs: Set<UUID>) {
        let targets = sessions.filter { selectedIDs.contains($0.id) && $0.canSync }
        guard (2...4).contains(targets.count), targets.count == selectedIDs.count else {
            error = "命令扩散需要 2 到 4 个本地终端或已登录的 SSH 终端。可在「多终端输入」中单独选择。"
            return
        }
        stopSync()
        // Keep existing pane positions, including any unselected panes.
        if !selectedIDs.isSubset(of: paneIDs) {
            paneIDs = targets.map(\.id)
            layout = targets.count == 2 ? .horizontal : .grid
        }
        selected = selected.flatMap { selectedIDs.contains($0) ? $0 : nil } ?? targets[0].id
        showsHome = false
        syncIDs = selectedIDs
        active?.focus()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            MainActor.assumeIsolated { self?.syncKey(event) }
            return event
        }
    }

    func stopSync() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor); self.keyMonitor = nil }
        if !syncIDs.isEmpty { syncIDs.removeAll() }
    }

    private func syncPeers(from id: UUID) -> [TerminalSession] {
        guard syncIDs.contains(id), !showsHome else { return [] }
        let members = visiblePanes.filter { syncIDs.contains($0.id) && $0.canSync }
        guard members.count == syncIDs.count else { stopSync(); return [] }
        return members.filter { $0.id != id }
    }

    private func syncKey(_ event: NSEvent) {
        guard !event.modifierFlags.contains(.command),
              !(event.keyCode == 48 && event.modifierFlags.contains(.control)),
              let source = sessions.first(where: { event.window?.firstResponder === $0.view }),
              syncIDs.contains(source.id), !source.view.hasMarkedText() else { return }
        let characters = event.characters ?? ""
        let peers = syncPeers(from: source.id)
        // AppKit routes these editing keys to the first responder, even when another pane replays the event.
        let bytes: [UInt8]?
        switch event.keyCode {
        case 36, 76: bytes = [13] // Return and keypad Enter
        case 48: bytes = event.modifierFlags.contains(.shift) ? [27, 91, 90] : [9]
        case 51: bytes = [127] // Backspace
        case 53: bytes = [27] // Escape
        default:
            bytes = event.modifierFlags.contains(.control)
                && !characters.isEmpty && characters.unicodeScalars.allSatisfy { $0.value < 32 || $0.value == 127 }
                ? Array(characters.utf8) : nil
        }
        if let bytes {
            if event.type == .keyDown {
                source.view.forwardedKeyTime = event.timestamp
                peers.forEach { $0.view.send(bytes) }
            }
            return
        }
        if characters.unicodeScalars.contains(where: { (0xf700...0xf8ff).contains($0.value) }) {
            if event.type == .keyDown { source.view.forwardedKeyTime = event.timestamp }
            peers.forEach { $0.view.replay(event) }
        } else if event.type == .keyDown, (event.isARepeat || !source.view.keyboardModes.kittyFlags.isEmpty),
                  !characters.isEmpty, !event.modifierFlags.contains(.option) {
            source.view.forwardedKeyTime = event.timestamp
            peers.forEach { $0.view.send(txt: characters) }
        }
    }

    func close(_ session: TerminalSession) {
        guard let index = sessions.firstIndex(where: { $0.id == session.id }) else { return }
        if syncIDs.contains(session.id) { stopSync() }
        sessions.remove(at: index)
        session.stop()
        paneIDs.removeAll { $0 == session.id }
        if selected == session.id {
            selected = paneIDs.first ?? (sessions.isEmpty ? nil : sessions[min(index, sessions.count - 1)].id)
        }
        if paneIDs.count < 2 { layout = .single; paneIDs = [] }
        if sessions.isEmpty { showsHome = true }
        if let id = session.profile?.id, profiles.contains(where: { $0.id == id }) { saveWorkspace() }
    }

    func restore() {
        let current = Set(sessions.compactMap { $0.profile?.id.uuidString })
        for id in launchHistory where !current.contains(id) {
            guard let profile = profiles.first(where: { $0.id.uuidString == id }) else { continue }
            do { try open(profile) } catch { self.error = error.localizedDescription }
        }
    }

    func shutdown() {
        // AppKit can retain tiling metadata even after setFrame. If the user
        // hasn't moved or resized since reset, let defaultSize apply on launch.
        if let window, resetWindowFrame == window.frame, !window.frameAutosaveName.isEmpty {
            NSWindow.removeFrame(usingName: window.frameAutosaveName)
        }
        stopSync()
        sessions.forEach { $0.stop() }
        externalProcesses.filter(\.isRunning).forEach { $0.terminate() }
        if let powerAssertion { ProcessInfo.processInfo.endActivity(powerAssertion) }
    }

    private func saveWorkspace() {
        let saved = Set(profiles.map(\.id))
        let ids = sessions.compactMap { $0.profile?.id }.filter(saved.contains).map(\.uuidString)
        UserDefaults.standard.set(ids, forKey: workspaceKey)
    }

    private func updatePowerAssertion() {
        if keepMacAwake {
            powerAssertion = ProcessInfo.processInfo.beginActivity(options: [.idleSystemSleepDisabled], reason: "保持远程连接")
        } else if let powerAssertion {
            ProcessInfo.processInfo.endActivity(powerAssertion)
            self.powerAssertion = nil
        }
    }
}
