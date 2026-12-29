import AppKit
import KeyboardShortcuts
import os

/// Composition root: builds the modules, the action registry over them, and the windows they share.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let permissions: any PermissionChecking = SystemPermissions()
    private let permissionPrompter = PermissionPrompter()
    private var registry: ActionRegistry?
    private var menuBar: MenuBarController?
    private var settingsWindow: SettingsWindowController?
    private var welcome: WelcomeFlow?
    private let aboutWindow = AboutWindow()
    private var clipboard: ClipboardModule?
    private var files: FilesModule?
    private var shelf: ShelfModule?
    private var share: ShareModule?
    private var qr: QRModule?
    private var recording: RecordingController?
    private let appHotkeyStore = AppHotkeyStore()
    private let installedApps = InstalledAppIndex()
    private let caffeinate = CaffeinateController()
    private let sweep = SweepController()
    private lazy var hush = HushController(openSettings: { [weak self] in self?.settingsWindow?.show(tab: .hush) })
    private let updates = UpdateService.shared
    private let menuEditor = MenuEditorContext()
    private var defaultsObserver: Task<Void, Never>?

    private static var isRunningUnitTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    /// True while this process hands over to the copy in /Applications (see `AppRelocator`).
    private var isHandingOver = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Before any status item, hotkey or window: a downloaded copy moves itself into Applications.
        isHandingOver = AppRelocator.relocateIfNeeded()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // The test bundle is hosted in the app; don't add a status item or grab hotkeys there.
        guard !Self.isRunningUnitTests, !isHandingOver else { return }

        MainMenu.install { [aboutWindow] in aboutWindow.show() }
        let openPermissionSettings: @MainActor (Permission) -> Void = { [permissionPrompter] permission in
            permissionPrompter.openSystemSettings(for: permission)
        }
        let welcome = WelcomeFlow(permissions: permissions, openPermissionSettings: openPermissionSettings)
        self.welcome = welcome
        settingsWindow = SettingsWindowController(
            dependencies: SettingsDependencies(
                permissions: permissions,
                openPermissionSettings: openPermissionSettings,
                supportedOCRLanguages: OCRLanguageSupport.supportedLanguages,
                showWelcome: { [weak welcome] in welcome?.show() },
                appHotkeys: AppHotkeysSettingsModel(store: appHotkeyStore, index: installedApps) { [weak self] in
                    self?.takenAppHotkeyCharacters() ?? []
                },
                files: FilesSettingsModel(),
                caffeinate: caffeinate,
                hush: hush,
                updates: updates,
                menuEditor: menuEditor
            )
        )

        let registry = makeRegistry()
        self.registry = registry
        // Starting any other feature leaves Share, so its floating panel never strands the user.
        registry.willPerform = { [weak self] action in
            if action.module != .share {
                self?.share?.closePanel()
            }
        }
        menuBar = MenuBarController(
            statusMenu: StatusMenu(registry: registry, progressItems: { [weak self] in self?.files?.progressMenuItems ?? [] }),
            dropHub: makeDropHub(),
            openShare: { [weak self] in self?.share?.open() },
            isShareShown: { [weak self] in self?.share?.isPanelShown ?? false }
        )
        menuBar?.stopRecording = { [weak self] in _ = self?.recording?.stopIfRecording() }
        connectMenuEditor(registry: registry)
        EditorShortcutVariant.sync()
        registry.refresh()
        FilesHandoff.setEnabled(Preferences().isModuleEnabled(.files))
        ShareHandoff.setEnabled(Preferences().isModuleEnabled(.share))
        observeDefaults()
        Logger.app.info("Cheese launched")
        updates.configureOnLaunch()
        // After launch finishes, so the menu bar icon is already showing behind the prompt.
        Task { [permissions, permissionPrompter] in
            StartupSetupPrompt(permissions: permissions, permissionPrompter: permissionPrompter).showIfNeeded()
            welcome.showIfFirstLaunch()
        }
    }

    /// A recording that's running is saved before Cheese quits, and one whose version wasn't chosen
    /// keeps Full quality.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let recording, recording.needsTimeToQuit else { return .terminateNow }
        Task {
            await recording.prepareToQuit()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        registry?.stopAll()
    }

    /// `cheese://job/<uuid>` from the Finder extension opens that tool on the handed-over files;
    /// `cheese://share/<uuid>` from the Share menu opens Cheese Share with the shared items;
    /// `cheese://share` opens it empty; `cheese://settings/share` opens Settings on the Share tab.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard !isHandingOver else { return }
        for url in urls {
            if ShareHandoff.jobID(from: url) != nil {
                share?.openHandoff(url)
            } else if url.host() == ShareHandoff.host {
                // `cheese://share` on its own opens the Share panel, for Shortcuts and scripts.
                share?.open()
            } else if url.host() == "settings" {
                settingsWindow?.show(tab: Self.settingsTab(named: url.lastPathComponent))
            } else {
                files?.openHandoff(url)
            }
        }
    }

    /// The tab a `cheese://settings/<name>` link opens; General for anything else.
    private static func settingsTab(named name: String) -> SettingsTab {
        switch name {
        case "share": .share
        case "sweep": .sweep
        case "hush": .hush
        case "recording": .recording
        default: .general
        }
    }

    private func makeRegistry() -> ActionRegistry {
        let captureService = CaptureService()
        let capture = CaptureController(capturer: captureService)
        let editor = AnnotationEditor()
        let clipboard = ClipboardModule(permissions: permissions, permissionPrompter: permissionPrompter) { [weak self] in
            self?.menuBar?.anchorView
        }
        self.clipboard = clipboard
        let ocr = OCRModule(capture: capture)
        let scrollCapture = ScrollCaptureModule(capture: capture, previewActions: ScrollPreviewWindow.Actions(
            annotate: { image in editor.open(image) },
            recognizeText: { image in await ocr.copyText(fromTallImage: image) }
        ))
        let files = FilesModule { [weak self] text in self?.menuBar?.setIndicator(text, for: .files) }
        self.files = files
        let share = ShareModule(
            setIndicator: { [weak self] listening in self?.menuBar?.setIndicator(listening ? "Share" : nil, for: .share) },
            openMenu: { [weak self] in self?.menuBar?.openMenu() }
        )
        self.share = share
        let shelf = ShelfModule(services: ShelfServices(
            fileTools: { [weak files] urls in files?.applicableTools(for: urls) ?? [] },
            openFileTool: { [weak files] tool, urls in files?.open(tool, files: urls) },
            isSendAvailable: { [weak share] in share?.isRunning ?? false },
            send: { [weak share] files, texts in share?.open(files: files, texts: texts) }
        ))
        self.shelf = shelf
        let draw = DrawModule(services: DrawModeController.Services(
            captureDisplay: { displayID, overlay in
                try await captureService.captureDisplay(displayID, includingCheeseWindows: [overlay])
            },
            openEditor: { image in editor.open(image) },
            isScreenRecordingGranted: { [permissions] in permissions.isGranted(.screenRecording) },
            explainMissingScreenRecording: { [permissionPrompter] feature in
                permissionPrompter.presentAlert(for: .screenRecording, feature: feature)
            }
        ))
        let qr = QRModule()
        self.qr = qr
        let recording = RecordingController(
            services: recordingServices(capture: capture, draw: draw),
            presenter: SystemRecordingPresenter(shrinker: RecordingShrinker(
                isAvailable: { [weak files] in files?.isRunning ?? false },
                shrink: { [weak files] url in await files?.shrinkVideo(url) }
            ))
        )
        self.recording = recording
        let windowManager = WindowManager()
        let snapper = WindowSnapper(controller: windowManager) { FillLayout.current() }
        let dragSnapping = DragSnapController(monitor: WindowDragMonitor(windows: windowManager)) { hit, window in
            snapper.snap(window, to: hit)
        }
        let modules: [any CheeseModule] = [
            clipboard,
            ScreenshotsModule(capture: capture, editor: editor),
            ocr,
            scrollCapture,
            ScreenRecordingModule(controller: recording),
            WindowSnappingModule(snapper: snapper, dragSnapping: dragSnapping),
            draw,
            qr,
            caffeinateModule(),
            AppHotkeysModule(store: appHotkeyStore, index: installedApps),
            // Draw mode's tools stay out of the palette, but the palette opens above the canvas while drawing.
            CommandPaletteModule(
                availableActions: { [weak self] in self?.registry?.availableActions ?? [] },
                perform: { [weak self] id, context in self?.registry?.perform(id, context: context) }
            ),
            files,
            shelf,
            share,
            AppSweepModule(),
            TerminalTraceModule { [permissionPrompter] in
                permissionPrompter.presentAlert(for: .accessibility, feature: "Terminal Trace")
            },
            hushModule(),
            SweepModule(controller: sweep),
        ]
        let preferences = Preferences()
        return ActionRegistry(
            appActions: appActions(),
            moduleManager: ModuleManager(modules: modules) { preferences.isModuleEnabled($0) },
            permissions: permissions
        ) { [permissionPrompter] permission, feature in
            permissionPrompter.presentAlert(for: permission, feature: feature)
        }
    }

    /// The hub that opens when something is dropped on the menu bar icon: Share Link / QR, Add to
    /// Shelf, and the Files tools that apply.
    private func makeDropHub() -> StatusItemDropPanelController {
        StatusItemDropPanelController(services: DropHubServices(
            canShare: { [weak self] in (self?.share?.isRunning ?? false) || (self?.qr?.isRunning ?? false) },
            canShelve: { [weak self] in self?.shelf?.isRunning ?? false },
            tools: { [weak self] urls in self?.files?.applicableTools(for: urls) ?? [] },
            share: { [weak self] payload in self?.share(payload) },
            addToShelf: { [weak self] payload in
                self?.shelf?.add(Self.shelfInputs(for: payload))
                CheeseToast.show("Added to Shelf", systemImage: "tray.and.arrow.down.fill")
            },
            openTool: { [weak self] tool, urls in self?.files?.open(tool, files: urls) }
        ))
    }

    /// Stages a drop in Cheese Share and shows its link, or, with Share off, shows it as a QR share.
    private func share(_ payload: DropPayload) {
        if let share, share.isRunning {
            share.open(ready: Self.outgoingItems(for: payload))
            return
        }
        switch payload {
        case let .files(urls): qr?.show(.files(urls))
        case let .image(png): qr?.show(.image(png: png))
        case let .link(url): qr?.show(.text(url.absoluteString))
        case let .text(text): qr?.show(.text(text))
        }
    }

    private static func outgoingItems(for payload: DropPayload) -> [OutgoingItem] {
        switch payload {
        case let .files(urls): urls.filter { !$0.hasDirectoryPath }.map(OutgoingItem.file)
        case let .image(png): ShareModule.imageItem(png, named: "Image.png").map { [$0] } ?? []
        case let .link(url): [.text(url.absoluteString)]
        case let .text(text): [.text(text)]
        }
    }

    private static func shelfInputs(for payload: DropPayload) -> [ShelfInput] {
        switch payload {
        case let .files(urls): urls.map(ShelfInput.file)
        case let .image(png): [.imageData(png, suggestedName: nil)]
        case let .link(url): [.link(url)]
        case let .text(text): [.text(text)]
        }
    }

    /// Letters and digits already used with Ctrl+Opt+Cmd: by Cheese's actions, other app hotkeys,
    /// macOS's own shortcuts, and the bundled list of popular utilities.
    private func takenAppHotkeyCharacters() -> Set<Character> {
        let names = (registry?.shortcutNames ?? []) + appHotkeyStore.bindings.map(\.shortcutName)
        let cheese = names.compactMap { KeyboardShortcuts.getShortcut(for: $0) }
        return AppHotkeyKeys.takenCharacters(in: cheese + SystemShortcutReader.enabledShortcuts())
            .union(ReservedShortcuts.takenCharacters(in: ReservedShortcuts.bundled()))
    }

    /// Actions that belong to Cheese itself rather than a module, so they can't be switched off.
    private func appActions() -> [CheeseAction] {
        [
            CheeseAction(id: .editShortcuts, title: "Keyboard Shortcuts…", symbol: "keyboard", module: nil) { [weak self] _ in
                self?.settingsWindow?.show(tab: .shortcuts)
            },
            CheeseAction(id: .openSettings, title: "Settings…", symbol: "gearshape", module: nil) { [weak self] _ in
                self?.settingsWindow?.show()
            },
            CheeseAction(id: .editMenu, title: "Edit Menu…", symbol: "slider.horizontal.3", module: nil) { [weak self] _ in
                self?.settingsWindow?.show(tab: .menu)
            },
            CheeseAction(id: .showWelcome, title: "Show Welcome…", symbol: "hand.wave", module: nil) { [weak self] _ in
                self?.welcome?.show()
            },
            CheeseAction(id: .about, title: "About Cheese", symbol: "info.circle", module: nil) { [weak self] _ in
                self?.aboutWindow.show()
            },
            CheeseAction(id: .quit, title: "Quit Cheese", symbol: "power", module: nil) { _ in
                NSApp.terminate(nil)
            },
        ] + updateActions() + settingsTabActions() + captureDestinationActions()
    }

    /// Check for Updates… while there's nothing newer known; once there is, the item names the
    /// version and opens the update prompt.
    private func updateActions() -> [CheeseAction] {
        [
            CheeseAction(
                id: .checkForUpdates, title: "Check for Updates…", symbol: "arrow.triangle.2.circlepath", module: nil,
                precondition: { [updates] in !updates.updateAvailable }
            ) { [updates] _ in
                Task { await updates.checkForUpdates(userInitiated: true) }
            },
            CheeseAction(
                id: .installUpdate, title: "Install Cheese Update…", symbol: "sparkles", module: nil,
                precondition: { [updates] in updates.updateAvailable },
                liveTitle: { [updates] in
                    updates.isInstalling
                        ? "Installing Cheese \(updates.latestVersion)…"
                        : "Update Available (\(updates.latestVersion))…"
                }
            ) { [updates] _ in
                updates.presentUpdatePrompt()
            },
        ]
    }

    /// Capture ▸ After Capture: shared by screenshots, scrolling capture and draw snapshots, so it
    /// stays while either capture module is on.
    private func captureDestinationActions() -> [CheeseAction] {
        CaptureDestination.allCases.map { destination in
            CheeseAction(
                id: .captureDestination(destination), title: "After Capture: \(destination.title)",
                symbol: destination.symbol, module: nil, menuTitle: destination.title,
                precondition: {
                    let preferences = Preferences()
                    return preferences.isModuleEnabled(.screenshots) || preferences.isModuleEnabled(.scrollingCapture)
                },
                isChecked: { Preferences().captureDestination == destination }
            ) { _ in
                UserDefaults.standard.set(destination.rawValue, forKey: PreferenceKey.captureDestination)
                CheeseToast.show("After a capture: \(destination.title.lowercased())", systemImage: destination.symbol)
            }
        } + [
            CheeseAction(
                id: .addToPhotos, title: "After Capture: Add to Photos", symbol: "photo.on.rectangle", module: nil, menuTitle: "Add to Photos",
                precondition: {
                    let preferences = Preferences()
                    return preferences.isModuleEnabled(.screenshots) || preferences.isModuleEnabled(.scrollingCapture)
                        || preferences.isModuleEnabled(.drawOnScreen)
                },
                isChecked: { UserDefaults.standard.bool(forKey: PreferenceKey.photosEnabled) }
            ) { _ in
                PhotosSwitch.set(!UserDefaults.standard.bool(forKey: PreferenceKey.photosEnabled), announce: true)
            },
        ]
    }

    private func caffeinateModule() -> CaffeinateModule {
        caffeinate.onIndicatorChange = { [weak self] text in self?.menuBar?.setIndicator(text, for: .caffeinate) }
        return CaffeinateModule(controller: caffeinate)
    }

    /// How recordings pick what to record, show their timer, include Draw's ink and hush notifications.
    private func recordingServices(capture: CaptureController, draw: DrawModule) -> RecordingController.Services {
        RecordingController.Services(
            pickRegion: {
                guard let selection = await capture.selectRegion() else { return nil }
                selection.session.end(restoreFocus: true)
                let snapshot = selection.snapshot
                let scale = Screens.screen(withDisplayID: snapshot.displayID)?.backingScaleFactor ?? selection.snapshot.captured.scale
                return RecordingTarget(
                    region: selection.rect, displayID: snapshot.displayID, displayFrame: snapshot.frame,
                    scale: scale, isFullScreen: false
                )
            },
            fullScreenTarget: {
                guard let screen = Screens.underMouse, let displayID = screen.displayID else { return nil }
                return RecordingTarget(
                    region: screen.frame, displayID: displayID, displayFrame: screen.frame,
                    scale: screen.backingScaleFactor, isFullScreen: true
                )
            },
            drawWindowIDs: { [weak draw] in
                guard Preferences().isModuleEnabled(.drawOnScreen), let draw else { return [] }
                return draw.canvasWindowsForRecording().map { CGWindowID($0.windowNumber) }
            },
            setIndicator: { [weak self] text in self?.menuBar?.setIndicator(text, for: .recording) },
            recordingChanged: { [weak self] isRecording in
                guard let self, Preferences().isModuleEnabled(.hush) else { return }
                self.hush.setCheeseRecording(isRecording)
            }
        )
    }

    /// Hush, in Tools ▸ Hush, with a manual Hush's time left beside the Cheese icon.
    private func hushModule() -> HushModule {
        hush.onChange = { [weak self] in
            guard let self else { return }
            self.menuBar?.setIndicator(self.hush.menuBarText, for: .hush)
        }
        return HushModule(controller: hush) { [weak self] in
            self?.settingsWindow?.show(tab: .hush)
        }
    }

    /// "Settings: General" and friends, so the palette can open Settings on any tab.
    /// Settings → Menu shows each action as the menu does, and can open the real menu.
    private func connectMenuEditor(registry: ActionRegistry) {
        menuEditor.info = { id in
            guard let action = registry.action(id) else { return nil }
            let shortcut = action.shortcut.flatMap { KeyboardShortcuts.getShortcut(for: $0)?.description }
            let moduleOff = action.module.map { !Preferences().isModuleEnabled($0) } ?? false
            return MenuEditorItemInfo(title: action.menuTitle ?? action.title, symbol: action.symbol, shortcut: shortcut, moduleOff: moduleOff)
        }
        menuEditor.showMenu = { [weak self] in self?.menuBar?.openMenu() }
        menuEditor.openModules = { [weak self] in self?.settingsWindow?.show(tab: .general) }
    }

    private func settingsTabActions() -> [CheeseAction] {
        let tabs: [(ActionID, String, String, SettingsTab)] = [
            (.settingsGeneral, "General", "gearshape", .general),
            (.settingsMenu, "Menu", "menubar.rectangle", .menu),
            (.settingsShortcuts, "Shortcuts", "keyboard", .shortcuts),
            (.settingsClipboard, "Clipboard", "doc.on.clipboard", .clipboard),
            (.settingsOCR, "OCR", "text.viewfinder", .ocr),
            (.settingsRecording, "Recording", "record.circle", .recording),
            (.settingsWindows, "Windows", "macwindow.on.rectangle", .windows),
            (.settingsAppHotkeys, "App Hotkeys", "app.badge", .appHotkeys),
            (.settingsFiles, "Files", "doc.on.doc", .files),
            (.settingsShare, "Share", "dot.radiowaves.left.and.right", .share),
            (.settingsAutoKill, "Auto-Kill", "xmark.app", .autoKill),
            (.settingsCaffeinate, "Caffeinate", "cup.and.saucer", .caffeinate),
            (.settingsHush, "Hush", "bell.slash", .hush),
            (.settingsSweep, "Sweep", "bubbles.and.sparkles", .sweep),
            (.settingsPermissions, "Permissions", "lock.shield", .permissions),
            (.settingsAbout, "About", "info.circle", .about),
        ]
        return tabs.map { id, title, symbol, tab in
            CheeseAction(id: id, title: "Settings: \(title)", symbol: symbol, module: nil) { [weak self] _ in
                self?.settingsWindow?.show(tab: tab)
            }
        }
    }

    /// Settings changes take effect right away: module toggles start or stop modules (and their
    /// hotkeys), a smaller history size trims history, and a rebound full-screen shortcut takes
    /// its Shift variant along.
    private func observeDefaults() {
        defaultsObserver = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: UserDefaults.didChangeNotification) {
                EditorShortcutVariant.sync()
                self?.registry?.refresh()
                self?.clipboard?.enforceRetention()
                // The Finder extension shows "Cheese Files is turned off" when the module is off.
                FilesHandoff.setEnabled(Preferences().isModuleEnabled(.files))
                ShareHandoff.setEnabled(Preferences().isModuleEnabled(.share))
            }
        }
    }
}
