import CoreGraphics
import Foundation
import ImageIO
import MediaPlayer
#if os(macOS)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

/// Builds and caches `MPMediaItemArtwork` for Lock Screen, Control Center, and macOS Now Playing cards.
@MainActor
enum NowPlayingArtworkProvider {
    private static var cache: [Int64: MPMediaItemArtwork] = [:]
    private static var fallbackArtwork: MPMediaItemArtwork?

    static func artwork(for teacherId: Int64?) -> MPMediaItemArtwork? {
        if let teacherId, let cached = cache[teacherId] {
            return cached
        }
        if let teacherId, let portrait = loadPortraitArtwork(teacherId: teacherId) {
            cache[teacherId] = portrait
            return portrait
        }
        if let fallbackArtwork {
            return fallbackArtwork
        }
        let emblem = makeFallbackEmblemArtwork()
        fallbackArtwork = emblem
        return emblem
    }

    private static func loadPortraitArtwork(teacherId: Int64) -> MPMediaItemArtwork? {
        let name = "\(teacherId)"
        let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "Teachers")
            ?? Bundle.main.url(forResource: name, withExtension: "jpg", subdirectory: "Teachers")
            ?? Bundle.main.url(forResource: name, withExtension: "png")
            ?? Bundle.main.url(forResource: name, withExtension: "jpg")
        guard let url else { return nil }
        #if os(macOS)
        guard let image = NSImage(contentsOf: url) else { return nil }
        return MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        #elseif os(iOS)
        guard let image = UIImage(contentsOfFile: url.path) else { return nil }
        return MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        #else
        return nil
        #endif
    }

    private static func makeFallbackEmblemArtwork() -> MPMediaItemArtwork? {
        let size = CGSize(width: 512, height: 512)
        guard let cgImage = renderEmblemCGImage(size: 512) else { return nil }
        #if os(macOS)
        let image = NSImage(cgImage: cgImage, size: size)
        return MPMediaItemArtwork(boundsSize: size) { _ in image }
        #elseif os(iOS)
        let image = UIImage(cgImage: cgImage)
        return MPMediaItemArtwork(boundsSize: size) { _ in image }
        #else
        return nil
        #endif
    }

    private static func renderEmblemCGImage(size: Int) -> CGImage? {
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: size * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        let side = CGFloat(size)
        let center = CGPoint(x: side / 2, y: side / 2)
        ctx.setFillColor(red: 0.078, green: 0.071, blue: 0.063, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: side, height: side))

        struct RingSpec {
            let radius: CGFloat
            let lineWidth: CGFloat
            let red: CGFloat
            let green: CGFloat
            let blue: CGFloat
        }
        let rings = [
            RingSpec(radius: side * 0.36, lineWidth: side * 0.025, red: 0.831, green: 0.690, blue: 0.416),
            RingSpec(radius: side * 0.24, lineWidth: side * 0.022, red: 0.890, green: 0.541, blue: 0.420),
            RingSpec(radius: side * 0.13, lineWidth: side * 0.018, red: 0.831, green: 0.690, blue: 0.416),
        ]
        for ring in rings {
            ctx.setStrokeColor(red: ring.red, green: ring.green, blue: ring.blue, alpha: 0.92)
            ctx.setLineWidth(ring.lineWidth)
            let rect = CGRect(
                x: center.x - ring.radius,
                y: center.y - ring.radius,
                width: ring.radius * 2,
                height: ring.radius * 2
            )
            ctx.strokeEllipse(in: rect)
        }
        ctx.setFillColor(red: 0.890, green: 0.541, blue: 0.420, alpha: 1.0)
        let dotR = side * 0.045
        ctx.fillEllipse(in: CGRect(x: center.x - dotR, y: center.y - dotR, width: dotR * 2, height: dotR * 2))
        return ctx.makeImage()
    }
}
