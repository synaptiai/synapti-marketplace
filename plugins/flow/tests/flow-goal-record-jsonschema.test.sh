# Tests that bin/flow-goal-record.sh emits a stderr WARN
# when jsonschema is unavailable instead of silently skipping validation,
# and that --create records the goal in the per-user trust ledger
# (bin/flow-goal-trust.sh) without ever failing the create over the ledger.
#
# Strategy: Run the helper under a PYTHONPATH-isolated subshell that fails
# the `import jsonschema` line. The WARN is deduplicated per day through a
# sentinel file under TMPDIR, so TMPDIR is isolated per test.
#
# Every invocation sets FLOW_STATE_DIR under a temp dir so the trust ledger
# never lands in the developer's real ~/.claude/flow-state.

HELPER="$REPO_ROOT/plugins/flow/bin/flow-goal-record.sh"

FJS_CLEANUP_PATHS=()
_fjs_cleanup() {
  local p
  for p in "${FJS_CLEANUP_PATHS[@]:-}"; do
    [ -n "$p" ] && rm -rf "$p" 2>/dev/null
  done
}
trap _fjs_cleanup EXIT

_fjs_mkdir() {
  local out
  out=$(mktemp -d -t flow-jsonschema-warn.tests.XXXXXX 2>/dev/null)
  [ -z "$out" ] && { echo "mktemp failed" >&2; exit 2; }
  FJS_CLEANUP_PATHS+=("$out" "$out.flow-state")
  printf '%s' "$out"
}

if ! command -v python3 >/dev/null 2>&1; then
  _flow_test_begin "python3 prerequisite"
  _flow_assert_pass "SKIP: python3 not installed"
  return 0
fi
if ! python3 -c "import yaml" >/dev/null 2>&1; then
  _flow_test_begin "PyYAML prerequisite"
  _flow_assert_pass "SKIP: PyYAML not installed"
  return 0
fi

# Construct a minimal valid goal YAML. The helper validates against the schema
# when jsonschema is available; the test verifies the WARN appears when it isn't.
_fjs_write_goal() {
  local path="$1"
  cat > "$path" <<'EOF'
apiVersion: flow.synapti.ai/v1
kind: FlowGoal
metadata:
  id: issue-jsonschema-test
  created_at: "2026-05-21T00:00:00Z"
scope:
  repo: owner/example
  branch: feature/test
objective:
  outcome: Test outcome
  acceptance_criteria:
    - id: AC1
      text: First criterion
      status: pending
evaluator:
  type: hybrid
lifecycle:
  status: draft
EOF
}

# --- Test 1: when jsonschema is unavailable, helper emits a stderr WARN
_flow_test_begin "WARN when jsonschema is missing"
DIR=$(_fjs_mkdir)
GOAL="$DIR/.flow/goals/issue-jsonschema-test.goal.yaml"
mkdir -p "$DIR/.flow/goals"
_fjs_write_goal "$GOAL"

# Stub out jsonschema: create a fake site-packages dir with a sentinel module
# that intercepts the import and raises ImportError. Easier approach: use
# PYTHONPATH to point at a directory that contains an empty jsonschema module
# whose import errors out.
#
# Cleanest portable approach: set up a PYTHONPATH that DOESN'T include the
# system jsonschema, AND export a sentinel that overrides. We can use a
# Python script that monkey-patches sys.modules before the helper imports.
# But the helper invokes python3 itself via a heredoc — we can't inject
# pre-import hooks easily.
#
# Pragmatic alternative: install jsonschema's name as a broken module via
# usercustomize.py / sitecustomize.py. Or simpler: use a sitecustomize
# located on a PYTHONPATH dir that runs at interpreter start and removes
# jsonschema from sys.modules.

CUSTOM_DIR=$(_fjs_mkdir)
# Block `import jsonschema` by SHADOWING it on PYTHONPATH, not via
# sitecustomize.py. sitecustomize is only honoured when the interpreter's
# `site` processing picks it up, and on the macos-latest runner it did not —
# the stub never loaded, the real jsonschema imported, validation succeeded,
# and the WARN this test exists to check was never printed. The test then
# failed for a reason that had nothing to do with the code under test.
#
# A module of this name earlier on sys.path is honoured by any interpreter
# that honours PYTHONPATH at all, which is the condition the rest of the
# harness already depends on.
cat > "$CUSTOM_DIR/jsonschema.py" <<'PYEOF'
# Test stub — shadows the real jsonschema so the helper takes its WARN path.
raise ImportError("test stub: jsonschema blocked")
PYEOF

# WARN dedup uses per-day file sentinel at $TMPDIR/. Isolate TMPDIR
# so the test sentinel doesn't survive across runs (which would silently pass
# even if the WARN logic regressed). Use TMPDIR (not HOME) because HOME
# isolation also breaks Python's user-site-packages lookup and hides PyYAML.
ISOLATED_TMP=$(_fjs_mkdir)
ERR=$(cd "$DIR" && TMPDIR="$ISOLATED_TMP" PYTHONPATH="$CUSTOM_DIR" CLAUDE_PLUGIN_ROOT="$REPO_ROOT/plugins/flow" FLOW_STATE_DIR="$DIR.flow-state" \
  bash "$HELPER" --create --goal-file "$GOAL" 2>&1 >/dev/null)
# Helper may succeed (validation skipped) but MUST print the WARN.
assert_contains "jsonschema unavailable" "$ERR" "stderr surfaces the missing jsonschema"
assert_contains "WARN" "$ERR" "WARN tag visible in the message"

# --- Test 1b: Second invocation in the same isolated HOME — WARN should NOT
# re-fire (per-day sentinel dedup works).
_flow_test_begin "WARN deduped across same-day invocations"
GOAL2="$DIR/.flow/goals/issue-jsonschema-test-second.goal.yaml"
cat > "$GOAL2" <<'EOF'
apiVersion: flow.synapti.ai/v1
kind: FlowGoal
metadata:
  id: issue-jsonschema-test-second
  created_at: "2026-05-21T00:00:00Z"
scope:
  repo: owner/example
  branch: feature/test
objective:
  outcome: Test outcome
  acceptance_criteria:
    - id: AC1
      text: First criterion
      status: pending
evaluator:
  type: hybrid
lifecycle:
  status: draft
EOF
ERR2=$(cd "$DIR" && TMPDIR="$ISOLATED_TMP" PYTHONPATH="$CUSTOM_DIR" CLAUDE_PLUGIN_ROOT="$REPO_ROOT/plugins/flow" FLOW_STATE_DIR="$DIR.flow-state" \
  bash "$HELPER" --create --goal-file "$GOAL2" 2>&1 >/dev/null)
assert_not_contains "jsonschema unavailable" "$ERR2" "WARN does NOT re-fire on same-day second invocation"

# --- Test 2: when jsonschema IS available, no WARN is emitted
_flow_test_begin "no WARN when jsonschema present"
if ! python3 -c "import jsonschema" >/dev/null 2>&1; then
  _flow_assert_pass "SKIP: jsonschema not installed on this host (cannot test the happy path)"
else
  # Use a fresh goal+dir so the previous test's state doesn't interfere.
  DIR2=$(_fjs_mkdir)
  GOAL2="$DIR2/.flow/goals/issue-jsonschema-test-2.goal.yaml"
  mkdir -p "$DIR2/.flow/goals"
  cat > "$GOAL2" <<'EOF'
apiVersion: flow.synapti.ai/v1
kind: FlowGoal
metadata:
  id: issue-jsonschema-test-2
  created_at: "2026-05-21T00:00:00Z"
scope:
  repo: owner/example
  branch: feature/test
objective:
  outcome: Test outcome
  acceptance_criteria:
    - id: AC1
      text: First criterion
      status: pending
evaluator:
  type: hybrid
lifecycle:
  status: draft
EOF
  ERR=$(cd "$DIR2" && CLAUDE_PLUGIN_ROOT="$REPO_ROOT/plugins/flow" FLOW_STATE_DIR="$DIR2.flow-state" \
    bash "$HELPER" --create --goal-file "$GOAL2" 2>&1 >/dev/null)
  assert_not_contains "jsonschema unavailable" "$ERR" "no WARN when jsonschema present"
fi

# --- Test 3: --create records the goal in the trust ledger
_flow_test_begin "--create records the goal in FLOW_STATE_DIR/goal-trust.jsonl"
DIR3=$(_fjs_mkdir)
GOAL3="$DIR3/issue-trust-record.yaml"
mkdir -p "$DIR3/.flow/goals"
cat > "$GOAL3" <<'EOF'
apiVersion: flow.synapti.ai/v1
kind: FlowGoal
metadata:
  id: issue-trust-record
  created_at: "2026-05-21T00:00:00Z"
scope:
  repo: owner/example
  branch: feature/test
objective:
  outcome: Test outcome
  acceptance_criteria:
    - id: AC1
      text: First criterion
      verification_command: 'true'
      must_pass: true
      status: pending
evaluator:
  type: deterministic
lifecycle:
  status: draft
EOF
OUT=$(cd "$DIR3" && CLAUDE_PLUGIN_ROOT="$REPO_ROOT/plugins/flow" FLOW_STATE_DIR="$DIR3.flow-state" CLAUDE_SESSION_ID="rec-sess" \
  bash "$HELPER" --create --goal-file "$GOAL3" 2>&1); RC=$?
assert_exit 0 "$RC" "create succeeds"
assert_file_exists "$DIR3/.flow/goals/issue-trust-record.goal.yaml" "goal written"
assert_file_exists "$DIR3.flow-state/goal-trust.jsonl" "trust ledger created"
ENTRY=$(tail -1 "$DIR3.flow-state/goal-trust.jsonl")
assert_equal "issue-trust-record" "$(echo "$ENTRY" | jq -r '.goal_id')" "ledger entry names the goal"
assert_equal "rec-sess" "$(echo "$ENTRY" | jq -r '.session_id')" "ledger entry carries the session id"
CHECK=$(cd "$DIR3" && FLOW_STATE_DIR="$DIR3.flow-state" "$REPO_ROOT/plugins/flow/bin/flow-goal-trust.sh" check --goal-file .flow/goals/issue-trust-record.goal.yaml 2>/dev/null); RC=$?
assert_exit 0 "$RC" "written goal is trusted"
assert_equal "TRUSTED=yes" "$CHECK" "check prints TRUSTED=yes"
assert_not_contains "trust ledger record failed" "$OUT" "no failure note on the happy path"

# --- Test 4: a ledger failure never fails the create (note on stderr)
_flow_test_begin "--create succeeds when the trust ledger is a symlink (stderr note only)"
DIR4=$(_fjs_mkdir)
GOAL4="$DIR4/issue-trust-symlink.yaml"
mkdir -p "$DIR4/.flow/goals" "$DIR4.flow-state"
: > "$DIR4/victim.jsonl"
ln -s "$DIR4/victim.jsonl" "$DIR4.flow-state/goal-trust.jsonl"
sed 's/issue-trust-record/issue-trust-symlink/' "$GOAL3" > "$GOAL4"
OUT=$(cd "$DIR4" && CLAUDE_PLUGIN_ROOT="$REPO_ROOT/plugins/flow" FLOW_STATE_DIR="$DIR4.flow-state" \
  bash "$HELPER" --create --goal-file "$GOAL4" 2>&1); RC=$?
assert_exit 0 "$RC" "create still exits 0"
assert_file_exists "$DIR4/.flow/goals/issue-trust-symlink.goal.yaml" "goal written despite ledger failure"
assert_contains "trust ledger record failed" "$OUT" "stderr notes the ledger failure"
assert_contains "flow-goal-trust.sh record --goal-file .flow/goals/issue-trust-symlink.goal.yaml" "$OUT" "note gives the re-record command"
assert_contains "symlink" "$OUT" "note carries the underlying reason"
assert_equal "0" "$(wc -c < "$DIR4/victim.jsonl" | tr -d ' ')" "nothing written through the symlink"

# --- Test 5: an existing goal of the wrong shape is not clobbered
# The helper refuses to overwrite a goal it cannot read, so that an active
# goal's contract and evidence history are never lost to a re-create. That
# refusal covered parse errors only: a file that is valid YAML but not a
# mapping took neither the status branch nor the except branch, fell through,
# and was overwritten — the same answer the helper gives when no file exists.
_flow_test_begin "--create refuses to overwrite a goal that is valid YAML but not a mapping"
DIR5=$(_fjs_mkdir)
mkdir -p "$DIR5/.flow/goals" "$DIR5.flow-state"
GOAL5="$DIR5/issue-shape.yaml"
_fjs_write_goal "$GOAL5"
sed -i.bak 's/issue-jsonschema-test/issue-shape/' "$GOAL5" && rm -f "$GOAL5.bak"
# The file already on disk is a list, not a mapping.
printf -- '- not: a goal\n- just: a list\n' > "$DIR5/.flow/goals/issue-shape.goal.yaml"
BEFORE=$(cat "$DIR5/.flow/goals/issue-shape.goal.yaml")
OUT=$(cd "$DIR5" && CLAUDE_PLUGIN_ROOT="$REPO_ROOT/plugins/flow" FLOW_STATE_DIR="$DIR5.flow-state" \
  bash "$HELPER" --create --goal-file "$GOAL5" 2>&1); RC=$?
assert_exit 2 "$RC" "refuses with the same code as an unreadable goal"
assert_contains "not a mapping" "$OUT" "and says what is wrong with it"
assert_equal "$BEFORE" "$(cat "$DIR5/.flow/goals/issue-shape.goal.yaml")" "the file on disk is untouched"

# --- Test 6: a lifecycle that is present but not a mapping blocks the transition
# Every guard on an update keys off current_status, and the transition table is
# skipped entirely when it is None. `lifecycle: []` is falsy, so `or {}` made it
# None — indistinguishable from a goal mid-creation — and any new status was
# accepted, including a jump straight to achieved with no evaluation behind it.
_flow_test_begin "--update-lifecycle refuses a goal whose lifecycle is not a mapping"
DIR6=$(_fjs_mkdir)
mkdir -p "$DIR6/.flow/goals" "$DIR6.flow-state"
_fjs_write_goal "$DIR6/.flow/goals/issue-falsy.goal.yaml"
python3 - "$DIR6/.flow/goals/issue-falsy.goal.yaml" <<'PY'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
s = s.replace("id: issue-jsonschema-test", "id: issue-falsy")
s = s.replace("lifecycle:\n  status: draft\n", "lifecycle: []\n")
open(p, "w", encoding="utf-8").write(s)
PY
cat > "$DIR6/frag.yaml" <<'YAML'
lifecycle:
  status: achieved
YAML
OUT=$(cd "$DIR6" && CLAUDE_PLUGIN_ROOT="$REPO_ROOT/plugins/flow" FLOW_STATE_DIR="$DIR6.flow-state" \
  bash "$HELPER" --update-lifecycle --goal-id issue-falsy --lifecycle-file "$DIR6/frag.yaml" 2>&1); RC=$?
assert_exit 1 "$RC" "the update is refused"
assert_contains "not a mapping" "$OUT" "and the reason names the shape"
assert_not_contains "status: achieved" "$(cat "$DIR6/.flow/goals/issue-falsy.goal.yaml")" \
  "the goal did not reach achieved without an evaluation"

# --- The WARN's sentinel sits in a temporary directory that can be shared
# (/tmp). A symlink put at its name before the first WARN of the day, pointing
# at a name that does not exist yet, must not be followed: the old open("w")
# made an empty file at the link's target, wherever it pointed.
_flow_test_begin "the WARN sentinel is not made through a symlink at its name"
DIR7=$(_fjs_mkdir)
_fjs_write_goal "$DIR7/goal.yaml"
LINK_TMP=$(_fjs_mkdir)
_user=$(python3 -c 'import getpass; u = getpass.getuser() or "default"; print("".join(c for c in u if c.isalnum() or c in "_-")[:32] or "default")')
_today=$(python3 -c 'import datetime; print(datetime.date.today().isoformat())')
ln -s "$DIR7/made-through-link" "$LINK_TMP/flow-warn-jsonschema-$_user-$_today"
ERR=$(cd "$DIR7" && TMPDIR="$LINK_TMP" PYTHONPATH="$CUSTOM_DIR" CLAUDE_PLUGIN_ROOT="$REPO_ROOT/plugins/flow" FLOW_STATE_DIR="$DIR7.flow-state" \
  bash "$HELPER" --create --goal-file "$DIR7/goal.yaml" 2>&1 >/dev/null); RC=$?
assert_exit 0 "$RC" "the goal is created"
assert_contains "jsonschema unavailable" "$ERR" "the WARN fires"
assert_equal "absent" "$([ -e "$DIR7/made-through-link" ] && echo present || echo absent)" "nothing is made at the symlink's target"
# The activity and evidence writers share the sentinel's name.
cp "$REPO_ROOT/plugins/flow/tests/fixtures/activity/valid.yaml" "$DIR7/activity.yaml"
cp "$REPO_ROOT/plugins/flow/tests/fixtures/evidence/valid.yaml" "$DIR7/evidence.yaml"
for run in "flow-record-activity.sh --run-id R-link --activity-file $DIR7/activity.yaml" \
           "flow-record-evidence.sh --run-id R-link --evidence-file $DIR7/evidence.yaml"; do
  # shellcheck disable=SC2086 # run is the script's name and its arguments
  ERR=$(cd "$DIR7" && TMPDIR="$LINK_TMP" PYTHONPATH="$CUSTOM_DIR" CLAUDE_PLUGIN_ROOT="$REPO_ROOT/plugins/flow" \
    bash "$REPO_ROOT/plugins/flow/bin/"$run 2>&1 >/dev/null); RC=$?
  assert_exit 0 "$RC" "${run%% *} records"
  assert_contains "jsonschema unavailable" "$ERR" "${run%% *} warns"
  assert_equal "absent" "$([ -e "$DIR7/made-through-link" ] && echo present || echo absent)" "${run%% *} makes nothing at the symlink's target"
done

# --- An option the mode does not use is refused, exit 1, before anything is
# written: --create takes only --goal-file (and --runtime-dir, which every
# mode takes); --update-lifecycle takes every option but --goal-file. The
# header's Usage is the source.
_flow_test_begin "--create refuses, exit 1, each option it does not use, and writes no goal"
DIR8=$(_fjs_mkdir)
_fjs_write_goal "$DIR8/goal.yaml"
printf 'lifecycle:\n  status: active\n' > "$DIR8/frag.yaml"
for opt in "--goal-id|issue-jsonschema-test" "--lifecycle-file|$DIR8/frag.yaml" "--from-status|draft" \
           --merge --patch --increment-turns "--goal-id|"; do
  case "$opt" in
    *"|"*) args=("${opt%%|*}" "${opt#*|}") ;;
    *) args=("$opt") ;;
  esac
  OUT=$(cd "$DIR8" && CLAUDE_PLUGIN_ROOT="$REPO_ROOT/plugins/flow" FLOW_STATE_DIR="$DIR8.flow-state" \
    bash "$HELPER" --create --goal-file "$DIR8/goal.yaml" "${args[@]}" 2>&1); RC=$?
  assert_exit 1 "$RC" "--create with $opt is refused"
  assert_contains "${args[0]} is not an option of --create" "$OUT" "and the message names ${args[0]}"
  assert_equal "absent" "$([ -e "$DIR8/.flow/goals/issue-jsonschema-test.goal.yaml" ] && echo present || echo absent)" "no goal written with $opt"
done

_flow_test_begin "--update-lifecycle refuses, exit 1, --goal-file, and leaves the goal as it was"
DIR9=$(_fjs_mkdir)
_fjs_write_goal "$DIR9/goal.yaml"
(cd "$DIR9" && CLAUDE_PLUGIN_ROOT="$REPO_ROOT/plugins/flow" FLOW_STATE_DIR="$DIR9.flow-state" \
  bash "$HELPER" --create --goal-file "$DIR9/goal.yaml" >/dev/null 2>&1)
printf 'lifecycle:\n  status: active\n' > "$DIR9/frag.yaml"
BEFORE=$(cat "$DIR9/.flow/goals/issue-jsonschema-test.goal.yaml" 2>/dev/null || echo absent)
for opt in "--goal-file|$DIR9/goal.yaml" "--goal-file|"; do
  OUT=$(cd "$DIR9" && CLAUDE_PLUGIN_ROOT="$REPO_ROOT/plugins/flow" FLOW_STATE_DIR="$DIR9.flow-state" \
    bash "$HELPER" --update-lifecycle --goal-id issue-jsonschema-test --lifecycle-file "$DIR9/frag.yaml" \
    "${opt%%|*}" "${opt#*|}" 2>&1); RC=$?
  assert_exit 1 "$RC" "--update-lifecycle with $opt is refused"
  assert_contains "--goal-file is not an option of --update-lifecycle" "$OUT" "and the message names --goal-file"
done
assert_contains "status: draft" "$BEFORE" "the goal was created as draft"
assert_equal "$BEFORE" "$(cat "$DIR9/.flow/goals/issue-jsonschema-test.goal.yaml" 2>/dev/null || echo absent)" "the goal is unchanged"
