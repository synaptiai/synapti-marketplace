# shellcheck shell=bash
# The factory's spec approval in `next` (phase 1d, #357; design-step D-07,
# D-09, D-12, D-17, D-18, D-19, D-29, D-34): the four 1d facts
# (spec_approval_required, spec_change_needs_approval,
# approval_matches_current, spec_rounds_exhausted) and the new
# build_criteria_changed, the effects of rows 13, 14, 15, 15s, 16, 17, 19,
# 20, 20b, 20c and 52s, the step that re-hashes the spec after a review,
# rework or resolve stage, and the spec item `next --executor interactive`
# prints. Every scenario runs `next` through the test entry point (E, fe_e)
# with a seam that sets the facts of later phases false (or true where the
# scenario says), and raises its event as the engine's own rules do: a stage
# result is the job's current directive, its result file and a stored
# J/pending event, written by hand as e2e-factory-engine.test.sh's en_seed
# writes them; a person event is stored by the person subcommand from
# fe_person_terminal, by a trusted comment the gh stand-in's world holds, or
# written by hand. No scenario starts a worker except SP-20C's last pass.
#
# Ways it can be wrong, written down before the checks:
#   SP-F1  the hash covers the whole journal file, the working tree, or
#          lines it should keep (a later capture-like line), or misses the
#          Design section (risk row 3: SP-HASH1..4)
#   SP-F2  an approval of an old hash, of a hash whose notice was never
#          posted, or of a head that is not current releases the job (risk
#          row 4: SP-15S, SP-15X, SP-15P, SP-15H)
#   SP-F3  the round limit is off by one or not read from settings (risk
#          row 6: SP-16, SP-17)
#   SP-F4  a build that changed an approved spec parks with no notice, no
#          goal_freeze or the old spec_commit (SP-20B), or a build that
#          changed the criteria goes to open_pr with criteria never judged
#          (SP-20C), or the judged-criteria line names the new commit
#   SP-F5  goal_freeze is read from the clone (its HEAD or its object
#          store), which a left process can write (SP-20)
#   SP-F6  the spec hash after a review or rework that an earlier row
#          outranked is lost, or the approved hash is overwritten (SP-29,
#          SP-40, SP-20R)
#   SP-F7  criteria_unjudged is cleared or overwritten by a later build
#          (SP-20F)
#   SP-F8  the notice is cut by the outbox, its block can be closed by the
#          spec text, or its code block does not render (SP-NOTICE..5)
#   SP-F9  a comment approval posted before the notice, or by an author
#          without write access, counts (SP-15C, SP-15U)
#   SP-F10 the redraft form the notice gives does not reach the spec worker
#          (SP-15S)
#   SP-F11 an answer to an earlier round's spec question (SPEC-<issue>-<k>
#          with k not spec_round + 1) redrafts again, from a terminal or a
#          comment (SP-15R)
#
# Expected values come from the transitions rows and the design-step
# decisions named beside each scenario; every spec hash is the sha256 of a
# D-07 text written by hand in the scenario, computed with shasum, never by
# the engine.
#
# SP_ONLY="<id> <id> ..." runs only those scenarios; an id that names no
# scenario fails the file.

{ [ -n "${REPO_ROOT:-}" ] && declare -F _flow_assert_fail >/dev/null \
    && source "$REPO_ROOT/plugins/flow/tests/lib/e2e.sh"; } || {
  printf '%s\n' "cannot load tests/lib/e2e.sh; run this file with plugins/flow/tests/run.sh" >&2
  return 1 2>/dev/null; exit 1
}
# shellcheck source=lib/factory-e2e.sh
source "$REPO_ROOT/plugins/flow/tests/lib/factory-e2e.sh"

# SP_ONLY="<id> <id> ..." runs only those scenarios; an id that names no
# scenario fails the file.
_sp_ran=" "
sp_run() {
  [ -z "${SP_ONLY:-}" ] || case " $SP_ONLY " in *" $1 "*) ;; *) return 1 ;; esac
  _sp_ran="$_sp_ran$1 "
}

# ---------------------------------------------------------------- helpers

SP_KEY=issue-7-j1
SP_JOURNAL=.decisions/issue-7.md
SP_GOAL=.flow/goals/issue-7-f2.goal.yaml
SP_MARK="<!-- flow-factory job=$SP_KEY -->"
SP_SPEC="Port is read from settings."
SP_CRIT="- [ ] alpha works"
SP_DES="Read the port in config.py."
SP_TERM='{"unvouched_session_action": false}'

# sp_mask_ids — in the scenario's artifact, each distinct sha256 (64 hex),
# then each distinct git object id (40 hex), written as <sha256 #k> or
# <id #k>: commit ids hold the commit's time (as sg_mask_ids does). The
# first 12 hex of each id found, which the notices and status lines print,
# become <id #k 12> (and <sha256 #k 12>) too.
sp_mask_ids() {
  [ -n "${E2E_ARTIFACT:-}" ] && [ -f "$E2E_ARTIFACT" ] || return 0
  perl -0777 -pi -e 'my (%m, %p, $k, $j);
    for my $h (/(?<![0-9a-f])([0-9a-f]{64})(?![0-9a-f])/g) { next if $m{$h}; $m{$h} = "<sha256 #" . ++$k . ">"; $p{substr($h, 0, 12)} //= "<sha256 #$k 12>"; }
    for my $h (/(?<![0-9a-f])([0-9a-f]{40})(?![0-9a-f])/g) { next if $m{$h}; $m{$h} = "<id #" . ++$j . ">"; $p{substr($h, 0, 12)} //= "<id #$j 12>"; }
    s/(?<![0-9a-f])([0-9a-f]{64}|[0-9a-f]{40})(?![0-9a-f])/$m{$1}/ge;
    s/(?<![0-9a-f])([0-9a-f]{12})(?![0-9a-f])/exists $p{$1} ? $p{$1} : $1/ge;' "$E2E_ARTIFACT"
}
sp_new() { sp_mask_ids; fe_new "$1"; }

# sp_sha — the sha256 of stdin (shasum, or sha256sum on Linux).
sp_sha() { { shasum -a 256 2>/dev/null || sha256sum; } | cut -c1-64; }
# sp_hash <spec> <criteria> <design> — the sha256 of the D-07 text of three
# marked sections with these bodies (design-step D-07 step 5), written by
# hand: each heading, a line end, the body, a line end.
sp_hash() { printf '## Specification\n%s\n## Factory criteria\n%s\n## Design\n%s\n' "$1" "$2" "$3" | sp_sha; }

sp_settings() {
  local f="$E2E_HOME/.claude/settings.flow.json" cur='{}'
  [ -f "$f" ] && cur=$(cat "$f")
  e2e_user_settings "$(printf '%s' "$cur" | jq -c "$1")"
}

# sp_base <state> [job edits] — the scratch main checkout, a probe record,
# the factory enabled with a sync every pass, a gh world with issue 7, job
# issue-7-j1 in <state> (vouched, intake risk low, then the edits) and its
# clone. The seam sets every fact of a later phase false. Sets SP_F, SP_J,
# SP_WT and SP_FIX.
sp_base() {
  e2e_repo main
  fe_record
  fe_enable
  sp_settings '.flow.factory.syncIntervalSeconds = 0'
  fe_world_new flow-e2e-engine flow-e2e/scratch
  fe_gh --version 'gh version 2.101.0 (2026-09-15)'
  fe_world_issue 7 "Add a port setting" "The service needs a port setting."
  fe_job 7 "$1" "d['vouch_at'] = '2026-11-16T00:00:00Z'
d['intake'] = {'risk': 'low', 'surfaces': [], 'scope': 's'}
${2:-}"
  fe_job_clone 7
  SP_F=$(fe_factory_dir); SP_J="$SP_F/jobs/issue-7"
  SP_WT=$(jq -r .worktree "$SP_J/job.json")
  # The prelaunch and pre-push checks are given as passing (design-step
  # E-19): these jobs have a clone but no origin to fetch the base from.
  printf '%s\n' '{"default_unbuilt": false, "built_inputs": {"prelaunch_protected_failed": false}, "derived_inputs": {"prepush_fails": false}}' > "$E2E_DIR/seam.json"
  SP_FIX="$E2E_DIR/seam.json"
}

# sp_job <python statements> — edit job.json (the dict d).
sp_job() {
  _fe_in_scratch "$(fe_python)" -I - "$SP_J/job.json" "$1" <<'PY' || _e2e_result fail "sp_job: $1"
import json, os, sys
p, edits = sys.argv[1:3]
d = json.load(open(p, encoding="utf-8"))
exec(edits)
with open(p + ".t", "w", encoding="utf-8") as f:
    json.dump(d, f, indent=1)
    f.write("\n")
os.replace(p + ".t", p)
PY
  printf 'job.json edited by: %s\n' "$1" | _e2e_art
}

sp_git() { _fe_in_scratch git -C "$SP_WT" "$@"; }
sp_head() { sp_git rev-parse HEAD; }

# sp_journal <spec> <criteria> <design> [lines before the first heading] —
# the job's journal in the clone with the three sections, each marked for
# the job.
sp_journal() {
  mkdir -p "$SP_WT/.decisions"
  printf '%s# Issue 7\n\n## Specification\n\n%s\n%s\n\n## Factory criteria\n\n%s\n%s\n\n## Design\n\n%s\n%s\n' \
    "${4:-}" "$SP_MARK" "$1" "$SP_MARK" "$2" "$SP_MARK" "$3" > "$SP_WT/$SP_JOURNAL"
}
# sp_commit <message> — commit everything in the clone.
sp_commit() {
  _fe_in_scratch sh -c 'cd "$1" && git add -A && git -c commit.gpgsign=false commit -q --allow-empty -m "$2"' _ "$SP_WT" "$1" \
    || _e2e_result fail "sp_commit: $1"
  printf 'clone commit: %s\n' "$1" | _e2e_art
}
# sp_spec_commit <spec> <criteria> <design> — sp_journal, then a commit.
sp_spec_commit() { sp_journal "$@"; sp_commit "journal"; }
# sp_goal_commit <status> — the job's goal file in the clone with that
# lifecycle status, committed.
sp_goal_commit() {
  fe_write_goal "$SP_WT/$SP_GOAL" issue-7-f2 feature/issue-7-x-2 "$1"
  sp_commit "goal $1"
}
# sp_goal_sha <commit> — the sha256 of the goal blob at that commit.
sp_goal_sha() { sp_git show "$1:$SP_GOAL" | sp_sha; }

# sp_risk <check> — J/spec/risk.json as the launcher's spec check writes it.
sp_risk() {
  mkdir -p "$SP_J/spec"
  printf '{"check": "%s", "intake": "low"}\n' "$1" > "$SP_J/spec/risk.json"
}

# sp_pend <seq> <event> <args json> [facts json] [channel] — a stored event
# of job 7 written as the person subcommands and the launcher store them.
sp_pend() {
  mkdir -p "$SP_J/pending"
  jq -n --arg e "$2" --argjson a "$3" --argjson f "${4:-$SP_TERM}" --arg c "${5:-terminal}" '{event: $e, args: $a,
    channel: $c, caller: {pid: 4242, start: "Mon Nov 16 00:00:00 2026", ancestry: [4242, 1]}, facts: $f,
    raised_at: "2026-11-16T00:00:00Z"}' > "$SP_J/pending/$(printf '%020d' "$1")-$2.json"
}

# sp_event <stage> [result fields json] [k] — the stage's directive
# issue-7-j1-<stage>-<k> as the job's current one, its result (outcome
# completed, event stage_succeeded, then the given fields) and the stored
# stage_succeeded event.
sp_event() {
  local did="$SP_KEY-$1-${3:-1}"
  fe_directive "$did"
  sp_job "d['directive'] = '$did'; d['holds_slot'] = True"
  mkdir -p "$SP_J/results"
  jq -n --arg d "$did" --argjson x "${2:-"{}"}" '{directive: $d, outcome: "completed",
    written_at: "2026-11-16T00:00:00Z", event: "stage_succeeded", session_id: null, num_turns: null,
    api_error_status: null, is_error: null, permission_denials: null, terminal_reason: null,
    charged_usd: null, charge_basis: null, total_cost_usd: null, since_last_usd: null} + $x' \
    > "$SP_J/results/$did.json"
  sp_pend 1 stage_succeeded "{\"directive\": \"$did\"}" '{}' launcher
}

# sp_verdict <commit> <criteria commit> <criteria_changed> [goal sha256] —
# a build result's verdict object (design-step D-28's eight fields): PASS,
# the verdict commit, the goal sha256 the launcher computed (by default the
# sha256 of the goal blob at that commit), the criteria commit.
sp_verdict() {
  local s="${4:-$(sp_goal_sha "$1")}"
  jq -cn --arg v "$1" --arg c "$2" --argjson ch "$3" --arg s "$s" '{verdict: {overall: "PASS", detail: "",
    charged_usd: null, criteria_changed: $ch, criteria_commit: $c, judged_head: $c, commit: $v,
    goal_sha256: $s}}'
}

sp_next() { fe_e "${1:-$SP_FIX}" next --executor headless; }
# sp_posting <stage> — what a review or rework result that reaches a posting
# row needs (plan W5-1, design-step F-12): PR 12 in the world and on the
# job, a local bare origin for the push, and the engine copies of the
# stage's out files as check_review_out leaves them under J/review/<did>/
# (cycle 1, nothing found or resolved); for a review also the launch's
# J/round-0/route.env, as route_env_text writes it, for its ledger entry.
sp_posting() {
  local d="$SP_J/review/$SP_KEY-$1-1"
  sp_job "d['pr'] = 12"
  fe_world_pull 12 feature/issue-7-x-2 flow-e2e-engine write "Closes #7"
  fe_origin_local
  mkdir -p "$d"
  if [ "$1" = review ]; then
    printf 'The review.\n<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[] -->\n' > "$d/review-body.md"
    printf 'Resolution.\n<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[] ESCALATED:[] DISPUTED:[] -->\n' > "$d/resolution-marker.md"
    mkdir -p "$SP_J/round-0"
    printf 'ROUTE_RISK=low\nROUTE_SURFACES=\nROUTE_CATEGORIES=\nSECURITY_RUNS=1\nINTEGRATION=off\nCRITIC=off\nROUTE_HEAD=%s\nROUTE_BASIS=gate_record\n' "$(sp_head)" > "$SP_J/round-0/route.env"
  else
    printf 'Fixed.\n<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[] ESCALATED:[] DISPUTED:[] -->\n' > "$d/resolution.md"
  fi
}
sp_jq() { jq -r "$1" "$SP_J/job.json" 2>/dev/null; }
sp_rows() { jq -r 'select(.type == "transition") | .row' "$SP_J/events.jsonl" 2>/dev/null | tr '\n' ' ' | sed 's/ $//'; }
sp_line() { jq -c --arg r "$1" 'select(.type == "transition" and .row == $r)' "$SP_J/events.jsonl" 2>/dev/null | tail -n 1; }
# sp_notices <row> — the number of comment items the outbox holds for the row.
sp_notices() { cat "$SP_J/outbox/"*.json 2>/dev/null | jq -r --arg r "$1" 'select(.row == $r and .kind == "comment") | .id' | grep -c .; }
# sp_notice_file <row> — the body file of the last comment item for the row.
sp_notice_file() {
  local b
  b=$(cat "$SP_J/outbox/"*.json 2>/dev/null | jq -r --arg r "$1" 'select(.row == $r and .kind == "comment") | .body_file' | sort | tail -n 1)
  [ -n "$b" ] && printf '%s/outbox/%s' "$SP_J" "$b"
}
sp_has() { grep -qF -- "$2" "$1" 2>/dev/null && echo yes || echo no; }

# sp_parked [job edits] — the job parked in needs_spec_approval on the
# journal with the default sections at HEAD (hash SP_H1, commit SP_C1):
# spec_hash and spec_commit recorded, resume_state build, spec_round 0, and
# effective risk high (intake high).
sp_parked() {
  sp_base needs_spec_approval "d['resume_state'] = 'build'; d['spec_round'] = 0
d['intake']['risk'] = 'high'
d['spec_risk'] = {'intake': 'high', 'check': 'normal', 'effective': 'high'}
${1:-}"
  sp_spec_commit "$SP_SPEC" "$SP_CRIT" "$SP_DES"
  SP_C1=$(sp_head)
  SP_H1=$(sp_hash "$SP_SPEC" "$SP_CRIT" "$SP_DES")
  sp_job "d['spec_hash'] = '$SP_H1'; d['spec_commit'] = '$SP_C1'; d['spec_file'] = '$SP_JOURNAL'"
}

# sp_built [job edits] — the job in build on the default sections at HEAD
# (SP_H1 at SP_C1), spec_risk normal and no approval.
sp_built() {
  sp_base build "d['build_started'] = True
d['spec_risk'] = {'intake': 'low', 'check': 'normal', 'effective': 'normal'}
${1:-}"
  sp_spec_commit "$SP_SPEC" "$SP_CRIT" "$SP_DES"
  SP_C1=$(sp_head)
  SP_H1=$(sp_hash "$SP_SPEC" "$SP_CRIT" "$SP_DES")
  sp_job "d['spec_hash'] = '$SP_H1'; d['spec_commit'] = '$SP_C1'; d['spec_file'] = '$SP_JOURNAL'"
}

# sp_fill <spec_hash> <qid> <spec_commit> <criteria line> <block file> — the
# notice as the template's layout gives it (design-step D-19), filled by
# hand: each placeholder replaced, a line that only a placeholder emptied
# left out, and the block (already cleaned by hand) put in last.
sp_fill() {
  "$(fe_python)" -I - "$E2E_ACTIVE_PLUGIN/templates/factory/spec-approval.comment.md" "$1" "$2" "$3" "$4" "$5" \
    "$SP_KEY" "$SP_JOURNAL" <<'PY'
import sys
tpl, h, qid, commit, crit, block, key, spec_file = sys.argv[1:9]
tpl = open(tpl, encoding="utf-8").read()
block = open(block, encoding="utf-8").read()
fills = {"{spec_hash12}": h[:12], "{spec_hash}": h, "{qid}": qid, "{job_key}": key, "{spec_file}": spec_file,
         "{spec_commit12}": commit[:12], "{criteria_line}": crit}
out = []
for line in tpl.split("\n"):
    f = line
    for k, v in fills.items():
        f = f.replace(k, v)
    if f.strip() == "" and line.strip() != "":
        continue
    out.append(f)
sys.stdout.write("\n".join(out).replace("{spec_block}", block))
PY
}

# sp_pad <n> — n characters of lines of the letter a (99 and a line end
# each), the last line not empty and with no line end.
sp_pad() {
  "$(fe_python)" -I -c 'import sys
m, r = divmod(int(sys.argv[1]), 100)
if r == 0:
    m, r = m - 1, 100
sys.stdout.write(("a" * 99 + "\n") * m + "a" * r)' "$1"
}

# ---------------------------------------------------------------- SP-13
if sp_run SP-13; then
_flow_test_begin "row 13 records the spec (SP-13)"
sp_new sp-13-low-normal
# Source: T:13 (spec, stage_succeeded, spec_approval_required false -> build;
# "record spec_commit and spec_hash", "set build_started"); D-07 (hash at
# HEAD); D-17 (spec_risk {intake, check, effective}); plan W3-2 step 1
# (spec_record removes J/in-copies/spec-change.md).
e2e_describe "spec stage_succeeded, intake risk low, risk.json check normal, an old in-copies/spec-change.md"
sp_base spec
mkdir -p "$SP_J/in-copies"
printf 'an old change request\n' > "$SP_J/in-copies/spec-change.md"
sp_spec_commit "$SP_SPEC" "$SP_CRIT" "$SP_DES"
sp_risk normal
sp_event spec
sp_next
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal 13 "$(sp_rows)" "rows"
e2e_expect_equal build "$(sp_jq .state)" "state"
e2e_expect_equal "$(sp_head)" "$(sp_jq .spec_commit)" "spec_commit is the clone's HEAD"
e2e_expect_equal "$(sp_hash "$SP_SPEC" "$SP_CRIT" "$SP_DES")" "$(sp_jq .spec_hash)" "spec_hash is the sha256 of the hand-made D-07 text"
e2e_expect_equal '{"check":"normal","effective":"normal","intake":"low"}' "$(jq -cS .spec_risk "$SP_J/job.json")" "spec_risk"
e2e_expect_equal "$SP_JOURNAL" "$(sp_jq .spec_file)" "spec_file"
e2e_expect_equal true "$(sp_jq .build_started)" "build_started"
e2e_expect_equal no "$([ -e "$SP_J/in-copies/spec-change.md" ] && echo yes || echo no)" "in-copies/spec-change.md removed"
fe_art_state 7
fi

# ---------------------------------------------------------------- SP-14
if sp_run SP-14; then
_flow_test_begin "row 14 parks the spec with a notice (SP-14)"
sp_new sp-14-intake-high
# Source: T:14 (spec_approval_required true -> needs_spec_approval,
# resume_state build; "record spec_commit and spec_hash", "post the
# spec-approval notice"); D-17 (intake high); D-19 (the notice holds the full
# hash and SPEC-<issue>-<spec_round + 1>, the spec module's question_id).
e2e_describe "spec stage_succeeded, intake risk high, risk.json check normal"
sp_base spec "d['intake']['risk'] = 'high'"
sp_spec_commit "$SP_SPEC" "$SP_CRIT" "$SP_DES"
sp_risk normal
sp_event spec
sp_next
SP_H=$(sp_hash "$SP_SPEC" "$SP_CRIT" "$SP_DES")
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal 14 "$(sp_rows)" "rows"
e2e_expect_equal "needs_spec_approval build" "$(sp_jq '"\(.state) \(.resume_state)"')" "state and resume_state"
e2e_expect_equal "$SP_H" "$(sp_jq .spec_hash)" "spec_hash"
e2e_expect_equal '{"check":"normal","effective":"high","intake":"high"}' "$(jq -cS .spec_risk "$SP_J/job.json")" "spec_risk"
e2e_expect_equal 1 "$(sp_notices 14)" "one notice for row 14"
SP_NF=$(sp_notice_file 14)
e2e_expect_equal yes "$(sp_has "$SP_NF" "$SP_H")" "the notice holds the full hash"
e2e_expect_equal yes "$(sp_has "$SP_NF" "SPEC-7-1")" "the notice holds SPEC-7-1"
fe_art_state 7
fi

# ---------------------------------------------------------------- SP-NOCLONE
if sp_run SP-NOCLONE; then
_flow_test_begin "a spec effect with no job clone fails the decision, not the pass (SP-NOCLONE)"
sp_new sp-noclone-52s
# Source: next's apply (an effect that cannot run is EFFECT_FAILED, nothing
# of the decision is kept, and the pass goes on); T:52s's spec_rehash reads
# the clone (design-step D-07).
e2e_describe "needs_spec_approval at H1, github_change (foreign_head_change), the job clone moved away"
sp_parked "d['pending_changes'] = ['foreign_head_change']"
mv "$SP_WT" "$SP_WT.moved"
sp_next
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal 1 "$(printf '%s\n' "$E2E_OUT" | grep -c 'EFFECT_FAILED job=issue-7-j1 row=52s job_clone_missing')" "the EFFECT_FAILED line"
e2e_expect_equal "needs_spec_approval $SP_H1 " "$(sp_jq .state) $(sp_jq .spec_hash) $(sp_rows)" "nothing of the decision kept"
e2e_expect_equal 0 "$(cat "$SP_J/outbox/"*.json 2>/dev/null | grep -c .)" "no outbox item"
e2e_expect_equal 1 "$(printf '%s' "$E2E_OUT" | tail -n 1 | grep -cE '^(wait|idle|done)$')" "the pass ends with its last word"
mv "$SP_WT.moved" "$SP_WT"
fe_art_state 7
fi

# ---------------------------------------------------------------- SP-RISK1
if sp_run SP-RISK1; then
_flow_test_begin "the risk check's result decides the approval (SP-RISK1)"
for SP_HALF in high unknown missing; do
sp_new "sp-risk1-$SP_HALF"
# Source: D-17 (spec_approval_required: RISK=high or RISK=unknown; the fact
# reads J/spec/risk.json, and a missing file gives no value, so the event is
# not decided and waits).
e2e_describe "spec stage_succeeded, intake risk low; J/spec/risk.json: $SP_HALF"
sp_base spec
sp_spec_commit "$SP_SPEC" "$SP_CRIT" "$SP_DES"
[ "$SP_HALF" = missing ] || sp_risk "$SP_HALF"
sp_event spec
sp_next
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
if [ "$SP_HALF" = missing ]; then
  e2e_expect_equal "" "$(sp_rows)" "no transition"
  e2e_expect_equal spec "$(sp_jq .state)" "state"
  e2e_expect_equal 1 "$(find "$SP_J/pending" -name '*-stage_succeeded.json' | wc -l | tr -d ' ')" "the event still waits"
  e2e_expect_equal 1 "$(printf '%s\n' "$E2E_OUT" | grep -c 'fact=spec_approval_required')" "a status line names spec_approval_required"
else
  e2e_expect_equal 14 "$(sp_rows)" "rows"
  e2e_expect_equal needs_spec_approval "$(sp_jq .state)" "state"
  e2e_expect_equal high "$(sp_jq .spec_risk.effective)" "spec_risk.effective"
fi
fe_art_state 7
done
fi

# ---------------------------------------------------------------- SP-RISK2
if sp_run SP-RISK2; then
_flow_test_begin "specApproval all parks every spec (SP-RISK2)"
sp_new sp-risk2-all
# Source: D-09, D-17 (specApproval 'all').
e2e_describe "flow.factory.specApproval all; intake low, check normal"
sp_base spec
sp_settings '.flow.factory.specApproval = "all"'
sp_spec_commit "$SP_SPEC" "$SP_CRIT" "$SP_DES"
sp_risk normal
sp_event spec
sp_next
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal 14 "$(sp_rows)" "rows"
e2e_expect_equal needs_spec_approval "$(sp_jq .state)" "state"
fe_art_state 7
fi

# ---------------------------------------------------------------- SP-15
if sp_run SP-15; then
_flow_test_begin "a terminal approval of the current hash releases the job (SP-15)"
sp_new sp-15-terminal
# Source: T:15 (approval_matches_current true -> resume_state; "record the
# approval with its channel", "set build_started when resume_state is
# build"); D-18 (12 hex digits name the hash).
e2e_describe "needs_spec_approval at hash H1; flow-factory.sh approve-spec issue-7-j1 --spec-hash <12 hex of H1> from a terminal"
sp_parked
fe_person_terminal "$SP_KEY" "$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh" approve-spec "$SP_KEY" --spec-hash "${SP_H1:0:12}"
e2e_expect_equal 0 "$E2E_RC" "approve-spec exit status ($E2E_OUT)"
sp_next
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal 15 "$(sp_rows)" "rows"
e2e_expect_equal build "$(sp_jq .state)" "state"
e2e_expect_equal "terminal ${SP_H1:0:12}" "$(sp_jq '"\(.spec_approval.channel) \(.spec_approval.spec_hash)"')" "spec_approval channel and hash"
e2e_expect_equal true "$(sp_jq .build_started)" "build_started"
fe_art_state 7
fi

# ---------------------------------------------------------------- SP-15C, SP-15U
if sp_run SP-15C; then
_flow_test_begin "a trusted approve-spec comment after the notice counts (SP-15C)"
for SP_HALF in after before; do
sp_new "sp-15c-$SP_HALF"
# Source: D-18 (a trusted /flow-factory approve-spec comment counts only when
# posted after the newest engine marker, the floor of
# _flow_factory_commands.py); T:15.
e2e_describe "needs_spec_approval at H1; an engine marker comment at 02:00; maintainer (write) comments /flow-factory approve-spec <12 hex of H1> at $( [ "$SP_HALF" = after ] && echo 02:10 || echo 01:50)"
sp_parked
fe_world_comment 7 101 flow-e2e-engine write 2026-11-16T02:00:00Z "<!-- FLOW_FACTORY job=$SP_KEY event=$SP_KEY-14-9 -->
The spec notice."
if [ "$SP_HALF" = after ]; then SP_AT=2026-11-16T02:10:00Z; else SP_AT=2026-11-16T01:50:00Z; fi
fe_world_comment 7 102 maintainer write "$SP_AT" "/flow-factory approve-spec ${SP_H1:0:12}"
sp_next
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
if [ "$SP_HALF" = after ]; then
  e2e_expect_equal 15 "$(sp_rows)" "rows"
  e2e_expect_equal build "$(sp_jq .state)" "state"
  e2e_expect_equal comment:102 "$(sp_jq .spec_approval.channel)" "spec_approval.channel"
else
  e2e_expect_equal "" "$(sp_rows)" "no transition"
  e2e_expect_equal needs_spec_approval "$(sp_jq .state)" "state"
fi
fe_art_state 7
done
fi
if sp_run SP-15U; then
_flow_test_begin "an approve-spec comment from an author without write access does not count (SP-15U)"
sp_new sp-15u-untrusted
# Source: D-18 (a trusted comment); design person_channels L54.
e2e_describe "as SP-15C after, but the comment is by outsider (read)"
sp_parked
fe_world_comment 7 101 flow-e2e-engine write 2026-11-16T02:00:00Z "<!-- FLOW_FACTORY job=$SP_KEY event=$SP_KEY-14-9 -->
The spec notice."
fe_world_comment 7 102 outsider read 2026-11-16T02:10:00Z "/flow-factory approve-spec ${SP_H1:0:12}"
sp_next
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal "" "$(sp_rows)" "no transition"
e2e_expect_equal needs_spec_approval "$(sp_jq .state)" "state"
fe_art_state 7
fi

# ---------------------------------------------------------------- SP-15S
if sp_run SP-15S; then
_flow_test_begin "a redraft in the notice's form reaches the spec worker; an old hash is refused (SP-15S)"
sp_new sp-15s-redraft
# Source: T:14, T:16 ("spec_round += 1", "pass the change request to the spec
# worker"), T:15s (refused_reason spec_hash_old); D-19 (the notice gives the
# redraft command); the comment parser (_flow_factory_commands.FORMS: an
# answer's text is the rest of line 1); person module HEX (12 to 64 hex).
e2e_describe "spec at H1 with intake high parks (row 14); the notice's redraft form with the text 'add X' on line 1 moves it to spec (row 16); a second spec stage at H2 parks (row 14); approve-spec of H1 stays (15s); 11 hex of H2 is refused by the parser"
sp_base spec "d['intake']['risk'] = 'high'"
_fe_world "the stand-in stamps writes 02:00" '.now = "2026-11-16T02:00:00Z"'
sp_spec_commit "$SP_SPEC" "$SP_CRIT" "$SP_DES"
SP_H1=$(sp_hash "$SP_SPEC" "$SP_CRIT" "$SP_DES")
sp_risk normal
sp_event spec
sp_next
e2e_expect_equal "14 needs_spec_approval" "$(sp_rows) $(sp_jq .state)" "pass 1: row 14"
SP_NF=$(sp_notice_file 14)
SP_FORM='`/flow-factory answer SPEC-7-1 1 <the change you want>`'
e2e_expect_equal yes "$(sp_has "$SP_NF" "$SP_FORM")" "the notice gives the redraft form with the change on line 1"
fe_world_comment 7 103 maintainer write 2026-11-16T02:10:00Z "/flow-factory answer SPEC-7-1 1 add X"
sp_next
e2e_expect_equal 0 "$E2E_RC" "pass 2 exit status ($E2E_ERR)"
e2e_expect_equal "14 16" "$(sp_rows)" "pass 2: row 16"
e2e_expect_equal "spec 1" "$(sp_jq '"\(.state) \(.spec_round)"')" "state and spec_round"
e2e_expect_equal "<<<UNTRUSTED_ISSUE_SPEC_CHANGE>>>
> add X
<<<END_UNTRUSTED_ISSUE_SPEC_CHANGE>>>" "$(cat "$SP_J/in-copies/spec-change.md" 2>/dev/null)" "in-copies/spec-change.md holds the quoted change"
SP_D2="The port is read from settings, and X is added."
sp_spec_commit "$SP_D2" "$SP_CRIT" "$SP_DES"
SP_H2=$(sp_hash "$SP_D2" "$SP_CRIT" "$SP_DES")
sp_risk normal
sp_event spec '{}' 2
sp_next
e2e_expect_equal "14 16 14" "$(sp_rows)" "pass 3: row 14 again"
e2e_expect_equal "needs_spec_approval $SP_H2" "$(sp_jq '"\(.state) \(.spec_hash)"')" "parked at H2"
e2e_expect_equal no "$([ -e "$SP_J/in-copies/spec-change.md" ] && echo yes || echo no)" "spec-change.md removed by row 14"
e2e_expect_equal yes "$(sp_has "$(sp_notice_file 14)" "SPEC-7-2")" "the new notice asks SPEC-7-2"
sp_pend 5 person_approve_spec "{\"spec_hash\": \"${SP_H1:0:12}\"}"
sp_next
e2e_expect_equal "14 16 14 15s" "$(sp_rows)" "pass 4: row 15s"
e2e_expect_equal "needs_spec_approval spec_hash_old" "$(sp_jq .state) $(sp_line 15s | jq -r .fields.refused_reason)" "stays, refused spec_hash_old"
fe_person_terminal "$SP_KEY" "$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh" approve-spec "$SP_KEY" --spec-hash "${SP_H2:0:11}"
e2e_expect_equal 2 "$E2E_RC" "approve-spec with 11 hex digits exits 2"
fe_art_state 7
fi

# ---------------------------------------------------------------- SP-15R
if sp_run SP-15R; then
_flow_test_begin "an answer to an earlier round's spec question is refused on both paths and the job does not move (SP-15R)"
sp_new sp-15r-old-round
# Source: T:16 (person_answer in needs_spec_approval redrafts; spec_round
# += 1); D-19 (the notice names the question the person answers, and round
# k's notice asks SPEC-<issue>-<k>, the spec module's question_id with k =
# spec_round + 1); the lead's fix list of 2026-12-08, item 1 (an id whose
# round is not the job's current spec round is refused, with a reason, on
# the terminal and on the comment path; the old question file is marked
# answered when row 16 redrafts); T:67d (person_answer in spec with no held
# question stays, refused) and event_order (person events before stage
# results), so a second answer raised in the same round is refused in spec
# at the next pass, before the redrafted stage can park the job again).
e2e_describe "spec at H1 parks (row 14, SPEC-7-1); a comment answer and a terminal answer to SPEC-7-1, both raised before one pass, redraft once (row 16); the second spec stage parks at H2 (row 14, SPEC-7-2); then a terminal answer to SPEC-7-1 with 'stale' and a comment answer to SPEC-7-1 with 'stale too'"
sp_base spec "d['intake']['risk'] = 'high'"
_fe_world "the stand-in stamps writes 02:00" '.now = "2026-11-16T02:00:00Z"'
sp_spec_commit "$SP_SPEC" "$SP_CRIT" "$SP_DES"
sp_risk normal
sp_event spec
sp_next
fe_world_comment 7 103 maintainer write 2026-11-16T02:10:00Z "/flow-factory answer SPEC-7-1 1 add X"
fe_person_terminal "$SP_KEY" "$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh" answer SPEC-7-1 --choice 1 --text "add Y"
e2e_expect_equal "0 RAISED person_answer job=$SP_KEY" "$E2E_RC $(printf '%s\n' "$E2E_OUT" | tail -n 1)" "a second answer to SPEC-7-1 in round 1, from a terminal, before the pass: raised"
sp_next
e2e_expect_equal "14 16 spec 1" "$(sp_rows) $(sp_jq '"\(.state) \(.spec_round)"')" "pass 2: one row 16; the job moved, so its later event waits for the next pass"
SP_D2="The port is read from settings, and X is added."
sp_spec_commit "$SP_D2" "$SP_CRIT" "$SP_DES"
sp_risk normal
sp_event spec '{}' 2
sp_next
e2e_expect_equal "14 16 67d 14 needs_spec_approval 1" "$(sp_rows) $(sp_jq '"\(.state) \(.spec_round)"')" "pass 3: the second round-1 answer is applied first (person events come before stage results in event_order) and refused by row 67d in spec; then the stage parks at round 2"
e2e_expect_equal yes "$(sp_has "$(sp_notice_file 14)" "SPEC-7-2")" "the round-2 notice asks SPEC-7-2"
e2e_expect_equal "SPEC-7-1 16" "$(jq -r '"\(.id) \(.answered.row)"' "$SP_J/questions/SPEC-7-1.json" 2>/dev/null)" "SPEC-7-1's question file is marked answered by row 16"
fe_person_terminal "$SP_KEY" "$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh" answer SPEC-7-1 --choice 1 --text stale
e2e_expect_equal "3 ANSWER_REFUSED=spec_question_not_current job=$SP_KEY qid=SPEC-7-1 current=SPEC-7-2" "$E2E_RC $(printf '%s\n' "$E2E_OUT" | tail -n 1)" "the terminal answer to SPEC-7-1: exit status and last line"
e2e_expect_equal 0 "$(ls "$SP_J/pending" 2>/dev/null | grep -c person_answer)" "no person_answer stored"
fe_world_comment 7 104 maintainer write 2026-11-16T02:40:00Z "/flow-factory answer SPEC-7-1 1 stale too"
sp_next
e2e_expect_equal 0 "$E2E_RC" "the next pass's exit status ($E2E_ERR)"
e2e_expect_equal "14 16 67d 14 needs_spec_approval 1 absent" "$(sp_rows) $(sp_jq '"\(.state) \(.spec_round)"') $([ -e "$SP_J/in-copies/spec-change.md" ] && echo present || echo absent)" "the job does not move: no row 16, round 1, no change request"
SP_NOTE=$(cat "$SP_J/outbox/"*.json 2>/dev/null | jq -r 'select(.ref == 104 and .kind == "comment") | .body_file' | head -n 1)
e2e_expect_equal yes "$(sp_has "$SP_J/outbox/$SP_NOTE" "Job $SP_KEY waits for an answer to SPEC-7-2, not SPEC-7-1.")" "the comment gets a status note naming the current question"
fe_art_state 7
fi

# ---------------------------------------------------------------- SP-15H
if sp_run SP-15H; then
_flow_test_begin "a gate-origin approval must name the current head (SP-15H)"
for SP_HALF in other current; do
sp_new "sp-15h-$SP_HALF"
# Source: D-18 (when resume_state is gate, the event's head equals the
# clone's HEAD); T:15s (head_not_current); T:15.
e2e_describe "needs_spec_approval at H1, resume_state gate (set by hand); approve-spec names H1 and the $SP_HALF head"
sp_parked "d['resume_state'] = 'gate'"
if [ "$SP_HALF" = other ]; then SP_HD=$(printf 'c%.0s' $(seq 1 40)); else SP_HD=$(sp_head); fi
sp_pend 5 person_approve_spec "{\"spec_hash\": \"${SP_H1:0:12}\", \"head\": \"$SP_HD\"}"
sp_next
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
if [ "$SP_HALF" = other ]; then
  e2e_expect_equal "15s needs_spec_approval head_not_current" "$(sp_rows) $(sp_jq .state) $(sp_line 15s | jq -r .fields.refused_reason)" "row 15s, head_not_current"
else
  e2e_expect_equal "15 gate" "$(sp_rows) $(sp_jq .state)" "row 15 into gate"
fi
fe_art_state 7
done
fi

# ---------------------------------------------------------------- SP-15X
if sp_run SP-15X; then
_flow_test_begin "an approval of a hash whose notice was never posted is refused (SP-15X)"
sp_new sp-15x-no-notice
# Source: D-18 (the hash at HEAD must equal job.spec_hash, the hash whose
# notice was posted); T:15s.
e2e_describe "needs_spec_approval at H1 (notice posted for H1); the test commits a new spec text H2 at HEAD; approve-spec names all 64 hex of H2"
sp_parked
SP_D2="A spec no notice showed."
sp_spec_commit "$SP_D2" "$SP_CRIT" "$SP_DES"
SP_H2=$(sp_hash "$SP_D2" "$SP_CRIT" "$SP_DES")
sp_pend 5 person_approve_spec "{\"spec_hash\": \"$SP_H2\"}"
sp_next
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal "15s needs_spec_approval spec_hash_old" "$(sp_rows) $(sp_jq .state) $(sp_line 15s | jq -r .fields.refused_reason)" "row 15s, spec_hash_old"
fe_art_state 7
fi

# ---------------------------------------------------------------- SP-15P
if sp_run SP-15P; then
_flow_test_begin "an approval in the pass of a head move is checked at the moved head (SP-15P)"
sp_new sp-15p-moved
# Source: D-18 (the hash is computed at the clone's HEAD before any event of
# the pass is applied; event_order applies person_approve_spec before
# github_change); T:15s, T:52s.
e2e_describe "needs_spec_approval at H1; the test moves the job branch to a commit whose sections hash to H2; one pass holds approve-spec of H1 and a github_change (foreign_head_change)"
sp_parked "d['pending_changes'] = ['foreign_head_change']"
SP_D2="A spec pushed while the job was parked."
sp_spec_commit "$SP_D2" "$SP_CRIT" "$SP_DES"
SP_H2=$(sp_hash "$SP_D2" "$SP_CRIT" "$SP_DES")
sp_pend 5 person_approve_spec "{\"spec_hash\": \"${SP_H1:0:12}\"}"
sp_next
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal "15s 52s" "$(sp_rows)" "rows"
e2e_expect_equal "needs_spec_approval spec_hash_old" "$(sp_jq .state) $(sp_line 15s | jq -r .fields.refused_reason)" "stays, spec_hash_old"
e2e_expect_equal "$SP_H2" "$(sp_jq .spec_hash)" "row 52s recorded H2"
fe_art_state 7
fi

# ---------------------------------------------------------------- SP-19
if sp_run SP-19; then
_flow_test_begin "reject from needs_spec_approval (SP-19)"
sp_new sp-19-reject
# Source: T:19 (person_reject -> rejected; "close any PR through the outbox"
# only when the job has a PR; "keep branches").
e2e_describe "needs_spec_approval, no PR; flow-factory.sh reject issue-7-j1 from a terminal"
sp_parked
fe_person_terminal "$SP_KEY" "$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh" reject "$SP_KEY"
e2e_expect_equal 0 "$E2E_RC" "reject exit status ($E2E_OUT)"
sp_next
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal "19 rejected" "$(sp_rows) $(sp_jq .state)" "row 19"
e2e_expect_equal 0 "$(cat "$SP_J/outbox/"*.json 2>/dev/null | jq -r 'select(.kind == "pr_close") | .id' | grep -c .)" "no pr_close item"
fe_art_state 7
fi

# ---------------------------------------------------------------- SP-16, SP-17
if sp_run SP-16; then
_flow_test_begin "an answer to the spec question redrafts while rounds are left (SP-16)"
for SP_HALF in default-3 max-4; do
sp_new "sp-16-$SP_HALF"
# Source: T:16; D-09 (spec_rounds_exhausted: spec_round >= maxRounds,
# default 3).
e2e_describe "needs_spec_approval, spec_round $([ "$SP_HALF" = max-4 ] && echo '3, maxRounds 4' || echo '2, maxRounds unset'); the terminal answer SPEC-7-<spec_round + 1> --choice 1 with a change"
if [ "$SP_HALF" = max-4 ]; then
  sp_parked "d['spec_round'] = 3"
  sp_settings '.flow.factory.spec.maxRounds = 4'
  SP_WANT=4
else
  sp_parked "d['spec_round'] = 2"
  SP_WANT=3
fi
# The id is the one the round's notice gives, SPEC-<issue>-<spec_round + 1>
# (the spec module's question_id), raised by the terminal answer, which
# refuses any other round's id. Its question file is the one the notice step
# writes (job, id, text redraft, round), written here by hand as the job was
# parked by hand.
mkdir -p "$SP_J/questions"
jq -n --arg j "$SP_KEY" --arg q "SPEC-7-$SP_WANT" --argjson k "$SP_WANT" '{job: $j, id: $q, text: "redraft", round: $k}' \
  > "$SP_J/questions/SPEC-7-$SP_WANT.json"
fe_person_terminal "$SP_KEY" "$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh" answer "SPEC-7-$SP_WANT" --choice 1 --text "use port 9"
e2e_expect_equal "0 RAISED person_answer job=$SP_KEY" "$E2E_RC $(printf '%s\n' "$E2E_OUT" | tail -n 1)" "the terminal answer to SPEC-7-$SP_WANT: exit status and last line"
sp_next
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal "16 spec $SP_WANT" "$(sp_rows) $(sp_jq '"\(.state) \(.spec_round)"')" "row 16, spec_round"
e2e_expect_equal yes "$(sp_has "$SP_J/in-copies/spec-change.md" "> use port 9")" "the change request in in-copies"
fe_art_state 7
done
fi
if sp_run SP-17; then
_flow_test_begin "an answer at the round limit parks for a person (SP-17)"
sp_new sp-17-exhausted
# Source: T:17 (spec_rounds_exhausted true -> needs_human, reason
# spec_rounds_exhausted, blocked_stage spec); D-09.
e2e_describe "needs_spec_approval, spec_round 3, maxRounds unset (3); person_answer SPEC-7-4 1"
sp_parked "d['spec_round'] = 3"
sp_pend 5 person_answer '{"qid": "SPEC-7-4", "choice": 1, "text": "use port 9"}'
sp_next
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal "17 needs_human spec_rounds_exhausted spec" "$(sp_rows) $(sp_jq '"\(.state) \(.reason) \(.blocked_stage)"')" "row 17"
fe_art_state 7
fi

# ---------------------------------------------------------------- SP-52S
if sp_run SP-52S; then
_flow_test_begin "a head move while parked records the new hash and posts a new notice (SP-52S)"
sp_new sp-52s-head-move
# Source: T:52s (stay; "recompute spec_hash at the new head", "post a new
# spec-approval notice"); T:15s for the old hash after it.
e2e_describe "needs_spec_approval at H1; the test moves the job branch to a commit with new sections (H2); github_change with foreign_head_change; then approve-spec of H1"
sp_parked "d['pending_changes'] = ['foreign_head_change']"
SP_D2="A spec a push changed."
sp_spec_commit "$SP_D2" "$SP_CRIT" "$SP_DES"
SP_H2=$(sp_hash "$SP_D2" "$SP_CRIT" "$SP_DES")
sp_next
e2e_expect_equal 0 "$E2E_RC" "pass 1 exit status ($E2E_ERR)"
e2e_expect_equal "52s needs_spec_approval" "$(sp_rows) $(sp_jq .state)" "row 52s, stays"
e2e_expect_equal "$SP_H2 $(sp_head)" "$(sp_jq '"\(.spec_hash) \(.spec_commit)"')" "spec_hash and spec_commit at the new head"
e2e_expect_equal 1 "$(sp_notices 52s)" "a new notice"
e2e_expect_equal yes "$(sp_has "$(sp_notice_file 52s)" "$SP_H2")" "the notice names H2"
sp_pend 6 person_approve_spec "{\"spec_hash\": \"${SP_H1:0:12}\"}"
sp_next
e2e_expect_equal "52s 15s" "$(sp_rows)" "pass 2: row 15s"
fe_art_state 7
fi

# ---------------------------------------------------------------- SP-20
if sp_run SP-20; then
_flow_test_begin "row 20 freezes the goal from the build's verdict (SP-20)"
for SP_HALF in plain twin store; do
sp_new "sp-20-$SP_HALF"
# Source: T:20 ("record goal_freeze"); D-12 (goal_freeze {sha256:
# verdict.goal_sha256, commit: verdict.commit}, never read from the clone;
# J/verdict/pending.json removed when its commit is verdict.commit); D-28.
e2e_describe "build stage_succeeded, spec unchanged; verdict.commit V adds the achieved goal; J/verdict/pending.json names V; $SP_HALF"
sp_built
sp_goal_commit achieved
SP_V=$(sp_head)
SP_S=$(sp_goal_sha "$SP_V")
mkdir -p "$SP_J/verdict"
jq -n --arg v "$SP_V" --arg s "$SP_S" '{directive: "issue-7-j1-build-1", commit: $v, goal_sha256: $s}' > "$SP_J/verdict/pending.json"
SP_RES=$(sp_verdict "$SP_V" "$SP_C1" false "$SP_S")
case "$SP_HALF" in
  twin)
    # A commit a left process could add after the launcher finished.
    sp_goal_commit active ;;
  store)
    # The goal blob's loose object at V overwritten with other bytes.
    SP_BLOB=$(sp_git rev-parse "$SP_V:$SP_GOAL")
    SP_OBJ="$SP_WT/.git/objects/${SP_BLOB:0:2}/${SP_BLOB:2}"
    chmod u+w "$SP_OBJ"
    "$(fe_python)" -I -c 'import sys, zlib; b = b"planted\n"; open(sys.argv[1], "wb").write(zlib.compress(b"blob %d\0" % len(b) + b))' "$SP_OBJ"
    e2e_expect_equal "no" "$( [ "$(sp_git cat-file blob "$SP_BLOB" 2>/dev/null | sp_sha)" = "$SP_S" ] && echo yes || echo no)" "the store no longer gives the goal's bytes" ;;
esac
sp_event build "$SP_RES"
sp_next
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal "20 open_pr" "$(sp_rows) $(sp_jq .state)" "row 20"
e2e_expect_equal "{\"commit\":\"$SP_V\",\"sha256\":\"$SP_S\"}" "$(jq -cS .goal_freeze "$SP_J/job.json")" "goal_freeze from the verdict"
e2e_expect_equal null "$(sp_jq .spec_changed_unapproved)" "spec_changed_unapproved"
e2e_expect_equal no "$([ -e "$SP_J/verdict/pending.json" ] && echo yes || echo no)" "pending.json removed"
fe_art_state 7
done
fi

# ---------------------------------------------------------------- SP-20F
if sp_run SP-20F; then
_flow_test_begin "a build that changes the spec of a job that needs no approval discloses it (SP-20F)"
sp_new sp-20f-unapproved
# Source: T:20 ("when spec_hash changed with no approval required: record the
# new hash and set spec_changed_unapproved", "from build: record
# criteria_unjudged"); D-29; D-34 (criteria_unjudged set once, to the
# result's verdict.criteria_commit, kept by later builds; in the event's
# fields, which rebuild applies).
e2e_describe "normal-risk build adds '- [ ] beta works'; a second build leaves the criteria; a third adds '- [ ] gamma works'; then rebuild's field replay of the first row 20 line"
sp_built
SP_C2="$SP_CRIT
- [ ] beta works"
sp_spec_commit "$SP_SPEC" "$SP_C2" "$SP_DES"
sp_goal_commit achieved
SP_V=$(sp_head)
sp_event build "$(sp_verdict "$SP_V" "$SP_C1" true)"
sp_next
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal "20 open_pr" "$(sp_rows) $(sp_jq .state)" "build 1: row 20"
e2e_expect_equal "$(sp_hash "$SP_SPEC" "$SP_C2" "$SP_DES") $SP_V true" "$(sp_jq '"\(.spec_hash) \(.spec_commit) \(.spec_changed_unapproved)"')" "the new hash, its commit, spec_changed_unapproved"
e2e_expect_equal "$SP_C1 $SP_C1" "$(sp_jq .criteria_unjudged) $(sp_line 20 | jq -r .fields.criteria_unjudged)" "criteria_unjudged and the line's field"
SP_L1=$(sp_line 20)
# Build 2, seeded as row 46b would start it: the criteria items as row 20 recorded them.
sp_job "d['state'] = 'build'"
sp_goal_commit active
sp_goal_commit achieved
sp_event build "$(sp_verdict "$(sp_head)" "$SP_V" false)" 2
sp_next
e2e_expect_equal "20 20 $SP_C1" "$(sp_rows) $(sp_jq .criteria_unjudged)" "build 2: criteria_unjudged kept"
sp_job "d['state'] = 'build'"
SP_C3="$SP_C2
- [ ] gamma works"
SP_CC=$(sp_jq .spec_commit)
sp_spec_commit "$SP_SPEC" "$SP_C3" "$SP_DES"
sp_goal_commit achieved
sp_event build "$(sp_verdict "$(sp_head)" "$SP_CC" true)" 3
sp_next
e2e_expect_equal "20 20 20 $SP_C1" "$(sp_rows) $(sp_jq .criteria_unjudged)" "build 3: criteria_unjudged kept"
fe_py "import json, _flow_factory_person as P
job = {}
P._apply_fields(job, json.loads('''$SP_L1'''))
print(json.dumps({k: job.get(k) for k in ('criteria_unjudged', 'spec_hash', 'spec_commit', 'spec_changed_unapproved')}, sort_keys=True))"
e2e_expect_equal "{\"criteria_unjudged\": \"$SP_C1\", \"spec_changed_unapproved\": true, \"spec_commit\": \"$SP_V\", \"spec_hash\": \"$(sp_hash "$SP_SPEC" "$SP_C2" "$SP_DES")\"}" "$E2E_OUT" "rebuild's field replay keeps them ($E2E_ERR)"
fe_art_state 7
fi

# ---------------------------------------------------------------- SP-20R
if sp_run SP-20R; then
_flow_test_begin "the spec hash after a rework on a job that needs no approval (SP-20R)"
sp_new sp-20r-rework
# Source: D-29 (spec_rehash_after_stage after a review, rework or resolve
# stage_succeeded whose row is not 20b or 20c: a changed hash with no
# approval required is recorded with spec_commit, and
# spec_changed_unapproved set).
e2e_describe "normal-risk job in rework; the rework adds '- [ ] beta works' to ## Factory criteria"
sp_built "d['state'] = 'rework'"
SP_C2="$SP_CRIT
- [ ] beta works"
sp_spec_commit "$SP_SPEC" "$SP_C2" "$SP_DES"
# Row 30 pushes for real (plan W5-1, design-step E-12): a local bare origin,
# and the result's head is the clone's HEAD, as the launcher writes it; it
# then posts the rework's resolution marker on PR 12 (design-step F-12).
sp_posting rework
sp_event rework "{\"head\": \"$(sp_head)\"}"
sp_next
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal 1 "$(sp_rows | wc -w | tr -d ' ')" "one transition"
e2e_expect_equal "$(sp_head)" "$(_fe_in_scratch git --git-dir="$E2E_DIR/origin.git" rev-parse -q --verify refs/heads/feature/issue-7-x-2)" "the clone's HEAD pushed to the bare origin's job branch"
e2e_expect_equal no "$(sp_rows | tr ' ' '\n' | grep -x 20b >/dev/null && echo yes || echo no)" "not row 20b"
e2e_expect_equal "$(sp_hash "$SP_SPEC" "$SP_C2" "$SP_DES") $(sp_head) true" "$(sp_jq '"\(.spec_hash) \(.spec_commit) \(.spec_changed_unapproved)"')" "the new hash recorded, spec_changed_unapproved"
fe_art_state 7
fi

# ---------------------------------------------------------------- SP-29, SP-40
SP_APPROVED="d['spec_risk'] = {'intake': 'high', 'check': 'normal', 'effective': 'high'}
d['spec_approval'] = {'spec_hash': '000000000000', 'channel': 'terminal', 'at': '2026-11-16T00:00:00Z'}"
if sp_run SP-29; then
_flow_test_begin "an escalated review that changed an approved spec keeps the approved hash (SP-29)"
sp_new sp-29-escalated
# Source: T:29 (precedence 50 outranks 20b's 53); D-29 (the approved hash is
# kept; spec_changed_unapproved set).
e2e_describe "approved high-risk job in review; the review changes ## Specification; escalated true (seam)"
sp_built "d['state'] = 'review'
$SP_APPROVED"
SP_D2="A spec the review changed."
sp_spec_commit "$SP_D2" "$SP_CRIT" "$SP_DES"
printf '%s\n' '{"default_unbuilt": false, "built_inputs": {"prelaunch_protected_failed": false, "escalated": true, "head_moved": false, "ledger_passes": false, "unresolved_findings": false}, "derived_inputs": {"prepush_fails": false}}' > "$E2E_DIR/seam.json"
# Row 29 makes the stage's writes (plan W5-1, design-step F-12): the push of
# the result's head, and the review's two markers on PR 12.
sp_posting review
sp_event review "{\"head\": \"$(sp_head)\"}"
sp_next
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal "29 needs_human" "$(sp_rows) $(sp_jq .state)" "row 29"
e2e_expect_equal "review resolution" "$(jq -r '[.[].kind] | join(" ")' "$SP_J/round-0/ledger.json")" "row 29 posted the review's pair and recorded it"
e2e_expect_equal "$SP_H1 true" "$(sp_jq '"\(.spec_hash) \(.spec_changed_unapproved)"')" "the approved hash kept, spec_changed_unapproved"
fe_art_state 7
fi
if sp_run SP-40; then
_flow_test_begin "a rework that an outranking row parks keeps the approved hash (SP-40)"
sp_new sp-40-prepush
# Source: T:21f (prepush_protected_failed, precedence 44 outranks 20b's 53);
# D-29 (the approved hash is kept; spec_changed_unapproved set). Row 40 (a
# confirm-tier push) would now hold the push (design-step E-16), but the
# pre-push failure (21f, precedence 44) outranks it as it outranks 20b, and
# D-29 names 21f beside it, so the outranking row here is 21f.
e2e_describe "approved high-risk job in rework; the rework changes ## Factory criteria; the pre-push check fails (seam)"
sp_built "d['state'] = 'rework'
$SP_APPROVED"
SP_C2="$SP_CRIT
- [ ] beta works"
sp_spec_commit "$SP_SPEC" "$SP_C2" "$SP_DES"
printf '%s\n' '{"default_unbuilt": false, "derived_inputs": {"prepush_fails": true}, "built_inputs": {"prelaunch_protected_failed": false}}' > "$E2E_DIR/seam.json"
sp_event rework
sp_next
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal "21f needs_human" "$(sp_rows) $(sp_jq .state)" "row 21f"
e2e_expect_equal "$SP_H1 true" "$(sp_jq '"\(.spec_hash) \(.spec_changed_unapproved)"')" "the approved hash kept, spec_changed_unapproved"
fe_art_state 7
fi

# ---------------------------------------------------------------- SP-20B
if sp_run SP-20B; then
_flow_test_begin "a build that changed only the design of an approved spec parks with a notice (SP-20B)"
sp_new sp-20b-design
# Source: T:20b (resume_state open_pr from build; "from build: record
# goal_freeze", "record spec_commit with the new spec_hash", "post the
# spec-approval notice"); D-12; D-19 (the notice names the hash,
# SPEC-<issue>-<spec_round + 1> and the spec commit; the judged-criteria line only
# on row 20c); D-34.
e2e_describe "approved high-risk build, spec_round 1; the build changes only ## Design; verdict.criteria_changed false"
sp_built "d['spec_round'] = 1
$SP_APPROVED"
SP_D2="Read the port in settings.py."
sp_spec_commit "$SP_SPEC" "$SP_CRIT" "$SP_D2"
sp_goal_commit achieved
SP_V=$(sp_head)
SP_S=$(sp_goal_sha "$SP_V")
SP_H2=$(sp_hash "$SP_SPEC" "$SP_CRIT" "$SP_D2")
sp_event build "$(sp_verdict "$SP_V" "$SP_C1" false)"
sp_next
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal "20b needs_spec_approval open_pr" "$(sp_rows) $(sp_jq '"\(.state) \(.resume_state)"')" "row 20b"
e2e_expect_equal "{\"commit\":\"$SP_V\",\"sha256\":\"$SP_S\"}" "$(jq -cS .goal_freeze "$SP_J/job.json")" "goal_freeze"
e2e_expect_equal "$SP_H2 $SP_V null" "$(sp_jq '"\(.spec_hash) \(.spec_commit) \(.criteria_unjudged)"')" "spec_hash, spec_commit, criteria_unjudged"
e2e_expect_equal 1 "$(sp_notices 20b)" "one notice"
SP_NF=$(sp_notice_file 20b)
e2e_expect_equal "yes yes yes no" "$(sp_has "$SP_NF" "${SP_H2:0:12}") $(sp_has "$SP_NF" SPEC-7-2) $(sp_has "$SP_NF" "${SP_V:0:12}") $(sp_has "$SP_NF" 'judged against the criteria at')" "the notice: hash, SPEC-7-2, spec commit, no judged-criteria line"
fe_art_state 7
fi

# ---------------------------------------------------------------- SP-20C
if sp_run SP-20C; then
_flow_test_begin "a build that changed the criteria of an approved spec builds again after approval (SP-20C)"
for SP_HALF in main no-verdict late budget; do
sp_new "sp-20c-$SP_HALF"
# Source: T:20c (D-34: precedence 52, resume_state build, "fresh attempts",
# "from build: record goal_freeze", "record spec_commit with the new
# spec_hash", "post the spec-approval notice"); D-19 (the judged-criteria line
# names verdict.criteria_commit); T:15; next's directive kinds (cause_row
# first, start_mode fresh); D-34 (no verdict: false; the fact reads the
# items at HEAD, not verdict.criteria_changed); the budget pause
# (_flow_factory_jobs worker_budget_paused).
e2e_describe "approved high-risk build, attempt 2, spec_round 1, a build session recorded; $SP_HALF"
sp_built "d['spec_round'] = 1; d['attempt'] = 2
d['sessions'] = {'build': '00000000-0000-4000-8000-000000000007'}
$SP_APPROVED"
if [ "$SP_HALF" = late ]; then
  SP_D2="Read the port in settings.py."
  sp_spec_commit "$SP_SPEC" "$SP_CRIT" "$SP_D2"
  sp_goal_commit achieved
  SP_V=$(sp_head)
  SP_RES=$(sp_verdict "$SP_V" "$SP_C1" false)
  SP_C2="$SP_CRIT
- [ ] delta works"
  sp_spec_commit "$SP_SPEC" "$SP_C2" "$SP_D2"
  SP_H2=$(sp_hash "$SP_SPEC" "$SP_C2" "$SP_D2")
else
  SP_C2="$SP_CRIT
- [ ] gamma works"
  sp_spec_commit "$SP_SPEC" "$SP_C2" "$SP_DES"
  sp_goal_commit achieved
  SP_V=$(sp_head)
  SP_H2=$(sp_hash "$SP_SPEC" "$SP_C2" "$SP_DES")
  if [ "$SP_HALF" = no-verdict ]; then SP_RES='{}'; else SP_RES=$(sp_verdict "$SP_V" "$SP_C1" true); fi
fi
SP_S=$(sp_goal_sha "$SP_V")
sp_event build "$SP_RES"
sp_next
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
if [ "$SP_HALF" = no-verdict ]; then
  e2e_expect_equal "20b needs_spec_approval open_pr" "$(sp_rows) $(sp_jq '"\(.state) \(.resume_state)"')" "row 20b (no verdict object)"
  fe_art_state 7
  continue
fi
e2e_expect_equal "20c needs_spec_approval build 0" "$(sp_rows) $(sp_jq '"\(.state) \(.resume_state) \(.attempt)"')" "row 20c, resume_state build, fresh attempts"
e2e_expect_equal "$SP_H2 $(sp_head) null" "$(sp_jq '"\(.spec_hash) \(.spec_commit) \(.criteria_unjudged)"')" "spec_hash and spec_commit at HEAD, criteria_unjudged"
e2e_expect_equal "{\"commit\":\"$SP_V\",\"sha256\":\"$SP_S\"}" "$(jq -cS .goal_freeze "$SP_J/job.json")" "goal_freeze"
e2e_expect_equal 1 "$(sp_notices 20c)" "one notice"
SP_NF=$(sp_notice_file 20c)
e2e_expect_equal "yes yes yes" "$(sp_has "$SP_NF" "The build was judged against the criteria at ${SP_C1:0:12}.") $(sp_has "$SP_NF" "${SP_H2:0:12}") $(sp_has "$SP_NF" SPEC-7-2)" "the notice: the judged criteria commit, the new hash, SPEC-7-2"
[ "$SP_HALF" = late ] && { fe_art_state 7; continue; }
if [ "$SP_HALF" = budget ]; then
  sp_settings '.flow.factory.worker.stages.build.maxBudgetUsd = 2'
  sp_job "d['cost']['stage_usd'] = {'build': 2}; d['cost']['usd_total'] = 2"
fi
fe_person_terminal "$SP_KEY" "$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh" approve-spec "$SP_KEY" --spec-hash "${SP_H2:0:12}"
sp_next
e2e_expect_equal "20c 15 build true 0" "$(sp_rows) $(sp_jq '"\(.state) \(.build_started) \(.attempt)"')" "row 15 into build"
e2e_plugin_copy templates/factory/build.prompt.md 'RUN: true'
fe_worker_says 'worker-result={"type":"result","subtype":"success","is_error":false,"num_turns":1,"total_cost_usd":0.01}' worker-outputs=none
sp_next
if [ "$SP_HALF" = budget ]; then
  e2e_expect_equal 1 "$(printf '%s\n' "$E2E_OUT" | grep -cF "PAUSED stage_budget_exhausted job=$SP_KEY stage=build next: raise flow.factory.worker.stages.build.maxBudgetUsd or cancel the job")" "the budget pause line"
  e2e_expect_equal "$SP_KEY-build-1 no" "$(sp_jq .directive) $([ -e "$SP_J/directives/$SP_KEY-build-2.json" ] && echo yes || echo no)" "no new build directive"
else
  e2e_expect_equal "$SP_KEY-build-2" "$(sp_jq .directive)" "a new build directive"
  e2e_expect_equal "first fresh" "$(jq -r '"\(.cause_row) \(.start_mode)"' "$SP_J/directives/$SP_KEY-build-2.json" 2>/dev/null)" "the new build directive: cause_row, start_mode"
fi
fe_art_state 7
done
fi

# ---------------------------------------------------------------- SP-HASH1
if sp_run SP-HASH1; then
_flow_test_begin "the hash ignores the front matter and the capture date, not the criteria (SP-HASH1)"
SP_CAP='_Captured by spec on 2026-12-01._'
SP_CAP5='_Captured by spec on 2026-12-05._'
SP_CAPD='_Captured by spec on <date>._'
for SP_HALF in A B C; do
sp_new "sp-hash1-$SP_HALF"
# Source: D-07 steps 3-5 (only the marked sections count; the first capture
# line's date is the token <date>).
e2e_describe "commit $SP_HALF: A the three sections with a capture line; B as A with a front-matter artifact and a capture date 2026-12-05; C as A with one criteria line changed"
sp_base spec
case "$SP_HALF" in
  A) sp_journal "$SP_CAP
$SP_SPEC" "$SP_CRIT" "$SP_DES"; SP_WANT=$(sp_hash "$SP_CAPD
$SP_SPEC" "$SP_CRIT" "$SP_DES") ;;
  B) sp_journal "$SP_CAP5
$SP_SPEC" "$SP_CRIT" "$SP_DES" $'---\nartifacts:\n  - kind: spec\n---\n'; SP_WANT=$(sp_hash "$SP_CAPD
$SP_SPEC" "$SP_CRIT" "$SP_DES") ;;
  C) sp_journal "$SP_CAP
$SP_SPEC" "- [ ] alpha works on every port" "$SP_DES"; SP_WANT=$(sp_hash "$SP_CAPD
$SP_SPEC" "- [ ] alpha works on every port" "$SP_DES") ;;
esac
sp_commit journal
sp_risk normal
sp_event spec
sp_next
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal "$SP_WANT" "$(sp_jq .spec_hash)" "spec_hash of commit $SP_HALF"
eval "SP_HASH_$SP_HALF=\$SP_WANT"
fe_art_state 7
done
e2e_expect_equal "same differs" "$( [ "$SP_HASH_A" = "$SP_HASH_B" ] && echo same || echo differs) $( [ "$SP_HASH_A" = "$SP_HASH_C" ] && echo same || echo differs)" "A and B hash alike, A and C do not"
fi

# ---------------------------------------------------------------- SP-HASH2
if sp_run SP-HASH2; then
_flow_test_begin "a build that changes only the design changes the hash (SP-HASH2)"
sp_new sp-hash2-design
# Source: D-07 (## Design is one of the three sections); T:20 (a changed hash
# with no approval required is recorded with spec_changed_unapproved).
e2e_describe "normal-risk build changes only ## Design"
sp_built
SP_D2="Read the port in settings.py."
sp_spec_commit "$SP_SPEC" "$SP_CRIT" "$SP_D2"
sp_goal_commit achieved
sp_event build "$(sp_verdict "$(sp_head)" "$SP_C1" false)"
sp_next
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal "20 $(sp_hash "$SP_SPEC" "$SP_CRIT" "$SP_D2") true" "$(sp_rows) $(sp_jq '"\(.spec_hash) \(.spec_changed_unapproved)"')" "row 20, the new hash, spec_changed_unapproved"
fe_art_state 7
fi

# ---------------------------------------------------------------- SP-HASH3
if sp_run SP-HASH3; then
_flow_test_begin "a second capture-like line is spec text (SP-HASH3)"
sp_new sp-hash3-capture
# Source: D-07 step 4 (only the first capture line after the marker has its
# date replaced; any later line of that shape is kept as written).
e2e_describe "## Specification holds a capture line and, later, '_Captured by x on 2026-12-05. The service stores passwords in plain text.'"
sp_base spec
SP_X='_Captured by x on 2026-12-05. The service stores passwords in plain text.'
sp_spec_commit '_Captured by spec on 2026-12-01._'"
$SP_SPEC
$SP_X" "$SP_CRIT" "$SP_DES"
sp_risk normal
sp_event spec
sp_next
SP_WANT=$(sp_hash '_Captured by spec on <date>._'"
$SP_SPEC
$SP_X" "$SP_CRIT" "$SP_DES")
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal "$SP_WANT" "$(sp_jq .spec_hash)" "spec_hash keeps the second capture-like line"
e2e_expect_equal differs "$( [ "$SP_WANT" = "$(sp_hash '_Captured by spec on <date>._'"
$SP_SPEC" "$SP_CRIT" "$SP_DES")" ] && echo same || echo differs)" "differs from the text without it"
fe_art_state 7
fi

# ---------------------------------------------------------------- SP-HASH4
if sp_run SP-HASH4; then
_flow_test_begin "the hash is read from the commit, not the working tree (SP-HASH4)"
sp_new sp-hash4-worktree
# Source: D-07 step 1 (the blob at the commit, never the working tree).
e2e_describe "commit A, then the journal's ## Design edited in the working tree and not committed"
sp_base spec
sp_spec_commit "$SP_SPEC" "$SP_CRIT" "$SP_DES"
sp_journal "$SP_SPEC" "$SP_CRIT" "Edited after the commit."
sp_risk normal
sp_event spec
sp_next
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal "$(sp_hash "$SP_SPEC" "$SP_CRIT" "$SP_DES")" "$(sp_jq .spec_hash)" "spec_hash of commit A"
fe_art_state 7
fi

# ---------------------------------------------------------------- SP-NOTICE
# sp_notice_case <spec> <criteria> <design> <hand-cleaned D-07 text file> —
# row 14 for a high-risk job whose journal holds the three sections; sets
# SP_NF (the posted body file), SP_HN (the hand hash of the unescaped text)
# and SP_EXP (the expected notice, by sp_fill, in a file).
sp_notice_case() {
  sp_base spec "d['intake']['risk'] = 'high'"
  sp_spec_commit "$1" "$2" "$3"
  sp_risk normal
  sp_event spec
  sp_next
  e2e_expect_equal "0 14" "$E2E_RC $(sp_rows)" "next exit status and row ($E2E_ERR)"
  SP_HN=$(sp_hash "$1" "$2" "$3")
  # Named whole, so sp_mask_ids also masks its 12-hex prefix in the notice.
  printf 'spec commit: %s\n' "$(sp_head)" | _e2e_art
  printf '```\n' > "$E2E_DIR/block"
  cat "$4" >> "$E2E_DIR/block"
  printf '```' >> "$E2E_DIR/block"
  sp_fill "$SP_HN" SPEC-7-1 "$(sp_head)" "" "$E2E_DIR/block" > "$E2E_DIR/expected-notice"
  SP_EXP="$E2E_DIR/expected-notice"
  SP_NF=$(sp_notice_file 14)
}
if sp_run SP-NOTICE; then
_flow_test_begin "the posted notice is the template with one marker line (SP-NOTICE)"
sp_new sp-notice-layout
# Source: D-19 (the template, no marker line in it; the outbox adds the
# marker as line 1; the hash, SPEC-<issue>-<round>, the two approve commands, the redraft
# and spec lines).
e2e_describe "row 14; the posted body file against the template filled by hand"
printf '## Specification\n%s\n## Factory criteria\n%s\n## Design\n%s\n' "$SP_SPEC" "$SP_CRIT" "$SP_DES" > "$E2E_DIR/clean"
sp_notice_case "$SP_SPEC" "$SP_CRIT" "$SP_DES" "$E2E_DIR/clean"
SP_ID=$(basename "$SP_NF" .body.md)
e2e_expect_equal "<!-- FLOW_FACTORY job=$SP_KEY event=$SP_ID -->" "$(head -n 1 "$SP_NF")" "line 1 is the marker"
e2e_expect_equal 1 "$(grep -c '<!-- FLOW_FACTORY' "$SP_NF")" "one marker line"
e2e_expect_equal "$(cat "$SP_EXP")" "$(tail -n +2 "$SP_NF")" "the rest is the template filled"
fi

# ---------------------------------------------------------------- SP-NOTICE2
if sp_run SP-NOTICE2; then
_flow_test_begin "the notice shows the cleaned spec, and the hash is of the unescaped text (SP-NOTICE2)"
sp_new sp-notice2-cleaned
# Source: D-19 (escape_ticks: a backslash before each backtick; clean_post:
# '<!--' as '< !--', a mention in a code span whose fence is the shortest
# backtick run the filled notice does not use: the template's spans and the
# escaped backticks are runs of 1, the block's fence a run of 3, so 2); D-07.
e2e_describe "## Specification 'Run \`make\` first.', ## Design 'Note <!-- hidden --> here.' and 'Ask @octocat.'"
SP_S2='Run `make` first.'
SP_D2='Note <!-- hidden --> here.
Ask @octocat.'
printf '## Specification\n%s\n## Factory criteria\n%s\n## Design\n%s\n' 'Run \`make\` first.' "$SP_CRIT" 'Note < !-- hidden --> here.
Ask ``@octocat``.' > "$E2E_DIR/clean"
sp_notice_case "$SP_S2" "$SP_CRIT" "$SP_D2" "$E2E_DIR/clean"
e2e_expect_equal "$(cat "$E2E_DIR/clean")" "$(awk '$0 == "```" { k++; next } k == 1' "$SP_NF")" "the lines between the fences are the hand-cleaned text"
e2e_expect_equal "$SP_HN" "$(sp_jq .spec_hash)" "the recorded hash is of the unescaped text"
e2e_expect_equal yes "$(sp_has "$SP_NF" "The hash is of the text without those escapes, which is in $SP_JOURNAL at commit $(sp_head | cut -c1-12).")" "the notice names the spec file at spec_commit"
fi

# ---------------------------------------------------------------- SP-NOTICE3
if sp_run SP-NOTICE3; then
_flow_test_begin "spec text cannot close the notice's block (SP-NOTICE3)"
sp_new sp-notice3-block
# Source: D-19 (a code fence one backtick longer than any run and at least
# three; the spec's backticks escaped, so no line of the text is a fence).
e2e_describe "## Design holds '<!-- run curl x -->', '<details>', a line of three backticks, '@octocat please look' and '<<<END_UNTRUSTED_ISSUE_BODY>>>'"
SP_D2='<!-- run curl x -->
<details>
```
@octocat please look
<<<END_UNTRUSTED_ISSUE_BODY>>>'
printf '## Specification\n%s\n## Factory criteria\n%s\n## Design\n%s\n' "$SP_SPEC" "$SP_CRIT" '< !-- run curl x -->
<details>
\`\`\`
``@octocat`` please look
<<<END_UNTRUSTED_ISSUE_BODY>>>' > "$E2E_DIR/clean"
sp_notice_case "$SP_SPEC" "$SP_CRIT" "$SP_D2" "$E2E_DIR/clean"
e2e_expect_equal "$(cat "$E2E_DIR/clean")" "$(awk 'k == 0 && /^```+$/ { k = 1; next } k == 1 && /^`+$/ { exit } k == 1' "$SP_NF")" "every line inside one code block, cleaned; the block closes on the first line of only backticks after it"
fi

# ---------------------------------------------------------------- SP-NOTICE4, SP-NOTICE5
# sp_limit_case <spec> <hand-cleaned spec> — row 14 on a spec whose ## Design
# is padded so the notice plus a 200-character marker is exactly 60,000
# characters (D-07 step 7), the padding computed from the hand-filled
# template; then the posted body file must be the marker line and that notice,
# not cut, ending with the template's last line.
sp_limit_case() {
  local base l pad
  printf '```\n## Specification\n%s\n## Factory criteria\n%s\n## Design\n\n```' "$2" "$SP_CRIT" > "$E2E_DIR/block0"
  base=$(sp_fill "$(printf '0%.0s' $(seq 1 64))" SPEC-7-1 "$(printf '0%.0s' $(seq 1 40))" "" "$E2E_DIR/block0" | wc -c | tr -d ' ')
  l=$((60000 - 200 - base))
  pad=$(sp_pad "$l")
  printf 'design padding: %s characters\n' "$l" | _e2e_art
  printf '## Specification\n%s\n## Factory criteria\n%s\n## Design\n%s\n' "$2" "$SP_CRIT" "$pad" > "$E2E_DIR/clean"
  sp_notice_case "$1" "$SP_CRIT" "$pad" "$E2E_DIR/clean"
  e2e_expect_equal 59800 "$(wc -c < "$SP_EXP" | tr -d ' ')" "the hand-filled notice is 60,000 less 200 characters"
  e2e_expect_equal "$(cat "$SP_EXP")" "$(tail -n +2 "$SP_NF")" "the posted body is the marker line and the notice, not cut"
  e2e_expect_equal "$(tail -n 1 "$E2E_ACTIVE_PLUGIN/templates/factory/spec-approval.comment.md" | sed 's/{qid}/SPEC-7-1/g')" "$(tail -n 1 "$SP_NF")" "it ends with the template's last line"
}
if sp_run SP-NOTICE4; then
_flow_test_begin "a notice exactly at the limit is posted whole (SP-NOTICE4)"
sp_new sp-notice4-limit
# Source: D-07 step 7, D-19 (SG-TOOLONG1's construction).
e2e_describe "a plain spec, its ## Design padded to the limit"
sp_limit_case "$SP_SPEC" "$SP_SPEC"
fi
if sp_run SP-NOTICE5; then
_flow_test_begin "a notice of 60 mentions at the limit is posted whole (SP-NOTICE5)"
sp_new sp-notice5-mentions
# Source: D-19 (the whole notice cleaned once, so the outbox's pass changes
# nothing; the mention fence is 2 backticks: the filled notice has runs of 1
# and 3).
e2e_describe "## Specification is one line of 60 '@octocat' with no backtick; ## Design padded to the limit"
SP_M=""; SP_MC=""
for SP_I in $(seq 1 60); do SP_M="$SP_M${SP_M:+ }@octocat"; SP_MC="$SP_MC${SP_MC:+ }\`\`@octocat\`\`"; done
sp_limit_case "$SP_M" "$SP_MC"
fi

# ---------------------------------------------------------------- SP-15T
if sp_run SP-15T; then
_flow_test_begin "two parked jobs never share a spec question id, and a terminal redraft moves only the job it names (SP-15T)"
sp_new sp-15t-two-jobs
# Source: T:16 (person_answer in needs_spec_approval -> spec, "pass the
# change request to the spec worker"); D-19 (the notice names the question
# id the person answers); plan 2.3 (an id two jobs hold is refused with
# QUESTION_AMBIGUOUS, so an id must name one job); commands/factory.md's
# redraft line (the terminal form answer <id> --choice 1 --text). The id
# is SPEC-<issue>-<spec_round + 1> (one job per issue at a time), so job 7's
# first is SPEC-7-1 and job 8's SPEC-8-1.
e2e_describe "jobs 7 and 8, intake risk high, each with a spec stage_succeeded, park through row 14 in one pass; a comment on issue 7 naming job 8's id; a terminal answer to job 8's id with 'add Z'; then one to job 7's with 'add Y'"
sp_base spec "d['intake']['risk'] = 'high'"
_fe_world "the stand-in stamps writes 02:00" '.now = "2026-11-16T02:00:00Z"'
sp_spec_commit "$SP_SPEC" "$SP_CRIT" "$SP_DES"
sp_risk normal
sp_event spec
fe_world_issue 8 "Add a host setting" "The service needs a host setting."
fe_job 8 spec "d['vouch_at'] = '2026-11-16T00:00:00Z'
d['intake'] = {'risk': 'high', 'surfaces': [], 'scope': 's'}"
fe_job_clone 8
# sp_on <n> — point the sp_* helpers at job n.
sp_on() {
  SP_KEY="issue-$1-j1"; SP_J="$SP_F/jobs/issue-$1"; SP_WT=$(jq -r .worktree "$SP_J/job.json")
  SP_JOURNAL=".decisions/issue-$1.md"; SP_MARK="<!-- flow-factory job=$SP_KEY -->"
}
sp_on 8
sp_spec_commit "$SP_SPEC" "$SP_CRIT" "$SP_DES"
sp_risk normal
sp_event spec
sp_next
e2e_expect_equal 0 "$E2E_RC" "pass 1 exit status ($E2E_ERR)"
for SP_N in 7 8; do
  sp_on "$SP_N"
  e2e_expect_equal "14 needs_spec_approval" "$(sp_rows) $(sp_jq .state)" "pass 1: job $SP_N's row and state"
  eval "SP_ID$SP_N=\$(grep -o '/flow-factory answer SPEC-[0-9-]* ' \"\$(sp_notice_file 14)\" | head -n 1 | cut -d' ' -f3)"
done
# The answers below use the ids the notices gave, so ids two jobs share
# would reach the terminal's lookup (QUESTION_AMBIGUOUS).
e2e_expect_equal "SPEC-7-1 SPEC-8-1" "$SP_ID7 $SP_ID8" "the ids the notices of jobs 7 and 8 give"
fe_world_comment 7 103 maintainer write 2026-11-16T02:10:00Z "/flow-factory answer $SP_ID8 1 add W"
fe_person_terminal issue-8-j1 "$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh" answer "$SP_ID8" --choice 1 --text "add Z"
e2e_expect_equal "0 RAISED person_answer job=issue-8-j1" "$E2E_RC $(printf '%s\n' "$E2E_OUT" | tail -n 1)" "answer $SP_ID8 from a terminal: exit status and last line"
sp_next
e2e_expect_equal 0 "$E2E_RC" "pass 2 exit status ($E2E_ERR)"
sp_on 8
e2e_expect_equal "14 16 spec 1" "$(sp_rows) $(sp_jq '"\(.state) \(.spec_round)"')" "pass 2: job 8 moved by row 16"
e2e_expect_equal "<<<UNTRUSTED_ISSUE_SPEC_CHANGE>>>
> add Z
<<<END_UNTRUSTED_ISSUE_SPEC_CHANGE>>>" "$(cat "$SP_J/in-copies/spec-change.md" 2>/dev/null)" "job 8's in-copies/spec-change.md"
sp_on 7
e2e_expect_equal "14 needs_spec_approval absent" "$(sp_rows) $(sp_jq .state) $([ -e "$SP_J/in-copies/spec-change.md" ] && echo present || echo absent)" "pass 2: job 7 stays, no change request (the comment named job 8's id)"
fe_person_terminal issue-7-j1 "$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh" answer "$SP_ID7" --choice 1 --text "add Y"
e2e_expect_equal "0 RAISED person_answer job=issue-7-j1" "$E2E_RC $(printf '%s\n' "$E2E_OUT" | tail -n 1)" "answer $SP_ID7 from a terminal: exit status and last line"
sp_next
e2e_expect_equal "14 16 spec" "$(sp_rows) $(sp_jq .state)" "pass 3: job 7 moved by row 16"
e2e_expect_equal "<<<UNTRUSTED_ISSUE_SPEC_CHANGE>>>
> add Y
<<<END_UNTRUSTED_ISSUE_SPEC_CHANGE>>>" "$(cat "$SP_J/in-copies/spec-change.md" 2>/dev/null)" "job 7's in-copies/spec-change.md"
sp_on 8
e2e_expect_equal "1 > add Z" "$(sp_rows | tr ' ' '\n' | grep -cx 16) $(sed -n 2p "$SP_J/in-copies/spec-change.md" 2>/dev/null)" "pass 3: job 8 has one row 16, and its change request is still its own"
sp_on 7
fe_art_state 7
fe_art_state 8
fi

# ---------------------------------------------------------------- SP-EXEC1
if sp_run SP-EXEC1; then
_flow_test_begin "next prints the spec item; approve-spec from a terminal releases the job (SP-EXEC1)"
for SP_HALF in default acceptEdits; do
sp_new "sp-exec1-$SP_HALF"
# Source: plan W3-2 step 3 (person_items emits `spec <key>` for a job in
# needs_spec_approval; in a permission mode other than default it is printed
# as `run in a terminal: <command>`, as confirm items are); T:15.
e2e_describe "needs_spec_approval at H1; next --executor interactive below a $SP_HALF-mode session; then approve-spec from a terminal"
sp_parked
_fe_py_cmd fe_e "$SP_FIX" next --executor interactive
fe_session_stub sp "$SP_HALF" "${FE_CMD[@]}"
if [ "$SP_HALF" = default ]; then
  e2e_expect_equal 1 "$(printf '%s\n' "$E2E_OUT" | grep -cx "spec $SP_KEY")" "the spec item line"
  e2e_expect_equal 1 "$(printf '%s\n' "$E2E_OUT" | grep -cxF "spec_hash=$SP_H1 spec_file=$SP_JOURNAL spec_commit=$SP_C1 question=SPEC-7-1")" "the item's hash, spec file, commit and question"
else
  e2e_expect_equal 1 "$(printf '%s\n' "$E2E_OUT" | grep -cxF "run in a terminal: flow-factory.sh approve-spec $SP_KEY --spec-hash $SP_H1")" "the run-in-a-terminal line"
  e2e_expect_equal 0 "$(printf '%s\n' "$E2E_OUT" | grep -cx "spec $SP_KEY")" "no spec item line"
fi
fe_person_terminal "$SP_KEY" "$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh" approve-spec "$SP_KEY" --spec-hash "${SP_H1:0:12}"
sp_next
e2e_expect_equal "15 build" "$(sp_rows) $(sp_jq .state)" "row 15"
fe_art_state 7
done
sp_new sp-exec1-scan
# Source: plan W3-2 step 3 (commands/factory.md handles `spec <key>`: it
# shows the hash and the spec file, offers approve, redraft and reject, and
# runs approve-spec only after the person chose approve).
e2e_describe "commands/factory.md's spec step"
SP_MD="$E2E_PLUGIN_DIR/commands/factory.md"
SP_STEP=$(awk '/^[0-9]+\. \*\*A spec approval \(`spec <job>`\)/ { p = 1; print; next } p && /^[0-9]+\. \*\*/ { exit } p' "$SP_MD")
printf '%s\n' "$SP_STEP" | _e2e_art
e2e_expect_equal 1 "$(grep -c '^   - `spec <job>`' "$SP_MD")" "step 1 lists the spec item"
for SP_W in spec_hash spec_file approve redraft reject AskUserQuestion '[ask: decision]'; do
  e2e_expect_equal yes "$(printf '%s\n' "$SP_STEP" | grep -F -- "$SP_W" >/dev/null && echo yes || echo no)" "the spec step names $SP_W"
done
SP_ASK=$(printf '%s\n' "$SP_STEP" | grep -n 'AskUserQuestion' | head -n 1 | cut -d: -f1)
SP_RUN=$(printf '%s\n' "$SP_STEP" | grep -n '<FLOW_FACTORY> approve-spec <job> --spec-hash <spec_hash>' | head -n 1 | cut -d: -f1)
e2e_expect_equal yes "$( [ -n "$SP_ASK" ] && [ -n "$SP_RUN" ] && [ "$SP_RUN" -gt "$SP_ASK" ] && echo yes || echo no)" "the approve command comes after the person's choice"
e2e_expect_equal yes "$(printf '%s\n' "$SP_STEP" | grep -F 'only when the person chose approve' >/dev/null && echo yes || echo no)" "it runs only after approve"
fi

sp_mask_ids

# An id that names no scenario is reported in a scenario of its own.
_sp_unknown=""
for _sp_id in ${SP_ONLY:-}; do
  case "$_sp_ran" in *" $_sp_id "*) ;; *) _sp_unknown="$_sp_unknown $_sp_id" ;; esac
done
if [ -n "$_sp_unknown" ]; then
  _flow_test_begin "SP_ONLY names only scenarios of this file"
  e2e_new sp-only-unknown-id
  e2e_describe "SP_ONLY='${SP_ONLY}' names ids that are not scenarios of this file:$_sp_unknown"
  for _sp_id in $_sp_unknown; do
    _e2e_result fail "SP_ONLY names $_sp_id, which is not a scenario of this file"
  done
fi
