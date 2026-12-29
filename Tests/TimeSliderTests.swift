import Foundation
import Testing
@testable import Ilmateenistus

@Suite("TimeSlider snapping")
struct TimeSliderTests {
    @Test(arguments: [
        (0.0, 0),
        (1.0, 89),
        (-0.5, 0),
        (1.5, 89),
        (10.4 / 89, 10),
        (10.6 / 89, 11),
    ] as [(Double, Int)])
    func mapsFractionToNearestHourWithoutTarget(fraction: Double, expected: Int) {
        #expect(TimeSlider.hour(forFraction: fraction, count: 90, snapTarget: nil, snapRadius: 2) == expected)
    }

    @Test(arguments: [
        (40.0, 40),
        (38.0, 40),
        (42.0, 40),
        (37.9, 38),
        (42.6, 43),
    ] as [(Double, Int)])
    func snapsToTargetWithinRadius(rawHour: Double, expected: Int) {
        let hour = TimeSlider.hour(forFraction: rawHour / 89, count: 90, snapTarget: 40, snapRadius: 2)

        #expect(hour == expected)
    }
}

@Suite("ForecastConfig time helpers")
struct ForecastConfigTimeTests {
    @Test func returnsCurrentHourOnlyInsideForecastRange() throws {
        let config = try ForecastPageParser.parse(html: try Fixture.html())

        #expect(config.hourIndex(containing: config.startTime.addingTimeInterval(3 * 3600)) == 3)
        #expect(config.hourIndex(containing: config.startTime.addingTimeInterval(-1800)) == 0)
        #expect(config.hourIndex(containing: config.startTime.addingTimeInterval(-3600)) == nil)
        #expect(config.hourIndex(containing: config.endTime.addingTimeInterval(3600)) == nil)
    }

    @Test func findsLocalMidnights() throws {
        let config = try ForecastPageParser.parse(html: try Fixture.html())

        let midnights = config.dayStartIndices(in: .tallinn)

        // Start is 29.12 01:00 UTC = 03:00 in Tallinn (UTC+2), so midnights are 21 hours apart from the start, then daily.
        #expect(midnights == [21, 45, 69])
    }
}
