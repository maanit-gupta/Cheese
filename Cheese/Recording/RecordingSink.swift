import AVFoundation
import ScreenCaptureKit
import os

/// A finished recording, in a temporary folder.
struct RecordedMovie: Equatable, Sendable {
    /// The Full quality movie.
    var full: URL
    /// The Space Saver movie of the same recording, unless it wasn't asked for or was given up.
    var spaceSaver: URL?
    /// Why there is no Space Saver movie although one was asked for.
    var spaceSaverLoss: SpaceSaverLoss?
}

/// Takes the stream's frames and sound and writes both versions of the recording, without the pauses.
///
/// Everything mutable is used only on `queue`, where the stream delivers its samples, until `finish`
/// has closed the sink; that's what makes it safe to share.
final class RecordingSink: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "com.maanitgupta.cheese.recording", qos: .userInitiated)

    private let full: RecordingMovieWriter
    private var spaceSaver: RecordingMovieWriter?
    private var loss: SpaceSaverLoss?
    private var policy = SpaceSaverPolicy()
    private let freeBytes: @Sendable () -> Int64?
    private let onInterrupted: @Sendable () -> Void
    private var lastDiskCheck: CMTime?

    private var timeline = RecordingTimeline()
    /// The newest frame seen while paused. The screen sends nothing while it's still, so this may be
    /// the only picture of what changed during the pause.
    private var frameFromPause: CVPixelBuffer?
    private var resumedAt: CMTime?
    /// When capturing or writing failed; the recording ends there.
    private var interruptedAt: CMTime?
    private var isClosed = false

    /// `onInterrupted` is called at most once, on `queue`, when nothing more can be recorded.
    init(
        folder: URL,
        outputs: RecordingOutputPlan,
        systemAudio: Bool,
        microphone: Bool,
        makesSpaceSaver: Bool,
        freeBytes: (@Sendable () -> Int64?)? = nil,
        onInterrupted: @escaping @Sendable () -> Void = {}
    ) throws {
        full = try RecordingMovieWriter(
            url: folder.appending(path: "Recording.mp4"), video: outputs.full, audio: outputs.audio,
            systemAudio: systemAudio, microphone: microphone
        )
        self.freeBytes = freeBytes ?? { Self.freeBytes(at: folder) }
        self.onInterrupted = onInterrupted
        super.init()
        guard makesSpaceSaver else { return }
        do {
            spaceSaver = try RecordingMovieWriter(
                url: folder.appending(path: "Space Saver.mp4"), video: outputs.spaceSaver, audio: outputs.audio,
                systemAudio: systemAudio, microphone: microphone
            )
        } catch {
            giveUpSpaceSaver(.writingFailed)
        }
    }

    // MARK: From the stream

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        receive(sampleBuffer, of: type)
    }

    func stream(_ stream: SCStream, didStopWithError error: any Error) {
        Logger.recording.error("Recording stream stopped: \(error.localizedDescription, privacy: .public)")
        interrupt(at: CMClockGetTime(CMClockGetHostTimeClock()))
    }

    /// Call on `queue`.
    func receive(_ sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard !isClosed, interruptedAt == nil else { return }
        switch type {
        case .screen:
            guard Self.isComplete(sample), let frame = sample.imageBuffer else { return }
            receive(frame, at: sample.presentationTimeStamp)
        case .audio:
            receive(sample, on: .systemAudio)
        case .microphone:
            receive(sample, on: .microphone)
        @unknown default:
            return
        }
        if let failure = full.failure {
            Logger.recording.error("Recording can't be written: \(failure.localizedDescription, privacy: .public)")
            markInterrupted(at: sample.presentationTimeStamp)
        }
    }

    private func receive(_ frame: CVPixelBuffer, at time: CMTime) {
        if let position = timeline.place(time, on: .video) {
            write(frame, at: position)
        } else if timeline.isPaused {
            frameFromPause = frame
        } else if let resumedAt, time < resumedAt, let position = timeline.place(resumedAt, on: .video) {
            // Captured during the pause, delivered after it.
            write(frame, at: position)
        }
        checkDisk(at: time)
    }

    private func receive(_ sample: CMSampleBuffer, on track: RecordingTimeline.Track) {
        guard let position = timeline.place(sample.presentationTimeStamp, duration: sample.duration, on: track) else { return }
        full.append(sample, to: track, at: position)
        spaceSaver?.append(sample, to: track, at: position)
    }

    private func write(_ frame: CVPixelBuffer, at position: CMTime) {
        let droppedBefore = full.droppedFrames + (spaceSaver?.droppedFrames ?? 0)
        full.append(frame, at: position)
        guard let spaceSaver else { return }
        spaceSaver.append(frame, at: position)
        if spaceSaver.failure != nil {
            giveUpSpaceSaver(.writingFailed)
        } else if let loss = policy.frameHandled(dropped: full.droppedFrames + spaceSaver.droppedFrames > droppedBefore) {
            // Frames missing from the Full quality file count too: one file less helps it as well.
            giveUpSpaceSaver(loss)
        }
    }

    private func checkDisk(at time: CMTime) {
        guard spaceSaver != nil else { return }
        if let lastDiskCheck, (time - lastDiskCheck).seconds < SpaceSaverPolicy.diskCheckInterval { return }
        lastDiskCheck = time
        if let loss = SpaceSaverPolicy.loss(freeBytes: freeBytes()) {
            giveUpSpaceSaver(loss)
        }
    }

    private func giveUpSpaceSaver(_ reason: SpaceSaverLoss) {
        spaceSaver?.cancel()
        spaceSaver = nil
        loss = reason
        Logger.recording.notice("Space Saver version given up (\(reason.rawValue, privacy: .public)); Full quality goes on")
    }

    // MARK: Control (times are on the host clock)

    func pause(at time: CMTime) {
        queue.async { self.timeline.pause(at: time) }
    }

    func resume(at time: CMTime) {
        queue.async {
            guard self.timeline.isPaused, !self.isClosed else { return }
            self.timeline.resume(at: time)
            self.resumedAt = time
            if let frame = self.frameFromPause, let position = self.timeline.place(time, on: .video) {
                self.write(frame, at: position)
            }
            self.frameFromPause = nil
        }
    }

    /// Nothing more will come; what's recorded so far is kept.
    func interrupt(at time: CMTime) {
        queue.async { self.markInterrupted(at: time) }
    }

    private func markInterrupted(at time: CMTime) {
        guard !isClosed, interruptedAt == nil else { return }
        interruptedAt = time
        onInterrupted()
    }

    /// Ends both movies at `time`, or where the recording was interrupted.
    @concurrent
    func finish(at time: CMTime) async throws -> RecordedMovie {
        let end = await close(at: time)
        if let writer = spaceSaver {
            do {
                try await writer.finish(at: end)
            } catch {
                giveUpSpaceSaver(.writingFailed)
            }
        }
        do {
            try await full.finish(at: end)
        } catch {
            // Better the smaller version than nothing.
            guard let spaceSaver else { throw error }
            Logger.recording.error("Full quality couldn't be finished, keeping Space Saver: \(error.localizedDescription, privacy: .public)")
            return RecordedMovie(full: spaceSaver.url)
        }
        Logger.recording.notice("Recording written: \(self.full.writtenFrames) frames, \(self.full.droppedFrames) dropped; Space Saver \(self.spaceSaver?.writtenFrames ?? 0), \(self.spaceSaver?.droppedFrames ?? 0) dropped")
        return RecordedMovie(full: full.url, spaceSaver: spaceSaver?.url, spaceSaverLoss: loss)
    }

    /// Stops writing and removes both files.
    func cancel() async {
        _ = await close(at: .zero)
        full.cancel()
        spaceSaver?.cancel()
    }

    /// After this the queue no longer touches the writers. Returns the movie time of the end.
    private func close(at time: CMTime) async -> CMTime {
        await withCheckedContinuation { continuation in
            queue.async {
                self.isClosed = true
                self.frameFromPause = nil
                continuation.resume(returning: self.timeline.position(of: self.interruptedAt.map { min($0, time) } ?? time))
            }
        }
    }

    // MARK: Helpers

    /// The stream also reports idle and blank screens, which carry no new picture.
    private static func isComplete(_ sample: CMSampleBuffer) -> Bool {
        guard let info = (CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              let status = info[.status] as? Int
        else { return false }
        return SCFrameStatus(rawValue: status) == .complete
    }

    /// Plain free space, or what macOS would clear for something important when that's more. The
    /// second is slower to ask for, so only when the first looks low.
    private static func freeBytes(at folder: URL) -> Int64? {
        let values = try? folder.resourceValues(forKeys: [.volumeAvailableCapacityKey])
        guard let plain = values?.volumeAvailableCapacity.map(Int64.init) else { return nil }
        guard plain < SpaceSaverPolicy.minimumFreeBytes else { return plain }
        let important = try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return max(plain, important?.volumeAvailableCapacityForImportantUsage ?? 0)
    }
}
