import AppKit
import RemoteCore
import SwiftUI

struct RemoteFileEditor: View {
    @Environment(\.interfaceSize) private var interfaceSize
    @CurrentPalette private var palette
    @ObservedObject var session: TerminalSession
    let path: String
    @Environment(\.dismiss) private var dismiss
    @ViewState private var original: RemoteTextDocument?
    @ViewState private var text = ""
    @ViewState private var busy = true
    @ViewState private var saved = false
    @ViewState private var discardConfirmation = false
    @ViewState private var failure: String?

    private var dirty: Bool { original.map { $0.text != text } ?? false }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                Text((path as NSString).lastPathComponent).font(.title2.weight(.semibold)).lineLimit(1)
                Text(path).font(interfaceSize.label.monospaced())
                    .foregroundStyle(palette.muted).lineLimit(1).truncationMode(.middle)
            }
            .padding(15)
            Divider()
            if original != nil {
                TextEditor(text: $text)
                    .font(interfaceSize.heading.monospaced())
                    .accessibilityLabel("远程文件内容")
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .disabled(busy)
                    .frame(maxHeight: .infinity)
                    .background(palette.terminal)
            } else if busy {
                ProgressView("正在读取远程文件…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Spacer()
            }
            if let failure {
                Label(failure, systemImage: "exclamationmark.circle")
                    .foregroundStyle(palette.error).font(interfaceSize.label)
                    .padding(.horizontal, 15).padding(.vertical, 10)
            }
            Divider()
            HStack {
                if busy, original != nil { ProgressView().controlSize(.small); Text("正在保存…") }
                else if dirty { Text("有未保存的修改") }
                else if saved { Text("已保存到服务器") }
                Spacer()
                if original != nil {
                    Button("另存为本地副本…", action: saveCopy).disabled(busy)
                }
                Button("关闭", action: close).keyboardShortcut(.cancelAction)
                    .disabled(busy && original != nil)
                Button("保存到服务器", action: save)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut("s", modifiers: .command)
                    .disabled(busy || !dirty || !session.fileAccess)
            }
            .font(interfaceSize.label)
            .padding(12)
        }
        .frame(minWidth: 615, idealWidth: 710, minHeight: 415, idealHeight: 526)
        .background(palette.sidebar)
        .interactiveDismissDisabled(dirty || busy)
        .confirmationDialog("关闭并放弃修改？", isPresented: $discardConfirmation) {
            Button("放弃修改", role: .destructive) { dismiss() }
            Button("继续编辑", role: .cancel) {}
        }
        .task { await load() }
    }

    private func load() async {
        defer { busy = false }
        do {
            let command = try session.sftpCommand()
            let target = path
            let value = try await Task.detached(priority: .userInitiated) {
                try SFTP(command: command).readText(target)
            }.value
            original = value
            text = value.text
        } catch { failure = error.localizedDescription }
    }

    private func save() {
        guard !busy, let original, dirty else { return }
        let command: LaunchCommand
        do { command = try session.sftpCommand() } catch { failure = error.localizedDescription; return }
        let draft = text
        let target = path
        saved = false
        busy = true
        failure = nil
        Task {
            defer { busy = false }
            do {
                let value = try await Task.detached(priority: .userInitiated) {
                    try SFTP(command: command).saveText(draft, to: target, replacing: original)
                }.value
                self.original = value
                text = value.text
                saved = true
            } catch { failure = error.localizedDescription }
        }
    }

    private func close() {
        if dirty { discardConfirmation = true }
        else { dismiss() }
    }

    private func saveCopy() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = (path as NSString).lastPathComponent
        guard panel.runModal() == .OK, let file = panel.url else { return }
        do { try Data(text.utf8).write(to: file, options: .atomic) }
        catch { failure = error.localizedDescription }
    }
}
