// The diff, as herdr-gitview renders it for its TUI (syntax colors, red/green
// tints, word emphasis, folds, line numbers), plus the review notes as cards
// under the lines they're about and the note composer under a selection.
// Rows in, elements out; the pane passes the handlers.

import { div } from "gpui-kit";
import { h_flex, v_flex, Textarea } from "gpui-base";
import { iconButton, noteLines } from "./chrome.js";
import { unzoom } from "./zoom.js";

export const ROW = 18;
const NOTE_LINE = 16;
export const COMPOSER = 104;

// A row's line number on a note's side (new for legacy notes).
export const lineOn = (row, note) => (note.side === "old" ? row.o : row.n);

// Diff rows, note cards and the composer in display order. A card follows
// the last row of its range on its saved side (new for legacy notes).
// Whole-file notes go first; the composer follows the selection's last
// row; a cut diff ends with {cut: rows}. `pairs` (pairRows): side by side,
// an item is a line of it, {left, right: {row, index} | null, line}.
export function displayRows(diff, notes, composerAfter, pairs = null) {
  const out = [];
  const pending = notes.filter((n) => n.end > 0);
  for (const n of notes.filter((n) => n.end === 0)) out.push({ note: n });
  const under = (i) => {
    for (const n of pending.filter((n) => n.end === lineOn(diff.rows[i], n))) out.push({ note: n });
    if (i === composerAfter) out.push({ composer: true });
  };
  const at = (i) => (i === null ? null : { row: diff.rows[i], index: i });
  if (!pairs) {
    diff.rows.forEach((row, i) => {
      out.push({ row, index: i });
      under(i);
    });
  } else {
    pairs.lines.forEach(({ left, right }, line) => {
      out.push(left === right && diff.rows[left].k === "fold" ? { ...at(left), line } : { left: at(left), right: at(right), line });
      for (const i of new Set([left, right])) if (i !== null) under(i);
    });
  }
  // The engine sends 5 000 rows at most: say where it stopped.
  if (diff.truncated) out.push({ cut: diff.rows.length });
  return out;
}

// The rows as lines of two sides: {lines: [{left, right}] (row indexes, or
// null), lineOf: [each row's line]}. A change's removed lines face its added
// ones in order; an unchanged row or a fold is on both sides.
// paired by order, not likeness, so a line added on top of a
// rewritten block shifts its pairs; match by similarity if that reads badly.
export function pairRows(rows) {
  const lines = [];
  const lineOf = new Array(rows.length);
  let del = [], add = [];
  const put = (left, right) => {
    for (const i of [left, right]) if (i !== null) lineOf[i] = lines.length;
    lines.push({ left, right });
  };
  const flush = () => {
    for (let i = 0; i < Math.max(del.length, add.length); i++) put(del[i] ?? null, add[i] ?? null);
    del = [];
    add = [];
  };
  rows.forEach((row, i) => {
    if (row.k === "add") add.push(i);
    else {
      if (row.k !== "del" || add.length) flush();
      if (row.k === "del") del.push(i);
      else put(i, i);
    }
  });
  flush();
  return { lines, lineOf };
}

// Whether a display item shows row i.
export const holds = (item, i) => item.index === i || item.left?.index === i || item.right?.index === i;

export function rowSize(item) {
  if (item.composer) return COMPOSER;
  if (!item.note) return ROW;
  return 30 + NOTE_LINE * item.note.text.split("\n").length + 8;
}

// The engine's tint roles (`@ins`, …) and marker colors, in the app's theme:
// the diff follows any theme, light or dark.
function color(c, t) {
  switch (c) {
    case "red": return t.ansi1;
    case "green": return t.ansi2;
    case "@ins": return `${t.ansi2}26`;
    case "@del": return `${t.ansi1}26`;
    case "@ins_emph": return `${t.ansi2}5c`;
    case "@del_emph": return `${t.ansi1}5c`;
    case "@gutter": return t.dim;
    case "@gutter_now": return t.foreground;
    case "@fold": return t.raised;
    case "@fold_fg": return t.muted;
    default: return c;
  }
}

// ---- legible text on tinted rows -------------------------------------------
// The syntax colors are gitview's (One Dark / One Light) and the tints are
// the theme's own, so a dim color (a comment) can vanish on a green or red
// line in some themes. A span's color that doesn't reach MIN_CONTRAST on
// what's really behind it is lifted toward the theme's foreground just
// enough; colors that already read keep their hue.
const MIN_CONTRAST = 3.5;
const legible = new Map();

function rgba(hex) {
  const h = String(hex).replace("#", "");
  if (!/^[0-9a-f]{6}([0-9a-f]{2})?$/i.test(h)) return null;
  const n = (i) => parseInt(h.slice(i, i + 2), 16);
  return [n(0), n(2), n(4), h.length === 8 ? n(6) / 255 : 1];
}

// `top` (maybe translucent) over an opaque `under`.
function over(top, under) {
  const a = top[3];
  return [0, 1, 2].map((i) => top[i] * a + under[i] * (1 - a)).concat(1);
}

function luminance(c) {
  const f = (x) => {
    x /= 255;
    return x <= 0.03928 ? x / 12.92 : ((x + 0.055) / 1.055) ** 2.4;
  };
  return 0.2126 * f(c[0]) + 0.7152 * f(c[1]) + 0.0722 * f(c[2]);
}

function contrast(a, b) {
  const [hi, lo] = [luminance(a), luminance(b)].sort((x, y) => y - x);
  return (hi + 0.05) / (lo + 0.05);
}

const hex = (c) => `#${c.slice(0, 3).map((x) => Math.round(x).toString(16).padStart(2, "0")).join("")}`;

// `fg` as drawn on the layers in `behind` (bottom first, over t.background).
function readable(fg, behind, t) {
  const key = `${fg}|${behind.join(",")}|${t.background}|${t.foreground}`;
  if (legible.has(key)) return legible.get(key);
  let out = fg;
  const f = rgba(fg), base = rgba(t.background), ink = rgba(t.foreground);
  if (f && base && ink) {
    const bg = behind.map(rgba).filter(Boolean).reduce((under, top) => over(top, under), base);
    let c = f;
    for (let step = 1; step <= 20 && contrast(c, bg) < MIN_CONTRAST; step++) c = [0, 1, 2].map((i) => f[i] + (ink[i] - f[i]) * step / 20).concat(1);
    out = c === f ? fg : hex(c);
  }
  legible.set(key, out);
  return out;
}

// An invisible probe: ten "0"s in the diff's font (inherited here). It
// reports one column's width in layout px (its measured width over ten);
// `report(col, cx)` is called again on a font, size or zoom change.
export function columnProbe(report) {
  return div().absolute().top_0().left_0().opacity(0).flex_none().child("0".repeat(10)).on_size_change((size, cx) => report(unzoom(size.width) / 10, cx));
}

// The columns a glyph draws in a monospace font: most are one, East Asian
// wide / full-width and emoji are two. A rough range test (no Unicode
// tables): enough to keep a line of them from being cut on the right.
function glyphColumns(cp) {
  const wide =
    (cp >= 0x1100 && cp <= 0x115f) || // Hangul Jamo
    cp === 0x2329 || cp === 0x232a ||
    (cp >= 0x2e80 && cp <= 0x303e) || // CJK radicals, Kangxi, punctuation
    (cp >= 0x3041 && cp <= 0x33ff) || // Hiragana..CJK symbols
    (cp >= 0x3400 && cp <= 0x4dbf) || // CJK Ext A
    (cp >= 0x4e00 && cp <= 0x9fff) || // CJK Unified
    (cp >= 0xa000 && cp <= 0xa4cf) || // Yi
    (cp >= 0xac00 && cp <= 0xd7a3) || // Hangul syllables
    (cp >= 0xf900 && cp <= 0xfaff) || // CJK compatibility
    (cp >= 0xfe10 && cp <= 0xfe19) || // vertical forms
    (cp >= 0xfe30 && cp <= 0xfe6f) || // CJK compatibility forms
    (cp >= 0xff00 && cp <= 0xff60) || // full-width forms
    (cp >= 0xffe0 && cp <= 0xffe6) || // full-width signs
    (cp >= 0x1f300 && cp <= 0x1faff) || // emoji and pictographs
    (cp >= 0x20000 && cp <= 0x3fffd); // CJK Ext B and beyond
  return wide ? 2 : 1;
}

// The display columns of a string: each code point's glyph columns summed.
export function displayColumns(text) {
  let n = 0;
  for (const ch of text) n += glyphColumns(ch.codePointAt(0));
  return n;
}

// The widest row in display columns (its spans' text summed): what the
// sideways range is built from, straight from the data (tabs reach the
// spans already expanded to spaces, so a code-point count is exact for
// them). Folds and empty rows count 0.
export function widestColumns(rows) {
  let max = 0;
  for (const row of rows) {
    let cols = 0;
    for (const [text] of row.s ?? []) cols += displayColumns(text);
    if (cols > max) max = cols;
  }
  return max;
}

// Text that surely draws one column per character: printable ASCII, Latin
// letters and signs, box drawing and blocks (the change bar). Not emoji, CJK,
// combining marks or joiners: a fallback font decides how wide those are.
const ONE_COLUMN_EACH = /^[\x20-\x7e\u00a0-\u00ac\u00ae-\u024f\u2500-\u259f]*$/;

// A row's spans, laid out. At fractional column widths, rounding each span
// separately shifts later columns, so each span is placed from the row's
// origin. From the first span whose width isn't sure, the rest follow each
// other at the widths they really draw.
function placeSpans(spans, columnWidth) {
  const unsure = spans.findIndex(({ text }) => !ONE_COLUMN_EACH.test(text));
  const sure = unsure < 0 ? spans.length : unsure;
  let column = 0;
  const placed = spans.slice(0, sure).map(({ text, el }) => {
    const left = column * columnWidth;
    column += text.length;
    return el.absolute().left(left).w(text.length * columnWidth);
  });
  if (unsure < 0) return placed;
  const flowing = spans.slice(sure).map(({ el }) => el.flex_none());
  return [...placed, h_flex().absolute().left(column * columnWidth).children(flowing)];
}

// ctx: {t, cursor, relative (relative numbers), selection: [row indexes] | null, focused, composer (TextareaState),
// pending (the note being written), columnWidth (px), offsetX (sideways offset px),
// cursorLine (the cursor's line, side by side), onDown(index, event, cx, side), onMove(index, cx), onDeleteNote(note, cx)}
export function renderRow(item, ctx) {
  const { t } = ctx;
  if (item.note) return noteCard(item.note, ctx);
  if (item.composer) return composer(ctx);
  if (item.cut) return div().h(ROW).flex_none().px(14).text_color(t.dim).child(`diff cut at ${String(item.cut).replace(/\B(?=(\d{3})+(?!\d))/g, ",")} lines`);
  if (item.index === undefined) {
    const half = (at, side) => (at ? codeRow(at, ctx, { side, line: item.line }) : div().flex_1().min_w(0).h_full().bg(`${String(t.foreground).slice(0, 7)}0a`));
    return h_flex().w_full().h(ROW).flex_none().child(half(item.left, "left")).child(div().w(1).h_full().flex_none().bg(t.border)).child(half(item.right, "right"));
  }
  return codeRow(item, ctx, { line: item.line });
}

// One row of the diff; `side`: a half of a side by side line, `line`: that
// line's number.
function codeRow({ row, index }, ctx, { side = null, line = index }) {
  const { t } = ctx;
  const selected = Boolean(ctx.selection?.includes(index));
  const cursor = index === ctx.cursor ? cursorTint(t, ctx.focused) : null;
  const offset = ctx.offsetX ?? 0;
  return h_flex()
    .id(`d${index}${side ?? ""}`)
    .relative()
    .h(ROW)
    .when(!side, (e) => e.w_full().flex_none())
    .when(Boolean(side), (e) => e.flex_1().min_w(0))
    .overflow_hidden()
    .when(row.k === "fold", (e) => e.cursor_pointer())
    .when(Boolean(row.bg), (e) => e.bg(color(row.bg, t)))
    .when(selected, (e) => e.bg(t.selection))
    // The cursor: a faint wash of the text colour over the whole row (on top
    // of a green or red row too) and a 2 px bar, both laid over the row so
    // nothing moves. Painted before the text, so the text stays on top. The
    // row tint, selection and bar stay in the visible width; only the text
    // moves sideways.
    .when(Boolean(cursor), (e) =>
      e
        .child(div().absolute().inset_0().bg(cursor))
        .child(div().absolute().top_0().bottom_0().left_0().w(2).bg(ctx.focused ? t.accent : t.dim)))
    .on_mouse_down("left", (e, cx) => ctx.onDown(index, e, cx, side))
    .on_mouse_move((_e, cx) => ctx.onMove(index, cx))
    // The text sits in a layer pushed left by the sideways offset, so the
    // tail of a line wider than the pane comes into view; the row clips it.
    // Note cards and the composer aren't in this layer, so they keep the
    // pane's width.
    .child(
      h_flex()
        .absolute()
        .top_0()
        .bottom_0()
        .left(-offset)
        .right_0()
        .items_center()
        .children(
          placeSpans(row.s.map(([text, fg, bg]) => {
            // An unchanged row's gutter is its new number: the left half's is the old one.
            if (fg === "@gutter" && side === "left") text = `${String(row.o).padStart(text.length - 1)} `;
            if (fg === "@gutter" && ctx.relative) [text, fg] = relativeGutter(text, line, ctx.cursorLine ?? ctx.cursor);
            // A span tinted like its row is painted once: twice would stack the
            // translucent tint (darker boxes behind the text).
            const own = Boolean(bg) && !selected && bg !== row.bg;
            const behind = [selected ? t.selection : row.bg && color(row.bg, t), cursor, own && color(bg, t)].filter(Boolean);
            const span = div().whitespace_nowrap().child(text.replace(/ /g, "\u00a0"));
            const el = span.when(Boolean(fg), (e) => e.text_color(readable(color(fg, t), behind, t))).when(own, (e) => e.bg(color(bg, t)));
            return { text, el };
          }), ctx.columnWidth),
        ),
    );
}

// The gutter in relative numbers (vim's relativenumber with number): the
// cursor's row keeps its file line number, brighter; every other row says how
// many rows away it is, what 5j counts. The engine's width, so nothing shifts.
export function relativeGutter(text, index, cursor) {
  if (index === cursor) return [text, "@gutter_now"];
  return [`${String(Math.abs(index - cursor)).padStart(text.length - 1)} `, "@gutter"];
}

// The cursor row's wash: the theme's text colour at 10% (6% when the pane
// isn't focused), lighter on a dark theme and darker on a light one.
function cursorTint(t, focused) {
  return `${String(t.foreground).slice(0, 7)}${focused ? "1a" : "0f"}`;
}

function noteCard(note, ctx) {
  const { t } = ctx;
  return v_flex()
    .id(`note-${note.id}`)
    .w_full()
    .flex_none()
    .py(4)
    .pl(44)
    .pr(10)
    .font_family(ctx.uiFont)
    .child(
      v_flex()
        .rounded(8)
        .border_1()
        .border_color(t.accent)
        .bg(t.raised)
        .pl(10)
        .pr(4)
        .py(4)
        .child(
          h_flex()
            .h(20)
            .items_center()
            .child(div().flex_1().text_size(11).text_color(t.accent).child(`note · ${noteLines(note, true)}`))
            .child(iconButton(t, `note-x-${note.id}`, "x", "Delete note", (cx) => ctx.onDeleteNote(note, cx), { size: 18 })),
        )
        .children(note.text.split("\n").map((l) => div().h(NOTE_LINE).text_size(12).text_color(t.foreground).truncate().child(l || " "))),
    );
}

function composer(ctx) {
  const { t } = ctx;
  return v_flex()
    .id("gitview-composer")
    .w_full()
    .h(COMPOSER)
    .flex_none()
    .py(4)
    .pl(44)
    .pr(10)
    .font_family(ctx.uiFont)
    .child(
      v_flex()
        .rounded(8)
        .border_1()
        .border_color(t.accent)
        .bg(t.surface)
        .px(10)
        .py(6)
        .gap(4)
        .on_mouse_down("left", (_e, cx) => cx.stop_propagation())
        .child(div().text_size(11).text_color(t.accent).child(`${ctx.pending.edit ? "edit note" : "new note"} · ${noteLines(ctx.pending, true)} · enter saves · esc cancels`))
        .child(Textarea.new(ctx.composer).h(52).text_size(12).text_color(t.foreground)),
    );
}

// Anchor on the new side when present; deletion-only selections use the
// old side, and so do removed lines selected on the old half (`oldHalf`,
// side by side). Never mix the two coordinate systems in one range.
// Include the TUI's snippet (marker + text, at most 40 lines).
export function noteRange(diff, a, b, oldHalf = false) {
  const nums = { new: [], old: [] };
  let removed = false;
  let snippet = "";
  for (let i = a; i <= b; i++) {
    const r = diff.rows[i];
    if (!r || r.k === "fold") continue;
    if (r.k === "del") removed = true;
    if (r.n > 0) nums.new.push(r.n);
    if (r.o > 0) nums.old.push(r.o);
    if (r.m && snippet.split("\n").length <= 40) snippet += `${r.m}\n`;
  }
  const side = nums.new.length && !(oldHalf && removed) ? "new" : "old";
  const real = nums[side];
  if (!real.length) return null;
  return { side, start: Math.min(...real), end: Math.max(...real), snippet };
}
