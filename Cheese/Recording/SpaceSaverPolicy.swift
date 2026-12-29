import Foundation

/// Why a recording has no Space Saver version although one was started.
enum SpaceSaverLoss: String, Equatable, Sendable {
    /// Writing two files at once was too much for this Mac.
    case cannotKeepUp
    case lowDiskSpace
    /// The file couldn't be made, written or finished.
    case writingFailed
}

/// When to give up on the Space Saver file, so the Full quality one stays good. Pure.
struct SpaceSaverPolicy: Equatable, Sendable {
    /// Below this much free space, everything left goes to the Full quality file.
    static let minimumFreeBytes: Int64 = 2_000_000_000
    /// Seconds between looks at the free space.
    static let diskCheckInterval = 5.0
    /// Frames are judged in blocks (two seconds of constant movement), so one hiccup doesn't count
    /// and neither does the time a still screen sends nothing.
    static let blockLength = 60
    static let tolerableDropsPerBlock = 5
    static let badBlocksInARow = 3

    private var frames = 0
    private var drops = 0
    private var badBlocks = 0

    /// Tells the policy about one frame. Returns a reason once dropping has gone on for too long.
    mutating func frameHandled(dropped: Bool) -> SpaceSaverLoss? {
        frames += 1
        if dropped { drops += 1 }
        guard frames == Self.blockLength else { return nil }
        badBlocks = drops > Self.tolerableDropsPerBlock ? badBlocks + 1 : 0
        frames = 0
        drops = 0
        return badBlocks >= Self.badBlocksInARow ? .cannotKeepUp : nil
    }

    /// `freeBytes` is nil when the free space can't be read, which is no reason to stop.
    static func loss(freeBytes: Int64?) -> SpaceSaverLoss? {
        guard let freeBytes, freeBytes < minimumFreeBytes else { return nil }
        return .lowDiskSpace
    }
}
