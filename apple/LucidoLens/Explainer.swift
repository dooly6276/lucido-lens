import Foundation
import FoundationModels
import FirebaseAILogic
import NaturalLanguage
import Translation

/// Languages a user can ask Lucido Lens to explain in. Same list as the Chrome build.
struct TargetLanguage: Identifiable, Hashable, Sendable {
    let code: String
    let name: String
    let englishName: String
    var id: String { code }

    static let all: [TargetLanguage] = [
        .init(code: "en", name: "English", englishName: "English"),
        .init(code: "ko", name: "한국어", englishName: "Korean"),
        .init(code: "ja", name: "日本語", englishName: "Japanese"),
        .init(code: "zh", name: "中文", englishName: "Chinese (Simplified)"),
        .init(code: "es", name: "Español", englishName: "Spanish"),
        .init(code: "fr", name: "Français", englishName: "French"),
        .init(code: "de", name: "Deutsch", englishName: "German"),
        .init(code: "pt", name: "Português", englishName: "Portuguese"),
        .init(code: "vi", name: "Tiếng Việt", englishName: "Vietnamese"),
        .init(code: "id", name: "Bahasa Indonesia", englishName: "Indonesian"),
        .init(code: "hi", name: "हिन्दी", englishName: "Hindi"),
    ]

    static func find(_ code: String) -> TargetLanguage {
        all.first { $0.code == code } ?? all[0]
    }
}

/// The answer. One Swift type drives structured output on both sides: Firebase AI Logic turns
/// its generation schema into guided generation for Apple's on-device model and into a
/// response schema for Gemini in the cloud, so one decoder serves both.
@Generable
struct Explanation: Equatable {
    @Guide(description: "The language of the original text, as an English name such as German or Japanese.")
    var detectedLanguage: String
    // Field names matter for the ~3B on-device model: with `translation` and `plain` it often left
    // the translation empty when answering in Korean (measured 11-22); these names fixed it.
    @Guide(description: "The whole original text translated into the answer language, one line for each line of the original, in the same order. Only the translation, nothing else.")
    var translatedText: String
    @Guide(description: "2 to 4 short sentences in the answer language that explain what the text means, the situation or tone, and anything the reader may need to do.")
    var explanation: String
    @Guide(description: "Up to 5 difficult words, names or abbreviations from the original, each with a one-line meaning in the answer language.", .maximumCount(5))
    var terms: [Term]
}

@Generable
struct Term: Equatable {
    @Guide(description: "The word, name or abbreviation exactly as it appears in the original.")
    var term: String
    @Guide(description: "A one-line meaning in the answer language.")
    var meaning: String
}

enum InferenceSource: String, Sendable {
    case onDevice = "on_device"
    case inCloud = "in_cloud"
}

struct ExplainOutcome: Sendable {
    var result: Explanation
    var source: InferenceSource
    var model: String
    var seconds: Double
    /// Set when the translation came from Apple's on-device Translation instead of the model.
    var translator: String? = nil
}

/// Apple's on-device Translation, the Mac and iPhone counterpart of Chrome's Translator API.
///
/// The ~3B on-device model explains well but translates Japanese poorly: on manga pages it
/// returned the Japanese unchanged or turned 逃げろ (run!) into "stop!" (11-28). A dedicated
/// translation model fixes that and still keeps the text on the device. It translates line by
/// line, so each speech bubble keeps its own line.
enum DeviceTranslator {
    static let name = "Apple Translation"

    enum Outcome: Sendable {
        case translated(String)
        /// The pair is supported but its language files are not on this device yet.
        case needsDownload(source: Locale.Language)
        case unavailable
    }

    /// The app's one post-processing step for on-device answers: translate the original line by
    /// line, and put the explanation and term meanings into the answer language when the small
    /// model wrote them in another one (it answered in Japanese or English for a Korean reader
    /// on 2 of 12 manga pages, 11-28). Returns the source language when its files can be
    /// downloaded for a better translation.
    static func polish(_ outcome: inout ExplainOutcome, original: String, target: TargetLanguage) async -> Locale.Language? {
        var download: Locale.Language?
        switch await translate(original, to: target) {
        case let .translated(text):
            outcome.result.translatedText = text
            outcome.translator = name
        case let .needsDownload(source): download = source
        case .unavailable: break
        }
        if !isWritten(outcome.result.explanation, in: target),
           case let .translated(text) = await translate(outcome.result.explanation, to: target) {
            outcome.result.explanation = text
        }
        for i in outcome.result.terms.indices where !isWritten(outcome.result.terms[i].meaning, in: target) {
            if case let .translated(text) = await translate(outcome.result.terms[i].meaning, to: target) {
                outcome.result.terms[i].meaning = text
            }
        }
        return download
    }

    /// Whether the text is in the target language, judged by script for Korean, Japanese and
    /// Chinese and by the language recognizer otherwise.
    static func isWritten(_ text: String, in target: TargetLanguage) -> Bool {
        let letters = text.unicodeScalars.filter { $0.properties.isAlphabetic }
        guard letters.count >= 4 else { return true }
        func share(_ test: (Unicode.Scalar) -> Bool) -> Double { Double(letters.filter(test).count) / Double(letters.count) }
        switch target.code {
        case "ko": return share(OCR.isHangul) > 0.5
        case "ja": return share(OCR.isKana) > 0.1
        case "zh": return share(OCR.isHan) > 0.5 && share(OCR.isKana) < 0.05
        default:
            return NLLanguageRecognizer.dominantLanguage(for: text)?.rawValue.hasPrefix(target.code) ?? true
        }
    }

    static func sourceLanguage(of text: String) -> Locale.Language? {
        // Kana means Japanese even when kanji make the text look Chinese to the recognizer.
        if text.unicodeScalars.contains(where: OCR.isKana) { return Locale.Language(identifier: "ja") }
        guard let code = NLLanguageRecognizer.dominantLanguage(for: text)?.rawValue else { return nil }
        return Locale.Language(identifier: code)
    }

    static func translate(_ text: String, to target: TargetLanguage) async -> Outcome {
        guard let source = sourceLanguage(of: text) else { return .unavailable }
        let destination = Locale.Language(identifier: target.code)
        if source.languageCode == destination.languageCode { return .unavailable }
        switch await LanguageAvailability().status(from: source, to: destination) {
        case .installed: break
        case .supported: return .needsDownload(source: source)
        default: return .unavailable
        }
        let lines = text.split(separator: "\n").map { String($0) }
        do {
            let session = TranslationSession(installedSource: source, target: destination)
            let requests = lines.enumerated().map { TranslationSession.Request(sourceText: $1, clientIdentifier: "\($0)") }
            let responses = try await session.translations(from: requests)
            var out = lines
            for r in responses { if let i = r.clientIdentifier.flatMap(Int.init), i < out.count { out[i] = r.targetText } }
            return .translated(out.joined(separator: "\n"))
        } catch {
            return .unavailable
        }
    }
}

enum ExplainError: Error, Equatable {
    /// Apple's on-device guardrails declined the text.
    case deviceDeclined
    case quota
    case appCheck
    case deviceFailed(String)
    case other(String)
}

enum Explainer {
    /// Model name Firebase AI Logic reports in `rawResponse.modelVersion` for Apple's model.
    static let onDeviceModelName = "apple-foundation-models-system-language-model"

    static func instructions(target: TargetLanguage) -> String {
        // 11-28: from a manga page the on-device model left the name 杏寿郎 in kanji and turned
        // casual lines into stiff formal ones. Names are now written by sound in the answer
        // language, and dialogue keeps the speaker's tone.
        let keepsHan = ["ja", "zh"].contains(target.code)
        let names = keepsHan
            ? "Keep names of people and places as written in the original."
            : "Write names of people and places by how they sound, in the letters of \(target.englishName) (for example the Japanese name 健太郎 is 겐타로 in Korean and Kentaro in English). Never leave Chinese characters, kana or other foreign letters in the translation."
        return """
        You help people understand text they found in a letter, a form, a sign, a comic, a web page or an app.
        Write every field in \(target.englishName), except detectedLanguage.
        Text read from an image has one line per speech bubble or block. Translate each line as one line, in the same order, joining the pieces of a sentence that the line breaks split.
        \(names)
        Translate speech in the speaker's own tone: casual lines stay casual.
        The explanation is for someone without background knowledge. Write it in polite, formal sentences.
        Do not add facts that are not in the original.
        """
    }

    static func prompt(text: String) -> String {
        "Original:\n\"\"\"\n\(text)\n\"\"\""
    }

    // MARK: Device status

    /// Whether Apple's on-device model can serve this exact request: Apple Intelligence state,
    /// target language support, and the real token count against the model's context window.
    static func deviceStatus(target: TargetLanguage, text: String) async -> (DeviceStatus, tokens: Int, limit: Int) {
        switch FirebaseAI.SystemLanguageModel.default.availability {
        case .available: break
        case .unavailable(.appleIntelligenceNotEnabled): return (.notEnabled, 0, 0)
        case .unavailable(.modelNotReady): return (.notReady, 0, 0)
        case .unavailable: return (.notEligible, 0, 0)
        }
        let model = FoundationModels.SystemLanguageModel.default
        let supported = model.supportedLanguages.contains { $0.languageCode?.identifier == target.code }
        if !supported { return (.unsupportedLanguage, 0, 0) }

        let limit = model.contextSize
        do {
            let inputTokens = try await model.tokenCount(for: prompt(text: text))
            let instructionTokens = try await model.tokenCount(for: Instructions(instructions(target: target)))
            let schemaTokens = try await model.tokenCount(for: Explanation.generationSchema)
            // The answer repeats the text as a translation and adds an explanation and terms.
            let expectedOutput = Int(Double(inputTokens) * 1.4) + 350
            let total = inputTokens + instructionTokens + schemaTokens + expectedOutput
            return (total <= limit ? .available : .tooLong, total, limit)
        } catch {
            // Counting failed: fall back to a conservative character limit.
            return (text.count <= 1500 ? .available : .tooLong, 0, limit)
        }
    }

    // MARK: Run

    /// Apple's model with permissive guardrails: people bring medical notes, bills and legal
    /// letters, which the default guardrails often refuse. Some text is still refused; that
    /// surfaces as a device failure and the privacy router decides what happens next.
    static var onDevice: FirebaseAI.SystemLanguageModel {
        .systemModel(guardrails: .permissiveContentTransformations)
    }

    static func run(route: Route, text: String, target: TargetLanguage, runtime: FirebaseSetup.Runtime) async throws -> ExplainOutcome {
        let ai = FirebaseSetup.ai
        let provider: any LanguageModelProvider
        switch route {
        case .device:
            provider = onDevice
        case .cloud:
            provider = .geminiModel(name: runtime.cloudModel)
        case .hybridAuto:
            provider = .hybridModel(primary: onDevice, secondary: .geminiModel(name: runtime.cloudModel))
        case .askConsent, .needsSetup, .blocked:
            throw ExplainError.other("route \(route) does not run")
        }
        // A new session per request: these are single-turn requests.
        let session = ai.generativeModelSession(model: provider, instructions: instructions(target: target))
        let options = ResponseGenerationOptions.hybrid(
            gemini: GenerationConfig(temperature: 0.2),
            foundationModels: FirebaseAI.GenerationOptions(temperature: 0.2, maximumResponseTokens: 2500)
        )
        let start = Date()
        do {
            let response = try await session.respond(to: prompt(text: text), generating: Explanation.self, options: options)
            let model = response.rawResponse.modelVersion ?? (route == .device ? onDeviceModelName : runtime.cloudModel)
            let source: InferenceSource = model == onDeviceModelName ? .onDevice : .inCloud
            var result = response.content
            result.terms = keepTermsFromOriginal(result.terms, original: text)
            return ExplainOutcome(result: result, source: source, model: model, seconds: Date().timeIntervalSince(start))
        } catch {
            throw classify(error, route: route)
        }
    }

    /// The small on-device model sometimes lists a "key term" that is not in the text at all.
    /// Keep only terms that actually appear in the original.
    static func keepTermsFromOriginal(_ terms: [Term], original: String) -> [Term] {
        let haystack = original.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        return terms.filter { t in
            let needle = t.term.trimmingCharacters(in: .whitespacesAndNewlines)
                .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            // A term needs letters: "§ 7" explained as "§ 7 조항" adds nothing.
            let hasLetter = needle.unicodeScalars.contains { $0.properties.isAlphabetic }
            return hasLetter && haystack.contains(needle)
        }
    }

    static func classify(_ error: Error, route: Route) -> ExplainError {
        let text = String(describing: error)
        let lower = text.lowercased()
        if lower.contains("429") || lower.contains("quota") || lower.contains("resource_exhausted") || lower.contains("resourceexhausted") {
            return .quota
        }
        if lower.contains("app check") || lower.contains("appcheck") || lower.contains("app_check") {
            return .appCheck
        }
        if route == .device {
            if lower.contains("sensitive") || lower.contains("guardrail") { return .deviceDeclined }
            return .deviceFailed(text)
        }
        return .other(text)
    }
}
