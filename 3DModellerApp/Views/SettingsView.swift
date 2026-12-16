import SwiftUI

/// Settings for the Claude assistant
struct SettingsView: View {
    @AppStorage("llmApiKey") private var llmApiKey = ""

    var body: some View {
        Form {
            Section {
                SecureField("API Key", text: $llmApiKey)
                    .textFieldStyle(.roundedBorder)

                if llmApiKey.isEmpty {
                    Label("An API key is required for the assistant", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                        .font(.caption)
                }
            } header: {
                Text("Claude")
            } footer: {
                Text("The key is kept in this app's preferences, unencrypted. Open windows pick up a change at once.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 450)
        .padding()
    }
}

#Preview {
    SettingsView()
}
