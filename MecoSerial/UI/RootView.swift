import SwiftUI

struct RootView: View {
    @ObservedObject private var appSettings = AppSettingsStore.shared

    var body: some View {
        Group {
            switch appSettings.layoutStyle {
            case .multiWindow:
                OverviewView()
            case .sidebar:
                SidebarRootView()
            }
        }
    }
}
