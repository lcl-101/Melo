import AppKit
import MeloCore
import SwiftUI

struct NotchShape: Shape {
    var topCornerRadius: CGFloat
    var bottomCornerRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topCornerRadius, bottomCornerRadius) }
        set {
            topCornerRadius = newValue.first
            bottomCornerRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let rT = min(topCornerRadius, rect.width / 4, rect.height / 2)
        let rB = min(bottomCornerRadius, (rect.width - rT * 2) / 2, rect.height - rT)

        var path = Path()
        // Top-left concave ear flaring outward at y = 0
        path.move(to: CGPoint(x: 0, y: 0))
        path.addQuadCurve(
            to: CGPoint(x: rT, y: rT),
            control: CGPoint(x: rT, y: 0)
        )
        // Left vertical side down to bottom-left corner
        path.addLine(to: CGPoint(x: rT, y: rect.height - rB))
        path.addQuadCurve(
            to: CGPoint(x: rT + rB, y: rect.height),
            control: CGPoint(x: rT, y: rect.height)
        )
        // Bottom edge
        path.addLine(to: CGPoint(x: rect.width - rT - rB, y: rect.height))
        path.addQuadCurve(
            to: CGPoint(x: rect.width - rT, y: rect.height - rB),
            control: CGPoint(x: rect.width - rT, y: rect.height)
        )
        // Right vertical side up to top-right concave ear
        path.addLine(to: CGPoint(x: rect.width - rT, y: rT))
        path.addQuadCurve(
            to: CGPoint(x: rect.width, y: 0),
            control: CGPoint(x: rect.width - rT, y: 0)
        )
        path.closeSubpath()
        return path
    }
}

struct NotchIslandView: View {
    @ObservedObject var appState: AppState
    let onToggleExpand: () -> Void

    @ObservedObject private var settings: AppSettings
    @ObservedObject private var spotify: SpotifyMonitor
    @ObservedObject private var artworkLoader: ArtworkLoader

    init(appState: AppState, onToggleExpand: @escaping () -> Void) {
        self.appState = appState
        self.onToggleExpand = onToggleExpand
        self._settings = ObservedObject(wrappedValue: appState.settings)
        self._spotify = ObservedObject(wrappedValue: appState.spotify)
        self._artworkLoader = ObservedObject(wrappedValue: appState.artworkLoader)
    }

    var body: some View {
        let geometry = resolveGeometry()
        let isExpanded = appState.isNotchExpanded
        let accent = Color(nsColor: artworkLoader.accentColor)
        let pastelAccent = Color(nsColor: artworkLoader.pastelAccentColor)

        let showBottom = settings.showNotchBottomLyrics &&
            (spotify.currentTrack != nil || spotify.automationPermissionDenied)
        let hasTranslation = settings.showTranslation &&
            !(appState.currentLyricLine?.translation ?? "").isEmpty
        let compactSize = NotchLayoutMetrics.compactSize(
            geometry: geometry,
            showBottom: showBottom,
            hasTranslation: hasTranslation,
            bottomWidth: CGFloat(settings.notchBottomWidth)
        )

        let targetWidth = isExpanded ? NotchLayoutMetrics.expandedWidth : compactSize.width
        let targetHeight = isExpanded ? NotchLayoutMetrics.expandedHeight(geometry: geometry) : compactSize.height
        let topEarRadius = isExpanded ? NotchLayoutMetrics.expandedEarRadius : NotchLayoutMetrics.compactEarRadius
        let bottomRadius = isExpanded ? NotchLayoutMetrics.expandedBottomRadius : NotchLayoutMetrics.compactBottomRadius
        let islandShape = NotchShape(topCornerRadius: topEarRadius, bottomCornerRadius: bottomRadius)

        let morphAnimation: Animation = isExpanded
            ? .spring(response: 0.40, dampingFraction: 0.78)
            : .spring(response: 0.32, dampingFraction: 0.88)

        ZStack(alignment: .top) {
            ZStack {
                Color.black.opacity(0.96)
                RadialGradient(
                    colors: [accent.opacity(isExpanded ? 0.16 : 0.0), .clear],
                    center: .topLeading,
                    startRadius: 10,
                    endRadius: 280
                )
            }
            .frame(width: targetWidth, height: targetHeight, alignment: .top)
            .overlay(alignment: .top) {
                compactLayer(geometry: geometry, showBottom: showBottom, pastelAccent: pastelAccent)
                    .frame(
                        width: compactSize.width,
                        height: compactSize.height,
                        alignment: geometry.hasPhysicalNotch ? .top : .center
                    )
                    .opacity(isExpanded ? 0 : 1)
                    .scaleEffect(isExpanded ? 0.92 : 1.0, anchor: .top)
                    .allowsHitTesting(!isExpanded)
            }
            .overlay(alignment: .top) {
                expandedLayer(geometry: geometry, accent: accent)
                    .frame(
                        width: NotchLayoutMetrics.expandedWidth,
                        height: NotchLayoutMetrics.expandedHeight(geometry: geometry),
                        alignment: .top
                    )
                    .opacity(isExpanded ? 1 : 0)
                    .scaleEffect(isExpanded ? 1.0 : 0.92, anchor: .top)
                    .blur(radius: isExpanded ? 0 : 3)
                    .allowsHitTesting(isExpanded)
            }
            .clipShape(islandShape)
            .overlay(
                islandShape
                    .stroke(Color.white.opacity(isExpanded ? 0.12 : 0.08), lineWidth: 0.75)
            )
            .shadow(
                color: .black.opacity(isExpanded ? 0.46 : 0.24),
                radius: isExpanded ? 18 : 7,
                x: 0,
                y: isExpanded ? 9 : 3
            )
            .animation(morphAnimation, value: isExpanded)
            .animation(.easeInOut(duration: 0.22), value: compactSize.height)
            .animation(.easeInOut(duration: 0.22), value: compactSize.width)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func resolveGeometry() -> NotchGeometry {
        let screen: NSScreen?
        switch settings.notchScreenMode {
        case .autoNotch:
            screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main ?? NSScreen.screens.first
        case .mainScreen:
            screen = NSScreen.main ?? NSScreen.screens.first
        }
        if let screen {
            return NotchGeometry.resolve(for: screen)
        }
        return NotchGeometry(
            screenFrame: NSRect(x: 0, y: 0, width: 1440, height: 900),
            hasPhysicalNotch: false,
            notchWidth: 112,
            topBarHeight: 30
        )
    }

    // MARK: - Compact Layer

    @ViewBuilder
    private func compactLayer(geometry: NotchGeometry, showBottom: Bool, pastelAccent: Color) -> some View {
        let earPadding = NotchLayoutMetrics.compactEarRadius

        if geometry.hasPhysicalNotch {
            let topInnerWidth = NotchLayoutMetrics.compactTopWidth(geometry: geometry) - earPadding * 2
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    HStack {
                        artworkThumbnail(size: 20, cornerRadius: 5)
                    }
                    .frame(width: NotchLayoutMetrics.wingWidth, height: geometry.topBarHeight)

                    Spacer()
                        .frame(width: geometry.notchWidth, height: geometry.topBarHeight)

                    HStack {
                        compactEqualizerOrPause(color: pastelAccent)
                    }
                    .frame(width: NotchLayoutMetrics.wingWidth, height: geometry.topBarHeight)
                }
                .frame(width: topInnerWidth, height: geometry.topBarHeight)
                .padding(.horizontal, earPadding)

                if showBottom {
                    compactLyricText(color: pastelAccent)
                        .padding(.horizontal, earPadding + 12)
                        .padding(.bottom, 5)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                onToggleExpand()
            }
        } else {
            // Non-notched screen: Reference Image 1 single-bar layout
            HStack(spacing: 10) {
                artworkThumbnail(size: 24, cornerRadius: 6)

                if showBottom {
                    compactLyricText(color: pastelAccent)
                } else {
                    Text(spotify.currentTrack?.name ?? "Melo")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(pastelAccent)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity)
                }

                compactEqualizerOrPause(color: pastelAccent)
                    .frame(width: 22)
            }
            .padding(.horizontal, earPadding + 10)
            .contentShape(Rectangle())
            .onTapGesture {
                onToggleExpand()
            }
        }
    }

    @ViewBuilder
    private func compactEqualizerOrPause(color: Color) -> some View {
        if spotify.playbackState == .playing {
            EqualizerBarsView(color: color)
        } else {
            Image(systemName: "pause.fill")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(color.opacity(0.85))
        }
    }

    private func compactLyricText(color: Color) -> some View {
        let primaryText: String = {
            if spotify.automationPermissionDenied {
                return "需要授权控制 Spotify（点击展开）"
            }
            if let line = appState.currentLyricLine {
                return line.text
            }
            switch appState.lyricsStatus {
            case .loading: return "正在加载歌词..."
            case .instrumental: return "纯音乐"
            case .notFound: return spotify.currentTrack?.name ?? "暂无歌词"
            default: return spotify.currentTrack?.name ?? ""
            }
        }()

        let translationText: String? = {
            guard settings.showTranslation,
                  let trans = appState.currentLyricLine?.translation,
                  !trans.isEmpty else {
                return nil
            }
            return trans
        }()

        return VStack(spacing: 1) {
            Text(primaryText)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(color)
                .lineLimit(1)
                .truncationMode(.tail)
                .id("p-\(primaryText)")
                .transition(.opacity)

            if let translationText {
                Text(translationText)
                    .font(.system(size: 10.5, weight: .regular))
                    .foregroundStyle(color.opacity(0.76))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .id("t-\(translationText)")
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity)
        .animation(.easeInOut(duration: 0.2), value: primaryText)
        .animation(.easeInOut(duration: 0.2), value: translationText)
    }

    // MARK: - Expanded Layer (Reference Image 2)

    private func expandedLayer(geometry: NotchGeometry, accent: Color) -> some View {
        let topPad: CGFloat = geometry.hasPhysicalNotch ? max(8, geometry.topBarHeight - 8) : 10

        return VStack(spacing: 8) {
            // Top micro header bar
            HStack(spacing: 12) {
                Button {
                    settings.showFloatingWindow.toggle()
                } label: {
                    Image(systemName: "text.alignleft")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(settings.showFloatingWindow ? .white : .white.opacity(0.5))
                }
                .buttonStyle(.plain)
                .help("开关桌面悬浮歌词")

                if abs(appState.currentTrackOffset) >= 0.05 {
                    Text(String(format: "偏移 %+.1fs", appState.currentTrackOffset))
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(accent)
                }

                Spacer()

                Button {
                    settings.showTranslation.toggle()
                } label: {
                    Text("译")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(settings.showTranslation ? .black : .white.opacity(0.75))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            Capsule()
                                .fill(settings.showTranslation ? Color.white : Color.white.opacity(0.14))
                        )
                }
                .buttonStyle(.plain)
                .help("开启/关闭歌词翻译")

                Button {
                    appState.isNotchExpanded = false
                    appState.onOpenFullLyrics?()
                } label: {
                    Image(systemName: "rectangle.on.rectangle")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.88))
                }
                .buttonStyle(.plain)
                .help("打开大窗歌词")

                Button {
                    appState.isNotchExpanded = false
                    appState.onOpenSettings?()
                } label: {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.88))
                }
                .buttonStyle(.plain)
                .help("偏好设置")

                Button {
                    NSApp.terminate(nil)
                } label: {
                    Image(systemName: "power")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.red.opacity(0.88))
                }
                .buttonStyle(.plain)
                .help("退出 Melo")
            }
            .padding(.top, topPad)

            if spotify.automationPermissionDenied {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.yellow)
                    Text("请在系统设置中允许 Melo 控制 Spotify")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.white)
                    Spacer()
                    Button("前往授权") {
                        spotify.openAutomationSettings()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.mini)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.yellow.opacity(0.16), in: RoundedRectangle(cornerRadius: 8))
            }

            // Two-column main content
            HStack(alignment: .center, spacing: 18) {
                // Left column: artwork + track info + progress + transport
                HStack(spacing: 14) {
                    ZStack(alignment: .bottomTrailing) {
                        artworkThumbnail(size: 116, cornerRadius: 14)
                        SpotifyCornerBadge()
                            .offset(x: 4, y: 4)
                    }
                    .frame(width: 116, height: 116)

                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(spotify.currentTrack?.name ?? "未检测到 Spotify 播放")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Text(spotify.currentTrack?.artist ?? "请先打开并播放 Spotify")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.white.opacity(0.65))
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            Menu {
                                Button("歌词提前 0.5 秒 (+0.5s)") { appState.adjustOffset(by: 0.5) }
                                Button("歌词延后 0.5 秒 (-0.5s)") { appState.adjustOffset(by: -0.5) }
                                Button("重置偏移 (0.0s)") { appState.resetOffset() }
                                Divider()
                                Button("重新匹配歌词") { appState.reloadLyrics() }
                            } label: {
                                Image(systemName: "ellipsis.circle")
                                    .font(.system(size: 14))
                                    .foregroundStyle(.white.opacity(0.65))
                            }
                            .menuStyle(.borderlessButton)
                            .fixedSize()
                        }

                        // Progress bar + timestamps
                        let duration = max(1, spotify.currentTrack?.duration ?? 1)
                        let hasTrack = (spotify.currentTrack?.duration ?? 0) > 1
                        VStack(spacing: 4) {
                            GeometryReader { geo in
                                let progress = hasTrack ? min(1, max(0, spotify.position / duration)) : 0
                                ZStack(alignment: .leading) {
                                    Capsule()
                                        .fill(Color.white.opacity(0.22))
                                        .frame(height: 4)
                                    Capsule()
                                        .fill(Color.white)
                                        .frame(width: max(4, geo.size.width * progress), height: 4)
                                }
                                .frame(maxHeight: .infinity)
                                .contentShape(Rectangle())
                                .gesture(
                                    DragGesture(minimumDistance: 0)
                                        .onEnded { value in
                                            guard hasTrack else { return }
                                            let ratio = min(1, max(0, value.location.x / max(1, geo.size.width)))
                                            spotify.seek(to: Double(ratio) * duration)
                                        }
                                )
                            }
                            .frame(height: 10)

                            HStack {
                                Text(hasTrack ? formatTime(spotify.position) : "0:00")
                                Spacer()
                                Text(hasTrack ? formatTime(duration) : "0:00")
                            }
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.58))
                        }

                        // Transport controls
                        HStack(spacing: 24) {
                            Button {
                                spotify.previousTrack()
                            } label: {
                                Image(systemName: "backward.fill")
                                    .font(.system(size: 17))
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.white)

                            Button {
                                spotify.playPause()
                            } label: {
                                Image(systemName: spotify.playbackState == .playing ? "pause.fill" : "play.fill")
                                    .font(.system(size: 23))
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.white)

                            Button {
                                spotify.nextTrack()
                            } label: {
                                Image(systemName: "forward.fill")
                                    .font(.system(size: 17))
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.white)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 2)
                    }
                }
                .frame(width: 332)

                // Right column: multi-line scrolling lyrics preview
                NotchScrollingLyricsView(appState: appState)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxHeight: .infinity)
        }
        .padding(.horizontal, NotchLayoutMetrics.expandedEarRadius + 14)
        .padding(.bottom, 16)
    }

    @ViewBuilder
    private func artworkThumbnail(size: CGFloat, cornerRadius: CGFloat) -> some View {
        if let image = artworkLoader.currentImage {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(Color.white.opacity(0.14))
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.44, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
            }
            .frame(width: size, height: size)
        }
    }

    private func formatTime(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

private struct NotchScrollingLyricsView: View {
    @ObservedObject var appState: AppState
    @ObservedObject private var settings: AppSettings

    init(appState: AppState) {
        self.appState = appState
        self._settings = ObservedObject(wrappedValue: appState.settings)
    }

    var body: some View {
        if let doc = appState.currentDocument, !doc.lines.isEmpty {
            let activeIdx = appState.currentLineIndex ?? 0
            let start = max(0, activeIdx - 1)
            let end = min(doc.lines.count - 1, activeIdx + 3)
            let slice = Array(doc.lines[start...end].enumerated())

            VStack(spacing: 6) {
                ForEach(slice, id: \.element.id) { offset, line in
                    let actualIndex = start + offset
                    let isActive = actualIndex == appState.currentLineIndex
                    let distance = abs(actualIndex - activeIdx)

                    VStack(spacing: 1) {
                        Text(line.text)
                            .font(.system(size: isActive ? 15 : 13, weight: isActive ? .bold : .medium))
                            .foregroundStyle(isActive ? Color.white : Color.white.opacity(distance == 1 ? 0.48 : 0.25))
                            .multilineTextAlignment(.center)
                            .lineLimit(1)
                            .truncationMode(.tail)

                        if isActive, settings.showTranslation, let trans = line.translation, !trans.isEmpty {
                            Text(trans)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Color.white.opacity(0.74))
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if doc.isSynced {
                            appState.spotify.seek(to: max(0, line.time - doc.offset - appState.currentTrackOffset))
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .mask(
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: .white, location: 0.16),
                        .init(color: .white, location: 0.84),
                        .init(color: .clear, location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .animation(.easeInOut(duration: 0.24), value: appState.currentLineIndex)
        } else {
            VStack(spacing: 4) {
                Text(appState.lyricsStatus.summaryText)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct SpotifyCornerBadge: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6)
                .fill(Color(red: 0.11, green: 0.73, blue: 0.33))
            Image(systemName: "waveform")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.black)
        }
        .frame(width: 20, height: 20)
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(Color.black, lineWidth: 1.5)
        )
    }
}

private struct EqualizerBarsView: View {
    let color: Color

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.22)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 2.5) {
                ForEach(0..<4, id: \.self) { index in
                    let phase = sin(t * 6.5 + Double(index) * 1.4)
                    let height = 4.5 + (phase + 1.0) * 5.0
                    RoundedRectangle(cornerRadius: 1.2)
                        .fill(color)
                        .frame(width: 2.4, height: height)
                }
            }
            .frame(height: 15)
        }
    }
}
