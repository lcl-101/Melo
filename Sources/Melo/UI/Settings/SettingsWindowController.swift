import AppKit
import SwiftUI

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let appState: AppState
    private let onResetFloatingPosition: () -> Void
    private let onWindowVisibilityChange: () -> Void
    private var window: NSWindow?

    var isWindowVisible: Bool {
        window?.isVisible == true
    }

    init(
        appState: AppState,
        onResetFloatingPosition: @escaping () -> Void,
        onWindowVisibilityChange: @escaping () -> Void
    ) {
        self.appState = appState
        self.onResetFloatingPosition = onResetFloatingPosition
        self.onWindowVisibilityChange = onWindowVisibilityChange
        super.init()
    }

    func show() {
        if window == nil {
            let view = SettingsView(
                appState: appState,
                onResetFloatingPosition: onResetFloatingPosition
            )
            let hosting = NSHostingController(rootView: view)
            let win = NSWindow(contentViewController: hosting)
            win.title = "Melo 偏好设置"
            win.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            win.setContentSize(NSSize(width: 720, height: 540))
            win.center()
            win.isReleasedWhenClosed = false
            win.delegate = self
            self.window = win
        }

        window?.makeKeyAndOrderFront(nil)
        onWindowVisibilityChange()
    }

    func windowWillClose(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in
            self?.onWindowVisibilityChange()
        }
    }
}
