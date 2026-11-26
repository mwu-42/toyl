import SwiftUI

/// A place as a board (kanban): its headings side by side as columns, each with its tasks under it
/// as rows, just as in the list (no boxes round them). A list's columns are its sublists (the tasks
/// in none first; one inside a sublist is a subheading in that one's column); all's are the lists,
/// each list's sublists subheadings in its column; grouped by day, the days. Tasks drag from column to column
/// (into that sublist, that list, that day); a sublist's or a list's column drags by its heading to
/// reorder them; a click on a heading's line adds a task there. The board scrolls sideways, each
/// column up and down on its own. ← → go from column to column.
struct KanbanBoard: View {
    @ObservedObject var model: AppModel
    static let columnWidth: CGFloat = 288

    var body: some View {
        let columns = model.boardColumns.map { (head: named($0.head), inside: $0.inside) }
        let now = model.clock
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 22) {
                    ForEach(columns, id: \.head.id) { column in
                        KanbanColumn(model: model, group: column.head, inside: column.inside, now: now)
                            .frame(width: Self.columnWidth)
                            .frame(maxHeight: .infinity, alignment: .top)
                            .id("column:" + column.head.id)
                            .transition(.opacity)
                    }
                    if let list = listShown {
                        Quiet(label: "new sublist", symbol: "plus", size: 14) { model.newProject(in: list) }
                            .padding(.horizontal, 12)
                            .padding(.top, 6)
                            .frame(width: 160, alignment: .leading)
                            .help("a new column")
                    }
                    if columns.isEmpty { EmptyPlace(model: model) }
                }
                .padding(.horizontal, 18)
                .frame(maxHeight: .infinity, alignment: .top)
            }
            .scrollIndicators(.automatic)
            .onChange(of: model.anchor) { _, id in
                guard let id, let column = columns.first(where: { ([$0.head] + $0.inside).contains { $0.tasks.contains { $0.id == id } } }) else { return }
                withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo("column:" + column.head.id) }
            }
        }
        .animation(.snappy(duration: 0.25), value: columns.map(\.head.id))
    }

    /// Every column has a name: a heading the list leaves out (the tasks in no sublist, the one
    /// run of a place not grouped) is named on the board.
    private func named(_ group: TaskGroup) -> TaskGroup {
        guard group.title == nil else { return group }
        var named = group
        if group.id.hasPrefix("loose:") {
            named.title = "no sublist"
        } else if group.id == "ideas" {
            named.title = "loose ideas"
        } else {
            named.title = model.title(model.place)
        }
        return named
    }

    /// The list whose sublists are the columns, for a "new sublist" column at the end.
    private var listShown: String? {
        guard model.groupMode(model.place) == .project, model.filter.isEmpty else { return nil }
        switch model.place {
        case .list(let id): return id
        case .inbox: return ListModel.inbox
        default: return nil
        }
    }
}

/// One column: its heading, the + line when it's adding, and its tasks, then the sublists inside it
/// as subheadings with theirs, all scrolling on their own. What's dropped on the empty foot goes
/// to the column's end.
struct KanbanColumn: View {
    @ObservedObject var model: AppModel
    let group: TaskGroup
    /// The headings inside it (a list's sublists, a sublist's own), in order.
    var inside: [TaskGroup] = []
    let now: Date
    @Local private var lit = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            GroupHeading(model: model, group: group, column: true)
            if model.addingTo == group.id {
                AddUnder(model: model, group: group)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                    .zIndex(1)
            }
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    Rows(count: ([group] + inside).reduce(0) { $0 + 1 + $1.tasks.count }) {
                        rows(group)
                        // Folded, the column's heading hides these too.
                        ForEach(inside.filter { !model.isShut(group) && !model.isTucked($0) }) { sub in
                            GroupHeading(model: model, group: sub, inColumn: true)
                            if model.addingTo == sub.id {
                                AddUnder(model: model, group: sub)
                                    .transition(.opacity.combined(with: .move(edge: .top)))
                                    .zIndex(1)
                            }
                            rows(sub)
                        }
                        foot
                    }
                    .padding(.top, 2)
                }
                .scrollIndicators(.never)
                // The whole column takes a drop (to its end), not just its foot: the rows take their own first.
                .columnDrop(model, lit: $lit, inset: 10, accepts: accepts, reorders: { _ in false }) { items, _ in drop(items) }
                .onChange(of: model.anchor) { _, id in
                    if let id, ([group] + inside).contains(where: { $0.tasks.contains { $0.id == id } }) {
                        withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(id) }
                    }
                }
            }
        }
    }

    /// A heading's tasks (none, folded), set in with it.
    private func rows(_ group: TaskGroup) -> some View {
        let indent = group.id == self.group.id ? 0 : CGFloat(group.underList ? group.depth : group.depth - 1) * GroupHeading.columnStep
        return ForEach(model.isFolded(group) ? [] : group.tasks) { task in
            TaskRow(model: model, task: task, group: group, now: now).id(task.id)
                .padding(.leading, indent)
                .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity),
                                        removal: .opacity.combined(with: .scale(scale: 0.97, anchor: .leading))))
        }
    }

    /// Below the last task: a place to drop into the column (lit while something's over it), and a
    /// click there lets go of what's selected.
    private var foot: some View {
        RoundedRectangle(cornerRadius: 7)
            .fill(lit ? Theme.selectionFocused.opacity(0.6) : Color.clear)
            .frame(height: group.tasks.isEmpty && inside.isEmpty ? 140 : 90)
            .contentShape(Rectangle())
            .onTapGesture { model.selection = []; model.editing = nil; model.leaveTyping() }
    }

    private func accepts(_ dragging: String) -> Bool {
        let kind = Drag.kind(dragging)
        if model.place == .logbook { return false }
        if group.listId != nil { return kind == "tasks" || kind == "text" }
        return kind == "tasks" && (group.day != nil || group.id == "day:~none")
    }

    private func drop(_ items: [String]) -> Bool {
        guard let list = group.listId else {
            let ids = items.filter { $0.hasPrefix("toyl:") }.flatMap { $0.dropFirst(5).split(separator: ",").map(String.init) }
            guard !ids.isEmpty else { return false }
            model.reorder(ids, in: group, before: nil, byHand: false)
            return true
        }
        return model.drop(items, list: list, section: group.sectionId, before: nil, project: group.bySublist ? .some(group.projectId) : nil, day: group.day)
    }
}
