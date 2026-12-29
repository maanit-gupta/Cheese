import AppKit
import KeyboardShortcuts
import Testing
@testable import Cheese

private struct FakePermissions: PermissionChecking {
    var granted: Set<Permission> = Set(Permission.allCases)

    func isGranted(_ permission: Permission) -> Bool {
        granted.contains(permission)
    }
}

/// Records what the manager and registry do to it. Offers one action, bound to `shortcut`.
@MainActor
private final class FakeModule: CheeseModule {
    let id: ModuleID
    var shortcut: KeyboardShortcuts.Name?
    var requiredPermissions: [Permission] = []
    var precondition = true
    private(set) var startCount = 0
    private(set) var stopCount = 0
    private(set) var performed: [ActionContext] = []

    init(_ id: ModuleID, shortcut: KeyboardShortcuts.Name? = nil) {
        self.id = id
        self.shortcut = shortcut
    }

    static func actionID(for module: ModuleID) -> ActionID {
        ActionID(rawValue: "fake-\(module.rawValue)")
    }

    var actions: [CheeseAction] {
        [
            CheeseAction(
                id: Self.actionID(for: id), title: id.title, symbol: "star", module: id,
                shortcut: shortcut, requiredPermissions: requiredPermissions,
                precondition: { [weak self] in self?.precondition ?? false }
            ) { [weak self] context in
                self?.performed.append(context)
            },
        ]
    }

    func start() { startCount += 1 }
    func stop() { stopCount += 1 }
}

// MARK: - The v1 actions

@MainActor
struct ActionCatalogueTests {
    private let modules: [any CheeseModule]

    init() {
        let capture = CaptureController(capturer: CaptureService())
        let editor = AnnotationEditor()
        modules = [
            ClipboardModule(permissions: FakePermissions(), permissionPrompter: PermissionPrompter()) { nil },
            ScreenshotsModule(capture: capture, editor: editor),
            OCRModule(capture: capture),
            ScrollCaptureModule(capture: capture, previewActions: ScrollPreviewWindow.Actions(annotate: { _ in }, recognizeText: { _ in })),
            ScreenRecordingModule(controller: RecordingController(
                services: RecordingController.Services(pickRegion: { nil }, fullScreenTarget: { nil }),
                recorder: FakeScreenRecorder(), presenter: FakeRecordingPresenter()
            )),
            WindowSnappingModule(snapper: WindowSnapper(controller: WindowManager())),
            DrawModule(services: DrawModeController.Services(
                captureDisplay: { _, _ in throw CaptureError.displayNotFound },
                openEditor: { _ in },
                isScreenRecordingGranted: { true },
                explainMissingScreenRecording: { _ in }
            )),
            QRModule(),
            CaffeinateModule(controller: CaffeinateHarness().controller),
            AppHotkeysModule(store: AppHotkeyStore(defaults: UserDefaults(suiteName: "ActionCatalogueTests") ?? .standard), index: InstalledAppIndex(folders: [])),
            CommandPaletteModule(availableActions: { [] }, perform: { _, _ in }),
            FilesModule { _ in },
            ShelfModule(services: ShelfServices()),
            ShareModule { _ in },
            AppSweepModule(),
            TerminalTraceModule {},
            HushModule(controller: HushController(switcher: FakeFocusSwitcher(), detector: FakeShareDetector())),
            SweepModule(controller: SweepController(blocker: FakeInputBlocker(), assertions: FakeSleepAssertions(), hud: FakeSweepHUD())),
        ]
    }

    private var actions: [CheeseAction] { modules.flatMap(\.actions) }

    private func action(_ id: ActionID) -> CheeseAction? {
        actions.first { $0.id == id }
    }

    @Test func everyModuleExistsOnce() {
        #expect(modules.map(\.id) == ModuleID.allCases)
    }

    @Test func idsAreUnique() {
        let ids = actions.map(\.id)
        #expect(Set(ids).count == ids.count)
    }

    @Test func actionsBelongToTheirModule() {
        for module in modules {
            #expect(module.actions.allSatisfy { $0.module == module.id }, "\(module.id)")
        }
    }

    @Test func everyHotkeyRunsExactlyOneAction() {
        let shortcuts = actions.compactMap(\.shortcut)
        #expect(Set(shortcuts).count == shortcuts.count)
        #expect(Set(shortcuts) == Set(Hotkey.allCases.map(\.name)))
    }

    @Test func terminalTraceItemsHaveNoCheckmarks() throws {
        let choose = try #require(action(.terminalTrace))
        #expect(choose.menuTitle == "Choose…" && choose.shortcut == .terminalTrace)
        for scope in TerminalTraceScope.allCases {
            let copy = try #require(action(.terminalTraceScope(scope)))
            #expect(copy.menuTitle == scope.title && copy.isChecked == nil)
        }
    }

    @Test func shiftFullScreenVariantRunsFullScreenCapture() {
        #expect(action(.captureFullScreen)?.hiddenShortcuts == [.captureFullScreenEditor])
        let others = actions.filter { $0.id != .captureFullScreen }
        #expect(others.allSatisfy { $0.hiddenShortcuts.isEmpty })
    }

    @Test(arguments: [ActionID.captureRegion, .captureFullScreen, .captureWindow, .ocrRegion])
    func captureNeedsScreenRecording(_ id: ActionID) {
        #expect(action(id)?.requiredPermissions == [.screenRecording])
    }

    @Test(arguments: [ActionID.snapLeft, .snapRight, .maximize, .snapBottom, .restoreWindow])
    func snappingNeedsAccessibilityAndAlertsNameTheFeature(_ id: ActionID) {
        #expect(action(id)?.requiredPermissions == [.accessibility])
        #expect(action(id)?.alertName == "Window snapping")
    }

    @Test(arguments: [ActionID.fillAllWindows, .fillCurrentWindow, .restoreAllWindows])
    func fillToScreenNeedsAccessibility(_ id: ActionID) {
        #expect(action(id)?.requiredPermissions == [.accessibility])
        #expect(action(id)?.module == .windowSnapping)
        #expect(action(id)?.alertName == "Fill to Screen")
    }

    @Test func ocrAlertNamesTheFeature() {
        #expect(action(.ocrRegion)?.alertName == "Copying text from the screen")
    }

    @Test func scrollingCaptureNeedsBoth() {
        #expect(action(.scrollingCapture)?.requiredPermissions == [.screenRecording, .accessibility])
    }

    @Test(arguments: [ActionID.openHistory, .copyCleanLink, .clearHistory, .clearAll])
    func clipboardActionsNeedNothing(_ id: ActionID) {
        // Without Accessibility, history still opens and pasting falls back to copy-only.
        #expect(action(id)?.requiredPermissions == [])
    }

    @Test func clearingHasNoHotkey() {
        #expect(action(.clearHistory)?.shortcut == nil)
        #expect(action(.clearAll)?.shortcut == nil)
    }

    @Test func caffeinateHasNoHotkeysAndTurnOffOnlyWhenActive() {
        let ids: [ActionID] = CaffeinatePreset.allCases.map { .caffeinate($0) }
            + [.caffeinateUntil, .caffeinateIndefinitely, .caffeinateLidClosed, .caffeinateOff]
        #expect(ids.allSatisfy { action($0)?.shortcut == nil })
        #expect(action(.caffeinateIndefinitely)?.precondition() == true)
        #expect(action(.caffeinateOff)?.precondition() == false)
        #expect(action(.caffeinateUntil)?.menuTitle == "Until…")
        #expect(action(.caffeinate(.oneHour))?.title == "Caffeinate: For 1 Hour")
        #expect(action(.caffeinateLidClosed)?.isChecked?() == true)
    }

    @Test func everyModuleActionIsInTheMenu() {
        let inMenu = Set(MenuLayout.actionIDs(in: MenuLayout.standard))
        // The palette is a keyboard tool, and these few live only in it.
        let paletteOnly: Set<ActionID> = [.commandPalette, .clearShelf, .sendClipboard, .killBackgroundApps, .forceKillAllApps]
        let menuActions = actions.filter { $0.module != nil && !paletteOnly.contains($0.id) }
        #expect(Set(menuActions.map(\.id)).isSubset(of: inMenu))
    }

    @Test func filesToolsArePaletteActions() {
        let files = actions.filter { $0.module == .files }
        #expect(!files.isEmpty)
        #expect(files.allSatisfy { $0.title.hasPrefix("Files: ") && $0.title.hasSuffix("…") })
        #expect(action(.files(.convertImage))?.title == "Files: Convert Image Format…")
    }
}

// MARK: - Registry

@MainActor
struct ActionRegistryTests {
    private func makeRegistry(
        _ modules: [FakeModule],
        enabled: Set<ModuleID>,
        permissions: FakePermissions = FakePermissions(),
        appActions: [CheeseAction] = [],
        onMissing: @escaping (Permission, String) -> Void = { _, _ in }
    ) -> ActionRegistry {
        let manager = ModuleManager(modules: modules) { enabled.contains($0) }
        let registry = ActionRegistry(appActions: appActions, moduleManager: manager, permissions: permissions, onMissingPermission: onMissing)
        manager.sync()
        return registry
    }

    @Test func disabledModuleActionsAreUnavailableAndDoNothing() {
        let clipboard = FakeModule(.clipboard)
        let ocr = FakeModule(.ocr)
        let registry = makeRegistry([clipboard, ocr], enabled: [.ocr])

        #expect(!registry.isAvailable(FakeModule.actionID(for: .clipboard)))
        #expect(registry.isAvailable(FakeModule.actionID(for: .ocr)))
        #expect(registry.availableActions.map(\.id) == [FakeModule.actionID(for: .ocr)])

        registry.perform(FakeModule.actionID(for: .clipboard), context: ActionContext())
        #expect(clipboard.performed.isEmpty)
    }

    @Test func appActionsAreAlwaysAvailable() {
        var ran = false
        let quit = CheeseAction(id: .quit, title: "Quit", symbol: "power", module: nil) { _ in ran = true }
        let registry = makeRegistry([FakeModule(.clipboard)], enabled: [], appActions: [quit])

        #expect(registry.availableActions.map(\.id) == [.quit])
        registry.perform(.quit, context: ActionContext())
        #expect(ran)
    }

    @Test func failedPreconditionMakesActionUnavailable() {
        let module = FakeModule(.screenshots)
        module.precondition = false
        let registry = makeRegistry([module], enabled: [.screenshots])

        #expect(!registry.isAvailable(FakeModule.actionID(for: .screenshots)))
        registry.perform(FakeModule.actionID(for: .screenshots), context: ActionContext())
        #expect(module.performed.isEmpty)
    }

    @Test func missingPermissionIsExplainedInsteadOfRunning() {
        let module = FakeModule(.windowSnapping)
        module.requiredPermissions = [.screenRecording, .accessibility]
        var explained: [(Permission, String)] = []
        let registry = makeRegistry(
            [module], enabled: [.windowSnapping],
            permissions: FakePermissions(granted: [.screenRecording])
        ) { explained.append(($0, $1)) }

        registry.perform(FakeModule.actionID(for: .windowSnapping), context: ActionContext())
        #expect(module.performed.isEmpty)
        #expect(explained.count == 1)
        #expect(explained.first?.0 == .accessibility)
        #expect(explained.first?.1 == ModuleID.windowSnapping.title)
    }

    @Test func grantedActionRunsWithContext() {
        let module = FakeModule(.windowSnapping)
        module.requiredPermissions = [.accessibility]
        let registry = makeRegistry([module], enabled: [.windowSnapping])
        let app = NSRunningApplication.current

        registry.perform(FakeModule.actionID(for: .windowSnapping), context: ActionContext(previousApp: app))
        #expect(module.performed.count == 1)
        #expect(module.performed.first?.previousApp == app)
    }

    @Test func willPerformRunsBeforeEachActionButNotForUnavailableOnes() {
        let clipboard = FakeModule(.clipboard)
        let ocr = FakeModule(.ocr)
        let registry = makeRegistry([clipboard, ocr], enabled: [.clipboard])
        var announced: [ModuleID?] = []
        registry.willPerform = { action in
            #expect(clipboard.performed.isEmpty)
            announced.append(action.module)
        }

        registry.perform(FakeModule.actionID(for: .ocr), context: ActionContext())
        registry.perform(FakeModule.actionID(for: .clipboard), context: ActionContext())
        #expect(announced == [.clipboard])
        #expect(clipboard.performed.count == 1)
    }

    @Test func disabledModulesBindNoHotkeys() {
        let clipboard = FakeModule(.clipboard, shortcut: .openHistory)
        let snapping = FakeModule(.windowSnapping, shortcut: .snapLeft)
        let registry = makeRegistry([clipboard, snapping], enabled: [.windowSnapping])

        #expect(registry.hotkeyBindings == [.snapLeft: FakeModule.actionID(for: .windowSnapping)])
    }
}

// MARK: - Module manager

@MainActor
struct ModuleManagerTests {
    @Test func syncStartsEnabledAndStopsDisabledModules() {
        var enabled: Set<ModuleID> = [.clipboard]
        let clipboard = FakeModule(.clipboard)
        let ocr = FakeModule(.ocr)
        let manager = ModuleManager(modules: [clipboard, ocr]) { enabled.contains($0) }

        #expect(manager.sync())
        #expect(manager.running == [.clipboard])
        #expect(clipboard.startCount == 1 && ocr.startCount == 0)

        // Nothing changed: no restarts.
        #expect(!manager.sync())
        #expect(clipboard.startCount == 1)

        enabled = [.ocr]
        #expect(manager.sync())
        #expect(manager.running == [.ocr])
        #expect(clipboard.stopCount == 1 && ocr.startCount == 1)

        enabled = [.ocr, .clipboard]
        manager.sync()
        #expect(clipboard.startCount == 2)
    }

    @Test func stopAllStopsOnlyRunningModules() {
        let clipboard = FakeModule(.clipboard)
        let ocr = FakeModule(.ocr)
        let manager = ModuleManager(modules: [clipboard, ocr]) { $0 == .clipboard }
        manager.sync()

        manager.stopAll()
        #expect(manager.running.isEmpty)
        #expect(clipboard.stopCount == 1 && ocr.stopCount == 0)
    }
}

// MARK: - Menu

struct MenuLayoutTests {
    private typealias Node = MenuLayout.Node
    /// The "Cheese 2.3" header above the update items.
    private let version = "#\(Brand.versionTitle)"

    private func titles(_ nodes: [Node]) -> [String] {
        nodes.map { node in
            switch node {
            case let .action(id, _, full): full ? "\(id.rawValue)!" : id.rawValue
            case let .alternate(id): "alt:\(id.rawValue)"
            case let .submenu(_, title, _, _, _): "\(title)▸"
            case let .section(id, _, _): "§\(id)"
            case let .header(title): "#\(title)"
            case .separator: "—"
            }
        }
    }

    private func submenu(_ title: String, in nodes: [Node]) -> [Node]? {
        for node in nodes {
            if case let .submenu(_, name, _, children, _) = node, name == title { return children }
        }
        return nil
    }

    @Test func everythingAvailableShowsTheWholeGroupedMenu() {
        let visible = MenuLayout.visible(MenuLayout.standard) { _ in true }
        #expect(titles(visible) == [
            "openHistory", "copyCleanLink", "Capture▸", "drawOnScreen", "Files▸", "showShare", "toggleShelf", "Windows▸", "Tools▸",
            "Caffeinate▸", "—", "clearHistory", "alt:clearAll", "—", version, "checkForUpdates", "installUpdate", "editMenu",
            "openSettings", "quit",
        ])
        #expect(titles(submenu("Windows", in: visible) ?? []) == [
            "fillAllWindows", "fillCurrentWindow", "restoreAllWindows", "—",
            "snapLeft", "snapRight", "maximize", "snapBottom", "restoreWindow",
        ])
        #expect(titles(submenu("Capture", in: visible) ?? []) == [
            "captureRegion", "captureWindow", "captureFullScreen", "ocrRegion", "scrollingCapture", "—",
            "recordRegion", "recordFullScreen", "stopRecording", "—", "After Capture▸",
        ])
        #expect(titles(submenu("After Capture", in: submenu("Capture", in: visible) ?? []) ?? []) == [
            "captureDestination.clipboard", "captureDestination.folder", "captureDestination.clipboardAndFolder", "—", "addToPhotos",
        ])
        #expect(titles(submenu("Tools", in: visible) ?? []) == [
            "autoKillPanel", "killAllApps", "—", "showClipboardQR", "Terminal Trace▸", "Hush▸", "—", "Mode▸",
        ])
        #expect(titles(submenu("Mode", in: submenu("Tools", in: visible) ?? []) ?? []) == ["sweep"])
    }

    @Test func theModeSubmenuNeverCollapses() {
        // Sweep alone under Tools: Tools gives way to Mode, but Mode stays a submenu.
        let visible = MenuLayout.visible(MenuLayout.standard) { $0 == .sweep || $0 == .quit }
        #expect(titles(visible) == ["Mode▸", "—", version, "quit"])
        #expect(titles(submenu("Mode", in: visible) ?? []) == ["sweep"])

        // With other tools on, it sits at the bottom of Tools; with Sweep off, it's gone.
        let withQR = MenuLayout.visible(MenuLayout.standard) { $0 == .sweep || $0 == .showClipboardQR }
        #expect(titles(submenu("Tools", in: withQR) ?? []) == ["showClipboardQR", "—", "Mode▸"])
        let noSweep = MenuLayout.visible(MenuLayout.standard) { $0 != .sweep }
        #expect(!titles(submenu("Tools", in: noSweep) ?? []).contains("Mode▸"))
    }

    @Test func terminalTraceOpensThePickerAndKeepsTheInstantCopies() throws {
        let tools = submenu("Tools", in: MenuLayout.visible(MenuLayout.standard) { _ in true }) ?? []
        #expect(titles(submenu("Terminal Trace", in: tools) ?? []) == [
            "terminalTrace", "—", "terminalTraceScope.lastResponse", "terminalTraceScope.everything",
        ])
        // A menu customized when the first item was still "Copy Now".
        let saved = MenuCustomization(
            preset: .custom,
            order: ["terminalTraceMenu": ["terminalTraceScope.everything", "terminalTrace", "terminalTraceScope.lastResponse"]],
            hidden: ["terminalTraceScope.lastResponse"]
        )
        let custom = MenuLayout.visible(MenuLayout.customized(MenuLayout.standard, with: saved)) { _ in true }
        #expect(MenuLayout.actionIDs(in: submenu("Terminal Trace", in: submenu("Tools", in: custom) ?? []) ?? []) == [
            .terminalTraceScope(.everything), .terminalTrace,
        ])
    }

    @Test func caffeinateHasOneListOfLengthsAndTheLidToggle() {
        let visible = MenuLayout.visible(MenuLayout.standard) { _ in true }
        #expect(titles(submenu("Caffeinate", in: visible) ?? []) == [
            "caffeinate.thirtyMinutes", "caffeinate.oneHour", "caffeinate.twoHours", "caffeinateUntil", "caffeinateIndefinitely",
            "—", "caffeinateLidClosed", "—", "caffeinateOff",
        ])
        let tools = MenuLayout.actionIDs(in: submenu("Tools", in: visible) ?? [])
        #expect(!tools.contains(.caffeinateIndefinitely))

        // Turn Off only shows while a session runs; no separator is left trailing.
        let idle = MenuLayout.visible(MenuLayout.standard) { $0 != .caffeinateOff }
        #expect(titles(submenu("Caffeinate", in: idle) ?? []).last == "caffeinateLidClosed")
    }

    @Test func filesSubmenuGroupsEveryToolUnderHeaders() {
        let files = submenu("Files", in: MenuLayout.visible(MenuLayout.standard) { _ in true }) ?? []
        #expect(files.first == .header("PDF"))
        #expect(Set(MenuLayout.actionIDs(in: files)) == Set(ToolID.allCases.map { ActionID.files($0) }))
        #expect(files.contains(.header("Images")))
    }

    @Test func disabledModulesDisappear() {
        let destinations = CaptureDestination.allCases.map { ActionID.captureDestination($0) }
        let capture = Set<ActionID>([.captureRegion, .captureWindow, .captureFullScreen, .ocrRegion, .scrollingCapture, .recordRegion, .recordFullScreen, .stopRecording, .addToPhotos] + destinations)
        let visible = MenuLayout.visible(MenuLayout.standard) { !capture.contains($0) }
        #expect(submenu("Capture", in: visible) == nil)
        #expect(!titles(visible).contains("Capture▸"))
    }

    @Test func aSubmenuWithOneItemBecomesAPlainItem() {
        let recording: Set<ActionID> = [.recordRegion, .recordFullScreen, .stopRecording]
        let visible = MenuLayout.visible(MenuLayout.standard) {
            $0 == .ocrRegion || !$0.rawValue.hasPrefix("capture") && $0 != .scrollingCapture && $0 != .addToPhotos && !recording.contains($0)
        }
        #expect(titles(visible).contains("ocrRegion!"))
        #expect(!titles(visible).contains("Capture▸"))
    }

    @Test func nestedSubmenusCollapseIntoTheirParent() {
        // Only Terminal Trace is on: Tools holds just the Terminal Trace submenu, which takes its place.
        let trace: Set<ActionID> = [.terminalTrace, .terminalTraceScope(.lastResponse)]
        let visible = MenuLayout.visible(MenuLayout.standard) { trace.contains($0) || $0 == .quit }
        #expect(titles(visible) == ["Terminal Trace▸", "—", version, "quit"])

        // With one Terminal Trace option left, it shows under Tools with its full title.
        let one = MenuLayout.visible(MenuLayout.standard) { $0 == .terminalTrace || $0 == .showClipboardQR }
        #expect(titles(submenu("Tools", in: one) ?? []) == ["showClipboardQR", "terminalTrace!"])

        // One keep-awake option left: Caffeinate becomes that item, with its full title.
        let awake = MenuLayout.visible(MenuLayout.standard) { $0 == .caffeinateIndefinitely || $0 == .quit }
        #expect(titles(awake) == ["caffeinateIndefinitely!", "—", version, "quit"])
    }

    @Test func separatorsAndHeadersNeverDangle() {
        let visible = MenuLayout.visible(MenuLayout.standard) { $0 == .openHistory }
        #expect(titles(visible) == ["openHistory"])

        let nodes: [Node] = [.separator, .header("A"), .separator, .header("B"), .action(.quit), .separator, .separator]
        #expect(titles(MenuLayout.visible(nodes) { _ in true }) == ["#B", "quit"])
    }

    @Test func alternateWithoutItsPrimaryBecomesAnItem() {
        let visible = MenuLayout.visible(MenuLayout.standard) { $0 == .clearAll || $0 == .quit }
        #expect(titles(visible) == ["clearAll", "—", version, "quit"])
    }

    @Test func nothingAvailableShowsNothing() {
        #expect(MenuLayout.visible(MenuLayout.standard) { _ in false }.isEmpty)
    }
}
