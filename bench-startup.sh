#!/usr/bin/env bash
# Times sandbox startup on a throwaway project: sbx's own create, and
# run-sandbox.sh for a new sandbox, a stopped one and a running one, broken
# down per sbx call. The final attach (`sbx run`) needs a TTY and is skipped.
# Removes the sandboxes and project it creates; keeps the call logs.
#
# Usage: bench-startup.sh [--runs N]
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RUNS=1
if [ "${1:-}" = "--runs" ]; then
  RUNS="${2:?--runs needs a number}"
fi

REAL_SBX="$(command -v sbx)"
now() { perl -MTime::HiRes=time -e 'printf "%.3f\n", time'; }
since() { awk -v a="$1" -v b="$(now)" 'BEGIN { printf "%.2f", b - a }'; }

WORK="$(mktemp -d "${TMPDIR:-/tmp}/sbx-bench.XXXXXX")"
LOGS="$WORK/logs"
PROJECT="$WORK/sbx-bench-$$"
mkdir -p "$LOGS" "$PROJECT"
SANDBOX="claude-sbx-bench-$$"   # run-sandbox.sh's name for $PROJECT
BARE="$SANDBOX-bare"
# run-sandbox.sh creates the project's Claude data folder; same key rule.
KEY="$(cd "$PROJECT" && env pwd -P)"
DATA_DIR="$HOME/.claude/projects/${KEY//[^A-Za-z0-9]/-}"

cleanup() {
  "$REAL_SBX" rm --force "$SANDBOX" "$BARE" >/dev/null 2>&1 || true
  rm -rf "$PROJECT" "$DATA_DIR"
}
trap cleanup EXIT

# sbx shim: logs each call's duration, skips the attach.
mkdir -p "$WORK/bin"
cp "$REPO/test/lib/sbx-shim.sh" "$WORK/bin/sbx"
chmod +x "$WORK/bin/sbx"
export REAL_SBX

# Runs run-sandbox.sh through the shim; prints wall time and the breakdown.
bench_run() {
  local label="$1" log="$LOGS/$2.tsv" t0 wall
  t0="$(now)"
  SBX_SHIM_LOG="$log" PATH="$WORK/bin:$PATH" \
    "$REPO/run-sandbox.sh" "$PROJECT" > "$LOGS/$2.out" 2>&1 \
    || { echo "run-sandbox.sh failed ($label), see $LOGS/$2.out" >&2; exit 1; }
  wall="$(since "$t0")"
  echo "── $label: ${wall}s"
  # Group calls: sbx subcommand, plus the command run for exec.
  awk -F'\t' -v wall="$wall" '
    {
      n = split($3, a, " "); key = a[1]
      if (key == "exec") {
        i = 2
        while (a[i] ~ /^-/) i += (a[i] == "-u") ? 2 : 1
        i++                                   # sandbox name
        key = key " " a[i]
        if (a[i] == "claude") key = key " " a[i+1] " " a[i+2]
      }
      t[key] += $1; c[key]++; total += $1
      if ($2 != 0) failed++
    }
    END {
      for (k in t) printf "   %7.2fs  %3d×  %s\n", t[k], c[k], k | "sort -rn"
      close("sort -rn")
      printf "   %7.2fs        outside sbx (jq, find, bash)\n", wall - total
      if (failed) printf "   %d sbx call(s) exited non-zero (see the log; mcp remove fails on a new sandbox)\n", failed
    }' "$log"
  echo "   slowest calls:"
  sort -t$'\t' -k1,1 -rn "$log" | head -3 | cut -c1-110 | sed 's/^/     /'
}

for run in $(seq 1 "$RUNS"); do
  echo "═══ run $run/$RUNS  (sbx $("$REAL_SBX" version | awk '{print $3; exit}'))"

  t0="$(now)"
  "$REAL_SBX" create --name "$BARE" claude "$PROJECT" >/dev/null
  echo "── sbx create, no kit or mounts: $(since "$t0")s"
  t0="$(now)"
  "$REAL_SBX" exec "$BARE" true
  echo "── first exec in it: $(since "$t0")s"
  "$REAL_SBX" rm --force "$BARE" >/dev/null

  bench_run "run-sandbox.sh, new sandbox" "run$run-new"

  "$REAL_SBX" stop "$SANDBOX" >/dev/null
  bench_run "run-sandbox.sh, stopped sandbox" "run$run-stopped"

  bench_run "run-sandbox.sh, running sandbox" "run$run-running"

  t0="$(now)"
  for _ in 1 2 3 4 5; do "$REAL_SBX" exec "$SANDBOX" true; done
  echo "── sbx exec round trip: $(awk -v s="$(since "$t0")" 'BEGIN { printf "%.2f", s / 5 }')s per call"

  "$REAL_SBX" rm --force "$SANDBOX" >/dev/null
  rm -rf "$DATA_DIR"
done

echo
echo "Call logs (duration, exit code, args): $LOGS"
