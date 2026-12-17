import Darwin
import Foundation

/// Only ordinary unicast addresses are candidates for copying as a server IP.
public struct ServerAddress: Equatable, Sendable {
    public let value: String
    public let isPublic: Bool

    public init?(_ source: String) {
        guard source.utf8.count <= 45, !source.utf8.contains(0) else { return nil }
        var v4 = in_addr()
        var v6 = in6_addr()
        if inet_pton(AF_INET, source, &v4) == 1 {
            let bytes = withUnsafeBytes(of: v4) { Array($0) }
            switch (bytes[0], bytes[1], bytes[2]) {
            case (10, _, _), (172, 16...31, _), (192, 168, _), (100, 64...127, _):
                // Include carrier-grade NAT addresses in the internal group.
                isPublic = false
            case (0, _, _), (127, _, _), (169, 254, _), (224..., _, _),
                 (192, 0, 0), (192, 0, 2), (192, 88, 99), (198, 18...19, _),
                 (198, 51, 100), (203, 0, 113):
                return nil
            default: isPublic = true
            }
            value = source
        } else if inet_pton(AF_INET6, source, &v6) == 1 {
            let bytes = withUnsafeBytes(of: v6) { Array($0) }
            if bytes.prefix(10).allSatisfy({ $0 == 0 }), bytes[10] == 255, bytes[11] == 255 {
                guard let mapped = ServerAddress(bytes.suffix(4).map(String.init).joined(separator: ".")) else { return nil }
                self = mapped
                return
            }
            let ula = bytes[0] & 0xfe == 0xfc
            guard ula || bytes[0] & 0xe0 == 0x20,
                  !bytes.starts(with: [0x20, 0x01, 0x0d, 0xb8]),
                  !(bytes[0] == 0x3f && bytes[1] == 0xff && bytes[2] < 0x10) else { return nil }
            var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
            guard inet_ntop(AF_INET6, &v6, &buffer, socklen_t(buffer.count)) != nil else { return nil }
            value = String(cString: buffer)
            isPublic = !ula
        } else { return nil }
    }
}

public struct ServerUsage: Sendable, Equatable {
    public let usedKiB: UInt64
    public let totalKiB: UInt64
    public var fraction: Double { Double(usedKiB) / Double(totalKiB) }

    init?(used: UInt64, total: UInt64) {
        guard total > 0, used <= total, total <= UInt64(Int64.max) / 1024 else { return nil }
        usedKiB = used
        totalKiB = total
    }
}

public struct ServerDisk: Sendable, Identifiable {
    public let mount: String
    public let usage: ServerUsage
    public var id: String { mount }
}

public struct ServerInfo: Sendable {
    public let system: String
    public private(set) var hostname: String?
    public private(set) var addresses: [ServerAddress] = []
    public private(set) var cpu: Double?
    public private(set) var memory: ServerUsage?
    public private(set) var disks: [ServerDisk] = []

    public init(output: String) throws {
        // Ignore login banners from remote shell startup files.
        let lines = output.split(whereSeparator: \.isNewline)
        guard let start = lines.firstIndex(of: "DBS-INFO-1"),
              let end = lines[(start + 1)...].firstIndex(of: "DBS-END"),
              let os = lines[(start + 1)..<end].first, os.hasPrefix("os ") else {
            throw ServerProbeError.unsupported
        }
        system = String(os.dropFirst(3).prefix(32))
        guard validHost(system) else { throw ServerProbeError.unsupported }
        var ticks: [[UInt64]] = []
        var mem: [String: UInt64] = [:]
        for line in lines[(start + 1)..<end] {
            let fields = line.split(maxSplits: 9, whereSeparator: \.isWhitespace)
            guard fields.count >= 2 else { continue }
            let value = String(fields[1])
            switch fields[0] {
            case "name":
                if fields.count == 2, value.utf8.count <= 255, validHost(value) { hostname = value }
            case "ip":
                if fields.count == 2, let address = ServerAddress(value), !addresses.contains(address), addresses.count < 128 {
                    addresses.append(address)
                }
            case "cpu":
                let numbers = fields.dropFirst().prefix(8).map { UInt64($0) }
                if numbers.count >= 4, !numbers.contains(nil) { ticks.append(numbers.compactMap { $0 }) }
            case "idle":
                if let idle = Double(value), (0...100).contains(idle) { cpu = (100 - idle) / 100 }
            case "MemTotal:", "MemAvailable:", "MemFree:", "Buffers:", "Cached:", "SReclaimable:", "Shmem:":
                if let n = UInt64(value), n < (1 << 54) { mem[String(fields[0])] = n }
            case "disk":
                let parts = line.split(separator: "\t", maxSplits: 3)
                guard parts.count == 4, let used = UInt64(parts[1]), let total = UInt64(parts[2]),
                      let usage = ServerUsage(used: used, total: total) else { continue }
                let path = String(parts[3])
                guard path.hasPrefix("/"), path.utf8.count <= 1024,
                      path.rangeOfCharacter(from: .controlCharacters) == nil,
                      !disks.contains(where: { $0.mount == path }), disks.count < 128 else { continue }
                disks.append(ServerDisk(mount: path, usage: usage))
            default: continue
            }
        }
        // Linux includes guest time in user/nice. Only the first eight counters count.
        if ticks.count == 2, ticks[0].count == ticks[1].count {
            let delta = zip(ticks[0], ticks[1]).map { Double($1) - Double($0) }
            let total = delta.reduce(0, +)
            let idle = delta[3] + (delta.count > 4 ? delta[4] : 0)
            if total > 0, delta.allSatisfy({ $0 >= 0 }) { cpu = (total - idle) / total }
        }
        if let total = mem["MemTotal:"] {
            var available = mem["MemAvailable:"]
            if available == nil, let free = mem["MemFree:"] {
                let cached = (mem["Cached:"] ?? 0) + (mem["SReclaimable:"] ?? 0)
                available = free + (mem["Buffers:"] ?? 0) + cached - min(cached, mem["Shmem:"] ?? 0)
            }
            if let available, available <= total {
                memory = ServerUsage(used: total - available, total: total)
            }
        }
        disks.sort { $0.mount < $1.mount }
    }
}
