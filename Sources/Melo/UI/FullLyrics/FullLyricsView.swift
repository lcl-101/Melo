import AppKit
import MeloCore
import SwiftUI
import UniformTypeIdentifiers

struct FullLyricsView: View {
    @ObservedObject var appState: AppState
    @ObservedObject private var settings: AppSettings
    @ObservedObject private var spotify: SpotifyMonitor
    @ObservedObject private var artworkLoader: ArtworkLoader

    @State private var hoveredLineID: UUID?
    @State private var showSearchPopover = false
    @State private var searchQuery = ""
    @State private var pastedLyricsText = ""
    @State private var importError = ""

    init(appState: AppState) {
        self.appState = appState
        self._settings = ObservedObject(wrappedValue: appState.settings)
        self._spotify = ObservedObject(wrappedValue: appState.spotify)
        self._artworkLoader = ObservedObject(wrappedValue: appState.artworkLoader)
    }

    var body: some View {
        ZStack {
            ambientBackground

            HStack(spacing: 36) {
                leftPlayerColumn
                    .frame(minWidth: 280, maxWidth: 340)

                rightLyricsColumn
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.top, 38)
            .padding(.bottom, 24)
            .padding(.horizontal, 44)
        }
        .ignoresSafeArea()
        .frame(minWidth: 760, minHeight: 480)
        .onAppear {
            if searchQuery.isEmpty, let track = spotify.currentTrack {
                searchQuery = "\(track.name) \(track.artist)"
            }
        }
    }

    // MARK: - Ambient Blurred Artwork Background

    @ViewBuilder
    private var ambientBackground: some View {
        let accent = Color(nsColor: artworkLoader.accentColor)
        ZStack {
            Color(red: 0.08, green: 0.08, blue: 0.10)

            if let image = artworkLoader.currentImage {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .scaleEffect(1.35)
                    .blur(radius: 78)
                    .saturation(1.35)
                    .opacity(0.88)
                    .animation(.easeInOut(duration: 0.7), value: artworkLoader.currentImage)
            } else {
                RadialGradient(
                    colors: [accent.opacity(0.45), .clear],
                    center: .topLeading,
                    startRadius: 40,
                    endRadius: 560
                )
            }

            LinearGradient(
                colors: [
                    Color.black.opacity(0.24),
                    Color.black.opacity(0.38)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        .ignoresSafeArea()
    }

    // MARK: - Left Column (Artwork + Transport)

    private var leftPlayerColumn: some View {
        VStack(spacing: 22) {
            Spacer(minLength: 0)

            GeometryReader { geo in
                let side = min(geo.size.width, 320)
                Group {
                    if let image = artworkLoader.currentImage {
                        Image(nsImage: image)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    } else {
                        ZStack {
                            RoundedRectangle(cornerRadius: 18)
                                .fill(Color.white.opacity(0.12))
                            Image(systemName: "music.note")
                                .font(.system(size: 64, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.75))
                        }
                    }
                }
                .frame(width: side, height: side)
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .shadow(color: .black.opacity(0.38), radius: 24, x: 0, y: 12)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: 320, maxHeight: 320)

            VStack(spacing: 14) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(spotify.currentTrack?.name ?? "未检测到 Spotify 播放")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)

                        Text(spotify.currentTrack?.artist ?? "请先打开并播放 Spotify")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.white.opacity(0.72))
                            .lineLimit(1)
                    }

                    Spacer()

                    Menu {
                        Button("歌词提前 0.5 秒 (+0.5s)") { appState.adjustOffset(by: 0.5) }
                        Button("歌词延后 0.5 秒 (-0.5s)") { appState.adjustOffset(by: -0.5) }
                        Button("重置偏移 (0.0s)") { appState.resetOffset() }
                        Divider()
                        Button("重新匹配歌词") { appState.reloadLyrics() }
                        Button("偏好设置...") { appState.onOpenSettings?() }
                        Divider()
                        Button("退出 Melo") { NSApp.terminate(nil) }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.system(size: 18))
                            .foregroundStyle(.white.opacity(0.78))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }

                // Interactive progress bar
                let duration = max(1, spotify.currentTrack?.duration ?? 1)
                let hasTrack = (spotify.currentTrack?.duration ?? 0) > 1
                VStack(spacing: 6) {
                    GeometryReader { geo in
                        let progress = hasTrack ? min(1, max(0, spotify.position / duration)) : 0
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color.white.opacity(0.24))
                                .frame(height: 5)
                            Capsule()
                                .fill(Color.white.opacity(0.95))
                                .frame(width: max(5, geo.size.width * progress), height: 5)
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
                    .frame(height: 14)

                    HStack {
                        Text(hasTrack ? formatTime(spotify.position) : "0:00")
                        Spacer()
                        Text(hasTrack ? formatTime(duration) : "0:00")
                    }
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.65))
                }

                // Large transport controls
                HStack(spacing: 42) {
                    Button {
                        spotify.previousTrack()
                    } label: {
                        Image(systemName: "backward.fill")
                            .font(.system(size: 24))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.white.opacity(0.92))

                    Button {
                        spotify.playPause()
                    } label: {
                        Image(systemName: spotify.playbackState == .playing ? "pause.fill" : "play.fill")
                            .font(.system(size: 34))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.white)

                    Button {
                        spotify.nextTrack()
                    } label: {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 24))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.white.opacity(0.92))
                }
                .padding(.top, 4)
            }
            .frame(maxWidth: 320)

            Spacer(minLength: 0)
        }
    }

    // MARK: - Right Column (Synced Depth-Blurred Lyrics)

    private var rightLyricsColumn: some View {
        VStack(spacing: 12) {
            if let doc = appState.currentDocument, !doc.lines.isEmpty {
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(alignment: .leading, spacing: 20) {
                            Spacer().frame(height: 120)

                            ForEach(Array(doc.lines.enumerated()), id: \.element.id) { index, line in
                                let activeIdx = appState.currentLineIndex ?? 0
                                let isActive = index == appState.currentLineIndex
                                let distance = abs(index - activeIdx)
                                let isHovered = hoveredLineID == line.id
                                let blurAmount: CGFloat = (isActive || isHovered || !doc.isSynced)
                                    ? 0
                                    : min(3.4, CGFloat(distance) * 0.95)
                                let textOpacity: Double = (isActive || isHovered || !doc.isSynced)
                                    ? 1.0
                                    : max(0.28, 0.62 - Double(distance) * 0.1)

                                VStack(alignment: .leading, spacing: 5) {
                                    Text(line.text)
                                        .font(.system(size: isActive ? 28 : 24, weight: isActive ? .bold : .semibold))
                                        .foregroundStyle(.white.opacity(textOpacity))
                                        .fixedSize(horizontal: false, vertical: true)

                                    if settings.showTranslation, let trans = line.translation, !trans.isEmpty {
                                        Text(trans)
                                            .font(.system(size: isActive ? 17 : 15, weight: .medium))
                                            .foregroundStyle(.white.opacity(textOpacity * 0.78))
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .blur(radius: blurAmount)
                                .scaleEffect(isActive ? 1.02 : 1.0, anchor: .leading)
                                .contentShape(Rectangle())
                                .id(line.id)
                                .onHover { hovering in
                                    withAnimation(.easeInOut(duration: 0.16)) {
                                        hoveredLineID = hovering ? line.id : (hoveredLineID == line.id ? nil : hoveredLineID)
                                    }
                                }
                                .onTapGesture {
                                    if doc.isSynced {
                                        spotify.seek(to: max(0, line.time - doc.offset - appState.currentTrackOffset))
                                    }
                                }
                            }

                            Spacer().frame(height: 160)
                        }
                        .padding(.horizontal, 8)
                    }
                    .mask(
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.0),
                                .init(color: .white, location: 0.12),
                                .init(color: .white, location: 0.84),
                                .init(color: .clear, location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .onChange(of: appState.currentLineIndex) { _, newIndex in
                        guard let newIndex, newIndex >= 0, newIndex < doc.lines.count else { return }
                        withAnimation(.spring(response: 0.45, dampingFraction: 0.86)) {
                            proxy.scrollTo(doc.lines[newIndex].id, anchor: .center)
                        }
                    }
                    .onAppear {
                        if let activeIdx = appState.currentLineIndex, activeIdx < doc.lines.count {
                            proxy.scrollTo(doc.lines[activeIdx].id, anchor: .center)
                        }
                    }
                }
            } else {
                VStack(spacing: 10) {
                    Spacer()
                    Text(appState.lyricsStatus.summaryText)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.75))
                    if spotify.currentTrack != nil {
                        Button("手动搜索或导入歌词") {
                            if let track = spotify.currentTrack {
                                searchQuery = "\(track.name) \(track.artist)"
                            }
                            showSearchPopover = true
                        }
                        .buttonStyle(.bordered)
                        .tint(.white)
                    }
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            // Bottom bar: Translation toggle (left) + Search lyrics (right)
            HStack {
                Button {
                    settings.showTranslation.toggle()
                } label: {
                    Image(systemName: "character.bubble")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(settings.showTranslation ? .white : .white.opacity(0.5))
                        .padding(6)
                        .background(
                            Circle()
                                .fill(settings.showTranslation ? Color.white.opacity(0.20) : Color.clear)
                        )
                }
                .buttonStyle(.plain)
                .help("开启/关闭歌词翻译")

                if abs(appState.currentTrackOffset) >= 0.05 {
                    Text(String(format: "时间轴偏移 %+.1fs", appState.currentTrackOffset))
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.75))
                        .padding(.horizontal, 8)
                }

                Spacer()

                Button {
                    if let track = spotify.currentTrack, searchQuery.isEmpty {
                        searchQuery = "\(track.name) \(track.artist)"
                    }
                    showSearchPopover.toggle()
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(6)
                }
                .buttonStyle(.plain)
                .help("搜索或更换歌词")
                .popover(isPresented: $showSearchPopover, arrowEdge: .top) {
                    lyricsSearchPopover
                }
            }
            .padding(.horizontal, 8)
        }
    }

    private var lyricsSearchPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("搜索 / 导入歌词")
                .font(.headline)

            HStack {
                TextField("歌名 / 歌手", text: $searchQuery)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit {
                        Task { await appState.searchCandidates(query: searchQuery) }
                    }
                Button("搜索") {
                    Task { await appState.searchCandidates(query: searchQuery) }
                }
                .disabled(appState.isSearchingCandidates)
            }

            if appState.isSearchingCandidates {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("正在搜索...")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if !appState.manualSearchResults.isEmpty {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(appState.manualSearchResults.prefix(8)) { candidate in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(candidate.title) — \(candidate.artist)")
                                        .font(.subheadline.weight(.medium))
                                        .lineLimit(1)
                                    Text("\(candidate.source) · \(candidate.hasSynced ? "逐句" : "纯文本")\(candidate.translationLRC != nil ? " · 含翻译" : "")")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("应用") {
                                    appState.applyCandidate(candidate)
                                    showSearchPopover = false
                                }
                                .controlSize(.small)
                            }
                            Divider()
                        }
                    }
                }
                .frame(maxHeight: 220)
            }

            HStack {
                Button("导入本地 .lrc...") {
                    importLocalLRC()
                }
                .disabled(spotify.currentTrack == nil)

                Spacer()

                if !importError.isEmpty {
                    Text(importError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("粘贴自定义歌词（支持 LRC 或纯文本自动配时）")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                TextEditor(text: $pastedLyricsText)
                    .font(.system(size: 11.5, design: .monospaced))
                    .frame(height: 82)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
                    )
                HStack {
                    Spacer()
                    Button("保存并应用") {
                        appState.applyPastedLyrics(pastedLyricsText)
                        pastedLyricsText = ""
                        showSearchPopover = false
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(spotify.currentTrack == nil || pastedLyricsText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .padding(14)
        .frame(width: 380)
    }

    private func importLocalLRC() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [UTType(filenameExtension: "lrc") ?? .plainText, .plainText]
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try appState.importLocalLRC(url: url)
                importError = ""
                showSearchPopover = false
            } catch {
                importError = error.localizedDescription
            }
        }
    }

    private func formatTime(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
