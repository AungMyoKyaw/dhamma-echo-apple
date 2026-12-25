import CoreGraphics
import Foundation
import ImageIO
import MediaPlayer
import os
#if os(macOS)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

/// Builds and caches `MPMediaItemArtwork` for Lock Screen, Control Center, and macOS Now Playing cards.
/// Uses `nonisolated` artwork request closures backed by `Sendable` `CGImage` instances so MediaRemote
/// can invoke them safely from any background queue without triggering `_dispatch_assert_queue_fail`.
enum NowPlayingArtworkProvider {
    private static let cacheLock = OSAllocatedUnfairLock<[Int64: CGImage]>(initialState: [:])
    private static let fallbackLock = OSAllocatedUnfairLock<CGImage?>(initialState: nil)

    static func artwork(for teacherId: Int64?) -> MPMediaItemArtwork? {
        #if os(macOS) || os(iOS)
        if let teacherId, let cgImage = portraitCGImage(for: teacherId) {
            return makeArtwork(from: cgImage)
        }
        guard let fallback = fallbackCGImage() else { return nil }
        return makeArtwork(from: fallback)
        #else
        return nil
        #endif
    }

    #if os(macOS) || os(iOS)
    private static func makeArtwork(from cgImage: CGImage) -> MPMediaItemArtwork {
        let bounds = CGSize(width: cgImage.width, height: cgImage.height)
        #if os(macOS)
        return MPMediaItemArtwork(boundsSize: bounds) { _ in
            NSImage(cgImage: cgImage, size: bounds)
        }
        #else
        return MPMediaItemArtwork(boundsSize: bounds) { _ in
            UIImage(cgImage: cgImage)
        }
        #endif
    }
    #endif

    private static func portraitCGImage(for teacherId: Int64) -> CGImage? {
        if let cached = cacheLock.withLock({ $0[teacherId] }) {
            return cached
        }
        let name = "\(teacherId)"
        let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "Teachers")
            ?? Bundle.main.url(forResource: name, withExtension: "jpg", subdirectory: "Teachers")
            ?? Bundle.main.url(forResource: name, withExtension: "png")
            ?? Bundle.main.url(forResource: name, withExtension: "jpg")
        guard let url,
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }
        cacheLock.withLock { $0[teacherId] = cgImage }
        return cgImage
    }

    private static func fallbackCGImage() -> CGImage? {
        if let cached = fallbackLock.withLock({ $0 }) {
            return cached
        }
        guard let rendered = renderEmblemCGImage(size: 512) else { return nil }
        fallbackLock.withLock { state in
            if state == nil { state = rendered }
        }
        return rendered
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
