import CoreMedia

/// Turns capture times into movie times by taking out the pauses, so one file runs on without gaps
/// and no track ever goes backwards. Pure.
///
/// Samples arrive a little after they were captured, so what counts is a sample's own time, not
/// whether the recording is paused when it arrives.
struct RecordingTimeline: Sendable {
    enum Track: Hashable, Sendable {
        case video
        case systemAudio
        case microphone
    }

    /// Frames are kept at least this far apart, also across a pause.
    static let minimumFrameSpacing = CMTime(value: 1, timescale: 120)

    private var pauses: [CMTimeRange] = []
    private var pausedSince: CMTime?
    /// The earliest movie time each track can continue at.
    private var earliest: [Track: CMTime] = [:]

    var isPaused: Bool { pausedSince != nil }

    mutating func pause(at time: CMTime) {
        guard pausedSince == nil else { return }
        pausedSince = pauses.last.map { max(time, $0.end) } ?? time
    }

    mutating func resume(at time: CMTime) {
        guard let start = pausedSince else { return }
        pausedSince = nil
        if time > start {
            pauses.append(CMTimeRange(start: start, end: time))
        }
    }

    /// The movie time of a capture time. A time within a pause is where the pause began, so this also
    /// gives the end of a recording that was stopped while paused.
    func position(of time: CMTime) -> CMTime {
        var removed = CMTime.zero
        for pause in pauses where pause.start < time {
            removed = removed + (min(time, pause.end) - pause.start)
        }
        if let pausedSince, pausedSince < time {
            removed = removed + (time - pausedSince)
        }
        return time - removed
    }

    /// Where a sample goes in the movie, or nil to leave it out: it was captured during a pause
    /// (sound: even partly), or it overlaps what its track already has.
    mutating func place(_ time: CMTime, duration: CMTime = .zero, on track: Track) -> CMTime? {
        let end = time + duration
        if let pausedSince, time >= pausedSince || end > pausedSince { return nil }
        if pauses.contains(where: { time < $0.end && (time >= $0.start || end > $0.start) }) { return nil }

        let length = track == .video ? Self.minimumFrameSpacing : duration
        // Timestamps jitter a little: nudge a sample that is slightly early, drop one that is far off.
        let tolerance = track == .video ? length : CMTimeMultiplyByRatio(duration, multiplier: 1, divisor: 2)
        var position = position(of: time)
        if let earliest = earliest[track], position < earliest {
            guard earliest - position <= tolerance else { return nil }
            position = earliest
        }
        earliest[track] = position + length
        return position
    }
}
