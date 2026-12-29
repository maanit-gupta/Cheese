import Foundation

/// Terminal Trace: pick a command, error or reply from the terminal or an AI tool's session and copy it,
/// or copy the terminal's last response or everything in it straight away.
@MainActor
final class TerminalTraceModule: CheeseModule {
    let id = ModuleID.terminalTrace
    private let service: TerminalTraceService

    init(askForAccessibility: @escaping @MainActor () -> Void) {
        service = TerminalTraceService(askForAccessibility: askForAccessibility)
    }

    var actions: [CheeseAction] {
        [
            CheeseAction(
                id: .terminalTrace, title: "Terminal Trace…", symbol: "terminal", module: id,
                paletteTitle: "Copy: Terminal Trace…", menuTitle: "Choose…", shortcut: .terminalTrace
            ) { [weak self] context in
                self?.service.togglePicker(previousApp: context.previousApp)
            },
        ] + TerminalTraceScope.allCases.map { scope in
            CheeseAction(
                id: .terminalTraceScope(scope), title: "Terminal Trace: \(scope.title)",
                symbol: scope.symbol, module: id,
                paletteTitle: "Copy: Terminal Trace (\(scope.title))", menuTitle: scope.title
            ) { [weak self] context in
                self?.service.copyTrace(previousApp: context.previousApp, scope: scope)
            }
        }
    }

    // Nothing runs until the user asks for a trace.
    func start() {}

    func stop() {
        service.closePicker()
    }
}
