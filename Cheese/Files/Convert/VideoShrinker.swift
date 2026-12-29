import AVFoundation
import CoreMedia
import VideoToolbox

/// Re-encodes a video with the Space Saver settings: HEVC, long edge up to 1920 px, up to 30 fps,
/// and each audio track as mono AAC. Rotation and colours stay.
enum VideoShrinker {
    /// Writes `output`, which must not exist. Throws `CancellationError` when the task is cancelled.
    /// `progress` gets 0…1.
    @concurrent
    static func shrink(_ input: URL, to output: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        // Without this, a long job crawls once macOS puts the menu bar app to nap.
        let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Shrinking a video")
        defer { ProcessInfo.processInfo.endActivity(activity) }
        let source = try await Source(input)
        let session = try Session(source, output: output)
        do {
            try await session.run(progress: progress)
        } catch {
            session.cancel()
            throw error
        }
    }

    /// What has to be known about the video before converting it.
    private struct Source {
        var name: String
        var asset: AVURLAsset
        var duration: CMTime
        var video: AVAssetTrack
        var size: CGSize
        var transform: CGAffineTransform
        var isHDR: Bool
        var audio: [AudioTrack] = []

        struct AudioTrack {
            var track: AVAssetTrack
            var isEnabled: Bool
            var languageCode: String?
            var languageTag: String?
        }

        init(_ url: URL) async throws {
            name = url.lastPathComponent
            asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
            let tracks: [AVAssetTrack]
            do {
                guard try await !asset.load(.hasProtectedContent) else {
                    throw FileToolError.message("\(url.lastPathComponent) is copy-protected.")
                }
                duration = try await asset.load(.duration)
                tracks = try await asset.load(.tracks)
            } catch let error as FileToolError {
                throw error
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw FileToolError.unreadable(url.lastPathComponent)
            }
            guard let video = tracks.first(where: { $0.mediaType == .video }), duration.isNumeric, duration > .zero else {
                throw FileToolError.message("\(url.lastPathComponent) has no video.")
            }
            self.video = video
            size = try await video.load(.naturalSize)
            transform = try await video.load(.preferredTransform)
            isHDR = try await video.load(.mediaCharacteristics).contains(.containsHDRVideo)
            for track in tracks where track.mediaType == .audio {
                // Better no result than one that silently lost its sound.
                guard try await track.load(.isDecodable) else {
                    throw FileToolError.message("\(url.lastPathComponent) has sound this Mac can’t read.")
                }
                audio.append(AudioTrack(
                    track: track, isEnabled: try await track.load(.isEnabled),
                    languageCode: try await track.load(.languageCode), languageTag: try await track.load(.extendedLanguageTag)
                ))
            }
        }
    }

    /// One conversion, reading and writing track by track from a single task.
    private final class Session {
        private struct AudioPipe {
            var output: AVAssetReaderOutput
            var input: AVAssetWriterInput
            var isFinished = false
        }

        private let name: String
        private let reader: AVAssetReader
        private let writer: AVAssetWriter
        private let duration: CMTime
        private let videoOutput: AVAssetReaderTrackOutput
        private let videoInput: AVAssetWriterInput
        private var audio: [AudioPipe] = []

        private var cap = FrameRateCap(interval: RecordingOutputPlan.minimumFrameInterval)
        private var held: CMSampleBuffer?
        private var lastFrame: CMSampleBuffer?
        /// Frames picked but not yet taken by the encoder.
        private var ready: [CMSampleBuffer] = []
        private var hasReadVideo = false
        private var isVideoFinished = false

        init(_ source: Source, output: URL) throws {
            name = source.name
            duration = source.duration
            reader = try AVAssetReader(asset: source.asset)
            writer = try AVAssetWriter(outputURL: output, fileType: .mp4)

            videoOutput = AVAssetReaderTrackOutput(track: source.video, outputSettings: [
                kCVPixelBufferPixelFormatTypeKey as String: source.isHDR
                    ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
            ])
            videoOutput.alwaysCopiesSampleData = false

            let plan = RecordingOutputPlan(pixelWidth: Int(source.size.width.rounded()), pixelHeight: Int(source.size.height.rounded()))
            var settings = plan.spaceSaver.outputSettings
            settings[AVVideoScalingModeKey] = AVVideoScalingModeResize
            if source.isHDR, var compression = settings[AVVideoCompressionPropertiesKey] as? [String: Any] {
                compression[AVVideoProfileLevelKey] = kVTProfileLevel_HEVC_Main10_AutoLevel as String
                settings[AVVideoCompressionPropertiesKey] = compression
            }
            // Checked first: an input made with settings the Mac can't do raises an exception.
            guard writer.canApply(outputSettings: settings, forMediaType: .video) else {
                throw FileToolError.message("This Mac can’t shrink a \(plan.spaceSaver.width)×\(plan.spaceSaver.height) video.")
            }
            videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
            videoInput.expectsMediaDataInRealTime = false
            // The rotation moves the picture back into view by its size, which has changed.
            var transform = source.transform
            transform.tx *= CGFloat(plan.spaceSaver.width) / max(source.size.width, 1)
            transform.ty *= CGFloat(plan.spaceSaver.height) / max(source.size.height, 1)
            videoInput.transform = transform

            try add(videoOutput, videoInput)
            for track in source.audio {
                // The mix output blends all channels; the writer alone might keep only one.
                let output = AVAssetReaderAudioMixOutput(audioTracks: [track.track], audioSettings: [
                    AVFormatIDKey: kAudioFormatLinearPCM,
                    AVSampleRateKey: plan.audio.sampleRate,
                    AVNumberOfChannelsKey: plan.audio.channels,
                    AVLinearPCMBitDepthKey: 32,
                    AVLinearPCMIsFloatKey: true,
                    AVLinearPCMIsNonInterleaved: false,
                    AVLinearPCMIsBigEndianKey: false,
                ])
                output.alwaysCopiesSampleData = false
                let input = AVAssetWriterInput(mediaType: .audio, outputSettings: plan.audio.outputSettings)
                input.expectsMediaDataInRealTime = false
                input.marksOutputTrackAsEnabled = track.isEnabled
                input.languageCode = track.languageCode
                input.extendedLanguageTag = track.languageTag
                try add(output, input)
                audio.append(AudioPipe(output: output, input: input))
            }
        }

        private func add(_ output: AVAssetReaderOutput, _ input: AVAssetWriterInput) throws {
            guard reader.canAdd(output), writer.canAdd(input) else {
                throw FileToolError.unreadable(name)
            }
            reader.add(output)
            writer.add(input)
        }

        func run(progress: (Double) -> Void) async throws {
            guard reader.startReading() else { throw reader.error ?? FileToolError.unreadable(name) }
            guard writer.startWriting() else { throw writerError }
            writer.startSession(atSourceTime: .zero)

            while !isVideoFinished || audio.contains(where: { !$0.isFinished }) {
                try Task.checkCancellation()
                var hasMoved = try writeVideo()
                for index in audio.indices {
                    hasMoved = try writeAudio(index) || hasMoved
                }
                if hasMoved {
                    if let lastFrame {
                        progress(min(max(lastFrame.presentationTimeStamp.seconds / duration.seconds, 0), 1))
                    }
                } else {
                    guard writer.status == .writing else { throw writerError }
                    try await Task.sleep(for: .milliseconds(3))
                }
            }
            guard lastFrame != nil else { throw FileToolError.message("\(name) has no video.") }
            writer.endSession(atSourceTime: duration)
            await writer.finishWriting()
            try Task.checkCancellation()
            guard writer.status == .completed else { throw writerError }
            progress(1)
        }

        func cancel() {
            reader.cancelReading()
            if writer.status == .writing {
                writer.cancelWriting()
            }
        }

        private var writerError: any Error {
            writer.error ?? FileToolError.message("The smaller copy of \(name) couldn’t be written.")
        }

        /// Writes at most one frame. Returns false when the encoder has to catch up first.
        private func writeVideo() throws -> Bool {
            guard !isVideoFinished, videoInput.isReadyForMoreMediaData else { return false }
            if ready.isEmpty, !hasReadVideo {
                try readFrame()
            }
            if !ready.isEmpty {
                let frame = ready.removeFirst()
                guard videoInput.append(frame) else { throw writerError }
                lastFrame = frame
            } else if hasReadVideo {
                videoInput.markAsFinished()
                isVideoFinished = true
            }
            return true
        }

        private func readFrame() throws {
            guard let frame = try next(from: videoOutput) else {
                hasReadVideo = true
                if let held, cap.writesHeld(atEnd: duration) {
                    ready.append(held)
                }
                held = nil
                try holdEnding()
                return
            }
            guard frame.imageBuffer != nil else { return }
            let decision = cap.add(frame.presentationTimeStamp)
            if decision.writesHeld, let held {
                ready.append(held)
            }
            held = nil
            if decision.writesNew {
                ready.append(frame)
            } else {
                held = frame
            }
        }

        /// Repeats the last frame just before the end, so a still ending keeps its full length. The
        /// whole movie's end counts: with sound, the picture track may stop at its last change.
        private func holdEnding() throws {
            let interval = RecordingOutputPlan.minimumFrameInterval
            let time = duration - interval
            guard let last = ready.last ?? lastFrame, time - last.presentationTimeStamp > interval else { return }
            ready.append(try CMSampleBuffer(copying: last, withNewTiming: [
                CMSampleTimingInfo(duration: interval, presentationTimeStamp: time, decodeTimeStamp: .invalid),
            ]))
        }

        private func writeAudio(_ index: Int) throws -> Bool {
            let pipe = audio[index]
            guard !pipe.isFinished, pipe.input.isReadyForMoreMediaData else { return false }
            if let sample = try next(from: pipe.output) {
                guard pipe.input.append(sample) else { throw writerError }
            } else {
                pipe.input.markAsFinished()
                audio[index].isFinished = true
            }
            return true
        }

        /// The next sample, or nil at the end of the track.
        private func next(from output: AVAssetReaderOutput) throws -> CMSampleBuffer? {
            if let sample = output.copyNextSampleBuffer() { return sample }
            guard reader.status != .failed else { throw reader.error ?? FileToolError.unreadable(name) }
            return nil
        }
    }
}
