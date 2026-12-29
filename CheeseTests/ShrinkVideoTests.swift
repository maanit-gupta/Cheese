import AVFoundation
import CoreMedia
import Foundation
import Testing
import VideoToolbox
@testable import Cheese

private func url(_ name: String) -> URL {
    URL(filePath: "/tmp/\(name)")
}

struct ShrinkVideoApplicabilityTests {
    @Test func videosAreMP4AndMOV() {
        #expect(FileKind(url: url("a.mp4")) == .video)
        #expect(FileKind(url: url("a.MOV")) == .video)
        for name in ["a.avi", "a.m4a", "a.mp3", "a.mkv", "a.gif"] {
            #expect(FileKind(url: url(name)) != .video)
        }
        #expect(FileKind(url: URL(filePath: "/tmp/a.mp4", directoryHint: .isDirectory)) == .other)
    }

    @Test func onlyShrinkVideoTakesVideo() {
        #expect(ToolApplicability.tools(for: [url("a.mp4")]) == [.shrinkVideo])
        #expect(ToolApplicability.tools(for: [url("a.mp4"), url("b.mov")]) == [.shrinkVideo])
        #expect(ToolApplicability.tools(for: [url("a.mp4"), url("b.png")]).isEmpty)
        #expect(ToolApplicability.tools(for: [url("a.mp4"), url("b.pdf")]).isEmpty)
        #expect(ToolID.allCases.filter { $0.acceptedKinds.contains(.video) } == [.shrinkVideo])
        #expect(ToolID.shrinkVideo.group == .convert)
    }

    @MainActor
    @Test func itIsRegistered() {
        #expect(FileToolRegistry().contains(.shrinkVideo))
    }

    @Test func progressIsShownInPercentForOneFile() {
        var status = JobQueue.Status(id: UUID(), tool: .shrinkVideo, title: "Shrinking a.mp4…", completed: 0, total: 1, isRunning: true)
        #expect(JobTitles.indicator([status]) == "0/1")
        #expect(JobTitles.progress(status) == "Shrinking a.mp4…")
        status.fileProgress = 0.42
        #expect(JobTitles.indicator([status]) == "42%")
        #expect(JobTitles.progress(status) == "Shrinking a.mp4… 42%")
        #expect(JobTitles.indicator([status, status]) == "0/2")
        status.total = 3
        #expect(JobTitles.indicator([status]) == "0/3")
    }

    @Test func aResultNotWorthKeepingIsNotCalledShrunk() {
        let report = JobReport(
            id: UUID(), tool: .shrinkVideo, inputs: [url("a.mp4")], outputs: [], failures: [], notes: ["Kept the original."],
            wroteToDownloads: false, wasCancelled: false
        )
        #expect(JobSummary(report: report) == JobSummary(title: "Shrink Video", body: "Kept the original."))
    }
}

struct FrameRateCapTests {
    /// The times kept out of `times`.
    private func kept(_ times: [Double], end: Double) -> [Double] {
        var cap = FrameRateCap(interval: CMTime(value: 1, timescale: 30))
        var held: Double?
        var result: [Double] = []
        for time in times {
            let decision = cap.add(CMTime(seconds: time, preferredTimescale: 90_000))
            if decision.writesHeld, let held { result.append(held) }
            if decision.writesNew { result.append(time) }
            held = decision.writesNew ? nil : time
        }
        if let held, cap.writesHeld(atEnd: CMTime(seconds: end, preferredTimescale: 90_000)) { result.append(held) }
        return result
    }

    private func frames(_ rate: Double, seconds: Double) -> [Double] {
        (0..<Int(rate * seconds)).map { Double($0) / rate }
    }

    @Test(arguments: [10, 24, 25, 29.97, 30]) func slowerVideosKeepEveryFrame(rate: Double) {
        let times = frames(rate, seconds: 10)
        #expect(kept(times, end: 10) == times)
    }

    @Test(arguments: [50, 59.94, 60, 120, 240]) func fasterOnesGetThirtyASecond(rate: Double) {
        let count = kept(frames(rate, seconds: 10), end: 10).count
        #expect((290...301).contains(count))
    }

    @Test func aLittleJitterDropsNothing() {
        let times = frames(30, seconds: 4).enumerated().map { $1 + ($0 % 2 == 0 ? 0 : 0.004) }
        #expect(kept(times, end: 4) == times)
    }

    /// In a screen recording the last change before a still stretch is the picture that stays.
    @Test func aPictureThatStaysOnScreenIsNeverLeftOut() {
        #expect(kept([0, 1 / 60, 5], end: 6) == [0, 1 / 60, 5])
        #expect(kept([0, 1 / 60], end: 6) == [0, 1 / 60])
        #expect(kept([0, 1 / 60], end: 2 / 60) == [0])
    }
}

/// Real videos made here and shrunk. Not on the main actor, so they run side by side.
struct ShrinkVideoToolTests {
    private struct Sound {
        var channels = 2
        var isEnabled = true
    }

    /// An H.264 movie of the moving test pattern, with a tone per entry in `sound`.
    private static func makeVideo(
        _ name: String = "Demo.mov", size: CGSize = CGSize(width: 1280, height: 720), times: [Double] = (0..<30).map { Double($0) / 30 },
        end: Double = 1, bitRate: Int = 20_000_000, isHDR: Bool = false, transform: CGAffineTransform = .identity, sound: [Sound] = []
    ) async throws -> URL {
        let output = makeTemporaryDirectory().appending(path: name)
        let writer = try AVAssetWriter(outputURL: output, fileType: name.hasSuffix("mov") ? .mov : .mp4)
        var compression: [String: Any] = [AVVideoAverageBitRateKey: bitRate]
        var settings: [String: Any] = [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: size.width, AVVideoHeightKey: size.height]
        if isHDR {
            compression[AVVideoProfileLevelKey] = kVTProfileLevel_HEVC_Main10_AutoLevel as String
            settings[AVVideoCodecKey] = AVVideoCodecType.hevc
            settings[AVVideoColorPropertiesKey] = [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_2020,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_2100_HLG,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_2020,
            ]
        }
        settings[AVVideoCompressionPropertiesKey] = compression
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        video.transform = transform
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: nil)
        writer.add(video)
        let audio = sound.map { sound in
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: sound.channels, AVEncoderBitRateKey: 128_000,
            ])
            input.marksOutputTrackAsEnabled = sound.isEnabled
            writer.add(input)
            return input
        }
        #expect(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        // Made once and repeated: drawing them takes longer than everything else here.
        let pictures = try (0..<min(times.count, 12)).map { try #require(MadeUp.frame($0)) }
        var frames = Array(times.enumerated())[...]
        var step = 0
        while !frames.isEmpty || step < Int(end * 50) {
            var hasMoved = false
            if let (index, time) = frames.first, video.isReadyForMoreMediaData {
                #expect(adaptor.append(pictures[index % pictures.count], withPresentationTime: CMTime(seconds: time, preferredTimescale: 90_000)))
                frames.removeFirst()
                if frames.isEmpty { video.markAsFinished() }
                hasMoved = true
            }
            if step < Int(end * 50), audio.allSatisfy(\.isReadyForMoreMediaData) {
                for (input, sound) in zip(audio, sound) {
                    let time = CMTime(value: CMTimeValue(step), timescale: 50)
                    #expect(input.append(try MadeUp.sound(at: time, rate: 44_100, channels: sound.channels)))
                }
                step += 1
                if step == Int(end * 50) { audio.forEach { $0.markAsFinished() } }
                hasMoved = true
            }
            guard writer.status == .writing else { throw try #require(writer.error) }
            if !hasMoved { try await Task.sleep(for: .milliseconds(2)) }
        }
        writer.endSession(atSourceTime: CMTime(seconds: end, preferredTimescale: 90_000))
        await writer.finishWriting()
        try #require(writer.status == .completed)
        return output
    }

    @MainActor
    private func work(_ input: URL) -> JobWork {
        ShrinkVideoTool().work(inputs: [input], options: NoOptions())
    }

    private func shrink(_ input: URL) async throws -> JobReport {
        try await runJob(work(input))
    }

    private func files(beside input: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: input.deletingLastPathComponent().path(percentEncoded: false)).sorted()
    }

    private func frameTimes(_ asset: AVAsset) async throws -> [Double] {
        let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
        ])
        reader.add(output)
        reader.startReading()
        var times: [Double] = []
        while let sample = output.copyNextSampleBuffer() {
            times.append(sample.presentationTimeStamp.seconds)
        }
        return times.sorted()
    }

    @Test func aLargeVideoGetsASmallerCopyAndStaysAsItIs() async throws {
        let input = try await Self.makeVideo(size: CGSize(width: 2560, height: 1440), times: (0..<60).map { Double($0) / 60 })
        let before = try Data(contentsOf: input)
        let report = try await shrink(input)
        #expect(report.failures.isEmpty)
        let output = try #require(report.outputs.first)
        #expect(output.lastPathComponent == "Demo (compressed).mp4")
        #expect(try files(beside: input) == ["Demo (compressed).mp4", "Demo.mov"])
        #expect(try Data(contentsOf: input) == before)
        #expect(ImageFiles.fileSize(output) < Int64(before.count))

        let asset = AVURLAsset(url: output)
        let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
        #expect(try await track.load(.naturalSize) == CGSize(width: 1920, height: 1080))
        let format = try #require(try await track.load(.formatDescriptions).first)
        #expect(format.mediaSubType == .hevc)
        // The colours keep their meaning.
        #expect(format.extensions[.colorPrimaries] == .colorPrimaries(.p3_D65))
        #expect(format.extensions[.transferFunction] == .transferFunction(.itu_R_709_2))
        #expect((29...31).contains(try await frameTimes(asset).count))
        #expect(abs(try await asset.load(.duration).seconds - 1) < 0.05)

        // Again: numbered, not overwritten.
        let second = try await shrink(input)
        #expect(second.outputs.map(\.lastPathComponent) == ["Demo (compressed) 2.mp4"])
    }

    @Test func rotationIsKept() async throws {
        // Portrait, the way a phone stores it.
        let input = try await Self.makeVideo(size: CGSize(width: 2560, height: 1440), transform: CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 1440, ty: 0))
        let output = try #require(try await shrink(input).outputs.first)
        let track = try #require(try await AVURLAsset(url: output).loadTracks(withMediaType: .video).first)
        #expect(try await track.load(.naturalSize) == CGSize(width: 1920, height: 1080))
        #expect(try await track.load(.preferredTransform) == CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 1080, ty: 0))
    }

    @Test func hdrStaysHDR() async throws {
        let input = try await Self.makeVideo(isHDR: true)
        let report = try await shrink(input)
        let output = try #require(report.outputs.first)
        let track = try #require(try await AVURLAsset(url: output).loadTracks(withMediaType: .video).first)
        #expect(try await track.load(.mediaCharacteristics).contains(.containsHDRVideo))
        let format = try #require(try await track.load(.formatDescriptions).first)
        #expect(format.extensions[.transferFunction] == .transferFunction(.itu_R_2100_HLG))
        #expect(format.extensions[.colorPrimaries] == .colorPrimaries(.itu_R_2020))
        #expect(format.extensions[.bitsPerComponent]?.propertyListRepresentation as? Int == 10)
    }

    @Test func everyAudioTrackIsKeptInMono() async throws {
        let input = try await Self.makeVideo("Call.mp4", end: 2, sound: [Sound(), Sound(channels: 1, isEnabled: false)])
        let output = try #require(try await shrink(input).outputs.first)
        #expect(output.lastPathComponent == "Call (compressed).mp4")
        let asset = AVURLAsset(url: output)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        #expect(tracks.count == 2)
        // Otherwise a player would play both at once.
        var enabled: [Bool] = []
        for track in tracks {
            enabled.append(try await track.load(.isEnabled))
            let format = try #require(try await track.load(.formatDescriptions).first)
            #expect(format.mediaSubType == .mpeg4AAC)
            #expect(format.audioStreamBasicDescription?.mChannelsPerFrame == 1)
            #expect(try await track.load(.estimatedDataRate) < 80_000)
            #expect(abs(try await track.load(.timeRange).duration.seconds - 2) < 0.1)
            // The stereo tone is only in the last channel.
            #expect(try MadeUp.loudness(of: track, in: asset) > 0.05)
        }
        #expect(enabled == [true, false])
    }

    /// Screen recordings have no frames while nothing changes.
    @Test func aStillScreenKeepsItsLastPictureAndLength() async throws {
        let times = (0..<30).map { Double($0) / 60 }
        let input = try await Self.makeVideo(times: times, end: 6, sound: [Sound()])
        let output = try #require(try await shrink(input).outputs.first)
        let asset = AVURLAsset(url: output)
        let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
        #expect(abs(try await track.load(.timeRange).duration.seconds - 6) < 0.1)
        let written = try await frameTimes(asset)
        #expect(written.contains { abs($0 - (29.0 / 60)) < 0.002 })
        #expect(written.count <= times.count)
    }

    @Test func aTrimmedRecordingStaysTrimmed() async throws {
        let whole = try await Self.makeVideo(times: (0..<90).map { Double($0) / 30 }, end: 3, sound: [Sound()])
        let input = whole.deletingLastPathComponent().appending(path: "Trimmed.mp4")
        let export = try #require(AVAssetExportSession(asset: AVURLAsset(url: whole), presetName: AVAssetExportPresetPassthrough))
        export.timeRange = CMTimeRange(start: CMTime(seconds: 1.5, preferredTimescale: 600), duration: CMTime(seconds: 1, preferredTimescale: 600))
        try await export.export(to: input, as: .mp4)
        let output = try #require(try await shrink(input).outputs.first)
        let asset = AVURLAsset(url: output)
        #expect(abs(try await asset.load(.duration).seconds - 1) < 0.1)
        let times = try await frameTimes(asset)
        #expect((28...32).contains(times.count))
        #expect(try #require(times.first) >= 0)
    }

    @Test func aResultThatIsNotSmallerIsDiscarded() async throws {
        let input = try await Self.makeVideo(bitRate: 30_000)
        let report = try await shrink(input)
        #expect(report.outputs.isEmpty)
        #expect(report.failures.isEmpty)
        #expect(report.notes == ["Demo.mov is already as small as it gets; kept the original."])
        #expect(try files(beside: input) == ["Demo.mov"])
    }

    @Test func filesThatAreNotVideosFail() async throws {
        let input = makeTemporaryDirectory().appending(path: "Broken.mp4")
        try Data("not a video".utf8).write(to: input)
        let report = try await shrink(input)
        #expect(report.failures.map(\.file) == ["Broken.mp4"])
        #expect(try files(beside: input) == ["Broken.mp4"])
    }

    @Test func cancellingLeavesNothingBehind() async throws {
        let input = try await Self.makeVideo(size: CGSize(width: 2560, height: 1440), times: (0..<150).map { Double($0) / 30 }, end: 5)
        let before = try Data(contentsOf: input)
        let (progress, progressed) = AsyncStream.makeStream(of: Double.self)
        let (reports, reported) = AsyncStream.makeStream(of: JobReport.self)
        let queue = JobQueue(
            onChange: { statuses in statuses.first.map { _ = progressed.yield($0.fileProgress) } },
            onFinish: { reported.yield($0) }
        )
        let id = await queue.enqueue(work(input))
        // Cancel once it's really under way.
        for await fraction in progress where fraction > 0 {
            #expect(fraction < 1)
            break
        }
        await queue.cancel(id)
        var iterator = reports.makeAsyncIterator()
        let report = try #require(await iterator.next())
        #expect(report.wasCancelled)
        #expect(report.outputs.isEmpty)
        #expect(try files(beside: input) == ["Demo.mov"])
        #expect(try Data(contentsOf: input) == before)
    }
}

@MainActor
struct RecordingShrinkButtonTests {
    private func model(format: RecordingFormat = .mp4, isAvailable: Bool = true, shrink: @escaping @MainActor (URL) async -> Void = { _ in }) -> RecordingPreviewModel {
        let choice = RecordingChoice(url: url("Cheese Recording.mp4"), files: FakeRecordingFiles())
        return RecordingPreviewModel(
            choice: choice, format: format, shrinker: RecordingShrinker(isAvailable: { isAvailable }, shrink: shrink), close: {}
        )
    }

    @Test func onlyAKeptMovieOffersIt() {
        #expect(model().offersShrink)
        #expect(!model(format: .gif).offersShrink)
        #expect(!model(isAvailable: false).offersShrink)
        let files = FakeRecordingFiles()
        let choice = RecordingChoice(url: url("a.mp4"), files: files)
        #expect(!RecordingPreviewModel(choice: choice, format: .mp4, close: {}).offersShrink)
    }

    @Test func itShrinksTheRecordingOnceAtATime() async {
        var shrunk: [URL] = []
        var again: RecordingPreviewModel?
        let model = model { url in
            shrunk.append(url)
            #expect(again?.isShrinking == true)
            await again?.shrink()
        }
        again = model
        await model.shrink()
        #expect(shrunk == [url("Cheese Recording.mp4")])
        #expect(!model.isShrinking)
        again = nil
    }
}
