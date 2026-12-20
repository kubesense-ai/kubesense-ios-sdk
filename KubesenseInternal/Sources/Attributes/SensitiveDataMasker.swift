/*
 * Unless explicitly stated otherwise all files in this repository are licensed under the Apache License Version 2.0.
 * This product includes software developed at Datadog (https://www.datadoghq.com/).
 * Kubesense addition to the fork of dd-sdk-ios, see docs/UPSTREAM_SYNC.md.
 */

import Foundation

/// Masks sensitive values (email addresses, payment card numbers, ...) found in free text.
///
/// This is the engine behind `Kubesense.Configuration.sensitiveDataMasking`. It is built once, when the SDK
/// is initialized, and shared by RUM, Logs and Session Replay through `KubesenseCoreProtocol.sensitiveDataMasker`.
/// It behaves like the Kubesense browser SDK's masker (`sensitiveDataMasking.ts`): same detectors, same rule
/// order, same tokens.
///
/// Every detector only matches formatted values, or values that pass a checksum, to keep false positives low.
/// The regular expressions are the browser's, rewritten for ICU: `\d` is spelled `[0-9]` and `\b` is spelled
/// as ASCII look-arounds, because ICU makes both Unicode-aware while JavaScript keeps them ASCII-only.
///
/// The masker is immutable and thread-safe (`NSRegularExpression` is documented as thread-safe).
public final class SensitiveDataMasker: @unchecked Sendable {
    /// Which built-in detectors run.
    public enum Detectors: Equatable, Sendable {
        /// The option is not set: `defaultDetectorNames` run.
        case defaults
        /// Every built-in detector runs.
        case all
        /// The named detectors run, in the fixed rule order. Unknown names are ignored with a warning.
        case named([String])
    }

    /// A custom masking rule, set in application code only.
    public enum Pattern {
        /// Every match of the expression is masked.
        case regex(NSRegularExpression)
        /// Every case-insensitive occurrence of this exact text is masked.
        case text(String)
    }

    /// The built-in detector names, in the order their rules run. They are wire values (the dashboard writes
    /// them in the remote configuration), shared by every Kubesense SDK.
    public static let detectorNames: [String] = [
        "email", "credit-card", "in-aadhaar", "us-ssn", "iban", "in-pan", "ip-address", "phone",
    ]

    /// The detectors that run when the option does not name any: `email` and `credit-card`.
    public static let defaultDetectorNames: [String] = ["email", "credit-card"]

    /// The token `redact` writes in place of a custom pattern's match.
    static let customPatternToken = "[REDACTED]"

    /// Compiles the masking option.
    ///
    /// - Returns: `nil` when no rule is left (`detectors: []` and no usable pattern), so callers skip masking
    ///   entirely.
    public static func make(detectors: Detectors, patterns: [Pattern]) -> SensitiveDataMasker? {
        let rules = customRules(from: patterns) + builtInRules(for: detectors)
        return rules.isEmpty ? nil : SensitiveDataMasker(rules: rules)
    }

    /// Adds the detectors of the remote configuration to the application's, following the cross-SDK merge
    /// rules: remote settings can only add protection.
    ///
    /// - Parameters:
    ///   - local: The detectors set in application code.
    ///   - remote: The `rum.sensitiveDataMasking.detectors` list of the remote document, if any.
    /// - Returns: The detectors to run.
    public static func merge(local: Detectors, remote: [String]?) -> Detectors {
        let remoteDetectors = (remote ?? []).filter { detectorNames.contains($0) }
        guard !remoteDetectors.isEmpty else {
            return local
        }
        switch local {
        case .all:
            return .all
        case .defaults:
            return .named(union(defaultDetectorNames, remoteDetectors))
        case .named(let names):
            return .named(union(names, remoteDetectors))
        }
    }

    private let rules: [Rule]

    private init(rules: [Rule]) {
        self.rules = rules
    }

    /// Replaces each sensitive value with a `[REDACTED:<detector>]` token (`[REDACTED]` for custom patterns).
    /// Used for RUM event fields and log fields.
    public func redact(_ text: String) -> String {
        apply(to: text) { _, rule in rule.token }
    }

    /// Replaces every non-whitespace character of each sensitive value with `x`, keeping whitespace so the
    /// replayed screen keeps its layout. Used for Session Replay text.
    ///
    /// Counts like the browser SDK (`text.replace(/\S/g, 'x')`): one `x` per UTF-16 code unit, so a character
    /// outside the Basic Multilingual Plane (most emoji) becomes `xx`, and only JavaScript's `\s` characters
    /// count as whitespace.
    public func censor(_ text: String) -> String {
        apply(to: text) { match, _ in
            var censored = String.UnicodeScalarView()
            for unit in match.utf16 {
                if Self.isJavaScriptWhitespace(unit), let scalar = Unicode.Scalar(unit) {
                    censored.append(scalar)
                } else {
                    censored.append("x")
                }
            }
            return String(censored)
        }
    }

    /// The characters JavaScript's `\s` matches: ECMAScript's WhiteSpace and LineTerminator code points.
    private static func isJavaScriptWhitespace(_ unit: UTF16.CodeUnit) -> Bool {
        switch unit {
        case 0x0009...0x000D, 0x0020, 0x00A0, 0x1680, 0x2000...0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000, 0xFEFF:
            return true
        default:
            return false
        }
    }

    // MARK: - Rule application

    private func apply(to text: String, replacement: (Substring, Rule) -> String) -> String {
        guard !text.isEmpty else {
            return text
        }

        var result = text
        var content = ContentFlags(result)

        for rule in rules {
            guard content.satisfies(rule.requirement) else {
                continue
            }

            let source = result as NSString
            let matches = rule.regex.matches(in: result, options: [], range: NSRange(location: 0, length: source.length))
            guard !matches.isEmpty else {
                continue
            }

            var replaced = ""
            var cursor = 0
            var changed = false
            for match in matches {
                let range = match.range
                guard range.location != NSNotFound, range.length > 0,
                      let swiftRange = Range(range, in: result) else {
                    continue
                }
                let matched = result[swiftRange]
                if let isMatch = rule.isMatch, !isMatch(matched) {
                    continue
                }
                replaced += source.substring(with: NSRange(location: cursor, length: range.location - cursor))
                replaced += replacement(matched, rule)
                cursor = range.location + range.length
                changed = true
            }

            if changed {
                replaced += source.substring(from: cursor)
                result = replaced
                // The replacement may have removed every digit, `@` or capital letter.
                content = ContentFlags(result)
            }
        }

        return result
    }

    // MARK: - Rules

    /// What a text must contain for a built-in rule to possibly match, so most text is skipped quickly.
    enum Requirement {
        case none
        case digit
        case at
        case upper
    }

    final class Rule: @unchecked Sendable {
        let regex: NSRegularExpression
        let token: String
        let isMatch: ((Substring) -> Bool)?
        let requirement: Requirement

        init(regex: NSRegularExpression, token: String, isMatch: ((Substring) -> Bool)? = nil, requirement: Requirement = .none) {
            self.regex = regex
            self.token = token
            self.isMatch = isMatch
            self.requirement = requirement
        }
    }

    private struct ContentFlags {
        let hasDigit: Bool
        let hasAt: Bool
        let hasUpper: Bool

        init(_ text: String) {
            var hasDigit = false
            var hasUpper = false
            for byte in text.utf8 {
                if byte >= 0x30 && byte <= 0x39 {
                    hasDigit = true
                } else if byte >= 0x41 && byte <= 0x5A {
                    hasUpper = true
                }
                if hasDigit && hasUpper {
                    break
                }
            }
            self.hasDigit = hasDigit
            self.hasUpper = hasUpper
            self.hasAt = text.contains("@") || text.contains("%40")
        }

        func satisfies(_ requirement: Requirement) -> Bool {
            switch requirement {
            case .none: return true
            case .digit: return hasDigit
            case .at: return hasAt
            case .upper: return hasUpper
            }
        }
    }

    /// ASCII word boundaries, as JavaScript's `\b` sees them: `(?<!w)` before a word character, `(?!w)` after one.
    private static let wordStart = "(?<![A-Za-z0-9_])"
    private static let wordEnd = "(?![A-Za-z0-9_])"

    /// The built-in rules, keyed by detector name. All quantifiers are bounded: these run on every recorded text.
    private static func builtInRule(named name: String) -> Rule? {
        let token = "[REDACTED:\(name)]"
        let s = wordStart
        let e = wordEnd
        switch name {
        case "email":
            // The browser's expression is case-insensitive; the letter ranges are spelled out instead, because
            // ICU folds non-ASCII letters (`ſ`, the Kelvin sign) onto `[a-z]` where JavaScript does not.
            // The lookahead after `@` skips image density suffixes (`logo@2x.png`, `icon@1.5x.webp`), which
            // otherwise read as an address whose domain is `2x` and whose top-level domain is the file extension.
            return rule(
                "[A-Za-z0-9._%+-]{1,64}(?:@|%40)"
                    + "(?![0-9]{1,3}(?:\\.[0-9]{1,3})?[xX]\\.[A-Za-z]{2,24}(?![A-Za-z0-9-]|\\.[A-Za-z0-9]))"
                    + "(?:[A-Za-z0-9-]{1,63}\\.){1,8}[A-Za-z]{2,24}(?![A-Za-z0-9-])",
                token: token,
                requirement: .at
            )
        case "credit-card":
            // Either 13 to 19 digits grouped by 4 with one consistent separator (or none), or the Amex 4-6-5
            // grouping. A free-form run would read a card followed by other digits as one longer number.
            return rule(
                "\(s)[2-6][0-9]{3}([ -]?)[0-9]{4}\\1[0-9]{4}\\1[0-9]{1,7}\(e)|\(s)3[0-9]{3}([ -]?)[0-9]{6}\\2[0-9]{5}\(e)",
                token: token,
                isMatch: { match in
                    let digits = onlyDigits(match)
                    return digits.count >= 13 && digits.count <= 19 && isValidLuhn(digits)
                },
                requirement: .digit
            )
        case "in-aadhaar":
            return rule(
                "\(s)[2-9][0-9]{3}([ -]?)[0-9]{4}\\1[0-9]{4}\(e)",
                token: token,
                isMatch: { isValidVerhoeff(onlyDigits($0)) },
                requirement: .digit
            )
        case "us-ssn":
            return rule(
                "\(s)(?!000|666|9[0-9][0-9])[0-9]{3}-(?!00)[0-9]{2}-(?!0000)[0-9]{4}\(e)",
                token: token,
                requirement: .digit
            )
        case "iban":
            return rule(
                "\(s)[A-Z]{2}[0-9]{2}(?: ?[A-Z0-9]{4}){2,7}(?: ?[A-Z0-9]{1,3})?\(e)",
                token: token,
                isMatch: isValidIban,
                requirement: .digit
            )
        case "in-pan":
            return rule(
                "\(s)[A-Z]{3}[ABCFGHJLPT][A-Z][0-9]{4}[A-Z]\(e)",
                token: token,
                requirement: .upper
            )
        case "ip-address":
            let octet = "(?:25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])"
            return rule(
                "\(s)(?:\(octet)\\.){3}\(octet)\(e)",
                token: token,
                requirement: .digit
            )
        case "phone":
            return rule(
                "\\+[0-9]{1,3}(?:[ .-]?\\(?[0-9]{1,5}\\)?){1,6}|\\(?\(s)[0-9]{3}\\)?[ .-][0-9]{3}[ .-][0-9]{4}\(e)",
                token: token,
                isMatch: { match in
                    let digitCount = onlyDigits(match).count
                    return match.first == "+" ? (8...15).contains(digitCount) : digitCount == 10
                },
                requirement: .digit
            )
        default:
            return nil
        }
    }

    private static func rule(
        _ pattern: String,
        token: String,
        isMatch: ((Substring) -> Bool)? = nil,
        requirement: Requirement
    ) -> Rule? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
            // Not reachable: the built-in expressions are constants covered by unit tests.
            return nil
        }
        return Rule(regex: regex, token: token, isMatch: isMatch, requirement: requirement)
    }

    private static func builtInRules(for detectors: Detectors) -> [Rule] {
        let names: [String]
        switch detectors {
        case .defaults:
            names = defaultDetectorNames
        case .all:
            names = detectorNames
        case .named(let selected):
            for name in selected where !detectorNames.contains(name) {
                KS.logger.warn(
                    "sensitiveDataMasking.detectors: unknown detector \"\(name)\", expected one of \(detectorNames.joined(separator: ", "))"
                )
            }
            names = detectorNames.filter { selected.contains($0) }
        }
        return names.compactMap(builtInRule(named:))
    }

    private static func customRules(from patterns: [Pattern]) -> [Rule] {
        var rules: [Rule] = []
        for (index, pattern) in patterns.enumerated() {
            switch pattern {
            case .regex(let regex) where !regex.pattern.isEmpty:
                rules.append(Rule(regex: regex, token: customPatternToken))
            case .text(let text) where !text.isEmpty:
                let escaped = NSRegularExpression.escapedPattern(for: text)
                if let regex = try? NSRegularExpression(pattern: escaped, options: [.caseInsensitive]) {
                    rules.append(Rule(regex: regex, token: customPatternToken))
                }
            default:
                KS.logger.warn("sensitiveDataMasking.patterns[\(index)] should be a regular expression or a non-empty string")
            }
        }
        return rules
    }

    private static func union(_ first: [String], _ second: [String]) -> [String] {
        var seen = Set<String>()
        return (first + second).filter { seen.insert($0).inserted }
    }

    // MARK: - Checksums (ported from the browser SDK)

    private static func onlyDigits(_ text: Substring) -> [UInt8] {
        text.utf8.compactMap { $0 >= 0x30 && $0 <= 0x39 ? $0 - 0x30 : nil }
    }

    private static func isValidLuhn(_ digits: [UInt8]) -> Bool {
        var sum = 0
        var double = false
        for digit in digits.reversed() {
            var value = Int(digit)
            if double {
                value *= 2
                if value > 9 {
                    value -= 9
                }
            }
            sum += value
            double.toggle()
        }
        return sum % 10 == 0
    }

    private static func isValidIban(_ match: Substring) -> Bool {
        let iban = Array(match.utf8.filter { $0 != 0x20 })
        guard iban.count >= 15 && iban.count <= 34 else {
            return false
        }
        // Move the country code and check digits to the end, turn letters into numbers (A=10 … Z=35) and
        // check that the result is 1 modulo 97, computing the remainder piecewise to stay in range.
        let rearranged = iban[4...] + iban[..<4]
        var remainder = 0
        for code in rearranged {
            let value = code >= 65 ? Int(code) - 55 : Int(code) - 48
            remainder = (value > 9 ? remainder * 100 + value : remainder * 10 + value) % 97
        }
        return remainder == 1
    }

    private static let verhoeffMultiplication: [[Int]] = [
        [0, 1, 2, 3, 4, 5, 6, 7, 8, 9],
        [1, 2, 3, 4, 0, 6, 7, 8, 9, 5],
        [2, 3, 4, 0, 1, 7, 8, 9, 5, 6],
        [3, 4, 0, 1, 2, 8, 9, 5, 6, 7],
        [4, 0, 1, 2, 3, 9, 5, 6, 7, 8],
        [5, 9, 8, 7, 6, 0, 4, 3, 2, 1],
        [6, 5, 9, 8, 7, 1, 0, 4, 3, 2],
        [7, 6, 5, 9, 8, 2, 1, 0, 4, 3],
        [8, 7, 6, 5, 9, 3, 2, 1, 0, 4],
        [9, 8, 7, 6, 5, 4, 3, 2, 1, 0],
    ]

    private static let verhoeffPermutation: [[Int]] = [
        [0, 1, 2, 3, 4, 5, 6, 7, 8, 9],
        [1, 5, 7, 6, 2, 8, 3, 0, 9, 4],
        [5, 8, 0, 3, 7, 9, 6, 1, 4, 2],
        [8, 9, 1, 6, 0, 4, 3, 5, 2, 7],
        [9, 4, 5, 3, 1, 2, 6, 8, 7, 0],
        [4, 2, 8, 6, 5, 7, 3, 9, 0, 1],
        [2, 7, 9, 3, 8, 0, 6, 4, 1, 5],
        [7, 0, 4, 6, 9, 1, 3, 2, 5, 8],
    ]

    private static func isValidVerhoeff(_ digits: [UInt8]) -> Bool {
        var checksum = 0
        for (index, digit) in digits.reversed().enumerated() {
            checksum = verhoeffMultiplication[checksum][verhoeffPermutation[index % 8][Int(digit)]]
        }
        return checksum == 0
    }
}
