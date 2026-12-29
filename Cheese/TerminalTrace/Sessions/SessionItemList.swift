import Foundation

/// Collects a session's items in the order they happened. Pure.
struct SessionItemList {
    private var items: [SessionItem] = []

    var newestFirst: [SessionItem] { items.reversed() }

    mutating func addCommand(_ text: String?, at time: Date?) {
        guard let text else { return }
        add(.command, text, at: time)
    }

    mutating func addError(_ text: String, at time: Date?) {
        add(.error, TerminalTraceParser.stripANSI(text).trimmingCharacters(in: .newlines), at: time)
    }

    /// A reply, followed by the code blocks in it as items of their own.
    mutating func addReply(_ text: String?, at time: Date?) {
        guard let text else { return }
        add(.reply, text.trimmingCharacters(in: .whitespacesAndNewlines), at: time)
        for block in ReplyCodeBlock.blocks(in: text) {
            if block.isShell {
                add(.command, block.commands, at: time)
            } else {
                add(.code, block.text, at: time)
            }
        }
    }

    private mutating func add(_ kind: SessionItem.Kind, _ text: String, at time: Date?) {
        guard !text.allSatisfy(\.isWhitespace) else { return }
        items.append(SessionItem(kind: kind, time: time, text: text))
    }
}

/// A fenced code block in a Markdown reply. Pure.
struct ReplyCodeBlock: Equatable {
    let language: String
    let text: String

    private static let scriptLanguages: Set<String> = ["sh", "bash", "zsh", "fish", "shell"]
    /// Blocks that show a terminal: commands after a prompt, with their output.
    private static let terminalLanguages: Set<String> = ["console", "terminal", "shell-session", "shellsession", "sh-session"]

    var isShell: Bool {
        Self.scriptLanguages.contains(language) || Self.terminalLanguages.contains(language)
    }

    /// The block without its `$ ` prompts. Output is dropped only from blocks marked as a terminal.
    var commands: String {
        let lines = text.components(separatedBy: "\n")
        let prompted = lines.filter { $0.hasPrefix("$ ") }
        let isAllPrompts = prompted.count == lines.filter { !$0.allSatisfy(\.isWhitespace) }.count
        guard !prompted.isEmpty, isAllPrompts || Self.terminalLanguages.contains(language) else { return text }
        return prompted.map { String($0.dropFirst(2)) }.joined(separator: "\n")
    }

    static func blocks(in markdown: String) -> [ReplyCodeBlock] {
        var blocks: [ReplyCodeBlock] = []
        var open: (fence: Substring, indent: Int, language: String, lines: [String])?
        for line in markdown.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            let indent = line.prefix { $0 == " " || $0 == "\t" }.count
            let content = line.dropFirst(indent)
            if let current = open {
                let closing = content.prefix { $0 == current.fence.first }
                if closing.count >= current.fence.count, content.dropFirst(closing.count).allSatisfy(\.isWhitespace) {
                    blocks.append(ReplyCodeBlock(language: current.language, text: current.lines.joined(separator: "\n")))
                    open = nil
                } else {
                    // A block inside a list is indented as a whole; that indent isn't part of the code.
                    open?.lines.append(String(line.dropFirst(min(indent, current.indent))))
                }
            } else if let marker = content.first, marker == "`" || marker == "~" {
                let fence = content.prefix { $0 == marker }
                let info = content.dropFirst(fence.count)
                guard fence.count >= 3, marker == "~" || !info.contains("`") else { continue }
                let language = info.split(whereSeparator: { $0.isWhitespace || $0 == "{" || $0 == "," }).first ?? ""
                open = (fence, indent, language.lowercased(), [])
            }
        }
        // A reply that was cut off mid-block has no closing fence. Half a command isn't worth offering.
        return blocks
    }
}
