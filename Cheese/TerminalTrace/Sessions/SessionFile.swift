import Foundation

/// A value from a session file. Looking up something that isn't there, or isn't the expected type, gives nil.
struct SessionValue {
    private let raw: Any?

    init(_ raw: Any?) {
        self.raw = raw
    }

    /// Nil when the line isn't a whole JSON object: cut off, half-written or something else entirely.
    init?(line: Data) {
        guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { return nil }
        raw = object
    }

    subscript(key: String) -> SessionValue {
        SessionValue((raw as? [String: Any])?[key])
    }

    var string: String? { raw as? String }
    var int: Int? { raw as? Int }
    var isTrue: Bool { raw as? Bool == true }
    var isObject: Bool { raw is [String: Any] }
    var array: [SessionValue] { (raw as? [Any])?.map(SessionValue.init) ?? [] }
    var strings: [String] { raw as? [String] ?? [] }

    /// An ISO 8601 time, with or without fractions of a second.
    var date: Date? {
        guard let string else { return nil }
        return (try? Date(string, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
            ?? (try? Date(string, strategy: .iso8601))
    }

    /// Text given as a string or as a list of parts with a `text` each.
    var joinedText: String {
        string ?? array.compactMap { $0["text"].string }.joined(separator: "\n")
    }
}

/// Reads JSON Lines files that another program may be writing to.
enum SessionFile {
    /// Sessions grow to tens of megabytes; the end holds what was just said.
    static let tailLimit = 4 * 1024 * 1024
    /// How far to look for the line that names the working folder.
    static let headLimit = 256 * 1024

    /// The whole objects in the last `limit` bytes, oldest first.
    static func tail(of file: URL, limit: Int = tailLimit) throws -> [SessionValue] {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let size = try handle.seekToEnd()
        let start = size > UInt64(limit) ? size - UInt64(limit) : 0
        try handle.seek(toOffset: start)
        var data = try handle.read(upToCount: limit) ?? Data()
        if start > 0 {
            // The first line is almost certainly cut.
            guard let newline = data.firstIndex(of: newline) else { return [] }
            data = data[data.index(after: newline)...]
        }
        return objects(in: data)
    }

    /// What `find` first returns for the objects at the start of a file.
    static func firstInHead<Found>(of file: URL, limit: Int = headLimit, _ find: (SessionValue) -> Found?) -> Found? {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        let data = (try? handle.read(upToCount: limit)) ?? Data()
        for line in data.split(separator: newline) {
            if let object = SessionValue(line: Data(line)), let found = find(object) { return found }
        }
        return nil
    }

    private static let newline = UInt8(ascii: "\n")

    private static func objects(in data: Data) -> [SessionValue] {
        data.split(separator: newline).compactMap { line in
            autoreleasepool { SessionValue(line: Data(line)) }
        }
    }

    /// The files with their last change, newest first. Missing ones are left out.
    static func newest(_ files: [URL], limit: Int) -> [(file: URL, changed: Date)] {
        let dated = files.compactMap { file -> (file: URL, changed: Date)? in
            guard let values = try? file.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey]),
                  values.isRegularFile == true, let changed = values.contentModificationDate else { return nil }
            return (file, changed)
        }
        return Array(dated.sorted { $0.changed > $1.changed }.prefix(limit))
    }

    static func contents(of folder: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey]
        )) ?? []
    }
}
