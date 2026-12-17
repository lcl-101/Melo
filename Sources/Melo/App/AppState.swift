import AppKit
import Combine
import Foundation
import MeloCore

enum LyricsStatus: Equatable {
    case idle
    case loading
    case loaded(source: String, synced: Bool)
    case instrumental
    case notFound

    var summaryText: String {
        switch self {
        case .idle: return "等待播放"
        case .loading: return "正在匹配歌词..."
        case .loaded(let source, let synced):
            return synced ? "歌词来源：\(source)" : "纯文本歌词（\(source)）"
        case .instrumental: return "纯音乐，无歌词"
        case .notFound: return "未找到歌词"
        }
    }
}

enum TranslationStatus: Equatable {
    case idle
    case translating
    case ready
    case skipped
    case failed(String)

    var summaryText: String {
        switch self {
        case .idle: return ""
        case .translating: return "翻译中..."
        case .ready: return "已翻译"
        case .skipped: return ""
        case .failed(let msg): return "翻译失败：\(msg)"
        }
    }
}

@MainActor
final class AppState: ObservableObject {
    let settings: AppSettings
    let spotify: SpotifyMonitor
    let lyricsService: LyricsService
    let translationService: TranslationService
    let artworkLoader: ArtworkLoader

    @Published private(set) var lyricsStatus: LyricsStatus = .idle
    @Published private(set) var translationStatus: TranslationStatus = .idle
    @Published private(set) var currentDocument: LyricsDocument?
    @Published private(set) var currentTrackOffset: TimeInterval = 0
    @Published private(set) var currentLineIndex: Int?
    @Published var isNotchExpanded: Bool = false

    @Published var manualSearchResults: [LyricsCandidate] = []
    @Published var isSearchingCandidates: Bool = false

    var onOpenSettings: (() -> Void)?
    var onOpenFullLyrics: (() -> Void)?

    private var cancellables = Set<AnyCancellable>()
    private var lyricsTask: Task<Void, Never>?
    private var translationTask: Task<Void, Never>?
    private var lastLoadedTrackKey: String?

    init(
        settings: AppSettings? = nil,
        spotify: SpotifyMonitor? = nil,
        lyricsService: LyricsService = LyricsService(),
        translationService: TranslationService = TranslationService(),
        artworkLoader: ArtworkLoader? = nil
    ) {
        self.settings = settings ?? AppSettings()
        self.spotify = spotify ?? SpotifyMonitor()
        self.lyricsService = lyricsService
        self.translationService = translationService
        self.artworkLoader = artworkLoader ?? ArtworkLoader()

        bindUpdates()
    }

    var currentLyricLine: LyricLine? {
        guard let doc = currentDocument,
              let idx = currentLineIndex,
              idx >= 0, idx < doc.lines.count else {
            return nil
        }
        return doc.lines[idx]
    }

    var nextLyricLine: LyricLine? {
        guard let doc = currentDocument,
              let idx = currentLineIndex,
              idx + 1 < doc.lines.count else {
            return nil
        }
        return doc.lines[idx + 1]
    }

    private func bindUpdates() {
        spotify.$currentTrack
            .receive(on: RunLoop.main)
            .sink { [weak self] track in
                self?.handleTrackChange(track)
            }
            .store(in: &cancellables)

        spotify.$position
            .receive(on: RunLoop.main)
            .sink { [weak self] pos in
                self?.recalculateActiveLine(position: pos)
            }
            .store(in: &cancellables)

        // Retranslate when translation preferences change
        Publishers.CombineLatest3(
            settings.$showTranslation.removeDuplicates(),
            settings.$translationEngine.removeDuplicates(),
            settings.$targetLanguage.removeDuplicates()
        )
        .dropFirst()
        .receive(on: RunLoop.main)
        .sink { [weak self] show, _, _ in
            guard let self else { return }
            if show, let doc = self.currentDocument, let track = self.spotify.currentTrack {
                self.runTranslation(for: doc, track: track)
            } else if !show {
                self.translationTask?.cancel()
                self.translationStatus = .idle
            }
        }
        .store(in: &cancellables)

        settings.$convertLyricsToSimplifiedChinese
            .removeDuplicates()
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] convert in
                guard let self else { return }
                if convert, let doc = self.currentDocument {
                    self.currentDocument = doc.convertingToSimplifiedChinese()
                } else if !convert, let track = self.spotify.currentTrack {
                    self.loadLyrics(for: track, forceRefresh: false)
                }
            }
            .store(in: &cancellables)
    }

    private func handleTrackChange(_ track: TrackInfo?) {
        artworkLoader.load(urlString: track?.artworkURL)

        guard let track else {
            lyricsTask?.cancel()
            translationTask?.cancel()
            lastLoadedTrackKey = nil
            currentDocument = nil
            currentLineIndex = nil
            currentTrackOffset = 0
            lyricsStatus = .idle
            translationStatus = .idle
            return
        }

        let trackKey = "\(track.id)|\(track.name)|\(track.artist)"
        guard trackKey != lastLoadedTrackKey else { return }
        lastLoadedTrackKey = trackKey

        currentTrackOffset = lyricsService.offset(for: track.id)
        loadLyrics(for: track, forceRefresh: false)
    }

    func reloadLyrics() {
        guard let track = spotify.currentTrack else { return }
        loadLyrics(for: track, forceRefresh: true)
    }

    private func loadLyrics(for track: TrackInfo, forceRefresh: Bool) {
        lyricsTask?.cancel()
        translationTask?.cancel()

        currentDocument = nil
        currentLineIndex = nil
        lyricsStatus = .loading
        translationStatus = .idle

        let enableNetease = settings.enableNeteaseFallback
        let localFolder = settings.localLyricsFolderPath

        lyricsTask = Task { [weak self] in
            guard let self else { return }
            let result = await self.lyricsService.loadLyrics(
                for: track,
                enableNeteaseFallback: enableNetease,
                localFolderPath: localFolder,
                forceRefresh: forceRefresh
            )
            guard !Task.isCancelled else { return }

            switch result {
            case .found(let doc):
                let finalDoc = self.normalizedDocument(doc)
                self.currentDocument = finalDoc
                self.lyricsStatus = .loaded(source: finalDoc.source, synced: finalDoc.isSynced)
                self.recalculateActiveLine(position: self.spotify.position)
                if self.settings.showTranslation {
                    self.runTranslation(for: finalDoc, track: track)
                }
            case .instrumental:
                self.currentDocument = nil
                self.currentLineIndex = nil
                self.lyricsStatus = .instrumental
            case .notFound:
                self.currentDocument = nil
                self.currentLineIndex = nil
                self.lyricsStatus = .notFound
            }
        }
    }

    private func runTranslation(for document: LyricsDocument, track: TrackInfo) {
        translationTask?.cancel()
        translationStatus = .translating

        let engine = settings.translationEngine
        let target = settings.targetLanguage
        let preferEmbedded = settings.preferEmbeddedTranslation
        let openAIConfig = TranslationService.OpenAIConfig(
            baseURL: settings.openAIBaseURL,
            apiKey: settings.openAIAPIKey,
            model: settings.openAIModel
        )

        translationTask = Task { [weak self] in
            guard let self else { return }
            do {
                let translatedDoc = try await self.translationService.translateDocument(
                    document,
                    track: track,
                    engine: engine,
                    target: target,
                    preferEmbedded: preferEmbedded,
                    openAIConfig: openAIConfig
                )
                guard !Task.isCancelled else { return }
                let hasAnyTranslation = translatedDoc.lines.contains {
                    !($0.translation ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                }
                self.currentDocument = self.normalizedDocument(translatedDoc)
                self.translationStatus = hasAnyTranslation ? .ready : .skipped
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                self.translationStatus = .failed(error.localizedDescription)
            }
        }
    }

    private func recalculateActiveLine(position: TimeInterval) {
        guard let doc = currentDocument else {
            if currentLineIndex != nil {
                currentLineIndex = nil
            }
            return
        }
        let nextIndex = doc.activeLineIndex(at: position, userOffset: currentTrackOffset)
        if currentLineIndex != nextIndex {
            currentLineIndex = nextIndex
        }
    }

    func adjustOffset(by delta: TimeInterval) {
        guard let track = spotify.currentTrack else { return }
        let next = ((currentTrackOffset + delta) * 10).rounded() / 10
        currentTrackOffset = next
        lyricsService.setOffset(next, for: track.id)
        recalculateActiveLine(position: spotify.position)
    }

    func resetOffset() {
        guard let track = spotify.currentTrack else { return }
        currentTrackOffset = 0
        lyricsService.setOffset(0, for: track.id)
        recalculateActiveLine(position: spotify.position)
    }

    func searchCandidates(query: String) async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            manualSearchResults = []
            return
        }
        isSearchingCandidates = true
        let results = await lyricsService.searchAllCandidates(
            query: trimmed,
            enableNetease: settings.enableNeteaseFallback
        )
        manualSearchResults = results
        isSearchingCandidates = false
    }

    func applyCandidate(_ candidate: LyricsCandidate) {
        guard let track = spotify.currentTrack,
              let doc = candidate.toDocument(trackId: track.id) else {
            return
        }
        lyricsService.saveOverride(doc, for: track)
        applyLoadedDocument(doc, for: track)
    }

    func applyPastedLyrics(_ rawText: String) {
        guard let track = spotify.currentTrack else { return }
        let doc = lyricsService.savePastedLyrics(rawText, for: track)
        guard !doc.lines.isEmpty else { return }
        applyLoadedDocument(doc, for: track)
    }

    func importLocalLRC(url: URL) throws {
        guard let track = spotify.currentTrack else { return }
        let doc = try lyricsService.importLocalLRC(from: url, for: track)
        applyLoadedDocument(doc, for: track)
    }

    private func normalizedDocument(_ doc: LyricsDocument) -> LyricsDocument {
        settings.convertLyricsToSimplifiedChinese ? doc.convertingToSimplifiedChinese() : doc
    }

    private func applyLoadedDocument(_ doc: LyricsDocument, for track: TrackInfo) {
        let finalDoc = normalizedDocument(doc)
        currentDocument = finalDoc
        lyricsStatus = .loaded(source: finalDoc.source, synced: finalDoc.isSynced)
        recalculateActiveLine(position: spotify.position)
        if settings.showTranslation {
            runTranslation(for: finalDoc, track: track)
        }
    }

    func openSupportDirectory() {
        NSWorkspace.shared.open(lyricsService.supportDirectoryURL)
    }

    func clearAllCaches() {
        lyricsService.clearCaches()
        translationService.clearCache()
    }
}
