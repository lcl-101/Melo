import AppKit
import SwiftUI

@MainActor
final class FullLyricsWindowController: NSObject, NSWindowDelegate {
    private let appState: AppState
    private let onWindowVisibilityChange: () -> Void
    private var window: NSWindow?

    var isWindowVisible: Bool {
        window?.isVisible == true
    }

    init(appState: AppState, onWindowVisibilityChange: @escaping () -> Void) {
        self.appState = appState
        self.onWindowVisibilityChange = onWindowVisibilityChange
        super.init()
    }

    func show() {
        if window == nil {
            let view = FullLyricsView(appState: appState)
            let hosting = NSHostingController(rootView: view)
            let win = NSWindow(contentViewController: hosting)
            win.title = "Melo"
            win.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            win.titlebarAppearsTransparent = true
            win.titleVisibility = .hidden
            win.isMovableByWindowBackground = true
            win.setContentSize(NSSize(width: 940, height: 620))
            win.minSize = NSSize(width: 760, height: 480)
            win.center()
            win.isReleasedWhenClosed = false
            win.delegate = self
            self.window = win
        }

        window?.makeKeyAndOrderFront(nil)
        onWindowVisibilityChange()
    }

    func toggle() {
        if isWindowVisible {
            window?.close()
        } else {
            show()
        }
    }

    func windowWillClose(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in
            self?.onWindowVisibilityChange()
        }
    }
}
