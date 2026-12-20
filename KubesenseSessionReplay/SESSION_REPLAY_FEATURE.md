---
last_updated: 2026-12-20
sdk_version: 1.0.0
verified_against_commit: 30d2277
tracked_files:
  - KubesenseSessionReplay/Sources/SessionReplay.swift
  - KubesenseSessionReplay/Sources/SessionReplayConfiguration.swift
  - KubesenseSessionReplay/Sources/SessionReplayConfiguration+RemoteConfiguration.swift
  - KubesenseSessionReplay/Sources/SessionReplayPrivacyOverrides.swift
  - KubesenseSessionReplay/Sources/SessionReplayPrivacySelectors.swift
  - KubesenseSessionReplay/Sources/SessionReplayPrivacyView.swift
  - KubesenseInternal/Sources/Models/SessionReplay/SessionReplayConfiguration.swift
---

# Session Replay Feature

## Overview

Session Replay records and replays user sessions as video-like reproductions. It captures the visual state of the app, user interactions, and navigation. Session Replay requires RUM to be enabled first.

**Platform**: Recording is available only on iOS. The podspec also supports tvOS for package compatibility, but recording APIs are not compiled for tvOS. Recording is not available on macOS, watchOS, or visionOS.

## Quick Start Example

```swift
import SwiftUI
import KubesenseCore
import KubesenseRUM
import KubesenseSessionReplay

// 1. Initialize Core SDK first
Kubesense.initialize(
    with: Kubesense.Configuration(
        clientToken: "<client_token>",
        env: "<environment>"
    ),
    trackingConsent: .granted
)

// 2. Enable RUM first (required for Session Replay)
// Session Replay requires view and action tracking to be enabled
RUM.enable(
    with: RUM.Configuration(
        applicationID: "<rum_application_id>",
        // For pure UIKit apps: UIKit predicates are enough
        uiKitViewsPredicate: DefaultUIKitRUMViewsPredicate(),
        uiKitActionsPredicate: DefaultUIKitRUMActionsPredicate(),
        // For SwiftUI or mixed apps: Both UIKit AND SwiftUI predicates needed
        swiftUIViewsPredicate: DefaultSwiftUIRUMViewsPredicate(),
        swiftUIActionsPredicate: DefaultSwiftUIRUMActionsPredicate(isLegacyDetectionEnabled: true)
    )
)

// 3. Enable Session Replay
SessionReplay.enable(
    with: SessionReplay.Configuration(
        // Sampling rate for Session Replay (applied ON TOP of RUM session sampling)
        // Example: 80% RUM × 20% SR = 16% of total sessions have replay
        // Default: 100.0
        replaySampleRate: 100.0,
        
        // Text and input masking level
        // Default: .maskAll
        // Options:
        //   .maskSensitiveInputs - Show all texts except sensitive inputs (passwords)
        //   .maskAllInputs - Mask all input fields (textfields, switches, checkboxes)
        //   .maskAll - Mask all texts and inputs (labels, etc.)
        textAndInputPrivacyLevel: .maskAll,
        
        // Image masking level
        // Default: .maskAll
        // Options:
        //   .maskNonBundledOnly - Only show bundled images (SF Symbols, UIImage(named:))
        //   .maskAll - No images recorded
        //   .maskNone - All images recorded (including downloaded/generated)
        imagePrivacyLevel: .maskAll,
        
        // Touch interaction masking
        // Default: .hide
        // Options:
        //   .show - Show all user touches
        //   .hide - Hide all user touches
        touchPrivacyLevel: .hide,
        
        // Start recording automatically when enabled
        // Default: true
        // If false, call SessionReplay.startRecording() manually
        startRecordingImmediately: true,
        
        // Uploads go to the core collector endpoint, under `/rum/api/v1/replay`; there is no per-feature endpoint.

        // Feature flags for experimental features
        // Default: [.swiftui: false]
        // Available flags:
        //   .swiftui                - Enable SwiftUI recording (experimental)
        //   .heatmaps               - Enable heatmap identifier computation (experimental)
        //   .screenChangeScheduling - DEPRECATED: now default and always enabled; setting it has no effect
        //   .compositionTreeRecording - Enable the Core Animation recording pipeline (experimental)
        featureFlags: [
            .swiftui: true,   // Enable SwiftUI recording (experimental)
            .heatmaps: false  // Enable heatmap identifier computation (experimental)
        ],

        // Privacy levels assigned to views by their accessibility identifier
        // Default: .none (no selectors)
        // Matching is exact and case-sensitive; a trailing `*` matches by prefix.
        //   hidden - Replace the view (and its subtree) with a placeholder
        //   mask   - Mask the view's text, inputs and images
        //   allow  - Record text and images, except sensitive inputs
        // The more restrictive of a selector and a code-level override wins.
        // Remote `rum.privacySelectors` can only extend each list.
        privacySelectors: SessionReplay.PrivacySelectors(
            hidden: ["payment_card_*"],
            mask: ["profile_email"],
            allow: ["product_title"]
        )
    )
)

// 4. (Optional) Manual recording control
// Use cases:
// - Start recording later if startRecordingImmediately: false
// - Stop/resume recording dynamically based on app state
SessionReplay.startRecording()
SessionReplay.stopRecording()

// 5. (Optional) Per-view privacy overrides (UIKit)
// Override privacy settings for specific UIKit views
myPasswordField.kubesense.sessionReplayPrivacyOverrides.textAndInputPrivacy = .maskAll
mySensitiveImage.kubesense.sessionReplayPrivacyOverrides.imagePrivacy = .maskAll
myInteractiveView.kubesense.sessionReplayPrivacyOverrides.touchPrivacy = .hide
myView.kubesense.sessionReplayPrivacyOverrides.hide = true  // Render as opaque wireframe

// 6. (Optional) Per-view privacy overrides (SwiftUI)
// Use SessionReplayPrivacyView to wrap SwiftUI content (iOS 16+)
SessionReplayPrivacyView(
    textAndInputPrivacy: .maskAll,
    imagePrivacy: .maskAll,
    touchPrivacy: .hide,
    hide: false
) {
    // Your SwiftUI content here
    Text(user.name)
    AsyncImage(url: user.avatarURL)
}
```

## Key Files

### Feature Entry Point
- **`KubesenseSessionReplay/Sources/SessionReplay.swift`** - Main entry point. Call `SessionReplay.enable(with:)` to activate.
  - `startRecording()` - Start recording manually
  - `stopRecording()` - Stop recording manually

### Configuration
- **`KubesenseSessionReplay/Sources/SessionReplayConfiguration.swift`** - All configuration options
  - Sampling rate, privacy levels, feature flags
- **`KubesenseSessionReplay/Sources/SessionReplayConfiguration+RemoteConfiguration.swift`** - Applies Kubesense Remote Configuration on top of the in-code `SessionReplay.Configuration`, once, at `SessionReplay.enable(with:)` time (see [Remote Configuration](#remote-configuration))

### Privacy Overrides (Per-View)
- **`KubesenseSessionReplay/Sources/SessionReplayPrivacyOverrides.swift`** - UIKit per-view privacy control
  - Access via `view.kubesense.sessionReplayPrivacyOverrides`
  - Override text, image, touch privacy per view
  - Hide specific views entirely
- **`KubesenseSessionReplay/Sources/SessionReplayPrivacyView.swift`** - SwiftUI per-view privacy control (iOS 16+)
  - Use `SessionReplayPrivacyView { ... }` wrapper
  - Same privacy options as UIKit overrides

### Privacy Selectors (by Accessibility Identifier)
- **`KubesenseSessionReplay/Sources/SessionReplayPrivacySelectors.swift`** - `SessionReplay.PrivacySelectors` (`hidden`, `mask`, `allow`) and the internal `PrivacySelectorMatcher`
  - Set through `SessionReplay.Configuration.privacySelectors`
  - Resolved in `ViewTreeRecorder` (view tree) and `CALayerSnapshot` (Core Animation pipeline)

### Sensitive Data Censoring
- **`KubesenseSessionReplay/Sources/Processor/Privacy/SensitiveDataMasker+Wireframes.swift`** - Censors the SDK-wide sensitive data masker's matches in every text wireframe, in `SnapshotProcessor` and `LayerSnapshotProcessor`

### Privacy Level Enums
- **`KubesenseInternal/Sources/Models/SessionReplay/SessionReplayConfiguration.swift`** - Privacy level definitions
  - `TextAndInputPrivacyLevel`: `.maskSensitiveInputs`, `.maskAllInputs`, `.maskAll`
  - `ImagePrivacyLevel`: `.maskNonBundledOnly`, `.maskAll`, `.maskNone`
  - `TouchPrivacyLevel`: `.show`, `.hide`
  - Legacy `SessionReplayPrivacyLevel`: `.allow`, `.mask`, or `.maskUserInput` remains exported; current configuration uses the fine-grained privacy levels above
  - `SessionReplayConfiguration`: shared protocol exposing the three privacy levels to other SDK features; distinct from the customer-facing `SessionReplay.Configuration` struct

### Implementation
- **`KubesenseSessionReplay/Sources/Feature/SessionReplayFeature.swift`** - Internal feature implementation

## Configuration Categories

### Sampling
- **Session Replay sampling**: `replaySampleRate` (default: 100%)
  - Applied ON TOP of RUM session sampling
  - If RUM samples 80% and SR samples 20%, only 16% of total sessions have replay

### Privacy Levels
Global privacy settings applied to all views:
- **Text/Input**: `textAndInputPrivacyLevel` (default: `.maskAll`)
- **Images**: `imagePrivacyLevel` (default: `.maskAll`)
- **Touches**: `touchPrivacyLevel` (default: `.hide`)

### Recording Control
- **Auto-start**: `startRecordingImmediately` (default: `true`)
- **Manual control**: `SessionReplay.startRecording()` / `SessionReplay.stopRecording()`
- `enable(with:in:)`, `startRecording(in:)`, and `stopRecording(in:)` accept an optional Core instance; omitting it uses the default instance.

### Per-View Privacy Overrides
Override global privacy for specific views:

**UIKit:**
```swift
view.kubesense.sessionReplayPrivacyOverrides.textAndInputPrivacy = .maskSensitiveInputs  // Sensitive inputs stay masked.
view.kubesense.sessionReplayPrivacyOverrides.imagePrivacy = .maskNone
view.kubesense.sessionReplayPrivacyOverrides.touchPrivacy = .show
view.kubesense.sessionReplayPrivacyOverrides.hide = true  // Completely hide view and subviews
```

**SwiftUI (iOS 16+):**
`SessionReplayPrivacyView` defaults to `isActive: true`. Set it to `false` to leave content unmodified. All privacy overrides, including `hide`, default to `nil` (inherit); the optional `core` parameter defaults to the default Core instance.

```swift
SessionReplayPrivacyView(
    textAndInputPrivacy: .maskSensitiveInputs,
    imagePrivacy: .maskNone,
    touchPrivacy: .show,
    hide: false
) {
    // Content to apply overrides to
}
```

### Privacy Selectors
Assign privacy levels to views by their `accessibilityIdentifier`, without touching the views:

```swift
SessionReplay.Configuration(
    privacySelectors: .init(
        hidden: ["profile_photo"],
        mask: ["payment_*"],        // trailing `*` matches by prefix
        allow: ["product_title"]
    )
)
```

- Matching is exact and case-sensitive; a trailing `*` matches by prefix, any other `*` is literal, empty entries are ignored.
- `hidden` acts like `hide = true`; `mask` like `.maskAll` text and image privacy; `allow` like `.maskSensitiveInputs` text and `.maskNone` image privacy (passwords stay masked).
- On one view, `hidden` > `mask` > `allow`. A view with both a code override and a match gets the more restrictive of the two, field by field. Down the tree, the nearest level wins and `hidden` cannot be undone.
- Only identifiers the recorder can see match: UIKit views, and SwiftUI views backed by a UIKit view carrying the identifier. `.accessibilityIdentifier(_:)` on views SwiftUI draws itself is not visible to either pipeline.
- Objective-C: `KubesenseSessionReplayConfiguration.privacySelectors` (`KubesenseSessionReplayPrivacySelectors`). The selectors object is immutable, like the other configuration values: create a new one and assign it (`config.privacySelectors = [[KubesenseSessionReplayPrivacySelectors alloc] initWithHidden:@[] mask:@[@"profile_email"] allow:@[]]`).

### Sensitive Data Censoring
`Kubesense.Configuration.sensitiveDataMasking` (SDK-wide, on by default with the `email` and `credit-card` detectors) also applies to Session Replay: matches in recorded text (labels, buttons, text fields and text views recorded unmasked, placeholders) are replaced by `x`, one per UTF-16 code unit as in the browser SDK (an emoji usually becomes `xx`), whitespace kept. Text a privacy level already masks is left as it is.

Limitation: in the Core Animation pipeline (`.compositionTreeRecording`), text fields and SwiftUI text are captured as images, so only text recorded as text wireframes (`UILabel`) can be censored.

## Remote Configuration

When `Kubesense.Configuration.remoteConfiguration` is set, Core fetches and caches a configuration document from the Kubesense CDN. If one is available (from cache or from the initial fetch) when `SessionReplay.enable(with:)` runs, it is merged onto the in-code `SessionReplay.Configuration` **once**, before the feature starts — not applied live afterward, so a later CDN refresh during the same session has no effect until the next process launch.

- The `sessionReplay` namespace overrides `replaySampleRate`, `textAndInputPrivacyLevel`, `imagePrivacyLevel`, and `touchPrivacyLevel`. `startRecordingImmediately` and `featureFlags` are not remotely configurable.
- A parameter the remote configuration omits keeps its in-code value. Passing `nil` (no remote configuration fetched) leaves the configuration unchanged.
- See `SessionReplayConfiguration+RemoteConfiguration.swift` for the merge logic.
- `rum.privacySelectors.hidden`, `.mask` and `.allow` (arrays of strings) are added to the in-code `privacySelectors`, level by level; remote configuration cannot remove an in-code selector. `rum.sensitiveDataMasking.detectors` adds detectors to the SDK-wide masker (see `KubesenseCore/Sources/SensitiveDataMasking.swift`).

## Common Troubleshooting Patterns

### "No Session Replay data"
1. Verify RUM is enabled first - Session Replay requires RUM
2. Check RUM view and action predicates are configured (required for Session Replay)
3. Check RUM and Session Replay sample rates are > 0
4. Remember: SR sampling is applied ON TOP of RUM sampling

### "Recording not starting"
1. Check `startRecordingImmediately` is `true`, OR
2. Call `SessionReplay.startRecording()` manually if set to `false`

### "Sensitive data visible in replay"
1. Increase privacy levels in configuration
2. Use per-view overrides for specific views: `view.kubesense.sessionReplayPrivacyOverrides`
3. Set `hide = true` to completely hide sensitive views, this will also hide subviews
4. List the views' accessibility identifiers in `privacySelectors` (or remotely in `rum.privacySelectors`)
5. Check `Kubesense.Configuration.sensitiveDataMasking` enables the detectors for that data

### "Images not showing in replay"
1. Check `imagePrivacyLevel` setting
2. `.maskAll` = no images shown
3. `.maskNonBundledOnly` = only bundled images shown
4. `.maskNone` = all images shown (use with caution)

**Note on `.maskNonBundledOnly` behavior:**
- **UIKit**: Detects bundled images via `UIImage(named:)` and SF Symbols
- **SwiftUI**: Cannot detect bundled images directly, uses heuristic: images ≤ 100 points (width and height) are considered bundled

### "SwiftUI views not recorded"
1. Enable SwiftUI feature flag: `featureFlags: [.swiftui: true]`
2. Note: Session Replay SwiftUI is experimental, and some components are not supported

### Available feature flags
`FeatureFlags` is a `[FeatureFlag: Bool]` dictionary with `.defaults` currently equal to `[.swiftui: false]`. An omitted flag falls back to its entry in `.defaults`, or `false` if no default is declared.

- `.swiftui` — Enable SwiftUI recording (experimental, default: `false`)
- `.heatmaps` — Enable heatmap identifier computation (experimental, default: `false`)
- `.screenChangeScheduling` — **Deprecated.** Screen change scheduling is now the default and always enabled; setting this flag has no effect. Kept on the public API for backward compatibility.
- `.compositionTreeRecording` — Enable the Core Animation recording pipeline (experimental, default: `false`)

## Feature Interactions

- **RUM**: Required - Session Replay cannot work without RUM enabled. View and action tracking must be configured.
- **WebView Tracking**: Enables Session Replay in web views. Requires:
  - `WebViewTracking.enable(webView:hosts:)` called on the native side
  - Web page instrumented with Kubesense Browser SDK
  - See `KubesenseWebViewTracking/Sources/WebViewTracking.swift`
- **Tracking Consent**: Respects user consent settings from Core SDK
- **Remote Configuration**: overrides `replaySampleRate` and privacy levels — see [Remote Configuration](#remote-configuration)

## Additional Context

- Session Replay recording is iOS-only; tvOS support is limited to package compatibility.
- Recording captures visual state, not actual screen pixels
- Per-view overrides inherit from parent views if not explicitly set
- `hide = true` renders view as opaque wireframe in replay and hide subviews as well
- Multiple Session Replay instances are not supported - only one can be enabled
