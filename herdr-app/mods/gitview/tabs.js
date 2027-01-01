// One tab's gitview in the list (TabView): what the panel keeps per tab, so
// switching back finds it as it was (the repo it was opened on, the view,
// the selection, the scroll, a commit message being written). The panel's
// list holds one per tab it's open in; cmd-g's list one, its own tab's.
//
// PER_TAB names those fields. The list reads and writes them as its own
// (`this.work`, `this.mode`…, and the views in modes.js as `v.work`…):
// forwardTo() makes each one the shown tab's (`list.cur`). Work that
// awaits captures its TabView and writes there, never to `cur` after the
// await: a reply for a tab the person left fills that tab's.

import { History } from "./history.js";
import { Scroller } from "./scroller.js";

export const PER_TAB = ["at", "ctx", "loadedKey", "statusAt", "error", "scope", "mode", "work", "commitFiles", "history", "picker", "noteSel", "tops", "scroll", "commitInput", "watcher"];

let made = 0;

export class TabView {
  // `at`: {tab, cwd, on, space}, where it was opened (null: none yet);
  // `commitInput`: its own message box.
  constructor(at, commitInput) {
    this.at = at;
    this.ctx = null; // the place and its key ([root, on, scope]) as loaded
    this.loadedKey = null;
    this.statusAt = 0;
    this.error = null;
    this.scope = "worktree";
    this.mode = "files";
    this.work = null; // FileList: the changed files
    this.commitFiles = null; // FileList: a commit's files (history)
    this.history = new History(false);
    this.picker = null; // BasePicker, once `b` opened it
    this.noteSel = 0;
    this.tops = {}; // each view's scroll (setMode)
    // Its own element id: a tab's list measures itself when it first shows.
    this.scroll = new Scroller(`gitview-list-${++made}`);
    this.commitInput = commitInput;
    this.watcher = {};
  }
}

export function forwardTo(proto) {
  for (const f of PER_TAB) {
    Object.defineProperty(proto, f, {
      get() { return this.cur[f]; },
      set(v) { this.cur[f] = v; },
    });
  }
}
