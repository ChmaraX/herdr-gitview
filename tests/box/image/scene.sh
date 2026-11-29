#!/usr/bin/env bash
# One scene in the box: `scene.sh <scene> <out> [seconds]`, from the snapshot (~/src).
# Builds herdr-gitview (release, offline), starts a fresh app with it installed
# (`app up`), runs the scene's setup, films its play (record.py), runs its check,
# and ends the app. Everything goes to <out>: run.log (each part's output, the
# check's FAIL line), clip.mp4/clip.webp/frames/ (when play filmed anything),
# setup.png and check.png (the app at those points), app.log, gitview-debug.log.
# Exit: the check's (0 pass, 1 FAIL); 3 when the run itself broke (build, app,
# setup or play: then run.log says FAIL with what broke).
# Runs under exclusive.sh, so this process holds the box until it exits.
set -uo pipefail
scene=$1 out=$2 secs=${3:-30}
rm -rf "$out"; mkdir -p "$out"
LOG=$out/run.log
: >"$LOG"
export PATH=/opt/box/bin:$PATH
exec 3>&1 # the run's stdout: a trap taken inside `run … >>"$LOG"` has the log as its stdout
log() { printf '%s\n' "$*" | tee -a "$LOG" >&3; }
broken() { log "FAIL the run broke: $*"; finish 3; }
finish() {
  app shot "$out/end.png" >/dev/null 2>&1 || true
  cp /home/box/app/app.log "$out/app.log" 2>/dev/null
  cp /home/box/app/gvstate/debug.log "$out/gitview-debug.log" 2>/dev/null
  app down >/dev/null 2>&1
  log "exit $1"
  exit "$1"
}
trap 'app down >/dev/null 2>&1' EXIT
# Each part runs in the background and is waited for, so a TERM (the host's, on an
# interrupted `box scene`) is taken at once: the part is ended, then the app.
trap 'trap "" INT TERM; pkill -TERM -P $$ 2>/dev/null; log "FAIL interrupted"; finish 130' INT TERM
run() { "$@" & wait $!; }
cp "$scene" "$out/scene.sh"
cd "$HOME/src" || exit 3
log "== herdr-gitview $(cat .box-rev 2>/dev/null) · $(herdr-app --version) · $(hc --version)"

log "== build (cargo build --release)"
run cargo build --release --offline --locked --quiet >>"$LOG" 2>&1 || broken "cargo build --release"
export GITVIEW_BIN=$CARGO_TARGET_DIR/release/herdr-gitview

log "== app up (herdr-app/install.sh)"
run app up "$HOME/src" >>"$LOG" 2>&1 || broken "the app didn't start or gitview didn't install (app.log)"
export BOX_POINTER_FILE=$out/pointer.json APP=/opt/box/bin/app # record.py shoots with `$APP shot`

log "== setup"
run bash "$scene" setup >>"$LOG" 2>&1 || broken "the scene's setup exited non-zero"
app shot "$out/setup.png" >/dev/null 2>&1 || true

log "== play (filmed)"
if [ -n "$(sed -n '/^ *play)/,/;;/p' "$scene" | sed '1d;$d' | grep -v '^ *\(#.*\|:\)\? *$')" ]; then
  run python3 /opt/box/record.py "$scene" "$out" "$secs" >>"$LOG" 2>&1 || broken "the scene's play failed or ran over ${secs}s"
else
  log "(play is empty: nothing filmed)"
fi

log "== check"
run bash "$scene" check >"$out/check.out" 2>&1
rc=$?
tee -a "$LOG" <"$out/check.out"; rm -f "$out/check.out"
app shot "$out/check.png" >/dev/null 2>&1 || true
[ "$rc" -eq 0 ] || grep -q '^FAIL ' "$LOG" || log "FAIL the check exited $rc without a FAIL line"
finish "$rc"
