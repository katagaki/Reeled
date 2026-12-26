import AVFoundation
import Photos
import PhotosUI
import SwiftUI
import UIKit

extension ContentView {

    func loadAndProcess(item: PhotosPickerItem) {
        isProcessing = true

        videoPreviewEngine?.stop()
        videoPreviewEngine = nil
        sourceVideoURL = nil

        let snap = settings.snapshot()
        printSettings(snap)

        let isVideo = item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) })

        if isVideo {
            Task {
                do {
                    guard let video = try await item.loadTransferable(type: PickedVideo.self) else {
                        throw LoadError.video
                    }
                    let asset = AVURLAsset(url: video.url)

                    let generator = AVAssetImageGenerator(asset: asset)
                    generator.appliesPreferredTrackTransform = true
                    generator.maximumSize = CGSize(width: 640, height: 640)
                    let (cgImage, _) = try await generator.image(at: .zero)
                    originalImage = UIImage(cgImage: cgImage)
                    sourceVideoURL = video.url

                    let engine = VideoPreviewEngine(settings: snap)
                    videoPreviewEngine = engine
                    isProcessing = false
                    try await engine.load(asset: asset)
                } catch {
                    failLoading(error)
                }
            }
        } else {
            Task.detached {
                guard let data = try? await item.loadTransferable(type: Data.self),
                      let uiImage = UIImage(data: data) else {
                    await failLoading(LoadError.photo)
                    return
                }

                let engine = await MainActor.run { () -> VideoPreviewEngine in
                    originalImage = uiImage
                    let engine = VideoPreviewEngine(settings: snap)
                    videoPreviewEngine = engine
                    isProcessing = false
                    return engine
                }
                await engine.load(image: uiImage)
            }
        }
    }

    func failLoading(_ error: Error) {
        isProcessing = false
        originalImage = nil
        sourceVideoURL = nil
        videoPreviewEngine = nil
        selectedItem = nil
        saveErrorMessage = error.localizedDescription
        showingSaveError = true
    }

    enum LoadError: LocalizedError {
        case photo
        case video

        var errorDescription: String? {
            switch self {
            case .photo: String(localized: "Alert.Error.LoadPhoto")
            case .video: String(localized: "Alert.Error.LoadVideo")
            }
        }
    }

    func printSettings(_ snap: VHSFilterSettings.Snapshot) {
        #if DEBUG
        debugPrint("""
        [VHS Settings] \
        chromatic=\(snap.chromaticAberration) \
        sat=\(snap.saturation) \
        bright=\(snap.brightness) \
        contrast=\(snap.contrast) \
        warmth=\(snap.warmth) \
        soft=\(snap.softness) \
        sharp=\(snap.sharpness) \
        scanlines=\(snap.scanlineOpacity) \
        noise=\(snap.noiseLines) \
        disp=\(snap.displacement) \
        grain=\(snap.grain) \
        microDistortion=\(snap.microDistortion) \
        vignette=\(snap.vignette) \
        bloom=\(snap.bloom)
        """)
        #endif
    }

    // swiftlint:disable:next function_body_length
    func exportVideo() {
        guard let originalImage, !isExporting else {
            #if DEBUG
            debugPrint("[ContentView] exportVideo guard failed: originalImage=\(originalImage != nil), isExporting=\(isExporting)")
            #endif
            return
        }
        isExporting = true
        exportProgress = 0
        UIApplication.shared.isIdleTimerDisabled = true
        let snap = settings.snapshot()
        let videoURL = sourceVideoURL

        #if DEBUG
        debugPrint("[ContentView] exportVideo started, hasVideoURL=\(videoURL != nil)")
        #endif

        videoPreviewEngine?.pause()

        Task.detached {
            do {
                let exported: VideoExporter.ExportedVideo
                if let videoURL {
                    #if DEBUG
                    debugPrint("[ContentView] Calling exportFromVideo with URL: \(videoURL.lastPathComponent)")
                    #endif
                    let asset = AVURLAsset(url: videoURL)
                    exported = try await VideoExporter.exportFromVideo(
                        asset: asset,
                        settings: snap
                    ) { value in
                        Task { @MainActor in
                            exportProgress = value
                        }
                    }
                } else {
                    #if DEBUG
                    debugPrint("[ContentView] Calling export (image mode)")
                    #endif
                    exported = try await VideoExporter.export(
                        image: originalImage,
                        settings: snap
                    ) { value in
                        Task { @MainActor in
                            exportProgress = value
                        }
                    }
                }

                let url = exported.url
                #if DEBUG
                debugPrint("[ContentView] Export returned URL: \(url.lastPathComponent), saving to photo library...")
                #endif
                try await PHPhotoLibrary.shared().performChanges {
                    PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
                }
                #if DEBUG
                debugPrint("[ContentView] Saved to photo library successfully")
                #endif

                try? FileManager.default.removeItem(at: url)

                await MainActor.run {
                    isExporting = false
                    UIApplication.shared.isIdleTimerDisabled = false
                    videoPreviewEngine?.play()
                    if exported.isMissingSound {
                        saveErrorMessage = String(localized: "Alert.Error.MissingSound")
                        showingSaveError = true
                    } else {
                        showDoneIndicator()
                    }
                    #if DEBUG
                    debugPrint("[ContentView] Export flow complete, UI reset")
                    #endif
                }
            } catch {
                #if DEBUG
                debugPrint("[ContentView] Export error: \(error)")
                #endif
                await MainActor.run {
                    isExporting = false
                    UIApplication.shared.isIdleTimerDisabled = false
                    videoPreviewEngine?.play()
                    saveErrorMessage = error.localizedDescription
                    showingSaveError = true
                }
            }
        }
    }

    func savePhoto() {
        guard let imageToSave = videoPreviewEngine?.currentFrame else { return }
        let saver = ImageSaver {
            showDoneIndicator()
        } onError: { error in
            saveErrorMessage = error.localizedDescription
            showingSaveError = true
        }
        saver.save(image: imageToSave)
    }

    func showDoneIndicator() {
        showingDone = true
        Task {
            try? await Task.sleep(for: .seconds(1))
            showingDone = false
        }
    }
}
