import Foundation

/// `/pull <words>`: the one thing the words describe, found where it is and brought in as a task:
/// an assignment on Canvas (its due day and time, its course's list, its Canvas link), an event on
/// Google Calendar (its day and time, its link), or an email (its subject, a day it names, its link).
/// A word naming the place ("canvas", "calendar", "email") looks only there; otherwise everywhere
/// that's connected, Canvas first. Nothing's guessed: it's the best match only if most of the words
/// are in it.
enum Lookup {
    struct Found {
        var draft: TaskDraft
        /// Where it was found: "canvas", "calendar", "email".
        var source: String
        /// What it's called there.
        var title: String
        var link: String?
        /// A task for it that's already in the list.
        var existing: String?
    }

    /// What a pull brought back: the one thing, or (asked for many: "meetings", "assignments") each
    /// one that fits, soonest first.
    struct Pulled {
        var found: [Found]
        var many: Bool
        /// What kind of thing, said plainly ("meetings", "events"), for many.
        var what: String
        /// The list it was pulled for, if one was.
        var list: ListModel?
    }

    /// What's asked for, read from the words.
    struct Ask {
        /// The words the thing itself must have.
        var words: [String]
        /// Where to look, if a word names the place.
        var place: String?
        /// A kind of thing ("meetings": timed events with others), if a word names one.
        var kind: Kind?
        /// Each one that fits, not just the one: a plural ("meetings"), or "all", "upcoming".
        var many = false
        /// The list it's for: the one it's typed in, or one named "~treehacks".
        var list: ListModel?
        /// Only the list's own name was said ("/pull treehacks" in treehacks): the next thing about it.
        var aboutList = false

        /// Whether there's anything to look for.
        var asksSomething: Bool { !words.isEmpty || kind != nil || (list != nil && (many || aboutList)) }
    }

    enum Kind: String {
        case meeting = "meetings", event = "events", assignment = "assignments", email = "emails", deadline = "deadlines"
        /// One of them ("meeting").
        var one: String { String(rawValue.dropLast()) }
        /// Where one's found.
        var places: Set<String> {
            switch self {
            case .meeting, .event: return ["calendar"]
            case .assignment: return ["canvas"]
            case .email: return ["email"]
            case .deadline: return ["canvas", "calendar"]
            }
        }
    }

    /// The words naming where to look.
    static let places: [String: String] = ["canvas": "canvas", "calendar": "calendar", "cal": "calendar", "gcal": "calendar",
                                           "email": "email", "mail": "email", "gmail": "email"]
    /// The words naming a kind of thing (and where it's found), the plural asking for each one.
    static let kinds: [String: (kind: Kind, many: Bool)] = [
        "meeting": (.meeting, false), "meetings": (.meeting, true), "call": (.meeting, false), "calls": (.meeting, true),
        "sync": (.meeting, false), "syncs": (.meeting, true), "standup": (.meeting, false), "standups": (.meeting, true),
        "event": (.event, false), "events": (.event, true),
        "assignment": (.assignment, false), "assignments": (.assignment, true), "homework": (.assignment, false),
        "emails": (.email, true), "mails": (.email, true),
        "deadline": (.deadline, false), "deadlines": (.deadline, true),
    ]
    static let manyWords: Set<String> = ["all", "every", "upcoming", "coming"]
    private static let skip: Set<String> = ["the", "a", "an", "my", "for", "on", "in", "from", "at", "to", "of", "and", "that", "this", "find",
                                            "related", "about", "with", "any", "some", "next", "soon"]
    /// What a meeting's called, when its title says so.
    private static let meetingWords: Set<String> = ["meeting", "meet", "sync", "standup", "stand", "checkin", "check", "call", "huddle",
                                                    "interview", "office", "hours", "retro", "planning", "kickoff", "debrief", "catchup",
                                                    "chat", "1on1", "oneonone", "review", "session", "briefing"]
    /// How far ahead "upcoming" looks.
    static let ahead: TimeInterval = 30 * 86400
    /// At most this many at once.
    static let most = 20

    /// The words to look for, and where (if one's named). (The command line's and the menu's.)
    static func split(_ query: String) -> (words: [String], place: String?) {
        let ask = read(query, snap: nil)
        return (ask.words, ask.place)
    }

    /// What the words ask for. `list`: the list it's typed in (a "~list" in the words wins).
    static func read(_ query: String, snap: Snapshot?, list: ListModel? = nil) -> Ask {
        var ask = Ask(words: [], list: list?.isSpecial == false ? list : nil)
        // "~treehacks": for that list.
        if let snap {
            for piece in query.split(separator: " ") where piece.hasPrefix("~") && piece.count > 1 {
                let handle = TodQuick.words(String(piece.dropFirst())).joined()
                if let named = snap.ownLists.first(where: { $0.handle == handle }) { ask.list = named }
            }
        }
        let own = Set(ask.list.map(names) ?? [])
        var kindWords: [String] = []
        var saidMany = false
        var saidOwn = false
        for word in tokens(query) {
            if let named = places[word] { ask.place = named; continue }
            if let kind = kinds[word] {
                ask.kind = kind.kind
                kindWords.append(word)
                continue
            }
            if manyWords.contains(word) { saidMany = true; continue }
            // The list's own name: it's what the list is for already.
            if own.contains(word), !skip.contains(word) { saidOwn = true; continue }
            if skip.contains(word) { continue }
            ask.words.append(word)
        }
        // A kind found somewhere else than the place named ("zoom call invite email"): just a word to look for.
        if let kind = ask.kind, let place = ask.place, !kind.places.contains(place) {
            ask.kind = nil
            ask.words += kindWords
        }
        ask.many = saidMany || (ask.kind != nil && kindWords.contains { kinds[$0]?.many == true })
        ask.aboutList = saidOwn && ask.words.isEmpty && ask.kind == nil && !ask.many && ask.list != nil
        switch ask.kind {
        case .meeting?, .event?: ask.place = ask.place ?? "calendar"
        case .assignment?: ask.place = ask.place ?? "canvas"
        case .email?: ask.place = ask.place ?? "email"
        default: break
        }
        return ask
    }

    /// Lower case letters and numbers, word by word ("CS 106B:" → "cs", "106b").
    static func tokens(_ text: String) -> [String] {
        text.lowercased().folding(options: .diacriticInsensitive, locale: nil)
            .split { !($0.isLetter || $0.isNumber) }.map(String.init)
    }

    /// A list's own name, as words ("🌲 treehacks" → "treehacks").
    static func names(_ list: ListModel) -> [String] {
        tokens(list.mark.map(\.rest) ?? list.name).filter { !skip.contains($0) }
    }

    /// How well the words fit some text: the share of them in it (whole words, or the start of one,
    /// or run together: "cs106b" for "cs 106b").
    static func fit(_ words: [String], _ text: String) -> Double {
        guard !words.isEmpty else { return 0 }
        let have = tokens(text)
        let joined = have.joined()
        let found = words.filter { word in
            have.contains { $0 == word || (word.count >= 3 && $0.hasPrefix(word)) } || (word.count >= 4 && joined.contains(word))
        }
        return Double(found.count) / Double(words.count)
    }

    /// Whether some text is about the list: every word of its name in it ("treehacks"; "cs 106b",
    /// or "cs106b" run together).
    static func about(_ list: ListModel, _ text: String) -> Bool {
        let name = names(list)
        guard !name.isEmpty else { return false }
        if fit(name, text) >= 1 { return true }
        let joined = name.joined()
        return joined.count >= 4 && tokens(text).joined().contains(joined)
    }

    /// Enough of the words: most of them (all of one or two). No words, anything fits.
    static func fits(_ words: [String], _ text: String) -> Bool {
        words.isEmpty || fit(words, text) >= (words.count <= 2 ? 1.0 : 0.75)
    }

    /// The best of these that fits well enough: most of the words (all of one or two), the closest
    /// date breaking a tie.
    static func best<T>(_ items: [T], words: [String], text: (T) -> String, date: (T) -> Date, now: Date) -> T? {
        items.filter { fits(words, text($0)) }
            .max { a, b in
                let fa = fit(words, text(a)), fb = fit(words, text(b))
                return fa != fb ? fa < fb : abs(date(a).timeIntervalSince(now)) > abs(date(b).timeIntervalSince(now))
            }
    }

    /// The ones to pull from what fits: for the list, those about it if any are (and only those if
    /// nothing else was said); then the one best, or (many) each, soonest first.
    static func choose<T>(_ items: [T], ask: Ask, text: (T) -> String, related: (T) -> Bool, date: (T) -> Date, now: Date) -> [T] {
        var pool = items.filter { fits(ask.words, text($0)) }
        if ask.list != nil {
            let about = pool.filter(related)
            if !about.isEmpty || ask.words.isEmpty { pool = about }
        }
        if ask.many { return Array(pool.sorted { date($0) < date($1) }.prefix(most)) }
        if ask.words.isEmpty {
            // Just a kind ("the meeting"): the next one.
            return pool.filter { date($0) >= now }.min { date($0) < date($1) }.map { [$0] } ?? []
        }
        return best(pool, words: ask.words, text: text, date: date, now: now).map { [$0] } ?? []
    }

    /// One thing (or, asked for many, each one) the words describe, from where it is.
    static func find(_ query: String, snap: Snapshot, list: ListModel? = nil, now: Date = Date()) async throws -> Pulled {
        let ask = read(query, snap: snap, list: list)
        guard ask.asksSomething else {
            throw Ops.Failure("say what to pull (“/pull pwr rba final draft canvas”, “/pull calendar meetings”)")
        }
        let what = ask.kind?.rawValue ?? "things"
        let place = ask.place
        var looked: [String] = []
        var trouble: [String] = []
        if place == nil || place == "canvas" {
            if Canvas.isConnected {
                looked.append("canvas")
                do {
                    let found = try await canvas(ask, snap: snap, now: now)
                    if !found.isEmpty { return Pulled(found: found, many: ask.many, what: what, list: ask.list) }
                } catch { trouble.append("canvas: \(error)") }
            } else if place == "canvas" { throw Ops.Failure("canvas isn't connected (settings › canvas)") }
        }
        if place == nil || place == "calendar" {
            if GoogleAuth.isConnected {
                looked.append("the calendar")
                do {
                    let found = try await calendar(ask, snap: snap, now: now)
                    if !found.isEmpty { return Pulled(found: found, many: ask.many, what: what, list: ask.list) }
                } catch { trouble.append("calendar: \(error)") }
            } else if place == "calendar" { throw Ops.Failure("google calendar isn't connected (settings › google calendar)") }
        }
        if place == nil || place == "email" {
            if MailSettings.load().gmail, GoogleAuth.allows(Gmail.scope) {
                looked.append("gmail")
                do {
                    let found = try await email(ask, snap: snap, now: now)
                    if !found.isEmpty { return Pulled(found: found, many: ask.many, what: what, list: ask.list) }
                } catch { trouble.append("gmail: \(error)") }
            } else if place == "email" { throw Ops.Failure("gmail isn't on (settings › email)") }
        }
        if looked.isEmpty { throw Ops.Failure("nothing's connected to look in (canvas, google calendar, gmail)") }
        let asked = (ask.words + (ask.kind.map { [$0.rawValue] } ?? [])).joined(separator: " ")
        let said = "nothing in " + looked.joined(separator: ", ") + " matches “" + asked + "”"
            + (ask.list.map { " for " + ($0.mark.map(\.rest) ?? $0.name) } ?? "")
        throw Ops.Failure(trouble.isEmpty ? said : said + " (" + trouble.joined(separator: "; ") + ")")
    }

    // MARK: - where it looks

    private static func canvas(_ ask: Ask, snap: Snapshot, now: Date) async throws -> [Found] {
        guard ask.kind == nil || ask.kind == .assignment || ask.kind == .deadline else { return [] }
        let settings = CanvasSettings.load()
        let from = now.addingTimeInterval(-45 * 86400), to = now.addingTimeInterval(200 * 86400)
        var items: [CanvasItem]
        if let token = Canvas.token {
            items = try await Canvas.planner(site: GoogleAuth.env("TOYL_CANVAS") ?? settings.site, token: token, from: from, to: to)
        } else if let feed = Canvas.feed {
            items = try await Canvas.calendarFeed(feed)
        } else {
            return []
        }
        // Many: what's still to do, coming up.
        if ask.many { items = items.filter { !$0.finished && $0.due >= now && $0.due <= now.addingTimeInterval(ahead) } }
        let related: (CanvasItem) -> Bool = { item in
            guard let list = ask.list else { return false }
            return Canvas.list(for: item.course, in: snap)?.id == list.id || about(list, item.course + " " + item.title)
        }
        return choose(items, ask: ask, text: { $0.title + " " + $0.course }, related: related, date: \.due, now: now).map { item in
            let day = Day.string(item.due)
            let time = item.allDay ? nil : Day.clock(item.due)
            var draft = TaskDraft(title: item.title.lowercased())
            draft.due = day
            draft.time = time
            draft.listId = (related(item) ? ask.list?.id : nil) ?? Canvas.list(for: item.course, in: snap)?.id ?? ask.list?.id ?? ListModel.inbox
            draft.source = "canvas"
            draft.notes = item.url ?? ""
            draft.canvas = CanvasLink(id: item.id, course: item.course, url: item.url, due: day + (time.map { " " + $0 } ?? ""))
            let existing = snap.tasks.first { $0.canvas?.id == item.id }?.id
            return Found(draft: draft, source: "canvas", title: item.title, link: item.url, existing: existing)
        }
    }

    /// A meeting: a timed event with others in it, or a call, or called one ("sync", "standup").
    static func isMeeting(_ event: GEvent) -> Bool {
        guard !event.allDay else { return false }
        if event.guests > 1 || event.video { return true }
        let words = Set(tokens(event.title))
        return !words.isDisjoint(with: meetingWords) || event.title.contains("1:1")
    }

    /// A deadline on the calendar: one that says it's due ("essay due", "deadline", "submit").
    static func isDeadline(_ event: GEvent) -> Bool {
        !Set(tokens(event.title)).isDisjoint(with: ["due", "deadline", "deadlines", "submit", "submission", "turn"])
    }

    private static func calendar(_ ask: Ask, snap: Snapshot, now: Date) async throws -> [Found] {
        guard ask.kind == nil || ask.kind == .meeting || ask.kind == .event || ask.kind == .deadline else { return [] }
        // Every calendar in your Google list (asked for, a pull looks past what toyl leaves out: a
        // club's calendar, say), and any shown in toyl.
        let calendars = try await GoogleCalendarAPI.calendars().filter { $0.shownInGoogle || ClassPull.isShown($0) }
        // Many: coming up (not over yet). One: a little behind too.
        let from = ask.many ? now : now.addingTimeInterval(-14 * 86400)
        let to = now.addingTimeInterval(ask.many ? ahead : 150 * 86400)
        typealias Seen = (event: GEvent, calendar: GCalendar, label: String)
        var events: [Seen] = []
        for calendar in calendars {
            for event in try await GoogleCalendarAPI.events(calendar.id, from: from, to: to) where event.status != "cancelled" {
                if ask.many, event.end <= now { continue }
                if ask.kind == .meeting, !isMeeting(event) { continue }
                if ask.kind == .deadline, !isDeadline(event) { continue }
                let label = event.labelId.flatMap { id in calendar.labels.first { $0.id == id }?.name } ?? ""
                events.append((event, calendar, label))
            }
        }
        // The same event on two calendars (a club's, and your own): once.
        var twice: Set<String> = []
        events = events.sorted { $0.event.start < $1.event.start }.filter { item in
            twice.insert(item.event.title.lowercased() + "|" + String(item.event.start.timeIntervalSince1970)).inserted
        }
        // A repeating one, many: its next time only (not every week of it).
        if ask.many {
            var seen: Set<String> = []
            events = events.filter { item in
                guard let series = item.event.series else { return true }
                return seen.insert(series).inserted
            }
        }
        let text: (Seen) -> String = { [$0.event.title, String($0.event.description.prefix(300)), $0.event.location, $0.calendar.name, $0.label].joined(separator: " ") }
        // About the list: its label, its calendar, or its words name it.
        let related: (Seen) -> Bool = { item in ask.list.map { about($0, text(item)) } ?? false }
        return choose(events, ask: ask, text: text, related: related, date: \.event.start, now: now).map { pick in
            let event = pick.event
            var draft = TaskDraft(title: event.title)
            draft.due = Day.string(event.start)
            if !event.allDay {
                draft.time = Day.clock(event.start)
                let minutes = Int(event.end.timeIntervalSince(event.start) / 60)
                if minutes > 0 { draft.duration = minutes }
            }
            draft.listId = (related(pick) ? ask.list?.id : nil)
                ?? Canvas.list(for: event.title + " " + pick.calendar.name + " " + pick.label, in: snap)?.id ?? ask.list?.id ?? ListModel.inbox
            draft.source = "calendar"
            draft.notes = event.link ?? ""
            // It follows the event: moved on the calendar, it moves too (the event's never written to).
            draft.event = EventLink(id: event.id, calendar: event.calendarId, follows: true)
            let existing = snap.tasks.first { $0.event?.id == event.id || ($0.title.lowercased() == event.title.lowercased() && $0.due == draft.due) }?.id
            return Found(draft: draft, source: "calendar", title: event.title, link: event.link, existing: existing)
        }
    }

    private static func email(_ ask: Ask, snap: Snapshot, now: Date) async throws -> [Found] {
        guard ask.kind == nil || ask.kind == .email else { return [] }
        var search = ask.words.isEmpty ? (ask.list.map(names) ?? []) : ask.words
        // Just "emails": the important ones of the last month.
        if search.isEmpty, ask.many { search = ["is:important", "newer_than:30d"] }
        guard !search.isEmpty else { return [] }
        let messages = try await Gmail.search(search, limit: ask.many ? 15 : 8)
        let text: (MailMessage) -> String = { $0.subject + " " + $0.from + " " + $0.snippet }
        let related: (MailMessage) -> Bool = { message in ask.list.map { about($0, text(message)) } ?? false }
        return choose(messages, ask: ask, text: text, related: related, date: \.received, now: now).map { message in
            var draft = TaskDraft(title: MailRules.tidy(message.subject).lowercased())
            draft.due = MailRules.dueDay(in: message.subject + " " + message.snippet, received: message.received)
            draft.listId = (related(message) ? ask.list?.id : nil) ?? Canvas.list(for: message.subject, in: snap)?.id ?? ask.list?.id ?? ListModel.inbox
            draft.source = "email"
            draft.notes = message.link ?? ""
            draft.email = MailLink(account: message.account, id: message.id, from: message.from, subject: message.subject, link: message.link)
            let existing = snap.tasks.first { $0.email?.id == message.id }?.id
            return Found(draft: draft, source: "email", title: message.subject, link: message.link, existing: existing)
        }
    }
}
