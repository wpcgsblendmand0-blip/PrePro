import SwiftUI

extension EnvironmentValues {
    @Entry var studioInk: Color = .blue
}
extension Preferences {
    var typeface: Font.Design {
        switch fontStyle { case 1: return .rounded; case 2: return .serif; default: return .default }
    }
    var minimumSize: DynamicTypeSize {
        switch textScale { case 0: return .large; case 2: return .xxLarge; case 3: return .xxxLarge; default: return .xLarge }
    }
}
struct CanvasLight: View {
    @Environment(\.studioInk) var ink
    @Environment(\.colorScheme) var appearance
    @Environment(\.accessibilityReduceTransparency) var opaque
    var body: some View {
        let dark = appearance == .dark
        ZStack {
            Color(uiColor:.systemGroupedBackground)
            if !opaque {
                LinearGradient(colors:[ink.opacity(dark ? 0.25 : 0.17),.clear,ink.opacity(0.07)],startPoint:.topLeading,endPoint:.bottomTrailing)
                RadialGradient(colors:[Color.cyan.opacity(dark ? 0.22 : 0.19),.clear],center:UnitPoint(x:0.98,y:0.32),startRadius:12,endRadius:310)
                RadialGradient(colors:[Color.indigo.opacity(dark ? 0.19 : 0.13),.clear],center:UnitPoint(x:0.05,y:0.86),startRadius:4,endRadius:270)
            }
        }.ignoresSafeArea().allowsHitTesting(false)
    }
}
private struct Surface: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) var opaque
    @Environment(\.studioInk) var ink
    var color: Color?
    var interactive: Bool
    var radius: CGFloat
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius:radius,style:.continuous)
        let tint = (color ?? ink).opacity(color == nil ? 0.045 : 0.11)
        if opaque {
            content.background(Color(uiColor:.secondarySystemGroupedBackground),in:shape)
        } else if interactive {
            content.contentShape(shape).background {
                Color.clear.glassEffect(.regular.tint(tint).interactive(),in:shape).allowsHitTesting(false)
            }
        } else {
            content.background {
                Color.clear.glassEffect(.regular.tint(tint),in:shape).allowsHitTesting(false)
            }
        }
    }
}
extension View {
    func crystal(_ color:Color? = nil,press:Bool = false,radius:CGFloat = 26) -> some View {
        modifier(Surface(color:color,interactive:press,radius:radius))
    }
    func litPage() -> some View { scrollContentBackground(.hidden).background(CanvasLight()) }
    func glassRow(_ color:Color? = nil) -> some View {
        listRowSeparator(.hidden).listRowBackground(Color.clear.crystal(color,radius:20).padding(.vertical,3).allowsHitTesting(false))
            .listRowInsets(EdgeInsets(top:16,leading:17,bottom:16,trailing:17))
    }
}
struct Mark: View {
    var name: String
    var color: Color
    var body: some View {
        Image(systemName:name).font(.system(size:20,weight:.semibold))
            .foregroundStyle(.white).frame(width:44,height:44)
            .background(color.gradient,in:RoundedRectangle(cornerRadius:15,style:.continuous))
            .shadow(color:color.opacity(0.18),radius:6,y:4).accessibilityHidden(true)
    }
}
struct Portal<Destination: View>: View {
    let title: String
    let icon: String
    let color: Color
    let detail: String
    let destination: () -> Destination
    init(_ title:String,_ icon:String,_ color:Color,_ detail:String = "",@ViewBuilder destination:@escaping () -> Destination) {
        self.title = title; self.icon = icon; self.color = color; self.detail = detail; self.destination = destination
    }
    var body: some View {
        NavigationLink(destination:destination) {
            HStack(spacing:15) {
                Mark(name:icon,color:color)
                VStack(alignment:.leading,spacing:3) {
                    Text(title).font(.headline).foregroundStyle(.primary)
                    if !detail.isEmpty { Text(detail).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true) }
                }
                Spacer(minLength:4)
                Image(systemName:"chevron.forward").font(.footnote.bold()).foregroundStyle(.secondary)
            }.frame(maxWidth:.infinity,alignment:.leading).padding(10).contentShape(Rectangle())
        }.buttonStyle(.glass).buttonBorderShape(.roundedRectangle(radius:23)).tint(color.opacity(0.14))
            .foregroundStyle(.primary).accessibilityLabel(title)
    }
}
struct PanelPage<BodyContent: View>: View {
    let title: String
    @ViewBuilder var content: () -> BodyContent
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:14,content:content).padding(.horizontal,18).padding(.vertical,12)
        }.background(CanvasLight()).navigationTitle(title)
    }
}
struct GroupTitle: View {
    let text: String
    init(_ s:String) { text = s }
    var body: some View { Text(text).font(.title3.bold()).padding(.top,10).padding(.leading,5).accessibilityAddTraits(.isHeader) }
}
struct GlassChoices: View {
    let names: [String]
    @Binding var index: Int
    @Environment(\.studioInk) var ink
    var body: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal,showsIndicators:false) {
                HStack(spacing:8) {
                    ForEach(names.indices,id:\.self) { i in
                        Button {
                            index = i
                        } label: {
                            Text(names[i]).font(.subheadline.weight(.semibold)).fixedSize()
                                .padding(.horizontal,15).frame(minHeight:46)
                                .foregroundStyle(i == index ? Color(uiColor:.systemBackground) : .primary)
                                .background(i == index ? ink : Color.clear,in:Capsule())
                                .glassEffect(.regular.interactive(),in:Capsule())
                        }.buttonStyle(.plain).id(i).accessibilityAddTraits(index == i ? .isSelected : [])
                    }
                }.padding(.vertical,6)
            }.onChange(of:index) { _,i in withAnimation(.snappy) { reader.scrollTo(i,anchor:.center) } }
        }
    }
}
extension Kind {
    var hue: Color {
        switch self {
        case .task,.child,.milestone: return .teal
        case .script,.story,.version,.template: return .indigo
        case .render,.scene,.shot: return .purple
        case .note,.idea: return .orange
        case .voice,.character,.focus: return .pink
        case .location,.block: return .green
        default: return .blue
        }
    }
    var collection: String {
        switch self {
        case .story: return "Stories"
        case .task: return "Production checklist"
        case .voice: return "Voiceover"
        case .version: return "Version history"
        case .shot: return "Shot list"
        case .idea: return "Idea vault"
        default: return rawValue+"s"
        }
    }
}
