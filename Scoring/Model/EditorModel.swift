import Foundation
import Observation
import UIKit

/// Correction manuelle du calibrage, en attente de validation.
struct CalibrationDraft: Equatable {
    var offset = PointMM(x: 0, y: 0)
    var scaleX = 1.0
    var scaleY = 1.0
}

@MainActor
@Observable
final class EditorModel {
    private(set) var session: Session
    private(set) var rectified: UIImage?
    private(set) var busy = false
    var message: String?
    var selectedID: UUID?
    var draft = CalibrationDraft()

    @ObservationIgnored private var source: RasterImage?

    init(session: Session) {
        self.session = session
    }

    /// Côté du carré affiché, en mm.
    var span: Double { session.discipline.outerDiameter * 1.08 + 4 * session.calibre }

    var selectedShot: Shot? { session.shots.first { $0.id == selectedID } }

    // MARK: - Chargement et analyse

    func start(image: UIImage?) async {
        guard source == nil, !busy else { return }
        guard let image else {
            message = "Photo introuvable."
            return
        }
        busy = true
        let raster = await Task.detached(priority: .userInitiated) { RasterImage(image) }.value
        busy = false
        guard let raster else {
            message = "Photo illisible."
            return
        }
        source = raster
        if session.calibration == nil {
            await autoCalibrate()
        } else {
            await render()
        }
    }

    /// Calibrage puis détection ; remplace les impacts existants.
    func autoCalibrate() async {
        guard let source, !busy else { return }
        busy = true
        let discipline = session.discipline
        let found = await Task.detached(priority: .userInitiated) {
            Calibrator.calibrate(source, blackRadius: discipline.blackDiameter / 2)
        }.value
        busy = false
        draft = CalibrationDraft()
        if let found {
            session.calibration = found
            await redetect()
            await render()
        } else {
            if session.calibration == nil {
                session.calibration = .fallback(
                    width: source.width, height: source.height, outerDiameter: discipline.outerDiameter
                )
            }
            message = "Calibrage auto impossible : ajuste les cercles dans l'onglet Calibrage, puis relance la détection."
            await render()
        }
    }

    func redetect() async {
        guard let source, let calibration = session.calibration, !busy else { return }
        busy = true
        let discipline = session.discipline, calibre = session.calibre
        let points = await Task.detached(priority: .userInitiated) {
            ImpactDetector.detect(source, calibration: calibration, discipline: discipline, calibre: calibre)
        }.value
        busy = false
        session.shots = points.map { Shot(position: $0) }
        selectedID = nil
        if points.isEmpty { message = "Aucun impact détecté : ajoute-les à la main." }
    }

    private func render() async {
        guard let source, let calibration = session.calibration else { return }
        busy = true
        let span = self.span
        let image = await Task.detached(priority: .userInitiated) {
            source.rectified(calibration, span: span, side: 1500)
        }.value
        rectified = image.uiImage
        busy = false
    }

    // MARK: - Calibrage manuel

    func applyDraft() async {
        guard let calibration = session.calibration, draft != CalibrationDraft(), !busy else { return }
        let d = draft
        session.calibration = calibration.adjusted(offset: d.offset, scaleX: d.scaleX, scaleY: d.scaleY)
        // Les impacts restent au même endroit sur la photo.
        for i in session.shots.indices {
            let p = session.shots[i].position
            session.shots[i].position = PointMM(
                x: (p.x - d.offset.x) / d.scaleX, y: (p.y - d.offset.y) / d.scaleY
            )
        }
        draft = CalibrationDraft()
        await render()
    }

    // MARK: - Impacts

    func addShot(at p: PointMM) {
        let shot = Shot(position: p)
        session.shots.append(shot)
        selectedID = shot.id
    }

    func moveShot(_ id: UUID, to p: PointMM) {
        guard let i = session.shots.firstIndex(where: { $0.id == id }) else { return }
        session.shots[i].position = p
    }

    func nudgeSelected(dx: Double, dy: Double) {
        guard let shot = selectedShot else { return }
        moveShot(shot.id, to: PointMM(x: shot.position.x + dx, y: shot.position.y + dy))
    }

    func deleteSelected() {
        session.shots.removeAll { $0.id == selectedID }
        selectedID = nil
    }
}
