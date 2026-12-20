/*
 * Unless explicitly stated otherwise all files in this repository are licensed under the Apache License Version 2.0.
 * This product includes software developed at Datadog (https://www.datadoghq.com/).
 * Kubesense addition to the fork of dd-sdk-ios, see docs/UPSTREAM_SYNC.md.
 */

import Foundation
import TestUtilities
import Testing
import KubesenseInternal

/// One case of the cross-SDK vectors (`SensitiveDataMaskingVectors.swift`).
struct SensitiveDataMaskingVector: CustomTestStringConvertible, Sendable {
    let name: String
    let detectors: SensitiveDataMasker.Detectors
    let patternOrder: [(isRegex: Bool, value: String)]
    let input: String
    let redacted: String
    let censored: String

    var testDescription: String { name }

    func makeMasker() throws -> SensitiveDataMasker? {
        let patterns: [SensitiveDataMasker.Pattern] = try patternOrder.map { pattern in
            pattern.isRegex ? .regex(try NSRegularExpression(pattern: pattern.value)) : .text(pattern.value)
        }
        return SensitiveDataMasker.make(detectors: detectors, patterns: patterns)
    }

    static func load() -> [SensitiveDataMaskingVector] {
        guard let cases = try? JSONSerialization.jsonObject(with: Data(sensitiveDataMaskingVectorsJSON.utf8)) as? [[String: Any]] else {
            return []
        }
        return cases.map { item in
            let options = item["options"] as? [String: Any]
            let detectors: SensitiveDataMasker.Detectors
            switch options?["detectors"] {
            case let names as [String]: detectors = .named(names)
            case let value as String where value == "all": detectors = .all
            default: detectors = .defaults
            }
            let patterns = (options?["patterns"] as? [[String: String]] ?? []).compactMap { entry -> (Bool, String)? in
                if let regex = entry["regex"] { return (true, regex) }
                if let text = entry["text"] { return (false, text) }
                return nil
            }
            return SensitiveDataMaskingVector(
                name: item["name"] as? String ?? "",
                detectors: detectors,
                patternOrder: patterns.map { (isRegex: $0.0, value: $0.1) },
                input: item["input"] as? String ?? "",
                redacted: item["redacted"] as? String ?? "",
                censored: item["censored"] as? String ?? ""
            )
        }
    }
}

@Suite(.datadogTesting)
struct SensitiveDataMaskerTests {
    private func masker(_ detectors: SensitiveDataMasker.Detectors = .defaults, _ patterns: [SensitiveDataMasker.Pattern] = []) throws -> SensitiveDataMasker {
        try #require(SensitiveDataMasker.make(detectors: detectors, patterns: patterns))
    }

    // MARK: - Shared vectors

    @Test("The shared vectors load")
    func vectorsLoad() {
        #expect(SensitiveDataMaskingVector.load().count == 36)
    }

    @Test("Redacts and censors like the browser SDK", arguments: SensitiveDataMaskingVector.load())
    func sharedVector(vector: SensitiveDataMaskingVector) throws {
        let masker = try vector.makeMasker()
        #expect((masker?.redact(vector.input) ?? vector.input) == vector.redacted)
        #expect((masker?.censor(vector.input) ?? vector.input) == vector.censored)
    }

    // MARK: - Options

    @Test("No detector and no pattern turns masking off")
    func noRuleIsNil() {
        #expect(SensitiveDataMasker.make(detectors: .named([]), patterns: []) == nil)
        #expect(SensitiveDataMasker.make(detectors: .named(["nope"]), patterns: [.text("")]) == nil)
    }

    @Test("Empty custom patterns are skipped")
    func emptyPatternsAreSkipped() throws {
        let masker = try masker(.named([]), [.text(""), .text("secret")])
        #expect(masker.redact("a secret") == "a [REDACTED]")
    }

    @Test("Detector names and defaults are the cross-SDK wire values")
    func detectorNames() {
        #expect(SensitiveDataMasker.detectorNames == [
            "email", "credit-card", "in-aadhaar", "us-ssn", "iban", "in-pan", "ip-address", "phone",
        ])
        #expect(SensitiveDataMasker.defaultDetectorNames == ["email", "credit-card"])
    }

    // MARK: - Regex dialect (ICU vs JavaScript)

    @Test("Non-ASCII digits are not digits", arguments: [
        "٤١١١١١١١١١١١١١١١", // Arabic-Indic
        "４１１１１１１１１１１１１１１１", // full-width
        "۴۱۱۱ ۱۱۱۱ ۱۱۱۱ ۱۱۱۱", // Extended Arabic-Indic
    ])
    func nonASCIIDigits(input: String) throws {
        let masker = try masker(.all)
        #expect(masker.redact(input) == input)
    }

    @Test("Word boundaries are ASCII, as in JavaScript")
    func asciiWordBoundaries() throws {
        let masker = try masker()
        // A non-ASCII letter is not a word character in JavaScript, so the card still starts a word.
        #expect(masker.redact("é4111111111111111") == "é[REDACTED:credit-card]")
        #expect(masker.redact("٤4111111111111111") == "٤[REDACTED:credit-card]")
        // An ASCII letter or `_` is.
        #expect(masker.redact("x4111111111111111") == "x4111111111111111")
        #expect(masker.redact("_4111111111111111") == "_4111111111111111")
    }

    @Test("The email detector only folds ASCII letters")
    func emailIsASCII() throws {
        let masker = try masker()
        #expect(masker.redact("John@Acme.COM") == "[REDACTED:email]")
        // U+017F (long s) is not `s` for a JavaScript case-insensitive match without the `u` flag.
        #expect(masker.redact("ſ@ſ.ſſ") == "ſ@ſ.ſſ")
    }

    @Test("Censoring keeps whitespace and counts UTF-16 units, as JavaScript does")
    func censorKeepsLayout() throws {
        let masker = try masker(.named([]), [.text("a 😀 b")])
        #expect(masker.censor("[a 😀 b]") == "[x xx x]")
    }

    @Test("Censoring keeps exactly JavaScript's whitespace characters")
    func censorUsesJavaScriptWhitespace() throws {
        // No-break space, ideographic space, tab and line feed are `\s` in JavaScript; the next line character
        // (U+0085) and the Mongolian vowel separator (U+180E) are not, although Swift treats U+0085 as whitespace.
        let text = "a\u{00A0}b\u{3000}c\td\ne\u{0085}f\u{180E}g"
        let masker = try masker(.named([]), [.text(text)])
        #expect(masker.censor(text) == "x\u{00A0}x\u{3000}x\tx\nxxxxx")
    }

    @Test("Text without sensitive data is returned unchanged")
    func untouched() throws {
        let masker = try masker(.all)
        let text = "Order #12 shipped on 2024-05-01, total 39.90 EUR"
        #expect(masker.redact(text) == text)
        #expect(masker.censor(text) == text)
    }

    // MARK: - Remote merge

    @Test("Remote detectors are added to the application's, never removing any")
    func mergeDetectors() {
        typealias M = SensitiveDataMasker
        #expect(M.merge(local: .defaults, remote: ["phone"]) == .named(["email", "credit-card", "phone"]))
        #expect(M.merge(local: .named(["iban"]), remote: ["phone", "iban"]) == .named(["iban", "phone"]))
        #expect(M.merge(local: .named([]), remote: ["phone"]) == .named(["phone"]))
        #expect(M.merge(local: .all, remote: ["phone"]) == .all)
        // Unknown names are dropped; nothing left changes nothing.
        #expect(M.merge(local: .defaults, remote: ["nope"]) == .defaults)
        #expect(M.merge(local: .named([]), remote: []) == .named([]))
        #expect(M.merge(local: .named(["email"]), remote: nil) == .named(["email"]))
    }

    // MARK: - Attributes

    private struct Profile: Encodable {
        let contact: String
        let age: Int
    }

    private struct Plain: Encodable, Equatable {
        let label: String
    }

    @Test("Redacts every string nested in attributes, arrays included")
    func redactsNestedAttributes() throws {
        let masker = try masker()
        let attributes: [String: Encodable] = [
            "message": "mail a@b.io",
            "count": 4_111_111_111_111_111 as Int64,
            "flag": true,
            "url": URL(string: "https://x.io/u?email=a%40b.io")!,
            "list": ["a@b.io", "ok"],
            "nested": ["inner": ["card": "4111 1111 1111 1111"]] as [String: [String: String]],
            "any": AnyEncodable(["deep": ["a@b.io"]]),
            "struct": Profile(contact: "a@b.io", age: 3),
            "plain": Plain(label: "nothing here"),
        ]

        let redacted = masker.redact(attributes: attributes)
        let json = try JSONSerialization.jsonObject(
            with: JSONEncoder().encode(redacted.mapValues { AnyEncodable($0) })
        ) as? [String: Any]

        #expect(json?["message"] as? String == "mail [REDACTED:email]")
        #expect(json?["count"] as? Int64 == 4_111_111_111_111_111)
        #expect(json?["flag"] as? Bool == true)
        #expect(json?["url"] as? String == "https://x.io/u?email=[REDACTED:email]")
        #expect(json?["list"] as? [String] == ["[REDACTED:email]", "ok"])
        #expect((json?["nested"] as? [String: [String: String]])?["inner"]?["card"] == "[REDACTED:credit-card]")
        #expect((json?["any"] as? [String: [String]])?["deep"] == ["[REDACTED:email]"])
        #expect((json?["struct"] as? [String: Any])?["contact"] as? String == "[REDACTED:email]")
        #expect((json?["struct"] as? [String: Any])?["age"] as? Int == 3)
        // A value without sensitive data keeps its original type and encoding.
        #expect(redacted["plain"] as? Plain == Plain(label: "nothing here"))
    }

    @Test("Stops at the maximum depth")
    func maxDepth() throws {
        let masker = try masker()
        var value: Any = "a@b.io"
        for _ in 0..<25 {
            value = [value]
        }
        let redacted = masker.redact(attribute: AnyEncodable(value))
        let data = try JSONEncoder().encode(AnyEncodable(redacted))
        #expect(String(decoding: data, as: UTF8.self).contains("a@b.io"))

        var shallow: Any = "a@b.io"
        for _ in 0..<5 {
            shallow = [shallow]
        }
        let redactedShallow = masker.redact(attribute: AnyEncodable(shallow))
        let shallowData = try JSONEncoder().encode(AnyEncodable(redactedShallow))
        #expect(String(decoding: shallowData, as: UTF8.self).contains("[REDACTED:email]"))
    }
}
