import Foundation
import os

/// The two versions of a finished recording.
enum RecordingVersion: Equatable, Sendable {
    case full
    case spaceSaver
}

/// The file operations behind choosing a version. A protocol so tests can make them fail.
protocol RecordingFileHandling: Sendable {
    func exists(_ url: URL) -> Bool
    func size(of url: URL) -> Int64?
    func move(_ url: URL, to destination: URL) throws
    /// Returns where the file is in the Trash.
    func trash(_ url: URL) throws -> URL?
    func remove(_ url: URL) throws
}

struct SystemRecordingFiles: RecordingFileHandling {
    func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
    }

    func size(of url: URL) -> Int64? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))
        return (attributes?[.size] as? NSNumber)?.int64Value
    }

    func move(_ url: URL, to destination: URL) throws {
        try FileManager.default.moveItem(at: url, to: destination)
    }

    func trash(_ url: URL) throws -> URL? {
        var trashed: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &trashed)
        return trashed as URL?
    }

    func remove(_ url: URL) throws {
        try FileManager.default.removeItem(at: url)
    }
}

/// A saved recording, and the choice between its Full quality and Space Saver versions.
///
/// The Full quality file is already in the save folder under its final name. The Space Saver one
/// waits in the recording's temporary folder until a version is kept; the other goes to the Trash.
@MainActor
@Observable
final class RecordingChoice {
    /// The recording. The same path whichever version is kept.
    private(set) var url: URL
    /// The version that was kept; nil while there's still a choice to make.
    private(set) var kept: RecordingVersion?
    /// A version is being put in place.
    private(set) var isWorking = false
    let fullSize: Int64
    let spaceSaverSize: Int64
    /// Why there's no Space Saver version although one was started.
    let loss: SpaceSaverLoss?

    @ObservationIgnored private let spaceSaver: URL?
    @ObservationIgnored private let files: any RecordingFileHandling
    @ObservationIgnored private let reportProblem: @MainActor (String) -> Void
    @ObservationIgnored private var work: Task<Void, Never>?

    /// There's a choice only when `spaceSaver` exists and is smaller; a useless one is removed.
    init(
        url: URL, spaceSaver: URL? = nil, loss: SpaceSaverLoss? = nil,
        files: any RecordingFileHandling = SystemRecordingFiles(),
        reportProblem: @escaping @MainActor (String) -> Void = { _ in }
    ) {
        self.url = url
        self.loss = loss
        self.files = files
        self.reportProblem = reportProblem
        let fullSize = files.size(of: url) ?? 0
        let smallSize = spaceSaver.flatMap { files.size(of: $0) } ?? 0
        self.fullSize = fullSize
        spaceSaverSize = smallSize
        if let spaceSaver, smallSize > 0, smallSize < fullSize {
            self.spaceSaver = spaceSaver
        } else {
            self.spaceSaver = nil
            kept = .full
            if let spaceSaver {
                Self.removeTemporaryFolder(of: spaceSaver, files: files)
            }
        }
    }

    /// Told to the user in the preview.
    var lossText: String? {
        switch loss {
        case .cannotKeepUp: "There’s no Space Saver version: this Mac couldn’t keep up with writing both."
        case .lowDiskSpace: "There’s no Space Saver version: the disk was running low on space."
        case .writingFailed: "There’s no Space Saver version: it couldn’t be written."
        case nil: nil
        }
    }

    static func sizeText(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useMB, .useGB]
        return formatter.string(fromByteCount: bytes)
    }

    /// Keeps `version` and puts the other in the Trash. Only the first call decides; later ones
    /// wait for it to finish.
    func keep(_ version: RecordingVersion) async {
        if let work {
            await work.value
            return
        }
        guard kept == nil, let spaceSaver else { return }
        isWorking = true
        let work = Task { [url, files] in
            let outcome = switch version {
            case .full: await Self.keepFull(url, spaceSaver: spaceSaver, files: files)
            case .spaceSaver: await Self.keepSpaceSaver(spaceSaver, insteadOf: url, files: files)
            }
            self.url = outcome.url
            kept = outcome.kept
            isWorking = false
            if let problem = outcome.problem {
                reportProblem(problem)
            }
        }
        self.work = work
        await work.value
    }

    /// Nothing was chosen (the preview closed, Cheese is quitting, another recording starts):
    /// Full quality stays.
    func settle() async {
        await keep(.full)
    }

    // MARK: Files

    private struct Outcome: Sendable {
        var url: URL
        var kept: RecordingVersion
        var problem: String?
    }

    @concurrent
    private static func keepFull(_ full: URL, spaceSaver: URL, files: any RecordingFileHandling) async -> Outcome {
        let isTrashed = trashSpaceSaver(spaceSaver, of: full, files: files)
        if isTrashed {
            removeTemporaryFolder(of: spaceSaver, files: files)
        }
        return Outcome(
            url: full, kept: .full,
            problem: isTrashed ? nil : "Full quality kept, but the Space Saver version couldn’t be moved to the Trash"
        )
    }

    /// The small file is brought next to the full one first, as that's the step likeliest to fail
    /// (another disk, no space), so the full file is only touched once the rest is quick.
    @concurrent
    private static func keepSpaceSaver(_ spaceSaver: URL, insteadOf full: URL, files: any RecordingFileHandling) async -> Outcome {
        let staged = full.deletingLastPathComponent().appending(path: ".\(UUID().uuidString).mp4")
        var trashed: URL?
        do {
            try files.move(spaceSaver, to: staged)
            // Missing when the user moved it away in Finder meanwhile.
            if files.exists(full) {
                trashed = try files.trash(full)
            }
            try files.move(staged, to: full)
            removeTemporaryFolder(of: spaceSaver, files: files)
            return Outcome(url: full, kept: .spaceSaver)
        } catch {
            Logger.recording.error("Couldn't keep the Space Saver version: \(error.localizedDescription, privacy: .public)")
            return recover(full: full, trashed: trashed, spaceSaver: spaceSaver, staged: staged, files: files)
        }
    }

    /// Puts the full file back if it had already gone to the Trash.
    private nonisolated static func recover(
        full: URL, trashed: URL?, spaceSaver: URL, staged: URL, files: any RecordingFileHandling
    ) -> Outcome {
        var url = full
        var problem = "Couldn’t keep the Space Saver version. Full quality is kept."
        if let trashed, !files.exists(full) {
            do {
                try files.move(trashed, to: full)
            } catch {
                Logger.recording.error("Couldn't take the recording out of the Trash: \(error.localizedDescription, privacy: .public)")
                url = trashed
                problem = "Couldn’t keep the Space Saver version. The Full quality recording is in the Trash."
            }
        }
        if files.exists(spaceSaver) {
            // The move to the save folder failed; what it left there is an incomplete copy.
            if files.exists(staged) { try? files.remove(staged) }
            if trashSpaceSaver(spaceSaver, of: full, files: files) {
                removeTemporaryFolder(of: spaceSaver, files: files)
            }
        } else if files.exists(staged), trashSpaceSaver(staged, of: full, files: files) {
            removeTemporaryFolder(of: spaceSaver, files: files)
        }
        return Outcome(url: url, kept: .full, problem: problem)
    }

    /// Under a name that can be recognised in the Trash.
    private nonisolated static func trashSpaceSaver(_ file: URL, of full: URL, files: any RecordingFileHandling) -> Bool {
        let name = full.deletingPathExtension().lastPathComponent + " (Space Saver).mp4"
        let named = file.deletingLastPathComponent().appending(path: name)
        do {
            if files.exists(named) {
                _ = try files.trash(file)
            } else {
                try files.move(file, to: named)
                _ = try files.trash(named)
            }
            return true
        } catch {
            Logger.recording.error("Couldn't move the Space Saver version to the Trash: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    /// Only ever a folder the recorder made.
    nonisolated static func removeTemporaryFolder(of movie: URL, files: any RecordingFileHandling = SystemRecordingFiles()) {
        let folder = movie.deletingLastPathComponent()
        guard folder.lastPathComponent.hasPrefix("CheeseRecording-") else { return }
        try? files.remove(folder)
    }
}
