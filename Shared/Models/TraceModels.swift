import Foundation
import SwiftData

enum AppConstants {
    static let appGroupId = "group.com.dailytrace.ios"
    static let iCloudContainerId = "iCloud.com.dailytrace.ios"
    static let widgetKind = "DailyTraceFootprintWidget"
    static let sharedSnapshotFile = "dailytrace_widget_snapshot.json"
    static let settingsDefaultsKey = "dailytrace_user_settings_v1"
}

// MARK: - SwiftData Persistent Models (CloudKit-safe: defaults on all fields, no @Attribute(.unique))

@Model
final class TrackPointRecord {
    var recordId: String = UUID().uuidString
    var date: String = ""                 // yyyy-MM-dd
    var timestampMs: Int64 = 0
    var latitude: Double = 0.0            // WGS-84
    var longitude: Double = 0.0           // WGS-84
    var accuracy: Double = 0.0
    var speed: Double = 0.0               // m/s
    var bearing: Double = 0.0
    var provider: String = "gps"
    var activityType: String = "WALK"
    var stepCadenceSpm: Double = 0.0

    init(
        recordId: String = UUID().uuidString,
        date: String,
        timestampMs: Int64,
        latitude: Double,
        longitude: Double,
        accuracy: Double,
        speed: Double,
        bearing: Double,
        provider: String = "gps",
        activityType: String = "WALK",
        stepCadenceSpm: Double = 0.0
    ) {
        self.recordId = recordId
        self.date = date
        self.timestampMs = timestampMs
        self.latitude = latitude
        self.longitude = longitude
        self.accuracy = accuracy
        self.speed = speed
        self.bearing = bearing
        self.provider = provider
        self.activityType = activityType
        self.stepCadenceSpm = stepCadenceSpm
    }
}

@Model
final class StayPointRecord {
    var recordId: String = UUID().uuidString
    var date: String = ""                 // yyyy-MM-dd
    var centerLat: Double = 0.0           // WGS-84
    var centerLng: Double = 0.0           // WGS-84
    var startTimeMs: Int64 = 0
    var endTimeMs: Int64 = 0
    var durationMs: Int64 = 0
    var isOngoing: Bool = false
    var autoName: String = ""
    var autoAddress: String = ""
    var customName: String = ""
    var note: String = ""
    var geocodeResolved: Bool = false

    init(
        recordId: String = UUID().uuidString,
        date: String,
        centerLat: Double,
        centerLng: Double,
        startTimeMs: Int64,
        endTimeMs: Int64,
        durationMs: Int64,
        isOngoing: Bool = false,
        autoName: String = "",
        autoAddress: String = "",
        customName: String = "",
        note: String = "",
        geocodeResolved: Bool = false
    ) {
        self.recordId = recordId
        self.date = date
        self.centerLat = centerLat
        self.centerLng = centerLng
        self.startTimeMs = startTimeMs
        self.endTimeMs = endTimeMs
        self.durationMs = durationMs
        self.isOngoing = isOngoing
        self.autoName = autoName
        self.autoAddress = autoAddress
        self.customName = customName
        self.note = note
        self.geocodeResolved = geocodeResolved
    }

    var displayName: String {
        if !customName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return customName
        }
        if !autoName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return autoName
        }
        return "停留地点"
    }

    var formattedDuration: String {
        DateFormatting.formatDurationCn(durationMs)
    }

    var formattedTimeRange: String {
        let start = DateFormatting.formatHHmm(startTimeMs)
        let end = isOngoing ? "现在" : DateFormatting.formatHHmm(endTimeMs)
        return "\(start) - \(end)"
    }
}

@Model
final class SavedPlaceRecord {
    var recordId: String = UUID().uuidString
    var name: String = ""
    var note: String = ""
    var latitude: Double = 0.0            // WGS-84
    var longitude: Double = 0.0           // WGS-84
    var radiusMeters: Double = 80.0
    var createdAtMs: Int64 = 0

    init(
        recordId: String = UUID().uuidString,
        name: String,
        note: String = "",
        latitude: Double,
        longitude: Double,
        radiusMeters: Double = 80.0,
        createdAtMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) {
        self.recordId = recordId
        self.name = name
        self.note = note
        self.latitude = latitude
        self.longitude = longitude
        self.radiusMeters = radiusMeters
        self.createdAtMs = createdAtMs
    }
}

@Model
final class DailyStepRecord {
    var date: String = ""                 // yyyy-MM-dd
    var stepCount: Int = 0
    var healthKitSteps: Int = 0
    var healthKitDistanceMeters: Double = 0.0
    var updatedAtMs: Int64 = 0

    init(
        date: String,
        stepCount: Int = 0,
        healthKitSteps: Int = 0,
        healthKitDistanceMeters: Double = 0.0,
        updatedAtMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) {
        self.date = date
        self.stepCount = stepCount
        self.healthKitSteps = healthKitSteps
        self.healthKitDistanceMeters = healthKitDistanceMeters
        self.updatedAtMs = updatedAtMs
    }

    var effectiveSteps: Int {
        max(stepCount, healthKitSteps)
    }
}

// MARK: - Date Formatting Helpers

enum DateFormatting {
    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static let hhmmFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "HH:mm"
        return f
    }()

    private static let zhDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 EEEE"
        return f
    }()

    static func dayString(from date: Date = Date()) -> String {
        dayFormatter.string(from: date)
    }

    static func date(from dayString: String) -> Date {
        dayFormatter.date(from: dayString) ?? Date()
    }

    static func offsetDay(_ dayString: String, by days: Int) -> String {
        let base = date(from: dayString)
        let target = Calendar.current.date(byAdding: .day, value: days, to: base) ?? base
        return self.dayString(from: target)
    }

    static func formatHHmm(_ ms: Int64) -> String {
        hhmmFormatter.string(from: Date(timeIntervalSince1970: Double(ms) / 1000.0))
    }

    static func chineseTitle(for dayString: String) -> (primary: String, secondary: String) {
        let target = date(from: dayString)
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let targetStart = cal.startOfDay(for: target)
        let diff = cal.dateComponents([.day], from: targetStart, to: today).day ?? 99
        let full = zhDateFormatter.string(from: target)
        switch diff {
        case 0: return ("今天", full)
        case 1: return ("昨天", full)
        case 2: return ("前天", full)
        default: return (full, dayString)
        }
    }

    static func formatDurationCn(_ ms: Int64) -> String {
        let totalMinutes = max(0, Int(ms / 60_000))
        let hours = totalMinutes / 60
        let mins = totalMinutes % 60
        if hours > 0 && mins > 0 {
            return "\(hours) 小时 \(mins) 分钟"
        } else if hours > 0 {
            return "\(hours) 小时"
        } else if mins > 0 {
            return "\(mins) 分钟"
        } else {
            return "不足 1 分钟"
        }
    }
}
