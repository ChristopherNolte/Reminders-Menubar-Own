import SwiftUI

/// A reminder being dragged, and where it would land. Nothing changes until it is dropped.
/// Positions are in the popover's own space, `ReminderDrag.space`.
@MainActor
@Observable
final class ReminderDrag {
    enum Target: Equatable {
        case place(ReminderPlace)
        case list(ReminderList.ID)
    }

    nonisolated static let space = "ReminderDrag.popover"

    private(set) var item: ReminderItem?
    private(set) var target: Target?
    private(set) var pointer = CGPoint.zero
    private(set) var isOverTabs = false

    @ObservationIgnored var listFrame = CGRect.zero
    @ObservationIgnored var tabBarFrame = CGRect.zero
    /// The part of each visible row that can be dragged, which leaves out open details.
    @ObservationIgnored var gripFrames: [ReminderItem.ID: CGRect] = [:]
    /// The visible rows, with their details.
    @ObservationIgnored var rowFrames: [ReminderItem.ID: CGRect] = [:]
    @ObservationIgnored var tabFrames: [ReminderList.ID: CGRect] = [:]

    /// Picks up the row at `start`, if there is one.
    func begin(at start: CGPoint, in model: RemindersViewModel) {
        guard listFrame.contains(start) else { return }
        item = model.visibleItems.first { gripFrames[$0.id]?.contains(start) == true }
    }

    func move(to pointer: CGPoint, in model: RemindersViewModel) {
        guard item != nil else { return }
        self.pointer = pointer
        updateTarget(in: model)
    }

    /// Also call when something scrolled under the pointer.
    func updateTarget(in model: RemindersViewModel) {
        let isOverTabs = tabBarFrame.insetBy(dx: 0, dy: -4).contains(pointer)
        if self.isOverTabs != isOverTabs { self.isOverTabs = isOverTabs }
        let target = findTarget(in: model)
        if self.target != target { self.target = target }
    }

    func end() {
        item = nil
        target = nil
        isOverTabs = false
    }

    private func findTarget(in model: RemindersViewModel) -> Target? {
        guard let item else { return nil }
        if isOverTabs {
            // Apple Reminders keeps a sub-reminder in the list of its parent.
            guard item.parentID == nil else { return nil }
            let list = model.lists.first { list in
                tabFrames[list.id].map { $0.minX <= pointer.x && pointer.x < $0.maxX } ?? false
            }
            return list.flatMap { $0.id == item.listID ? nil : .list($0.id) }
        }
        // A little room around the list, so that the ends are easy to reach.
        guard listFrame.insetBy(dx: -30, dy: -8).contains(pointer) else { return nil }
        let blocks = model.reorderBlocks(of: item.id).map { $0.map(\.id) }
        return Self.place(of: item.id, among: blocks, frames: rowFrames, y: pointer.y).map(Target.place)
    }

    /// Where a reminder lands when dropped at `y`: past every block whose middle it passed. A block is
    /// a row with its sub-reminders. Nil if it would stay where it is. Rows scrolled out of view have
    /// no frame.
    static func place(
        of id: ReminderItem.ID, among blocks: [[ReminderItem.ID]], frames: [ReminderItem.ID: CGRect], y: Double
    ) -> ReminderPlace? {
        guard let index = blocks.firstIndex(where: { $0.first == id }) else { return nil }
        let middles: [Double?] = blocks.map { block in
            let shown = block.compactMap { frames[$0] }
            guard let top = shown.map(\.minY).min(), let bottom = shown.map(\.maxY).max() else { return nil }
            return Double(top + bottom) / 2
        }
        guard let last = middles.lastIndex(where: { $0 != nil }) else { return nil }
        let gap = middles.firstIndex { middle in middle.map { y < $0 } ?? false } ?? last + 1
        if gap < index { return blocks[gap].first.map { .before($0) } }
        // The line shows under the last sub-reminder.
        if gap > index + 1 { return blocks[gap - 1].last.map { .after($0) } }
        return nil
    }
}

/// Follows the pointer while a reminder is dragged.
struct DraggedReminder: View {
    let drag: ReminderDrag

    @Environment(\.theme) private var theme
    private static let size = CGSize(width: 220, height: 34)

    var body: some View {
        if let item = drag.item {
            Text(item.title)
                .font(.system(size: 13))
                .lineLimit(1)
                .foregroundStyle(theme.palette.ink.color)
                .padding(.horizontal, 12)
                .frame(width: Self.size.width, height: Self.size.height, alignment: .leading)
                .background(theme.palette.canvas.color, in: .rect(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(theme.tint.color.opacity(0.5)) }
                .shadow(color: .black.opacity(0.22), radius: 6, y: 3)
                // Beside the pointer, so that it never covers the tab or the line it points at.
                .offset(
                    x: min(max(drag.pointer.x + 12, 8), PopoverRootView.size.width - Self.size.width - 8),
                    y: min(max(drag.pointer.y + 10, 8), PopoverRootView.size.height - Self.size.height - 8)
                )
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}
