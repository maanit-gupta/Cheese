import CoreMedia
import Foundation
import ScreenCaptureKit
import os

/// What to record: part of one display, which of Cheese's windows appear in it, and the audio.
struct RecordingRequest: Sendable {
    var displayID: CGDirectDisplayID
    var plan: RecordingPlan
    /// Cheese windows that belong in the video (the cursor halo, the webcam, Draw's canvases).
    /// Every other Cheese window stays out.
    var includedWindowIDs: [CGWindowID]
    var systemAudio: Bool
    var microphone: Bool
    var microphoneID: String?
    /// Also write the smaller Space Saver version.
    var spaceSaver: Bool
}

enum RecordingError: LocalizedError {
    case displayNotFound
    case couldNotStart(String)
    case nothingRecorded
    case export(String)

    var errorDescription: String? {
        switch self {
        case .displayNotFound: "The display isn't available"
        case let .couldNotStart(reason): reason
        case .nothingRecorded: "Nothing was recorded"
        case let .export(reason): reason
        }
    }
}

/// Records the screen to a movie, with pauses.
@MainActor
protocol ScreenRecording: AnyObject {
    /// Called when nothing more can be recorded (the display went away, or macOS stopped the
    /// recording). `stop()` still returns what was recorded until then.
    var onInterrupted: (() -> Void)? { get set }
    func start(_ request: RecordingRequest) async throws
    func pause() async throws
    func resume() async throws
    /// Ends the recording and returns its movies, in a temporary folder of their own.
    func stop() async throws -> RecordedMovie
    /// Ends the recording and throws it away.
    func discard() async
}

/// ScreenCaptureKit recording that writes the Full quality and Space Saver movies at the same time,
/// from one stream. Pauses are left out of the files, so each version is one file from start to end.
@MainActor
final class DualScreenRecorder: ScreenRecording {
    var onInterrupted: (() -> Void)?

    private var stream: SCStream?
    private var sink: RecordingSink?
    private var folder: URL?

    func start(_ request: RecordingRequest) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard let display = content.displays.first(where: { $0.displayID == request.displayID }) else {
            throw RecordingError.displayNotFound
        }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let cheese = content.applications.filter { $0.processID == ownPID }
        let included = content.windows.filter { request.includedWindowIDs.contains($0.windowID) }
        let filter = SCContentFilter(display: display, excludingApplications: cheese, exceptingWindows: included)

        do {
            let folder = FileManager.default.temporaryDirectory.appending(path: "CheeseRecording-\(UUID().uuidString)", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            self.folder = folder
            let sink = try RecordingSink(
                folder: folder,
                outputs: RecordingOutputPlan(pixelWidth: request.plan.pixelWidth, pixelHeight: request.plan.pixelHeight),
                systemAudio: request.systemAudio, microphone: request.microphone, makesSpaceSaver: request.spaceSaver,
                onInterrupted: { [weak self] in Task { @MainActor in self?.interrupted(in: folder) } }
            )
            self.sink = sink
            let stream = SCStream(filter: filter, configuration: Self.configuration(for: request), delegate: sink)
            self.stream = stream
            try stream.addStreamOutput(sink, type: .screen, sampleHandlerQueue: sink.queue)
            if request.systemAudio {
                try stream.addStreamOutput(sink, type: .audio, sampleHandlerQueue: sink.queue)
            }
            if request.microphone {
                try stream.addStreamOutput(sink, type: .microphone, sampleHandlerQueue: sink.queue)
            }
            try await stream.startCapture()
        } catch {
            await discard()
            throw RecordingError.couldNotStart(error.localizedDescription)
        }
        Logger.recording.notice("Recording started (\(request.plan.pixelWidth)×\(request.plan.pixelHeight) px)")
    }

    func pause() async throws {
        sink?.pause(at: Self.now)
    }

    func resume() async throws {
        sink?.resume(at: Self.now)
    }

    func stop() async throws -> RecordedMovie {
        let end = Self.now
        guard let sink else { throw RecordingError.nothingRecorded }
        // Samples captured after this moment are left out, however long stopping takes.
        sink.pause(at: end)
        // Fails when the stream already stopped by itself; its samples are in all the same.
        try? await stream?.stopCapture()
        stream = nil
        self.sink = nil
        let movie = try await sink.finish(at: end)
        // The files belong to the caller now: a later `discard()` mustn't touch them.
        folder = nil
        return movie
    }

    func discard() async {
        try? await stream?.stopCapture()
        stream = nil
        await sink?.cancel()
        sink = nil
        if let folder {
            try? FileManager.default.removeItem(at: folder)
        }
        folder = nil
    }

    /// An interruption that arrives after its recording was stopped or restarted means nothing.
    private func interrupted(in folder: URL) {
        guard sink != nil, self.folder == folder else { return }
        onInterrupted?()
    }

    /// The clock the stream's samples are timed by.
    private static var now: CMTime { CMClockGetTime(CMClockGetHostTimeClock()) }

    private static func configuration(for request: RecordingRequest) -> SCStreamConfiguration {
        let configuration = SCStreamConfiguration()
        configuration.sourceRect = request.plan.sourceRect
        configuration.width = request.plan.pixelWidth
        configuration.height = request.plan.pixelHeight
        configuration.minimumFrameInterval = RecordingOutputPlan.minimumFrameInterval
        configuration.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        configuration.showsCursor = true
        configuration.queueDepth = 8
        configuration.capturesAudio = request.systemAudio
        configuration.excludesCurrentProcessAudio = true
        configuration.captureMicrophone = request.microphone
        if request.microphone, let id = request.microphoneID {
            configuration.microphoneCaptureDeviceID = id
        }
        return configuration
    }
}
