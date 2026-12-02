#!/usr/bin/env bash
# side: app
# Scene: notes.txt (40 lines) with two changes, line 5 and line 30, in the
# diff pane. Click into the pane, press V (vim motions on), then use them as
# a person would: `:7` enter, `]c` (the next change), `/alpha` enter, `y`
# (copy the line), then V again (off) and `5j`, which then moves one row.
# After each step play writes the cursor's line to $STEPS; check reads them
# and the clipboard (PR #40: opt-in vim motions in the diff pane).
#   tests/box/box scene <item> tests/box/scenes/vim-motions.sh --run before
set -euo pipefail
R=/tmp/scene-repo
STEPS=/tmp/scene-steps
cursor_line() { app shared "s.get('gitview.cursor',{}).get('$(app tab)',{}).get('line')"; }
step() { # step <name> '<sequence json>': do it, then note the cursor's line
  app sequence "$2"
  sleep 0.6 # the pane publishes its cursor at most every 250 ms
  echo "$1 $(cursor_line)" >>"$STEPS"
}
case ${1:?setup, play, check or crop} in
  setup)
    rm -rf "$R" "$STEPS"; mkdir -p "$R"
    git -C "$R" init -q -b main
    git -C "$R" config user.email scene@box; git -C "$R" config user.name scene
    seq -f 'line %g' 1 40 >"$R/notes.txt"
    git -C "$R" add -A; git -C "$R" commit -qm init
    sed -i -e 's/^line 5$/alpha 5/' -e 's/^line 30$/omega 30/' "$R/notes.txt"
    printf '' | xclip -selection clipboard
    app space "$R" >/dev/null
    app changes
    app until '[ "$(app panes "$(app tab)" | grep -c gitview-diff)" = 1 ] && [ "$(app view path)" = notes.txt ]' 20
    for _ in $(seq 50); do [ "$(cursor_line)" = 5 ] && break; sleep 0.2; done
    [ "$(cursor_line)" = 5 ]
    app move 900 500 900 500
    sleep 1
    ;;
  play) # a click on the pane's empty space below its rows gives it the keys
    : >"$STEPS"
    step click '[["move",900,500,740,640,16],["sleep",0.3],["click",740,640],["sleep",0.5]]'
    step on '[["type","V"],["sleep",0.6]]'
    step :7 '[["type",":7"],["sleep",0.6],["key","Return"],["sleep",0.4]]'
    step ]c '[["type","]c"],["sleep",0.4]]'
    step /alpha '[["type","/alpha"],["sleep",0.6],["key","Return"],["sleep",0.4]]'
    step y '[["type","y"],["sleep",0.6]]'
    step off '[["type","V"],["sleep",0.6]]'
    step 5j '[["type","5j"],["sleep",1.0]]'
    ;;
  check)
    cat "$STEPS"
    at() { awk -v s="$1" '$1 == s { print $2 }' "$STEPS"; }
    want() { [ "$(at "$1")" = "$2" ] || { echo "FAIL $3: the diff pane's cursor is on line $(at "$1"), not line $2"; exit 1; }; }
    want :7 7 "with vim on, :7 enter doesn't go to line 7"
    want ]c 30 "]c from line 7 doesn't go to the next change (line 30)"
    want /alpha 5 "/alpha enter doesn't find 'alpha 5'"
    clip=$(xclip -o -selection clipboard 2>/dev/null || true)
    grep -qx ' *alpha 5' <<<"$clip" || { echo "FAIL y on 'alpha 5' copied '${clip}', not the line"; exit 1; }
    want 5j 6 "with vim turned off again, 5j should move one row"
    echo "ok: :7, ]c, /alpha and y work with vim on; turned off, 5j moves one row"
    ;;
  crop) echo '320:740:588:48' ;;
esac
