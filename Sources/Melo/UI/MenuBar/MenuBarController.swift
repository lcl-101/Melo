import AppKit
import Combine
import Foundation

@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {
    private let appState: AppState
    private let statusItem: NSStatusItem
    private let menu = NSMenu()
    private var cancellables = Set<AnyCancellable>()

    init(appState: AppState) {
        self.appState = appState
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        menu.delegate = self
        statusItem.menu = menu
        configureButtonAppearance()
        bindState()
        updateStatusBarTitle()
    }

    private func configureButtonAppearance() {
        guard let button = statusItem.button else { return }
        button.image = NSImage(systemSymbolName: "music.note", accessibilityDescription: "Melo")
        button.imagePosition = .imageLeading
        button.font = NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .medium)
    }

    private func bindState() {
        Publishers.CombineLatest4(
            appState.$currentLineIndex,
            appState.$currentDocument,
            appState.settings.$showMenuBarLyrics,
            appState.settings.$menuBarMaxWidth
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _, _, _, _ in
            self?.updateStatusBarTitle()
        }
        .store(in: &cancellables)

        Publishers.CombineLatest4(
            appState.settings.$menuBarShowTranslation,
            appState.settings.$showTranslation,
            appState.spotify.$isSpotifyRunning,
            appState.spotify.$playbackState
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _, _, _, _ in
            self?.updateStatusBarTitle()
        }
        .store(in: &cancellables)

        appState.spotify.$currentTrack
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateStatusBarTitle()
            }
            .store(in: &cancellables)
    }

    func updateStatusBarTitle() {
        guard let button = statusItem.button else { return }
        guard appState.settings.showMenuBarLyrics,
              appState.spotify.isSpotifyRunning,
              let track = appState.spotify.currentTrack else {
            button.title = ""
            button.imagePosition = .imageOnly
            return
        }

        if appState.settings.hideWhenPaused && appState.spotify.playbackState != .playing {
            button.title = ""
            button.imagePosition = .imageOnly
            return
        }

        var text: String
        if let line = appState.currentLyricLine {
            text = line.text
            if appState.settings.menuBarShowTranslation,
               appState.settings.showTranslation,
               let trans = line.translation,
               !trans.isEmpty {
                text += " · \(trans)"
            }
        } else {
            text = "\(track.name) - \(track.artist)"
        }

        let truncated = truncate(text, maxWidth: CGFloat(appState.settings.menuBarMaxWidth), font: button.font ?? NSFont.systemFont(ofSize: 12.5))
        button.imagePosition = .imageLeading
        button.title = " " + truncated
    }

    private func truncate(_ text: String, maxWidth: CGFloat, font: NSFont) -> String {
        let attrs: [NSAttributedString.Key: Any] = [.font: font]
        if (text as NSString).size(withAttributes: attrs).width <= maxWidth {
            return text
        }
        var chars = Array(text)
        while !chars.isEmpty {
            chars.removeLast()
            let candidate = String(chars) + "…"
            if (candidate as NSString).size(withAttributes: attrs).width <= maxWidth {
                return candidate
            }
        }
        return "…"
    }

    // MARK: - NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        if let track = appState.spotify.currentTrack {
            let header = NSMenuItem(title: "\(track.name) — \(track.artist)", action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)

            let statusText = [appState.lyricsStatus.summaryText, appState.translationStatus.summaryText]
                .filter { !$0.isEmpty }
                .joined(separator: " | ")
            if !statusText.isEmpty {
                let statusItem = NSMenuItem(title: statusText, action: nil, keyEquivalent: "")
                statusItem.isEnabled = false
                menu.addItem(statusItem)
            }
        } else if appState.spotify.automationPermissionDenied {
            let warn = NSMenuItem(title: "⚠️ 需要授权控制 Spotify（点击前往设置）", action: #selector(openAutomation), keyEquivalent: "")
            warn.target = self
            menu.addItem(warn)
        } else {
            let idle = NSMenuItem(title: appState.spotify.isSpotifyRunning ? "Spotify 已暂停/未播放" : "Spotify 未运行", action: nil, keyEquivalent: "")
            idle.isEnabled = false
            menu.addItem(idle)
        }

        menu.addItem(.separator())

        // Playback controls
        let playTitle = appState.spotify.playbackState == .playing ? "暂停 Spotify" : "播放 Spotify"
        addActionItem(title: playTitle, action: #selector(togglePlayPause), key: "")
        addActionItem(title: "上一首", action: #selector(prevTrack), key: "")
        addActionItem(title: "下一首", action: #selector(nextTrack), key: "")

        menu.addItem(.separator())

        // Display toggles
        addToggleItem(title: "显示灵动岛", isOn: appState.settings.showNotchIsland, action: #selector(toggleNotch), key: "")
        addToggleItem(title: "显示灵动岛底部歌词", isOn: appState.settings.showNotchBottomLyrics, action: #selector(toggleNotchBottom), key: "")
        addToggleItem(title: "显示桌面悬浮窗", isOn: appState.settings.showFloatingWindow, action: #selector(toggleFloating), key: "")
        addToggleItem(title: "锁定悬浮窗（鼠标穿透）", isOn: appState.settings.floatingWindowLocked, action: #selector(toggleFloatingLock), key: "")
        addToggleItem(title: "显示菜单栏歌词", isOn: appState.settings.showMenuBarLyrics, action: #selector(toggleMenuBarLyrics), key: "")
        addToggleItem(title: "显示歌词翻译", isOn: appState.settings.showTranslation, action: #selector(toggleTranslation), key: "")
        addActionItem(title: "打开大窗歌词", action: #selector(openFullLyrics), key: "")

        menu.addItem(.separator())

        // Offset controls
        let offsetMenu = NSMenu()
        let currentOffset = NSMenuItem(title: String(format: "当前偏移：%+.1f 秒", appState.currentTrackOffset), action: nil, keyEquivalent: "")
        currentOffset.isEnabled = false
        offsetMenu.addItem(currentOffset)
        offsetMenu.addItem(.separator())

        let plusItem = NSMenuItem(title: "歌词提前 0.5 秒 (+0.5s)", action: #selector(offsetPlus), keyEquivalent: "")
        plusItem.target = self
        offsetMenu.addItem(plusItem)

        let minusItem = NSMenuItem(title: "歌词延后 0.5 秒 (-0.5s)", action: #selector(offsetMinus), keyEquivalent: "")
        minusItem.target = self
        offsetMenu.addItem(minusItem)

        let resetItem = NSMenuItem(title: "重置偏移 (0.0s)", action: #selector(offsetReset), keyEquivalent: "")
        resetItem.target = self
        offsetMenu.addItem(resetItem)

        let offsetParent = NSMenuItem(title: "歌词时间轴微调", action: nil, keyEquivalent: "")
        offsetParent.submenu = offsetMenu
        menu.addItem(offsetParent)

        addActionItem(title: "重新匹配歌词", action: #selector(reloadLyrics), key: "")
        addActionItem(title: "手动搜索 / 导入 LRC...", action: #selector(openSettings), key: "")

        menu.addItem(.separator())
        addActionItem(title: "偏好设置...", action: #selector(openSettings), key: ",")
        addActionItem(title: "退出 Melo", action: #selector(quitApp), key: "q")
    }

    private func addActionItem(title: String, action: Selector, key: String) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        menu.addItem(item)
    }

    private func addToggleItem(title: String, isOn: Bool, action: Selector, key: String) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        item.state = isOn ? .on : .off
        menu.addItem(item)
    }

    // MARK: - Actions

    @objc private func openAutomation() { appState.spotify.openAutomationSettings() }
    @objc private func togglePlayPause() { appState.spotify.playPause() }
    @objc private func prevTrack() { appState.spotify.previousTrack() }
    @objc private func nextTrack() { appState.spotify.nextTrack() }

    @objc private func toggleNotch() { appState.settings.showNotchIsland.toggle() }
    @objc private func toggleNotchBottom() { appState.settings.showNotchBottomLyrics.toggle() }
    @objc private func toggleFloating() { appState.settings.showFloatingWindow.toggle() }
    @objc private func toggleFloatingLock() { appState.settings.floatingWindowLocked.toggle() }
    @objc private func toggleMenuBarLyrics() { appState.settings.showMenuBarLyrics.toggle() }
    @objc private func toggleTranslation() { appState.settings.showTranslation.toggle() }

    @objc private func offsetPlus() { appState.adjustOffset(by: 0.5) }
    @objc private func offsetMinus() { appState.adjustOffset(by: -0.5) }
    @objc private func offsetReset() { appState.resetOffset() }

    @objc private func reloadLyrics() { appState.reloadLyrics() }
    @objc private func openFullLyrics() { appState.onOpenFullLyrics?() }
    @objc private func openSettings() { appState.onOpenSettings?() }
    @objc private func quitApp() { NSApp.terminate(nil) }
}
