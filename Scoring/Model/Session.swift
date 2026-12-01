import Foundation

struct Shot: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var position: PointMM
}

/// Un carton scanné.
struct Session: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var date = Date()
    var discipline: Discipline
    var calibre: Double
    var calibration: Calibration?
    var shots: [Shot] = []

    func score(_ shot: Shot) -> ShotScore {
        Scorer.score(shot.position, discipline: discipline, calibre: calibre)
    }

    var totalTenths: Int { shots.reduce(0) { $0 + score($1).tenths } }
    var totalInteger: Int { shots.reduce(0) { $0 + score($1).integer } }
    var innerTens: Int { shots.filter { score($0).isInnerTen }.count }

    var totalText: String {
        discipline.usesDecimals ? formatTenths(totalTenths) : "\(totalInteger)"
    }
}
