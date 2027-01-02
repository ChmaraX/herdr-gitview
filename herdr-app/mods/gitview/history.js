// The history view: its commits (from `json log`), the selection, the
// "branch only" filter, the search (`/`), and how a commit row draws: the
// subject over "sha · when · author", refs (branches, tags) as small pills.

import { div } from "gpui-kit";
import { h_flex, v_flex } from "gpui-base";
import { gv, onArgs } from "./engine.js";
import { FileList } from "./filelist.js";
import { matcher, searchKey } from "./search.js";
import { treeMode } from "./shared.js";

export const COMMIT_ROW = 44;

const LIMIT = 200;
// the search looks in the newest 5000 commits, in memory; `git log
// --grep` in the engine if a repo needs older ones.
const SEARCH_LIMIT = 5000;

export class History {
  // filter: only the branch's own commits (merge-base..HEAD).
  constructor(filter) {
    this.commits = [];
    this.selected = 0;
    this.filter = filter;
    this.loading = false;
    this.query = ""; // the search: only commits with every word of it show
    this.typing = false; // the keys go to the query
    this.limit = LIMIT; // how many commits a load asks for
    this.loadedLimit = 0; // how many the last one that worked asked for
    this.loadSeq = 0;
  }

  // The commits the view shows: all, or the ones the search finds in the
  // subject, author, refs or the start of the sha, in any case.
  shown() {
    if (!this.query.trim()) return this.commits;
    const hit = this.found;
    if (hit?.commits === this.commits && hit.query === this.query) return hit.list;
    const matches = matcher(this.query);
    const list = this.commits.filter((c) => matches([c.subject, c.author, ...(c.refs ?? [])].join("\n"), c.sha));
    this.found = { commits: this.commits, query: this.query, list };
    return list;
  }

  // What a search with no match says: with as many commits as were asked for,
  // there may be older ones it didn't look in.
  notFound() {
    const n = this.commits.length;
    return n && n === this.loadedLimit ? `No commit found in the newest ${String(n).replace(/\B(?=(\d{3})+(?!\d))/g, ",")}` : "No commit found";
  }

  search(query) {
    this.query = query;
    this.selected = 0;
  }

  // Every commit again, still on the one that was selected.
  endSearch() {
    const at = this.commits.indexOf(this.current());
    this.typing = false;
    this.query = "";
    this.selected = Math.max(0, at);
  }

  // where: the working tree's {root, on, base}.
  async load(where) {
    const seq = ++this.loadSeq; // a newer load (the search's) started: this one's reply is dropped
    this.loading = true;
    const limit = this.limit;
    try {
      const args = ["log", "--repo", where.root, "--root", "--limit", String(limit), ...onArgs(where.on)];
      if (this.filter) {
        let base = where.base?.merge_base;
        if (!base) base = (await gv(["status", "--repo", where.root, "--scope", "branch", ...onArgs(where.on)])).base?.merge_base;
        if (base) args.push("--merge-base", base);
        else this.filter = false;
      }
      const commits = (await gv(args)).commits ?? [];
      if (seq !== this.loadSeq) return;
      this.commits = commits;
      this.loadedLimit = limit;
      this.selected = Math.min(this.selected, Math.max(0, this.shown().length - 1));
    } finally {
      if (seq === this.loadSeq) this.loading = false;
    }
  }

  toggleFilter() {
    this.filter = !this.filter;
    this.selected = 0;
  }

  move(delta) {
    const n = this.shown().length;
    if (n) this.selected = Math.min(n - 1, Math.max(0, this.selected + delta));
  }

  current() {
    return this.shown()[this.selected] ?? null;
  }
}

// ---- what the list does in it (v: the list's view) ---------------------

export function openLog(v, cx) {
  v.setMode("log", cx, { history: new History(v.scope === "branch") });
}

export function loadLog(v, cx) {
  const where = v.work?.where;
  const history = v.history;
  if (where) v.loads.run(cx, "log", () => history.load(where));
}

export function toggleLogFilter(v, cx) {
  v.history.toggleFilter();
  loadLog(v, cx);
}

export function logMove(v, delta) {
  v.history.move(delta);
  v.reveal(v.history.selected, { margin: COMMIT_ROW });
}

// `/`: the keys go to the query. The older commits load too, unless they
// have or are on their way (a load that failed is tried again).
export function startSearch(v, cx) {
  const h = v.history;
  h.typing = true;
  if (h.loadedLimit === SEARCH_LIMIT || (h.loading && h.limit === SEARCH_LIMIT)) return;
  h.limit = SEARCH_LIMIT;
  loadLog(v, cx);
}

export function endSearch(v) {
  v.history.endSearch();
  v.reveal(v.history.selected, { center: true });
}

// A key while the query is typed: enter keeps what it found, esc drops it.
export const logSearchKey = (v, e) => searchKey(v.history, e, {
  move: (delta) => logMove(v, delta),
  end: () => endSearch(v),
  typed: () => v.reveal(0, { margin: COMMIT_ROW }),
});

// A commit's files, as a file list of their own; the first one's diff shows.
export function openCommit(v, c, cx, target = null) {
  const where = v.work?.where;
  if (!c || !where) return;
  const tv = v.cur; // the tab's gitview it's for (tabs.js)
  v.loads.run(cx, "commit-files", async (cx) => {
    const r = await gv(["commit-files", "--repo", where.root, "--root", "--sha", c.sha, ...onArgs(where.on)]);
    v.within(tv, () => showCommit(v, c, r, where, target, cx));
  });
}

function showCommit(v, c, r, where, target, cx) {
  const list = new FileList({ sections: [{ id: "commit", title: "", cached: false, files: r.files ?? [] }] },
    { ...where, base: null, commit: c.sha, short: c.short, subject: c.subject });
  list.rebuild(treeMode());
  const row = target ? list.findFile(target.path) : null;
  if (target && !row) return v.flash.set(`${target.path} is not in commit ${c.short}`);
  v.setMode("commit", cx, { list, row, line: target?.line ?? null });
}

// ctx: {t, selected (index), focused, onClick(i, cx)}
export function commitRow(c, i, ctx) {
  const { t } = ctx;
  const on = i === ctx.selected;
  const refs = (c.refs ?? []).map((r) => r.replace(/^HEAD -> /, "")).filter((r) => r !== "HEAD");
  return v_flex()
    .id(`commit-${c.sha}`)
    .h(COMMIT_ROW)
    .flex_none()
    .mx(6)
    .px(10)
    .justify_center()
    .gap(2)
    .rounded(7)
    .cursor_pointer()
    .when(on, (e) => e.bg(ctx.focused ? t.selected : t.hover))
    .when(!on, (e) => e.hover((s) => s.bg(t.hover)))
    .on_click((_e, cx) => ctx.onClick(i, cx))
    .child(
      h_flex()
        .gap(6)
        .items_center()
        .min_w(0)
        .child(div().flex_1().min_w(0).truncate().text_color(t.foreground).child(c.subject || "(no message)"))
        .children(refs.slice(0, 2).map((r) => div().flex_none().max_w(110).truncate().px(5).rounded(5).bg(t.raised).text_size(10.5).text_color(t.accent).child(r))),
    )
    .child(
      h_flex()
        .gap(6)
        .min_w(0)
        .text_size(11)
        .text_color(t.dim)
        .child(div().flex_none().font_family("JetBrains Mono").child(c.short))
        .child(div().flex_none().child(c.when ?? ""))
        .child(div().min_w(0).truncate().child(c.author ?? "")),
    );
}
