#!/usr/bin/env bash
# side: app
# Scene (#42, the whole flow by real keys): a branch whose commit
# removed main's tax line and changed the return. In "vs main": a note on the
# removed line 2 (a), a note on the added line (j j a), `e` on the removed
# line's note rewrites it, `d` on the added line's note deletes it, `p` and
# enter place the notes in a stand-in agent's input. The agent must get the
# rewritten note, numbered as in main @ the merge-base, and not the deleted one.
#   tests/box/box scene <item> tests/box/scenes/vs-base-full-flow.sh --run before
set -euo pipefail
R=/tmp/scene-repo
AGENT_LOG=/tmp/agent.log
notes() { app shared 's.get("gitview.notes", {}).get(":'"$R"'", [])'; }
list_header() {
  . /home/box/app/env
  cat "$HERDR_APP_HOME"/data/gitview/trace/*.jsonl 2>/dev/null | python3 -c '
import json, sys
v = ""
for l in sys.stdin:
    if "\"kind\":\"draw\"" in l:
        d = json.loads(l)
        if d.get("mod") == "list" and d.get("mode") == "files": v = d.get("header", "")
print(v)'
}
export -f list_header
case ${1:?setup, play, check or crop} in
  setup)
    rm -rf "$R" "$AGENT_LOG" "$AGENT_LOG.json"; mkdir -p "$R"
    git -C "$R" init -q -b main
    git -C "$R" config user.email scene@box; git -C "$R" config user.name scene
    printf 'function total(cart) {\n  const tax = cart.sum * 0.2;\n  return cart.sum + tax;\n}\n' >"$R/cart.js"
    git -C "$R" add -A; git -C "$R" commit -qm init
    git -C "$R" switch -qc feature/no-tax
    printf 'function total(cart) {\n  return cart.sum;\n}\n' >"$R/cart.js"
    git -C "$R" commit -qam "no tax"
    # The repo's space runs the stand-in agent (reports idle, takes bracketed
    # paste) in its terminal, as herdr-app/e2e/run.sh does: one space, so the
    # panel can only show this repo.
    app do space.new --name scene-repo --folder "$R" --argv "[\"/usr/bin/env\",\"DUMMY_LOG=$AGENT_LOG\",\"python3\",\"-u\",\"$HOME/src/herdr-app/e2e/dummy-agent.py\"]" >/dev/null
    app until "[ -e $AGENT_LOG.json ]" 40 || { echo "setup: the stand-in agent didn't start"; exit 1; }
    app changes
    # The list's header as it last drew it: "worktree 0 files", "branch 1 files".
    app until '[ "$(list_header)" = "worktree 0 files" ]' 30 || { echo "setup: the list didn't load (header: $(list_header))"; exit 1; }
    app do gitview.key:w >/dev/null
    app until '[ "$(list_header)" = "branch 1 files" ]' 20 || { echo "setup: w didn't switch to vs main (header: $(list_header))"; exit 1; }
    app do gitview.click:cart.js >/dev/null
    app until '[ "$(app view path)" = cart.js ]' 20 || { echo "setup: cart.js didn't open"; exit 1; }
    sleep 1
    app move 700 500 700 500
    ;;
  play) # rows from y 131, 18 px each: 1 ctx, 2 `- const tax` (old 2), 3 `- return … + tax` (old 3), 4 `+ return cart.sum` (new 2)
    app sequence '[["move",700,500,760,149,15],["sleep",0.3],["click",760,149],["sleep",0.8]]'
    app key a; sleep 0.8
    app type "why drop the tax?"; app key Return; sleep 1.2
    notes >/tmp/n1.json
    app key j; app key j; sleep 0.5          # the added line (new 2)
    app key a; sleep 0.8
    app type "return the sum as is?"; app key Return; sleep 1.2
    notes >/tmp/n2.json
    app key k; app key k; sleep 0.5          # back on the removed line 2
    app key e; sleep 0.8
    app key End; app type " it was 20%"; app key Return; sleep 1.2
    notes >/tmp/n3.json
    app key j; app key j; sleep 0.5          # the added line's note
    app key d; sleep 1.2
    notes >/tmp/n4.json
    app key p; sleep 2                       # the send dialog
    app do gitview-agents.key:enter >/dev/null || true
    sleep 2
    ;;
  check)
    mb=$(git -C "$R" merge-base main HEAD | cut -c1-7)
    for i in 1 2 3 4; do echo "--- notes after step $i: $(cat /tmp/n$i.json)"; done
    input=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["input"])' "$AGENT_LOG.json")
    echo "--- the agent's input:"; echo "$input"
    python3 - /tmp/n1.json /tmp/n2.json /tmp/n3.json /tmp/n4.json <<'PY' || exit 1
import json, sys
n1, n2, n3, n4 = (json.load(open(p)) for p in sys.argv[1:])
def fail(m): print("FAIL", m); sys.exit(1)
if [(n["side"], n["start"], n["section"]) for n in n1] != [("old", 2, "branch")]: fail("a on the removed line 2 of vs base saves no old-side note")
if n1[0].get("base", {}).get("label") != "main": fail("the removed-line note doesn't keep its base")
if sorted((n["side"], n["start"]) for n in n2) != [("new", 2), ("old", 2)]: fail("a on the added line saves no new-side note next to the first")
old = [n for n in n3 if n["side"] == "old"]
if not old or old[0]["text"] != "why drop the tax? it was 20%": fail(f"e didn't rewrite the removed line's note: {n3}")
if [n["side"] for n in n4] != ["old"]: fail(f"d on the added line's note didn't delete it (only it): {n4}")
PY
    grep -qF "cart.js:2-2 (removed lines, numbered as in main @ $mb) — why drop the tax? it was 20%" <<<"$input" ||
      { echo "FAIL the agent didn't get the rewritten note numbered as in main @ $mb"; exit 1; }
    grep -q "return the sum as is" <<<"$input" && { echo "FAIL the deleted note reached the agent"; exit 1; }
    [ "$(notes)" = "[]" ] || { echo "FAIL the sent note stays in the list"; exit 1; }
    echo "ok: vs base took a note on a removed and an added line, e rewrote one, d deleted the other, p placed the rest in the agent's input numbered as in main @ $mb"
    ;;
  crop) echo '590:740:590:44' ;;
esac
