import Foundation
import MeloCore

final class KugouLyricsProvider {
    private struct SearchResponse: Decodable {
        struct DataBlock: Decodable {
            struct Song: Decodable {
                let hash: String?
                let songname: String?
                let singername: String?
                let album_name: String?
                let duration: Double?
            }
            let info: [Song]?
        }
        let data: DataBlock?
    }

    private struct LyricSearchResponse: Decodable {
        struct Candidate: Decodable {
            let id: String?
            let accesskey: String?
            let song: String?
            let singer: String?
            let duration: Double?
        }
        let candidates: [Candidate]?
    }

    private struct LyricDownloadResponse: Decodable {
        let content: String?
    }

    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func searchCandidates(for track: TrackInfo) async -> [LyricsCandidate] {
        var collected: [LyricsCandidate] = []
        for query in TitleCleaner.searchQueries(for: track).prefix(2) {
            if let items = try? await searchCandidates(query: query), !items.isEmpty {
                collected.append(contentsOf: items)
                if collected.contains(where: { $0.hasSynced }) {
                    break
                }
            }
        }
        return collected
    }

    func searchCandidates(query: String) async throws -> [LyricsCandidate] {
        var components = URLComponents(string: "https://mobilecdn.kugou.com/api/v3/search/song")!
        components.queryItems = [
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "keyword", value: query),
            URLQueryItem(name: "page", value: "1"),
            URLQueryItem(name: "pagesize", value: "6")
        ]
        guard let url = components.url else { return [] }

        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            return []
        }

        let decoded = try JSONDecoder().decode(SearchResponse.self, from: data)
        let songs = decoded.data?.info ?? []
        var candidates: [LyricsCandidate] = []

        for song in songs.prefix(4) {
            guard let hash = song.hash, !hash.isEmpty else { continue }
            let songTitle = song.songname ?? ""
            let artistName = song.singername ?? ""
            let durationMs = Int((song.duration ?? 0) * 1000)
            let searchKeyword = "\(artistName) - \(songTitle)".trimmingCharacters(in: .whitespaces)

            if let lyricMeta = try? await searchLyricCandidate(keyword: searchKeyword, durationMs: durationMs, hash: hash),
               let id = lyricMeta.id,
               let accesskey = lyricMeta.accesskey,
               let lrcText = try? await downloadLyric(id: id, accesskey: accesskey),
               !lrcText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let hasSynced = lrcText.contains("[")
                candidates.append(
                    LyricsCandidate(
                        id: "kugou-\(id)",
                        title: songTitle.isEmpty ? (lyricMeta.song ?? "Unknown") : songTitle,
                        artist: artistName.isEmpty ? (lyricMeta.singer ?? "") : artistName,
                        album: song.album_name ?? "",
                        duration: song.duration ?? lyricMeta.duration.map { $0 / 1000.0 },
                        source: "酷狗",
                        syncedLyrics: hasSynced ? lrcText : nil,
                        plainLyrics: hasSynced ? nil : lrcText,
                        translationLRC: nil
                    )
                )
            }
        }
        return candidates
    }

    private func searchLyricCandidate(keyword: String, durationMs: Int, hash: String) async throws -> LyricSearchResponse.Candidate? {
        var components = URLComponents(string: "https://krcs.kugou.com/search")!
        var items = [
            URLQueryItem(name: "ver", value: "1"),
            URLQueryItem(name: "man", value: "yes"),
            URLQueryItem(name: "client", value: "mobi"),
            URLQueryItem(name: "keyword", value: keyword),
            URLQueryItem(name: "hash", value: hash)
        ]
        if durationMs > 0 {
            items.append(URLQueryItem(name: "duration", value: String(durationMs)))
        }
        components.queryItems = items
        guard let url = components.url else { return nil }

        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            return nil
        }
        let decoded = try JSONDecoder().decode(LyricSearchResponse.self, from: data)
        return decoded.candidates?.first
    }

    private func downloadLyric(id: String, accesskey: String) async throws -> String? {
        var components = URLComponents(string: "https://lyrics.kugou.com/download")!
        components.queryItems = [
            URLQueryItem(name: "ver", value: "1"),
            URLQueryItem(name: "client", value: "pc"),
            URLQueryItem(name: "id", value: id),
            URLQueryItem(name: "accesskey", value: accesskey),
            URLQueryItem(name: "fmt", value: "lrc"),
            URLQueryItem(name: "charset", value: "utf8")
        ]
        guard let url = components.url else { return nil }

        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            return nil
        }
        let decoded = try JSONDecoder().decode(LyricDownloadResponse.self, from: data)
        guard let base64Content = decoded.content,
              let rawData = Data(base64Encoded: base64Content, options: .ignoreUnknownCharacters) else {
            return nil
        }
        return String(data: rawData, encoding: .utf8)
    }
}
