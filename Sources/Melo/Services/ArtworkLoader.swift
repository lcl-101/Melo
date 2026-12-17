import AppKit
import Foundation

@MainActor
final class ArtworkLoader: ObservableObject {
    @Published private(set) var currentImage: NSImage?
    @Published private(set) var accentColor: NSColor = NSColor(calibratedRed: 0.12, green: 0.72, blue: 0.38, alpha: 1.0)
    @Published private(set) var pastelAccentColor: NSColor = NSColor(calibratedRed: 0.84, green: 0.96, blue: 0.89, alpha: 1.0)

    private let cache = NSCache<NSString, NSImage>()
    private var currentURL: String?
    private var fetchTask: Task<Void, Never>?

    private static let defaultAccent = NSColor(calibratedRed: 0.12, green: 0.72, blue: 0.38, alpha: 1.0)
    private static let defaultPastel = NSColor(calibratedRed: 0.84, green: 0.96, blue: 0.89, alpha: 1.0)

    func load(urlString: String?) {
        guard urlString != currentURL else { return }
        currentURL = urlString
        fetchTask?.cancel()

        guard let urlString, let url = URL(string: urlString), !urlString.isEmpty else {
            currentImage = nil
            accentColor = Self.defaultAccent
            pastelAccentColor = Self.defaultPastel
            return
        }

        if let cached = cache.object(forKey: urlString as NSString) {
            currentImage = cached
            let colors = Self.computeColors(from: cached)
            accentColor = colors.accent
            pastelAccentColor = colors.pastel
            return
        }

        fetchTask = Task { [weak self] in
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  !Task.isCancelled,
                  let image = NSImage(data: data) else {
                return
            }
            let colors = Self.computeColors(from: image)
            await MainActor.run { [weak self] in
                guard let self, self.currentURL == urlString else { return }
                self.cache.setObject(image, forKey: urlString as NSString)
                self.currentImage = image
                self.accentColor = colors.accent
                self.pastelAccentColor = colors.pastel
            }
        }
    }

    private static func computeColors(from image: NSImage) -> (accent: NSColor, pastel: NSColor) {
        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff) else {
            return (defaultAccent, defaultPastel)
        }
        let w = bitmap.pixelsWide
        let h = bitmap.pixelsHigh
        guard w > 0, h > 0 else {
            return (defaultAccent, defaultPastel)
        }

        var rSum: CGFloat = 0
        var gSum: CGFloat = 0
        var bSum: CGFloat = 0
        var count: CGFloat = 0
        let stepX = max(1, w / 16)
        let stepY = max(1, h / 16)

        for x in stride(from: 0, to: w, by: stepX) {
            for y in stride(from: 0, to: h, by: stepY) {
                if let c = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) {
                    rSum += c.redComponent
                    gSum += c.greenComponent
                    bSum += c.blueComponent
                    count += 1
                }
            }
        }

        guard count > 0 else {
            return (defaultAccent, defaultPastel)
        }

        let avg = NSColor(srgbRed: rSum / count, green: gSum / count, blue: bSum / count, alpha: 1.0)
        let hue = avg.hueComponent
        let accent = NSColor(
            calibratedHue: hue,
            saturation: max(avg.saturationComponent, 0.45),
            brightness: max(avg.brightnessComponent, 0.55),
            alpha: 1.0
        )
        let pastelSat = min(max(avg.saturationComponent * 0.65, 0.22), 0.42)
        let pastel = NSColor(
            calibratedHue: hue,
            saturation: pastelSat,
            brightness: 0.96,
            alpha: 1.0
        )
        return (accent, pastel)
    }
}
