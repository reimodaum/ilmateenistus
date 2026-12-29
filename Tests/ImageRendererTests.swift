import CoreGraphics
import Testing
@testable import Ilmateenistus

@Suite("ImageRenderer")
struct ImageRendererTests {
    private let frameSize = CGSize(width: 4, height: 3)

    @Test func cropsFrameAtOffset() throws {
        let sprite = try #require(Self.sprite(width: 4, frameHeight: 3, frames: 30))

        let frame = try #require(ImageRenderer.crop(sprite: sprite, offset: 29, frameSize: frameSize))

        #expect(frame.width == 4)
        #expect(frame.height == 3)
    }

    @Test(arguments: [-1, 30])
    func rejectsOffsetsOutsideSprite(offset: Int) throws {
        let sprite = try #require(Self.sprite(width: 4, frameHeight: 3, frames: 30))

        #expect(ImageRenderer.crop(sprite: sprite, offset: offset, frameSize: frameSize) == nil)
    }

    @Test func compositesOnCanvasSize() throws {
        let underlay = try #require(Self.sprite(width: 8, frameHeight: 6, frames: 1))
        let layer = try #require(Self.sprite(width: 4, frameHeight: 3, frames: 1))

        let composite = try #require(
            ImageRenderer.composite(canvas: CGSize(width: 7, height: 5), underlay: underlay, layers: [layer], overlay: nil)
        )

        #expect(composite.width == 7)
        #expect(composite.height == 5)
    }

    private static func sprite(width: Int, frameHeight: Int, frames: Int) -> CGImage? {
        let context = CGContext(
            data: nil,
            width: width,
            height: frameHeight * frames,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
        return context?.makeImage()
    }
}
