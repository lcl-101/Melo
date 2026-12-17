import SwiftUI

struct FloatingLyricsView: View {
    @ObservedObject var appState: AppState
    @ObservedObject private var settings: AppSettings
    @ObservedObject private var spotify: SpotifyMonitor

    @State private var isHovered = false

    init(appState: AppState) {
        self.appState = appState
        self._settings = ObservedObject(wrappedValue: appState.settings)
        self._spotify = ObservedObject(wrappedValue: appState.spotify)
    }

    var body: some View {
        let primaryColor = Color(hex: settings.floatingTextColorHex, fallback: .white)
        let transColor = Color(hex: settings.floatingTranslationColorHex, fallback: Color.white.opacity(0.82))

        VStack(spacing: 4) {
            if !settings.floatingWindowLocked && isHovered {
                microToolbar
                    .transition(.opacity.combined(with: .move(edge: .top)))
            } else {
                Spacer().frame(height: 22)
            }

            VStack(spacing: 5) {
                Text(primaryLyricText)
                    .font(.system(size: CGFloat(settings.floatingFontSize), weight: .bold))
                    .foregroundStyle(primaryColor)
                    .shadow(color: .black.opacity(0.65), radius: 3, x: 0, y: 1)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .id("float-p-\(primaryLyricText)")
                    .transition(.opacity)

                if settings.showTranslation, let trans = translationText, !trans.isEmpty {
                    Text(trans)
                        .font(.system(size: CGFloat(settings.floatingTranslationFontSize), weight: .medium))
                        .foregroundStyle(transColor)
                        .shadow(color: .black.opacity(0.6), radius: 2, x: 0, y: 1)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .id("float-t-\(trans)")
                        .transition(.opacity)
                }

                if settings.floatingShowNextLine, let next = appState.nextLyricLine?.text, !next.isEmpty {
                    Text(next)
                        .font(.system(size: max(12, CGFloat(settings.floatingTranslationFontSize) - 1), weight: .regular))
                        .foregroundStyle(primaryColor.opacity(0.5))
                        .shadow(color: .black.opacity(0.45), radius: 2, x: 0, y: 1)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(Color.black.opacity(backgroundOpacity))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(
                        Color.white.opacity((!settings.floatingWindowLocked && isHovered) ? 0.22 : 0.0),
                        lineWidth: 1
                    )
            )
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                isHovered = hovering
            }
        }
        .animation(.easeInOut(duration: 0.18), value: primaryLyricText)
    }

    private var backgroundOpacity: Double {
        let base = settings.floatingBackgroundOpacity
        if !settings.floatingWindowLocked && isHovered {
            return max(base, 0.35)
        }
        return base
    }

    private var primaryLyricText: String {
        if let line = appState.currentLyricLine {
            return line.text
        }
        if let track = spotify.currentTrack {
            switch appState.lyricsStatus {
            case .loading: return "正在获取歌词 — \(track.name)"
            case .instrumental: return "纯音乐 — \(track.name)"
            case .notFound: return "\(track.name) - \(track.artist)"
            default: return track.name
            }
        }
        return "Melo"
    }

    private var translationText: String? {
        appState.currentLyricLine?.translation
    }

    private var microToolbar: some View {
        HStack(spacing: 8) {
            toolbarButton(icon: "lock.open", title: "锁定") {
                settings.floatingWindowLocked = true
            }
            toolbarButton(icon: "gobackward", title: "-0.5s") {
                appState.adjustOffset(by: -0.5)
            }
            toolbarButton(icon: "goforward", title: "+0.5s") {
                appState.adjustOffset(by: 0.5)
            }
            toolbarButton(icon: "character.bubble", title: settings.showTranslation ? "译 开" : "译 关") {
                settings.showTranslation.toggle()
            }
            toolbarButton(icon: "xmark", title: "隐藏") {
                settings.showFloatingWindow = false
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(Color.black.opacity(0.75), in: Capsule())
    }

    private func toolbarButton(icon: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 10))
                Text(title)
                    .font(.system(size: 10.5, weight: .medium))
            }
            .foregroundStyle(.white.opacity(0.92))
        }
        .buttonStyle(.plain)
    }
}
