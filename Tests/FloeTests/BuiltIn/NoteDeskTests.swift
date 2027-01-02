//
//  NoteDeskTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
@testable import Floe
import Synchronization
import Testing
import ThawUI

@MainActor final class NoteDeskTests {
    private let vault = FileManager.default.temporaryDirectory.appendingPathComponent("floe-notes-\(UUID().uuidString)", isDirectory: true)
    private var said: [String] = []
    private var receipts: [Receipt] = []
    private var opened: [URL] = []
    private var closed = 0

    init() throws {
        try FileManager.default.createDirectory(at: vault.appendingPathComponent("Projects"), withIntermediateDirectories: true)
        try write("# Plan\n\n- [ ] ship\n", to: "Plan.md", changed: 300)
        try write("ideas\n", to: "Projects/Ideas.md", changed: 200)
        try write("old\n", to: "Old.md", changed: 100)
        try write("not a note", to: "picture.png", changed: 400)
    }

    deinit {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: vault.path)
        try? FileManager.default.removeItem(at: vault)
    }

    /// A folder nothing can be written into, so every save fails.
    private func lock(_ isLocked: Bool) throws {
        try FileManager.default.setAttributes([.posixPermissions: isLocked ? 0o555 : 0o755], ofItemAtPath: vault.path)
    }

    private func write(_ text: String, to name: String, changed seconds: TimeInterval) throws {
        let file = vault.appendingPathComponent(name)
        try Data(text.utf8).write(to: file)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: seconds)], ofItemAtPath: file.path)
    }

    private func text(of name: String) throws -> String {
        try String(contentsOf: vault.appendingPathComponent(name), encoding: .utf8)
    }

    private func makeDesk(app: NotesApp = .folder, folder: String? = nil) async -> NoteDeskModel {
        let desk = NoteDeskModel(app: app, folder: folder ?? vault.path, record: { self.receipts.append($0) }, open: { self.opened.append($0) })
        desk.host = ModeHost(showHUD: { self.said.append($0) }, close: { self.closed += 1 })
        await desk.start().value
        return desk
    }

    private func key(_ code: UInt16) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
            characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code
        ))
    }

    // MARK: The folder

    @Test func theNotesAreTheMarkdownFilesNewestFirstFoldersIncluded() {
        #expect(NoteDesk.notes(in: vault).map(\.name) == ["Plan", "Ideas", "Old"])
        #expect(NoteDesk.notes(in: vault.appendingPathComponent("nowhere")).isEmpty)
    }

    @Test func theAppThatOwnsAFolderIsKnownByWhatItLeavesInIt() throws {
        #expect(NoteDesk.owner(of: vault) == nil)
        #expect(NoteDesk.placeLabel(folder: vault, owner: nil) == "Kept in the folder \(vault.lastPathComponent)")
        try FileManager.default.createDirectory(at: vault.appendingPathComponent(".obsidian"), withIntermediateDirectories: true)
        #expect(NoteDesk.owner(of: vault) == "Obsidian")
        #expect(NoteDesk.owner(of: vault.appendingPathComponent("Projects")) == "Obsidian", "a folder inside a vault is the vault's")
        #expect(NoteDesk.placeLabel(folder: vault, owner: "Obsidian") == "Kept in Obsidian: \(vault.lastPathComponent)")
        let note = vault.appendingPathComponent("Plan.md")
        #expect(NoteDesk.link(to: note, owner: "Obsidian").scheme == "obsidian")
        #expect(NoteDesk.link(to: note, owner: "Obsidian").absoluteString.contains("path="))
        #expect(NoteDesk.link(to: note, owner: nil) == note)
    }

    // MARK: Reading

    /// A Select Next key held with ⌘ alone moves through the notes, as ⌘E, ⌘N and ⌘O still run their commands.
    @Test func aRecordedCommandKeyMovesThroughTheNotes() async throws {
        let desk = await makeDesk()
        var choices = PanelKeyChoices()
        choices.set(KeyCombination(key: .j, modifiers: .command), for: .selectNext)
        desk.host.panelKeys = { PanelKeyMap(choices: choices) }
        let commandJ = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0, context: nil,
            characters: "j", charactersIgnoringModifiers: "j", isARepeat: false, keyCode: 38
        ))
        #expect(desk.handleKey(commandJ, .command))
        #expect(desk.selection == 1)
    }

    @Test(arguments: ["#", "# Ideas"])
    func aSpaceAfterTheNotesAliasLeavesTheNameSearchable(_ input: String) async throws {
        let settings = AppSettings(defaults: MemoryDefaults())
        settings.notesApp = .folder
        settings.notesFolder = vault.path
        settings.aliases[RootItem.noteDeskKey] = "#"
        let model = LauncherModel(settings: settings, snapshot: CatalogSnapshot(apps: [], commands: []))
        model.panelWillShow()
        model.query = input
        let desk = try #require(model.noteDesk)
        defer { model.closeNoteDesk() }
        if input == "#" {
            // Once the alias opens Notes, subsequent keys go to the desk's field.
            desk.query = " Ideas"
        } else {
            #expect(desk.query == "Ideas")
        }
        await desk.start().value
        #expect(desk.filtered.map(\.name) == ["Ideas"])
        #expect(desk.text == "ideas\n")
    }

    @Test func theNewestNoteIsOnScreenAndTheArrowsMoveThroughTheList() async throws {
        let desk = await makeDesk()
        #expect(desk.place == .folder(vault, owner: nil))
        #expect(desk.text == "# Plan\n\n- [ ] ship\n")
        #expect(try desk.handleKey(key(125), []))
        #expect(desk.selection == 1)
        await desk.pending?.value
        #expect(desk.text == "ideas\n")
        await desk.select(9).value
        #expect(desk.selected?.name == "Old")
        desk.query = "pla"
        await desk.pending?.value
        #expect(desk.filtered.map(\.name) == ["Plan"])
        #expect(desk.text == "# Plan\n\n- [ ] ship\n")
    }

    @Test func aNotesAppThatTextIsOnlySentToSaysSoAndReadsNothing() async {
        let desk = await makeDesk(app: .antinote)
        #expect(desk.place == .elsewhere("Antinote"))
        #expect(desk.notes.isEmpty)
        let unset = await makeDesk(folder: "")
        #expect(unset.place == .elsewhere(""))
    }

    @Test func whatAnotherAppWritesShowsUnlessTheEditorHoldsChanges() async throws {
        let desk = await makeDesk()
        try write("# Plan\n\nchanged in Obsidian\n", to: "Plan.md", changed: 500)
        await desk.reloadIfChanged().value
        #expect(desk.text == "# Plan\n\nchanged in Obsidian\n")
    }

    // MARK: Writing

    @Test func aPauseInTypingSavesWithoutBeingAsked() async throws {
        let desk = await makeDesk()
        desk.toggleEditing()
        desk.text = "# Plan\n\n- [x] ship\n"
        desk.text = "# Plan\n\n- [x] ship it\n"
        for _ in 0 ..< 300 where try text(of: "Plan.md") != desk.text {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(try text(of: "Plan.md") == "# Plan\n\n- [x] ship it\n")
        _ = await desk.close().value
    }

    @Test func whatIsTypedIsWrittenToTheFileAndNothingElseIs() async throws {
        let desk = await makeDesk()
        _ = await desk.flush().value
        #expect(try text(of: "Plan.md") == "# Plan\n\n- [ ] ship\n", "a note that was only read is not written")
        desk.toggleEditing()
        desk.text = "# Plan\n\n- [x] ship\n"
        await desk.select(1).value
        #expect(try text(of: "Plan.md") == "# Plan\n\n- [x] ship\n", "leaving a note saves it")
        #expect(try text(of: "Projects/Ideas.md") == "ideas\n")
        #expect(said.isEmpty)
    }

    @Test func aNoteChangedElsewhereWhileItWasEditedIsNotOverwritten() async throws {
        let desk = await makeDesk()
        desk.toggleEditing()
        desk.text = "mine\n"
        try write("theirs\n", to: "Plan.md", changed: 900)
        _ = await desk.flush().value
        #expect(try text(of: "Plan.md") == "theirs\n")
        let copies = try FileManager.default.contentsOfDirectory(atPath: vault.path).filter { $0.hasPrefix("Plan (Floe ") }
        #expect(copies.count == 1)
        #expect(try text(of: #require(copies.first)) == "mine\n")
        #expect(said.count == 1)
        desk.text = "mine, and more\n"
        _ = await desk.flush().value
        #expect(try text(of: #require(copies.first)) == "mine, and more\n", "the editor goes on in its own copy")
        #expect(try text(of: "Plan.md") == "theirs\n")
    }

    @Test func aNoteIsLeftOnlyOnceItIsSaved() async throws {
        let desk = await makeDesk()
        desk.toggleEditing()
        desk.text = "# Plan\n\nnot saved yet\n"
        try lock(true)
        await desk.select(1).value
        #expect(desk.selected?.name == "Plan", "the list goes back to the note that could not be saved")
        #expect(desk.text == "# Plan\n\nnot saved yet\n")
        // The autosave 800 ms after the edit can fail too on a slow machine, so the message may come twice.
        #expect(!said.isEmpty)
        #expect(said.allSatisfy { $0.hasPrefix("Couldn’t save the note") })
        await desk.requestClose().value
        #expect(closed == 0, "nor is the view left")
        try lock(false)
        await desk.select(1).value
        #expect(try text(of: "Plan.md") == "# Plan\n\nnot saved yet\n")
        #expect(desk.text == "ideas\n")
        await desk.requestClose().value
        #expect(closed == 1)
    }

    @Test func aDeskThatClosedLeavesItsListWhereItWas() async throws {
        let desk = await makeDesk()
        desk.toggleEditing()
        desk.text = "# Plan\n\nnot saved yet\n"
        try lock(true)
        let pick = desk.select(1)
        let closing = desk.close()
        await pick.value
        _ = await closing.value
        #expect(desk.selection == 1, "the save that failed after the close moves nothing and says nothing")
    }

    @Test func aNoteReadWithoutADateIsNotOverwrittenWhenItsTextChangedSince() throws {
        let note = vault.appendingPathComponent("Plan.md")
        try write("theirs\n", to: "Plan.md", changed: 900)
        guard case let .keptBeside(copy) = try NoteDesk.save("mine\n", to: note, readAt: nil) else {
            Issue.record("a note with no date of its own was written over")
            return
        }
        #expect(try text(of: "Plan.md") == "theirs\n")
        #expect(try String(contentsOf: copy, encoding: .utf8) == "mine\n")
        #expect(try NoteDesk.save("theirs\n", to: note, readAt: nil) == .written(modified: NoteDesk.modified(note)), "the same text is no conflict")
    }

    @Test func aListingThatFinishesAfterANewerOneIsDropped() async {
        let isFirst = Mutex(true)
        let (entries, entered) = AsyncStream.makeStream(of: Void.self)
        let release = DispatchSemaphore(value: 0)
        let desk = NoteDeskModel(app: .folder, folder: vault.path, list: { folder in
            // The first listing is held until the second one has finished.
            guard isFirst.withLock({ defer { $0 = false }; return $0 }) else { return NoteDesk.notes(in: folder) }
            entered.yield()
            release.wait()
            return []
        })
        let older = desk.start()
        var entry = entries.makeAsyncIterator()
        await entry.next()
        await desk.start().value
        release.signal()
        await older.value
        #expect(desk.notes.map(\.name) == ["Plan", "Ideas", "Old"], "the older, empty listing does not replace the newer one")
    }

    @Test func aNewNoteTakesItsNameFromTheSearchAndLeavesAReceipt() async throws {
        let desk = await makeDesk()
        desk.query = "Call Ana"
        await desk.makeNote().value
        #expect(try text(of: "Call Ana.md") == "Call Ana\n")
        #expect(receipts.map(\.subject) == ["Call Ana"])
        #expect(receipts.first?.kind == .note)
        #expect(desk.query.isEmpty)
        #expect(desk.isEditing)
        #expect(desk.selected?.name == "Call Ana")
        #expect(desk.text == "Call Ana\n")
    }

    // MARK: Keys

    @Test func whileANoteIsWrittenOnlyEscapeAndTheCommandsAreTaken() async throws {
        let desk = await makeDesk()
        #expect(try desk.handleKey(key(36), []), "Return starts writing")
        #expect(desk.isEditing)
        #expect(try !desk.handleKey(key(125), []), "an arrow is the text's")
        #expect(try !desk.handleKey(key(36), []), "and so is Return")
        #expect(try desk.handleKey(key(53), []))
        #expect(!desk.isEditing)
        #expect(try desk.handleKey(key(14), .command), "Command-E does the same")
        #expect(desk.isEditing)
        #expect(try desk.handleKey(key(31), .command))
        await desk.pending?.value
        #expect(opened.map(\.lastPathComponent) == ["Plan.md"])
    }

    @Test func escapeClearsTheSearchThenLeavesTheView() async throws {
        let desk = await makeDesk()
        desk.query = "pla"
        #expect(try desk.handleKey(key(53), []))
        #expect(desk.query.isEmpty)
        #expect(closed == 0)
        #expect(try desk.handleKey(key(53), []))
        await desk.pending?.value
        #expect(closed == 1)
    }

    @Test func leavingTheEditorSavesWhatWasWritten() async throws {
        let desk = await makeDesk()
        desk.editorFocusChanged(true)
        #expect(desk.isEditing)
        desk.text = "# Plan\n\n- [x] ship\n"
        desk.editorFocusChanged(false)
        #expect(!desk.isEditing)
        _ = await desk.flush().value
        #expect(try text(of: "Plan.md") == "# Plan\n\n- [x] ship\n")
    }

    // MARK: The text of the notes

    @Test(arguments: [("a", []), ("  ", []), ("ab", ["ab"]), (" ship   it ", ["ship", "it"]), ("a b", ["a", "b"])])
    func aSearchOfOneLetterLooksInNoText(query: String, words: [String]) {
        #expect(NoteDesk.words(in: query) == words)
    }

    @Test func aTextHoldsTheWordsWhateverTheirCaseAndAccents() {
        #expect(NoteDesk.holds("Café in Münster", ["cafe", "MUNSTER"]))
        #expect(!NoteDesk.holds("Café in Münster", ["cafe", "berlin"]))
    }

    @Test func theFilesThatHoldEveryWordAreFoundAndAFileThatIsGoneIsPassedOver() async {
        let paths = ["Plan.md", "Projects/Ideas.md", "Old.md", "gone.md"].map { vault.appendingPathComponent($0).path }
        #expect(await NoteDesk.files(paths, holding: ["SHIP"]) == [paths[0]])
        #expect(await NoteDesk.files(paths, holding: ["ship", "ideas"]).isEmpty)
    }

    @Test func aNoteIsFoundByItsTextBehindTheOnesNamedLikeTheSearch() async throws {
        try write("nothing here\n", to: "Shipping.md", changed: 50)
        let desk = await makeDesk()
        desk.textSearch.delay = .zero
        desk.query = "ship"
        #expect(desk.filtered.map(\.name) == ["Shipping"], "the names answer at once")
        await desk.textSearch.task?.value
        #expect(desk.filtered.map(\.name) == ["Shipping", "Plan"])
        #expect(desk.selected?.name == "Shipping", "the note on screen stays selected")

        desk.query = "old"
        await desk.textSearch.task?.value
        #expect(desk.filtered.map(\.name) == ["Old"], "a note found both ways is listed once")
    }

    @Test func aNoteFoundOnlyByItsTextIsShownAndStaysUntilTheNextSearchAnswers() async {
        let desk = await makeDesk()
        desk.textSearch.delay = .zero
        desk.query = "ship"
        #expect(desk.filtered.isEmpty)
        await desk.textSearch.task?.value
        await desk.pending?.value
        #expect(desk.filtered.map(\.name) == ["Plan"])
        #expect(desk.text == "# Plan\n\n- [ ] ship\n")

        desk.query = "shipx"
        #expect(desk.filtered.map(\.name) == ["Plan"], "the list does not empty while the new search is out")
        await desk.textSearch.task?.value
        await desk.pending?.value
        #expect(desk.filtered.isEmpty)
        #expect(desk.text.isEmpty)

        desk.query = "ship"
        await desk.textSearch.task?.value
        desk.query = ""
        #expect(desk.foundInText.isEmpty, "no search, nothing found")
        #expect(desk.filtered.map(\.name) == ["Plan", "Ideas", "Old"])
    }

    /// Stops the test when the search never comes: an answer with nothing waiting for it would trap.
    private func waitUntil(_ store: HeldNotes, wasAsked times: Int) async throws {
        for _ in 0 ..< 10000 where store.searches.count < times {
            await Task.yield()
        }
        try #require(store.searches.count >= times)
    }

    @Test func anAnswerThatComesWhileANoteIsWrittenMovesNothing() async throws {
        let store = HeldNotes()
        let desk = NoteDeskModel(place: .appleNotes, store: store)
        desk.textSearch.delay = .zero
        await desk.start().value
        desk.query = "al"
        await desk.pending?.value
        try await waitUntil(store, wasAsked: 1)
        desk.toggleEditing()
        store.answer(["b"])
        await desk.textSearch.task?.value
        #expect(desk.isEditing)
        #expect(desk.filtered.map(\.name) == ["Alpha"])
    }

    @Test func anAnswerThatCameWhileANoteWasWrittenShowsOnceTheWritingEnds() async throws {
        let store = HeldNotes()
        let desk = NoteDeskModel(place: .appleNotes, store: store)
        desk.textSearch.delay = .zero
        await desk.start().value
        desk.query = "al"
        await desk.pending?.value
        try await waitUntil(store, wasAsked: 1)
        desk.toggleEditing()
        store.answer(["b"])
        await desk.textSearch.task?.value
        desk.toggleEditing()
        #expect(!desk.isEditing)
        #expect(desk.filtered.map(\.name) == ["Alpha", "Beta"])
        #expect(desk.selected?.name == "Alpha", "the note that was written stays on screen")
    }

    @Test func anAnswerToASearchThatWasTypedOverIsDropped() async throws {
        let store = HeldNotes()
        let desk = NoteDeskModel(place: .appleNotes, store: store)
        desk.textSearch.delay = .zero
        await desk.start().value
        desk.query = "al"
        try await waitUntil(store, wasAsked: 1)
        let older = desk.textSearch.task
        desk.query = "alp"
        try await waitUntil(store, wasAsked: 2)
        #expect(store.searches == [["al"], ["alp"]])
        store.answer(["b"])
        await older?.value
        #expect(desk.foundInText.isEmpty)
        store.answer(["b"])
        await desk.textSearch.task?.value
        #expect(desk.filtered.map(\.name) == ["Alpha", "Beta"])
    }

    // MARK: Apple Notes

    @Test func appleNotesAreListedReadAndSavedBackThroughFloesFolder() async {
        let notes = ScriptedNotes()
        let desk = NoteDeskModel(app: .appleNotes, folder: "", runScript: { notes.run($0) })
        desk.host = ModeHost(showHUD: { self.said.append($0) })
        await desk.start().value
        #expect(desk.place == .appleNotes)
        #expect(desk.store.opener == "Notes")
        #expect(desk.notes.map(\.name) == ["Groceries", "Trip"])
        #expect(desk.text == "Groceries\nmilk")
        desk.toggleEditing()
        desk.text = "Groceries list\nmilk\neggs"
        await desk.select(1).value
        #expect(notes.scripts.withLock { $0 }.contains(AppleNotesFolder.writeScript("Groceries list\nmilk\neggs", id: "p1")), "leaving the note saves it back to Notes")
        #expect(desk.notes.first?.name == "Groceries list", "the list takes the name Notes gives the note")
        #expect(desk.text == "Trip\nRome")
        await desk.openInApp().value
        #expect(notes.scripts.withLock { $0.last } == AppleNotesFolder.showScript(id: "p2"))
        #expect(said.isEmpty)
    }

    @Test func appleNotesAreSearchedByTheirTextWithOneScript() async {
        let notes = ScriptedNotes()
        let desk = NoteDeskModel(app: .appleNotes, folder: "", runScript: { notes.run($0) })
        desk.textSearch.delay = .zero
        await desk.start().value
        desk.query = "rome"
        await desk.textSearch.task?.value
        #expect(desk.filtered.map(\.name) == ["Trip"])

        let script = AppleNotesFolder.searchScript(["caf\"e", "list"])
        #expect(script.contains(#"set found to (theText contains "caf\"e") and (theText contains "list")"#), "a word stays one literal")
        #expect(script.contains("ignoring diacriticals"))

        let refused = ScriptedNotes(refuses: true)
        #expect(await AppleNotesStore(run: { refused.run($0) }).notes(holding: ["rome"], among: []).isEmpty, "the names still answer")
    }

    @Test func whenMacOSRefusesNotesTheDeskSaysHowToAllowIt() async {
        let notes = ScriptedNotes(refuses: true)
        let desk = NoteDeskModel(app: .appleNotes, folder: "", runScript: { notes.run($0) })
        await desk.start().value
        #expect(desk.notes.isEmpty)
        #expect(desk.needsAutomation)
        #expect(desk.failure?.hasPrefix("Floe needs permission to control Notes") == true)
    }

    // MARK: The launcher

    @Test func theCommandOpensTheViewAndLeavingItSavesWhatWasTyped() async throws {
        let defaults = MemoryDefaults()
        let settings = AppSettings(defaults: defaults)
        settings.notesApp = .folder
        settings.notesFolder = vault.path
        let model = LauncherModel(settings: settings, usage: UsageStore(defaults: defaults), snapshot: CatalogSnapshot(apps: [], commands: []), scopes: [], sources: [])
        #expect(RootItem.noteDesk.title == "Browse Notes")
        #expect(LauncherModel.hotkeyViews.map(\.id).contains(RootItem.noteDeskKey))
        model.activate(.noteDesk)
        let desk = try #require(model.noteDesk)
        await desk.start().value
        #expect(!model.panelState.isRootSearch)
        desk.toggleEditing()
        desk.text = "typed and then the panel closed\n"
        model.reset()
        #expect(model.noteDesk == nil)
        #expect(await model.noteDeskSave?.value == true)
        #expect(try text(of: "Plan.md") == "typed and then the panel closed\n")
    }
}

/// Notes as its scripts see it: two notes in Floe's folder. It keeps each script it is handed.
private final nonisolated class ScriptedNotes: Sendable {
    let scripts = Mutex<[String]>([])
    private let refuses: Bool

    init(refuses: Bool = false) {
        self.refuses = refuses
    }

    func run(_ source: String) -> AppleScriptOutcome {
        scripts.withLock { $0.append(source) }
        guard !refuses else { return .refused }
        return switch source {
        case AppleNotesFolder.listScript(): .text("p1\u{1F}Groceries\u{1E}p2\u{1F}Trip\u{1E}")
        case AppleNotesFolder.readScript(id: "p1"): .text("Groceries\nmilk")
        case AppleNotesFolder.readScript(id: "p2"): .text("Trip\nRome")
        case AppleNotesFolder.searchScript(["rome"]): .text("p2\u{1E}")
        // Notes names the note by the first line of what was written.
        case _ where source.contains("set body of theNote"): .text("Groceries list")
        default: .text("")
        }
    }
}

/// Two notes whose text is searched for as long as the test holds the answer.
private final class HeldNotes: FloatingNoteStore {
    let place = ""
    let sendsTo: NoteRecipient? = nil
    private let all = [FloatingNote(id: "a", name: "Alpha"), FloatingNote(id: "b", name: "Beta")]
    private var waiting: [CheckedContinuation<Set<String>, Never>] = []
    private(set) var searches: [[String]] = []

    func notes() async throws -> [FloatingNote] {
        all
    }

    func read(_ note: FloatingNote) async throws -> (note: FloatingNote, text: String) {
        (note, note.name)
    }

    func save(_: String, to note: FloatingNote) async throws -> FloatingNote {
        note
    }

    func makeNote(named _: String) async throws -> FloatingNote {
        all[0]
    }

    func changes(to _: FloatingNote) async -> (note: FloatingNote, text: String)? {
        nil
    }

    func notes(holding words: [String], among _: [FloatingNote]) async -> Set<String> {
        searches.append(words)
        return await withCheckedContinuation { waiting.append($0) }
    }

    func answer(_ found: Set<String>) {
        waiting.removeFirst().resume(returning: found)
    }
}
