import SwiftUI

/// A strip of list tabs, led by All. It fills its width, scrolls when the tabs need more room,
/// and lets the user drag the lists into another order.
struct ListTabBar: View {
    let model: RemindersViewModel

    @Environment(\.theme) private var theme
    @State private var scroller = TabScroller()
    @State private var drag: TabDrag?
    /// Also resets when macOS cancels the drag, which `onEnded` would miss.
    @GestureState private var isDragging = false

    private static let viewport = "ListTabBar.viewport"

    var body: some View {
        GeometryReader { geometry in
            tabs(width: geometry.size.width)
        }
        .frame(height: TabStrip.height)
        .background(theme.palette.track.color, in: .rect(cornerRadius: 9))
        .onChange(of: isDragging) {
            if !isDragging { drag = nil }
        }
    }

    private func tabs(width: Double) -> some View {
        let strip = strip(width: width)
        return ScrollView(.horizontal) {
            // Placed by hand, so that the dragged tab can follow the pointer while the others slide.
            ZStack(alignment: .topLeading) {
                // Not selected while a category narrows the list, because All means everything.
                tab("All", width: strip.widths[0], isSelected: model.isShowingEverything) { model.showEverything() }
                    .offset(x: strip.minX(of: 0))
                ForEach(Array(model.lists.enumerated()), id: \.element.id) { index, list in
                    listTab(list, at: index, in: strip, barWidth: width)
                }
            }
            .padding(.vertical, TabStrip.inset)
            .frame(width: strip.contentWidth, alignment: .topLeading)
            .background { TabScrollerAnchor(scroller: scroller) }
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .coordinateSpace(.named(Self.viewport))
        .task(id: drag?.listID) {
            guard drag != nil else { return }
            await scrollAtEdges(barWidth: width)
        }
    }

    private func listTab(_ list: ReminderList, at index: Int, in strip: TabStrip, barWidth: Double) -> some View {
        let isDragged = drag?.listID == list.id
        let x = isDragged ? draggedMinX(at: index, in: strip) : strip.minX(of: index + 1)
        return tab(
            list.name, width: strip.widths[index + 1], isSelected: model.selectedListID == list.id, isLifted: isDragged
        ) {
            model.selectedListID = list.id
        }
        .help(list.name)
        .accessibilityAction(named: "Move Left") { model.moveList(list.id, to: index - 1) }
        .accessibilityAction(named: "Move Right") { model.moveList(list.id, to: index + 1) }
        .highPriorityGesture(reorder(list, barWidth: barWidth))
        .offset(x: x)
        .animation(isDragged ? nil : .snappy(duration: 0.2), value: x)
        .zIndex(isDragged ? 1 : 0)
    }

    private func tab(
        _ name: String, width: Double, isSelected: Bool, isLifted: Bool = false, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(name)
                .font(.system(size: TabStrip.fontSize, weight: isSelected ? .semibold : .regular))
                .foregroundStyle((isSelected || isLifted ? theme.palette.ink : theme.palette.inkMuted).color)
                .lineLimit(1)
                .padding(.horizontal, TabStrip.textPadding - 1)
                .frame(width: width, height: TabStrip.height - 2 * TabStrip.inset)
                .background {
                    if isSelected {
                        selection
                    } else if isLifted {
                        RoundedRectangle(cornerRadius: 7).fill(theme.palette.raised.color)
                    }
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: Dragging

    private func strip(width: Double) -> TabStrip {
        TabStrip(names: ["All"] + model.lists.map(\.name), width: width)
    }

    /// Starts after a few points, so that a click still selects the tab.
    private func reorder(_ list: ReminderList, barWidth: Double) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.viewport))
            .updating($isDragging) { _, isDragging, _ in isDragging = true }
            .onChanged { value in
                if drag?.listID != list.id {
                    guard let index = model.lists.firstIndex(of: list) else { return }
                    let tabX = strip(width: barWidth).minX(of: index + 1)
                    drag = TabDrag(
                        listID: list.id, grabX: value.startLocation.x + scroller.offset - tabX,
                        pointerX: value.location.x
                    )
                }
                drag?.pointerX = value.location.x
                moveDraggedTab(barWidth: barWidth)
            }
    }

    /// Where the pointer holds the dragged tab, kept between All and the end of the strip.
    private func draggedMinX(at index: Int, in strip: TabStrip) -> Double {
        guard let drag else { return strip.minX(of: index + 1) }
        let end = strip.contentWidth - TabStrip.inset - strip.widths[index + 1]
        return min(max(drag.pointerX + scroller.offset - drag.grabX, strip.minX(of: 1)), end)
    }

    private func moveDraggedTab(barWidth: Double) {
        guard let drag, let index = model.lists.firstIndex(where: { $0.id == drag.listID }) else { return }
        let strip = strip(width: barWidth)
        let target = strip.destination(of: index + 1, draggedTo: draggedMinX(at: index, in: strip))
        model.moveList(drag.listID, to: target - 1)
    }

    /// Scrolls while a tab is held at either end, faster the further out the pointer is.
    private func scrollAtEdges(barWidth: Double) async {
        let zone = 28.0
        while !Task.isCancelled, let pointerX = drag?.pointerX {
            let overshoot = pointerX < zone ? pointerX - zone : max(pointerX - (barWidth - zone), 0)
            if overshoot != 0 {
                scroller.scroll(by: min(max(overshoot / 4, -8), 8))
                moveDraggedTab(barWidth: barWidth)
            }
            try? await Task.sleep(for: .milliseconds(16))
        }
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

private struct TabDrag {
    let listID: ReminderList.ID
    /// How far into the tab the pointer took hold.
    let grabX: Double
    /// In the visible part of the strip, so it holds while the strip scrolls underneath.
    var pointerX: Double
}

/// The measurements of the tab strip. Tab 0 is All.
struct TabStrip {
    static let height = 33.0
    static let inset = 3.0
    static let spacing = 2.0
    static let fontSize = 12.5
    static let textPadding = 9.0
    /// Longer names end in an ellipsis, and show in full in the tooltip.
    static let widestTab = 170.0

    let widths: [Double]

    init(names: [String], width: Double) {
        // Measured in the selected tab's weight, so that selecting a tab moves nothing.
        let font = NSFont.systemFont(ofSize: Self.fontSize, weight: .semibold)
        let needed = names.map { name in
            let text = (name as NSString).size(withAttributes: [.font: font]).width.rounded(.up)
            return min(max(text + 2 * Self.textPadding, 40), Self.widestTab)
        }
        let gaps = Self.spacing * Double(names.count - 1)
        widths = Self.fill(width - 2 * Self.inset - gaps, with: needed)
    }

    /// Makes the tabs equally wide, except those whose name needs more than an equal share.
    /// When the names don't fit, each tab keeps the width it needs and the strip scrolls.
    static func fill(_ width: Double, with needed: [Double]) -> [Double] {
        guard needed.reduce(0, +) < width else { return needed }
        var rest = width
        var sharing = needed.count
        for tab in needed.sorted(by: >) where tab > rest / Double(sharing) {
            rest -= tab
            sharing -= 1
        }
        let share = rest / Double(sharing)
        return needed.map { max($0, share) }
    }

    var contentWidth: Double { minX(of: widths.count) - Self.spacing + Self.inset }

    func minX(of index: Int) -> Double {
        widths[..<index].reduce(Self.inset) { $0 + $1 + Self.spacing }
    }

    /// The place a list's tab belongs in once its left edge is at `x`: it passes a neighbor
    /// when it covers half of it. All stays first.
    func destination(of index: Int, draggedTo x: Double) -> Int {
        var target = index
        var slot = minX(of: index)
        while target + 1 < widths.count, x > slot + Self.spacing + widths[target + 1] / 2 {
            target += 1
            slot += widths[target] + Self.spacing
        }
        while target > 1, x < slot - Self.spacing - widths[target - 1] / 2 {
            target -= 1
            slot -= widths[target] + Self.spacing
        }
        return target
    }
}

/// Reads and moves the scroll position. SwiftUI offers this only from macOS 15.
@MainActor
@Observable
final class TabScroller {
    fileprivate(set) var offset = 0.0
    @ObservationIgnored fileprivate weak var scrollView: NSScrollView?

    func scroll(by distance: Double) {
        guard let scrollView, let content = scrollView.documentView else { return }
        let clip = scrollView.contentView
        let end = max(content.frame.width - clip.bounds.width, 0)
        clip.scroll(to: CGPoint(x: min(max(clip.bounds.minX + distance, 0), end), y: clip.bounds.minY))
        scrollView.reflectScrolledClipView(clip)
    }
}

/// Sits inside the scroll view to find it.
private struct TabScrollerAnchor: NSViewRepresentable {
    let scroller: TabScroller

    func makeNSView(context: Context) -> AnchorView { AnchorView(scroller: scroller) }

    func updateNSView(_ view: AnchorView, context: Context) {}

    final class AnchorView: NSView {
        private let scroller: TabScroller

        init(scroller: TabScroller) {
            self.scroller = scroller
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("Not used") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            guard let scrollView = enclosingScrollView else { return }
            scroller.scrollView = scrollView
            scrollView.contentView.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(
                self, selector: #selector(didScroll), name: NSView.boundsDidChangeNotification,
                object: scrollView.contentView
            )
            didScroll()
        }

        @objc private func didScroll() {
            let offset = scroller.scrollView?.contentView.bounds.minX ?? 0
            if scroller.offset != offset { scroller.offset = offset }
        }
    }
}
