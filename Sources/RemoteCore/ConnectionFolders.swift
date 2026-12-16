import Foundation

/// An insertion point is defined after taking out the dragged item, in either direction.
public enum Insertion<Key: Equatable>: Equatable {
    case before(Key), after(Key), end

    func inserting(_ item: Key, into items: [Key]) -> [Key]? {
        var result = items.filter { $0 != item }
        switch self {
        case .before(let anchor), .after(let anchor):
            guard let index = result.firstIndex(of: anchor) else { return nil }
            result.insert(item, at: self == .before(anchor) ? index : index + 1)
        case .end:
            result.append(item)
        }
        return result
    }
}

/// The empty path is the permanent destination for ungrouped connections.
public struct ConnectionFolders: Equatable, Sendable {
    public static let defaultName = "已保存的连接"
    public private(set) var paths: Set<String> = [""]
    public private(set) var manualOrder: [String] = []
    public var collapsed: Set<String> = []

    public init(profiles: [ConnectionProfile] = [], extra: [String] = [], order: [String] = []) {
        for path in extra + profiles.map(\.group) { include(path) }
        var seen = Set<String>()
        manualOrder = order.filter { paths.contains($0) && seen.insert($0).inserted }
    }

    public static func canonical(_ path: String) -> String {
        path.split(separator: "/").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }.joined(separator: "/")
    }

    public static func parent(_ path: String) -> String {
        guard let slash = path.lastIndex(of: "/") else { return "" }
        return String(path[..<slash])
    }

    public static func label(_ path: String) -> String {
        path.split(separator: "/").last.map(String.init) ?? defaultName
    }

    public mutating func include(_ path: String) {
        var item = Self.canonical(path)
        while paths.insert(item).inserted { item = Self.parent(item) }
    }

    public mutating func reveal(_ path: String) {
        var item = path
        repeat {
            collapsed.remove(item)
            item = Self.parent(item)
        } while !item.isEmpty
    }

    private func destination(parent: String, name: String, replacing old: String? = nil) throws -> String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard paths.contains(parent), !name.isEmpty, !name.contains("/"),
              !name.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
              !(parent.isEmpty && name == Self.defaultName) else {
            throw ConnectionError.invalid("请填写文件夹名称，不能包含 / 或使用默认文件夹名称。")
        }
        let path = parent.isEmpty ? name : parent + "/" + name
        guard !paths.contains(path) || path == old else {
            throw ConnectionError.invalid("同一级已有这个名称的文件夹。")
        }
        return path
    }

    public mutating func create(in parent: String, name: String) throws {
        let path = try destination(parent: parent, name: name)
        paths.insert(path)
        reveal(path)
    }

    public mutating func rename(_ path: String, to name: String, profiles: inout [ConnectionProfile]) throws {
        guard !path.isEmpty, paths.contains(path) else { throw ConnectionError.invalid("无法重命名此文件夹。") }
        let new = try destination(parent: Self.parent(path), name: name, replacing: path)
        remapSubtree(path, to: new, profiles: &profiles)
    }

    private mutating func remapSubtree(_ path: String, to new: String, profiles: inout [ConnectionProfile]) {
        guard path != new else { return }
        func remap(_ value: String) -> String {
            value == path || value.hasPrefix(path + "/") ? new + value.dropFirst(path.count) : value
        }
        paths = Set(paths.map(remap))
        collapsed = Set(collapsed.map(remap))
        manualOrder = manualOrder.map(remap)
        for i in profiles.indices { profiles[i].group = remap(profiles[i].group) }
    }

    public mutating func remove(_ path: String, profiles: inout [ConnectionProfile]) {
        guard !path.isEmpty, paths.contains(path) else { return }
        let removed = paths.filter { $0 == path || $0.hasPrefix(path + "/") }
        paths.subtract(removed)
        manualOrder.removeAll(where: removed.contains)
        collapsed.subtract(removed)
        for i in profiles.indices where removed.contains(profiles[i].group) {
            profiles[i].group = ""
            collapsed.remove("")
        }
    }

    public mutating func move(_ id: UUID, to path: String, profiles: inout [ConnectionProfile]) throws {
        guard paths.contains(path), let i = profiles.firstIndex(where: { $0.id == id }) else {
            throw ConnectionError.invalid("找不到连接或文件夹。")
        }
        profiles[i].group = path
        reveal(path)
    }

    public func canMoveFolder(_ path: String, to parent: String) -> Bool {
        guard paths.contains(path), paths.contains(parent) else { return false }
        if path.isEmpty { return parent.isEmpty }
        return parent != path && !parent.hasPrefix(path + "/")
    }

    public mutating func moveFolder(_ path: String, to parent: String, at position: Insertion<String>,
                                    profiles: inout [ConnectionProfile]) throws {
        guard canMoveFolder(path, to: parent) else { return }
        let siblings = ordered.filter { Self.parent($0) == parent }
        guard let next = position.inserting(path, into: siblings), next != siblings else { return }
        let new = path.isEmpty ? "" : try destination(parent: parent, name: Self.label(path), replacing: path)
        manualOrder.removeAll { $0 == path || Self.parent($0) == parent }
        manualOrder += next
        remapSubtree(path, to: new, profiles: &profiles)
        if !parent.isEmpty { reveal(parent) }
    }

    public var ordered: [String] {
        let remaining = paths.subtracting(manualOrder).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        let children = Dictionary(grouping: manualOrder + remaining, by: Self.parent)
        // The default group is a top-level sibling, never its own parent.
        var pending = Array((children[""] ?? []).reversed())
        var result = [String]()
        while let next = pending.popLast() {
            result.append(next)
            if !next.isEmpty, let nested = children[next] { pending += nested.reversed() }
        }
        return result
    }

    public func visible(_ path: String) -> Bool {
        var parent = Self.parent(path)
        while !parent.isEmpty {
            if collapsed.contains(parent) { return false }
            parent = Self.parent(parent)
        }
        return true
    }
}

/// A profile's ID survives edits and folder renames. Unsorted groups keep their original name ordering.
public struct ConnectionOrder {
    public private(set) var ids: [UUID]

    public init(saved: [UUID] = []) {
        var seen = Set<UUID>()
        ids = saved.filter { seen.insert($0).inserted }
    }

    public func sorted(_ profiles: [ConnectionProfile]) -> [ConnectionProfile] {
        let ranks = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, $0) })
        return profiles.sorted {
            let a = ranks[$0.id] ?? .max
            let b = ranks[$1.id] ?? .max
            if a != b { return a < b }
            return $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }
    }

    public mutating func place(_ id: UUID, at position: Insertion<UUID>, in profiles: [ConnectionProfile]) {
        guard let group = profiles.first(where: { $0.id == id })?.group else { return }
        let current = sorted(profiles.filter { $0.group == group }).map(\.id)
        guard let siblings = position.inserting(id, into: current) else { return }
        let others = Set(profiles.lazy.filter { $0.group != group }.map(\.id))
        ids = ids.filter(others.contains) + siblings
    }
}
