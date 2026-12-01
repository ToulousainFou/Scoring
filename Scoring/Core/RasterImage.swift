import Foundation

/// Image RGBA 8 bits, première ligne en haut.
struct RasterImage: Sendable {
    let width: Int
    let height: Int
    var data: [UInt8]

    init(width: Int, height: Int) {
        self.width = width
        self.height = height
        data = [UInt8](repeating: 0, count: width * height * 4)
    }
}

/// Transformation affine : millimètres sur la cible vers pixels de l'image.
struct Calibration: Codable, Equatable, Sendable {
    var cx: Double
    var cy: Double
    var m11: Double
    var m12: Double
    var m21: Double
    var m22: Double

    /// Calibrage de secours : cible centrée occupant 80 % de l'image.
    static func fallback(width: Int, height: Int, outerDiameter: Double) -> Calibration {
        let s = 0.8 * Double(min(width, height)) / outerDiameter
        return Calibration(cx: Double(width) / 2, cy: Double(height) / 2, m11: s, m12: 0, m21: 0, m22: s)
    }

    /// Correction manuelle exprimée dans le repère actuel de la cible.
    func adjusted(offset: PointMM, scaleX: Double, scaleY: Double) -> Calibration {
        Calibration(
            cx: cx + m11 * offset.x + m12 * offset.y,
            cy: cy + m21 * offset.x + m22 * offset.y,
            m11: m11 * scaleX, m12: m12 * scaleY,
            m21: m21 * scaleX, m22: m22 * scaleY
        )
    }
}

extension RasterImage {
    /// Vue de la cible redressée : carré de `side` pixels couvrant `span` mm.
    /// Les pixels hors image restent transparents.
    func rectified(_ cal: Calibration, span: Double, side: Int) -> RasterImage {
        var out = RasterImage(width: side, height: side)
        let k = span / Double(side)
        let half = Double(side) / 2
        let maxX = Double(width - 2), maxY = Double(height - 2)
        guard maxX >= 0, maxY >= 0 else { return out }
        for y in 0..<side {
            let my = (Double(y) + 0.5 - half) * k
            for x in 0..<side {
                let mx = (Double(x) + 0.5 - half) * k
                let sx = cal.cx + cal.m11 * mx + cal.m12 * my
                let sy = cal.cy + cal.m21 * mx + cal.m22 * my
                if !(sx >= 0 && sy >= 0 && sx <= maxX && sy <= maxY) { continue }
                let x0 = Int(sx), y0 = Int(sy)
                let u = sx - Double(x0), v = sy - Double(y0)
                let p = 4 * (y0 * width + x0)
                let q = p + 4 * width
                let i = 4 * (y * side + x)
                for c in 0..<3 {
                    let top = Double(data[p + c]) * (1 - u) + Double(data[p + 4 + c]) * u
                    let bottom = Double(data[q + c]) * (1 - u) + Double(data[q + 4 + c]) * u
                    out.data[i + c] = UInt8(min(255, top * (1 - v) + bottom * v + 0.5))
                }
                out.data[i + 3] = 255
            }
        }
        return out
    }
}
