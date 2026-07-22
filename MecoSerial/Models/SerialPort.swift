import Foundation

enum SerialTransport: String, Codable, Hashable, CaseIterable, Identifiable {
    case usb
    case bluetooth

    var id: String { rawValue }

    var title: String {
        switch self {
        case .usb: return "USB"
        case .bluetooth: return "Bluetooth"
        }
    }

    var systemImage: String {
        switch self {
        case .usb: return "cable.connector"
        case .bluetooth: return "antenna.radiowaves.left.and.right"
        }
    }
}

struct SerialPort: Identifiable, Hashable, Codable {
    let id: String
    let path: String
    let name: String
    let transport: SerialTransport
    let vendorID: UInt16?
    let productID: UInt16?
    let manufacturer: String?
    let productName: String?

    var displayName: String {
        if !name.isEmpty, name != path {
            return name
        }
        return (path as NSString).lastPathComponent
    }

    var detailText: String {
        var parts: [String] = [path]
        if let manufacturer, !manufacturer.isEmpty {
            parts.append(manufacturer)
        }
        if let productName, !productName.isEmpty {
            parts.append(productName)
        }
        if let vendorID, let productID {
            parts.append(String(format: "VID:%04X PID:%04X", vendorID, productID))
        }
        return parts.joined(separator: " · ")
    }

    init(
        id: String,
        path: String,
        name: String,
        transport: SerialTransport,
        vendorID: UInt16? = nil,
        productID: UInt16? = nil,
        manufacturer: String? = nil,
        productName: String? = nil
    ) {
        self.id = id
        self.path = path
        self.name = name
        self.transport = transport
        self.vendorID = vendorID
        self.productID = productID
        self.manufacturer = manufacturer
        self.productName = productName
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        path = try container.decode(String.self, forKey: .path)
        name = try container.decode(String.self, forKey: .name)
        transport = try container.decodeIfPresent(SerialTransport.self, forKey: .transport) ?? .usb
        vendorID = try container.decodeIfPresent(UInt16.self, forKey: .vendorID)
        productID = try container.decodeIfPresent(UInt16.self, forKey: .productID)
        manufacturer = try container.decodeIfPresent(String.self, forKey: .manufacturer)
        productName = try container.decodeIfPresent(String.self, forKey: .productName)
    }
}
