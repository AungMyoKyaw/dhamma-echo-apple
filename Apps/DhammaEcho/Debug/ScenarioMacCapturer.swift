#if os(macOS) && DEBUG
import AppKit
import CoreGraphics
import Darwin
import ImageIO
import PDFKit
import UniformTypeIdentifiers

@MainActor
enum ScenarioMacCapturer {
    private static var hasCaptured = false

    static var captureOutputPath: String? {
        let args = CommandLine.arguments
        if let idx = args.firstIndex(of: "--capture-output"), idx + 1 < args.count {
            return args[idx + 1]
        }
        return ProcessInfo.processInfo.environment["DHAMMA_CAPTURE_OUTPUT"]
    }

    static func prepareAccessoryModeIfNeeded() {
        guard captureOutputPath != nil else { return }
        NSApplication.shared.setActivationPolicy(.accessory)
    }

    static func captureAndExitIfNeeded(model: AppModel) async {
        guard let outputPath = captureOutputPath, !hasCaptured else { return }
        hasCaptured = true

        let scenarioID = ScenarioRunner.currentScenarioID ?? "default"
        let isDark = scenarioID.hasSuffix("-dark")

        try? await Task.sleep(for: .milliseconds(350))
        guard let window = NSApplication.shared.windows.first(where: {
            $0.sheetParent == nil && $0.frame.width >= 500
        }) ?? NSApplication.shared.windows.first(where: { $0.sheetParent == nil })
                ?? NSApplication.shared.windows.first else {
            fflush(stdout)
            Darwin.exit(0)
        }

        let anchorWindowID = Self.bottomNormalWindowNumber()
        window.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
        window.setFrame(NSRect(x: 36, y: 28, width: 1440, height: 900), display: true)
        if anchorWindowID > 0 {
            window.order(.below, relativeTo: anchorWindowID)
        } else {
            window.orderBack(nil)
        }

        try? await Task.sleep(for: .milliseconds(350))
        if scenarioID.contains("now-playing-sheet") {
            model.isNowPlayingPresented = true
        } else if scenarioID.contains("quick-jump") {
            model.isQuickJumpPresented = true
        } else if scenarioID.contains("pdf-manuscript") {
            await ScenarioRunner.presentSamplePDF(on: model)
        }

        try? await Task.sleep(for: .milliseconds(300))
        if let sheet = window.attachedSheet {
            sheet.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
        }

        try? await Task.sleep(for: .milliseconds(1300))

        let outURL = URL(fileURLWithPath: outputPath)
        try? FileManager.default.createDirectory(
            at: outURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        let tempMain = FileManager.default.temporaryDirectory
            .appendingPathComponent("dhamma-mac-main-\(UUID().uuidString).png")
        let tempSheet = FileManager.default.temporaryDirectory
            .appendingPathComponent("dhamma-mac-sheet-\(UUID().uuidString).png")
        defer {
            try? FileManager.default.removeItem(at: tempMain)
            try? FileManager.default.removeItem(at: tempSheet)
        }

        _ = runScreenCapture(windowNumber: window.windowNumber, to: tempMain)
        let baseImage = loadCGImage(at: tempMain) ?? fallbackViewImage(for: window.contentView)
        var sheetImage: CGImage?
        if let sheet = window.attachedSheet {
            if let captured = runScreenCapture(windowNumber: sheet.windowNumber, to: tempSheet) ? loadCGImage(at: tempSheet) : nil,
               baseImage == nil || captured.width != baseImage?.width || captured.height != baseImage?.height {
                sheetImage = captured
            } else {
                sheetImage = fallbackViewImage(for: sheet.contentView)
            }
        }
        let pdfDoc = model.activePDFURL.flatMap { PDFDocument(url: $0) }
        if let baseImage {
            writeOpaqueRGBCanvas(
                baseImage: baseImage,
                sheetImage: sheetImage,
                pdfDoc: pdfDoc,
                isDark: isDark,
                to: outURL
            )
        }

        _ = model
        fflush(stdout)
        Darwin.exit(0)
    }

    private static func bottomNormalWindowNumber() -> Int {
        guard let infoList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return 0 }
        let normalWindows = infoList.filter { ($0[kCGWindowLayer as String] as? Int) == 0 }
        return (normalWindows.last?[kCGWindowNumber as String] as? Int) ?? 0
    }

    private static func runScreenCapture(windowNumber: Int, to url: URL) -> Bool {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        proc.arguments = ["-x", "-o", "-l", String(windowNumber), url.path]
        do {
            try proc.run()
            proc.waitUntilExit()
            return proc.terminationStatus == 0
        } catch {
            return false
        }
    }

    private static func fallbackViewImage(for view: NSView?) -> CGImage? {
        guard let view, view.bounds.width > 10, view.bounds.height > 10,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep.cgImage
    }

    private static func loadCGImage(at url: URL) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    private static func writeOpaqueRGBCanvas(
        baseImage: CGImage,
        sheetImage: CGImage?,
        pdfDoc: PDFDocument?,
        isDark: Bool,
        to outURL: URL
    ) {
        let targetWidth = 2880
        let targetHeight = 1800
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: targetWidth,
            height: targetHeight,
            bitsPerComponent: 8,
            bytesPerRow: targetWidth * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return }

        if isDark {
            ctx.setFillColor(red: 0.078, green: 0.071, blue: 0.063, alpha: 1.0)
        } else {
            ctx.setFillColor(red: 0.980, green: 0.973, blue: 0.953, alpha: 1.0)
        }
        ctx.fill(CGRect(x: 0, y: 0, width: targetWidth, height: targetHeight))
        ctx.interpolationQuality = .high
        ctx.draw(baseImage, in: CGRect(x: 0, y: 0, width: targetWidth, height: targetHeight))

        if let sheetImage {
            ctx.setFillColor(red: 0, green: 0, blue: 0, alpha: isDark ? 0.48 : 0.28)
            ctx.fill(CGRect(x: 0, y: 0, width: targetWidth, height: targetHeight))

            let sheetW = min(CGFloat(sheetImage.width), CGFloat(targetWidth) * 0.84)
            let scale = sheetW / max(CGFloat(sheetImage.width), 1)
            let sheetH = min(CGFloat(sheetImage.height) * scale, CGFloat(targetHeight) * 0.86)
            let originX = (CGFloat(targetWidth) - sheetW) / 2.0
            let originY = (CGFloat(targetHeight) - sheetH) / 2.0

            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 42, color: CGColor(gray: 0, alpha: 0.42))
            ctx.draw(sheetImage, in: CGRect(x: originX, y: originY, width: sheetW, height: sheetH))
            ctx.restoreGState()

            if let pdfPage = pdfDoc?.page(at: 0) {
                let mediaBox = pdfPage.bounds(for: .mediaBox)
                let contentH = sheetH - 120
                let pageScale = min((sheetW - 96) / max(mediaBox.width, 1), contentH / max(mediaBox.height, 1))
                let drawW = mediaBox.width * pageScale
                let drawH = mediaBox.height * pageScale
                let drawX = originX + (sheetW - drawW) / 2.0
                let drawY = originY + 28 + max(0, (contentH - drawH) / 2.0)
                ctx.saveGState()
                ctx.translateBy(x: drawX, y: drawY)
                ctx.scaleBy(x: pageScale, y: pageScale)
                pdfPage.draw(with: .mediaBox, to: ctx)
                ctx.restoreGState()
            }
        }

        guard let finalImage = ctx.makeImage(),
              let dest = CGImageDestinationCreateWithURL(
                  outURL as CFURL,
                  UTType.png.identifier as CFString,
                  1,
                  nil
              ) else { return }
        CGImageDestinationAddImage(dest, finalImage, nil)
        CGImageDestinationFinalize(dest)
    }
}
#endif
