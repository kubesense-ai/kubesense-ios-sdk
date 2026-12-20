/*
 * Unless explicitly stated otherwise all files in this repository are licensed under the Apache License Version 2.0.
 * This product includes software developed at Datadog (https://www.datadoghq.com/).
 * Copyright 2019-Present Datadog, Inc.
 */

import Foundation
import KubesenseInternal

#if os(iOS)

/// An entry point to Kubesense Session Replay feature.
@objc(KubesenseSessionReplaySDK)
@objcMembers
@_spi(objc)
public final class objc_SessionReplay: NSObject {
    override private init() { }

    /// Enables Kubesense Session Replay feature.
    ///
    /// Recording will start automatically after enabling Session Replay.
    ///
    /// Note: Session Replay requires the RUM feature to be enabled.
    ///
    /// - Parameters:
    ///   - configuration: Configuration of the feature.
    @objc
    public static func enable(with configuration: objc_SessionReplayConfiguration) {
        SessionReplay.enable(with: configuration._swift)
    }

    /// Enables Kubesense Session Replay feature on a named SDK instance.
    ///
    /// - Parameters:
    ///   - configuration: Configuration of the feature.
    ///   - instanceName: The name of the SDK instance to enable Session Replay on.
    @objc
    public static func enable(with configuration: objc_SessionReplayConfiguration, instanceName: String?) {
        SessionReplay.enable(with: configuration._swift, in: CoreRegistry.instance(named: instanceName ?? CoreRegistry.defaultInstanceName))
    }

    /// Starts the recording manually.
    @objc
    public static func startRecording() {
        SessionReplay.startRecording(in: CoreRegistry.default)
    }

    /// Starts the recording manually on a named SDK instance.
    @objc
    public static func startRecording(instanceName: String?) {
        SessionReplay.startRecording(in: CoreRegistry.instance(named: instanceName ?? CoreRegistry.defaultInstanceName))
    }

    /// Stops the recording manually.
    @objc
    public static func stopRecording() {
        SessionReplay.stopRecording(in: CoreRegistry.default)
    }

    /// Stops the recording manually on a named SDK instance.
    @objc
    public static func stopRecording(instanceName: String?) {
        SessionReplay.stopRecording(in: CoreRegistry.instance(named: instanceName ?? CoreRegistry.defaultInstanceName))
    }
}

/// Session Replay feature configuration.
@objc(KubesenseSessionReplayConfiguration)
@objcMembers
@_spi(objc)
public final class objc_SessionReplayConfiguration: NSObject {
    internal var _swift: SessionReplay.Configuration

    /// The sampling rate for Session Replay. It is applied in addition to the RUM session sample rate.
    ///
    /// It must be a number between 0.0 and 100.0, where 0 means no replays will be recorded
    /// and 100 means all RUM sessions will contain replay.
    ///
    /// Note: This sample rate is applied in addition to the RUM sample rate. For example, if RUM uses a sample rate of 80%
    /// and Session Replay uses a sample rate of 20%, it means that out of all user sessions, 80% will be included in RUM,
    /// and within those sessions, only 20% will have replays.
    @objc public var replaySampleRate: Float {
        set { _swift.replaySampleRate = newValue }
        get { _swift.replaySampleRate }
    }

    /// Defines the way texts and inputs (e.g. labels, textfields, checkboxes) should be masked.
    ///
    /// Default: `.maskAll`.
    @objc public var textAndInputPrivacyLevel: objc_TextAndInputPrivacyLevel {
        set { _swift.textAndInputPrivacyLevel = newValue._swift }
        get { .init(_swift.textAndInputPrivacyLevel) }
    }

    /// Defines the way images should be masked.
    ///
    /// Default: `.maskAll`.
    @objc public var imagePrivacyLevel: objc_ImagePrivacyLevel {
        set { _swift.imagePrivacyLevel = newValue._swift }
        get { .init(_swift.imagePrivacyLevel) }
    }

    /// Defines the way user touches (e.g. tap) should be masked.
    ///
    /// Default: `.hide`.
    @objc public var touchPrivacyLevel: objc_TouchPrivacyLevel {
        set { _swift.touchPrivacyLevel = newValue._swift }
        get { .init(_swift.touchPrivacyLevel) }
    }

    /// Defines it the recording should start automatically. When `true`, the recording starts automatically; when `false` it doesn't, and the recording will need to be started manually.
    ///
    /// Default: `true`.
    @objc public var startRecordingImmediately: Bool {
        set { _swift.startRecordingImmediately = newValue }
        get { _swift.startRecordingImmediately }
    }

    /// Feature flags to preview features in Session Replay.
    ///
    /// Available flags:
    /// - `swiftui`: `false` by default.
    /// - `heatmaps`: `false` by default.
    /// - `composition_tree_recording`: `false` by default (iOS 13+).
    @objc public var featureFlags: [String: Bool] {
        set { _swift.featureFlags = newValue.kubesense.featureFlags }
        get { _swift.featureFlags.kubesense.featureFlags }
    }

    /// Privacy levels assigned to views by their accessibility identifier.
    ///
    /// `KubesenseSessionReplayPrivacySelectors` is immutable: assign a new one to change the setting.
    ///
    /// Default: no selectors.
    @objc public var privacySelectors: objc_SessionReplayPrivacySelectors {
        set { _swift.privacySelectors = newValue._swift }
        get { objc_SessionReplayPrivacySelectors(swiftType: _swift.privacySelectors) }
    }

    /// Creates Session Replay configuration.
    ///
    /// - Parameters:
    ///   - replaySampleRate: The sampling rate for Session Replay. It is applied in addition to the RUM session sample rate.
    ///   - textAndInputPrivacyLevel: The way texts and inputs (e.g. label, textfield, checkbox) should be masked.
    ///   - imagePrivacyLevel: Image recording privacy level.
    ///   - touchPrivacyLevel: The way user touches (e.g. tap) should be masked.
    ///   - featureFlags: Experimental feature flags.
    @objc
    public required init(
        replaySampleRate: Float,
        textAndInputPrivacyLevel: objc_TextAndInputPrivacyLevel,
        imagePrivacyLevel: objc_ImagePrivacyLevel,
        touchPrivacyLevel: objc_TouchPrivacyLevel,
        featureFlags: [String: Bool]?
    ) {
        _swift = SessionReplay.Configuration(
            replaySampleRate: replaySampleRate,
            textAndInputPrivacyLevel: textAndInputPrivacyLevel._swift,
            imagePrivacyLevel: imagePrivacyLevel._swift,
            touchPrivacyLevel: touchPrivacyLevel._swift,
            featureFlags: featureFlags?.kubesense.featureFlags ?? .defaults
        )
        super.init()
    }

    /// Creates Session Replay configuration.
    ///
    /// - Parameters:
    ///   - replaySampleRate: The sampling rate for Session Replay. It is applied in addition to the RUM session sample rate.
    ///   - textAndInputPrivacyLevel: The way texts and inputs (e.g. label, textfield, checkbox) should be masked.
    ///   - imagePrivacyLevel: Image recording privacy level
    ///   - touchPrivacyLevel: The way user touches (e.g. tap) should be masked.
    @objc
    public convenience init(
        replaySampleRate: Float,
        textAndInputPrivacyLevel: objc_TextAndInputPrivacyLevel,
        imagePrivacyLevel: objc_ImagePrivacyLevel,
        touchPrivacyLevel: objc_TouchPrivacyLevel
    ) {
        self.init(
            replaySampleRate: replaySampleRate,
            textAndInputPrivacyLevel: textAndInputPrivacyLevel,
            imagePrivacyLevel: imagePrivacyLevel,
            touchPrivacyLevel: touchPrivacyLevel,
            featureFlags: nil
        )
    }
}

/// Assigns Session Replay privacy levels to views by their accessibility identifier.
///
/// Matching is exact and case-sensitive; an entry ending in `*` matches by prefix. See
/// `SessionReplay.PrivacySelectors` for the levels and their precedence.
///
/// The object is immutable, like the SDK's other configuration values: to change the selectors, create a new
/// one and assign it to `KubesenseSessionReplayConfiguration.privacySelectors`.
@objc(KubesenseSessionReplayPrivacySelectors)
@objcMembers
@_spi(objc)
public final class objc_SessionReplayPrivacySelectors: NSObject {
    internal let _swift: SessionReplay.PrivacySelectors

    /// Identifiers of views to replace with a placeholder, subtree included.
    public var hidden: [String] { _swift.hidden }

    /// Identifiers of views whose text, inputs and images are masked.
    public var mask: [String] { _swift.mask }

    /// Identifiers of views whose text and images are recorded, except sensitive inputs.
    public var allow: [String] { _swift.allow }

    /// Creates privacy selectors.
    /// - Parameters:
    ///   - hidden: Identifiers of views to replace with a placeholder.
    ///   - mask: Identifiers of views to mask.
    ///   - allow: Identifiers of views to record unmasked, except sensitive inputs.
    public init(hidden: [String], mask: [String], allow: [String]) {
        _swift = SessionReplay.PrivacySelectors(hidden: hidden, mask: mask, allow: allow)
        super.init()
    }

    /// Creates empty privacy selectors.
    override public convenience init() {
        self.init(hidden: [], mask: [], allow: [])
    }

    internal init(swiftType: SessionReplay.PrivacySelectors) {
        _swift = swiftType
        super.init()
    }
}

/// Available privacy levels for text and input masking.
@objc(KubesenseTextAndInputPrivacyLevel)
@_spi(objc)
public enum objc_TextAndInputPrivacyLevel: Int {
    /// Show all text except sensitive input (eg. password fields).
    case maskSensitiveInputs

    /// Mask all text and input, eg. textfields, switches, checkboxes.
    case maskAllInputs

    /// Mask all text and input.
    case maskAll

    internal var _swift: TextAndInputPrivacyLevel {
        switch self {
        case .maskSensitiveInputs: return .maskSensitiveInputs
        case .maskAllInputs: return .maskAllInputs
        case .maskAll: return .maskAll
        }
    }

    internal init(_ swift: TextAndInputPrivacyLevel) {
        switch swift {
        case .maskSensitiveInputs: self = .maskSensitiveInputs
        case .maskAllInputs: self = .maskAllInputs
        case .maskAll: self = .maskAll
        }
    }
}

/// Available image privacy levels for image masking.
@objc(KubesenseImagePrivacyLevel)
@_spi(objc)
public enum objc_ImagePrivacyLevel: Int {
    /// Only SF Symbols and images loaded using UIImage(named:) that are bundled within the application package will be recorded.
    case maskNonBundledOnly
    /// No images will be recorded.
    case maskAll
    /// All images will be recorded, including the ones downloaded from the Internet or generated during the app runtime.
    case maskNone

    internal var _swift: ImagePrivacyLevel {
        switch self {
        case .maskNonBundledOnly: return .maskNonBundledOnly
        case .maskAll: return .maskAll
        case .maskNone: return .maskNone
        }
    }

    internal init(_ swift: ImagePrivacyLevel) {
        switch swift {
        case .maskNonBundledOnly: self = .maskNonBundledOnly
        case .maskAll: self = .maskAll
        case .maskNone: self = .maskNone
        }
    }
}

/// Available privacy levels for touch masking.
@objc(KubesenseTouchPrivacyLevel)
@_spi(objc)
public enum objc_TouchPrivacyLevel: Int {
    /// Show all touches.
    case show

    /// Hide all touches.
    case hide

    internal var _swift: TouchPrivacyLevel {
        switch self {
        case .show: return .show
        case .hide: return .hide
        }
    }

    internal init(_ swift: TouchPrivacyLevel) {
        switch swift {
        case .show: self = .show
        case .hide: self = .hide
        }
    }
}

private extension KubesenseExtension where ExtendedType == [String: Bool] {
    var featureFlags: SessionReplay.Configuration.FeatureFlags {
        type.reduce(into: [:]) { result, element in
            SessionReplay.Configuration.FeatureFlag(rawValue: element.key).map {
                result[$0] = element.value
            }
        }
    }
}

private extension KubesenseExtension where ExtendedType == SessionReplay.Configuration.FeatureFlags {
    var featureFlags: [String: Bool] {
        type.reduce(into: [:]) { result, element in
            result[element.key.rawValue] = element.value
        }
    }
}

#endif
