import SwiftUI

struct SettingsView: View {
    @Binding var isUnlocked: Bool
    @AppStorage(PinStore.key) private var storedPIN = PinStore.defaultPIN
    @Environment(\.dismiss) private var dismiss

    @State private var current = ""
    @State private var newPIN = ""
    @State private var confirm = ""
    @State private var message = ""

    private var activePIN: String {
        storedPIN.count == 4 && storedPIN.allSatisfy(\.isNumber) ? storedPIN : PinStore.defaultPIN
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("Current PIN", text: $current)
                        .keyboardType(.numberPad)
                    SecureField("New PIN", text: $newPIN)
                        .keyboardType(.numberPad)
                    SecureField("Confirm PIN", text: $confirm)
                        .keyboardType(.numberPad)
                } header: {
                    Text("Change PIN")
                } footer: {
                    Text("PIN is 4 digits. The original default is 1234.")
                }

                if !message.isEmpty {
                    Section {
                        Text(message)
                            .foregroundStyle(message == "PIN updated" ? HorizonColor.emerald : HorizonColor.yellow)
                    }
                }

                Section {
                    Button("Save PIN") {
                        save()
                    }
                    .foregroundStyle(HorizonColor.yellow)

                    Button("Lock Horizon Chat") {
                        isUnlocked = false
                        dismiss()
                    }
                    .foregroundStyle(Color.white)
                }
            }
            .scrollContentBackground(.hidden)
            .background(HorizonColor.navy)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(HorizonColor.yellow)
                }
            }
            .onChange(of: current) { _, value in
                current = Self.digits(value)
            }
            .onChange(of: newPIN) { _, value in
                newPIN = Self.digits(value)
            }
            .onChange(of: confirm) { _, value in
                confirm = Self.digits(value)
            }
        }
        .tint(HorizonColor.yellow)
    }

    private func save() {
        guard current == activePIN else {
            message = "Current PIN is incorrect"
            return
        }
        guard newPIN.count == 4 else {
            message = "New PIN must be 4 digits"
            return
        }
        guard newPIN == confirm else {
            message = "New PIN does not match"
            return
        }
        storedPIN = newPIN
        current = ""
        newPIN = ""
        confirm = ""
        message = "PIN updated"
    }

    private static func digits(_ value: String) -> String {
        String(value.filter(\.isNumber).prefix(4))
    }
}
