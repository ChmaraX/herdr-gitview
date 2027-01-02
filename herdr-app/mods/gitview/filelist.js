// A list of changed files: the working tree's (its status) or one commit's.
// The same rows, selection and folding either way; `where` says which repo,
// on which machine, and for a commit which one: it was loaded with the
// status, so an op always goes to the repo the rows came from.

import { matcher } from "./search.js";
import { entryOf, fileOrder, lineTotals, listRows, parentDirs, viewOf } from "./model.js";

// Where a row is, as the selection keeps it: {section, path} (a folder's
// path ends in "/"). Section headers aren't selectable.
const spotOf = (row) => (row && row.kind !== "header" ? { section: row.section.id, path: row.kind === "file" ? row.file.path : row.path } : null);
const isAt = (row, spot) =>
  Boolean(spot) && row.kind !== "header" && row.section.id === spot.section && (row.kind === "file" ? row.file.path : row.path) === spot.path;

export class FileList {
  // status: the engine's `status` (or `{sections}` for a commit);
  // where: {root, on, base, commit?, short?, subject?}.
  constructor(status, where) {
    this.status = status;
    this.where = where;
    this.selected = null; // {section, path}
    this.collapsed = new Set();
    this.rows = [];
    this.query = ""; // the search (`/`): only files whose path has it are listed
    this.typing = false; // the keys go to the query
  }

  // The status as listed: all of it, or the files the search finds (their
  // sections and folders then stand for those only).
  listed() {
    if (!this.query.trim() || !this.status) return this.status;
    const matches = matcher(this.query);
    const sections = this.status.sections.map((s) => ({ ...s, files: s.files.filter((f) => matches(`${f.path}\n${f.orig ?? ""}`)) }));
    return { ...this.status, sections: sections.filter((s) => s.files.length) };
  }

  // Folded folders open while it searches: a match inside shows.
  rebuild(tree) {
    this.tree = tree;
    this.rows = listRows(this.listed(), { tree, collapsed: this.query.trim() ? new Set() : this.collapsed });
  }

  // The selected row stays while it's found, else the first file found.
  search(query) {
    this.query = query;
    this.rebuild(this.tree);
    if (!this.row()) this.select(this.rows.find((r) => r.kind === "file") ?? null);
  }

  // A file the search leaves out, as a row (null: it has no changes).
  hiddenFile(path, section) {
    return listRows(this.status).find((r) => r.kind === "file" && r.file.path === path && r.section.id === section) ?? null;
  }

  // A new status for the same list: the same row, else the same file in its
  // new section (unstaged, or staged with none left to go on to:
  // nextUnstaged), else (it went) the one now in its place in the section,
  // else the section's last, else (the section went) the list's first.
  update(status, where) {
    const was = this.selected;
    const folder = was?.path.endsWith("/");
    const peers = () => this.rows.filter((r) => r.section.id === was?.section && (folder ? r.kind !== "header" : r.kind === "file"));
    const at = peers().findIndex((r) => isAt(r, was));
    this.status = status;
    this.where = where;
    this.rebuild(this.tree);
    if (!was || this.row()) return;
    const moved = folder ? null : this.rows.find((r) => r.kind === "file" && r.file.path === was.path);
    const left = peers();
    this.select(moved ?? left[Math.max(0, at)] ?? left.at(-1) ?? this.rows.find((r) => r.kind !== "header" && (folder || r.kind === "file")) ?? null);
  }

  // `paths` of `section` are being staged: the next unstaged file, else the
  // one before (folded folders' files too), or null when none is left.
  nextUnstaged(section, paths) {
    const order = fileOrder(this.status, this.tree).filter((r) => !r.section.cached);
    const staged = (r) => r.section.id === section && paths.includes(r.file.path);
    const at = order.findIndex(staged);
    if (at < 0) return null;
    const left = (r) => !staged(r);
    const next = order.slice(at).find(left) ?? order.slice(0, at).findLast(left);
    return next ? this.findFile(next.file.path, next.section.id) : null;
  }

  select(row) {
    this.selected = spotOf(row);
  }

  isSelected(row) {
    return isAt(row, this.selected);
  }

  files() {
    return this.status?.sections.reduce((n, s) => n + s.files.length, 0) ?? 0;
  }

  // {add, del} over the files shown (lineTotals).
  totals() {
    return lineTotals(this.status?.sections);
  }

  index(row) {
    return row ? this.rows.findIndex((r) => r.key === row.key) : -1;
  }

  selectedIndex() {
    return this.rows.findIndex((r) => isAt(r, this.selected));
  }

  row() {
    return this.rows.find((r) => isAt(r, this.selected)) ?? null;
  }

  // What the diff pane shows for this list: the selected file, else the
  // first one (null: no files).
  shownFile() {
    const row = this.row();
    return row?.kind === "file" ? row : this.rows.find((r) => r.kind === "file") ?? null;
  }

  // The selected folder (tree mode) is gone from the rows (flat): the
  // first file under it in its section.
  selectIntoFolder() {
    const s = this.selected;
    if (!s?.path.endsWith("/") || this.row()) return;
    this.select(this.rows.find((r) => r.kind === "file" && r.section.id === s.section && r.file.path.startsWith(s.path)) ?? null);
  }

  // The files a row stands for: a header's or a folder's, as listed.
  filesOf(row) {
    if (row.kind === "file") return [row.file.path];
    const files = row.section.files.map((f) => f.path);
    return row.kind === "dir" ? files.filter((p) => p.startsWith(row.path)) : files;
  }
  // The row a script names: a file path, "folder/", "section:<id>", or
  // "in:<section>:<path or folder/>" for the one in that section.
  find(what) {
    if (what.startsWith("in:")) {
      const [, id, ...rest] = what.split(":");
      const path = rest.join(":");
      return this.rows.find((r) => r.section.id === id && (r.kind === "dir" ? r.path === path : r.kind === "file" && r.file.path === path)) ?? null;
    }
    if (what.startsWith("section:")) return this.rows.find((r) => r.kind === "header" && r.section.id === what.slice(8)) ?? null;
    if (what.endsWith("/")) return this.rows.find((r) => r.kind === "dir" && r.path === what) ?? null;
    return this.rows.find((r) => r.kind === "file" && r.file.path === what) ?? null;
  }

  // A file row, unfolding the folders above it in tree mode.
  findFile(path, section) {
    const match = (r) => r.kind === "file" && r.file.path === path && (!section || r.section.id === section);
    let row = this.rows.find(match);
    if (!row && this.tree) {
      const hidden = listRows(this.listed(), { tree: true }).find(match);
      if (!hidden) return null;
      for (const d of parentDirs(hidden)) this.collapsed.delete(d);
      this.rebuild(this.tree);
      row = this.rows.find(match);
    }
    return row ?? null;
  }

  // The next/previous selectable row (folders count, headers don't).
  step(delta) {
    const rows = this.rows.filter((r) => r.kind !== "header");
    if (!rows.length) return null;
    const at = rows.findIndex((r) => isAt(r, this.selected));
    if (at < 0) return rows[delta > 0 ? 0 : rows.length - 1];
    return rows[Math.min(rows.length - 1, Math.max(0, at + delta))];
  }

  edge(last) {
    const rows = this.rows.filter((r) => r.kind !== "header");
    return rows.length ? rows[last ? rows.length - 1 : 0] : null;
  }

  toggleFold(row) {
    if (row.collapsed) this.collapsed.delete(row.key);
    else this.collapsed.add(row.key);
    this.rebuild(this.tree);
  }

  // The folder a row sits in (tree mode).
  parent(row) {
    const at = this.rows.indexOf(row);
    for (let i = at - 1; i >= 0; i--) if (this.rows[i].kind === "dir" && this.rows[i].depth < row.depth) return this.rows[i];
    return null;
  }

  // What the diff pane shows for a file row.
  viewFor(row, line = null) {
    return { ...viewOf(entryOf(row), this.where), line };
  }

  // The file `delta` files on from the view's (J/K: the order the list
  // shows, folded folders too), or null past the ends.
  stepFile(view, delta) {
    const order = fileOrder(this.listed(), this.tree);
    const at = order.findIndex((r) => r.file.path === view.path && r.section.id === view.section);
    const next = at >= 0 ? order[at + delta] : null;
    return next ? this.findFile(next.file.path, next.section.id) : null;
  }
}
