import Foundation
import ActivityKit

struct DailyTraceActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var totalDistanceMeters: Double
        var totalSteps: Int
        var currentPlaceLabel: String
        var activeStayTitle: String?
        var activeStayDurationMs: Int64
        var isStationary: Bool
        var accentArgb: UInt32
        var updatedAt: Date
    }

    var dateString: String
}
