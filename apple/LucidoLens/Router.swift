import Foundation

/// Privacy router: decides where a request may run.
///
/// Same rules as the Chrome extension (`src/lib/router.ts`). Firebase AI Logic can run a
/// request on Apple's on-device model or on Gemini in the cloud. Lucido Lens does not let the
/// SDK fall back to the cloud on its own unless the user picked that policy.
/// Pure value logic, unit tested in `LucidoLensTests/RouterTests.swift`.

/// What the user chose in Settings.
enum PrivacyPolicy: String, CaseIterable, Identifiable, Sendable {
    /// Never send anything off the device.
    case deviceOnly = "device-only"
    /// Default. Use the device; ask before each cloud request (or remember "always").
    case ask
    /// Let Firebase AI Logic decide: a `HybridModel` with the on-device model as primary.
    case auto

    var id: String { rawValue }
}

/// On-device model state for this exact request.
enum DeviceStatus: Equatable, Sendable {
    case available
    /// Apple Intelligence is on but the model is still downloading.
    case notReady
    /// The device supports Apple Intelligence but it is turned off.
    case notEnabled
    /// The device cannot run Apple Intelligence.
    case notEligible
    /// The on-device model does not support the target language.
    case unsupportedLanguage
    /// The request does not fit in the on-device model's context window.
    case tooLong
}

struct RouteInput: Equatable, Sendable {
    var policy: PrivacyPolicy
    var device: DeviceStatus
    /// The user chose "Always allow" while in `.ask`.
    var cloudAlwaysAllowed: Bool
    /// The on-device attempt for this request already failed at run time.
    var deviceFailed: Bool = false
    /// ...because Apple's on-device guardrails declined the text.
    var deviceDeclined: Bool = false
}

enum ConsentReason: Equatable, Sendable {
    case notEligible, notEnabled, notReady, unsupportedLanguage, tooLong, deviceFailed, deviceDeclined
}

enum Route: Equatable, Sendable {
    case device
    /// Hand the decision to the SDK: `.hybridModel(primary: .systemModel(), secondary: gemini)`.
    case hybridAuto
    case cloud
    case askConsent(ConsentReason)
    /// On-device only, and the user can fix it (turn on Apple Intelligence, wait for the download).
    case needsSetup(ConsentReason)
    case blocked(ConsentReason)
}

func consentReason(for device: DeviceStatus, deviceFailed: Bool, declined: Bool = false) -> ConsentReason {
    if deviceFailed { return declined ? .deviceDeclined : .deviceFailed }
    switch device {
    case .available: return .deviceFailed
    case .notReady: return .notReady
    case .notEnabled: return .notEnabled
    case .notEligible: return .notEligible
    case .unsupportedLanguage: return .unsupportedLanguage
    case .tooLong: return .tooLong
    }
}

func decideRoute(_ input: RouteInput) -> Route {
    let deviceReady = input.device == .available && !input.deviceFailed

    switch input.policy {
    case .auto:
        // The SDK checks availability again and falls back by itself. If the device already
        // failed, or the request cannot run on device at all, go straight to the cloud.
        if input.deviceFailed || input.device == .tooLong || input.device == .unsupportedLanguage {
            return .cloud
        }
        return .hybridAuto

    case .deviceOnly:
        if deviceReady { return .device }
        let reason = consentReason(for: input.device, deviceFailed: input.deviceFailed, declined: input.deviceDeclined)
        if !input.deviceFailed && (input.device == .notEnabled || input.device == .notReady) {
            return .needsSetup(reason)
        }
        return .blocked(reason)

    case .ask:
        if deviceReady { return .device }
        if input.cloudAlwaysAllowed { return .cloud }
        return .askConsent(consentReason(for: input.device, deviceFailed: input.deviceFailed, declined: input.deviceDeclined))
    }
}
