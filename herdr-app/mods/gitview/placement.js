// Where a gitview copy lives, decided once from its props (read in init,
// kept: `props()` names the copy whose turn the app is in, and a task woken
// by a promise another callback resolved can run in another copy's turn,
// where it's null; the diff pane lost 1 move in 8 to that): the Changes
// panel (the layout's `changes` slot) or cmd-g's tab of its own (the list's
// props {cwd, on, space, tab, own}, the diff pane's {space, own}).
// Everything that differs between the two is here, so the mods never ask
// "am I the panel?". Shared (linked; install copies it).

import { focused, panes, shared, spaces } from "herdr";
import { run } from "./telemetry.js";
import { isOwnTab, ownTab } from "./shared.js";
import { diffPane, herdrNvimPanes, onScreen, panelState } from "./layout.js";

// ---- the list ------------------------------------------------------------------

// The panel: one list for the window, a gitview per tab (main.js TabView),
// open in the tabs `gitview.tabs` lists (PanelFollow), driving the shown
// tab's diff pane, which it opens on first use (not in cmd-g's tabs: their
// own list drives those).
const PANEL = {
  at: () => null, // each tab's own (gitview.tabs)
  shown: () => Boolean(panelState()?.shown),
  opensDiffPane: true,
  closesForHerdrNvim: true,
  takesKeyboard: false,
  // A layout block, not a pane: the app's focus reaches it only by pane.go.
  hasAppFocus: () => false,
  frame: (e, t, focused) => e.rounded(10).overflow_hidden().border_1().border_color(focused ? t.accent : t.border),
  follow: () => new PanelFollow(),
  // The keyboard and the app's focus together, the one way the app has for
  // a layout block: `pane.go right` from the pane beside it (the tab's diff
  // pane, at its right edge; else the focused pane), as herdr-nvim hands its
  // tree the keyboard. The app then sends "focus" (the list takes its
  // handle) and moves its focus ring off the pane. A handle taken alone
  // left the ring on the diff pane: two panes looked focused.
  focusSelf: (list, cx) => {
    const dp = diffPane(list.tab());
    if (dp) run("pane.focus", { pane: dp.pane });
    run("pane.go", { direction: "right" });
    cx.spawn(async (cx) => {
      // A pane between (no diff pane): further right, a few times.
      for (let i = 0; i < 3 && !list.viaApp; i++) {
        await cx.sleep(150);
        if (!list.viaApp && !list.handle.is_focused()) run("pane.go", { direction: "right" });
      }
    });
  },
};

// cmd-g's tab: the repo it was opened for, its own tab's diff pane (opened
// with it); the app frames it like any pane. It takes the keyboard when it
// starts.
const tabList = (p) => ({
  at: () => ({ tab: p.tab ?? null, cwd: p.cwd ?? null, on: p.on ?? null, space: p.space ?? null }),
  shown: () => onScreen(p.tab),
  opensDiffPane: false,
  closesForHerdrNvim: false,
  takesKeyboard: true,
  showsFirstFile: true, // its pane opens with it: the first file shows at once
  frame: (e) => e,
  follow: () => null,
  // The app's focus ring is on the list's own pane already.
  hasAppFocus: () => {
    const me = ownPane(p);
    return Boolean(me) && focused()?.pane === me.pane;
  },
  // cmd-g's list is a pane: the app's focus onto it, then the keys
  // (GitList.takeKeysBack: the rows or the commit message).
  focusSelf: (list, cx) => {
    const me = ownPane(p);
    if (me) run("pane.focus", { pane: me.pane });
    list.viaApp = true;
    list.takeKeysBack(cx, me?.pane);
  },
});

const ownPane = (p) => panes().find((x) => x.tab === p.tab && x.mod === "gitview");

// `p`: the copy's props, from its init.
export const listPlacement = (p) => (p?.own || p?.cwd ? tabList(p) : PANEL);

// The panel follows the tab, as herdr-nvim's Files panel does: one panel
// per window, a gitview per tab. Pure: what the last look (`prev`: {tab,
// changes} or null, the first look) and this one ask for. `cur`: {tab,
// changes: the panel shows gitview, open: gitview is open in the tab
// (gitview.tabs), own: cmd-g's tab, nvim: herdr-nvim's nvim is in the tab,
// known: gitview.tabs was ever written (null: an install from before it)}.
// Returns {open, close: the tab, panel: "changes" | "files" | "hide"}:
// - arriving in a tab (a tab or space switch, the first look): the panel
//   shows gitview where it's open there, and doesn't where it isn't, unless
//   it was hidden at the last look (shown since: the person's show)
//   (herdr-nvim's Files instead where the tab has its nvim: herdr-nvim
//   shows Files there from a hidden panel, and leaves a shown one alone);
//   cmd-g's tab has a list of its own: the panel hides;
// - on the same tab, gitview shown (the Changes button, cmd-shift-g):
//   it opens there; gone (hidden, or Files): it closes there;
// - the first look on gitview with no gitview.tabs at all: the panel from
//   before it (one for the window) stays, open in that tab.
export function panelRule(prev, cur) {
  const away = cur.nvim ? "files" : "hide";
  if (!prev || prev.tab !== cur.tab) {
    if (cur.own) return cur.changes ? { panel: "hide" } : {};
    if (cur.open) return cur.changes ? {} : { panel: "changes" };
    if (!cur.changes) return {};
    if (!prev && !cur.known) return { open: cur.tab };
    // Hidden at the last look, shown now: shown just now (the Changes
    // button right after the switch, before this look saw it), not
    // carried over from the tab before.
    if (prev && !prev.changes) return { open: cur.tab };
    return { panel: away };
  }
  if (!prev.changes && cur.changes) return cur.own ? { panel: "hide" } : cur.open ? {} : { open: cur.tab };
  if (prev.changes && !cur.changes && cur.open) return { close: cur.tab };
  return {};
}

// How long our own panel change is assumed before the layout shows it
// (it applies a moment later): until then a look decides nothing, so it
// isn't read as the person's.
const WANT_MS = 3000;

// Applies panelRule to the window as it is now. The list looks from a timer
// too: a hidden copy isn't drawn, but its timers run, so a tab switch or a
// hide is seen whatever shows.
class PanelFollow {
  constructor() {
    this.prev = null;
    this.want = null; // {changes, since}: our own panel change on its way
  }

  facts() {
    const tab = shownTab();
    const p = panelState();
    if (!tab || !p) return null;
    const all = shared("gitview.tabs");
    return {
      tab,
      changes: p.shown,
      open: Boolean(all?.[tab]),
      own: isOwnTab(tab),
      nvim: herdrNvimPanes(tab).length > 0,
      known: all !== undefined && all !== null,
      p,
    };
  }

  // Whether look() has something to do (no side effects).
  stale() {
    const tab = shownTab();
    if (!tab) return false;
    const changes = Boolean(panelState()?.shown);
    if (this.want && Date.now() - this.want.since <= WANT_MS) return changes === this.want.changes;
    return !this.prev || this.prev.tab !== tab || this.prev.changes !== changes;
  }

  // This look: the panel shown or hidden as the rule says; returns {tab:
  // the tab now shown, arrived: another than last look's, open, close}.
  look() {
    const cur = this.facts();
    if (!cur) return null;
    // Our own change, not shown yet: nothing to decide until it is, or
    // it's WANT_MS old (then what shows is compared with what we asked
    // for: a difference is the person's).
    if (this.want && cur.changes !== this.want.changes && Date.now() - this.want.since <= WANT_MS) return null;
    this.want = null;
    const prev = this.prev;
    const want = panelRule(prev, cur);
    let changes = cur.changes;
    if (want.panel) {
      changes = want.panel === "changes";
      this.want = { changes, since: Date.now() };
      showPanel(cur.p, want.panel);
    }
    if (want.open) changes = true;
    if (want.close) changes = false;
    this.prev = { tab: cur.tab, changes };
    return { tab: cur.tab, arrived: !prev || prev.tab !== cur.tab, open: want.open ?? null, close: want.close ?? null };
  }

  // cmd-shift-g hides the panel in `tab` (it says so before the hide, as
  // the list may look only after it's shown again): the tab to close, if
  // the look hadn't seen it.
  hiddenIn(tab) {
    if (this.prev?.tab !== tab || !this.prev.changes) return null;
    this.prev = { tab, changes: false };
    return tab;
  }
}

// The tab on screen, as the tab bar has it (the active space's active tab):
// on a space switch the tab bar puts that space's panel back from the same
// list, so the tab is never seen after the panel it brings (focused() can
// name the new tab a moment later, and the bar's change would read as the
// person's hide in the tab left).
function shownTab() {
  const space = spaces().find((s) => s.active);
  return space?.tabs.find((t) => t.active)?.id ?? null;
}

// The panel to gitview, to herdr-nvim's Files, or hidden.
function showPanel(p, what) {
  if (what === "hide" || (what === "files" && !p.files)) return run("layout.hide", { id: p.panel });
  if (p.stack) run("layout.select", { stack: p.stack, child: what === "files" ? p.files : p.slot });
  run("layout.show", { id: p.panel });
}

// ---- the diff pane ---------------------------------------------------------------

// Opened by the panel in a tab ({tab}): it has × and gives way to
// herdr-nvim's nvim. In cmd-g's tab ({space, own}): half the tab, kept.
const panelPane = (p) => ({ tab: () => p.tab ?? null, closeButton: true, closesForHerdrNvim: true });
const tabPane = (p) => ({ tab: () => ownTab(p.space ?? null), closeButton: false, closesForHerdrNvim: false });

// `p`: the copy's props, from its init.
export const panePlacement = (p) => (p?.own ? tabPane(p) : panelPane(p ?? {}));
