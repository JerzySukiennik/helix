// iPhone side of the hardware test: audio route details and the system's hidden routing objects for AirPods.
import Foundation
import AVFoundation
import MediaPlayer
import UIKit

enum PlatformProbe {
    static let words = ["batter", "listen", "airpod", "spatial", "headtrack", "product", "model", "routename", "routeuid", "inear",
                        "b298", "b515", "b698", "capab", "conversation", "adaptive", "noise", "transparen", "subtype", "firmware", "serial"]

    static func model() -> String {
        var size = 0
        sysctlbyname("hw.machine", nil, &size, nil, 0)
        var machine = [CChar](repeating: 0, count: size)
        sysctlbyname("hw.machine", &machine, &size, nil, 0)
        return String(cString: machine)
    }

    static func route(_ diag: Diag) {
        let session = AVAudioSession.sharedInstance()
        for o in session.currentRoute.outputs {
            diag.log("route out: \(o.portType.rawValue) | \(o.portName) | spatial \(o.isSpatialAudioEnabled) | channels \(o.channels?.count ?? 0)")
        }
        for i in session.currentRoute.inputs {
            diag.log("route in: \(i.portType.rawValue) | \(i.portName)")
        }
        diag.log(String(format: "session: rate %.0f | buffer %.4f | latency %.4f | volume %.2f | multichannel %@",
                        session.sampleRate, session.ioBufferDuration, session.outputLatency, session.outputVolume,
                        session.supportsMultichannelContent ? "yes" : "no"))
    }

    @MainActor
    static func control(_ diag: Diag) async {
        for name in ["MPAVRoutingController", "MPAVRoute", "MPAVBatteryLevel", "AVOutputContext", "AVOutputDevice"] {
            if let cls = NSClassFromString(name) {
                diag.log("class \(name): " + Runtime.methods(of: cls, matching: words).joined(separator: ", "))
            } else {
                diag.log("class \(name): missing")
            }
        }
        diag.write()

        let routeKeys = ["routeName", "routeUID", "productIdentifier", "isAirpodsRoute", "isB298Route", "isB515Route", "isB698Route",
                         "batteryLevel", "availableBluetoothListeningModes", "bluetoothListeningMode", "supportsHeadTrackedSpatialAudio",
                         "isHeadTrackedSpatialAudioActive", "headTrackedSpatialAudioMode", "routeSubtype", "routeType", "isPicked"]
        var picked: NSObject?
        if let cls = NSClassFromString("MPAVRoutingController") as? NSObject.Type {
            let controller = cls.init()
            diag.log("controller: \(controller)")
            Runtime.set(controller, "discoveryMode", 3)
            try? await Task.sleep(for: .seconds(2.5))
            if let route = Runtime.value(controller, "pickedRoute") as? NSObject {
                picked = route
                diag.log("picked: " + Runtime.describe(route, keys: routeKeys))
                if let battery = Runtime.value(route, "batteryLevel") as? NSObject {
                    diag.log("battery: " + Runtime.describe(battery, keys: ["leftPercentage", "rightPercentage", "casePercentage", "singlePercentage"]))
                }
            } else {
                diag.log("picked: none")
            }
            if let routes = Runtime.value(controller, "availableRoutes") as? [NSObject] {
                for route in routes { diag.log("route: " + Runtime.describe(route, keys: routeKeys)) }
            }
            Runtime.set(controller, "discoveryMode", 0)
        }
        diag.write()

        let deviceKeys = ["name", "deviceName", "modelID", "deviceSubType", "deviceType", "batteryLevel", "availableBluetoothListeningModes",
                          "currentBluetoothListeningMode", "isInEarDetectionEnabled", "supportsHeadTrackedSpatialAudio", "headTrackedSpatialAudioMode",
                          "firmwareVersion", "serialNumber", "manufacturer", "isConversationDetectionEnabled", "supportsConversationDetection"]
        var device: NSObject?
        if let cls = NSClassFromString("AVOutputContext") as? NSObject.Type {
            let selector = NSSelectorFromString("sharedSystemAudioContext")
            if cls.responds(to: selector), let context = cls.perform(selector)?.takeUnretainedValue() as? NSObject {
                diag.log("context: \(context)")
                if let d = Runtime.value(context, "outputDevice") as? NSObject {
                    device = d
                    diag.log("device: " + Runtime.describe(d, keys: deviceKeys))
                }
                if let all = Runtime.value(context, "outputDevices") as? [NSObject] {
                    for d in all { diag.log("devices: " + Runtime.describe(d, keys: deviceKeys)) }
                    if device == nil { device = all.first }
                }
            } else {
                diag.log("context: unavailable")
            }
        }
        diag.write()

        if let route = picked, let modes = Runtime.value(route, "availableBluetoothListeningModes") as? [String], modes.count > 1,
           let current = Runtime.value(route, "bluetoothListeningMode") as? String,
           let other = modes.first(where: { $0 != current && $0.lowercased().contains("transparen") }) ?? modes.first(where: { $0 != current }) {
            let selector = NSSelectorFromString("setBluetoothListeningMode:error:")
            if route.responds(to: selector), let method = class_getInstanceMethod(type(of: route), selector) {
                typealias Setter = @convention(c) (AnyObject, Selector, NSString, AutoreleasingUnsafeMutablePointer<NSError?>?) -> Bool
                let call = unsafeBitCast(method_getImplementation(method), to: Setter.self)
                var error: NSError?
                let ok = call(route, selector, other as NSString, &error)
                diag.log("route mode \(current) -> \(other): \(ok) error \(String(describing: error))")
                try? await Task.sleep(for: .seconds(3))
                diag.log("route mode now: \(String(describing: Runtime.value(route, "bluetoothListeningMode")))")
                var back: NSError?
                let restored = call(route, selector, current as NSString, &back)
                diag.log("route mode restore: \(restored) error \(String(describing: back))")
            }
        } else {
            diag.log("route mode test skipped")
        }

        if let d = device, let modes = Runtime.value(d, "availableBluetoothListeningModes") as? [String], modes.count > 1,
           let current = Runtime.value(d, "currentBluetoothListeningMode") as? String,
           let other = modes.first(where: { $0 != current && $0.lowercased().contains("transparen") }) ?? modes.first(where: { $0 != current }) {
            let selector = NSSelectorFromString("setCurrentBluetoothListeningMode:error:")
            if d.responds(to: selector), let method = class_getInstanceMethod(type(of: d), selector) {
                typealias Setter = @convention(c) (AnyObject, Selector, NSString, AutoreleasingUnsafeMutablePointer<NSError?>?) -> Bool
                let call = unsafeBitCast(method_getImplementation(method), to: Setter.self)
                var error: NSError?
                let ok = call(d, selector, other as NSString, &error)
                diag.log("device mode \(current) -> \(other): \(ok) error \(String(describing: error))")
                try? await Task.sleep(for: .seconds(3))
                diag.log("device mode now: \(String(describing: Runtime.value(d, "currentBluetoothListeningMode")))")
                var back: NSError?
                let restored = call(d, selector, current as NSString, &back)
                diag.log("device mode restore: \(restored) error \(String(describing: back))")
            }
        } else {
            diag.log("device mode test skipped")
        }
    }
}
