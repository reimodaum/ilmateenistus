import Foundation

enum PrecipitationLayer: String, CaseIterable, Identifiable, Sendable {
    case intensity = "sadufaas"
    case accumulated = "sadutext"

    var id: String { rawValue }

    var label: LocalizedStringResource {
        switch self {
        case .intensity: "Intensity mm/h"
        case .accumulated: "Accumulated mm"
        }
    }

    /// The website only provides Estonian legend titles and legend images with Estonian labels.
    var legendTitle: LocalizedStringResource {
        switch self {
        case .intensity: "Precipitation by type, mm/h (VIHM rain · LÖRTS sleet · LUMI snow)"
        case .accumulated: "Accumulated precipitation, mm"
        }
    }
}

struct ForecastConfig: Equatable, Sendable {
    let startTime: Date
    let step: TimeInterval
    let count: Int
    let legends: [String: Legend]
    let layers: [String: Layer]

    var endTime: Date { date(for: count - 1) }

    var frameSize: CGSize {
        PrecipitationLayer.allCases.lazy
            .compactMap { layers[$0.rawValue] }
            .map { CGSize(width: $0.image.width, height: $0.image.height) }
            .first ?? CGSize(width: 700, height: 597)
    }

    var modelRunTime: Date? {
        PrecipitationLayer.allCases.lazy
            .compactMap { self.layers[$0.rawValue]?.images.first }
            .compactMap(Self.modelRunTime(fromSpriteURL:))
            .first
    }

    func date(for hourIndex: Int) -> Date {
        startTime.addingTimeInterval(TimeInterval(hourIndex) * step)
    }

    func hourIndex(closestTo date: Date) -> Int {
        let raw = (date.timeIntervalSince(startTime) / step).rounded()
        return Int(min(max(raw, 0), Double(count - 1)))
    }

    /// Like `hourIndex(closestTo:)`, but nil when the date lies outside the forecast range.
    func hourIndex(containing date: Date) -> Int? {
        let halfStep = step / 2
        guard date >= startTime.addingTimeInterval(-halfStep), date < endTime.addingTimeInterval(halfStep) else {
            return nil
        }
        return hourIndex(closestTo: date)
    }

    /// Hour indices that fall on local midnight, excluding the first hour.
    func dayStartIndices(in timeZone: TimeZone = .tallinn) -> [Int] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return (1..<max(count, 1)).filter { calendar.component(.hour, from: date(for: $0)) == 0 }
    }

    func clamped(_ hourIndex: Int) -> Int {
        min(max(hourIndex, 0), count - 1)
    }

    func orderedLayerCodes(_ selection: Set<PrecipitationLayer>) -> [String] {
        selection
            .compactMap { selected in layers[selected.rawValue].map { (code: selected.rawValue, zIndex: $0.zIndex) } }
            .sorted { ($0.zIndex, $0.code) < ($1.zIndex, $1.code) }
            .map(\.code)
    }

    func frame(for layerCode: String, hourIndex: Int) -> Frame? {
        guard let layer = layers[layerCode],
              layer.images.indices.contains(hourIndex),
              layer.imagesOffset.indices.contains(hourIndex) else { return nil }
        return Frame(
            spriteURL: layer.images[hourIndex],
            offset: layer.imagesOffset[hourIndex],
            frameSize: CGSize(width: layer.image.width, height: layer.image.height)
        )
    }

    /// Groups consecutive hours that are cut from the same set of sprite sheets,
    /// so each sprite only has to be decoded once per group.
    func spriteGroups(layerCodes: [String]) -> [[Int]] {
        var groups: [[Int]] = []
        var previousKey: [URL]?
        for hour in 0..<count {
            let key = layerCodes.compactMap { frame(for: $0, hourIndex: hour)?.spriteURL }
            if key == previousKey {
                groups[groups.count - 1].append(hour)
            } else {
                groups.append([hour])
                previousKey = key
            }
        }
        return groups
    }

    static func modelRunTime(fromSpriteURL url: URL) -> Date? {
        guard let match = url.lastPathComponent.firstMatch(of: /(\d{8})-(\d{2})\.png$/) else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .gmt
        formatter.dateFormat = "yyyyMMddHH"
        return formatter.date(from: "\(match.1)\(match.2)")
    }
}

struct Legend: Decodable, Equatable, Sendable {
    let image: URL
    let title: String
    let code: String
}

struct Layer: Decodable, Equatable, Sendable {
    let images: [URL]
    let imagesOffset: [Int]
    let image: LayerImageDimensions
    let zIndex: Int

    private enum CodingKeys: String, CodingKey {
        case images, index, image
        case imagesOffset = "images_offset"
    }

    init(images: [URL], imagesOffset: [Int], image: LayerImageDimensions, zIndex: Int) {
        self.images = images
        self.imagesOffset = imagesOffset
        self.image = image
        self.zIndex = zIndex
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        images = try container.decode([URL].self, forKey: .images)
        imagesOffset = try container.decode([Int].self, forKey: .imagesOffset)
        image = try container.decode(LayerImageDimensions.self, forKey: .image)
        if let number = try? container.decode(Int.self, forKey: .index) {
            zIndex = number
        } else {
            zIndex = (try? container.decode(String.self, forKey: .index)).flatMap { Int($0) } ?? 0
        }
    }
}

struct LayerImageDimensions: Decodable, Equatable, Sendable {
    let width: Int
    let height: Int
}

struct Frame: Equatable, Sendable {
    let spriteURL: URL
    let offset: Int
    let frameSize: CGSize
}

extension TimeZone {
    static let tallinn = TimeZone(identifier: "Europe/Tallinn")!
}
