import AVFoundation
import CoreMedia
import Foundation
import ScreenCaptureKit
import Synchronization
import Testing
@testable import Cheese

private func seconds(_ value: Double) -> CMTime {
    CMTime(seconds: value, preferredTimescale: 48_000)
}

struct SpaceSaverPolicyTests {
    /// Feeds one block of frames, the first `drops` of them dropped.
    private func block(_ policy: inout SpaceSaverPolicy, drops: Int) -> SpaceSaverLoss? {
        var loss: SpaceSaverLoss?
        for index in 0..<SpaceSaverPolicy.blockLength {
            loss = policy.frameHandled(dropped: index < drops) ?? loss
        }
        return loss
    }

    @Test func onlyDroppingThatGoesOnCounts() {
        var policy = SpaceSaverPolicy()
        #expect(block(&policy, drops: 60) == nil)
        #expect(block(&policy, drops: 60) == nil)
        // A good block starts the count again.
        #expect(block(&policy, drops: SpaceSaverPolicy.tolerableDropsPerBlock) == nil)
        #expect(block(&policy, drops: 6) == nil)
        #expect(block(&policy, drops: 6) == nil)
        #expect(block(&policy, drops: 6) == .cannotKeepUp)
    }

    @Test func aFewDropsNowAndThenAreFine() {
        var policy = SpaceSaverPolicy()
        for _ in 0..<100 {
            #expect(block(&policy, drops: SpaceSaverPolicy.tolerableDropsPerBlock) == nil)
        }
    }

    @Test func littleFreeSpace() {
        #expect(SpaceSaverPolicy.loss(freeBytes: 1_000_000_000) == .lowDiskSpace)
        #expect(SpaceSaverPolicy.loss(freeBytes: SpaceSaverPolicy.minimumFreeBytes) == nil)
        #expect(SpaceSaverPolicy.loss(freeBytes: nil) == nil)
    }
}

/// Made-up samples through the recorder's sink, into real files: no permission needed.
struct RecordingSinkTests {
    /// Capture times are the Mac's clock, far from zero.
    private static let start = 5000.0
    private static let plenty: @Sendable () -> Int64? = { 100_000_000_000 }

    private static func withFolder(_ body: (URL) async throws -> Void) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "CheeseSink-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try await body(folder)
    }

    private static func sink(
        in folder: URL, width: Int = 640, height: Int = 360, sound: Bool = false, makesSpaceSaver: Bool = true,
        freeBytes: @escaping @Sendable () -> Int64? = plenty, onInterrupted: @escaping @Sendable () -> Void = {}
    ) throws -> RecordingSink {
        try RecordingSink(
            folder: folder, outputs: RecordingOutputPlan(pixelWidth: width, pixelHeight: height),
            systemAudio: sound, microphone: sound, makesSpaceSaver: makesSpaceSaver,
            freeBytes: freeBytes, onInterrupted: onInterrupted
        )
    }

    private static func send(_ frame: CVPixelBuffer?, at offset: Double, status: SCFrameStatus = .complete, to sink: RecordingSink) throws {
        let sample = try MadeUp.screenSample(try #require(frame), at: seconds(start + offset), status: status)
        sink.queue.sync { sink.receive(sample, of: .screen) }
    }

    private static func length(_ url: URL) async throws -> Double {
        try await AVURLAsset(url: url).load(.duration).seconds
    }

    /// How bright the middle of the movie's picture is at a time, 0…255.
    private static func brightness(_ url: URL, at time: Double) async throws -> Int {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let image = try await generator.image(at: seconds(time)).image
        var pixel: UInt8 = 0
        let context = CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 1,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        )
        try #require(context).draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return Int(pixel)
    }

    @Test func writesBothVersionsWithSoundAndWithoutThePause() async throws {
        try await Self.withFolder { folder in
            let sink = try Self.sink(in: folder, width: 2560, height: 1440, sound: true)
            // Paused from 1 s to 4 s, stopped at 5 s.
            for step in 0..<(5 * 50) {
                let offset = Double(step) / 50
                let time = seconds(Self.start + offset)
                if step == 50 { sink.pause(at: time) }
                if step == 4 * 50 { sink.resume(at: time) }
                if step % 5 == 0 { try Self.send(MadeUp.frame(step / 5), at: offset, to: sink) }
                let system = try MadeUp.sound(at: time, rate: 48_000, channels: 2)
                let voice = try MadeUp.sound(at: time, rate: 24_000, channels: 1)
                sink.queue.sync {
                    sink.receive(system, of: .audio)
                    sink.receive(voice, of: .microphone)
                }
                try await Task.sleep(for: .milliseconds(4))
            }
            let movie = try await sink.finish(at: seconds(Self.start + 5))
            #expect(movie.spaceSaverLoss == nil)
            let small = try #require(movie.spaceSaver)
            for (url, size) in [(movie.full, CGSize(width: 2560, height: 1440)), (small, CGSize(width: 1920, height: 1080))] {
                let asset = AVURLAsset(url: url)
                #expect(abs(try await asset.load(.duration).seconds - 2) < 0.1)
                let video = try await asset.loadTracks(withMediaType: .video)
                #expect(video.count == 1)
                #expect(try await video.first?.load(.naturalSize) == size)
                let audio = try await asset.loadTracks(withMediaType: .audio)
                #expect(audio.count == 2)
                for track in audio {
                    #expect(abs(try await track.load(.timeRange).duration.seconds - 2) < 0.1)
                    #expect(try MadeUp.loudness(of: track, in: asset) > 0.05)
                }
            }
        }
    }

    /// The screen changed during the pause and then stayed still: no new frame comes after Resume.
    @Test func whatChangedDuringAPauseShowsAfterIt() async throws {
        try await Self.withFolder { folder in
            let sink = try Self.sink(in: folder)
            try Self.send(MadeUp.plain(40), at: 0, to: sink)
            sink.pause(at: seconds(Self.start + 1))
            try Self.send(MadeUp.plain(120), at: 2, to: sink)
            try Self.send(MadeUp.plain(210), at: 3, to: sink)
            sink.resume(at: seconds(Self.start + 10))
            let movie = try await sink.finish(at: seconds(Self.start + 12))
            for url in [movie.full, try #require(movie.spaceSaver)] {
                #expect(abs(try await Self.length(url) - 3) < 0.1)
                #expect(try await Self.brightness(url, at: 0.5) < 80)
                #expect(try await Self.brightness(url, at: 1.5) > 180)
                #expect(try await AVURLAsset(url: url).loadTracks(withMediaType: .audio).isEmpty)
            }
        }
    }

    @Test func aFrameFromThePauseDeliveredLateStillShows() async throws {
        try await Self.withFolder { folder in
            let sink = try Self.sink(in: folder, makesSpaceSaver: false)
            try Self.send(MadeUp.plain(40), at: 0, to: sink)
            sink.pause(at: seconds(Self.start + 1))
            sink.resume(at: seconds(Self.start + 5))
            try Self.send(MadeUp.plain(210), at: 4.99, to: sink)
            let movie = try await sink.finish(at: seconds(Self.start + 6))
            #expect(abs(try await Self.length(movie.full) - 2) < 0.1)
            #expect(try await Self.brightness(movie.full, at: 1.5) > 180)
        }
    }

    @Test func stoppingWhilePausedEndsAtThePause() async throws {
        try await Self.withFolder { folder in
            let sink = try Self.sink(in: folder)
            try Self.send(MadeUp.plain(40), at: 0, to: sink)
            sink.pause(at: seconds(Self.start + 2))
            try Self.send(MadeUp.plain(210), at: 3, to: sink)
            let movie = try await sink.finish(at: seconds(Self.start + 60))
            #expect(abs(try await Self.length(movie.full) - 2) < 0.1)
            #expect(try await Self.brightness(movie.full, at: 1.9) < 80)
        }
    }

    @Test func onlyCompleteFramesCount() async throws {
        try await Self.withFolder { folder in
            let sink = try Self.sink(in: folder)
            for status in [SCFrameStatus.idle, .blank, .suspended, .started, .stopped] {
                try Self.send(MadeUp.plain(210), at: 0, status: status, to: sink)
            }
            await #expect(throws: RecordingError.self) { try await sink.finish(at: seconds(Self.start + 1)) }
        }
    }

    @Test func noSpaceSaverUnlessAskedFor() async throws {
        try await Self.withFolder { folder in
            let sink = try Self.sink(in: folder, makesSpaceSaver: false)
            try Self.send(MadeUp.plain(40), at: 0, to: sink)
            let movie = try await sink.finish(at: seconds(Self.start + 1))
            #expect(movie == RecordedMovie(full: movie.full))
            #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false)) == ["Recording.mp4"])
        }
    }

    /// The disk fills up at 6 s: the small file goes, and Full quality keeps its whole length.
    @Test func lowDiskSpaceDropsOnlyTheSmallFile() async throws {
        try await Self.withFolder { folder in
            let free = Mutex<Int64>(100_000_000_000)
            let sink = try Self.sink(in: folder, freeBytes: { free.withLock { $0 } })
            try Self.send(MadeUp.plain(40), at: 0, to: sink)
            #expect(FileManager.default.fileExists(atPath: folder.appending(path: "Space Saver.mp4").path(percentEncoded: false)))
            free.withLock { $0 = 500_000_000 }
            try Self.send(MadeUp.plain(120), at: 6, to: sink)
            try Self.send(MadeUp.plain(210), at: 8, to: sink)
            let movie = try await sink.finish(at: seconds(Self.start + 10))
            #expect(movie.spaceSaver == nil)
            #expect(movie.spaceSaverLoss == .lowDiskSpace)
            #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false)) == ["Recording.mp4"])
            #expect(abs(try await Self.length(movie.full) - 10) < 0.1)
            #expect(try await Self.brightness(movie.full, at: 9) > 180)
        }
    }

    /// The stream stops by itself at 2 s, and the recording is stopped later.
    @Test func anInterruptedRecordingKeepsWhatItHas() async throws {
        try await Self.withFolder { folder in
            let calls = Mutex(0)
            let sink = try Self.sink(in: folder, onInterrupted: { calls.withLock { $0 += 1 } })
            try Self.send(MadeUp.plain(40), at: 0, to: sink)
            sink.interrupt(at: seconds(Self.start + 2))
            sink.interrupt(at: seconds(Self.start + 3))
            try Self.send(MadeUp.plain(210), at: 4, to: sink)
            let movie = try await sink.finish(at: seconds(Self.start + 30))
            #expect(calls.withLock { $0 } == 1)
            #expect(abs(try await Self.length(movie.full) - 2) < 0.1)
            #expect(abs(try await Self.length(try #require(movie.spaceSaver)) - 2) < 0.1)
        }
    }

    @Test func cancellingLeavesNoFiles() async throws {
        try await Self.withFolder { folder in
            let sink = try Self.sink(in: folder)
            try Self.send(MadeUp.plain(40), at: 0, to: sink)
            await sink.cancel()
            // Late samples are ignored.
            try Self.send(MadeUp.plain(40), at: 1, to: sink)
            #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false)).isEmpty)
        }
    }
}
