import SwiftUI
import MapKit
import UIKit

// MARK: - Styled Polylines & Annotations

final class ModeRoutePolyline: MKPolyline {
    var mode: ActivityMode = .walk
    var isRulerHighlight: Bool = false
}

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

// MARK: - MapKit SwiftUI Bridge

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
        map.showsScale = false
        map.pointOfInterestFilter = .excludingAll
        map.isPitchEnabled = false
        map.isRotateEnabled = true

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleMapTap(_:)))
        tap.cancelsTouchesInView = false
        map.addGestureRecognizer(tap)

        // Default initial region (Shanghai / China fallback before GPS fix)
        let initCoord = CLLocationCoordinate2D(latitude: 31.2304, longitude: 121.4737)
        map.setRegion(MKCoordinateRegion(center: initCoord, latitudinalMeters: 6000, longitudinalMeters: 6000), animated: false)
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        let coord = context.coordinator
        coord.parent = self

        // 1. Sync Editorial base & Retina label tile overlays
        if coord.lastDark != isDark || coord.lastShowLabels != showLabels || coord.baseOverlay == nil {
            if let oldBase = coord.baseOverlay { map.removeOverlay(oldBase) }
            if let oldLbl = coord.labelOverlay { map.removeOverlay(oldLbl) }

            let base = EditorialBaseTileOverlay(isDarkStyle: isDark)
            map.addOverlay(base, level: .aboveLabels)
            coord.baseOverlay = base

            if showLabels {
                let lbl = RetinaLabelTileOverlay()
                map.addOverlay(lbl, level: .aboveLabels)
                coord.labelOverlay = lbl
            } else {
                coord.labelOverlay = nil
            }
            coord.lastDark = isDark
            coord.lastShowLabels = showLabels
        }

        // 2. Rebuild route / heatmap overlays
        let nonTileOverlays = map.overlays.filter { !($0 is MKTileOverlay) }
        map.removeOverlays(nonTileOverlays)

        if displayMode == .heatmap {
            if !heatmapPoints.isEmpty {
                let heat = FootprintHeatmapOverlay(pointsWgs: heatmapPoints)
                map.addOverlay(heat, level: .aboveLabels)
            }
        } else {
            for seg in segments where seg.points.count >= 2 {
                var coords = seg.points.map { CoordTransform.wgs84ToGcj02(lat: $0.latitude, lng: $0.longitude) }
                let poly = ModeRoutePolyline(coordinates: &coords, count: coords.count)
                poly.mode = seg.mode
                poly.isRulerHighlight = false
                map.addOverlay(poly, level: .aboveLabels)
            }

            if let m = rulerMeasurement {
                for path in m.subPathsWgs where path.count >= 2 {
                    var coords = path.map { CoordTransform.wgs84ToGcj02(lat: $0.latitude, lng: $0.longitude) }
                    let poly = ModeRoutePolyline(coordinates: &coords, count: coords.count)
                    poly.isRulerHighlight = true
                    map.addOverlay(poly, level: .aboveLabels)
                }
            }
        }

        // 3. Rebuild annotations
        let removable = map.annotations.filter { !($0 is MKUserLocation) }
        map.removeAnnotations(removable)

        if displayMode == .singleDay {
            for s in stays {
                map.addAnnotation(StayPointAnnotation(stay: s))
            }
            for p in photos {
                map.addAnnotation(PhotoPinAnnotation(photo: p))
            }
            if let rs = rulerStart {
                map.addAnnotation(RulerPinAnnotation(label: "A", wgsLat: rs.latitude, wgsLng: rs.longitude))
            }
            if let re = rulerEnd {
                map.addAnnotation(RulerPinAnnotation(label: "B", wgsLat: re.latitude, wgsLng: re.longitude))
            }
        }

        // 4. Camera fit or locate triggers
        if coord.lastFitTrigger != fitTrigger {
            coord.lastFitTrigger = fitTrigger
            fitCamera(map)
        }
        if coord.lastLocateTrigger != locateTrigger {
            coord.lastLocateTrigger = locateTrigger
            if let lat = liveLatitude, let lng = liveLongitude {
                let gcj = CoordTransform.wgs84ToGcj02(lat: lat, lng: lng)
                map.setRegion(MKCoordinateRegion(center: gcj, latitudinalMeters: 900, longitudinalMeters: 900), animated: true)
            }
        }
    }

    private func fitCamera(_ map: MKMapView) {
        let allCoords: [CLLocationCoordinate2D]
        if displayMode == .heatmap {
            allCoords = heatmapPoints.map { CoordTransform.wgs84ToGcj02(lat: $0.latitude, lng: $0.longitude) }
        } else {
            let routeCoords = segments.flatMap(\.points).map { CoordTransform.wgs84ToGcj02(lat: $0.latitude, lng: $0.longitude) }
            let stayCoords = stays.map { CoordTransform.wgs84ToGcj02(lat: $0.centerLat, lng: $0.centerLng) }
            allCoords = routeCoords + stayCoords
        }

        guard !allCoords.isEmpty else {
            if let lat = liveLatitude, let lng = liveLongitude {
                let gcj = CoordTransform.wgs84ToGcj02(lat: lat, lng: lng)
                map.setRegion(MKCoordinateRegion(center: gcj, latitudinalMeters: 1200, longitudinalMeters: 1200), animated: true)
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
            map.setRegion(MKCoordinateRegion(center: center, latitudinalMeters: 900, longitudinalMeters: 900), animated: true)
        } else {
            map.setVisibleMapRect(rect, edgePadding: UIEdgeInsets(top: 130, left: 48, bottom: 210, right: 48), animated: true)
        }
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var parent: TraceMapRepresentable
        var baseOverlay: EditorialBaseTileOverlay?
        var labelOverlay: RetinaLabelTileOverlay?
        var lastDark: Bool?
        var lastShowLabels: Bool?
        var lastFitTrigger: Int = -1
        var lastLocateTrigger: Int = -1

        init(parent: TraceMapRepresentable) {
            self.parent = parent
        }

        @objc func handleMapTap(_ gesture: UITapGestureRecognizer) {
            guard parent.rulerActive, parent.displayMode == .singleDay,
                  let map = gesture.view as? MKMapView else { return }
            let pt = gesture.location(in: map)
            let gcj = map.convert(pt, toCoordinateFrom: map)
            let wgs = CoordTransform.gcj02ToWgs84(lat: gcj.latitude, lng: gcj.longitude)
            parent.onTapRulerCoordWgs(wgs.latitude, wgs.longitude)
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let tile = overlay as? MKTileOverlay {
                return MKTileOverlayRenderer(tileOverlay: tile)
            }
            if let heat = overlay as? FootprintHeatmapOverlay {
                return FootprintHeatmapRenderer(overlay: heat, accentColor: parent.accentUIColor)
            }
            if let poly = overlay as? ModeRoutePolyline {
                let renderer = MKPolylineRenderer(polyline: poly)
                renderer.lineCap = .round
                renderer.lineJoin = .round
                if poly.isRulerHighlight {
                    renderer.strokeColor = parent.accentUIColor
                    renderer.lineWidth = 7.5
                } else {
                    renderer.strokeColor = poly.mode.uiColor(isDark: parent.isDark)
                    renderer.lineWidth = 5.0
                }
                return renderer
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
