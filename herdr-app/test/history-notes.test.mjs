import { world, reset } from "./stub.mjs";
import { test } from "node:test";
import assert from "node:assert/strict";
const { default: GitDiff } = await import("../mods/gitview-diff/main.js");
const { notesForView } = await import("../mods/gitview/shared.js");
const { sendNotes } = await import("../mods/gitview/actions.js");
const { displayRows, noteRange } = await import("../mods/gitview-diff/diffview.js");
const { jumpToNote } = await import("../mods/gitview/notesview.js");
const { MODES } = await import("../mods/gitview/modes.js");
const { FileList } = await import("../mods/gitview/filelist.js");

test("historical questions retain their revision and selected snippet", () => {
  reset();
  const v = new GitDiff();
  Object.assign(v, {
    view: { root: "/repo", on: null, path: "a.rs", section: "commit", commit: "abc123" },
    diff: { rows: [{ k: "ins", n: 12, m: "+new code" }] },
    cursor: 0, anchor: null,
    inPreview: () => false,
    composer: { set_value() {}, focus() {} },
    flash: { set(message) { assert.fail(message); } },
    focusHere() {},
  });
  v.annotate();
  v.saveNote("Why this change?", { notify() {} });
  const [note] = world.shared["gitview.notes"][":/repo"];
  assert.equal(note.commit, "abc123");
  assert.equal(note.start, 12);
  assert.equal(note.side, "new");
  assert.equal(note.snippet, "+new code\n");
});

test("sending hands the engine where each note was written and its side, not our id", async () => {
  reset();
  world.shared["gitview.notes"] = { ":/repo": [
    { id: "x1", file: "a.rs", section: "commit", cached: false, commit: "abc123", side: "old", start: 2, end: 3, snippet: "-gone\n", text: "why?" },
    { id: "x2", file: "b.rs", section: "changes", start: 1, end: 1, snippet: "", text: "ok" },
  ] };
  world.readTextFile = async () => JSON.stringify({ bin: "gitview-test" });
  let sent;
  world.exec = async (_bin, args) => {
    sent = JSON.parse(args.at(-1));
    return { code: 0, stdout: JSON.stringify({ message: "m" }) };
  };
  assert.equal(await sendNotes(":/repo", null), true);
  assert.deepEqual(sent, [
    { file: "a.rs", section: "commit", cached: false, commit: "abc123", side: "old", start: 2, end: 3, snippet: "-gone\n", text: "why?" },
    { file: "b.rs", section: "changes", cached: false, start: 1, end: 1, snippet: "", text: "ok" },
  ]);
});

test("notes stay on their commit and working-tree side", () => {
  reset();
  world.shared["gitview.notes"] = { repo: [
    { file: "a", commit: "abc", text: "historical" },
    { file: "a", commit: "def", text: "other commit" },
    { file: "a", text: "unstaged" },
    { file: "a", cached: true, text: "staged" },
    { file: "b", commit: "abc", text: "other file" },
  ] };
  const texts = (view) => notesForView("repo", { path: "a", ...view }).map(n => n.text);
  assert.deepEqual(texts({ commit: "abc" }), ["historical"]);
  assert.deepEqual(texts({}), ["unstaged"]);
  assert.deepEqual(texts({ cached: true }), ["staged"]);
  // "vs base" ends at the file on disk too: the unstaged note's place.
  assert.deepEqual(texts({ section: "branch" }), ["unstaged"]);
});

for (const deletedFile of [true, false]) {
  test(`saved deletion-only notes stay on the old side (${deletedFile ? "deleted file" : "mixed diff"})`, () => {
    reset();
    const rows = [
      { k: "del", o: 2, n: null, m: "-old" },
      { k: "del", o: 3, n: null, m: "-more" },
      ...(deletedFile ? [] : [{ k: "ins", o: null, n: 3, m: "+replacement" }]),
    ];
    const v = new GitDiff();
    Object.assign(v, {
      view: { root: "/repo", path: "gone.rs", section: "commit", commit: "abc123" },
      diff: { rows }, cursor: 1, anchor: 0,
      inPreview: () => false,
      composer: { set_value() {}, focus() {} },
      focusHere() {},
    });
    v.annotate();
    v.saveNote("Why remove this?", { notify() {} });
    const [note] = notesForView(v.notesKey(), v.view);
    assert.equal(note.side, "old");
    assert.equal(note.start, 2);
    assert.equal(note.end, 3);
    const display = displayRows(v.diff, [note], null);
    const at = display.findIndex(item => item.note);
    assert.equal(display[at - 1].index, 1);
    assert.equal(display.filter(item => item.note).length, 1);
  });
}

test("mixed selections use only new-side coordinates, not old-side maxima", () => {
  const range = noteRange({ rows: [
    { k: "del", o: 100, n: null },
    { k: "ins", o: null, n: 2 },
  ] }, 0, 1);
  assert.deepEqual(range, { side: "new", start: 2, end: 2, snippet: "" });
});

test("a historical note opens its saved commit, not the working file", async () => {
  reset();
  world.readTextFile = async () => JSON.stringify({ bin: "gitview-test" });
  const calls = [];
  world.exec = async (_bin, args) => {
    calls.push(args);
    return { code: 0, stdout: JSON.stringify({ files: [
      { path: "first.rs", status: "M" },
      { path: "dir/saved.rs", status: "M" },
    ] }) };
  };
  const cx = {};
  let selected, loading;
  const v = {
    work: {
      where: { root: "/repo", on: "remote" },
      findFile() { assert.fail("historical navigation must not search current changes"); },
    },
    // As Loads.run: starts the work, returns nothing.
    loads: { run: (_cx, _what, work) => { loading = work(cx); } },
    within: (_tv, fn) => fn(), // the one tab's gitview (tabs.js)
    scroll: { top: 100 },
    flash: { set(message) { assert.fail(message); } },
    setMode(mode, cx, how) {
      assert.equal(mode, "commit");
      this.mode = mode;
      MODES[mode].enter(this, cx, how);
    },
    select(row, _cx, { line }) {
      this.commitFiles.select(row);
      selected = this.commitFiles.viewFor(row, line);
    },
  };
  jumpToNote(v, { file: "dir/saved.rs", commit: "abc123456", side: "old", end: 3 }, cx);
  await loading;
  assert.equal(calls.length, 1);
  assert.deepEqual(calls[0].slice(-8), ["commit-files", "--repo", "/repo", "--root", "--sha", "abc123456", "--on", "remote"]);
  assert.equal(selected.path, "dir/saved.rs");
  assert.equal(selected.commit, "abc123456");
  assert.deepEqual(selected.line, { o: 3 });
});

test("working-tree notes still select files mode on the saved section", () => {
  const cx = {};
  const work = new FileList({ scope: "worktree", sections: [
    { id: "staged", title: "Staged", cached: true, files: [{ path: "a", kind: "modified" }] },
    { id: "changes", title: "Changes", files: [{ path: "a", kind: "modified" }] },
  ] }, { root: "/repo", on: null, base: null });
  work.rebuild(false);
  let opened;
  jumpToNote({ work, setMode: (mode, context, how) => { opened = [mode, context, how.row.section.id, how.line]; } }, { file: "a", cached: true, end: 4 }, cx);
  assert.deepEqual(opened, ["files", cx, "staged", 4]);
});

test("loading a note's diff reveals the saved old-side line", async () => {
  reset();
  const rows = [{ k: "ctx", o: 1, n: 1 }, { k: "del", o: 3, n: null }, { k: "ins", o: null, n: 3 }];
  world.readTextFile = async () => JSON.stringify({ bin: "gitview-test" });
  world.exec = async () => ({ code: 0, stdout: JSON.stringify({ rows }) });
  const v = new GitDiff();
  let loading;
  Object.assign(v, {
    view: { root: "/repo", path: "a", section: "commit", commit: "abc" },
    loads: { latest(_cx, _what, work) { loading = work(); } },
    publishCursor() {}, resetScroll() {}, anchor: null,
  });
  v.loadDiff({}, { keep: false, line: { o: 3 } });
  await loading;
  assert.equal(v.cursor, 1);
  assert.deepEqual(v.pendingReveal, { row: 1, center: true });
});
