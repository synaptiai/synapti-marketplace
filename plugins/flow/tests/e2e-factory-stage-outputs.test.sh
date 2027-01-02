# shellcheck shell=bash
# flow-test: own-part
# The factory's post-stage checks, the part about a stage's outputs (phase
# 1d, #357; design-step D-07, D-08, D-10, D-11, D-13 step (5), D-17, D-19,
# D-33): the marked journal sections, out/files.txt and the risk check, the
# spec-approval notice length, out/pr.md, the review and rework files, the
# build's commit count and goal checks, the removal of a stage's out/ files
# at every launch, and the probe scratch rule; and the spec module itself
# (SG-HASH0, SG-HASH0b). Launch scenarios run `flow-factory.sh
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
#          fenced heading ends the section)
#
# The review and rework out-file checks and the engine copies (phase 1f,
# #359 design-step F-09; plan W3-1), each a way the check could be wrong:
#   SO-F12 a missing out/resolution-marker.md is accepted for review
#   SO-F13 the cycle number is taken from the worker's file instead of
#          J/in-copies/review-context.env
#   SO-F14 a FINDINGS row field outside its allowlist is accepted (the cycle
#          line is posted as engine text without cleaning)
#   SO-F15 a RESOLVED, ESCALATED or DISPUTED id outside the ID allowlist is
#          accepted (RESOLVED:[F1 --> @x <!--] closes the engine's comment on
#          GitHub and posts a live mention)
#   SO-F16 spaces before --> or after commas are refused (the shipped checker,
#          bin/flow-check-resolution-body.sh, accepts them)
#   SO-F17 the copies under J/review/<directive id>/ come from a second read
#          of out/, not from the bytes the checks read
#   SO-F18 a rework resolution.md is checked against MARKER_CYCLE instead of
#          RESOLUTION_CYCLE
#   SO-F19 two replies.jsonl lines naming one comment_id are accepted (two
#          posts on one thread)
#   SO-F20 a FINDINGS id on two rows of one cycle line is accepted
#   SO-F21 out/replies as a link to a folder outside the job is followed, so
#          a file from there is copied and later posted
#   SO-F22 reply bodies are read before the line bound applies, or one body
#          is read once per line that names it
#   SO-F23 a refused check leaves a copy or a temporary folder under
#          J/review/
#   SO-F24 two replies.jsonl lines whose body files differ only in case (or
#          in Unicode normalisation) are copied one over the other, or fail
#          with the file system's error instead of a named refusal (on a
#          case-insensitive disk the second create finds the first)
#   SO-F25 a write of a copy that fails (a full disk) escapes as an OSError
#          instead of review_out_invalid <file> unwritable
#   SO-F26 review-body.md, resolution-marker.md or resolution.md is read with
#          a plain open: a link is followed, a FIFO blocks the engine, or a
#          file over 65,536 bytes is read whole; or a review file is read
#          twice, so the copy is not the bytes checked
#   SO-F27 a replies/<name> that is a link is followed
#   SO-F28 a NUL byte in review-body.md, resolution-marker.md, resolution.md
#          or a replies/<name> body is copied: the engine's token checks
#          read FINDINGS:<NUL>[ as no token, but merge's bash drops the NUL
#          when it reads the posted body and then counts one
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
  case "$stage" in review|rework) sg_review_context 1 1 ;; esac
}

# sg_review_context <marker cycle> <resolution cycle> — write
# J/in-copies/review-context.env with the ten keys of references/flow-factory.md.
# A review or rework stage's end reads MARKER_CYCLE or RESOLUTION_CYCLE from
# it (#359 design-step F-09); the launcher copies it to in/, where the worker
# stand-in reads the same values for its default cycle lines.
sg_review_context() {
  mkdir -p "$SG_J/in-copies"
  printf '%s\n' PR_NUM=12 PR_HEAD_OID=1111111111111111111111111111111111111111 PR_BASE_REF=main \
    PR_BASE_OID=2222222222222222222222222222222222222222 LINKED_ISSUE=7 REVIEW_MODE=self REVIEW_CYCLE=1 \
    ROUTE_CYCLE=1 "MARKER_CYCLE=$1" "RESOLUTION_CYCLE=$2" > "$SG_J/in-copies/review-context.env"
  printf 'review-context.env: MARKER_CYCLE=%s RESOLUTION_CYCLE=%s\n' "$1" "$2" | _e2e_art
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

# so_head — job.head_sha set to the clone's HEAD: a review or rework launch
# writes in/ files that name the PR and its head, and waits with LAUNCH_WAIT
# reason=no_pr without one (#359 plan W6-1).
so_head() {
  local h
  h=$(_fe_in_scratch git -C "$SG_WT" rev-parse HEAD) || { _e2e_result fail "so_head: the clone's HEAD"; return 1; }
  jq --arg h "$h" '.head_sha = $h' "$SG_J/job.json" > "$SG_J/job.json.t" && mv "$SG_J/job.json.t" "$SG_J/job.json"
}

# The review and rework copies (#359 design-step F-09; plan W3-1).
# so_review_dir — the entries of J/review/, space-joined ("none" when the
# folder is absent or empty): a refused check leaves neither a copy nor a
# temporary folder there.
so_review_dir() {
  local e
  e=$(ls -A "$SG_J/review" 2>/dev/null | tr '\n' ' ' | sed 's/ $//')
  printf '%s\n' "${e:-none}"
}
# so_copies <directive id> — the files under J/review/<directive id>/,
# relative, sorted, space-joined.
so_copies() { (cd "$SG_J/review/$1" 2>/dev/null && find . -type f | sed 's|^\./||' | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//'); }
# so_same <directive id> <name>... — each copy is byte-equal to its file in
# <io>/out (or in $E2E_DIR/saved when SO_SAVED is set).
so_same() {
  local did="$1" f src
  shift
  for f in "$@"; do
    src="$SG_IO/out/$f"
    [ -n "${SO_SAVED:-}" ] && src="$E2E_DIR/saved/$f"
    e2e_expect_equal same "$(cmp -s "$src" "$SG_J/review/$did/$f" && echo same || echo differs)" "J/review/$did/$f against $src"
  done
}
# sg_expect_prefix <event> <detail prefix> [id] — the result's event, and its
# detail starting with the prefix (the plan names only the prefix).
sg_expect_prefix() {
  local d
  e2e_expect_equal "$1" "$(sg_res '.event // empty' "${3:-$SG_ID}")" "result event of ${3:-$SG_ID}"
  d=$(sg_res '.detail // empty' "${3:-$SG_ID}")
  e2e_expect_equal "$2" "${d:0:${#2}}" "the start of result detail '$d' of ${3:-$SG_ID}"
}
# so_direct <directive id> <wrap> — one call of flaunch.check_review_out on
# job SG_N (the way tests/e2e-factory-mode-pr.test.sh calls check_pr_md),
# repeated SO_CALLS times (default 1). <wrap> none leaves
# jobs.read_worker_file as it is; log counts each read of a path under
# <io>/out/replies/; overwrite also writes the two bytes 0xff 0xfe (not
# UTF-8) over each file under <io>/out right after its read returns; nospace
# also logs, and makes the engine's write of the copy of replies/r1.md fail
# with ENOSPC (a full disk). Prints, per call, "call <k>: OK" or "call <k>:
# REFUSED <why>" and "call <k>: reads under out/replies: <n> <names, when at
# most 5>". A call still going after 120 s is killed (a read that blocks on a
# FIFO), so its lines are missing.
so_direct() {
  fe_py "import errno, json, os, signal
signal.alarm(120)
import _flow_factory as ff
import _flow_factory_jobs as jobs
import _flow_factory_launch as fl
F = '$SG_F'
P = jobs.Paths(os.path.realpath('$E2E_REPO'), F, '${E2E_ACTIVE_PLUGIN:-$E2E_PLUGIN_DIR}')
job = json.load(open(os.path.join(F, 'jobs', 'issue-$SG_N', 'job.json'), encoding='utf-8'))
out = os.path.join(job['io_dir'], 'out')
mode = '$2'
reads = []
orig = jobs.read_worker_file
def wrapped(path, cap, offset=0):
    data = orig(path, cap, offset)
    if path.startswith(os.path.join(out, 'replies') + os.sep):
        reads.append(os.path.relpath(path, out))
    if mode == 'overwrite' and path.startswith(out + os.sep):
        with open(path, 'wb') as f:
            f.write(bytes([0xff, 0xfe]))
    return data
if mode != 'none':
    jobs.read_worker_file = wrapped
orig_write = fl._write_new
def full_disk(path, data):
    if path.endswith(os.sep + os.path.join('replies', 'r1.md')):
        raise OSError(errno.ENOSPC, os.strerror(errno.ENOSPC), path)
    return orig_write(path, data)
if mode == 'nospace':
    fl._write_new = full_disk
for k in range(1, ${SO_CALLS:-1} + 1):
    del reads[:]
    try:
        fl.check_review_out(P, job, '$1')
        print('call %d: OK' % k)
    except ff.Refused as e:
        print('call %d: REFUSED %s' % (k, e))
    print('call %d: reads under out/replies: %d%s' % (k, len(reads), (' ' + ' '.join(reads)) if 0 < len(reads) <= 5 else ''))"
}

# ---------------------------------------------------------------- SG-RISK1
if sg_run_id SG-RISK1; then
sg_new sg-risk1-exit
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

sg_new sg-risk1b-no-line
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
sg_new sg-spec1-nothing
# Source: design-step D-13 step (5), D-33 (journal= when the blob is absent).
e2e_describe "a spec stage writes nothing; no journal is committed in the clone"
sg_seed spec
fe_worker_says "worker-result=$SG_OK" worker-outputs=none
sg_run
sg_expect stage_failed "spec_marker_missing section=## Specification journal=.decisions/issue-7.md"
fi
if sg_run_id SG-SPEC2; then
sg_new sg-spec2-other-marker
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
sg_new sg-spec3-files-txt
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
sg_new "sg-toolong1-$SO_HALF"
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
sg_new "sg-size1-journal-$SO_HALF"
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
sg_new "sg-size1-goal-$SO_HALF"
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
sg_new sg-pr1-marker
# Source: design-step D-10 (line 1 is the marker), D-13 (spec_hash_unrecorded).
e2e_describe "an open_pr stage writes out/pr.md without its marker line"
sg_seed open_pr
fe_seed_spec "$SG_WT" "$SG_KEY"
fe_worker_says "worker-result=$SG_OK" worker-outputs=none \
  "worker-script=printf '# Title\n\nCloses #7\n' > \"\$FLOW_FACTORY_IO/out/pr.md\""
sg_run
sg_expect stage_failed "pr_md_invalid marker"

sg_new sg-pr1b-valid
e2e_describe "a valid out/pr.md after fe_seed_spec"
sg_seed open_pr
fe_seed_spec "$SG_WT" "$SG_KEY"
fe_worker_says "worker-result=$SG_OK"
sg_run
sg_expect stage_succeeded

sg_new sg-pr1c-hash-null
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
sg_new sg-build1-no-change
# Source: design-step D-13 step (5) (build_no_commits).
e2e_describe "a build that changes nothing"
sg_seed build
fe_worker_says "worker-result=$SG_OK" worker-outputs=none
sg_run
sg_expect stage_failed build_no_commits
fi
if sg_run_id SG-BUILD5; then
sg_new sg-build5-real-pipeline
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
sg_new sg-build2-goal-branch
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
sg_new sg-build4-unmarked-design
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
sg_new sg-stale1-files-txt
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
sg_new "sg-stale2$SO_HALF-resume"
# Source: design-step D-13 (out/ files removed at every launch, resume
# included; the resume prompt's removed-outputs line); T:39.
e2e_describe "rework attempt 1 writes out/resolution.md and out/replies.jsonl$([ "$SO_HALF" = b ] && printf ' and out/replies/901.md') then fails; row 39 resumes it"
sg_seed rework 7 "d['pr'] = 12"
# The relaunch reads the PR's lists for its in/ files (#359 plan W6-1).
so_world
so_head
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
  sg_expect stage_failed "review_out_invalid resolution.md missing" "$SG_KEY-rework-2"
  e2e_expect_equal "absent absent" "$([ -e "$SG_IO/out/replies.jsonl" ] && echo present || echo absent) $([ -e "$SG_IO/out/replies" ] && echo present || echo absent)" "out/replies.jsonl and out/replies/ after the launch"
  SO_P=$(grep -F "were removed" "$SG_J/results/$SG_KEY-rework-2.prompt.md")
  e2e_expect_equal "1 1" "$(printf '%s\n' "$SO_P" | grep -c 'resolution\.md') $(printf '%s\n' "$SO_P" | grep -c 'replies\.jsonl')" "the resume prompt's removed-outputs line names resolution.md and replies.jsonl ($SO_P)"
else
  # out/replies/ was removed at the launch (D-13), so the folder the line
  # names is missing (#359 design-step F-09: the folder guard runs before
  # each body read).
  sg_expect stage_failed "review_out_invalid replies.jsonl replies_folder=missing" "$SG_KEY-rework-2"
fi
done

# ---------------------------------------------------------------- SG-STALE3
if sg_run_id SG-STALE3; then
sg_new sg-stale3-after-park
# Source: design-step D-13 (a resume after a park removes the out/ files too);
# T:43a, T:44r.
e2e_describe "a rework's last attempt writes out/resolution.md and fails; row 43a parks the job; the person retries and the resumed worker writes nothing"
sg_seed rework 7 "d['pr'] = 12
d['attempt'] = 2
d['vouch_at'] = '2026-11-16T00:00:00Z'"
so_world
so_head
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
sg_expect stage_failed "review_out_invalid resolution.md missing" "$SG_KEY-rework-2"
e2e_expect_equal 1 "$(grep -cF "were removed" "$SG_J/results/$SG_KEY-rework-2.prompt.md")" "the resume prompt's removed-outputs line"
fi

# ---------------------------------------------------------------- SG-STALE4
if sg_run_id SG-STALE4; then
sg_new sg-stale4-out-link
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
sg_new "sg-halt1-$SO_STAGE"
# Source: design-step D-13 (a command that stopped on a context check writes
# none of its outputs, so the stage fails).
e2e_describe "a $SO_STAGE stage prints 'factory context invalid; stopping', writes no out/ file and ends with a success"
sg_seed "$SO_STAGE" 7 "d['pr'] = 12"
fe_worker_says "worker-result=$SG_OK" worker-outputs=none "worker-script=echo 'factory context invalid; stopping'"
sg_run
# #359 design-step F-09: every review or rework out-file fault is
# review_out_invalid <file> <why>; the first file read is review-body.md or
# resolution.md.
if [ "$SO_STAGE" = review ]; then sg_expect stage_failed "review_out_invalid review-body.md missing"
else sg_expect stage_failed "review_out_invalid resolution.md missing"; fi
e2e_expect_equal none "$(so_review_dir)" "J/review/ after the refused check"
done
sg_new sg-halt1-resolve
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
sg_new sg-rev1-review
# Source: design-step D-13 (review-body.md; resolution.md and replies.jsonl).
e2e_describe "a review stage writes a valid out/review-body.md and out/resolution-marker.md (the stand-in's cycle lines, MARKER_CYCLE=1)"
sg_seed review 7 "d['pr'] = 12"
fe_worker_says "worker-result=$SG_OK"
sg_run
sg_expect stage_succeeded
e2e_expect_equal "resolution-marker.md review-body.md" "$(so_copies "$SG_ID")" "the engine copies (#359 design-step F-09)"
for SO_HALF in ok zero missing empty; do
sg_new "sg-rev1-rework-$SO_HALF"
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
if [ "$SO_HALF" = ok ]; then
  sg_expect stage_succeeded
  e2e_expect_equal "replies.jsonl replies/5.md replies/6.md resolution.md" "$(so_copies "$SG_ID")" "the engine copies (#359 design-step F-09)"
else
  # #359 design-step F-09: the reader's line rules, wrapped.
  sg_expect stage_failed "review_out_invalid replies.jsonl replies_invalid line=1"
  e2e_expect_equal none "$(so_review_dir)" "J/review/ after the refused check"
fi
done
fi

# ---------------------------------------------------------------- SG-RO1 .. SG-RO20
# The review and rework out-file checks and the engine copies (#359
# design-step F-09, spec.md "Out files and engine copies"; plan W3-1). The
# cycle lines below follow references/finding-ledger-parser.md:24-49.
if sg_run_id SG-RO1; then
sg_new sg-ro1-review-copies
# Source: design-step F-09 (both review files required; N is MARKER_CYCLE of
# J/in-copies/review-context.env; the copies are the bytes checked, under
# J/review/<directive id>/).
e2e_describe "a review stage with MARKER_CYCLE=2 writes review-body.md with a 7-field FINDINGS row and resolution-marker.md, both at cycle 2"
sg_seed review 7 "d['pr'] = 12"
sg_review_context 2 2
fe_worker_says "worker-result=$SG_OK" \
  "worker-review-line=Review notes. <!-- FLOW_REVIEW_CYCLE:2 FINDINGS:[F1|P2|style|src/x.txt:1|open|HIGH|consensus] -->"
sg_run
sg_expect stage_succeeded
e2e_expect_equal "$SG_ID" "$(so_review_dir)" "J/review/ holds only the directive's copy folder"
e2e_expect_equal "resolution-marker.md review-body.md" "$(so_copies "$SG_ID")" "the copies"
so_same "$SG_ID" review-body.md resolution-marker.md
fi

if sg_run_id SG-RO2; then
sg_new sg-ro2-cycle-from-engine
# Source: design-step F-09 (N equal to MARKER_CYCLE of
# J/in-copies/review-context.env, never the worker's own number).
e2e_describe "J/in-copies/review-context.env says MARKER_CYCLE=2; the review writes cycle 3 in review-body.md (resolution-marker.md at 2)"
sg_seed review 7 "d['pr'] = 12"
sg_review_context 2 2
fe_worker_says "worker-result=$SG_OK" "worker-review-line=<!-- FLOW_REVIEW_CYCLE:3 FINDINGS:[] -->"
sg_run
sg_expect_prefix stage_failed "review_out_invalid review-body.md"
e2e_expect_equal none "$(so_review_dir)" "J/review/"
fi

if sg_run_id SG-RO3; then
sg_new sg-ro3-row-field
# Source: design-step F-09 (category only [A-Za-z0-9._~/:@+= %-]); spec.md
# risk map fixture (d).
e2e_describe "a review FINDINGS row whose category is 'x --> @someone <!--'"
sg_seed review 7 "d['pr'] = 12"
fe_worker_says "worker-result=$SG_OK" "worker-review-line=<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[F1|P1|x --> @someone <!--|a.py:1|open] -->"
sg_run
sg_expect_prefix stage_failed "review_out_invalid review-body.md"
e2e_expect_equal none "$(so_review_dir)" "J/review/"
fi

if sg_run_id SG-RO4; then
sg_new sg-ro4-spaces
# Source: design-step F-09 (any number of spaces before -->, spaces after
# commas removed, as flow-check-resolution-body.sh:79 and merge.md:379 read
# them).
e2e_describe "resolution-marker.md holds 'RESOLVED:[F1, F2]' and two spaces before -->; review-body.md lists F1 and F2"
sg_seed review 7 "d['pr'] = 12"
fe_worker_says "worker-result=$SG_OK" \
  "worker-review-line=<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[F1|P1|sec|a.py:1|open, F2|P3|doc|b.md:2|open] -->" \
  "worker-resolution-line=<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[F1, F2] ESCALATED:[] DISPUTED:[]  -->"
sg_run
sg_expect stage_succeeded
e2e_expect_equal "resolution-marker.md review-body.md" "$(so_copies "$SG_ID")" "the copies"
so_same "$SG_ID" review-body.md resolution-marker.md
fi

if sg_run_id SG-RO5; then
sg_new sg-ro5-two-markers
# Source: design-step F-09 (exactly one cycle marker in review-body.md).
e2e_describe "review-body.md holds two valid review cycle markers"
sg_seed review 7 "d['pr'] = 12"
fe_worker_says "worker-result=$SG_OK" "worker-review-line=<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[] -->
<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[] -->"
sg_run
sg_expect_prefix stage_failed "review_out_invalid review-body.md"
e2e_expect_equal none "$(so_review_dir)" "J/review/"
fi

if sg_run_id SG-RO6; then
sg_new sg-ro6-no-resolution-marker
# Source: design-step F-09 (resolution-marker.md becomes required for review).
e2e_describe "a review writes a valid review-body.md and no resolution-marker.md"
sg_seed review 7 "d['pr'] = 12"
fe_worker_says "worker-result=$SG_OK" worker-outputs=none "worker-script=printf 'Notes.\n<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[] -->\n' > \"\$FLOW_FACTORY_IO/out/review-body.md\""
sg_run
sg_expect_prefix stage_failed "review_out_invalid resolution-marker.md"
e2e_expect_equal none "$(so_review_dir)" "J/review/"
fi

# so_replies_script <line>... — worker-script lines that write
# out/replies/r1.md and r2.md and out/replies.jsonl holding the given lines.
so_replies_script() {
  printf '%s\n' "mkdir -p \"\$FLOW_FACTORY_IO/out/replies\"" \
    "printf 'Reply one.\\n' > \"\$FLOW_FACTORY_IO/out/replies/r1.md\"" \
    "printf 'Reply two.\\n' > \"\$FLOW_FACTORY_IO/out/replies/r2.md\""
  printf "printf '%%s\\\\n' %s > \"\$FLOW_FACTORY_IO/out/replies.jsonl\"\n" "$(printf '%q ' "$@")"
}

if sg_run_id SG-RO7; then
sg_new sg-ro7-rework-copies
# Source: design-step F-09 (rework's resolution.md at RESOLUTION_CYCLE,
# address.md:850; copies of resolution.md, replies.jsonl and replies/<name>).
# MARKER_CYCLE is 3, so a check against it would refuse this file.
e2e_describe "a rework with MARKER_CYCLE=3 and RESOLUTION_CYCLE=2 writes resolution.md at cycle 2 and two replies.jsonl lines"
sg_seed rework 7 "d['pr'] = 12"
sg_review_context 3 2
fe_worker_says "worker-result=$SG_OK" "worker-script=$(so_replies_script '{"comment_id": 77, "body_file": "replies/r1.md"}' '{"comment_id": 78, "body_file": "replies/r2.md"}')"
sg_run
sg_expect stage_succeeded
e2e_expect_equal "replies.jsonl replies/r1.md replies/r2.md resolution.md" "$(so_copies "$SG_ID")" "the copies"
so_same "$SG_ID" resolution.md replies.jsonl replies/r1.md replies/r2.md
fi

if sg_run_id SG-RO8; then
sg_new sg-ro8-rework-cycle
# Source: design-step F-09 (rework: N equal to RESOLUTION_CYCLE, not
# MARKER_CYCLE).
e2e_describe "a rework with MARKER_CYCLE=3 and RESOLUTION_CYCLE=2 writes resolution.md at cycle 3"
sg_seed rework 7 "d['pr'] = 12"
sg_review_context 3 2
fe_worker_says "worker-result=$SG_OK" "worker-resolution-line=<!-- FLOW_RESOLUTION_CYCLE:3 RESOLVED:[] ESCALATED:[] DISPUTED:[] -->"
sg_run
sg_expect_prefix stage_failed "review_out_invalid resolution.md"
e2e_expect_equal none "$(so_review_dir)" "J/review/"
fi

if sg_run_id SG-RO9; then
sg_new sg-ro9-duplicate-comment
# Source: design-step F-09 (one replies.jsonl line per comment_id:
# review_out_invalid replies.jsonl duplicate_comment_id).
e2e_describe "a rework's replies.jsonl names comment_id 77 on two lines"
sg_seed rework 7 "d['pr'] = 12"
fe_worker_says "worker-result=$SG_OK" "worker-script=$(so_replies_script '{"comment_id": 77, "body_file": "replies/r1.md"}' '{"comment_id": 77, "body_file": "replies/r2.md"}')"
sg_run
sg_expect stage_failed "review_out_invalid replies.jsonl duplicate_comment_id"
e2e_expect_equal none "$(so_review_dir)" "J/review/"
fi

if sg_run_id SG-RO10; then
sg_new sg-ro10-duplicate-finding
# Source: design-step F-09 (a FINDINGS ID on two rows of one cycle line:
# review_out_invalid review-body.md duplicate_finding_id).
e2e_describe "review-body.md's cycle line lists F1 on two rows"
sg_seed review 7 "d['pr'] = 12"
fe_worker_says "worker-result=$SG_OK" "worker-review-line=<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[F1|P1|a|b.py:1|open,F1|P2|a|b.py:2|open] -->"
sg_run
sg_expect stage_failed "review_out_invalid review-body.md duplicate_finding_id"
e2e_expect_equal none "$(so_review_dir)" "J/review/"
sg_new sg-ro10b-distinct-findings
e2e_describe "the control: the same rows with ids F1 and F2"
sg_seed review 7 "d['pr'] = 12"
fe_worker_says "worker-result=$SG_OK" "worker-review-line=<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[F1|P1|a|b.py:1|open,F2|P2|a|b.py:2|open] -->"
sg_run
sg_expect stage_succeeded
so_same "$SG_ID" review-body.md resolution-marker.md
fi

if sg_run_id SG-RO11; then
sg_new sg-ro11-resolution-id-review
# Source: design-step F-09 (every RESOLVED, ESCALATED and DISPUTED id on the
# ID allowlist [A-Za-z][A-Za-z0-9_-]*); spec.md risk map fixture (h).
e2e_describe "a review's resolution-marker.md cycle line is RESOLVED:[F1 --> @x <!--] at MARKER_CYCLE=2"
sg_seed review 7 "d['pr'] = 12"
sg_review_context 2 2
fe_worker_says "worker-result=$SG_OK" "worker-resolution-line=<!-- FLOW_RESOLUTION_CYCLE:2 RESOLVED:[F1 --> @x <!--] ESCALATED:[] DISPUTED:[] -->"
sg_run
sg_expect_prefix stage_failed "review_out_invalid resolution-marker.md"
e2e_expect_equal none "$(so_review_dir)" "J/review/"
sg_new sg-ro11b-resolution-id-rework
e2e_describe "a rework's resolution.md cycle line is RESOLVED:[F1 --> @x <!--] at RESOLUTION_CYCLE=2"
sg_seed rework 7 "d['pr'] = 12"
sg_review_context 2 2
fe_worker_says "worker-result=$SG_OK" "worker-resolution-line=<!-- FLOW_RESOLUTION_CYCLE:2 RESOLVED:[F1 --> @x <!--] ESCALATED:[] DISPUTED:[] -->"
sg_run
sg_expect_prefix stage_failed "review_out_invalid resolution.md"
e2e_expect_equal none "$(so_review_dir)" "J/review/"
fi

# so_rework_out — a valid rework out folder written by hand for the direct
# calls: resolution.md at RESOLUTION_CYCLE 1 (sg_seed's context), and
# out/replies/ made; the scenario writes replies.jsonl and the bodies.
so_rework_out() {
  mkdir -p "$SG_IO/out/replies"
  printf 'Addressed.\n<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[] ESCALATED:[] DISPUTED:[] -->\n' > "$SG_IO/out/resolution.md"
}

if sg_run_id SG-RO12; then
sg_new sg-ro12-one-read
# Source: design-step F-09 (each out file read once; every check runs on the
# temporary copy, never on out/, so the copies are the bytes checked). The
# wrapper writes 0xff 0xfe over each out file right after its read: a check
# on out/ followed by a second read would copy those bytes.
e2e_describe "a direct check_review_out call on a rework out folder (resolution.md, a one-line replies.jsonl, replies/r1.md), each out file overwritten with 0xff 0xfe after its read"
sg_seed rework 7 "d['pr'] = 12"
so_rework_out
printf 'Reply one.\n' > "$SG_IO/out/replies/r1.md"
printf '%s\n' '{"comment_id": 77, "body_file": "replies/r1.md"}' > "$SG_IO/out/replies.jsonl"
mkdir -p "$E2E_DIR/saved/replies"
cp "$SG_IO/out/resolution.md" "$SG_IO/out/replies.jsonl" "$E2E_DIR/saved/"
cp "$SG_IO/out/replies/r1.md" "$E2E_DIR/saved/replies/"
so_direct "$SG_ID" overwrite
e2e_expect_equal "call 1: OK
call 1: reads under out/replies: 1 replies/r1.md" "$E2E_OUT" "the call ($E2E_ERR)"
e2e_expect_equal "replies.jsonl replies/r1.md resolution.md" "$(so_copies "$SG_ID")" "the copies"
SO_SAVED=1 so_same "$SG_ID" resolution.md replies.jsonl replies/r1.md
e2e_expect_equal "$SG_ID" "$(so_review_dir)" "J/review/ holds only the copy folder"
sg_new sg-ro12b-not-utf8
e2e_describe "the same folder with no wrapper, replies/r1.md holding 0xff 0xfe from the start"
sg_seed rework 7 "d['pr'] = 12"
so_rework_out
printf '\377\376' > "$SG_IO/out/replies/r1.md"
printf '%s\n' '{"comment_id": 77, "body_file": "replies/r1.md"}' > "$SG_IO/out/replies.jsonl"
so_direct "$SG_ID" none
e2e_expect_equal "call 1: REFUSED review_out_invalid" "$(printf '%s\n' "$E2E_OUT" | head -n 1 | cut -c1-34)" "the call ($E2E_OUT $E2E_ERR)"
e2e_expect_equal none "$(so_review_dir)" "J/review/: no copy and no temporary folder"
fi

if sg_run_id SG-RO13; then
sg_new sg-ro13-replies-link
# Source: design-step F-09 (jobs.real_dir_or_refuse(<out>/replies, <out>)
# before each body read: out/replies as a link is refused, and nothing under
# it is read).
e2e_describe "a direct check_review_out call; out/replies is a link to a scratch folder outside the job holding a valid r1.md; replies.jsonl names replies/r1.md for comment 77"
sg_seed rework 7 "d['pr'] = 12"
so_rework_out
rmdir "$SG_IO/out/replies"
mkdir -p "$E2E_DIR/outside"
printf 'A secret from outside the job.\n' > "$E2E_DIR/outside/r1.md"
ln -s "$E2E_DIR/outside" "$SG_IO/out/replies"
printf '%s\n' '{"comment_id": 77, "body_file": "replies/r1.md"}' > "$SG_IO/out/replies.jsonl"
so_direct "$SG_ID" log
e2e_expect_equal "call 1: REFUSED review_out_invalid replies.jsonl" "$(printf '%s\n' "$E2E_OUT" | head -n 1 | cut -c1-48)" "the call ($E2E_OUT $E2E_ERR)"
e2e_expect_equal yes "$(grep -q link <<<"$(printf '%s\n' "$E2E_OUT" | head -n 1)" && echo yes || echo no)" "the reason names the link ($E2E_OUT)"
e2e_expect_equal "call 1: reads under out/replies: 0" "$(printf '%s\n' "$E2E_OUT" | sed -n 2p)" "no read under the link"
e2e_expect_equal none "$(so_review_dir)" "J/review/: no copy and no temporary folder"
fi

if sg_run_id SG-RO14; then
sg_new sg-ro14a-line-bound-first
# Source: design-step F-09 (the replies.jsonl bytes are parsed with the
# reader's line rules before any reply body is read); REPLIES_LINES is 1,000
# (spec.py:322-323), so line 1,001 is the one refused.
e2e_describe "a direct check_review_out call; replies.jsonl has 1,001 lines, comment ids 1 to 1001, naming replies/r1.md to r1001.md, each present and valid"
sg_seed rework 7 "d['pr'] = 12"
so_rework_out
"$(fe_python)" -I -c 'import os, sys
out = sys.argv[1]
with open(os.path.join(out, "replies.jsonl"), "w") as f:
    for i in range(1, 1002):
        f.write("{\"comment_id\": %d, \"body_file\": \"replies/r%d.md\"}\n" % (i, i))
        with open(os.path.join(out, "replies", "r%d.md" % i), "w") as g:
            g.write("Reply %d.\n" % i)' "$SG_IO/out"
e2e_expect_equal "1001 1001" "$(wc -l < "$SG_IO/out/replies.jsonl" | tr -d ' ') $(ls "$SG_IO/out/replies" | wc -l | tr -d ' ')" "the fixture: lines and body files"
so_direct "$SG_ID" log
e2e_expect_equal "call 1: REFUSED review_out_invalid replies.jsonl replies_invalid line=1001
call 1: reads under out/replies: 0" "$E2E_OUT" "the call ($E2E_ERR)"
e2e_expect_equal none "$(so_review_dir)" "J/review/: no copy and no temporary folder"
sg_new sg-ro14b-one-read-per-name
# Source: design-step F-09 (each distinct named body is read once and the
# copy holds it once). The second call is the same directive reaching its
# stage end again: its copy folder is replaced, not refused.
e2e_describe "a direct check_review_out call, twice; replies.jsonl has two lines, comment ids 77 and 78, both naming replies/r1.md"
sg_seed rework 7 "d['pr'] = 12"
so_rework_out
printf 'Reply one.\n' > "$SG_IO/out/replies/r1.md"
printf '%s\n' '{"comment_id": 77, "body_file": "replies/r1.md"}' '{"comment_id": 78, "body_file": "replies/r1.md"}' > "$SG_IO/out/replies.jsonl"
SO_CALLS=2 so_direct "$SG_ID" log
e2e_expect_equal "call 1: OK
call 1: reads under out/replies: 1 replies/r1.md
call 2: OK
call 2: reads under out/replies: 1 replies/r1.md" "$E2E_OUT" "the calls ($E2E_ERR)"
e2e_expect_equal "replies.jsonl replies/r1.md resolution.md" "$(so_copies "$SG_ID")" "the copies: r1.md once"
so_same "$SG_ID" resolution.md replies.jsonl replies/r1.md
e2e_expect_equal "$SG_ID" "$(so_review_dir)" "J/review/ holds only the copy folder"
fi

if sg_run_id SG-RO15; then
sg_new sg-ro15-case-collision
# Source: design-step F-09 (each distinct body named is read once and copied
# once; a refusal is review_out_invalid <file> <why>), and the lead's rule for
# #359 review finding F1: body_file names that are the same after
# os.path.normcase, casefold and NFC are refused as replies_invalid at the
# later line, before any copy is written. Both files are written: on a
# case-sensitive disk they are two files, on a case-insensitive one the
# second write replaces the first; the expected lines hold either way.
e2e_describe "a direct check_review_out call; replies.jsonl names replies/r1.md for comment 77 and replies/R1.md for comment 78"
sg_seed rework 7 "d['pr'] = 12"
so_rework_out
printf 'Reply one.\n' > "$SG_IO/out/replies/r1.md"
printf 'Reply two.\n' > "$SG_IO/out/replies/R1.md"
printf '%s\n' '{"comment_id": 77, "body_file": "replies/r1.md"}' '{"comment_id": 78, "body_file": "replies/R1.md"}' > "$SG_IO/out/replies.jsonl"
so_direct "$SG_ID" log
e2e_expect_equal "call 1: REFUSED review_out_invalid replies.jsonl replies_invalid line=2
call 1: reads under out/replies: 1 replies/r1.md" "$E2E_OUT" "the call ($E2E_ERR)"
e2e_expect_equal none "$(so_review_dir)" "J/review/: no copy and no temporary folder"
sg_new sg-ro15b-normalisation-collision
# Source: as sg-ro15; e with a combining acute (NFD) and the single code
# point (NFC) are one name after NFC.
e2e_describe "a direct check_review_out call; replies.jsonl names replies/caf\\u00e9.md (NFC) for comment 77 and replies/cafe\\u0301.md (NFD) for comment 78"
sg_seed rework 7 "d['pr'] = 12"
so_rework_out
"$(fe_python)" -I -c 'import json, os, sys
out = sys.argv[1]
names = ["replies/caf\u00e9.md", "replies/cafe\u0301.md"]
for k, n in enumerate(names):
    with open(os.path.join(out, n), "w", encoding="utf-8") as f:
        f.write("Reply %d.\n" % k)
with open(os.path.join(out, "replies.jsonl"), "w", encoding="utf-8") as f:
    for cid, n in zip((77, 78), names):
        f.write(json.dumps({"comment_id": cid, "body_file": n}) + "\n")' "$SG_IO/out"
so_direct "$SG_ID" none
e2e_expect_equal "call 1: REFUSED review_out_invalid replies.jsonl replies_invalid line=2" "$(printf '%s\n' "$E2E_OUT" | head -n 1)" "the call ($E2E_OUT $E2E_ERR)"
e2e_expect_equal none "$(so_review_dir)" "J/review/: no copy and no temporary folder"
fi

if sg_run_id SG-RO16; then
sg_new sg-ro16-copy-unwritable
# Source: design-step F-09 (on any error the temporary folder is removed; a
# refusal is review_out_invalid <file> <why>), and the lead's rule for #359
# review finding F1: an OSError while writing the copies is
# review_out_invalid <name> unwritable, never a bare error.
e2e_describe "a direct check_review_out call on a valid rework out folder; the engine's write of the copy of replies/r1.md fails with ENOSPC"
sg_seed rework 7 "d['pr'] = 12"
so_rework_out
printf 'Reply one.\n' > "$SG_IO/out/replies/r1.md"
printf '%s\n' '{"comment_id": 77, "body_file": "replies/r1.md"}' > "$SG_IO/out/replies.jsonl"
so_direct "$SG_ID" nospace
e2e_expect_equal "call 1: REFUSED review_out_invalid replies/r1.md unwritable
call 1: reads under out/replies: 1 replies/r1.md" "$E2E_OUT" "the call ($E2E_ERR)"
e2e_expect_equal none "$(so_review_dir)" "J/review/: no copy and no temporary folder"
fi

# so_review_out — a valid review out folder written by hand for the direct
# calls: review-body.md and resolution-marker.md at cycle 1 (sg_seed's
# context).
SO_REVIEW_BODY='Review notes.
<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[F1|P2|style|src/x.txt:1|open] -->'
SO_RESOLUTION='Resolution notes.
<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[F1] ESCALATED:[] DISPUTED:[] -->'
so_review_out() {
  mkdir -p "$SG_IO/out"
  printf '%s\n' "$SO_REVIEW_BODY" > "$SG_IO/out/review-body.md"
  printf '%s\n' "$SO_RESOLUTION" > "$SG_IO/out/resolution-marker.md"
}
# so_outside <name> <text> — a file outside the job holding text (a valid out
# file, so a check that followed a link to it would pass); prints its path.
so_outside() {
  mkdir -p "$E2E_DIR/outside"
  printf '%s\n' "$2" > "$E2E_DIR/outside/$1"
  printf '%s\n' "$E2E_DIR/outside/$1"
}

if sg_run_id SG-RO17; then
sg_new sg-ro17-review-one-read
# Source: design-step F-09 (each out file read once, through
# read_worker_file; every check runs on the temporary copy). The wrapper
# writes 0xff 0xfe over each out file right after its read, as sg-ro12 does
# for rework: a second read, or a read that bypasses read_worker_file and
# comes after the wrapper's write, would copy or check those bytes.
e2e_describe "a direct check_review_out call on a valid review out folder, each out file overwritten with 0xff 0xfe after its read"
sg_seed review 7 "d['pr'] = 12"
so_review_out
mkdir -p "$E2E_DIR/saved"
cp "$SG_IO/out/review-body.md" "$SG_IO/out/resolution-marker.md" "$E2E_DIR/saved/"
so_direct "$SG_ID" overwrite
e2e_expect_equal "call 1: OK
call 1: reads under out/replies: 0" "$E2E_OUT" "the call ($E2E_ERR)"
e2e_expect_equal "resolution-marker.md review-body.md" "$(so_copies "$SG_ID")" "the copies"
SO_SAVED=1 so_same "$SG_ID" review-body.md resolution-marker.md
e2e_expect_equal fffe "$(od -An -tx1 < "$SG_IO/out/review-body.md" | tr -d ' \n')" "out/review-body.md bytes, in hex, after the call: the wrapper wrote over it, so it was read through read_worker_file"
e2e_expect_equal fffe "$(od -An -tx1 < "$SG_IO/out/resolution-marker.md" | tr -d ' \n')" "out/resolution-marker.md bytes, in hex, after the call: read through read_worker_file"
fi

if sg_run_id SG-RO18; then
# Source: design-step F-09 and references/flow-factory.md (out files are read
# only through read_worker_file, which refuses a link or a file that is not
# regular and stops at the size limit, 65,536 bytes: spec.py TEXT_OUT_CAP);
# _review_refused names them review_out_invalid <file> link, not_regular,
# too_large.
sg_new sg-ro18a-review-body-link
e2e_describe "a direct check_review_out call; out/review-body.md is a link to a valid review body outside the job"
sg_seed review 7 "d['pr'] = 12"
so_review_out
ln -sf "$(so_outside review-body.md "$SO_REVIEW_BODY")" "$SG_IO/out/review-body.md"
so_direct "$SG_ID" none
e2e_expect_equal "call 1: REFUSED review_out_invalid review-body.md link" "$(printf '%s\n' "$E2E_OUT" | head -n 1)" "the call ($E2E_OUT $E2E_ERR)"
e2e_expect_equal none "$(so_review_dir)" "J/review/: no copy and no temporary folder"
sg_new sg-ro18b-review-body-fifo
e2e_describe "a direct check_review_out call; out/review-body.md is a FIFO with no writer"
sg_seed review 7 "d['pr'] = 12"
so_review_out
rm -f "$SG_IO/out/review-body.md"
mkfifo "$SG_IO/out/review-body.md"
so_direct "$SG_ID" none
e2e_expect_equal "call 1: REFUSED review_out_invalid review-body.md not_regular" "$(printf '%s\n' "$E2E_OUT" | head -n 1)" "the call ($E2E_OUT $E2E_ERR)"
e2e_expect_equal none "$(so_review_dir)" "J/review/: no copy and no temporary folder"
sg_new sg-ro18c-review-body-over-cap
e2e_describe "a direct check_review_out call; out/review-body.md is a valid review body padded to 65,537 bytes"
sg_seed review 7 "d['pr'] = 12"
so_review_out
"$(fe_python)" -I -c 'import sys
path, size, tail = sys.argv[1], int(sys.argv[2]), (sys.argv[3] + "\n").encode()
pad = size - len(tail) - 1
with open(path, "wb") as f:
    f.write(b"x" * pad + b"\n" + tail)' "$SG_IO/out/review-body.md" 65537 "$SO_REVIEW_BODY"
e2e_expect_equal 65537 "$(wc -c < "$SG_IO/out/review-body.md" | tr -d ' ')" "the fixture's size"
so_direct "$SG_ID" none
e2e_expect_equal "call 1: REFUSED review_out_invalid review-body.md too_large" "$(printf '%s\n' "$E2E_OUT" | head -n 1)" "the call ($E2E_OUT $E2E_ERR)"
e2e_expect_equal none "$(so_review_dir)" "J/review/: no copy and no temporary folder"
sg_new sg-ro18d-review-body-at-cap
e2e_describe "the control: the same body padded to 65,536 bytes"
sg_seed review 7 "d['pr'] = 12"
so_review_out
"$(fe_python)" -I -c 'import sys
path, size, tail = sys.argv[1], int(sys.argv[2]), (sys.argv[3] + "\n").encode()
pad = size - len(tail) - 1
with open(path, "wb") as f:
    f.write(b"x" * pad + b"\n" + tail)' "$SG_IO/out/review-body.md" 65536 "$SO_REVIEW_BODY"
e2e_expect_equal 65536 "$(wc -c < "$SG_IO/out/review-body.md" | tr -d ' ')" "the fixture's size"
so_direct "$SG_ID" none
e2e_expect_equal "call 1: OK" "$(printf '%s\n' "$E2E_OUT" | head -n 1)" "the call ($E2E_OUT $E2E_ERR)"
so_same "$SG_ID" review-body.md resolution-marker.md
fi

if sg_run_id SG-RO19; then
# Source: as SG-RO18, for the two resolution files.
sg_new sg-ro19a-resolution-marker-link
e2e_describe "a direct check_review_out call; out/resolution-marker.md is a link to a valid resolution marker outside the job"
sg_seed review 7 "d['pr'] = 12"
so_review_out
ln -sf "$(so_outside resolution-marker.md "$SO_RESOLUTION")" "$SG_IO/out/resolution-marker.md"
so_direct "$SG_ID" none
e2e_expect_equal "call 1: REFUSED review_out_invalid resolution-marker.md link" "$(printf '%s\n' "$E2E_OUT" | head -n 1)" "the call ($E2E_OUT $E2E_ERR)"
e2e_expect_equal none "$(so_review_dir)" "J/review/: no copy and no temporary folder"
sg_new sg-ro19b-resolution-link
e2e_describe "a direct check_review_out call on a rework; out/resolution.md is a link to a valid resolution outside the job"
sg_seed rework 7 "d['pr'] = 12"
so_rework_out
ln -sf "$(so_outside resolution.md "$SO_RESOLUTION")" "$SG_IO/out/resolution.md"
so_direct "$SG_ID" none
e2e_expect_equal "call 1: REFUSED review_out_invalid resolution.md link" "$(printf '%s\n' "$E2E_OUT" | head -n 1)" "the call ($E2E_OUT $E2E_ERR)"
e2e_expect_equal none "$(so_review_dir)" "J/review/: no copy and no temporary folder"
fi

if sg_run_id SG-RO20; then
sg_new sg-ro20-reply-body-link
# Source: design-step F-09 and references/flow-factory.md (each body read
# through read_worker_file, which refuses a link; a body fault is
# replies_invalid line=<n>).
e2e_describe "a direct check_review_out call; out/replies/r1.md is a link to a valid reply outside the job; replies.jsonl names it for comment 77"
sg_seed rework 7 "d['pr'] = 12"
so_rework_out
ln -sf "$(so_outside r1.md 'A secret from outside the job.')" "$SG_IO/out/replies/r1.md"
printf '%s\n' '{"comment_id": 77, "body_file": "replies/r1.md"}' > "$SG_IO/out/replies.jsonl"
so_direct "$SG_ID" log
e2e_expect_equal "call 1: REFUSED review_out_invalid replies.jsonl replies_invalid line=1
call 1: reads under out/replies: 0" "$E2E_OUT" "the call ($E2E_ERR)"
e2e_expect_equal none "$(so_review_dir)" "J/review/: no copy and no temporary folder"
fi

if sg_run_id SG-RO21; then
# Source: review finding MK-R2-1 and the lead's rule for it: a NUL byte in
# any out file whose text reaches a posted body (review-body.md,
# resolution-marker.md, resolution.md, each replies/<name>) is refused
# before any copy, as review_out_invalid <file> nul, and a reply body's
# fault as the other reply body faults are named (replies_invalid
# line=<n>). Each file below is valid but for one NUL that splits a ledger
# token in the prose, as the finding's failing input does.
sg_new sg-ro21a-review-body-nul
e2e_describe "a direct check_review_out call on a valid review out folder; review-body.md also holds the prose line 'see FINDINGS:<NUL>[F2|P1|a|b|open]'"
sg_seed review 7 "d['pr'] = 12"
so_review_out
printf 'Review notes.\n<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[F1|P2|style|src/x.txt:1|open] -->\nsee FINDINGS:\000[F2|P1|a|b|open]\n' > "$SG_IO/out/review-body.md"
e2e_expect_equal 1 "$(tr -cd '\000' < "$SG_IO/out/review-body.md" | wc -c | tr -d ' ')" "the fixture: NUL bytes in review-body.md"
so_direct "$SG_ID" none
e2e_expect_equal "call 1: REFUSED review_out_invalid review-body.md nul" "$(printf '%s\n' "$E2E_OUT" | head -n 1)" "the call ($E2E_OUT $E2E_ERR)"
e2e_expect_equal none "$(so_review_dir)" "J/review/: no copy and no temporary folder"
sg_new sg-ro21b-resolution-marker-nul
e2e_describe "a direct check_review_out call on a valid review out folder; resolution-marker.md also holds the prose line 'note ESCALATED:<NUL>[F9]'"
sg_seed review 7 "d['pr'] = 12"
so_review_out
printf 'Resolution notes.\n<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[F1] ESCALATED:[] DISPUTED:[] -->\nnote ESCALATED:\000[F9]\n' > "$SG_IO/out/resolution-marker.md"
e2e_expect_equal 1 "$(tr -cd '\000' < "$SG_IO/out/resolution-marker.md" | wc -c | tr -d ' ')" "the fixture: NUL bytes in resolution-marker.md"
so_direct "$SG_ID" none
e2e_expect_equal "call 1: REFUSED review_out_invalid resolution-marker.md nul" "$(printf '%s\n' "$E2E_OUT" | head -n 1)" "the call ($E2E_OUT $E2E_ERR)"
e2e_expect_equal none "$(so_review_dir)" "J/review/: no copy and no temporary folder"
sg_new sg-ro21c-resolution-nul
e2e_describe "a direct check_review_out call on a valid rework out folder; resolution.md also holds the prose line 'note RESOLVED:<NUL>[F1]'"
sg_seed rework 7 "d['pr'] = 12"
so_rework_out
printf 'Addressed.\n<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[] ESCALATED:[] DISPUTED:[] -->\nnote RESOLVED:\000[F1]\n' > "$SG_IO/out/resolution.md"
e2e_expect_equal 1 "$(tr -cd '\000' < "$SG_IO/out/resolution.md" | wc -c | tr -d ' ')" "the fixture: NUL bytes in resolution.md"
so_direct "$SG_ID" none
e2e_expect_equal "call 1: REFUSED review_out_invalid resolution.md nul" "$(printf '%s\n' "$E2E_OUT" | head -n 1)" "the call ($E2E_OUT $E2E_ERR)"
e2e_expect_equal none "$(so_review_dir)" "J/review/: no copy and no temporary folder"
sg_new sg-ro21d-reply-body-nul
e2e_describe "a direct check_review_out call on a valid rework out folder; replies.jsonl names replies/r1.md (valid) for comment 77 and replies/r2.md for comment 78, whose text is 'Reply two DISPUTED:<NUL>[F3]'"
sg_seed rework 7 "d['pr'] = 12"
so_rework_out
printf 'Reply one.\n' > "$SG_IO/out/replies/r1.md"
printf 'Reply two DISPUTED:\000[F3]\n' > "$SG_IO/out/replies/r2.md"
printf '%s\n' '{"comment_id": 77, "body_file": "replies/r1.md"}' '{"comment_id": 78, "body_file": "replies/r2.md"}' > "$SG_IO/out/replies.jsonl"
e2e_expect_equal 1 "$(tr -cd '\000' < "$SG_IO/out/replies/r2.md" | wc -c | tr -d ' ')" "the fixture: NUL bytes in replies/r2.md"
so_direct "$SG_ID" log
e2e_expect_equal "call 1: REFUSED review_out_invalid replies.jsonl replies_invalid line=2
call 1: reads under out/replies: 2 replies/r1.md replies/r2.md" "$E2E_OUT" "the call ($E2E_ERR)"
e2e_expect_equal none "$(so_review_dir)" "J/review/: no copy and no temporary folder"
fi

# ---------------------------------------------------------------- SG-JDIR1, SG-JDIR3
if sg_run_id SG-JDIR1; then
sg_new sg-jdir1-outside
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
sg_new sg-jdir3-local-nothing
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
sg_new sg-design1-empty
# Source: design-step D-08 (a marked ## Design with a body line).
e2e_describe "the marked ## Design has no body line"
sg_seed spec
fe_worker_says "worker-result=$SG_OK" worker-outputs=none "worker-script=$(sg_sections "")
$(so_files_line)"
sg_run
sg_expect stage_failed design_empty
fi
if sg_run_id SG-DESIGN2; then
sg_new sg-design2-risk-at-base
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
sg_new sg-prspec1-spec-edit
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
sg_new sg-scratch1-probe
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
sg_new sg-scratch2-real-job
e2e_describe "a real job issue-1-j1 (no probe_scratch), directive issue-1-j1-build-1, no outputs"
sg_seed build 1
fe_worker_says "worker-result=$SG_OK" worker-outputs=none
sg_run
sg_expect stage_failed build_no_commits
fi

# ---------------------------------------------------------------- SG-HASH0, SG-HASH0b
if sg_run_id SG-HASH0; then
sg_new sg-hash0-spec-text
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
sg_new sg-hash0b-fenced-heading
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

sg_mask_ids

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
