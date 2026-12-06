#!/usr/bin/env bash
# side: app
# Scene: a review note on a commit's diff (#38). An agent committed a change to
# src/greet.js. In the Changes panel: History (l), the commit (enter), `a` on
# the diff's first change (the deleted line 2) and the note. Then back to the
# working tree (esc esc), the notes list (n) and the note (enter): the
# commit's file comes back, at the note's old-side line. `p` opens the send
# dialog; the message it carries says the lines are removed ones of that
# commit, numbered as in its parent. On main, `a` there only says "notes work on staged/unstaged changes
# only".
#   tests/box/box scene <item> tests/box/scenes/commit-diff-notes.sh --run before
set -euo pipefail
R=/tmp/scene-repo
TEXT='why did this greeting change'
case ${1:?setup, play, check or crop} in
  setup)
    rm -rf "$R"; mkdir -p "$R/src"
    git -C "$R" init -q -b main
    git -C "$R" config user.email scene@box; git -C "$R" config user.name scene
    printf 'export function greet(name) {\n  return "Hello " + name;\n}\n' >"$R/src/greet.js"
    echo '# demo' >"$R/README.md"
    git -C "$R" add -A; git -C "$R" commit -qm init
    printf 'export function greet(name) {\n  return `Hi there, ${name}!`;\n}\n' >"$R/src/greet.js"
    git -C "$R" commit -qam 'agent: friendlier greeting'
    # Something uncommitted, so the panel opens with a diff pane.
    echo 'notes' >>"$R/README.md"
    app space "$R" >/dev/null
    app changes
    app until '[ "$(app panes "$(app tab)" | grep -c gitview-diff)" = 1 ] && [ -n "$(app view path)" ]' 20
    app move 700 500 700 500
    sleep 1
    ;;
  play)
    app do gitview.key:l >/dev/null; sleep 1.2          # History
    app do gitview.key:enter >/dev/null                 # the last commit's files
    app until '[ "$(app view path)" = src/greet.js ] && [ -n "$(app view commit)" ]' 10 || true
    sleep 1
    app do gitview-diff.key:a >/dev/null; sleep 1.2     # a note on the cursor's line (the deleted line 2)
    app do "gitview-diff.note:$TEXT" >/dev/null; sleep 1.5
    app do gitview.key:escape >/dev/null; sleep 0.6     # back to History
    app do gitview.key:escape >/dev/null                # back to the working tree
    app until '[ "$(app view path)" = README.md ]' 10 || true
    sleep 1
    app do gitview.key:n >/dev/null; sleep 1.2          # the notes
    app do gitview.key:enter >/dev/null                 # the note: its commit's file again
    app until '[ "$(app view path)" = src/greet.js ]' 10 || true
    sleep 1.5
    app do gitview.key:p >/dev/null; sleep 2            # the send dialog
    ;;
  check)
    sha=$(git -C "$R" rev-parse HEAD)
    notes=$(app shared "[n for ns in (s.get('gitview.notes') or {}).values() for n in ns]")
    echo "notes: $notes"
    [ "$notes" != "[]" ] || { echo "FAIL a on a line of a commit's diff saves no note"; exit 1; }
    path=$(app view path); commit=$(app view commit); line=$(app view line)
    [ "$path" = src/greet.js ] && [ "$commit" = "$sha" ] ||
      { echo "FAIL opening the note shows '$path' @'$commit', not src/greet.js in commit ${sha:0:7}"; exit 1; }
    [ "$line" = '{"o": 2}' ] || { echo "FAIL opening the note aims at line '$line', not the old file's line 2"; exit 1; }
    app panes | grep -q gitview-agents || app status | grep -q gitview-agents ||
      { echo "FAIL p opens no send dialog"; exit 1; }
    # The message the dialog carries: the engine's, for these notes (sendNotes' call).
    . /home/box/app/env
    plain=$(NOTES=$notes python3 -I -c 'import json, os; print(json.dumps([{k: v for k, v in n.items() if k != "id"} for n in json.loads(os.environ["NOTES"])]))')
    msg=$("$HERDR_APP_HOME/mods/gitview/bin/herdr-gitview" json notes -- "$plain" | python3 -I -c 'import json, sys; print(json.load(sys.stdin)["message"])')
    echo "message: $msg"
    case $msg in
      "src/greet.js:2-2 (commit ${sha:0:7}, removed lines, numbered as in its parent) — $TEXT"*) ;;
      *) echo "FAIL the message to the agent doesn't say the old lines of commit ${sha:0:7}: $(echo "$msg" | head -1)"; exit 1 ;;
    esac
    echo "ok: the note is on commit ${sha:0:7}, n reopens it at old line 2, p sends it as old lines of that commit"
    ;;
  crop) echo '690:745:590:45' ;;
esac
