import SwiftUI

/// A number of minutes to type, or to change with the arrows. Each allowed number applies while it is typed.
struct MinutesField: View {
    let title: String
    let range: ClosedRange<Int>
    @Binding var minutes: Int

    @Environment(\.theme) private var theme
    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 4) {
            Text(title)
                .foregroundStyle(theme.palette.inkMuted.color)
                // Otherwise the row wraps the label before it narrows the gap beside it.
                .fixedSize()
                .accessibilityHidden(true)
            TextField("\(title) minutes", text: $text, prompt: Text(""))
                .labelsHidden()
                .textFieldStyle(.plain)
                .multilineTextAlignment(.center)
                .monospacedDigit()
                .foregroundStyle(theme.palette.ink.color)
                .focused($isFocused)
                .frame(width: 32, height: 24)
                .background(theme.palette.input.color, in: .rect(cornerRadius: 6))
                .overlay {
                    RoundedRectangle(cornerRadius: 6).strokeBorder((isFocused ? theme.tint : theme.border).color)
                }
                .onSubmit { isFocused = false }
            Stepper("\(title) minutes", value: $minutes, in: range)
                .labelsHidden()
                .controlSize(.small)
        }
        .help("\(range.lowerBound) to \(range.upperBound) minutes")
        .onAppear { text = String(minutes) }
        .onChange(of: text) {
            if let typed = Int(text), range.contains(typed) { minutes = typed }
        }
        // From the arrows or a preset.
        .onChange(of: minutes) {
            if Int(text) != minutes { text = String(minutes) }
        }
        // Whatever isn't an allowed number gives way to the last one that was.
        .onChange(of: isFocused) {
            if !isFocused { text = String(minutes) }
        }
    }
}
