import SwiftUI
import SwiftUIAssistant

/// Settings for the Claude assistant
struct SettingsView: View {
    @Environment(APIKeyStore.self) private var apiKeys
    @State private var draft = ""
    @State private var failure: String?

    var body: some View {
        Form {
            Section {
                SecureField("API Key", text: $draft)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(save)

                HStack {
                    Button("Save", action: save)
                        .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines) == apiKeys.key)
                    Button("Remove", role: .destructive) {
                        perform { try apiKeys.delete() }
                    }
                    .disabled(apiKeys.key.isEmpty)
                }

                if let failure {
                    Label(failure, systemImage: "xmark.octagon")
                        .foregroundStyle(.red)
                        .font(.caption)
                } else if apiKeys.key.isEmpty {
                    Label("An API key is required for the assistant", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                        .font(.caption)
                }
            } header: {
                Text("Claude")
            } footer: {
                Text("The key is kept in your login keychain. Open windows pick up a saved key at once.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 450)
        .padding()
        .onAppear { draft = apiKeys.key }
    }

    private func save() {
        perform { try apiKeys.save(draft) }
    }

    private func perform(_ change: () throws -> Void) {
        do {
            try change()
            draft = apiKeys.key
            failure = nil
        } catch {
            failure = error.localizedDescription
        }
    }
}

#Preview {
    SettingsView()
        .environment(APIKeyStore(storage: InMemorySecretStorage()))
}
