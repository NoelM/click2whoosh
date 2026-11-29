// App entry point, menu bar item and icon.
import SwiftUI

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
