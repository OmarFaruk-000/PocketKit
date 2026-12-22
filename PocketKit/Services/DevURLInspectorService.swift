//
//  DevURLInspectorService.swift
//  PocketKit
//

import Foundation

// MARK: - Models

struct DevURLQueryItem: Identifiable, Equatable, Codable, Sendable {
    let id: UUID
    var name: String
    var value: String
    var isEnabled: Bool

    nonisolated init(
        id: UUID = UUID(),
        name: String,
        value: String,
        isEnabled: Bool = true
    ) {
        self.id = id
        self.name = name
        self.value = value
        self.isEnabled = isEnabled
    }
}

struct DevParsedURL: Equatable, Sendable {
    var scheme: String
    var user: String
    var password: String
    var host: String
    var port: Int?
    var path: String
    var queryItems: [DevURLQueryItem]
    var fragment: String
    var isQueryOnly: Bool

    nonisolated init(
        scheme: String = "",
        user: String = "",
        password: String = "",
        host: String = "",
        port: Int? = nil,
        path: String = "",
        queryItems: [DevURLQueryItem] = [],
        fragment: String = "",
        isQueryOnly: Bool = false
    ) {
        self.scheme = scheme
        self.user = user
        self.password = password
        self.host = host
        self.port = port
        self.path = path
        self.queryItems = queryItems
        self.fragment = fragment
        self.isQueryOnly = isQueryOnly
    }
}

enum DevURLInspectorError: Error, LocalizedError, Equatable, Sendable {
    case emptyInput
    case invalidURL(String)

    nonisolated var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "URL input is empty."
        case .invalidURL(let detail):
            return "Invalid URL: \(detail)"
        }
    }
}

// MARK: - Service

final class DevURLInspectorService: Sendable {
    nonisolated static let shared = DevURLInspectorService()

    /// RFC 3986 unreserved ASCII characters: A-Z a-z 0-9 - . _ ~
    nonisolated private static let rfc3986Unreserved = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )

    nonisolated private static let fullURLAllowed: CharacterSet = {
        var set = CharacterSet.urlQueryAllowed
        set.insert(charactersIn: "#[]")
        return set
    }()

    nonisolated private static let queryComponentAllowed: CharacterSet = {
        var set = CharacterSet.urlQueryAllowed
        set.remove(charactersIn: "&=+")
        return set
    }()

    nonisolated private static let userInfoAllowed: CharacterSet = {
        var set = CharacterSet.urlUserAllowed
        set.remove(charactersIn: "@:")
        return set
    }()

    nonisolated private static let numericOpaqueSchemes: Set<String> = [
        "tel", "sms", "fax", "callto"
    ]

    nonisolated init() {}

    // MARK: - Parsing

    nonisolated func parse(_ input: String) throws -> DevParsedURL {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw DevURLInspectorError.emptyInput
        }

        // Case 1: Leading '?' standalone query string (e.g., "?a=1&b=2#top").
        if trimmed.hasPrefix("?") {
            let withoutQuestion = String(trimmed.dropFirst())
            let (rawQuery, rawFragment) = Self.splitFragment(withoutQuestion)
            return DevParsedURL(
                queryItems: parseQueryString(rawQuery),
                fragment: decode(rawFragment) ?? rawFragment,
                isQueryOnly: true
            )
        }

        // Case 2: Path-only relative URL (e.g., "/v1/items?page=2#sec").
        if trimmed.hasPrefix("/") {
            let (beforeFragment, rawFragment) = Self.splitFragment(trimmed)
            let (rawPath, rawQuery) = Self.splitQuery(beforeFragment)
            return DevParsedURL(
                path: decode(rawPath) ?? rawPath,
                queryItems: rawQuery.map { parseQueryString($0) } ?? [],
                fragment: decode(rawFragment) ?? rawFragment,
                isQueryOnly: false
            )
        }

        // Case 3: Hierarchical URL with scheme:// (evaluated before query-only and schemeless heuristics).
        if let schemeRange = trimmed.range(of: "://") {
            let rawScheme = String(trimmed[..<schemeRange.lowerBound])
            let isLikelyEmbeddedURL = rawScheme.contains("/")
                || rawScheme.contains("?")
                || rawScheme.contains("#")
                || rawScheme.contains("=")

            if !isLikelyEmbeddedURL {
                guard Self.isValidScheme(rawScheme) else {
                    throw DevURLInspectorError.invalidURL("Invalid or missing URL scheme '\(rawScheme)'.")
                }

                let scheme = rawScheme.lowercased()
                let afterScheme = String(trimmed[schemeRange.upperBound...])
                let (beforeFragment, rawFragment) = Self.splitFragment(afterScheme)
                let (authorityAndPath, rawQuery) = Self.splitQuery(beforeFragment)

                let authority: String
                let rawPath: String
                if let slashIndex = authorityAndPath.firstIndex(of: "/") {
                    authority = String(authorityAndPath[..<slashIndex])
                    rawPath = String(authorityAndPath[slashIndex...])
                } else {
                    authority = authorityAndPath
                    rawPath = ""
                }

                if authority.isEmpty && rawPath.isEmpty {
                    throw DevURLInspectorError.invalidURL("URL is missing a host or path.")
                }

                let parsedAuthority = try Self.parseAuthority(authority)
                let decodedPath = decode(rawPath) ?? rawPath
                let decodedFragment = decode(rawFragment) ?? rawFragment
                let queryItems = rawQuery.map { parseQueryString($0) } ?? []

                return DevParsedURL(
                    scheme: scheme,
                    user: parsedAuthority.user,
                    password: parsedAuthority.password,
                    host: parsedAuthority.host,
                    port: parsedAuthority.port,
                    path: decodedPath,
                    queryItems: queryItems,
                    fragment: decodedFragment,
                    isQueryOnly: false
                )
            }
        }

        // Case 4: Opaque scheme URI without "//" (e.g., "mailto:dev@example.com?subject=Hello",
        // "tel:+1-555-0100", "urn:isbn:0451450523"), evaluated before query-only and schemeless host:port heuristics.
        if let colonIndex = trimmed.firstIndex(of: ":") {
            let candidateScheme = String(trimmed[..<colonIndex])
            let afterColon = trimmed[trimmed.index(after: colonIndex)...]

            if Self.isValidScheme(candidateScheme),
               !afterColon.hasPrefix("//"),
               !Self.looksLikeSchemelessHostPort(hostCandidate: candidateScheme, afterColon: afterColon) {
                let (beforeFragment, rawFragment) = Self.splitFragment(String(afterColon))
                if !beforeFragment.isEmpty,
                   !beforeFragment.contains(where: { $0.isWhitespace }) {
                    let (opaquePath, opaqueQuery) = Self.splitQuery(beforeFragment)
                    return DevParsedURL(
                        scheme: candidateScheme.lowercased(),
                        path: decode(opaquePath) ?? opaquePath,
                        queryItems: opaqueQuery.map { parseQueryString($0) } ?? [],
                        fragment: decode(rawFragment) ?? rawFragment,
                        isQueryOnly: false
                    )
                }
            }
        }

        // Case 5: Standalone query string without '?' (e.g., "a=1&b=2" or "redirect=https://x.com&a=1").
        if Self.looksLikeStandaloneQueryString(trimmed) {
            let (rawQuery, rawFragment) = Self.splitFragment(trimmed)
            return DevParsedURL(
                queryItems: parseQueryString(rawQuery),
                fragment: decode(rawFragment) ?? rawFragment,
                isQueryOnly: true
            )
        }

        // Case 6: Schemeless host/path URL (e.g., "example.com/search?q=swift", "localhost:3000/api", "[::1]:8080/health").
        let (beforeFragment, rawFragment) = Self.splitFragment(trimmed)
        let (authorityAndPath, rawQuery) = Self.splitQuery(beforeFragment)

        let firstComponent: String
        let rawPath: String
        if let slashIndex = authorityAndPath.firstIndex(of: "/") {
            firstComponent = String(authorityAndPath[..<slashIndex])
            rawPath = String(authorityAndPath[slashIndex...])
        } else {
            firstComponent = authorityAndPath
            rawPath = ""
        }

        if Self.looksLikeSchemelessAuthority(firstComponent) {
            let parsedAuthority = try Self.parseAuthority(firstComponent)
            guard !parsedAuthority.host.isEmpty else {
                throw DevURLInspectorError.invalidURL("Host cannot be empty.")
            }

            return DevParsedURL(
                scheme: "",
                user: parsedAuthority.user,
                password: parsedAuthority.password,
                host: parsedAuthority.host,
                port: parsedAuthority.port,
                path: decode(rawPath) ?? rawPath,
                queryItems: rawQuery.map { parseQueryString($0) } ?? [],
                fragment: decode(rawFragment) ?? rawFragment,
                isQueryOnly: false
            )
        }

        throw DevURLInspectorError.invalidURL("Input is not a recognized URL or query string.")
    }

    // MARK: - Building

    nonisolated func buildURL(
        from parsed: DevParsedURL,
        encodeSpaceAsPlusInQuery: Bool = false
    ) -> String {
        let encodedQuery = buildQueryString(
            from: parsed.queryItems,
            encodeSpaceAsPlus: encodeSpaceAsPlusInQuery
        )
        let encodedFragment = parsed.fragment.isEmpty
            ? ""
            : (parsed.fragment.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) ?? parsed.fragment)

        if parsed.isQueryOnly && parsed.scheme.isEmpty && parsed.host.isEmpty && parsed.path.isEmpty {
            var queryOnlyResult = encodedQuery
            if !encodedFragment.isEmpty {
                queryOnlyResult += "#\(encodedFragment)"
            }
            return queryOnlyResult
        }

        var result = ""

        let hasAuthority = !parsed.host.isEmpty || !parsed.user.isEmpty || !parsed.password.isEmpty || parsed.port != nil

        if !parsed.scheme.isEmpty {
            if !hasAuthority && !parsed.path.isEmpty && !parsed.path.hasPrefix("/") {
                result += "\(parsed.scheme):"
            } else {
                result += "\(parsed.scheme)://"
            }
        }

        if hasAuthority {
            if !parsed.user.isEmpty || !parsed.password.isEmpty {
                let encodedUser = parsed.user.addingPercentEncoding(withAllowedCharacters: Self.userInfoAllowed) ?? parsed.user
                result += encodedUser
                if !parsed.password.isEmpty {
                    let encodedPass = parsed.password.addingPercentEncoding(withAllowedCharacters: Self.userInfoAllowed) ?? parsed.password
                    result += ":\(encodedPass)"
                }
                result += "@"
            }

            result += parsed.host

            if let port = parsed.port {
                result += ":\(port)"
            }
        }

        if !parsed.path.isEmpty {
            let encodedPath = parsed.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? parsed.path
            if !parsed.host.isEmpty && !encodedPath.hasPrefix("/") {
                result += "/"
            }
            result += encodedPath
        }

        if !encodedQuery.isEmpty {
            result += "?\(encodedQuery)"
        }

        if !encodedFragment.isEmpty {
            result += "#\(encodedFragment)"
        }

        return result
    }

    // MARK: - Query String Helpers

    nonisolated func parseQueryString(_ rawQuery: String) -> [DevURLQueryItem] {
        let stripped = rawQuery.hasPrefix("?") ? String(rawQuery.dropFirst()) : rawQuery
        guard !stripped.isEmpty else { return [] }

        let segments = stripped.split(separator: "&", omittingEmptySubsequences: true)
        var items = [DevURLQueryItem]()
        items.reserveCapacity(segments.count)

        for segment in segments {
            let rawName: String
            let rawValue: String

            if let eqIndex = segment.firstIndex(of: "=") {
                rawName = String(segment[..<eqIndex])
                rawValue = String(segment[segment.index(after: eqIndex)...])
            } else {
                rawName = String(segment)
                rawValue = ""
            }

            let decodedName = decode(rawName, plusAsSpace: true)
                ?? rawName.replacingOccurrences(of: "+", with: " ")
            let decodedValue = decode(rawValue, plusAsSpace: true)
                ?? rawValue.replacingOccurrences(of: "+", with: " ")

            items.append(DevURLQueryItem(name: decodedName, value: decodedValue, isEnabled: true))
        }

        return items
    }

    nonisolated func buildQueryString(
        from items: [DevURLQueryItem],
        encodeSpaceAsPlus: Bool = false
    ) -> String {
        let enabledItems = items.filter { $0.isEnabled }
        guard !enabledItems.isEmpty else { return "" }

        var pairs = [String]()
        pairs.reserveCapacity(enabledItems.count)

        for item in enabledItems {
            if item.name.isEmpty && item.value.isEmpty {
                continue
            }

            let encodedName = Self.encodeQueryPart(item.name, encodeSpaceAsPlus: encodeSpaceAsPlus)
            let encodedValue = Self.encodeQueryPart(item.value, encodeSpaceAsPlus: encodeSpaceAsPlus)
            pairs.append("\(encodedName)=\(encodedValue)")
        }

        return pairs.joined(separator: "&")
    }

    // MARK: - Percent Coding

    nonisolated func encode(_ input: String, mode: URLCodingMode) -> String {
        switch mode {
        case .full:
            return input.addingPercentEncoding(withAllowedCharacters: Self.fullURLAllowed) ?? input
        case .component:
            return input.addingPercentEncoding(withAllowedCharacters: Self.rfc3986Unreserved) ?? input
        }
    }

    nonisolated func decode(_ input: String, plusAsSpace: Bool = false) -> String? {
        let source = plusAsSpace ? input.replacingOccurrences(of: "+", with: " ") : input
        return source.removingPercentEncoding
    }

    // MARK: - Private Helpers

    private struct ParsedAuthority: Sendable {
        let user: String
        let password: String
        let host: String
        let port: Int?
    }

    nonisolated private static func encodeQueryPart(_ value: String, encodeSpaceAsPlus: Bool) -> String {
        let encoded = value.addingPercentEncoding(withAllowedCharacters: queryComponentAllowed) ?? value
        if encodeSpaceAsPlus {
            return encoded.replacingOccurrences(of: "%20", with: "+")
        }
        return encoded
    }

    nonisolated private static func splitFragment(_ input: String) -> (String, String) {
        guard let hashIndex = input.firstIndex(of: "#") else {
            return (input, "")
        }
        return (
            String(input[..<hashIndex]),
            String(input[input.index(after: hashIndex)...])
        )
    }

    nonisolated private static func splitQuery(_ input: String) -> (String, String?) {
        guard let qIndex = input.firstIndex(of: "?") else {
            return (input, nil)
        }
        return (
            String(input[..<qIndex]),
            String(input[input.index(after: qIndex)...])
        )
    }

    nonisolated private static func isValidScheme(_ scheme: String) -> Bool {
        guard let first = scheme.unicodeScalars.first else { return false }
        let isFirstAlpha = (0x41...0x5A).contains(first.value) || (0x61...0x7A).contains(first.value)
        guard isFirstAlpha else { return false }

        for scalar in scheme.unicodeScalars.dropFirst() {
            let v = scalar.value
            let valid = (0x41...0x5A).contains(v)
                || (0x61...0x7A).contains(v)
                || (0x30...0x39).contains(v)
                || v == 0x2B || v == 0x2D || v == 0x2E // +, -, .
            if !valid {
                return false
            }
        }
        return true
    }

    nonisolated private static func looksLikeSchemelessHostPort(
        hostCandidate: String,
        afterColon: Substring
    ) -> Bool {
        let portEnd = afterColon.firstIndex(where: { $0 == "/" || $0 == "?" || $0 == "#" }) ?? afterColon.endIndex
        let portCandidate = afterColon[..<portEnd]
        guard !portCandidate.isEmpty,
              portCandidate.allSatisfy({ $0.isASCII && $0.isNumber }) else {
            return false
        }

        let loweredHost = hostCandidate.lowercased()
        if loweredHost == "localhost"
            || (hostCandidate.contains(".") && !hostCandidate.hasPrefix(".") && !hostCandidate.hasSuffix(".")) {
            return true
        }

        if numericOpaqueSchemes.contains(loweredHost) {
            return false
        }

        if let portValue = Int(portCandidate), (0...65535).contains(portValue) {
            return true
        }

        return false
    }

    nonisolated private static func looksLikeStandaloneQueryString(_ input: String) -> Bool {
        guard let eqIndex = input.firstIndex(of: "=") else {
            return false
        }
        let prefixBeforeEquals = input[..<eqIndex]
        if prefixBeforeEquals.contains("://")
            || prefixBeforeEquals.contains("?")
            || prefixBeforeEquals.contains("/")
            || prefixBeforeEquals.contains("#") {
            return false
        }
        return true
    }

    nonisolated private static func looksLikeSchemelessAuthority(_ candidate: String) -> Bool {
        guard !candidate.isEmpty,
              !candidate.contains(where: { $0.isWhitespace }) else {
            return false
        }

        let hostPort: String
        if let atIndex = candidate.lastIndex(of: "@") {
            hostPort = String(candidate[candidate.index(after: atIndex)...])
        } else {
            hostPort = candidate
        }

        guard !hostPort.isEmpty else { return false }

        // IPv6 literal host like [::1] or [::1]:8080
        if hostPort.hasPrefix("[") && hostPort.contains("]") {
            return true
        }

        // Check host:numericPort (e.g., localhost:3000, api:8080)
        if let colonIndex = hostPort.lastIndex(of: ":") {
            let hostPart = String(hostPort[..<colonIndex])
            let portPart = String(hostPort[hostPort.index(after: colonIndex)...])
            if !hostPart.isEmpty, !portPart.isEmpty, portPart.allSatisfy({ $0.isASCII && $0.isNumber }) {
                return true
            }
        }

        if hostPort.lowercased() == "localhost" {
            return true
        }

        // Standard hostname with dot (e.g., example.com, 127.0.0.1)
        if hostPort.contains("."),
           !hostPort.hasPrefix("."),
           !hostPort.hasSuffix(".") {
            return true
        }

        return false
    }

    nonisolated private static func parseAuthority(_ authority: String) throws -> ParsedAuthority {
        guard !authority.isEmpty else {
            return ParsedAuthority(user: "", password: "", host: "", port: nil)
        }

        let userInfo: String?
        let hostPort: String

        if let atIndex = authority.lastIndex(of: "@") {
            userInfo = String(authority[..<atIndex])
            hostPort = String(authority[authority.index(after: atIndex)...])
        } else {
            userInfo = nil
            hostPort = authority
        }

        var user = ""
        var password = ""
        if let userInfo {
            if let colonIndex = userInfo.firstIndex(of: ":") {
                let rawUser = String(userInfo[..<colonIndex])
                let rawPass = String(userInfo[userInfo.index(after: colonIndex)...])
                user = rawUser.removingPercentEncoding ?? rawUser
                password = rawPass.removingPercentEncoding ?? rawPass
            } else {
                user = userInfo.removingPercentEncoding ?? userInfo
            }
        }

        let host: String
        let port: Int?

        if hostPort.hasPrefix("[") {
            guard let closeBracket = hostPort.firstIndex(of: "]") else {
                throw DevURLInspectorError.invalidURL("Unclosed IPv6 host bracket.")
            }
            host = String(hostPort[...closeBracket])
            let remainder = hostPort[hostPort.index(after: closeBracket)...]
            if remainder.isEmpty {
                port = nil
            } else if remainder.hasPrefix(":") {
                let portStr = String(remainder.dropFirst())
                port = try parsePort(portStr)
            } else {
                throw DevURLInspectorError.invalidURL("Unexpected characters after IPv6 host.")
            }
        } else if let colonIndex = hostPort.lastIndex(of: ":") {
            host = String(hostPort[..<colonIndex])
            let portStr = String(hostPort[hostPort.index(after: colonIndex)...])
            port = try parsePort(portStr)
        } else {
            host = hostPort
            port = nil
        }

        if host.contains(where: { $0.isWhitespace }) {
            throw DevURLInspectorError.invalidURL("Host cannot contain whitespace.")
        }

        return ParsedAuthority(user: user, password: password, host: host, port: port)
    }

    nonisolated private static func parsePort(_ portString: String) throws -> Int? {
        if portString.isEmpty {
            return nil
        }
        guard portString.allSatisfy({ $0.isASCII && $0.isNumber }),
              let portValue = Int(portString),
              (0...65535).contains(portValue) else {
            throw DevURLInspectorError.invalidURL("Invalid port number '\(portString)'.")
        }
        return portValue
    }
}
