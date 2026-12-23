# Development Recipes

## Where to Add New Code

### New Feature Module (e.g., KubesenseNotifications)
1. Create `KubesenseNotifications/` with `Sources/` and `Tests/` subdirectories
2. Entry point: `Notifications.swift`, config: `NotificationsConfiguration.swift`
3. Feature plugin: `Feature/NotificationsFeature.swift` (implements `KubesenseRemoteFeature`)
4. Update `Kubesense.xcworkspace` and any relevant `.pbxproj` files

### New RUM Instrumentation
1. Create files in `KubesenseRUM/Sources/Instrumentation/<InstrumentationName>/`
2. Follow existing patterns (e.g., `Resources/`, `Actions/`, `AppHangs/`, `Views/`)
3. Register in `RUMInstrumentation.swift`
4. Add tests in `KubesenseRUM/Tests/RUMTests/Instrumentation/`

### New RUM Command
1. Add struct to `KubesenseRUM/Sources/RUMMonitor/RUMCommand.swift` (implements `RUMCommand` protocol)
2. Include timestamp, attributes, and any decision hints (e.g., `canStartBackgroundView`)
3. Add public API method to `RUMMonitorProtocol.swift` and implement in `Monitor.swift`
4. Add processing logic in the appropriate scope
5. Add tests in `KubesenseRUM/Tests/RUMTests/Scopes/`
6. Update API surface: `make api-surface`

### New Context Provider
1. Add the property to `KubesenseContext` in `KubesenseInternal/Sources/Context/`
2. Create `KubesenseCore/Sources/Core/Context/<ProviderName>Publisher.swift` implementing `ContextValuePublisher`
3. Subscribe to relevant system notifications
4. Register the publisher in `KubesenseContextProvider` initialization
5. Add tests in `KubesenseCore/Tests/`

### Shared Internal Types (used by multiple features)
1. Add to `KubesenseInternal/Sources/` in the appropriate subdirectory
2. Add tests in `KubesenseInternal/Tests/`
3. Changes here affect ALL modules — proceed with extreme caution

## Build

### Set up

Once per machine and checkout:

```bash
brew install carthage xcbeautify swiftlint cocoapods
make repo-setup ENV=dev    # xcconfigs, and the gems of the Gemfile
make dependencies          # the OpenTelemetryApi binary, through Carthage
```

The manifest needs Swift 6.2 (Xcode 26) or later. Release 2.0.0 was built and tested with Xcode 27.3.

### Build and test

```bash
make test-ios SCHEME="KubesenseCore"   # one module, on the simulator in DEFAULT_IOS_DEVICE
make test-ios-all                      # every module and the integration tests

make spm-build-ios                     # the Swift package, as a consumer builds it
make spm-build-tvos
make spm-build-macos                   # Mac Catalyst and native macOS
```

`make spm-build-*` moves `Kubesense.xcworkspace` aside while it runs, so do not run it next to the tests.
Build for macOS even when a change looks iOS-only: `#if os(macOS)` code is not compiled by the iOS tests, and
1.0.0 was released with a compile error there.

## Deploy a release

A release is a git tag, a GitHub release, and the podspecs in the
[Kubesense spec repository](https://github.com/kubesense-ai/kubesense-podspecs). Swift Package Manager reads
the tag, and CocoaPods apps resolve the podspecs from the spec repository, which point at the tag. There is no
CI: run every step locally.

**CocoaPods Trunk is [read-only](https://blog.cocoapods.org/CocoaPods-Specs-Repo/) since December 2, 2026.**
`pod trunk push` is refused, and so are the `make release-publish-*podspec*` targets that call it. Trunk stays
at 1.0.0.

The examples release `2.1.0`; replace it with your version.

### 1. Pick the version

Read the `# Unreleased` section of `CHANGELOG.md`. A `[BREAKING]` entry needs a new major version, a
`[FEATURE]` a minor one, and fixes alone a patch. Renamed wire fields are breaking.

### 2. Prepare the release branch

```bash
git checkout main && git pull --ff-only
git checkout -b chore/release-2.1.0
make bump                  # asks for the version; sets Versioning.swift and the podspecs, and commits
```

`make bump` does not touch these, so set the version by hand and commit them too:

- `CHANGELOG.md`: rename `# Unreleased` to `# Kubesense 2.1.0`
- `README.md`: the Swift Package Manager and CocoaPods snippets
- `sdk_version` in every `*_FEATURE.md`
- `tools/kubesense-sync/upstream.json`: `version`, at the top and for each module
- `tools/kubesense-sync/verify/runtime/Tests/KubesenseRuntimeTests/UploadURLTests.swift`: the expected
  `KUBESENSE-EVP-ORIGIN-VERSION`

### 3. Verify

```bash
make test-ios-all
make spm-build-ios && make spm-build-tvos && make spm-build-macos
tools/kubesense-sync/verify/run-runtime-tests.sh    # the checkout folder must be named kubesense-ios-sdk
make lint && make license-check && make api-surface-verify && make feature-docs-verify
```

Then lint the podspecs. The xcconfig raises the iOS 12 deployment target of the OpenTelemetry and KSCrash
pods, which Xcode 27 rejects:

```bash
echo 'IPHONEOS_DEPLOYMENT_TARGET = 15.0' > /tmp/min-ios15.xcconfig
export XCODE_XCCONFIG_FILE=/tmp/min-ios15.xcconfig
pod lib lint KubesenseInternal.podspec --allow-warnings
for name in Core Logs Trace RUM SessionReplay CrashReporting WebViewTracking Flags Profiling; do
  pod lib lint "Kubesense$name.podspec" --include-podspecs=KubesenseInternal.podspec --allow-warnings || break
done
unset XCODE_XCCONFIG_FILE
```

### 4. Merge

Open a pull request to `main`, following [CONVENTIONS.md](CONVENTIONS.md). `main` needs one approving review.
Merge with a merge commit and delete the branch.

### 5. Tag and publish

This makes the release public. Do not move or reuse a published tag: package managers record its commit.

```bash
git checkout main && git pull --ff-only
git tag -a 2.1.0 -m "Kubesense iOS SDK 2.1.0"
git push origin refs/tags/2.1.0
gh release create 2.1.0 --verify-tag --title 2.1.0 --notes-file notes.md
```

Start `notes.md` from the [2.0.0 notes](https://github.com/kubesense-ai/kubesense-ios-sdk/releases/tag/2.0.0):
the install snippets, then what is breaking, changed by default, new and fixed.

Then publish the podspecs to the spec repository, from this checkout at the tag:

```bash
git clone https://github.com/kubesense-ai/kubesense-podspecs.git /tmp/kubesense-podspecs
for f in Kubesense*.podspec; do
  name=${f%.podspec}
  mkdir -p "/tmp/kubesense-podspecs/Specs/$name/2.1.0"
  pod ipc spec "$f" > "/tmp/kubesense-podspecs/Specs/$name/2.1.0/$name.podspec.json"
done
git -C /tmp/kubesense-podspecs add Specs
git -C /tmp/kubesense-podspecs commit -m "Kubesense iOS SDK 2.1.0"
git -C /tmp/kubesense-podspecs push
```

### 6. Check the published release

In a new package or app outside this repository, install the release from GitHub and build it:

- Swift Package Manager: `.package(url: "https://github.com/kubesense-ai/kubesense-ios-sdk.git", exact: "2.1.0")`
- CocoaPods: the `Podfile` snippets of the [README](../README.md)

### Optional: attach XCFrameworks

For apps that link prebuilt binaries. 1.0.0 and 2.0.0 were published without them. The build clones the tag, so
run it after step 5. It takes about 30 minutes and makes two zips of about 165 MB each, one with `arm64e` slices
and one without. `ARTIFACTS_PATH` is deleted first, so give it a folder of its own.

```bash
make release-build GIT_TAG=2.1.0 ARTIFACTS_PATH=/tmp/kubesense-release
make release-validate GIT_TAG=2.1.0 ARTIFACTS_PATH=/tmp/kubesense-release
make release-publish-github GIT_TAG=2.1.0 ARTIFACTS_PATH=/tmp/kubesense-release DRY_RUN=0   # a dry run without DRY_RUN=0
```

## RFC Process for Major Changes

If you're about to make a change that modifies public API significantly, changes data collection behavior, affects initialization/lifecycle, introduces new configuration options, or changes network request format/frequency — **STOP and inform the engineer.** Such changes require internal RFC approval and cross-platform alignment.

## Quick Reference

| Task | Command |
|------|---------|
| Setup | `make` |
| Lint | `./tools/lint/run-linter.sh` |
| Test iOS | `make test-ios SCHEME="<scheme>"` |
| All iOS tests | `make test-ios-all` |
| Test watchOS | `make test-watchos SCHEME="<scheme>"` |
| Test visionOS | `make test-visionos SCHEME="<scheme>"` |
| UI tests | `make ui-test TEST_PLAN="Default"` |
| Build SPM | `make spm-build-ios` |
| API surface | `make api-surface` |
| Verify API surface | `make api-surface-verify` |
| License check | `make license-check` |
| Generate RUM models | `make rum-models-generate GIT_REF=master` |
| Generate SR models | `make sr-models-generate GIT_REF=master` |
| Clean | `make clean` |
