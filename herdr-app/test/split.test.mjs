// The side by side diff (`t`), and `=` (fold / unfold).
import { world, reset } from "./stub.mjs";
import { test } from "node:test";
import assert from "node:assert/strict";
const { displayRows, holds, pairRows, renderRow } = await import("../mods/gitview-diff/diffview.js");
const { default: GitDiff } = await import("../mods/gitview-diff/main.js");
const { Scroller } = await import("../mods/gitview/scroller.js");
const { Vim } = await import("../mods/gitview-diff/vim.js");
const { keyEvent } = await import("../mods/gitview/modkit.js");
const { setSplit, splitOn } = await import("../mods/gitview/shared.js");

const row = (k, o, n) => ({ k, o, n, m: `${{ del: "-", add: "+" }[k] ?? " "}x`, bg: null, s: [[`${String(n ?? o ?? "").padStart(4)} `, "@gutter", null], ["x", null, null]] });
//        0 fold          1 ctx 1/1     2..4 removed                              5,6 added                       7 ctx           8 added
const rows = [row("fold"), row("ctx", 1, 1), row("del", 2), row("del", 3), row("del", 4), row("add", null, 2), row("add", null, 3), row("ctx", 5, 4), row("add", null, 5)];

test("side by side: a change's removed lines face its added ones, the rest faces nothing", () => {
  const { lines, lineOf } = pairRows(rows);
  assert.deepEqual(lines.map((l) => [l.left, l.right]), [[0, 0], [1, 1], [2, 5], [3, 6], [4, null], [7, 7], [null, 8]]);
  assert.deepEqual(lineOf, [0, 1, 2, 3, 4, 2, 3, 5, 6]);
  // Two changes next to each other don't mix.
  assert.deepEqual(pairRows([row("del", 1), row("add", null, 1), row("del", 2), row("add", null, 2)]).lines.map((l) => [l.left, l.right]), [[0, 1], [2, 3]]);
});

test("side by side: every row is drawn once, notes and the composer go under their line", () => {
  const notes = [{ id: "a", end: 2, side: "old", text: "old 2" }, { id: "b", end: 3, side: "new", text: "new 3" }];
  const out = displayRows({ rows }, notes, 4, pairRows(rows));
  const shape = out.map((x) => (x.note ? x.note.text : x.composer ? "composer" : x.index !== undefined ? `full ${x.index}` : `${x.left?.index ?? "-"}|${x.right?.index ?? "-"}`));
  assert.deepEqual(shape, ["full 0", "1|1", "2|5", "old 2", "3|6", "new 3", "4|-", "composer", "7|7", "-|8"]);
  rows.forEach((_r, i) => assert.equal(out.filter((x) => holds(x, i)).length, 1, `row ${i}`));
  for (const item of out.filter((x) => !x.note && !x.composer)) renderRow(item, { t: { foreground: "#ffffff", background: "#000000" }, cursor: 5, relative: true, cursorLine: 2, selection: null });
});

function pane() {
  reset();
  const v = new GitDiff();
  Object.assign(v, {
    view: { root: "/r", on: null, path: "a", section: "changes", commit: null }, diff: { rows }, cursor: 1, anchor: null, side: "right",
    scroll: new Scroller("x", { horizontal: true }), vim: new Vim(), unfold: false, vimWas: false, loaded: [],
    flash: { set(m) { v.said = m; } }, publishCursor() {}, inPreview: () => false, ready: () => true,
    loadDiff(_cx, how) { v.loaded.push([v.unfold, how.keep]); },
  });
  v.type = (...keys) => keys.map((k) => v.key(keyEvent(k), {}));
  return v;
}

test("t switches the layout for every pane; j / k then move by line, on the side in use", () => {
  const v = pane();
  v.type("j");
  assert.equal(v.cursor, 2); // unified: the next row
  v.type("t");
  assert.equal(splitOn(), true);
  v.cursor = 1;
  const seen = [];
  for (let i = 0; i < 6; i++) { v.type("j"); seen.push(v.cursor); }
  assert.deepEqual(seen, [5, 6, 4, 7, 8, 8]);
  v.type("k", "k", "k", "k");
  assert.equal(v.cursor, 5);
  v.side = "left";
  v.cursor = 1;
  v.type("j");
  assert.equal(v.cursor, 2);
  v.type("t");
  assert.equal(splitOn(), false);
});

test("side by side: a selection is the drawn lines of the half it began on", () => {
  const v = pane();
  setSplit(true);
  v.cursor = 5;
  v.type("v", "j", "j");
  assert.deepEqual(v.selection(), [5, 6, 4]); // the last line has only a removed row
  // From an unchanged line into the added ones: none of the removed ones.
  v.type("escape");
  v.cursor = 1;
  v.type("v", "j", "j");
  assert.deepEqual(v.selection(), [1, 5, 6]);
  // Begun on a removed line it keeps to the left.
  v.type("escape");
  v.cursor = 2;
  v.type("v", "j");
  assert.deepEqual(v.selection(), [2, 3]);
  setSplit(false);
  v.cursor = 5;
  assert.deepEqual(v.selection(), [2, 3, 4, 5]);
});

test("side by side: a drag over the other half stays on its own", () => {
  const v = pane();
  setSplit(true);
  Object.assign(v, { focusHere() {}, flash: { clear() {} } });
  const cx = { notify() {} };
  v.down(2, { click_count: 1, modifiers: {} }, cx, "left");
  v.over(6, cx);
  v.up(cx);
  assert.deepEqual(v.selection(), [2, 3]);
});

test("side by side: G goes to the last drawn line", () => {
  const v = pane();
  setSplit(true);
  v.diff = { rows: rows.slice(0, 7) }; // ends with more removed than added
  v.type("G");
  assert.equal(v.cursor, 4);
  v.type("g");
  assert.equal(v.cursor, 0);
});

test("vim's counts and ctrl-d move by line too", () => {
  const v = pane();
  world.shared["gitview.vim"] = true;
  v.vimWas = true;
  setSplit(true);
  v.type("3", "j");
  assert.equal(v.cursor, 4);
  v.scroll.height = 18 * 6; // a page is 4 lines, half of it 2
  v.key({ key: "u", modifiers: { control: true } }, {});
  assert.equal(v.cursor, 5);
});

test("side by side: a long line's end can be scrolled into its half", () => {
  const v = pane();
  v.scroll.vw = 400;
  v.maxCols = 98;
  v.col = 5;
  assert.equal(v.contentWidth(), 500);
  setSplit(true);
  v.scroll.setContent(v.contentWidth());
  assert.equal(v.scroll.range() - v.scroll.vw, 500 - 200);
});

test("= unfolds and folds back, keeping the line", () => {
  const v = pane();
  v.type("=", "=");
  assert.deepEqual(v.loaded, [[true, true], [false, true]]);
});
