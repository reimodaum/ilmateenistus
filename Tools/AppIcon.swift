// Renders the app icon variants into Sources/Assets.xcassets/AppIcon.appiconset.
// Usage: swift Tools/AppIcon.swift
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let size = 1024.0
let outputDirectory = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .deletingLastPathComponent()
    .appending(path: "Sources/Assets.xcassets/AppIcon.appiconset")

enum Variant: String, CaseIterable {
    case light = "AppIcon"
    case dark = "AppIcon-Dark"
    case tinted = "AppIcon-Tinted"
}

func color(_ hex: UInt32, alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

func gray(_ white: CGFloat, alpha: CGFloat = 1) -> CGColor {
    CGColor(gray: white, alpha: alpha)
}

/// Classic cloud: the side circles form the rounded bottom corners, the base fills the flat bottom.
func cloudPath() -> CGPath {
    let bottom = 630.0
    let left = (center: CGPoint(x: 330, y: bottom - 125), radius: 125.0)
    let right = (center: CGPoint(x: 694, y: bottom - 135), radius: 135.0)
    let path = CGMutablePath()
    path.addEllipse(in: CGRect(x: 512 - 175, y: 250, width: 350, height: 350))
    for circle in [left, right] {
        path.addEllipse(in: CGRect(
            x: circle.center.x - circle.radius,
            y: circle.center.y - circle.radius,
            width: circle.radius * 2,
            height: circle.radius * 2
        ))
    }
    path.addRect(CGRect(x: left.center.x, y: 450, width: right.center.x - left.center.x, height: bottom - 450))
    return path
}

/// Teardrop with its tip pointing up; `center` is the centre of the round part.
func dropPath(center: CGPoint, radius: CGFloat) -> CGPath {
    let tipDistance = radius * 2.3
    let tip = CGPoint(x: center.x, y: center.y - tipDistance)
    let tangentAngle = acos(radius / tipDistance)
    let upAngle = -CGFloat.pi / 2
    let path = CGMutablePath()
    path.move(to: tip)
    let right = CGPoint(
        x: center.x + radius * cos(upAngle + tangentAngle),
        y: center.y + radius * sin(upAngle + tangentAngle)
    )
    path.addQuadCurve(to: right, control: CGPoint(x: center.x + radius * 0.35, y: center.y - radius * 1.35))
    path.addArc(center: center, radius: radius, startAngle: upAngle + tangentAngle, endAngle: upAngle - tangentAngle + 2 * .pi, clockwise: false)
    path.addQuadCurve(to: tip, control: CGPoint(x: center.x - radius * 0.35, y: center.y - radius * 1.35))
    path.closeSubpath()
    return path
}

struct Drop {
    let center: CGPoint
    let radius: CGFloat
    let top: CGColor
    let bottom: CGColor
}

func drops(for variant: Variant) -> [Drop] {
    let positions = [(CGPoint(x: 362, y: 800), 52.0), (CGPoint(x: 512, y: 870), 58.0), (CGPoint(x: 662, y: 800), 52.0)]
    let colors: [(CGColor, CGColor)] = switch variant {
    case .light, .dark:
        // Legend colours from ilmateenistus.ee: VIHM (rain), LÖRTS (sleet), LUMI (snow).
        [(color(0x7DD68A), color(0x2E9E4A)), (color(0xFF8A6B), color(0xD8402B)), (color(0x9FD2FF), color(0x3F8FE0))]
    case .tinted:
        [(gray(0.85), gray(0.65)), (gray(1), gray(0.8)), (gray(0.85), gray(0.65))]
    }
    return zip(positions, colors).map { position, color in
        Drop(center: position.0, radius: position.1, top: color.0, bottom: color.1)
    }
}

func fillGradient(_ context: CGContext, path: CGPath, top: CGColor, bottom: CGColor) {
    let box = path.boundingBox
    context.saveGState()
    context.addPath(path)
    context.clip()
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [top, bottom] as CFArray, locations: [0, 1])!
    context.drawLinearGradient(gradient, start: CGPoint(x: box.midX, y: box.minY), end: CGPoint(x: box.midX, y: box.maxY), options: [])
    context.restoreGState()
}

func drawBackground(_ context: CGContext, variant: Variant) {
    let bounds = CGRect(x: 0, y: 0, width: size, height: size)
    switch variant {
    case .light:
        fillGradient(context, path: CGPath(rect: bounds, transform: nil), top: color(0x2F86E8), bottom: color(0x0A3B7A))
        // Soft light from the top left.
        let glow = CGGradient(
            colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
            colors: [gray(1, alpha: 0.22), gray(1, alpha: 0)] as CFArray,
            locations: [0, 1]
        )!
        context.drawRadialGradient(glow, startCenter: CGPoint(x: 260, y: 160), startRadius: 0, endCenter: CGPoint(x: 260, y: 160), endRadius: 720, options: [])
    case .dark:
        fillGradient(context, path: CGPath(rect: bounds, transform: nil), top: color(0x1A2A44), bottom: color(0x070B14))
    case .tinted:
        fillGradient(context, path: CGPath(rect: bounds, transform: nil), top: gray(0.12), bottom: gray(0))
    }
}

func render(_ variant: Variant) throws {
    let context = CGContext(
        data: nil,
        width: Int(size),
        height: Int(size),
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    )!
    // Top-left origin, like UIKit.
    context.translateBy(x: 0, y: size)
    context.scaleBy(x: 1, y: -1)

    drawBackground(context, variant: variant)

    let cloud = cloudPath()
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: 18), blur: 40, color: gray(0, alpha: 0.28))
    context.addPath(cloud)
    context.setFillColor(gray(1))
    context.fillPath()
    context.restoreGState()
    let (cloudTop, cloudBottom) = switch variant {
    case .light: (gray(1), color(0xDCE8F7))
    case .dark: (color(0xF2F5FA), color(0xB9C6D9))
    case .tinted: (gray(1), gray(0.82))
    }
    fillGradient(context, path: cloud, top: cloudTop, bottom: cloudBottom)

    for drop in drops(for: variant) {
        let path = dropPath(center: drop.center, radius: drop.radius)
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: 10), blur: 20, color: gray(0, alpha: 0.25))
        context.addPath(path)
        context.setFillColor(drop.bottom)
        context.fillPath()
        context.restoreGState()
        fillGradient(context, path: path, top: drop.top, bottom: drop.bottom)
        // Highlight
        let highlight = CGPath(
            ellipseIn: CGRect(x: drop.center.x - drop.radius * 0.55, y: drop.center.y - drop.radius * 0.6, width: drop.radius * 0.38, height: drop.radius * 0.55),
            transform: nil
        )
        context.addPath(highlight)
        context.setFillColor(gray(1, alpha: 0.45))
        context.fillPath()
    }

    let image = context.makeImage()!
    let url = outputDirectory.appending(path: "\(variant.rawValue).png")
    let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
    print("Wrote \(url.path)")
}

try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
for variant in Variant.allCases {
    try render(variant)
}
