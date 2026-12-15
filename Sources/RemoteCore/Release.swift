import Foundation

public struct Release: Decodable {
    public let tag_name: String
    public let draft: Bool
    public let prerelease: Bool

    public func compare(to installed: String) throws -> ComparisonResult {
        guard !draft, !prerelease else { throw URLError(.cannotParseResponse) }
        func components(_ version: String) throws -> [Int] {
            let numbers = version.dropFirst(version.hasPrefix("v") ? 1 : 0)
                .split(separator: ".", omittingEmptySubsequences: false)
            guard numbers.count == 3 else { throw URLError(.cannotParseResponse) }
            return try numbers.map {
                guard let n = Int($0), String(n) == $0, n >= 0 else { throw URLError(.cannotParseResponse) }
                return n
            }
        }
        let local = try components(installed)
        let remote = try components(tag_name)
        if local == remote { return .orderedSame }
        return local.lexicographicallyPrecedes(remote) ? .orderedDescending : .orderedAscending
    }
}
