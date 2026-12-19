import SwiftUI

/// Arc-style vertical editorial daily timeline combining Stay cards, Movement segments, and Day Photos.
struct TimelineView: View {
    @ObservedObject var vm: MainViewModel
    @Environment(\.appPalette) private var palette

    @State private var showCalendar = false
    @State private var editingStay: StayPointRecord? = nil
    @State private var previewPhoto: PhotoFootprintItem? = nil

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 16) {
                headerBar

                if vm.dayTimeline.isEmpty {
                    MinimalGroupedCard {
                        VStack(spacing: 10) {
                            Image(systemName: "point.topleft.down.curvedto.point.bottomright.up")
                                .font(.system(size: 32))
                                .foregroundStyle(palette.textSecondary)
                            Text("当日暂无足迹时间轴")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(palette.textPrimary)
                            Text("开启持续记录后，每日行程与停留将自动串联成时间轴故事。")
                                .font(.system(size: 13))
                                .foregroundStyle(palette.textSecondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(32)
                    }
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(vm.dayTimeline.enumerated()), id: \.element.id) { idx, entry in
                            timelineRow(entry, isLast: idx == vm.dayTimeline.count - 1)
                        }
                    }
                }

                Spacer(minLength: 96)
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
        }
        .background(palette.backgroundBase.ignoresSafeArea())
        .sheet(isPresented: $showCalendar) {
            TraceCalendarSheet(
                selectedDate: vm.selectedDate,
                todayDate: vm.todayDate,
                recordedDates: vm.recordedDates,
                onSelectDate: { vm.selectDate($0) }
            )
            .environment(\.appPalette, palette)
        }
        .sheet(item: $editingStay) { stay in
            StayEditSheet(stay: stay, vm: vm)
                .environment(\.appPalette, palette)
        }
        .sheet(item: $previewPhoto) { photo in
            PhotoPreviewSheet(photo: photo, service: vm.photoService)
                .environment(\.appPalette, palette)
        }
    }

    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("足迹时间轴")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .foregroundStyle(palette.textPrimary)
                let labels = DateFormatting.chineseTitle(for: vm.selectedDate)
                Text("\(labels.primary) · \(labels.secondary)")
                    .font(.system(size: 13))
                    .foregroundStyle(palette.textSecondary)
            }
            Spacer()
            HStack(spacing: 8) {
                FloatingCircleButton(systemName: "chevron.left", size: 36) { vm.stepDate(by: -1) }
                FloatingCircleButton(systemName: "calendar", size: 36) { showCalendar = true }
                FloatingCircleButton(systemName: "chevron.right", size: 36) { vm.stepDate(by: 1) }
                    .opacity(vm.selectedDate >= vm.todayDate ? 0.35 : 1.0)
                    .disabled(vm.selectedDate >= vm.todayDate)
            }
        }
    }

    @ViewBuilder
    private func timelineRow(_ entry: TimelineEntry, isLast: Bool) -> some View {
        HStack(alignment: .top, spacing: 14) {
            // Left vertical rail
            VStack(spacing: 0) {
                switch entry {
                case .stay(let stay):
                    Circle()
                        .fill(stay.isOngoing ? palette.accentPrimary : palette.cardSurface)
                        .frame(width: 16, height: 16)
                        .overlay(
                            Circle()
                                .strokeBorder(palette.accentPrimary, lineWidth: 3)
                        )
                case .move(let seg):
                    Image(systemName: seg.mode.sfSymbol)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(seg.mode.color(isDark: palette.isDark)))
                }

                if !isLast {
                    Rectangle()
                        .fill(palette.dividerColor)
                        .frame(width: 2)
                        .frame(minHeight: 36, maxHeight: .infinity)
                }
            }
            .frame(width: 24)

            // Right card
            switch entry {
            case .stay(let stay):
                stayCard(stay)
                    .padding(.bottom, 14)
            case .move(let seg):
                moveCard(seg)
                    .padding(.bottom, 14)
            }
        }
    }

    private func stayCard(_ stay: StayPointRecord) -> some View {
        let matchedPhotos = vm.dayPhotos.filter { p in
            let ms = Int64(p.creationDate.timeIntervalSince1970 * 1000)
            return ms >= stay.startTimeMs - 120_000 && ms <= stay.endTimeMs + 120_000
        }

        return Button {
            editingStay = stay
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(stay.displayName)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(palette.textPrimary)
                    Spacer()
                    Text(stay.formattedDuration)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.accentPrimary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(palette.accentSoft))
                }

                Text(stay.formattedTimeRange)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(palette.textSecondary)

                if !stay.autoAddress.isEmpty {
                    Text(stay.autoAddress)
                        .font(.system(size: 12))
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(2)
                }

                if !stay.note.isEmpty {
                    Text("备注：\(stay.note)")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.accentPrimary)
                }

                if !matchedPhotos.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(matchedPhotos) { photo in
                                Button {
                                    previewPhoto = photo
                                } label: {
                                    PhotoThumbnailView(assetId: photo.id, service: vm.photoService, size: 58)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.top, 2)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(palette.cardSurface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(palette.cardBorder, lineWidth: 0.8)
                    )
            )
        }
        .buttonStyle(.plain)
    }

    private func moveCard(_ seg: ColoredRouteSegment) -> some View {
        let km = seg.distanceMeters / 1000.0
        let kmh = seg.durationMs > 0 ? km / (Double(seg.durationMs) / 3_600_000.0) : 0
        let rangeText = "\(DateFormatting.formatHHmm(seg.startTimeMs)) - \(DateFormatting.formatHHmm(seg.endTimeMs))"

        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(seg.mode.labelCn)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(seg.mode.color(isDark: palette.isDark))
                    Text(String(format: "%.2f km", km))
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(palette.textPrimary)
                    Text("· \(DateFormatting.formatDurationCn(seg.durationMs))")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.textSecondary)
                }
                Text("\(rangeText) · 均速 \(String(format: "%.1f", kmh)) km/h")
                    .font(.system(size: 11))
                    .foregroundStyle(palette.textSecondary)
            }
            Spacer()
            Button {
                vm.mapDisplayMode = .singleDay
                vm.selectedTab = .map
            } label: {
                Image(systemName: "arrow.up.right.circle.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(seg.mode.color(isDark: palette.isDark).opacity(0.85))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(seg.mode.color(isDark: palette.isDark).opacity(palette.isDark ? 0.14 : 0.08))
        )
    }
}
