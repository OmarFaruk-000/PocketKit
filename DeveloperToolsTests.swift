
import Foundation

// --- Mocking the Service for standalone testing ---
struct URLCodingMode {
    static let full = "full"
    static let component = "component"
}

final class DeveloperToolService {
    static let shared = DeveloperToolService()
    private init() {}

    func formatJSON(_ input: String) throws -> String {
        guard let data = input.data(using: .utf8) else { throw NSError(domain: "Invalid Input", code: 0) }
        let jsonObject = try JSONSerialization.jsonObject(with: data, options: [])
        let prettyData = try JSONSerialization.data(withJSONObject: jsonObject, options: [.prettyPrinted, .sortedKeys])
        guard let prettyString = String(data: prettyData, encoding: .utf8) else { throw NSError(domain: "Encoding Error", code: 1) }
        return prettyString
    }

    func minifyJSON(_ input: String) throws -> String {
        guard let data = input.data(using: .utf8) else { throw NSError(domain: "Invalid Input", code: 0) }
        let jsonObject = try JSONSerialization.jsonObject(with: data, options: [])
        let compactData = try JSONSerialization.data(withJSONObject: jsonObject, options: [.sortedKeys])
        guard let compactString = String(data: compactData, encoding: .utf8) else { throw NSError(domain: "Encoding Error", code: 1) }
        return compactString
    }

    func encodeBase64(_ input: String) -> String? {
        guard let data = input.data(using: .utf8) else { return nil }
        return data.base64EncodedString()
    }

    func decodeBase64(_ input: String) -> String? {
        let cleaned = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = Data(base64Encoded: cleaned, options: .ignoreUnknownCharacters) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func urlEncode(_ input: String, mode: String = URLCodingMode.full) -> String? {
        switch mode {
        case URLCodingMode.full:
            return input.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)
        case URLCodingMode.component:
            var allowed = CharacterSet.urlQueryAllowed
            allowed.remove(charactersIn: "&amp;=+")
            return input.addingPercentEncoding(withAllowedCharacters: allowed)
        default: return nil
        }
    }

    func urlDecode(_ input: String) -> String? {
        return input.removingPercentEncoding
    }

    func validateJSON(_ input: String) -> (isValid: Bool, message: String) {
        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return (false, "Text is empty")
        }
        guard let data = input.data(using: .utf8) else { return (false, "Cannot convert to UTF-8") }
        do {
            _ = try JSONSerialization.jsonObject(with: data, options: [])
            return (true, "Valid")
        } catch { return (false, error.localizedDescription) }
    }
}

// --- Test Runner ---

func assert(_ condition: Bool, _ message: String) {
    if !condition {
        print("Test Failed: \(message)")
        exit(1)
    }
}

print("Running Tests...")

let service = DeveloperToolService.shared

// JSON Tests
let validJSON = "{\"a\": 1, \"b\": \"hello\"}"
let formattedJSON = try! service.formatJSON(validJSON)
assert(formattedJSON.contains("\"a\" : 1"), "JSON formatting failed")

// Base64 Tests
let originalText = "বাংলা টেক্সট"
let encoded = service.encodeBase64(originalText)!
let decoded = service.decodeBase64(encoded)!
assert(originalText == decoded, "Base64 round-trip failed")

// URL Tests
let url = "https://example.com/search?q=বাংলা"
let encodedURL = service.urlEncode(url, mode: URLCodingMode.full)!
assert(encodedURL.contains("%E0%A6%AC"), "URL encoding failed")

print("All tests passed!")
