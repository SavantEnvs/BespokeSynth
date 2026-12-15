#!/usr/bin/env bash
#
# mayhem/test.sh — RUN the functional suites mayhem/build.sh built from the submodule sources in
# libs/ (the same code the targets fuzz). Never compiles.
#   tuning-library's Catch2 tests: the .scl/.kbm parsers and Tuning math Bespoke's `scale` module
#     uses (bespoke_scl/bespoke_kbm); each case asserts known frequencies/ratios/parse results.
#   jsoncpp's unit tests: the reader/value/writer behind Bespoke's layout JSON (bespoke_layout_json);
#     each test asserts parsed values and written output.
# The CTRF report counts Catch2 test cases plus jsoncpp tests.
set -uo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
: "${SRC:=/mayhem}"
cd "$SRC"

emit_ctrf() {
  local tool="$1" passed="$2" failed="$3" skipped="${4:-0}" pending="${5:-0}" other="${6:-0}"
  local tests=$(( passed + failed + skipped + pending + other ))
  cat > "${CTRF_REPORT:-$SRC/ctrf-report.json}" <<JSON
{
  "results": {
    "tool": { "name": "$tool" },
    "summary": {
      "tests": $tests,
      "passed": $passed,
      "failed": $failed,
      "pending": $pending,
      "skipped": $skipped,
      "other": $other
    }
  }
}
JSON
  printf 'CTRF {"results":{"tool":{"name":"%s"},"summary":{"tests":%d,"passed":%d,"failed":%d,"pending":%d,"skipped":%d,"other":%d}}}\n' \
    "$tool" "$tests" "$passed" "$failed" "$pending" "$skipped" "$other"
  [ "$failed" -eq 0 ]
}

TUNING="$SRC/libs/tuning-library"
TRUNNER="$SRC/mayhem/out/tuning-library-tests"
JRUNNER="$SRC/mayhem/out/jsoncpp-tests"
if [ ! -x "$TRUNNER" ] || [ ! -x "$JRUNNER" ] || [ ! -d "$TUNING/tests/data" ]; then
  echo "test runner $TRUNNER / $JRUNNER or its data is missing — run mayhem/build.sh first" >&2
  emit_ctrf catch2+jsontest 0 1; exit 1
fi

passed=0; failed=0

# --- tuning-library (Catch2). The tests open tests/data/<file> relative to the library root.
log=$(cd "$TUNING" && "$TRUNNER" 2>&1); rc=$?
printf '%s\n' "$log" | tail -n 5
# Catch2 summaries: "All tests passed (A assertions in N test cases)" or
# "test cases: N | P passed | F failed".
tp=0; tf=0
if s=$(printf '%s\n' "$log" | grep -Eo 'All tests passed \([0-9]+ assertions? in [0-9]+ test cases?\)'); then
  tp=$(printf '%s\n' "$s" | grep -Eo 'in [0-9]+' | grep -Eo '[0-9]+')
elif s=$(printf '%s\n' "$log" | grep -E '^test cases:' | tail -n1); [ -n "$s" ]; then
  total=$(printf '%s\n' "$s" | sed -E 's/^test cases: *([0-9]+).*/\1/')
  tp=$(printf '%s\n' "$s" | grep -Eo '[0-9]+ passed' | grep -Eo '[0-9]+' || echo 0)
  tf=$(( total - tp ))
fi
# No summary (runner neutered or died) or a non-zero exit is a failure.
if [ "$tp" -eq 0 ] && [ "$tf" -eq 0 ]; then tf=1; fi
if [ "$rc" -ne 0 ] && [ "$tf" -eq 0 ]; then tf=1; fi
passed=$(( passed + tp )); failed=$(( failed + tf ))

# --- jsoncpp (jsontest): "All N tests passed" or "P/N tests passed (F failure(s))".
log=$("$JRUNNER" 2>&1); rc=$?
printf '%s\n' "$log" | tail -n 3
jp=0; jf=0
if s=$(printf '%s\n' "$log" | grep -Eo '^All [0-9]+ tests passed' | tail -n1); [ -n "$s" ]; then
  jp=$(printf '%s\n' "$s" | grep -Eo '[0-9]+')
elif s=$(printf '%s\n' "$log" | grep -Eo '^[0-9]+/[0-9]+ tests passed' | tail -n1); [ -n "$s" ]; then
  jp=${s%%/*}; total=${s#*/}; total=${total%% *}; jf=$(( total - jp ))
fi
if [ "$jp" -eq 0 ] && [ "$jf" -eq 0 ]; then jf=1; fi
if [ "$rc" -ne 0 ] && [ "$jf" -eq 0 ]; then jf=1; fi
passed=$(( passed + jp )); failed=$(( failed + jf ))

emit_ctrf catch2+jsontest "$passed" "$failed"
