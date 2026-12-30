//
//  SyncEngineTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import FloeSync
import Foundation
import Testing

/// One Mac in a test: an app's values, a clock, a store in memory and the engine between them.
final class TestMac {
    var values: [String: String]
    var defaults: [String: String] = [:]
    var time: TimeInterval
    var isEntitled = true
    var hasAccount = true
    /// Keys the app will not take, as a real app refuses a value of the wrong type.
    var unacceptable: Set<String> = []
    /// What the app holds after taking a value in. An app that knows the whole value keeps it as it came.
    var kept: (String) -> String = { $0 }
    /// What the app says must not stay in the store, as SyncClient.cleaned. Nothing, unless a test says so.
    var cleans: (_ key: String, _ value: String) -> String? = { _, _ in nil }
    private(set) var applied: [[String: String]] = []
    private(set) var storesMade = 0
    private(set) var timesTurnedOff = 0
    private(set) var statuses: [SyncStatus] = []
    private var saved: SyncJournal?
    let store: MemorySyncStore
    let name: String
    private(set) lazy var engine = makeEngine()

    init(_ name: String, cloud: MemorySyncCloud?, values: [String: String] = [:], time: TimeInterval = 1000) {
        self.name = name
        self.values = values
        self.time = time
        store = MemorySyncStore(cloud: cloud)
    }

    /// A new engine over the same app, journal and store: the app after a restart.
    func makeEngine() -> SyncEngine {
        let client = SyncClient(
            snapshot: { [unowned self] in self.values },
            defaults: defaults,
            apply: { [unowned self] changed, removed in
                let taken = changed.filter { !self.unacceptable.contains($0.key) }
                self.applied.append(taken)
                self.values.merge(taken.mapValues(self.kept)) { _, new in new }
                removed.forEach { self.values[$0] = nil }
                return Set(changed.keys).intersection(self.unacceptable)
            },
            turnOff: { [unowned self] in self.timesTurnedOff += 1 },
            cleaned: { [unowned self] in self.cleans($0, $1) }
        )
        let engine = SyncEngine(
            client: client,
            storage: SyncJournalStorage(load: { [unowned self] in self.saved }, save: { [unowned self] in self.saved = $0 }),
            availability: SyncAvailability(isEntitled: { [unowned self] in self.isEntitled }, hasAccount: { [unowned self] in self.hasAccount }),
            makeStore: { [unowned self] in
                self.storesMade += 1
                return self.store
            },
            now: { [unowned self] in Date(timeIntervalSince1970: self.time) },
            device: { [name] in name }
        )
        engine.onStatusChange = { [unowned self] in self.statuses.append($0) }
        return engine
    }

    /// The app changes a value, or removes it, and the engine hears of it a moment later.
    func edit(_ key: String, _ value: String?, at time: TimeInterval? = nil) {
        if let time {
            self.time = time
        }
        values[key] = value
        engine.localChanged()
    }
}

struct SyncEngineTests {
    private let cloud = MemorySyncCloud()

    private func mac(_ name: String, values: [String: String] = [:], time: TimeInterval = 1000) -> TestMac {
        TestMac(name, cloud: cloud, values: values, time: time)
    }

    @Test func nothingIsWrittenWhileSyncIsOff() {
        let a = mac("a", values: ["alias": "\"s\""])
        a.engine.setOn(false)
        a.edit("alias", "\"saf\"", at: 2000)
        #expect(a.store.all().isEmpty)
        #expect(a.engine.status.state == .off)
        #expect(a.engine.journal.records["alias"]?.time == 2000, "the change is still dated, for the day sync is switched on")
    }

    @Test func anItemTheAppDoesNotTakeBackIsForgottenAndNotRemoved() {
        let record = { SyncRecord(value: $0, time: 1000, device: "a") }
        var journal = SyncJournal(device: "a", records: ["snip/1": record("1"), "snip/2": record("2"), "alias": record("3")], seen: ["snip/1": "1", "snip/2": "2", "alias": "3"])
        var values = ["alias": "3"]
        let client = SyncClient(snapshot: { values }, apply: { changed, _ in
            values["snip/1"] = changed["snip/1"]
            return ["snip/2"]
        })
        let list = SyncList(itemPrefix: "snip/", orderKey: "snip#order", isUnread: { false }, replaced: { ["copy"] }, isSaved: { true })
        let isRestored = journal.restore(list, in: client)
        #expect(isRestored)
        #expect(values == ["alias": "3", "snip/1": "1"])
        #expect(Set(journal.records.keys) == ["snip/1", "alias"] && Set(journal.seen.keys) == ["snip/1", "alias"])
        let isRestoredAgain = journal.restore(list, in: client)
        #expect(!isRestoredAgain, "one file set aside gives its items back once")
    }

    @Test func aJournalFromAnOlderVersionStillLoads() throws {
        let older = Data(#"{"device":"a","records":{},"seen":{"alias":"1"},"wasOn":true,"clearedAt":0}"#.utf8)
        #expect(try JSONDecoder().decode(SyncJournal.self, from: older) == SyncJournal(device: "a", seen: ["alias": "1"], wasOn: true))
    }

    @Test func anEditOnOneMacArrivesOnTheOther() {
        let a = mac("a")
        let b = mac("b")
        a.engine.setOn(true)
        b.engine.setOn(true)
        a.edit("alias", "\"saf\"", at: 2000)
        cloud.deliver()
        #expect(b.values == ["alias": "\"saf\""])
        #expect(b.engine.status.state == .synced(Date(timeIntervalSince1970: 1000)))
    }

    @Test func aReceivedChangeIsNotSentBackAsANewOne() {
        let a = mac("a")
        let b = mac("b")
        a.engine.setOn(true)
        b.engine.setOn(true)
        a.edit("alias", "\"saf\"", at: 2000)
        cloud.deliver()
        let held = a.store.all() as NSDictionary
        b.time = 3000
        b.engine.localChanged()
        cloud.deliver()
        #expect(a.store.all() as NSDictionary == held, "the record still carries the first Mac's stamp")
        #expect(a.applied.isEmpty)
        #expect(b.engine.journal.records["alias"] == SyncRecord(value: "\"saf\"", time: 2000, device: "a"))
    }

    @Test func aValueTheAppKeepsOnlyPartOfIsNotSentBackEither() {
        let a = mac("a")
        let b = mac("b")
        // An older version that drops a field it does not know: what it holds afterwards differs from the record.
        b.kept = { _ in "{\"alpha\":1}" }
        a.engine.setOn(true)
        b.engine.setOn(true)
        a.edit("tint", "{\"alpha\":1,\"new\":true}", at: 2000)
        cloud.deliver()
        #expect(b.values["tint"] == "{\"alpha\":1}")
        b.time = 3000
        b.engine.localChanged()
        cloud.deliver()
        #expect(a.values["tint"] == "{\"alpha\":1,\"new\":true}", "the newer version's field is still there")
        #expect(b.engine.journal.records["tint"]?.device == "a")
    }

    @Test func aRecordTakenInBeforeTheAppCleanedItIsCleanedAndSentBack() {
        let a = mac("a")
        let b = mac("b")
        let clean = "{\"city\":\"Oslo\"}"
        a.engine.setOn(true)
        b.engine.setOn(true)
        a.edit("ext/weather", "{\"apiKey\":\"abc\",\"city\":\"Oslo\"}", at: 2000)
        cloud.deliver()
        #expect(b.engine.journal.records["ext/weather"]?.value?.contains("apiKey") == true, "kept as it came, as before this version")
        // The update: the same journal and store, and an app that now says the key must not stay in the store.
        b.cleans = { _, value in value.contains("apiKey") ? clean : nil }
        b.time = 3000
        let updated = b.makeEngine()
        updated.setOn(true)
        cloud.deliver()
        #expect(updated.journal.records["ext/weather"]?.value == clean)
        #expect(a.values["ext/weather"] == clean, "the store holds it without the key")
    }

    @Test func aRecordTheAppRefusedANewerValueOfIsNotCleanedOverIt() {
        let a = mac("a")
        let b = mac("b")
        let newer = "{\"city\":\"Lisbon\"}"
        a.engine.setOn(true)
        b.engine.setOn(true)
        a.edit("ext/weather", "{\"apiKey\":\"abc\",\"city\":\"Oslo\"}", at: 2000)
        cloud.deliver()
        b.unacceptable = ["ext/weather"]
        a.edit("ext/weather", newer, at: 4000)
        cloud.deliver()
        b.cleans = { _, value in value.contains("apiKey") ? "{\"city\":\"Oslo\"}" : nil }
        b.time = 5000
        let updated = b.makeEngine()
        updated.setOn(true)
        cloud.deliver()
        #expect(a.values["ext/weather"] == newer, "the newer record stays in the store")
        #expect(updated.journal.records["ext/weather"]?.value?.contains("apiKey") == true, "kept to try the newer one again")
    }

    @Test func aCleanupMadeOfflineDoesNotUndoANewerChange() {
        let a = mac("a")
        let b = mac("b")
        let newer = "{\"city\":\"Lisbon\"}"
        a.engine.setOn(true)
        b.engine.setOn(true)
        a.edit("ext/weather", "{\"apiKey\":\"abc\",\"city\":\"Oslo\"}", at: 2000)
        cloud.deliver()
        b.store.isOnline = false
        a.edit("ext/weather", newer, at: 4000)
        b.cleans = { _, value in value.contains("apiKey") ? "{\"city\":\"Oslo\"}" : nil }
        b.time = 5000
        let updated = b.makeEngine()
        updated.setOn(true)
        b.store.isOnline = true
        cloud.deliver()
        #expect(a.values["ext/weather"] == newer, "a cleanup is not a newer change")
        #expect(updated.journal.records["ext/weather"]?.value == newer)
    }

    @Test func aCleanupMadeOfflineLosesEvenToAChangeMadeTheSameMillisecond() {
        let a = mac("a")
        let b = mac("z")
        let newer = "{\"city\":\"Lisbon\"}"
        a.engine.setOn(true)
        b.engine.setOn(true)
        a.edit("ext/weather", "{\"apiKey\":\"abc\",\"city\":\"Oslo\"}", at: 2000)
        cloud.deliver()
        b.store.isOnline = false
        a.edit("ext/weather", newer, at: 2000.0005)
        b.cleans = { _, value in value.contains("apiKey") ? "{\"city\":\"Oslo\"}" : nil }
        let updated = b.makeEngine()
        updated.setOn(true)
        b.store.isOnline = true
        cloud.deliver()
        #expect(a.values["ext/weather"] == newer, "a device that sorts later does not tip it either")
    }

    @Test func aDeletionIsNotBroughtBackByAnotherMac() {
        let a = mac("a", values: ["snippet": "\"hi\""])
        let b = mac("b", values: ["snippet": "\"hi\""])
        a.engine.setOn(true)
        b.engine.setOn(true)
        cloud.deliver()
        a.edit("snippet", nil, at: 2000)
        cloud.deliver()
        #expect(b.values["snippet"] == nil)
        b.time = 3000
        b.engine.localChanged()
        cloud.deliver()
        #expect(a.values["snippet"] == nil)
    }

    @Test func aMacThatWasOfflineDoesNotUndoANewerChange() {
        let a = mac("a", values: ["alias": "\"one\""])
        let b = mac("b", values: ["alias": "\"one\""])
        a.engine.setOn(true)
        b.engine.setOn(true)
        cloud.deliver()
        b.store.isOnline = false
        b.edit("alias", "\"offline\"", at: 2000)
        a.edit("alias", "\"later\"", at: 3000)
        b.store.isOnline = true
        cloud.deliver()
        #expect(a.values["alias"] == "\"later\"")
        #expect(b.values["alias"] == "\"later\"")
    }

    @Test func switchingOnMergesWhatBothSidesAlreadyHold() {
        let a = mac("a")
        a.edit("alias/a", "\"a\"", at: 100)
        a.edit("layout", "\"compact\"", at: 200)
        let b = mac("b")
        b.edit("alias/b", "\"b\"", at: 150)
        b.edit("layout", "\"extended\"", at: 300)
        a.engine.setOn(true)
        cloud.deliver()
        b.engine.setOn(true)
        cloud.deliver()
        let merged = ["alias/a": "\"a\"", "alias/b": "\"b\"", "layout": "\"extended\""]
        #expect(a.values == merged)
        #expect(b.values == merged, "nothing here was deleted because iCloud lacked it")
    }

    @Test func aSettingStillAtItsDefaultLosesToAnyChange() {
        let a = mac("a", values: ["layout": "\"compact\""], time: 500)
        a.defaults = ["layout": "\"extended\""]
        a.engine.setOn(true)
        let b = mac("b", values: ["layout": "\"extended\""], time: 9000)
        b.defaults = ["layout": "\"extended\""]
        b.engine.setOn(true)
        cloud.deliver()
        #expect(b.values["layout"] == "\"compact\"", "a new Mac's untouched default does not replace the other Mac's choice")
        #expect(a.values["layout"] == "\"compact\"")
    }

    @Test func aFreshMacDoesNotUploadDefaultsBeforeTheFirstDownload() {
        let a = mac("a", values: ["layout": "\"compact\""], time: 500)
        a.defaults = ["layout": "\"extended\""]
        a.engine.setOn(true)
        a.store.isOnline = false

        let b = mac("b", values: ["layout": "\"extended\""], time: 9000)
        b.defaults = a.defaults
        b.engine.setOn(true)
        cloud.deliver()
        #expect(b.values["layout"] == "\"compact\"")
        let c = mac("c")
        c.engine.setOn(true)
        cloud.deliver()
        #expect(c.values["layout"] == "\"compact\"", "the original cloud value survived without Mac A repairing it")
    }

    @Test func anExplicitChangeBackToTheDefaultStillUploads() {
        let a = mac("a", values: ["layout": "\"extended\""])
        a.defaults = a.values
        a.engine.setOn(true)
        #expect(a.store.all().isEmpty, "untouched defaults stay local even when the cloud is empty")
        a.edit("layout", "\"compact\"", at: 2000)
        a.edit("layout", "\"extended\"", at: 3000)
        let b = mac("b")
        b.engine.setOn(true)
        cloud.deliver()
        #expect(b.values["layout"] == "\"extended\"")
        #expect(b.engine.journal.records["layout"]?.time == 3000)
    }

    @Test func anEditMadeAfterSeeingARecordWinsOverAFastClock() {
        let a = mac("a")
        let b = mac("b")
        a.engine.setOn(true)
        b.engine.setOn(true)
        a.edit("alias", "\"future\"", at: 900_000)
        cloud.deliver()
        b.edit("alias", "\"mine\"", at: 2000)
        cloud.deliver()
        #expect(a.values["alias"] == "\"mine\"")
        #expect(b.values["alias"] == "\"mine\"")
    }

    @Test func switchingOffStopsTheExchangeAndKeepsBothCopies() {
        let a = mac("a")
        let b = mac("b")
        a.engine.setOn(true)
        b.engine.setOn(true)
        a.edit("alias", "\"saf\"", at: 2000)
        cloud.deliver()
        b.engine.setOn(false)
        let held = b.store.all() as NSDictionary
        a.edit("alias", "\"safari\"", at: 3000)
        b.edit("other", "1", at: 3500)
        cloud.deliver()
        #expect(b.values["alias"] == "\"saf\"")
        #expect(a.values["other"] == nil)
        #expect(!(held.allKeys.isEmpty))
        #expect(b.engine.status.state == .off)
    }

    @Test func garbageInTheStoreIsSkippedAndCounted() {
        let a = mac("a")
        a.store.plant("not a record", for: "s.alias")
        a.store.plant(["t": "yesterday", "d": "x", "v": "1"], for: "s.time")
        a.store.plant(["t": 5.0, "d": "x", "v": "{not json"], for: "s.value")
        a.store.plant(["t": 5.0, "d": "x", "v": 7], for: "s.number")
        a.store.plant(["t": 5.0, "d": "x", "v": "\"fine\""], for: "s.fine")
        a.engine.setOn(true)
        #expect(a.values == ["s.fine": "\"fine\""])
        #expect(a.engine.status.skipped == 4)
        #expect(a.store.all().count == 5, "what could not be read is left alone")
    }

    @Test func aRecordTheAppRefusesIsCountedAndLeftAlone() {
        let a = mac("a")
        let b = mac("b", values: ["alias": "\"mine\""], time: 10)
        b.unacceptable = ["alias"]
        b.engine.localChanged()
        a.engine.setOn(true)
        a.edit("alias", "7", at: 2000)
        b.engine.setOn(true)
        cloud.deliver()
        #expect(b.values["alias"] == "\"mine\"")
        #expect(b.engine.status.skipped == 1)
        #expect(a.values["alias"] == "7", "the refusing Mac does not overwrite the record it could not read")
        b.edit("alias", "\"repaired\"", at: 3000)
        cloud.deliver()
        #expect(a.values["alias"] == "\"repaired\"")
        #expect(b.engine.status.skipped == 0)
    }

    @Test func aKeyLongerThanTheStoreTakesStillTravels() {
        let key = "s.aliases/app:/Applications/" + String(repeating: "Long Name ", count: 12) + ".app"
        let a = mac("a")
        let b = mac("b")
        a.engine.setOn(true)
        b.engine.setOn(true)
        a.edit(key, "\"long\"", at: 2000)
        cloud.deliver()
        #expect(a.store.refusedKeys.isEmpty)
        #expect(b.values == [key: "\"long\""])
    }

    @Test func aStoreThatWouldOverflowIsNotWrittenAndTheStatusSaysSo() {
        let a = mac("a")
        a.engine.setOn(true)
        a.edit("small", "1", at: 2000)
        a.edit("huge", "\"" + String(repeating: "x", count: a.store.limits.bytes ?? 0) + "\"", at: 3000)
        #expect(a.engine.status.state == .full)
        #expect(a.store.all().keys.sorted() == ["small"])
        a.edit("huge", nil, at: 4000)
        #expect(a.engine.status.state == .synced(Date(timeIntervalSince1970: 4000)))
    }

    @Test func tooManyKeysCountAsFullToo() {
        let a = mac("a")
        for index in 0 ... (a.store.limits.keys ?? 0) {
            a.values["k\(index)"] = "1"
        }
        a.engine.setOn(true)
        #expect(a.engine.status.state == .full)
        #expect(a.store.all().isEmpty)
    }

    @Test func theLimitsAreTheStoresOwn() {
        let a = mac("a")
        a.store.limits = .cloudKit
        for index in 0 ... (SyncLimits.keyValueStore.keys ?? 0) {
            a.values["k\(index)"] = "1"
        }
        a.engine.setOn(true)
        #expect(a.engine.status.state == .synced(Date(timeIntervalSince1970: 1000)), "this store counts no keys")
        #expect(a.store.all().count == a.values.count)
        a.edit("huge", "\"" + String(repeating: "x", count: SyncLimits.cloudKit.recordBytes ?? 0) + "\"", at: 2000)
        #expect(a.engine.status.state == .full, "but it limits one record")
        #expect(a.store.all()["huge"] == nil)
    }

    @Test func aStoreThatRefusesEverythingIsFullUntilItTakesWritesAgain() {
        let a = mac("a")
        a.engine.setOn(true)
        a.store.limits.isExhausted = true
        a.store.onExternalChange?(.overQuota)
        #expect(a.engine.status.state == .full)
        a.edit("alias", "\"saf\"", at: 2000)
        #expect(a.store.all().isEmpty)
        a.store.limits.isExhausted = false
        a.store.onExternalChange?(.values)
        #expect(a.engine.status.state == .synced(Date(timeIntervalSince1970: 2000)))
        #expect(a.store.all().count == 1, "what was held back went up")
    }

    @Test func aKeyTheStoreCannotNameTravelsUnderADigest() {
        let key = "s.aliases/app:/Applications/Café.app"
        let cloud = MemorySyncCloud()
        let a = TestMac("a", cloud: cloud)
        let b = TestMac("b", cloud: cloud)
        a.store.limits = .cloudKit
        b.store.limits = .cloudKit
        a.engine.setOn(true)
        b.engine.setOn(true)
        a.edit(key, "\"cafe\"", at: 2000)
        a.edit("_plain", "1", at: 2100)
        cloud.deliver()
        #expect(a.store.refusedKeys.isEmpty)
        #expect(a.store.all().keys.filter { $0.hasPrefix("#") }.count == 2)
        #expect(b.values == [key: "\"cafe\"", "_plain": "1"])
        #expect(SyncLimits.cloudKit.takes(key: "s.aliases/app:/Applications/Safari.app"))
        #expect(!SyncLimits.cloudKit.takes(key: String(repeating: "k", count: 256)))
        #expect(!SyncLimits.cloudKit.takes(key: ""))
        #expect(SyncWire.storeKey(for: "", in: .cloudKit).hasPrefix("#"))
        #expect(SyncLimits.keyValueStore.takes(key: "Café"))
    }

    @Test func dataDeletedOutsideTheAppSwitchesSyncOffAndIsNotPutBack() {
        let a = mac("a", values: ["alias": "\"a\""])
        a.engine.setOn(true)
        cloud.deliver()
        let cleared = a.engine.journal.clearedAt
        a.store.removeAll()
        a.store.onExternalChange?(.removed)
        #expect(!a.engine.isOn)
        #expect(a.timesTurnedOff == 1)
        #expect(a.store.all().isEmpty)
        #expect(a.engine.journal.clearedAt > cleared)
        #expect(a.values == ["alias": "\"a\""])
    }

    @Test func aLookAsksTheStoreOnlyWhileSyncRuns() {
        let a = mac("a")
        a.engine.exchange()
        #expect(a.storesMade == 0)
        a.engine.setOn(true)
        let before = a.store.exchanges
        a.engine.exchange()
        #expect(a.store.exchanges == before + 1)
        a.hasAccount = false
        a.engine.exchange()
        #expect(a.store.exchanges == before + 1)
    }

    @Test func aBuildWithoutTheEntitlementNeverTouchesTheStore() {
        let a = mac("a")
        a.isEntitled = false
        a.engine.setOn(true)
        a.edit("alias", "\"saf\"")
        a.engine.removeFromCloud()
        #expect(a.storesMade == 0)
        #expect(a.engine.status.state == .notSigned)
    }

    @Test func withoutAnAccountNothingIsExchanged() {
        let a = mac("a")
        a.hasAccount = false
        a.engine.setOn(true)
        a.edit("alias", "\"saf\"")
        #expect(a.engine.status.state == .noAccount)
        #expect(a.store.all().isEmpty)
        a.hasAccount = true
        a.store.onExternalChange?(.account)
        #expect(a.store.all().count == 1)
    }

    @Test func removingFromICloudEmptiesTheStoreAndSwitchesEveryMacOff() {
        let a = mac("a", values: ["alias": "\"a\""])
        let b = mac("b", values: ["other": "\"b\""])
        a.engine.setOn(true)
        b.engine.setOn(true)
        cloud.deliver()
        a.time = 5000
        a.engine.removeFromCloud()
        cloud.deliver()
        #expect(a.store.all().keys.sorted() == [SyncEngine.clearedKey])
        #expect(b.store.all().keys.sorted() == [SyncEngine.clearedKey], "the other Mac did not put its copy back")
        #expect(a.timesTurnedOff == 1)
        #expect(b.timesTurnedOff == 1)
        #expect(b.engine.status.state == .off)
        #expect(a.values == ["alias": "\"a\"", "other": "\"b\""], "each Mac keeps its settings")
        #expect(b.values == ["alias": "\"a\"", "other": "\"b\""])
    }

    @Test func aFastClockDoesNotIgnoreARemovalMadeAfterJoining() {
        let a = mac("a", values: ["alias": "\"a\""], time: 1000)
        let b = mac("b", time: 1300)
        a.engine.setOn(true)
        b.engine.setOn(true)
        cloud.deliver()
        a.time = 1100
        a.engine.removeFromCloud()
        cloud.deliver()
        #expect(!b.engine.isOn)
        #expect(b.timesTurnedOff == 1)
        #expect(a.store.all().keys.sorted() == [SyncEngine.clearedKey])
        #expect(b.store.all().keys.sorted() == [SyncEngine.clearedKey])
    }

    @Test func syncCanBeSwitchedOnAgainAfterARemoval() {
        let a = mac("a", values: ["alias": "\"a\""])
        a.engine.setOn(true)
        a.time = 5000
        a.engine.removeFromCloud()
        a.time = 6000
        a.engine.setOn(true)
        #expect(a.engine.status.state == .synced(Date(timeIntervalSince1970: 6000)))
        #expect(a.store.all().count == 2)
        let later = mac("later", time: 7000)
        later.engine.setOn(true)
        cloud.deliver()
        #expect(later.timesTurnedOff == 0, "a removal made before this Mac joined is not meant for it")
        #expect(later.values == ["alias": "\"a\""])
    }

    @Test func aRestartDoesNotTreatAnUnseenRemovalAsPermissionToRejoin() {
        let a = mac("a", values: ["alias": "\"a\""], time: 1000)
        a.engine.setOn(true)
        cloud.deliver()
        let restarted = a.makeEngine()
        let clear = SyncRecord(value: nil, time: 1100, device: "b")
        a.store.plant(SyncWire.encode(clear, key: SyncEngine.clearedKey), for: SyncEngine.clearedKey)
        restarted.setOn(true)
        #expect(!restarted.isOn)
        #expect(a.timesTurnedOff == 1)
        a.store.onExternalChange?(.initialValues)
        #expect(!restarted.isOn)
    }

    @Test func aDeliberateJoinAcceptsAnOldClearEvenWithASlowerClock() {
        let a = mac("a", values: ["alias": "\"a\""], time: 5000)
        a.engine.setOn(true)
        a.engine.removeFromCloud()
        let b = mac("b", time: 1000)
        b.engine.setOn(true)
        cloud.deliver()
        #expect(b.engine.isOn)
        #expect(b.timesTurnedOff == 0)
        #expect(b.engine.journal.clearedAt == a.engine.journal.clearedAt)

        // A later removal is acted on even if it arrives as another initial download notification.
        let clear = SyncRecord(value: nil, time: 6000, device: "a")
        b.store.plant(SyncWire.encode(clear, key: SyncEngine.clearedKey), for: SyncEngine.clearedKey)
        b.store.onExternalChange?(.initialValues)
        #expect(!b.engine.isOn)
        #expect(b.timesTurnedOff == 1)
    }

    @Test func oldRemovalsLeaveTheJournalAndTheStore() {
        let a = mac("a", values: ["alias": "\"a\""])
        a.engine.setOn(true)
        a.edit("alias", nil, at: 2000)
        #expect(a.store.all().count == 1)
        a.time = 2000 + SyncMerge.removalLifetime + 1
        a.engine.refresh()
        #expect(a.store.all().isEmpty)
        #expect(a.engine.journal.records.isEmpty)
    }

    @Test func theJournalSurvivesARestart() {
        let a = mac("a")
        a.engine.setOn(true)
        a.edit("alias", "\"saf\"", at: 2000)
        let restarted = a.makeEngine()
        #expect(restarted.journal == a.engine.journal)
        #expect(restarted.journal.device == "a")
        #expect(restarted.journal.wasOn)
    }

    @Test func theStatusCrossesToAnotherProcessAsText() {
        let all: [SyncStatus] = [
            SyncStatus(state: .off), SyncStatus(state: .notSigned), SyncStatus(state: .noAccount), SyncStatus(state: .syncing),
            SyncStatus(state: .synced(Date(timeIntervalSince1970: 1_760_000_000.5)), skipped: 3), SyncStatus(state: .full, skipped: 1),
        ]
        for status in all {
            #expect(SyncStatus(text: status.text) == status)
        }
        for text in ["", "off", "synced@soon;0", "on;0", "off;-1", "off;0;0"] {
            #expect(SyncStatus(text: text) == nil)
        }
    }

    @Test func theBuildsEntitlementsChooseTheStore() {
        let container = ["iCloud.example"]
        #expect(SyncAvailability.backend(containers: container, services: ["CloudKit"], keyValueStore: "TEAM.example") == .cloudKit(container: "iCloud.example"))
        #expect(SyncAvailability.backend(containers: container, services: ["CloudKit"], keyValueStore: nil) == .cloudKit(container: "iCloud.example"))
        #expect(SyncAvailability.backend(containers: nil, services: nil, keyValueStore: "TEAM.example") == .keyValueStore)
        #expect(SyncAvailability.backend(containers: container, services: ["CloudDocuments"], keyValueStore: "TEAM.example") == .keyValueStore)
        #expect(SyncAvailability.backend(containers: [String](), services: ["CloudKit"], keyValueStore: "") == SyncBackend.none)
        #expect(SyncAvailability.backend(containers: "iCloud.example", services: "CloudKit", keyValueStore: 7) == SyncBackend.none)
        #expect(SyncAvailability.backend(containers: nil, services: nil, keyValueStore: nil) == SyncBackend.none)
    }

    @Test func aBuildSignedForNothingIsUnavailableAndMakesNoFiles() {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("floe-sync-\(UUID().uuidString)")
        let setup = SyncSetup.system(folder: folder, backend: .none) { _ in }
        #expect(!setup.availability.isEntitled())
        #expect(!setup.availability.hasAccount())
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }

    @Test func theSystemReasonsBecomeStoreChanges() {
        #expect(UbiquitousSyncStore.change(reason: NSUbiquitousKeyValueStoreQuotaViolationChange) == .overQuota)
        #expect(UbiquitousSyncStore.change(reason: NSUbiquitousKeyValueStoreAccountChange) == .account)
        #expect(UbiquitousSyncStore.change(reason: NSUbiquitousKeyValueStoreServerChange) == .values)
        #expect(UbiquitousSyncStore.change(reason: NSUbiquitousKeyValueStoreInitialSyncChange) == .initialValues)
        #expect(UbiquitousSyncStore.change(reason: nil) == .values)
    }

    @Test func theJournalFileIsWrittenIntoAFolderThatWasNotThereYet() {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("floe-sync-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let storage = SyncJournalStorage.file(folder.appendingPathComponent("deeper/journal.json"))
        #expect(storage.load() == nil)
        let journal = SyncJournal(device: "mac", seen: ["alias": "digest"], wasOn: true)
        storage.save(journal)
        #expect(storage.load() == journal)
    }
}
