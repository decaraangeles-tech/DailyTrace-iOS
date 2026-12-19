import Foundation

/// Classifies raw GPS + CoreMotion points into Walk / Run / Cycle / Drive / Transit
/// and builds smooth colored route segments & mode statistics.
enum ActivityClassifier {
    static func classifySample(speedMps: Double, cadenceSpm: Double, motionHint: String) -> ActivityMode {
        let kmh = max(0.0, speedMps) * 3.6
        if kmh >= 85.0 {
            return .transit
        }
        if motionHint == "DRIVE" || kmh >= 30.0 {
            return .drive
        }
        if motionHint == "CYCLE" || (kmh >= 12.5 && cadenceSpm < 95.0) {
            return .cycle
        }
        if motionHint == "RUN" || (kmh >= 6.8 && kmh < 20.0 && (cadenceSpm >= 135.0 || cadenceSpm == 0)) {
            return .run
        }
        if kmh >= 14.0 {
            return .cycle
        }
        return .walk
    }

    static func analyzeDay(rawPoints: [RouteCoordinate], hardwareSteps: Int) -> DayActivityAnalysis {
        let contiguous = GeoMath.splitIntoSegments(rawPoints)
        guard !contiguous.isEmpty else {
            return DayActivityAnalysis(
                coloredSegments: [],
                statsByMode: [:],
                totalDistanceMeters: 0,
                walkingDistanceMeters: 0,
                totalSteps: hardwareSteps,
                activeSpanMs: 0
            )
        }

        var colored: [ColoredRouteSegment] = []
        var distByMode: [ActivityMode: Double] = [:]
        var durByMode: [ActivityMode: Int64] = [:]
        var stepsByMode: [ActivityMode: Double] = [:]

        for seg in contiguous {
            guard seg.count >= 2 else { continue }
            var currentMode = classifyPoint(seg, index: 1)
            var bucket: [RouteCoordinate] = [seg[0], seg[1]]
            var bucketDist = GeoMath.distanceMeters(
                lat1: seg[0].latitude, lng1: seg[0].longitude,
                lat2: seg[1].latitude, lng2: seg[1].longitude
            )

            for i in 2..<seg.count {
                let mode = classifyPoint(seg, index: i)
                let d = GeoMath.distanceMeters(
                    lat1: seg[i - 1].latitude, lng1: seg[i - 1].longitude,
                    lat2: seg[i].latitude, lng2: seg[i].longitude
                )
                if mode == currentMode {
                    bucket.append(seg[i])
                    bucketDist += d
                } else {
                    commitBucket(
                        mode: currentMode,
                        points: bucket,
                        distance: bucketDist,
                        colored: &colored,
                        distByMode: &distByMode,
                        durByMode: &durByMode,
                        stepsByMode: &stepsByMode
                    )
                    currentMode = mode
                    bucket = [seg[i - 1], seg[i]]
                    bucketDist = d
                }
            }

            commitBucket(
                mode: currentMode,
                points: bucket,
                distance: bucketDist,
                colored: &colored,
                distByMode: &distByMode,
                durByMode: &durByMode,
                stepsByMode: &stepsByMode
            )
        }

        let estimatedWalkRunSteps = Int((stepsByMode[.walk] ?? 0) + (stepsByMode[.run] ?? 0))
        let totalSteps = max(hardwareSteps, estimatedWalkRunSteps)
        let walkDist = distByMode[.walk] ?? 0
        let runDist = distByMode[.run] ?? 0
        let footDist = max(1.0, walkDist + runDist)

        var statsMap: [ActivityMode: ActivityModeStats] = [:]
        for mode in ActivityMode.allCases {
            let d = distByMode[mode] ?? 0
            let dur = durByMode[mode] ?? 0
            if d > 1.0 || dur > 0 {
                let modeSteps: Int
                if mode == .walk || mode == .run {
                    modeSteps = Int(round(Double(totalSteps) * (d / footDist)))
                } else {
                    modeSteps = 0
                }
                statsMap[mode] = ActivityModeStats(mode: mode, distanceMeters: d, durationMs: dur, steps: modeSteps)
            }
        }

        let totalDist = GeoMath.totalDistanceMeters(contiguous)
        let activeSpan = GeoMath.activeSpanMs(contiguous)

        return DayActivityAnalysis(
            coloredSegments: colored,
            statsByMode: statsMap,
            totalDistanceMeters: totalDist,
            walkingDistanceMeters: walkDist,
            totalSteps: totalSteps,
            activeSpanMs: activeSpan
        )
    }

    private static func classifyPoint(_ seg: [RouteCoordinate], index i: Int) -> ActivityMode {
        let prev = seg[i - 1]
        let curr = seg[i]
        let dt = max(0.5, Double(curr.timestampMs - prev.timestampMs) / 1000.0)
        let dist = GeoMath.distanceMeters(lat1: prev.latitude, lng1: prev.longitude, lat2: curr.latitude, lng2: curr.longitude)
        let derivedSpeed = dist / dt
        let effectiveSpeed = curr.speed > 0.2 ? (0.65 * curr.speed + 0.35 * derivedSpeed) : derivedSpeed
        return classifySample(speedMps: effectiveSpeed, cadenceSpm: curr.stepCadenceSpm, motionHint: curr.motionHint)
    }

    private static func commitBucket(
        mode: ActivityMode,
        points: [RouteCoordinate],
        distance: Double,
        colored: inout [ColoredRouteSegment],
        distByMode: inout [ActivityMode: Double],
        durByMode: inout [ActivityMode: Int64],
        stepsByMode: inout [ActivityMode: Double]
    ) {
        guard points.count >= 2 else { return }
        let smoothed = GeoMath.smoothSegmentForDisplay(points)
        let startMs = points.first!.timestampMs
        let endMs = points.last!.timestampMs
        let dur = max(0, endMs - startMs)
        colored.append(ColoredRouteSegment(
            mode: mode,
            points: smoothed,
            distanceMeters: distance,
            durationMs: dur,
            startTimeMs: startMs,
            endTimeMs: endMs
        ))
        distByMode[mode, default: 0] += distance
        durByMode[mode, default: 0] += dur
        if mode == .walk {
            stepsByMode[mode, default: 0] += distance / 0.72
        } else if mode == .run {
            stepsByMode[mode, default: 0] += distance / 1.05
        }
    }
}
