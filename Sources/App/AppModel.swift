import AppKit
import Combine
import SwiftUI

/// One of the window's panels, which can go in any order.
enum Panel: String, CaseIterable {
    case calendar, tasks, details

    static let standard: [Panel] = [.tasks, .details, .calendar]

    /// What the owner calls it.
    var name: String {
        switch self {
        case .calendar: return "calendar"
        case .tasks: return "page"
        case .details: return "description"
        }
    }
}

/// What the window's showing and doing: the place picked in the sidebar, the tasks selected, the
/// filter, how each place is sorted and grouped, and every change made from it.
@MainActor
final class AppModel: ObservableObject {
    let store: Store
    let timers: TimerEngine
    let calendar: CalendarBridge
    let mail: MailBridge
    let canvas: CanvasBridge
    /// toyl on your iPhone (see `PhoneLink`).
    private(set) var phone: PhoneLink!

    @Published var place: Place {
        didSet {
            guard place != oldValue else { return }
            doneShown = Self.donePage
            selection = []
            anchor = nil
            editing = nil
            hoveredTask = nil
            showAutosort = false
            if place != .search { filter = "" }
            defaults.set(place.key, forKey: "place")
        }
    }
    @Published var selection: Set<String> = []
    @Published var anchor: String?
    /// The task whose title is being edited in its row.
    @Published var editing: String?
    /// Where the click that started editing a title was (in the window, from its top left, as
    /// SwiftUI counts), for the caret to go there. Taken once.
    var editingAt: CGPoint?
    @Published var filter = "" { didSet { if filter != oldValue { pruneSelection() } } }
    @Published var showInspector: Bool { didSet { defaults.set(showInspector, forKey: "inspector") } }
    @Published var showSidebar: Bool { didSet { defaults.set(showSidebar, forKey: "sidebar") } }
    /// The calendar panel, on the right.
    @Published var showCalendar: Bool { didSet { defaults.set(showCalendar, forKey: "calendarPanel") } }
    /// The day the calendar panel shows; nil for today (whichever day that is).
    @Published var calendarDay: String?
    /// How wide the panels are (drag the line between them).
    @Published var sidebarWidth: CGFloat { didSet { defaults.set(Double(sidebarWidth), forKey: "width.sidebar") } }
    @Published var inspectorWidth: CGFloat { didSet { defaults.set(Double(inspectorWidth), forKey: "width.details") } }
    /// The calendar's width, one for each of day, week and month.
    @Published private var calendarWidths: [String: Double] { didSet { defaults.set(calendarWidths, forKey: "width.calendars") } }
    var calendarWidth: CGFloat {
        get { CGFloat(calendarWidths[calendarMode.rawValue] ?? Double(calendarMode.standardWidth)) }
        set { calendarWidths[calendarMode.rawValue] = Double(newValue) }
    }
    /// Day, week or month.
    @Published var calendarMode: CalendarMode { didSet { defaults.set(calendarMode.rawValue, forKey: "calendarMode"); wantShown() } }
    /// The window's panels, left to right (each shown or not): drag one by its grip to move it.
    @Published var panelOrder: [Panel] { didSet { defaults.set(panelOrder.map(\.rawValue), forKey: "panels.2") } }
    /// How tall the calendar's hours are (pinch, or ⌘= and ⌘-): 1 is 44 points an hour.
    @Published var calendarZoom: CGFloat { didSet { defaults.set(Double(calendarZoom), forKey: "calendarZoom") } }
    /// The fixed places, as the sidebar has them (drag to reorder; ⌘1–6 follow).
    @Published var placeOrder: [Place] { didSet { defaults.set(placeOrder.map(\.key), forKey: "placeOrder") } }
    static let places: [Place] = [.anytime, .inbox, .today, .inProgress, .ideas, .journal, .timers, .logbook]
    /// What's being dragged in the window (see `Drag`): set as a drag starts, so what it passes
    /// over can show where it'd go. Not watched: the rows it's over read it.
    var dragging: String?
    /// The page (the to-dos) showing: it can be hidden, leaving the calendar or the description to fill the window.
    @Published var showTasks: Bool { didSet { defaults.set(showTasks, forKey: "pagePanel") } }
    @Published var showDone = false { didSet { if showDone != oldValue { pruneSelection() } } }
    /// How many done ones a list shows (done, or "done" under a list): the latest, more on asking.
    /// Kept short, so the list stays a plain stack (see `Rows`).
    @Published var doneShown = AppModel.donePage
    static let donePage = 150
    /// How many done ones are left out just now (for the "more" line under them).
    private(set) var doneLeftOut = 0
    /// A sidebar item being renamed: "list:id", "group:id" or "filter:id".
    @Published var renaming: String?
    /// The panel whose edge has been dragged far enough past its narrowest that letting go closes it
    /// ("sidebar", or a `Panel`'s name): it fades meanwhile.
    @Published var closingPanel: String?
    /// Bumped to put the caret in the quick add field, or the filter.
    @Published var focusQuick = 0
    @Published var focusFilter = 0
    /// Shows what's typed in lower case too.
    @Published var lowercaseAll: Bool { didSet { defaults.set(lowercaseAll, forKey: "lowercaseAll") } }
    /// Autosort's guess for what's being typed into quick add.
    @Published var suggestWhileTyping: Bool { didSet { defaults.set(suggestWhileTyping, forKey: "suggest") } }
    @Published var collapsedGroups: Set<String> { didSet { defaults.set(Array(collapsedGroups), forKey: "collapsedGroups") } }
    @Published private var sorts: [String: String]
    @Published private var groupings: [String: String]
    /// Each place as a list or a board (kanban), as last picked.
    @Published private var views: [String: String]
    /// Steps the on-device model is coming up with, for the task with this id.
    @Published var thinking: String?
    /// The last thing done, said at the top right for a moment, then faded out.
    @Published var banner: String? {
        didSet {
            fadeBanner?.cancel()
            if bannerUndo != nil { bannerUndo = nil }
            guard banner != nil else { return }
            let fade = DispatchWorkItem { [weak self] in withAnimation(.easeOut(duration: 0.6)) { self?.banner = nil } }
            fadeBanner = fade
            DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: fade)
        }
    }
    /// The tasks the banner's "undo" brings back (just deleted), as they were.
    @Published private(set) var bannerUndo: [(id: String, entry: [String: Any])]?

    /// Says what was just deleted, with an "undo" by it (as TickTick does).
    func saidDeleted(_ text: String, _ deleted: [(id: String, entry: [String: Any])]) {
        banner = text
        bannerUndo = deleted.isEmpty ? nil : deleted
    }

    /// The banner's "undo": those tasks back as they were (not whatever ⌘Z would take back now, which
    /// may be something done since). Ones already back are left alone. It's a step of its own.
    func undoFromBanner() {
        guard let deleted = bannerUndo else { banner = nil; return }
        banner = nil
        let missing = deleted.filter { snap.task($0.id) == nil }
        guard !missing.isEmpty else { return }
        withAnimation(.snappy(duration: 0.25)) {
            store.change("undo delete") { doc in for item in missing where doc[task: item.id] == nil { doc[task: item.id] = item.entry } }
        }
        selection = Set(missing.map(\.id))
        anchor = missing.last?.id
    }
    private var fadeBanner: DispatchWorkItem?
    /// Autosort's suggestions for the inbox, showing.
    @Published var showAutosort = false
    /// Something being put on Google Calendar.
    @Published var calendarForm: EventForm?
    /// The heading whose + was clicked: a line under it to add a task straight there.
    @Published var addingTo: String?
    /// The task whose sublist is being added to, in its row (asked for: it isn't shown otherwise).
    @Published var addingSublist: String?
    /// The task whose timer's being chosen, after a swipe left: its lengths, minutes typed, a stopwatch.
    @Published var timerChooser: String?
    /// The task the pointer's over (for swiping it), and the swipe going on, if one is.
    var hoveredTask: String?
    /// The swipe going on: kept apart (in `swiping`), so a swipe redraws the rows, not the window.
    let swiping = Swiping()
    var swipe: Swipe? {
        get { swiping.swipe }
        set { swiping.swipe = newValue }
    }
    private var swipeTrack: (id: String, dx: CGFloat, dy: CGFloat, sideways: Bool?)?
    private var swallowMomentum = false
    private var swipeWatch: Any?

    struct Swipe: Equatable {
        var id: String
        var offset: CGFloat
    }

    /// How far a swipe goes before it does something: a soft swipe, then a hard one.
    /// - right, soft: in progress (or out of it) · hard: in progress with a timer going
    /// - left, soft: a timer on it (or its timer stopped) · hard: delete
    static let swipeReach: CGFloat = 110
    static let swipeHardReach: CGFloat = 240

    /// A rubber band, as iOS pulls: free for the first `free` points, then harder and harder,
    /// never past `free + give`.
    static func rubber(_ x: CGFloat, free: CGFloat = 200, give: CGFloat = 160) -> CGFloat {
        let size = abs(x)
        guard size > free else { return x }
        let pulled = free + (1 - 1 / ((size - free) * 0.55 / give + 1)) * give
        return x < 0 ? -pulled : pulled
    }

    private let defaults = Paths.defaults

    /// Headings folded shut (a click on a heading's name), kept across launches.
    @Published var folded: Set<String> = Set(Paths.defaults.stringArray(forKey: "folded") ?? []) {
        didSet { Paths.defaults.set(Array(folded), forKey: "folded") }
    }

    /// What a heading's fold is kept as: a list's, a sublist's or a tag's own heading the same
    /// wherever it shows; one of a place's own ("today", "late", a day, "done", "all") for that place alone.
    func foldKey(_ group: TaskGroup) -> String {
        let shared = ["project:", "list:", "tag:", "loose:", "off:", "section:"].contains { group.id.hasPrefix($0) }
        return shared ? group.id : place.key + "|" + group.id
    }

    /// Folded shut: only where its heading shows (a list leaves some out; a board names them all),
    /// so there's always a heading to open it again.
    func isFolded(_ group: TaskGroup) -> Bool { (onBoard || group.title != nil) && folded.contains(foldKey(group)) }

    /// Under a folded heading (its list's, or the sublist it's inside): its own heading's hidden too.
    func isTucked(_ group: TaskGroup) -> Bool {
        var parent = group.parent
        var seen: Set<String> = []
        while let id = parent, seen.insert(id).inserted, let above = groups.first(where: { $0.id == id }) {
            if isFolded(above) { return true }
            parent = above.parent
        }
        return false
    }

    /// Its tasks not shown: folded, or under a folded heading.
    func isShut(_ group: TaskGroup) -> Bool { isFolded(group) || isTucked(group) }

    /// The headings under this one (and under those), in order.
    func inside(_ group: TaskGroup) -> [TaskGroup] {
        var ids: Set<String> = [group.id]
        return groups.filter { other in
            guard let parent = other.parent, ids.contains(parent) else { return false }
            ids.insert(other.id)
            return true
        }
    }

    /// On a board: each column (a heading with none over it) and the headings shown inside it.
    var boardColumns: [(head: TaskGroup, inside: [TaskGroup])] {
        var out: [(head: TaskGroup, inside: [TaskGroup])] = []
        for group in groups {
            if group.parent != nil, let last = out.indices.last, out[last].head.id == group.parent || out[last].inside.contains(where: { $0.id == group.parent }) {
                out[last].inside.append(group)
            } else {
                out.append((group, []))
            }
        }
        return out
    }

    /// A board's column's tasks as shown, its heading's then those inside it.
    func shownTasks(of column: (head: TaskGroup, inside: [TaskGroup])) -> [TaskModel] {
        ([column.head] + column.inside).filter { !isShut($0) }.flatMap(\.tasks)
    }

    func fold(_ group: TaskGroup) {
        let id = foldKey(group)
        // At once, not animated: rows put back with a transition in the lazy list could stay unseen.
        var quiet = Transaction()
        quiet.disablesAnimations = true
        withTransaction(quiet) {
            if folded.contains(id) {
                folded.remove(id)
            } else {
                folded.insert(id)
                // What's folded away can't stay selected (⌘⌫ would delete what can't be seen).
                if let shut = groups.first(where: { $0.id == group.id }),
                   case let hidden = ([shut] + inside(shut)).flatMap(\.tasks).map(\.id), !hidden.isEmpty {
                    selection.subtract(hidden)
                    if let anchor, hidden.contains(anchor) { self.anchor = nil }
                    if let editing, hidden.contains(editing) { self.editing = nil }
                }
            }
        }
    }
    private var forwarding: [AnyCancellable] = []
    private var learned: (stamp: Int, classifier: Classifier)?

    init(store: Store, timers: TimerEngine, calendar: CalendarBridge) {
        self.store = store
        self.timers = timers
        self.calendar = calendar
        mail = MailBridge(store: store, calendar: calendar)
        canvas = CanvasBridge(store: store)
        // The window opens on all.
        place = .anytime
        showInspector = defaults.object(forKey: "inspector") as? Bool ?? true
        showSidebar = defaults.object(forKey: "sidebar") as? Bool ?? true
        showCalendar = defaults.object(forKey: "calendarPanel") as? Bool ?? true
        sidebarWidth = CGFloat(defaults.object(forKey: "width.sidebar") as? Double ?? 238)
        inspectorWidth = CGFloat(defaults.object(forKey: "width.details") as? Double ?? 322)
        var widths = defaults.dictionary(forKey: "width.calendars") as? [String: Double] ?? [:]
        if widths.isEmpty, let old = defaults.object(forKey: "width.calendar") as? Double { widths["day"] = old }
        calendarWidths = widths
        calendarMode = CalendarMode(rawValue: defaults.string(forKey: "calendarMode") ?? "") ?? .day
        let saved = (defaults.stringArray(forKey: "panels.2") ?? []).compactMap(Panel.init(rawValue:))
        calendarZoom = CGFloat(defaults.object(forKey: "calendarZoom") as? Double ?? 1)
        showTasks = defaults.object(forKey: "pagePanel") as? Bool ?? true
        let places = (defaults.stringArray(forKey: "placeOrder") ?? []).compactMap(Place.init(key:))
        // A place new since the order was saved goes at the end of it.
        let known = places.filter(Self.places.contains)
        placeOrder = Set(known).count == known.count ? known + Self.places.filter { !known.contains($0) } : Self.places
        panelOrder = Set(saved) == Set(Panel.allCases) && saved.count == Panel.allCases.count ? saved : Panel.standard
        lowercaseAll = defaults.bool(forKey: "lowercaseAll")
        suggestWhileTyping = defaults.object(forKey: "suggest") as? Bool ?? true
        collapsedGroups = Set(defaults.stringArray(forKey: "collapsedGroups") ?? [])
        sorts = defaults.dictionary(forKey: "sorts") as? [String: String] ?? [:]
        groupings = defaults.dictionary(forKey: "groupings") as? [String: String] ?? [:]
        views = defaults.dictionary(forKey: "views") as? [String: String] ?? [:]
        // What's shown follows the list, the timers and the calendar.
        forwarding = [
            store.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() },
            // Not the timers' every-second tick (that would redraw the whole window each second
            // while one runs): only a timer ringing. Countdowns tick in their own small views.
            timers.$ringing.dropFirst().sink { [weak self] _ in self?.objectWillChange.send() },
            calendar.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() },
            mail.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() },
            canvas.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() },
        ]
        if case .list(let id) = place, store.snap.list(id) == nil { place = .today }
        // Upcoming isn't a place in the window any more.
        if place == .upcoming { place = .today }
        phone = PhoneLink(model: self, testing: Self.phoneTesting)
        startClock()
    }

    /// The time, to the minute, for what's shown by the day (today, late, the calendar's now
    /// line). It moves each minute, at midnight and on waking, whether a timer's going or not.
    @Published private(set) var clock = Date()
    private var clockTimer: Timer?
    private var clockWatch: [NSObjectProtocol] = []

    private func startClock() {
        let seconds = Calendar.current.component(.second, from: Date())
        let first = Timer(timeInterval: Double(60 - seconds) + 0.2, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.clock = Date()
                let every = Timer(timeInterval: 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.clock = Date() } }
                every.tolerance = 2
                RunLoop.main.add(every, forMode: .common)
                self.clockTimer = every
            }
        }
        RunLoop.main.add(first, forMode: .common)
        clockTimer = first
        let refresh: (Notification) -> Void = { [weak self] _ in MainActor.assumeIsolated { self?.clock = Date() } }
        clockWatch = [
            NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main, using: refresh),
            NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main, using: refresh),
        ]
    }

    var snap: Snapshot { store.snap }

    /// `toyl __phone` sets this: a fixed code and port, for trying the phone page out.
    nonisolated(unsafe) static var phoneTesting: (code: String, port: UInt16)?

    // MARK: - what's shown

    func sortMode(_ place: Place) -> SortMode { sorts[place.key].flatMap(SortMode.init(rawValue:)) ?? Views.defaultSort(place) }
    func groupMode(_ place: Place) -> GroupMode {
        let said = groupings[place.key].flatMap(GroupMode.init(rawValue:))
        return said == .section ? .none : said ?? Views.defaultGroup(place)
    }

    /// A list or a board. Timers are always their own page.
    func viewMode(_ place: Place) -> ViewMode {
        place == .timers ? .list : views[place.key].flatMap(ViewMode.init(rawValue:)) ?? .list
    }

    /// The place being looked at is a board.
    var onBoard: Bool { viewMode(place) == .kanban }

    func setView(_ mode: ViewMode, for place: Place) {
        guard place != .timers else { return }
        withAnimation(.snappy(duration: 0.25)) { views[place.key] = mode.rawValue }
        defaults.set(views, forKey: "views")
        addingTo = nil
        pruneSelection()
    }

    /// Between a list and a board (⌥⌘K).
    func toggleBoard() { setView(onBoard ? .list : .kanban, for: place) }

    func setSort(_ mode: SortMode, for place: Place) {
        sorts[place.key] = mode.rawValue
        defaults.set(sorts, forKey: "sorts")
    }

    func setGroup(_ mode: GroupMode, for place: Place) {
        groupings[place.key] = mode.rawValue
        defaults.set(groupings, forKey: "groupings")
    }

    var query: Query? {
        let text = filter.trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : Query.parse(text, weekStart: snap.weekStart)
    }

    /// What the place shows, grouped. Worked out once for each list, place, filter, sort and
    /// minute, not on every redraw (and every row that asks).
    var groups: [TaskGroup] {
        let now = Date()
        let board = onBoard
        let key = "\(store.version)|\(place.key)|\(filter)|\(sortMode(place).rawValue)|\(groupMode(place).rawValue)|\(showDone)|\(board)|\(doneShown)|\(Int(now.timeIntervalSince1970 / 60))"
        if let kept = groupsKept, kept.key == key { return kept.groups }
        var leftOut = 0
        let tasks = Views.tasks(for: place, in: snap, query: query, showDone: showDone, now: now)
        var made = Views.groups(tasks, place: place, mode: groupMode(place), sort: sortMode(place), snap: snap, now: now,
                                keepEmpty: place == .anytime && query == nil, sublists: true)
        // Today, then everything after it in order: the coming week a day at a time, then month by month.
        if place == .today {
            let later = Views.tasks(for: .upcoming, in: snap, query: query, now: now).filter { !$0.pinned }
            let ahead = Views.groups(later, place: .upcoming, mode: .day, sort: sortMode(place), snap: snap, now: now)
            if !ahead.isEmpty, let index = made.firstIndex(where: { $0.id == "today" }) { made[index].title = "today" }
            made += ahead
        }
        // Done ones shown (not in done, where they all are): on a board, at the foot of each
        // column; in a list, together under "done" at the bottom, the latest first.
        if showDone, place != .logbook {
            var done: [TaskModel] = []
            var emptied: Set<String> = []
            for index in made.indices {
                let finished = made[index].tasks.filter(\.done)
                guard !finished.isEmpty else { continue }
                let open = made[index].tasks.filter { !$0.done }
                made[index].tasks = board ? open + finished : open
                if !board, open.isEmpty { emptied.insert(made[index].id) }
                done += finished
            }
            // A heading left with nothing goes (not all's lists, a list's own sublists, or the one a
            // list starts with), unless one under it still has something.
            let keepsEmpty = place == .anytime && query == nil
            var holding: Set<String> = []
            for index in made.indices.reversed() {
                let group = made[index]
                let goes = emptied.contains(group.id) && !keepsEmpty && !(group.big && !group.underList) && !group.id.hasPrefix("loose:")
                    && !holding.contains(group.id)
                if goes { made.remove(at: index) } else if let parent = group.parent { holding.insert(parent) }
            }
            if !board, !done.isEmpty {
                let latest = done.sorted { ($0.doneAt ?? $0.createdAt, $0.id) > ($1.doneAt ?? $1.createdAt, $1.id) }
                made.append(TaskGroup(id: "done", title: "done", tasks: Array(latest.prefix(doneShown))))
                leftOut = max(latest.count - doneShown, 0)
            }
        }
        // Done: the latest so many (newest first, so the oldest days go).
        if place == .logbook {
            var room = doneShown
            for index in made.indices {
                let total = made[index].tasks.count
                made[index].tasks = Array(made[index].tasks.prefix(room))
                leftOut += total - made[index].tasks.count
                room -= made[index].tasks.count
            }
            made.removeAll { $0.tasks.isEmpty }
        }
        doneLeftOut = leftOut
        groupsKept = (key, made)
        return made
    }
    private var groupsKept: (key: String, groups: [TaskGroup])?

    /// The tasks shown, in order (none of a folded heading's).
    var visible: [TaskModel] { groups.filter { !isShut($0) }.flatMap(\.tasks) }

    var selectedTasks: [TaskModel] { selection.compactMap { snap.task($0) } }
    var selectedTask: TaskModel? { selection.count == 1 ? snap.task(selection.first!) : nil }

    func title(_ place: Place) -> String {
        switch place {
        case .inbox: return "inbox"
        case .today: return "chronological"
        case .upcoming: return "upcoming"
        case .anytime: return "all"
        case .logbook: return "done"
        case .ideas: return "ideas"
        case .timers: return "timers"
        case .journal: return "journal"
        case .inProgress: return "in progress"
        case .search: return "everything"
        case .list(let id): return snap.list(id).map { display($0.displayName) } ?? "list"
        case .tag(let tag): return "#" + tag
        case .filter(let id): return snap.filters.first { $0.id == id }.map { display($0.name) } ?? "filter"
        }
    }

    func icon(_ place: Place) -> String {
        switch place {
        case .inbox: return "tray"
        case .today: return "calendar.day.timeline.left"
        case .upcoming: return "calendar"
        case .anytime: return "square.stack"
        case .logbook: return "checkmark.circle"
        case .ideas: return "lightbulb"
        case .timers: return "timer"
        case .journal: return "book"
        case .inProgress: return "circle.lefthalf.filled"
        case .search: return "magnifyingglass"
        case .list: return "circle.fill"
        case .tag: return "number"
        case .filter: return "line.3.horizontal.decrease"
        }
    }

    /// How many a place has, for the sidebar: worked out once for each list and minute.
    func count(_ place: Place) -> Int {
        switch place {
        case .logbook, .timers, .search, .journal: return 0
        default:
            let stamp = "\(store.version)|\(Int(Date().timeIntervalSince1970 / 60))"
            if countsStamp != stamp {
                countsStamp = stamp
                counts = [:]
            }
            if let kept = counts[place.key] { return kept }
            let counted = Views.count(place, in: snap)
            counts[place.key] = counted
            return counted
        }
    }
    private var counts: [String: Int] = [:]
    private var countsStamp = ""

    var lateCount: Int { snap.tasks.filter { $0.isLate(at: Date()) && $0.due != Day.today() }.count }

    /// What's typed, shown as typed (or in lower case, if that's asked for).
    func display(_ text: String) -> String { lowercaseAll ? text.lowercased() : text }

    // MARK: - adding

    /// Adds what's typed into quick add, filed by where you are: in a list, into it (into a
    /// section, if one's given); in today, due today; in someday, put off; in a tag, tagged; in
    /// ideas, an idea. What's typed wins over all of that. The new task's id.
    @discardableResult
    func quickAdd(_ text: String, section group: TaskGroup? = nil) -> String? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if let note = Quick.note(text) { return add(note, under: group).first }
        let q = Quick.parse(text, lists: snap.lists, weekStart: snap.weekStart)
        let draft = filed(q, under: group)
        var id = ""
        withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
            id = store.add(draft)
            selection = [id]
            anchor = id
            editing = nil
        }
        // Added on the in progress page: in progress.
        if place == .inProgress, snap.task(id) != nil { toggleInProgress(id) }
        // "/timer" in it: a timer on it straight away (a length said in the line, "~30m", before its deadline).
        if let ask = q.timer, let task = snap.task(id) {
            timers.start(task: task, minutes: (ask.minutes ?? q.duration).map(Double.init), stopwatch: ask.stopwatch)
        }
        return id
    }

    /// A note pasted in (quick add, a + line, quick entry): a task for each line, read as quick add
    /// reads it, in one step. The heading says where they go (`Quick.noteHome`); without one, each
    /// goes where quick add would put it (from quick entry, `byPlace: false`, only where it says).
    @discardableResult
    func add(_ note: Quick.Note, under group: TaskGroup? = nil, byPlace: Bool = true) -> [String] {
        let home = note.heading.map { Quick.noteHome($0, lists: snap.lists, here: projectHome(under: group)) }
        let list = home.map { $0.listId ?? projectHome(under: group) }
        let project = home?.newProject != nil ? UID.make() : home?.project
        let drafts = note.items.map { line -> TaskDraft in
            var q = Quick.parse(line, lists: snap.lists, weekStart: snap.weekStart)
            let toHome = list != nil && q.listId == nil && q.newList == nil && !q.idea
            if toHome { q.listId = list }
            var draft = byPlace ? filed(q, under: group) : q.draft(source: "quick entry")
            if !byPlace, draft.listId == nil, draft.newListName == nil, suggestWhileTyping, let guess = suggestion(for: draft.title) { draft.listId = guess.list.id }
            if toHome { draft.project = project }
            if draft.newListName != nil { draft.newListId = UID.make() }
            return draft
        }
        let ids = drafts.map { _ in UID.make() }
        withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
            store.change("add \(ids.count)") { doc in
                if let list, let project, let name = home?.newProject { doc.addProject(to: list, name: name, id: project) }
                // Each at the top, the last first, so they read as the note did.
                for (draft, id) in zip(drafts, ids).reversed() { _ = doc.addTask(draft, id: id) }
            }
            selection = Set(ids)
            anchor = ids.first
            editing = nil
        }
        let sublist = list.flatMap { snap.list($0) }?.projects.first { $0.id == project }?.name
        let into = list.flatMap { snap.list($0) }.map { " to " + display($0.displayName) + (sublist.map { " › " + display($0) } ?? "") }
        banner = "added \(ids.count)" + (into ?? "")
        return ids
    }

    /// What quick add read, filed by where you are (see `quickAdd`).
    private func filed(_ q: Quick, under group: TaskGroup?) -> TaskDraft {
        var draft = q.draft(source: "toyl")
        let chosen = q.listId != nil || q.newList != nil || q.idea
        switch place {
        case .list(let id) where !chosen:
            draft.listId = id
        case .inbox where !chosen:
            draft.listId = ListModel.inbox
        case .ideas where !chosen:
            draft.listId = ListModel.dump
        case .today where draft.due == nil && draft.target == nil:
            draft.due = Day.today()
        case .tag(let tag):
            draft.tags = TaskModel.tags(draft.tags + [tag])
        default:
            break
        }
        if let group, let list = group.listId, !chosen {
            draft.listId = list
            draft.sectionId = group.sectionId
            draft.project = group.projectId
        }
        // Under a day's heading: due that day, unless it says when.
        if let day = group?.day, draft.due == nil, draft.target == nil { draft.due = day }
        // Not filed anywhere: autosort's guess, if it's sure and that's wanted.
        if draft.listId == nil, draft.newListName == nil, suggestWhileTyping, let guess = suggestion(for: draft.title) { draft.listId = guess.list.id }
        return draft
    }

    // MARK: - backups

    /// The whole list put back as it was in a backup: one step, so ⌘Z takes it back (and the list
    /// as it was is kept as "before the last restore" too).
    func restore(_ copy: Backups.Copy) {
        guard let doc = Backups.read(copy) else { banner = "that backup can't be read"; return }
        // Already as it was (picked twice, say): nothing to do, and the list before is kept as it was.
        var same = doc
        same.normalize()
        guard !same.isSame(as: store.doc) else { banner = "the list is already as it was then"; return }
        Backups.keepCurrent(store.disk)
        selection = []
        editing = nil
        store.change("restore") { $0 = doc }
        banner = "restored the list from " + copy.said()
    }

    // MARK: - making something else (a slash word at the start of quick add)

    /// Where a new project goes when no list's named: the + line's list, else the list you're in,
    /// else the inbox.
    func projectHome(under group: TaskGroup?) -> String {
        if let list = group?.listId { return list }
        if case .list(let id) = place { return id }
        return ListModel.inbox
    }

    /// What a command will make, said under the field as it's typed.
    func describe(_ command: Quick.Command, under group: TaskGroup? = nil) -> String {
        switch command {
        case .list(let name):
            return name.isEmpty ? "new list" : "new list “\(display(name))”"
        case .project(let name, let listId, let newList):
            let home = listId.flatMap { snap.list($0)?.displayName } ?? newList.map { "new list “\($0)”" }
                ?? snap.list(projectHome(under: group))?.displayName ?? "inbox"
            return (name.isEmpty ? "new sublist" : "new sublist “\(display(name))”") + " in " + display(home)
        case .group(let name):
            return name.isEmpty ? "new group of lists" : "new group “\(display(name))”"
        case .filter(let query):
            return query.isEmpty ? "the filter" : "saved filter “\(query)”"
        case .event(let title, let due, let time, let minutes):
            var parts = ["google calendar"]
            if !title.isEmpty { parts.append(display(title)) }
            if let due { parts.append(Format.day(due) + (time.map { " " + Format.time($0) } ?? "")) } else if let time { parts.append(Format.time(time)) }
            if let minutes { parts.append(Format.minutes(minutes)) }
            return parts.joined(separator: " · ")
        case .timer(let minutes, let stopwatch):
            return stopwatch ? "a stopwatch" : minutes.map { Format.minutes($0) + " timer" } ?? "a timer"
        case .pull(let query):
            let ask = Lookup.read(query, snap: snap, list: pullList(under: group))
            let from = " from " + (ask.place ?? "canvas, the calendar or email")
            let words = ask.words.isEmpty ? nil : "“" + ask.words.joined(separator: " ") + "”"
            let list = ask.list.map { " for " + display($0.mark?.rest ?? $0.name) } ?? ""
            if ask.many { return "pull " + [words, (ask.kind?.rawValue ?? "everything") + " coming up"].compactMap { $0 }.joined(separator: " ") + list + from }
            if let kind = ask.kind, words == nil { return "pull the next " + kind.one + list + from }
            guard let words else { return "pull" + list + from }
            return "pull " + words + (ask.kind.map { " (" + $0.one + ")" } ?? "") + list + from
        }
    }

    /// The list a pull typed here is for: the heading's it's under, else the list that's open.
    func pullList(under group: TaskGroup?) -> ListModel? {
        let id: String?
        if let list = group?.listId { id = list } else if case .list(let open) = place { id = open } else { id = nil }
        return id.flatMap { snap.list($0) }.flatMap { $0.isSpecial ? nil : $0 }
    }

    /// `/pull <words>`: the thing they describe, looked for (Canvas, the calendar, email) and brought
    /// in as a task with its day, its list and a link back; one already here is shown instead.
    /// Typed in a list, it's what's about that list, put there; a plural ("meetings") brings each one
    /// coming up. `quiet` (from the phone): nothing on the Mac moves to show it.
    func pull(_ query: String, list: ListModel? = nil, quiet: Bool = false) {
        let ask = Lookup.read(query, snap: snap, list: list)
        guard ask.asksSomething else {
            banner = "say what to pull: /pull pwr rba final draft canvas"
            return
        }
        let asked = (ask.words + (ask.kind.map { [$0.rawValue] } ?? [])).joined(separator: " ")
        banner = "looking for “" + asked + "”" + (ask.list.map { " for " + display($0.mark?.rest ?? $0.name) } ?? "") + "…"
        let snap = self.snap
        Task { @MainActor in
            do {
                let pulled = try await Lookup.find(query, snap: snap, list: list)
                if pulled.many { return pullMany(pulled, quiet: quiet) }
                guard let found = pulled.found.first else { return }
                if let existing = found.existing, self.snap.task(existing) != nil {
                    if !quiet { reveal(task: existing) }
                    banner = "already here: “" + found.title + "”"
                    return
                }
                var draft = found.draft
                if draft.newListName != nil { draft.newListId = UID.make() }
                var id = ""
                withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) { id = store.add(draft) }
                if !quiet { reveal(task: id) }
                banner = "pulled “" + found.title + "” from " + found.source
                    + (draft.due.map { " · " + Format.day($0) + (draft.time.map { " " + Format.time($0) } ?? "") } ?? "")
            } catch {
                banner = (error as? Ops.Failure)?.description ?? "\(error)"
            }
        }
    }

    /// Each one pulled (those not here already), in one step.
    private func pullMany(_ pulled: Lookup.Pulled, quiet: Bool) {
        let new = pulled.found.filter { found in found.existing.map { snap.task($0) == nil } ?? true }
        let here = pulled.found.count - new.count
        let drafts = new.map { found -> (String, TaskDraft) in
            var draft = found.draft
            draft.position = .bottom
            return (UID.make(), draft)
        }
        if !drafts.isEmpty {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                store.change("pull") { doc in for (id, draft) in drafts { _ = doc.addTask(draft, id: id) } }
            }
        }
        let source = pulled.found.first?.source ?? ""
        let what = pulled.what == "things" ? "" : " " + pulled.what
        banner = (drafts.isEmpty ? "nothing new" : "pulled \(drafts.count)" + what) + " from " + source
            + (here > 0 ? " · \(here) here already" : "")
        if !quiet, let first = drafts.first?.0 { reveal(task: first) }
    }

    /// Makes what a command says. `quiet` (from the phone): nothing on the Mac moves or waits for
    /// a name. Whether the window's wanted for it (a name to type, the calendar's form, the filter).
    @discardableResult
    func perform(_ command: Quick.Command, under group: TaskGroup? = nil, quiet: Bool = false) -> Bool {
        switch command {
        case .list(let name):
            // From the phone (quiet), nothing on the Mac moves: not its place, selection or filter.
            newList(name.isEmpty ? "new list" : name, rename: name.isEmpty && !quiet, navigate: !quiet)
            if !name.isEmpty || quiet { banner = "new list “\(display(name.isEmpty ? "new list" : name))”" }
            return name.isEmpty && !quiet
        case .project(let name, let listId, let newListName):
            var list = listId ?? projectHome(under: group)
            if listId == nil, let newListName {
                let id = UID.make()
                store.change("new list") { $0.addList(name: newListName, id: id) }
                list = id
            }
            newProject(in: list, name: name.isEmpty ? "new sublist" : name, rename: name.isEmpty && !quiet, navigate: !quiet)
            if !name.isEmpty || quiet { banner = "new sublist “\(display(name.isEmpty ? "new sublist" : name))”" }
            return name.isEmpty && !quiet
        case .group(let name):
            newGroup(name.isEmpty ? "new group" : name, rename: name.isEmpty && !quiet)
            if !name.isEmpty || quiet { banner = "new group “\(display(name.isEmpty ? "new group" : name))”" }
            return name.isEmpty && !quiet
        case .filter(let query):
            guard !quiet else { return false }
            if query.isEmpty {
                focusFilter += 1
                return true
            }
            let id = UID.make()
            store.change("save filter") { $0.addFilter(name: query, query: query, id: id) }
            place = .filter(id)
            banner = "saved filter “\(query)”"
            return false
        case .event(let title, let due, let time, let minutes):
            guard !quiet else { return false }
            guard calendar.connected else {
                calendar.note = "connect google calendar first (settings › google calendar)"
                calendar.openSettings()
                return true
            }
            calendarForm = calendar.form(title: title, due: due, time: time, minutes: minutes)
            return true
        case .pull(let query):
            pull(query, list: quiet ? nil : pullList(under: group), quiet: quiet)
            return false
        case .timer(let minutes, let stopwatch):
            timers.start(task: nil, minutes: minutes.map(Double.init), stopwatch: stopwatch, label: stopwatch ? "stopwatch" : "timer")
            banner = stopwatch ? "stopwatch going" : (minutes.map { Format.minutes($0) + " timer going" } ?? "timer going")
            return false
        }
    }

    // MARK: - autosort

    func classifier() -> Classifier {
        let stamp = snap.tasks.count &+ snap.tasks.reduce(0) { $0 &+ $1.listId.hashValue &+ $1.title.count }
        if let learned, learned.stamp == stamp { return learned.classifier }
        let made = Classifier(tasks: snap.tasks, lists: snap.lists)
        learned = (stamp, made)
        return made
    }

    /// Where autosort would put a task with this title, if it's fairly sure.
    func suggestion(for title: String) -> (list: ListModel, confidence: Double)? {
        guard title.count >= 3, let guess = classifier().suggestList(for: title, threshold: 0.7), let list = snap.list(guess.id) else { return nil }
        return (list, guess.confidence)
    }

    /// Autosort's guesses for the inbox: worked out once for each version of the list (it learns
    /// from every task, so not on every redraw).
    func autosortInbox() -> [Actions.Suggestion] {
        if let kept = guessesKept, kept.version == store.version { return kept.guesses }
        let made = Actions.autosort(snap)
        guessesKept = (store.version, made)
        return made
    }
    private var guessesKept: (version: Int, guesses: [Actions.Suggestion])?

    func applyAutosort(_ suggestions: [Actions.Suggestion]) {
        store.change(suggestions.count == 1 ? "file" : "autosort") { doc in
            // Only what's still open in the inbox: one filed by hand while autosort thought stays put.
            for s in suggestions where doc.task(s.task.id).map({ $0.listId == ListModel.inbox && !$0.done }) ?? false {
                var p = TaskPatch()
                if let list = s.list { p.listId = list.id }
                p.addTags = s.tags
                doc.updateTask(s.task.id, p)
            }
        }
    }

    /// Sorting everything in the inbox, now.
    @Published var sorting = false

    /// One click: every inbox task filed where it belongs (autosort, then Apple's on-device model
    /// for the rest; what no list clearly fits stays). One change, so ⌘z undoes it all.
    func autosortEverything() {
        guard !sorting else { return }
        let snap = self.snap
        let count = snap.tasks.filter { $0.listId == ListModel.inbox && !$0.done && !$0.isIdea }.count
        guard count > 0 else { banner = "the inbox is empty"; return }
        sorting = true
        let ask: ((TaskModel, [ListModel], [String: [String]]) async -> String?)? = OnDevice.isAvailable
            ? { task, lists, examples in await OnDevice.list(for: task.title, among: lists, examples: examples) } : nil
        Task { @MainActor in
            let sorted = await Actions.sortInbox(snap, ask: ask)
            sorting = false
            let moves = sorted.suggestions.filter { $0.list != nil }
            if !moves.isEmpty { withAnimation(.easeInOut(duration: 0.3)) { applyAutosort(sorted.suggestions) } }
            banner = moves.isEmpty ? "no list fits these yet" : "sorted \(moves.count)" + (sorted.left.isEmpty ? "" : " · \(sorted.left.count) left")
        }
    }

    /// Asks Apple's on-device model where the inbox tasks autosort couldn't place belong.
    func autosortWithAppleIntelligence() {
        guard OnDevice.isAvailable else { banner = "apple intelligence isn't on, so autosort used what it learned alone"; return }
        let lists = snap.ownLists.filter { !$0.archived }
        let examples = Dictionary(grouping: snap.tasks.filter { !$0.isIdea }, by: \.listId).mapValues { $0.prefix(8).map(\.title) }
        let placed = Set(autosortInbox().compactMap { $0.list == nil ? nil : $0.task.id })
        let leftover = snap.tasks.filter { $0.listId == ListModel.inbox && !$0.done && !placed.contains($0.id) }
        guard !leftover.isEmpty else { banner = "nothing left in the inbox to sort"; return }
        banner = "asking apple intelligence about \(leftover.count)…"
        Task { @MainActor in
            var moves: [(String, String)] = []
            for task in leftover {
                if let list = await OnDevice.list(for: task.title, among: lists, examples: examples) { moves.append((task.id, list)) }
            }
            if !moves.isEmpty {
                store.change("autosort") { doc in
                    for (task, list) in moves where doc.task(task).map({ $0.listId == ListModel.inbox && !$0.done }) ?? false {
                        var p = TaskPatch()
                        p.listId = list
                        doc.updateTask(task, p)
                    }
                }
            }
            banner = moves.isEmpty ? "apple intelligence wasn't sure about any of them" : "filed \(moves.count) with apple intelligence"
        }
    }

    /// Breaks the task into a sublist (`subtasks` in the file) with Apple's on-device model.
    func breakDown(_ task: TaskModel) {
        guard OnDevice.isAvailable else { banner = "a sublist from apple intelligence needs it on"; return }
        thinking = task.id
        Task { @MainActor in
            let steps = await OnDevice.steps(for: task.title, notes: task.notes)
            thinking = nil
            guard !steps.isEmpty, let current = snap.task(task.id) else { banner = "couldn't make a sublist for that one"; return }
            var p = TaskPatch()
            p.subtasks = current.subtasks + steps.map { Subtask(title: $0) }
            store.update(task.id, "break down", p)
        }
    }

    // MARK: - selecting

    /// A click: on its own, just this one; with ⌘, this one in or out; with ⇧, everything from
    /// the last one clicked.
    func select(_ id: String, command: Bool = false, shift: Bool = false) {
        if shift, let anchor, let from = visible.firstIndex(where: { $0.id == anchor }), let to = visible.firstIndex(where: { $0.id == id }) {
            selection = Set(visible[min(from, to)...max(from, to)].map(\.id))
            return
        }
        if command {
            if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
        } else {
            selection = [id]
            if editing != id { editing = nil }
        }
        anchor = id
    }

    /// On a board, the tasks of the column this one's in (↑ ↓ keep to it).
    func columnTasks(of id: String) -> [TaskModel]? {
        guard onBoard else { return nil }
        return boardColumns.map(shownTasks).first { $0.contains { $0.id == id } }
    }

    func moveSelection(_ delta: Int, extend: Bool = false) {
        let tasks = selection.isEmpty ? visible : anchor.flatMap(columnTasks(of:)) ?? visible
        guard !tasks.isEmpty else { return }
        // Nothing selected (Escape let go of it): from the top (or the foot), not where it was.
        let current = selection.isEmpty ? nil : anchor.flatMap { id in tasks.firstIndex { $0.id == id } }
        let next = current.map { min(max($0 + delta, 0), tasks.count - 1) } ?? (delta > 0 ? 0 : tasks.count - 1)
        let id = tasks[next].id
        if extend { selection.insert(id) } else { selection = [id] }
        anchor = id
        editing = nil
    }

    func selectAll() { selection = Set(visible.map(\.id)) }

    /// On a board, ← →: the task as far down the next column over (one with tasks showing), or the
    /// first column's first task if nothing's selected.
    func moveColumn(_ delta: Int) {
        let columns = boardColumns.map(shownTasks).filter { !$0.isEmpty }
        guard !columns.isEmpty else { return }
        guard !selection.isEmpty, let anchor, let at = columns.firstIndex(where: { $0.contains { $0.id == anchor } }),
              let row = columns[at].firstIndex(where: { $0.id == anchor }) else {
            return moveSelection(1)
        }
        let next = min(max(at + delta, 0), columns.count - 1)
        guard next != at else { return }
        let id = columns[next][min(row, columns[next].count - 1)].id
        selection = [id]
        self.anchor = id
        editing = nil
    }

    /// Coming down into the list (from quick add or the filter): what's selected, if it shows;
    /// else the first task.
    func enterList() {
        let shown = visible
        guard !shown.contains(where: { selection.contains($0.id) }) else { return }
        selection = []
        anchor = nil
        moveSelection(1)
    }

    // MARK: - changing what's selected

    var targets: [String] { Array(selection) }

    /// Tasks being checked off: ticked at once, and gone a moment later (a second click in that
    /// moment changes its mind).
    @Published var completing: Set<String> = []

    func toggleSelected() { complete(targets) }

    /// Checks tasks off (or back on), with a quick tick and a fade.
    func complete(_ ids: [String]) {
        let tasks = ids.compactMap { snap.task($0) }
        guard !tasks.isEmpty else { return }
        let changingMind = ids.filter { completing.contains($0) }
        if !changingMind.isEmpty {
            withAnimation(.easeOut(duration: 0.15)) { completing.subtract(changingMind) }
            return
        }
        if tasks.allSatisfy(\.done) {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { store.toggle(ids) }
            return
        }
        let checking = tasks.filter { !$0.done }.map(\.id)
        withAnimation(.spring(response: 0.22, dampingFraction: 0.5)) { completing.formUnion(checking) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.42) { [weak self] in
            guard let self else { return }
            let still = checking.filter { self.completing.contains($0) }
            guard !still.isEmpty else { return }
            withAnimation(.easeInOut(duration: 0.24)) {
                self.store.toggle(still)
                self.completing.subtract(still)
            }
        }
    }

    /// Done, or on its way to being.
    func isDone(_ task: TaskModel) -> Bool { task.done || completing.contains(task.id) }

    /// What's selected and shown (a filter or a fold may hide some): never what can't be seen.
    func deleteSelected() {
        let shown = Set(visible.map(\.id))
        delete(targets.filter(shown.contains))
    }

    /// Lets go of selected tasks that aren't shown any more (filtered out, folded away, done and hidden).
    func pruneSelection() {
        let shown = Set(visible.map(\.id))
        let kept = selection.filter(shown.contains)
        if kept != selection { selection = kept }
        if let anchor, !shown.contains(anchor) { self.anchor = kept.first }
    }

    func delete(_ ids: [String]) {
        guard !ids.isEmpty else { return }
        let after = visible.drop { !ids.contains($0.id) }.first { !ids.contains($0.id) }?.id
        let kept = store.entries(ids)
        withAnimation(.easeInOut(duration: 0.22)) {
            store.delete(ids)
            selection = after.map { [$0] } ?? []
            anchor = after
        }
        saidDeleted(ids.count == 1 ? "deleted" : "deleted \(ids.count)", kept)
    }

    func setDue(_ day: String?, for ids: [String]? = nil) {
        let ids = ids ?? targets
        store.update(ids, day == nil ? "no date" : "reschedule") { [self] task in
            var p = TaskPatch()
            p.due = .some(day)
            p.target = .some(nil)
            letGoOfFollowing(&p, task)
            if day == nil { p.time = .some(nil) }
            if day != nil { p.someday = false }
            return p
        }
    }

    /// Late ones put off: each to today, or tomorrow once its time today has gone by (its time
    /// kept). Those that aren't late stay as they are. One undo step.
    func postpone(_ ids: [String]? = nil) {
        let now = Date()
        var days: [String: String] = [:]
        for id in ids ?? targets { if let day = snap.task(id)?.postponed(at: now) { days[id] = day } }
        guard !days.isEmpty else { return }
        withAnimation(.easeInOut(duration: 0.22)) {
            store.update(Array(days.keys), "postpone") { [self] task in
                var p = TaskPatch()
                p.due = .some(days[task.id] ?? task.due)
                p.target = .some(nil)
                p.someday = false
                letGoOfFollowing(&p, task)
                return p
            }
        }
        let to = Set(days.values)
        let when = to.count == 1 ? " to " + Format.day(to.first!, now: now) : ""
        banner = days.count == 1 ? "postponed" + when : "postponed \(days.count)" + when
    }

    func setAim(_ day: String?, for ids: [String]? = nil) {
        store.update(ids ?? targets, "aim") { _ in var p = TaskPatch(); p.target = .some(day); return p }
    }

    func togglePin(_ ids: [String]? = nil) {
        let ids = ids ?? targets
        let pin = !ids.compactMap { snap.task($0) }.allSatisfy(\.pinned)
        store.update(ids, pin ? "pin" : "unpin") { _ in var p = TaskPatch(); p.pinned = pin; return p }
    }

    /// Puts tasks off into ideas (they keep their list, to come back to), or brings them back.
    func toggleSomeday(_ ids: [String]? = nil) {
        let ids = ids ?? targets
        let put = !ids.compactMap { snap.task($0) }.allSatisfy(\.someday)
        withAnimation(.easeInOut(duration: 0.22)) {
            store.update(ids, put ? "to ideas" : "out of ideas") { _ in var p = TaskPatch(); p.someday = put; return p }
        }
    }

    /// A task's right-click menu, as an AppKit menu (for a title being typed in, whose text would
    /// otherwise offer its own): the same three things as the row's. `leave` is run first (the title
    /// being typed is kept, or let go of before a delete).
    func taskMenuItems(_ id: String, leave: @escaping (_ keep: Bool) -> Void) -> [NSMenuItem] {
        guard let task = snap.task(id) else { return [] }
        var items: [NSMenuItem] = []
        if !task.done {
            items.append(ActionItem("add subtask") { [weak self] in
                leave(true)
                self?.selection = [id]
                withAnimation(.snappy(duration: 0.2)) { self?.addingSublist = id }
            })
        }
        items.append(ActionItem("duplicate") { [weak self] in
            leave(true)
            self?.duplicate([id])
        })
        items.append(ActionItem("delete") { [weak self] in
            leave(false)
            self?.delete([id])
        })
        return items
    }

    /// A copy of each, just under it (the copies selected). One undo step.
    func duplicate(_ ids: [String]) {
        let made = ids.filter { snap.task($0) != nil }.map { ($0, UID.make()) }
        guard !made.isEmpty else { return }
        let now = Date()
        withAnimation(.snappy(duration: 0.25)) {
            store.change(made.count > 1 ? "duplicate \(made.count)" : "duplicate") { doc in
                for (id, copy) in made { doc.duplicateTask(id, as: copy, now: now) }
            }
        }
        selection = Set(made.map(\.1))
        anchor = made.last?.1
    }

    /// A title typed over a task's (in its row, or its description): its words, and what slash
    /// words in it say (a day, /pin, /idea, a timer), which come out of the title. Nothing but
    /// slash words keeps the title it had. The title it ends with.
    @discardableResult
    func retitle(_ id: String, to typed: String) -> String? {
        guard let current = snap.task(id) else { return nil }
        let edit = Quick.edit(typed, weekStart: snap.weekStart)
        let title = edit.title.trimmingCharacters(in: .whitespaces)
        var p = TaskPatch()
        if !title.isEmpty, title != current.title { p.title = title }
        if let due = edit.due {
            p.due = .some(due)
            p.target = .some(nil)
            // "/tomorrow" keeps the time it had; "/fri5pm" says one.
            if let time = edit.time { p.time = .some(time) }
            if !edit.someday { p.someday = false }
        }
        if edit.pinned { p.pinned = true }
        if edit.someday { p.someday = true }
        letGoOfFollowing(&p, current)
        if !p.isEmpty {
            withAnimation(.easeInOut(duration: 0.22)) { store.update(id, edit.says ? "change" : "rename", p) }
        }
        if let ask = edit.timer, let task = snap.task(id) {
            timer(task, minutes: ask.minutes.map(Double.init), stopwatch: ask.stopwatch)
        }
        return title.isEmpty ? current.title : title
    }

    /// A chooser's choice (/due, /repeat, /move, /tag) put on a task whose title's being typed in.
    func choose(_ choice: SlashChoice, for id: String) {
        guard let task = snap.task(id) else { return }
        var p = TaskPatch()
        let name: String
        switch choice {
        case .day(let day):
            p.due = .some(day)
            p.target = .some(nil)
            p.someday = false
            letGoOfFollowing(&p, task)
            name = "reschedule"
        case .repeats(let rule):
            p.repeats = .some(rule)
            if rule != nil {
                if task.due == nil { p.due = .some(Day.today()) }
                p.someday = false
            }
            name = "repeat"
        case .list(let list):
            p.listId = list
            name = "move"
        case .tag(let tag):
            p.addTags = [tag]
            name = "tag"
        }
        withAnimation(.snappy(duration: 0.22)) { store.update(id, name, p) }
    }

    /// A day or time set by hand on a task that follows a calendar event: it lets go of the event (else
    /// the event's day would take its place again). The event stays on the calendar as it is.
    func letGoOfFollowing(_ p: inout TaskPatch, _ task: TaskModel?) {
        guard let task, task.event?.follows == true, p.due != nil || p.time != nil, p.event == nil else { return }
        p.event = .some(nil)
    }

    /// Starts a timer on a task: a countdown of `minutes` (none said: till its deadline within the
    /// week, following it, else its own length, else the usual), or a stopwatch.
    func timer(_ task: TaskModel, minutes: Double? = nil, stopwatch: Bool = false) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { timers.start(task: task, minutes: minutes, stopwatch: stopwatch) }
    }

    func move(_ ids: [String]? = nil, to list: String, section: String? = nil) {
        let ids = ids ?? targets
        store.update(ids, "move") { _ in var p = TaskPatch(); p.listId = list; p.sectionId = section; return p }
    }

    func toggleTag(_ tag: String, for ids: [String]? = nil) {
        let ids = ids ?? targets
        let has = ids.compactMap { snap.task($0) }.allSatisfy { $0.hasTag(tag) }
        store.update(ids, has ? "untag" : "tag") { _ in
            var p = TaskPatch()
            if has { p.removeTags = [tag] } else { p.addTags = [tag] }
            return p
        }
    }

    func startTimer(minutes: Double? = nil, stopwatch: Bool = false) {
        guard let task = selectedTask ?? selectedTasks.first else { return }
        timers.start(task: task, minutes: minutes, stopwatch: stopwatch)
    }

    /// Copies a task as an agent would want it: its id and title, to paste into a chat.
    func copyForAgent(_ ids: [String]? = nil) {
        let lines = (ids ?? targets).compactMap { snap.task($0) }.map { "toyl task \($0.id): \($0.title)" }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
    }

    /// Drops: tasks dragged here (as "toyl:id,id"), or text from anywhere (a task a line).
    /// `day`: text dropped under a day's heading (or by one of its rows) is due then.
    func drop(_ items: [String], list: String, section: String?, before: String?, project: String?? = nil, day: String? = nil) -> Bool {
        for item in items where !item.hasPrefix("toyl-") {
            if item.hasPrefix("toyl:") {
                let ids = item.dropFirst(5).split(separator: ",").map(String.init).filter { snap.task($0) != nil }
                guard !ids.isEmpty else { continue }
                let section = section ?? snap.list(list)?.firstSection ?? ""
                // One already in the list keeps its section (in progress stays in progress).
                let sections = ids.map { id in snap.task(id).flatMap { $0.listId == list ? $0.sectionId : nil } ?? section }
                // One undo step: where they go, and the sublist they join (or leave).
                withAnimation(.snappy(duration: 0.25)) {
                    store.change("move") { doc in
                        for (id, section) in zip(ids, sections) { doc.place([id], list: list, section: section, before: before) }
                        if let project {
                            for id in ids {
                                var p = TaskPatch()
                                p.project = .some(project)
                                doc.updateTask(id, p)
                            }
                        }
                    }
                }
            } else {
                var drafts: [TaskDraft] = []
                var placed: [Bool] = []
                for line in item.split(whereSeparator: \.isNewline).map({ $0.trimmingCharacters(in: .whitespaces) }) where !line.isEmpty {
                    var draft = Quick.parse(line, lists: snap.lists, weekStart: snap.weekStart).draft(source: "drop")
                    var here = false
                    if draft.listId == nil && draft.newListName == nil {
                        draft.listId = list
                        draft.sectionId = section
                        if let project { draft.project = project }
                        here = true
                    }
                    if let day, draft.due == nil, draft.target == nil { draft.due = day }
                    if draft.newListName != nil { draft.newListId = UID.make() }
                    draft.position = .bottom
                    drafts.append((draft))
                    placed.append(here)
                }
                guard !drafts.isEmpty else { continue }
                let ids = drafts.map { _ in UID.make() }
                let section = section ?? snap.list(list)?.firstSection ?? ""
                withAnimation(.snappy(duration: 0.25)) {
                    store.change(drafts.count == 1 ? "add" : "add \(drafts.count)") { doc in
                        for (draft, id) in zip(drafts, ids) { _ = doc.addTask(draft, id: id) }
                        // Where the line showed (else at the end), for the ones going in here.
                        if let before {
                            let here = zip(ids, placed).filter(\.1).map(\.0)
                            if !here.isEmpty { doc.place(here, list: list, section: section, before: before) }
                        }
                    }
                }
            }
        }
        return true
    }

    // MARK: - lists, groups, filters

    @discardableResult
    func newList(_ name: String = "new list", group: String? = nil, rename: Bool = true, navigate: Bool = true) -> String {
        let id = UID.make()
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { store.change("new list") { $0.addList(name: name, group: group, id: id) } }
        guard navigate else { return id }
        place = .list(id)
        if rename { renaming = "list:" + id }
        return id
    }

    /// `keepMark`: the field held the name without its emoji, so the emoji stays.
    func renameList(_ id: String, to name: String, keepMark: Bool = false) {
        var name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        if keepMark, Mark(name) == nil, let mark = snap.list(id)?.mark { name = mark.text + " " + name }
        store.change("rename list") { $0.updateList(id, name: name) }
    }

    /// A list's emoji, chosen (or taken away), the rest of its name as it was. It's kept at the
    /// start of the name, where Oyl and toyl.md read it.
    func setEmoji(_ emoji: String?, list id: String) {
        guard let list = snap.list(id), !list.isSpecial else { return }
        let rest = list.mark.map(\.rest) ?? list.name
        let name = [emoji, rest.isEmpty ? nil : rest].compactMap { $0 }.joined(separator: " ")
        guard !name.isEmpty else { return }
        store.change("emoji") { $0.updateList(id, name: name) }
    }

    /// Class tasks from the calendar, read out by Claude, into each course's list. On a thread of
    /// its own: Claude takes a little while, and the window doesn't wait.
    func pullClasses() {
        banner = "reading the calendar…"
        Thread.detachNewThread { [weak self] in
            let said: String
            do { said = try Actions.pullClasses(apply: true).summary } catch { said = "\(error)" }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.banner = said } }
        }
    }

    /// A task's own color (nil: its list's again).
    func setColor(_ color: String?, task id: String) {
        var p = TaskPatch()
        p.color = .some(color)
        store.update(id, "color", p)
    }

    /// The color of a task's check circle: its own, else its list's (the inbox and ideas stay gray).
    func ring(_ task: TaskModel) -> Color? {
        if let own = task.color { return Theme.color(hex: own) }
        guard let list = snap.list(task.listId), !list.isSpecial else { return nil }
        return Theme.color(hex: list.color)
    }

    /// The faint fill behind a list's tasks where lists are shown together (the inbox and ideas a gray).
    func tint(_ list: String?) -> Color? {
        guard let list = list.flatMap({ snap.list($0) }) else { return nil }
        return list.isSpecial ? Theme.ink.opacity(0.022) : Theme.color(hex: list.color).opacity(0.055)
    }

    /// The line round a sublist's run: its own color, if it has one.
    func outline(_ project: String?, in list: String?) -> Color? {
        list.flatMap { snap.list($0) }?.project(project)?.color.map { Theme.color(hex: $0) }
    }

    /// The faint fill in a task's circle: its sublist's color (or, inside one, that one's).
    func fill(_ task: TaskModel) -> Color? {
        snap.list(task.listId)?.fill(of: task.project).map { Theme.color(hex: $0) }
    }

    // MARK: - the journal

    /// The journal shown as a month (else as its strips, the latest first).
    @Published var journalMonth: Bool = Paths.defaults.bool(forKey: "journal.month") {
        didSet { Paths.defaults.set(journalMonth, forKey: "journal.month") }
    }
    /// The day picked in the journal's month (nil: every day).
    @Published var journalDay: String?

    /// A strip written into the journal, for a day, with how much it matters (0 to 3).
    func addJournal(_ text: String, day: String, importance: Int) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let id = UID.make()
        let now = Date()
        withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
            store.change("journal") { $0.addJournal(text, day: day, importance: importance, id: id, now: now) }
        }
    }

    func updateJournal(_ id: String, text: String? = nil, day: String? = nil, importance: Int? = nil) {
        withAnimation(.snappy(duration: 0.22)) {
            store.change(text != nil ? "journal words" : day != nil ? "journal day" : "importance") {
                $0.updateJournal(id, text: text, day: day, importance: importance)
            }
        }
    }

    func deleteJournal(_ id: String) {
        withAnimation(.easeInOut(duration: 0.22)) { store.change("delete") { $0.deleteJournal(id) } }
        banner = "deleted"
    }

    /// The journal's strips shown: the day picked in the month (if one is), matching the filter.
    var journalShown: [JournalEntry] {
        let words = filter.lowercased().split(separator: " ").map(String.init)
        return snap.journal.filter { entry in
            (journalDay == nil || entry.day == journalDay) && words.allSatisfy { entry.text.lowercased().contains($0) }
        }
    }

    /// A sublist put inside another (or, nil, out to the top): one step.
    func nestProject(_ id: String, in list: String, under parent: String?) {
        withAnimation(.snappy(duration: 0.25)) { store.change(parent == nil ? "out of the sublist" : "into the sublist") { $0.nestProject(id, in: list, under: parent) } }
    }

    /// A sublist's own color (nil: none).
    func setProjectColor(_ color: String?, project id: String, in list: String) {
        store.change("sublist color") { $0.setProjectColor(id, in: list, color: color) }
    }

    /// A list dragged onto another: it's a sublist of it now (inside `under`, if it was dropped on a
    /// sublist), its tasks with it. One step; the window goes to the list it went into.
    func foldList(_ source: String, into target: String, under parent: String? = nil) {
        guard source != target, let from = snap.list(source), !from.isSpecial, let into = snap.list(target), !into.isDump else { return }
        let id = UID.make()
        withAnimation(.snappy(duration: 0.3)) {
            store.change("into “\(into.displayName)”") { $0.foldList(source, into: target, under: parent, id: id) }
        }
        if place == .list(source) { place = target == ListModel.inbox ? .inbox : .list(target) }
        banner = "“\(display(from.displayName))” is a sublist of “\(display(into.displayName))” now"
    }

    /// The colors a task can take: its list's in three shades, then the rest.
    func colorChoices(_ task: TaskModel) -> [String] {
        let base = snap.list(task.listId).flatMap { $0.isSpecial ? nil : $0.color }
        let shades = base.map { [ListModel.shade($0, 0.45), $0, ListModel.shade($0, -0.3)] } ?? []
        let choices = shades + ListModel.palette.filter { $0 != base }
        guard let own = task.color, !choices.contains(own) else { return choices }
        return choices + [own]
    }

    func setColor(_ color: String, list id: String) { store.change("color") { $0.updateList(id, color: color) } }

    /// A list's notes (a few words about it).
    func setNotes(_ notes: String, list id: String) { store.change("notes") { $0.updateList(id, notes: notes) } }

    /// A click on the list that's open: nothing picked, so the description shows the list's own
    /// settings (and the description comes out, if it was put away, unless the click was the first
    /// of a double-click, which renames).
    func showListSettings() {
        selection = []
        anchor = nil
        editing = nil
        guard !showInspector else { return }
        let place = place
        DispatchQueue.main.asyncAfter(deadline: .now() + NSEvent.doubleClickInterval) { [weak self] in
            guard let self, self.place == place, self.renaming == nil, self.selection.isEmpty else { return }
            self.setShown(.details, true)
        }
    }

    /// The whole list in its color: each of its tasks' own colors taken off (one step).
    func listColorEverywhere(_ id: String) {
        let colored = snap.tasks.filter { $0.listId == id && $0.color != nil }.map(\.id)
        guard !colored.isEmpty else { return }
        store.update(colored, "list color") { _ in var p = TaskPatch(); p.color = .some(nil); return p }
    }

    // MARK: - projects

    /// A new project in a list, its name ready to type.
    @discardableResult
    func newProject(in list: String, name: String = "new sublist", rename: Bool = true, navigate: Bool = true) -> String {
        let id = UID.make()
        withAnimation(.snappy(duration: 0.25)) { store.change("new sublist") { $0.addProject(to: list, name: name, id: id) } }
        guard navigate else { return id }
        if place != .list(list), list != ListModel.inbox || place != .inbox { place = list == ListModel.inbox ? .inbox : .list(list) }
        setGroup(.project, for: place)
        if rename { renaming = "project:" + id }
        return id
    }

    /// Turns a task (with a sublist) into a project: its items become the project's tasks.
    func makeProject(from taskId: String) {
        guard let task = snap.task(taskId) else { return }
        let project = UID.make()
        let ids = task.subtasks.map { _ in UID.make() }
        let list = task.listId
        withAnimation(.snappy(duration: 0.3)) {
            store.change("into a project") { $0.makeProject(from: taskId, id: project, taskIds: ids) }
            place = list == ListModel.inbox ? .inbox : .list(list)
            setGroup(.project, for: place)
            selection = []
        }
        banner = "“\(task.title)” is a sublist now"
    }

    func renameProject(_ id: String, in list: String, to name: String) {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        store.change("rename sublist") { $0.renameProject(id, in: list, to: name) }
    }

    func deleteProject(_ id: String, in list: String) {
        withAnimation(.snappy(duration: 0.25)) { store.change("delete project") { $0.deleteProject(id, in: list) } }
    }

    /// Puts tasks in a project (nil: in none). They're moved into its list if they aren't in it.
    func setProject(_ project: String?, list: String, for ids: [String]? = nil) {
        let ids = ids ?? targets
        withAnimation(.snappy(duration: 0.25)) {
            store.update(ids, project == nil ? "no sublist" : "sublist") { _ in
                var p = TaskPatch()
                p.listId = list
                p.project = .some(project)
                return p
            }
        }
    }
    func setGroup(_ group: String?, list id: String) { store.change("move list") { $0.updateList(id, group: .some(group)) } }
    func archive(_ id: String, _ on: Bool) { store.change(on ? "archive" : "unarchive") { $0.updateList(id, archived: on) } }

    func deleteList(_ id: String) {
        if place == .list(id) { place = .inbox }
        store.change("delete list") { $0.deleteList(id, keepTasks: true) }
    }

    func moveList(_ id: String, before: String?) { store.change("move list") { $0.moveList(id, before: before) } }

    // MARK: - reordering by dragging

    /// A list dragged in the sidebar: before `before` (or last), into `group` if one's given
    /// (`.some(nil)`: out of any group).
    func moveList(_ id: String, before: String?, group: String??) {
        guard id != before else { return }
        withAnimation(.snappy(duration: 0.25)) {
            store.change("move list") { doc in
                if let group { doc.updateList(id, group: .some(group)) }
                doc.moveList(id, before: before)
            }
        }
    }

    func moveGroup(_ id: String, before: String?) {
        guard id != before else { return }
        withAnimation(.snappy(duration: 0.25)) { store.change("move group") { $0.moveGroup(id, before: before) } }
    }

    func moveFilter(_ id: String, before: String?) {
        guard id != before else { return }
        withAnimation(.snappy(duration: 0.25)) { store.change("move filter") { $0.moveFilter(id, before: before) } }
    }

    func moveProject(_ id: String, in list: String, before: String?) {
        guard id != before else { return }
        withAnimation(.snappy(duration: 0.25)) { store.change("move project") { $0.moveProject(id, in: list, before: before) } }
    }

    /// One of the fixed places, before another (or last).
    func movePlace(_ place: Place, before: Place?) {
        guard place != before, placeOrder.contains(place) else { return }
        var order = placeOrder.filter { $0 != place }
        order.insert(place, at: before.flatMap { order.firstIndex(of: $0) } ?? order.count)
        withAnimation(.snappy(duration: 0.25)) { placeOrder = order }
    }

    /// Tasks dragged to a spot in what's shown: before `before` (else at the end of `group`), by
    /// hand. In a list's view they go into that list (and project); where lists are mixed (today,
    /// a tag) each stays in its own list, placed before the next of its list after the spot. If
    /// the place was sorted another way, what's shown becomes the order by hand first (so nothing
    /// else moves), and it's sorted by hand from then on. Dragged under another day's heading (or
    /// "no date"), a task takes that day, keeping its time.
    /// `byHand` false (dropped on a heading or a column's foot): it joins the group, and the sort's left as it was.
    func reorder(_ ids: [String], in group: TaskGroup, before: String?, byHand: Bool = true) {
        let moving = ids.compactMap { snap.task($0) }
        guard !moving.isEmpty, !(before.map(ids.contains) ?? false) else { return }
        let movingIds = Set(moving.map(\.id))
        let shown = visible
        let start: Int
        if let before, let at = shown.firstIndex(where: { $0.id == before }) {
            start = at
        } else if let last = group.tasks.last(where: { !movingIds.contains($0.id) }), let at = shown.firstIndex(where: { $0.id == last.id }) {
            start = at + 1
        } else {
            start = shown.count
        }
        let after = shown[start...].filter { !movingIds.contains($0.id) }
        let target = before.flatMap { snap.task($0) }
        let byProject = group.bySublist
        let freeze: [(list: String, section: String, ids: [String])]
        let wasSorted = byHand && sortMode(place) != .manual
        if wasSorted {
            var runs: [(list: String, section: String, ids: [String])] = []
            // Folded headings' tasks too, or they'd come back unfolded in some other order.
            for task in groups.flatMap(\.tasks) where !movingIds.contains(task.id) {
                if let at = runs.firstIndex(where: { $0.list == task.listId && $0.section == task.sectionId }) {
                    runs[at].ids.append(task.id)
                } else {
                    runs.append((task.listId, task.sectionId, [task.id]))
                }
            }
            freeze = runs
        } else {
            freeze = []
        }
        // Let go where it already was (a tiny drag): nothing to do, and the sort isn't changed.
        if moving.count == 1, let only = moving.first, let at = shown.firstIndex(where: { $0.id == only.id }),
           group.tasks.contains(where: { $0.id == only.id }),
           group.listId == nil || only.listId == group.listId, !byProject || only.project == group.projectId {
            let following = shown.dropFirst(at + 1).first?.id
            if before == following || (before == nil && group.tasks.last?.id == only.id) { return }
        }
        var moves: [(id: String, list: String, section: String, before: String?, project: String??)] = []
        let day: String?? = group.day.map { .some($0) } ?? (group.id == "day:~none" ? .some(nil) : nil)
        let redate = day == nil ? [] : moving.filter { task in !group.tasks.contains { $0.id == task.id } && (task.due != day! || task.target != nil) }.map(\.id)
        for task in moving {
            let list = group.listId ?? task.listId
            // Its own section if it stays in its list (sections aren't shown: in progress stays in
            // progress, and none is caught from the row it's dropped by); a new list's first.
            let section = task.listId == list ? task.sectionId : snap.list(list)?.firstSection ?? ""
            let next = after.first { $0.listId == list && $0.sectionId == section }?.id
            let project: String?? = byProject ? .some(group.projectId) : task.listId != list ? .some(nil) : nil
            moves.append((task.id, list, section, next, project))
        }
        withAnimation(.snappy(duration: 0.25)) {
            store.change("move") { doc in
                for run in freeze { doc.place(run.ids, list: run.list, section: run.section, before: nil) }
                for move in moves {
                    doc.place([move.id], list: move.list, section: move.section, before: move.before)
                    if let project = move.project {
                        var p = TaskPatch()
                        p.project = .some(project)
                        doc.updateTask(move.id, p)
                    }
                }
                if let day {
                    for id in redate {
                        var p = TaskPatch()
                        p.due = .some(day)
                        p.target = .some(nil)
                        if day == nil { p.time = .some(nil) } else { p.someday = false }
                        doc.updateTask(id, p)
                    }
                }
            }
        }
        if wasSorted {
            setSort(.manual, for: place)
            banner = "sorted by hand now"
        }
    }

    /// A sublist item dragged: before `before` in `task`'s sublist (or last), from whichever
    /// task's it was.
    func moveSubtask(_ item: String, from source: String, to task: String, before: String?) {
        guard item != before, let from = snap.task(source), let to = snap.task(task),
              let moving = from.subtasks.first(where: { $0.id == item }) else { return }
        var items = (source == task ? from.subtasks : to.subtasks).filter { $0.id != item }
        items.insert(moving, at: before.flatMap { b in items.firstIndex { $0.id == b } } ?? items.count)
        let remaining = from.subtasks.filter { $0.id != item }
        withAnimation(.snappy(duration: 0.22)) {
            store.change("move sublist item") { doc in
                if source != task {
                    var p = TaskPatch()
                    p.subtasks = remaining
                    doc.updateTask(source, p)
                }
                var p = TaskPatch()
                p.subtasks = items
                doc.updateTask(task, p)
            }
        }
    }

    // MARK: - renaming what isn't a list

    /// A tag, renamed on every task that has it.
    func renameTag(_ old: String, to new: String) {
        let new = new.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "#"))
            .replacingOccurrences(of: " ", with: "-")
        guard !new.isEmpty, new != old else { return }
        let ids = snap.tasks.filter { $0.tags.contains { $0.caseInsensitiveCompare(old) == .orderedSame } }.map(\.id)
        store.update(ids, "rename tag") { task in
            var p = TaskPatch()
            p.tags = TaskModel.tags(task.tags.map { $0.caseInsensitiveCompare(old) == .orderedSame ? new : $0 })
            return p
        }
        if place == .tag(old) { place = .tag(new) }
    }

    /// A timer's name.
    func renameTimer(_ id: String, to name: String) {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, var timer = snap.timers.first(where: { $0.id == id }) else { return }
        timer.label = name
        store.change("rename timer") { $0.putTimer(timer) }
    }

    func addSection(to list: String) {
        let id = UID.make()
        store.change("new section") { $0.addSection(to: list, name: "new section", id: id) }
    }

    @discardableResult
    func newGroup(_ name: String = "new group", rename: Bool = true) -> String {
        let id = UID.make()
        store.change("new group") { $0.addGroup(name: name, id: id) }
        if rename { renaming = "group:" + id }
        return id
    }

    func renameGroup(_ id: String, to name: String) {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        store.change("rename group") { $0.renameGroup(id, to: name) }
    }

    func deleteGroup(_ id: String) { store.change("delete group") { $0.deleteGroup(id) } }

    /// Saves what's in the filter field as a smart list of its own.
    func saveFilter() {
        let query = filter.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return }
        let id = UID.make()
        store.change("save filter") { $0.addFilter(name: query, query: query, id: id) }
        filter = ""
        place = .filter(id)
        renaming = "filter:" + id
    }

    func renameFilter(_ id: String, to name: String) {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        store.change("rename filter") { $0.updateFilter(id, name: name) }
    }

    func deleteFilter(_ id: String) {
        if place == .filter(id) { place = .today }
        store.change("delete filter") { $0.deleteFilter(id) }
    }

    func reveal(_ url: URL) { NSWorkspace.shared.activateFileViewerSelecting([url]) }

    // MARK: - the calendar panel

    var shownDay: String { calendarDay ?? Day.today(clock) }

    /// Moves the calendar on or back: a day, a week or a month, as it's showing.
    func stepDay(_ steps: Int) {
        let day: String?
        switch calendarMode {
        case .day: day = Day.adding(steps, to: shownDay)
        case .week: day = Day.adding(steps * 7, to: shownDay)
        case .month: day = Day.date(shownDay).flatMap { Day.calendar.date(byAdding: .month, value: steps, to: $0) }.map(Day.string)
        }
        if let day { showDay(day) }
    }

    func showDay(_ day: String) {
        calendarDay = day == Day.today() ? nil : day
        wantShown()
    }

    /// The days the calendar's showing, first to last.
    var shownDays: [String] {
        switch calendarMode {
        case .day: return [shownDay]
        case .week: return CalendarDays.week(of: shownDay, start: snap.weekStart)
        case .month: return CalendarDays.month(of: shownDay, start: snap.weekStart)
        }
    }

    /// Fetches what's on those days, if they're outside what's loaded.
    func wantShown() {
        let days = shownDays
        guard let first = days.first, let last = days.last else { return }
        calendar.want(from: first, to: last)
    }

    // MARK: - panels

    /// Puts `panel` where `target` is (dragged onto it).
    func movePanel(_ panel: Panel, to target: Panel) {
        guard panel != target, let to = panelOrder.firstIndex(of: target) else { return }
        var order = panelOrder.filter { $0 != panel }
        order.insert(panel, at: min(to, order.count))
        withAnimation(.snappy(duration: 0.25)) { panelOrder = order }
    }

    /// Moves `panel` one place left (-1) or right (+1).
    func nudgePanel(_ panel: Panel, _ by: Int) {
        guard let from = panelOrder.firstIndex(of: panel) else { return }
        let to = min(max(from + by, 0), panelOrder.count - 1)
        guard to != from else { return }
        var order = panelOrder
        order.swapAt(from, to)
        withAnimation(.snappy(duration: 0.25)) { panelOrder = order }
    }

    /// Zooms the calendar's hours in (+1) or out (-1), or back to the usual (0).
    func zoomCalendar(_ way: Int) {
        let steps: [CGFloat] = [0.5, 0.65, 0.8, 1, 1.25, 1.5, 1.8, 2.2, 2.6]
        if way == 0 { calendarZoom = 1; return }
        let next = way > 0 ? steps.first { $0 > calendarZoom + 0.01 } : steps.last { $0 < calendarZoom - 0.01 }
        calendarZoom = next ?? calendarZoom
    }

    static let zoomRange: ClosedRange<CGFloat> = 0.5...2.6

    /// Whether a panel's showing now.
    func isShown(_ panel: Panel) -> Bool {
        switch panel {
        case .tasks: return showTasks
        case .calendar: return showCalendar
        case .details: return showInspector && place != .timers && place != .journal
        }
    }

    /// Shows or hides a panel (the page, the description, the calendar). The last one showing
    /// can't go: hiding it brings the page back.
    func setShown(_ panel: Panel, _ on: Bool) {
        withAnimation(.snappy(duration: 0.25)) {
            switch panel {
            case .tasks: showTasks = on
            case .calendar: showCalendar = on
            case .details: showInspector = on
            }
            if !Panel.allCases.contains(where: isShown) { showTasks = true }
        }
    }

    /// The panel that takes the window's spare width: the page, else the calendar, else the description.
    var fillingPanel: Panel? { [Panel.tasks, .calendar, .details].first(where: isShown) }

    /// Tasks dropped on the panel's hours: due that day at that time (and their events follow, if
    /// they're on the calendar). Text dropped there becomes a task at that time.
    func schedule(_ items: [String], day: String, time: String?, keepTime: Bool = false) {
        // Lists, projects, sublist items and the rest dragged here aren't tasks to schedule.
        for item in items where !item.hasPrefix("toyl-") {
            if item.hasPrefix("toyl:") {
                let ids = item.dropFirst(5).split(separator: ",").map(String.init).filter { snap.task($0) != nil }
                guard !ids.isEmpty else { continue }
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                    store.update(ids, time == nil ? "reschedule" : "time") { [self] task in
                        var p = TaskPatch()
                        p.due = .some(day)
                        p.target = .some(nil)
                        letGoOfFollowing(&p, task)
                        if !keepTime { p.time = .some(time) }
                        p.someday = false
                        return p
                    }
                }
            } else {
                for line in item.split(whereSeparator: \.isNewline).map({ $0.trimmingCharacters(in: .whitespaces) }) where !line.isEmpty {
                    var draft = Quick.parse(line, lists: snap.lists, weekStart: snap.weekStart).draft(source: "drop")
                    draft.due = day
                    draft.time = time
                    store.add(draft)
                }
            }
        }
    }

    /// An event dragged from the calendar onto a task: the task follows it (its day, time, length
    /// and list) and the event stays as it is.
    @discardableResult
    func linkEvent(_ items: [String], to taskId: String) -> Bool {
        guard let item = items.first(where: { $0.hasPrefix("toyl-event:") }) else { return false }
        let linked = withAnimation(.snappy(duration: 0.25)) { calendar.link(String(item.dropFirst(11)), to: taskId) }
        if linked {
            selection = [taskId]
            anchor = taskId
            banner = nil
        }
        return linked
    }

    // MARK: - the keys

    /// The field the window's Return and typing go to: quick add, or the timers page's field.
    private var quickName: String { place == .timers ? "timer" : place == .journal ? "journal" : "quick" }

    /// Lets go of the keys from whatever field has them, so the list has them.
    func leaveTyping() { Keys.letGo() }

    /// Puts the caret in quick add (or the timers page's field), at the end of what's there.
    /// Whether there was one on screen.
    @discardableResult
    func focusQuickAdd() -> Bool {
        guard let field = InkField.named(quickName) else { return false }
        field.takeKeys()
        return true
    }

    private var keyWatch: Any?

    /// The list's keys, for the whole window whenever nothing's being typed (not only when the
    /// list happens to have focus):
    /// - Return: a new task (the caret in quick add; with the page hidden, quick entry)
    /// - a letter: the start of a new task, typed into quick add
    /// - ↑ ↓ (⇧ to extend): move the selection; ↑ from the first task goes up into quick add
    /// - space: the description, shown or hidden · Escape: let go of what's selected
    /// - ⌫ does nothing (a slip of a key never deletes: ⌘⌫, the right-click menu or a swipe does)
    func watchKeys(in window: NSWindow, quickEntry: @escaping () -> Void) {
        Keys.window = window
        guard keyWatch == nil else { return }
        keyWatch = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak window] event in
            guard let self, let window else { return event }
            let taken = MainActor.assumeIsolated { self.listKey(event, in: window, quickEntry: quickEntry) }
            return taken ? nil : event
        }
        // A click anywhere but the title being changed stops changing it (what was typed is kept).
        // A triple-click on a task opens its sublist's add line (the field would take the
        // second and third clicks, so they're caught here, before it).
        clickWatch = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self, weak window] event in
            guard let self, let window, event.window === window else { return event }
            let triple = event.type == .leftMouseDown && event.clickCount == 3
            let double = event.type == .leftMouseDown && event.clickCount == 2
            let taken = MainActor.assumeIsolated {
                DropLine.shared.settle()
                if event.type == .leftMouseDown, event.clickCount <= 1 { self.editingBeforeClicks = self.editing }
                // A double-click on a task (its first click began changing its title) with the calendar
                // open: the calendar shows the day it's due. Without the calendar (or a day), the title's typed in.
                // A title already open when the clicks began keeps them: the double-click selects a word.
                if double, self.showCalendar, let id = self.hoveredTask, self.editing == id, self.editingBeforeClicks != id,
                   let due = self.snap.task(id)?.due {
                    self.editing = nil
                    self.selection = [id]
                    self.anchor = id
                    withAnimation(.snappy(duration: 0.25)) { self.showDay(due) }
                    return true
                }
                if triple, let id = self.hoveredTask, let task = self.snap.task(id), !task.done {
                    self.editing = nil
                    self.selection = [id]
                    withAnimation(.snappy(duration: 0.2)) { self.addingSublist = id }
                    return true
                }
                self.clickedOff(event, in: window)
                return false
            }
            return taken ? nil : event
        }
    }
    private var clickWatch: Any?
    /// The title being typed in when this run of clicks began (its first click).
    private var editingBeforeClicks: String?

    /// A click off the title being changed stops changing it.
    private func clickedOff(_ event: NSEvent, in window: NSWindow) {
        guard editing != nil else { return }
        if let field = InkField.named("title"), field.window === window,
           field.bounds.contains(field.convert(event.locationInWindow, from: nil)) { return }
        editing = nil
    }

    /// Whether the key was the list's (and so goes no further).
    func listKey(_ event: NSEvent, in window: NSWindow, quickEntry: () -> Void, requireKey: Bool = true) -> Bool {
        guard event.window === window, window.isKeyWindow || !requireKey, window.attachedSheet == nil, NSApp.modalWindow == nil,
              !(window.firstResponder is NSText) else { return false }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.command) || flags.contains(.control) { return false }
        let shift = flags.contains(.shift)
        let list = showTasks && place != .timers && place != .journal
        switch event.keyCode {
        case 36, 76: // return, enter
            editing = nil
            if !showTasks || !focusQuickAdd() { quickEntry() }
            return true
        case 126 where list: // up
            if !shift, let anchor, !selection.isEmpty, (columnTasks(of: anchor) ?? visible).first?.id == anchor {
                selection = []
                focusQuickAdd()
            } else {
                moveSelection(-1, extend: shift)
            }
            return true
        case 125 where list: // down
            moveSelection(1, extend: shift)
            return true
        case 123 where list && onBoard, 124 where list && onBoard: // left, right: the next column over
            moveColumn(event.keyCode == 123 ? -1 : 1)
            return true
        case 49 where list && !selection.isEmpty: // space
            setShown(.details, !showInspector)
            return true
        case 51 where list, 117 where list: // ⌫: nothing (and no beep)
            return true
        case 53: // escape
            if addingTo != nil || addingSublist != nil {
                withAnimation(.snappy(duration: 0.2)) { addingTo = nil; addingSublist = nil }
            } else if !selection.isEmpty {
                selection = []
            } else if !filter.isEmpty {
                filter = ""
            }
            return true
        default:
            break
        }
        // A letter with nothing to type it into: the start of a new task. The field takes the keys
        // and the letter carries on to it (so accents and other input methods still work).
        guard showTasks, let typed = event.characters, let first = typed.unicodeScalars.first,
              !CharacterSet.controlCharacters.contains(first), !(0xF700...0xF8FF).contains(first.value),
              !typed.trimmingCharacters(in: .whitespaces).isEmpty,
              let field = InkField.named(quickName) else { return false }
        field.takeKeys()
        return !field.hasKeys
    }

    // MARK: - swiping (as Mail does, two fingers on the trackpad)

    /// Watches the trackpad for sideways swipes over a task: right moves it to in progress, left
    /// deletes it (as Mail's left swipe does).
    func watchSwipes() {
        guard swipeWatch == nil else { return }
        swipeWatch = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self else { return event }
            return MainActor.assumeIsolated { self.swiped(event) ? nil : event }
        }
    }

    /// A scroll from the trackpad: whether it was a swipe on a task (and so not a scroll). The
    /// window's scroll watcher's (and `__keys`').
    func swiped(_ event: NSEvent) -> Bool {
        // A board scrolls sideways: no swipes on it.
        guard event.hasPreciseScrollingDeltas, !onBoard || swipeTrack != nil else { return false }
        if event.phase.isEmpty, !event.momentumPhase.isEmpty {
            if event.momentumPhase.contains(.ended) || event.momentumPhase.contains(.cancelled) { defer { swallowMomentum = false }; return swallowMomentum }
            return swallowMomentum
        }
        if event.phase.contains(.began) || event.phase.contains(.mayBegin) {
            swallowMomentum = false
            // Only a task that's really there under the pointer (not one just checked off, or from
            // the place before, whose row went without saying the pointer left it). A title being
            // typed doesn't stop it: what's typed is kept.
            if let id = hoveredTask, !completing.contains(id), visible.contains(where: { $0.id == id }) {
                swipeTrack = (id, 0, 0, nil)
            } else {
                swipeTrack = nil
            }
            return false
        }
        if event.phase.contains(.changed) {
            guard var track = swipeTrack else { return false }
            // The way the fingers went (natural scrolling or not).
            let dx = event.isDirectionInvertedFromDevice ? event.scrollingDeltaX : -event.scrollingDeltaX
            track.dx += dx
            track.dy += abs(event.scrollingDeltaY)
            if track.sideways == nil {
                if abs(track.dx) > 10, abs(track.dx) > track.dy * 1.5 { track.sideways = true } else if track.dy > 10 { track.sideways = false }
            }
            swipeTrack = track
            guard track.sideways == true else { return false }
            swipe = Swipe(id: track.id, offset: Self.rubber(track.dx))
            return true
        }
        if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
            guard let track = swipeTrack else { return false }
            swipeTrack = nil
            guard track.sideways == true else { return false }
            swallowMomentum = true
            let offset = swipe?.offset ?? track.dx
            withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) { swipe = nil }
            let running = timers.timer(for: track.id)
            if offset >= Self.swipeHardReach {
                // In progress, and a timer: its length chosen (as a soft swipe left).
                if let task = snap.task(track.id), !isInProgress(task) { toggleInProgress(track.id) }
                if timers.timer(for: track.id) == nil { timerChooser = track.id }
            } else if offset >= Self.swipeReach {
                toggleInProgress(track.id)
            } else if offset > -Self.swipeHardReach {
                if offset <= -Self.swipeReach {
                    if let running {
                        withAnimation(.snappy(duration: 0.2)) { timers.stop(running.id) }
                    } else if let task = snap.task(track.id), !task.done {
                        // A timer, its length chosen: the usual ones, minutes typed, or a stopwatch.
                        selection = [task.id]
                        timerChooser = task.id
                    }
                }
            } else {
                let kept = store.entries([track.id])
                withAnimation(.easeInOut(duration: 0.22)) { store.delete([track.id]) }
                selection.remove(track.id)
                saidDeleted("deleted", kept)
            }
            return true
        }
        return false
    }

    /// Moves a task into its list's "in progress" section (made if the list hasn't one), or back
    /// out to the first section if it's there already.
    func toggleInProgress(_ id: String) {
        guard let task = snap.task(id), let list = snap.list(task.listId) else { return }
        let progress = list.sections.first { $0.name.lowercased() == "in progress" }
        withAnimation(.snappy(duration: 0.25)) {
            if let progress, task.sectionId == progress.id {
                let back = list.sections.first { $0.id != progress.id }?.id ?? list.firstSection
                store.update(id, "out of in progress", { var p = TaskPatch(); p.listId = list.id; p.sectionId = back; return p }())
            } else if let progress {
                store.update(id, "in progress", { var p = TaskPatch(); p.listId = list.id; p.sectionId = progress.id; return p }())
            } else {
                let section = UID.make()
                store.change("in progress") { doc in
                    _ = doc.addSection(to: list.id, name: "in progress", id: section)
                    var p = TaskPatch()
                    p.listId = list.id
                    p.sectionId = section
                    doc.updateTask(id, p)
                }
            }
        }
    }

    /// Several into their lists' "in progress" sections at once (dropped on in progress), one undo step;
    /// a list without one gets one.
    func putInProgress(_ ids: [String]) {
        let tasks = ids.compactMap { snap.task($0) }.filter { !isInProgress($0) }
        guard !tasks.isEmpty else { return }
        var made: [String: String] = [:]
        for task in tasks where snap.list(task.listId)?.sections.contains(where: { $0.name.lowercased() == "in progress" }) == false {
            if made[task.listId] == nil { made[task.listId] = UID.make() }
        }
        let snap = self.snap
        withAnimation(.snappy(duration: 0.25)) {
            store.change(tasks.count == 1 ? "in progress" : "in progress \(tasks.count)") { doc in
                for (list, section) in made { _ = doc.addSection(to: list, name: "in progress", id: section) }
                for task in tasks {
                    guard let section = snap.list(task.listId)?.sections.first(where: { $0.name.lowercased() == "in progress" })?.id ?? made[task.listId] else { continue }
                    var p = TaskPatch()
                    p.listId = task.listId
                    p.sectionId = section
                    doc.updateTask(task.id, p)
                }
            }
        }
    }

    /// A new sublist in a task's list, with the task in it: one step, and the window stays where it is.
    func newSublist(for taskId: String) {
        guard let task = snap.task(taskId) else { return }
        let id = UID.make()
        withAnimation(.snappy(duration: 0.25)) {
            store.change("new sublist") { doc in
                doc.addProject(to: task.listId, name: "new sublist", id: id)
                var p = TaskPatch()
                p.project = .some(id)
                doc.updateTask(taskId, p)
            }
        }
        renaming = "project:" + id
    }

    /// In progress, with a timer going on it (a long swipe right).
    func startInProgress(_ id: String) {
        if let task = snap.task(id), !isInProgress(task) { toggleInProgress(id) }
        if let task = snap.task(id), timers.timer(for: id) == nil { timer(task) }
    }

    /// Whether a task's in its list's "in progress" section.
    func isInProgress(_ task: TaskModel) -> Bool {
        snap.list(task.listId)?.sections.first { $0.id == task.sectionId }?.name.lowercased() == "in progress"
    }

    /// Clears a task's time (it stays due that day).
    func clearTime(_ id: String) {
        store.update([id], "no time") { _ in var p = TaskPatch(); p.time = .some(nil); return p }
    }

    /// Shows a task: in its list if it isn't where you are, selected, with its details.
    func reveal(task id: String) {
        guard let task = snap.task(id) else { return }
        if !visible.contains(where: { $0.id == id }) {
            place = task.isIdea ? .ideas : task.listId == ListModel.inbox ? .inbox : .list(task.listId)
        }
        selection = [id]
        anchor = id
        showInspector = true
    }

    /// A new event at a time on the panel: the add-to-calendar form, with the day and start filled in.
    func newEvent(day: String, time: String?) {
        guard calendar.connected else { calendar.openSettings(); return }
        var form = EventForm()
        let said = Format.day(day)
        form.day = said == "today" || said == "tomorrow" ? said : day
        if let time { form.start = Format.time(time) }
        calendarForm = form
    }

    /// Puts a task (or nothing yet) on Google Calendar: the form, filled in the rules' way.
    func addToCalendar(_ task: TaskModel? = nil) {
        guard calendar.connected else {
            calendar.note = "connect google calendar first (settings › google calendar)"
            calendar.openSettings()
            return
        }
        calendarForm = calendar.form(for: task)
    }
}

/// The swipe going on over a task, on its own so only the task rows watch it.
@MainActor
final class Swiping: ObservableObject {
    @Published var swipe: AppModel.Swipe?
}
