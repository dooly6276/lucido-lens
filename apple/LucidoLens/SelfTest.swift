import Foundation
import CoreGraphics
import ImageIO

/// Headless checks against the real models, used by `scripts/apple-selftest.sh`.
/// Launch with `-selftest`; optionally `-selftest-image /path/to/image.png`.
/// Prints one JSON line per check and exits.
enum SelfTest {
    static func start() {
        Task { @MainActor in
            let runtime = await FirebaseSetup.loadRuntime()
            let ko = TargetLanguage.find("ko")
            let en = TargetLanguage.find("en")
            let german = "Der Mieter ist verpflichtet, die Wohnung bei Auszug in einem ordnungsgemäßen Zustand zu übergeben. Schönheitsreparaturen sind nach Maßgabe von § 7 durchzuführen."

            let ocrOnly = CommandLine.arguments.contains("-selftest-ocr-only")
            // Image checks only (OCR, then the on-device answer), for trying many pictures.
            let imageOnly = CommandLine.arguments.contains("-selftest-image-only")
            var status = await Explainer.deviceStatus(target: ko, text: german)
            if !ocrOnly && !imageOnly {
            emit(["check": "device-status", "target": "ko", "status": "\(status.0)", "tokens": status.tokens, "limit": status.limit])

            await check("device", .device, german, ko, runtime)
            await check("cloud", .cloud, german, ko, runtime)
            await check("hybrid-auto", .hybridAuto, german, en, runtime)
            let medical = "Patient: John Doe. Diagnosis: Type 2 diabetes mellitus with hyperglycemia. Start metformin 500 mg twice daily with meals. Return in 4 weeks for HbA1c."
            await check("device-medical", .device, medical, ko, runtime)
            let denial = "If you do not pay the balance of $1,240 by December 15, your account will be sent to collections and late fees will apply."
            await check("device-bill", .device, denial, ko, runtime)
            let insurance = "Your claim has been denied because the service was not medically necessary. You may file an appeal within 180 days of this notice."
            await check("device-insurance", .device, insurance, ko, runtime)
            await check("hybrid-insurance", .hybridAuto, insurance, ko, runtime)

            let long = String(repeating: german + " ", count: 120)
            status = await Explainer.deviceStatus(target: ko, text: long)
            emit(["check": "device-status-long", "status": "\(status.0)", "tokens": status.tokens, "limit": status.limit,
                  "route": "\(decideRoute(RouteInput(policy: .ask, device: status.0, cloudAlwaysAllowed: false)))"])
            }

            for (i, arg) in CommandLine.arguments.enumerated() where arg == "-selftest-image" && i + 1 < CommandLine.arguments.count {
                // The sandbox cannot open arbitrary paths, so "-" reads the image from stdin.
                let path = CommandLine.arguments[i + 1]
                let raw = path == "-" ? FileHandle.standardInput.readDataToEndOfFile() : FileManager.default.contents(atPath: path)
                guard let data = raw,
                      let image = OCR.cgImage(from: data) else {
                    emit(["check": "ocr", "ok": false, "error": "cannot read \(CommandLine.arguments[i + 1])"])
                    continue
                }
                let start = Date()
                let text = (try? await OCR.recognize(image)) ?? ""
                emit(["check": "ocr", "chars": text.count, "seconds": Date().timeIntervalSince(start), "text": String(text.prefix(1500))])
                if !text.isEmpty && !ocrOnly { await check("ocr-device", .device, text, ko, runtime) }
            }
            exit(0)
        }
    }

    @MainActor
    static func check(_ name: String, _ route: Route, _ text: String, _ target: TargetLanguage, _ runtime: FirebaseSetup.Runtime) async {
        do {
            var o = try await Explainer.run(route: route, text: text, target: target, runtime: runtime)
            // Same step as the app: on-device answers get Apple Translation when it is installed.
            var translation = "model"
            if o.source == .onDevice {
                let rawExplanation = o.result.explanation
                let download = await DeviceTranslator.polish(&o, original: text, target: target)
                translation = o.translator ?? download.map { "needs download: \($0.minimalIdentifier)" } ?? "unavailable"
                if o.result.explanation != rawExplanation { translation += ", explanation translated" }
            }
            emit(["check": name, "ok": true, "source": o.source.rawValue, "model": o.model, "seconds": (o.seconds * 10).rounded() / 10, "translator": translation,
                  "detected": o.result.detectedLanguage, "translation": String(o.result.translatedText.prefix(1500)),
                  "plain": String(o.result.explanation.prefix(600)), "terms": o.result.terms.map(\.term)])
        } catch {
            emit(["check": name, "ok": false, "error": String(describing: error).prefix(400).description])
        }
    }

    static func emit(_ dict: [String: Any]) {
        if let data = try? JSONSerialization.data(withJSONObject: dict, options: [.sortedKeys]),
           let s = String(data: data, encoding: .utf8) {
            print("SELFTEST " + s)
            fflush(stdout)
        }
    }
}
