import SwiftUI

/// The journal: a few words written for a day, each a small strip of paper added to the collection,
/// the latest on top. Written at the top (Return files it), for today or a day picked, with how much
/// it matters (0 to 3, a click on the marks). Shown as the strips by day, or as a month: a day there
/// shows just its strips.
struct JournalPage: View {
    @ObservedObject var model: AppModel
    @Local private var text = ""
    @Local private var day = Day.today()
    @Local private var importance = 0
    @Local private var picking = false

    var body: some View {
        VStack(spacing: 0) {
            writer
            if model.journalMonth {
                JournalMonth(model: model)
                    .padding(.horizontal, 28)
                    .padding(.bottom, 10)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
            strips
        }
    }

    /// Where a strip's written: the words, the day it's for, how much it matters.
    private var writer: some View {
        VStack(alignment: .leading, spacing: 8) {
            PlainField(text: $text, placeholder: "write", font: Theme.nsFont(16), name: "journal",
                       onSubmit: file, onEscape: { if text.isEmpty { model.leaveTyping() } else { text = "" } }, wraps: true)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 14) {
                Button { picking.toggle() } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "calendar").font(.system(size: 11))
                        Text(Format.day(day)).font(Theme.font(14))
                    }
                    .foregroundStyle(day == Day.today() ? Theme.secondary : Theme.ink)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(Format.longDay(day))
                .popover(isPresented: $picking, arrowEdge: .bottom) {
                    MonthGrid(picked: day, weekStart: model.snap.weekStart) { picked in
                        day = picked
                        picking = false
                    }
                    .padding(14)
                    .frame(width: 260)
                }
                Importance(level: importance) { importance = ($0 + 1) % 4 }
                Spacer()
                if !text.trimmingCharacters(in: .whitespaces).isEmpty {
                    Quiet(label: "file it", symbol: "return", size: 13, tint: Theme.ink, action: file)
                        .transition(.opacity)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Strip(lifted: true))
        .frame(maxWidth: 660)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 28)
        .padding(.bottom, 16)
        .animation(.easeOut(duration: 0.15), value: text.isEmpty)
    }

    private func file() {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return model.leaveTyping() }
        model.addJournal(text, day: day, importance: importance)
        text = ""
        importance = 0
    }

    /// The collection: by day, the latest first.
    private var strips: some View {
        let shown = model.journalShown
        let days = Dictionary(grouping: shown, by: \.day)
        return ScrollView {
            Rows(spacing: 7, count: shown.count + days.count) {
                if let picked = model.journalDay {
                    HStack(spacing: 10) {
                        Text(Format.longDay(picked)).font(Theme.font(14, bold: true))
                        Quiet(label: "every day", size: 13) { withAnimation(.snappy(duration: 0.2)) { model.journalDay = nil } }
                        Spacer()
                    }
                    .padding(.horizontal, 4)
                }
                ForEach(days.keys.sorted(by: >), id: \.self) { key in
                    // "today · wed nov 25", "yesterday · tue nov 24", then just "fri nov 20".
                    Text(["today", "yesterday"].contains(Format.day(key)) ? Format.day(key) + "  ·  " + Format.shortDay(key) : Format.shortDay(key))
                        .font(Theme.font(13.5))
                        .foregroundStyle(Theme.faint)
                        .padding(.horizontal, 4)
                        .padding(.top, 12)
                    ForEach(days[key] ?? []) { entry in
                        JournalStrip(model: model, entry: entry)
                            .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity), removal: .opacity))
                    }
                }
                if shown.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "book").font(.system(size: 14))
                        Text(model.filter.isEmpty ? (model.journalDay == nil ? "nothing written yet" : "nothing that day") : "nothing matches “\(model.filter)”")
                            .font(Theme.font(17))
                    }
                    .foregroundStyle(Theme.faint)
                    .padding(.top, 20)
                    .padding(.horizontal, 4)
                }
                Color.clear.frame(height: 60)
            }
            .frame(maxWidth: 660, alignment: .leading)
            .padding(.horizontal, 28)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.automatic)
    }
}

/// A strip of paper: a shade whiter than the page, a hairline round it and a breath of shadow.
struct Strip: View {
    var lifted = false
    var body: some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(Color.white)
            .shadow(color: .black.opacity(lifted ? 0.08 : 0.05), radius: lifted ? 3 : 1.5, y: 1)
            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Theme.rule.opacity(0.9), lineWidth: 1))
    }
}

/// How much an entry matters, 0 to 3: three small marks, as many filled. A click goes up one (after 3, back to 0).
struct Importance: View {
    let level: Int
    let change: (Int) -> Void

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<3, id: \.self) { index in
                Circle()
                    .fill(index < level ? Theme.accent : Color.clear)
                    .overlay(Circle().strokeBorder(index < level ? Theme.accent : Theme.faint.opacity(0.7), lineWidth: 1))
                    .frame(width: 7, height: 7)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture { change(level) }
        .help(level == 0 ? "how much it matters: 0" : "matters: \(level) of 3")
    }
}

/// One entry, a strip: how much it matters, its words, when it was written. A double-click changes
/// the words in place; a right-click moves it to another day, sets how much it matters, or deletes it.
struct JournalStrip: View {
    @ObservedObject var model: AppModel
    let entry: JournalEntry
    @Local private var editing = false
    @Local private var picking = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Importance(level: entry.importance) { model.updateJournal(entry.id, importance: ($0 + 1) % 4) }
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
            Text(entry.text)
                .font(Theme.font(15.5))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .opacity(editing ? 0 : 1)
                .overlay(alignment: .topLeading) {
                    if editing {
                        StripEditor(text: entry.text) { words in
                            if let words { model.updateJournal(entry.id, text: words) }
                            editing = false
                        }
                    }
                }
                .onTapGesture(count: 2) { editing = true }
            Text(Format.time(Day.clock(entry.createdAt))).font(Theme.font(12)).foregroundStyle(Theme.faint)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Strip())
        .popover(isPresented: $picking, arrowEdge: .bottom) {
            MonthGrid(picked: entry.day, weekStart: model.snap.weekStart) { day in
                model.updateJournal(entry.id, day: day)
                picking = false
            }
            .padding(14)
            .frame(width: 260)
        }
        .contextMenu {
            Button("change the words") { editing = true }
            Button("another day…") { picking = true }
            Menu("how much it matters") {
                ForEach(0..<4, id: \.self) { level in
                    Button(level == entry.importance ? "● \(level)" : "\(level)") { model.updateJournal(entry.id, importance: level) }
                }
            }
            Divider()
            Button("delete", role: .destructive) { model.deleteJournal(entry.id) }
        }
    }
}

/// A strip's words changed in place: Return (or a click away) keeps them, Escape doesn't. `done` gets
/// the new words, or nil.
private struct StripEditor: View {
    let text: String
    let done: (String?) -> Void
    @Local private var draft: String
    @Local private var finished = false

    init(text: String, done: @escaping (String?) -> Void) {
        self.text = text
        self.done = done
        _draft = Local(initialValue: text)
    }

    var body: some View {
        PlainField(text: $draft, font: Theme.nsFont(15.5), name: "strip", autofocus: true,
                   onSubmit: { finish(keep: true) }, onEscape: { finish(keep: false) }, onEnd: { finish(keep: true) }, wraps: true)
            .fixedSize(horizontal: false, vertical: true)
            .onDisappear { finish(keep: true) }
    }

    private func finish(keep: Bool) {
        guard !finished else { return }
        finished = true
        let words = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        Keys.letGo()
        done(keep && !words.isEmpty && words != text ? words : nil)
    }
}

/// The journal as a month: each day with what's written then (a mark for each strip, gold for the
/// most it matters); a click on a day shows just that day's strips.
struct JournalMonth: View {
    @ObservedObject var model: AppModel
    @Local private var shown = Day.today()

    var body: some View {
        let days = CalendarDays.month(of: shown, start: model.snap.weekStart)
        let byDay = Dictionary(grouping: model.snap.journal, by: \.day)
        let today = Day.today()
        VStack(spacing: 6) {
            HStack {
                Text(title).font(Theme.font(16, bold: true))
                Spacer()
                Quiet(label: "", symbol: "chevron.left", size: 13) { step(-1) }.help("the month before")
                Quiet(label: "today", size: 13) { shown = today }
                Quiet(label: "", symbol: "chevron.right", size: 13) { step(1) }.help("the month after")
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                ForEach(0..<7, id: \.self) { index in
                    Text(["s", "m", "t", "w", "t", "f", "s"][(index + model.snap.weekStart) % 7])
                        .font(Theme.font(12)).foregroundStyle(Theme.faint)
                }
                ForEach(days, id: \.self) { day in
                    let entries = byDay[day] ?? []
                    let picked = model.journalDay == day
                    let most = entries.map(\.importance).max() ?? 0
                    VStack(spacing: 3) {
                        Text(String(Int(day.suffix(2)) ?? 0))
                            .font(Theme.font(14, bold: picked))
                            .foregroundStyle(day == today ? Theme.accent : CalendarDays.isSameMonth(day, shown) ? Theme.ink : Theme.faint)
                        HStack(spacing: 2) {
                            ForEach(0..<min(entries.count, 4), id: \.self) { _ in
                                Capsule().fill(most > 0 ? Theme.accent.opacity(0.4 + 0.2 * Double(most)) : Theme.faint).frame(width: 7, height: 2.5)
                            }
                        }
                        .frame(height: 4)
                    }
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .background(RoundedRectangle(cornerRadius: 6).fill(picked ? Theme.selection : Color.clear))
                    .contentShape(Rectangle())
                    .onTapGesture { withAnimation(.snappy(duration: 0.2)) { model.journalDay = picked ? nil : day } }
                    .help(entries.isEmpty ? Format.longDay(day) : "\(Format.longDay(day)) · \(entries.count) written")
                }
            }
        }
        .padding(12)
        .background(Strip())
        .frame(maxWidth: 660)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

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
