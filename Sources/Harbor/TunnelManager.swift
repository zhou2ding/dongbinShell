import RemoteCore
import SwiftUI

struct TunnelManager: View {
    @ObservedObject var workspace: Workspace
    @Environment(\.openWindow) private var openWindow
    @ViewState private var draft: ConnectionProfile?
    @ViewState private var error: String?

    private var tunnels: [ConnectionProfile] {
        workspace.profiles.filter { $0.kind == .tunnel }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("SSH 隧道").font(.title2.weight(.semibold))
                Spacer()
                Button {
                    var profile = ConnectionProfile()
                    profile.kind = .tunnel
                    draft = profile
                } label: { Label("新建隧道", systemImage: "plus") }
                .buttonStyle(.borderedProminent)
            }
            .padding(16)
            Divider()
            if tunnels.isEmpty {
                ContentUnavailableView("还没有 SSH 隧道", systemImage: "arrow.left.arrow.right")
                    .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(tunnels) { tunnel in
                            tunnelRow(tunnel)
                            Divider().padding(.leading, 14)
                        }
                    }
                }
            }
        }
        .frame(minWidth: 520, minHeight: 300)
        .background(Surface.sidebar)
        .foregroundStyle(Surface.text)
        .tint(Surface.accent)
        .sheet(item: $draft) { profile in
            ConnectionForm(draft: profile, workspace: workspace, kindLocked: true, onConnect: start)
        }
        .alert("无法启动隧道", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("关闭") { error = nil }
        } message: { Text(error ?? "") }
    }

    @ViewBuilder
    private func tunnelRow(_ profile: ConnectionProfile) -> some View {
        if let session = workspace.runningTunnel(profile) {
            TunnelRow(profile: profile, session: session, start: { startFromRow(profile) },
                      edit: { draft = profile }, showTerminal: {
                workspace.select(session.id)
                openWindow(id: "workspace")
            })
        } else {
            TunnelRow(profile: profile, session: nil, start: { startFromRow(profile) },
                      edit: { draft = profile }, showTerminal: {})
        }
    }

    private func start(_ profile: ConnectionProfile) throws {
        try workspace.open(profile)
        openWindow(id: "workspace")
    }

    private func startFromRow(_ profile: ConnectionProfile) {
        do { try start(profile) } catch { self.error = error.localizedDescription }
    }
}

private struct TunnelRow: View {
    let profile: ConnectionProfile
    let session: TerminalSession?
    let start: () -> Void
    let edit: () -> Void
    let showTerminal: () -> Void

    var body: some View {
        if let session {
            RunningTunnelRow(profile: profile, session: session, start: start, edit: edit, showTerminal: showTerminal)
        } else {
            content(status: "已停止", active: false) {
                Button("启动", action: start)
                Button("编辑…", action: edit)
            }
        }
    }

    func content<Actions: View>(status: String, active: Bool, @ViewBuilder actions: () -> Actions) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.left.arrow.right")
                .foregroundStyle(active ? Surface.accent : Surface.muted)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(profile.title).font(.headline).lineLimit(1)
                Text(verbatim: "\(profile.forwardKind.title) · 127.0.0.1:\(profile.listenPort) · \(profile.endpoint)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Surface.muted).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 4)
            Text(status).font(.caption.weight(.medium)).foregroundStyle(active ? Surface.accent : Surface.muted)
            actions()
        }
        .padding(.horizontal, 14).frame(minHeight: 52)
    }
}

private struct RunningTunnelRow: View {
    let profile: ConnectionProfile
    @ObservedObject var session: TerminalSession
    let start: () -> Void
    let edit: () -> Void
    let showTerminal: () -> Void

    var body: some View {
        let row = TunnelRow(profile: profile, session: session, start: start, edit: edit, showTerminal: showTerminal)
        row.content(status: session.state == .running ? "已建立" : session.state.label,
                    active: session.state == .running) {
            switch session.state {
            case .stopped, .finished:
                Button("启动", action: start)
                Button("编辑…", action: edit)
            case .stopping:
                Button("打开终端", action: showTerminal)
            default:
                Button("停止") { session.stop() }
                Button("打开终端", action: showTerminal)
            }
        }
    }
}
