import RemoteCore
import SwiftUI

struct FolderBounds: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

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
            if let error { Text(error).foregroundStyle(Surface.error).font(.callout) }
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
    let path: String
    let expanded: Bool
    let searching: Bool
    let workspace: Workspace
    let edit: (FolderAction) -> Void
    let remove: () -> Void
    let targeted: Bool

    var body: some View {
        Button {
            if !searching { workspace.toggleFolder(path) }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: expanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 8, weight: .semibold)).foregroundStyle(Surface.muted)
                    .frame(width: 10)
                Image(systemName: "folder.fill").foregroundStyle(Surface.folder).accessibilityHidden(true)
                Text(ConnectionFolders.label(path)).fontWeight(.medium).lineLimit(1)
                Spacer()
            }
            .font(.system(size: 11))
            .padding(.horizontal, 5).frame(height: 24)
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
            if !path.isEmpty {
                Button("重命名…") { edit(.rename(path)) }
                Divider()
                Button("删除文件夹…", role: .destructive, action: remove)
            }
        }
        .background {
            GeometryReader { geometry in
                Color.clear.preference(key: FolderBounds.self, value: [path: geometry.frame(in: .named("folderTree"))])
            }
        }
    }
}
