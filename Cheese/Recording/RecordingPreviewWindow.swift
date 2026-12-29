import AVKit
import AppKit
import SwiftUI
import os

/// Shrink Video from the Files module, for the preview's Shrink button.
struct RecordingShrinker {
    /// False while the Files module is off.
    var isAvailable: @MainActor () -> Bool
    /// Makes a smaller copy beside the recording and returns when that's done.
    var shrink: @MainActor (URL) async -> Void
}

/// Shows a finished recording: plays an MP4 (with Trim) or an animated GIF, with Copy, Show in
/// Finder, Export as GIF, Shrink and Delete. A recording with two versions asks which one to keep first.
@MainActor
final class RecordingPreviewWindow {
    private var windows: [ObjectIdentifier: NSWindow] = [:]
    private var closeObservers: [ObjectIdentifier: NSObjectProtocol] = [:]
    private let shrinker: RecordingShrinker?

    init(shrinker: RecordingShrinker? = nil) {
        self.shrinker = shrinker
    }

    func show(_ choice: RecordingChoice, format: RecordingFormat) {
        let visible = (Screens.underMouse ?? NSScreen.main)?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
        let size = CGSize(width: min(900, visible.width * 0.7), height: min(620, visible.height * 0.75))
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = choice.url.lastPathComponent
        window.isReleasedWhenClosed = false
        let model = RecordingPreviewModel(choice: choice, format: format, shrinker: shrinker) { [weak window] in window?.performClose(nil) }
        window.contentViewController = NSHostingController(rootView: RecordingPreviewView(model: model))
        window.setContentSize(size)
        window.center()

        let id = ObjectIdentifier(window)
        closeObservers[id] = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                model.player?.pause()
                Task { await choice.settle() }
                self?.windows[id] = nil
                if let observer = self?.closeObservers.removeValue(forKey: id) {
                    NotificationCenter.default.removeObserver(observer)
                }
            }
        }
        windows[id] = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }
}

@MainActor
@Observable
final class RecordingPreviewModel {
    let choice: RecordingChoice
    let format: RecordingFormat
    let player: AVPlayer?
    var isWorking = false
    private(set) var isShrinking = false
    @ObservationIgnored weak var playerView: AVPlayerView?
    @ObservationIgnored private let shrinker: RecordingShrinker?
    @ObservationIgnored private let close: () -> Void

    init(choice: RecordingChoice, format: RecordingFormat, shrinker: RecordingShrinker? = nil, close: @escaping () -> Void) {
        self.choice = choice
        self.format = format
        self.shrinker = shrinker
        self.close = close
        player = format == .mp4 ? AVPlayer(url: choice.url) : nil
    }

    var url: URL { choice.url }
    /// Everything that acts on the file waits until a version is kept.
    var isChosen: Bool { choice.kept != nil }

    /// Only for a kept Full quality movie: Space Saver already is what Shrink makes.
    var offersShrink: Bool {
        format == .mp4 && choice.kept == .full && shrinker?.isAvailable() == true
    }

    /// The smaller copy is saved beside the recording, which stays as it is.
    func shrink() async {
        guard offersShrink, !isShrinking, !isWorking, let shrinker else { return }
        isShrinking = true
        await shrinker.shrink(url)
        isShrinking = false
    }

    func keep(_ version: RecordingVersion) {
        Task {
            await choice.keep(version)
            guard choice.kept == .spaceSaver, let player else { return }
            // The file at that path is a different one now.
            let time = player.currentTime()
            player.replaceCurrentItem(with: AVPlayerItem(url: choice.url))
            await player.seek(to: time)
        }
    }

    func copy() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([url as NSURL])
        CheeseToast.show("Recording copied")
    }

    func showInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func delete() {
        player?.pause()
        NSWorkspace.shared.recycle([url]) { _, error in
            if let error {
                Logger.recording.error("Couldn't move the recording to the Trash: \(error.localizedDescription, privacy: .public)")
            }
        }
        close()
    }

    func exportGIF() {
        guard !isWorking else { return }
        isWorking = true
        CheeseToast.show("Making GIF…", systemImage: "photo.stack")
        let source = url
        let folder = url.deletingLastPathComponent()
        let base = url.deletingPathExtension().lastPathComponent
        let settings = GIFSettings.stored(in: .standard)
        Task {
            let fileManager = FileManager.default
            var output = folder.appending(path: "\(base).gif")
            var counter = 2
            while fileManager.fileExists(atPath: output.path(percentEncoded: false)) {
                output = folder.appending(path: "\(base) (\(counter)).gif")
                counter += 1
            }
            do {
                try await GIFEncoder.makeGIF(from: source, to: output, settings: settings)
                let made = output
                CheeseToast.show("Saved \(made.lastPathComponent)", action: CheeseToast.Action(title: "Show") {
                    NSWorkspace.shared.activateFileViewerSelecting([made])
                })
            } catch {
                CheeseToast.show("Couldn't make the GIF", systemImage: "exclamationmark.triangle.fill")
            }
            isWorking = false
        }
    }

    /// AVKit's trim bar; keeping the trimmed part replaces the file.
    func trim() {
        guard let playerView, playerView.canBeginTrimming else { return }
        playerView.beginTrimming { [weak self] result in
            guard result == .okButton else { return }
            MainActor.assumeIsolated { self?.saveTrim() }
        }
    }

    private func saveTrim() {
        guard let item = player?.currentItem else { return }
        let start = item.reversePlaybackEndTime.isValid ? item.reversePlaybackEndTime : .zero
        let end = item.forwardPlaybackEndTime.isValid ? item.forwardPlaybackEndTime : item.duration
        guard end > start else { return }
        isWorking = true
        let asset = item.asset
        let url = url
        Task {
            let trimmed = url.deletingLastPathComponent().appending(path: ".\(UUID().uuidString).mp4")
            do {
                guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else {
                    throw RecordingError.export("Couldn't trim the recording")
                }
                export.timeRange = CMTimeRange(start: start, end: end)
                try await export.export(to: trimmed, as: .mp4)
                _ = try FileManager.default.replaceItemAt(url, withItemAt: trimmed)
                player?.replaceCurrentItem(with: AVPlayerItem(url: url))
                CheeseToast.show("Recording trimmed")
            } catch {
                try? FileManager.default.removeItem(at: trimmed)
                Logger.recording.error("Trimming failed: \(error.localizedDescription, privacy: .public)")
                CheeseToast.show("Couldn't trim the recording", systemImage: "exclamationmark.triangle.fill")
            }
            isWorking = false
        }
    }
}

private struct RecordingPreviewView: View {
    let model: RecordingPreviewModel

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if let player = model.player {
                    PlayerView(player: player, model: model, showsShareButton: model.isChosen)
                } else {
                    AnimatedImageView(url: model.url)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.black)
            CheeseDivider()
            if !model.isChosen {
                RecordingChoiceBar(choice: model.choice, keep: model.keep)
                CheeseDivider()
            } else if let lossText = model.choice.lossText {
                Text(lossText)
                    .font(DesignTokens.Typography.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding([.horizontal, .top], DesignTokens.Spacing.large)
            }
            HStack(spacing: DesignTokens.Spacing.small) {
                if model.format == .mp4 {
                    Button("Trim", systemImage: "scissors", action: model.trim)
                        .disabled(model.isWorking || model.isShrinking || !model.isChosen)
                }
                Button("Copy", systemImage: "doc.on.doc", action: model.copy)
                    .keyboardShortcut("c")
                    .disabled(!model.isChosen)
                Button("Show in Finder", systemImage: "folder", action: model.showInFinder)
                if model.format == .mp4 {
                    Button("Export as GIF", systemImage: "photo.stack", action: model.exportGIF)
                        .disabled(model.isWorking || !model.isChosen)
                }
                if model.offersShrink {
                    Button(model.isShrinking ? "Shrinking…" : "Shrink", systemImage: ToolID.shrinkVideo.symbol) {
                        Task { await model.shrink() }
                    }
                    .disabled(model.isWorking || model.isShrinking)
                    .help("Save a smaller copy beside this recording")
                }
                Spacer()
                if model.isWorking || model.isShrinking {
                    ProgressView().controlSize(.small)
                }
                Button("Delete", systemImage: "trash", role: .destructive, action: model.delete)
                    .disabled(model.isShrinking || !model.isChosen)
            }
            .padding(DesignTokens.Spacing.large)
        }
    }
}

/// "Which version do you want to keep?", with each one's real size.
struct RecordingChoiceBar: View {
    let choice: RecordingChoice
    let keep: (RecordingVersion) -> Void

    var body: some View {
        HStack(spacing: DesignTokens.Spacing.small) {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.hairline) {
                Text("Which version do you want to keep?")
                    .font(DesignTokens.Typography.heading)
                Text("Space Saver makes small text slightly softer. The other version goes to the Trash.")
                    .font(DesignTokens.Typography.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: DesignTokens.Spacing.small)
            if choice.isWorking {
                ProgressView().controlSize(.small)
            }
            button("Full quality", size: choice.fullSize, version: .full)
            button("Space Saver", size: choice.spaceSaverSize, version: .spaceSaver)
        }
        .padding(DesignTokens.Spacing.large)
    }

    private func button(_ title: String, size: Int64, version: RecordingVersion) -> some View {
        Button { keep(version) } label: {
            VStack(spacing: DesignTokens.Spacing.hairline) {
                Text(title)
                Text(RecordingChoice.sizeText(size))
                    .font(DesignTokens.Typography.numeric)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, DesignTokens.Spacing.xxSmall)
        }
        .fixedSize()
        .disabled(choice.isWorking)
        .accessibilityLabel("Keep \(title), \(RecordingChoice.sizeText(size))")
    }
}

private struct PlayerView: NSViewRepresentable {
    let player: AVPlayer
    let model: RecordingPreviewModel
    let showsShareButton: Bool

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.player = player
        view.controlsStyle = .floating
        view.showsSharingServiceButton = showsShareButton
        model.playerView = view
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
        view.showsSharingServiceButton = showsShareButton
    }
}

private struct AnimatedImageView: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> NSImageView {
        let view = NSImageView()
        view.image = NSImage(contentsOf: url)
        view.animates = true
        view.imageScaling = .scaleProportionallyUpOrDown
        return view
    }

    func updateNSView(_ view: NSImageView, context: Context) {}
}
