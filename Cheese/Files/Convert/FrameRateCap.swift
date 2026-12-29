import CoreMedia

/// Picks the frames to keep so a video has at most one per `interval`. Pure.
///
/// Slower videos keep every frame. A left-out frame is held until the next one shows how long it
/// stayed on screen: in a screen recording it may be the picture that then stands still for seconds.
struct FrameRateCap {
    struct Decision: Equatable {
        /// Write the frame left out before this one after all.
        var writesHeld = false
        /// Write this frame. Otherwise hold it.
        var writesNew = false
    }

    private let interval: Double
    /// Frames may come this much early and still count as on time.
    private let tolerance: Double
    private var due: Double?
    private var held: Double?

    init(interval: CMTime) {
        self.interval = interval.seconds
        // Under a quarter, so 60 fps is halved; over a fifth, so 50 fps isn't cut to 25.
        tolerance = interval.seconds * 0.22
    }

    mutating func add(_ time: CMTime) -> Decision {
        let time = time.seconds
        var decision = Decision()
        if let held, isLong(from: held, to: time) {
            decision.writesHeld = true
            wrote(held)
        }
        held = nil
        if let due, time + tolerance < due {
            held = time
        } else {
            decision.writesNew = true
            wrote(time)
        }
        return decision
    }

    /// Whether a frame still held when the video ends has to be written.
    func writesHeld(atEnd end: CMTime) -> Bool {
        held.map { isLong(from: $0, to: end.seconds) } ?? false
    }

    private func isLong(from start: Double, to end: Double) -> Bool {
        end - start > interval * 1.25
    }

    private mutating func wrote(_ time: Double) {
        due = max(due ?? time, time - tolerance) + interval
    }
}
