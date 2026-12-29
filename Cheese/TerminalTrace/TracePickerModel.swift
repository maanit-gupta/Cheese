import AppKit
import Carbon.HIToolbox

/// What reading the terminal's own text came to.
enum TerminalReading: Equatable, Sendable {
    /// `columns` is the terminal's width, where it says.
    case text(String, columns: Int?)
    case noTerminal
    case needsAccessibility
    case automationDenied(TerminalApp)
    /// An editor that keeps its terminal's text to itself until this settings line is added.
    case needsEditorSetting(TerminalApp, setting: String)
    case unreadable(TerminalApp)
}

/// What the picker reads, so tests can hand it made-up sessions and terminals.
@MainActor
protocol TracePickerReading {
    /// The terminal "This terminal" stands for. Nil when none is open.
    var host: TerminalApp? { get }
    /// Every tool's recent sessions, newest first.
    func sessions() async -> [AISession]
    func automaticSource(among sessions: [AISession]) -> TraceSource
    func items(in session: AISession) async throws -> [SessionItem]
    func readTerminal() async -> TerminalReading
}

/// The Terminal Trace picker's sources, rows, filters and selection.
@MainActor
@Observable
final class TracePickerModel {
    enum Phase: Equatable {
        case loading
        case loaded
        /// The terminal couldn't be read; never `.text`.
        case blocked(TerminalReading)
    }

    /// Sessions offered in the switcher.
    static let maxListedSessions = 15

    private(set) var phase = Phase.loading
    private(set) var source: TraceSource?
    private(set) var sessions: [AISession] = []
    private(set) var results: [TracePickerItem] = []
    /// Said under the list, like a session that couldn't be read.
    private(set) var notice: String?
    private(set) var host: TerminalApp?
    var selection = 0
    var query = "" {
        didSet { if query != oldValue { refresh() } }
    }
    var filter = TracePickerFilter.all {
        didSet { if filter != oldValue { refresh() } }
    }

    /// Copies the chosen item. Set by the panel, which closes first.
    @ObservationIgnored var onCopy: (TracePickerItem) -> Void = { _ in }
    @ObservationIgnored private var items: [TracePickerItem] = []
    @ObservationIgnored private var reader: (any TracePickerReading)?
    @ObservationIgnored private var loading: Task<Void, Never>?

    /// Starts fresh and loads the automatic choice.
    func open(with reader: any TracePickerReading) {
        reset()
        self.reader = reader
        host = reader.host
        loading = Task { [weak self] in
            let found = await reader.sessions()
            guard !Task.isCancelled, let self else { return }
            let choice = reader.automaticSource(among: found)
            sessions = Array(found.prefix(Self.maxListedSessions))
            if case let .session(session) = choice, !sessions.contains(session) {
                sessions.append(session)
            }
            await load(choice, from: reader)
        }
    }

    /// Stops loading and forgets what was read.
    func reset() {
        loading?.cancel()
        loading = nil
        reader = nil
        items = []
        sessions = []
        source = nil
        notice = nil
        host = nil
        phase = .loading
        query = ""
        filter = .all
        refresh()
    }

    /// Switches to another session or the terminal, whatever is still loading.
    func choose(_ source: TraceSource) {
        guard let reader, source != self.source else { return }
        loading?.cancel()
        loading = Task { [weak self] in
            await self?.load(source, from: reader)
        }
    }

    private func load(_ source: TraceSource, from reader: any TracePickerReading) async {
        guard !Task.isCancelled else { return }
        self.source = source
        notice = nil
        phase = .loading
        items = []
        refresh()
        switch source {
        case let .session(session):
            do {
                let found = TracePickerItem.items(from: try await reader.items(in: session))
                show(found)
            } catch {
                guard !Task.isCancelled else { return }
                await load(.terminal, from: reader)
                guard !Task.isCancelled else { return }
                notice = "Couldn't read that \(session.tool.name) session, so this is the terminal's text."
            }
        case .terminal:
            let reading = await reader.readTerminal()
            guard !Task.isCancelled else { return }
            if case let .text(text, columns) = reading {
                show(TracePickerItem.items(fromTerminal: text, columns: columns))
            } else {
                phase = .blocked(reading)
            }
        }
    }

    private func show(_ items: [TracePickerItem]) {
        guard !Task.isCancelled else { return }
        self.items = items
        phase = .loaded
        refresh()
    }

    /// Whether the source holds nothing at all, rather than nothing that matches.
    var isSourceEmpty: Bool { items.isEmpty }

    var selectedItem: TracePickerItem? {
        results.indices.contains(selection) ? results[selection] : nil
    }

    func perform(_ command: TracePickerCommand) {
        switch command {
        case let .move(offset):
            guard !results.isEmpty else { return }
            selection = min(max(selection + offset, 0), results.count - 1)
        case .copySelected:
            if let selectedItem { onCopy(selectedItem) }
        case let .copy(number):
            if results.indices.contains(number - 1) { onCopy(results[number - 1]) }
        }
    }

    /// Keeps the order, newest first: every word typed has to be in the title or the text.
    private func refresh() {
        let words = query.split(whereSeparator: \.isWhitespace)
        results = items.filter { item in
            filter.includes(item) && words.allSatisfy { word in
                [item.title, item.text].contains {
                    $0.range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) != nil
                }
            }
        }
        selection = 0
    }
}

/// What a key press in the picker does. Everything else goes to the search field.
enum TracePickerCommand: Equatable, Sendable {
    case move(Int)
    case copySelected
    /// The Nth row, counted from 1.
    case copy(number: Int)

    /// Digits by key code, so ⌘1…9 work on layouts that need Shift for them.
    private static let digitKeyCodes = [
        kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5,
        kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9,
    ]

    init?(keyCode: Int, modifiers: NSEvent.ModifierFlags) {
        switch (keyCode, modifiers.intersection([.command, .option, .control, .shift])) {
        case (kVK_UpArrow, []): self = .move(-1)
        case (kVK_DownArrow, []): self = .move(1)
        case (kVK_Return, []), (kVK_ANSI_KeypadEnter, []): self = .copySelected
        case (_, .command):
            guard let index = Self.digitKeyCodes.firstIndex(of: keyCode) else { return nil }
            self = .copy(number: index + 1)
        default: return nil
        }
    }
}
