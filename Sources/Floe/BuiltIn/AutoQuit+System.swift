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
    /// What each process that uses sound does now. CoreAudio tells this without the microphone's permission.
    static func current() -> [AudioUse] {
        processes().compactMap { process in
            guard let identifier = identifier(of: process) else { return nil }
            return AudioUse(identifier: identifier, records: isOn(kAudioProcessPropertyIsRunningInput, of: process), plays: isOn(kAudioProcessPropertyIsRunningOutput, of: process))
        }
    }

    private static func processes() -> [AudioObjectID] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = address(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        var processes = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &processes) == noErr else { return [] }
        return Array(processes.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    private static func identifier(of process: AudioObjectID) -> String? {
        var value: Unmanaged<CFString>?
        var address = address(kAudioProcessPropertyBundleID)
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(process, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }

    private static func isOn(_ selector: AudioObjectPropertySelector, of process: AudioObjectID) -> Bool {
        var value: UInt32 = 0
        var address = address(selector)
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(process, &address, 0, nil, &size, &value) == noErr && value != 0
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }
}

/// Whether any app uses a camera, which macOS tells without the camera's permission.
private nonisolated enum Camera {
    static func isInUse() -> Bool {
        devices().contains { device in
            var value: UInt32 = 0
            var address = address(kCMIODevicePropertyDeviceIsRunningSomewhere)
            var used: UInt32 = 0
            let size = UInt32(MemoryLayout<UInt32>.size)
            return CMIOObjectGetPropertyData(device, &address, 0, nil, size, &used, &value) == noErr && value != 0
        }
    }

    private static func devices() -> [CMIOObjectID] {
        let system = CMIOObjectID(kCMIOObjectSystemObject)
        var address = address(kCMIOHardwarePropertyDevices)
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        var devices = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(system, &address, 0, nil, size, &used, &devices) == noErr else { return [] }
        return Array(devices.prefix(Int(used) / MemoryLayout<CMIOObjectID>.size))
    }

    private static func address(_ selector: Int) -> CMIOObjectPropertyAddress {
        CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(selector),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
    }
}
