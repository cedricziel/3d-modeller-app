import SwiftUIAssistant

/// Reads the arguments of a call for its label; a missing or oddly typed argument just leaves that part out.
enum ToolLabel {
    static func text(_ arguments: [String: JSONValue], _ key: String) -> String? {
        guard let text = arguments[key]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty
        else { return nil }
        return text
    }

    /// A number or an expression as written in the call
    static func value(_ value: JSONValue) -> String? {
        switch value {
        case .string(let text): text.isEmpty ? nil : text
        case .number(let number): Format.number(number)
        case .integer(let integer): String(integer)
        default: nil
        }
    }

    static func count(_ number: Int, _ noun: String) -> String {
        "\(number) \(noun)\(number == 1 ? "" : "s")"
    }

    static func join(_ label: String, _ name: String?) -> String {
        name.map { "\(label) \($0)" } ?? label
    }
}
