import Foundation
import MapKit
import UIKit

// MARK: - Single-Pass Batched Route Overlay (Zero Per-Segment MKPolyline Overhead, 120Hz Smooth)

final class DailyRouteOverlay: NSObject, MKOverlay {
    struct DisplaySegment {
        let mode: ActivityMode
        let mapPoints: [MKMapPoint]
    }

    let displaySegments: [DisplaySegment]
    let rulerSubPaths: [[MKMapPoint]]
    let rulerStartPoint: MKMapPoint?
    let rulerEndPoint: MKMapPoint?
    let isDark: Bool
    let accentColor: UIColor
    let coordinate: CLLocationCoordinate2D
    let boundingMapRect: MKMapRect

    init(
        segments: [ColoredRouteSegment],
        rulerMeasurement: TrackMeasurement?,
        isDark: Bool,
        accentColor: UIColor
    ) {
        self.isDark = isDark
        self.accentColor = accentColor

        var builtSegments: [DisplaySegment] = []
        var rect = MKMapRect.null

        for seg in segments where seg.points.count >= 2 {
            let pts = seg.points.map { pt -> MKMapPoint in
                let c = CoordTransform.wgs84ToGcj02(lat: pt.latitude, lng: pt.longitude)
                let mp = MKMapPoint(c)
                rect = rect.union(MKMapRect(x: mp.x, y: mp.y, width: 1, height: 1))
                return mp
            }
            builtSegments.append(DisplaySegment(mode: seg.mode, mapPoints: pts))
        }
        self.displaySegments = builtSegments

        if let m = rulerMeasurement {
            self.rulerSubPaths = m.subPathsWgs.compactMap { path -> [MKMapPoint]? in
                guard path.count >= 2 else { return nil }
                return path.map { pt in
                    let c = CoordTransform.wgs84ToGcj02(lat: pt.latitude, lng: pt.longitude)
                    return MKMapPoint(c)
                }
            }
            let sC = CoordTransform.wgs84ToGcj02(lat: m.start.latitude, lng: m.start.longitude)
            let eC = CoordTransform.wgs84ToGcj02(lat: m.end.latitude, lng: m.end.longitude)
            self.rulerStartPoint = MKMapPoint(sC)
            self.rulerEndPoint = MKMapPoint(eC)
        } else {
            self.rulerSubPaths = []
            self.rulerStartPoint = nil
            self.rulerEndPoint = nil
        }

        if !rect.isNull {
            let padX = max(rect.size.width * 0.15, 800.0)
            let padY = max(rect.size.height * 0.15, 800.0)
            self.boundingMapRect = rect.insetBy(dx: -padX, dy: -padY)
            self.coordinate = MKMapPoint(x: rect.midX, y: rect.midY).coordinate
        } else {
            self.boundingMapRect = MKMapRect.world
            self.coordinate = CLLocationCoordinate2D(latitude: 31.2304, longitude: 121.4737)
        }
        super.init()
    }
}

final class DailyRouteOverlayRenderer: MKOverlayRenderer {
    private let routeOverlay: DailyRouteOverlay

    init(routeOverlay: DailyRouteOverlay) {
        self.routeOverlay = routeOverlay
        super.init(overlay: routeOverlay)
    }

    override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
        guard !routeOverlay.displaySegments.isEmpty else { return }

        let safeZoom = max(zoomScale, 1e-6)
        let baseWidth = CGFloat(5.2) / safeZoom
        let casingWidth = CGFloat(8.2) / safeZoom
        let hasRulerSelection = !routeOverlay.rulerSubPaths.isEmpty

        context.saveGState()
        context.setLineCap(.round)
        context.setLineJoin(.round)

        // 1. Subtle soft casing underneath for crisp contrast on muted vector map
        let casingColor = routeOverlay.isDark
            ? UIColor.black.withAlphaComponent(hasRulerSelection ? 0.16 : 0.36)
            : UIColor.white.withAlphaComponent(hasRulerSelection ? 0.35 : 0.85)
        context.setStrokeColor(casingColor.cgColor)
        context.setLineWidth(casingWidth)
        for seg in routeOverlay.displaySegments {
            strokeMapPoints(seg.mapPoints, in: context)
        }

        // 2. Activity-mode colored route strokes
        let routeAlpha: CGFloat = hasRulerSelection ? 0.28 : 0.96
        context.setLineWidth(baseWidth)
        for seg in routeOverlay.displaySegments {
            let color = seg.mode.uiColor(isDark: routeOverlay.isDark).withAlphaComponent(routeAlpha)
            context.setStrokeColor(color.cgColor)
            strokeMapPoints(seg.mapPoints, in: context)
        }

        // 3. Ruler A->B glowing highlight + dashed crow-flies guide line
        if hasRulerSelection {
            if let s = routeOverlay.rulerStartPoint, let e = routeOverlay.rulerEndPoint {
                context.saveGState()
                context.setStrokeColor(UIColor.systemOrange.withAlphaComponent(0.65).cgColor)
                context.setLineWidth(CGFloat(2.2) / safeZoom)
                context.setLineDash(phase: 0, lengths: [CGFloat(7.0) / safeZoom, CGFloat(5.0) / safeZoom])
                context.beginPath()
                context.move(to: point(for: s))
                context.addLine(to: point(for: e))
                context.strokePath()
                context.restoreGState()
            }

            context.setStrokeColor(UIColor.white.withAlphaComponent(0.95).cgColor)
            context.setLineWidth(CGFloat(11.0) / safeZoom)
            for sub in routeOverlay.rulerSubPaths {
                strokeMapPoints(sub, in: context)
            }

            context.setStrokeColor(routeOverlay.accentColor.cgColor)
            context.setLineWidth(CGFloat(7.0) / safeZoom)
            for sub in routeOverlay.rulerSubPaths {
                strokeMapPoints(sub, in: context)
            }
        }

        context.restoreGState()
    }

    private func strokeMapPoints(_ pts: [MKMapPoint], in context: CGContext) {
        guard let first = pts.first else { return }
        context.beginPath()
        context.move(to: point(for: first))
        for p in pts.dropFirst() {
            context.addLine(to: point(for: p))
        }
        context.strokePath()
    }
}

// MARK: - Smooth GPU-Friendly Heatmap Glow Overlay

final class FootprintHeatmapOverlay: NSObject, MKOverlay {
    let pointsGcj: [MKMapPoint]
    let coordinate: CLLocationCoordinate2D
    let boundingMapRect: MKMapRect

    init(pointsWgs: [RouteCoordinate]) {
        let gcjPoints = pointsWgs.map { pt -> MKMapPoint in
            let c = CoordTransform.wgs84ToGcj02(lat: pt.latitude, lng: pt.longitude)
            return MKMapPoint(c)
        }
        self.pointsGcj = gcjPoints

        if let first = gcjPoints.first {
            var rect = MKMapRect(x: first.x, y: first.y, width: 1, height: 1)
            for p in gcjPoints {
                rect = rect.union(MKMapRect(x: p.x, y: p.y, width: 1, height: 1))
            }
            let pad = max(25_000.0, max(rect.size.width, rect.size.height) * 0.15)
            self.boundingMapRect = rect.insetBy(dx: -pad, dy: -pad)
            self.coordinate = MKMapPoint(x: rect.midX, y: rect.midY).coordinate
        } else {
            self.boundingMapRect = MKMapRect.world
            self.coordinate = CLLocationCoordinate2D(latitude: 31.2304, longitude: 121.4737)
        }
        super.init()
    }
}

final class FootprintHeatmapRenderer: MKOverlayRenderer {
    let accentColor: UIColor
    private let cachedGradient: CGGradient?

    init(overlay: FootprintHeatmapOverlay, accentColor: UIColor) {
        self.accentColor = accentColor
        let colors = [
            accentColor.withAlphaComponent(0.32).cgColor,
            UIColor.systemOrange.withAlphaComponent(0.15).cgColor,
            UIColor.clear.cgColor
        ] as CFArray
        let locations: [CGFloat] = [0.0, 0.45, 1.0]
        self.cachedGradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: locations)
        super.init(overlay: overlay)
    }

    override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
        guard let heatOverlay = overlay as? FootprintHeatmapOverlay,
              let gradient = cachedGradient else { return }
        let safeZoom = max(Double(zoomScale), 1e-6)
        let radiusInPoints = max(14.0, 24.0 / safeZoom)
        let drawRect = mapRect.insetBy(dx: -radiusInPoints * 2, dy: -radiusInPoints * 2)

        context.saveGState()
        context.setBlendMode(.screen)

        // Adaptive stride when zoomed far out so frame rate stays locked at 120fps
        let visiblePoints = heatOverlay.pointsGcj.filter { drawRect.contains($0) }
        let step = max(1, visiblePoints.count / 700)
        var i = 0
        while i < visiblePoints.count {
            let pt = point(for: visiblePoints[i])
            context.drawRadialGradient(
                gradient,
                startCenter: pt, startRadius: 0,
                endCenter: pt, endRadius: CGFloat(radiusInPoints),
                options: []
            )
            i += step
        }
        context.restoreGState()
    }
}
