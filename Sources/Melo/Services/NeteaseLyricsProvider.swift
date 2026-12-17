import Foundation
import MeloCore

final class NeteaseLyricsProvider {
    private struct SearchResponse: Decodable {
        struct Result: Decodable {
            struct Song: Decodable {
                struct Artist: Decodable {
                    let name: String?
                }
                struct Album: Decodable {
                    let name: String?
                }
                let id: Int
                let name: String
                let duration: Int?
                let artists: [Artist]?
                let album: Album?
                // cloudsearch/pc uses `ar` / `al` / `dt`
                let ar: [Artist]?
                let al: Album?
                let dt: Int?
            }
            let songs: [Song]?
        }
        let result: Result?
    }

    private struct LyricResponse: Decodable {
        struct LyricContent: Decodable {
            let lyric: String?
        }
        let lrc: LyricContent?
        let tlyric: LyricContent?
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
        var songs = (try? await webSearch(query: query)) ?? []
        if songs.isEmpty {
            songs = (try? await cloudSearch(query: query)) ?? []
        }
        var candidates: [LyricsCandidate] = []

        for song in songs.prefix(4) {
            if let lyricResp = try? await fetchLyric(songID: song.id) {
                let rawLRC = lyricResp.lrc?.lyric
                let rawTrans = lyricResp.tlyric?.lyric
                guard let rawLRC, !rawLRC.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    continue
                }
                let hasSynced = rawLRC.contains("[")
                let artistList = song.artists ?? song.ar ?? []
                let artistName = artistList.compactMap(\.name).joined(separator: ", ")
                let rawDur = song.duration ?? song.dt
                let dur = rawDur.map { Double($0) / 1000.0 }
                candidates.append(
                    LyricsCandidate(
                        id: "netease-\(song.id)",
                        title: song.name,
                        artist: artistName,
                        album: song.album?.name ?? song.al?.name ?? "",
                        duration: dur,
                        source: "网易云",
                        syncedLyrics: hasSynced ? rawLRC : nil,
                        plainLyrics: hasSynced ? nil : rawLRC,
                        translationLRC: rawTrans
                    )
                )
            }
        }
        return candidates
    }

    private func webSearch(query: String) async throws -> [SearchResponse.Result.Song] {
        var components = URLComponents(string: "https://music.163.com/api/search/get/web")!
        components.queryItems = [
            URLQueryItem(name: "type", value: "1"),
            URLQueryItem(name: "limit", value: "6"),
            URLQueryItem(name: "s", value: query)
        ]
        guard let url = components.url else { return [] }

        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        request.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            return []
        }
        let decoded = try JSONDecoder().decode(SearchResponse.self, from: data)
        return decoded.result?.songs ?? []
    }

    private func cloudSearch(query: String) async throws -> [SearchResponse.Result.Song] {
        guard let url = URL(string: "https://music.163.com/api/cloudsearch/pc") else { return [] }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 8
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", forHTTPHeaderField: "User-Agent")

        let encodedQ = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        request.httpBody = "s=\(encodedQ)&type=1&limit=6".data(using: .utf8)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            return []
        }
        let decoded = try JSONDecoder().decode(SearchResponse.self, from: data)
        return decoded.result?.songs ?? []
    }

    private func fetchLyric(songID: Int) async throws -> LyricResponse? {
        var components = URLComponents(string: "https://music.163.com/api/song/lyric")!
        components.queryItems = [
            URLQueryItem(name: "id", value: String(songID)),
            URLQueryItem(name: "lv", value: "1"),
            URLQueryItem(name: "tv", value: "1")
        ]
        guard let url = components.url else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        request.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            return nil
        }
        return try JSONDecoder().decode(LyricResponse.self, from: data)
    }
}
