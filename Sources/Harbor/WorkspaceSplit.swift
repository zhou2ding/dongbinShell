import AppKit
import RemoteCore
import SwiftUI

/// Only an explicit adjustment writes to preferences. Resizing the window and
/// opening other panes only change the constraints for the current layout.
struct WorkspaceSplit<Panel: View, Content: View>: View {
    @CurrentPalette private var palette
    let pane: Pane
    @Binding var sizes: [String: Double]
    var visible = true
    var reserve: CGFloat = 0
    @ViewBuilder let panel: () -> Panel
    @ViewBuilder let content: () -> Content
    @GestureState private var drag: CGFloat = 0

    var body: some View {
        GeometryReader { geometry in
            let vertical = pane.vertical
            let trailing = pane == .filesRight
            let available = (vertical ? geometry.size.height : geometry.size.width) - 1
            let size = pane.extent(saved: sizes[pane.rawValue], available: available, reserve: reserve, drag: drag)
            let layout = vertical ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
            layout {
                if visible && !trailing {
                    panel().frame(width: vertical ? nil : size, height: vertical ? size : nil)
                    rule
                }
                content().frame(maxWidth: .infinity, maxHeight: .infinity)
                if visible && trailing {
                    rule
                    panel().frame(width: size)
                }
            }
            .overlay(alignment: .topLeading) {
                if visible {
                    handle(available: available)
                        .offset(x: vertical ? 0 : (trailing ? available - size : size) - 4,
                                y: vertical ? size - 4 : 0)
                }
            }
        }
    }

    private var rule: some View {
        Rectangle().fill(drag == 0 ? palette.border : palette.accent)
            .frame(width: pane.vertical ? nil : 1, height: pane.vertical ? 1 : nil)
            .accessibilityHidden(true)
    }

    private func handle(available: CGFloat) -> some View {
        let vertical = pane.vertical
        let saved = sizes[pane.rawValue]
        let start = pane.extent(saved: saved, available: available, reserve: reserve)
        func offset(_ delta: CGSize) -> CGFloat {
            if vertical { return delta.height }
            return pane == .filesRight ? -delta.width : delta.width
        }
        func commit(_ change: CGFloat) {
            let value = pane.extent(saved: saved, available: available, reserve: reserve, drag: change)
            guard value != start else { return }
            sizes[pane.rawValue] = pane.preference(for: value, available: available)
        }
        return ResizeCursor(vertical: vertical)
            .frame(width: vertical ? nil : 9, height: vertical ? 9 : nil)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .updating($drag) { value, state, _ in state = offset(value.translation) }
                .onEnded { commit(offset($0.translation)) })
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(vertical ? "调整分栏高度" : "调整分栏宽度")
            .accessibilityValue("\(Int(start)) 点")
            .accessibilityAdjustableAction { direction in
                commit(direction == .increment ? 10 : -10)
            }
    }
}

private struct ResizeCursor: NSViewRepresentable {
    let vertical: Bool

    func makeNSView(context: Context) -> CursorView { CursorView() }
    func updateNSView(_ view: CursorView, context: Context) {
        view.cursor = vertical ? .resizeUpDown : .resizeLeftRight
    }

    final class CursorView: NSView {
        var cursor = NSCursor.resizeLeftRight
        override func resetCursorRects() { addCursorRect(bounds, cursor: cursor) }
    }
}
