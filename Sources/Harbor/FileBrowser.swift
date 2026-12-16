import AppKit
import RemoteCore
import SwiftUI

struct FileBrowser: View {
    @Environment(\.interfaceSize) private var interfaceSize
    @CurrentPalette private var palette
    @ObservedObject var session: TerminalSession
    @ViewState private var path = "."
    @ViewState private var address = "."
    @ViewState private var entries: [RemoteEntry] = []
    @AppStorage("followTerminalDirectory") private var follow = false
    @ViewState private var selection: String?
    @ViewState private var pendingPath: String?
    @ViewState private var showHidden = false
    @ViewState private var busy = false
    @ViewState private var progress: Double?
    @ViewState private var action = ""
    @ViewState private var error: String?
    @ViewState private var named: NameChange?
    @ViewState private var remove: RemoteEntry?

    @ViewState private var editing: EditTarget?

    private struct EditTarget: Identifiable {
        let path: String
        var id: String { path }
    }

    struct NameChange: Identifiable {
        let id = UUID()
        let entry: RemoteEntry?
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: "folder").foregroundStyle(palette.accent).accessibilityHidden(true)
                Text("远程文件").fontWeight(.semibold)
                Spacer()
                Text("SFTP").font(interfaceSize.detail.weight(.medium).monospaced())
                    .foregroundStyle(palette.muted)
                Menu {
                    Toggle("显示隐藏文件", isOn: $showHidden)
                } label: {
                    Image(systemName: "ellipsis").foregroundStyle(palette.muted)
                        .accessibilityLabel("文件显示选项")
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }
            .font(interfaceSize.body)
            .padding(.horizontal, 10).frame(height: 32)

            HStack(spacing: 2) {
                fileAction("上一级", icon: "arrow.up") { browse(remoteParent(path)) }
                    .disabled(path == "/" || path == ".")
                fileAction("主目录", icon: "house") { browse(".") }
                fileAction("刷新", icon: "arrow.clockwise") { browse(path) }
                Spacer(minLength: 3)
                fileAction("新建目录", icon: "folder.badge.plus") { named = NameChange(entry: nil) }
                fileAction("上传文件", icon: "arrow.up.to.line", action: chooseUpload)
                fileAction("下载所选文件", icon: "arrow.down.to.line") {
                    if let entry = selectedFile { chooseDownload(entry) }
                }
                .disabled(selectedFile == nil)
                fileAction("编辑所选文件", icon: "pencil") {
                    if let entry = selectedFile { editing = EditTarget(path: remoteChild(path, entry.name)) }
                }
                .disabled(selectedFile?.isRegularFile != true)
            }
            .padding(.horizontal, 9).padding(.bottom, 5)
            .disabled(busy || !session.fileAccess)
            TextField("远程路径", text: $address,
                      prompt: Text("远程路径").foregroundStyle(palette.muted))
                .textFieldStyle(.plain)
                .font(interfaceSize.label.monospaced())
                .padding(.horizontal, 7).frame(height: interfaceSize.rowHeight - 2)
                .background(palette.rail, in: RoundedRectangle(cornerRadius: 4))
                .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(palette.border) }
                .padding(.horizontal, 10).padding(.bottom, 8)
                .disabled(busy || !session.fileAccess)
                .help(address)
                .onSubmit { browse(address) }

            Rectangle().fill(palette.border).frame(height: 1)
            HStack {
                Text("名称")
                Spacer()
                Text("大小")
            }
            .font(interfaceSize.detail.weight(.semibold))
            .foregroundStyle(palette.muted)
            .padding(.horizontal, 11).frame(height: interfaceSize.rowHeight - 5)
            .background(palette.rail)
            Rectangle().fill(palette.border).frame(height: 1)
            if !session.fileAccess {
                VStack(alignment: .leading, spacing: 5) {
                    if session.state == .connecting || session.state == .waiting {
                        Text("等待 SSH 登录")
                        Text("连接建立后会自动读取目录。").foregroundStyle(palette.muted)
                    } else {
                        Text("SSH 已断开")
                        Text("重新连接后可继续浏览。").foregroundStyle(palette.muted)
                    }
                }
                .font(interfaceSize.label).padding(11)
                Spacer()
            } else if visibleEntries.isEmpty && !busy && error == nil {
                Text("目录为空。").font(interfaceSize.label)
                    .foregroundStyle(palette.muted).padding(11)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(visibleEntries) { entry in row(entry) }
                    }
                    .padding(.horizontal, 5).padding(.vertical, 4)
                }
                .frame(maxHeight: .infinity)
            }
            if let error {
                Label(error, systemImage: "exclamationmark.circle")
                    .font(interfaceSize.label).foregroundStyle(palette.error)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 10).padding(.vertical, 6).textSelection(.enabled)
            }
            Rectangle().fill(palette.border).frame(height: 1)
            HStack(spacing: 6) {
                if busy {
                    if let progress {
                        ProgressView(value: progress).frame(width: 47)
                    } else {
                        ProgressView().controlSize(.small)
                    }
                    Text(action)
                } else {
                    Text("\(visibleEntries.count) 项").monospacedDigit()
                }
                Spacer(minLength: 2)
                if session.profile?.kind == .ssh {
                    Toggle("跟随终端", isOn: $follow)
                        .toggleStyle(.checkbox)
                        .controlSize(.small)
                        .help("远程 shell 报告工作目录时跟随")
                }
            }
            .font(interfaceSize.detail).foregroundStyle(palette.muted)
            .padding(.horizontal, 10).frame(height: interfaceSize.rowHeight - 2)
        }
        .background(palette.sidebar)
        .onAppear {
            if session.fileAccess { browse(follow ? session.currentPath ?? session.remoteFilePath : session.remoteFilePath) }
        }
        .onChange(of: session.fileAccess) { _, ready in
            if ready && !busy { browse(follow ? session.currentPath ?? path : path) }
        }
        .onChange(of: session.currentPath) { _, new in
            if follow, session.fileAccess, let new, new != path { followDirectory(new) }
        }
        .onChange(of: follow) { _, enabled in
            if enabled, session.fileAccess, let new = session.currentPath, new != path { followDirectory(new) }
            if !enabled { pendingPath = nil }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard !busy, session.fileAccess, !urls.isEmpty, urls.allSatisfy(\.isFileURL) else { return false }
            upload(urls)
            return true
        }
        .sheet(item: $editing, onDismiss: { if session.fileAccess { browse(path) } }) { item in
            RemoteFileEditor(session: session, path: item.path)
        }
        .sheet(item: $named) { change in
            NameDialog(initial: change.entry?.name ?? "", title: change.entry == nil ? "新建目录" : "重命名") { name in
                let folder = path
                perform("正在更新目录") { sftp in
                    if let entry = change.entry {
                        if entry.name != name { try sftp.rename(remoteChild(folder, entry.name), to: remoteChild(folder, name)) }
                    } else { try sftp.makeDirectory(remoteChild(folder, name)) }
                    return try sftp.list(folder)
                } complete: { entries = $0 }
            }
        }
        .confirmationDialog("删除远程项目“\(remove?.name ?? "")”？",
                            isPresented: Binding(get: { remove != nil }, set: { if !$0 { remove = nil } }),
                            presenting: remove) { entry in
            Button("删除远程项目", role: .destructive) {
                let folder = path
                perform("正在删除") { sftp in
                    try sftp.remove(remoteChild(folder, entry.name), directory: entry.isDirectory)
                    return try sftp.list(folder)
                } complete: { entries = $0 }
            }
        } message: { _ in Text("删除后无法在 dongbinShell 中撤销。只能删除空目录。") }
    }

    private var visibleEntries: [RemoteEntry] {
        showHidden ? entries : entries.filter { !$0.name.hasPrefix(".") }
    }

    private var selectedFile: RemoteEntry? {
        visibleEntries.first { $0.name == selection && !$0.isDirectory }
    }

    private func fileAction(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(interfaceSize.label.weight(.medium))
                .foregroundStyle(palette.text)
                .frame(width: 24, height: 24)
        }
        .buttonStyle(WorkbenchButtonStyle())
        .help(title).accessibilityLabel(title)
    }

    private func row(_ entry: RemoteEntry) -> some View {
        let selected = selection == entry.name
        return Button {
            if entry.isDirectory { browse(remoteChild(path, entry.name)) }
            else { selection = entry.name }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: entry.isDirectory ? "folder.fill" : entry.isLink ? "link" : "doc")
                    .frame(width: 15)
                    .foregroundStyle(entry.isDirectory ? palette.folder : palette.muted)
                    .accessibilityHidden(true)
                Text(entry.name).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 3)
                if !entry.isDirectory, let size = entry.size, size <= UInt64(Int64.max) {
                    Text(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file))
                        .font(interfaceSize.detail.monospacedDigit()).foregroundStyle(palette.muted)
                }
            }
            .font(interfaceSize.label).padding(.horizontal, 6).frame(height: interfaceSize.rowHeight - 2)
        }
        .buttonStyle(WorkbenchButtonStyle(selected: selected))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(entry.name)
        .disabled(busy || !session.fileAccess)
        .simultaneousGesture(TapGesture(count: 2).onEnded {
            if entry.isRegularFile, !busy, session.fileAccess {
                editing = EditTarget(path: remoteChild(path, entry.name))
            }
        })
        .contextMenu {
            if entry.isDirectory || entry.isLink {
                Button("打开目录") { browse(remoteChild(path, entry.name)) }
            }
            if !entry.isDirectory { Button("下载…") { chooseDownload(entry) } }
            if entry.isRegularFile {
                Button("编辑远程文件…") { editing = EditTarget(path: remoteChild(path, entry.name)) }
                Button("用本机编辑器打开副本…") { openInEditor(entry) }
            }
            Button("复制远程路径") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(remoteChild(path, entry.name), forType: .string)
            }
            Button("重命名…") { named = NameChange(entry: entry) }
            Button("删除…", role: .destructive) { remove = entry }
        }
    }

    private func followDirectory(_ target: String) {
        if busy { pendingPath = target }
        else { browse(target) }
    }

    private func browse(_ target: String) {
        guard !target.isEmpty else { return }
        perform("正在读取目录") { sftp in
            let remote = try sftp.absolutePath(target)
            return (remote, try sftp.list(remote))
        } complete: { result in
            if path != result.0 { selection = nil }
            path = result.0
            session.remoteFilePath = path
            address = path
            entries = result.1
        }
    }

    private func chooseUpload() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { upload(panel.urls) }
    }

    private func upload(_ sources: [URL]) {
        let folder = path
        perform("正在上传") { sftp, report in
            for source in sources {
                let info = try source.resourceValues(forKeys: [.isRegularFileKey])
                guard info.isRegularFile == true else { throw FileChannelError.local("请选择文件。上传暂不支持目录。") }
                try sftp.upload(source, to: remoteChild(folder, source.lastPathComponent), progress: report)
            }
            return try sftp.list(folder)
        } complete: { entries = $0 }
    }

    private func chooseDownload(_ entry: RemoteEntry) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = entry.name
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let remote = remoteChild(path, entry.name)
        perform("正在下载") { sftp, report in
            try sftp.download(remote, to: url, progress: report)
        } complete: { _ in }
    }

    private func openInEditor(_ entry: RemoteEntry) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = entry.name
        panel.message = "保存为本地副本后打开。"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let remote = remoteChild(path, entry.name)
        perform("正在下载") { sftp, report in
            try sftp.download(remote, to: url, progress: report)
        } complete: { _ in
            if !NSWorkspace.shared.open(url) { error = "找不到能打开此文件的应用。" }
        }
    }

    private func perform<T: Sendable>(
        _ message: String,
        work: @escaping @Sendable (SFTP) throws -> T,
        complete: @escaping (T) -> Void
    ) {
        perform(message, work: { sftp, _ in try work(sftp) }, complete: complete)
    }

    private func perform<T: Sendable>(
        _ message: String,
        work: @escaping @Sendable (SFTP, (UInt64, UInt64) -> Void) throws -> T,
        complete: @escaping (T) -> Void
    ) {
        guard !busy else { return }
        let command: LaunchCommand
        do { command = try session.sftpCommand() } catch { self.error = error.localizedDescription; return }
        busy = true
        action = message
        progress = nil
        error = nil
        Task {
            defer {
                busy = false
                progress = nil
                if let target = pendingPath {
                    pendingPath = nil
                    if follow, session.fileAccess, target != path { browse(target) }
                }
            }
            do {
                let operation = Task.detached(priority: .userInitiated) {
                    let sftp = try SFTP(command: command)
                    var previous: UInt64 = 0
                    return try work(sftp) { count, total in
                        guard total > 0 else { return }
                        let bucket = min(100, UInt64(Double(count) / Double(total) * 100))
                        if bucket != previous {
                            previous = bucket
                            Task { @MainActor in progress = Double(bucket) / 100 }
                        }
                    }
                }
                complete(try await operation.value)
            } catch { self.error = error.localizedDescription }
        }
    }
}

private struct NameDialog: View {
    @Environment(\.interfaceSize) private var interfaceSize
    @Environment(\.dismiss) private var dismiss
    @ViewState var initial: String
    let title: String
    let complete: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(interfaceSize.body.weight(.semibold))
            TextField("名称", text: $initial)
            HStack {
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("保存") { complete(initial); dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(initial.isEmpty || [".", ".."].contains(initial) || initial.contains("/") || initial.contains("\0"))
            }
        }
        .padding(20)
        .frame(width: 330)
    }
}
