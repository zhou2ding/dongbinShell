import AppKit
import RemoteCore
import SwiftUI

struct ConnectionForm: View {
    @Environment(\.interfaceSize) private var interfaceSize
    @CurrentPalette private var palette
    @Environment(\.dismiss) private var dismiss
    @ViewState var draft: ConnectionProfile
    @ObservedObject var workspace: Workspace
    var kindLocked = false
    var onConnect: ((ConnectionProfile) throws -> Void)?
    @ViewState private var error: String?
    @ViewState private var port = ""
    @ViewState private var ready = false
    @ViewState private var password = ""
    @ViewState private var rememberPassword = false
    @ViewState private var savedScope: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(workspace.profiles.contains { $0.id == draft.id } ? "编辑连接" : "新建连接")
                .font(.title2.weight(.semibold))
                .padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 12)
            if !kindLocked {
                protocolPicker.padding(.horizontal, 24).padding(.bottom, 13)
            }
            Divider()
            Form {
                Section(draft.kind == .local ? "本地终端" : draft.kind.title + " 连接") {
                    TextField("名称", text: $draft.name, prompt: Text("可选"))
                    HStack {
                        TextField("文件夹", text: $draft.group, prompt: Text(ConnectionFolders.defaultName))
                        Menu("选择文件夹") {
                            ForEach(workspace.folders.ordered, id: \.self) { path in
                                Button(path.isEmpty ? ConnectionFolders.defaultName : path) { draft.group = path }
                            }
                        }
                        .fixedSize()
                    }
                    if draft.kind == .local {
                        HStack {
                            TextField("启动目录", text: Binding(
                                get: { draft.localDirectory ?? "" },
                                set: { draft.localDirectory = $0 }
                            ), prompt: Text("~/Projects"))
                            Button("选择目录…") {
                                let panel = NSOpenPanel()
                                panel.canChooseDirectories = true
                                panel.canChooseFiles = false
                                panel.canCreateDirectories = true
                                if panel.runModal() == .OK { draft.localDirectory = panel.url?.path }
                            }
                        }
                        Text("名称留空时使用文件夹名。每次打开都会进入这个目录。")
                            .font(interfaceSize.detail).foregroundStyle(.secondary)
                    } else if draft.kind == .serial {
                        serialInput
                    } else {
                        TextField(draft.kind == .s3 ? "存储桶路径" : "主机",
                                  text: $draft.host, prompt: Text(hostExample))
                        if draft.kind != .s3 && draft.kind != .xdmcp {
                            TextField("用户名", text: $draft.username, prompt: Text("可选"))
                        }
                        if let defaultPort = draft.kind.defaultPort {
                            TextField("端口", text: $port, prompt: Text(String(defaultPort)))
                                .monospacedDigit()
                        }
                    }
                }
                if draft.kind.usesSSHOptions {
                    Section("SSH 设置") {
                        if draft.supportsPassword {
                            Toggle("记住密码", isOn: $rememberPassword)
                            if rememberPassword {
                                SecureField("登录密码", text: $password,
                                            prompt: Text(savedScope == nil ? "请输入 SSH 密码" : "已保存，输入新密码可替换"))
                                Text("密码仅保存在本机应用数据库中，未加密。取消勾选并保存即可清除。")
                                    .font(interfaceSize.detail).foregroundStyle(.secondary)
                            }
                        }
                        HStack {
                            TextField("私钥", text: $draft.identityFile, prompt: Text("使用 SSH 配置或 SSH agent"))
                            Button("选择文件…", action: chooseKey)
                        }
                        TextField("跳板机", text: $draft.jumpHosts, prompt: Text("例如 admin@bastion.example.com"))
                        Toggle("压缩 SSH 数据", isOn: $draft.compression)
                        if draft.kind == .ssh { Toggle("通过 XQuartz 转发 X11", isOn: $draft.x11) }
                    }
                    Section("长连接") {
                        TextField("保活间隔（秒）", value: $draft.keepAlive, format: .number.grouping(.never))
                        if draft.kind == .ssh || draft.kind == .mosh {
                            Toggle("通过 tmux 恢复远程会话", isOn: $draft.persistentShell)
                            if draft.persistentShell {
                                Text("远程主机需要安装 tmux。连接中断后，重新连接会打开原来的 tmux 会话。")
                                    .font(interfaceSize.detail).foregroundStyle(.secondary)
                            }
                        }
                        if (draft.kind == .ssh && draft.persistentShell) || draft.kind == .tunnel {
                            Toggle("连接中断后自动重连", isOn: $draft.autoReconnect)
                        }
                        if draft.kind == .mosh {
                            Text("Mac 和远程主机都需要安装 Mosh，网络需要允许 Mosh 的 UDP 流量。")
                                .font(interfaceSize.detail).foregroundStyle(.secondary)
                        }
                    }
                }
                if draft.kind == .tunnel {
                    Section("端口转发") {
                        Picker("方向", selection: $draft.forwardKind) {
                            ForEach(ForwardKind.allCases) { kind in Text(kind.title).tag(kind) }
                        }
                        TextField("监听端口", value: $draft.listenPort, format: .number.grouping(.never))
                        if draft.forwardKind != .socks {
                            TextField("目标主机", text: $draft.targetHost)
                            TextField("目标端口", value: $draft.targetPort, format: .number.grouping(.never))
                        }
                        Text("监听地址为 127.0.0.1。")
                            .font(interfaceSize.detail).foregroundStyle(.secondary)
                    }
                }
            }
            .formStyle(.grouped)
            Divider()
            if let error {
                Label(error, systemImage: "exclamationmark.circle")
                    .font(interfaceSize.label).foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 24).padding(.top, 12)
            }
            HStack {
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("仅保存") { submit(connect: false) }
                Button(draft.kind == .local ? "保存并打开" : "保存并连接") { submit(connect: true) }.keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 24).padding(.vertical, 14)
        }
        .frame(width: interfaceSize == .large ? 680 : 630, height: 623)
        .onAppear {
            guard !ready else { return }
            port = draft.port.map(String.init) ?? ""
            do {
                if try PasswordStore.local.contains(draft) {
                    savedScope = draft.passwordScope
                    rememberPassword = true
                }
            } catch { self.error = error.localizedDescription }
            ready = true
        }
        .onChange(of: draft.kind) { _, _ in port = ""; error = nil }
    }

    private var protocolPicker: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 5), spacing: 6) {
            ForEach(ConnectionKind.allCases) { kind in
                Button { draft.kind = kind } label: {
                    HStack(spacing: 5) {
                        Image(systemName: kind.icon).font(interfaceSize.body.weight(.medium))
                            .foregroundStyle(draft.kind == kind ? palette.accent : palette.muted)
                            .accessibilityHidden(true)
                        Text(kind.title).font(interfaceSize.label.weight(.medium)).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity).frame(height: interfaceSize.rowHeight)
                    .padding(.horizontal, 3)
                }
                .buttonStyle(WorkbenchButtonStyle(selected: draft.kind == kind))
                .accessibilityAddTraits(draft.kind == kind ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("连接协议")
    }

    private var hostExample: String {
        draft.kind == .s3 ? "s3://bucket/prefix" : "server.example.com"
    }

    private var serialInput: some View {
        Group {
            HStack {
                TextField("串口设备", text: $draft.host, prompt: Text("/dev/cu.usbserial"))
                let ports = (try? FileManager.default.contentsOfDirectory(atPath: "/dev"))?.filter { $0.hasPrefix("cu.") }.sorted() ?? []
                if !ports.isEmpty {
                    Menu("选择设备") {
                        ForEach(ports, id: \.self) { name in Button(name) { draft.host = "/dev/" + name } }
                    }
                }
            }
            Picker("波特率", selection: $draft.baud) {
                ForEach([9600, 19200, 38400, 57600, 115200, 230400], id: \.self) { baud in Text(String(baud)).tag(baud) }
            }
        }
    }

    private func chooseKey() {
        let panel = NSOpenPanel()
        panel.showsHiddenFiles = true
        panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ssh")
        if panel.runModal() == .OK, let key = panel.url { draft.identityFile = key.path }
    }

    private func submit(connect: Bool) {
        do {
            let entered = port.trimmingCharacters(in: .whitespacesAndNewlines)
            if entered.isEmpty { draft.port = nil }
            else {
                guard let value = Int(entered) else { throw ConnectionError.invalid("端口必须是整数。") }
                draft.port = value
            }
            if ConnectionFolders.canonical(draft.group) == ConnectionFolders.defaultName {
                draft.group = ""
            }
            let profile = try draft.validated()
            if profile.kind == .local { _ = try profile.startingDirectory() }
            var value: String?
            if profile.supportsPassword && rememberPassword {
                if !password.isEmpty {
                    value = password
                } else if savedScope == profile.passwordScope {
                    value = try PasswordStore.local.password(id: profile.id, scope: profile.passwordScope)
                }
                guard value != nil else {
                    throw ConnectionError.invalid("请填写当前账号的 SSH 密码，或取消勾选「记住密码」。")
                }
            }
            try workspace.update(profile, password: value)
            savedScope = value == nil ? nil : profile.passwordScope
            password = ""
            if connect {
                if let onConnect { try onConnect(profile) }
                else { try workspace.open(profile) }
            }
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

struct BroadcastForm: View {
    @Environment(\.interfaceSize) private var interfaceSize
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var workspace: Workspace
    private var sessions: [TerminalSession] { workspace.sessions }
    @ViewState private var selected = Set<UUID>()
    @ViewState private var command = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("多终端输入").font(.title2.weight(.semibold))
            Text("可发送一次命令，或选 2 到 4 个本地或已登录的 SSH 终端开启命令扩散。开启后，输入、粘贴和回车都会同步。输入密码前请先停止扩散。")
                .font(interfaceSize.label).foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(sessions.enumerated()).filter { $0.element.state.canSend }, id: \.element.id) { index, session in
                        Toggle(isOn: Binding(get: { selected.contains(session.id) }, set: {
                            if $0 { selected.insert(session.id) } else { selected.remove(session.id) }
                        })) {
                            HStack(spacing: 7) {
                                Text("标签 \(index + 1)").font(interfaceSize.detail).foregroundStyle(.secondary)
                                Text(session.profile.map { "\($0.title) · \($0.endpoint)" } ?? session.title)
                            }
                        }
                    }
                    if sessions.allSatisfy({ !$0.state.canSend }) { Text("没有运行中的终端。").foregroundStyle(.secondary) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 110)
            TextField("命令", text: $command)
                .font(interfaceSize.heading.monospaced())
            HStack {
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("开启命令扩散") {
                    workspace.startSync(selected)
                    dismiss()
                }
                .disabled(!(2...4).contains(selected.count)
                          || sessions.contains { selected.contains($0.id) && !$0.canSync })
                Button("发送到 \(selected.count) 个终端") {
                    sessions.filter { selected.contains($0.id) }.forEach { $0.userCommand(command) }
                    dismiss()
                }
                .disabled(command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                          command.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) } ||
                          selected.isEmpty)
            }
        }
        .padding(24)
        .frame(width: 485)
    }
}

struct ToolsForm: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var workspace: Workspace
    @ViewState private var host = ""
    @ViewState private var port = "443"
    @ViewState private var tool = "DNS"

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("网络诊断").font(.title2.weight(.semibold))
            Picker("工具", selection: $tool) {
                Text("DNS").tag("DNS")
                Text("Ping").tag("Ping")
                Text("TCP 连通性").tag("TCP")
            }.pickerStyle(.segmented)
            TextField("主机", text: $host, prompt: Text("server.example.com"))
            if tool == "TCP" { TextField("端口", text: $port) }
            HStack {
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("运行") {
                    if tool == "DNS" { workspace.openTool("/usr/bin/dig", [host], title: "DNS · \(host)") }
                    else if tool == "Ping" {
                        workspace.openTool(host.contains(":") ? "/sbin/ping6" : "/sbin/ping",
                                           ["-c", "4", host], title: "Ping · \(host)")
                    } else {
                        workspace.openTool("/usr/bin/nc", ["-vz", "-w", "5", host, port], title: "TCP · \(host)")
                    }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!validHost(host) || (tool == "TCP" && !(1...65535).contains(Int(port) ?? 0)))
            }
        }
        .padding(24)
        .frame(width: 390)
    }
}
