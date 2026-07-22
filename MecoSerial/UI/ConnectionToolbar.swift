import SwiftUI

struct ConnectionToolbar: View {
    @ObservedObject var controller: ConnectionController
    @State private var showingSettings = false

    var body: some View {
        HStack(spacing: 12) {
            Text(controller.port.displayName)
                .font(.headline)
                .lineLimit(1)
                .truncationMode(.middle)
                .layoutPriority(-1)

            Button {
                showingSettings = true
            } label: {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.borderless)
            .help("Device settings")
            .accessibilityLabel("Settings for \(controller.port.displayName)")

            Divider()
                .frame(height: 18)

            Text("Baud")
                .foregroundStyle(.secondary)
                .fixedSize()

            BaudRateComboBox(baudRate: $controller.baudRate) { rate in
                controller.applyBaudRate(rate)
            }
            .layoutPriority(1)

            Divider()
                .frame(height: 18)

            Button(controller.isConnected ? "Stop" : "Start") {
                if controller.isConnected {
                    controller.stop()
                } else {
                    controller.start()
                }
            }
            .fixedSize()
            .help(
                controller.isConnected
                    ? "Close the serial port"
                    : "Open the serial port at the current baud rate"
            )

            Button("Clear Terminal") {
                controller.resetTerminal()
            }
            .fixedSize()

            Divider()
                .frame(height: 18)

            Button(controller.isLogging ? "Stop Logging" : "Start Logging") {
                controller.toggleLogging()
            }
            .fixedSize()
            .help(
                controller.isLogging
                    ? "Stop capturing and save the session log"
                    : "Start capturing console output; save when you stop"
            )

            Spacer(minLength: 8)

            connectionStatus
                .layoutPriority(-1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
        .sheet(isPresented: $showingSettings) {
            NavigationStack {
                DeviceSettingsSheet(port: controller.port) { settings in
                    controller.applyDeviceSettings(settings)
                }
            }
        }
    }

    @ViewBuilder
    private var connectionStatus: some View {
        if controller.isConnected {
            Label("Connected", systemImage: "circle.fill")
                .foregroundStyle(.green)
                .font(.caption)
                .fixedSize()
        } else if let error = controller.connectionError {
            Label(error, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .font(.caption)
                .lineLimit(1)
                .truncationMode(.tail)
                .help(error)
        } else {
            Label("Disconnected", systemImage: "circle")
                .foregroundStyle(.secondary)
                .font(.caption)
                .fixedSize()
        }

        if controller.isLogging {
            Label("Logging", systemImage: "record.circle")
                .foregroundStyle(.red)
                .font(.caption)
                .fixedSize()
        } else if let logFilePath = controller.lastLogFilePath {
            Text((logFilePath as NSString).lastPathComponent)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(logFilePath)
        }
    }
}
