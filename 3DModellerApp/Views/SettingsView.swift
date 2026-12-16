import SwiftUI

/// Settings view for API configuration
struct SettingsView: View {
    @Environment(AppModel.self) private var appModel
    @AppStorage("llmApiKey") private var llmApiKey = ""
    @AppStorage("llmProvider") private var llmProvider = "claude"

    var body: some View {
        TabView {
            Tab("API", systemImage: "key") { apiSettingsTab }
            Tab("Appearance", systemImage: "paintbrush") { appearanceSettingsTab }
        }
        .frame(width: 450, height: 250)
        .padding()
    }

    // MARK: - API Settings

    private var apiSettingsTab: some View {
        Form {
            Section {
                Picker("Provider", selection: $llmProvider) {
                    Text("Claude").tag("claude")
                    Text("OpenAI").tag("openai")
                }

                SecureField("API Key", text: $llmApiKey)
                    .textFieldStyle(.roundedBorder)

                if llmApiKey.isEmpty {
                    Label("An API key is required for the assistant", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                        .font(.caption)
                }
            } header: {
                Text("LLM Provider")
            } footer: {
                Text("Your API key is stored securely in app preferences.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Appearance Settings

    private var appearanceSettingsTab: some View {
        @Bindable var appModel = appModel
        return Form {
            Section {
                Toggle("Show Grid", isOn: .constant(true))
                Toggle("Show Axes", isOn: .constant(true))
            } header: {
                Text("Viewport")
            }

            Section {
                Toggle("Show Inspector", isOn: $appModel.showInspector)
            } header: {
                Text("Assistant")
            }
        }
        .formStyle(.grouped)
    }
}

#Preview {
    SettingsView()
        .environment(AppModel())
}
