/*
 * Unless explicitly stated otherwise all files in this repository are licensed under the Apache License Version 2.0.
 * This product includes software developed at Datadog (https://www.datadoghq.com/).
 * Kubesense addition to the fork of dd-sdk-ios, see docs/UPSTREAM_SYNC.md.
 */

import XCTest
import TestUtilities
import KubesenseInternal
@testable import KubesenseLogs

class LogEventSensitiveDataMaskingTests: XCTestCase {
    // swiftlint:disable:next implicitly_unwrapped_optional
    private var masker: SensitiveDataMasker!

    private let email = "john@acme.com"
    private let redactedEmail = "[REDACTED:email]"

    override func setUpWithError() throws {
        masker = try XCTUnwrap(SensitiveDataMasker.make(detectors: .defaults, patterns: []))
    }

    private func buildLog(with builder: LogEventBuilder, context: KubesenseContext = .mockAny()) throws -> LogEvent {
        var built: LogEvent?
        let order: [String: Encodable] = ["contacts": [email], "total": 12]
        let userAttributes: [String: Encodable] = ["customer": email, "order": AnyEncodable(order), "count": 3]
        let internalAttributes: [String: Encodable] = ["internal": email]
        builder.createLogEvent(
            date: .mockAny(),
            level: .error,
            message: "Payment failed for \(email)",
            error: KubesenseError(type: "PaymentError", message: "card 4111 1111 1111 1111 declined", stack: "at pay(\(email))"),
            errorFingerprint: "fingerprint-\(email)",
            binaryImages: nil,
            attributes: .mockWith(
                userAttributes: userAttributes,
                internalAttributes: internalAttributes
            ),
            tags: ["tag:\(email)"],
            context: context,
            threadName: "main",
            callback: { built = $0 }
        )
        return try XCTUnwrap(built)
    }

    func testItRedactsMessageErrorAndCustomAttributes() throws {
        let builder = LogEventBuilder(
            service: "service",
            loggerName: "logger",
            networkInfoEnabled: false,
            eventMapper: nil,
            sensitiveDataMasker: masker
        )
        let context: KubesenseContext = .mockWith(userInfo: .init(id: "id-\(email)", name: nil, email: email, extraInfo: [:]))

        let log = try buildLog(with: builder, context: context)

        XCTAssertEqual(log.message, "Payment failed for \(redactedEmail)")
        XCTAssertEqual(log.error?.message, "card [REDACTED:credit-card] declined")
        XCTAssertEqual(log.error?.stack, "at pay(\(redactedEmail))")
        XCTAssertEqual(log.error?.kind, "PaymentError")
        XCTAssertEqual(log.attributes.userAttributes["customer"] as? String, redactedEmail)
        XCTAssertEqual(log.attributes.userAttributes["count"] as? Int, 3)
        let order = try JSONSerialization.jsonObject(
            with: JSONEncoder().encode(AnyEncodable(log.attributes.userAttributes["order"]))
        ) as? [String: Any]
        XCTAssertEqual(order?["contacts"] as? [String], [redactedEmail])
        XCTAssertEqual(order?["total"] as? Int, 12)

        // Reserved and SDK-internal values are never masked.
        XCTAssertEqual(log.attributes.internalAttributes?["internal"] as? String, email)
        XCTAssertEqual(log.userInfo.email, email)
        XCTAssertEqual(log.userInfo.id, "id-\(email)")
        XCTAssertEqual(log.tags, ["tag:\(email)"])
        XCTAssertEqual(log.error?.fingerprint, "fingerprint-\(email)")
    }

    func testItRedactsAfterTheEventMapper() throws {
        let builder = LogEventBuilder(
            service: "service",
            loggerName: "logger",
            networkInfoEnabled: false,
            eventMapper: SyncLogEventMapper { log in
                var log = log
                log.message += " (reported by \(self.email))"
                return log
            },
            sensitiveDataMasker: masker
        )

        let log = try buildLog(with: builder)

        XCTAssertEqual(log.message, "Payment failed for \(redactedEmail) (reported by \(redactedEmail))")
    }

    func testWithoutMaskerItSendsLogsUnchanged() throws {
        let builder = LogEventBuilder(service: "service", loggerName: "logger", networkInfoEnabled: false, eventMapper: nil)

        let log = try buildLog(with: builder)

        XCTAssertEqual(log.message, "Payment failed for \(email)")
        XCTAssertEqual(log.attributes.userAttributes["customer"] as? String, email)
    }

    func testRemoteLoggerUsesTheMaskerOfItsConfiguration() throws {
        let core = PassthroughCoreMock()
        var configuration: RemoteLogger.Configuration = .mockAny()
        configuration.sensitiveDataMasker = masker
        let logger = RemoteLogger(
            featureScope: core,
            globalAttributes: .mockAny(),
            configuration: configuration,
            dateProvider: RelativeDateProvider(),
            rumContextIntegration: false,
            activeSpanIntegration: false,
            backtraceReporter: BacktraceReporterMock()
        )

        logger.info("Hello \(email)", attributes: ["who": email])

        let log: LogEvent = try XCTUnwrap(core.events().last)
        XCTAssertEqual(log.message, "Hello \(redactedEmail)")
        XCTAssertEqual(log.attributes.userAttributes["who"] as? String, redactedEmail)
    }

    func testLogMessageReceiverUsesTheMaskerOfTheCore() throws {
        let expectation = expectation(description: "Send log")
        let core = PassthroughCoreMock(context: .mockAny(), messageReceiver: LogMessageReceiver.mockAny())
        core.sensitiveDataMasker = masker
        core.onEventWriteContext = { _ in expectation.fulfill() }

        core.send(
            message: .payload(
                LogMessage(
                    logger: "logger",
                    service: nil,
                    date: .mockAny(),
                    message: "Hello \(email)",
                    error: nil,
                    level: .info,
                    thread: "main",
                    networkInfoEnabled: nil,
                    userAttributes: ["who": email],
                    internalAttributes: nil
                )
            )
        )

        waitForExpectations(timeout: 0.5)
        let log: LogEvent = try XCTUnwrap(core.events().last)
        XCTAssertEqual(log.message, "Hello \(redactedEmail)")
        XCTAssertEqual(log.attributes.userAttributes["who"] as? String, redactedEmail)
    }
}
