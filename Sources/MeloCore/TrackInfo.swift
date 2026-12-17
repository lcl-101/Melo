import Foundation

public enum PlaybackState: String, Equatable, Codable, Sendable {
    case playing
    case paused
    case stopped
}

public struct TrackInfo: Equatable, Hashable, Codable, Sendable {
    public var id: String
    public var name: String
    public var artist: String
    public var album: String
    public var duration: TimeInterval
    public var artworkURL: String?

    public init(
        id: String,
        name: String,
        artist: String,
        album: String = "",
        duration: TimeInterval = 0,
        artworkURL: String? = nil
    ) {
        self.id = id
        self.name = name
        self.artist = artist
        self.album = album
        self.duration = duration
        self.artworkURL = artworkURL
    }

    /// Stable, filesystem-safe cache key for lyrics and translations.
    public var cacheKey: String {
        let raw = id.isEmpty ? "\(artist)-\(name)" : id
        let sanitized = raw.map { ch -> Character in
            if ch.isLetter || ch.isNumber || ch == "-" || ch == "_" {
                return ch
            }
            return "_"
        }
        return String(sanitized)
    }
}
