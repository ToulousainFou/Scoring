import Foundation

/// Point en millimètres, relatif au centre de la cible (y vers le bas).
struct PointMM: Codable, Equatable, Sendable {
    var x: Double
    var y: Double

    var radius: Double { (x * x + y * y).squareRoot() }
}

enum Weapon: String, Codable, CaseIterable, Sendable {
    case pistol, rifle

    var label: String { self == .pistol ? "Pistolet" : "Carabine" }
}

/// Cibles ISSF prises en charge. Toutes les cotes sont en millimètres.
enum Discipline: String, Codable, CaseIterable, Sendable {
    case pistol10, pistol25Precision, pistol25Rapid, pistol50
    case rifle10, rifle50

    var weapon: Weapon {
        switch self {
        case .rifle10, .rifle50: return .rifle
        default: return .pistol
        }
    }

    var distance: Int {
        switch self {
        case .pistol10, .rifle10: return 10
        case .pistol25Precision, .pistol25Rapid: return 25
        case .pistol50, .rifle50: return 50
        }
    }

    var label: String {
        let base = "\(weapon.label) \(distance) m"
        switch self {
        case .pistol25Precision: return base + " précision"
        case .pistol25Rapid: return base + " vitesse"
        default: return base
        }
    }

    /// Diamètres des zones, de l'extérieur (valeur `lowestRing`) jusqu'au 10.
    var ringDiameters: [Double] {
        switch self {
        case .rifle10: return (0..<10).map { 45.5 - 5 * Double($0) }
        case .pistol10: return (0..<10).map { 155.5 - 16 * Double($0) }
        case .rifle50: return (0..<10).map { 154.4 - 16 * Double($0) }
        case .pistol25Precision, .pistol50: return (0..<10).map { 500 - 50 * Double($0) }
        case .pistol25Rapid: return (0..<6).map { 500 - 80 * Double($0) }
        }
    }

    var lowestRing: Int { 11 - ringDiameters.count }
    var outerDiameter: Double { ringDiameters[0] }

    var blackDiameter: Double {
        switch self {
        case .rifle10: return 30.5
        case .pistol10: return 59.5
        case .rifle50: return 112.4
        case .pistol25Precision, .pistol50: return 200
        case .pistol25Rapid: return 500
        }
    }

    /// Calibres proposés, le premier étant celui par défaut.
    var calibres: [Double] {
        switch self {
        case .rifle10, .pistol10: return [4.5]
        case .rifle50, .pistol50: return [5.6]
        case .pistol25Precision: return [5.6, 9.65]
        case .pistol25Rapid: return [5.6, 9.65]
        }
    }

    /// Rayon maximal du centre de l'impact pour compter une mouche.
    func innerTenRadius(calibre: Double) -> Double {
        switch self {
        case .rifle10: return calibre / 2 - 0.25 // le point du 10 doit avoir disparu
        case .pistol10, .rifle50: return (5 + calibre) / 2
        case .pistol25Precision, .pistol50: return (25 + calibre) / 2
        case .pistol25Rapid: return (50 + calibre) / 2
        }
    }

    var usesDecimals: Bool { weapon == .rifle }
}

struct ShotScore: Equatable, Sendable {
    /// Score en dixièmes : 109 = 10,9.
    var tenths: Int
    var isInnerTen: Bool
    var usesDecimals: Bool

    var integer: Int { tenths / 10 }
    var value: Double { Double(tenths) / 10 }
    var text: String { usesDecimals ? formatTenths(tenths) : "\(integer)" }
}

func formatTenths(_ tenths: Int) -> String {
    "\(tenths / 10),\(tenths % 10)"
}

enum Scorer {
    private static let epsilon = 1e-6

    /// Règle ISSF : un impact qui touche la ligne prend la valeur supérieure.
    static func score(_ p: PointMM, discipline: Discipline, calibre: Double) -> ShotScore {
        let d = p.radius
        var ring = 0
        for (i, diameter) in discipline.ringDiameters.enumerated()
        where d <= (diameter + calibre) / 2 + epsilon {
            ring = discipline.lowestRing + i
        }
        let inner = ring > 0 && d <= discipline.innerTenRadius(calibre: calibre) + epsilon

        guard discipline.usesDecimals, ring > 0 else {
            return ShotScore(tenths: ring * 10, isInnerTen: inner, usesDecimals: discipline.usesDecimals)
        }
        // Sur les cibles carabine, le rayon du 10 (demi-calibre compris) égale
        // l'écart entre deux zones : la décimale est donc linéaire jusqu'au centre.
        let step = (discipline.ringDiameters[0] - discipline.ringDiameters[1]) / 2
        let raw = Int(((11 - d / step) * 10 + epsilon).rounded(.down))
        return ShotScore(tenths: min(109, max(10, raw)), isInnerTen: inner, usesDecimals: true)
    }
}
