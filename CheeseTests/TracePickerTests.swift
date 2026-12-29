import AppKit
import Carbon.HIToolbox
import Foundation
import Testing
@testable import Cheese

struct TracePickerItemTests {
    @Test func terminalOffersCommandResponseErrorsAndEverythingWithoutMarkdown() {
        let buffer = "maanit@mac Cheese % ls\nREADME.md\nmaanit@mac Cheese % make test\nCompiling\nerror: boom\nmaanit@mac Cheese % "
        let items = TracePickerItem.items(fromTerminal: buffer, columns: nil)
        #expect(items.map(\.title) == ["Last command", "Last response", "Errors", "Everything"])
        #expect(items.map(\.kind) == [.command, .reply, .error, nil])
        #expect(items.map(\.text) == [
            "make test", "Compiling\nerror: boom", "error: boom",
            "maanit@mac Cheese % ls\nREADME.md\nmaanit@mac Cheese % make test\nCompiling\nerror: boom",
        ])
    }

    @Test func aQuietLastCommandKeepsTheOneBeforeItsOutput() throws {
        let exchange = try #require(TerminalTraceParser.lastExchange(in: "$ ls\nREADME.md\n\n$ cd docs\n$ "))
        #expect(exchange.command == "cd docs")
        #expect(exchange.output == ["README.md"])
    }

    @Test func longOutputIsntCut() {
        let output = (1...500).map { "line \($0)" }.joined(separator: "\n")
        let items = TracePickerItem.items(fromTerminal: "$ seq\n\(output)\n$ ", columns: nil)
        #expect(items.first { $0.kind == .reply }?.text == output)
    }

    @Test func anEmptyTerminalOffersNothing() {
        #expect(TracePickerItem.items(fromTerminal: " \n\n", columns: 80).isEmpty)
    }

    @Test(arguments: [
        ("maanit@mac ~ % echo 5 %", "echo 5 %"), ("bash-3.2$ ls -la", "ls -la"), ("❯ swift build", "swift build"),
        ("➜  Cheese git:(main) ✗ make run", "make run"), ("➜  Cheese npm test", "npm test"), ("> fix the test", "fix the test"),
    ])
    func dropsThePrompt(line: String, command: String) {
        #expect(TerminalTraceParser.typedCommand(in: line) == command)
    }

    @Test func dropsBoxesAndRulesButKeepsTables() {
        let table = ["┌────────────┬───┐", "│ name       │ 1 │", "└────────────┴───┘"]
        let lines = ["╭──────────────╮", "│   indented   │", "│ plain        │", "╰──────────────╯", "────────────────", "after"] + table
        #expect(TerminalText.withoutBoxes(lines) == ["  indented", "plain", "after"] + table)
        // A box that never closes isn't one.
        #expect(TerminalText.withoutBoxes(["╭──────────────╮", "text"]) == ["╭──────────────╮", "text"])
    }

    @Test func joinsLinesTheTerminalWrapped() {
        let wrapped = "$ echo aaaaaaaa bbbb\nbbbb cccc\ndone"
        #expect(TerminalText.unwrapped(wrapped, columns: 20) == "$ echo aaaaaaaa bbbbbbbb cccc\ndone")
        #expect(TerminalText.unwrapped(wrapped, columns: nil) == wrapped)
        #expect(TerminalText.unwrapped(wrapped, columns: 80) == wrapped)
        // Rules, padded lines and a prompt that follows a full line stay apart.
        for text in ["====================\ntitle", "a full line padded  \nnext", "abcdefghij abcdefghi\n$ ls"] {
            #expect(TerminalText.unwrapped(text, columns: 20) == text)
        }
    }

    @Test func sessionTextIsKeptExactly() {
        let text = "\n  cat <<'EOF'\n\t| a | ❯ `b`\nEOF\n"
        let items = TracePickerItem.items(from: [SessionItem(kind: .command, time: nil, text: text)])
        #expect(items.map(\.text) == [text])
        #expect(items.map(\.title) == ["cat <<'EOF'"])
    }

    @Test func mapsKeys() {
        #expect(TracePickerCommand(keyCode: kVK_UpArrow, modifiers: [.numericPad, .function]) == .move(-1))
        #expect(TracePickerCommand(keyCode: kVK_DownArrow, modifiers: []) == .move(1))
        #expect(TracePickerCommand(keyCode: kVK_Return, modifiers: []) == .copySelected)
        #expect(TracePickerCommand(keyCode: kVK_ANSI_1, modifiers: .command) == .copy(number: 1))
        #expect(TracePickerCommand(keyCode: kVK_ANSI_9, modifiers: .command) == .copy(number: 9))
        #expect(TracePickerCommand(keyCode: kVK_ANSI_1, modifiers: []) == nil)
        #expect(TracePickerCommand(keyCode: kVK_ANSI_A, modifiers: .command) == nil)
    }
}

@MainActor
struct TracePickerModelTests {
    private struct Unreadable: Error {}

    private final class FakeReader: TracePickerReading {
        var host: TerminalApp? = .terminal
        var found: [AISession] = []
        var automatic = TraceSource.terminal
        var contents: [URL: [SessionItem]] = [:]
        var terminal = TerminalReading.text("$ make\nbuilt\n$ ", columns: nil)
        /// Sessions that don't answer until released.
        var slow: Set<URL> = []

        func sessions() async -> [AISession] { found }
        func automaticSource(among sessions: [AISession]) -> TraceSource { automatic }
        func readTerminal() async -> TerminalReading { terminal }

        func items(in session: AISession) async throws -> [SessionItem] {
            while slow.contains(session.file) { await Task.yield() }
            guard let items = contents[session.file] else { throw Unreadable() }
            return items
        }
    }

    private func session(_ name: String) -> AISession {
        AISession(tool: .claudeCode, file: URL(filePath: "/made-up/\(name).jsonl"), projectFolder: "/made-up/\(name)", lastActivity: .now)
    }

    private let items = [
        SessionItem(kind: .reply, time: nil, text: "All tests pass"),
        SessionItem(kind: .command, time: nil, text: "make test"),
        SessionItem(kind: .error, time: nil, text: "error: Café missing"),
        SessionItem(kind: .command, time: nil, text: "make build"),
    ]

    private func wait(until condition: () -> Bool) async throws {
        let deadline = Date.now.addingTimeInterval(5)
        while !condition() {
            try #require(Date.now < deadline, "timed out")
            try await Task.sleep(for: .milliseconds(2))
        }
    }

    /// A model showing `items` from the session "one", with "two" also listed.
    private func opened() async throws -> (TracePickerModel, FakeReader) {
        let reader = FakeReader()
        reader.found = [session("one"), session("two")]
        reader.automatic = .session(session("one"))
        // The same values the model gets back, dates included.
        reader.automatic = .session(reader.found[0])
        reader.contents = [reader.found[0].file: items, reader.found[1].file: []]
        let model = TracePickerModel()
        model.open(with: reader)
        try await wait { model.phase == .loaded }
        return (model, reader)
    }

    @Test func startsOnTheAutomaticChoiceNewestFirst() async throws {
        let (model, reader) = try await opened()
        #expect(model.source == reader.automatic)
        #expect(model.sessions == reader.found)
        #expect(model.results.map(\.text) == items.map(\.text))
        #expect(model.selectedItem?.text == "All tests pass")
    }

    @Test func filtersAndSearchKeepTheOrder() async throws {
        let (model, _) = try await opened()
        model.filter = .commands
        #expect(model.results.map(\.text) == ["make test", "make build"])
        model.perform(.move(1))
        model.query = "MAKE te"
        #expect(model.results.map(\.text) == ["make test"])
        #expect(model.selection == 0)
        model.filter = .all
        model.query = "cafe"
        #expect(model.results.map(\.kind) == [.error])
        model.query = ""
        model.filter = .code
        #expect(model.results.isEmpty && !model.isSourceEmpty)
    }

    @Test func keysMoveAndCopy() async throws {
        let (model, _) = try await opened()
        var copied: [String] = []
        model.onCopy = { copied.append($0.text) }
        model.perform(.move(-1))
        #expect(model.selection == 0)
        model.perform(.move(1))
        model.perform(.copySelected)
        model.perform(.copy(number: 4))
        model.perform(.copy(number: 9))
        #expect(copied == ["make test", "make build"])
        model.perform(.move(100))
        #expect(model.selection == 3)
        // With nothing listed, no key copies.
        model.query = "nothing like this"
        model.perform(.copySelected)
        model.perform(.move(1))
        #expect(copied.count == 2)
    }

    @Test func switchesSource() async throws {
        let (model, reader) = try await opened()
        model.choose(.terminal)
        try await wait { model.source == .terminal && model.phase == .loaded }
        #expect(model.results.map(\.text) == ["make", "built", "$ make\nbuilt"])
        model.choose(.session(reader.found[1]))
        try await wait { model.source == .session(reader.found[1]) && model.phase == .loaded }
        #expect(model.isSourceEmpty)
    }

    @Test func aSlowSourceNeverReplacesTheOneChosenAfterIt() async throws {
        let (model, reader) = try await opened()
        let slow = reader.found[1]
        reader.contents[slow.file] = [SessionItem(kind: .reply, time: nil, text: "late")]
        reader.slow = [slow.file]
        model.choose(.session(slow))
        try await wait { model.source == .session(slow) }
        #expect(model.phase == .loading && model.results.isEmpty)
        model.choose(.terminal)
        try await wait { model.source == .terminal && model.phase == .loaded }
        reader.slow = []
        try await Task.sleep(for: .milliseconds(50))
        #expect(model.source == .terminal)
        #expect(model.results.first?.text == "make")
    }

    @Test func anUnreadableSessionFallsBackToTheTerminal() async throws {
        let (model, reader) = try await opened()
        reader.contents = [:]
        model.choose(.session(reader.found[1]))
        try await wait { model.notice != nil }
        #expect(model.source == .terminal && model.phase == .loaded)
        #expect(model.results.first?.text == "make")
    }

    @Test func worksWithoutATerminalWhenSessionsExist() async throws {
        let reader = FakeReader()
        reader.host = nil
        reader.terminal = .noTerminal
        reader.found = [session("one")]
        reader.automatic = TraceSource.choose(host: nil, tools: [], sessions: reader.found, now: .now)
        reader.contents = [reader.found[0].file: items]
        let model = TracePickerModel()
        model.open(with: reader)
        try await wait { model.phase == .loaded }
        #expect(model.results.count == 4)
        model.choose(.terminal)
        try await wait { model.phase == .blocked(.noTerminal) }
    }

    @Test(arguments: [TerminalReading.noTerminal, .needsAccessibility, .automationDenied(.iTerm), .unreadable(.zed)])
    func saysWhyTheTerminalCantBeRead(reading: TerminalReading) async throws {
        let reader = FakeReader()
        reader.terminal = reading
        let model = TracePickerModel()
        model.open(with: reader)
        try await wait { model.phase == .blocked(reading) }
        #expect(model.results.isEmpty)
    }

    @Test func listsAnOlderSessionWhenItsTheAutomaticChoice() async throws {
        let reader = FakeReader()
        reader.found = (0..<30).map { session("s\($0)") }
        reader.automatic = .session(reader.found[25])
        reader.contents = [reader.found[25].file: items]
        let model = TracePickerModel()
        model.open(with: reader)
        try await wait { model.phase == .loaded }
        #expect(model.sessions.count == TracePickerModel.maxListedSessions + 1)
        #expect(model.sessions.last == reader.found[25])
    }

    @Test func closingForgetsEverything() async throws {
        let (model, _) = try await opened()
        model.query = "make"
        model.reset()
        #expect(model.results.isEmpty && model.sessions.isEmpty && model.source == nil && model.query.isEmpty)
        #expect(model.phase == .loading)
    }
}
