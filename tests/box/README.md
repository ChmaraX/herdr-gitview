# The test box

gitview's two **sides** in one Docker container, plus the Rust toolchain with every crate of
`Cargo.lock` already built:

- `app`: the real Herdr app (its Linux release) and herdr-core, with gitview installed from a
  worktree by `herdr-app/install.sh`, on a virtual display. A scene drives it with real mouse and
  keyboard input and films the app's own frames.
- `tui`: the herdr TUI (its Linux release, 0.9.3, the one herdr-nvim's box pins) with gitview
  linked as a plugin from the worktree (`herdr-plugin.toml`, `TUI.md`). A scene types keys into
  it in a real terminal with [VHS](https://github.com/charmbracelet/vhs), which films it.

Neither touches your screen, focus, keyboard or pointer. It has no network and no
credentials, and the worktree is mounted read-only, so **code from someone else's PR runs here,
never on your machine**.

```sh
tests/box/box build                       # once (about 5 min): pinned herdr-app, herdr-core, herdr, VHS, Rust, crates
tests/box/box sides                       # app, tui: the sides a scene can start
tests/box/box up pr-41 ../worktrees/41    # a box for a worktree (copied in; read-only)
tests/box/box test pr-41                  # cargo test + the mods' node tests (about 1.5 min)
tests/box/box typecheck pr-41             # what CI checks first: cargo fmt --check, clippy -D warnings
tests/box/box scene pr-41 tests/box/scenes/unstage-one-file.sh --run before        # side: app
tests/box/box scene pr-41 tests/box/scenes/branch-scope-untracked.sh --run before  # side: tui
tests/box/box exec pr-41 -- git log -1    # anything, in the box's copy of the worktree (~/src)
tests/box/box down pr-41
```

The crates follow the worktree: `up` runs on `herdr-gitview-box:deps-<hash of Cargo.toml + Cargo.lock>`, and builds it (about 1 min, only those two files as context) when a PR's lockfile differs from main's.
Main's image and the 4 newest other `deps-*` images are kept; older ones are pruned.

`tests/box/box --help` lists every command. `up`, `sync`, `test` and `typecheck` are the same for
both sides: one box, one build, the whole test suite. `sync` copies the worktree in again; `test`,
`typecheck` and `scene` do it themselves. A failing test prints one line
`✖ <binary>::<test> (<ms>)` (a node test: `✖ <name> (<ms>)`); the end line counts them. A verb
that finds the box busy with another run exits **75** and changes nothing.

## The scene

`box scene` is the one check and the one proof. It builds gitview from the worktree
(`cargo build --release`, offline), starts a fresh copy of the scene's side with gitview in it,
then runs the scene's parts and ends that side. It prints `scene: <dir> (exit N)`: 0 the check
passed, 1 the check's `FAIL`, 2 the scene names no side, 3 the run broke (the build, the side's
start, setup or play), 130 interrupted.

A scene is a bash script run in the box as `scene.sh setup|play|check|crop`. Its first lines name
its side, `# side: app` or `# side: tui`, and `box scene` starts only that side. Pick the side
where the person meets the bug: the Herdr app's Changes panel (`herdr-app/mods/`) is `app`; the
herdr TUI's gitview panes (`herdr-plugin.toml`, `src/list/`, `src/preview/`, `src/orchestrate.rs`)
are `tui`. A fix in the shared engine (`src/git.rs`, `src/remote.rs`) shows on both: pick the side
the issue names. A scene with no side, or another one, exits 2:
`scene: name the side (# side: app|tui)`.

The parts are the same on both sides; only what `play` does and what `check` reads differ:

- `setup`: builds the state, not filmed: a scratch repo, and the side pointed at it.
- `play`: what the person does, filmed. Empty: nothing is filmed, and the proof is the check's output.
- `check`: reads the real state after play: `FAIL <what the person sees that's wrong>` and exit 1,
  or exit 0.
- `crop` (optional): `width:height:x:y` of the region to film.

### Side `app`

Example: [scenes/unstage-one-file.sh](scenes/unstage-one-file.sh) (#21, fixed in #28).

- `setup`: `app space <repo>`, `app changes`, waits (`app until`).
- `play`: runs `app` input verbs; filmed at 12 fps from the app's own frames, the cursor drawn in.
- `check`: reads the app (`app view`, `app shared`…) and the repo.
- `crop`: in window px (the window is 1280×820).

In the scene the app's verbs are on `PATH` as `app <verb>` (`box exec <item> -- app help`):

| Verb | What |
|---|---|
| `app space <folder>`, `app changes` | a space on a folder; what the tab bar's Changes button runs |
| `app do <command>` | `herdr-app do`: app commands and gitview's (`gitview.click:<path>`, `gitview.key:j`, `gitview-diff.key:l`) |
| `app click x y`, `move`, `drag`, `scroll`, `type`, `key <keysym> [mods]`, `sequence '<json>'` | real X input (XTest) in window px; `sequence` keeps one connection, so hover survives |
| `app view <field> [tab]` | what the diff pane shows (shared `gitview.views[tab]`: `path`, `scope`, `section`…) |
| `app panes [tab]`, `app panel`, `app tab` | the mod panes, the side panel's state, the shown tab |
| `app shared '<expr over s>'`, `app drew <field>` | gitview's shared state; the last value the diff pane drew (its trace) |
| `app screen <terminal>`, `app hc …`, `app status`, `app ls` | terminals and the app's own state |
| `app until '<cond>' [secs]`, `app shot <file>`, `app log` | wait; the current frame; the app's and gitview's logs |

These are the Linux port of `herdr-app/e2e/lib.sh`'s helpers (`mod_panes`, `panel_state`,
`view_of`, `diff_drew`, `changes_button`) and of Herdr's own `scripts/sandbox` input verbs.

### Side `tui`

Example: [scenes/branch-scope-untracked.sh](scenes/branch-scope-untracked.sh) (#14: branch scope
hid untracked files).

A fresh herdr server with its own config dir, gitview linked from the worktree (`herdr plugin
link`, its binary built in the box), and two keys: `prefix+t` gitview in its own tab
(`chmarax.gitview.toggle-tab`), `prefix+f` gitview as a sidebar (`chmarax.gitview.toggle`). The
prefix is `Ctrl+B`.

- `setup`: builds the repo, then `tui cwd <repo>`: the folder the TUI's shell is in (gitview
  finds the repo from it).
- `play`: **prints** VHS commands (`Ctrl+B`, `Type "t"`, `Enter`, `Wait+Screen /re/`, `Sleep 1s`).
  They run after [image/tui-start.tape](image/tui-start.tape) (hidden: the TUI attached, 1400×800,
  the shell in `tui cwd`), filmed by VHS.
- `check`: reads `$SCENE_SCREEN` (the last frame as text: what the person saw), `tui read <pane>`
  (a pane's text), the repo. It may write extra proof to `$SCENE_OUT`.
- `crop`: in px of the 1400×800 frame.

**Waiting.** VHS writes no clip when a `Wait` times out, and the run exits 3 with no verdict. So in
`play`, wait only for what shows with and without the bug (`Wait+Screen /uncommitted/`: gitview
is up); whether the bug's result shows is `check`'s job. Keep a `Sleep` after the last key: the
drawn frame lags the text. Wait for screen text, not fixed sleeps.

In the scene the TUI's verbs are on `PATH` as `tui <verb>` (`box exec <item> -- tui help`):

| Verb | What |
|---|---|
| `tui cwd <dir>` | (setup) the folder the TUI's shell starts in |
| `tui panes`, `tui pane '<title regex>'` | every pane, `<id> <title>`; the id of the first that matches (`gitview: files`, `gitview: diff`) |
| `tui read <pane> [source]` | a pane's text (`herdr pane read`; `visible` by default) |
| `tui until '<cond>' [secs]`, `tui herdr <args…>`, `tui log` | wait; herdr on this run's server; the server's and gitview's logs |

## Proof

Each scene's dir is `~/.cache/herdr-gitview-box/<item>/<run>/` (`BOX_PROOF_DIR` moves it): the
host makes and stamps it, and what the run wrote in the box is copied into its `box/` at the end.

- `.worktree-rev`: the worktree's commit, `(dirty)` with uncommitted changes (then `dirty.diff`);
  `versions.txt`: the image's herdr-app, herdr-core, Rust, nvim, git, OS; `scene.sh`.
- `box/run.log` (each part, the `FAIL` line), `box/clip.mp4`, `box/frames/`, `box/check.png`,
  `box/gitview-debug.log`.
- `app` also: `box/clip.webp`, `box/setup.png`, `box/end.png`, `box/app.log`.
- `tui` also: `box/screen.txt` (the last frame as text), `box/scene.tape` (the tape that ran),
  `box/vhs.log`, `box/herdr-server.log`; `frames/` is the clip at 4 fps.

`--run before` and `--run after` refuse a dirty worktree (`--allow-dirty` keeps the diff); any run
refuses an existing dir (`--replace`).

## How the box can fail, and what stops it

| Failure | What stops it |
|---|---|
| The code reaches the network | `--network none`; crates are built into the image, so builds are offline |
| The code changes the worktree | mounted read-only; the box works on a copy (`~/src`) |
| The code writes a host path | nothing of the host is mounted writable; proof comes out by `docker cp`, which copies links as links |
| A run name escapes the proof dir | one or two plain names (no `..`, not absolute), checked before anything changes; a run dir that is a link is refused |
| The proof says a commit the box didn't run | the commit is read once, and the box gets exactly the files `git status` sees |
| Two runs share the display or `~/src` | locks in the box (`display`, `src`): the second exits 75; a scene of either side takes both |
| An interrupted scene keeps running | the host stops the scene's process, which ends its part and its side (the app and the core, or the herdr server and VHS's client) |
| A TUI scene reaches the person's herdr | none is in the box; each run has its own herdr config dir, socket and server |
| The code escalates in the container | `--cap-drop ALL`, `no-new-privileges`, a process limit, uid 1000 |

## What's real and what isn't

- **Real:** the Herdr app's own Linux build, herdr-core, gitview's binary built from the worktree and
  its mods installed by `install.sh`, git, nvim, the X input path, the app's own rendering
  (software Vulkan, on the CPU), `herdr-app shot`. The herdr TUI's own Linux build with gitview's
  manifest (`herdr-plugin.toml`, which runs `bin/herdr-gitview`) from the worktree.
- **TUI, not quite:** gitview's binary is put in the plugin's `bin/` (what `herdr/install.sh`
  downloads in a real install); the terminal is VHS's (ttyd, xterm.js in headless Chromium), not
  Ghostty or iTerm, and it has no mouse: a TUI scene sends keys only.
- **Linux, not macOS:** Ctrl where macOS has ⌘ (`keys.json`'s `linux` section), Linux fonts, no macOS menus.
  macOS-only behaviour: `herdr-app/e2e/run.sh` on a Mac (trusted code only).
- **Not here:** a PR that adds a crate can't build (no network).
  Rebuild the image after `Cargo.lock` changes on `main`.
