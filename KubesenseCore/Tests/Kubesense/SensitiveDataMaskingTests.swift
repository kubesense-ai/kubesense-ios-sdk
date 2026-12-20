/*
 * Unless explicitly stated otherwise all files in this repository are licensed under the Apache License Version 2.0.
 * This product includes software developed at Datadog (https://www.datadoghq.com/).
 * Kubesense addition to the fork of dd-sdk-ios, see docs/UPSTREAM_SYNC.md.
 */

import XCTest
import KubesenseInternal
@_spi(objc)
@testable import KubesenseCore

class SensitiveDataMaskingTests: XCTestCase {
    private let text = "jane@example.com, +44 20 7946 0958, 4111 1111 1111 1111, Acme Corp"

    private func remote(_ json: String) -> RemoteConfigDocument {
        .parse(Data(json.utf8))
    }

    func testItIsOnByDefaultWithEmailAndCreditCard() throws {
        XCTAssertNil(Kubesense.Configuration(clientToken: "token", env: "env").sensitiveDataMasking.detectors)

        let masker = try XCTUnwrap(SensitiveDataMasking.default.makeMasker(remoteConfigDocument: .empty))

        XCTAssertEqual(
            masker.redact(text),
            "[REDACTED:email], +44 20 7946 0958, [REDACTED:credit-card], Acme Corp"
        )
    }

    func testDisabledBuildsNoMasker() {
        XCTAssertNil(SensitiveDataMasking.disabled.makeMasker(remoteConfigDocument: .empty))
    }

    func testPatternsAndDetectorsAreApplied() throws {
        let masking = SensitiveDataMasking(
            detectors: [.phone],
            patterns: ["acme corp", .regex(try NSRegularExpression(pattern: "jane"))]
        )
        let masker = try XCTUnwrap(masking.makeMasker(remoteConfigDocument: .empty))

        XCTAssertEqual(
            masker.redact(text),
            "[REDACTED]@example.com, [REDACTED:phone], 4111 1111 1111 1111, [REDACTED]"
        )
    }

    func testRemoteDetectorsAreAddedToTheDefaults() throws {
        let document = remote(#"{"rum": {"sensitiveDataMasking": {"detectors": ["phone", "unknown"]}}}"#)
        let masker = try XCTUnwrap(SensitiveDataMasking.default.makeMasker(remoteConfigDocument: document))

        XCTAssertEqual(
            masker.redact(text),
            "[REDACTED:email], [REDACTED:phone], [REDACTED:credit-card], Acme Corp"
        )
    }

    func testRemoteDetectorsTurnMaskingOnWhenDisabledInCode() throws {
        let document = remote(#"{"rum": {"sensitiveDataMasking": {"detectors": ["phone"]}}}"#)
        let masker = try XCTUnwrap(SensitiveDataMasking.disabled.makeMasker(remoteConfigDocument: document))

        XCTAssertEqual(masker.redact(text), "jane@example.com, [REDACTED:phone], 4111 1111 1111 1111, Acme Corp")
    }

    func testRemoteConfigurationWithoutKnownDetectorsChangesNothing() {
        let unknown = remote(#"{"rum": {"sensitiveDataMasking": {"detectors": ["unknown"]}}}"#)
        let malformed = remote(#"{"rum": {"sensitiveDataMasking": {"detectors": "phone"}}}"#)

        XCTAssertNil(SensitiveDataMasking.disabled.makeMasker(remoteConfigDocument: unknown))
        XCTAssertNil(SensitiveDataMasking.disabled.makeMasker(remoteConfigDocument: malformed))
    }

    // MARK: - Objective-C

    func testObjcBridge() throws {
        let configuration = objc_Configuration(clientToken: "token", env: "env")
        XCTAssertNil(configuration.sensitiveDataMasking.detectors)

        let regex = try NSRegularExpression(pattern: "ACC-[0-9]{8}")
        configuration.sensitiveDataMasking = objc_SensitiveDataMasking(
            detectors: ["phone", "unknown"],
            patterns: ["acme corp", regex, 42]
        )

        XCTAssertEqual(configuration.sdkConfiguration.sensitiveDataMasking.detectors, [.phone])
        XCTAssertEqual(configuration.sensitiveDataMasking.detectors, ["phone"])
        let patterns = configuration.sensitiveDataMasking.patterns
        XCTAssertEqual(patterns.count, 2)
        XCTAssertEqual(patterns.first as? String, "acme corp")
        XCTAssertTrue(patterns.last as? NSRegularExpression === regex)

        configuration.sensitiveDataMasking = objc_SensitiveDataMasking(detectors: ["all"], patterns: [])
        XCTAssertEqual(configuration.sdkConfiguration.sensitiveDataMasking.detectors, SensitiveDataDetector.all)
        configuration.sensitiveDataMasking = objc_SensitiveDataMasking(detectors: ["phone", "all"], patterns: [])
        XCTAssertEqual(configuration.sdkConfiguration.sensitiveDataMasking.detectors, SensitiveDataDetector.all)
        XCTAssertEqual(configuration.sensitiveDataMasking.detectors, SensitiveDataDetector.allCases.map(\.rawValue))

        configuration.sensitiveDataMasking = .disabled()
        XCTAssertEqual(configuration.sdkConfiguration.sensitiveDataMasking.detectors, [])
        configuration.sensitiveDataMasking = .defaultMasking()
        XCTAssertNil(configuration.sdkConfiguration.sensitiveDataMasking.detectors)
    }
}
