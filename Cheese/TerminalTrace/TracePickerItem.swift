import Foundation

/// A row in the Terminal Trace picker. `text` is copied as it is.
struct TracePickerItem: Identifiable, Equatable, Sendable {
    let id: Int
    /// Nil for the terminal's whole text, which is only listed under All.
    let kind: SessionItem.Kind?
    let title: String
    let time: Date?
    let text: String

    var symbol: String {
        switch kind {
        case .command: "terminal"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .error: "exclamationmark.triangle"
        case .reply: "text.bubble"
        case nil: "text.justify.left"
        }
    }

    /// "Copied the command", in the toast.
    var copiedMessage: String {
        switch kind {
        case .command: "Command copied"
        case .code: "Code copied"
        case .error: "Error copied"
        case .reply: "Reply copied"
        case nil: "Everything copied"
        }
    }

    static func items(from session: [SessionItem]) -> [TracePickerItem] {
        session.enumerated().map { index, item in
            TracePickerItem(id: index, kind: item.kind, title: firstLine(of: item.text), time: item.time, text: item.text)
        }
    }

    /// The last command, the last response, its errors and everything, leaving out what isn't there.
    static func items(fromTerminal buffer: String, columns: Int?) -> [TracePickerItem] {
        let text = TerminalText.unwrapped(buffer, columns: columns)
        let exchange = TerminalTraceParser.lastExchange(in: text)
        let output = TerminalText.withoutBoxes(exchange?.output ?? [])
        let errors = output.filter(TerminalTraceParser.isErrorLine)
        let everything = TerminalText.withoutBoxes(TerminalTraceParser.extractAll(from: text)?.output ?? [])
        let rows: [(SessionItem.Kind?, String, String)] = [
            (.command, "Last command", exchange?.command ?? ""),
            (.reply, "Last response", output.joined(separator: "\n")),
            (.error, "Errors", errors.joined(separator: "\n")),
            (nil, "Everything", everything.joined(separator: "\n")),
        ]
        return rows.filter { !$0.2.allSatisfy(\.isWhitespace) }.enumerated().map { index, row in
            TracePickerItem(id: index, kind: row.0, title: row.1, time: nil, text: row.2)
        }
    }

    private static func firstLine(of text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline).first { !$0.allSatisfy(\.isWhitespace) } ?? ""
        return String(line.trimmingCharacters(in: .whitespaces).prefix(200))
    }
}

/// The filters above the picker's list.
enum TracePickerFilter: String, CaseIterable, Identifiable, Sendable {
    case all, commands, code, errors, replies

    var id: Self { self }

    var title: String { rawValue.capitalized }

    func includes(_ item: TracePickerItem) -> Bool {
        switch self {
        case .all: true
        case .commands: item.kind == .command
        case .code: item.kind == .code
        case .errors: item.kind == .error
        case .replies: item.kind == .reply
        }
    }
}
