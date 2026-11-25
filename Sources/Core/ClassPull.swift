import Foundation

/// Class tasks from Google Calendar. The events that name a course list (by its code, in the
/// title, the label or the calendar's name) go to Claude (the `claude` command line, on this Mac,
/// signed in as the owner), which says what needs doing: problem sets, readings, exams. Those come
/// in as tasks in each course's list, once (a task of the same title already in that list is
/// left alone). Nothing else on the calendar leaves the Mac.
enum ClassPull {
    /// A class event, the course list it belongs to, and what's said of it.
    struct ClassEvent {
        let event: GEvent
        let list: ListModel
        let label: String?
    }

    /// One thing Claude found to do.
    struct Found: Equatable {
        var title: String
        var due: String
        var time: String?
        var course: String
    }

    /// When it last ran, and what it brought in (so a task deleted since isn't brought back).
    struct Settings: Codable, Equatable {
        var lastPull: Date?
        /// When one was last begun (it may have failed): a weekly pull that fails waits a while.
        var lastTry: Date?
        var seen: [String] = []

        static func load() -> Settings {
            guard let data = try? Data(contentsOf: Paths.classes), let read = try? JSONDecoder.toyl.decode(Settings.self, from: data) else { return Settings() }
            return read
        }

        func save() {
            try? FileManager.default.createDirectory(at: Paths.home, withIntermediateDirectories: true)
            if let data = try? JSONEncoder.toyl.encode(self) { try? data.write(to: Paths.classes, options: .atomic) }
        }

        /// A week since the last pull (and there was one: it goes by itself only once it's been asked
        /// for), and six hours since the last go (so one that fails isn't tried every half hour).
        func due(now: Date = Date()) -> Bool {
            guard let lastPull, now.timeIntervalSince(lastPull) > 7 * 86400 else { return false }
            return lastTry.map { now.timeIntervalSince($0) > 6 * 3600 } ?? true
        }
    }

    /// One pull at a time, in the app or the command line or an agent (two could both add the same
    /// tasks, or lose what the other saw): a lock on a file beside classes.json, held while it runs.
    private static let lock = NSLock()
    nonisolated(unsafe) private static var held: Int32 = -1

    /// Starts one, if none's going anywhere.
    static func begin() -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard held < 0 else { return false }
        try? FileManager.default.createDirectory(at: Paths.home, withIntermediateDirectories: true)
        let file = open(Paths.home.appendingPathComponent(".classes.lock").path, O_CREAT | O_RDWR, 0o600)
        guard file >= 0 else { return false }
        guard flock(file, LOCK_EX | LOCK_NB) == 0 else { close(file); return false }
        held = file
        return true
    }

    static func end() {
        lock.lock(); defer { lock.unlock() }
        guard held >= 0 else { return }
        flock(held, LOCK_UN)
        close(held)
        held = -1
    }

    struct Outcome {
        var seen: [String] = []
        var events = 0
        var drafts: [TaskDraft] = []
        var added: [String] = []
        var summary: String {
            if events == 0 { return "no class events on the calendar" }
            return added.isEmpty ? "nothing new from \(events) class events" : "\(added.count) from the calendar"
        }

        /// For a dry run: what would come in.
        var wouldSay: String {
            if events == 0 { return "no class events on the calendar" }
            return added.isEmpty ? "nothing new from \(events) class events" : "\(added.count) would come in"
        }
    }

    /// Whether toyl shows a calendar: as picked in its calendar panel, else as Google shows it (the
    /// school's feeds left out), as `CalendarBridge.isShown` has it.
    static func isShown(_ calendar: GCalendar) -> Bool {
        if let said = (Paths.defaults.dictionary(forKey: "calendar.shown") as? [String: Bool])?[calendar.id] { return said }
        let name = calendar.name.lowercased()
        return calendar.shownInGoogle && !name.contains("stanford") && !name.contains("treehacks")
    }

    /// The class events on the calendars shown in toyl, today on.
    static func classEvents(snap: Snapshot, days: Int, now: Date = Date()) async throws -> [ClassEvent] {
        let calendars = try await GoogleCalendarAPI.calendars().filter(isShown)
        let start = Calendar.current.startOfDay(for: now)
        let end = start.addingTimeInterval(Double(days) * 86400)
        let courses = snap.ownLists.filter { !$0.archived && isCourse($0) }
        var found: [ClassEvent] = []
        for calendar in calendars {
            for event in try await GoogleCalendarAPI.events(calendar.id, from: start, to: end) where event.status != "cancelled" {
                let label = event.labelId.flatMap { id in calendar.labels.first { $0.id == id }?.name }
                let said = [event.title, label ?? "", calendar.name].joined(separator: " ")
                let fake = Snapshot.only(courses, from: snap)
                if let list = Canvas.list(for: said, in: fake) { found.append(ClassEvent(event: event, list: list, label: label)) }
            }
        }
        return found
    }

    /// A course's list: its name has a course code ("cs 106b", "math 61cm"), and not one that's a
    /// year ("trip 2026"), so only class events leave the Mac.
    static func isCourse(_ list: ListModel) -> Bool {
        let code = Canvas.code(of: list.bareName)
        guard code.coded else { return false }
        let department = String(code.key.prefix { !$0.isNumber })
        return !notCourses.contains(department)
    }

    /// Words with a number after them that aren't a course: "fall 26", "week 1", "top 10".
    private static let notCourses: Set<String> = ["fall", "spring", "winter", "summer", "autumn", "term", "quarter", "semester",
                                                  "year", "week", "day", "days", "top", "chapter", "ch", "room", "page", "part",
                                                  "step", "level", "grade", "trip", "apt", "unit", "lesson", "round", "season", "ps"]

    /// What Claude's asked: the events, and to answer in JSON alone.
    static func prompt(_ events: [ClassEvent], now: Date = Date()) -> String {
        let lines = events.map { item -> String in
            let e = item.event
            let when = Day.string(e.start) + (e.allDay ? "" : " " + Day.clock(e.start))
            let notes = e.description.replacingOccurrences(of: "\n", with: " ").prefix(400)
            return "- [\(item.list.bareName)] \(e.title) · \(when)" + (notes.isEmpty ? "" : " · \(notes)")
        }
        return """
        These are my class events from my calendar, starting today (\(Day.string(now))). Each starts with its course.
        List only the things I need to do: assignments, problem sets, readings, papers, projects, quizzes, exams, \
        anything due. Skip lectures, sections and office hours themselves, unless the event says something is due \
        or has to be done for it. An exam is a task on its own day and time.
        Answer with only a JSON array, no other words. Each item: {"title": a short lowercase task, no course name, \
        "due": "yyyy-mm-dd", "time": "HH:mm" or null, "course": the course exactly as in brackets}. Nothing to do: [].

        \(lines.joined(separator: "\n"))
        """
    }

    /// The `claude` command line: `TOYL_CLAUDE` if set, else where it's usually put.
    static var claudePath: String? {
        if let set = ProcessInfo.processInfo.environment["TOYL_CLAUDE"], !set.isEmpty { return set }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return [home + "/.local/bin/claude", home + "/.claude/local/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Asks Claude, with no tools at all (none built in, no MCP servers, none of the owner's
    /// customizations), in an empty folder of its own, nothing but the prompt: the events' words
    /// are anyone's who sent an invite, so nothing they say can make it do anything. Its answer,
    /// within two minutes.
    static func ask(_ prompt: String, timeout: TimeInterval = 120) throws -> String {
        guard let path = claudePath else { throw Ops.Failure("claude isn't installed (or set TOYL_CLAUDE)") }
        let room = FileManager.default.temporaryDirectory.appendingPathComponent("toyl-classes-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: room, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: room) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = ["-p", prompt, "--model", "haiku", "--output-format", "text",
                             "--tools", "", "--strict-mcp-config", "--safe-mode", "--no-session-persistence"]
        process.currentDirectoryURL = room
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = FileHandle.nullDevice
        try process.run()
        // Both read as they come, so a full pipe can't stall it.
        let said = Gathered(), complaint = Gathered()
        let reading = DispatchGroup()
        for (pipe, into) in [(out, said), (err, complaint)] {
            reading.enter()
            DispatchQueue.global().async {
                into.set(pipe.fileHandleForReading.readDataToEndOfFile())
                reading.leave()
            }
        }
        if reading.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            throw Ops.Failure("claude took too long to answer")
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let words = String(data: complaint.data, encoding: .utf8) ?? ""
            throw Ops.Failure("claude couldn't answer: " + words.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        }
        return String(data: said.data, encoding: .utf8) ?? ""
    }

    /// What a pipe said, from the queue that read it.
    private final class Gathered: @unchecked Sendable {
        private let lock = NSLock()
        private var held = Data()
        func set(_ data: Data) { lock.lock(); held = data; lock.unlock() }
        var data: Data { lock.lock(); defer { lock.unlock() }; return held }
    }

    /// The JSON array in Claude's answer (whatever's around it is ignored: the first "[" that starts
    /// one that reads, to the last "]" that ends it). Nil if there's none.
    static func array(in reply: String) -> [[String: Any]]? {
        let closes = reply.indices.filter { reply[$0] == "]" }.reversed()
        var empty = false
        for open in reply.indices where reply[open] == "[" {
            for close in closes where close > open {
                guard let items = try? JSONSerialization.jsonObject(with: Data(reply[open...close].utf8)) as? [[String: Any]] else { continue }
                // An empty one in the words before the answer ("nothing for [] lecture") doesn't win.
                if !items.isEmpty { return items }
                empty = true
            }
        }
        return empty ? [] : nil
    }

    static func parse(_ reply: String) -> [Found] {
        guard let items = array(in: reply) else { return [] }
        return items.compactMap { item in
            guard let title = (item["title"] as? String)?.trimmingCharacters(in: .whitespaces), !title.isEmpty,
                  let said = item["due"] as? String, said.range(of: #"^\d{4}-\d{1,2}-\d{1,2}$"#, options: .regularExpression) != nil,
                  let date = Day.date(said) else { return nil }
            // As toyl writes them ("2026-12-01", "09:00"), whatever Claude wrote; a time that isn't one is left off.
            let time = (item["time"] as? String).flatMap { text -> String? in
                guard Day.isValidTime(text) else { return nil }
                let parts = text.split(separator: ":").compactMap { Int($0) }
                return String(format: "%02d:%02d", parts[0], parts[1])
            }
            return Found(title: title.lowercased(), due: Day.string(date), time: time, course: item["course"] as? String ?? "")
        }
    }

    /// New tasks for what was found, in each course's list; what's already there is left alone.
    static func plan(_ found: [Found], events: [ClassEvent], snap: Snapshot, seen: Set<String> = []) -> Outcome {
        var outcome = Outcome(events: events.count)
        let lists = Dictionary(events.map { ($0.list.bareName.lowercased(), $0.list) }, uniquingKeysWith: { first, _ in first })
        // Only the events' own lists: what an invite says can't put a task anywhere else.
        let courses = Snapshot.only(Array(lists.values), from: snap)
        // Already there: the same title due the same day in that list (a weekly "reading response" is a new one each week).
        var taken = Set(snap.tasks.map { $0.listId + "\u{1}" + $0.title.lowercased() + "\u{1}" + ($0.due ?? "") })
        for item in found {
            guard let list = lists[item.course.lowercased()] ?? Canvas.list(for: item.course, in: courses) else { continue }
            let once = list.id + "\u{1}" + item.title + "\u{1}" + item.due
            guard !seen.contains(once) else { continue }
            outcome.seen.append(once)
            guard !taken.contains(once) else { continue }
            taken.insert(once)
            var draft = TaskDraft(title: item.title)
            draft.due = item.due
            draft.time = item.time
            draft.listId = list.id
            draft.source = "calendar"
            draft.position = .bottom
            outcome.drafts.append(draft)
            outcome.added.append(item.title)
        }
        return outcome
    }
}

extension Snapshot {
    /// The same, its lists cut down to these (to match against some lists only).
    static func only(_ lists: [ListModel], from snap: Snapshot) -> Snapshot {
        var copy = snap
        copy.lists = lists
        return copy
    }
}
