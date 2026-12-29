import AppKit
import ApplicationServices
import os

/// Reads one terminal's text. Terminal and iTerm2 are read over AppleScript (Automation permission);
/// everything else, and those two when AppleScript fails, through Accessibility.
@MainActor
struct TerminalReader {
    let terminal: TerminalApp
    private let pid: pid_t

    /// The terminal the user was just in, otherwise the first one running. Nil when none is.
    init?(previousApp: NSRunningApplication?) {
        let running = NSWorkspace.shared.runningApplications
        let choice = TerminalApp.choose(
            frontmost: previousApp?.bundleIdentifier,
            running: running.compactMap(\.bundleIdentifier)
        )
        guard let choice, let app = running.first(where: {
            $0.bundleIdentifier.flatMap(TerminalApp.init(bundleID:)) == choice
        }) else { return nil }
        terminal = choice
        pid = app.processIdentifier
    }

    /// `columns` is only passed on when AppleScript gave the text: it describes the same tab.
    func read(columns: Int? = nil) async -> TerminalReading {
        var automationDenied = false
        if let source = terminal.scriptSource {
            switch Self.run(source) {
            case let .success(text) where !text.allSatisfy(\.isWhitespace): return .text(text, columns: columns)
            case .success: break
            case let .failure(code): automationDenied = code == Self.automationDeniedCode
            }
        }
        guard AXIsProcessTrusted() else {
            return automationDenied ? .automationDenied(terminal) : .needsAccessibility
        }
        let inspector = TerminalTreeInspector(pid: pid, kind: terminal.kind)
        if let text = await inspector.snapshotAllowingTreeBuild().text, !text.allSatisfy(\.isWhitespace) {
            return .text(text, columns: nil)
        }
        if automationDenied { return .automationDenied(terminal) }
        if let setting = terminal.accessibilitySetting { return .needsEditorSetting(terminal, setting: setting) }
        return .unreadable(terminal)
    }

    /// The front tab's width, for terminals that tell.
    func columns() -> Int? {
        guard let source = terminal.columnsScript, case let .success(text) = Self.run(source) else { return nil }
        return Int(text)
    }

    /// errAEEventNotPermitted: the user said no to Automation for this app.
    private static let automationDeniedCode = -1743

    private enum ScriptResult {
        case success(String)
        case failure(Int)
    }

    private static func run(_ source: String) -> ScriptResult {
        guard let script = NSAppleScript(source: source) else { return .failure(0) }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if let error {
            let code = (error[NSAppleScript.errorNumber] as? Int) ?? 0
            Logger.terminalTrace.info("AppleScript failed: \(code)")
            return .failure(code)
        }
        return .success(result.stringValue ?? "")
    }
}

/// The picker's real sessions and terminal.
@MainActor
struct SystemTracePickerReader: TracePickerReading {
    private let terminal: TerminalReader?
    private let library: AISessionLibrary
    private let columns: Int?
    private let tools: [RunningAITool]

    /// Asks the terminal about its front tab now, before the picker opens: macOS may ask for Automation
    /// permission, and the click that answers it would close the picker.
    init(terminal: TerminalReader?, library: AISessionLibrary, tab: any TerminalTabInspecting = SystemTerminalTabInspector()) {
        self.terminal = terminal
        self.library = library
        columns = terminal?.columns()
        if terminal?.terminal == .terminal, let device = tab.frontTabDevice() {
            tools = tab.aiTools(onDevice: device)
        } else {
            tools = []
        }
    }

    var host: TerminalApp? { terminal?.terminal }

    func sessions() async -> [AISession] {
        // More than the switcher lists: the front tab's session can be an older one.
        await library.recentSessions(limit: 60)
    }

    func automaticSource(among sessions: [AISession]) -> TraceSource {
        TraceSource.choose(host: host, tools: tools, sessions: sessions, now: .now)
    }

    func items(in session: AISession) async throws -> [SessionItem] {
        try await library.items(in: session)
    }

    func readTerminal() async -> TerminalReading {
        await terminal?.read(columns: columns) ?? .noTerminal
    }
}
