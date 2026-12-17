import Testing
@testable import MeloCore

@Suite("TitleCleaner Tests")
struct TitleCleanerTests {
    @Test("Cleans common Spotify remaster, feat, and deluxe suffixes")
    func cleansTrackSuffixes() {
        #expect(TitleCleaner.cleanTrackName("Bohemian Rhapsody - Remastered 2011") == "Bohemian Rhapsody")
        #expect(TitleCleaner.cleanTrackName("Blinding Lights (Deluxe Edition)") == "Blinding Lights")
        #expect(TitleCleaner.cleanTrackName("Starboy (feat. Daft Punk)") == "Starboy")
        #expect(TitleCleaner.cleanTrackName("Hotel California - 2013 Remaster") == "Hotel California")
        #expect(TitleCleaner.cleanTrackName("夜曲 (Live at Taipei)") == "夜曲")
    }

    @Test("Extracts primary artist name")
    func cleansArtistName() {
        #expect(TitleCleaner.cleanArtistName("The Weeknd, Daft Punk") == "The Weeknd")
        #expect(TitleCleaner.cleanArtistName("Jay Chou & A-Mei") == "Jay Chou")
        #expect(TitleCleaner.cleanArtistName("Coldplay") == "Coldplay")
    }

    @Test("Scores synced and duration-matched candidates higher")
    func scoresCandidatesAccurately() {
        let goodScore = TitleCleaner.scoreCandidate(
            queryTitle: "Yellow - 2020 Remaster",
            queryArtist: "Coldplay",
            queryDuration: 266,
            candidateTitle: "Yellow",
            candidateArtist: "Coldplay",
            candidateDuration: 267,
            hasSynced: true
        )
        let poorScore = TitleCleaner.scoreCandidate(
            queryTitle: "Yellow - 2020 Remaster",
            queryArtist: "Coldplay",
            queryDuration: 266,
            candidateTitle: "Yellow (Acoustic Cover)",
            candidateArtist: "Other Artist",
            candidateDuration: 190,
            hasSynced: false
        )
        #expect(goodScore > poorScore)
    }

    @Test("Normalizes Traditional Chinese and bilingual artist names")
    func normalizesTraditionalAndBilingualMetadata() {
        #expect(TitleCleaner.normalizedComparisonString("倒帶") == TitleCleaner.normalizedComparisonString("倒带"))

        let variants = TitleCleaner.artistVariants("JOLIN 蔡依林")
        #expect(variants.contains("蔡依林"))
        #expect(variants.contains("JOLIN"))

        let score = TitleCleaner.scoreCandidate(
            queryTitle: "倒帶",
            queryArtist: "JOLIN 蔡依林",
            queryDuration: 265,
            candidateTitle: "倒带",
            candidateArtist: "蔡依林",
            candidateDuration: 265,
            hasSynced: true,
            hasTranslation: false
        )
        #expect(score >= 100)
    }
}
