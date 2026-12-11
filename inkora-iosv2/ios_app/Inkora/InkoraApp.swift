import SwiftUI

@main
struct InkoraApp: App {
    @StateObject private var settings = AppSettings()
    @StateObject private var client = InkoraClient()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(settings)
                .environmentObject(client)
                .preferredColorScheme(settings.theme.scheme)
                .tint(settings.theme.ink)
                .onAppear { client.attach(settings) }
        }
        .onChange(of: phase) { newPhase in
            // Nothing runs while the app is in the background: the relay link is closed and
            // every refresh loop stops with its view. Zero battery when you are not using it.
            client.setActive(newPhase == .active)
        }
    }
}

struct RootView: View {
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        ZStack {
            settings.theme.background.ignoresSafeArea()
            if settings.onboarded {
                MainTabs()
                    .transition(.opacity)
            } else {
                OnboardingView()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: settings.onboarded)
    }
}

struct MainTabs: View {
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        TabView {
            NavigationStack { HomeView() }
                .tabItem { Label("Start", systemImage: "house") }
            NavigationStack { RemoteView() }
                .tabItem { Label("Pilot", systemImage: "dot.circle.and.hand.point.up.left.fill") }
            NavigationStack { NotesView() }
                .tabItem { Label("Notatki", systemImage: "note.text") }
            NavigationStack { ChatListView() }
                .tabItem { Label("Czat AI", systemImage: "bubble.left.and.bubble.right") }
            NavigationStack { MoreView() }
                .tabItem { Label("Więcej", systemImage: "ellipsis.circle") }
        }
    }
}
