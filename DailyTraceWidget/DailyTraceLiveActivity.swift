import ActivityKit
import WidgetKit
import SwiftUI

struct DailyTraceLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DailyTraceActivityAttributes.self) { context in
            // Lock Screen & Notification Banner Live Card
            let accent = Color(argb: context.state.accentArgb)
            let km = String(format: "%.2f", context.state.totalDistanceMeters / 1000.0)

            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Circle().fill(accent).frame(width: 8, height: 8)
                        Text("每日足迹 · 守护中")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(km)
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                        Text("km")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(accent)
                        Text("· \(context.state.totalSteps.formatted()) 步")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 5) {
                        Image(systemName: context.state.isStationary ? "mappin.and.ellipse" : "location.north.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(accent)
                        Text(context.state.activeStayTitle ?? context.state.currentPlaceLabel)
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(1)
                        if context.state.activeStayDurationMs > 60_000 {
                            Text("(\(DateFormatting.formatDurationCn(context.state.activeStayDurationMs)))")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer()
                Image(systemName: "figure.walk.motion")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(accent)
                    .padding(12)
                    .background(Circle().fill(accent.opacity(0.15)))
            }
            .padding(16)
            .activityBackgroundTint(Color.black.opacity(0.75))
            .activitySystemActionForegroundColor(accent)

        } dynamicIsland: { context in
            let accent = Color(argb: context.state.accentArgb)
            let km = String(format: "%.1f", context.state.totalDistanceMeters / 1000.0)

            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 5) {
                        Image(systemName: "figure.walk")
                            .foregroundStyle(accent)
                        Text("\(km) km")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text("\(context.state.totalSteps.formatted()) 步")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 6) {
                        Image(systemName: context.state.isStationary ? "mappin.circle.fill" : "location.fill")
                            .foregroundStyle(accent)
                        Text(context.state.activeStayTitle ?? context.state.currentPlaceLabel)
                            .font(.system(size: 13, weight: .medium))
                            .lineLimit(1)
                        Spacer()
                        if context.state.activeStayDurationMs > 60_000 {
                            Text("停留 \(DateFormatting.formatDurationCn(context.state.activeStayDurationMs))")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        } else {
                            Text("记录中")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(accent)
                        }
                    }
                    .padding(.top, 4)
                }
            } compactLeading: {
                HStack(spacing: 4) {
                    Image(systemName: "figure.walk")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(accent)
                    Text("\(km)k")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                }
            } compactTrailing: {
                Text("\(context.state.totalSteps)步")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
            } minimal: {
                Image(systemName: "figure.walk")
                    .foregroundStyle(accent)
            }
            .keylineTint(accent)
        }
    }
}
