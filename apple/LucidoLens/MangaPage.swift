import CoreGraphics
import Foundation

/// What a comic page's white space tells about its layout: where the panels are, and which
/// white shapes may be speech bubbles.
///
/// Vision misses short vertical bubbles on a full page ("うん！", "…兄…さん…" on a 770 px page,
/// 11-28) but reads them when the bubble is cropped and enlarged. And bubbles that sit side by
/// side in different panels must be read panel by panel, not straight across the row.
///
/// Rects are in image pixels with y growing upward, like the line boxes in `OCR`.
struct MangaPage {
    /// Panels in reading order: found by cutting the page along white gutters, top to bottom
    /// first, then right to left, and again inside each part.
    var panels: [CGRect]
    /// White shapes that look like speech bubbles, most text-like first.
    var bubbles: [CGRect]

    init?(_ image: CGImage) {
        let iw = image.width, ih = image.height
        guard iw > 0, ih > 0 else { return nil }
        let s = min(1.0, 800.0 / Double(max(iw, ih)))
        let w = max(1, Int(Double(iw) * s)), h = max(1, Int(Double(ih) * s))
        var gray = [UInt8](repeating: 255, count: w * h)
        let drawn = gray.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
        // Row 0 of the buffer is the top of the image.
        let white = gray.map { $0 > 200 }
        let total = w * h

        struct Region { var cells: [Int]; var minX: Int; var minY: Int; var maxX: Int; var maxY: Int }
        func fill(from start: Int, _ seen: inout [Bool], _ inside: (Int) -> Bool) -> Region {
            var r = Region(cells: [], minX: w, minY: h, maxX: 0, maxY: 0)
            var stack = [start]
            seen[start] = true
            while let i = stack.popLast() {
                r.cells.append(i)
                let x = i % w, y = i / w
                r.minX = min(r.minX, x); r.maxX = max(r.maxX, x); r.minY = min(r.minY, y); r.maxY = max(r.maxY, y)
                for (nx, ny) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)] where nx >= 0 && ny >= 0 && nx < w && ny < h {
                    let j = ny * w + nx
                    if !seen[j] && inside(j) { seen[j] = true; stack.append(j) }
                }
            }
            return r
        }
        func toImage(_ r: Region) -> CGRect {
            CGRect(x: Double(r.minX) / s, y: Double(ih) - Double(r.maxY + 1) / s,
                   width: Double(r.maxX - r.minX + 1) / s, height: Double(r.maxY - r.minY + 1) / s)
        }

        // Gutters: white connected to the page edge.
        var gutter = [Bool](repeating: false, count: total)
        for x in 0..<w { for y in [0, h - 1] where white[y * w + x] && !gutter[y * w + x] { _ = fill(from: y * w + x, &gutter) { white[$0] } } }
        for y in 0..<h { for x in [0, w - 1] where white[y * w + x] && !gutter[y * w + x] { _ = fill(from: y * w + x, &gutter) { white[$0] } } }

        // Panels: cut along bands that are almost all white. A bubble or a sound effect that
        // crosses a gutter only adds a few dark cells, so the cut still holds; joining regions
        // by connected white space did not (11-28: three panels came out as one).
        func whiteShare(row y: Int, _ x0: Int, _ x1: Int) -> Double {
            var n = 0; for x in x0..<x1 where white[y * w + x] { n += 1 }; return Double(n) / Double(max(1, x1 - x0))
        }
        func whiteShare(column x: Int, _ y0: Int, _ y1: Int) -> Double {
            var n = 0; for y in y0..<y1 where white[y * w + x] { n += 1 }; return Double(n) / Double(max(1, y1 - y0))
        }
        let dark = gray.map { $0 < 128 }
        func darkShare(row y: Int, _ x0: Int, _ x1: Int) -> Double {
            var n = 0; for x in x0..<x1 where dark[y * w + x] { n += 1 }; return Double(n) / Double(max(1, x1 - x0))
        }
        func darkShare(column x: Int, _ y0: Int, _ y1: Int) -> Double {
            var n = 0; for y in y0..<y1 where dark[y * w + x] { n += 1 }; return Double(n) / Double(max(1, y1 - y0))
        }
        /// Cut positions: middles of white runs at least `minGap` long that do not touch the ends
        /// and run along a panel border, a dark line across most of the region, on at least one
        /// side. Manga art is mostly white with thin lines, so whiteness alone cut panels into
        /// slivers (11-28).
        /// Some pages have black gutters (11-28): a band that is almost all dark counts as well.
        func cuts(_ count: Int, _ minGap: Int, _ whiteness: (Int) -> Double, _ darkness: (Int) -> Double) -> [Int] {
            func kind(_ i: Int) -> Int { i >= count ? 0 : whiteness(i) > 0.88 ? 1 : darkness(i) > 0.9 ? 2 : 0 }
            var out: [Int] = [], start = 0, current = 0
            for i in 0...count {
                let k = kind(i)
                if k == current { continue }
                if current != 0 {
                    let bordered = current == 2
                        || (max(0, start - 3)..<start).contains { darkness($0) > 0.5 }
                        || (i..<min(count, i + 3)).contains { darkness($0) > 0.5 }
                    if start > 0 && i < count && i - start >= minGap && bordered { out.append((start + i) / 2) }
                }
                current = k; start = i
            }
            return out
        }
        let minGap = max(3, Int(Double(max(w, h)) * 0.004))
        var leaves: [(x0: Int, y0: Int, x1: Int, y1: Int)] = []
        func cut(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int, _ depth: Int) {
            guard depth < 8, x1 - x0 > minGap * 4, y1 - y0 > minGap * 4 else { leaves.append((x0, y0, x1, y1)); return }
            let rows = cuts(y1 - y0, minGap, { whiteShare(row: y0 + $0, x0, x1) }, { darkShare(row: y0 + $0, x0, x1) })
            if !rows.isEmpty {
                let edges = [y0] + rows.map { y0 + $0 } + [y1]
                for i in 0..<(edges.count - 1) { cut(x0, edges[i], x1, edges[i + 1], depth + 1) }
                return
            }
            let columns = cuts(x1 - x0, minGap, { whiteShare(column: x0 + $0, y0, y1) }, { darkShare(column: x0 + $0, y0, y1) })
            if !columns.isEmpty {
                let edges = [x0] + columns.map { x0 + $0 } + [x1]
                // Right to left.
                for i in stride(from: edges.count - 2, through: 0, by: -1) { cut(edges[i], y0, edges[i + 1], y1, depth + 1) }
                return
            }
            // A slanted gutter between panels on one row (11-28): split at its middle.
            if let x = slantedColumn(x0, y0, x1, y1) {
                cut(x, y0, x1, y1, depth + 1)
                cut(x0, y0, x, y1, depth + 1)
                return
            }
            leaves.append((x0, y0, x1, y1))
        }
        /// The middle x of a white line from top to bottom that leans up to 15 % of the height,
        /// with a dark border beside it, or nil.
        func slantedColumn(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int) -> Int? {
            let height = y1 - y0, maxLean = height * 15 / 100
            guard height > 20, maxLean >= 2 else { return nil }
            let allowedMisses = height / 10
            var best: (x: Int, misses: Int)?
            for top in stride(from: x0 + minGap * 2, to: x1 - minGap * 2, by: 2) {
                for lean in stride(from: -maxLean, through: maxLean, by: 2) where lean != 0 {
                    let bottom = top + lean
                    guard bottom > x0 + minGap, bottom < x1 - minGap else { continue }
                    var misses = 0, borderRows = 0
                    for y in y0..<y1 {
                        let x = top + (y - y0) * lean / height
                        if !(white[y * w + x - 1] && white[y * w + x] && white[y * w + x + 1]) {
                            misses += 1
                            if misses > allowedMisses { break }
                        }
                    }
                    guard misses <= allowedMisses, misses < (best?.misses ?? Int.max) else { continue }
                    for y in y0..<y1 {
                        let x = top + (y - y0) * lean / height
                        var border = false
                        for off in 2...5 {
                            if x - off >= x0 && dark[y * w + x - off] { border = true; break }
                            if x + off < x1 && dark[y * w + x + off] { border = true; break }
                        }
                        if border { borderRows += 1 }
                    }
                    if misses <= allowedMisses && borderRows > height / 2 && misses < (best?.misses ?? Int.max) {
                        best = (top + lean / 2, misses)
                    }
                }
            }
            return best?.x
        }
        cut(0, 0, w, h, 0)
        panels = leaves.map { l in
            CGRect(x: Double(l.x0) / s, y: Double(ih) - Double(l.y1) / s, width: Double(l.x1 - l.x0) / s, height: Double(l.y1 - l.y0) / s)
        }

        // Bubbles: closed white shapes of bubble size with dark marks (text) inside.
        var seenWhite = gutter
        var found: [(rect: CGRect, score: Int)] = []
        func consider(_ r: Region) {
            let area = r.cells.count, bw = r.maxX - r.minX + 1, bh = r.maxY - r.minY + 1
            guard area > total / 700, area < total / 12, bw >= 10, bh >= 10,
                  Double(area) / Double(bw * bh) > 0.4 else { return }
            // Marks inside: cells between the shape's left and right edge on each row that are
            // not part of the shape.
            var left = [Int](repeating: Int.max, count: bh), right = [Int](repeating: -1, count: bh)
            for c in r.cells { let row = c / w - r.minY, x = c % w; left[row] = min(left[row], x); right[row] = max(right[row], x) }
            var rowCount = [Int](repeating: 0, count: bh)
            for c in r.cells { rowCount[c / w - r.minY] += 1 }
            var marks = 0
            for row in 0..<bh where right[row] >= left[row] { marks += (right[row] - left[row] + 1) - rowCount[row] }
            let ratio = Double(marks) / Double(area)
            guard ratio > 0.02, ratio < 0.6 else { return }
            found.append((toImage(r), marks))
        }
        for i in 0..<total where white[i] && !seenWhite[i] { consider(fill(from: i, &seenWhite) { white[$0] }) }
        bubbles = found.sorted { $0.score > $1.score }.map(\.rect)
    }
}
