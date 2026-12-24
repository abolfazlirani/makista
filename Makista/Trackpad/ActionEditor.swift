import MakistaKit
import PadKit
import SwiftUI
import UniformTypeIdentifiers

/// Picks what a button, a shape or a slider step does, with the detail that action needs.
struct ActionEditor: View {
    let title: String
    @Binding var action: PadAction
    @State private var choosingFile = false
    @State private var shortcuts: [String] = []

    var body: some View {
        Picker(title, selection: Binding(get: { action.kind }, set: { if $0 != action.kind { action = PadAction($0) } })) {
            Text(ActionKind.none.title).tag(ActionKind.none)
            ForEach(ActionKind.Group.allCases, id: \.self) { group in
                Section(group.title) {
                    ForEach(ActionKind.allCases.filter { $0.group == group }, id: \.self) { kind in
                        Label(kind.title, systemImage: kind.symbol).tag(kind)
                    }
                }
            }
        }

        switch action.kind {
        case .shortcut:
            LabeledContent(t("Keys", "کلیدها")) { KeyRecorder(combo: $action.combo) }
        case .open:
            LabeledContent(t("Item", "مورد")) {
                HStack {
                    if !action.value.isEmpty { Text(action.label).foregroundStyle(.secondary).lineLimit(1) }
                    Button(t("Choose…", "انتخاب…")) { choosingFile = true }
                }
            }
            .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.item, .folder, .application]) { result in
                if case .success(let url) = result { action.value = url.path(percentEncoded: false) }
            }
        case .link:
            TextField(t("Link", "لینک"), text: $action.value, prompt: Text(verbatim: "https://"))
        case .typeText:
            TextField(t("Text", "متن"), text: $action.value, axis: .vertical).lineLimit(1...4)
        case .runShortcut:
            Picker(t("Shortcut", "Shortcut"), selection: $action.value) {
                Text(t("Choose one", "یکی را انتخاب کنید")).tag("")
                ForEach(shortcuts.contains(action.value) || action.value.isEmpty ? shortcuts : shortcuts + [action.value], id: \.self) {
                    Text($0).tag($0)
                }
            }
            .task { shortcuts = await ActionRunner.shortcutNames() }
        default:
            EmptyView()
        }
    }
}
