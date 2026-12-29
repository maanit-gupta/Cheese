import Foundation

/// Claude Code: `~/.claude/projects/<folder>/<session>.jsonl`, one record per line.
struct ClaudeSessionReader: SessionReading {
    let tool = AITool.claudeCode
    let home: URL

    func sessions(limit: Int) -> [AISession] {
        let projects = SessionFile.contents(of: home.appending(path: ".claude/projects", directoryHint: .isDirectory))
        // Folders beside the session files hold sub-agents and long outputs.
        let files = projects.flatMap { SessionFile.contents(of: $0) }.filter { $0.pathExtension == "jsonl" }
        return SessionFile.newest(files, limit: limit).map { file, changed in
            // Later records follow the agent's `cd`; the first one is where Claude Code was started.
            let folder = SessionFile.firstInHead(of: file) { $0["cwd"].string }
            return AISession(tool: tool, file: file, projectFolder: folder, lastActivity: changed)
        }
    }

    func items(in session: AISession) throws -> [SessionItem] {
        Self.items(from: try SessionFile.tail(of: session.file))
    }

    static func items(from records: [SessionValue]) -> [SessionItem] {
        var list = SessionItemList()
        for record in records where !record["isSidechain"].isTrue {
            let time = record["timestamp"].date
            let content = record["message"]["content"]
            switch record["type"].string {
            case "assistant":
                // Notices such as "API Error" are written as if the assistant had said them.
                guard !record["isApiErrorMessage"].isTrue, record["message"]["model"].string != "<synthetic>" else { continue }
                if let text = content.string {
                    list.addReply(text, at: time)
                }
                for block in content.array {
                    switch block["type"].string {
                    case "text":
                        list.addReply(block["text"].string, at: time)
                    case "tool_use" where block["name"].string == "Bash":
                        list.addCommand(block["input"]["command"].string, at: time)
                    default:
                        break
                    }
                }
            case "user":
                // Turning a tool down is recorded as an error too.
                guard !["reject", "cancelled"].contains(record["permissionDecision"]["decision"].string) else { continue }
                for block in content.array where block["type"].string == "tool_result" && block["is_error"].isTrue {
                    let text = block["content"].joinedText
                    guard !text.hasPrefix("The user doesn't want to") else { continue }
                    list.addError(withoutTags(text), at: time)
                }
            default:
                break
            }
        }
        return list.newestFirst
    }

    private static func withoutTags(_ text: String) -> String {
        let opening = "<tool_use_error>", closing = "</tool_use_error>"
        guard text.hasPrefix(opening) else { return text }
        let inner = text.dropFirst(opening.count)
        return String(inner.hasSuffix(closing) ? inner.dropLast(closing.count) : inner)
    }
}
