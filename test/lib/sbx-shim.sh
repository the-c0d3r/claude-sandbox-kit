#!/usr/bin/env bash
# Stands in for sbx, installed as `sbx` on PATH by bench-startup.sh and
# test/test_run_sandbox_sbx.sh: runs $REAL_SBX and appends
# "<seconds>\t<exit code>\t<args>" to $SBX_SHIM_LOG. Skips `sbx run` (the
# attach needs a TTY).
now() { perl -MTime::HiRes=time -e 'printf "%.3f\n", time'; }
if [ "$1" = run ]; then
  printf '0\t0\t%s (skipped)\n' "$*" >> "$SBX_SHIM_LOG"
  exit 0
fi
t0="$(now)"
rc=0
"$REAL_SBX" "$@" || rc=$?
t1="$(now)"
printf '%s\t%s\t%s\n' "$(awk -v a="$t0" -v b="$t1" 'BEGIN { printf "%.2f", b - a }')" \
  "$rc" "$(printf '%s' "$*" | tr '\n\t' '  ')" >> "$SBX_SHIM_LOG"
exit "$rc"
