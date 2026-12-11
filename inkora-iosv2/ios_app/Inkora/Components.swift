import SwiftUI

// MARK: data from Inkora

struct InfoResponse: Decodable {
    struct Wifi: Decodable { let ssid: String?; let ip: String? }
    struct SD: Decodable { let t: Double; let f: Double }
    struct Battery: Decodable { let ok: Bool?; let p: Int?; let chg: Bool? }
    struct Steps: Decodable { let on: Bool?; let today: Int?; let goal: Int? }
    struct Habit: Decodable { let n: String; let m: Int }
    struct Tool: Decodable, Identifiable { let i: Int; let n: String; let s: String; let c: Int; var id: Int { i } }
    let view: String?
    let wifi: Wifi?
    let sd: SD?
    let bat: Battery?
    let steps: Steps?
    let habits: [Habit]?
    let tools: [Tool]?
    let cats: [String]?
}

struct NotesResponse: Decodable {
    struct Note: Decodable, Identifiable {
        let id: String
        let k: String
        let at: Double
        let s: Double
        let t: String
        let done: Bool
    }
    let notes: [Note]
}

struct ChatList: Decodable {
    struct Item: Decodable, Identifiable { let id: String; let t: String; let n: Int; let d: String? }
    let cur: String
    let list: [Item]
}

struct ChatConversation: Decodable {
    struct Message: Decodable { let u: Bool; let t: String }
    let busy: Bool
    let status: String?
    let msgs: [Message]
}

struct AppsResponse: Decodable {
    struct App: Decodable, Identifiable { let id: String; let name: String; let lines: [String] }
    struct Pending: Decodable { let name: String; let lines: [String] }
    let apps: [App]
    let pending: Pending?
    let busy: Bool
    let status: String?
}

struct OkResponse: Decodable {
    let ok: Int?
    let err: String?
}

// MARK: look

struct Card<Content: View>: View {
    @EnvironmentObject var settings: AppSettings
    let content: Content
    init(@ViewBuilder _ content: () -> Content) { self.content = content() }

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(settings.theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

struct PillButtonStyle: ButtonStyle {
    var filled = true

    func makeBody(configuration: Configuration) -> some View {
        PillBody(configuration: configuration, filled: filled)
    }
}

private struct PillBody: View {
    @EnvironmentObject var settings: AppSettings
    @Environment(\.isEnabled) private var enabled
    let configuration: ButtonStyleConfiguration
    let filled: Bool

    var body: some View {
        configuration.label
            .font(.system(size: 17, weight: .semibold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .foregroundStyle(filled ? settings.theme.onInk : settings.theme.ink)
            .background {
                Capsule().fill(filled ? settings.theme.ink : Color.clear)
                Capsule().strokeBorder(settings.theme.ink, lineWidth: filled ? 0 : 2)
            }
            .opacity(!enabled ? 0.4 : configuration.isPressed ? 0.7 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == PillButtonStyle {
    static var pill: PillButtonStyle { PillButtonStyle() }
    static var pillOutline: PillButtonStyle { PillButtonStyle(filled: false) }
}

struct Wordmark: View {
    @EnvironmentObject var settings: AppSettings
    var size: CGFloat = 26

    var body: some View {
        HStack(spacing: 2) {
            Text("ink").font(.system(size: size, weight: .heavy))
            Text("ora")
                .font(.system(size: size, weight: .black))
                .foregroundStyle(settings.theme.onInk)
                .padding(.horizontal, size * 0.22)
                .background(settings.theme.ink, in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
        }
        .foregroundStyle(settings.theme.ink)
    }
}

struct LinkBadge: View {
    @EnvironmentObject var client: InkoraClient
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(client.mode == .offline ? Color.red.opacity(0.7) : client.mode == .unknown ? settings.theme.muted : settings.theme.ink)
                .frame(width: 8, height: 8)
            Text(client.mode.label).font(.caption.weight(.medium))
        }
        .foregroundStyle(settings.theme.muted)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(settings.theme.soft, in: Capsule())
    }
}

struct ProgressLine: View {
    @EnvironmentObject var settings: AppSettings
    let value: Double

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(settings.theme.soft)
                Capsule().fill(settings.theme.ink).frame(width: max(6, g.size.width * min(1, max(0, value))))
            }
        }
        .frame(height: 8)
    }
}

struct Screen<Content: View>: View {
    @EnvironmentObject var settings: AppSettings
    let title: String
    let content: Content
    init(_ title: String, @ViewBuilder _ content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) { content }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
        }
        .background(settings.theme.background.ignoresSafeArea())
        .navigationTitle(title)
        .toolbar { ToolbarItem(placement: .navigationBarTrailing) { LinkBadge() } }
    }
}

struct Toast: ViewModifier {
    @Binding var text: String?
    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let t = text {
                Text(t)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18).padding(.vertical, 12)
                    .background(.black.opacity(0.88), in: Capsule())
                    .padding(.bottom, 20)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .task {
                        try? await Task.sleep(nanoseconds: 2_600_000_000)
                        withAnimation { text = nil }
                    }
            }
        }
        .animation(.spring(response: 0.35), value: text)
    }
}

extension View {
    func toast(_ text: Binding<String?>) -> some View { modifier(Toast(text: text)) }
}

func formEncode(_ s: String) -> String {
    var allowed = CharacterSet.alphanumerics
    allowed.insert(charactersIn: "-._~")
    return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
}
