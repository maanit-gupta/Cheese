import Darwin
import Foundation

struct SystemTerminalTabInspector: TerminalTabInspecting {
    func frontTabDevice() -> String? {
        let source = #"tell application id "com.apple.Terminal" to return tty of selected tab of front window"#
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        return error == nil ? result?.stringValue : nil
    }

    func aiTools(onDevice device: String) -> [RunningAITool] {
        // One tool can start another, so the oldest is the one the user is talking to.
        Self.processes(onDevice: device).compactMap { pid in
            AITool(arguments: Self.arguments(of: pid)).map { RunningAITool(tool: $0, folder: Self.folder(of: pid)) }
        }
    }

    /// The processes attached to a terminal device, oldest first, without the ones paused with ⌃Z.
    static func processes(onDevice device: String) -> [pid_t] {
        var info = stat()
        guard stat(device, &info) == 0, info.st_mode & S_IFMT == S_IFCHR else { return [] }
        var query = [CTL_KERN, KERN_PROC, KERN_PROC_TTY, info.st_rdev]
        var size = 0
        guard sysctl(&query, UInt32(query.count), nil, &size, nil, 0) == 0, size > 0 else { return [] }
        let stride = MemoryLayout<kinfo_proc>.stride
        // A few more than counted, in case some start in between.
        var list = [kinfo_proc](repeating: kinfo_proc(), count: size / stride + 8)
        size = list.count * stride
        guard sysctl(&query, UInt32(query.count), &list, &size, nil, 0) == 0 else { return [] }
        return list.prefix(size / stride)
            .filter { Int32($0.kp_proc.p_stat) != SSTOP }
            .sorted {
                let (first, second) = ($0.kp_proc.p_un.__p_starttime, $1.kp_proc.p_un.__p_starttime)
                return (first.tv_sec, first.tv_usec) < (second.tv_sec, second.tv_usec)
            }
            .map(\.kp_proc.p_pid)
    }

    /// What a process was started with, its own name first. Empty for other users' processes.
    static func arguments(of pid: pid_t) -> [String] {
        var query = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&query, UInt32(query.count), nil, &size, nil, 0) == 0, size > 0 else { return [] }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctl(&query, UInt32(query.count), &bytes, &size, nil, 0) == 0 else { return [] }
        return arguments(from: bytes.prefix(size))
    }

    /// The kernel's layout: the argument count, the program's path, padding, then the arguments and the
    /// environment, each ending in a zero byte. Only the arguments are read.
    static func arguments(from bytes: ArraySlice<UInt8>) -> [String] {
        let countSize = MemoryLayout<Int32>.size
        guard bytes.count > countSize else { return [] }
        let count = bytes.prefix(countSize).reversed().reduce(0) { $0 << 8 | Int($1) }
        let rest = bytes.dropFirst(countSize).drop { $0 != 0 }.drop { $0 == 0 }
        return rest.split(separator: 0, maxSplits: max(count, 0), omittingEmptySubsequences: false)
            .prefix(count)
            .map { String(decoding: $0, as: UTF8.self) }
    }

    static func folder(of pid: pid_t) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: &info.pvi_cdir.vip_path) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
        return path.isEmpty ? nil : path
    }
}
