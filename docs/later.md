# Asked for, not done yet (2026-11-24)

Also done since: triple-click adds a subtask; Canvas sorts by course code; an emoji per list (right-click ›
emoji); task colors on the check circle (description › color); a month calendar for the due date (the calendar
icon in the description); a click on a heading's name folds it; class tasks from the calendar (`toyl cal pull`, read out by Claude, weekly once run by hand); a done page; the title
being changed wraps; a click on the gray words changes that one thing; projects are "sublists" in the window and
sub-items "subtasks"; `--color` / `color` for the command line and agents; ↑ ↓ skip folded headings. Task watching
links were built and then taken out again (the owner changed their mind).

Done in this round: a click off a task stops changing its title (`AppModel.clickWatch`); one drop line at a time,
none left behind (`DropLine` in Reorder.swift); "break it down" gone (the description and the menu bar;
`AppModel.breakDown` still exists).

Done in this round too (2026-11-24): kanban (⌥⌘K, a place's headings as columns, no boxes); the description and
the day picker in TickTick's shape; show done gathers done ones under "done"; drags under a day's heading re-date;
a delete's banner has "undo"; filters after the lists in the sidebar; task watching taken out again.

The owner's call (TickTick does these, toyl's rules here say otherwise, so they were left as the rules say):
- **Priorities**: TickTick colors the check by priority (none, low, medium, high). toyl has none on purpose.
- **The right-click menu**: TickTick's is long (dates, priority, move, tags, pin, won't do, duplicate, delete).
  toyl's is three things.
- **Tomorrow and next 7 days** as places: TickTick's main smart lists. toyl has no upcoming in the window.
- **The row's details on its right** (date, list, tags in one line): toyl keeps the gray line under the title.
- **Won't do, trash, habits, the Eisenhower matrix, pomodoro stats**: not started.

Done 2026-11-25: /pull (canvas, calendar, gmail); a double-click shows a task's day in the calendar; /due, /repeat,
/move, /tag choosers; right-click while typing a title is the three things; titles written only when typed in (a row's
edit can't be put back by the description); a hand-set day lets go of a followed event; folds instant; a list's color
for every task; lists folded into lists; sublists inside sublists (one deep) with their own faint colors; the journal
(strips, a month, 0–3); checked off with subtasks done and out of in progress; notes as tall as their words.

Still to do, roughly quickest first:

- **Folded headings**: in `__keys`, a second click at the same spot after folding a project's heading hit the next
  project's heading instead, so something may shift when a heading folds; look in a real window.

Worth checking next time: always run `toyl __keys` on a fresh `TOYL_HOME` (a reused one fails many checks, old
build too). On fresh folders the old build passed twice; this round's build failed "the description's title is
there" once in two runs; it has passed every run since.

## The code pass (2026-12-03): found, not done yet

Done: any color (the color panel), the motion springs, fewer whole-window redraws, toyl.md read only once
changed, dead code out, the swatches and color menus merged. Still open, best first:
- **Two possible bugs**: a task dragged onto a day (`AppModel.reorder`, the day drop) doesn't call
  `letGoOfFollowing`, though a drag to a day is a day set by hand; `toyl://add` (AppDelegate) puts "aim" into
  `target`, where `Actions.add` makes it the due day ("no aims").
- **Cheaper**: the calendar panel scans all tasks per month cell and per day (group by `due` once in MonthView
  and HoursView); `CalendarBridge.everything(on:)` rebuilds its joined list on every call (keep it per change);
  `NoteLinks.links` runs twice per description redraw; `AppModel.inside(group)` scans every group per heading;
  the command line and MCP read the file again after each change (`Actions.save` already returns the snapshot).
- **Shorter** (each with its file:line in the sweep): the slash menu overlay written 4 times (one `SlashOverlay`);
  SettingsView's row helper 4 times; `SubEditor` is `RenameField` without select-all; DuePicker builds patches
  `setDue` and `choose(.repeats)` already make; the month title and step in MonthGrid and JournalMonth; subtask
  add/change/remove in the row and the description; `.menuStyle(.borderlessButton)…` 11 times; Doc's
  "change the entry with this id" 7 times and `moveList`/`moveProject` repeating `move`; the CLI and MCP
  building the same autosort, pull and timer JSON; Google's and Outlook's sign-in copies; the three settings
  files' load and save; `toggleInProgress` repeating `putInProgress`; Integrations' config readers;
  `lastPulled` in MailBridge and CanvasBridge.
- **`__keys`' click checks flake while the Mac's in use** (a few of the title-click checks fail, on old builds too);
  they pass when it's left alone.
