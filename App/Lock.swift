import SwiftUI
import LocalAuthentication

struct LockView: View {
    @Environment(Store.self) var store
    @State private var code = ""
    @State private var busy = false
    @State private var message = ""
    var body: some View {
        VStack(spacing:20) {
            Image(systemName:"lock.fill").font(.largeTitle)
            Text("PrePro").font(.largeTitle.bold())
            SecureField("Passcode",text:$code).keyboardType(.numberPad).textFieldStyle(.roundedBorder)
            Button("Unlock") { attempt(false) }.buttonStyle(.glassProminent).disabled(code.isEmpty)
            if store.credential?.face == true {
                Button("Use Face ID",systemImage:"faceid") { attempt(true) }.buttonStyle(.glass)
            }
            if !message.isEmpty { Text(message).foregroundStyle(.red) }
        }.disabled(busy).padding(30).glassEffect(in:.rect(cornerRadius:30)).padding()
    }
    func attempt(_ biometric: Bool) {
        busy = true
        Task {
            defer { busy = false; code = "" }
            do {
                if biometric {
                    let context = LAContext()
                    guard try await context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,localizedReason:"Open PrePro") else { return }
                } else { try await store.authenticate(code) }
                store.unlock()
            } catch { message = error.localizedDescription }
        }
    }
}
struct SecuritySettings: View {
    @Environment(Store.self) var store
    @State private var old = ""
    @State private var pin = ""
    @State private var again = ""
    @State private var message = ""
    @State private var face = false
    @State private var busy = false
    @State private var confirm = false
    var body: some View {
        Form {
            Section("App lock") {
                Text("This lock protects the interface. There is no passcode reset. Keep a separate backup. Losing your code may require erasing local data. Device encryption depends on iOS and your device passcode.")
                if store.protected { SecureField("Current passcode",text:$old) }
                SecureField("New PIN · 6 or more digits",text:$pin)
                SecureField("Repeat PIN",text:$again)
                Toggle("Allow Face ID",isOn:$face)
                Button(store.protected ? "Change lock" : "Enable lock") { update(false) }
                if store.protected {
                    Button("Disable lock",role:.destructive) { confirm = true }
                    Button("Lock now") { store.lock() }
                }
                if !message.isEmpty { Text(message) }
            }.keyboardType(.numberPad)
            Stepper("Lock after \(store.prefs.timeout) idle minutes",value:store.binding(\.timeout),in:1...60)
            Text("PrePro also locks on backgrounding.")
        }.navigationTitle("Security").disabled(busy)
        .onAppear { face = store.credential?.face ?? false }
        .confirmationDialog("Disable app lock?",isPresented:$confirm) {
            Button("Disable",role:.destructive) { update(true) }
        }
    }
    func update(_ remove: Bool) {
        busy = true
        Task {
            defer { busy = false; old = ""; pin = ""; again = "" }
            do {
                try await store.authenticate(old)
                if !remove {
                    guard pin == again && pin.allSatisfy(\.isNumber) else { throw Issue("Enter matching numeric codes.") }
                    if face {
                        let context = LAContext()
                        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,error:nil), context.biometryType == .faceID else { throw Issue("Face ID unavailable.") }
                    }
                }
                try await store.setLock(remove ? nil : pin,face:face)
                message = "Security updated."
            } catch { message = error.localizedDescription }
        }
    }
}
