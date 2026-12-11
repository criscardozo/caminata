import Foundation

/// A finished walk in the shape the web history reads.
///
/// Only summary figures and a simplified route travel: the raw fixes stay on
/// the phone, where the GPX export already covers them. A walk this size is a
/// few kilobytes, which keeps the whole history inside the free Firestore
/// quota no matter how long the walk was.
struct CloudWalk: Equatable, Sendable {
    /// Metres. Tighter than the tolerance used for the emailed image, because
    /// the web map can be zoomed in and the image cannot.
    static let routeTolerance: Double = 5

    /// Bumped when the document gains something an older upload lacks, so
    /// those walks go up again. 2 added `pausedTime`.
    static let format = 2

    /// The limits `firebase/firestore.rules` enforces. A walk over any of
    /// them would be refused on every attempt, so it is trimmed to fit here.
    static let maxRouteNumbers = 20000
    static let maxBreaks = 1000
    static let maxNameLength = 80

    var id: UUID
    var name: String?
    var routeColor: String?
    var startedAt: Date
    var endedAt: Date
    var distance: Double
    var movingTime: TimeInterval
    var elevationGain: Double
    var pointCount: Int
    /// Latitude, longitude, latitude, longitude. Firestore cannot nest an
    /// array inside an array, and a list of maps spends several times the
    /// bytes on repeating the keys "lat" and "lng".
    var route: [Double]
    /// Where each stretch after the first begins, counted in points (pairs in
    /// `route`). Empty for a walk that was never paused. Kept beside the flat
    /// route rather than nesting arrays, which Firestore does not allow.
    var breaks: [Int]
    /// Seconds spent paused between Play and Stop.
    var pausedTime: TimeInterval

    /// `maxRouteNumbers` is a parameter only so a test can reach it without a
    /// walk of ten thousand points.
    init?(walk: Walk, maxRouteNumbers: Int = CloudWalk.maxRouteNumbers) {
        guard let endedAt = walk.endedAt ?? walk.points.last?.timestamp else { return nil }

        let stats = walk.stats
        var segments = walk.segments.map { $0.map(\.coordinate) }
        // Beyond this many pauses the extra stretches are joined to the last
        // one: a line drawn across a pause beats a walk that never uploads.
        if segments.count > Self.maxBreaks + 1 {
            let tail = segments[Self.maxBreaks...].flatMap { $0 }
            segments = Array(segments[..<Self.maxBreaks]) + [tail]
        }
        // Simplified harder until it fits, which only a walk of many hours
        // ever needs.
        var tolerance = Self.routeTolerance
        var stretches = Self.simplify(segments, tolerance: tolerance)
        while stretches.reduce(0, { $0 + $1.count }) * 2 > maxRouteNumbers {
            tolerance *= 2
            stretches = Self.simplify(segments, tolerance: tolerance)
        }
        var breaks: [Int] = []
        var count = 0
        for stretch in stretches {
            if count > 0 { breaks.append(count) }
            count += stretch.count
        }

        self.id = walk.id
        self.name = walk.metadata.name.map(Self.fitName)
        self.routeColor = walk.metadata.routeColor
        self.startedAt = walk.startedAt
        self.endedAt = endedAt
        self.distance = stats.distance
        self.movingTime = stats.movingTime
        self.elevationGain = stats.elevationGain
        self.pointCount = walk.points.count
        self.route = stretches.flatMap { $0.flatMap { [$0.latitude, $0.longitude] } }
        self.breaks = breaks
        self.pausedTime = walk.startedAt <= endedAt
            ? walk.metadata.pauseList.pausedTime(within: walk.startedAt...endedAt)
            : 0
    }

    private static func simplify(_ segments: [[Coordinate]], tolerance: Double) -> [[Coordinate]] {
        segments.map { RouteSimplifier.simplify($0, tolerance: tolerance) }
    }

    /// The rules count UTF-16 code units (checked in the emulator: 80 arrows
    /// pass, 40 flags of four units each do not), so that is what is trimmed
    /// to, a whole character at a time.
    static func fitName(_ name: String) -> String {
        var fitted = name
        while fitted.utf16.count > maxNameLength {
            fitted.removeLast()
        }
        return fitted
    }

    var segments: [[Coordinate]] {
        let all = coordinates
        let edges = [0] + breaks + [all.count]
        return zip(edges, edges.dropFirst()).map { Array(all[$0..<$1]) }
    }

    var coordinates: [Coordinate] {
        stride(from: 0, to: route.count - 1, by: 2).map {
            Coordinate(latitude: route[$0], longitude: route[$0 + 1])
        }
    }
}
