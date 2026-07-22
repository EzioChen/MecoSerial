import GhosttyTerminal
import SwiftUI

@main
struct MecoSerialApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Window("MecoSerial", id: "overview") {
            RootView()
        }
        .defaultSize(width: 1100, height: 700)

        WindowGroup(id: "connection", for: SerialPort.self) { $port in
            if let port {
                ConnectionView(port: port)
            } else {
                EmptyStateView(
                    title: "No Port Selected",
                    systemImage: "cable.connector.slash",
                    description: Text("Choose a serial adapter from the overview window.")
                )
            }
        }
        .defaultSize(width: 900, height: 600)

        Settings {
            AppSettingsView()
        }
    }
}
