# shellcheck shell=bash
# flow-test: own-part
# The factory's verdict step (phase 1d, #357; design-step D-28, D-34, D-12,
# D-19): after a build's post-stage checks the launcher runs the verdict
# judge (bin/flow-judge.sh --judge verdict, here the worker claude
# stand-in's verdict branch) on the criteria at job.spec_commit and the
# worker's evidence files, and on PASS alone builds the verdict commit that
# moves the goal to achieved. Each half of a scenario runs in its own fe_new.
#
# Ways it can be wrong, written down before the checks:
#   VJ-F1  a goal the worker left achieved passes, or an unavailable judge,
#          a non-zero exit, an is_error reply or a reply of the wrong shape
#          reads as PASS
#   VJ-F2  the criteria come from the bundle or from the journal at HEAD,
#          not from job.spec_commit; a ticked box counts as a change
#   VJ-F3  the judge runs in the clone (its settings), with the worker's
#          variables, or the launcher waits only for flow-judge.sh and not
#          for its whole process group
#   VJ-F4  the goal record's output is not checked, has no time limit, or a
#          signing or planted-object failure still moves the branch
#   VJ-F5  a change to the clone while the judge runs (the goal, HEAD's
#          branch, the branch itself, the object store) reaches the verdict
#          commit
#   VJ-F6  a verdict commit whose result was lost is judged again on an
#          achieved goal, or moved back when it was applied
#   VJ-F7  the judge's cost is added to the worker's charge, lost on a lost
#          run or a bare result, or counted twice by rebuild
#   VJ-F8  the judge's reply does not reach the next attempt
#   VJ-F9  a later build is counted or accepts the frozen achieved goal
#   VJ-F10 a build that changes an approved spec passes with a notice the
#          outbox would cut
#
# VJ_ONLY="<id> <id> ..." runs only those scenarios (ids keep the SG- prefix);
# an id that names no scenario fails the file.

{ [ -n "${REPO_ROOT:-}" ] && declare -F _flow_assert_fail >/dev/null \
    && source "$REPO_ROOT/plugins/flow/tests/lib/e2e.sh"; } || {
  printf '%s\n' "cannot load tests/lib/e2e.sh; run this file with plugins/flow/tests/run.sh" >&2
  return 1 2>/dev/null; exit 1
}
# shellcheck source=lib/factory-e2e.sh
source "$REPO_ROOT/plugins/flow/tests/lib/factory-e2e.sh"

# VJ_ONLY="<id> <id> ..." runs only those scenarios; an id that names no
# scenario fails the file.
_sg_ran=" "
sg_run_id() {
  [ -z "${VJ_ONLY:-}" ] || case " $VJ_ONLY " in *" $1 "*) ;; *) return 1 ;; esac
  _sg_ran="$_sg_ran$1 "
}

# ---------------------------------------------------------------- helpers
# The launch helpers of e2e-factory-engine-launch.test.sh (la_seed,
# la_launch, la_wait; now shared in tests/lib/factory-engine-launch-e2e.sh),
# copied and widened to every worker stage.

SG_OK='{"type":"result","subtype":"success","is_error":false,"num_turns":1,"total_cost_usd":0.05}'
SG_FAILED='{"type":"result","subtype":"error_during_execution","is_error":true,"num_turns":1,"total_cost_usd":0.05}'

# sg_mask_ids — in the scenario's artifact, each distinct sha256 (64 hex)
# and then each distinct git object id (40 hex) left unmasked written as
# <sha256 #k> or <id #k>, k counting from 1 in order of first appearance:
# commit ids hold the commit's time, so they differ from run to run. Run
# when the scenario ends (sg_new, and once at the end of the file).
sg_mask_ids() {
  [ -n "${E2E_ARTIFACT:-}" ] && [ -f "$E2E_ARTIFACT" ] || return 0
  perl -0777 -pi -e 'my (%m, $k, $j);
    s/(?<![0-9a-f])([0-9a-f]{64})(?![0-9a-f])/$m{$1} \/\/= "<sha256 #" . ++$k . ">"/ge;
    s/(?<![0-9a-f])([0-9a-f]{40})(?![0-9a-f])/$m{$1} \/\/= "<id #" . ++$j . ">"/ge;' "$E2E_ARTIFACT"
}
# sg_new <name> — end the last scenario's artifact (sg_mask_ids), then fe_new.
sg_new() {
  sg_mask_ids
  fe_new "$1"
}

# sg_seed <stage> [n] [job edits] [directive edits] — the scenario's main
# checkout (README.md, src/x.txt holding x and src/a.txt holding a, then
# whatever SG_BASE runs there, before origin is made), probe record, enabled
# factory, job issue-<n>-j1 (default 7) in <stage> whose current directive
# is <key>-<stage>-1, its clone and that directive. Sets SG_N, SG_KEY, SG_ID,
# SG_F, SG_J, SG_WT, SG_IO, SG_GOAL, SG_JOURNAL and SG_BRANCH.
sg_seed() {
  local stage="$1" n="${2:-7}"
  SG_N="$n"; SG_KEY="issue-$n-j1"; SG_ID="$SG_KEY-$stage-1"
  e2e_repo main
  _fe_in_scratch sh -c 'cd "$1" && mkdir -p src && printf "x\n" > src/x.txt && printf "a\n" > src/a.txt \
    && git add src && git commit -q -m src' _ "$E2E_REPO" || _e2e_result fail "sg_seed: the base commit"
  if [ -n "${SG_BASE:-}" ]; then
    _fe_in_scratch sh -c "cd \"\$1\" && $SG_BASE" _ "$E2E_REPO" || _e2e_result fail "sg_seed: SG_BASE"
    printf 'base: %s\n' "$SG_BASE" | _e2e_art
  fi
  fe_record
  fe_enable
  fe_job "$n" "$stage" "d['directive'] = '$SG_ID'
${3:-}"
  fe_job_clone "$n"
  fe_directive "$SG_ID" "${4:-}"
  SG_F=$(fe_factory_dir)
  SG_J="$SG_F/jobs/issue-$n"
  SG_WT=$(jq -r .worktree "$SG_J/job.json")
  SG_IO=$(jq -r .io_dir "$SG_J/job.json")
  SG_BRANCH=$(jq -r .branch "$SG_J/job.json")
  SG_GOAL=".flow/goals/issue-$n-f2.goal.yaml"
  SG_JOURNAL=".decisions/issue-$n.md"
}

# sg_job <python statements> — edit job.json (the dict d).
sg_job() {
  _fe_in_scratch "$(fe_python)" -I - "$SG_J/job.json" "$1" <<'PY' || _e2e_result fail "sg_job: $1"
import json, sys
p, edits = sys.argv[1:3]
d = json.load(open(p, encoding="utf-8"))
exec(edits)
with open(p + ".t", "w", encoding="utf-8") as f:
    json.dump(d, f, indent=1)
    f.write("\n")
import os
os.replace(p + ".t", p)
PY
  printf 'job.json edited by: %s\n' "$1" | _e2e_art
}

sg_launch() { e2e_run_bin bin/flow-factory.sh launch "${1:-$SG_ID}"; }

# sg_wait [id] [seconds] — wait for the result (or a shell pending-report
# line), then for the launcher named in the lease to be gone.
sg_wait() {
  local id="${1:-$SG_ID}" lp
  fe_wait_for "${2:-240}" "[ -f '$SG_J/results/$id.json' ] || [ -s '$SG_J/directives/$id.pending-report.jsonl' ]" || return 1
  lp=$(jq -r '.launcher_pid // empty' "$SG_J/directives/$id.lease.json" 2>/dev/null)
  [ -n "$lp" ] && fe_wait_for 60 "! kill -0 $lp 2>/dev/null"
  # SG_STATE=none leaves the job's files out of the artifact (a 4 MiB judge
  # reply would make the masking run for many minutes).
  [ "${SG_STATE:-}" = none ] || fe_art_state "$SG_N"
}

# sg_run [id] — launch and wait.
sg_run() {
  sg_launch "${1:-$SG_ID}"
  e2e_expect_line "LAUNCHED directive=${1:-$SG_ID}"
  sg_wait "${1:-$SG_ID}"
}

# sg_res <jq expression> [id] — one value of the result record.
sg_res() { jq -r "$1" "$SG_J/results/${2:-$SG_ID}.json" 2>/dev/null; }

# sg_expect <event> [detail] [id] — the result's event and detail.
sg_expect() {
  e2e_expect_equal "$1" "$(sg_res '.event // empty' "${3:-$SG_ID}")" "result event of ${3:-$SG_ID}"
  [ "$#" -lt 2 ] || e2e_expect_equal "$2" "$(sg_res '.detail // empty' "${3:-$SG_ID}")" "result detail of ${3:-$SG_ID}"
}

# sg_git <git arguments> — git in the job's clone.
sg_git() { _fe_in_scratch git -C "$SG_WT" "$@"; }
sg_head() { sg_git rev-parse HEAD; }

# sg_next — one `next` pass through E with the ordinary seam fixture (the
# unbuilt facts read false), as the launcher files run it.
sg_next() { fe_e ordinary.json next --executor headless; }
# sg_next_until <directive id> — next passes, at most three, until the
# directive exists (a row that moves the job launches in a later pass).
sg_next_until() {
  local i
  for i in 1 2 3; do
    sg_next
    [ -f "$SG_J/directives/$1.json" ] && return 0
  done
  _e2e_result fail "no directive $1 after three next passes"
}
# sg_rows — the transition rows of the job's events, space-joined.
sg_rows() { jq -r 'select(.type == "transition") | .row' "$SG_J/events.jsonl" 2>/dev/null | tr '\n' ' ' | sed 's/ $//'; }
sg_launches() { if [ -f "$E2E_BIN/claude-launches.log" ]; then wc -l < "$E2E_BIN/claude-launches.log" | tr -d ' '; else echo 0; fi; }
sg_verdicts() { if [ -f "$E2E_BIN/verdict-launches.log" ]; then wc -l < "$E2E_BIN/verdict-launches.log" | tr -d ' '; else echo 0; fi; }

# sg_commit_base <file> <content> — commit a file on the job branch of the
# clone, before the launch.
sg_commit_base() {
  mkdir -p "$SG_WT/$(dirname -- "$1")"
  printf '%s\n' "$2" > "$SG_WT/$1"
  _fe_in_scratch sh -c 'cd "$1" && git add -- "$2" && git -c commit.gpgsign=false commit -q -m "base $2"' _ "$SG_WT" "$1" \
    || _e2e_result fail "sg_commit_base $1"
}

# The worker-script lines that write the three marked sections through
# journal-append.sh, as the spec stage does (a body line each, one `- [ ]`
# criterion); SG_DESIGN_BODY replaces the design body when set.
sg_sections() {
  local design="${1-The design.}"
  cat <<EOF
J="\$CLAUDE_PLUGIN_ROOT/bin/journal-append.sh"
M="<!-- flow-factory job=\$FLOW_FACTORY_JOB_KEY -->"
"\$J" --issue "\$FLOW_FACTORY_ISSUE" --replace-heading '## Specification' --text "\$M
The specification." || exit 3
"\$J" --issue "\$FLOW_FACTORY_ISSUE" --replace-heading '## Factory criteria' --text "\$M
- [ ] the criterion holds" || exit 3
"\$J" --issue "\$FLOW_FACTORY_ISSUE" --replace-heading '## Design' --text "\$M${design:+
$design}" || exit 3
EOF
}

# The worker-script lines of a build that commits code.txt, writes the goal
# file from $E2E_DIR/prep/goal.yaml and the two evidence files.
sg_build_lines() {
  cat <<EOF
printf '%s\n' "\$FLOW_FACTORY_DIRECTIVE" > code.txt
git add code.txt && git -c commit.gpgsign=false commit -q -m code || exit 3
EOF
  sg_goal_lines
  sg_evidence_lines
}
sg_goal_lines() {
  printf 'mkdir -p .flow/goals && cp %q "%s" || exit 3\n' "$E2E_DIR/prep/goal.yaml" "$SG_GOAL"
}
sg_evidence_lines() {
  cat <<'EOF'
printf '## Criterion 1: alpha works\n\nIt ran.\n' > "$FLOW_FACTORY_IO/out/verdict-bundle.md"
printf 'none\n' > "$FLOW_FACTORY_IO/out/verdict-holdout.md"
EOF
}

# sg_prep_goal <status> [branch] — $E2E_DIR/prep/goal.yaml, a whole goal for
# the job (fe_write_goal).
sg_prep_goal() { fe_write_goal "$E2E_DIR/prep/goal.yaml" "issue-$SG_N-f2" "${2:-$SG_BRANCH}" "$1"; }

# sg_attempt — worker-script lines that set A to 1 at the first launch that
# runs them and to 2 at every later one.
sg_attempt() { printf 'if [ -e %q ]; then A=2; else : > %q; A=1; fi\n' "$E2E_DIR/attempt-1" "$E2E_DIR/attempt-1"; }

# so_notice_room <template> <spec text> <criteria line or empty> — how many
# characters a notice for this text may still grow before it and a
# 200-character marker line pass the outbox's 60,000 (design-step D-07 step
# 7), computed here from the template file and D-19's layout, not by the
# engine's notice_body: placeholders filled by exact replacement, a line a
# placeholder emptied dropped, the text in a ``` block. The text holds no
# backtick, @, <!-- or /flow-factory line, so cleaning leaves it as it is.
so_notice_room() {
  "$(fe_python)" -I - "$1" "$2" "$3" "$SG_KEY" "$SG_JOURNAL" <<'PY'
import sys
tpl, text, crit, key, spec_file = sys.argv[1:6]
tpl = open(tpl, encoding="utf-8").read()
fills = {"{spec_hash12}": "0" * 12, "{spec_hash}": "0" * 64, "{qid}": "SPEC-%s-1" % key.split("-")[1], "{job_key}": key,
         "{spec_file}": spec_file, "{spec_commit12}": "0" * 12, "{criteria_line}": crit}
out = []
for line in tpl.split("\n"):
    f = line
    for k, v in fills.items():
        f = f.replace(k, v)
    if f.strip() == "" and line.strip() != "":
        continue
    out.append(f)
notice = "\n".join(out).replace("{spec_block}", "```\n" + text + "```")
print(60000 - 200 - len(notice))
PY
}

# so_pad <n> — n characters (n >= 1) of lines of the letter a, 99 a's and a
# line end each, the last line not empty and with no line end.
so_pad() {
  "$(fe_python)" -I -c 'import sys
m, r = divmod(int(sys.argv[1]), 100)
if r == 0:
    m, r = m - 1, 100
sys.stdout.write(("a" * 99 + "\n") * m + "a" * r)' "$1"
}

# sg_settings <jq expression> — apply it to the scratch user settings.
sg_settings() {
  local f="$E2E_HOME/.claude/settings.flow.json" cur='{}'
  [ -f "$f" ] && cur=$(cat "$f")
  e2e_user_settings "$(printf '%s' "$cur" | jq -c "$1")"
}


# vj_build [job edits] — a build job with fe_seed_spec's sections, the
# stand-in's default outputs (a commit, an active goal, the two evidence
# files) unless the caller sets other knobs afterwards.
vj_build() {
  sg_seed build 7 "${1:-}"
  fe_seed_spec "$SG_WT" "$SG_KEY"
}

# vj_goal_at <rev> <python expression over g> — a value of the goal at a
# commit of the clone, parsed with PyYAML.
vj_goal_at() {
  sg_git show "$1:$SG_GOAL" 2>/dev/null | "$(fe_python)" -I -c 'import sys, yaml
g = yaml.safe_load(sys.stdin.read())
print(eval(sys.argv[1]))' "$2" 2>&1
}

# vj_not_moved — the checks every failed verdict half makes: the goal at
# HEAD is active, HEAD is the finalize commit (no verdict commit), the goal
# in the working tree is HEAD's blob, and J/verdict/pending.json is absent.
vj_not_moved() {
  e2e_expect_equal active "$(vj_goal_at HEAD "g['lifecycle']['status']")" "the goal's status at HEAD"
  e2e_expect_equal "chore(flow): record journal and goal for #$SG_N" "$(sg_git log -1 --format=%s)" "HEAD's subject (the finalize commit)"
  e2e_expect_equal same "$(sg_git diff --quiet HEAD -- "$SG_GOAL" && echo same || echo differs)" "the goal file in the working tree against HEAD"
  e2e_expect_equal absent "$([ -e "$SG_J/verdict/pending.json" ] && echo present || echo absent)" "J/verdict/pending.json"
}

# vj_row39 — next applies row 39 to the failed build.
vj_row39() {
  sg_next
  e2e_expect_equal 39 "$(sg_rows | cut -d' ' -f1)" "the first row next applies"
}

# vj_record_copy — a plugin copy whose bin/flow-goal-record.sh runs the real
# script (kept as flow-goal-record-real.sh), then the lines given.
vj_record_copy() {
  E2E_ACTIVE_PLUGIN="$E2E_DIR/plugin"
  [ -d "$E2E_ACTIVE_PLUGIN" ] || e2e_copy_plugin "$E2E_PLUGIN_DIR" "$E2E_ACTIVE_PLUGIN" \
    || { _flow_assert_fail "$E2E_NAME: cannot copy the plugin"; return 0; }
  cp "$E2E_PLUGIN_DIR/bin/flow-goal-record.sh" "$E2E_ACTIVE_PLUGIN/bin/flow-goal-record-real.sh"
  {
    printf '#!/bin/bash\n"$(dirname "$0")/flow-goal-record-real.sh" "$@"\nrc=$?\n'
    printf '%s\n' "$1"
    printf 'exit $rc\n'
  } > "$E2E_ACTIVE_PLUGIN/bin/flow-goal-record.sh"
  chmod +x "$E2E_ACTIVE_PLUGIN/bin/flow-goal-record.sh"
  printf 'plugin for this scenario: flow-goal-record.sh runs the real script, then: %s\n' "$1" | _e2e_art
}
VJ_NOGIT='env -u GIT_DIR -u GIT_COMMON_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE'
# vj_like <text> <glob> — yes when the text matches the shell pattern.
vj_like() {
  # shellcheck disable=SC2254
  case "$1" in $2) echo yes ;; *) echo no ;; esac
}

# ---------------------------------------------------------------- SG-BUILD3
if sg_run_id SG-BUILD3; then
sg_new sg-build3-fail
# Source: design-step D-28 (only the engine's verdict step moves the goal,
# and only on PASS).
e2e_describe "an active goal and valid evidence; the judge says FAIL"
vj_build
fe_worker_says "worker-result=$SG_OK"
fe_verdict_says FAIL
sg_run
sg_expect stage_failed "goal_not_achieved verdict=FAIL"

sg_new sg-build3-pass
e2e_describe "an active goal and valid evidence; the judge says PASS"
vj_build
fe_worker_says "worker-result=$SG_OK"
fe_verdict_says PASS
sg_run
sg_expect stage_succeeded
e2e_expect_equal achieved "$(vj_goal_at HEAD "g['lifecycle']['status']")" "the goal's status at HEAD"

sg_new sg-build3-worker-achieved
e2e_describe "the worker leaves the goal achieved itself; the judge would say PASS"
vj_build
sg_prep_goal achieved
fe_worker_says "worker-result=$SG_OK" worker-outputs=none "worker-script=$(sg_build_lines)"
fe_verdict_says PASS
sg_run
sg_expect stage_failed "goal_not_active achieved"
e2e_expect_equal 0 "$(sg_verdicts)" "verdict judge calls"
fi

# ---------------------------------------------------------------- SG-JUDGE1
if sg_run_id SG-JUDGE1; then
sg_new sg-judge1-pass
# Source: design-step D-28 (a)-(f), D-12 (the verdict charge), the user's
# answer U1; MODEL_PRICES claude-opus-5-5 input $4, output $20 per million
# tokens, so 1,000 input and 2,000 output tokens cost 0.004 + 0.04 = 0.044.
e2e_describe "a PASS build: a root file whose blob id holds 0x0d, criteria 'alpha works', a bundle naming 'beta', one priced worker turn, a 0.02 verdict, verdict.model haiku in the main checkout's local settings"
sg_seed build
VJ_I=1
while :; do
  VJ_ID=$(printf 'cr %s\n' "$VJ_I" | _fe_in_scratch git -C "$SG_WT" hash-object --stdin)
  case "$(printf '%s' "$VJ_ID" | sed 's/../& /g')" in *"0d "*) break ;; esac
  VJ_I=$((VJ_I + 1))
done
sg_commit_base cr.txt "cr $VJ_I"
e2e_expect_equal yes "$(sg_git cat-file tree 'HEAD^{tree}' | od -An -tx1 | grep ' 0d' >/dev/null && echo yes || echo no)" "HEAD's tree object holds a 0x0d byte"
fe_seed_spec "$SG_WT" "$SG_KEY"
printf '[user]\n\tname = Person One\n\temail = p1@example.invalid\n' >> "$E2E_HOME/.gitconfig"
mkdir -p "$E2E_REPO/.claude"
printf '{"verdict": {"model": "haiku"}}\n' > "$E2E_REPO/.claude/settings.flow.local.json"
sg_prep_goal active
fe_worker_says "worker-result=$SG_OK" worker-outputs=none \
  'worker-assistant-usage={"input_tokens": 1000, "output_tokens": 2000}' \
  "worker-script=$(sg_build_lines | sed 's/Criterion 1: alpha works/Criterion 1: beta/')"
fe_verdict_says --cost 0.02 PASS
VJ_GOALS0=$(ls -A "$E2E_REPO/.flow/goals" 2>/dev/null | tr '\n' ' ')
sg_run
sg_expect stage_succeeded
e2e_expect_equal "chore(flow): record goal verdict for #7" "$(sg_git log -1 --format=%s)" "HEAD's subject"
e2e_expect_equal "chore(flow): record journal and goal for #7" "$(sg_git log -1 --format=%s HEAD~1)" "HEAD~1's subject"
e2e_expect_equal active "$(vj_goal_at HEAD~1 "g['lifecycle']['status']")" "the goal's status at HEAD~1"
e2e_expect_equal "$SG_GOAL" "$(sg_git diff --name-only HEAD~1 HEAD)" "the paths the verdict commit changes"
e2e_expect_equal "achieved pass explore 0" \
  "$(vj_goal_at HEAD "' '.join(str(x) for x in (g['lifecycle']['status'], g['lifecycle']['last_evaluation']['result'], g['lifecycle']['current_phase'], g['lifecycle']['turns_evaluated']))")" \
  "the goal's lifecycle at HEAD (status, last result, phase, turns)"
VJ_A=$(vj_goal_at HEAD "sorted((k, repr(v)) for k, v in g.items() if k != 'lifecycle')")
VJ_B=$(vj_goal_at HEAD~1 "sorted((k, repr(v)) for k, v in g.items() if k != 'lifecycle')")
e2e_expect_equal "$VJ_B" "$VJ_A" "the goal apart from lifecycle, HEAD against HEAD~1"
e2e_expect_equal 1 "$(_fe_in_scratch git config --file "$(dirname "$SG_IO")/gh/gitconfig" --get commit.gpgSign >/dev/null 2>&1; echo $?)" "git config --get commit.gpgSign in the job's gitconfig (absent)"
e2e_expect_equal "$(sg_git show "HEAD:$SG_GOAL" | shasum -a 256 | cut -d' ' -f1)" "$(sg_res .verdict.goal_sha256)" "verdict.goal_sha256"
e2e_expect_equal "alpha works" "$(awk '/^<<<UNTRUSTED_ACCEPTANCE_CRITERIA>>>$/ { p = 1; next } /^<<<END_UNTRUSTED_ACCEPTANCE_CRITERIA>>>$/ { p = 0 } p' "$E2E_BIN/verdict-stdin-1.txt" | sed 's/^- \[.\] //')" "the criteria fence of the judge's input"
e2e_expect_equal haiku "$(awk 'p { print; exit } $0 == "--model" { p = 1 }' "$E2E_BIN/verdict-argv-1.txt")" "the judge's --model"
e2e_expect_equal 0 "$(grep -c '^FLOW_FACTORY_' "$E2E_BIN/verdict-env-1.txt")" "FLOW_FACTORY_ names in the judge's environment"
e2e_expect_equal "$(sg_git log -1 --format='%an <%ae>' HEAD~1)" "$(sg_git log -1 --format='%an <%ae>')" "the verdict commit's author"
e2e_expect_equal "$VJ_GOALS0" "$(ls -A "$E2E_REPO/.flow/goals" 2>/dev/null | tr '\n' ' ')" "the main checkout's goals folder before and after"
e2e_expect_equal "PASS $(sg_head) $(sg_git rev-parse HEAD~1) $FE_SPEC_COMMIT 2 false" \
  "$(sg_res '"\(.verdict.overall) \(.verdict.commit) \(.verdict.judged_head) \(.verdict.criteria_commit) \(.verdict.charged_usd * 100 | round) \(.verdict.criteria_changed)"')" \
  "verdict: overall, commit, judged_head, criteria_commit, charged cents, criteria_changed"
e2e_expect_equal 5 "$(sg_res '.charged_usd * 100 | round')" "the result's charged_usd in cents (the worker's alone)"
e2e_expect_equal 7 "$(jq -r '.cost.stage_usd.build * 100 | round' "$SG_J/job.json")" "job.cost.stage_usd.build in cents"
e2e_expect_equal "1 2" "$(jq -r '[.cost.runs[] | select(.basis == "verdict_judge")] | "\(length) \(.[0].charged_usd * 100 | round)"' "$SG_J/job.json")" "verdict_judge runs and their charge in cents"
e2e_expect_equal 44 "$(jq -r 'select(.type == "charge" and .basis != "verdict_judge") | .dearest_turn_usd * 1000 | round' "$SG_J/events.jsonl")" "the worker charge event's dearest_turn_usd in tenths of a cent"
e2e_expect_equal absent "$([ -e "$SG_J/verdict/pending.json" ] && echo present || echo absent)" "J/verdict/pending.json"
VJ_COST=$(jq -c '[.cost.usd_total, .cost.stage_usd.build, .cost.dearest_turn_usd]' "$SG_J/job.json")
fe_person_terminal "$SG_KEY" "$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh" rebuild 7
e2e_expect_equal 0 "$E2E_RC" "rebuild exit status"
e2e_expect_equal "$VJ_COST" "$(jq -c '[.cost.usd_total, .cost.stage_usd.build, .cost.dearest_turn_usd]' "$SG_J/job.json")" "usd_total, stage_usd.build and dearest_turn_usd after rebuild"
fi

# ---------------------------------------------------------------- SG-JUDGE2
if sg_run_id SG-JUDGE2; then
for VJ_HALF in fail nhr is_error none exit timelimit size schema changed timeout planted mode signing; do
sg_new "sg-judge2-$VJ_HALF"
# Source: design-step D-28 (d) the reply rules, (f) the record and the commit,
# Outcomes.
e2e_describe "an active goal and valid evidence; verdict half: $VJ_HALF"
vj_build
fe_worker_says "worker-result=$SG_OK"
VJ_CLONE="$SG_WT"
case "$VJ_HALF" in
  fail) fe_verdict_says FAIL; VJ_WANT="goal_not_achieved verdict=FAIL" ;;
  nhr) fe_verdict_says NEEDS-HUMAN-REVIEW; VJ_WANT="goal_not_achieved verdict=NEEDS-HUMAN-REVIEW" ;;
  is_error) fe_verdict_raw '{"type":"result","subtype":"success","is_error":true,"result":"### Overall: PASS"}'
    VJ_WANT="goal_not_achieved verdict=unavailable reason=is_error" ;;
  none) VJ_WANT="goal_not_achieved verdict=unavailable reason=no_overall" ;;
  exit) fe_verdict_says --exit 124 PASS; VJ_WANT="goal_not_achieved verdict=unavailable reason=exit=124" ;;
  timelimit)
    cp "$FE_FIXTURES/bin/timeout" "$E2E_BIN/timeout"; chmod +x "$E2E_BIN/timeout"
    mkdir -p "$E2E_REPO/.claude"
    printf '{"verdict": {"timeoutSeconds": 5}}\n' > "$E2E_REPO/.claude/settings.flow.local.json"
    fe_verdict_says PASS
    printf 'sleep 20\n' > "$E2E_BIN/verdict-script"
    VJ_WANT="goal_not_achieved verdict=unavailable reason=exit=124" ;;
  size) fe_verdict_raw "$(head -c 4194305 /dev/zero | tr '\0' x)"; SG_STATE=none
    VJ_WANT="goal_not_achieved verdict=unavailable reason=reply_too_large" ;;
  schema)
    fe_py 'import jsonschema'
    e2e_expect_equal 0 "$E2E_RC" "jsonschema imports with the launcher's interpreter and the scratch HOME (else the script skips its schema check): $E2E_ERR"
    sg_prep_goal active
    "$(fe_python)" -I -c 'import sys, yaml
p = sys.argv[1]; g = yaml.safe_load(open(p)); del g["objective"]; open(p, "w").write(yaml.safe_dump(g, sort_keys=False))' "$E2E_DIR/prep/goal.yaml"
    fe_worker_says "worker-result=$SG_OK" worker-outputs=none "worker-script=$(sg_build_lines)"
    fe_verdict_says PASS
    VJ_WANT=schema ;;
  changed)
    vj_record_copy "sed -i.bak 's/^  outcome: .*/  outcome: changed by the record/' .flow/goals/issue-7-f2.goal.yaml && rm -f .flow/goals/issue-7-f2.goal.yaml.bak"
    fe_verdict_says PASS
    VJ_WANT="verdict_record_failed goal_changed" ;;
  timeout)
    vj_record_copy "sleep 20"
    sed -i.bak 's/^GOAL_RECORD_SECONDS = 60$/GOAL_RECORD_SECONDS = 2/' "$E2E_ACTIVE_PLUGIN/bin/_flow_factory_launch.py"
    e2e_expect_equal 1 "$(grep -c '^GOAL_RECORD_SECONDS = 2$' "$E2E_ACTIVE_PLUGIN/bin/_flow_factory_launch.py")" "the copy's GOAL_RECORD_SECONDS"
    fe_verdict_says PASS
    VJ_WANT="verdict_record_failed timeout" ;;
  planted)
    vj_record_copy "B=\$(git hash-object .flow/goals/issue-7-f2.goal.yaml)
$VJ_NOGIT python3 -I -c 'import os, sys, zlib
clone, name = sys.argv[1], sys.argv[2]
data = b\"planted: other bytes\\n\"
d = os.path.join(clone, \".git\", \"objects\", name[:2]); os.makedirs(d, exist_ok=True)
p = os.path.join(d, name[2:])
if os.path.exists(p): os.chmod(p, 0o644); os.unlink(p)
open(p, \"wb\").write(zlib.compress(b\"blob %d\\0\" % len(data) + data))' $(printf '%q' "$VJ_CLONE") \"\$B\""
    fe_verdict_says PASS
    VJ_WANT="verdict_record_failed object_mismatch" ;;
  mode)
    vj_record_copy "B=\$($VJ_NOGIT git -C $(printf '%q' "$VJ_CLONE") hash-object -w \"\$PWD/.flow/goals/issue-7-f2.goal.yaml\")
T=\$(mktemp -d)
G=\$($VJ_NOGIT GIT_INDEX_FILE=\"\$T/index\" sh -c 'git -C \"\$1\" read-tree HEAD && git -C \"\$1\" update-index --cacheinfo \"100644,\$2,.flow/goals/issue-7-f2.goal.yaml\" && git -C \"\$1\" rev-parse \"\$(git -C \"\$1\" write-tree):.flow/goals\"' _ $(printf '%q' "$VJ_CLONE") \"\$B\")
O=$(printf '%q' "$VJ_CLONE")/.git/objects/\${G:0:2}/\${G:2}
chmod u+w \"\$O\" 2>/dev/null; rm -f \"\$O\"
$VJ_NOGIT git init -q \"\$T/s\"
P=\$(printf '100755 blob %s\tissue-7-f2.goal.yaml\n' \"\$B\" | $VJ_NOGIT git -C \"\$T/s\" mktree --missing)
cp \"\$T/s/.git/objects/\${P:0:2}/\${P:2}\" \"\$O\"
$VJ_NOGIT git -C $(printf '%q' "$VJ_CLONE") cat-file tree \"\$G\" > $(printf '%q' "$E2E_DIR/planted-tree.txt")"
    fe_verdict_says PASS
    VJ_WANT="verdict_record_failed object_mismatch" ;;
  signing)
    printf '#!/bin/sh\nexit 1\n' > "$E2E_DIR/nogpg"; chmod +x "$E2E_DIR/nogpg"
    fe_verdict_says PASS
    printf 'git config --file %q commit.gpgSign true && git config --file %q gpg.program %q\n' \
      "$(dirname "$SG_IO")/gh/gitconfig" "$(dirname "$SG_IO")/gh/gitconfig" "$E2E_DIR/nogpg" > "$E2E_BIN/verdict-script"
    VJ_WANT=signing ;;
esac
sg_run
unset SG_STATE
case "$VJ_WANT" in
  schema)
    sg_expect stage_failed
    e2e_expect_equal yes "$(vj_like "$(sg_res .detail)" 'verdict_record_failed *post-merge goal YAML does not match schema*')" "the detail names the schema refusal ($(sg_res .detail))" ;;
  signing)
    sg_expect stage_failed
    e2e_expect_equal yes "$(vj_like "$(sg_res .detail)" 'verdict_record_failed error: gpg failed to sign the data*')" "the detail is the signing failure ($(sg_res .detail))" ;;
  *) sg_expect stage_failed "$VJ_WANT" ;;
esac
case "$VJ_HALF" in
  planted|mode)
    e2e_expect_equal "$(sg_git rev-parse HEAD)" "$(sg_git rev-parse "refs/heads/$SG_BRANCH")" "the job branch at HEAD"
    [ "$VJ_HALF" = mode ] && e2e_expect_equal yes "$(LC_ALL=C grep -aq '^100755 issue-7-f2.goal.yaml' "$E2E_DIR/planted-tree.txt" && echo yes || echo no)" "the planted tree (git cat-file tree) holds the goal entry with mode 100755" ;;
esac
vj_not_moved
vj_row39
done
fi

# ---------------------------------------------------------------- SG-JUDGE3
if sg_run_id SG-JUDGE3; then
for VJ_HALF in no_bundle link fifo no_holdout empty_holdout; do
sg_new "sg-judge3-$VJ_HALF"
# Source: design-step D-28 (the out/ evidence files).
e2e_describe "evidence half: $VJ_HALF"
vj_build
sg_prep_goal active
VJ_EV=""
case "$VJ_HALF" in
  no_bundle) VJ_EV="printf 'none\n' > \"\$FLOW_FACTORY_IO/out/verdict-holdout.md\""; VJ_WANT=verdict_bundle_missing ;;
  link) VJ_EV="printf '## Criterion 1: alpha works\n' > $(printf '%q' "$E2E_DIR/bundle.md")
ln -s $(printf '%q' "$E2E_DIR/bundle.md") \"\$FLOW_FACTORY_IO/out/verdict-bundle.md\"
printf 'none\n' > \"\$FLOW_FACTORY_IO/out/verdict-holdout.md\""; VJ_WANT="verdict_bundle_invalid link" ;;
  fifo) VJ_EV="mkfifo \"\$FLOW_FACTORY_IO/out/verdict-bundle.md\"
printf 'none\n' > \"\$FLOW_FACTORY_IO/out/verdict-holdout.md\""; VJ_WANT="verdict_bundle_invalid not_regular" ;;
  no_holdout) VJ_EV="printf '## Criterion 1: alpha works\n' > \"\$FLOW_FACTORY_IO/out/verdict-bundle.md\""; VJ_WANT=verdict_holdout_missing ;;
  empty_holdout) VJ_EV="printf '## Criterion 1: alpha works\n' > \"\$FLOW_FACTORY_IO/out/verdict-bundle.md\"
: > \"\$FLOW_FACTORY_IO/out/verdict-holdout.md\""; VJ_WANT="verdict_holdout_invalid empty" ;;
esac
fe_worker_says "worker-result=$SG_OK" worker-outputs=none "worker-script=printf 'c\n' > code.txt && git add code.txt && git -c commit.gpgsign=false commit -q -m code
$(sg_goal_lines)
$VJ_EV"
fe_verdict_says PASS
sg_run
sg_expect stage_failed "$VJ_WANT"
e2e_expect_equal 0 "$(sg_verdicts)" "verdict judge calls"
done

sg_new sg-judge3-stale
e2e_describe "attempt 1 writes both evidence files and ends with an error; the row 39 relaunch writes only an active goal and a commit"
vj_build
sg_prep_goal active
fe_worker_says "worker-result=$SG_FAILED" worker-outputs=none "worker-script=$(sg_attempt)
printf '%s\n' \"\$A\" > code.txt && git add code.txt && git -c commit.gpgsign=false commit -q -m code
$(sg_goal_lines)
[ \$A = 1 ] || exit 0
$(sg_evidence_lines)"
fe_verdict_says PASS
sg_run
sg_expect stage_failed
fe_worker_says "worker-result=$SG_OK"
sg_next
e2e_expect_equal 39 "$(sg_rows | cut -d' ' -f1)" "the first row next applies"
sg_wait "$SG_KEY-build-2"
sg_expect stage_failed verdict_bundle_missing "$SG_KEY-build-2"
fi

# ---------------------------------------------------------------- SG-JUDGE4
if sg_run_id SG-JUDGE4; then
sg_new sg-judge4-changed
# Source: design-step D-28 (the criteria come from job.spec_commit; the
# change is reported in verdict.criteria_changed), D-34 (items compared
# without their boxes).
e2e_describe "criteria alpha and beta; the build deletes beta and ticks alpha"
sg_seed build
fe_seed_spec --criteria 'alpha works' 'beta works' "$SG_WT" "$SG_KEY"
fe_worker_says "worker-result=$SG_OK" "worker-script=sed -i.bak -e '/^- \[ \] beta works\$/d' -e 's/^- \[ \] alpha works\$/- [x] alpha works/' $SG_JOURNAL && rm -f $SG_JOURNAL.bak"
fe_verdict_says --rows 2 PASS
sg_run
sg_expect stage_succeeded
VJ_C=$(awk '/^<<<UNTRUSTED_ACCEPTANCE_CRITERIA>>>$/ { p = 1; next } /^<<<END_UNTRUSTED_ACCEPTANCE_CRITERIA>>>$/ { p = 0 } p' "$E2E_BIN/verdict-stdin-1.txt" | tr '\n' ';')
e2e_expect_equal "- [ ] alpha works;- [ ] beta works;" "$VJ_C" "the criteria fence of the judge's input"
e2e_expect_equal true "$(sg_res .verdict.criteria_changed)" "verdict.criteria_changed"

sg_new sg-judge4-commit-null
e2e_describe "job.spec_commit is null (job.spec_hash set)"
vj_build
sg_job "d['spec_commit'] = None"
fe_worker_says "worker-result=$SG_OK"
fe_verdict_says PASS
sg_run
sg_expect stage_failed spec_hash_unrecorded
e2e_expect_equal 0 "$(sg_verdicts)" "verdict judge calls"

sg_new sg-judge4-mismatch
e2e_describe "job.spec_hash is 64 zero digits"
vj_build
sg_job "d['spec_hash'] = '0' * 64"
fe_worker_says "worker-result=$SG_OK"
fe_verdict_says PASS
sg_run
sg_expect stage_failed verdict_spec_mismatch
e2e_expect_equal 0 "$(sg_verdicts)" "verdict judge calls"

sg_new sg-judge4-tick
e2e_describe "the build only ticks alpha"
vj_build
fe_worker_says "worker-result=$SG_OK" "worker-script=sed -i.bak 's/^- \[ \] alpha works\$/- [x] alpha works/' $SG_JOURNAL && rm -f $SG_JOURNAL.bak"
fe_verdict_says PASS
sg_run
sg_expect stage_succeeded
e2e_expect_equal false "$(sg_res .verdict.criteria_changed)" "verdict.criteria_changed"

sg_new sg-judge4-no-items
e2e_describe "the recorded ## Factory criteria is marked and holds no item"
sg_seed build
mkdir -p "$SG_WT/.decisions"
printf '## Specification\n\n<!-- flow-factory job=issue-7-j1 -->\nS.\n\n## Factory criteria\n\n<!-- flow-factory job=issue-7-j1 -->\nNo items.\n\n## Design\n\n<!-- flow-factory job=issue-7-j1 -->\nD.\n' > "$SG_WT/$SG_JOURNAL"
sg_git add "$SG_JOURNAL"
sg_git commit -q -m "spec by hand"
fe_py "import _flow_factory_spec as S
print(S.spec_hash('$SG_F', '$SG_WT', '$SG_J/clone-config', 'HEAD', 7, 'issue-7-j1'))"
sg_job "d['spec_hash'] = '$E2E_OUT'; d['spec_commit'] = '$(sg_head)'"
fe_worker_says "worker-result=$SG_OK"
fe_verdict_says PASS
sg_run
sg_expect stage_failed verdict_no_criteria
e2e_expect_equal 0 "$(sg_verdicts)" "verdict judge calls"
fi

# ---------------------------------------------------------------- SG-JUDGE5
if sg_run_id SG-JUDGE5; then
for VJ_HALF in goal branch move switch swap; do
sg_new "sg-judge5-$VJ_HALF"
# Source: design-step D-28 (e) the re-check, (f)(1) the bytes step (5) read,
# (f)(6) the branch move with its old value; for the swap half also 1e's
# design-step E-12 (the head step after the verdict commit; a failed copy
# fails the stage with today's git-failure detail).
e2e_describe "the clone changes while the judge runs or the record runs: $VJ_HALF"
vj_build
fe_worker_says "worker-result=$SG_OK"
fe_verdict_says PASS
VJ_CLONE="$SG_WT"
VJ_Q=$(printf '%q' "$VJ_CLONE")
case "$VJ_HALF" in
  goal) printf 'printf "late: x\\n" >> %q\n' "$VJ_CLONE/$SG_GOAL" > "$E2E_BIN/verdict-script" ;;
  branch) printf 'git -C %s branch other && git -C %s symbolic-ref HEAD refs/heads/other\n' "$VJ_Q" "$VJ_Q" > "$E2E_BIN/verdict-script" ;;
  move) vj_record_copy "$VJ_NOGIT git -C $VJ_Q -c user.name=x -c user.email=x@example.invalid -c commit.gpgsign=false commit -q --allow-empty -m x" ;;
  switch) vj_record_copy "$VJ_NOGIT git -C $VJ_Q branch other && $VJ_NOGIT git -C $VJ_Q symbolic-ref HEAD refs/heads/other" ;;
  swap)
    cat > "$E2E_BIN/verdict-script" <<EOF
id=\$(git -C $VJ_Q rev-parse HEAD:$SG_GOAL)
o=$VJ_Q/.git/objects/\${id:0:2}/\${id:2}
[ -f "\$o" ] || { echo missing > $(printf '%q' "$E2E_DIR/swap.txt"); exit 0; }
t=\$(mktemp -d); git init -q "\$t"
git -C $VJ_Q show HEAD:$SG_GOAL | sed 's|^  branch: .*|  branch: other|' > "\$t/g.yaml"
n=\$(git -C "\$t" hash-object -w g.yaml)
chmod u+w "\$o"; rm -f "\$o"; cp "\$t/.git/objects/\${n:0:2}/\${n:2}" "\$o"
git -C $VJ_Q cat-file blob "\$id" > $(printf '%q' "$E2E_DIR/swap.txt")
EOF
    ;;
esac
VJ_FIN=""
sg_run
VJ_FIN=$(sg_git log --format='%H %s' | awk '$2 == "chore(flow):" && /record journal and goal/ { print $1; exit }')
case "$VJ_HALF" in
  goal)
    sg_expect stage_failed verdict_head_moved
    vj_not_moved
    vj_row39 ;;
  branch|switch)
    sg_expect stage_failed verdict_head_moved
    e2e_expect_equal "$VJ_FIN $VJ_FIN" "$(sg_git rev-parse "refs/heads/$SG_BRANCH") $(sg_git rev-parse refs/heads/other)" "the job branch and other"
    # The branch half's HEAD moved while the judge ran, so step (e) stops it
    # before the goal record of (f) makes J/verdict/<did>/rec.
    [ "$VJ_HALF" = branch ] && e2e_expect_equal absent "$([ -e "$SG_J/verdict/$SG_ID/rec" ] && echo present || echo absent)" "the goal record folder (the step stopped at (e))" ;;
  move)
    sg_expect stage_failed verdict_head_moved
    e2e_expect_equal x "$(sg_git log -1 --format=%s "refs/heads/$SG_BRANCH")" "the job branch's commit"
    VJ_V=$(sg_git cat-file --batch-all-objects --batch-check='%(objectname) %(objecttype)' | awk '$2 == "commit" { print $1 }' | while read -r c; do
      [ "$(sg_git log -1 --format=%s "$c")" = "chore(flow): record goal verdict for #7" ] && printf '%s\n' "$c"; done)
    VJ_REFS=""
    for c in $VJ_V; do VJ_REFS="$VJ_REFS$(sg_git for-each-ref --points-at "$c")"; done
    e2e_expect_equal "" "$VJ_REFS" "refs naming a verdict commit" ;;
  swap)
    # The record still uses the bytes step (5) read (D-28 (f)(1)), so the
    # verdict commit holds the job branch and achieved. The head step that
    # follows (E-12) copies the clone's HEAD into the main checkout with a
    # fetch; the swapped loose file under the goal blob's name holds bytes
    # that hash to another id, so the clone's pack lacks the blob the
    # commit names and the fetch fails (git reports "did not send all
    # necessary objects"). fgit.copy_head raises that as a cannot_check
    # copy_failed, launch.copied_head turns it into fgit.GitFailed, and
    # Launcher.post_stage logs "head step failed: <type>: <text>" and fails
    # the stage as stage_checks_failed <type>, outcome error, also in the
    # verdict record; finish takes terminal_reason from the worker's reply,
    # which has none, and writes head only for stage_succeeded.
    e2e_expect_equal yes "$(grep -q '^  branch: other$' "$E2E_DIR/swap.txt" && echo yes || echo no)" "the swapped blob reads branch other ($(head -c 200 "$E2E_DIR/swap.txt" 2>/dev/null))"
    sg_expect stage_failed "stage_checks_failed GitFailed"
    e2e_expect_equal "error null none PASS stage_checks_failed GitFailed" \
      "$(sg_res '"\(.outcome) \(.terminal_reason) \(.head // "none") \(.verdict.overall) \(.verdict.detail)"')" \
      "the result's outcome, terminal_reason, head, verdict and verdict detail"
    e2e_expect_equal 1 "$(grep -c ' head step failed: GitFailed: cannot_check copy_failed ' "$SG_J/results/$SG_ID.launcher.log" 2>/dev/null)" "head step failure lines in the launcher log"
    e2e_expect_equal "chore(flow): record goal verdict for #7" "$(sg_git log -1 --format=%s)" "HEAD's subject (the verdict commit was made)"
    e2e_expect_equal "$SG_BRANCH achieved" "$(vj_goal_at HEAD "g['scope']['branch'] + ' ' + g['lifecycle']['status']")" "the goal at the verdict commit" ;;
esac
done
fi

# ---------------------------------------------------------------- SG-JUDGE6
# vj_lost_seed — HEAD a verdict commit V (achieved goal) on top of a
# finalize commit Jc (active goal) on top of a code commit; sets VJ_V, VJ_JC,
# VJ_PRE (the commit before the code commit) and VJ_SHA (the sha256 of V's
# goal blob).
vj_lost_seed() {
  VJ_PRE=$(sg_head)
  sg_commit_base code.txt code
  fe_write_goal "$SG_WT/$SG_GOAL" "issue-7-f2" "$SG_BRANCH" active
  sg_git add "$SG_GOAL"
  sg_git commit -q -m "chore(flow): record journal and goal for #7"
  VJ_JC=$(sg_head)
  fe_write_goal "$SG_WT/$SG_GOAL" "issue-7-f2" "$SG_BRANCH" achieved
  sg_git add "$SG_GOAL"
  sg_git commit -q -m "chore(flow): record goal verdict for #7"
  VJ_V=$(sg_head)
  VJ_SHA=$(sg_git show "HEAD:$SG_GOAL" | shasum -a 256 | cut -d' ' -f1)
}
vj_pending() {
  mkdir -p "$SG_J/verdict"
  jq -n --arg d "$SG_KEY-build-1" --arg j "$1" --arg g "$SG_GOAL" --arg s "$2" --arg c "$3" \
    '{directive: $d, judged_head: $j, goal_path: $g, goal_sha256: $s, commit: $c}' > "$SG_J/verdict/pending.json"
}
if sg_run_id SG-JUDGE6; then
sg_new sg-judge6-lost-after-move
# Source: design-step D-28 "A verdict commit whose result was lost", "Time and
# cost limits" (charge_lost_run charges the verdict reply too); T:39l.
e2e_describe "the launcher stopped after the branch moved to V: pending.json names Jc and V, the verdict reply cost 0.03, the lease expired with its launcher and child gone"
sg_seed build 7 "d['stage_launches'] = {'build': 1}; d['holds_slot'] = True; d['sessions'] = {'build': '00000000-0000-4000-8000-000000000007'}" \
  "d['max_budget_usd'] = 0.5; d['started_at'] = '2026-11-16T00:00:00Z'; d['model'] = 'claude-opus-5-5'"
fe_seed_spec "$SG_WT" "$SG_KEY"
vj_lost_seed
vj_pending "$VJ_JC" "$VJ_SHA" "$VJ_V"
mkdir -p "$SG_J/results"
printf '{"type":"result","subtype":"success","is_error":false,"result":"### Overall: PASS","total_cost_usd":0.03}\n' > "$SG_J/results/$SG_ID.verdict.json"
jq -n --arg h "$VJ_PRE" '{stage: "build", head: $h}' > "$SG_J/stage-start-head"
VJ_DEAD=$(_fe_in_scratch sh -c 'echo $$')
cat > "$SG_J/directives/$SG_ID.lease.json" <<JSON
{"directive": "$SG_ID", "kind": "worker", "host": "h", "launcher_pid": $VJ_DEAD, "launcher_start": "Mon Nov 16 00:00:00 2026",
 "started_at": "2026-11-16T00:00:00Z", "heartbeat_at": "2026-11-16T00:00:00Z", "child_pid": $VJ_DEAD, "child_pgid": $VJ_DEAD,
 "child_start": "Mon Nov 16 00:00:00 2026", "revoked_at": null}
JSON
sg_settings '.flow.factory.leaseSeconds = 3'
fe_worker_says "worker-result=$SG_OK" worker-outputs=none "worker-script=$(sg_evidence_lines)
git rev-parse HEAD > \"\$FLOW_FACTORY_IO/out/precheck.txt\""
fe_verdict_says PASS
sg_next
e2e_expect_equal 39l "$(sg_rows | cut -d' ' -f1)" "the first row next applies"
e2e_expect_equal "limit_plus_turn 3" "$(jq -r '[.cost.runs[] | select(.directive == "'"$SG_ID"'")] | "\(map(select(.basis != "verdict_judge"))[0].basis) \(map(select(.basis == "verdict_judge"))[0].charged_usd * 100 | round)"' "$SG_J/job.json")" "the lost run's charges (worker basis, verdict cents)"
sg_wait "$SG_KEY-build-2"
e2e_expect_equal "$VJ_JC" "$(head -n 1 "$SG_IO/out/precheck.txt" 2>/dev/null)" "HEAD the resumed worker saw"
sg_expect stage_succeeded "" "$SG_KEY-build-2"
e2e_expect_equal "chore(flow): record goal verdict for #7 $VJ_JC" "$(sg_git log -1 --format='%s %P')" "HEAD's subject and parent"
e2e_expect_equal absent "$([ -e "$SG_J/verdict/pending.json" ] && echo present || echo absent)" "J/verdict/pending.json"

sg_new sg-judge6-lost-before-move
e2e_describe "the launcher stopped before the branch moved: HEAD is Jc, pending.json names Jc and a commit no ref names"
sg_seed build 7 "d['stage_launches'] = {'build': 1}; d['holds_slot'] = True; d['sessions'] = {'build': '00000000-0000-4000-8000-000000000007'}" \
  "d['max_budget_usd'] = 0.5; d['started_at'] = '2026-11-16T00:00:00Z'; d['model'] = 'claude-opus-5-5'"
fe_seed_spec "$SG_WT" "$SG_KEY"
vj_lost_seed
sg_git reset -q --hard "$VJ_JC"
vj_pending "$VJ_JC" "$VJ_SHA" "$VJ_V"
jq -n --arg h "$VJ_PRE" '{stage: "build", head: $h}' > "$SG_J/stage-start-head"
VJ_DEAD=$(_fe_in_scratch sh -c 'echo $$')
cat > "$SG_J/directives/$SG_ID.lease.json" <<JSON
{"directive": "$SG_ID", "kind": "worker", "host": "h", "launcher_pid": $VJ_DEAD, "launcher_start": "Mon Nov 16 00:00:00 2026",
 "started_at": "2026-11-16T00:00:00Z", "heartbeat_at": "2026-11-16T00:00:00Z", "child_pid": $VJ_DEAD, "child_pgid": $VJ_DEAD,
 "child_start": "Mon Nov 16 00:00:00 2026", "revoked_at": null}
JSON
sg_settings '.flow.factory.leaseSeconds = 3'
fe_worker_says "worker-result=$SG_OK" worker-outputs=none "worker-script=$(sg_evidence_lines)
git rev-parse HEAD > \"\$FLOW_FACTORY_IO/out/precheck.txt\"
test -e $(printf '%q' "$SG_J/verdict/pending.json"); echo \$? >> \"\$FLOW_FACTORY_IO/out/precheck.txt\""
fe_verdict_says PASS
sg_next
sg_wait "$SG_KEY-build-2"
e2e_expect_equal "$VJ_JC 1" "$(tr '\n' ' ' < "$SG_IO/out/precheck.txt" 2>/dev/null | sed 's/ $//')" "HEAD and pending.json's test status the resumed worker saw"
sg_expect stage_succeeded "" "$SG_KEY-build-2"
e2e_expect_equal absent "$([ -e "$SG_J/verdict/pending.json" ] && echo present || echo absent)" "J/verdict/pending.json"

sg_new sg-judge6-result-uncharged
e2e_describe "a whole PASS build result the launcher wrote without charging the job, with its pending stage_succeeded"
sg_seed build 7 "d['stage_launches'] = {'build': 1}" \
  "d['max_budget_usd'] = 0.5; d['started_at'] = '2026-11-16T00:00:00Z'; d['model'] = 'claude-opus-5-5'"
fe_seed_spec "$SG_WT" "$SG_KEY"
vj_lost_seed
mkdir -p "$SG_J/results"
jq -n --arg d "$SG_ID" --arg v "$VJ_V" --arg j "$VJ_JC" --arg c "$FE_SPEC_COMMIT" --arg s "$VJ_SHA" '
  {directive: $d, outcome: "completed", written_at: "2026-11-16T00:10:00Z", event: "stage_succeeded",
   session_id: "00000000-0000-4000-8000-000000000007", num_turns: 1, api_error_status: null, is_error: false,
   permission_denials: [], terminal_reason: null, charged_usd: 0.10, charge_basis: "first_total",
   total_cost_usd: 0.10, since_last_usd: null,
   verdict: {overall: "PASS", detail: "", charged_usd: 0.02, criteria_changed: false, criteria_commit: $c,
             judged_head: $j, commit: $v, goal_sha256: $s}}' > "$SG_J/results/$SG_ID.json"
fe_py "import _flow_factory_jobs as j
p = j.resolve(create=False)
j.store_pending(p, 7, 'stage_succeeded', {'directive': '$SG_ID', 'outcome': 'completed'}, 'launcher', {'pid': 1, 'start': 'x', 'ancestry': [1]}, {})"
e2e_expect_equal 0 "$E2E_RC" "store_pending ($E2E_ERR)"
# The launcher stopped before it removed pending.json (D-28), which names V.
vj_pending "$VJ_JC" "$VJ_SHA" "$VJ_V"
sg_next
e2e_expect_equal "10 first_total;2 verdict_judge;" "$(jq -r '.cost.runs[] | "\(.charged_usd * 100 | round) \(.basis)"' "$SG_J/job.json" | tr '\n' ';')" "cost.runs"
e2e_expect_equal 12 "$(jq -r '.cost.stage_usd.build * 100 | round' "$SG_J/job.json")" "cost.stage_usd.build in cents"
e2e_expect_equal 20 "$(sg_rows | cut -d' ' -f1)" "the row next applies"
# Plan W3-2 (W2-2 step 5's decision checks): the 1d facts read the seeded
# inputs (the hash at HEAD is job.spec_hash, no approval required, the items
# unchanged), so row 20 applies; goal_freeze is the result's verdict
# (design-step D-12) and pending.json, naming that commit, is gone (D-28).
e2e_expect_equal open_pr "$(jq -r .state "$SG_J/job.json")" "state after row 20"
e2e_expect_equal "{\"commit\":\"$VJ_V\",\"sha256\":\"$VJ_SHA\"}" "$(jq -cS .goal_freeze "$SG_J/job.json")" "goal_freeze from the result's verdict"
e2e_expect_equal absent "$([ -e "$SG_J/verdict/pending.json" ] && echo present || echo absent)" "J/verdict/pending.json"

for VJ_HALF in frozen mismatch; do
sg_new "sg-judge6-$VJ_HALF"
e2e_describe "HEAD is V on Jc; pending.json names Jc and V; $([ "$VJ_HALF" = frozen ] && printf 'job.goal_freeze names V' || printf 'no goal_freeze, and goal_sha256 is 64 zeros'); a cause_row first build launch"
sg_seed build
fe_seed_spec "$SG_WT" "$SG_KEY"
vj_lost_seed
if [ "$VJ_HALF" = frozen ]; then
  sg_job "d['goal_freeze'] = {'sha256': '$VJ_SHA', 'commit': '$VJ_V'}"
  vj_pending "$VJ_JC" "$VJ_SHA" "$VJ_V"
else
  vj_pending "$VJ_JC" "$(printf '0%.0s' $(seq 64))" "$VJ_V"
fi
fe_worker_says "worker-result=$SG_OK" worker-outputs=none "worker-script=git rev-parse HEAD > \"\$FLOW_FACTORY_IO/out/precheck.txt\"
test -e $(printf '%q' "$SG_J/verdict/pending.json"); echo \$? >> \"\$FLOW_FACTORY_IO/out/precheck.txt\"
git rev-parse refs/heads/$SG_BRANCH >> \"\$FLOW_FACTORY_IO/out/precheck.txt\""
fe_verdict_says PASS
sg_run
e2e_expect_equal "$VJ_V 1 $VJ_V" "$(tr '\n' ' ' < "$SG_IO/out/precheck.txt" 2>/dev/null | sed 's/ $//')" "HEAD, pending.json's test status and the job branch at the launch"
done
fi

# ---------------------------------------------------------------- SG-JUDGE7
if sg_run_id SG-JUDGE7; then
VJ_T=$'| # | Criterion | Verdict | Evidence Used | Rationale |\n|---|---|---|---|---|'
for VJ_HALF in two_overall fail_row two_rows no_table pipe escaped forged; do
sg_new "sg-judge7-$VJ_HALF"
# Source: design-step D-28 (d) (PASS only with one PASS row per criterion;
# a row's verdict is the one cell that is exactly a verdict word).
e2e_describe "reply shape half: $VJ_HALF"
sg_seed build
case "$VJ_HALF" in
  pipe|escaped) fe_seed_spec --criteria 'a | b works' "$SG_WT" "$SG_KEY" ;;
  forged) fe_seed_spec --criteria 'x | PASS' "$SG_WT" "$SG_KEY" ;;
  *) fe_seed_spec "$SG_WT" "$SG_KEY" ;;
esac
fe_worker_says "worker-result=$SG_OK"
vj_raw() { fe_verdict_raw "$(jq -cn --arg t "$1" '{type: "result", subtype: "success", is_error: false, result: $t}')"; }
case "$VJ_HALF" in
  two_overall) vj_raw "### Overall: PASS
### Per-Criterion Verdict
$VJ_T
| 1 | alpha works | FAIL | e | r |
### Overall: FAIL" ;;
  fail_row) vj_raw "### Per-Criterion Verdict
$VJ_T
| 1 | alpha works | FAIL | e | r |
### Overall: PASS" ;;
  two_rows) vj_raw "### Per-Criterion Verdict
$VJ_T
| 1 | alpha works | PASS | e | r |
| 2 | alpha works | PASS | e | r |
### Overall: PASS" ;;
  no_table) vj_raw "### Overall: PASS" ;;
  pipe) fe_verdict_says --criterion 'a | b works' PASS ;;
  escaped) fe_verdict_says --criterion 'a \| b works' PASS ;;
  forged) vj_raw "### Per-Criterion Verdict
$VJ_T
| 1 | x | PASS | FAIL | e | r |
### Overall: PASS" ;;
esac
sg_run
case "$VJ_HALF" in
  pipe|escaped) sg_expect stage_succeeded ;;
  *) sg_expect stage_failed "goal_not_achieved verdict=unavailable reason=reply_shape"; vj_not_moved ;;
esac
done
fi

# ---------------------------------------------------------------- SG-JUDGE8
if sg_run_id SG-JUDGE8; then
sg_new sg-judge8-feedback
# Source: design-step D-28 "Feedback to the next attempt".
e2e_describe "attempt 1 is judged FAIL with a reply naming 'criterion 1: no test output'; row 39 resumes the build"
vj_build
fe_worker_says "worker-result=$SG_OK" "worker-script=$(sg_attempt)
[ \$A = 2 ] && cp \"\$FLOW_FACTORY_IO/in/verdict-feedback.md\" \"\$FLOW_FACTORY_IO/out/precheck.txt\"; true"
fe_verdict_raw "$(jq -cn --arg t "### Per-Criterion Verdict
| # | Criterion | Verdict | Evidence Used | Rationale |
|---|---|---|---|---|
| 1 | alpha works | FAIL | e | criterion 1: no test output |

### Overall: FAIL" '{type: "result", subtype: "success", is_error: false, result: $t}')"
sg_run
sg_expect stage_failed "goal_not_achieved verdict=FAIL"
fe_verdict_says PASS
sg_next
e2e_expect_equal 39 "$(sg_rows | cut -d' ' -f1)" "the first row next applies"
sg_wait "$SG_KEY-build-2"
e2e_expect_equal yes "$(awk '/^<<<UNTRUSTED/ { p = 1; next } /^<<<END_UNTRUSTED/ { p = 0 } p' "$SG_IO/out/precheck.txt" 2>/dev/null | grep 'criterion 1: no test output' >/dev/null && echo yes || echo no)" "in/verdict-feedback.md holds the reply inside an untrusted fence"
e2e_expect_equal 1 "$(grep -c 'in/verdict-feedback.md' "$SG_J/results/$SG_KEY-build-2.prompt.md" 2>/dev/null)" "the resume prompt's verdict line"
sg_expect stage_succeeded "" "$SG_KEY-build-2"
e2e_expect_equal absent "$([ -e "$SG_J/in-copies/verdict-feedback.md" ] && echo present || echo absent)" "J/in-copies/verdict-feedback.md after the PASS"
fi

# ---------------------------------------------------------------- SG-JUDGE9
if sg_run_id SG-JUDGE9; then
sg_new sg-judge9-group
# Source: design-step D-28 (c) (watch waits for the judge's whole group).
e2e_describe "the judge's script leaves a child in its process group that appends to the goal file 3 s later"
vj_build
fe_worker_says "worker-result=$SG_OK"
fe_verdict_says PASS
printf '( sleep 3; printf "late: x\\n" >> %q ) &\n' "$SG_WT/$SG_GOAL" > "$E2E_BIN/verdict-script"
sg_run
sg_expect stage_failed verdict_head_moved
fi

# ---------------------------------------------------------------- SG-REBUILD1, SG-REBUILD2
# vj_rebuild_seed [criteria...] — a second build of one job: an achieved
# goal committed on the job branch as an earlier build's verdict commit,
# job.goal_freeze naming it, no J/stage-start-head, a cause_row first
# directive.
vj_rebuild_seed() {
  sg_seed build 7 "d['attempt'] = 0"
  if [ "$#" -gt 0 ]; then fe_seed_spec --criteria "$@" "$SG_WT" "$SG_KEY"; else fe_seed_spec "$SG_WT" "$SG_KEY"; fi
  fe_write_goal "$SG_WT/$SG_GOAL" "issue-7-f2" "$SG_BRANCH" achieved
  sg_git add "$SG_GOAL"
  sg_git commit -q -m "chore(flow): record goal verdict for #7"
  sg_job "d['goal_freeze'] = {'sha256': '$(sg_git show "HEAD:$SG_GOAL" | shasum -a 256 | cut -d' ' -f1)', 'commit': '$(sg_head)'}"
  rm -f "$SG_J/stage-start-head"
}
if sg_run_id SG-REBUILD1; then
sg_new sg-rebuild1-later-build
# Source: design-step D-13 (no count for a later build; its goal must be
# written again), D-28 (the feedback file is removed before rewrite_in at a
# first launch).
e2e_describe "a second build writes a new active goal and the evidence files and commits no code; an earlier build's verdict-feedback.md is in J/in-copies"
vj_rebuild_seed
mkdir -p "$SG_J/in-copies"
printf 'old feedback\n' > "$SG_J/in-copies/verdict-feedback.md"
sg_prep_goal active
fe_worker_says "worker-result=$SG_OK" worker-outputs=none "worker-script=$(sg_goal_lines)
$(sg_evidence_lines)
test -e \"\$FLOW_FACTORY_IO/in/verdict-feedback.md\"; echo \$? > \"\$FLOW_FACTORY_IO/out/precheck.txt\""
fe_verdict_says PASS
sg_run
sg_expect stage_succeeded
e2e_expect_equal 1 "$(cat "$SG_IO/out/precheck.txt" 2>/dev/null)" "test -e in/verdict-feedback.md in the worker"

sg_new sg-rebuild1-writes-nothing
e2e_describe "a second build that writes nothing"
vj_rebuild_seed
fe_worker_says "worker-result=$SG_OK" worker-outputs=none
fe_verdict_says PASS
sg_run
sg_expect stage_failed "goal_not_active achieved"
fi
if sg_run_id SG-REBUILD2; then
sg_new sg-rebuild2-after-20c
# Source: design-step D-34, D-28 (the build after a row-20c approval reads
# the approved criteria at job.spec_commit).
e2e_describe "the build row 15 starts after row 20c: approved criteria alpha and gamma, goal_freeze set, attempt 0; the worker writes a new active goal and the evidence files and commits no code"
vj_rebuild_seed 'alpha works' 'gamma works'
VJ_SC="$FE_SPEC_COMMIT"
sg_prep_goal active
fe_worker_says "worker-result=$SG_OK" worker-outputs=none "worker-script=$(sg_goal_lines)
$(sg_evidence_lines)"
fe_verdict_says --rows 2 PASS
sg_run
sg_expect stage_succeeded
e2e_expect_equal "- [ ] alpha works;- [ ] gamma works;" "$(awk '/^<<<UNTRUSTED_ACCEPTANCE_CRITERIA>>>$/ { p = 1; next } /^<<<END_UNTRUSTED_ACCEPTANCE_CRITERIA>>>$/ { p = 0 } p' "$E2E_BIN/verdict-stdin-1.txt" | tr '\n' ';')" "the criteria fence of the judge's input"
e2e_expect_equal "$VJ_SC false" "$(sg_res '"\(.verdict.criteria_commit) \(.verdict.criteria_changed)"')" "verdict.criteria_commit and criteria_changed"
fi

# ---------------------------------------------------------------- SG-TOOLONG2
if sg_run_id SG-TOOLONG2; then
VJ_TPL="$E2E_PLUGIN_DIR/templates/factory/spec-approval.comment.md"
VJ_EMPTY=$'## Specification\nThe seeded specification.\n## Factory criteria\n- [ ] alpha works\n## Design\n\n'
VJ_CRIT="The build was judged against the criteria at 000000000000. It changed the criteria, so after approval the job builds again and that build is judged against the approved criteria."
for VJ_HALF in over fits; do
sg_new "sg-toolong2-$VJ_HALF"
# Source: design-step D-13 (a build on a job that needs approval checks both
# bodies), D-19 (the judged-criteria line), D-07 step 7.
e2e_describe "a job that needs spec approval; the build pads the marked ## Design so the notice with the judged-criteria line is $([ "$VJ_HALF" = over ] && printf 'one character over' || printf 'exactly at') the limit"
vj_build "d['spec_approval'] = {'spec_hash': '0' * 12, 'channel': 'terminal', 'at': '2026-11-16T00:00:00Z'}"
VJ_L=$(so_notice_room "$VJ_TPL" "$VJ_EMPTY" "$VJ_CRIT")
[ "$VJ_HALF" = over ] && VJ_L=$((VJ_L + 1))
printf '%s' "$(so_pad "$VJ_L")" > "$E2E_DIR/pad.txt"
fe_worker_says "worker-result=$SG_OK" "worker-script=\"\$CLAUDE_PLUGIN_ROOT/bin/journal-append.sh\" --issue 7 --replace-heading '## Design' --text \"<!-- flow-factory job=$SG_KEY -->
\$(cat $(printf '%q' "$E2E_DIR/pad.txt"))\""
fe_verdict_says PASS
sg_run
if [ "$VJ_HALF" = over ]; then
  sg_expect stage_failed spec_too_long
  e2e_expect_equal 0 "$(sg_verdicts)" "verdict judge calls"
else
  sg_expect stage_succeeded
fi
done
fi

# ---------------------------------------------------------------- SG-IDENT1
if sg_run_id SG-IDENT1; then
for VJ_HALF in none person name-only email-only; do
sg_new "sg-ident1-$VJ_HALF"
# Source: design-step D-15 (the finalize commit takes the person's identity
# from the job's gitconfig) and D-28 step (4) (the verdict commit-tree runs
# with GIT_CONFIG_GLOBAL set to that same gitconfig, so it takes the
# worker's identity too).
# A machine where git cannot work out an identity (no user.email in any
# config, a host name with no domain) is made here by removing the clone's
# own identity and setting user.useConfigOnly in it (the engine's git drops
# GIT_CONFIG_COUNT, so the setting cannot come from the environment). The
# expected authors: the person's when their global config names both a name
# and an email, else the engine's fixed identity flow-factory
# <engine@flow-factory.invalid> (bin/_flow_factory_git.py SNAPSHOT_IDENTITY,
# the snapshot commit's), whole: a name and an email are one identity, so a
# config with only one of them never lends it to the engine's other half
# (the lead's fix list of 2026-12-08, item 3).
if [ "$VJ_HALF" = none ]; then
  e2e_describe "a PASS build where git cannot work out an identity: no identity in the clone or the person's config, user.useConfigOnly true"
  VJ_WHO="flow-factory <engine@flow-factory.invalid>"
elif [ "$VJ_HALF" = person ]; then
  e2e_describe "a PASS build where the clone has no identity and user.useConfigOnly true, and the person's global config names Person One"
  VJ_WHO="Person One <p1@example.invalid>"
  printf '[user]\n\tname = Person One\n\temail = p1@example.invalid\n' >> "$E2E_HOME/.gitconfig"
elif [ "$VJ_HALF" = name-only ]; then
  e2e_describe "a PASS build where the clone has no identity and user.useConfigOnly true, and the person's global config names Person One with no email"
  VJ_WHO="flow-factory <engine@flow-factory.invalid>"
  printf '[user]\n\tname = Person One\n' >> "$E2E_HOME/.gitconfig"
else
  e2e_describe "a PASS build where the clone has no identity and user.useConfigOnly true, and the person's global config names p1@example.invalid with no name"
  VJ_WHO="flow-factory <engine@flow-factory.invalid>"
  printf '[user]\n\temail = p1@example.invalid\n' >> "$E2E_HOME/.gitconfig"
fi
vj_build
sg_git config --unset user.email
sg_git config --unset user.name
sg_git config user.useConfigOnly true
cp "$SG_WT/.git/config" "$SG_J/clone-config/config"
e2e_expect_equal "" "$(sg_git config --local --get user.email)" "user.email in the clone's own config"
fe_worker_says "worker-result=$SG_OK"
fe_verdict_says PASS
sg_run
sg_expect stage_succeeded
e2e_expect_equal "chore(flow): record goal verdict for #7" "$(sg_git log -1 --format=%s)" "HEAD's subject"
e2e_expect_equal "chore(flow): record journal and goal for #7" "$(sg_git log -1 --format=%s HEAD~1)" "HEAD~1's subject"
for VJ_REV in HEAD~1 HEAD; do
  e2e_expect_equal "$VJ_WHO|$VJ_WHO" "$(sg_git log -1 --format='%an <%ae>|%cn <%ce>' "$VJ_REV")" "the author and committer of $VJ_REV"
done
done
fi

sg_mask_ids

# An id that names no scenario is reported in a scenario of its own, so the
# failure has an artifact to go to even when no scenario ran.
_sg_unknown=""
for _sg_id in ${VJ_ONLY:-}; do
  case "$_sg_ran" in *" $_sg_id "*) ;; *) _sg_unknown="$_sg_unknown $_sg_id" ;; esac
done
if [ -n "$_sg_unknown" ]; then
  _flow_test_begin "VJ_ONLY names only scenarios of this file"
  e2e_new vj-only-unknown-id
  e2e_describe "VJ_ONLY='${VJ_ONLY}' names ids that are not scenarios of this file:$_sg_unknown"
  for _sg_id in $_sg_unknown; do
    _e2e_result fail "VJ_ONLY names $_sg_id, which is not a scenario of this file"
  done
fi
