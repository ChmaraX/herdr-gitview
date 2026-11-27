// Notes in "vs base" (the branch's diff since the merge-base): which diffs
// show a note's card, and where going to a note from the notes list leads.
import { world, reset } from "./stub.mjs";
import { test } from "node:test";
import assert from "node:assert/strict";
const { default: GitDiff } = await import("../mods/gitview-diff/main.js");
const { notesForView } = await import("../mods/gitview/shared.js");
const { jumpToNote } = await import("../mods/gitview/notesview.js");
const { FileList } = await import("../mods/gitview/filelist.js");

const BASE = { label: "origin/main", merge_base: "0123456789abcdef" };
const MOVED = { label: "origin/main", merge_base: "fedcba9876543210" };

// A diff pane on a "vs base" file, ready to take a note.
function branchPane(rows, selection = {}) {
  const v = new GitDiff();
  Object.assign(v, {
    view: { root: "/repo", on: null, path: "a.rs", section: "branch", cached: false, base: BASE },
    diff: { rows }, cursor: 0, anchor: null, ...selection,
    inPreview: () => false,
    composer: { set_value() {}, focus() {} },
    flash: { set(message) { assert.fail(message); } },
    focusHere() {},
  });
  return v;
}

test("a on removed lines of vs base saves a note on the old side with the base it was written against", () => {
  reset();
  const v = branchPane([{ k: "del", o: 7, n: null, m: "-old" }, { k: "del", o: 8, n: null, m: "-more" }], { cursor: 1, anchor: 0 });
  v.annotate();
  v.saveNote("Why remove this?", { notify() {} });
  const [note] = notesForView(v.notesKey(), v.view);
  assert.deepEqual([note.section, note.side, note.start, note.end, note.base, note.text], ["branch", "old", 7, 8, BASE, "Why remove this?"]);
});

test("cards: new-side notes show in uncommitted and vs base; removed-line ones where their old side is; staged ones not in vs base", () => {
  reset();
  world.shared["gitview.notes"] = { repo: [
    { file: "a", section: "changes", side: "new", text: "unstaged new" },
    { file: "a", section: "branch", side: "new", base: BASE, text: "branch new" },
    { file: "a", section: "changes", side: "old", text: "unstaged old" },
    { file: "a", section: "branch", side: "old", base: BASE, text: "branch old" },
    { file: "a", section: "staged", cached: true, side: "new", text: "staged" },
    { file: "a", section: "staged", cached: true, side: "old", text: "staged old" },
  ] };
  const texts = (view) => notesForView("repo", { path: "a", ...view }).map((n) => n.text);
  assert.deepEqual(texts({ section: "branch", base: BASE }), ["unstaged new", "branch new", "branch old"]);
  assert.deepEqual(texts({ section: "changes" }), ["unstaged new", "branch new", "unstaged old"]);
  assert.deepEqual(texts({ section: "conflicts" }), ["unstaged new", "branch new", "unstaged old"]);
  assert.deepEqual(texts({ section: "staged", cached: true }), ["staged", "staged old"]);
  // The merge-base moved (a rebase, the base merged in): the old numbers are
  // other lines now.
  assert.deepEqual(texts({ section: "branch", base: MOVED }), ["unstaged new", "branch new"]);
});

// The list as the panel has it loaded: `scope`'s status with `files` in
// their sections ({section: [path]}).
function listView(scope, files, base = BASE) {
  const sections = Object.entries(files).map(([id, paths]) => ({ id, title: id, cached: id === "staged", files: paths.map((path) => ({ path, kind: "modified", letter: "M" })) }));
  const work = new FileList({ scope, sections }, { root: "/repo", on: null, base: scope === "branch" ? base : null });
  work.rebuild(false);
  const seen = { flash: null, mode: null };
  return {
    seen, work,
    flash: { set(message) { seen.flash = message; } },
    setMode(mode, _cx, how) { seen.mode = { mode, section: how.row.section.id, line: how.line }; },
  };
}

test("go to a note: an uncommitted new-side note opens in vs base when that's the loaded list", () => {
  const v = listView("branch", { branch: ["a"] });
  jumpToNote(v, { file: "a", section: "changes", side: "new", end: 4 }, {});
  assert.deepEqual(v.seen.mode, { mode: "files", section: "branch", line: 4 });
});

test("go to a note: in uncommitted a vs-base note opens on the unstaged or conflicted file, never the staged one", () => {
  const note = { file: "a", section: "branch", side: "new", base: BASE, end: 4 };
  let v = listView("worktree", { staged: ["a"], changes: ["a"] });
  jumpToNote(v, note, {});
  assert.equal(v.seen.mode.section, "changes");
  v = listView("worktree", { conflicts: ["a"], staged: ["a"] });
  jumpToNote(v, note, {});
  assert.equal(v.seen.mode.section, "conflicts");
});

test("go to a note: a removed-line note opens at its old-side line", () => {
  const v = listView("branch", { branch: ["a"] });
  jumpToNote(v, { file: "a", section: "branch", side: "old", base: BASE, end: 7 }, {});
  assert.deepEqual(v.seen.mode, { mode: "files", section: "branch", line: { o: 7 } });
});

test("go to a note: in uncommitted, a note vs base shows says the way there and opens nothing", () => {
  // Committed since: no uncommitted change holds the note's line now.
  let v = listView("worktree", {});
  jumpToNote(v, { file: "a", section: "changes", side: "new", end: 4 }, {});
  assert.equal(v.seen.flash, "it's in vs base: esc, then w");
  // Removed lines of the branch's diff, with the file changed again.
  v = listView("worktree", { changes: ["a"] });
  jumpToNote(v, { file: "a", section: "branch", side: "old", base: BASE, end: 4 }, {});
  assert.equal(v.seen.flash, "it's in vs base: esc, then w");
  assert.equal(v.seen.mode, null);
});

test("go to a note: in vs base, a staged note says the way to uncommitted and opens nothing", () => {
  const v = listView("branch", { branch: ["a"] });
  jumpToNote(v, { file: "a", section: "staged", cached: true, end: 4 }, {});
  assert.equal(v.seen.flash, "it's in uncommitted: esc, then w");
  assert.equal(v.seen.mode, null);
});

test("go to a note: a removed-line note of a merge-base that moved has no place left, and says so", () => {
  const v = listView("branch", { branch: ["a"] }, MOVED);
  jumpToNote(v, { file: "a", section: "branch", side: "old", base: BASE, end: 4 }, {});
  assert.equal(v.seen.flash, "a: the note's lines aren't in this diff now");
  assert.equal(v.seen.mode, null);
});

test("go to a note: when the loaded scope is the one that shows the note and the file has no changes there, it says so", () => {
  let v = listView("branch", {});
  jumpToNote(v, { file: "a", section: "changes", side: "new", end: 4 }, {});
  assert.equal(v.seen.flash, "a has no changes now");
  v = listView("worktree", {});
  jumpToNote(v, { file: "a", section: "staged", cached: true, end: 4 }, {});
  assert.equal(v.seen.flash, "a has no changes now");
});
