import Foundation
import CoreGraphics
import ImageIO
import Vision

/// Reads text in an image with Apple's Vision framework, on this device.
///
/// Apple's on-device language model takes text only, so images go through Vision first.
/// The image itself never leaves the device: if a request needs the cloud, only the
/// recognized text is sent, and only with consent.
enum OCR {
    static func cgImage(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        // Downscale very large photos; Vision does not need more than this to read text.
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 3000,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// Vision does not detect the script reliably on its own: automatic language detection took
    /// 25 s on a Japanese sign, and a Latin recognizer run on CJK text took over a minute and
    /// returned garbage (measured 11-22). Each script pass with the right language takes
    /// about 0.3 s, so we run the fast CJK passes first and pick by what they find.
    static func recognize(_ image: CGImage) async throws -> String {
        async let korean = pass(image, ["ko-KR", "en-US"])
        async let japanese = pass(image, ["ja-JP", "en-US"])
        let (ko, ja) = try await (korean, japanese)
        // Compare counts, not only shares: on a Japanese sign the Korean pass returned
        // "☆치 5t" on the simulator, where one Hangul letter out of three passed a share test.
        let hangul = count(ko, isHangul)
        let cjk = count(ja) { isKana($0) || isHan($0) }
        if hangul >= 4, hangul >= cjk, share(of: ko, in: isHangul) > 0.3 { return ko }
        if cjk >= 4, share(of: ja, in: { isKana($0) || isHan($0) }) > 0.3 {
            if share(of: ja, in: isKana) > 0.05 { return ja }
            return try await pass(image, ["zh-Hans", "zh-Hant", "en-US"])
        }
        return try await pass(image, ["en-US", "de-DE", "fr-FR", "es-ES", "pt-BR", "it-IT"])
    }

    static func pass(_ image: CGImage, _ languages: [String]) async throws -> String {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = languages.map { Locale.Language(identifier: $0) }
        let observations = try await request.perform(on: image)
        // Vision does not always return lines in reading order (a wrapped Chinese line came
        // back first, 11-22), so sort by position: top to bottom, then left to right on a row.
        let sorted = observations.sorted { a, b in
            let ra = a.boundingBox.cgRect, rb = b.boundingBox.cgRect
            let sameRow = abs(ra.midY - rb.midY) < min(ra.height, rb.height) / 2
            return sameRow ? ra.minX < rb.minX : ra.midY > rb.midY
        }
        let lines: [(text: String, rect: CGRect)] = sorted.compactMap { o in
            o.topCandidates(1).first.map { ($0.string, o.boundingBox.cgRect) }
        }
        return joinWrapped(lines).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Vision gives one string per printed line, so a sentence that wraps arrives split in two
    /// ("ご入館をお" / "断りしております。"). A line that nearly fills the widest line's width
    /// and does not end a sentence is a wrap: join it to the next line. Short lines (titles)
    /// keep their break.
    static func joinWrapped(_ lines: [(text: String, rect: CGRect)]) -> String {
        guard let widest = lines.map(\.rect.width).max(), widest > 0 else { return "" }
        var out = ""
        for (i, line) in lines.enumerated() {
            out += line.text
            guard i + 1 < lines.count else { break }
            let last = line.text.unicodeScalars.last
            let endsSentence = last.map { ".!?:。！？：」』)".unicodeScalars.contains($0) } ?? true
            if line.rect.width >= widest * 0.8 && !endsSentence {
                let cjk = { (c: Unicode.Scalar?) in c.map { isKana($0) || isHan($0) || isHangul($0) } ?? false }
                // Japanese and Chinese wrap without a space; Korean and Latin scripts need one.
                let noSpace = (cjk(last) && !(last.map(isHangul) ?? false)) || line.text.hasSuffix("-")
                if line.text.hasSuffix("-") { out.removeLast() }
                out += noSpace ? "" : " "
            } else {
                out += "\n"
            }
        }
        return out
    }

    static func share(of text: String, in test: (Unicode.Scalar) -> Bool) -> Double {
        let letters = text.unicodeScalars.filter { $0.properties.isAlphabetic }
        guard !letters.isEmpty else { return 0 }
        return Double(letters.filter(test).count) / Double(letters.count)
    }

    static func count(_ text: String, _ test: (Unicode.Scalar) -> Bool) -> Int {
        text.unicodeScalars.filter(test).count
    }

    static func isHangul(_ c: Unicode.Scalar) -> Bool { (0xAC00...0xD7A3).contains(c.value) || (0x1100...0x11FF).contains(c.value) }
    static func isKana(_ c: Unicode.Scalar) -> Bool { (0x3040...0x30FF).contains(c.value) }
    static func isHan(_ c: Unicode.Scalar) -> Bool { (0x4E00...0x9FFF).contains(c.value) }
}
