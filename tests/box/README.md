# The test box

The real Herdr app (its Linux release) and herdr-core, with gitview installed from a worktree by
`herdr-app/install.sh`, on a virtual display in a Docker container, plus the Rust toolchain with
every crate of `Cargo.lock` already built. It drives the app with real mouse and keyboard input
and films it, without touching your screen, focus, keyboard or pointer. It has no network and no
credentials, and the worktree is mounted read-only, so **code from someone else's PR runs here,
never on your machine**.

```sh
tests/box/box build                       # once (about 5 min): pinned herdr-app, herdr-core, Rust, crates
tests/box/box up pr-41 ../worktrees/41    # a box for a worktree (copied in; read-only)
tests/box/box test pr-41                  # cargo test + the mods' node tests (about 1.5 min)
tests/box/box typecheck pr-41             # what CI checks first: cargo fmt --check, clippy -D warnings
tests/box/box scene pr-41 tests/box/scenes/unstage-one-file.sh --run before
tests/box/box exec pr-41 -- git log -1    # anything, in the box's copy of the worktree (~/src)
tests/box/box down pr-41
```

`tests/box/box --help` lists every command. `sync` copies the worktree in again; `test`,
`typecheck` and `scene` do it themselves. A failing test prints one line
`✖ <binary>::<test> (<ms>)` (a node test: `✖ <name> (<ms>)`); the end line counts them. A verb
that finds the box busy with another run exits **75** and changes nothing.

## The scene

`box scene` is the one check and the one proof. It builds gitview from the worktree
(`cargo build --release`, offline), starts a fresh app, installs gitview into it, then runs the
scene's parts and ends the app. It prints `scene: <dir> (exit N)`: 0 the check passed, 1 the
check's `FAIL`, 3 the run broke (the build, the app, setup or play), 130 interrupted.

A scene is a bash script run in the box as `scene.sh setup|play|check|crop`
([scenes/unstage-one-file.sh](scenes/unstage-one-file.sh) is the example):

- `setup`: builds the state, not filmed: a scratch repo, `app space <repo>`, `app changes`, waits.
- `play`: what the person does, filmed at 12 fps from the app's own frames, the cursor drawn in.
  Empty: nothing is filmed, and the proof is the check's output.
- `check`: reads the real state after play: `FAIL <what the person sees that's wrong>` and exit 1,
  or exit 0.
- `crop` (optional): `width:height:x:y` of the region to film, in window px (the window is 1280×820).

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

## Proof

Each scene's dir is `~/.cache/herdr-gitview-box/<item>/<run>/` (`BOX_PROOF_DIR` moves it): the
host makes and stamps it, and what the run wrote in the box is copied into its `box/` at the end.

- `.worktree-rev`: the worktree's commit, `(dirty)` with uncommitted changes (then `dirty.diff`);
  `versions.txt`: the image's herdr-app, herdr-core, Rust, nvim, git, OS; `scene.sh`.
- `box/run.log` (each part, the `FAIL` line), `box/clip.mp4` and `clip.webp`, `box/frames/`,
  `box/setup.png`, `box/check.png`, `box/app.log`, `box/gitview-debug.log`.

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
| Two runs share the display or `~/src` | locks in the box (`display`, `src`): the second exits 75 |
| An interrupted scene keeps running | the host stops the scene's process, which ends its part, the app and the core |
| The code escalates in the container | `--cap-drop ALL`, `no-new-privileges`, a process limit, uid 1000 |

## What's real and what isn't

- **Real:** the Herdr app's own Linux build, herdr-core, gitview's binary built from the worktree and
  its mods installed by `install.sh`, git, nvim, the X input path, the app's own rendering
  (software Vulkan, on the CPU), `herdr-app shot`.
- **Linux, not macOS:** Ctrl where macOS has ⌘ (`keys.linux.json`), Linux fonts, no macOS menus.
  macOS-only behaviour: `herdr-app/e2e/run.sh` on a Mac (trusted code only).
- **Not here:** the herdr TUI plugin (`TUI.md`); a PR that adds a crate can't build (no network).
  Rebuild the image after `Cargo.lock` changes on `main`.
