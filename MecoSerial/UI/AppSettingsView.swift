import SwiftUI

struct AppSettingsView: View {
    @ObservedObject private var appSettings = AppSettingsStore.shared
    @ObservedObject private var profiles = ProfileStore.shared

    @State private var profileToRename: SerialProfile?
    @State private var renameText = ""
    @State private var profilePendingDelete: SerialProfile?

    var body: some View {
        Form {
            Section {
                Picker(selection: $appSettings.layoutStyle) {
                    ForEach(AppLayoutStyle.allCases) { style in
                        Label(style.title, systemImage: style.systemImage)
                            .tag(style)
                    }
                } label: {
                    Text("Window Layout")
                }
                .pickerStyle(.radioGroup)

                Text(appSettings.layoutStyle.detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } header: {
                Text("Appearance")
            } footer: {
                Text("Layout changes apply immediately in the main window. Existing connection windows stay open until you close them.")
            }

            Section {
                ForEach(profiles.profiles) { profile in
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(profile.name)
                                if profile.isBuiltIn {
                                    Text("Built-in")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(.quaternary, in: Capsule())
                                }
                            }
                            Text(profile.settings.summary)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        if !profile.isBuiltIn {
                            Button("Rename") {
                                profileToRename = profile
                                renameText = profile.name
                            }
                            .buttonStyle(.borderless)

                            Button("Delete", role: .destructive) {
                                profilePendingDelete = profile
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
            } header: {
                Text("Profiles")
            } footer: {
                Text("Profiles store baud rate and line settings for reuse across devices. Create new ones from a device’s Settings sheet with Save as Profile…")
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 440, minHeight: 360)
        .frame(width: 440)
        .padding()
        .alert(
            "Rename Profile",
            isPresented: Binding(
                get: { profileToRename != nil },
                set: { if !$0 { profileToRename = nil } }
            )
        ) {
            TextField("Profile Name", text: $renameText)
            Button("Cancel", role: .cancel) {
                profileToRename = nil
            }
            Button("Save") {
                if let profileToRename {
                    profiles.rename(profileToRename.id, to: renameText)
                }
                self.profileToRename = nil
            }
        }
        .alert(
            "Delete Profile?",
            isPresented: Binding(
                get: { profilePendingDelete != nil },
                set: { if !$0 { profilePendingDelete = nil } }
            )
        ) {
            Button("Cancel", role: .cancel) {
                profilePendingDelete = nil
            }
            Button("Delete", role: .destructive) {
                if let profilePendingDelete {
                    profiles.delete(profilePendingDelete.id)
                }
                self.profilePendingDelete = nil
            }
        } message: {
            if let profilePendingDelete {
                Text("Delete “\(profilePendingDelete.name)”? Devices that already use these settings keep their current configuration.")
            }
        }
    }
}
