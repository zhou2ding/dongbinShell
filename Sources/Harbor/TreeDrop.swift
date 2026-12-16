import RemoteCore
import SwiftUI

enum TreeRow: Hashable {
    case folder(String)
    case connection(UUID, group: String)

    var path: String {
        switch self {
        case .folder(let path), .connection(_, let path): path
        }
    }

    var isFolder: Bool {
        if case .folder = self { return true }
        return false
    }
}

struct TreeBounds: PreferenceKey {
    static let defaultValue: [TreeRow: CGRect] = [:]
    static func reduce(value: inout [TreeRow: CGRect], nextValue: () -> [TreeRow: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    func treeBounds(_ row: TreeRow) -> some View {
        background {
            GeometryReader { geometry in
                Color.clear.preference(key: TreeBounds.self, value: [row: geometry.frame(in: .named("folderTree"))])
            }
        }
    }
}

/// Both the preview and the final move use the same hit test, including the space between rows.
struct TreeDrop {
    enum Action {
        case folder(String, parent: String, at: Insertion<String>)
        case connection(UUID, group: String, at: Insertion<UUID>)
    }

    let action: Action
    let highlight: String?
    let line: CGRect?

    private init(_ action: Action, inside path: String) {
        self.action = action
        highlight = path
        line = nil
    }

    private init(_ action: Action, row: CGRect, y: CGFloat) {
        self.action = action
        highlight = nil
        line = CGRect(x: row.minX, y: y - 1, width: row.width, height: 2)
    }

    static func resolve(_ source: TreeRow, at point: CGPoint, frames: [TreeRow: CGRect],
                        folders: ConnectionFolders, searching: Bool) -> TreeDrop? {
        // At a folder/connection boundary prefer the matching row so a gap cannot
        // unexpectedly file a connection in the next folder. Break ties by screen order.
        let nearby = frames.lazy.filter {
            point.y >= $0.value.minY - 4 && point.y <= $0.value.maxY + 4
        }
        guard point.x >= 0, point.y >= 0,
              let (target, rect) = nearby.min(by: { lhs, rhs in
                  if lhs.key.isFolder != rhs.key.isFolder { return lhs.key.isFolder == source.isFolder }
                  return (abs(lhs.value.midY - point.y), lhs.value.minY) < (abs(rhs.value.midY - point.y), rhs.value.minY)
              }), point.x <= rect.maxX + 7 else { return nil }
        let before = point.y < rect.midY
        let y = before ? rect.minY - 1 : rect.maxY + 1
        switch (source, target) {
        case let (.connection(id, _), .connection(anchor, parent)):
            guard !searching, id != anchor else { return nil }
            return TreeDrop(.connection(id, group: parent, at: before ? .before(anchor) : .after(anchor)),
                            row: rect, y: y)
        case let (.connection(id, group), .folder(path)):
            guard group != path else { return nil }
            return TreeDrop(.connection(id, group: path, at: .end), inside: path)
        case let (.folder(path), .folder(anchor)):
            guard !searching, path != anchor else { return nil }
            let parent = ConnectionFolders.parent(anchor)
            if abs(point.y - rect.midY) < rect.height * 0.25 {
                guard !anchor.isEmpty, ConnectionFolders.parent(path) != anchor,
                      folders.canMoveFolder(path, to: anchor) else { return nil }
                return TreeDrop(.folder(path, parent: anchor, at: .end), inside: anchor)
            }
            guard folders.canMoveFolder(path, to: parent) else { return nil }
            let bottom = subtreeBottom(anchor, frames: frames)
            return TreeDrop(.folder(path, parent: parent, at: before ? .before(anchor) : .after(anchor)),
                            row: rect, y: before ? y : bottom + 1)
        case let (.folder(path), .connection(_, group)):
            // The bottom edge of the last visible connection is also the end of its folder.
            let parent = ConnectionFolders.parent(group)
            guard !searching, path != group, point.y >= rect.maxY - 6,
                  rect.maxY == subtreeBottom(group, frames: frames),
                  folders.canMoveFolder(path, to: parent) else { return nil }
            let header = frames[.folder(group)] ?? rect
            return TreeDrop(.folder(path, parent: parent, at: .after(group)), row: header, y: y)
        }
    }

    private static func subtreeBottom(_ path: String, frames: [TreeRow: CGRect]) -> CGFloat {
        frames.reduce(0) { bottom, pair in
            let group = pair.key.path
            return group == path || group.hasPrefix(path + "/") ? max(bottom, pair.value.maxY) : bottom
        }
    }
}
