import Observation
import UIKit

@MainActor
@Observable
final class ForecastViewModel {
    enum Notice: Equatable {
        case showingCachedForecast(ForecastError)
        case failed(ForecastError)
        case renderFailed(String)
    }

    private(set) var config: ForecastConfig?
    private(set) var fetchedAt: Date?
    private(set) var mapImage: UIImage?
    private(set) var isLoading = false
    private(set) var isPlaying = false
    private(set) var notice: Notice?
    private(set) var activeLayers = Set(PrecipitationLayer.allCases)

    var hourIndex = 0 {
        didSet {
            if hourIndex != oldValue { renderCurrentFrame() }
        }
    }

    private static let refreshInterval: TimeInterval = 30 * 60
    private static let playbackInterval: Duration = .milliseconds(350)

    private var renderTask: Task<Void, Never>?
    private var prewarmTask: Task<Void, Never>?
    private var playTask: Task<Void, Never>?

    var selectedDate: Date? { config?.date(for: hourIndex) }

    var isAtCurrentHour: Bool {
        config.map { $0.hourIndex(closestTo: .now) == hourIndex } ?? true
    }

    var currentHourIndex: Int? { config?.hourIndex(containing: .now) }

    var dayStartIndices: [Int] { config?.dayStartIndices() ?? [] }

    func jumpToNow() {
        guard let config else { return }
        stopPlayback()
        hourIndex = config.hourIndex(closestTo: .now)
    }

    /// Legends of all precipitation layers, so their space stays reserved when a layer is hidden.
    var legendSlots: [(layer: PrecipitationLayer, imageURL: URL, isActive: Bool)] {
        guard let config else { return [] }
        return config.orderedLayerCodes(Set(PrecipitationLayer.allCases)).compactMap { code in
            guard let layer = PrecipitationLayer(rawValue: code), let legend = config.legends[code] else { return nil }
            return (layer, legend.image, activeLayers.contains(layer))
        }
    }

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }

        do {
            let loaded = try await IlmateenistusService.shared.fetchForecast()
            notice = loaded.fallbackReason.map(Notice.showingCachedForecast)
            fetchedAt = loaded.fetchedAt
            apply(loaded.config)
        } catch {
            notice = .failed(error)
        }
    }

    func refreshIfStale() async {
        guard let fetchedAt else {
            await load()
            return
        }
        if Date().timeIntervalSince(fetchedAt) > Self.refreshInterval || notice != nil {
            await load()
        }
    }

    func toggle(_ layer: PrecipitationLayer) {
        if activeLayers.contains(layer) {
            activeLayers.remove(layer)
        } else {
            activeLayers.insert(layer)
        }
        Task {
            await FrameCache.shared.clear()
            renderCurrentFrame()
            startPrewarm()
        }
    }

    func step(by delta: Int) {
        guard let config else { return }
        stopPlayback()
        hourIndex = (hourIndex + delta + config.count) % config.count
    }

    func togglePlayback() {
        isPlaying ? stopPlayback() : startPlayback()
    }

    func stopPlayback() {
        playTask?.cancel()
        playTask = nil
        isPlaying = false
    }

    private func apply(_ newConfig: ForecastConfig) {
        guard newConfig != config else {
            if mapImage == nil { renderCurrentFrame() }
            return
        }
        let anchor = selectedDate ?? .now
        config = newConfig
        Task {
            await FrameCache.shared.clear()
            let newIndex = newConfig.hourIndex(closestTo: anchor)
            if newIndex == hourIndex {
                renderCurrentFrame()
            } else {
                hourIndex = newIndex
            }
            startPrewarm()
        }
    }

    private func renderCurrentFrame() {
        guard let config else { return }
        let hour = config.clamped(hourIndex)
        let layerCodes = config.orderedLayerCodes(activeLayers)
        renderTask?.cancel()
        renderTask = Task {
            do {
                let image = try await FrameCache.shared.frame(config: config, layerCodes: layerCodes, hourIndex: hour)
                guard !Task.isCancelled else { return }
                mapImage = image
                if case .renderFailed = notice { notice = nil }
            } catch {
                guard !Task.isCancelled else { return }
                notice = .renderFailed(error.localizedDescription)
            }
        }
    }

    private func startPrewarm() {
        guard let config else { return }
        let layerCodes = config.orderedLayerCodes(activeLayers)
        let hour = hourIndex
        prewarmTask?.cancel()
        prewarmTask = Task {
            await FrameCache.shared.prewarm(config: config, layerCodes: layerCodes, startingAt: hour)
        }
    }

    private func startPlayback() {
        guard config != nil else { return }
        isPlaying = true
        playTask = Task {
            while !Task.isCancelled, let config {
                let next = (config.clamped(hourIndex) + 1) % config.count
                let layerCodes = config.orderedLayerCodes(activeLayers)
                _ = try? await FrameCache.shared.frame(config: config, layerCodes: layerCodes, hourIndex: next)
                try? await Task.sleep(for: Self.playbackInterval)
                guard !Task.isCancelled, self.config == config else { continue }
                hourIndex = next
            }
        }
    }
}
