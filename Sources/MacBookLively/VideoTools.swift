import AppKit
import AVFoundation
import LivelyCore
import VideoToolbox

struct VideoFacts {
    var width: Int, height: Int, duration: Double, frameRate: Double, byteCount: Int64, codec: FourCharCode
}

/// Upper limits for a stored video. Smaller videos are never enlarged.
struct VideoQuality: Equatable {
    var maxShortSide: CGFloat?
    var maxFrameRate: Double?
    static let original = VideoQuality()

    /// The same steps as YouTube's menu; 0 keeps the original.
    static let resolutions = [0, 2160, 1440, 1080, 720, 480, 360, 240, 144]

    /// Up to 1.1.0 there were three fixed choices, which also set the frame rate.
    static func migrate(_ defaults: UserDefaults = .standard) {
        guard let old = defaults.string(forKey: "importQuality") else { return }
        if let resolution = ["balanced": 1440, "saver": 1080][old] {
            defaults.set(resolution, forKey: "fileResolution")
            defaults.set(true, forKey: "fileLimits30")
        }
        defaults.removeObject(forKey: "importQuality")
    }
}

enum VideoTools {
    static let canPlayAV1 = VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1)

    static func facts(_ url: URL) async throws -> VideoFacts {
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              (try? await asset.load(.isPlayable)) == true else {
            throw UserMessage(L("macOS can't play this video. Please use an MP4, MOV or M4V file.", "macOS bu videoyu oynatamıyor. Lütfen MP4, MOV ya da M4V dosyası kullan."))
        }
        let (size, transform, rate, formats) = try await track.load(.naturalSize, .preferredTransform, .nominalFrameRate, .formatDescriptions)
        let shown = size.applying(transform)
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, duration > 0 else { throw UserMessage(L("This video has no length.", "Bu videonun süresi okunamadı.")) }
        let bytes = try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber
        return VideoFacts(width: Int(abs(shown.width).rounded()), height: Int(abs(shown.height).rounded()), duration: duration,
                          frameRate: Double(rate), byteCount: bytes?.int64Value ?? 0,
                          codec: formats.first.map(CMFormatDescriptionGetMediaSubType) ?? 0)
    }

    /// Where the last frame really ends. Fragmented MP4s, which is what YouTube serves, can claim twice their
    /// length; a loop would then freeze on the last frame. Reads the samples without decoding them.
    static func contentEnd(_ url: URL) async throws -> Double? {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { return nil }
        return try await Task.detached(priority: .utility) {
            let reader = try AVAssetReader(asset: asset)
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
            output.alwaysCopiesSampleData = false
            guard reader.canAdd(output) else { return nil }
            reader.add(output)
            guard reader.startReading() else { return nil }
            var end = 0.0
            while let sample = output.copyNextSampleBuffer() {
                // Empty buffers only mark the claimed end; they carry no picture.
                guard CMSampleBufferGetNumSamples(sample) > 0 else { continue }
                let start = CMSampleBufferGetPresentationTimeStamp(sample).seconds
                let length = CMSampleBufferGetDuration(sample).seconds
                if start.isFinite { end = max(end, start + (length.isFinite ? length : 0)) }
            }
            return reader.status == .completed && end > 0 ? end : nil
        }.value
    }

    /// The range to keep when a file claims to be longer than its content, otherwise nil.
    static func excessLengthFix(_ url: URL, claimed: Double) async throws -> ClosedRange<Double>? {
        guard let end = try await contentEnd(url), end > 0.5, claimed - end > 0.05 else { return nil }
        return 0...end
    }

    static func writeThumbnail(of video: URL, to target: URL, size: CGFloat = 960) async throws {
        let asset = AVURLAsset(url: video)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: size, height: size)
        let duration = try await asset.load(.duration).seconds
        // A little way in, because many videos fade in from black.
        let image = try await generator.image(at: CMTime(seconds: min(duration * 0.2, 5), preferredTimescale: 600)).image
        guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            throw UserMessage(L("Couldn't create a preview image.", "Önizleme görseli oluşturulamadı."))
        }
        try png.write(to: target, options: .atomic)
    }

    /// Whether `convert` has anything to do.
    static func needsWork(_ facts: VideoFacts, quality: VideoQuality, clip: ClosedRange<Double>?) -> Bool {
        if clip != nil { return true }
        if let limit = quality.maxShortSide, CGFloat(min(facts.width, facts.height)) > limit { return true }
        if let limit = quality.maxFrameRate, facts.frameRate > limit + 1 { return true }
        return false
    }

    /// Trims, scales and drops the sound. Re-encodes to HEVC only when size, frame rate or `forceHEVC` require it.
    static func convert(_ source: URL, to target: URL, quality: VideoQuality, clip: ClosedRange<Double>? = nil,
                        forceHEVC: Bool = false, progress: @escaping @MainActor (Double) -> Void = { _ in }) async throws {
        let facts = try await facts(source)
        let asset = AVURLAsset(url: source)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw UserMessage("No video track") }
        let (natural, transform, trackRange) = try await track.load(.naturalSize, .preferredTransform, .timeRange)

        var range = trackRange
        if let clip {
            let wanted = CMTimeRange(start: CMTime(seconds: clip.lowerBound, preferredTimescale: 600), end: CMTime(seconds: clip.upperBound, preferredTimescale: 600))
            range = wanted.intersection(trackRange)
            guard range.duration.seconds > 0.5 else {
                throw UserMessage(L("The start time is past the end of the video.", "Başlangıç zamanı videonun sonundan ileride."))
            }
        }
        let composition = AVMutableComposition()
        guard let copy = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw UserMessage("Composition failed") }
        try copy.insertTimeRange(range, of: track, at: .zero)
        copy.preferredTransform = transform

        let encode = forceHEVC || needsWork(facts, quality: quality, clip: nil)
        guard let export = AVAssetExportSession(asset: composition, presetName: encode ? AVAssetExportPresetHEVCHighestQuality : AVAssetExportPresetPassthrough) else {
            throw UserMessage(L("This video can't be converted.", "Bu video dönüştürülemiyor."))
        }
        if needsWork(facts, quality: quality, clip: nil) {
            let short = CGFloat(min(facts.width, facts.height))
            let scale = min(1, (quality.maxShortSide ?? short) / short)
            let even = { (value: CGFloat) in (value * scale / 2).rounded() * 2 }
            let video = AVMutableVideoComposition()
            video.renderSize = CGSize(width: even(CGFloat(facts.width)), height: even(CGFloat(facts.height)))
            let rate = min(facts.frameRate > 0 ? facts.frameRate : 30, quality.maxFrameRate ?? 240)
            video.frameDuration = CMTime(seconds: 1 / rate, preferredTimescale: 60000)
            // Rotated recordings can land at a negative origin; bring them back to zero.
            let box = CGRect(origin: .zero, size: natural).applying(transform)
            let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: copy)
            layer.setTransform(transform.concatenating(.init(translationX: -box.minX, y: -box.minY)).concatenating(.init(scaleX: scale, y: scale)), at: .zero)
            let instruction = AVMutableVideoCompositionInstruction()
            instruction.timeRange = CMTimeRange(start: .zero, duration: composition.duration)
            instruction.layerInstructions = [layer]
            video.instructions = [instruction]
            export.videoComposition = video
        }
        try? FileManager.default.removeItem(at: target)
        export.outputURL = target
        export.outputFileType = target.pathExtension.lowercased() == "mov" ? .mov : .mp4
        export.shouldOptimizeForNetworkUse = false

        let reporter = Task { @MainActor in
            while !Task.isCancelled {
                progress(Double(export.progress))
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
        defer { reporter.cancel() }
        await withTaskCancellationHandler { await export.export() } onCancel: { export.cancelExport() }
        if Task.isCancelled { try? FileManager.default.removeItem(at: target); throw CancellationError() }
        guard export.status == .completed else {
            try? FileManager.default.removeItem(at: target)
            throw export.error ?? UserMessage(L("The conversion failed.", "Dönüştürme başarısız oldu."))
        }
    }
}
