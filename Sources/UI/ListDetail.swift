import SwiftUI

/// A list's own settings, in the description while it's open and no task is picked (a click on
/// the list in the sidebar): its name and mark, its notes, its color (and every task in it that
/// color), its group, how it's shown, its sublists and their colors; archive and delete.
struct ListDetail: View {
    @ObservedObject var model: AppModel
    let list: ListModel
    @Local private var name = ""
    @Local private var notes = ""
    @Local private var typingName = false
    @Local private var typingNotes = false
    /// The sublist whose color is being picked.
    @Local private var coloring: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    ListMark(list: list, size: 19)
                    PlainField(text: $name, placeholder: "name", font: Theme.nsFont(21, bold: true), name: "list-name",
                               onSubmit: { saveName(); model.leaveTyping() },
                               onEscape: { name = bareName; model.leaveTyping() },
                               onBegin: { typingName = true },
                               onEnd: { typingName = false; saveName() },
                               wraps: true)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 30)
                PlainField(text: $notes, placeholder: "notes", font: Theme.nsFont(15), color: Theme.nsSecondary, name: "list-notes",
                           onSubmit: { saveNotes(); model.leaveTyping() },
                           onEscape: { notes = list.notes; model.leaveTyping() },
                           onBegin: { typingNotes = true },
                           onEnd: { typingNotes = false; saveNotes() },
                           wraps: true)
                    .fixedSize(horizontal: false, vertical: true)
                Hairline()
                VStack(alignment: .leading, spacing: 9) {
                    colorRow
                    markRow
                    groupRow
                    viewRow
                }
                Hairline()
                sublists
                Hairline()
                footer
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 30)
        }
        .scrollIndicators(.never)
        .onAppear(perform: fill)
        .onChange(of: list) { _, _ in
            if !typingName { name = bareName }
            if !typingNotes { notes = list.notes }
        }
        .onDisappear { saveName(); saveNotes() }
    }

    /// Its name without the mark it starts with (the mark's chosen below).
    private var bareName: String { list.mark.map(\.rest) ?? list.name }

    private func fill() {
        name = bareName
        notes = list.notes
    }

    private func saveName() {
        let typed = name.trimmingCharacters(in: .whitespaces)
        guard !typed.isEmpty, typed != bareName else { return }
        model.renameList(list.id, to: typed, keepMark: true)
    }

    private func saveNotes() {
        let typed = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        guard typed != list.notes else { return }
        model.setNotes(typed, list: list.id)
    }

    // MARK: how it looks

    /// Its color: the ring of every task in it that has none of its own.
    private var colorRow: some View {
        DetailRow(label: "color", icon: "circle") {
            VStack(alignment: .leading, spacing: 6) {
                Flow(spacing: 4) {
                    ForEach(ListModel.palette(with: list.color), id: \.self) { hex in
                        Circle().fill(Theme.color(hex: hex)).frame(width: 13, height: 13)
                            .padding(2.5)
                            .overlay(Circle().strokeBorder(Theme.ink.opacity(list.color == hex ? 0.6 : 0), lineWidth: 1.2))
                            .contentShape(Circle())
                            .onTapGesture { model.setColor(hex, list: list.id) }
                            .help(ListModel.colorName(hex))
                    }
                    AnyColorButton(current: list.color) { model.setColor($0, list: list.id) }
                }
                let own = model.snap.tasks.filter { $0.listId == list.id && $0.color != nil }.count
                if own > 0 {
                    Quiet(label: "every task in it this color", symbol: "paintbrush", size: 12.5) {
                        model.listColorEverywhere(list.id)
                    }
                }
            }
            .alignmentGuide(.firstTextBaseline) { _ in 13 }
        }
    }

    /// The emoji its name starts with (or none: its dot).
    private var markRow: some View {
        DetailRow(label: "emoji", icon: "face.smiling") {
            Menu {
                ForEach(ListModel.emojiChoices, id: \.self) { emoji in
                    Button(emoji == list.emoji ? "● " + emoji : emoji) { model.setEmoji(emoji, list: list.id) }
                }
                if list.mark != nil {
                    Divider()
                    Button("none") { model.setEmoji(nil, list: list.id) }
                }
            } label: {
                MenuLabel(text: list.mark?.text ?? "none", faint: list.mark == nil)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The sidebar group it's in.
    private var groupRow: some View {
        let groups = model.snap.groups
        return DetailRow(label: "group", icon: "square.stack") {
            Menu {
                Button("none") { model.setGroup(nil, list: list.id) }
                ForEach(groups) { group in Button(group.name) { model.setGroup(group.id, list: list.id) } }
                Divider()
                Button("new group…") {
                    let group = model.newGroup()
                    model.setGroup(group, list: list.id)
                }
            } label: {
                MenuLabel(text: groups.first { $0.id == list.group }.map { model.display($0.name) } ?? "none", faint: list.group == nil)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// As a list or a board.
    private var viewRow: some View {
        let place = Place.list(list.id)
        let mode = model.viewMode(place)
        return DetailRow(label: "view", icon: "rectangle.split.3x1") {
            HStack(spacing: 12) {
                ForEach([ViewMode.list, .kanban], id: \.self) { choice in
                    Quiet(label: choice == .list ? "list" : "kanban", size: 15, tint: mode == choice ? Theme.ink : Theme.faint) {
                        model.setView(choice, for: place)
                    }
                }
            }
        }
    }

    // MARK: its sublists

    /// Each sublist (those inside one set in), its color a click away, and a new one.
    private var sublists: some View {
        DetailRow(label: "sublists", icon: "list.bullet.indent") {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(list.projectTree, id: \.project.id) { item in
                    HStack(spacing: 7) {
                        if item.depth == 1 {
                            CheckCircle(done: false, size: 12, ring: Theme.color(hex: list.color),
                                        fill: item.project.color.map { Theme.color(hex: $0) })
                                .onTapGesture { coloring = item.project.id }
                                .help("its color")
                                .popover(isPresented: Binding(get: { coloring == item.project.id }, set: { if !$0 { coloring = nil } }),
                                         arrowEdge: .bottom) {
                                    SublistColors(chosen: item.project.color) { hex in
                                        model.setProjectColor(hex, project: item.project.id, in: list.id)
                                        coloring = nil
                                    }
                                }
                        } else {
                            // Inside a sublist: that one's color.
                            CheckCircle(done: false, size: 12, ring: Theme.color(hex: list.color),
                                        fill: list.fill(of: item.project.id).map { Theme.color(hex: $0) })
                        }
                        Text(model.display(item.project.name)).font(Theme.font(15)).foregroundStyle(Theme.ink).lineLimit(1)
                        let open = model.snap.tasks.filter { $0.project == item.project.id && !$0.done }.count
                        if open > 0 { Text("\(open)").font(Theme.font(12.5)).foregroundStyle(Theme.faint) }
                    }
                    .padding(.leading, item.depth == 2 ? 18 : 0)
                }
                Quiet(label: "new sublist", symbol: "plus", size: 13.5) { model.newProject(in: list.id) }
            }
        }
    }

    // MARK: away with it

    private var footer: some View {
        HStack(spacing: 16) {
            Quiet(label: list.archived ? "unarchive" : "archive", symbol: "archivebox") { model.archive(list.id, !list.archived) }
            Quiet(label: "delete", symbol: "trash", tint: Theme.late) { model.deleteList(list.id) }
                .help("its tasks go to the inbox")
            Spacer()
        }
    }
}

/// A sublist's color: the palette, or none (its tasks' circles plain again).
struct SublistColors: View {
    let chosen: String?
    let pick: (String?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Flow(spacing: 4) {
                ForEach(ListModel.palette(with: chosen), id: \.self) { hex in
                    Circle().fill(Theme.color(hex: hex)).frame(width: 13, height: 13)
                        .padding(2.5)
                        .overlay(Circle().strokeBorder(Theme.ink.opacity(chosen == hex ? 0.6 : 0), lineWidth: 1.2))
                        .contentShape(Circle())
                        .onTapGesture { pick(hex) }
                        .help(ListModel.colorName(hex))
                }
                AnyColorButton(current: chosen) { pick($0) }
            }
            .frame(width: 6 * 18)
            if chosen != nil { Quiet(label: "none", size: 12.5) { pick(nil) } }
        }
        .padding(12)
        .background(Theme.paper)
    }
}
