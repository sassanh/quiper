import Foundation

/// Resolves the text typed into a location bar into a navigable URL.
/// Accepts full URLs, bare hosts ("example.com"), and absolute file paths.
/// Shared by the macOS and iPad location bars so both read the same input the
/// same way.
enum LocationAddress {
    static func navigationURL(fromInput rawInput: String) -> URL? {
        let input = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return nil }

        if input.hasPrefix("/") {
            return URL(fileURLWithPath: input)
        }

        func parsed(_ candidate: String) -> URL? {
            guard let url = URL(string: candidate),
                  let scheme = url.scheme,
                  !scheme.isEmpty else { return nil }
            guard url.isFileURL || !(url.host ?? "").isEmpty else { return nil }
            return url
        }

        if let url = parsed(input) { return url }

        let percentEncoded = input.replacingOccurrences(of: " ", with: "%20")
        if let url = parsed(percentEncoded) { return url }

        return parsed("https://\(percentEncoded)")
    }
}
