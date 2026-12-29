import Foundation
import Testing
@testable import Ilmateenistus

@Suite("ForecastPageParser")
struct ForecastPageParserTests {
    @Test func parsesSliderAndPrecipitationLayers() throws {
        let config = try ForecastPageParser.parse(html: try Fixture.html())

        #expect(config.startTime == Date(timeIntervalSince1970: 1_798_506_000))
        #expect(config.step == 3600)
        #expect(config.count == 90)
        #expect(config.frameSize == CGSize(width: 700, height: 597))

        let intensity = try #require(config.layers["sadufaas"])
        #expect(intensity.images.count == 90)
        #expect(intensity.imagesOffset.prefix(3) == [0, 1, 2])
        #expect(intensity.zIndex == 90)
        #expect(config.layers["sadutext"]?.zIndex == 91)
        #expect(config.legends["sadufaas"]?.title == "Sademed eri faasides mm/h")
        #expect(config.legends["sadufaas"]?.image.absoluteString
            == "https://looduspildid.envir.ee/rp-kemit-ilm04/EE-model/legend/EE-sadufaascolorbar_sep_legend_ET_WEB.png")
    }

    @Test func skipsMalformedLayers() throws {
        let config = try ForecastPageParser.parse(html: try Fixture.html())

        #expect(config.layers["broken"] == nil)
        #expect(config.layers["temp2mv2"]?.zIndex == -1)
    }

    @Test func acceptsSliderAttributesInAnyOrder() throws {
        let html = try Fixture.html().replacingOccurrences(
            of: #"data-start="1798506000" data-step="3600" data-count="90""#,
            with: #"data-count="90" data-step="3600" data-start="1798506000""#
        )

        let config = try ForecastPageParser.parse(html: html)

        #expect(config.count == 90)
        #expect(config.step == 3600)
    }

    @Test func failsWhenConfigMarkerIsMissing() throws {
        let html = try Fixture.html().replacingOccurrences(of: #"window.hirlam_layers["est"]"#, with: "window.other")

        #expect(throws: ForecastError.parseFailure("Config marker not found")) {
            try ForecastPageParser.parse(html: html)
        }
    }

    @Test func failsWhenPrecipitationLayerIsMissing() throws {
        let html = try Fixture.html().replacingOccurrences(of: #""sadutext":{"#, with: #""renamed":{"#)

        #expect(throws: ForecastError.parseFailure("Layer sadutext missing")) {
            try ForecastPageParser.parse(html: html)
        }
    }

    @Test func failsWhenSliderIsMissing() throws {
        let html = try Fixture.html().replacingOccurrences(of: "hirlam_slider", with: "other_slider")

        #expect(throws: ForecastError.parseFailure("Slider element not found")) {
            try ForecastPageParser.parse(html: html)
        }
    }
}

@Suite("ForecastConfig")
struct ForecastConfigTests {
    @Test func mapsHourIndexToDate() throws {
        let config = try ForecastPageParser.parse(html: try Fixture.html())

        #expect(config.date(for: 0) == config.startTime)
        #expect(config.date(for: 5) == config.startTime.addingTimeInterval(5 * 3600))
        #expect(config.endTime == config.startTime.addingTimeInterval(89 * 3600))
    }

    @Test(arguments: [
        (-7_200, 0),
        (0, 0),
        (1_700, 0),
        (1_900, 1),
        (10 * 3600, 10),
        (500 * 3600, 89),
    ] as [(TimeInterval, Int)])
    func findsClosestHourIndex(offset: TimeInterval, expected: Int) throws {
        let config = try ForecastPageParser.parse(html: try Fixture.html())

        #expect(config.hourIndex(closestTo: config.startTime.addingTimeInterval(offset)) == expected)
    }

    @Test func selectsSpriteChunkAndOffset() throws {
        let config = try ForecastPageParser.parse(html: try Fixture.html())

        let first = try #require(config.frame(for: "sadufaas", hourIndex: 0))
        let last = try #require(config.frame(for: "sadufaas", hourIndex: 89))
        let chunkStart = try #require(config.frame(for: "sadufaas", hourIndex: 30))

        #expect(first.spriteURL.lastPathComponent == "sprite-EE-sadufaas-P020261229-00.png")
        #expect(first.offset == 0)
        #expect(chunkStart.spriteURL.lastPathComponent == "sprite-EE-sadufaas-P120261229-00.png")
        #expect(chunkStart.offset == 0)
        #expect(last.spriteURL.lastPathComponent == "sprite-EE-sadufaas-P220261229-00.png")
        #expect(last.offset == 29)
        #expect(config.frame(for: "sadufaas", hourIndex: 90) == nil)
    }

    @Test func groupsHoursBySpriteSheets() throws {
        let config = try ForecastPageParser.parse(html: try Fixture.html())

        let groups = config.spriteGroups(layerCodes: ["sadufaas", "sadutext"])

        #expect(groups.count == 3)
        #expect(groups.map(\.count) == [30, 30, 30])
        #expect(groups[1].first == 30)
    }

    @Test func ordersLayersByZIndex() throws {
        let config = try ForecastPageParser.parse(html: try Fixture.html())

        #expect(config.orderedLayerCodes([.accumulated, .intensity]) == ["sadufaas", "sadutext"])
        #expect(config.orderedLayerCodes([.accumulated]) == ["sadutext"])
    }

    @Test func derivesModelRunTimeFromSpriteName() throws {
        let config = try ForecastPageParser.parse(html: try Fixture.html())

        #expect(config.modelRunTime == Date(timeIntervalSince1970: 1_798_502_400))
    }
}

enum Fixture {
    static func html() throws -> String {
        let url = try #require(Bundle(for: BundleToken.self).url(forResource: "forecast-page", withExtension: "html"))
        return try String(contentsOf: url, encoding: .utf8)
    }

    private final class BundleToken {}
}
