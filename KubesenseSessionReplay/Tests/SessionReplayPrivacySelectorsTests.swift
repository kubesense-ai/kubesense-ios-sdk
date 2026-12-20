/*
 * Unless explicitly stated otherwise all files in this repository are licensed under the Apache License Version 2.0.
 * This product includes software developed at Datadog (https://www.datadoghq.com/).
 * Kubesense addition to the fork of dd-sdk-ios, see docs/UPSTREAM_SYNC.md.
 */

#if os(iOS)
import XCTest
import KubesenseInternal
@_spi(Internal)
@testable import TestUtilities
@_spi(Internal)
@_spi(objc)
@testable import KubesenseSessionReplay

class SessionReplayPrivacySelectorsTests: XCTestCase {
    private func matcher(
        hidden: [String] = [],
        mask: [String] = [],
        allow: [String] = []
    ) throws -> PrivacySelectorMatcher {
        try XCTUnwrap(PrivacySelectorMatcher(.init(hidden: hidden, mask: mask, allow: allow)))
    }

    private func view(_ identifier: String?) -> UIView {
        let view = UIView(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        view.accessibilityIdentifier = identifier
        return view
    }

    // MARK: - Matching

    func testMatchingIsExactAndCaseSensitive() throws {
        let matcher = try matcher(mask: ["card_number"])

        XCTAssertEqual(matcher.level(for: "card_number"), .mask)
        XCTAssertNil(matcher.level(for: "Card_Number"))
        XCTAssertNil(matcher.level(for: "card_number_2"))
        XCTAssertNil(matcher.level(for: "my_card_number"))
    }

    func testTrailingStarMatchesByPrefix() throws {
        let matcher = try matcher(mask: ["payment_*"])

        XCTAssertEqual(matcher.level(for: "payment_"), .mask)
        XCTAssertEqual(matcher.level(for: "payment_card"), .mask)
        XCTAssertNil(matcher.level(for: "payment"))
        XCTAssertNil(matcher.level(for: "Payment_card"))
    }

    func testAStarElsewhereIsLiteral() throws {
        let matcher = try matcher(mask: ["a*b", "*c"])

        XCTAssertEqual(matcher.level(for: "a*b"), .mask)
        XCTAssertEqual(matcher.level(for: "*c"), .mask)
        XCTAssertNil(matcher.level(for: "axb"))
        XCTAssertNil(matcher.level(for: "abc"))
    }

    func testEmptyEntriesAreIgnored() throws {
        XCTAssertNil(PrivacySelectorMatcher(.init(hidden: [""], mask: [""], allow: [""])))
        XCTAssertNil(PrivacySelectorMatcher(.none))
        XCTAssertNil(try matcher(mask: ["", "x"]).level(for: ""))
    }

    func testTheMostRestrictiveLevelWinsOnOneIdentifier() throws {
        XCTAssertEqual(try matcher(hidden: ["x"], mask: ["x"], allow: ["x"]).level(for: "x"), .hidden)
        XCTAssertEqual(try matcher(mask: ["x"], allow: ["x"]).level(for: "x"), .mask)
        XCTAssertEqual(try matcher(mask: ["pay*"], allow: ["payment"]).level(for: "payment"), .mask)
        XCTAssertEqual(try matcher(hidden: ["payment"], mask: ["pay*"]).level(for: "payment"), .hidden)
        XCTAssertEqual(try matcher(mask: ["p*"], allow: ["pay*"]).level(for: "payment"), .mask)
    }

    // MARK: - Overrides

    func testAViewWithoutAMatchKeepsItsOwnOverrides() throws {
        let matcher = try matcher(mask: ["secret"])
        let own = PrivacyOverrides()

        XCTAssertTrue(matcher.overrides(for: view("public"), own: own) === own)
        XCTAssertTrue(matcher.overrides(for: view(nil), own: own) === own)
        XCTAssertTrue(matcher.overrides(for: view(""), own: own) === own)
        XCTAssertNil(matcher.overrides(for: view("public"), own: nil))
    }

    func testLevelsMapToTheExistingOverrides() throws {
        let matcher = try matcher(hidden: ["h"], mask: ["m"], allow: ["a"])

        let hidden = try XCTUnwrap(matcher.overrides(for: view("h"), own: nil))
        XCTAssertEqual(hidden.hide, true)
        XCTAssertNil(hidden.textAndInputPrivacy)
        XCTAssertNil(hidden.imagePrivacy)

        let mask = try XCTUnwrap(matcher.overrides(for: view("m"), own: nil))
        XCTAssertNil(mask.hide)
        XCTAssertEqual(mask.textAndInputPrivacy, .maskAll)
        XCTAssertEqual(mask.imagePrivacy, .maskAll)

        let allow = try XCTUnwrap(matcher.overrides(for: view("a"), own: nil))
        XCTAssertNil(allow.hide)
        XCTAssertEqual(allow.textAndInputPrivacy, .maskSensitiveInputs)
        XCTAssertEqual(allow.imagePrivacy, .maskNone)
    }

    func testTheMoreRestrictiveOfACodeOverrideAndASelectorWins() throws {
        let matcher = try matcher(hidden: ["h"], mask: ["m"], allow: ["a"])

        // A code override more restrictive than `allow` wins.
        let strict = PrivacyOverrides()
        strict.textAndInputPrivacy = .maskAllInputs
        strict.imagePrivacy = .maskNonBundledOnly
        strict.touchPrivacy = .show
        let allowed = try XCTUnwrap(matcher.overrides(for: view("a"), own: strict))
        XCTAssertEqual(allowed.textAndInputPrivacy, .maskAllInputs)
        XCTAssertEqual(allowed.imagePrivacy, .maskNonBundledOnly)
        XCTAssertEqual(allowed.touchPrivacy, .show)

        // A code override less restrictive than `mask` loses.
        let lenient = PrivacyOverrides()
        lenient.textAndInputPrivacy = .maskSensitiveInputs
        lenient.imagePrivacy = .maskNone
        let masked = try XCTUnwrap(matcher.overrides(for: view("m"), own: lenient))
        XCTAssertEqual(masked.textAndInputPrivacy, .maskAll)
        XCTAssertEqual(masked.imagePrivacy, .maskAll)

        // `hide = false` in code cannot undo a `hidden` selector, and a code `hide` survives `allow`.
        let visible = PrivacyOverrides()
        visible.hide = false
        XCTAssertEqual(matcher.overrides(for: view("h"), own: visible)?.hide, true)
        let hiddenInCode = PrivacyOverrides()
        hiddenInCode.hide = true
        XCTAssertEqual(matcher.overrides(for: view("a"), own: hiddenInCode)?.hide, true)
    }

    func testTheApplicationOverridesAreNeverModified() throws {
        let matcher = try matcher(mask: ["m"])
        let own = PrivacyOverrides()
        own.textAndInputPrivacy = .maskSensitiveInputs

        let result = try XCTUnwrap(matcher.overrides(for: view("m"), own: own))

        XCTAssertFalse(result === own)
        XCTAssertEqual(own.textAndInputPrivacy, .maskSensitiveInputs)
        XCTAssertNil(own.imagePrivacy)
    }

    // MARK: - Remote configuration

    func testRemoteSelectorsAreAddedToTheLocalOnes() {
        let local = SessionReplay.PrivacySelectors(hidden: ["h1"], mask: ["m1"], allow: ["a1"])
        let document = RemoteConfigDocument.parse(Data(#"""
        {"rum": {"privacySelectors": {"hidden": ["h2", "h1"], "mask": ["m2", 3, ""]}}}
        """#.utf8))

        let merged = local.merged(withRemote: document)

        XCTAssertEqual(merged.hidden, ["h1", "h2"])
        XCTAssertEqual(merged.mask, ["m1", "m2"])
        XCTAssertEqual(merged.allow, ["a1"], "A level absent remotely keeps the local list")
    }

    func testWithoutRemoteSelectorsTheLocalOnesAreKept() {
        let local = SessionReplay.PrivacySelectors(hidden: ["h"], mask: ["m"], allow: ["a"])

        XCTAssertEqual(local.merged(withRemote: .empty), local)
        XCTAssertEqual(local.merged(withRemote: .parse(Data(#"{"rum": {"privacySelectors": "mask"}}"#.utf8))), local)
        XCTAssertEqual(local.merged(withRemote: .parse(Data(#"{"rum": {"privacySelectors": {"mask": "m2"}}}"#.utf8))), local)
    }

    func testRemoteSelectorsApplyWhenNoneIsSetInCode() {
        let document = RemoteConfigDocument.parse(Data(#"{"rum": {"privacySelectors": {"allow": ["a"]}}}"#.utf8))

        XCTAssertEqual(SessionReplay.PrivacySelectors.none.merged(withRemote: document), .init(allow: ["a"]))
    }

    // MARK: - View tree recording

    func testTheViewTreeRecorderAppliesSelectorsToTheViewAndItsSubtree() throws {
        // Given
        let root = view("root")
        let form = view("payment_form")
        let field = view("card")
        let label = view("caption")
        root.addSubview(form)
        form.addSubview(field)
        root.addSubview(label)

        let nodeRecorder = NodeRecorderMock(resultForView: { _ in nil })
        let recorder = ViewTreeRecorder(nodeRecorders: [nodeRecorder])
        var context = ViewTreeRecordingContext.mockWith(coordinateSpace: root)
        context.privacySelectors = try matcher(mask: ["payment_*"], allow: ["caption"])

        // When
        _ = recorder.record(root, in: context)

        // Then
        let rootAttributes = try XCTUnwrap(nodeRecorder.queryAttributesByView[root])
        XCTAssertNil(rootAttributes.textAndInputPrivacy)
        let formAttributes = try XCTUnwrap(nodeRecorder.queryAttributesByView[form])
        XCTAssertEqual(formAttributes.textAndInputPrivacy, .maskAll)
        XCTAssertEqual(formAttributes.imagePrivacy, .maskAll)
        let fieldAttributes = try XCTUnwrap(nodeRecorder.queryAttributesByView[field])
        XCTAssertEqual(fieldAttributes.textAndInputPrivacy, .maskAll, "Inherited from the parent")
        XCTAssertEqual(fieldAttributes.imagePrivacy, .maskAll, "Inherited from the parent")
        let labelAttributes = try XCTUnwrap(nodeRecorder.queryAttributesByView[label])
        XCTAssertEqual(labelAttributes.textAndInputPrivacy, .maskSensitiveInputs)
        XCTAssertEqual(labelAttributes.imagePrivacy, .maskNone)
    }

    func testANearerSelectorOverridesAnAncestorSelector() throws {
        // Given
        let root = view("checkout")
        let child = view("total")
        root.addSubview(child)

        let nodeRecorder = NodeRecorderMock(resultForView: { _ in nil })
        var context = ViewTreeRecordingContext.mockWith(coordinateSpace: root)
        context.privacySelectors = try matcher(mask: ["checkout"], allow: ["total"])

        // When
        _ = ViewTreeRecorder(nodeRecorders: [nodeRecorder]).record(root, in: context)

        // Then
        XCTAssertEqual(nodeRecorder.queryAttributesByView[root]?.textAndInputPrivacy, .maskAll)
        XCTAssertEqual(nodeRecorder.queryAttributesByView[child]?.textAndInputPrivacy, .maskSensitiveInputs)
    }

    func testAHiddenSelectorReplacesTheViewAndSkipsItsSubtree() throws {
        // Given
        let recorder = ViewTreeRecorder(nodeRecorders: createDefaultNodeRecorders(featureFlags: .allEnabled))
        let parent = UIView.mock(withFixture: .visible(.someAppearance))
        let child = UIView.mock(withFixture: .visible(.someAppearance))
        parent.addSubview(child)
        parent.accessibilityIdentifier = "secret"

        // When
        let unmatched = recorder.record(parent, in: .mockWith(coordinateSpace: parent))
        var context = ViewTreeRecordingContext.mockWith(coordinateSpace: parent)
        context.privacySelectors = try matcher(hidden: ["secret"])
        let matched = recorder.record(parent, in: context)

        // Then
        XCTAssertEqual(unmatched.count, 2)
        XCTAssertEqual(matched.count, 1)
        XCTAssertNil(parent.kubesense._privacyOverrides, "The view's own overrides stay untouched")
    }

    // MARK: - Layer tree recording

    @MainActor
    func testTheLayerTreeRecorderAppliesSelectors() throws {
        // Given
        let root = view("root")
        let masked = view("masked")
        let maskedChild = view(nil)
        let hidden = view("hidden")
        let allowed = view("allowed")
        root.addSubview(masked)
        masked.addSubview(maskedChild)
        root.addSubview(hidden)
        root.addSubview(allowed)
        allowed.kubesense.sessionReplayPrivacyOverrides.imagePrivacy = .maskNonBundledOnly

        let context = CALayerSnapshot.Context(
            textAndInputPrivacyLevel: .maskAllInputs,
            imagePrivacyLevel: .maskNonBundledOnly,
            privacySelectors: try matcher(hidden: ["hidden"], mask: ["masked"], allow: ["allowed"])
        )

        // When
        let snapshot = try XCTUnwrap(CALayerSnapshot(from: root.layer, in: context))

        // Then
        XCTAssertEqual(snapshot.textAndInputPrivacyLevel, .maskAllInputs)
        XCTAssertFalse(snapshot.isPrivate)
        let maskedSnapshot = snapshot.sublayers[0]
        XCTAssertEqual(maskedSnapshot.textAndInputPrivacyLevel, .maskAll)
        XCTAssertEqual(maskedSnapshot.imagePrivacyLevel, .maskAll)
        XCTAssertEqual(maskedSnapshot.sublayers.first?.textAndInputPrivacyLevel, .maskAll)
        XCTAssertTrue(snapshot.sublayers[1].isPrivate)
        let allowedSnapshot = snapshot.sublayers[2]
        XCTAssertEqual(allowedSnapshot.textAndInputPrivacyLevel, .maskSensitiveInputs)
        XCTAssertEqual(allowedSnapshot.imagePrivacyLevel, .maskNonBundledOnly, "The code override is more restrictive")
    }

    // MARK: - Configuration

    func testConfigurationHasNoSelectorsByDefault() {
        XCTAssertEqual(SessionReplay.Configuration().privacySelectors, .none)
        let selectors = SessionReplay.PrivacySelectors(mask: ["m"])
        XCTAssertEqual(SessionReplay.Configuration(privacySelectors: selectors).privacySelectors, selectors)
    }

    func testObjcBridge() {
        let configuration = objc_SessionReplayConfiguration(
            replaySampleRate: 100,
            textAndInputPrivacyLevel: .maskAll,
            imagePrivacyLevel: .maskAll,
            touchPrivacyLevel: .hide
        )
        XCTAssertEqual(configuration.privacySelectors.mask, [])

        configuration.privacySelectors = objc_SessionReplayPrivacySelectors(hidden: ["h"], mask: ["m"], allow: ["a"])
        XCTAssertEqual(configuration._swift.privacySelectors, .init(hidden: ["h"], mask: ["m"], allow: ["a"]))

        let read = configuration.privacySelectors
        XCTAssertEqual(read.hidden, ["h"])
        XCTAssertEqual(read.mask, ["m"])
        XCTAssertEqual(read.allow, ["a"])

        // The selectors are immutable, like the other configuration values: changing them means assigning
        // new ones, which the configuration keeps.
        configuration.privacySelectors = objc_SessionReplayPrivacySelectors(hidden: read.hidden, mask: read.mask + ["n"], allow: [])
        XCTAssertEqual(configuration._swift.privacySelectors, .init(hidden: ["h"], mask: ["m", "n"], allow: []))
        XCTAssertEqual(objc_SessionReplayPrivacySelectors()._swift, .none)
    }

    func testObjcPrivacySelectorsAreReadOnlyFromObjectiveC() throws {
        // A writable property would let `config.privacySelectors.mask = @[...]` compile and silently change a copy.
        let cls: AnyClass = objc_SessionReplayPrivacySelectors.self
        for name in ["hidden", "mask", "allow"] {
            let property = try XCTUnwrap(class_getProperty(cls, name), "\(name) is exposed to Objective-C")
            let attributes = try XCTUnwrap(property_getAttributes(property).map { String(cString: $0) })
            XCTAssertTrue(attributes.split(separator: ",").contains("R"), "\(name) is read-only: \(attributes)")
        }
    }
}
#endif
