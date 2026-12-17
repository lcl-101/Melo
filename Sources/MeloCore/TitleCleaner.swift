import Foundation

public enum TitleCleaner {
    private static let trailingDashPatterns: [NSRegularExpression] = [
        try! NSRegularExpression(
            pattern: #"\s+-\s+(?:\d{4}\s+)?(?:Remaster(?:ed)?|Live|Acoustic|Mono|Stereo|Radio\s+Edit|Single\s+Version|Album\s+Version|Deluxe(?:\s+Edition)?|Bonus\s+Track|Instrumental|Explicit|Clean|Remix).*$"#,
            options: [.caseInsensitive]
        ),
        try! NSRegularExpression(
            pattern: #"\s+-\s+feat\..*$"#,
            options: [.caseInsensitive]
        )
    ]

    private static let bracketNoisePatterns: [NSRegularExpression] = [
        try! NSRegularExpression(
            pattern: #"\s*[\(\[]\s*(?:feat\.?|ft\.?|with|remaster(?:ed)?(?:\s+\d{4})?|live(?:\s+at[^\)\]]*)?|deluxe(?:\s+edition)?|radio\s+edit|single\s+version|album\s+version|explicit|clean|bonus\s+track|acoustic|mono|stereo)\b[^\)\]]*[\)\]]"#,
            options: [.caseInsensitive]
        )
    ]

    public static func toSimplifiedChinese(_ text: String) -> String {
        text.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? text
    }

    public static func cleanTrackName(_ raw: String) -> String {
        var result = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for regex in bracketNoisePatterns {
            let range = NSRange(result.startIndex..<result.endIndex, in: result)
            result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: "")
        }
        for regex in trailingDashPatterns {
            let range = NSRange(result.startIndex..<result.endIndex, in: result)
            result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: "")
        }
        let collapsed = result
            .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return collapsed.isEmpty ? raw.trimmingCharacters(in: .whitespacesAndNewlines) : collapsed
    }

    public static func cleanArtistName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let separators = [", ", " & ", " / ", " feat. ", " ft. "]
        for sep in separators {
            if let range = trimmed.range(of: sep, options: .caseInsensitive) {
                let primary = String(trimmed[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !primary.isEmpty {
                    return primary
                }
            }
        }
        return trimmed
    }

    /// Generates deduplicated artist variants, e.g. `"JOLIN 蔡依林"` -> `["JOLIN 蔡依林", "蔡依林", "JOLIN"]`.
    public static func artistVariants(_ raw: String) -> [String] {
        var variants: [String] = []
        func appendUnique(_ value: String) {
            let v = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !v.isEmpty, !variants.contains(where: { $0.caseInsensitiveCompare(v) == .orderedSame }) else {
                return
            }
            variants.append(v)
        }

        let primary = cleanArtistName(raw)
        let simplifiedPrimary = toSimplifiedChinese(primary)
        let simplifiedRaw = toSimplifiedChinese(raw)

        // Extract CJK-only and Latin-only runs from bilingual artist names like "JOLIN 蔡依林"
        let cjkOnly = extractMatchingText(from: simplifiedPrimary, pattern: #"[\p{Han}\p{Hiragana}\p{Katakana}\p{Hangul}]+"#)
        let latinOnly = extractMatchingText(from: primary, pattern: #"[A-Za-z][A-Za-z0-9\s.'-]*"#)

        appendUnique(simplifiedPrimary)
        appendUnique(cjkOnly)
        appendUnique(latinOnly)
        appendUnique(primary)
        appendUnique(simplifiedRaw)
        appendUnique(raw)

        return variants
    }

    /// Generates ordered deduplicated search queries for a track.
    public static func searchQueries(for track: TrackInfo) -> [String] {
        let cleanedTitle = cleanTrackName(track.name)
        let simplifiedTitle = toSimplifiedChinese(cleanedTitle)
        let variants = artistVariants(track.artist)
        let preferredArtist = variants.first(where: { containsCJK($0) }) ?? variants.first ?? ""
        let cleanedArtist = cleanArtistName(track.artist)

        var queries: [String] = []
        func add(_ q: String) {
            let trimmed = q.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !queries.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) else {
                return
            }
            queries.append(trimmed)
        }

        if !preferredArtist.isEmpty {
            add("\(simplifiedTitle) \(preferredArtist)")
        }
        if !cleanedArtist.isEmpty {
            add("\(cleanedTitle) \(cleanedArtist)")
        }
        add(simplifiedTitle)
        return queries
    }

    public static func normalizedComparisonString(_ text: String) -> String {
        let simplified = toSimplifiedChinese(text)
        let folded = simplified
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
            .lowercased()
        let allowed = folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == " " }
        return String(String.UnicodeScalarView(allowed))
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func scoreCandidate(
        queryTitle: String,
        queryArtist: String,
        queryDuration: TimeInterval,
        candidateTitle: String,
        candidateArtist: String,
        candidateDuration: TimeInterval?,
        hasSynced: Bool,
        hasTranslation: Bool = false
    ) -> Double {
        var score: Double = 0

        if hasSynced {
            score += 40
        }
        if hasTranslation {
            score += 6
        }

        let normQueryTitle = normalizedComparisonString(cleanTrackName(queryTitle))
        let normCandTitle = normalizedComparisonString(cleanTrackName(candidateTitle))

        if !normQueryTitle.isEmpty && !normCandTitle.isEmpty {
            if normQueryTitle == normCandTitle {
                score += 35
            } else if normCandTitle.contains(normQueryTitle) || normQueryTitle.contains(normCandTitle) {
                score += 20
            } else {
                score -= 10
            }
        }

        let normCandArtist = normalizedComparisonString(candidateArtist)
        let queryArtistNormVariants = artistVariants(queryArtist)
            .map { normalizedComparisonString($0) }
            .filter { !$0.isEmpty }

        if !queryArtistNormVariants.isEmpty && !normCandArtist.isEmpty {
            if queryArtistNormVariants.contains(where: { $0 == normCandArtist }) {
                score += 25
            } else if queryArtistNormVariants.contains(where: {
                normCandArtist.contains($0) || $0.contains(normCandArtist)
            }) {
                score += 22
            } else {
                score -= 10
            }
        }

        if queryDuration > 1, let candidateDuration, candidateDuration > 1 {
            let diff = abs(queryDuration - candidateDuration)
            if diff <= 2.0 {
                score += 20
            } else if diff <= 5.0 {
                score += 12
            } else if diff <= 10.0 {
                score += 4
            } else if diff > 25.0 {
                score -= 20
            }
        }

        return score
    }

    public static func containsCJK(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            (0x4E00...0x9FFF).contains(scalar.value) ||
            (0x3040...0x30FF).contains(scalar.value) ||
            (0xAC00...0xD7AF).contains(scalar.value)
        }
    }

    private static func extractMatchingText(from text: String, pattern: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return "" }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        let matches = regex.matches(in: text, range: range)
        let parts = matches.compactMap { match -> String? in
            guard let r = Range(match.range, in: text) else { return nil }
            return String(text[r]).trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty }
        return parts.joined(separator: " ")
    }
}
