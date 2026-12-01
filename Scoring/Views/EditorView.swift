import SwiftUI

struct EditorView: View {
    @Environment(SessionStore.self) private var store
    @State private var model: EditorModel
    @State private var mode: EditorMode = .shots
    @State private var adding = false
    @State private var confirmRedetect = false
    @State private var confirmRecalibrate = false

    init(session: Session) {
        _model = State(initialValue: EditorModel(session: session))
    }

    var body: some View {
        VStack(spacing: 8) {
            Picker("Mode", selection: $mode) {
                ForEach(EditorMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)

            TargetCanvas(model: model, mode: mode, adding: adding)
                .layoutPriority(1)
                .overlay {
                    if model.busy {
                        ProgressView("Analyse…")
                            .padding()
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                    }
                }

            if mode == .shots {
                shotControls
                summary
                shotList
            } else {
                calibrationControls
                Spacer(minLength: 0)
            }
        }
        .navigationTitle(model.session.discipline.label)
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.start(image: store.image(for: model.session.id)) }
        .onChange(of: model.session) { _, session in store.update(session) }
        .onChange(of: mode) { _, newMode in
            if newMode == .shots { Task { await model.applyDraft() } }
        }
        .alert("Scoring", isPresented: messageShown) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.message ?? "")
        }
        .confirmationDialog("Remplacer tous les impacts actuels ?", isPresented: $confirmRedetect, titleVisibility: .visible) {
            Button("Détecter à nouveau", role: .destructive) {
                Task { await model.redetect() }
            }
        }
        .confirmationDialog(
            "Recalibrer remplace aussi tous les impacts actuels.",
            isPresented: $confirmRecalibrate, titleVisibility: .visible
        ) {
            Button("Recalibrer", role: .destructive) {
                Task { await model.autoCalibrate() }
            }
        }
    }

    private var messageShown: Binding<Bool> {
        Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })
    }

    // MARK: - Impacts

    private var shotControls: some View {
        HStack {
            Toggle(isOn: $adding) { Label("Ajouter", systemImage: "plus.circle") }
                .toggleStyle(.button)
            Button { confirmRedetect = true } label: { Image(systemName: "sparkle.magnifyingglass") }
                .accessibilityLabel("Détecter à nouveau")
                .disabled(model.busy)
            Spacer()
            if model.selectedShot != nil {
                nudgeButton("arrow.left", "Gauche", -1, 0)
                nudgeButton("arrow.up", "Haut", 0, -1)
                nudgeButton("arrow.down", "Bas", 0, 1)
                nudgeButton("arrow.right", "Droite", 1, 0)
                Button(role: .destructive) { model.deleteSelected() } label: { Image(systemName: "trash") }
                    .accessibilityLabel("Supprimer l'impact")
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .padding(.horizontal)
    }

    private func nudgeButton(_ icon: String, _ label: String, _ dx: Double, _ dy: Double) -> some View {
        let step = model.session.calibre / 45 // 0,1 mm en 4,5 mm
        return Button {
            model.nudgeSelected(dx: dx * step, dy: dy * step)
        } label: {
            Image(systemName: icon)
        }
        .accessibilityLabel(label)
        .buttonRepeatBehavior(.enabled)
    }

    private var summary: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(model.session.totalText).font(.largeTitle.bold().monospacedDigit())
            if model.session.discipline.usesDecimals {
                Text("(\(model.session.totalInteger) en entiers)").foregroundStyle(.secondary)
            }
            Spacer()
            Text("\(model.session.shots.count) impacts · \(model.session.innerTens) mouches")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal)
    }

    private var shotList: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 78))], spacing: 8) {
                ForEach(Array(model.session.shots.enumerated()), id: \.element.id) { index, shot in
                    shotCell(index: index, shot: shot)
                }
            }
            .padding(.horizontal)
        }
    }

    private func shotCell(index: Int, shot: Shot) -> some View {
        let score = model.session.score(shot)
        let selected = shot.id == model.selectedID
        return Button {
            model.selectedID = selected ? nil : shot.id
        } label: {
            HStack(spacing: 4) {
                Text("\(index + 1)").font(.caption).foregroundStyle(.secondary)
                Text(score.text + (score.isInnerTen ? "×" : "")).font(.body.bold().monospacedDigit())
            }
            .frame(maxWidth: .infinity, minHeight: 36)
            .background(
                selected ? Color.yellow.opacity(0.35) : Color.secondary.opacity(0.12),
                in: RoundedRectangle(cornerRadius: 8)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Calibrage

    private var calibrationControls: some View {
        VStack(spacing: 12) {
            Text("Glisse les cercles verts sur le visuel, puis ajuste leur taille.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            scaleRow("Largeur", value: $model.draft.scaleX)
            scaleRow("Hauteur", value: $model.draft.scaleY)
            HStack {
                Button("Calibrage auto") { confirmRecalibrate = true }
                Spacer()
                Button("Annuler") { model.draft = CalibrationDraft() }
                Button("Appliquer") { Task { await model.applyDraft() } }
                    .buttonStyle(.borderedProminent)
            }
            .buttonStyle(.bordered)
        }
        .disabled(model.busy)
        .padding(.horizontal)
    }

    private func scaleRow(_ title: String, value: Binding<Double>) -> some View {
        HStack {
            Text(title).frame(width: 70, alignment: .leading)
            Slider(value: value, in: 0.5...1.5)
            Stepper(title, value: value, in: 0.5...1.5, step: 0.002).labelsHidden()
        }
    }
}
