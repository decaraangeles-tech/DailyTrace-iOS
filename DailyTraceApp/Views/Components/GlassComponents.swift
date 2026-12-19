import SwiftUI
import UIKit

// MARK: - Editorial Frosted Glass & Minimal Components

struct FloatingFrostedCard<Content: View>: View {
    @Environment(\.appPalette) private var palette
    let cornerRadius: CGFloat
    let content: () -> Content

    init(cornerRadius: CGFloat = 24, @ViewBuilder content: @escaping () -> Content) {
        self.cornerRadius = cornerRadius
        self.content = content
    }

    var body: some View {
        content()
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(palette.floatingSurface.opacity(0.65))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(palette.floatingBorder, lineWidth: 0.8)
                    )
                    .shadow(color: Color.black.opacity(palette.isDark ? 0.36 : 0.08), radius: 16, x: 0, y: 8)
            )
    }
}

struct MinimalGroupedCard<Content: View>: View {
    @Environment(\.appPalette) private var palette
    let content: () -> Content

    init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    var body: some View {
        VStack(spacing: 0) {
            content()
        }
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(palette.cardSurface)
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(palette.cardBorder, lineWidth: 0.8)
                )
        )
    }
}

struct FloatingCircleButton: View {
    @Environment(\.appPalette) private var palette
    let systemName: String
    var isActive: Bool = false
    var size: CGFloat = 44
    let action: () -> Void

    var body: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            Image(systemName: systemName)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(isActive ? palette.onAccent : palette.floatingContent)
                .frame(width: size, height: size)
                .background(
                    Circle()
                        .fill(isActive ? AnyShapeStyle(palette.accentPrimary) : AnyShapeStyle(.ultraThinMaterial))
                        .overlay(
                            Circle()
                                .fill(isActive ? Color.clear : palette.floatingSurface.opacity(0.6))
                        )
                        .overlay(
                            Circle()
                                .strokeBorder(isActive ? Color.clear : palette.floatingBorder, lineWidth: 0.8)
                        )
                        .shadow(color: Color.black.opacity(palette.isDark ? 0.35 : 0.10), radius: 10, x: 0, y: 4)
                )
        }
        .buttonStyle(.plain)
    }
}

struct MinimalSectionTitle: View {
    @Environment(\.appPalette) private var palette
    let title: String

    var body: some View {
        Text(title)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(palette.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 6)
            .padding(.top, 10)
            .padding(.bottom, 6)
    }
}

struct MinimalRainbowHueBar: View {
    @Binding var hue: Double
    let onChanged: (Double) -> Void

    private let gradient = LinearGradient(
        colors: stride(from: 0.0, through: 1.0, by: 0.1).map { Color(hue: $0, saturation: 0.8, brightness: 0.9) },
        startPoint: .leading,
        endPoint: .trailing
    )

    var body: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(gradient)
                    .frame(height: 16)
                Circle()
                    .fill(Color(hue: hue, saturation: 0.8, brightness: 0.9))
                    .frame(width: 26, height: 26)
                    .overlay(Circle().strokeBorder(Color.white, lineWidth: 3))
                    .shadow(color: Color.black.opacity(0.22), radius: 4, x: 0, y: 2)
                    .offset(x: max(0, min(w - 26, CGFloat(hue) * (w - 26))))
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let ratio = max(0.0, min(1.0, Double(value.location.x / w)))
                        hue = ratio
                        onChanged(ratio)
                    }
            )
        }
        .frame(height: 30)
    }
}

// MARK: - Share Sheet & Async Photo Thumbnail

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct PhotoThumbnailView: View {
    let assetId: String
    let service: PhotoFootprintService
    var size: CGFloat = 56
    @State private var image: UIImage? = nil

    var body: some View {
        Group {
            if let img = image {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
            } else {
                Rectangle()
                    .fill(Color.gray.opacity(0.18))
                    .overlay(Image(systemName: "photo").foregroundStyle(.secondary))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .task(id: assetId) {
            image = await service.loadThumbnail(assetId: assetId, targetSize: CGSize(width: size * 2.5, height: size * 2.5))
        }
    }
}
