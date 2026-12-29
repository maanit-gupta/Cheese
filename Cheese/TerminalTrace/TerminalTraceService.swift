import AppKit
import os

/// Terminal Trace: opens the picker, or copies the last command and its output (or everything) as
/// Markdown straight away.
@MainActor
final class TerminalTraceService {
    /// Shows the Accessibility alert, for terminals that can only be read through it.
    private let askForAccessibility: @MainActor () -> Void
    private let library = AISessionLibrary()
    private var isRunning = false
    private lazy var picker = TracePickerPanel(actions: .init(
        openAccessibility: askForAccessibility,
        openAutomationSettings: Self.openAutomationSettings,
        copyEditorSetting: Self.copyEditorSetting
    ))

    init(askForAccessibility: @escaping @MainActor () -> Void) {
        self.askForAccessibility = askForAccessibility
    }

    // MARK: - Picker

    func togglePicker(previousApp: NSRunningApplication?) {
        if picker.isShown {
            picker.close()
        } else {
            picker.show(reader: SystemTracePickerReader(terminal: TerminalReader(previousApp: previousApp), library: library))
        }
    }

    func closePicker() {
        picker.close()
    }

    // MARK: - Instant copies

    func copyTrace(previousApp: NSRunningApplication?, scope: TerminalTraceScope) {
        guard !isRunning else { return }
        guard let reader = TerminalReader(previousApp: previousApp) else {
            CheeseToast.show("No terminal app is open", systemImage: "terminal")
            return
        }
        isRunning = true
        Task {
            defer { isRunning = false }
            copy(await reader.read(), from: reader.terminal, scope: scope)
        }
    }

    private func copy(_ reading: TerminalReading, from terminal: TerminalApp, scope: TerminalTraceScope) {
        switch reading {
        case let .text(buffer, _):
            guard let trace = TerminalTraceParser.extract(from: buffer, scope: scope) else {
                CheeseToast.show("Nothing to copy from \(terminal.name) yet", systemImage: "terminal")
                return
            }
            copy(trace, from: terminal, scope: scope)
        case .noTerminal:
            CheeseToast.show("No terminal app is open", systemImage: "terminal")
        case .needsAccessibility:
            askForAccessibility()
        case .automationDenied:
            showAutomationHint(for: terminal)
        case let .needsEditorSetting(_, setting):
            showEditorHint(for: terminal, setting: setting)
        case .unreadable:
            CheeseToast.show("Couldn't read any text from \(terminal.name)", systemImage: "exclamationmark.triangle.fill")
        }
    }

    private func copy(_ trace: TerminalTrace, from terminal: TerminalApp, scope: TerminalTraceScope) {
        let timestamp = Date.now.formatted(date: .abbreviated, time: .standard)
        let markdown = TerminalTraceParser.markdown(for: trace, appName: terminal.name, timestamp: timestamp)
        // The clipboard poller records this in history like any other copy.
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(markdown, forType: .string)
        let lines = trace.lineCount
        Logger.terminalTrace.info("Copied \(lines) lines from \(terminal.name, privacy: .public)")
        CheeseToast.show(
            "Copied \(scope == .everything ? "everything" : "last response") from \(terminal.name) (\(lines) line\(lines == 1 ? "" : "s"))",
            systemImage: "terminal"
        )
    }

    // MARK: - Hints

    /// Editors keep their terminal's text out of Accessibility until a setting asks for it. An alert, not
    /// a toast: it has to stay long enough to be read.
    private func showEditorHint(for terminal: TerminalApp, setting: String) {
        let alert = NSAlert()
        alert.messageText = "Couldn't read any text from \(terminal.name)'s terminal"
        alert.informativeText = "Make sure its terminal is open. If it is, add this line to \(terminal.name)'s settings.json, "
            + "then try again:\n\n\(setting)\n\nIt can make the terminal slower. Remove the line to undo it."
        alert.addButton(withTitle: "Copy Line")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        Self.copyEditorSetting(setting)
    }

    private static func copyEditorSetting(_ setting: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(setting, forType: .string)
        CheeseToast.show("Settings line copied")
    }

    private func showAutomationHint(for terminal: TerminalApp) {
        CheeseToast.show(
            "Allow Cheese to control \(terminal.name) in Automation settings",
            systemImage: "exclamationmark.triangle.fill",
            action: .init(title: "Open") { Self.openAutomationSettings() }
        )
    }

    private static func openAutomationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }
}
