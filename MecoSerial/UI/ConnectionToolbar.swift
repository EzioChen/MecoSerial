import SwiftUI

struct ConnectionToolbar: View {
    @ObservedObject var controller: ConnectionController
    @ObservedObject private var appSettings = AppSettingsStore.shared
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

            Toggle(isOn: $appSettings.timestampLinesEnabled) {
                Image(systemName: "clock")
            }
            .toggleStyle(.button)
            .help("Prefix each line with the Mac's current time (HOST, coloured); device output stays raw")
            .accessibilityLabel("Timestamp each line")

            Divider()
                .frame(height: 18)

            Button(controller.isStarted ? "Stop" : "Start") {
                if controller.isStarted {
                    controller.stop()
                } else {
                    controller.start()
                }
            }
            .fixedSize()
            .help(
                controller.isStarted
                    ? "Close the serial port and stop reconnecting"
                    : "Open the serial port at the current baud rate; reconnects automatically if the device resets"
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
        } else if controller.isWaitingForDevice {
            Label("Waiting for device…", systemImage: "arrow.triangle.2.circlepath")
                .foregroundStyle(.orange)
                .font(.caption)
                .fixedSize()
                .help(controller.connectionError.map { "Reconnects when the device returns (\($0))" }
                    ?? "Reconnects when the device returns")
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
