// Listens for the Bluetooth LE status beacons that Apple audio devices broadcast (battery, in-ear, lid, charging).
import Foundation
import CoreBluetooth

final class ProximityScanner: NSObject, CBCentralManagerDelegate {
    struct Packet {
        var hex: String
        var type: UInt8
        var rssi: Int
        var name: String
        var count: Int
    }

    private var central: CBCentralManager?
    private(set) var packets: [String: Packet] = [:]
    private(set) var state = "idle"
    private(set) var total = 0
    var onPacket: ((Data, Int) -> Void)?

    func start() {
        if central == nil {
            central = CBCentralManager(delegate: self, queue: .main)
        } else if central?.state == .poweredOn {
            scan()
        }
    }

    func stop() {
        central?.stopScan()
    }

    private func scan() {
        central?.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        state = "scanning"
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn: scan()
        case .unauthorized: state = "unauthorized"
        case .poweredOff: state = "poweredOff"
        case .unsupported: state = "unsupported"
        default: state = "waiting"
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        total += 1
        guard let data = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data, data.count > 3,
              data[data.startIndex] == 0x4C, data[data.startIndex + 1] == 0x00 else { return }
        let bytes = [UInt8](data)
        let hex = bytes.map { String(format: "%02x", $0) }.joined()
        let key = String(hex.prefix(22))
        if var known = packets[key] {
            known.count += 1
            known.rssi = max(known.rssi, RSSI.intValue)
            known.hex = hex
            packets[key] = known
        } else {
            packets[key] = Packet(hex: hex, type: bytes[2], rssi: RSSI.intValue, name: peripheral.name ?? "", count: 1)
        }
        if bytes[2] == 0x07 { onPacket?(data, RSSI.intValue) }
    }
}
