import Foundation

public struct LyricLine: Identifiable, Equatable, Codable, Sendable {
    public var id: UUID
    public var time: TimeInterval
    public var text: String
    public var translation: String?

    public init(
        id: UUID = UUID(),
        time: TimeInterval,
        text: String,
        translation: String? = nil
    ) {
        self.id = id
        self.time = time
        self.text = text
        self.translation = translation
    }
}

public struct LyricsDocument: Equatable, Codable, Sendable {
    public var trackId: String
    public var source: String
    public var lines: [LyricLine]
    public var isSynced: Bool
    /// Embedded `[offset:ms]` converted to seconds. Positive shifts lyrics earlier.
    public var offset: TimeInterval

    public init(
        trackId: String = "",
        source: String = "",
        lines: [LyricLine] = [],
        isSynced: Bool = true,
        offset: TimeInterval = 0
    ) {
        self.trackId = trackId
        self.source = source
        self.lines = lines
        self.isSynced = isSynced
        self.offset = offset
    }

    /// Returns the index of the active line at `position`.
    /// Sign convention: positive `userOffset` shifts lyrics earlier (`effectivePosition = position + userOffset + offset`).
    public func activeLineIndex(at position: TimeInterval, userOffset: TimeInterval = 0) -> Int? {
        guard !lines.isEmpty else { return nil }
        guard isSynced else { return 0 }

        let effectivePosition = position + userOffset + offset
        if effectivePosition < lines[0].time {
            return nil
        }

        var low = 0
        var high = lines.count - 1
        var result = 0
        while low <= high {
            let mid = (low + high) / 2
            if lines[mid].time <= effectivePosition {
                result = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return result
    }

    /// Converts Traditional Chinese lyrics and translations to Simplified Chinese while preserving Japanese Kanji.
    public func convertingToSimplifiedChinese() -> LyricsDocument {
        let containsJapaneseKana: (String) -> Bool = { text in
            text.unicodeScalars.contains { scalar in
                (0x3040...0x30FF).contains(scalar.value) ||
                (0xFF66...0xFF9F).contains(scalar.value)
            }
        }

        let isJapaneseLyrics = lines.contains { containsJapaneseKana($0.text) }
        var converted = self
        converted.lines = lines.map { line in
            var updated = line
            if !isJapaneseLyrics {
                updated.text = TitleCleaner.toSimplifiedChinese(line.text)
            }
            if let trans = line.translation, !trans.isEmpty, !containsJapaneseKana(trans) {
                updated.translation = TitleCleaner.toSimplifiedChinese(trans)
            }
            return updated
        }
        return converted
    }
}

public enum LRCParser {
    private static let timeTagRegex = try! NSRegularExpression(
        pattern: #"\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]"#
    )
    private static let offsetTagRegex = try! NSRegularExpression(
        pattern: #"^\s*\[offset:\s*([+-]?\d+)\s*\]\s*$"#,
        options: [.caseInsensitive]
    )
    private static let metadataTagRegex = try! NSRegularExpression(
        pattern: #"^\s*\[[a-zA-Z]+:[^\]]*\]\s*$"#
    )
    private static let inlineWordTagRegex = try! NSRegularExpression(
        pattern: #"<(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?>"#
    )

    public static func parse(
        _ lrc: String,
        secondaryTranslationLRC: String? = nil,
        trackId: String = "",
        source: String = ""
    ) -> LyricsDocument {
        let parsedPrimary = parseSingleLRC(lrc)
        var lines = parsedPrimary.lines

        if let secondaryTranslationLRC, !secondaryTranslationLRC.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let parsedTrans = parseSingleLRC(secondaryTranslationLRC)
            lines = mergeTranslationLines(primary: lines, translations: parsedTrans.lines)
        } else {
            lines = collapseBilingualDuplicateTimestamps(lines)
        }

        return LyricsDocument(
            trackId: trackId,
            source: source,
            lines: lines,
            isSynced: !lines.isEmpty,
            offset: parsedPrimary.offset
        )
    }

    public static func parsePlain(
        _ plainText: String,
        trackId: String = "",
        source: String = ""
    ) -> LyricsDocument {
        let rawLines = plainText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let lines = rawLines.enumerated().map { idx, text in
            LyricLine(time: TimeInterval(idx) * 3.0, text: text)
        }
        return LyricsDocument(
            trackId: trackId,
            source: source,
            lines: lines,
            isSynced: false,
            offset: 0
        )
    }

    /// Distributes pasted plain-text lyrics evenly across `duration` so they scroll automatically.
    public static func parsePlainAutoTimed(
        _ plainText: String,
        duration: TimeInterval,
        trackId: String = "",
        source: String = "Manual Paste"
    ) -> LyricsDocument {
        let rawLines = plainText
            .components(separatedBy: .newlines)
            .map { decodeHTMLEntities($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard !rawLines.isEmpty else {
            return LyricsDocument(trackId: trackId, source: source, lines: [], isSynced: false, offset: 0)
        }

        guard duration > 10 else {
            return parsePlain(plainText, trackId: trackId, source: source)
        }

        let usableDuration = max(8.0, duration * 0.90)
        let leadIn = min(3.0, duration * 0.04)
        let step = usableDuration / Double(rawLines.count)

        let lines = rawLines.enumerated().map { idx, text in
            LyricLine(time: leadIn + Double(idx) * step, text: text)
        }
        return LyricsDocument(
            trackId: trackId,
            source: source,
            lines: lines,
            isSynced: true,
            offset: 0
        )
    }

    public static func decodeHTMLEntities(_ text: String) -> String {
        var result = text
        let replacements: [(String, String)] = [
            ("&apos;", "'"),
            ("&#39;", "'"),
            ("&quot;", "\""),
            ("&amp;", "&"),
            ("&lt;", "<"),
            ("&gt;", ">"),
            ("&#58;", ":"),
            ("&#10;", "\n"),
            ("&nbsp;", " ")
        ]
        for (entity, value) in replacements {
            if result.contains(entity) {
                result = result.replacingOccurrences(of: entity, with: value)
            }
        }
        return result
    }

    private struct RawParsedLRC {
        var lines: [LyricLine]
        var offset: TimeInterval
    }

    private static func parseSingleLRC(_ content: String) -> RawParsedLRC {
        var entries: [LyricLine] = []
        var offsetSeconds: TimeInterval = 0

        let rawLines = content.components(separatedBy: .newlines)
        for rawLine in rawLines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }

            let nsRange = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)

            if let offsetMatch = offsetTagRegex.firstMatch(in: trimmed, range: nsRange),
               let valRange = Range(offsetMatch.range(at: 1), in: trimmed),
               let ms = Double(trimmed[valRange]) {
                offsetSeconds = ms / 1000.0
                continue
            }

            let timeMatches = timeTagRegex.matches(in: trimmed, range: nsRange)
            if timeMatches.isEmpty {
                // Skip non-timed metadata lines such as [ar:...] or [ti:...]
                if metadataTagRegex.firstMatch(in: trimmed, range: nsRange) != nil {
                    continue
                }
                continue
            }

            // Strip all leading/inline [mm:ss.xx] tags and enhanced LRC <mm:ss.xx> tags
            var lyricText = timeTagRegex.stringByReplacingMatches(
                in: trimmed,
                range: nsRange,
                withTemplate: ""
            )
            let lyricRange = NSRange(lyricText.startIndex..<lyricText.endIndex, in: lyricText)
            lyricText = inlineWordTagRegex.stringByReplacingMatches(
                in: lyricText,
                range: lyricRange,
                withTemplate: ""
            )
            lyricText = decodeHTMLEntities(lyricText).trimmingCharacters(in: .whitespacesAndNewlines)

            if lyricText.isEmpty {
                continue
            }

            for match in timeMatches {
                guard let timestamp = extractTimestamp(from: match, in: trimmed) else { continue }
                entries.append(LyricLine(time: timestamp, text: lyricText))
            }
        }

        entries.sort { lhs, rhs in
            if abs(lhs.time - rhs.time) < 0.0001 {
                return false
            }
            return lhs.time < rhs.time
        }

        return RawParsedLRC(lines: entries, offset: offsetSeconds)
    }

    private static func extractTimestamp(from match: NSTextCheckingResult, in text: String) -> TimeInterval? {
        guard let minRange = Range(match.range(at: 1), in: text),
              let secRange = Range(match.range(at: 2), in: text),
              let minutes = Double(text[minRange]),
              let seconds = Double(text[secRange]) else {
            return nil
        }

        var fraction: Double = 0
        if match.range(at: 3).location != NSNotFound,
           let fracRange = Range(match.range(at: 3), in: text) {
            let fracStr = String(text[fracRange])
            if let rawVal = Double(fracStr) {
                switch fracStr.count {
                case 1: fraction = rawVal / 10.0
                case 2: fraction = rawVal / 100.0
                default: fraction = rawVal / 1000.0
                }
            }
        }

        return minutes * 60.0 + seconds + fraction
    }

    private static func collapseBilingualDuplicateTimestamps(_ sortedLines: [LyricLine]) -> [LyricLine] {
        guard !sortedLines.isEmpty else { return [] }
        var merged: [LyricLine] = []

        var i = 0
        while i < sortedLines.count {
            var current = sortedLines[i]
            if i + 1 < sortedLines.count {
                let next = sortedLines[i + 1]
                if abs(next.time - current.time) <= 0.15,
                   current.translation == nil,
                   next.text.caseInsensitiveCompare(current.text) != .orderedSame {
                    current.translation = next.text
                    merged.append(current)
                    i += 2
                    continue
                }
            }
            merged.append(current)
            i += 1
        }
        return merged
    }

    private static func mergeTranslationLines(primary: [LyricLine], translations: [LyricLine]) -> [LyricLine] {
        guard !primary.isEmpty, !translations.isEmpty else { return primary }
        var result = primary
        var usedTranslationIndices = Set<Int>()
        let tolerance: TimeInterval = 0.25

        for i in result.indices {
            let targetTime = result[i].time
            var bestIdx: Int?
            var bestDiff = TimeInterval.greatestFiniteMagnitude

            for j in translations.indices where !usedTranslationIndices.contains(j) {
                let diff = abs(translations[j].time - targetTime)
                if diff <= tolerance && diff < bestDiff {
                    bestDiff = diff
                    bestIdx = j
                } else if translations[j].time > targetTime + tolerance {
                    break
                }
            }

            if let bestIdx {
                let transText = translations[bestIdx].text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !transText.isEmpty && transText != "//" && transText.caseInsensitiveCompare(result[i].text) != .orderedSame {
                    result[i].translation = transText
                    usedTranslationIndices.insert(bestIdx)
                }
            }
        }
        return result
    }
}
