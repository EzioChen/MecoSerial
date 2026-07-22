import Foundation

/// Named serial line settings that can be applied to any device.
struct SerialProfile: Identifiable, Codable, Equatable, Hashable {
    var id: UUID
    var name: String
    var settings: DeviceSettings
    /// Built-in profiles ship with the app and cannot be deleted or renamed.
    var isBuiltIn: Bool

    init(
        id: UUID = UUID(),
        name: String,
        settings: DeviceSettings,
        isBuiltIn: Bool = false
    ) {
        self.id = id
        self.name = name
        self.settings = settings
        self.isBuiltIn = isBuiltIn
    }

    /// Standard UART defaults — 115200 8N1.
    static let generic = SerialProfile(
        id: UUID(uuidString: "A1000000-0000-4000-8000-000000000001")!,
        name: "Generic",
        settings: .default,
        isBuiltIn: true
    )

    /// Rockchip SoC debug UART — 1.5 Mbps 8N1.
    static let rockchip = SerialProfile(
        id: UUID(uuidString: "A1000000-0000-4000-8000-000000000002")!,
        name: "Rockchip Preset",
        settings: DeviceSettings(baudRate: 1_500_000),
        isBuiltIn: true
    )

    static let builtIns: [SerialProfile] = [generic, rockchip]
}
