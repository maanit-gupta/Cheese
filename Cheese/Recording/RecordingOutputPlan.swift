import CoreMedia
import Foundation

/// How a recording is written: the Full quality and Space Saver versions, and their sound. Pure.
struct RecordingOutputPlan: Equatable, Sendable {
    /// One HEVC file, written at constant quality so a still screen costs almost nothing.
    struct Video: Equatable, Sendable {
        var width: Int
        var height: Int
        /// 0…1, for `AVVideoQualityKey`.
        var quality: Double
    }

    /// Each audio track, whatever the source sends.
    struct Audio: Equatable, Sendable {
        var sampleRate = 48_000
        var channels = 1
        var bitRate = 64_000
    }

    static let framesPerSecond: Int32 = 30
    static let keyFrameInterval: TimeInterval = 10
    static let fullQuality = 0.65
    static let spaceSaverQuality = 0.55
    static let spaceSaverLongEdge = 1920

    var full: Video
    var spaceSaver: Video
    var audio = Audio()

    /// `pixelWidth` and `pixelHeight` are the captured size, at Retina resolution.
    init(pixelWidth: Int, pixelHeight: Int) {
        full = Video(width: Self.even(pixelWidth), height: Self.even(pixelHeight), quality: Self.fullQuality)
        let small = Self.spaceSaverSize(width: pixelWidth, height: pixelHeight)
        spaceSaver = Video(width: small.width, height: small.height, quality: Self.spaceSaverQuality)
    }

    static var minimumFrameInterval: CMTime { CMTime(value: 1, timescale: framesPerSecond) }

    /// Long edge capped at 1920, never upscaled, even numbers.
    static func spaceSaverSize(width: Int, height: Int) -> (width: Int, height: Int) {
        let longEdge = max(width, height, 1)
        guard longEdge > spaceSaverLongEdge else { return (even(width), even(height)) }
        return (even(width * spaceSaverLongEdge / longEdge), even(height * spaceSaverLongEdge / longEdge))
    }

    private static func even(_ value: Int) -> Int {
        max(value / 2 * 2, 2)
    }
}
