import Foundation

enum DataBits: Int, CaseIterable, Codable, Identifiable, Hashable {
    case five = 5
    case six = 6
    case seven = 7
    case eight = 8

    var id: Int { rawValue }

    var label: String { "\(rawValue)" }
}

enum Parity: String, CaseIterable, Codable, Identifiable, Hashable {
    case none
    case even
    case odd

    var id: String { rawValue }

    var label: String {
        switch self {
        case .none: return "None"
        case .even: return "Even"
        case .odd: return "Odd"
        }
    }
}

enum StopBits: Int, CaseIterable, Codable, Identifiable, Hashable {
    case one = 1
    case two = 2

    var id: Int { rawValue }

    var label: String { "\(rawValue)" }
}

enum FlowControl: String, CaseIterable, Codable, Identifiable, Hashable {
    case none
    case hardware
    case software

    var id: String { rawValue }

    var label: String {
        switch self {
        case .none: return "None"
        case .hardware: return "Hardware (RTS/CTS)"
        case .software: return "Software (XON/XOFF)"
        }
    }
}

struct DeviceSettings: Codable, Equatable, Hashable {
    var baudRate: Int
    var dataBits: DataBits
    var parity: Parity
    var stopBits: StopBits
    var flowControl: FlowControl

    static let `default` = DeviceSettings(
        baudRate: BaudRate.default,
        dataBits: .eight,
        parity: .none,
        stopBits: .one,
        flowControl: .none
    )

    init(
        baudRate: Int = BaudRate.default,
        dataBits: DataBits = .eight,
        parity: Parity = .none,
        stopBits: StopBits = .one,
        flowControl: FlowControl = .none
    ) {
        self.baudRate = BaudRate.clamp(baudRate)
        self.dataBits = dataBits
        self.parity = parity
        self.stopBits = stopBits
        self.flowControl = flowControl
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        baudRate = BaudRate.clamp(
            try container.decodeIfPresent(Int.self, forKey: .baudRate) ?? BaudRate.default
        )
        dataBits = try container.decodeIfPresent(DataBits.self, forKey: .dataBits) ?? .eight
        parity = try container.decodeIfPresent(Parity.self, forKey: .parity) ?? .none
        stopBits = try container.decodeIfPresent(StopBits.self, forKey: .stopBits) ?? .one
        flowControl = try container.decodeIfPresent(FlowControl.self, forKey: .flowControl) ?? .none
    }

    /// Compact line settings, e.g. `115,200 8N1`.
    var summary: String {
        let parityLetter: String = {
            switch parity {
            case .none: return "N"
            case .even: return "E"
            case .odd: return "O"
            }
        }()
        return "\(BaudRate.formatted(baudRate)) \(dataBits.rawValue)\(parityLetter)\(stopBits.rawValue)"
    }
}
