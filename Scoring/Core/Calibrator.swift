import Foundation

/// Calibrage automatique : repère le visuel noir, puis affine son contour en ellipse.
enum Calibrator {
    private struct Gray {
        var w: Int
        var h: Int
        var d: [Float]
    }

    private struct Ellipse {
        var quality: Double
        var cx: Double
        var cy: Double
        var m: [Double]
    }

    static func calibrate(_ image: RasterImage, blackRadius: Double) -> Calibration? {
        guard image.width > 50, image.height > 50 else { return nil }
        let gray = luminance(image)
        let factor = max(1, Int((Double(max(gray.w, gray.h)) / 400).rounded(.up)))
        // Le flou efface les lignes fines et les chiffres imprimés.
        let small = blur(shrink(gray, factor), radius: 4)
        guard let e = findBlackDisc(small) else { return nil }

        let f = Double(factor)
        let c = ((e.cx + 0.5) * f - 0.5, (e.cy + 0.5) * f - 0.5)
        let (center, m) = refine(gray, center: c, matrix: e.m.map { $0 * f })
        return Calibration(
            cx: center.0, cy: center.1,
            m11: m[0] / blackRadius, m12: m[1] / blackRadius,
            m21: m[2] / blackRadius, m22: m[3] / blackRadius
        )
    }

    // MARK: - Prétraitement

    private static func luminance(_ image: RasterImage) -> Gray {
        var d = [Float](repeating: 0, count: image.width * image.height)
        for i in 0..<d.count {
            let r = Float(image.data[4 * i])
            let g = Float(image.data[4 * i + 1])
            let b = Float(image.data[4 * i + 2])
            d[i] = 0.299 * r + 0.587 * g + 0.114 * b
        }
        return Gray(w: image.width, h: image.height, d: d)
    }

    private static func shrink(_ g: Gray, _ f: Int) -> Gray {
        if f == 1 { return g }
        let w = g.w / f, h = g.h / f
        var d = [Float](repeating: 0, count: w * h)
        let area = Float(f * f)
        for y in 0..<h {
            for x in 0..<w {
                var s: Float = 0
                for j in 0..<f {
                    let row = (y * f + j) * g.w + x * f
                    for i in 0..<f { s += g.d[row + i] }
                }
                d[y * w + x] = s / area
            }
        }
        return Gray(w: w, h: h, d: d)
    }

    private static func blur(_ g: Gray, radius: Int) -> Gray {
        let horizontal = blurPass(g.d, lines: g.h, length: g.w, lineStride: g.w, step: 1, r: radius)
        let both = blurPass(horizontal, lines: g.w, length: g.h, lineStride: 1, step: g.w, r: radius)
        return Gray(w: g.w, h: g.h, d: both)
    }

    private static func blurPass(
        _ src: [Float], lines: Int, length: Int, lineStride: Int, step: Int, r: Int
    ) -> [Float] {
        var out = [Float](repeating: 0, count: src.count)
        for l in 0..<lines {
            let base = l * lineStride
            var sum: Float = 0
            var count: Float = 0
            for k in 0..<min(r, length) {
                sum += src[base + k * step]
                count += 1
            }
            for k in 0..<length {
                if k + r < length {
                    sum += src[base + (k + r) * step]
                    count += 1
                }
                if k - r - 1 >= 0 {
                    sum -= src[base + (k - r - 1) * step]
                    count -= 1
                }
                out[base + k * step] = sum / count
            }
        }
        return out
    }

    private static func otsu(_ g: Gray) -> Float {
        var hist = [Double](repeating: 0, count: 256)
        for v in g.d { hist[min(255, max(0, Int(v)))] += 1 }
        let n = Double(g.d.count)
        var total = 0.0
        for i in 0..<256 { total += Double(i) * hist[i] }
        var w = 0.0, s = 0.0, best = -1.0, threshold = 127.0
        for i in 0..<256 {
            w += hist[i]
            s += Double(i) * hist[i]
            if w == 0 || w == n { continue }
            let m0 = s / w
            let m1 = (total - s) / (n - w)
            let variance = w * (n - w) * (m0 - m1) * (m0 - m1)
            if variance > best {
                best = variance
                threshold = (m0 + m1) / 2
            }
        }
        return Float(threshold)
    }

    // MARK: - Recherche du visuel noir

    private static func findBlackDisc(_ g: Gray) -> Ellipse? {
        let t = otsu(g)
        let w = g.w, h = g.h, n = w * h
        var labels = [Int32](repeating: 0, count: n)
        var stack: [Int] = []
        var id: Int32 = 0
        var best: Ellipse?

        for start in 0..<n {
            if labels[start] != 0 || g.d[start] >= t { continue }
            id += 1
            var x0 = w, x1 = 0, y0 = h, y1 = 0
            labels[start] = id
            stack.append(start)
            while let p = stack.popLast() {
                let x = p % w, y = p / w
                x0 = min(x0, x)
                x1 = max(x1, x)
                y0 = min(y0, y)
                y1 = max(y1, y)
                if x > 0, labels[p - 1] == 0, g.d[p - 1] < t {
                    labels[p - 1] = id
                    stack.append(p - 1)
                }
                if x < w - 1, labels[p + 1] == 0, g.d[p + 1] < t {
                    labels[p + 1] = id
                    stack.append(p + 1)
                }
                if y > 0, labels[p - w] == 0, g.d[p - w] < t {
                    labels[p - w] = id
                    stack.append(p - w)
                }
                if y < h - 1, labels[p + w] == 0, g.d[p + w] < t {
                    labels[p + w] = id
                    stack.append(p + w)
                }
            }
            // On ignore ce qui touche le bord (table sombre) et les petites taches.
            if x0 == 0 || y0 == 0 || x1 == w - 1 || y1 == h - 1 { continue }
            if x1 - x0 < w / 20 || y1 - y0 < h / 20 { continue }

            if let e = ellipse(labels, id: id, width: w, height: h, x0: x0, x1: x1, y0: y0, y1: y1),
               e.quality > (best?.quality ?? 0) {
                best = e
            }
        }
        return best
    }

    /// Moments de la forme, trous rebouchés ; nil si elle n'est pas elliptique.
    private static func ellipse(
        _ labels: [Int32], id: Int32, width w: Int, height h: Int,
        x0: Int, x1: Int, y0: Int, y1: Int
    ) -> Ellipse? {
        let bw = x1 - x0 + 3, bh = y1 - y0 + 3
        var outside = [Bool](repeating: false, count: bw * bh)
        outside[0] = true
        var stack = [0]
        while let p = stack.popLast() {
            let x = p % bw, y = p / bw
            for (nx, ny) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)] {
                if nx < 0 || ny < 0 || nx >= bw || ny >= bh { continue }
                let q = ny * bw + nx
                if outside[q] || labels[(ny + y0 - 1) * w + nx + x0 - 1] == id { continue }
                outside[q] = true
                stack.append(q)
            }
        }

        var area = 0.0, sx = 0.0, sy = 0.0, sxx = 0.0, syy = 0.0, sxy = 0.0
        for y in 0..<bh {
            for x in 0..<bw where !outside[y * bw + x] {
                let px = Double(x + x0 - 1), py = Double(y + y0 - 1)
                area += 1
                sx += px
                sy += py
                sxx += px * px
                syy += py * py
                sxy += px * py
            }
        }
        guard area > 0 else { return nil }
        let cx = sx / area, cy = sy / area
        let xx = sxx / area - cx * cx
        let yy = syy / area - cy * cy
        let xy = sxy / area - cx * cy
        let mean = (xx + yy) / 2
        let dev = hypot((xx - yy) / 2, xy)
        let l1 = mean + dev, l2 = mean - dev
        guard l2 > 0 else { return nil }
        let a = 2 * l1.squareRoot(), b = 2 * l2.squareRoot()
        let fill = area / (Double.pi * a * b)
        guard b / a >= 0.6, fill >= 0.93, fill <= 1.07 else { return nil }

        let halfW = Double(w) / 2, halfH = Double(h) / 2
        let off = hypot(cx - halfW, cy - halfH) / hypot(halfW, halfH)
        // Racine carrée symétrique de la covariance : pas de rotation parasite.
        let det = (l1 * l2).squareRoot()
        let tt = (l1 + l2 + 2 * det).squareRoot()
        let m = [2 * (xx + det) / tt, 2 * xy / tt, 2 * xy / tt, 2 * (yy + det) / tt]
        return Ellipse(quality: area * (1 - 0.6 * off), cx: cx, cy: cy, m: m)
    }

    // MARK: - Affinage du contour

    private static func refine(
        _ g: Gray, center: (Double, Double), matrix: [Double]
    ) -> ((Double, Double), [Double]) {
        var c = center
        var m = matrix
        let rayCount = 180, steps = 60, window = 12

        func sample(_ x: Double, _ y: Double) -> Double? {
            guard x >= 0, y >= 0, x <= Double(g.w - 2), y <= Double(g.h - 2) else { return nil }
            let xi = Int(x), yi = Int(y)
            let u = x - Double(xi), v = y - Double(yi)
            let i = yi * g.w + xi
            let top = Double(g.d[i]) * (1 - u) + Double(g.d[i + 1]) * u
            let bottom = Double(g.d[i + g.w]) * (1 - u) + Double(g.d[i + g.w + 1]) * u
            return top * (1 - v) + bottom * v
        }

        for iteration in 0..<3 {
            let half = iteration == 0 ? 0.1 : 0.06
            var rays: [(angle: Double, delta: Double)] = []
            for k in 0..<rayCount {
                let angle = 2 * Double.pi * Double(k) / Double(rayCount)
                let dx = m[0] * cos(angle) + m[1] * sin(angle)
                let dy = m[2] * cos(angle) + m[3] * sin(angle)
                var profile: [Double] = []
                profile.reserveCapacity(2 * steps + 1)
                for j in -steps...steps {
                    let r = 1 + half * Double(j) / Double(steps)
                    guard let v = sample(c.0 + r * dx, c.1 + r * dy) else { break }
                    profile.append(v)
                }
                if profile.count < 2 * steps + 1 { continue }
                var bestIndex = -1
                var bestStep = 15.0
                for j in window..<(profile.count - window) {
                    var diff = 0.0
                    for q in 1...window { diff += profile[j + q] - profile[j - q] }
                    diff /= Double(window)
                    if diff > bestStep {
                        bestStep = diff
                        bestIndex = j
                    }
                }
                if bestIndex >= 0 {
                    rays.append((angle, half * Double(bestIndex - steps) / Double(steps)))
                }
            }
            if rays.count < 60 { break }

            var used = rays
            var solution: [Double]?
            for _ in 0..<4 {
                guard let p = fit(used) else { break }
                solution = p
                let residuals = rays.map { abs($0.delta - model(p, $0.angle)) }
                let median = residuals.sorted()[residuals.count / 2]
                let limit = max(0.004, 2.5 * median)
                let kept = zip(rays, residuals).filter { $0.1 <= limit }.map { $0.0 }
                if kept.count < 40 { break }
                used = kept
            }
            guard let p = solution else { break }
            c = (c.0 + m[0] * p[1] + m[1] * p[2], c.1 + m[2] * p[1] + m[3] * p[2])
            let e11 = 1 + p[0] + p[3], e12 = p[4], e22 = 1 + p[0] - p[3]
            m = [
                m[0] * e11 + m[1] * e12, m[0] * e12 + m[1] * e22,
                m[2] * e11 + m[3] * e12, m[2] * e12 + m[3] * e22,
            ]
        }
        return (c, m)
    }

    private static func basis(_ a: Double) -> [Double] {
        [1, cos(a), sin(a), cos(2 * a), sin(2 * a)]
    }

    private static func model(_ p: [Double], _ a: Double) -> Double {
        zip(p, basis(a)).reduce(0.0) { $0 + $1.0 * $1.1 }
    }

    /// Moindres carrés (5 inconnues) par Gauss-Jordan.
    private static func fit(_ rays: [(angle: Double, delta: Double)]) -> [Double]? {
        let n = 5
        var a = [[Double]](repeating: [Double](repeating: 0, count: n + 1), count: n)
        for ray in rays {
            let b = basis(ray.angle)
            for i in 0..<n {
                for j in 0..<n { a[i][j] += b[i] * b[j] }
                a[i][n] += b[i] * ray.delta
            }
        }
        for i in 0..<n {
            var pivot = i
            for k in i..<n where abs(a[k][i]) > abs(a[pivot][i]) { pivot = k }
            if abs(a[pivot][i]) < 1e-9 { return nil }
            a.swapAt(i, pivot)
            for k in 0..<n where k != i {
                let f = a[k][i] / a[i][i]
                for j in i...n { a[k][j] -= f * a[i][j] }
            }
        }
        return (0..<n).map { a[$0][n] / a[$0][$0] }
    }
}
