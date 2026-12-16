import Foundation

public struct ProfileStore {
    public let file: URL

    public init(file: URL) { self.file = file }

    public func load() throws -> [ConnectionProfile] {
        guard FileManager.default.fileExists(atPath: file.path) else { return [] }
        return try decode(Data(contentsOf: file))
    }

    public struct Export: Codable {
        public let profiles: [ConnectionProfile]
        public let folders: [String]
    }

    public func decode(_ data: Data) throws -> [ConnectionProfile] {
        try readExport(data).profiles
    }

    public func readExport(_ data: Data) throws -> Export {
        let decoder = JSONDecoder()
        let archive: Export
        if let legacy = try? decoder.decode([ConnectionProfile].self, from: data) {
            archive = Export(profiles: legacy, folders: [])
        } else {
            archive = try decoder.decode(Export.self, from: data)
        }
        let profiles = archive.profiles
        guard Set(profiles.map(\.id)).count == profiles.count else {
            throw ConnectionError.invalid("连接文件包含重复的连接，请检查后再导入。")
        }
        return Export(profiles: try profiles.map { try $0.validated() }, folders: archive.folders)
    }

    public func save(_ profiles: [ConnectionProfile], folders: ConnectionFolders? = nil, to target: URL? = nil) throws {
        let url = target ?? file
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        // Keep the legacy array for the local store and exports without empty folders.
        if let folders, folders.paths != ConnectionFolders(profiles: profiles).paths {
            let archive = Export(profiles: profiles, folders: folders.ordered.filter { !$0.isEmpty })
            try encoder.encode(archive).write(to: url, options: .atomic)
        } else {
            try encoder.encode(profiles).write(to: url, options: .atomic)
        }
    }
}
