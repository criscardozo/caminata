import UIKit
import XCTest
@testable import Caminata

/// These exercise the whole export path against real Apple map tiles, so they
/// need the network. When tiles cannot be fetched the test skips rather than
/// failing: the drawing itself is covered by RouteOverlayDrawerTests.
@MainActor
final class MapSnapshotRendererTests: XCTestCase {
    func testRendersARouteOntoRealMapTiles() async throws {
        let walk = TestRoute.walk()
        let renderer = MapSnapshotRenderer(size: CGSize(width: 800, height: 800))

        let image: UIImage
        do {
            image = try await renderer.render(
                walk: walk,
                caption: WalkFormatting.summaryCaption(for: walk)
            )
        } catch {
            throw XCTSkip("Map tiles unavailable: \(error)")
        }

        XCTAssertEqual(image.size, CGSize(width: 800, height: 800))

        let png = try XCTUnwrap(image.pngData())
        XCTAssertGreaterThan(png.count, 10_000, "The rendered map looks empty")
        CIOutput.write(png, named: "walk-map.png")
    }

    func testRenderingAWalkWithNoFixesFails() async {
        let walk = Walk(
            metadata: WalkMetadata(id: UUID(), startedAt: TestRoute.start, endedAt: TestRoute.start),
            points: []
        )

        do {
            _ = try await MapSnapshotRenderer().render(walk: walk, caption: nil)
            XCTFail("Expected rendering to fail without coordinates")
        } catch MapSnapshotRenderer.RenderError.noCoordinates {
            // Expected.
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testExportProducesBothAttachments() async throws {
        let walk = TestRoute.walk()
        let export: WalkExport
        do {
            export = try await exporter.export(walk)
        } catch {
            throw XCTSkip("Map tiles unavailable: \(error)")
        }

        XCTAssertEqual(export.attachments.count, 2)
        XCTAssertEqual(export.imageURL.pathExtension, "png")
        XCTAssertEqual(export.gpxURL.pathExtension, "gpx")

        for url in export.attachments {
            XCTAssertTrue(
                FileManager.default.fileExists(atPath: url.path),
                "Missing attachment at \(url.lastPathComponent)"
            )
        }

        let gpx = try String(contentsOf: export.gpxURL, encoding: .utf8)
        XCTAssertTrue(gpx.contains("<trkpt "))

        CIOutput.write(try Data(contentsOf: export.imageURL), named: "exported-\(export.imageURL.lastPathComponent)")
        CIOutput.write(Data(gpx.utf8), named: "exported-\(export.gpxURL.lastPathComponent)")
    }

    func testTheEmailBodyCarriesTheHeadlineNumbers() {
        let walk = TestRoute.walk()
        let body = exporter.emailBody(for: walk, webURL: nil)

        XCTAssertTrue(body.contains("Distancia:"))
        XCTAssertTrue(body.contains("Duración:"))
        XCTAssertTrue(body.contains(WalkFormatting.distance(walk.stats.distance)))
    }

    /// The link is the only way back to the walk on a bigger screen, so it has
    /// to survive into the mail rather than only living in the sheet.
    func testTheEmailBodyLinksToTheWebWhenTheWalkIsUploaded() {
        let walk = TestRoute.walk()
        let url = WebHistory.url(for: walk.id)

        XCTAssertTrue(exporter.emailBody(for: walk, webURL: url).contains(url.absoluteString))
        XCTAssertFalse(exporter.emailBody(for: walk, webURL: nil).contains("caminata.cardozo.dev"))
    }

    private var exporter: WalkExporter {
        WalkExporter(settings: AppSettings(defaults: freshDefaults()))
    }

    /// A suite-local defaults store, so a toggle flipped here cannot leak into
    /// the simulator's real preferences or into another test.
    private func freshDefaults() -> UserDefaults {
        let suite = UserDefaults(suiteName: "MapSnapshotRendererTests-\(UUID().uuidString)")!
        return suite
    }
}

/// With no signal for map tiles the route is still drawn, on a plain
/// background, instead of the walk being left with no picture at all.
final class PlainRouteImageTests: XCTestCase {
    func testTheRouteIsDrawnWithoutAMap() throws {
        let start = TestRoute.origin
        let end = TestRoute.offset(start, northMetres: 500, eastMetres: 0)
        let image = MapSnapshotRenderer.plainImage(
            stretches: [[start, end]],
            size: CGSize(width: 300, height: 300),
            caption: nil,
            style: RouteOverlayStyle()
        )
        let cg = try XCTUnwrap(image.cgImage)

        // A straight walk north runs through the middle of the frame...
        let middle = try XCTUnwrap(image.pixel(x: cg.width / 2, y: cg.height / 2))
        XCTAssertGreaterThan(Int(middle.red), Int(middle.green) + 60)
        // ...and leaves the edges alone.
        let edge = try XCTUnwrap(image.pixel(x: cg.width / 10, y: cg.height / 2))
        XCTAssertLessThan(abs(Int(edge.red) - Int(edge.green)), 20)
    }

    func testNorthIsUp() throws {
        let start = TestRoute.origin
        let end = TestRoute.offset(start, northMetres: 500, eastMetres: 0)
        let style = RouteOverlayStyle()
        let image = MapSnapshotRenderer.plainImage(
            stretches: [[start, end]], size: CGSize(width: 300, height: 300), caption: nil, style: style
        )
        let cg = try XCTUnwrap(image.cgImage)
        // The start marker (green) sits at the bottom, the end marker at the top.
        let bottom = try XCTUnwrap(image.pixel(x: cg.width / 2, y: Int(Double(cg.height) * 0.885)))
        XCTAssertGreaterThan(Int(bottom.green), Int(bottom.red))
    }
}
