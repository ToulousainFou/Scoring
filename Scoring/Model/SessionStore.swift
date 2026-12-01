import Foundation
import Observation
import UIKit

/// Stockage local : sessions.json + une photo JPEG par carton.
@MainActor
@Observable
final class SessionStore {
    private(set) var sessions: [Session] = []
    var errorMessage: String?

    private let folder: URL
    private var indexURL: URL { folder.appendingPathComponent("sessions.json") }

    init() {
        folder = URL.documentsDirectory.appendingPathComponent("Cartons", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        load()
    }

    func session(_ id: UUID) -> Session? {
        sessions.first { $0.id == id }
    }

    func image(for id: UUID) -> UIImage? {
        UIImage(contentsOfFile: imageURL(id).path)
    }

    /// Enregistre la photo puis la session ; renvoie false en cas d'échec.
    func add(_ session: Session, image: UIImage) -> Bool {
        do {
            guard let jpeg = image.jpegData(compressionQuality: 0.92) else {
                throw CocoaError(.fileWriteUnknown)
            }
            try jpeg.write(to: imageURL(session.id), options: .atomic)
        } catch {
            errorMessage = "Photo non enregistrée : \(error.localizedDescription)"
            return false
        }
        sessions.insert(session, at: 0)
        save()
        return true
    }

    func update(_ session: Session) {
        guard let i = sessions.firstIndex(where: { $0.id == session.id }), sessions[i] != session else { return }
        sessions[i] = session
        save()
    }

    func delete(at offsets: IndexSet) {
        let ids = offsets.map { sessions[$0].id }
        sessions.removeAll { ids.contains($0.id) }
        for id in ids { try? FileManager.default.removeItem(at: imageURL(id)) }
        save()
    }

    private func imageURL(_ id: UUID) -> URL {
        folder.appendingPathComponent("\(id.uuidString).jpg")
    }

    private func load() {
        guard FileManager.default.fileExists(atPath: indexURL.path) else { return }
        do {
            sessions = try JSONDecoder().decode([Session].self, from: Data(contentsOf: indexURL))
        } catch {
            // On garde une copie du fichier illisible plutôt que de l'écraser.
            let backup = folder.appendingPathComponent("sessions-\(Int(Date().timeIntervalSince1970)).bak.json")
            try? FileManager.default.copyItem(at: indexURL, to: backup)
            errorMessage = "Historique illisible, une copie a été conservée."
        }
    }

    private func save() {
        do {
            try JSONEncoder().encode(sessions).write(to: indexURL, options: .atomic)
        } catch {
            errorMessage = "Enregistrement impossible : \(error.localizedDescription)"
        }
    }
}
