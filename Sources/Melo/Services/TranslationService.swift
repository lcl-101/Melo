import Foundation
import NaturalLanguage
import MeloCore
import Translation

enum TranslationEngine: String, CaseIterable, Identifiable, Codable, Sendable {
    case auto
    case apple
    case online
    case openAI

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto: return "自动（离线优先 + 在线兜底）"
        case .apple: return "Apple 本地翻译（离线）"
        case .online: return "在线翻译"
        case .openAI: return "OpenAI 兼容接口"
        }
    }
}

enum TargetLanguage: String, CaseIterable, Identifiable, Codable, Sendable {
    case zhHans = "zh-Hans"
    case zhHant = "zh-Hant"
    case en = "en"
    case ja = "ja"
    case ko = "ko"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .zhHans: return "简体中文"
        case .zhHant: return "繁體中文"
        case .en: return "English"
        case .ja: return "日本語"
        case .ko: return "한국어"
        }
    }

    var localeLanguage: Locale.Language {
        Locale.Language(identifier: rawValue)
    }

    var googleCode: String {
        switch self {
        case .zhHans: return "zh-CN"
        case .zhHant: return "zh-TW"
        case .en: return "en"
        case .ja: return "ja"
        case .ko: return "ko"
        }
    }
}

enum TranslationErrorMessage: LocalizedError {
    case appleLanguageNotInstalled
    case missingOpenAIConfig
    case translationFailed(String)

    var errorDescription: String? {
        switch self {
        case .appleLanguageNotInstalled:
            return "Apple 本地翻译语言包尚未下载，请在设置中下载语言包或切换为自动/在线翻译。"
        case .missingOpenAIConfig:
            return "请先在设置中填写 OpenAI API Key 与 Base URL。"
        case .translationFailed(let reason):
            return reason
        }
    }
}

final class TranslationService {
    private let fileManager = FileManager.default
    private let cacheDir: URL
    private let session: URLSession

    struct OpenAIConfig: Sendable {
        let baseURL: String
        let apiKey: String
        let model: String
    }

    init(session: URLSession = .shared) {
        self.session = session
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("Melo", isDirectory: true)
        cacheDir = appSupport.appendingPathComponent("TranslationCache", isDirectory: true)
        try? fileManager.createDirectory(at: cacheDir, withIntermediateDirectories: true)
    }

    func translateDocument(
        _ document: LyricsDocument,
        track: TrackInfo,
        engine: TranslationEngine,
        target: TargetLanguage,
        preferEmbedded: Bool,
        openAIConfig: OpenAIConfig
    ) async throws -> LyricsDocument {
        guard !document.lines.isEmpty else { return document }

        // Keep existing embedded translations (e.g. Netease tlyric / bilingual LRC)
        let hasEmbedded = document.lines.contains {
            !($0.translation ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        if preferEmbedded && hasEmbedded {
            return document
        }

        // Detect dominant source language
        let sampleText = document.lines.prefix(12).map(\.text).joined(separator: "\n")
        let detectedLanguage = detectSourceLanguage(for: sampleText)
        if shouldSkipTranslation(source: detectedLanguage, target: target) {
            return document
        }

        // Check translation disk cache
        let cacheFile = cacheURL(trackKey: track.cacheKey, target: target, engine: engine)
        if let cachedTranslations = readCachedTranslations(at: cacheFile),
           cachedTranslations.count == document.lines.count {
            return applyTranslations(cachedTranslations, to: document)
        }

        let sourceTexts = document.lines.map(\.text)
        let translatedTexts: [String]

        switch engine {
        case .auto:
            if let appleResult = try? await translateWithApple(
                texts: sourceTexts,
                sourceLanguage: detectedLanguage,
                target: target
            ) {
                translatedTexts = appleResult
            } else {
                translatedTexts = try await translateWithGoogle(texts: sourceTexts, target: target)
            }
        case .apple:
            guard let appleResult = try await translateWithApple(
                texts: sourceTexts,
                sourceLanguage: detectedLanguage,
                target: target
            ) else {
                throw TranslationErrorMessage.appleLanguageNotInstalled
            }
            translatedTexts = appleResult
        case .online:
            translatedTexts = try await translateWithGoogle(texts: sourceTexts, target: target)
        case .openAI:
            translatedTexts = try await translateWithOpenAI(
                texts: sourceTexts,
                target: target,
                config: openAIConfig
            )
        }

        writeCachedTranslations(translatedTexts, to: cacheFile)
        return applyTranslations(translatedTexts, to: document)
    }

    func appleLanguageStatus(from source: Locale.Language, to target: TargetLanguage) async -> LanguageAvailability.Status {
        let availability = LanguageAvailability()
        return await availability.status(from: source, to: target.localeLanguage)
    }

    func clearCache() {
        if let files = try? fileManager.contentsOfDirectory(at: cacheDir, includingPropertiesForKeys: nil) {
            for file in files {
                try? fileManager.removeItem(at: file)
            }
        }
    }

    // MARK: - Language Detection

    private func detectSourceLanguage(for sample: String) -> Locale.Language? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(sample)
        guard let dominant = recognizer.dominantLanguage else { return nil }
        switch dominant {
        case .simplifiedChinese: return Locale.Language(identifier: "zh-Hans")
        case .traditionalChinese: return Locale.Language(identifier: "zh-Hant")
        case .english: return Locale.Language(identifier: "en")
        case .japanese: return Locale.Language(identifier: "ja")
        case .korean: return Locale.Language(identifier: "ko")
        case .french: return Locale.Language(identifier: "fr")
        case .german: return Locale.Language(identifier: "de")
        case .spanish: return Locale.Language(identifier: "es")
        case .italian: return Locale.Language(identifier: "it")
        case .portuguese: return Locale.Language(identifier: "pt")
        case .russian: return Locale.Language(identifier: "ru")
        default:
            return Locale.Language(identifier: dominant.rawValue)
        }
    }

    private func shouldSkipTranslation(source: Locale.Language?, target: TargetLanguage) -> Bool {
        guard let sourceCode = source?.languageCode?.identifier else { return false }
        let targetCode = target.localeLanguage.languageCode?.identifier ?? target.rawValue
        if sourceCode == "zh" && targetCode == "zh" {
            return true
        }
        return sourceCode == targetCode
    }

    // MARK: - Apple Native Offline Translation

    private func translateWithApple(
        texts: [String],
        sourceLanguage: Locale.Language?,
        target: TargetLanguage
    ) async throws -> [String]? {
        guard #available(macOS 26.0, *) else {
            return nil
        }
        guard let sourceLanguage else { return nil }

        let availability = LanguageAvailability()
        let status = await availability.status(from: sourceLanguage, to: target.localeLanguage)
        guard status == .installed else {
            return nil
        }

        let session = TranslationSession(installedSource: sourceLanguage, target: target.localeLanguage)
        let requests = texts.enumerated().map { idx, text in
            TranslationSession.Request(sourceText: text, clientIdentifier: String(idx))
        }
        let responses = try await session.translations(from: requests)
        var results = Array(repeating: "", count: texts.count)
        for (idx, response) in responses.enumerated() {
            if let clientId = response.clientIdentifier, let parsedIdx = Int(clientId), parsedIdx < results.count {
                results[parsedIdx] = response.targetText
            } else if idx < results.count {
                results[idx] = response.targetText
            }
        }
        return results
    }

    // MARK: - Online Translation (Google Translate Endpoint)

    private func translateWithGoogle(texts: [String], target: TargetLanguage) async throws -> [String] {
        var output: [String] = []
        let chunkSize = 25

        var idx = 0
        while idx < texts.count {
            try Task.checkCancellation()
            let end = min(idx + chunkSize, texts.count)
            let chunk = Array(texts[idx..<end])

            if let batchTranslated = try? await requestGoogleTranslateBatch(lines: chunk, target: target),
               batchTranslated.count == chunk.count {
                output.append(contentsOf: batchTranslated)
            } else {
                // Fallback line-by-line within chunk to guarantee exact 1:1 alignment
                for line in chunk {
                    try Task.checkCancellation()
                    let single = (try? await requestGoogleTranslateSingle(text: line, target: target)) ?? ""
                    output.append(single)
                }
            }
            idx = end
        }
        return output
    }

    private func requestGoogleTranslateBatch(lines: [String], target: TargetLanguage) async throws -> [String] {
        let joined = lines.joined(separator: "\n")
        let translatedBlock = try await requestGoogleTranslateSingle(text: joined, target: target)
        return translatedBlock.components(separatedBy: "\n")
    }

    private func requestGoogleTranslateSingle(text: String, target: TargetLanguage) async throws -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "" }

        var components = URLComponents(string: "https://translate.googleapis.com/translate_a/single")!
        components.queryItems = [
            URLQueryItem(name: "client", value: "gtx"),
            URLQueryItem(name: "sl", value: "auto"),
            URLQueryItem(name: "tl", value: target.googleCode),
            URLQueryItem(name: "dt", value: "t")
        ]
        guard let url = components.url else {
            throw TranslationErrorMessage.translationFailed("无效的翻译接口地址")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 10
        request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", forHTTPHeaderField: "User-Agent")

        let encodedBody = "q=" + (text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowedPlus) ?? text)
        request.httpBody = encodedBody.data(using: .utf8)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw TranslationErrorMessage.translationFailed("在线翻译请求失败")
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [Any],
              let segments = json.first as? [Any] else {
            throw TranslationErrorMessage.translationFailed("无法解析翻译响应")
        }

        var result = ""
        for seg in segments {
            if let pair = seg as? [Any], let translatedPiece = pair.first as? String {
                result += translatedPiece
            }
        }
        return result.trimmingCharacters(in: .newlines)
    }

    // MARK: - OpenAI-Compatible Translation

    private func translateWithOpenAI(
        texts: [String],
        target: TargetLanguage,
        config: OpenAIConfig
    ) async throws -> [String] {
        let apiKey = config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        var base = config.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if base.isEmpty || apiKey.isEmpty {
            throw TranslationErrorMessage.missingOpenAIConfig
        }
        if base.hasSuffix("/") {
            base.removeLast()
        }
        let endpoint = base.hasSuffix("/chat/completions") ? base : "\(base)/chat/completions"
        guard let url = URL(string: endpoint) else {
            throw TranslationErrorMessage.missingOpenAIConfig
        }

        var results: [String] = []
        let chunkSize = 30
        var idx = 0
        while idx < texts.count {
            try Task.checkCancellation()
            let end = min(idx + chunkSize, texts.count)
            let chunk = Array(texts[idx..<end])
            let chunkTranslations = try await requestOpenAIChunk(
                lines: chunk,
                target: target,
                url: url,
                apiKey: apiKey,
                model: config.model.isEmpty ? "gpt-4o-mini" : config.model
            )
            results.append(contentsOf: chunkTranslations)
            idx = end
        }
        return results
    }

    private func requestOpenAIChunk(
        lines: [String],
        target: TargetLanguage,
        url: URL,
        apiKey: String,
        model: String
    ) async throws -> [String] {
        let inputJSONData = try JSONEncoder().encode(lines)
        let inputJSON = String(data: inputJSONData, encoding: .utf8) ?? "[]"

        let systemPrompt = """
        You are a professional song lyric translator. Translate each line of the input JSON array into \(target.displayName).
        Preserve poetic tone and keep output concise.
        Return ONLY a valid JSON array of strings with the exact same length (\(lines.count)) as the input array. Do not add markdown fences or explanations.
        """

        let body: [String: Any] = [
            "model": model,
            "temperature": 0.2,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": inputJSON]
            ]
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 25
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let msg = String(data: data, encoding: .utf8) ?? "OpenAI 请求失败"
            throw TranslationErrorMessage.translationFailed(msg)
        }

        struct ChatResp: Decodable {
            struct Choice: Decodable {
                struct Message: Decodable { let content: String? }
                let message: Message
            }
            let choices: [Choice]
        }

        let decoded = try JSONDecoder().decode(ChatResp.self, from: data)
        var rawContent = decoded.choices.first?.message.content?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "[]"
        if rawContent.hasPrefix("```") {
            rawContent = rawContent
                .replacingOccurrences(of: #"^```[a-zA-Z]*\n?"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"\n?```$"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        if let arrData = rawContent.data(using: .utf8),
           let translated = try? JSONDecoder().decode([String].self, from: arrData),
           translated.count == lines.count {
            return translated
        }

        // Fallback if model returned newline-separated lines
        let fallbackLines = rawContent.components(separatedBy: .newlines)
        if fallbackLines.count == lines.count {
            return fallbackLines
        }
        throw TranslationErrorMessage.translationFailed("AI 返回格式与歌词行数不匹配")
    }

    // MARK: - Helpers & Cache

    private func applyTranslations(_ translations: [String], to doc: LyricsDocument) -> LyricsDocument {
        var updated = doc
        for i in updated.lines.indices where i < translations.count {
            let trans = translations[i].trimmingCharacters(in: .whitespacesAndNewlines)
            if !trans.isEmpty && trans.caseInsensitiveCompare(updated.lines[i].text) != .orderedSame {
                updated.lines[i].translation = trans
            }
        }
        return updated
    }

    private func cacheURL(trackKey: String, target: TargetLanguage, engine: TranslationEngine) -> URL {
        cacheDir.appendingPathComponent("\(trackKey)_\(target.rawValue)_\(engine.rawValue).json")
    }

    private func readCachedTranslations(at url: URL) -> [String]? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode([String].self, from: data)
    }

    private func writeCachedTranslations(_ lines: [String], to url: URL) {
        guard let data = try? JSONEncoder().encode(lines) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

private extension CharacterSet {
    static let urlQueryAllowedPlus: CharacterSet = {
        var set = CharacterSet.urlQueryAllowed
        set.remove(charactersIn: "+&=")
        return set
    }()
}
