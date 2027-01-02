// The search (`/`) of the list's views: the history's commits, the changed
// files and a commit's files. What's searched (`s`: History, FileList) holds
// `query` and `typing`; while typing, every plain key is the query's (keys.js).

import { div } from "gpui-kit";
import { h_flex } from "gpui-base";

// A test for `query`: every word of it is in the text, or starts the sha (a
// commit's: "59" is somewhere in many), in any case.
export function matcher(query) {
  const words = query.toLowerCase().split(/\s+/).filter(Boolean);
  return (text, sha = "") => {
    const low = text.toLowerCase();
    return words.every((w) => low.includes(w) || sha.startsWith(w));
  };
}

// The footer's keycaps while the query is typed (keymap.js entries; the keys
// themselves are searchKey's).
export const TYPING_KEYS = [
  { caps: ["enter"], label: "keep filter", rank: 1, on: {} },
  { caps: ["up", "down"], label: "move", rank: 2, on: {} },
  { caps: ["escape"], label: "end search", rank: 3, on: {} },
];

// A key while the query is typed. `on`: {move(delta), enter(), end(), typed()}.
// False for chords left to the app.
export function searchKey(s, e, on) {
  const m = e.modifiers ?? {};
  if (m.platform || m.control || m.alt) return false;
  if (e.key === "escape") on.end();
  else if (e.key === "enter") {
    s.typing = false;
    on.enter?.();
  } else if (e.key === "down" || e.key === "up") on.move(e.key === "down" ? 1 : -1);
  else {
    const char = e.key_char ?? (e.key === "space" ? " " : e.key.length === 1 ? (m.shift ? e.key.toUpperCase() : e.key) : "");
    if (e.key === "backspace") s.search([...s.query].slice(0, -1).join(""));
    else if (char >= " ") s.search(s.query + char);
    on.typed();
  }
  return true;
}

// The query under the header, while it's typed or filters (else null);
// `count`: what it found; a click edits it.
export function searchBar(t, s, count, onEdit) {
  if (!s || (!s.typing && !s.query)) return null;
  return h_flex()
    .id("gitview-search")
    .h(30)
    .flex_none()
    .mx(6)
    .mt(6)
    .px(8)
    .gap(6)
    .items_center()
    .rounded(7)
    .border_1()
    .border_color(s.typing ? t.accent : t.border)
    .on_click((_e, cx) => { onEdit(cx); cx.notify(); })
    .child(div().flex_none().text_color(t.accent).child("/"))
    .child(div().flex_1().min_w(0).truncate().text_color(t.foreground).child(s.query + (s.typing ? "▏" : "")))
    .child(div().flex_none().text_size(11).text_color(t.dim).child(String(count)));
}
