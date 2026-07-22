import Foundation

@MainActor
final class AppSettingsStore: ObservableObject {
    static let shared = AppSettingsStore()

    private let defaults: UserDefaults
    private let layoutStyleKey = "appLayoutStyle"

    @Published var layoutStyle: AppLayoutStyle {
        didSet {
            guard layoutStyle != oldValue else { return }
            defaults.set(layoutStyle.rawValue, forKey: layoutStyleKey)
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let raw = defaults.string(forKey: layoutStyleKey),
           let style = AppLayoutStyle(rawValue: raw) {
            layoutStyle = style
        } else {
            layoutStyle = .multiWindow
        }
    }
}
