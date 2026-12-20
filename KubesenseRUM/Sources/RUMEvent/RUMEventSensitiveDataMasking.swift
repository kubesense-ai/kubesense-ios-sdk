/*
 * Unless explicitly stated otherwise all files in this repository are licensed under the Apache License Version 2.0.
 * This product includes software developed at Datadog (https://www.datadoghq.com/).
 * Kubesense addition to the fork of dd-sdk-ios, see docs/UPSTREAM_SYNC.md.
 */

import Foundation
import KubesenseInternal

// MARK: - Event fields

/// Redacts the RUM event fields that carry free text the application controls, like the browser SDK's
/// `maskSensitiveEventFields`. Identifiers, timings and enumerations are left alone, and so are `usr` and
/// `account`, which the application sets on purpose to identify who the event belongs to. A missing field
/// stays missing.
extension SensitiveDataMasker {
    func redact(_ event: RUMViewEvent) -> RUMViewEvent {
        var event = event
        event.view.name = event.view.name.map { redact($0) }
        event.view.url = redact(event.view.url)
        event.view.referrer = event.view.referrer.map { redact($0) }
        if let resourceUrl = event.view.performance?.lcp?.resourceUrl {
            event.view.performance?.lcp?.resourceUrl = redact(resourceUrl)
        }
        event.context = redact(event.context)
        return event
    }

    func redact(_ event: RUMViewUpdateEvent) -> RUMViewUpdateEvent {
        var event = event
        event.view.name = event.view.name.map { redact($0) }
        event.view.url = redact(event.view.url)
        event.view.referrer = event.view.referrer.map { redact($0) }
        if let resourceUrl = event.view.performance?.lcp?.resourceUrl {
            event.view.performance?.lcp?.resourceUrl = redact(resourceUrl)
        }
        event.context = redact(event.context)
        return event
    }

    func redact(_ event: RUMErrorEvent) -> RUMErrorEvent {
        var event = event
        event.view.name = event.view.name.map { redact($0) }
        event.view.url = redact(event.view.url)
        event.view.referrer = event.view.referrer.map { redact($0) }
        event.error.message = redact(event.error.message)
        event.error.stack = event.error.stack.map { redact($0) }
        event.error.handlingStack = event.error.handlingStack.map { redact($0) }
        if let url = event.error.resource?.url {
            event.error.resource?.url = redact(url)
        }
        event.error.causes = event.error.causes?.map { cause in
            var cause = cause
            cause.message = redact(cause.message)
            cause.stack = cause.stack.map { redact($0) }
            return cause
        }
        // `error.threads[].stack` is left alone. Unlike Android, where a crashed thread's stack starts with the
        // exception message, every thread stack here is a native backtrace (crashes, App Hangs): frame index,
        // binary name and addresses, with no application text.
        event.context = redact(event.context)
        return event
    }

    func redact(_ event: RUMResourceEvent) -> RUMResourceEvent {
        var event = event
        event.view.name = event.view.name.map { redact($0) }
        event.view.url = redact(event.view.url)
        event.view.referrer = event.view.referrer.map { redact($0) }
        event.resource.url = redact(event.resource.url)
        if let variables = event.resource.graphql?.variables {
            event.resource.graphql?.variables = redact(variables)
        }
        if let headers = event.resource.request?.headers?.headersInfo {
            event.resource.request?.headers?.headersInfo = headers.mapValues { redact($0) }
        }
        if let headers = event.resource.response?.headers?.headersInfo {
            event.resource.response?.headers?.headersInfo = headers.mapValues { redact($0) }
        }
        event.context = redact(event.context)
        return event
    }

    func redact(_ event: RUMActionEvent) -> RUMActionEvent {
        var event = event
        event.view.name = event.view.name.map { redact($0) }
        event.view.url = redact(event.view.url)
        event.view.referrer = event.view.referrer.map { redact($0) }
        if let name = event.action.target?.name {
            event.action.target?.name = redact(name)
        }
        event.context = redact(event.context)
        return event
    }

    func redact(_ event: RUMLongTaskEvent) -> RUMLongTaskEvent {
        var event = event
        event.view.name = event.view.name.map { redact($0) }
        event.view.url = redact(event.view.url)
        event.view.referrer = event.view.referrer.map { redact($0) }
        event.context = redact(event.context)
        return event
    }

    private func redact(_ context: RUMEventAttributes?) -> RUMEventAttributes? {
        guard var context, !context.contextInfo.isEmpty else {
            return context
        }
        context.contextInfo = redact(attributes: context.contextInfo)
        return context
    }

    /// Redacts the event if it is one of the RUM event types with free-text fields; any other value (telemetry,
    /// Web View events, which the browser SDK already masked, ...) is returned as it is.
    func redactRUMEvent<T>(_ value: T) -> T {
        let redacted: Any
        switch value {
        case let event as RUMViewEvent: redacted = redact(event)
        case let event as RUMViewUpdateEvent: redacted = redact(event)
        case let event as RUMErrorEvent: redacted = redact(event)
        case let event as RUMResourceEvent: redacted = redact(event)
        case let event as RUMActionEvent: redacted = redact(event)
        case let event as RUMLongTaskEvent: redacted = redact(event)
        default: return value
        }
        return (redacted as? T) ?? value
    }
}

// MARK: - Write path

/// Wraps the RUM feature scope so that every event RUM writes is masked just before it reaches storage.
///
/// This is the single point every RUM event passes through after the application's event mappers: the RUM
/// monitor scopes, crash reports, fatal App Hangs, watchdog terminations and the vitals all write through
/// the feature scope's writer. Masking here also covers values a mapper added.
internal struct SensitiveDataMaskingFeatureScope: FeatureScope {
    let base: FeatureScope
    let masker: SensitiveDataMasker

    func eventWriteContext(bypassConsent: Bool, _ block: @escaping (KubesenseContext, Writer) -> Void) {
        let masker = self.masker
        base.eventWriteContext(bypassConsent: bypassConsent) { context, writer in
            block(context, SensitiveDataMaskingWriter(base: writer, masker: masker))
        }
    }

    func context(_ block: @escaping (KubesenseContext) -> Void) {
        base.context(block)
    }

    var dataStore: DataStore { base.dataStore }

    var telemetry: Telemetry { base.telemetry }

    func send(message: FeatureMessage, else fallback: @escaping () -> Void) {
        base.send(message: message, else: fallback)
    }

    func set<Context>(context: @escaping () -> Context?) where Context: AdditionalContext {
        base.set(context: context)
    }

    func set(anonymousId: String?) {
        base.set(anonymousId: anonymousId)
    }
}

/// Masks RUM events before handing them to the core's writer.
internal struct SensitiveDataMaskingWriter: Writer {
    let base: Writer
    let masker: SensitiveDataMasker

    func write<T: Encodable, M: Encodable>(value: T, metadata: M?, completion: @escaping CompletionHandler) {
        base.write(value: masker.redactRUMEvent(value), metadata: metadata, completion: completion)
    }
}
