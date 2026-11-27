import Foundation

public struct ProfileStore {
    public let file: URL

    public init(file: URL) { self.file = file }

    public func load() throws -> [ConnectionProfile] {
        guard FileManager.default.fileExists(atPath: file.path) else { return [] }
        return try decode(Data(contentsOf: file))
    }

    public func decode(_ data: Data) throws -> [ConnectionProfile] {
        let profiles = try JSONDecoder().decode([ConnectionProfile].self, from: data)
        guard Set(profiles.map(\.id)).count == profiles.count else {
            throw ConnectionError.invalid("连接文件包含重复的连接，请检查后再导入。")
        }
        return try profiles.map { try $0.validated() }
    }

    public func save(_ profiles: [ConnectionProfile], to target: URL? = nil) throws {
        let url = target ?? file
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(profiles).write(to: url, options: .atomic)
    }
}
