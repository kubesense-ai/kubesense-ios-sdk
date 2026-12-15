/*
 * Unless explicitly stated otherwise all files in this repository are licensed under the Apache License Version 2.0.
 * This product includes software developed at Datadog (https://www.datadoghq.com/).
 * Kubesense addition to the fork of dd-sdk-ios, see docs/UPSTREAM_SYNC.md.
 */

#if os(iOS)
import Foundation
import KubesenseInternal

extension SensitiveDataMasker {
    /// Censors sensitive data (see `SensitiveDataMasker.censor(_:)`) in the text of every text wireframe.
    ///
    /// Both recording pipelines produce all recorded text as text wireframes, so this is the one place
    /// replay text is censored. Text that a privacy level already masked contains nothing to censor.
    func censorText(in wireframes: [SRWireframe]) -> [SRWireframe] {
        wireframes.map { wireframe in
            guard case .textWireframe(var value) = wireframe else {
                return wireframe
            }
            value.text = censor(value.text)
            return .textWireframe(value: value)
        }
    }
}
#endif
