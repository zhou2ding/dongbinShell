import AppKit
import RemoteCore
import SwiftUI

struct ServerInfoButton: View {
    @CurrentPalette private var palette
    let profile: ConnectionProfile
    let socket: String
    @ViewState private var presented = false

    var body: some View {
        Button { presented.toggle() } label: {
            ViewThatFits(in: .horizontal) {
                Label("服务器信息", systemImage: "waveform.path.ecg").fixedSize()
                Image(systemName: "waveform.path.ecg")
            }
            .fontWeight(.medium)
            .foregroundStyle(palette.accent)
            .padding(.horizontal, 5).frame(minHeight: 22)
        }
        .buttonStyle(WorkbenchButtonStyle(selected: presented))
        .accessibilityLabel("服务器信息")
        .help("复制主机名和 IP，查看 CPU、内存与磁盘使用情况")
        .popover(isPresented: $presented, arrowEdge: .top) {
            ServerInfoPanel(profile: profile, probe: ServerProbe(host: profile.host, socket: socket))
        }
        .onDisappear { presented = false }
    }
}

private struct ServerInfoPanel: View {
    @CurrentPalette private var palette
    @Environment(\.interfaceSize) private var size
    let profile: ConnectionProfile
    let probe: ServerProbe
    @ViewState private var snapshot: ServerInfo?
    @ViewState private var updated: Date?
    @ViewState private var refreshing = true
    @ViewState private var refreshID = 0
    @ViewState private var failure: String?
    @ViewState private var copied: String?
    @ViewState private var asking = false
    @ViewState private var querying = false
    @ViewState private var exitIP: String?
    @ViewState private var exitFailure: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "server.rack").foregroundStyle(palette.accent)
                Text("服务器信息").fontWeight(.semibold)
                Spacer()
                if let os = snapshot?.system, !os.isEmpty {
                    Text(os == "Darwin" ? "macOS" : os).font(size.label).foregroundStyle(palette.muted)
                }
                Button { refreshID += 1 } label: {
                    Image(systemName: "arrow.clockwise").frame(width: 24, height: 24)
                }
                .buttonStyle(WorkbenchButtonStyle())
                .accessibilityLabel("刷新服务器信息").help("立即刷新").disabled(refreshing)
            }
            .font(size.heading)
            VStack(spacing: 1) {
                if !profile.name.isEmpty { copyRow("连接名称", profile.name) }
                if ServerAddress(profile.host) == nil { copyRow("连接地址", profile.host) }
                copyRow("主机名", snapshot?.hostname)
                ipRow(isPublic: true)
                ipRow(isPublic: false)
                if let exitIP { copyRow("公网出口", exitIP) }
                else {
                    HStack {
                        if let exitFailure {
                            Text(exitFailure).font(size.detail).foregroundStyle(palette.error)
                        }
                        Spacer(minLength: 0)
                        Button(querying ? "正在查询…" : "查询公网出口…") { asking = true }
                            .font(size.label).foregroundStyle(palette.accent)
                            .buttonStyle(.plain).disabled(querying)
                    }
                    .padding(.horizontal, 6).frame(minHeight: size.rowHeight)
                }
            }
            Divider()
            VStack(alignment: .leading, spacing: 13) {
                metric("CPU", symbol: "cpu", fraction: snapshot?.cpu, tint: palette.accent)
                    .help("约 1 秒内所有逻辑处理器的平均使用率")
                metric("内存", symbol: "memorychip", usage: snapshot?.memory, tint: palette.iris)
                    .help(snapshot?.system == "Darwin" ? "估算值，扣除空闲和非活跃页" : "总内存减去可用内存")
                let disks = snapshot?.disks ?? []
                if disks.isEmpty {
                    metric("磁盘", symbol: "internaldrive", tint: palette.jade)
                } else if disks.count <= 2 {
                    diskList(disks)
                } else {
                    ScrollView {
                        VStack(spacing: 13) { diskList(disks) }.padding(.trailing, 8)
                    }
                    .frame(height: size.rowHeight * 3 + 6)
                }
            }
            .padding(.horizontal, 6)
            Divider()
            HStack(spacing: 6) {
                if let failure {
                    Image(systemName: "exclamationmark.triangle")
                    Text(failure).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("重试") { refreshID += 1 }.buttonStyle(.borderless)
                } else {
                    if let copied {
                        Label("已复制 \(copied)", systemImage: "checkmark").foregroundStyle(palette.jade)
                            .lineLimit(1).truncationMode(.middle)
                    } else if let updated {
                        Text("更新于 \(updated.formatted(date: .omitted, time: .standard))").monospacedDigit()
                    } else {
                        ProgressView().controlSize(.small)
                        Text("正在读取服务器信息…")
                    }
                    Spacer()
                    Text("每 5 秒刷新")
                }
            }
            .frame(minHeight: 18).font(size.detail)
            .foregroundStyle(failure == nil ? palette.muted : palette.error)
        }
        .padding(16).frame(width: 410)
        .font(size.body).foregroundStyle(palette.text).background(palette.terminal)
        .task(id: refreshID) { await monitor() }
        .task(id: copied) {
            guard copied != nil else { return }
            try? await Task.sleep(for: .seconds(1.4))
            if !Task.isCancelled { copied = nil }
        }
        .alert("查询公网出口 IP？", isPresented: $asking) {
            Button("取消", role: .cancel) {}
            Button("查询") { querying = true }
        } message: {
            Text("将由这台服务器通过 HTTPS 访问 api64.ipify.org 一次。该服务会看到服务器的出口 IP。经 NAT 或代理时，出口 IP 可能与 SSH 连接地址不同。")
        }
        .task(id: querying) {
            guard querying else { return }
            exitFailure = nil
            do { exitIP = try await probe.publicExitIP() }
            catch { if !Task.isCancelled { exitFailure = error.localizedDescription } }
            querying = false
        }
    }

    private func monitor() async {
        while !Task.isCancelled {
            refreshing = true
            failure = nil
            let next = ContinuousClock.now + .seconds(5)
            do {
                let result = try await probe.snapshot()
                try Task.checkCancellation()
                snapshot = result
                updated = Date()
                refreshing = false
                try await Task.sleep(until: next, clock: .continuous)
            } catch {
                guard !Task.isCancelled else { return }
                snapshot = nil
                failure = error.localizedDescription
                refreshing = false
                return
            }
        }
    }

    private func ipRow(isPublic: Bool) -> some View {
        let label = isPublic ? "公网 IP" : "内网 IP"
        let found = snapshot?.addresses.filter { $0.isPublic == isPublic } ?? []
        let target = ServerAddress(profile.host)
        let fallback = target?.isPublic == isPublic && !found.contains(where: { $0 == target })
        let values = found.map(\.value)
        let connection = fallback ? target?.value : nil
        return VStack(spacing: 1) {
            if !values.isEmpty || connection == nil {
                copyRow(label, values.first, others: Array(values.dropFirst()))
            }
            if let connection { copyRow(label, connection, note: "连接目标") }
        }
    }

    private func copyRow(_ title: String, _ value: String?, note: String? = nil, others: [String] = []) -> some View {
        return HStack(spacing: 4) {
            Button {
                if let value { copy(value) }
            } label: {
                HStack(spacing: 7) {
                    Text(title).foregroundStyle(palette.muted).frame(width: 69, alignment: .leading)
                    Text(value ?? (refreshing ? "读取中…" : "未获取"))
                        .font(size.label.monospaced()).lineLimit(1).truncationMode(.middle)
                        .foregroundStyle(value == nil ? palette.muted : palette.text)
                    Spacer(minLength: 0)
                    if let note { Text(note).foregroundStyle(palette.muted).font(size.detail) }
                    if value != nil {
                        Image(systemName: copied == value ? "checkmark" : "doc.on.doc")
                            .foregroundStyle(copied == value ? palette.jade : palette.accent)
                    }
                }
                .padding(.horizontal, 6).frame(height: size.rowHeight)
            }
            .buttonStyle(WorkbenchButtonStyle()).disabled(value == nil)
            .accessibilityLabel(value == nil ? title : "复制\(title)")
            .accessibilityValue(copied != nil && copied == value ? "已复制" : value ?? "未获取")
            .help(value.map { "点击复制\($0)" } ?? "未获取")
            if !others.isEmpty {
                Menu("+\(others.count)") {
                    ForEach(others, id: \.self) { address in
                        Button("复制 \(address)") { copy(address) }
                    }
                }
                .menuStyle(.borderlessButton).fixedSize()
                .accessibilityLabel("其他\(title)")
            }
        }
    }

    private func copy(_ value: String, to clipboard: NSPasteboard = .general) {
        clipboard.clearContents()
        if clipboard.setString(value, forType: .string) { copied = value }
    }

    private func diskList(_ disks: [ServerDisk]) -> some View {
        ForEach(disks) { disk in
            metric("磁盘 \(disk.mount)", symbol: "internaldrive", usage: disk.usage, tint: palette.jade)
                .help(disk.mount)
        }
    }

    private func metric(_ title: String, symbol: String, fraction: Double? = nil,
                        usage: ServerUsage? = nil, tint: Color) -> some View {
        let ratio = usage?.fraction ?? fraction
        let text = ratio?.formatted(.percent.precision(.fractionLength(1))) ?? "—"
        return VStack(spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: symbol).foregroundStyle(tint).frame(width: 18)
                Text(title).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                if let usage {
                    Text("\(capacity(usage.usedKiB)) / \(capacity(usage.totalKiB))")
                        .foregroundStyle(palette.muted).font(size.detail).fixedSize()
                }
                Text(text).fontWeight(.semibold).fixedSize()
            }
            .font(size.label).monospacedDigit()
            GeometryReader { proxy in
                Capsule().fill(palette.border.opacity(0.42))
                    .overlay(alignment: .leading) {
                        if let ratio {
                            Capsule().fill(ratio >= 0.9 ? palette.error : tint)
                                .frame(width: proxy.size.width * ratio)
                        }
                    }
            }
            .frame(height: 5)
        }
        .accessibilityElement(children: .combine)
    }

    private func capacity(_ kib: UInt64) -> String {
        let gib = Double(kib) / 1_048_576
        let scale = gib >= 1024 ? gib / 1024 : gib < 1 ? gib * 1024 : gib
        let unit = gib >= 1024 ? "TiB" : gib < 1 ? "MiB" : "GiB"
        return scale.formatted(.number.precision(.fractionLength(0...1))) + " " + unit
    }
}
