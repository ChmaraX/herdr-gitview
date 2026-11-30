#!/usr/bin/env bash
# side: app
# Scene: two staged files in the Changes panel, one whose name is a git glob (a
# Next.js `app/[slug]/page.tsx` route). Click it (the diff pane shows it), then
# unstage it with its row's −. Only it leaves "Staged changes"; its sibling
# `app/s/page.tsx`, which the glob matches, stays staged (#21, fixed in #28).
#   tests/box/box scene <item> tests/box/scenes/unstage-one-file.sh --run before
# The parts (run in the box, `app <verb>` on PATH; `app help` lists them):
#   setup  builds the state, not filmed;  play  what the person does, filmed;
#   check  reads the real state: `FAIL <what the person sees>` and exit 1 when wrong;
#   crop   width:height:x:y of the region to film, in window px.
set -euo pipefail
R=/tmp/scene-repo
case ${1:?setup, play, check or crop} in
  setup)
    rm -rf "$R"; mkdir -p "$R/app/[slug]" "$R/app/s"
    git -C "$R" init -q -b main
    git -C "$R" config user.email scene@box; git -C "$R" config user.name scene
    echo 'export default function Post() { return "post"; }' >"$R/app/[slug]/page.tsx"
    echo 'export default function S() { return "s"; }' >"$R/app/s/page.tsx"
    git -C "$R" add -A; git -C "$R" commit -qm init
    echo 'export default function Post() { return "a post"; }' >"$R/app/[slug]/page.tsx"
    echo 'export default function S() { return "the s page"; }' >"$R/app/s/page.tsx"
    git -C "$R" add -A
    app space "$R" >/dev/null
    app changes
    # The list is up when it has put its first file in the diff pane.
    app until '[ "$(app panes "$(app tab)" | grep -c gitview-diff)" = 1 ] && [ -n "$(app view path)" ]' 20
    # The sibling in the pane first, so the click visibly moves the diff.
    app do gitview.click:app/s/page.tsx >/dev/null
    app until '[ "$(app view path)" = app/s/page.tsx ]'
    app move 700 500 700 500
    sleep 1
    ;;
  play) # the rows: app/[slug]/page.tsx at y 140, app/s/page.tsx at 168; − at the row's right end
    app sequence '[["move",700,500,1000,140,20],["sleep",0.3],["click",1000,140],["sleep",1.2],
                   ["move",1000,140,1250,140,12],["sleep",0.5],["click",1250,140],["sleep",1.5]]'
    ;;
  check)
    view=$(app view path)
    [ "$view" = "app/[slug]/page.tsx" ] || { echo "FAIL clicking app/[slug]/page.tsx shows '$view' in the diff pane"; exit 1; }
    staged=$(git -C "$R" diff --cached --name-only | paste -sd ' ' -)
    [ "$staged" = "app/s/page.tsx" ] ||
      { echo "FAIL unstaging app/[slug]/page.tsx left staged: '${staged}' (app/s/page.tsx should stay staged)"; exit 1; }
    echo "ok: the diff pane shows app/[slug]/page.tsx; it is unstaged and app/s/page.tsx stays staged"
    ;;
  crop) echo '690:400:590:50' ;;
esac
