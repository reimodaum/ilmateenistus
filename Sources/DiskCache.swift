import CryptoKit
import Foundation

actor DiskCache {
    static let images = DiskCache(name: "images", maxAge: 48 * 3600)
    static let pages = DiskCache(name: "pages", maxAge: nil)

    struct Entry: Sendable {
        let data: Data
        let storedAt: Date
    }

    private let fileManager = FileManager.default
    private let directory: URL
    private let maxAge: TimeInterval?

    init(name: String, maxAge: TimeInterval?) {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        directory = caches.appending(path: "com.daum.ilmateenistus.\(name)", directoryHint: .isDirectory)
        self.maxAge = maxAge
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    func entry(for url: URL) -> Entry? {
        let file = path(for: url)
        guard let modified = (try? fileManager.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date else {
            return nil
        }
        if let maxAge, Date().timeIntervalSince(modified) > maxAge {
            try? fileManager.removeItem(at: file)
            return nil
        }
        return (try? Data(contentsOf: file)).map { Entry(data: $0, storedAt: modified) }
    }

    func set(_ data: Data, for url: URL) {
        try? data.write(to: path(for: url), options: .atomic)
    }

    func pruneExpired() {
        guard let maxAge,
              let files = try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey]) else {
            return
        }
        let threshold = Date().addingTimeInterval(-maxAge)
        for file in files {
            let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            if let modified, modified < threshold {
                try? fileManager.removeItem(at: file)
            }
        }
    }

    private func path(for url: URL) -> URL {
        let hash = SHA256.hash(data: Data(url.absoluteString.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
        return directory.appending(path: hash)
    }
}
