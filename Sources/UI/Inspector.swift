import SwiftUI

/// The right: everything about the selected task, to change in place; or, with nothing selected,
/// the list's own settings (in a list), else the day at a glance.
struct InspectorView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        if let task = model.selectedTask {
            TaskDetail(model: model, task: task).id(task.id)
        } else if model.selection.count > 1 {
            ManyDetail(model: model)
        } else if case .list(let id) = model.place, let list = model.snap.list(id), !list.isSpecial {
            // In a list, nothing picked: the list's own settings.
            ListDetail(model: model, list: list).id(id)
        } else {
            DayGlance(model: model)
        }
    }
}

/// A label on the left (an icon and a word), what it is on the right.
struct DetailRow<Content: View>: View {
    let label: String
    var icon: String?
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            HStack(spacing: 5) {
                if let icon { Image(systemName: icon).font(.system(size: 10.5)).frame(width: 13) }
                Text(label).font(Theme.font(13.5))
            }
            .foregroundStyle(Theme.faint)
            .frame(width: 78, alignment: .leading)
            content
            Spacer(minLength: 0)
        }
    }
}

struct TaskDetail: View {
    @ObservedObject var model: AppModel
    let task: TaskModel
    @Local private var title = ""
    @Local private var notes = ""
    @Local private var newTag = ""
    @Local private var newItem = ""
    @Local private var timerText = ""
    /// Notes with links read as words and cards; this is on while they're being changed.
    @Local private var editingNotes = false
    @FocusState private var notesFocused: Bool
    /// The title being typed in: a change from elsewhere doesn't overwrite it.
    @Local private var typingTitle = false
    /// Something's been typed into the title (only then is it written: one changed in the row
    /// meanwhile isn't put back by the old words still held here).
    @Local private var titleTouched = false
    @Local private var slash = SlashPick(editing: true)
    @Local private var picking = false

    /// One tap each.
    private var timerLengths: [Int] { TimerEngine.presets }

    /// A length ("45", "1h20") or a time to run till ("5pm", "fri").
    private func startTyped() {
        guard let minutes = Ops.timerMinutes(timerText, weekStart: model.snap.weekStart) else { return }
        timerText = ""
        model.timer(task, minutes: minutes)
    }

    var body: some View {
        let now = model.clock
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // As TickTick has it: the check, when it's due (a click picks the day), and the pin,
                // along the top; then the title, its notes and its subtasks; the rest below.
                topBar(now: now)
                    .padding(.top, 30)
                HStack(alignment: .top, spacing: 10) {
                    PlainField(text: $title, placeholder: "title", font: Theme.nsFont(21, bold: true), name: "detail-title",
                               onSubmit: { if !slash.take(in: &title) { commitTitle(); model.leaveTyping() } },
                               onEscape: { if !slash.close(title) { title = task.title; model.leaveTyping() } },
                               onTab: { _ = slash.take(in: &title); return true },
                               onUp: { slash.move(-1, in: title) },
                               onDown: { slash.move(1, in: title) },
                               onBegin: { typingTitle = true },
                               onEnd: { typingTitle = false; commitTitle() },
                               marks: typingTitle ? Quick.edit(title, weekStart: model.snap.weekStart).marks : [],
                               wraps: true,
                               menu: { model.taskMenuItems(task.id) { keep in
                                   if keep { commitTitle() } else { titleTouched = false; title = task.title }
                                   model.leaveTyping()
                               } })
                        // A long title wraps onto more lines, rather than being cut off.
                        .fixedSize(horizontal: false, vertical: true)
                        // "/": days and what goes on a task, in a menu under it.
                        .overlay(alignment: .topLeading) {
                            if typingTitle, let menu = slash.menu(title) {
                                Floating(size: SlashMenu.size(menu.words.count)) {
                                    SlashMenu(words: menu.words, picked: slash.picked(in: menu.words.count), pick: { slash.index = $0 }) { choice in
                                        _ = slash.take(choice, in: &title)
                                        InkField.named("detail-title")?.takeKeys()
                                    }
                                }
                                .offset(y: 30)
                            } else if typingTitle, let panel = slash.panel(title) {
                                Floating(size: SlashChooser.size(panel.word, model: model)) {
                                    SlashChooser(model: model, word: panel.word, day: task.due) { choice in
                                        model.choose(choice, for: task.id)
                                        title.replaceSubrange(panel.range, with: "")
                                        title = title.trimmingCharacters(in: .whitespaces)
                                        InkField.named("detail-title")?.takeKeys()
                                    }
                                }
                                .offset(y: 30)
                            }
                        }
                        .onChange(of: title) { _, now in
                            slash.typed(now)
                            if typingTitle, now != task.title { titleTouched = true }
                        }
                        .onAppear { slash.weekStart = model.snap.weekStart }
                }
                notesEditor
                sublist
                Hairline()
                VStack(alignment: .leading, spacing: 9) {
                    place
                    if let list = model.snap.list(task.listId) { projectRow(list) }
                    tags
                    colorRow
                    if let email = task.email { emailRow(email) }
                }
                Hairline()
                // Its countdown ticks here alone, not the whole description.
                TimelineView(.periodic(from: .now, by: model.timers.timer(for: task.id)?.isRunning == true ? 1 : 60)) { context in
                    timer(now: context.date)
                }
                calendar
                Hairline()
                footer
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 30)
        }
        .scrollIndicators(.never)
        .onAppear(perform: fill)
        .onChange(of: task) { _, _ in refill() }
        .onChange(of: notesFocused) { _, focused in if !focused { commitNotes(); editingNotes = false } }
        // Another task picked while this one's being typed in: what was typed is kept.
        .onDisappear { commitTitle(); commitNotes() }
    }

    private func fill() {
        title = task.title
        notes = task.notes
    }

    /// What's changed elsewhere (the command line, an agent, Oyl), shown unless it's being typed in.
    private func refill() {
        if !typingTitle || !titleTouched { title = task.title }
        if !notesFocused { notes = task.notes }
    }

    private var dueText: String {
        guard let day = task.due else { return "" }
        return Format.day(day) + (task.time.map { " " + Format.time($0) } ?? "")
    }

    // MARK: when

    /// The check, the day it's due (and its time and repeat; a click opens the picker), and the pin.
    private func topBar(now: Date) -> some View {
        let late = task.isLate(at: now)
        return HStack(spacing: 12) {
            CheckCircle(done: model.isDone(task), size: 20, ring: model.ring(task), fill: model.fill(task))
                .onTapGesture { model.complete([task.id]) }
                .help(task.done ? "uncheck" : "check off")
            Button { picking.toggle() } label: {
                HStack(spacing: 6) {
                    Image(systemName: task.repeats == nil ? "calendar" : "arrow.2.squarepath").font(.system(size: 12))
                    Text(dueText.isEmpty ? task.repeats?.phrase ?? "date" : dueText + (task.repeats.map { " · " + $0.phrase } ?? ""))
                        .font(Theme.font(15))
                        .lineLimit(1)
                }
                .foregroundStyle(dueText.isEmpty && task.repeats == nil ? Theme.faint : late ? Theme.late.opacity(0.8) : Theme.ink)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(Capsule().fill(picking ? Theme.selectionFocused : Theme.field))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(task.due.map { Format.longDay($0) + (task.time.map { ", " + Format.time($0) } ?? "") + (late ? " · late" : "") } ?? "pick a day")
            .popover(isPresented: $picking, arrowEdge: .bottom) { DuePicker(model: model, task: task) { picking = false } }
            Spacer()
            Quiet(label: "", symbol: task.pinned ? "pin.fill" : "pin", size: 15, tint: task.pinned ? Theme.accent : Theme.faint) {
                model.togglePin([task.id])
            }
            .help(task.pinned ? "unpin" : "pin")
        }
    }

    // MARK: color

    /// Its check circle's color: its list's (in three shades) or another.
    private var colorRow: some View {
        DetailRow(label: "color", icon: "circle") {
            // They wrap, so the description fits however narrow it's made.
            Flow(spacing: 4) {
                ForEach(model.colorChoices(task), id: \.self) { hex in
                    Circle().fill(Theme.color(hex: hex)).frame(width: 12, height: 12)
                        .padding(2.5)
                        .overlay(Circle().strokeBorder(Theme.ink.opacity(task.color == hex ? 0.6 : 0), lineWidth: 1.2))
                        .contentShape(Circle())
                        .onTapGesture { model.setColor(task.color == hex ? nil : hex, task: task.id) }
                }
                AnyColorButton(size: 12, current: task.color) { model.setColor($0, task: task.id) }
                if task.color != nil {
                    Quiet(label: "list's", size: 12.5) { model.setColor(nil, task: task.id) }
                }
            }
            .alignmentGuide(.firstTextBaseline) { _ in 13 }
        }
    }

    // MARK: where

    private var place: some View {
        let list = model.snap.list(task.listId)
        return VStack(alignment: .leading, spacing: 9) {
            DetailRow(label: "list", icon: "list.bullet") {
                Menu {
                    ForEach(model.snap.sidebarOrder) { other in
                        Button(model.display(other.displayName)) { model.move([task.id], to: other.id) }
                    }
                } label: {
                    MenuLabel(text: list.map { model.display($0.displayName) } ?? "inbox")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Its project, in its list: one to pick, none, or a new one.
    private func projectRow(_ list: ListModel) -> some View {
        DetailRow(label: "sublist", icon: "list.bullet.indent") {
            Menu {
                Button("none") { model.setProject(nil, list: list.id, for: [task.id]) }
                ForEach(list.projects) { project in Button(model.display(project.name)) { model.setProject(project.id, list: list.id, for: [task.id]) } }
                Divider()
                Button("new sublist…") { model.newSublist(for: task.id) }
            } label: {
                MenuLabel(text: list.project(task.project).map { model.display($0.name) } ?? "none", faint: task.project == nil)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Where it came from: the email's sender and subject, and a way back to it.
    private func emailRow(_ email: MailLink) -> some View {
        DetailRow(label: "email", icon: "envelope") {
            VStack(alignment: .leading, spacing: 3) {
                Text(email.from.lowercased()).font(Theme.font(15)).lineLimit(1)
                Text(email.subject).font(Theme.font(13)).foregroundStyle(Theme.secondary).lineLimit(2)
                if let link = email.link, let url = URL(string: link) {
                    Quiet(label: "open it", symbol: "arrow.up.right.square", size: 13) { NSWorkspace.shared.open(url) }
                }
            }
        }
    }

    private var tags: some View {
        DetailRow(label: "tags", icon: "number") {
            VStack(alignment: .leading, spacing: 6) {
                if !task.tags.isEmpty {
                    FlowRow(task.tags) { tag in
                        HStack(spacing: 3) {
                            Text("#" + model.display(tag))
                            Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.faint)
                        }
                        .font(Theme.font(13.5))
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Capsule().fill(Theme.field))
                        .onTapGesture { model.toggleTag(tag, for: [task.id]) }
                    }
                }
                PlainField(text: $newTag, placeholder: "tag", font: Theme.nsFont(14.5), onSubmit: addTag, onTab: completeTag)
                    .frame(height: 18)
                let matches = tagMatches
                if !matches.isEmpty {
                    HStack(spacing: 5) {
                        ForEach(matches, id: \.self) { tag in
                            Chip(text: "#" + tag).onTapGesture { newTag = tag; addTag() }
                        }
                    }
                }
            }
        }
    }

    private var tagMatches: [String] {
        let typed = newTag.trimmingCharacters(in: CharacterSet(charactersIn: "# ")).lowercased()
        guard !typed.isEmpty else { return [] }
        return model.snap.tags.map(\.name).filter { $0.lowercased().hasPrefix(typed) && !task.hasTag($0) }.prefix(5).map { $0 }
    }

    private func completeTag() -> Bool {
        guard let first = tagMatches.first else { return false }
        newTag = first
        return true
    }

    private func addTag() {
        let tag = newTag.trimmingCharacters(in: CharacterSet(charactersIn: "# ")).replacingOccurrences(of: " ", with: "-")
        newTag = ""
        guard !tag.isEmpty, !task.hasTag(tag) else { return }
        var p = TaskPatch()
        p.addTags = [tag]
        model.store.update(task.id, "tag", p)
    }

    // MARK: sublist and notes

    private var sublist: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Label("subtasks", systemImage: "list.bullet.indent").font(Theme.font(13.5)).foregroundStyle(Theme.faint)
                Spacer()
                if !task.subtasks.isEmpty, !task.isIdea {
                    Quiet(label: "make it a sublist", symbol: "list.bullet.indent", size: 12.5) { model.makeProject(from: task.id) }
                        .help("each subtask becomes a task in a sublist named “\(task.title)”")
                }
            }
            ForEach(task.subtasks) { item in SublistRow(model: model, task: task, item: item) }
            HStack(spacing: 8) {
                Image(systemName: "plus").font(.system(size: 10)).foregroundStyle(Theme.faint).frame(width: 14)
                PlainField(text: $newItem, placeholder: "add", font: Theme.nsFont(15), onSubmit: addItem)
                    .frame(height: 19)
            }
        }
    }

    private func addItem() {
        let text = newItem.trimmingCharacters(in: .whitespaces)
        newItem = ""
        guard !text.isEmpty else { return }
        var p = TaskPatch()
        p.subtasks = task.subtasks + [Subtask(title: text)]
        model.store.update(task.id, "add to sublist", p)
    }

    /// The notes: with links in them (and not being changed), the words and a card for each
    /// link; otherwise a plain box to type in.
    private var notesEditor: some View {
        VStack(alignment: .leading, spacing: 5) {
            if !editingNotes, !notesFocused, !NoteLinks.links(in: notes).isEmpty {
                HStack {
                    Spacer()
                    Quiet(label: "edit", symbol: "pencil", size: 12.5) { startEditingNotes() }
                }
            }
            if editingNotes || notesFocused || NoteLinks.links(in: notes).isEmpty {
                // Plain, under the title (as TickTick's description is): no box round it. As tall as
                // its words (the same words, unseen, hold the room), so long notes show whole,
                // opened again too, rather than scrolling in a small box.
                ZStack(alignment: .topLeading) {
                    Text(notes.isEmpty ? " " : notes + "\n")
                        .font(Theme.font(15.5))
                        .padding(.vertical, 1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .opacity(0)
                        .allowsHitTesting(false)
                    TextEditor(text: $notes)
                        .font(Theme.font(15.5))
                        .scrollContentBackground(.hidden)
                        .scrollDisabled(true)
                        .focused($notesFocused)
                        .padding(.horizontal, -5)
                }
                .frame(minHeight: 70, alignment: .topLeading)
                .overlay(alignment: .topLeading) {
                    if notes.isEmpty && !notesFocused {
                        Text("notes").font(Theme.font(15.5)).foregroundStyle(Theme.faint).allowsHitTesting(false)
                    }
                }
            } else {
                RenderedNotes(text: notes) { startEditingNotes() }
                    .transition(.opacity)
            }
        }
    }

    private func startEditingNotes() {
        editingNotes = true
        DispatchQueue.main.async { notesFocused = true }
    }

    // MARK: time

    @ViewBuilder private func timer(now: Date) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let running = model.timers.timer(for: task.id) {
                HStack(spacing: 10) {
                    if running.kind == .countdown {
                        Ring(fraction: running.fractionLeft(at: now), size: 26, line: 2.5, color: running.isRunning ? Theme.accent : Theme.faint)
                        Text(Format.left(running.remaining(at: now))).font(Theme.font(24).monospacedDigit())
                    } else {
                        Image(systemName: "stopwatch").foregroundStyle(Theme.secondary)
                        Text(Format.clock(running.worked(at: now), roundingUp: false)).font(Theme.font(24).monospacedDigit())
                    }
                    Spacer()
                    Quiet(label: running.isRunning ? "pause" : "go on") { model.timers.togglePause(running.id) }
                    if running.kind == .countdown { Quiet(label: "+5") { model.timers.extend(running.id, minutes: 5) } }
                    Quiet(label: "stop", tint: Theme.ink) { model.timers.stop(running.id) }
                }
            } else if !task.done {
                Label("timer", systemImage: "timer").font(Theme.font(13.5)).foregroundStyle(Theme.faint)
                // Till it's due, first (a week away at most).
                if task.untilDeadline(at: now) != nil, let till = Format.till(task, now: now) {
                    Button { model.timer(task) } label: {
                        Label(till, systemImage: "flag").font(Theme.font(14)).foregroundStyle(Theme.ink)
                            .padding(.horizontal, 10).padding(.vertical, 3)
                            .background(Capsule().fill(Theme.selectionFocused))
                    }
                    .buttonStyle(.plain)
                    .help("runs out when it's due")
                }
                FlowRow(timerLengths) { minutes in
                    Button { model.timer(task, minutes: Double(minutes)) } label: {
                        Text(Format.minutes(minutes)).font(Theme.font(14)).foregroundStyle(Theme.ink)
                            .padding(.horizontal, 9).padding(.vertical, 3)
                            .background(Capsule().fill(minutes == task.duration && task.untilDeadline(at: now) == nil ? Theme.selectionFocused : Theme.field))
                    }
                    .buttonStyle(.plain)
                }
                HStack(spacing: 14) {
                    HStack(spacing: 6) {
                        Image(systemName: "keyboard").font(.system(size: 10.5)).foregroundStyle(Theme.faint)
                        PlainField(text: $timerText, placeholder: "how long", font: Theme.nsFont(14.5), onSubmit: startTyped)
                            .frame(width: 110, height: 18)
                    }
                    Quiet(label: "stopwatch", symbol: "stopwatch") { model.timer(task, stopwatch: true) }
                }
            }
        }
    }

    @ViewBuilder private var calendar: some View {
        let bridge = model.calendar
        if !task.done {
            HStack(spacing: 14) {
                if let link = task.event, link.follows {
                    let event = (bridge.events + bridge.further).first { $0.eventId == link.id && $0.calendarId == link.calendar }
                    Label("follows " + (event?.title ?? "an event"), systemImage: "link").font(Theme.meta).foregroundStyle(Theme.secondary).lineLimit(1)
                    Quiet(label: "let go") { bridge.letGo(task) }.help("the event stays on your calendar")
                } else if let link = task.event {
                    let name = bridge.calendars.first { $0.id == link.calendar }?.title.lowercased() ?? "google calendar"
                    Text("on " + name).font(Theme.meta).foregroundStyle(Theme.secondary)
                    Quiet(label: "take it off") { bridge.unblock(task) }
                } else {
                    Quiet(label: "add to google calendar", symbol: "calendar.badge.plus") { model.addToCalendar(task) }
                    if bridge.connected, task.duration != nil { Quiet(label: "find time") { bridge.schedule(task) } }
                }
            }
        }
    }

    // MARK: the rest

    private var footer: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 16) {
                Quiet(label: task.someday ? "out of ideas" : "to ideas", symbol: "lightbulb") { model.toggleSomeday([task.id]) }
                Spacer()
                Quiet(label: "delete", symbol: "trash", tint: Theme.late) { model.delete([task.id]) }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("added " + Format.day(Day.string(task.createdAt)) + (task.source.map { " from \($0)" } ?? ""))
                if let doneAt = task.doneAt, task.done { Text("done " + Format.day(Day.string(doneAt))) }
                HStack(spacing: 4) {
                    Text("id")
                    Text(task.id).textSelection(.enabled).foregroundStyle(Theme.secondary)
                    Quiet(label: "", symbol: "doc.on.doc", size: 11) { model.copyForAgent([task.id]) }
                        .help("copy for an agent: “toyl task \(task.id): \(task.title)”")
                }
            }
            .font(Theme.font(12.5))
            .foregroundStyle(Theme.faint)
        }
    }

    // MARK: saving

    /// What's typed, kept: slash words in it (a day, /pin, /idea, a timer) do that, and come out.
    private func commitTitle() {
        guard titleTouched else { title = model.snap.task(task.id)?.title ?? task.title; return }
        titleTouched = false
        let text = title.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { title = task.title; return }
        guard text != model.snap.task(task.id)?.title else { return }
        title = model.retitle(task.id, to: text) ?? task.title
    }

    private func commitNotes() {
        guard notes != task.notes else { return }
        var p = TaskPatch()
        p.notes = notes
        model.store.update(task.id, "notes", p)
    }

}

/// A menu's label: what's chosen, in the theme's face, with a small chevron.
struct MenuLabel: View {
    let text: String
    var faint = false

    var body: some View {
        HStack(spacing: 4) {
            Text(text).font(Theme.font(15)).foregroundStyle(faint ? Theme.faint : Theme.ink)
                .lineLimit(1).truncationMode(.tail)
            Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .medium)).foregroundStyle(Theme.faint)
        }
    }
}

/// One line of a task's sublist, to change in place.
struct SublistRow: View {
    @ObservedObject var model: AppModel
    let task: TaskModel
    let item: Subtask
    @Local private var text: String
    @Local private var hovering = false
    @Local private var typing = false

    init(model: AppModel, task: TaskModel, item: Subtask) {
        self.model = model
        self.task = task
        self.item = item
        _text = Local(initialValue: item.title)
    }

    var body: some View {
        HStack(spacing: 8) {
            // The task's colors, ring and fill.
            CheckCircle(done: item.done, size: 14, ring: model.ring(task), fill: model.fill(task))
                .onTapGesture { change { $0.done.toggle() } }
            PlainField(text: $text, font: Theme.nsFont(15), color: item.done ? Theme.nsSecondary : Theme.nsInk,
                       onSubmit: { save(); model.leaveTyping() },
                       onEscape: { text = item.title; model.leaveTyping() },
                       onBegin: { typing = true },
                       onEnd: { typing = false; save() })
                .frame(height: 19)
                .onChange(of: item.title) { _, title in if !typing { text = title } }
            if hovering {
                Quiet(label: "", symbol: "xmark", size: 10) {
                    var p = TaskPatch()
                    p.subtasks = task.subtasks.filter { $0.id != item.id }
                    model.store.update(task.id, "remove from sublist", p)
                }
                // Its words are a field, so it's dragged by this.
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.faint)
                    .frame(width: 16, height: 16)
                    .contentShape(Rectangle())
                    .toylDrag(model, "toyl-sub:\(task.id)|\(item.id)") { SidebarDragPreview(text: model.display(item.title)) }
                    .help("drag to move it")
            }
        }
        .onHover { hovering = $0 }
        .columnDrop(model, inset: 0, accepts: { Drag.kind($0) == "sub" }, reorders: { _ in true }) { items, spot in
            guard let first = items.first, let (source, moving) = Drag.pair(first) else { return false }
            let ids = task.subtasks.map(\.id)
            let next = ids.firstIndex(of: item.id).flatMap { $0 + 1 < ids.count ? ids[$0 + 1] : nil }
            model.moveSubtask(moving, from: source, to: task.id, before: spot == .below ? next : item.id)
            return true
        }
    }

    private func save() {
        let title = text.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty, title != item.title else { return }
        change { $0.title = title }
    }

    private func change(_ edit: (inout Subtask) -> Void) {
        var items = task.subtasks
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        edit(&items[index])
        var p = TaskPatch()
        p.subtasks = items
        model.store.update(task.id, "subtask", p)
    }
}

/// Several selected: what can be done to all of them at once.
struct ManyDetail: View {
    @ObservedObject var model: AppModel
    @Local private var tag = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("\(model.selection.count) tasks").font(Theme.font(21, bold: true)).padding(.top, 34)
            VStack(alignment: .leading, spacing: 9) {
                Quiet(label: "check them off", symbol: "checkmark.circle", tint: Theme.ink) { model.toggleSelected() }
                Quiet(label: "today", symbol: "sun.max") { model.setDue(Day.today()) }
                Quiet(label: "tomorrow", symbol: "sunrise") { model.setDue(Day.adding(1, to: Day.today())) }
                Quiet(label: "no date", symbol: "calendar.badge.minus") { model.setDue(nil) }
                Quiet(label: "pin", symbol: "pin") { model.togglePin() }
                Quiet(label: "to ideas", symbol: "lightbulb") { model.toggleSomeday() }
                Quiet(label: "copy for an agent", symbol: "doc.on.doc") { model.copyForAgent() }
                Quiet(label: "delete them", symbol: "trash", tint: Theme.late) { model.deleteSelected() }
            }
            Hairline()
            DetailRow(label: "list", icon: "list.bullet") {
                Menu {
                    ForEach(model.snap.sidebarOrder) { list in Button(model.display(list.displayName)) { model.move(Array(model.selection), to: list.id) } }
                } label: {
                    MenuLabel(text: "move to", faint: true)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize(horizontal: false, vertical: true)
            }
            DetailRow(label: "tags", icon: "number") {
                PlainField(text: $tag, placeholder: "tag", font: Theme.nsFont(14.5), onSubmit: {
                    let name = tag.trimmingCharacters(in: CharacterSet(charactersIn: "# ")).replacingOccurrences(of: " ", with: "-")
                    tag = ""
                    guard !name.isEmpty else { return }
                    model.store.update(Array(model.selection), "tag") { _ in var p = TaskPatch(); p.addTags = [name]; return p }
                })
                .frame(height: 18)
            }
            Spacer()
        }
        .padding(.horizontal, 22)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Nothing selected: today, in brief.
struct DayGlance: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let now = model.clock
        let today = Day.today(now)
        let snap = model.snap
        let open = snap.tasks.filter { !$0.done }
        let dueToday = open.filter { $0.due == today }.count
        let late = model.lateCount
        let inbox = open.filter { $0.listId == ListModel.inbox }.count
        let doneToday = snap.tasks.filter { $0.done && $0.doneAt.map { Day.string($0) == today } == true }.count
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(Format.longDay(today, now: now)).font(Theme.font(21, bold: true)).padding(.top, 34)
                VStack(alignment: .leading, spacing: 4) {
                    Label("\(dueToday) due today", systemImage: "sun.max")
                    if late > 0 { Label("\(late) late", systemImage: "clock") }
                    Label("\(inbox) in the inbox", systemImage: "tray")
                    if doneToday > 0 { Label("\(doneToday) done today", systemImage: "checkmark.circle") }
                }
                .font(Theme.font(15))
                .foregroundStyle(Theme.secondary)
                if model.calendar.showEvents {
                    let events = model.calendar.events(on: today).filter { $0.end > now || $0.allDay }
                    if !events.isEmpty {
                        Hairline()
                        Label("still to come", systemImage: "clock").font(Theme.font(13.5)).foregroundStyle(Theme.faint)
                        EventsStrip(events: events, now: now, compact: true).padding(.horizontal, -12)
                    } else if !model.calendar.connected {
                        Hairline()
                        Quiet(label: "connect google calendar", symbol: "calendar") { model.calendar.openSettings() }
                    }
                }
                Hairline()
                VStack(alignment: .leading, spacing: 5) {
                    Tip(key: "⌘N", words: "new task")
                    Tip(key: "⌘⌥X", words: "add from anywhere")
                    Tip(key: "?", words: "an idea")
                    Tip(key: "#cs", words: "list or tag")
                    Tip(key: "/timer", words: "start a timer")
                    Tip(key: "!", words: "pin")
                }
            }
            .padding(.horizontal, 22)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.never)
    }
}

/// A shortcut and what it does, in two columns.
struct Tip: View {
    let key: String
    let words: String

    var body: some View {
        HStack(spacing: 10) {
            Text(key).font(Theme.font(13.5)).foregroundStyle(Theme.secondary).frame(width: 52, alignment: .leading)
            Text(words).font(Theme.font(13.5)).foregroundStyle(Theme.faint)
        }
    }
}

/// Things laid out in a row, wrapping onto the next line as they run out of room.
struct FlowRow<Item: Hashable, Content: View>: View {
    let items: [Item]
    let content: (Item) -> Content

    init(_ items: [Item], @ViewBuilder content: @escaping (Item) -> Content) {
        self.items = items
        self.content = content
    }

    var body: some View {
        Flow(spacing: 5) { ForEach(items, id: \.self) { content($0) } }
    }
}

/// Marks a view in a `Flow` as what goes between two others (the gray line's "·"): it's shown only
/// with the one after it on the same line, so no line starts or ends with it.
struct FlowSeparator: LayoutValueKey { static let defaultValue = false }

struct Flow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(proposal.width ?? 300, subviews).size
    }


    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let laid = arrange(bounds.width, subviews)
        for index in subviews.indices {
            // A separator left out goes far off, unseen.
            let at = laid.spots[index].map { CGPoint(x: bounds.minX + $0.x, y: bounds.minY + $0.y) } ?? CGPoint(x: bounds.minX - 100_000, y: bounds.minY)
            subviews[index].place(at: at, proposal: ProposedViewSize(laid.sizes[index]))
        }
    }

    /// One's size: as it likes, but never wider than the line (a long one is cut short).
    private func size(_ view: LayoutSubview, within width: CGFloat) -> CGSize {
        let natural = view.sizeThatFits(.unspecified)
        guard natural.width > width, width > 0 else { return natural }
        return view.sizeThatFits(ProposedViewSize(width: width, height: natural.height))
    }

    /// Where each goes (nil for a separator left out), its size, and the room it all takes.
    private func arrange(_ width: CGFloat, _ subviews: Subviews) -> (spots: [CGPoint?], sizes: [CGSize], size: CGSize) {
        var spots = [CGPoint?](repeating: nil, count: subviews.count)
        let sizes = subviews.map { size($0, within: width) }
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0
        for index in subviews.indices {
            let size = sizes[index]
            if subviews[index][FlowSeparator.self] {
                // Shown only if it and what follows it fit on this line.
                guard index + 1 < subviews.count, x > 0 else { continue }
                let next = sizes[index + 1]
                if x + size.width + next.width > width {
                    x = 0; y += line + spacing; line = 0
                    continue
                }
            } else if x + size.width > width, x > 0 {
                x = 0; y += line + spacing; line = 0
            }
            spots[index] = CGPoint(x: x, y: y)
            x += size.width + spacing
            line = max(line, size.height)
        }
        return (spots, sizes, CGSize(width: width, height: y + line))
    }
}

/// When a task's due, picked as TickTick picks it: today, tomorrow, next week or next month in a
/// click; or a day typed as quick add reads one ("fri 5pm", "in 3d", "eow"); or a day in the month;
/// a time; a repeat. "clear" takes the day off. A day picked puts it away (`done`); moving through
/// the months saves nothing.
struct DuePicker: View {
    @ObservedObject var model: AppModel
    let task: TaskModel
    var done: () -> Void = {}
    @Local private var typed = ""
    @Local private var timeText: String

    init(model: AppModel, task: TaskModel, done: @escaping () -> Void = {}) {
        self.model = model
        self.task = task
        self.done = done
        _timeText = Local(initialValue: task.time.map(Format.time) ?? "")
    }

    /// A day as quick add reads it, so "next week" here is quick add's next week.
    private func read(_ words: String) -> (due: String?, time: String?, repeats: TodRepeat?) {
        let q = Quick.parse("x " + words, lists: [], weekStart: model.snap.weekStart)
        return (q.due ?? q.target, q.time, q.repeats)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 0) {
                quick("today", "sun.max", Day.today())
                quick("tomorrow", "sunrise", Day.adding(1, to: Day.today()))
                quick("next week", "calendar.badge.plus", read("next week").due)
                quick("next month", "moon", read("next month").due)
            }
            HStack(spacing: 6) {
                Image(systemName: "keyboard").font(.system(size: 10.5)).foregroundStyle(Theme.faint)
                PlainField(text: $typed, placeholder: "when", font: Theme.nsFont(14.5), onSubmit: takeTyped, onEnd: takeTyped)
                    .frame(height: 18)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 6).fill(Theme.field))
            MonthGrid(picked: task.due, weekStart: model.snap.weekStart) { day in
                var p = TaskPatch()
                p.due = .some(day)
                p.target = .some(nil)
                p.someday = false
                model.letGoOfFollowing(&p, task)
                model.store.update(task.id, "reschedule", p)
                done()
            }
            HStack(spacing: 6) {
                Image(systemName: "clock").font(.system(size: 11)).foregroundStyle(Theme.faint).frame(width: 14)
                PlainField(text: $timeText, placeholder: "time", font: Theme.nsFont(14.5), onSubmit: takeTime, onEnd: takeTime)
                    .frame(height: 18)
                if task.time != nil {
                    Quiet(label: "", symbol: "xmark", size: 11) {
                        timeText = ""
                        takeTime()
                    }
                    .help("no time")
                }
            }
            HStack(spacing: 6) {
                Image(systemName: "arrow.2.squarepath").font(.system(size: 11)).foregroundStyle(Theme.faint).frame(width: 14)
                Menu {
                    Button("never") { repeats(nil) }
                    ForEach(TodRepeat.allCases, id: \.self) { rule in Button(rule.phrase) { repeats(rule) } }
                } label: {
                    MenuLabel(text: task.repeats?.phrase ?? "no repeat", faint: task.repeats == nil)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                Spacer()
                if task.due != nil {
                    Quiet(label: "clear", size: 13) {
                        var p = TaskPatch()
                        p.due = .some(nil)
                        p.time = .some(nil)
                        model.letGoOfFollowing(&p, task)
                        model.store.update(task.id, "no date", p)
                        done()
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 260)
    }

    /// A day in one click, with its icon and its name under it.
    private func quick(_ name: String, _ symbol: String, _ due: String?) -> some View {
        Button {
            guard let due else { return }
            var p = TaskPatch()
            p.due = .some(due)
            p.target = .some(nil)
            p.someday = false
            model.letGoOfFollowing(&p, task)
            model.store.update(task.id, "reschedule", p)
            done()
        } label: {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 15))
                Text(name).font(Theme.font(11.5))
            }
            .foregroundStyle(due != nil && task.due == due ? Theme.accent : Theme.secondary)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(due.map { Format.longDay($0) } ?? name)
    }

    /// A day typed as quick add reads one; "none" takes it off. A time it doesn't say stays as it was.
    private func takeTyped() {
        let text = typed.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        var p = TaskPatch()
        if ["none", "no", "-"].contains(text.lowercased()) {
            p.due = .some(nil)
            p.time = .some(nil)
        } else if let time = Ops.time(text) ?? nil, TodQuick.read(text, now: Date(), weekStart: model.snap.weekStart).due == nil {
            // A time alone ("5pm"): the day it's due stays (today, if it has none).
            p.time = .some(time)
            if task.due == nil { p.due = .some(Day.today()) }
            p.someday = false
        } else {
            let said = read(text)
            guard said.due != nil || said.time != nil || said.repeats != nil else { return }
            p.due = .some(said.due ?? task.due ?? Day.today())
            p.target = .some(nil)
            if let time = said.time { p.time = .some(time) }
            if let rule = said.repeats { p.repeats = .some(rule) }
            p.someday = false
        }
        typed = ""
        model.letGoOfFollowing(&p, task)
        model.store.update(task.id, "reschedule", p)
        done()
    }

    /// The time typed ("5pm", "17:30"); nothing typed, no time. A time with no day is today's.
    private func takeTime() {
        guard let time = Ops.time(timeText) else { timeText = task.time.map(Format.time) ?? ""; return }
        guard time != task.time else { return }
        var p = TaskPatch()
        p.time = .some(time)
        if time != nil, task.due == nil { p.due = .some(Day.today()) }
        if time != nil { p.someday = false }
        model.letGoOfFollowing(&p, task)
        model.store.update(task.id, "time", p)
        timeText = time.map(Format.time) ?? ""
    }

    private func repeats(_ rule: TodRepeat?) {
        var p = TaskPatch()
        p.repeats = .some(rule)
        if rule != nil {
            if task.due == nil { p.due = .some(Day.today()) }
            p.someday = false
        }
        model.store.update(task.id, "repeat", p)
    }
}

/// A month to click a day in, in toyl's face and lower case: the month with ‹ ›, its days in whole
/// weeks (starting as the list's week does), today in gold, the day picked filled.
struct MonthGrid: View {
    let picked: String?
    let weekStart: Int
    let pick: (String) -> Void
    @Local private var shown: String

    init(picked: String?, weekStart: Int, pick: @escaping (String) -> Void) {
        self.picked = picked
        self.weekStart = weekStart
        self.pick = pick
        _shown = Local(initialValue: picked ?? Day.today())
    }

    var body: some View {
        let days = CalendarDays.month(of: shown, start: weekStart)
        let today = Day.today()
        VStack(spacing: 4) {
            HStack {
                Text(title).font(Theme.font(14, bold: true))
                Spacer()
                Quiet(label: "", symbol: "chevron.left", size: 12) { step(-1) }.help("the month before")
                Quiet(label: "", symbol: "chevron.right", size: 12) { step(1) }.help("the month after")
            }
            .padding(.bottom, 2)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 1) {
                ForEach(0..<7, id: \.self) { index in
                    Text(letters[(index + weekStart) % 7]).font(Theme.font(11.5)).foregroundStyle(Theme.faint)
                }
                ForEach(days, id: \.self) { day in
                    let inMonth = CalendarDays.isSameMonth(day, shown)
                    Button { pick(day) } label: {
                        Text(String(Int(day.suffix(2)) ?? 0))
                            .font(Theme.font(13.5, bold: day == picked))
                            .foregroundStyle(day == picked ? Color.white : day == today ? Theme.accent : inMonth ? Theme.ink : Theme.faint)
                            .frame(width: 26, height: 24)
                            .background(Circle().fill(day == picked ? Theme.accent : Color.clear).frame(width: 24, height: 24))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(Format.longDay(day))
                }
            }
        }
    }

    private let letters = ["s", "m", "t", "w", "t", "f", "s"]

    private var title: String {
        guard let date = Day.date(shown) else { return "" }
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate(shown.prefix(4) == Day.today().prefix(4) ? "MMMM" : "MMMMy")
        return formatter.string(from: date).lowercased()
    }

    private func step(_ months: Int) {
        guard let date = Day.date(String(shown.prefix(7)) + "-01"),
              let moved = Day.calendar.date(byAdding: .month, value: months, to: date) else { return }
        shown = Day.string(moved)
    }
}
