/// Turns what a terminal shows back into what was printed, for copying it exactly. Pure.
enum TerminalText {
    /// Joins lines the terminal broke at its right edge. Without a known width nothing is joined: a
    /// guess would glue separate lines together.
    static func unwrapped(_ buffer: String, columns: Int?) -> String {
        let text = TerminalTraceParser.stripANSI(buffer)
        guard let columns, columns >= 20 else { return text }
        var result: [String] = []
        var joinsNext = false
        for line in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init) {
            if joinsNext, let previous = result.last, continues(line) {
                result[result.count - 1] = previous + line
            } else {
                result.append(line)
            }
            joinsNext = line.count == columns && isCutOff(line)
        }
        return result.joined(separator: "\n")
    }

    /// Lines without the boxes drawn around them. Tables keep theirs: there the lines are content.
    static func withoutBoxes(_ lines: [String]) -> [String] {
        var result: [String] = []
        var index = 0
        while index < lines.count {
            if let bottom = boxBottom(from: index, in: lines) {
                result += lines[(index + 1)..<bottom].map { line in
                    var inside = TerminalInputBox.withoutSides(line)
                    if inside.first == " " { inside.removeFirst() }
                    while inside.last?.isWhitespace == true { inside.removeLast() }
                    return inside
                }
                index = bottom + 1
            } else {
                if !isRule(lines[index]) { result.append(lines[index]) }
                index += 1
            }
        }
        return TerminalTraceParser.trimmingBlankEdges(result)
    }

    // MARK: - Wrapping

    /// A line that fills the width because its text went on, not one padded with spaces or drawn across.
    private static func isCutOff(_ line: String) -> Bool {
        !line.hasSuffix("  ") && Set(line.suffix(8)).count > 1 && !isDrawn(line)
    }

    private static func continues(_ line: String) -> Bool {
        !line.allSatisfy(\.isWhitespace) && !isDrawn(line) && !TerminalTraceParser.isPrompt(line)
    }

    private static func isDrawn(_ line: String) -> Bool {
        guard let first = line.first(where: { !$0.isWhitespace }) else { return false }
        return TerminalInputBox.sides.contains(first) || TerminalInputBox.borderCharacters.contains(first)
    }

    // MARK: - Boxes

    /// The bottom border of a box whose top border is at `top`, when every line in between has only the
    /// box's own two sides.
    private static func boxBottom(from top: Int, in lines: [String]) -> Int? {
        guard TerminalInputBox.isBorder(lines[top]), let corner = firstCharacter(of: lines[top]),
              "╭┌╔".contains(corner) else { return nil }
        for index in lines.indices[(top + 1)...] {
            guard let first = firstCharacter(of: lines[index]) else { return nil }
            if "╰└╚".contains(first) { return TerminalInputBox.isBorder(lines[index]) ? index : nil }
            guard TerminalInputBox.sides.contains(first),
                  !TerminalInputBox.withoutSides(lines[index]).contains(where: TerminalInputBox.sides.contains) else { return nil }
        }
        return nil
    }

    /// A line across the screen and nothing else.
    private static func isRule(_ line: String) -> Bool {
        guard TerminalInputBox.isBorder(line) else { return false }
        return line.allSatisfy { $0.isWhitespace || "─━═╌╍┄┅▔▁▀▄".contains($0) }
    }

    private static func firstCharacter(of line: String) -> Character? {
        line.first { !$0.isWhitespace }
    }
}
