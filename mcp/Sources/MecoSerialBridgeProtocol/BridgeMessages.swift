import Foundation

public enum BridgeMethod: String, Codable, Sendable {
    case ping
    case listPorts = "list_ports"
    case listSessions = "list_sessions"
    case openSession = "open_session"
    case connect
    case disconnect
    case write
    case writeHex = "write_hex"
    case read
    case tail
    case waitFor = "wait_for"
    case applySettings = "apply_settings"
    case sessionStatus = "session_status"
}

public enum LineEnding: String, Codable, Sendable {
    case none
    case lf
    case crlf
}

public struct BridgeRequest: Codable, Sendable {
    public let id: String
    public let method: BridgeMethod
    public let params: BridgeParams?

    public init(id: String, method: BridgeMethod, params: BridgeParams? = nil) {
        self.id = id
        self.method = method
        self.params = params
    }
}

public struct BridgeParams: Codable, Sendable {
    public var sessionID: String?
    public var portPath: String?
    public var text: String?
    public var hex: String?
    public var lineEnding: LineEnding?
    public var maxBytes: Int?
    public var maxLines: Int?
    public var stripANSI: Bool?
    public var collapseRepeats: Bool?
    public var contextLines: Int?
    public var includeHostTime: Bool?
    public var pattern: String?
    public var useRegex: Bool?
    public var timeoutMs: Int?
    public var settings: BridgeDeviceSettings?

    enum CodingKeys: String, CodingKey {
        case sessionID = "session_id"
        case portPath = "port_path"
        case text
        case hex
        case lineEnding = "line_ending"
        case maxBytes = "max_bytes"
        case maxLines = "max_lines"
        case stripANSI = "strip_ansi"
        case collapseRepeats = "collapse_repeats"
        case contextLines = "context_lines"
        case includeHostTime = "include_host_time"
        case pattern
        case useRegex = "use_regex"
        case timeoutMs = "timeout_ms"
        case settings
    }

    public init(
        sessionID: String? = nil,
        portPath: String? = nil,
        text: String? = nil,
        hex: String? = nil,
        lineEnding: LineEnding? = nil,
        maxBytes: Int? = nil,
        maxLines: Int? = nil,
        stripANSI: Bool? = nil,
        collapseRepeats: Bool? = nil,
        contextLines: Int? = nil,
        includeHostTime: Bool? = nil,
        pattern: String? = nil,
        useRegex: Bool? = nil,
        timeoutMs: Int? = nil,
        settings: BridgeDeviceSettings? = nil
    ) {
        self.sessionID = sessionID
        self.portPath = portPath
        self.text = text
        self.hex = hex
        self.lineEnding = lineEnding
        self.maxBytes = maxBytes
        self.maxLines = maxLines
        self.stripANSI = stripANSI
        self.collapseRepeats = collapseRepeats
        self.contextLines = contextLines
        self.includeHostTime = includeHostTime
        self.pattern = pattern
        self.useRegex = useRegex
        self.timeoutMs = timeoutMs
        self.settings = settings
    }
}

public struct BridgeResponse: Codable, Sendable {
    public let id: String
    public let result: BridgeResult?
    public let error: BridgeErrorInfo?

    public init(id: String, result: BridgeResult? = nil, error: BridgeErrorInfo? = nil) {
        self.id = id
        self.result = result
        self.error = error
    }

    public static func success(id: String, result: BridgeResult) -> BridgeResponse {
        BridgeResponse(id: id, result: result, error: nil)
    }

    public static func failure(id: String, code: Int, message: String) -> BridgeResponse {
        BridgeResponse(id: id, result: nil, error: BridgeErrorInfo(code: code, message: message))
    }
}

public struct BridgeErrorInfo: Codable, Sendable {
    public let code: Int
    public let message: String

    public init(code: Int, message: String) {
        self.code = code
        self.message = message
    }
}

public struct BridgeResult: Codable, Sendable {
    public var ok: Bool?
    public var message: String?
    public var ports: [BridgePortInfo]?
    public var sessions: [BridgeSessionInfo]?
    public var session: BridgeSessionInfo?
    public var text: String?
    public var hex: String?
    public var matched: Bool?
    public var truncated: Bool?
    public var status: BridgeSessionStatus?

    public init(
        ok: Bool? = nil,
        message: String? = nil,
        ports: [BridgePortInfo]? = nil,
        sessions: [BridgeSessionInfo]? = nil,
        session: BridgeSessionInfo? = nil,
        text: String? = nil,
        hex: String? = nil,
        matched: Bool? = nil,
        truncated: Bool? = nil,
        status: BridgeSessionStatus? = nil
    ) {
        self.ok = ok
        self.message = message
        self.ports = ports
        self.sessions = sessions
        self.session = session
        self.text = text
        self.hex = hex
        self.matched = matched
        self.truncated = truncated
        self.status = status
    }
}

public struct BridgePortInfo: Codable, Sendable {
    public let path: String
    public let name: String
    public let transport: String
    public let manufacturer: String?
    public let productName: String?

    public init(
        path: String,
        name: String,
        transport: String,
        manufacturer: String? = nil,
        productName: String? = nil
    ) {
        self.path = path
        self.name = name
        self.transport = transport
        self.manufacturer = manufacturer
        self.productName = productName
    }
}

public struct BridgeSessionInfo: Codable, Sendable {
    public let id: String
    public let path: String
    public let name: String
    public let connected: Bool
    public let baudRate: Int

    enum CodingKeys: String, CodingKey {
        case id
        case path
        case name
        case connected
        case baudRate = "baud_rate"
    }

    public init(id: String, path: String, name: String, connected: Bool, baudRate: Int) {
        self.id = id
        self.path = path
        self.name = name
        self.connected = connected
        self.baudRate = baudRate
    }
}

public struct BridgeSessionStatus: Codable, Sendable {
    public let id: String
    public let path: String
    public let name: String
    public let connected: Bool
    public let baudRate: Int
    public let connectionError: String?
    public let bufferedBytes: Int

    enum CodingKeys: String, CodingKey {
        case id
        case path
        case name
        case connected
        case baudRate = "baud_rate"
        case connectionError = "connection_error"
        case bufferedBytes = "buffered_bytes"
    }

    public init(
        id: String,
        path: String,
        name: String,
        connected: Bool,
        baudRate: Int,
        connectionError: String?,
        bufferedBytes: Int
    ) {
        self.id = id
        self.path = path
        self.name = name
        self.connected = connected
        self.baudRate = baudRate
        self.connectionError = connectionError
        self.bufferedBytes = bufferedBytes
    }
}

public struct BridgeDeviceSettings: Codable, Sendable {
    public var baudRate: Int
    public var dataBits: Int
    public var parity: String
    public var stopBits: Int
    public var flowControl: String

    enum CodingKeys: String, CodingKey {
        case baudRate = "baud_rate"
        case dataBits = "data_bits"
        case parity
        case stopBits = "stop_bits"
        case flowControl = "flow_control"
    }

    public init(
        baudRate: Int,
        dataBits: Int = 8,
        parity: String = "none",
        stopBits: Int = 1,
        flowControl: String = "none"
    ) {
        self.baudRate = baudRate
        self.dataBits = dataBits
        self.parity = parity
        self.stopBits = stopBits
        self.flowControl = flowControl
    }
}

public enum BridgePaths {
    public static let socketFileName = "bridge.sock"
    public static let appSupportFolder = "MecoSerial"

    public static var defaultSocketURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base
            .appendingPathComponent(appSupportFolder, isDirectory: true)
            .appendingPathComponent(socketFileName, isDirectory: false)
    }
}
