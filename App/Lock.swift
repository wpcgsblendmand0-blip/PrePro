import SwiftUI
import LocalAuthentication

private struct PINPad: View {
    @Binding var value: String
    let length: Int?
    var biometric: (() -> Void)?
    var submit: () -> Void
    @Environment(\.studioInk) var ink
    var body: some View {
        VStack(spacing:17) {
            if let length {
                HStack(spacing:17) {
                    ForEach(0..<length,id:\.self) { i in
                        Circle().fill(i < value.count ? ink : Color.secondary.opacity(0.18)).frame(width:17,height:17)
                    }
                }.frame(height:42).accessibilityElement().accessibilityLabel("\(value.count) of \(length) digits entered")
            } else {
                SecureField("Existing password",text:$value).keyboardType(.numberPad).padding(16).crystal()
            }
            GlassEffectContainer(spacing:6) {
                VStack(spacing:12) {
                    ForEach(0..<4,id:\.self) { row in
                        HStack(spacing:15) {
                            ForEach(0..<3,id:\.self) { column in
                                let key = row*3+column+1
                                if key == 10 {
                                    if let biometric {
                                        Button(action:biometric) { Image(systemName:"faceid").font(.title).frame(width:75,height:62) }
                                            .buttonStyle(.glass).buttonBorderShape(.capsule).accessibilityLabel("Use Face ID")
                                    } else { Color.clear.frame(width:75,height:62).accessibilityHidden(true) }
                                } else if key == 12 {
                                    Button { if !value.isEmpty { value.removeLast() } } label: {
                                        Image(systemName:"delete.left").font(.title2).frame(width:75,height:62)
                                    }.buttonStyle(.glass).buttonBorderShape(.capsule).accessibilityLabel("Delete digit")
                                } else {
                                    let digit = String(key == 11 ? 0 : key)
                                    Button {
                                        guard value.count < (length ?? 128) else { return }
                                        value += digit
                                        if let length, value.count == length { submit() }
                                    } label: {
                                        Text(digit).font(.system(size:29,weight:.medium,design:.rounded))
                                            .frame(width:75,height:62).contentShape(Capsule())
                                    }.buttonStyle(.plain).glassEffect(.regular.interactive(),in:Capsule())
                                        .accessibilityLabel(digit).accessibilityIdentifier("digit"+digit)
                                }
                            }
                        }
                    }
                }
            }.sensoryFeedback(.selection,trigger:value.count)
            if length == nil { Button("Continue",action:submit).buttonStyle(.glassProminent).disabled(value.isEmpty) }
        }.frame(maxWidth:.infinity)
    }
}
struct LockView: View {
    @Environment(Store.self) var store
    @State private var code = ""
    @State private var message = ""
    @State private var busy = false
    var body: some View {
        ScrollView {
            VStack(spacing:18) {
                Image("Preview0").resizable().frame(width:82,height:82).clipShape(.rect(cornerRadius:20))
                Text("Unlock PrePro").font(.largeTitle.bold())
                Text(message.isEmpty ? "Enter your app password" : message).foregroundStyle(.secondary).multilineTextAlignment(.center)
                PINPad(value:$code,length:store.credential?.length,biometric:store.credential?.face == true ? { attempt(true) } : nil) { attempt(false) }
            }.padding(.top,50).padding(.horizontal,14).disabled(busy)
        }.background(CanvasLight())
    }
    func attempt(_ biometric: Bool) {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false; code = "" }
            do {
                if biometric {
                    guard store.credential?.face == true else { return }
                    let context = LAContext()
                    guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,error:nil),context.biometryType == .faceID else { throw Issue("Face ID unavailable. Enter your password.") }
                    guard try await context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,localizedReason:"Unlock PrePro") else { return }
                } else { try await store.authenticate(code) }
                store.unlock()
            } catch { message = error.localizedDescription }
        }
    }
}
struct SecuritySettings: View {
    @Environment(Store.self) var store
    enum Action: String, Identifiable {
        case change, remove
        var id: String { rawValue }
    }
    @State private var action: Action?
    var body: some View {
        PanelPage(title:"App lock") {
            if store.protected {
                Label(store.credential?.face == true ? "Password and Face ID" : "Password enabled",systemImage:"lock.shield.fill")
                    .font(.headline).padding(20).frame(maxWidth:.infinity,alignment:.leading).crystal(.teal)
                Stepper("Lock after \(store.prefs.timeout) idle minutes",value:store.binding(\.timeout),in:1...60)
                    .padding(18).crystal()
                Text("PrePro locks when you leave the app.").foregroundStyle(.secondary)
                Button("Lock now",systemImage:"lock.fill") { store.lock() }.buttonStyle(.glassProminent)
                Button("Change password and Face ID") { action = .change }.buttonStyle(.glass)
                Button("Disable password",role:.destructive) { action = .remove }.buttonStyle(.glass)
            } else {
                Button("Set up password",systemImage:"lock.shield") { action = .change }.buttonStyle(.glassProminent).controlSize(.large)
            }
        }.sheet(item:$action) { choice in PINSetup(removing:choice == .remove) }
    }
}
struct PINSetup: View {
    enum Step { case check,options,enter,repeatCode,confirmRemoval }
    @Environment(Store.self) var store
    @Environment(\.dismiss) var dismiss
    var removing: Bool
    @State private var step = Step.check
    @State private var length = 6
    @State private var face = false
    @State private var value = ""
    @State private var first = ""
    @State private var errorText = ""
    @State private var busy = false
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing:20) {
                    Image(systemName:"lock.shield.fill").font(.system(size:48)).foregroundStyle(.tint)
                    if step == .options {
                        Text("Set up password").font(.title.bold())
                        Picker("Digits",selection:$length) { Text("4 digits").tag(4); Text("6 digits").tag(6) }
                            .pickerStyle(.segmented).padding(10).crystal()
                        Toggle("Allow Face ID",isOn:$face).padding(18).crystal()
                        Text("Your password protects this app’s interface. Six digits are stronger. There’s no password reset. Keep an encrypted backup and its passphrase separately.").foregroundStyle(.secondary)
                        Button("Continue") { configure() }.buttonStyle(.glassProminent).controlSize(.large)
                    } else if step == .confirmRemoval {
                        Text("Remove password protection?").font(.title2.bold())
                        Button("Disable lock",role:.destructive) { update() }.buttonStyle(.glassProminent).controlSize(.large).accessibilityIdentifier("confirmDisable")
                    } else {
                        Text(step == .check ? (removing ? "Enter password to disable lock" : "Enter current password") : step == .enter ? "Enter \(length) digits" : "Enter again").font(.title2.bold())
                        PINPad(value:$value,length:step == .check ? store.credential?.length : length) { submit() }
                    }
                    if !errorText.isEmpty { Text(errorText).foregroundStyle(.red).multilineTextAlignment(.center) }
                    if busy { ProgressView() }
                }.padding(20).disabled(busy)
            }.background(CanvasLight())
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button("Cancel") { dismiss() }.disabled(busy) } }
        }.navigationBarBackButtonHidden(true).toolbar(.hidden,for:.tabBar)
        .onAppear { step = store.protected ? .check : .options; face = store.credential?.face == true }
    }
    func configure() {
        if face {
            let context = LAContext()
            guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,error:nil),context.biometryType == .faceID else {
                errorText = "Set up Face ID in iPhone Settings or turn off this option."; return
            }
            busy = true
            Task {
                defer { busy = false }
                do {
                    let ok = try await context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,localizedReason:"Enable Face ID for PrePro")
                    guard ok else { return }
                    step = .enter; errorText = ""
                } catch { errorText = error.localizedDescription }
            }
            return
        }
        step = .enter; errorText = ""
    }
    func submit() {
        guard !busy else { return }
        let current = value
        value = ""; errorText = ""
        switch step {
        case .check:
            busy = true
            Task {
                defer { busy = false }
                do { try await store.authenticate(current); step = removing ? .confirmRemoval : .options }
                catch { errorText = error.localizedDescription }
            }
        case .enter: first = current; step = .repeatCode
        case .repeatCode:
            guard first == current else { first = ""; step = .enter; errorText = "Passwords didn’t match. Start again."; return }
            update()
        default: break
        }
    }
    func update() {
        busy = true
        Task {
            defer { busy = false }
            do { try await store.setLock(removing ? nil : first,face:face); first = ""; dismiss() }
            catch { errorText = error.localizedDescription }
        }
    }
}
