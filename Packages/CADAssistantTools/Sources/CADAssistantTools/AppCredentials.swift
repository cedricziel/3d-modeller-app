/// Where the app keeps its Anthropic API key; the app and `cadbench --app-key` both read it here.
public enum AppCredentials {
    /// The app's bundle identifier: the keychain service and the preferences domain.
    public static let service = "com.example.3dmodeller"
    public static let account = "anthropic"
    /// The defaults key that held the key before the keychain.
    public static let legacyDefaultsKey = "llmApiKey"
}
