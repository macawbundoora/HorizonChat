import LocalAuthentication
import SwiftUI

struct LockScreenView: View {
    @Binding var isUnlocked: Bool
    @AppStorage(PinStore.key) private var storedPIN = PinStore.defaultPIN

    @State private var entered = false
    @State private var collapsed = false
    @State private var showPIN = false
    @State private var didAutoPrompt = false
    @State private var biometricsMessage: String?

    private var activePIN: String {
        storedPIN.count == 4 && storedPIN.allSatisfy(\.isNumber) ? storedPIN : PinStore.defaultPIN
    }

    var body: some View {
        ZStack {
            background

            VStack(spacing: collapsed ? 0 : 6) {
                HStack(spacing: collapsed ? 28 : 1) {
                    letter("H")
                    markCircle(systemName: "faceid", label: "Unlock with Face ID") {
                        authenticateWithFaceID()
                    }
                    letter("r")
                    letter("i")
                    letter("z")
                    markCircle(systemName: "asterisk", label: "Unlock with PIN") {
                        showPIN = true
                    }
                    letter("n")
                }
                .animation(.easeInOut(duration: 0.7), value: collapsed)

                Text("Chat")
                    .font(.system(size: 52, weight: .bold))
                    .foregroundStyle(Color.white)
                    .opacity(collapsed ? 0 : 1)
                    .scaleEffect(collapsed ? 0.2 : 1)
                    .frame(height: collapsed ? 0 : nil)
                    .clipped()
                    .animation(.easeInOut(duration: 0.7), value: collapsed)
            }
            .scaleEffect(entered ? 1 : 0.92)
            .opacity(entered ? 1 : 0)
            .accessibilityElement(children: collapsed ? .contain : .ignore)
            .accessibilityLabel(collapsed ? "" : "Horizon Chat")

            if collapsed, let biometricsMessage {
                VStack {
                    Spacer()
                    Text(biometricsMessage)
                        .font(.footnote)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Color.white.opacity(0.78))
                        .padding(.horizontal, 36)
                        .padding(.bottom, 72)
                }
                .transition(.opacity)
            }
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.8)) {
                entered = true
            }
        }
        .task {
            await revealIcons()
        }
        .sheet(isPresented: $showPIN) {
            PINUnlockSheet(pin: activePIN, showDefaultHint: activePIN == PinStore.defaultPIN) {
                isUnlocked = true
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .presentationBackground(HorizonColor.navy)
        }
    }

    private var background: some View {
        ZStack {
            HorizonColor.navy
            RadialGradient(
                colors: [
                    Color(red: 0.12, green: 0.24, blue: 0.40).opacity(0.55),
                    Color.clear
                ],
                center: .top,
                startRadius: 10,
                endRadius: 460
            )
            VStack {
                Spacer()
                HorizonColor.yellow
                    .opacity(0.22)
                    .frame(height: 2)
                    .blur(radius: 0.4)
                    .padding(.horizontal, 40)
                    .padding(.bottom, 108)
            }
        }
        .ignoresSafeArea()
    }

    private func letter(_ value: String) -> some View {
        Text(value)
            .font(.system(size: 52, weight: .bold))
            .foregroundStyle(Color.white)
            .lineLimit(1)
            .opacity(collapsed ? 0 : 1)
            .scaleEffect(collapsed ? 0.2 : 1)
            .frame(width: collapsed ? 0 : nil, height: collapsed ? 0 : nil)
            .clipped()
            .accessibilityHidden(true)
    }

    private func markCircle(systemName: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(HorizonColor.yellow)
                    .shadow(color: HorizonColor.yellow.opacity(collapsed ? 0.55 : 0.35), radius: collapsed ? 16 : 8)
                Image(systemName: systemName)
                    .font(.system(size: collapsed ? 34 : 0, weight: .semibold))
                    .foregroundStyle(HorizonColor.navy)
                    .opacity(collapsed ? 1 : 0)
            }
            .frame(width: collapsed ? 108 : 36, height: collapsed ? 108 : 36)
            .contentShape(Circle())
        }
        .buttonStyle(PressScaleStyle())
        .disabled(!collapsed)
        .accessibilityLabel(label)
    }

    private func revealIcons() async {
        do {
            try await Task.sleep(nanoseconds: 800_000_000)
        } catch {
            return
        }
        withAnimation(.easeInOut(duration: 0.7)) {
            collapsed = true
        }
        guard !didAutoPrompt else { return }
        didAutoPrompt = true
        do {
            try await Task.sleep(nanoseconds: 350_000_000)
        } catch {
            return
        }
        guard !isUnlocked else { return }
        authenticateWithFaceID()
    }

    private func authenticateWithFaceID() {
        let context = LAContext()
        context.localizedCancelTitle = "Use PIN"
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            biometricsMessage = "Face ID is unavailable. Use the PIN circle."
            return
        }
        context.evaluatePolicy(
            .deviceOwnerAuthenticationWithBiometrics,
            localizedReason: "Unlock Horizon Chat"
        ) { success, evalError in
            DispatchQueue.main.async {
                if success {
                    biometricsMessage = nil
                    isUnlocked = true
                } else if let evalError, !isUnlocked {
                    biometricsMessage = evalError.localizedDescription
                }
            }
        }
    }
}

private struct PINUnlockSheet: View {
    let pin: String
    let showDefaultHint: Bool
    let onSuccess: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var digits = ""
    @State private var message = ""
    @State private var invalidCount = 0

    private let columns = [
        GridItem(.flexible()),
        GridItem(.flexible()),
        GridItem(.flexible())
    ]
    private let keys = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "", "0", "delete"]

    var body: some View {
        VStack(spacing: 22) {
            Text("Enter PIN")
                .font(.title2.weight(.semibold))
                .foregroundStyle(Color.white)
                .padding(.top, 12)

            HStack(spacing: 14) {
                ForEach(0..<4, id: \.self) { index in
                    Circle()
                        .fill(index < digits.count ? HorizonColor.yellow : Color.white.opacity(0.16))
                        .frame(width: 14, height: 14)
                }
            }
            .modifier(ShakeEffect(animatableData: CGFloat(invalidCount)))
            .animation(.linear(duration: 0.35), value: invalidCount)

            if !message.isEmpty {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(HorizonColor.yellow)
            } else if showDefaultHint {
                Text("Default PIN is 1234")
                    .font(.footnote)
                    .foregroundStyle(Color.white.opacity(0.55))
            }

            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(keys, id: \.self) { key in
                    keyButton(key)
                }
            }
            .padding(.horizontal, 28)

            Button("Cancel") {
                dismiss()
            }
            .font(.body.weight(.medium))
            .foregroundStyle(Color.white.opacity(0.8))
            .padding(.bottom, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(HorizonColor.navy)
    }

    @ViewBuilder
    private func keyButton(_ key: String) -> some View {
        if key.isEmpty {
            Color.clear
                .frame(height: 72)
        } else {
            Button {
                tap(key)
            } label: {
                ZStack {
                    Circle()
                        .fill(HorizonColor.bubble)
                    if key == "delete" {
                        Image(systemName: "delete.left")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(Color.white)
                    } else {
                        Text(key)
                            .font(.title.weight(.semibold))
                            .foregroundStyle(Color.white)
                    }
                }
                .frame(width: 76, height: 76)
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityLabel(key == "delete" ? "Delete" : key)
        }
    }

    private func tap(_ key: String) {
        if key == "delete" {
            if !digits.isEmpty {
                digits.removeLast()
            }
            return
        }
        guard digits.count < 4 else { return }
        digits.append(key)
        if digits.count == 4 {
            submit()
        }
    }

    private func submit() {
        if digits == pin {
            onSuccess()
            dismiss()
        } else {
            invalidCount += 1
            digits = ""
            message = "Incorrect PIN"
        }
    }
}

private struct ShakeEffect: GeometryEffect {
    var animatableData: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        let translation = 10 * sin(animatableData * .pi * 2)
        return ProjectionTransform(CGAffineTransform(translationX: translation, y: 0))
    }
}
