import Foundation
import MecoSerialBridgeProtocol

@MainActor
enum MCPBridgeHandler {
    static func handle(_ request: BridgeRequest) async -> BridgeResponse {
        do {
            let result = try await dispatch(request)
            return .success(id: request.id, result: result)
        } catch let error as BridgeHandlerError {
            return .failure(id: request.id, code: error.code, message: error.localizedDescription)
        } catch {
            return .failure(id: request.id, code: 500, message: error.localizedDescription)
        }
    }

    private static func dispatch(_ request: BridgeRequest) async throws -> BridgeResult {
        switch request.method {
        case .ping:
            return BridgeResult(ok: true, message: "MecoSerial bridge is running.")

        case .listPorts:
            let ports = PortEnumerator.discoverAvailablePorts().map { port in
                BridgePortInfo(
                    path: port.path,
                    name: port.displayName,
                    transport: port.transport.rawValue,
                    manufacturer: port.manufacturer,
                    productName: port.productName
                )
            }
            return BridgeResult(ports: ports)

        case .listSessions:
            let sessions = SessionRegistry.shared.allSessions().map {
                SessionRegistry.shared.bridgeSessionInfo(for: $0)
            }
            return BridgeResult(sessions: sessions)

        case .openSession:
            let path = try requiredPortPath(from: request.params)
            let registered = try await AppSessionCoordinator.shared.openSessionAndWait(portPath: path)
            let info = SessionRegistry.shared.bridgeSessionInfo(for: registered)
            return BridgeResult(session: info)

        case .connect:
            let registered = try resolveRegistered(from: request.params)
            guard let controller = registered.controller else {
                throw BridgeHandlerError.notFound("Session controller is unavailable.")
            }
            controller.start()
            return BridgeResult(ok: true, session: SessionRegistry.shared.bridgeSessionInfo(for: registered))

        case .disconnect:
            let registered = try resolveRegistered(from: request.params)
            registered.controller?.stop()
            return BridgeResult(ok: true, session: SessionRegistry.shared.bridgeSessionInfo(for: registered))

        case .write:
            let registered = try resolveRegistered(from: request.params)
            guard let controller = registered.controller else {
                throw BridgeHandlerError.notFound("Session controller is unavailable.")
            }
            let text = try requiredText(from: request.params)
            let ending = request.params?.lineEnding ?? .none
            controller.mcpWrite(text: text, lineEnding: ending)
            return BridgeResult(ok: true)

        case .writeHex:
            let registered = try resolveRegistered(from: request.params)
            guard let controller = registered.controller else {
                throw BridgeHandlerError.notFound("Session controller is unavailable.")
            }
            let hex = try requiredHex(from: request.params)
            try controller.mcpWriteHex(hex)
            return BridgeResult(ok: true)

        case .read:
            let registered = try resolveRegistered(from: request.params)
            guard let controller = registered.controller else {
                throw BridgeHandlerError.notFound("Session controller is unavailable.")
            }
            let outcome = controller.mcpRead(
                maxBytes: request.params?.maxBytes,
                maxLines: request.params?.maxLines,
                includeHostTime: request.params?.includeHostTime ?? false
            )
            let text = BridgeTextFilter.apply(
                String(decoding: outcome.data, as: UTF8.self),
                stripANSI: request.params?.stripANSI ?? true,
                collapseRepeats: request.params?.collapseRepeats ?? false
            )
            return BridgeResult(
                text: text,
                hex: outcome.data.map { String(format: "%02X", $0) }.joined(separator: " "),
                truncated: outcome.truncated
            )

        case .tail:
            let registered = try resolveRegistered(from: request.params)
            guard let controller = registered.controller else {
                throw BridgeHandlerError.notFound("Session controller is unavailable.")
            }
            let outcome = controller.mcpTail(
                maxLines: request.params?.maxLines ?? 100,
                maxBytes: request.params?.maxBytes,
                includeHostTime: request.params?.includeHostTime ?? true
            )
            let text = BridgeTextFilter.apply(
                String(decoding: outcome.data, as: UTF8.self),
                stripANSI: request.params?.stripANSI ?? true,
                collapseRepeats: request.params?.collapseRepeats ?? true
            )
            return BridgeResult(text: text, truncated: outcome.truncated)

        case .waitFor:
            let registered = try resolveRegistered(from: request.params)
            guard let controller = registered.controller else {
                throw BridgeHandlerError.notFound("Session controller is unavailable.")
            }
            let pattern = try requiredPattern(from: request.params)
            let useRegex = request.params?.useRegex ?? false
            let timeoutMs = request.params?.timeoutMs ?? 5_000
            let outcome = try await controller.mcpWaitFor(
                pattern: pattern,
                useRegex: useRegex,
                timeoutMs: timeoutMs,
                contextLines: request.params?.contextLines ?? 0,
                includeHostTime: request.params?.includeHostTime ?? true
            )
            let text = BridgeTextFilter.apply(
                outcome.text,
                stripANSI: request.params?.stripANSI ?? true,
                collapseRepeats: false
            )
            return BridgeResult(text: text, matched: outcome.matched, truncated: outcome.truncated)

        case .applySettings:
            let registered = try resolveRegistered(from: request.params)
            guard let controller = registered.controller else {
                throw BridgeHandlerError.notFound("Session controller is unavailable.")
            }
            guard let bridgeSettings = request.params?.settings else {
                throw BridgeHandlerError.invalidParams("settings is required.")
            }
            controller.applyDeviceSettings(DeviceSettings(bridge: bridgeSettings))
            return BridgeResult(
                ok: true,
                status: SessionRegistry.shared.bridgeSessionStatus(for: registered)
            )

        case .sessionStatus:
            let registered = try resolveRegistered(from: request.params)
            return BridgeResult(status: SessionRegistry.shared.bridgeSessionStatus(for: registered))
        }
    }

    private static func resolveRegistered(from params: BridgeParams?) throws -> RegisteredSession {
        try SessionRegistry.shared.resolveSession(
            sessionID: params?.sessionID,
            portPath: params?.portPath
        )
    }

    private static func requiredPortPath(from params: BridgeParams?) throws -> String {
        guard let path = params?.portPath, !path.isEmpty else {
            throw BridgeHandlerError.invalidParams("port_path is required.")
        }
        return path
    }

    private static func requiredText(from params: BridgeParams?) throws -> String {
        guard let text = params?.text else {
            throw BridgeHandlerError.invalidParams("text is required.")
        }
        return text
    }

    private static func requiredHex(from params: BridgeParams?) throws -> String {
        guard let hex = params?.hex, !hex.isEmpty else {
            throw BridgeHandlerError.invalidParams("hex is required.")
        }
        return hex
    }

    private static func requiredPattern(from params: BridgeParams?) throws -> String {
        guard let pattern = params?.pattern, !pattern.isEmpty else {
            throw BridgeHandlerError.invalidParams("pattern is required.")
        }
        return pattern
    }
}

extension DeviceSettings {
    init(bridge: BridgeDeviceSettings) {
        self.init(
            baudRate: bridge.baudRate,
            dataBits: DataBits(rawValue: bridge.dataBits) ?? .eight,
            parity: Parity(rawValue: bridge.parity) ?? .none,
            stopBits: StopBits(rawValue: bridge.stopBits) ?? .one,
            flowControl: FlowControl(rawValue: bridge.flowControl) ?? .none
        )
    }
}
