import Foundation

/// Where Terminal Trace starts reading.
enum TraceSource: Equatable, Sendable {
    case session(AISession)
    /// The terminal's own text.
    case terminal

    /// In an editor there's no telling which terminal panel is in front, so only a session in use counts.
    static let editorWindow: TimeInterval = 15 * 60

    /// - Parameters:
    ///   - host: the terminal the user is in, or nil when none is open.
    ///   - tools: the AI tools running in the front tab, outermost first. Only known for macOS Terminal.
    ///   - sessions: in any order.
    static func choose(host: TerminalApp?, tools: [RunningAITool], sessions: [AISession], now: Date) -> TraceSource {
        let newestFirst = sessions.sorted { $0.lastActivity > $1.lastActivity }
        let match: AISession?
        switch (host, host?.kind) {
        case (nil, _):
            match = newestFirst.first
        case (.terminal, _):
            match = tools.lazy.compactMap { running in
                newestFirst.first { $0.tool == running.tool && isSameFolder($0.projectFolder, running.folder) }
            }.first
        case (_, .integrated):
            match = newestFirst.first { now.timeIntervalSince($0.lastActivity) <= editorWindow }
        default:
            match = nil
        }
        return match.map(TraceSource.session) ?? .terminal
    }

    /// The system reports `/private/tmp` for a folder a tool may call `/tmp`.
    private static func isSameFolder(_ first: String?, _ second: String?) -> Bool {
        guard let first, let second else { return false }
        return plainPath(first) == plainPath(second)
    }

    private static func plainPath(_ path: String) -> String {
        var path = path[...]
        while path.count > 1, path.hasSuffix("/") {
            path = path.dropLast()
        }
        for folder in ["/tmp", "/var", "/etc"] where path == "/private" + folder || path.hasPrefix("/private" + folder + "/") {
            path = path.dropFirst("/private".count)
        }
        return String(path)
    }
}

/// An AI tool running in a terminal tab.
struct RunningAITool: Equatable, Sendable {
    let tool: AITool
    /// Its working folder.
    let folder: String?
}

/// What Terminal Trace asks macOS about the front terminal tab.
@MainActor
protocol TerminalTabInspecting {
    /// The front tab's device in macOS Terminal, such as `/dev/ttys003`. Needs Automation permission.
    func frontTabDevice() -> String?
    /// The AI tools running on that device, outermost first.
    func aiTools(onDevice device: String) -> [RunningAITool]
}
