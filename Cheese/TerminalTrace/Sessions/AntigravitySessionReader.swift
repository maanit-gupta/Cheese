import Foundation

/// Antigravity CLI: `~/.gemini/antigravity-cli/brain/<id>/.system_generated/logs/transcript_full.jsonl`, or the
/// shortened `transcript.jsonl` beside it. `history.jsonl` says which folder each conversation belongs to.
struct AntigravitySessionReader: SessionReading {
    let tool = AITool.antigravity
    let home: URL

    private var root: URL { home.appending(path: ".gemini/antigravity-cli", directoryHint: .isDirectory) }
    private static let shortenedName = "transcript.jsonl"

    func sessions(limit: Int) -> [AISession] {
        let files = SessionFile.contents(of: root.appending(path: "brain", directoryHint: .isDirectory)).map { brain in
            let logs = brain.appending(path: ".system_generated/logs", directoryHint: .isDirectory)
            let full = logs.appending(path: "transcript_full.jsonl")
            return FileManager.default.fileExists(atPath: full.path) ? full : logs.appending(path: Self.shortenedName)
        }
        let newest = SessionFile.newest(files, limit: limit)
        guard !newest.isEmpty else { return [] }

        var folders: [String: String] = [:]
        for entry in (try? SessionFile.tail(of: root.appending(path: "history.jsonl"))) ?? [] {
            if let id = entry["conversationId"].string, let folder = entry["workspace"].string {
                folders[id] = folder
            }
        }
        return newest.map { file, changed in
            // …/brain/<id>/.system_generated/logs/<file>
            let id = file.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().lastPathComponent
            return AISession(
                tool: tool, file: file, projectFolder: folders[id] ?? firstCommandFolder(in: file), lastActivity: changed
            )
        }
    }

    /// A new conversation may not be in the history yet, but its commands can name the folder they ran in.
    private func firstCommandFolder(in file: URL) -> String? {
        let isShortened = file.lastPathComponent == Self.shortenedName
        return SessionFile.firstInHead(of: file) { record in
            record["tool_calls"].array.lazy.compactMap { Self.argument($0["args"]["Cwd"], isShortened: isShortened) }.first
        }
    }

    func items(in session: AISession) throws -> [SessionItem] {
        Self.items(
            from: try SessionFile.tail(of: session.file),
            isShortened: session.file.lastPathComponent == Self.shortenedName
        )
    }

    static func items(from records: [SessionValue], isShortened: Bool) -> [SessionItem] {
        var list = SessionItemList()
        for record in records {
            let time = record["created_at"].date
            switch record["type"].string {
            case "PLANNER_RESPONSE":
                // A shortened reply has a gap in it, so it isn't what was said.
                if !record["truncated_fields"].strings.contains("content") {
                    list.addReply(record["content"].string, at: time)
                }
                for call in record["tool_calls"].array where call["name"].string == "run_command" {
                    list.addCommand(argument(call["args"]["CommandLine"], isShortened: isShortened), at: time)
                }
            case "GENERIC":
                let exitCode = record["exit_code"].int ?? 0
                guard exitCode != 0 || record["status"].string == "ERROR" else { continue }
                let text = withoutTimes(record["content"].string ?? "")
                list.addError(text.allSatisfy(\.isWhitespace) && exitCode != 0 ? "Exit code \(exitCode)" : text, at: time)
            default:
                break
            }
        }
        return list.newestFirst
    }

    /// The shortened file writes an argument as a quoted JSON string, and cuts long ones off. A cut one
    /// can't be decoded, and nil keeps half a command from being offered.
    private static func argument(_ value: SessionValue, isShortened: Bool) -> String? {
        guard let text = value.string, isShortened, text.hasPrefix("\"") else { return value.string }
        return try? JSONDecoder().decode(String.self, from: Data(text.utf8))
    }

    /// Results begin with "Created At: …" and "Completed At: …".
    private static func withoutTimes(_ text: String) -> String {
        text.components(separatedBy: "\n")
            .drop { $0.hasPrefix("Created At:") || $0.hasPrefix("Completed At:") }
            .joined(separator: "\n")
    }
}
