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
        // Under memory pressure Vision sometimes fails a request outright (11-28): try once more.
        func both() async throws -> ([Line], [Line]) {
            async let korean = lines(image, koLangs, correct: false)
            async let japanese = lines(image, jaLangs, correct: false)
            return try await (korean, japanese)
        }
        let koLines: [Line], jaLines: [Line]
        do { (koLines, jaLines) = try await both() } catch {
            try await Task.sleep(for: .milliseconds(500))
            (koLines, jaLines) = try await both()
        }
        let ko = layout(koLines), ja = layout(jaLines)
        // Compare counts, not only shares: on a Japanese sign the Korean pass returned
        // "☆치 5t" on the simulator, where one Hangul letter out of three passed a share test.
        let hangul = count(ko, isHangul)
        let cjk = count(ja) { isKana($0) || isHan($0) }
        let languages: [String]
        var quick: [Line]?
        if hangul >= 4, hangul >= cjk, share(of: ko, in: isHangul) > 0.3 {
            languages = koLangs; quick = koLines
        } else if cjk >= 4, share(of: ja, in: { isKana($0) || isHan($0) }) > 0.3 {
            if share(of: ja, in: isKana) > 0.05 { languages = jaLangs; quick = jaLines } else { languages = ["zh-Hans", "zh-Hant", "en-US"] }
        } else {
            languages = ["en-US", "de-DE", "fr-FR", "es-ES", "pt-BR", "it-IT"]
        }
        let fallback: [Line]
        if let quick { fallback = quick } else { fallback = try await lines(image, languages, correct: false) }
        let found = await corrected(image, languages, within: 2.5) ?? fallback
        return await read(image, found, languages: languages)
    }

    /// Text in reading order. On a comic page, also reads each speech bubble again on its own:
    /// on a full page Vision misses short bubbles ("うん！") and sometimes reads a bubble's
    /// columns as horizontal scraps ("そ / な！ / ないし大", 11-28), but reads the bubble
    /// right once it is cropped and enlarged. Then orders the text panel by panel.
    static func read(_ image: CGImage, _ found: [Line], languages: [String]) async -> String {
        guard isVerticalPage(found), let page = MangaPage(image) else { return layout(found) }
        // Text blocks found on the page (caption boxes on a panel edge are not closed white
        // shapes, and read whole their furigana got mixed in: "未来を夢見て" came out as
        // "未来を戴影て", 11-28), scraps, then white shapes with no text yet.
        let empty = page.bubbles.filter { b in !found.contains { b.contains(CGPoint(x: $0.rect.midX, y: $0.rect.midY)) } }
        let lines = await rereadBubbles(image, textRegions(found) + stackedScraps(found) + empty, found, languages: languages)
        let more = await addMissed(image, page.panels, lines, languages: languages)
        return verticalLayout(lines + more, panels: page.panels).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Areas where Vision read vertical text as rows of short horizontal scraps stacked on each
    /// other ("帰お補 / つ願助 / てい監", 11-28), to be read again like bubbles.
    /// Areas around vertical columns, with room for furigana, joined where they touch.
    static func textRegions(_ lines: [Line]) -> [CGRect] {
        var rects = lines.filter(isVertical).map { $0.rect.insetBy(dx: -$0.rect.width * 0.7, dy: -$0.rect.width * 0.5) }
        var joined = true
        while joined {
            joined = false
            search: for i in rects.indices {
                for j in rects.indices where j > i && rects[i].intersects(rects[j]) {
                    rects[i] = rects[i].union(rects[j]); rects.remove(at: j); joined = true
                    break search
                }
            }
        }
        return rects
    }

    static func stackedScraps(_ lines: [Line]) -> [CGRect] {
        let scraps = lines.filter { l in
            !isVertical(l) && l.text.count <= 5 && l.text.unicodeScalars.contains { isKana($0) || isHan($0) }
        }
        var parent = Array(scraps.indices)
        func root(_ i: Int) -> Int { var i = i; while parent[i] != i { i = parent[i] }; return i }
        for i in scraps.indices {
            for j in scraps.indices where j > i {
                let a = scraps[i].rect, b = scraps[j].rect
                let across = min(a.maxX, b.maxX) - max(a.minX, b.minX)
                let gap = max(a.minY, b.minY) - min(a.maxY, b.maxY)
                if across > min(a.width, b.width) * 0.5 && gap < max(a.height, b.height) * 1.5 { parent[root(j)] = root(i) }
            }
        }
        let groups = Dictionary(grouping: scraps.indices, by: root).values.filter { $0.count >= 2 }
        return groups.map { g in
            let r = g.map { scraps[$0].rect }.reduce(scraps[g[0]].rect) { $0.union($1) }
            return r.insetBy(dx: -r.width * 0.15, dy: -r.height * 0.1)
        }
    }

    static func rereadBubbles(_ image: CGImage, _ bubbles: [CGRect], _ found: [Line], languages: [String]) async -> [Line] {
        func inside(_ b: CGRect) -> [Int] {
            found.indices.filter { b.insetBy(dx: -4, dy: -4).contains(CGPoint(x: found[$0].rect.midX, y: found[$0].rect.midY)) }
        }
        // Shapes with text in them are surely bubbles: read those first, then empty ones.
        let withText = bubbles.filter { !inside($0).isEmpty }, empty = bubbles.filter { inside($0).isEmpty }
        let todo = Array((withText + empty).prefix(36))
        var results: [(bubble: CGRect, lines: [Line])] = []
        // Four at a time keeps memory low on phones; past 5 s the page text is used as it is.
        let started = Date()
        for start in stride(from: 0, to: todo.count, by: 4) where Date().timeIntervalSince(started) < 5 {
            let chunk = todo[start..<min(start + 4, todo.count)]
            let read = await withTaskGroup(of: (CGRect, [Line]).self) { group in
                for b in chunk { group.addTask { (b, await within(2) { await readCrop(image, b, languages: languages) } ?? []) } }
                var all: [(CGRect, [Line])] = []
                for await r in group { all.append(r) }
                return all
            }
            results += read.map { (bubble: $0.0, lines: $0.1) }
        }
        var drop = Set<Int>(), extra: [Line] = []
        for (bubble, crop) in results where !crop.isEmpty {
            let old = inside(bubble).filter { !drop.contains($0) }
            let oldChars = old.reduce(0) { $0 + found[$1].text.count }
            let cropChars = crop.reduce(0) { $0 + $1.text.count }
            let scraps = old.contains { !isVertical(found[$0]) }
            // Scraps give way to a crop that read at least half as much; a crop that kept only a
            // letter of horizontal text must not replace it ("い" for a whole caption, 11-28).
            if old.isEmpty || Double(cropChars) >= Double(oldChars) * (scraps ? 0.5 : 0.8) {
                drop.formUnion(old)
                extra += crop
            }
        }
        return dedupe(found.indices.filter { !drop.contains($0) }.map { found[$0] } + extra)
    }

    /// A bubble whose outline is broken joins the white around it and is not found as a shape
    /// ("え、でも…" on a 770 px page, 11-28). Each panel is read enlarged as well, and columns
    /// that overlap nothing read so far are added. Nothing already read is replaced.
    static func addMissed(_ image: CGImage, _ panels: [CGRect], _ lines: [Line], languages: [String]) async -> [Line] {
        let todo = panels.filter { min($0.width, $0.height) >= 80 }
            .sorted { $0.width * $0.height > $1.width * $1.height }.prefix(8)
        var found: [Line] = []
        let started = Date()
        for start in stride(from: 0, to: todo.count, by: 4) where Date().timeIntervalSince(started) < 2 {
            let chunk = todo[todo.startIndex + start..<min(todo.startIndex + start + 4, todo.endIndex)]
            found += await withTaskGroup(of: [Line].self) { group in
                for panel in chunk { group.addTask { await within(2) { await readCrop(image, panel, languages: languages, targets: [500]) } ?? [] } }
                var all: [Line] = []
                for await r in group { all += r }
                return all
            }
        }
        var added: [Line] = []
        for line in found where line.text.unicodeScalars.filter({ isKana($0) || isHan($0) }).count >= 2 && isVertical(line) {
            let clear = (lines + added).allSatisfy { !$0.rect.insetBy(dx: -4, dy: -4).intersects(line.rect) }
            if clear { added.append(line) }
        }
        return added
    }

    /// Vision sometimes returns the same column twice, and a crop can overlap text kept from the
    /// page ("言ってることは言ってることは", 11-28). Keeps the longer of two lines that mostly
    /// cover each other.
    static func dedupe(_ lines: [Line]) -> [Line] {
        // A vertical box two or more columns wide holding one column of text is Vision giving
        // two columns one box ("コラボ案件でね" over "デザイナーとの", 11-28). It gives way to the
        // lines it covers and keeps only the part beside them.
        func joined(_ l: Line) -> Bool {
            l.rect.height >= l.rect.width && l.rect.width > 1.8 * l.rect.height / CGFloat(max(1, l.text.count))
        }
        var kept: [Line] = []
        for var line in lines.sorted(by: { joined($0) != joined($1) ? !joined($0) : $0.text.count > $1.text.count }) {
            func overlapping(_ r: CGRect) -> [Line] {
                kept.filter { k in
                    let i = k.rect.intersection(r)
                    return !i.isNull && i.width * i.height > min(r.width * r.height, k.rect.width * k.rect.height) * 0.5
                }
            }
            let under = overlapping(line.rect)
            if !under.isEmpty && joined(line) && !under.contains(where: { $0.text == line.text }) {
                let left = under.map(\.rect.minX).min()!, right = under.map(\.rect.maxX).max()!
                let leftPart = CGRect(x: line.rect.minX, y: line.rect.minY, width: max(0, left - line.rect.minX), height: line.rect.height)
                let rightPart = CGRect(x: right, y: line.rect.minY, width: max(0, line.rect.maxX - right), height: line.rect.height)
                let rest = leftPart.width >= rightPart.width ? leftPart : rightPart
                if rest.width > line.rect.height / CGFloat(max(1, line.text.count)) * 0.6 {
                    line.rect = rest
                    if overlapping(rest).isEmpty { kept.append(line) }
                }
                continue
            }
            if under.isEmpty { kept.append(line) }
        }
        return kept
    }

    /// One bubble: crop with a margin, enlarge, read, and map the boxes back to the page.
    /// Vision's reading of a small crop changes with its size: "一生に一人で" came out as
    /// "一生にごんで" at 2.2x and right at 3x, while other bubbles went the other way (11-28). So a
    /// crop is read at up to three sizes and the reading Vision is surer of wins (11-28: 23 test
    /// pages went from 91.4 % to 94.1 % of characters right).
    static func readCrop(_ image: CGImage, _ bubble: CGRect, languages: [String], targets: [CGFloat] = [200, 300, 500]) async -> [Line] {
        let ih = CGFloat(image.height)
        let pad = max(4, min(bubble.width, bubble.height) * 0.05)
        // CGImage cropping counts y from the top.
        let top = CGRect(x: bubble.minX - pad, y: ih - bubble.maxY - pad, width: bubble.width + 2 * pad, height: bubble.height + 2 * pad)
            .intersection(CGRect(x: 0, y: 0, width: CGFloat(image.width), height: ih)).integral
        guard top.width > 4, top.height > 4, let crop = image.cropping(to: top) else { return [] }
        let side = min(top.width, top.height)
        var scales: [CGFloat] = []
        for target in targets {
            let k = min(3, max(1, target / side))
            if scales.allSatisfy({ abs($0 - k) > 0.3 }) { scales.append(k) }
        }
        let readings = await withTaskGroup(of: (k: CGFloat, lines: [Line], score: Double).self) { group in
            for k in scales { group.addTask { await readCrop(crop, top, k: k, imageHeight: ih, languages: languages) } }
            var all: [(k: CGFloat, lines: [Line], score: Double)] = []
            for await r in group { all.append(r) }
            return all
        }
        // Ties go to the smaller size, which held up better over the test pages.
        let best = readings.max { a, b in a.score != b.score ? a.score < b.score : a.k > b.k }
        #if DEBUG
        if ProcessInfo.processInfo.environment["LUCIDO_OCR_DEBUG"] == "1" {
            for r in readings.sorted(by: { $0.k < $1.k }) {
                FileHandle.standardError.write("crop x\(Int(top.minX)) y\(Int(top.minY)) w\(Int(top.width)) h\(Int(top.height)) k\(String(format: "%.2f", r.k)) score \(String(format: "%.1f", r.score))\(r.k == best?.k ? " *" : ""): \(r.lines.map(\.text).joined(separator: " | "))\n".data(using: .utf8)!)
            }
        }
        #endif
        return best?.lines ?? []
    }

    private static func readCrop(_ crop: CGImage, _ top: CGRect, k: CGFloat, imageHeight ih: CGFloat, languages: [String]) async -> (k: CGFloat, lines: [Line], score: Double) {
        let margin: CGFloat = 40
        let cw = Int(top.width * k + 2 * margin), ch = Int(top.height * k + 2 * margin)
        guard let ctx = CGContext(data: nil, width: cw, height: ch, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return (k, [], 0) }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: cw, height: ch))
        ctx.interpolationQuality = .high
        ctx.draw(crop, in: CGRect(x: margin, y: margin, width: top.width * k, height: top.height * k))
        // Language correction on a small crop is quick and fixed more than it broke on 8 pages
        // ("仲間だろうが無" became "仲間だろうが！！", stray lines went away, 11-28).
        guard let canvas = ctx.makeImage(), let found = try? await scoredLines(canvas, languages, correct: true) else { return (k, [], 0) }
        let bottom = ih - top.maxY  // the crop's bottom edge, y up
        var score = 0.0
        // Readings printed beside kanji are read more often at larger sizes; they must not
        // make a worse reading of the text itself win, so only columns near full width count.
        let widest = found.filter { isColumnPiece($0.line) }.map(\.line.rect.width).max() ?? 0
        let kept: [Line] = found.compactMap { item in
            let r = item.line.rect
            let mapped = CGRect(x: top.minX + (r.minX - margin) / k, y: bottom + (r.minY - margin) / k, width: r.width / k, height: r.height / k)
            let l: Line = (item.line.text, mapped)
            guard isColumnPiece(l) else { return nil }
            // Kana and kanji count for the reading; Latin letters and digits inside a vertical
            // bubble are almost always misreadings ("糖娃ZE", "1ず").
            let scalars = l.text.unicodeScalars
            let cjk = scalars.filter { isKana($0) || isHan($0) }.count
            let latin = scalars.filter { $0.isASCII && $0.properties.isAlphabetic || ("0"..."9").contains($0) }.count
            if r.width >= widest * 0.7 { score += Double(item.confidence) * Double(cjk) }
            score -= Double(latin)
            return l
        }
        return (k, kept, score)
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
    static func corrected(_ image: CGImage, _ languages: [String], within seconds: Double) async -> [Line]? {
        await within(seconds) { try? await lines(image, languages, correct: true) }
    }

    /// The work's result, or nil when it does not finish in time (it is then cancelled). Vision
    /// stalls now and then, most under memory pressure (a page took 72 s once, 11-28).
    static func within<T: Sendable>(_ seconds: Double, _ op: @escaping @Sendable () async -> T?) async -> T? {
        let work = Task { await op() }
        let gate = Gate()
        let result: T? = await withCheckedContinuation { continuation in
            Task {
                let value = await work.value
                if gate.claim() { continuation.resume(returning: value) }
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
        layout(try await lines(image, languages, correct: correct))
    }

    static func lines(_ image: CGImage, _ languages: [String], correct: Bool) async throws -> [Line] {
        try await scoredLines(image, languages, correct: correct).map(\.line)
    }

    static func scoredLines(_ image: CGImage, _ languages: [String], correct: Bool) async throws -> [(line: Line, confidence: Float)] {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = correct
        request.recognitionLanguages = languages.map { Locale.Language(identifier: $0) }
        let observations = try await request.perform(on: image)
        // Boxes come normalized; scale to pixels so a column's height and width compare honestly
        // (y still grows upward).
        let w = CGFloat(image.width), h = CGFloat(image.height)
        return observations.compactMap { o in
            let r = o.boundingBox.cgRect
            return o.topCandidates(1).first.map {
                (line: ($0.string, CGRect(x: r.minX * w, y: r.minY * h, width: r.width * w, height: r.height * h)), confidence: $0.confidence)
            }
        }
    }

    typealias Line = (text: String, rect: CGRect)

    /// Puts recognized lines in reading order and joins the pieces of one sentence or bubble.
    /// Comics and many Japanese signs are written in vertical columns read right to left; Vision
    /// returns each column on its own, so reading them like horizontal lines reversed whole
    /// sentences (11-28: "見つけて / たくさん / 好きなものを / 君はいつでも").
    static func layout(_ lines: [Line]) -> String {
        if isVerticalPage(lines) {
            return verticalLayout(lines).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        // Vision does not always return lines in reading order (a wrapped Chinese line came
        // back first, 11-22), so sort by position: top to bottom, then left to right on a row.
        let sorted = lines.sorted { a, b in
            let sameRow = abs(a.rect.midY - b.rect.midY) < min(a.rect.height, b.rect.height) / 2
            return sameRow ? a.rect.minX < b.rect.minX : a.rect.midY > b.rect.midY
        }
        return joinWrapped(sorted).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func isVerticalPage(_ lines: [Line]) -> Bool {
        let vertical = lines.filter(isVertical)
        let horizontal = lines.filter { !isVertical($0) && $0.text.count >= 2 }
        return vertical.count >= 2 && vertical.count >= horizontal.count
    }

    /// A vertical column, or one or two characters that may end one ("が" left over at the
    /// bottom of a bubble's last column, 11-28).
    static func isColumnPiece(_ line: Line) -> Bool {
        isVertical(line) || (line.text.count <= 2 && line.rect.height >= line.rect.width * 0.8
            && line.text.unicodeScalars.contains { isKana($0) || isHan($0) })
    }

    static func isVertical(_ line: Line) -> Bool {
        line.text.count >= 2 && line.rect.height > line.rect.width * 1.4
            && line.text.unicodeScalars.contains { isKana($0) || isHan($0) }
    }

    /// One output line per speech bubble or text block, in manga reading order: blocks that sit
    /// side by side are read right to left, rows of blocks top to bottom.
    /// Vertical "…" comes back as runs of "・", "…" and dots ("・兄…・…・・さん…・・", 11-28),
    /// and the translation kept them ("·형…·…··씨…"). Each run becomes one "…".
    static func tidyDots(_ text: String) -> String {
        var out = "", run = ""
        // A lone "・" between words separates them ("質量・速度"); at either end of a line it is
        // part of a "…".
        func flush(atEnd: Bool) {
            if run.isEmpty { return }
            let dots = run.filter { "・…‥⋯･".contains($0) }.count
            let periods = run.filter { ".．".contains($0) }.count
            // After hiragana it is a "…" read short ("そんなの・っ！", 11-28); names and nouns
            // are joined after katakana or kanji.
            let afterHiragana = out.unicodeScalars.last.map { (0x3041...0x309F).contains($0.value) } ?? false
            let edge = out.isEmpty || atEnd || afterHiragana
            out += dots > 0 && (run.count >= 2 || edge) || run.contains("…") || run.contains("⋯") || periods >= 3 ? "…" : run
            run = ""
        }
        for ch in text {
            if "・…‥⋯･.．。".contains(ch) { run.append(ch) } else { flush(atEnd: false); out.append(ch) }
        }
        flush(atEnd: true)
        return out
    }

    static func verticalLayout(_ all: [Line], panels: [CGRect] = []) -> String {
        let columns = all.filter(isVertical)
        let widths = columns.map(\.rect.width).sorted()
        let typical = widths[widths.count / 2]

        // Furigana: tiny kana columns printed beside kanji. They repeat the reading and, read as
        // text, break the sentence, so drop kana-only columns much narrower than the body text.
        // Small horizontal lines without kana on a vertical page are watermarks and credits
        // ("転載禁止", "Do not repost! By. toco", 11-28), read as garbage. Drop them too, but
        // keep large signs such as "理科準備室".
        let body = all.filter { line in
            let kanaOnly = line.text.unicodeScalars.allSatisfy { isKana($0) || !$0.properties.isAlphabetic }
            // Readings are printed in hiragana; a katakana column is a name or a word
            // ("フェルンは", "デザイナーとの", 11-28).
            let hiragana = line.text.unicodeScalars.allSatisfy { (0x3041...0x309F).contains($0.value) || !$0.properties.isAlphabetic }
            if kanaOnly && hiragana && line.rect.height >= line.rect.width * 0.8 {
                if line.rect.width < typical * 0.6 { return false }
                // Beside a kanji column at least 1.4 times wider: its reading ("た" next to
                // "役に立ったり", "みらい" next to "未来を夢見ては", 11-28).
                let besideKanji = all.contains { o in
                    let gap = max(o.rect.minX, line.rect.minX) - min(o.rect.maxX, line.rect.maxX)
                    let overlap = min(o.rect.maxY, line.rect.maxY) - max(o.rect.minY, line.rect.minY)
                    // Smaller letters, not only a narrower box: "だけじゃなく" beside "呪力の強弱" is
                    // body text in a narrow box (11-28).
                    let glyph = line.rect.height / CGFloat(max(1, line.text.count))
                    let baseGlyph = o.rect.height / CGFloat(max(1, o.text.count))
                    return o.rect.width >= line.rect.width * 1.4 && glyph < baseGlyph * 0.75 && gap < o.rect.width * 0.5 && overlap > 0
                        && o.text.unicodeScalars.contains(where: isHan)
                }
                if besideKanji { return false }
            }
            if !isColumnPiece(line) && !line.text.unicodeScalars.contains(where: isKana)
                && (!line.text.unicodeScalars.contains(where: isHan) || line.rect.height < typical * 1.2) { return false }
            return true
        }

        // Group columns of the same bubble: close side by side, overlapping vertically, same size.
        var parent = Array(body.indices)
        func root(_ i: Int) -> Int { var i = i; while parent[i] != i { parent[i] = parent[parent[i]]; i = parent[i] }; return i }
        for i in body.indices where isColumnPiece(body[i]) {
            for j in body.indices where j > i && isColumnPiece(body[j]) {
                let a = body[i].rect, b = body[j].rect
                let gap = max(a.minX, b.minX) - min(a.maxX, b.maxX)
                let overlap = min(a.maxY, b.maxY) - max(a.minY, b.minY)
                let size = max(a.width, b.width) / max(1, min(a.width, b.width))
                if gap < typical * 0.8 && overlap > min(a.height, b.height) * 0.25 && size < 2.2 {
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
                return Block(text: tidyDots(text), rect: rect)
            }
            return Block(text: tidyDots(members[0].text), rect: rect)
        }

        guard panels.count >= 2 else { return readingOrder(blocks, \.rect).map(\.text).joined(separator: "\n") }
        // Panel by panel: all of a panel's bubbles before the next panel's, even when a bubble in
        // the next panel sits higher on the row.
        func panel(of block: Block) -> Int {
            let c = CGPoint(x: block.rect.midX, y: block.rect.midY)
            let containing = panels.indices.filter { panels[$0].contains(c) }
            if let i = containing.min(by: { panels[$0].width * panels[$0].height < panels[$1].width * panels[$1].height }) { return i }
            func distance(_ r: CGRect) -> CGFloat { hypot(max(r.minX - c.x, 0, c.x - r.maxX), max(r.minY - c.y, 0, c.y - r.maxY)) }
            return panels.indices.min { distance(panels[$0]) < distance(panels[$1]) } ?? 0
        }
        // `panels` already come in reading order.
        let byPanel = Dictionary(grouping: blocks, by: panel(of:))
        return panels.indices.flatMap { readingOrder(byPanel[$0] ?? [], \.rect) }.map(\.text).joined(separator: "\n")
    }

    /// Manga order for boxes, by cutting along empty bands: when a horizontal band with no box
    /// splits them, the upper group comes first; when a vertical band does, the right group
    /// comes first; each group is cut again. Boxes that cannot be split go right to left.
    /// (Row-by-row reading put a lower bubble on the right after a higher one on the left of the
    /// same panel, 11-28.)
    static func readingOrder<T>(_ items: [T], _ rect: (T) -> CGRect) -> [T] {
        guard items.count > 1 else { return items }
        if let bands = split(items, rect, vertical: false), bands.count > 1 {
            return bands.flatMap { readingOrder($0, rect) }
        }
        if let columns = split(items, rect, vertical: true), columns.count > 1 {
            return columns.flatMap { readingOrder($0, rect) }
        }
        return items.sorted { rect($0).maxX > rect($1).maxX }
    }

    /// Groups split by empty bands, in reading order: top to bottom (y grows upward), or right
    /// to left. Each box is shrunk a little so touching tails and slanted borders still split.
    private static func split<T>(_ items: [T], _ rect: (T) -> CGRect, vertical: Bool) -> [[T]]? {
        func span(_ t: T) -> (lo: CGFloat, hi: CGFloat) {
            let r = rect(t)
            let lo = vertical ? r.minX : r.minY, hi = vertical ? r.maxX : r.maxY
            let shrink = (hi - lo) * 0.08
            return (lo + shrink, hi - shrink)
        }
        // Highest first: the top band (y up) or the rightmost column.
        let sorted = items.sorted { span($0).hi > span($1).hi }
        var groups: [[T]] = []
        var low = CGFloat.infinity
        for item in sorted {
            let s = span(item)
            if groups.isEmpty || s.hi < low {
                groups.append([item])
                low = s.lo
            } else {
                groups[groups.count - 1].append(item)
                low = min(low, s.lo)
            }
        }
        return groups.count > 1 ? groups : nil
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
