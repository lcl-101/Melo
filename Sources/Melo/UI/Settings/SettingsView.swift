import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum SettingsTab: String, CaseIterable, Identifiable {
    case general = "通用"
    case notch = "灵动岛"
    case floating = "悬浮窗"
    case menuBar = "菜单栏"
    case lyricsAndTranslation = "歌词与翻译"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .general: return "gearshape"
        case .notch: return "macbook"
        case .floating: return "rectangle.on.rectangle"
        case .menuBar: return "menubar.rectangle"
        case .lyricsAndTranslation: return "character.bubble"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var appState: AppState
    @ObservedObject private var settings: AppSettings
    @ObservedObject private var spotify: SpotifyMonitor
    let onResetFloatingPosition: () -> Void

    @State private var selectedTab: SettingsTab = .general
    @State private var searchQuery: String = ""
    @State private var pastedLyricsText: String = ""
    @State private var importError: String = ""

    init(appState: AppState, onResetFloatingPosition: @escaping () -> Void) {
        self.appState = appState
        self._settings = ObservedObject(wrappedValue: appState.settings)
        self._spotify = ObservedObject(wrappedValue: appState.spotify)
        self.onResetFloatingPosition = onResetFloatingPosition
    }

    var body: some View {
        NavigationSplitView {
            List(SettingsTab.allCases, selection: $selectedTab) { tab in
                Label(tab.rawValue, systemImage: tab.icon)
                    .tag(tab)
            }
            .listStyle(.sidebar)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 0) {
                    Divider()
                    Button(role: .destructive) {
                        NSApp.terminate(nil)
                    } label: {
                        Label("退出 Melo", systemImage: "power")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .foregroundStyle(.red)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
                .background(.bar)
            }
            .navigationSplitViewColumnWidth(min: 155, ideal: 170, max: 190)
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch selectedTab {
                    case .general:
                        generalTab
                    case .notch:
                        notchTab
                    case .floating:
                        floatingTab
                    case .menuBar:
                        menuBarTab
                    case .lyricsAndTranslation:
                        lyricsAndTranslationTab
                    }
                }
                .padding(22)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(minWidth: 680, minHeight: 500)
        .onAppear {
            if searchQuery.isEmpty, let track = spotify.currentTrack {
                searchQuery = "\(track.name) \(track.artist)"
            }
        }
    }

    // MARK: - General Tab

    private var generalTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionTitle("Spotify 连接状态")
            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Circle()
                            .fill(spotifyStatusColor)
                            .frame(width: 9, height: 9)
                        Text(spotifyStatusText)
                            .font(.body.weight(.medium))
                        Spacer()
                        if spotify.automationPermissionDenied {
                            Button("前往系统设置授权") {
                                spotify.openAutomationSettings()
                            }
                            .buttonStyle(.borderedProminent)
                        } else {
                            Button("立即刷新") {
                                spotify.pollNow()
                            }
                            .buttonStyle(.bordered)
                        }
                    }

                    if let track = spotify.currentTrack {
                        Divider()
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(track.name) — \(track.artist)")
                                    .font(.subheadline.weight(.semibold))
                                Text("\(appState.lyricsStatus.summaryText)  \(appState.translationStatus.summaryText)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("重新匹配歌词") {
                                appState.reloadLyrics()
                            }
                            .controlSize(.small)
                        }
                    }
                }
                .padding(8)
            }

            sectionTitle("显示行为")
            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Spotify 暂停时自动隐藏歌词", isOn: $settings.hideWhenPaused)
                    Toggle("进入全屏应用时自动隐藏灵动岛", isOn: $settings.hideInFullscreen)
                }
                .padding(8)
            }

            sectionTitle("全局快捷键")
            GroupBox {
                VStack(spacing: 6) {
                    ForEach(HotKeyAction.allCases, id: \.rawValue) { action in
                        HStack {
                            Text(action.title)
                                .font(.subheadline)
                            Spacer()
                            Text(action.shortcutDisplay)
                                .font(.system(.caption, design: .monospaced))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(Color.secondary.opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
                        }
                    }
                }
                .padding(8)
            }
        }
    }

    private var spotifyStatusColor: Color {
        if spotify.automationPermissionDenied { return .orange }
        if !spotify.isSpotifyRunning { return .gray }
        return spotify.playbackState == .playing ? .green : .yellow
    }

    private var spotifyStatusText: String {
        if spotify.automationPermissionDenied {
            return "未获得控制 Spotify 的自动化权限（错误 -1743）"
        }
        if !spotify.isSpotifyRunning {
            return "Spotify 未运行"
        }
        switch spotify.playbackState {
        case .playing: return "Spotify 正在播放"
        case .paused: return "Spotify 已暂停"
        case .stopped: return "Spotify 已停止"
        }
    }

    // MARK: - Notch Tab

    private var notchTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionTitle("刘海灵动岛设置")
            GroupBox {
                VStack(alignment: .leading, spacing: 12) {
                    Toggle("启用刘海灵动岛", isOn: $settings.showNotchIsland)
                    Toggle("显示灵动岛底部实时歌词", isOn: $settings.showNotchBottomLyrics)
                    Toggle("鼠标悬停自动展开控制面板", isOn: $settings.notchHoverToExpand)

                    Divider()

                    Picker("显示屏幕", selection: $settings.notchScreenMode) {
                        ForEach(NotchScreenMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }

                    HStack {
                        Text("底部歌词条宽度")
                        Slider(value: $settings.notchBottomWidth, in: 260...560, step: 10)
                        Text("\(Int(settings.notchBottomWidth)) px")
                            .monospacedDigit()
                            .frame(width: 55, alignment: .trailing)
                    }
                }
                .padding(8)
            }
        }
    }

    // MARK: - Floating Tab

    private var floatingTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionTitle("桌面悬浮歌词窗")
            GroupBox {
                VStack(alignment: .leading, spacing: 12) {
                    Toggle("显示桌面悬浮歌词窗", isOn: $settings.showFloatingWindow)
                    Toggle("锁定位置（启用鼠标点击穿透）", isOn: $settings.floatingWindowLocked)
                    Toggle("鼠标经过时自动半透明避让", isOn: $settings.floatingHoverToHide)
                    Toggle("显示下一句歌词预览", isOn: $settings.floatingShowNextLine)

                    Divider()

                    HStack {
                        Text("主歌词字号")
                        Slider(value: $settings.floatingFontSize, in: 16...44, step: 1)
                        Text("\(Int(settings.floatingFontSize)) pt")
                            .monospacedDigit()
                            .frame(width: 48, alignment: .trailing)
                    }

                    HStack {
                        Text("翻译字号")
                        Slider(value: $settings.floatingTranslationFontSize, in: 11...28, step: 1)
                        Text("\(Int(settings.floatingTranslationFontSize)) pt")
                            .monospacedDigit()
                            .frame(width: 48, alignment: .trailing)
                    }

                    HStack {
                        Text("背景黑底不透明度")
                        Slider(value: $settings.floatingBackgroundOpacity, in: 0.0...0.85, step: 0.05)
                        Text("\(Int(settings.floatingBackgroundOpacity * 100))%")
                            .monospacedDigit()
                            .frame(width: 48, alignment: .trailing)
                    }

                    HStack(spacing: 24) {
                        ColorPicker(
                            "主歌词颜色",
                            selection: Binding(
                                get: { Color(hex: settings.floatingTextColorHex, fallback: .white) },
                                set: { settings.floatingTextColorHex = $0.toHexString() }
                            )
                        )
                        ColorPicker(
                            "翻译颜色",
                            selection: Binding(
                                get: { Color(hex: settings.floatingTranslationColorHex, fallback: .gray) },
                                set: { settings.floatingTranslationColorHex = $0.toHexString() }
                            )
                        )
                    }

                    Divider()

                    Button("重置悬浮窗到默认底部居中位置") {
                        onResetFloatingPosition()
                    }
                }
                .padding(8)
            }
        }
    }

    // MARK: - Menu Bar Tab

    private var menuBarTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionTitle("菜单栏歌词")
            GroupBox {
                VStack(alignment: .leading, spacing: 12) {
                    Toggle("在顶部菜单栏显示当前歌词", isOn: $settings.showMenuBarLyrics)
                    Toggle("菜单栏歌词附加翻译", isOn: $settings.menuBarShowTranslation)

                    HStack {
                        Text("最大显示宽度")
                        Slider(value: $settings.menuBarMaxWidth, in: 120...420, step: 10)
                        Text("\(Int(settings.menuBarMaxWidth)) px")
                            .monospacedDigit()
                            .frame(width: 55, alignment: .trailing)
                    }
                }
                .padding(8)
            }
        }
    }

    // MARK: - Lyrics & Translation Tab

    private var lyricsAndTranslationTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionTitle("歌词翻译设置")
            GroupBox {
                VStack(alignment: .leading, spacing: 12) {
                    Toggle("启用歌词翻译", isOn: $settings.showTranslation)
                    Toggle("统一转换为简体中文歌词（不显示繁体）", isOn: $settings.convertLyricsToSimplifiedChinese)
                    Toggle("优先使用歌词源自带双语翻译", isOn: $settings.preferEmbeddedTranslation)

                    Picker("翻译引擎", selection: $settings.translationEngine) {
                        ForEach(TranslationEngine.allCases) { engine in
                            Text(engine.displayName).tag(engine)
                        }
                    }

                    Picker("目标语言", selection: $settings.targetLanguage) {
                        ForEach(TargetLanguage.allCases) { lang in
                            Text(lang.displayName).tag(lang)
                        }
                    }

                    if settings.translationEngine == .auto || settings.translationEngine == .apple {
                        Divider()
                        Text("Apple 本地翻译语言包（macOS 离线翻译）")
                            .font(.subheadline.weight(.medium))
                        AppleTranslationBridge(targetLanguage: settings.targetLanguage)
                    }

                    if settings.translationEngine == .openAI {
                        Divider()
                        TextField("API Base URL", text: $settings.openAIBaseURL)
                            .textFieldStyle(.roundedBorder)
                        SecureField("API Key", text: $settings.openAIAPIKey)
                            .textFieldStyle(.roundedBorder)
                        TextField("Model（如 gpt-4o-mini / deepseek-chat）", text: $settings.openAIModel)
                            .textFieldStyle(.roundedBorder)
                    }
                }
                .padding(8)
            }

            sectionTitle("歌词源与本地导入")
            GroupBox {
                VStack(alignment: .leading, spacing: 12) {
                    Toggle("启用多源自动补齐歌词（QQ音乐 / 酷狗 / 网易云）", isOn: $settings.enableNeteaseFallback)

                    HStack {
                        Text("本地 LRC 目录：")
                        Text(settings.localLyricsFolderPath.isEmpty ? "未设置" : settings.localLyricsFolderPath)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Button("选择目录") {
                            chooseLocalLyricsFolder()
                        }
                        if !settings.localLyricsFolderPath.isEmpty {
                            Button("清除") {
                                settings.localLyricsFolderPath = ""
                            }
                        }
                    }

                    Divider()

                    HStack {
                        Text("为当前歌曲导入本地 .lrc 文件：")
                        Spacer()
                        Button("导入 .lrc...") {
                            importLRCForCurrentTrack()
                        }
                        .disabled(spotify.currentTrack == nil)
                    }

                    if !importError.isEmpty {
                        Text(importError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }

                    Divider()

                    HStack {
                        Button("打开缓存目录") {
                            appState.openSupportDirectory()
                        }
                        Button("清空歌词与翻译缓存") {
                            appState.clearAllCaches()
                        }
                    }
                }
                .padding(8)
            }

            sectionTitle("手动搜索与更换当前歌曲歌词")
            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        TextField("输入歌名 / 歌手", text: $searchQuery)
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
                            Text("正在搜索候选歌词...")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } else if !appState.manualSearchResults.isEmpty {
                        VStack(spacing: 6) {
                            ForEach(appState.manualSearchResults.prefix(8)) { candidate in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(candidate.title) — \(candidate.artist)")
                                            .font(.subheadline.weight(.medium))
                                            .lineLimit(1)
                                        Text("\(candidate.source) · \(candidate.hasSynced ? "逐句时间轴" : "纯文本")\(candidate.translationLRC != nil ? " · 含双语翻译" : "")")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button("应用") {
                                        appState.applyCandidate(candidate)
                                    }
                                    .controlSize(.small)
                                    .disabled(spotify.currentTrack == nil)
                                }
                                .padding(.vertical, 3)
                                Divider()
                            }
                        }
                    }

                    Divider()

                    VStack(alignment: .leading, spacing: 6) {
                        Text("粘贴自定义歌词（支持 LRC 或纯文本自动配时）")
                            .font(.subheadline.weight(.medium))
                        TextEditor(text: $pastedLyricsText)
                            .font(.system(size: 12, design: .monospaced))
                            .frame(height: 96)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
                            )
                        HStack {
                            Spacer()
                            Button("保存并应用到当前歌曲") {
                                appState.applyPastedLyrics(pastedLyricsText)
                                pastedLyricsText = ""
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(spotify.currentTrack == nil || pastedLyricsText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                }
                .padding(8)
            }
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.headline)
    }

    private func chooseLocalLyricsFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            settings.localLyricsFolderPath = url.path
        }
    }

    private func importLRCForCurrentTrack() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [UTType(filenameExtension: "lrc") ?? .plainText, .plainText]
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try appState.importLocalLRC(url: url)
                importError = ""
            } catch {
                importError = "导入失败：\(error.localizedDescription)"
            }
        }
    }
}
