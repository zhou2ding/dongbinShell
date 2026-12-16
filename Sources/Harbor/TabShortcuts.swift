import SwiftUI
import AppKit

extension Workspace {
    func cycleTab(_ offset: Int) {
        guard !sessions.isEmpty else { return }
        let current = sessions.firstIndex { $0.id == visibleSession?.id } ?? (offset > 0 ? -1 : 0)
        select(sessions[(current + offset + sessions.count) % sessions.count].id)
    }

    func jumpToTab(_ digit: Int) {
        let index = digit == 9 ? sessions.count - 1 : digit - 1
        if sessions.indices.contains(index) { select(sessions[index].id) }
    }
}

// Intercept before AppKit closes the window or the terminal handles Tab.
struct TabShortcuts: NSViewRepresentable {
    let workspace: Workspace

    func makeNSView(context: Context) -> Monitor {
        let view = Monitor()
        view.workspace = workspace
        return view
    }

    func updateNSView(_ view: Monitor, context: Context) {}

    final class Monitor: NSView {
        weak var workspace: Workspace?
        private var token: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let token { NSEvent.removeMonitor(token); self.token = nil }
            guard let window else { return }
            workspace?.window = window
            token = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                MainActor.assumeIsolated { self?.handle(event) == true } ? nil : event
            }
        }

        private func handle(_ event: NSEvent) -> Bool {
            guard let workspace, let window, window.isKeyWindow, event.window === window,
                  window.attachedSheet == nil, NSApp.modalWindow == nil else { return false }
            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
            if flags == .command || flags == [.command, .shift], key == "w" {
                if workspace.edit == nil, !event.isARepeat, let session = workspace.visibleSession { workspace.close(session) }
                return true
            }
            guard workspace.edit == nil else { return false }
            if workspace.visibleSession != nil {
                if flags == .command || flags == [.command, .shift], key == "=" || key == "+" {
                    workspace.zoomTerminal(by: 1)
                    return true
                }
                if flags == .command, key == "-" {
                    workspace.zoomTerminal(by: -1)
                    return true
                }
                if flags == .command, key == "0" {
                    workspace.resetTerminalFont()
                    return true
                }
            }
            if event.keyCode == 48, flags == .control || flags == [.control, .shift] {
                workspace.cycleTab(flags.contains(.shift) ? -1 : 1)
            } else if flags == [.command, .shift], ["[", "{", "]", "}"].contains(key) {
                workspace.cycleTab(["[", "{"].contains(key) ? -1 : 1)
            } else if flags == [.command, .option], [123, 124].contains(event.keyCode) {
                workspace.cycleTab(event.keyCode == 123 ? -1 : 1)
            } else if flags == .command, let digit = Int(key), (1...9).contains(digit) {
                workspace.jumpToTab(digit)
            } else { return false }
            return true
        }
    }
}
