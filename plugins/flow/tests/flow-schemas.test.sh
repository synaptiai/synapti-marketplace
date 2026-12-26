# Tests for plugins/flow/schemas/v1/*.schema.json
#
# Contract:
#   - Every schema in schemas/v1/ has at least one positive fixture (validates).
#   - Every schema has at least one negative fixture (fails validation).
#   - Schemas use JSON Schema draft 2020-12 and are well-formed JSON.
#
# Prerequisites: python3 + PyYAML + jsonschema. SKIPS gracefully if any missing
# (CI provides them; a developer on a stripped system sees the skip rather
# than a cryptic failure).

# Skip the whole suite gracefully if Python dependencies are unavailable.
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
if ! python3 -c "import jsonschema" >/dev/null 2>&1; then
  _flow_test_begin "jsonschema prerequisite"
  _flow_assert_pass "SKIP: jsonschema not installed (pip install jsonschema)"
  return 0
fi

SCHEMA_DIR="$REPO_ROOT/plugins/flow/schemas/v1"
FIXTURE_DIR="$REPO_ROOT/plugins/flow/tests/fixtures"

# Helper: validate a YAML fixture against a schema. Echoes "ok" on success,
# "fail" on validation failure. Use the standalone `jsonschema` library via
# its Python API (the CLI's behavior across versions is inconsistent — some
# print "ok" on success, some are silent, and the exit codes are not stable
# across major versions).
_validate_fixture() {
  local schema_path="$1" fixture_path="$2"
  python3 - "$schema_path" "$fixture_path" <<'PYEOF' 2>&1
import sys
# Hostile-fork defense (matches journal-record.sh discipline).
sys.path[:] = [p for p in sys.path if p not in ("", ".")]
import json
import yaml
import jsonschema

schema_path, fixture_path = sys.argv[1:3]
with open(schema_path, "r", encoding="utf-8") as f:
    schema = json.load(f)
with open(fixture_path, "r", encoding="utf-8") as f:
    instance = yaml.safe_load(f)

try:
    jsonschema.validate(instance=instance, schema=schema)
    print("ok")
except jsonschema.ValidationError as e:
    # Print the first line of the validation error so the test can match
    # specific failure modes (missing-required vs invalid-enum etc.).
    print(f"fail: {str(e).splitlines()[0]}")
PYEOF
}

# --- Test 1: every schema is well-formed JSON
_flow_test_begin "all schemas are well-formed JSON"
for schema in "$SCHEMA_DIR"/*.schema.json; do
  ERR=$(jq . "$schema" 2>&1 >/dev/null)
  EXIT=$?
  assert_exit 0 "$EXIT" "$(basename "$schema") parses as JSON"
done

# --- Test 2: every schema is a valid JSON Schema document
_flow_test_begin "all schemas are valid JSON Schema documents"
for schema in "$SCHEMA_DIR"/*.schema.json; do
  RESULT=$(python3 - "$schema" <<'PYEOF' 2>&1
import sys, json, jsonschema
sys.path[:] = [p for p in sys.path if p not in ("", ".")]
with open(sys.argv[1], "r", encoding="utf-8") as f:
    schema = json.load(f)
try:
    jsonschema.Draft202012Validator.check_schema(schema)
    print("ok")
except jsonschema.SchemaError as e:
    print(f"schema-invalid: {e}")
PYEOF
)
  assert_equal "ok" "$RESULT" "$(basename "$schema") passes Draft202012Validator.check_schema"
done

# --- Test 3: FlowGoal positive fixture validates
_flow_test_begin "goal/valid.yaml validates against goal.schema.json"
RESULT=$(_validate_fixture "$SCHEMA_DIR/goal.schema.json" "$FIXTURE_DIR/goal/valid.yaml")
assert_equal "ok" "$RESULT" "goal/valid.yaml validates"

# --- Test 4: FlowGoal negative fixtures fail validation
_flow_test_begin "goal/missing-required.yaml is rejected"
RESULT=$(_validate_fixture "$SCHEMA_DIR/goal.schema.json" "$FIXTURE_DIR/goal/missing-required.yaml")
assert_contains "fail" "$RESULT" "missing required fields rejected"

_flow_test_begin "goal/invalid-status.yaml is rejected"
RESULT=$(_validate_fixture "$SCHEMA_DIR/goal.schema.json" "$FIXTURE_DIR/goal/invalid-status.yaml")
assert_contains "fail" "$RESULT" "invalid status enum rejected"

_flow_test_begin "goal/invalid-apiversion.yaml is rejected"
RESULT=$(_validate_fixture "$SCHEMA_DIR/goal.schema.json" "$FIXTURE_DIR/goal/invalid-apiversion.yaml")
assert_contains "fail" "$RESULT" "non-v1 apiVersion rejected"

_flow_test_begin "goal/invalid-risk-map.yaml is rejected"
RESULT=$(_validate_fixture "$SCHEMA_DIR/goal.schema.json" "$FIXTURE_DIR/goal/invalid-risk-map.yaml")
assert_contains "fail" "$RESULT" "risk_map row missing discriminating_check rejected"
assert_contains "discriminating_check" "$RESULT" "error names the missing column"

# --- Test 4b: goal fixture with risk_map rows validates (the positive fixture
# carries one row; older goals without the key must also validate)
_flow_test_begin "goal without specification.risk_map still validates (key is optional)"
TMP_GOAL=$(mktemp -t goal-no-riskmap.XXXXXX.yaml)
grep -v -E '^  risk_map:|^    - area:|^      plausible_wrong_version:|^      discriminating_check:' "$FIXTURE_DIR/goal/valid.yaml" > "$TMP_GOAL"
RESULT=$(_validate_fixture "$SCHEMA_DIR/goal.schema.json" "$TMP_GOAL")
rm -f "$TMP_GOAL"
assert_equal "ok" "$RESULT" "goal/valid.yaml minus risk_map validates"

# --- Test 5: FlowRun positive fixture validates
_flow_test_begin "run/valid.yaml validates against run.schema.json"
RESULT=$(_validate_fixture "$SCHEMA_DIR/run.schema.json" "$FIXTURE_DIR/run/valid.yaml")
assert_equal "ok" "$RESULT" "run/valid.yaml validates"

# --- Test 6: FlowRun negative fixture fails
_flow_test_begin "run/missing-required.yaml is rejected"
RESULT=$(_validate_fixture "$SCHEMA_DIR/run.schema.json" "$FIXTURE_DIR/run/missing-required.yaml")
assert_contains "fail" "$RESULT" "missing state rejected"

# --- Test 7: FlowActivity positive
_flow_test_begin "activity/valid.yaml validates against activity.schema.json"
RESULT=$(_validate_fixture "$SCHEMA_DIR/activity.schema.json" "$FIXTURE_DIR/activity/valid.yaml")
assert_equal "ok" "$RESULT" "activity/valid.yaml validates"

# --- Test 8: FlowActivity negative
_flow_test_begin "activity/missing-required.yaml is rejected"
RESULT=$(_validate_fixture "$SCHEMA_DIR/activity.schema.json" "$FIXTURE_DIR/activity/missing-required.yaml")
assert_contains "fail" "$RESULT" "missing activity block rejected"

# --- Test 9: FlowEvidence positive
_flow_test_begin "evidence/valid.yaml validates against evidence.schema.json"
RESULT=$(_validate_fixture "$SCHEMA_DIR/evidence.schema.json" "$FIXTURE_DIR/evidence/valid.yaml")
assert_equal "ok" "$RESULT" "evidence/valid.yaml validates"

# --- Test 10: FlowEvidence negative
_flow_test_begin "evidence/missing-required.yaml is rejected"
RESULT=$(_validate_fixture "$SCHEMA_DIR/evidence.schema.json" "$FIXTURE_DIR/evidence/missing-required.yaml")
assert_contains "fail" "$RESULT" "missing evidence block rejected"

# --- Test 10b: FlowEvidence metadata.id is at most 200 characters, the most
# flow-record-evidence.sh takes: its sidecar's temporary file name, the id
# and 27 more, must fit in a file name.
_flow_test_begin "evidence metadata.id of 200 characters validates, and of 201 is rejected"
for _len in 200 201; do
  TMP_EVIDENCE=$(mktemp -t evidence-long-id.XXXXXX.yaml)
  _long_id=$(python3 -c 'import sys; print("a" * int(sys.argv[1]))' "$_len")
  sed "s/^  id: evidence-ac1-test\$/  id: $_long_id/" "$FIXTURE_DIR/evidence/valid.yaml" > "$TMP_EVIDENCE"
  RESULT=$(_validate_fixture "$SCHEMA_DIR/evidence.schema.json" "$TMP_EVIDENCE")
  rm -f "$TMP_EVIDENCE"
  if [ "$_len" = 200 ]; then
    assert_equal "ok" "$RESULT" "an id of 200 characters validates"
  else
    assert_contains "fail" "$RESULT" "an id of 201 characters is rejected"
  fi
done

# --- Test 10c: FlowActivity metadata.id is at most 200 characters, the most
# flow-record-activity.sh takes; FlowRun metadata.id at most 255, a directory
# name. Each: the limit validates, one more is rejected.
_flow_test_begin "activity metadata.id of 200 characters validates, and of 201 is rejected; run metadata.id of 255 validates, and of 256 is rejected"
for _case in "activity task-ac1 200 ok" "activity task-ac1 201 fail" "run 2026-05-20T143000Z-issue-42 255 ok" "run 2026-05-20T143000Z-issue-42 256 fail"; do
  set -- $_case
  TMP_ID_FIXTURE=$(mktemp -t "$1-long-id.XXXXXX.yaml")
  if [ "$1" = run ]; then
    _long_id=$(python3 -c 'import sys; p = "2026-05-20T143000Z-"; print(p + "a" * (int(sys.argv[1]) - len(p)))' "$3")
  else
    _long_id=$(python3 -c 'import sys; print("a" * int(sys.argv[1]))' "$3")
  fi
  sed "s/^  id: $2\$/  id: $_long_id/" "$FIXTURE_DIR/$1/valid.yaml" > "$TMP_ID_FIXTURE"
  RESULT=$(_validate_fixture "$SCHEMA_DIR/$1.schema.json" "$TMP_ID_FIXTURE")
  rm -f "$TMP_ID_FIXTURE"
  if [ "$4" = ok ]; then
    assert_equal "ok" "$RESULT" "a $1 id of $3 characters validates"
  else
    assert_contains "fail" "$RESULT" "a $1 id of $3 characters is rejected"
  fi
done
set --

# --- Test 11: FlowWorkflow positive
_flow_test_begin "workflow/valid.yaml validates against workflow.schema.json"
RESULT=$(_validate_fixture "$SCHEMA_DIR/workflow.schema.json" "$FIXTURE_DIR/workflow/valid.yaml")
assert_equal "ok" "$RESULT" "workflow/valid.yaml validates"

# --- Test 12: FlowWorkflow negative
_flow_test_begin "workflow/missing-required.yaml is rejected"
RESULT=$(_validate_fixture "$SCHEMA_DIR/workflow.schema.json" "$FIXTURE_DIR/workflow/missing-required.yaml")
assert_contains "fail" "$RESULT" "missing workflow required fields rejected"

# --- Test 13: FlowTrigger positive
_flow_test_begin "trigger/valid.yaml validates against trigger.schema.json"
RESULT=$(_validate_fixture "$SCHEMA_DIR/trigger.schema.json" "$FIXTURE_DIR/trigger/valid.yaml")
assert_equal "ok" "$RESULT" "trigger/valid.yaml validates"

# --- Test 14: FlowTrigger negative — missing required fields
_flow_test_begin "trigger/missing-required.yaml is rejected"
RESULT=$(_validate_fixture "$SCHEMA_DIR/trigger.schema.json" "$FIXTURE_DIR/trigger/missing-required.yaml")
assert_contains "fail" "$RESULT" "missing trigger required fields rejected"

# --- Test 15: FlowTrigger negative — empty forbidden_actions (Tier-3 deny missing)
# Schema-enforced (not just documented): forbidden_actions MUST contain
# 'merge' and 'release'. Empty array fails schema validation deterministically.
_flow_test_begin "trigger/missing-tier3-deny.yaml is rejected (Tier-3 schema enforcement)"
RESULT=$(_validate_fixture "$SCHEMA_DIR/trigger.schema.json" "$FIXTURE_DIR/trigger/missing-tier3-deny.yaml")
assert_contains "fail" "$RESULT" "forbidden_actions without merge+release rejected"

# --- Test 16: every plugin-shipped workflow validates against the schema
_flow_test_begin "all plugin workflows validate against workflow.schema.json"
WORKFLOW_FAILURES=0
for wf in "$REPO_ROOT"/plugins/flow/workflows/*.workflow.yaml; do
  RESULT=$(_validate_fixture "$SCHEMA_DIR/workflow.schema.json" "$wf")
  if [ "$RESULT" != "ok" ]; then
    WORKFLOW_FAILURES=$((WORKFLOW_FAILURES + 1))
    echo "  -> $(basename "$wf"): $RESULT" >&2
  fi
done
assert_equal "0" "$WORKFLOW_FAILURES" "all 7 plugin workflows validate"

# --- Test 17: every plugin-shipped trigger template validates against the schema
# Templates use ${VAR} placeholders; we substitute trivial values so YAML
# parses correctly, then validate.
_flow_test_begin "all plugin trigger templates validate against trigger.schema.json"
TRIGGER_FAILURES=0
for tt in "$REPO_ROOT"/plugins/flow/triggers/templates/*.trigger.yaml; do
  TMP=$(mktemp -t trigger-fixture.XXXXXX.yaml)
  # Substitute placeholders with the values /flow:watch gives them. A branch
  # name holds '/', as every flow branch does; the metadata.id pattern
  # permits only [a-z0-9-], so a template must build its id from
  # ${BRANCH_SLUG}, never from ${BRANCH}.
  sed -e 's/\${PR}/42/g' \
      -e 's|\${BRANCH_SLUG}|feature-issue-7-example|g' \
      -e 's|\${DEFAULT_BRANCH}|main|g' \
      -e 's|\${BRANCH}|feature/issue-7-example|g' \
      -e 's|\${REPO}|example-example|g' \
      -e "s|\\\${NOW}|2026-05-20T14:30:00Z|g" \
      -e 's/\${ISSUE}/100/g' \
      "$tt" > "$TMP"
  RESULT=$(_validate_fixture "$SCHEMA_DIR/trigger.schema.json" "$TMP")
  rm -f "$TMP"
  if [ "$RESULT" != "ok" ]; then
    TRIGGER_FAILURES=$((TRIGGER_FAILURES + 1))
    echo "  -> $(basename "$tt"): $RESULT" >&2
  fi
done
assert_equal "0" "$TRIGGER_FAILURES" "all 5 plugin trigger templates validate after \${VAR} substitution"

# --- The FlowRun creation template in references/run-state-templates.md is
# what run-state-management writes at command entry, so it must validate
# against run.schema.json once its placeholders are filled. state.current_activity
# is typed string in the schema: a template that writes it as null fails here.
_flow_test_begin "run-state-templates.md FlowRun creation template validates against run.schema.json"
TEMPLATES_MD="$REPO_ROOT/plugins/flow/references/run-state-templates.md"
TMP_RUN=$(mktemp -t run-template.XXXXXX)
# First ```yaml fence after the "## FlowRun" heading.
awk '/^## FlowRun/{s=1} s&&/^```yaml$/{f=1;next} f&&/^```$/{exit} f' "$TEMPLATES_MD" |
  sed -e 's/\${[A-Z_]*:-null}/null/g' \
      -e 's/\${RUN_ID}/2026-05-20T143000Z-issue-42/g' \
      -e 's/\${NOW}/2026-05-20T14:30:00Z/g' \
      -e 's/\${[A-Z_]*}/example/g' > "$TMP_RUN"
assert_contains "kind: FlowRun" "$(cat "$TMP_RUN")" "the FlowRun fence was extracted"
RESULT=$(_validate_fixture "$SCHEMA_DIR/run.schema.json" "$TMP_RUN")
rm -f "$TMP_RUN"
assert_equal "ok" "$RESULT" "the filled creation template validates"

# Every run status the templates name is one the schema accepts: the
# `state.status` comments list the allowed values.
_flow_test_begin "run status values named in run-state-templates.md are all in run.schema.json"
SCHEMA_STATUSES=$(jq -r '.properties.state.properties.status.enum[]' "$SCHEMA_DIR/run.schema.json" | sort | tr '\n' ' ')
DOC_STATUSES=$(awk '/^state:/{s=1;next} s&&/^[^ ]/{s=0} s&&/^  status:/' "$TEMPLATES_MD" |
  sed -e 's/^  status:[[:space:]]*//' -e 's/#//' | tr '|' ' ' | tr -s ' ' '\n' |
  grep -v '^$' | grep -v '^or$' | sort -u)
UNKNOWN=""
for st in $DOC_STATUSES; do
  case " $SCHEMA_STATUSES " in *" $st "*) ;; *) UNKNOWN="$UNKNOWN $st" ;; esac
done
assert_contains "completed" "$DOC_STATUSES" "the status comments were read"
assert_equal "" "$UNKNOWN" "no documented run status is missing from the schema enum"

# The factory's probe record gains the worker area and the session-mode root
# in phase 1c (spec "Record shapes"): worker_area takes factory_path's
# pattern (an absolute path, or ~/ and $TMPDIR/ in an exported copy);
# sessions_root is written only to the live record, so it is absolute. The
# base is the record exported into this branch.
_flow_test_begin "factory-probes.schema.json: worker_area and sessions_root take absolute paths and refuse relative ones"
PROBES_RESULT=$(python3 - "$SCHEMA_DIR/factory-probes.schema.json" "$REPO_ROOT/docs/flow-factory/probes.json" <<'PYEOF' 2>&1
import sys
sys.path[:] = [p for p in sys.path if p not in ("", ".")]
import copy, json
import jsonschema
schema = json.load(open(sys.argv[1], encoding="utf-8"))
base = json.load(open(sys.argv[2], encoding="utf-8"))
V = jsonschema.Draft202012Validator(schema)
def check(label, edit):
    d = copy.deepcopy(base)
    edit(d)
    errs = sorted(V.iter_errors(d), key=lambda e: list(e.path))
    print("%s %s%s" % (label, "invalid" if errs else "valid",
                       (" " + "/".join(str(p) for p in errs[0].path)) if errs else ""))
check("exported record", lambda d: None)
check("worker_area absolute", lambda d: d.update(worker_area="/Users/someone/.local/state/flow-factory/octo_repo-0123456789ab"))
check("worker_area home", lambda d: d.update(worker_area="~/.local/state/flow-factory/octo_repo-0123456789ab"))
check("worker_area tmpdir", lambda d: d.update(worker_area="$TMPDIR/flow-factory/octo_repo-0123456789ab"))
check("worker_area relative", lambda d: d.update(worker_area=".local/state/flow-factory/octo_repo-0123456789ab"))
check("worker_area number", lambda d: d.update(worker_area=5))
check("sessions_root absolute", lambda d: d.update(sessions_root="/Users/someone/.local/state"))
check("sessions_root relative", lambda d: d.update(sessions_root=".local/state"))
check("sessions_root home", lambda d: d.update(sessions_root="~/.local/state"))
PYEOF
)
for PROBES_LINE in "exported record valid" "worker_area absolute valid" "worker_area home valid" "worker_area tmpdir valid" \
    "worker_area relative invalid worker_area" "worker_area number invalid worker_area" \
    "sessions_root absolute valid" "sessions_root relative invalid sessions_root" "sessions_root home invalid sessions_root"; do
  assert_contains "$PROBES_LINE" "$PROBES_RESULT" "probe record: $PROBES_LINE"
done

# The engine's own GitHub writes in P1's engine step are recorded beside the
# worker's, each marked engine: true (#358 design-step E-21); a recorded
# write that says engine: false is refused, so a worker's write cannot be
# relabelled as an engine one. The base is the record exported into this
# branch, with one write added to P1's github_writes.
_flow_test_begin "factory-probes.schema.json: a github_writes entry takes engine true and refuses engine false"
PROBES_RESULT=$(python3 - "$SCHEMA_DIR/factory-probes.schema.json" "$REPO_ROOT/docs/flow-factory/probes.json" <<'PYEOF' 2>&1
import sys
sys.path[:] = [p for p in sys.path if p not in ("", ".")]
import copy, json
import jsonschema
schema = json.load(open(sys.argv[1], encoding="utf-8"))
base = json.load(open(sys.argv[2], encoding="utf-8"))
V = jsonschema.Draft202012Validator(schema)
def check(label, entry):
    d = copy.deepcopy(base)
    d["probes"]["P1"]["github_writes"].append(entry)
    errs = list(V.iter_errors(d))
    print("%s %s" % (label, "invalid" if errs else "valid"))
check("engine true", {"repo": "danielbentes/flow-factory-sandbox", "call": "pr create", "engine": True})
check("engine false", {"repo": "danielbentes/flow-factory-sandbox", "call": "pr create", "engine": False})
check("engine string", {"repo": "danielbentes/flow-factory-sandbox", "call": "pr create", "engine": "yes"})
check("no engine", {"repo": "danielbentes/flow-factory-sandbox", "call": "pr create"})
PYEOF
)
for PROBES_LINE in "engine true valid" "engine false invalid" "engine string invalid" "no engine valid"; do
  assert_contains "$PROBES_LINE" "$PROBES_RESULT" "probe record github_writes: $PROBES_LINE"
done
