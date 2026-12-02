#!/usr/bin/env bash
# side: app
# Scene (#42): in "vs base" the branch's committed file can't be discarded. `x`
# in the diff pane must say so in its footer ("can't discard it: …"); before
# #42 the key handler cleared the message it had just set, so `x` did nothing
# visible.
#   tests/box/box scene <item> tests/box/scenes/vs-base-discard-says-why.sh --run before
set -euo pipefail
R=/tmp/scene-repo
case ${1:?setup, play, check or crop} in
  setup)
    rm -rf "$R"; mkdir -p "$R"
    git -C "$R" init -q -b main
    git -C "$R" config user.email scene@box; git -C "$R" config user.name scene
    printf 'function total(cart) {\n  return cart.sum;\n}\n' >"$R/cart.js"
    git -C "$R" add -A; git -C "$R" commit -qm init
    git -C "$R" switch -qc feature/discount
    printf 'function total(cart) {\n  return cart.sum * 0.9;\n}\n' >"$R/cart.js"
    git -C "$R" commit -qam "discount"
    app space "$R" >/dev/null
    app changes
    sleep 4
    app do gitview.key:w >/dev/null
    sleep 2
    app do gitview.click:cart.js >/dev/null
    app until '[ "$(app view path)" = cart.js ]' 20
    sleep 1
    app move 700 500 700 500
    ;;
  play) # click the diff, then x
    app sequence '[["move",700,500,760,149,15],["sleep",0.3],["click",760,149],["sleep",0.8]]'
    app do gitview-diff.key:x >/dev/null
    sleep 1.5
    ;;
  check)
    flash=$(app drew flash)
    echo "--- the diff pane's footer message: '$flash'"
    [ -n "$(git -C "$R" status --porcelain)" ] && { echo "FAIL x changed the repo"; exit 1; }
    grep -q "can't discard it" <<<"$flash" ||
      { echo "FAIL x in vs base does nothing visible: no 'can't discard it' in the footer"; exit 1; }
    echo "ok: x in vs base says why it can't discard"
    ;;
  crop) echo '690:740:590:44' ;;
esac
