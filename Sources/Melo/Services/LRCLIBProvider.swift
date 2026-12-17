import Foundation
import MeloCore

struct LyricsCandidate: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let artist: String
    let album: String
    let duration: TimeInterval?
    let source: String
    let syncedLyrics: String?
    let plainLyrics: String?
    let translationLRC: String?

    var hasSynced: Bool {
        guard let syncedLyrics else { return false }
        return !syncedLyrics.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var hasTranslation: Bool {
        guard let translationLRC else { return false }
        return !translationLRC.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func toDocument(trackId: String) -> LyricsDocument? {
        if let syncedLyrics, !syncedLyrics.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let doc = LRCParser.parse(
                syncedLyrics,
                secondaryTranslationLRC: translationLRC,
                trackId: trackId,
                source: source
            )
            if !doc.lines.isEmpty {
                return doc
            }
        }
        if let plainLyrics, !plainLyrics.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let doc = LRCParser.parsePlain(plainLyrics, trackId: trackId, source: source)
            if !doc.lines.isEmpty {
                return doc
            }
        }
        return nil
    }
}

final class LRCLIBProvider {
    private struct LRCLIBItem: Decodable {
        let id: Int?
        let trackName: String?
        let artistName: String?
        let albumName: String?
        let duration: Double?
        let instrumental: Bool?
        let plainLyrics: String?
        let syncedLyrics: String?
    }

    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func fetchBestLyrics(for track: TrackInfo) async -> (document: LyricsDocument?, isInstrumental: Bool, candidates: [LyricsCandidate]) {
        if let exact = try? await getExact(track: track) {
            if exact.instrumental == true && (exact.syncedLyrics ?? "").isEmpty {
                return (nil, true, [])
            }
            let cand = candidate(from: exact)
            if let doc = cand.toDocument(trackId: track.id), doc.isSynced {
                return (doc, false, [cand])
            }
        }

        let cleanedTitle = TitleCleaner.cleanTrackName(track.name)
        let simplifiedTitle = TitleCleaner.toSimplifiedChinese(cleanedTitle)
        let artistVariants = TitleCleaner.artistVariants(track.artist)

        var allItems: [LRCLIBItem] = []

        // 1. Try cleaned title + primary artist variants
        for artist in artistVariants.prefix(2) {
            if let searched = try? await search(trackName: simplifiedTitle, artistName: artist, q: nil),
               !searched.isEmpty {
                allItems.append(contentsOf: searched)
                break
            }
        }
        // 2. Try raw cleaned title + cleaned artist if simplified yielded nothing
        if allItems.isEmpty && cleanedTitle != simplifiedTitle {
            if let searched = try? await search(trackName: cleanedTitle, artistName: TitleCleaner.cleanArtistName(track.artist), q: nil) {
                allItems.append(contentsOf: searched)
            }
        }
        // 3. Fallback to q = simplifiedTitle + artist, then title-only
        if allItems.isEmpty {
            for q in TitleCleaner.searchQueries(for: track) {
                if let searchedQ = try? await search(trackName: nil, artistName: nil, q: q), !searchedQ.isEmpty {
                    allItems.append(contentsOf: searchedQ)
                    break
                }
            }
        }

        guard !allItems.isEmpty else { return (nil, false, []) }

        let candidates = allItems.map { candidate(from: $0) }
        let ranked = candidates.sorted { lhs, rhs in
            let s1 = TitleCleaner.scoreCandidate(
                queryTitle: track.name,
                queryArtist: track.artist,
                queryDuration: track.duration,
                candidateTitle: lhs.title,
                candidateArtist: lhs.artist,
                candidateDuration: lhs.duration,
                hasSynced: lhs.hasSynced
            )
            let s2 = TitleCleaner.scoreCandidate(
                queryTitle: track.name,
                queryArtist: track.artist,
                queryDuration: track.duration,
                candidateTitle: rhs.title,
                candidateArtist: rhs.artist,
                candidateDuration: rhs.duration,
                hasSynced: rhs.hasSynced
            )
            return s1 > s2
        }

        if let best = ranked.first {
            let bestScore = TitleCleaner.scoreCandidate(
                queryTitle: track.name,
                queryArtist: track.artist,
                queryDuration: track.duration,
                candidateTitle: best.title,
                candidateArtist: best.artist,
                candidateDuration: best.duration,
                hasSynced: best.hasSynced
            )
            if bestScore >= 35, let doc = best.toDocument(trackId: track.id) {
                return (doc, false, ranked)
            }
        }

        return (nil, false, ranked)
    }

    func searchCandidates(query: String) async throws -> [LyricsCandidate] {
        let items = try await search(trackName: nil, artistName: nil, q: query)
        return items.map { candidate(from: $0) }
    }

    private func getExact(track: TrackInfo) async throws -> LRCLIBItem? {
        var components = URLComponents(string: "https://lrclib.net/api/get")!
        var queryItems = [
            URLQueryItem(name: "track_name", value: track.name),
            URLQueryItem(name: "artist_name", value: track.artist)
        ]
        if !track.album.isEmpty {
            queryItems.append(URLQueryItem(name: "album_name", value: track.album))
        }
        if track.duration > 1 {
            queryItems.append(URLQueryItem(name: "duration", value: String(Int(track.duration.rounded()))))
        }
        components.queryItems = queryItems

        guard let url = components.url else { return nil }
        let (data, response) = try await performRequest(url: url)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            return nil
        }
        return try JSONDecoder().decode(LRCLIBItem.self, from: data)
    }

    private func search(trackName: String?, artistName: String?, q: String?) async throws -> [LRCLIBItem] {
        var components = URLComponents(string: "https://lrclib.net/api/search")!
        var items: [URLQueryItem] = []
        if let q, !q.isEmpty {
            items.append(URLQueryItem(name: "q", value: q))
        }
        if let trackName, !trackName.isEmpty {
            items.append(URLQueryItem(name: "track_name", value: trackName))
        }
        if let artistName, !artistName.isEmpty {
            items.append(URLQueryItem(name: "artist_name", value: artistName))
        }
        components.queryItems = items

        guard let url = components.url else { return [] }
        let (data, response) = try await performRequest(url: url)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            return []
        }
        return try JSONDecoder().decode([LRCLIBItem].self, from: data)
    }

    private func performRequest(url: URL) async throws -> (Data, URLResponse) {
        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        request.setValue("Melo/1.0 (macOS Lyrics App)", forHTTPHeaderField: "User-Agent")
        return try await session.data(for: request)
    }

    private func candidate(from item: LRCLIBItem) -> LyricsCandidate {
        LyricsCandidate(
            id: "lrclib-\(item.id ?? UUID().hashValue)",
            title: item.trackName ?? "Unknown",
            artist: item.artistName ?? "Unknown",
            album: item.albumName ?? "",
            duration: item.duration,
            source: "LRCLIB",
            syncedLyrics: item.syncedLyrics,
            plainLyrics: item.plainLyrics,
            translationLRC: nil
        )
    }
}
