/// The input box an AI command-line tool (Claude Code, Codex, Antigravity) keeps at the bottom of the
/// screen, with its footer lines. It's where the next message is typed, so it's never part of a response.
/// Pure, so it's tested with self-made screens.
struct TerminalInputBox: Equatable, Sendable {
    /// The box's first line, borders included. Everything from here down is the box and its footer.
    var start: Int
    /// The character the box marks its input with. Earlier messages carry the same one.
    var marker: Character

    static let markers: Set<Character> = ["❯", ">", "›"]
    /// Footer lines with text a box may have under it.
    static let maxFooterLines = 8
    /// Lines a message being typed may take inside its borders.
    static let maxDraftLines = 20

    /// The box at the bottom of `lines`, or nil when the screen ends in ordinary output or a shell prompt.
    static func find(in lines: [String], isShellPrompt: (String) -> Bool) -> TerminalInputBox? {
        var footerLines = 0
        for index in lines.indices.reversed() {
            let line = lines[index]
            if isBorder(line), let box = bordered(in: lines, bottom: index) { return box }
            if let marker = marker(of: line) {
                return unbordered(in: lines, at: index, marker: marker)
            }
            // A shell prompt under it means the tool has quit, or that this was output all along.
            if isShellPrompt(line) { return nil }
            if !line.allSatisfy(\.isWhitespace) { footerLines += 1 }
            if footerLines > maxFooterLines { return nil }
        }
        return nil
    }

    /// Whether a line is a message sent from a box with this marker: at the left edge, with text, and
    /// starting a new block (a quoted paragraph's second line doesn't).
    static func isMessage(_ index: Int, in lines: [String], marker: Character) -> Bool {
        let line = lines[index]
        guard indent(of: line) <= 1, self.marker(of: line) == marker, !isBare(line) else { return false }
        if marker == "❯" || index == 0 { return true }
        let previous = lines[index - 1]
        return previous.allSatisfy(\.isWhitespace) || isBorder(previous)
    }

    /// A horizontal border: a long run of line characters, possibly with corners or a short label.
    /// Table borders have column joints and don't count.
    static func isBorder(_ line: String) -> Bool {
        var drawn = 0
        var other = 0
        for character in line where !character.isWhitespace {
            if tableJoints.contains(character) { return false }
            if borderCharacters.contains(character) { drawn += 1 } else { other += 1 }
        }
        return drawn >= 10 && drawn > other
    }

    // MARK: - Finding

    /// The box whose bottom border is at `bottom`: another border above it, and the marker on the first
    /// line in between. Whatever is typed in it is a draft, not a command.
    private static func bordered(in lines: [String], bottom: Int) -> TerminalInputBox? {
        let lowest = max(0, bottom - maxDraftLines - 1)
        guard let top = lines[lowest..<bottom].lastIndex(where: isBorder) else { return nil }
        let content = lines[(top + 1)..<bottom].map(withoutSides)
        guard let first = content.first(where: { !$0.allSatisfy(\.isWhitespace) }),
              let marker = marker(of: first),
              // `│ > 5 │ yes │` is a table row.
              !content.contains(where: { $0.contains(where: sides.contains) }) else { return nil }
        return TerminalInputBox(start: top, marker: marker)
    }

    /// A box without borders, at the lowest line that starts with a marker.
    private static func unbordered(in lines: [String], at index: Int, marker: Character) -> TerminalInputBox? {
        let box = TerminalInputBox(start: index, marker: marker)
        let below = lines[(index + 1)...]
        if isBare(lines[index]) {
            // Nothing prints a lone ❯ but a prompt; a lone > can also be a blank line in quoted text.
            if marker == "❯" { return box }
            if index > 0, self.marker(of: lines[index - 1]) != nil { return nil }
            return below.allSatisfy(isFooterLine) ? box : nil
        }
        // Codex shows a suggestion or the draft after ›, then a blank line and its status line.
        guard marker == "›", indent(of: lines[index]) <= 1,
              index == 0 || lines[index - 1].allSatisfy(\.isWhitespace),
              let blank = below.firstIndex(where: { $0.allSatisfy(\.isWhitespace) }),
              below[..<blank].allSatisfy(isFooterLine),
              below[blank...].contains(where: { !$0.allSatisfy(\.isWhitespace) }),
              below[blank...].allSatisfy(isFooterLine) else { return nil }
        return box
    }

    // MARK: - Lines

    /// The marker a line starts with, when a space or the end of the line follows it.
    private static func marker(of line: String) -> Character? {
        let trimmed = line.drop(while: \.isWhitespace)
        guard let first = trimmed.first, markers.contains(first) else { return nil }
        let rest = trimmed.dropFirst()
        return rest.isEmpty || rest.first?.isWhitespace == true ? first : nil
    }

    private static func isBare(_ line: String) -> Bool {
        line.drop(while: \.isWhitespace).dropFirst().allSatisfy(\.isWhitespace)
    }

    /// Footers are blank or indented; answers and tool output start with a bullet or a tree line.
    private static func isFooterLine(_ line: String) -> Bool {
        guard let first = line.first(where: { !$0.isWhitespace }) else { return true }
        return indent(of: line) >= 1 && !outputBullets.contains(first)
    }

    private static func indent(of line: String) -> Int {
        line.prefix(while: \.isWhitespace).count
    }

    /// The line without the box's left and right edges.
    private static func withoutSides(_ line: String) -> String {
        var text = line.drop(while: \.isWhitespace)
        guard let first = text.first, sides.contains(first) else { return line }
        text = text.dropFirst()
        while text.last?.isWhitespace == true { text = text.dropLast() }
        if let last = text.last, sides.contains(last) { text = text.dropLast() }
        return String(text)
    }

    private static let sides: Set<Character> = ["│", "┃", "║", "|"]
    private static let borderCharacters = Set<Character>("─━═╌╍┄┅▔▁▀▄╭╮╰╯┌┐└┘╔╗╚╝")
    private static let tableJoints = Set<Character>("┬┴┼├┤╦╩╬╠╣")
    private static let outputBullets = Set<Character>("•●⏺⎿└├│✻")
}
