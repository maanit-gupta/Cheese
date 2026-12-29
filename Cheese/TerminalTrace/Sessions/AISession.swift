import Foundation

/// A command-line AI tool whose session files Terminal Trace can read.
enum AITool: String, CaseIterable, Sendable {
    case claudeCode
    case codex
    case antigravity

    var name: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        case .antigravity: "Antigravity"
        }
    }

    /// The tool a process is, from its arguments: started directly, or as a script run by Node or Bun.
    init?(arguments: [String]) {
        guard let program = arguments.first else { return nil }
        var name = Self.programName(program)
        if ["node", "bun"].contains(name), let script = arguments.dropFirst().first(where: { !$0.hasPrefix("-") }) {
            if script.contains("/@anthropic-ai/claude-code/") {
                self = .claudeCode
                return
            }
            name = Self.programName(script)
        }
        switch name {
        case "claude": self = .claudeCode
        case "codex": self = .codex
        case "agy": self = .antigravity
        default: return nil
        }
    }

    private static func programName(_ path: String) -> String {
        let name = path.split(separator: "/").last.map(String.init) ?? path
        return name.hasSuffix(".js") ? String(name.dropLast(3)) : name
    }
}

/// One conversation with an AI tool, as its session file describes it.
struct AISession: Identifiable, Equatable, Sendable {
    let tool: AITool
    let file: URL
    /// The folder the tool was started in. Nil when its files don't say.
    let projectFolder: String?
    let lastActivity: Date

    var id: URL { file }
}

/// Something worth copying from a session.
struct SessionItem: Equatable, Sendable {
    enum Kind: String, CaseIterable, Sendable {
        /// Run by the agent, or a shell block in one of its replies.
        case command
        /// Any other code block in a reply.
        case code
        /// What a failed tool returned.
        case error
        case reply
    }

    let kind: Kind
    let time: Date?
    let text: String
}

/// Reads one tool's session files. The formats are undocumented, so anything unknown is skipped.
/// Files are only ever opened for reading, and nothing read is stored or logged.
protocol SessionReading: Sendable {
    var tool: AITool { get }
    /// The most recently used sessions, newest first. Empty when the tool isn't used on this Mac.
    func sessions(limit: Int) -> [AISession]
    /// What the end of a session holds, newest first. Throws when its file can't be read.
    func items(in session: AISession) throws -> [SessionItem]
}

/// Every tool's sessions together, read off the main actor and only when asked.
struct AISessionLibrary: Sendable {
    let readers: [any SessionReading]

    init(readers: [any SessionReading]) {
        self.readers = readers
    }

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.init(readers: [
            ClaudeSessionReader(home: home), CodexSessionReader(home: home), AntigravitySessionReader(home: home),
        ])
    }

    @concurrent
    func recentSessions(limit: Int = 30) async -> [AISession] {
        let sessions = readers.flatMap { $0.sessions(limit: limit) }
        return Array(sessions.sorted { $0.lastActivity > $1.lastActivity }.prefix(limit))
    }

    @concurrent
    func items(in session: AISession) async throws -> [SessionItem] {
        guard let reader = readers.first(where: { $0.tool == session.tool }) else { return [] }
        return try reader.items(in: session)
    }
}
