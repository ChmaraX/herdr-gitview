// The panel per tab (placement.js panelRule, PanelFollow): where gitview is
// open, the panel shows it; where it isn't, it doesn't; the person's show
// or hide in a tab opens or closes gitview there only.
import { world, reset } from "./stub.mjs";
import { test } from "node:test";
import assert from "node:assert/strict";
const { panelRule, listPlacement } = await import("../mods/gitview/placement.js");

// A tab's facts: the panel shows gitview (`changes`), gitview open there.
const at = (tab, { changes = false, open = false, own = false, nvim = false, known = true } = {}) => ({ tab, changes, open, own, nvim, known });

test("back in a tab where gitview is open: the panel shows it", () => {
  assert.deepEqual(panelRule({ tab: "t2", changes: false }, at("t1", { open: true })), { panel: "changes" });
  assert.deepEqual(panelRule({ tab: "t2", changes: false }, at("t1", { open: true, changes: true })), {});
});

test("in a tab where gitview isn't open: the panel hides, or shows herdr-nvim's Files where its nvim is", () => {
  assert.deepEqual(panelRule({ tab: "t1", changes: true }, at("t2", { changes: true })), { panel: "hide" });
  assert.deepEqual(panelRule({ tab: "t1", changes: true }, at("t2", { changes: true, nvim: true })), { panel: "files" });
  // A panel that isn't on gitview (hidden, or Files) is herdr-nvim's to decide.
  assert.deepEqual(panelRule({ tab: "t1", changes: true }, at("t2")), {});
});

test("a tab switch alone never opens or closes gitview anywhere", () => {
  for (const cur of [at("t2"), at("t2", { changes: true }), at("t2", { open: true }), at("t2", { open: true, changes: true })]) {
    const r = panelRule({ tab: "t1", changes: true }, cur);
    assert.equal(r.open, undefined);
    assert.equal(r.close, undefined);
  }
});

test("the person shows the panel in a tab: gitview opens there; hides it or picks Files: it closes there", () => {
  assert.deepEqual(panelRule({ tab: "t1", changes: false }, at("t1", { changes: true })), { open: "t1" });
  assert.deepEqual(panelRule({ tab: "t1", changes: true }, at("t1", { open: true })), { close: "t1" });
});

test("the Changes button pressed right after a switch, before a look saw the switch: gitview opens there", () => {
  assert.deepEqual(panelRule({ tab: "t1", changes: false }, at("t2", { changes: true })), { open: "t2" });
});

test("cmd-g's tab has its own list: the panel steps away there and is never opened there", () => {
  assert.deepEqual(panelRule({ tab: "t1", changes: true }, at("own", { changes: true, own: true })), { panel: "hide" });
  assert.deepEqual(panelRule({ tab: "own", changes: false }, at("own", { changes: true, own: true })), { panel: "hide" });
});

test("an install from before the per-tab panel: the panel the person had stays, open in that tab", () => {
  assert.deepEqual(panelRule(null, at("t1", { changes: true, known: false })), { open: "t1" });
});

// Condition 2 of the design's approval: a restart must not reopen gitview in
// every tab.
test("after a restart with gitview open in tab 1 only, tab 2 hides the panel and tab 1 shows it", () => {
  // The app comes back on tab 2 with the panel on Changes (the tab bar's memory).
  assert.deepEqual(panelRule(null, at("t2", { changes: true })), { panel: "hide" });
  // Or on tab 1: as it was.
  assert.deepEqual(panelRule(null, at("t1", { changes: true, open: true })), {});
  assert.deepEqual(panelRule(null, at("t1", { open: true })), { panel: "changes" });
});

// The same, through the panel's looks on the app's live state.
const layout = (hidden, active = "changes") => ({ id: "root", children: [{ id: "panel", hidden, children: [{ id: "panel-body", type: "stack", active, children: [{ id: "files", content: { mod: "herdr-nvim" } }, { id: "changes", content: { mod: "gitview" } }] }] }] });
const space = { id: "spA", active: true, folder: "/a", machine: null, tabs: [{ id: "t1" }, { id: "t2" }] };
// The world with tab `tab` shown (the tab bar's: the active space's active tab).
const on = (tab) => {
  world.spaces = [{ ...space, tabs: space.tabs.map((t) => ({ ...t, active: t.id === tab })) }];
  world.focused = { space: "spA", tab };
};

test("after a restart, the panel's looks: tab 2 (not open) hides it, tab 1 (open) shows it again", () => {
  reset({ layout: layout(false) });
  on("t2");
  world.shared["gitview.tabs"] = { t1: { cwd: "/a", on: null, space: "spA" } };
  const follow = listPlacement().follow();
  assert.deepEqual(follow.look(), { tab: "t2", arrived: true, open: null, close: null });
  assert.deepEqual(world.runs, [["layout.hide", { id: "panel" }]]);
  world.layout = layout(true);
  on("t1");
  world.runs = [];
  assert.equal(follow.look().arrived, true);
  assert.deepEqual(world.runs, [["layout.select", { stack: "panel-body", child: "changes" }], ["layout.show", { id: "panel" }]]);
});

test("our own panel change isn't read as the person's on the next look", () => {
  reset({ layout: layout(false) });
  on("t1");
  world.shared["gitview.tabs"] = { t1: { cwd: "/a", on: null, space: "spA" } };
  const follow = listPlacement().follow();
  follow.look();
  on("t2");
  follow.look(); // hides it: not open in t2
  world.runs = [];
  // The layout still shows it a moment: no decision, no close of t2 or t1.
  assert.equal(follow.look(), null);
  world.layout = layout(true);
  const step = follow.look();
  assert.equal(step.close, null);
  assert.equal(step.open, null);
  assert.deepEqual(world.runs, []);
});

test("cmd-shift-g's hide closes gitview in that tab, once, even if the look saw a show after it", () => {
  reset({ layout: layout(false) });
  on("t1");
  world.shared["gitview.tabs"] = { t1: { cwd: "/a", on: null, space: "spA" } };
  const follow = listPlacement().follow();
  follow.look();
  assert.equal(follow.hiddenIn("t1"), "t1");
  assert.equal(follow.hiddenIn("t1"), null);
  assert.equal(follow.hiddenIn("t2"), null);
});

// A space switch: the tab bar puts the new space's panel back (hidden) as it
// switches; focused() may name the new tab a moment later. Not the person's
// hide in the tab being left.
test("a space switch whose panel change lands first doesn't close gitview in the tab being left", () => {
  const B = { id: "spB", active: false, folder: "/b", machine: null, tabs: [{ id: "t9", active: true }] };
  const A = { ...space, tabs: [{ id: "t1", active: true }, { id: "t2" }] };
  reset({ spaces: [A, B], layout: layout(false), focused: { space: "spA", tab: "t1" } });
  world.shared["gitview.tabs"] = { t1: { cwd: "/a", on: null, space: "spA" } };
  const follow = listPlacement().follow();
  follow.look();
  world.spaces = [{ ...A, active: false }, { ...B, active: true }];
  world.layout = layout(true); // the new space's panel; focused() still on t1
  const step = follow.look();
  assert.equal(step.close, null);
  assert.equal(step.tab, "t9");
  assert.deepEqual(world.shared["gitview.tabs"], { t1: { cwd: "/a", on: null, space: "spA" } });
});

test("the person's hide in a tab closes gitview there", () => {
  reset({ layout: layout(false) });
  on("t1");
  world.shared["gitview.tabs"] = { t1: { cwd: "/a", on: null, space: "spA" } };
  const follow = listPlacement().follow();
  follow.look();
  world.layout = layout(true);
  assert.equal(follow.look().close, "t1");
});
