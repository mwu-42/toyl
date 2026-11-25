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

    /// The words naming where to look.
    static let places: [String: String] = ["canvas": "canvas", "calendar": "calendar", "cal": "calendar", "gcal": "calendar",
                                           "event": "calendar", "email": "email", "mail": "email", "gmail": "email"]
    private static let skip: Set<String> = ["the", "a", "an", "my", "for", "on", "in", "from", "at", "to", "of", "and", "that", "this", "find"]

    /// The words to look for, and where (if one's named).
    static func split(_ query: String) -> (words: [String], place: String?) {
        var place: String?
        var words: [String] = []
        for word in tokens(query) {
            if let named = places[word] { place = named } else if !skip.contains(word) { words.append(word) }
        }
        return (words, place)
    }

    /// Lower case letters and numbers, word by word ("CS 106B:" → "cs", "106b").
    static func tokens(_ text: String) -> [String] {
        text.lowercased().folding(options: .diacriticInsensitive, locale: nil)
            .split { !($0.isLetter || $0.isNumber) }.map(String.init)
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

    /// The best of these that fits well enough: most of the words (all of one or two), the closest
    /// date breaking a tie.
    static func best<T>(_ items: [T], words: [String], text: (T) -> String, date: (T) -> Date, now: Date) -> T? {
        let needed = words.count <= 2 ? 1.0 : 0.75
        return items.map { ($0, fit(words, text($0))) }
            .filter { $0.1 >= needed }
            .max { a, b in a.1 != b.1 ? a.1 < b.1 : abs(date(a.0).timeIntervalSince(now)) > abs(date(b.0).timeIntervalSince(now)) }?.0
    }

    static func find(_ query: String, snap: Snapshot, now: Date = Date()) async throws -> Found {
        let (words, place) = split(query)
        guard !words.isEmpty else { throw Ops.Failure("say what to pull (“/pull pwr rba final draft canvas”)") }
        var looked: [String] = []
        var trouble: [String] = []
        if place == nil || place == "canvas" {
            if Canvas.isConnected {
                looked.append("canvas")
                do { if let found = try await canvas(words, snap: snap, now: now) { return found } } catch { trouble.append("canvas: \(error)") }
            } else if place == "canvas" { throw Ops.Failure("canvas isn't connected (settings › canvas)") }
        }
        if place == nil || place == "calendar" {
            if GoogleAuth.isConnected {
                looked.append("the calendar")
                do { if let found = try await calendar(words, snap: snap, now: now) { return found } } catch { trouble.append("calendar: \(error)") }
            } else if place == "calendar" { throw Ops.Failure("google calendar isn't connected (settings › google calendar)") }
        }
        if place == nil || place == "email" {
            if MailSettings.load().gmail, GoogleAuth.allows(Gmail.scope) {
                looked.append("gmail")
                do { if let found = try await email(words, snap: snap, now: now) { return found } } catch { trouble.append("gmail: \(error)") }
            } else if place == "email" { throw Ops.Failure("gmail isn't on (settings › email)") }
        }
        if looked.isEmpty { throw Ops.Failure("nothing's connected to look in (canvas, google calendar, gmail)") }
        let said = "nothing in " + looked.joined(separator: ", ") + " matches “" + words.joined(separator: " ") + "”"
        throw Ops.Failure(trouble.isEmpty ? said : said + " (" + trouble.joined(separator: "; ") + ")")
    }

    // MARK: - where it looks

    private static func canvas(_ words: [String], snap: Snapshot, now: Date) async throws -> Found? {
        let settings = CanvasSettings.load()
        let from = now.addingTimeInterval(-45 * 86400), to = now.addingTimeInterval(200 * 86400)
        let items: [CanvasItem]
        if let token = Canvas.token {
            items = try await Canvas.planner(site: GoogleAuth.env("TOYL_CANVAS") ?? settings.site, token: token, from: from, to: to)
        } else if let feed = Canvas.feed {
            items = try await Canvas.calendarFeed(feed)
        } else {
            return nil
        }
        guard let item = best(items, words: words, text: { $0.title + " " + $0.course }, date: \.due, now: now) else { return nil }
        let day = Day.string(item.due)
        let time = item.allDay ? nil : Day.clock(item.due)
        var draft = TaskDraft(title: item.title.lowercased())
        draft.due = day
        draft.time = time
        draft.listId = Canvas.list(for: item.course, in: snap)?.id ?? ListModel.inbox
        draft.source = "canvas"
        draft.notes = item.url ?? ""
        draft.canvas = CanvasLink(id: item.id, course: item.course, url: item.url, due: day + (time.map { " " + $0 } ?? ""))
        let existing = snap.tasks.first { $0.canvas?.id == item.id }?.id
        return Found(draft: draft, source: "canvas", title: item.title, link: item.url, existing: existing)
    }

    private static func calendar(_ words: [String], snap: Snapshot, now: Date) async throws -> Found? {
        let calendars = try await GoogleCalendarAPI.calendars().filter(ClassPull.isShown)
        let from = now.addingTimeInterval(-14 * 86400), to = now.addingTimeInterval(150 * 86400)
        var events: [(event: GEvent, calendar: GCalendar)] = []
        for calendar in calendars {
            for event in try await GoogleCalendarAPI.events(calendar.id, from: from, to: to) where event.status != "cancelled" {
                events.append((event, calendar))
            }
        }
        guard let pick = best(events, words: words, text: { $0.event.title + " " + $0.event.description.prefix(300) + " " + $0.calendar.name },
                              date: \.event.start, now: now) else { return nil }
        let event = pick.event
        var draft = TaskDraft(title: event.title)
        draft.due = Day.string(event.start)
        if !event.allDay {
            draft.time = Day.clock(event.start)
            let minutes = Int(event.end.timeIntervalSince(event.start) / 60)
            if minutes > 0 { draft.duration = minutes }
        }
        draft.listId = Canvas.list(for: event.title + " " + pick.calendar.name, in: snap)?.id ?? ListModel.inbox
        draft.source = "calendar"
        draft.notes = event.link ?? ""
        let existing = snap.tasks.first { $0.event?.id == event.id || ($0.title.lowercased() == event.title.lowercased() && $0.due == draft.due) }?.id
        return Found(draft: draft, source: "calendar", title: event.title, link: event.link, existing: existing)
    }

    private static func email(_ words: [String], snap: Snapshot, now: Date) async throws -> Found? {
        let messages = try await Gmail.search(words)
        guard let message = best(messages, words: words, text: { $0.subject + " " + $0.from + " " + $0.snippet }, date: \.received, now: now) else { return nil }
        var draft = TaskDraft(title: MailRules.tidy(message.subject).lowercased())
        draft.due = MailRules.dueDay(in: message.subject + " " + message.snippet, received: message.received)
        draft.listId = Canvas.list(for: message.subject, in: snap)?.id ?? ListModel.inbox
        draft.source = "email"
        draft.notes = message.link ?? ""
        draft.email = MailLink(account: message.account, id: message.id, from: message.from, subject: message.subject, link: message.link)
        let existing = snap.tasks.first { $0.email?.id == message.id }?.id
        return Found(draft: draft, source: "email", title: message.subject, link: message.link, existing: existing)
    }
}
