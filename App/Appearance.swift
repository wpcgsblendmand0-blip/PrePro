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
    var body: some View {
        PanelPage(title:"Appearance") {
            VStack(alignment:.leading,spacing:14) {
                Text("Preview").font(.title.bold()).foregroundStyle(.tint)
                Text("Your production workspace").font(.body)
                ProgressView(value:0.7).accessibilityLabel("Sample color")
            }.padding(20).crystal()
            GroupTitle("Text size")
            Picker("Text size",selection:Binding(get:{ store.prefs.textScale ?? 1 },set:{ x in store.change { $0.settings.textScale = x } })) {
                Text("iOS").tag(0); Text("Large").tag(1); Text("XL").tag(2); Text("XXL").tag(3)
            }.pickerStyle(.segmented).padding(10).crystal()
            Text("Larger accessibility sizes from iPhone Settings take priority.").font(.subheadline).foregroundStyle(.secondary)
            Picker("Typeface",selection:Binding(get:{ store.prefs.fontStyle ?? 0 },set:{ x in store.change { $0.settings.fontStyle = x } })) {
                Text("System").tag(0); Text("Rounded").tag(1); Text("Serif").tag(2)
            }.pickerStyle(.segmented).padding(10).crystal()
            Toggle("Emphasize text",isOn:store.binding(\.bold)).accessibilityIdentifier("boldText").padding(18).crystal()
            Toggle("Reduce motion",isOn:store.binding(\.reduceMotion)).padding(18).crystal()
            GroupTitle("Color theme")
            ForEach(Theme.all.indices,id:\.self) { i in
                let theme = Theme.all[i]
                Button { store.change { $0.settings.theme = i } } label: {
                    HStack(spacing:16) {
                        Circle().fill(theme.accent.gradient).frame(width:32,height:32).overlay(Circle().stroke(.secondary.opacity(0.4)))
                        Text(theme.name).font(.headline)
                        Spacer()
                        if store.prefs.theme == i { Image(systemName:"checkmark.circle.fill").foregroundStyle(.tint).accessibilityLabel("Selected") }
                    }.padding(17).crystal(theme.accent,press:true,radius:22)
                }.buttonStyle(.plain)
            }
        }
    }
}
struct IconGallery: View {
    @Environment(Store.self) var store
    @State private var icon = UIApplication.shared.alternateIconName
    let names = ["Premiere","Slate","Focus","Frame","Volume","Checklist","Motion","Mixer","Voice","Time","Layers","Scene","Pencil","Cut","Folder","Mono"]
    var body: some View {
        PanelPage(title:"App icon") {
            if UIApplication.shared.supportsAlternateIcons {
                LazyVGrid(columns:[GridItem(.adaptive(minimum:100),spacing:12)],spacing:14) {
                    ForEach(0..<16,id:\.self) { i in
                        let name: String? = i == 0 ? nil : "Mark\(i)"
                        Button {
                            guard icon != name else { return }
                            UIApplication.shared.setAlternateIconName(name) { error in
                                Task { @MainActor in
                                    if let error { store.error = error.localizedDescription }
                                    icon = UIApplication.shared.alternateIconName
                                }
                            }
                        } label: {
                            VStack {
                                Image("Preview\(i)").resizable().aspectRatio(contentMode:.fit).clipShape(.rect(cornerRadius:17))
                                    .overlay(alignment:.bottomTrailing) {
                                        if name == icon { Image(systemName:"checkmark.circle.fill").foregroundStyle(.green,.white) }
                                    }
                                Text(i == 0 ? "Default" : names[i]).font(.subheadline).minimumScaleFactor(0.8)
                            }.padding(13).crystal(press:true)
                        }.buttonStyle(.plain).accessibilityLabel(i == 0 ? "Default icon" : names[i])
                            .accessibilityAddTraits(name == icon ? .isSelected : [])
                    }
                }
            } else { Text("Icon changes are unavailable on this device.") }
        }
    }
}
