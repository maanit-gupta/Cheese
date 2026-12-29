import AppKit
import os

/// Hush: keeps notifications from showing while the screen is shared, and on demand for a while.
/// Notifications are held back by turning on Focus through the user's two Hush shortcuts. Cheese
/// only turns Focus off again if it was the one that turned it on.
@MainActor
@Observable
final class HushController {
    typealias ShowToast = @MainActor (_ message: String, _ systemImage: String, _ action: CheeseToast.Action?) -> Void

    enum SetupState: Equatable {
        case unknown
        case checking
        case ready
        case missing([String])
    }

    /// How long Cheese waits before asking Shortcuts again after a failed attempt, so a missing
    /// shortcut isn't retried on every check.
    static let retryDelay: TimeInterval = 60

    private(set) var policy = HushPolicy()
    /// Focus is on because Hush asked for it (or was already on when it did).
    private(set) var isEngaged = false
    private(set) var isSwitching = false
    private(set) var setup = SetupState.unknown
    private(set) var lastError: String?
    private(set) var isRunning = false
    /// Cheese is recording the screen, which counts as sharing.
    private(set) var isCheeseRecording = false

    /// Called after anything the menu bar indicator shows may have changed.
    @ObservationIgnored var onChange: (@MainActor () -> Void)?

    @ObservationIgnored private let switcher: any FocusSwitching
    @ObservationIgnored private let detector: any ShareDetecting
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let now: @MainActor () -> Date
    @ObservationIgnored private let showToast: ShowToast
    @ObservationIgnored private let openSettings: @MainActor () -> Void
    @ObservationIgnored private let pollInterval: Duration
    /// The On shortcut found a Focus already on, so Hush leaves it on afterwards.
    @ObservationIgnored private var leavesFocusOn = false
    @ObservationIgnored private var failedAt: Date?
    /// Focus couldn't be turned off, so notifications are still held back.
    private(set) var restoreFailed = false
    @ObservationIgnored private var restoreFailedAt: Date?
    /// The user has been told (or is about to be) that notifications are still held back.
    @ObservationIgnored private var warnedAboutRestore = false
    /// Once per launch, so it outlives switching the module off and on.
    @ObservationIgnored private var warnedAboutHushing = false
    /// Messages waiting until nobody else can see the screen.
    @ObservationIgnored private var owesHushWarning = false
    @ObservationIgnored private var owesRestoreWarning = false
    @ObservationIgnored private var warningsHeldUntil: Date?
    @ObservationIgnored private var loop: Task<Void, Never>?

    init(
        switcher: any FocusSwitching = ShortcutsFocusSwitcher(),
        detector: any ShareDetecting = ScreenShareDetector(),
        defaults: UserDefaults = .standard,
        now: @escaping @MainActor () -> Date = { .now },
        showToast: @escaping ShowToast = { CheeseToast.show($0, systemImage: $1, action: $2) },
        openSettings: @escaping @MainActor () -> Void = {},
        pollInterval: Duration = .seconds(2)
    ) {
        self.switcher = switcher
        self.detector = detector
        self.defaults = defaults
        self.now = now
        self.showToast = showToast
        self.openSettings = openSettings
        self.pollInterval = pollInterval
        policy.automatic = Preferences(defaults: defaults).hushAutomatically
    }

    var reason: HushReason? { policy.reason(at: now()) }
    var manual: ManualHush? { policy.manual }
    var automatic: Bool { policy.automatic }
    var indicatorText: String? { policy.indicatorText(at: now()) }

    /// Beside the Cheese icon while hushed by hand: "Hush 42m", or "Hush ∞" with no end time. Nothing
    /// during an automatic Hush, which shouldn't draw attention on a shared screen.
    var menuBarText: String? {
        guard isEngaged, case .manual = reason else { return nil }
        return "Hush \(indicatorText ?? "∞")"
    }

    /// What the Hush menu's first line says.
    var statusText: String {
        if isSwitching { return isEngaged ? "Turning notifications back on…" : "Hushing notifications…" }
        switch reason {
        case let .manual(manual):
            return manual.deadline == nil ? "Hushed until you turn it off" : "Hushed \(manual.duration.phrase())"
        case let .sharing(source):
            return "Hushed: \(source.title)"
        case .grace:
            return "Sharing ended · notifications back shortly"
        case nil:
            if restoreFailed { return "Couldn't turn notifications back on" }
            if isEngaged { return "Turning notifications back on…" }
            if lastError != nil { return "Hush isn't set up" }
            return policy.automatic ? "Notifications on · hushes while you share" : "Notifications on"
        }
    }

    // MARK: Lifecycle

    func start() {
        guard !isRunning else { return }
        isRunning = true
        loop = Task { [weak self, pollInterval] in
            while !Task.isCancelled {
                self?.poll()
                try? await Task.sleep(for: pollInterval)
            }
        }
    }

    /// Module off or Cheese quitting: notifications come back before this returns. If they can't,
    /// the flag stays so the next start tries again.
    func stop() {
        guard isRunning else { return }
        isRunning = false
        loop?.cancel()
        loop = nil
        if focusIsOurs {
            if switcher.turnOffNow() {
                focusIsOurs = false
            } else {
                Logger.hush.error("Couldn't turn Focus off while stopping; trying again at the next start")
            }
        }
        isEngaged = false
        leavesFocusOn = false
        clearRestoreFailure()
        owesHushWarning = false
        warningsHeldUntil = nil
        let automatic = policy.automatic
        policy = HushPolicy()
        policy.automatic = automatic
        onChange?()
    }

    // MARK: What the user asks for

    func hush(_ duration: CaffeinateDuration) {
        policy.manual = ManualHush(duration: duration, startedAt: now())
        failedAt = nil
        Logger.hush.notice("Manual Hush \(duration.phrase())")
        evaluate()
    }

    /// Notifications back now; an automatic Hush stays off until the current share ends.
    func turnOff() {
        policy.turnOff(at: now())
        // Asked for by hand: try at once, and say so if it fails again.
        restoreFailedAt = nil
        warnedAboutRestore = false
        evaluate()
    }

    func setAutomatic(_ isOn: Bool) {
        policy.automatic = isOn
        defaults.set(isOn, forKey: PreferenceKey.hushAutomatically)
        poll()
    }

    /// Cheese's own screen recordings count as sharing.
    func setCheeseRecording(_ isRecording: Bool) {
        isCheeseRecording = isRecording
        poll()
    }

    // MARK: Checking

    /// Looks at what's sharing the screen, then hushes or unhushes to match.
    func poll() {
        guard isRunning else { return }
        let source: ShareSource? = if isCheeseRecording && policy.automatic {
            .cheeseRecording
        } else if policy.automatic {
            detector.detect()
        } else {
            nil
        }
        if source != policy.sharing {
            Logger.hush.notice("Sharing: \(source?.title ?? "none")")
        }
        policy.observe(source, at: now())
        evaluate()
    }

    func evaluate() {
        if let manual = policy.manual, manual.isOver(at: now()) {
            policy.manual = nil
        }
        onChange?()
        applyIfNeeded()
        showOwedWarnings()
    }

    private func applyIfNeeded() {
        guard isRunning, !isSwitching else { return }
        if !isEngaged, focusIsOurs {
            // Cheese quit or crashed with Focus on: turn it back off before anything else.
            Logger.hush.notice("Turning off the Focus a previous run left on")
            isEngaged = true
            beginSwitch(on: false)
            return
        }
        let wanted = policy.shouldHush(at: now())
        if wanted, isEngaged {
            // Hushed again before Focus could be turned off: that failure no longer matters.
            clearRestoreFailure()
        }
        guard wanted != isEngaged else { return }
        if wanted, policy.manual == nil, isTooSoon(after: failedAt) { return }
        if !wanted, isTooSoon(after: restoreFailedAt) { return }
        beginSwitch(on: wanted)
    }

    private func isTooSoon(after failure: Date?) -> Bool {
        failure.map { now().timeIntervalSince($0) < Self.retryDelay } ?? false
    }

    private func beginSwitch(on wanted: Bool) {
        isSwitching = true
        onChange?()
        Task { await self.switchFocus(on: wanted) }
    }

    private func switchFocus(on: Bool) async {
        if on {
            switch await switcher.turnOn() {
            case let .on(focusWasAlreadyOn):
                isEngaged = true
                leavesFocusOn = focusWasAlreadyOn
                failedAt = nil
                lastError = nil
                owesHushWarning = false
                focusIsOurs = !focusWasAlreadyOn
                Logger.hush.notice("Focus on\(focusWasAlreadyOn ? " (it already was)" : "")")
                if !isRunning, !focusWasAlreadyOn {
                    // Switched off while Shortcuts ran.
                    if await switcher.turnOff() {
                        focusIsOurs = false
                    }
                    isEngaged = false
                }
            case let .failed(message):
                failedAt = now()
                lastError = message
                setup = .unknown
                Logger.hush.error("Couldn't hush: \(message)")
                if policy.manual != nil {
                    policy.manual = nil
                    showToast("Set up Hush first", "bell.slash", CheeseToast.Action(title: "Set Up…") { [openSettings] in
                        openSettings()
                    })
                } else if isRunning, !warnedAboutHushing {
                    // Never during the share, where everyone would see it.
                    warnedAboutHushing = true
                    owesHushWarning = true
                }
            }
        } else {
            var worked = leavesFocusOn
            if !worked {
                worked = await switcher.turnOff()
            }
            if worked {
                isEngaged = false
                leavesFocusOn = false
                focusIsOurs = false
                lastError = nil
                clearRestoreFailure()
                Logger.hush.notice("Notifications back on")
            } else if isRunning {
                noteRestoreFailure()
                if !warnedAboutRestore {
                    warnedAboutRestore = true
                    owesRestoreWarning = true
                }
            }
        }
        isSwitching = false
        onChange?()
        applyIfNeeded()
        showOwedWarnings()
    }

    /// Cheese turned Focus on and hasn't turned it off yet. Stored, so a later launch can.
    private var focusIsOurs: Bool {
        get { defaults.bool(forKey: PreferenceKey.hushEngagedByCheese) }
        set {
            if newValue {
                defaults.set(true, forKey: PreferenceKey.hushEngagedByCheese)
            } else {
                defaults.removeObject(forKey: PreferenceKey.hushEngagedByCheese)
            }
        }
    }

    private func noteRestoreFailure() {
        restoreFailed = true
        restoreFailedAt = now()
        lastError = "The “\(HushShortcuts.off)” shortcut didn't run. Check it in Settings → Hush."
        Logger.hush.error("Couldn't turn Focus off")
    }

    private func clearRestoreFailure() {
        if restoreFailed {
            restoreFailed = false
            lastError = nil
        }
        restoreFailedAt = nil
        warnedAboutRestore = false
        owesRestoreWarning = false
    }

    /// Shows what went wrong once sharing and its grace are over. Looks at the screen itself too,
    /// because the policy isn't told about shares while automatic Hush is off.
    private func showOwedWarnings() {
        guard isRunning, owesHushWarning || owesRestoreWarning else { return }
        if isCheeseRecording || detector.detect() != nil {
            warningsHeldUntil = now().addingTimeInterval(HushPolicy.grace)
            return
        }
        guard !policy.isSharingOrInGrace(at: now()) else { return }
        if let warningsHeldUntil, now() < warningsHeldUntil { return }
        warningsHeldUntil = nil
        let setUp = CheeseToast.Action(title: "Set Up…") { [openSettings] in openSettings() }
        // Notifications still being off matters more, and only one toast shows at a time.
        if owesRestoreWarning {
            owesRestoreWarning = false
            showToast("Couldn't turn notifications back on", "bell.slash", setUp)
        } else {
            owesHushWarning = false
            showToast("Hush couldn't hold back notifications", "bell.slash", setUp)
        }
    }

    // MARK: Setup

    func checkSetup() async {
        setup = .checking
        let missing = await switcher.missingShortcuts()
        setup = missing.isEmpty ? .ready : .missing(missing)
        if missing.isEmpty {
            failedAt = nil
            restoreFailedAt = nil
            lastError = nil
        }
    }

    /// Test while Focus is stuck on: only Off is worth trying.
    private func retryRestore() async -> String {
        isSwitching = true
        let worked = await switcher.turnOff()
        if worked {
            isEngaged = false
            focusIsOurs = false
            clearRestoreFailure()
        } else {
            noteRestoreFailure()
        }
        isSwitching = false
        onChange?()
        applyIfNeeded()
        return worked ? "Works: notifications are back on." : "“\(HushShortcuts.off)” still didn't run, so notifications are still held back."
    }

    /// Settings' Test button: both shortcuts exist, and On then Off run.
    func test() async -> String {
        await checkSetup()
        guard setup == .ready else {
            if case let .missing(names) = setup {
                return "Missing: " + names.map { "“\($0)”" }.joined(separator: " and ")
            }
            return "Couldn't read your shortcuts."
        }
        if restoreFailed, !isSwitching {
            return await retryRestore()
        }
        guard !isEngaged, !isSwitching else { return "Both shortcuts are set up." }
        // Keeps the regular checks from switching Focus at the same time.
        isSwitching = true
        defer {
            isSwitching = false
            onChange?()
            applyIfNeeded()
        }
        switch await switcher.turnOn() {
        case let .on(focusWasAlreadyOn):
            if !focusWasAlreadyOn, await !switcher.turnOff() {
                // Focus is on because of the test, so it's Hush's to turn off when it can.
                focusIsOurs = true
                noteRestoreFailure()
                isEngaged = isRunning
                warnedAboutRestore = true
                return "Focus turned on, but “\(HushShortcuts.off)” didn't turn it off. Fix that shortcut, then turn Do Not Disturb off in Control Center."
            }
            return "Works: Focus turned on and back off."
        case let .failed(message):
            lastError = message
            return message
        }
    }
}
