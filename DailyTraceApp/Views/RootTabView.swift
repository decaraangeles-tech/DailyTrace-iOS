import SwiftUI
import SwiftData
import UIKit

struct RootTabView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var vm = MainViewModel()

    var body: some View {
        let palette = vm.palette

        ZStack(alignment: .bottom) {
            // Keep all 4 tabs mounted in memory so switching to/from Map is 0ms instant without reloading MKMapView!
            ZStack {
                HomeView(vm: vm)
                    .opacity(vm.selectedTab == .home ? 1 : 0)
                    .allowsHitTesting(vm.selectedTab == .home)
                    .accessibilityHidden(vm.selectedTab != .home)

                TimelineView(vm: vm)
                    .opacity(vm.selectedTab == .timeline ? 1 : 0)
                    .allowsHitTesting(vm.selectedTab == .timeline)
                    .accessibilityHidden(vm.selectedTab != .timeline)

                MapView(vm: vm)
                    .opacity(vm.selectedTab == .map ? 1 : 0)
                    .allowsHitTesting(vm.selectedTab == .map)
                    .accessibilityHidden(vm.selectedTab != .map)

                SettingsView(vm: vm)
                    .opacity(vm.selectedTab == .settings ? 1 : 0)
                    .allowsHitTesting(vm.selectedTab == .settings)
                    .accessibilityHidden(vm.selectedTab != .settings)
            }
            .animation(.easeOut(duration: 0.16), value: vm.selectedTab)
            .environment(\.appPalette, palette)

            // Floating Frosted Bottom Navigation Pill
            floatingNavBar(palette: palette)
                .padding(.horizontal, 22)
                .padding(.bottom, 10)

            // Floating Toast Banner
            if let toast = vm.toastMessage {
                VStack {
                    Text(toast)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(Color.black.opacity(0.82)))
                        .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
                        .padding(.top, 12)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                .zIndex(50)
            }

            // Face ID / Biometric Lock Screen Overlay
            if vm.biometricLock.isLocked {
                biometricLockOverlay(palette: palette)
                    .zIndex(100)
            }
        }
        .preferredColorScheme(vm.settings.darkMode ? .dark : .light)
        .onAppear {
            vm.attach(context: modelContext)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                vm.onAppBecomeActive()
            } else if phase == .background {
                vm.onAppBackgrounded()
            }
        }
    }

    private func floatingNavBar(palette: AppThemePalette) -> some View {
        HStack(spacing: 4) {
            navItem(tab: .home, icon: "house.fill", label: "首页", palette: palette)
            navItem(tab: .timeline, icon: "clock.arrow.circlepath", label: "时间轴", palette: palette)
            navItem(tab: .map, icon: "map.fill", label: "地图", palette: palette)
            navItem(tab: .settings, icon: "gearshape.fill", label: "设置", palette: palette)
        }
        .padding(6)
        .background(
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay(Capsule().fill(palette.floatingSurface.opacity(0.72)))
                .overlay(Capsule().strokeBorder(palette.floatingBorder, lineWidth: 0.9))
                .shadow(color: Color.black.opacity(palette.isDark ? 0.40 : 0.12), radius: 18, x: 0, y: 8)
        )
    }

    private func navItem(tab: AppTab, icon: String, label: String, palette: AppThemePalette) -> some View {
        let active = (vm.selectedTab == tab)
        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            withAnimation(.spring(response: 0.30, dampingFraction: 0.82)) {
                vm.selectedTab = tab
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                if active {
                    Text(label)
                        .font(.system(size: 13, weight: .bold))
                        .lineLimit(1)
                }
            }
            .foregroundStyle(active ? palette.onAccent : palette.floatingContentSecondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .padding(.horizontal, active ? 12 : 6)
            .background(Capsule().fill(active ? palette.accentPrimary : Color.clear))
        }
        .buttonStyle(.plain)
    }

    private func biometricLockOverlay(palette: AppThemePalette) -> some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()
            VStack(spacing: 18) {
                Image(systemName: "faceid")
                    .font(.system(size: 48))
                    .foregroundStyle(palette.accentPrimary)
                Text("每日足迹已锁定")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(palette.textPrimary)
                Button {
                    Task { await vm.biometricLock.authenticate() }
                } label: {
                    Text("点击验证解锁")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(palette.onAccent)
                        .padding(.horizontal, 26)
                        .padding(.vertical, 12)
                        .background(Capsule().fill(palette.accentPrimary))
                }
                .buttonStyle(.plain)
            }
        }
        .task {
            await vm.biometricLock.authenticate()
        }
    }
}
