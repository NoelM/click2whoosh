// Settings window and status views.
import SwiftUI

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
