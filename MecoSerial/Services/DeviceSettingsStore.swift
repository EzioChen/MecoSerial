import Foundation

@MainActor
final class DeviceSettingsStore: ObservableObject {
    static let shared = DeviceSettingsStore()

    private let defaults: UserDefaults
    private let storageKey = "deviceSettingsByPortID"
    private var cache: [String: DeviceSettings]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        cache = Self.load(from: defaults, key: storageKey)
    }

    func settings(for portID: String) -> DeviceSettings {
        cache[portID] ?? .default
    }

    func update(_ settings: DeviceSettings, for portID: String) {
        var normalized = settings
        normalized.baudRate = BaudRate.clamp(normalized.baudRate)
        cache[portID] = normalized
        persist()
        objectWillChange.send()
    }

    func setBaudRate(_ rate: Int, for portID: String) {
        var settings = settings(for: portID)
        settings.baudRate = BaudRate.clamp(rate)
        update(settings, for: portID)
    }

    private func persist() {
        do {
            let data = try JSONEncoder().encode(cache)
            defaults.set(data, forKey: storageKey)
        } catch {
            // Keep in-memory settings if persistence fails.
        }
    }

    private static func load(from defaults: UserDefaults, key: String) -> [String: DeviceSettings] {
        guard let data = defaults.data(forKey: key) else {
            return [:]
        }
        return (try? JSONDecoder().decode([String: DeviceSettings].self, from: data)) ?? [:]
    }
}
