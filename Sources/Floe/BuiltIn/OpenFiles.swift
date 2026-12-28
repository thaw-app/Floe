//
//  OpenFiles.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Algorithms
import Darwin
import Foundation

/// `using` and a path lists the processes that have a file, or anything in a folder or on a disk, open. macOS
/// answers only about the user's own processes, so nothing found does not mean nobody has it open.
nonisolated enum OpenFiles {
    static let keyword = "using"
    /// How many rows the list shows; in a home folder nearly everything has something open.
    static let rowLimit = 50
    /// How many programs a line names before it counts the rest.
    static let namedLimit = 3
    /// How long the processes are asked for. What was found by then is the answer.
    static let timeLimit = Duration.seconds(4)

    struct Answer: Equatable, Sendable {
        var pids: Set<Int32> = []
        /// False when the time ran out before every process was asked.
        var isComplete = true
    }

    /// The path typed after the keyword. Nil for any other text, so "using swift" stays an ordinary search.
    static func path(typed text: String) -> String? {
        guard text.hasPrefix("/") || text == "~" || text.hasPrefix("~/") else { return nil }
        let path = (text as NSString).expandingTildeInPath
        return path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
    }

    /// What is typed to list who has a file open, as the action on the file does it.
    static func query(for url: URL) -> String {
        let path = (url.path as NSString).abbreviatingWithTildeInPath
        // A search leaves out the spaces it ends with. A slash after them keeps those that belong to the name.
        return keyword + " " + path + (path.last?.isWhitespace == true ? "/" : "")
    }

    /// Whether an open path is the one asked about, or inside it.
    static func isPath(_ open: String, in asked: String) -> Bool {
        open == asked || open.hasPrefix(asked.hasSuffix("/") ? asked : asked + "/")
    }

    /// The processes that have something at the paths open. `openPaths` hands over a process's open paths one at a
    /// time until it is answered with false, so no more of a process is read once it is known to be one.
    static func users(
        of paths: [String],
        pids: [Int32],
        isOutOfTime: @escaping () -> Bool,
        openPaths: (_ pid: Int32, _ visit: (String) -> Bool) -> Void
    ) -> Answer {
        var answer = Answer()
        for pid in pids {
            openPaths(pid) { open in
                if paths.contains(where: { isPath(open, in: $0) }) {
                    answer.pids.insert(pid)
                }
                if isOutOfTime() {
                    answer.isComplete = false
                }
                return answer.isComplete && !answer.pids.contains(pid)
            }
            if !answer.isComplete || isOutOfTime() {
                answer.isComplete = false
                break
            }
        }
        return answer
    }

    /// The same, asked of the Mac about every process, or the ones given. It takes up to a second or so, and ends
    /// early for a search that moved on.
    @concurrent
    static func users(of paths: [String], among pids: [Int32]? = nil) async -> Answer {
        let deadline = ContinuousClock.now + timeLimit
        var asked: [String] = []
        for path in paths {
            // A disk's own path has no links to follow, and is not looked at.
            guard disk(of: path) != path else {
                asked.append(path)
                continue
            }
            // The disk first, so that every path that leads to it waits for the same one.
            guard let disk = await DiskQuestions.shared.answer(about: "using \(path)", until: deadline, { disk(ledToBy: path) }),
                  let real = await DiskQuestions.shared.answer(about: "using \(disk ?? path)", until: deadline, { resolved(path) })
            else { return Answer(isComplete: false) }
            asked.append(real)
        }
        return users(
            of: asked,
            pids: pids ?? allPIDs(),
            isOutOfTime: { Task.isCancelled || ContinuousClock.now > deadline },
            openPaths: eachOpenPath
        )
    }

    private static func allPIDs() -> [Int32] {
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        return pids.prefix(max(0, count)).filter { $0 > 0 }
    }

    /// The disk a path is on, when it is one of those beside the startup disk.
    static func disk(of path: String) -> String? {
        let parts = (path as NSString).pathComponents
        return parts.count > 2 && parts[1] == "Volumes" ? "/Volumes/" + parts[2] : nil
    }

    /// The same for a path whose links may lead there. The links are only read, so that disk is not looked at.
    static func disk(ledToBy path: String, links: Int = 8) -> String? {
        var place = "/"
        let parts = (path as NSString).pathComponents.dropFirst()
        for (index, part) in zip(parts.indices, parts) where part != "." {
            let folder = place
            // Links before it were followed, so this is the folder it is really in.
            guard part != ".." else {
                place = (place as NSString).deletingLastPathComponent
                continue
            }
            place = (place as NSString).appendingPathComponent(part)
            if let disk = disk(of: place) {
                return disk
            }
            guard links > 0, let target = try? FileManager.default.destinationOfSymbolicLink(atPath: place) else { continue }
            let start = target.hasPrefix("/") ? target : (folder as NSString).appendingPathComponent(target)
            let rest = NSString.path(withComponents: [start] + parts[(index + 1)...])
            return disk(ledToBy: rest, links: links - 1)
        }
        return nil
    }

    /// The path as the system names an open file, with links followed. The disk it is on may never answer.
    static func resolved(_ path: String) -> String {
        guard let real = realpath(path, nil) else { return path }
        defer { free(real) }
        return String(cString: real)
    }

    /// The names of the programs, an app's helpers under the app's own, each once and in order.
    static func names(of processes: [RunningProcess]) -> [String] {
        let names = processes.map { process in
            process.bundlePath.map { (($0 as NSString).lastPathComponent as NSString).deletingPathExtension } ?? process.name
        }
        return names.uniqued().sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// The names as a line lists them, the ones past the limit as a count.
    static func list(_ names: [String]) -> String {
        guard names.count > namedLimit else { return names.formatted(.list(type: .and)) }
        let rest = String(localized: "\(names.count - namedLimit) more", bundle: .floe, comment: "The end of a list of apps, such as Preview, Terminal, Zed and 2 more.")
        return (names.prefix(namedLimit) + [rest]).formatted(.list(type: .and))
    }

    // MARK: Asking the system

    /// Hands over what a process has open: the folder it works in and the program it runs, its files, then the files
    /// it has mapped into memory, which are the slowest to ask for. Another user's process hands over nothing.
    private static func eachOpenPath(of pid: Int32, visit: (String) -> Bool) {
        var folder = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &folder, size) == size else { return }
        for place in [folder.pvi_cdir, folder.pvi_rdir] {
            if let path = text(of: place.vip_path), !visit(path) {
                return
            }
        }
        if eachFile(of: pid, visit: visit) {
            eachMappedFile(of: pid, visit: visit)
        }
    }

    /// False once visit wants no more.
    private static func eachFile(of pid: Int32, visit: (String) -> Bool) -> Bool {
        let stride = MemoryLayout<proc_fdinfo>.stride
        let size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard size > 0 else { return true }
        // Room for a few it opens meanwhile.
        var files = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(size) / stride + 16)
        let read = Int(proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &files, Int32(files.count * stride)))
        var info = vnode_fdinfowithpath()
        let infoSize = Int32(MemoryLayout<vnode_fdinfowithpath>.size)
        for file in files.prefix(max(0, read) / stride) where file.proc_fdtype == UInt32(PROX_FDTYPE_VNODE) {
            guard proc_pidfdinfo(pid, file.proc_fd, PROC_PIDFDVNODEPATHINFO, &info, infoSize) == infoSize, let path = text(of: info.pvip.vip_path) else { continue }
            if !visit(path) {
                return false
            }
        }
        return true
    }

    /// The program itself is among them, and a document an app maps instead of keeping it open.
    private static func eachMappedFile(of pid: Int32, visit: (String) -> Bool) {
        var region = proc_regionwithpathinfo()
        let size = Int32(MemoryLayout<proc_regionwithpathinfo>.size)
        var address: UInt64 = 0
        while proc_pidinfo(pid, PROC_PIDREGIONPATHINFO, address, &region, size) == size {
            // Memory that maps no file is visited with an empty path, so the time is looked at there too.
            if !visit(text(of: region.prp_vip.vip_path) ?? "") {
                return
            }
            let next = region.prp_prinfo.pri_address + region.prp_prinfo.pri_size
            guard next > address else { return }
            address = next
        }
    }

    /// The text in a C array of characters. Nil when it is empty.
    private static func text(of path: some Any) -> String? {
        withUnsafeBytes(of: path) { bytes in
            bytes.first == 0 ? nil : String(bytes: bytes.prefix { $0 != 0 }, encoding: .utf8)
        }
    }
}
