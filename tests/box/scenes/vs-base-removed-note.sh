#!/usr/bin/env bash
# side: app
# Scene (#42): a feature branch whose commit removed a line of main's file. In
# the Changes panel, `w` ("vs main") shows the branch's diff. Click the removed
# line, press `a`, write a note, enter: its card shows. Then `p` opens the send
# dialog. The message the agent gets says the line numbers are main's (the
# merge-base's), not the file on disk's: the dialog doesn't show it, so the
# check asks the app's own engine for it from the saved note, as `p` does
# (the app's actions.js sendNotes: the notes without their ids).
#   tests/box/box scene <item> tests/box/scenes/vs-base-removed-note.sh --run before
set -euo pipefail
R=/tmp/scene-repo
NOTE='why drop the tax?'
case ${1:?setup, play, check or crop} in
  setup)
    rm -rf "$R"; mkdir -p "$R"
    git -C "$R" init -q -b main
    git -C "$R" config user.email scene@box; git -C "$R" config user.name scene
    printf 'function total(cart) {\n  const tax = cart.sum * 0.2;\n  return cart.sum + tax;\n}\n' >"$R/cart.js"
    git -C "$R" add -A; git -C "$R" commit -qm init
    git -C "$R" switch -qc feature/no-tax
    printf 'function total(cart) {\n  return cart.sum;\n}\n' >"$R/cart.js"
    git -C "$R" commit -qam "no tax"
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
  play) # the diff's rows from y 131, 18 px each: row 2 is `- const tax = …` (removed)
    app sequence '[["move",700,500,760,149,15],["sleep",0.3],["click",760,149],["sleep",0.8]]'
    app do gitview-diff.key:a >/dev/null
    sleep 1
    app type "$NOTE"
    sleep 0.5
    app key Return
    sleep 1.5
    # Without notes in vs base the typing reaches the list (enter opens nvim
    # in the diff pane's place): `p` may find no pane, and check says why.
    app do gitview-diff.key:p >/dev/null || true
    sleep 2
    ;;
  check)
    notes=$(app shared 's.get("gitview.notes")')
    echo "--- gitview.notes: $notes"
    grep -q "$NOTE" <<<"$notes" || { echo "FAIL in vs base, a note on a removed line isn't kept"; exit 1; }
    [ "$(app status | python3 -c 'import json,sys; print(json.load(sys.stdin).get("overlays"))')" = "['gitview-agents']" ] ||
      { echo "FAIL p didn't open the send dialog"; exit 1; }
    plain=$(python3 -c 'import json,sys; print(json.dumps([{k: v for k, v in n.items() if k != "id"} for n in json.loads(sys.argv[1])[":'"$R"'"]]))' "$notes")
    sent=$("$HOME/app/home/mods/gitview/bin/herdr-gitview" json notes -- "$plain")
    echo "--- the message for the agent: $sent"
    grep -q 'cart.js:2-2 (removed lines, numbered as in main @' <<<"$sent" ||
      { echo "FAIL the message for the agent doesn't say the removed line's number is main's"; exit 1; }
    echo "ok: the vs-base note on a removed line is kept and sent as main's line numbers"
    ;;
  crop) echo '690:740:590:44' ;;
esac
