/*
 * Unless explicitly stated otherwise all files in this repository are licensed under the Apache License Version 2.0.
 * This product includes software developed at Datadog (https://www.datadoghq.com/).
 * Kubesense addition to the fork of dd-sdk-ios, see docs/UPSTREAM_SYNC.md.
 */

import Foundation
import KubesenseInternal

// MARK: - Event fields

/// Redacts the RUM event fields that carry free text the application controls, like the browser SDK's
/// `maskSensitiveEventFields`. Every event type gets the common fields (`view.name`, `view.url`, `view.referrer`
/// and `context`); views, errors, resources and actions also get their own. Identifiers, timings and
/// enumerations are left alone, and so are `usr` and `account`, which the application sets on purpose to
/// identify who the event belongs to. A missing field stays missing.
extension SensitiveDataMasker {
    func redact(_ event: RUMViewEvent) -> RUMViewEvent {
        var event = redactCommonFields(of: event)
        if let resourceUrl = event.view.performance?.lcp?.resourceUrl {
            event.view.performance?.lcp?.resourceUrl = redact(resourceUrl)
        }
        return event
    }

    func redact(_ event: RUMViewUpdateEvent) -> RUMViewUpdateEvent {
        var event = redactCommonFields(of: event)
        if let resourceUrl = event.view.performance?.lcp?.resourceUrl {
            event.view.performance?.lcp?.resourceUrl = redact(resourceUrl)
        }
        return event
    }

    func redact(_ event: RUMErrorEvent) -> RUMErrorEvent {
        var event = redactCommonFields(of: event)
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
        return event
    }

    func redact(_ event: RUMResourceEvent) -> RUMResourceEvent {
        var event = redactCommonFields(of: event)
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
        return event
    }

    func redact(_ event: RUMActionEvent) -> RUMActionEvent {
        var event = redactCommonFields(of: event)
        if let name = event.action.target?.name {
            event.action.target?.name = redact(name)
        }
        return event
    }

    /// Redacts the fields every RUM event type has: `view.name`, `view.url`, `view.referrer` and `context`.
    /// This is all there is to mask in long tasks, vitals and time series.
    func redactCommonFields<Event: SensitiveDataMaskableEvent>(of event: Event) -> Event {
        var event = event
        event.view.redactFreeText(with: self)
        if var context = event.context, !context.contextInfo.isEmpty {
            context.contextInfo = redact(attributes: context.contextInfo)
            event.context = context
        }
        return event
    }

    /// Redacts the event if it is one of the RUM event types; any other value (telemetry, Web View events,
    /// which the browser SDK already masked, ...) is returned as it is.
    func redactRUMEvent<T>(_ value: T) -> T {
        let redacted: Any
        switch value {
        case let event as RUMViewEvent: redacted = redact(event)
        case let event as RUMViewUpdateEvent: redacted = redact(event)
        case let event as RUMErrorEvent: redacted = redact(event)
        case let event as RUMResourceEvent: redacted = redact(event)
        case let event as RUMActionEvent: redacted = redact(event)
        // Long tasks, vitals and time series: see the conformances below.
        case let event as any SensitiveDataMaskableEvent: redacted = redactCommonFields(of: event)
        default: return value
        }
        return (redacted as? T) ?? value
    }
}

/// A RUM event type, seen through the fields every type has in common.
internal protocol SensitiveDataMaskableEvent {
    associatedtype ViewField: SensitiveDataMaskableViewField
    var view: ViewField { get set }
    var context: RUMEventAttributes? { get set }
}

/// The `view` field of a RUM event: a view, or an optional view for the event types that can have none.
internal protocol SensitiveDataMaskableViewField {
    mutating func redactFreeText(with masker: SensitiveDataMasker)
}

/// The `view` object of a RUM event. Each generated event type has its own `View` struct, all with these fields.
internal protocol SensitiveDataMaskableView: SensitiveDataMaskableViewField {
    var name: String? { get set }
    var url: String { get set }
    var referrer: String? { get set }
}

extension SensitiveDataMaskableView {
    mutating func redactFreeText(with masker: SensitiveDataMasker) {
        name = name.map { masker.redact($0) }
        url = masker.redact(url)
        referrer = referrer.map { masker.redact($0) }
    }
}

extension Optional: SensitiveDataMaskableViewField where Wrapped: SensitiveDataMaskableViewField {
    mutating func redactFreeText(with masker: SensitiveDataMasker) {
        self?.redactFreeText(with: masker)
    }
}

extension RUMViewEvent: SensitiveDataMaskableEvent {}
extension RUMViewEvent.View: SensitiveDataMaskableView {}
extension RUMViewUpdateEvent: SensitiveDataMaskableEvent {}
extension RUMViewUpdateEvent.View: SensitiveDataMaskableView {}
extension RUMErrorEvent: SensitiveDataMaskableEvent {}
extension RUMErrorEvent.View: SensitiveDataMaskableView {}
extension RUMResourceEvent: SensitiveDataMaskableEvent {}
extension RUMResourceEvent.View: SensitiveDataMaskableView {}
extension RUMActionEvent: SensitiveDataMaskableEvent {}
extension RUMActionEvent.View: SensitiveDataMaskableView {}
extension RUMLongTaskEvent: SensitiveDataMaskableEvent {}
extension RUMLongTaskEvent.View: SensitiveDataMaskableView {}
extension RUMVitalAppLaunchEvent: SensitiveDataMaskableEvent {}
extension RUMVitalAppLaunchEvent.View: SensitiveDataMaskableView {}
extension RUMVitalDurationEvent: SensitiveDataMaskableEvent {}
extension RUMVitalDurationEvent.View: SensitiveDataMaskableView {}
extension RUMVitalOperationStepEvent: SensitiveDataMaskableEvent {}
extension RUMVitalOperationStepEvent.View: SensitiveDataMaskableView {}
extension RUMTimeseriesCpuEvent: SensitiveDataMaskableEvent {}
extension RUMTimeseriesCpuEvent.View: SensitiveDataMaskableView {}
extension RUMTimeseriesMemoryEvent: SensitiveDataMaskableEvent {}
extension RUMTimeseriesMemoryEvent.View: SensitiveDataMaskableView {}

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
