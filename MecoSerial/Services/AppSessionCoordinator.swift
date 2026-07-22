import Foundation

/// Routes MCP open-session requests into the active UI layout.
@MainActor
final class AppSessionCoordinator {
    static let shared = AppSessionCoordinator()

    private var openHandler: ((SerialPort) -> Void)?

    private init() {}

    func setOpenHandler(_ handler: @escaping (SerialPort) -> Void) {
        openHandler = handler
    }

    func requestOpenSession(for port: SerialPort) {
        openHandler?(port)
    }

    func openSessionAndWait(portPath: String, timeout: Duration = .seconds(3)) async throws -> RegisteredSession {
        if let existing = SessionRegistry.shared.session(forPath: portPath) {
            return existing
        }

        let ports = PortEnumerator.discoverAvailablePorts()
        guard let port = ports.first(where: { $0.path == portPath }) else {
            throw BridgeHandlerError.notFound("Serial port not found: \(portPath)")
        }

        requestOpenSession(for: port)

        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            if let session = SessionRegistry.shared.session(forPath: portPath) {
                return session
            }
            try await Task.sleep(for: .milliseconds(50))
        }

        throw BridgeHandlerError.appUnavailable(
            "Timed out waiting for MecoSerial to open a session for \(portPath)."
        )
    }
}
