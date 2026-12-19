import Foundation
import SwiftUI

struct ThemePreset: Identifiable, Hashable {
    let id: String
    let label: String
    let argb: UInt32

    var color: Color { Color(argb: argb) }

    static let defaults: [ThemePreset] = [
        ThemePreset(id: "emerald_mint", label: "鲜活薄荷", argb: 0xFF10B981),
        ThemePreset(id: "ocean_blue",   label: "冰川电蓝", argb: 0xFF2563EB),
        ThemePreset(id: "hyper_coral",  label: "元气珊瑚", argb: 0xFFFF5A5F),
        ThemePreset(id: "solar_amber",  label: "炫彩琥珀", argb: 0xFFF59E0B),
        ThemePreset(id: "mist_purple",  label: "迷雾电紫", argb: 0xFF8B5CF6),
        ThemePreset(id: "volt_lime",    label: "荧光青柠", argb: 0xFF84CC16),
    ]

    static func resolve(id: String) -> ThemePreset {
        defaults.first(where: { $0.id == id }) ?? defaults[0]
    }
}

struct UserSettings: Codable, Equatable {
    var darkMode: Bool = false
    var themePresetId: String = "emerald_mint"
    var customAccentArgb: UInt32? = nil
    var stayThresholdMinutes: Int = 5
    var stayRadiusMeters: Double = 60.0
    var showMapLabels: Bool = true
    var healthKitEnabled: Bool = true
    var liveActivityEnabled: Bool = true
    var iCloudAutoSyncEnabled: Bool = true
    var lastICloudSyncTimeMs: Int64 = 0
    var photoOnMapEnabled: Bool = true
    var faceIdLockEnabled: Bool = false
    var privacyBlurExportEnabled: Bool = true
    var privacyBlurRadiusMeters: Double = 500.0

    var resolvedAccentArgb: UInt32 {
        customAccentArgb ?? ThemePreset.resolve(id: themePresetId).argb
    }

    var accentColor: Color {
        Color(argb: resolvedAccentArgb)
    }

    static func load() -> UserSettings {
        let store = UserDefaults(suiteName: AppConstants.appGroupId) ?? .standard
        guard let data = store.data(forKey: AppConstants.settingsDefaultsKey),
              let decoded = try? JSONDecoder().decode(UserSettings.self, from: data) else {
            return UserSettings()
        }
        return decoded
    }

    func save() {
        let store = UserDefaults(suiteName: AppConstants.appGroupId) ?? .standard
        if let data = try? JSONEncoder().encode(self) {
            store.set(data, forKey: AppConstants.settingsDefaultsKey)
        }
    }
}

// MARK: - Shared Snapshot for WidgetKit & Live Activities

struct WidgetRoutePoint: Codable, Hashable {
    let lat: Double
    let lng: Double
    let modeRaw: String
}

struct WidgetStaySummary: Codable, Hashable, Identifiable {
    let id: String
    let title: String
    let timeRange: String
    let durationText: String
    let isOngoing: Bool
}

struct SharedDaySnapshot: Codable {
    let date: String
    let totalDistanceMeters: Double
    let walkingDistanceMeters: Double
    let totalSteps: Int
    let activeSpanMs: Int64
    let isTracking: Bool
    let isStationary: Bool
    let currentPlaceLabel: String
    let activeStayTitle: String?
    let activeStayDurationMs: Int64
    let stayCount: Int
    let accentArgb: UInt32
    let darkMode: Bool
    let simplifiedRoute: [WidgetRoutePoint]
    let recentStays: [WidgetStaySummary]
    let updatedAtMs: Int64

    static let placeholder = SharedDaySnapshot(
        date: DateFormatting.dayString(),
        totalDistanceMeters: 4820,
        walkingDistanceMeters: 3150,
        totalSteps: 6420,
        activeSpanMs: 5_400_000,
        isTracking: true,
        isStationary: false,
        currentPlaceLabel: "科技园 · 移动中",
        activeStayTitle: nil,
        activeStayDurationMs: 0,
        stayCount: 3,
        accentArgb: 0xFF10B981,
        darkMode: false,
        simplifiedRoute: [
            WidgetRoutePoint(lat: 31.2304, lng: 121.4737, modeRaw: "WALK"),
            WidgetRoutePoint(lat: 31.2320, lng: 121.4765, modeRaw: "WALK"),
            WidgetRoutePoint(lat: 31.2355, lng: 121.4810, modeRaw: "CYCLE"),
            WidgetRoutePoint(lat: 31.2388, lng: 121.4842, modeRaw: "CYCLE"),
            WidgetRoutePoint(lat: 31.2402, lng: 121.4885, modeRaw: "WALK"),
        ],
        recentStays: [
            WidgetStaySummary(id: "1", title: "家", timeRange: "00:00 - 08:25", durationText: "8 小时 25 分钟", isOngoing: false),
            WidgetStaySummary(id: "2", title: "软件园", timeRange: "08:52 - 现在", durationText: "3 小时 10 分钟", isOngoing: true),
        ],
        updatedAtMs: Int64(Date().timeIntervalSince1970 * 1000)
    )

    static func save(_ snapshot: SharedDaySnapshot) {
        guard let url = snapshotURL() else { return }
        if let data = try? JSONEncoder().encode(snapshot) {
            try? data.write(to: url, options: .atomic)
        }
    }

    static func load() -> SharedDaySnapshot? {
        guard let url = snapshotURL(),
              let data = try? Data(contentsOf: url),
              let snap = try? JSONDecoder().decode(SharedDaySnapshot.self, from: data) else {
            return nil
        }
        return snap
    }

    private static func snapshotURL() -> URL? {
        let base = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppConstants.appGroupId)
            ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        return base?.appendingPathComponent(AppConstants.sharedSnapshotFile)
    }
}
