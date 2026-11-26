# toyl changes for Oyl

Every change in toyl that matters to Oyl, numbered, oldest first: the file's format, the files in toyl's folder,
the `toyl` command's output, timers, ports. Each says what changed and what Oyl should do. Oyl keeps the number
it has taken in at `~/Oyl/.toyl-sync`; `docs/oyl-sync/pending.sh` prints the entries after it.

Headings are `## <number> · <date> · <what>`. Never renumber or rewrite an entry once it's written: add a new one.

## 1 · 2026-11-23 · the integration

Integrate toyl into Oyl as `docs/oyl-integration.md` describes. That document is up to date as of this entry
(toyl at commit 8baa73c): it already covers sublists, no aims, "in progress" sections, `event.follows`, email
tasks (`source: "email"`, `email`), toyl's timer lengths (10m, 30m, 1h, 6h, 24h; 30m by default), toyl's phone
page on port 47650, and `calendar.json` holding only the calendars shown in toyl.

When it's done, write `1` into `~/Oyl/.toyl-sync`.

## 2 · 2026-11-23 · tasks from Canvas, and no sections in toyl's window

- toyl can now bring assignments in from Canvas. Such a task has `source: "canvas"` and a new field,
  `canvas: {id, course, url}` (keep it, as every field). Its notes are the Canvas link. Where Oyl lists toyl's
  tasks it may mark these (a 🎓, or the course), but it doesn't have to.
- toyl's window no longer shows sections: a list is one list. They're still in the file (the "in progress" one
  included) and Oyl can treat them as it does now.
- toyl's quick entry from anywhere is ⌘⌥X now (it was ⌃⌥T). If Oyl ever mentions toyl's shortcut, use the new one.

When it's taken in, write `2` into `~/Oyl/.toyl-sync`.

## 3 · 2026-11-23 · projects inside lists

- A list can now hold projects: `projects: [{id, name, notes?}]` on the list entry, and a task's `project` is the
  id of one of its own list's projects. Keep both fields as you keep every field.
- When Oyl moves a task to another list, drop its `project` (it belonged to the old list), as toyl does.
- If Oyl shows toyl's tasks grouped, it may group a list's tasks by project, but it doesn't have to.

When it's taken in, write `3` into `~/Oyl/.toyl-sync`.

## 4 · 2026-11-23 · slash words that make something other than a task

- What's typed to add can now start with a slash word that makes something else: `/list groceries`,
  `/project final essay #cs` (in the list named, else the inbox), `/group school`, `/filter #cs due:week`, and
  `/timer 25m` or `/stopwatch` with nothing else on the line (just a timer, no task). `/timer 25m essay` is still a
  task with a timer on it.
- `toyl add "<text>"` does this too. For such a line, `toyl add --json` prints `{"made": "list" | "project" |
  "group" | "filter" | "timer", "id": ..., ...}` instead of a task. A slash word with nothing after it (`/list`)
  fails with a message, and `/event` fails pointing at `toyl cal add`.
- If Oyl passes what's typed in the notch to `toyl add` and reads the task back, check for `made` first. If Oyl
  parses quick add itself, it may offer the same words, or leave them be (then such a line becomes a task title).

When it's taken in, write `4` into `~/Oyl/.toyl-sync`.

## 5 · 2026-11-23 · fixes Oyl should know about (calendar links, Canvas, toyl.md, dates)

- A task's `event` link can now carry `agreed` (the task's `due|time|duration|title` when it and its event last
  agreed) and `seen` (the event's last-changed time then, in ms). toyl uses them to tell which side moved. Keep them
  as you keep every field; if Oyl changes a linked task's day or time, leave them alone (toyl sees the change).
- A Canvas task's `canvas` link can carry `due` (what Canvas last said, "2026-12-01 23:59"). toyl moves the task
  only when Canvas's date changes, so a task moved by hand (in toyl or Oyl) stays where it was put. Keep the field.
- toyl's folder has a new file, `.toyl.md.base`: the toyl.md toyl last wrote. When toyl.md is edited, only lines
  that differ from it are taken in, so a stale toyl.md can no longer undo what Oyl changed in toyl.json (a task
  Oyl checked off stays checked off). Oyl needn't do anything; don't delete the file.
- toyl.md no longer writes `by <aim>` on a task's line (toyl has no aims).
- The shared date reading (`IdeaQuick`, copied from Oyl) changed in two places; Oyl may want the same:
  - a count with no "in" before it isn't a day: "review 3 months of statements", "plan 2 weeks of meals" (it was
    read as due in 3 months / 2 weeks). "in 3 weeks", "within 2 weeks", "3 weeks or so" still are.
  - the month you're in means this month: "in nov" typed in November is now, not next November.
  `takeAim` has a sibling, `takeAimTimed`, that also returns a time said with the aim ("by fri 5pm").

When it's taken in, write `5` into `~/Oyl/.toyl-sync`.

## 6 · 2026-11-23 · quick add shorthand for days

- toyl's quick add (and so `toyl add "<text>"` and add_task) reads TickTick's shorthand for days, said in full before
  the shared date reading sees the line:
  - `td`, `tdy`, `eod` today · `tmro`, `2moro` tomorrow (`tmr`, `tmrw` were already read) · `yd`, `yday`, `yest`,
    `yesterday` yesterday (with a time: yesterday at that time)
  - `nw` next week · `nm` next month · `nxt` next (`nxt fri`, `nxt wk`) · `wknd` the weekend
  - `eow`, `eonw`, `eom`, `eonm` the end of this or next week or month
  - `in 3d`, `in 2w`, `in 3mo` (and `dy`, `wk`, `mth` spellings)
- The two-letter ones (`td`, `yd`, `nw`, `nm`) count only in lower case, so "TD Bank" or "NW corner" stays a title.
- This is in `Quick.swift` (toyl's own), not in `TodQuick` or `IdeaQuick`: the copies shared with Oyl are unchanged.
  If Oyl passes what's typed to `toyl add`, a line with `td` in lower case now gets a day. If Oyl reads quick add
  itself, it may want `Shorthand` (a small table of words and what they mean, plus yesterday).
- Nothing changed in toyl.json, toyl.md or any field.

When it's taken in, write `6` into `~/Oyl/.toyl-sync`.

## 7 · 2026-11-23 · days as slash words in quick add

- toyl's quick add (so `toyl add "<text>"` and add_task too) reads a day said as a slash word: `/nextfri`,
  `/nextweek`, `/nextmonth`, `/tomorrow`, `/tmr`, `/fri`, `/weekend`, `/endofweek`, `/endofmonth`, `/dec5`,
  `/in3d`, `/fri5pm`. Its words are put apart and read as usual; a slash word that isn't a day (`/etc/hosts`)
  stays in the title as typed. A line starting with one is still a task (`/nextfri essay`), not a slash command.
- In toyl's window, typing `/` shows a menu of slash words, days among them with the date each means.
- Nothing changed in toyl.json, toyl.md, any field, or the code shared with Oyl.

When it's taken in, write `7` into `~/Oyl/.toyl-sync`.

## 8 · 2026-11-24 · a task's own color

- A task may have `color`: `"#rrggbb"`, the color of its check circle, chosen in the description (its list's color
  in three shades, or another from the list palette). Without it, the circle takes its list's color (the inbox and
  ideas stay gray). Taking it away removes the field.
- Duplicating a task copies its color.
- A list's emoji can now be picked from a menu (right-click › emoji), but it's still kept where it always was: at
  the start of the list's `name`. Nothing about names changed.
- What Oyl should do: keep `color` on tasks it writes back (as with any field it doesn't know). Showing it is
  optional: if Oyl draws check circles, it can tint the ring with `color`, else the list's color.

When it's taken in, write `8` into `~/Oyl/.toyl-sync`.

## 9 · 2026-11-24 · class tasks from the calendar

- `toyl cal pull [--days 21] [--dry-run]` (and "pull class tasks from the calendar" in toyl's menu bar) reads the
  Google Calendar events that name a course list by its code, asks the `claude` command line what needs doing in
  them, and adds those as tasks in each course's list, with `source: "calendar"` (a new value of an existing field).
- A task of the same title already in that list isn't added again, nor one pulled before (even if deleted since).
- A new file in the folder, `classes.json`: `{lastPull, seen[]}`, when the pull last ran and what it brought in.
  toyl's alone; Oyl can ignore it. Once pulled by hand, the app pulls again by itself a week after the last time.
- `update_task` (MCP) takes `color` and `toyl edit` takes `--color "#rrggbb"|none`; MCP has `pull_class_tasks`.
- What Oyl should do: nothing required. A `source` it doesn't know should be shown like any other task.

When it's taken in, write `9` into `~/Oyl/.toyl-sync`.

## 10 · 2026-11-24 · a task watches where its work is

- A task may have `watch: {link, kind, since, seen?, title?, state?, count?, changed?}`: one link it watches, so
  its row can say how the work is going and a click goes there.
  - `link`: an https address, or a path on the Mac.
  - `kind`: `pr`, `issue` or `repo` (GitHub), `doc` (a Google Doc, sheet, slides or Drive file), `file`, `folder`,
    or `page` (any other link: nothing is looked at).
  - `since`: when watching began (ms). `seen`: when the owner last opened it from toyl (ms).
  - What toyl last saw there: `title` (lower case), `state` (`open`, `draft`, `merged`, `closed`), `count` (commits
    since `since`, for a repository or a folder under git), `changed` (the last change there, ms).
- While toyl's window is open it looks every few minutes (files and folders every two, GitHub and Google every
  five) and writes the task only when what it saw changed, without touching `updatedAt`. GitHub goes through the
  owner's `gh` command line; docs through toyl's Google sign-in, which now also asks to see Drive files' details
  (`drive.metadata.readonly`) the next time it's connected.
- Nothing is checked off by itself: a merged pull request only shows as merged.
- Duplicating a task leaves its watch behind; the next of a repeating task doesn't carry it.
- New: `toyl watch <task> <link|path>`, `toyl watch [task] [--check]`, `toyl watch <task> --stop`; MCP `watch_task`
  and `check_watches`; the filter `has:watch`. `toyl show`/`ls` lines end with `watching: <status>`, and task JSON
  has `watching: {link, kind, since, status, title?, state?, commits?, changed?, seen?, news?}`.
- What Oyl should do: keep `watch` on tasks it writes back (as with any field it doesn't know). Showing it is
  optional: a short status ("pr merged", "3 commits", "edited 2h ago") and a click that opens `link`.

When it's taken in, write `10` into `~/Oyl/.toyl-sync`.

## 11 · 2026-11-24 · task watching taken out again; kanban in toyl's window

- **Watching is gone.** The owner changed their mind about entry 10, so take out whatever Oyl did for it:
  - toyl no longer writes, reads or shows `watch` on a task. One already in a file is left alone, as any field
    toyl doesn't know (keep it the same way).
  - `toyl watch`, MCP `watch_task` and `check_watches`, and the filter `has:watch` are gone. `toyl show`/`ls`
    lines no longer end with `watching: …`, and task JSON has no `watching`.
  - toyl's Google sign-in no longer asks for Drive (`drive.metadata.readonly`).
- **Kanban.** toyl's window can show a place as a board, its headings side by side as columns. It's a window
  setting only: nothing in toyl.json, its files or the `toyl` command changed for it. A list's columns are its
  projects (sublists), not its sections, so Oyl's sections mean what they did.
- **Small changes Oyl may see in the file:**
  - A task moved into another list (dragged, or dropped on a heading) leaves its `project`, as `updateTask`
    already did. If Oyl moves tasks between lists, do the same.
  - A duplicate leaves behind `repeated` and `repeatOf`, so the copy repeats on its own. Its subtasks get ids
    made from its own (`<id>-0`, `<id>-1`…).
  - `classes.json` gains `lastTry` (toyl's alone; ignore it).
  - The next of a repeating task keeps its `project` now (and `color`, as before), and its subtasks get ids made
    from its own.
  - New ids are made from their owner's, not at random, where toyl makes several at once: a new list's sections
    are `<listId>-s0`, `<listId>-s1`…; a new task's subtasks `<taskId>-0`, `<taskId>-1`…. They're still just ids:
    don't read anything into their shape.
  - A Canvas task toyl once moved out of the inbox into its course's list isn't moved again (moved back by
    hand, it stays). `canvas.json` gains `sortedOut` (toyl's alone).
- **The command:**
  - `toyl watch …` says "watching was taken out of toyl" and fails (it no longer adds a task, or opens the app
    when run by the app's own path).
  - `toyl edit --color` and `toyl add --color` with something that isn't `#rrggbb` (or `none`) are errors, not a
    silent clearing. MCP `add_task` takes `color` too.
  - Task JSON (`toyl show --json`, `ls --json`, MCP) has `color` when a task has one.
  - A filter word toyl doesn't know (`has:watch`, `is:whatever`) now matches nothing, where it used to match
    everything.
  - `toyl cal pull --days 7` reads its number (it was always 21), reads the calendars shown in toyl's window (not
    every one shown in Google), and only lists whose names have a course code (not "trip 2026" or "week 1").
  - New: `toyl duplicate <task>` and MCP `duplicate_task` (a copy just under it, as the window's duplicate).
  - `toyl canvas pull --json` has `sorted`, MCP `pull_canvas` has `sorted_into_lists`: tasks moved out of the
    inbox into their course's list.
- What Oyl should do:
  - Drop its watch status and link (if it showed them), and keep any `watch` field it finds.
  - When Oyl makes the next of a repeating toyl task, carry `color` and `project` along with the tags, length and
    pin, as toyl does, so the two apps agree.

When it's taken in, write `11` into `~/Oyl/.toyl-sync`.

## 12 · 2026-11-25 · the journal, sublists inside sublists and their colors, lists folded into lists, /pull

- **The journal**: toyl.json may have `journal: [{id, day, text, importance, createdAt, updatedAt}]` at the top: a few
  words for a day (`day` "yyyy-mm-dd"), `importance` 0 to 3 (0 the usual), moments in ms. Keep it as any key you
  don't know. New: `toyl journal [--day D] [--importance N]`, `toyl journal add <words> [--day D] [--importance 0-3]`,
  `toyl journal edit|rm <id>`; MCP `add_journal_entry`, `list_journal`, `update_journal_entry`. A new place in the
  window, "journal" (place key `journal`).
- **Sublists inside sublists**: a list's `projects` entries may have `parent` (another project's id in the same
  list; only one deep) and `color` ("#rrggbb", a faint fill in its tasks' circles; one with a parent shows its
  parent's). Deleting a project brings those inside it out to where it was. New: `toyl project nest <list> <name>
  --under <sublist|none>`, `toyl project color <list> <name> --color #hex|none`; MCP `update_project`; `toyl
  projects --json` has `parent` and `color`.
- **A list folded into another** (dragged onto it in the window; `toyl project fold <list> <into> [--under
  <sublist>]`; MCP `list_into_sublist`): a new project in the other list named like the list, in its color; the
  list's own projects inside it; every task of the list moved over (`listId`, its first section, `project`); the
  list itself removed (as `delete list`, its id gone from `order`).
- **Checking off in toyl** now ticks a task's subtasks too and moves it out of an "in progress" section (to its
  list's first other section).
- **A day set by hand on a task that follows an event** (`event.follows: true`) now drops `event` from it, in the
  window and with `toyl edit --due`, so the event no longer takes the day back.
- **/pull** (in quick add, the + lines, quick entry and the phone's add; `toyl pull <words> [--dry-run]`; MCP
  `pull_item`): finds an assignment on Canvas, an event on Google Calendar or an email and adds it as an ordinary
  task: `source` "canvas" (with `canvas: {id, course, url, due}`), "calendar" or "email" (with `email`), its link in
  `notes`. Nothing new in the format.
- What Oyl should do:
  - Keep `journal`, and a project's `parent` and `color`, when it writes the file back (as any field it doesn't know).
  - If Oyl shows a list's projects, it may show one with a `parent` under its parent, and may tint its tasks' circles
    faintly with the project's (or its parent's) `color`. Optional.
  - If Oyl checks tasks off itself, it may tick their subtasks and leave "in progress" the same way. Optional.

When it's taken in, write `12` into `~/Oyl/.toyl-sync`.

## 13 · 2026-11-25 · /pull for a list, many at once; ⌫ no longer deletes

- **/pull** now reads a kind of thing ("meetings", "events", "assignments", "emails") and a plural or "upcoming"
  pulls each one coming up (the next 30 days; a repeating event's next time only). Typed in a list (or with
  "~list" in the words, `toyl pull <words> --list <list>`, MCP `pull_item`'s `list`), it pulls what's about that
  list (its name on the event's label, its calendar or its words) into that list. A pulled event's task carries
  `event: {id, calendar, follows: true}`, the same link a task gets when an event is dragged onto it, so it follows
  the event's day, time and length.
- **`toyl pull` output**: one line per thing ("pulled: …", "already here: …", "would pull: …"). `--json` is now
  `{found: [{from, found, link?}], said, tasks: [task…]}` (it was `{from, found, link?, said, task?}`). MCP
  `pull_item` answers the same way.
- **The window's ⌫** no longer deletes the selected task (⌘⌫ from the menu bar still does). Nothing in the file.
- What Oyl should do:
  - If Oyl reads `toyl pull --json`, read `found` as a list and `tasks` as a list. Otherwise nothing.

When it's taken in, write `13` into `~/Oyl/.toyl-sync`.

## 14 · 2026-11-26 · timers run till the deadline; no time spent shown; postpone

- **A countdown on a task with no length said** (`toyl timer start <task>`, `/timer` in `toyl add` or quick add,
  MCP `start_timer` without `minutes`, the window's swipe with Return alone) now runs till the task's deadline:
  its `due` + `time`, else the end of its `due` day, when that's between a minute and a week away. Otherwise it's
  as before: the task's `duration`, else 25 minutes (30 in the window). A length said in the same line
  (`~30m /timer`) still wins. Nothing new in the format: it's an ordinary countdown whose `duration` is the time
  till the deadline.
- **The window no longer shows time spent** on a task (the timer piece under a title, "timed" in the description).
  `spent` and `timerLog` are still written as before.
- **Postpone**: a late task in the window can be put off in a click. It sets `due` to today, or tomorrow once its
  `time` today has gone by, and keeps `time`. Nothing new in the format.
- What Oyl should do:
  - If Oyl starts countdowns on toyl's tasks itself, it may default to the same: till the task's deadline when it's
    within a week. Optional.
  - If Oyl shows time spent on toyl's tasks, it may stop, to match. Optional.

When it's taken in, write `14` into `~/Oyl/.toyl-sync`.

## 15 · 2026-11-26 · more backups in the folder; restore; toyl reopens itself after a freeze

- **Backups**: besides `toyl.backup.json` (unchanged) and a copy a day in `backups/` (now kept for 7 days, was 14),
  the first save of each hour now keeps a copy in `backups/hours/toyl-YYYY-MM-DD-HH.json` (the last 6 kept).
  Restoring writes the list as it was just before to `backups/before-restore.json`.
- **Restore**: `toyl backups` lists the copies (`--json`: `{backups: [{n, name, when, said, path, toDo}]}`), and
  `toyl restore <n|name>` puts the whole list back as it was in one (an ordinary save, under the folder lock). MCP:
  `list_backups`, `restore_backup`.
- **A frozen window reopens itself**: if the app's main thread doesn't answer for 15 seconds, toyl writes what it
  was stuck on to `~/Library/Logs/toyl/freeze-….txt`, lets the save in hand finish, quits, and opens again (twice in
  ten minutes at most). Its process id changes then, as after any relaunch.
- **Timers**: a countdown started with no length (so it runs till its task's deadline, entry 14) now carries
  `untilDue: true`. While the app's open, its `endsAt` (and `duration`, by as much) moves when the task's `due` or
  `time` changes, so it still ends at the deadline. `toyl timer start <task> 5pm` and MCP `start_timer` with
  `until` run till a time. `toyl timers` says long ones as "2d 4h left".
- What Oyl should do:
  - Leave `backups/hours/` and `backups/before-restore.json` alone, as it does `backups/`.
  - Keep `untilDue` on a timer it rewrites (as it keeps any field it doesn't know), and read `endsAt` afresh when
    the file changes (it may move). Nothing else.

When it's taken in, write `15` into `~/Oyl/.toyl-sync`.
