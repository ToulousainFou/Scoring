import SwiftUI

enum Route: Hashable {
    case setup
    case editor(UUID)
}

struct HomeView: View {
    @Environment(SessionStore.self) private var store
    @State private var path: [Route] = []

    var body: some View {
        NavigationStack(path: $path) {
            List {
                ForEach(store.sessions) { session in
                    NavigationLink(value: Route.editor(session.id)) {
                        SessionRow(session: session)
                    }
                }
                .onDelete { store.delete(at: $0) }
            }
            .overlay {
                if store.sessions.isEmpty {
                    ContentUnavailableView(
                        "Aucun carton", systemImage: "target",
                        description: Text("Touche « Nouveau scan » pour commencer.")
                    )
                }
            }
            .navigationTitle("Scoring")
            .safeAreaInset(edge: .bottom) {
                Button {
                    path.append(.setup)
                } label: {
                    Label("Nouveau scan", systemImage: "camera.viewfinder")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .padding()
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .setup:
                    SetupView { id in path = [.editor(id)] }
                case .editor(let id):
                    if let session = store.session(id) {
                        EditorView(session: session).id(id)
                    }
                }
            }
        }
        .alert("Erreur", isPresented: errorShown) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.errorMessage ?? "")
        }
    }

    private var errorShown: Binding<Bool> {
        Binding(
            get: { store.errorMessage != nil },
            set: { if !$0 { store.errorMessage = nil } }
        )
    }
}

private struct SessionRow: View {
    let session: Session

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Text(session.discipline.label).font(.headline)
                Text(session.date.formatted(date: .abbreviated, time: .shortened))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing) {
                Text(session.totalText).font(.title3.bold().monospacedDigit())
                Text("\(session.shots.count) impacts")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
