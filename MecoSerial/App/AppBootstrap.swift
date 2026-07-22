import AppKit
import Foundation

@MainActor
enum AppBootstrap {
    private static var didStart = false

    static func startIfNeeded() {
        guard !didStart else { return }
        didStart = true
        MCPBridgeServer.shared.start()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { @MainActor in
            AppBootstrap.startIfNeeded()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        MCPBridgeServer.shared.stop()
    }
}
