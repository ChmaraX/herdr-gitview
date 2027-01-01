// The list's selection rules (filelist.js): where staging moves on to, which
// row stays selected when a new status comes, and J/K's next file.
import "./stub.mjs";
import { test } from "node:test";
import assert from "node:assert/strict";
const { FileList } = await import("../mods/gitview/filelist.js");

const f = (path) => ({ path, kind: "modified", letter: "M", add: 1, del: 1, rev: `rev-${path}` });
const status = (changes, staged = []) => ({
  sections: [
    { id: "changes", title: "Changes", files: changes.map(f) },
    { id: "staged", title: "Staged", cached: true, files: staged.map(f) },
  ].filter((s) => s.files.length),
});
const WHERE = { root: "/r", on: null, base: null };
const list = (st, tree = false) => {
  const l = new FileList(st, WHERE);
  l.rebuild(tree);
  return l;
};
const sel = (l) => l.row()?.key ?? null;

// Staging `what` (a file or "folder/") with s: the row it moves on to.
const next = (l, what) => {
  const row = l.find(what);
  return l.nextUnstaged(row.section.id, l.filesOf(row))?.key ?? null;
};

test("staging moves on to the next unstaged file, else the one before, never into Staged", () => {
  const l = list(status(["a.rs", "b.rs", "c.rs"], ["z.rs"]));
  assert.equal(next(l, "a.rs"), "changes:b.rs");
  assert.equal(next(l, "c.rs"), "changes:b.rs");
  assert.equal(next(list(status(["a.rs"], ["z.rs"])), "a.rs"), null);
});

test("staging in tree mode: a folder's only file, or the whole folder, skips no file", () => {
  assert.equal(next(list(status(["x/one.rs", "y.rs", "z.rs"]), true), "x/one.rs"), "changes:y.rs");
  const l = list(status(["a/1.rs", "a/2.rs", "b/1.rs"], ["z.rs"]), true);
  l.toggleFold(l.find("b/")); // the next file is in a folded folder: unfolded, as J does
  assert.equal(next(l, "a/"), "changes:b/1.rs");
});

test("staging the last conflict goes on to the changes", () => {
  const l = list({ sections: [{ id: "conflicts", title: "Merge conflicts", files: [f("m.rs")] }, ...status(["a.rs"]).sections] });
  assert.equal(next(l, "m.rs"), "changes:a.rs");
});

test("staged by someone else (an agent's git add), or the last one: the file stays selected, in Staged", () => {
  const l = list(status(["a.rs", "b.rs"]));
  l.select(l.find("a.rs"));
  l.update(status(["b.rs"], ["a.rs"]), WHERE);
  assert.equal(sel(l), "staged:a.rs");
});

test("a file that went (discarded): the file now where it was, else the last one", () => {
  const l = list(status(["a.rs", "b.rs", "c.rs"]));
  l.select(l.find("b.rs"));
  l.update(status(["a.rs", "c.rs"]), WHERE);
  assert.equal(sel(l), "changes:c.rs");
  l.update(status(["a.rs"]), WHERE);
  assert.equal(sel(l), "changes:a.rs");
  l.update(status([]), WHERE);
  assert.equal(sel(l), null);
});

test("the last unstaged file discarded: the one before it, not a staged one", () => {
  const l = list(status(["a.rs", "b.rs"], ["z.rs"]));
  l.select(l.find("b.rs"));
  l.update(status(["a.rs"], ["z.rs"]), WHERE);
  assert.equal(sel(l), "changes:a.rs");
});

test("a folder unstaged (tree mode): the next staged one", () => {
  const l = list(status(["x.rs"], ["a/1.rs", "b/1.rs"]), true);
  l.select(l.find("a/"));
  l.update(status(["a/1.rs", "x.rs"], ["b/1.rs"]), WHERE);
  assert.equal(sel(l), "d:staged:b/");
});

test("a partly staged file: each section's row is its own (findFile by section)", () => {
  const l = list(status(["a.rs"], ["a.rs"]));
  assert.equal(l.findFile("a.rs", "changes").key, "changes:a.rs");
  assert.equal(l.findFile("a.rs", "staged").key, "staged:a.rs");
});

test("J on the last file is null (the pane says \"last file\"), K on the first too", () => {
  const l = list(status(["a.rs", "b.rs"]));
  const view = (p) => l.viewFor(l.find(p));
  assert.equal(l.stepFile(view("a.rs"), 1).key, "changes:b.rs");
  assert.equal(l.stepFile(view("b.rs"), 1), null);
  assert.equal(l.stepFile(view("a.rs"), -1), null);
});

test("J goes on across sections, in the order the list shows", () => {
  const l = list(status(["c.rs"], ["a.rs"]));
  assert.equal(l.stepFile(l.viewFor(l.find("in:changes:c.rs")), 1).key, "staged:a.rs");
});

test("J into a folded folder (tree mode) unfolds it and selects the file", () => {
  const l = list(status(["src/x.rs", "src/y.rs", "z.rs"]), true);
  l.toggleFold(l.find("src/"));
  assert.equal(l.rows.some((r) => r.key === "changes:src/x.rs"), false);
  const first = l.stepFile({ path: "z.rs", section: "changes" }, -1);
  assert.equal(first.key, "changes:src/y.rs");
  assert.ok(l.rows.includes(first));
});

// The header's "+A −D" (v1's rule: one entry per section, binary adds nothing).
test("line totals count a file in both sections twice and skip binary files", async () => {
  const { lineTotals } = await import("../mods/gitview/model.js");
  const sections = [
    { id: "staged", files: [{ path: "a.rs", add: 3, del: 1 }, { path: "logo.png", add: null, del: null }] },
    { id: "changes", files: [{ path: "a.rs", add: 2, del: 0 }, { path: "b.rs", add: 0, del: 4 }] },
  ];
  assert.deepEqual(lineTotals(sections), { add: 5, del: 5 });
  assert.deepEqual(lineTotals([{ id: "changes", files: [{ path: "x.bin" }] }]), { add: 0, del: 0 });
  assert.deepEqual(lineTotals(undefined), { add: 0, del: 0 });
});
