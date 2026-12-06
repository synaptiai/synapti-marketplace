# shellcheck shell=bash
# flow-test: own-part
# The factory's post-stage checks, the part about a stage's outputs (phase
# 1d, #357; design-step D-07, D-08, D-10, D-11, D-13 step (5), D-17, D-19,
# D-33): the marked journal sections, out/files.txt and the risk check, the
# spec-approval notice length, out/pr.md, the review and rework files, the
# build's commit count and goal checks, the removal of a stage's out/ files
# at every launch, and the probe scratch rule; and the spec module itself
# (SG-HASH0, SG-HASH0b, SG-REPL2). Launch scenarios run `flow-factory.sh
# launch` with the worker claude stand-in, as e2e-factory-engine-launch does.
#
# Ways it can be wrong, written down before the checks:
#   SO-F1  a section without this job's marker counts, or a missing journal
#          is not named (D-33)
#   SO-F2  out/files.txt with a path outside the repository passes
#   SO-F3  a failing risk check is read as a result (RISK=normal)
#   SO-F4  the notice limit is measured on the text, not on the rendered
#          notice, so a notice the outbox would cut is approved
#   SO-F5  a blob over the cap is read, or one at the cap is refused
#   SO-F6  a PR file without its marker passes, or open_pr passes with no
#          recorded spec hash or with a changed spec
#   SO-F7  a build is counted from the merge base (the spec stage's commit
#          counts as the build's)
#   SO-F8  a required out/ file left by an earlier attempt counts, at a
#          fresh launch, a resume or after a park; or a link at out/ makes
#          the removal act elsewhere
#   SO-F9  a review or rework that stopped early passes with no output
#   SO-F10 the probe scratch rule is keyed on the directive id alone
#   SO-F11 the spec text is not D-07's (a later capture line changed, a
#          fenced heading ends the section), or a replace ref changes it
#
# SO_ONLY="<id> <id> ..." runs only those scenarios (ids keep the SG- prefix);
# an id that names no scenario fails the file.

{ [ -n "${REPO_ROOT:-}" ] && declare -F _flow_assert_fail >/dev/null \
    && source "$REPO_ROOT/plugins/flow/tests/lib/e2e.sh"; } || {
  printf '%s\n' "cannot load tests/lib/e2e.sh; run this file with plugins/flow/tests/run.sh" >&2
  return 1 2>/dev/null; exit 1
}
# shellcheck source=lib/factory-e2e.sh
source "$REPO_ROOT/plugins/flow/tests/lib/factory-e2e.sh"

# SO_ONLY="<id> <id> ..." runs only those scenarios; an id that names no
# scenario fails the file.
_sg_ran=" "
sg_run_id() {
  [ -z "${SO_ONLY:-}" ] || case " $SO_ONLY " in *" $1 "*) ;; *) return 1 ;; esac
  _sg_ran="$_sg_ran$1 "
}

# ---------------------------------------------------------------- helpers
# The launch helpers of e2e-factory-engine-launch.test.sh (la_seed,
# la_launch, la_wait), copied and widened to every worker stage.

SG_OK='{"type":"result","subtype":"success","is_error":false,"num_turns":1,"total_cost_usd":0.05}'
SG_FAILED='{"type":"result","subtype":"error_during_execution","is_error":true,"num_turns":1,"total_cost_usd":0.05}'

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
fills = {"{spec_hash12}": "0" * 12, "{spec_hash}": "0" * 64, "{qid}": "SPEC-1", "{job_key}": key,
         "{spec_file}": spec_file, "{criteria_line}": crit}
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


# so_files_lines — the worker-script line that writes out/files.txt.
so_files_line() { printf 'printf %q > "$FLOW_FACTORY_IO/out/files.txt"\n' "${1:-README.md
}"; }

# so_world — a gh world (fe_world_new) on flow-e2e/scratch with issue 7 and
# PR 12 on the job branch, and `gh --version` answered, for the scenarios
# whose next passes read the issue or the PR (as engine-next's nx_world).
so_world() {
  fe_world_new flow-e2e-engine flow-e2e/scratch
  fe_gh --version 'gh version 2.101.0 (2026-09-15)'
  fe_world_issue 7 "Add a port setting" "The service needs a port setting."
  fe_world_pull 12 feature/issue-7-x-2 flow-e2e-engine write "Closes #7"
}

# ---------------------------------------------------------------- SG-RISK1
if sg_run_id SG-RISK1; then
fe_new sg-risk1-exit
# Source: design-step D-13 step (5) (risk_check_failed exit=<n>, no
# J/spec/risk.json) and D-17.
e2e_describe "a spec stage with valid outputs; flow-risk-check.sh exits 1"
sg_seed spec
e2e_plugin_copy bin/flow-risk-check.sh '#!/bin/sh
exit 1'
fe_worker_says "worker-result=$SG_OK"
sg_run
sg_expect stage_failed "risk_check_failed exit=1"
e2e_expect_equal absent "$([ -e "$SG_J/spec/risk.json" ] && echo present || echo absent)" "J/spec/risk.json"

fe_new sg-risk1b-no-line
e2e_describe "a spec stage with valid outputs; flow-risk-check.sh prints STATE=ok and exits 0"
sg_seed spec
e2e_plugin_copy bin/flow-risk-check.sh '#!/bin/sh
echo STATE=ok'
fe_worker_says "worker-result=$SG_OK"
sg_run
sg_expect stage_failed "risk_check_failed no_risk_line"
e2e_expect_equal absent "$([ -e "$SG_J/spec/risk.json" ] && echo present || echo absent)" "J/spec/risk.json"
fi

# ---------------------------------------------------------------- SG-SPEC1, SG-SPEC2, SG-SPEC3
if sg_run_id SG-SPEC1; then
fe_new sg-spec1-nothing
# Source: design-step D-13 step (5), D-33 (journal= when the blob is absent).
e2e_describe "a spec stage writes nothing; no journal is committed in the clone"
sg_seed spec
fe_worker_says "worker-result=$SG_OK" worker-outputs=none
sg_run
sg_expect stage_failed "spec_marker_missing section=## Specification journal=.decisions/issue-7.md"
fi
if sg_run_id SG-SPEC2; then
fe_new sg-spec2-other-marker
# Source: design-step D-07 step 3 (a section counts only with this job's marker).
e2e_describe "the three sections carry issue-9-j1's marker"
sg_seed spec
fe_worker_says "worker-result=$SG_OK" worker-outputs=none "worker-script=FLOW_FACTORY_JOB_KEY=issue-9-j1
$(sg_sections)
$(so_files_line)"
sg_run
sg_expect stage_failed "spec_marker_missing section=## Specification"
fi
if sg_run_id SG-SPEC3; then
fe_new sg-spec3-files-txt
# Source: design-step D-11 (no .. component).
e2e_describe "out/files.txt holds ../etc/passwd"
sg_seed spec
fe_worker_says "worker-result=$SG_OK" worker-outputs=none "worker-script=$(sg_sections)
$(so_files_line '../etc/passwd
')"
sg_run
sg_expect stage_failed "files_txt_invalid line=1"
fi

# ---------------------------------------------------------------- SG-TOOLONG1
if sg_run_id SG-TOOLONG1; then
SO_TPL="$E2E_PLUGIN_DIR/templates/factory/spec-approval.comment.md"
SO_EMPTY=$'## Specification\nThe specification.\n## Factory criteria\n- [ ] the criterion holds\n## Design\n\n'
for SO_HALF in fits over; do
fe_new "sg-toolong1-$SO_HALF"
# Source: design-step D-07 step 7, D-19 (the limit is on the rendered notice).
e2e_describe "the marked ## Design is padded so the notice is exactly at the outbox limit ($SO_HALF: one character more when over)"
sg_seed spec
SO_L=$(SG_KEY=issue-7-j1 SG_JOURNAL=.decisions/issue-7.md so_notice_room "$SO_TPL" "$SO_EMPTY" "")
[ "$SO_HALF" = over ] && SO_L=$((SO_L + 1))
printf 'design body length: %s\n' "$SO_L" | _e2e_art
fe_worker_says "worker-result=$SG_OK" worker-outputs=none "worker-script=$(sg_sections "$(so_pad "$SO_L")")
$(so_files_line)"
sg_run
if [ "$SO_HALF" = fits ]; then sg_expect stage_succeeded; else sg_expect stage_failed spec_too_long; fi
done
fi

# ---------------------------------------------------------------- SG-SIZE1
if sg_run_id SG-SIZE1; then
for SO_HALF in 0 1; do
fe_new "sg-size1-journal-$SO_HALF"
# Source: design-step D-07 step 1 (a blob over 1 MiB is not read).
e2e_describe "the committed journal blob is 1 MiB plus $SO_HALF byte(s)"
sg_seed spec
fe_worker_says "worker-result=$SG_OK" worker-outputs=none "worker-script=$(sg_sections)
printf '\n## Notes\n\n' >> $SG_JOURNAL
python3 -I -c 'import os, sys; p = sys.argv[1]; n = 1048576 + int(sys.argv[2]) - os.path.getsize(p); open(p, \"a\").write(\"n\" * (n - 1) + \"\\n\")' $SG_JOURNAL $SO_HALF || exit 3
$(so_files_line)"
sg_run
if [ "$SO_HALF" = 0 ]; then
  sg_expect stage_succeeded
  e2e_expect_equal 1048576 "$(sg_git cat-file -s "HEAD:$SG_JOURNAL")" "the journal blob's size"
else
  sg_expect stage_failed "blob_too_large $SG_JOURNAL"
fi
done
for SO_HALF in 0 1; do
fe_new "sg-size1-goal-$SO_HALF"
# Source: design-step D-13 step (5) (a goal blob of at most 256 KiB).
e2e_describe "the build's goal file is 256 KiB plus $SO_HALF byte(s), a whole goal padded in objective.outcome"
sg_seed build
fe_seed_spec "$SG_WT" "$SG_KEY"
sg_prep_goal active
"$(fe_python)" -I -c 'import os, sys
p, extra = sys.argv[1], int(sys.argv[2])
t = open(p, encoding="utf-8").read()
old = "  outcome: Issue #42 is implemented and verified.\n"
assert old in t
pad = 262144 + extra - (len(t.encode()) - len(old.encode()) + len("  outcome: \n"))
open(p, "w", encoding="utf-8").write(t.replace(old, "  outcome: " + "o" * pad + "\n"))' "$E2E_DIR/prep/goal.yaml" "$SO_HALF"
e2e_expect_equal $((262144 + SO_HALF)) "$(wc -c < "$E2E_DIR/prep/goal.yaml" | tr -d ' ')" "the prepared goal's size"
fe_worker_says "worker-result=$SG_OK" worker-outputs=none "worker-script=$(sg_build_lines)"
fe_verdict_says PASS
sg_run
if [ "$SO_HALF" = 0 ]; then sg_expect stage_succeeded; else sg_expect stage_failed "blob_too_large $SG_GOAL"; fi
done
fi

# ---------------------------------------------------------------- SG-PR1
if sg_run_id SG-PR1; then
fe_new sg-pr1-marker
# Source: design-step D-10 (line 1 is the marker), D-13 (spec_hash_unrecorded).
e2e_describe "an open_pr stage writes out/pr.md without its marker line"
sg_seed open_pr
fe_seed_spec "$SG_WT" "$SG_KEY"
fe_worker_says "worker-result=$SG_OK" worker-outputs=none \
  "worker-script=printf '# Title\n\nCloses #7\n' > \"\$FLOW_FACTORY_IO/out/pr.md\""
sg_run
sg_expect stage_failed "pr_md_invalid marker"

fe_new sg-pr1b-valid
e2e_describe "a valid out/pr.md after fe_seed_spec"
sg_seed open_pr
fe_seed_spec "$SG_WT" "$SG_KEY"
fe_worker_says "worker-result=$SG_OK"
sg_run
sg_expect stage_succeeded

fe_new sg-pr1c-hash-null
e2e_describe "a valid out/pr.md; the sections were committed by hand and job.spec_hash is null"
sg_seed open_pr
fe_seed_spec "$SG_WT" "$SG_KEY"
sg_job "d['spec_hash'] = None; d['spec_commit'] = None"
fe_worker_says "worker-result=$SG_OK"
sg_run
sg_expect stage_failed spec_hash_unrecorded
fi

# ---------------------------------------------------------------- SG-BUILD1, SG-BUILD5, SG-BUILD2
if sg_run_id SG-BUILD1; then
fe_new sg-build1-no-change
# Source: design-step D-13 step (5) (build_no_commits).
e2e_describe "a build that changes nothing"
sg_seed build
fe_worker_says "worker-result=$SG_OK" worker-outputs=none
sg_run
sg_expect stage_failed build_no_commits
fi
if sg_run_id SG-BUILD5; then
fe_new sg-build5-real-pipeline
# Source: design-step D-13 (the count runs from J/stage-start-head, not the
# merge base), D-14.
e2e_describe "a spec stage succeeds through next; the build that follows writes only an active goal and the two evidence files"
SG_N=7; SG_KEY=issue-7-j1
e2e_repo main
fe_record
fe_enable
fe_job 7 spec "d['vouch_at'] = '2026-11-16T00:00:00Z'"
fe_job_clone 7
so_world
SG_F=$(fe_factory_dir); SG_J="$SG_F/jobs/issue-7"; SG_WT=$(jq -r .worktree "$SG_J/job.json")
SG_IO=$(jq -r .io_dir "$SG_J/job.json"); SG_BRANCH=$(jq -r .branch "$SG_J/job.json")
SG_GOAL=.flow/goals/issue-7-f2.goal.yaml; SG_JOURNAL=.decisions/issue-7.md
sg_prep_goal active
fe_worker_says "worker-result=$SG_OK" "worker-outputs@$SG_KEY@build=none" \
  "worker-script@$SG_KEY@build=$(sg_goal_lines)
$(sg_evidence_lines)"
fe_verdict_says PASS
sg_next
sg_wait "$SG_KEY-spec-1"
sg_expect stage_succeeded "" "$SG_KEY-spec-1"
sg_next_until "$SG_KEY-build-1"
sg_wait "$SG_KEY-build-1"
sg_expect stage_failed build_no_commits "$SG_KEY-build-1"
e2e_expect_equal 0 "$(sg_verdicts)" "verdict judge calls"
e2e_expect_equal 2 "$(sg_git rev-list --count refs/remotes/origin/main..HEAD)" "commits on the branch past the merge base"
fi
if sg_run_id SG-BUILD2; then
fe_new sg-build2-goal-branch
# Source: design-step D-13 step (5) (scope.branch is the job branch).
e2e_describe "a build commits code and writes an active goal whose scope.branch is another branch"
sg_seed build
sg_prep_goal active feature/issue-7-other
fe_worker_says "worker-result=$SG_OK" worker-outputs=none "worker-script=$(sg_build_lines)"
sg_run
sg_expect stage_failed goal_branch_mismatch
fi

# ---------------------------------------------------------------- SG-BUILD4
if sg_run_id SG-BUILD4; then
fe_new sg-build4-unmarked-design
# Source: design-step D-08 (build fails a ## Design without the job's marker).
e2e_describe "the journal's ## Design has no marker (left from before); the build is otherwise valid"
sg_seed build
fe_seed_spec "$SG_WT" "$SG_KEY"
"$(fe_python)" -I -c 'import sys
p = sys.argv[1]; t = open(p, encoding="utf-8").read()
i = t.index("## Design")
open(p, "w", encoding="utf-8").write(t[:i] + t[i:].replace("<!-- flow-factory job=issue-7-j1 -->\n", "", 1))' "$SG_WT/$SG_JOURNAL"
sg_git commit -q -m "unmark design" -- "$SG_JOURNAL"
fe_worker_says "worker-result=$SG_OK"
fe_verdict_says PASS
sg_run
sg_expect stage_failed "spec_marker_missing section=## Design"
fi

# ---------------------------------------------------------------- SG-STALE1
if sg_run_id SG-STALE1; then
fe_new sg-stale1-files-txt
# Source: design-step D-13 (a required out/ file counts only when this
# attempt wrote it); T:39d.
e2e_describe "spec attempt 1 writes out/files.txt and leaves notes.txt; the row 39d relaunch writes the sections and no files.txt"
sg_seed spec
fe_worker_says "worker-result=$SG_OK" worker-outputs=none "worker-script=$(sg_attempt)
if [ \$A = 1 ]; then
$(so_files_line)
printf 'n\n' > notes.txt
else
$(sg_sections)
fi"
sg_run
sg_expect stage_failed "tree_dirty notes.txt"
sg_next
sg_wait "$SG_KEY-spec-2"
e2e_expect_equal 39d "$(sg_rows | cut -d' ' -f1)" "the first row next applies"
sg_expect stage_failed files_txt_missing "$SG_KEY-spec-2"
fi

# ---------------------------------------------------------------- SG-STALE2, SG-STALE2b
for SO_HALF in a b; do
SO_ID=SG-STALE2; [ "$SO_HALF" = b ] && SO_ID=SG-STALE2b
sg_run_id "$SO_ID" || continue
fe_new "sg-stale2$SO_HALF-resume"
# Source: design-step D-13 (out/ files removed at every launch, resume
# included; the resume prompt's removed-outputs line); T:39.
e2e_describe "rework attempt 1 writes out/resolution.md and out/replies.jsonl$([ "$SO_HALF" = b ] && printf ' and out/replies/901.md') then fails; row 39 resumes it"
sg_seed rework 7 "d['pr'] = 12"
if [ "$SO_HALF" = a ]; then
  SO_A1="printf 'done\n' > \"\$FLOW_FACTORY_IO/out/resolution.md\"
mkdir -p \"\$FLOW_FACTORY_IO/out/replies\"
printf 'reply\n' > \"\$FLOW_FACTORY_IO/out/replies/5.md\"
printf '%s\n' '{\"comment_id\": 5, \"body_file\": \"replies/5.md\"}' > \"\$FLOW_FACTORY_IO/out/replies.jsonl\""
  SO_A2=":"
else
  SO_A1="printf 'done\n' > \"\$FLOW_FACTORY_IO/out/resolution.md\"
mkdir -p \"\$FLOW_FACTORY_IO/out/replies\"
printf 'reply\n' > \"\$FLOW_FACTORY_IO/out/replies/901.md\""
  SO_A2="printf 'done\n' > \"\$FLOW_FACTORY_IO/out/resolution.md\"
printf '%s\n' '{\"comment_id\": 901, \"body_file\": \"replies/901.md\"}' > \"\$FLOW_FACTORY_IO/out/replies.jsonl\""
fi
fe_worker_says "worker-result=$SG_FAILED" worker-outputs=none "worker-script=$(sg_attempt)
if [ \$A = 1 ]; then
$SO_A1
else
$SO_A2
fi"
sg_run
sg_expect stage_failed
fe_worker_says "worker-result=$SG_OK"
sg_next
sg_wait "$SG_KEY-rework-2"
e2e_expect_equal "39 resume" "$(jq -r '"\(.cause_row) \(.start_mode)"' "$SG_J/directives/$SG_KEY-rework-2.json")" "directive 2 cause_row, start_mode"
if [ "$SO_HALF" = a ]; then
  sg_expect stage_failed resolution_missing "$SG_KEY-rework-2"
  e2e_expect_equal "absent absent" "$([ -e "$SG_IO/out/replies.jsonl" ] && echo present || echo absent) $([ -e "$SG_IO/out/replies" ] && echo present || echo absent)" "out/replies.jsonl and out/replies/ after the launch"
  SO_P=$(grep -F "were removed" "$SG_J/results/$SG_KEY-rework-2.prompt.md")
  e2e_expect_equal "1 1" "$(printf '%s\n' "$SO_P" | grep -c 'resolution\.md') $(printf '%s\n' "$SO_P" | grep -c 'replies\.jsonl')" "the resume prompt's removed-outputs line names resolution.md and replies.jsonl ($SO_P)"
else
  sg_expect stage_failed "replies_invalid line=1" "$SG_KEY-rework-2"
fi
done

# ---------------------------------------------------------------- SG-STALE3
if sg_run_id SG-STALE3; then
fe_new sg-stale3-after-park
# Source: design-step D-13 (a resume after a park removes the out/ files too);
# T:43a, T:44r.
e2e_describe "a rework's last attempt writes out/resolution.md and fails; row 43a parks the job; the person retries and the resumed worker writes nothing"
sg_seed rework 7 "d['pr'] = 12
d['attempt'] = 2
d['vouch_at'] = '2026-11-16T00:00:00Z'"
so_world
sg_settings '.flow.factory.syncIntervalSeconds = 0'
fe_worker_says "worker-result=$SG_FAILED" worker-outputs=none "worker-script=$(sg_attempt)
[ \$A = 1 ] && printf 'done\n' > \"\$FLOW_FACTORY_IO/out/resolution.md\""
sg_run
sg_expect stage_failed
fe_worker_says "worker-result=$SG_OK"
sg_next
e2e_expect_equal "needs_human" "$(jq -r .state "$SG_J/job.json")" "state after the pass"
fe_person_terminal "$SG_KEY" "$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh" retry 7
e2e_expect_equal 0 "$E2E_RC" "retry exit status"
sg_next_until "$SG_KEY-rework-2"
sg_wait "$SG_KEY-rework-2"
sg_expect stage_failed resolution_missing "$SG_KEY-rework-2"
e2e_expect_equal 1 "$(grep -cF "were removed" "$SG_J/results/$SG_KEY-rework-2.prompt.md")" "the resume prompt's removed-outputs line"
fi

# ---------------------------------------------------------------- SG-STALE4
if sg_run_id SG-STALE4; then
fe_new sg-stale4-out-link
# Source: design-step D-13 (real_dir_or_refuse before the removal).
e2e_describe "before a rework launch, <io>/out is a link to a scratch folder holding files.txt, resolution.md and replies/"
sg_seed rework 7 "d['pr'] = 12"
mkdir -p "$E2E_DIR/elsewhere/replies"
: > "$E2E_DIR/elsewhere/files.txt"; : > "$E2E_DIR/elsewhere/resolution.md"
rmdir "$SG_IO/out" 2>/dev/null || mv "$SG_IO/out" "$E2E_DIR/out-before"
ln -s "$E2E_DIR/elsewhere" "$SG_IO/out"
fe_worker_says "worker-result=$SG_OK"
sg_launch
e2e_expect_line "FACTORY_REFUSED=out_dir_refused directive=$SG_ID path=$SG_IO/out reason=link"
e2e_expect_equal 5 "$E2E_RC" "launch exit status"
e2e_expect_equal 0 "$(sg_launches)" "claude launches"
e2e_expect_equal "files.txt replies resolution.md" "$(ls "$E2E_DIR/elsewhere" | tr '\n' ' ' | sed 's/ $//')" "the scratch folder's entries"
fi

# ---------------------------------------------------------------- SG-HALT1
if sg_run_id SG-HALT1; then
for SO_STAGE in review rework; do
fe_new "sg-halt1-$SO_STAGE"
# Source: design-step D-13 (a command that stopped on a context check writes
# none of its outputs, so the stage fails).
e2e_describe "a $SO_STAGE stage prints 'factory context invalid; stopping', writes no out/ file and ends with a success"
sg_seed "$SO_STAGE" 7 "d['pr'] = 12"
fe_worker_says "worker-result=$SG_OK" worker-outputs=none "worker-script=echo 'factory context invalid; stopping'"
sg_run
if [ "$SO_STAGE" = review ]; then sg_expect stage_failed review_body_missing; else sg_expect stage_failed resolution_missing; fi
done
fe_new sg-halt1-resolve
e2e_describe "a resolve stage starts a merge of branch conflict that stops on a.txt, and ends with a success"
sg_seed resolve
sg_commit_base a.txt one
sg_git branch conflict HEAD~1
_fe_in_scratch sh -c 'cd "$1" && git checkout -q conflict && printf "two\n" > a.txt && git add a.txt && git commit -q -m two && git checkout -q "$2"' _ "$SG_WT" "$SG_BRANCH"
fe_worker_says "worker-result=$SG_OK" "worker-script=git merge --no-edit refs/heads/conflict; true"
sg_run
sg_expect stage_failed "tree_dirty a.txt"
fi

# ---------------------------------------------------------------- SG-REV1
if sg_run_id SG-REV1; then
fe_new sg-rev1-review
# Source: design-step D-13 (review-body.md; resolution.md and replies.jsonl).
e2e_describe "a review stage writes a valid out/review-body.md"
sg_seed review 7 "d['pr'] = 12"
fe_worker_says "worker-result=$SG_OK"
sg_run
sg_expect stage_succeeded
for SO_HALF in ok zero missing empty; do
fe_new "sg-rev1-rework-$SO_HALF"
case "$SO_HALF" in
  ok) SO_LINES='{"comment_id": 5, "body_file": "replies/5.md"}
{"comment_id": 6, "body_file": "replies/6.md"}' ;;
  zero) SO_LINES='{"comment_id": 0}' ;;
  missing) SO_LINES='{"comment_id": 5, "body_file": "replies/missing.md"}' ;;
  empty) SO_LINES='{"comment_id": 6, "body_file": "replies/empty.md"}' ;;
esac
e2e_describe "a rework stage writes a valid out/resolution.md and out/replies.jsonl ($SO_HALF)"
sg_seed rework 7 "d['pr'] = 12"
fe_worker_says "worker-result=$SG_OK" "worker-script=mkdir -p \"\$FLOW_FACTORY_IO/out/replies\"
printf 'r5\n' > \"\$FLOW_FACTORY_IO/out/replies/5.md\"
printf 'r6\n' > \"\$FLOW_FACTORY_IO/out/replies/6.md\"
: > \"\$FLOW_FACTORY_IO/out/replies/empty.md\"
printf '%s\n' $(printf '%q' "$SO_LINES") > \"\$FLOW_FACTORY_IO/out/replies.jsonl\""
sg_run
if [ "$SO_HALF" = ok ]; then sg_expect stage_succeeded; else sg_expect stage_failed "replies_invalid line=1"; fi
done
fi

# ---------------------------------------------------------------- SG-JDIR1, SG-JDIR3
if sg_run_id SG-JDIR1; then
fe_new sg-jdir1-outside
# Source: design-step D-07 step 6.
e2e_describe "journal.dir names a folder outside the main checkout in the user settings"
sg_seed spec
sg_settings ".journal.dir = \"$E2E_DIR/outside-journal\""
mkdir -p "$E2E_DIR/outside-journal"
fe_worker_says "worker-result=$SG_OK"
sg_run
sg_expect stage_failed journal_dir_outside_checkout
fi
if sg_run_id SG-JDIR3; then
fe_new sg-jdir3-local-nothing
# Source: design-step D-33 (journal= names the path the engine read).
e2e_describe "journal.dir is notes/journal only in the main checkout's local settings; the worker writes nothing"
sg_seed spec
mkdir -p "$E2E_REPO/.claude"
printf '{"journal": {"dir": "notes/journal"}}\n' > "$E2E_REPO/.claude/settings.flow.local.json"
fe_worker_says "worker-result=$SG_OK" worker-outputs=none
sg_run
sg_expect stage_failed "spec_marker_missing section=## Specification journal=notes/journal/issue-7.md"
fi

# ---------------------------------------------------------------- SG-DESIGN1, SG-DESIGN2
if sg_run_id SG-DESIGN1; then
fe_new sg-design1-empty
# Source: design-step D-08 (a marked ## Design with a body line).
e2e_describe "the marked ## Design has no body line"
sg_seed spec
fe_worker_says "worker-result=$SG_OK" worker-outputs=none "worker-script=$(sg_sections "")
$(so_files_line)"
sg_run
sg_expect stage_failed design_empty
fi
if sg_run_id SG-DESIGN2; then
fe_new sg-design2-risk-at-base
# Source: design-step D-17 (the risk check reads the settings at origin/<base>).
e2e_describe "src/ is a risk area only in the project settings at origin/main (the working tree says []); out/files.txt names src/x.txt"
SG_BASE='mkdir -p .claude && printf "{\"design\": {\"riskAreas\": [\"src/*\"]}}\n" > .claude/settings.flow.json && git add .claude && git commit -q -m risk'
sg_seed spec
unset SG_BASE
printf '{"design": {"riskAreas": []}}\n' > "$E2E_REPO/.claude/settings.flow.json"
fe_worker_says "worker-result=$SG_OK" worker-outputs=none "worker-script=$(sg_sections)
$(so_files_line 'src/x.txt
')"
sg_run
sg_expect stage_succeeded
e2e_expect_equal high "$(jq -r .check "$SG_J/spec/risk.json" 2>/dev/null)" "J/spec/risk.json check"
fi

# ---------------------------------------------------------------- SG-PRSPEC1
if sg_run_id SG-PRSPEC1; then
fe_new sg-prspec1-spec-edit
# Source: design-step D-13 (spec_changed_in_open_pr).
e2e_describe "an open_pr stage rewrites the marked ## Specification and writes a valid out/pr.md"
sg_seed open_pr
fe_seed_spec "$SG_WT" "$SG_KEY"
fe_worker_says "worker-result=$SG_OK" "worker-script=\"\$CLAUDE_PLUGIN_ROOT/bin/journal-append.sh\" --issue 7 --replace-heading '## Specification' --text \"<!-- flow-factory job=$SG_KEY -->
A changed specification.\""
sg_run
sg_expect stage_failed spec_changed_in_open_pr
fi

# ---------------------------------------------------------------- SG-SCRATCH1, SG-SCRATCH2
if sg_run_id SG-SCRATCH1; then
fe_new sg-scratch1-probe
# Source: design-step D-13 (the scratch rule: probe_scratch and the id).
e2e_describe "the P14 scratch directive (job issue-1-j1 with probe_scratch true) makes no commit and no goal"
sg_seed build 1 "d['probe_scratch'] = True"
fe_worker_says "worker-result=$SG_OK" worker-outputs=none
fe_verdict_says PASS
sg_run
sg_expect stage_succeeded
e2e_expect_equal 0 "$(sg_verdicts)" "verdict judge calls"
fi
if sg_run_id SG-SCRATCH2; then
fe_new sg-scratch2-real-job
e2e_describe "a real job issue-1-j1 (no probe_scratch), directive issue-1-j1-build-1, no outputs"
sg_seed build 1
fe_worker_says "worker-result=$SG_OK" worker-outputs=none
sg_run
sg_expect stage_failed build_no_commits
fi

# ---------------------------------------------------------------- SG-HASH0, SG-HASH0b
if sg_run_id SG-HASH0; then
fe_new sg-hash0-spec-text
# Source: design-step D-07 steps 3-5 (expected text written here by hand).
e2e_describe "spec_text of a journal whose ## Specification has two capture lines"
e2e_repo main
cat > "$E2E_DIR/journal.md" <<'EOF'
# Issue 7

## Specification

<!-- flow-factory job=issue-7-j1 -->
_Captured by specification-capture on 2026-11-30. Revised later._
Body line with trailing spaces.
_Captured by specification-capture on 2026-12-01. A second one._


## Factory criteria

<!-- flow-factory job=issue-7-j1 -->
- [ ] alpha works

## Design

Not marked.
EOF
fe_py "import _flow_factory_spec as S
print(repr(S.spec_text(open('$E2E_DIR/journal.md', encoding='utf-8').read(), 'issue-7-j1')))"
e2e_expect_equal "'## Specification\n_Captured by specification-capture on <date>. Revised later._\nBody line with trailing spaces.\n_Captured by specification-capture on 2026-12-01. A second one._\n## Factory criteria\n- [ ] alpha works\n## Design\n<absent>\n'" \
  "$E2E_OUT" "spec_text"
fi
if sg_run_id SG-HASH0b; then
fe_new sg-hash0b-fenced-heading
# Source: design-step D-07 step 2 (bin/journal-read-section.sh is the reference).
e2e_describe "a ## Specification holding a fenced block with a line ## Design"
e2e_repo main
cat > "$E2E_DIR/journal.md" <<'EOF'
# Issue 7

## Specification

<!-- flow-factory job=issue-7-j1 -->
Before the fence.
````markdown
## Design
```
still inside
````
After the fence.

## Design

The real design.
EOF
SO_REF=$("$E2E_PLUGIN_DIR/bin/journal-read-section.sh" --file "$E2E_DIR/journal.md" --heading '## Specification')
fe_py "import _flow_factory_spec as S
print('\n'.join(S.section_lines(open('$E2E_DIR/journal.md', encoding='utf-8').read(), '## Specification')))"
e2e_expect_equal "$SO_REF" "$E2E_OUT" "the section, as journal-read-section.sh prints it"
fi

# ---------------------------------------------------------------- SG-REPL2
if sg_run_id SG-REPL2; then
fe_new sg-repl2-replaced-blob
# Source: design-step D-32 (spec_hash reads the committed blob, not a
# replacement).
e2e_describe "the committed journal's ## Specification differs from the approved text; a replace ref maps its blob to the approved text"
sg_seed spec
mkdir -p "$SG_WT/.decisions"
printf '## Specification\n\n<!-- flow-factory job=issue-7-j1 -->\nCommitted text.\n' > "$SG_WT/$SG_JOURNAL"
sg_git add "$SG_JOURNAL"
sg_git commit -q -m committed
SO_BLOB=$(sg_git rev-parse "HEAD:$SG_JOURNAL")
SO_APPROVED=$(printf '## Specification\n\n<!-- flow-factory job=issue-7-j1 -->\nApproved text.\n' | _fe_in_scratch git -C "$SG_WT" hash-object -w --stdin)
sg_git replace "$SO_BLOB" "$SO_APPROVED"
SO_WANT=$(printf '## Specification\nCommitted text.\n## Factory criteria\n<absent>\n## Design\n<absent>\n' | shasum -a 256 | cut -d' ' -f1)
fe_py "import _flow_factory_spec as S
print(S.spec_hash('$SG_F', '$SG_WT', '$SG_J/clone-config', 'HEAD', 7, 'issue-7-j1'))"
e2e_expect_equal "$SO_WANT" "$E2E_OUT" "spec_hash at HEAD ($E2E_ERR)"
fi

# An id that names no scenario is reported in a scenario of its own, so the
# failure has an artifact to go to even when no scenario ran.
_sg_unknown=""
for _sg_id in ${SO_ONLY:-}; do
  case "$_sg_ran" in *" $_sg_id "*) ;; *) _sg_unknown="$_sg_unknown $_sg_id" ;; esac
done
if [ -n "$_sg_unknown" ]; then
  _flow_test_begin "SO_ONLY names only scenarios of this file"
  e2e_new so-only-unknown-id
  e2e_describe "SO_ONLY='${SO_ONLY}' names ids that are not scenarios of this file:$_sg_unknown"
  for _sg_id in $_sg_unknown; do
    _e2e_result fail "SO_ONLY names $_sg_id, which is not a scenario of this file"
  done
fi
