import AppKit
import Foundation

/// The changes the command line and the MCP server make, each saved straight away (under the
/// folder's lock, on the latest copy of the file). The app, if it's open, sees each one within
/// a moment.
enum Actions {
    static let disk = Disk()

    /// The list as it is now (made the first time, empty).
    static func snapshot() throws -> Snapshot {
        if Mirror.isEdited(folder: disk.folder) { disk.sync() }
        let read = disk.read()
        if let trouble = read.trouble { throw Ops.Failure(trouble) }
        if let doc = read.doc { return Snapshot(doc) }
        let made = disk.sync()
        if let trouble = made.trouble { throw Ops.Failure(trouble) }
        return Snapshot(made.doc ?? Doc.blank())
    }

    static func doc() throws -> Doc {
        if Mirror.isEdited(folder: disk.folder) { disk.sync() }
        let read = disk.read()
        if let trouble = read.trouble { throw Ops.Failure(trouble) }
        if let doc = read.doc { return doc }
        let made = disk.sync()
        if let trouble = made.trouble { throw Ops.Failure(trouble) }
        return made.doc ?? Doc.blank()
    }

    /// Saves `edit`; what's saved.
    @discardableResult
    static func save(_ edit: (inout Doc) -> Void) throws -> Snapshot {
        let outcome = disk.save(edit)
        if let trouble = outcome.trouble { throw Ops.Failure(trouble) }
        return Snapshot(outcome.doc ?? Doc.blank())
    }

    // MARK: - adding

    struct AddRequest {
        var text: String?
        var title: String?
        var notes: String?
        var list: String?
        var section: String?
        var tags: [String] = []
        var due: String?
        var time: String?
        var aim: String?
        var repeats: String?
        var duration: String?
        var pinned: Bool?
        var color: String?
        var someday: Bool?
        var idea = false
        var subtasks: [String] = []
        /// A project in its list, by name (made if it isn't there).
        var project: String?
        var source: String
    }

    /// Adds a task: `text` read as quick add reads it, with anything given apart taking its place.
    static func add(_ r: AddRequest) throws -> TaskModel {
        let snap = try snapshot()
        let now = Date()
        var draft: TaskDraft
        var timer: Quick.TimerAsk?
        if let text = r.text, !text.trimmingCharacters(in: .whitespaces).isEmpty {
            let q = Quick.parse(text, lists: snap.lists, now: now, weekStart: snap.weekStart)
            draft = q.draft(source: r.source)
            timer = q.timer
            if let title = r.title, !title.isEmpty { draft.title = title }
        } else if let title = r.title?.trimmingCharacters(in: .whitespaces), !title.isEmpty {
            draft = TaskDraft(title: title)
            draft.source = r.source
        } else {
            throw Ops.Failure("nothing to add: give text (or a title)")
        }
        if let notes = r.notes { draft.notes = notes }
        if r.idea { draft.listId = ListModel.dump; draft.newListName = nil }
        if let ref = r.list?.trimmingCharacters(in: .whitespaces), !ref.isEmpty {
            if let list = Ops.list(ref, in: snap) {
                draft.listId = list.id
                draft.newListName = nil
                if let sectionRef = r.section, let section = Ops.section(sectionRef, in: list) { draft.sectionId = section.id }
            } else {
                draft.listId = nil
                draft.newListName = ref
            }
        }
        draft.tags = TaskModel.tags(draft.tags + r.tags)
        if let due = r.due {
            guard let day = Ops.day(due, weekStart: snap.weekStart, now: now) else { throw Ops.Failure("“\(due)” isn't a day toyl can read") }
            draft.due = day
        }
        if let time = r.time {
            guard let clock = Ops.time(time, now: now) else { throw Ops.Failure("“\(time)” isn't a time toyl can read") }
            draft.time = clock
        }
        // toyl has no aims: one given is when it's due, unless a due day is given too.
        if let aim = r.aim {
            guard let day = Ops.aim(aim, weekStart: snap.weekStart, now: now) else { throw Ops.Failure("“\(aim)” isn't a day toyl can read") }
            if draft.due == nil, let day { draft.due = day }
        }
        if let repeats = r.repeats {
            guard let rule = Ops.repeats(repeats) else { throw Ops.Failure("“\(repeats)” isn't a repeat (daily, weekdays, weekly, biweekly, monthly, yearly)") }
            draft.repeats = rule
        }
        if let duration = r.duration {
            guard let minutes = Ops.minutes(duration) else { throw Ops.Failure("“\(duration)” isn't a length (like 30m or 1h30m)") }
            draft.duration = minutes
        }
        if let pinned = r.pinned { draft.pinned = pinned }
        if let color = r.color, color != "none" {
            guard let hex = ListModel.hex(color) else { throw Ops.Failure("“\(color)” isn't a color (\"#rrggbb\", or none)") }
            draft.color = hex
        }
        if let someday = r.someday { draft.someday = someday }
        draft.subtasks += r.subtasks.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let id = UID.make()
        let projectName = r.project?.trimmingCharacters(in: .whitespaces).nilIfEmpty
        let newProject = UID.make()
        let newList = UID.make()
        let saved = try save { doc in
            var draft = draft
            if let projectName {
                // A list that's to be made ("~thesis") is made first, so the project goes in it.
                if draft.listId == nil, let name = draft.newListName {
                    draft.listId = doc.list(named: name)?.id ?? doc.addList(name: name, id: newList, now: now)
                    draft.newListName = nil
                }
                let list = draft.listId ?? ListModel.inbox
                draft.project = Snapshot(doc).list(list)?.projects.first { $0.name.lowercased() == projectName.lowercased() }?.id
                    ?? doc.addProject(to: list, name: projectName, id: newProject)
            }
            _ = doc.addTask(draft, id: id, now: now)
        }
        guard let task = saved.task(id) else { throw Ops.Failure("couldn't add it") }
        if let timer { _ = try startTimer(task: id, label: nil, minutes: (timer.minutes ?? draft.duration).map(Double.init), stopwatch: timer.stopwatch) }
        return task
    }

    // MARK: - changing

    struct EditRequest {
        var title: String?
        var notes: String?
        var due: String?
        var time: String?
        var aim: String?
        var list: String?
        var section: String?
        var tags: [String]?
        var addTags: [String] = []
        var removeTags: [String] = []
        var pinned: Bool?
        /// "#rrggbb", or "none" for its list's again.
        var color: String?
        var someday: Bool?
        var repeats: String?
        var duration: String?
        var addSubtasks: [String] = []
        var checkSubtasks: [String] = []
        var done: Bool?
        /// A project in its list by name (made if it isn't there), or "none".
        var project: String?
    }

    static func edit(_ ref: String, _ r: EditRequest) throws -> TaskModel {
        let snap = try snapshot()
        let task = try Ops.task(ref, in: snap)
        let now = Date()
        var p = TaskPatch()
        p.title = r.title.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
        p.notes = r.notes
        if let due = r.due {
            guard let day = Ops.day(due, weekStart: snap.weekStart, now: now) else { throw Ops.Failure("“\(due)” isn't a day toyl can read") }
            p.due = day
            if day == nil { p.time = .some(nil) }
        }
        if let time = r.time {
            guard let clock = Ops.time(time, now: now) else { throw Ops.Failure("“\(time)” isn't a time toyl can read") }
            p.time = clock
        }
        if let aim = r.aim {
            guard let day = Ops.aim(aim, weekStart: snap.weekStart, now: now) else { throw Ops.Failure("“\(aim)” isn't a day toyl can read") }
            if r.due == nil { p.due = .some(day) }
            p.target = .some(nil)
        }
        if let ref = r.list {
            guard let list = Ops.list(ref, in: snap) else { throw Ops.Failure("no list called “\(ref)” (make it with new-list)") }
            p.listId = list.id
            if let sectionRef = r.section {
                guard let section = Ops.section(sectionRef, in: list) else { throw Ops.Failure("“\(list.displayName)” has no section “\(sectionRef)”") }
                p.sectionId = section.id
            }
        } else if let sectionRef = r.section, let list = snap.list(task.listId) {
            guard let section = Ops.section(sectionRef, in: list) else { throw Ops.Failure("“\(list.displayName)” has no section “\(sectionRef)”") }
            p.sectionId = section.id
        }
        p.tags = r.tags
        p.addTags = r.addTags
        p.removeTags = r.removeTags
        p.pinned = r.pinned
        if let color = r.color {
            guard color == "none" || ListModel.hex(color) != nil else { throw Ops.Failure("“\(color)” isn't a color (\"#rrggbb\", or none)") }
            p.color = .some(color == "none" ? nil : ListModel.hex(color))
        }
        p.someday = r.someday
        if let repeats = r.repeats {
            guard let rule = Ops.repeats(repeats) else { throw Ops.Failure("“\(repeats)” isn't a repeat (daily, weekdays, weekly, biweekly, monthly, yearly)") }
            p.repeats = rule
        }
        if let duration = r.duration {
            guard let minutes = Ops.minutes(duration) else { throw Ops.Failure("“\(duration)” isn't a length (like 30m or 1h30m)") }
            p.duration = minutes
        }
        if !r.addSubtasks.isEmpty || !r.checkSubtasks.isEmpty {
            var subtasks = task.subtasks
            for ref in r.checkSubtasks {
                if let index = subtasks.firstIndex(where: { $0.id == ref || $0.title.caseInsensitiveCompare(ref) == .orderedSame }) {
                    subtasks[index].done = true
                } else {
                    throw Ops.Failure("“\(task.title)” has no subtask “\(ref)”")
                }
            }
            subtasks += r.addSubtasks.filter { !$0.isEmpty }.map { Subtask(title: $0) }
            p.subtasks = subtasks
        }
        p.done = r.done
        let projectName = r.project?.trimmingCharacters(in: .whitespaces).nilIfEmpty
        let newProject = UID.make()
        let saved = try save { doc in
            var p = p
            if let projectName {
                if ["none", "no", "-"].contains(projectName.lowercased()) {
                    p.project = .some(nil)
                } else {
                    let list = p.listId ?? task.listId
                    p.project = .some(Snapshot(doc).list(list)?.projects.first { $0.name.lowercased() == projectName.lowercased() }?.id
                        ?? doc.addProject(to: list, name: projectName, id: newProject))
                }
            }
            // A day set on a task that follows an event lets go of it (the event would take it back).
            if task.event?.follows == true, p.due != nil || p.time != nil, p.event == nil { p.event = .some(nil) }
            doc.updateTask(task.id, p, now: now)
        }
        return saved.task(task.id) ?? task
    }

    /// Checks a task off (or back on). What it is now, and the next of it if it repeats.
    static func complete(_ ref: String, done: Bool = true) throws -> (task: TaskModel, next: TaskModel?) {
        let snap = try snapshot()
        let task = try Ops.task(ref, in: snap, preferDone: !done)
        let saved = try save { $0.setDone(task.id, done) }
        let next = saved.tasks.first { $0.repeatOf == task.id }
        return (saved.task(task.id) ?? task, done ? next : nil)
    }

    static func delete(_ ref: String) throws -> TaskModel {
        let snap = try snapshot()
        let task = try Ops.task(ref, in: snap)
        try save { $0.deleteTask(task.id) }
        return task
    }

    static func newList(_ name: String, group: String?, color: String?, sections: [String]) throws -> ListModel {
        let snap = try snapshot()
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { throw Ops.Failure("a list needs a name") }
        if let same = snap.lists.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) { return same }
        let id = UID.make()
        let saved = try save { doc in
            var groupId: String?
            if let group = group?.trimmingCharacters(in: .whitespaces), !group.isEmpty {
                groupId = doc.groups.first { $0.name.caseInsensitiveCompare(group) == .orderedSame }?.id ?? doc.addGroup(name: group)
            }
            doc.addList(name: name, color: color, group: groupId, sections: sections.isEmpty ? ["to do"] : sections, id: id)
        }
        guard let list = saved.list(id) else { throw Ops.Failure("couldn't make it") }
        return list
    }

    // MARK: - timers

    static func startTimer(task ref: String?, label: String?, minutes: Double?, stopwatch: Bool) throws -> TimerModel {
        let snap = try snapshot()
        var task: TaskModel?
        if let ref, !ref.isEmpty { task = try Ops.task(ref, in: snap) }
        // No length said: till its deadline (within the week), else its own length, else 25 minutes.
        let deadline = minutes == nil && !stopwatch ? task?.untilDeadline() : nil
        let length = minutes.map { $0 * 60 } ?? deadline ?? (task?.duration.map(Double.init) ?? 25) * 60
        guard stopwatch || length > 0 else { throw Ops.Failure("a timer needs a length") }
        var timer = TimerModel(label: label ?? task?.title ?? "timer", taskId: task?.id, kind: stopwatch ? .stopwatch : .countdown,
                               duration: stopwatch ? 0 : min(length, 7 * 86400), pin: !stopwatch)
        timer.untilDue = deadline != nil
        try save { $0.putTimer(timer) }
        wakeApp()
        return timer
    }

    /// Stops a timer (by its id, or its task), or the latest one if none's named. What stopped.
    static func stopTimer(_ ref: String?) throws -> [TimerModel] {
        let snap = try snapshot()
        var stopping: [TimerModel]
        if let ref, !ref.isEmpty {
            stopping = snap.timers.filter { $0.id == ref || $0.id.hasPrefix(ref) }
            if stopping.isEmpty, let task = try? Ops.task(ref, in: snap) { stopping = snap.timers.filter { $0.taskId == task.id } }
            if stopping.isEmpty { stopping = snap.timers.filter { $0.label.localizedCaseInsensitiveContains(ref) } }
            if stopping.isEmpty { throw Ops.Failure("no timer matches “\(ref)”") }
        } else {
            stopping = Array(snap.timers.sorted { $0.startedAt > $1.startedAt }.prefix(1))
            if stopping.isEmpty { throw Ops.Failure("no timer's going") }
        }
        let now = Date()
        try save { doc in for timer in stopping { doc.finishTimer(timer.id, at: now) } }
        return stopping
    }

    /// Opens the app in the background, if it isn't open, so a timer started here rings.
    static func wakeApp() {
        guard Paths.isReal, NSRunningApplication.runningApplications(withBundleIdentifier: "local.toyl").isEmpty else { return }
        let app = Paths.installedApp
        guard FileManager.default.fileExists(atPath: app.path) else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-g", "-j", app.path]
        try? process.run()
    }

    // MARK: - autosort

    struct Suggestion {
        let task: TaskModel
        let list: ListModel?
        let confidence: Double
        let tags: [String]
    }

    /// Where each inbox task most likely belongs, learned from the rest of the list.
    static func autosort(_ snap: Snapshot) -> [Suggestion] {
        let classifier = Classifier(tasks: snap.tasks, lists: snap.lists)
        return snap.tasks.filter { $0.listId == ListModel.inbox && !$0.done }.compactMap { task in
            let text = task.title + " " + task.notes
            let guess = classifier.suggestList(for: text)
            let tags = classifier.suggestTags(for: text).filter { !task.hasTag($0) }
            guard guess != nil || !tags.isEmpty else { return nil }
            return Suggestion(task: task, list: guess.flatMap { snap.list($0.id) }, confidence: guess?.confidence ?? 0, tags: tags)
        }
    }

    /// Everything in the inbox, sorted: where autosort's sure first; then, for the rest, what
    /// `ask` (Apple's on-device model, when it's on) says. What's left is what no list clearly
    /// fits: it stays in the inbox. Nothing's changed till the suggestions are applied.
    static func sortInbox(_ snap: Snapshot, ask: ((TaskModel, [ListModel], [String: [String]]) async -> String?)? = nil) async -> (suggestions: [Suggestion], left: [TaskModel]) {
        let classifier = Classifier(tasks: snap.tasks, lists: snap.lists)
        let lists = snap.ownLists.filter { !$0.archived }
        let inbox = snap.tasks.filter { $0.listId == ListModel.inbox && !$0.done && !$0.isIdea }
        var suggestions: [Suggestion] = []
        var unsure: [TaskModel] = []
        for task in inbox {
            let text = task.title + " " + task.notes
            let tags = classifier.suggestTags(for: text).filter { !task.hasTag($0) }
            if let named = namedList(in: task.title, lists: lists) {
                // It says the list's name ("mint all hands slides"): there.
                suggestions.append(Suggestion(task: task, list: named, confidence: 1, tags: tags))
            } else if let guess = classifier.suggestList(for: text, threshold: 0.5), let list = snap.list(guess.id), !list.isSpecial {
                suggestions.append(Suggestion(task: task, list: list, confidence: guess.confidence, tags: tags))
            } else {
                unsure.append(task)
            }
        }
        let examples = Dictionary(grouping: snap.tasks.filter { !$0.isIdea && $0.listId != ListModel.inbox }, by: \.listId).mapValues { $0.prefix(8).map(\.title) }
        var left: [TaskModel] = []
        for task in unsure {
            let text = task.title + " " + task.notes
            let tags = classifier.suggestTags(for: text).filter { !task.hasTag($0) }
            if let ask, let id = await ask(task, lists, examples), let list = snap.list(id), !list.isSpecial {
                suggestions.append(Suggestion(task: task, list: list, confidence: 0.6, tags: tags))
            } else {
                left.append(task)
            }
        }
        return (suggestions, left)
    }

    /// The list a title names, word for word ("cs 106b", "cs106b", "mint"), if just one does.
    static func namedList(in title: String, lists: [ListModel]) -> ListModel? {
        let words = TodQuick.words(title)
        let squashed = words.joined()
        let found = lists.filter { list in
            let name = TodQuick.words(list.bareName)
            guard !name.isEmpty, name.joined().count >= 3 else { return false }
            if words.count >= name.count, (0...(words.count - name.count)).contains(where: { Array(words[$0..<($0 + name.count)]) == name }) { return true }
            return name.count > 1 && words.contains(name.joined()) || (name.count == 1 && squashed == name[0])
        }
        return found.count == 1 ? found[0] : nil
    }

    static func applyAutosort(_ suggestions: [Suggestion]) throws -> Snapshot {
        try save { doc in
            // Only what's still open in the inbox: one filed by hand while autosort thought stays put.
            for s in suggestions where doc.task(s.task.id).map({ $0.listId == ListModel.inbox && !$0.done }) ?? false {
                var p = TaskPatch()
                if let list = s.list { p.listId = list.id }
                p.addTags = s.tags
                doc.updateTask(s.task.id, p)
            }
        }
    }

    // MARK: - the calendar, as the app last saw it

    struct Event {
        let title: String
        let start: Date
        let end: Date
        let allDay: Bool
        let calendar: String
        let location: String?
    }

    static func events() -> (events: [Event], updated: Date?) {
        guard let data = try? Data(contentsOf: Paths.calendar),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return ([], nil) }
        let events = (json["events"] as? [Any] ?? []).compactMap { item -> Event? in
            guard let e = item as? [String: Any], let start = Moment.date(e["start"]), let end = Moment.date(e["end"]) else { return nil }
            return Event(title: e["title"] as? String ?? "busy", start: start, end: end, allDay: e["allDay"] as? Bool ?? false,
                         calendar: e["calendar"] as? String ?? "", location: e["location"] as? String)
        }
        return (events, Moment.date(json["updated"]))
    }

    /// Day by day: what's due or aimed for each, and the calendar's events, from today.
    static func agenda(_ snap: Snapshot, days: Int, now: Date = Date()) -> [(day: String, tasks: [TaskModel], events: [Event])] {
        let today = Day.today(now)
        let events = self.events().events
        return (0..<max(days, 1)).compactMap { offset in
            guard let day = Day.adding(offset, to: today), let start = Day.date(day),
                  let end = Day.calendar.date(byAdding: .day, value: 1, to: start) else { return nil }
            var tasks = snap.tasks.filter { !$0.done && !$0.someday && $0.day == day }
            if offset == 0 { tasks = snap.tasks.filter { Views.isToday($0, today: today, now: now) } }
            let dayEvents = events.filter { $0.start < end && $0.end > start }.sorted { $0.start < $1.start }
            return (day, Views.sorted(tasks, by: .auto, now: now), dayEvents)
        }
    }
}

// MARK: - google calendar, for the command line and agents

extension Actions {
    /// Your Google calendars, with their labels.
    static func googleCalendars() throws -> [GCalendar] {
        guard GoogleAuth.isConnected else { throw Ops.Failure(GoogleAuth.client == nil ? GoogleAuth.Failure.noClient.description : GoogleAuth.Failure.signedOut.description) }
        return try waitFor { try await GoogleCalendarAPI.calendars() }
    }

    /// Plans an event the owner's way (CALENDAR.md) and, if nothing's missing and `apply`, adds
    /// it (taking any copy off m) and ties its task to it. What's still needed comes back as
    /// questions instead.
    /// Turns a task with a sublist into a project. The list and the project's id.
    static func makeProject(from ref: String) throws -> (list: ListModel, id: String, tasks: Int) {
        let snap = try snapshot()
        let task = try Ops.task(ref, in: snap)
        guard !task.subtasks.isEmpty else { throw Ops.Failure("“\(task.title)” has no sublist to make a project of") }
        guard let list = snap.list(task.listId) else { throw Ops.Failure("its list is gone") }
        let id = UID.make()
        let ids = task.subtasks.map { _ in UID.make() }
        try save { $0.makeProject(from: task.id, id: id, taskIds: ids) }
        return (list, id, ids.count)
    }

    /// A slash word at the start of what's added (`/list groceries`, `/project essay #cs`,
    /// `/group school`, `/filter #cs due:week`, `/timer 25m`): that's made, not a task. What was
    /// made (said, and as JSON); nil when it isn't one.
    static func command(_ text: String) throws -> (said: String, json: [String: Any])? {
        let snap = try snapshot()
        guard let command = Quick.command(text, lists: snap.lists, weekStart: snap.weekStart) else { return nil }
        switch command {
        case .list(let name):
            guard !name.isEmpty else { throw Ops.Failure("a list needs a name: /list groceries") }
            let list = try newList(name, group: nil, color: nil, sections: [])
            return ("new list " + list.displayName, ["made": "list", "id": list.id, "name": list.name])
        case .project(let name, let listId, let newListName):
            guard !name.isEmpty else { throw Ops.Failure("a project needs a name: /project final essay #cs") }
            var home = listId ?? ListModel.inbox
            if listId == nil, let newListName { home = try newList(newListName, group: nil, color: nil, sections: []).id }
            let made = try addProject(list: home, name: name)
            return ("new project “\(name)” in " + made.list.displayName, ["made": "project", "id": made.id, "name": name, "list": made.list.id])
        case .group(let name):
            guard !name.isEmpty else { throw Ops.Failure("a group needs a name: /group school") }
            let id = UID.make()
            let saved = try save { doc in
                if !doc.groups.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) { doc.addGroup(name: name, id: id) }
            }
            let group = saved.groups.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
            return ("new group “\(name)”", ["made": "group", "id": group?.id ?? id, "name": name])
        case .filter(let query):
            guard !query.isEmpty else { throw Ops.Failure("a filter needs words: /filter #cs due:week") }
            let id = UID.make()
            try save { $0.addFilter(name: query, query: query, id: id) }
            return ("saved filter “\(query)”", ["made": "filter", "id": id, "query": query])
        case .event:
            throw Ops.Failure("events go on google calendar with toyl cal add <title> --day fri --start 3pm (or the add_to_calendar tool)")
        case .timer(let minutes, let stopwatch):
            let timer = try startTimer(task: nil, label: stopwatch ? "stopwatch" : "timer", minutes: minutes.map(Double.init), stopwatch: stopwatch)
            return (stopwatch ? "stopwatch going" : "timer going", ["made": "timer", "id": timer.id])
        case .pull(let query):
            let made = try pull(query, apply: true)
            guard !made.tasks.isEmpty else { return (made.said, ["made": "nothing", "said": made.said]) }
            let snap = try snapshot()
            if made.tasks.count == 1, let task = made.tasks.first {
                return (made.said, ["made": "task", "from": made.pulled.found.first?.source ?? "", "task": Ops.json(task, in: snap)])
            }
            return (made.said, ["made": "tasks", "from": made.pulled.found.first?.source ?? "", "tasks": made.tasks.map { Ops.json($0, in: snap) }])
        }
    }

    /// `/pull <words>`: what they describe, found (Canvas, the calendar, email) and added as a task
    /// (unless `apply` is false, or it's here already). `list`: for that list (what's about it, put
    /// there); a plural ("meetings") pulls each one coming up. What was found, and the tasks for it
    /// (new or already here).
    static func pull(_ query: String, list ref: String? = nil, apply: Bool) throws -> (pulled: Lookup.Pulled, tasks: [TaskModel], said: String) {
        let snap = try snapshot()
        let list = try ref.map { name -> ListModel in
            guard let found = Ops.list(name, in: snap) else { throw Ops.Failure("no list called “\(name)”") }
            return found
        }
        let pulled = try waitFor { try await Lookup.find(query, snap: snap, list: list) }
        func when(_ draft: TaskDraft) -> String {
            draft.due.map { " · " + Format.day($0) + (draft.time.map { " " + Format.time($0) } ?? "") } ?? ""
        }
        var lines: [String] = []
        var tasks: [TaskModel] = []
        var adding: [(String, TaskDraft)] = []
        for found in pulled.found {
            if let existing = found.existing, let task = snap.task(existing) {
                tasks.append(task)
                lines.append("already here: " + task.title + " (" + task.id + ")")
                continue
            }
            guard apply else {
                lines.append("would pull: " + found.draft.title + " from " + found.source + when(found.draft))
                continue
            }
            var draft = found.draft
            if draft.newListName != nil { draft.newListId = UID.make() }
            if pulled.many { draft.position = .bottom }
            adding.append((UID.make(), draft))
        }
        if !adding.isEmpty {
            let saved = try save { doc in for (id, draft) in adding { _ = doc.addTask(draft, id: id) } }
            for (id, draft) in adding {
                let task = saved.task(id)
                if let task { tasks.append(task) }
                lines.append("pulled: " + (task?.title ?? draft.title) + " from " + (pulled.found.first?.source ?? "") + when(draft) + (task.map { " (" + $0.id + ")" } ?? ""))
            }
        }
        return (pulled, tasks, lines.joined(separator: "\n"))
    }

    /// A new project in a list. Its id.
    static func addProject(list ref: String, name: String) throws -> (list: ListModel, id: String) {
        let snap = try snapshot()
        guard let list = Ops.list(ref, in: snap) else { throw Ops.Failure("no list called “\(ref)”") }
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { throw Ops.Failure("a project needs a name") }
        if let found = list.projects.first(where: { $0.name.lowercased() == name.lowercased() }) { return (list, found.id) }
        let id = UID.make()
        try save { $0.addProject(to: list.id, name: name, id: id) }
        return (list, id)
    }

    /// Class tasks from Google Calendar, read out by Claude, into each course's list (unless
    /// `apply` is false). `days`: how far ahead to look.
    // MARK: - the journal

    /// A strip in the journal: words for a day (today if none's said: "fri", "2026-12-01"), with how
    /// much it matters (0 to 3).
    static func addJournal(_ text: String, day said: String?, importance: Int?) throws -> JournalEntry {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw Ops.Failure("write something") }
        let snap = try snapshot()
        let day = try said.map { words -> String in
            guard let found = Ops.anyDay(words, weekStart: snap.weekStart) else { throw Ops.Failure("“\(words)” isn't a day") }
            return found
        } ?? Day.today()
        if let importance, !(0...3).contains(importance) { throw Ops.Failure("how much it matters is 0, 1, 2 or 3") }
        let id = UID.make()
        let now = Date()
        let saved = try save { $0.addJournal(text, day: day, importance: importance ?? 0, id: id, now: now) }
        guard let made = saved.journal.first(where: { $0.id == id }) else { throw Ops.Failure("couldn't write it") }
        return made
    }

    static func updateJournal(_ id: String, text: String?, day said: String?, importance: Int?, delete: Bool) throws -> JournalEntry? {
        let snap = try snapshot()
        guard let entry = snap.journal.first(where: { $0.id == id }) else { throw Ops.Failure("no journal entry \(id)") }
        if delete {
            _ = try save { $0.deleteJournal(entry.id) }
            return nil
        }
        let day = try said.map { words -> String in
            guard let found = Ops.anyDay(words, weekStart: snap.weekStart) else { throw Ops.Failure("“\(words)” isn't a day") }
            return found
        }
        if let importance, !(0...3).contains(importance) { throw Ops.Failure("how much it matters is 0, 1, 2 or 3") }
        let saved = try save { $0.updateJournal(entry.id, text: text?.trimmingCharacters(in: .whitespacesAndNewlines), day: day, importance: importance) }
        return saved.journal.first { $0.id == entry.id }
    }

    /// A sublist inside another (`under`, by name; "none" for the top), or its color ("#rrggbb", "none").
    static func updateProject(list ref: String, name: String, under: String?, color: String?) throws -> (list: ListModel, project: ProjectModel) {
        let snap = try snapshot()
        guard let list = Ops.list(ref, in: snap) else { throw Ops.Failure("no list called “\(ref)”") }
        guard let project = list.projects.first(where: { $0.name.lowercased() == name.lowercased() || $0.id == name }) else {
            throw Ops.Failure("\(list.displayName) has no sublist “\(name)”")
        }
        var parent: String??
        if let under {
            if ["none", "top", ""].contains(under.lowercased()) { parent = .some(nil) } else {
                guard let found = list.projects.first(where: { $0.name.lowercased() == under.lowercased() || $0.id == under }), found.id != project.id else {
                    throw Ops.Failure("\(list.displayName) has no other sublist “\(under)”")
                }
                parent = .some(found.id)
            }
        }
        if let color, color != "none", ListModel.hex(color) == nil { throw Ops.Failure("“\(color)” isn't a color (\"#rrggbb\", or none)") }
        let saved = try save { doc in
            if let parent { doc.nestProject(project.id, in: list.id, under: parent) }
            if let color { doc.setProjectColor(project.id, in: list.id, color: color == "none" ? nil : color) }
        }
        let now = saved.list(list.id) ?? list
        return (now, now.project(project.id) ?? project)
    }

    /// A whole list folded into another as a sublist (inside `under`, a sublist there, if given).
    static func foldList(_ ref: String, into target: String, under: String?) throws -> (list: ListModel, project: ProjectModel?) {
        let snap = try snapshot()
        guard let from = Ops.list(ref, in: snap), !from.isSpecial else { throw Ops.Failure("no list of your own called “\(ref)”") }
        guard let into = Ops.list(target, in: snap), into.id != from.id, !into.isDump else { throw Ops.Failure("no other list called “\(target)”") }
        let parent = try under.map { name -> String in
            guard let found = into.projects.first(where: { $0.name.lowercased() == name.lowercased() || $0.id == name }) else {
                throw Ops.Failure("\(into.displayName) has no sublist “\(name)”")
            }
            return found.id
        }
        let id = UID.make()
        let saved = try save { $0.foldList(from.id, into: into.id, under: parent, id: id) }
        let now = saved.list(into.id) ?? into
        return (now, now.project(id))
    }

    /// A copy of a task, just under it (as the window's duplicate): its words, day, list, sublist, tags,
    /// notes and subtasks, not its links or time spent.
    static func duplicate(_ ref: String) throws -> TaskModel {
        let task = try Ops.task(ref, in: try snapshot())
        let copy = UID.make()
        let now = Date()
        let saved = try save { _ = $0.duplicateTask(task.id, as: copy, now: now) }
        guard let made = saved.task(copy) else { throw Ops.Failure("couldn't duplicate “\(task.title)”") }
        return made
    }

    // MARK: - backups

    /// The copies kept, the latest first, each with when it was and what was still to do then.
    static func backups() -> [[String: Any]] {
        Backups.all(in: disk.folder).enumerated().map { index, copy in
            var info: [String: Any] = ["n": index + 1, "name": copy.name, "when": ISO8601DateFormatter().string(from: copy.when),
                                       "said": copy.said(), "path": copy.url.path]
            if let left = Backups.toDo(copy) { info["toDo"] = left }
            return info
        }
    }

    /// The whole list put back as it was in a copy (by its name or number, "latest" the last one).
    /// The list as it was just before goes to backups/before-restore.json, so this can be taken back.
    static func restore(_ which: String) throws -> (copy: Backups.Copy, snap: Snapshot) {
        guard let copy = Backups.find(which, in: disk.folder) else { throw Ops.Failure("no backup called “\(which)”: toyl backups lists them") }
        guard let doc = Backups.read(copy) else { throw Ops.Failure("\(copy.name) can't be read") }
        // Already as it was (restored twice, say): the list before the first restore is kept.
        if let current = disk.read().doc, current.isSame(as: doc) { throw Ops.Failure("the list is already as it was then") }
        Backups.keepCurrent(disk)
        let snap = try save { $0 = doc }
        return (copy, snap)
    }

    static func pullClasses(days: Int = 21, apply: Bool) throws -> ClassPull.Outcome {
        guard GoogleAuth.isConnected else { throw Ops.Failure("google calendar isn't connected: toyl google connect") }
        guard ClassPull.begin() else { throw Ops.Failure("a class pull is going already") }
        defer { ClassPull.end() }
        if apply {
            var tried = ClassPull.Settings.load()
            tried.lastTry = Date()
            tried.save()
        }
        let snap = try snapshot()
        let events = try waitFor { try await ClassPull.classEvents(snap: snap, days: days) }
        guard !events.isEmpty else {
            // Nothing on the calendar yet still counts as a pull (so the weekly ones begin).
            if apply {
                var settings = ClassPull.Settings.load()
                settings.lastPull = Date()
                settings.save()
            }
            return ClassPull.Outcome()
        }
        let reply = try ClassPull.ask(ClassPull.prompt(events))
        // No list in the answer at all: it didn't work (not "nothing to do", which is []).
        guard ClassPull.array(in: reply) != nil else { throw Ops.Failure("claude's answer had no list of tasks in it") }
        let found = ClassPull.parse(reply)
        var settings = ClassPull.Settings.load()
        let outcome = ClassPull.plan(found, events: events, snap: try snapshot(), seen: Set(settings.seen))
        guard apply else { return outcome }
        if !outcome.drafts.isEmpty {
            let ids = outcome.drafts.map { _ in UID.make() }
            _ = try save { doc in for (draft, id) in zip(outcome.drafts, ids) { _ = doc.addTask(draft, id: id) } }
        }
        settings.lastPull = Date()
        settings.seen = Array((settings.seen + outcome.seen.filter { !settings.seen.contains($0) }).suffix(2000))
        settings.save()
        return outcome
    }

    /// Pulls what's due from Canvas into the list (unless `apply` is false).
    static func pullCanvas(apply: Bool) throws -> Canvas.Outcome {
        let settings = CanvasSettings.load()
        guard Canvas.isConnected else { throw Ops.Failure("canvas isn't connected: toyl canvas token <token> (or feed <address>)") }
        let items = try waitFor { try await Canvas.upcoming(settings) }
        let snap = try snapshot()
        let outcome = Canvas.plan(items, snap: snap, settings: settings)
        guard apply else { return outcome }
        if !outcome.drafts.isEmpty || !outcome.patches.isEmpty || !outcome.finish.isEmpty {
            let ids = outcome.drafts.map { _ in UID.make() }
            let next = outcome.finish.map { _ in UID.make() }
            _ = try save { Canvas.apply(outcome, ids: ids, next: next, to: &$0) }
        }
        Canvas.finish(outcome)
        return outcome
    }

    /// Pulls important email from the inboxes that are on; adds them (unless `apply` is false).
    static func pullMail(apply: Bool) throws -> MailPull.Outcome {
        let snap = try snapshot()
        let settings = MailSettings.load()
        let useModel = settings.ask && OnDevice.isAvailable
        let outcome = try waitFor { () async -> MailPull.Outcome in
            if useModel { return await MailPull.fetch(snap: snap, ask: { message in await OnDevice.mailTask(message) }) }
            return await MailPull.fetch(snap: snap)
        }
        guard apply else { return outcome }
        let drafts = outcome.found.map(\.draft)
        if !drafts.isEmpty {
            let ids = drafts.map { _ in UID.make() }
            _ = try save { doc in for (draft, id) in zip(drafts, ids) { _ = doc.addTask(draft, id: id) } }
        }
        MailPull.finish(outcome)
        return outcome
    }

    static func addToCalendar(_ request: EventRequest, apply: Bool = true) throws -> (outcome: EventOutcome, added: [GEvent], calendars: [GCalendar]) {
        var request = request
        let snap = try snapshot()
        if let ref = request.taskId, !ref.isEmpty {
            let task = try Ops.task(ref, in: snap)
            request.taskId = task.id
            if request.title.trimmingCharacters(in: .whitespaces).isEmpty { request.title = task.title }
        }
        let rules = CalendarRules.load()
        let calendars = try googleCalendars()
        var existing: [GEvent] = []
        if let text = request.day, let day = Ops.day(text, weekStart: snap.weekStart).flatMap({ $0 }),
           let start = Day.date(day), let end = Day.calendar.date(byAdding: .day, value: 1, to: start) {
            let owned = calendars.filter(\.writable).map(\.id)
            existing = try waitFor {
                var all: [GEvent] = []
                for id in owned { if let some = try? await GoogleCalendarAPI.events(id, from: start, to: end) { all += some } }
                return all
            }
        }
        let outcome = CalendarPlanner.plan(request, rules: rules, calendars: calendars, existing: existing, snap: snap)
        guard apply, outcome.questions.isEmpty, let first = outcome.plans.first else { return (outcome, [], calendars) }
        let plans = outcome.plans
        let offM = outcome.offM
        let added = try waitFor {
            var made: [GEvent] = []
            for plan in plans { made.append(try await GoogleCalendarAPI.insert(plan)) }
            for copy in offM { try? await GoogleCalendarAPI.delete(copy.calendarId, copy.id) }
            return made
        }
        if let taskId = request.taskId, let event = added.first {
            var p = TaskPatch()
            p.event = .some(EventLink(id: event.id, calendar: first.calendarId))
            p.due = .some(first.day)
            p.time = .some(first.allDay ? nil : first.start)
            if !first.allDay, let from = first.startDate, let to = first.endDate, to > from { p.duration = .some(Int(to.timeIntervalSince(from) / 60)) }
            try save { $0.updateTask(taskId, p) }
        }
        return (outcome, added, calendars)
    }

    /// A calendar as agents see it: its key and what it's for (from the rules), its labels.
    static func json(_ calendar: GCalendar, rules: CalendarRules) -> [String: Any] {
        var out: [String: Any] = ["id": calendar.id, "name": calendar.name, "writable": calendar.writable,
                                  "labels": calendar.labels.map(\.name).filter { !$0.isEmpty }]
        if let sub = rules.sub(for: calendar) {
            out["key"] = sub.key
            out["for"] = sub.about
            if let none = sub.none { out["no_label_means"] = none }
            if sub.dedupe { out["note"] = "kept deduplicated: nothing here that's also on another calendar" }
        }
        if calendar.primary { out["primary"] = true }
        return out
    }

    static func json(_ event: GEvent, calendars: [GCalendar]) -> [String: Any] {
        let calendar = calendars.first { $0.id == event.calendarId }
        var out: [String: Any] = ["id": event.id, "title": event.title, "calendar": calendar?.name ?? event.calendarId, "day": event.day,
                                  "all_day": event.allDay]
        if !event.allDay { out["start"] = Ops.iso(event.start); out["end"] = Ops.iso(event.end) }
        if let label = event.labelId.flatMap({ id in calendar?.labels.first { $0.id == id } }) { out["label"] = label.name }
        if !event.location.isEmpty { out["location"] = event.location }
        if !event.description.isEmpty { out["description"] = event.description }
        return out
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
