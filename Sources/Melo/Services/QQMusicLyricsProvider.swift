import Foundation
import MeloCore

final class QQMusicLyricsProvider {
    private struct SearchResponse: Decodable {
        struct DataBlock: Decodable {
            struct SongList: Decodable {
                struct Song: Decodable {
                    struct Singer: Decodable {
                        let name: String?
                    }
                    let songmid: String?
                    let songname: String?
                    let albumname: String?
                    let interval: Double?
                    let singer: [Singer]?
                }
                let list: [Song]?
            }
            let song: SongList?
        }
        let data: DataBlock?
    }

    private struct LyricResponse: Decodable {
        let lyric: String?
        let trans: String?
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
        var components = URLComponents(string: "https://c.y.qq.com/soso/fcgi-bin/client_search_cp")!
        components.queryItems = [
            URLQueryItem(name: "w", value: query),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "p", value: "1"),
            URLQueryItem(name: "n", value: "6")
        ]
        guard let url = components.url else { return [] }

        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        request.setValue("https://y.qq.com/", forHTTPHeaderField: "Referer")
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            return []
        }

        let jsonData = Self.unwrapJSONPIfNeeded(data)
        let decoded = try JSONDecoder().decode(SearchResponse.self, from: jsonData)
        let songs = decoded.data?.song?.list ?? []

        var candidates: [LyricsCandidate] = []
        for song in songs.prefix(4) {
            guard let mid = song.songmid, !mid.isEmpty else { continue }
            if let lyricResp = try? await fetchLyric(songmid: mid) {
                let rawLRC = Self.decodeIfBase64(lyricResp.lyric)
                let rawTrans = Self.decodeIfBase64(lyricResp.trans)
                guard let rawLRC, !rawLRC.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    continue
                }
                let hasSynced = rawLRC.contains("[")
                let artistName = song.singer?.compactMap(\.name).joined(separator: ", ") ?? ""
                candidates.append(
                    LyricsCandidate(
                        id: "qq-\(mid)",
                        title: song.songname ?? "Unknown",
                        artist: artistName,
                        album: song.albumname ?? "",
                        duration: song.interval,
                        source: "QQ音乐",
                        syncedLyrics: hasSynced ? rawLRC : nil,
                        plainLyrics: hasSynced ? nil : rawLRC,
                        translationLRC: rawTrans
                    )
                )
            }
        }
        return candidates
    }

    private func fetchLyric(songmid: String) async throws -> LyricResponse? {
        var components = URLComponents(string: "https://c.y.qq.com/lyric/fcgi-bin/fcg_query_lyric_new.fcg")!
        components.queryItems = [
            URLQueryItem(name: "songmid", value: songmid),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "nobase64", value: "1")
        ]
        guard let url = components.url else { return nil }

        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        request.setValue("https://y.qq.com/", forHTTPHeaderField: "Referer")
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            return nil
        }
        let jsonData = Self.unwrapJSONPIfNeeded(data)
        return try JSONDecoder().decode(LyricResponse.self, from: jsonData)
    }

    private static func unwrapJSONPIfNeeded(_ data: Data) -> Data {
        guard let text = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) else {
            return data
        }
        if !text.hasPrefix("{"), let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}") {
            let sliced = String(text[start...end])
            return sliced.data(using: .utf8) ?? data
        }
        return data
    }

    private static func decodeIfBase64(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.contains("[") {
            return trimmed
        }
        if let decoded = Data(base64Encoded: trimmed, options: .ignoreUnknownCharacters),
           let str = String(data: decoded, encoding: .utf8),
           !str.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return str
        }
        return trimmed
    }
}
