import CoreGraphics

enum ImageRenderer {
    /// Cuts one frame out of a vertical sprite sheet.
    static func crop(sprite: CGImage, offset: Int, frameSize: CGSize) -> CGImage? {
        let height = Int(frameSize.height)
        let rect = CGRect(x: 0, y: offset * height, width: sprite.width, height: height)
        guard offset >= 0, Int(rect.maxY) <= sprite.height else { return nil }
        return sprite.cropping(to: rect)
    }

    /// Stacks the images like the website does: every image is stretched to the full canvas,
    /// drawn bottom to top (underlay, forecast layers by z-index, country outline).
    static func composite(canvas: CGSize, underlay: CGImage, layers: [CGImage], overlay: CGImage?) -> CGImage? {
        guard let context = CGContext(
            data: nil,
            width: Int(canvas.width),
            height: Int(canvas.height),
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }

        let bounds = CGRect(origin: .zero, size: canvas)
        context.interpolationQuality = .high
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(bounds)
        context.draw(underlay, in: bounds)
        for layer in layers {
            context.draw(layer, in: bounds)
        }
        if let overlay {
            context.draw(overlay, in: bounds)
        }
        return context.makeImage()
    }
}
