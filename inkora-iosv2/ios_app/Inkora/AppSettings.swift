import SwiftUI

enum AppTheme: String, CaseIterable, Identifiable {
    case paper, light, dark
    var id: String { rawValue }

    var title: String {
        switch self {
        case .paper: return "Papier"
        case .light: return "Jasny"
        case .dark: return "Ciemny"
        }
    }

    var scheme: ColorScheme? {
        switch self {
        case .dark: return .dark
        default: return .light
        }
    }

    var background: Color {
        switch self {
        case .paper: return Color(red: 0.95, green: 0.94, blue: 0.90)
        case .light: return Color(red: 0.96, green: 0.96, blue: 0.97)
        case .dark: return Color(red: 0.07, green: 0.07, blue: 0.08)
        }
    }

    var card: Color {
        switch self {
        case .paper: return Color(red: 0.99, green: 0.98, blue: 0.95)
        case .light: return .white
        case .dark: return Color(red: 0.14, green: 0.14, blue: 0.15)
        }
    }

    var ink: Color {
        self == .dark ? Color(white: 0.96) : Color(red: 0.08, green: 0.08, blue: 0.08)
    }

    var onInk: Color {
        self == .dark ? .black : .white
    }

    var muted: Color {
        self == .dark ? Color(white: 0.6) : Color(white: 0.45)
    }

    var soft: Color {
        switch self {
        case .paper: return Color(red: 0.91, green: 0.90, blue: 0.85)
        case .light: return Color(white: 0.93)
        case .dark: return Color(white: 0.2)
        }
    }
}

enum HomeCard: String, CaseIterable, Identifiable {
    case battery, storage, wifi, steps, habits, now
    var id: String { rawValue }

    var title: String {
        switch self {
        case .battery: return "Bateria"
        case .storage: return "Miejsce na karcie"
        case .wifi: return "Wi-Fi"
        case .steps: return "Kroki"
        case .habits: return "Nawyki"
        case .now: return "Co jest na Inkorze"
        }
    }

    var icon: String {
        switch self {
        case .battery: return "battery.75"
        case .storage: return "sdcard"
        case .wifi: return "wifi"
        case .steps: return "figure.walk"
        case .habits: return "checkmark.circle"
        case .now: return "rectangle.portrait"
        }
    }
}

/// Everything the app remembers, on this phone only.
@MainActor
final class AppSettings: ObservableObject {
    private let d = UserDefaults.standard

    @Published var onboarded: Bool { didSet { d.set(onboarded, forKey: "onboarded") } }
    @Published var name: String { didSet { d.set(name, forKey: "name") } }
    @Published var theme: AppTheme { didSet { d.set(theme.rawValue, forKey: "theme") } }
    @Published var cards: [HomeCard] { didSet { d.set(cards.map(\.rawValue), forKey: "cards") } }
    @Published var host: String { didSet { d.set(host, forKey: "host") } }
    @Published var cookie: String { didSet { d.set(cookie, forKey: "cookie") } }
    @Published var remoteId: String { didSet { d.set(remoteId, forKey: "remoteId") } }
    @Published var remoteKey: String { didSet { d.set(remoteKey, forKey: "remoteKey") } }
    @Published var remoteRelay: String { didSet { d.set(remoteRelay, forKey: "remoteRelay") } }
    @Published var remoteAllowed: Bool { didSet { d.set(remoteAllowed, forKey: "remoteAllowed") } }

    init() {
        onboarded = d.bool(forKey: "onboarded")
        name = d.string(forKey: "name") ?? ""
        theme = AppTheme(rawValue: d.string(forKey: "theme") ?? "") ?? .paper
        let saved = (d.array(forKey: "cards") as? [String] ?? []).compactMap(HomeCard.init(rawValue:))
        cards = saved.isEmpty ? [.battery, .now, .habits, .steps] : saved
        host = d.string(forKey: "host") ?? ""
        cookie = d.string(forKey: "cookie") ?? ""
        remoteId = d.string(forKey: "remoteId") ?? ""
        remoteKey = d.string(forKey: "remoteKey") ?? ""
        remoteRelay = d.string(forKey: "remoteRelay") ?? "broker.emqx.io"
        remoteAllowed = d.object(forKey: "remoteAllowed") as? Bool ?? true
    }

    var paired: Bool { !host.isEmpty && !cookie.isEmpty }
    var hasRemote: Bool { remoteId.count == 24 && remoteKey.count == 64 }

    var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        let part = h < 5 ? "Dobrej nocy" : h < 12 ? "Dzień dobry" : h < 18 ? "Cześć" : "Dobry wieczór"
        return name.isEmpty ? part : "\(part), \(name)"
    }

    func forgetInkora() {
        cookie = ""
        remoteId = ""
        remoteKey = ""
    }
}
