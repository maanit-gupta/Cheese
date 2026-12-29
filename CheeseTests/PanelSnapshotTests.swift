import AppKit
import SwiftUI
import Testing
@testable import Cheese

/// Renders the v4 panels to PNGs in `SNAPSHOT_DIR` (light and dark), to check their layout without
/// a screen and to make promo stills. Off unless that's set; see docs/DEVELOPMENT.md.
@MainActor
struct PanelSnapshotTests {
    private nonisolated static var folder: String? {
        ProcessInfo.processInfo.environment["SNAPSHOT_DIR"]
    }

    @Test(.enabled(if: folder != nil)) func renderThePanels() async throws {
        let folder = URL(filePath: try #require(Self.folder), directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let files = folder.appending(path: "files", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: files, withIntermediateDirectories: true)
        let report = files.appending(path: "Q3 Report.pdf")
        let photo = files.appending(path: "Beach.heic")
        try Data(count: 1_843_000).write(to: report)
        try Data(count: 2_400_000).write(to: photo)

        // The drop hub, for a dropped PDF.
        let hub = DropHubModel(services: DropHubServices(
            canShare: { true }, canShelve: { true }, tools: { ToolApplicability.tools(for: $0) }
        ))
        hub.load(.files([report]))
        try render(StatusItemDropPanelView(model: hub), as: "drop-hub", in: folder)

        // The Share panel, live, with two files; then with nearby devices; then with a file received.
        var hooks = ShareService.Hooks(ask: { _, _ in .decline }, receivedText: { _, _ in }, setListening: { _ in })
        hooks.address = { "127.0.0.1" }
        hooks.identity = { nil }
        let service = ShareService(hooks: hooks)
        defer { service.stop() }
        let model = SharePanelModel(service: service, clipboardItems: { [] })
        model.opened()
        let deadline = Date.now.addingTimeInterval(5)
        while service.browserURL == nil, Date.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        service.stage([.file(report), .file(photo)])
        try render(SharePanelView(model: model), as: "share-panel", in: folder)
        for (alias, model, type) in [("Maanit's iPhone", "iPhone", LocalSend.DeviceType.mobile), ("Studio PC", "Windows", .desktop)] {
            let info = LocalSend.DeviceInfo(alias: alias, version: "2.1", deviceModel: model, deviceType: type, fingerprint: alias, port: 53317)
            if let peer = LocalSendPeer(info: info, address: "192.168.1.\(alias.count)") {
                service.found(peer)
            }
        }
        try render(SharePanelView(model: model), as: "share-panel-devices", in: folder)
        // A photo the phone sent back, in the Received strip.
        let received = files.appending(path: "IMG_2041.HEIC")
        try Data(count: 2_400_000).write(to: received)
        service.record([received], from: "your phone")
        try render(SharePanelView(model: model), as: "share-panel-received", in: folder)

        // The recording preview's choice between versions.
        let full = files.appending(path: "Cheese Recording.mp4")
        let small = files.appending(path: "Space Saver.mp4")
        try Data(count: 142_300_000).write(to: full)
        try Data(count: 31_800_000).write(to: small)
        let choice = RecordingChoice(url: full, spaceSaver: small)
        try render(RecordingChoiceBar(choice: choice) { _ in }.frame(width: 720), as: "recording-choice", in: folder)

        // The Terminal Trace picker, on a made-up session, then where the terminal can't be read.
        let trace = TracePickerModel()
        let blocked = TracePickerModel()
        trace.open(with: SnapshotTraceReader(automatic: .session(SnapshotTraceReader.session)))
        blocked.open(with: SnapshotTraceReader(automatic: .terminal))
        while trace.phase == .loading || blocked.phase == .loading { try await Task.sleep(for: .milliseconds(5)) }
        let traceActions = TracePickerPanel.Actions(openAccessibility: {}, openAutomationSettings: {}, copyEditorSetting: { _ in })
        try render(TracePickerView(model: trace, actions: traceActions), as: "trace-picker", in: folder)
        try render(TracePickerView(model: blocked, actions: traceActions), as: "trace-picker-blocked", in: folder)

        // Show Clipboard as QR, sharing a file over a link.
        let qr = QRPanelModel()
        let link = try #require(URL(string: "http://192.168.1.42:54812/3f9a2c0011223344556677889900aabb"))
        let code = try #require(QRGenerator.image(for: link.absoluteString, minimumPixels: 360))
        qr.content = .code(image: code, side: 180, preview: "Q3 Report.pdf", share: .init(token: "t", url: link, expiresAt: .now.addingTimeInterval(598)))
        try render(QRPanelView(model: qr), as: "qr-panel", in: folder)

        // Settings → Menu, with a customized menu (Shelf moved up, Draw hidden, a "New" item).
        let suite = "PanelSnapshotTests-menu"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        MenuCustomization(preset: .custom, order: [MenuCustomization.root: ["openHistory", "toggleShelf"]], hidden: ["drawOnScreen", "clearHistory"])
            .save(to: defaults)
        let context = MenuEditorContext()
        context.info = { id in
            let title = id.rawValue.replacing(/([a-z])([A-Z])/) { "\($0.1) \($0.2)" }.capitalized
            return MenuEditorItemInfo(title: title, symbol: "circle.dashed", shortcut: id == .openHistory ? "⌃⌥V" : nil, moduleOff: id == .showClipboardQR)
        }
        try render(MenuSettingsView(context: context, defaults: defaults).frame(width: 640, height: 640), as: "settings-menu", in: folder)

        // Merge Files' options panel with a mixed list.
        let inputs = try FilesFixture.copy(["rich.docx", "rotated.jpg", "latex-article.pdf", "notes.md"])
        let panel = AnyFileTool(MergeFilesTool()).panel(inputs: inputs, actions: OptionsPanelActions(run: { _ in }, close: {}))
        try render(panel.frame(width: 460, height: 560), as: "merge-files-panel", in: folder)
    }

    private func render(_ view: some View, as name: String, in folder: URL) throws {
        for scheme in [ColorScheme.light, .dark] {
            let content = view
                .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: DesignTokens.Radius.panel))
                .environment(\.colorScheme, scheme)
                .environment(\.controlActiveState, .key)
                .padding(24)
            // Drawn by a hosting view in an offscreen window, so AppKit-backed controls (menus) show
            // as they do in the app rather than as ImageRenderer's placeholders.
            let host = NSHostingView(rootView: content)
            host.appearance = NSAppearance(named: scheme == .light ? .aqua : .darkAqua)
            host.frame = CGRect(origin: .zero, size: host.fittingSize)
            let window = KeyWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            let size = host.bounds.size
            let rep = try #require(NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
            ))
            rep.size = size
            host.cacheDisplay(in: host.bounds, to: rep)
            let data = try #require(rep.representation(using: .png, properties: [:]))
            try data.write(to: folder.appending(path: "\(name)-\(scheme == .light ? "light" : "dark").png"))
        }
    }
}

private struct SnapshotTraceReader: TracePickerReading {
    static let session = AISession(tool: .claudeCode, file: URL(filePath: "/made-up/a.jsonl"), projectFolder: "/made-up/Cheese", lastActivity: .now)
    let automatic: TraceSource
    var host: TerminalApp? { .vsCode }

    func sessions() async -> [AISession] { [Self.session] }
    func automaticSource(among sessions: [AISession]) -> TraceSource { automatic }
    func readTerminal() async -> TerminalReading {
        .needsEditorSetting(.vsCode, setting: TerminalApp.vsCode.accessibilitySetting ?? "")
    }

    func items(in session: AISession) async throws -> [SessionItem] {
        [
            SessionItem(kind: .command, time: .now.addingTimeInterval(-90), text: "swift build \\\n  --configuration release \\\n  --arch arm64"),
            SessionItem(kind: .reply, time: .now.addingTimeInterval(-120), text: "The build fails because `Cheddar` is missing."),
            SessionItem(kind: .error, time: .now.addingTimeInterval(-130), text: "error: cannot find 'Cheddar' in scope"),
            SessionItem(kind: .code, time: .now.addingTimeInterval(-140), text: "struct Cheddar {\n    let age: Int\n}"),
        ]
    }
}

/// Draws its controls as in the frontmost window (a blue Copy Link, not a grey one).
private final class KeyWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
}
