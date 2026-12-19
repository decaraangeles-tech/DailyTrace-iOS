import Foundation
import SwiftUI
import UIKit

// MARK: - Activity Mode & Analysis Models (5 Modes: Walk, Run, Cycle, Drive, Transit/HighSpeed)

enum ActivityMode: String, Codable, CaseIterable, Identifiable {
    case walk = "WALK"
    case run = "RUN"
    case cycle = "CYCLE"
    case drive = "DRIVE"
    case transit = "TRANSIT"

    var id: String { rawValue }

    var labelCn: String {
        switch self {
        case .walk: return "步行"
        case .run: return "跑步"
        case .cycle: return "骑行"
        case .drive: return "驾车"
        case .transit: return "高速/轨交"
        }
    }

    var sfSymbol: String {
        switch self {
        case .walk: return "figure.walk"
        case .run: return "figure.run"
        case .cycle: return "bicycle"
        case .drive: return "car.fill"
        case .transit: return "tram.fill"
        }
    }

    func uiColor(isDark: Bool) -> UIColor {
        switch self {
        case .walk:
            return isDark
                ? UIColor(red: 0.20, green: 0.88, blue: 0.66, alpha: 1.0)
                : UIColor(red: 0.06, green: 0.68, blue: 0.49, alpha: 1.0)
        case .run:
            return isDark
                ? UIColor(red: 1.00, green: 0.46, blue: 0.36, alpha: 1.0)
                : UIColor(red: 0.94, green: 0.32, blue: 0.22, alpha: 1.0)
        case .cycle:
            return isDark
                ? UIColor(red: 0.34, green: 0.72, blue: 1.00, alpha: 1.0)
                : UIColor(red: 0.14, green: 0.48, blue: 0.92, alpha: 1.0)
        case .drive:
            return isDark
                ? UIColor(red: 0.98, green: 0.74, blue: 0.26, alpha: 1.0)
                : UIColor(red: 0.88, green: 0.54, blue: 0.06, alpha: 1.0)
        case .transit:
            return isDark
                ? UIColor(red: 0.72, green: 0.56, blue: 1.00, alpha: 1.0)
                : UIColor(red: 0.49, green: 0.32, blue: 0.88, alpha: 1.0)
        }
    }

    func color(isDark: Bool) -> Color {
        Color(uiColor: uiColor(isDark: isDark))
    }
}

struct RouteCoordinate: Codable, Hashable {
    let latitude: Double
    let longitude: Double
    let timestampMs: Int64
    let speed: Double
    let accuracy: Double
    let stepCadenceSpm: Double
    let motionHint: String
}

struct ColoredRouteSegment: Identifiable {
    let id = UUID()
    let mode: ActivityMode
    let points: [RouteCoordinate]
    let distanceMeters: Double
    let durationMs: Int64
    let startTimeMs: Int64
    let endTimeMs: Int64
}

struct ActivityModeStats: Identifiable {
    var id: ActivityMode { mode }
    let mode: ActivityMode
    let distanceMeters: Double
    let durationMs: Int64
    let steps: Int

    var avgSpeedKmh: Double {
        guard durationMs > 0 else { return 0 }
        return (distanceMeters / 1000.0) / (Double(durationMs) / 3_600_000.0)
    }

    var formattedPace: String {
        guard distanceMeters >= 50, durationMs > 0 else { return "--'--\"" }
        let secPerKm = (Double(durationMs) / 1000.0) / (distanceMeters / 1000.0)
        if secPerKm > 3600 { return "--'--\"" }
        let mins = Int(secPerKm) / 60
        let secs = Int(secPerKm) % 60
        return String(format: "%d'%02d\"/km", mins, secs)
    }
}

struct DayActivityAnalysis {
    let coloredSegments: [ColoredRouteSegment]
    let statsByMode: [ActivityMode: ActivityModeStats]
    let totalDistanceMeters: Double
    let walkingDistanceMeters: Double
    let totalSteps: Int
    let activeSpanMs: Int64

    static let empty = DayActivityAnalysis(
        coloredSegments: [],
        statsByMode: [:],
        totalDistanceMeters: 0,
        walkingDistanceMeters: 0,
        totalSteps: 0,
        activeSpanMs: 0
    )
}

// MARK: - Timeline Item (Arc-style Daily Story)

enum TimelineEntry: Identifiable {
    case stay(StayPointRecord)
    case move(ColoredRouteSegment)

    var id: String {
        switch self {
        case .stay(let s): return "stay_\(s.recordId)"
        case .move(let m): return "move_\(m.id.uuidString)"
        }
    }

    var startTimeMs: Int64 {
        switch self {
        case .stay(let s): return s.startTimeMs
        case .move(let m): return m.startTimeMs
        }
    }
}

// MARK: - Heatmap Range & City Exploration

enum HeatmapRange: String, CaseIterable, Identifiable {
    case week = "本周"
    case month = "本月"
    case year = "今年"
    case all = "全部"

    var id: String { rawValue }
}

struct CityRegionStat: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let visitCount: Int
    let totalDurationMs: Int64
}

// MARK: - Track Ruler Measurement

struct TrackSnapPoint: Equatable {
    let segmentIndex: Int
    let edgeIndex: Int
    let edgeFraction: Double
    let latitude: Double
    let longitude: Double
    let timestampMs: Int64
    let cumulativeDistanceMeters: Double
}

struct TrackMeasurement {
    let start: TrackSnapPoint
    let end: TrackSnapPoint
    let distanceMeters: Double
    let elapsedMs: Int64
    let subPathsWgs: [[RouteCoordinate]]
}

// MARK: - Photo Footprint Item (references PHAsset without duplicating media)

struct PhotoFootprintItem: Identifiable, Hashable {
    let id: String              // PHAsset.localIdentifier
    let creationDate: Date
    let latitude: Double        // WGS-84
    let longitude: Double       // WGS-84
}
