import AVFoundation
import CoreMedia
import VideoToolbox

/// Writes one version of a recording: HEVC at constant quality, with system audio and the
/// microphone on tracks of their own. Frames of another size are scaled to fit.
///
/// Times are movie times, from `RecordingTimeline`. Not thread-safe: use it from one queue.
final class RecordingMovieWriter {
    let url: URL
    let video: RecordingOutputPlan.Video
    private(set) var writtenFrames = 0
    /// Frames the encoder had no room for, or that couldn't be scaled or written.
    private(set) var droppedFrames = 0
    private(set) var droppedAudioSamples = 0

    private let writer: AVAssetWriter
    private let videoInput: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let audioInputs: [RecordingTimeline.Track: AVAssetWriterInput]
    private var scaler: VTPixelTransferSession?
    private var lastFrameTime: CMTime?
    /// Kept so a still ending can be written out at the end.
    private var lastFrame: CVPixelBuffer?

    /// Why writing stopped early (a full disk, for example), or nil.
    var failure: Error? { writer.status == .failed ? writer.error : nil }

    init(
        url: URL,
        video: RecordingOutputPlan.Video,
        audio: RecordingOutputPlan.Audio = RecordingOutputPlan.Audio(),
        systemAudio: Bool = false,
        microphone: Bool = false
    ) throws {
        self.url = url
        self.video = video
        writer = try AVAssetWriter(outputURL: url, fileType: .mp4)

        let videoSettings = video.outputSettings
        // Checked first: an input made with settings the Mac can't do raises an exception.
        guard writer.canApply(outputSettings: videoSettings, forMediaType: .video) else {
            throw RecordingError.export("This Mac can't write a \(video.width)×\(video.height) recording")
        }
        videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        videoInput.expectsMediaDataInRealTime = true
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: videoInput, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            kCVPixelBufferWidthKey as String: video.width,
            kCVPixelBufferHeightKey as String: video.height,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ])
        writer.add(videoInput)

        var audioInputs: [RecordingTimeline.Track: AVAssetWriterInput] = [:]
        for (track, isOn) in [(RecordingTimeline.Track.systemAudio, systemAudio), (.microphone, microphone)] where isOn {
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: audio.outputSettings)
            input.expectsMediaDataInRealTime = true
            writer.add(input)
            audioInputs[track] = input
        }
        self.audioInputs = audioInputs

        guard writer.startWriting() else {
            throw writer.error ?? RecordingError.export("The recording couldn't be written")
        }
    }

    /// The movie starts at its first frame.
    func append(_ frame: CVPixelBuffer, at time: CMTime) {
        guard writer.status == .writing, videoInput.isReadyForMoreMediaData, let buffer = fitted(frame) else {
            droppedFrames += 1
            return
        }
        if lastFrameTime == nil {
            writer.startSession(atSourceTime: time)
        }
        lastFrameTime = time
        lastFrame = buffer
        if adaptor.append(buffer, withPresentationTime: time) {
            writtenFrames += 1
        } else {
            droppedFrames += 1
        }
    }

    /// Sound from before the first frame is left out, and so is a track the writer wasn't made with.
    func append(_ sample: CMSampleBuffer, to track: RecordingTimeline.Track, at time: CMTime) {
        guard lastFrameTime != nil, let input = audioInputs[track] else { return }
        guard writer.status == .writing, input.isReadyForMoreMediaData,
              let shifted = Self.sample(sample, movedTo: time), input.append(shifted)
        else {
            droppedAudioSamples += 1
            return
        }
    }

    /// Ends the movie at `time`, so a still ending keeps its full length.
    func finish(at time: CMTime) async throws {
        guard let lastFrameTime else {
            cancel()
            throw RecordingError.nothingRecorded
        }
        if writer.status == .writing {
            await holdLastFrame(from: lastFrameTime, until: time)
            videoInput.markAsFinished()
            audioInputs.values.forEach { $0.markAsFinished() }
            writer.endSession(atSourceTime: max(time, lastFrameTime + RecordingOutputPlan.minimumFrameInterval))
            await writer.finishWriting()
        }
        if writer.status != .completed {
            throw writer.error ?? RecordingError.export("The recording couldn't be finished")
        }
    }

    /// Repeats the last frame just before the end. The screen sends nothing while it's still, and
    /// ending the session doesn't stretch the last frame when the movie has sound.
    private func holdLastFrame(from lastTime: CMTime, until end: CMTime) async {
        let time = end - RecordingOutputPlan.minimumFrameInterval
        guard let lastFrame, time > lastTime else { return }
        for _ in 0..<100 where !videoInput.isReadyForMoreMediaData && writer.status == .writing {
            try? await Task.sleep(for: .milliseconds(10))
        }
        guard writer.status == .writing, videoInput.isReadyForMoreMediaData else { return }
        _ = adaptor.append(lastFrame, withPresentationTime: time)
        self.lastFrame = nil
    }

    /// Stops and removes the file.
    func cancel() {
        if writer.status == .writing {
            writer.cancelWriting()
        }
        try? FileManager.default.removeItem(at: url)
    }

    private func fitted(_ frame: CVPixelBuffer) -> CVPixelBuffer? {
        if CVPixelBufferGetWidth(frame) == video.width, CVPixelBufferGetHeight(frame) == video.height { return frame }
        if scaler == nil {
            VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &scaler)
        }
        guard let scaler, let pool = adaptor.pixelBufferPool else { return nil }
        var output: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &output)
        guard let output, VTPixelTransferSessionTransferImage(scaler, from: frame, to: output) == noErr else { return nil }
        return output
    }

    private static func sample(_ sample: CMSampleBuffer, movedTo time: CMTime) -> CMSampleBuffer? {
        let shift = time - sample.presentationTimeStamp
        guard shift != .zero else { return sample }
        guard let timings = try? sample.sampleTimingInfos() else { return nil }
        return try? CMSampleBuffer(copying: sample, withNewTiming: timings.map { timing in
            var timing = timing
            timing.presentationTimeStamp = timing.presentationTimeStamp + shift
            if timing.decodeTimeStamp.isValid {
                timing.decodeTimeStamp = timing.decodeTimeStamp + shift
            }
            return timing
        })
    }
}

/// The plan as `AVAssetWriterInput` settings. Shrink Video uses them too.
extension RecordingOutputPlan.Video {
    var outputSettings: [String: Any] {
        [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoQualityKey: quality,
                AVVideoMaxKeyFrameIntervalDurationKey: RecordingOutputPlan.keyFrameInterval,
                AVVideoExpectedSourceFrameRateKey: RecordingOutputPlan.framesPerSecond,
            ] as [String: Any],
        ]
    }
}

extension RecordingOutputPlan.Audio {
    var outputSettings: [String: Any] {
        [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: channels,
            AVEncoderBitRateKey: bitRate,
        ]
    }
}
