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
@testable import KubesenseSessionReplay

class SensitiveDataMaskerWireframesTests: XCTestCase {
    private let masker = SensitiveDataMasker.make(detectors: .defaults, patterns: [])! // swiftlint:disable:this force_unwrapping
    private let email = "jane.doe@example.com"
    private let card = "4111 1111 1111 1111"

    private var texts: (SRWireframe) -> String? = { wireframe in
        guard case .textWireframe(let value) = wireframe else {
            return nil
        }
        return value.text
    }

    func testItCensorsTheTextOfTextWireframesOnly() {
        // Given
        let builder = WireframesBuilder()
        let wireframes = [
            builder.createTextWireframe(id: 1, frame: .mockAny(), clip: .mockAny(), text: "Mail \(email) or pay with \(card)"),
            builder.createTextWireframe(id: 2, frame: .mockAny(), clip: .mockAny(), text: "Nothing to see"),
            builder.createShapeWireframe(id: 3, frame: .mockAny(), clip: .mockAny()),
        ]

        // When
        let censored = masker.censorText(in: wireframes)

        // Then
        XCTAssertEqual(censored.compactMap(texts), [
            "Mail xxxxxxxxxxxxxxxxxxxx or pay with xxxx xxxx xxxx xxxx",
            "Nothing to see",
        ])
        guard case .shapeWireframe = censored[2] else {
            return XCTFail("Other wireframes are kept as they are")
        }
        XCTAssertEqual(censored.map(\.id), [1, 2, 3])
    }

    func testTextAlreadyMaskedByPrivacyIsUnchanged() {
        let builder = WireframesBuilder()
        let masked = builder.createTextWireframe(id: 1, frame: .mockAny(), clip: .mockAny(), text: "xxxx xxxxxxx")

        XCTAssertEqual(masker.censorText(in: [masked]).compactMap(texts), ["xxxx xxxxxxx"])
    }

    // MARK: - View tree pipeline

    func testTheSnapshotProcessorCensorsRecordedText() throws {
        // Given
        let label = UILabel(frame: CGRect(x: 0, y: 0, width: 300, height: 40))
        label.text = "Contact \(email)"
        let root = UIView(frame: CGRect(x: 0, y: 0, width: 300, height: 100))
        root.addSubview(label)

        let core = PassthroughCoreMock()
        let processor = SnapshotProcessor(
            queue: NoQueue(),
            recordWriter: RecordWriterMock(),
            resourceProcessor: ResourceProcessorSpy(),
            srContextPublisher: SRContextPublisher(core: core),
            telemetry: TelemetryMock(),
            sensitiveDataMasker: masker
        )
        var wireframes: [SRWireframe] = []
        processor.interceptWireframes = { wireframes = $0 }

        let snapshot = ViewTreeSnapshotBuilder(additionalNodeRecorders: [], core: core, featureFlags: .defaults)
            .createSnapshot(
                of: root,
                with: .init(
                    textAndInputPrivacy: .maskSensitiveInputs,
                    imagePrivacy: .maskNone,
                    touchPrivacy: .show,
                    rumContext: .mockAny(),
                    date: Date()
                )
            )

        // When
        processor.process(viewTreeSnapshot: snapshot, touchSnapshot: nil)

        // Then
        XCTAssertEqual(wireframes.compactMap(texts), ["Contact xxxxxxxxxxxxxxxxxxxx"])
    }

    func testWithoutAMaskerTheSnapshotProcessorKeepsRecordedText() throws {
        // Given
        let label = UILabel(frame: CGRect(x: 0, y: 0, width: 300, height: 40))
        label.text = "Contact \(email)"
        let root = UIView(frame: CGRect(x: 0, y: 0, width: 300, height: 100))
        root.addSubview(label)

        let core = PassthroughCoreMock()
        let processor = SnapshotProcessor(
            queue: NoQueue(),
            recordWriter: RecordWriterMock(),
            resourceProcessor: ResourceProcessorSpy(),
            srContextPublisher: SRContextPublisher(core: core),
            telemetry: TelemetryMock()
        )
        var wireframes: [SRWireframe] = []
        processor.interceptWireframes = { wireframes = $0 }

        let snapshot = ViewTreeSnapshotBuilder(additionalNodeRecorders: [], core: core, featureFlags: .defaults)
            .createSnapshot(
                of: root,
                with: .init(
                    textAndInputPrivacy: .maskSensitiveInputs,
                    imagePrivacy: .maskNone,
                    touchPrivacy: .show,
                    rumContext: .mockAny(),
                    date: Date()
                )
            )

        // When
        processor.process(viewTreeSnapshot: snapshot, touchSnapshot: nil)

        // Then
        XCTAssertEqual(wireframes.compactMap(texts), ["Contact \(email)"])
    }

    // MARK: - Layer tree pipeline

    @MainActor
    func testTheLayerSnapshotProcessorCensorsRecordedText() throws {
        // Given
        let label = UILabel(frame: CGRect(x: 0, y: 0, width: 300, height: 40))
        label.text = "Card \(card)"
        let root = UIView(frame: CGRect(x: 0, y: 0, width: 300, height: 100))
        root.addSubview(label)

        let core = PassthroughCoreMock()
        let recordWriter = RecordWriterMock()
        let processor = LayerSnapshotProcessor(
            queue: NoQueue(),
            recordWriter: recordWriter,
            resourceProcessor: ResourceProcessorSpy(),
            replayContextPublisher: SRContextPublisher(core: core),
            heatmapIdentifierRegistry: nil,
            telemetry: TelemetryMock(),
            sensitiveDataMasker: masker
        )
        let layerSnapshot = try XCTUnwrap(
            CALayerSnapshot(from: root.layer, in: .init(textAndInputPrivacyLevel: .maskSensitiveInputs, imagePrivacyLevel: .maskNone))
        )

        // When
        processor.process(
            layerTreeSnapshot: .mockWith(root: layerSnapshot),
            imageSnapshots: .init(),
            touchSnapshot: nil
        )

        // Then
        let wireframes: [SRWireframe] = recordWriter.records.flatMap(\.records).flatMap { record -> [SRWireframe] in
            guard case .fullSnapshotRecord(let value) = record else {
                return []
            }
            return value.data.wireframes
        }
        XCTAssertEqual(wireframes.compactMap(texts), ["Card xxxx xxxx xxxx xxxx"])
    }
}

private final class RecordWriterMock: RecordWriting {
    var records: [EnrichedRecord] = []

    func write(nextRecord: EnrichedRecord) {
        records.append(nextRecord)
    }
}
#endif
