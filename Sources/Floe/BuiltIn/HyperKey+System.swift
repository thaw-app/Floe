//
//  HyperKey+System.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
import Carbon.HIToolbox
import IOKit
import IOKit.hidsystem

extension HyperKeyController {
    static func live(defaults: UserDefaults = .standard) -> HyperKeyController {
        HyperKeyController(system: .live(), remapper: HyperKeyRemapper(keyboards: .live, defaults: defaults))
    }
}

extension HyperKeyController.System {
    static func live() -> Self {
        var tap: HyperKeyTap?
        var watch: KeyboardWatch?
        return Self(
            listen: { onLost in
                tap = HyperKeyTap(onLost: onLost)
                return tap?.start() ?? false
            },
            stopListening: {
                tap?.stop()
                tap = nil
            },
            turnOffCapsLock: turnOffCapsLock,
            watchKeyboards: { onConnect in
                watch?.stop()
                watch = KeyboardWatch(onConnect: onConnect)
                watch?.start()
            },
            stopWatchingKeyboards: {
                watch?.stop()
                watch = nil
            }
        )
    }

    private static func turnOffCapsLock() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(kIOHIDSystemClass))
        guard service != IO_OBJECT_NULL else { return }
        defer { IOObjectRelease(service) }
        var connection: io_connect_t = IO_OBJECT_NULL
        guard IOServiceOpen(service, mach_task_self_, UInt32(kIOHIDParamConnectType), &connection) == KERN_SUCCESS else { return }
        IOHIDSetModifierLockState(connection, Int32(kIOHIDCapsLockState), false)
        IOServiceClose(connection)
    }
}

extension HyperKeyRemapper.Keyboards {
    private static let property = "UserKeyMapping" as CFString
    private static let source = "HIDKeyboardModifierMappingSrc"
    private static let destination = "HIDKeyboardModifierMappingDst"

    /// Read and set on each keyboard: setting it for the whole system would replace what other tools mapped on one.
    static let live = Self(
        all: { services().map { ($0.id, remaps(on: $0.service)) } },
        set: { id, remaps in
            guard let service = services().first(where: { $0.id == id })?.service else { return }
            let entries = remaps.map { [source: NSNumber(value: $0.source), destination: NSNumber(value: $0.destination)] }
            if !IOHIDServiceClientSetProperty(service, property, entries as CFArray) {
                Log.app.warning("The hyper key could not be set on a keyboard")
            }
        }
    )

    private static let client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)

    private static func remaps(on service: IOHIDServiceClient) -> [KeyRemap] {
        let stored = IOHIDServiceClientCopyProperty(service, property) as? [[String: NSNumber]] ?? []
        return stored.compactMap { entry in
            guard let from = entry[source], let to = entry[destination] else { return nil }
            return KeyRemap(source: from.uint64Value, destination: to.uint64Value)
        }
    }

    private static func services() -> [(id: UInt64, service: IOHIDServiceClient)] {
        let all = IOHIDEventSystemClientCopyServices(client) as? [IOHIDServiceClient] ?? []
        return all.compactMap { service in
            guard IOHIDServiceClientConformsTo(service, UInt32(kHIDPage_GenericDesktop), UInt32(kHIDUsage_GD_Keyboard)) != 0,
                  let id = IOHIDServiceClientGetRegistryID(service) as? NSNumber
            else { return nil }
            return (id.uint64Value, service)
        }
    }
}

/// Changes key events on their way to every app, on a thread of its own: every key press waits for the answer, and the
/// main thread may be busy.
/// Unchecked: port and loop are set before the thread is running and only read after, and the rest belongs to the thread.
private nonisolated final class HyperKeyTap: @unchecked Sendable {
    private let onLost: @MainActor @Sendable () -> Void
    private var port: CFMachPort?
    private var loop: CFRunLoop?
    private var state = HyperKeyState()
    private var secureInputCheck: CFRunLoopTimer?

    init(onLost: @escaping @MainActor @Sendable () -> Void) {
        self.onLost = onLost
    }

    func start() -> Bool {
        let events = CGEventMask(1) << CGEventType.keyDown.rawValue | CGEventMask(1) << CGEventType.keyUp.rawValue
        // At the HID tap, before macOS looks for hotkeys, so they see the added modifiers.
        port = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: events,
            callback: { _, type, event, tap in
                guard let tap else { return Unmanaged.passUnretained(event) }
                return Unmanaged<HyperKeyTap>.fromOpaque(tap).takeUnretainedValue().handle(type, event)
            },
            // The thread keeps the tap alive for as long as it is called.
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        )
        guard port != nil else { return false }
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [self] in
            loop = CFRunLoopGetCurrent()
            CFRunLoopAddSource(loop, CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0), .commonModes)
            ready.signal()
            CFRunLoopRun()
        }
        thread.name = "Hyper Key"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
        return true
    }

    func stop() {
        guard let loop else { return }
        CFRunLoopPerformBlock(loop, CFRunLoopMode.commonModes.rawValue) { [self] in
            release()
            if let port {
                CGEvent.tapEnable(tap: port, enable: false)
                CFMachPortInvalidate(port)
            }
            CFRunLoopStop(CFRunLoopGetCurrent())
        }
        CFRunLoopWakeUp(loop)
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            release()
            if AXIsProcessTrusted(), let port {
                CGEvent.tapEnable(tap: port, enable: true)
            } else {
                Task { @MainActor [onLost] in onLost() }
            }
            return nil
        }
        let outcome = state.take(
            type,
            keyCode: CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode)),
            isSynthetic: event.getIntegerValueField(.eventSourceUnixProcessID) != 0
        )
        switch outcome {
        case .pass: break
        case .swallow:
            if state.isHeld {
                watchForSecureInput()
            } else {
                release()
            }
            return nil
        case .addModifiers: event.flags.formUnion(HyperKey.modifiers)
        }
        return Unmanaged.passUnretained(event)
    }

    /// A password field hides the keyboard from Floe. When a hyper hotkey opens one, the key's release is never seen,
    /// and everything typed afterwards would count as held.
    private func watchForSecureInput() {
        guard secureInputCheck == nil else { return }
        let timer = CFRunLoopTimerCreateWithHandler(kCFAllocatorDefault, CFAbsoluteTimeGetCurrent() + 0.25, 0.25, 0, 0) { [weak self] _ in
            if IsSecureEventInputEnabled() {
                self?.release()
            }
        }
        secureInputCheck = timer
        CFRunLoopAddTimer(CFRunLoopGetCurrent(), timer, .commonModes)
    }

    private func release() {
        state.release()
        if let secureInputCheck {
            CFRunLoopTimerInvalidate(secureInputCheck)
        }
        secureInputCheck = nil
    }
}

/// Tells when a keyboard is connected. One that reconnects comes back without its remaps.
private final class KeyboardWatch {
    private let onConnect: () -> Void
    private var port: IONotificationPortRef?
    private var iterator: io_iterator_t = IO_OBJECT_NULL
    private var settling: Task<Void, Never>?

    init(onConnect: @escaping () -> Void) {
        self.onConnect = onConnect
    }

    /// The notification holds the watch until stop, so its callback never reaches a watch that is gone.
    func start() {
        guard port == nil, let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        self.port = port
        IONotificationPortSetDispatchQueue(port, .main)
        let added: IOServiceMatchingCallback = { watch, iterator in
            guard let watch else { return }
            let found = Unmanaged<KeyboardWatch>.fromOpaque(watch).takeUnretainedValue()
            // Safe: the port delivers on the main queue.
            MainActor.assumeIsolated {
                found.drain(iterator)
                found.connected()
            }
        }
        let this = Unmanaged.passRetained(self).toOpaque()
        IOServiceAddMatchingNotification(port, kIOFirstMatchNotification, IOServiceMatching("IOHIDEventService"), added, this, &iterator)
        // The notification is armed only once those already there have been read.
        drain(iterator)
    }

    /// Releasing the iterator takes the notification away. The port goes after it, and with it the hold from start.
    func stop() {
        guard let port else { return }
        self.port = nil
        settling?.cancel()
        settling = nil
        IOObjectRelease(iterator)
        iterator = IO_OBJECT_NULL
        IONotificationPortDestroy(port)
        Unmanaged.passUnretained(self).release()
    }

    private func drain(_ iterator: io_iterator_t) {
        while case let service = IOIteratorNext(iterator), service != IO_OBJECT_NULL {
            IOObjectRelease(service)
        }
    }

    /// One keyboard is several services, and the event system lists them a moment after they appear.
    private func connected() {
        settling?.cancel()
        settling = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.onConnect()
        }
    }
}
