import SwiftUI
import UIKit

struct RemoteView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var client: InkoraClient
    @State private var image: UIImage?
    @State private var typed = ""
    @State private var message: String?
    @State private var refreshTask: Task<Void, Never>?

    var body: some View {
        Screen("Pilot") {
            Card {
                VStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white)
                        if let image {
                            Image(uiImage: image).resizable().interpolation(.none).scaledToFit()
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .padding(6)
                        } else {
                            ProgressView()
                        }
                    }
                    .aspectRatio(480.0 / 800.0, contentMode: .fit)
                    .frame(maxHeight: 330)
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(settings.theme.ink, lineWidth: 2))
                    .onTapGesture { schedule(0) }

                    Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                        GridRow {
                            key("speaker.wave.1", 6, filled: false)
                            key("chevron.up", 0)
                            key("speaker.wave.3", 5, filled: false)
                        }
                        GridRow {
                            key("arrow.uturn.backward", 3, filled: false)
                            Button { press(2) } label: { Text("Wybierz").font(.headline) }
                                .buttonStyle(.pill)
                                .simultaneousGesture(LongPressGesture(minimumDuration: 0.6).onEnded { _ in press(4) })
                            key("sun.max", 7, filled: false)
                        }
                        GridRow {
                            Button { press(4) } label: { Text("Przytrzymaj").font(.subheadline.weight(.semibold)) }
                                .buttonStyle(.pillOutline)
                            key("chevron.down", 1)
                            key("arrow.clockwise", -1, filled: false)
                        }
                    }
                }
            }

            Card {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Pisz na Inkorze").font(.headline)
                    HStack {
                        TextField("Tekst do pola na Inkorze", text: $typed)
                            .padding(12)
                            .background(settings.theme.soft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        Button("Wpisz") { Task { await type() } }.font(.headline).disabled(typed.isEmpty)
                    }
                    Text("Działa, gdy Inkora pokazuje klawiaturę.").font(.footnote).foregroundStyle(settings.theme.muted)
                }
            }
        }
        .toast($message)
        .task { await shot() }
        .onDisappear { refreshTask?.cancel() }
    }

    private func key(_ icon: String, _ k: Int, filled: Bool = true) -> some View {
        Button { k < 0 ? schedule(0) : press(k) } label: {
            Image(systemName: icon).font(.system(size: 20, weight: .bold))
        }
        .buttonStyle(PillButtonStyle(filled: filled))
    }

    private func press(_ k: Int) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        Task {
            _ = try? await client.post("/remote?k=\(k)")
            schedule(k < 2 ? 0.5 : 0.9)
        }
    }

    private func schedule(_ delay: Double) {
        refreshTask?.cancel()
        refreshTask = Task {
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            if !Task.isCancelled { await shot() }
        }
    }

    private func shot() async {
        if let data = try? await client.get("/screen", timeout: 20), let img = UIImage(data: data) {
            image = img
        }
    }

    private func type() async {
        let t = typed
        guard let data = try? await client.post("/remote?t=1&s=1", body: Data(t.utf8)),
              let r = try? JSONDecoder().decode(OkResponse.self, from: data) else { return }
        if r.err == "nokb" {
            message = "Na Inkorze nie ma teraz pola do pisania"
        } else {
            typed = ""
            schedule(0.9)
        }
    }
}
