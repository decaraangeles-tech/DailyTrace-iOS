import SwiftUI
import UIKit

struct MapView: View {
    @ObservedObject var vm: MainViewModel
    @Environment(\.appPalette) private var palette

    @State private var showCalendar = false
    @State private var fitTrigger = 0
    @State private var locateTrigger = 0

    // Ruler state
    @State private var rulerActive = false
    @State private var rulerStart: TrackSnapPoint? = nil
    @State private var rulerEnd: TrackSnapPoint? = nil
    @State private var rulerMeasurement: TrackMeasurement? = nil

    // Popovers & Sheets
    @State private var selectedModePopover: ActivityMode? = nil
    @State private var selectedStay: StayPointRecord? = nil
    @State private var previewPhoto: PhotoFootprintItem? = nil
    @State private var showDeleteConfirm = false
    @State private var shareGpxURL: URL? = nil

    var body: some View {
        ZStack {
            TraceMapRepresentable(
                isDark: vm.settings.darkMode,
                showLabels: vm.settings.showMapLabels,
                accentUIColor: UIColor(palette.accentPrimary),
                displayMode: vm.mapDisplayMode,
                segments: vm.dayAnalysis.coloredSegments,
                stays: vm.dayStayPoints,
                photos: vm.dayPhotos,
                heatmapPoints: vm.heatmapPoints,
                rulerActive: rulerActive,
                rulerStart: rulerStart,
                rulerEnd: rulerEnd,
                rulerMeasurement: rulerMeasurement,
                liveLatitude: vm.locationManager.liveState.latitude,
                liveLongitude: vm.locationManager.liveState.longitude,
                fitTrigger: fitTrigger,
                locateTrigger: locateTrigger,
                onTapStay: { stay in
                    selectedStay = stay
                },
                onTapPhoto: { photo in
                    previewPhoto = photo
                },
                onTapRulerCoordWgs: { lat, lng in
                    handleRulerTap(lat: lat, lng: lng)
                }
            )
            .ignoresSafeArea()

            // Top floating controls
            VStack(spacing: 10) {
                topControlsBar
                if vm.mapDisplayMode == .heatmap {
                    heatmapRangeBar
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)

            // Right floating tool buttons
            VStack(spacing: 10) {
                Spacer()
                FloatingCircleButton(
                    systemName: vm.settings.showMapLabels ? "text.bubble.fill" : "text.bubble",
                    isActive: vm.settings.showMapLabels
                ) {
                    vm.updateSettings { $0.showMapLabels.toggle() }
                    vm.emitToast(vm.settings.showMapLabels ? "已显示高清地名" : "已隐藏地图地名")
                }

                if vm.mapDisplayMode == .singleDay {
                    FloatingCircleButton(systemName: "ruler", isActive: rulerActive) {
                        toggleRulerMode()
                    }
                }

                FloatingCircleButton(systemName: "viewfinder") {
                    fitTrigger += 1
                }

                FloatingCircleButton(systemName: "location.fill") {
                    locateTrigger += 1
                }

                if vm.mapDisplayMode == .singleDay {
                    Menu {
                        Button {
                            shareGpxURL = vm.buildSelectedDayGpxFile()
                        } label: {
                            Label("导出当日轨迹 (.gpx)", systemImage: "square.and.arrow.up")
                        }
                        Button(role: .destructive) {
                            showDeleteConfirm = true
                        } label: {
                            Label("删除当日足迹", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(palette.floatingContent)
                            .frame(width: 44, height: 44)
                            .background(
                                Circle()
                                    .fill(.ultraThinMaterial)
                                    .overlay(Circle().fill(palette.floatingSurface.opacity(0.6)))
                                    .overlay(Circle().strokeBorder(palette.floatingBorder, lineWidth: 0.8))
                                    .shadow(color: Color.black.opacity(palette.isDark ? 0.35 : 0.10), radius: 10, x: 0, y: 4)
                            )
                    }
                }
                Spacer().frame(height: 185)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.trailing, 16)

            // Bottom floating overlay card
            VStack(spacing: 10) {
                Spacer()
                if let mode = selectedModePopover, let stats = vm.dayAnalysis.statsByMode[mode] {
                    activityModePopoverCard(stats)
                }
                bottomCard
                    .padding(.bottom, 82)
            }
            .padding(.horizontal, 16)
        }
        .onAppear {
            if vm.mapDisplayMode == .heatmap {
                vm.reloadHeatmapAndCities()
            }
            fitTrigger += 1
        }
        .onChange(of: vm.selectedDate) { _, _ in
            resetRuler()
            selectedModePopover = nil
            fitTrigger += 1
        }
        .onChange(of: vm.mapDisplayMode) { _, mode in
            resetRuler()
            selectedModePopover = nil
            if mode == .heatmap {
                vm.reloadHeatmapAndCities()
            }
            fitTrigger += 1
        }
        .onChange(of: vm.heatmapRange) { _, _ in
            vm.reloadHeatmapAndCities()
            fitTrigger += 1
        }
        .sheet(isPresented: $showCalendar) {
            TraceCalendarSheet(
                selectedDate: vm.selectedDate,
                todayDate: vm.todayDate,
                recordedDates: vm.recordedDates,
                onSelectDate: { vm.selectDate($0) }
            )
            .environment(\.appPalette, palette)
        }
        .sheet(item: $selectedStay) { stay in
            StayEditSheet(stay: stay, vm: vm)
                .environment(\.appPalette, palette)
        }
        .sheet(item: $previewPhoto) { photo in
            PhotoPreviewSheet(photo: photo, service: vm.photoService)
                .environment(\.appPalette, palette)
        }
        .sheet(isPresented: Binding(get: { shareGpxURL != nil }, set: { if !$0 { shareGpxURL = nil } })) {
            if let url = shareGpxURL {
                ShareSheet(items: [url])
            }
        }
        .alert("确认删除", isPresented: $showDeleteConfirm) {
            Button("取消", role: .cancel) {}
            Button("确认删除", role: .destructive) {
                vm.deleteSelectedDayData()
            }
        } message: {
            Text("确定删除 \(vm.selectedDate) 的全部轨迹点与停留记录吗？此操作无法撤销。")
        }
    }

    private var topControlsBar: some View {
        HStack(spacing: 8) {
            // Mode toggle pill: 单日轨迹 / 历史热力图
            FloatingFrostedCard(cornerRadius: 22) {
                HStack(spacing: 4) {
                    ForEach(MapDisplayMode.allCases) { mode in
                        let active = (vm.mapDisplayMode == mode)
                        Button {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                vm.mapDisplayMode = mode
                            }
                        } label: {
                            Text(mode.rawValue)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(active ? palette.onAccent : palette.floatingContent)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(Capsule().fill(active ? palette.accentPrimary : Color.clear))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(4)
            }

            Spacer()

            if vm.mapDisplayMode == .singleDay {
                FloatingFrostedCard(cornerRadius: 22) {
                    HStack(spacing: 4) {
                        Button { vm.stepDate(by: -1) } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 13, weight: .semibold))
                                .padding(8)
                        }
                        Button { showCalendar = true } label: {
                            Text(DateFormatting.chineseTitle(for: vm.selectedDate).primary)
                                .font(.system(size: 13, weight: .semibold))
                                .lineLimit(1)
                        }
                        Button { vm.stepDate(by: 1) } label: {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .semibold))
                                .padding(8)
                        }
                        .disabled(vm.selectedDate >= vm.todayDate)
                        .opacity(vm.selectedDate >= vm.todayDate ? 0.35 : 1.0)
                    }
                    .foregroundStyle(palette.floatingContent)
                    .padding(.horizontal, 4)
                }
            }
        }
    }

    private var heatmapRangeBar: some View {
        FloatingFrostedCard(cornerRadius: 18) {
            HStack(spacing: 6) {
                ForEach(HeatmapRange.allCases) { rng in
                    let active = (vm.heatmapRange == rng)
                    Button {
                        vm.heatmapRange = rng
                    } label: {
                        Text(rng.rawValue)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(active ? palette.onAccent : palette.floatingContentSecondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(active ? palette.accentPrimary : Color.clear))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(4)
        }
    }

    @ViewBuilder
    private var bottomCard: some View {
        if vm.mapDisplayMode == .heatmap {
            heatmapBottomCard
        } else if rulerActive {
            rulerBottomCard
        } else {
            defaultDayBottomCard
        }
    }

    private var defaultDayBottomCard: some View {
        FloatingFrostedCard(cornerRadius: 24) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("当日总里程")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.floatingContentSecondary)
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(String(format: "%.2f", vm.dayAnalysis.totalDistanceMeters / 1000.0))
                                .font(.system(size: 28, weight: .bold, design: .rounded))
                                .foregroundStyle(palette.floatingContent)
                            Text("km")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(palette.accentPrimary)
                        }
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("\(vm.dayAnalysis.totalSteps.formatted()) 步")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundStyle(palette.floatingContent)
                        Text("\(vm.dayStayPoints.count) 处停留 · \(vm.dayTrackPoints.count) 个轨迹点")
                            .font(.system(size: 11))
                            .foregroundStyle(palette.floatingContentSecondary)
                    }
                }

                if !vm.dayAnalysis.statsByMode.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(ActivityMode.allCases) { mode in
                                if let st = vm.dayAnalysis.statsByMode[mode] {
                                    let isSelected = (selectedModePopover == mode)
                                    Button {
                                        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                                            selectedModePopover = isSelected ? nil : mode
                                        }
                                    } label: {
                                        HStack(spacing: 5) {
                                            Circle()
                                                .fill(mode.color(isDark: palette.isDark))
                                                .frame(width: 8, height: 8)
                                            Text(mode.labelCn)
                                                .font(.system(size: 12, weight: .semibold))
                                            Text(String(format: "%.1fkm", st.distanceMeters / 1000.0))
                                                .font(.system(size: 12, design: .rounded))
                                        }
                                        .foregroundStyle(isSelected ? .white : palette.floatingContent)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(
                                            Capsule().fill(isSelected ? mode.color(isDark: palette.isDark) : palette.floatingSurfaceSubtle)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
    }

    private func activityModePopoverCard(_ stats: ActivityModeStats) -> some View {
        FloatingFrostedCard(cornerRadius: 20) {
            HStack(spacing: 14) {
                Image(systemName: stats.mode.sfSymbol)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(stats.mode.color(isDark: palette.isDark))
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(stats.mode.color(isDark: palette.isDark).opacity(0.15)))

                VStack(alignment: .leading, spacing: 3) {
                    Text("\(stats.mode.labelCn)数据 · \(String(format: "%.2f km", stats.distanceMeters / 1000.0))")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(palette.floatingContent)
                    let paceOrSpeed = (stats.mode == .walk || stats.mode == .run)
                        ? "配速 \(stats.formattedPace) · \(stats.steps) 步"
                        : String(format: "均速 %.1f km/h", stats.avgSpeedKmh)
                    Text("历时 \(DateFormatting.formatDurationCn(stats.durationMs)) · \(paceOrSpeed)")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.floatingContentSecondary)
                }
                Spacer()
                Button {
                    selectedModePopover = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(palette.floatingContentSecondary)
                }
            }
            .padding(14)
        }
    }

    private var rulerBottomCard: some View {
        FloatingFrostedCard(cornerRadius: 24) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("沿轨迹精确测距", systemImage: "ruler")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(palette.accentPrimary)
                    Spacer()
                    if rulerStart != nil {
                        Button("重选") {
                            rulerStart = nil
                            rulerEnd = nil
                            rulerMeasurement = nil
                        }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.accentPrimary)
                        .padding(.trailing, 8)
                    }
                    Button("退出测距") {
                        resetRuler()
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.floatingContentSecondary)
                }

                if let m = rulerMeasurement {
                    HStack(alignment: .firstTextBaseline, spacing: 14) {
                        Text(String(format: "%.2f km", m.distanceMeters / 1000.0))
                            .font(.system(size: 26, weight: .bold, design: .rounded))
                            .foregroundStyle(palette.floatingContent)
                        Text("历时 \(DateFormatting.formatDurationCn(m.elapsedMs))")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(palette.floatingContentSecondary)
                        Spacer()
                    }
                    Text("\(DateFormatting.formatHHmm(m.start.timestampMs)) (A) → \(DateFormatting.formatHHmm(m.end.timestampMs)) (B) · 按实际足迹计算")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.floatingContentSecondary)
                } else if let s = rulerStart {
                    Text("已选起点 A（\(DateFormatting.formatHHmm(s.timestampMs))），请再点击轨迹上另一点作为终点 B")
                        .font(.system(size: 13))
                        .foregroundStyle(palette.floatingContent)
                } else {
                    Text("点击地图上的轨迹线选择起点 A，选定两点后精确计算实际路程")
                        .font(.system(size: 13))
                        .foregroundStyle(palette.floatingContent)
                }
            }
            .padding(16)
        }
    }

    private var heatmapBottomCard: some View {
        FloatingFrostedCard(cornerRadius: 24) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("已点亮 \(vm.litCities.count) 个城市/区域", systemImage: "flame.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(palette.floatingContent)
                    Spacer()
                    Text("\(vm.heatmapPoints.count) 个采样点")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.floatingContentSecondary)
                }
                if vm.litCities.isEmpty {
                    Text("随着每日足迹累积，这里会自动点亮你走过的城市与区县热力分布。")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.floatingContentSecondary)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(vm.litCities.prefix(12)) { city in
                                HStack(spacing: 5) {
                                    Text(city.name)
                                        .font(.system(size: 12, weight: .semibold))
                                    Text("\(city.visitCount)次")
                                        .font(.system(size: 11))
                                        .foregroundStyle(palette.accentPrimary)
                                }
                                .foregroundStyle(palette.floatingContent)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(palette.floatingSurfaceSubtle))
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
    }

    private func toggleRulerMode() {
        if rulerActive {
            resetRuler()
        } else {
            guard !vm.dayAnalysis.coloredSegments.isEmpty else {
                vm.emitToast("当日暂无可测距的轨迹线")
                return
            }
            rulerActive = true
            selectedModePopover = nil
        }
    }

    private func resetRuler() {
        rulerActive = false
        rulerStart = nil
        rulerEnd = nil
        rulerMeasurement = nil
    }

    private func handleRulerTap(lat: Double, lng: Double) {
        let rawSegs = vm.dayAnalysis.coloredSegments.map(\.points)
        guard let snapped = GeoMath.snapPointToTrack(lat: lat, lng: lng, segments: rawSegs) else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()

        if rulerStart == nil || rulerEnd != nil {
            rulerStart = snapped
            rulerEnd = nil
            rulerMeasurement = nil
        } else if let s = rulerStart {
            rulerEnd = snapped
            rulerMeasurement = GeoMath.measureAlongTrack(start: s, end: snapped, segments: rawSegs)
        }
    }
}
