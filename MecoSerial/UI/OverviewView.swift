import SwiftUI

struct OverviewView: View {
    @StateObject private var enumerator = PortEnumerator()
    @ObservedObject private var settingsStore = DeviceSettingsStore.shared
    @Environment(\.openWindow) private var openWindow
    @State private var settingsPort: SerialPort?

    var body: some View {
        NavigationStack {
            TabView {
                ForEach(SerialTransport.allCases) { transport in
                    transportContent(for: transport)
                        .tabItem {
                            Label(transport.title, systemImage: transport.systemImage)
                        }
                }
            }
            .navigationTitle("Serial Adapters")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        enumerator.refresh()
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                }
            }
            .sheet(item: $settingsPort) { port in
                NavigationStack {
                    DeviceSettingsSheet(port: port)
                }
            }
        }
        .frame(minWidth: 560, minHeight: 360)
        .onAppear {
            enumerator.refresh()
            AppSessionCoordinator.shared.setOpenHandler { port in
                openWindow(id: "connection", value: port)
            }
        }
    }

    @ViewBuilder
    private func transportContent(for transport: SerialTransport) -> some View {
        let ports = ports(for: transport)
        if ports.isEmpty {
            EmptyStateView(
                title: "No \(transport.title) Adapters",
                systemImage: transport.systemImage,
                description: Text("Connect a \(transport.title) serial adapter to see it here.")
            )
        } else {
            List {
                ForEach(ports) { port in
                    PortRow(
                        port: port,
                        settingsSummary: settingsSummary(for: port),
                        onOpen: { openWindow(id: "connection", value: port) },
                        onSettings: { settingsPort = port }
                    )
                }
            }
            .listStyle(.inset)
        }
    }

    private func ports(for transport: SerialTransport) -> [SerialPort] {
        enumerator.ports
            .filter { $0.transport == transport }
            .sorted {
                $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
            }
    }

    private func settingsSummary(for port: SerialPort) -> String {
        settingsStore.settings(for: port.id).summary
    }
}

private struct PortRow: View {
    let port: SerialPort
    let settingsSummary: String
    let onOpen: () -> Void
    let onSettings: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(port.displayName)
                    .font(.headline)
                Text(port.detailText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(settingsSummary)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            Spacer()

            Button {
                onSettings()
            } label: {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.borderless)
            .help("Device settings")
            .accessibilityLabel("Settings for \(port.displayName)")

            Button("Open") {
                onOpen()
            }
            .keyboardShortcut(.defaultAction)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            onOpen()
        }
        .contextMenu {
            Button("Open") {
                onOpen()
            }
            Button("Settings…") {
                onSettings()
            }
        }
    }
}
