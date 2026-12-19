import Foundation

enum GeoMath {
    static let earthRadiusMeters: Double = 6_371_000.0
    static let maxSegmentTimeGapMs: Int64 = 12 * 60 * 1000
    static let maxSegmentJumpMeters: Double = 1_500.0
    static let maxPlausibleSpeedMps: Double = 110.0 // up to ~396 km/h (high-speed rail)

    static func distanceMeters(lat1: Double, lng1: Double, lat2: Double, lng2: Double) -> Double {
        let dLat = (lat2 - lat1) * .pi / 180.0
        let dLng = (lng2 - lng1) * .pi / 180.0
        let rLat1 = lat1 * .pi / 180.0
        let rLat2 = lat2 * .pi / 180.0
        let a = sin(dLat / 2) * sin(dLat / 2)
            + cos(rLat1) * cos(rLat2) * sin(dLng / 2) * sin(dLng / 2)
        let c = 2 * atan2(sqrt(a), sqrt(max(0.0, 1.0 - a)))
        return earthRadiusMeters * c
    }

    static func bearingDegrees(lat1: Double, lng1: Double, lat2: Double, lng2: Double) -> Double {
        let rLat1 = lat1 * .pi / 180.0
        let rLat2 = lat2 * .pi / 180.0
        let dLng = (lng2 - lng1) * .pi / 180.0
        let y = sin(dLng) * cos(rLat2)
        let x = cos(rLat1) * sin(rLat2) - sin(rLat1) * cos(rLat2) * cos(dLng)
        let deg = atan2(y, x) * 180.0 / .pi
        return (deg + 360.0).truncatingRemainder(dividingBy: 360.0)
    }

    static func angleDiffDegrees(_ a: Double, _ b: Double) -> Double {
        var diff = abs(a - b).truncatingRemainder(dividingBy: 360.0)
        if diff > 180.0 { diff = 360.0 - diff }
        return diff
    }

    /// Split raw chronologically sorted points into contiguous segments filtering impossible jumps.
    static func splitIntoSegments(_ points: [RouteCoordinate]) -> [[RouteCoordinate]] {
        guard !points.isEmpty else { return [] }
        let sorted = points.sorted { $0.timestampMs < $1.timestampMs }
        var segments: [[RouteCoordinate]] = []
        var current: [RouteCoordinate] = [sorted[0]]

        for i in 1..<sorted.count {
            let prev = current.last!
            let curr = sorted[i]
            let dtMs = curr.timestampMs - prev.timestampMs
            let dist = distanceMeters(lat1: prev.latitude, lng1: prev.longitude, lat2: curr.latitude, lng2: curr.longitude)
            let dtSec = max(0.5, Double(dtMs) / 1000.0)
            let impliedSpeed = dist / dtSec

            if dtMs > maxSegmentTimeGapMs || (dist > maxSegmentJumpMeters && impliedSpeed > maxPlausibleSpeedMps) {
                if current.count >= 2 { segments.append(current) }
                current = [curr]
            } else {
                current.append(curr)
            }
        }
        if current.count >= 2 { segments.append(current) }
        return segments
    }

    static func totalDistanceMeters(_ segments: [[RouteCoordinate]]) -> Double {
        var total = 0.0
        for seg in segments where seg.count >= 2 {
            for i in 1..<seg.count {
                total += distanceMeters(
                    lat1: seg[i - 1].latitude, lng1: seg[i - 1].longitude,
                    lat2: seg[i].latitude, lng2: seg[i].longitude
                )
            }
        }
        return total
    }

    static func activeSpanMs(_ segments: [[RouteCoordinate]]) -> Int64 {
        var total: Int64 = 0
        for seg in segments where seg.count >= 2 {
            total += max(0, seg.last!.timestampMs - seg.first!.timestampMs)
        }
        return total
    }

    // MARK: - Douglas-Peucker Simplification & Display Smoothing

    static func douglasPeucker(_ points: [RouteCoordinate], epsilonMeters: Double = 3.5) -> [RouteCoordinate] {
        guard points.count > 2 else { return points }
        var maxDist = 0.0
        var maxIdx = 0
        let first = points.first!
        let last = points.last!

        for i in 1..<(points.count - 1) {
            let d = perpendicularDistanceMeters(point: points[i], lineStart: first, lineEnd: last)
            if d > maxDist {
                maxDist = d
                maxIdx = i
            }
        }

        if maxDist > epsilonMeters {
            let left = douglasPeucker(Array(points[0...maxIdx]), epsilonMeters: epsilonMeters)
            let right = douglasPeucker(Array(points[maxIdx..<points.count]), epsilonMeters: epsilonMeters)
            return Array(left.dropLast()) + right
        } else {
            return [first, last]
        }
    }

    static func smoothSegmentForDisplay(_ points: [RouteCoordinate], epsilonMeters: Double = 2.5) -> [RouteCoordinate] {
        let simplified = douglasPeucker(points, epsilonMeters: epsilonMeters)
        guard simplified.count >= 3 else { return simplified }
        var out: [RouteCoordinate] = [simplified[0]]
        for i in 1..<(simplified.count - 1) {
            let p0 = simplified[i - 1]
            let p1 = simplified[i]
            let p2 = simplified[i + 1]
            let lat = 0.20 * p0.latitude + 0.60 * p1.latitude + 0.20 * p2.latitude
            let lng = 0.20 * p0.longitude + 0.60 * p1.longitude + 0.20 * p2.longitude
            out.append(RouteCoordinate(
                latitude: lat,
                longitude: lng,
                timestampMs: p1.timestampMs,
                speed: p1.speed,
                accuracy: p1.accuracy,
                stepCadenceSpm: p1.stepCadenceSpm,
                motionHint: p1.motionHint
            ))
        }
        out.append(simplified.last!)
        return out
    }

    static func perpendicularDistanceMeters(point: RouteCoordinate, lineStart: RouteCoordinate, lineEnd: RouteCoordinate) -> Double {
        let latScale = 111_320.0
        let lngScale = 111_320.0 * cos(lineStart.latitude * .pi / 180.0)
        let x0 = (point.longitude - lineStart.longitude) * lngScale
        let y0 = (point.latitude - lineStart.latitude) * latScale
        let dx = (lineEnd.longitude - lineStart.longitude) * lngScale
        let dy = (lineEnd.latitude - lineStart.latitude) * latScale
        let lenSq = dx * dx + dy * dy
        if lenSq < 1e-6 { return hypot(x0, y0) }
        let t = max(0.0, min(1.0, (x0 * dx + y0 * dy) / lenSq))
        return hypot(x0 - t * dx, y0 - t * dy)
    }

    // MARK: - Ruler: Snap Tap Point & Measure Actual Distance Along Track

    static func snapPointToTrack(lat: Double, lng: Double, segments: [[RouteCoordinate]]) -> TrackSnapPoint? {
        var best: TrackSnapPoint?
        var bestDist = Double.greatestFiniteMagnitude
        var cumDist = 0.0

        for (segIdx, seg) in segments.enumerated() {
            guard seg.count >= 2 else { continue }
            var segCum = cumDist
            for edgeIdx in 0..<(seg.count - 1) {
                let a = seg[edgeIdx]
                let b = seg[edgeIdx + 1]
                let edgeLen = distanceMeters(lat1: a.latitude, lng1: a.longitude, lat2: b.latitude, lng2: b.longitude)
                let latScale = 111_320.0
                let lngScale = 111_320.0 * cos(a.latitude * .pi / 180.0)
                let px = (lng - a.longitude) * lngScale
                let py = (lat - a.latitude) * latScale
                let dx = (b.longitude - a.longitude) * lngScale
                let dy = (b.latitude - a.latitude) * latScale
                let lenSq = dx * dx + dy * dy
                let frac = lenSq < 1e-6 ? 0.0 : max(0.0, min(1.0, (px * dx + py * dy) / lenSq))
                let projLat = a.latitude + (b.latitude - a.latitude) * frac
                let projLng = a.longitude + (b.longitude - a.longitude) * frac
                let d = distanceMeters(lat1: lat, lng1: lng, lat2: projLat, lng2: projLng)

                if d < bestDist {
                    bestDist = d
                    let ts = a.timestampMs + Int64(Double(b.timestampMs - a.timestampMs) * frac)
                    best = TrackSnapPoint(
                        segmentIndex: segIdx,
                        edgeIndex: edgeIdx,
                        edgeFraction: frac,
                        latitude: projLat,
                        longitude: projLng,
                        timestampMs: ts,
                        cumulativeDistanceMeters: segCum + edgeLen * frac
                    )
                }
                segCum += edgeLen
            }
            cumDist = segCum
        }
        return best
    }

    static func compareSnapOrder(_ a: TrackSnapPoint, _ b: TrackSnapPoint) -> Bool {
        if a.segmentIndex != b.segmentIndex { return a.segmentIndex < b.segmentIndex }
        if a.edgeIndex != b.edgeIndex { return a.edgeIndex < b.edgeIndex }
        return a.edgeFraction <= b.edgeFraction
    }

    static func measureAlongTrack(start: TrackSnapPoint, end: TrackSnapPoint, segments: [[RouteCoordinate]]) -> TrackMeasurement {
        let ordered = compareSnapOrder(start, end) ? (start, end) : (end, start)
        let s = ordered.0
        let e = ordered.1
        let dist = max(0.0, e.cumulativeDistanceMeters - s.cumulativeDistanceMeters)
        let elapsed = max(0, e.timestampMs - s.timestampMs)

        var subPaths: [[RouteCoordinate]] = []
        for segIdx in s.segmentIndex...e.segmentIndex {
            guard segIdx < segments.count else { continue }
            let seg = segments[segIdx]
            guard seg.count >= 2 else { continue }
            var path: [RouteCoordinate] = []

            let startEdge = (segIdx == s.segmentIndex) ? s.edgeIndex : 0
            let endEdge = (segIdx == e.segmentIndex) ? e.edgeIndex : (seg.count - 2)

            if segIdx == s.segmentIndex {
                path.append(RouteCoordinate(latitude: s.latitude, longitude: s.longitude, timestampMs: s.timestampMs, speed: 0, accuracy: 0, stepCadenceSpm: 0, motionHint: "WALK"))
            } else {
                path.append(seg[0])
            }

            if endEdge >= startEdge + 1 {
                for idx in (startEdge + 1)...endEdge {
                    path.append(seg[idx])
                }
            }

            if segIdx == e.segmentIndex {
                path.append(RouteCoordinate(latitude: e.latitude, longitude: e.longitude, timestampMs: e.timestampMs, speed: 0, accuracy: 0, stepCadenceSpm: 0, motionHint: "WALK"))
            } else {
                path.append(seg.last!)
            }

            if path.count >= 2 {
                subPaths.append(path)
            }
        }

        return TrackMeasurement(
            start: s,
            end: e,
            distanceMeters: dist,
            elapsedMs: elapsed,
            subPathsWgs: subPaths
        )
    }

    /// Filter out track points inside privacy-blurred saved places (e.g. Home / Office 500m radius).
    static func filterPrivacyZones(points: [RouteCoordinate], savedPlaces: [SavedPlaceRecord], radiusMeters: Double) -> [RouteCoordinate] {
        guard !savedPlaces.isEmpty, radiusMeters > 0 else { return points }
        return points.filter { pt in
            for place in savedPlaces {
                let d = distanceMeters(lat1: pt.latitude, lng1: pt.longitude, lat2: place.latitude, lng2: place.longitude)
                if d < radiusMeters { return false }
            }
            return true
        }
    }
}
