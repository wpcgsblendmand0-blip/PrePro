import SwiftUI

struct Theme {
    var name: String
    var accent: Color
    var mode: ColorScheme?
    init(_ name: String,_ color: Color,_ mode: ColorScheme? = nil) {
        self.name = name; accent = color; self.mode = mode
    }
    static let all = [
        Theme("System",.blue), Theme("Pure Light",.indigo,.light), Theme("OLED Black",.white,.dark),
        Theme("Midnight",.cyan,.dark),Theme("Graphite",.gray,.dark),Theme("Silver",.gray,.light),
        Theme("Sapphire",.blue,.dark),Theme("Emerald",.mint,.dark),Theme("Amethyst",.purple),
        Theme("Crimson",.red),Theme("Amber",.orange,.dark),Theme("Arctic",.teal,.light),Theme("Rose",.pink),
        Theme("Titanium",Color(red:0.78,green:0.69,blue:0.56),.dark),Theme("Monochrome",.primary)
    ]
}
struct Appearance: View {
    @Environment(Store.self) var store
    @State private var icon = UIApplication.shared.alternateIconName
    var body: some View {
        List {
            Section("Theme") {
                ForEach(Theme.all.indices,id:\.self) { i in
                    let theme = Theme.all[i]
                    Button { store.change { $0.settings.theme = i } } label: {
                        HStack {
                            Circle().fill(theme.accent).frame(width:22,height:22).overlay(Circle().stroke(.secondary,lineWidth:1))
                            Text(theme.name).foregroundStyle(.primary)
                            Spacer()
                            if store.prefs.theme == i { Image(systemName:"checkmark").accessibilityLabel("Selected") }
                        }
                    }
                }
            }
            Section("App icons · select the first to reset") {
                if UIApplication.shared.supportsAlternateIcons {
                    LazyVGrid(columns:[GridItem(.adaptive(minimum:62))]) {
                        ForEach(0..<16,id:\.self) { i in
                            let name: String? = i == 0 ? nil : "Mark\(i)"
                            Button {
                                UIApplication.shared.setAlternateIconName(name) { error in
                                    Task { @MainActor in
                                        if let error { store.error = error.localizedDescription }
                                        icon = UIApplication.shared.alternateIconName
                                    }
                                }
                            } label: {
                                Image("Preview\(i)").resizable().aspectRatio(contentMode:.fit).clipShape(.rect(cornerRadius:15))
                                    .overlay(alignment:.bottomTrailing) { if name == icon { Image(systemName:"checkmark.circle.fill").foregroundStyle(.green,.white) } }
                            }.buttonStyle(.plain).accessibilityLabel(name ?? "Default icon")
                        }
                    }
                } else { Text("Alternate icons unavailable on this device.") }
            }
        }.navigationTitle("Appearance")
    }
}
