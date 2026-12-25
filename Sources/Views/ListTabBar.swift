import SwiftUI

/// A scrollable strip of list tabs, led by All.
struct ListTabBar: View {
    let lists: [ReminderList]
    @Binding var selection: ReminderList.ID?

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 2) {
                tab("All", id: nil)
                ForEach(lists) { list in
                    tab(list.name, id: list.id)
                }
            }
            .padding(3)
        }
        .scrollIndicators(.hidden)
        .background(ArtNouveauTheme.surfaceTrack.color, in: .rect(cornerRadius: 9))
    }

    private func tab(_ name: String, id: ReminderList.ID?) -> some View {
        let isSelected = selection == id
        return Button {
            selection = id
        } label: {
            Text(name)
                .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                .foregroundStyle((isSelected ? ArtNouveauTheme.textPrimary : ArtNouveauTheme.textSecondary).color)
                .frame(minWidth: 52)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    isSelected ? ArtNouveauTheme.surfaceElevated.color : .clear,
                    in: .rect(cornerRadius: 7)
                )
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
