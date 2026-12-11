import SwiftUI

struct NotesView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var client: InkoraClient
    @State private var notes: [NotesResponse.Note] = []
    @State private var filter = "all"
    @State private var query = ""
    @State private var loading = true

    private let kinds: [(String, String)] = [("all", "Wszystko"), ("task", "Zadania"), ("idea", "Pomysły"), ("note", "Notatki")]

    var shown: [NotesResponse.Note] {
        notes.filter { (filter == "all" || $0.k == filter) && (query.isEmpty || $0.t.localizedCaseInsensitiveContains(query)) }
    }

    var body: some View {
        Screen("Notatki") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(kinds, id: \.0) { k in
                        Button(k.1) { withAnimation { filter = k.0 } }
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .foregroundStyle(filter == k.0 ? settings.theme.onInk : settings.theme.ink)
                            .background(filter == k.0 ? settings.theme.ink : settings.theme.card, in: Capsule())
                    }
                }
            }
            if loading && notes.isEmpty {
                ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
            } else if shown.isEmpty {
                Card { Text("Nic tu jeszcze nie ma. Nagraj notatkę na Inkorze.").foregroundStyle(settings.theme.muted) }
            }
            ForEach(shown) { n in
                Card {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Text(label(n.k))
                                .font(.caption.weight(.bold))
                                .padding(.horizontal, 9).padding(.vertical, 3)
                                .background(settings.theme.soft, in: Capsule())
                            Text(date(n.at)).font(.caption).foregroundStyle(settings.theme.muted)
                            if n.done { Image(systemName: "checkmark").font(.caption.bold()) }
                        }
                        Text(n.t.isEmpty ? "(bez tekstu)" : n.t)
                            .strikethrough(n.done)
                            .foregroundStyle(n.done ? settings.theme.muted : settings.theme.ink)
                            .textSelection(.enabled)
                    }
                }
            }
        }
        .searchable(text: $query, prompt: "Szukaj w notatkach")
        .refreshable { await load() }
        .task { await load() }
    }

    private func label(_ k: String) -> String {
        k == "task" ? "Zadanie" : k == "idea" ? "Pomysł" : "Notatka"
    }

    private func date(_ at: Double) -> String {
        guard at > 0 else { return "" }
        return Date(timeIntervalSince1970: at).formatted(date: .abbreviated, time: .shortened)
    }

    private func load() async {
        loading = true
        if let r = try? await client.json(NotesResponse.self, "/api/notes") { notes = r.notes }
        loading = false
    }
}
