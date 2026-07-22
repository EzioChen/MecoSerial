import Foundation

@MainActor
final class ProfileStore: ObservableObject {
    static let shared = ProfileStore()

    private let defaults: UserDefaults
    private let storageKey = "customSerialProfiles"
    private var customProfiles: [SerialProfile]

    /// Built-in profiles followed by user-defined ones, sorted by name within customs.
    var profiles: [SerialProfile] {
        SerialProfile.builtIns + customProfiles.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        customProfiles = Self.load(from: defaults, key: storageKey)
    }

    func profile(id: UUID) -> SerialProfile? {
        profiles.first { $0.id == id }
    }

    /// Returns the first profile whose settings exactly match, preferring built-ins.
    func matchingProfile(for settings: DeviceSettings) -> SerialProfile? {
        profiles.first { $0.settings == settings }
    }

    @discardableResult
    func add(name: String, settings: DeviceSettings) -> SerialProfile {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let profile = SerialProfile(
            name: trimmed.isEmpty ? "Untitled Profile" : trimmed,
            settings: normalized(settings)
        )
        customProfiles.append(profile)
        persist()
        objectWillChange.send()
        return profile
    }

    func update(_ profile: SerialProfile) {
        guard !profile.isBuiltIn,
              let index = customProfiles.firstIndex(where: { $0.id == profile.id })
        else { return }

        var updated = profile
        updated.settings = normalized(updated.settings)
        let trimmed = updated.name.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.name = trimmed.isEmpty ? "Untitled Profile" : trimmed
        customProfiles[index] = updated
        persist()
        objectWillChange.send()
    }

    func rename(_ id: UUID, to name: String) {
        guard let existing = profile(id: id), !existing.isBuiltIn else { return }
        var updated = existing
        updated.name = name
        update(updated)
    }

    func delete(_ id: UUID) {
        guard let existing = profile(id: id), !existing.isBuiltIn else { return }
        customProfiles.removeAll { $0.id == id }
        persist()
        objectWillChange.send()
    }

    private func normalized(_ settings: DeviceSettings) -> DeviceSettings {
        var copy = settings
        copy.baudRate = BaudRate.clamp(copy.baudRate)
        return copy
    }

    private func persist() {
        do {
            let data = try JSONEncoder().encode(customProfiles)
            defaults.set(data, forKey: storageKey)
        } catch {
            // Keep in-memory profiles if persistence fails.
        }
    }

    private static func load(from defaults: UserDefaults, key: String) -> [SerialProfile] {
        guard let data = defaults.data(forKey: key) else {
            return []
        }
        let decoded = (try? JSONDecoder().decode([SerialProfile].self, from: data)) ?? []
        // Never persist built-ins; strip any that leaked in from older builds.
        let builtInIDs = Set(SerialProfile.builtIns.map(\.id))
        return decoded.filter { !$0.isBuiltIn && !builtInIDs.contains($0.id) }
    }
}
