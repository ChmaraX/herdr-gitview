// The folder of the focused OpenCode pane's session. The pane's cwd is the
// OpenCode process folder. OpenCode keeps the selected session in its own
// location.directory and does not chdir when a session moves into a worktree,
// so the two can disagree.
//
// The TUI reports the session ID through Herdr. The OpenCode API knows that
// session's folder (`opencode api get /api/session/<id>`). The ID is read
// from the terminal's agent report or its records. When both are missing (an
// idle pane drops the report), the terminal title is matched against
// `opencode api session.list`.
//
// The last folder per terminal is kept, so an idle pane keeps the right
// panel. One API call per focused OpenCode pane per DIR_TTL.

import { exec, focused, panes, terminals } from "herdr";

const CMD = "opencode";
const DIR_TTL = 5000;
const LIST_TTL = 15000;

const ids = new Map(); // terminal address -> session id
const dirs = new Map(); // session id -> { dir, at }
const seen = new Map(); // terminal address -> last resolved folder
let list = { at: 0, rows: [] };
let running = false;

const isOpenCode = (p) =>
  p?.app === "opencode" || p?.program?.key === "opencode" || p?.program?.name === "OpenCode";

const clean = (s) => (s ?? "").replace(/^OC \| /, "").trim();

const dirIn = (out) => {
  const d = out?.data?.location?.directory;
  return typeof d === "string" && d.startsWith("/") ? d : null;
};

function fromReport(t) {
  const r = t?.report;
  if (!r) return null;
  const direct = r.agent_session_id ?? r.session_id ?? r.sessionID;
  if (typeof direct === "string" && direct) return direct;
  const s = r.agent_session ?? r.session;
  if (typeof s === "string" && s) return s;
  if (s?.kind === "id" && typeof s.value === "string" && s.value) return s.value;
  return null;
}

function fromRecords(t) {
  const recs = t?.records;
  if (!recs || typeof recs !== "object") return null;
  const title = clean(t?.report?.title ?? t?.title);
  const rows = Object.entries(recs).filter(([, v]) => v && (!title || !v.title || v.title === title));
  const all = Object.entries(recs);
  const hit = rows[rows.length - 1] ?? all[all.length - 1];
  return hit?.[0] ?? null;
}

function idOf(terminal) {
  const t = terminals().find((x) => x.address === terminal);
  return fromReport(t) ?? fromRecords(t) ?? ids.get(terminal) ?? null;
}

function titleOf(terminal) {
  const t = terminals().find((x) => x.address === terminal);
  return clean(t?.report?.title ?? t?.title);
}

async function ask(id) {
  const r = await exec(CMD, ["api", "get", `/api/session/${id}`], { timeout: 5000 });
  if (r.code !== 0) return null;
  try {
    return dirIn(JSON.parse(r.stdout));
  } catch {
    return null;
  }
}

async function sessionList() {
  if (Date.now() - list.at < LIST_TTL) return list.rows;
  const r = await exec(CMD, ["api", "session.list"], { timeout: 5000 });
  if (r.code !== 0) return list.rows;
  try {
    const rows = JSON.parse(r.stdout)?.data;
    if (Array.isArray(rows)) list = { at: Date.now(), rows };
  } catch {
    // keep the previous list
  }
  return list.rows;
}

async function byTitle(title) {
  const q = clean(title).replace(/…$/, "").trim();
  if (!q) return null;
  const rows = await sessionList();
  const hit = rows
    .filter((s) => {
      const t = clean(s?.title);
      return t && (t === q || t.startsWith(q)) && typeof s?.location?.directory === "string";
    })
    .sort((a, b) => (b.time?.updated ?? 0) - (a.time?.updated ?? 0))[0];
  return hit?.location?.directory ?? null;
}

// The last folder known for a terminal, or null. Synchronous for location().
export function sessionDir(terminal) {
  return terminal ? seen.get(terminal) ?? null : null;
}

// Resolve the focused OpenCode pane's session folder. Returns true when the
// folder changed, so the caller can refresh the list. A pane that is not
// OpenCode, or a remote space, is left to the pane cwd.
export async function resolveSessionDir({ local = true } = {}) {
  if (running || !local) return false;
  running = true;
  try {
    const terminal = focused()?.terminal;
    if (!terminal) return false;
    const p = panes().find((x) => x.terminal === terminal);
    // The TUI quit: the pane is a shell again, so its folder is the answer.
    if (!isOpenCode(p)) return seen.delete(terminal);

    const id = idOf(terminal);
    if (id) ids.set(terminal, id);

    let dir = null;
    const hit = id ? dirs.get(id) : null;
    if (id) {
      dir = hit && Date.now() - hit.at < DIR_TTL ? hit.dir : await ask(id);
      if (!dir) dir = hit?.dir ?? null;
      if (dir) dirs.set(id, { dir, at: Date.now() });
    }
    if (!dir) dir = await byTitle(titleOf(terminal));

    const before = seen.get(terminal);
    if (dir) seen.set(terminal, dir);
    return Boolean(dir) && before !== dir;
  } catch {
    return false;
  } finally {
    running = false;
  }
}
