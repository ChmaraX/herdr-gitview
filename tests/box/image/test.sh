#!/usr/bin/env bash
# The repo's whole test suite in the snapshot (~/src): `test.sh [filter]`.
#   - cargo test: every test binary (unit, integration, doc), built offline;
#   - node --test herdr-app/test/*.test.mjs: the mods' unit tests.
# Each failing test prints `✖ <name> (<duration>)` (cargo's as <binary>::<test>);
# exit 0 = all pass. The binaries run straight (not through `cargo test`) so
# libtest's JSON reporter can give each test's time without RUSTC_BOOTSTRAP
# reaching the compiler (which would rebuild every prebuilt crate).
set -uo pipefail
cd "$HOME/src" || exit 1
filter=${1:-}
rc=0
fails=$(mktemp)

if ! cargo test --offline --locked --no-run --message-format=json 2>"$fails.build" >"$fails.json"; then
  grep -v '^\s*Compiling\|^\s*Finished\|^\s*Executable' "$fails.build" | tail -40 >&2
  echo "✖ cargo build (0ms)"
  exit 1
fi
bins=$(python3 -c '
import json, sys
for l in open(sys.argv[1]):
    try: m = json.loads(l)
    except ValueError: continue
    if m.get("reason") == "compiler-artifact" and m.get("executable") and m["profile"]["test"]:
        print(m["target"]["name"] + "\t" + m["target"]["kind"][0] + "\t" + m["executable"])' "$fails.json")
while IFS=$'\t' read -r name _ exe; do
  [ -n "$exe" ] || continue
  # lib and bin unit tests are named by their crate; integration tests by their file.
  RUSTC_BOOTSTRAP=1 "$exe" ${filter:+"$filter"} -Z unstable-options --format json --report-time 2>/dev/null |
    python3 -c '
import json, sys
name, n = sys.argv[1], 0
for l in sys.stdin:
    try: e = json.loads(l)
    except ValueError: continue
    if e.get("type") == "test" and e.get("event") in ("ok", "failed"):
        n += 1
        if e["event"] == "failed":
            print("✖ %s::%s (%dms)" % (name, e["name"], round(e.get("exec_time", 0) * 1000)))
            for s in (e.get("stdout") or "").splitlines()[-15:]:
                print("    " + s, file=sys.stderr)
print(n, file=open(sys.argv[2], "a"))' "$name" "$fails.count" | tee -a "$fails"
done <<<"$bins"
# Doc tests (libtest can't time them; they run through cargo).
cargo test --offline --locked --doc ${filter:+"$filter"} 2>/dev/null | sed -n 's/^test \(.*\) \.\.\. FAILED$/✖ doc::\1 (0ms)/p' | tee -a "$fails"

# The mods' unit tests (node's own `✖ name (Nms)` lines, each failure once).
if [ -z "$filter" ]; then
  node --test --test-reporter=spec herdr-app/test/*.test.mjs 2>&1 | sed -n 's/^ *\(✖ .* ([0-9.]*ms)\)$/\1/p' | awk '!seen[$0]++' | tee -a "$fails"
fi

ran=$(awk '{s+=$1} END {print s+0}' "$fails.count" 2>/dev/null)
n=$(grep -c '^✖' "$fails" || true)
[ "$n" -eq 0 ] || rc=1
echo "test: $ran cargo tests run (and the doc and node tests); $n failed"
rm -f "$fails" "$fails".*
exit $rc
