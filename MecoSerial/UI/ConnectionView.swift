import SwiftUI

/// Terminal + toolbar for an existing `ConnectionController`.
/// Lifecycle (`prepare` / `shutdown`) is owned by the parent.
struct ConnectionContentView: View {
    @ObservedObject var controller: ConnectionController
    @FocusState private var terminalFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            ConnectionToolbar(controller: controller)

            SerialTerminalSurfaceView(
                context: controller.terminalState,
                onClearTerminal: { controller.resetTerminal() }
            )
            .terminalFocusOnAppear($terminalFocused)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 640)
    }
}

/// Window-owned connection: creates and tears down its own controller.
struct ConnectionView: View {
    private let sessionID = UUID()
    @StateObject private var controller: ConnectionController

    init(port: SerialPort) {
        let settings = DeviceSettingsStore.shared.settings(for: port.id)
        _controller = StateObject(wrappedValue: ConnectionController(port: port, settings: settings))
    }

    var body: some View {
        ConnectionContentView(controller: controller)
            .navigationTitle(controller.port.displayName)
            .onAppear {
                SessionRegistry.shared.register(id: sessionID, port: controller.port, controller: controller)
                controller.prepare()
            }
            .onDisappear {
                SessionRegistry.shared.unregister(id: sessionID)
                controller.shutdown()
            }
    }
}
