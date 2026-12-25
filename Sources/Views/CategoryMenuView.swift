import SwiftUI

/// The header. Clicking it switches between Today, All, Scheduled, Flagged and Completed.
struct CategoryMenuView: View {
    @Bindable var model: RemindersViewModel

    var body: some View {
        Menu {
            Picker("Category", selection: $model.category) {
                ForEach(ReminderCategory.allCases) { category in
                    Text("\(category.label) (\(model.count(for: category)))").tag(category)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            // New York, one of the plan's candidates, ships with macOS.
            Text(model.category.heading)
                .font(.system(size: 20, design: .serif))
                .tracking(20 * 0.14)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityLabel("Category: \(model.category.label)")
    }
}
