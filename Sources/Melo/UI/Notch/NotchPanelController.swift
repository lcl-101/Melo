import AppKit
import Combine
import Foundation
import MeloCore
import SwiftUI

struct NotchGeometry: Equatable {
    let screenFrame: NSRect
    let hasPhysicalNotch: Bool
    let notchWidth: CGFloat
    let topBarHeight: CGFloat

    static func resolve(for screen: NSScreen) -> NotchGeometry {
        let topInset = screen.safeAreaInsets.top
        if topInset > 0,
           let leftArea = screen.auxiliaryTopLeftArea,
           let rightArea = screen.auxiliaryTopRightArea,
           rightArea.minX > leftArea.maxX {
            let physicalNotchWidth = rightArea.minX - leftArea.maxX
            return NotchGeometry(
                screenFrame: screen.frame,
                hasPhysicalNotch: true,
                notchWidth: max(physicalNotchWidth, 160),
                topBarHeight: topInset
            )
        }
        return NotchGeometry(
            screenFrame: screen.frame,
            hasPhysicalNotch: false,
            notchWidth: 112,
            topBarHeight: 30
        )
    }
}

enum NotchLayoutMetrics {
    static let expandedWidth: CGFloat = 650
    static let compactEarRadius: CGFloat = 10
    static let expandedEarRadius: CGFloat = 16
    static let compactBottomRadius: CGFloat = 16
    static let expandedBottomRadius: CGFloat = 26
    static let wingWidth: CGFloat = 44

    static func expandedHeight(geometry: NotchGeometry) -> CGFloat {
        geometry.hasPhysicalNotch ? geometry.topBarHeight + 190 : 214
    }

    static func compactTopWidth(geometry: NotchGeometry) -> CGFloat {
        if geometry.hasPhysicalNotch {
            return geometry.notchWidth + wingWidth * 2 + compactEarRadius * 2
        }
        return 244
    }

    static func compactSize(
        geometry: NotchGeometry,
        showBottom: Bool,
        hasTranslation: Bool,
        bottomWidth: CGFloat
    ) -> CGSize {
        if geometry.hasPhysicalNotch {
            let topWidth = compactTopWidth(geometry: geometry)
            if showBottom {
                let width = max(topWidth, bottomWidth + compactEarRadius * 2)
                let bottomHeight: CGFloat = hasTranslation ? 50 : 34
                return CGSize(width: width, height: geometry.topBarHeight + bottomHeight)
            }
            return CGSize(width: topWidth, height: geometry.topBarHeight)
        } else {
            if showBottom {
                let width = max(320, bottomWidth + compactEarRadius * 2)
                let height: CGFloat = hasTranslation ? 52 : 40
                return CGSize(width: width, height: height)
            }
            return CGSize(width: 236, height: 34)
        }
    }

    static func canvasSize(geometry: NotchGeometry, bottomWidth: CGFloat) -> CGSize {
        let width = max(700, bottomWidth + compactEarRadius * 2 + 64)
        let height = expandedHeight(geometry: geometry) + 48
        return CGSize(width: width, height: height)
    }
}

final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class NotchPanelController {
    private let appState: AppState
    private var panel: NotchPanel?
    private var hostingView: NSHostingView<NotchIslandView>?
    private var cancellables = Set<AnyCancellable>()

    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var hoverDebounceWork: DispatchWorkItem?
    private var fullscreenTimer: Timer?
    private var isHiddenForFullscreen = false

    private var currentGeometry: NotchGeometry?

    init(appState: AppState) {
        self.appState = appState
        setupPanel()
        bindState()
        installMouseMonitors()
        startFullscreenCheck()
        refreshPanelVisibilityAndLayout()
    }

    deinit {
        if let globalMouseMonitor { NSEvent.removeMonitor(globalMouseMonitor) }
        if let localMouseMonitor { NSEvent.removeMonitor(localMouseMonitor) }
        fullscreenTimer?.invalidate()
    }

    private func setupPanel() {
        let initialRect = NSRect(x: 0, y: 0, width: 700, height: 262)
        let panel = NotchPanel(
            contentRect: initialRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true

        let rootView = NotchIslandView(
            appState: appState,
            onToggleExpand: { [weak self] in
                self?.toggleExpand()
            }
        )
        let hosting = NSHostingView(rootView: rootView)
        hosting.frame = initialRect
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting

        self.panel = panel
        self.hostingView = hosting
    }

    private func bindState() {
        appState.$isNotchExpanded
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.refreshVisibilityAndHitTestingOnly()
            }
            .store(in: &cancellables)

        Publishers.CombineLatest3(
            appState.settings.$showNotchIsland,
            appState.settings.$notchScreenMode,
            appState.settings.$notchBottomWidth
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _, _, _ in
            self?.refreshPanelVisibilityAndLayout()
        }
        .store(in: &cancellables)

        Publishers.CombineLatest3(
            appState.settings.$hideWhenPaused,
            appState.settings.$hideInFullscreen,
            appState.settings.$showNotchBottomLyrics
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _, _, _ in
            self?.refreshVisibilityAndHitTestingOnly()
        }
        .store(in: &cancellables)

        Publishers.CombineLatest4(
            appState.spotify.$isSpotifyRunning,
            appState.spotify.$playbackState,
            appState.spotify.$currentTrack,
            appState.spotify.$automationPermissionDenied
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _, _, _, _ in
            self?.refreshVisibilityAndHitTestingOnly()
        }
        .store(in: &cancellables)

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshPanelVisibilityAndLayout()
            }
        }
    }

    private func targetScreen() -> NSScreen? {
        switch appState.settings.notchScreenMode {
        case .autoNotch:
            if let notched = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) {
                return notched
            }
            return NSScreen.main ?? NSScreen.screens.first
        case .mainScreen:
            return NSScreen.main ?? NSScreen.screens.first
        }
    }

    private func shouldShowPanel() -> Bool {
        guard appState.settings.showNotchIsland else { return false }
        if appState.settings.hideInFullscreen && isHiddenForFullscreen { return false }

        if appState.isNotchExpanded { return true }
        if appState.spotify.automationPermissionDenied && appState.spotify.isSpotifyRunning {
            return true
        }
        guard appState.spotify.isSpotifyRunning, appState.spotify.currentTrack != nil else {
            return false
        }
        if appState.settings.hideWhenPaused && appState.spotify.playbackState != .playing {
            return false
        }
        return true
    }

    func refreshPanelVisibilityAndLayout() {
        guard let panel, let screen = targetScreen() else { return }

        let geometry = NotchGeometry.resolve(for: screen)
        currentGeometry = geometry

        let canvas = NotchLayoutMetrics.canvasSize(
            geometry: geometry,
            bottomWidth: CGFloat(appState.settings.notchBottomWidth)
        )
        let targetFrame = NSRect(
            x: round(geometry.screenFrame.midX - canvas.width / 2),
            y: round(geometry.screenFrame.maxY - canvas.height),
            width: canvas.width,
            height: canvas.height
        )
        if panel.frame != targetFrame {
            panel.setFrame(targetFrame, display: true, animate: false)
        }

        refreshVisibilityAndHitTestingOnly()
    }

    private func refreshVisibilityAndHitTestingOnly() {
        guard let panel else { return }
        if shouldShowPanel() {
            if !panel.isVisible {
                panel.orderFrontRegardless()
            }
            updateClickThrough()
        } else {
            if panel.isVisible {
                panel.orderOut(nil)
            }
            panel.ignoresMouseEvents = true
        }
    }

    private func visibleIslandRect(for geometry: NotchGeometry) -> NSRect {
        let size: CGSize
        if appState.isNotchExpanded {
            size = CGSize(
                width: NotchLayoutMetrics.expandedWidth,
                height: NotchLayoutMetrics.expandedHeight(geometry: geometry)
            )
        } else {
            let showBottom = appState.settings.showNotchBottomLyrics &&
                (appState.spotify.currentTrack != nil || appState.spotify.automationPermissionDenied)
            let hasTranslation = appState.settings.showTranslation &&
                !(appState.currentLyricLine?.translation ?? "").isEmpty
            size = NotchLayoutMetrics.compactSize(
                geometry: geometry,
                showBottom: showBottom,
                hasTranslation: hasTranslation,
                bottomWidth: CGFloat(appState.settings.notchBottomWidth)
            )
        }

        return NSRect(
            x: geometry.screenFrame.midX - size.width / 2,
            y: geometry.screenFrame.maxY - size.height,
            width: size.width,
            height: size.height
        )
    }

    private func updateClickThrough() {
        guard let panel, panel.isVisible, let geometry = currentGeometry else { return }
        let hitRect = visibleIslandRect(for: geometry).insetBy(dx: -4, dy: -4)
        let inside = hitRect.contains(NSEvent.mouseLocation)
        if panel.ignoresMouseEvents == inside {
            panel.ignoresMouseEvents = !inside
        }
    }

    private func toggleExpand() {
        appState.isNotchExpanded.toggle()
    }

    // MARK: - Mouse Hover Detection

    private func installMouseMonitors() {
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved]) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleMouseMoved()
            }
        }
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { [weak self] event in
            Task { @MainActor [weak self] in
                self?.handleMouseMoved()
            }
            return event
        }
    }

    private func handleMouseMoved() {
        guard let panel,
              panel.isVisible,
              let geometry = currentGeometry else {
            return
        }

        updateClickThrough()

        guard appState.settings.notchHoverToExpand else {
            return
        }

        let mouse = NSEvent.mouseLocation
        let activeZone = visibleIslandRect(for: geometry).insetBy(
            dx: appState.isNotchExpanded ? -10 : -4,
            dy: appState.isNotchExpanded ? -10 : -4
        )

        let inside = activeZone.contains(mouse)
        if inside == appState.isNotchExpanded {
            hoverDebounceWork?.cancel()
            hoverDebounceWork = nil
            return
        }

        hoverDebounceWork?.cancel()
        let delay: TimeInterval = inside ? 0.08 : 0.22
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if inside && !self.appState.isNotchExpanded {
                self.appState.isNotchExpanded = true
            } else if !inside && self.appState.isNotchExpanded {
                self.appState.isNotchExpanded = false
            }
        }
        hoverDebounceWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    // MARK: - Fullscreen Detection

    private func startFullscreenCheck() {
        fullscreenTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.checkFullscreen()
            }
        }
    }

    private func checkFullscreen() {
        guard appState.settings.hideInFullscreen, let screen = targetScreen() else {
            if isHiddenForFullscreen {
                isHiddenForFullscreen = false
                refreshVisibilityAndHitTestingOnly()
            }
            return
        }

        let shouldHide = (screen == NSScreen.main) && !NSMenu.menuBarVisible()

        if isHiddenForFullscreen != shouldHide {
            isHiddenForFullscreen = shouldHide
            refreshVisibilityAndHitTestingOnly()
        }
    }
}
