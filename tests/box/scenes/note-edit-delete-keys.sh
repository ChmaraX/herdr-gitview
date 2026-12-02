#!/usr/bin/env bash
# side: app
# Scene (#42): a note on an uncommitted change, written in setup. In the diff
# pane, on the note's line: `e` puts its text in the composer, typing adds to
# it, enter saves the new text; then `d` deletes the note. Before #42 `e`
# opened the editor and `d` did nothing: a note could change or go only with
# the mouse.
#   tests/box/box scene <item> tests/box/scenes/note-edit-delete-keys.sh --run before
set -euo pipefail
R=/tmp/scene-repo
notes() { app shared 's.get("gitview.notes", {}).get(":'"$R"'", [])'; }
case ${1:?setup, play, check or crop} in
  setup)
    rm -rf "$R"; mkdir -p "$R"
    git -C "$R" init -q -b main
    git -C "$R" config user.email scene@box; git -C "$R" config user.name scene
    printf 'function total(cart) {\n  return cart.sum;\n}\n' >"$R/cart.js"
    git -C "$R" add -A; git -C "$R" commit -qm init
    printf 'function total(cart) {\n  return cart.sum * 0.9;\n}\n' >"$R/cart.js"
    app space "$R" >/dev/null
    app changes
    app until '[ "$(app view path)" = cart.js ]' 20
    sleep 1
    # The note: the diff's row 3 (y 167) is `+  return cart.sum * 0.9;`.
    app sequence '[["click",760,167],["sleep",0.6]]'
    app do gitview-diff.key:a >/dev/null
    sleep 0.8
    app type "use a constant"
    app key Return
    app until '[ "$(notes)" != "[]" ]' 10
    app move 700 600 700 600
    sleep 1
    ;;
  play) # on the note's line: e, type, enter; then d
    app sequence '[["move",700,600,760,167,15],["sleep",0.3],["click",760,167],["sleep",0.8]]'
    # Without the keys `e` opens nvim in the diff pane's place: the keys
    # after it have no pane to reach (`|| true`), and check says what's wrong.
    app do gitview-diff.key:e >/dev/null || true
    sleep 1
    app key End
    app type " for the discount"
    sleep 0.5
    app key Return
    sleep 1.5
    notes >/tmp/after-edit.json
    app do gitview-diff.key:d >/dev/null || true
    sleep 1.5
    ;;
  check)
    echo "--- after e + enter: $(cat /tmp/after-edit.json)"
    echo "--- after d: $(notes)"
    grep -q '"use a constant for the discount"' /tmp/after-edit.json ||
      { echo "FAIL e on a note's line doesn't let you rewrite the note"; exit 1; }
    [ "$(notes)" = "[]" ] || { echo "FAIL d on a note's line doesn't delete the note"; exit 1; }
    echo "ok: e rewrote the note, d deleted it"
    ;;
  crop) echo '690:740:590:44' ;;
esac
