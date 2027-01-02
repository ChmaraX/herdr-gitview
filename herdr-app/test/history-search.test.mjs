// `/` in the history view: filters the commits as you type.
import { world, reset } from "./stub.mjs";
import { test } from "node:test";
import assert from "node:assert/strict";
const { History } = await import("../mods/gitview/history.js");
const { handleKey } = await import("../mods/gitview/keys.js");
const { keyEvent } = await import("../mods/gitview/modkit.js");
const { MODES } = await import("../mods/gitview/modes.js");

const commits = [
  { sha: "aaa1112223", short: "aaa1112", author: "Ann", subject: "fix(nvim): keymaps", refs: ["HEAD -> main"] },
  { sha: "bbb1112223", short: "bbb1112", author: "Bob", subject: "Add README", refs: ["tag: v1.0"] },
  { sha: "ccc1112223", short: "ccc1112", author: "Ann", subject: "docs: readme table", refs: [] },
];

function view() {
  reset();
  world.readTextFile = async () => JSON.stringify({ bin: "gitview-test" });
  const calls = [];
  world.exec = async (_bin, args) => { calls.push(args); return { code: 0, stdout: JSON.stringify({ commits }) }; };
  const history = new History(false);
  history.commits = commits;
  const loads = [];
  const v = {
    mode: "log", history, calls, ran: loads, opened: [], work: { where: { root: "/r", on: null }, status: { branch: "main" } }, reveal() {},
    setMode(m) { this.mode = m; },
    loads: { run: (_cx, what, work) => loads.push(what === "log" ? work() : what), shown: () => false },
  };
  v.type = (...keys) => keys.map((k) => handleKey(v, keyEvent(k), {}));
  v.subjects = () => v.history.shown().map((c) => c.subject);
  v.done = () => Promise.all(loads);
  return v;
}

test("typing filters by subject, any case, and every word must match", () => {
  const v = view();
  v.type("/", ..."readme");
  assert.deepEqual(v.subjects(), ["Add README", "docs: readme table"]);
  v.type("space", ..."ann");
  assert.deepEqual(v.subjects(), ["docs: readme table"]);
  v.type("backspace", "backspace", "backspace", "backspace");
  assert.equal(v.subjects().length, 2);
});

test("author, sha and refs match too", () => {
  for (const [q, want] of [["bob", 1], ["ccc1112223", 1], ["v1.0", 1], ["main", 1], ["zzz", 0]]) {
    const v = view();
    v.type("/", ...q);
    assert.equal(v.subjects().length, want, q);
  }
});

test("a sha matches from its start only, also next to other words", () => {
  for (const [q, want] of [["111", 0], ["CCC1", 1], ["ccc1 readme", 1], ["ccc1 bob", 0]]) {
    const v = view();
    v.type("/", ...[...q].map((k) => (k === " " ? "space" : k)));
    assert.equal(v.subjects().length, want, q);
  }
});

test("while typing, the view's keys are text (j, l, ?, w)", () => {
  const v = view();
  v.type("/", "j", "l", "?", "w");
  assert.equal(v.history.query, "jl?w");
  assert.equal(v.mode, "log");
});

test("enter keeps the filter and gives j/k back; the selection is of the found ones", () => {
  const v = view();
  v.type("/", ..."readme", "enter", "j");
  assert.equal(v.history.query, "readme");
  assert.equal(v.history.current().short, "ccc1112");
  v.type("j");
  assert.equal(v.history.current().short, "ccc1112");
});

test("esc drops the search and stays on the commit; esc again goes back", () => {
  const v = view();
  v.type("/", ..."readme", "down", "escape");
  assert.equal(v.mode, "log");
  assert.equal(v.subjects().length, 3);
  assert.equal(v.history.current().short, "ccc1112");
  v.type("escape");
  assert.equal(v.mode, "files");
  const w = view();
  w.type("/", ..."bob", "enter", "escape"); // not typing any more
  assert.equal(w.mode, "log");
  assert.equal(w.history.current().short, "bbb1112");
});

test("chords stay the app's, and nothing found opens nothing", () => {
  const v = view();
  v.type("/", ..."zzz");
  assert.equal(handleKey(v, { key: "e", key_char: "e", modifiers: { platform: true } }, {}), false);
  assert.equal(v.history.query, "zzz");
  assert.equal(v.history.current(), null);
  v.type("enter", "enter");
  assert.equal(v.ran.includes("commit-files"), false);
  v.type("escape", "/", ..."bob", "enter", "enter"); // one found: it opens
  assert.equal(v.ran.includes("commit-files"), true);
});

test("the search loads the older commits once; an older reply never replaces it", async () => {
  const v = view();
  const slow = [];
  world.exec = (_bin, args) => new Promise((done) => slow.push({ args, reply: (list) => done({ code: 0, stdout: JSON.stringify({ commits: list }) }) }));
  const first = v.history.load(v.work.where);
  v.type("/", "a", "escape", "/");
  for (let i = 0; i < 20 && slow.length < 2; i++) await new Promise((r) => setTimeout(r, 1));
  assert.equal(slow.length, 2);
  const limit = ({ args }) => Number(args[args.indexOf("--limit") + 1]);
  assert.ok(limit(slow[1]) > limit(slow[0]));
  slow[1].reply(commits);
  slow[0].reply(commits.slice(0, 1));
  await first;
  await new Promise((r) => setTimeout(r, 5));
  assert.equal(v.history.commits.length, 3);
});

test("/ loads the older commits again after a load that failed", async () => {
  const v = view();
  const works = world.exec;
  world.exec = async () => { throw new Error("timed out"); };
  v.type("/", "a", "escape");
  const [failed] = await Promise.allSettled(v.ran);
  assert.equal(failed.status, "rejected");
  world.exec = works;
  v.type("/", "escape");
  await v.ran.at(-1);
  assert.equal(v.calls.length, 1);
  v.type("/"); // it has them now
  assert.equal(v.ran.length, 2);
});

test("the keys card and the footer offer it, and the view draws with it", () => {
  const v = view();
  assert.ok(MODES.log.keys.some((e) => e.caps.includes("/") && e.rank));
  v.type("/", "a");
  MODES.log.header(v, {});
});
