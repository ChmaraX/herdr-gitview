// Enter → nvim, from the list or the diff pane. Shared (linked; install
// copies it).
//
// 1. herdr-nvim installed: the engine runs `herdr-nvim open --tab <tab>
//    --space <space> <file>:<line>`; its full-height nvim pane takes the diff
//    pane's place at the tab's edge, so the diff pane closes (the handoff:
//    `:q` there, a click on the row or a hide and show bring it back). Not
//    in a gitview tab of its own (cmd-g), where the diff is half the tab.
// 2. An nvim already running in the tab (or in a layout block) takes the
//    file (the engine finds it; never on another machine).
// 3. Else the editor the engine picks on the repo's machine (`json editor`:
//    the config's, $VISUAL, $EDITOR, nvim, vim, vi; here, else the system's
//    opener), looked up once per repo and machine: a new terminal in the
//    diff pane's place (in cmd-g's tab, right of it), in the repo, `+line`
//    for nvim and vim kinds; it closes when the editor exits and the diff
//    comes back.
//    The system's opener runs without a pane (no line). No editor at all: a
//    toast with the engine's message, no pane. (The app's `terminal.show`
//    can't put a terminal in a mod pane, so the editor's terminal opens
//    right of the diff pane, the two swap once it is listed, and the diff
//    pane closes (layout.js takePlace): it takes the diff's place and width,
//    and `:q` brings the diff back.) In a remote space it runs on that
//    machine.

import { exec, layout, notify, panes, terminals } from "herdr";
import { event, run } from "./telemetry.js";
import { liveEditor, setEditor, socketFor } from "./editors.js";
import { gv, message, onArgs } from "./engine.js";
import { setHandoff, viewIn } from "./shared.js";
import { diffPane, takePlace } from "./layout.js";

// Terminals shown in the layout's blocks (an nvim panel, say).
function layoutTerminals(node, out = []) {
  if (node?.content?.terminal) out.push(node.content.terminal);
  for (const c of node?.children ?? []) layoutTerminals(c, out);
  return out;
}

// The editor per "<machine>:<repo>": {at, editor: {argv, kind, name} |
// null, error}. A miss is asked again after 30 s.
const editors = new Map();
const editorKey = (root, on) => `${on ?? ""}:${root}`;

async function editorFor(root, on) {
  const hit = editors.get(editorKey(root, on));
  if (hit && (hit.editor || Date.now() - hit.at < 30000)) return hit;
  const r = await gv(["editor", "--repo", root, ...onArgs(on)]);
  const found = { at: Date.now(), editor: r.editor ?? null, error: r.error ?? null };
  editors.set(editorKey(root, on), found);
  return found;
}

// Look the repo's editor up once, for Enter's label (redraws when known).
const asking = new Set();
export function knowEditor(root, on, cx) {
  const key = editorKey(root, on);
  if (!root || editors.has(key) || asking.has(key)) return;
  asking.add(key);
  cx.spawn(async (cx) => {
    try {
      await editorFor(root, on);
    } catch {
      // asked again on Enter
    } finally {
      asking.delete(key);
      cx.notify();
    }
  });
}

// What Enter starts there, for the keycaps and the keys card.
export const editorLabel = (root, on) => editors.get(editorKey(root, on))?.editor?.name ?? "editor";

// {root, on, path, line, tab, space, closeDiff, view, cx}; `view`: the diff
// shown for the file (with closeDiff, the handoff remembers it: the diff
// comes back when nvim's pane goes).
export async function openNvim(o) {
  try {
    const args = ["nvim", "--repo", o.root, "--root", "--path", o.path, "--line", String(o.line || 1)];
    if (o.tab) args.push("--tab", o.tab);
    if (o.space) args.push("--space", o.space);
    if (!o.on) args.push("--shown", layoutTerminals(layout()).join(","));
    const r = await gv([...args, ...onArgs(o.on)]);
    const pane = diffPane(o.tab);
    event("nvim", { opened: r.terminal ?? null, path: o.path });
    if (r.terminal === "herdr-nvim") {
      if (o.closeDiff && o.view && o.tab) {
        const v = o.view;
        setHandoff(o.tab, { root: v.root, on: v.on ?? null, path: v.path, section: v.section, commit: v.commit ?? null, line: o.line || 1, showing: viewIn(o.tab)?.showing ?? 0, at: Date.now(), seen: false });
      }
      if (pane && o.closeDiff) run("pane.close", { pane: pane.pane });
      return "herdr-nvim";
    }
    if (r.terminal) {
      run("pane.focus", { terminal: r.terminal });
      return r.terminal;
    }
    const { editor, error } = await editorFor(o.root, o.on);
    if (!editor) {
      notify({ title: "gitview", body: error ?? "No editor found", level: "error" });
      return null;
    }
    const file = `${o.root}/${o.path}`;
    if (editor.kind === "system") {
      const opened = await exec(editor.argv[0], [...editor.argv.slice(1), file]);
      if (opened.code !== 0) throw new Error(`${editor.name}: ${(opened.stderr || `exit ${opened.code}`).trim()}`);
      return "system";
    }
    const line = editor.kind === "nvim" || editor.kind === "vim" ? [`+${o.line || 1}`] : [];
    // A local nvim also listens where gitview can ask it for unsaved buffers
    // (its own server stays, for the engine to find); the editor is kept with
    // the tab (editors.js): closing gitview closes it too.
    const sock = editor.kind === "nvim" && !o.on && o.tab ? await socketFor(o.tab) : null;
    // (A Vim string in '…': a ' in the path is written '' there.)
    const listen = sock ? ["--cmd", `call serverstart('${sock.replaceAll("'", "''")}')`] : [];
    const before = new Set(terminals().map((t) => t.address));
    event("nvim", { opens: editor.name, tab: o.tab ?? null });
    // In the diff's place, as herdr-nvim's and as v1's (the diff pane became
    // nvim): the terminal opens right of the diff pane, takes its slot, and
    // the diff pane closes (takePlace: its width goes to the editor, not to
    // the pane left of it); quitting the editor brings the diff back (the
    // handoff, `editor`). Not in cmd-g's tab, where the diff stays beside it.
    const replace = Boolean(pane && o.closeDiff && o.view && o.tab);
    if (replace) {
      const v = o.view;
      setHandoff(o.tab, { root: v.root, on: v.on ?? null, path: v.path, section: v.section, commit: v.commit ?? null, line: o.line || 1, showing: viewIn(o.tab)?.showing ?? 0, at: Date.now(), seen: false, editor: true });
    }
    // Recorded first: closing the diff pane may end the copy running this
    // (so the close is the last layout step).
    // Its terminal: found by liveEditor (the terminals there before aren't it).
    if (o.tab) setEditor(o.tab, { kind: editor.kind, name: editor.name, bin: editor.argv[0], sock, file, terminal: null, at: Date.now(), before: [...before] });
    if (pane) run("pane.focus", { pane: pane.pane });
    const had = new Set(panes().map((p) => p.pane));
    run("terminal.open", { argv: [...editor.argv, ...listen, ...line, file], folder: o.root, place: "right" });
    if (replace) {
      const close = () => run("pane.close", { pane: pane.pane });
      if (o.cx) await takePlace(pane.pane, (p) => p.tab === o.tab && p.terminal && !had.has(p.pane), close, o.cx);
      else close();
    }
    // Its terminal, once listed (the list's looks find it too, when this copy
    // went with the diff pane).
    for (let i = 0; o.tab && o.cx && i < 30 && !liveEditor(o.tab)?.terminal; i++) await o.cx.sleep(100);
    return "new";
  } catch (e) {
    event("nvim", { failed: message(e) });
    notify({ title: "gitview", body: message(e), level: "error" });
    return null;
  }
}
