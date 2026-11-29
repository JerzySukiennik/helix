// Mac side of the hardware test: what the Bluetooth stack exposes for AirPods, listening-mode switching and the accessory channel.
import Foundation
import AVFoundation
import IOBluetooth
import CoreAudio

enum PlatformProbe {
    static let keys = ["isANCSupported", "isTransparencySupported", "listeningMode", "listeningModeConfigs", "batteryPercentLeft",
                       "batteryPercentRight", "batteryPercentCase", "batteryPercentCombined", "batteryPercentSingle", "headsetBattery",
                       "inEar", "inEarDetect", "isInEarDetectionSupported", "primaryInEar", "secondaryInEar", "primaryBud", "micMode",
                       "leftClickHoldMode", "rightClickHoldMode", "leftDoubleTap", "rightDoubleTap", "autoAnswerCalls",
                       "crownRotationDirection", "isSmartRoutingSupported", "isSmartRoutingEnabled", "isAdvancedAppleAudioDevice",
                       "isMultiBatteryDevice", "isEnhancedDoubleTapSupported", "isMagicCloudPairingCapable"]
    static var channelProbe: AccessoryChannelProbe?

    static func model() -> String {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        var value = [CChar](repeating: 0, count: size)
        sysctlbyname("hw.model", &value, &size, nil, 0)
        return String(cString: value)
    }

    static func pods() -> IOBluetoothDevice? {
        let all = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        return all.first { $0.isConnected() && (Runtime.flag($0, "isANCSupported") || ($0.name ?? "").localizedCaseInsensitiveContains("airpods")) }
    }

    static func route(_ diag: Diag) {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        var name: Unmanaged<CFString>?
        var nameSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var nameAddress = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName, mScope: kAudioObjectPropertyScopeGlobal,
                                                     mElement: kAudioObjectPropertyElementMain)
        AudioObjectGetPropertyData(device, &nameAddress, 0, nil, &nameSize, &name)
        var transport = UInt32(0)
        var transportSize = UInt32(MemoryLayout<UInt32>.size)
        var transportAddress = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyTransportType,
                                                          mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectGetPropertyData(device, &transportAddress, 0, nil, &transportSize, &transport)
        var rate = Float64(0)
        var rateSize = UInt32(MemoryLayout<Float64>.size)
        var rateAddress = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyNominalSampleRate,
                                                     mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectGetPropertyData(device, &rateAddress, 0, nil, &rateSize, &rate)
        let label = name?.takeRetainedValue() as String? ?? "?"
        diag.log("default output: \(label) | bluetooth \(transport == kAudioDeviceTransportTypeBluetooth) | rate \(rate)")
    }

    @MainActor
    static func control(_ diag: Diag) async {
        let all = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        diag.log("paired devices: \(all.count)")
        for d in all {
            diag.log("paired: \(d.name ?? "?") | connected \(d.isConnected()) | anc \(Runtime.flag(d, "isANCSupported"))")
        }
        guard let device = pods() else {
            diag.log("no connected AirPods found over Bluetooth")
            return
        }
        diag.log("pods: \(device.name ?? "?") | " + Runtime.describe(device, keys: keys))
        diag.write()

        if let before = Runtime.number(device, "listeningMode") {
            let target = before == 3 ? 2 : 3
            let done = Runtime.set(device, "listeningMode", NSNumber(value: target))
            diag.log("listening mode \(before) -> \(target): setter \(done)")
            try? await Task.sleep(for: .seconds(3))
            diag.log("listening mode now: \(String(describing: Runtime.number(device, "listeningMode")))")
            Runtime.set(device, "listeningMode", NSNumber(value: before))
            try? await Task.sleep(for: .seconds(1.5))
            diag.log("listening mode restored: \(String(describing: Runtime.number(device, "listeningMode")))")
        } else {
            diag.log("listening mode not readable")
        }
        diag.write()

        diag.section("accessory channel")
        let probe = AccessoryChannelProbe(diag: diag)
        channelProbe = probe
        probe.open(device)
        try? await Task.sleep(for: .seconds(6))
        probe.close()
        diag.write()

        diag.section("headphone manager")
        Runtime.load("HeadphoneManager")
        if let cls = NSClassFromString("HPMHeadphoneManager") as? NSObject.Type {
            diag.log("creating HPMHeadphoneManager")
            diag.write()
            let manager = cls.init()
            try? await Task.sleep(for: .seconds(2.5))
            for key in ["connectedHeadphones", "pairedHeadphones"] {
                diag.log("\(key): \(String(describing: Runtime.value(manager, key)).prefix(600))")
            }
        } else {
            diag.log("HPMHeadphoneManager missing")
        }
    }
}

final class AccessoryChannelProbe: NSObject, IOBluetoothL2CAPChannelDelegate {
    private let diag: Diag
    private var channel: IOBluetoothL2CAPChannel?
    private var received = 0

    init(diag: Diag) {
        self.diag = diag
    }

    func open(_ device: IOBluetoothDevice) {
        var opened: IOBluetoothL2CAPChannel?
        let result = device.openL2CAPChannelSync(&opened, withPSM: 0x1001, delegate: self)
        channel = opened
        diag.log(String(format: "open psm 0x1001: 0x%08x channel %@", result, opened == nil ? "nil" : "ok"))
    }

    func close() {
        diag.log("channel packets received: \(received)")
        channel?.close()
        channel = nil
    }

    private func send(_ bytes: [UInt8], _ label: String) {
        var copy = bytes
        let result = channel?.writeSync(&copy, length: UInt16(copy.count)) ?? -1
        diag.log(String(format: "send %@: 0x%08x", label, result))
    }

    func l2capChannelOpenComplete(_ l2capChannel: IOBluetoothL2CAPChannel!, status error: IOReturn) {
        diag.log(String(format: "open complete: 0x%08x", error))
        guard error == kIOReturnSuccess else { return }
        send([0x00, 0x00, 0x04, 0x00, 0x01, 0x00, 0x02, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00], "handshake")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            self.send([0x04, 0x00, 0x04, 0x00, 0x4D, 0x00, 0xFF, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00], "features")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            self.send([0x04, 0x00, 0x04, 0x00, 0x0F, 0x00, 0xFF, 0xFF, 0xFF, 0xFF], "notifications")
        }
    }

    func l2capChannelData(_ l2capChannel: IOBluetoothL2CAPChannel!, data dataPointer: UnsafeMutableRawPointer!, length dataLength: Int) {
        received += 1
        guard received <= 30, let dataPointer else { return }
        let bytes = UnsafeBufferPointer(start: dataPointer.assumingMemoryBound(to: UInt8.self), count: min(dataLength, 64))
        diag.log("recv \(dataLength): " + bytes.map { String(format: "%02x", $0) }.joined(separator: " "))
    }

    func l2capChannelClosed(_ l2capChannel: IOBluetoothL2CAPChannel!) {
        diag.log("channel closed")
    }
}
