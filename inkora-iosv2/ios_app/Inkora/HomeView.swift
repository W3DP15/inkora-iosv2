import SwiftUI

struct HomeView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var client: InkoraClient
    @State private var info: InfoResponse?
    @State private var failed = false

    var body: some View {
        Screen("") {
            VStack(alignment: .leading, spacing: 4) {
                Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)).capitalized)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(settings.theme.muted)
                Text(settings.greeting)
                    .font(.system(size: 32, weight: .heavy))
                    .foregroundStyle(settings.theme.ink)
            }
            .padding(.top, 4)

            if !settings.paired || client.needsPairing {
                Card {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Połącz z Inkorą").font(.headline)
                        Text("Będąc w domu, w tej samej sieci Wi-Fi co Inkora.").font(.subheadline).foregroundStyle(settings.theme.muted)
                        NavigationLink("Połącz") { ConnectPage(finish: {}, allowSkip: false).navigationTitle("") }
                            .buttonStyle(.pill)
                    }
                }
            } else if failed && info == nil {
                Card {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Nie widzę Inkory").font(.headline)
                        Text("Inkora może spać albo nie mieć Wi-Fi. Gdy śpi, nie odpowiada z daleka – to oszczędza jej baterię.")
                            .font(.subheadline).foregroundStyle(settings.theme.muted)
                        Button("Spróbuj ponownie") { Task { await load() } }.buttonStyle(.pill)
                    }
                }
            }

            if let info {
                let cols = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
                LazyVGrid(columns: cols, spacing: 12) {
                    ForEach(settings.cards.filter { $0 != .habits && $0 != .now }) { c in
                        tile(c, info)
                    }
                }
                if settings.cards.contains(.now), let v = info.view, !v.isEmpty {
                    Card {
                        HStack {
                            Image(systemName: "rectangle.portrait")
                            Text("Na Inkorze teraz: ").foregroundColor(settings.theme.muted) + Text(v).bold()
                        }
                    }
                }
                if settings.cards.contains(.habits), let habits = info.habits, !habits.isEmpty {
                    Card {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Nawyki dziś").font(.headline).padding(.bottom, 6)
                            ForEach(Array(habits.enumerated()), id: \.offset) { i, h in
                                Button { Task { await toggle(i) } } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: h.m & 1 == 1 ? "checkmark.square.fill" : "square")
                                            .font(.system(size: 24))
                                        Text(h.n).strikethrough(false)
                                        Spacer()
                                    }
                                    .padding(.vertical, 6)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }

            Card {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Szybko").font(.headline)
                    HStack(spacing: 10) {
                        NavigationLink { SendView() } label: { Label("Wyślij tekst", systemImage: "paperplane") }
                            .buttonStyle(.pill)
                        NavigationLink { BooksView() } label: { Label("Książka", systemImage: "book") }
                            .buttonStyle(.pillOutline)
                    }
                    NavigationLink { ToolsView() } label: { Label("Otwórz narzędzie na Inkorze", systemImage: "square.grid.2x2") }
                        .buttonStyle(.pillOutline)
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task {
            // refreshes only while this screen is on and the app is open
            while !Task.isCancelled {
                await load()
                try? await Task.sleep(nanoseconds: 30_000_000_000)
            }
        }
    }

    private func tile(_ c: HomeCard, _ i: InfoResponse) -> some View {
        let parts: (String, String, Double?) = {
            switch c {
            case .battery:
                let p = i.bat?.p ?? 0
                return (i.bat?.ok == true ? "\(p)%" : "–", (i.bat?.chg == true) ? "ładuje się" : "bateria", Double(p) / 100)
            case .storage:
                guard let sd = i.sd, sd.t > 0 else { return ("–", "karta SD", nil) }
                return (String(format: "%.1f GB", sd.f / 1024), "wolne na karcie", 1 - sd.f / sd.t)
            case .wifi:
                return (i.wifi?.ssid ?? "–", i.wifi?.ip ?? "Wi-Fi", nil)
            case .steps:
                if i.steps?.on == true {
                    let t = i.steps?.today ?? 0, g = max(1, i.steps?.goal ?? 8000)
                    return ("\(t)", "kroków z \(g)", Double(t) / Double(g))
                }
                return ("wył.", "licznik kroków", nil)
            default:
                return ("", "", nil)
            }
        }()
        let value = parts.0, sub = parts.1, progress = parts.2
        return Card {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: c.icon).font(.system(size: 18, weight: .semibold)).foregroundStyle(settings.theme.muted)
                Text(value).font(.system(size: 24, weight: .heavy)).lineLimit(1).minimumScaleFactor(0.6)
                Text(sub).font(.caption).foregroundStyle(settings.theme.muted).lineLimit(1)
                if let progress { ProgressLine(value: progress) }
            }
        }
    }

    private func load() async {
        guard settings.paired else { return }
        do {
            info = try await client.json(InfoResponse.self, "/api/info")
            failed = false
        } catch {
            failed = true
        }
    }

    private func toggle(_ i: Int) async {
        _ = try? await client.post("/api/do?a=habit&i=\(i)")
        await load()
    }
}
