import XCTest
@testable import Caminata

final class CloudWalkTests: XCTestCase {
    func testAFinishedWalkCarriesItsSummaryFigures() throws {
        let walk = TestRoute.walk()
        let cloud = try XCTUnwrap(CloudWalk(walk: walk))

        XCTAssertEqual(cloud.id, walk.id)
        XCTAssertEqual(cloud.startedAt, walk.startedAt)
        XCTAssertEqual(cloud.distance, 600, accuracy: 5)
        XCTAssertEqual(cloud.pointCount, walk.points.count)
    }

    func testTheRouteTravelsAsInterleavedLatitudesAndLongitudes() throws {
        let walk = TestRoute.walk()
        let cloud = try XCTUnwrap(CloudWalk(walk: walk))

        XCTAssertEqual(cloud.route.count % 2, 0)
        XCTAssertEqual(cloud.coordinates.count, cloud.route.count / 2)
        XCTAssertEqual(cloud.coordinates[0].latitude, walk.coordinates[0].latitude, accuracy: 0.000001)
        XCTAssertEqual(cloud.coordinates[0].longitude, walk.coordinates[0].longitude, accuracy: 0.000001)
    }

    func testAStraightLegIsSimplifiedAwayButTheCornerSurvives() throws {
        let walk = TestRoute.walk()
        let cloud = try XCTUnwrap(CloudWalk(walk: walk))

        // Two straight legs meeting at a right angle reduce to their corners.
        XCTAssertLessThan(cloud.coordinates.count, walk.points.count)
        XCTAssertEqual(cloud.coordinates.first, walk.coordinates.first)
        XCTAssertEqual(cloud.coordinates.last, walk.coordinates.last)
    }

    func testAWalkWithNoEndAndNoPointsCannotBeUploaded() {
        let walk = Walk(
            metadata: WalkMetadata(id: UUID(), startedAt: TestRoute.start, endedAt: nil),
            points: []
        )
        XCTAssertNil(CloudWalk(walk: walk))
    }

    func testAnUnfinishedWalkFallsBackToItsLastFix() throws {
        let points = TestRoute.lShaped()
        let walk = Walk(
            metadata: WalkMetadata(id: UUID(), startedAt: TestRoute.start, endedAt: nil),
            points: points
        )
        let cloud = try XCTUnwrap(CloudWalk(walk: walk))
        XCTAssertEqual(cloud.endedAt, points[points.count - 1].timestamp)
    }

    func testTimeSpentPausedTravelsSoTheWebCanLeaveItOut() throws {
        var walk = TestRoute.walk()
        walk.metadata.pauses = [WalkPause(start: walk.startedAt.addingTimeInterval(60),
                                          end: walk.startedAt.addingTimeInterval(180))]
        let cloud = try XCTUnwrap(CloudWalk(walk: walk))
        XCTAssertEqual(cloud.pausedTime, 120, accuracy: 0.001)
        XCTAssertEqual(cloud.firestoreData["pausedTime"] as? Double, 120)
    }

    func testAWalkTooLongForTheRulesIsSimplifiedUntilItFits() throws {
        // A zigzag no tolerance of 5 m can straighten, well past the limit.
        let limit = 200
        let count = 300
        let points = (0..<count).map { i in
            TrackPoint(
                coordinate: TestRoute.offset(TestRoute.origin,
                                             northMetres: Double(i) * 10,
                                             eastMetres: i.isMultiple(of: 2) ? 0 : 20),
                altitude: 25, horizontalAccuracy: 5, speed: 1.2,
                timestamp: TestRoute.start.addingTimeInterval(Double(i) * 8)
            )
        }
        let walk = Walk(
            metadata: WalkMetadata(id: UUID(), startedAt: TestRoute.start, endedAt: points.last?.timestamp),
            points: points
        )
        XCTAssertGreaterThan(try XCTUnwrap(CloudWalk(walk: walk)).route.count, limit)

        let cloud = try XCTUnwrap(CloudWalk(walk: walk, maxRouteNumbers: limit))
        XCTAssertLessThanOrEqual(cloud.route.count, limit)
        XCTAssertGreaterThan(cloud.route.count, 2)
    }

    func testANameTooLongForTheRulesIsTrimmed() throws {
        var walk = TestRoute.walk()
        walk.metadata.name = String(repeating: "Villa Crespo → Palermo ", count: 10)
        let cloud = try XCTUnwrap(CloudWalk(walk: walk))
        XCTAssertEqual(cloud.name?.utf16.count, CloudWalk.maxNameLength)
    }

    func testANameIsTrimmedTheWayTheRulesCountIt() {
        let flags = String(repeating: "🇦🇷", count: 50) // four UTF-16 units each
        let fitted = CloudWalk.fitName(flags)
        XCTAssertEqual(fitted.utf16.count, CloudWalk.maxNameLength)
        XCTAssertEqual(fitted.count, 20)
    }
}
