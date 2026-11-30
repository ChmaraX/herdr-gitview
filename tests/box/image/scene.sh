#!/usr/bin/env bash
# One scene in the box: `scene.sh <scene> <out> <side> [seconds]`, from the snapshot (~/src).
# Builds herdr-gitview (release, offline), starts a fresh copy of the scene's side with
# it installed, runs the scene's setup, films its play, runs its check, and ends that side:
#   app  the Herdr app (`app up`: herdr-app/install.sh); play's clicks and keys are filmed
#        from the app's own frames (record.py); setup.png and check.png are app shots.
#   tui  a herdr server with gitview linked (`tui up`); play prints VHS keys, which run
#        after tui-start.tape (the herdr TUI attached, its shell in `tui cwd`), filmed by
#        VHS; screen.txt is the last frame as text ($SCENE_SCREEN for check).
# Everything goes to <out>: run.log (each part's output, the check's FAIL line),
# clip.mp4 and frames/ (when play filmed anything), the side's shots and logs.
# A side is <side>_up (runs in the background), _env (its exports, in this shell), _shot,
# _film, _logs, _down.
# Exit: the check's (0 pass, 1 FAIL); 3 when the run itself broke (build, start,
# setup or play: then run.log says FAIL with what broke).
# Runs under exclusive.sh, so this process holds the box until it exits.
set -uo pipefail
scene=$1 out=$2 side=$3 secs=${4:-30}
rm -rf "$out"; mkdir -p "$out"
LOG=$out/run.log
: >"$LOG"
export PATH=/opt/box/bin:$PATH SCENE_OUT=$out SCENE_SCREEN=$out/screen.txt
exec 3>&1 # the run's stdout: a trap taken inside `run … >>"$LOG"` has the log as its stdout
log() { printf '%s\n' "$*" | tee -a "$LOG" >&3; }
broken() { log "FAIL the run broke: $*"; finish 3; }
run() { "$@" & wait $!; }
part() { bash "$scene" "$1"; }
play_is_empty() { [ -z "$(sed -n '/^ *play)/,/;;/p' "$scene" | sed '1d;$d' | grep -v '^ *\(#.*\|:\)\? *$')" ]; }
crop_of() { local c; c=$(part crop 2>/dev/null | tr -d '[:space:]'); [[ "$c" =~ ^[0-9]+:[0-9]+:[0-9]+:[0-9]+$ ]] && echo "$c"; }

# ---- the app side
app_up() { app up "$HOME/src"; }
app_env() { export BOX_POINTER_FILE=$out/pointer.json APP=/opt/box/bin/app; } # record.py shoots with `$APP shot`
app_shot() { app shot "$out/$1.png" >/dev/null 2>&1 || true; }
app_film() { python3 /opt/box/record.py "$scene" "$out" "$secs"; }
app_logs() {
  cp /home/box/app/app.log "$out/app.log" 2>/dev/null
  cp /home/box/app/gvstate/debug.log "$out/gitview-debug.log" 2>/dev/null
}
app_down() { app down; }

# ---- the TUI side
tui_up() { tui up "$HOME/src"; }
tui_env() { . /home/box/tui/env; export XDG_CONFIG_HOME; } # the run's herdr, for VHS's client and the logs
tui_shot() { :; } # the TUI has no frame before play; check.png is the clip's last frame
tui_film() {
  local cwd crop
  cwd=$(. /home/box/tui/env; echo "$TUI_CWD")
  part play >"$out/play.tape" || { echo "play failed to print its keys"; return 1; }
  { echo "Output \"$out/clip.mp4\""; echo "Output \"$out/frames.txt\""
    sed -e "s|@CWD@|$cwd|" -e "s|@NAME@|$(basename "$cwd" | sed 's/[][\\.*^$+?(){}|/]/\\\\&/g')|" /opt/box/tui-start.tape
    echo "Show"; cat "$out/play.tape"; echo "Sleep 1s"; } >"$out/scene.tape"
  rm -f "$out/play.tape"
  (cd "$out" && timeout $((secs + 90)) vhs scene.tape) >"$out/vhs.log" 2>&1 || {
    echo "vhs stopped: $(grep -m1 -E 'failed to execute|timeout|rror' "$out/vhs.log" || tail -1 "$out/vhs.log")"
    echo "(VHS writes no clip when a Wait times out: in play, wait only for what shows with and without the bug)"
    return 1; }
  # The last frame as text: VHS's text output ends each frame with a line of 80 ─.
  awk -v sep="$(printf '%.0s─' $(seq 80))" '$0 == sep { if (n) { m = n; for (i = 1; i <= n; i++) l[i] = f[i] } n = 0; next }
    { f[++n] = $0 } END { if (n) { m = n; for (i = 1; i <= n; i++) l[i] = f[i] } for (i = 1; i <= m; i++) print l[i] }' \
    "$out/frames.txt" >"$SCENE_SCREEN"
  rm -f "$out/frames.txt"
  if crop=$(crop_of); then
    ffmpeg -loglevel error -y -i "$out/clip.mp4" -vf "crop=$crop" "$out/clip.crop.mp4" && mv "$out/clip.crop.mp4" "$out/clip.mp4"
  fi
  mkdir -p "$out/frames"
  ffmpeg -loglevel error -y -i "$out/clip.mp4" -vf fps=4 "$out/frames/%03d.png"
  ffmpeg -loglevel error -y -sseof -0.2 -i "$out/clip.mp4" -frames:v 1 -update 1 "$out/check.png"
  echo "filmed: $out/clip.mp4 ($(ls "$out/frames" | wc -l) frames at 4 fps in frames/)"
}
tui_logs() {
  [ -n "${XDG_CONFIG_HOME:-}" ] || return 0
  cp "$XDG_CONFIG_HOME/herdr/herdr-server.log" "$out/herdr-server.log" 2>/dev/null
  find "$XDG_CONFIG_HOME" /home/box/.local/state -name debug.log -path '*gitview*' -exec cp {} "$out/gitview-debug.log" \; 2>/dev/null
}
tui_down() { tui down; }

case $side in app|tui) ;; *) echo "scene.sh: unknown side '$side'" >&2; exit 2 ;; esac
finish() {
  [ "$1" -eq 130 ] || "${side}_shot" end
  "${side}_logs"
  "${side}_down" >/dev/null 2>&1
  log "exit $1"
  exit "$1"
}
trap '"${side}_down" >/dev/null 2>&1' EXIT
# Each part runs in the background and is waited for, so a TERM (the host's, on an
# interrupted `box scene`) is taken at once: the part is ended, then the side.
trap 'trap "" INT TERM; pkill -TERM -P $$ 2>/dev/null; log "FAIL interrupted"; finish 130' INT TERM
cp "$scene" "$out/scene.sh"
cd "$HOME/src" || exit 3
log "== herdr-gitview $(cat .box-rev 2>/dev/null) · side $side · $(case $side in app) echo "$(herdr-app --version) · $(hc --version)" ;; tui) herdr --version ;; esac)"

log "== build (cargo build --release)"
run cargo build --release --offline --locked --quiet >>"$LOG" 2>&1 || broken "cargo build --release"
export GITVIEW_BIN=$CARGO_TARGET_DIR/release/herdr-gitview

log "== $side up"
run "${side}_up" >>"$LOG" 2>&1 || broken "the $side didn't start or gitview didn't install (run.log)"
"${side}_env"

log "== setup"
run part setup >>"$LOG" 2>&1 || broken "the scene's setup exited non-zero"
"${side}_shot" setup

log "== play (filmed)"
if play_is_empty; then
  log "(play is empty: nothing filmed)"
else
  run "${side}_film" >>"$LOG" 2>&1 || broken "the scene's play failed or ran over ${secs}s"
fi

log "== check"
run part check >"$out/check.out" 2>&1
rc=$?
tee -a "$LOG" <"$out/check.out"; rm -f "$out/check.out"
"${side}_shot" check
[ "$rc" -eq 0 ] || grep -q '^FAIL ' "$LOG" || log "FAIL the check exited $rc without a FAIL line"
finish "$rc"
