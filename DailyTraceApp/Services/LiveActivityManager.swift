import Foundation
import ActivityKit

/// Manages Dynamic Island & Lock Screen Live Activity for real-time daily footprint tracking.
@MainActor
final class LiveActivityManager: ObservableObject {
    @Published var isActive: Bool = false
    @Published var areActivitiesEnabled: Bool = ActivityAuthorizationInfo().areActivitiesEnabled

    private var currentActivity: Activity<DailyTraceActivityAttributes>?
    private var lastUpdateDate: Date = .distantPast

    func refreshStatus() {
        areActivitiesEnabled = ActivityAuthorizationInfo().areActivitiesEnabled
        if currentActivity == nil {
            currentActivity = Activity<DailyTraceActivityAttributes>.activities.first
        }
        isActive = (currentActivity != nil)
    }

    func startOrUpdate(
        dateString: String,
        totalDistanceMeters: Double,
        totalSteps: Int,
        currentPlaceLabel: String,
        activeStayTitle: String?,
        activeStayDurationMs: Int64,
        isStationary: Bool,
        accentArgb: UInt32,
        force: Bool = false
    ) {
        areActivitiesEnabled = ActivityAuthorizationInfo().areActivitiesEnabled
        guard areActivitiesEnabled else { return }

        let now = Date()
        if !force && now.timeIntervalSince(lastUpdateDate) < 8.0 && currentActivity != nil {
            return
        }
        lastUpdateDate = now

        let state = DailyTraceActivityAttributes.ContentState(
            totalDistanceMeters: totalDistanceMeters,
            totalSteps: totalSteps,
            currentPlaceLabel: currentPlaceLabel.isEmpty ? "足迹记录中" : currentPlaceLabel,
            activeStayTitle: activeStayTitle,
            activeStayDurationMs: activeStayDurationMs,
            isStationary: isStationary,
            accentArgb: accentArgb,
            updatedAt: now
        )

        if let existing = currentActivity ?? Activity<DailyTraceActivityAttributes>.activities.first {
            currentActivity = existing
            isActive = true
            Task {
                await existing.update(ActivityContent(state: state, staleDate: now.addingTimeInterval(900)))
            }
        } else {
            let attributes = DailyTraceActivityAttributes(dateString: dateString)
            do {
                currentActivity = try Activity.request(
                    attributes: attributes,
                    content: ActivityContent(state: state, staleDate: now.addingTimeInterval(900)),
                    pushType: nil
                )
                isActive = true
            } catch {
                isActive = false
            }
        }
    }

    func endAll() {
        let activities = Activity<DailyTraceActivityAttributes>.activities
        currentActivity = nil
        isActive = false
        Task {
            for act in activities {
                await act.end(nil, dismissalPolicy: .immediate)
            }
        }
    }
}
