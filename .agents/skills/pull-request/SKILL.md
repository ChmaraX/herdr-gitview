---
name: pull-request
description: How to open a pull request in herdr-gitview and write its description, with before/after proof from the
  test box (`box scene`). Use every time you open a PR, push to a branch that has one, or write or change a PR's
  title or description.
---

# Pull request

## Before you open it
- `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings` and `cargo test` pass (CI runs them), and
  `node --test herdr-app/test/*.test.mjs` when you changed a mod. In the box: `tests/box/box typecheck <item>` and
  `tests/box/box test <item>`.
- The title is a Conventional Commit, under 72 characters: `fix(gitview): …`, `feat(git): …`. The changelog and the
  version come from it.
- In the description, `Fixes #<n>` for an issue it closes.

## The description
Use these sections, and only these. Keep it under about 400 words, not counting the diagram. The diff has the details.

### What
Describe in a few short sentences what changes, not how the code does it. Make it easy to read and understand.
Write in ASD-STE100 Simplified Technical English.

### Why
Explain why this change was made and why it's beneficial. Try to explain it with an actual user example: before,
the user did this and got this error; now the user does this and gets this, and that's good because...
Or: before, a large diff took 2 s to show; now it takes 300 ms.

### Visual
Try to add one visual artifact, whichever suits the change best:
- a Mermaid diagram (state, flow, hierarchy, whatever fits best);
- a before/after chart if the change is about a difference in speed, size and so on;
- a screenshot if it relates to what the user sees;
- anything else that would be absolutely useful in that specific case.

### Verification & proof
Verify the change at runtime, on the most faithful reproduction there is: the test box, the real Herdr app with
gitview built from the change.

The output is a before/after artifact: a screenshot if the change is simple, otherwise a video. What matters is to
show how it behaves from the user's point of view, so anyone watching sees the exact problem before and the result
after. Write one line above each image or video saying what to look at.

Never attach a video that only shows a terminal running scripts. If the change has no runtime effect (a refactor,
types, CI), say how it was checked.

- One artifact: a video, or a before/after image or table, not several. List tests one line each, with no commands.
- One-off scripts and scenes made for the proof aren't part of the PR.
- Never show a password, sign-in link or secret key in the description, a screenshot or a video. PR attachments are
  public.

## Making the before/after
One scene, run twice with `box scene` ([tests/box/README.md](../../../tests/box/README.md), "The scene"): on `main`
it must fail on the bug's `FAIL` line, on your branch it must pass. Write the scene outside the worktree (it's
proof, not part of the PR), with `setup`, `play`, `check` and `crop`. Commit first: the box copies the committed
state.

Its first lines name its side, where the user meets the change (`tests/box/box sides`):
- `# side: app`: the Herdr app's Changes panel (`herdr-app/mods/`). `play` clicks and types with `app <verb>`.
  Example: [unstage-one-file.sh](../../../tests/box/scenes/unstage-one-file.sh).
- `# side: tui`: the herdr TUI plugin (`src/list/`, `src/preview/`, `src/orchestrate.rs`). `play` prints VHS
  keys; `check` reads `$SCENE_SCREEN` and `tui read`. Example:
  [branch-scope-untracked.sh](../../../tests/box/scenes/branch-scope-untracked.sh).
- A change in the shared engine (`src/git.rs`, `src/remote.rs`) shows on both: use the side the issue names.

```sh
tests/box/box build                                     # once, and after Cargo.lock changes on main
git worktree add --detach ../gv-main origin/main
tests/box/box up pr-main ../gv-main
tests/box/box scene pr-main ~/scenes/my-fix.sh --run before    # scene: …/pr-main/before (exit 1)
tests/box/box up pr-mine .
tests/box/box scene pr-mine ~/scenes/my-fix.sh --run after     # scene: …/pr-mine/after (exit 0)
tests/box/box down pr-main; tests/box/box down pr-mine; git worktree remove ../gv-main
```

Look at both clips (`<dir>/box/clip.mp4`, or the frames in `<dir>/box/frames/`) before you attach them: the bug
must show in the first and be gone in the second. Before and after that look the same are a finding, not proof:
check that the scene drives the path you changed. Then attach the two clips, each with its alt text, and put them in
the body under "Verification & proof" (`gh` rewrites the local paths to the uploaded URLs):

```sh
cp ~/.cache/herdr-gitview-box/pr-main/before/box/clip.mp4 ./before.mp4
cp ~/.cache/herdr-gitview-box/pr-mine/after/box/clip.mp4 ./after.mp4
gh pr create --title "fix(gitview): …" --body-file body.md \
  --attach './before.mp4#Before: …' --attach './after.mp4#After: …'
# (an open PR: gh pr edit --body-file body.md --attach …)
```

If some uploads fail, `gh` exits non-zero but keeps the ones that worked: attach the missing ones again.

The `tui` side films a terminal, but it is the product's own UI (the herdr TUI with gitview), not a terminal
running scripts.

No Docker: on macOS, `herdr-app/e2e/run.sh` drives a private, hidden app and saves screenshots (trusted code only).
