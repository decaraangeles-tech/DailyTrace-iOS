import SwiftUI
import MapKit
import UIKit

// MARK: - Annotations

final class StayPointAnnotation: NSObject, MKAnnotation {
    let stay: StayPointRecord
    dynamic var coordinate: CLLocationCoordinate2D
    var title: String? { stay.displayName }
    var subtitle: String? { "\(stay.formattedTimeRange) · \(stay.formattedDuration)" }

    init(stay: StayPointRecord) {
        self.stay = stay
        self.coordinate = CoordTransform.wgs84ToGcj02(lat: stay.centerLat, lng: stay.centerLng)
        super.init()
    }
}

final class PhotoPinAnnotation: NSObject, MKAnnotation {
    let photo: PhotoFootprintItem
    dynamic var coordinate: CLLocationCoordinate2D

    init(photo: PhotoFootprintItem) {
        self.photo = photo
        self.coordinate = CoordTransform.wgs84ToGcj02(lat: photo.latitude, lng: photo.longitude)
        super.init()
    }
}

final class RulerPinAnnotation: NSObject, MKAnnotation {
    let label: String
    dynamic var coordinate: CLLocationCoordinate2D

    init(label: String, wgsLat: Double, wgsLng: Double) {
        self.label = label
        self.coordinate = CoordTransform.wgs84ToGcj02(lat: wgsLat, lng: wgsLng)
        super.init()
    }
}

// MARK: - 120Hz Native Vector MapKit Bridge (TrackRuler Smooth Architecture)

struct TraceMapRepresentable: UIViewRepresentable {
    let isDark: Bool
    let showLabels: Bool
    let accentUIColor: UIColor
    let displayMode: MapDisplayMode
    let segments: [ColoredRouteSegment]
    let stays: [StayPointRecord]
    let photos: [PhotoFootprintItem]
    let heatmapPoints: [RouteCoordinate]
    let rulerActive: Bool
    let rulerStart: TrackSnapPoint?
    let rulerEnd: TrackSnapPoint?
    let rulerMeasurement: TrackMeasurement?
    let liveLatitude: Double?
    let liveLongitude: Double?
    let fitTrigger: Int
    let locateTrigger: Int

    let onTapStay: (StayPointRecord) -> Void
    let onTapPhoto: (PhotoFootprintItem) -> Void
    let onTapRulerCoordWgs: (Double, Double) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView(frame: .zero)
        map.delegate = context.coordinator
        map.showsUserLocation = true
        map.showsCompass = false
        map.showsScale = true
        map.isPitchEnabled = false
        map.isRotateEnabled = true
        map.overrideUserInterfaceStyle = isDark ? .dark : .light
        applyEditorialVectorStyle(showPOIs: showLabels, to: map)

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleMapTap(_:)))
        tap.cancelsTouchesInView = false
        map.addGestureRecognizer(tap)

        let initCoord = CLLocationCoordinate2D(latitude: 31.2304, longitude: 121.4737)
        map.setRegion(MKCoordinateRegion(center: initCoord, latitudinalMeters: 6000, longitudinalMeters: 6000), animated: false)
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        let coord = context.coordinator
        coord.parent = self

        // 1. Native Metal Vector Editorial Map Style (Zero raster tile lag, 120Hz pinch-zoom!)
        let targetStyle: UIUserInterfaceStyle = isDark ? .dark : .light
        if map.overrideUserInterfaceStyle != targetStyle {
            map.overrideUserInterfaceStyle = targetStyle
        }
        if coord.lastShowLabels != showLabels {
            applyEditorialVectorStyle(showPOIs: showLabels, to: map)
            coord.lastShowLabels = showLabels
        }

        // 2. Diff-guarded Route / Heatmap Overlay (NEVER rebuilds during pan/zoom or GPS ticks!)
        let routeKey = RouteOverlayKey(
            displayMode: displayMode,
            isDark: isDark,
            accentHex: accentUIColor.description,
            segmentCount: segments.count,
            totalPoints: segments.reduce(0) { $0 + $1.points.count },
            firstTs: segments.first?.startTimeMs ?? 0,
            lastTs: segments.last?.endTimeMs ?? 0,
            heatmapCount: heatmapPoints.count,
            heatmapLastTs: heatmapPoints.last?.timestampMs ?? 0,
            rulerStart: rulerStart,
            rulerEnd: rulerEnd
        )

        if coord.lastRouteKey != routeKey {
            coord.lastRouteKey = routeKey
            if !map.overlays.isEmpty {
                map.removeOverlays(map.overlays)
            }
            if displayMode == .heatmap {
                if !heatmapPoints.isEmpty {
                    let heat = FootprintHeatmapOverlay(pointsWgs: heatmapPoints)
                    map.addOverlay(heat, level: .aboveRoads)
                }
            } else if !segments.isEmpty {
                let overlay = DailyRouteOverlay(
                    segments: segments,
                    rulerMeasurement: rulerMeasurement,
                    isDark: isDark,
                    accentColor: accentUIColor
                )
                map.addOverlay(overlay, level: .aboveRoads)
            }
        }

        // 3. Diff-guarded Stay & Photo Annotations
        let annKey = AnnotationKey(
            displayMode: displayMode,
            staySig: stays.map { "\($0.recordId):\($0.displayName):\($0.isOngoing):\($0.durationMs)" },
            photoIDs: photos.map(\.id)
        )
        if coord.lastAnnotationKey != annKey {
            coord.lastAnnotationKey = annKey
            let stale = map.annotations.filter { ($0 is StayPointAnnotation) || ($0 is PhotoPinAnnotation) }
            if !stale.isEmpty { map.removeAnnotations(stale) }

            if displayMode == .singleDay {
                var added: [MKAnnotation] = []
                for s in stays { added.append(StayPointAnnotation(stay: s)) }
                for p in photos { added.append(PhotoPinAnnotation(photo: p)) }
                if !added.isEmpty { map.addAnnotations(added) }
            }
        }

        // 4. Lightweight In-Place Ruler Pin Sync
        syncRulerPin(label: "A", target: displayMode == .singleDay ? rulerStart : nil, in: map, existing: &coord.rulerAPin)
        syncRulerPin(label: "B", target: displayMode == .singleDay ? rulerEnd : nil, in: map, existing: &coord.rulerBPin)

        // 5. Camera Controls (Animated only when triggered)
        if coord.lastFitTrigger != fitTrigger {
            coord.lastFitTrigger = fitTrigger
            fitCamera(map, animated: coord.hasFittedOnce)
            coord.hasFittedOnce = true
        }
        if coord.lastLocateTrigger != locateTrigger {
            coord.lastLocateTrigger = locateTrigger
            if let userLoc = map.userLocation.location {
                map.setRegion(MKCoordinateRegion(center: userLoc.coordinate, latitudinalMeters: 800, longitudinalMeters: 800), animated: true)
            } else if let lat = liveLatitude, let lng = liveLongitude {
                let gcj = CoordTransform.wgs84ToGcj02(lat: lat, lng: lng)
                map.setRegion(MKCoordinateRegion(center: gcj, latitudinalMeters: 800, longitudinalMeters: 800), animated: true)
            }
        }
    }

    private func applyEditorialVectorStyle(showPOIs: Bool, to map: MKMapView) {
        let cfg = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        cfg.showsTraffic = false
        cfg.pointOfInterestFilter = showPOIs ? .includingAll : .excludingAll
        map.preferredConfiguration = cfg
    }

    private func syncRulerPin(label: String, target: TrackSnapPoint?, in map: MKMapView, existing: inout RulerPinAnnotation?) {
        if let snap = target {
            let gcj = CoordTransform.wgs84ToGcj02(lat: snap.latitude, lng: snap.longitude)
            if let cur = existing {
                if abs(cur.coordinate.latitude - gcj.latitude) > 1e-8 || abs(cur.coordinate.longitude - gcj.longitude) > 1e-8 {
                    cur.coordinate = gcj
                }
            } else {
                let pin = RulerPinAnnotation(label: label, wgsLat: snap.latitude, wgsLng: snap.longitude)
                existing = pin
                map.addAnnotation(pin)
            }
        } else if let cur = existing {
            map.removeAnnotation(cur)
            existing = nil
        }
    }

    private func fitCamera(_ map: MKMapView, animated: Bool) {
        let allCoords: [CLLocationCoordinate2D]
        if displayMode == .heatmap {
            allCoords = heatmapPoints.map { CoordTransform.wgs84ToGcj02(lat: $0.latitude, lng: $0.longitude) }
        } else {
            let routeCoords = segments.flatMap(\.points).map { CoordTransform.wgs84ToGcj02(lat: $0.latitude, lng: $0.longitude) }
            let stayCoords = stays.map { CoordTransform.wgs84ToGcj02(lat: $0.centerLat, lng: $0.centerLng) }
            allCoords = routeCoords + stayCoords
        }

        guard !allCoords.isEmpty else {
            if let userLoc = map.userLocation.location {
                map.setRegion(MKCoordinateRegion(center: userLoc.coordinate, latitudinalMeters: 1200, longitudinalMeters: 1200), animated: animated)
            } else if let lat = liveLatitude, let lng = liveLongitude {
                let gcj = CoordTransform.wgs84ToGcj02(lat: lat, lng: lng)
                map.setRegion(MKCoordinateRegion(center: gcj, latitudinalMeters: 1200, longitudinalMeters: 1200), animated: animated)
            }
            return
        }

        var rect = MKMapRect.null
        for c in allCoords {
            let p = MKMapPoint(c)
            rect = rect.union(MKMapRect(x: p.x, y: p.y, width: 1, height: 1))
        }
        let minSpan = 600.0
        if rect.size.width < minSpan && rect.size.height < minSpan {
            let center = MKMapPoint(x: rect.midX, y: rect.midY).coordinate
            map.setRegion(MKCoordinateRegion(center: center, latitudinalMeters: 900, longitudinalMeters: 900), animated: animated)
        } else {
            map.setVisibleMapRect(rect, edgePadding: UIEdgeInsets(top: 130, left: 48, bottom: 210, right: 48), animated: animated)
        }
    }

    // MARK: - Diff Keys

    struct RouteOverlayKey: Equatable {
        let displayMode: MapDisplayMode
        let isDark: Bool
        let accentHex: String
        let segmentCount: Int
        let totalPoints: Int
        let firstTs: Int64
        let lastTs: Int64
        let heatmapCount: Int
        let heatmapLastTs: Int64
        let rulerStart: TrackSnapPoint?
        let rulerEnd: TrackSnapPoint?
    }

    struct AnnotationKey: Equatable {
        let displayMode: MapDisplayMode
        let staySig: [String]
        let photoIDs: [String]
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var parent: TraceMapRepresentable
        var lastShowLabels: Bool?
        var lastRouteKey: RouteOverlayKey?
        var lastAnnotationKey: AnnotationKey?
        var lastFitTrigger: Int = -1
        var lastLocateTrigger: Int = -1
        var hasFittedOnce = false

        var rulerAPin: RulerPinAnnotation?
        var rulerBPin: RulerPinAnnotation?

        init(parent: TraceMapRepresentable) {
            self.parent = parent
        }

        @objc func handleMapTap(_ gesture: UITapGestureRecognizer) {
            guard gesture.state == .ended,
                  parent.rulerActive,
                  parent.displayMode == .singleDay,
                  let map = gesture.view as? MKMapView else { return }
            let pt = gesture.location(in: map)
            let gcj = map.convert(pt, toCoordinateFrom: map)
            let wgs = CoordTransform.gcj02ToWgs84(lat: gcj.latitude, lng: gcj.longitude)
            parent.onTapRulerCoordWgs(wgs.latitude, wgs.longitude)
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let routeOverlay = overlay as? DailyRouteOverlay {
                return DailyRouteOverlayRenderer(routeOverlay: routeOverlay)
            }
            if let heat = overlay as? FootprintHeatmapOverlay {
                return FootprintHeatmapRenderer(overlay: heat, accentColor: parent.accentUIColor)
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            if annotation is MKUserLocation { return nil }

            if let stayAnn = annotation as? StayPointAnnotation {
                let id = "stay_pin"
                let view = (mapView.dequeueReusableAnnotationView(withIdentifier: id) as? MKMarkerAnnotationView)
                    ?? MKMarkerAnnotationView(annotation: stayAnn, reuseIdentifier: id)
                view.annotation = stayAnn
                view.markerTintColor = parent.accentUIColor
                view.glyphImage = UIImage(systemName: stayAnn.stay.isOngoing ? "record.circle" : "mappin")
                view.titleVisibility = .adaptive
                view.canShowCallout = false
                view.displayPriority = .defaultHigh
                return view
            }

            if let photoAnn = annotation as? PhotoPinAnnotation {
                let id = "photo_pin"
                let view = (mapView.dequeueReusableAnnotationView(withIdentifier: id) as? MKMarkerAnnotationView)
                    ?? MKMarkerAnnotationView(annotation: photoAnn, reuseIdentifier: id)
                view.annotation = photoAnn
                view.markerTintColor = UIColor.systemPink
                view.glyphImage = UIImage(systemName: "camera.fill")
                view.canShowCallout = false
                return view
            }

            if let rulerAnn = annotation as? RulerPinAnnotation {
                let id = "ruler_pin"
                let view = (mapView.dequeueReusableAnnotationView(withIdentifier: id) as? MKMarkerAnnotationView)
                    ?? MKMarkerAnnotationView(annotation: rulerAnn, reuseIdentifier: id)
                view.annotation = rulerAnn
                view.markerTintColor = rulerAnn.label == "A" ? UIColor.systemGreen : UIColor.systemRed
                view.glyphText = rulerAnn.label
                view.canShowCallout = false
                view.displayPriority = .required
                return view
            }
            return nil
        }

        func mapView(_ mapView: MKMapView, didSelect view: MKAnnotationView) {
            mapView.deselectAnnotation(view.annotation, animated: false)
            if let stayAnn = view.annotation as? StayPointAnnotation {
                parent.onTapStay(stayAnn.stay)
            } else if let photoAnn = view.annotation as? PhotoPinAnnotation {
                parent.onTapPhoto(photoAnn.photo)
            }
        }
    }
}
