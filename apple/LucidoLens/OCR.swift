import Foundation
import CoreGraphics
import ImageIO
import Vision
import CoreText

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
    ///
    /// Language correction fixes a few characters but sometimes stalls: on a page of manga the
    /// first corrected passes took 30 to 130 s, then 0.3 s on the next run (11-28). So the
    /// script is picked from fast uncorrected passes, and the corrected pass only gets a short
    /// deadline before the uncorrected text is used.
    static func recognize(_ image: CGImage) async throws -> String {
        let koLangs = ["ko-KR", "en-US"], jaLangs = ["ja-JP", "en-US"]
        async let korean = pass(image, koLangs, correct: false)
        async let japanese = pass(image, jaLangs, correct: false)
        let (ko, ja) = try await (korean, japanese)
        // Compare counts, not only shares: on a Japanese sign the Korean pass returned
        // "☆치 5t" on the simulator, where one Hangul letter out of three passed a share test.
        let hangul = count(ko, isHangul)
        let cjk = count(ja) { isKana($0) || isHan($0) }
        let languages: [String]
        var quick: String?
        if hangul >= 4, hangul >= cjk, share(of: ko, in: isHangul) > 0.3 {
            languages = koLangs; quick = ko
        } else if cjk >= 4, share(of: ja, in: { isKana($0) || isHan($0) }) > 0.3 {
            if share(of: ja, in: isKana) > 0.05 { languages = jaLangs; quick = ja } else { languages = ["zh-Hans", "zh-Hant", "en-US"] }
        } else {
            languages = ["en-US", "de-DE", "fr-FR", "es-ES", "pt-BR", "it-IT"]
        }
        let fallback: String
        if let quick { fallback = quick } else { fallback = try await pass(image, languages, correct: false) }
        return await corrected(image, languages, within: 2.5) ?? fallback
    }

    /// Reads a tiny Japanese and Korean sample so Vision's models are loaded before real use.
    static func warmUp() async {
        let w = 360, h = 72
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("Hiragino Sans" as CFString, 30, nil),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(red: 0, green: 0, blue: 0, alpha: 1),
        ]
        ctx.textPosition = CGPoint(x: 12, y: 22)
        CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: "お知らせです 안내", attributes: attributes)), ctx)
        if let image = ctx.makeImage() { _ = try? await recognize(image) }
    }

    /// The corrected pass, or nil when it does not finish in time (it is then cancelled).
    static func corrected(_ image: CGImage, _ languages: [String], within seconds: Double) async -> String? {
        let work = Task { try await pass(image, languages, correct: true) }
        let gate = Gate()
        let result: String? = await withCheckedContinuation { continuation in
            Task {
                let text = try? await work.value
                if gate.claim() { continuation.resume(returning: text) }
            }
            Task {
                try? await Task.sleep(for: .seconds(seconds))
                if gate.claim() { continuation.resume(returning: nil) }
            }
        }
        work.cancel()
        return result
    }

    /// Lets exactly one of two racing tasks resume a continuation.
    final class Gate: @unchecked Sendable {
        private let lock = NSLock()
        private var claimed = false
        func claim() -> Bool {
            lock.lock(); defer { lock.unlock() }
            if claimed { return false }
            claimed = true
            return true
        }
    }

    static func pass(_ image: CGImage, _ languages: [String], correct: Bool) async throws -> String {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = correct
        request.recognitionLanguages = languages.map { Locale.Language(identifier: $0) }
        let observations = try await request.perform(on: image)
        // Boxes come normalized; scale to pixels so a column's height and width compare honestly
        // (y still grows upward).
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let lines: [Line] = observations.compactMap { o in
            let r = o.boundingBox.cgRect
            return o.topCandidates(1).first.map { ($0.string, CGRect(x: r.minX * w, y: r.minY * h, width: r.width * w, height: r.height * h)) }
        }
        return layout(lines).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    typealias Line = (text: String, rect: CGRect)

    /// Puts recognized lines in reading order and joins the pieces of one sentence or bubble.
    /// Comics and many Japanese signs are written in vertical columns read right to left; Vision
    /// returns each column on its own, so reading them like horizontal lines reversed whole
    /// sentences (11-28: "見つけて / たくさん / 好きなものを / 君はいつでも").
    static func layout(_ lines: [Line]) -> String {
        let vertical = lines.filter(isVertical)
        let horizontal = lines.filter { !isVertical($0) && $0.text.count >= 2 }
        if vertical.count >= 2 && vertical.count >= horizontal.count {
            return verticalLayout(lines)
        }
        // Vision does not always return lines in reading order (a wrapped Chinese line came
        // back first, 11-22), so sort by position: top to bottom, then left to right on a row.
        let sorted = lines.sorted { a, b in
            let sameRow = abs(a.rect.midY - b.rect.midY) < min(a.rect.height, b.rect.height) / 2
            return sameRow ? a.rect.minX < b.rect.minX : a.rect.midY > b.rect.midY
        }
        return joinWrapped(sorted)
    }

    static func isVertical(_ line: Line) -> Bool {
        line.text.count >= 2 && line.rect.height > line.rect.width * 1.4
            && line.text.unicodeScalars.contains { isKana($0) || isHan($0) }
    }

    /// One output line per speech bubble or text block, in manga reading order: blocks that sit
    /// side by side are read right to left, rows of blocks top to bottom.
    static func verticalLayout(_ all: [Line]) -> String {
        let columns = all.filter(isVertical)
        let widths = columns.map(\.rect.width).sorted()
        let typical = widths[widths.count / 2]

        // Furigana: tiny kana columns printed beside kanji. They repeat the reading and, read as
        // text, break the sentence, so drop kana-only columns much narrower than the body text.
        let body = all.filter { line in
            let kanaOnly = line.text.unicodeScalars.allSatisfy { isKana($0) || !$0.properties.isAlphabetic }
            return !(kanaOnly && line.rect.width < typical * 0.6 && line.rect.height > line.rect.width)
        }

        // Group columns of the same bubble: close side by side, overlapping vertically, same size.
        var parent = Array(body.indices)
        func root(_ i: Int) -> Int { var i = i; while parent[i] != i { parent[i] = parent[parent[i]]; i = parent[i] }; return i }
        for i in body.indices where isVertical(body[i]) {
            for j in body.indices where j > i && isVertical(body[j]) {
                let a = body[i].rect, b = body[j].rect
                let gap = max(a.minX, b.minX) - min(a.maxX, b.maxX)
                let overlap = min(a.maxY, b.maxY) - max(a.minY, b.minY)
                let size = max(a.width, b.width) / max(1, min(a.width, b.width))
                if gap < min(a.width, b.width) * 0.8 && overlap > min(a.height, b.height) * 0.25 && size < 1.6 {
                    parent[root(j)] = root(i)
                }
            }
        }
        var groups: [Int: [Line]] = [:]
        for i in body.indices { groups[root(i), default: []].append(body[i]) }

        struct Block { var text: String; var rect: CGRect }
        let blocks: [Block] = groups.values.map { members in
            let rect = members.map(\.rect).reduce(members[0].rect) { $0.union($1) }
            if members.count > 1 || isVertical(members[0]) {
                // Columns right to left; Japanese and Chinese run on without spaces.
                let text = members.sorted { $0.rect.midX > $1.rect.midX }.map(\.text).joined()
                return Block(text: text, rect: rect)
            }
            return Block(text: members[0].text, rect: rect)
        }

        // Rows: a block starts a new row when its top is below the middle of the row's first
        // block. Within a row, right to left.
        var rows: [[Block]] = []
        for block in blocks.sorted(by: { $0.rect.maxY > $1.rect.maxY }) {
            if let first = rows.last?.first, block.rect.maxY > first.rect.midY {
                rows[rows.count - 1].append(block)
            } else {
                rows.append([block])
            }
        }
        return rows.flatMap { $0.sorted { $0.rect.maxX > $1.rect.maxX } }.map(\.text).joined(separator: "\n")
    }

    /// Vision gives one string per printed line, so a sentence that wraps arrives split in two
    /// ("ご入館をお" / "断りしております。"). A line that nearly fills the widest line's width
    /// and does not end a sentence is a wrap: join it to the next line. Short lines (titles)
    /// keep their break.
    static func joinWrapped(_ lines: [Line]) -> String {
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
