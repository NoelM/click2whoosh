// OpenBikeControl server: what MyWhoosh connects to (mDNS + TCP).
import Network
import SwiftUI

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
