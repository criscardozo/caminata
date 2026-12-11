import CoreGraphics
import Foundation

/// A walk's route boiled down to a few dozen points in a unit square, for the
/// small drawing beside each row of the history. North is up, and the route
/// keeps its proportions: a walk along the coast stays long and thin.
struct RouteThumbnail: Equatable, Sendable {
    /// Each stretch, in 0...1 on both axes, y growing downwards.
    let stretches: [[CGPoint]]
    let colorHex: String?

    init(walk: Walk) {
        colorHex = walk.metadata.routeColor
        let segments = walk.segments.map { $0.map(\.coordinate) }
        guard let origin = segments.first?.first else {
            stretches = []
            return
        }
        // Coarse on purpose: the drawing is a few dozen points across.
        let planar = segments.map {
            RouteSimplifier.simplify($0, tolerance: 15).map { GeoMath.localPlanarPoint($0, origin: origin) }
        }
        let flat = planar.flatMap { $0 }
        let minX = flat.map(\.x).min() ?? 0, maxX = flat.map(\.x).max() ?? 0
        let minY = flat.map(\.y).min() ?? 0, maxY = flat.map(\.y).max() ?? 0
        let span = max(maxX - minX, maxY - minY, 1)
        // Centred in the square along whichever axis is shorter.
        let offsetX = (span - (maxX - minX)) / 2
        let offsetY = (span - (maxY - minY)) / 2
        stretches = planar.map { stretch in
            stretch.map { point in
                CGPoint(
                    x: (point.x - minX + offsetX) / span,
                    y: 1 - (point.y - minY + offsetY) / span
                )
            }
        }
    }
}
