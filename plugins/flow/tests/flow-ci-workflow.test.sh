# shellcheck shell=bash
# Tests that the flow CI workflow reaches everything it is meant to test.
#
# Each check is a way for coverage to disappear without anything turning red,
# or for runs that are still passing to be cancelled:
# - a path filter that no longer matches tests/ or plugins/flow/hooks/, so a
#   change there does not run the suite;
# - a job that does not install the Python dependencies, or does not run
#   tests/run-all.sh;
# - a condition, continue-on-error or fixed runner that skips the tests or
#   keeps a failing job green;
# - for the flow suite, which runs in parts (run.sh, FLOW_TEST_SHARD=K/N): a
#   matrix that lists parts 1, 2 and 4 of 4, the part not reaching run.sh, one
#   artifact name for every part, or a limit below the floor for its OS;
# - on Linux, FLOW_TEST_OWN_PARTS=1 set on the Linux command only, so macOS
#   never sees it: moved into the step's environment, or left out;
# - a Linux part count that is not one part per file marked
#   `# flow-test: own-part` plus WF_REST_PARTS for the other files, so a
#   marker added without a row takes a part from the other files;
# - a Linux part with no suite that loads tests/lib/e2e.sh, computed by
#   run.sh's own-part rule, whose artifact upload would then fail;
# - e2e-factory-probe-4.test.sh without its linux-only marker, so the macOS
#   job would run it.
# tests/lib/flow-workflow-check.py reads the workflow as YAML and makes these
# checks; a text match passes a commented-out line or a row in another layout.
# Without PyYAML the checks skip with a pass. CI installs it, and its
# "Verify test prerequisites" step fails without it.

WF="$REPO_ROOT/.github/workflows/flow-tests.yml"
WF_HAVE_YAML=0
python3 -c "import yaml" >/dev/null 2>&1 && WF_HAVE_YAML=1

_flow_test_begin "flow-tests.yml runs every suite it should, in every part, with a long enough limit"
WF_LINUX_N=""
if [ "$WF_HAVE_YAML" = 0 ]; then
  _flow_assert_pass "SKIP: PyYAML not installed (apt install python3-yaml / pip install pyyaml)"
else
  WF_CHECK=$(python3 "$REPO_ROOT/plugins/flow/tests/lib/flow-workflow-check.py" "$WF" 2>&1)
  WF_LINUX_N=$(printf '%s\n' "$WF_CHECK" | sed -n 's/^LINUX_N=\([0-9][0-9]*\)$/\1/p')
  if printf '%s\n' "$WF_CHECK" | grep -q '^OK '; then
    _flow_assert_pass "the workflow holds: $(printf '%s\n' "$WF_CHECK" | sed -n 's/^OK //p')"
  else
    _flow_assert_fail "flow-tests.yml: $(printf '%s\n' "$WF_CHECK" | grep -v '^LINUX_N=' | tr '\n' ';')"
  fi
fi

_flow_test_begin "the pattern that keeps the System One stub suites off macOS matches them"
# On the macOS runner a stub scenario takes 13 s or more and stubs can fail to
# start in time, so those suites run on Linux only. The workflow selects them
# by a line that calls e2e_stub_start (the check above pins that line); here
# the pattern must still match the suites, or the macOS job would run them.
STUB_RE='^[[:space:]]*e2e_stub_start[[:space:]]'
STUB_SUITES=$(grep -lE "$STUB_RE" "$REPO_ROOT"/plugins/flow/tests/*.test.sh 2>/dev/null | wc -l | tr -d ' ')
if [ "${STUB_SUITES:-0}" -ge 1 ] && grep -qE "$STUB_RE" "$REPO_ROOT/plugins/flow/tests/e2e-system-one.test.sh"; then
  _flow_assert_pass "the pattern matches $STUB_SUITES suite(s), e2e-system-one.test.sh among them"
else
  _flow_assert_fail "the pattern matches no suite, or not e2e-system-one.test.sh: the macOS job would run the stub suites again"
fi

_flow_test_begin "the linux-only marker keeps e2e-factory-probe-4.test.sh off macOS"
# The workflow's macOS rule also leaves out a file with a line that is
# exactly the marker (the check above pins that line). The marker is built
# here so no line of this file is it.
LINUX_MARK="# flow-test: linux-only"
if grep -qxF "$LINUX_MARK" "$REPO_ROOT/plugins/flow/tests/e2e-factory-probe-4.test.sh"; then
  _flow_assert_pass "e2e-factory-probe-4.test.sh has the line $LINUX_MARK"
else
  _flow_assert_fail "e2e-factory-probe-4.test.sh has no line $LINUX_MARK: the macOS job would run it"
fi

_flow_test_begin "the Linux command alone sets FLOW_TEST_OWN_PARTS=1"
# The checker compares the step exactly; these copies show it notices the
# variable moved to the step's environment (macOS would then honour the
# marker, and each marked file would take one of its seven parts) or dropped
# from the Linux line (the long files would fall together again).
if [ "$WF_HAVE_YAML" = 0 ]; then
  _flow_assert_pass "SKIP: PyYAML not installed"
else
  WF_TMP=$(mktemp -d "${TMPDIR:-/tmp}/flow-ci-wf.XXXXXX") || WF_TMP=""
  if [ -z "$WF_TMP" ]; then
    _flow_assert_fail "mktemp -d failed"
  else
    awk '
      /^[[:space:]]*FLOW_TEST_OWN_PARTS=1 plugins\/flow\/tests\/run\.sh$/ { sub(/FLOW_TEST_OWN_PARTS=1 /, "") }
      { print }
      /^[[:space:]]*FLOW_TEST_SHARD: / { match($0, /^[[:space:]]*/); printf "%sFLOW_TEST_OWN_PARTS: \"1\"\n", substr($0, 1, RLENGTH) }
    ' "$WF" > "$WF_TMP/in-env.yml"
    awk '
      /^[[:space:]]*FLOW_TEST_OWN_PARTS=1 plugins\/flow\/tests\/run\.sh$/ { sub(/FLOW_TEST_OWN_PARTS=1 /, "") }
      { print }
    ' "$WF" > "$WF_TMP/no-own.yml"
    for _wf_case in in-env no-own; do
      if cmp -s "$WF" "$WF_TMP/$_wf_case.yml"; then
        _flow_assert_fail "the $_wf_case copy equals the workflow: the Linux line FLOW_TEST_OWN_PARTS=1 plugins/flow/tests/run.sh was not found"
        continue
      fi
      _wf_out=$(python3 "$REPO_ROOT/plugins/flow/tests/lib/flow-workflow-check.py" "$WF_TMP/$_wf_case.yml" 2>&1)
      if printf '%s\n' "$_wf_out" | grep -q "^BAD step 6 of test differs from the expected 'Run flow tests'"; then
        _flow_assert_pass "the checker refuses the $_wf_case copy: $(printf '%s\n' "$_wf_out" | grep '^BAD' | head -1)"
      else
        _flow_assert_fail "the checker does not refuse the $_wf_case copy: $(printf '%s\n' "$_wf_out" | tr '\n' ';')"
      fi
    done
    if [ -n "${FLOW_E2E_ARTIFACT_DIR:-}" ] && mkdir -p "$FLOW_E2E_ARTIFACT_DIR/flow-ci-workflow"; then
      cp "$WF_TMP/in-env.yml" "$WF_TMP/no-own.yml" "$FLOW_E2E_ARTIFACT_DIR/flow-ci-workflow/"
    fi
    rm -f "$WF_TMP/in-env.yml" "$WF_TMP/no-own.yml"
    rmdir "$WF_TMP"
  fi
fi

# The files run.sh gives a Linux part of their own: a line that is exactly
# the marker, in run.sh's list order (this file runs under run.sh, after the
# same locale pin). The marker is built here so no line of this file is it.
WF_MARK="# flow-test: own-part"
WF_REST_PARTS=4
WF_E2E_RE='^[[:space:]]*(&&[[:space:]]*)?source "\$REPO_ROOT/plugins/flow/tests/lib/e2e\.sh"'
WF_OWN=()
WF_REST=()
for _wf_f in "$REPO_ROOT"/plugins/flow/tests/*.test.sh; do
  if grep -qxF "$WF_MARK" "$_wf_f"; then WF_OWN+=("$_wf_f"); else WF_REST+=("$_wf_f"); fi
done
WF_M=${#WF_OWN[@]}

_flow_test_begin "the Linux matrix has a part for each own-part file and $WF_REST_PARTS for the rest"
if [ -n "$WF_LINUX_N" ]; then
  if [ $((WF_LINUX_N - WF_M)) -eq "$WF_REST_PARTS" ]; then
    _flow_assert_pass "$WF_LINUX_N Linux parts: $WF_M own-part file(s) and $WF_REST_PARTS for the rest"
  else
    _flow_assert_fail "$WF_LINUX_N Linux parts for $WF_M own-part file(s) leaves $((WF_LINUX_N - WF_M)) for the rest, not $WF_REST_PARTS: add or remove a ubuntu row with the marker"
  fi
  _wf_noe2e=""
  if [ "$WF_M" -gt 0 ]; then
    for _wf_f in "${WF_OWN[@]}"; do
      grep -qE "$WF_E2E_RE" "$_wf_f" || _wf_noe2e="$_wf_noe2e ${_wf_f##*/}"
    done
  fi
  if [ -z "$_wf_noe2e" ]; then
    _flow_assert_pass "each of the $WF_M own-part file(s) loads tests/lib/e2e.sh"
  else
    _flow_assert_fail "own-part files that do not load tests/lib/e2e.sh, whose part's artifact upload would fail:$_wf_noe2e"
  fi
elif [ "$WF_HAVE_YAML" = 1 ]; then
  _flow_assert_fail "no Linux part count was read from the matrix"
else
  _flow_assert_pass "SKIP: PyYAML not installed, so the Linux part count was not read"
fi

_flow_test_begin "every Linux part runs a suite that writes end-to-end artifacts"
# The upload step fails when a part wrote no artifact. A suite that loads
# tests/lib/e2e.sh writes one file per scenario; each Linux part, taken as
# run.sh takes it with FLOW_TEST_OWN_PARTS=1 (parts 1 to M the marked files in
# order, then the others by position i mod (N-M)), must hold one. Only the
# line that loads the library counts: a comment, a message or a quoted
# pattern naming the file does not.
WF_EMPTY=""
if [ -n "$WF_LINUX_N" ] && [ "$WF_LINUX_N" -le "$WF_M" ]; then
  _flow_assert_fail "$WF_LINUX_N Linux parts for $WF_M own-part file(s) leave no part for the other files"
elif [ -n "$WF_LINUX_N" ]; then
  _wf_k=1
  while [ "$_wf_k" -le "$WF_LINUX_N" ]; do
    _wf_hit=0
    if [ "$_wf_k" -le "$WF_M" ]; then
      ! grep -qE "$WF_E2E_RE" "${WF_OWN[$((_wf_k - 1))]}" || _wf_hit=1
    else
      _wf_i=0
      for _wf_f in "${WF_REST[@]}"; do
        if [ $((_wf_i % (WF_LINUX_N - WF_M))) -eq $((_wf_k - WF_M - 1)) ] && grep -qE "$WF_E2E_RE" "$_wf_f"; then
          _wf_hit=1
        fi
        _wf_i=$((_wf_i + 1))
      done
    fi
    [ "$_wf_hit" = 1 ] || WF_EMPTY="$WF_EMPTY $_wf_k/$WF_LINUX_N"
    _wf_k=$((_wf_k + 1))
  done
  if [ -z "$WF_EMPTY" ]; then
    _flow_assert_pass "each of the $WF_LINUX_N Linux parts holds a suite that loads tests/lib/e2e.sh"
  else
    _flow_assert_fail "Linux parts with no end-to-end suite, whose artifact upload would fail:$WF_EMPTY"
  fi
elif [ "$WF_HAVE_YAML" = 1 ]; then
  _flow_assert_fail "no Linux part count was read from the matrix"
else
  _flow_assert_pass "SKIP: PyYAML not installed, so the Linux part count was not read"
fi
