import Foundation
import Photos
import UIKit

enum PhotoLibraryError: LocalizedError {
    case accessDenied
    case deleteFailed

    var errorDescription: String? {
        switch self {
        case .accessDenied:
            return "Photo access is off. Open Settings > Privacy & Security > Photos and allow PhotoTidy."
        case .deleteFailed:
            return "iOS did not delete the photos. Try again."
        }
    }
}

private final class OnceFlag {
    var used = false
}

enum PhotoLibrary {

    // MARK: - Permission

    static func requestAccess() async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        return status == .authorized || status == .limited
    }

    // MARK: - Fetch

    static func fetchPhotos() -> [PHAsset] {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        let result = PHAsset.fetchAssets(with: .image, options: options)
        var assets: [PHAsset] = []
        assets.reserveCapacity(result.count)
        result.enumerateObjects { asset, _, _ in assets.append(asset) }
        return assets
    }

    static func asset(withId id: String) -> PHAsset? {
        return PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject
    }

    // MARK: - Reading images

    /// A small decoded image at most `maxSide` points wide or tall.
    /// iCloud photos are downloaded when needed (`isNetworkAccessAllowed`).
    static func thumbnail(for asset: PHAsset, maxSide: CGFloat) async -> CGImage? {
        await withCheckedContinuation { continuation in
            let options = PHImageRequestOptions()
            options.deliveryMode = .highQualityFormat
            options.resizeMode = .fast
            options.isNetworkAccessAllowed = true
            options.isSynchronous = false
            let box = CGSize(width: maxSide, height: maxSide)
            let once = OnceFlag()
            PHImageManager.default().requestImage(
                for: asset,
                targetSize: box,
                contentMode: .aspectFit,
                options: options
            ) { image, _ in
                if once.used { return }
                once.used = true
                continuation.resume(returning: image?.cgImage)
            }
        }
    }

    /// The original file bytes, used only to hash exact duplicates.
    static func imageData(for asset: PHAsset) async -> Data? {
        await withCheckedContinuation { continuation in
            let options = PHImageRequestOptions()
            options.deliveryMode = .highQualityFormat
            options.isNetworkAccessAllowed = true
            options.version = .current
            let once = OnceFlag()
            PHImageManager.default().requestImageDataAndOrientation(
                for: asset,
                options: options
            ) { data, _, _, _ in
                if once.used { return }
                once.used = true
                continuation.resume(returning: data)
            }
        }
    }

    // MARK: - Grayscale

    /// Draws an image into a small grayscale buffer (row-major, 0...255).
    static func grayscale(from image: CGImage, maxSide: Int) -> (pixels: [UInt8], width: Int, height: Int)? {
        let longest = max(image.width, image.height)
        guard longest > 0 else { return nil }
        let scale = min(1.0, Double(maxSide) / Double(longest))
        let w = max(1, Int(Double(image.width) * scale))
        let h = max(1, Int(Double(image.height) * scale))
        var pixels = [UInt8](repeating: 0, count: w * h)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(
                data: buffer.baseAddress,
                width: w,
                height: h,
                bitsPerComponent: 8,
                bytesPerRow: w,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return drawn ? (pixels, w, h) : nil
    }

    // MARK: - Delete

    /// Moves the photos to "Recently Deleted". iOS keeps them there for 30 days.
    static func delete(ids: [String]) async throws {
        let result = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        var assets: [PHAsset] = []
        result.enumerateObjects { asset, _, _ in assets.append(asset) }
        guard !assets.isEmpty else { return }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets(assets as NSArray)
            }
        } catch {
            throw PhotoLibraryError.deleteFailed
        }
    }
}
