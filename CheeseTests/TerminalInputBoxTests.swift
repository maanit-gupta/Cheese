import Testing
@testable import Cheese

/// Self-made screens in the style of AI command-line tools: an input box and footer lines at the bottom.
struct TerminalInputBoxTests {
    private let rule = String(repeating: "─", count: 60)

    @Test func claudeCodeFooterIsNotTheLastResponse() throws {
        let buffer = """
        ❯ say hello

        ⏺ Hello there.

        ❯ fix the build

        ⏺ Bash(make build)
          ⎿  error: cannot find 'foo' in scope

        ⏺ Fixed. The build passes.

        \(rule)
        ❯\u{A0}
        \(rule)
          ⏵⏵ accept edits on (shift+tab to cycle)
          42% context left
        """
        let trace = try #require(TerminalTraceParser.extract(from: buffer))
        #expect(trace.command == "❯ fix the build")
        #expect(trace.output == [
            "⏺ Bash(make build)",
            "  ⎿  error: cannot find 'foo' in scope",
            "",
            "⏺ Fixed. The build passes.",
        ])
    }

    private func trace(_ buffer: String) throws -> TerminalTrace {
        try #require(TerminalTraceParser.extract(from: buffer))
    }

    @Test func aRoundedBoxWithADraftIsNotACommand() throws {
        let edge = String(repeating: "─", count: 40)
        let result = try trace("""
        maanit@mac Cheese % claude

        > explain the parser

        ⏺ It strips colors, then finds prompts:

          $ make test
          > a quoted line

        ╭\(edge)╮
        │ > and now add     │
        │   more tests      │
        ╰\(edge)╯
          ? for shortcuts
        """)
        #expect(result.command == "> explain the parser")
        #expect(result.output.first == "⏺ It strips colors, then finds prompts:")
        #expect(result.output.last == "  > a quoted line")
    }

    @Test func codexSuggestionAndStatusLineAreRemoved() throws {
        let result = try trace("""
        › run the tests

        • Ran make test
          └ 3 passed

        • All tests pass.

        › Summarize recent commits

          some-model high · 97% left · ~/Cheese
        """)
        #expect(result.command == "› run the tests")
        #expect(result.output.last == "• All tests pass.")
    }

    @Test func aCodexMessageWithAnAnswerIsNotTheBox() throws {
        let result = try trace("› run the tests\n\n• Working")
        #expect(result.output.last == "• Working")
    }

    @Test func antigravityBoxAndFooterAreRemoved() throws {
        let result = try trace("""
        \(rule)
        > list the files
        \(rule)

        ● ListDir(~/Cheese)

          README.md

        \(rule)
        >
        \(rule)
        ? for shortcuts                         Some Model
        """)
        #expect(result.command == "> list the files")
        #expect(result.output.last == "  README.md")
        #expect(!result.output.contains { $0.contains("shortcuts") })
    }

    @Test func aBoxWithoutBordersLosesItsFooterToo() throws {
        let result = try trace("❯ hi\n\n⏺ Hello.\n\n❯\n  ? for shortcuts")
        #expect(result.command == "❯ hi")
        #expect(result.output == ["⏺ Hello."])
    }

    @Test func aFreshSessionHasNoCommand() throws {
        #expect(TerminalTraceParser.extract(from: "\(rule)\n❯\n\(rule)\n  ? for shortcuts") == nil)
        let result = try trace("Welcome back\n\n\(rule)\n❯\n\(rule)")
        #expect(result.command == nil)
        #expect(result.output == ["Welcome back"])
    }

    @Test func aBarePromptIsNeverTheLastCommand() throws {
        let result = try trace("❯ make\nerror: boom\n❯\n❯\n❯")
        #expect(result.command == "❯ make")
        #expect(result.output == ["error: boom"])

        let zsh = try trace("maanit@mac ~ % make\ndone\nmaanit@mac ~ %\nmaanit@mac ~ %")
        #expect(zsh.command == "maanit@mac ~ % make")
        #expect(zsh.output == ["done"])

        let background = try trace("$ make &\nstarted\n$\nfinished")
        #expect(background.command == "$ make &")
        #expect(background.output == ["started", "$", "finished"])

        #expect(TerminalTraceParser.isBarePrompt("➜  Cheese git:(main) ✗"))
        #expect(!TerminalTraceParser.isBarePrompt("➜  Cheese git:(main) ✗ make"))
        #expect(!TerminalTraceParser.isBarePrompt("$ echo 5 %"))
    }

    @Test func quotedOutputSurvives() throws {
        let mail = ["> hi", ">", "> there"]
        #expect(try trace((["$ cat mail"] + mail).joined(separator: "\n")).output == mail)
        #expect(try trace((["$ cat mail"] + mail + ["$"]).joined(separator: "\n")).output == mail)
        #expect(try trace("$ cat mail\n> hi\n>\nregards").output == ["> hi", ">", "regards"])

        // In a shell whose prompt is ❯, a quoted paragraph isn't a command either.
        let quoted = try trace("❯ cat mail\nHello,\n\n> hi\n\nregards\n❯")
        #expect(quoted.command == "❯ cat mail")
        #expect(quoted.output == ["Hello,", "", "> hi", "", "regards"])
    }

    @Test func tablesSurvive() throws {
        let table = [
            "┌──────────────┬──────────────┐",
            "│ > 5          │ yes          │",
            "└──────────────┴──────────────┘",
        ]
        #expect(try trace((["$ report"] + table).joined(separator: "\n")).output == table)
        #expect(try trace((["$ report"] + table + ["$"]).joined(separator: "\n")).output == table)
        let ruled = ["\(rule)", "> quoted", "\(rule)"]
        #expect(try trace((["$ report"] + ruled + ["maanit@mac ~ %"]).joined(separator: "\n")).output == ruled)
    }

    @Test func longOutputAfterALonePromptIsNotAFooter() throws {
        let output = (1...20).map { "line \($0)" }
        #expect(try trace((["❯ make", "❯"] + output).joined(separator: "\n")).output == ["❯"] + output)
    }
}
