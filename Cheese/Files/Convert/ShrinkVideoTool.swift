import Foundation
import SwiftUI

/// Makes a smaller MP4 of a video with the Space Saver settings screen recordings use.
/// Keeps the original, and only the original when the result wouldn't be smaller.
struct ShrinkVideoTool: FileTool {
    let id = ToolID.shrinkVideo
    var defaultOptions: NoOptions { NoOptions() }
    var hint: String? {
        "Makes an HEVC copy, at most \(RecordingOutputPlan.spaceSaverLongEdge) px and \(RecordingOutputPlan.framesPerSecond) fps, with mono sound. The original stays as it is. Some older devices can’t play HEVC."
    }

    func optionsView(options: Binding<NoOptions>, inputs: [URL]) -> some View {
        EmptyView()
    }

    func work(inputs: [URL], options: NoOptions) -> JobWork {
        .perFile(tool: id, inputs: inputs) { input, context in
            // Written elsewhere first, so an unfinished video never shows up beside the original.
            let folder = FileManager.default.temporaryDirectory.appending(path: "CheeseShrink-\(UUID().uuidString)", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            let shrunk = folder.appending(path: "Video.mp4")
            try await VideoShrinker.shrink(input, to: shrunk) { context.fileProgress($0) }

            let before = ImageFiles.fileSize(input)
            let after = ImageFiles.fileSize(shrunk)
            guard after < before else {
                context.note("\(input.lastPathComponent) is already as small as it gets; kept the original.")
                return
            }
            try Task.checkCancellation()
            // Moving never replaces a file.
            try FileManager.default.moveItem(at: shrunk, to: context.outputURL(for: input, suffix: "compressed", extension: "mp4"))
            context.note("\(input.lastPathComponent): \(FileSizeText.format(before)) → \(FileSizeText.format(after))")
        }
    }
}
