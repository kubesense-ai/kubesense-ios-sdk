---
last_updated: 2026-12-22
sdk_version: 2.0.0
verified_against_commit: b88f303
tracked_files:
  - KubesenseProfiling/Sources/Profiling.swift
  - KubesenseProfiling/Sources/ProfilingConfiguration.swift
  - KubesenseInternal/Sources/Models/Profiling/ProfilingOptions.swift
---

# Profiling Feature

## Overview

Profiling captures pprof wall-time and CPU-time samples from Apple application processes and correlates them with RUM context. It supports two profiling paths:

- **Application launch profiling**: captures process startup and writes the launch profile when RUM emits the TTID app-launch vital.
- **Continuous Profiling**: periodically records profiles for sampled-in RUM sessions and links long tasks and app hangs.

Profiling requires `Kubesense.initialize()` before `Profiling.enable()`. RUM is not a compile-time module dependency, but the feature depends on RUM context and RUM payload messages for session-linked sampling and profile correlation.

**Platform**: iOS, tvOS, visionOS. The Swift sources and Mach profiler are compiled out on watchOS with `#if !os(watchOS)`.

**API status**: `Profiling.enable(with:in:)` is experimental.

## Quick Start Example

```swift
import Foundation
import KubesenseCore
import KubesenseRUM
import KubesenseProfiling

// 1. Initialize Core SDK first
Kubesense.initialize(
    with: Kubesense.Configuration(
        clientToken: "<client_token>",
        env: "<environment>"
    ),
    trackingConsent: .granted
)

// 2. Enable RUM so Profiling can receive session context and operation/vital messages
RUM.enable(
    with: RUM.Configuration(
        applicationID: "<rum_application_id>",
        uiKitViewsPredicate: DefaultUIKitRUMViewsPredicate(),
        uiKitActionsPredicate: DefaultUIKitRUMActionsPredicate(),

        // Continuous Profiling can attach app hangs and long tasks to profiles
        // when these RUM performance features are enabled.
        // longTaskThreshold default: 0.1 seconds
        longTaskThreshold: 0.1,
        // appHangThreshold default: nil (disabled)
        appHangThreshold: 2.0
    )
)

// 3. Enable Profiling
Profiling.enable(
    with: Profiling.Configuration(
        // Profiles go to the core collector endpoint, under `/rum/api/v1/profile`.

        // Application launch profiling sample rate.
        // 100 = all launches profiled, 0 = none profiled.
        // Applies to the next process launch.
        // Default: 5.0
        applicationLaunchSampleRate: 5.0,

        // Continuous Profiling sample rate, composed with the RUM session sampler.
        // 100 = all sampled-in RUM sessions eligible, 0 = continuous profiling disabled.
        // Default: 5.0
        continuousSampleRate: 5.0
    )
)

let monitor = RUMMonitor.shared()

// 4. (Optional) Report TTFD so continuous profiles can correlate with full-display timing
monitor.reportAppFullyDisplayed()

// 5. (Optional) Correlate a RUM operation with the continuous profile.
// Sampled operation steps are attached only while Continuous Profiling is running;
// they do not start a standalone profile on their own.
monitor.startOperation(
    name: "checkout_flow",
    operationKey: "cart-123",
    attributes: ["screen": "checkout"],
    options: ProfilingOptions(sampleRate: 100.0)
)

// Work being profiled...

monitor.succeedOperation(
    name: "checkout_flow",
    operationKey: "cart-123",
    attributes: ["result": "success"]
)
```

## Architecture Overview

Profiling is a `KubesenseRemoteFeature` named `profiler`. `Profiling.enable(with:in:)` registers `ProfilerFeature`, which builds a request builder, session sampler provider, and a single `KubesenseProfiler` message receiver.

The low-level sampler lives in `KubesenseProfiling/Mach`. It samples application thread stacks and CPU time with Mach APIs, aggregates them into a pprof profile, and exposes the native profiler to Swift through a C interface.

`ProfilerFeature` writes UserDefaults keys consumed by the native auto-start path for app-launch profiling. The Swift side then decides when to keep the native profiler running, when to flush profiles, and whether to write or drop a profile.

```mermaid
flowchart TD
    Enable["Profiling.enable(with:)"] --> Feature["ProfilerFeature"]
    Feature --> Native["Mach sampler / pprof aggregator"]
    Feature --> Receivers["CombinedFeatureMessageReceiver"]
    Receivers --> Context["RUMCoreContext + KubesenseContext"]
    Receivers --> RUMPayloads["TTID, TTFD/operation, app hang, long task messages"]
    Context --> Sampling["RUM-composed sampling"]
    RUMPayloads --> Correlation["RUM event correlation"]
    Native --> Flush["Flush pprof profile"]
    Sampling --> Flush
    Correlation --> Event["ProfileEvent + ProfileAttachments"]
    Flush --> Event
    Event --> Upload["multipart /rum/api/v1/profile"]
```

`ProfilingContext` is published into core context so RUM events can include whether profiling is running, stopped, or in an error state.

## Key Files

### Feature Entry Point
- **`KubesenseProfiling/Sources/Profiling.swift`** - Main entry point. Call `Profiling.enable(with:in:)` to register the feature with core.

### Configuration
- **`KubesenseProfiling/Sources/ProfilingConfiguration.swift`** - Customer-facing configuration: `applicationLaunchSampleRate`, and `continuousSampleRate`. Also defines `apply(remoteConfiguration:)` (see [Remote Configuration](#remote-configuration)).

### Runtime Orchestration
- **`KubesenseProfiling/Sources/ProfilerFeature.swift`** - Internal feature composition. Registers message receivers, configures app-launch UserDefaults, creates samplers.
- **`KubesenseProfiling/Sources/KubesenseProfiler.swift`** - App-launch, Continuous, and Custom Profiling state machine. Owns the native profiler lifecycle, handles RUM messages, and flushes profiles.
- **`KubesenseProfiling/Sources/ProfilingSamplerProvider.swift`** - Stores continuous profiling configuration and session-linked sampling decisions.
- **`KubesenseProfiling/Sources/ProfilingQuotaChecker.swift`** - `AdmittingProfilingQuotaChecker`, which the feature uses, admits every profile. The quota request upstream sends (`ProfilingQuotaChecker`) is kept, unused, to ease upstream syncs.
- **`KubesenseProfiling/Sources/Models/ProfilingConditions.swift`** - Blocks profiling in low battery, Low Power Mode, or background conditions.

### Event Writing and Upload
- **`KubesenseProfiling/Sources/ProfilingHandler.swift`** - Shared write path for app-launch and continuous profiles. Serializes pprof data and RUM events into a profile event.
- **`KubesenseProfiling/Sources/RequestBuilder.swift`** - Builds the multipart upload to `/rum/api/v1/profile` on the collector endpoint.
- **`KubesenseProfiling/Sources/ProfileEvent.swift`** - JSON event metadata for a profile.
- **`KubesenseProfiling/Sources/Models/ProfileAttachments.swift`** - pprof and RUM event attachments.

### Native Profiler
- **`KubesenseProfiling/Mach/`** - Native Mach sampler and pprof aggregation layer exposed to Swift through `kubesense_profiler.h` and `kubesense_pprof.h`.

## Configuration Categories

### Upload
Profiles go to the core collector endpoint (`Kubesense.Configuration.kubesenseRumEndpoint`, or the site's), under `/rum/api/v1/profile`. There is no per-feature endpoint option.

### Sampling
- **Application launch**: `applicationLaunchSampleRate` default is `5.0`. The value is stored in the profiling UserDefaults suite for the native app-launch path and takes effect on the next process launch.
- **Continuous Profiling**: `continuousSampleRate` default is `5.0`. A value above zero configures continuous profiling. The final decision is composed with the current RUM session sampler via `RUMCoreContext.sessionSampler.combined(with: continuousSampleRate)`.
- **Operations**: Pass `ProfilingOptions(sampleRate:)` to `RUMMonitor.shared().startOperation(...)`. RUM composes this operation sample rate with the session sampler before sending operation messages to Profiling. Sampled operation steps are attached to the continuous profile while Continuous Profiling is running.

### Runtime Conditions
Profiling is suspended when `ProfilingConditions` sees any blocker:
- Battery is below 10% and not charging.
- Low Power Mode is enabled.
- The app is in the background.

Continuous profiles are also flushed when the app backgrounds after foreground activity.

### Quota
There is no quota. The Kubesense collector has no profiling quota service, so the SDK sends no quota request and admits every profile.

### Upload Format
Profile uploads are multipart/form-data requests that include profile metadata, serialized pprof data, and correlated RUM events when present.

## Remote Configuration

With `Kubesense.Configuration.remoteConfigurationEnabled` (default: `true`), Core reads the document cached by an earlier launch and fetches a fresh one from the collector (`GET /rum/api/v1/sdk-config`) for the next launch. When `Profiling.enable(with:)` runs, the cached document is merged onto the in-code `Profiling.Configuration` **once**, before the feature starts. A document fetched during this launch has no effect until the next one.

- `features.profiling: false` switches the feature off: `Profiling.enable(with:)` logs a warning and returns without registering it.

- `profiling.launchSampleRate` overrides `applicationLaunchSampleRate`, and `profiling.continuousSampleRate` overrides `continuousSampleRate`. An omitted value keeps the in-code value, and without a cached document the configuration is unchanged.
- See `ProfilingConfiguration.swift`'s `apply(remoteConfiguration:)` for the merge logic.

## Common Troubleshooting Patterns

### "No profiles appear"
1. Verify `Kubesense.initialize()` and `Profiling.enable()` were called.
2. Verify RUM is enabled and tracking consent is `.granted`; Profiling relies on RUM context for session-linked sampling.
3. Check `applicationLaunchSampleRate` or `continuousSampleRate` are greater than zero.
4. Confirm the app is not on watchOS, in Low Power Mode, below the battery threshold, or running only in background.
5. Check that the remote configuration does not switch profiling off (`features.profiling`) or set its sample rates to zero. The SDK logs a warning when the feature is switched off.

### "Continuous profiles are not written even though profiling runs"
1. Continuous profiles are written only when the RUM session samples continuous profiling in.
2. A continuous profile needs correlated RUM data currently collected by Profiling: RUM vitals such as TTFD or sampled operation steps, app hangs, or long tasks.
3. Report TTFD with `monitor.reportAppFullyDisplayed()`, use sampled RUM operation steps, or enable RUM long tasks (`longTaskThreshold`) and app hangs (`appHangThreshold`) if those correlations are expected.

### "App launch profile is missing"
1. Ensure RUM is enabled early enough to emit the TTID message consumed by `KubesenseProfiler`.
2. Do not rely on `monitor.reportAppFullyDisplayed()` to emit TTID. It reports TTFD, which is delivered as a vital/operation message for continuous profile correlation.
3. Verify `applicationLaunchSampleRate` is greater than zero.
4. Remember that app-launch profiling settings are read at library load, before `Profiling.enable()` runs. Enabling profiling or changing `applicationLaunchSampleRate` affects the next process launch, not the current launch.
5. App launch profiling may stop with `prewarmed` status when iOS app prewarming is detected.

### "Profiles stop when the app backgrounds"
This is expected. Background state is a profiling blocker, and the profiler flushes current data when the app transitions to background after foreground activity.

## Feature Interactions

- **RUM**: Profiling reads RUM context and RUM payload messages for session-linked sampling and profile correlation.
- **Remote Configuration**: can switch the feature off, and overrides `applicationLaunchSampleRate` and `continuousSampleRate` — see [Remote Configuration](#remote-configuration)

## Additional Context

- Profiling supports one SDK core instance per process. If another core calls `Profiling.enable`, the existing Profiling feature remains active and the SDK logs a warning identifying its core instance.
- Profiles include wall-time and CPU-time sample values by default.
- Profiling can stop when runtime conditions block sampling and restart when conditions become valid again, such as after the app returns to foreground.
- Profile uploads include pprof data, correlated RUM events, and profile metadata.
