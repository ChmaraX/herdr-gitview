# herdr-gitview

[![CI](https://github.com/ChmaraX/herdr-gitview/actions/workflows/ci.yml/badge.svg)](https://github.com/ChmaraX/herdr-gitview/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/ChmaraX/herdr-gitview)](https://github.com/ChmaraX/herdr-gitview/releases/latest)
[![License](https://img.shields.io/github/license/ChmaraX/herdr-gitview)](LICENSE)

<p align="center">
  <a href="#features">features</a> · <a href="#install">install</a> · <a href="#quick-start">quick start</a> · <a href="#keys">keys</a> · <a href="#configuration">configuration</a> · <a href="#limitations">limitations</a> · <a href="CHANGELOG.md">changelog</a>
</p>

A git view for the [Herdr](https://herdr.dev) app. Review what your agent
changed: the changed files in the Changes panel, a syntax-highlighted diff
beside them. Press `Enter` and the diff pane *becomes* your real nvim, at the
line you're on. You never leave Herdr.

> [!TIP]
> Using the **herdr TUI** (terminal)? Its guide is [TUI.md](TUI.md).

<img width="2560" height="1600" alt="image" src="https://github.com/user-attachments/assets/5dd57c9c-fad9-41af-8959-dda3fabc750c" />

> **Pairs well with**
> - [herdr-nvim](https://github.com/ChmaraX/herdr-nvim): a persistent nvim sidebar, one key away
> - [herdr-chat](https://github.com/ChmaraX/herdr-chat): a native chat for Pi, Claude Code and Codex

## Features

- **Takes over the Changes panel** - the tab bar's **Changes** button (or
  `cmd-shift-g`) opens gitview in this tab, on the repo you're in, and a
  click opens the file's diff in a full-height pane right beside it. Moving
  through the list, the diff follows. Each tab keeps its own gitview (its
  repo, view and selection), as herdr-nvim's Files keeps its own tree.
- **Grouped changes** - conflicts, then unstaged changes, then staged files
  in separate sections, flat or as a folder tree, with `+ added −deleted`
  counts per file and in total.
- **Stage, discard, commit inline** - `s`/`u`/`x` or the `+` `−` `↺` buttons
  on a file, a folder or a whole section; discards confirm first. Write the
  commit message right in the panel (`shift+enter` for more lines) and
  commit what's staged, or everything when nothing is.
- **Readable diffs** - syntax highlighting (dark or light, to match your
  app theme), added and removed lines tinted in the theme's colors,
  word-level emphasis on edited lines, and collapsible context folds.
- **Preview** - markdown renders, images show, and a changed image shows
  before and after side by side. One click switches back to the diff.
- **Edit in real nvim** - `Enter` turns the diff pane into your nvim, at the
  line ([herdr-nvim](https://github.com/ChmaraX/herdr-nvim)'s when it's
  installed). `:q` brings the diff back. Moving to another file swaps nvim
  for that file's diff again; with unsaved changes nvim stays.
- **Commit history** - `l` opens the log; pick a commit to browse its files
  and diffs. `w` filters it to the commits your branch added.
- **Knows what your branch was cut from** - branch scope diffs against the
  branch you actually branched off ([Branch scope](TUI.md#branch-scope)).
  `b` chooses another one, for a stack of PRs; each branch keeps its own.
- **Review notes to any agent** - select diff lines, write a note under them,
  and send the batch into the input of any agent in Herdr. It types, without
  the clipboard; you decide when to press enter. Notes work on "vs base"
  and on a commit's diff from History too: the agent hears which revision
  the line numbers count.
- **A tab of its own** - `cmd-g` opens gitview in a tab for the repo you're
  in: the diff on the left, the list on the right.
- **Remote spaces** - in a space on another machine, git runs there.
- **Mouse support** - click, double-click to open, drag-select diff lines,
  hover buttons.

## Requirements

- The **Herdr desktop app** (herdr-app ≥ 0.1.12).
- **git** on `PATH`.
- An editor for `Enter`: [herdr-nvim](https://github.com/ChmaraX/herdr-nvim),
  else nvim, vim, `$VISUAL`/`$EDITOR`, or the system's default app.
- macOS, Linux or Windows (x64; Windows support is experimental).

## Install

With the Herdr app open, on macOS or Linux:

```bash
curl -fsSL https://raw.githubusercontent.com/ChmaraX/herdr-gitview/main/install.sh | sh -s -- --app
```

On Windows (experimental: new, and little used on real machines yet; please
[open an issue](https://github.com/ChmaraX/herdr-gitview/issues) if something
breaks), in PowerShell:

```powershell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/ChmaraX/herdr-gitview/main/install.ps1))) -App
```

It downloads the prebuilt gitview for your machine, checks it, adds its
mods, adds its keys where they're free (`cmd-shift-g` and `cmd-g`; Linux
`ctrl-alt-shift-g`, `ctrl-alt-g`; Windows `alt-shift-g`, `alt-g`), and puts
gitview in the Changes panel. No git clone, no Rust. Or ask the agent in your Herdr
window to "add the mod at github.com/ChmaraX/herdr-gitview".

- **Update:** run the same command again.
- **Uninstall:** the same command with `--uninstall` (Windows:
  `-Uninstall`); the stock Changes panel comes back.

## Quick start

1. **Open it.** Press **Changes** in the tab bar, or `cmd-shift-g`. The
   changed files of the repo you're in show in the panel, for this tab.
2. **Browse.** Click a file, or `j`/`k`: its diff opens in a full-height pane
   beside the panel and follows your selection.
3. **Edit.** `Enter` turns the diff pane into nvim at the line. `:q`, and
   you're back on the diff.
4. **Stage & commit.** `s` to stage (the file moves down to the staged ones,
   and the next unstaged file's diff shows), `x` to discard (asks first), `c`
   to write the commit message, `enter` to commit.
5. **See what your branch did.** `w` switches to "vs the base branch"; `l`
   opens the log filtered to your branch's commits.
6. **Review for your agent.** In the diff, drag over lines (or `v` +
   `j`/`k`), `a` to write a note, `enter` to save it. `p` → pick an agent →
   the notes land in its input.

The footer shows the keys that work right now; `?` lists them all.

## Keys

| Key | Where | What |
| --- | --- | --- |
| `cmd-shift-g` | anywhere | Open or close gitview in this tab's Changes panel (Linux: `ctrl-alt-shift-g`, Windows: `alt-shift-g`) |
| `cmd-g` | anywhere | gitview in a tab of its own; again to go back (Linux: `ctrl-alt-g`, Windows: `alt-g`) |
| `j` / `k`, arrows | list, diff | Move; in the list the diff follows |
| `enter` | list, diff | Open the file in the editor at the line |
| `s` / `u` / `x` | list, diff | Stage, unstage, discard |
| `c` | list | Write the commit message (`enter` commits, `shift+enter` new line) |
| `t` | list | Flat or tree |
| `w` | list | Uncommitted or vs the base branch |
| `b` | list | Choose the base branch |
| `l` / `n` | list | History / notes |
| `/` | list, history | Search the changed files or a commit's files by path, or the newest 5,000 commits by subject, author, sha or ref (`enter` keeps the filter, `esc` ends it) |
| `J` / `K` | diff | Next / previous file |
| `v`, `a` | diff | Select lines, write a note |
| `e`, `d` | diff | On a note's lines: edit it, delete it |
| `p` | list, diff | Send the notes to an agent |
| `m` | diff | Diff or Preview |
| `t` | diff | Unified or side by side |
| `=` | diff | Unfold the unchanged lines, or fold them again |
| `V` | diff | Vim motions on or off (below) |
| `?` | list, diff | All keys |

### Vim motions (opt-in)

Press `V` in the diff pane, or click `vim` in its footer, to turn them on
or off (off by default; the choice is kept). They are for the diff pane only:
the list's keys stay as above. The diff pane then also takes (with them on,
`g` waits for `gg`):

| Key | What |
| --- | --- |
| `5j` / `5k` | Move that many rows (any count; the gutter shows relative numbers) |
| `gg` / `G`, `42G`, `:42` | Top / bottom, line 42 |
| `]c` / `[c` | Next / previous change |
| `ctrl-d` / `ctrl-u` | Half a page down / up |
| `zz` / `zt` / `zb` | Cursor line to the middle / top / bottom |
| `0` / `$` | Scroll sideways to the start / end |
| `y` | Copy the selected lines (or the cursor's), without `+`/`-` |
| `/text`, `n` / `N` | Search (smart case), next / previous match |
| `:set rnu` / `:set nornu` | Relative or absolute line numbers |

## Configuration

gitview reads the same `config.toml` as the TUI plugin,
`~/.config/herdr/plugins/config/chmarax.gitview/config.toml`. In the app
these apply: `editor`, `base`, `context_lines`, `show_untracked` and
`view_width_percent` (the diff pane's width). See
[TUI.md](TUI.md#configuration) for each key. Colors follow the app's theme.

## Limitations

- **nvim is the editor gitview knows** - with herdr-nvim's nvim or your own
  nvim, gitview checks for unsaved changes and closes it for you. Other
  editors open the file too; you close them yourself.
- **Notes on "vs base" and commits are the app's** - in the TUI plugin,
  notes attach to staged and unstaged changes only.
- **herdr-nvim on remote spaces** - in a space on another machine, Enter
  starts a plain editor there instead.

## Development

```bash
git clone https://github.com/ChmaraX/herdr-gitview
cd herdr-gitview
herdr-app/install.sh               # builds from source and installs into the running app
herdr-app/install.sh --uninstall
```

`cargo test` runs the engine's tests and `node --test herdr-app/test/*.test.mjs`
the mods'. The e2e suites in `herdr-app/e2e/` (`run.sh`, `coexist.sh`,
`follow.sh`, `jank.sh`, `reload.sh`, `package.sh`) drive a private app in the
background. `install-e2e.ps1` runs the install on macOS, Linux and Windows
against a stand-in app (CI does), and `windows-app.ps1` the real app on
Windows (the `windows-real-app` workflow, by hand). How the mods are built: [herdr-app/RECIPE.md](herdr-app/RECIPE.md).

## Attribution

The structured diff renderer and highlighting approach are ported, in
simplified form, from [herdr-reviewr](https://github.com/persiyanov/herdr-reviewr)
(MIT).

## License

[MIT](LICENSE)
