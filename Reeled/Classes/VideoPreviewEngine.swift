import AVFoundation
import Observation
import QuartzCore
import UIKit

@Observable
final class VideoPreviewEngine {

    private(set) var currentFrame: UIImage?
    private(set) var isPlaying: Bool = false

    private var extractor: VideoFrameExtractor?
    private var stillImage: UIImage?
    private var settings: VHSFilterSettings.Snapshot
    private var displayLink: CADisplayLink?
    private var startTime: CFTimeInterval = 0
    private var pausedElapsed: CFTimeInterval = 0
    private var isRendering = false
    private var needsRender = false

    init(settings: VHSFilterSettings.Snapshot) {
        self.settings = settings
    }

    func load(asset: AVAsset) async throws {
        stop()
        let ext = try await VideoFrameExtractor(asset: asset)
        extractor = ext
        // Show first filtered frame immediately
        if let first = await ext.frame(at: 0) {
            let snap = settings
            currentFrame = await Task.detached {
                VHSFilter.apply(to: first, settings: snap)
            }.value
        }
        play()
    }

    /// Still-image mode: re-filters every tick so the tape looks like it's playing.
    func load(image: UIImage) async {
        stop()
        stillImage = image
        let snap = settings
        currentFrame = await Task.detached {
            VHSFilter.apply(to: image, settings: snap)
        }.value
        play()
    }

    func play() {
        guard extractor != nil || stillImage != nil, !isPlaying else { return }
        isPlaying = true
        let link = CADisplayLink(target: DisplayLinkTarget(engine: self), selector: #selector(DisplayLinkTarget.tick))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 24, maximum: 30, preferred: 30)
        link.add(to: .main, forMode: .common)
        displayLink = link
        startTime = CACurrentMediaTime() - pausedElapsed
    }

    func pause() {
        guard isPlaying else { return }
        pausedElapsed = CACurrentMediaTime() - startTime
        displayLink?.invalidate()
        displayLink = nil
        isPlaying = false
    }

    func updateSettings(_ newSettings: VHSFilterSettings.Snapshot) {
        settings = newSettings
    }

    func renderPausedFrame() {
        guard !isPlaying else { return }
        guard !isRendering else {
            needsRender = true
            return
        }
        renderFrame(at: pausedElapsed)
    }

    func restart() {
        pausedElapsed = 0
        startTime = CACurrentMediaTime()
        renderPausedFrame()
    }

    func stop() {
        displayLink?.invalidate()
        displayLink = nil
        isPlaying = false
        extractor = nil
        stillImage = nil
        currentFrame = nil
        pausedElapsed = 0
        isRendering = false
        needsRender = false
    }

    fileprivate func onDisplayLinkTick() {
        guard !isRendering else { return }
        renderFrame(at: CACurrentMediaTime() - startTime)
    }

    private func renderFrame(at elapsed: CFTimeInterval) {
        let snap = settings

        if let stillImage {
            isRendering = true
            Task.detached { [weak self] in
                let filtered = VHSFilter.apply(to: stillImage, settings: snap)
                await self?.finishRendering(filtered)
            }
            return
        }

        guard let extractor else { return }

        let videoDuration = CMTimeGetSeconds(extractor.duration)
        guard videoDuration > 0 else { return }

        let loopedTime = elapsed.truncatingRemainder(dividingBy: videoDuration)
        let frameIndex = Int(loopedTime * 29.97) % extractor.totalFrameCount

        isRendering = true
        Task.detached { [weak self] in
            let sourceFrame = await extractor.frame(at: frameIndex)
            let filtered = sourceFrame.flatMap { VHSFilter.apply(to: $0, settings: snap) }
            await self?.finishRendering(filtered)
        }
    }

    private func finishRendering(_ frame: UIImage?) {
        if let frame {
            currentFrame = frame
        }
        isRendering = false
        if needsRender {
            needsRender = false
            renderPausedFrame()
        }
    }
}

// CADisplayLink requires an NSObject target
private class DisplayLinkTarget: NSObject {
    weak var engine: VideoPreviewEngine?

    init(engine: VideoPreviewEngine) {
        self.engine = engine
    }

    @objc func tick() {
        engine?.onDisplayLinkTick()
    }
}
