import SwiftUI

struct DeviceSettingsSheet: View {
    let port: SerialPort
    /// When set, called instead of writing to the store directly (e.g. live apply via `ConnectionController`).
    var onSave: ((DeviceSettings) -> Void)?
    @ObservedObject private var store = DeviceSettingsStore.shared
    @ObservedObject private var profiles = ProfileStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var settings: DeviceSettings
    @State private var selectedProfileID: UUID?
    @State private var showingSaveProfile = false
    @State private var newProfileName = ""
    /// Prevents profile → settings → profile feedback while applying a preset.
    @State private var isApplyingProfile = false

    init(port: SerialPort, onSave: ((DeviceSettings) -> Void)? = nil) {
        self.port = port
        self.onSave = onSave
        let initial = DeviceSettingsStore.shared.settings(for: port.id)
        _settings = State(initialValue: initial)
        _selectedProfileID = State(
            initialValue: ProfileStore.shared.matchingProfile(for: initial)?.id
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Form {
                Section {
                    LabeledContent("Device", value: port.displayName)
                    LabeledContent("Path", value: port.path)
                    LabeledContent("Transport", value: port.transport.title)
                }

                Section {
                    Picker("Profile", selection: $selectedProfileID) {
                        Text("Custom").tag(Optional<UUID>.none)
                        ForEach(profiles.profiles) { profile in
                            Text(profile.name).tag(Optional(profile.id))
                        }
                    }
                    .onChange(of: selectedProfileID) { newID in
                        applySelectedProfile(newID)
                    }

                    Text("Profiles store baud rate and line settings for reuse across devices.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Profiles")
                }

                Section("Serial Line") {
                    HStack {
                        Text("Baud Rate")
                        Spacer()
                        BaudRateComboBox(baudRate: $settings.baudRate) { rate in
                            settings.baudRate = rate
                        }
                    }

                    Picker("Data Bits", selection: $settings.dataBits) {
                        ForEach(DataBits.allCases) { bits in
                            Text(bits.label).tag(bits)
                        }
                    }

                    Picker("Parity", selection: $settings.parity) {
                        ForEach(Parity.allCases) { parity in
                            Text(parity.label).tag(parity)
                        }
                    }

                    Picker("Stop Bits", selection: $settings.stopBits) {
                        ForEach(StopBits.allCases) { bits in
                            Text(bits.label).tag(bits)
                        }
                    }

                    Picker("Flow Control", selection: $settings.flowControl) {
                        ForEach(FlowControl.allCases) { flow in
                            Text(flow.label).tag(flow)
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .onChange(of: settings) { newSettings in
                guard !isApplyingProfile else { return }
                selectedProfileID = profiles.matchingProfile(for: newSettings)?.id
            }

            HStack {
                Button("Reset to Defaults") {
                    applyProfile(SerialProfile.generic)
                }
                .help("Restore Generic 115200 8N1 settings for this device")

                Button("Save as Profile…") {
                    newProfileName = settings.summary
                    showingSaveProfile = true
                }
                .help("Save the current line settings as a reusable profile")

                Spacer()

                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button("Save") {
                    if let onSave {
                        onSave(settings)
                    } else {
                        store.update(settings, for: port.id)
                    }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
            .padding()
        }
        .frame(minWidth: 420, minHeight: 480)
        .navigationTitle("Device Settings")
        .alert("Save as Profile", isPresented: $showingSaveProfile) {
            TextField("Profile Name", text: $newProfileName)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                let profile = profiles.add(name: newProfileName, settings: settings)
                selectedProfileID = profile.id
            }
        } message: {
            Text("Create a named profile from the current baud rate and line settings.")
        }
    }

    private func applySelectedProfile(_ id: UUID?) {
        guard let id, let profile = profiles.profile(id: id) else { return }
        applyProfile(profile)
    }

    private func applyProfile(_ profile: SerialProfile) {
        isApplyingProfile = true
        settings = profile.settings
        selectedProfileID = profile.id
        isApplyingProfile = false
    }
}
