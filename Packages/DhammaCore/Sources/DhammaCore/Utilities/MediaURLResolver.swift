import Foundation

public enum MediaURLResolver {
    public static let allowedHosts: Set<String> = [
        "dhammadownload.com",
        "www.dhammadownload.com",
        "www.abhidhammafoundation.org",
    ]

    /// Validates, upgrades HTTP to HTTPS, strips fragments, and rejects ports/credentials or unapproved hosts.
    public static func validatedHTTPSURL(from raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let parsedComponents: URLComponents
        if let direct = URLComponents(string: trimmed) {
            parsedComponents = direct
        } else if let encoded = encodeRawURLString(trimmed),
                  let fallback = URLComponents(string: encoded) {
            parsedComponents = fallback
        } else {
            return nil
        }

        guard let scheme = parsedComponents.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return nil
        }
        guard let host = parsedComponents.host?.lowercased(),
              allowedHosts.contains(host) else {
            return nil
        }
        guard parsedComponents.port == nil,
              parsedComponents.user == nil,
              parsedComponents.password == nil else {
            return nil
        }

        var normalized = parsedComponents
        normalized.scheme = "https"
        normalized.host = host
        normalized.fragment = nil
        return normalized.url
    }

    /// Produces ordered HTTPS candidates, adding `www.` / apex fallback for `dhammadownload.com`.
    public static func candidates(from raw: String) -> [URL] {
        guard let validated = validatedHTTPSURL(from: raw),
              var components = URLComponents(url: validated, resolvingAgainstBaseURL: false),
              let host = components.host?.lowercased() else {
            return []
        }

        if host == "dhammadownload.com" || host == "www.dhammadownload.com" {
            let preferredHosts = ["www.dhammadownload.com", "dhammadownload.com"]
            return preferredHosts.compactMap { candidateHost in
                components.host = candidateHost
                return components.url
            }
        }
        return [validated]
    }

    private static func encodeRawURLString(_ raw: String) -> String? {
        // Encode unescaped spaces and non-ASCII characters while preserving URL structure and existing % escapes.
        var allowed = CharacterSet.urlFragmentAllowed
        allowed.insert(charactersIn: "%#?:@!$&'()*+,;=/[]")
        return raw.addingPercentEncoding(withAllowedCharacters: allowed)
    }
}
