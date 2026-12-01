#!/usr/bin/env bash
# side: app
# Scene (#39): the Changes panel (cmd-shift-g), one staged file. `c`, type "bad", Esc;
# then the diff pane takes the app's focus and a click into the commit box, type
# " mood", Enter. The box keeps the keys both ways: the repo gets the commit "bad mood".
#   tests/box/box scene <item> tests/box/scenes/commit-message-panel.sh --run before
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
    app changes
    app until '[ "$(app panes "$(app tab)" | grep -c gitview-diff)" = 1 ] && [ "$(app view path)" = cart.txt ]' 20
    app click 1100 170 # the list has the keys
    app move 1100 170 640 600 10
    sleep 1.5
    ;;
  play) # the diff pane at (600, 400), the commit box at (1090, 727)
    app key c
    sleep 1.5
    app type "bad"
    sleep 0.8
    app key Escape
    sleep 0.8
    app sequence '[["move",640,600,600,400,8],["click",600,400],["sleep",1.5],["move",600,400,1090,727,12],["click",1090,727],["sleep",1.5]]'
    app type " mood"
    sleep 0.8
    app key Return
    sleep 2.5
    ;;
  check)
    subject=$(git -C "$R" log -1 --format=%s)
    [ "$subject" = "bad mood" ] ||
      { echo "FAIL the commit box lost the keys: no commit 'bad mood' (last commit '$subject')"; exit 1; }
    echo "ok: committed 'bad mood'"
    ;;
  crop) echo '690:400:590:400' ;;
esac
