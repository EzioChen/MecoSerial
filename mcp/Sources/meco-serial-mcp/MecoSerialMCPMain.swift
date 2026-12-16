import Foundation
import MCP
import MecoSerialBridgeProtocol

@main
struct MecoSerialMCPMain {
    static func main() async {
        let client = BridgeClient()
        let server = Server(
            name: "meco-serial",
            version: "1.0.0",
            capabilities: .init(tools: .init(listChanged: false))
        )

        await registerTools(on: server, client: client)

        let transport = StdioTransport()
        do {
            try await server.start(transport: transport)
            await server.waitUntilCompleted()
        } catch {
            fputs("meco-serial-mcp failed: \(error)\n", stderr)
            exit(1)
        }
    }

    private static func registerTools(on server: Server, client: BridgeClient) async {
        await server.withMethodHandler(ListTools.self) { _ in
            .init(tools: [
                tool("ping", "Check whether the MecoSerial bridge is running.", properties: [:]),
                tool("list_ports", "List available /dev/cu.* serial adapters.", properties: [:]),
                tool("list_sessions", "List open MecoSerial terminal sessions.", properties: [:]),
                tool(
                    "open_session",
                    "Open a terminal session in MecoSerial for a port path.",
                    properties: ["port_path": stringProperty("Device path, e.g. /dev/cu.usbserial-110")],
                    required: ["port_path"]
                ),
                tool("connect", "Start the serial connection for a session.", properties: sessionSelectorProperties),
                tool("disconnect", "Stop the serial connection for a session.", properties: sessionSelectorProperties),
                tool(
                    "write",
                    "Write UTF-8 text to the serial port.",
                    properties: sessionSelectorProperties.merging([
                        "text": stringProperty("Text to send."),
                        "line_ending": stringProperty("none, lf, or crlf"),
                    ]) { $1 },
                    required: ["text"]
                ),
                tool(
                    "write_hex",
                    "Write raw bytes as hex, e.g. \"AA 55 01\".",
                    properties: sessionSelectorProperties.merging([
                        "hex": stringProperty("Space-separated hex bytes."),
                    ]) { $1 },
                    required: ["hex"]
                ),
                tool(
                    "read",
                    "Incrementally read buffered RX text. Consumes only the returned lines; defaults to 200 lines / 64 KiB and strips ANSI. max_lines=0 removes the line cap (byte cap still applies).",
                    properties: sessionSelectorProperties.merging([
                        "max_bytes": integerProperty("Maximum bytes to read (default 65536)."),
                        "max_lines": integerProperty("Maximum complete lines to read (default 200)."),
                        "strip_ansi": booleanProperty("Remove ANSI escapes (default true)."),
                        "collapse_repeats": booleanProperty("Collapse consecutive identical lines (default false)."),
                        "include_host_time": booleanProperty("Prefix each returned line with [HOST HH:mm:ss.SSS] (default false; use when aligning device clock drift)."),
                    ]) { $1 }
                ),
                tool(
                    "tail",
                    "Peek the newest buffered lines without consuming them. Cheap status check.",
                    properties: sessionSelectorProperties.merging([
                        "max_lines": integerProperty("Newest lines to return (default 100)."),
                        "max_bytes": integerProperty("Maximum bytes to return (default 32768)."),
                        "strip_ansi": booleanProperty("Remove ANSI escapes (default true)."),
                        "collapse_repeats": booleanProperty("Collapse consecutive identical lines (default true)."),
                        "include_host_time": booleanProperty("Prefix each returned line with [HOST HH:mm:ss.SSS] (default true)."),
                    ]) { $1 }
                ),
                tool(
                    "wait_for",
                    "Wait until incoming data matches a substring or regex. Returns only the matching line plus optional context; consumes through the returned block.",
                    properties: sessionSelectorProperties.merging([
                        "pattern": stringProperty("Substring or regex to match."),
                        "use_regex": booleanProperty("Treat pattern as regex."),
                        "context_lines": integerProperty("Lines of context before and after the match (default 0)."),
                        "strip_ansi": booleanProperty("Remove ANSI escapes (default true)."),
                        "include_host_time": booleanProperty("Prefix each returned line with [HOST HH:mm:ss.SSS] (default true)."),
                        "timeout_ms": integerProperty("Timeout in milliseconds."),
                    ]) { $1 },
                    required: ["pattern"]
                ),
                tool(
                    "apply_settings",
                    "Apply line settings to a session and persist them for the device.",
                    properties: sessionSelectorProperties.merging([
                        "baud_rate": integerProperty("Baud rate."),
                        "data_bits": integerProperty("Data bits (5-8)."),
                        "parity": stringProperty("none, even, or odd."),
                        "stop_bits": integerProperty("Stop bits (1 or 2)."),
                        "flow_control": stringProperty("none, hardware, or software."),
                    ]) { $1 },
                    required: ["baud_rate"]
                ),
                tool("session_status", "Get connection status and MCP buffer size for a session.", properties: sessionSelectorProperties),
            ])
        }

        await server.withMethodHandler(CallTool.self) { params in
            do {
                let result = try await handleTool(name: params.name, arguments: params.arguments, client: client)
                return .init(content: [.text(text: result)], isError: false)
            } catch {
                return .init(content: [.text(text: error.localizedDescription)], isError: true)
            }
        }
    }

    private static let sessionSelectorProperties: [String: Value] = [
        "session_id": stringProperty("Session UUID from list_sessions."),
        "port_path": stringProperty("Device path, e.g. /dev/cu.usbserial-110."),
    ]

    private static func stringProperty(_ description: String) -> Value {
        .object([
            "type": .string("string"),
            "description": .string(description),
        ])
    }

    private static func integerProperty(_ description: String) -> Value {
        .object([
            "type": .string("integer"),
            "description": .string(description),
        ])
    }

    private static func booleanProperty(_ description: String) -> Value {
        .object([
            "type": .string("boolean"),
            "description": .string(description),
        ])
    }

    private static func tool(
        _ name: String,
        _ description: String,
        properties: [String: Value],
        required: [String] = []
    ) -> Tool {
        Tool(
            name: name,
            description: description,
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object(properties),
                "required": .array(required.map { .string($0) }),
            ])
        )
    }

    private static func handleTool(
        name: String,
        arguments: [String: Value]?,
        client: BridgeClient
    ) async throws -> String {
        let args = arguments ?? [:]

        switch name {
        case "ping":
            let result = try await client.call(.ping)
            return result.message ?? "ok"

        case "list_ports":
            let result = try await client.call(.listPorts)
            return encodeJSON(result.ports ?? [])

        case "list_sessions":
            let result = try await client.call(.listSessions)
            return encodeJSON(result.sessions ?? [])

        case "open_session":
            let path = try requiredString(args, key: "port_path")
            let result = try await client.call(.openSession, params: .init(portPath: path))
            return encodeJSON(result.session)

        case "connect":
            let result = try await client.call(.connect, params: sessionParams(from: args))
            return encodeJSON(result.session)

        case "disconnect":
            let result = try await client.call(.disconnect, params: sessionParams(from: args))
            return encodeJSON(result.session)

        case "write":
            var params = sessionParams(from: args)
            params.text = try requiredString(args, key: "text")
            params.lineEnding = parseLineEnding(args["line_ending"]?.stringValue)
            _ = try await client.call(.write, params: params)
            return "ok"

        case "write_hex":
            var params = sessionParams(from: args)
            params.hex = try requiredString(args, key: "hex")
            _ = try await client.call(.writeHex, params: params)
            return "ok"

        case "read":
            var params = sessionParams(from: args)
            let maxLines = parseOptionalInt(args["max_lines"]) ?? 200
            params.maxLines = maxLines > 0 ? maxLines : nil
            params.maxBytes = parseOptionalInt(args["max_bytes"]) ?? (64 * 1024)
            params.stripANSI = parseOptionalBool(args["strip_ansi"]) ?? true
            params.collapseRepeats = parseOptionalBool(args["collapse_repeats"]) ?? false
            params.includeHostTime = parseOptionalBool(args["include_host_time"]) ?? false
            let result = try await client.call(.read, params: params)
            return result.text ?? ""

        case "tail":
            var params = sessionParams(from: args)
            params.maxLines = parseOptionalInt(args["max_lines"]) ?? 100
            params.maxBytes = parseOptionalInt(args["max_bytes"]) ?? (32 * 1024)
            params.stripANSI = parseOptionalBool(args["strip_ansi"]) ?? true
            params.collapseRepeats = parseOptionalBool(args["collapse_repeats"]) ?? true
            params.includeHostTime = parseOptionalBool(args["include_host_time"]) ?? true
            let result = try await client.call(.tail, params: params)
            return result.text ?? ""

        case "wait_for":
            var params = sessionParams(from: args)
            params.pattern = try requiredString(args, key: "pattern")
            params.useRegex = parseBool(args["use_regex"])
            params.timeoutMs = parseOptionalInt(args["timeout_ms"]) ?? 5_000
            params.contextLines = parseOptionalInt(args["context_lines"]) ?? 0
            params.stripANSI = parseOptionalBool(args["strip_ansi"]) ?? true
            params.includeHostTime = parseOptionalBool(args["include_host_time"]) ?? true
            let result = try await client.call(.waitFor, params: params)
            return encodeJSON(WaitForResponse(
                matched: result.matched ?? false,
                text: result.text ?? "",
                truncated: result.truncated ?? false
            ))

        case "apply_settings":
            var params = sessionParams(from: args)
            params.settings = BridgeDeviceSettings(
                baudRate: try requiredInt(args, key: "baud_rate"),
                dataBits: parseOptionalInt(args["data_bits"]) ?? 8,
                parity: args["parity"]?.stringValue ?? "none",
                stopBits: parseOptionalInt(args["stop_bits"]) ?? 1,
                flowControl: args["flow_control"]?.stringValue ?? "none"
            )
            let result = try await client.call(.applySettings, params: params)
            return encodeJSON(result.status)

        case "session_status":
            let result = try await client.call(.sessionStatus, params: sessionParams(from: args))
            return encodeJSON(result.status)

        default:
            throw BridgeClientError.io("Unknown tool: \(name)")
        }
    }

    private struct WaitForResponse: Encodable {
        let matched: Bool
        let text: String
        let truncated: Bool
    }

    private static func sessionParams(from args: [String: Value]) -> BridgeParams {
        BridgeParams(
            sessionID: args["session_id"]?.stringValue,
            portPath: args["port_path"]?.stringValue
        )
    }

    private static func parseLineEnding(_ raw: String?) -> LineEnding {
        switch raw?.lowercased() {
        case "lf": return .lf
        case "crlf": return .crlf
        default: return .none
        }
    }

    private static func parseBool(_ value: Value?) -> Bool {
        parseOptionalBool(value) ?? false
    }

    private static func parseOptionalBool(_ value: Value?) -> Bool? {
        switch value {
        case let .bool(flag):
            return flag
        case let .string(text):
            return ["1", "true", "yes"].contains(text.lowercased())
        case let .int(number):
            return number != 0
        default:
            return nil
        }
    }

    private static func parseOptionalInt(_ value: Value?) -> Int? {
        switch value {
        case let .int(number):
            return number
        case let .string(text):
            return Int(text)
        default:
            return nil
        }
    }

    private static func requiredString(_ args: [String: Value], key: String) throws -> String {
        guard let value = args[key]?.stringValue, !value.isEmpty else {
            throw BridgeClientError.io("Missing required argument: \(key)")
        }
        return value
    }

    private static func requiredInt(_ args: [String: Value], key: String) throws -> Int {
        if let intValue = args[key]?.intValue {
            return intValue
        }
        if let stringValue = args[key]?.stringValue, let intValue = Int(stringValue) {
            return intValue
        }
        throw BridgeClientError.io("Missing required argument: \(key)")
    }

    private static func encodeJSON<T: Encodable>(_ value: T) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(value), let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }
}
