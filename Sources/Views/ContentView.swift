import SwiftUI

struct ContentView: View {
    @Binding var isUnlocked: Bool
    var focusComposer: Bool

    @EnvironmentObject private var log: ChatLog
    @EnvironmentObject private var compass: CompassManager
    @EnvironmentObject private var multipeer: MultipeerManager
    @EnvironmentObject private var supabase: SupabaseService

    @State private var draft = ""
    @State private var mode: LinkMode = .auto
    @State private var showRadar = false
    @State private var showSettings = false
    @State private var isSending = false
    @State private var didStart = false
    @FocusState private var composerFocused: Bool
    @Environment(\.scenePhase) private var scenePhase

    private var internetMessaging: Bool {
        if mode == .bluetooth {
            return false
        }
        return supabase.supabaseReachable
    }

    private var statusColor: Color {
        internetMessaging ? HorizonColor.emerald : HorizonColor.electric
    }

    private var statusTitle: String {
        internetMessaging ? "Internet" : "Bluetooth Offline"
    }

    private var modeCaption: String {
        switch mode {
        case .auto:
            return multipeer.connectedPeerCount > 0 && !internetMessaging
                ? "Auto · \(multipeer.connectedPeerCount) nearby"
                : "Auto"
        case .internet:
            return "Manual"
        case .bluetooth:
            return multipeer.connectedPeerCount > 0
                ? "Manual · \(multipeer.connectedPeerCount) nearby"
                : "Manual"
        }
    }

    private var bannerError: String? {
        if let error = supabase.lastError, !error.isEmpty {
            return error
        }
        if let error = multipeer.lastError, !error.isEmpty {
            return error
        }
        return nil
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if showRadar {
                radarBar
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            messages
            composer
        }
        .background(HorizonColor.navy.ignoresSafeArea())
        .animation(.easeInOut(duration: 0.28), value: showRadar)
        .onAppear {
            guard !didStart else { return }
            didStart = true
            compass.start()
            multipeer.start()
            supabase.start()
            multipeer.setBackgrounded(scenePhase == .background)
            if focusComposer {
                composerFocused = true
            }
        }
        .onChange(of: scenePhase) { _, phase in
            multipeer.setBackgrounded(phase == .background)
        }
        .onChange(of: focusComposer) { _, focused in
            if focused {
                composerFocused = true
            }
        }
        .onChange(of: draft) { _, _ in
            supabase.lastError = nil
            multipeer.lastError = nil
        }
        .sheet(isPresented: $showSettings) {
            SettingsView(isUnlocked: $isUnlocked)
                .presentationBackground(HorizonColor.navy)
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.28)) {
                    showRadar.toggle()
                }
            } label: {
                ZStack {
                    Circle()
                        .fill(HorizonColor.yellow)
                        .shadow(color: HorizonColor.yellow.opacity(0.4), radius: 8)
                    Image(systemName: "location.north.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(HorizonColor.navy)
                }
                .frame(width: 44, height: 44)
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityLabel(showRadar ? "Hide compass" : "Show compass")

            Button {
                cycleMode()
            } label: {
                ZStack {
                    Circle()
                        .fill(statusColor)
                    Image(systemName: internetMessaging ? "wifi" : "dot.radiowaves.left.and.right")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Color.white)
                }
                .frame(width: 44, height: 44)
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityLabel(statusTitle)

            VStack(alignment: .leading, spacing: 1) {
                Text(statusTitle)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.white)
                Text(modeCaption)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.62))
            }

            Spacer(minLength: 8)

            Button {
                showSettings = true
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings")
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 10)
    }

    private var radarBar: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .stroke(HorizonColor.yellow.opacity(0.85), lineWidth: 1.5)
                Image(systemName: "location.north.fill")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(HorizonColor.yellow)
                    .rotationEffect(.degrees(compass.relativeBearing))
                    .animation(.easeInOut(duration: 0.35), value: compass.relativeBearing)
            }
            .frame(width: 36, height: 36)

            VStack(alignment: .leading, spacing: 2) {
                Text(compass.distanceText)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.white)
                Text(compass.peerName.isEmpty ? "Waiting for a peer location" : "Toward \(compass.peerName)")
                    .font(.caption)
                    .foregroundStyle(Color.white.opacity(0.62))
                    .lineLimit(1)
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(HorizonColor.bubble)
    }

    private var messages: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 12) {
                    if log.messages.isEmpty {
                        Text("No messages yet")
                            .font(.subheadline)
                            .foregroundStyle(Color.white.opacity(0.5))
                            .frame(maxWidth: .infinity)
                            .padding(.top, 36)
                    }
                    ForEach(log.messages) { message in
                        bubble(message)
                            .id(message.id)
                    }
                }
                .padding(.vertical, 12)
            }
            .onChange(of: log.messages.count) { _, _ in
                guard let last = log.messages.last else { return }
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
        }
    }

    private func bubble(_ message: ChatMessage) -> some View {
        HStack {
            if message.isMine { Spacer(minLength: 48) }
            VStack(alignment: message.isMine ? .trailing : .leading, spacing: 4) {
                if !message.isMine {
                    Text(message.senderName)
                        .font(.caption)
                        .foregroundStyle(Color.white.opacity(0.55))
                }
                Text(message.text)
                    .font(.body)
                    .foregroundStyle(Color.white)
                    .multilineTextAlignment(message.isMine ? .trailing : .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(HorizonColor.bubble, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(
                                message.isMine ? HorizonColor.yellow.opacity(0.85) : Color.white.opacity(0.06),
                                lineWidth: 1
                            )
                    )
                Text(message.timestamp, format: .dateTime.hour().minute())
                    .font(.caption2)
                    .foregroundStyle(Color.white.opacity(0.45))
            }
            .frame(maxWidth: 300, alignment: message.isMine ? .trailing : .leading)
            if !message.isMine { Spacer(minLength: 48) }
        }
        .padding(.horizontal, 16)
    }

    private var composer: some View {
        VStack(spacing: 6) {
            if let bannerError {
                Text(bannerError)
                    .font(.caption)
                    .foregroundStyle(HorizonColor.yellow)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 10) {
                TextField(
                    "Message",
                    text: $draft,
                    prompt: Text("Message").foregroundStyle(Color.white.opacity(0.4))
                )
                .focused($composerFocused)
                .textFieldStyle(.plain)
                .foregroundStyle(Color.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(HorizonColor.bubble, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .tint(HorizonColor.yellow)

                Button {
                    Task { await send() }
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(HorizonColor.navy)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(HorizonColor.yellow))
                }
                .buttonStyle(PressScaleStyle())
                .disabled(isSending || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .opacity(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.45 : 1)
                .accessibilityLabel("Send")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background(HorizonColor.navy)
    }

    private func cycleMode() {
        switch mode {
        case .auto:
            mode = .internet
        case .internet:
            mode = .bluetooth
        case .bluetooth:
            mode = .auto
        }
    }

    private var usesInternet: Bool {
        switch mode {
        case .bluetooth:
            return false
        case .internet, .auto:
            return supabase.isOnline && supabase.isConfigured
        }
    }

    private func send() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isSending else { return }
        isSending = true
        defer { isSending = false }
        let latitude = compass.latitude
        let longitude = compass.longitude

        if mode == .internet && !(supabase.isOnline && supabase.isConfigured) {
            if !supabase.isConfigured {
                supabase.lastError = "Add SUPABASE_URL and SUPABASE_ANON_KEY in SupabaseService.swift"
            } else {
                supabase.lastError = "No internet connection"
            }
            return
        }

        draft = ""
        if usesInternet {
            await supabase.send(text: text, latitude: latitude, longitude: longitude)
        } else {
            multipeer.send(text: text, latitude: latitude, longitude: longitude)
        }
    }
}
