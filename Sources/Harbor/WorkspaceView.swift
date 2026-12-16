import AppKit
import RemoteCore
import SwiftUI
import SwiftTerm
import UniformTypeIdentifiers

struct WorkspaceView: View {
    @ObservedObject var workspace: Workspace
    @Binding var appearance: AppearancePreference
    @Environment(\.openWindow) private var openWindow
    @AppStorage("showsConnectionSidebar") private var showingSidebar = true
    @AppStorage("remoteFilesOnRight") private var filesOnRight = false
    @ViewState private var showingSend = false
    @ViewState private var showingTools = false
    @ViewState private var showingSplit = false
    @ViewState private var showingSettings = false
    @ViewState private var deleteProfile: ConnectionProfile?

    private var sshSession: TerminalSession? {
        guard let session = workspace.visibleSession, session.profile?.kind == .ssh else { return nil }
        return session
    }

    var body: some View {
        VStack(spacing: 0) {
            toolBar
            Rectangle().fill(Surface.border).frame(height: 1)
            HSplitView {
                if showingSidebar {
                    leftDock.frame(minWidth: 242, idealWidth: 264, maxWidth: 356)
                } else if !filesOnRight && workspace.showingFiles, let session = sshSession {
                    fileDock(session).frame(minWidth: 222, idealWidth: 265, maxWidth: 406)
                }
                workArea.frame(minWidth: 285, maxWidth: .infinity, maxHeight: .infinity)
                    .layoutPriority(1)
                if filesOnRight && workspace.showingFiles, let session = sshSession {
                    fileDock(session)
                        .frame(minWidth: 222, idealWidth: 288, maxWidth: 440)
                }
            }
        }
        .background(TabShortcuts(workspace: workspace))
        .background(Surface.terminal)
        .foregroundStyle(Surface.text)
        .tint(Surface.accent)
        .sheet(item: $workspace.edit) { profile in
            ConnectionForm(draft: profile, workspace: workspace)
        }
        .sheet(isPresented: $showingSend) { BroadcastForm(workspace: workspace) }
        .sheet(isPresented: $showingTools) { ToolsForm(workspace: workspace) }
        .alert("操作失败", isPresented: Binding(get: { workspace.error != nil }, set: { if !$0 { workspace.error = nil } })) {
            Button("关闭") { workspace.error = nil }
        } message: { Text(workspace.error ?? "") }
        .confirmationDialog("移除“\(deleteProfile?.title ?? "")”的连接设置？",
                            isPresented: Binding(get: { deleteProfile != nil }, set: { if !$0 { deleteProfile = nil } }),
                            presenting: deleteProfile) { profile in
            Button("移除连接", role: .destructive) {
                perform { try workspace.remove(profile) }
                deleteProfile = nil
            }
        } message: { _ in Text("正在运行的终端会继续运行。") }
    }

    private var toolBar: some View {
        HStack(spacing: 4) {
            ToolButton(title: "新建连接", icon: "bolt.horizontal.circle", active: true) {
                workspace.edit = ConnectionProfile()
            }
            ToolButton(title: "本地终端", icon: "terminal") { workspace.openLocal() }
            toolbarRule
            ToolButton(title: "连接树", icon: "sidebar.left", active: showingSidebar) { showingSidebar.toggle() }
            ToolButton(title: "远程文件", icon: "folder", active: workspace.showingFiles && sshSession != nil) {
                workspace.showingFiles.toggle()
            }
            .disabled(sshSession == nil)
            toolbarRule
            ToolButton(title: "分屏", icon: "rectangle.split.2x1", active: workspace.layout != .single) {
                showingSplit.toggle()
            }
            .disabled(workspace.visibleSession == nil)
            .popover(isPresented: $showingSplit, arrowEdge: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    splitOption("左右分屏", icon: "rectangle.split.2x1") { workspace.setLayout(.horizontal) }
                    splitOption("上下分屏", icon: "rectangle.split.1x2") { workspace.setLayout(.vertical) }
                    splitOption("四分屏", icon: "rectangle.split.2x2") { workspace.setLayout(.grid) }
                    if workspace.sessions.count > 2 {
                        Divider()
                        ForEach(workspace.sessions.filter { $0.id != workspace.selected }) { session in
                            splitOption(session.title, icon: session.profile?.kind.icon ?? "terminal") {
                                workspace.setCompanion(session.id)
                            }
                        }
                    }
                    Divider()
                    splitOption("取消分屏", icon: "rectangle") { workspace.setLayout(.single) }
                        .disabled(workspace.layout == .single)
                }
                .padding(8)
                .frame(width: 185, alignment: .leading)
            }
            ToolButton(title: workspace.syncIDs.isEmpty ? "多终端输入" : "停止同步",
                       icon: "keyboard", active: !workspace.syncIDs.isEmpty) {
                if workspace.syncIDs.isEmpty { showingSend = true }
                else { workspace.stopSync() }
            }
            .disabled(workspace.sessions.isEmpty)
            ToolButton(title: "SSH 隧道", icon: "point.3.connected.trianglepath.dotted") {
                openWindow(id: "tunnels")
            }
            ToolButton(title: "网络诊断", icon: "waveform.path") { showingTools = true }
            Spacer(minLength: 6)
            ToolButton(title: "设置", icon: "gearshape") { showingSettings.toggle() }
                .popover(isPresented: $showingSettings, arrowEdge: .top) {
                    settingsPanel
                }
        }
        .padding(.horizontal, 10)
        .frame(height: 52)
        .background(Surface.toolbar)
    }

    private func splitOption(_ title: String, icon: String, perform: @escaping () -> Void) -> some View {
        Button {
            perform()
            showingSplit = false
        } label: {
            Label(title, systemImage: icon)
                .lineLimit(1)
                .padding(.horizontal, 7)
                .frame(maxWidth: .infinity, alignment: .leading).frame(height: 25)
        }
        .buttonStyle(WorkbenchButtonStyle())
    }

    private var settingsPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("外观", selection: $appearance) {
                ForEach(AppearancePreference.allCases) { style in Text(style.title).tag(style) }
            }
            .pickerStyle(.segmented)
            Divider()
            Toggle("打开 SSH 时显示远程文件", isOn: $workspace.showingFiles)
            Picker("远程文件位置", selection: $filesOnRight) {
                Text("左侧").tag(false)
                Text("右侧").tag(true)
            }
            Toggle("防止空闲睡眠", isOn: $workspace.keepMacAwake)
            Divider()
            HStack {
                Button("导入连接…") { showingSettings = false; importProfiles() }
                Button("导出连接…") { showingSettings = false; exportProfiles() }
                    .disabled(workspace.profiles.isEmpty && workspace.folders.paths.count == 1)
            }
            Button(workspace.checkingUpdates ? "正在检查更新…" : "检查更新…") {
                showingSettings = false
                workspace.checkForUpdates()
            }
            .disabled(workspace.checkingUpdates)
            Button("恢复上次连接") { showingSettings = false; workspace.restore() }
        }
        .padding(14)
        .frame(width: 251, alignment: .leading)
    }

    private var toolbarRule: some View {
        Rectangle().fill(Surface.border).frame(width: 1, height: 25).padding(.horizontal, 4)
            .accessibilityHidden(true)
    }

    @ViewBuilder private var leftDock: some View {
        if !filesOnRight && workspace.showingFiles, let session = sshSession {
            VSplitView {
                connections.frame(minHeight: 220, idealHeight: 228, maxHeight: 350)
                fileDock(session).frame(minHeight: 166, maxHeight: .infinity)
                    .layoutPriority(1)
            }
            .background(Surface.sidebar)
        } else {
            connections
        }
    }

    private var connections: some View {
        ConnectionsDock(workspace: workspace) { deleteProfile = $0 }
    }

    private func fileDock(_ session: TerminalSession) -> some View {
        FileBrowser(session: session)
            .id(session.id)
    }

    private var workArea: some View {
        VStack(spacing: 0) {
            tabBar
            Rectangle().fill(Surface.border).frame(height: 1)
            if !workspace.syncIDs.isEmpty {
                HStack(spacing: 8) {
                    Label("正在同步输入到 \(workspace.syncIDs.count) 个终端", systemImage: "keyboard")
                        .font(.system(size: 11, weight: .semibold))
                    Spacer()
                    Button("停止同步") { workspace.stopSync() }.buttonStyle(.borderless)
                }
                .padding(.horizontal, 10).frame(height: 29)
                .foregroundStyle(Surface.folder).background(Surface.toolbar)
            }
            let terminals = workspace.visiblePanes
            if workspace.showsHome || terminals.isEmpty {
                WorkspaceHome(workspace: workspace)
            } else if workspace.layout == .grid && terminals.count > 2 {
                VSplitView {
                    terminalRow(Array(terminals.prefix(2)))
                    terminalRow(Array(terminals.dropFirst(2)))
                }
            } else if workspace.layout == .vertical && terminals.count == 2 {
                VSplitView {
                    ForEach(terminals) { pane($0) }
                }
            } else {
                terminalRow(terminals)
            }
        }
    }

    private var tabBar: some View {
        HStack(spacing: 5) {
            Button { workspace.showsHome = true } label: {
                Label("首页", systemImage: "square.grid.2x2")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(workspace.showsHome ? Surface.accent : Surface.muted)
                    .padding(.horizontal, 10).frame(height: 27)
            }
            .buttonStyle(WorkbenchButtonStyle(selected: workspace.showsHome))
            .accessibilityAddTraits(workspace.showsHome ? .isSelected : [])

            Rectangle().fill(Surface.border).frame(width: 1, height: 17).padding(.horizontal, 2)
                .accessibilityHidden(true)
            ScrollViewReader { reader in
                ScrollView(.horizontal) {
                    HStack(spacing: 4) {
                        ForEach(workspace.sessions) { session in
                            SessionTab(session: session, workspace: workspace, selected: session.id == workspace.visibleSession?.id,
                                       select: { workspace.select(session.id) }, close: { workspace.close(session) })
                                .id(session.id)
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .onChange(of: workspace.visibleSession?.id) { _, id in
                    if let id { reader.scrollTo(id) }
                }
            }
            Button { workspace.openLocal() } label: {
                Image(systemName: "plus").foregroundStyle(Surface.muted)
                    .font(.system(size: 12, weight: .semibold)).frame(width: 27, height: 27)
            }
            .buttonStyle(WorkbenchButtonStyle())
            .help("新建本地终端")
            .accessibilityLabel("新建本地终端")
        }
        .padding(.horizontal, 8)
        .frame(height: 38)
        .background(Surface.rail)
    }

    @ViewBuilder
    private func terminalRow(_ terminals: [TerminalSession]) -> some View {
        if terminals.count > 1 { HSplitView { ForEach(terminals) { pane($0) } } }
        else if let terminal = terminals.first { pane(terminal) }
    }

    private func pane(_ session: TerminalSession) -> some View {
        TerminalPane(session: session, focused: session.id == workspace.selected, split: workspace.layout != .single,
                     select: { workspace.select(session.id); session.focus() })
            .id(session.id)
            .frame(minWidth: 130, maxWidth: .infinity, minHeight: 94, maxHeight: .infinity)
    }

    private func perform(_ operation: () throws -> Void) {
        do { try operation() } catch { workspace.error = error.localizedDescription }
    }

    private func importProfiles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        perform {
            let imported = try workspace.store.readExport(Data(contentsOf: url))
            try workspace.merge(imported)
        }
    }

    private func exportProfiles() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "dongbinShell Connections.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        perform { try workspace.store.save(workspace.profiles, folders: workspace.folders, to: url) }
    }
}

private struct ToolButton: View {
    let title: String
    let icon: String
    var active = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ToolLabel(title: title, icon: icon, active: active)
        }
        .buttonStyle(WorkbenchButtonStyle(selected: active))
        .help(title)
    }
}

private struct ToolLabel: View {
    let title: String
    let icon: String
    var active = false

    var body: some View {
        VStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(active ? Surface.accent : Surface.text)
            Text(title).font(.system(size: 11, weight: .medium))
                .foregroundStyle(active ? Surface.text : Surface.muted)
        }
        .frame(minWidth: 63, minHeight: 42)
        .padding(.horizontal, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
    }
}

private struct ConnectionsDock: View {
    @ObservedObject var workspace: Workspace
    let onRemove: (ConnectionProfile) -> Void
    @ViewState private var search = ""
    @ViewState private var folderAction: FolderAction?
    @ViewState private var deleting: String?
    @ViewState private var bounds: [String: CGRect] = [:]
    @GestureState private var drag: (title: String, point: CGPoint)?

    private func destination(at point: CGPoint) -> String? {
        bounds.first { $0.value.contains(point) }?.key
    }

    private func moveGesture(_ profile: ConnectionProfile) -> some Gesture {
        DragGesture(minimumDistance: 5, coordinateSpace: .named("folderTree"))
            .updating($drag) { event, state, _ in state = (profile.title, event.location) }
            .onEnded { event in
                if let path = destination(at: event.location), path != profile.group {
                    workspace.moveConnection(profile.id, to: path)
                }
            }
    }

    var body: some View {
        let results = grouped
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: "rectangle.connected.to.line.below")
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(Surface.accent)
                Text("连接").font(.system(size: 12, weight: .semibold))
                Spacer()
                Button { startFolderAction(.create("")) } label: {
                    Image(systemName: "folder.badge.plus").foregroundStyle(Surface.muted)
                        .font(.system(size: 13, weight: .medium)).frame(width: 23, height: 24)
                }
                .buttonStyle(WorkbenchButtonStyle())
                .help("新建文件夹").accessibilityLabel("新建文件夹")
                Button { workspace.edit = ConnectionProfile() } label: {
                    Image(systemName: "plus").foregroundStyle(Surface.muted)
                        .font(.system(size: 12, weight: .medium)).frame(width: 23, height: 24)
                }
                .buttonStyle(WorkbenchButtonStyle())
                .help("新建连接").accessibilityLabel("新建连接")
            }
            .padding(.leading, 12).padding(.trailing, 8).frame(height: 36)

            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").foregroundStyle(Surface.muted).accessibilityHidden(true)
                TextField("搜索连接", text: $search, prompt: Text("搜索连接").foregroundStyle(Surface.muted))
                    .textFieldStyle(.plain)
                if !search.isEmpty {
                    Button { search = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Surface.muted)
                    }
                    .buttonStyle(.plain).accessibilityLabel("清空搜索")
                }
            }
            .font(.system(size: 11))
            .padding(.horizontal, 8).frame(height: 27)
            .background(Surface.rail, in: RoundedRectangle(cornerRadius: 5))
            .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(Surface.border) }
            .padding(.horizontal, 10).padding(.bottom, 9)

            Rectangle().fill(Surface.border).frame(height: 1)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(results.names, id: \.self) { path in
                        let expanded = !search.isEmpty || !workspace.folders.collapsed.contains(path)
                        let indent = CGFloat(min(8, max(0, path.split(separator: "/").count - 1))) * 12
                        FolderHeader(path: path, expanded: expanded, searching: !search.isEmpty,
                                     workspace: workspace, edit: startFolderAction, remove: { deleting = path },
                                     targeted: drag.flatMap { destination(at: $0.point) } == path)
                            .padding(.leading, indent)
                        if expanded {
                            ForEach(results.items[path, default: []]) { profile in
                                profileRow(profile)
                                    .highPriorityGesture(moveGesture(profile))
                                    .padding(.leading, indent + 25)
                            }
                        }
                    }
                    if results.names.isEmpty {
                        Text(search.isEmpty ? "还没有保存的连接。" : "没有匹配的连接。")
                            .font(.system(size: 11)).foregroundStyle(Surface.muted)
                            .padding(.horizontal, 11).padding(.vertical, 6)
                    }
                }
                .padding(.horizontal, 7).padding(.vertical, 5)
            }
            .coordinateSpace(name: "folderTree")
            .onPreferenceChange(FolderBounds.self) { bounds = $0 }
            .overlay(alignment: .topLeading) {
                if let drag {
                    Text(drag.title).font(.caption).lineLimit(1)
                        .padding(5).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 4))
                        .offset(x: drag.point.x + 8, y: drag.point.y + 8)
                        .allowsHitTesting(false)
                }
            }
            .frame(maxHeight: .infinity)
            Rectangle().fill(Surface.border).frame(height: 1)
            HStack {
                Text("\(workspace.profiles.count) 个已保存连接")
                Spacer(minLength: 6)
                Button { workspace.restore() } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .frame(width: 24, height: 20)
                }
                .buttonStyle(WorkbenchButtonStyle())
                .help("恢复上次连接").accessibilityLabel("恢复上次连接")
            }
            .font(.system(size: 10))
            .foregroundStyle(Surface.muted).padding(.horizontal, 11).frame(height: 25)
        }
        .background(Surface.sidebar)
        .sheet(item: $folderAction) { action in
            FolderForm(action: action, workspace: workspace)
        }
        .confirmationDialog("删除文件夹“\(deleting ?? "")”？",
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { path in
            Button("删除文件夹", role: .destructive) {
                do { try workspace.editFolders { $0.remove(path, profiles: &$1) } }
                catch { workspace.error = error.localizedDescription }
                deleting = nil
            }
        } message: { _ in
            Text("此文件夹及其子文件夹将被移除，所有连接都会移回「已保存的连接」。本地磁盘上的目录和文件不受影响。")
        }
    }

    private func startFolderAction(_ action: FolderAction) {
        search = ""
        folderAction = action
    }

    private var grouped: (names: [String], items: [String: [ConnectionProfile]]) {
        let result = workspace.profiles.filter {
            search.isEmpty || [$0.title, $0.endpoint, $0.group].contains { $0.localizedCaseInsensitiveContains(search) }
        }
        .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        let items = Dictionary(grouping: result, by: \.group)
        let folders = workspace.folders
        if search.isEmpty { return (folders.ordered.filter(folders.visible), items) }
        var matches = Set<String>()
        for path in folders.paths where items[path] != nil || path.localizedCaseInsensitiveContains(search)
            || (path.isEmpty && ConnectionFolders.defaultName.localizedCaseInsensitiveContains(search)) {
            var ancestor = path
            repeat {
                matches.insert(ancestor)
                ancestor = ConnectionFolders.parent(ancestor)
            } while !ancestor.isEmpty
        }
        return (folders.ordered.filter(matches.contains), items)
    }

    private func profileRow(_ profile: ConnectionProfile) -> some View {
        let isCurrent = workspace.visibleSession?.profile?.id == profile.id
        return Button {
            if profile.kind != .local, let running = workspace.sessions.first(where: { $0.profile?.id == profile.id }) { workspace.select(running.id) }
            else { open(profile) }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: profile.kind.icon).frame(width: 16)
                    .foregroundStyle(isCurrent ? Surface.accent : Surface.muted)
                    .accessibilityHidden(true)
                Text(profile.title).lineLimit(1)
                Spacer(minLength: 2)
                Text(profile.kind.title)
                    .font(.system(size: 10)).foregroundStyle(Surface.muted)
                    .lineLimit(1)
            }
            .padding(.horizontal, 7).frame(height: 25)
            .font(.system(size: 11, weight: isCurrent ? .semibold : .regular))
        }
        .buttonStyle(WorkbenchButtonStyle(selected: isCurrent))
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .help(profile.endpoint)
        .contextMenu {
            Button("在新标签中打开") { open(profile) }
            if profile.kind == .ssh {
                Button("用相同设置打开 SFTP") {
                    workspace.openFiles(for: profile)
                }
            }
            Menu("移到文件夹") {
                ForEach(workspace.folders.ordered, id: \.self) { path in
                    Button(path.isEmpty ? ConnectionFolders.defaultName : path) {
                        workspace.moveConnection(profile.id, to: path)
                    }
                    .disabled(profile.group == path)
                }
            }
            Button("编辑连接…") { workspace.edit = profile }
            Button("复制连接…") {
                var copy = profile
                copy.id = UUID()
                workspace.edit = copy
            }
            Divider()
            Button("移除连接…", role: .destructive) { onRemove(profile) }
        }
    }

    private func open(_ profile: ConnectionProfile) {
        do { try workspace.open(profile) } catch { workspace.error = error.localizedDescription }
    }
}

private struct WorkspaceHome: View {
    @ObservedObject var workspace: Workspace
    @ViewState private var address = ""
    @ViewState private var error: String?
    @FocusState private var addressFocused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("工作区")
                    .font(.system(size: 29, weight: .semibold))
                    .padding(.bottom, 24)
                Text("快速连接").font(.system(size: 13, weight: .semibold)).padding(.bottom, 8)
                HStack(spacing: 9) {
                    HStack(spacing: 8) {
                        Image(systemName: "terminal").foregroundStyle(Surface.accent).accessibilityHidden(true)
                        TextField("SSH 地址", text: $address, prompt: Text("user@host 或 SSH 别名").foregroundStyle(Surface.muted))
                            .font(.system(size: 13, design: .monospaced))
                            .textFieldStyle(.plain)
                            .focused($addressFocused)
                            .onSubmit(connect)
                    }
                    .padding(.horizontal, 11).frame(height: 37)
                    .background(Surface.sidebar, in: RoundedRectangle(cornerRadius: 6))
                    .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(Surface.border) }
                    Button("连接", action: connect).buttonStyle(.borderedProminent)
                        .tint(Surface.accent)
                        .controlSize(.large)
                        .disabled(address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if let error {
                    Text(error).font(.callout).foregroundStyle(Surface.error).padding(.top, 9)
                }
                HStack(spacing: 17) {
                    Button { workspace.openLocal() } label: { Label("打开本地终端", systemImage: "terminal") }
                    Button { workspace.edit = ConnectionProfile() } label: { Label("新建连接…", systemImage: "plus.circle") }
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Surface.accent)
                .buttonStyle(.plain)
                .padding(.top, 15).padding(.bottom, 31)

                if !workspace.recentProfiles.isEmpty {
                    Text("最近连接").font(.system(size: 13, weight: .semibold)).padding(.bottom, 9)
                    Rectangle().fill(Surface.border).frame(height: 1)
                    ForEach(workspace.recentProfiles.prefix(6)) { profile in
                        Button {
                            do { try workspace.open(profile) } catch { self.error = error.localizedDescription }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: profile.kind.icon).foregroundStyle(Surface.accent).frame(width: 18)
                                Text(profile.title).lineLimit(1)
                                Spacer(minLength: 4)
                                Text(profile.endpoint).font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(Surface.muted).lineLimit(1).truncationMode(.middle)
                                Image(systemName: "arrow.up.right").foregroundStyle(Surface.muted)
                            }
                            .padding(.horizontal, 5).frame(height: 31).font(.system(size: 12))
                        }
                        .buttonStyle(WorkbenchButtonStyle())
                    }
                }
            }
            .frame(maxWidth: 524, alignment: .leading)
            .padding(.horizontal, 32).padding(.vertical, 50)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .background(Surface.terminal)
        .onAppear { addressFocused = true }
    }

    private func connect() {
        let input = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return }
        do {
            var profile = ConnectionProfile()
            if validHost(input) { profile.host = input }
            else {
                let url = input.hasPrefix("ssh://") ? input : "ssh://" + input
                guard let parts = URLComponents(string: url), let host = parts.host, !host.isEmpty,
                      parts.scheme == "ssh", parts.password == nil, parts.path.isEmpty,
                      parts.query == nil, parts.fragment == nil else {
                    throw ConnectionError.invalid("请输入主机名、SSH 别名或 user@host:port。")
                }
                profile.host = host
                profile.username = parts.user ?? ""
                profile.port = parts.port
            }
            try workspace.open(profile)
            address = ""
            error = nil
        } catch { self.error = error.localizedDescription }
    }
}

private struct SessionTab: View {
    @ObservedObject var session: TerminalSession
    let workspace: Workspace
    let selected: Bool
    let select: () -> Void
    let close: () -> Void

    var body: some View {
        HStack(spacing: 1) {
            Button(action: select) {
                HStack(spacing: 6) {
                    Image(systemName: session.profile?.kind.icon ?? "terminal")
                        .font(.system(size: 11))
                        .foregroundStyle(selected ? Surface.accent : Surface.muted)
                        .accessibilityHidden(true)
                    Text(session.title).font(.system(size: 11, weight: selected ? .semibold : .medium))
                        .lineLimit(1).truncationMode(.middle)
                }
                .padding(.leading, 8).padding(.trailing, 3).frame(height: 27)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityValue(session.statusLabel)
            Button(action: close) {
                Image(systemName: "xmark").foregroundStyle(Surface.muted)
                    .font(.system(size: 8, weight: .semibold)).frame(width: 22, height: 22)
            }
            .buttonStyle(WorkbenchButtonStyle())
            .accessibilityLabel("关闭 \(session.title)")
        }
        .padding(.trailing, 2)
        .frame(maxWidth: 174)
        .background(selected ? Surface.accent.opacity(0.14) : Surface.toolbar, in: RoundedRectangle(cornerRadius: 5))
        .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(selected ? Surface.accent.opacity(0.38) : Surface.border) }
        .contextMenu {
            if session.isLocalShell && session.state.canSend {
                Button("保存当前目录为本地终端…") { workspace.saveLocalDirectory(session) }
                Divider()
            }
            Button("断开") { session.stop() }
            Button("重新连接") { session.reconnect() }
            Button("关闭标签", action: close)
        }
        .help(session.title)
    }
}

private struct TerminalPane: View {
    @ObservedObject var session: TerminalSession
    let focused: Bool
    let split: Bool
    let select: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            if split {
                HStack {
                    Button(action: select) {
                        Label(session.title, systemImage: session.profile?.kind.icon ?? "terminal")
                            .font(.system(size: 11, weight: .semibold)).lineLimit(1)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(focused ? .isSelected : [])
                    Spacer()
                }
                .padding(.horizontal, 11).frame(height: 25)
                .foregroundStyle(focused ? Surface.accent : Surface.muted)
                .background(Surface.sidebar)
                Rectangle().fill(Surface.border).frame(height: 1)
            }
            if let message = session.failure {
                Label(message, systemImage: "exclamationmark.circle")
                    .font(.callout)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(9)
                    .foregroundStyle(Surface.error).background(Surface.sidebar)
            }
            if session.profile?.kind == .sftp, session.fileAccess {
                FileBrowser(session: session)
            } else {
                TerminalRepresentable(view: session.view, focused: focused)
                    .padding(.top, 8).padding(.horizontal, 9)
            }
            Rectangle().fill(Surface.border).frame(height: 1)
            HStack(spacing: 7) {
                Circle().fill(session.state.canSend ? Surface.accent : Surface.muted)
                    .frame(width: 6, height: 6).accessibilityHidden(true)
                Text(session.statusLabel)
                if let profile = session.profile {
                    Rectangle().fill(Surface.border).frame(width: 1, height: 10).accessibilityHidden(true)
                    Text(profile.endpoint).font(.system(size: 10, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                    if [ConnectionKind.ssh, .tunnel].contains(profile.kind), profile.keepAlive > 0 {
                        Text("保活 \(profile.keepAlive) 秒").lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                if !session.state.canSend {
                    Button("重新连接") { session.reconnect() }
                        .buttonStyle(.borderless)
                        .disabled(session.state == .connecting || session.state == .waiting || session.state == .stopping)
                }
            }
            .font(.system(size: 10))
            .foregroundStyle(Surface.muted)
            .padding(.horizontal, 11).frame(height: 25)
            .background(Surface.rail)
        }
        .background(Surface.terminal)
    }
}

private extension TerminalSession {
    var statusLabel: String {
        if state == .running, let profile, [.ssh, .sftp, .tunnel].contains(profile.kind) { return "已连接" }
        return state.label
    }
}

private struct TerminalRepresentable: NSViewRepresentable {
    let view: LocalProcessTerminalView
    let focused: Bool
    @Environment(\.colorScheme) private var colorScheme

    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        if view.superview != nil { view.removeFromSuperview() }
        container.addSubview(view)
        view.frame = container.bounds
        view.autoresizingMask = [.width, .height]
        return container
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if context.coordinator.colorScheme != colorScheme {
            context.coordinator.colorScheme = colorScheme
            applyAppearance()
        }
        if focused && !context.coordinator.focused {
            DispatchQueue.main.async { if view.superview == nsView { view.window?.makeFirstResponder(view) } }
        }
        context.coordinator.focused = focused
    }

    private func applyAppearance() {
        let dark = colorScheme == .dark
        let colors: [UInt32] = dark
            ? [0x1d2730, 0xf07d82, 0x84d4a1, 0xe4c685, 0x82b9ed, 0xc9a7eb, 0x73cbd2, 0xd2dce4,
               0x8899a8, 0xffa0a0, 0xa0ebae, 0xf5da9e, 0xa5cfff, 0xe2c2ff, 0x9ce6e5, 0xf1f6fa]
            : [0x202e38, 0xa43035, 0x1c663b, 0x74520d, 0x215e99, 0x683d91, 0x006570, 0x465965,
               0x506572, 0xac4044, 0x227142, 0x7b570b, 0x2868a5, 0x754b9b, 0x086b77, 0x536879]
        view.nativeBackgroundColor = Surface.terminalBackground(dark: dark)
        view.nativeForegroundColor = Surface.terminalForeground(dark: dark)
        view.selectedTextBackgroundColor = Surface.rgb(dark ? 0x3d667a : 0xc5e5ea)
        view.selectedTextForegroundColor = Surface.terminalForeground(dark: dark)
        view.caretColor = Surface.rgb(dark ? 0x8cd1cf : 0x136663)
        view.installColors(colors.map { hex in
            SwiftTerm.Color(red: UInt16((hex >> 16) & 255) * 257,
                            green: UInt16((hex >> 8) & 255) * 257,
                            blue: UInt16(hex & 255) * 257)
        })
        view.updateColorScheme(dark ? .dark : .light)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var focused = false
        var colorScheme: ColorScheme?
    }
}
