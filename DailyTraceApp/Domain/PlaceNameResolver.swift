import Foundation
import CoreLocation

struct ResolvedPlace {
    let title: String
    let address: String
    let cityOrDistrict: String
}

/// 3-tier reverse geocoder: Apple CLGeocoder -> OpenStreetMap Nominatim -> BigDataCloud.
actor PlaceNameResolver {
    private let geocoder = CLGeocoder()
    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 8
        cfg.timeoutIntervalForResource = 12
        return URLSession(configuration: cfg)
    }()

    func resolve(lat: Double, lng: Double) async -> ResolvedPlace? {
        if let apple = await resolveWithAppleGeocoder(lat: lat, lng: lng) {
            return apple
        }
        if let osm = await resolveWithNominatim(lat: lat, lng: lng) {
            return osm
        }
        if let bdc = await resolveWithBigDataCloud(lat: lat, lng: lng) {
            return bdc
        }
        return nil
    }

    private func resolveWithAppleGeocoder(lat: Double, lng: Double) async -> ResolvedPlace? {
        let loc = CLLocation(latitude: lat, longitude: lng)
        do {
            let placemarks = try await geocoder.reverseGeocodeLocation(loc, preferredLocale: Locale(identifier: "zh_CN"))
            guard let p = placemarks.first else { return nil }
            let poi = p.areasOfInterest?.first ?? p.name ?? ""
            let street = [p.thoroughfare, p.subThoroughfare].compactMap { $0 }.joined()
            let district = p.subLocality ?? ""
            let city = p.locality ?? p.administrativeArea ?? ""
            let title = !poi.isEmpty ? poi : (!street.isEmpty ? street : (!district.isEmpty ? district : city))
            let addr = [p.administrativeArea, p.locality, p.subLocality, street]
                .compactMap { $0 }
                .filter { !$0.isEmpty }
                .reduce(into: [String]()) { acc, part in
                    if acc.last != part { acc.append(part) }
                }
                .joined()
            let region = [p.locality, p.subLocality].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "·")
            guard !title.isEmpty else { return nil }
            return ResolvedPlace(title: title, address: addr.isEmpty ? title : addr, cityOrDistrict: region.isEmpty ? city : region)
        } catch {
            return nil
        }
    }

    private func resolveWithNominatim(lat: Double, lng: Double) async -> ResolvedPlace? {
        guard let url = URL(string: "https://nominatim.openstreetmap.org/reverse?format=jsonv2&lat=\(lat)&lon=\(lng)&accept-language=zh-CN") else {
            return nil
        }
        var req = URLRequest(url: url)
        req.setValue("DailyTrace-iOS/3.0", forHTTPHeaderField: "User-Agent")
        do {
            let (data, resp) = try await session.data(for: req)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
            let name = (json["name"] as? String) ?? ""
            let display = (json["display_name"] as? String) ?? ""
            let addrObj = json["address"] as? [String: Any]
            let road = (addrObj?["road"] as? String) ?? ""
            let city = (addrObj?["city"] as? String) ?? (addrObj?["town"] as? String) ?? (addrObj?["state"] as? String) ?? ""
            let district = (addrObj?["suburb"] as? String) ?? (addrObj?["county"] as? String) ?? ""
            let title = !name.isEmpty ? name : (!road.isEmpty ? road : (!district.isEmpty ? district : city))
            guard !title.isEmpty else { return nil }
            let region = [city, district].filter { !$0.isEmpty }.joined(separator: "·")
            return ResolvedPlace(title: title, address: display.isEmpty ? title : display, cityOrDistrict: region)
        } catch {
            return nil
        }
    }

    private func resolveWithBigDataCloud(lat: Double, lng: Double) async -> ResolvedPlace? {
        guard let url = URL(string: "https://api.bigdatacloud.net/data/reverse-geocode-client?latitude=\(lat)&longitude=\(lng)&localityLanguage=zh") else {
            return nil
        }
        do {
            let (data, resp) = try await session.data(from: url)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
            let locality = (json["locality"] as? String) ?? ""
            let city = (json["city"] as? String) ?? ""
            let subdiv = (json["principalSubdivision"] as? String) ?? ""
            let title = !locality.isEmpty ? locality : (!city.isEmpty ? city : subdiv)
            guard !title.isEmpty else { return nil }
            let addr = [subdiv, city, locality].filter { !$0.isEmpty }.joined()
            return ResolvedPlace(title: title, address: addr, cityOrDistrict: city.isEmpty ? subdiv : city)
        } catch {
            return nil
        }
    }
}
