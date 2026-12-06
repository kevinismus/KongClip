import Foundation

/// High-confidence detector for API keys, tokens, private keys, and credentials with passwords.
/// Designed to avoid false positives on ordinary prose, URLs, and everyday code snippets.
public enum SecretDetector {
    private struct Pattern: Sendable {
        let name: String
        let regex: NSRegularExpression
        let isDatabaseURL: Bool
    }

    private static let placeholderPasswords: Set<String> = [
        "password", "changeme", "example", "your_password", "your-password",
        "postgres", "root", "admin", "secret", "test", "dev", "local", "<password>"
    ]

    private static let patterns: [Pattern] = {
        let specs: [(String, String, Bool)] = [
            ("Private Key", #"-----BEGIN (?:RSA |EC |DSA |OPENSSH |PGP |ENCRYPTED )?PRIVATE KEY-----"#, false),
            ("AWS Access Key", #"\b(?:AKIA|ASIA)[0-9A-Z]{16}\b"#, false),
            ("GitHub Token", #"\b(?:ghp|gho|ghu|ghs)_[A-Za-z0-9]{36}\b"#, false),
            ("GitHub Fine-Grained Token", #"\bgithub_pat_[A-Za-z0-9_]{22,}\b"#, false),
            ("Anthropic API Key", #"\bsk-ant-[A-Za-z0-9_-]{20,}\b"#, false),
            ("OpenAI API Key", #"\bsk-(?:proj-|svcacct-)?[A-Za-z0-9_-]{32,}\b"#, false),
            ("Stripe Secret Key", #"\b(?:sk|rk)_live_[A-Za-z0-9]{20,}\b"#, false),
            ("Slack Token", #"\bxox[baprs]-[0-9A-Za-z-]{16,}\b"#, false),
            ("Google API Key", #"\bAIza[0-9A-Za-z_-]{35,}\b"#, false),
            ("npm Token", #"\bnpm_[A-Za-z0-9]{36}\b"#, false),
            ("PyPI Token", #"\bpypi-[A-Za-z0-9_-]{50,}\b"#, false),
            ("HuggingFace Token", #"\bhf_[A-Za-z0-9]{30,}\b"#, false),
            ("Database Credentials URL", #"\b(?:postgres|postgresql|mysql|mongodb(?:\+srv)?|redis)://[^:\s/@]+:[^@\s/]{8,}@[^\s/]+"#, true)
        ]
        return specs.compactMap { name, raw, isDB in
            guard let regex = try? NSRegularExpression(pattern: raw) else { return nil }
            return Pattern(name: name, regex: regex, isDatabaseURL: isDB)
        }
    }()

    public static func containsSecret(_ text: String) -> Bool {
        secretKind(in: text) != nil
    }

    public static func secretKind(in text: String) -> String? {
        guard !text.isEmpty else { return nil }
        let range = NSRange(location: 0, length: (text as NSString).length)
        for pattern in patterns {
            if !pattern.isDatabaseURL {
                if pattern.regex.firstMatch(in: text, options: [], range: range) != nil {
                    return pattern.name
                }
                continue
            }
            var foundRealDBSecret = false
            pattern.regex.enumerateMatches(in: text, options: [], range: range) { match, _, stop in
                guard let match, let swiftRange = Range(match.range, in: text) else { return }
                if !isPlaceholderDatabaseURL(String(text[swiftRange])) {
                    foundRealDBSecret = true
                    stop.pointee = true
                }
            }
            if foundRealDBSecret {
                return pattern.name
            }
        }
        return nil
    }

    private static func isPlaceholderDatabaseURL(_ rawURL: String) -> Bool {
        if let password = URLComponents(string: rawURL)?.password?.lowercased() {
            return placeholderPasswords.contains(password)
        }
        return false
    }
}
