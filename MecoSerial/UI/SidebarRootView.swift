import SwiftUI

struct SidebarRootView: View {
    @StateObject private var enumerator = PortEnumerator()
    @StateObject private var sessions = SidebarSessionStore()
    @ObservedObject private var settingsStore = DeviceSettingsStore.shared
    @State private var settingsPort: SerialPort?
    @State private var columnVisibility = NavigationSplitViewVisibility.all

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            sidebar
        } detail: {
            detail
        }
        .navigationSplitViewStyle(.balanced)
        .frame(minWidth: 960, minHeight: 560)
        .sheet(item: $settingsPort) { port in
            NavigationStack {
                if let session = sessions.sessions.first(where: { $0.port.id == port.id }) {
                    DeviceSettingsSheet(port: port) { settings in
                        session.controller.applyDeviceSettings(settings)
                    }
                } else {
                    DeviceSettingsSheet(port: port)
                }
            }
        }
        .onAppear {
            enumerator.refresh()
            AppSessionCoordinator.shared.setOpenHandler { port in
                sessions.open(port)
            }
        }
        .onDisappear {
            sessions.closeAll()
        }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Adapters")
                    .font(.headline)
                Spacer()
                Button {
                    enumerator.refresh()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .help("Refresh adapters")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider()

            List(selection: Binding(
                get: { sessions.selectedSession?.port.id },
                set: { portID in
                    guard let portID,
                          let port = listedPorts.first(where: { $0.id == portID })
                    else { return }
                    sessions.open(port)
                }
            )) {
                ForEach(SerialTransport.allCases) { transport in
                    Section {
                        ForEach(ports(for: transport)) { port in
                            SidebarPortRow(
                                port: port,
                                settingsSummary: settingsStore.settings(for: port.id).summary,
                                controller: sessions.sessions.first { $0.port.id == port.id }?.controller,
                                isPresent: enumerator.ports.contains { $0.id == port.id },
                                onSettings: { settingsPort = port }
                            )
                            .tag(port.id)
                            .contextMenu {
                                Button(sessions.isOpen(port.id) ? "Show Terminal" : "Open") {
                                    sessions.open(port)
                                }
                                Button("Settings…") {
                                    settingsPort = port
                                }
                                if let session = sessions.sessions.first(where: { $0.port.id == port.id }) {
                                    Divider()
                                    Button("Close Terminal", role: .destructive) {
                                        sessions.close(session.id)
                                    }
                                }
                            }
                        }
                    } header: {
                        Label(transport.title, systemImage: transport.systemImage)
                    }
                }
            }
            .listStyle(.sidebar)
        }
        .navigationSplitViewColumnWidth(min: 220, ideal: 260, max: 340)
    }

    private var detail: some View {
        VStack(spacing: 0) {
            if !sessions.sessions.isEmpty {
                SessionTabBar(
                    sessions: sessions.sessions,
                    selectedSessionID: sessions.selectedSessionID,
                    onSelect: { sessions.select($0) },
                    onClose: { sessions.close($0) }
                )
                Divider()
            }

            ZStack {
                if sessions.sessions.isEmpty {
                    EmptyStateView(
                        title: "No Open Terminal",
                        systemImage: "cable.connector",
                        description: Text("Select a serial adapter in the sidebar to open a session tab.")
                    )
                } else {
                    ForEach(sessions.sessions) { session in
                        ConnectionContentView(controller: session.controller)
                            .opacity(session.id == sessions.selectedSessionID ? 1 : 0)
                            .allowsHitTesting(session.id == sessions.selectedSessionID)
                            .accessibilityHidden(session.id != sessions.selectedSessionID)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// Present adapters plus any whose device went away while a session is
    /// open, so a resetting device keeps its row and tab.
    private var listedPorts: [SerialPort] {
        let presentIDs = Set(enumerator.ports.map(\.id))
        let departed = sessions.sessions
            .map(\.port)
            .filter { !presentIDs.contains($0.id) }
        return enumerator.ports + departed
    }

    private func ports(for transport: SerialTransport) -> [SerialPort] {
        listedPorts
            .filter { $0.transport == transport }
            .sorted {
                $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
            }
    }
}

private struct SidebarPortRow: View {
    let port: SerialPort
    let settingsSummary: String
    let controller: ConnectionController?
    let isPresent: Bool
    let onSettings: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: port.transport.systemImage)
                .font(.body)
                .foregroundStyle(.secondary)
                .frame(width: 18)

            VStack(alignment: .leading, spacing: 2) {
                Text(port.displayName)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                    .foregroundStyle(isPresent ? .primary : .secondary)

                HStack(spacing: 6) {
                    if let controller {
                        SessionStatusBadge(
                            controller: controller,
                            idleLabel: isPresent ? "Open" : "Disconnected"
                        )
                    } else {
                        Text(port.transport.title)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Text(settingsSummary)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            if controller != nil {
                Image(systemName: "terminal")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .help("Terminal open")
            }

            Button {
                onSettings()
            } label: {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.borderless)
            .help("Device settings")
            .accessibilityLabel("Settings for \(port.displayName)")
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
    }
}

private struct SessionStatusBadge: View {
    @ObservedObject var controller: ConnectionController
    var idleLabel: String

    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(controller.statusColor)
                .frame(width: 6, height: 6)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private var label: String {
        if controller.isConnected { return "Connected" }
        if controller.isWaitingForDevice { return "Waiting for device" }
        return idleLabel
    }
}

private struct SessionTabBar: View {
    let sessions: [SidebarSessionStore.Session]
    let selectedSessionID: UUID?
    let onSelect: (UUID) -> Void
    let onClose: (UUID) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(sessions) { session in
                    SessionTab(
                        controller: session.controller,
                        title: session.port.displayName,
                        isSelected: session.id == selectedSessionID,
                        onSelect: { onSelect(session.id) },
                        onClose: { onClose(session.id) }
                    )
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
        .background(.bar)
    }
}

private struct SessionTab: View {
    @ObservedObject var controller: ConnectionController
    let title: String
    let isSelected: Bool
    let onSelect: () -> Void
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(controller.statusColor)
                .frame(width: 7, height: 7)

            Text(title)
                .font(.callout)
                .lineLimit(1)

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help("Close session")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(isSelected ? Color.accentColor.opacity(0.35) : Color.clear, lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .onTapGesture(perform: onSelect)
    }
}

private extension ConnectionController {
    var statusColor: Color {
        if isConnected { return .green }
        if isWaitingForDevice { return .orange }
        return .secondary.opacity(0.45)
    }
}
