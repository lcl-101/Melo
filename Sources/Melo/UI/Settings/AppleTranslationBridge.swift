import SwiftUI
import Translation

struct AppleTranslationBridge: View {
    let targetLanguage: TargetLanguage

    @State private var sourceLanguageCode: String = "en"
    @State private var availabilityStatus: LanguageAvailability.Status?
    @State private var configuration: TranslationSession.Configuration?
    @State private var statusMessage: String = ""

    private let sourceOptions: [(code: String, name: String)] = [
        ("en", "英语 (English)"),
        ("ja", "日语 (日本語)"),
        ("ko", "韩语 (한국어)"),
        ("fr", "法语 (Français)"),
        ("de", "德语 (Deutsch)"),
        ("es", "西班牙语 (Español)")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Picker("源语言", selection: $sourceLanguageCode) {
                    ForEach(sourceOptions, id: \.code) { item in
                        Text(item.name).tag(item.code)
                    }
                }
                .frame(width: 210)

                statusBadge

                Spacer()

                Button("下载/准备语言包") {
                    triggerDownload()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            if !statusMessage.isEmpty {
                Text(statusMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .task(id: "\(sourceLanguageCode)->\(targetLanguage.rawValue)") {
            await checkAvailability()
        }
        .translationTask(configuration) { session in
            do {
                try await session.prepareTranslation()
                await checkAvailability()
                await MainActor.run {
                    statusMessage = "语言包已就绪，可离线翻译。"
                }
            } catch {
                await MainActor.run {
                    statusMessage = "未能完成语言包准备：\(error.localizedDescription)"
                }
            }
        }
    }

    @ViewBuilder
    private var statusBadge: some View {
        switch availabilityStatus {
        case .installed:
            Label("已安装", systemImage: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.green)
        case .supported:
            Label("可下载", systemImage: "arrow.down.circle")
                .font(.caption)
                .foregroundStyle(.orange)
        case .unsupported:
            Label("不支持", systemImage: "xmark.circle")
                .font(.caption)
                .foregroundStyle(.red)
        case nil:
            ProgressView()
                .controlSize(.small)
        @unknown default:
            EmptyView()
        }
    }

    private func checkAvailability() async {
        let availability = LanguageAvailability()
        let status = await availability.status(
            from: Locale.Language(identifier: sourceLanguageCode),
            to: targetLanguage.localeLanguage
        )
        await MainActor.run {
            availabilityStatus = status
        }
    }

    private func triggerDownload() {
        statusMessage = "正在请求系统下载语言包..."
        let source = Locale.Language(identifier: sourceLanguageCode)
        if configuration == nil {
            configuration = TranslationSession.Configuration(source: source, target: targetLanguage.localeLanguage)
        } else {
            configuration?.source = source
            configuration?.target = targetLanguage.localeLanguage
            configuration?.invalidate()
        }
    }
}
