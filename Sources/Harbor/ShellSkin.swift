import AppKit
import RemoteCore
import SwiftUI

enum ShellSkin: String, CaseIterable {
    case dawn, dusk, sand, porcelain, sky, classic

    var title: String {
        switch self {
        case .dawn: "胶片晨光"
        case .dusk: "暗夜弥散"
        case .sand: "羊绒砂"
        case .porcelain: "青出于蓝"
        case .sky: "晴空"
        case .classic: "经典蓝灰"
        }
    }

    func palette(_ mode: ColorScheme) -> ShellPalette {
        let dark = mode == .dark
        switch self {
        case .dawn:
            return ShellPalette(dark, paper: dark ? 0x151923 : 0xfcfaf6, panel: dark ? 0x202231 : 0xf2ece4,
                                accent: dark ? 0x9bcaff : 0x20528b, selection: dark ? 0x303f5c : 0xd5e5f6,
                                horizon: dark ? 0x314269 : 0xcad9eb, glow: dark ? 0x8b436c : 0xe5aeac)
        case .dusk:
            return ShellPalette(dark, paper: dark ? 0x130f1d : 0xfbf8fc, panel: dark ? 0x261e32 : 0xeee6f2,
                                accent: dark ? 0xffb5d6 : 0x87305e, selection: dark ? 0x53304b : 0xf3d9e9,
                                horizon: dark ? 0x453b68 : 0xbebde7, glow: dark ? 0xab427e : 0xe993b8)
        case .sand:
            return ShellPalette(dark, paper: dark ? 0x211b18 : 0xfbf6ed, panel: dark ? 0x302923 : 0xeee5d7,
                                accent: dark ? 0xf5c697 : 0x79441f, selection: dark ? 0x503c2d : 0xf1dec3,
                                horizon: dark ? 0x433831 : 0xcab59b, glow: dark ? 0x855741 : 0xe6bc85)
        case .porcelain:
            return ShellPalette(dark, paper: dark ? 0x0d1b22 : 0xf7faf7, panel: dark ? 0x122c35 : 0xe2f0ed,
                                accent: dark ? 0x86ded6 : 0x055965, selection: dark ? 0x20444b : 0xcbe9e6,
                                horizon: dark ? 0x174c64 : 0x85b9d3, glow: dark ? 0x177467 : 0x8ccaba)
        case .sky:
            return ShellPalette(dark, paper: dark ? 0x101729 : 0xf8fbff, panel: dark ? 0x1a2540 : 0xe5effc,
                                accent: dark ? 0xb8c7ff : 0x3447a0, selection: dark ? 0x31406b : 0xdbe2ff,
                                horizon: dark ? 0x374c80 : 0xa7d5fc, glow: dark ? 0x81568a : 0xffbd98)
        case .classic:
            return ShellPalette(dark, paper: dark ? 0x0e141c : 0xf9fbfc, panel: dark ? 0x181f2a : 0xedf2f6,
                                accent: dark ? 0x7dd1cc : 0x136663, selection: dark ? 0x244346 : 0xd1e7e7,
                                horizon: dark ? 0x0e141c : 0xf9fbfc, glow: dark ? 0x0e141c : 0xf9fbfc)
        }
    }
}

private struct SkinKey: EnvironmentKey {
    static let defaultValue = ShellSkin.dawn
}

extension EnvironmentValues {
    var shellSkin: ShellSkin {
        get { self[SkinKey.self] }
        set { self[SkinKey.self] = newValue }
    }
}

@propertyWrapper
struct CurrentPalette: DynamicProperty {
    @Environment(\.shellSkin) private var skin
    @Environment(\.colorScheme) private var mode
    var wrappedValue: ShellPalette { skin.palette(mode) }
}

struct ShellPalette {
    let dark: Bool
    let paper, panel, ink, highlight, horizon, glow: UInt32

    init(_ dark: Bool, paper: UInt32, panel: UInt32, accent: UInt32, selection: UInt32,
         horizon: UInt32, glow: UInt32) {
        self.dark = dark
        self.paper = paper
        self.panel = panel
        ink = accent
        highlight = selection
        self.horizon = horizon
        self.glow = glow
    }

    func rgb(_ hex: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255,
                green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: 1)
    }

    private func color(_ hex: UInt32) -> Color { Color(nsColor: rgb(hex)) }
    var terminal: Color { color(paper) }
    var sidebar: Color { color(panel) }
    var toolbar: Color { sidebar }
    var rail: Color { terminal }
    var accent: Color { color(ink) }
    var selection: Color { color(highlight) }
    var border: Color { color(dark ? 0x494c5f : 0xc2c3c9) }
    var foreground: UInt32 { dark ? 0xf6f1ea : 0x202838 }
    var text: Color { color(foreground) }
    var muted: Color { color(dark ? 0xc9cbde : 0x474c60) }
    var folder: Color { color(dark ? 0xf2bf79 : 0x894b12) }
    var jade: Color { color(dark ? 0x7cdebc : 0x116352) }
    var iris: Color { color(dark ? 0xc8afff : 0x6c468e) }
    var rose: Color { color(dark ? 0xf4a8bf : 0x963e60) }
    var error: Color { color(dark ? 0xff9395 : 0xa32630) }

    var toolbarWash: LinearGradient {
        LinearGradient(colors: [color(horizon).opacity(0.30), .clear, color(glow).opacity(0.24)],
                       startPoint: .leading, endPoint: .trailing)
    }

    var sky: LinearGradient {
        LinearGradient(colors: [terminal, sidebar, color(horizon)], startPoint: .top, endPoint: .bottomTrailing)
    }

    var sunset: RadialGradient {
        RadialGradient(colors: [color(glow), .clear], center: .bottomLeading, startRadius: 0, endRadius: 580)
    }

    func connection(_ kind: ConnectionKind) -> Color {
        switch kind {
        case .local: jade
        case .ssh, .mosh: accent
        case .tunnel, .serial: rose
        case .sftp, .ftp, .s3: folder
        default: iris
        }
    }
}

struct SkinPicker: View {
    @Environment(\.interfaceSize) private var interfaceSize
    @Binding var selection: ShellSkin
    @Environment(\.colorScheme) private var mode

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("皮肤").font(interfaceSize.body.weight(.semibold))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 8) {
                ForEach(ShellSkin.allCases, id: \.self) { skin in
                    let palette = skin.palette(mode)
                    let selected = selection == skin
                    Button { selection = skin } label: {
                        VStack(spacing: 4) {
                            RoundedRectangle(cornerRadius: 6)
                                .fill(LinearGradient(colors: [Color(nsColor: palette.rgb(palette.glow)), palette.sidebar,
                                                              Color(nsColor: palette.rgb(palette.horizon))],
                                                     startPoint: .bottomLeading, endPoint: .topTrailing))
                                .frame(height: 33)
                                .overlay(alignment: .leading) {
                                    Image(systemName: selected ? "checkmark.circle.fill" : "terminal")
                                        .foregroundStyle(palette.accent).padding(.leading, 7)
                                }
                                .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(selected ? palette.accent : palette.border, lineWidth: selected ? 2 : 1) }
                            Text(skin.title).font(interfaceSize.label.weight(selected ? .semibold : .regular))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(skin.title)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }
}
