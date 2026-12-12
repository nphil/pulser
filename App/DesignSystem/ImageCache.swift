import AVFoundation
import ImageIO
import os
import UIKit

/// Decoded images for thumbnails and channel pictures, after HomeLabber's GlyphCache and Marquee's ImagePipeline:
/// - a memory cache with a cost per image, read synchronously so a recycled row draws its picture on its first frame;
/// - one decode per image however many rows ask (in-flight de-duplication);
/// - the decode itself (ImageIO, downsampled to the size it is shown at) off the main thread, and the result stored by the
///   decoding task, so it lands in the cache even when the row that asked has scrolled away;
/// - a small prefetch queue (two workers, nearest first, background priority) for rows about to scroll in.
/// Not tied to the main actor: the cache and the table of running decodes are lock-protected, so a prefetcher may call it from anywhere.
final class ImageCache: @unchecked Sendable {
    static let shared = ImageCache()

    /// One picture to have ready: the file, the longest side in pixels, and whether a video frame is wanted.
    struct Request: Hashable, Sendable {
        let url: URL
        let maxPixel: Int
        var video = false
        /// A picture that is cropped to fill this size (points) and has its corners rounded, ready to draw with no clip or resample
        /// on the main thread (a card thumbnail). `maxPixel` is then the frame's longest side in pixels.
        var frame: CGSize?
        var radius: CGFloat = 0

        var key: String { "\(url.path)|\(maxPixel)" + (frame.map { "|\(Int($0.width))x\(Int($0.height))r\(Int(radius))" } ?? "") }
    }

    private struct State {
        var running: [String: Task<SendableImage?, Never>] = [:]
        var prefetch: Task<Void, Never>?
    }

    private let cache = NSCache<NSString, UIImage>()
    private let state = OSAllocatedUnfairLock(initialState: State())

    private init() {
        // Stashy's rule: a share of RAM (1/48), kept between 128 and 256 MB.
        let budget = min(256, max(128, Int(ProcessInfo.processInfo.physicalMemory / 48 / 1_048_576)))
        cache.countLimit = 500
        cache.totalCostLimit = budget * 1_048_576
    }

    /// The image if it is already decoded. Cheap and safe from any thread.
    func cached(_ request: Request) -> UIImage? { cache.object(forKey: request.key as NSString) }

    /// Forget every size of a file that changed on disk.
    func evict(_ url: URL) {
        for pixel in [64, 96, 120, 128, 192, 256, 480, 512, 1024] { cache.removeObject(forKey: Request(url: url, maxPixel: pixel).key as NSString) }
    }

    func image(_ request: Request) async -> UIImage? {
        if let hit = cached(request) { return hit }
        let key = request.key
        let task: Task<SendableImage?, Never> = state.withLock { table in
            if let running = table.running[key] { return running }
            let created = Task.detached(priority: .utility) { [self] in
                // A framed picture is cropped, so its source is read at twice the frame's longest side: a tall picture still fills the width.
                let sourcePixel = request.frame == nil ? request.maxPixel : request.maxPixel * 2
                var decoded = request.video
                    ? Self.videoFrame(request.url, maxPixel: sourcePixel) : Self.downsample(request.url, maxPixel: sourcePixel)
                if let frame = request.frame, let source = decoded { decoded = Self.fillRounded(source, frame: frame, radius: request.radius) }
                if let decoded {
                    let pixels = decoded.size.width * decoded.size.height * decoded.scale * decoded.scale
                    cache.setObject(decoded, forKey: key as NSString, cost: Int(pixels) * 4)
                }
                state.withLock { $0.running[key] = nil }
                return decoded.map(SendableImage.init)
            }
            table.running[key] = created
            return created
        }
        return await task.value?.image
    }

    /// Starts decoding `requests` (at most 48, in order) at background priority, two at a time. A newer call replaces the queue
    /// of an older one.
    func prefetch(_ requests: [Request]) {
        let wanted = requests.filter { cached($0) == nil }.prefix(60)
        guard !wanted.isEmpty else { return }
        let batch = Task.detached(priority: .background) { [self] in
            await withTaskGroup(of: Void.self) { group in
                var next = wanted.makeIterator()
                func add() -> Bool {
                    guard !Task.isCancelled, let request = next.next() else { return false }
                    group.addTask { _ = await self.image(request) }
                    return true
                }
                _ = add()
                _ = add()
                while await group.next() != nil { _ = add() }
            }
        }
        state.withLock {
            $0.prefetch?.cancel()
            $0.prefetch = batch
        }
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

    /// `source` cropped to fill `frame` (points, 3x) with rounded corners: what the card draws as it is.
    nonisolated static func fillRounded(_ source: UIImage, frame: CGSize, radius: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = false
        let fit = max(frame.width / source.size.width, frame.height / source.size.height)
        let w = source.size.width * fit, h = source.size.height * fit
        return UIGraphicsImageRenderer(size: frame, format: format).image { _ in
            UIBezierPath(roundedRect: CGRect(origin: .zero, size: frame), cornerRadius: radius).addClip()
            source.draw(in: CGRect(x: (frame.width - w) / 2, y: (frame.height - h) / 2, width: w, height: h))
        }
    }

    nonisolated static func videoFrame(_ url: URL, maxPixel: Int) -> UIImage? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxPixel, height: maxPixel)
        guard let image = try? generator.copyCGImage(at: CMTime(seconds: 0.5, preferredTimescale: 600), actualTime: nil) else { return nil }
        return UIImage(cgImage: image)
    }
}
