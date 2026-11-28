// Click2Whoosh: Zwift Click V2 (right puck only) -> MyWhoosh keyboard shortcuts.
// Protocol from BikeControl (zwift_ride.dart, zwift_clickv2_right_side.dart, constants.dart).
import ApplicationServices
import CoreBluetooth
import SwiftUI

// MARK: - MyWhoosh commands (keys from BikeControl's my_whoosh.dart)

enum Command: String, CaseIterable, Identifiable {
    case none, shiftUp, shiftDown, steerLeft, steerRight, toggleUI
    case peace, wave, fistBump, dab, elbowFlick, toast, thumbsUp
    case up, down, left, right, enter, escape

    var id: String { rawValue }

    var label: String {
        switch self {
        case .none: "Nothing"
        case .shiftUp: "Shift up (K)"
        case .shiftDown: "Shift down (I)"
        case .steerLeft: "Steer left (A, hold)"
        case .steerRight: "Steer right (D, hold)"
        case .toggleUI: "Toggle UI (H)"
        case .peace: "Emote: Peace (1)"
        case .wave: "Emote: Wave (2)"
        case .fistBump: "Emote: Fist bump (3)"
        case .dab: "Emote: Dab (4)"
        case .elbowFlick: "Emote: Elbow flick (5)"
        case .toast: "Emote: Toast (6)"
        case .thumbsUp: "Emote: Thumbs up (7)"
        case .up: "Arrow up"
        case .down: "Arrow down"
        case .left: "Arrow left"
        case .right: "Arrow right"
        case .enter: "Return"
        case .escape: "Escape"
        }
    }

    /// macOS virtual key code.
    var key: CGKeyCode? {
        switch self {
        case .none: nil
        case .shiftUp: 40      // K
        case .shiftDown: 34    // I
        case .steerLeft: 0     // A
        case .steerRight: 2    // D
        case .toggleUI: 4      // H
        case .peace: 18
        case .wave: 19
        case .fistBump: 20
        case .dab: 21
        case .elbowFlick: 23
        case .toast: 22
        case .thumbsUp: 26
        case .up: 126
        case .down: 125
        case .left: 123
        case .right: 124
        case .enter: 36
        case .escape: 53
        }
    }
}

// MARK: - Right puck buttons (button map bits are 0 while pressed)

enum PuckButton: String, CaseIterable, Identifiable {
    case plus, b, a, y, z

    var id: String { rawValue }
    var label: String { self == .plus ? "+" : rawValue.uppercased() }

    var bit: UInt32 {
        switch self {
        case .plus: 0x01000
        case .a: 0x00010
        case .b: 0x00020
        case .y: 0x00040
        case .z: 0x00080
        }
    }

    /// BikeControl's right-side-only layout: + shifts up, B shifts down.
    var defaultCommand: Command {
        switch self {
        case .plus: .shiftUp
        case .b: .shiftDown
        case .y: .toggleUI
        case .a, .z: .none
        }
    }

    var defaultsKey: String { "map.\(rawValue)" }

    var command: Command {
        UserDefaults.standard.string(forKey: defaultsKey).flatMap(Command.init) ?? defaultCommand
    }
}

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
        case .connecting: "Connecting…"
        case .active: "Bridge active"
        }
    }
}

final class Bridge: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    @Published var state: BridgeState = .bluetoothOff
    @Published var lastPress = ""
    @Published var accessibilityOK = AXIsProcessTrusted()

    private var central: CBCentralManager!
    private var puck: CBPeripheral?
    /// Key held for each pressed button, so a mapping change mid-press can't leave a key stuck.
    private var held: [PuckButton: CGKeyCode] = [:]

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: nil)
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.releaseAll() }
        // Accessibility can be granted while we run; poll so the window updates.
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            let ok = AXIsProcessTrusted()
            if self?.accessibilityOK != ok { self?.accessibilityOK = ok }
        }
    }

    func requestAccessibility() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        accessibilityOK = AXIsProcessTrustedWithOptions(opts)
    }

    // MARK: keys

    private func post(_ key: CGKeyCode, down: Bool) {
        CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: down)?.post(tap: .cghidEventTap)
    }

    private func releaseAll() {
        held.values.forEach { post($0, down: false) }
        held.removeAll()
    }

    private func update(_ map: UInt32) {
        for button in PuckButton.allCases {
            let pressed = map & button.bit == 0
            if pressed, held[button] == nil {
                lastPress = "\(button.label) → \(button.command.label)"
                if let key = button.command.key { held[button] = key; post(key, down: true) }
            } else if !pressed, let key = held.removeValue(forKey: button) {
                post(key, down: false)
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

// MARK: - UI

struct MappingRow: View {
    let button: PuckButton
    @AppStorage private var command: Command

    init(button: PuckButton) {
        self.button = button
        _command = AppStorage(wrappedValue: button.defaultCommand, button.defaultsKey)
    }

    var body: some View {
        Picker("Button \(button.label)", selection: $command) {
            ForEach(Command.allCases) { Text($0.label).tag($0) }
        }
    }
}

struct ContentView: View {
    @EnvironmentObject var bridge: Bridge

    var body: some View {
        Form {
            Section {
                Label(bridge.state.text, systemImage: bridge.state == .active ? "checkmark.circle.fill" : "circle.dashed")
                    .foregroundStyle(bridge.state == .active ? .green : .secondary)
                if !bridge.lastPress.isEmpty {
                    Text("Last press: \(bridge.lastPress)").font(.caption).foregroundStyle(.secondary)
                }
                if !bridge.accessibilityOK {
                    HStack {
                        Text("Allow Accessibility so keys reach MyWhoosh.")
                        Spacer()
                        Button("Open settings") { bridge.requestAccessibility() }
                    }
                }
            }
            Section("Right puck → MyWhoosh") {
                ForEach(PuckButton.allCases) { MappingRow(button: $0) }
            }
            Text("Keys go to the frontmost app: keep MyWhoosh in front.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
        .frame(width: 380)
        .fixedSize()
    }
}

@main
struct Click2WhooshApp: App {
    @StateObject private var bridge = Bridge()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("Click2Whoosh", id: "main") {
            ContentView().environmentObject(bridge)
        }
        .windowResizability(.contentSize)

        MenuBarExtra {
            Text(bridge.state.text)
            Button("Settings…") { openWindow(id: "main"); NSApp.activate(ignoringOtherApps: true) }
            Divider()
            Button("Quit Click2Whoosh") { NSApp.terminate(nil) }.keyboardShortcut("q")
        } label: {
            Image(systemName: bridge.state == .active ? "bicycle.circle.fill" : "bicycle.circle")
        }
    }
}
