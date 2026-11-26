import Foundation

/// AGENTS.md, written into toyl's folder: how an agent (Claude, Muse, anything that reads
/// files) finds its way around the list and changes it.
enum AgentDocs {
    static func text() -> String {
        let folder = Paths.home.path
        let program = Paths.program.path
        return """
        # toyl: things off your list

        toyl is a to-do list (a Mac app). This folder is all of it. Read this before changing anything.

        ## Where things are

        - `\(folder)/toyl.json`: the list itself. The app, the `toyl` command, toyl's MCP server and the Oyl \
        menu bar app all work on it.
        - `\(folder)/toyl.md`: the same list as Markdown, rewritten whenever it changes. Read it for a quick \
        look, or edit it (see below).
        - `\(folder)/calendar.json`: the next two weeks of the owner's Google Calendar (events, calendars and their \
        labels) as the app last read them. Read-only.
        - `\(folder)/CALENDAR.md`: the owner's rules for their Google Calendar. Follow them for any event you add.

        ## Reading and changing the list (best first)

        1. **MCP**, if toyl's server is connected (tools named `list_tasks`, `add_task`, `update_task`, \
        `complete_task`, `get_agenda`…). Start with `get_overview`.
        2. **The command line**: `toyl` (or `\(program)`). Add `--json` for JSON.
           - `toyl today`, `toyl inbox`, `toyl upcoming`, `toyl ls [filter]`, `toyl show <id>`, `toyl lists`, `toyl tags`, `toyl agenda`
           - `toyl add "essay draft fri 5pm #cs ~2h"` (read as quick add reads it, below)
           - `toyl done <id or title>`, `toyl undo <id>`, `toyl rm <id>`, `toyl duplicate <id>` (MCP `duplicate_task`: a copy just under it)
           - `toyl edit <id> --title … --due fri --time 17:00 --list cs --tag +reading --tag -old --notes … --pin --someday --repeat weekly --duration 45m`
           - `toyl merge <list> [into]`: fold one list into another (the inbox, if none's named)
           - `toyl timer start <id> [25m]` (no length: till its deadline, within a week), `toyl timer stop`, `toyl timers`
           - `toyl new-list "name" [--group school]`, `toyl autosort [--apply|--all]` (`--all` sorts the whole inbox; what fits nowhere stays)
           - `toyl cal` (calendars and labels), `toyl cal suggest <task>`, `toyl cal add <title> --cal a --label "cs 106b" --day fri --start 3pm --end 4pm` \
        (checks the calendar rules; prints questions and exits 3 when something's missing)
           - `toyl mcp` runs the MCP server on stdin/stdout.
        3. **toyl.md**: edit it like any Markdown file. Tick a box (`[x]`), change a title or what's after its \
        ` — `, add `- [ ] read ch 3 fri #reading` under a list's `##` heading, indent `- [ ]` under a task for a \
        subtask, put `[-]` in a box to delete, add a `## heading` for a new list. Keep the `{t:…}`, `{l:…}` and \
        `{c:…}` ids. Lines you remove are not deleted (say `[-]`). toyl takes the edit in within a few seconds \
        while the app is open, or the next time anything saves.
        4. Don't write `toyl.json` yourself while toyl might be running: use one of the above.

        ## How the list works

        - **Lists** hold tasks, and can have **sections** (`columns` in the file). \
        Lists can sit in **groups** (school, clubs), and hold **projects** (`projects: [{id, name}]` on the list; \
        a task's `project` is one of its list's): the big pieces of work in a list. Make one with `create_project` \
        (or `toyl project add <list> <name>`); put a task in one with `project` on add_task or update_task (or \
        `--project`). `task_to_project` (or `toyl project from <task>`) turns a task's sublist into a project. Moving a task to another list takes it out of its project. The **inbox** (list id `inbox`) holds what hasn't been filed. \
        **Ideas** (list id `dump`) holds loose ideas; its sections are folders.
        - A task has a **deadline** (`due`, `YYYY-MM-DD`, plus `time` `HH:MM`, 24-hour), which can't slip and is \
        late once past. toyl doesn't use aims any more: "by fri" means due fri (don't set `target`). There are no \
        priorities: what's pressing is what's due. **Pinned** keeps \
        a task at the top of today. **Putting it off** (`someday` in the file) moves it into ideas.
        - **Tags** are plain words (`#reading`). **Repeat** is one of daily, weekdays, weekly, biweekly, monthly, \
        yearly: checking a repeating task off adds the next one. **Duration** (minutes) only sets its timer and calendar length; the window doesn't show it. \
        **Spent** is seconds timed on it. A task's **sublist** (`subtasks` in the file) shows under it in the list: \
        call it a sublist, not steps.
        - **Today** shows what's due today or before, plus pinned tasks. **All** (`anytime` in the file and commands) is everything open, and where the window opens. **In progress** \
        (`progress`) is everything in its list's "in progress" section, the ones with a timer going first. \
        **Ideas** holds loose ideas and anything put off. (Agents can also ask for upcoming, dated later, and logbook, done.)
        - Text is shown in lower case, but keep the case the person typed. Don't capitalize their words.

        ## Google Calendar

        toyl reads and writes the owner's Google Calendar itself. To add an event, use the MCP tool `add_to_calendar` \
        (or `toyl cal add`): it writes the event their way (lowercase, no em dashes, no "#" in titles, minimal \
        description, no reminders) on the sub-calendar and label CALENDAR.md says, and it adds nothing until it has the \
        day, the start and end (or all day) and the placement, answering with questions instead. Ask the owner those \
        questions; never guess a day, a time, a length or a calendar. `list_calendars` and `suggest_calendar_placement` \
        help. An event titled "todo: something" becomes a task the next time the app reads the calendar.

        A task's `event` is `{id, calendar}` when toyl put it on the calendar (they keep in step both ways), or \
        `{id, calendar, follows: true}` when the owner tied it to an existing event by dragging the event onto it: \
        then the task takes the event's day, time and length, and toyl never changes that event.

        ## Canvas

        If the owner connected Canvas (settings › canvas, or `toyl canvas`), toyl brings in what's due every half \
        hour: each assignment, quiz and graded discussion is a task due when Canvas says, in the list named like its \
        course, with `source: "canvas"`, `canvas: {id, course, url}` and the Canvas link as its notes. Submitted on \
        Canvas, it's checked off; moved there, it moves. `pull_canvas` (or `toyl canvas pull`) checks now; \
        `is:canvas` finds them.

        ## Class tasks from the calendar

        `pull_class_tasks` (or `toyl cal pull [--days 21] [--dry-run]`) reads the owner's Google Calendar, keeps the \
        events that name a course list by its code ("cs 106b"), and asks the `claude` command line, with no tools, \
        what needs doing in them. Each thing comes in once as a task in its course's list, `source: "calendar"`. \
        `classes.json` keeps when it last ran and what came in; once run by hand, the app runs it weekly.

        ## Backups

        Backups of the whole list are kept on the Mac: one an hour for the last six hours, one a day for a week. `list_backups` \
        (or `toyl backups`) lists them; `restore_backup` (or `toyl restore <n|name>`) puts the list back as it was in \
        one, replacing everything since, so only when the owner asks. The list just before is kept as "before-restore".

        ## The journal

        The owner keeps a journal in toyl: a few words for a day, each with how much it matters (0, the usual, to 3). \
        `add_journal_entry` (or `toyl journal add <words> [--day D] [--importance N]`) writes one, `list_journal` (or \
        `toyl journal`) reads them, `update_journal_entry` changes or deletes one. In toyl.json: \
        `journal: [{id, day, text, importance, createdAt, updatedAt}]`.

        ## Handing the owner a task from outside

        An assistant that can't run toyl (one the owner texts) can still hand over a task, read as quick add reads it: \
        put an event on the owner's Google Calendar titled `todo: buy milk fri #errand` (it comes in within minutes, the \
        event left as it is), or email the owner with the subject `todo: buy milk fri #errand` (from the owner's own \
        address, or one they've trusted with `toyl mail trust <address>`, once Gmail pulling is on).

        ## Pulling something in

        `pull_item` (or `toyl pull <words>`, or `/pull <words>` in quick add) finds the one thing the words describe and \
        adds it as a task: an assignment on Canvas (its due day and time, its course's list, its link), an event on \
        Google Calendar (the task follows the event if it moves), or an email. A word naming the place ("canvas", \
        "calendar", "email") looks only there. A plural kind ("meetings", "events", "assignments", "emails") or \
        "upcoming" pulls each one coming up (the next 30 days). With `list` (or `--list <name>`, or "~name" in the words), \
        it's what's about that list (its name on the event's label, calendar or words), put in that list: \
        `toyl pull calendar meetings --list treehacks`. One already in the list isn't added twice.

        ## Sublists inside sublists

        A list's sublists (projects) can go one deep inside another (`parent`), and a sublist can have a `color` that \
        faintly fills its tasks' circles. `update_project` (or `toyl project nest|color`) sets them; \
        `list_into_sublist` (or `toyl project fold <list> <into>`) makes a whole list a sublist of another.

        ## A task's color

        A task may have its own `color` ("#rrggbb") for its check circle; without one it takes its list's. Set it \
        with `update_task`'s or `add_task`'s `color` (null for its list's again), or `--color "#rrggbb"|none`.

        ## Email

        If the owner turned it on (settings › email, or `toyl mail`), toyl pulls **important** mail from Gmail and \
        Outlook into the inbox, every ten minutes while the app is open: a package to pick up (QTrak's notices and \
        the like), something due, something to sign, pay, submit or answer. Everything else stays in their inbox. \
        Such a task has `source: "email"` and `email: {account, id, from, subject, link}`; `is:email` finds them. \
        `pull_email` (or `toyl mail pull`) checks now; each message is judged once.

        ## Quick add (what `toyl add`, `add_task` with `text`, and new toyl.md lines understand)

        `essay draft fri 5pm #cs ~2h !` is "essay draft", due Friday at 5pm, in the list "#cs" names (a list whose \
        name starts with it, like "💻 cs 106b", otherwise a tag), taking two hours, pinned.
        - `?` first: an idea. `~list` or `~"two words"`: a list, made if needed. `#word`: list or tag.
        - Days: `today`, `tomorrow`, `fri`, `next fri`, `in 3 days`, `nov 30`, `2026-12-01`, `5pm`, `17:00`, `noon`, `3-4pm`.
          Shorthand too: `td`, `tmr`, `yd` (yesterday), `nw`, `nm`, `eod`, `eow`, `eom`, `wknd`, `nxt fri`, `in 3d`, `in 2w`.
          Or as a slash word: `/nextfri`, `/nextweek`, `/tomorrow`, `/dec5`, `/in3d`.
        - `by fri`, `next week`, `early dec`, `in a month or so`, `fri-ish`: due then.
        - `every day/weekday/week/other week/month/year`, `every fri`, `daily`, `weekly`.
        - `~30m`, `for 2h`, `1h30m`: duration. `!` or `/pin`: pinned. `/idea`: put off into ideas. ` // ` then notes.
        - `/timer`, `/timer 25m`, `/stopwatch`: start a timer on it as it's added (alone, with nothing to name a task: just a timer).
        - A slash word at the start makes something else instead of a task: `/list groceries`, `/project final essay #cs`
          (in the list named, else the inbox), `/group school`, `/filter #cs due:week`. Works in `toyl add` and add_task.

        ## Filters (`toyl ls <filter>`, `list_tasks` with `query`, saved filters)

        Words must all appear. Also: `#tag`, `-#tag`, `in:cs`, `due:today|tomorrow|week|month|overdue|soon|none|any|fri|2026-12-01`, \
        `before:dec 1`, `after:fri`, `is:open|done|all|pinned|someday|repeating|idea|late|slipped|stale|inbox|email|canvas`, \
        `has:notes|subtasks|tags|time|date|aim|timer|event|duration`, `-word`, `"a phrase"`.

        ## toyl.json, in brief

        `{ version: 3, toyl: 1, lists: [{id, name, color, columns: [{id, name}], group?, notes?, archived?, kind?}], \
        tasks: {id: {id, listId, columnId, title, notes, due, time, target?, subtasks: [{id, title, done}], done, doneAt, \
        createdAt, updatedAt, order, tags?, pinned?, color?, someday?, repeat?, duration?, spent?, event?, source?, email?, canvas?, project?}}, groups: [{id, name}], \
        filters: [{id, name, query}], timers: [{id, label, task?, kind, duration, endsAt?, pausedLeft?, startedAt, elapsed, \
        runningSince?}], timerLog: […], settings: {weekStart}, order, layout, collapsed }`. Moments (createdAt, doneAt…) are \
        milliseconds since 1970. Keep any field you don't know about.

        """
    }

    /// Writes AGENTS.md if it's missing or out of date.
    static func write() {
        let text = self.text()
        if (try? String(contentsOf: Paths.agents, encoding: .utf8)) == text { return }
        try? FileManager.default.createDirectory(at: Paths.home, withIntermediateDirectories: true)
        try? text.write(to: Paths.agents, atomically: true, encoding: .utf8)
    }
}
