import Testing
@testable import MeloCore

@Suite("LRCParser Tests")
struct LRCParserTests {
    @Test("Parses standard timestamps, multi-timestamps, and offset tag")
    func parsesStandardAndMultiTags() {
        let lrc = """
        [ti:Sample Song]
        [ar:Artist]
        [offset:500]
        [00:05.00]First line
        [00:10.50][00:30.250]Chorus line
        [00:20.00]Second <00:20.50>line
        """
        let doc = LRCParser.parse(lrc, trackId: "t1", source: "Test")
        #expect(doc.isSynced)
        #expect(doc.offset == 0.5)
        #expect(doc.lines.count == 4)
        #expect(doc.lines[0].text == "First line")
        #expect(doc.lines[0].time == 5.0)
        #expect(doc.lines[1].text == "Chorus line")
        #expect(doc.lines[1].time == 10.5)
        #expect(doc.lines[2].text == "Second line")
        #expect(doc.lines[2].time == 20.0)
        #expect(doc.lines[3].text == "Chorus line")
        #expect(doc.lines[3].time == 30.25)
    }

    @Test("Collapses duplicate timestamps into bilingual line + translation")
    func collapsesBilingualDuplicateTimestamps() {
        let lrc = """
        [00:12.00]Hello world
        [00:12.02]你好世界
        [00:16.00]Goodbye
        """
        let doc = LRCParser.parse(lrc)
        #expect(doc.lines.count == 2)
        #expect(doc.lines[0].text == "Hello world")
        #expect(doc.lines[0].translation == "你好世界")
        #expect(doc.lines[1].text == "Goodbye")
        #expect(doc.lines[1].translation == nil)
    }

    @Test("Merges secondary translation LRC within tolerance")
    func mergesSecondaryTranslationLRC() {
        let primary = """
        [00:10.00]Line one
        [00:15.00]Line two
        """
        let tlyric = """
        [00:10.12]第一行
        [00:14.90]第二行
        """
        let doc = LRCParser.parse(primary, secondaryTranslationLRC: tlyric)
        #expect(doc.lines.count == 2)
        #expect(doc.lines[0].translation == "第一行")
        #expect(doc.lines[1].translation == "第二行")
    }

    @Test("Binary search activeLineIndex respects userOffset and document offset")
    func activeLineIndexRespectsOffsets() {
        let lrc = """
        [offset:500]
        [00:10.00]Line 1
        [00:20.00]Line 2
        [00:30.00]Line 3
        """
        let doc = LRCParser.parse(lrc)
        #expect(doc.activeLineIndex(at: 9.0, userOffset: 0.0) == nil)
        // 9.6 + 0.5 (doc.offset) = 10.1 -> Line 1
        #expect(doc.activeLineIndex(at: 9.6, userOffset: 0.0) == 0)
        // 19.0 + 0.5 + 0.6 = 20.1 -> Line 2
        #expect(doc.activeLineIndex(at: 19.0, userOffset: 0.6) == 1)
        // 35.0 -> Line 3
        #expect(doc.activeLineIndex(at: 35.0, userOffset: 0.0) == 2)
    }

    @Test("Decodes HTML entities and auto-times plain pasted lyrics")
    func decodesEntitiesAndAutoTimesPlainLyrics() {
        let lrc = "[00:05.00]I&apos;m &quot;ready&quot; &amp; waiting&#39;"
        let parsed = LRCParser.parse(lrc)
        #expect(parsed.lines.count == 1)
        #expect(parsed.lines[0].text == "I'm \"ready\" & waiting'")

        let plain = "First line\nSecond line\nThird line"
        let autoDoc = LRCParser.parsePlainAutoTimed(plain, duration: 120.0)
        #expect(autoDoc.isSynced)
        #expect(autoDoc.lines.count == 3)
        #expect(autoDoc.lines[0].time < autoDoc.lines[1].time)
        #expect(autoDoc.lines[1].time < autoDoc.lines[2].time)
    }

    @Test("Converts Traditional Chinese lyrics and translations to Simplified while preserving Japanese")
    func convertsTraditionalLyricsToSimplified() {
        let zhDoc = LyricsDocument(
            trackId: "1",
            source: "Test",
            lines: [
                LyricLine(time: 1, text: "終於看開 愛回不來", translation: "我們面前太多阻礙")
            ],
            isSynced: true
        ).convertingToSimplifiedChinese()

        #expect(zhDoc.lines[0].text == "终于看开 爱回不来")
        #expect(zhDoc.lines[0].translation == "我们面前太多阻碍")

        let jpDoc = LyricsDocument(
            trackId: "2",
            source: "Test",
            lines: [
                LyricLine(time: 1, text: "夢を見る旅人よ", translation: "追尋夢想的旅人啊")
            ],
            isSynced: true
        ).convertingToSimplifiedChinese()

        #expect(jpDoc.lines[0].text == "夢を見る旅人よ")
        #expect(jpDoc.lines[0].translation == "追寻梦想的旅人啊")
    }
}
