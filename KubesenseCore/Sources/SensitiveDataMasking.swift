/*
 * Unless explicitly stated otherwise all files in this repository are licensed under the Apache License Version 2.0.
 * This product includes software developed at Datadog (https://www.datadoghq.com/).
 * Kubesense addition to the fork of dd-sdk-ios, see docs/UPSTREAM_SYNC.md.
 */

import Foundation
import KubesenseInternal

/// Built-in detectors of `SensitiveDataMasking`.
///
/// Every detector only matches formatted values, or values that pass a checksum, to keep false positives low:
/// masking an order id or a timestamp by mistake makes data less useful without protecting anyone.
///
/// The raw values are the detector names every Kubesense SDK and the dashboard use.
public enum SensitiveDataDetector: String, CaseIterable {
    /// Email addresses, including percent-encoded ones in URLs (`john%40acme.com`).
    case email = "email"
    /// Payment card numbers: 13 to 19 digits, optionally grouped, starting with 2-6, passing the Luhn check.
    case creditCard = "credit-card"
    /// Phone numbers in international (`+44 20 7946 0958`) or North American (`(555) 123-4567`) format.
    case phone = "phone"
    /// US Social Security numbers written with dashes (`123-45-6789`).
    case usSSN = "us-ssn"
    /// International Bank Account Numbers, upper case, passing the mod-97 check.
    case iban = "iban"
    /// IPv4 addresses. Also matches four-part version numbers such as `1.2.3.4`.
    case ipAddress = "ip-address"
    /// Indian Aadhaar numbers: 12 digits, optionally grouped by 4, passing the Verhoeff check.
    case inAadhaar = "in-aadhaar"
    /// Indian Permanent Account Numbers (`ABCPE1234F`).
    case inPAN = "in-pan"

    /// Every built-in detector.
    public static var all: [SensitiveDataDetector] { allCases }

    /// The detectors that run when `SensitiveDataMasking.detectors` is not set: `email` and `credit-card`.
    public static var defaults: [SensitiveDataDetector] { [.email, .creditCard] }
}

/// Masks sensitive values found in free text, across RUM, Logs and Session Replay.
///
/// RUM event fields and log fields get a readable token (`[REDACTED:email]`, or `[REDACTED]` for custom
/// patterns); Session Replay text gets its characters replaced with `x`, keeping whitespace so the replayed
/// screen keeps its layout. Only free-text fields are scanned: identifiers, timings, the user (`usr`) and the
/// account are never touched.
///
/// It is on by default, with the `email` and `credit-card` detectors.
///
/// ```swift
/// Kubesense.Configuration(
///     clientToken: "<client token>",
///     env: "<environment>",
///     sensitiveDataMasking: SensitiveDataMasking(
///         detectors: [.email, .creditCard, .phone],
///         patterns: [.regex(try NSRegularExpression(pattern: "ACC-[0-9]{8}")), "acme corp"]
///     )
/// )
/// ```
///
/// The remote configuration can add detectors (`rum.sensitiveDataMasking.detectors`) on top of these, from
/// the next launch on. It cannot remove any, and it never carries custom patterns.
public struct SensitiveDataMasking {
    /// A custom masking rule.
    ///
    /// Prefer patterns over lists of real values: every rule ships inside the application.
    public enum Pattern: ExpressibleByStringLiteral {
        /// Masks every match of the expression.
        case regex(NSRegularExpression)
        /// Masks every case-insensitive occurrence of this exact text.
        case text(String)

        public init(stringLiteral value: String) {
            self = .text(value)
        }
    }

    /// The built-in detectors to run, or `nil` for `SensitiveDataDetector.defaults` (`email` and `credit-card`).
    /// Pass `[]` to turn the built-in detectors off, or `SensitiveDataDetector.all` to run all of them.
    public var detectors: [SensitiveDataDetector]?

    /// Custom rules, applied before the built-in detectors. Use them for identifiers specific to your
    /// business, such as `ACC-[0-9]{8}`.
    public var patterns: [Pattern]

    /// Creates the masking option.
    ///
    /// - Parameters:
    ///   - detectors: The built-in detectors to run. `nil` (the default) runs `email` and `credit-card`; `[]` runs none.
    ///   - patterns: Custom rules. A regular expression masks every match; a string masks every
    ///     case-insensitive occurrence of that exact text.
    public init(detectors: [SensitiveDataDetector]? = nil, patterns: [Pattern] = []) {
        self.detectors = detectors
        self.patterns = patterns
    }

    /// The default masking: the `email` and `credit-card` detectors.
    public static var `default`: SensitiveDataMasking { SensitiveDataMasking() }

    /// No masking at all.
    public static var disabled: SensitiveDataMasking { SensitiveDataMasking(detectors: [], patterns: []) }
}

extension SensitiveDataMasking {
    /// Builds the masker shared by the features, adding the detectors of the remote configuration document.
    ///
    /// - Returns: `nil` when no rule is left, so the features skip masking entirely.
    internal func makeMasker(remoteConfigDocument: RemoteConfigDocument) -> SensitiveDataMasker? {
        let local: SensitiveDataMasker.Detectors = detectors.map { .named($0.map(\.rawValue)) } ?? .defaults
        let detectors = SensitiveDataMasker.merge(
            local: local,
            remote: remoteConfigDocument.stringList(RemoteConfigSection.rum, "sensitiveDataMasking", "detectors")
        )
        return SensitiveDataMasker.make(
            detectors: detectors,
            patterns: patterns.map { pattern in
                switch pattern {
                case .regex(let regex): return .regex(regex)
                case .text(let text): return .text(text)
                }
            }
        )
    }
}
