import Foundation

enum GpxExporter {
    private static let isoFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    static func generateGpx(
        date: String,
        points: [RouteCoordinate],
        stays: [StayPointRecord],
        privacySavedPlaces: [SavedPlaceRecord] = [],
        privacyBlurRadiusMeters: Double = 0
    ) -> String {
        let filteredPoints = privacyBlurRadiusMeters > 0
            ? GeoMath.filterPrivacyZones(points: points, savedPlaces: privacySavedPlaces, radiusMeters: privacyBlurRadiusMeters)
            : points
        let segments = GeoMath.splitIntoSegments(filteredPoints)

        var xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="DailyTrace iOS 3.0" xmlns="http://www.topografix.com/GPX/1/1">
          <metadata>
            <name>每日足迹 \(escapeXml(date))</name>
            <time>\(isoFormatter.string(from: Date()))</time>
          </metadata>
        """

        for stay in stays {
            if privacyBlurRadiusMeters > 0 {
                let inside = privacySavedPlaces.contains {
                    GeoMath.distanceMeters(lat1: stay.centerLat, lng1: stay.centerLng, lat2: $0.latitude, lng2: $0.longitude) < privacyBlurRadiusMeters
                }
                if inside { continue }
            }
            let t = isoFormatter.string(from: Date(timeIntervalSince1970: Double(stay.startTimeMs) / 1000.0))
            xml += "\n  <wpt lat=\"\(stay.centerLat)\" lon=\"\(stay.centerLng)\">"
            xml += "\n    <time>\(t)</time>"
            xml += "\n    <name>\(escapeXml(stay.displayName))</name>"
            if !stay.note.isEmpty {
                xml += "\n    <desc>\(escapeXml(stay.note))</desc>"
            }
            xml += "\n  </wpt>"
        }

        xml += "\n  <trk>\n    <name>每日足迹 \(escapeXml(date))</name>"
        for seg in segments {
            xml += "\n    <trkseg>"
            for pt in seg {
                let t = isoFormatter.string(from: Date(timeIntervalSince1970: Double(pt.timestampMs) / 1000.0))
                xml += "\n      <trkpt lat=\"\(pt.latitude)\" lon=\"\(pt.longitude)\"><time>\(t)</time></trkpt>"
            }
            xml += "\n    </trkseg>"
        }
        xml += "\n  </trk>\n</gpx>\n"
        return xml
    }

    static func escapeXml(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
         .replacingOccurrences(of: "<", with: "&lt;")
         .replacingOccurrences(of: ">", with: "&gt;")
         .replacingOccurrences(of: "\"", with: "&quot;")
         .replacingOccurrences(of: "'", with: "&apos;")
    }
}
