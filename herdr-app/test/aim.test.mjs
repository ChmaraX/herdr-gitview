// Where gitview opens in a tab (layout.js aimFrom): where the person is,
// herdr-nvim's rule (its RECIPE "The tab's folder").
import "./stub.mjs";
import { test } from "node:test";
import assert from "node:assert/strict";
const { aimFrom } = await import("../mods/gitview/layout.js");

const space = { id: "spA", folder: "/home/me", machine: null };
const panes = [
  { tab: "t1", pane: "p1", terminal: "t10", cwd: "/repo-a" }, // the agent
  { tab: "t1", pane: "p2", terminal: "t11", cwd: "/repo-b" }, // a shell
  { tab: "t1", pane: "p3", terminal: "t12", cwd: "/home/me" }, // herdr-nvim's nvim
  { tab: "t1", pane: "p4", terminal: null, mod: "gitview-diff" },
  { tab: "t2", pane: "p5", terminal: "t20", cwd: "/repo-c" },
];
const agents = [{ address: "t10", tab: "t1" }];
const nvims = new Set(["t12"]);
const aim = (focused, more = {}) => aimFrom({ tab: "t1", focused, panes, agents, space, nvims, ...more });

test("a focused terminal: its folder", () => {
  assert.deepEqual(aim({ tab: "t1", pane: "p2", terminal: "t11", cwd: "/repo-b" }), { terminal: "t11", cwd: "/repo-b", on: null, space: "spA" });
});

test("gitview's diff pane, herdr-nvim's nvim or a chat focused: the tab's agent's folder", () => {
  assert.equal(aim({ tab: "t1", pane: "p4", terminal: null }).cwd, "/repo-a");
  assert.equal(aim({ tab: "t1", pane: "p3", terminal: "t12", cwd: "/home/me" }).cwd, "/repo-a");
});

test("no agent: the tab's first terminal that isn't nvim; none: the space's folder", () => {
  assert.equal(aim({ tab: "t1", pane: "p4", terminal: null }, { agents: [] }).terminal, "t10");
  assert.deepEqual(aimFrom({ tab: "t3", focused: { tab: "t3" }, panes, agents, space, nvims }), { terminal: null, cwd: "/home/me", on: null, space: "spA" });
});

test("a remote space: its machine, a focused remote terminal's name first", () => {
  const remote = { id: "vps/spB", folder: "/srv", machine: "vps" };
  const ps = [{ tab: "vps/t9", pane: "vps/p9", terminal: "vps/t90", cwd: "/srv/app" }];
  assert.deepEqual(aimFrom({ tab: "vps/t9", focused: { tab: "vps/t9", terminal: "vps/t90", cwd: "/srv/app" }, panes: ps, agents: [], space: remote, nvims: new Set() }),
    { terminal: "vps/t90", cwd: "/srv/app", on: "vps", space: "vps/spB" });
});
