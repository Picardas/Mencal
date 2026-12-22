import Foundation

/// Extracts and validates video/audio meeting links from calendar event fields
/// using a strict scheme and host allowlist.
nonisolated enum MeetingLink {
    /// Upper bound on Unicode scalars scanned in untrusted location/notes fields.
    static let maxScanScalars = 16_384

    private static let allowedSchemes: Set<String> = [
        "https",
        "zoommtg",
        "facetime",
        "facetime-audio",
    ]

    private static let allowedSchemePrefixes = [
        "https://",
        "zoommtg://",
        "facetime://",
        "facetime-audio://",
    ]

    private static let nonMeetingSubdomains: Set<String> = [
        "support", "help", "docs", "blog", "developer", "status", "explore", "marketplace", "community",
    ]

    /// Returns the first valid allowlisted meeting URL, checking `url`, then `location`, then `notes`.
    static func extract(url: URL?, location: String?, notes: String?) -> URL? {
        if let url, let valid = validated(url) {
            return valid
        }
        if let location, let valid = extract(from: location) {
            return valid
        }
        if let notes, let valid = extract(from: notes) {
            return valid
        }
        return nil
    }

    /// Scans up to `maxScanScalars` Unicode scalars of `text` and returns the first valid allowlisted URL.
    static func extract(from text: String) -> URL? {
        let boundedEnd = text.unicodeScalars.prefix(maxScanScalars).endIndex
        let bounded = text[..<boundedEnd]
        guard bounded.range(of: "://", options: .caseInsensitive) != nil else { return nil }
        for rawToken in tokens(in: bounded) {
            let candidate = trimSurroundingDelimiters(rawToken)
            guard startsWithAllowedSchemePrefix(candidate),
                  let url = URL(string: String(candidate)),
                  let valid = validated(url)
            else { continue }
            return valid
        }
        return nil
    }

    /// Validates a single URL against the allowlist, rejecting unsafe schemes,
    /// userinfo spoofing, control/formatting characters, and untrusted or non-LDH hosts.
    static func validated(_ url: URL) -> URL? {
        let raw = url.absoluteString
        guard !raw.isEmpty,
              raw.unicodeScalars.count <= maxScanScalars,
              !containsUnsafeScalars(raw),
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = components.scheme?.lowercased(),
              allowedSchemes.contains(scheme)
        else { return nil }

        switch scheme {
        case "https":
            return validateHTTPS(url: url, components: components, raw: raw)
        case "zoommtg":
            return validateZoomClient(url: url, components: components, raw: raw)
        case "facetime", "facetime-audio":
            return validateFaceTime(url: url, components: components)
        default:
            return nil
        }
    }

    /// Short display label for recognized meeting providers (e.g. `"Google Meet"`, `"Zoom"`),
    /// or `nil` for unknown hosts.
    static func venueLabel(for url: URL) -> String? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = components.scheme?.lowercased()
        else { return nil }

        switch scheme {
        case "zoommtg":
            return "Zoom"
        case "facetime", "facetime-audio":
            return "FaceTime"
        case "https":
            guard let host = normalizedHost(from: components) else { return nil }
            if isZoomHost(host) {
                return "Zoom"
            }
            if host == "meet.google.com" {
                return "Google Meet"
            }
            if hostMatches(host, domain: "teams.microsoft.com")
                || hostMatches(host, domain: "teams.live.com")
                || hostMatches(host, domain: "teams.microsoft.us") {
                return "Teams"
            }
            if hostMatches(host, domain: "webex.com"), !hasExcludedSubdomain(host, root: "webex.com") {
                return "Webex"
            }
            if host == "facetime.apple.com" {
                return "FaceTime"
            }
            if host == "call.whatsapp.com",
               isAllowedWhatsAppPath(path: components.path, percentEncodedPath: components.percentEncodedPath) {
                return "WhatsApp"
            }
            if (host == "discord.com" && isAllowedDiscordPath(percentEncodedPath: components.percentEncodedPath))
                || (host == "discord.gg" && isAllowedDiscordGGPath(percentEncodedPath: components.percentEncodedPath)) {
                return "Discord"
            }
            return nil
        default:
            return nil
        }
    }

    private static func validateHTTPS(url: URL, components: URLComponents, raw: String) -> URL? {
        guard !hasUserInfo(components: components, raw: raw),
              components.port == nil || components.port == 443,
              let host = normalizedHost(from: components),
              isAllowedHTTPSHost(host, path: components.path, percentEncodedPath: components.percentEncodedPath)
        else { return nil }
        return url
    }

    private static func validateZoomClient(url: URL, components: URLComponents, raw: String) -> URL? {
        guard !hasUserInfo(components: components, raw: raw),
              components.port == nil,
              let host = normalizedHost(from: components),
              isZoomHost(host)
        else { return nil }
        let pathBody = components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let hasQuery = !(components.query ?? "").isEmpty
        guard (pathBody.isEmpty && hasQuery) || pathBody == "join" else { return nil }
        return url
    }

    /// Accepts a FaceTime link only when it names one phone number or email address, with no
    /// password, port, path, query, or fragment. Uses the percent-encoded parts so an escape never
    /// passes as a target character.
    private static func validateFaceTime(url: URL, components: URLComponents) -> URL? {
        guard components.percentEncodedPassword == nil,
              components.port == nil,
              components.percentEncodedQuery == nil,
              components.percentEncodedFragment == nil
        else { return nil }
        let target: String
        if let host = components.percentEncodedHost {
            // `facetime://+15551234567` or `facetime://alice@example.com`
            let path = components.percentEncodedPath
            guard path.isEmpty || path == "/" else { return nil }
            target = components.percentEncodedUser.map { "\($0)@\(host)" } ?? host
        } else {
            // `facetime:+15551234567`, as an event's URL may carry it
            guard components.percentEncodedUser == nil else { return nil }
            target = components.percentEncodedPath
        }
        return isPhoneTarget(target) || isEmailTarget(target) ? url : nil
    }

    /// Digits a FaceTime phone number may have: E.164's maximum of 15, and at least 7, so emergency,
    /// short, and service codes (`911`, `112`, `*#67`) never get a Join button.
    static let faceTimeDigitRange = 7...15

    /// An optional leading `+`, then ASCII digit groups joined by single hyphens.
    private static func isPhoneTarget(_ target: String) -> Bool {
        let body = target.hasPrefix("+") ? target.dropFirst() : Substring(target)
        let groups = body.split(separator: "-", omittingEmptySubsequences: false)
        guard groups.allSatisfy({ group in
            !group.isEmpty && group.utf8.allSatisfy { (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }
        }) else { return false }
        return faceTimeDigitRange.contains(groups.reduce(0) { $0 + $1.utf8.count })
    }

    /// One `@` between an ASCII local part (letters, digits, `.`, `_`, `+`, `-`) and a dotted LDH domain.
    private static func isEmailTarget(_ target: String) -> Bool {
        let parts = target.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2,
              (1...64).contains(parts[0].utf8.count),
              parts[0].utf8.allSatisfy({ byte in
                  (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte)
                      || (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(byte)
                      || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte)
                      || ".-_+".utf8.contains(byte)
              })
        else { return false }
        let domain = parts[1].lowercased()
        return domain.contains(".") && isLDHHost(domain)
    }

    private static func hasUserInfo(components: URLComponents, raw: String) -> Bool {
        if components.user != nil
            || components.password != nil
            || components.percentEncodedUser != nil
            || components.percentEncodedPassword != nil {
            return true
        }
        // Reject `@` anywhere in the authority segment (between `://` and `/`, `?`, or `#`).
        if let schemeRange = raw.range(of: "://") {
            let afterScheme = raw[schemeRange.upperBound...]
            let authorityEnd = afterScheme.firstIndex(where: { $0 == "/" || $0 == "?" || $0 == "#" }) ?? afterScheme.endIndex
            let authority = afterScheme[..<authorityEnd]
            if authority.contains("@") || authority.contains("\\") {
                return true
            }
        }
        return false
    }

    /// The host in its IDNA ASCII form (`encodedHost`), lowercased, or `nil` unless it is letters,
    /// digits, and hyphens only. Matching the decoded `host` would let percent-escaped delimiters
    /// through, e.g. `evil.com%2F.zoom.us` decodes to `evil.com/.zoom.us`.
    private static func normalizedHost(from components: URLComponents) -> String? {
        guard let host = components.encodedHost?.lowercased(), isLDHHost(host) else { return nil }
        return host
    }

    /// Whether `host` is a lowercase ASCII letter-digit-hyphen name: at most 253 bytes, with labels
    /// of 1–63 bytes that neither start nor end with `-`. Rejects percent escapes, `_`, empty labels,
    /// and trailing dots.
    private static func isLDHHost(_ host: String) -> Bool {
        guard !host.isEmpty, host.utf8.count <= 253 else { return false }
        return host.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { label in
            (1...63).contains(label.utf8.count)
                && label.first != "-"
                && label.last != "-"
                && label.utf8.allSatisfy { byte in
                    (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte)
                        || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte)
                        || byte == UInt8(ascii: "-")
                }
        }
    }

    private static func isAllowedHTTPSHost(_ host: String, path: String, percentEncodedPath: String) -> Bool {
        let pathBody = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !pathBody.isEmpty else { return false }

        if isZoomHost(host) {
            return true
        }
        if host == "meet.google.com" {
            return true
        }
        if hostMatches(host, domain: "teams.microsoft.com")
            || hostMatches(host, domain: "teams.live.com")
            || hostMatches(host, domain: "teams.microsoft.us") {
            return true
        }
        if hostMatches(host, domain: "webex.com"), !hasExcludedSubdomain(host, root: "webex.com") {
            return true
        }
        if host == "facetime.apple.com" {
            guard percentEncodedPath == "/join" || percentEncodedPath.hasPrefix("/join/") else { return false }
            return !hasDotSegments(percentEncodedPath)
        }
        if host == "call.whatsapp.com" {
            return isAllowedWhatsAppPath(path: path, percentEncodedPath: percentEncodedPath)
        }
        if host == "discord.com" {
            return isAllowedDiscordPath(percentEncodedPath: percentEncodedPath)
        }
        if host == "discord.gg" {
            return isAllowedDiscordGGPath(percentEncodedPath: percentEncodedPath)
        }
        return false
    }

    private static func isAllowedWhatsAppPath(path: String, percentEncodedPath: String) -> Bool {
        !path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).isEmpty && !hasDotSegments(percentEncodedPath)
    }

    private static func pathSegments(_ percentEncodedPath: String) -> [Substring]? {
        guard !hasDotSegments(percentEncodedPath),
              percentEncodedPath.hasPrefix("/")
        else { return nil }
        var body = percentEncodedPath.dropFirst()
        if body.hasSuffix("/") {
            body = body.dropLast()
        }
        guard !body.isEmpty else { return nil }
        let segments = body.split(separator: "/", omittingEmptySubsequences: false)
        guard segments.allSatisfy({ !$0.isEmpty }) else { return nil }
        return segments
    }

    private static func isDiscordSnowflake(_ segment: Substring) -> Bool {
        (1...30).contains(segment.utf8.count)
            && segment.utf8.allSatisfy { (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }
    }

    private static func isDiscordInviteCode(_ segment: Substring) -> Bool {
        (1...64).contains(segment.utf8.count)
            && segment.utf8.allSatisfy { byte in
                (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte)
                    || (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(byte)
                    || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte)
                    || byte == UInt8(ascii: "-")
                    || byte == UInt8(ascii: "_")
            }
    }

    private static func isAllowedDiscordPath(percentEncodedPath: String) -> Bool {
        guard let segments = pathSegments(percentEncodedPath) else { return false }
        switch segments[0] {
        case "events":
            return (segments.count == 3 || segments.count == 4)
                && segments[1...].allSatisfy(isDiscordSnowflake)
        case "channels":
            return segments.count == 3
                && isDiscordSnowflake(segments[1])
                && isDiscordSnowflake(segments[2])
        case "invite":
            return segments.count == 2
                && isDiscordInviteCode(segments[1])
        default:
            return false
        }
    }

    private static func isAllowedDiscordGGPath(percentEncodedPath: String) -> Bool {
        guard let segments = pathSegments(percentEncodedPath) else { return false }
        return segments.count == 1 && isDiscordInviteCode(segments[0])
    }

    private static func hasDotSegments(_ percentEncodedPath: String) -> Bool {
        percentEncodedPath.split(separator: "/").contains { segment in
            let decoded = segment.removingPercentEncoding ?? String(segment)
            return decoded == "." || decoded == ".."
        }
    }

    private static func isZoomHost(_ host: String) -> Bool {
        for domain in ["zoom.us", "zoom.com", "zoomgov.com"] {
            if hostMatches(host, domain: domain), !hasExcludedSubdomain(host, root: domain) {
                return true
            }
        }
        return false
    }

    private static func hostMatches(_ host: String, domain: String) -> Bool {
        host == domain || host.hasSuffix("." + domain)
    }

    private static func hasExcludedSubdomain(_ host: String, root: String) -> Bool {
        guard host.count > root.count + 1 else { return false }
        let prefix = host.dropLast(root.count + 1)
        return prefix.split(separator: ".").contains { nonMeetingSubdomains.contains(String($0)) }
    }

    private static func containsUnsafeScalars(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            switch scalar.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator, .spaceSeparator:
                return true
            default:
                return scalar.properties.isWhitespace
            }
        }
    }

    private static func tokens(in text: Substring) -> [Substring] {
        text.split { char in
            char.isWhitespace || char == "\"" || char == "'" || char == "<" || char == ">"
        }
    }

    private static func startsWithAllowedSchemePrefix(_ candidate: Substring) -> Bool {
        allowedSchemePrefixes.contains { hasASCIIPrefix(candidate, lowercasePrefix: $0) }
    }

    static func hasASCIIPrefix(_ candidate: Substring, lowercasePrefix prefix: String) -> Bool {
        var bytes = candidate.utf8.makeIterator()
        for expected in prefix.utf8 {
            guard let byte = bytes.next() else { return false }
            let lower = (byte >= UInt8(ascii: "A") && byte <= UInt8(ascii: "Z")) ? (byte | 0x20) : byte
            if lower != expected { return false }
        }
        return true
    }

    private static func trimSurroundingDelimiters(_ token: Substring) -> Substring {
        var result = token
        while let first = result.first, first == "(" || first == "[" {
            result = result.dropFirst()
        }
        while let last = result.last {
            switch last {
            case ".", ",", ";", "!", "?", ":":
                result = result.dropLast()
            case ")" where result.count(where: { $0 == ")" }) > result.count(where: { $0 == "(" }):
                result = result.dropLast()
            case "]" where result.count(where: { $0 == "]" }) > result.count(where: { $0 == "[" }):
                result = result.dropLast()
            default:
                return result
            }
        }
        return result
    }
}
