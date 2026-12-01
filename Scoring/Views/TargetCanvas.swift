import SwiftUI

enum EditorMode: String, CaseIterable {
    case shots = "Impacts"
    case calibration = "Calibrage"
}

/// Cible redressée, cercles de zone et impacts, avec zoom et déplacement.
struct TargetCanvas: View {
    let model: EditorModel
    let mode: EditorMode
    let adding: Bool

    @State private var zoom: CGFloat = 1
    @State private var baseZoom: CGFloat = 1
    @State private var pan: CGSize = .zero
    @State private var pinching = false
    @State private var drag: Drag?

    private struct Drag {
        enum Kind {
            case pan(CGSize)
            case shot(UUID, PointMM)
            case calibration(PointMM)
            case ignored
        }
        var startLocation: CGPoint
        var kind: Kind
    }

    var body: some View {
        // Canvas dessine hors de `body` : on déclare ici ce qui doit le rafraîchir.
        let _ = (model.session, model.rectified, model.selectedID, model.draft)
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            Canvas { context, _ in
                draw(context, side: side)
            }
            .frame(width: side, height: side)
            .background(Color.gray.opacity(0.2))
            .clipped()
            .contentShape(Rectangle())
            .gesture(dragGesture(side: side))
            .simultaneousGesture(pinchGesture(side: side))
        }
        .aspectRatio(1, contentMode: .fit)
    }

    // MARK: - Repères

    private func pointsPerMM(_ side: CGFloat) -> CGFloat {
        side / CGFloat(model.span) * zoom
    }

    private func toView(_ p: PointMM, _ side: CGFloat) -> CGPoint {
        let k = pointsPerMM(side)
        return CGPoint(
            x: side / 2 + pan.width + CGFloat(p.x) * k,
            y: side / 2 + pan.height + CGFloat(p.y) * k
        )
    }

    private func toMM(_ p: CGPoint, _ side: CGFloat) -> PointMM {
        let k = pointsPerMM(side)
        return PointMM(
            x: Double((p.x - side / 2 - pan.width) / k),
            y: Double((p.y - side / 2 - pan.height) / k)
        )
    }

    private func clampedPan(_ p: CGSize, _ side: CGFloat) -> CGSize {
        let limit = side * (zoom - 1) / 2 + side * 0.1
        return CGSize(
            width: min(limit, max(-limit, p.width)),
            height: min(limit, max(-limit, p.height))
        )
    }

    // MARK: - Dessin

    private func draw(_ context: GraphicsContext, side: CGFloat) {
        let k = pointsPerMM(side)
        let center = toView(PointMM(x: 0, y: 0), side)
        if let image = model.rectified {
            let s = side * zoom
            context.draw(
                Image(uiImage: image),
                in: CGRect(x: center.x - s / 2, y: center.y - s / 2, width: s, height: s)
            )
        }

        let d = mode == .calibration ? model.draft : CalibrationDraft()
        let ringCenter = toView(d.offset, side)
        let ringColor: Color = mode == .calibration ? .green : .cyan
        for diameter in model.session.discipline.ringDiameters {
            let w = CGFloat(diameter * d.scaleX) * k
            let h = CGFloat(diameter * d.scaleY) * k
            let rect = CGRect(x: ringCenter.x - w / 2, y: ringCenter.y - h / 2, width: w, height: h)
            context.stroke(
                Path(ellipseIn: rect), with: .color(ringColor.opacity(0.7)),
                lineWidth: mode == .calibration ? 1.2 : 0.6
            )
        }
        if mode == .calibration {
            var cross = Path()
            cross.move(to: CGPoint(x: ringCenter.x - 14, y: ringCenter.y))
            cross.addLine(to: CGPoint(x: ringCenter.x + 14, y: ringCenter.y))
            cross.move(to: CGPoint(x: ringCenter.x, y: ringCenter.y - 14))
            cross.addLine(to: CGPoint(x: ringCenter.x, y: ringCenter.y + 14))
            context.stroke(cross, with: .color(.green), lineWidth: 1.5)
        }

        for (i, shot) in model.session.shots.enumerated() {
            let c = toView(shot.position, side)
            let r = max(4, CGFloat(model.session.calibre / 2) * k)
            let rect = CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)
            let color: Color = shot.id == model.selectedID ? .yellow : .red
            context.fill(Path(ellipseIn: rect), with: .color(color.opacity(0.2)))
            context.stroke(Path(ellipseIn: rect), with: .color(color), lineWidth: 2)
            context.fill(
                Path(ellipseIn: CGRect(x: c.x - 1.5, y: c.y - 1.5, width: 3, height: 3)), with: .color(color)
            )
            context.draw(
                Text("\(i + 1)").font(.caption2.bold()).foregroundColor(color),
                at: CGPoint(x: c.x + r + 7, y: c.y - r - 3)
            )
        }
    }

    // MARK: - Gestes

    private func pinchGesture(side: CGFloat) -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                if !pinching {
                    pinching = true
                    cancelDrag()
                }
                let newZoom = min(12, max(1, baseZoom * value.magnification))
                let ratio = newZoom / zoom
                zoom = newZoom
                pan = clampedPan(CGSize(width: pan.width * ratio, height: pan.height * ratio), side)
            }
            .onEnded { _ in
                pinching = false
                baseZoom = zoom
            }
    }

    /// Annule le déplacement amorcé par le premier doigt d'un pincement.
    private func cancelDrag() {
        guard let current = drag else { return }
        switch current.kind {
        case .shot(let id, let origin): model.moveShot(id, to: origin)
        case .calibration(let origin): model.draft.offset = origin
        case .pan(let origin): pan = origin
        case .ignored: break
        }
        drag?.kind = .ignored
    }

    private func dragGesture(side: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if drag == nil || drag?.startLocation != value.startLocation {
                    drag = Drag(
                        startLocation: value.startLocation,
                        kind: pinching ? .ignored : startKind(at: value.startLocation, side: side)
                    )
                }
                guard let current = drag, !isTap(value) else { return }
                let k = pointsPerMM(side)
                let dx = Double(value.translation.width / k)
                let dy = Double(value.translation.height / k)
                switch current.kind {
                case .pan(let origin):
                    pan = clampedPan(
                        CGSize(
                            width: origin.width + value.translation.width,
                            height: origin.height + value.translation.height
                        ),
                        side
                    )
                case .shot(let id, let origin):
                    model.selectedID = id
                    model.moveShot(id, to: PointMM(x: origin.x + dx, y: origin.y + dy))
                case .calibration(let origin):
                    model.draft.offset = PointMM(x: origin.x + dx, y: origin.y + dy)
                case .ignored:
                    break
                }
            }
            .onEnded { value in
                let kind = drag?.kind
                drag = nil
                guard mode == .shots, isTap(value), let kind else { return }
                switch kind {
                case .shot(let id, let origin):
                    model.moveShot(id, to: origin)
                    model.selectedID = id
                case .pan:
                    if adding {
                        model.addShot(at: toMM(value.startLocation, side))
                    } else {
                        model.selectedID = nil
                    }
                case .calibration, .ignored:
                    break
                }
            }
    }

    private func isTap(_ value: DragGesture.Value) -> Bool {
        hypot(value.translation.width, value.translation.height) < 5
    }

    private func startKind(at location: CGPoint, side: CGFloat) -> Drag.Kind {
        if mode == .calibration { return .calibration(model.draft.offset) }
        let reach = max(20, CGFloat(model.session.calibre / 2) * pointsPerMM(side))
        let nearest = model.session.shots
            .map { shot -> (shot: Shot, distance: CGFloat) in
                let p = toView(shot.position, side)
                return (shot, hypot(p.x - location.x, p.y - location.y))
            }
            .min { $0.distance < $1.distance }
        // En mode ajout, on n'attrape que l'impact déjà sélectionné.
        if let nearest, nearest.distance <= reach, !adding || nearest.shot.id == model.selectedID {
            return .shot(nearest.shot.id, nearest.shot.position)
        }
        return .pan(pan)
    }
}
