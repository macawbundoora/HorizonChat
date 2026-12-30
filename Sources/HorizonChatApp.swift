import SwiftUI

@main
struct HorizonChatApp: App {
    @StateObject private var log: ChatLog
    @StateObject private var compass: CompassManager
    @StateObject private var multipeer: MultipeerManager
    @StateObject private var supabase: SupabaseService
    @State private var isUnlocked = false
    @State private var openChatFromLink = false

    init() {
        let log = ChatLog()
        let compass = CompassManager()
        _log = StateObject(wrappedValue: log)
        _compass = StateObject(wrappedValue: compass)
        _multipeer = StateObject(wrappedValue: MultipeerManager(log: log, compass: compass))
        _supabase = StateObject(wrappedValue: SupabaseService(log: log, compass: compass))
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                HorizonColor.navy.ignoresSafeArea()
                if isUnlocked {
                    ContentView(isUnlocked: $isUnlocked, focusComposer: openChatFromLink)
                        .transition(.opacity.combined(with: .scale(scale: 0.98)))
                } else {
                    LockScreenView(isUnlocked: $isUnlocked)
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.45), value: isUnlocked)
            .preferredColorScheme(.dark)
            .environmentObject(log)
            .environmentObject(compass)
            .environmentObject(multipeer)
            .environmentObject(supabase)
            .onOpenURL(perform: handle)
        }
    }

    private func handle(_ url: URL) {
        guard url.scheme?.lowercased() == "horizonchat" else { return }
        let host = (url.host ?? "").lowercased()
        let path = url.path.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if host == "chat" || path == "chat" {
            openChatFromLink = true
        }
    }
}
