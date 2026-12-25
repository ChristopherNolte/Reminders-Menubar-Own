import SwiftUI

/// Adds a reminder on Return, with defaults from the active category and list.
struct QuickAddBar: View {
    let model: RemindersViewModel
    @State private var title = ""

    var body: some View {
        TextField("Add a reminder...", text: $title)
            .textFieldStyle(.plain)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(ArtNouveauTheme.surfaceElevated.color, in: .rect(cornerRadius: 9))
            .overlay {
                RoundedRectangle(cornerRadius: 9).strokeBorder(ArtNouveauTheme.accentGold.color)
            }
            .onSubmit(submit)
    }

    private func submit() {
        let submitted = title
        Task {
            // Keep the text if saving failed, or if more was typed meanwhile.
            if await model.add(title: submitted), title == submitted {
                title = ""
            }
        }
    }
}
