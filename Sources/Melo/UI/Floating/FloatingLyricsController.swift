import AppKit
import Combine
import Foundation
import SwiftUI

final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class FloatingLyricsController {
    private let appState: AppState
    private var panel: FloatingPanel?
    private var cancellables = Set<AnyCancellable>()
    private var moveObserver: NSObjectProtocol?
    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var isMouseInsideForHide = false

    init(appState: AppState) {
        self.appState = appState
        setupPanel()
        bindState()
        installMouseMonitors()
        refreshVisibility()
    }

    deinit {
        if let moveObserver { NotificationCenter.default.removeObserver(moveObserver) }
        if let globalMouseMonitor { NSEvent.removeMonitor(globalMouseMonitor) }
        if let localMouseMonitor { NSEvent.removeMonitor(localMouseMonitor) }
    }

    private func setupPanel() {
        let size = NSSize(width: 680, height: 126)
        let origin = initialOrigin(for: size)
        let frame = NSRect(origin: origin, size: size)

        let panel = FloatingPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.ignoresMouseEvents = appState.settings.floatingWindowLocked

        let rootView = FloatingLyricsView(appState: appState)
        let hosting = NSHostingView(rootView: rootView)
        hosting.frame = NSRect(origin: .zero, size: size)
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting

        moveObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification,
            object: panel,
            queue: .main
        ) { [weak self, weak panel] _ in
            guard let self, let panel else { return }
            Task { @MainActor in
                self.appState.settings.floatingSavedOrigin = panel.frame.origin
            }
        }

        self.panel = panel
    }

    private func initialOrigin(for size: NSSize) -> NSPoint {
        if let saved = appState.settings.floatingSavedOrigin {
            let candidateRect = NSRect(origin: saved, size: size)
            if NSScreen.screens.contains(where: { $0.visibleFrame.intersects(candidateRect) }) {
                return saved
            }
        }
        let screen = NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return NSPoint(
            x: round(visible.midX - size.width / 2),
            y: round(visible.minY + 34)
        )
    }

    private func bindState() {
        Publishers.CombineLatest3(
            appState.settings.$showFloatingWindow,
            appState.settings.$hideWhenPaused,
            appState.settings.$floatingWindowLocked
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _, _, locked in
            self?.panel?.ignoresMouseEvents = locked
            self?.refreshVisibility()
        }
        .store(in: &cancellables)

        Publishers.CombineLatest(
            appState.spotify.$isSpotifyRunning,
            appState.spotify.$playbackState
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _, _ in
            self?.refreshVisibility()
        }
        .store(in: &cancellables)

        appState.settings.$floatingHoverToHide
            .receive(on: RunLoop.main)
            .sink { [weak self] enabled in
                if !enabled {
                    self?.isMouseInsideForHide = false
                    self?.panel?.animator().alphaValue = 1.0
                }
            }
            .store(in: &cancellables)
    }

    func refreshVisibility() {
        guard let panel else { return }
        let shouldShow: Bool = {
            guard appState.settings.showFloatingWindow else { return false }
            guard appState.spotify.isSpotifyRunning, appState.spotify.currentTrack != nil else {
                return false
            }
            if appState.settings.hideWhenPaused && appState.spotify.playbackState != .playing {
                return false
            }
            return true
        }()

        if shouldShow {
            if !panel.isVisible {
                panel.orderFrontRegardless()
            }
        } else {
            if panel.isVisible {
                panel.orderOut(nil)
            }
        }
    }

    func resetPosition() {
        guard let panel else { return }
        appState.settings.floatingSavedOrigin = nil
        let origin = initialOrigin(for: panel.frame.size)
        panel.setFrameOrigin(origin)
    }

    private func installMouseMonitors() {
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved]) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.checkHoverToHide()
            }
        }
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { [weak self] event in
            Task { @MainActor [weak self] in
                self?.checkHoverToHide()
            }
            return event
        }
    }

    private func checkHoverToHide() {
        guard appState.settings.floatingHoverToHide,
              let panel,
              panel.isVisible else {
            return
        }
        let inside = panel.frame.contains(NSEvent.mouseLocation)
        if inside != isMouseInsideForHide {
            isMouseInsideForHide = inside
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.16
                panel.animator().alphaValue = inside ? 0.08 : 1.0
            }
        }
    }
}
