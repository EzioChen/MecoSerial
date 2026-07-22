import Foundation
import MecoSerialBridgeProtocol

struct RegisteredSession: Identifiable {
    let id: UUID
    let port: SerialPort
    weak var controller: ConnectionController?
}

/// Tracks live terminal sessions for MCP bridge access.
@MainActor
final class SessionRegistry {
    static let shared = SessionRegistry()

    private var sessions: [UUID: RegisteredSession] = [:]

    private init() {}

    func register(id: UUID, port: SerialPort, controller: ConnectionController) {
        sessions[id] = RegisteredSession(id: id, port: port, controller: controller)
    }

    func unregister(id: UUID) {
        sessions[id] = nil
    }

    func session(id: UUID) -> RegisteredSession? {
        sessions[id]
    }

    func session(forPath path: String) -> RegisteredSession? {
        sessions.values.first { $0.port.path == path }
    }

    func allSessions() -> [RegisteredSession] {
        Array(sessions.values)
    }

    func bridgeSessionInfo(for registered: RegisteredSession) -> BridgeSessionInfo {
        let controller = registered.controller
        return BridgeSessionInfo(
            id: registered.id.uuidString,
            path: registered.port.path,
            name: registered.port.displayName,
            connected: controller?.isConnected ?? false,
            baudRate: controller?.baudRate ?? DeviceSettingsStore.shared.settings(for: registered.port.id).baudRate
        )
    }

    func bridgeSessionStatus(for registered: RegisteredSession) -> BridgeSessionStatus {
        let controller = registered.controller
        return BridgeSessionStatus(
            id: registered.id.uuidString,
            path: registered.port.path,
            name: registered.port.displayName,
            connected: controller?.isConnected ?? false,
            baudRate: controller?.baudRate ?? DeviceSettingsStore.shared.settings(for: registered.port.id).baudRate,
            connectionError: controller?.connectionError,
            bufferedBytes: controller?.mcpBufferedByteCount ?? 0
        )
    }

    func resolveSession(sessionID: String?, portPath: String?) throws -> RegisteredSession {
        if let sessionID, let uuid = UUID(uuidString: sessionID), let session = session(id: uuid) {
            return session
        }
        if let portPath, let session = session(forPath: portPath) {
            return session
        }
        throw BridgeHandlerError.notFound("Session not found. Provide session_id or port_path.")
    }
}

enum BridgeHandlerError: LocalizedError {
    case notFound(String)
    case invalidParams(String)
    case appUnavailable(String)
    case serial(String)

    var errorDescription: String? {
        switch self {
        case let .notFound(message), let .invalidParams(message), let .appUnavailable(message), let .serial(message):
            return message
        }
    }

    var code: Int {
        switch self {
        case .notFound: return 404
        case .invalidParams: return 400
        case .appUnavailable: return 503
        case .serial: return 500
        }
    }
}
