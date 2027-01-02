# shellcheck shell=bash
# The factory's job and directive schemas, and the standard-library validator
# the engine checks job.json, directives, leases, results, stored events and
# shell report lines with, compared against jsonschema as the reference.
#
# Ways it can be wrong, written down before the checks:
#   S1 the stdlib validator accepts an instance jsonschema refuses
#   S2 it refuses an instance jsonschema accepts
#   S3 a schema keyword the validator does not implement is ignored silently,
#      including one nested in a $defs entry that nothing references
#   S4 additionalProperties: false is not enforced
#   S5 a $ref into $defs is not followed, or def_name is ignored
#   S6 Python's own rules leak in: true taken as an integer or as 1 in an
#      enum or const, 1.0 refused as an integer, minimum or pattern applied to
#      a value of another type (null beside a minimum), pattern matched at the
#      start only instead of searched, a keyword beside a $ref dropped
#   S7 an invalid fixture is refused for a reason other than the one change
#      it was written with, so the agreement on "invalid" proves nothing; or
#      a missing required field is reported at its parent, not at its own
#      name (the engine reports `schema: <path of the first error>`)
#   S8 the schema's state list drifts from the state table, or its stage
#      list from the directive id pattern
#   S9 a property whose name is a keyword the validator lacks (format) is
#      refused as if it were that keyword
#   S10 a shape copied into a second schema drifts from its first copy: the
#      job's held event from the stored event, the job's pending intent from
#      the outbox item, a tier key list from the settings schema's tiers
#   S11 a phase 1b settings key is missing from settings.json or schema.json,
#      has another default, or takes a value the plan refuses (a tier value
#      outside the three, a trust bar below write, zero intake rounds, a
#      budget or tools key on the intake stage)
#   S12 a phase 1c settings key is missing from settings.json, schema.json or
#      the Settings Reference, has another default in the two files, has a
#      default entry where the plan gives none (worktreeRoot, the Keychain
#      service, bootstrap), or takes a value the plan refuses (a relative
#      worktreeRoot, a port step below 3, a port above 65535, a hold or
#      presence key below 1, an allowed host that is not a DNS host name:
#      localhost, an IP literal, a wildcard, an empty label)
#   S13 a phase 1c user-only key is read some other way than through
#      jobs.setting (a direct read of a settings file, or of the cascade), so
#      the user-only rule does not hold for it; or the check that looks for
#      such a read finds nothing because it looks at nothing
#   S13b a bootstrap.* key is read some other way than through the view-B
#      reader, ftiers.bootstrap_settings (through jobs.setting, which skips
#      the project file, or by a direct read of a settings file); or the
#      check finds nothing because it looks at nothing
#   S14 a worker question id field takes intake's NI-<n> ids, or its pattern
#      drifts from the one flow-question.sh mints
#   S15 a phase 1d job field is missing from the job schema, is not
#      nullable, or takes a value the 1d spec refuses: a spec_hash that is
#      not 64 lower-case hex, a commit that is neither 40 nor 64 hex, an
#      effective risk of unknown, a closed object with an extra key
#   S16 a phase 1d settings key (spec.maxRounds, specApproval,
#      resolve.nonTrivial) is missing from settings.json or schema.json, has
#      another default, or takes a value D-09 refuses; or the spec stage's
#      default tools are not D-16's list in either file
#   S17 a phase 1e record field (#358 spec.md interface contracts) is
#      missing, takes a value the spec refuses, or refuses one it allows: the
#      job's gate object (closed) and push_pending (40 or 64 hex), the held
#      push in pending_intent, the outbox's two PR kinds and the effect's
#      head (no new oneOf branch, so pr with sha is still two branches), the
#      result's gate record (closed) and optional head, the lease's
#      revoked_holding_result (the probe record's engine flag is
#      flow-schemas.test.sh's)
#   S18 a phase 1e settings key (gate.commands, gate.timeoutSeconds,
#      protectedPaths) is missing from schema.json or the Settings
#      Reference, has a default where E-03 gives none, takes a value E-03
#      refuses, or the descriptions still call bootstrap the one view-B
#      section
#
#   S19 a phase 1f record shape (#359 design-step F-04, F-13; plan W1-2)
#      takes a value it should refuse, or refuses one it should take: the
#      gate record's categories (a name outside the ten, a hit other than
#      true, false or "unavailable", an extra key) and categories_sha256 (64
#      hex), both optional so a 1e record still validates; the ledger entry
#      (closed; kind review or resolution; a review with a null route or a
#      resolution with a route; a sha256 that is not 64 hex; a round below 0
#      or a cycle below 1; a route with an extra key or security_runs 3),
#      while repeated findings are kept; or the ledger's copied id patterns
#      drift from the directive and outbox schemas'
#   S20 a phase 1f outbox shape (#359 design-step F-11; plan W2-3): a
#      marker kind (pr_review, pr_comment, pr_reply) missing from the
#      outbox's kind enum or the job's pending_intent.kind; the effect's
#      review_id with no oneOf branch of its own (so {review_id} matches
#      none) or taken beside comment_id; directive and marker required (so
#      a 1e item no longer validates), or taking a value other than a
#      string or null
#
# The stdlib validator has no propertyNames, patternProperties, minItems or
# if/then, so three rules of plan 2.2 and 5.3 are not in the schemas and are
# checked by the code that writes the record: the comment id keys of
# revouched_replies, a comment object on every comment-channel event, and the
# intake judge's non-empty criteria (ACCEPT) and questions (NEEDS_INFO).

{ [ -n "${REPO_ROOT:-}" ] && declare -F _flow_assert_fail >/dev/null \
    && source "$REPO_ROOT/plugins/flow/tests/lib/e2e.sh"; } || {
  printf '%s\n' "cannot load tests/lib/e2e.sh; run this file with plugins/flow/tests/run.sh" >&2
  return 1 2>/dev/null; exit 1
}

FS_FIX="$REPO_ROOT/plugins/flow/tests/fixtures/factory/schema"
FS_SCHEMAS="$E2E_PLUGIN_DIR/schemas/v1"
FS_BIN="$E2E_PLUGIN_DIR/bin"

# _fs_stdlib <mode> <arguments> — the plugin's validator with no site
# packages at all (-I -S), so it can only be using the standard library.
# Modes:
#   fixtures <fixture dir> <schema dir>  one line per fixture:
#                                        <file> TAB <valid|invalid> TAB <errors joined by " | ">
#   pairs <schema> <instances.jsonl>     one line per instance: <n> TAB <valid|invalid>
#   load <schema>                        ok, or <exception name>(<keyword>)
_fs_stdlib() {
  python3 -I -S - "$FS_BIN" "$@" <<'PY'
import json, os, sys
sys.path.insert(0, sys.argv[1])
import _flow_factory_schema as fs
mode = sys.argv[2]
SHAPES = {"job": ("factory-job.schema.json", None), "directive": ("factory-directive.schema.json", None),
          "lease": ("factory-directive.schema.json", "lease"), "result": ("factory-directive.schema.json", "result"),
          "pending_event": ("factory-directive.schema.json", "pending_event"),
          "pending_report": ("factory-directive.schema.json", "pending_report"),
          "outbox": ("factory-outbox.schema.json", None)}
if mode == "fixtures":
    fix, schemas = sys.argv[3], sys.argv[4]
    for name in sorted(os.listdir(fix)):
        if not name.endswith(".json"):
            continue
        shape = name.split("-valid-")[0].split("-invalid-")[0]
        sfile, d = SHAPES[shape]
        with open(os.path.join(fix, name), encoding="utf-8") as f:
            inst = json.load(f)
        errs = fs.validate(inst, os.path.join(schemas, sfile), d)
        print("%s\t%s\t%s" % (name, "invalid" if errs else "valid", " | ".join(errs)))
elif mode == "pairs":
    with open(sys.argv[4], encoding="utf-8") as f:
        for n, line in enumerate(f, 1):
            errs = fs.validate(json.loads(line), sys.argv[3])
            print("%d\t%s" % (n, "invalid" if errs else "valid"))
elif mode == "load":
    try:
        fs.load(sys.argv[3])
        print("ok")
    except Exception as e:  # the exception's name is what the scenario checks
        print("%s(%s)" % (type(e).__name__, e))
PY
}

# _fs_reference <mode> <arguments> — the same verdicts from jsonschema's
# Draft202012Validator, the reference implementation. Modes fixtures and pairs
# as above (the fixtures mode prints <file> TAB <valid|invalid>).
_fs_reference() {
  python3 - "$@" <<'PY'
import json, os, sys
sys.path[:] = [p for p in sys.path if p and os.path.isabs(p) and os.path.realpath(p) != os.path.realpath(os.getcwd())]
import jsonschema
mode = sys.argv[1]
SHAPES = {"job": ("factory-job.schema.json", None), "directive": ("factory-directive.schema.json", None),
          "lease": ("factory-directive.schema.json", "lease"), "result": ("factory-directive.schema.json", "result"),
          "pending_event": ("factory-directive.schema.json", "pending_event"),
          "pending_report": ("factory-directive.schema.json", "pending_report"),
          "outbox": ("factory-outbox.schema.json", None)}
def schema_for(path, d):
    with open(path, encoding="utf-8") as f:
        s = json.load(f)
    if d is None:
        return s
    return {"$schema": s["$schema"], "$ref": "#/$defs/" + d, "$defs": s["$defs"]}
if mode == "fixtures":
    fix, schemas = sys.argv[2], sys.argv[3]
    for name in sorted(os.listdir(fix)):
        if not name.endswith(".json"):
            continue
        shape = name.split("-valid-")[0].split("-invalid-")[0]
        sfile, d = SHAPES[shape]
        with open(os.path.join(fix, name), encoding="utf-8") as f:
            inst = json.load(f)
        ok = jsonschema.Draft202012Validator(schema_for(os.path.join(schemas, sfile), d)).is_valid(inst)
        print("%s\t%s" % (name, "valid" if ok else "invalid"))
elif mode == "pairs":
    v = jsonschema.Draft202012Validator(schema_for(sys.argv[2], None))
    with open(sys.argv[3], encoding="utf-8") as f:
        for n, line in enumerate(f, 1):
            print("%d\t%s" % (n, "valid" if v.is_valid(json.loads(line)) else "invalid"))
PY
}

FS_HAVE_JSONSCHEMA=0
python3 -c 'import jsonschema' >/dev/null 2>&1 && FS_HAVE_JSONSCHEMA=1

# _fs_agree <shape> — every fixture of one shape: its name, the stdlib
# validator and jsonschema give the same verdict, and an invalid fixture's
# only stdlib error is at the path expected-errors.txt names for it.
_fs_agree() {
  local shape="$1" file want got_std got_ref errs path n_valid=0 n_invalid=0
  e2e_new "fs-agree-$shape"
  e2e_describe "every $shape fixture through the stdlib validator and jsonschema; the verdicts match the fixture names, and each invalid fixture's one error is at its hand-written path"
  cd "$E2E_DIR" || return 1
  local std
  std=$(_fs_stdlib fixtures "$FS_FIX" "$FS_SCHEMAS" 2>&1); local std_rc=$?
  local ref="" ref_rc=0
  if [ "$FS_HAVE_JSONSCHEMA" = 1 ]; then
    ref=$(_fs_reference fixtures "$FS_FIX" "$FS_SCHEMAS" 2>&1); ref_rc=$?
    e2e_expect_equal 0 "$ref_rc" "jsonschema run exit status"
  else
    printf 'jsonschema: not installed for python3; only the stdlib column is checked\n' >> "$E2E_ARTIFACT"
  fi
  e2e_expect_equal 0 "$std_rc" "stdlib validator exit status"
  [ "$std_rc" = 0 ] || printf 'stdlib output:\n%s\n' "$std" >> "$E2E_ARTIFACT"
  [ "$ref_rc" = 0 ] || printf 'jsonschema output:\n%s\n' "$ref" >> "$E2E_ARTIFACT"
  for file in $(cd "$FS_FIX" && LC_ALL=C ls -- "$shape"-valid-*.json "$shape"-invalid-*.json 2>/dev/null); do
    case "$file" in *-valid-*) want=valid; n_valid=$((n_valid + 1)) ;; *) want=invalid; n_invalid=$((n_invalid + 1)) ;; esac
    got_std=$(printf '%s\n' "$std" | awk -F'\t' -v f="$file" '$1 == f { print $2 }')
    errs=$(printf '%s\n' "$std" | awk -F'\t' -v f="$file" '$1 == f { print $3 }')
    got_ref=$(printf '%s\n' "$ref" | awk -F'\t' -v f="$file" '$1 == f { print $2 }')
    [ "$FS_HAVE_JSONSCHEMA" = 1 ] || got_ref=skipped
    printf '%s: stdlib=%s jsonschema=%s\n' "$file" "${got_std:-none}" "${got_ref:-none}" >> "$E2E_ARTIFACT"
    [ -n "$errs" ] && printf '  errors: %s\n' "$errs" >> "$E2E_ARTIFACT"
    e2e_expect_equal "$want" "$got_std" "stdlib verdict on $file"
    [ "$FS_HAVE_JSONSCHEMA" = 1 ] && e2e_expect_equal "$want" "$got_ref" "jsonschema verdict on $file"
    if [ "$want" = invalid ]; then
      path=$(awk -v f="$file" '$1 == f { print $2 }' "$FS_FIX/expected-errors.txt")
      e2e_expect_equal "1" "$(printf '%s' "$errs" | awk -F' [|] ' '{ print NF }')" "number of stdlib errors on $file"
      e2e_expect_equal "$path" "${errs%%: *}" "path of the stdlib error on $file"
    fi
  done
  e2e_expect_equal "yes" "$([ "$n_valid" -ge 2 ] && [ "$n_invalid" -ge 3 ] && echo yes || echo no)" \
    "$shape has at least 2 valid and 3 invalid fixtures ($n_valid, $n_invalid)"
  cd "$REPO_ROOT" || return 1
}

_flow_test_begin "factory schema: every fixture name has a shape and a polarity, and every invalid one an expected error path (S7)"
e2e_new fs-fixture-names
e2e_describe "the fixture folder holds only <shape>-valid-*.json and <shape>-invalid-*.json, and expected-errors.txt names exactly the invalid ones"
FS_BAD=""; FS_INVALID=""
for f in $(cd "$FS_FIX" && LC_ALL=C ls); do
  case "$f" in
    expected-errors.txt) ;;
    job-valid-*.json|directive-valid-*.json|lease-valid-*.json|result-valid-*.json|pending_event-valid-*.json|pending_report-valid-*.json|outbox-valid-*.json) ;;
    job-invalid-*.json|directive-invalid-*.json|lease-invalid-*.json|result-invalid-*.json|pending_event-invalid-*.json|pending_report-invalid-*.json|outbox-invalid-*.json)
      FS_INVALID="$FS_INVALID$f"$'\n' ;;
    *) FS_BAD="$FS_BAD $f" ;;
  esac
done
printf 'files with no shape or polarity:%s\n' "${FS_BAD:- none}" >> "$E2E_ARTIFACT"
e2e_expect_equal "" "$FS_BAD" "files with no shape or polarity"
e2e_expect_equal "$(printf '%s' "$FS_INVALID")" "$(grep -v '^#' "$FS_FIX/expected-errors.txt" | awk '{ print $1 }' | LC_ALL=C sort)" \
  "the invalid fixtures and the files expected-errors.txt names"

# Without jsonschema the stdlib verdicts are still checked against the
# fixture names and the expected error paths; only the reference column and
# the keyword scenario need it.
for FS_SHAPE in job directive lease result pending_event pending_report outbox; do
  _flow_test_begin "factory schema: $FS_SHAPE fixtures, stdlib validator against jsonschema (S1, S2, S4, S5, S7)"
  _fs_agree "$FS_SHAPE"
done

if [ "$FS_HAVE_JSONSCHEMA" = 1 ]; then
  _flow_test_begin "factory schema: every supported keyword agrees with jsonschema on edge values (S1, S2, S5, S6, S9)"
  e2e_new fs-keywords
  e2e_describe "a scratch schema that uses each supported keyword once, and instances on each keyword's edge; the stdlib verdict equals jsonschema's on every one"
  cat > "$E2E_DIR/keywords.schema.json" <<'JSON'
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "type": "object",
  "additionalProperties": false,
  "properties": {
    "i": { "type": "integer", "minimum": 0, "maximum": 2 },
    "n": { "type": "number" },
    "b": { "type": "boolean" },
    "e": { "enum": [1, "a", null, true] },
    "c": { "const": 0 },
    "s": { "type": ["string", "null"], "minLength": 2, "pattern": "x" },
    "nb": { "type": ["number", "null"], "minimum": 0.01 },
    "arr": { "type": "array", "items": { "$ref": "#/$defs/pos" } },
    "one": { "oneOf": [{ "type": "integer" }, { "type": "number", "minimum": 10 }] },
    "any": { "anyOf": [{ "type": "string" }, { "type": "integer", "minimum": 5 }] },
    "ref": { "$ref": "#/$defs/pos", "maximum": 9 },
    "map": { "type": "object", "additionalProperties": { "type": "boolean" } },
    "o": { "type": "object", "required": ["k"], "additionalProperties": false, "properties": { "k": { "type": "string" } } },
    "format": { "type": "string" }
  },
  "$defs": { "pos": { "type": "integer", "minimum": 1 } }
}
JSON
  cat > "$E2E_DIR/instances.jsonl" <<'JSONL'
{"i": 1}
{"i": 1.0}
{"i": true}
{"i": 3}
{"i": -1}
{"i": "1"}
{"n": true}
{"n": 1}
{"n": 0.5}
{"b": 1}
{"b": false}
{"e": 1}
{"e": true}
{"e": 1.0}
{"e": null}
{"e": "b"}
{"e": false}
{"c": 0}
{"c": 0.0}
{"c": false}
{"s": null}
{"s": "xy"}
{"s": "ax"}
{"s": "x"}
{"s": "ab"}
{"s": 3}
{"nb": null}
{"nb": 0}
{"nb": 0.01}
{"arr": [1, 2]}
{"arr": [1, 0]}
{"arr": [1, true]}
{"arr": "x"}
{"one": 3}
{"one": 12.5}
{"one": 12}
{"one": "q"}
{"any": "q"}
{"any": 6}
{"any": 2}
{"ref": 5}
{"ref": 10}
{"ref": 0}
{"map": {"a": true}}
{"map": {"a": 1}}
{"map": {}}
{"o": {"k": "v"}}
{"o": {}}
{"o": {"k": "v", "z": 1}}
{"format": "x"}
{"zz": 1}
[]
"str"
null
JSONL
  cd "$E2E_DIR" || exit 1
  FS_STD=$(_fs_stdlib pairs "$E2E_DIR/keywords.schema.json" "$E2E_DIR/instances.jsonl" 2>&1); FS_STD_RC=$?
  FS_REF=$(_fs_reference pairs "$E2E_DIR/keywords.schema.json" "$E2E_DIR/instances.jsonl" 2>&1); FS_REF_RC=$?
  cd "$REPO_ROOT" || exit 1
  e2e_expect_equal 0 "$FS_STD_RC" "stdlib validator exit status"
  e2e_expect_equal 0 "$FS_REF_RC" "jsonschema run exit status"
  FS_N=0
  while IFS= read -r FS_LINE; do
    FS_N=$((FS_N + 1))
    FS_S=$(printf '%s\n' "$FS_STD" | awk -F'\t' -v n="$FS_N" '$1 == n { print $2 }')
    FS_R=$(printf '%s\n' "$FS_REF" | awk -F'\t' -v n="$FS_N" '$1 == n { print $2 }')
    printf '%s: stdlib=%s jsonschema=%s\n' "$FS_LINE" "${FS_S:-none}" "${FS_R:-none}" >> "$E2E_ARTIFACT"
    e2e_expect_equal "$FS_R" "$FS_S" "stdlib verdict on $FS_LINE (jsonschema's)"
  done < "$E2E_DIR/instances.jsonl"
  [ "$FS_STD_RC" = 0 ] || printf 'stdlib output:\n%s\n' "$FS_STD" >> "$E2E_ARTIFACT"
  # The reference's verdicts on the edges S6 names, so a jsonschema that
  # changed its rules shows here and not as a silent agreement.
  for FS_EDGE in '{"i": 1.0}=valid' '{"i": true}=invalid' '{"e": true}=valid' '{"e": 1.0}=valid' '{"c": false}=invalid' \
                 '{"nb": null}=valid' '{"s": "ax"}=valid' '{"ref": 10}=invalid' '{"one": 12}=invalid' '{"format": "x"}=valid'; do
    FS_N=$(grep -nxF -- "${FS_EDGE%=*}" "$E2E_DIR/instances.jsonl" | cut -d: -f1)
    e2e_expect_equal "${FS_EDGE##*=}" "$(printf '%s\n' "$FS_REF" | awk -F'\t' -v n="$FS_N" '$1 == n { print $2 }')" \
      "jsonschema verdict on ${FS_EDGE%=*}"
  done
else
  _flow_test_begin "factory schema: every supported keyword agrees with jsonschema on edge values (S1, S2, S5, S6, S9)"
  _flow_assert_pass "SKIP: python3 has no jsonschema; CI installs it from plugins/flow/requirements.txt"
fi

_flow_test_begin "factory schema: a keyword the validator does not implement is refused at load (S3)"
e2e_new fs-unsupported
e2e_describe "a scratch schema with uniqueItems inside a \$defs entry nothing references; load refuses it as SchemaUnsupported(uniqueItems)"
cat > "$E2E_DIR/unsupported.schema.json" <<'JSON'
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "type": "object",
  "properties": { "a": { "type": "string" } },
  "$defs": { "unused": { "type": "object", "properties": { "tags": { "type": "array", "uniqueItems": true } } } }
}
JSON
cd "$E2E_DIR" || exit 1
FS_OUT=$(_fs_stdlib load "$E2E_DIR/unsupported.schema.json" 2>&1)
cd "$REPO_ROOT" || exit 1
printf 'load: %s\n' "$FS_OUT" >> "$E2E_ARTIFACT"
e2e_expect_equal "SchemaUnsupported(uniqueItems)" "$FS_OUT" "load result"

_flow_test_begin "factory schema: the shipped schemas load under the validator's keyword subset (S3)"
e2e_new fs-shipped-load
e2e_describe "the job, directive, outbox item and ledger schemas use only keywords the stdlib validator implements"
cd "$E2E_DIR" || exit 1
for FS_S in factory-job.schema.json factory-directive.schema.json factory-outbox.schema.json factory-ledger.schema.json; do
  FS_OUT=$(_fs_stdlib load "$FS_SCHEMAS/$FS_S" 2>&1)
  printf '%s: %s\n' "$FS_S" "$FS_OUT" >> "$E2E_ARTIFACT"
  e2e_expect_equal "ok" "$FS_OUT" "load of $FS_S"
done
cd "$REPO_ROOT" || exit 1

_flow_test_begin "factory schema: the state and stage lists match the state table and the directive id (S8)"
e2e_new fs-enums
e2e_describe "job.state lists the keys of states in the design's transitions.json, and the stage lists name the stages of the directive id pattern"
FS_TABLE_STATES=$(jq -r '.states | keys[]' "$REPO_ROOT/docs/flow-factory/transitions.json" | LC_ALL=C sort | tr '\n' ' ')
FS_JOB="$FS_SCHEMAS/factory-job.schema.json"
FS_DIR_SCHEMA="$FS_SCHEMAS/factory-directive.schema.json"
FS_SCHEMA_STATES=$(jq -r '."$defs".state.enum[]' "$FS_JOB" | LC_ALL=C sort | tr '\n' ' ')
FS_NULL_STATES=$(jq -r '."$defs".state_or_null.enum[] | select(. != null)' "$FS_JOB" | LC_ALL=C sort | tr '\n' ' ')
FS_ID_STAGES=$(jq -r '."$defs".directive_id.pattern' "$FS_DIR_SCHEMA" | sed 's/.*-(\(.*\))-.*/\1/' | tr '|' '\n' | LC_ALL=C sort | tr '\n' ' ')
FS_STAGES=$(jq -r '."$defs".stage.enum[]' "$FS_JOB" | LC_ALL=C sort | tr '\n' ' ')
FS_DSTAGES=$(jq -r '.properties.stage.enum[]' "$FS_DIR_SCHEMA" | LC_ALL=C sort | tr '\n' ' ')
{
  printf 'table states: %s\n' "$FS_TABLE_STATES"
  printf 'directive id stages: %s\n' "$FS_ID_STAGES"
} >> "$E2E_ARTIFACT"
e2e_expect_equal "$FS_TABLE_STATES" "$FS_SCHEMA_STATES" "job state enum"
e2e_expect_equal "$FS_TABLE_STATES" "$FS_NULL_STATES" "resume_state enum"
e2e_expect_equal "null" "$(jq -c '[."$defs".state_or_null.enum[] | select(. == null)] | .[0]' "$FS_JOB")" "resume_state allows null"
e2e_expect_equal "$FS_ID_STAGES" "$FS_STAGES" "job stage enum"
e2e_expect_equal "$FS_ID_STAGES" "$FS_DSTAGES" "directive stage enum"
e2e_expect_equal "$(jq -r '.properties.directive.pattern' "$FS_JOB")" "$(jq -r '."$defs".directive_id.pattern' "$FS_DIR_SCHEMA")" \
  "the job's directive pattern is the directive schema's"

_flow_test_begin "factory schema: the shapes the job, directive and outbox schemas share are equal (S10, S14)"
e2e_new fs-shared-shapes
e2e_describe "the job's held event uses the stored event's event, channel, caller and facts; the job's pending intent uses the outbox item's kinds and job intent id; every tier key list is the settings schema's tiers keys; the outbox item's state list is the job's; the job's intake object has the judge's risk, surfaces and scope; the stored event's channel takes engine; the directive's not_started_reason list is the 1c spec's; the worker question id pattern of both schemas is the one flow-question.sh mints (S14)"
FS_JOB="$FS_SCHEMAS/factory-job.schema.json"
FS_DIR_SCHEMA="$FS_SCHEMAS/factory-directive.schema.json"
FS_OUT_SCHEMA="$FS_SCHEMAS/factory-outbox.schema.json"
FS_TIER_KEYS=$(jq -c '.properties.tiers.properties | keys | sort' "$E2E_PLUGIN_DIR/schema.json")
printf 'settings schema tier keys: %s\n' "$FS_TIER_KEYS" >> "$E2E_ARTIFACT"
# Source: plan 2.5 adds issueUpdate beside the six keys the settings schema had at 3ae1d7e0.
e2e_expect_equal '["issueAssign","issueCreate","issueUpdate","merge","prCreate","push","release"]' "$FS_TIER_KEYS" "the settings schema's tier keys"
e2e_expect_equal "$FS_TIER_KEYS" "$(jq -c '."$defs".tier_key.enum | sort' "$FS_JOB")" "job tier keys"
e2e_expect_equal '{"$ref":"#/$defs/tier_key"}' "$(jq -c '.properties.pending_keys.items' "$FS_JOB")" "job pending_keys items"
e2e_expect_equal '{"$ref":"#/$defs/tier_key"}' "$(jq -c '.properties.pending_intent.properties.key.items' "$FS_JOB")" "job pending_intent.key items"
e2e_expect_equal "$FS_TIER_KEYS" "$(jq -c '."$defs".tier_key.enum | sort' "$FS_OUT_SCHEMA")" "outbox key items"
# Source: plan 2.2 outbox kinds, design-step E-15, which adds pr_create and
# pr_edit (spec.md "Outbox kinds"), and #359 design-step F-11, which adds
# pr_review, pr_comment and pr_reply.
e2e_expect_equal '["comment","label_add","label_remove","assign_label","pr_close","pr_create","pr_edit","pr_review","pr_comment","pr_reply"]' "$(jq -c '.properties.kind.enum' "$FS_OUT_SCHEMA")" "outbox kinds"
# Source: design-step E-16: a held push is not an outbox item, so the job's
# pending intent kinds are the outbox kinds plus push.
e2e_expect_equal "$(jq -c '.properties.kind.enum + ["push"] | sort' "$FS_OUT_SCHEMA")" "$(jq -c '.properties.pending_intent.properties.kind.enum | sort' "$FS_JOB")" \
  "job pending_intent.kind is the outbox item's kind plus push"
# Source: plan 2.2, the intent id pattern issue-N-j<seq>-<row>-<k>.
e2e_expect_equal '^issue-[0-9]+-j[0-9]+-[0-9a-z]+-[0-9]+$' "$(jq -r '."$defs".job_intent_id.pattern' "$FS_OUT_SCHEMA")" "the outbox job intent id pattern"
e2e_expect_equal "$(jq -r '."$defs".job_intent_id.pattern' "$FS_OUT_SCHEMA")" "$(jq -r '."$defs".intent_id.pattern' "$FS_JOB")" \
  "the job's intent id pattern is the outbox item's job intent id"
e2e_expect_equal "$(jq -r '."$defs".intent_id.pattern' "$FS_JOB")" "$(jq -r '.properties.confirmed_intent.pattern' "$FS_JOB")" \
  "job confirmed_intent uses the intent id pattern"
e2e_expect_equal '{"$ref":"#/$defs/intent_id"}' "$(jq -c '.properties.pending_intent.properties.id' "$FS_JOB")" "job pending_intent.id"
e2e_expect_equal "$(jq -c '."$defs".state.enum' "$FS_JOB")" "$(jq -c '[.properties.state_at_write.enum[] | select(. != null)]' "$FS_OUT_SCHEMA")" \
  "outbox state_at_write lists the job states"
for FS_PART in event channel caller facts; do
  e2e_expect_equal "$(jq -c --arg k "$FS_PART" '."$defs".pending_event.properties[$k]' "$FS_DIR_SCHEMA")" \
    "$(jq -c --arg k "$FS_PART" '.properties.held_result.properties[$k]' "$FS_JOB")" "job held_result.$FS_PART is the stored event's"
done
# Source: 1b plan 2.2, the widened channel pattern, and 1c spec "Record
# shapes", which adds engine for question_stored.
e2e_expect_equal '^(terminal|launcher|engine|session:.+|comment:[0-9]+)$' "$(jq -r '."$defs".pending_event.properties.channel.pattern' "$FS_DIR_SCHEMA")" "the stored event's channel pattern"
# Source: 1c spec "Record shapes" (the directive's not_started_reason list);
# impl-notes "Lead decisions after waves 5-7" (B8 temp folder) adds
# worker_tmp_refused. design-step D-23 adds prompt_unfilled. #358 design-step
# E-08 and E-17 add gate_settings_unreadable.
e2e_expect_equal '["fetch_failed","gate_settings_unreadable","kind_not_built","probes_stale","prompt_missing","prompt_unfilled","sandbox_unavailable","sandbox_unchecked","stage_budget_exhausted","worker_config_loading","worker_mcp_unchecked","worker_signing_unavailable","worker_tmp_refused","worker_token_missing","worker_token_unchecked",null]' \
  "$(jq -c '.properties.not_started_reason.enum | (map(select(. != null)) | sort) + [null]' "$FS_DIR_SCHEMA")" "the directive's not_started_reason list"
# Source: #358 spec.md, the result-in-hand rule: the lease's
# revoked_holding_result names a job state, so its list is the job schema's
# state list (compared as state_at_write is, above).
e2e_expect_equal "$(jq -c '."$defs".state.enum' "$FS_JOB")" "$(jq -c '."$defs".lease.properties.revoked_holding_result.enum' "$FS_DIR_SCHEMA")" \
  "the lease's revoked_holding_result lists the job states"
# S14. Source: bin/flow-question.sh ID_RE, the ids the clone's store mints.
FS_QID_RE=$(sed -n 's/^ID_RE = re.compile(r"\(.*\)")$/\1/p' "$FS_BIN/flow-question.sh")
printf 'flow-question.sh id pattern: %s\n' "$FS_QID_RE" >> "$E2E_ARTIFACT"
e2e_expect_equal '^q-[0-9]{8}T[0-9]{6}Z-[0-9a-f]{6}$' "$FS_QID_RE" "flow-question.sh's id pattern"
e2e_expect_equal "$FS_QID_RE" "$(jq -r '."$defs".worker_question_id.pattern' "$FS_JOB")" "the job's worker question id pattern"
e2e_expect_equal "$FS_QID_RE" "$(jq -r '."$defs".worker_question_id.pattern' "$FS_DIR_SCHEMA")" "the directive's worker question id pattern"
e2e_expect_equal '{"$ref":"#/$defs/worker_question_id"}' "$(jq -c '.properties.blocked_questions.items' "$FS_JOB")" "job blocked_questions items"
e2e_expect_equal '{"$ref":"#/$defs/worker_question_id"}' "$(jq -c '.properties.questions_at_start.items' "$FS_DIR_SCHEMA")" "directive questions_at_start items"
e2e_expect_equal "$(jq -c '."$defs".judge.properties | {risk, surfaces, scope}' "$FS_DIR_SCHEMA")" "$(jq -c '.properties.intake.properties' "$FS_JOB")" \
  "job intake holds the judge's risk, surfaces and scope"

if [ "$FS_HAVE_JSONSCHEMA" = 1 ]; then
  _flow_test_begin "factory schema: the phase 1b settings keys, their defaults and the values schema.json refuses (S11)"
  e2e_new fs-settings-1b
  e2e_describe "settings.json validates against schema.json; tiers.issueUpdate, flow.factory.labels, trustedPermission, trustedBots, intake.maxRounds and worker.stages.intake.timeoutSeconds have plan 2.5's defaults and judges.intakeModel none; schema.json refuses issueUpdate ask, trustedPermission triage or read, intake.maxRounds 0, a budget or tools key on the intake stage, an empty label and an unknown labels key"
  cat > "$E2E_DIR/settings-check.py" <<'PY'
import copy, json, sys
sys.path[:] = [p for p in sys.path if p not in ("", ".")]
import jsonschema
P = sys.argv[1]
schema = json.load(open(P + "/schema.json"))
settings = json.load(open(P + "/settings.json"))
V = jsonschema.Draft7Validator(schema)
def check(label, doc):
    print("%s %s" % (label, "invalid" if list(V.iter_errors(doc)) else "valid"))
check("shipped", settings)
f = settings["flow"]["factory"]
print("issueUpdate", settings["tiers"].get("issueUpdate"))
print("labels", json.dumps(f.get("labels"), sort_keys=True))
print("trustedPermission", f.get("trustedPermission"))
print("trustedBots", json.dumps(f.get("trustedBots")))
print("intake", json.dumps(f.get("intake"), sort_keys=True))
print("intake stage", json.dumps(f["worker"]["stages"].get("intake"), sort_keys=True))
print("judges", json.dumps(f.get("judges")))
def tiers(d):
    return d["tiers"]
def fac(d):
    return d["flow"]["factory"]
for label, edit in (
        ("issueUpdate ask", lambda d: tiers(d).update(issueUpdate="ask")),
        ("issueUpdate confirm", lambda d: tiers(d).update(issueUpdate="confirm")),
        ("trustedPermission triage", lambda d: fac(d).update(trustedPermission="triage")),
        ("trustedPermission read", lambda d: fac(d).update(trustedPermission="read")),
        ("trustedPermission maintain", lambda d: fac(d).update(trustedPermission="maintain")),
        ("trustedPermission admin", lambda d: fac(d).update(trustedPermission="admin")),
        ("trustedBots one", lambda d: fac(d).update(trustedBots=["release-app[bot]"])),
        ("trustedBots empty name", lambda d: fac(d).update(trustedBots=[""])),
        ("maxRounds 0", lambda d: fac(d)["intake"].update(maxRounds=0)),
        ("maxRounds 1", lambda d: fac(d)["intake"].update(maxRounds=1)),
        ("intake unknown key", lambda d: fac(d)["intake"].update(maxQuestions=2)),
        ("stage intake budget", lambda d: fac(d)["worker"]["stages"]["intake"].update(maxBudgetUsd=1)),
        ("stage intake tools", lambda d: fac(d)["worker"]["stages"]["intake"].update(allowedTools=["Read"])),
        ("stage intake timeout 0", lambda d: fac(d)["worker"]["stages"]["intake"].update(timeoutSeconds=0)),
        ("stage intake timeout 600", lambda d: fac(d)["worker"]["stages"]["intake"].update(timeoutSeconds=600)),
        ("intakeModel full id", lambda d: fac(d).update(judges={"intakeModel": "claude-sonnet-4-6"})),
        ("intakeModel empty", lambda d: fac(d).update(judges={"intakeModel": ""})),
        ("judges unknown key", lambda d: fac(d).update(judges={"specModel": "haiku"})),
        ("label empty", lambda d: fac(d)["labels"].update(ready="")),
        ("labels unknown key", lambda d: fac(d)["labels"].update(blocked="flow:blocked"))):
    d = copy.deepcopy(settings)
    try:
        edit(d)
    except (KeyError, AttributeError) as e:
        print("%s no-key %s" % (label, e))
        continue
    check(label, d)
PY
  cd "$E2E_DIR" || exit 1
  FS_SET_OUT=$(python3 "$E2E_DIR/settings-check.py" "$E2E_PLUGIN_DIR" 2>&1)
  FS_SET_RC=$?
  cd "$REPO_ROOT" || exit 1
  printf '%s\n' "$FS_SET_OUT" >> "$E2E_ARTIFACT"
  e2e_expect_equal 0 "$FS_SET_RC" "settings check exit status"
  # Source of every expected line: plan 2.5 (types and defaults) and B1 step 4
  # (the intake stage holds timeoutSeconds only, and intakeModel has no default).
  for FS_LINE in "shipped valid" "issueUpdate journal" \
      'labels {"inProgress": "flow:in-progress", "needsHuman": "flow:needs-human", "needsInfo": "flow:needs-info", "priorityHigh": "flow:priority-high", "ready": "flow:ready", "specReview": "flow:spec-review"}' \
      "trustedPermission write" "trustedBots []" 'intake {"maxRounds": 3}' 'intake stage {"timeoutSeconds": 1800}' "judges null" \
      "issueUpdate ask invalid" "issueUpdate confirm valid" "trustedPermission triage invalid" "trustedPermission read invalid" \
      "trustedPermission maintain valid" "trustedPermission admin valid" "trustedBots one valid" "trustedBots empty name invalid" \
      "maxRounds 0 invalid" "maxRounds 1 valid" "intake unknown key invalid" "stage intake budget invalid" "stage intake tools invalid" \
      "stage intake timeout 0 invalid" "stage intake timeout 600 valid" "intakeModel full id valid" "intakeModel empty invalid" \
      "judges unknown key invalid" "label empty invalid" "labels unknown key invalid"; do
    if printf '%s\n' "$FS_SET_OUT" | grep -xF -- "$FS_LINE" >/dev/null; then
      _e2e_result pass "settings line: $FS_LINE"
    else
      _e2e_result fail "settings line: $FS_LINE"
    fi
  done
else
  _flow_test_begin "factory schema: the phase 1b settings keys, their defaults and the values schema.json refuses (S11)"
  _flow_assert_pass "SKIP: python3 has no jsonschema; CI installs it from plugins/flow/requirements.txt"
fi

if [ "$FS_HAVE_JSONSCHEMA" = 1 ]; then
  _flow_test_begin "factory schema: the phase 1c settings keys, their defaults, the Settings Reference and the values schema.json refuses (S12)"
  e2e_new fs-settings-1c
  e2e_describe "settings.json validates against schema.json; every flow.factory key with a default in schema.json has the same value in settings.json and the other way round; the Settings Reference names every flow.factory key schema.json lists; ports, the presence and hold keys and worker.allowedHosts have the 1c spec's defaults; worktreeRoot, worker.ghTokenKeychainService and bootstrap have no default entry; schema.json refuses a relative worktreeRoot, a port step below 3, a port base outside 1024-65535, a hold or presence key below 1, worker.ghTokenEnv, and an allowed host that is localhost, an IP literal, a wildcard or has an empty label; the factory description names bootstrap among the view-B exceptions"
  cat > "$E2E_DIR/settings-1c.py" <<'PY'
import copy, json, sys
sys.path[:] = [p for p in sys.path if p not in ("", ".")]
import jsonschema
P = sys.argv[1]
schema = json.load(open(P + "/schema.json"))
settings = json.load(open(P + "/settings.json"))
ref = open(P + "/references/gate-configuration.md").read()
V = jsonschema.Draft7Validator(schema)
def check(label, doc):
    print("%s %s" % (label, "invalid" if list(V.iter_errors(doc)) else "valid"))
check("shipped", settings)
fs = schema["properties"]["flow"]["properties"]["factory"]
f = settings["flow"]["factory"]
# Every key schema.json lists under flow.factory, as a dotted path, with its
# schema node; the per-stage keys are one row each in the reference, with
# <stage> for the stage name.
def keys(prefix, node):
    props = node.get("properties")
    if isinstance(props, dict) and props:
        for k, sub in props.items():
            if prefix.endswith(".worker") and k == "stages":
                for leaf in sorted(set(x for st in sub["properties"].values() for x in st.get("properties", {}))):
                    yield prefix + ".stages.<stage>." + leaf, None
                continue
            yield from keys(prefix + "." + k, sub)
    else:
        yield prefix, node
def setting_at(path):
    node = settings
    for part in path.split(".")[0:]:
        if not isinstance(node, dict) or part not in node:
            return "<absent>"
        node = node[part]
    return node
mismatch, missing = [], []
for path, node in keys("flow.factory", fs):
    if "`" + path + "`" not in ref:
        missing.append(path)
    if node is None:
        continue
    have = setting_at(path)
    if "default" in node and have != node["default"]:
        mismatch.append("%s schema=%s settings=%s" % (path, json.dumps(node["default"]), json.dumps(have)))
    if "default" not in node and have != "<absent>":
        mismatch.append("%s schema=none settings=%s" % (path, json.dumps(have)))
print("default mismatch: " + ("; ".join(mismatch) or "none"))
print("reference missing: " + (",".join(missing) or "none"))
print("ports", json.dumps(f.get("ports"), sort_keys=True))
print("presence hold", f.get("presenceTimeoutSeconds"), f.get("askHoldSeconds"), f.get("askHoldPolls"))
print("allowedHosts", json.dumps(f["worker"].get("allowedHosts")))
print("no default entry", " ".join(k for k in ("worktreeRoot", "bootstrap") if k not in f),
      " ".join(k for k in ("ghTokenKeychainService", "ghTokenEnv") if k not in f["worker"]))
print("factory description names bootstrap", "bootstrap" in fs["description"])
print("bootstrap description names the base ref", "base ref" in fs["properties"].get("bootstrap", {}).get("description", ""))
def fac(d):
    return d["flow"]["factory"]
def ports(d):
    return fac(d).setdefault("ports", {})
def worker(d):
    return fac(d)["worker"]
def boot(d):
    return fac(d).setdefault("bootstrap", {})
for label, edit in (
        ("worktreeRoot number", lambda d: fac(d).update(worktreeRoot=5)),
        ("worktreeRoot relative", lambda d: fac(d).update(worktreeRoot="state/flow-factory")),
        ("worktreeRoot tilde", lambda d: fac(d).update(worktreeRoot="~/state")),
        ("worktreeRoot absolute", lambda d: fac(d).update(worktreeRoot="/Users/someone/state")),
        ("ports.step 2", lambda d: ports(d).update(step=2)),
        ("ports.step 3", lambda d: ports(d).update(step=3)),
        ("ports.base 1023", lambda d: ports(d).update(base=1023)),
        ("ports.base 1024", lambda d: ports(d).update(base=1024)),
        ("ports.base 65535", lambda d: ports(d).update(base=65535)),
        ("ports.base 65536", lambda d: ports(d).update(base=65536)),
        ("ports unknown key", lambda d: ports(d).update(count=3)),
        ("presenceTimeoutSeconds 0", lambda d: fac(d).update(presenceTimeoutSeconds=0)),
        ("presenceTimeoutSeconds 1", lambda d: fac(d).update(presenceTimeoutSeconds=1)),
        ("askHoldSeconds 0", lambda d: fac(d).update(askHoldSeconds=0)),
        ("askHoldPolls 0", lambda d: fac(d).update(askHoldPolls=0)),
        ("askHoldPolls 1", lambda d: fac(d).update(askHoldPolls=1)),
        ("concurrency 4", lambda d: fac(d).update(concurrency=4)),
        ("concurrency 5", lambda d: fac(d).update(concurrency=5)),
        ("ghTokenKeychainService set", lambda d: worker(d).update(ghTokenKeychainService="flow-factory-readonly")),
        ("ghTokenKeychainService empty", lambda d: worker(d).update(ghTokenKeychainService="")),
        ("ghTokenEnv", lambda d: worker(d).update(ghTokenEnv="FLOW_RO_TOKEN")),
        ("allowedHosts string", lambda d: worker(d).update(allowedHosts="x")),
        ("allowedHosts localhost", lambda d: worker(d).update(allowedHosts=["localhost"])),
        ("allowedHosts ipv4", lambda d: worker(d).update(allowedHosts=["127.0.0.1"])),
        ("allowedHosts ipv6", lambda d: worker(d).update(allowedHosts=["::1"])),
        ("allowedHosts star", lambda d: worker(d).update(allowedHosts=["*"])),
        ("allowedHosts star.com", lambda d: worker(d).update(allowedHosts=["*.com"])),
        ("allowedHosts star.npmjs.org", lambda d: worker(d).update(allowedHosts=["*.npmjs.org"])),
        ("allowedHosts empty label", lambda d: worker(d).update(allowedHosts=["a..b"])),
        ("allowedHosts trailing dot", lambda d: worker(d).update(allowedHosts=["npmjs.org."])),
        ("allowedHosts leading hyphen", lambda d: worker(d).update(allowedHosts=["-a.example.com"])),
        ("allowedHosts digit tld", lambda d: worker(d).update(allowedHosts=["example.1com"])),
        ("allowedHosts with port", lambda d: worker(d).update(allowedHosts=["registry.npmjs.org:443"])),
        ("allowedHosts registry", lambda d: worker(d).update(allowedHosts=["registry.npmjs.org"])),
        ("allowedHosts two", lambda d: worker(d).update(allowedHosts=["pypi.org", "files.pythonhosted.org"])),
        ("allowedHosts punycode", lambda d: worker(d).update(allowedHosts=["xn--bcher-kva.example"])),
        ("bootstrap all three", lambda d: boot(d).update(commands=["npm ci"], copy=[".env"], rerunOn=["package-lock.json"])),
        ("bootstrap commands string", lambda d: boot(d).update(commands="npm ci")),
        ("bootstrap empty command", lambda d: boot(d).update(commands=[""])),
        ("bootstrap unknown key", lambda d: boot(d).update(timeoutSeconds=600))):
    d = copy.deepcopy(settings)
    edit(d)
    check(label, d)
PY
  cd "$E2E_DIR" || exit 1
  FS_SET_OUT=$(python3 "$E2E_DIR/settings-1c.py" "$E2E_PLUGIN_DIR" 2>&1)
  FS_SET_RC=$?
  cd "$REPO_ROOT" || exit 1
  printf '%s\n' "$FS_SET_OUT" >> "$E2E_ARTIFACT"
  e2e_expect_equal 0 "$FS_SET_RC" "settings check exit status"
  # Source of every expected line: 1c spec "Settings keys" (keys, types,
  # defaults, the host pattern without the wildcard prefix, which waits on
  # plan B5 step 1) and design step "Invariants" (port step at least 3, ports
  # at most 65535, hold and presence keys at least 1, concurrency at most 4,
  # design settings_keys L15) and "Does not add" (no ghTokenEnv, no bootstrap
  # timeout key, no worktreeRoot default). The port base's lower bound 1024
  # is plan B2's Inferred value.
  for FS_LINE in "shipped valid" "default mismatch: none" "reference missing: none" \
      'ports {"base": 5100, "step": 10}' "presence hold 300 1800 18" "allowedHosts []" \
      "no default entry worktreeRoot bootstrap ghTokenKeychainService ghTokenEnv" \
      "factory description names bootstrap True" "bootstrap description names the base ref True" \
      "worktreeRoot number invalid" "worktreeRoot relative invalid" "worktreeRoot tilde invalid" "worktreeRoot absolute valid" \
      "ports.step 2 invalid" "ports.step 3 valid" "ports.base 1023 invalid" "ports.base 1024 valid" \
      "ports.base 65535 valid" "ports.base 65536 invalid" "ports unknown key invalid" \
      "presenceTimeoutSeconds 0 invalid" "presenceTimeoutSeconds 1 valid" "askHoldSeconds 0 invalid" \
      "askHoldPolls 0 invalid" "askHoldPolls 1 valid" "concurrency 4 valid" "concurrency 5 invalid" \
      "ghTokenKeychainService set valid" "ghTokenKeychainService empty invalid" "ghTokenEnv invalid" \
      "allowedHosts string invalid" "allowedHosts localhost invalid" "allowedHosts ipv4 invalid" "allowedHosts ipv6 invalid" \
      "allowedHosts star invalid" "allowedHosts star.com invalid" "allowedHosts star.npmjs.org invalid" \
      "allowedHosts empty label invalid" "allowedHosts trailing dot invalid" "allowedHosts leading hyphen invalid" \
      "allowedHosts digit tld invalid" "allowedHosts with port invalid" "allowedHosts registry valid" \
      "allowedHosts two valid" "allowedHosts punycode valid" "bootstrap all three valid" \
      "bootstrap commands string invalid" "bootstrap empty command invalid" "bootstrap unknown key invalid"; do
    if printf '%s\n' "$FS_SET_OUT" | grep -xF -- "$FS_LINE" >/dev/null; then
      _e2e_result pass "settings line: $FS_LINE"
    else
      _e2e_result fail "settings line: $FS_LINE"
    fi
  done
else
  _flow_test_begin "factory schema: the phase 1c settings keys, their defaults, the Settings Reference and the values schema.json refuses (S12)"
  _flow_assert_pass "SKIP: python3 has no jsonschema; CI installs it from plugins/flow/requirements.txt"
fi

_flow_test_begin "factory schema: the phase 1d job fields are in the job schema, each nullable (S15)"
e2e_new fs-job-1d-fields
# Source: 1d spec "Interface contracts" (the new job.json fields, each
# nullable) and design-step D-13 (probe_scratch) and D-34 (criteria_unjudged).
e2e_describe "the job schema lists spec_hash, spec_commit, spec_risk, spec_approval, spec_changed_unapproved, goal_freeze, spec_file, probe_scratch and criteria_unjudged, none of them required, each taking null; the objects spec_risk, spec_approval and goal_freeze are closed; the fixtures of S1-S7 hold the value checks"
FS_JOB="$FS_SCHEMAS/factory-job.schema.json"
for FS_F in spec_hash spec_commit spec_risk spec_approval spec_changed_unapproved goal_freeze spec_file probe_scratch criteria_unjudged; do
  FS_T=$(jq -c --arg k "$FS_F" '.properties[$k].type // "absent"' "$FS_JOB")
  printf '%s: type %s, required %s\n' "$FS_F" "$FS_T" "$(jq -r --arg k "$FS_F" '[.required[] | select(. == $k)] | length' "$FS_JOB")" >> "$E2E_ARTIFACT"
  e2e_expect_equal yes "$(jq -r --arg k "$FS_F" 'if (.properties[$k].type | type) == "array" and (.properties[$k].type | index("null")) then "yes" else "no" end' "$FS_JOB")" \
    "$FS_F is in the job schema and takes null"
  e2e_expect_equal 0 "$(jq -r --arg k "$FS_F" '[.required[] | select(. == $k)] | length' "$FS_JOB")" "$FS_F is not required"
done
for FS_F in spec_risk spec_approval goal_freeze; do
  e2e_expect_equal false "$(jq -c --arg k "$FS_F" '.properties[$k].additionalProperties' "$FS_JOB")" "$FS_F is a closed object"
done
# Source: 1d spec (spec_risk {intake, check, effective}; spec_approval
# {spec_hash, channel, at, head}, head optional by design-step D-18;
# goal_freeze {sha256, commit}).
e2e_expect_equal '["check","effective","intake"]' "$(jq -c '.properties.spec_risk.properties | keys' "$FS_JOB")" "spec_risk's keys"
e2e_expect_equal '["at","channel","head","spec_hash"]' "$(jq -c '.properties.spec_approval.properties | keys' "$FS_JOB")" "spec_approval's keys"
e2e_expect_equal '["at","channel","spec_hash"]' "$(jq -c '.properties.spec_approval.required | sort' "$FS_JOB")" "spec_approval's required keys"
e2e_expect_equal '["commit","sha256"]' "$(jq -c '.properties.goal_freeze.properties | keys' "$FS_JOB")" "goal_freeze's keys"

_flow_test_begin "factory schema: the phase 1e job, outbox and directive fields (S17)"
e2e_new fs-1e-fields
# Source of every expected verdict: #358 spec.md interface contracts (the
# new job.json fields, the outbox kinds and effect, the gate record, the
# result's head, the result-in-hand rule) and design-step E-09, E-12, E-15,
# E-16. Each instance is an existing valid fixture with one change.
e2e_describe "job: gate and push_pending set valid, both null valid, push_pending of 39 hex invalid, push_pending of 64 hex valid, an extra key in gate invalid, a gate result outside the four invalid, a held push {id, kind push, key [push], sha, branch} valid, a pending pr_create valid; outbox: kinds pr_create and pr_edit valid, effect {pr, head} valid, effect {pr, sha} invalid (two oneOf branches); result: completed stage_succeeded with a gate record valid, an extra key in the record invalid, a record result outside the four invalid, head of 40 hex valid, no head valid, head of 39 hex invalid; lease: revoked_holding_result open_pr valid, true invalid, nowhere invalid. Both the stdlib validator and jsonschema; an invalid instance's one stdlib error is at the path written beside it"
cat > "$E2E_DIR/cases.py" <<'PY'
import copy, json, os, sys
mode, fix, schemas = sys.argv[1:4]
if mode == "stdlib":
    sys.path.insert(0, sys.argv[4])
    import _flow_factory_schema as fs
else:
    sys.path[:] = [p for p in sys.path if p and os.path.isabs(p) and os.path.realpath(p) != os.path.realpath(os.getcwd())]
    import jsonschema
FILES = {"job": "factory-job.schema.json", "outbox": "factory-outbox.schema.json",
         "result": "factory-directive.schema.json", "lease": "factory-directive.schema.json"}
DEFS = {"job": None, "outbox": None, "result": "result", "lease": "lease"}
def load(name):
    with open(os.path.join(fix, name), encoding="utf-8") as f:
        return json.load(f)
H40 = "a" * 40
H39 = "b" * 39
H64 = "c" * 64
GATE = {"head_sha": H40, "base_sha": "d" * 40, "round": 1, "result": "pass", "record": "round-1/gate-" + H40 + ".json"}
RECORD = {
    "head_sha": H40, "base_sha": "d" * 40, "merge_base": "e" * 40,
    "gate_def_ref": "refs/remotes/origin/main@" + "d" * 40 + " " + "f" * 40,
    "interpreter": "/usr/local/bin/python3.14",
    "commands": [{"command": "exit 7", "run": True, "exit": 7, "seconds": 0.1, "timed_out": False,
                  "output": "round-1/gate-" + H40 + "-1.out"},
                 {"command": "true", "run": False, "exit": None, "seconds": None, "timed_out": False, "output": None}],
    "advisory_checks": [{"command": "pytest -q", "run": False}],
    "protected_violations": [],
    "goal_status": "active", "goal_hash_ok": True,
    "diff_risk": {"risk": "normal", "reason": "RISK=normal", "files": ["a.py"]},
    "timeout_seconds": None, "round": 1, "ran_at": "2026-12-15T10:00:00Z", "reused_from": None,
    "definition_sha256": "0" * 64, "result": "fail"}
def job(**kw):
    d = load("job-valid-1d-fields.json")
    d.update(kw)
    return d
def with_pending(p):
    return job(state="waiting_operator", resume_state="open_pr", pending_intent=p)
def outbox(**kw):
    d = load("outbox-valid-note-sent.json")
    d.update(kw)
    return d
def result(**kw):
    d = load("result-valid-completed.json")
    d.update(kw)
    return d
def lease(**kw):
    d = load("lease-valid-revoked.json")
    d.update(kw)
    return d
gate_extra = dict(GATE, extra=1)
record_extra = dict(RECORD, extra=1)
record_bad = dict(RECORD, result="maybe")
CASES = [
    ("job-gate-set", "job", job(gate=GATE, push_pending=H40)),
    ("job-gate-null", "job", job(gate=None, push_pending=None)),
    ("job-push-pending-39", "job", job(push_pending=H39)),
    ("job-push-pending-64", "job", job(push_pending=H64)),
    ("job-gate-extra", "job", job(gate=gate_extra)),
    ("job-gate-result", "job", job(gate=dict(GATE, result="maybe"))),
    ("job-held-push", "job", with_pending({"id": "issue-12-j2-40-3", "kind": "push", "key": ["push"], "sha": H40,
                                           "branch": "feature/issue-12-x"})),
    ("job-pending-pr-create", "job", with_pending({"id": "issue-12-j2-21-4", "kind": "pr_create", "key": ["prCreate"]})),
    ("outbox-pr-create", "outbox", outbox(kind="pr_create", ref=None, effect={"pr": 3, "head": H40})),
    ("outbox-pr-edit", "outbox", outbox(kind="pr_edit", ref=None, effect=None)),
    ("outbox-pr-head-64", "outbox", outbox(kind="pr_create", ref=None, effect={"pr": 3, "head": H64})),
    ("outbox-pr-sha", "outbox", outbox(kind="pr_create", ref=None, effect={"pr": 3, "sha": H40})),
    ("result-gate", "result", result(directive="issue-12-j2-gate-1", session_id=None, gate=RECORD)),
    ("result-gate-extra", "result", result(directive="issue-12-j2-gate-1", session_id=None, gate=record_extra)),
    ("result-gate-result", "result", result(directive="issue-12-j2-gate-1", session_id=None, gate=record_bad)),
    ("result-head-40", "result", result(head=H40)),
    ("result-no-head", "result", result()),
    ("result-head-39", "result", result(head=H39)),
    ("lease-holding-open-pr", "lease", lease(revoked_holding_result="open_pr")),
    ("lease-holding-true", "lease", lease(revoked_holding_result=True)),
    ("lease-holding-nowhere", "lease", lease(revoked_holding_result="nowhere")),
]
for label, shape, inst in CASES:
    path = os.path.join(schemas, FILES[shape])
    if mode == "stdlib":
        errs = fs.validate(inst, path, DEFS[shape])
        print("%s %s%s" % (label, "invalid" if errs else "valid", (" " + errs[0].split(": ")[0] + " n=%d" % len(errs)) if errs else ""))
    else:
        with open(path, encoding="utf-8") as f:
            s = json.load(f)
        if DEFS[shape]:
            s = {"$schema": s["$schema"], "$ref": "#/$defs/" + DEFS[shape], "$defs": s["$defs"]}
        ok = jsonschema.Draft202012Validator(s).is_valid(inst)
        print("%s %s" % (label, "valid" if ok else "invalid"))
PY
cd "$E2E_DIR" || exit 1
FS_STD=$(python3 -I -S "$E2E_DIR/cases.py" stdlib "$FS_FIX" "$FS_SCHEMAS" "$FS_BIN" 2>&1); FS_STD_RC=$?
printf 'stdlib:\n%s\n' "$FS_STD" >> "$E2E_ARTIFACT"
e2e_expect_equal 0 "$FS_STD_RC" "stdlib run exit status"
if [ "$FS_HAVE_JSONSCHEMA" = 1 ]; then
  FS_REF=$(python3 "$E2E_DIR/cases.py" reference "$FS_FIX" "$FS_SCHEMAS" 2>&1); FS_REF_RC=$?
  printf 'jsonschema:\n%s\n' "$FS_REF" >> "$E2E_ARTIFACT"
  e2e_expect_equal 0 "$FS_REF_RC" "jsonschema run exit status"
fi
cd "$REPO_ROOT" || exit 1
# <label> <verdict> [<path of the one stdlib error>]
for FS_CASE in "job-gate-set valid" "job-gate-null valid" "job-push-pending-39 invalid push_pending" \
    "job-push-pending-64 valid" "job-gate-extra invalid gate.extra" "job-gate-result invalid gate.result" \
    "job-held-push valid" "job-pending-pr-create valid" "outbox-pr-create valid" "outbox-pr-edit valid" \
    "outbox-pr-head-64 valid" "outbox-pr-sha invalid effect" "result-gate valid" "result-gate-extra invalid gate.extra" \
    "result-gate-result invalid gate.result" "result-head-40 valid" "result-no-head valid" "result-head-39 invalid head" \
    "lease-holding-open-pr valid" "lease-holding-true invalid revoked_holding_result" \
    "lease-holding-nowhere invalid revoked_holding_result"; do
  set -- $FS_CASE
  FS_GOT=$(printf '%s\n' "$FS_STD" | awk -v l="$1" '$1 == l { print $2 }')
  e2e_expect_equal "$2" "$FS_GOT" "stdlib verdict on $1"
  if [ -n "${3:-}" ]; then
    e2e_expect_equal "$3 n=1" "$(printf '%s\n' "$FS_STD" | awk -v l="$1" '$1 == l { print $3, $4 }')" "the one stdlib error on $1 and its path"
  fi
  if [ "$FS_HAVE_JSONSCHEMA" = 1 ]; then
    e2e_expect_equal "$2" "$(printf '%s\n' "$FS_REF" | awk -v l="$1" '$1 == l { print $2 }')" "jsonschema verdict on $1"
  fi
done
set --

if [ "$FS_HAVE_JSONSCHEMA" = 1 ]; then
  _flow_test_begin "factory schema: the phase 1e settings keys, their defaults and the values schema.json refuses (S18)"
  e2e_new fs-settings-1e
  e2e_describe "settings.json validates against schema.json; protectedPaths defaults to [] in both files; gate has no default in either file, nor do gate.commands and gate.timeoutSeconds; the Settings Reference names the three keys; schema.json refuses gate.commands as a string or with an empty command, gate.timeoutSeconds 0, 86401, 2.5 or a string, an unknown gate key, gate as a list and a protectedPaths item that is not a string, and accepts timeoutSeconds 1 and 86400; the timeoutSeconds description says unset means no per-command limit; the factory and bootstrap descriptions no longer call bootstrap the one view-B section"
  cat > "$E2E_DIR/settings-1e.py" <<'PY'
import copy, json, sys
sys.path[:] = [p for p in sys.path if p not in ("", ".")]
import jsonschema
P = sys.argv[1]
schema = json.load(open(P + "/schema.json"))
settings = json.load(open(P + "/settings.json"))
ref = open(P + "/references/gate-configuration.md").read()
V = jsonschema.Draft7Validator(schema)
def check(label, doc):
    print("%s %s" % (label, "invalid" if list(V.iter_errors(doc)) else "valid"))
check("shipped", settings)
f = settings["flow"]["factory"]
fs = schema["properties"]["flow"]["properties"]["factory"]
gate = fs["properties"].get("gate", {})
print("settings protectedPaths", json.dumps(f.get("protectedPaths", "<absent>")))
print("schema protectedPaths", json.dumps(fs["properties"].get("protectedPaths", {}).get("default", "<none>")))
print("settings gate", json.dumps(f.get("gate", "<absent>")))
print("schema gate default", json.dumps(gate.get("default", "<none>")))
print("schema gate.commands default", json.dumps(gate.get("properties", {}).get("commands", {}).get("default", "<none>")))
print("schema gate.timeoutSeconds default", json.dumps(gate.get("properties", {}).get("timeoutSeconds", {}).get("default", "<none>")))
print("gate closed", gate.get("additionalProperties"))
for k in ("flow.factory.gate.commands", "flow.factory.gate.timeoutSeconds", "flow.factory.protectedPaths"):
    print("reference row", k, ("| `" + k + "` |") in ref)
print("timeoutSeconds unset text", "no per-command limit" in gate.get("properties", {}).get("timeoutSeconds", {}).get("description", ""))
print("factory description one exception", "the one exception" in fs["description"])
print("bootstrap description one section", "The one factory section" in fs["properties"]["bootstrap"]["description"])
def fac(d):
    return d["flow"]["factory"]
def g(d):
    return fac(d).setdefault("gate", {})
for label, edit in (
        ("gate commands two", lambda d: g(d).update(commands=["npm test", "npm run lint"])),
        ("gate commands string", lambda d: g(d).update(commands="npm test")),
        ("gate commands empty command", lambda d: g(d).update(commands=[""])),
        ("gate timeoutSeconds 0", lambda d: g(d).update(timeoutSeconds=0)),
        ("gate timeoutSeconds 1", lambda d: g(d).update(timeoutSeconds=1)),
        ("gate timeoutSeconds 86400", lambda d: g(d).update(timeoutSeconds=86400)),
        ("gate timeoutSeconds 86401", lambda d: g(d).update(timeoutSeconds=86401)),
        ("gate timeoutSeconds 2.5", lambda d: g(d).update(timeoutSeconds=2.5)),
        ("gate timeoutSeconds string", lambda d: g(d).update(timeoutSeconds="60")),
        ("gate unknown key", lambda d: g(d).update(timeout=60)),
        ("gate list", lambda d: fac(d).update(gate=["npm test"])),
        ("protectedPaths two", lambda d: fac(d).update(protectedPaths=["secret/**", "infra/*.tf"])),
        ("protectedPaths number", lambda d: fac(d).update(protectedPaths=[5])),
        ("protectedPaths string", lambda d: fac(d).update(protectedPaths="secret/**"))):
    d = copy.deepcopy(settings)
    edit(d)
    check(label, d)
PY
  cd "$E2E_DIR" || exit 1
  FS_SET_OUT=$(python3 "$E2E_DIR/settings-1e.py" "$E2E_PLUGIN_DIR" 2>&1)
  FS_SET_RC=$?
  cd "$REPO_ROOT" || exit 1
  printf '%s\n' "$FS_SET_OUT" >> "$E2E_ARTIFACT"
  e2e_expect_equal 0 "$FS_SET_RC" "settings check exit status"
  # Source of every expected line: design-step E-03 (gate an object with
  # additionalProperties false; commands an array of non-empty strings with
  # no default; timeoutSeconds an integer 1-86,400 with no default, unset
  # meaning no per-command limit; protectedPaths an array of strings,
  # default []) and E-23 (schema.json:786 and :970 corrected).
  for FS_LINE in "shipped valid" "settings protectedPaths []" "schema protectedPaths []" 'settings gate "<absent>"' \
      'schema gate default "<none>"' 'schema gate.commands default "<none>"' 'schema gate.timeoutSeconds default "<none>"' \
      "gate closed False" "reference row flow.factory.gate.commands True" "reference row flow.factory.gate.timeoutSeconds True" \
      "reference row flow.factory.protectedPaths True" "timeoutSeconds unset text True" \
      "factory description one exception False" "bootstrap description one section False" \
      "gate commands two valid" "gate commands string invalid" "gate commands empty command invalid" \
      "gate timeoutSeconds 0 invalid" "gate timeoutSeconds 1 valid" "gate timeoutSeconds 86400 valid" \
      "gate timeoutSeconds 86401 invalid" "gate timeoutSeconds 2.5 invalid" "gate timeoutSeconds string invalid" \
      "gate unknown key invalid" "gate list invalid" "protectedPaths two valid" "protectedPaths number invalid" \
      "protectedPaths string invalid"; do
    if printf '%s\n' "$FS_SET_OUT" | grep -xF -- "$FS_LINE" >/dev/null; then
      _e2e_result pass "settings line: $FS_LINE"
    else
      _e2e_result fail "settings line: $FS_LINE"
    fi
  done
else
  _flow_test_begin "factory schema: the phase 1e settings keys, their defaults and the values schema.json refuses (S18)"
  _flow_assert_pass "SKIP: python3 has no jsonschema; CI installs it from plugins/flow/requirements.txt"
fi

if [ "$FS_HAVE_JSONSCHEMA" = 1 ]; then
  _flow_test_begin "factory schema: the phase 1d settings keys, their defaults and the values schema.json refuses (S16)"
  e2e_new fs-settings-1d
  e2e_describe "settings.json validates against schema.json; flow.factory.spec.maxRounds, specApproval and resolve.nonTrivial have D-09's defaults in both files; the spec stage's default allowedTools is D-16's list in both files and the build stage's is unchanged; schema.json refuses spec.maxRounds 0 or 2.5, a specApproval outside high and all, a resolve.nonTrivial outside park and soft, and an unknown key under spec or resolve"
  cat > "$E2E_DIR/settings-1d.py" <<'PY'
import copy, json, sys
sys.path[:] = [p for p in sys.path if p not in ("", ".")]
import jsonschema
P = sys.argv[1]
schema = json.load(open(P + "/schema.json"))
settings = json.load(open(P + "/settings.json"))
V = jsonschema.Draft7Validator(schema)
def check(label, doc):
    print("%s %s" % (label, "invalid" if list(V.iter_errors(doc)) else "valid"))
check("shipped", settings)
f = settings["flow"]["factory"]
fs = schema["properties"]["flow"]["properties"]["factory"]["properties"]
def sdefault(*path):
    node = fs
    for i, part in enumerate(path):
        node = node.get(part, {}) if i == 0 else node.get("properties", {}).get(part, {})
    return json.dumps(node.get("default", "<none>"))
print("settings spec", json.dumps(f.get("spec"), sort_keys=True))
print("settings specApproval", json.dumps(f.get("specApproval")))
print("settings resolve", json.dumps(f.get("resolve"), sort_keys=True))
print("schema spec.maxRounds", sdefault("spec", "maxRounds"))
print("schema specApproval", sdefault("specApproval"))
print("schema resolve.nonTrivial", sdefault("resolve", "nonTrivial"))
stages = fs["worker"]["properties"]["stages"]["properties"]
print("settings spec tools", ",".join(f["worker"]["stages"]["spec"]["allowedTools"]))
print("schema spec tools", ",".join(stages["spec"]["properties"]["allowedTools"]["default"]))
print("settings build tools", ",".join(f["worker"]["stages"]["build"]["allowedTools"]))
print("schema build tools", ",".join(stages["build"]["properties"]["allowedTools"]["default"]))
def fac(d):
    return d["flow"]["factory"]
for label, edit in (
        ("spec.maxRounds 0", lambda d: fac(d).setdefault("spec", {}).update(maxRounds=0)),
        ("spec.maxRounds 1", lambda d: fac(d).setdefault("spec", {}).update(maxRounds=1)),
        ("spec.maxRounds 2.5", lambda d: fac(d).setdefault("spec", {}).update(maxRounds=2.5)),
        ("spec.maxRounds string", lambda d: fac(d).setdefault("spec", {}).update(maxRounds="3")),
        ("spec unknown key", lambda d: fac(d).setdefault("spec", {}).update(maxDrafts=2)),
        ("specApproval all", lambda d: fac(d).update(specApproval="all")),
        ("specApproval high", lambda d: fac(d).update(specApproval="high")),
        ("specApproval none", lambda d: fac(d).update(specApproval="none")),
        ("specApproval normal", lambda d: fac(d).update(specApproval="normal")),
        ("resolve.nonTrivial soft", lambda d: fac(d).setdefault("resolve", {}).update(nonTrivial="soft")),
        ("resolve.nonTrivial park", lambda d: fac(d).setdefault("resolve", {}).update(nonTrivial="park")),
        ("resolve.nonTrivial ask", lambda d: fac(d).setdefault("resolve", {}).update(nonTrivial="ask")),
        ("resolve unknown key", lambda d: fac(d).setdefault("resolve", {}).update(trivial="park"))):
    d = copy.deepcopy(settings)
    edit(d)
    check(label, d)
PY
  cd "$E2E_DIR" || exit 1
  FS_SET_OUT=$(python3 "$E2E_DIR/settings-1d.py" "$E2E_PLUGIN_DIR" 2>&1)
  FS_SET_RC=$?
  cd "$REPO_ROOT" || exit 1
  printf '%s\n' "$FS_SET_OUT" >> "$E2E_ARTIFACT"
  e2e_expect_equal 0 "$FS_SET_RC" "settings check exit status"
  # Source of every expected line: design-step D-09 (keys, types, values and
  # defaults: maxRounds an integer of at least 1, default 3; specApproval
  # high or all, default high; nonTrivial park or soft, default park) and
  # D-16 (the spec stage's tools); the build stage keeps the list settings.json
  # had at 8b8d34e8.
  for FS_LINE in "shipped valid" 'settings spec {"maxRounds": 3}' 'settings specApproval "high"' \
      'settings resolve {"nonTrivial": "park"}' "schema spec.maxRounds 3" 'schema specApproval "high"' \
      'schema resolve.nonTrivial "park"' "settings spec tools Bash,Read,Write,Glob,Grep,Skill" \
      "schema spec tools Bash,Read,Write,Glob,Grep,Skill" \
      "settings build tools Bash,Read,Write,Edit,Glob,Grep,Agent,Task,Skill,TaskCreate,TaskUpdate,TaskList,TaskGet" \
      "schema build tools Bash,Read,Write,Edit,Glob,Grep,Agent,Task,Skill,TaskCreate,TaskUpdate,TaskList,TaskGet" \
      "spec.maxRounds 0 invalid" "spec.maxRounds 1 valid" "spec.maxRounds 2.5 invalid" "spec.maxRounds string invalid" \
      "spec unknown key invalid" "specApproval all valid" "specApproval high valid" "specApproval none invalid" \
      "specApproval normal invalid" "resolve.nonTrivial soft valid" "resolve.nonTrivial park valid" \
      "resolve.nonTrivial ask invalid" "resolve unknown key invalid"; do
    if printf '%s\n' "$FS_SET_OUT" | grep -xF -- "$FS_LINE" >/dev/null; then
      _e2e_result pass "settings line: $FS_LINE"
    else
      _e2e_result fail "settings line: $FS_LINE"
    fi
  done
else
  _flow_test_begin "factory schema: the phase 1d settings keys, their defaults and the values schema.json refuses (S16)"
  _flow_assert_pass "SKIP: python3 has no jsonschema; CI installs it from plugins/flow/requirements.txt"
fi

_flow_test_begin "factory schema: the phase 1f gate record categories and the finding ledger (S19)"
e2e_new fs-1f-records
# Source of every expected verdict: #359 design-step F-04 (the ten category
# names, hit true, false or "unavailable", categories_sha256) and F-13 (the
# ledger entry's fields), and plan W1-2 (closed entries, route required
# non-null for review and null for resolution, repeated findings kept,
# both gate record fields optional).
e2e_describe "gate record: ten categories valid, hit unavailable valid, hit maybe invalid, hit 1 invalid, name infra invalid, a category with an extra key invalid, categories_sha256 of 63 hex invalid, a 1e record with neither field valid; ledger: a review entry with a route and a resolution entry with route null valid, findings [F1, F1] valid, the empty ledger valid, a review with route null invalid, a resolution with a route invalid, sha256 of 63 hex invalid, an extra key invalid, kind approve invalid, round -1 invalid, cycle 0 invalid, a route with an extra key invalid, security_runs 3 invalid, head_end of 64 hex valid; the ledger's directive and intent id patterns equal the directive and outbox schemas'. Both the stdlib validator and jsonschema; a gate record error is at the path written beside it"
cat > "$E2E_DIR/cases.py" <<'PY'
import copy, json, os, sys
mode, fix, schemas = sys.argv[1:4]
if mode == "stdlib":
    sys.path.insert(0, sys.argv[4])
    import _flow_factory_schema as fs
else:
    sys.path[:] = [p for p in sys.path if p and os.path.isabs(p) and os.path.realpath(p) != os.path.realpath(os.getcwd())]
    import jsonschema
H40 = "a" * 40
RECORD = {
    "head_sha": H40, "base_sha": "d" * 40, "merge_base": "e" * 40,
    "gate_def_ref": "refs/remotes/origin/main@" + "d" * 40 + " none",
    "interpreter": "/usr/local/bin/python3.14",
    "commands": [{"command": "true", "run": True, "exit": 0, "seconds": 0.1, "timed_out": False,
                  "output": "round-0/gate-" + H40 + "-1.out"}],
    "advisory_checks": [], "protected_violations": [], "goal_status": "active", "goal_hash_ok": True,
    "diff_risk": {"level": "normal"}, "timeout_seconds": None, "round": 0, "ran_at": "2026-12-28T10:00:00Z",
    "reused_from": None, "definition_sha256": "0" * 64, "result": "pass"}
NAMES = ["ci", "deploy", "auth", "migration", "dependency", "protected", "codeowners", "flow-config", "gate-config", "riskarea"]
def cats(**first):
    out = [{"name": n, "hit": False, "paths": [], "detail": ""} for n in NAMES]
    out[0].update(first)
    return out
with open(os.path.join(fix, "result-valid-completed.json"), encoding="utf-8") as f:
    RESULT = json.load(f)
def result(**gate):
    d = copy.deepcopy(RESULT)
    d.update(directive="issue-12-j2-gate-1", session_id=None, gate=dict(RECORD, **gate))
    return d
ROUTE = {"risk": "high", "security_runs": 2, "integration": False, "critic": True, "head": H40, "basis": "gate_record"}
REVIEW = {"kind": "review", "stage": "review", "round": 0, "directive": "issue-12-j2-review-1",
          "intent": "issue-12-j2-26-3", "id": 4100, "head_end": H40, "sha256": "f" * 64, "cycle": 1,
          "findings": ["F1", "F2"], "resolved": [], "escalated": [], "disputed": [], "route": ROUTE}
RESOLUTION = dict(REVIEW, kind="resolution", intent="issue-12-j2-26-4", id=4101, findings=[], resolved=["F1", "F2"],
                  route=None)
def rv(**kw):
    return [dict(REVIEW, **kw)]
CASES = [
    ("gate-ten", "result", result(categories=cats(hit=True, paths=[".github/workflows/ci.yml"]), categories_sha256="1" * 64)),
    ("gate-unavailable", "result", result(categories=cats(hit="unavailable", detail="flow-dep-diff.sh exit 2"))),
    ("gate-hit-maybe", "result", result(categories=cats(hit="maybe"))),
    ("gate-hit-1", "result", result(categories=cats(hit=1))),
    ("gate-name-infra", "result", result(categories=cats(name="infra"))),
    ("gate-cat-extra", "result", result(categories=cats(extra=1))),
    ("gate-sha-63", "result", result(categories=cats(), categories_sha256="1" * 63)),
    ("gate-1e", "result", result()),
    ("ledger-pair", "ledger", [REVIEW, RESOLUTION]),
    ("ledger-repeats", "ledger", rv(findings=["F1", "F1"])),
    ("ledger-empty", "ledger", []),
    ("ledger-review-null-route", "ledger", rv(route=None)),
    ("ledger-resolution-route", "ledger", [dict(RESOLUTION, route=ROUTE)]),
    ("ledger-sha-63", "ledger", rv(sha256="f" * 63)),
    ("ledger-extra", "ledger", rv(extra=1)),
    ("ledger-kind-approve", "ledger", rv(kind="approve")),
    ("ledger-round-neg", "ledger", rv(round=-1)),
    ("ledger-cycle-0", "ledger", rv(cycle=0)),
    ("ledger-route-extra", "ledger", rv(route=dict(ROUTE, extra=1))),
    ("ledger-runs-3", "ledger", rv(route=dict(ROUTE, security_runs=3))),
    ("ledger-head-64", "ledger", rv(head_end="b" * 64)),
]
FILES = {"result": ("factory-directive.schema.json", "result"), "ledger": ("factory-ledger.schema.json", None)}
for label, shape, inst in CASES:
    sfile, d = FILES[shape]
    path = os.path.join(schemas, sfile)
    if mode == "stdlib":
        errs = fs.validate(inst, path, d)
        print("%s %s%s" % (label, "invalid" if errs else "valid", (" " + errs[0].split(": ")[0] + " n=%d" % len(errs)) if errs else ""))
    else:
        with open(path, encoding="utf-8") as f:
            s = json.load(f)
        if d:
            s = {"$schema": s["$schema"], "$ref": "#/$defs/" + d, "$defs": s["$defs"]}
        print("%s %s" % (label, "valid" if jsonschema.Draft202012Validator(s).is_valid(inst) else "invalid"))
PY
cd "$E2E_DIR" || exit 1
FS_STD=$(python3 -I -S "$E2E_DIR/cases.py" stdlib "$FS_FIX" "$FS_SCHEMAS" "$FS_BIN" 2>&1); FS_STD_RC=$?
printf 'stdlib:\n%s\n' "$FS_STD" >> "$E2E_ARTIFACT"
e2e_expect_equal 0 "$FS_STD_RC" "stdlib run exit status"
if [ "$FS_HAVE_JSONSCHEMA" = 1 ]; then
  FS_REF=$(python3 "$E2E_DIR/cases.py" reference "$FS_FIX" "$FS_SCHEMAS" 2>&1); FS_REF_RC=$?
  printf 'jsonschema:\n%s\n' "$FS_REF" >> "$E2E_ARTIFACT"
  e2e_expect_equal 0 "$FS_REF_RC" "jsonschema run exit status"
fi
cd "$REPO_ROOT" || exit 1
# <label> <verdict> [<path of the one stdlib error>]
for FS_CASE in "gate-ten valid" "gate-unavailable valid" "gate-hit-maybe invalid gate.categories[0].hit" \
    "gate-hit-1 invalid gate.categories[0].hit" "gate-name-infra invalid gate.categories[0].name" \
    "gate-cat-extra invalid gate.categories[0].extra" "gate-sha-63 invalid gate.categories_sha256" "gate-1e valid" \
    "ledger-pair valid" "ledger-repeats valid" "ledger-empty valid" "ledger-review-null-route invalid" \
    "ledger-resolution-route invalid" "ledger-sha-63 invalid" "ledger-extra invalid" "ledger-kind-approve invalid" \
    "ledger-round-neg invalid" "ledger-cycle-0 invalid" "ledger-route-extra invalid" "ledger-runs-3 invalid" \
    "ledger-head-64 valid"; do
  set -- $FS_CASE
  FS_GOT=$(printf '%s\n' "$FS_STD" | awk -v l="$1" '$1 == l { print $2 }')
  e2e_expect_equal "$2" "$FS_GOT" "stdlib verdict on $1"
  if [ -n "${3:-}" ]; then
    e2e_expect_equal "$3 n=1" "$(printf '%s\n' "$FS_STD" | awk -v l="$1" '$1 == l { print $3, $4 }')" "the one stdlib error on $1 and its path"
  fi
  if [ "$FS_HAVE_JSONSCHEMA" = 1 ]; then
    e2e_expect_equal "$2" "$(printf '%s\n' "$FS_REF" | awk -v l="$1" '$1 == l { print $2 }')" "jsonschema verdict on $1"
  fi
done
set --
FS_LEDGER="$FS_SCHEMAS/factory-ledger.schema.json"
e2e_expect_equal "$(jq -c '."$defs".directive_id' "$FS_SCHEMAS/factory-directive.schema.json")" "$(jq -c '."$defs".directive_id' "$FS_LEDGER" 2>/dev/null)" \
  "the ledger's directive id is the directive schema's"
e2e_expect_equal "$(jq -c '."$defs".job_intent_id' "$FS_SCHEMAS/factory-outbox.schema.json")" "$(jq -c '."$defs".job_intent_id' "$FS_LEDGER" 2>/dev/null)" \
  "the ledger's intent id is the outbox item's job intent id"

# _fs_user_only_reads <plugin dir> — one line per place in <plugin dir>/bin
# and hooks/ that names a phase 1c user-only key as a settings path (a string
# that is a dotted name ending in the key, or holding it between dots)
# without reading it through jobs.setting: a call of setting(...) or num(...)
# (Pass.setting and Pass.num are jobs.setting) whose first argument is that
# string. Python files are parsed, so a docstring or a message with spaces
# does not count; shell files are searched for flow.factory.<key>.
_fs_user_only_reads() {
  python3 -I - "$1" <<'PY'
import ast, os, re, sys
root = sys.argv[1]
KEYS = ("worktreeRoot", "ports.base", "ports.step", "ports", "presenceTimeoutSeconds", "askHoldSeconds",
        "askHoldPolls", "worker.ghTokenKeychainService", "worker.allowedHosts")
# A segment that names a key on its own; "ports" alone is too common a word
# (a record field), so the ports keys count only in their dotted forms.
NAMES = ("worktreeRoot", "presenceTimeoutSeconds", "askHoldSeconds", "askHoldPolls",
         "ghTokenKeychainService", "allowedHosts")
DOTTED = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*(\.[A-Za-z_][A-Za-z0-9_]*)*$")
def names_key(text):
    if not DOTTED.match(text):
        return False
    parts = text.split(".")
    return any(n in parts for n in NAMES) or "ports.base" in text or "ports.step" in text \
        or text.endswith("factory.ports")
def through_setting(text):
    return text in ["flow.factory." + k for k in KEYS] + list(KEYS)
for top in ("bin", "hooks"):
    for d, _, files in os.walk(os.path.join(root, top)):
        for name in sorted(files):
            path = os.path.join(d, name)
            rel = os.path.relpath(path, root)
            if name.endswith(".py"):
                tree = ast.parse(open(path, encoding="utf-8").read(), path)
                ok = set()
                for node in ast.walk(tree):
                    if isinstance(node, ast.Call) and node.args:
                        fn = node.func
                        fname = fn.attr if isinstance(fn, ast.Attribute) else fn.id if isinstance(fn, ast.Name) else ""
                        a = node.args[0]
                        if fname in ("setting", "num") and isinstance(a, ast.Constant) and isinstance(a.value, str) \
                                and through_setting(a.value):
                            ok.add(id(a))
                for node in ast.walk(tree):
                    if isinstance(node, ast.Constant) and isinstance(node.value, str) and names_key(node.value) \
                            and id(node) not in ok:
                        print("%s:%d %s" % (rel, node.lineno, node.value))
            elif name.endswith(".sh") or "." not in name:
                try:
                    text = open(path, encoding="utf-8").read()
                except (UnicodeDecodeError, OSError):
                    continue
                for n, line in enumerate(text.splitlines(), 1):
                    if any(("flow.factory." + k) in line for k in KEYS):
                        print("%s:%d %s" % (rel, n, line.strip()))
PY
}

_flow_test_begin "factory schema: the phase 1f outbox kinds, the review_id effect, directive and marker (S20)"
e2e_new fs-1f-outbox
# Source of every expected verdict: #359 design-step F-11 and spec.md's
# outbox kinds contract (three kinds, effect review_id, directive and marker
# optional string or null; the job's pending intent kinds are the outbox
# kinds plus push, design-step F-17). Each instance is an existing valid
# fixture with one change.
e2e_describe "outbox: kinds pr_review, pr_comment and pr_reply valid; effect {review_id: 5} valid, {review_id: 0} invalid, {review_id: 5, comment_id: 3} invalid (two oneOf branches); directive and marker strings valid, both null valid, both absent valid (the 1e fixture), directive 5 invalid, marker 5 invalid, a directive that is not a directive id (review-1) invalid, marker note invalid (the outbox schema takes the directive schema's id pattern and the three marker names); job: a pending pr_review, pr_comment and pr_reply valid. Both the stdlib validator and jsonschema"
cat > "$E2E_DIR/cases.py" <<'PY'
import json, os, sys
mode, fix, schemas = sys.argv[1:4]
if mode == "stdlib":
    sys.path.insert(0, sys.argv[4])
    import _flow_factory_schema as fs
else:
    sys.path[:] = [p for p in sys.path if p and os.path.isabs(p) and os.path.realpath(p) != os.path.realpath(os.getcwd())]
    import jsonschema
FILES = {"job": "factory-job.schema.json", "outbox": "factory-outbox.schema.json"}
def load(name):
    with open(os.path.join(fix, name), encoding="utf-8") as f:
        return json.load(f)
def outbox(**kw):
    d = load("outbox-valid-note-sent.json")
    d.update(kw)
    return d
def pending(kind):
    d = load("job-valid-1d-fields.json")
    d.update(state="waiting_operator", resume_state="review",
             pending_intent={"id": "issue-12-j2-40-3", "kind": kind, "key": ["issueUpdate"]})
    return d
M = dict(ref=None, directive="issue-12-j2-review-1")
CASES = [
    ("outbox-pr-review", "outbox", outbox(kind="pr_review", marker="review", effect={"review_id": 5}, **M)),
    ("outbox-pr-comment", "outbox", outbox(kind="pr_comment", marker="resolution", effect={"comment_id": 6}, **M)),
    ("outbox-pr-reply", "outbox", outbox(kind="pr_reply", marker="reply", effect=None, **M)),
    ("outbox-review-id-0", "outbox", outbox(kind="pr_review", marker="review", effect={"review_id": 0}, **M)),
    ("outbox-review-and-comment", "outbox", outbox(kind="pr_review", marker="review",
                                                  effect={"review_id": 5, "comment_id": 3}, **M)),
    ("outbox-null-marker", "outbox", outbox(directive=None, marker=None)),
    ("outbox-no-marker", "outbox", outbox()),
    ("outbox-directive-int", "outbox", outbox(directive=5, marker=None)),
    ("outbox-marker-int", "outbox", outbox(directive=None, marker=5)),
    ("outbox-directive-not-an-id", "outbox", outbox(directive="review-1", marker=None)),
    ("outbox-marker-other", "outbox", outbox(directive=None, marker="note")),
    ("job-pending-pr-review", "job", pending("pr_review")),
    ("job-pending-pr-comment", "job", pending("pr_comment")),
    ("job-pending-pr-reply", "job", pending("pr_reply")),
]
for label, shape, inst in CASES:
    path = os.path.join(schemas, FILES[shape])
    if mode == "stdlib":
        errs = fs.validate(inst, path)
        print("%s %s" % (label, "invalid" if errs else "valid"))
    else:
        with open(path, encoding="utf-8") as f:
            s = json.load(f)
        print("%s %s" % (label, "valid" if jsonschema.Draft202012Validator(s).is_valid(inst) else "invalid"))
PY
cd "$E2E_DIR" || exit 1
FS_STD=$(python3 -I -S "$E2E_DIR/cases.py" stdlib "$FS_FIX" "$FS_SCHEMAS" "$FS_BIN" 2>&1); FS_STD_RC=$?
printf 'stdlib:\n%s\n' "$FS_STD" >> "$E2E_ARTIFACT"
e2e_expect_equal 0 "$FS_STD_RC" "stdlib run exit status"
if [ "$FS_HAVE_JSONSCHEMA" = 1 ]; then
  FS_REF=$(python3 "$E2E_DIR/cases.py" reference "$FS_FIX" "$FS_SCHEMAS" 2>&1); FS_REF_RC=$?
  printf 'jsonschema:\n%s\n' "$FS_REF" >> "$E2E_ARTIFACT"
  e2e_expect_equal 0 "$FS_REF_RC" "jsonschema run exit status"
fi
cd "$REPO_ROOT" || exit 1
for FS_CASE in "outbox-pr-review valid" "outbox-pr-comment valid" "outbox-pr-reply valid" \
    "outbox-review-id-0 invalid" "outbox-review-and-comment invalid" "outbox-null-marker valid" \
    "outbox-no-marker valid" "outbox-directive-int invalid" "outbox-marker-int invalid" \
    "outbox-directive-not-an-id invalid" "outbox-marker-other invalid" \
    "job-pending-pr-review valid" "job-pending-pr-comment valid" "job-pending-pr-reply valid"; do
  set -- $FS_CASE
  e2e_expect_equal "$2" "$(printf '%s\n' "$FS_STD" | awk -v l="$1" '$1 == l { print $2 }')" "stdlib verdict on $1"
  if [ "$FS_HAVE_JSONSCHEMA" = 1 ]; then
    e2e_expect_equal "$2" "$(printf '%s\n' "$FS_REF" | awk -v l="$1" '$1 == l { print $2 }')" "jsonschema verdict on $1"
  fi
done
set --

_flow_test_begin "factory schema: every phase 1c user-only key is read only through jobs.setting (S13)"
e2e_new fs-user-only-reads
e2e_describe "the shipped bin/ and hooks/ hold no settings path of a 1c user-only key outside a setting() or num() call; in a plugin copy with one planted direct read of flow.factory.worktreeRoot from a settings file and one planted jobs.setting read, the check names the direct read and only it"
cd "$E2E_DIR" || exit 1
FS_READS=$(_fs_user_only_reads "$E2E_PLUGIN_DIR" 2>&1); FS_READS_RC=$?
printf 'shipped reads outside jobs.setting:\n%s\n' "${FS_READS:-none}" >> "$E2E_ARTIFACT"
e2e_expect_equal 0 "$FS_READS_RC" "check exit status on the shipped plugin"
e2e_expect_equal "" "$FS_READS" "reads outside jobs.setting in the shipped plugin"
FS_COPY="$E2E_DIR/plugin"
e2e_copy_plugin "$E2E_PLUGIN_DIR" "$FS_COPY" || _flow_assert_fail "fs-user-only-reads: cannot copy the plugin"
cat > "$FS_COPY/bin/_flow_factory_planted.py" <<'PY'
"""A planted reader: worktreeRoot named in a docstring is not a read."""
import json
import _flow_factory_jobs as jobs


def direct(path):
    return json.load(open(path))["flow"]["factory"]["worktreeRoot"]


def through():
    return jobs.setting("flow.factory.worktreeRoot"), jobs.setting("flow.factory.worker.allowedHosts", [])
PY
FS_READS=$(_fs_user_only_reads "$FS_COPY" 2>&1); FS_READS_RC=$?
printf 'planted copy reads outside jobs.setting:\n%s\n' "${FS_READS:-none}" >> "$E2E_ARTIFACT"
e2e_expect_equal 0 "$FS_READS_RC" "check exit status on the planted copy"
e2e_expect_equal "bin/_flow_factory_planted.py:7 worktreeRoot" "$FS_READS" "reads outside jobs.setting in the planted copy"
cd "$REPO_ROOT" || exit 1

# _fs_bootstrap_reads <plugin dir> — every place in bin/ and hooks/ that
# names a bootstrap settings key outside the view-B reader: a Python string
# constant that is a dotted key path with a "bootstrap" part, outside the
# body of bootstrap_settings in bin/_flow_factory_tiers.py; a shell line
# naming factory.bootstrap. One "<file>:<line> <text>" per place.
_fs_bootstrap_reads() {
  python3 -I - "$1" <<'PY'
import ast, os, re, sys
root = sys.argv[1]
DOTTED = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*(\.[A-Za-z_][A-Za-z0-9_]*)*$")
READER = (os.path.join("bin", "_flow_factory_tiers.py"), "bootstrap_settings")
for top in ("bin", "hooks"):
    for d, _, files in os.walk(os.path.join(root, top)):
        for name in sorted(files):
            path = os.path.join(d, name)
            rel = os.path.relpath(path, root)
            if name.endswith(".py"):
                tree = ast.parse(open(path, encoding="utf-8").read(), path)
                inside = set()
                if rel == READER[0]:
                    for node in ast.walk(tree):
                        if isinstance(node, ast.FunctionDef) and node.name == READER[1]:
                            inside.update(id(n) for n in ast.walk(node))
                for node in ast.walk(tree):
                    if isinstance(node, ast.Constant) and isinstance(node.value, str) and DOTTED.match(node.value) \
                            and "bootstrap" in node.value.split(".") and id(node) not in inside:
                        print("%s:%d %s" % (rel, node.lineno, node.value))
            elif name.endswith(".sh") or "." not in name:
                try:
                    text = open(path, encoding="utf-8").read()
                except (UnicodeDecodeError, OSError):
                    continue
                for n, line in enumerate(text.splitlines(), 1):
                    if "factory.bootstrap" in line:
                        print("%s:%d %s" % (rel, n, line.strip()))
PY
}

_flow_test_begin "factory schema: bootstrap.* is read only through the view-B reader (S13b)"
e2e_new fs-bootstrap-reads
# Source: design-step "Invariants" ("bootstrap.* is read only through the
# base-ref reader. A test greps the callers"); the risk row "Bootstrap
# settings (view B)" (a read through jobs.setting skips the project file).
e2e_describe "the shipped bin/ and hooks/ name no bootstrap key outside bootstrap_settings; with the reader renamed in a plugin copy, the check names the reader's own bootstrap constant (so it looks inside the function); in a plugin copy with a planted jobs.setting read of flow.factory.bootstrap.commands, a planted direct read of a settings file's bootstrap object and a planted call of bootstrap_settings, the check names the two reads and not the call"
cd "$E2E_DIR" || exit 1
FS_READS=$(_fs_bootstrap_reads "$E2E_PLUGIN_DIR" 2>&1); FS_READS_RC=$?
printf 'shipped bootstrap reads outside bootstrap_settings:\n%s\n' "${FS_READS:-none}" >> "$E2E_ARTIFACT"
e2e_expect_equal 0 "$FS_READS_RC" "check exit status on the shipped plugin"
e2e_expect_equal "" "$FS_READS" "bootstrap reads outside bootstrap_settings in the shipped plugin"
FS_COPY="$E2E_DIR/plugin"
e2e_copy_plugin "$E2E_PLUGIN_DIR" "$FS_COPY" || _flow_assert_fail "fs-bootstrap-reads: cannot copy the plugin"
sed 's/^def bootstrap_settings(/def bootstrap_settings_renamed(/' "$E2E_PLUGIN_DIR/bin/_flow_factory_tiers.py" \
  > "$FS_COPY/bin/_flow_factory_tiers.py"
FS_READS=$(_fs_bootstrap_reads "$FS_COPY" 2>&1)
printf 'renamed reader:\n%s\n' "${FS_READS:-none}" >> "$E2E_ARTIFACT"
FS_NAMED=no
case "$FS_READS" in *"bin/_flow_factory_tiers.py:"*" bootstrap"*) FS_NAMED=yes ;; esac
e2e_expect_equal yes "$FS_NAMED" "the renamed reader's bootstrap constant is named"
cp "$E2E_PLUGIN_DIR/bin/_flow_factory_tiers.py" "$FS_COPY/bin/_flow_factory_tiers.py"
cat > "$FS_COPY/bin/_flow_factory_planted.py" <<'PY'
"""A planted reader: bootstrap.commands named in a docstring is not a read."""
import json
import _flow_factory_jobs as jobs
import _flow_factory_tiers as ftiers


def through_setting():
    return jobs.setting("flow.factory.bootstrap.commands")


def direct(path):
    return json.load(open(path))["flow"]["factory"]["bootstrap"]


def through_reader(paths):
    return ftiers.bootstrap_settings(paths, "main")["commands"]
PY
FS_READS=$(_fs_bootstrap_reads "$FS_COPY" 2>&1); FS_READS_RC=$?
printf 'planted copy bootstrap reads outside bootstrap_settings:\n%s\n' "${FS_READS:-none}" >> "$E2E_ARTIFACT"
e2e_expect_equal 0 "$FS_READS_RC" "check exit status on the planted copy"
e2e_expect_equal "bin/_flow_factory_planted.py:8 flow.factory.bootstrap.commands
bin/_flow_factory_planted.py:12 bootstrap" "$FS_READS" "bootstrap reads outside bootstrap_settings in the planted copy"
cd "$REPO_ROOT" || exit 1
