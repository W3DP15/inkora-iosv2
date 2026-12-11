import SwiftUI
import PhotosUI
import UIKit

struct ChatListView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var client: InkoraClient
    @State private var list: [ChatList.Item] = []
    @State private var open: String?

    var body: some View {
        Screen("Czat z AI") {
            Button { Task { await newChat() } } label: { Label("Nowa rozmowa", systemImage: "plus") }
                .buttonStyle(.pill)
            if list.isEmpty {
                Card { Text("Nie ma jeszcze rozmów. Zacznij nową – odpowiada AI na Inkorze.").foregroundStyle(settings.theme.muted) }
            }
            ForEach(list) { c in
                NavigationLink(value: c.id) {
                    Card {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(c.t.isEmpty ? "(bez tekstu)" : c.t).font(.body.weight(.semibold)).lineLimit(2)
                                .foregroundStyle(settings.theme.ink)
                            Text("\(c.d ?? "") · \(c.n) wiad.").font(.caption).foregroundStyle(settings.theme.muted)
                        }
                    }
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button(role: .destructive) { Task { await delete(c.id) } } label: { Label("Usuń", systemImage: "trash") }
                }
            }
            Text("Przytrzymaj rozmowę, by ją usunąć. Odpowiedzi wymagają internetu na Inkorze.")
                .font(.footnote).foregroundStyle(settings.theme.muted)
        }
        .navigationDestination(for: String.self) { id in ChatView(id: id) }
        .navigationDestination(isPresented: Binding(get: { open != nil }, set: { if !$0 { open = nil } })) {
            if let open { ChatView(id: open) }
        }
        .refreshable { await load() }
        .task { await load() }
    }

    private func load() async {
        if let r = try? await client.json(ChatList.self, "/chatapi?op=list") { list = r.list }
    }

    private func newChat() async {
        _ = try? await client.post("/chatapi?op=new")
        if let r = try? await client.json(ChatList.self, "/chatapi?op=list") {
            list = r.list
            open = r.cur
        }
    }

    private func delete(_ id: String) async {
        _ = try? await client.post("/chatapi?op=del&id=\(id)")
        await load()
    }
}

struct ChatView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var client: InkoraClient
    let id: String
    @State private var conv: ChatConversation?
    @State private var text = ""
    @State private var photo: PhotosPickerItem?
    @State private var photoData: String = ""
    @State private var sending = false
    @State private var message: String?

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(Array((conv?.msgs ?? []).enumerated()), id: \.offset) { i, m in
                            HStack {
                                if m.u { Spacer(minLength: 40) }
                                Text(m.t)
                                    .textSelection(.enabled)
                                    .padding(.horizontal, 14).padding(.vertical, 10)
                                    .foregroundStyle(m.u ? settings.theme.onInk : settings.theme.ink)
                                    .background(m.u ? settings.theme.ink : settings.theme.card,
                                                in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                                if !m.u { Spacer(minLength: 40) }
                            }
                            .id(i)
                        }
                        if conv?.busy == true {
                            HStack { ProgressView().padding(12).background(settings.theme.card, in: Capsule()); Spacer() }
                        }
                    }
                    .padding(16)
                }
                .onChange(of: conv?.msgs.count ?? 0) { n in withAnimation { proxy.scrollTo(n - 1, anchor: .bottom) } }
            }
            HStack(spacing: 10) {
                PhotosPicker(selection: $photo, matching: .images) {
                    Image(systemName: photoData.isEmpty ? "photo" : "photo.fill").font(.system(size: 22))
                }
                TextField("Napisz do AI…", text: $text, axis: .vertical)
                    .lineLimit(1...5)
                    .padding(12)
                    .background(settings.theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                Button { Task { await send() } } label: {
                    Image(systemName: "arrow.up").font(.system(size: 18, weight: .bold))
                        .foregroundStyle(settings.theme.onInk)
                        .frame(width: 42, height: 42)
                        .background(settings.theme.ink, in: Circle())
                }
                .disabled(sending || conv?.busy == true || (text.isEmpty && photoData.isEmpty))
            }
            .padding(12)
            .background(settings.theme.background)
        }
        .foregroundStyle(settings.theme.ink)
        .background(settings.theme.background.ignoresSafeArea())
        .navigationTitle("Rozmowa")
        .navigationBarTitleDisplayMode(.inline)
        .toast($message)
        .onChange(of: photo) { item in Task { await loadPhoto(item) } }
        .task {
            while !Task.isCancelled {
                await load()
                try? await Task.sleep(nanoseconds: (conv?.busy == true ? 2 : 15) * 1_000_000_000)
            }
        }
    }

    private func load() async {
        if let c = try? await client.json(ChatConversation.self, "/chatapi?op=get&id=\(id)") { conv = c }
    }

    private func loadPhoto(_ item: PhotosPickerItem?) async {
        guard let item, let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) else { return }
        let maxSide: CGFloat = 1024
        let scale = min(1, maxSide / max(img.size.width, img.size.height))
        let size = CGSize(width: img.size.width * scale, height: img.size.height * scale)
        let small = UIGraphicsImageRenderer(size: size).image { _ in img.draw(in: CGRect(origin: .zero, size: size)) }
        photoData = small.jpegData(compressionQuality: 0.75)?.base64EncodedString() ?? ""
    }

    private func send() async {
        sending = true
        defer { sending = false }
        let body = Data((formEncode(text) + "\n" + photoData).utf8)
        guard let data = try? await client.post("/chatapi?op=send&id=\(id)", body: body, timeout: 60),
              let r = try? JSONDecoder().decode(OkResponse.self, from: data) else {
            message = "Nie udało się wysłać"
            return
        }
        if r.err == "busy" { message = "AI jeszcze odpowiada"; return }
        if r.err == "ai" { message = "Inkora nie ma klucza AI albo internetu"; return }
        text = ""
        photoData = ""
        photo = nil
        await load()
    }
}
