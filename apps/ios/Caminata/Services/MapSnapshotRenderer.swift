import MapKit
import UIKit

/// Renders a walk as a single map image with the route drawn on top.
struct MapSnapshotRenderer {
    enum RenderError: Error {
        case noCoordinates
    }

    var size = CGSize(width: 1000, height: 1000)
    var style = RouteOverlayStyle()
    /// Points closer than this to the line they sit on add nothing once the
    /// route is a few pixels wide.
    var simplifyTolerance: Double = 2

    /// What came out: a real map, or the route on a plain background because
    /// the map tiles could not be fetched.
    struct Rendered {
        var image: UIImage
        var hasMap: Bool
    }

    func render(walk: Walk, caption: String?) async throws -> UIImage {
        try await renderAllowingNoMap(walk: walk, caption: caption).image
    }

    /// A walk usually ends where there is least signal, and the tiles come
    /// over the network. Rather than leave the walk with no picture at all,
    /// the route is drawn on a plain background; reopening it later from the
    /// history draws it again, on a map this time.
    func renderAllowingNoMap(walk: Walk, caption: String?) async throws -> Rendered {
        do {
            return Rendered(image: try await renderOnMap(walk: walk, caption: caption), hasMap: true)
        } catch RenderError.noCoordinates {
            throw RenderError.noCoordinates
        } catch {
            let stretches = walk.segments.map {
                RouteSimplifier.simplify($0.map(\.coordinate), tolerance: simplifyTolerance)
            }
            return Rendered(
                image: Self.plainImage(stretches: stretches, size: size, caption: caption, style: style),
                hasMap: false
            )
        }
    }

    /// The route on a plain background, scaled to fit with the same margin a
    /// map would give it. Flat-earth projection, which over a walk's few
    /// kilometres is indistinguishable from the map's.
    static func plainImage(
        stretches: [[Coordinate]],
        size: CGSize,
        caption: String?,
        style: RouteOverlayStyle
    ) -> UIImage {
        let all = stretches.flatMap { $0 }
        let background = UIImage.plainBackground(size: size)
        guard let origin = all.first else { return background }

        let planar = stretches.map { $0.map { GeoMath.localPlanarPoint($0, origin: origin) } }
        let flat = planar.flatMap { $0 }
        let minX = flat.map(\.x).min() ?? 0, maxX = flat.map(\.x).max() ?? 0
        let minY = flat.map(\.y).min() ?? 0, maxY = flat.map(\.y).max() ?? 0
        // Same minimum as the map: a walk that barely moved is not blown up
        // to fill the frame.
        let minimumSpan = 220.0
        let spanX = max(maxX - minX, minimumSpan), spanY = max(maxY - minY, minimumSpan)
        let usable = Double(min(size.width, size.height)) / MapRegionFitter.padding
        let scale = min(usable / spanX, usable / spanY)
        let centreX = (minX + maxX) / 2, centreY = (minY + maxY) / 2

        let routes = planar.map { stretch in
            stretch.map { point in
                CGPoint(
                    x: Double(size.width) / 2 + (point.x - centreX) * scale,
                    // North is up: planar y grows northwards, image y downwards.
                    y: Double(size.height) / 2 - (point.y - centreY) * scale
                )
            }
        }
        return RouteOverlayDrawer.image(base: background, routes: routes, caption: caption, style: style)
    }

    private func renderOnMap(walk: Walk, caption: String?) async throws -> UIImage {
        // Simplified a stretch at a time, so a pause is never smoothed over
        // into a line the walker did not take.
        let stretches = walk.segments.map {
            RouteSimplifier.simplify($0.map(\.coordinate), tolerance: simplifyTolerance)
        }
        guard let region = MapRegionFitter.region(for: stretches.flatMap { $0 }) else {
            throw RenderError.noCoordinates
        }

        let options = MKMapSnapshotter.Options()
        options.region = region
        options.size = size
        let configuration = MKStandardMapConfiguration(elevationStyle: .flat)
        configuration.pointOfInterestFilter = .excludingAll
        configuration.showsTraffic = false
        options.preferredConfiguration = configuration
        // An emailed image should look the same whoever took it, so it does not
        // follow the sender's dark mode setting.
        options.traitCollection = UITraitCollection(userInterfaceStyle: .light)

        let snapshot = try await MKMapSnapshotter(options: options).start()
        let routes = stretches.map { stretch in
            stretch.map { coordinate in
                snapshot.point(for: CLLocationCoordinate2D(
                    latitude: coordinate.latitude,
                    longitude: coordinate.longitude
                ))
            }
        }

        return RouteOverlayDrawer.image(
            base: snapshot.image,
            routes: routes,
            caption: caption,
            style: style
        )
    }
}

private extension UIImage {
    /// A warm paper tone with a faint grid, so it reads as "map missing"
    /// rather than as a broken image.
    static func plainBackground(size: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat.default()
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(red: 0.93, green: 0.92, blue: 0.88, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor(white: 0, alpha: 0.05).setStroke()
            let step = max(size.width, size.height) / 12
            let grid = UIBezierPath()
            var offset: CGFloat = step
            while offset < max(size.width, size.height) {
                grid.move(to: CGPoint(x: offset, y: 0)); grid.addLine(to: CGPoint(x: offset, y: size.height))
                grid.move(to: CGPoint(x: 0, y: offset)); grid.addLine(to: CGPoint(x: size.width, y: offset))
                offset += step
            }
            grid.lineWidth = 1
            grid.stroke()
        }
    }
}
