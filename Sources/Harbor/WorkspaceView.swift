import AppKit
import RemoteCore
import SwiftUI
import SwiftTerm
import UniformTypeIdentifiers

struct WorkspaceView: View {
    @CurrentPalette private var palette
    @ObservedObject var workspace: Workspace
    @Binding var appearance: AppearancePreference
    @Binding var skin: ShellSkin
    @Binding var interfaceSize: InterfaceSize
    @Environment(\.openWindow) private var openWindow
    @AppStorage("showsConnectionSidebar") private var showingSidebar = true
    @AppStorage("remoteFilesOnRight") private var filesOnRight = false
    private static let paneSizesKey = "workspacePaneSizes"
    @ViewState private var sizes = UserDefaults.standard.dictionary(forKey: WorkspaceView.paneSizesKey) as? [String: Double] ?? [:]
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
            Rectangle().fill(palette.border).frame(height: 1)
            let files = workspace.showingFiles ? sshSession : nil
            WorkspaceSplit(pane: .connections, sizes: $sizes, visible: showingSidebar,
                           reserve: filesOnRight && files != nil ? 223 : 0) {
                leftDock
            } content: {
                WorkspaceSplit(pane: filesOnRight ? .filesRight : .filesLeft, sizes: $sizes,
                               visible: files != nil && (filesOnRight || !showingSidebar)) {
                    if let files { fileDock(files) }
                } content: {
                    workArea
                }
            }
        }
        .onChange(of: sizes) { _, next in
            if next.isEmpty { UserDefaults.standard.removeObject(forKey: Self.paneSizesKey) }
            else { UserDefaults.standard.set(next, forKey: Self.paneSizesKey) }
        }
        .background(TabShortcuts(workspace: workspace))
        .background(palette.terminal)
        .foregroundStyle(palette.text)
        .tint(palette.accent)
        .sheet(item: $workspace.edit) { profile in
            ConnectionForm(draft: profile, workspace: workspace)
        }
        .sheet(isPresented: $showingSend, onDismiss: {
            if !workspace.syncIDs.isEmpty { workspace.active?.focus() }
        }) { BroadcastForm(workspace: workspace) }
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
            ToolButton(title: "本地终端", icon: "terminal", tint: palette.jade) { workspace.openLocal() }
            toolbarRule
            ToolButton(title: "连接树", icon: "sidebar.left", active: showingSidebar) { showingSidebar.toggle() }
            ToolButton(title: "远程文件", icon: "folder", active: workspace.showingFiles && sshSession != nil, tint: palette.folder) {
                workspace.showingFiles.toggle()
            }
            .disabled(sshSession == nil)
            toolbarRule
            ToolButton(title: "分屏", icon: "rectangle.split.2x1", active: workspace.layout != .single, tint: palette.iris) {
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
            ToolButton(title: workspace.syncIDs.isEmpty ? "命令扩散" : "停止扩散",
                       icon: "antenna.radiowaves.left.and.right", active: !workspace.syncIDs.isEmpty,
                       tint: palette.rose, action: workspace.toggleBroadcast)
                .disabled(!workspace.canToggleBroadcast)
                .help(workspace.syncIDs.isEmpty ? "同步当前分屏中的所有终端（⌘⇧I）" : "停止命令扩散（⌘⇧I）")
            ToolButton(title: "多终端输入", icon: "keyboard", tint: palette.rose) { showingSend = true }
                .disabled(workspace.sessions.isEmpty || !workspace.syncIDs.isEmpty)
            ToolButton(title: "SSH 隧道", icon: "point.3.connected.trianglepath.dotted", tint: palette.iris) {
                openWindow(id: "tunnels")
            }
            ToolButton(title: "网络诊断", icon: "waveform.path", tint: palette.rose) { showingTools = true }
            Spacer(minLength: 6)
            ToolButton(title: "设置", icon: "gearshape", tint: palette.muted) { showingSettings.toggle() }
                .popover(isPresented: $showingSettings, arrowEdge: .top) {
                    settingsPanel
                }
        }
        .padding(.horizontal, 10)
        .frame(height: interfaceSize.rowHeight + 26)
        .background(palette.toolbarWash).background(palette.toolbar)
    }

    private func splitOption(_ title: String, icon: String, perform: @escaping () -> Void) -> some View {
        Button {
            perform()
            showingSplit = false
        } label: {
            Label(title, systemImage: icon)
                .lineLimit(1)
                .padding(.horizontal, 7)
                .frame(maxWidth: .infinity, alignment: .leading).frame(height: interfaceSize.rowHeight - 2)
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
            SkinPicker(selection: $skin)
            Divider()
            Picker("界面字号", selection: $interfaceSize) {
                ForEach(InterfaceSize.allCases, id: \.self) { size in Text(size.title).tag(size) }
            }
            .pickerStyle(.segmented)
            Stepper(value: $workspace.terminalFontSize, in: Workspace.fontRange) {
                HStack {
                    Text("终端默认字号")
                    Spacer()
                    Text("\(workspace.terminalFontSize) pt").monospacedDigit()
                }
            }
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
            HStack {
                Button("恢复上次连接") { showingSettings = false; workspace.restore() }
                Button("恢复默认尺寸") {
                    showingSettings = false
                    sizes.removeAll()
                    workspace.restoreWindowSize()
                }
                .help("恢复主窗口、连接栏、远程文件和终端分屏的默认尺寸，保留字号")
            }
        }
        .padding(14)
        .frame(width: 320, alignment: .leading)
    }

    private var toolbarRule: some View {
        Rectangle().fill(palette.border).frame(width: 1, height: 25).padding(.horizontal, 4)
            .accessibilityHidden(true)
    }

    @ViewBuilder private var leftDock: some View {
        if !filesOnRight && workspace.showingFiles, let session = sshSession {
            WorkspaceSplit(pane: .connectionsAboveFiles, sizes: $sizes) {
                connections
            } content: {
                fileDock(session)
            }
            .background(palette.sidebar)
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
            Rectangle().fill(palette.border).frame(height: 1)
            if !workspace.syncIDs.isEmpty {
                HStack(spacing: 8) {
                    Label("命令扩散中 · \(workspace.syncIDs.count) 个终端", systemImage: "antenna.radiowaves.left.and.right")
                        .font(interfaceSize.label.weight(.semibold))
                        .lineLimit(1)
                    Spacer()
                    Button("停止扩散") { workspace.stopSync() }.buttonStyle(.borderless).fixedSize()
                }
                .padding(.horizontal, 10).frame(height: 29)
                .foregroundStyle(palette.folder).background(palette.toolbar)
            }
            let terminals = workspace.visiblePanes
            if workspace.showsHome || terminals.isEmpty {
                WorkspaceHome(workspace: workspace)
            } else if workspace.layout == .grid && terminals.count > 2 {
                WorkspaceSplit(pane: .gridRows, sizes: $sizes) {
                    terminalRow(Array(terminals.prefix(2)), split: .gridTop)
                } content: {
                    terminalRow(Array(terminals.dropFirst(2)), split: .gridBottom)
                }
            } else if workspace.layout == .vertical && terminals.count == 2 {
                WorkspaceSplit(pane: .rows, sizes: $sizes) {
                    pane(terminals[0])
                } content: {
                    pane(terminals[1])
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
                    .font(interfaceSize.body.weight(.semibold))
                    .foregroundStyle(workspace.showsHome ? palette.accent : palette.muted)
                    .padding(.horizontal, 10).frame(height: interfaceSize.rowHeight)
            }
            .buttonStyle(WorkbenchButtonStyle(selected: workspace.showsHome))
            .accessibilityAddTraits(workspace.showsHome ? .isSelected : [])

            Rectangle().fill(palette.border).frame(width: 1, height: 17).padding(.horizontal, 2)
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
                Image(systemName: "plus").foregroundStyle(palette.muted)
                    .font(interfaceSize.body.weight(.semibold)).frame(width: 27, height: 27)
            }
            .buttonStyle(WorkbenchButtonStyle())
            .help("新建本地终端")
            .accessibilityLabel("新建本地终端")
        }
        .padding(.horizontal, 8)
        .frame(height: interfaceSize.rowHeight + 10)
        .background(palette.rail)
    }

    @ViewBuilder
    private func terminalRow(_ terminals: [TerminalSession], split: Pane = .columns) -> some View {
        if terminals.count > 1 {
            WorkspaceSplit(pane: split, sizes: $sizes) {
                pane(terminals[0])
            } content: {
                pane(terminals[1])
            }
        } else if let terminal = terminals.first { pane(terminal) }
    }

    private func pane(_ session: TerminalSession) -> some View {
        TerminalPane(session: session, focused: session.id == workspace.selected, split: workspace.layout != .single,
                     broadcasting: workspace.syncIDs.contains(session.id),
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
    @CurrentPalette private var palette
    let title: String
    let icon: String
    var active = false
    var tint: SwiftUI.Color?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ToolLabel(tint: tint ?? palette.accent, title: title, icon: icon, active: active)
        }
        .buttonStyle(WorkbenchButtonStyle(selected: active))
        .help(title)
    }
}

private struct ToolLabel: View {
    @Environment(\.interfaceSize) private var interfaceSize
    @CurrentPalette private var palette
    let tint: SwiftUI.Color
    let title: String
    let icon: String
    var active = false

    var body: some View {
        VStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(tint)
            Text(title).font(interfaceSize.label.weight(.medium)).lineLimit(1).fixedSize()
                .foregroundStyle(active ? palette.text : palette.muted)
        }
        .frame(minWidth: 58, minHeight: interfaceSize.rowHeight + 16)
        .padding(.horizontal, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
    }
}

private struct ConnectionsDock: View {
    @Environment(\.interfaceSize) private var interfaceSize
    @CurrentPalette private var palette
    @ObservedObject var workspace: Workspace
    let onRemove: (ConnectionProfile) -> Void
    @ViewState private var search = ""
    @ViewState private var folderAction: FolderAction?
    @ViewState private var deleting: String?
    @ViewState private var bounds: [TreeRow: CGRect] = [:]
    @GestureState private var drag: (title: String, point: CGPoint, source: TreeRow)?

    private func destination(_ row: TreeRow, at point: CGPoint) -> TreeDrop? {
        TreeDrop.resolve(row, at: point, frames: bounds, folders: workspace.folders, searching: !search.isEmpty)
    }

    private func moveGesture(_ row: TreeRow, title: String) -> some Gesture {
        DragGesture(minimumDistance: 5, coordinateSpace: .named("folderTree"))
            .updating($drag) { event, state, _ in state = (title, event.location, row) }
            .onEnded { event in
                guard let drop = destination(row, at: event.location) else { return }
                switch drop.action {
                case .folder(let path, let parent, let position):
                    workspace.moveFolder(path, to: parent, at: position)
                case .connection(let id, let group, let position):
                    workspace.moveConnection(id, to: group, at: position)
                }
            }
    }

    var body: some View {
        let results = grouped
        let siblings = Dictionary(grouping: results.names, by: ConnectionFolders.parent)
        let landing = drag.flatMap { destination($0.source, at: $0.point) }
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: "rectangle.connected.to.line.below")
                    .font(interfaceSize.body.weight(.medium)).foregroundStyle(palette.accent)
                Text("连接").font(interfaceSize.body.weight(.semibold))
                Spacer()
                Button { startFolderAction(.create("")) } label: {
                    Image(systemName: "folder.badge.plus").foregroundStyle(palette.folder)
                        .font(interfaceSize.heading.weight(.medium)).frame(width: 23, height: 24)
                }
                .buttonStyle(WorkbenchButtonStyle())
                .help("新建文件夹").accessibilityLabel("新建文件夹")
                Button { workspace.edit = ConnectionProfile() } label: {
                    Image(systemName: "plus").foregroundStyle(palette.muted)
                        .font(interfaceSize.body.weight(.medium)).frame(width: 23, height: 24)
                }
                .buttonStyle(WorkbenchButtonStyle())
                .help("新建连接").accessibilityLabel("新建连接")
            }
            .padding(.leading, 12).padding(.trailing, 8).frame(height: 36)

            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").foregroundStyle(palette.muted).accessibilityHidden(true)
                TextField("搜索连接", text: $search, prompt: Text("搜索连接").foregroundStyle(palette.muted))
                    .textFieldStyle(.plain)
                if !search.isEmpty {
                    Button { search = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(palette.muted)
                    }
                    .buttonStyle(.plain).accessibilityLabel("清空搜索")
                }
            }
            .font(interfaceSize.label)
            .padding(.horizontal, 8).frame(height: interfaceSize.rowHeight)
            .background(palette.rail, in: RoundedRectangle(cornerRadius: 5))
            .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(palette.border) }
            .padding(.horizontal, 10).padding(.bottom, 9)

            Rectangle().fill(palette.border).frame(height: 1)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(results.names, id: \.self) { path in
                        let expanded = !search.isEmpty || !workspace.folders.collapsed.contains(path)
                        let indent = CGFloat(min(8, max(0, path.split(separator: "/").count - 1))) * 12
                        FolderHeader(path: path, expanded: expanded, searching: !search.isEmpty,
                                     workspace: workspace, edit: startFolderAction, remove: { deleting = path },
                                     targeted: landing?.highlight == path,
                                     siblings: siblings[ConnectionFolders.parent(path), default: []])
                            .treeBounds(.folder(path))
                            .highPriorityGesture(moveGesture(.folder(path), title: ConnectionFolders.label(path)),
                                                 including: search.isEmpty ? .all : .subviews)
                            .padding(.leading, indent)
                        if expanded {
                            let rows = results.items[path, default: []]
                            ForEach(Array(rows.enumerated()), id: \.element.id) { index, profile in
                                let row = TreeRow.connection(profile.id, group: path)
                                profileRow(profile, index: index, rows: rows)
                                    .treeBounds(row)
                                    .highPriorityGesture(moveGesture(row, title: profile.title))
                                    .padding(.leading, indent + 25)
                            }
                        }
                    }
                    if results.names.isEmpty {
                        Text(search.isEmpty ? "还没有保存的连接。" : "没有匹配的连接。")
                            .font(interfaceSize.label).foregroundStyle(palette.muted)
                            .padding(.horizontal, 11).padding(.vertical, 6)
                    }
                }
                .padding(.horizontal, 7).padding(.vertical, 5)
            }
            .contentShape(Rectangle())
            .contextMenu {
                Button("新建文件夹…") { startFolderAction(.create("")) }
                Button("新建连接…") {
                    search = ""
                    workspace.edit = ConnectionProfile()
                }
            }
            .coordinateSpace(name: "folderTree")
            .onPreferenceChange(TreeBounds.self) { bounds = $0 }
            .overlay(alignment: .topLeading) {
                if let line = landing?.line {
                    Rectangle().fill(palette.accent)
                        .frame(width: line.width, height: line.height)
                        .overlay(alignment: .leading) { Circle().fill(palette.accent).frame(width: 6, height: 6) }
                        .offset(x: line.minX, y: line.minY)
                        .allowsHitTesting(false)
                }
                if let drag {
                    Text(drag.title).font(interfaceSize.detail).lineLimit(1)
                        .padding(5).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 4))
                        .offset(x: drag.point.x + 8, y: drag.point.y + 8)
                        .allowsHitTesting(false)
                }
            }
            .frame(maxHeight: .infinity)
            Rectangle().fill(palette.border).frame(height: 1)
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
            .font(interfaceSize.detail)
            .foregroundStyle(palette.muted).padding(.horizontal, 11).frame(height: interfaceSize.rowHeight - 2)
        }
        .background(palette.sidebar)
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
            let folder = $0.group.isEmpty ? ConnectionFolders.defaultName : $0.group
            return search.isEmpty || [$0.title, $0.endpoint, folder].contains { $0.localizedCaseInsensitiveContains(search) }
        }
        let items = Dictionary(grouping: workspace.connectionOrder.sorted(result), by: \.group)
        let folders = workspace.folders
        // Keep the default destination in the picker, but only show it here when populated.
        let names = folders.ordered.filter { !$0.isEmpty || items[""] != nil }
        if search.isEmpty { return (names.filter(folders.visible), items) }
        var matches = Set<String>()
        for path in names where items[path] != nil || path.localizedCaseInsensitiveContains(search) {
            var ancestor = path
            repeat {
                matches.insert(ancestor)
                ancestor = ConnectionFolders.parent(ancestor)
            } while !ancestor.isEmpty
        }
        return (names.filter(matches.contains), items)
    }

    private func profileRow(_ profile: ConnectionProfile, index: Int, rows: [ConnectionProfile]) -> some View {
        let isCurrent = workspace.visibleSession?.profile?.id == profile.id
        return Button {
            if profile.kind != .local, let running = workspace.sessions.first(where: { $0.profile?.id == profile.id }) { workspace.select(running.id) }
            else { open(profile) }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: profile.kind.icon).frame(width: 16)
                    .foregroundStyle(palette.connection(profile.kind))
                    .accessibilityHidden(true)
                Text(profile.title).lineLimit(1).truncationMode(.middle).layoutPriority(1)
                Spacer(minLength: 2)
                ViewThatFits(in: .horizontal) {
                    Text(profile.kind.title).fixedSize()
                    if profile.kind == .local { Text("本地").fixedSize() }
                    Color.clear.frame(width: 0, height: 0)
                }
                .font(interfaceSize.detail).foregroundStyle(palette.muted)
            }
            .padding(.horizontal, 7).frame(height: interfaceSize.rowHeight)
            .font(interfaceSize.body.weight(isCurrent ? .semibold : .regular))
        }
        .buttonStyle(WorkbenchButtonStyle(selected: isCurrent))
        .accessibilityLabel("\(profile.title)、\(profile.kind.title)")
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .help(profile.endpoint)
        .contextMenu {
            Button("在新标签中打开") { open(profile) }
            if profile.kind == .ssh {
                Button("用相同设置打开 SFTP") {
                    workspace.openFiles(for: profile)
                }
            }
            if search.isEmpty {
                Divider()
                Button("上移") {
                    if index > 0 { workspace.moveConnection(profile.id, to: profile.group, at: .before(rows[index - 1].id)) }
                }.disabled(index == 0)
                Button("下移") {
                    if index + 1 < rows.count { workspace.moveConnection(profile.id, to: profile.group, at: .after(rows[index + 1].id)) }
                }.disabled(index + 1 >= rows.count)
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
    @Environment(\.interfaceSize) private var interfaceSize
    @CurrentPalette private var palette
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
                Text("快速连接").font(interfaceSize.heading.weight(.semibold)).padding(.bottom, 8)
                HStack(spacing: 9) {
                    HStack(spacing: 8) {
                        Image(systemName: "terminal").foregroundStyle(palette.accent).accessibilityHidden(true)
                        TextField("SSH 地址", text: $address, prompt: Text("user@host 或 SSH 别名").foregroundStyle(palette.muted))
                            .font(interfaceSize.heading.monospaced())
                            .textFieldStyle(.plain)
                            .focused($addressFocused)
                            .onSubmit(connect)
                    }
                    .padding(.horizontal, 11).frame(height: 37)
                    .background(palette.terminal, in: RoundedRectangle(cornerRadius: 6))
                    .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(addressFocused ? palette.accent : palette.border) }
                    Button("连接", action: connect).buttonStyle(.borderedProminent)
                        .tint(palette.accent)
                        .controlSize(.large)
                        .disabled(address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if let error {
                    Text(error).font(interfaceSize.label).foregroundStyle(palette.error).padding(.top, 9)
                }
                HStack(spacing: 17) {
                    Button { workspace.openLocal() } label: { Label("打开本地终端", systemImage: "terminal").foregroundStyle(palette.jade) }
                    Button { workspace.edit = ConnectionProfile() } label: { Label("新建连接…", systemImage: "plus.circle") }
                }
                .font(interfaceSize.body.weight(.medium))
                .foregroundStyle(palette.accent)
                .buttonStyle(.plain)
                .padding(.top, 15).padding(.bottom, 31)

                if !workspace.recentProfiles.isEmpty {
                    Text("最近连接").font(interfaceSize.heading.weight(.semibold)).padding(.bottom, 9)
                    Rectangle().fill(palette.border).frame(height: 1)
                    ForEach(workspace.recentProfiles.prefix(6)) { profile in
                        Button {
                            do { try workspace.open(profile) } catch { self.error = error.localizedDescription }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: profile.kind.icon).foregroundStyle(palette.connection(profile.kind)).frame(width: 18)
                                Text(profile.title).lineLimit(1).truncationMode(.middle).layoutPriority(1)
                                Spacer(minLength: 4)
                                Text(profile.endpoint).font(interfaceSize.label.monospaced())
                                    .foregroundStyle(palette.muted).lineLimit(1).truncationMode(.middle)
                                Image(systemName: "arrow.up.right").foregroundStyle(palette.muted)
                            }
                            .padding(.horizontal, 5).frame(height: interfaceSize.rowHeight + 5).font(interfaceSize.body)
                        }
                        .buttonStyle(WorkbenchButtonStyle())
                    }
                }
            }
            .frame(maxWidth: 524, alignment: .leading)
            .padding(.horizontal, 32).padding(.vertical, 50)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .background {
            Rectangle().fill(palette.sky)
                .overlay { Rectangle().fill(palette.sunset).opacity(0.68) }
        }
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
    @Environment(\.interfaceSize) private var interfaceSize
    @CurrentPalette private var palette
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
                        .font(interfaceSize.label)
                        .foregroundStyle(palette.connection(session.profile?.kind ?? .local))
                        .accessibilityHidden(true)
                    Text(session.title).font(interfaceSize.body.weight(selected ? .semibold : .medium))
                        .lineLimit(1).truncationMode(.middle)
                }
                .padding(.leading, 8).padding(.trailing, 3).frame(height: interfaceSize.rowHeight)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityValue(session.statusLabel)
            Button(action: close) {
                Image(systemName: "xmark").foregroundStyle(palette.muted)
                    .font(.system(size: 10, weight: .semibold)).frame(width: 22, height: 22)
            }
            .buttonStyle(WorkbenchButtonStyle())
            .accessibilityLabel("关闭 \(session.title)")
        }
        .padding(.trailing, 2)
        .frame(maxWidth: 206)
        .background(selected ? palette.selection : palette.toolbar, in: RoundedRectangle(cornerRadius: 5))
        .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(selected ? palette.accent.opacity(0.38) : palette.border) }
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
    @Environment(\.interfaceSize) private var interfaceSize
    @CurrentPalette private var palette
    private var statusColor: SwiftUI.Color {
        switch session.state {
        case .running: palette.jade
        case .waiting, .connecting, .retrying: palette.folder
        case .finished(let code): code == 0 ? palette.muted : palette.error
        case .stopped, .stopping: palette.muted
        }
    }

    @ObservedObject var session: TerminalSession
    let focused: Bool
    let split: Bool
    let broadcasting: Bool
    let select: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            if split {
                HStack {
                    Button(action: select) {
                        Label(session.title, systemImage: session.profile?.kind.icon ?? "terminal")
                            .font(interfaceSize.label.weight(.semibold)).lineLimit(1)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(focused ? .isSelected : [])
                    Spacer(minLength: 2)
                    if broadcasting {
                        Image(systemName: "antenna.radiowaves.left.and.right")
                            .foregroundStyle(palette.folder)
                            .accessibilityLabel("已加入命令扩散")
                            .help("已加入命令扩散")
                    }
                }
                .padding(.horizontal, 11).frame(height: interfaceSize.rowHeight - 2)
                .foregroundStyle(focused ? palette.accent : palette.muted)
                .background(broadcasting ? palette.folder.opacity(0.14) : palette.sidebar)
                Rectangle().fill(palette.border).frame(height: 1)
            }
            if let message = session.failure {
                Label(message, systemImage: "exclamationmark.circle")
                    .font(interfaceSize.label)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(9)
                    .foregroundStyle(palette.error).background(palette.sidebar)
            }
            if session.profile?.kind == .sftp, session.fileAccess {
                FileBrowser(session: session)
            } else {
                TerminalRepresentable(view: session.view, focused: focused)
                    .padding(.top, 8).padding(.horizontal, 9)
            }
            Rectangle().fill(palette.border).frame(height: 1)
            HStack(spacing: 7) {
                Circle().fill(statusColor)
                    .frame(width: 6, height: 6).accessibilityHidden(true)
                Text(session.statusLabel).lineLimit(1).layoutPriority(2)
                if let profile = session.profile {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 7) {
                            Rectangle().fill(palette.border).frame(width: 1, height: 10).accessibilityHidden(true)
                            Text(profile.endpoint).font(interfaceSize.detail.monospaced())
                            if [ConnectionKind.ssh, .tunnel].contains(profile.kind), profile.keepAlive > 0 {
                                Text("保活 \(profile.keepAlive) 秒")
                            }
                        }.fixedSize()
                        Text(profile.endpoint).font(interfaceSize.detail.monospaced())
                            .lineLimit(1).truncationMode(.middle).frame(minWidth: 78, alignment: .leading)
                        Color.clear.frame(width: 0)
                    }
                    .help(profile.endpoint)
                }
                Spacer(minLength: 0)
                if let profile = session.profile, profile.kind == .ssh,
                   session.state.canSend, let socket = session.socket {
                    ServerInfoButton(profile: profile, socket: socket).layoutPriority(1)
                }
                if !session.state.canSend {
                    Button("重新连接") { session.reconnect() }
                        .buttonStyle(.borderless)
                        .disabled(session.state == .connecting || session.state == .waiting || session.state == .stopping)
                }
            }
            .font(interfaceSize.detail)
            .foregroundStyle(palette.muted)
            .padding(.horizontal, 11).frame(height: interfaceSize.rowHeight - 2)
            .background(palette.rail)
        }
        .background(palette.terminal)
    }
}

private extension TerminalSession {
    var statusLabel: String {
        if state == .running, let profile, [.ssh, .sftp, .tunnel].contains(profile.kind) { return "已连接" }
        return state.label
    }
}

private struct TerminalRepresentable: NSViewRepresentable {
    @CurrentPalette private var palette
    let view: LocalProcessTerminalView
    let focused: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.shellSkin) private var skin

    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        if view.superview != nil { view.removeFromSuperview() }
        container.addSubview(view)
        view.frame = container.bounds
        view.autoresizingMask = [.width, .height]
        return container
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if context.coordinator.colorScheme != colorScheme || context.coordinator.skin != skin {
            context.coordinator.skin = skin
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
            ? [0x262939, 0xff9395, 0x7cdebc, 0xf2bf79, 0x9bcaff, 0xe7a6d2, 0x76d6e0, 0xe4ded9,
               0x8899a8, 0xffa0a0, 0xa0ebae, 0xf5da9e, 0xa5cfff, 0xe2c2ff, 0x9ce6e5, 0xf1f6fa]
            : [0x202e38, 0xa43035, 0x1c663b, 0x74520d, 0x215e99, 0x683d91, 0x006570, 0x465965,
               0x506572, 0xac4044, 0x227142, 0x7b570b, 0x2868a5, 0x754b9b, 0x086b77, 0x536879]
        view.nativeBackgroundColor = palette.rgb(palette.paper)
        view.nativeForegroundColor = palette.rgb(palette.foreground)
        view.selectedTextBackgroundColor = palette.rgb(palette.highlight)
        view.selectedTextForegroundColor = palette.rgb(palette.foreground)
        view.caretColor = palette.rgb(palette.ink)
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
        var skin: ShellSkin?
    }
}
