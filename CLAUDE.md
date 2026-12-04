# toyl

A personal to-do app for the Mac ("things off your list") that works with Oyl, the owner's notch
app at ~/Oyl. One Swift program, three ways in: the app (AppKit + SwiftUI), the `toyl` command
line, and an MCP server (`toyl mcp`).

## Build and check (never on screen)

```bash
./build.sh               # build, install to ~/Applications/toyl.app, link ~/.local/bin/toyl; build/toyl.app is removed
                         # a running toyl is reopened as it was: window open (behind your work, no focus taken), in front only if it was
./build.sh --no-install  # just build/toyl.app (don't leave it around: it shows up as a second toyl)
TOYL_HOME=/tmp/t toyl add "essay fri 5pm #cs"            # a scratch list
TOYL_HOME=/tmp/t toyl __snapshot today /tmp/today.png   # the window, drawn offscreen
TOYL_HOME=/tmp/t toyl __snapshot today /tmp/d.png detail:<id>   # one task's description alone
TOYL_HOME=/tmp/t toyl __snapshot list:<id> /tmp/b.png kanban done details   # as a board, done ones shown, the description open
TOYL_HOME=/tmp/t toyl __snapshot journal /tmp/j.png month                  # the journal (as a month)
TOYL_HOME=/tmp/t toyl __snapshot today /tmp/p.png picker:<id>              # the day picker alone
TOYL_HOME=/tmp/t toyl __snapshot inbox /tmp/r.png ringing                  # a timer that's just run out
TOYL_HOME=/tmp/t toyl __keys                            # keys pressed in the window offscreen, each checked
TOYL_HOME=/tmp/t toyl __hang                            # the freeze watch tried on itself (never quits or opens anything)
```

- **Never open, relaunch or activate the app while working on it.** That includes `open`,
  `toyl://` links, `osascript … activate`, and launching the binary directly. The owner doesn't
  want their desktop pulled around. Check the look with `__snapshot` (needs `TOYL_HOME`: no
  window, no Dock icon) and logic with the command line.
- Test Google Calendar against a local mock: point `TOYL_GOOGLE_AUTH`, `TOYL_GOOGLE_TOKEN` and
  `TOYL_GOOGLE_API` at it (and `TOYL_GMAIL_API`, `TOYL_MS_AUTH`, `TOYL_GRAPH_API` for email).
  `__snapshot <place> <file> calendar` draws the window with the calendar panel. Use `toyl google connect --no-browser` and fetch the printed loopback
  redirect yourself. With `TOYL_HOME` set, secrets live in that folder, not toyl-private.
- Build with the command line tools' `swiftc` only. No Xcode project, no packages.
- With `TOYL_HOME`, the window's settings (panels, widths, sorts, views, folds) are a scratch set (`Paths.defaults`,
  `local.toyl.scratch.<hash of the folder>`, emptied as each run starts and taken away when it ends), so `__keys` and `__snapshot` never change how the real window opens. Always
  use `Paths.defaults`, never `UserDefaults.standard`.

## How it's built

- `Sources/Core`: shared by everything.
  - `Doc` is toyl.json as a plain dictionary, so unknown fields survive. It has typed reads
    (`Models`) and every change.
  - `Disk` saves under a `flock` on the folder (the lock Oyl takes too), read-modify-write on the
    latest file, replaced whole, with backups.
  - `Mirror` writes toyl.md and takes edits made in it back in.
  - `Quick` is quick add, built on `TodQuick`, `IdeaQuick` and `TodRepeat`, which are copied
    unchanged from Oyl so dates mean the same in both apps.
  - `Views` holds the smart places, the `Query` filters, auto sort and grouping.
  - `Classifier` is autosort.
  - `Google` handles OAuth (a loopback listener on 127.0.0.1, with PKCE) and the Calendar API
    (labels via `eventLabelVersion=1`). `Secrets` keeps its keys in `~/Library/Application Support/toyl-private/`
    (files only the owner can read). **Never the keychain**: it prompted after every rebuild, and the owner asked for it to stop.
  - `Mail` pulls important email: Gmail (Google's sign-in plus `gmail.readonly`) and Outlook (Microsoft Graph,
    the owner's own Entra app, PKCE, no secret), judged by `MailRules`. `mail.json` holds which inboxes and what's
    been judged; the sign-ins are in toyl-private.
  - `CalendarRules` holds the owner's calendar rules: style, sub-calendars and labels, and the
    planner that asks rather than guesses. `AgentDocs` and `CalendarGuide` write AGENTS.md and
    CALENDAR.md.
- `Sources/CLI`: `CLI` (the command, including `google` and `cal`), `MCP` (stdio JSON-RPC with
  tools, resources and prompts), and `Actions` (the changes both make).
- `Sources/App`:
  - `Store`: the window's copy of the list. A change shows at once, then is made again on the
    latest file. It watches the folder and handles undo.
  - `AppModel`: UI state and actions.
  - `TimerEngine`, whose wall-clock alarm is copied from Oyl.
  - `MailBridge`: pulls email every ten minutes into the inbox. `CanvasBridge`: Canvas every half hour.
  - `PhoneLink`, `PhonePage`, `PhoneServer` (Oyl's, copied): toyl on the iPhone, a home-screen page served on the
    Wi-Fi or tailnet, for adding tasks and timers, then the lists. No calendar on the phone. Paired phones only. `toyl __phone <seconds> [picture.png]`
    (with `TOYL_HOME`) serves it on localhost:47659 with the code 123456 and draws it at iPhone size.
  - `CalendarBridge`: Google Calendar in the window. It reads events, keeps linked tasks in step
    both ways, and imports "todo:" events.
  - `Integrations` (agent links, the hot key, Apple's on-device model), `AppDelegate` (menus,
    windows, `toyl://` links) and `Picture` (`__snapshot`).
- `Sources/UI`: the views. `Theme` holds the colors, the face, `PlainField` and `Keys`.
- **Changes are closures on `Doc`**, made twice (on screen, then on the file). Anything random,
  such as a new id or the next repeat's id, is made outside the closure.
- **`@Local`, not `@State`.** In the macOS 26 SDK `@State` is a macro whose plugin only ships with
  Xcode.

## Data (`~/Library/Application Support/toyl/toyl.json`)

It's the v3 format Oyl's to-do store reads, grown:
- `toyl: 1` at the top.
- Lists: `{id, name, color, columns[], group?, notes?, archived?}`. The columns are sections.
  `inbox` is the inbox and `dump` is ideas.
- Tasks: `{listId, columnId, title, notes, due, time, target?, subtasks, done, doneAt, createdAt,
  updatedAt, order, tags?, pinned?, someday?, repeat?, duration?, spent?, event?: {id, calendar, follows?, agreed?,
  seen?}, canvas?: {id, course, url, due?}}`. `agreed`/`seen` say where a task and its event last agreed (so a sync
  knows which side moved); `canvas.due` is Canvas's own last date (a task moved by hand stays moved).
- `.toyl.md.base` (beside toyl.md) is the toyl.md last written: only lines that differ from it are taken in.
- Also `groups`, `filters`, `timers` (UUID ids; Oyl may mark a timer `oyl: true` when it shows
  it), and `timerLog`.
- Keep every field you don't know. Never break an existing file.
- **Backups** (`Backups`, written by `Disk` as it saves): `toyl.backup.json` (at most ten minutes old), `backups/hours/`
  (an hour's first save, the last 6), `backups/` (a day's, the last 7), `backups/before-restore.json`. Restored from
  file › restore a backup (one undo step), `toyl backups` / `toyl restore <n|name>`, MCP `list_backups` / `restore_backup`.

## Design rules (keep them)

- **Lower case** for every word toyl says: menus, headings, buttons, dates. What the owner typed is
  shown as typed.
- **Times New Roman** everywhere. **Italics hardly ever**: secondary things are gray, not slanted.
- **Colors**: near-white paper (#fbfbfa), a warmer gray sidebar (#f4f4f2), ink (#1d1d1c), a
  gray-gold accent (#978d79) for done, today and timers, and a muted red (#a85a50) for late.
  Nothing yellow. Lists show their emoji, their symbol in their color, or a dot.
- **Any color** (`AnyColor`, `AnyColorButton`): every color chooser (list, sublist, task) ends with a palette icon,
  each color menu with "other…", opening the Mac's color panel; a pick is one undo step (sent on letting go).
- **Quiet, like Notes**: plain word buttons and hairline rules. Always light.
- **Icons and a few words**, never paragraphs: every description in the app is an SF Symbol and a short phrase.
- **Quick, small animations** (0.2–0.4s): a check pops and fades out, new rows slide in, counts roll.
  Use the springs in Theme.swift (`.flow` for things going into place, `.glide` for small things, `.pop` for a check),
  never a new curve; hovers glide with `.hover($hovering)`. Never `.smooth`: unbouncy springs settle so slowly a
  field put away still takes the next click (`__keys` catches it).
- **Places**: all (`anytime` inside; first, and where the window opens), inbox, chronological (`today` in the file, the
  command line and agents; the sidebar, its title and the view menu say chronological), in progress (`inProgress`:
  tasks in an "in progress" section, timers going first; a timer alone doesn't put a task there), ideas (loose ideas and
  anything put off: `someday` in the file), journal, timers, done (`logbook`: what's been checked off, by the day it was done,
  newest first). No upcoming place in the window: **today is chronological** (`AppModel.groups`): late, today, then
  everything dated after it, the coming week a day at a time (each day's events by it), then month by month; nothing
  undated. The command line and agents' today is still today alone. **No line of description under a place's title.**
- **Panels** (`Panel`, `AppModel.panelOrder`): to-dos, details, calendar by default, dragged into any order by
  the grip at each one's top. The sidebar stays at the left edge. The line beside a panel resizes the one on the
  far side of it from the to-dos, so the calendar's edge always resizes the calendar.
- **Panels show and hide**, the page (to-dos) too (`showTasks`); the owner calls them page, description and
  calendar. With the page hidden, the calendar (else the description) takes the spare width (`fillingPanel`).
- Quick entry from anywhere is ⌘⌥X. The calendar has no shortcut of its own; ⌘= and ⌘- (and a pinch) zoom its
  hours (`calendarZoom`) about the pointer or the pinch.
- **Swipes rubber-band** (`AppModel.rubber`): free for 200 points, then harder, never past 360. Soft (110):
  right, in progress; left, a timer (or stop the one going). Hard (240): right, in progress and a timer; left,
  delete. A timer from a swipe asks its length first (`TimerChooser`, `AppModel.timerChooser`: till the task's
  deadline first when it has one within the week, then 10m to 24h in a click, a length or a time typed ("45", "5pm":
  `Ops.timerMinutes`), a stopwatch; Return alone the first). Rows have no timer button: the soft left swipe is it.
- **The keys are the window's** (`AppModel.watchKeys`, a key watcher, not SwiftUI focus): whenever nothing's being
  typed, Return starts a new task (the caret in quick add; quick entry with the page hidden), a typed letter starts
  one, ↑ ↓ move (← → from column to column on a board), space shows the description, Escape lets go. ⌫ does nothing there (deleting is ⌘⌫, right-click › delete, or a hard left swipe). A click on a task (or ⌘E) edits its title,
  the caret where the click was (`AppModel.editingAt`, `PlainField(caretAt:)`); ⌘/⇧-click only selects. Return
  never edits. Fields take the caret themselves (`PlainField` `autofocus`, `name`, `focus`) and let go with
  `Keys.letGo()` only when closed by a key, never on a click elsewhere. A title being typed is kept however it
  ends, except Escape. `toyl __keys` (with `TOYL_HOME`) presses keys in the window off screen and checks each.
- **Slash words make other things** (`Quick.Command`, `AppModel.perform`): `/list`, `/project`, `/group`, `/filter`,
  `/event`, and `/timer` with no task named, at the start of quick add (the + lines, quick entry, the phone, `toyl add`,
  add_task too). What it'll make shows under the field first. Typing `/` opens a menu of the words (`SlashMenu`,
  `SlashPick`, `Quick.slashMenu`): line words at the start, then days; after other words, days first, then task
  words (/timer, /stopwatch, /pin, /idea). Days (`Quick.dayWords`, shown with their date) are read by
  `Quick.slashDays`: any `/word` whose words, put apart ("nextfri" → "next fri", "dec5" → "dec 5"), read as a day
  is that day; anything else stays as typed (`/etc/hosts`). 8 rows at most, scrolling with the pick; ↑ ↓ pick, Return/Tab/click take, Escape puts it away until the text changes. Over the list it floats
  in a child window (`Floating`), since the list's AppKit scroll view takes clicks ahead of anything SwiftUI draws
  on it; that window never takes the keys. Named: made at once; alone: made ready to name. The phone does lists, projects, groups and timers only.
- **Nothing redraws the whole window on a timer.** Countdowns tick in their own `TimelineView`s; what goes by the
  day (today, late, the now line) reads `AppModel.clock` (each minute, at midnight, on wake), never the timers' tick.
  AppModel doesn't forward the timer engine's changes (only `ringing`). A swipe lives in `Swiping`, watched by rows.
  `groups`, sidebar counts and autosort's guesses are kept per `Store.version` (and minute): don't recompute them
  in a view. A row's notes check is `NoteLinks.hasWords` (kept per text).
- **Everything reorders by dragging** (`Reorder.swift`: `toylDrag` says what's being dragged, `columnDrop` shows a
  line above or below by the pointer's half, or lights the row to drop into; once the mouse is let go, however the
  drag ended, `DropLine.end` tells every target to forget, and no line is taken with the mouse up). Payloads are `Drag` strings
  (`toyl:`, `toyl-list:`, `toyl-group:`, `toyl-filter:`, `toyl-place:`, `toyl-project:`, `toyl-sub:`…). Tasks:
  `AppModel.reorder`, which freezes what's shown into hand order and switches the place to "by hand" the first time;
  where lists mix (today, tags) a task keeps its list. One undo step per drag. The fixed places' order is
  `placeOrder` (⌘1–7 follow). Tags and timers aren't reordered (tags have no order of their own).
- **Double-click any name to change it** (lists, projects, groups, filters, tags, sublist items, timers, titles,
  the page title). Rows whose first click already does something use `DoubleClick.second`, so it stays instant.
  The field goes over the words with `changedInPlace` (Theme.swift): the words stay, unseen, holding their room,
  and the field sits on their baseline, so nothing moves or changes height. Never swap a `Text` for a field, and
  never give an in-place field a height of its own. `__keys` checks this pixel by pixel.
- **A heading's line adds a task** (`GroupHeading`): a click anywhere on it opens the + line under it. A click on
  the name folds its tasks away or back (`AppModel.folded`, kept across launches, a › when shut, and a click on the ›
  opens it too); a double-click on the name renames it (a single click there waits a moment to be sure). No + button
  on the right. Folded, a heading hides the headings under it too (`TaskGroup.parent`, `AppModel.isTucked`/`isShut`):
  a list's sublists in all, a sublist's own.
- **A note pasted in** (quick add, a + line, quick entry: `PlainField(onLines:)`, `Quick.note`, `AppModel.add(_ note:)`):
  each line a task, its bullet or box taken off (`*`, `-`, `•`, `1.`, `[ ]`), read as quick add reads it, in one undo
  step. A first line that isn't a bullet over ones that are (or "# …", or ending in ":") says where (`Quick.noteHome`):
  a list's name then a sublist's ("treehacks mirror", the sublist made if it isn't there), a sublist's name alone (the
  list you're in first), else a new sublist by that name. One line pasted (with a line break) stays in the field.
- **Quick add shorthand** (`Shorthand` in Quick.swift): `td`, `tmr`, `yd`, `nw`, `nm`, `eod`, `eow`, `eom`, `wknd`,
  `nxt`, `in 3d/2w/3mo`, said in full before tod's reading (yesterday is toyl's own). Two-letter ones only in lower
  case. `Quick.marks` finds the words read (the line minus the title, word by word) and `PlainField(marks:)`
  shades them as they're typed (quick add, the + lines, quick entry).
- **Full screen survives a quit** (`AppDelegate.reopenFullScreen`): `window.fullScreen`, `window.display` and
  `window.normalFrame` are kept; it goes back at once on another display (handing the keys back), else when toyl
  is next made active. Never toggle full screen while testing.
- **The gray line under a title** (`MetaLine`): its pieces wrap (a "·" never starts or ends a line: `FlowSeparator`), and a click on the day (the month picker), the
  repeat, the sublist or the list opens a small chooser for that one thing. A title being changed wraps too: the
  words held under its field are what's typed (`TitleDraft`, `RowTitle`), so the row grows with it. Never swap the
  row's title view for another (an `if` there loses the field).
- **A click on blank space adds there** (`AppModel.clickedBlank`, `.blank`): in a sublist's outline or run, a list's
  fill, a day, or a board column under its tasks (all the way down), the + line opens under that heading; on a list's
  (or the inbox's) page below its tasks, the caret goes to quick add. With something selected, typed in or being
  added, the first click only lets go. Blank space is an AppKit view behind the rows (`BlankCatcher`, which takes the
  first mouse): in the list's scroll view a SwiftUI tap on a shape or a container never fires.
- **A row's sublist "add" line is hidden** until asked for (right-click › add subtask, or a triple-click on the task,
  caught by `AppModel`'s click watcher since the title field takes the second and third clicks).
- **A task's right-click menu has three things**: add subtask, duplicate (`AppModel.duplicate`, `Doc.duplicateTask`:
  a copy just under it, without its links or time spent), delete. Don't add more there: the rest lives in the menu
  bar, the description and swipes.
- **Swipes work while a title's being typed** (`AppModel.swiped` doesn't check `editing`).
- **Slash words in a title being changed** (`Quick.edit`, `AppModel.retitle`, in the row and the description): a
  day, /pin, /idea, /timer do that and come out of the title; nothing else in a title is read. The menu there
  (`SlashPick(editing: true)`) offers days and task words only.
- **Plain words** in what toyl says: no "puts it back"-style phrasing ("deleted", "restored").
- **The last action** (`banner`) shows at the top right under the title and fades after a few seconds. A delete's
  has an "undo" (`saidDeleted`, `undoFromBanner`): it puts those tasks back as they were (a step of its own), whatever
  ⌘Z would take back by then.
- **Autosort everything** (`Actions.sortInbox`, the 🪄 icon in all's and the inbox's header, ⌥⌘A, `toyl autosort --all`): a named
  list, then the classifier (sure, with real word overlap), then Apple's model, which must also say YES to "same
  kind of thing". Never a loose guess: what fits nowhere stays in the inbox.
- **No timers bar at the window's foot.** A running timer shows on its task and in timers; one that's gone off
  is said at the top (`RingingBar`): check it off, 5 more minutes, or as long as is typed ("20", "1h", "5pm":
  `Ops.timerMinutes`), ok. The notification has "more time…" (typed in it), the phone "more…". A scratch list's
  timers ring silently.
- **Projects** live in a list (`list.projects: [{id, name}]`, `task.project`): big headings in a list's view
  (group by project, the default for lists), tasks in none first. **The window calls them sublists** ("new sublist",
  `/sublist`, `/project` still works); a task's own sub-items are its **subtasks** there. The file, the command line
  and agents still say project. Moving a task to another list takes it out of its project. **No folder icon** on a
  sublist anywhere (its heading, the gray line under a title).
- **Calendar**: day, week and month (`CalendarMode`); the today button always shows; events stay clearly
  colored (past ones barely faded). Dragging an event onto a task ties them one way (`event.follows`): the
  task takes the event's day, time, length and list, and toyl never writes to that event. Events are tinted blocks;
  a timed task is never a block (`TaskBlock`): a line at its hour, its circle in its color, its title and time, and
  a faint thread down from the circle for its length. It takes only its line's room when sharing the width.
- **Swipes** (Mail's way): right moves a task into its list's "in progress" section, left deletes it.
- **Links** show as cards in the details only, never on rows.
- **No sections in the window**: a list is one list (no "group by section", no "add a section"). Sections still
  exist in the file; "in progress" (swipe right) is one, shown as a ◐ on the task.
- **The journal** (`JournalPage`, `journal` in toyl.json: `{id, day, text, importance, createdAt, updatedAt}`): a
  few words for a day, each a small strip of paper (`Strip`: a shade whiter than the page, a hairline, a breath of
  shadow) in the collection, the latest first, by day. Written at the top (Return files it; the day chip picks
  another day; three marks for how much it matters, 0 by default to 3, a click goes up one). A double-click changes a
  strip's words; right-click: another day, how much it matters, delete. The header's grid icon shows a month
  (`JournalMonth`: a mark for each strip, gold for what matters); a day there shows its strips alone.
  `toyl journal`, MCP `add_journal_entry`, `list_journal`, `update_journal_entry`.
- **Choosers in slash words** (`Quick.pickerWords`, `SlashPick.panel`, `SlashChooser`): /due (a month), /repeat,
  /move (a list), /tag. In quick add and the + lines the choice goes into the words as quick add reads them
  (`SlashChoice.words`: "/feb3", "every week", "~list", "#tag"); in a title being changed it goes on the task at
  once (`AppModel.choose`) and the word comes out. A chooser's word left unchosen never stays in a title.
- **/pull** (`Lookup`, `Quick.Command.pull`, `AppModel.pull`, `toyl pull`, MCP `pull_item`): the one thing the
  words describe, found on Canvas (its due day and time, its course's list, its link, a `canvas` link so pulls don't
  repeat it), Google Calendar (its day, time, length, link) or Gmail (its subject, a day it names, its link). A word
  naming the place ("canvas", "calendar", "email") looks only there. It must fit most of the words; one already
  here is shown, not added again. Typed in a list (or with "~list", `--list`, MCP `list`), it's what's about that
  list (`Lookup.about`: its name in the event's label, calendar or words; a course's assignments), put there. A kind
  word (`Lookup.kinds`: "meeting(s)" means timed events with guests, a call or a meeting's name; "events",
  "assignments", "emails") picks where and what; a plural or "upcoming" pulls each one in the next 30 days, a
  repeating event's next time only, in one undo step. Events pulled are followed (`event.follows`). A pull reads
  every calendar in your Google list, not only those shown in toyl.
- **A double-click on a task** with the calendar open shows the day it's due there (`clickWatch`: the first click
  began changing its title, the second is caught); without the calendar, the title's typed in as usual. A title
  already open when the clicks began keeps them (`editingBeforeClicks`): the double-click selects a word.
- **Right-click while a title's typed in** gives the same three things as the row (`PlainField(menu:)`,
  `InkField.textView(_:menu:for:at:)`, `AppModel.taskMenuItems`), not the text's own menu.
- **A title's written only if it was typed in** (`TitleEditor.touched`, `TaskDetail.titleTouched`): one changed in
  the row isn't put back by old words still held in the description, or the other way round.
- **A day set by hand** (a slash day, the picker, /due, a drag to a day, `toyl edit --due`) on a task that follows a
  calendar event lets go of the event (`letGoOfFollowing`), which would otherwise take the day back.
- **Checked off**, a task's subtasks are done too, and it leaves "in progress" (`Doc.setDone`).
- **Sublists inside sublists** (`ProjectModel.parent`, `ListModel.projectTree`, `Doc.nestProject`): one deep, so a
  list nests three times (a list, a sublist, one inside it). A sublist inside another has a smaller heading, set in,
  its tasks set in too. Grouped by list (all, tags, filters), a list's sublists are subheadings under its heading
  (`Views.groups(sublists: true)`, the window only: `TaskGroup.underList`, set in a step a level, the list's own
  tasks first); all shows every sublist, other places only those with something in them. Drag a sublist's heading onto the middle of another to put it inside (`columnDrop(nests:)`:
  the middle third is inside, the thirds above and below are before and after); beside one, it goes to that one's level.
- **Lists dragged onto lists** (the sidebar, all's headings, or a sublist's heading): the list becomes a sublist of
  the other (`Doc.foldList`, `AppModel.foldList`): its tasks go along, its own sublists inside the new one, its color
  the sublist's; the list goes. One undo step.
- **Sublist colors** (`ProjectModel.color`, right-click a sublist's heading › color): a faint fill inside its tasks'
  circles, whose ring is the list's color (`CheckCircle(fill:)`, `AppModel.fill`). One inside a sublist takes its
  parent's and has no color of its own.
- **Each list on a faint fill of its color** (`Block`, `AppModel.tint`): grouped by list (all, tags, filters), a list's
  heading, its tasks and its sublists under it sit on one rounded fill, its color at 5.5% (the inbox a faint gray), from
  just above its name, a gap of page between lists. On a board, a list's whole column.
- **Each sublist outlined in its color** (`Block.Run`, `outlined`, `AppModel.outline`): a sublist with a color has a
  hairline round its heading, its tasks and the sublists inside it (at 45%), in all, in its list and on a board (a
  sublist's whole column there). None without a color.
- **A list's color for the whole list**: the page's view menu and the sidebar's color menu also offer "every task in
  it this color" (`listColorEverywhere`: each task's own color comes off).
- **The notes** in the description are as tall as their words (the same words, unseen, hold the room), never a
  small box that scrolls.
- **No lazy stacks for the lists** (`Rows` in Theme.swift): the task list, a board's columns and the journal are
  plain `VStack`s until 300 rows. Done ones are shown 150 at a time (`AppModel.doneShown`, "N more done" under them),
  in done and under a list's "done", so those stay short. macOS 26's `LazyVStack` can get stuck placing its rows forever (the window froze at
  100% CPU, all in `LazySubviewPlacements`; an app reading the screen, a pointer, a row sliding in can start it).
- **A freeze reopens toyl** (`HangWatch`, the real app only): the main thread unanswered for 15s, toyl writes what it
  was stuck on to `~/Library/Logs/toyl/freeze-….txt` (read it to find the cause), lets the save in hand finish and
  opens again (in front only if it was), saying so in the banner; recovered while it's written down, it keeps going.
  Twice in ten minutes at most: a third freeze leaves it shut. Nothing on the main thread may block for that long
  (the settings' "link" buttons run on a thread of their own).
- **Folding a heading is instant** (no animation: rows put back with a transition could stay unseen in the lazy list).
- **TickTick's ways, toyl's look**: where the owner's rules here don't say otherwise, the window works as TickTick
  does; it keeps toyl's face, colors, lower case and quiet. Where a rule here says otherwise (no priorities, three
  things on right-click, no upcoming, the gray line under a title, swipes), the rule wins.
- **Kanban** (`ViewMode`, `AppModel.viewMode`/`setView`, kept per place in `views`; the header's column icon, view ›
  kanban, ⌥⌘K, the view menu's picker): a place's headings side by side as columns (`KanbanBoard`, `KanbanColumn`),
  288 wide, the board scrolling sideways and each column on its own. A list's columns are its sublists, "no sublist"
  first, then a "new sublist" column (a sublist inside one is a subheading in that one's column); all's are the lists,
  each list's sublists subheadings in its column (`AppModel.boardColumns`, `KanbanColumn(inside:)`); grouped by day, the days. Headings the list leaves out
  ("no sublist", "today") are named on a board, and fold there only (`AppModel.foldKey`/`isFolded`: a place's own
  headings fold for that place alone). **No boxes** round rows: they're the list's
  own `TaskRow`s under a `GroupHeading(column: true)`; only a list's fill or a sublist's outline is behind a column. Tasks drop on a column's heading or its foot to join it (that
  sublist, that list, that day: `model.drop`, or `reorder(byHand: false)` for days, which leaves the sort alone).
  No swipes on a board (it scrolls sideways). Done ones (show done) sit at each column's foot.
- **Show done, in a list**: the done ones gather under a "done" heading at the bottom, the latest first. Headings
  count what's still to do.
- **Days are headings you can drop on**: a task dragged under a day's heading takes that day (its time kept), under
  "no date" it's undated; a + line under a day's heading adds a task due then.
- **The description, as TickTick's**: along the top the check, the day as a chip (a click opens `DuePicker`: today,
  tomorrow, next week, next month in a click, as quick add reads them; a typed day; `MonthGrid`, toyl's own month in
  Times and lower case, never AppKit's; a typed time; a repeat; clear) and the pin; then the
  title, the notes right under it (no box), the subtasks; then list, sublist, tags, color; the timer, the calendar,
  ideas and delete. The same picker opens from a row's day.
- **The sidebar's order**: the places, the lists in their groups, archived, then filters, then tags.
- **A list's settings** (`ListDetail`): in one of your lists with no task picked, the description is the list's
  own: its name (the emoji kept), notes, color (and "every task in it this color"), emoji, group, view (list or
  kanban), its sublists with their colors (`SublistColors`), archive, delete. A click on the list that's already
  open in the sidebar lets go of the selection to show them, and brings the description out if it was put away
  (`AppModel.showListSettings`, after the double-click wait, so a double-click still only renames).
- **Class tasks from the calendar** (`ClassPull`, `toyl cal pull`, the menu bar): events naming a course list by its
  code go to the `claude` command line (Haiku; `--tools "" --strict-mcp-config --safe-mode`, so no tools or MCP at all,
  since an invite's words are anyone's; an empty folder of its own; two minutes at most; one pull at a time; a failed
  weekly one waits six hours, `lastTry`), whose JSON answer becomes tasks in
  each course's list, `source: "calendar"`. Only those events leave the Mac. Once pulled by hand it repeats weekly
  (`CanvasBridge`'s tick, `classes.json` keeps the last pull and what came in, so nothing comes back twice).
- **Canvas** (`Canvas`, `CanvasBridge`): planner API with the owner's token (knows what's submitted), or the
  calendar feed. Tasks carry `canvas: {id, course, url}`, `source: "canvas"`; the course picks the list (`Canvas.list(for:)`:
  the list whose course code is in the course's name, coded lists before whole names, the longest code winning).
- **Late is quiet**: a soft red date and nothing else. No badges, red headings or red circles.
- **Postpone** (`AppModel.postpone`, `TaskModel.postponed`): a late row shows a gray "postpone" while the pointer's on
  it (its room always held), and the task menu has it: to today, or tomorrow once its time today has gone by, its
  time kept. Today's "late" heading has "tidy up" for all of them at once.
- **Sublists, not steps**: a task's sub-items (`subtasks` in the file) are its sublist, shown under it in
  the list; one checked off goes from there (`Sublist.shown`; the description keeps it, and a task checked off keeps them all for done). Setup instructions are indented sublists too, never numbered steps. Their circles take the task's
  colors (its ring and its sublist's fill), in the row and in the description.
- **Prompts are a word or two**: "new task", "when", "how long". No examples in fields.
- **Panels resize** by dragging the line between them (`PanelDivider`); widths are kept. Dragged well past its
  narrowest (90 points, `closeReach`), a panel (the sidebar, the description, the calendar) fades, and let go there it
  closes, keeping its width for when it's shown again (`AppModel.closingPanel`).
- **The calendar panel** (`CalendarPanel`) is Google Calendar itself, so it shows everything on the shown
  calendars (floor meetings too); rundowns elsewhere still leave them out.
- **Email**: only what needs doing comes in (`MailRules`: packages first, then action words; lists and newsletters
  only from .edu), flagged `source: "email"` with an `email` link. Rules before the on-device model.
- **Handed over** (for an assistant the owner texts, Instinct, that can't reach toyl itself): a Google Calendar event
  of the owner's titled "todo: …" (`CalendarBridge.importTodoEvents`), or an email whose subject is "todo: …" (or
  "toyl:", "task:") from the owner's own address or one in `MailSettings.trusted` (`MailRules.handedOver`; settings ›
  email, `toyl mail trust <address>`). The words are read as quick add reads them; mail never makes a list.
- **No priorities.** What's pressing is what's due. Pins are the only way to lift something.
- **No aims, no "takes"**: "by fri" is when it's due. A length from quick add (`~30m`) only sets the task's
  timer and calendar length; it isn't shown or edited. (`target` and `duration` stay in the file for Oyl and agents.)
  **No time spent shown**: a timer isn't a count of the work done (`spent` and `timerLog` stay in the file; the
  timers page still lists what was timed today).
- **Deadline timers follow their task** (`TimerModel.untilDue`, `following`): one started with no length said
  moves its end when the task's day or time changes (within the week). Typed lengths and times are a week at most.
- **Timer lengths**: 10m, 30m, 1h, 6h, 24h (`TimerEngine.presets`); 30m by default. **Timers are deadlines**: one on
  a task with no length said runs till it's due (`TaskModel.untilDeadline`: its time, else the end of its day, within
  a week), then its own length, then the usual; a length said in the same line (`~30m /timer`) wins. Long ones show
  as "2d 4h" (`Format.left`).
- **Links in notes are cards** (`Links.swift`: LinkPresentation for the title and icon).
- **Every list's heading shows in all**, empty or not, with a + to add straight into it.
- **Google Calendar, never Apple's.** Everything written follows CALENDAR.md:
  - lowercase, no em dashes, no "#" in titles
  - minimal descriptions, no reminders, no links
  - a sub-calendar, then a label
  - nothing guessed: a missing day, time, end or placement is asked about
  - never a new calendar or label without asking
- **No mention of tod** anywhere in the app or its docs.
- **Agents get the window's powers**: anything the app can change, the command line and MCP can.

## Oyl

Oyl (`~/Oyl`, another agent's work) reads toyl's folder. **Whenever a change touches what Oyl sees** (toyl.json's
format, the folder's files, the `toyl` command's output, timers, ports), add a numbered entry to
`docs/oyl-changes.md` in the same commit: what changed and what Oyl should do. Keep `docs/oyl-integration.md`
true too. Never edit `~/Oyl` from here.

## Privacy

Everything stays on the Mac. Google and Microsoft keys live in toyl-private (0600 files), never in the folder agents read.
