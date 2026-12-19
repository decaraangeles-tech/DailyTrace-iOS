import Foundation

enum StayDetectionEvent {
    case confirmed(date: String, centerLat: Double, centerLng: Double, startTimeMs: Int64, endTimeMs: Int64, durationMs: Int64)
    case updated(stayId: String, endTimeMs: Int64, durationMs: Int64)
    case ended(stayId: String, endTimeMs: Int64, durationMs: Int64)
}

/// Real-time spatial-temporal stay cluster detector (matching Android DailyTrace StayPointDetector).
final class StayPointDetector {
    private var baseRadiusMeters: Double
    private var minDurationMs: Int64
    private let exitGraceMs: Int64 = 90_000 // 90s exit grace to ignore brief GPS drift

    private var initialized = false
    private var anchorLat: Double = 0
    private var anchorLng: Double = 0
    private var sampleCount: Int = 0
    private var stayStartTimeMs: Int64 = 0
    private var lastInsideTimeMs: Int64 = 0
    private var firstOutsideTimeMs: Int64? = nil
    private var stayDate: String = ""
    private var activeStayId: String? = nil

    init(radiusMeters: Double = 60.0, minDurationMinutes: Int = 5) {
        self.baseRadiusMeters = max(25.0, radiusMeters)
        self.minDurationMs = Int64(max(1, minDurationMinutes)) * 60_000
    }

    func updateConfig(radiusMeters: Double, minDurationMinutes: Int) {
        self.baseRadiusMeters = max(25.0, radiusMeters)
        self.minDurationMs = Int64(max(1, minDurationMinutes)) * 60_000
    }

    func attachConfirmedStayId(_ id: String) {
        self.activeStayId = id
    }

    func reset() {
        initialized = false
        sampleCount = 0
        firstOutsideTimeMs = nil
        activeStayId = nil
    }

    func onLocation(lat: Double, lng: Double, accuracy: Double, timestampMs: Int64) -> StayDetectionEvent? {
        let day = DateFormatting.dayString(from: Date(timeIntervalSince1970: Double(timestampMs) / 1000.0))
        if !initialized {
            startCandidate(lat: lat, lng: lng, timestampMs: timestampMs, day: day)
            return nil
        }

        // Day rollover ends previous stay cleanly
        if day != stayDate {
            let ended = finalizeAndRestart(lat: lat, lng: lng, timestampMs: timestampMs, day: day)
            return ended
        }

        let effectiveRadius = baseRadiusMeters + min(35.0, max(0.0, accuracy * 0.45))
        let dist = GeoMath.distanceMeters(lat1: anchorLat, lng1: anchorLng, lat2: lat, lng2: lng)

        if dist <= effectiveRadius {
            firstOutsideTimeMs = nil
            sampleCount += 1
            let w = min(sampleCount, 20)
            anchorLat = (anchorLat * Double(w - 1) + lat) / Double(w)
            anchorLng = (anchorLng * Double(w - 1) + lng) / Double(w)
            lastInsideTimeMs = timestampMs
            let dur = max(0, lastInsideTimeMs - stayStartTimeMs)

            if let stayId = activeStayId {
                return .updated(stayId: stayId, endTimeMs: lastInsideTimeMs, durationMs: dur)
            } else if dur >= minDurationMs {
                return .confirmed(
                    date: stayDate,
                    centerLat: anchorLat,
                    centerLng: anchorLng,
                    startTimeMs: stayStartTimeMs,
                    endTimeMs: lastInsideTimeMs,
                    durationMs: dur
                )
            }
            return nil
        } else {
            if firstOutsideTimeMs == nil {
                firstOutsideTimeMs = timestampMs
                return nil
            }
            if timestampMs - (firstOutsideTimeMs ?? timestampMs) >= exitGraceMs {
                return finalizeAndRestart(lat: lat, lng: lng, timestampMs: timestampMs, day: day)
            }
            return nil
        }
    }

    private func startCandidate(lat: Double, lng: Double, timestampMs: Int64, day: String) {
        initialized = true
        anchorLat = lat
        anchorLng = lng
        sampleCount = 1
        stayStartTimeMs = timestampMs
        lastInsideTimeMs = timestampMs
        firstOutsideTimeMs = nil
        stayDate = day
        activeStayId = nil
    }

    private func finalizeAndRestart(lat: Double, lng: Double, timestampMs: Int64, day: String) -> StayDetectionEvent? {
        var event: StayDetectionEvent? = nil
        if let stayId = activeStayId {
            let dur = max(0, lastInsideTimeMs - stayStartTimeMs)
            event = .ended(stayId: stayId, endTimeMs: lastInsideTimeMs, durationMs: dur)
        }
        startCandidate(lat: lat, lng: lng, timestampMs: timestampMs, day: day)
        return event
    }
}
