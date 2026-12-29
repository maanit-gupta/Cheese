import AVFoundation
import AppKit
import CoreMedia
import Foundation
import ScreenCaptureKit
import Testing
@testable import Cheese

/// Hands each new screen frame to the writers, all on `queue`.
private final class CompareOutput: NSObject, SCStreamOutput, @unchecked Sendable {
    let queue = DispatchQueue(label: "com.maanitgupta.cheese.tests.compare")
    private let writers: [RecordingMovieWriter]

    init(writers: [RecordingMovieWriter]) {
        self.writers = writers
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen,
              let info = (CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              let raw = info[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete,
              let frame = sampleBuffer.imageBuffer
        else { return }
        for writer in writers {
            writer.append(frame, at: sampleBuffer.presentationTimeStamp)
        }
    }
}

enum Compare {
    static let environment = ProcessInfo.processInfo.environment

    static func number(_ key: String, default value: Double) -> Double {
        environment[key].flatMap(Double.init) ?? value
    }

    static func megabytes(_ url: URL) throws -> Double {
        Double(try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) / 1_000_000
    }

    static func cpuSeconds() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec)
            + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1_000_000
    }

    static func savePicture(from movie: URL, at seconds: Double, to url: URL) async throws {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: movie))
        let image = try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image
        try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)
    }
}

/// Records the main display for real, the way Cheese does today and the two planned ways, all at
/// once, and leaves the movies, a still from each and `report.txt` in ~/Movies/Cheese Compare ….
/// Opt-in, and needs Screen Recording for the test host:
///
///     TEST_RUNNER_RECORDING_COMPARE=1 xcodebuild … test -only-testing:CheeseTests/RecordingCompareTests
///
/// Also TEST_RUNNER_COMPARE_SECONDS (60), TEST_RUNNER_COMPARE_FULL_QUALITY (0.65) and
/// TEST_RUNNER_COMPARE_SAVER_QUALITY (0.55). No sound is recorded.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["RECORDING_COMPARE"] == "1"))
struct RecordingCompareTests {
    @Test func recordsTheSameMinuteEachWay() async throws {
        try #require(CGPreflightScreenCaptureAccess(), "Allow Cheese in System Settings → Privacy & Security → Screen Recording first")
        let seconds = Compare.number("COMPARE_SECONDS", default: 60)
        let fullQuality = Compare.number("COMPARE_FULL_QUALITY", default: RecordingOutputPlan.fullQuality)
        let saverQuality = Compare.number("COMPARE_SAVER_QUALITY", default: RecordingOutputPlan.spaceSaverQuality)
        let screen = try #require(NSScreen.main)
        let displayID = try #require(screen.displayID)
        let plan = RecordingPlan(region: screen.frame, displayFrame: screen.frame, scale: screen.backingScaleFactor)

        let stamp = Date.now.formatted(.verbatim(
            "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) at \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits).\(second: .twoDigits)",
            locale: Locale(identifier: "en_US_POSIX"), timeZone: .current, calendar: Calendar(identifier: .gregorian)
        ))
        let folder = URL.moviesDirectory.appending(path: "Cheese Compare \(stamp)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        var outputs = RecordingOutputPlan(pixelWidth: plan.pixelWidth, pixelHeight: plan.pixelHeight)
        outputs.full.quality = fullQuality
        outputs.spaceSaver.quality = saverQuality
        let full = try RecordingMovieWriter(url: folder.appending(path: "2 Full quality.mp4"), video: outputs.full)
        let saver = try RecordingMovieWriter(url: folder.appending(path: "3 Space Saver.mp4"), video: outputs.spaceSaver)
        let output = CompareOutput(writers: [full, saver])

        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        let display = try #require(content.displays.first { $0.displayID == displayID })
        let configuration = SCStreamConfiguration()
        configuration.width = plan.pixelWidth
        configuration.height = plan.pixelHeight
        configuration.minimumFrameInterval = RecordingOutputPlan.minimumFrameInterval
        configuration.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        configuration.showsCursor = true
        configuration.queueDepth = 8
        let stream = SCStream(filter: SCContentFilter(display: display, excludingWindows: []), configuration: configuration, delegate: nil)
        try stream.addStreamOutput(output, type: .screen, sampleHandlerQueue: output.queue)

        let today = SCKScreenRecorder()
        let cpuBefore = Compare.cpuSeconds()
        try await today.start(RecordingRequest(
            displayID: displayID, plan: plan, includedWindowIDs: [], systemAudio: false, microphone: false, microphoneID: nil, spaceSaver: false
        ))
        try await stream.startCapture()
        try await Task.sleep(for: .seconds(seconds))
        let end = CMClockGetTime(CMClockGetHostTimeClock())
        try await stream.stopCapture()
        output.queue.sync {}
        let cpu = (Compare.cpuSeconds() - cpuBefore) / seconds * 100
        let todayMovie = folder.appending(path: "1 Today.mp4")
        let recorded = try await today.stop()
        try FileManager.default.moveItem(at: recorded, to: todayMovie)
        try? FileManager.default.removeItem(at: recorded.deletingLastPathComponent())
        try await full.finish(at: end)
        try await saver.finish(at: end)

        var report = "Main display, \(Int(seconds)) s, no sound\n\n"
        for (name, url) in [("Today (H.264, 60 fps)", todayMovie), ("Full quality (HEVC, \(fullQuality))", full.url), ("Space Saver (HEVC, \(saverQuality))", saver.url)] {
            let asset = AVURLAsset(url: url)
            let duration = try await asset.load(.duration).seconds
            let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
            let size = try await track.load(.naturalSize)
            let megabytes = try Compare.megabytes(url)
            #expect(duration > seconds * 0.9)
            report += "\(name): \(Int(size.width))×\(Int(size.height)), \(megabytes.formatted(.number.precision(.fractionLength(1)))) MB, "
                + "about \((megabytes / duration * 1800).formatted(.number.precision(.fractionLength(0)))) MB per 30 min\n"
            try await Compare.savePicture(from: url, at: duration / 2, to: url.deletingPathExtension().appendingPathExtension("png"))
        }
        report += "\nFrames written / dropped: Full \(full.writtenFrames) / \(full.droppedFrames), Space Saver \(saver.writtenFrames) / \(saver.droppedFrames)\n"
        report += "Cheese CPU: \(Int(cpu))% of one core, with all three recordings running\n"
        report += "Heat at the end: \(["normal", "fair", "serious", "critical"][min(ProcessInfo.processInfo.thermalState.rawValue, 3)])\n"
        try report.write(to: folder.appending(path: "report.txt"), atomically: true, encoding: .utf8)
        print(report + folder.path(percentEncoded: false))
    }
}
