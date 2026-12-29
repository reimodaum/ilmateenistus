import Foundation

enum ForecastError: LocalizedError, Equatable, Sendable {
    case network(String)
    case badResponse(statusCode: Int)
    case parseFailure(String)

    var errorDescription: String? {
        switch self {
        case .network(let message): String(localized: "Network error: \(message)")
        case .badResponse(let statusCode): String(localized: "ilmateenistus.ee responded with HTTP \(statusCode)")
        case .parseFailure(let reason): String(localized: "Could not read the forecast page: \(reason)")
        }
    }

    var isParseFailure: Bool {
        if case .parseFailure = self { true } else { false }
    }
}

enum ForecastPageParser {
    static func parse(html: String, region: String = "est") throws(ForecastError) -> ForecastConfig {
        let slider = try sliderAttributes(html: html)
        let block = try configBlock(html: html, region: region)

        let legends: LossyDictionary<Legend>
        let layers: LossyDictionary<Layer>
        do {
            legends = try JSONDecoder().decode(LossyDictionary<Legend>.self, from: Data(try jsonObject(named: "legends", in: block).utf8))
            layers = try JSONDecoder().decode(LossyDictionary<Layer>.self, from: Data(try jsonObject(named: "layers", in: block).utf8))
        } catch let error as ForecastError {
            throw error
        } catch {
            throw .parseFailure("Invalid config JSON (\(error.localizedDescription))")
        }

        for layer in PrecipitationLayer.allCases {
            guard let decoded = layers.values[layer.rawValue] else {
                throw .parseFailure("Layer \(layer.rawValue) missing")
            }
            guard decoded.images.count >= slider.count, decoded.imagesOffset.count >= slider.count else {
                throw .parseFailure("Layer \(layer.rawValue) has fewer frames than the slider")
            }
        }

        return ForecastConfig(
            startTime: Date(timeIntervalSince1970: slider.start),
            step: slider.step,
            count: slider.count,
            legends: legends.values,
            layers: layers.values
        )
    }

    private static func sliderAttributes(html: String) throws(ForecastError) -> (start: TimeInterval, step: TimeInterval, count: Int) {
        guard let tag = html.firstMatch(of: /<div[^>]*id="hirlam_slider"[^>]*>/)?.output else {
            throw .parseFailure("Slider element not found")
        }
        func attribute(_ name: String) -> Double? {
            guard let regex = try? Regex(#"data-\#(name)="(-?\d+)""#),
                  let match = tag.firstMatch(of: regex),
                  let value = match.output[1].substring else { return nil }
            return Double(value)
        }
        guard let start = attribute("start"),
              let step = attribute("step"), step > 0,
              let count = attribute("count"), count > 0 else {
            throw .parseFailure("Invalid slider attributes")
        }
        return (start, step, Int(count))
    }

    private static func configBlock(html: String, region: String) throws(ForecastError) -> Substring {
        let marker = #"window.hirlam_layers["\#(region)"]"#
        guard let start = html.range(of: marker)?.upperBound else {
            throw .parseFailure("Config marker not found")
        }
        let end = html.range(of: "</script>", range: start..<html.endIndex)?.lowerBound ?? html.endIndex
        return html[start..<end]
    }

    private static func jsonObject(named key: String, in block: Substring) throws(ForecastError) -> String {
        guard let regex = try? Regex(#"['"]\#(key)['"]\s*:\s*\{"#),
              let match = block.firstMatch(of: regex) else {
            throw .parseFailure("Key \(key) not found")
        }
        let open = block.index(before: match.range.upperBound)
        var depth = 0
        var inString = false
        var index = open
        while index < block.endIndex {
            let character = block[index]
            if inString {
                if character == "\\" {
                    block.formIndex(after: &index)
                } else if character == "\"" {
                    inString = false
                }
            } else if character == "\"" {
                inString = true
            } else if character == "{" {
                depth += 1
            } else if character == "}" {
                depth -= 1
                if depth == 0 {
                    return String(block[open...index])
                }
            }
            block.formIndex(after: &index)
        }
        throw .parseFailure("Unbalanced braces in \(key)")
    }
}

/// Decodes a JSON object while skipping entries that don't match the expected shape,
/// so one unexpected layer on the page doesn't break the whole forecast.
private struct LossyDictionary<Value: Decodable>: Decodable {
    let values: [String: Value]

    private struct Key: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        var values: [String: Value] = [:]
        for key in container.allKeys {
            if let value = try? container.decode(Value.self, forKey: key) {
                values[key.stringValue] = value
            }
        }
        self.values = values
    }
}
