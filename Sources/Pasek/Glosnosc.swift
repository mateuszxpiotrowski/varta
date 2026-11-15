import AppKit
import SwiftUI
import IOKit.ps
import Carbon.HIToolbox
import ServiceManagement
import ApplicationServices
import Network
import QuartzCore
import CoreAudio
import Combine
import UniformTypeIdentifiers
import ScreenCaptureKit

// MARK: - Głośność (CoreAudio)

/// Zasobnik pokazywał zahardkodowaną ikonę głośnika. Tu czytamy realny stan domyślnego
/// wyjścia i reagujemy na zmiany – klawisze głośności, inne aplikacje, zmiana urządzenia.
final class VolumeMonitor: ObservableObject {
    static let shared = VolumeMonitor()

    @Published private(set) var level: Float = 0        // 0…1
    @Published private(set) var muted = false
    @Published private(set) var available = false

    private var device = AudioObjectID(kAudioObjectUnknown)
    private var listeners: [(device: AudioObjectID,
                             address: AudioObjectPropertyAddress,
                             block: AudioObjectPropertyListenerBlock)] = []

    var symbol: String {
        guard available else { return "speaker.slash" }
        if muted || level <= 0.001 { return "speaker.slash.fill" }
        if level < 0.34 { return "speaker.wave.1.fill" }
        if level < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    private static func address(_ selector: AudioObjectPropertySelector,
                                _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                                _ element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain)
        -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
    }

    private init() {
        var a = Self.address(kAudioHardwarePropertyDefaultOutputDevice)
        let system = AudioObjectID(kAudioObjectSystemObject)
        AudioObjectAddPropertyListenerBlock(system, &a, DispatchQueue.main) { [weak self] _, _ in
            self?.attachToDefaultDevice()
        }
        attachToDefaultDevice()
    }

    private func attachToDefaultDevice() {
        var a = Self.address(kAudioHardwarePropertyDefaultOutputDevice)
        var dev = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let st = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject),
                                            &a, 0, nil, &size, &dev)
        guard st == noErr, dev != kAudioObjectUnknown else {
            available = false
            return
        }
        removeDeviceListeners()      // bez tego nasłuchy narastają przy każdej zmianie
        device = dev
        for selector in [kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyMute] {
            let pa = Self.address(selector, kAudioDevicePropertyScopeOutput)
            addDeviceListener(dev, pa) { [weak self] _, _ in self?.refresh() }
        }
        refresh()
    }

    private func addDeviceListener(_ dev: AudioObjectID,
                                   _ addr: AudioObjectPropertyAddress,
                                   _ block: @escaping AudioObjectPropertyListenerBlock) {
        var a = addr
        guard AudioObjectAddPropertyListenerBlock(dev, &a, DispatchQueue.main, block) == noErr
        else { return }
        listeners.append((dev, addr, block))
    }

    private func removeDeviceListeners() {
        for l in listeners {
            var a = l.address
            AudioObjectRemovePropertyListenerBlock(l.device, &a, DispatchQueue.main, l.block)
        }
        listeners.removeAll()
    }

    private func refresh() {
        guard device != kAudioObjectUnknown else { available = false; return }
        let fresh = Self.readLevel(device)
        available = fresh != nil
        if let fresh, abs(fresh - level) > 0.0005 { level = fresh }
        let m = Self.readMute(device)
        if m != muted { muted = m }
    }

    private static func readLevel(_ dev: AudioObjectID) -> Float? {
        // Część urządzeń nie ma kanału głównego – wtedy czytamy lewy.
        for element in [kAudioObjectPropertyElementMain, 1] {
            var a = address(kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyScopeOutput,
                            AudioObjectPropertyElement(element))
            guard AudioObjectHasProperty(dev, &a) else { continue }
            var v: Float32 = 0
            var size = UInt32(MemoryLayout<Float32>.size)
            if AudioObjectGetPropertyData(dev, &a, 0, nil, &size, &v) == noErr { return v }
        }
        return nil
    }

    private static func readMute(_ dev: AudioObjectID) -> Bool {
        var a = address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)
        guard AudioObjectHasProperty(dev, &a) else { return false }
        var v: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(dev, &a, 0, nil, &size, &v) == noErr else { return false }
        return v != 0
    }

    func set(_ newLevel: Float) {
        guard device != kAudioObjectUnknown else { return }
        let clamped = min(max(newLevel, 0), 1)
        for element in [kAudioObjectPropertyElementMain, 1, 2] {
            var a = Self.address(kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyScopeOutput,
                                 AudioObjectPropertyElement(element))
            var settable: DarwinBoolean = false
            guard AudioObjectHasProperty(device, &a),
                  AudioObjectIsPropertySettable(device, &a, &settable) == noErr,
                  settable.boolValue else { continue }
            var v = Float32(clamped)
            AudioObjectSetPropertyData(device, &a, 0, nil, UInt32(MemoryLayout<Float32>.size), &v)
            if element == kAudioObjectPropertyElementMain { break }   // główny wystarczy
        }
        if clamped > 0, muted { setMuted(false) }
        level = clamped
    }

    func setMuted(_ on: Bool) {
        guard device != kAudioObjectUnknown else { return }
        var a = Self.address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)
        var settable: DarwinBoolean = false
        guard AudioObjectHasProperty(device, &a),
              AudioObjectIsPropertySettable(device, &a, &settable) == noErr,
              settable.boolValue else { return }
        var v: UInt32 = on ? 1 : 0
        AudioObjectSetPropertyData(device, &a, 0, nil, UInt32(MemoryLayout<UInt32>.size), &v)
        muted = on
    }

    func toggleMute() { setMuted(!muted) }
}
