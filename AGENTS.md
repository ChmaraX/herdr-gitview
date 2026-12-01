# herdr-gitview

A git view for the [Herdr](https://herdr.dev) desktop app: it takes over the Changes panel with a list of the
repo's changed files, opens a syntax-highlighted diff in a pane beside it, stages, discards and commits, keeps
review notes for agents, and turns the diff pane into nvim on `Enter`. What it does for a user: [README.md](README.md).

It has two sides, served by one Rust engine (`herdr-gitview`):
- **The Herdr app mods** (`herdr-app/`): the Changes panel and the diff pane. Recipe: [herdr-app/RECIPE.md](herdr-app/RECIPE.md).
- **The TUI**: a herdr plugin (`herdr-plugin.toml`), the gitview panes. User guide: [TUI.md](TUI.md).

## Where things are

- `src/`: the `herdr-gitview` binary (Rust): the git engine (`git.rs`, `remote.rs`), `json <op>` for the app's
  mods (`appjson.rs`), `app-setup` (keys and layout, `appsetup.rs`), and the TUI panes (`list/`, `preview/`).
- `herdr-app/mods/`: the app mods (JavaScript, Herdr's mod API): `gitview` the file list, `gitview-diff` the diff
  pane, and `gitview-tab`, `-sidebar`, `-agents`, `-ask`, `-keys`, `-mark`, `-tracing`. Shared files are symlinks;
  `install.sh` copies them. `herdr-app/test/`: their unit tests (`node --test`).
- `herdr-app/install.sh`: the app install from a checkout. `herdr-app/e2e/`: the real app on a Mac.
- `tests/`: the engine's tests (`cargo test`): real git repos, a fake `herdr`, a real headless nvim.
- `tests/box/`: the test box (Docker, Linux, offline): the real Herdr app or the real herdr TUI with this
  checkout's gitview.
- `herdr/`, `herdr-plugin.toml`: the herdr TUI plugin's launcher.

The mods draw and the binary does the git: every git call and file read goes through `herdr-gitview json <op>`,
which runs on this machine or, for a space on another machine, through `hc exec`. The mods talk to each other only
through shared state (`herdr-app/mods/gitview/shared.js` documents every key).

## What belongs here

- Reviewing and committing what an agent changed, inside Herdr. Not a general git client: no rebase, merge or
  branch management.
- Git logic lives in the Rust engine, once, for the app and the TUI. A mod never runs git itself.
- Local and remote repos behave the same. A change to how files or git are read covers `remote.rs` too.
- macOS and Linux. Platform differences stay in few places (the keys files, `install.sh`).

## How to work here

- `cargo build`; `herdr-app/install.sh` installs this checkout into your running app.
- A new shared mod file is one real file plus symlinks in the mods that use it.
- Conventional Commits for commits and PR titles: release-please makes the changelog and the version from them.

## How to verify a change

```sh
cargo fmt --check && cargo clippy --all-targets -- -D warnings && cargo test
node --test herdr-app/test/*.test.mjs
tests/box/box scene <item> <scene.sh> --run after   # what the user sees, in the real Herdr
```

- What the user sees: write a scene and run it with `box scene` ([tests/box/README.md](tests/box/README.md)).
  It starts a fresh copy of the real Herdr with this checkout, films it and checks it. It must fail on `main` and
  pass on your branch.
- Pick the scene's side with its `# side: app|tui` line: the side where the user meets the change
  (the pull-request skill lists what belongs to each).
- Code you didn't write (someone else's PR, a fork) runs only in the box: `box test`, `box typecheck`,
  `box scene`. The box has no network and mounts the worktree read-only.
- New tests check what a user sees, end to end. A bug fix gets a regression test only where the scene and the
  existing tests leave a gap.
- Without Docker: `herdr-app/e2e/run.sh` drives a private, hidden app on a Mac (trusted code only).

## Pull requests

Follow the [pull-request skill](.agents/skills/pull-request/SKILL.md) every time you open a PR or write its text:
the sections, and the before/after proof from `box scene`.
