# herdr-gitview

A git view for the [Herdr](https://herdr.dev) desktop app: it takes over the Changes panel with a list of the
repo's changed files, opens a syntax-highlighted diff in a pane beside it, stages, discards and commits, keeps
review notes for agents, and turns the diff pane into nvim on `Enter`. The same engine also runs as a plugin for
the herdr TUI ([TUI.md](TUI.md)). What it does for a user: [README.md](README.md).

## Where things are

| Path | What it is |
|---|---|
| `src/` | The `herdr-gitview` binary (Rust): the git engine (`git.rs`, `remote.rs`), `json <op>` for the app's mods (`appjson.rs`), `app-setup` (keys and layout, `appsetup.rs`), and the TUI panes (`list/`, `preview/`) |
| `herdr-app/mods/` | The app mods (JavaScript, Herdr's GPUI mod API): `gitview` the file list, `gitview-diff` the diff pane, and `gitview-tab`, `-sidebar`, `-agents`, `-ask`, `-keys`, `-mark`, `-tracing`. Shared files are symlinks; `install.sh` copies them |
| `herdr-app/install.sh` | The app install from a checkout: the binary, the mods, the keys (`keys.json`, `keys.linux.json`), the Changes slot |
| `herdr-app/RECIPE.md` | How the mods are built and what each one draws |
| `herdr-app/test/` | The mods' unit tests (`node --test`) |
| `herdr-app/e2e/` | The real-app e2e on macOS (`run.sh`, `lib.sh`): a private, hidden app |
| `tests/` | The engine's tests (`cargo test`): real git repos, a fake `herdr`, a real headless nvim |
| `tests/box/` | The test box (Docker, Linux): the real app and the herdr TUI with this checkout's gitview, offline ([README](tests/box/README.md)) |
| `herdr/`, `herdr-plugin.toml` | The herdr TUI plugin's launcher |

The mods draw and the binary does the git: every git call and file read goes through `herdr-gitview json <op>`,
which runs on this machine or, for a space on another machine, through `hc exec`. The mods talk to each other only
through shared state (`herdr-app/mods/gitview/shared.js` documents every key).

## What belongs here
- **Reviewing and committing what an agent changed**, inside Herdr. Not a general git client: no rebase, merge or
  branch management.
- **Git logic lives in the Rust engine**, once, for the app and the TUI. A mod never runs git itself.
- **Local and remote repos behave the same.** A change to how files or git are read covers `remote.rs` too.
- macOS and Linux. Platform differences stay in few places (the keys files, `install.sh`).

## How to work here
- `cargo build`; `herdr-app/install.sh` installs this checkout into your running app.
- Conventional commits (`fix(gitview): …`, `feat(git): …`): release-please makes the changelog from them.
- A new shared mod file is one real file plus symlinks in the mods that use it.

## How to verify a change
1. What CI checks: `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings`, `cargo test`. Also
   `node --test herdr-app/test/*.test.mjs`. In the box: `tests/box/box typecheck <item>`, `tests/box/box test <item>`.
2. The way a user meets it: a scene in the test box, `tests/box/box scene <item> <scene.sh> --run <name>`
   ([tests/box/README.md](tests/box/README.md)). It must fail on `main` and pass on your branch. Run code you
   didn't write in the box, never on your machine.
3. Pick the scene's side, its `# side:` line (`tests/box/box sides`): `app` for the Herdr app's Changes panel
   (`herdr-app/mods/`; example [unstage-one-file.sh](tests/box/scenes/unstage-one-file.sh)), `tui` for the herdr
   TUI's gitview panes (`src/list/`, `src/preview/`, `src/orchestrate.rs`; example
   [branch-scope-untracked.sh](tests/box/scenes/branch-scope-untracked.sh)). An engine fix (`src/git.rs`,
   `src/remote.rs`) shows on both: pick the side the issue names.
4. New tests are end-to-end: the engine through its real binary and real git repos, the app or TUI through a scene.

## Pull requests
Use the [pull-request](.agents/skills/pull-request/SKILL.md) skill every time you open a pull request or write its
description: the sections, and the before/after proof from `box scene`.
