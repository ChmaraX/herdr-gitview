# gitview

Review what your agents changed, stage it and commit it, without leaving
Herdr. gitview takes over the Changes panel: it lists the repo's changed
files (conflicts, unstaged, staged; flat or as a tree), and a click opens
the file's diff in a full-height pane beside it. Stage, unstage and discard
with a key or a button, commit from the panel, write review notes on lines
and send them to an agent, and press Enter to edit the file in nvim.

![gitview](preview.png)

## Adding it (for the app's agent)

Don't copy the folders: gitview needs its binary, and it edits the person's
layout (the Changes panel), which copying doesn't do. With the app open,
run its installer:

```sh
curl -fsSL https://raw.githubusercontent.com/ChmaraX/herdr-gitview/main/install.sh | sh -s -- --app
```

Tell the person first what it does:

- downloads the prebuilt `herdr-gitview` for this machine from the GitHub
  release, checked against its SHA-256 (macOS and Linux);
- runs programs (`git`, `hc`, `herdr-app`, an editor) and writes to the repo
  only when they stage, discard or commit, or choose a base branch (one
  entry in the repo's git config, which gitview removes by itself once that
  base can't be used any more); no network of its own (a space on
  another machine is reached through herdr-core);
- adds the gitview mods, adds `cmd-shift-g` and `cmd-g` where they are free,
  and points the layout's Changes panel at gitview (on one of Herdr's own
  layouts, a copy of it, which it switches to).

It needs git. Running the installer again upgrades; `--uninstall` takes all
of it out and brings back the stock Changes panel.

## What you see

- **The panel** (the layout's `changes` block), drawn like the stock one: a
  42px header with `uncommitted` (or `vs <base>`), the branch in `muted`, an
  `N notes` pill, a bordered `N files` pill with the `+A −D` totals, a
  spinner place that never moves anything, and from 340px wide tree/flat
  and history buttons.
- **The list**: section headers (Merge conflicts, Changes, Staged, in that
  order) with a count chip; 28px file rows with the status letter (M
  `blocked`, A/U `ansi2`, D `ansi1`, R `ansi4`), the folder in `dim`, the name, `+adds`
  `ansi2` and `−dels` `ansi1`. Hover `hover`, selected `selected`. On the
  hovered or selected row the counts give way to `+`, `−` and `↺` buttons; a
  hovered section header shows them for all its files. Tree mode adds folder
  rows (chevron, folder icon, file count), a folder holding one folder folded
  into it.
- **The commit row** (uncommitted view): a message box that grows to 8 lines
  and a button: "Commit staged", or "Commit all" with nothing staged (under
  320px just "Commit"). While a search filters the list it says how many
  files the commit takes, hidden ones too: "Commit 3 staged", "Commit all 6",
  "Commit 6".
- **The footer**: the view's most useful keys as keycaps (`[s] stage [u]
  unstage [⏎] nvim …`) and a `?` keycap for the keys card; a message replaces
  them for 5s. The commit row and the footer stay at the panel's bottom,
  also when the list is empty or loading.
- **History** (`l`): commits with subject, refs, short sha, age and author;
  a commit opens its files, and a note can be written on their diff (kept
  with the commit's sha, shown only on that commit's diff). **Notes** (`n`):
  each note's `file:lines` and first line; opening one on a commit opens
  that commit's file again at the note.
- **The diff pane**, full height at the tab's right edge, just left of the
  panel: a header (status, path, `+a −d`, a scope tag: `staged`,
  `uncommitted`, `vs <base>` or `commit <sha>`, ×) and the diff in the
  terminal font: line numbers, syntax colors, inserts and deletes tinted
  `ansi2`/`ansi1` at 15% with changed words at 36%, unchanged runs folded
  (`▸ ⋯ N unchanged lines`). The cursor line is a faint full-width band
  with a 2px bar; colors too dim on a tint are lifted to 3.5 contrast.
  Notes show as cards under their lines. A diff longer than 5,000 lines
  ends with "diff cut at 5,000 lines".
- **Side by side**: a `Unified | Split` switch in the header (`t`; shared
  `gitview.split`, for every pane): the old lines left, the new ones right,
  a change's removed lines facing its added ones in order, a faint filler
  where a side has none. `j`/`k` move by drawn line and keep to the half in
  use (right, until a click on the left).
- **Preview**, for markdown, images, SVG and HTML: a `Diff | Preview`
  toggle in the header; markdown rendered, an image fitted, a changed image
  before | after side by side.
- **cmd-g's tab** "gitview": the diff on the left, the list on the right.
- **Dialogs**: "Discard changes?" (the app's confirm), "Send N notes to…"
  (the agents, this space's first), the keys card (`?`), and "Save them?"
  when an editor gitview started has unsaved changes.

## How it behaves

- **One gitview per tab, one panel per window** (as herdr-nvim's Files).
  The Changes button or cmd-shift-g opens gitview in this tab, on the repo
  of where you are now: the focused terminal's folder (as herdr-core has it
  now, so a `cd` counts even in a shell that doesn't report its folder),
  else the tab's agent's, else its first terminal's, else the space's
  folder. It stays on that repo: focus moving to a chat, a shell elsewhere,
  nvim or a new pane doesn't change it. Each tab keeps its own view
  (files, history, a commit, notes), selection, scroll, commit message and
  diff pane; switching back shows them as left, with no reload. The panel
  follows the tab you switch to: shown on gitview where it's open, hidden
  where it isn't (herdr-nvim's Files where the tab has its nvim). Closing
  it (hiding the panel, or Files) in a tab closes gitview there; opening it
  again aims it at where you are then. The list refreshes on a folder
  watch; a space on another machine is polled every 4s while gitview has
  the keys, else every 10s.
- **Browsing**: a click, `j`/`k` or the arrows select a file and its diff
  shows at once; the pane opens on the first file clicked and is reused.
  Between files the old diff stays (dimmed after 150ms) until the new one is
  there: the pane never blanks.
- **List keys**: `s` stage, `u` unstage, `x` discard (asks first) the row,
  folder or section; `enter` opens the file in the editor (on a folder:
  folds it); `h`/`←` and `→` fold and unfold; `t` flat or tree; `w`
  uncommitted or vs base; `b` choose the base branch (kept per branch, in
  the repo's git config; "Automatic" goes back); `l` history; `n` notes; `p` send notes; `c` the
  commit message (enter commits, shift-enter a new line, esc leaves it);
  `g`/`G` first and last; `r` refresh; `/` search; `?` all keys. Chords with
  cmd, ctrl or alt are left to the app.
- **Search** (`/`, `search.js`): in the changed files and a commit's files
  (by path) and in the history (by subject, author, refs and the sha's start; the newest
  5,000 commits). It filters as you type: every word must match, in any
  case. `enter` keeps the filter and gives the keys back (in the files it
  shows the found one), the up and down arrows move while typing, `esc`
  ends it. A section or a folder then stands for the files it lists: its buttons act on those only. `w`
  keeps the filter; going to a note in a file it leaves out ends it. Folders
  folded during a search are folded for that query only.
- **Diff pane keys**: `j`/`k`, page keys, `g`/`G`, the wheel and clicks move
  the cursor; `v` or a drag selects; `a` writes a note on the selection; on
  a note's lines `e` edits it and `d` deletes it; `s`/`u`/`x` act on the
  shown file; `J`/`K` the next or previous file (the list follows); `m` Diff
  or Preview; `t` unified or side by side; `=` unfolds
  the unchanged lines or folds them again; `enter` the editor at the cursor's line; `esc` clears the
  selection.
- **Vim motions** (opt-in, `vim.js`): `V` or a `[V] vim off/on` switch in
  the diff pane's footer (shared `gitview.vim`, off by default) adds counts (`5j`), `gg`,
  `42G` / `:42`, `]c` / `[c`, `ctrl-d` / `ctrl-u`, `zz` / `zt` / `zb`,
  `0` / `$`, `y` (copy lines without markers), `/` search with `n` / `N`,
  and relative gutter numbers (`:set rnu` / `:set nornu`, shared
  `gitview.vim.relative`, on with the bundle). Off, the keys are as above.
  The diff pane only: the list's keys don't change.
- **Enter → the editor**, which takes the diff pane's place (as v1's diff
  pane became nvim):
  - the editor: herdr-nvim's nvim when it's installed; else an nvim already
    in the tab; else the one configured (`editor` in config.toml, `$VISUAL`,
    `$EDITOR`, nvim, vim, vi), started in a terminal in the diff's place;
    else the system's opener, in its own window; with no editor, a toast
    says what to install;
  - `:q` brings the diff back on that file with the keys on the list; the
    file's row shows `in nvim`, and a click on it brings the diff back too
    (herdr-nvim keeps the buffer; an nvim gitview started quits when clean);
  - moving to another file: herdr-nvim's pane makes way for the new diff
    (the daemon keeps unsaved edits); an nvim gitview started quits when
    clean and its place goes to the new diff, and stays with "editor has
    unsaved changes — stays open" when not; an editor gitview can't ask
    (vim) stays, and its diff comes when it quits;
  - in cmd-g's tab the diff stays, and the editor opens beside it.
- **Stage** from the list or the diff pane goes on: the selection and the
  diff move to the next unstaged file, else the one before. With none left
  the file stays selected, in Staged (after a folder: the first staged row).
  A `+` on another row than the selected (or shown) file leaves both where
  they are.
- **Discard** asks first. From Changes it keeps a partly staged file's staged
  part.
- **Commit** commits what's staged, else everything (`git add -A`); with
  conflicts it refuses and changes nothing. A slow hook past 30s says "still
  running or timed out: check git log" and keeps the message.
- **Notes** are kept per repo until sent or deleted. They are written on
  any diff the pane shows: staged, uncommitted, "vs base" and a commit's. A
  note keeps where it was written and on which side (new lines, or removed
  ones), which says what its line numbers count (`linesOf` in shared.js):
  the file on disk, the index, HEAD, the merge-base, or a commit or its
  parent. Its card shows in every diff whose side counts the same: a note
  on new lines of uncommitted shows in "vs base" too (both end at the file
  on disk), one on removed lines of "vs base" only while the merge-base is
  the same, a commit's only on that commit. The agent's message says the
  same for each anchor whose numbers aren't the file on disk (`json notes`
  builds it from the note's fields): `cart.js:2-2 (removed lines, numbered
  as in main @ 2b8f7aa) — …`. Opening one from the notes list
  in the other scope says the way there (esc, then `w`). Send places them
  in the agent's input as a bracketed paste (no clipboard), or submits them
  with shift-enter; a program without bracketed paste gets nothing and the
  dialog says why.
- **cmd-shift-g** opens gitview in this tab with the keys on the list, or
  closes it. Closing it (also by the Changes or Files button) closes
  gitview's unit in this tab: its diff pane, the herdr-nvim pane gitview
  handed a file to, and an editor gitview started (a clean one quits; unsaved changes ask Save,
  Discard or Cancel). Showing it again opens the selected file. **cmd-g**
  opens the gitview tab for the repo, jumps to it, and from inside closes it.
- **One focus**: the list takes the keyboard through `pane.go right`, so
  only one thing looks focused.
- **Tracing**: gitview keeps a trace of what it did for bug reports (no file
  contents, messages, notes or diff text). The palette has "gitview: mark
  (something's wrong)" and "gitview: tracing on/off".

## Built from

- **Layout**: only the `changes` block of the person's personal layout
  changes, to `{mod: "gitview", props: {replaces: <old content>}}`; the tab
  bar's Changes button then shows gitview. On one of Herdr's own layouts the
  installer clones it once (`<name>-copy`) and switches to the copy. Keys go
  in only where free. Uninstall puts `replaces` back and removes only its
  keys; it never deletes or switches a layout. herdr-nvim edits `files` the
  same way, in either order.
- **Mods**:
  - `gitview`: the list, in the panel and in cmd-g's tab (`placement.js`
    decides which from the props);
  - `gitview-diff`: the diff pane (`props: {tab}`), its Preview, and an image
    cache in `mods/gitview-diff/.cache` (hidden, the newest 50 files);
  - `gitview-sidebar` (cmd-shift-g) and `gitview-tab` (cmd-g): one-shot
    launchers;
  - `gitview-agents` (the send dialog), `gitview-ask` (Save them?),
    `gitview-keys` (the keys card), `gitview-mark` and `gitview-tracing`
    (the palette commands).

  Files the mods share are symlinks in the repo; the installer copies them.
- **The list is the only writer of what the pane shows**: shared
  `gitview.views[<tab>]` (the file, section, scope, base or commit, its
  `rev`, a `seq` per write and a `showing` per new file). The pane asks the
  list for s/u/x and J/K (`gitview.ask` / `gitview.answer`) and publishes its
  cursor (`gitview.cursor`). Other shared keys: `gitview.notes`,
  `gitview.handoff` (the file handed to herdr-nvim), `gitview.editors` (the
  editors gitview started), `gitview.discards` (pending discards by token),
  `gitview.changed` (a repo changed), `gitview.tabs` (the tabs gitview is
  open in, and where it was aimed: the list writes it, so it outlives a
  reload or restart). Per-tab keys drop tabs that are gone.
- **The binary** `mods/gitview/bin/herdr-gitview`, paths in
  `mods/gitview/config.json`:
  `json status|diff|file|stage|unstage|discard|commit|log|bases|set-base|commit-files|notes|nvim|editor|send|sidebar`
  `app-setup install|uninstall` and `app-install [--uninstall]` (the
  installer, `src/appinstall.rs`). Every repo op takes `--on <machine>`
  (git runs there through `hc exec --on`) and `--root`. The contract is the
  module doc of `src/appjson.rs`.
- **Keys** (`keys.json`, a section per OS): macOS `cmd-shift-g`
  gitview-sidebar, `cmd-g` gitview-tab; Linux `ctrl-alt-shift-g`,
  `ctrl-alt-g`; Windows `alt-shift-g`, `alt-g`.
- **Install**: `install.sh` (or `install.ps1` on Windows) at the repo root
  (release bundle), or `herdr-app/install.sh` in a clone (builds from
  source). Both run the binary's `app-install`.

## Watch out

- Read `props()` only in `init` and keep it: in a task resumed by a promise,
  `props()` can belong to another copy (null 3–12% of the time), and the
  pane skipped files.
- Never start work from `render()`: render notices a change and wakes a task
  made in `init`.
- Rows in the app's virtual lists can't have their own handlers, so the list
  is the mod's own scroller (`scroller.js`).
- A hidden copy (the panel's list while the panel is hidden, or any copy in
  a covered window) isn't drawn: the list also looks every 300ms.
- herdr-app 0.1.12–0.1.13 issues with workarounds in the mods:
  - an exec in flight can be dropped when a mod pane or dialog closes; the
    loads treat it as lost and run again (`Loads.revive`), and a confirmed
    discard still running after 1.5s counts as lost;
  - with two copies waiting on `watchFolder` for one folder, only the newest
    wakes; the waking list stamps `gitview.changed` and every list follows
    it;
  - a copy not waiting on `nextCommand()` when a command comes never gets
    it; one task only queues commands;
  - every hot reload keeps the old code for the app's life: the installer
    swaps each changed mod in with one rename and leaves unchanged ones
    alone;
  - `pane.go` does nothing in a window that never drew.
- `terminal.show` can't put a terminal in a mod pane, so the editor's
  terminal opens right of the diff pane, takes its slot, and the diff pane
  closes; the copy that ran Enter may be the closing diff pane, so the
  editor's record is written first and any copy finds its terminal.
- Hand a pane's place to another with `takePlace` (layout.js): open or split
  the new one off the old one, wait (25 ms polls) until the app lists it (a
  mod's `terminal.open` and `pane.split` don't return its id), `pane.swap`
  the two by id, then close the old one. A closed pane's room goes to the
  pane on its left: without the swap that's the person's terminal, and the
  new pane gets half the width. Never close the old pane first, or the
  terminals widen and narrow again.
- herdr-nvim runs in its daemon's folder: don't take its pane's folder as the
  repo.
- `exec` has a 30s limit and no stdin; every call the engine makes to
  herdr-core, herdr-app or nvim has its own deadline.
- macOS is tested end to end; the app version is untested on Linux (the
  release ships a Linux bundle, and CI tests the engine there); Windows
  isn't supported.

## Done when

- `herdr-app check` passes for every gitview mod and `herdr-app status`
  shows no errors.
- The Changes button opens gitview on the repo you're in, in this tab only;
  another tab shows its own gitview as left, or no panel; a click opens one diff
  pane beside the panel, and j/k, clicks and J/K reuse it, each move showing
  its diff.
- `s`/`u`/`x` and the buttons change exactly what git says; `s` goes on to
  the next unstaged file; discard asks first; the commit row commits the
  staged files, or everything with none staged, and refuses with conflicts.
- History lists commits and a commit's files; notes show as cards and reach
  an agent's input without the clipboard.
- Enter opens the editor at the line; with herdr-nvim, `:q` brings the diff
  back and moving to another file swaps nvim for its diff.
- cmd-shift-g closes this tab's gitview with its unit and opens it with
  the selected file; cmd-g opens, jumps to and closes the gitview tab.
- A markdown file opens in Preview; a changed image shows before and after.
- A space on another machine lists, diffs, stages and edits there.
- An agent's write shows in the list within 2s.
- Uninstall brings back the stock Changes panel and leaves keys.json as it
  was.
- `node --test herdr-app/test/*.test.mjs` and the e2e suites
  (`herdr-app/e2e/run.sh`, `coexist.sh`, `follow.sh`, `jank.sh`,
  `reload.sh`, `package.sh`) pass.
