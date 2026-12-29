import CoreGraphics
import Foundation
import Testing
@testable import Cheese

@MainActor
final class FakeFocusSwitcher: FocusSwitching {
    var onResult = FocusSwitchResult.on(focusWasAlreadyOn: false)
    var offWorks = true
    var missing: [String] = []
    private(set) var onCount = 0
    private(set) var offCount = 0
    private(set) var offNowCount = 0

    func turnOn() async -> FocusSwitchResult {
        onCount += 1
        return onResult
    }

    func turnOff() async -> Bool {
        offCount += 1
        return offWorks
    }

    func turnOffNow() -> Bool {
        offNowCount += 1
        return offWorks
    }

    func missingShortcuts() async -> [String] {
        missing
    }
}

@MainActor
final class FakeShareDetector: ShareDetecting {
    var source: ShareSource?

    func detect() -> ShareSource? {
        source
    }
}

struct HushPolicyTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func manualHushLastsItsLength() {
        var policy = HushPolicy()
        policy.manual = ManualHush(duration: .preset(.thirtyMinutes), startedAt: start)
        #expect(policy.shouldHush(at: start + 60))
        #expect(policy.indicatorText(at: start + 60) == "29m")
        #expect(!policy.shouldHush(at: start + 30 * 60))
    }

    @Test func indefiniteHushHasNoCountdown() {
        var policy = HushPolicy()
        policy.manual = ManualHush(duration: .indefinitely, startedAt: start)
        #expect(policy.shouldHush(at: start + 100_000))
        #expect(policy.indicatorText(at: start) == nil)
    }

    @Test func sharingHushesAndGraceKeepsItThirtySeconds() {
        var policy = HushPolicy()
        policy.observe(.app("Zoom"), at: start)
        #expect(policy.reason(at: start) == .sharing(.app("Zoom")))
        policy.observe(nil, at: start + 10)
        #expect(policy.reason(at: start + 10) == .grace(until: start + 30))
        #expect(policy.shouldHush(at: start + 29))
        #expect(!policy.shouldHush(at: start + 30))
    }

    @Test func automaticOffIgnoresSharing() {
        var policy = HushPolicy()
        policy.automatic = false
        policy.observe(.mirroring, at: start)
        #expect(!policy.shouldHush(at: start))
    }

    @Test func manualThatEndsWhileSharingHandsOverToSharing() {
        var policy = HushPolicy()
        policy.manual = ManualHush(duration: .preset(.thirtyMinutes), startedAt: start)
        policy.observe(.remote, at: start + 30 * 60)
        #expect(policy.reason(at: start + 30 * 60) == .sharing(.remote))
    }

    @Test func turningOffDuringAShareSnoozesUntilItEnds() {
        var policy = HushPolicy()
        policy.observe(.app("Teams"), at: start)
        policy.turnOff(at: start + 5)
        #expect(!policy.shouldHush(at: start + 5))
        policy.observe(.app("Teams"), at: start + 10)
        #expect(!policy.shouldHush(at: start + 10))
        // The share ends, and its grace runs out: the next share hushes again.
        policy.observe(nil, at: start + 20)
        policy.observe(nil, at: start + 41)
        policy.observe(.app("Teams"), at: start + 60)
        #expect(policy.shouldHush(at: start + 60))
    }

    @Test func turnOffEndsAManualHush() {
        var policy = HushPolicy()
        policy.manual = ManualHush(duration: .indefinitely, startedAt: start)
        policy.turnOff(at: start + 5)
        #expect(policy.manual == nil)
        #expect(!policy.snoozedUntilSharingEnds)
    }
}

struct ShareSignalsTests {
    private let signals = ShareSignals(rules: ShareSignals.bundledRules())

    private func window(_ bundleID: String, _ name: String, height: CGFloat = 40, pid: Int32 = 10) -> WindowSnapshot {
        WindowSnapshot(
            ownerBundleID: bundleID, ownerName: "", name: name, layer: 0,
            bounds: CGRect(x: 0, y: 0, width: 400, height: height), pid: pid
        )
    }

    private func source(_ windows: [WindowSnapshot], mirroring: Bool = false, remote: Bool = false) -> ShareSource? {
        signals.source(windows: windows, mirroring: mirroring, remoteSession: remote, excludingPID: 1)
    }

    @Test func bundledRulesLoad() {
        #expect(signals.rules.count >= 8)
        #expect(signals.rules.allSatisfy { !$0.bundleIDs.isEmpty && !$0.nameContains.isEmpty })
    }

    @Test(arguments: [
        ("us.zoom.xos", "zoom share toolbar window", "Zoom"),
        ("us.zoom.xos", "Zoom Share Statusbar Window", "Zoom"),
        ("com.microsoft.teams2", "Sharing control bar | Microsoft Teams", "Microsoft Teams"),
        ("com.tinyspeck.slackmacgap", "Slack | Screen share", "Slack"),
        ("com.google.Chrome", "meet.google.com is sharing your screen.", "Google Meet"),
        ("com.brave.Browser", "zoom.us is sharing a window.", "Google Meet"),
        ("org.mozilla.firefox", "Firefox — Sharing Indicator", "Firefox"),
        ("com.apple.controlcenter", "Screen Recording", "Another app"),
    ])
    func recognizesShareIndicators(_ bundleID: String, _ name: String, _ app: String) {
        #expect(source([window(bundleID, name)]) == .app(app))
    }

    @Test func ordinaryWindowsDontCount() {
        #expect(source([
            window("us.zoom.xos", "Zoom Meeting", height: 800),
            window("com.google.Chrome", "Inbox - Gmail"),
            window("com.tinyspeck.slackmacgap", "general - Acme"),
        ]) == nil)
    }

    @Test func aBrowserTabTitledLikeAnIndicatorDoesntCount() {
        #expect(source([window("com.google.Chrome", "Bob is sharing your screen - Docs", height: 900)]) == nil)
    }

    @Test func unknownAppsAndCheesesOwnWindowsDontCount() {
        #expect(source([window("com.example.notes", "screen share")]) == nil)
        #expect(source([window("us.zoom.xos", "zoom share toolbar window", pid: 1)]) == nil)
        #expect(source([window("us.zoom.xos", "")]) == nil)
    }

    @Test func screenSharingProcessesMatchByFullOrCutName() {
        #expect(ShareSignals.isScreenSharingProcess("ScreensharingAgent"))
        #expect(ShareSignals.isScreenSharingProcess("ScreensharingAge"))
        #expect(ShareSignals.isScreenSharingProcess("screensharingd"))
        #expect(!ShareSignals.isScreenSharingProcess("Screen Sharing"))
        #expect(!ShareSignals.isScreenSharingProcess("ScreensharingAgentHelper"))
        #expect(!ShareSignals.isScreenSharingProcess(""))
    }

    @Test func remoteThenMirroringComeFirst() {
        let zoom = window("us.zoom.xos", "zoom share toolbar window")
        #expect(source([zoom], mirroring: true, remote: true) == .remote)
        #expect(source([zoom], mirroring: true) == .mirroring)
        #expect(source([], mirroring: true) == .mirroring)
    }
}

struct HushShortcutsTests {
    @Test func findsMissingShortcuts() {
        #expect(HushShortcuts.missing(fromList: "DND\nCheese Hush On\nCheese Hush Off\n").isEmpty)
        #expect(HushShortcuts.missing(fromList: "Cheese Hush On\n") == ["Cheese Hush Off"])
        #expect(HushShortcuts.missing(fromList: "") == HushShortcuts.all)
    }

    @Test func readsWhetherAFocusWasAlreadyOn() {
        #expect(!HushShortcuts.focusWasAlreadyOn(output: nil))
        #expect(!HushShortcuts.focusWasAlreadyOn(output: "  \n"))
        #expect(HushShortcuts.focusWasAlreadyOn(output: "Work\n"))
        #expect(HushShortcuts.focusWasAlreadyOn(output: "Do Not Disturb"))
    }
}

@MainActor
struct HushControllerTests {
    let clock = FakeClock()
    let switcher = FakeFocusSwitcher()
    let detector = FakeShareDetector()
    let defaults: UserDefaults
    let toasts = Toasts()
    let controller: HushController

    final class Toasts {
        var messages: [String] = []
        var actions: [CheeseToast.Action?] = []
        var settingsOpened = 0
    }

    init() {
        let suite = "HushTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        let clock = clock
        let toasts = toasts
        controller = HushController(
            switcher: switcher, detector: detector, defaults: defaults,
            now: { clock.now },
            showToast: { message, _, action in
                toasts.messages.append(message)
                toasts.actions.append(action)
            },
            openSettings: { toasts.settingsOpened += 1 },
            pollInterval: .seconds(3600)
        )
    }

    /// Lets the switch to Focus finish.
    private func settle() async {
        for _ in 0..<200 where controller.isSwitching {
            try? await Task.sleep(for: .milliseconds(2))
        }
    }

    @Test func sharingTurnsFocusOnOnceAndOffAfterTheGrace() async {
        controller.start()
        await settle()
        #expect(switcher.onCount == 0)

        detector.source = .app("Zoom")
        controller.poll()
        await settle()
        controller.poll()
        await settle()
        #expect(switcher.onCount == 1)
        #expect(controller.isEngaged)
        #expect(defaults.bool(forKey: PreferenceKey.hushEngagedByCheese))

        detector.source = nil
        clock.advance(10)
        controller.poll()
        await settle()
        #expect(controller.isEngaged)
        clock.advance(25)
        controller.poll()
        await settle()
        #expect(!controller.isEngaged)
        #expect(switcher.offCount == 1)
        #expect(!defaults.bool(forKey: PreferenceKey.hushEngagedByCheese))
        // Automatic Hush never shows toasts: they'd be on the shared screen.
        #expect(toasts.messages.isEmpty)
    }

    @Test func aFocusThatWasAlreadyOnIsLeftOn() async {
        switcher.onResult = .on(focusWasAlreadyOn: true)
        controller.start()
        controller.hush(.indefinitely)
        await settle()
        #expect(controller.isEngaged)
        #expect(!defaults.bool(forKey: PreferenceKey.hushEngagedByCheese))
        controller.turnOff()
        await settle()
        #expect(!controller.isEngaged)
        #expect(switcher.offCount == 0)
    }

    @Test func manualHushEndsOnTime() async {
        controller.start()
        controller.hush(.preset(.thirtyMinutes))
        await settle()
        #expect(controller.isEngaged)
        #expect(controller.indicatorText == "30m")
        #expect(controller.menuBarText == "Hush 30m")
        clock.advance(30 * 60)
        controller.poll()
        await settle()
        #expect(!controller.isEngaged)
        #expect(controller.manual == nil)
    }

    @Test func cheesesOwnRecordingCounts() async {
        controller.start()
        controller.setCheeseRecording(true)
        await settle()
        #expect(controller.isEngaged)
        #expect(controller.reason == .sharing(.cheeseRecording))
    }

    @Test func missingShortcutsOnAManualHushSayWhatToDo() async {
        switcher.onResult = .failed("The “Cheese Hush On” shortcut didn't run.")
        controller.start()
        controller.hush(.indefinitely)
        await settle()
        #expect(!controller.isEngaged)
        #expect(controller.manual == nil)
        #expect(toasts.messages == ["Set up Hush first"])
        #expect(controller.statusText == "Hush isn't set up")
    }

    @Test func failedAutomaticHushWaitsBeforeTryingAgain() async {
        switcher.onResult = .failed("nope")
        controller.start()
        detector.source = .mirroring
        controller.poll()
        await settle()
        controller.poll()
        await settle()
        #expect(switcher.onCount == 1)
        clock.advance(HushController.retryDelay)
        controller.poll()
        await settle()
        #expect(switcher.onCount == 2)
        #expect(toasts.messages.isEmpty)
    }

    @Test func stoppingTurnsFocusOffRightAway() async {
        controller.start()
        controller.hush(.indefinitely)
        await settle()
        controller.stop()
        #expect(switcher.offNowCount == 1)
        #expect(!controller.isEngaged)
        #expect(controller.manual == nil)
    }

    @Test func stoppingWhenNothingIsHushedRunsNothing() {
        controller.start()
        controller.stop()
        #expect(switcher.offNowCount == 0)
    }

    @Test func aCrashLeftoverIsTurnedOffAtStart() async {
        defaults.set(true, forKey: PreferenceKey.hushEngagedByCheese)
        controller.start()
        controller.poll()
        await settle()
        #expect(switcher.offCount == 1)
        #expect(!controller.isEngaged)
        #expect(!defaults.bool(forKey: PreferenceKey.hushEngagedByCheese))
    }

    @Test func aCrashLeftoverThatCantBeTurnedOffIsKeptAndRetried() async {
        defaults.set(true, forKey: PreferenceKey.hushEngagedByCheese)
        switcher.offWorks = false
        controller.start()
        controller.poll()
        await settle()
        #expect(switcher.offCount == 1)
        #expect(defaults.bool(forKey: PreferenceKey.hushEngagedByCheese))
        #expect(toasts.messages == ["Couldn't turn notifications back on"])

        switcher.offWorks = true
        clock.advance(HushController.retryDelay)
        controller.poll()
        await settle()
        #expect(switcher.offCount == 2)
        #expect(!defaults.bool(forKey: PreferenceKey.hushEngagedByCheese))
        #expect(controller.statusText == "Notifications on · hushes while you share")
    }

    @Test func failedAutomaticHushSaysSoOnceAfterSharingAndItsGrace() async {
        switcher.onResult = .failed("nope")
        controller.start()
        for share in 0..<2 {
            let shown = share == 0 ? [] : ["Hush couldn't hold back notifications"]
            detector.source = .app("Zoom")
            controller.poll()
            await settle()
            clock.advance(HushController.retryDelay)
            controller.poll()
            await settle()
            detector.source = nil
            clock.advance(29)
            controller.poll()
            await settle()
            #expect(toasts.messages == shown)
            clock.advance(2)
            controller.poll()
            await settle()
            #expect(toasts.messages == ["Hush couldn't hold back notifications"])
        }
        #expect(toasts.actions.first??.title == "Set Up…")
        toasts.actions.first??.perform()
        #expect(toasts.settingsOpened == 1)
    }

    @Test func failedOffStaysEngagedWarnsOnceAndRetries() async {
        controller.start()
        controller.hush(.preset(.thirtyMinutes))
        await settle()
        switcher.offWorks = false
        clock.advance(30 * 60)
        controller.poll()
        await settle()
        #expect(controller.isEngaged)
        #expect(controller.lastError != nil)
        #expect(defaults.bool(forKey: PreferenceKey.hushEngagedByCheese))
        #expect(controller.statusText == "Couldn't turn notifications back on")
        #expect(toasts.messages == ["Couldn't turn notifications back on"])
        #expect(toasts.actions.first??.title == "Set Up…")

        controller.poll()
        await settle()
        #expect(switcher.offCount == 1)
        clock.advance(HushController.retryDelay)
        controller.poll()
        await settle()
        #expect(switcher.offCount == 2)
        #expect(toasts.messages.count == 1)

        // By hand it doesn't wait.
        switcher.offWorks = true
        controller.turnOff()
        await settle()
        #expect(switcher.offCount == 3)
        #expect(!controller.isEngaged)
        #expect(controller.lastError == nil)
        #expect(!defaults.bool(forKey: PreferenceKey.hushEngagedByCheese))
    }

    /// Also with automatic Hush off, when the policy isn't told about the share.
    @Test(arguments: [true, false])
    func failedOffDuringAShareWaitsToSaySo(automatic: Bool) async {
        controller.start()
        controller.setAutomatic(automatic)
        detector.source = .app("Zoom")
        controller.hush(.indefinitely)
        controller.poll()
        await settle()
        switcher.offWorks = false
        controller.turnOff()
        await settle()
        #expect(controller.isEngaged)
        #expect(toasts.messages.isEmpty)
        clock.advance(5)
        controller.poll()
        await settle()
        detector.source = nil
        clock.advance(20)
        controller.poll()
        await settle()
        #expect(toasts.messages.isEmpty)
        clock.advance(11)
        controller.poll()
        await settle()
        #expect(toasts.messages == ["Couldn't turn notifications back on"])
    }

    @Test func stoppingKeepsTheFlagWhenFocusStaysOn() async {
        controller.start()
        controller.hush(.indefinitely)
        await settle()
        switcher.offWorks = false
        controller.stop()
        #expect(switcher.offNowCount == 1)
        #expect(defaults.bool(forKey: PreferenceKey.hushEngagedByCheese))

        switcher.offWorks = true
        controller.start()
        controller.poll()
        await settle()
        #expect(switcher.offCount == 1)
        #expect(!defaults.bool(forKey: PreferenceKey.hushEngagedByCheese))
    }

    @Test func testReportsAFailingOffShortcut() async {
        controller.start()
        switcher.offWorks = false
        let failed = await controller.test()
        #expect(failed.contains("“Cheese Hush Off” didn't turn it off"))
        #expect(controller.isEngaged)
        #expect(defaults.bool(forKey: PreferenceKey.hushEngagedByCheese))

        #expect(await controller.test().contains("still held back"))
        switcher.offWorks = true
        #expect(await controller.test() == "Works: notifications are back on.")
        #expect(!controller.isEngaged)
        #expect(!defaults.bool(forKey: PreferenceKey.hushEngagedByCheese))
        #expect(await controller.test() == "Works: Focus turned on and back off.")
        #expect(toasts.messages.isEmpty)
    }

    @Test func automaticToggleIsRemembered() {
        controller.setAutomatic(false)
        #expect(defaults.object(forKey: PreferenceKey.hushAutomatically) as? Bool == false)
        #expect(!controller.automatic)
    }

    @Test func testReportsMissingShortcuts() async {
        switcher.missing = ["Cheese Hush Off"]
        let result = await controller.test()
        #expect(result == "Missing: “Cheese Hush Off”")
        #expect(controller.setup == .missing(["Cheese Hush Off"]))
    }

    @Test func moduleActionsAndMenu() {
        let module = HushModule(controller: controller)
        let ids = module.actions.map(\.id)
        #expect(Set(ids) == Set(MenuLayout.actionIDs(in: MenuLayout.hush)))
        #expect(module.actions.first { $0.id == .hushIndefinitely }?.shortcut == .hush)
        #expect(module.actions.first { $0.id == .hush(.oneHour) }?.title == "Hush: For 1 Hour")
        #expect(module.actions.first { $0.id == .hushOff }?.precondition() == false)
        #expect(module.actions.first { $0.id == .hushAutomatically }?.isChecked?() == true)
    }
}

struct HushMenuTests {
    @Test func hushMenuReadsTopToBottom() {
        let visible = MenuLayout.visible(MenuLayout.hush) { $0 != .hushOff }
        let ids = visible.map { node -> String in
            if case let .action(id, _, _) = node { return id.rawValue }
            return "—"
        }
        #expect(ids == [
            "hushStatus", "—", "hushAutomatically", "—",
            "hush.thirtyMinutes", "hush.oneHour", "hush.twoHours", "hushUntil", "hushIndefinitely",
            "—", "hushSettings",
        ])
    }
}
