import Foundation

// Tests du moteur, sans simulateur : compilés par swiftc dans le workflow.

var failures = 0

func check(_ condition: Bool, _ label: String) {
    if !condition { failures += 1 }
    print((condition ? "OK     " : "ÉCHEC  ") + label)
}

func tenths(_ d: Double, _ discipline: Discipline, _ calibre: Double) -> Int {
    Scorer.score(PointMM(x: d, y: 0), discipline: discipline, calibre: calibre).tenths
}

// MARK: - Scores

check(tenths(0, .rifle10, 4.5) == 109, "carabine 10 m : centre = 10,9")
check(tenths(0.25, .rifle10, 4.5) == 109, "carabine 10 m : 0,25 mm = 10,9")
check(tenths(0.26, .rifle10, 4.5) == 108, "carabine 10 m : 0,26 mm = 10,8")
check(tenths(2.5, .rifle10, 4.5) == 100, "carabine 10 m : 2,5 mm = 10,0")
check(tenths(2.51, .rifle10, 4.5) == 99, "carabine 10 m : 2,51 mm = 9,9")
check(tenths(25.0, .rifle10, 4.5) == 10, "carabine 10 m : 25 mm = 1,0")
check(tenths(25.1, .rifle10, 4.5) == 0, "carabine 10 m : hors cible = 0")
check(tenths(8.0, .rifle50, 5.6) == 100, "carabine 50 m : 8 mm = 10,0")
check(tenths(8.01, .rifle50, 5.6) == 99, "carabine 50 m : 8,01 mm = 9,9")
check(tenths(8.0, .pistol10, 4.5) == 100, "pistolet 10 m : cordon touché = 10")
check(tenths(8.01, .pistol10, 4.5) == 90, "pistolet 10 m : cordon manqué = 9")
check(tenths(27.8, .pistol50, 5.6) == 100, "pistolet 50 m : cordon touché = 10")
check(tenths(29.825, .pistol25Precision, 9.65) == 100, "pistolet 25 m gros calibre = 10")
check(tenths(252.8, .pistol25Rapid, 5.6) == 50, "pistolet vitesse : zone 5")
check(tenths(252.9, .pistol25Rapid, 5.6) == 0, "pistolet vitesse : hors zone = 0")
check(Scorer.score(PointMM(x: 2, y: 0), discipline: .rifle10, calibre: 4.5).isInnerTen, "mouche carabine 10 m")

// MARK: - Image synthétique

func synthetic(_ t: Discipline, calibre: Double, shots: [PointMM]) -> RasterImage {
    var img = RasterImage(width: 1200, height: 1400)
    let card = t.outerDiameter * (t == .rifle10 ? 1.75 : 1.1)
    let s = 1200 * 0.85 / card
    let sy = s * 0.95 // carton légèrement incliné
    let line = card * 0.0012
    for y in 0..<img.height {
        for x in 0..<img.width {
            let mx = (Double(x) - 580) / s, my = (Double(y) - 720) / sy
            let r = hypot(mx, my)
            let inBlack = r < t.blackDiameter / 2
            var color: [Double] = inBlack ? [35, 35, 38] : [232, 226, 208]
            if t.ringDiameters.contains(where: { abs(r - $0 / 2) < line / 2 }) {
                color = inBlack ? [225, 225, 225] : [40, 40, 40]
            }
            if max(abs(mx), abs(my)) > card / 2 { color = [120, 90, 60] }
            if shots.contains(where: { hypot(mx - $0.x, my - $0.y) < calibre / 2 }) { color = [220, 60, 40] }
            let light = 1 - 0.15 * Double(x) / 1200
            let i = 4 * (y * img.width + x)
            for c in 0..<3 { img.data[i + c] = UInt8(color[c] * light) }
            img.data[i + 3] = 255
        }
    }
    return img
}

for t in Discipline.allCases {
    let calibre = t.calibres[0]
    let radius = t.outerDiameter / 2
    let shots = [(0.0, 0.0), (0.3, 0.1), (-0.25, 0.3), (0.1, -0.5), (-0.6, -0.4)]
        .map { PointMM(x: $0.0 * radius, y: $0.1 * radius) }
    let img = synthetic(t, calibre: calibre, shots: shots)
    guard let cal = Calibrator.calibrate(img, blackRadius: t.blackDiameter / 2) else {
        check(false, "\(t.label) : calibrage")
        continue
    }
    let began = Date()
    let found = ImpactDetector.detect(img, calibration: cal, discipline: t, calibre: calibre)
    let ms = Int(Date().timeIntervalSince(began) * 1000)
    check(found.count == shots.count, "\(t.label) : \(found.count)/\(shots.count) impacts en \(ms) ms")
    for shot in shots {
        let error = found.map { hypot($0.x - shot.x, $0.y - shot.y) }.min() ?? .infinity
        check(error < calibre * 0.1, "\(t.label) : écart \(error) mm")
    }
}

if failures > 0 {
    print("\(failures) échec(s)")
    exit(1)
}
print("Tous les tests passent")
