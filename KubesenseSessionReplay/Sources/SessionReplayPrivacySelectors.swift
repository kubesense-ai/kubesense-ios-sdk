/*
 * Unless explicitly stated otherwise all files in this repository are licensed under the Apache License Version 2.0.
 * This product includes software developed at Datadog (https://www.datadoghq.com/).
 * Kubesense addition to the fork of dd-sdk-ios, see docs/UPSTREAM_SYNC.md.
 */

#if os(iOS)
import UIKit
import KubesenseInternal

extension SessionReplay {
    /// Assigns Session Replay privacy levels to views by their accessibility identifier, without
    /// changing the views themselves.
    ///
    /// Each entry is compared with a view's `accessibilityIdentifier`. Matching is exact and
    /// case-sensitive; an entry ending in `*` matches every identifier that starts with the text before
    /// the `*` (`payment_*`). Any other `*` is literal. Empty entries are ignored.
    ///
    /// A match acts like the per-view override (`view.kubesense.sessionReplayPrivacyOverrides`) set on
    /// that view, and applies to its subtree:
    /// - `hidden`: the view is replaced by a placeholder and its subviews are not recorded.
    /// - `mask`: all text, inputs and images are masked.
    /// - `allow`: text and inputs are recorded except sensitive inputs (such as passwords), and images
    ///   are recorded.
    ///
    /// When several levels match one view, the most restrictive wins (hidden, then mask, then allow), and
    /// when a view has both a code override and a match, the more restrictive of the two wins.
    ///
    /// Only views whose identifier is visible to the recorder can match: UIKit views, and SwiftUI views
    /// backed by a UIKit view that carries the identifier. Identifiers set with SwiftUI's
    /// `.accessibilityIdentifier(_:)` on views SwiftUI draws itself are not visible.
    public struct PrivacySelectors: Equatable {
        /// Identifiers of views to replace with a placeholder, subtree included.
        public var hidden: [String]
        /// Identifiers of views whose text, inputs and images are masked.
        public var mask: [String]
        /// Identifiers of views whose text and images are recorded, except sensitive inputs.
        public var allow: [String]

        /// Creates privacy selectors.
        /// - Parameters:
        ///   - hidden: Identifiers of views to replace with a placeholder. Default: none.
        ///   - mask: Identifiers of views to mask. Default: none.
        ///   - allow: Identifiers of views to record unmasked, except sensitive inputs. Default: none.
        public init(hidden: [String] = [], mask: [String] = [], allow: [String] = []) {
            self.hidden = hidden
            self.mask = mask
            self.allow = allow
        }

        /// No privacy selectors.
        public static let none = PrivacySelectors()
    }
}

extension SessionReplay.PrivacySelectors {
    /// Adds the selectors of the remote `rum.privacySelectors` object to these ones.
    ///
    /// Remote configuration can only add protection: for each level it sends as a list of strings, the
    /// result is the union of the local and remote lists. A level it omits keeps the local list.
    internal func merged(withRemote document: RemoteConfigDocument) -> Self {
        func union(_ local: [String], _ level: String) -> [String] {
            guard let remote = document.stringList(RemoteConfigSection.rum, "privacySelectors", level) else {
                return local
            }
            return local + remote.filter { !local.contains($0) }
        }
        return .init(
            hidden: union(hidden, "hidden"),
            mask: union(mask, "mask"),
            allow: union(allow, "allow")
        )
    }
}

/// Resolves the privacy level of a view from its accessibility identifier, built once from
/// `SessionReplay.PrivacySelectors`.
internal struct PrivacySelectorMatcher {
    /// A selector level, ordered from least to most restrictive.
    enum Level: Int, Comparable {
        case allow
        case mask
        case hidden

        static func < (lhs: Self, rhs: Self) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }

    private var exact: [String: Level] = [:]
    private var prefixes: [(prefix: String, level: Level)] = []

    /// Returns `nil` when no usable selector is configured, so recording can skip matching.
    init?(_ selectors: SessionReplay.PrivacySelectors) {
        add(selectors.allow, as: .allow)
        add(selectors.mask, as: .mask)
        add(selectors.hidden, as: .hidden)
        if exact.isEmpty && prefixes.isEmpty {
            return nil
        }
    }

    private mutating func add(_ entries: [String], as level: Level) {
        for entry in entries {
            guard !entry.isEmpty else {
                KS.logger.warn("Session Replay privacy selectors: an empty identifier was ignored")
                continue
            }
            if entry.hasSuffix("*") {
                prefixes.append((String(entry.dropLast()), level))
            } else {
                exact[entry] = max(exact[entry] ?? level, level)
            }
        }
    }

    /// The most restrictive level matching `identifier`, or `nil` when no selector matches.
    func level(for identifier: String) -> Level? {
        var result = exact[identifier]
        for entry in prefixes where identifier.hasPrefix(entry.prefix) {
            result = max(result ?? entry.level, entry.level)
        }
        return result
    }

    /// The overrides to record `view` with: its own code overrides (`own`) combined with the level its
    /// accessibility identifier matches, the more restrictive one winning field by field.
    ///
    /// Returns `own` unchanged when no selector matches, and otherwise a new object, so the overrides the
    /// application set on the view are never modified.
    func overrides(for view: UIView, own: PrivacyOverrides?) -> PrivacyOverrides? {
        guard
            let identifier = view.accessibilityIdentifier,
            !identifier.isEmpty,
            let level = level(for: identifier)
        else {
            return own
        }

        let result = PrivacyOverrides()
        result.touchPrivacy = own?.touchPrivacy
        result.hide = own?.hide
        switch level {
        case .hidden:
            result.hide = true
            result.textAndInputPrivacy = own?.textAndInputPrivacy
            result.imagePrivacy = own?.imagePrivacy
        case .mask:
            result.textAndInputPrivacy = .maskAll
            result.imagePrivacy = .maskAll
        case .allow:
            // `allow` is the least restrictive value of both fields, so any code override wins.
            result.textAndInputPrivacy = own?.textAndInputPrivacy ?? .maskSensitiveInputs
            result.imagePrivacy = own?.imagePrivacy ?? .maskNone
        }
        return result
    }
}
#endif
