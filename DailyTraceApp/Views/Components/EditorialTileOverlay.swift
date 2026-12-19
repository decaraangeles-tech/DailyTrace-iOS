import Foundation
import MapKit
import UIKit

/// Custom Editorial-styled AMap base tile overlay (Light warm alabaster / Dark obsidian slate) with disk cache.
final class EditorialBaseTileOverlay: MKTileOverlay {
    let isDarkStyle: Bool
    private let cacheFolder: URL
    private let session: URLSession

    init(isDarkStyle: Bool) {
        self.isDarkStyle = isDarkStyle
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        self.cacheFolder = caches.appendingPathComponent(isDarkStyle ? "editorial_dark_v4" : "editorial_light_v4", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheFolder, withIntermediateDirectories: true)

        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 10
        cfg.httpMaximumConnectionsPerHost = 6
        self.session = URLSession(configuration: cfg)

        super.init(urlTemplate: nil)
        self.canReplaceMapContent = true
        self.minimumZ = 3
        self.maximumZ = 18
        self.tileSize = CGSize(width: 256, height: 256)
    }

    override func url(forTilePath path: MKTileOverlayPath) -> URL {
        let hostIdx = (abs(path.x + path.y) % 4) + 1
        let urlStr = "https://wprd0\(hostIdx).is.autonavi.com/appmaptile?lang=zh_cn&size=1&scl=2&style=7&x=\(path.x)&y=\(path.y)&z=\(path.z)"
        return URL(string: urlStr)!
    }

    override func loadTile(at path: MKTileOverlayPath, result: @escaping (Data?, Error?) -> Void) {
        let diskFile = cacheFolder.appendingPathComponent("\(path.z)_\(path.x)_\(path.y).png")
        if let cached = try? Data(contentsOf: diskFile) {
            result(cached, nil)
            return
        }

        let tileURL = url(forTilePath: path)
        var req = URLRequest(url: tileURL)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X)", forHTTPHeaderField: "User-Agent")

        session.dataTask(with: req) { [weak self] data, _, err in
            guard let self, let data, err == nil,
                  let remapped = self.remapEditorialPalette(pngOrJpgData: data, dark: self.isDarkStyle) else {
                result(data, err)
                return
            }
            try? remapped.write(to: diskFile, options: .atomic)
            result(remapped, nil)
        }.resume()
    }

    /// Remaps standard AMap tiles into DailyTrace's signature minimalist editorial palette.
    private func remapEditorialPalette(pngOrJpgData: Data, dark: Bool) -> Data? {
        guard let image = UIImage(data: pngOrJpgData), let cg = image.cgImage else { return nil }
        let width = cg.width
        let height = cg.height
        let bytesPerRow = width * 4
        var pixels = [UInt8](repeating: 0, count: height * bytesPerRow)
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        guard let ctx = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))

        let count = width * height
        for i in 0..<count {
            let idx = i * 4
            let r = Float(pixels[idx])
            let g = Float(pixels[idx + 1])
            let b = Float(pixels[idx + 2])

            let luma = 0.299 * r + 0.587 * g + 0.114 * b
            let isWater = (b > r + 14) && (b > g + 4) && (luma > 130)
            let isPark = (g > r + 8) && (g > b + 6) && (luma > 150)

            let nr: Float
            let ng: Float
            let nb: Float

            if dark {
                if isWater {
                    nr = 15; ng = 25; nb = 38
                } else if isPark {
                    nr = 20; ng = 32; nb = 27
                } else {
                    // Invert bright roads/land subtly into sleek obsidian charcoal
                    let t = max(0, min(1, (255.0 - luma) / 255.0))
                    let base = 18.0 + t * 58.0
                    nr = base * 0.96
                    ng = base * 1.00
                    nb = base * 1.08
                }
            } else {
                if isWater {
                    nr = 214; ng = 228; nb = 238
                } else if isPark {
                    nr = 226; ng = 235; nb = 223
                } else {
                    // Desaturate and lift into warm editorial paper tones
                    let gray = luma * 0.72 + 245.0 * 0.28
                    nr = min(252, gray * 1.005)
                    ng = min(250, gray * 0.998)
                    nb = min(244, gray * 0.975)
                }
            }

            pixels[idx] = UInt8(max(0, min(255, Int(nr))))
            pixels[idx + 1] = UInt8(max(0, min(255, Int(ng))))
            pixels[idx + 2] = UInt8(max(0, min(255, Int(nb))))
            pixels[idx + 3] = 255
        }

        guard let outCG = ctx.makeImage() else { return nil }
        return UIImage(cgImage: outCG).pngData()
    }
}

/// Transparent Retina Chinese POI & road label overlay (toggleable with "切换地名").
final class RetinaLabelTileOverlay: MKTileOverlay {
    private let cacheFolder: URL
    private let session: URLSession

    init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        self.cacheFolder = caches.appendingPathComponent("retina_labels_v3", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheFolder, withIntermediateDirectories: true)

        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 10
        cfg.httpMaximumConnectionsPerHost = 6
        self.session = URLSession(configuration: cfg)

        super.init(urlTemplate: nil)
        self.canReplaceMapContent = false
        self.minimumZ = 4
        self.maximumZ = 18
        self.tileSize = CGSize(width: 256, height: 256)
    }

    override func url(forTilePath path: MKTileOverlayPath) -> URL {
        let hostIdx = (abs(path.x + path.y) % 4) + 1
        let urlStr = "https://wprd0\(hostIdx).is.autonavi.com/appmaptile?lang=zh_cn&size=1&scl=1&style=8&ltype=4&x=\(path.x)&y=\(path.y)&z=\(path.z)"
        return URL(string: urlStr)!
    }

    override func loadTile(at path: MKTileOverlayPath, result: @escaping (Data?, Error?) -> Void) {
        let diskFile = cacheFolder.appendingPathComponent("\(path.z)_\(path.x)_\(path.y).png")
        if let cached = try? Data(contentsOf: diskFile) {
            result(cached, nil)
            return
        }
        var req = URLRequest(url: url(forTilePath: path))
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X)", forHTTPHeaderField: "User-Agent")
        session.dataTask(with: req) { data, _, err in
            if let data, err == nil {
                try? data.write(to: diskFile, options: .atomic)
            }
            result(data, err)
        }.resume()
    }
}

// MARK: - Heatmap Glow Overlay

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

    init(overlay: FootprintHeatmapOverlay, accentColor: UIColor) {
        self.accentColor = accentColor
        super.init(overlay: overlay)
    }

    override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
        guard let heatOverlay = overlay as? FootprintHeatmapOverlay else { return }
        let radiusInPoints = max(14.0, 26.0 / Double(zoomScale))
        let drawRect = mapRect.insetBy(dx: -radiusInPoints * 2, dy: -radiusInPoints * 2)

        context.saveGState()
        context.setBlendMode(.screen)

        let colors = [
            accentColor.withAlphaComponent(0.32).cgColor,
            UIColor.systemOrange.withAlphaComponent(0.16).cgColor,
            UIColor.clear.cgColor
        ] as CFArray
        let locations: [CGFloat] = [0.0, 0.45, 1.0]
        guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: locations) else {
            context.restoreGState()
            return
        }

        for mp in heatOverlay.pointsGcj where drawRect.contains(mp) {
            let pt = point(for: mp)
            context.drawRadialGradient(
                gradient,
                startCenter: pt, startRadius: 0,
                endCenter: pt, endRadius: CGFloat(radiusInPoints),
                options: []
            )
        }
        context.restoreGState()
    }
}
