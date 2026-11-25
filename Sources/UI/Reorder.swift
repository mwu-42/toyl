import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// What can be dragged in toyl, as the text it's carried as.
/// - tasks `toyl:id,id` · an event `toyl-event:calendar|id` · a panel `toyl-panel:name`
/// - a list `toyl-list:id` · a group `toyl-group:id` · a filter `toyl-filter:id` · a place `toyl-place:key`
/// - a project `toyl-project:list|id` · a sublist item `toyl-sub:task|item`
enum Drag {
    static func kind(_ payload: String?) -> String {
        guard let payload else { return "text" }
        if payload.hasPrefix("toyl:") { return "tasks" }
        guard payload.hasPrefix("toyl-"), let colon = payload.firstIndex(of: ":") else { return "text" }
        return String(payload[payload.index(payload.startIndex, offsetBy: 5)..<colon])
    }

    /// What follows the kind ("toyl-list:abc" → "abc").
    static func value(_ payload: String) -> String {
        guard let colon = payload.firstIndex(of: ":") else { return payload }
        return String(payload[payload.index(after: colon)...])
    }

    /// The two halves of "a|b".
    static func pair(_ payload: String) -> (String, String)? {
        let parts = value(payload).split(separator: "|", maxSplits: 1).map(String.init)
        return parts.count == 2 ? (parts[0], parts[1]) : nil
    }
}

extension View {
    /// Draggable as `payload`, the window told what's being dragged (so what it passes over can
    /// show where it'd go: a line between, or a place lit up to drop into).
    func toylDrag<Preview: View>(_ model: AppModel, _ payload: String, @ViewBuilder preview: @escaping () -> Preview) -> some View {
        toylDrag(model, { payload }, preview: preview)
    }

    /// The same, with what's dragged worked out only when a drag starts (a selection's ids, say).
    func toylDrag<Preview: View>(_ model: AppModel, _ payload: @escaping () -> String, @ViewBuilder preview: @escaping () -> Preview) -> some View {
        onDrag {
            DropLine.shared.begin()
            let made = payload()
            model.dragging = made
            return NSItemProvider(object: made as NSString)
        } preview: {
            preview()
        }
    }

    /// A drop target in a column of things. What `reorders` says yes to goes above or below this
    /// one, by the half the pointer's in, with a line where it'd go; anything else it `accepts`
    /// is dropped into it, and `lit` is on while it's over.
    /// `sideways`: things in a row (a board's columns): before or after by the left or right half,
    /// the line upright.
    /// `nests`: what can also go inside it (a list onto a list): the middle third is inside, the
    /// thirds above and below it are before and after.
    func columnDrop(_ model: AppModel, lit: Binding<Bool>? = nil, inset: CGFloat = 6, sideways: Bool = false,
                    accepts: @escaping (String) -> Bool = { _ in true },
                    reorders: @escaping (String) -> Bool,
                    nests: @escaping (String) -> Bool = { _ in false },
                    drop: @escaping (_ items: [String], _ spot: RowSpot) -> Bool) -> some View {
        modifier(ColumnDrop(model: model, lit: lit, inset: inset, sideways: sideways, accepts: accepts, reorders: reorders, nests: nests, drop: drop))
    }
}

/// The one place a "goes here" line shows: only the row the pointer's over has it, so a drag
/// that skips past rows leaves no stray lines behind. Once the mouse is let go (a drop, or a drag
/// let go anywhere, or called off), every drop target forgets where it was (`ended`), and nothing
/// can take the line again until the next drag: so no line, and nothing lit, is left behind.
@MainActor final class DropLine: ObservableObject {
    static let shared = DropLine()
    @Published private(set) var owner: UUID?
    /// Counts drags ended: each drop target lets go of its line and its light when it moves on.
    @Published private(set) var ended = 0
    private var waiting: Timer?
    /// The drop targets lit up now (one being dropped into).
    private var lit: Set<UUID> = []

    /// A drag going on: the mouse is down (a late word from a drag that's over doesn't count).
    var dragging: Bool { NSEvent.pressedMouseButtons != 0 }

    func take(_ id: UUID) {
        guard dragging else { return }
        if owner != id { owner = id }
        waitForTheEnd()
    }

    func clear(_ id: UUID? = nil) { if owner != nil, id == nil || owner == id { owner = nil } }

    func light(_ id: UUID, _ on: Bool) { if on { lit.insert(id) } else { lit.remove(id) } }

    /// A click: anything still showing from a drag goes (and nothing's redrawn if nothing is).
    func settle() { if owner != nil || !lit.isEmpty { end() } }

    /// A drag starting here.
    func begin() {
        clear()
        waitForTheEnd()
    }

    /// The drag's over, however it ended.
    func end() {
        waiting?.invalidate()
        waiting = nil
        owner = nil
        lit = []
        ended &+= 1
    }

    /// Looks, a few times a second, for the mouse being let go (a drag that ends with no drop, or
    /// off the window, says nothing otherwise).
    private func waitForTheEnd() {
        guard waiting == nil else { return }
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.dragging else { return }
                self.end()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        waiting = timer
    }
}

/// Where something dropped on a row goes.
enum RowSpot: Equatable { case above, below, into }

private struct ColumnDrop: ViewModifier {
    let model: AppModel
    let lit: Binding<Bool>?
    let inset: CGFloat
    let sideways: Bool
    let accepts: (String) -> Bool
    let reorders: (String) -> Bool
    let nests: (String) -> Bool
    let drop: ([String], RowSpot) -> Bool
    @Local private var size: CGSize = .zero
    @Local private var spot: RowSpot?
    @Local private var me = UUID()
    @ObservedObject private var line = DropLine.shared

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .overlay(alignment: sideways ? (spot == .below ? .trailing : .leading) : (spot == .below ? .bottom : .top)) {
                if spot == .above || spot == .below, line.owner == me {
                    if sideways {
                        Rectangle().fill(Theme.accent).frame(width: 2)
                            .offset(x: spot == .above ? -12 : 12)
                            .allowsHitTesting(false)
                    } else {
                        Rectangle().fill(Theme.accent).frame(height: 2)
                            .padding(.horizontal, inset)
                            .offset(y: spot == .above ? -1 : 1)
                            .allowsHitTesting(false)
                    }
                }
            }
            .onDrop(of: [.plainText], delegate: Delegate(model: model, me: me, size: size, sideways: sideways, accepts: accepts,
                                                         reorders: reorders, nests: nests, drop: drop, spot: $spot, lit: lit))
            // A drag's over (here or anywhere): nothing's left showing where it'd have gone.
            .onChange(of: line.ended) { _, _ in
                spot = nil
                lit?.wrappedValue = false
            }
    }

    struct Delegate: DropDelegate {
        let model: AppModel
        let me: UUID
        let size: CGSize
        let sideways: Bool
        let accepts: (String) -> Bool
        let reorders: (String) -> Bool
        let nests: (String) -> Bool
        let drop: ([String], RowSpot) -> Bool
        @Binding var spot: RowSpot?
        let lit: Binding<Bool>?

        private func edge(_ info: DropInfo) -> RowSpot {
            sideways ? (info.location.x < size.width / 2 ? .above : .below) : (info.location.y < size.height / 2 ? .above : .below)
        }

        /// Where it goes for this drag: inside (the middle third, for what nests), else above or below.
        private func spot(_ info: DropInfo, for dragging: String) -> RowSpot {
            if nests(dragging) {
                let along = sideways ? info.location.x / max(size.width, 1) : info.location.y / max(size.height, 1)
                if along > 1.0 / 3, along < 2.0 / 3 { return .into }
            }
            return reorders(dragging) ? edge(info) : .into
        }

        /// Not one it takes: it steps aside, so what's around it can take it (a task over a
        /// sublist item goes to the task's row).
        /// What's being dragged now: from the drag itself (so one cancelled earlier, or dropped
        /// somewhere else, can't be mistaken for it), else what toyl last started dragging.
        private var dragging: String {
            NSPasteboard(name: .drag).string(forType: .string) ?? model.dragging ?? ""
        }

        func validateDrop(info: DropInfo) -> Bool { info.hasItemsConforming(to: [.plainText]) && accepts(dragging) }

        func dropUpdated(info: DropInfo) -> DropProposal? {
            let dragging = self.dragging
            // A word that comes after the mouse was let go (the rows moved under the pointer as the
            // drop went in): not a drag, so no line.
            guard DropLine.shared.dragging else {
                spot = nil
                lit?.wrappedValue = false
                return DropProposal(operation: .move)
            }
            guard accepts(dragging) else {
                spot = nil
                lit?.wrappedValue = false
                DropLine.shared.light(me, false)
                return DropProposal(operation: .forbidden)
            }
            spot = spot(info, for: dragging)
            if spot == .into { DropLine.shared.clear(me) } else { DropLine.shared.take(me) }
            lit?.wrappedValue = spot == .into
            DropLine.shared.light(me, spot == .into)
            return DropProposal(operation: .move)
        }

        func dropExited(info: DropInfo) {
            DropLine.shared.clear(me)
            DropLine.shared.light(me, false)
            spot = nil
            lit?.wrappedValue = false
        }

        func performDrop(info: DropInfo) -> Bool {
            let dragged = self.dragging
            let at = spot(info, for: dragged)
            DropLine.shared.end()
            spot = nil
            lit?.wrappedValue = false
            let providers = info.itemProviders(for: [.plainText])
            guard !providers.isEmpty else { return false }
            let model = model, reorders = reorders, nests = nests, accepts = accepts, drop = drop
            let collected = Collected()
            let group = DispatchGroup()
            for provider in providers {
                group.enter()
                _ = provider.loadObject(ofClass: NSString.self) { object, _ in
                    if let text = object as? NSString { collected.add(text as String) }
                    group.leave()
                }
            }
            group.notify(queue: .main) {
                MainActor.assumeIsolated {
                    model.dragging = nil
                    let items = collected.items
                    // What's really dropped decides (what the window thought was being dragged may be old).
                    guard let first = items.first, accepts(first) else { return }
                    _ = drop(items, at == .into || reorders(first) || nests(first) ? at : .into)
                }
            }
            return true
        }
    }

    /// Items from the drag, gathered as they load.
    final class Collected: @unchecked Sendable {
        private let lock = NSLock()
        private var list: [String] = []
        func add(_ item: String) { lock.lock(); list.append(item); lock.unlock() }
        var items: [String] { lock.lock(); defer { lock.unlock() }; return list }
    }
}

/// Telling a double-click from two single ones, for rows whose first click already does something
/// (selects, opens): the second click on the same thing, soon enough, is the double.
@MainActor
enum DoubleClick {
    private static var last: (key: String, at: Date)?

    /// Whether this click on `key` is the second of a double-click.
    static func second(_ key: String) -> Bool {
        let now = Date()
        if let last, last.key == key, now.timeIntervalSince(last.at) < NSEvent.doubleClickInterval {
            Self.last = nil
            return true
        }
        last = (key, now)
        return false
    }
}
