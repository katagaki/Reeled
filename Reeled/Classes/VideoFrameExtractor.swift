import AVFoundation
import UIKit

struct VideoFrameExtractor: Sendable {

    let duration: CMTime
    let totalFrameCount: Int

    private nonisolated(unsafe) let generator: AVAssetImageGenerator

    init(asset: AVAsset) async throws {
        guard try await !asset.loadTracks(withMediaType: .video).isEmpty else {
            throw ExtractorError.noVideoTrack
        }

        self.duration = try await asset.load(.duration)

        let seconds = CMTimeGetSeconds(duration)
        self.totalFrameCount = Int(ceil(seconds * 29.97))

        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 640, height: 640)
        gen.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 30)
        gen.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 30)
        self.generator = gen
    }

    func frame(at index: Int) async -> UIImage? {
        let time = CMTime(value: CMTimeValue(index) * 1000, timescale: CMTimeScale(29.97 * 1000))
        do {
            let (cgImage, _) = try await generator.image(at: time)
            return UIImage(cgImage: cgImage)
        } catch {
            return nil
        }
    }

    enum ExtractorError: LocalizedError {
        case noVideoTrack

        var errorDescription: String? {
            switch self {
            case .noVideoTrack: "No video track found."
            }
        }
    }
}
