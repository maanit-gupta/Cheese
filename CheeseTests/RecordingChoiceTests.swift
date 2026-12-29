import Foundation
import Synchronization
import Testing
@testable import Cheese

/// Real files, a Trash of its own, and operations that fail on request.
final class FakeRecordingFiles: RecordingFileHandling {
    struct Refused: Error {}
    private struct State {
        var trashed: [URL] = []
        var refusesTrash: [String] = []
        var failingMoves: [Int] = []
        var moves = 0
    }

    let trashFolder = FileManager.default.temporaryDirectory.appending(path: "CheeseTestTrash-\(UUID().uuidString)")
    private let system = SystemRecordingFiles()
    private let state = Mutex(State())

    var trashed: [URL] { state.withLock { $0.trashed } }

    /// The nth moves (from 1) that fail.
    func failMoves(_ numbers: Int...) { state.withLock { $0.failingMoves = numbers } }
    func refuseToTrash(_ names: String...) { state.withLock { $0.refusesTrash = names } }

    func exists(_ url: URL) -> Bool { system.exists(url) }
    func size(of url: URL) -> Int64? { system.size(of: url) }
    func remove(_ url: URL) throws { try system.remove(url) }

    func move(_ url: URL, to destination: URL) throws {
        let fails = state.withLock {
            $0.moves += 1
            return $0.failingMoves.contains($0.moves)
        }
        if fails { throw Refused() }
        try system.move(url, to: destination)
    }

    func trash(_ url: URL) throws -> URL? {
        if state.withLock({ $0.refusesTrash.contains(url.lastPathComponent) }) { throw Refused() }
        try FileManager.default.createDirectory(at: trashFolder, withIntermediateDirectories: true)
        let destination = trashFolder.appending(path: url.lastPathComponent)
        try system.move(url, to: destination)
        state.withLock { $0.trashed.append(destination) }
        return destination
    }
}

@MainActor
final class RecordingChoiceTests {
    let files = FakeRecordingFiles()
    let root = FileManager.default.temporaryDirectory.appending(path: "CheeseChoiceTests-\(UUID().uuidString)")
    let saveFolder: URL
    let temporary: URL
    let full: URL
    let small: URL
    var problems: [String] = []

    init() throws {
        saveFolder = root.appending(path: "Desktop")
        temporary = root.appending(path: "CheeseRecording-1")
        full = saveFolder.appending(path: "Clip.mp4")
        small = temporary.appending(path: "Space Saver.mp4")
        for folder in [saveFolder, temporary] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        try Data("full quality".utf8).write(to: full)
        try Data("small".utf8).write(to: small)
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
        try? FileManager.default.removeItem(at: files.trashFolder)
    }

    private func makeChoice() -> RecordingChoice {
        RecordingChoice(url: full, spaceSaver: small, files: files) { [weak self] in self?.problems.append($0) }
    }

    private func text(_ url: URL) throws -> String { String(decoding: try Data(contentsOf: url), as: UTF8.self) }

    /// Nothing but the recording is left in the save folder.
    private var savedNames: [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: saveFolder.path(percentEncoded: false))) ?? []
    }

    @Test func asksWithBothSizes() {
        let choice = makeChoice()
        #expect(choice.kept == nil)
        #expect(choice.fullSize == 12 && choice.spaceSaverSize == 5)
        #expect(files.exists(full) && files.exists(small))
        #expect(RecordingChoice.sizeText(142_300_000).contains("MB"))
        #expect(RecordingChoice.sizeText(300_000).contains("MB"))
    }

    @Test func spaceSaverTakesTheNameAndFullGoesToTheTrash() async throws {
        let choice = makeChoice()
        await choice.keep(.spaceSaver)
        #expect(choice.kept == .spaceSaver)
        #expect(choice.url == full)
        #expect(try text(full) == "small")
        #expect(savedNames == ["Clip.mp4"])
        #expect(files.trashed.map(\.lastPathComponent) == ["Clip.mp4"])
        #expect(try text(files.trashed[0]) == "full quality")
        #expect(!files.exists(temporary))
        #expect(problems.isEmpty)
    }

    @Test func fullQualityStaysAndTheSmallOneGoesToTheTrash() async throws {
        let choice = makeChoice()
        await choice.keep(.full)
        #expect(choice.kept == .full)
        #expect(try text(full) == "full quality")
        #expect(files.trashed.map(\.lastPathComponent) == ["Clip (Space Saver).mp4"])
        #expect(!files.exists(temporary))
        #expect(problems.isEmpty)
    }

    @Test func noChoiceKeepsFullAndOnlyTheFirstDecisionCounts() async throws {
        let choice = makeChoice()
        await choice.settle()
        await choice.keep(.spaceSaver)
        #expect(choice.kept == .full)
        #expect(try text(full) == "full quality")
    }

    @Test func closingWhileSpaceSaverIsPutInPlaceDoesNotUndoIt() async throws {
        let choice = makeChoice()
        async let kept: Void = choice.keep(.spaceSaver)
        async let closed: Void = choice.settle()
        _ = await (kept, closed)
        // Whichever call came first decided; the files agree with it.
        #expect(try text(full) == (choice.kept == .spaceSaver ? "small" : "full quality"))
        #expect(files.trashed.count == 1)
        #expect(!choice.isWorking)
    }

    @Test func withoutASmallFileThereIsNothingToChoose() async {
        let choice = RecordingChoice(url: full, loss: .lowDiskSpace, files: files)
        #expect(choice.kept == .full)
        #expect(choice.lossText != nil)
        await choice.keep(.spaceSaver)
        #expect(choice.kept == .full)
        #expect(RecordingChoice(url: full, files: files).lossText == nil)
    }

    @Test(arguments: ["full quality", "even longer than the full one", ""])
    func aSmallFileThatIsNotSmallerIsRemoved(contents: String) throws {
        try Data(contents.utf8).write(to: small)
        let choice = makeChoice()
        #expect(choice.kept == .full)
        #expect(!files.exists(temporary))
        #expect(files.trashed.isEmpty)
        #expect(files.exists(full))
    }

    /// The move into the save folder (1) or onto the final name (2) fails.
    @Test(arguments: [1, 2]) func aFailedMoveKeepsFullQuality(number: Int) async throws {
        files.failMoves(number)
        let choice = makeChoice()
        await choice.keep(.spaceSaver)
        #expect(choice.kept == .full)
        #expect(choice.url == full)
        #expect(try text(full) == "full quality")
        #expect(savedNames == ["Clip.mp4"])
        #expect(files.trashed.last?.lastPathComponent == "Clip (Space Saver).mp4")
        #expect(problems == ["Couldn’t keep the Space Saver version. Full quality is kept."])
    }

    @Test func aFullFileThatCantBeTrashedIsKept() async throws {
        files.refuseToTrash("Clip.mp4")
        let choice = makeChoice()
        await choice.keep(.spaceSaver)
        #expect(choice.kept == .full)
        #expect(try text(full) == "full quality")
        #expect(savedNames == ["Clip.mp4"])
        #expect(problems.count == 1)
    }

    @Test func aFullFileStuckInTheTrashIsStillFound() async throws {
        files.failMoves(2, 3)
        let choice = makeChoice()
        await choice.keep(.spaceSaver)
        #expect(choice.kept == .full)
        #expect(try text(choice.url) == "full quality")
        #expect(problems.first?.hasSuffix("is in the Trash.") == true)
    }

    @Test func aSmallFileThatCantBeTrashedIsSaid() async throws {
        files.refuseToTrash("Clip (Space Saver).mp4")
        let choice = makeChoice()
        await choice.keep(.full)
        #expect(choice.kept == .full)
        #expect(try text(full) == "full quality")
        #expect(problems.count == 1)
    }

    @Test func aFullFileMovedAwayInFinderIsLeftAlone() async throws {
        let choice = makeChoice()
        let elsewhere = root.appending(path: "Moved.mp4")
        try FileManager.default.moveItem(at: full, to: elsewhere)
        await choice.keep(.spaceSaver)
        #expect(choice.kept == .spaceSaver)
        #expect(try text(full) == "small")
        #expect(try text(elsewhere) == "full quality")
    }

    @Test func onlyRecorderFoldersAreRemoved() {
        RecordingChoice.removeTemporaryFolder(of: full)
        #expect(files.exists(full))
    }

    @Test func theWebcamStartsSmallUnlessASizeWasChosen() throws {
        let suite = "RecordingChoiceTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(WebcamBubble.storedSize(in: defaults) == .small)
        #expect(WebcamBubble.defaultSize.points == 120)
        defaults.set(WebcamBubble.Size.medium.rawValue, forKey: PreferenceKey.webcamSize)
        #expect(WebcamBubble.storedSize(in: defaults) == .medium)
    }
}
