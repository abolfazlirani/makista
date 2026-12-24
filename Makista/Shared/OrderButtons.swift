import SwiftUI

/// Two small arrows that move a row of a list up or down.
struct OrderButtons: View {
    let index: Int, count: Int
    let move: (Int) -> Void
    var body: some View {
        HStack(spacing: 2) {
            Button { move(index - 1) } label: { Image(systemName: "chevron.up") }.disabled(index == 0).accessibilityLabel(t("Move up", "بالا بردن"))
            Button { move(index + 1) } label: { Image(systemName: "chevron.down") }.disabled(index >= count - 1).accessibilityLabel(t("Move down", "پایین بردن"))
        }
        .buttonStyle(.borderless)
    }
}
