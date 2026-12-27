//
//  ProcessesTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Foundation
import Synchronization
import Testing

@MainActor
struct ProcessesTests {
    private let notch = RunningProcess(pid: 400, path: "/Users/me/Thaw/.build/debug/ThawNotch", memory: 80 << 20)
    private let thaw = RunningProcess(pid: 300, path: "/Applications/Thaw.app/Contents/MacOS/Thaw", memory: 200 << 20)
    private let helper = RunningProcess(pid: 310, path: "/Applications/Thaw.app/Contents/XPCServices/Capture.xpc/Contents/MacOS/Capture", memory: 30 << 20)
    private let finder = RunningProcess(pid: 200, path: "/System/Library/CoreServices/Finder.app/Contents/MacOS/Finder", memory: 150 << 20)

    @Test(arguments: [("kill thawnotch", "thawnotch"), ("Kill  Thaw Notch ", "Thaw Notch"), ("kill 400", "400")])
    func theKeywordAndANameAskForProcesses(query: String, name: String) {
        #expect(Processes.name(in: query) == name)
    }

    @Test(arguments: ["kill", "kill ", "killall thaw", "skill thaw", "thaw kill"])
    func anythingElseIsAnOrdinarySearch(query: String) {
        #expect(Processes.name(in: query) == nil)
    }

    @Test(arguments: [("port 3000", 3000), ("Port  8080 ", 8080), ("port 80", 80), ("port 65535", 65535)])
    func thePortKeywordAndANumberAskWhoListensThere(query: String, port: Int) {
        #expect(Processes.port(in: query) == port)
    }

    @Test(arguments: ["port", "port 3", "port 70000", "port abc", "port 30 00", "ports 3000", "3000"])
    func whatIsNoPortIsAnOrdinarySearch(query: String) {
        #expect(Processes.port(in: query) == nil)
    }

    @Test func theListenersOnAPortAreFoundOffTheMainThreadAndShownAsProcessRows() async {
        #expect(Processes.pids(in: "400\n300\n400\n\nnot a number\n") == [400, 300])
        var scope = PortSearchScope()
        scope.running = { [notch, thaw, finder] in [notch, thaw, finder] }
        let onMain = Mutex<Bool?>(nil)
        scope.listening = { port in
            onMain.withLock { $0 = pthread_main_np() != 0 }
            return port == 3000 ? [400] : []
        }
        #expect(scope.text(in: SearchContext(query: "port 3000")) == "3000")
        #expect(scope.text(in: SearchContext(query: "port authority")) == nil, "an ordinary search is left alone")
        #expect(scope.results(for: "3000", context: SearchContext(query: "port 3000")).isEmpty, "nothing is known at once")

        var found: [[String]] = []
        if let stream = scope.updates(for: "3000", context: SearchContext(query: "port 3000")) {
            for await rows in stream {
                found.append(rows.map(\.title))
            }
        }
        #expect(found == [["ThawNotch"]])
        #expect(onMain.withLock { $0 } == false)
        let unasked = scope.updates(for: "x", context: SearchContext(query: "port x"))
        #expect(unasked == nil)
        #expect(await Processes.listening(on: 1).isEmpty, "nothing listens on port 1, and asking is safe")
    }

    @Test func thePortsAreReadPerProcessEachOnceTheLowestFirst() {
        let printed = """
        p400
        f13
        n*:5173
        f15
        n[::1]:3000
        f16
        n127.0.0.1:3000
        p300
        f3
        n[fe80::1%lo0]:3000
        n*:*
        pjunk
        n*:9000
        """
        #expect(Processes.ports(in: printed) == [PortListener(pid: 300, port: 3000), PortListener(pid: 400, port: 3000), PortListener(pid: 400, port: 5173)])
        #expect(Processes.ports(in: "").isEmpty)
    }

    @Test func thePortWordAloneListsEveryPortWithItsProcessAndFolder() async throws {
        let match = try #require(RootSearch.scope(in: SearchContext(query: "Port "), scopes: RootSearch.standardScopes { [] }))
        #expect(match.scope.title == "Listening Ports")
        let one = RootSearch.scope(in: SearchContext(query: "port 3000"), scopes: RootSearch.standardScopes { [] })
        #expect(one?.scope.title == "Listening on the Port")
        #expect(RootSearch.scope(in: SearchContext(query: "port authority"), scopes: RootSearch.standardScopes { [] }) == nil)

        var scope = PortListSearchScope()
        scope.running = { [notch, thaw] in [notch, thaw] }
        scope.listening = { [PortListener(pid: 400, port: 3000), PortListener(pid: 999, port: 4000), PortListener(pid: 400, port: 5173), PortListener(pid: 300, port: 7000)] }
        scope.folder = { $0 == 400 ? "/srv/site" : nil }
        var rows: [RootItem] = []
        for await batch in try #require(scope.updates(for: "", context: SearchContext(query: "port"))) {
            rows = batch
        }
        #expect(rows.map(\.title) == ["ThawNotch", "ThawNotch", "Thaw"], "a process that is gone is left out")
        #expect(rows.map(\.id) == ["process:400:3000", "process:400:5173", "process:300:7000"])
        #expect(rows.map(\.rowLabel) == ["Port 3000 · /srv/site", "Port 5173 · /srv/site", "Port 7000 · \(Processes.label(for: thaw))"])
        #expect(rows.first?.shellAction?.title == "Quit", "the same actions as any process")
    }

    @Test func theFolderAProcessWorksInIsRead() {
        #expect(Processes.folder(of: getpid()) == FileManager.default.currentDirectoryPath)
        #expect(Processes.folder(of: -1) == nil)
    }

    @Test func theEndOfAProcessIsToldAndOneThatIsGoneIsNotWaitedFor() async throws {
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/cat")
        let input = Pipe()
        child.standardInput = input
        try child.run()
        // It ends by itself once its input does.
        let process = RunningProcess(pid: child.processIdentifier, path: "/bin/cat", memory: 0)
        #expect(Processes.whenEnded(RunningProcess(pid: process.pid, path: "/bin/other", memory: 0)) { /* not called */ } == nil, "the number is another's now")
        #expect(!Processes.end(RunningProcess(pid: process.pid, path: "/bin/other", memory: 0), force: true))
        #expect(child.isRunning, "nor is another's process ended")
        var stop: (() -> Void)?
        await withCheckedContinuation { ended in
            // Kept until the end, as Keep Awake does: the wait lasts as long as what calls it off is held.
            stop = Processes.whenEnded(process) { ended.resume() }
            #expect(stop != nil)
            try? input.fileHandleForWriting.close()
        }
        stop?()
        child.waitUntilExit()
        #expect(Processes.whenEnded(process) { /* not called */ } == nil)
        #expect(!Processes.end(process, force: true))
    }

    @Test func lsofFindsThisProcessListeningOnAPortOfItsOwn() async throws {
        let listener = socket(AF_INET, SOCK_STREAM, 0)
        try #require(listener >= 0)
        defer { close(listener) }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        // Port 0 lets the system pick a free one, read back after.
        let bound = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(listener, $0, length) == 0 && getsockname(listener, $0, &length) == 0 }
        }
        try #require(bound && listen(listener, 1) == 0)
        let port = Int(UInt16(bigEndian: address.sin_port))
        Processes.forget()
        #expect(await Processes.listening(on: port).contains(getpid()))
        #expect(await Processes.listening().contains(PortListener(pid: getpid(), port: port)))
    }

    @Test func thoseNamedSoComeFirstThenThoseThatOnlyRunFromThere() {
        let all = [finder, helper, notch, thaw]
        #expect(Processes.matching("thaw", in: all, excluding: 1).map(\.pid) == [300, 400, 310], "by name and memory, then the helper inside Thaw.app")
        #expect(Processes.matching("THAWNOTCH", in: all, excluding: 1).map(\.pid) == [400])
        #expect(Processes.matching("thaw", in: all, excluding: 300).map(\.pid) == [400, 310], "never the launcher itself")
        #expect(Processes.matching("nothing", in: all, excluding: 1).isEmpty)
        let many = (0 ..< 20).map { RunningProcess(pid: 1000 + $0, path: "/usr/bin/node", memory: UInt64($0)) }
        #expect(Processes.matching("node", in: many, excluding: 1).count == Processes.limit)
        #expect(Processes.matching("launchd", in: [RunningProcess(pid: 1, path: "/sbin/launchd", memory: 1)], excluding: 99).isEmpty, "the first process is not offered")
    }

    @Test func aProcessSaysItsNameItsAppAndWhatTellsItApart() {
        #expect(notch.name == "ThawNotch")
        #expect(notch.bundlePath == nil)
        #expect(helper.bundlePath == "/Applications/Thaw.app")
        #expect(Processes.label(for: RunningProcess(pid: 42, path: "/bin/x", memory: 0)).hasPrefix("PID 42 · "))
        let item = RootItem.process(notch)
        #expect(item.id == "process:400")
        #expect(item.title == "ThawNotch")
        #expect(item.kind == "Process")
        #expect(item.rowLabel == Processes.label(for: notch))
        #expect(item.isScopeResult, "found just now: no favorite, no usage record")
    }

    @Test func theRunningListHasThisProcessInIt() {
        Processes.forget()
        let running = Processes.running()
        let own = running.first { $0.pid == getpid() }
        #expect(own != nil)
        #expect((own?.memory ?? 0) > 0)
        #expect(own?.path.hasPrefix("/") == true)
    }

    @Test func theScopeListsMatchesAndIsAmongTheScopesTheSearchKnows() {
        var scope = ProcessSearchScope()
        scope.running = { [notch, thaw, finder] in [notch, thaw, finder] }
        #expect(scope.results(for: "thaw", context: SearchContext(query: "kill thaw")).map(\.title) == ["Thaw", "ThawNotch"])
        #expect(scope.text(in: SearchContext(query: "kill thaw")) == "thaw")
        #expect(scope.text(in: SearchContext(query: "thaw")) == nil)
        #expect(scope.title == "Running Processes")
        let keywords = RootSearch.standardScopes { [] }.map(\.keyword)
        #expect(keywords.contains("kill") && keywords.contains("port"))
    }

    @Test func returnAsksAProcessToQuitAndTheActionForcesIt() {
        let defaults = MemoryDefaults()
        let model = LauncherModel(settings: AppSettings(defaults: defaults), usage: UsageStore(defaults: defaults), snapshot: CatalogSnapshot(apps: [], commands: []))
        model.features.receipts.store = ReceiptStore(file: FileManager.default.temporaryDirectory.appendingPathComponent("floe-receipts-\(UUID().uuidString).json"))
        var ended: [String] = []
        var refuse = false
        model.features.shell.environment.endProcess = { process, force in
            ended.append("\(process.pid) \(force ? "forced" : "asked")")
            return !refuse
        }
        var said: [String] = []
        model.panelHost.showHUD = { said.append($0) }
        let item = RootItem.process(notch)

        #expect(model.primaryActionTitle(for: item) == "Quit")
        #expect(model.rootActions(for: item).map { $0?.title ?? "-" } == ["Quit", "Force Quit…", "-", "Show in Finder", "Copy Process ID"])
        model.activate(item)
        model.features.shell.environment.confirmsForceQuit = { _, _ in }
        model.rootActions(for: item)[1]?.run()
        #expect(ended == ["400 asked"], "a no to the question ends nothing")
        model.features.shell.environment.confirmsForceQuit = { _, goAhead in goAhead() }
        model.rootActions(for: item)[1]?.run()
        refuse = true
        model.activate(item)
        #expect(ended == ["400 asked", "400 forced", "400 asked"])
        #expect(said == ["Quitting ThawNotch", "Forced ThawNotch to quit", "Couldn't quit ThawNotch"])
    }

    @Test func theListIsReadAgainOnceAProcessHasEnded() {
        let settings = AppSettings(defaults: MemoryDefaults(), savesAfterEdits: false)
        let rows = ShellRows(settings: settings)
        var waiting: [@MainActor () -> Void] = []
        var calledOff = 0
        var reads = 0
        rows.environment.endProcess = { _, _ in true }
        rows.environment.whenEnded = { _, then in
            waiting.append(then)
            return { calledOff += 1 }
        }
        rows.host.refresh = { reads += 1 }

        rows.end(notch, force: false)
        #expect(reads == 0, "it is still running")
        rows.end(RunningProcess(pid: notch.pid, path: notch.path, memory: notch.memory + 1), force: true)
        #expect(calledOff == 1, "one wait for each process, whatever memory it holds by then")
        waiting.last?()
        #expect(reads == 1)

        rows.environment.whenEnded = { _, _ in nil }
        rows.end(notch, force: false)
        #expect(reads == 2, "one that is gone already is not waited for")
        rows.environment.endProcess = { _, _ in false }
        rows.end(notch, force: false)
        #expect(reads == 3, "nor one that could not be asked because it had ended")
    }

    @Test func aProcessThatEndedLeavesTheSearchOnScreen() {
        let running = Mutex([notch, thaw])
        var scope = ProcessSearchScope()
        scope.running = { running.withLock { $0 } }
        let defaults = MemoryDefaults()
        let model = LauncherModel(settings: AppSettings(defaults: defaults), usage: UsageStore(defaults: defaults), snapshot: CatalogSnapshot(apps: [], commands: []), scopes: [scope])
        model.features.receipts.store = ReceiptStore(file: FileManager.default.temporaryDirectory.appendingPathComponent("floe-receipts-\(UUID().uuidString).json"))
        model.features.shell.environment.endProcess = { _, _ in true }
        var ended: (@MainActor () -> Void)?
        model.features.shell.environment.whenEnded = { _, then in
            ended = then
            return { /* nothing to call off */ }
        }
        model.query = "kill thaw"
        #expect(model.results.map(\.item.title) == ["Thaw", "ThawNotch"])
        model.activate(.process(thaw))
        #expect(model.results.count == 2)
        running.withLock { $0 = [notch] }
        ended?()
        #expect(model.results.map(\.item.title) == ["ThawNotch"])
        #expect(model.query == "kill thaw")
    }
}
