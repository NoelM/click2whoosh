// Right puck buttons and the MyWhoosh actions they can trigger.
import Foundation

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
