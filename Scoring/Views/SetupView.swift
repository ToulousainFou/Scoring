import PhotosUI
import SwiftUI
import VisionKit

/// Choix de la discipline et de la distance, avant le scan.
struct SetupView: View {
    @Environment(SessionStore.self) private var store
    let onCreated: (UUID) -> Void

    @State private var weapon: Weapon = .pistol
    @State private var distance = 10
    @State private var rapid = false
    @State private var calibre = 4.5
    @State private var showCamera = false
    @State private var scanResult: Result<UIImage?, Error>?
    @State private var photoItem: PhotosPickerItem?
    @State private var loading = false
    @State private var message: String?

    private var distances: [Int] { weapon == .pistol ? [10, 25, 50] : [10, 50] }

    private var discipline: Discipline {
        switch (weapon, distance) {
        case (.rifle, 50): return .rifle50
        case (.rifle, _): return .rifle10
        case (.pistol, 25): return rapid ? .pistol25Rapid : .pistol25Precision
        case (.pistol, 50): return .pistol50
        case (.pistol, _): return .pistol10
        }
    }

    var body: some View {
        Form {
            Section("Discipline") {
                Picker("Arme", selection: $weapon) {
                    ForEach(Weapon.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                Picker("Distance", selection: $distance) {
                    ForEach(distances, id: \.self) { Text("\($0) m").tag($0) }
                }
                .pickerStyle(.segmented)
                if discipline.distance == 25 {
                    Picker("Cible", selection: $rapid) {
                        Text("Précision").tag(false)
                        Text("Vitesse").tag(true)
                    }
                    Picker("Calibre", selection: $calibre) {
                        Text(".22 LR (5,6 mm)").tag(5.6)
                        Text("Gros calibre (9,65 mm)").tag(9.65)
                    }
                }
            }
            Section {
                LabeledContent("Score", value: discipline.usesDecimals ? "Décimal (max 10,9)" : "Points entiers")
                if weapon == .rifle {
                    Text("Il n'existe pas de cible ISSF carabine à 25 m.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            Section {
                Button {
                    showCamera = true
                } label: {
                    Label("Scanner le carton", systemImage: "camera.viewfinder")
                }
                .disabled(!VNDocumentCameraViewController.isSupported)
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Label("Choisir une photo", systemImage: "photo")
                }
            } footer: {
                Text("Un seul visuel par photo, carton à plat et bien éclairé. Glisse une feuille de couleur vive derrière : les impacts ressortent dans le noir comme dans le blanc.")
            }
        }
        .navigationTitle("Nouveau scan")
        .disabled(loading)
        .overlay { if loading { ProgressView().controlSize(.large) } }
        .onChange(of: weapon) {
            if !distances.contains(distance) { distance = 10 }
        }
        .onChange(of: discipline) {
            if !discipline.calibres.contains(calibre) { calibre = discipline.calibres[0] }
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task { await importPhoto(item) }
        }
        .fullScreenCover(isPresented: $showCamera, onDismiss: handleScan) {
            DocumentCamera { result in
                scanResult = result
                showCamera = false
            }
            .ignoresSafeArea()
        }
        .alert("Scan impossible", isPresented: messageShown) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
    }

    private var messageShown: Binding<Bool> {
        Binding(get: { message != nil }, set: { if !$0 { message = nil } })
    }

    /// Appelé une fois le scanner refermé, pour ne pas naviguer pendant sa fermeture.
    private func handleScan() {
        let result = scanResult
        scanResult = nil
        switch result {
        case .success(let image)?:
            if let image { create(image) }
        case .failure(let error)?:
            message = error.localizedDescription
        case nil:
            break
        }
    }

    private func importPhoto(_ item: PhotosPickerItem) async {
        loading = true
        defer {
            loading = false
            photoItem = nil
        }
        if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
            create(image)
        } else {
            message = "Cette photo n'a pas pu être lue."
        }
    }

    private func create(_ image: UIImage) {
        let session = Session(discipline: discipline, calibre: calibre)
        if store.add(session, image: image.normalized()) {
            onCreated(session.id)
        }
    }
}

/// Scanner de documents d'Apple : détecte le carton et corrige la perspective.
struct DocumentCamera: UIViewControllerRepresentable {
    /// `success(nil)` quand l'utilisateur annule.
    let onFinish: (Result<UIImage?, Error>) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let onFinish: (Result<UIImage?, Error>) -> Void

        init(onFinish: @escaping (Result<UIImage?, Error>) -> Void) {
            self.onFinish = onFinish
        }

        func documentCameraViewController(
            _ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan
        ) {
            onFinish(.success(scan.pageCount > 0 ? scan.imageOfPage(at: 0) : nil))
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            onFinish(.success(nil))
        }

        func documentCameraViewController(
            _ controller: VNDocumentCameraViewController, didFailWithError error: Error
        ) {
            onFinish(.failure(error))
        }
    }
}
