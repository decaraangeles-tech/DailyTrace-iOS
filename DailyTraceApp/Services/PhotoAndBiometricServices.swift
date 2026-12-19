import Foundation
import Photos
import UIKit
import LocalAuthentication

/// Reads system Photos taken on a specific date with GPS metadata (zero copying, privacy-safe).
@MainActor
final class PhotoFootprintService: ObservableObject {
    @Published var authorizationStatus: PHAuthorizationStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)

    private let imageManager = PHCachingImageManager()

    func requestAccessIfNeeded() async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        authorizationStatus = status
        return status == .authorized || status == .limited
    }

    func fetchPhotos(for dayString: String) -> [PhotoFootprintItem] {
        guard authorizationStatus == .authorized || authorizationStatus == .limited else { return [] }
        let start = Calendar.current.startOfDay(for: DateFormatting.date(from: dayString))
        guard let end = Calendar.current.date(byAdding: .day, value: 1, to: start) else { return [] }

        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "creationDate >= %@ AND creationDate < %@", start as NSDate, end as NSDate)
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]

        let results = PHAsset.fetchAssets(with: .image, options: options)
        var items: [PhotoFootprintItem] = []
        results.enumerateObjects { asset, _, _ in
            guard let loc = asset.location, let date = asset.creationDate else { return }
            items.append(PhotoFootprintItem(
                id: asset.localIdentifier,
                creationDate: date,
                latitude: loc.coordinate.latitude,
                longitude: loc.coordinate.longitude
            ))
        }
        return items
    }

    func loadThumbnail(assetId: String, targetSize: CGSize = CGSize(width: 160, height: 160)) async -> UIImage? {
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: [assetId], options: nil)
        guard let asset = assets.firstObject else { return nil }
        let opts = PHImageRequestOptions()
        opts.deliveryMode = .opportunistic
        opts.isNetworkAccessAllowed = true
        opts.resizeMode = .fast

        return await withCheckedContinuation { continuation in
            var resumed = false
            imageManager.requestImage(for: asset, targetSize: targetSize, contentMode: .aspectFill, options: opts) { img, info in
                let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                if !resumed && (!isDegraded || img != nil) {
                    resumed = true
                    continuation.resume(returning: img)
                }
            }
        }
    }
}

/// Face ID / Touch ID App Lock Manager.
@MainActor
final class BiometricLockManager: ObservableObject {
    @Published var isLocked: Bool = false

    var biometryLabel: String {
        let ctx = LAContext()
        var err: NSError?
        _ = ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &err)
        switch ctx.biometryType {
        case .faceID: return "Face ID 面容解锁"
        case .touchID: return "Touch ID 指纹解锁"
        default: return "系统密码锁定"
        }
    }

    func lockIfEnabled(_ enabled: Bool) {
        if enabled { isLocked = true }
    }

    func authenticate() async {
        let ctx = LAContext()
        ctx.localizedCancelTitle = "取消"
        do {
            let ok = try await ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "解锁「每日足迹」以查看个人轨迹记录")
            if ok { isLocked = false }
        } catch {
            // Stay locked on cancel/failure
        }
    }
}
