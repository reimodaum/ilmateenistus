import ImageIO
import UIKit

enum ImageLoadError: LocalizedError {
    case invalidImage(URL)
    case badResponse(URL, statusCode: Int)

    var errorDescription: String? {
        switch self {
        case .invalidImage(let url): String(localized: "Invalid image: \(url.lastPathComponent)")
        case .badResponse(let url, let statusCode): String(localized: "HTTP \(statusCode) for \(url.lastPathComponent)")
        }
    }
}

actor ImageLoader {
    static let shared = ImageLoader()

    private let encodedCache: NSCache<NSURL, NSData> = {
        let cache = NSCache<NSURL, NSData>()
        cache.totalCostLimit = 32 * 1024 * 1024
        return cache
    }()
    private let decodedCache = NSCache<NSURL, CGImageBox>()
    private var inFlight: [URL: Task<Data, any Error>] = [:]

    /// Returns a decoded image and keeps it in memory. Use only for small, frequently drawn images.
    func cgImage(from url: URL) async throws -> CGImage {
        if let cached = decodedCache.object(forKey: url as NSURL) {
            return cached.image
        }
        let image = try Self.decode(try await data(from: url), url: url)
        decodedCache.setObject(CGImageBox(image), forKey: url as NSURL)
        return image
    }

    func uiImage(from url: URL) async throws -> UIImage {
        UIImage(cgImage: try await cgImage(from: url))
    }

    func data(from url: URL) async throws -> Data {
        if let cached = encodedCache.object(forKey: url as NSURL) {
            return cached as Data
        }
        if let task = inFlight[url] {
            return try await task.value
        }
        let task = Task<Data, any Error> {
            if let entry = await DiskCache.images.entry(for: url) {
                return entry.data
            }
            let (data, response) = try await URLSession.shared.data(from: url)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw ImageLoadError.badResponse(url, statusCode: http.statusCode)
            }
            await DiskCache.images.set(data, for: url)
            return data
        }
        inFlight[url] = task
        defer { inFlight[url] = nil }
        let data = try await task.value
        encodedCache.setObject(data as NSData, forKey: url as NSURL, cost: data.count)
        return data
    }

    func prefetch(urls: some Sequence<URL>) async {
        await withTaskGroup(of: Void.self) { group in
            for url in Set(urls) {
                group.addTask { _ = try? await self.data(from: url) }
            }
        }
    }

    nonisolated static func decode(_ data: Data, url: URL) throws -> CGImage {
        let options = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, options) else {
            throw ImageLoadError.invalidImage(url)
        }
        return image
    }
}

private final class CGImageBox {
    let image: CGImage
    init(_ image: CGImage) { self.image = image }
}
