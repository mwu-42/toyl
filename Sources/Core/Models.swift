import Foundation

// What's in toyl.json, read into types. The file itself stays a plain dictionary (see `Doc`), so
// whatever toyl doesn't know about (tod's canvas layout, fields Oyl adds) is carried along as it
// was; these are views of it.

/// Days as toyl (and tod, and Oyl) write them: "2026-11-21", in the Mac's own time zone.
enum Day {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        return calendar
    }()

    static func string(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    static func today(_ now: Date = Date()) -> String { string(now) }

    /// The start of the day, if it's a real one.
    static func date(_ day: String) -> Date? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              (1...12).contains(parts[1]), (1...31).contains(parts[2]), parts[0] > 1900,
              let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])),
              calendar.component(.day, from: date) == parts[2] else { return nil }
        return date
    }

    static func adding(_ days: Int, to day: String) -> String? {
        date(day).flatMap { calendar.date(byAdding: .day, value: days, to: $0) }.map(string)
    }

    /// Whole days from `from` to `to` (negative if `to` is earlier).
    static func between(_ from: String, _ to: String) -> Int? {
        guard let a = date(from), let b = date(to) else { return nil }
        return calendar.dateComponents([.day], from: a, to: b).day
    }

    /// When something's due: at its time, or the very end of its day.
    static func moment(_ day: String?, _ time: String?) -> Date? {
        let parts = (day ?? "").split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        let clock = (time ?? "").split(separator: ":").compactMap { Int($0) }
        let (hour, minute, second) = clock.count == 2 ? (clock[0], clock[1], 0) : (23, 59, 59)
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2],
                                                  hour: hour, minute: minute, second: second))
    }

    /// "HH:MM" for a moment.
    static func clock(_ date: Date) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour!, parts.minute!)
    }

    static func isValid(_ day: String?) -> Bool { day.flatMap(date) != nil }

    static func isValidTime(_ time: String?) -> Bool {
        guard let parts = time?.split(separator: ":").compactMap({ Int($0) }), parts.count == 2 else { return false }
        return (0...23).contains(parts[0]) && (0...59).contains(parts[1])
    }
}

/// Milliseconds since 1970, as tod keeps its moments.
enum Moment {
    static func ms(_ date: Date) -> Int { Int((date.timeIntervalSince1970 * 1000).rounded(.down)) }

    static func date(_ value: Any?) -> Date? {
        (value as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) }
    }
}

/// A new id, made the way tod makes them (seven random characters, then three from the clock).
enum UID {
    static func make() -> String {
        let digits = Array("0123456789abcdefghijklmnopqrstuvwxyz")
        return String((0..<7).map { _ in digits.randomElement()! }) + String(String(Moment.ms(Date()), radix: 36).suffix(3))
    }
}

struct Subtask: Identifiable, Equatable, Hashable {
    let id: String
    var title: String
    var done: Bool

    init(id: String = UID.make(), title: String, done: Bool = false) {
        self.id = id
        self.title = title
        self.done = done
    }

    init?(entry: Any) {
        guard let entry = entry as? [String: Any] else { return nil }
        id = entry["id"] as? String ?? UID.make()
        title = entry["title"] as? String ?? entry["text"] as? String ?? ""
        done = entry["done"] as? Bool ?? false
    }

    var entry: [String: Any] { ["id": id, "title": title, "done": done] }
}

/// A task's event on google calendar, once it's been put there.
struct EventLink: Equatable, Hashable {
    let id: String          // the event's id in google calendar
    let calendar: String    // its google calendar's id
    /// The task follows the event (dropped onto it): it takes the event's day, time and list, and
    /// toyl never changes the event. Otherwise (put on the calendar from toyl) they keep in step
    /// both ways.
    var follows = false
    /// Where the two last agreed: the task's day, time, length and title then (`signature`), and
    /// when the event had last been changed then (ms). So a sync can tell which of them moved
    /// since, rather than guessing from the task's last edit (a sublist tick isn't a move).
    var agreed: String?
    var seen: Double?

    init(id: String, calendar: String, follows: Bool = false, agreed: String? = nil, seen: Double? = nil) {
        self.id = id
        self.calendar = calendar
        self.follows = follows
        self.agreed = agreed
        self.seen = seen
    }

    var entry: [String: Any] {
        var e: [String: Any] = ["id": id, "calendar": calendar]
        if follows { e["follows"] = true }
        if let agreed { e["agreed"] = agreed }
        if let seen { e["seen"] = seen }
        return e
    }

    /// What of a task its event keeps in step with.
    static func signature(_ task: TaskModel) -> String {
        [task.due ?? "", task.time ?? "", task.duration.map(String.init) ?? "", task.title].joined(separator: "|")
    }
}

/// The email a task was pulled from: which inbox, the message, who sent it, and a link to it.
struct MailLink: Equatable, Hashable {
    let account: String     // "gmail" or "outlook"
    let id: String          // the message's id there
    let from: String
    let subject: String
    let link: String?

    var entry: [String: Any] {
        var e: [String: Any] = ["account": account, "id": id, "from": from, "subject": subject]
        if let link { e["link"] = link }
        return e
    }

    init(account: String, id: String, from: String, subject: String, link: String?) {
        self.account = account
        self.id = id
        self.from = from
        self.subject = subject
        self.link = link
    }

    init?(entry e: Any?) {
        guard let e = e as? [String: Any], let id = e["id"] as? String else { return nil }
        account = e["account"] as? String ?? "email"
        self.id = id
        from = e["from"] as? String ?? ""
        subject = e["subject"] as? String ?? ""
        link = e["link"] as? String
    }
}

/// A project inside a list: a big piece of work, its tasks under it.
struct ProjectModel: Identifiable, Equatable, Hashable {
    let id: String
    var name: String
    var notes: String
    /// The sublist it's inside, if it's a sublist of a sublist (one deep: a list, a sublist, one more).
    var parent: String?
    /// Its own color ("#rrggbb"), a faint fill in its tasks' circles (only a sublist's, not one inside one).
    var color: String?

    init?(entry: Any) {
        guard let e = entry as? [String: Any], let id = e["id"] as? String else { return nil }
        self.id = id
        name = e["name"] as? String ?? ""
        notes = e["notes"] as? String ?? ""
        parent = (e["parent"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        color = ListModel.hex(e["color"])
    }
}

/// A journal entry: a few words written for a day, a strip of paper in the journal's collection,
/// with how much it matters (0 by default, up to 3).
struct JournalEntry: Identifiable, Equatable, Hashable {
    let id: String
    var day: String
    var text: String
    var importance: Int
    var createdAt: Date

    init(id: String, day: String, text: String, importance: Int = 0, createdAt: Date = Date()) {
        self.id = id
        self.day = day
        self.text = text
        self.importance = min(max(importance, 0), 3)
        self.createdAt = createdAt
    }

    init?(entry: Any) {
        guard let e = entry as? [String: Any], let id = e["id"] as? String, let day = e["day"] as? String, Day.date(day) != nil else { return nil }
        self.init(id: id, day: day, text: e["text"] as? String ?? "", importance: (e["importance"] as? NSNumber)?.intValue ?? 0,
                  createdAt: Moment.date(e["createdAt"]) ?? Date())
    }
}

/// The Canvas assignment a task is for: its id there (kind and number), its course, and its page.
struct CanvasLink: Equatable, Hashable {
    let id: String          // "assignment:123", "quiz:45", "discussion_topic:67"
    let course: String
    let url: String?
    /// When Canvas last said it's due ("2026-12-01 23:59"): the task moves only when Canvas's own
    /// date changes, never back from where it was moved here.
    var due: String?

    var entry: [String: Any] {
        var e: [String: Any] = ["id": id, "course": course]
        if let url { e["url"] = url }
        if let due { e["due"] = due }
        return e
    }

    init(id: String, course: String, url: String?, due: String? = nil) {
        self.id = id
        self.course = course
        self.url = url
        self.due = due
    }

    init?(entry e: Any?) {
        guard let e = e as? [String: Any], let id = e["id"] as? String else { return nil }
        self.id = id
        course = e["course"] as? String ?? ""
        url = e["url"] as? String
        due = e["due"] as? String
    }
}

struct TaskModel: Identifiable, Equatable, Hashable {
    let id: String
    var listId: String
    var sectionId: String
    var title: String
    var notes: String
    var due: String?        // a deadline: "YYYY-MM-DD"
    var time: String?       // "HH:MM"
    var target: String?     // an aim, a day to have it done by roughly (can slip): "YYYY-MM-DD"
    var kept: Date?         // last looked over and kept (Oyl's)
    var subtasks: [Subtask]
    var done: Bool
    var doneAt: Date?
    var createdAt: Date
    var updatedAt: Date?
    var order: Double
    var repeats: TodRepeat?
    var tags: [String]
    var pinned: Bool
    /// Its own color (or a shade of its list's), for its check circle; else its list's.
    var color: String?
    var someday: Bool
    var duration: Int?      // minutes it should take
    var spent: Int          // seconds timed on it
    var event: EventLink?
    var source: String?
    /// The email it came from, if it was pulled from one.
    var email: MailLink?
    var isFromEmail: Bool { email != nil || source == "email" }
    /// The Canvas assignment it's for, if it came from Canvas.
    var canvas: CanvasLink?
    /// The project (in its list) it's part of, if any.
    var project: String?
    /// The task this one came back from, if it's the next of a repeating one.
    var repeatOf: String?

    var isIdea: Bool { listId == ListModel.dump }
    var dueDate: Date? { Day.moment(due, time) }
    var targetDate: Date? { Day.moment(target, nil) }

    /// Past its deadline.
    func isLate(at now: Date) -> Bool { !done && (dueDate.map { $0 < now } ?? false) }

    /// How long till its deadline (its day's time, else the end of its day), for a timer that runs
    /// out then: only while it's ahead, and a week away at most (as long as a timer goes).
    func untilDeadline(at now: Date = Date()) -> Double? {
        guard !done, let deadline = dueDate else { return nil }
        let left = deadline.timeIntervalSince(now)
        return left >= 60 && left <= 7 * 86400 ? left : nil
    }

    /// Where a late one goes when it's put off: today, or tomorrow once its time today has gone
    /// by (its time kept). Nil when it isn't late.
    func postponed(at now: Date = Date()) -> String? {
        guard isLate(at: now) else { return nil }
        let today = Day.today(now)
        if time != nil, let moment = Day.moment(today, time), moment <= now { return Day.adding(1, to: today) }
        return today
    }

    /// Past the day it was aimed at.
    func hasSlipped(at now: Date) -> Bool {
        guard !done, let target else { return false }
        return target < Day.today(now)
    }

    /// The day that matters most for it: its deadline, else its aim.
    var day: String? { due ?? target }

    func hasTag(_ tag: String) -> Bool { tags.contains { $0.caseInsensitiveCompare(tag) == .orderedSame } }

    var subtaskProgress: (done: Int, total: Int) { (subtasks.filter(\.done).count, subtasks.count) }

    /// Read from one of toyl.json's tasks; `sections` is each list's section ids, to put a task
    /// whose list or section has gone where tod would (the inbox, its list's first section).
    init(id: String, entry e: [String: Any], sections: [String: [String]]) {
        self.id = id
        var listId = e["listId"] as? String ?? ListModel.inbox
        if sections[listId] == nil { listId = ListModel.inbox }
        self.listId = listId
        let column = e["columnId"] as? String ?? ""
        let lanes = sections[listId] ?? []
        sectionId = lanes.contains(column) ? column : lanes.first ?? column
        title = e["title"] as? String ?? ""
        notes = e["notes"] as? String ?? ""
        due = Self.text(e["due"])
        time = Self.text(e["time"])
        target = Self.text(e["target"])
        kept = Moment.date(e["kept"])
        subtasks = (e["subtasks"] as? [Any] ?? []).compactMap(Subtask.init(entry:))
        done = e["done"] as? Bool ?? false
        doneAt = Moment.date(e["doneAt"])
        createdAt = Moment.date(e["createdAt"]) ?? Date(timeIntervalSince1970: 0)
        updatedAt = Moment.date(e["updatedAt"])
        order = (e["order"] as? NSNumber)?.doubleValue ?? 0
        repeats = (e["repeat"] as? String).flatMap(TodRepeat.init(rawValue:))
        tags = Self.tags(e["tags"])
        pinned = e["pinned"] as? Bool ?? false
        color = (e["color"] as? String).flatMap { ListModel.hex($0) }
        someday = e["someday"] as? Bool ?? false
        duration = (e["duration"] as? NSNumber)?.intValue
        spent = (e["spent"] as? NSNumber)?.intValue ?? 0
        if let link = e["event"] as? [String: Any], let id = link["id"] as? String, let calendar = link["calendar"] as? String {
            event = EventLink(id: id, calendar: calendar, follows: link["follows"] as? Bool ?? false,
                              agreed: link["agreed"] as? String, seen: (link["seen"] as? NSNumber)?.doubleValue)
        } else {
            event = nil
        }
        source = e["source"] as? String
        email = MailLink(entry: e["email"])
        canvas = CanvasLink(entry: e["canvas"])
        project = TaskModel.text(e["project"])
        repeatOf = e["repeatOf"] as? String
    }

    static func text(_ value: Any?) -> String? {
        (value as? String).flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
    }

    /// Tags as kept: unique (whatever their case), without "#".
    static func tags(_ value: Any?) -> [String] {
        var seen = Set<String>()
        return (value as? [Any] ?? []).compactMap { $0 as? String }
            .map { $0.hasPrefix("#") ? String($0.dropFirst()) : $0 }
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }
}

struct SectionModel: Identifiable, Equatable, Hashable {
    let id: String
    var name: String
}

struct ListModel: Identifiable, Equatable, Hashable {
    static let inbox = "inbox"
    /// tod's brain dump, which toyl calls ideas.
    static let dump = "dump"
    static let dumpUnsorted = "dump-ideas"

    let id: String
    var name: String
    var color: String
    var sections: [SectionModel]
    /// Its projects: the big pieces of work inside it (an essay, a club event), each holding tasks.
    var projects: [ProjectModel]
    var group: String?
    var notes: String
    var archived: Bool
    var createdAt: Date?

    var isInbox: Bool { id == Self.inbox }
    var isDump: Bool { id == Self.dump }
    /// A smart place of its own in the sidebar, not one of your lists.
    var isSpecial: Bool { isInbox || isDump }
    var firstSection: String { sections.first?.id ?? "" }
    /// Its #name: its letters and digits, run together ("💻 cs 106b" is #cs106b).
    var handle: String { TodQuick.words(name).joined() }

    /// The mark its name starts with, shown in place of a dot: an emoji ("🌲 treehacks") as it is,
    /// a symbol ("♡", "✩ a") in the list's color.
    var mark: Mark? { Mark(name) }

    /// The emoji its name starts with, if it does.
    var emoji: String? { mark.flatMap { $0.isEmoji ? $0.text : nil } }

    /// A color made lighter (toward white, `amount` > 0) or darker (< 0).
    static func shade(_ color: String, _ amount: Double) -> String {
        let digits = color.dropFirst()
        guard digits.count == 6, let value = Int(digits, radix: 16) else { return color }
        let parts = [(value >> 16) & 255, (value >> 8) & 255, value & 255].map { part -> Int in
            let d = Double(part)
            return Int((amount >= 0 ? d + (255 - d) * amount : d * (1 + amount)).rounded())
        }
        return String(format: "#%02x%02x%02x", parts[0], parts[1], parts[2])
    }

    /// Emoji to choose from for a list (right-click › emoji).
    static let emojiChoices = ["📚", "📖", "💻", "🧑‍💻", "🧮", "🤓", "🔬", "🧪", "✍️", "📝", "🎓", "🎨", "🎵", "🏃",
                               "⚽️", "🏠", "💼", "💰", "🛒", "✈️", "🌲", "🌿", "🌸", "🥢", "❤️", "⭐️"]

    /// Its name without the mark it starts with.
    var bareName: String {
        guard let mark, !isSpecial else { return displayName }
        return mark.rest.isEmpty ? name : mark.rest
    }

    /// What it's called in toyl: the inbox and the brain dump by their places' names.
    var displayName: String {
        if isInbox { return "inbox" }
        if isDump { return "ideas" }
        return name
    }

    init?(entry e: [String: Any]) {
        guard let id = e["id"] as? String else { return nil }
        self.id = id
        let isDump = id == Self.dump || e["kind"] as? String == "dump"
        name = e["name"] as? String ?? ""
        color = Self.hex(e["color"]) ?? (isDump ? "#8c8c8c" : "#5a5a5a")
        sections = (e["columns"] as? [Any] ?? []).compactMap { column in
            guard let column = column as? [String: Any], let id = column["id"] as? String else { return nil }
            return SectionModel(id: id, name: column["name"] as? String ?? "")
        }
        projects = (e["projects"] as? [Any] ?? []).compactMap { ProjectModel(entry: $0) }
        group = TaskModel.text(e["group"])
        notes = e["notes"] as? String ?? ""
        archived = e["archived"] as? Bool ?? false
        createdAt = Moment.date(e["createdAt"])
    }

    func project(_ id: String?) -> ProjectModel? { id.flatMap { id in projects.first { $0.id == id } } }

    /// A sublist's parent, if it's inside another that's still there.
    func parent(of project: ProjectModel) -> ProjectModel? {
        project.parent.flatMap { id in projects.first { $0.id == id && $0.id != project.id && $0.parent == nil } }
    }

    /// 1 for a sublist, 2 for one inside one (deeper isn't kept: one whose parent is itself inside
    /// another counts as its parent's sibling).
    func depth(of project: ProjectModel) -> Int { parent(of: project) == nil ? 1 : 2 }

    /// The sublists in order, each followed by those inside it.
    var projectTree: [(project: ProjectModel, depth: Int)] {
        let tops = projects.filter { parent(of: $0) == nil }
        return tops.flatMap { top in [(top, 1)] + projects.filter { parent(of: $0)?.id == top.id }.map { ($0, 2) } }
    }

    /// The color a sublist's tasks are filled with: its own, or (one inside one) its parent's.
    func fill(of id: String?) -> String? {
        guard let project = project(id) else { return nil }
        if let parent = parent(of: project) { return parent.color }
        return project.color
    }

    /// "#rrggbb", lowercased, if it is one.
    static func hex(_ value: Any?) -> String? {
        guard let text = (value as? String)?.lowercased(), text.count == 7, text.hasPrefix("#"),
              text.dropFirst().allSatisfy(\.isHexDigit) else { return nil }
        return text
    }

    /// tod's palette, for a new list's color.
    static let palette = ["#3b5bdb", "#2f9bd6", "#14958a", "#4c9a6a", "#7a9a2e", "#d19a1c",
                          "#e8772e", "#c8553d", "#d6457a", "#9b4dca", "#6c5ce7", "#5a5a5a"]

    /// The palette, and `chosen` after it if it's one of its own (from the color panel).
    static func palette(with chosen: String?) -> [String] {
        guard let chosen, !palette.contains(chosen) else { return palette }
        return palette + [chosen]
    }
}

/// The mark a name starts with: an emoji, shown as it is, or a symbol (♡ ✩ ✶ ★), shown in its
/// list's (or calendar's) color.
struct Mark: Equatable, Hashable {
    let text: String
    let isEmoji: Bool
    /// The name after it.
    let rest: String

    init?(_ name: String) {
        guard let first = name.first, !first.isASCII, !first.isLetter, !first.isNumber else { return nil }
        let scalars = first.unicodeScalars
        let emoji = scalars.contains { $0.properties.isEmojiPresentation || $0.value == 0xFE0F }
        let symbol = scalars.allSatisfy { [.otherSymbol, .mathSymbol, .dashPunctuation, .otherPunctuation].contains($0.properties.generalCategory) }
        guard emoji || symbol else { return nil }
        text = String(first)
        isEmoji = emoji
        rest = name.dropFirst().trimmingCharacters(in: .whitespaces)
    }
}

/// A heading in the sidebar that lists go under: school, work, clubs (an area, in Things' and
/// Oyl's word for it).
struct GroupModel: Identifiable, Equatable, Hashable {
    let id: String
    var name: String

    init?(entry e: [String: Any]) {
        guard let id = e["id"] as? String else { return nil }
        self.id = id
        name = e["name"] as? String ?? ""
    }
}

/// A saved filter: a smart list of its own, from a query ("#school due:week").
struct FilterModel: Identifiable, Equatable, Hashable {
    let id: String
    var name: String
    var query: String

    init?(entry e: [String: Any]) {
        guard let id = e["id"] as? String else { return nil }
        self.id = id
        name = e["name"] as? String ?? ""
        query = e["query"] as? String ?? ""
    }
}

/// A timer: a countdown (a focus session on a task, or "10m tea"), or a stopwatch timing a task
/// for as long as it takes. Kept in toyl.json, so the command line, the MCP server and Oyl's
/// notch see the same ones.
struct TimerModel: Identifiable, Equatable, Hashable {
    enum Kind: String { case countdown, stopwatch }

    let id: String              // a UUID, as Oyl's timers have
    var label: String
    var taskId: String?
    var kind: Kind
    var duration: Double        // a countdown's length, in seconds
    var endsAt: Date?           // a running countdown's end
    var pausedLeft: Double?     // a paused countdown's time left
    var startedAt: Date
    var elapsed: Double         // a stopwatch's time before this run
    var runningSince: Date?     // a running stopwatch's start
    var pin: Bool               // held on Oyl's notch
    /// Started with no length said, so it runs till its task's deadline, and follows it when the
    /// task's day or time changes.
    var untilDue = false
    /// Oyl's notch is showing it (and rings it, while Oyl's open).
    var mirroredByOyl = false

    var isRunning: Bool { kind == .countdown ? endsAt != nil : runningSince != nil }

    func remaining(at now: Date) -> Double {
        if let endsAt { return max(endsAt.timeIntervalSince(now), 0) }
        return pausedLeft ?? duration
    }

    /// How long it's been worked on so far.
    func worked(at now: Date) -> Double {
        switch kind {
        case .countdown: return max(duration - remaining(at: now), 0)
        case .stopwatch: return elapsed + (runningSince.map { max(now.timeIntervalSince($0), 0) } ?? 0)
        }
    }

    func isFinished(at now: Date) -> Bool { kind == .countdown && (endsAt.map { $0 <= now } ?? false) }

    /// One running till its task's deadline, moved to that task's deadline now (nil: it's where it
    /// should be, or the deadline's gone, past, or more than a week off, when it's left as it is).
    func following(_ task: TaskModel?, at now: Date = Date()) -> TimerModel? {
        guard untilDue, kind == .countdown, let end = endsAt, let task, !task.done, let deadline = task.dueDate,
              abs(deadline.timeIntervalSince(end)) > 1, deadline > now, deadline.timeIntervalSince(now) <= 7 * 86400 else { return nil }
        var moved = self
        moved.duration = max(duration + deadline.timeIntervalSince(end), 1)
        moved.endsAt = deadline
        return moved
    }

    /// The countdown ring's fill, 1 → 0.
    func fractionLeft(at now: Date) -> Double { duration > 0 ? remaining(at: now) / duration : 0 }

    init(id: String = UUID().uuidString, label: String, taskId: String?, kind: Kind, duration: Double, now: Date = Date(), pin: Bool = false) {
        self.id = id
        self.label = label
        self.taskId = taskId
        self.kind = kind
        self.duration = duration
        endsAt = kind == .countdown ? now.addingTimeInterval(duration) : nil
        pausedLeft = nil
        startedAt = now
        elapsed = 0
        runningSince = kind == .stopwatch ? now : nil
        self.pin = pin
    }

    init?(entry e: [String: Any]) {
        guard let id = e["id"] as? String else { return nil }
        self.id = id
        label = e["label"] as? String ?? ""
        taskId = TaskModel.text(e["task"])
        kind = Kind(rawValue: e["kind"] as? String ?? "") ?? .countdown
        duration = (e["duration"] as? NSNumber)?.doubleValue ?? 0
        endsAt = Moment.date(e["endsAt"])
        pausedLeft = (e["pausedLeft"] as? NSNumber)?.doubleValue
        startedAt = Moment.date(e["startedAt"]) ?? Date()
        elapsed = (e["elapsed"] as? NSNumber)?.doubleValue ?? 0
        runningSince = Moment.date(e["runningSince"])
        pin = e["pin"] as? Bool ?? false
        untilDue = e["untilDue"] as? Bool ?? false
        mirroredByOyl = e["oyl"] as? Bool ?? false
    }

    /// The fields toyl writes (any others, like Oyl's "oyl", are left as they are).
    static let fields = ["id", "label", "task", "kind", "duration", "endsAt", "pausedLeft", "startedAt", "elapsed", "runningSince", "pin", "untilDue"]

    var entry: [String: Any] {
        var e: [String: Any] = ["id": id, "label": label, "kind": kind.rawValue, "duration": duration,
                                "startedAt": Moment.ms(startedAt), "elapsed": elapsed, "pin": pin]
        if let taskId { e["task"] = taskId }
        if let endsAt { e["endsAt"] = Moment.ms(endsAt) }
        if let pausedLeft { e["pausedLeft"] = pausedLeft }
        if let runningSince { e["runningSince"] = Moment.ms(runningSince) }
        if untilDue { e["untilDue"] = true }
        return e
    }
}

/// A timer that's over: how long it ran, and what for.
struct TimerEntry: Identifiable, Equatable, Hashable {
    let id: String
    let label: String
    let taskId: String?
    let seconds: Double
    let ended: Date
    let kind: TimerModel.Kind

    init(timer: TimerModel, seconds: Double, ended: Date) {
        id = timer.id
        label = timer.label
        taskId = timer.taskId
        self.seconds = seconds
        self.ended = ended
        kind = timer.kind
    }

    init?(entry e: [String: Any]) {
        guard let id = e["id"] as? String else { return nil }
        self.id = id
        label = e["label"] as? String ?? ""
        taskId = TaskModel.text(e["task"])
        seconds = (e["seconds"] as? NSNumber)?.doubleValue ?? 0
        ended = Moment.date(e["ended"]) ?? Date()
        kind = TimerModel.Kind(rawValue: e["kind"] as? String ?? "") ?? .countdown
    }

    var entry: [String: Any] {
        var e: [String: Any] = ["id": id, "label": label, "seconds": seconds.rounded(), "ended": Moment.ms(ended), "kind": kind.rawValue]
        if let taskId { e["task"] = taskId }
        return e
    }
}
