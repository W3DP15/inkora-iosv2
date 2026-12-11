import SwiftUI
import UniformTypeIdentifiers

struct MoreView: View {
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        Screen("Więcej") {
            row("Wyślij książkę", "EPUB, Kindle, FB2, TXT", "books.vertical") { BooksView() }
            row("Wyślij tekst lub link", "Pokaż albo przeczytaj na głos", "paperplane") { SendView() }
            row("Moje aplikacje", "Twoje aplikacje zbudowane przez AI", "puzzlepiece") { AppsView() }
            row("Narzędzia na Inkorze", "Otwórz narzędzie jednym dotknięciem", "square.grid.2x2") { ToolsView() }
            row("Ustawienia", "Wygląd, imię, połączenie", "gearshape") { SettingsView() }
        }
    }

    private func row<D: View>(_ title: String, _ sub: String, _ icon: String, @ViewBuilder _ dest: @escaping () -> D) -> some View {
        NavigationLink { dest() } label: {
            Card {
                HStack(spacing: 14) {
                    Image(systemName: icon).font(.system(size: 22, weight: .semibold)).frame(width: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.body.weight(.semibold))
                        Text(sub).font(.caption).foregroundStyle(settings.theme.muted)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(settings.theme.muted)
                }
                .foregroundStyle(settings.theme.ink)
            }
        }
        .buttonStyle(.plain)
    }
}

struct BooksView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var client: InkoraClient
    @State private var picking = false
    @State private var status = ""
    @State private var busy = false

    private var types: [UTType] {
        var t: [UTType] = [.epub, .plainText, .html]
        for ext in ["mobi", "azw", "azw3", "prc", "fb2"] {
            if let u = UTType(filenameExtension: ext) { t.append(u) }
        }
        t.append(.data)
        return t
    }

    var body: some View {
        Screen("Wyślij książkę") {
            Card {
                VStack(alignment: .leading, spacing: 12) {
                    Image(systemName: "book.closed").font(.system(size: 40))
                    Text("Książka trafi prosto do Książek na Inkorze.").font(.headline)
                    Text("EPUB, Kindle (MOBI, AZW, AZW3 bez zabezpieczeń DRM), FB2 i TXT. Z daleka najlepiej wysyłać małe pliki (do 0,5 MB).")
                        .font(.subheadline).foregroundStyle(settings.theme.muted)
                    Button(busy ? "Wysyłam…" : "Wybierz plik") { picking = true }
                        .buttonStyle(.pill).disabled(busy)
                    if !status.isEmpty { Text(status).font(.subheadline) }
                }
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: types) { result in
            if case .success(let url) = result { Task { await upload(url) } }
        }
    }

    private func upload(_ url: URL) async {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { status = "Nie mogę odczytać pliku"; return }
        if data.count > 12 * 1024 * 1024 { status = "Plik jest za duży (max 12 MB)"; return }
        busy = true
        status = "Wysyłam „\(url.lastPathComponent)”…"
        defer { busy = false }
        let name = url.lastPathComponent.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&=+?"))) ?? "ksiazka.epub"
        do {
            let r = try await client.post("/bookup?name=\(name)", body: data, timeout: 180)
            let ok = try? JSONDecoder().decode(OkResponse.self, from: r)
            status = ok?.ok == 1 ? "Gotowe! Otwórz Książki na Inkorze." : "Nie udało się: \(ok?.err ?? "?")"
        } catch {
            status = "Nie udało się wysłać. Sprawdź połączenie."
        }
    }
}

struct SendView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var client: InkoraClient
    @State private var text = ""
    @State private var message: String?

    var body: some View {
        Screen("Wyślij na Inkorę") {
            Card {
                VStack(spacing: 12) {
                    TextField("Tekst, notatka albo link do artykułu", text: $text, axis: .vertical)
                        .lineLimit(5...12)
                        .padding(12)
                        .background(settings.theme.soft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    Button("Pokaż na Inkorze") { Task { await send(read: false) } }.buttonStyle(.pill)
                    Button("Przeczytaj na głos") { Task { await send(read: true) } }.buttonStyle(.pillOutline)
                }
            }
            Text("Link do artykułu Inkora pobierze sama (wtedy potrzebuje internetu).")
                .font(.footnote).foregroundStyle(settings.theme.muted)
        }
        .toast($message)
    }

    private func send(read: Bool) async {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        let body = "text=" + formEncode(t) + (read ? "&mode=read" : "")
        if (try? await client.post("/send", body: Data(body.utf8))) != nil {
            message = "Wysłano na Inkorę"
            text = ""
        } else {
            message = "Nie udało się wysłać"
        }
    }
}

struct AppsView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var client: InkoraClient
    @State private var data: AppsResponse?
    @State private var idea = ""
    @State private var message: String?

    var body: some View {
        Screen("Moje aplikacje") {
            if let p = data?.pending {
                Card {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Gotowa do sprawdzenia: \(p.name)").font(.headline)
                        Text(p.lines.joined(separator: "\n")).font(.subheadline).foregroundStyle(settings.theme.muted)
                        HStack {
                            Button("Zatwierdź") { Task { await op("accept") } }.buttonStyle(.pill)
                            Button("Odrzuć") { Task { await op("reject") } }.buttonStyle(.pillOutline)
                        }
                    }
                }
            }
            if data?.busy == true {
                Card { HStack { ProgressView(); Text(data?.status ?? "AI buduje…") } }
            }
            ForEach(data?.apps ?? []) { a in
                Card {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(a.name).font(.headline)
                            Text(a.lines.prefix(3).joined(separator: " · ")).font(.caption).foregroundStyle(settings.theme.muted).lineLimit(2)
                        }
                        Spacer()
                        Menu {
                            Button(role: .destructive) { Task { await op("del", id: a.id) } } label: { Label("Usuń", systemImage: "trash") }
                        } label: { Image(systemName: "ellipsis.circle").font(.title3) }
                    }
                }
            }
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Nowa aplikacja").font(.headline)
                    TextField("Opisz, czego potrzebujesz – np. licznik wody na dziś", text: $idea, axis: .vertical)
                        .lineLimit(3...6)
                        .padding(12)
                        .background(settings.theme.soft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    Button("Zbuduj z AI") { Task { await make() } }.buttonStyle(.pill).disabled(idea.isEmpty)
                    Text("Budowanie korzysta z AI na Inkorze. Gotowe aplikacje działają bez internetu.")
                        .font(.footnote).foregroundStyle(settings.theme.muted)
                }
            }
        }
        .toast($message)
        .task {
            while !Task.isCancelled {
                await load()
                try? await Task.sleep(nanoseconds: (data?.busy == true ? 3 : 30) * 1_000_000_000)
            }
        }
    }

    private func load() async {
        if let r = try? await client.json(AppsResponse.self, "/myappsapi") { data = r }
    }

    private func op(_ o: String, id: String = "") async {
        _ = try? await client.post("/myappsapi?op=\(o)&id=\(id)")
        await load()
    }

    private func make() async {
        guard let r = try? await client.json(OkResponse.self, "/myappsapi?op=make", post: true, body: Data(idea.utf8)) else { return }
        if r.err == "ai" { message = "Inkora nie ma klucza AI albo internetu"; return }
        message = "AI buduje – zobaczysz to też na Inkorze"
        idea = ""
        await load()
    }
}

struct ToolsView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var client: InkoraClient
    @State private var info: InfoResponse?
    @State private var message: String?

    var body: some View {
        Screen("Narzędzia") {
            if info == nil { ProgressView().frame(maxWidth: .infinity).padding(.top, 30) }
            ForEach(Array((info?.cats ?? []).enumerated()), id: \.offset) { ci, cat in
                let tools = (info?.tools ?? []).filter { $0.c == ci }
                if !tools.isEmpty {
                    Text(cat).font(.subheadline.weight(.semibold)).foregroundStyle(settings.theme.muted).padding(.top, 6)
                    ForEach(tools) { t in
                        Button { Task { await open(t.i) } } label: {
                            Card {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(t.n).font(.body.weight(.semibold))
                                        Text(t.s).font(.caption).foregroundStyle(settings.theme.muted)
                                    }
                                    Spacer()
                                    Image(systemName: "arrow.up.forward.app")
                                }
                                .foregroundStyle(settings.theme.ink)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .toast($message)
        .task { info = try? await client.json(InfoResponse.self, "/api/info") }
    }

    private func open(_ i: Int) async {
        if (try? await client.post("/api/do?a=open&i=\(i)")) != nil { message = "Otwarte na Inkorze" }
    }
}

struct SettingsView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var client: InkoraClient

    var body: some View {
        Form {
            Section("Ty") {
                TextField("Imię", text: $settings.name)
            }
            Section("Wygląd") {
                Picker("Motyw", selection: $settings.theme) {
                    ForEach(AppTheme.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            Section("Ekran startowy") {
                ForEach(HomeCard.allCases) { c in
                    Toggle(isOn: Binding(get: { settings.cards.contains(c) },
                                         set: { on in if on { settings.cards.append(c) } else { settings.cards.removeAll { $0 == c } } })) {
                        Label(c.title, systemImage: c.icon)
                    }
                }
            }
            Section {
                LabeledContent("Inkora", value: settings.host.isEmpty ? "–" : settings.host)
                LabeledContent("Teraz", value: client.mode.label)
                Toggle("Łącz z daleka", isOn: $settings.remoteAllowed)
                NavigationLink("Połącz ponownie") { ConnectPage(finish: {}, allowSkip: false) }
                Button("Rozłącz ten telefon", role: .destructive) { settings.forgetInkora() }
            } header: {
                Text("Połączenie")
            } footer: {
                Text(settings.hasRemote
                     ? "Z daleka aplikacja łączy się przez darmowego pośrednika (\(settings.remoteRelay)). Wiadomości są zaszyfrowane – pośrednik nic nie widzi. Działa, gdy Inkora nie śpi i ma Wi-Fi."
                     : "Dostęp z daleka włączy się po połączeniu w domu.")
            }
            Section("O aplikacji") {
                LabeledContent("Wersja", value: "1.0")
                Button("Pokaż powitanie jeszcze raz") { settings.onboarded = false }
            }
        }
        .scrollContentBackground(.hidden)
        .background(settings.theme.background.ignoresSafeArea())
        .navigationTitle("Ustawienia")
    }
}
