import UIKit

enum BaseMap {
    static let assetBase = URL(string: "https://looduspildid.envir.ee/rp-kemit-ilm04/EE-model/legend/")!
    static let underlay = assetBase.appending(path: "EE-aluskaart_WEB.png")
    static let overlay = assetBase.appending(path: "EE-aluskaart.png")
}

/// Renders and caches composited map frames.
///
/// Frames are rendered per sprite group (hours cut from the same sprite sheets), so a sprite
/// (~50 MB decoded) is decoded once, used for all its frames and released right after.
actor FrameCache {
    static let shared = FrameCache()

    private let frames: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 200 * 1024 * 1024
        return cache
    }()
    private var groupTasks: [String: Task<[Int: UIImage], any Error>] = [:]
    private var generation = 0

    func frame(config: ForecastConfig, layerCodes: [String], hourIndex: Int) async throws -> UIImage {
        if let cached = frames.object(forKey: cacheKey(layerCodes, hourIndex)) {
            return cached
        }
        let group = layerCodes.isEmpty
            ? [hourIndex]
            : config.spriteGroups(layerCodes: layerCodes).first { $0.contains(hourIndex) } ?? [hourIndex]
        let rendered = try await render(group: group, config: config, layerCodes: layerCodes)
        guard let image = rendered[hourIndex] else {
            throw ImageLoadError.invalidImage(BaseMap.underlay)
        }
        return image
    }

    func prewarm(config: ForecastConfig, layerCodes: [String], startingAt hourIndex: Int) async {
        guard !layerCodes.isEmpty else { return }
        let groups = config.spriteGroups(layerCodes: layerCodes)
        let start = groups.firstIndex { $0.contains(hourIndex) } ?? 0
        for group in groups[start...] + groups[..<start] {
            if Task.isCancelled { return }
            let isCached = group.allSatisfy { frames.object(forKey: cacheKey(layerCodes, $0)) != nil }
            if !isCached {
                _ = try? await render(group: group, config: config, layerCodes: layerCodes)
            }
        }
    }

    func clear() {
        generation += 1
        groupTasks.removeAll()
        frames.removeAllObjects()
    }

    private func render(group: [Int], config: ForecastConfig, layerCodes: [String]) async throws -> [Int: UIImage] {
        let generation = generation
        let taskKey = "\(generation)|\(cacheKey(layerCodes, group[0]))"
        if let task = groupTasks[taskKey] {
            return try await task.value
        }
        let task = Task.detached(priority: .userInitiated) {
            try await Self.renderGroup(hours: group, config: config, layerCodes: layerCodes)
        }
        groupTasks[taskKey] = task
        defer { groupTasks[taskKey] = nil }

        let images = try await task.value
        if generation == self.generation {
            for (hour, image) in images {
                frames.setObject(image, forKey: cacheKey(layerCodes, hour), cost: Self.cost(of: image))
            }
        }
        return images
    }

    private static func renderGroup(hours: [Int], config: ForecastConfig, layerCodes: [String]) async throws -> [Int: UIImage] {
        async let underlayImage = ImageLoader.shared.cgImage(from: BaseMap.underlay)
        async let overlayImage = ImageLoader.shared.cgImage(from: BaseMap.overlay)

        var sprites: [URL: CGImage] = [:]
        for code in layerCodes {
            guard let url = config.frame(for: code, hourIndex: hours[0])?.spriteURL, sprites[url] == nil else { continue }
            sprites[url] = try ImageLoader.decode(try await ImageLoader.shared.data(from: url), url: url)
        }
        let underlay = try await underlayImage
        let overlay = try? await overlayImage

        var result: [Int: UIImage] = [:]
        for hour in hours {
            let layers = try layerCodes.compactMap { code -> CGImage? in
                guard let frame = config.frame(for: code, hourIndex: hour) else { return nil }
                guard let sprite = sprites[frame.spriteURL],
                      let cropped = ImageRenderer.crop(sprite: sprite, offset: frame.offset, frameSize: frame.frameSize) else {
                    throw ImageLoadError.invalidImage(frame.spriteURL)
                }
                return cropped
            }
            guard let composite = ImageRenderer.composite(
                canvas: config.frameSize,
                underlay: underlay,
                layers: layers,
                overlay: overlay
            ) else {
                throw ImageLoadError.invalidImage(BaseMap.underlay)
            }
            result[hour] = UIImage(cgImage: composite)
        }
        return result
    }

    private static func cost(of image: UIImage) -> Int {
        image.cgImage.map { $0.bytesPerRow * $0.height } ?? 0
    }

    private func cacheKey(_ layerCodes: [String], _ hourIndex: Int) -> NSString {
        layerCodes.isEmpty ? "base" : "\(layerCodes.joined(separator: ","))|\(hourIndex)" as NSString
    }
}
