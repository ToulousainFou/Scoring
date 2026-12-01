import Foundation

/// Détecte les impacts : écarts de couleur à la cible vierge, de la taille du calibre.
enum ImpactDetector {
    private static let maxShots = 60
    private static let minCoverage: Float = 0.45

    static func detect(
        _ image: RasterImage, calibration: Calibration, discipline: Discipline, calibre: Double
    ) -> [PointMM] {
        let span = discipline.outerDiameter + 2 * calibre
        let n = min(1500, Int((span * 30 / calibre).rounded()))
        let k = span / Double(n)
        let half = Double(n) / 2
        let target = image.rectified(calibration, span: span, side: n)
        let r = calibre / 2 / k
        let blackR = discipline.blackDiameter / 2 / k
        let maxR = (discipline.outerDiameter + calibre) / 2 / k

        var mask = deviationMask(target, n: n, blackR: blackR, maxR: maxR)

        // Couverture d'un disque au calibre, via des sommes cumulées par ligne.
        let ri = Int(r.rounded(.up))
        var rows: [(dy: Int, hw: Int)] = []
        var area = 0
        for dy in -ri...ri {
            let rest = r * r - Double(dy * dy)
            if rest < 0 { continue }
            let hw = Int(rest.squareRoot())
            rows.append((dy, hw))
            area += 2 * hw + 1
        }
        var prefix = [Int32](repeating: 0, count: (n + 1) * n)
        var coverage = [Float](repeating: 0, count: n * n)

        func updatePrefix(_ y: Int) {
            var s: Int32 = 0
            let base = y * (n + 1)
            for x in 0..<n {
                prefix[base + x] = s
                s += Int32(mask[y * n + x])
            }
            prefix[base + n] = s
        }
        func updateCoverage(_ ya: Int, _ yb: Int, _ xa: Int, _ xb: Int) {
            let y0 = max(ri, ya), y1 = min(n - 1 - ri, yb)
            let x0 = max(ri, xa), x1 = min(n - 1 - ri, xb)
            if y0 > y1 || x0 > x1 { return }
            for y in y0...y1 {
                for x in x0...x1 {
                    var s: Int32 = 0
                    for row in rows {
                        let b = (y + row.dy) * (n + 1) + x
                        s += prefix[b + row.hw + 1] - prefix[b - row.hw]
                    }
                    coverage[y * n + x] = Float(s) / Float(area)
                }
            }
        }

        for y in 0..<n { updatePrefix(y) }
        updateCoverage(0, n - 1, 0, n - 1)

        var found: [PointMM] = []
        while found.count < maxShots {
            var peak = 0
            for i in 1..<(n * n) where coverage[i] > coverage[peak] { peak = i }
            let best = coverage[peak]
            if best < minCoverage { break }

            // Centre du plateau de couverture maximale.
            let px = peak % n, py = peak / n
            var sx = 0.0, sy = 0.0, count = 0.0
            for y in max(0, py - ri)...min(n - 1, py + ri) {
                for x in max(0, px - ri)...min(n - 1, px + ri)
                where coverage[y * n + x] >= best - 0.03 {
                    sx += Double(x)
                    sy += Double(y)
                    count += 1
                }
            }
            let cx = sx / count, cy = sy / count
            found.append(PointMM(x: (cx + 0.5 - half) * k, y: (cy + 0.5 - half) * k))

            // On efface l'impact trouvé avant de chercher le suivant.
            let clear = r * 1.08
            let e = Int(clear.rounded(.up)) + 1
            let ix = Int(cx.rounded()), iy = Int(cy.rounded())
            for y in max(0, iy - e)...min(n - 1, iy + e) {
                for x in max(0, ix - e)...min(n - 1, ix + e)
                where hypot(Double(x) - cx, Double(y) - cy) <= clear {
                    mask[y * n + x] = 0
                }
                updatePrefix(y)
            }
            updateCoverage(iy - e - ri, iy + e + ri, ix - e - ri, ix + e + ri)
            coverage[peak] = 0
        }
        return found
    }

    /// 1 là où l'image s'écarte de la cible vierge attendue.
    private static func deviationMask(_ t: RasterImage, n: Int, blackR: Double, maxR: Double) -> [UInt8] {
        let half = Double(n) / 2
        let inner = 0.93 * blackR, outer = 1.07 * blackR
        let bins = Int(maxR.rounded(.up)) + 2
        var ringHist = [Int32](repeating: 0, count: bins * 768)
        var blackHist = [Int32](repeating: 0, count: 768)
        var whiteHist = [Int32](repeating: 0, count: 768)
        var whiteCount = 0

        for y in 0..<n {
            for x in 0..<n {
                let i = 4 * (y * n + x)
                if t.data[i + 3] == 0 { continue }
                let d = hypot(Double(x) + 0.5 - half, Double(y) + 0.5 - half)
                if d > maxR { continue }
                for c in 0..<3 {
                    let v = c * 256 + Int(t.data[i + c])
                    ringHist[Int(d) * 768 + v] += 1
                    if d < inner {
                        blackHist[v] += 1
                    } else if d > outer {
                        whiteHist[v] += 1
                    }
                }
                if d > outer { whiteCount += 1 }
            }
        }

        func median(_ h: [Int32], _ offset: Int) -> Int {
            var total: Int32 = 0
            for i in 0..<256 { total += h[offset + i] }
            var s: Int32 = 0
            for i in 0..<256 {
                s += h[offset + i]
                if 2 * s >= total { return i }
            }
            return 0
        }

        let black = (0..<3).map { median(blackHist, $0 * 256) }
        let white = whiteCount > 100 ? (0..<3).map { median(whiteHist, $0 * 256) } : [255, 255, 255]
        let contrast = max(40, (0..<3).map { white[$0] - black[$0] }.max() ?? 40)
        let threshold = Int(0.22 * Double(contrast))
        var ringMedian = [Int](repeating: 0, count: bins * 3)
        for b in 0..<bins {
            for c in 0..<3 { ringMedian[b * 3 + c] = median(ringHist, b * 768 + c * 256) }
        }

        var mask = [UInt8](repeating: 0, count: n * n)
        for y in 0..<n {
            for x in 0..<n {
                let i = 4 * (y * n + x)
                if t.data[i + 3] == 0 { continue }
                let d = hypot(Double(x) + 0.5 - half, Double(y) + 0.5 - half)
                if d > maxR { continue }
                var deviation = 0
                for c in 0..<3 {
                    let expected: Int
                    if d < inner {
                        expected = black[c]
                    } else if d > outer {
                        expected = white[c]
                    } else {
                        expected = ringMedian[Int(d) * 3 + c]
                    }
                    deviation = max(deviation, abs(Int(t.data[i + c]) - expected))
                }
                if deviation > threshold { mask[y * n + x] = 1 }
            }
        }
        return mask
    }
}
