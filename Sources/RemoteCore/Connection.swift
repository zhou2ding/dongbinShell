import Foundation
import Darwin

public struct LaunchCommand: Sendable {
    public let executable: String
    public let arguments: [String]
    public let environment: [String: String]

    public init(_ executable: String, _ arguments: [String], environment: [String: String] = [:]) {
        self.executable = executable
        self.arguments = arguments
        self.environment = environment
    }
}

public enum ConnectionError: LocalizedError {
    case invalid(String)
    case missingTool(String)

    public var errorDescription: String? {
        switch self {
        case .invalid(let message), .missingTool(let message): return message
        }
    }
}

public enum ConnectionKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case ssh, local, mosh, sftp, tunnel, serial, telnet, rlogin, ftp, rdp, vnc, xdmcp, s3

    public var id: Self { self }
    public var title: String {
        switch self {
        case .local: return "本地终端"
        case .tunnel: return "SSH 隧道"
        case .serial: return "串口"
        case .s3: return "Amazon S3"
        default: return rawValue.uppercased()
        }
    }
    public var icon: String {
        switch self {
        case .rdp, .vnc, .xdmcp: return "display"
        case .sftp, .ftp, .s3: return "folder"
        case .tunnel: return "arrow.left.arrow.right"
        case .serial: return "cable.connector"
        default: return "terminal"
        }
    }
    public var usesSSHOptions: Bool {
        switch self {
        case .ssh, .mosh, .sftp, .tunnel: return true
        default: return false
        }
    }
    public var defaultPort: Int? {
        switch self {
        case .ssh, .sftp, .mosh, .tunnel: return 22
        case .telnet: return 23
        case .rlogin: return 513
        case .ftp: return 21
        case .rdp: return 3389
        case .vnc: return 5900
        case .xdmcp: return 177
        case .local, .serial, .s3: return nil
        }
    }
}

public enum ForwardKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case local, remote, socks
    public var id: Self { self }
    public var title: String {
        switch self {
        case .local: return "本地转发"
        case .remote: return "远程转发"
        case .socks: return "SOCKS 代理"
        }
    }
}

public struct ConnectionProfile: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID()
    public var kind: ConnectionKind = .ssh
    public var name = ""
    public var group = ""
    public var localDirectory: String?
    public var host = ""
    public var username = ""
    public var port: Int?
    public var identityFile = ""
    public var jumpHosts = ""
    public var keepAlive = 25
    public var compression = false
    public var x11 = false
    public var persistentShell = false
    public var autoReconnect = true
    public var baud = 115200
    public var forwardKind: ForwardKind = .local
    public var listenPort = 8080
    public var targetHost = "127.0.0.1"
    public var targetPort = 80

    public init() {}

    public var title: String {
        if !name.isEmpty { return name }
        if kind == .local, let localDirectory { return (localDirectory as NSString).lastPathComponent }
        return host
    }

    // Only check availability on save or launch. An unmounted volume must not block loading other profiles.
    public func startingDirectory() throws -> String {
        guard kind == .local, let path = localDirectory else {
            throw ConnectionError.invalid("请选择本地目录。")
        }
        var directory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &directory),
              directory.boolValue, access(path, X_OK) == 0 else {
            throw ConnectionError.invalid("无法进入目录“\(path)”。请检查目录是否存在、磁盘是否已挂载，或编辑连接重新选择目录。")
        }
        return path
    }

    public var endpoint: String {
        if kind == .local { return localDirectory ?? "" }
        let address = username.isEmpty ? host : "\(username)@\(host)"
        if let port, port != kind.defaultPort { return "\(address):\(port)" }
        return address
    }

    public func validated() throws -> Self {
        var profile = self
        if kind != .local { profile.localDirectory = nil }
        profile.host = host.trimmingCharacters(in: .whitespacesAndNewlines)
        if profile.host.hasPrefix("["), profile.host.hasSuffix("]") {
            profile.host = String(profile.host.dropFirst().dropLast())
        }
        profile.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        profile.group = ConnectionFolders.canonical(group)
        profile.username = username.trimmingCharacters(in: .whitespacesAndNewlines)
        profile.jumpHosts = jumpHosts.split(separator: ",", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.joined(separator: ",")
        profile.targetHost = targetHost.trimmingCharacters(in: .whitespacesAndNewlines)

        switch profile.kind {
        case .local:
            guard let path = localDirectory, !path.contains("\0"),
                  path.hasPrefix("/") || path == "~" || path.hasPrefix("~/") else {
                throw ConnectionError.invalid("请选择目录，或输入以 / 或 ~/ 开头的路径。")
            }
            var local = ConnectionProfile()
            local.id = id
            local.kind = .local
            local.name = profile.name
            local.group = profile.group
            local.localDirectory = (path as NSString).expandingTildeInPath
            return local
        case .serial:
            guard profile.host.hasPrefix("/dev/cu."), !profile.host.dropFirst(8).contains("/") else {
                throw ConnectionError.invalid("请选择 /dev/cu. 开头的串口设备。")
            }
            guard [9600, 19200, 38400, 57600, 115200, 230400].contains(profile.baud) else {
                throw ConnectionError.invalid("请选择支持的串口波特率。")
            }
        case .s3:
            guard profile.host.hasPrefix("s3://"), profile.host.count > 5,
                  !profile.host.contains("\0"), !profile.host.contains("\n") else {
                throw ConnectionError.invalid("请输入 s3:// 开头的存储桶路径。")
            }
        default:
            guard validHost(profile.host) else { throw ConnectionError.invalid("请输入有效的主机名、IP 地址或 SSH 别名。") }
            if let port = profile.port, !(1...65535).contains(port) {
                throw ConnectionError.invalid("端口必须在 1 到 65535 之间。")
            }
            if !profile.username.isEmpty, !validUser(profile.username) {
                throw ConnectionError.invalid("用户名不能包含空格、@ 或控制字符。")
            }
        }
        if profile.kind.usesSSHOptions {
            guard (0...3600).contains(keepAlive) else { throw ConnectionError.invalid("保活间隔必须在 0 到 3600 秒之间。") }
            if !profile.jumpHosts.isEmpty,
               !profile.jumpHosts.split(separator: ",", omittingEmptySubsequences: false).allSatisfy({ validJump(String($0)) }) {
                throw ConnectionError.invalid("请用逗号分隔跳板机。每台填 user@host:port，用户名和端口可省略。")
            }
            if profile.identityFile.contains("\0") || profile.identityFile.contains("\n") {
                throw ConnectionError.invalid("请选择有效的私钥文件。")
            }
        }
        if profile.kind == .tunnel {
            guard (1...65535).contains(listenPort) else { throw ConnectionError.invalid("请输入有效的监听端口。") }
            if forwardKind != .socks {
                guard validHost(profile.targetHost), (1...65535).contains(targetPort) else {
                    throw ConnectionError.invalid("请输入有效的转发目标和目标端口。")
                }
            }
        }
        return profile
    }

    private var sshOptions: [String] {
        var args = ["-o", "ServerAliveInterval=\(keepAlive)", "-o", "ServerAliveCountMax=3",
                    "-o", "TCPKeepAlive=yes", "-o", "ConnectTimeout=15"]
        if let port { args += ["-o", "Port=\(port)"] }
        if !username.isEmpty { args += ["-o", "User=\(username)"] }
        if !identityFile.isEmpty { args += ["-i", NSString(string: identityFile).expandingTildeInPath] }
        if !jumpHosts.isEmpty { args += ["-J", jumpHosts] }
        if compression { args += ["-C"] }
        return args
    }

    public func terminalCommand(socket: String? = nil, display: String? = nil) throws -> LaunchCommand {
        let destination = bracketIPv6(host)
        switch kind {
        case .local:
            return LaunchCommand(ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh", ["-l"])
        case .ssh, .tunnel, .sftp:
            var args = sshOptions
            if let socket { args += ["-o", "ControlMaster=yes", "-o", "ControlPersist=no", "-S", socket] }
            var env: [String: String] = [:]
            if kind == .tunnel {
                args += ["-N", "-T", "-o", "ExitOnForwardFailure=yes"]
                switch forwardKind {
                case .local: args += ["-L", "127.0.0.1:\(listenPort):\(bracketIPv6(targetHost)):\(targetPort)"]
                case .remote: args += ["-R", "127.0.0.1:\(listenPort):\(bracketIPv6(targetHost)):\(targetPort)"]
                case .socks: args += ["-D", "127.0.0.1:\(listenPort)"]
                }
            } else if kind == .sftp {
                args += ["-N", "-T"]
            } else {
                args += ["-tt"]
                if x11 {
                    guard let display else {
                        throw ConnectionError.missingTool("请启动 XQuartz 后重新连接，或关闭此连接的 X11 转发。")
                    }
                    env["DISPLAY"] = display
                    args += ["-X", "-o", "XAuthLocation=/opt/X11/bin/xauth"]
                }
            }
            args += ["--", host]
            if kind == .ssh, persistentShell { args += ["exec", "tmux", "new-session", "-A", "-s", tmuxName] }
            return LaunchCommand("/usr/bin/ssh", args, environment: env)
        case .mosh:
            let binary = try locate("mosh", help: "请先在 Mac 和远程主机上安装 Mosh。")
            let ssh = (["/usr/bin/ssh"] + sshOptions).map(shellQuote).joined(separator: " ")
            var args = ["--ssh=\(ssh)", "--", host]
            if persistentShell { args += ["tmux", "new-session", "-A", "-s", tmuxName] }
            return LaunchCommand(binary, args)
        case .serial:
            return LaunchCommand("/usr/bin/screen", [host, String(baud)])
        case .telnet:
            return LaunchCommand(try locate("telnet"), [host, String(port ?? 23)])
        case .rlogin:
            let args = (username.isEmpty ? [] : ["-l", username]) + (port.map { ["-p", String($0)] } ?? [])
            return LaunchCommand(try locate("rlogin"), args + [host])
        case .ftp:
            let args = username.isEmpty ? [] : ["-u", username]
            return LaunchCommand(try locate("lftp"), args + ["ftp://\(destination):\(port ?? 21)"])
        case .s3:
            return LaunchCommand(try locate("aws"), ["s3", "ls", host, "--no-cli-pager"])
        case .rdp:
            let binary = try locate("sdl-freerdp", alternatives: ["xfreerdp"], help: "请安装 FreeRDP 后再连接 RDP。")
            let user = username.isEmpty ? [] : ["/u:\(username)"]
            return LaunchCommand(binary, ["/v:\(destination):\(port ?? 3389)", "/dynamic-resolution", "/clipboard"] + user)
        case .xdmcp:
            let binary = "/opt/X11/bin/Xquartz"
            guard FileManager.default.isExecutableFile(atPath: binary) else {
                throw ConnectionError.missingTool("请安装 XQuartz 后再连接 XDMCP。")
            }
            return LaunchCommand(binary, ["-query", host, "-port", String(port ?? 177)])
        case .vnc:
            throw ConnectionError.invalid("请使用屏幕共享打开 VNC 连接。")
        }
    }

    public func fileChannel(socket: String) -> LaunchCommand {
        var args = ["-T", "-o", "BatchMode=yes", "-o", "ControlMaster=no",
                    "-o", "ProxyCommand=/usr/bin/false", "-S", socket]
        if let port { args += ["-p", String(port)] }
        if !username.isEmpty { args += ["-l", username] }
        return LaunchCommand("/usr/bin/ssh", args + ["-s", "--", host, "sftp"])
    }

    public func vncURL() -> URL? {
        var url = URLComponents()
        url.scheme = "vnc"
        url.host = bracketIPv6(host)
        url.port = port ?? 5900
        if !username.isEmpty { url.user = username }
        return url.url
    }

    private var tmuxName: String { "harbor-\(id.uuidString.lowercased())" }
}

public func shellQuote(_ argument: String) -> String {
    "'" + argument.replacingOccurrences(of: "'", with: "'\"'\"'") + "'"
}

public func bracketIPv6(_ host: String) -> String { host.contains(":") ? "[\(host)]" : host }

public func validHost(_ value: String) -> Bool {
    if value.contains(":") {
        let fields = value.split(separator: "%", omittingEmptySubsequences: false)
        guard fields.count == 1 || (fields.count == 2 && validUser(String(fields[1]))) else { return false }
        var address = in6_addr()
        return String(fields[0]).withCString { inet_pton(AF_INET6, $0, &address) } == 1
    }
    return !value.isEmpty && !value.hasPrefix("-") && value.utf8.allSatisfy {
        asciiLetterOrDigit($0) || [UInt8(45), 46, 95].contains($0)
    }
}

private func validUser(_ value: String) -> Bool {
    !value.isEmpty && !value.hasPrefix("-") && value.utf8.allSatisfy {
        asciiLetterOrDigit($0) || [UInt8(45), 46, 95, 92].contains($0)
    }
}

private func asciiLetterOrDigit(_ byte: UInt8) -> Bool {
    (48...57).contains(byte) || (65...90).contains(byte) || (97...122).contains(byte)
}

private func validJump(_ value: String) -> Bool {
    let parts = value.split(separator: "@", omittingEmptySubsequences: false)
    guard parts.count <= 2, parts.count == 1 || validUser(String(parts[0])),
          let last = parts.last else { return false }
    if last.hasPrefix("["), let end = last.firstIndex(of: "]") {
        let host = String(last[last.index(after: last.startIndex)..<end])
        let suffix = last[last.index(after: end)...]
        return validHost(host) && (suffix.isEmpty || (suffix.first == ":" && validPort(suffix.dropFirst())))
    }
    let fields = last.split(separator: ":", omittingEmptySubsequences: false)
    return (fields.count == 1 || (fields.count == 2 && validPort(fields[1]))) && validHost(String(fields[0]))
}

private func validPort(_ value: Substring) -> Bool {
    guard let port = Int(value) else { return false }
    return (1...65535).contains(port)
}

public let toolSearchPath = ["/opt/homebrew/bin", "/usr/local/bin", "/opt/X11/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]

public func locate(_ command: String, alternatives: [String] = [], help: String? = nil) throws -> String {
    let path = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
    for candidate in [command] + alternatives {
        for directory in path + toolSearchPath where directory.hasPrefix("/") {
            let executable = directory + "/" + candidate
            if FileManager.default.isExecutableFile(atPath: executable) { return executable }
        }
    }
    throw ConnectionError.missingTool(help ?? "找不到 \(command)。请安装此工具后重试。")
}
