import AVFoundation
import CoreMedia
import Foundation
import Testing
@testable import Cheese

private func seconds(_ value: Double) -> CMTime {
    CMTime(seconds: value, preferredTimescale: 48_000)
}

struct RecordingOutputPlanTests {
    @Test func bothVersionsFollowTheCapturedSize() {
        let plan = RecordingOutputPlan(pixelWidth: 3024, pixelHeight: 1964)
        #expect(plan.full == .init(width: 3024, height: 1964, quality: 0.65))
        #expect(plan.spaceSaver == .init(width: 1920, height: 1246, quality: 0.55))
        #expect(plan.audio == .init(sampleRate: 48_000, channels: 1, bitRate: 64_000))
        #expect(RecordingOutputPlan.minimumFrameInterval == CMTime(value: 1, timescale: 30))
        #expect(RecordingOutputPlan.keyFrameInterval == 10)
    }

    @Test func spaceSaverIsCappedEvenAndNeverEnlarged() {
        #expect(RecordingOutputPlan.spaceSaverSize(width: 1080, height: 3840) == (540, 1920))
        #expect(RecordingOutputPlan.spaceSaverSize(width: 800, height: 601) == (800, 600))
        #expect(RecordingOutputPlan.spaceSaverSize(width: 4000, height: 2) == (1920, 2))
        // The long edge is exactly 1920 whatever the source, with no rounding error.
        for width in stride(from: 1922, through: 7680, by: 2) {
            #expect(RecordingOutputPlan.spaceSaverSize(width: width, height: 1000).width == 1920)
        }
    }
}

struct RecordingTimelineTests {
    @Test func severalPausesAreTakenOut() {
        var timeline = RecordingTimeline()
        #expect(timeline.place(seconds(100), on: .video) == seconds(100))
        timeline.pause(at: seconds(102))
        #expect(timeline.isPaused)
        // Captured before the pause but delivered after it.
        #expect(timeline.place(seconds(101.9), on: .video) == seconds(101.9))
        #expect(timeline.place(seconds(103), on: .video) == nil)
        timeline.resume(at: seconds(110))
        // Captured during the pause but delivered after it.
        #expect(timeline.place(seconds(109), on: .video) == nil)
        #expect(timeline.place(seconds(110), on: .video) == seconds(102))
        timeline.pause(at: seconds(111))
        timeline.resume(at: seconds(131))
        #expect(timeline.place(seconds(132), on: .video) == seconds(104))
        #expect(timeline.position(of: seconds(133)) == seconds(105))
    }

    @Test func aRecordingStoppedWhilePausedEndsAtThePause() {
        var timeline = RecordingTimeline()
        timeline.pause(at: seconds(5))
        #expect(timeline.position(of: seconds(60)) == seconds(5))
        timeline.pause(at: seconds(20))
        timeline.resume(at: seconds(30))
        #expect(timeline.position(of: seconds(31)) == seconds(6))
        timeline.resume(at: seconds(90))
        #expect(timeline.position(of: seconds(31)) == seconds(6))
    }

    @Test func soundThatTouchesAPauseIsLeftOut() {
        var timeline = RecordingTimeline()
        let length = seconds(0.02)
        #expect(timeline.place(seconds(0.96), duration: length, on: .microphone) == seconds(0.96))
        timeline.pause(at: seconds(1))
        #expect(timeline.place(seconds(0.98), duration: length, on: .microphone) == seconds(0.98))
        #expect(timeline.place(seconds(0.99), duration: length, on: .systemAudio) == nil)
        timeline.resume(at: seconds(3))
        #expect(timeline.place(seconds(2.99), duration: length, on: .microphone) == nil)
        #expect(timeline.place(seconds(3), duration: length, on: .microphone) == seconds(1))
    }

    @Test func tracksNeverGoBackwards() {
        var timeline = RecordingTimeline()
        let length = seconds(0.02)
        #expect(timeline.place(seconds(1), duration: length, on: .systemAudio) == seconds(1))
        // A little early: nudged. An overlap: dropped. Other tracks aren't affected.
        #expect(timeline.place(seconds(1.015), duration: length, on: .systemAudio) == seconds(1.02))
        #expect(timeline.place(seconds(1.021), duration: length, on: .systemAudio) == nil)
        #expect(timeline.place(seconds(1), duration: length, on: .microphone) == seconds(1))

        // A frame right before a pause and one right after it stay apart.
        #expect(timeline.place(seconds(2), on: .video) == seconds(2))
        timeline.pause(at: seconds(2.001))
        timeline.resume(at: seconds(9))
        let next = timeline.place(seconds(9), on: .video)
        #expect(next == seconds(2) + RecordingTimeline.minimumFrameSpacing)
        #expect(timeline.place(seconds(1.5), on: .video) == nil)
    }
}

/// Real files from made-up frames and sound: no permission needed.
struct RecordingMovieWriterTests {
    private static func withFolder(_ body: (URL) async throws -> Void) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "CheeseWriter-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try await body(folder)
    }

    /// The encoder must follow the quality setting, or constant quality isn't an option.
    @Test func lowerQualityAndSmallerPicturesMakeSmallerFiles() async throws {
        try await Self.withFolder { folder in
            let high = try RecordingMovieWriter(url: folder.appending(path: "high.mp4"), video: .init(width: 1280, height: 720, quality: 0.8))
            let low = try RecordingMovieWriter(url: folder.appending(path: "low.mp4"), video: .init(width: 1280, height: 720, quality: 0.3))
            let small = try RecordingMovieWriter(url: folder.appending(path: "small.mp4"), video: .init(width: 640, height: 360, quality: 0.8))
            let writers = [high, low, small]
            for index in 0..<30 {
                let frame = try #require(MadeUp.frame(index))
                for writer in writers {
                    writer.append(frame, at: CMTime(value: CMTimeValue(index), timescale: 30))
                }
                try await Task.sleep(for: .milliseconds(20))
            }
            for writer in writers {
                // The last frame is held for a second.
                try await writer.finish(at: seconds(2))
                #expect(writer.writtenFrames + writer.droppedFrames == 30)
                #expect(writer.failure == nil)
                let asset = AVURLAsset(url: writer.url)
                #expect(abs(try await asset.load(.duration).seconds - 2) < 0.1)
                #expect(try await asset.loadTracks(withMediaType: .audio).isEmpty)
                let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
                #expect(try await track.load(.naturalSize) == CGSize(width: writer.video.width, height: writer.video.height))
                let format = try #require(try await track.load(.formatDescriptions).first)
                #expect(format.mediaSubType == .hevc)
                // Scaling keeps the colours' meaning.
                #expect(format.extensions[.colorPrimaries] == .colorPrimaries(.p3_D65))
            }
            #expect(try Compare.megabytes(low.url) < Compare.megabytes(high.url) * 0.8)
            #expect(try Compare.megabytes(small.url) < Compare.megabytes(high.url) * 0.8)
        }
    }

    /// Stereo system sound and a 24 kHz microphone, with a pause, on one still frame per second.
    @Test(arguments: [false, true]) func soundIsMonoOnItsOwnTracksWithoutThePause(microphone: Bool) async throws {
        try await Self.withFolder { folder in
            let writer = try RecordingMovieWriter(
                url: folder.appending(path: "sound.mp4"), video: .init(width: 640, height: 360, quality: 0.55),
                systemAudio: true, microphone: microphone
            )
            // Capture times are the Mac's clock, far from zero. Paused from 2 s to 7 s; stopped at 9 s.
            let start = 5000.0
            var timeline = RecordingTimeline()
            for step in 0..<(9 * 50) {
                let time = seconds(start + Double(step) / 50)
                if step == 2 * 50 { timeline.pause(at: time) }
                if step == 7 * 50 { timeline.resume(at: time) }
                if step % 50 == 0, let position = timeline.place(time, on: .video) {
                    writer.append(try #require(MadeUp.frame(step / 50)), at: position)
                }
                if let position = timeline.place(time, duration: seconds(0.02), on: .systemAudio) {
                    writer.append(try MadeUp.sound(at: time, rate: 48_000, channels: 2), to: .systemAudio, at: position)
                }
                if let position = timeline.place(time, duration: seconds(0.02), on: .microphone) {
                    writer.append(try MadeUp.sound(at: time, rate: 24_000, channels: 1), to: .microphone, at: position)
                }
                try await Task.sleep(for: .milliseconds(1))
            }
            try await writer.finish(at: timeline.position(of: seconds(start + 9)))
            #expect(writer.writtenFrames == 4)
            #expect(writer.droppedFrames == 0 && writer.droppedAudioSamples == 0)

            let asset = AVURLAsset(url: writer.url)
            #expect(abs(try await asset.load(.duration).seconds - 4) < 0.1)
            let video = try #require(try await asset.loadTracks(withMediaType: .video).first)
            #expect(abs(try await video.load(.timeRange).duration.seconds - 4) < 0.1)
            let tracks = try await asset.loadTracks(withMediaType: .audio)
            #expect(tracks.count == (microphone ? 2 : 1))
            for track in tracks {
                let format = try #require(try await track.load(.formatDescriptions).first)
                #expect(format.mediaSubType == .mpeg4AAC)
                #expect(format.audioStreamBasicDescription?.mChannelsPerFrame == 1)
                #expect(abs(try await track.load(.timeRange).duration.seconds - 4) < 0.1)
                #expect(try MadeUp.loudness(of: track, in: asset) > 0.05)
            }
        }
    }

    /// The screen sends no frames while nothing changes: sound must carry on without them.
    @Test func aStillScreenKeepsItsSoundAndLength() async throws {
        try await Self.withFolder { folder in
            let writer = try RecordingMovieWriter(
                url: folder.appending(path: "still.mp4"), video: .init(width: 640, height: 360, quality: 0.55), systemAudio: true
            )
            // Before the first frame: left out.
            writer.append(try MadeUp.sound(at: seconds(0), rate: 48_000, channels: 2), to: .systemAudio, at: seconds(0))
            writer.append(try #require(MadeUp.frame(0)), at: seconds(1))
            for step in 0..<(30 * 50) {
                let time = seconds(1 + Double(step) / 50)
                writer.append(try MadeUp.sound(at: time, rate: 48_000, channels: 2), to: .systemAudio, at: time)
                try await Task.sleep(for: .milliseconds(1))
            }
            try await writer.finish(at: seconds(31))
            #expect(writer.droppedAudioSamples == 0)
            let asset = AVURLAsset(url: writer.url)
            #expect(abs(try await asset.load(.duration).seconds - 30) < 0.1)
            for track in try await asset.load(.tracks) {
                let range = try await track.load(.timeRange)
                #expect(abs(range.duration.seconds - 30) < 0.1, "\(track.mediaType.rawValue) \(range.start.seconds)+\(range.duration.seconds)")
            }
        }
    }

    @Test func nothingRecordedLeavesNoFile() async throws {
        try await Self.withFolder { folder in
            let writer = try RecordingMovieWriter(url: folder.appending(path: "empty.mp4"), video: .init(width: 640, height: 360, quality: 0.55))
            await #expect(throws: RecordingError.self) { try await writer.finish(at: seconds(1)) }
            let cancelled = try RecordingMovieWriter(url: folder.appending(path: "cancelled.mp4"), video: .init(width: 640, height: 360, quality: 0.55))
            cancelled.append(try #require(MadeUp.frame(0)), at: .zero)
            cancelled.cancel()
            #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false)).isEmpty)
        }
    }
}
