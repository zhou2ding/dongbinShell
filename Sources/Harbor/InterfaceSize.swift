import SwiftUI

enum InterfaceSize: String, CaseIterable {
    case compact, standard, large

    var title: String {
        switch self {
        case .compact: "小"
        case .standard: "标准"
        case .large: "大"
        }
    }

    private var points: CGFloat {
        switch self {
        case .compact: 12
        case .standard: 14
        case .large: 16
        }
    }

    var detail: Font { .system(size: points - 2) }
    var label: Font { .system(size: points - 1) }
    var body: Font { .system(size: points) }
    var heading: Font { .system(size: points + 1) }
    var rowHeight: CGFloat { points * 2 + 2 }
}

private struct InterfaceSizeKey: EnvironmentKey {
    static let defaultValue = InterfaceSize.standard
}

extension EnvironmentValues {
    var interfaceSize: InterfaceSize {
        get { self[InterfaceSizeKey.self] }
        set { self[InterfaceSizeKey.self] = newValue }
    }
}
