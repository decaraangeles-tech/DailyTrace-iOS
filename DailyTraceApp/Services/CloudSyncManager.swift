import Foundation
import SwiftData

/// Local JSON backup & iCloud Drive automatic sync payload (iOS native format).
struct DailyTraceBackupPayload: Codable {
    var formatVersion: Int = 3
    var exportedAtMs: Int64
    var settings: UserSettings
    var trackPoints: [TrackPointDTO]
    var stayPoints: [StayPointDTO]
    var savedPlaces: [SavedPlaceDTO]
    var dailySteps: [DailyStepDTO]
}

struct TrackPointDTO: Codable {
    let recordId: String
    let date: String
    let timestampMs: Int64
    let latitude: Double
    let longitude: Double
    let accuracy: Double
    let speed: Double
    let bearing: Double
    let provider: String
    let activityType: String
    let stepCadenceSpm: Double
}

struct StayPointDTO: Codable {
    let recordId: String
    let date: String
    let centerLat: Double
    let centerLng: Double
    let startTimeMs: Int64
    let endTimeMs: Int64
    let durationMs: Int64
    let isOngoing: Bool
    let autoName: String
    let autoAddress: String
    let customName: String
    let note: String
    let geocodeResolved: Bool
}

struct SavedPlaceDTO: Codable {
    let recordId: String
    let name: String
    let note: String
    let latitude: Double
    let longitude: Double
    let radiusMeters: Double
    let createdAtMs: Int64
}

struct DailyStepDTO: Codable {
    let date: String
    let stepCount: Int
    let healthKitSteps: Int
    let healthKitDistanceMeters: Double
    let updatedAtMs: Int64
}

struct ImportSummary {
    let trackCount: Int
    let stayCount: Int
    let savedPlaceCount: Int
    let replaced: Bool
}

@MainActor
enum LocalBackupManager {
    static func buildPayload(context: ModelContext, settings: UserSettings) throws -> DailyTraceBackupPayload {
        let tracks = try context.fetch(FetchDescriptor<TrackPointRecord>())
        let stays = try context.fetch(FetchDescriptor<StayPointRecord>())
        let places = try context.fetch(FetchDescriptor<SavedPlaceRecord>())
        let steps = try context.fetch(FetchDescriptor<DailyStepRecord>())

        return DailyTraceBackupPayload(
            formatVersion: 3,
            exportedAtMs: Int64(Date().timeIntervalSince1970 * 1000),
            settings: settings,
            trackPoints: tracks.map {
                TrackPointDTO(
                    recordId: $0.recordId, date: $0.date, timestampMs: $0.timestampMs,
                    latitude: $0.latitude, longitude: $0.longitude, accuracy: $0.accuracy,
                    speed: $0.speed, bearing: $0.bearing, provider: $0.provider,
                    activityType: $0.activityType, stepCadenceSpm: $0.stepCadenceSpm
                )
            },
            stayPoints: stays.map {
                StayPointDTO(
                    recordId: $0.recordId, date: $0.date, centerLat: $0.centerLat,
                    centerLng: $0.centerLng, startTimeMs: $0.startTimeMs, endTimeMs: $0.endTimeMs,
                    durationMs: $0.durationMs, isOngoing: $0.isOngoing, autoName: $0.autoName,
                    autoAddress: $0.autoAddress, customName: $0.customName, note: $0.note,
                    geocodeResolved: $0.geocodeResolved
                )
            },
            savedPlaces: places.map {
                SavedPlaceDTO(
                    recordId: $0.recordId, name: $0.name, note: $0.note,
                    latitude: $0.latitude, longitude: $0.longitude, radiusMeters: $0.radiusMeters,
                    createdAtMs: $0.createdAtMs
                )
            },
            dailySteps: steps.map {
                DailyStepDTO(
                    date: $0.date, stepCount: $0.stepCount, healthKitSteps: $0.healthKitSteps,
                    healthKitDistanceMeters: $0.healthKitDistanceMeters, updatedAtMs: $0.updatedAtMs
                )
            }
        )
    }

    static func encodeBackupData(context: ModelContext, settings: UserSettings) throws -> Data {
        let payload = try buildPayload(context: context, settings: settings)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        return try encoder.encode(payload)
    }

    static func restore(from data: Data, context: ModelContext, replaceAll: Bool) throws -> (ImportSummary, UserSettings) {
        let payload = try JSONDecoder().decode(DailyTraceBackupPayload.self, from: data)
        if replaceAll {
            try context.delete(model: TrackPointRecord.self)
            try context.delete(model: StayPointRecord.self)
            try context.delete(model: SavedPlaceRecord.self)
            try context.delete(model: DailyStepRecord.self)
        }

        let existingTrackIds = Set((try? context.fetch(FetchDescriptor<TrackPointRecord>()).map(\.recordId)) ?? [])
        let existingStayIds = Set((try? context.fetch(FetchDescriptor<StayPointRecord>()).map(\.recordId)) ?? [])
        let existingPlaceIds = Set((try? context.fetch(FetchDescriptor<SavedPlaceRecord>()).map(\.recordId)) ?? [])
        let existingSteps = Dictionary(
            uniqueKeysWithValues: ((try? context.fetch(FetchDescriptor<DailyStepRecord>())) ?? []).map { ($0.date, $0) }
        )

        var insertedTracks = 0
        for t in payload.trackPoints where !existingTrackIds.contains(t.recordId) {
            context.insert(TrackPointRecord(
                recordId: t.recordId, date: t.date, timestampMs: t.timestampMs,
                latitude: t.latitude, longitude: t.longitude, accuracy: t.accuracy,
                speed: t.speed, bearing: t.bearing, provider: t.provider,
                activityType: t.activityType, stepCadenceSpm: t.stepCadenceSpm
            ))
            insertedTracks += 1
        }

        var insertedStays = 0
        for s in payload.stayPoints where !existingStayIds.contains(s.recordId) {
            context.insert(StayPointRecord(
                recordId: s.recordId, date: s.date, centerLat: s.centerLat, centerLng: s.centerLng,
                startTimeMs: s.startTimeMs, endTimeMs: s.endTimeMs, durationMs: s.durationMs,
                isOngoing: s.isOngoing, autoName: s.autoName, autoAddress: s.autoAddress,
                customName: s.customName, note: s.note, geocodeResolved: s.geocodeResolved
            ))
            insertedStays += 1
        }

        var insertedPlaces = 0
        for p in payload.savedPlaces where !existingPlaceIds.contains(p.recordId) {
            context.insert(SavedPlaceRecord(
                recordId: p.recordId, name: p.name, note: p.note,
                latitude: p.latitude, longitude: p.longitude, radiusMeters: p.radiusMeters,
                createdAtMs: p.createdAtMs
            ))
            insertedPlaces += 1
        }

        for st in payload.dailySteps {
            if let cur = existingSteps[st.date] {
                cur.stepCount = max(cur.stepCount, st.stepCount)
                cur.healthKitSteps = max(cur.healthKitSteps, st.healthKitSteps)
                cur.healthKitDistanceMeters = max(cur.healthKitDistanceMeters, st.healthKitDistanceMeters)
                cur.updatedAtMs = max(cur.updatedAtMs, st.updatedAtMs)
            } else {
                context.insert(DailyStepRecord(
                    date: st.date, stepCount: st.stepCount, healthKitSteps: st.healthKitSteps,
                    healthKitDistanceMeters: st.healthKitDistanceMeters, updatedAtMs: st.updatedAtMs
                ))
            }
        }

        try context.save()
        let summary = ImportSummary(
            trackCount: insertedTracks,
            stayCount: insertedStays,
            savedPlaceCount: insertedPlaces,
            replaced: replaceAll
        )
        return (summary, payload.settings)
    }
}

/// Automatic iCloud sync manager (SwiftData CloudKit + iCloud Drive ubiquity snapshot).
@MainActor
final class CloudSyncManager: ObservableObject {
    @Published var isICloudAvailable: Bool = false
    @Published var isSyncing: Bool = false
    @Published var statusMessage: String = "检测 iCloud 状态中..."
    @Published var lastSyncedDate: Date? = nil

    private let syncFileName = "DailyTrace_iCloud_AutoSync.json"

    init() {
        refreshAvailability()
    }

    func refreshAvailability() {
        isICloudAvailable = (FileManager.default.ubiquityIdentityToken != nil)
        if isICloudAvailable {
            statusMessage = "iCloud 自动同步已就绪"
        } else {
            statusMessage = "未登录 iCloud 或当前签名未开启 iCloud 权限"
        }
    }

    func syncNow(context: ModelContext, settings: UserSettings) async -> Int64? {
        refreshAvailability()
        guard isICloudAvailable else {
            statusMessage = "请先在系统设置登录 iCloud"
            return nil
        }

        isSyncing = true
        statusMessage = "正在与 iCloud 同步..."
        defer { isSyncing = false }

        do {
            // Pull & merge remote iCloud Drive snapshot if newer or has records from another device
            if let docURL = iCloudSyncFileURL(), FileManager.default.fileExists(atPath: docURL.path) {
                try? FileManager.default.startDownloadingUbiquitousItem(at: docURL)
                if let remoteData = try? Data(contentsOf: docURL) {
                    _ = try? LocalBackupManager.restore(from: remoteData, context: context, replaceAll: false)
                }
            }

            // Push merged state back to iCloud Drive ubiquity container
            let data = try LocalBackupManager.encodeBackupData(context: context, settings: settings)
            if let docURL = iCloudSyncFileURL() {
                try FileManager.default.createDirectory(at: docURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: docURL, options: .atomic)
            }

            let now = Date()
            lastSyncedDate = now
            statusMessage = "已与 iCloud 自动同步"
            return Int64(now.timeIntervalSince1970 * 1000)
        } catch {
            statusMessage = "iCloud 同步暂不可用：\(error.localizedDescription)"
            return nil
        }
    }

    private func iCloudSyncFileURL() -> URL? {
        guard let root = FileManager.default.url(forUbiquityContainerIdentifier: AppConstants.iCloudContainerId)
            ?? FileManager.default.url(forUbiquityContainerIdentifier: nil) else {
            return nil
        }
        return root.appendingPathComponent("Documents").appendingPathComponent(syncFileName)
    }
}
