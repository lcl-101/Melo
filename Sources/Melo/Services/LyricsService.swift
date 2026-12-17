import Foundation
import MeloCore

enum LyricsLoadResult: Sendable {
    case found(LyricsDocument)
    case instrumental
    case notFound
}

final class LyricsService {
    private let lrclib = LRCLIBProvider()
    private let qqMusic = QQMusicLyricsProvider()
    private let kugou = KugouLyricsProvider()
    private let netease = NeteaseLyricsProvider()
    private let fileManager = FileManager.default

    private let cacheDir: URL
    private let overridesDir: URL
    private let offsetsURL: URL
    private var trackOffsets: [String: TimeInterval] = [:]

    init() {
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("Melo", isDirectory: true)
        cacheDir = appSupport.appendingPathComponent("Cache", isDirectory: true)
        overridesDir = appSupport.appendingPathComponent("Overrides", isDirectory: true)
        offsetsURL = appSupport.appendingPathComponent("TrackOffsets.json", isDirectory: false)

        try? fileManager.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: overridesDir, withIntermediateDirectories: true)
        loadOffsets()
    }

    var supportDirectoryURL: URL {
        cacheDir.deletingLastPathComponent()
    }

    func offset(for trackId: String) -> TimeInterval {
        trackOffsets[trackId] ?? 0
    }

    func setOffset(_ value: TimeInterval, for trackId: String) {
        let rounded = (value * 10).rounded() / 10
        if abs(rounded) < 0.01 {
            trackOffsets.removeValue(forKey: trackId)
        } else {
            trackOffsets[trackId] = rounded
        }
        saveOffsets()
    }

    func loadLyrics(
        for track: TrackInfo,
        enableNeteaseFallback: Bool,
        localFolderPath: String,
        forceRefresh: Bool = false
    ) async -> LyricsLoadResult {
        // 1. User manual override (.json)
        if !forceRefresh, let overrideDoc = readJSON(at: overrideURL(for: track)) {
            return .found(overrideDoc)
        }

        // 2. Local folder .lrc lookup
        if let localDoc = loadFromLocalFolder(track: track, folderPath: localFolderPath) {
            return .found(localDoc)
        }

        // 3. Disk cache
        if !forceRefresh, let cachedDoc = readJSON(at: cacheURL(for: track)) {
            return .found(cachedDoc)
        }

        // 4. Primary: LRCLIB
        let lrcResult = await lrclib.fetchBestLyrics(for: track)
        var bestDoc = lrcResult.document

        let hasSynced = bestDoc?.isSynced == true
        let hasTranslation = bestDoc?.lines.contains(where: { !($0.translation ?? "").isEmpty }) == true
        let trackHasCJK = TitleCleaner.containsCJK(track.name) || TitleCleaner.containsCJK(track.artist)

        // 5. Concurrent multi-source auto-matching (QQ Music + Kugou + Netease)
        if enableNeteaseFallback && (!hasSynced || (!hasTranslation && !trackHasCJK) || bestDoc == nil) {
            let candidates = await fetchExtraSourceCandidates(for: track)
            if let topCandidate = pickBestCandidate(from: lrcResult.candidates + candidates, for: track),
               let candidateDoc = topCandidate.toDocument(trackId: track.id) {
                if bestDoc == nil {
                    bestDoc = candidateDoc
                } else if bestDoc?.isSynced == false && candidateDoc.isSynced {
                    bestDoc = candidateDoc
                } else if candidateDoc.isSynced && !hasTranslation &&
                            candidateDoc.lines.contains(where: { !($0.translation ?? "").isEmpty }) {
                    bestDoc = candidateDoc
                }
            }
        }

        if let bestDoc {
            writeJSON(bestDoc, to: cacheURL(for: track))
            return .found(bestDoc)
        }

        if lrcResult.isInstrumental {
            return .instrumental
        }
        return .notFound
    }

    func searchAllCandidates(query: String, enableNetease: Bool) async -> [LyricsCandidate] {
        await withTaskGroup(of: [LyricsCandidate].self) { group in
            group.addTask { (try? await self.lrclib.searchCandidates(query: query)) ?? [] }
            if enableNetease {
                group.addTask { (try? await self.qqMusic.searchCandidates(query: query)) ?? [] }
                group.addTask { (try? await self.kugou.searchCandidates(query: query)) ?? [] }
                group.addTask { (try? await self.netease.searchCandidates(query: query)) ?? [] }
            }

            var all: [LyricsCandidate] = []
            for await batch in group {
                all.append(contentsOf: batch)
            }
            return all.sorted { lhs, rhs in
                if lhs.hasSynced != rhs.hasSynced {
                    return lhs.hasSynced && !rhs.hasSynced
                }
                return lhs.hasTranslation && !rhs.hasTranslation
            }
        }
    }

    func saveOverride(_ document: LyricsDocument, for track: TrackInfo) {
        writeJSON(document, to: overrideURL(for: track))
    }

    func savePastedLyrics(_ rawText: String, for track: TrackInfo) -> LyricsDocument {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasLRCTags = trimmed.range(of: #"\[\d{1,3}:\d{1,2}"#, options: .regularExpression) != nil
        let doc: LyricsDocument
        if hasLRCTags {
            doc = LRCParser.parse(trimmed, trackId: track.id, source: "手动添加 LRC")
        } else {
            doc = LRCParser.parsePlainAutoTimed(trimmed, duration: track.duration, trackId: track.id, source: "手动粘贴")
        }
        saveOverride(doc, for: track)
        return doc
    }

    func importLocalLRC(from url: URL, for track: TrackInfo) throws -> LyricsDocument {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed { url.stopAccessingSecurityScopedResource() }
        }
        let content = try String(contentsOf: url, encoding: .utf8)
        let doc = LRCParser.parse(content, trackId: track.id, source: "Local LRC")
        saveOverride(doc, for: track)
        return doc
    }

    func clearCaches() {
        for dir in [cacheDir, overridesDir] {
            if let files = try? fileManager.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
                for file in files {
                    try? fileManager.removeItem(at: file)
                }
            }
        }
    }

    private func fetchExtraSourceCandidates(for track: TrackInfo) async -> [LyricsCandidate] {
        await withTaskGroup(of: [LyricsCandidate].self) { group in
            group.addTask { await self.qqMusic.searchCandidates(for: track) }
            group.addTask { await self.kugou.searchCandidates(for: track) }
            group.addTask { await self.netease.searchCandidates(for: track) }

            var results: [LyricsCandidate] = []
            for await batch in group {
                results.append(contentsOf: batch)
            }
            return results
        }
    }

    private func pickBestCandidate(from candidates: [LyricsCandidate], for track: TrackInfo) -> LyricsCandidate? {
        guard !candidates.isEmpty else { return nil }
        let scored = candidates.map { cand -> (candidate: LyricsCandidate, score: Double) in
            let s = TitleCleaner.scoreCandidate(
                queryTitle: track.name,
                queryArtist: track.artist,
                queryDuration: track.duration,
                candidateTitle: cand.title,
                candidateArtist: cand.artist,
                candidateDuration: cand.duration,
                hasSynced: cand.hasSynced,
                hasTranslation: cand.hasTranslation
            )
            return (cand, s)
        }.sorted { $0.score > $1.score }

        guard let top = scored.first, top.score >= 35 else {
            return nil
        }
        return top.candidate
    }

    private func loadFromLocalFolder(track: TrackInfo, folderPath: String) -> LyricsDocument? {
        guard !folderPath.isEmpty else { return nil }
        let folderURL = URL(fileURLWithPath: folderPath, isDirectory: true)
        let cleanedTitle = TitleCleaner.cleanTrackName(track.name)
        let simplifiedTitle = TitleCleaner.toSimplifiedChinese(cleanedTitle)
        let cleanedArtist = TitleCleaner.cleanArtistName(track.artist)
        let simplifiedArtist = TitleCleaner.toSimplifiedChinese(cleanedArtist)
        let candidates = [
            "\(track.artist) - \(track.name).lrc",
            "\(cleanedArtist) - \(cleanedTitle).lrc",
            "\(simplifiedArtist) - \(simplifiedTitle).lrc",
            "\(track.name).lrc",
            "\(cleanedTitle).lrc",
            "\(simplifiedTitle).lrc"
        ]
        for filename in candidates {
            let fileURL = folderURL.appendingPathComponent(filename)
            if fileManager.fileExists(atPath: fileURL.path),
               let content = try? String(contentsOf: fileURL, encoding: .utf8) {
                let doc = LRCParser.parse(content, trackId: track.id, source: "Local Folder")
                if !doc.lines.isEmpty {
                    return doc
                }
            }
        }
        return nil
    }

    private func cacheURL(for track: TrackInfo) -> URL {
        cacheDir.appendingPathComponent("\(track.cacheKey).json")
    }

    private func overrideURL(for track: TrackInfo) -> URL {
        overridesDir.appendingPathComponent("\(track.cacheKey).json")
    }

    private func readJSON(at url: URL) -> LyricsDocument? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(LyricsDocument.self, from: data)
    }

    private func writeJSON(_ doc: LyricsDocument, to url: URL) {
        guard let data = try? JSONEncoder().encode(doc) else { return }
        try? data.write(to: url, options: .atomic)
    }

    private func loadOffsets() {
        guard let data = try? Data(contentsOf: offsetsURL),
              let dict = try? JSONDecoder().decode([String: TimeInterval].self, from: data) else {
            return
        }
        trackOffsets = dict
    }

    private func saveOffsets() {
        guard let data = try? JSONEncoder().encode(trackOffsets) else { return }
        try? data.write(to: offsetsURL, options: .atomic)
    }
}
