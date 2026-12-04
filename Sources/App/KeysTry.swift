import AppKit
import SwiftUI

/// `toyl __keys`: the window built off screen (never shown, nothing brought forward) and keys
/// pressed in it, the way the window's own key watcher takes them, checking what each one does:
/// Return to a new task, typing, adding, editing titles, the arrows, Escape, the sublist and the
/// + line, renaming, slash words. Only with a `TOYL_HOME` list. Prints each check; fails if any does.
/// `toyl __keys picture.png` also draws the window as "/list groceries" is being typed.
enum KeysTry {
    static func run(_ arguments: [String]) -> Int32 {
        guard !Paths.isReal else {
            FileHandle.standardError.write(Data("toyl: __keys needs TOYL_HOME\n".utf8))
            return 2
        }
        return MainActor.assumeIsolated { Run(arguments: arguments).go() }
    }

    @MainActor
    final class Run {
        let model: AppModel
        let window: NSWindow
        var quickEntries = 0
        var failed = 0
        let arguments: [String]

        init(arguments: [String]) {
            self.arguments = arguments
            let app = NSApplication.shared
            app.setActivationPolicy(.prohibited)
            NSApp.appearance = NSAppearance(named: .aqua)
            let store = Store()
            let timers = TimerEngine(store: store)
            let calendar = CalendarBridge(store: store)
            model = AppModel(store: store, timers: timers, calendar: calendar)
            model.place = .anytime
            model.showCalendar = false
            model.showInspector = false
            model.showTasks = true
            model.showSidebar = true
            let size = NSSize(width: 1180, height: 760)
            let view = NSHostingView(rootView: RootView(model: model).frame(width: size.width, height: size.height))
            view.frame = NSRect(origin: .zero, size: size)
            window = OffscreenWindow(contentRect: NSRect(origin: NSPoint(x: -30000, y: -30000), size: size),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
            window.contentView = view
            Keys.window = window
        }

        func spin(_ seconds: Double = 0.25) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

        func press(_ characters: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = []) {
            guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                                               timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                               context: nil, characters: characters, charactersIgnoringModifiers: characters,
                                               isARepeat: false, keyCode: code) else { return }
            // As the window's key watcher, then on to whoever has the keys (as the window sends it).
            if !model.listKey(event, in: window, quickEntry: { self.quickEntries += 1 }, requireKey: false) {
                if let responder = window.firstResponder, responder !== window { responder.keyDown(with: event) }
            }
            spin(0.12)
        }

        func type(_ text: String) { for ch in text { press(String(ch), ch == " " ? 49 : 0) } }
        func enter() { press("\r", 36) }
        func escape() { press("\u{1b}", 53) }
        func down() { press(String(UnicodeScalar(0xF701)!), 125) }
        func up() { press(String(UnicodeScalar(0xF700)!), 126) }
        func backspace() { press("\u{7f}", 51) }
        func tab() { press("\t", 48) }

        var typing: Bool { window.firstResponder is NSText }
        func field(_ name: String) -> InkField? { InkField.named(name) }
        func text(_ name: String) -> String { field(name)?.stringValue ?? "<no field>" }
        func task(_ title: String) -> TaskModel? { model.snap.tasks.first { $0.title == title } }

        func check(_ what: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
            if ok { print("✓ \(what)") } else { failed += 1; print("✗ \(what)  \(detail())") }
        }

        func go() -> Int32 {
            spin(1.0)
            check("nothing has the keys at first", !typing)

            // Return: a new task.
            enter()
            check("Return puts the caret in quick add", field("quick")?.hasKeys == true)
            type("buy milk tmrw")
            check("spaces type into quick add", text("quick") == "buy milk tmrw", text("quick"))
            enter()
            check("Return adds it", task("buy milk") != nil, model.snap.tasks.map(\.title).joined(separator: ", "))
            check("…due tomorrow", task("buy milk")?.due == Day.adding(1, to: Day.today()))
            check("…and stays for the next", field("quick")?.hasKeys == true && text("quick").isEmpty, "\(typing) '\(text("quick"))'")
            type("call mom")
            enter()
            check("a second one, straight after", task("call mom") != nil)
            check("…not editing the one just added", model.editing == nil && field("quick")?.hasKeys == true)
            tab()
            check("Tab with nothing to finish stays in quick add", field("quick")?.hasKeys == true)
            enter()
            check("Return with nothing typed goes back to the list", !typing)

            // Typing with nothing focused.
            type("r")
            check("a letter starts a new task", field("quick")?.hasKeys == true && text("quick") == "r", "'\(text("quick"))'")
            type("ead ch 3")
            check("…and the rest follows", text("quick") == "read ch 3", text("quick"))
            escape()
            check("Escape clears it", text("quick").isEmpty && field("quick")?.hasKeys == true)
            escape()
            check("Escape again lets go", !typing)

            // The arrows.
            escape()
            let visible = model.visible
            down()
            check("↓ selects the first task", model.selection == [visible.first?.id ?? "-"], "\(model.selection) \(visible.map(\.title))")
            down()
            check("↓ again, the next", visible.count < 2 || model.selection == [visible[1].id])
            up()
            check("↑ back", model.selection == [visible.first?.id ?? "-"])
            up()
            check("↑ from the first goes into quick add", field("quick")?.hasKeys == true && model.selection.isEmpty)
            down()
            check("↓ from quick add goes to the list", !typing && model.selection == [visible.first?.id ?? "-"])
            escape()
            check("Escape lets go of the selection", model.selection.isEmpty)

            // Editing a title (⌘E or a double-click).
            guard let milk = task("buy milk"), let mom = task("call mom") else { return finish() }
            model.select(milk.id)
            model.editing = milk.id
            spin(0.4)
            check("editing a title: the caret's in it", field("title")?.hasKeys == true, "\(typing)")
            check("…with the title in it", text("title") == "buy milk", text("title"))
            let range = field("title")?.currentEditor()?.selectedRange
            check("…caret at the end", range == NSRange(location: 8, length: 0), "\(String(describing: range))")
            type(" and eggs")
            enter()
            check("Return keeps the new title", model.snap.task(milk.id)?.title == "buy milk and eggs", model.snap.task(milk.id)?.title ?? "")
            check("…and lets go", !typing && model.editing == nil)
            enter()
            check("Return then starts a new task (not editing the selected one)", field("quick")?.hasKeys == true && model.editing == nil)
            escape()

            model.editing = milk.id
            spin(0.4)
            type("!")
            model.select(mom.id) // a click on another task
            model.leaveTyping()
            spin(0.4)
            check("clicking another task keeps what was typed", model.snap.task(milk.id)?.title == "buy milk and eggs!", model.snap.task(milk.id)?.title ?? "")

            model.editing = mom.id
            spin(0.4)
            type(" back")
            escape()
            check("Escape doesn't keep it", model.snap.task(mom.id)?.title == "call mom" && !typing)

            model.editing = mom.id
            spin(0.4)
            type("x")
            down()
            check("↓ while editing keeps it and moves on", model.snap.task(mom.id)?.title == "call momx" && !typing && model.editing == nil)

            // Space: the description.
            model.select(mom.id)
            let shown = model.showInspector
            type(" ")
            check("space shows the description", model.showInspector != shown)
            spin(0.4)
            if model.showInspector, let detail = field("detail-title") {
                detail.takeKeys()
                spin(0.1)
                type(" soon")
                var p = TaskPatch()
                p.notes = "changed elsewhere"
                model.store.update(mom.id, "notes", p)
                spin(0.4)
                check("a change elsewhere doesn't wipe a title being typed", text("detail-title") == "call momx soon", text("detail-title"))
                enter()
                check("Return in the description keeps it and lets go", model.snap.task(mom.id)?.title == "call momx soon" && !typing)
            } else {
                check("the description's title is there", false, "shown \(model.showInspector) selected \(model.selectedTask?.title ?? "none") place \(model.place)")
            }
            type(" ")
            check("space again hides it", model.showInspector == shown)

            // The + line under a list's heading.
            if !model.snap.lists.contains(where: { !$0.isSpecial && !$0.archived }) {
                _ = model.newList("school", rename: false, navigate: false)
                spin(0.3)
            }
            if let group = model.groups.first(where: { $0.listId != nil && $0.listId != ListModel.inbox }), let list = group.listId {
                withAnimation { model.addingTo = group.id }
                spin(0.5)
                check("+ under a heading: the caret's there", field("under")?.hasKeys == true, "\(typing)")
                type("essay draft")
                enter()
                check("…adds into that list", task("essay draft")?.listId == list, task("essay draft")?.listId ?? "none")
                check("…and stays for another", field("under")?.hasKeys == true && text("under").isEmpty)
                enter()
                spin(0.3)
                check("…Return with nothing typed closes it", model.addingTo == nil && !typing)
            } else {
                check("a list heading to add under", false)
            }

            // A task's sublist.
            withAnimation { model.addingSublist = mom.id }
            spin(0.5)
            check("adding to a sublist: the caret's there", field("sublist")?.hasKeys == true)
            type("find number")
            enter()
            check("…adds to it", model.snap.task(mom.id)?.subtasks.map(\.title) == ["find number"])
            escape()
            spin(0.3)
            check("…Escape closes it", model.addingSublist == nil && !typing)

            // Renaming a list.
            if let list = model.snap.lists.first(where: { !$0.isSpecial && !$0.archived }) {
                model.renaming = "list:" + list.id
                spin(0.5)
                let editor = field("rename")?.currentEditor()
                check("renaming: the caret's there with the name selected",
                      field("rename")?.hasKeys == true && editor?.selectedRange.length == (list.name as NSString).length, "\(String(describing: editor?.selectedRange))")
                type("hw")
                enter()
                spin(0.3)
                check("…typing replaces it and Return keeps it", model.snap.list(list.id)?.name == "hw", model.snap.list(list.id)?.name ?? "")
                check("…and lets go", !typing && model.renaming == nil)
            }

            // The filter.
            model.focusFilter += 1
            spin(0.3)
            type("milk")
            enter()
            check("Return in the filter goes to what it found", !typing && model.selection == [milk.id], "\(model.selection)")
            escape()
            model.filter = ""
            spin(0.2)

            // ⌫ never deletes (⌘⌫ does, from the menu bar).
            model.select(mom.id)
            backspace()
            spin(0.5)
            check("⌫ leaves what's selected alone", model.snap.task(mom.id) != nil && model.selection == [mom.id] && !typing,
                  "\(model.selection) \(typing)")
            model.deleteSelected()
            spin(0.5)

            // The page hidden: Return opens quick entry.
            model.showTasks = false
            spin(0.3)
            enter()
            check("Return with the page hidden opens quick entry", quickEntries == 1)
            model.showTasks = true
            spin(0.3)

            // Quick entry (⌘⌥X): the caret's there; ⌘Return adds and stays open; Return adds and closes.
            var closed = 0
            let entry = NSWindow(contentRect: NSRect(x: -30000, y: -29000, width: 640, height: 130), styleMask: [.titled],
                                 backing: .buffered, defer: false)
            entry.contentView = NSHostingView(rootView: QuickEntryView(model: model) { closed += 1 })
            spin(0.5)
            check("quick entry: the caret's there", entry.firstResponder is NSText)
            func pressIn(_ chars: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = []) {
                guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                                                   windowNumber: entry.windowNumber, context: nil, characters: chars,
                                                   charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code) else { return }
                // As the window sends it: key equivalents (⌘) to its views first, then to whoever has the keys.
                if flags.contains(.command), entry.contentView?.performKeyEquivalent(with: event) == true { spin(0.12); return }
                if !model.listKey(event, in: window, quickEntry: {}, requireKey: false) { entry.firstResponder?.keyDown(with: event) }
                spin(0.12)
            }
            for ch in "pay rent" { pressIn(String(ch), ch == " " ? 49 : 0) }
            pressIn("\r", 36, .command)
            check("…⌘Return adds and stays open", task("pay rent") != nil && closed == 0, "\(closed)")
            for ch in "water plants" { pressIn(String(ch), ch == " " ? 49 : 0) }
            pressIn("\r", 36)
            check("…Return adds and closes", task("water plants") != nil && closed == 1, "\(closed)")
            pressIn("/", 44)
            pressIn(String(UnicodeScalar(0xF701)!), 125)
            pressIn("\r", 36)
            check("quick entry: / opens the menu, ↓ Return takes a word", (entry.firstResponder as? NSTextView)?.string == "/sublist " && closed == 1,
                  "'\((entry.firstResponder as? NSTextView)?.string ?? "")' \(closed)")
            pressIn("\u{1b}", 53)

            // Slash words: something else made instead of a task.
            model.place = .anytime
            spin(0.3)
            enter()
            type("/sub")
            check("/sub: the words it could be show", Quick.commandsStarting(text("quick")).first?.word == "sublist")
            tab()
            check("…Tab finishes it", text("quick") == "/sublist ", "'\(text("quick"))'")
            escape()
            type("/list groceries")
            if let picture = arguments.first {
                spin(0.3)
                if let view = window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                    view.cacheDisplay(in: view.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: picture))
                }
            }
            enter()
            let groceries = model.snap.lists.first { $0.name == "groceries" }
            check("/list groceries makes the list, not a task", groceries != nil && task("/list groceries") == nil && task("groceries") == nil)
            check("…and goes there, still typing", model.place == .list(groceries?.id ?? "-") && field("quick")?.hasKeys == true, "\(model.place)")
            type("eggs")
            enter()
            check("…so the next goes into it", task("eggs")?.listId == groceries?.id)
            type("/project weekly shop")
            enter()
            check("/project makes one in the list you're in", groceries.flatMap { model.snap.list($0.id) }?.projects.map(\.name) == ["weekly shop"])
            type("/timer 15m")
            enter()
            check("/timer 15m alone: just a timer", model.timers.timers.contains { $0.taskId == nil && $0.label == "timer" } && task("/timer 15m") == nil)
            type("/group home")
            enter()
            check("/group makes a group of lists", model.snap.groups.contains { $0.name == "home" })
            type("/filter eggs")
            enter()
            check("/filter saves a filter and shows it", model.snap.filters.contains { $0.query == "eggs" } && { if case .filter = model.place { return true } else { return false } }())
            model.place = .anytime
            spin(0.3)
            enter()
            type("/list")
            enter()
            spin(0.5)
            check("/list alone: a new list, its name ready to type", model.renaming?.hasPrefix("list:") == true && field("rename")?.hasKeys == true, "\(String(describing: model.renaming))")
            type("books")
            enter()
            spin(0.3)
            check("…named", model.snap.lists.contains { $0.name == "books" })

            reordering()
            shorthand()
            slashMenu()
            steady()
            board()
            sublistEditing()
            newThings()
            pasteNote()
            markdownEdit()
            return finish()
        }

        /// The choosers (/due, /repeat, /move, /tag), checking off with subtasks and in progress,
        /// lists folded into lists and sublists inside sublists, and the journal.
        func newThings() {
            model.leaveTyping()
            model.addingTo = nil
            model.place = .inbox
            spin(0.3)
            // /due: the chooser shows for the word typed whole, and what's picked goes in as quick add reads it.
            check("/due typed: its chooser", Quick.picker(in: "essay /due")?.word == "due" && Quick.picker(in: "essay /due ")?.word == "due"
                  && Quick.picker(in: "essay /dues") == nil && Quick.picker(in: "a/due") == nil)
            let soon = Day.adding(10, to: Day.today()) ?? Day.today()
            let said = SlashChoice.day(soon).words(model)
            check("…a day picked reads back as that day", Quick.parse("essay " + said, lists: model.snap.lists, weekStart: model.snap.weekStart).due == soon, said)
            check("…and an unchosen word isn't left in the title", Quick.parse("essay /due", lists: model.snap.lists).title == "essay"
                  && Quick.edit("essay /repeat").title == "essay", Quick.parse("essay /due", lists: model.snap.lists).title)
            let t = model.store.add({ var x = TaskDraft(title: "chosen"); x.listId = ListModel.inbox; x.time = "15:00"; x.due = Day.today(); return x }())
            model.choose(.day(soon), for: t)
            model.choose(.repeats(.weekly), for: t)
            model.choose(.tag("reading"), for: t)
            spin(0.3)
            let chosen = model.snap.task(t)
            check("choosing on a title: the day (its time kept), the repeat, the tag", chosen?.due == soon && chosen?.time == "15:00"
                  && chosen?.repeats == .weekly && chosen?.hasTag("reading") == true, "\(String(describing: chosen))")
            // Checked off with subtasks: they're done too, and it's out of in progress.
            let list = model.newList("finish", rename: false, navigate: false)
            let w = model.store.add({ var x = TaskDraft(title: "with steps"); x.listId = list; x.subtasks = ["one", "two"]; return x }())
            model.toggleInProgress(w)
            spin(0.3)
            check("(in progress first)", model.snap.task(w).map(model.isInProgress) == true)
            model.store.toggle([w])
            spin(0.3)
            let done = model.snap.task(w)
            check("checked off: its subtasks done too, and out of in progress", done?.done == true && done?.subtasks.allSatisfy(\.done) == true
                  && done.map(model.isInProgress) == false, "\(String(describing: done?.subtasks))")
            // A list folded into another: a sublist of it, in its color, its sublists inside it.
            let big = model.newList("big", rename: false, navigate: false)
            let small = model.newList("small", rename: false, navigate: false)
            let inner = model.newProject(in: small, name: "inner", rename: false, navigate: false)
            let s1 = model.store.add({ var x = TaskDraft(title: "in small"); x.listId = small; return x }())
            let s2 = model.store.add({ var x = TaskDraft(title: "in inner"); x.listId = small; x.project = inner; return x }())
            // (Each change its own undo step: changes made in one go are one step.)
            spin(0.3)
            model.foldList(small, into: big)
            spin(0.4)
            let folded = model.snap.list(big)
            let made = folded?.projects.first { $0.name == "small" }
            check("a list dropped on a list: a sublist of it, with its tasks", model.snap.list(small) == nil && made != nil
                  && model.snap.task(s1)?.listId == big && model.snap.task(s1)?.project == made?.id, "\(folded?.projects.map(\.name) ?? [])")
            check("…its own sublists inside the new one", folded?.project(inner).flatMap { folded?.parent(of: $0) }?.id == made?.id
                  && model.snap.task(s2)?.project == inner)
            check("…in the list's color, a faint fill in their circles (inside ones take it too)", made?.color != nil
                  && folded?.fill(of: inner) == made?.color && model.fill(model.snap.task(s2)!) != nil)
            let other = model.newProject(in: big, name: "other", rename: false, navigate: false)
            spin(0.3)
            model.nestProject(other, in: big, under: inner)
            spin(0.3)
            check("nothing goes deeper than a sublist inside a sublist", model.snap.list(big)?.project(other)?.parent == made?.id,
                  "\(String(describing: model.snap.list(big)?.project(other)?.parent))")
            // The nesting, the sublist made, then the folding: one step each.
            for _ in 0..<3 {
                model.store.undoManager.undo()
                spin(0.2)
            }
            spin(0.4)
            check("…and ⌘z takes the folding back in one step", model.snap.list(small) != nil && model.snap.task(s1)?.listId == small,
                  "\(model.snap.lists.map(\.name))")
            // The journal: written, changed, deleted, and ⌘z.
            model.place = .journal
            spin(0.3)
            model.addJournal("a quiet day", day: Day.today(), importance: 0)
            spin(0.3)
            let entry = model.snap.journal.first { $0.text == "a quiet day" }
            check("the journal: a strip written for today", entry?.day == Day.today() && entry?.importance == 0)
            if let entry {
                model.updateJournal(entry.id, importance: 2)
                model.updateJournal(entry.id, day: Day.adding(-1, to: Day.today()))
                spin(0.3)
                let changed = model.snap.journal.first { $0.id == entry.id }
                check("…how much it matters, and another day", changed?.importance == 2 && changed?.day == Day.adding(-1, to: Day.today()))
                model.deleteJournal(entry.id)
                spin(0.3)
                check("…deleted", !model.snap.journal.contains { $0.id == entry.id })
                model.store.undoManager.undo()
                spin(0.3)
                check("…and ⌘z brings it back", model.snap.journal.contains { $0.id == entry.id })
            }
            check("the journal's writer takes Return and typing", field("journal") != nil)
            swipeTimer()
        }

        /// A soft swipe left opens a chooser for the timer's length; minutes typed there start one that long.
        func swipeTimer() {
            for timer in model.timers.timers { model.timers.stop(timer.id) }
            model.place = .inbox
            model.setView(.list, for: .inbox)
            let id = model.store.add({ var x = TaskDraft(title: "time me"); x.listId = ListModel.inbox; return x }())
            orderIn()
            spin(0.5)
            model.hoveredTask = id
            func scroll(_ phase: Int64, _ dx: Int32) -> NSEvent? {
                guard let made = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: dx, wheel3: 0) else { return nil }
                made.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
                made.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
                made.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: Int64(dx))
                return NSEvent(cgEvent: made)
            }
            if let began = scroll(1, 0) { _ = model.swiped(began) }
            // Which way pulls it left, from a small first move.
            for _ in 0..<2 { if let moved = scroll(2, 8) { _ = model.swiped(moved) } }
            let step: Int32 = (model.swipe?.offset ?? 0) < 0 ? 30 : -30
            for _ in 0..<6 { if let moved = scroll(2, step) { _ = model.swiped(moved) } }
            let offset = model.swipe?.offset ?? 0
            if let ended = scroll(4, 0) { _ = model.swiped(ended) }
            spin(0.6)
            check("a soft swipe left asks how long a timer", model.timerChooser == id && model.timers.timer(for: id) == nil,
                  "offset \(offset) chooser \(String(describing: model.timerChooser))")
            if let length = field("timer-length") {
                length.takeKeys()
                type("45")
                enter()
                spin(0.4)
                let made = model.timers.timer(for: id)
                check("…minutes typed there start a timer that long", made != nil && model.timerChooser == nil
                      && abs((made.map { $0.remaining(at: Date()) } ?? 0) - 45 * 60) < 90, "\(String(describing: made))")
            } else {
                check("…its minutes field", false, "no field")
            }
            // A task with a deadline: Return alone in the chooser runs a timer till then.
            let tomorrow = Day.adding(1, to: Day.today())
            let due = model.store.add({ var x = TaskDraft(title: "hand in"); x.listId = ListModel.inbox; x.due = tomorrow; x.time = "17:00"; return x }())
            model.timerChooser = due
            spin(0.5)
            if let length = field("timer-length") {
                length.takeKeys()
                enter()
                spin(0.4)
                let made = model.timers.timer(for: due)
                let left = model.snap.task(due)?.untilDeadline() ?? 0
                check("…with a deadline, Return alone runs till it", made != nil && left > 0
                      && abs((made.map { $0.remaining(at: Date()) } ?? 0) - left) < 90, "\(String(describing: made)) \(left)")
            } else {
                check("…the chooser for one with a deadline", false, "no field")
            }
            // Late: postponed to today (or tomorrow, once its time today's gone by), its time kept.
            let yesterday = Day.adding(-1, to: Day.today())
            let late = model.store.add({ var x = TaskDraft(title: "overdue"); x.listId = ListModel.inbox; x.due = yesterday; return x }())
            let lateAt = model.store.add({ var x = TaskDraft(title: "overdue at one"); x.listId = ListModel.inbox; x.due = yesterday; x.time = "00:00"; return x }())
            model.postpone([late, lateAt, due])
            spin(0.4)
            check("postpone takes late ones to today (or tomorrow), leaving the rest",
                  model.snap.task(late)?.due == Day.today() && model.snap.task(lateAt)?.due == Day.adding(1, to: Day.today())
                  && model.snap.task(lateAt)?.time == "00:00" && model.snap.task(due)?.due == tomorrow,
                  "\(String(describing: model.snap.task(late)?.due)) \(String(describing: model.snap.task(lateAt)?.due))")
            for timer in model.timers.timers { model.timers.stop(timer.id) }

            // Run out: as much more as is typed.
            let outId = model.store.add({ var x = TaskDraft(title: "runs out"); x.listId = ListModel.inbox; return x }())
            spin(0.3)
            if let out = model.snap.task(outId) { model.timers.start(task: out, minutes: 1.0 / 60) }
            let ringBy = Date().addingTimeInterval(6)
            while model.timers.ringing == nil, Date() < ringBy { spin(0.2) }
            spin(0.4)
            check("a timer that runs out asks how much more", model.timers.ringing != nil && field("more-time") != nil)
            if let more = field("more-time") {
                window.makeFirstResponder(more)
                spin(0.1)
                type("20")
                enter()
                spin(0.4)
            }
            let again = model.timers.timer(for: outId)
            check("…and \"20\" there runs it 20 minutes more", model.timers.ringing == nil
                  && abs((again?.remaining(at: Date()) ?? 0) - 1200) < 30 && !typing,
                  "\(String(describing: again?.remaining(at: Date()))) \(model.timers.ringing != nil) \(typing)")
            for timer in model.timers.timers { model.timers.stop(timer.id) }
            window.orderOut(nil)
        }

        /// A task in a sublist: a click on its title, typing, then Return (or a click on another task)
        /// keeps what was typed. Folding its heading and opening it again shows its tasks as before.
        func sublistEditing() {
            model.leaveTyping()
            model.addingTo = nil
            model.selection = []
            let list = model.newList("probe", rename: false, navigate: false)
            let project = model.newProject(in: list, name: "essays", rename: false, navigate: false)
            func add(_ title: String) -> String {
                model.store.add({ var x = TaskDraft(title: title); x.listId = list; x.project = project; return x }())
            }
            let a = add("draft one"), b = add("draft two")
            model.place = .list(list)
            model.setGroup(.project, for: model.place)
            model.setView(.list, for: model.place)
            spin(0.5)
            func titlePoint(_ id: String) -> NSPoint? {
                model.editing = id
                spin(0.4)
                guard let title = field("title") else { return nil }
                let point = title.convert(NSPoint(x: title.bounds.minX + 500, y: title.bounds.midY), to: nil)
                escape()
                spin(0.3)
                return point
            }
            guard let pointA = titlePoint(a), let pointB = titlePoint(b) else { return check("a sublist's task: its title to click", false) }
            orderIn()
            // (The mouse's let go of first, waiting in the queue: a text field that takes the press
            // follows the mouse till it's let go. Taken by nothing, it's sent after.)
            func mousePress(_ point: NSPoint, _ count: Int, to send: (NSEvent) -> Void) {
                func mouse(_ type: NSEvent.EventType) -> NSEvent? {
                    NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                       windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: count, pressure: 1)
                }
                guard let down = mouse(.leftMouseDown), let up = mouse(.leftMouseUp) else { return }
                NSApp.postEvent(up, atStart: false)
                send(down)
                if let waiting = NSApp.nextEvent(matching: .leftMouseUp, until: Date(), inMode: .default, dequeue: true) { send(waiting) }
            }
            func click(at point: NSPoint) {
                mousePress(point, 1) { window.sendEvent($0) }
                spin(0.5)
            }
            click(at: pointA)
            check("a sublist's task: a click edits its title", model.editing == a && field("title")?.hasKeys == true, "\(String(describing: model.editing))")
            // While it's typed in, a right-click offers the task's three things, not the text's menu.
            if let editor = field("title")?.currentEditor() as? NSTextView,
               let right = NSEvent.mouseEvent(with: .rightMouseDown, location: pointA, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                let titles = editor.menu(for: right)?.items.map(\.title) ?? []
                check("…a right-click while typing: add subtask, duplicate, delete", titles == ["add subtask", "duplicate", "delete"], "\(titles)")
            }
            type(" x")
            enter()
            spin(0.3)
            check("…and Return keeps what was typed", model.snap.task(a)?.title == "draft one x", model.snap.task(a)?.title ?? "")
            click(at: pointB)
            type(" y")
            click(at: pointA)
            spin(0.3)
            check("…a click on another task keeps it too", model.snap.task(b)?.title == "draft two y", model.snap.task(b)?.title ?? "")
            escape()
            spin(0.3)
            // A double-click on a task with the calendar open: the calendar shows its day.
            var due = TaskPatch()
            let day = Day.adding(9, to: Day.today()) ?? Day.today()
            due.due = .some(day)
            model.store.update(a, "due", due)
            model.showCalendar = true
            spin(0.6)
            if let point = titlePoint(a) {
                model.watchKeys(in: window) {}
                // (Off screen nothing's hovered: as the pointer over it would say.)
                model.hoveredTask = a
                for count in [1, 2] {
                    mousePress(point, count) { NSApp.sendEvent($0) }
                    spin(0.3)
                }
                spin(0.4)
                check("a double-click on a task, the calendar open: its day shows there", model.shownDay == day && model.editing == nil,
                      "\(model.shownDay) \(String(describing: model.editing))")
                // The title already open: a double-click selects a word, the calendar stays where it is.
                model.showDay(Day.today())
                model.editing = a
                spin(0.5)
                // (On its first word: the point above is past the words' end.)
                let word = NSPoint(x: point.x - 488, y: point.y)
                func mouse(_ type: NSEvent.EventType, _ count: Int) -> NSEvent? {
                    NSEvent.mouseEvent(with: type, location: word, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                       windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: count, pressure: 1)
                }
                for count in [1, 2] {
                    mousePress(word, count) { NSApp.sendEvent($0) }
                    spin(0.3)
                }
                spin(0.4)
                check("a double-click in a title being typed: the calendar stays, the title stays open", model.shownDay == Day.today() && model.editing == a,
                      "\(model.shownDay) \(String(describing: model.editing))")
                // (Off screen the window hands clicks to the list, not the field: the text's given them itself.)
                if let editor = field("title")?.currentEditor() as? NSTextView, let down = mouse(.leftMouseDown, 2), let up = mouse(.leftMouseUp, 2) {
                    NSApp.postEvent(up, atStart: false)
                    editor.mouseDown(with: down)
                    spin(0.2)
                    check("…and the double-click selects a word", editor.selectedRange().length > 0, "\(editor.selectedRange())")
                }
                escape()
                spin(0.3)
            }
            model.showCalendar = false
            escape()
            spin(0.3)
            model.selection = []
            spin(0.3)
            if let heading = model.groups.first(where: { $0.projectId == project }), let before = shot() {
                model.fold(heading)
                spin(0.6)
                model.fold(heading)
                spin(0.8)
                if let after = shot() {
                    let (rows, _) = moved(before, after, outside: -10 ... -5)
                    picture("fold-reopened")
                    check("a heading folded and opened again shows its tasks as before", rows == 0 && model.visible.contains { $0.id == a }, "\(rows) rows differ")
                }
            }
            window.orderOut(nil)
        }

        /// A list as a board (kanban): a column for each sublist, tasks moved between them, ← →;
        /// done ones at their column's foot (in a list, under "done"); folding lets go; a delete's
        /// undo; a task dragged under a day's heading takes that day.
        func board() {
            func right() { press(String(UnicodeScalar(0xF703)!), 124) }
            func left() { press(String(UnicodeScalar(0xF702)!), 123) }
            model.addingTo = nil
            model.leaveTyping()
            let list = model.newList("board", rename: false, navigate: false)
            let first = model.newProject(in: list, name: "first", rename: false, navigate: false)
            let second = model.newProject(in: list, name: "second", rename: false, navigate: false)
            func add(_ title: String, _ project: String?) -> String {
                model.store.add({ var x = TaskDraft(title: title); x.listId = list; x.project = project; return x }())
            }
            let loose = add("loose one", nil), a = add("in first", first), b = add("in second", second)
            model.place = .list(list)
            model.setGroup(.project, for: model.place)
            model.setView(.kanban, for: model.place)
            spin(0.5)
            check("kanban: a column for each sublist, the loose ones first",
                  model.onBoard && model.groups.map(\.id) == ["loose:" + list, "project:" + first, "project:" + second], "\(model.groups.map(\.id))")
            model.selection = []
            right()
            check("→ with nothing selected: the first column's first", model.selection == [loose], "\(model.selection)")
            right()
            check("→ the next column", model.selection == [a])
            right(); right()
            check("→ stops at the last column", model.selection == [b])
            left()
            check("← back a column", model.selection == [a])
            down()
            check("↓ keeps to its column (the last in it stays)", model.selection == [a], "\(model.selection)")
            // "no sublist" folded on the board: back in the list (where it has no heading), its tasks still show.
            if let looseColumn = model.groups.first(where: { $0.id == "loose:" + list }) {
                model.fold(looseColumn)
                spin(0.2)
                check("a board's column folds", !model.visible.contains { $0.id == loose })
                model.setView(.list, for: model.place)
                spin(0.3)
                check("…but in the list, with no heading to open it, its tasks show", model.visible.contains { $0.id == loose })
                model.setView(.kanban, for: model.place)
                if let again = model.groups.first(where: { $0.id == "loose:" + list }) { model.fold(again) }
                spin(0.2)
            }
            model.selection = []
            if let column = model.groups.first(where: { $0.projectId == second }) {
                _ = model.drop(["toyl:" + a], list: list, section: column.sectionId, before: nil, project: .some(second))
                spin(0.3)
                check("dropped on another column, it joins that sublist", model.snap.task(a)?.project == second)
                model.store.undoManager.undo()
                spin(0.3)
                check("…one ⌘z takes it back", model.snap.task(a)?.project == first && model.snap.task(a)?.listId == list)
            }
            _ = model.drop(["toyl:" + b], list: list, section: nil, before: nil, project: .some(nil))
            spin(0.3)
            check("dropped on no sublist's column, it leaves its sublist", model.snap.task(b)?.project == nil && model.snap.task(b)?.listId == list)
            model.place = .inbox
            spin(0.2)
            check("the board is that list's alone", !model.onBoard)
            model.place = .list(list)
            spin(0.2)
            check("…and it's still a board when it's back", model.onBoard)
            model.store.toggle([loose])
            model.showDone = true
            spin(0.4)
            check("kanban: done ones at the foot of their column", model.groups.first?.tasks.last?.id == loose, "\(model.groups.first?.tasks.map(\.title) ?? [])")
            model.setView(.list, for: model.place)
            spin(0.4)
            check("a list: done ones together under “done”, at the bottom", model.groups.last?.id == "done" && model.groups.last?.tasks.map(\.id) == [loose],
                  "\(model.groups.map(\.id))")
            model.showDone = false
            model.select(a)
            let firstHeading = model.groups.first { $0.projectId == first }
            if let firstHeading { model.fold(firstHeading) }
            spin(0.3)
            check("folding a heading lets go of what's under it", !model.selection.contains(a) && model.anchor != a)
            if let firstHeading { model.fold(firstHeading) }
            // A sublist inside "first": folding "first" hides it too, heading and all; opened, all's back.
            let inner = model.newProject(in: list, name: "inner", rename: false, navigate: false)
            model.nestProject(inner, in: list, under: first)
            let deep = add("deep one", inner)
            spin(0.3)
            if let outer = model.groups.first(where: { $0.projectId == first }), let nested = model.groups.first(where: { $0.projectId == inner }) {
                check("a sublist inside one sits under it", nested.parent == outer.id && nested.depth == 2, "\(String(describing: nested.parent))")
                model.fold(outer)
                spin(0.3)
                check("…folding the outer one hides the inner one's heading and tasks", model.isTucked(nested) && !model.visible.contains { $0.id == deep })
                model.fold(outer)
                spin(0.3)
                check("…and opening it brings them back", !model.isTucked(nested) && model.visible.contains { $0.id == deep } && model.visible.contains { $0.id == a })
            }
            // In all, the list's sublists are subheadings under its heading; folded, it hides them all.
            model.place = .anytime
            spin(0.4)
            if let head = model.groups.first(where: { $0.id == "list:" + list }) {
                let under = model.inside(head).map(\.id)
                check("all: a list's sublists are subheadings under it", under == ["project:" + first, "project:" + inner, "project:" + second]
                      && head.tasks.map(\.id) == [b], "\(under) \(head.tasks.map(\.title))")
                model.fold(head)
                spin(0.3)
                check("…folding the list hides its sublists too", !model.visible.contains { [a, b, deep].contains($0.id) } && model.inside(head).allSatisfy(model.isTucked))
                model.fold(head)
                spin(0.3)
                check("…and opening it brings every one back", [a, b, deep].allSatisfy { id in model.visible.contains { $0.id == id } })
                model.setView(.kanban, for: model.place)
                spin(0.3)
                let column = model.boardColumns.first { $0.head.id == head.id }
                check("all's board: the sublists are subheadings in the list's column, not columns",
                      column?.inside.map(\.id) == under && !model.boardColumns.contains { $0.head.id.hasPrefix("project:") }, "\(model.boardColumns.map(\.head.id))")
                model.setView(.list, for: model.place)
            }
            model.place = .list(list)
            model.setView(.kanban, for: model.place)
            spin(0.3)
            check("a list's board: the sublist inside one is a subheading in its column",
                  model.boardColumns.first { $0.head.projectId == first }?.inside.map(\.projectId) == [inner], "\(model.boardColumns.map { ($0.head.id, $0.inside.map(\.id)) })")
            model.setView(.list, for: model.place)
            // In a list, nothing picked: the description is the list's own settings.
            let wasShowing = model.showInspector
            model.showInspector = true
            model.selection = []
            spin(0.4)
            check("a list open, nothing picked: its settings in the description", field("list-name")?.stringValue == "board",
                  field("list-name")?.stringValue ?? "no field")
            model.select(a)
            spin(0.3)
            check("…a task picked: that task's", field("list-name") == nil && field("detail-title") != nil)
            model.showListSettings()
            spin(0.3)
            check("…a click on the open list: the list's again", model.selection.isEmpty && field("list-name") != nil)
            model.showInspector = wasShowing
            model.store.change("x") { $0.deleteTask(deep) }
            spin(0.3)
            model.selection = [a]
            model.deleteSelected()
            spin(0.3)
            check("a delete says so, with undo", model.snap.task(a) == nil && model.banner == "deleted" && model.bannerUndo != nil)
            model.undoFromBanner()
            spin(0.3)
            check("…which brings it back", model.snap.task(a) != nil && model.banner == nil)
            // Grouped by day: dragged under a day's heading, it takes that day (keeping its time).
            let soon = Day.adding(2, to: Day.today()) ?? Day.today()
            let c = model.store.add({ var x = TaskDraft(title: "on that day"); x.listId = list; x.due = soon; return x }())
            var timed = TaskPatch()
            timed.due = .some(Day.today())
            timed.time = .some("15:00")
            model.store.update(a, "time", timed)
            model.place = .anytime
            model.setGroup(.day, for: .anytime)
            let sortBefore = model.sortMode(.anytime)
            spin(0.4)
            if let day = model.groups.first(where: { $0.tasks.contains { $0.id == c } }) {
                model.reorder([a], in: day, before: nil, byHand: false)
                spin(0.3)
                check("dragged under a day's heading, it takes that day", model.snap.task(a)?.due == soon && model.snap.task(a)?.time == "15:00",
                      "\(model.snap.task(a)?.due ?? "none")")
            } else {
                check("a day's heading to drag under", false, "\(model.groups.map(\.id))")
            }
            if let none = model.groups.first(where: { $0.id == "day:~none" }) {
                model.reorder([a], in: none, before: nil, byHand: false)
                spin(0.3)
                check("…under “no date”, it's undated", model.snap.task(a)?.due == nil && model.snap.task(a)?.time == nil)
            }
            check("…and the sort's left as it was", model.sortMode(.anytime) == sortBefore)
            // A drop line can't be taken once the mouse is up (a late word after a drop), and a drag's
            // end lets go of any there is.
            DropLine.shared.take(UUID())
            check("no drop line with the mouse up", DropLine.shared.owner == nil)
            let ends = DropLine.shared.ended
            DropLine.shared.end()
            check("…and a drag's end tells every drop target", DropLine.shared.ended == ends + 1 && DropLine.shared.owner == nil)
            model.setGroup(.list, for: .anytime)
            // In today: a late one dragged onto the top of today's first is due today (not let go where it was).
            let late = model.store.add({ var x = TaskDraft(title: "late one"); x.listId = list; x.due = Day.adding(-2, to: Day.today()); return x }())
            let t1 = model.store.add({ var x = TaskDraft(title: "today one"); x.listId = list; x.due = Day.today(); return x }())
            model.place = .today
            spin(0.4)
            if let todays = model.groups.first(where: { $0.id == "today" }), let top = todays.tasks.first?.id {
                model.reorder([late], in: todays, before: top)
                spin(0.3)
                check("today: a late one dragged onto today's first is due today", model.snap.task(late)?.due == Day.today(),
                      "\(model.snap.task(late)?.due ?? "none") \(t1)")
            }
        }

        /// "/" opens a menu of slash words under the field: ↑ ↓ pick, Return or Tab or a click takes
        /// one, Escape puts it away.
        func slashMenu() {
            model.place = .inbox
            model.addingTo = nil
            spin(0.3)
            let every = Quick.slashMenu("/")?.words.map(\.word) ?? []
            check("/ at the start: what a line makes, then days", Array(every.prefix(9)) == ["list", "sublist", "group", "filter", "event", "timer", "stopwatch", "pin", "idea"]
                  && every.contains("nextfri") && every.last == "endofmonth", "\(every)")
            let after = Quick.slashMenu("essay /")?.words.map(\.word) ?? []
            check("…after a task's words, days first, then what goes on a task", after.first == "today" && Array(after.suffix(4)) == ["timer", "stopwatch", "pin", "idea"], "\(after)")
            let next = Quick.slashMenu("essay /next")?.words ?? []
            check("/next: next week, next fri, next month…", next.map(\.word).contains("nextfri") && next.map(\.word).contains("nextweek") && next.map(\.word).contains("nextmonth")
                  && next.allSatisfy { $0.says.hasPrefix("due ") }, "\(next.map { $0.word + " " + $0.says })")

            // Days said as slash words, read the same as in words.
            let lists = model.snap.lists, week = model.snap.weekStart
            func read(_ line: String) -> Quick { Quick.parse(line, lists: lists, weekStart: week) }
            func same(_ slash: String, _ words: String) -> Bool {
                let a = read("essay " + slash), b = read("essay " + words)
                return a.due != nil && a.due == b.due && a.time == b.time && a.title == "essay"
            }
            check("/nextfri, /nextweek, /nextmonth", same("/nextfri", "next fri") && same("/nextweek", "next week") && same("/nextmonth", "next month"),
                  "\(read("essay /nextfri")) \(read("essay next fri"))")
            check("/today, /tomorrow, /tmr, /fri, /weekend", same("/today", "today") && same("/tomorrow", "tomorrow") && same("/tmr", "tomorrow")
                  && same("/fri", "fri") && same("/weekend", "weekend"))
            check("/endofweek, /endofmonth, /eow", same("/endofweek", "by end of the week") && same("/endofmonth", "by end of the month") && same("/eow", "by end of the week"))
            check("/in3d, /in2w, /dec5, /fri5pm", same("/in3d", "in 3 days") && same("/in2w", "in 2 weeks") && same("/dec5", "dec 5") && same("/fri5pm", "fri 5pm"))
            check("a time after a slash day: that day's time (quick add)", same("/fri 5pm", "fri 5pm") && same("/tomorrow at 3:30pm", "tomorrow at 3:30pm"))
            let changed = Quick.edit("essay /fri 5pm", weekStart: week), plain = Quick.edit("essay /fri 5 things", weekStart: week)
            check("…and in a title being changed", changed.title == "essay" && changed.due == read("essay fri").due && changed.time == "17:00"
                  && plain.title == "essay 5 things" && plain.time == nil, "\(changed.title) \(String(describing: changed.time)) · \(plain.title)")
            check("/nextfri first on the line: still a task, due then", read("/nextfri essay").title == "essay" && read("/nextfri essay").due == read("essay next fri").due
                  && Quick.command("/nextfri essay", lists: lists) == nil)
            check("a slash word that isn't a day stays as typed", read("fix /etc/hosts").title == "fix /etc/hosts" && read("essay /foo").title == "essay /foo"
                  && read("essay /foo").due == nil, "\(read("essay /foo").title)")
            check("the menu shows 8 at most", SlashMenu.height(30) == 8 * SlashMenu.rowHeight + SlashMenu.inset * 2 + SlashMenu.moreHeight
                  && SlashMenu.first(picked: 0, count: 30) == 0 && SlashMenu.first(picked: 29, count: 30) == 22)
            check("…none for a slash in a word or a link", Quick.slashMenu("read a/b") == nil && Quick.slashMenu("see https://x.com/a") == nil
                  && Quick.slashMenu("/list") == nil && Quick.slashMenu("/list ") == nil)
            enter()
            type("/")
            spin(0.3)
            picture("slash-menu")
            // The menu's own window, drawn.
            if let folder = ProcessInfo.processInfo.environment["TOYL_PICTURES"], let view = window.childWindows?.first?.contentView,
               let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("slash-menu-window.png"))
            }
            down()
            down()
            check("↓ in the menu doesn't leave quick add", field("quick")?.hasKeys == true)
            enter()
            check("↓ ↓ Return takes the third word", text("quick") == "/group ", "'\(text("quick"))'")
            escape()
            type("/")
            up()
            tab()
            check("↑ goes round to the last, Tab takes it", text("quick") == "/endofmonth ", "'\(text("quick"))'")
            escape()
            type("/")
            escape()
            check("Escape puts the menu away and keeps the /", text("quick") == "/" && field("quick")?.hasKeys == true, "'\(text("quick"))'")
            down()
            check("…so ↓ goes to the list again", !typing)
            enter()
            escape()
            type("essay /p")
            enter()
            check("after words: Return takes /pin", text("quick") == "essay /pin ", "'\(text("quick"))'")
            enter()
            check("…and Return again adds it, pinned", task("essay")?.pinned == true, "\(String(describing: task("essay")))")
            type("read ch 4 /nextf")
            enter()
            check("/nextf: Return takes /nextfri", text("quick") == "read ch 4 /nextfri ", "'\(text("quick"))'")
            enter()
            check("…and it's added due next friday", task("read ch 4")?.due == read("x next fri").due && task("read ch 4") != nil,
                  "\(String(describing: task("read ch 4")?.due))")

            // A click on a word in the menu, over the list under it.
            orderIn()
            type("/")
            spin(0.4)
            if let quick = field("quick") {
                let box = quick.convert(quick.bounds, to: nil)
                // The second word: under the field's box (9 below the field), the menu's gap (6), its
                // inset (5), half a row, and a row.
                let point = NSPoint(x: box.minX + 60, y: box.minY - 9 - 6 - SlashMenu.inset - SlashMenu.rowHeight * 1.5)
                // As the window server does: to the window that's topmost at that spot (the menu's own).
                let onScreen = window.convertPoint(toScreen: point)
                let target = (window.childWindows ?? []).first { $0.frame.contains(onScreen) } ?? window
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    if let event = NSEvent.mouseEvent(with: type, location: target.convertPoint(fromScreen: onScreen), modifierFlags: [],
                                                      timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: target.windowNumber,
                                                      context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                        target.sendEvent(event)
                    }
                }
                spin(0.5)
                check("a click on a word in the menu takes it (over the list)", target !== window && text("quick") == "/sublist " && field("quick")?.hasKeys == true,
                      "'\(text("quick"))' \(typing) menu window: \(target !== window) children \((window.childWindows ?? []).map { "\($0.frame) \($0.isVisible)" })")
                check("…and the menu goes", window.childWindows?.contains { $0.isVisible } != true)
            }
            escape()
            escape()
            window.orderOut(nil)

            // The + line under a heading has it too.
            if let group = model.groups.first(where: { $0.listId != nil }) {
                withAnimation { model.addingTo = group.id }
                spin(0.5)
                type("/sub")
                tab()
                check("the + line: Tab takes the word", text("under") == "/sublist ", "'\(text("under"))'")
                escape()
                spin(0.3)
            }
        }

        /// TickTick's shorthand for days, and what's shaded as it's typed.
        func shorthand() {
            let lists = model.snap.lists
            let week = model.snap.weekStart
            func read(_ line: String) -> Quick { Quick.parse(line, lists: lists, weekStart: week) }
            func same(_ short: String, _ long: String) -> Bool {
                let a = read("pay rent " + short), b = read("pay rent " + long)
                return a.due != nil && a.due == b.due && a.time == b.time && a.title == "pay rent"
            }
            let today = Day.today()
            check("td: today", read("pay rent td").due == today && read("pay rent td").title == "pay rent", "\(read("pay rent td"))")
            check("tdy, eod: today", same("tdy", "today") && same("eod", "today"))
            check("tmr, 2moro: tomorrow", same("tmr", "tomorrow") && same("2moro", "tomorrow"))
            check("yd: yesterday", read("send report yd").due == Day.adding(-1, to: today) && read("send report yd").title == "send report",
                  "\(read("send report yd"))")
            check("yesterday 3pm", read("call back yesterday 3pm").due == Day.adding(-1, to: today) && read("call back yesterday 3pm").time == "15:00")
            check("nw, nxt wk: next week", same("nw", "next week") && same("nxt wk", "next week"))
            check("nm: next month", same("nm", "next month"))
            check("eow, eom: the end of the week, the month", same("eow", "by end of the week") && same("eom", "by end of the month"))
            check("wknd: the weekend", same("wknd", "weekend"))
            check("nxt fri", same("nxt fri", "next fri"))
            check("in 3d, in 2w, in 3mo", same("in 3d", "in 3 days") && same("in 2w", "in 2 weeks") && same("in 3mo", "in 3 months"))
            check("td 5pm", read("gym td 5pm").due == today && read("gym td 5pm").time == "17:00")
            check("TD Bank, NW corner: as typed", read("TD Bank statement").due == nil && read("NW corner shelf").due == nil
                  && read("TD Bank statement").title == "TD Bank statement")
            check("words with td inside stay", read("std form").due == nil && read("tdx").due == nil && read("#td").due == nil)

            let line = "buy milk tmr #shop"
            let marks = Quick.marks(in: line, read: read(line))
            check("what's read is shaded, as one", marks == [NSRange(location: 9, length: 9)], "\(marks)")
            let late = "essay fri 5pm // the outline"
            check("…not the title, not the notes", Quick.marks(in: late, read: read(late)) == [NSRange(location: 6, length: 7)],
                  "\(Quick.marks(in: late, read: read(late)))")
            check("…and nothing when nothing's read", Quick.marks(in: "TD bank", read: read("TD bank")).isEmpty)

            // Typed into quick add, the shading's in the words.
            model.place = .inbox
            spin(0.3)
            enter()
            type("buy milk td 5pm #home")
            spin(0.3)
            picture("shading")
            let storage = (field("quick")?.currentEditor() as? NSTextView)?.textStorage
            let shaded = storage.map { $0.length >= 21 ? $0.attribute(.backgroundColor, at: 9, effectiveRange: nil) != nil && $0.attribute(.backgroundColor, at: 2, effectiveRange: nil) == nil : false } ?? false
            check("typing td shades it in quick add", shaded)
            escape()
            escape()
        }

        // MARK: changing words in place

        /// Clicks only reach a window that's in: this one goes in see-through, takes no real clicks,
        /// and goes back off screen (ordering it in pulls it onto the screen).
        func orderIn() {
            window.alphaValue = 0
            window.ignoresMouseEvents = true
            window.orderFrontRegardless()
            window.setFrameOrigin(NSPoint(x: -30000, y: -30000))
            spin(0.3)
        }

        /// With `TOYL_PICTURES` set to a folder, the window drawn there as `name`.png.
        func picture(_ name: String) {
            guard let folder = ProcessInfo.processInfo.environment["TOYL_PICTURES"], let rep = shot() else { return }
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
        }

        /// The window drawn, as pixels.
        func shot() -> NSBitmapImageRep? {
            guard let view = window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
            view.cacheDisplay(in: view.bounds, to: rep)
            return rep
        }

        /// The dark pixels in `rect` (points, from the window's top-left): their bounds, in points.
        func ink(_ rep: NSBitmapImageRep, in rect: NSRect) -> NSRect? {
            guard let data = rep.bitmapData, let view = window.contentView else { return nil }
            let scale = CGFloat(rep.pixelsWide) / view.bounds.width
            let step = rep.bitsPerPixel / 8
            var minX = Int.max, minY = Int.max, maxX = -1, maxY = -1
            let x0 = max(0, Int(rect.minX * scale)), x1 = min(rep.pixelsWide, Int(rect.maxX * scale))
            let y0 = max(0, Int(rect.minY * scale)), y1 = min(rep.pixelsHigh, Int(rect.maxY * scale))
            guard x0 < x1, y0 < y1 else { return nil }
            for y in y0..<y1 {
                for x in x0..<x1 {
                    let p = data + y * rep.bytesPerRow + x * step
                    if (Int(p[0]) + Int(p[1]) + Int(p[2])) / 3 < 110 {
                        minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
                    }
                }
            }
            guard maxX >= 0 else { return nil }
            return NSRect(x: CGFloat(minX) / scale, y: CGFloat(minY) / scale, width: CGFloat(maxX - minX + 1) / scale, height: CGFloat(maxY - minY + 1) / scale)
        }

        /// The rows of pixels outside `band` (points, from the top) that differ between two shots.
        func moved(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep, outside band: ClosedRange<CGFloat>) -> (count: Int, rows: String) {
            guard let da = a.bitmapData, let db = b.bitmapData, a.bytesPerRow == b.bytesPerRow, a.pixelsHigh == b.pixelsHigh,
                  let view = window.contentView else { return (-1, "") }
            let scale = CGFloat(a.pixelsWide) / view.bounds.width
            var count = 0
            var rows: [String] = []
            for y in 0..<a.pixelsHigh where !band.contains(CGFloat(y) / scale) {
                if memcmp(da + y * a.bytesPerRow, db + y * b.bytesPerRow, a.bytesPerRow) != 0 {
                    count += 1
                    // Where in the row: the first and last pixel that differ.
                    let step = a.bitsPerPixel / 8
                    let xs = (0..<a.pixelsWide).filter { memcmp(da + y * a.bytesPerRow + $0 * step, db + y * b.bytesPerRow + $0 * step, step) != 0 }
                    rows.append("y\(CGFloat(y) / scale) x\(CGFloat(xs.first ?? 0) / scale)-\(CGFloat(xs.last ?? 0) / scale)")
                }
            }
            return (count, rows.prefix(8).joined(separator: " "))
        }

        /// Starting to change some words moves nothing: no row outside their line changes, and
        /// the words themselves stay where they were.
        func steady(_ what: String, field name: String, start: () -> Void, stop: () -> Void) {
            spin(0.3)
            guard let before = shot() else { return check(what, false, "no picture") }
            start()
            spin(0.5)
            guard let editor = field(name), let view = window.contentView else {
                stop()
                return check(what, false, "no field")
            }
            var frame = editor.convert(editor.bounds, to: view)
            if !view.isFlipped { frame.origin.y = view.bounds.height - frame.maxY }
            guard let after = shot() else { return check(what, false, "no picture") }
            picture(name + "-" + what.prefix(20).replacingOccurrences(of: " ", with: "-"))
            let (rows, which) = moved(before, after, outside: (frame.minY - 3)...(frame.maxY + 3))
            // The first letters (the caret and a selection are further on, or pale).
            let start = NSRect(x: frame.minX - 4, y: frame.minY - 4, width: 22, height: frame.height + 8)
            let was = ink(before, in: start), now = ink(after, in: start)
            // (A pale name, a group's, isn't ink before it's changed: only its rows count.)
            let still = was == nil || (now != nil && abs(was!.minY - now!.minY) <= 0.5 && abs(was!.maxY - now!.maxY) <= 0.5 && abs(was!.minX - now!.minX) <= 0.5)
            check(what, rows == 0 && still, "field \(frame) rows moved \(rows) \(which), words \(String(describing: was)) → \(String(describing: now))")
            stop()
            spin(0.4)
        }

        func steady() {
            // A running timer's ring ticks in the sidebar: not what's checked.
            for timer in model.timers.timers { model.timers.stop(timer.id) }
            model.place = .anytime
            model.selection = []
            spin(0.4)
            if let first = model.visible.first {
                model.select(first.id)
                steady("double-clicking a title moves nothing", field: "title", start: { model.editing = first.id }, stop: { escape() })
            }
            if let list = model.snap.lists.first(where: { $0.name == "books" }) {
                steady("renaming a list in the sidebar moves nothing", field: "rename", start: { model.renaming = "list:" + list.id }, stop: { escape() })
            }
            if let group = model.snap.groups.first {
                steady("renaming a group moves nothing", field: "rename", start: { model.renaming = "group:" + group.id }, stop: { escape() })
            }
            if let list = model.snap.lists.first(where: { $0.name == "order" }), let project = model.snap.list(list.id)?.projects.first {
                model.place = .list(list.id)
                spin(0.4)
                steady("renaming a project's heading moves nothing", field: "rename",
                       start: {
                           model.renaming = "project:" + project.id
                           spin(0.4)
                           // On the heading's line, well right of its name.
                           if let editor = field("rename") {
                               headingPoint = editor.convert(NSPoint(x: editor.bounds.minX + 300, y: editor.bounds.midY), to: nil)
                               headingName = editor.convert(NSPoint(x: editor.bounds.minX + 8, y: editor.bounds.midY), to: nil)
                           }
                       }, stop: { escape() })
            }
            headingClick()
            blankClick()
            taskClick()
            editingWords()
        }

        /// While a title's being typed: swipes still work, and "/" words do what they say.
        func editingWords() {
            model.place = .inbox
            model.selection = []
            model.editing = nil
            spin(0.4)
            guard let first = model.visible.first else { return check("swipes while typing a title", false, "no task") }

            // A swipe on the task whose title is being typed.
            model.select(first.id)
            model.editing = first.id
            spin(0.4)
            model.hoveredTask = first.id
            func scroll(_ phase: Int64, _ dx: Int32) -> NSEvent? {
                guard let made = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: dx, wheel3: 0) else { return nil }
                made.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
                made.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
                made.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: Int64(dx))
                return NSEvent(cgEvent: made)
            }
            var sideways = false
            if let began = scroll(1, 0) { _ = model.swiped(began) }
            for _ in 0..<3 { if let moved = scroll(2, 15), model.swiped(moved) { sideways = true } }
            let pulled = model.swipe?.id == first.id
            if let ended = scroll(4, 0) { _ = model.swiped(ended) }
            spin(0.3)
            check("a swipe works while its title's being typed", sideways && pulled, "sideways \(sideways) pulled \(pulled)")
            escape()
            spin(0.3)

            // Slash words while changing a title.
            let read = Quick.edit("essay draft /nextfri /pin")
            check("in a title: /nextfri and /pin come out and say their thing", read.title == "essay draft" && read.due == Quick.parse("x next fri", lists: []).due
                  && read.pinned && read.marks.count == 2, "\(read)")
            check("…/timer 25m, /idea", Quick.edit("call /timer 25m").timer?.minutes == 25 && Quick.edit("call /timer 25m").title == "call"
                  && Quick.edit("someday trip /idea").someday)
            check("…but nothing else is read: a title keeps its 5pm, its #, its ~", Quick.edit("meet at 5pm #cs ~1h").title == "meet at 5pm #cs ~1h"
                  && !Quick.edit("meet at 5pm #cs ~1h").says && Quick.edit("fix /etc/hosts").title == "fix /etc/hosts")
            check("…and in its menu, days and what goes on a task, even first", Quick.slashMenu("/", editing: true)?.words.first?.word == "today"
                  && Quick.slashMenu("/", editing: true)?.words.contains { $0.word == "list" } == false)
            model.select(first.id)
            model.editing = first.id
            spin(0.4)
            type(" /nextf")
            enter()
            check("typing a title: Return takes /nextfri from the menu", text("title") == first.title + " /nextfri ", "'\(text("title"))'")
            type("/pi")
            enter()
            enter()
            spin(0.3)
            let changed = model.snap.task(first.id)
            check("…and Return keeps it: due next friday, pinned, the title as it was", changed?.title == first.title
                  && changed?.due == Quick.parse("x next fri", lists: []).due && changed?.pinned == true,
                  "\(changed?.title ?? "") \(changed?.due ?? "-") \(changed?.pinned ?? false)")

            // Duplicate, from the right-click menu.
            let before = model.snap.tasks.count
            model.duplicate([first.id])
            spin(0.4)
            let copies = model.snap.tasks.filter { $0.title == first.title }
            let copy = copies.first { $0.id != first.id }
            let order = model.visible.map(\.id)
            check("duplicate: a copy, just under it, selected", model.snap.tasks.count == before + 1 && copy != nil
                  && copy?.due == changed?.due && copy?.done == false
                  && order.firstIndex(of: copy?.id ?? "-") == (order.firstIndex(of: first.id) ?? -9) + 1 && model.selection == [copy?.id ?? "-"],
                  "\(order.firstIndex(of: copy?.id ?? "-") ?? -1) vs \(order.firstIndex(of: first.id) ?? -1)")
            model.store.undoManager.undo()
            spin(0.3)
            check("…⌘z takes it back", model.snap.tasks.count == before)
        }

        /// A click on a task puts the caret in its title, where the click was.
        func taskClick() {
            model.place = .inbox
            model.selection = []
            model.editing = nil
            spin(0.4)
            guard let first = model.visible.first else { return check("a click on a task edits its title", false, "no task") }
            // Where its title is: open it once to see.
            model.editing = first.id
            spin(0.4)
            guard let title = field("title") else { return check("a click on a task edits its title", false, "no title field") }
            let start = title.convert(NSPoint(x: title.bounds.minX + 3, y: title.bounds.midY), to: nil)
            let past = title.convert(NSPoint(x: title.bounds.minX + 500, y: title.bounds.midY), to: nil)
            escape()
            spin(0.3)
            orderIn()
            func click(at point: NSPoint) {
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    if let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                      windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                        window.sendEvent(event)
                    }
                }
                spin(0.5)
            }
            click(at: start)
            let caret = field("title")?.currentEditor()?.selectedRange
            check("a click on a task: the caret's in its title", model.editing == first.id && field("title")?.hasKeys == true, "\(String(describing: model.editing)) \(typing)")
            check("…where the click was (its start)", caret?.location == 0 && caret?.length == 0, "\(String(describing: caret))")
            escape()
            spin(0.3)
            check("…Escape lets go", model.editing == nil && !typing)
            click(at: past)
            let end = field("title")?.currentEditor()?.selectedRange
            check("…a click past its words: the caret at the end", end?.location == (first.title as NSString).length, "\(String(describing: end)) \(first.title)")
            escape()
            spin(0.3)
            window.orderOut(nil)
        }

        var headingPoint: NSPoint?
        var headingName: NSPoint?

        /// A mouse click (`count` of them in a row) at a point in the window.
        func click(_ count: Int, at point: NSPoint) {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                if let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                  windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: count, pressure: 1) {
                    window.sendEvent(event)
                }
            }
        }

        /// A click on blank space: on a list's page, a new task in it (quick add); with something
        /// selected, only letting go of it; in all, nothing to add to.
        func blankClick() {
            guard let list = model.snap.lists.first(where: { $0.name == "order" }) else { return check("a click on blank space adds to the list", false, "no list") }
            let blank = NSPoint(x: 700, y: 30) // the foot of the page, under the list's tasks
            func letGo() { window.makeFirstResponder(nil); spin(0.3) }
            model.place = .list(list.id)
            model.selection = []
            model.addingTo = nil
            spin(0.4)
            orderIn()
            letGo()
            click(1, at: blank)
            spin(0.4)
            check("a click on a list's blank space puts the caret in quick add", field("quick")?.hasKeys == true, "\(typing)")
            letGo()
            model.selection = [model.visible.first?.id ?? "-"]
            spin(0.3)
            click(1, at: blank)
            spin(0.4)
            check("…with a task selected, it only lets go", model.selection.isEmpty && !typing, "\(model.selection) \(typing)")
            // On a board, a column's empty foot: the + line at that column's head.
            model.setView(.kanban, for: model.place)
            spin(0.5)
            letGo()
            let column = model.boardColumns.first?.head.id
            click(1, at: NSPoint(x: 400, y: 100)) // well under the column's last task
            spin(0.5)
            check("…on a board, a column's blank space adds to that column", column != nil && model.addingTo == column, "\(String(describing: model.addingTo)) \(String(describing: column))")
            model.addingTo = nil
            model.setView(.list, for: model.place)
            model.place = .tag("errands")
            spin(0.5)
            letGo()
            click(1, at: blank)
            spin(0.4)
            check("…and on a tag's page, blank space adds nothing", !typing && model.addingTo == nil, "\(typing) \(String(describing: model.addingTo))")
        }

        /// A click on a list's heading line opens the line to add under it.
        func headingClick() {
            guard let list = model.snap.lists.first(where: { $0.name == "order" }), let project = model.snap.list(list.id)?.projects.first else { return }
            model.place = .list(list.id)
            model.addingTo = nil
            spin(0.4)
            guard let line = headingPoint, let name = headingName else { return check("a click on a heading's line adds under it", false, "heading not found") }
            // Clicks only reach a window that's in: this one is, far off screen and see-through.
            orderIn()
            click(1, at: line)
            spin(0.6)
            let group = model.groups.first { $0.projectId == project.id }
            check("a click on a heading's line adds under it", model.addingTo != nil && model.addingTo == group?.id && field("under")?.hasKeys == true,
                  "\(String(describing: model.addingTo)) \(String(describing: group?.id))")
            escape()
            spin(0.3)
            check("…Escape puts it away", model.addingTo == nil)
            click(1, at: name)
            spin(0.05)
            click(2, at: name)
            spin(0.8)
            check("a double-click on the heading's name changes it, adding nothing", field("rename")?.hasKeys == true && model.addingTo == nil,
                  "\(String(describing: model.addingTo)) \(typing)")
            escape()
            spin(0.3)
            click(1, at: name)
            spin(1.0)
            let shut = group.map { model.isFolded($0) } ?? false
            check("…a single click on the name folds it, adding nothing", shut && model.addingTo == nil,
                  "\(shut) \(String(describing: model.addingTo))")
            // The › that shows before the name (where the name began, the name pushed along).
            click(1, at: NSPoint(x: name.x - 3, y: name.y))
            spin(0.6)
            check("…a click on its › opens it again, adding nothing", group.map { !model.isFolded($0) } ?? false && model.addingTo == nil,
                  "\(model.folded) \(String(describing: model.addingTo))")
            if let group, model.isFolded(group) { model.fold(group) }
            model.addingTo = nil
            spin(0.3)
            if let group { model.fold(group) }
            spin(0.3)
            if let group { model.fold(group) }
            spin(0.3)
            check("…and folding again opens it", group.map { !model.isFolded($0) } ?? false, "\(model.folded)")
            escape()
            spin(0.3)
            window.orderOut(nil)
        }

        /// What a drop does (the drags themselves can't be made off screen): tasks, lists, groups,
        /// filters, places, projects, sublist items; and renaming tags and timers.
        func reordering() {
            check("drag kinds read", Drag.kind("toyl:a,b") == "tasks" && Drag.kind("toyl-list:x") == "list" && Drag.kind("hello") == "text"
                  && Drag.pair("toyl-sub:t|s").map { $0.0 == "t" && $0.1 == "s" } == true)

            // Tasks in a list sorted "auto": one dragged above a dated one; the list is sorted by hand from then on.
            let list = model.newList("order", rename: false)
            spin(0.2)
            let a = model.store.add({ var d = TaskDraft(title: "alpha"); d.listId = list; d.due = Day.today(); return d }())
            let b = model.store.add({ var d = TaskDraft(title: "bravo"); d.listId = list; return d }())
            let c = model.store.add({ var d = TaskDraft(title: "charlie"); d.listId = list; return d }())
            model.place = .list(list)
            model.setSort(.auto, for: .list(list))
            spin(0.3)
            func titles() -> [String] { model.visible.map(\.title) }
            check("auto puts the dated one first", titles().first == "alpha", "\(titles())")
            guard let group = model.groups.first(where: { $0.tasks.contains { $0.id == c } }) else { return check("a group", false) }
            model.reorder([c], in: group, before: a)
            spin(0.3)
            check("a task dragged above another goes there", titles() == ["charlie", "alpha", "bravo"], "\(titles())")
            check("…and the list is sorted by hand now", model.sortMode(.list(list)) == .manual && model.banner == "sorted by hand now")
            if let group = model.groups.first(where: { $0.tasks.contains { $0.id == a } }) {
                model.reorder([a], in: group, before: nil)
                spin(0.3)
                check("one dragged below the last goes last", titles() == ["charlie", "bravo", "alpha"], "\(titles())")
            }
            model.store.undoManager.undo()
            spin(0.3)
            check("⌘Z undoes a drag in one step", titles() == ["charlie", "alpha", "bravo"], "\(titles())")

            // Into a project: dropped among a project's tasks, it joins.
            let project = model.newProject(in: list, name: "trip", rename: false)
            model.setProject(project, list: list, for: [b])
            spin(0.3)
            if let inProject = model.groups.first(where: { $0.projectId == project }) {
                model.reorder([c], in: inProject, before: b)
                spin(0.3)
                check("dropped in a project's tasks, it joins the project", model.snap.task(c)?.project == project)
            }

            // Lists: into a group, and in order.
            let snap0 = model.snap
            let group1 = model.newGroup("first", rename: false)
            let group2 = model.newGroup("second", rename: false)
            spin(0.2)
            model.moveList(list, before: nil, group: .some(group1))
            spin(0.2)
            check("a list dropped on a group goes in it", model.snap.list(list)?.group == group1)
            if let other = snap0.ownLists.first(where: { $0.id != list && !$0.archived }) {
                model.moveList(other.id, before: list, group: .some(group1))
                spin(0.2)
                let inGroup = model.snap.ownLists.filter { $0.group == group1 }.map(\.id)
                check("a list dropped above another goes before it, in its group", inGroup == [other.id, list], "\(inGroup)")
            }
            model.moveList(list, before: nil, group: .some(nil))
            spin(0.2)
            check("dropped on \"lists\", out of its group", model.snap.list(list)?.group == nil)
            model.moveGroup(group2, before: group1)
            spin(0.2)
            let groups = model.snap.groups.map(\.id)
            check("groups reorder", (groups.firstIndex(of: group2) ?? 9) < (groups.firstIndex(of: group1) ?? 0))

            // Filters.
            model.store.change("f") { $0.addFilter(name: "one", query: "a", id: "f1"); $0.addFilter(name: "two", query: "b", id: "f2") }
            spin(0.2)
            model.moveFilter("f2", before: "f1")
            spin(0.2)
            let filters = model.snap.filters.map(\.id).filter { $0 == "f1" || $0 == "f2" }
            check("filters reorder", filters == ["f2", "f1"], "\(filters)")

            // The fixed places (and ⌘1–7 with them).
            model.movePlace(.timers, before: .anytime)
            check("places reorder", model.placeOrder.first == .timers && model.placeOrder.count == AppModel.places.count)
            model.movePlace(.timers, before: nil)
            check("…and back", model.placeOrder.last == .timers)

            // Projects in a list.
            let second = model.newProject(in: list, name: "move", rename: false)
            spin(0.2)
            model.moveProject(second, in: list, before: project)
            spin(0.2)
            check("projects reorder", model.snap.list(list)?.projects.map(\.id) == [second, project])

            // Sublist items: within a task, and onto another.
            var p = TaskPatch()
            p.subtasks = [Subtask(title: "one"), Subtask(title: "two"), Subtask(title: "three")]
            model.store.update(a, "s", p)
            spin(0.2)
            let items = model.snap.task(a)?.subtasks ?? []
            if items.count == 3 {
                model.moveSubtask(items[2].id, from: a, to: a, before: items[0].id)
                spin(0.2)
                check("sublist items reorder", model.snap.task(a)?.subtasks.map(\.title) == ["three", "one", "two"])
                model.moveSubtask(items[1].id, from: a, to: b, before: nil)
                spin(0.2)
                check("…and move onto another task", model.snap.task(a)?.subtasks.map(\.title) == ["three", "one"]
                      && model.snap.task(b)?.subtasks.map(\.title) == ["two"])
            }

            // Renaming a tag and a timer.
            var t = TaskPatch()
            t.tags = ["errand"]
            model.store.update(b, "t", t)
            spin(0.2)
            model.renameTag("errand", to: "errands")
            spin(0.2)
            check("renaming a tag changes it on its tasks", model.snap.task(b)?.tags == ["errands"])
            if let timer = model.snap.timers.first {
                model.renameTimer(timer.id, to: "tea")
                spin(0.2)
                check("renaming a timer", model.snap.timers.first { $0.id == timer.id }?.label == "tea")
            }

            // Mixed lists (today): a task keeps its list when dragged.
            let d = model.store.add({ var x = TaskDraft(title: "delta"); x.listId = ListModel.inbox; x.due = Day.today(); return x }())
            model.place = .today
            spin(0.3)
            if let today = model.groups.first(where: { $0.tasks.contains { $0.id == d } }) {
                model.reorder([d], in: today, before: a)
                spin(0.3)
                check("dragged in today, it stays in its own list", model.snap.task(d)?.listId == ListModel.inbox)
            }
        }

        /// A note pasted into quick add: a task for each line, where its first line says.
        func pasteNote() {
            model.addingTo = nil
            model.leaveTyping()
            model.place = .anytime
            spin(0.3)
            let list = model.newList("🌲 treehacks", rename: false, navigate: false)
            let mirror = model.newProject(in: list, name: "mirror", rename: false, navigate: false)
            spin(0.3)
            let lists = model.snap.lists
            check("a note: its heading, its bullets as lines", Quick.note("treehacks mirror\n\n* one\n- two\n1. three\n- [ ] four")
                  == Quick.Note(heading: "treehacks mirror", items: ["one", "two", "three", "four"]))
            check("…plain lines are each a task, with no heading", Quick.note("milk\neggs") == Quick.Note(heading: nil, items: ["milk", "eggs"]))
            check("…one line isn't a note", Quick.note("essay fri\n") == nil && Quick.oneLine("essay fri\n") == "essay fri")
            check("a heading's list and sublist", Quick.noteHome("treehacks mirror", lists: lists, here: nil) == Quick.NoteHome(listId: list, project: mirror))
            check("…a sublist not there yet is made, as typed", Quick.noteHome("treehacks Lights", lists: lists, here: nil)
                  == Quick.NoteHome(listId: list, newProject: "Lights"), "\(Quick.noteHome("treehacks Lights", lists: lists, here: nil))")
            check("…a sublist alone is found", Quick.noteHome("mirror", lists: lists, here: nil) == Quick.NoteHome(listId: list, project: mirror))
            check("…anything else is a new sublist", Quick.noteHome("party plans", lists: lists, here: nil) == Quick.NoteHome(newProject: "party plans"))
            enter()
            guard let editor = window.firstResponder as? NSTextView, field("quick")?.hasKeys == true else { return check("quick add has the keys for a paste", false) }
            let before = model.snap.tasks.count
            editor.insertText("treehacks mirror\n\n* claude interview me for the parts we need to get\n* do the trainings\n* alibaba\n* look at how other people have done this before\n",
                              replacementRange: editor.selectedRange())
            spin(0.4)
            let added = model.snap.tasks.filter { $0.project == mirror }
            check("a note pasted into quick add: a task for each line, in treehacks › mirror", model.snap.tasks.count == before + 4 && added.count == 4
                  && added.allSatisfy { $0.listId == list }, "\(model.snap.tasks.count - before) \(added.map(\.title))")
            check("…in the note's order", model.visible.filter { $0.project == mirror }.map(\.title)
                  == ["claude interview me for the parts we need to get", "do the trainings", "alibaba", "look at how other people have done this before"],
                  "\(model.visible.filter { $0.project == mirror }.map(\.title))")
            check("…the field empty, still typing", text("quick").isEmpty && field("quick")?.hasKeys == true, "'\(text("quick"))'")
            check("…said where", model.banner == "added 4 to 🌲 treehacks › mirror", model.banner ?? "")
            editor.insertText("essay fri\n", replacementRange: editor.selectedRange())
            spin(0.3)
            check("one line pasted stays in the field to finish", text("quick") == "essay fri" && model.snap.tasks.count == before + 4, "'\(text("quick"))'")
            escape()
            escape()
            model.store.undoManager.undo()
            spin(0.3)
            check("…and the note is one undo step", model.snap.tasks.count == before)
        }

        /// toyl.md edited by hand is taken in (toyl reads it again only once it's changed).
        func markdownEdit() {
            let file = Paths.home.appendingPathComponent("toyl.md")
            func read() -> String { (try? String(contentsOf: file, encoding: .utf8)) ?? "" }
            var waited = 0
            while !read().contains("buy milk"), waited < 20 { spin(0.25); waited += 1 }
            spin(3.5) // a check or two finds it as toyl wrote it
            guard read().contains("buy milk") else { return check("toyl.md edited by hand is taken in", false, "no buy milk in toyl.md") }
            try? read().replacingOccurrences(of: "buy milk", with: "buy oat milk").write(to: file, atomically: true, encoding: .utf8)
            waited = 0
            let taken = { self.model.snap.tasks.contains { $0.title.contains("buy oat milk") } }
            while !taken(), waited < 40 { spin(0.25); waited += 1 }
            check("toyl.md edited by hand is taken in", taken(), model.snap.tasks.map(\.title).joined(separator: ", "))
        }

        func finish() -> Int32 {
            print(failed == 0 ? "all good" : "\(failed) failed")
            return failed == 0 ? 0 : 1
        }
    }
}

/// A window kept wherever it's put, off screen too (macOS pulls a titled window back onto the
/// screen when it's ordered in).
final class OffscreenWindow: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}
