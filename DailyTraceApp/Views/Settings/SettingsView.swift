import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct SettingsView: View {
    @ObservedObject var vm: MainViewModel
    @Environment(\.appPalette) private var palette

    @State private var customHue: Double = 0.45
    @State private var showClearAllConfirm = false
    @State private var showImportModeDialog = false
    @State private var showFileImporter = false
    @State private var pendingImportReplace = false
    @State private var shareBackupURL: URL? = nil

    private let thresholdOptions = [3, 5, 10, 15]
    private let radiusOptions: [Double] = [40, 60, 80, 120]

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 14) {
                Text("设置")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(palette.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                appearanceSection
                iosNativeSection
                privacySection
                stayDetectionSection
                permissionGuardSection
                savedPlacesSection
                backupAndCleanupSection

                Spacer(minLength: 96)
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
        }
        .background(palette.backgroundBase.ignoresSafeArea())
        .onAppear {
            customHue = Color.hueFromArgb(vm.settings.resolvedAccentArgb)
            vm.locationManager.refreshPermissionStatus()
            vm.liveActivity.refreshStatus()
            vm.cloudSync.refreshAvailability()
        }
        .sheet(isPresented: Binding(get: { shareBackupURL != nil }, set: { if !$0 { shareBackupURL = nil } })) {
            if let url = shareBackupURL {
                ShareSheet(items: [url])
            }
        }
        .confirmationDialog("选择导入方式", isPresented: $showImportModeDialog, titleVisibility: .visible) {
            Button("合并导入（保留现有记录）") {
                pendingImportReplace = false
                showFileImporter = true
            }
            Button("清空覆盖（以备份文件为准）", role: .destructive) {
                pendingImportReplace = true
                showFileImporter = true
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("你可以与现有记录合并，或先清空本机再完全覆盖恢复。")
        }
        .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.json]) { result in
            if case .success(let url) = result {
                vm.importLocalBackup(from: url, replaceAll: pendingImportReplace)
            }
        }
        .alert("确认清空", isPresented: $showClearAllConfirm) {
            Button("取消", role: .cancel) {}
            Button("确认清空", role: .destructive) {
                vm.clearAllLocalData()
            }
        } message: {
            Text("将永久删除本机所有日期的轨迹、停留点与常用地点。确定继续？")
        }
    }

    // MARK: - Appearance (Dark Mode + 6 Presets + Rainbow Hue Bar)

    private var appearanceSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            MinimalSectionTitle(title: "外观")
            MinimalGroupedCard {
                Toggle(isOn: Binding(
                    get: { vm.settings.darkMode },
                    set: { val in vm.updateSettings { $0.darkMode = val } }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("深色模式")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(palette.textPrimary)
                        Text("界面与地图极简底图同步切换")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.textSecondary)
                    }
                }
                .tint(palette.accentPrimary)
                .padding(16)

                Divider().padding(.leading, 16)

                VStack(alignment: .leading, spacing: 12) {
                    Text("主题强调色")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)

                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 10) {
                        ForEach(ThemePreset.defaults) { preset in
                            let selected = (vm.settings.customAccentArgb == nil && vm.settings.themePresetId == preset.id)
                            Button {
                                vm.selectThemePreset(preset.id)
                                customHue = Color.hueFromArgb(preset.argb)
                            } label: {
                                HStack(spacing: 7) {
                                    Circle()
                                        .fill(preset.color)
                                        .frame(width: 16, height: 16)
                                    Text(preset.label)
                                        .font(.system(size: 12, weight: selected ? .bold : .medium))
                                        .foregroundStyle(palette.textPrimary)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(selected ? preset.color.opacity(0.16) : palette.backgroundBase)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .strokeBorder(selected ? preset.color : Color.clear, lineWidth: 1.5)
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("自定义色相")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.textSecondary)
                        MinimalRainbowHueBar(hue: $customHue) { newHue in
                            vm.setCustomHue(newHue)
                        }
                    }
                }
                .padding(16)
            }
        }
    }

    // MARK: - iOS Native Enhancements (Live Activity, HealthKit, iCloud Auto Sync, Photos)

    private var iosNativeSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            MinimalSectionTitle(title: "iOS 原生同步与增强")
            MinimalGroupedCard {
                Toggle(isOn: Binding(
                    get: { vm.settings.liveActivityEnabled },
                    set: { val in vm.updateSettings { $0.liveActivityEnabled = val } }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("灵动岛与锁屏实时活动")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(palette.textPrimary)
                        Text("不解锁实时查看今日里程、步数与当前停留")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.textSecondary)
                    }
                }
                .tint(palette.accentPrimary)
                .padding(16)

                Divider().padding(.leading, 16)

                Toggle(isOn: Binding(
                    get: { vm.settings.healthKitEnabled },
                    set: { val in
                        vm.updateSettings { $0.healthKitEnabled = val }
                        if val { vm.requestHealthKitAccess() }
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Apple 健康（HealthKit）步数同步")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(palette.textPrimary)
                        Text("同步 iPhone / Apple Watch 原生步数与步行距离")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.textSecondary)
                    }
                }
                .tint(palette.accentPrimary)
                .padding(16)

                Divider().padding(.leading, 16)

                VStack(spacing: 10) {
                    Toggle(isOn: Binding(
                        get: { vm.settings.iCloudAutoSyncEnabled },
                        set: { val in
                            vm.updateSettings { $0.iCloudAutoSyncEnabled = val }
                            if val { Task { await vm.triggerICloudSync(silent: false) } }
                        }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("iCloud 自动同步")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(palette.textPrimary)
                            Text(vm.cloudSync.statusMessage)
                                .font(.system(size: 12))
                                .foregroundStyle(palette.textSecondary)
                        }
                    }
                    .tint(palette.accentPrimary)

                    HStack {
                        if vm.settings.lastICloudSyncTimeMs > 0 {
                            Text("上次同步：\(DateFormatting.formatHHmm(vm.settings.lastICloudSyncTimeMs))")
                                .font(.system(size: 11))
                                .foregroundStyle(palette.textSecondary)
                        }
                        Spacer()
                        Button {
                            Task { await vm.triggerICloudSync(silent: false) }
                        } label: {
                            HStack(spacing: 5) {
                                if vm.cloudSync.isSyncing {
                                    ProgressView().scaleEffect(0.75)
                                } else {
                                    Image(systemName: "icloud.and.arrow.up")
                                }
                                Text("立即同步")
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.accentPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(palette.accentSoft))
                        }
                        .buttonStyle(.plain)
                        .disabled(vm.cloudSync.isSyncing)
                    }
                }
                .padding(16)

                Divider().padding(.leading, 16)

                Toggle(isOn: Binding(
                    get: { vm.settings.photoOnMapEnabled },
                    set: { val in
                        vm.updateSettings { $0.photoOnMapEnabled = val }
                        if val {
                            Task {
                                _ = await vm.photoService.requestAccessIfNeeded()
                                vm.reloadSelectedDay()
                            }
                        }
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("相册照片关联足迹")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(palette.textPrimary)
                        Text("按拍摄时间与定位自动将当日照片挂上地图与时间轴")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.textSecondary)
                    }
                }
                .tint(palette.accentPrimary)
                .padding(16)
            }
        }
    }

    // MARK: - Privacy & Security

    private var privacySection: some View {
        VStack(alignment: .leading, spacing: 6) {
            MinimalSectionTitle(title: "隐私与安全")
            MinimalGroupedCard {
                Toggle(isOn: Binding(
                    get: { vm.settings.faceIdLockEnabled },
                    set: { val in vm.updateSettings { $0.faceIdLockEnabled = val } }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(vm.biometricLock.biometryLabel)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(palette.textPrimary)
                        Text("切回桌面后自动锁定，保护个人行踪隐私")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.textSecondary)
                    }
                }
                .tint(palette.accentPrimary)
                .padding(16)

                Divider().padding(.leading, 16)

                Toggle(isOn: Binding(
                    get: { vm.settings.privacyBlurExportEnabled },
                    set: { val in vm.updateSettings { $0.privacyBlurExportEnabled = val } }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("分享/导出隐私模糊保护")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(palette.textPrimary)
                        Text("导出 GPX 时自动隐藏常用地点周边 \(Int(vm.settings.privacyBlurRadiusMeters)) 米轨迹")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.textSecondary)
                    }
                }
                .tint(palette.accentPrimary)
                .padding(16)
            }
        }
    }

    // MARK: - Stay Detection Parameters

    private var stayDetectionSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            MinimalSectionTitle(title: "停留识别")
            MinimalGroupedCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("停留打点时长")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                    HStack(spacing: 8) {
                        ForEach(thresholdOptions, id: \.self) { minVal in
                            let selected = (vm.settings.stayThresholdMinutes == minVal)
                            Button {
                                vm.updateSettings { $0.stayThresholdMinutes = minVal }
                            } label: {
                                Text("\(minVal) 分钟")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(selected ? palette.onAccent : palette.textPrimary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(selected ? palette.accentPrimary : palette.backgroundBase))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(16)

                Divider().padding(.leading, 16)

                VStack(alignment: .leading, spacing: 10) {
                    Text("停留聚合半径")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                    HStack(spacing: 8) {
                        ForEach(radiusOptions, id: \.self) { rad in
                            let selected = (Int(vm.settings.stayRadiusMeters) == Int(rad))
                            Button {
                                vm.updateSettings { $0.stayRadiusMeters = rad }
                            } label: {
                                Text("\(Int(rad)) 米")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(selected ? palette.onAccent : palette.textPrimary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(selected ? palette.accentPrimary : palette.backgroundBase))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(16)
            }
        }
    }

    // MARK: - Background Permissions Checklist

    private var permissionGuardSection: some View {
        let p = vm.locationManager.permissionStatus
        return VStack(alignment: .leading, spacing: 6) {
            MinimalSectionTitle(title: "后台运行与权限守护")
            MinimalGroupedCard {
                permissionRow(title: "后台定位（始终允许）", subtitle: "息屏与锁屏后持续记录轨迹", granted: p.hasAlwaysLocation) {
                    if p.authorizationStatus == .notDetermined || p.authorizationStatus == .authorizedWhenInUse {
                        vm.locationManager.requestLocationPermissions()
                    } else {
                        openSystemSettings()
                    }
                }
                Divider().padding(.leading, 16)
                permissionRow(title: "精确位置权限", subtitle: "确保街道级轨迹平滑不漂移", granted: p.isPreciseAccuracy) {
                    openSystemSettings()
                }
                Divider().padding(.leading, 16)
                permissionRow(title: "健身与运动（计步与出行识别）", subtitle: "自动区分步行/跑步/骑行/驾车", granted: p.motionAuthorized) {
                    vm.locationManager.requestMotionPermission()
                }
                Divider().padding(.leading, 16)
                permissionRow(title: "Apple 健康读取", subtitle: "融合同步 iPhone / Watch 步数", granted: vm.healthKit.isAuthorized) {
                    vm.requestHealthKitAccess()
                }
            }
        }
    }

    private func permissionRow(title: String, subtitle: String, granted: Bool, action: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(palette.textSecondary)
            }
            Spacer()
            if granted {
                Text("已开启")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.accentPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(palette.accentSoft))
            } else {
                Button("去开启", action: action)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.onAccent)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(palette.accentPrimary))
                    .buttonStyle(.plain)
            }
        }
        .padding(16)
    }

    // MARK: - Saved Places

    private var savedPlacesSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            MinimalSectionTitle(title: "常用地点 (\(vm.savedPlaces.count))")
            MinimalGroupedCard {
                if vm.savedPlaces.isEmpty {
                    Text("在首页或地图点击任意停留点改名并勾选「记住为常用地点」，下次到达即可自动识别。")
                        .font(.system(size: 13))
                        .foregroundStyle(palette.textSecondary)
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    ForEach(Array(vm.savedPlaces.enumerated()), id: \.element.recordId) { idx, place in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(place.name)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(palette.textPrimary)
                                Text(place.note.isEmpty ? "自动识别半径 \(Int(place.radiusMeters)) 米" : place.note)
                                    .font(.system(size: 12))
                                    .foregroundStyle(palette.textSecondary)
                            }
                            Spacer()
                            Button(role: .destructive) {
                                vm.deleteSavedPlace(place)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 14))
                                    .foregroundStyle(.red)
                                    .padding(8)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)

                        if idx < vm.savedPlaces.count - 1 {
                            Divider().padding(.leading, 16)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Backup & Cleanup

    private var backupAndCleanupSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            MinimalSectionTitle(title: "数据备份与清理")
            MinimalGroupedCard {
                Button {
                    shareBackupURL = vm.buildLocalBackupFile()
                } label: {
                    HStack {
                        Label("导出本地完整备份 (.json)", systemImage: "square.and.arrow.up")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(palette.textPrimary)
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 12)).foregroundStyle(palette.textSecondary)
                    }
                    .padding(16)
                }
                .buttonStyle(.plain)

                Divider().padding(.leading, 16)

                Button {
                    showImportModeDialog = true
                } label: {
                    HStack {
                        Label("从本地备份恢复 (.json)", systemImage: "square.and.arrow.down")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(palette.textPrimary)
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 12)).foregroundStyle(palette.textSecondary)
                    }
                    .padding(16)
                }
                .buttonStyle(.plain)

                Divider().padding(.leading, 16)

                Button(role: .destructive) {
                    showClearAllConfirm = true
                } label: {
                    HStack {
                        Label("清空全部本地数据", systemImage: "trash.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.red)
                        Spacer()
                    }
                    .padding(16)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func openSystemSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }
}
