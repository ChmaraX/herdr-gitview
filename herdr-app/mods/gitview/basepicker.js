// The base picker (`b`): the branches "vs base" can compare the checked-out
// one with (`json bases`), "Automatic" first. The engine keeps the choice,
// per branch (`json set-base`), and every base it finds follows it: the
// list's, history's, the TUI's.

import { div } from "gpui-kit";
import { h_flex } from "gpui-base";
import { pill } from "./chrome.js";
import { gv, message, onArgs } from "./engine.js";

export const BASE_ROW = 28;

const AUTOMATIC = { ref: null, label: "Automatic" };

export class BasePicker {
  // where: the working tree's {root, on}.
  constructor(where) {
    this.where = where;
    this.branch = null; // the branch whose base it is (null: detached)
    this.chosen = null; // its chosen base's ref (null: automatic)
    this.rows = []; // {ref, label}
    this.selected = 0;
    this.loading = true;
    this.error = null; // why the branches couldn't be read
  }

  args(op) {
    return [op, "--repo", this.where.root, "--root", ...onArgs(this.where.on)];
  }

  async load() {
    try {
      const r = await gv(this.args("bases"));
      this.branch = r.branch;
      this.chosen = r.chosen;
      this.rows = r.branch ? [AUTOMATIC, ...r.bases] : [];
      this.selected = Math.max(0, this.rows.findIndex((b) => b.ref === r.chosen));
    } catch (e) {
      this.error = message(e);
    } finally {
      this.loading = false;
    }
  }

  // `ref` null: automatic.
  choose(ref) {
    return gv([...this.args("set-base"), "--branch", this.branch, ...(ref ? ["--base", ref] : [])]);
  }

  move(delta) {
    const n = this.rows.length;
    if (n) this.selected = Math.min(n - 1, Math.max(0, this.selected + delta));
  }
}

// ---- what the list does in it (v: the list's view) ---------------------

export function openBases(v, cx) {
  const where = v.work?.where;
  if (where) v.setMode("bases", cx, { picker: new BasePicker(where) });
}

export function loadBases(v, cx) {
  const picker = v.picker;
  v.loads.run(cx, "bases", async () => {
    await picker.load();
    v.reveal(picker.selected, { margin: BASE_ROW });
  });
}

export function baseMove(v, delta) {
  v.picker.move(delta);
  v.reveal(v.picker.selected, { margin: BASE_ROW });
}

// Row i is the base from now on, and the list shows "vs" it.
export function pickBase(v, i, cx) {
  const picker = v.picker;
  const row = picker.rows[i];
  if (!row) return;
  const tv = v.cur; // the tab's gitview it's for (tabs.js)
  v.loads.run(cx, "set-base", async (cx) => {
    await picker.choose(row.ref);
    v.within(tv, () => v.showScope("branch", cx));
  });
}

// ctx: {t, selected (index), chosen (ref), focused, onClick(i, cx)}
export function baseRow(b, i, ctx) {
  const { t } = ctx;
  const on = i === ctx.selected;
  return h_flex()
    .id(`base-${b.ref ?? "automatic"}`)
    .h(BASE_ROW)
    .flex_none()
    .mx(6)
    .px(10)
    .gap(6)
    .items_center()
    .rounded(7)
    .cursor_pointer()
    .when(on, (e) => e.bg(ctx.focused ? t.selected : t.hover))
    .when(!on, (e) => e.hover((s) => s.bg(t.hover)))
    .on_click((_e, cx) => ctx.onClick(i, cx))
    .child(div().flex_1().min_w(0).truncate().text_color(t.foreground).child(b.label))
    .when(b.ref === ctx.chosen, (e) => e.child(pill(t, "in use")));
}
