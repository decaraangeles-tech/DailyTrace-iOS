import WidgetKit
import SwiftUI

struct FootprintEntry: WidgetKit.TimelineEntry {
    let date: Date
    let snapshot: SharedDaySnapshot
}

struct FootprintTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> FootprintEntry {
        FootprintEntry(date: Date(), snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (FootprintEntry) -> Void) {
        let snap = SharedDaySnapshot.load() ?? .placeholder
        completion(FootprintEntry(date: Date(), snapshot: snap))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<FootprintEntry>) -> Void) {
        let snap = SharedDaySnapshot.load() ?? .placeholder
        let entry = FootprintEntry(date: Date(), snapshot: snap)
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date().addingTimeInterval(900)
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }
}

struct FootprintWidget: Widget {
    let kind: String = AppConstants.widgetKind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: FootprintTimelineProvider()) { entry in
            FootprintWidgetView(entry: entry)
        }
        .configurationDisplayName("每日足迹")
        .description("在桌面与锁屏查看今日里程、步数、停留地点与极简足迹路径。")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryCircular])
    }
}

struct FootprintWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: FootprintEntry

    private var accent: Color { Color(argb: entry.snapshot.accentArgb) }
    private var kmText: String { String(format: "%.2f", entry.snapshot.totalDistanceMeters / 1000.0) }

    var body: some View {
        Group {
            switch family {
            case .systemSmall:
                smallView
            case .systemMedium:
                mediumView
            case .systemLarge:
                largeView
            case .accessoryRectangular:
                lockRectView
            case .accessoryCircular:
                lockCircularView
            default:
                smallView
            }
        }
        .containerBackground(for: .widget) {
            if entry.snapshot.darkMode {
                Color(argb: 0xFF0E1117)
            } else {
                Color(argb: 0xFFF7F6F2)
            }
        }
    }

    private var primaryText: Color {
        entry.snapshot.darkMode ? Color(argb: 0xFFF3F5F8) : Color(argb: 0xFF14171C)
    }

    private var secondaryText: Color {
        entry.snapshot.darkMode ? Color(argb: 0xFF94A0B2) : Color(argb: 0xFF6B7280)
    }

    private var smallView: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Circle().fill(entry.snapshot.isTracking ? accent : Color.gray).frame(width: 7, height: 7)
                Text("每日足迹")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(secondaryText)
                Spacer()
            }

            Spacer(minLength: 2)

            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(kmText)
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(primaryText)
                    .minimumScaleFactor(0.75)
                Text("km")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(accent)
            }

            Text("\(entry.snapshot.totalSteps.formatted()) 步")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(primaryText.opacity(0.85))

            Spacer(minLength: 2)

            HStack(spacing: 4) {
                Image(systemName: "mappin.and.ellipse")
                    .font(.system(size: 10))
                    .foregroundStyle(accent)
                Text(entry.snapshot.activeStayTitle ?? entry.snapshot.currentPlaceLabel)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(secondaryText)
                    .lineLimit(1)
            }
        }
        .padding(2)
    }

    private var mediumView: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    Circle().fill(entry.snapshot.isTracking ? accent : Color.gray).frame(width: 7, height: 7)
                    Text("今日足迹")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(secondaryText)
                }

                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(kmText)
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .foregroundStyle(primaryText)
                    Text("km")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(accent)
                }

                Text("\(entry.snapshot.totalSteps.formatted()) 步 · \(entry.snapshot.stayCount) 处停留")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(secondaryText)

                Spacer(minLength: 2)

                HStack(spacing: 4) {
                    Image(systemName: "mappin.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(accent)
                    Text(entry.snapshot.activeStayTitle ?? entry.snapshot.currentPlaceLabel)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(primaryText)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            MiniRouteCanvas(points: entry.snapshot.simplifiedRoute, accent: accent, isDark: entry.snapshot.darkMode)
                .frame(width: 124)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(entry.snapshot.darkMode ? Color.white.opacity(0.05) : Color.black.opacity(0.04))
                )
        }
        .padding(2)
    }

    private var largeView: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("今日足迹 · \(entry.snapshot.date)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(secondaryText)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(kmText)
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                            .foregroundStyle(primaryText)
                        Text("km")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(accent)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    Text("\(entry.snapshot.totalSteps.formatted()) 步")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(primaryText)
                    Text("\(entry.snapshot.stayCount) 处停留")
                        .font(.system(size: 12))
                        .foregroundStyle(secondaryText)
                }
            }

            MiniRouteCanvas(points: entry.snapshot.simplifiedRoute, accent: accent, isDark: entry.snapshot.darkMode)
                .frame(maxWidth: .infinity, maxHeight: 145)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(entry.snapshot.darkMode ? Color.white.opacity(0.05) : Color.black.opacity(0.04))
                )

            if !entry.snapshot.recentStays.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(entry.snapshot.recentStays.prefix(3)) { st in
                        HStack {
                            Circle().fill(st.isOngoing ? accent : secondaryText.opacity(0.5)).frame(width: 6, height: 6)
                            Text(st.title)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(primaryText)
                                .lineLimit(1)
                            Spacer()
                            Text("\(st.timeRange) · \(st.durationText)")
                                .font(.system(size: 11))
                                .foregroundStyle(secondaryText)
                                .lineLimit(1)
                        }
                    }
                }
            }
        }
        .padding(2)
    }

    private var lockRectView: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: "figure.walk")
                Text("每日足迹 · \(kmText) km")
                    .font(.system(size: 13, weight: .bold))
            }
            Text("\(entry.snapshot.totalSteps.formatted()) 步 · \(entry.snapshot.activeStayTitle ?? entry.snapshot.currentPlaceLabel)")
                .font(.system(size: 11))
                .lineLimit(1)
        }
    }

    private var lockCircularView: some View {
        VStack(spacing: 1) {
            Image(systemName: "figure.walk")
                .font(.system(size: 12, weight: .bold))
            Text(kmText)
                .font(.system(size: 13, weight: .bold, design: .rounded))
            Text("km")
                .font(.system(size: 9))
        }
    }
}

/// Draws a clean minimalist normalized miniature vector path of today's trajectory inside the Widget.
struct MiniRouteCanvas: View {
    let points: [WidgetRoutePoint]
    let accent: Color
    let isDark: Bool

    var body: some View {
        Canvas { ctx, size in
            guard points.count >= 2 else {
                let text = Text("暂无轨迹").font(.system(size: 11)).foregroundColor(.secondary)
                ctx.draw(text, at: CGPoint(x: size.width / 2, y: size.height / 2))
                return
            }

            let lats = points.map(\.lat)
            let lngs = points.map(\.lng)
            let minLat = lats.min() ?? 0
            let maxLat = lats.max() ?? 1
            let minLng = lngs.min() ?? 0
            let maxLng = lngs.max() ?? 1

            let latSpan = max(0.0008, maxLat - minLat)
            let lngSpan = max(0.0008, maxLng - minLng)
            let pad: CGFloat = 14
            let drawW = max(1, size.width - pad * 2)
            let drawH = max(1, size.height - pad * 2)
            let scale = min(drawW / CGFloat(lngSpan), drawH / CGFloat(latSpan))
            let offsetX = (size.width - CGFloat(lngSpan) * scale) / 2
            let offsetY = (size.height - CGFloat(latSpan) * scale) / 2

            func mapPoint(_ p: WidgetRoutePoint) -> CGPoint {
                let x = offsetX + CGFloat(p.lng - minLng) * scale
                let y = size.height - (offsetY + CGFloat(p.lat - minLat) * scale)
                return CGPoint(x: x, y: y)
            }

            for i in 1..<points.count {
                var path = Path()
                path.move(to: mapPoint(points[i - 1]))
                path.addLine(to: mapPoint(points[i]))
                let mode = ActivityMode(rawValue: points[i].modeRaw) ?? .walk
                ctx.stroke(
                    path,
                    with: .color(mode.color(isDark: isDark)),
                    style: StrokeStyle(lineWidth: 3.2, lineCap: .round, lineJoin: .round)
                )
            }

            if let first = points.first, let last = points.last {
                let s = mapPoint(first)
                let e = mapPoint(last)
                ctx.fill(Path(ellipseIn: CGRect(x: s.x - 3.5, y: s.y - 3.5, width: 7, height: 7)), with: .color(.secondary))
                ctx.fill(Path(ellipseIn: CGRect(x: e.x - 5, y: e.y - 5, width: 10, height: 10)), with: .color(accent))
                ctx.stroke(Path(ellipseIn: CGRect(x: e.x - 5, y: e.y - 5, width: 10, height: 10)), with: .color(.white), lineWidth: 1.5)
            }
        }
    }
}
