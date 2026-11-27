#!/usr/bin/env bash
# side: app
# Scene (#42): a key's message in the FILE LIST stays in its footer. b.js is
# staged; on its row in the list, `x` can't discard (the list discards only
# unstaged changes) and says "can't discard in staged changes". Before #42 the
# list's key handler cleared the message the key had just set, so x did
# nothing visible. The diff pane had its own fix (#40); both now keep a key's
# message the same way (modkit.js Flash.mark/clearOlder).
#   tests/box/box scene <item> tests/box/scenes/list-key-message-stays.sh --run before
set -euo pipefail
R=/tmp/scene-repo
# The list's last drawn footer message (its trace's `flash`).
list_flash() {
  . /home/box/app/env
  cat "$HERDR_APP_HOME"/data/gitview/trace/*.jsonl 2>/dev/null | python3 -c '
import json, sys
v = ""
for l in sys.stdin:
    if "\"kind\":\"draw\"" not in l: continue
    d = json.loads(l)
    if d.get("mod") == "list" and d.get("flash") is not None: v = d["flash"]
    elif d.get("mod") == "list" and "flash" in d: v = ""
print(v)'
}
case ${1:?setup, play, check or crop} in
  setup)
    rm -rf "$R"; mkdir -p "$R"
    git -C "$R" init -q -b main
    git -C "$R" config user.email scene@box; git -C "$R" config user.name scene
    printf 'function total(cart) {\n  return cart.sum;\n}\n' >"$R/cart.js"
    git -C "$R" add -A; git -C "$R" commit -qm init
    printf 'function total(cart) {\n  return cart.sum * 0.9;\n}\n' >"$R/cart.js"
    git -C "$R" add cart.js
    app space "$R" >/dev/null
    app changes
    app until '[ "$(app view path)" = cart.js ]' 20
    sleep 1
    app move 700 600 700 600
    ;;
  play) # the staged row in the list (its keyboard too), then x as a real key
    app do gitview.click:cart.js >/dev/null
    sleep 0.8
    app key x
    sleep 1.5
    ;;
  check)
    flash=$(list_flash)
    echo "--- the file list's footer message: '$flash'"
    [ "$(git -C "$R" diff --cached --name-only)" = cart.js ] || { echo "FAIL x changed the repo"; exit 1; }
    grep -q "can't discard in" <<<"$flash" ||
      { echo "FAIL x on a staged row in the list does nothing visible: no 'can't discard in …' in its footer"; exit 1; }
    echo "ok: x on a staged row says why it can't discard, and the message stays"
    ;;
  crop) echo '590:740:590:44' ;;
esac
