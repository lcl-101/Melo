import AppKit
import CoreGraphics
import Foundation

// Usage: swift generate-icns.swift [source_png_path] <output_squircle_png_path> <output_icns_path>
let args = CommandLine.arguments
guard args.count >= 3 else {
    fputs("Usage: swift generate-icns.swift [source.png] <output_squircle.png> <output.icns>\n", stderr)
    exit(1)
}

let sourcePath: String?
let squirclePngPath: String
let icnsPath: String

if args.count >= 4 {
    sourcePath = args[1]
    squirclePngPath = args[2]
    icnsPath = args[3]
} else {
    sourcePath = nil
    squirclePngPath = args[1]
    icnsPath = args[2]
}

func makeBitmapContext(width: Int, height: Int) -> CGContext? {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    return CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: width * 4,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )
}

func loadSourceImage(path: String?) -> CGImage? {
    guard let path, FileManager.default.fileExists(atPath: path),
          let nsImage = NSImage(contentsOfFile: path) else {
        return nil
    }
    var rect = NSRect(origin: .zero, size: nsImage.size)
    return nsImage.cgImage(forProposedRect: &rect, context: nil, hints: nil)
}

func renderFallbackVectorArtwork(size: Int) -> CGImage? {
    let s = CGFloat(size)
    guard let ctx = makeBitmapContext(width: size, height: size) else { return nil }
    let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = nsCtx

    let rect = NSRect(x: 0, y: 0, width: s, height: s)
    let bgGradient = NSGradient(colors: [
        NSColor(srgbRed: 0.04, green: 0.05, blue: 0.09, alpha: 1.0),
        NSColor(srgbRed: 0.07, green: 0.11, blue: 0.16, alpha: 1.0),
        NSColor(srgbRed: 0.06, green: 0.24, blue: 0.18, alpha: 1.0)
    ])
    bgGradient?.draw(in: rect, angle: -45)

    // Subtle pastel pink & emerald aurora blobs
    let greenGlow = NSGradient(colors: [
        NSColor(srgbRed: 0.12, green: 0.84, blue: 0.38, alpha: 0.42),
        NSColor(srgbRed: 0.12, green: 0.84, blue: 0.38, alpha: 0.0)
    ])
    greenGlow?.draw(in: NSBezierPath(ovalIn: NSRect(x: s * 0.12, y: s * 0.35, width: s * 0.65, height: s * 0.55)), relativeCenterPosition: .zero)

    let pinkGlow = NSGradient(colors: [
        NSColor(srgbRed: 0.96, green: 0.68, blue: 0.78, alpha: 0.30),
        NSColor(srgbRed: 0.96, green: 0.68, blue: 0.78, alpha: 0.0)
    ])
    pinkGlow?.draw(in: NSBezierPath(ovalIn: NSRect(x: s * 0.28, y: s * 0.12, width: s * 0.60, height: s * 0.50)), relativeCenterPosition: .zero)

    // Dynamic Island pill
    let pillW = s * 0.54
    let pillH = s * 0.155
    let pillRect = NSRect(x: (s - pillW) / 2, y: s * 0.67, width: pillW, height: pillH)
    let pillPath = NSBezierPath(roundedRect: pillRect, xRadius: pillH / 2, yRadius: pillH / 2)
    NSColor(srgbRed: 0.02, green: 0.02, blue: 0.03, alpha: 0.96).setFill()
    pillPath.fill()
    NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.18).setStroke()
    pillPath.lineWidth = 3
    pillPath.stroke()

    // Equalizer bars
    let barCount = 4
    let barW = pillW * 0.068
    let gap = barW * 0.85
    let startX = pillRect.midX - (CGFloat(barCount) * barW + CGFloat(barCount - 1) * gap) / 2
    let heights: [CGFloat] = [0.38, 0.72, 0.52, 0.64]
    NSColor(srgbRed: 0.18, green: 0.90, blue: 0.48, alpha: 1.0).setFill()
    for i in 0..<barCount {
        let bh = pillH * heights[i]
        let bx = startX + CGFloat(i) * (barW + gap)
        let by = pillRect.midY - bh / 2
        NSBezierPath(roundedRect: NSRect(x: bx, y: by, width: barW, height: bh), xRadius: barW / 2, yRadius: barW / 2).fill()
    }

    // Floating lyric lines
    let lineSpecs: [(CGFloat, CGFloat, CGFloat)] = [
        (0.58, 0.48, 0.96),
        (0.68, 0.34, 0.55),
        (0.44, 0.20, 0.30)
    ]
    for (wRatio, yRatio, alpha) in lineSpecs {
        let lw = s * wRatio
        let lh = s * 0.072
        let lx = (s - lw) / 2
        let ly = s * yRatio
        NSColor(srgbRed: 0.97, green: 0.92, blue: 0.95, alpha: alpha).setFill()
        NSBezierPath(roundedRect: NSRect(x: lx, y: ly, width: lw, height: lh), xRadius: lh / 2, yRadius: lh / 2).fill()
    }

    NSGraphicsContext.restoreGraphicsState()
    return ctx.makeImage()
}

func renderSquircleIcon(sourceImage: CGImage) -> CGImage? {
    let canvasSize = 1024
    let s = CGFloat(canvasSize)
    guard let ctx = makeBitmapContext(width: canvasSize, height: canvasSize) else { return nil }
    ctx.interpolationQuality = .high

    // Apple macOS HIG squircle bounds: 824x824 centered on 1024x1024
    let iconSide: CGFloat = 824
    let origin = (s - iconSide) / 2
    let squircleRect = CGRect(x: origin, y: origin, width: iconSide, height: iconSide)
    let cornerRadius: CGFloat = 185
    let squirclePath = CGPath(
        roundedRect: squircleRect,
        cornerWidth: cornerRadius,
        cornerHeight: cornerRadius,
        transform: nil
    )

    // 1. Subtle Dock drop shadow
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -12),
        blur: 24,
        color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.36)
    )
    ctx.addPath(squirclePath)
    ctx.setFillColor(CGColor(srgbRed: 0.05, green: 0.07, blue: 0.11, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // 2. Clip and draw artwork
    ctx.saveGState()
    ctx.addPath(squirclePath)
    ctx.clip()

    // Aspect-fill source image into squircleRect
    let srcW = CGFloat(sourceImage.width)
    let srcH = CGFloat(sourceImage.height)
    let scale = max(squircleRect.width / max(1, srcW), squircleRect.height / max(1, srcH))
    let drawW = srcW * scale
    let drawH = srcH * scale
    let drawRect = CGRect(
        x: squircleRect.midX - drawW / 2,
        y: squircleRect.midY - drawH / 2,
        width: drawW,
        height: drawH
    )
    ctx.draw(sourceImage, in: drawRect)
    ctx.restoreGState()

    // 3. Subtle glass rim highlight stroke
    ctx.saveGState()
    ctx.addPath(squirclePath)
    ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.22))
    ctx.setLineWidth(3.0)
    ctx.strokePath()
    ctx.restoreGState()

    return ctx.makeImage()
}

func pngData(from image: CGImage, pixelSize: Int) -> Data? {
    let targetImage: CGImage
    if image.width == pixelSize && image.height == pixelSize {
        targetImage = image
    } else {
        guard let ctx = makeBitmapContext(width: pixelSize, height: pixelSize) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: pixelSize, height: pixelSize))
        guard let resized = ctx.makeImage() else { return nil }
        targetImage = resized
    }
    let rep = NSBitmapImageRep(cgImage: targetImage)
    rep.size = NSSize(width: pixelSize, height: pixelSize)
    return rep.representation(using: .png, properties: [:])
}

func buildICNSData(from baseImage: CGImage) -> Data? {
    let chunks: [(osType: String, size: Int)] = [
        ("icp4", 16),
        ("ic11", 32),
        ("icp5", 32),
        ("ic12", 64),
        ("ic07", 128),
        ("ic13", 256),
        ("ic08", 256),
        ("ic14", 512),
        ("ic09", 512),
        ("ic10", 1024)
    ]

    var body = Data()
    for chunk in chunks {
        guard let png = pngData(from: baseImage, pixelSize: chunk.size),
              let typeData = chunk.osType.data(using: .ascii),
              typeData.count == 4 else {
            return nil
        }
        var lengthBE = UInt32(8 + png.count).bigEndian
        body.append(typeData)
        body.append(Data(bytes: &lengthBE, count: 4))
        body.append(png)
    }

    var icns = Data("icns".utf8)
    var totalBE = UInt32(8 + body.count).bigEndian
    icns.append(Data(bytes: &totalBE, count: 4))
    icns.append(body)
    return icns
}

let rawArtwork = loadSourceImage(path: sourcePath) ?? renderFallbackVectorArtwork(size: 1024)
guard let rawArtwork,
      let squircleImage = renderSquircleIcon(sourceImage: rawArtwork),
      let squirclePNG = pngData(from: squircleImage, pixelSize: 1024),
      let icnsData = buildICNSData(from: squircleImage) else {
    fputs("Failed to generate AppIcon.icns\n", stderr)
    exit(1)
}

try squirclePNG.write(to: URL(fileURLWithPath: squirclePngPath), options: .atomic)
try icnsData.write(to: URL(fileURLWithPath: icnsPath), options: .atomic)
print("Generated \(squirclePngPath) and \(icnsPath) (\(icnsData.count) bytes)")