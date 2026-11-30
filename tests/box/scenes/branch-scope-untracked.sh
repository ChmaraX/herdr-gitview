#!/usr/bin/env bash
# side: tui
# Scene: in the herdr TUI, a feature branch with one commit and one new file that
# isn't added yet. Open gitview in its own tab, then press `w` to see everything
# the branch changed, compared with main. The new file must stay in the list: the
# branch's work includes it (#14: branch scope dropped untracked files).
#   tests/box/box scene <item> tests/box/scenes/branch-scope-untracked.sh --run before
# The parts (run in the box; `tui help` lists the TUI's verbs):
#   setup  builds the state, not filmed;  play  prints VHS keys, filmed after the
#   TUI starts in `tui cwd`;  check  reads the real state ($SCENE_SCREEN, `tui read`):
#   `FAIL <what the person sees>` and exit 1 when wrong;  crop  width:height:x:y.
set -euo pipefail
R=/tmp/shop
case ${1:?setup, play, check or crop} in
  setup)
    rm -rf "$R"; mkdir -p "$R"
    git -C "$R" init -q -b main
    git -C "$R" config user.email scene@box; git -C "$R" config user.name scene
    printf 'cart\n' >"$R/cart.txt"; git -C "$R" add -A; git -C "$R" commit -qm init
    git -C "$R" switch -qc feature/checkout
    printf 'cart\ncheckout button\n' >"$R/cart.txt"; git -C "$R" commit -qam "checkout button"
    printf 'pay with card\n' >"$R/payment.txt" # new, not added yet
    tui cwd "$R"
    ;;
  play) # prefix+t: gitview in its own tab; w: the branch's changes vs main
    cat <<'TAPE'
Ctrl+B
Type "t"
Wait+Screen /uncommitted/
Wait+Screen /payment\.txt/
Sleep 1s
Type "w"
Wait+Screen /vs main/
Sleep 2s
TAPE
    ;;
  check)
    grep -q 'vs main' "$SCENE_SCREEN" || { echo "FAIL the list never switched to 'vs main'"; exit 1; }
    list=$(tui read "$(tui pane 'gitview: files')")
    printf '%s\n' "--- the file list:" "$list" "---"
    grep -q 'cart\.txt' <<<"$list" || { echo "FAIL vs main, the list doesn't show the branch's commit (cart.txt)"; exit 1; }
    grep -q 'payment\.txt' <<<"$list" ||
      { echo "FAIL vs main, the list hides payment.txt, the branch's new file that isn't added yet"; exit 1; }
    echo "ok: vs main, the list shows cart.txt (committed) and payment.txt (new, not added)"
    ;;
esac
