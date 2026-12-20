/*
 * Unless explicitly stated otherwise all files in this repository are licensed under the Apache License Version 2.0.
 * This product includes software developed at Datadog (https://www.datadoghq.com/).
 * Kubesense addition to the fork of dd-sdk-ios, see docs/UPSTREAM_SYNC.md.
 */

import XCTest
import TestUtilities
import KubesenseInternal
@testable import KubesenseRUM

class RUMEventSensitiveDataMaskingTests: XCTestCase {
    // swiftlint:disable:next implicitly_unwrapped_optional
    private var masker: SensitiveDataMasker!

    private let email = "john@acme.com"
    private let redactedEmail = "[REDACTED:email]"

    override func setUpWithError() throws {
        masker = try XCTUnwrap(SensitiveDataMasker.make(detectors: .defaults, patterns: []))
    }

    private func context() -> RUMEventAttributes {
        RUMEventAttributes(contextInfo: [
            "note": "mail \(email)",
            "nested": ["list": [email, "ok"]] as [String: [String]],
            "count": 42,
        ])
    }

    private func assertContextRedacted(_ context: RUMEventAttributes?, file: StaticString = #filePath, line: UInt = #line) throws {
        let json = try XCTUnwrap(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(XCTUnwrap(context))) as? [String: Any],
            file: file,
            line: line
        )
        XCTAssertEqual(json["note"] as? String, "mail \(redactedEmail)", file: file, line: line)
        XCTAssertEqual((json["nested"] as? [String: [String]])?["list"], [redactedEmail, "ok"], file: file, line: line)
        XCTAssertEqual(json["count"] as? Int, 42, file: file, line: line)
    }

    // MARK: - Fields

    func testItRedactsViewEventFields() throws {
        var event: RUMViewEvent = .mockRandom()
        event.view.name = "Profile \(email)"
        event.view.url = "app://profile?email=\(email)"
        event.view.referrer = "app://home/\(email)"
        event.view.performance = .init(lcp: .init(resourceUrl: "https://cdn.io/\(email)/a.png", timestamp: 1))
        event.context = context()
        event.usr = RUMUser(email: email, id: "user-\(email)", name: email, usrInfo: ["mail": email])

        let redacted = masker.redact(event)

        XCTAssertEqual(redacted.view.name, "Profile \(redactedEmail)")
        XCTAssertEqual(redacted.view.url, "app://profile?email=\(redactedEmail)")
        XCTAssertEqual(redacted.view.referrer, "app://home/\(redactedEmail)")
        XCTAssertEqual(redacted.view.performance?.lcp?.resourceUrl, "https://cdn.io/\(redactedEmail)/a.png")
        try assertContextRedacted(redacted.context)
        XCTAssertEqual(redacted.usr?.email, email, "`usr` is never masked")
        XCTAssertEqual(redacted.usr?.id, "user-\(email)")
        XCTAssertEqual(redacted.usr?.usrInfo["mail"] as? String, email)
        XCTAssertEqual(redacted.view.id, event.view.id)
        XCTAssertEqual(redacted.date, event.date)
    }

    func testItKeepsMissingFieldsMissing() {
        var event: RUMViewEvent = .mockRandom()
        event.view.name = nil
        event.view.referrer = nil
        event.view.performance = nil
        event.context = nil

        let redacted = masker.redact(event)

        XCTAssertNil(redacted.view.name)
        XCTAssertNil(redacted.view.referrer)
        XCTAssertNil(redacted.view.performance)
        XCTAssertNil(redacted.context)
    }

    func testItRedactsErrorEventFields() throws {
        var event: RUMErrorEvent = .mockRandom()
        event.view.url = "app://\(email)"
        event.error.message = "Failed for \(email)"
        event.error.stack = "at 4111 1111 1111 1111"
        event.error.handlingStack = "handled \(email)"
        event.error.resource = .init(method: .get, statusCode: 500, url: "https://api.io/u/\(email)")
        event.error.causes = [.init(message: "cause \(email)", source: .source, stack: "stack \(email)")]
        event.context = context()

        let redacted = masker.redact(event)

        XCTAssertEqual(redacted.view.url, "app://\(redactedEmail)")
        XCTAssertEqual(redacted.error.message, "Failed for \(redactedEmail)")
        XCTAssertEqual(redacted.error.stack, "at [REDACTED:credit-card]")
        XCTAssertEqual(redacted.error.handlingStack, "handled \(redactedEmail)")
        XCTAssertEqual(redacted.error.resource?.url, "https://api.io/u/\(redactedEmail)")
        XCTAssertEqual(redacted.error.causes?.first?.message, "cause \(redactedEmail)")
        XCTAssertEqual(redacted.error.causes?.first?.stack, "stack \(redactedEmail)")
        try assertContextRedacted(redacted.context)
        XCTAssertEqual(redacted.error.type, event.error.type)
        XCTAssertEqual(redacted.error.id, event.error.id)
    }

    func testItKeepsNativeCrashBacktracesIntact() throws {
        // A crash's `error.stack` and `error.threads[].stack` are native backtraces in the crash report
        // filter's format: frame index, binary name, addresses and a decimal offset. They carry no application
        // text, and symbolication needs them byte for byte, so no detector may match them.
        let backtrace = """
        0   libsystem_kernel.dylib              0x00000001e1b2f1d8 0x00000001e1b26000 + 37336
        1   Example                             0x0000000102f5ad58 0x0000000102f54000 + 27992
        2   Example                             0x0000000104a1c2f0 0x0000000102f54000 + 4111111111
        3   ??? 0x0000000000000000 0x0 + 0
        """
        let allDetectors = try XCTUnwrap(SensitiveDataMasker.make(detectors: .all, patterns: []))

        var event: RUMErrorEvent = .mockRandom()
        event.error.stack = backtrace
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(event)) as? [String: Any])
        var error = try XCTUnwrap(json["error"] as? [String: Any])
        error["threads"] = [["crashed": true, "name": "Thread 0", "stack": backtrace]]
        json["error"] = error
        event = try JSONDecoder().decode(RUMErrorEvent.self, from: JSONSerialization.data(withJSONObject: json))

        let redacted = allDetectors.redact(event)

        XCTAssertEqual(redacted.error.stack, backtrace)
        XCTAssertEqual(redacted.error.threads?.first?.stack, backtrace)
    }

    func testItRedactsResourceEventFields() throws {
        var event: RUMResourceEvent = .mockRandom()
        event.resource.url = "https://api.io/users?email=\(email)"
        event.resource.graphql = .init(operationType: .query, variables: #"{"email":"\#(email)"}"#)
        event.resource.request = .init(headers: .init(headersInfo: ["x-user": email]))
        event.resource.response = .init(headers: .init(headersInfo: ["x-card": "4111111111111111"]))
        event.context = context()

        let redacted = masker.redact(event)

        XCTAssertEqual(redacted.resource.url, "https://api.io/users?email=\(redactedEmail)")
        XCTAssertEqual(redacted.resource.graphql?.variables, #"{"email":"\#(redactedEmail)"}"#)
        XCTAssertEqual(redacted.resource.request?.headers?.headersInfo, ["x-user": redactedEmail])
        XCTAssertEqual(redacted.resource.response?.headers?.headersInfo, ["x-card": "[REDACTED:credit-card]"])
        try assertContextRedacted(redacted.context)
        XCTAssertEqual(redacted.resource.duration, event.resource.duration)
    }

    func testItRedactsActionEventFields() throws {
        var event: RUMActionEvent = .mockAny()
        event.action.target = .init(name: "Send to \(email)")
        event.context = context()

        let redacted = masker.redact(event)

        XCTAssertEqual(redacted.action.target?.name, "Send to \(redactedEmail)")
        try assertContextRedacted(redacted.context)
        XCTAssertEqual(redacted.action.type, event.action.type)
    }

    func testItRedactsLongTaskEventCommonFields() throws {
        var event: RUMLongTaskEvent = .mockRandom()
        event.view.name = email
        event.context = context()

        let redacted = masker.redactRUMEvent(event)

        XCTAssertEqual(redacted.view.name, redactedEmail)
        try assertContextRedacted(redacted.context)
        XCTAssertEqual(redacted.longTask.duration, event.longTask.duration)
    }

    func testItRedactsOperationStepVitalCommonFields() throws {
        var event: RUMVitalOperationStepEvent = .mockRandom()
        event.view.name = "Checkout \(email)"
        event.view.url = "app://checkout?email=\(email)"
        event.view.referrer = "app://cart/\(email)"
        event.context = context()
        event.usr = RUMUser(email: email, id: "user", name: email, usrInfo: [:])

        let redacted = masker.redactRUMEvent(event)

        XCTAssertEqual(redacted.view.name, "Checkout \(redactedEmail)")
        XCTAssertEqual(redacted.view.url, "app://checkout?email=\(redactedEmail)")
        XCTAssertEqual(redacted.view.referrer, "app://cart/\(redactedEmail)")
        try assertContextRedacted(redacted.context)
        XCTAssertEqual(redacted.usr?.email, email, "`usr` is never masked")
        XCTAssertEqual(redacted.view.id, event.view.id)
        XCTAssertEqual(redacted.vital, event.vital)
    }

    func testItRedactsAppLaunchVitalCommonFields() throws {
        var event: RUMVitalAppLaunchEvent = .mockRandom()
        event.view.url = "app://launch/\(email)"
        event.context = context()

        let redacted = masker.redactRUMEvent(event)

        XCTAssertEqual(redacted.view.url, "app://launch/\(redactedEmail)")
        try assertContextRedacted(redacted.context)
        XCTAssertEqual(redacted.vital, event.vital)
    }

    func testItRedactsDurationVitalCommonFields() throws {
        var event: RUMVitalDurationEvent = .mockRandom()
        event.view.name = email
        event.context = context()

        let redacted = masker.redactRUMEvent(event)

        XCTAssertEqual(redacted.view.name, redactedEmail)
        try assertContextRedacted(redacted.context)
        XCTAssertEqual(redacted.vital, event.vital)
    }

    func testItRedactsTimeseriesEventCommonFields() throws {
        let view = RUMTimeseriesCpuEvent.View(id: "view-id", name: email, referrer: email, url: "app://\(email)")
        let cpu = RUMTimeseriesCpuEvent(
            kubesense: .init(),
            application: .init(id: "app"),
            context: context(),
            date: 1,
            session: .init(id: "session", type: .user),
            timeseries: .init(data: .init(timestamps: [1], values: .init(cpuUsage: [0.5])), end: 2, id: "ts", start: 1),
            view: view
        )
        let memory = RUMTimeseriesMemoryEvent(
            kubesense: .init(),
            application: .init(id: "app"),
            context: context(),
            date: 1,
            session: .init(id: "session", type: .user),
            timeseries: .init(
                data: .init(timestamps: [1], values: .init(memoryFootprint: [1], memoryPercent: [0.1])),
                end: 2,
                id: "ts",
                start: 1
            ),
            view: .init(id: "view-id", name: email, referrer: email, url: "app://\(email)")
        )

        let redactedCPU = masker.redactRUMEvent(cpu)
        let redactedMemory = masker.redactRUMEvent(memory)

        XCTAssertEqual(redactedCPU.view?.name, redactedEmail)
        XCTAssertEqual(redactedCPU.view?.referrer, redactedEmail)
        XCTAssertEqual(redactedCPU.view?.url, "app://\(redactedEmail)")
        try assertContextRedacted(redactedCPU.context)
        XCTAssertEqual(redactedCPU.timeseries, cpu.timeseries)
        XCTAssertEqual(redactedMemory.view?.name, redactedEmail)
        XCTAssertEqual(redactedMemory.view?.url, "app://\(redactedEmail)")
        try assertContextRedacted(redactedMemory.context)
        XCTAssertEqual(redactedMemory.timeseries, memory.timeseries)
    }

    func testItRedactsTheContextOfEventsWithoutView() throws {
        let event = RUMTimeseriesCpuEvent(
            kubesense: .init(),
            application: .init(id: "app"),
            context: context(),
            date: 1,
            session: .init(id: "session", type: .user),
            timeseries: .init(data: .init(timestamps: [1], values: .init(cpuUsage: [0.5])), end: 2, id: "ts", start: 1)
        )

        let redacted = masker.redactRUMEvent(event)

        XCTAssertNil(redacted.view)
        try assertContextRedacted(redacted.context)
    }

    func testItLeavesOtherValuesUntouched() {
        let value = ["message": email]
        XCTAssertEqual(masker.redactRUMEvent(value), value)
    }

    // MARK: - Write path

    func testTheFeatureScopeMasksEventsWrittenAfterTheEventMappers() throws {
        let core = PassthroughCoreMock()
        let scope = SensitiveDataMaskingFeatureScope(base: core, masker: masker)
        var event: RUMErrorEvent = .mockRandom()
        event.error.message = "Failed for \(email)"

        scope.eventWriteContext { _, writer in
            writer.write(value: event)
            writer.write(value: ["telemetry": self.email])
        }

        let written = core.events(ofType: RUMErrorEvent.self)
        XCTAssertEqual(written.count, 1)
        XCTAssertEqual(written.first?.error.message, "Failed for \(redactedEmail)")
        XCTAssertEqual(core.events(ofType: [String: String].self).first, ["telemetry": email])
    }

    func testRUMFeatureMasksEventsOnlyWhenTheCoreHasAMasker() throws {
        let maskingCore = PassthroughCoreMock()
        maskingCore.sensitiveDataMasker = masker
        let masking = try RUMFeature(in: maskingCore, configuration: .mockAny())
        XCTAssertTrue(masking.monitor.featureScope is SensitiveDataMaskingFeatureScope)

        let plainCore = PassthroughCoreMock()
        let plain = try RUMFeature(in: plainCore, configuration: .mockAny())
        XCTAssertFalse(plain.monitor.featureScope is SensitiveDataMaskingFeatureScope)
    }
}
