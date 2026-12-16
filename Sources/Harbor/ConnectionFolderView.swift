import RemoteCore
import SwiftUI

enum FolderAction: Identifiable {
    case create(String), rename(String)
    var id: String {
        switch self {
        case .create(let parent): return "create:" + parent
        case .rename(let path): return "rename:" + path
        }
    }
}

struct FolderForm: View {
    @Environment(\.interfaceSize) private var interfaceSize
    @CurrentPalette private var palette
    let action: FolderAction
    let workspace: Workspace
    @Environment(\.dismiss) private var dismiss
    @ViewState private var name = ""
    @ViewState private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            switch action {
            case .create(let parent):
                Text(parent.isEmpty ? "新建文件夹" : "新建子文件夹").font(.title2.bold())
                if !parent.isEmpty { Label(parent, systemImage: "folder") }
            case .rename(let path):
                Text("重命名文件夹").font(.title2.bold())
                Label(path, systemImage: "folder")
            }
            TextField("文件夹名称", text: $name).focused($focused)
            if let error { Text(error).foregroundStyle(palette.error).font(interfaceSize.label) }
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("确定") {
                    do {
                        try workspace.editFolders { folders, profiles in
                            switch action {
                            case .create(let parent): try folders.create(in: parent, name: name)
                            case .rename(let path): try folders.rename(path, to: name, profiles: &profiles)
                            }
                        }
                        dismiss()
                    } catch { self.error = error.localizedDescription }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(22)
        .frame(width: 365)
        .onAppear {
            if case .rename(let path) = action { name = ConnectionFolders.label(path) }
            focused = true
        }
    }
}

struct FolderHeader: View {
    @Environment(\.interfaceSize) private var interfaceSize
    @CurrentPalette private var palette
    let path: String
    let expanded: Bool
    let searching: Bool
    let workspace: Workspace
    let edit: (FolderAction) -> Void
    let remove: () -> Void
    let targeted: Bool
    let siblings: [String]

    private func neighbor(_ offset: Int) -> String? {
        guard let index = siblings.firstIndex(of: path), siblings.indices.contains(index + offset) else { return nil }
        return siblings[index + offset]
    }

    var body: some View {
        Button {
            if !searching { workspace.toggleFolder(path) }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: expanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 10, weight: .semibold)).foregroundStyle(palette.muted)
                    .frame(width: 10)
                Image(systemName: "folder.fill").foregroundStyle(palette.folder).accessibilityHidden(true)
                Text(ConnectionFolders.label(path)).fontWeight(.medium).lineLimit(1)
                Spacer()
            }
            .font(interfaceSize.body)
            .padding(.horizontal, 5).frame(height: interfaceSize.rowHeight)
        }
        .buttonStyle(WorkbenchButtonStyle(selected: targeted))
        .accessibilityValue(expanded ? "已展开" : "已折叠")
        .help(path.isEmpty ? ConnectionFolders.defaultName : path)
        .contextMenu {
            Button("新建连接…") {
                var draft = ConnectionProfile()
                draft.group = path
                workspace.edit = draft
            }
            Button(path.isEmpty ? "新建文件夹…" : "新建子文件夹…") { edit(.create(path)) }
            if !searching {
                Divider()
                Button("上移") {
                    if let target = neighbor(-1) { workspace.moveFolder(path, to: ConnectionFolders.parent(path), at: .before(target)) }
                }.disabled(neighbor(-1) == nil)
                Button("下移") {
                    if let target = neighbor(1) { workspace.moveFolder(path, to: ConnectionFolders.parent(path), at: .after(target)) }
                }.disabled(neighbor(1) == nil)
            }
            if !path.isEmpty {
                Divider()
                Button("重命名…") { edit(.rename(path)) }
                Divider()
                Button("删除文件夹…", role: .destructive, action: remove)
            }
        }
    }
}
