/*
 * Unless explicitly stated otherwise all files in this repository are licensed under the Apache License Version 2.0.
 * This product includes software developed at Datadog (https://www.datadoghq.com/).
 * Kubesense addition to the fork of dd-sdk-ios, see docs/UPSTREAM_SYNC.md.
 */

import Foundation
import KubesenseInternal

extension LogEventBuilder {
    /// Hands the log to the application's mapper, then masks sensitive values in what the mapper returns, so
    /// values the mapper adds are masked too. Without a masker, the log goes through the mapper only.
    func mapAndMask(_ log: LogEvent, callback: @escaping (LogEvent) -> Void) {
        guard let masker = sensitiveDataMasker else {
            eventMapper?.map(event: log, callback: callback) ?? callback(log)
            return
        }
        eventMapper?.map(event: log) { callback(masker.redact($0)) } ?? callback(masker.redact(log))
    }
}

extension SensitiveDataMasker {
    /// Redacts the log fields that carry free text: the message, the error message and stack, and the custom
    /// attributes the application attached (deeply). Reserved attributes (service, status, date, tags, logger,
    /// `usr`, account, ids, network info) and the SDK's internal attributes are never touched.
    func redact(_ log: LogEvent) -> LogEvent {
        var log = log
        log.message = redact(log.message)
        if var error = log.error {
            error.message = error.message.map { redact($0) }
            error.stack = error.stack.map { redact($0) }
            log.error = error
        }
        if !log.attributes.userAttributes.isEmpty {
            log.attributes.userAttributes = redact(attributes: log.attributes.userAttributes)
        }
        return log
    }
}
