import SwiftUI

/// First start: a few calm pages to make the app yours, then the link with Inkora.
struct OnboardingView: View {
    @EnvironmentObject var settings: AppSettings
    @State private var step = 0
    private let steps = 5

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                ForEach(0..<steps, id: \.self) { i in
                    Capsule()
                        .fill(i <= step ? settings.theme.ink : settings.theme.soft)
                        .frame(height: 4)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .animation(.easeInOut, value: step)

            TabView(selection: $step) {
                WelcomePage(next: next).tag(0)
                NamePage(next: next).tag(1)
                LookPage(next: next).tag(2)
                CardsPage(next: next).tag(3)
                ConnectPage(finish: finish).tag(4)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .animation(.easeInOut, value: step)
        }
        .background(settings.theme.background.ignoresSafeArea())
    }

    private func next() { withAnimation { step = min(step + 1, steps - 1) } }
    private func finish() { withAnimation { settings.onboarded = true } }
}

private struct PageFrame<Content: View>: View {
    @EnvironmentObject var settings: AppSettings
    let title: String
    let subtitle: String
    let content: Content
    init(_ title: String, _ subtitle: String, @ViewBuilder _ content: () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Spacer(minLength: 20)
            Text(title)
                .font(.system(size: 34, weight: .heavy))
                .foregroundStyle(settings.theme.ink)
            Text(subtitle)
                .font(.system(size: 17))
                .foregroundStyle(settings.theme.muted)
            content
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct WelcomePage: View {
    @EnvironmentObject var settings: AppSettings
    let next: () -> Void
    @State private var appear = false

    var body: some View {
        VStack(spacing: 28) {
            Spacer()
            ZStack {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(settings.theme.card)
                    .frame(width: 168, height: 270)
                    .shadow(color: .black.opacity(0.12), radius: 24, y: 12)
                VStack(alignment: .leading, spacing: 10) {
                    Capsule().fill(settings.theme.ink).frame(width: 90, height: 10)
                    ForEach(0..<6, id: \.self) { i in
                        Capsule().fill(settings.theme.soft).frame(width: i % 2 == 0 ? 120 : 96, height: 8)
                    }
                    Spacer().frame(height: 6)
                    Capsule().fill(settings.theme.ink).frame(width: 120, height: 26)
                }
                .frame(width: 130)
            }
            .rotationEffect(.degrees(appear ? -4 : 0))
            .scaleEffect(appear ? 1 : 0.9)
            .opacity(appear ? 1 : 0)
            Wordmark(size: 40)
            Text("Twoja Inkora w kieszeni.\nPilot, notatki, książki i czat – w domu i z daleka.")
                .multilineTextAlignment(.center)
                .font(.system(size: 17))
                .foregroundStyle(settings.theme.muted)
            Spacer()
            Button("Zaczynamy", action: next).buttonStyle(.pill)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 28)
        .onAppear { withAnimation(.spring(response: 0.7, dampingFraction: 0.7)) { appear = true } }
    }
}

private struct NamePage: View {
    @EnvironmentObject var settings: AppSettings
    let next: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        PageFrame("Jak masz na imię?", "Inkora będzie się z Tobą witać.") {
            TextField("Twoje imię", text: $settings.name)
                .font(.system(size: 24, weight: .semibold))
                .textInputAutocapitalization(.words)
                .padding(16)
                .background(settings.theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .focused($focused)
                .submitLabel(.next)
                .onSubmit(next)
            if !settings.name.isEmpty {
                Text(settings.greeting + " 👋")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(settings.theme.ink)
                    .transition(.opacity)
            }
            Spacer()
            Button(settings.name.isEmpty ? "Pomiń" : "Dalej") { focused = false; next() }
                .buttonStyle(PillButtonStyle(filled: !settings.name.isEmpty))
        }
        .animation(.easeInOut, value: settings.name.isEmpty)
    }
}

private struct LookPage: View {
    @EnvironmentObject var settings: AppSettings
    let next: () -> Void

    var body: some View {
        PageFrame("Wybierz wygląd", "Możesz to zmienić później w ustawieniach.") {
            HStack(spacing: 12) {
                ForEach(AppTheme.allCases) { t in
                    Button { withAnimation { settings.theme = t } } label: {
                        VStack(spacing: 10) {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(t.background)
                                .overlay(
                                    VStack(alignment: .leading, spacing: 6) {
                                        Capsule().fill(t.ink).frame(width: 40, height: 6)
                                        RoundedRectangle(cornerRadius: 6).fill(t.card).frame(height: 30)
                                        RoundedRectangle(cornerRadius: 6).fill(t.card).frame(height: 20)
                                        Capsule().fill(t.ink).frame(height: 12)
                                    }
                                    .padding(10)
                                )
                                .frame(height: 140)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .strokeBorder(settings.theme == t ? settings.theme.ink : settings.theme.soft, lineWidth: settings.theme == t ? 3 : 1)
                                )
                            Text(t.title).font(.subheadline.weight(.semibold)).foregroundStyle(settings.theme.ink)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            Spacer()
            Button("Dalej", action: next).buttonStyle(.pill)
        }
    }
}

private struct CardsPage: View {
    @EnvironmentObject var settings: AppSettings
    let next: () -> Void

    var body: some View {
        PageFrame("Co chcesz widzieć?", "Wybierz, co pokaże ekran startowy.") {
            VStack(spacing: 10) {
                ForEach(HomeCard.allCases) { c in
                    let on = settings.cards.contains(c)
                    Button {
                        withAnimation(.spring(response: 0.3)) {
                            if on { settings.cards.removeAll { $0 == c } } else { settings.cards.append(c) }
                        }
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: c.icon).font(.system(size: 20, weight: .semibold)).frame(width: 30)
                            Text(c.title).font(.system(size: 17, weight: .semibold))
                            Spacer()
                            Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 22))
                        }
                        .foregroundStyle(settings.theme.ink)
                        .padding(14)
                        .background(settings.theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            Spacer()
            Button("Dalej", action: next).buttonStyle(.pill)
        }
    }
}

/// Finds Inkora on the Wi-Fi and asks it for approval.
struct ConnectPage: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var client: InkoraClient
    var finish: () -> Void
    var allowSkip = true

    @State private var phase: Phase = .idle
    @State private var found: [String] = []
    @State private var manual = ""
    @State private var code = 0

    enum Phase: Equatable { case idle, scanning, notFound, asking, approved, denied, failed(String) }

    var body: some View {
        PageFrame("Połącz z Inkorą", "Telefon i Inkora w tej samej sieci Wi-Fi – tylko ten pierwszy raz. Potem działa też z daleka.") {
            switch phase {
            case .asking:
                Card {
                    VStack(spacing: 12) {
                        Text("Zatwierdź na Inkorze").font(.headline)
                        Text("Na ekranie Inkory pojawiła się prośba. Sprawdź kod i wybierz, na jak długo pozwolić.")
                            .font(.subheadline).foregroundStyle(settings.theme.muted).multilineTextAlignment(.center)
                        Text("\(code)").font(.system(size: 64, weight: .black, design: .rounded)).tracking(6)
                        ProgressView()
                    }
                    .frame(maxWidth: .infinity)
                }
            case .approved:
                Card {
                    VStack(spacing: 10) {
                        Image(systemName: "checkmark.seal.fill").font(.system(size: 54))
                        Text("Połączono!").font(.title2.weight(.bold))
                        Text("Teraz możesz korzystać z Inkory w domu i poza domem.").font(.subheadline)
                            .foregroundStyle(settings.theme.muted).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .foregroundStyle(settings.theme.ink)
                }
            default:
                if phase == .scanning {
                    HStack(spacing: 12) { ProgressView(); Text("Szukam Inkory w sieci…") }
                        .foregroundStyle(settings.theme.muted)
                }
                if phase == .notFound {
                    Text("Nie znalazłem Inkory. Sprawdź, czy ma włączone Wi-Fi i czy telefon jest w tej samej sieci.")
                        .font(.subheadline).foregroundStyle(settings.theme.muted)
                }
                if phase == .denied { Text("Odmówiono na Inkorze.").foregroundStyle(.red) }
                if case .failed(let m) = phase { Text(m).foregroundStyle(.red) }
                if found.count > 1 {
                    ForEach(found, id: \.self) { ip in
                        Button("Inkora \(ip)") { Task { await ask(ip) } }.buttonStyle(.pillOutline)
                    }
                }
                HStack {
                    TextField("albo wpisz adres, np. 192.168.1.35", text: $manual)
                        .keyboardType(.decimalPad)
                        .padding(14)
                        .background(settings.theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    Button("OK") { Task { await ask(manual.trimmingCharacters(in: .whitespaces)) } }
                        .disabled(manual.isEmpty)
                        .font(.headline)
                        .padding(.horizontal, 8)
                }
                Text("Adres zobaczysz na Inkorze w Ustawieniach → Wi-Fi.").font(.footnote).foregroundStyle(settings.theme.muted)
            }
            Spacer()
            if phase == .approved {
                Button("Gotowe", action: finish).buttonStyle(.pill)
            } else if phase != .asking {
                Button(phase == .scanning ? "Szukam…" : "Znajdź moją Inkorę") { Task { await scan() } }
                    .buttonStyle(.pill)
                    .disabled(phase == .scanning)
                if allowSkip {
                    Button("Połączę później", action: finish).buttonStyle(.pillOutline)
                }
            }
        }
        .animation(.easeInOut, value: phase)
    }

    private func scan() async {
        phase = .scanning
        found = await client.scan()
        if found.count == 1 { await ask(found[0]) } else { phase = found.isEmpty ? .notFound : .idle }
    }

    private func ask(_ ip: String) async {
        guard !ip.isEmpty else { return }
        if settings.host != ip { settings.cookie = "" }
        settings.host = ip
        if !settings.cookie.isEmpty, let r = await client.probe(ip, "GET", "/api/info"), r.0 == 200 {
            await client.fetchRemoteAccess()
            phase = .approved
            return
        }
        guard let r = await client.probe(ip, "POST", "/ask"),
              let o = try? JSONSerialization.jsonObject(with: r.1) as? [String: Any],
              let id = (o["id"] as? NSNumber)?.intValue else {
            phase = .failed("Inkora pod adresem \(ip) nie odpowiada.")
            return
        }
        code = (o["code"] as? NSNumber)?.intValue ?? 0
        phase = .asking
        for _ in 0..<90 {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard let s = await client.probe(ip, "GET", "/status?id=\(id)"),
                  let so = try? JSONSerialization.jsonObject(with: s.1) as? [String: Any],
                  let state = so["s"] as? String else { continue }
            if state == "ok" {
                client.needsPairing = false
                await client.fetchRemoteAccess()
                phase = .approved
                return
            }
            if state == "no" { phase = .denied; return }
            if state == "timeout" || state == "gone" { phase = .failed("Czas minął. Spróbuj jeszcze raz."); return }
        }
        phase = .failed("Czas minął. Spróbuj jeszcze raz.")
    }
}
