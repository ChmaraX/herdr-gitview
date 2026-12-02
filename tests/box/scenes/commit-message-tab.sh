#!/usr/bin/env bash
# side: app
# Scene (#39): gitview in its own tab (cmd-g; ctrl-alt-g on Linux), one staged file.
# The diff pane has the app's focus; click into the commit box, type "bad", Esc back
# to the rows, `c` into the box again, type " mood", Enter. The box keeps the keys
# each time: the repo gets the commit "bad mood", and the app's focus ring ends on
# the list's pane (not the diff pane).
#   tests/box/box scene <item> tests/box/scenes/commit-message-tab.sh --run before
# Letters the list has no key for (b a d m o) and `j` (one row: no move), so keys
# that reach the list do nothing there.
set -euo pipefail
R=/tmp/scene-repo
case ${1:?setup, play, check or crop} in
  setup)
    rm -rf "$R"; mkdir -p "$R"
    git -C "$R" init -q -b main
    git -C "$R" config user.email scene@box; git -C "$R" config user.name scene
    printf 'cart\n' >"$R/cart.txt"; git -C "$R" add -A; git -C "$R" commit -qm init
    printf 'cart\ncheckout button\n' >"$R/cart.txt"; git -C "$R" add -A
    app space "$R" >/dev/null
    # The window has the X keyboard focus, as on a desktop: without it the commit
    # box sends no focus events.
    xdotool windowfocus --sync "$(xdotool search --onlyvisible --name Herdr | head -1)"
    sleep 1
    app key g Control_L Alt_L
    app until '[ "$(app panes "$(app tab)" | grep -c " gitview$")" = 1 ] && [ "$(app view path)" = cart.txt ]' 20
    app click 600 400 # the diff pane takes the app's focus
    app move 600 400 640 600 10
    sleep 1.5
    ;;
  play) # the commit box at (1090, 727)
    app sequence '[["move",640,600,1090,727,12],["click",1090,727],["sleep",1.5]]'
    app type "bad"
    sleep 0.8
    app key Escape
    sleep 0.8
    app key j
    sleep 0.8
    app key c
    sleep 1.5
    app type " mood"
    sleep 0.8
    app key Return
    sleep 2.5
    ;;
  check)
    subject=$(git -C "$R" log -1 --format=%s)
    [ "$subject" = "bad mood" ] ||
      { echo "FAIL the commit box lost the keys: no commit 'bad mood' (last commit '$subject')"; exit 1; }
    list=$(app panes "$(app tab)" | awk '$3 == "gitview" {print $2}')
    ring=$(app status | python3 -c 'import json,sys; print(json.load(sys.stdin)["focused_pane"])')
    [ "$ring" = "$list" ] || { echo "FAIL the app's focus ring stayed off the list's pane ($ring)"; exit 1; }
    echo "ok: committed 'bad mood'; the ring is on the list's pane"
    ;;
  crop) echo '690:400:590:400' ;;
esac
