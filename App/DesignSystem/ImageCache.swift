import AVFoundation
import ImageIO
import UIKit

/// Decoded images for thumbnails and channel pictures, ported from the GlyphCache idea: a memory cache with a synchronous hit
/// for the cell that is drawing, one decode per image however many cells ask, and the decode itself (ImageIO, downsampled
/// to the size it is shown at) off the main thread.
@MainActor
final class ImageCache {
    static let shared = ImageCache()

    private let cache = NSCache<NSString, UIImage>()
    private var inflight: [String: Task<SendableImage?, Never>] = [:]

    private init() {
        cache.countLimit = 200
        cache.totalCostLimit = 64 * 1024 * 1024
    }

    static func key(_ url: URL, _ maxPixel: Int) -> String { "\(url.path)|\(maxPixel)" }

    /// The image if it is already decoded.
    func cached(_ url: URL, maxPixel: Int) -> UIImage? { cache.object(forKey: Self.key(url, maxPixel) as NSString) }

    /// Forget every size of a file that changed on disk.
    func evict(_ url: URL) {
        for pixel in [64, 128, 256, 512, 1024] { cache.removeObject(forKey: Self.key(url, pixel) as NSString) }
    }

    func image(_ url: URL, maxPixel: Int, video: Bool = false) async -> UIImage? {
        if let hit = cached(url, maxPixel: maxPixel) { return hit }
        let key = Self.key(url, maxPixel)
        let task: Task<SendableImage?, Never>
        if let running = inflight[key] {
            task = running
        } else {
            task = Task.detached(priority: .utility) {
                let decoded = video ? Self.videoFrame(url, maxPixel: maxPixel) : Self.downsample(url, maxPixel: maxPixel)
                return decoded.map(SendableImage.init)
            }
            inflight[key] = task
        }
        let result = await task.value?.image
        inflight[key] = nil
        if let result {
            let cost = Int(result.size.width * result.size.height * result.scale * result.scale * 4)
            cache.setObject(result, forKey: key as NSString, cost: cost)
        }
        return result
    }

    nonisolated static func downsample(_ url: URL, maxPixel: Int) -> UIImage? {
        let options: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, options as CFDictionary) else { return nil }
        let thumb: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumb as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }

    nonisolated static func videoFrame(_ url: URL, maxPixel: Int) -> UIImage? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxPixel, height: maxPixel)
        guard let image = try? generator.copyCGImage(at: CMTime(seconds: 0.5, preferredTimescale: 600), actualTime: nil) else { return nil }
        return UIImage(cgImage: image)
    }
}
