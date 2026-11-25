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
