import Foundation

/// Side panels keep a point size. Terminal splits keep a fraction of the available space.
public enum Pane: String, CaseIterable {
    case connections, filesLeft, filesRight, connectionsAboveFiles
    case columns, rows, gridRows, gridTop, gridBottom

    private var limits: (minimum: Double, preferred: Double, maximum: Double)? {
        switch self {
        case .connections: (242, 242, 356)
        case .filesLeft: (222, 265, 406)
        case .filesRight: (222, 288, 440)
        case .connectionsAboveFiles: (220, 228, 350)
        default: nil
        }
    }

    public var vertical: Bool {
        self == .connectionsAboveFiles || self == .rows || self == .gridRows
    }

    public var minimumContent: Double {
        switch self {
        case .connections, .filesLeft, .filesRight: 285
        case .connectionsAboveFiles: 166
        default: vertical ? 94 : 130
        }
    }

    /// A temporary constraint from a smaller window must not overwrite a user's preference.
    public func extent(saved: Double?, available: Double, reserve: Double = 0, drag: Double = 0) -> Double {
        let total = max(0, available)
        let upper = max(0, min(limits?.maximum ?? total, total - minimumContent - reserve))
        let lower = min(upper, limits?.minimum ?? minimumContent)
        let preferred = saved.flatMap { $0.isFinite ? $0 : nil } ?? limits?.preferred ?? 0.5
        let initial = limits == nil ? preferred * total : preferred
        let start = max(lower, min(upper, initial.rounded()))
        return max(lower, min(upper, start + drag.rounded()))
    }

    public func preference(for extent: Double, available: Double) -> Double {
        limits == nil ? extent / max(1, available) : extent
    }
}
