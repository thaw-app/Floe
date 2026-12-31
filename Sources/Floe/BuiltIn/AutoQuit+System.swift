//
//  AutoQuit+System.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
import CoreAudio
import CoreMediaIO

extension AutoQuitController {
    static func live() -> AutoQuitController {
        let watcher = AppWatcher()
        let alarm = Alarm()
        return AutoQuitController(system: System(
            now: { SuspendingClock().now },
            open: { $0.flatMap(NSRunningApplication.runningApplications).filter { $0.activationPolicy == .regular && !$0.isTerminated }.compactMap(OpenApp.init) },
            front: { NSWorkspace.shared.frontmostApplication.flatMap(OpenApp.init) },
            media: { MediaInUse(audio: AudioUse.current(), usesCamera: Camera.isInUse()) },
            quit: { NSRunningApplication(processIdentifier: $0.processID)?.terminate() },
            watchApps: { watcher.follow($0) },
            wake: { alarm.set($0, then: $1) }
        ))
    }
}

private extension OpenApp {
    init?(_ app: NSRunningApplication) {
        guard let identifier = app.bundleIdentifier else { return nil }
        self.init(processID: app.processIdentifier, identifier: identifier)
    }
}

/// Says when an app opens, quits or comes to the front.
private final class AppWatcher {
    private static let events = [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification]

    private let center = NSWorkspace.shared.notificationCenter
    private var observers: [NSObjectProtocol] = []

    func follow(_ changed: (@MainActor () -> Void)?) {
        observers.forEach(center.removeObserver)
        observers = changed.map { changed in
            Self.events.map { center.addMainObserver(forName: $0, object: nil, using: changed) }
        } ?? []
    }
}

/// One timer, on a clock that stops while the Mac sleeps.
private final class Alarm {
    private static let tolerance = Duration.seconds(5)

    private var task: Task<Void, Never>?

    func set(_ time: SuspendingClock.Instant?, then ring: @escaping () async -> Void) {
        task?.cancel()
        task = time.map { time in
            Task {
                try? await Task.sleep(until: time, tolerance: Self.tolerance, clock: .suspending)
                guard !Task.isCancelled else { return }
                await ring()
            }
        }
    }
}

private nonisolated extension AudioUse {
    /// The process quit since the list was read, so it uses no sound.
    private struct Gone: Error {}

    /// How many times the list of processes is read before it counts as unreadable.
    private static let listReads = 3
    /// Room in a read for the processes that began to use sound since the length of the list was asked for.
    private static let spareProcesses = 4

    /// What each process that uses sound does now, or nil when they could not be listed. CoreAudio tells this
    /// without the microphone's permission.
    static func current() -> [AudioUse]? {
        guard let processes = processes() else {
            Log.app.warning("The processes that use sound could not be listed, so Auto Quit quits nothing for now")
            return nil
        }
        let uses = processes.compactMap { process in
            try? AudioUse(identifier: identifier(of: process), records: isOn(kAudioProcessPropertyIsRunningInput, of: process), plays: isOn(kAudioProcessPropertyIsRunningOutput, of: process))
        }
        if uses.contains(where: \.isUnknown) {
            Log.app.warning("What a process does with sound could not be read, so Auto Quit quits nothing for now")
        }
        return uses
    }

    /// Nil when the list could not be read whole. It can grow between asking for its length and reading it, and
    /// CoreAudio then fills the room it was given and reports no error. So a read that left no room free may have
    /// been cut short, and is made again.
    private static func processes() -> [AudioObjectID]? {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = address(kAudioHardwarePropertyProcessObjectList)
        let stride = MemoryLayout<AudioObjectID>.stride
        for _ in 0 ..< listReads {
            var size: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return nil }
            var processes = [AudioObjectID](repeating: 0, count: Int(size) / stride + spareProcesses)
            size = UInt32(processes.count * stride)
            let status = AudioObjectGetPropertyData(system, &address, 0, nil, &size, &processes)
            // The header names this error for a buffer of the wrong size, so it is taken as one that was too small.
            if status == kAudioHardwareBadPropertySizeError { continue }
            guard status == noErr else { return nil }
            let count = Int(size) / stride
            if count < processes.count { return Array(processes.prefix(count)) }
        }
        return nil
    }

    private static func identifier(of process: AudioObjectID) throws(Gone) -> String? {
        var value: Unmanaged<CFString>?
        var address = address(kAudioProcessPropertyBundleID)
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard try isRead(AudioObjectGetPropertyData(process, &address, 0, nil, &size, &value)) else { return nil }
        return value?.takeRetainedValue() as String?
    }

    private static func isOn(_ selector: AudioObjectPropertySelector, of process: AudioObjectID) throws(Gone) -> Bool? {
        var value: UInt32 = 0
        var address = address(selector)
        var size = UInt32(MemoryLayout<UInt32>.size)
        return try isRead(AudioObjectGetPropertyData(process, &address, 0, nil, &size, &value)) ? value != 0 : nil
    }

    /// Whether a read of a process gave an answer. CoreAudio no longer knows a process that quit, and that is no
    /// failure: only a process that is still there and gives no answer leaves something unknown.
    private static func isRead(_ status: OSStatus) throws(Gone) -> Bool {
        if status == kAudioHardwareBadObjectError { throw Gone() }
        return status == noErr
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }
}

/// Whether any app uses a camera, which macOS tells without the camera's permission.
private nonisolated enum Camera {
    /// Nil when the cameras could not be listed, or one that is still there could not be read.
    static func isInUse() -> Bool? {
        guard let running = devices()?.map(isRunning), !running.contains(nil) else {
            Log.app.warning("The cameras in use could not be read, so Auto Quit quits nothing for now")
            return nil
        }
        return running.contains(true)
    }

    private static func isRunning(_ device: CMIOObjectID) -> Bool? {
        var value: UInt32 = 0
        var address = address(kCMIODevicePropertyDeviceIsRunningSomewhere)
        var used: UInt32 = 0
        let size = UInt32(MemoryLayout<UInt32>.size)
        switch CMIOObjectGetPropertyData(device, &address, 0, nil, size, &used, &value) {
        case noErr: return value != 0
        // A camera unplugged since the list was read is no longer known, and nothing uses it.
        case OSStatus(kCMIOHardwareBadObjectError): return false
        default: return nil
        }
    }

    /// Room in a read for the cameras plugged in since the length of the list was asked for.
    private static let spareDevices = 2

    /// Nil when the list could not be read whole. A read that fills its room may have left a camera out, and is
    /// made again the next time what is in use is asked for.
    private static func devices() -> [CMIOObjectID]? {
        let system = CMIOObjectID(kCMIOObjectSystemObject)
        var address = address(kCMIOHardwarePropertyDevices)
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return nil }
        let stride = MemoryLayout<CMIOObjectID>.size
        var devices = [CMIOObjectID](repeating: 0, count: Int(size) / stride + spareDevices)
        let room = UInt32(devices.count * stride)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(system, &address, 0, nil, room, &used, &devices) == noErr, used < room else { return nil }
        return Array(devices.prefix(Int(used) / stride))
    }

    private static func address(_ selector: Int) -> CMIOObjectPropertyAddress {
        CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(selector),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
    }
}
