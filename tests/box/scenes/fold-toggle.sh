#!/usr/bin/env bash
# side: app
# Scene (#60): notes.txt (40 lines) with line 20 changed, so the diff folds
# lines 1-16 and 24-40. In the diff pane `=` shows the unchanged lines and `=`
# again folds them, the cursor staying on line 20. Ten `k` say which it is:
# unfolded they reach line 10, folded they stop at the fold above line 17.
#   tests/box/box scene <item> tests/box/scenes/fold-toggle.sh --run before
set -euo pipefail
R=/tmp/scene-repo
STEPS=/tmp/scene-steps
cursor_line() { app shared "s.get('gitview.cursor',{}).get('$(app tab)',{}).get('line')"; }
step() { # step <name> <text>: type it, then note the cursor's line
  app type "$2"
  sleep 1.2 # a reload, and the cursor's line is published at most every 250 ms
  echo "$1 $(cursor_line)" >>"$STEPS"
}
case ${1:?setup, play, check or crop} in
  setup)
    rm -rf "$R" "$STEPS"; mkdir -p "$R"
    git -C "$R" init -q -b main
    git -C "$R" config user.email scene@box; git -C "$R" config user.name scene
    seq -f 'line %g' 1 40 >"$R/notes.txt"
    git -C "$R" add -A; git -C "$R" commit -qm init
    sed -i 's/^line 20$/changed 20/' "$R/notes.txt"
    app space "$R" >/dev/null
    app changes
    app until '[ "$(app panes "$(app tab)" | grep -c gitview-diff)" = 1 ] && [ "$(app view path)" = notes.txt ]' 20
    for _ in $(seq 50); do [ "$(cursor_line)" = 20 ] && break; sleep 0.2; done
    sleep 1
    # Clicks below the rows give the pane the keys: k must move its cursor.
    app sequence '[["click",740,640],["sleep",0.8],["click",740,640],["sleep",0.8]]'
    app key k; sleep 0.8
    [ "$(cursor_line)" = 19 ]
    app key j; sleep 0.8
    [ "$(cursor_line)" = 20 ]
    ;;
  play)
    : >"$STEPS"
    step unfolded =
    step unfolded-up kkkkkkkkkk
    step back jjjjjjjjjj
    step folded =
    app shot "$SCENE_OUT/folded.png"
    step folded-up kkkkkkkkkk
    ;;
  check)
    cat "$STEPS"
    at() { awk -v s="$1" '$1 == s { print $2 }' "$STEPS"; }
    want() { [ "$(at "$1")" = "$2" ] || { echo "FAIL $3 (the cursor is on line $(at "$1"), not line $2)"; exit 1; }; }
    want unfolded 20 "= moves the cursor off its line"
    want unfolded-up 10 "= doesn't show the unchanged lines"
    want back 20 "ten j don't undo ten k"
    want folded 20 "= again moves the cursor off its line"
    want folded-up 17 "= again doesn't fold the unchanged lines"
    echo "ok: = shows the unchanged lines, = again folds them, the cursor on its line"
    ;;
  crop) echo '320:740:588:48' ;;
esac
