import AppKit
import Combine
import Foundation
import SwiftUI

enum NotchScreenMode: String, CaseIterable, Identifiable, Codable {
    case autoNotch
    case mainScreen

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .autoNotch: return "优先内置刘海屏（无刘海时使用主屏）"
        case .mainScreen: return "始终跟随当前主屏幕"
        }
    }
}

@MainActor
final class AppSettings: ObservableObject {
    private let defaults = UserDefaults.standard

    private enum Keys {
        static let showNotchIsland = "showNotchIsland"
        static let showNotchBottomLyrics = "showNotchBottomLyrics"
        static let notchHoverToExpand = "notchHoverToExpand"
        static let showFloatingWindow = "showFloatingWindow"
        static let floatingWindowLocked = "floatingWindowLocked"
        static let floatingHoverToHide = "floatingHoverToHide"
        static let showMenuBarLyrics = "showMenuBarLyrics"
        static let showTranslation = "showTranslation"
        static let hideWhenPaused = "hideWhenPaused"
        static let hideInFullscreen = "hideInFullscreen"

        static let notchScreenMode = "notchScreenMode"
        static let notchBottomWidth = "notchBottomWidth"

        static let floatingFontSize = "floatingFontSize"
        static let floatingTranslationFontSize = "floatingTranslationFontSize"
        static let floatingTextColorHex = "floatingTextColorHex"
        static let floatingTranslationColorHex = "floatingTranslationColorHex"
        static let floatingBackgroundOpacity = "floatingBackgroundOpacity"
        static let floatingShowNextLine = "floatingShowNextLine"
        static let floatingOriginX = "floatingOriginX"
        static let floatingOriginY = "floatingOriginY"

        static let menuBarMaxWidth = "menuBarMaxWidth"
        static let menuBarShowTranslation = "menuBarShowTranslation"

        static let translationEngine = "translationEngine"
        static let targetLanguage = "targetLanguage"
        static let preferEmbeddedTranslation = "preferEmbeddedTranslation"
        static let openAIBaseURL = "openAIBaseURL"
        static let openAIAPIKey = "openAIAPIKey"
        static let openAIModel = "openAIModel"

        static let enableNeteaseFallback = "enableNeteaseFallback"
        static let localLyricsFolderPath = "localLyricsFolderPath"
        static let convertLyricsToSimplifiedChinese = "convertLyricsToSimplifiedChinese"
    }

    // Visibility Toggles
    @Published var showNotchIsland: Bool {
        didSet { defaults.set(showNotchIsland, forKey: Keys.showNotchIsland) }
    }
    @Published var showNotchBottomLyrics: Bool {
        didSet { defaults.set(showNotchBottomLyrics, forKey: Keys.showNotchBottomLyrics) }
    }
    @Published var notchHoverToExpand: Bool {
        didSet { defaults.set(notchHoverToExpand, forKey: Keys.notchHoverToExpand) }
    }
    @Published var showFloatingWindow: Bool {
        didSet { defaults.set(showFloatingWindow, forKey: Keys.showFloatingWindow) }
    }
    @Published var floatingWindowLocked: Bool {
        didSet { defaults.set(floatingWindowLocked, forKey: Keys.floatingWindowLocked) }
    }
    @Published var floatingHoverToHide: Bool {
        didSet { defaults.set(floatingHoverToHide, forKey: Keys.floatingHoverToHide) }
    }
    @Published var showMenuBarLyrics: Bool {
        didSet { defaults.set(showMenuBarLyrics, forKey: Keys.showMenuBarLyrics) }
    }
    @Published var showTranslation: Bool {
        didSet { defaults.set(showTranslation, forKey: Keys.showTranslation) }
    }
    @Published var hideWhenPaused: Bool {
        didSet { defaults.set(hideWhenPaused, forKey: Keys.hideWhenPaused) }
    }
    @Published var hideInFullscreen: Bool {
        didSet { defaults.set(hideInFullscreen, forKey: Keys.hideInFullscreen) }
    }

    // Notch Settings
    @Published var notchScreenMode: NotchScreenMode {
        didSet { defaults.set(notchScreenMode.rawValue, forKey: Keys.notchScreenMode) }
    }
    @Published var notchBottomWidth: Double {
        didSet { defaults.set(notchBottomWidth, forKey: Keys.notchBottomWidth) }
    }

    // Floating Window Settings
    @Published var floatingFontSize: Double {
        didSet { defaults.set(floatingFontSize, forKey: Keys.floatingFontSize) }
    }
    @Published var floatingTranslationFontSize: Double {
        didSet { defaults.set(floatingTranslationFontSize, forKey: Keys.floatingTranslationFontSize) }
    }
    @Published var floatingTextColorHex: String {
        didSet { defaults.set(floatingTextColorHex, forKey: Keys.floatingTextColorHex) }
    }
    @Published var floatingTranslationColorHex: String {
        didSet { defaults.set(floatingTranslationColorHex, forKey: Keys.floatingTranslationColorHex) }
    }
    @Published var floatingBackgroundOpacity: Double {
        didSet { defaults.set(floatingBackgroundOpacity, forKey: Keys.floatingBackgroundOpacity) }
    }
    @Published var floatingShowNextLine: Bool {
        didSet { defaults.set(floatingShowNextLine, forKey: Keys.floatingShowNextLine) }
    }

    var floatingSavedOrigin: CGPoint? {
        get {
            guard defaults.object(forKey: Keys.floatingOriginX) != nil,
                  defaults.object(forKey: Keys.floatingOriginY) != nil else {
                return nil
            }
            return CGPoint(
                x: defaults.double(forKey: Keys.floatingOriginX),
                y: defaults.double(forKey: Keys.floatingOriginY)
            )
        }
        set {
            if let newValue {
                defaults.set(Double(newValue.x), forKey: Keys.floatingOriginX)
                defaults.set(Double(newValue.y), forKey: Keys.floatingOriginY)
            } else {
                defaults.removeObject(forKey: Keys.floatingOriginX)
                defaults.removeObject(forKey: Keys.floatingOriginY)
            }
        }
    }

    // Menu Bar Settings
    @Published var menuBarMaxWidth: Double {
        didSet { defaults.set(menuBarMaxWidth, forKey: Keys.menuBarMaxWidth) }
    }
    @Published var menuBarShowTranslation: Bool {
        didSet { defaults.set(menuBarShowTranslation, forKey: Keys.menuBarShowTranslation) }
    }

    // Translation Settings
    @Published var translationEngine: TranslationEngine {
        didSet { defaults.set(translationEngine.rawValue, forKey: Keys.translationEngine) }
    }
    @Published var targetLanguage: TargetLanguage {
        didSet { defaults.set(targetLanguage.rawValue, forKey: Keys.targetLanguage) }
    }
    @Published var preferEmbeddedTranslation: Bool {
        didSet { defaults.set(preferEmbeddedTranslation, forKey: Keys.preferEmbeddedTranslation) }
    }
    @Published var openAIBaseURL: String {
        didSet { defaults.set(openAIBaseURL, forKey: Keys.openAIBaseURL) }
    }
    @Published var openAIAPIKey: String {
        didSet { defaults.set(openAIAPIKey, forKey: Keys.openAIAPIKey) }
    }
    @Published var openAIModel: String {
        didSet { defaults.set(openAIModel, forKey: Keys.openAIModel) }
    }

    // Lyrics Source Settings
    @Published var enableNeteaseFallback: Bool {
        didSet { defaults.set(enableNeteaseFallback, forKey: Keys.enableNeteaseFallback) }
    }
    @Published var localLyricsFolderPath: String {
        didSet { defaults.set(localLyricsFolderPath, forKey: Keys.localLyricsFolderPath) }
    }
    @Published var convertLyricsToSimplifiedChinese: Bool {
        didSet { defaults.set(convertLyricsToSimplifiedChinese, forKey: Keys.convertLyricsToSimplifiedChinese) }
    }

    init() {
        defaults.register(defaults: [
            Keys.showNotchIsland: true,
            Keys.showNotchBottomLyrics: true,
            Keys.notchHoverToExpand: true,
            Keys.showFloatingWindow: true,
            Keys.floatingWindowLocked: false,
            Keys.floatingHoverToHide: false,
            Keys.showMenuBarLyrics: true,
            Keys.showTranslation: true,
            Keys.hideWhenPaused: false,
            Keys.hideInFullscreen: true,
            Keys.notchScreenMode: NotchScreenMode.autoNotch.rawValue,
            Keys.notchBottomWidth: 380.0,
            Keys.floatingFontSize: 24.0,
            Keys.floatingTranslationFontSize: 15.0,
            Keys.floatingTextColorHex: "#FFFFFF",
            Keys.floatingTranslationColorHex: "#D1D5DB",
            Keys.floatingBackgroundOpacity: 0.45,
            Keys.floatingShowNextLine: false,
            Keys.menuBarMaxWidth: 240.0,
            Keys.menuBarShowTranslation: false,
            Keys.translationEngine: TranslationEngine.auto.rawValue,
            Keys.targetLanguage: TargetLanguage.zhHans.rawValue,
            Keys.preferEmbeddedTranslation: true,
            Keys.openAIBaseURL: "https://api.openai.com/v1",
            Keys.openAIAPIKey: "",
            Keys.openAIModel: "gpt-4o-mini",
            Keys.enableNeteaseFallback: true,
            Keys.localLyricsFolderPath: "",
            Keys.convertLyricsToSimplifiedChinese: true
        ])

        showNotchIsland = defaults.bool(forKey: Keys.showNotchIsland)
        showNotchBottomLyrics = defaults.bool(forKey: Keys.showNotchBottomLyrics)
        notchHoverToExpand = defaults.bool(forKey: Keys.notchHoverToExpand)
        showFloatingWindow = defaults.bool(forKey: Keys.showFloatingWindow)
        floatingWindowLocked = defaults.bool(forKey: Keys.floatingWindowLocked)
        floatingHoverToHide = defaults.bool(forKey: Keys.floatingHoverToHide)
        showMenuBarLyrics = defaults.bool(forKey: Keys.showMenuBarLyrics)
        showTranslation = defaults.bool(forKey: Keys.showTranslation)
        hideWhenPaused = defaults.bool(forKey: Keys.hideWhenPaused)
        hideInFullscreen = defaults.bool(forKey: Keys.hideInFullscreen)

        notchScreenMode = NotchScreenMode(rawValue: defaults.string(forKey: Keys.notchScreenMode) ?? "") ?? .autoNotch
        notchBottomWidth = defaults.double(forKey: Keys.notchBottomWidth)

        floatingFontSize = defaults.double(forKey: Keys.floatingFontSize)
        floatingTranslationFontSize = defaults.double(forKey: Keys.floatingTranslationFontSize)
        floatingTextColorHex = defaults.string(forKey: Keys.floatingTextColorHex) ?? "#FFFFFF"
        floatingTranslationColorHex = defaults.string(forKey: Keys.floatingTranslationColorHex) ?? "#D1D5DB"
        floatingBackgroundOpacity = defaults.double(forKey: Keys.floatingBackgroundOpacity)
        floatingShowNextLine = defaults.bool(forKey: Keys.floatingShowNextLine)

        menuBarMaxWidth = defaults.double(forKey: Keys.menuBarMaxWidth)
        menuBarShowTranslation = defaults.bool(forKey: Keys.menuBarShowTranslation)

        translationEngine = TranslationEngine(rawValue: defaults.string(forKey: Keys.translationEngine) ?? "") ?? .auto
        targetLanguage = TargetLanguage(rawValue: defaults.string(forKey: Keys.targetLanguage) ?? "") ?? .zhHans
        preferEmbeddedTranslation = defaults.bool(forKey: Keys.preferEmbeddedTranslation)
        openAIBaseURL = defaults.string(forKey: Keys.openAIBaseURL) ?? "https://api.openai.com/v1"
        openAIAPIKey = defaults.string(forKey: Keys.openAIAPIKey) ?? ""
        openAIModel = defaults.string(forKey: Keys.openAIModel) ?? "gpt-4o-mini"

        enableNeteaseFallback = defaults.bool(forKey: Keys.enableNeteaseFallback)
        localLyricsFolderPath = defaults.string(forKey: Keys.localLyricsFolderPath) ?? ""
        convertLyricsToSimplifiedChinese = defaults.bool(forKey: Keys.convertLyricsToSimplifiedChinese)
    }
}

extension Color {
    init(hex: String, fallback: Color = .white) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        guard Scanner(string: cleaned).scanHexInt64(&int) else {
            self = fallback
            return
        }
        let r, g, b, a: Double
        switch cleaned.count {
        case 6:
            r = Double((int >> 16) & 0xFF) / 255.0
            g = Double((int >> 8) & 0xFF) / 255.0
            b = Double(int & 0xFF) / 255.0
            a = 1.0
        case 8:
            a = Double((int >> 24) & 0xFF) / 255.0
            r = Double((int >> 16) & 0xFF) / 255.0
            g = Double((int >> 8) & 0xFF) / 255.0
            b = Double(int & 0xFF) / 255.0
        default:
            self = fallback
            return
        }
        self = Color(.sRGB, red: r, green: g, blue: b, opacity: a)
    }

    func toHexString() -> String {
        guard let nsColor = NSColor(self).usingColorSpace(.sRGB) else {
            return "#FFFFFF"
        }
        let r = Int((nsColor.redComponent * 255).rounded())
        let g = Int((nsColor.greenComponent * 255).rounded())
        let b = Int((nsColor.blueComponent * 255).rounded())
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}
