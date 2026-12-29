import SwiftUI

struct SavedTabsView: View {
    @Environment(Store.self) private var store
    @State private var search = ""
    @State private var deleting: SavedTab?
    @State private var rename: SavedTab?
    @State private var newName = ""
    let open: (UUID) -> Void

    private var matches:[SavedTab] {
        store.db.workspace.saved.reversed().filter {
            search.isEmpty || $0.label.localizedCaseInsensitiveContains(search) || $0.url.localizedCaseInsensitiveContains(search)
        }
    }
    var body: some View {
        let workspace = store.db.workspace
        let full = workspace.panels.count >= store.prefs.panelLimit
        List {
            if workspace.saved.isEmpty {
                ContentUnavailableView("No saved tabs",systemImage:"bookmark",
                    description:Text("Choose Save tab on this iPhone when adding a browser, or use More → Save tab in AR."))
            } else if matches.isEmpty {
                ContentUnavailableView.search(text:search)
            } else {
                Section {
                    ForEach(matches) { tab in
                        let exists = workspace.panels.contains { $0.savedProfile == tab.id }
                        Button { open(tab.id) } label: {
                            HStack(spacing:14) {
                                Image(systemName:exists ? "rectangle.on.rectangle.fill" : "bookmark.fill")
                                VStack(alignment:.leading,spacing:4) {
                                    Text(tab.label).font(.headline).lineLimit(2)
                                    Text(exists ? "Select open window" : URL(string:tab.url)?.host ?? "Open in AR")
                                        .font(.subheadline).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName:"arrow.up.right")
                            }.frame(minHeight:52).contentShape(Rectangle())
                        }.disabled(full && !exists).accessibilityIdentifier("savedTab")
                        .swipeActions {
                            Button("Delete",role:.destructive) { deleting = tab }
                            Button("Rename") { newName = tab.label; rename = tab }.tint(.indigo)
                        }.glassRow(.indigo)
                    }
                } footer: {
                    Text(full ? "The room is full. Select an open window or close one first." :
                        "Close window keeps your saved tab and website data. Swipe left to rename or permanently delete.")
                }
            }
        }.litPage().navigationTitle("Saved tabs").searchable(text:$search,prompt:"Find a site")
        .confirmationDialog("Delete the saved tab and its website data?",isPresented:Binding(
            get:{ deleting != nil },set:{ if !$0 { deleting = nil } }),titleVisibility:.visible,presenting:deleting) { tab in
            Button("Delete saved tab",role:.destructive) {
                store.change { $0.workspace.deleteSaved(tab.id) }
            }
        }
        .alert("Rename tab",isPresented:Binding(get:{ rename != nil },set:{ if !$0 { rename = nil } }),presenting:rename) { tab in
            TextField("Name",text:$newName)
            Button("Save") {
                store.change { db in
                    if let i = db.workspace.saved.firstIndex(where:{ $0.id == tab.id }) {
                        db.workspace.savedTabs?[i].title = newName.trimmingCharacters(in:.whitespacesAndNewlines)
                    }
                }
            }
            Button("Cancel",role:.cancel) {}
        }
    }
}
