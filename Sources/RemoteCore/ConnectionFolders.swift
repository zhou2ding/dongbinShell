import Foundation

/// The empty path is the permanent destination for ungrouped connections.
public struct ConnectionFolders: Equatable, Sendable {
    public static let defaultName = "已保存的连接"
    public private(set) var paths: Set<String> = [""]
    public var collapsed: Set<String> = []

    public init(profiles: [ConnectionProfile] = [], extra: [String] = []) {
        for path in extra + profiles.map(\.group) { include(path) }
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
        func remap(_ value: String) -> String {
            value == path || value.hasPrefix(path + "/") ? new + value.dropFirst(path.count) : value
        }
        paths = Set(paths.map(remap))
        collapsed = Set(collapsed.map(remap))
        for i in profiles.indices { profiles[i].group = remap(profiles[i].group) }
    }

    public mutating func remove(_ path: String, profiles: inout [ConnectionProfile]) {
        guard !path.isEmpty, paths.contains(path) else { return }
        let removed = paths.filter { $0 == path || $0.hasPrefix(path + "/") }
        paths.subtract(removed)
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

    public var ordered: [String] {
        let children = Dictionary(grouping: paths.filter { !$0.isEmpty }, by: Self.parent)
        var pending = [""]
        var result = [String]()
        while let next = pending.popLast() {
            result.append(next)
            pending += (children[next] ?? []).sorted { $0.localizedStandardCompare($1) == .orderedDescending }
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
