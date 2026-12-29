import AppKit
import Carbon.HIToolbox
import SwiftUI

/// The Terminal Trace picker: what the last commands, errors and replies were, to copy one of them. It
/// never activates Cheese, and only copies: nothing is pasted or run.
@MainActor
final class TracePickerPanel {
    /// What the buttons in its empty states do.
    struct Actions {
        var openAccessibility: @MainActor () -> Void
        var openAutomationSettings: @MainActor () -> Void
        var copyEditorSetting: @MainActor (String) -> Void
    }

    private let model = TracePickerModel()
    private let actions: Actions
    private lazy var panel = makePanel()
    private var keyMonitor: Any?

    private(set) var isShown = false

    init(actions: Actions) {
        self.actions = actions
        model.onCopy = { [weak self] item in
            self?.close()
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(item.text, forType: .string)
            CheeseToast.show(item.copiedMessage)
        }
    }

    func show(reader: any TracePickerReading) {
        model.open(with: reader)
        isShown = true
        panel.present()
        installKeyMonitor()
    }

    func close() {
        guard isShown else { return }
        isShown = false
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        panel.dismiss()
        model.reset()
    }

    private func makePanel() -> CheesePanel {
        let closing = Actions(
            openAccessibility: { [weak self] in self?.close(); self?.actions.openAccessibility() },
            openAutomationSettings: { [weak self] in self?.close(); self?.actions.openAutomationSettings() },
            copyEditorSetting: { [weak self] in self?.close(); self?.actions.copyEditorSetting($0) }
        )
        let panel = CheesePanel(rootView: TracePickerView(model: model, actions: closing))
        panel.onCancel = { [weak self] in self?.close() }
        return panel
    }

    // Handled ahead of the search field, so they work while typing.
    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let isEscape = event.keyCode == UInt16(kVK_Escape)
            let command = TracePickerCommand(keyCode: Int(event.keyCode), modifiers: event.modifierFlags)
            let window = event.window
            let handled = MainActor.assumeIsolated {
                guard let self, window === self.panel else { return false }
                if isEscape {
                    self.close()
                    return true
                }
                guard let command else { return false }
                self.model.perform(command)
                return true
            }
            return handled ? nil : event
        }
    }
}

struct TracePickerView: View {
    @Bindable var model: TracePickerModel
    let actions: TracePickerPanel.Actions
    @FocusState private var searchFocused: Bool

    /// Longer texts are shown cut off; the whole text is still copied.
    private static let previewLimit = 20_000

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: DesignTokens.Spacing.medium) {
                Image(systemName: "magnifyingglass")
                    .font(DesignTokens.Typography.searchField)
                    .foregroundStyle(.secondary)
                TextField("Search what to copy", text: $model.query)
                    .textFieldStyle(.plain)
                    .font(DesignTokens.Typography.searchField)
                    .focused($searchFocused)
                sourceMenu
            }
            .padding(.horizontal, DesignTokens.Spacing.xLarge)
            .padding(.vertical, DesignTokens.Spacing.panel)

            CheeseDivider()

            Picker("Show", selection: $model.filter) {
                ForEach(TracePickerFilter.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, DesignTokens.Spacing.xLarge)
            .padding(.vertical, DesignTokens.Spacing.small)

            CheeseDivider()

            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            CheeseDivider()

            HStack {
                Text(model.notice ?? "Copies the exact text. Nothing is pasted or run.")
                    .lineLimit(1)
                Spacer()
                Text("↩ Copy · ⌘1–9 Copy that row · Esc Close")
            }
            .font(DesignTokens.Typography.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, DesignTokens.Spacing.xLarge)
            .padding(.vertical, DesignTokens.Spacing.small)
        }
        .frame(width: 760, height: 480)
        .cheesePanelBackground()
        .onAppear { searchFocused = true }
    }

    // MARK: - Source

    private var sourceMenu: some View {
        Menu {
            Picker("Source", selection: Binding(get: { model.source ?? .terminal }, set: { model.choose($0) })) {
                Text(terminalTitle).tag(TraceSource.terminal)
                ForEach(model.sessions) { session in
                    Text(title(of: session, withTime: true)).tag(TraceSource.session(session))
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            Text(currentSourceTitle)
                .lineLimit(1)
        }
        .menuStyle(.button)
        .fixedSize()
        .disabled(model.source == nil)
        .help("Choose a session or this terminal")
    }

    private var terminalTitle: String {
        model.host.map { "This terminal (\($0.name))" } ?? "This terminal"
    }

    private var currentSourceTitle: String {
        switch model.source {
        case let .session(session): title(of: session, withTime: false)
        case .terminal: terminalTitle
        case nil: "Looking for sessions…"
        }
    }

    private func title(of session: AISession, withTime: Bool) -> String {
        var parts = [session.tool.name]
        if let folder = session.projectFolder {
            parts.append(String(URL(filePath: folder).lastPathComponent.prefix(30)))
        }
        if withTime {
            parts.append(session.lastActivity.formatted(.relative(presentation: .named)))
        }
        return parts.joined(separator: " · ")
    }

    // MARK: - Content

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .loading:
            ProgressView().controlSize(.small)
        case let .blocked(reading):
            blocked(reading)
        case .loaded where model.isSourceEmpty:
            CheeseEmptyState(symbol: "terminal", title: "Nothing to copy here yet")
        case .loaded where model.results.isEmpty:
            CheeseEmptyState(
                symbol: "magnifyingglass",
                title: model.query.isEmpty ? "No \(model.filter.title.lowercased()) here" : "No matches"
            )
        case .loaded:
            HStack(spacing: 0) {
                list.frame(width: 340)
                CheeseDivider(axis: .vertical)
                preview
            }
        }
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: DesignTokens.Spacing.hairline) {
                    ForEach(Array(model.results.enumerated()), id: \.element.id) { index, item in
                        CheeseListRow(symbol: item.symbol, title: item.title, isSelected: index == model.selection) {
                            if index < 9 {
                                Text("⌘\(index + 1)")
                                    .font(DesignTokens.Typography.keycap)
                            }
                        }
                        .id(item.id)
                        .onTapGesture(count: 2) { model.perform(.copy(number: index + 1)) }
                        .simultaneousGesture(TapGesture().onEnded { model.selection = index })
                        .accessibilityAddTraits(index == model.selection ? [.isButton, .isSelected] : .isButton)
                    }
                }
                .padding(DesignTokens.Spacing.xSmall)
            }
            .onChange(of: model.selectedItem?.id) { _, id in
                if let id { proxy.scrollTo(id) }
            }
        }
    }

    @ViewBuilder private var preview: some View {
        if let item = model.selectedItem {
            let isCut = item.text.count > Self.previewLimit
            ScrollView {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
                    if let time = item.time {
                        Text(time.formatted(.relative(presentation: .named)))
                            .font(DesignTokens.Typography.caption)
                            .foregroundStyle(.secondary)
                    }
                    Text(verbatim: isCut ? String(item.text.prefix(Self.previewLimit)) + "…" : item.text)
                        .font(item.kind == .reply && item.time != nil ? DesignTokens.Typography.secondary : DesignTokens.Typography.code)
                    if isCut {
                        Text("The preview ends here. Copying takes all of it.")
                            .font(DesignTokens.Typography.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(DesignTokens.Spacing.large)
            }
            .id(item.id)
        }
    }

    @ViewBuilder private func blocked(_ reading: TerminalReading) -> some View {
        switch reading {
        case .text, .noTerminal:
            CheeseEmptyState(symbol: "terminal", title: "No terminal app is open")
        case .needsAccessibility:
            CheeseEmptyState(
                symbol: "lock", title: "Cheese needs Accessibility",
                detail: "It lets Cheese read this terminal's text."
            ) {
                Button("Allow Access…") { actions.openAccessibility() }
            }
        case let .automationDenied(app):
            CheeseEmptyState(
                symbol: "lock", title: "Cheese can't read \(app.name)",
                detail: "Allow Cheese to control \(app.name) in Automation settings."
            ) {
                Button("Open Settings") { actions.openAutomationSettings() }
            }
        case let .needsEditorSetting(app, setting):
            CheeseEmptyState(
                symbol: "terminal", title: "Couldn't read any text from \(app.name)'s terminal",
                detail: "Make sure its terminal is open. If it is, add this line to \(app.name)'s settings.json:\n\(setting)\n"
                    + "It can make the terminal slower. Remove the line to undo it."
            ) {
                Button("Copy Line") { actions.copyEditorSetting(setting) }
            }
        case let .unreadable(app):
            CheeseEmptyState(symbol: "exclamationmark.triangle", title: "Couldn't read any text from \(app.name)")
        }
    }
}
