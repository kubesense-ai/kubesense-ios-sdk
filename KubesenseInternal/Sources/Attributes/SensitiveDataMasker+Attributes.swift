/*
 * Unless explicitly stated otherwise all files in this repository are licensed under the Apache License Version 2.0.
 * This product includes software developed at Datadog (https://www.datadoghq.com/).
 * Kubesense addition to the fork of dd-sdk-ios, see docs/UPSTREAM_SYNC.md.
 */

import Foundation

extension SensitiveDataMasker {
    /// Nesting depth past which attribute values are left as they are, like the browser SDK.
    static let maxAttributeDepth = 20

    /// Redacts every string nested in free-form attributes (RUM `context`, log custom attributes).
    ///
    /// Strings, URLs, arrays and dictionaries are walked directly. Any other `Encodable` (an application
    /// struct, for instance) is encoded to JSON and walked there; it is replaced by the redacted JSON value
    /// only when something in it was redacted, so values without sensitive data keep their exact encoding.
    public func redact(attributes: [String: Encodable]) -> [String: Encodable] {
        attributes.mapValues { redact(attribute: $0, depth: 0) }
    }

    /// Redacts every string nested in one attribute value. See `redact(attributes:)`.
    public func redact(attribute value: Encodable) -> Encodable {
        redact(attribute: value, depth: 0)
    }

    private func redact(attribute value: Encodable, depth: Int) -> Encodable {
        switch value {
        case let string as String:
            return redact(string)
        case let url as URL:
            let original = url.absoluteString
            let redacted = redact(original)
            return redacted == original ? url : redacted
        case is Bool, is Int, is Int8, is Int16, is Int32, is Int64,
             is UInt, is UInt8, is UInt16, is UInt32, is UInt64,
             is Double, is Float, is Date, is Data, is UUID:
            return value
        default:
            break
        }

        guard depth < Self.maxAttributeDepth else {
            return value
        }

        switch value {
        case let wrapped as AnyEncodable:
            return AnyEncodable(redact(any: wrapped.value, depth: depth))
        case let wrapped as AnyCodable:
            return AnyEncodable(redact(any: wrapped.value, depth: depth))
        case let array as [Encodable]:
            return array.map { AnyEncodable(redact(attribute: $0, depth: depth + 1)) }
        case let dictionary as [String: Encodable]:
            return dictionary.mapValues { AnyEncodable(redact(attribute: $0, depth: depth + 1)) }
        default:
            return redactEncoded(value, depth: depth) ?? value
        }
    }

    /// Redacts values of unknown shape: the ones held by `AnyEncodable` / `AnyCodable` and the JSON objects
    /// decoded from an encoded value.
    private func redact(any value: Any, depth: Int) -> Any {
        if let encodable = value as? Encodable, !(value is [Any]), !(value is [String: Any]) {
            return redact(attribute: encodable, depth: depth)
        }
        guard depth < Self.maxAttributeDepth else {
            return value
        }
        switch value {
        case let array as [Any]:
            return array.map { redact(any: $0, depth: depth + 1) }
        case let dictionary as [String: Any]:
            return dictionary.mapValues { redact(any: $0, depth: depth + 1) }
        default:
            return value
        }
    }

    private func redactEncoded(_ value: Encodable, depth: Int) -> Encodable? {
        let encoder = JSONEncoder.kubesense.default()
        guard let data = try? encoder.encode(AnyEncodable(value)),
              let json = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            return nil
        }
        var changed = false
        let redacted = redactJSON(json, depth: depth, changed: &changed)
        return changed ? AnyEncodable(redacted) : nil
    }

    private func redactJSON(_ json: Any, depth: Int, changed: inout Bool) -> Any {
        switch json {
        case let string as String:
            let redacted = redact(string)
            changed = changed || redacted != string
            return redacted
        case let array as [Any] where depth < Self.maxAttributeDepth:
            return array.map { redactJSON($0, depth: depth + 1, changed: &changed) }
        case let dictionary as [String: Any] where depth < Self.maxAttributeDepth:
            return dictionary.mapValues { redactJSON($0, depth: depth + 1, changed: &changed) }
        default:
            return json
        }
    }
}
