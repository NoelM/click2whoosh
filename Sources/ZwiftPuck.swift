// Zwift Click V2 right puck over Bluetooth (protocol from BikeControl).
import CoreBluetooth
import SwiftUI

// MARK: - Bluetooth bridge

let rightPuckType: UInt8 = 0x0A // Zwift manufacturer data (0x094A), device-type byte
let serviceUUID = CBUUID(string: "0000FC82-0000-1000-8000-00805F9B34FB")
let asyncUUID = CBUUID(string: "00000002-19CA-4651-86E5-FA29DCDD09D1")
let syncRxUUID = CBUUID(string: "00000003-19CA-4651-86E5-FA29DCDD09D1")
let syncTxUUID = CBUUID(string: "00000004-19CA-4651-86E5-FA29DCDD09D1")
let handshake = Data("RideOn".utf8) + Data([0x02, 0x03])
let controllerNotification: UInt8 = 0x23

enum BridgeState: Equatable {
    case bluetoothOff, searching, connecting, active

    var text: String {
        switch self {
        case .bluetoothOff: "Bluetooth is off or not allowed"
        case .searching: "Looking for Zwift Click V2…"
        case .connecting: "Connecting to Zwift Click V2…"
        case .active: "Zwift Click V2 connected"
        }
    }
}

final class Bridge: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    @Published var state: BridgeState = .bluetoothOff
    @Published var lastPress = ""
    let server = OBCServer()

    private var central: CBCentralManager!
    private var puck: CBPeripheral?
    /// Button ID held for each pressed button, so a mapping change mid-press can't leave it stuck.
    private var held: [PuckButton: UInt8] = [:]

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: nil)
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.releaseAll() }
    }

    private func releaseAll() {
        held.values.forEach { server.send($0, pressed: false) }
        held.removeAll()
    }

    private func update(_ map: UInt32) {
        for button in PuckButton.allCases {
            let pressed = map & button.bit == 0
            if pressed, held[button] == nil {
                lastPress = "\(button.label) → \(button.command.label)"
                if let id = button.command.buttonID { held[button] = id; server.send(id, pressed: true) }
            } else if !pressed, let id = held.removeValue(forKey: button) {
                server.send(id, pressed: false)
            }
        }
    }

    /// Message = 0x23 + protobuf; field 1 (varint) is the button map.
    private func handle(_ data: Data) {
        guard data.first == controllerNotification else { return }
        let d = Array(data.dropFirst())
        var i = 0
        func varint() -> UInt64 {
            var v: UInt64 = 0, shift: UInt64 = 0
            while i < d.count {
                let b = d[i]; i += 1
                v |= UInt64(b & 0x7F) << shift
                if b & 0x80 == 0 { break }
                shift += 7
            }
            return v
        }
        while i < d.count {
            let tag = varint()
            switch tag & 7 {
            case 0:
                let v = varint()
                if tag >> 3 == 1 { update(UInt32(truncatingIfNeeded: v)); return }
            case 2: i += Int(varint())
            default: return
            }
        }
    }

    // MARK: CoreBluetooth

    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        guard c.state == .poweredOn else { state = .bluetoothOff; releaseAll(); return }
        if let puck { state = .connecting; c.connect(puck) } else { state = .searching; c.scanForPeripherals(withServices: nil) }
    }

    func centralManager(_ c: CBCentralManager, didDiscover p: CBPeripheral,
                        advertisementData ad: [String: Any], rssi: NSNumber) {
        guard puck == nil, let m = ad[CBAdvertisementDataManufacturerDataKey] as? Data, m.count >= 3,
              m[m.startIndex] == 0x4A, m[m.startIndex + 1] == 0x09, m[m.startIndex + 2] == rightPuckType
        else { return }
        puck = p
        p.delegate = self
        c.stopScan()
        state = .connecting
        c.connect(p)
    }

    func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) { p.discoverServices([serviceUUID]) }

    // The puck sleeps and drops often: keep a pending connect open forever.
    func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        releaseAll()
        state = .connecting
        c.connect(p)
    }

    func centralManager(_ c: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) { c.connect(p) }

    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        p.services?.forEach { p.discoverCharacteristics([asyncUUID, syncRxUUID, syncTxUUID], for: $0) }
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        for c in s.characteristics ?? [] where c.uuid == asyncUUID || c.uuid == syncTxUUID {
            p.setNotifyValue(true, for: c)
        }
    }

    // Handshake only once both subscriptions are live, as BikeControl does.
    func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor c: CBCharacteristic, error: Error?) {
        guard error == nil, let chars = c.service?.characteristics,
              chars.filter({ ($0.uuid == asyncUUID || $0.uuid == syncTxUUID) && $0.isNotifying }).count == 2,
              let rx = chars.first(where: { $0.uuid == syncRxUUID })
        else { return }
        p.writeValue(handshake, for: rx, type: .withoutResponse)
        state = .active
    }

    func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        if let d = c.value { handle(d) }
    }
}
