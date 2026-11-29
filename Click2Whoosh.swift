// Click2Whoosh: Zwift Click V2 (right puck only) -> MyWhoosh, as an OpenBikeControl device.
// Zwift side from BikeControl (zwift_ride.dart, zwift_clickv2_right_side.dart, constants.dart).
// MyWhoosh side: OpenBikeControl mDNS/TCP protocol (MIT), github.com/OpenBikeControl/openbikecontrol-protocol.
import CoreBluetooth
import Network
import SwiftUI

// MARK: - MyWhoosh actions (OpenBikeControl button IDs MyWhoosh supports, per BikeControl's my_whoosh.dart)

enum Command: String, CaseIterable, Identifiable {
    case none, shiftUp, shiftDown, up, down, left, right, select, back, menu, home, steerLeft, steerRight, camera

    var id: String { rawValue }

    var label: String {
        switch self {
        case .none: "Nothing"
        case .shiftUp: "Shift up"
        case .shiftDown: "Shift down"
        case .up: "Up"
        case .down: "Down"
        case .left: "Left / look left"
        case .right: "Right / look right"
        case .select: "Select / confirm"
        case .back: "Back / cancel"
        case .menu: "Menu"
        case .home: "Home"
        case .steerLeft: "Steer left (hold)"
        case .steerRight: "Steer right (hold)"
        case .camera: "Camera view"
        }
    }

    var buttonID: UInt8? {
        switch self {
        case .none: nil
        case .shiftUp: 0x01
        case .shiftDown: 0x02
        case .up: 0x10
        case .down: 0x11
        case .left: 0x12
        case .right: 0x13
        case .select: 0x14
        case .back: 0x15
        case .menu: 0x16
        case .home: 0x17
        case .steerLeft: 0x18
        case .steerRight: 0x19
        case .camera: 0x40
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

    /// BikeControl's right-side-only layout (+ up, B down); A and Y keep their Zwift roles.
    var defaultCommand: Command {
        switch self {
        case .plus: .shiftUp
        case .b: .shiftDown
        case .a: .select
        case .y: .menu
        case .z: .none
        }
    }

    var defaultsKey: String { "map.\(rawValue)" }

    var command: Command {
        UserDefaults.standard.string(forKey: defaultsKey).flatMap(Command.init) ?? defaultCommand
    }
}

// MARK: - OpenBikeControl server (what MyWhoosh connects to)

final class OBCServer: ObservableObject {
    /// App id from MyWhoosh's App Information message (0x04), nil until it connects.
    @Published var appName: String?

    private var listener: NWListener?
    private var clients: [NWConnection] = []

    init() { start(port: 36867) } // BikeControl's port; falls back to any free port

    private func start(port: NWEndpoint.Port) {
        guard let listener = try? NWListener(using: .tcp, on: port) else {
            if port != .any { start(port: .any) }
            return
        }
        let txt = NWTXTRecord([
            "version": "1", "id": "click2whoosh", "name": "Click2Whoosh",
            "service-uuids": "d273f680-d548-419d-b9d1-fa0472345229",
            "manufacturer": "Click2Whoosh", "model": "Zwift Click V2 bridge",
        ])
        listener.service = NWListener.Service(name: "Click2Whoosh", type: "_openbikecontrol._tcp", txtRecord: txt)
        listener.stateUpdateHandler = { [weak self] state in
            // Port taken (e.g. BikeControl running): retry on any port; mDNS advertises the real one.
            if case .failed = state, port != .any { listener.cancel(); self?.start(port: .any) }
        }
        listener.newConnectionHandler = { [weak self] in self?.accept($0) }
        listener.start(queue: .main)
        self.listener = listener
    }

    private func accept(_ c: NWConnection) {
        clients.append(c)
        c.stateUpdateHandler = { [weak self, weak c] state in
            switch state {
            case .ready: c?.send(content: Data([0x02, 0xFF, 0x01]), completion: .idempotent) // status: no battery, ready
            case .failed, .cancelled: self?.drop(c)
            default: break
            }
        }
        receive(c)
        c.start(queue: .main)
    }

    private func drop(_ c: NWConnection?) {
        clients.removeAll { $0 === c }
        if clients.isEmpty { appName = nil }
    }

    private func receive(_ c: NWConnection) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 512) { [weak self] data, _, done, error in
            if let d = data.map(Array.init), d.first == 0x04 { self?.appName = Self.appID(d) }
            if done || error != nil { c.cancel() } else { self?.receive(c) }
        }
    }

    /// [0x04, version, idLen, id...]
    static func appID(_ d: [UInt8]) -> String {
        guard d.count >= 3, d.count >= 3 + Int(d[2]) else { return "app" }
        return String(decoding: d[3 ..< 3 + Int(d[2])], as: UTF8.self)
    }

    /// Button state message: [0x01, id, 1 pressed / 0 released].
    func send(_ id: UInt8, pressed: Bool) {
        let msg = Data([0x01, id, pressed ? 0x01 : 0x00])
        clients.forEach { $0.send(content: msg, completion: .idempotent) }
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

// MARK: - UI

func appText(_ name: String?) -> String {
    name.map { "MyWhoosh connected (\($0))" } ?? "Waiting for MyWhoosh…"
}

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

struct StatusLine: View {
    let text: String
    let ok: Bool

    var body: some View {
        Label(text, systemImage: ok ? "checkmark.circle.fill" : "circle.dashed")
            .foregroundStyle(ok ? .green : .secondary)
    }
}

struct ContentView: View {
    @EnvironmentObject var bridge: Bridge
    @EnvironmentObject var server: OBCServer

    var body: some View {
        Form {
            Section {
                StatusLine(text: bridge.state.text, ok: bridge.state == .active)
                StatusLine(text: appText(server.appName), ok: server.appName != nil)
                if !bridge.lastPress.isEmpty {
                    Text("Last press: \(bridge.lastPress)").font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Right puck → MyWhoosh") {
                ForEach(PuckButton.allCases) { MappingRow(button: $0) }
            }
            Text("In MyWhoosh, connect the \"Click2Whoosh\" OpenBikeControl controller. Quit BikeControl first.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
        .frame(width: 380)
        .fixedSize()
    }
}

/// SwiftUI ignores font size in a MenuBarExtra label, so size the symbol here.
func menuBarIcon(active: Bool) -> NSImage {
    let name = active ? "bicycle.circle.fill" : "bicycle.circle"
    let image = NSImage(systemSymbolName: name, accessibilityDescription: "Click2Whoosh")!
        .withSymbolConfiguration(.init(pointSize: 17, weight: .regular))!
    image.isTemplate = true // follow the menu bar's light/dark colour
    return image
}

@main
struct Click2WhooshApp: App {
    @StateObject private var bridge = Bridge()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("Click2Whoosh", id: "main") {
            ContentView().environmentObject(bridge).environmentObject(bridge.server)
        }
        .windowResizability(.contentSize)

        MenuBarExtra {
            MenuContent().environmentObject(bridge).environmentObject(bridge.server)
            Button("Settings…") { openWindow(id: "main"); NSApp.activate(ignoringOtherApps: true) }
            Divider()
            Button("Quit Click2Whoosh") { NSApp.terminate(nil) }.keyboardShortcut("q")
        } label: {
            MenuBarLabel().environmentObject(bridge).environmentObject(bridge.server)
        }
    }
}

/// Filled icon only when the whole bridge works: puck connected and MyWhoosh connected.
struct MenuBarLabel: View {
    @EnvironmentObject var bridge: Bridge
    @EnvironmentObject var server: OBCServer

    var body: some View {
        Image(nsImage: menuBarIcon(active: bridge.state == .active && server.appName != nil))
    }
}

struct MenuContent: View {
    @EnvironmentObject var bridge: Bridge
    @EnvironmentObject var server: OBCServer

    var body: some View {
        Text(bridge.state.text)
        Text(appText(server.appName))
    }
}
