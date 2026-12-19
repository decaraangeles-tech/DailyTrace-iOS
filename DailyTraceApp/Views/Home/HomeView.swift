import SwiftUI
import UIKit

struct HomeView: View {
    @ObservedObject var vm: MainViewModel
    @Environment(\.appPalette) private var palette

    @State private var showCalendar = false
    @State private var editingStay: StayPointRecord? = nil
    @State private var previewPhoto: PhotoFootprintItem? = nil

    // Smooth finger-following elastic day-swipe animation (TrackRuler jelly feel!)
    @State private var swipeOffsetX: CGFloat = 0
    @State private var cardBounceScale: CGFloat = 1.0

    private var dateLabels: (primary: String, secondary: String) {
        DateFormatting.chineseTitle(for: vm.selectedDate)
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 16) {
                headerBar

                if !vm.locationManager.permissionStatus.isFullyReady {
                    permissionBanner
                }

                heroSummaryCard
                    .offset(x: swipeOffsetX)
                    .scaleEffect(x: cardBounceScale, y: 2.0 - cardBounceScale)
                    .rotation3DEffect(
                        .degrees(Double(-swipeOffsetX / 28.0)),
                        axis: (x: 0, y: 1, z: 0),
                        perspective: 0.55
                    )
                    .contentShape(Rectangle())
                    .highPriorityGesture(daySwipeGesture)

                if !vm.dayAnalysis.statsByMode.isEmpty {
                    modeBreakdownSection
                }

                if !vm.dayPhotos.isEmpty {
                    photoStripSection
                }

                stayPreviewSection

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
                onSelectDate: { date in
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.78)) {
                        vm.selectDate(date)
                    }
                }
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

    private var daySwipeGesture: some Gesture {
        DragGesture(minimumDistance: 16, coordinateSpace: .local)
            .onChanged { value in
                guard abs(value.translation.width) > abs(value.translation.height) * 0.9 else { return }
                let raw = value.translation.width
                // Soft rubber-band when pulling past Today
                if vm.selectedDate >= vm.todayDate && raw < 0 {
                    swipeOffsetX = raw * 0.28
                } else {
                    swipeOffsetX = max(-140, min(140, raw * 0.65))
                }
            }
            .onEnded { value in
                let dx = value.translation.width
                let predicted = value.predictedEndTranslation.width
                if dx > 52 || predicted > 120 {
                    flipDay(by: -1)
                } else if (dx < -52 || predicted < -120) && vm.selectedDate < vm.todayDate {
                    flipDay(by: 1)
                } else {
                    withAnimation(.spring(response: 0.40, dampingFraction: 0.62)) {
                        swipeOffsetX = 0
                    }
                }
            }
    }

    private func flipDay(by delta: Int) {
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        let slideInFrom: CGFloat = delta < 0 ? -42 : 42
        withAnimation(.spring(response: 0.36, dampingFraction: 0.72)) {
            vm.stepDate(by: delta)
            swipeOffsetX = slideInFrom
            cardBounceScale = 1.028
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            withAnimation(.spring(response: 0.44, dampingFraction: 0.58)) {
                swipeOffsetX = 0
                cardBounceScale = 1.0
            }
        }
    }

    private var headerBar: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(dateLabels.primary)
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .foregroundStyle(palette.textPrimary)
                        .contentTransition(.numericText())
                    if vm.selectedDate == vm.todayDate && vm.locationManager.liveState.isTracking {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(palette.accentPrimary)
                                .frame(width: 7, height: 7)
                            Text("记录中")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(palette.accentPrimary)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(palette.accentSoft))
                    }
                }
                Text(dateLabels.secondary)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(palette.textSecondary)
            }

            Spacer()

            HStack(spacing: 8) {
                FloatingCircleButton(systemName: "chevron.left", size: 38) {
                    flipDay(by: -1)
                }
                FloatingCircleButton(systemName: "calendar", size: 38) {
                    showCalendar = true
                }
                FloatingCircleButton(systemName: "chevron.right", size: 38) {
                    if vm.selectedDate < vm.todayDate { flipDay(by: 1) }
                }
                .opacity(vm.selectedDate >= vm.todayDate ? 0.35 : 1.0)
                .disabled(vm.selectedDate >= vm.todayDate)
            }
        }
    }

    private var permissionBanner: some View {
        Button {
            withAnimation(.spring(response: 0.30, dampingFraction: 0.82)) {
                vm.selectedTab = .settings
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "shield.lefthalf.filled.badge.checkmark")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(palette.accentPrimary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("后台守护权限待完善")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                    Text("完善后台定位与运动权限，息屏持续不漏轨 →")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.textSecondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.textSecondary)
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(palette.accentSoft)
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(palette.accentPrimary.opacity(0.25), lineWidth: 1)
                    )
            )
        }
        .buttonStyle(.plain)
    }

    private var heroSummaryCard: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(vm.selectedDate == vm.todayDate ? "今日总里程" : "当日总里程")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(palette.textSecondary)
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(String(format: "%.2f", vm.dayAnalysis.totalDistanceMeters / 1000.0))
                            .font(.system(size: 46, weight: .bold, design: .rounded))
                            .foregroundStyle(palette.textPrimary)
                            .contentTransition(.numericText())
                        Text("km")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(palette.accentPrimary)
                    }
                }
                Spacer()
                if vm.selectedDate == vm.todayDate {
                    Button {
                        if vm.locationManager.liveState.isTracking {
                            vm.locationManager.stopTracking()
                            vm.liveActivity.endAll()
                            vm.emitToast("已暂停后台轨迹记录")
                        } else {
                            vm.locationManager.startTracking()
                            vm.pushWidgetAndLiveActivitySnapshot(forceLiveActivity: true)
                            vm.emitToast("已开启全天候足迹记录")
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: vm.locationManager.liveState.isTracking ? "pause.fill" : "play.fill")
                                .font(.system(size: 12, weight: .bold))
                            Text(vm.locationManager.liveState.isTracking ? "记录中" : "开启记录")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .foregroundStyle(palette.onAccent)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(Capsule().fill(palette.accentPrimary))
                    }
                    .buttonStyle(.plain)
                }
            }

            if vm.selectedDate == vm.todayDate {
                let placeText = vm.locationManager.liveState.activeStayTitle
                    ?? (vm.locationManager.liveState.currentPlaceLabel.isEmpty ? "等待定位信号..." : vm.locationManager.liveState.currentPlaceLabel)
                HStack(spacing: 8) {
                    Image(systemName: vm.locationManager.liveState.isStationary ? "mappin.and.ellipse" : "location.north.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.accentPrimary)
                    Text(placeText)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                    if vm.locationManager.liveState.activeStayDurationMs > 60_000 {
                        Text("· 停留 \(DateFormatting.formatDurationCn(vm.locationManager.liveState.activeStayDurationMs))")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.textSecondary)
                    }
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(palette.backgroundBase))
            }

            HStack(spacing: 10) {
                metricCell(
                    icon: "shoeprints.fill",
                    title: vm.selectedDate == vm.todayDate ? "今日步数" : "当日步数",
                    value: "\(vm.dayAnalysis.totalSteps.formatted()) 步"
                )
                metricCell(
                    icon: "figure.walk",
                    title: "步行距离",
                    value: String(format: "%.2f km", vm.dayAnalysis.walkingDistanceMeters / 1000.0)
                )
                metricCell(
                    icon: "clock",
                    title: "活动历时",
                    value: DateFormatting.formatDurationCn(vm.dayAnalysis.activeSpanMs)
                )
            }

            HStack(spacing: 10) {
                Button {
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.82)) {
                        vm.mapDisplayMode = .singleDay
                        vm.selectedTab = .map
                    }
                } label: {
                    HStack {
                        Image(systemName: "map.fill")
                        Text("查看当日轨迹")
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(palette.onAccent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(palette.accentPrimary))
                }
                .buttonStyle(.plain)

                Button {
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.82)) {
                        vm.selectedTab = .timeline
                    }
                } label: {
                    HStack {
                        Image(systemName: "list.bullet.below.rectangle")
                        Text("每日时间轴")
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(palette.backgroundBase))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(palette.cardSurface)
                .overlay(
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .strokeBorder(palette.cardBorder, lineWidth: 0.8)
                )
                .shadow(color: Color.black.opacity(palette.isDark ? 0.25 : 0.05), radius: 14, x: 0, y: 6)
        )
    }

    private func metricCell(icon: String, title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 11))
                    .foregroundStyle(palette.accentPrimary)
                Text(title)
                    .font(.system(size: 11))
                    .foregroundStyle(palette.textSecondary)
            }
            Text(value)
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(palette.backgroundBase))
    }

    private var modeBreakdownSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            MinimalSectionTitle(title: "出行方式分布")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(ActivityMode.allCases) { mode in
                        if let st = vm.dayAnalysis.statsByMode[mode] {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 6) {
                                    Image(systemName: mode.sfSymbol)
                                        .foregroundStyle(mode.color(isDark: palette.isDark))
                                    Text(mode.labelCn)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(palette.textPrimary)
                                }
                                Text(String(format: "%.2f km", st.distanceMeters / 1000.0))
                                    .font(.system(size: 17, weight: .bold, design: .rounded))
                                    .foregroundStyle(palette.textPrimary)
                                Text(mode == .walk || mode == .run ? "配速 \(st.formattedPace)" : String(format: "均速 %.1f km/h", st.avgSpeedKmh))
                                    .font(.system(size: 11))
                                    .foregroundStyle(palette.textSecondary)
                            }
                            .padding(13)
                            .frame(minWidth: 122, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .fill(palette.cardSurface)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                                            .strokeBorder(mode.color(isDark: palette.isDark).opacity(0.30), lineWidth: 1)
                                    )
                            )
                        }
                    }
                }
            }
        }
    }

    private var photoStripSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            MinimalSectionTitle(title: "当日相册足迹 (\(vm.dayPhotos.count))")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(vm.dayPhotos) { photo in
                        Button {
                            previewPhoto = photo
                        } label: {
                            PhotoThumbnailView(assetId: photo.id, service: vm.photoService, size: 74)
                                .overlay(alignment: .bottomTrailing) {
                                    Text(DateFormatting.formatHHmm(Int64(photo.creationDate.timeIntervalSince1970 * 1000)))
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(Color.black.opacity(0.55)))
                                        .padding(4)
                                }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var stayPreviewSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            MinimalSectionTitle(title: "停留地点 (\(vm.dayStayPoints.count) 处停留)")
            if vm.dayStayPoints.isEmpty {
                MinimalGroupedCard {
                    HStack {
                        Image(systemName: "mappin.slash")
                            .foregroundStyle(palette.textSecondary)
                        Text("当日暂无停留记录，移动停留超过 \(vm.settings.stayThresholdMinutes) 分钟将自动打点")
                            .font(.system(size: 13))
                            .foregroundStyle(palette.textSecondary)
                        Spacer()
                    }
                    .padding(16)
                }
            } else {
                MinimalGroupedCard {
                    ForEach(Array(vm.dayStayPoints.enumerated()), id: \.element.recordId) { idx, stay in
                        Button {
                            editingStay = stay
                        } label: {
                            HStack(spacing: 12) {
                                Circle()
                                    .fill(stay.isOngoing ? palette.accentPrimary : palette.accentSoft)
                                    .frame(width: 34, height: 34)
                                    .overlay(
                                        Image(systemName: stay.isOngoing ? "record.circle" : "mappin")
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(stay.isOngoing ? palette.onAccent : palette.accentPrimary)
                                    )

                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(stay.displayName)
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundStyle(palette.textPrimary)
                                            .lineLimit(1)
                                        if stay.isOngoing {
                                            Text("停留中")
                                                .font(.system(size: 10, weight: .semibold))
                                                .foregroundStyle(palette.accentPrimary)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(Capsule().fill(palette.accentSoft))
                                        }
                                    }
                                    Text("\(stay.formattedTimeRange) · 停留 \(stay.formattedDuration)")
                                        .font(.system(size: 12))
                                        .foregroundStyle(palette.textSecondary)
                                    if !stay.note.isEmpty {
                                        Text("备注：\(stay.note)")
                                            .font(.system(size: 12))
                                            .foregroundStyle(palette.accentPrimary)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer()
                                Text("改名")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(palette.textSecondary)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 13)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if idx < vm.dayStayPoints.count - 1 {
                            Divider().padding(.leading, 62)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Stay Rename & Frequent Place Sheet

struct StayEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appPalette) private var palette

    let stay: StayPointRecord
    @ObservedObject var vm: MainViewModel

    @State private var nameText: String
    @State private var noteText: String
    @State private var saveFrequent: Bool = true

    init(stay: StayPointRecord, vm: MainViewModel) {
        self.stay = stay
        self.vm = vm
        _nameText = State(initialValue: stay.displayName == "停留地点" ? "" : stay.displayName)
        _noteText = State(initialValue: stay.note)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("地点信息") {
                    TextField("例如：家、公司、常去咖啡馆", text: $nameText)
                    TextField("备注（可选）", text: $noteText)
                    Toggle("记住为常用地点（下次自动识别）", isOn: $saveFrequent)
                        .tint(palette.accentPrimary)
                }

                Section("停留详情") {
                    LabeledContent("时间段", value: stay.formattedTimeRange)
                    LabeledContent("停留时长", value: stay.formattedDuration)
                    if !stay.autoAddress.isEmpty {
                        LabeledContent("解析地址", value: stay.autoAddress)
                    }
                }
            }
            .navigationTitle("修改地点名称")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") {
                        vm.updateStayCustomName(stay, newName: nameText, note: noteText, saveAsFrequentPlace: saveFrequent)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(palette.accentPrimary)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - Full Photo Preview Sheet

struct PhotoPreviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    let photo: PhotoFootprintItem
    let service: PhotoFootprintService
    @State private var fullImage: UIImage? = nil

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                if let img = fullImage {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFit()
                } else {
                    ProgressView().tint(.white)
                }
            }
            .navigationTitle(DateFormatting.formatHHmm(Int64(photo.creationDate.timeIntervalSince1970 * 1000)))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                        .foregroundStyle(.white)
                }
            }
            .task {
                fullImage = await service.loadThumbnail(assetId: photo.id, targetSize: CGSize(width: 1200, height: 1200))
            }
        }
    }
}
