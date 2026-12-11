import XCTest
@testable import Caminata

@MainActor
final class HistorySectionTests: XCTestCase {
    private func walk(_ day: String, distance: Double) -> WalkMetadata {
        let formatter = ISO8601DateFormatter()
        let start = formatter.date(from: "\(day)T12:00:00Z")!
        var metadata = WalkMetadata(id: UUID(), startedAt: start, endedAt: start.addingTimeInterval(1800))
        metadata.distance = distance
        return metadata
    }

    func testWalksAreGroupedByMonthWithTheirTotal() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let walks = [walk("2026-12-05", distance: 3000), walk("2026-12-01", distance: 1500), walk("2026-11-20", distance: 800)]

        let sections = HistoryViewModel.sections(for: walks, calendar: calendar)

        XCTAssertEqual(sections.count, 2)
        XCTAssertEqual(sections[0].walks.count, 2)
        XCTAssertEqual(sections[0].distance, 4500, accuracy: 0.001)
        XCTAssertTrue(sections[0].title.lowercased().contains("diciembre"))
        XCTAssertEqual(sections[1].distance, 800, accuracy: 0.001)
    }
}

final class RouteThumbnailTests: XCTestCase {
    func testTheDrawingFitsTheUnitSquareWithNorthUp() throws {
        let thumbnail = RouteThumbnail(walk: TestRoute.walk())
        let points = thumbnail.stretches.flatMap { $0 }
        XCTAssertFalse(points.isEmpty)
        for point in points {
            XCTAssertTrue((0...1).contains(point.x) && (0...1).contains(point.y))
        }
        // The test route heads north first: it starts low and climbs.
        let first = try XCTUnwrap(points.first)
        XCTAssertGreaterThan(first.y, 0.9)
    }

    func testAWalkWithNoPointsDrawsNothing() {
        let empty = Walk(metadata: WalkMetadata(id: UUID(), startedAt: Date(), endedAt: Date()), points: [])
        XCTAssertTrue(RouteThumbnail(walk: empty).stretches.isEmpty)
    }
}

final class RouteColorNameTests: XCTestCase {
    func testPresetsAreReadOutByName() {
        XCTAssertEqual(RouteColor.name(for: "#0e9f6e"), "Verde")
        XCTAssertEqual(RouteColor.name(for: "#123456"), "Color personalizado")
    }
}
