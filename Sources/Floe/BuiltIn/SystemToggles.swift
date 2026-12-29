//
//  SystemToggles.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
import AudioToolbox
import CoreAudio
import CoreWLAN
import Foundation

/// The mute of a sound device's output or input. Tests make one of their own, so none mutes the Mac they run on.
struct MuteSwitch {
    /// Nil when the device has no mute, or none that can be set.
    var isMuted: () -> Bool?
    /// Answers whether the device took it.
    var set: (Bool) -> Bool
}

extension MuteSwitch {
    init(device: AudioDeviceID, scope: AudioObjectPropertyScope) {
        let address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        let size = UInt32(MemoryLayout<UInt32>.size)
        isMuted = {
            var address = address
            var muted: UInt32 = 0
            var read = size
            var settable: DarwinBoolean = false
            guard AudioObjectHasProperty(device, &address),
                  AudioObjectIsPropertySettable(device, &address, &settable) == noErr, settable.boolValue,
                  AudioObjectGetPropertyData(device, &address, 0, nil, &read, &muted) == noErr
            else { return nil }
            return muted != 0
        }
        set = { mute in
            var address = address
            var muted: UInt32 = mute ? 1 : 0
            return AudioObjectSetPropertyData(device, &address, 0, nil, size, &muted) == noErr
        }
    }
}

/// The system commands that flip a setting. Each returns the line the HUD shows, which says
/// what the setting is now or why it did not change.
enum SystemToggle {
    // MARK: Wi-Fi

    static func flipWiFi() -> String {
        guard let interface = CWWiFiClient.shared().interface() else { return String(localized: "This Mac has no Wi-Fi", bundle: .floe) }
        let turnOn = !interface.powerOn()
        do {
            try interface.setPower(turnOn)
            return turnOn ? String(localized: "Wi-Fi On", bundle: .floe) : String(localized: "Wi-Fi Off", bundle: .floe)
        } catch {
            Log.app.error("Wi-Fi was not switched: \(error.localizedDescription)")
            return turnOn
                ? String(localized: "Couldn't turn Wi-Fi on", bundle: .floe)
                : String(localized: "Couldn't turn Wi-Fi off", bundle: .floe)
        }
    }

    // MARK: Mute

    static func flipMute() -> String {
        guard let device = defaultOutputDevice() else { return String(localized: "No sound output", bundle: .floe) }
        let mute = MuteSwitch(device: device, scope: kAudioDevicePropertyScopeOutput)
        guard let isMuted = mute.isMuted() else { return String(localized: "This output can't be muted", bundle: .floe) }
        guard mute.set(!isMuted) else { return String(localized: "Couldn't change the sound", bundle: .floe) }
        return isMuted ? String(localized: "Unmuted", bundle: .floe, comment: "Said after the sound was turned back on.") : String(localized: "Muted", bundle: .floe, comment: "Said after the sound was turned off.")
    }

    /// Mutes or unmutes the microphone in use. Nil stands for a Mac without one.
    static func flipMicrophone(_ microphone: MuteSwitch? = AudioDevices.defaultDevice(.input).map { MuteSwitch(device: $0, scope: kAudioDevicePropertyScopeInput) }) -> String {
        guard let microphone else { return String(localized: "No microphone", bundle: .floe) }
        guard let isMuted = microphone.isMuted() else { return String(localized: "This microphone can't be muted", bundle: .floe) }
        guard microphone.set(!isMuted) else { return String(localized: "Couldn't change the microphone", bundle: .floe) }
        return isMuted ? String(localized: "Microphone Unmuted", bundle: .floe) : String(localized: "Microphone Muted", bundle: .floe)
    }

    // MARK: Volume

    /// One press of a volume key: a sixteenth of the range.
    static let volumeStep: Float = 1.0 / 16

    /// The volume after a step, kept between silence and full.
    static func volume(_ volume: Float, steppedBy step: Float) -> Float {
        min(1, max(0, volume + step))
    }

    static func stepVolume(by step: Float) -> String {
        guard let device = defaultOutputDevice() else { return String(localized: "No sound output", bundle: .floe) }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var current: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        var settable: DarwinBoolean = false
        guard AudioObjectHasProperty(device, &address),
              AudioObjectIsPropertySettable(device, &address, &settable) == noErr, settable.boolValue,
              AudioObjectGetPropertyData(device, &address, 0, nil, &size, &current) == noErr
        else { return String(localized: "This output has no volume to change", bundle: .floe) }
        var stepped = volume(current, steppedBy: step)
        guard AudioObjectSetPropertyData(device, &address, 0, nil, size, &stepped) == noErr else { return String(localized: "Couldn't change the sound", bundle: .floe) }
        return String(localized: "Volume \(Int((stepped * 100).rounded()))%", bundle: .floe, comment: "Said after the volume changed. The placeholder is a number from 0 to 100.")
    }

    // MARK: Bluetooth

    /// macOS has no public call that turns Bluetooth on or off; these two are the ones its own settings use.
    private static let bluetoothPower: (get: @convention(c) () -> Int32, set: @convention(c) (Int32) -> Int32)? = {
        guard let handle = dlopen("/System/Library/Frameworks/IOBluetooth.framework/IOBluetooth", RTLD_NOW),
              let get = dlsym(handle, "IOBluetoothPreferenceGetControllerPowerState"),
              let set = dlsym(handle, "IOBluetoothPreferenceSetControllerPowerState") else { return nil }
        return (unsafeBitCast(get, to: (@convention(c) () -> Int32).self), unsafeBitCast(set, to: (@convention(c) (Int32) -> Int32).self))
    }()

    static func flipBluetooth() async -> String {
        guard let power = bluetoothPower else { return String(localized: "Couldn't change Bluetooth", bundle: .floe) }
        let turnOn = power.get() == 0
        _ = power.set(turnOn ? 1 : 0)
        // The controller can take a moment to report the new state; the wait sleeps, so the main thread stays free.
        var isOn = power.get() != 0
        for _ in 0 ..< 10 where isOn != turnOn {
            try? await Task.sleep(for: .milliseconds(50))
            isOn = power.get() != 0
        }
        return bluetoothLine(turningOn: turnOn, isOn: isOn)
    }

    /// The HUD line, from the state Bluetooth is in afterwards: the private setter's return value is undocumented.
    static func bluetoothLine(turningOn: Bool, isOn: Bool) -> String {
        guard turningOn == isOn else {
            return turningOn
                ? String(localized: "Couldn't turn Bluetooth on", bundle: .floe)
                : String(localized: "Couldn't turn Bluetooth off", bundle: .floe)
        }
        return turningOn ? String(localized: "Bluetooth On", bundle: .floe) : String(localized: "Bluetooth Off", bundle: .floe)
    }

    // MARK: Disks

    /// Whether a mounted volume is one to eject: a network volume, or a local one macOS places outside
    /// the Mac or calls removable. The rule is Thaw's, from the monitor behind its external drive trigger.
    static func isEjectable(isInternal: Bool?, isRemovable: Bool, isNetwork: Bool) -> Bool {
        isNetwork || isInternal == false || isRemovable
    }

    static func ejectableVolumes() -> [URL] {
        let keys: Set<URLResourceKey> = [.volumeIsInternalKey, .volumeIsRemovableKey, .volumeIsEjectableKey, .volumeIsLocalKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: Array(keys), options: [.skipHiddenVolumes]) ?? []
        return urls.filter { url in
            guard let values = try? url.resourceValues(forKeys: keys) else { return false }
            return isEjectable(
                isInternal: values.volumeIsInternal,
                isRemovable: values.volumeIsRemovable == true || values.volumeIsEjectable == true,
                isNetwork: values.volumeIsLocal == false
            )
        }
    }

    static func ejectDisks() async -> String {
        let volumes = ejectableVolumes()
        guard !volumes.isEmpty else { return String(localized: "No disks to eject", bundle: .floe) }
        let refused = volumes.filter { (try? NSWorkspace.shared.unmountAndEjectDevice(at: $0)) == nil }
        let summary = ejectSummary(ejected: volumes.count - refused.count, refused: refused.map(\.lastPathComponent))
        return refused.isEmpty ? summary : await ejectRefusal(summary, disks: refused.map(\.path))
    }

    /// The line for disks that stayed, with the apps that keep them. Only the user's own can be named, and a search
    /// cut short that found none says nothing of them.
    static func ejectRefusal(
        _ summary: String,
        disks: [String],
        users: @concurrent @Sendable ([String]) async -> OpenFiles.Answer = { await OpenFiles.users(of: $0) },
        running: @concurrent @Sendable () async -> [RunningProcess] = { Processes.running() }
    ) async -> String {
        let answer = await users(disks)
        let names = await OpenFiles.names(of: running().filter { answer.pids.contains($0.pid) })
        guard names.isEmpty else {
            return String(localized: "\(summary). In use by \(OpenFiles.list(names))", bundle: .floe, comment: "The first placeholder is a sentence, such as Couldn't eject Backup. The second is a list of the apps that use the disk.")
        }
        guard answer.isComplete, answer.pids.isEmpty else { return summary }
        return String(localized: "\(summary). None of your apps is using it, but macOS or another user may be", bundle: .floe, comment: "The placeholder is a sentence, such as Couldn't eject Backup.")
    }

    /// The line for the HUD: how many went, or the names of the ones that are in use.
    static func ejectSummary(ejected: Int, refused: [String]) -> String {
        guard refused.isEmpty else {
            return String(localized: "Couldn't eject \(refused.formatted(.list(type: .and)))", bundle: .floe, comment: "The placeholder is a list of disk names.")
        }
        return String(localized: "Ejected disks: \(ejected)", bundle: .floe, comment: "The placeholder is a number.")
    }

    private static func defaultOutputDevice() -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var device = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        return status == noErr && device != kAudioObjectUnknown ? device : nil
    }
}
