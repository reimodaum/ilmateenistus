import Foundation

struct LoadedForecast: Sendable {
    let config: ForecastConfig
    let fetchedAt: Date
    /// Set when the live page could not be used and the last cached page was shown instead.
    let fallbackReason: ForecastError?
}

actor IlmateenistusService {
    static let shared = IlmateenistusService()
    static let pageURL = URL(string: "https://www.ilmateenistus.ee/ilm/prognoosid/mudelprognoosid/eesti/")!

    func fetchForecast() async throws(ForecastError) -> LoadedForecast {
        do {
            let html = try await downloadPage()
            let config = try ForecastPageParser.parse(html: html)
            await DiskCache.pages.set(Data(html.utf8), for: Self.pageURL)
            return LoadedForecast(config: config, fetchedAt: .now, fallbackReason: nil)
        } catch {
            guard let cached = await cachedForecast(fallbackReason: error) else { throw error }
            return cached
        }
    }

    private func downloadPage() async throws(ForecastError) -> String {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(from: Self.pageURL)
        } catch {
            throw .network(error.localizedDescription)
        }
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw .badResponse(statusCode: http.statusCode)
        }
        guard let html = String(data: data, encoding: .utf8) else {
            throw .parseFailure("HTML is not UTF-8")
        }
        return html
    }

    private func cachedForecast(fallbackReason: ForecastError) async -> LoadedForecast? {
        guard let entry = await DiskCache.pages.entry(for: Self.pageURL),
              let html = String(data: entry.data, encoding: .utf8),
              let config = try? ForecastPageParser.parse(html: html) else { return nil }
        return LoadedForecast(config: config, fetchedAt: entry.storedAt, fallbackReason: fallbackReason)
    }
}
