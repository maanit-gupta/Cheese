import Foundation

/// Codex CLI: `~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl`. The first line describes the session.
/// Compressed ones (`.jsonl.zst`) are old and skipped.
struct CodexSessionReader: SessionReading {
    let tool = AITool.codex
    let home: URL

    func sessions(limit: Int) -> [AISession] {
        let root = home.appending(path: ".codex/sessions", directoryHint: .isDirectory)
        // A resumed session keeps the folder of the day it began, so every day counts.
        let files = FileManager.default
            .enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey])?
            .compactMap { $0 as? URL }
            .filter { $0.pathExtension == "jsonl" && $0.lastPathComponent.hasPrefix("rollout-") } ?? []
        var sessions: [AISession] = []
        for (file, changed) in SessionFile.newest(files, limit: .max) {
            guard sessions.count < limit else { break }
            let details = SessionFile.firstInHead(of: file) { $0["type"].string == "session_meta" ? $0["payload"] : nil }
            // Helpers that Codex starts by itself have a source object naming them, not a word like "cli".
            if let source = details?["source"], source["subagent"].isObject || source["subagent"].string != nil { continue }
            sessions.append(AISession(tool: tool, file: file, projectFolder: details?["cwd"].string, lastActivity: changed))
        }
        return sessions
    }

    func items(in session: AISession) throws -> [SessionItem] {
        Self.items(from: try SessionFile.tail(of: session.file))
    }

    static func items(from records: [SessionValue]) -> [SessionItem] {
        var list = SessionItemList()
        var lastReply: String?
        func addReply(_ text: String?, at time: Date?) {
            // Older versions write `agent_message`, newer ones `AgentMessage`; one that writes both says it once.
            guard text != lastReply else { return }
            lastReply = text
            list.addReply(text, at: time)
        }
        for record in records where record["type"].string == "event_msg" {
            let time = record["timestamp"].date
            let payload = record["payload"]
            switch payload["type"].string {
            case "agent_message":
                addReply(payload["message"].string, at: time)
            case "item_completed":
                let item = payload["item"]
                switch item["type"].string {
                case "AgentMessage":
                    addReply(item["content"].joinedText, at: time)
                case "CommandExecution":
                    lastReply = nil
                    list.addCommand(command(from: item["command"].strings), at: time)
                    if let code = item["exit_code"].int, code != 0 {
                        let output = item["aggregated_output"].string ?? ""
                        list.addError(output.allSatisfy(\.isWhitespace) ? "Exit code \(code)" : output, at: time)
                    }
                default:
                    break
                }
            default:
                break
            }
        }
        return list.newestFirst
    }

    /// Codex runs `["/bin/zsh", "-lc", "<what it typed>"]`. Anything else is put back together as a line.
    static func command(from arguments: [String]) -> String? {
        if arguments.count == 3, ["-lc", "-c"].contains(arguments[1]) { return arguments[2] }
        guard !arguments.isEmpty else { return nil }
        let safe = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_./:=@%+,"))
        return arguments.map { argument in
            !argument.isEmpty && argument.unicodeScalars.allSatisfy(safe.contains)
                ? argument
                : "'" + argument.replacingOccurrences(of: "'", with: "'\\''") + "'"
        }.joined(separator: " ")
    }
}
