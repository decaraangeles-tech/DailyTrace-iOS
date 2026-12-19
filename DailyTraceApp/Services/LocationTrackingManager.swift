import Foundation
import CoreLocation
import CoreMotion
import Combine

struct LiveTrackingState: Equatable {
    var isTracking: Bool = false
    var isStationary: Bool = false
    var latitude: Double? = nil
    var longitude: Double? = nil
    var accuracy: Double = 0
    var speedKmh: Double = 0
    var currentPlaceLabel: String = ""
    var activeStayTitle: String? = nil
    var activeStayDurationMs: Int64 = 0
    var lastUpdateMs: Int64 = 0
    var currentMotionHint: String = "WALK"
    var currentCadenceSpm: Double = 0
    var todayPedometerSteps: Int = 0
}

struct BackgroundPermissionStatus: Equatable {
    var authorizationStatus: CLAuthorizationStatus = .notDetermined
    var isPreciseAccuracy: Bool = false
    var motionAuthorized: Bool = false
    var healthKitAuthorized: Bool = false
    var liveActivitiesEnabled: Bool = false

    var hasAlwaysLocation: Bool { authorizationStatus == .authorizedAlways }
    var hasAnyLocation: Bool { authorizationStatus == .authorizedAlways || authorizationStatus == .authorizedWhenInUse }
    var isFullyReady: Bool { hasAlwaysLocation && isPreciseAccuracy && motionAuthorized }
}

/// CoreLocation + CoreMotion adaptive background footprint tracker.
@MainActor
final class LocationTrackingManager: NSObject, ObservableObject {
    @Published var liveState = LiveTrackingState()
    @Published var permissionStatus = BackgroundPermissionStatus()

    var onTrackPoint: ((TrackPointRecord) -> Void)?
    var onStayEvent: ((StayDetectionEvent) -> Void)?
    var onPedometerStepsUpdated: ((String, Int) -> Void)?
    var onLivePlaceNeedsResolve: ((Double, Double) -> Void)?

    private let locationManager = CLLocationManager()
    private let pedometer = CMPedometer()
    private let motionActivityManager = CMMotionActivityManager()
    private let stayDetector = StayPointDetector()

    private var lastSavedLocation: CLLocation?
    private var lastBearing: Double?
    private var lastStationaryCheckTime: Date = Date()
    private var lastPlaceResolveCoord: CLLocation?

    // Thresholds ported & refined from Android DailyTrace v2.7.0
    private let maxMovingAccuracy: Double = 45.0
    private let minRecordDistanceMeters: Double = 6.0
    private let turnRecordDistanceMeters: Double = 3.5
    private let turnAngleThresholdDeg: Double = 28.0
    private let stationaryRadiusMeters: Double = 22.0
    private let stationaryConfirmSeconds: TimeInterval = 180.0

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.distanceFilter = 5.0
        locationManager.activityType = .otherNavigation
        locationManager.pausesLocationUpdatesAutomatically = false
        refreshPermissionStatus()
    }

    func updateStayConfig(radiusMeters: Double, thresholdMinutes: Int) {
        stayDetector.updateConfig(radiusMeters: radiusMeters, minDurationMinutes: thresholdMinutes)
    }

    func attachConfirmedStayId(_ id: String) {
        stayDetector.attachConfirmedStayId(id)
    }

    func updateActiveStayDisplay(title: String?, durationMs: Int64) {
        liveState.activeStayTitle = title
        liveState.activeStayDurationMs = durationMs
        if let t = title, !t.isEmpty {
            liveState.currentPlaceLabel = t
        }
    }

    func refreshPermissionStatus() {
        permissionStatus.authorizationStatus = locationManager.authorizationStatus
        permissionStatus.isPreciseAccuracy = (locationManager.accuracyAuthorization == .fullAccuracy)
        permissionStatus.motionAuthorized = (CMMotionActivityManager.authorizationStatus() == .authorized)
    }

    func requestLocationPermissions() {
        switch locationManager.authorizationStatus {
        case .notDetermined:
            locationManager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse:
            locationManager.requestAlwaysAuthorization()
        default:
            break
        }
        refreshPermissionStatus()
    }

    func requestMotionPermission() {
        guard CMPedometer.isStepCountingAvailable() else { return }
        let start = Calendar.current.startOfDay(for: Date())
        pedometer.queryPedometerData(from: start, to: Date()) { [weak self] data, _ in
            Task { @MainActor in
                self?.refreshPermissionStatus()
                if let steps = data?.numberOfSteps.intValue {
                    self?.liveState.todayPedometerSteps = steps
                    self?.onPedometerStepsUpdated?(DateFormatting.dayString(), steps)
                }
            }
        }
    }

    func startTracking() {
        refreshPermissionStatus()
        guard permissionStatus.hasAnyLocation else {
            requestLocationPermissions()
            return
        }
        // Enable background location only if Info.plist supports it (always true in our app)
        locationManager.allowsBackgroundLocationUpdates = true
        locationManager.showsBackgroundLocationIndicator = true
        locationManager.startUpdatingLocation()
        locationManager.startMonitoringVisits()
        locationManager.startMonitoringSignificantLocationChanges()
        startMotionSensors()
        liveState.isTracking = true
    }

    func stopTracking() {
        locationManager.stopUpdatingLocation()
        locationManager.stopMonitoringVisits()
        locationManager.stopMonitoringSignificantLocationChanges()
        pedometer.stopUpdates()
        motionActivityManager.stopActivityUpdates()
        liveState.isTracking = false
    }

    func queryTodayPedometerSteps() {
        guard CMPedometer.isStepCountingAvailable() else { return }
        let start = Calendar.current.startOfDay(for: Date())
        pedometer.queryPedometerData(from: start, to: Date()) { [weak self] data, _ in
            guard let steps = data?.numberOfSteps.intValue else { return }
            Task { @MainActor in
                self?.liveState.todayPedometerSteps = steps
                self?.onPedometerStepsUpdated?(DateFormatting.dayString(), steps)
            }
        }
    }

    private func startMotionSensors() {
        if CMPedometer.isStepCountingAvailable() {
            let startOfDay = Calendar.current.startOfDay(for: Date())
            pedometer.startUpdates(from: startOfDay) { [weak self] data, _ in
                guard let data else { return }
                let steps = data.numberOfSteps.intValue
                let cadenceSpm = (data.currentCadence?.doubleValue ?? 0) * 60.0
                Task { @MainActor in
                    guard let self else { return }
                    self.liveState.todayPedometerSteps = steps
                    if cadenceSpm > 0 {
                        self.liveState.currentCadenceSpm = cadenceSpm
                    }
                    self.onPedometerStepsUpdated?(DateFormatting.dayString(), steps)
                }
            }
        }

        if CMMotionActivityManager.isActivityAvailable() {
            motionActivityManager.startActivityUpdates(to: .main) { [weak self] activity in
                guard let self, let activity else { return }
                if activity.automotive {
                    self.liveState.currentMotionHint = "DRIVE"
                } else if activity.cycling {
                    self.liveState.currentMotionHint = "CYCLE"
                } else if activity.running {
                    self.liveState.currentMotionHint = "RUN"
                } else if activity.walking {
                    self.liveState.currentMotionHint = "WALK"
                }
            }
        }
    }

    private func switchSamplingMode(stationary: Bool) {
        guard liveState.isStationary != stationary else { return }
        liveState.isStationary = stationary
        if stationary {
            locationManager.desiredAccuracy = kCLLocationAccuracyHundredMeters
            locationManager.distanceFilter = 25.0
        } else {
            locationManager.desiredAccuracy = kCLLocationAccuracyBest
            locationManager.distanceFilter = 5.0
        }
    }

    private func handleIncomingLocation(_ loc: CLLocation) {
        guard loc.horizontalAccuracy >= 0, loc.horizontalAccuracy <= maxMovingAccuracy else { return }
        let nowMs = Int64(loc.timestamp.timeIntervalSince1970 * 1000)
        let speedMps = max(0, loc.speed)

        liveState.latitude = loc.coordinate.latitude
        liveState.longitude = loc.coordinate.longitude
        liveState.accuracy = loc.horizontalAccuracy
        liveState.speedKmh = speedMps * 3.6
        liveState.lastUpdateMs = nowMs

        // Stay point detection on every valid fix
        if let stayEvent = stayDetector.onLocation(
            lat: loc.coordinate.latitude,
            lng: loc.coordinate.longitude,
            accuracy: loc.horizontalAccuracy,
            timestampMs: nowMs
        ) {
            onStayEvent?(stayEvent)
        }

        // Resolve live place label when moving > 120m from last resolved coordinate
        if lastPlaceResolveCoord == nil || loc.distance(from: lastPlaceResolveCoord!) > 120 {
            lastPlaceResolveCoord = loc
            onLivePlaceNeedsResolve?(loc.coordinate.latitude, loc.coordinate.longitude)
        }

        // Adaptive persistence & stationary mode switching
        var shouldPersist = false
        if let prev = lastSavedLocation {
            let dist = loc.distance(from: prev)
            let dt = max(0.5, loc.timestamp.timeIntervalSince(prev.timestamp))
            let impliedSpeed = dist / dt

            // Reject impossible GPS teleport glitches
            if impliedSpeed > GeoMath.maxPlausibleSpeedMps && dist > 120 {
                return
            }

            if dist <= stationaryRadiusMeters && speedMps < 0.7 {
                if loc.timestamp.timeIntervalSince(lastStationaryCheckTime) >= stationaryConfirmSeconds {
                    switchSamplingMode(stationary: true)
                }
            } else {
                lastStationaryCheckTime = loc.timestamp
                switchSamplingMode(stationary: false)
            }

            let bearing = GeoMath.bearingDegrees(
                lat1: prev.coordinate.latitude, lng1: prev.coordinate.longitude,
                lat2: loc.coordinate.latitude, lng2: loc.coordinate.longitude
            )
            let turned = lastBearing.map { GeoMath.angleDiffDegrees($0, bearing) >= turnAngleThresholdDeg } ?? false

            if dist >= minRecordDistanceMeters || (turned && dist >= turnRecordDistanceMeters) || dt >= 90.0 {
                shouldPersist = true
                lastBearing = bearing
            }
        } else {
            shouldPersist = true
            lastStationaryCheckTime = loc.timestamp
        }

        if shouldPersist {
            lastSavedLocation = loc
            let mode = ActivityClassifier.classifySample(
                speedMps: speedMps,
                cadenceSpm: liveState.currentCadenceSpm,
                motionHint: liveState.currentMotionHint
            )
            let record = TrackPointRecord(
                date: DateFormatting.dayString(from: loc.timestamp),
                timestampMs: nowMs,
                latitude: loc.coordinate.latitude,
                longitude: loc.coordinate.longitude,
                accuracy: loc.horizontalAccuracy,
                speed: speedMps,
                bearing: loc.course >= 0 ? loc.course : (lastBearing ?? 0),
                provider: "corelocation",
                activityType: mode.rawValue,
                stepCadenceSpm: liveState.currentCadenceSpm
            )
            onTrackPoint?(record)
        }
    }
}

extension LocationTrackingManager: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            self.refreshPermissionStatus()
            if self.permissionStatus.hasAnyLocation && !self.liveState.isTracking {
                self.startTracking()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in
            for loc in locations {
                self.handleIncomingLocation(loc)
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didVisit visit: CLVisit) {
        // Low-power Apple system visit confirmation complements StayPointDetector
        let coord = visit.coordinate
        guard CLLocationCoordinate2DIsValid(coord) else { return }
        let arrivalMs = Int64(visit.arrivalDate.timeIntervalSince1970 * 1000)
        let isOngoing = (visit.departureDate == Date.distantFuture)
        let endMs = isOngoing ? Int64(Date().timeIntervalSince1970 * 1000) : Int64(visit.departureDate.timeIntervalSince1970 * 1000)
        let durMs = max(0, endMs - arrivalMs)
        guard durMs >= 5 * 60_000, visit.arrivalDate != Date.distantPast else { return }

        Task { @MainActor in
            let day = DateFormatting.dayString(from: visit.arrivalDate)
            self.onStayEvent?(.confirmed(
                date: day,
                centerLat: coord.latitude,
                centerLng: coord.longitude,
                startTimeMs: arrivalMs,
                endTimeMs: endMs,
                durationMs: durMs
            ))
        }
    }
}
