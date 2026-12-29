import Darwin
import Foundation
import Testing
@testable import Cheese

/// Every session here is made up. Real ones never go into fixtures.
private final class SessionHome {
    let url = FileManager.default.temporaryDirectory.appending(path: "CheeseSessions-\(UUID().uuidString)", directoryHint: .isDirectory)

    deinit { try? FileManager.default.removeItem(at: url) }

    @discardableResult
    func write(_ text: String, to path: String, changed: Date = .now) throws -> URL {
        let file = url.appending(path: path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
        try FileManager.default.setAttributes([.modificationDate: changed], ofItemAtPath: file.path)
        return file
    }
}

private func line(_ object: [String: Any]) throws -> String {
    String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self) + "\n"
}

private func texts(_ items: [SessionItem], _ kind: SessionItem.Kind) -> [String] {
    items.filter { $0.kind == kind }.map(\.text)
}

private let time = "2026-01-02T03:04:05.678Z"
private let heredoc = "cat <<'EOF' > demo.txt\n  indented \"quotes\" \\ and $VARS\nEOF\necho done"
private let reply = """
Try this:

```swift
let answer = 42

print(answer)
```

1. Then run it:
   ```bash
   swift run
     --flag
   ```
"""

// MARK: - Claude Code

struct ClaudeSessionTests {
    private let path = ".claude/projects/-Users-me-Demo/one.jsonl"

    private func assistant(_ blocks: [[String: Any]], extra: [String: Any] = [:]) throws -> String {
        try line([
            "type": "assistant", "timestamp": time, "cwd": "/Users/me/Demo", "isSidechain": false,
            "message": ["role": "assistant", "content": blocks],
        ].merging(extra) { $1 })
    }

    private func result(_ content: Any, isError: Bool, extra: [String: Any] = [:]) throws -> String {
        try line([
            "type": "user", "timestamp": time,
            "message": ["role": "user", "content": [["type": "tool_result", "is_error": isError, "content": content] as [String: Any]]],
        ].merging(extra) { $1 })
    }

    private func bash(_ command: String) -> [String: Any] {
        ["type": "tool_use", "name": "Bash", "input": ["command": command]]
    }

    @Test func readsCommandsCodeErrorsAndRepliesNewestFirst() async throws {
        let home = SessionHome()
        try home.write([
            line(["type": "mode", "sessionId": "x"]),
            assistant([bash(heredoc)]),
            result("fine", isError: false),
            assistant([bash("false")]),
            result("Exit code 1\n\u{1B}[31mboom\u{1B}[0m\n", isError: true),
            assistant([["type": "thinking", "thinking": "hidden"], ["type": "text", "text": reply]]),
        ].joined(), to: path)
        let library = AISessionLibrary(home: home.url)
        let session = try #require(await library.recentSessions().first)
        #expect(session.tool == .claudeCode)
        #expect(session.projectFolder == "/Users/me/Demo")

        let items = try await library.items(in: session)
        #expect(texts(items, .command) == ["swift run\n  --flag", "false", heredoc])
        #expect(texts(items, .code) == ["let answer = 42\n\nprint(answer)"])
        #expect(texts(items, .error) == ["Exit code 1\nboom"])
        #expect(texts(items, .reply) == [reply])
        #expect(items.last?.text == heredoc)
        #expect(abs((items.first?.time?.timeIntervalSince1970 ?? 0) - 1_767_323_045.678) < 0.01)
    }

    @Test func leavesOutWhatIsNotAFailureOrAReply() throws {
        let records = try [
            assistant([bash("from a helper")], extra: ["isSidechain": true]),
            assistant([["type": "text", "text": "API Error"]], extra: ["isApiErrorMessage": true]),
            result("turned down", isError: true, extra: ["permissionDecision": ["decision": "reject"]]),
            result("The user doesn't want to proceed", isError: true),
            line(["type": "api-request-blob", "message": ["role": "assistant", "content": [bash("a copy")]]]),
            result([["type": "text", "text": "<tool_use_error>No such file</tool_use_error>"]], isError: true),
        ].compactMap { SessionValue(line: Data($0.utf8)) }
        let items = ClaudeSessionReader.items(from: records)
        #expect(items.map(\.text) == ["No such file"])
        #expect(items.map(\.kind) == [.error])
    }

    @Test func skipsBrokenUnknownAndHalfWrittenLines() async throws {
        let home = SessionHome()
        let whole = try assistant([bash("echo kept")])
        try home.write(
            "not json\n[1, 2]\n\n{\"type\": 7, \"message\": \"odd\"}\n{\"type\":\"assistant\",\"message\":{\"content\":[3,null]}}\n"
                + whole + String(try assistant([bash("echo half")]).dropLast(12)),
            to: path
        )
        let library = AISessionLibrary(home: home.url)
        let session = try #require(await library.recentSessions().first)
        #expect(try await library.items(in: session).map(\.text) == ["echo kept"])
    }

    @Test func readsOnlyTheEndOfALargeFile() async throws {
        let home = SessionHome()
        let filler = try assistant([["type": "text", "text": String(repeating: "é", count: 50_000)]])
        let text = try assistant([bash("echo first")]) + String(repeating: filler, count: 60) + assistant([bash("echo last")])
        #expect(text.utf8.count > SessionFile.tailLimit)
        try home.write(text, to: path)
        let library = AISessionLibrary(home: home.url)
        let session = try #require(await library.recentSessions().first)
        #expect(session.projectFolder == "/Users/me/Demo")
        let items = try await library.items(in: session)
        #expect(texts(items, .command) == ["echo last"])
        #expect(texts(items, .reply).count > 30)
    }
}

// MARK: - Codex

struct CodexSessionTests {
    private func event(_ payload: [String: Any]) throws -> String {
        try line(["type": "event_msg", "timestamp": time, "payload": payload])
    }

    private func ran(_ command: [String], exitCode: Int, output: String) throws -> String {
        try event(["type": "item_completed", "item": [
            "type": "CommandExecution", "command": command, "exit_code": exitCode, "aggregated_output": output,
        ] as [String: Any]])
    }

    private func meta(_ source: Any) throws -> String {
        try line(["type": "session_meta", "payload": ["cwd": "/Users/me/Demo", "source": source]])
    }

    @Test func readsCommandsErrorsAndReplies() async throws {
        let home = SessionHome()
        try home.write([
            meta("cli"),
            ran(["/bin/zsh", "-lc", heredoc], exitCode: 0, output: "done"),
            ran(["/bin/zsh", "-lc", "make"], exitCode: 2, output: "no rule\n"),
            ran(["/bin/zsh", "-lc", "false"], exitCode: 1, output: ""),
            event(["type": "item_completed", "item": ["type": "Reasoning", "raw_content": ["hidden"]]]),
            event(["type": "item_completed", "item": ["type": "AgentMessage", "content": [["type": "Text", "text": reply]]]]),
            event(["type": "agent_message", "message": reply]),
            line(["type": "response_item", "payload": ["type": "message", "content": [["text": "a copy"]]]]),
        ].joined(), to: ".codex/sessions/2026/01/02/rollout-a.jsonl")
        let library = AISessionLibrary(home: home.url)
        let session = try #require(await library.recentSessions().first)
        #expect(session.tool == .codex)
        #expect(session.projectFolder == "/Users/me/Demo")

        let items = try await library.items(in: session)
        #expect(texts(items, .command) == ["swift run\n  --flag", "false", "make", heredoc])
        #expect(texts(items, .code) == ["let answer = 42\n\nprint(answer)"])
        #expect(texts(items, .error) == ["Exit code 1", "no rule"])
        #expect(texts(items, .reply) == [reply])
    }

    @Test func readsOlderReplies() throws {
        let record = try #require(SessionValue(line: Data(event(["type": "agent_message", "message": "Hello"]).utf8)))
        #expect(CodexSessionReader.items(from: [record]).map(\.text) == ["Hello"])
    }

    @Test func skipsCompressedFilesAndHelpers() async throws {
        let home = SessionHome()
        let day = ".codex/sessions/2026/01/02/"
        try home.write("zst", to: day + "rollout-a.jsonl.zst")
        try home.write(meta(["subagent": ["other": "helper"]]), to: day + "rollout-b.jsonl")
        try home.write(meta("cli"), to: day + "rollout-c.jsonl", changed: .now.addingTimeInterval(-60))
        let sessions = await AISessionLibrary(home: home.url).recentSessions(limit: 1)
        #expect(sessions.map(\.file.lastPathComponent) == ["rollout-c.jsonl"])
    }

    @Test func rebuildsCommandsRunWithoutAShell() {
        #expect(CodexSessionReader.command(from: ["git", "commit", "-m", "it's in"]) == #"git commit -m 'it'\''s in'"#)
        #expect(CodexSessionReader.command(from: []) == nil)
    }
}

// MARK: - Antigravity

struct AntigravitySessionTests {
    private let root = ".gemini/antigravity-cli/"

    private func logs(_ id: String) -> String { root + "brain/\(id)/.system_generated/logs/" }

    private func step(_ type: String, _ fields: [String: Any]) throws -> String {
        try line(["type": type, "status": "DONE", "created_at": "2026-01-02T03:04:05Z"].merging(fields) { $1 })
    }

    private func run(_ command: String, folder: String? = nil) -> [String: Any] {
        var arguments = ["CommandLine": command]
        arguments["Cwd"] = folder
        return ["tool_calls": [["name": "run_command", "args": arguments], ["name": "read_file", "args": ["Path": "x"]]]]
    }

    @Test func readsTheFullTranscript() async throws {
        let home = SessionHome()
        try home.write([
            step("USER_INPUT", ["content": "question"]),
            step("PLANNER_RESPONSE", run(heredoc)),
            step("GENERIC", ["exit_code": 0, "content": "Command output:\nfine"]),
            step("GENERIC", [
                "exit_code": 3, "content": "Created At: a\nCompleted At: b\nThe command failed\n\nCommand output:\nboom\n",
            ]),
            step("GENERIC", ["status": "ERROR", "content": "Created At: a\nCompleted At: b\nEncountered error"]),
            step("PLANNER_RESPONSE", ["content": reply, "thinking": "hidden"]),
        ].joined(), to: logs("one") + "transcript_full.jsonl")
        try home.write(step("PLANNER_RESPONSE", run("\"shortened\"")), to: logs("one") + "transcript.jsonl")
        try home.write(
            line(["workspace": "/Users/me/Other"]) + line(["conversationId": "one", "workspace": "/Users/me/Demo"]),
            to: root + "history.jsonl"
        )
        let library = AISessionLibrary(home: home.url)
        let sessions = await library.recentSessions()
        #expect(sessions.count == 1)
        let session = try #require(sessions.first)
        #expect(session.tool == .antigravity)
        #expect(session.projectFolder == "/Users/me/Demo")

        let items = try await library.items(in: session)
        #expect(texts(items, .command) == ["swift run\n  --flag", heredoc])
        #expect(texts(items, .code) == ["let answer = 42\n\nprint(answer)"])
        #expect(texts(items, .error) == ["Encountered error", "The command failed\n\nCommand output:\nboom"])
        #expect(texts(items, .reply) == [reply])
        #expect(items.first?.time != nil)
    }

    @Test func fallsBackToTheShortenedTranscriptWithoutOfferingCutText() async throws {
        let home = SessionHome()
        let quoted = String(decoding: try JSONEncoder().encode(heredoc), as: UTF8.self)
        try home.write([
            step("PLANNER_RESPONSE", run(quoted, folder: "\"/Users/me/Demo\"")),
            step("PLANNER_RESPONSE", run("\"echo cut <truncated 90 bytes>").merging(["truncated_fields": ["tool_calls"]]) { $1 }),
            step("PLANNER_RESPONSE", ["content": "Half a rep", "truncated_fields": ["content"]]),
        ].joined(), to: logs("two") + "transcript.jsonl")
        let library = AISessionLibrary(home: home.url)
        let session = try #require(await library.recentSessions().first)
        #expect(session.projectFolder == "/Users/me/Demo")
        #expect(try await library.items(in: session).map(\.text) == [heredoc])
    }
}

// MARK: - Shared

struct SessionLibraryTests {
    @Test func noFilesMeansNoSessions() async {
        #expect(await AISessionLibrary(home: SessionHome().url).recentSessions().isEmpty)
    }

    @Test func aFileThatIsGoneThrows() async throws {
        let home = SessionHome()
        let gone = home.url.appending(path: "gone.jsonl")
        let library = AISessionLibrary(home: home.url)
        for tool in AITool.allCases {
            let session = AISession(tool: tool, file: gone, projectFolder: nil, lastActivity: .now)
            await #expect(throws: (any Error).self) { try await library.items(in: session) }
        }
    }

    @Test func listsAllToolsNewestFirst() async throws {
        let home = SessionHome()
        let meta = try line(["type": "session_meta", "payload": ["cwd": "/a"]])
        try home.write(line(["cwd": "/b"]), to: ".claude/projects/b/old.jsonl", changed: .now.addingTimeInterval(-300))
        try home.write(meta, to: ".codex/sessions/2026/01/02/rollout-a.jsonl", changed: .now.addingTimeInterval(-200))
        try home.write(line(["cwd": "/c"]), to: ".claude/projects/c/new.jsonl", changed: .now.addingTimeInterval(-100))
        let library = AISessionLibrary(home: home.url)
        #expect(await library.recentSessions().map(\.projectFolder) == ["/c", "/a", "/b"])
        #expect(await library.recentSessions(limit: 2).count == 2)
    }

    @Test func findsCodeBlocks() {
        let blocks = ReplyCodeBlock.blocks(in: """
        ````markdown
        ```
        inner
        ```
        ````
        ~~~console
        $ make
        building
        $ make test
        ~~~
        ```sh
        $ one
        $ two
        ```
        ```python title="x"
        $ = 1
        ```
        inline ``` is not a block
        ```bash
        never closed
        """)
        #expect(blocks.map(\.language) == ["markdown", "console", "sh", "python"])
        #expect(blocks.map(\.isShell) == [false, true, true, false])
        #expect(blocks[0].text == "```\ninner\n```")
        #expect(blocks[1].commands == "make\nmake test")
        #expect(blocks[2].commands == "one\ntwo")
        #expect(ReplyCodeBlock(language: "bash", text: "cat <<X\n$ kept\nX").commands == "cat <<X\n$ kept\nX")
    }
}

// MARK: - Source choice

struct TraceSourceTests {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    private func session(_ tool: AITool, _ folder: String?, minutesAgo: Double) -> AISession {
        AISession(
            tool: tool, file: URL(filePath: "/\(tool)-\(minutesAgo)"), projectFolder: folder,
            lastActivity: now.addingTimeInterval(-minutesAgo * 60)
        )
    }

    private func choose(_ host: TerminalApp?, _ tools: [RunningAITool] = [], _ sessions: [AISession]) -> TraceSource {
        TraceSource.choose(host: host, tools: tools, sessions: sessions, now: now)
    }

    @Test func terminalMatchesTheToolAndFolderInTheFrontTab() {
        let old = session(.claudeCode, "/tmp/demo/", minutesAgo: 90)
        let sessions = [
            session(.claudeCode, "/tmp/demo", minutesAgo: 200), old,
            session(.claudeCode, "/other", minutesAgo: 1), session(.codex, "/tmp/demo", minutesAgo: 2),
        ]
        #expect(choose(.terminal, [.init(tool: .claudeCode, folder: "/private/tmp/demo")], sessions) == .session(old))
    }

    @Test func terminalPrefersTheOutermostTool() {
        let outer = session(.claudeCode, "/demo", minutesAgo: 9)
        let inner = session(.codex, "/demo", minutesAgo: 1)
        let tools = [RunningAITool(tool: .claudeCode, folder: "/demo"), .init(tool: .codex, folder: "/demo")]
        #expect(choose(.terminal, tools, [inner, outer]) == .session(outer))
        #expect(choose(.terminal, tools, [inner]) == .session(inner))
    }

    @Test func terminalReadsItselfWithoutAToolOrAMatch() {
        let sessions = [session(.claudeCode, "/demo", minutesAgo: 1), session(.claudeCode, nil, minutesAgo: 1)]
        #expect(choose(.terminal, [], sessions) == .terminal)
        #expect(choose(.terminal, [.init(tool: .claudeCode, folder: "/elsewhere")], sessions) == .terminal)
        #expect(choose(.terminal, [.init(tool: .claudeCode, folder: nil)], sessions) == .terminal)
    }

    @Test func editorsUseTheNewestSessionInUse() {
        let recent = session(.codex, nil, minutesAgo: 15)
        #expect(choose(.cursor, [], [session(.claudeCode, "/a", minutesAgo: 40), recent]) == .session(recent))
        #expect(choose(.vsCode, [], [session(.claudeCode, "/a", minutesAgo: 15.1)]) == .terminal)
        #expect(choose(.vsCode, [], []) == .terminal)
    }

    @Test func otherTerminalsReadThemselves() {
        #expect(choose(.ghostty, [], [session(.codex, "/a", minutesAgo: 1)]) == .terminal)
    }

    @Test func withNoTerminalTheNewestSessionIsUsed() {
        let newest = session(.antigravity, "/a", minutesAgo: 600)
        #expect(choose(nil, [], [session(.codex, "/a", minutesAgo: 900), newest]) == .session(newest))
        #expect(choose(nil, [], []) == .terminal)
    }

    @Test func recognizesTools() {
        #expect(AITool(arguments: ["claude", "--continue"]) == .claudeCode)
        #expect(AITool(arguments: ["/Users/me/.local/bin/agy"]) == .antigravity)
        #expect(AITool(arguments: ["node", "--no-warnings", "/opt/bin/codex.js", "x"]) == .codex)
        #expect(AITool(arguments: ["node", "/lib/node_modules/@anthropic-ai/claude-code/cli.js"]) == .claudeCode)
        #expect(AITool(arguments: ["vim", "claude"]) == nil)
        #expect(AITool(arguments: ["-zsh"]) == nil)
        #expect(AITool(arguments: []) == nil)
    }

    @Test @MainActor func readsProcessDetails() {
        #expect(SystemTerminalTabInspector.arguments(of: getpid()) == ProcessInfo.processInfo.arguments)
        #expect(SystemTerminalTabInspector.folder(of: getpid())?.hasPrefix("/") == true)
        #expect(SystemTerminalTabInspector.arguments(from: [2, 0, 0, 0, 47, 120, 0, 0, 0, 97, 0, 0, 98, 0]) == ["a", ""])
        #expect(SystemTerminalTabInspector.arguments(from: [9, 0]).isEmpty)
        #expect(SystemTerminalTabInspector.processes(onDevice: "/dev/none").isEmpty)
        #expect(SystemTerminalTabInspector.processes(onDevice: "/etc/hosts").isEmpty)
    }
}
