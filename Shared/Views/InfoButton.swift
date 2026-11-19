import SwiftUI
import UpomoCore

/// A small ⓘ that toggles an explanation in a popover. Click again, or anywhere else, to close.
struct InfoButton: View {
    let title: String
    let text: String
    @State private var isShown = false
    @Environment(\.themeColors) private var theme

    var body: some View {
        Button {
            isShown.toggle()
        } label: {
            Image(systemName: isShown ? "info.circle.fill" : "info.circle")
                .foregroundStyle(isShown ? theme?.accent ?? .accentColor : .secondary)
                .imageScale(.medium)
        }
        .buttonStyle(.borderless)
        .tabFocusable()
        .help("What’s this?")
        .accessibilityLabel("About \(title)")
        .popover(isPresented: $isShown) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.headline)
                Text(text)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(width: 280, alignment: .leading)
            #if os(iOS)
            .presentationCompactAdaptation(.popover) // a small bubble on iPhone too, not a full sheet
            #endif
        }
    }
}
