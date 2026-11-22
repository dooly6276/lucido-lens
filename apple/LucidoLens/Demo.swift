import Foundation

/// Launch arguments that prefill the screen, for screenshots, UI checks and the demo video.
/// `-demo-text "..."`, `-demo-image /path.png`, `-demo-policy device-only|ask|auto`,
/// `-demo-target ko`, `-demo-run` (start right away), `-demo-reset-consent`, `-demo-settings` (open Settings).
enum Demo {
    @MainActor
    static func apply(to model: LensModel) {
        let args = CommandLine.arguments
        func value(_ key: String) -> String? {
            guard let i = args.firstIndex(of: key), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        if let p = value("-demo-policy"), let policy = PrivacyPolicy(rawValue: p) { model.policy = policy }
        if let t = value("-demo-target") { model.targetCode = t }
        if args.contains("-demo-reset-consent") { model.cloudAlwaysAllowed = false }
        if let text = value("-demo-text") { model.text = text }
        if let path = value("-demo-image"), let data = FileManager.default.contents(atPath: path) {
            model.setImage(OCR.cgImage(from: data))
        }
        if args.contains("-demo-run") {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.5))
                await model.explain()
            }
        }
    }
}
