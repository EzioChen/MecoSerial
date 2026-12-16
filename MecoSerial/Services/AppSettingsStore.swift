import Foundation

@MainActor
final class AppSettingsStore: ObservableObject {
    static let shared = AppSettingsStore()

    private let defaults: UserDefaults
    private let layoutStyleKey = "appLayoutStyle"
    private let timestampLinesKey = "timestampLinesEnabled"

    @Published var layoutStyle: AppLayoutStyle {
        didSet {
            guard layoutStyle != oldValue else { return }
            defaults.set(layoutStyle.rawValue, forKey: layoutStyleKey)
        }
    }

    /// Prefix each received line with the Mac's current time in the terminal
    /// and in session logs. On by default; MCP traffic stays raw.
    @Published var timestampLinesEnabled: Bool {
        didSet {
            guard timestampLinesEnabled != oldValue else { return }
            defaults.set(timestampLinesEnabled, forKey: timestampLinesKey)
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
        timestampLinesEnabled = defaults.object(forKey: timestampLinesKey) as? Bool ?? true
    }
}
