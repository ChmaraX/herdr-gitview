// The notes list's rows: where (file:lines) over the note's first line,
// with a delete button on the hovered or selected row.

import { div } from "gpui-kit";
import { h_flex, v_flex } from "gpui-base";
import { iconButton, noteLines, pathLabel } from "./chrome.js";
import { removeNotes, showsNote } from "./shared.js";
import { openCommit } from "./history.js";

export const NOTE_ROW = 44;

// ---- what the list does in it (v: the list's view) ---------------------

export function noteMove(v, delta) {
  const n = v.notes().length;
  if (!n) return;
  v.noteSel = Math.min(n - 1, Math.max(0, v.noteSel + delta));
  v.reveal(v.noteSel, { margin: 8 });
}

export function deleteNote(v, note) {
  if (note) removeNotes(v.notesKey(), [note.id]);
}

// Historical notes reopen their commit. A working note opens on the loaded
// list's file whose diff shows it (shared.js showsNote), at its line on its
// side. One the other scope shows says the way there (`w` is the file
// list's key).
export function jumpToNote(v, note, cx) {
  if (!note || !v.work) return;
  const end = note.end || note.start || null;
  const line = end && note.side === "old" ? { o: end } : end;
  if (note.commit) return openCommit(v, { sha: note.commit, short: note.commit.slice(0, 7), subject: note.subject ?? "" }, cx, { path: note.file, line });
  const row = rowShowing(v.work, note);
  if (row) return v.setMode("files", cx, { row, line });
  // "vs base" holds every file the branch changed, uncommitted ones too:
  // from there, uncommitted is the way only for what vs base can't show.
  const inBranch = v.work.status?.scope === "branch";
  const vsBase = canShow("branch", inBranch ? v.work.where?.base : note.base, note);
  if (!inBranch && vsBase) return v.flash.set("it's in vs base: esc, then w");
  if (inBranch && !vsBase && canShow("worktree", null, note)) return v.flash.set("it's in uncommitted: esc, then w");
  const listed = v.work.status?.sections?.some((s) => s.files.some((f) => f.path === note.file));
  v.flash.set(listed ? `${note.file}: the note's lines aren't in this diff now` : `${note.file} has no changes now`);
}

// The loaded list's row of the note's file whose diff shows the note (a
// search that leaves the file out ends).
function rowShowing(list, note) {
  for (const section of list.status?.sections ?? []) {
    const file = list.anyFile(note.file, section.id);
    if (file && showsNote(list.viewFor(file), note)) return list.goToFile(note.file, section.id);
  }
  return null;
}

// Some diff of that scope ("worktree", "branch" against `base`) can show it.
function canShow(scope, base, note) {
  const views = scope === "branch" ? [{ section: "branch", base }] : [{ section: "changes" }, { section: "staged", cached: true }];
  return views.some((view) => showsNote({ ...view, path: note.file }, note));
}

// ctx: {t, selected (index), hover (id), focused, onClick(i, event, cx), onHover, onDelete}
export function noteRow(n, i, ctx) {
  const { t } = ctx;
  const on = i === ctx.selected;
  const tools = on || ctx.hover === n.id;
  return h_flex()
    .id(`note-${n.id}`)
    .h(NOTE_ROW)
    .flex_none()
    .mx(6)
    .pl(10)
    .pr(4)
    .gap(6)
    .items_center()
    .rounded(7)
    .cursor_pointer()
    .when(on, (e) => e.bg(ctx.focused ? t.selected : t.hover))
    .when(!on, (e) => e.hover((s) => s.bg(t.hover)))
    .on_hover((h, cx) => ctx.onHover(n, h, cx))
    .on_click((e, cx) => ctx.onClick(i, e, cx))
    .child(
      v_flex()
        .flex_1()
        .min_w(0)
        .gap(2)
        .child(h_flex().min_w(0).child(pathLabel(t, n.file, { size: 12, grow: false })).child(div().flex_none().text_size(12).text_color(t.accent).child(`:${noteLines(n)}`))
          .when(Boolean(n.commit), (e) => e.child(div().flex_none().pl(6).text_size(11).font_family("JetBrains Mono").text_color(t.dim).child(`@${n.commit?.slice(0, 7)}`))))
        .child(div().min_w(0).truncate().text_size(11.5).text_color(t.muted).child(n.text.split("\n")[0])),
    )
    .when(tools, (e) => e.child(iconButton(t, `note-del-${n.id}`, "x", "Delete note (d)", (cx) => ctx.onDelete(n, cx))));
}
