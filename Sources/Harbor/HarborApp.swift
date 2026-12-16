import AppKit
import RemoteCore
import SwiftUI

typealias ViewState<Value> = SwiftUI.State<Value>

@main
struct HarborApp: App {
    static let workspaceSize = CGSize(width: 1140, height: 726)
    @StateObject private var workspace = Workspace()
    @AppStorage("interfaceSize") private var interfaceSize = InterfaceSize.standard
    @AppStorage("shellSkin") private var skin = ShellSkin.dawn
    @AppStorage("harborAppearance") private var appearance = AppearancePreference.system

    var body: some Scene {
        Window("dongbinShell", id: "workspace") {
            WorkspaceView(workspace: workspace, appearance: $appearance, skin: $skin, interfaceSize: $interfaceSize)
                .frame(minWidth: 760, minHeight: 490)
                .environment(\.shellSkin, skin)
                .environment(\.interfaceSize, interfaceSize)
                .font(interfaceSize.body)
                .preferredColorScheme(appearance.colorScheme)
                .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) {
                    workspace.didExitFullScreen($0)
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                    workspace.shutdown()
                }
        }
        .defaultSize(Self.workspaceSize)
        .commands {
            CommandGroup(after: .appInfo) {
                Button(workspace.checkingUpdates ? "正在检查更新…" : "检查更新…", action: workspace.checkForUpdates)
                    .disabled(workspace.checkingUpdates)
            }
            CommandGroup(replacing: .newItem) {
                Button("新建连接…") { workspace.edit = ConnectionProfile() }
                    .keyboardShortcut("n", modifiers: .command)
                Button("新建本地终端") { workspace.openLocal() }
                    .keyboardShortcut("t", modifiers: .command)
                Button("保存当前目录为本地终端…") {
                    if let session = workspace.visibleSession { workspace.saveLocalDirectory(session) }
                }
                .disabled(workspace.visibleSession?.isLocalShell != true)
                Button("恢复上次连接", action: workspace.restore)
            }
            CommandMenu("终端") {
                Button("打开工作区首页") { workspace.showsHome = true }
                    .keyboardShortcut("1", modifiers: [.command, .option])
                Divider()
                Button("查找…") {
                    let item = NSMenuItem()
                    item.tag = Int(NSFindPanelAction.showFindPanel.rawValue)
                    workspace.visibleSession?.view.performFindPanelAction(item)
                }
                .keyboardShortcut("f", modifiers: .command)
                .disabled(workspace.visibleSession == nil)
                Button("关闭标签    ⌘W") { if let session = workspace.visibleSession { workspace.close(session) } }
                    .disabled(workspace.visibleSession == nil)
                Divider()
                Button("上一个标签    ⌃⇧Tab") { workspace.cycleTab(-1) }
                    .disabled(workspace.sessions.isEmpty)
                Button("下一个标签    ⌃Tab") { workspace.cycleTab(1) }
                    .disabled(workspace.sessions.isEmpty)
                Menu("跳转到标签") {
                    ForEach(1...9, id: \.self) { digit in
                        Button(digit == 9 ? "最后一个标签    ⌘9" : "第 \(digit) 个标签    ⌘\(digit)") {
                            workspace.jumpToTab(digit)
                        }
                        .disabled(workspace.sessions.count < (digit == 9 ? 1 : digit))
                    }
                }
                Divider()
                Button("左右分屏") { workspace.setLayout(.horizontal) }
                    .keyboardShortcut("d", modifiers: .command)
                    .disabled(workspace.visibleSession == nil)
                Button("上下分屏") { workspace.setLayout(.vertical) }
                    .keyboardShortcut("d", modifiers: [.command, .shift])
                    .disabled(workspace.visibleSession == nil)
                Button("四分屏") { workspace.setLayout(.grid) }
                    .keyboardShortcut("d", modifiers: [.command, .option])
                    .disabled(workspace.visibleSession == nil)
                Button(workspace.syncIDs.isEmpty ? "开启命令扩散" : "停止命令扩散", action: workspace.toggleBroadcast)
                    .keyboardShortcut("i", modifiers: [.command, .shift])
                    .disabled(!workspace.canToggleBroadcast)
                Button("远程文件") { workspace.showingFiles.toggle() }
                    .keyboardShortcut("i", modifiers: .command)
                    .disabled(workspace.visibleSession?.profile?.kind != .ssh)
                Divider()
                Button("放大字号") { workspace.zoomTerminal(by: 1) }
                    .keyboardShortcut("=", modifiers: .command)
                    .disabled(workspace.visibleSession == nil)
                Button("缩小字号") { workspace.zoomTerminal(by: -1) }
                    .keyboardShortcut("-", modifiers: .command)
                    .disabled(workspace.visibleSession == nil)
                Button("恢复字号") { workspace.resetTerminalFont() }
                    .keyboardShortcut("0", modifiers: .command)
                    .disabled(workspace.visibleSession == nil)
            }
        }
        Window("SSH 隧道", id: "tunnels") {
            TunnelManager(workspace: workspace)
                .environment(\.shellSkin, skin)
                .environment(\.interfaceSize, interfaceSize)
                .font(interfaceSize.body)
                .preferredColorScheme(appearance.colorScheme)
        }
        .defaultSize(width: 680, height: 408)
    }
}

enum AppearancePreference: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: Self { self }

    var title: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "暗色"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

struct WorkbenchButtonStyle: ButtonStyle {
    var selected = false

    func makeBody(configuration: Configuration) -> some View {
        StyledLabel(configuration: configuration, selected: selected)
    }

    private struct StyledLabel: View {
        @CurrentPalette private var palette
        let configuration: Configuration
        let selected: Bool
        @Environment(\.isEnabled) private var enabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @ViewState private var hovered = false

        var body: some View {
            configuration.label
                .contentShape(Rectangle())
                .background {
                    if selected || hovered || configuration.isPressed {
                        RoundedRectangle(cornerRadius: 5)
                            .fill(selected ? palette.selection : palette.text.opacity(0.07))
                    }
                }
                .overlay {
                    if selected {
                        RoundedRectangle(cornerRadius: 5).strokeBorder(palette.accent.opacity(0.34))
                    }
                }
                .opacity(enabled ? (configuration.isPressed ? 0.76 : 1) : 0.40)
                .onHover { hovered = $0 && enabled }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.13), value: hovered)
        }
    }
}
