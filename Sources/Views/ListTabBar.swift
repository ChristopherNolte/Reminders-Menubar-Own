import SwiftUI

/// A scrollable strip of list tabs, led by All.
struct ListTabBar: View {
    let model: RemindersViewModel
    @Environment(\.theme) private var theme

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 2) {
                // Not selected while a category narrows the list, because All means everything.
                tab("All", isSelected: model.isShowingEverything) { model.showEverything() }
                ForEach(model.lists) { list in
                    tab(list.name, isSelected: model.selectedListID == list.id) {
                        model.selectedListID = list.id
                    }
                }
            }
            .padding(3)
        }
        .scrollIndicators(.hidden)
        .background(theme.palette.track.color, in: .rect(cornerRadius: 9))
    }

    private func tab(_ name: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(name)
                .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                .foregroundStyle((isSelected ? theme.palette.ink : theme.palette.inkMuted).color)
                .frame(minWidth: 48)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background {
                    if isSelected { selection }
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var selection: some View {
        RoundedRectangle(cornerRadius: 7)
            .fill(theme.palette.raised.color)
            .shadow(color: .black.opacity(theme.style == .clear ? 0.18 : 0.06), radius: 1.5, y: 1)
            .overlay {
                if theme.style != .clear {
                    RoundedRectangle(cornerRadius: 7).strokeBorder(theme.border.color)
                }
            }
            .overlay(alignment: .topLeading) {
                if let ornament = theme.ornament {
                    Ornament.tabLeaf(ornament).frame(width: 14, height: 11).offset(x: -1, y: -2)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if let ornament = theme.ornament {
                    Ornament.tabLeaf(ornament).frame(width: 14, height: 11)
                        .rotationEffect(.degrees(180)).offset(x: 1, y: 2)
                }
            }
    }
}
