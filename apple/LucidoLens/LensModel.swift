import Foundation
import CoreGraphics
import Observation

/// Screen state and the request flow: read image (on device), check the device, route, run.
@MainActor
@Observable
final class LensModel {
    enum Phase: Equatable {
        case idle
        case readingImage
        case working(onDevice: Bool)
        case result(ExplainOutcomeBox)
        case consent(ConsentInfo)
        case blocked(String, canRetry: Bool)
        case setup(String)
        case error(String)
        case canceled
    }

    struct ConsentInfo: Equatable {
        var reason: String
        var characters: Int
        var fromImage: Bool
    }

    /// `ExplainOutcome` wrapper so `Phase` can be Equatable.
    struct ExplainOutcomeBox: Equatable {
        var outcome: ExplainOutcome
        var original: String
        var fromImage: Bool
        var truncatedTo: Int?
        /// Source language whose Apple Translation files can be downloaded for a better translation.
        var translationDownload: Locale.Language?
        static func == (a: Self, b: Self) -> Bool {
            a.outcome.result == b.outcome.result && a.outcome.model == b.outcome.model && a.original == b.original
                && a.outcome.translator == b.outcome.translator && a.translationDownload == b.translationDownload
        }
    }

    var text = ""
    var image: CGImage?
    var imageText: String?
    var phase: Phase = .idle
    var deviceLine = ""
    var deviceOK = false

    var targetCode: String {
        didSet { UserDefaults.standard.set(targetCode, forKey: "target") ; Task { await refreshDeviceLine() } }
    }
    var policy: PrivacyPolicy {
        didSet { UserDefaults.standard.set(policy.rawValue, forKey: "policy") }
    }
    var cloudAlwaysAllowed: Bool {
        didSet { UserDefaults.standard.set(cloudAlwaysAllowed, forKey: "alwaysAllow") }
    }
    private(set) var runtime = FirebaseSetup.Runtime(cloudModel: "gemini-3.5-flash-lite", maxInputChars: 6000)

    /// The text that was routed to consent, kept until the user answers.
    private var pendingText: String?
    private var pendingTruncated: Int?

    init() {
        let d = UserDefaults.standard
        let sys = Locale.preferredLanguages.first.map { String($0.prefix(2)) } ?? "en"
        let fallback = TargetLanguage.all.contains { $0.code == sys } ? sys : "en"
        targetCode = d.string(forKey: "target") ?? fallback
        policy = PrivacyPolicy(rawValue: d.string(forKey: "policy") ?? "") ?? .ask
        cloudAlwaysAllowed = d.bool(forKey: "alwaysAllow")
    }

    var target: TargetLanguage { TargetLanguage.find(targetCode) }
    var isBusy: Bool {
        if case .working = phase { return true }
        return phase == .readingImage
    }

    func start() async {
        // Vision's first read in a fresh app took 22 s on a manga page (11-28); reading a tiny
        // image right after launch loads its models before the user picks a picture.
        Task.detached(priority: .background) { await OCR.warmUp() }
        runtime = await FirebaseSetup.loadRuntime()
        await refreshDeviceLine()
    }

    func refreshDeviceLine() async {
        let (status, _, _) = await Explainer.deviceStatus(target: target, text: "Hello")
        deviceOK = status == .available
        switch status {
        case .available: deviceLine = L.t(.deviceReady)
        case .notReady: deviceLine = L.t(.deviceNotReady)
        case .notEnabled: deviceLine = L.t(.deviceNotEnabled)
        case .notEligible: deviceLine = L.t(.deviceNotEligible)
        case .unsupportedLanguage: deviceLine = L.t(.consentLanguage, ["lang": target.name])
        case .tooLong: deviceLine = L.t(.deviceReady)
        }
    }

    func setImage(_ img: CGImage?) {
        image = img
        imageText = nil
        if img != nil { text = "" }
        phase = .idle
    }

    func clear() {
        text = ""
        image = nil
        imageText = nil
        phase = .idle
    }

    /// Explains text handed over by the Mac Services menu.
    func explainIncoming(_ incoming: String) {
        clear()
        text = incoming
        Task { await explain() }
    }

    func explain() async {
        var input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let fromImage = image != nil
        if let image {
            if imageText == nil {
                phase = .readingImage
                imageText = (try? await OCR.recognize(image)) ?? ""
            }
            input = imageText ?? ""
            if input.isEmpty { phase = .error(L.t(.errorNoTextInImage)); return }
        }
        guard !input.isEmpty else { phase = .error(L.t(.errorNoText)); return }

        var truncated: Int?
        if input.count > runtime.maxInputChars {
            input = String(input.prefix(runtime.maxInputChars))
            truncated = runtime.maxInputChars
        }
        await route(input, fromImage: fromImage, truncated: truncated, deviceFailed: false, declined: false)
    }

    private func route(_ input: String, fromImage: Bool, truncated: Int?, deviceFailed: Bool, declined: Bool) async {
        let (status, tokens, limit) = await Explainer.deviceStatus(target: target, text: input)
        let route = decideRoute(RouteInput(policy: policy, device: status, cloudAlwaysAllowed: cloudAlwaysAllowed, deviceFailed: deviceFailed, deviceDeclined: declined))
        switch route {
        case .device, .cloud, .hybridAuto:
            await run(route, input, fromImage: fromImage, truncated: truncated)
        case let .askConsent(reason):
            pendingText = input
            pendingTruncated = truncated
            phase = .consent(ConsentInfo(reason: describe(reason, tokens: tokens, limit: limit), characters: input.count, fromImage: fromImage))
        case let .needsSetup(reason):
            #if os(iOS)
            let notEnabled = L.t(.setupNotEnabledPhone)
            #else
            let notEnabled = L.t(.setupNotEnabled)
            #endif
            phase = .setup(reason == .notEnabled ? notEnabled : L.t(.setupNotReady))
        case let .blocked(reason):
            // A failed run is often a one-off (the model was busy or memory was short), so offer
            // another try instead of only pointing at the privacy setting.
            phase = reason == .deviceFailed ? .blocked(L.t(.blockedFailedBody), canRetry: true) : .blocked(L.t(.blockedBody), canRetry: false)
        }
    }

    private func run(_ route: Route, _ input: String, fromImage: Bool, truncated: Int?) async {
        phase = .working(onDevice: route != .cloud)
        do {
            var outcome: ExplainOutcome
            #if DEBUG
            if route == .device && CommandLine.arguments.contains("-demo-device-fail") { throw ExplainError.deviceFailed("demo") }
            #endif
            do {
                outcome = try await Explainer.run(route: route, text: input, target: target, runtime: runtime)
            } catch ExplainError.deviceFailed where route == .device {
                // One quiet retry: on-device runs failed once and then worked on the same page (11-28).
                outcome = try await Explainer.run(route: route, text: input, target: target, runtime: runtime)
            }
            var download: Locale.Language?
            if outcome.source == .onDevice {
                download = await DeviceTranslator.polish(&outcome, original: input, target: target)
                #if DEBUG
                // Shows the download note on a device that already has every language, to check its layout.
                if CommandLine.arguments.contains("-demo-translation-download") { download = download ?? Locale.Language(identifier: "ja") }
                #endif
            }
            phase = .result(ExplainOutcomeBox(outcome: outcome, original: input, fromImage: fromImage, truncatedTo: truncated, translationDownload: download))
        } catch let error as ExplainError {
            switch error {
            case .deviceFailed, .deviceDeclined:
                // Route again as a device failure: asks, blocks or uses the cloud per the policy.
                await self.route(input, fromImage: fromImage, truncated: truncated, deviceFailed: true, declined: error == .deviceDeclined)
            case .quota: phase = .error(L.t(.errorQuota))
            case .appCheck: phase = .error(L.t(.errorAppCheck))
            case .other: phase = .error(L.t(.errorGeneric))
            }
        } catch {
            phase = .error(L.t(.errorGeneric))
        }
    }

    /// Set to show Apple's download prompt for the translation language files.
    var translationRequest: (source: Locale.Language, target: Locale.Language)?

    func requestTranslationDownload() {
        guard case let .result(box) = phase, let source = box.translationDownload else { return }
        translationRequest = (source, Locale.Language(identifier: target.code))
    }

    /// After the language files arrive, translate the shown result again with Apple Translation.
    func translationDownloaded() async {
        translationRequest = nil
        guard case var .result(box) = phase else { return }
        if case let .translated(text) = await DeviceTranslator.translate(box.original, to: target) {
            box.outcome.result.translatedText = text
            box.outcome.translator = DeviceTranslator.name
            box.translationDownload = nil
            phase = .result(box)
        }
    }

    enum ConsentAnswer { case once, always, cancel }

    func answerConsent(_ answer: ConsentAnswer) async {
        guard let input = pendingText, case let .consent(info) = phase else { return }
        pendingText = nil
        switch answer {
        case .cancel:
            phase = .canceled
        case .always:
            cloudAlwaysAllowed = true
            await run(.cloud, input, fromImage: info.fromImage, truncated: pendingTruncated)
        case .once:
            await run(.cloud, input, fromImage: info.fromImage, truncated: pendingTruncated)
        }
    }

    private func describe(_ reason: ConsentReason, tokens: Int, limit: Int) -> String {
        switch reason {
        case .notEligible: return L.t(.consentNotEligible)
        case .notEnabled: return L.t(.consentNotEnabled)
        case .notReady: return L.t(.consentNotReady)
        case .unsupportedLanguage: return L.t(.consentLanguage, ["lang": target.name])
        case .tooLong: return L.t(.consentTooLong, ["tokens": "\(tokens)", "limit": "\(limit)"])
        case .deviceFailed: return L.t(.consentDeviceFailed)
        case .deviceDeclined: return L.t(.consentDeclined)
        }
    }
}
