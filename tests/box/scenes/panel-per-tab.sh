#!/usr/bin/env bash
# side: app
# Scene: the Changes panel per tab. Three tabs in one space: repo A, repo B
# and a plain folder. Changes in tab 1 (A), History (`l`), the second commit
# (`j`). Tab 2: gitview isn't open there, so the panel hides. Changes in tab 2:
# B's files. Back to tab 1: History, on the second commit, as it was left (no
# reload, no "Not a git repository"). Tab 3: hidden. Tab 1 again: still History.
#   tests/box/box scene <item> tests/box/scenes/panel-per-tab.sh --run before
set -euo pipefail
A=/tmp/scene-a B=/tmp/scene-b P=/tmp/scene-plain
STEPS=/tmp/scene-steps
repo() { # repo <dir> <file>: two commits, one change
  rm -rf "$1"; mkdir -p "$1"
  git -C "$1" init -q -b main
  git -C "$1" config user.email scene@box; git -C "$1" config user.name scene
  echo one >"$1/$2"; git -C "$1" add -A; git -C "$1" commit -qm "first in $(basename "$1")"
  echo two >>"$1/$2"; git -C "$1" commit -qam "second in $(basename "$1")"
  echo three >>"$1/$2"
}
tabs() { app ls | python3 -c 'import json,sys; d=json.load(sys.stdin); print(" ".join(t["id"] for s in d["spaces"] if s["active"] for t in s["tabs"]))'; }
# The list's last "draw" line (its trace): mode, header, body, the selection.
drawn() {
  . /home/box/app/env
  cat "$HERDR_APP_HOME"/data/gitview/trace/*.jsonl 2>/dev/null | python3 -c '
import json, sys
last = {}
for l in sys.stdin:
    if "\"kind\":\"draw\"" not in l or "\"mod\":\"list\"" not in l: continue
    try: d = json.loads(l)
    except ValueError: continue
    if d["t"] >= last.get("t", 0): last = d
print(json.dumps({k: last.get(k) for k in ("mode", "header", "body", "selected")}))'
}
# What the person sees now, one line into the steps file: the tab (1 2 3),
# the panel, and the list as drawn.
note() {
  local i=0 n=0 t
  for t in $(tabs); do i=$((i + 1)); [ "$t" = "$(app tab)" ] && n=$i; done
  echo "$1 tab=$n panel=$(app panel | tr ' ' :) list=$(drawn)" >>"$STEPS"
}
export -f tabs drawn note
case ${1:?setup, play, check or crop} in
  setup)
    repo "$A" cart.txt; repo "$B" shop.txt
    rm -rf "$P" "$STEPS"; mkdir -p "$P"
    app space "$A" >/dev/null
    sleep 1
    S=$(app ls | python3 -c 'import json,sys; print([s["id"] for s in json.load(sys.stdin)["spaces"] if s["active"]][0])')
    app do tab.new --space "$S" --folder "$B" >/dev/null
    app do tab.new --space "$S" --folder "$P" >/dev/null
    app do tab.select --index 1 >/dev/null
    app until '[ "$(tabs | wc -w)" = 3 ]' 10
    sleep 1.5
    ;;
  play)
    app changes
    app until '[ "$(app view path)" = cart.txt ]' 8
    sleep 1
    app do gitview.key:l >/dev/null
    sleep 1.2
    app do gitview.key:j >/dev/null
    sleep 1.2
    note "history-in-1"
    app do tab.select --index 2 >/dev/null
    sleep 1.5
    note "arrive-2"
    app changes
    app until '[ "$(app view path)" = shop.txt ]' 4 || true
    sleep 1.2
    note "open-2"
    date +%s%3N >/tmp/scene-back-at
    app do tab.select --index 1 >/dev/null
    sleep 1.5
    note "back-1"
    app do tab.select --index 3 >/dev/null
    sleep 1.5
    note "arrive-3"
    app do tab.select --index 1 >/dev/null
    sleep 1.5
    note "again-1"
    ;;
  check)
    cat "$STEPS"
    fail() { echo "FAIL $*"; exit 1; }
    line() { grep "^$1 " "$STEPS" || fail "no step $1 (the play broke)"; }
    has() { line "$1" | grep -qF -- "$2"; }
    has history-in-1 '"mode": "log"' || fail "tab 1: History (l) didn't show"
    has arrive-2 'panel=hidden' || fail "tab 2, where gitview isn't open: the panel still shows ($(line arrive-2))"
    has open-2 'panel=open:changes' && has open-2 '"header": "worktree 1 files"' || fail "Changes in tab 2: not B's one changed file ($(line open-2))"
    has history-in-1 '"selected": "commit 1"' || fail "tab 1: j didn't select the second commit ($(line history-in-1))"
    for s in back-1 again-1; do
      has $s 'panel=open:changes' || fail "back in tab 1: the panel doesn't show gitview ($(line $s))"
      has $s '"mode": "log"' && has $s '"selected": "commit 1"' || fail "back in tab 1: History on the second commit is gone ($(line $s))"
    done
    has arrive-3 'panel=hidden' || fail "tab 3, never opened: the panel shows ($(line arrive-3))"
    . /home/box/app/env
    # Switching back to tab 1 loads nothing: no status in the 1.5 s after it.
    back=$(cat /tmp/scene-back-at)
    loads=$(cat "$HERDR_APP_HOME"/data/gitview/trace/*.jsonl | python3 -c '
import json, sys
t0 = int(sys.argv[1]); n = 0
for l in sys.stdin:
    try: d = json.loads(l)
    except ValueError: continue
    if d.get("kind") == "exec" and d.get("op") == "status" and t0 <= d.get("start", d["t"]) <= t0 + 1500: n += 1
print(n)' "$back")
    [ "$loads" = 0 ] || fail "switching back to tab 1 loaded its status again ($loads status calls)"
    sel=$(cat "$HERDR_APP_HOME"/data/gitview/trace/*.jsonl | grep -c '"Not a git repository"' || true)
    [ "$sel" = 0 ] || fail "the list said \"Not a git repository\""
    open=$(app shared 'sorted(s.get("gitview.tabs", {}).keys())')
    [ "$(echo "$open" | python3 -c 'import json,sys; print(len(json.load(sys.stdin)))')" = 2 ] || fail "gitview should be open in tabs 1 and 2 only: $open"
    echo "ok: each tab keeps its own gitview; tabs without one hide the panel"
    ;;
  crop) echo '1280:820:0:0' ;;
esac
