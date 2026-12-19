import Foundation
import SwiftData
import SwiftUI
import WidgetKit
import Combine

enum AppTab: Hashable {
    case home
    case timeline
    case map
    case settings
}

enum MapDisplayMode: String, CaseIterable, Identifiable {
    case singleDay = "单日轨迹"
    case heatmap = "历史热力图"
    var id: String { rawValue }
}

@MainActor
final class MainViewModel: ObservableObject {
    // Navigation & UI state
    @Published var selectedTab: AppTab = .home
    @Published var selectedDate: String = DateFormatting.dayString()
    @Published var todayDate: String = DateFormatting.dayString()
    @Published var settings: UserSettings = UserSettings.load()
    @Published var toastMessage: String? = nil
    @Published var isBusy: Bool = false

    // Day data
    @Published var dayTrackPoints: [TrackPointRecord] = []
    @Published var dayStayPoints: [StayPointRecord] = []
    @Published var dayAnalysis: DayActivityAnalysis = .empty
    @Published var dayTimeline: [TimelineEntry] = []
    @Published var dayPhotos: [PhotoFootprintItem] = []
    @Published var recordedDates: Set<String> = []
    @Published var savedPlaces: [SavedPlaceRecord] = []

    // Map & Heatmap & City stats
    @Published var mapDisplayMode: MapDisplayMode = .singleDay
    @Published var heatmapRange: HeatmapRange = .month
    @Published var heatmapPoints: [RouteCoordinate] = []
    @Published var litCities: [CityRegionStat] = []

    // Services
    let locationManager = LocationTrackingManager()
    let healthKit = HealthKitManager()
    let liveActivity = LiveActivityManager()
    let cloudSync = CloudSyncManager()
    let photoService = PhotoFootprintService()
    let biometricLock = BiometricLockManager()

    private let placeResolver = PlaceNameResolver()
    private var modelContext: ModelContext?
    private var cancellables = Set<AnyCancellable>()
    private var toastTask: Task<Void, Never>?
    private var cloudSyncDebounceTask: Task<Void, Never>?

    var palette: AppThemePalette {
        AppThemePalette.make(settings: settings)
    }

    init() {
        wireLocationCallbacks()
        locationManager.updateStayConfig(
            radiusMeters: settings.stayRadiusMeters,
            thresholdMinutes: settings.stayThresholdMinutes
        )
        locationManager.$liveState
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)
    }

    func attach(context: ModelContext) {
        guard modelContext == nil else { return }
        modelContext = context
        if settings.faceIdLockEnabled {
            biometricLock.lockIfEnabled(true)
        }
        reloadMetadata()
        reloadSelectedDay()
        locationManager.refreshPermissionStatus()
        liveActivity.refreshStatus()

        if locationManager.permissionStatus.hasAnyLocation {
            locationManager.startTracking()
        }

        Task {
            await syncHealthKitForSelectedDay()
            if settings.iCloudAutoSyncEnabled {
                await triggerICloudSync(silent: true)
            }
        }
    }

    func onAppBecomeActive() {
        let nowDay = DateFormatting.dayString()
        if nowDay != todayDate {
            let wasOnToday = (selectedDate == todayDate)
            todayDate = nowDay
            if wasOnToday { selectedDate = nowDay }
        }
        locationManager.refreshPermissionStatus()
        locationManager.queryTodayPedometerSteps()
        liveActivity.refreshStatus()
        cloudSync.refreshAvailability()
        reloadMetadata()
        reloadSelectedDay()
        Task { await syncHealthKitForSelectedDay() }
    }

    func onAppBackgrounded() {
        if settings.faceIdLockEnabled {
            biometricLock.lockIfEnabled(true)
        }
        pushWidgetAndLiveActivitySnapshot()
    }

    // MARK: - Date Navigation

    func selectDate(_ date: String) {
        let clamped = min(date, todayDate)
        guard clamped != selectedDate else { return }
        selectedDate = clamped
        reloadSelectedDay()
        Task { await syncHealthKitForSelectedDay() }
    }

    func stepDate(by days: Int) {
        let next = DateFormatting.offsetDay(selectedDate, by: days)
        if next <= todayDate {
            selectDate(next)
        }
    }

    func jumpToToday() {
        selectDate(todayDate)
    }

    // MARK: - Reload Queries

    func reloadMetadata() {
        guard let ctx = modelContext else { return }
        do {
            let places = try ctx.fetch(FetchDescriptor<SavedPlaceRecord>(sortBy: [SortDescriptor(\.createdAtMs, order: .reverse)]))
            savedPlaces = places

            let trackDates = try ctx.fetch(FetchDescriptor<TrackPointRecord>()).map(\.date)
            let stayDates = try ctx.fetch(FetchDescriptor<StayPointRecord>()).map(\.date)
            recordedDates = Set(trackDates).union(stayDates)
        } catch {
            // Keep prior state
        }
    }

    func reloadSelectedDay() {
        guard let ctx = modelContext else { return }
        let day = selectedDate
        do {
            let tracks = try ctx.fetch(FetchDescriptor<TrackPointRecord>(
                predicate: #Predicate { $0.date == day },
                sortBy: [SortDescriptor(\.timestampMs, order: .forward)]
            ))
            let stays = try ctx.fetch(FetchDescriptor<StayPointRecord>(
                predicate: #Predicate { $0.date == day },
                sortBy: [SortDescriptor(\.startTimeMs, order: .forward)]
            ))
            let stepRecords = try ctx.fetch(FetchDescriptor<DailyStepRecord>(
                predicate: #Predicate { $0.date == day }
            ))

            dayTrackPoints = tracks
            dayStayPoints = stays

            let hwSteps = max(
                stepRecords.first?.effectiveSteps ?? 0,
                day == todayDate ? locationManager.liveState.todayPedometerSteps : 0
            )
            let coords = tracks.map {
                RouteCoordinate(
                    latitude: $0.latitude,
                    longitude: $0.longitude,
                    timestampMs: $0.timestampMs,
                    speed: $0.speed,
                    accuracy: $0.accuracy,
                    stepCadenceSpm: $0.stepCadenceSpm,
                    motionHint: $0.activityType
                )
            }
            let analysis = ActivityClassifier.analyzeDay(rawPoints: coords, hardwareSteps: hwSteps)
            dayAnalysis = analysis
            dayTimeline = buildTimeline(stays: stays, segments: analysis.coloredSegments)

            if settings.photoOnMapEnabled {
                dayPhotos = photoService.fetchPhotos(for: day)
            } else {
                dayPhotos = []
            }

            retryUnresolvedStayGeocoding(stays)

            if day == todayDate {
                pushWidgetAndLiveActivitySnapshot()
            }
        } catch {
            dayAnalysis = .empty
            dayTimeline = []
        }
    }

    func reloadHeatmapAndCities() {
        guard let ctx = modelContext else { return }
        let cutoffDate: String?
        switch heatmapRange {
        case .week: cutoffDate = DateFormatting.offsetDay(todayDate, by: -6)
        case .month: cutoffDate = DateFormatting.offsetDay(todayDate, by: -29)
        case .year: cutoffDate = DateFormatting.offsetDay(todayDate, by: -364)
        case .all: cutoffDate = nil
        }

        do {
            let allTracks = try ctx.fetch(FetchDescriptor<TrackPointRecord>(sortBy: [SortDescriptor(\.timestampMs)]))
            let filteredTracks = allTracks.filter { cutoffDate == nil || $0.date >= cutoffDate! }
            // Downsample stride for smooth high-density heatmap rendering
            let strideStep = max(1, filteredTracks.count / 4000)
            heatmapPoints = filteredTracks.enumerated().compactMap { idx, pt in
                guard idx % strideStep == 0 else { return nil }
                return RouteCoordinate(
                    latitude: pt.latitude, longitude: pt.longitude, timestampMs: pt.timestampMs,
                    speed: pt.speed, accuracy: pt.accuracy, stepCadenceSpm: pt.stepCadenceSpm, motionHint: pt.activityType
                )
            }

            let allStays = try ctx.fetch(FetchDescriptor<StayPointRecord>())
            let filteredStays = allStays.filter { cutoffDate == nil || $0.date >= cutoffDate! }
            var cityMap: [String: (count: Int, duration: Int64)] = [:]
            for s in filteredStays {
                let region = extractCityRegion(from: s.autoAddress, fallback: s.displayName)
                guard !region.isEmpty, region != "停留地点" else { continue }
                let cur = cityMap[region] ?? (0, 0)
                cityMap[region] = (cur.count + 1, cur.duration + s.durationMs)
            }
            litCities = cityMap
                .map { CityRegionStat(name: $0.key, visitCount: $0.value.count, totalDurationMs: $0.value.duration) }
                .sorted { $0.visitCount > $1.visitCount }
        } catch {
            heatmapPoints = []
            litCities = []
        }
    }

    private func extractCityRegion(from address: String, fallback: String) -> String {
        guard !address.isEmpty else { return fallback }
        // Match Chinese city / district pattern e.g. "上海市徐汇区" -> "上海市·徐汇区"
        if let range = address.range(of: "[^省]+?(市|自治州|盟)([^市区县]+?(区|县|市))?", options: .regularExpression) {
            return String(address[range])
        }
        return String(address.prefix(12))
    }

    private func buildTimeline(stays: [StayPointRecord], segments: [ColoredRouteSegment]) -> [TimelineEntry] {
        var entries: [TimelineEntry] = stays.map { .stay($0) }
        // Only include meaningful move segments (>= 40m) between stays
        for seg in segments where seg.distanceMeters >= 40 {
            entries.append(.move(seg))
        }
        return entries.sorted { $0.startTimeMs < $1.startTimeMs }
    }

    // MARK: - Settings & Theme Mutations

    func updateSettings(_ mutate: (inout UserSettings) -> Void) {
        mutate(&settings)
        settings.save()
        locationManager.updateStayConfig(
            radiusMeters: settings.stayRadiusMeters,
            thresholdMinutes: settings.stayThresholdMinutes
        )
        if !settings.liveActivityEnabled {
            liveActivity.endAll()
        }
        if !settings.photoOnMapEnabled {
            dayPhotos = []
        } else {
            dayPhotos = photoService.fetchPhotos(for: selectedDate)
        }
        pushWidgetAndLiveActivitySnapshot(forceLiveActivity: true)
        scheduleAutoICloudSync()
    }

    func selectThemePreset(_ id: String) {
        updateSettings {
            $0.themePresetId = id
            $0.customAccentArgb = nil
        }
    }

    func setCustomHue(_ hue: Double) {
        updateSettings {
            $0.customAccentArgb = Color.argbFromHue(hue)
        }
    }

    // MARK: - Stay Point Naming & Saved Places

    func updateStayCustomName(_ stay: StayPointRecord, newName: String, note: String, saveAsFrequentPlace: Bool) {
        guard let ctx = modelContext else { return }
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        stay.customName = trimmed
        stay.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if saveAsFrequentPlace && !trimmed.isEmpty {
            if let existing = findMatchingSavedPlace(lat: stay.centerLat, lng: stay.centerLng) {
                existing.name = trimmed
                existing.note = stay.note
            } else {
                ctx.insert(SavedPlaceRecord(
                    name: trimmed,
                    note: stay.note,
                    latitude: stay.centerLat,
                    longitude: stay.centerLng,
                    radiusMeters: max(60.0, settings.stayRadiusMeters)
                ))
            }
            emitToast("已保存地点名称「\(trimmed)」并加入常用地点")
        } else {
            emitToast("地点名称已更新")
        }
        try? ctx.save()
        reloadMetadata()
        reloadSelectedDay()
        scheduleAutoICloudSync()
    }

    func deleteSavedPlace(_ place: SavedPlaceRecord) {
        guard let ctx = modelContext else { return }
        ctx.delete(place)
        try? ctx.save()
        emitToast("已移除常用地点")
        reloadMetadata()
        scheduleAutoICloudSync()
    }

    func findMatchingSavedPlace(lat: Double, lng: Double) -> SavedPlaceRecord? {
        savedPlaces.first { place in
            GeoMath.distanceMeters(lat1: lat, lng1: lng, lat2: place.latitude, lng2: place.longitude) <= place.radiusMeters
        }
    }

    // MARK: - Data Management, GPX Export & Backups

    func deleteSelectedDayData() {
        guard let ctx = modelContext else { return }
        let day = selectedDate
        do {
            try ctx.delete(model: TrackPointRecord.self, where: #Predicate { $0.date == day })
            try ctx.delete(model: StayPointRecord.self, where: #Predicate { $0.date == day })
            try ctx.delete(model: DailyStepRecord.self, where: #Predicate { $0.date == day })
            try ctx.save()
            emitToast("已删除 \(day) 的足迹记录")
            reloadMetadata()
            reloadSelectedDay()
            scheduleAutoICloudSync()
        } catch {
            emitToast("删除失败：\(error.localizedDescription)")
        }
    }

    func clearAllLocalData() {
        guard let ctx = modelContext else { return }
        do {
            try ctx.delete(model: TrackPointRecord.self)
            try ctx.delete(model: StayPointRecord.self)
            try ctx.delete(model: SavedPlaceRecord.self)
            try ctx.delete(model: DailyStepRecord.self)
            try ctx.save()
            emitToast("已清空全部本地足迹数据")
            reloadMetadata()
            reloadSelectedDay()
        } catch {
            emitToast("清空失败：\(error.localizedDescription)")
        }
    }

    func buildSelectedDayGpxFile() -> URL? {
        let coords = dayTrackPoints.map {
            RouteCoordinate(
                latitude: $0.latitude, longitude: $0.longitude, timestampMs: $0.timestampMs,
                speed: $0.speed, accuracy: $0.accuracy, stepCadenceSpm: $0.stepCadenceSpm, motionHint: $0.activityType
            )
        }
        guard !coords.isEmpty || !dayStayPoints.isEmpty else {
            emitToast("\(selectedDate) 暂无可导出的轨迹数据")
            return nil
        }
        let xml = GpxExporter.generateGpx(
            date: selectedDate,
            points: coords,
            stays: dayStayPoints,
            privacySavedPlaces: settings.privacyBlurExportEnabled ? savedPlaces : [],
            privacyBlurRadiusMeters: settings.privacyBlurExportEnabled ? settings.privacyBlurRadiusMeters : 0
        )
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("DailyTrace_\(selectedDate).gpx")
        do {
            try xml.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            emitToast("导出 GPX 失败：\(error.localizedDescription)")
            return nil
        }
    }

    func buildLocalBackupFile() -> URL? {
        guard let ctx = modelContext else { return nil }
        do {
            let data = try LocalBackupManager.encodeBackupData(context: ctx, settings: settings)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("DailyTrace_Backup_\(todayDate).json")
            try data.write(to: url, options: .atomic)
            emitToast("完整本地备份导出成功")
            return url
        } catch {
            emitToast("导出备份失败：\(error.localizedDescription)")
            return nil
        }
    }

    func importLocalBackup(from url: URL, replaceAll: Bool) {
        guard let ctx = modelContext else { return }
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let (summary, restoredSettings) = try LocalBackupManager.restore(from: data, context: ctx, replaceAll: replaceAll)
            settings = restoredSettings
            settings.save()
            reloadMetadata()
            reloadSelectedDay()
            emitToast("恢复成功：\(summary.trackCount) 个轨迹点，\(summary.stayCount) 处停留")
        } catch {
            emitToast("导入备份失败：\(error.localizedDescription)")
        }
    }

    // MARK: - HealthKit & iCloud Sync

    func syncHealthKitForSelectedDay() async {
        guard settings.healthKitEnabled, healthKit.isAvailable, let ctx = modelContext else { return }
        let day = selectedDate
        if let metrics = await healthKit.fetchDayMetrics(for: day) {
            upsertDailyStep(date: day, hardwareSteps: nil, hkSteps: metrics.steps, hkDistance: metrics.distanceMeters, context: ctx)
            reloadSelectedDay()
        }
    }

    func requestHealthKitAccess() {
        Task {
            let ok = await healthKit.requestAuthorization()
            locationManager.permissionStatus.healthKitAuthorized = ok
            if ok {
                await syncHealthKitForSelectedDay()
                emitToast("已连接 Apple 健康步数同步")
            } else {
                emitToast("未获得 Apple 健康读取权限")
            }
        }
    }

    func triggerICloudSync(silent: Bool = false) async {
        guard let ctx = modelContext else { return }
        if let ts = await cloudSync.syncNow(context: ctx, settings: settings) {
            settings.lastICloudSyncTimeMs = ts
            settings.save()
            reloadMetadata()
            reloadSelectedDay()
            if !silent { emitToast("已完成 iCloud 自动同步") }
        } else if !silent {
            emitToast(cloudSync.statusMessage)
        }
    }

    private func scheduleAutoICloudSync() {
        guard settings.iCloudAutoSyncEnabled else { return }
        cloudSyncDebounceTask?.cancel()
        cloudSyncDebounceTask = Task {
            try? await Task.sleep(nanoseconds: 12_000_000_000)
            guard !Task.isCancelled else { return }
            await triggerICloudSync(silent: true)
        }
    }

    // MARK: - Location Manager Callbacks

    private func wireLocationCallbacks() {
        locationManager.onTrackPoint = { [weak self] record in
            guard let self, let ctx = self.modelContext else { return }
            ctx.insert(record)
            try? ctx.save()
            self.recordedDates.insert(record.date)
            if record.date == self.selectedDate {
                self.reloadSelectedDay()
            }
            self.scheduleAutoICloudSync()
        }

        locationManager.onStayEvent = { [weak self] event in
            self?.handleStayEvent(event)
        }

        locationManager.onPedometerStepsUpdated = { [weak self] day, steps in
            guard let self, let ctx = self.modelContext else { return }
            self.upsertDailyStep(date: day, hardwareSteps: steps, hkSteps: nil, hkDistance: nil, context: ctx)
            if day == self.selectedDate {
                self.reloadSelectedDay()
            }
        }

        locationManager.onLivePlaceNeedsResolve = { [weak self] lat, lng in
            guard let self else { return }
            if let saved = self.findMatchingSavedPlace(lat: lat, lng: lng) {
                self.locationManager.liveState.currentPlaceLabel = saved.name
                return
            }
            Task {
                if let resolved = await self.placeResolver.resolve(lat: lat, lng: lng) {
                    self.locationManager.liveState.currentPlaceLabel = resolved.title
                    self.pushWidgetAndLiveActivitySnapshot()
                }
            }
        }
    }

    private func handleStayEvent(_ event: StayDetectionEvent) {
        guard let ctx = modelContext else { return }
        switch event {
        case let .confirmed(date, lat, lng, startMs, endMs, durMs):
            let matched = findMatchingSavedPlace(lat: lat, lng: lng)
            let stay = StayPointRecord(
                date: date,
                centerLat: lat,
                centerLng: lng,
                startTimeMs: startMs,
                endTimeMs: endMs,
                durationMs: durMs,
                isOngoing: true,
                autoName: matched?.name ?? "",
                autoAddress: "",
                customName: matched?.name ?? "",
                note: matched?.note ?? "",
                geocodeResolved: matched != nil
            )
            ctx.insert(stay)
            try? ctx.save()
            locationManager.attachConfirmedStayId(stay.recordId)
            locationManager.updateActiveStayDisplay(title: stay.displayName, durationMs: durMs)
            recordedDates.insert(date)
            if matched == nil {
                resolveStayAsync(stay)
            }
            if date == selectedDate { reloadSelectedDay() }

        case let .updated(stayId, endMs, durMs):
            if let stay = fetchStay(byId: stayId, context: ctx) {
                stay.endTimeMs = endMs
                stay.durationMs = durMs
                stay.isOngoing = true
                try? ctx.save()
                locationManager.updateActiveStayDisplay(title: stay.displayName, durationMs: durMs)
                if stay.date == selectedDate { reloadSelectedDay() }
            }

        case let .ended(stayId, endMs, durMs):
            if let stay = fetchStay(byId: stayId, context: ctx) {
                stay.endTimeMs = endMs
                stay.durationMs = durMs
                stay.isOngoing = false
                try? ctx.save()
                locationManager.updateActiveStayDisplay(title: nil, durationMs: 0)
                if stay.date == selectedDate { reloadSelectedDay() }
                scheduleAutoICloudSync()
            }
        }
    }

    private func fetchStay(byId id: String, context: ModelContext) -> StayPointRecord? {
        try? context.fetch(FetchDescriptor<StayPointRecord>(predicate: #Predicate { $0.recordId == id })).first
    }

    private func retryUnresolvedStayGeocoding(_ stays: [StayPointRecord]) {
        for stay in stays where !stay.geocodeResolved {
            resolveStayAsync(stay)
        }
    }

    private func resolveStayAsync(_ stay: StayPointRecord) {
        Task {
            if let resolved = await placeResolver.resolve(lat: stay.centerLat, lng: stay.centerLng) {
                stay.autoName = resolved.title
                stay.autoAddress = resolved.address
                stay.geocodeResolved = true
                try? modelContext?.save()
                if stay.date == selectedDate {
                    reloadSelectedDay()
                }
            }
        }
    }

    private func upsertDailyStep(date: String, hardwareSteps: Int?, hkSteps: Int?, hkDistance: Double?, context: ModelContext) {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        if let existing = try? context.fetch(FetchDescriptor<DailyStepRecord>(predicate: #Predicate { $0.date == date })).first {
            if let h = hardwareSteps { existing.stepCount = max(existing.stepCount, h) }
            if let hk = hkSteps { existing.healthKitSteps = max(existing.healthKitSteps, hk) }
            if let hd = hkDistance { existing.healthKitDistanceMeters = max(existing.healthKitDistanceMeters, hd) }
            existing.updatedAtMs = nowMs
        } else {
            context.insert(DailyStepRecord(
                date: date,
                stepCount: hardwareSteps ?? 0,
                healthKitSteps: hkSteps ?? 0,
                healthKitDistanceMeters: hkDistance ?? 0,
                updatedAtMs: nowMs
            ))
        }
        try? context.save()
    }

    // MARK: - WidgetKit & Live Activity Snapshot Sync

    func pushWidgetAndLiveActivitySnapshot(forceLiveActivity: Bool = false) {
        guard selectedDate == todayDate else { return }

        // Compress route points to <= 90 lightweight points for Widget Canvas rendering
        let allSegPts = dayAnalysis.coloredSegments.flatMap { seg in
            seg.points.map { WidgetRoutePoint(lat: $0.latitude, lng: $0.longitude, modeRaw: seg.mode.rawValue) }
        }
        let strideVal = max(1, allSegPts.count / 90)
        let compactRoute = allSegPts.enumerated().compactMap { $0.offset % strideVal == 0 ? $0.element : nil }

        let staySummaries = dayStayPoints.suffix(4).map {
            WidgetStaySummary(
                id: $0.recordId,
                title: $0.displayName,
                timeRange: $0.formattedTimeRange,
                durationText: $0.formattedDuration,
                isOngoing: $0.isOngoing
            )
        }

        let live = locationManager.liveState
        let snap = SharedDaySnapshot(
            date: todayDate,
            totalDistanceMeters: dayAnalysis.totalDistanceMeters,
            walkingDistanceMeters: dayAnalysis.walkingDistanceMeters,
            totalSteps: dayAnalysis.totalSteps,
            activeSpanMs: dayAnalysis.activeSpanMs,
            isTracking: live.isTracking,
            isStationary: live.isStationary,
            currentPlaceLabel: live.currentPlaceLabel.isEmpty ? (dayStayPoints.last?.displayName ?? "足迹记录中") : live.currentPlaceLabel,
            activeStayTitle: live.activeStayTitle ?? dayStayPoints.last(where: { $0.isOngoing })?.displayName,
            activeStayDurationMs: live.activeStayDurationMs > 0 ? live.activeStayDurationMs : (dayStayPoints.last(where: { $0.isOngoing })?.durationMs ?? 0),
            stayCount: dayStayPoints.count,
            accentArgb: settings.resolvedAccentArgb,
            darkMode: settings.darkMode,
            simplifiedRoute: compactRoute,
            recentStays: staySummaries,
            updatedAtMs: Int64(Date().timeIntervalSince1970 * 1000)
        )
        SharedDaySnapshot.save(snap)
        WidgetCenter.shared.reloadTimelines(ofKind: AppConstants.widgetKind)

        if settings.liveActivityEnabled && live.isTracking {
            liveActivity.startOrUpdate(
                dateString: todayDate,
                totalDistanceMeters: snap.totalDistanceMeters,
                totalSteps: snap.totalSteps,
                currentPlaceLabel: snap.currentPlaceLabel,
                activeStayTitle: snap.activeStayTitle,
                activeStayDurationMs: snap.activeStayDurationMs,
                isStationary: snap.isStationary,
                accentArgb: snap.accentArgb,
                force: forceLiveActivity
            )
        }
    }

    func emitToast(_ msg: String) {
        toastMessage = msg
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) {
                toastMessage = nil
            }
        }
    }
}
