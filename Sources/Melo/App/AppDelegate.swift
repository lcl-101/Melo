import AppKit
import Foundation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var appState: AppState!
    private var menuBarController: MenuBarController!
    private var notchPanelController: NotchPanelController!
    private var floatingLyricsController: FloatingLyricsController!
    private var settingsWindowController: SettingsWindowController!
    private var fullLyricsWindowController: FullLyricsWindowController!
    private var hotKeyManager: HotKeyManager!

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setupMainMenu()

        appState = AppState()
        menuBarController = MenuBarController(appState: appState)
        notchPanelController = NotchPanelController(appState: appState)
        floatingLyricsController = FloatingLyricsController(appState: appState)
        settingsWindowController = SettingsWindowController(
            appState: appState,
            onResetFloatingPosition: { [weak self] in
                self?.floatingLyricsController.resetPosition()
            },
            onWindowVisibilityChange: { [weak self] in
                self?.updateActivationPolicy(activate: true)
            }
        )
        fullLyricsWindowController = FullLyricsWindowController(
            appState: appState,
            onWindowVisibilityChange: { [weak self] in
                self?.updateActivationPolicy(activate: true)
            }
        )

        appState.onOpenSettings = { [weak self] in
            self?.settingsWindowController.show()
        }
        appState.onOpenFullLyrics = { [weak self] in
            self?.fullLyricsWindowController.show()
        }

        hotKeyManager = HotKeyManager { [weak self] action in
            Task { @MainActor [weak self] in
                self?.handleHotKey(action)
            }
        }
        hotKeyManager.registerAll()

        appState.spotify.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotKeyManager?.unregisterAll()
        appState?.spotify.stop()
    }

    private func updateActivationPolicy(activate: Bool) {
        let hasVisibleRegularWindow =
            settingsWindowController?.isWindowVisible == true ||
            fullLyricsWindowController?.isWindowVisible == true

        if hasVisibleRegularWindow {
            if NSApp.activationPolicy() != .regular {
                NSApp.setActivationPolicy(.regular)
            }
            if activate {
                NSApp.activate(ignoringOtherApps: true)
            }
        } else {
            if NSApp.activationPolicy() != .accessory {
                NSApp.setActivationPolicy(.accessory)
            }
        }
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "Melo")
        let prefsItem = NSMenuItem(title: "偏好设置...", action: #selector(openSettingsFromMenu), keyEquivalent: ",")
        prefsItem.target = self
        appMenu.addItem(prefsItem)
        appMenu.addItem(.separator())
        let quitItem = NSMenuItem(
            title: "退出 Melo",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        appMenu.addItem(quitItem)
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(NSMenuItem(title: "撤销", action: Selector(("undo:")), keyEquivalent: "z"))
        editMenu.addItem(.separator())
        editMenu.addItem(NSMenuItem(title: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        editMenu.addItem(NSMenuItem(title: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        editMenu.addItem(NSMenuItem(title: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        NSApp.mainMenu = mainMenu
    }

    @objc private func openSettingsFromMenu() {
        settingsWindowController?.show()
    }

    private func handleHotKey(_ action: HotKeyAction) {
        switch action {
        case .toggleNotchIsland:
            appState.settings.showNotchIsland.toggle()
        case .toggleExpandNotch:
            appState.isNotchExpanded.toggle()
        case .toggleNotchBottomLyrics:
            appState.settings.showNotchBottomLyrics.toggle()
        case .toggleFloatingWindow:
            appState.settings.showFloatingWindow.toggle()
        case .toggleFloatingLock:
            appState.settings.floatingWindowLocked.toggle()
        case .toggleMenuBarLyrics:
            appState.settings.showMenuBarLyrics.toggle()
        case .toggleTranslation:
            appState.settings.showTranslation.toggle()
        case .offsetDecrease:
            appState.adjustOffset(by: -0.5)
        case .offsetIncrease:
            appState.adjustOffset(by: 0.5)
        case .toggleFullLyricsWindow:
            fullLyricsWindowController.toggle()
        }
    }
}
