// `/` in the changed files: filters them by path as you type.
import { reset } from "./stub.mjs";
import { test } from "node:test";
import assert from "node:assert/strict";
const { FileList } = await import("../mods/gitview/filelist.js");
const { handleKey } = await import("../mods/gitview/keys.js");
const { keyEvent } = await import("../mods/gitview/modkit.js");
const { commitLabel } = await import("../mods/gitview/modes.js");

const file = (path) => ({ path, letter: "M", kind: "modified", add: 1, del: 0 });
const status = () => ({ sections: [
  { id: "staged", title: "Staged", cached: true, files: [file("src/app.js")] },
  { id: "changes", title: "Changes", cached: false, files: [file("README.md"), file("src/app.js"), file("src/ui/list.js")] },
] });

function list(tree = false) {
  reset();
  const work = new FileList(status(), { root: "/r", on: null });
  work.rebuild(tree);
  const v = {
    mode: "files", scope: "worktree", work, shown: [], list: () => work, reveal() {}, setMode(m) { this.mode = m; },
    shownRow: () => work.findFile("README.md"),
    select(row) { work.select(row); this.shown.push(row.file?.path); }, move(d) { this.select(work.step(d)); },
    rowAction(op) { this.did = op; },
  };
  v.type = (...keys) => keys.map((k) => handleKey(v, keyEvent(k), {}));
  v.paths = () => work.rows.filter((r) => r.kind === "file").map((r) => r.file.path);
  return v;
}

test("/ filters the files as you type; keys are text; enter shows the found one", () => {
  const v = list();
  v.work.select(v.work.findFile("README.md"));
  v.type("/", ..."src");
  assert.deepEqual(v.paths(), ["src/app.js", "src/app.js", "src/ui/list.js"]);
  assert.equal(v.did, undefined); // `s` typed, not staged
  v.type("space", ..."LIST");
  assert.deepEqual(v.paths(), ["src/ui/list.js"]);
  assert.deepEqual(v.shown, []); // no diff loaded per key
  v.type("enter");
  assert.deepEqual(v.shown, ["src/ui/list.js"]);
  v.type("s");
  assert.equal(v.did, "stage"); // the keys are the view's again
});

test("/ opens the search by what the key types: shift-7 on a German keyboard", () => {
  const v = list();
  handleKey(v, { key: "7", key_char: "/", modifiers: { shift: true } }, {});
  v.type(..."list");
  assert.deepEqual(v.paths(), ["src/ui/list.js"]);
});

test("a section or a folder stands for the files it lists, and J / K follow them", () => {
  const v = list();
  v.type("/", ..."app", "enter");
  const header = v.work.rows.find((r) => r.kind === "header" && r.section.id === "changes");
  assert.deepEqual(v.work.filesOf(header), ["src/app.js"]);
  assert.equal(v.work.files(), 4); // the panel's totals stay the repo's
  const first = v.work.viewFor(v.work.rows.find((r) => r.kind === "file"));
  assert.equal(v.work.stepFile(first, 1).section.id, "changes");
  assert.equal(v.work.stepFile(v.work.viewFor(v.work.stepFile(first, 1)), 1), null);
});

test("esc shows every file again, on the one whose diff shows; a refresh keeps the filter", () => {
  const v = list();
  v.type("/", ..."list");
  v.work.update(status(), v.work.where);
  assert.deepEqual(v.paths(), ["src/ui/list.js"]);
  v.type("escape");
  assert.equal(v.paths().length, 4);
  assert.equal(v.work.row().file.path, "README.md");
  assert.deepEqual(v.type("escape"), [false]); // no search: esc is the app's, as before
});

test("tree mode: a match inside a folded folder shows", () => {
  const v = list(true);
  v.work.toggleFold(v.work.rows.find((r) => r.kind === "dir" && r.section.id === "changes"));
  assert.equal(v.paths().includes("src/ui/list.js"), false);
  v.type("/", ..."list");
  assert.deepEqual(v.paths(), ["src/ui/list.js"]);
});

test("the commit button counts what the commit takes while a filter hides files", () => {
  const v = list();
  const label = (width = 400) => commitLabel(Object.assign(v, { width }));
  const [staged, changes] = status().sections;
  const conflicts = { id: "conflicts", title: "Merge conflicts", cached: false, files: [file("a.js")] };
  const show = (...sections) => v.work.update({ sections }, v.work.where);
  assert.deepEqual([label(), label(300)], ["Commit staged", "Commit"]);
  v.type("/", ..."list"); // the staged file is hidden
  assert.deepEqual([label(), label(300)], ["Commit 1 staged", "Commit 1"]);
  show(changes);
  assert.deepEqual([label(), label(300)], ["Commit all 3", "Commit 3"]);
  show(conflicts, changes, staged); // the engine refuses it: no number
  assert.equal(label(), "Commit staged");
  show(changes);
  v.type("escape");
  assert.equal(label(), "Commit all");
});

test("nothing found: enter does nothing, and the hidden file is still found for the pane", () => {
  const v = list();
  v.type("/", ..."zzz", "enter");
  assert.deepEqual(v.shown, []);
  assert.equal(v.work.findFile("README.md", "changes"), null);
  assert.equal(v.work.anyFile("README.md", "changes").file.path, "README.md");
  assert.equal(v.work.anyFile("gone.js", "changes"), null);
});
