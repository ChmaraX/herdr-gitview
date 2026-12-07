// Where gitview's panes and panel are, from the app's live lists and the
// shown layout (no shared state of gitview's). Shared by the mods (linked;
// install copies it).

import { agents, focused, layout, panes, spaces, terminals } from "herdr";
import { liveCwd } from "./engine.js";
import { machineOf } from "./shared.js";
import { run } from "./telemetry.js";

// The tab's diff pane, if it has one.
export function diffPane(tab) {
  return panes().find((p) => p.tab === tab && p.mod === "gitview-diff") ?? null;
}

// The panes herdr-nvim shows in the tab: its nvim's (a terminal labelled
// herdr-nvim.sidebar=<tab>), or its preview in nvim's place (a herdr-nvim
// mod pane). Closing them keeps nvim running (its daemon keeps buffers,
// unsaved edits and the cursor; herdr-nvim's RECIPE).
export function herdrNvimPanes(tab) {
  const nvims = new Set(terminals().filter((t) => t.state === "live" && t.labels?.["herdr-nvim.sidebar"] === tab).map((t) => t.address));
  return panes().filter((p) => p.tab === tab && ((p.terminal && nvims.has(p.terminal)) || (!p.terminal && p.mod === "herdr-nvim")));
}

// A pane just opened beside `old` takes old's place: once the app lists it
// (`isNew`; a mod's terminal.open and pane.split don't say which pane they
// made), the two swap, then `close` closes old. Closing a pane gives its
// room to the pane on its left, which after the swap is the new pane, not
// the pane left of both (the user's terminal). Not listed within a second,
// or no `cx` to wait with: old closes where it is. `close` may be async (an
// editor quit first, its pane going by itself) and may find old gone.
export async function takePlace(old, isNew, close, cx) {
  for (let i = 0; cx && i < 40 && !panes().some(isNew); i++) await cx.sleep(25);
  const added = panes().find(isNew);
  try {
    if (added && panes().some((p) => p.pane === old)) run("pane.swap", { pane: old, target: added.pane });
  } catch {
    // old went meanwhile: nothing to swap (traced)
  }
  try {
    await close();
  } catch {
    // already gone (traced)
  }
}

// The layout path to the block whose mod is `name` (not a floating one).
function slotPath(node, name, trail = []) {
  if (!node) return null;
  const here = [...trail, node];
  if (node.content?.mod === name) return here;
  for (const child of node.children ?? []) {
    const found = slotPath(child, name, here);
    if (found) return found;
  }
  return null;
}

// The side panel holding gitview (the layout's `changes` slot), as the tab
// bar's Changes button sees it: {stack, slot, panel, shown, files}. `files`:
// the stack's slot holding herdr-nvim's tree (the layout's `files`), or
// null. Null when the layout has no gitview block.
export function panelState() {
  const path = slotPath(layout(), "gitview");
  if (!path) return null;
  const at = path.findLastIndex((n) => n.type === "stack");
  const stack = at >= 0 ? path[at] : null;
  const slot = path[path.length - 1];
  const panel = at > 0 ? path[at - 1] : slot;
  const visible = path.every((n) => !n.hidden);
  const files = stack?.children?.find((c) => c.id !== slot.id && (c.id === "files" || c.content?.mod === "herdr-nvim"));
  return {
    stack: stack?.id ?? null,
    slot: slot.id,
    panel: panel.id,
    shown: visible && (!stack || stack.active === slot.id),
    files: files?.id ?? null,
  };
}

// Whether a pane copy in that tab is on screen: while its tab shows.
export function onScreen(tab) {
  return Boolean(tab) && focused()?.tab === tab;
}

// Where the person is in `tab` when gitview opens there (herdr-nvim's rule,
// its RECIPE "The tab's folder"): the focused terminal, unless it's
// herdr-nvim's nvim; else (a mod pane: gitview's diff pane, a chat; nvim;
// nothing) the tab's agent (a herdr-chat chat's agent too: its hidden
// terminal); else the tab's first terminal; else the space's folder. Pure
// over the app's lists (`facts`); {terminal: the one whose live folder it
// is, cwd: the app's idea of that folder, on, space}.
export function aimFrom({ tab, focused: f, panes: ps, agents: ags, space, nvims }) {
  const of = (terminal) => ps.find((p) => p.tab === tab && p.terminal === terminal);
  const place = (terminal, cwd) => ({ terminal, cwd: cwd || space?.folder || null, on: machineOf(terminal) ?? space?.machine ?? null, space: space?.id ?? null });
  if (f?.tab === tab && f.terminal && !nvims.has(f.terminal)) return place(f.terminal, f.cwd ?? of(f.terminal)?.cwd);
  const agent = ags.find((a) => a.tab === tab && !nvims.has(a.address));
  if (agent) return place(agent.address, of(agent.address)?.cwd);
  const first = ps.find((p) => p.tab === tab && p.terminal && !nvims.has(p.terminal));
  if (first) return place(first.terminal, first.cwd);
  return { terminal: null, cwd: space?.folder || null, on: space?.machine ?? null, space: space?.id ?? null };
}

// aimFrom on the app's lists now, then the terminal's live folder from
// herdr-core: the app's `cwd` stays where a shell started when it doesn't
// report its folder (a `cd` in zsh on macOS, sh), herdr-core's foreground
// process has the folder it's in now.
export async function aimAt(tab) {
  const space = spaces().find((s) => s.tabs.some((t) => t.id === tab)) ?? null;
  const nvims = new Set(terminals().filter((t) => t.labels?.["herdr-nvim.sidebar"]).map((t) => t.address));
  const a = aimFrom({ tab, focused: focused(), panes: panes(), agents: agents(), space, nvims });
  const live = a.terminal ? await liveCwd(a.terminal) : null;
  return { ...a, cwd: live || a.cwd };
}
