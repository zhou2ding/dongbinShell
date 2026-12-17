import Darwin
import Foundation

public enum ServerProbeError: LocalizedError {
    case unsupported, unavailable, timedOut, exitIP

    public var errorDescription: String? {
        switch self {
        case .unsupported: "服务器未返回可识别的数据，请确认允许执行远程 shell 命令。"
        case .unavailable: "无法读取服务器信息，请检查 SSH 连接和远程命令权限。"
        case .timedOut: "读取超时，请稍后重试。"
        case .exitIP: "未能查询出口 IP，请检查服务器上的 curl 和网络。"
        }
    }
}

public struct ServerProbe: Sendable {
    private let host: String
    private let socket: String

    public init(host: String, socket: String) {
        self.host = host
        self.socket = socket
    }

    public func snapshot() async throws -> ServerInfo {
        try await ServerInfo(output: Self.run(channel(script: Self.snapshotScript)))
    }

    public func publicExitIP() async throws -> String {
        // Only run this separate request on an explicit click, never during refresh.
        let script = #"printf 'DBS-EGRESS '; curl -q -fsS --max-time 5 https://api64.ipify.org; printf '\n'"#
        let output = try await Self.run(channel(script: script))
        guard let entry = output.split(whereSeparator: \.isNewline).last(where: { $0.hasPrefix("DBS-EGRESS ") }),
              let ip = ServerAddress(String(entry.dropFirst("DBS-EGRESS ".count))), ip.isPublic else {
            throw ServerProbeError.exitIP
        }
        return ip.value
    }

    func channel(script: String) -> LaunchCommand {
        // The open master already knows the user, port, aliases and jump hosts.
        // Never re-run a configured RemoteCommand or fall back to another login.
        LaunchCommand("/usr/bin/ssh", ["-F", "/dev/null", "-n", "-T", "-o", "BatchMode=yes",
                      "-o", "ControlMaster=no", "-o", "ProxyCommand=/usr/bin/false", "-S", socket,
                      "--", host, "/bin/sh -c " + shellQuote(script)])
    }

    // Bound memory and latency even when a remote command hangs or emits arbitrary output.
    @concurrent
    static func run(_ command: LaunchCommand, timeout: Duration = .seconds(9)) async throws -> String {
        try Task.checkCancellation()
        let child = Process()
        let pipe = Pipe()
        child.executableURL = URL(fileURLWithPath: command.executable)
        child.arguments = command.arguments
        child.standardInput = FileHandle.nullDevice
        child.standardError = FileHandle.nullDevice
        child.standardOutput = pipe
        let fd = pipe.fileHandleForReading.fileDescriptor
        guard fcntl(fd, F_SETFL, O_NONBLOCK) != -1 else { throw ServerProbeError.unavailable }
        try child.run()
        defer { if child.isRunning { child.terminate() } }
        let deadline = ContinuousClock.now + timeout
        var result = Data()
        var buffer = [UInt8](repeating: 0, count: 8192)
        while ContinuousClock.now < deadline {
            try Task.checkCancellation()
            let count = Darwin.read(fd, &buffer, buffer.count)
            if count > 0 {
                guard result.count + count <= 65536 else { throw ServerProbeError.unsupported }
                result.append(contentsOf: buffer.prefix(count))
                continue
            }
            if count == 0 && !child.isRunning {
                guard child.terminationStatus == 0 else { throw ServerProbeError.unavailable }
                return String(decoding: result, as: UTF8.self)
            }
            if count < 0 && errno != EAGAIN && errno != EINTR { throw ServerProbeError.unavailable }
            try await Task.sleep(for: .milliseconds(75))
        }
        throw ServerProbeError.timedOut
    }

    static let snapshotScript = #"""
    export LC_ALL=C
    PATH=/usr/bin:/bin:/usr/sbin:/sbin:$PATH
    os=$(uname -s)
    printf '\nDBS-INFO-1\nos %s\nname %s\n' "$os" "$(hostname || uname -n)"
    printf '%s\n' "$SSH_CONNECTION" | awk 'NF == 4 {print "ip", $3}'
    if addresses=$(ip -o addr show scope global 2>/dev/null) && [ -n "$addresses" ]; then
        printf '%s\n' "$addresses" | awk '$3=="inet" || $3=="inet6" {split($4,a,"/"); print "ip",a[1]}'
    elif command -v ifconfig >/dev/null 2>&1; then
        ifconfig -a | awk '$1=="inet" || $1=="inet6" {sub(/^addr:/,"",$2); print "ip",$2}'
    else
        hostname -I | awk '{for(i=1;i<=NF;i++) print "ip",$i}'
    fi
    case "$os" in
        Linux)
            head -n 1 /proc/stat
            awk '/^(MemTotal|MemAvailable|MemFree|Buffers|Cached|SReclaimable|Shmem):/ {print $1,$2}' /proc/meminfo
            sleep 1
            head -n 1 /proc/stat
            ;;
        Darwin)
            top -l 2 -s 1 -n 0 | awk '/^CPU usage:/ {gsub(/%/,"",$7); idle=$7; n++} END {if (n==2) print "idle",idle}'
            sysctl -n hw.memsize | awk '{printf "MemTotal: %.0f\n",$1/1024}'
            vm_stat | awk '/page size of/ {k=$8/1024} /^Pages (free|inactive):/ {n+=$3} END {if (k>0) printf "MemAvailable: %.0f\n",k*n}'
            ;;
    esac
    (df -kPl 2>/dev/null || df -kP) | awk '
        $5 ~ /^[0-9]+%$/ && ($6=="/" || index($1,"/dev/")==1 || index($1,"/")>1) {
            if ($6 ~ /^\/(System\/Volumes\/|private\/var\/run\/|var\/lib\/(kubelet|docker|containerd)\/)/ && $6!="/System/Volumes/Data") next
            if ($6 ~ /^\/etc\/(hosts|hostname|resolv.conf)$/) next
            used=$3; total=$2
            for(i=0;i<5;i++) sub(/^[^[:space:]]+[[:space:]]+/,"")
            printf "disk\t%s\t%s\t%s\n",used,total,$0
        }'
    printf 'DBS-END\n'
    """#
}
