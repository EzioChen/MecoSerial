import Foundation

enum AppLayoutStyle: String, CaseIterable, Identifiable, Codable {
    case multiWindow
    case sidebar

    var id: String { rawValue }

    var title: String {
        switch self {
        case .multiWindow: return "Windows"
        case .sidebar: return "Sidebar"
        }
    }

    var systemImage: String {
        switch self {
        case .multiWindow: return "macwindow.on.rectangle"
        case .sidebar: return "sidebar.left"
        }
    }

    var detail: String {
        switch self {
        case .multiWindow:
            return "Overview with USB and Bluetooth tabs. Each connection opens in its own window."
        case .sidebar:
            return "Single window with adapters in a sidebar. Open sessions appear as tabs in the main pane."
        }
    }
}
