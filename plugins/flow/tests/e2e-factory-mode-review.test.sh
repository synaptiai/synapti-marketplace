# shellcheck shell=bash
# Factory mode in /flow:review (phase 1d, #357; design-step D-05, D-21, D-24,
# D-27; design factory_mode_in_commands "review.md"; plan W4-3).
#
# In factory mode review.md reads the pull request's facts from the job's
# in/review-context.env and its text from in/pr-feedback.md, takes changed
# files and file contents from git, and writes the review body and the
# resolution marker to out/ instead of posting them. The two helpers it calls
# take the factory values as flags (flow-review-exceptions.sh --base-oid
# --base-ref, flow-pr-linked-issue.sh --linked-issue), never from the
# environment. In off mode on a pull request, with flow.factory.enabled true,
# the context fence asks flow-live-job.sh about the linked issue and stops
# when a factory job is live (D-21).
#
# Every scenario runs the shipped text (e2e_run_fence by a line inside the
# fence, e2e_run_block by marker, or the indented fence found by a line inside
# it), never a copy. The worker context is the one e2e-factory-mode.test.sh
# calls valid (FM-CTX2's seeding): job 7 in build with its clone, current
# directive issue-7-j1-build-1, a live lease, cwd the clone and the eight
# FLOW_FACTORY_* variables. gh is a stub that logs every call and answers
# only repo view, api user, pr view of a pull request with a fixture, and the
# contents API (served from the scratch repository with git); any other call
# is logged as unhandled and exits 99.
#
# Ways it can be wrong, written down before the checks:
#   MR-F1  a factory-mode fence still reads the pull request from GitHub
#          (pr view, pr diff, api .../reviews|comments|commits|contents|files)
#          or calls api user or pr checkout
#   MR-F2  the changed files, the goal state or the goal text come from the
#          wrong commits (the working tree, the base instead of the head, or
#          the head instead of the merge base for the diff)
#   MR-F3  the goal path is issue-<linked>.goal.yaml, so a job whose goal id
#          is issue-7-f2 is reviewed against the earlier issue-7 goal
#   MR-F4  review-context.env is sourced or evaluated: an extra name is set,
#          a $(...) in a value runs, a value such as --output=x reaches git as
#          an option; or a misshapen value is used instead of stopping
#   MR-F5  flow-review-exceptions.sh with the flags still calls pr view or
#          api commits, reads the contents over the API, prints other output
#          than the gh path for the same base, or drops the default-branch
#          refusal; or it reads the base or the linked issue from the
#          environment, so a shell profile chooses them in off mode
#   MR-F6  flow-pr-linked-issue.sh --linked-issue calls gh, or accepts a value
#          that is not a positive integer
#   MR-F7  REVIEW_MODE=self still checks out, fetches, adds a worktree, or
#          reads the author and the current user from GitHub; the
#          minimal-scope follow-up issue fence still creates an issue
#   MR-F8  the cycles come from GitHub, or from the wrong keys of the file
#   MR-F9  the posting blocks still post, or write the out/ files without the
#          marker the engine validates
#   MR-F10 a fence prints FACTORY_MODE=on without being able to fail: the
#          check that each fence ran in factory mode passes for an invalid
#          context too
#   MR-F11 off mode with the factory enabled: the live-job guard does not run,
#          runs for the wrong issue, does not stop on a live job, or prints
#          something when there is no job
#   MR-F12 Path B's dispatch prose names no model setting for factory mode
#
# Ways the route reader of phase 1f (#359; design-step F-05, F-08; plan W1-4)
# can be wrong, written down before the checks:
#   MR-F13 REVIEW_ROUTE_BLOCK reads PR_HEAD_OID or REVIEW_RUN_PR_COMMANDS
#          from a variable an earlier fence set (each fence is a new shell,
#          so both are empty: every route stops, or the test-runner dispatch
#          is wrong)
#   MR-F14 in/review-route.env is sourced, so a value runs as code, or a key
#          of the fifteen is missing or misshapen and the review goes on
#   MR-F15 a missing, misshapen or stale route file falls back to
#          PATH_B_MODEL (the clone's branch-held agentTeamModel), with one
#          security dispatch and no critic
#   MR-F16 SECURITY_RUNS=2 prints one security dispatch, or a dispatch line
#          takes another agent's model key, or the critic gets no line
#   MR-F17 the block prints anything in ordinary mode
#   MR-F18 the critic switch in factory mode is read from the user tier, the
#          factory branch sits inside the GROUNDING_CRITIC_BEGIN..END block,
#          or a missing or misshapen route file reads as off
#   MR-F19 the factory Path B paragraph drops the holdout validation or the
#          requirements map, or the ordinary Path B sentence is edited
#   MR-F20 zero findings skip the resolution marker in factory mode (an
#          older ESCALATED then stays the latest one merge reads), or the
#          ordinary skip rule is rewritten for both modes
#   MR-F21 the factory follow-up sentence still counts REVIEW_CYCLE, which
#          is the round, not the review markers
#
# MR_ONLY="<id> <id> ..." runs only those scenarios; an id that names no
# scenario fails the file.

{ [ -n "${REPO_ROOT:-}" ] && declare -F _flow_assert_fail >/dev/null \
    && source "$REPO_ROOT/plugins/flow/tests/lib/e2e.sh"; } || {
  printf '%s\n' "cannot load tests/lib/e2e.sh; run this file with plugins/flow/tests/run.sh" >&2
  return 1 2>/dev/null; exit 1
}
# shellcheck source=lib/factory-e2e.sh
source "$REPO_ROOT/plugins/flow/tests/lib/factory-e2e.sh"

# MR_ONLY="<id> <id> ..." runs only those scenarios; an id that names no
# scenario fails the file.
_mr_ran=" "
mr_run() {
  [ -z "${MR_ONLY:-}" ] || case " $MR_ONLY " in *" $1 "*) ;; *) return 1 ;; esac
  _mr_ran="$_mr_ran$1 "
}

MR_MD=commands/review.md
MR_STOP="factory context invalid; stopping"
MR_MISSING="FACTORY_INPUT_MISSING=review-context.env"

# ---------------------------------------------------------------- helpers
mr_at() { "$(fe_python)" -I -c 'import sys, time; print(time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() + int(sys.argv[1]))))' "$1"; }
mr_phys() { (cd "$1" && pwd -P); }
mr_git() { local d="$1"; shift; _fe_in_scratch git -C "$d" "$@"; }

# mr_gh — replace gh with a stub that logs every call to $E2E_GH/calls.log
# and answers: repo view (repo.json), api user (user.json), pr view <n>
# (pr-<n>.json), and api -i repos/<o>/<r>/contents/<path>?ref=<sha> from the
# repository named in $E2E_GH/git-dir (200 with the base64 content, or 404).
# Every other call is logged to unhandled.log and exits 99.
mr_gh() {
  cat > "$E2E_BIN/gh" <<'STUB'
#!/usr/bin/env bash
d="${E2E_GH:?}"
printf '%s\n' "$*" >> "$d/calls.log"
jqexpr=""; a=()
while [ $# -gt 0 ]; do
  case "$1" in --jq) jqexpr="$2"; shift 2 ;; *) a+=("$1"); shift ;; esac
done
out() { if [ -n "$jqexpr" ]; then jq -r "$jqexpr" "$1"; else cat "$1"; fi; }
case "${a[0]:-} ${a[1]:-}" in
  "repo view") out "$d/repo.json"; exit ;;
  "api user") out "$d/user.json"; exit ;;
  "pr view")
    [ -f "$d/pr-${a[2]:-}.json" ] && { out "$d/pr-${a[2]}.json"; exit; } ;;
  "api -i")
    p="${a[2]:-}"
    case "$p" in
      repos/*/contents/*\?ref=*)
        path=${p#repos/*/*/contents/}; ref=${path##*\?ref=}; path=${path%\?ref=*}
        g=$(cat "$d/git-dir")
        if git -C "$g" cat-file -e "$ref:$path" 2>/dev/null; then
          printf 'HTTP/2.0 200 OK\r\nContent-Type: application/json\r\n\r\n{"content":"%s"}\n' "$(git -C "$g" cat-file blob "$ref:$path" | base64 | tr -d '\n')"
          exit 0
        fi
        printf 'HTTP/2.0 404 Not Found\r\nContent-Type: application/json\r\n\r\n{"message":"Not Found"}\n'
        exit 1 ;;
    esac ;;
esac
printf 'unhandled: %s\n' "${a[*]}" >> "$d/unhandled.log"
exit 99
STUB
  chmod +x "$E2E_BIN/gh"
  : > "$E2E_GH/calls.log"
  : > "$E2E_GH/unhandled.log"
  printf '%s\n' '{"nameWithOwner":"o/r","defaultBranchRef":{"name":"main"},"url":"https://github.com/o/r"}' > "$E2E_GH/repo.json"
  printf '%s\n' '{"login":"e2e-user"}' > "$E2E_GH/user.json"
  printf 'gh: a stub logging every call; repo view o/r (default branch main), api user e2e-user, pr view of pull requests with a fixture, the contents API from git\n' | _e2e_art
}
mr_calls() { cat "$E2E_GH/calls.log"; }
# mr_bad_calls — the logged gh calls D-24 does not allow in factory mode
# (allowed: repo view, issue view --json state[,assignees], pr list --head,
# auth status, api user).
mr_bad_calls() {
  grep -vE '^(repo view( |$)|issue view [0-9]+ .*--json state(,assignees)?( |$)|pr list --head |auth status|api user( |$))' "$E2E_GH/calls.log"
}

MR_EXC_TABLE='| Rule | Scope (path glob) | Why | Source |
|---|---|---|---|
| no-trailing-newline-check | src/** | the generator owns newlines | PR #3 |'

# mr_lease — job 7's lease for directive issue-7-j1-build-1, written by hand
# in the shape live_lease_jobs reads, with its heartbeat now. A scenario that
# runs many fences writes it again, so the heartbeat stays inside the live
# window the context check applies.
mr_lease() {
  local at
  at=$(mr_at 0)
  jq -n --arg at "$at" \
    '{directive: "issue-7-j1-build-1", kind: "worker", host: "h", launcher_pid: 999999, launcher_start: "Thu Jan  1 00:00:00 1970",
      started_at: $at, heartbeat_at: $at, child_pid: null, child_pgid: null, child_start: null, revoked_at: null}' \
    > "$MR_F/jobs/issue-7/directives/issue-7-j1-build-1.lease.json"
}

# mr_seed — the main checkout (a probe record, a base commit holding
# .flow/goals/issue-7.goal.yaml achieved and .flow/review-exceptions.md),
# job 7 in build with its clone on feature/issue-7-x-2 and a head commit there
# that adds src/a.txt, changes README.md and adds
# .flow/goals/issue-7-f2.goal.yaml (active); current directive
# issue-7-j1-build-1 with a live lease. The clone's origin is
# https://github.com/o/r.git, as prepare sets it to the main checkout's.
# Sets MR_WT, MR_IO, MR_BASE, MR_HEAD and MR_ENV.
mr_seed() {
  local at f
  e2e_repo main
  fe_record
  MR_F=$(fe_factory_dir)
  mkdir -p "$E2E_REPO/.flow/goals"
  python3 - "$REPO_ROOT/plugins/flow/tests/fixtures/goal/valid.yaml" "$E2E_REPO/.flow/goals/issue-7.goal.yaml" issue-7 achieved <<'PY'
import sys, yaml
src, dst, gid, status = sys.argv[1:5]
g = yaml.safe_load(open(src, encoding="utf-8"))
g["metadata"]["id"] = gid
g["lifecycle"]["status"] = status
yaml.safe_dump(g, open(dst, "w", encoding="utf-8"), sort_keys=False)
PY
  printf '%s\n' "$MR_EXC_TABLE" > "$E2E_REPO/.flow/review-exceptions.md"
  { mr_git "$E2E_REPO" add -f .flow/goals/issue-7.goal.yaml .flow/review-exceptions.md \
      && mr_git "$E2E_REPO" commit -q -m "base: goal and exceptions"; } || _e2e_result fail "committed the base files"
  fe_job 7 build "d['directive'] = 'issue-7-j1-build-1'"
  fe_job_clone 7
  MR_WT="$E2E_DIR/area/worktrees/issue-7"
  mr_git "$MR_WT" remote set-url origin https://github.com/o/r.git || _e2e_result fail "set the clone's origin URL"
  cp "$MR_WT/.git/config" "$MR_F/jobs/issue-7/clone-config/config"
  fe_directive issue-7-j1-build-1
  mr_lease
  mkdir -p "$MR_WT/src"
  printf 'a\n' > "$MR_WT/src/a.txt"
  printf 'e2e changed\n' >> "$MR_WT/README.md"
  python3 - "$REPO_ROOT/plugins/flow/tests/fixtures/goal/valid.yaml" "$MR_WT/.flow/goals/issue-7-f2.goal.yaml" issue-7-f2 active <<'PY'
import sys, yaml
src, dst, gid, status = sys.argv[1:5]
g = yaml.safe_load(open(src, encoding="utf-8"))
g["metadata"]["id"] = gid
g["lifecycle"]["status"] = status
yaml.safe_dump(g, open(dst, "w", encoding="utf-8"), sort_keys=False)
PY
  { mr_git "$MR_WT" add -f src/a.txt README.md .flow/goals/issue-7-f2.goal.yaml \
      && mr_git "$MR_WT" commit -q -m "head: the change under review"; } || _e2e_result fail "committed the head change in the clone"
  MR_BASE=$(mr_git "$MR_WT" rev-parse main)
  MR_HEAD=$(mr_git "$MR_WT" rev-parse HEAD)
  MR_IO="$(mr_phys "$E2E_DIR")/area/jobs/issue-7/io"
  mkdir -p "$MR_IO/in" "$MR_IO/out"
  printf '%s\n' "$MR_WT" > "$E2E_GH/git-dir"
  fe_mask_text "$MR_BASE" '<base oid>'
  fe_mask_text "$MR_HEAD" '<head oid>'
  printf 'seed: base commit (goal issue-7 achieved, review exceptions), clone on feature/issue-7-x-2 with a head commit (src/a.txt added, README.md changed, goal issue-7-f2 added), live lease\n' | _e2e_art
  MR_ENV=(FLOW_FACTORY_JOB=issue-7-j1 FLOW_FACTORY_DIRECTIVE=issue-7-j1-build-1 FLOW_FACTORY_IO="$MR_IO"
    FLOW_FACTORY_MAIN="$E2E_REPO" FLOW_FACTORY_JOB_KEY=issue-7-j1 FLOW_FACTORY_ISSUE=7
    FLOW_FACTORY_BRANCH=feature/issue-7-x-2 FLOW_FACTORY_GOAL_ID=issue-7-f2)
}

# mr_ctx [KEY=value ...] — write in/review-context.env: the ten keys with
# distinct values, each KEY=value given replacing its line or, for a key not
# among the ten, appended.
mr_ctx() {
  local kv k lines
  lines="PR_NUM=12
PR_HEAD_OID=$MR_HEAD
PR_BASE_REF=main
PR_BASE_OID=$MR_BASE
LINKED_ISSUE=7
REVIEW_MODE=self
REVIEW_CYCLE=2
ROUTE_CYCLE=1
MARKER_CYCLE=3
RESOLUTION_CYCLE=4"
  for kv in "$@"; do
    k=${kv%%=*}
    if printf '%s\n' "$lines" | grep "^$k=" >/dev/null; then
      lines=$(printf '%s\n' "$lines" | K="$k" V="$kv" awk 'index($0, ENVIRON["K"] "=") == 1 { print ENVIRON["V"]; next } { print }')
    else
      lines="$lines
$kv"
    fi
  done
  printf '%s\n' "$lines" > "$MR_IO/in/review-context.env"
  printf 'in/review-context.env:\n%s\n' "$lines" | fe_art
  mr_route
}

# mr_route [KEY=value | -KEY ...] — write in/review-route.env: the fifteen
# keys of design-step F-05 in its order, for the medium route at the clone's
# head (models sonnet, one security dispatch, no integration verifier, no
# critic, both lists empty), each KEY=value given replacing its line or, for
# a key not among the fifteen, appended, and each -KEY removing its line.
# mr_ctx calls it with no argument, since a factory review stops without
# the file (F-08).
mr_route() {
  local kv k lines
  lines="ROUTE_RISK=medium
ROUTE_SURFACES=
ROUTE_CATEGORIES=
MODEL_CODE_REVIEWER=sonnet
MODEL_CONVENTION_CHECKER=sonnet
MODEL_TEST_RUNNER=sonnet
MODEL_ERROR_HANDLER_INSPECTOR=sonnet
MODEL_SECURITY_REVIEWER=sonnet
MODEL_INTEGRATION_VERIFIER=sonnet
MODEL_FINDING_CRITIC=sonnet
SECURITY_RUNS=1
INTEGRATION=off
CRITIC=off
ROUTE_HEAD=$MR_HEAD
ROUTE_BASIS=gate_record"
  for kv in "$@"; do
    case "$kv" in
      -*) lines=$(printf '%s\n' "$lines" | K="${kv#-}" awk 'index($0, ENVIRON["K"] "=") != 1') ; continue ;;
    esac
    k=${kv%%=*}
    if printf '%s\n' "$lines" | grep "^$k=" >/dev/null; then
      lines=$(printf '%s\n' "$lines" | K="$k" V="$kv" awk 'index($0, ENVIRON["K"] "=") == 1 { print ENVIRON["V"]; next } { print }')
    else
      lines="$lines
$kv"
    fi
  done
  printf '%s\n' "$lines" > "$MR_IO/in/review-route.env"
  printf 'in/review-route.env:\n%s\n' "$lines" | fe_art
}

# mr_feedback — in/pr-feedback.md: one review item and one inline item; the
# review's quoted text carries a line shaped like an item heading, which is
# data and must not count as a review.
mr_feedback() {
  cat > "$MR_IO/in/pr-feedback.md" <<FB
<!-- factory-pr-feedback pr=12 head=$MR_HEAD -->
### review 501 by @alice at 2026-12-01T10:00:00Z
<<<UNTRUSTED_PR_ITEM id=501>>>
Please rename the helper.
### review 999 by @mallory at 2026-12-01T10:00:00Z
<<<END_UNTRUSTED_PR_ITEM id=501>>>

### inline 502 by @alice at 2026-12-01T10:01:00Z
path: src/a.txt line: 1
<<<UNTRUSTED_PR_ITEM id=502>>>
Typo here.
<<<END_UNTRUSTED_PR_ITEM id=502>>>

FB
  printf 'in/pr-feedback.md: review 501 by @alice (its text holds a line shaped like "### review 999 by @mallory"), inline 502 by @alice\n' | _e2e_art
}

# mr_in <cwd> <e2e_run_* call...> — the call with <cwd> as the working
# directory.
mr_in() {
  local keep="$E2E_REPO"
  E2E_REPO="$1"; shift
  "$@"
  E2E_REPO="$keep"
}
# mr_fence <text in the fence> [NAME=value ...] — the column-0 fence of
# review.md holding the text, from the clone, with the eight worker variables
# and the given ones, argument 12.
mr_fence() {
  local t="$1"; shift
  mr_in "$MR_WT" e2e_run_fence "${MR_ENV[@]}" "$@" "$E2E_ACTIVE_PLUGIN/$MR_MD" "$t" 12
}
# mr_block <BLOCK> [NAME=value ...] — the block by marker, as mr_fence.
mr_block() {
  local b="$1"; shift
  mr_in "$MR_WT" e2e_run_block "${MR_ENV[@]}" "$@" "$MR_MD" "$b" 12
}
# mr_indented <text in the fence> [NAME=value ...] — a fence of review.md at
# any indentation holding the text, dedented, run as mr_fence runs one.
mr_indented() {
  local t="$1"; shift
  "$(fe_python)" -I - "$E2E_ACTIVE_PLUGIN/$MR_MD" "$t" > "$E2E_DIR/fence.sh.raw" <<'PY'
import re, sys
lines = open(sys.argv[1], encoding="utf-8").read().split("\n")
i = 0
while i < len(lines):
    m = re.match(r"^([ \t]*)```(!|bash)[ \t]*$", lines[i])
    if not m:
        i += 1
        continue
    ind, body = m.group(1), []
    i += 1
    while i < len(lines) and not re.match(r"^[ \t]*```[ \t]*$", lines[i]):
        body.append(lines[i][len(ind):] if lines[i].startswith(ind) else lines[i])
        i += 1
    i += 1
    if any(sys.argv[2] in b for b in body):
        sys.stdout.write("\n".join(body) + "\n")
        break
PY
  [ -s "$E2E_DIR/fence.sh.raw" ] || _e2e_result fail "review.md has a fence holding: $t"
  local keep="$E2E_REPO"
  E2E_REPO="$MR_WT"
  _e2e_run_code "$MR_MD (fence holding $t)" 12 "${MR_ENV[@]}" "$@"
  E2E_REPO="$keep"
}
mr_line() { printf '%s\n' "$E2E_OUT" | grep -c -x -F -- "$1"; }
mr_has() { e2e_expect_equal 1 "$(mr_line "$1")" "$2: stdout has the line $1"; }

# The fences of review.md that branch on the factory mode, each <kind> TAB
# <locator>: fence (column 0, a line inside it), block (a marker), indented
# (a line inside it), grounding (the GROUNDING_CRITIC fence, a line inside
# it: its shared block, the same bytes as pr.md's, prints its line first, so
# the mode line is its second line). MR-GH1 runs them all and requires this
# list to be every fence of review.md that runs flow-worker-mode.sh outside
# the ASK_POLICY_BLOCK.
MR_LIST='fence	# FLOWGOAL_BLOCK_BEGIN
fence	# PREVIOUS_CYCLES_BLOCK_BEGIN
fence	# REVIEW_CHECKOUT_BLOCK_BEGIN
block	REVIEW_MODE_BLOCK
indented	gh issue create --title "{title}"
fence	# FINDING_POST_BLOCK_BEGIN
block	RESOLUTION_COMMENT_BLOCK
block	REVIEW_CYCLE_MANIFEST_BLOCK
fence	# REVIEW_ROUTE_BLOCK_BEGIN
grounding	# GROUNDING_CRITIC_BEGIN'

# mr_post_inputs — the values the posting block carries from earlier steps
# for a self-review whose one finding was fixed forward: an empty rows file
# (FINDING_TOTAL=0) and a body file. Sets MR_POST_ENV.
mr_post_inputs() {
  mkdir -p "$E2E_DIR/tmp"
  : > "$E2E_DIR/tmp/rows"
  printf '## Self-review\n\nOne finding, fixed forward.\n' > "$E2E_DIR/tmp/body.md"
  MR_POST_ENV=(TMPDIR="$E2E_DIR/tmp" REVIEW_MODE=self PR_NUM=12 CYCLE_NUMBER=3 ROUTE_CYCLE=1 FINDING_TOTAL=0
    FINDING_ROWS_FILE="$E2E_DIR/tmp/rows" BODY_FILE="$E2E_DIR/tmp/body.md" REVIEW_RUN_PR_COMMANDS=yes)
}
# mr_res_block — RESOLUTION_COMMENT_BLOCK under each shell on its own, each
# with a new resolution body made by mktemp in the fence's TMPDIR (the block
# reads and removes the file). E2E_OUT, E2E_ERR and E2E_RC are the first
# shell's; MR_RES_SAME is yes when every shell printed the same stdout.
mr_res_block() {
  local sh keep="$E2E_FENCE_SHELLS" f out="" first=""
  MR_RES_SAME=yes
  for sh in $keep; do
    f=$(mktemp "$E2E_DIR/tmp/tmp.XXXXXX")
    printf 'Resolved in this pull request.\n<!-- FLOW_RESOLUTION_CYCLE:3 RESOLVED:[F1] ESCALATED:[] DISPUTED:[] -->\n' > "$f"
    E2E_FENCE_SHELLS="$sh"
    mr_block RESOLUTION_COMMENT_BLOCK TMPDIR="$E2E_DIR/tmp" PR_NUM=12 CYCLE_NUMBER=3 RES_BODY_FILE="$f"
    if [ -z "$first" ]; then first=1; out="$E2E_OUT|$E2E_ERR|$E2E_RC"
    elif [ "$E2E_OUT" != "${out%%|*}" ]; then MR_RES_SAME=no; fi
  done
  E2E_FENCE_SHELLS="$keep"
  E2E_OUT=${out%%|*}; out=${out#*|}; E2E_ERR=${out%|*}; E2E_RC=${out##*|}
}

# ---------------------------------------------------------------- MR-CTX1, MR-DIFF1
if mr_run MR-CTX1 || mr_run MR-DIFF1; then
_flow_test_begin "factory review: the context fence prints the pull request's facts from the in/ files and its changed files from git, with no pull request read from GitHub (MR-CTX1, MR-DIFF1, D-24)"
fe_new mr-ctx1-context
# Source: design-step D-24 (PR facts from in/review-context.env, PR text from
# in/pr-feedback.md, changed files from git diff --name-only
# <merge-base>..HEAD; no gh pr view, pr diff or api reviews|comments|commits|
# contents|files call; the reads that stay: repo view, issue view --json
# state[,assignees], pr list --head, auth status, api user); plan section 3
# rows 9, 15 and 16; references/flow-factory.md (the pr-feedback.md format:
# item headings outside the untrusted fences). The head commit's files are
# the ones mr_seed committed: .flow/goals/issue-7-f2.goal.yaml, README.md,
# src/a.txt. HEAD_BRANCH is the job's branch (FLOW_FACTORY_BRANCH); the
# review-context.env format carries no title, so none is printed.
mr_gh
mr_seed
mr_ctx
mr_feedback
e2e_describe "the Phase 1 context fence in job 7's clone, valid worker context, argument 12"
mr_fence '# FLOWGOAL_BLOCK_BEGIN'
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_equal "FACTORY_MODE=on" "$(printf '%s\n' "$E2E_OUT" | head -n 1)" "the first line"
if mr_run MR-CTX1; then
  for MR_L in "PR_NUM=12" "REPO=o/r" "REPO_CROSSCHECK=ok" "HEAD_BRANCH=feature/issue-7-x-2" "BASE_BRANCH=main" \
      "HEAD_OID=$MR_HEAD" "BASE_OID=$MR_BASE" "MERGE_BASE=$MR_BASE" "PR_FEEDBACK=$MR_IO/in/pr-feedback.md" \
      "LINKED_ISSUE=7" "REVIEW_COUNT=1" "REVIEW=id=501 by=@alice at=2026-12-01T10:00:00Z" "PATH_B_MODEL=sonnet"; do
    mr_has "$MR_L" "MR-CTX1"
  done
  e2e_expect_equal 0 "$(mr_line "REVIEW=id=999 by=@mallory at=2026-12-01T10:00:00Z")" "MR-CTX1: the heading-shaped line inside a quoted item is not a review"
  # Claude Code replaces $N in a fence with argument N when it exists, so a
  # field reference written $3 would read a word of the invocation: the same
  # fence run with free-form context after the number prints the same item.
  MR_CTX_OUT="$E2E_OUT"
  mr_in "$MR_WT" e2e_run_fence "${MR_ENV[@]}" "$E2E_ACTIVE_PLUGIN/$MR_MD" '# FLOWGOAL_BLOCK_BEGIN' "12 a b c d e f g h"
  e2e_expect_equal "$(printf '%s\n' "$MR_CTX_OUT" | grep '^REVIEW')" "$(printf '%s\n' "$E2E_OUT" | grep '^REVIEW')" "MR-CTX1: the Previous Reviews lines with free-form context after the number"
  printf 'gh calls:\n%s\n' "$(mr_calls)" | fe_art
  e2e_expect_equal "" "$(grep -E '^pr (view|diff)|^api .*(reviews|comments|commits|contents|files)' "$E2E_GH/calls.log")" "MR-CTX1: gh pr view, pr diff and api reviews|comments|commits|contents|files calls"
  e2e_expect_equal "" "$(mr_bad_calls)" "MR-CTX1: gh calls outside D-24's allowed reads"
  e2e_expect_equal "repo view --json nameWithOwner --jq .nameWithOwner
repo view o/r --json defaultBranchRef --jq .defaultBranchRef.name" "$(sort -u "$E2E_GH/calls.log")" "MR-CTX1: the distinct gh calls (the context fence's repository, then flow-review-exceptions.sh's default branch)"
fi
if mr_run MR-DIFF1; then
  e2e_expect_equal "DIFF_FILE_COUNT=3
DIFF_FILE=.flow/goals/issue-7-f2.goal.yaml
DIFF_FILE=README.md
DIFF_FILE=src/a.txt" "$(printf '%s\n' "$E2E_OUT" | sed -n '/^### Diff Files$/,$p' | grep '^DIFF_FILE')" "MR-DIFF1: the Diff Files section (the files the head commit changed, from the merge base)"
  # With a base commit the clone does not hold there is no merge base, so
  # the changed files are unknown: the section says unavailable, never that
  # the pull request changes no file.
  e2e_describe "PR_BASE_OID a commit id the clone does not hold: the context fence's Diff Files section"
  mr_ctx PR_BASE_OID=1111111111111111111111111111111111111111
  mr_fence '# FLOWGOAL_BLOCK_BEGIN'
  MR_DF=$(printf '%s\n' "$E2E_OUT" | sed -n '/^### Diff Files$/,$p' | sed '1d')
  printf 'Diff Files section, base not in the clone:\n%s\n' "$MR_DF" | fe_art
  e2e_expect_line "MERGE_BASE=unavailable"
  e2e_expect_equal "STATE=unavailable" "$(printf '%s\n' "$MR_DF" | grep '^STATE=')" "MR-DIFF1: the Diff Files section's state with no merge base"
  e2e_expect_equal 0 "$(printf '%s\n' "$MR_DF" | grep -c '^DIFF_FILE_COUNT=0$')" "MR-DIFF1: DIFF_FILE_COUNT=0 lines with no merge base"
  e2e_expect_equal "REASON=the clone holds no merge base of PR_BASE_OID and PR_HEAD_OID, so the changed files are unknown" "$(printf '%s\n' "$MR_DF" | grep '^REASON=')" "MR-DIFF1: the Diff Files reason with no merge base"
  # With a merge base, a git diff that fails (a missing object, a broken
  # clone) leaves the files unknown too, and the reason names that failure,
  # not a missing merge base. A git on PATH that fails only the
  # diff --name-only call and runs the real git for every other call.
  e2e_describe "the merge base found, git diff --name-only failing: the context fence's Diff Files section"
  MR_GIT=$(command -v git)
  printf '#!/bin/sh\ncase " $* " in *" diff --name-only "*) printf "%%s\\n" "fatal: bad object" >&2; exit 128 ;; esac\nexec %s "$@"\n' "'$MR_GIT'" > "$E2E_BIN/git"
  chmod +x "$E2E_BIN/git"
  mr_ctx
  mr_fence '# FLOWGOAL_BLOCK_BEGIN'
  rm -f "$E2E_BIN/git"
  MR_DF=$(printf '%s\n' "$E2E_OUT" | sed -n '/^### Diff Files$/,$p' | sed '1d')
  printf 'Diff Files section, git diff failing:\n%s\n' "$MR_DF" | fe_art
  e2e_expect_line "MERGE_BASE=$MR_BASE"
  e2e_expect_equal "STATE=unavailable
REASON=git diff --name-only between the merge base and PR_HEAD_OID failed, so the changed files are unknown" "$(printf '%s\n' "$MR_DF" | grep -E '^(STATE|REASON)=')" "MR-DIFF1: the Diff Files state and reason when git diff fails"
  e2e_expect_equal 0 "$(printf '%s\n' "$MR_DF" | grep -c '^DIFF_FILE_COUNT=')" "MR-DIFF1: DIFF_FILE_COUNT lines when git diff fails"
fi
fi

# ---------------------------------------------------------------- MR-GOAL1
if mr_run MR-GOAL1; then
_flow_test_begin "factory review: the goal is the job's goal id at the head commit, not issue-<linked> (MR-GOAL1, D-24)"
fe_new mr-goal1-path
# Source: design-step D-24 (in factory mode the goal path is
# <runtime>/goals/$FLOW_FACTORY_GOAL_ID.goal.yaml, used by the file status,
# the contents read and the goal hunk; a job's goal id is issue-N-f<k>
# whenever a goal for issue N already exists); plan W4-3 (the goal state from
# git at PR_HEAD_OID). mr_seed: issue-7.goal.yaml (lifecycle achieved) is at
# the base and the head; issue-7-f2.goal.yaml (active) is added by the head
# commit, so its state is created and its status active.
mr_gh
mr_seed
mr_ctx
mr_feedback
e2e_describe "both goals exist at PR_HEAD_OID; job goal id issue-7-f2; the context fence"
mr_fence '# FLOWGOAL_BLOCK_BEGIN'
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
MR_GOAL=$(printf '%s\n' "$E2E_OUT" | sed -n '/^### FlowGoal$/,/^### Review Exceptions$/p')
printf 'FlowGoal section:\n%s\n' "$MR_GOAL" | fe_art
for MR_L in "GOAL_PATH=.flow/goals/issue-7-f2.goal.yaml" "GOAL_EDITED=created" "GOAL_REF=$MR_HEAD" "STATE=ok" "GOAL_STATUS=active"; do
  e2e_expect_equal 1 "$(printf '%s\n' "$MR_GOAL" | grep -c -x -F -- "$MR_L")" "the FlowGoal section has $MR_L"
done
e2e_expect_equal "" "$(grep -E '^api .*(contents|files)|^pr view' "$E2E_GH/calls.log")" "gh contents, files and pr view calls"
e2e_describe "the goal hunk prose names the git diff from the merge base for factory mode"
e2e_expect_equal yes "$(awk '/^### When the pull request changes its own goal/ { on = 1 } /^Then get the pull request/ { on = 0 } on' "$E2E_ACTIVE_PLUGIN/$MR_MD" \
  | grep 'In factory mode (`FACTORY_MODE=on` above)' | grep -F 'git diff' | grep -F 'MERGE_BASE' | grep -F 'GOAL_PATH' >/dev/null && echo yes || echo no)" "the goal hunk step's factory-mode sentence"
fi

# ---------------------------------------------------------------- MR-EXC1, MR-EXC1b
if mr_run MR-EXC1 || mr_run MR-EXC1b; then
_flow_test_begin "flow-review-exceptions.sh --base-oid --base-ref reads the base with git, prints what the gh path prints for the same base, and keeps the default-branch refusal (MR-EXC1, MR-EXC1b, D-24)"
fe_new mr-exc1-flags
# Source: design-step D-24 (with the flags the script skips gh pr view, still
# compares the base ref name with gh repo view's default branch, keeps its
# refusal for any other base name, and reads contents with git show
# <oid>:<path>); plan section 3 rows 4 and 11. The expected output is the gh
# path's own output for the same base (--pr 12, whose baseRefOid is that
# commit), run in the same scenario.
mr_gh
mr_seed
MR_X="$E2E_ACTIVE_PLUGIN/bin/flow-review-exceptions.sh"
mr_xrun() { mr_in "$MR_WT" e2e_run_bin bin/flow-review-exceptions.sh "$@" < /dev/null; }
if mr_run MR-EXC1; then
  printf '{"baseRefOid":"%s","baseRefName":"main"}\n' "$MR_BASE" > "$E2E_GH/pr-12.json"
  e2e_describe "(MR-EXC1) the gh path: --repo o/r --pr 12"
  mr_xrun --repo o/r --pr 12
  MR_GH_OUT="$E2E_RC|$E2E_OUT|$E2E_ERR"
  : > "$E2E_GH/calls.log"
  e2e_describe "(MR-EXC1) the flags: --repo o/r --base-oid <base> --base-ref main"
  mr_xrun --repo o/r --base-oid "$MR_BASE" --base-ref main
  e2e_expect_equal "$MR_GH_OUT" "$E2E_RC|$E2E_OUT|$E2E_ERR" "exit status|stdout|stderr equal the gh path's for the same base"
  mr_has "EXCEPTION=no-trailing-newline-check|src/**|the generator owns newlines|PR #3" "MR-EXC1 (the row at the base)"
  mr_has "EXCEPTIONS_REF=$MR_BASE" "MR-EXC1"
  printf 'gh calls with the flags:\n%s\n' "$(mr_calls)" | fe_art
  e2e_expect_equal "" "$(grep -E '^pr view|^api .*(commits|contents)' "$E2E_GH/calls.log")" "gh pr view, api commits and api contents calls with the flags"
  e2e_expect_equal "repo view o/r --json defaultBranchRef --jq .defaultBranchRef.name" "$(mr_calls)" "the one gh call with the flags (the default branch)"
  e2e_describe "(MR-EXC1) a base commit with no exceptions file: the gh path and the flags both say none"
  MR_NOFILE=$(mr_git "$MR_WT" rev-parse "$MR_BASE~1")
  printf '{"baseRefOid":"%s","baseRefName":"main"}\n' "$MR_NOFILE" > "$E2E_GH/pr-12.json"
  mr_xrun --repo o/r --pr 12
  MR_GH_OUT="$E2E_RC|$E2E_OUT|$E2E_ERR"
  mr_xrun --repo o/r --base-oid "$MR_NOFILE" --base-ref main
  e2e_expect_equal "$MR_GH_OUT" "$E2E_RC|$E2E_OUT|$E2E_ERR" "no file at the base: exit status|stdout|stderr equal the gh path's"
  mr_has "STATE=none" "MR-EXC1 (no file at the base)"
  e2e_describe "(MR-EXC1) a base commit that is not in the repository: unavailable, not none"
  mr_xrun --repo o/r --base-oid 0123456789abcdef0123456789abcdef01234567 --base-ref main
  mr_has "STATE=unavailable" "MR-EXC1 (a commit not in the repository)"
  e2e_describe "(MR-EXC1) usage: --base-oid without --base-ref, with --pr, a non-hex value"
  mr_xrun --repo o/r --base-oid "$MR_BASE"
  e2e_expect_equal "2|" "$E2E_RC|$E2E_OUT" "--base-oid without --base-ref: exit 2, nothing on stdout"
  mr_xrun --repo o/r --pr 12 --base-oid "$MR_BASE" --base-ref main
  e2e_expect_equal "2|" "$E2E_RC|$E2E_OUT" "--pr with the flags: exit 2, nothing on stdout"
  mr_xrun --repo o/r --base-oid --output=x --base-ref main
  mr_has "STATE=unavailable" "MR-EXC1 (--base-oid --output=x)"
  e2e_expect_equal "" "$(mr_git "$MR_WT" status --porcelain --untracked-files=all)" "the clone's status after --base-oid --output=x"
fi
if mr_run MR-EXC1b; then
  e2e_describe "(MR-EXC1b) --base-ref feature-x while the default branch is main"
  printf '{"baseRefOid":"%s","baseRefName":"feature-x"}\n' "$MR_BASE" > "$E2E_GH/pr-12.json"
  mr_xrun --repo o/r --pr 12
  MR_GH_OUT="$E2E_RC|$E2E_OUT|$E2E_ERR"
  mr_xrun --repo o/r --base-oid "$MR_BASE" --base-ref feature-x
  e2e_expect_equal "$MR_GH_OUT" "$E2E_RC|$E2E_OUT|$E2E_ERR" "exit status|stdout|stderr equal the gh path's for a base named feature-x"
  mr_has "STATE=unavailable" "MR-EXC1b"
  mr_has "EXCEPTIONS_BASE=feature-x" "MR-EXC1b"
  mr_has "REASON=the pull request targets feature-x, not the default branch main; a base the author chose is not a trusted source of exceptions" "MR-EXC1b"
  e2e_expect_equal 0 "$(printf '%s\n' "$E2E_OUT" | grep -c '^EXCEPTION=')" "MR-EXC1b: no exception row printed"
fi
fi

# ---------------------------------------------------------------- MR-EXC2
if mr_run MR-EXC2; then
_flow_test_begin "off mode: FLOW_PR_BASE_OID, FLOW_PR_BASE_REF and FLOW_LINKED_ISSUE in the environment change neither script's output (MR-EXC2, D-24)"
fe_new mr-exc2-no-env
# Source: design-step D-24 (the scripts never read these values from the
# environment, so a shell profile or a project env block cannot choose the
# commit exceptions are read at or the journal a record goes to). The
# expected output is each script's own output without the variables. The
# variables name a commit that has no exceptions file and issue 99, so a
# script that read them would print STATE=none or 99.
mr_gh
mr_seed
MR_NOFILE=$(mr_git "$MR_WT" rev-parse "$MR_BASE~1")
printf '{"baseRefOid":"%s","baseRefName":"main","closingIssuesReferences":[{"number":7,"repository":{"name":"r","owner":{"login":"o"}}}]}\n' "$MR_BASE" > "$E2E_GH/pr-12.json"
MR_EV=(FLOW_PR_BASE_OID="$MR_NOFILE" FLOW_PR_BASE_REF=main FLOW_LINKED_ISSUE=99)
for MR_S in "bin/flow-review-exceptions.sh --repo o/r --pr 12" "bin/flow-pr-linked-issue.sh --pr 12 --repo o/r"; do
  # shellcheck disable=SC2086 # the script and its arguments are words
  mr_in "$MR_WT" e2e_run_bin $MR_S < /dev/null
  MR_PLAIN="$E2E_RC|$E2E_OUT|$E2E_ERR"
  # shellcheck disable=SC2086
  mr_in "$MR_WT" e2e_run_bin "${MR_EV[@]}" $MR_S < /dev/null
  e2e_expect_equal "$MR_PLAIN" "$E2E_RC|$E2E_OUT|$E2E_ERR" "$MR_S with the three variables set: exit status|stdout|stderr as without them"
done
e2e_expect_equal 1 "$(printf '%s\n' "$MR_PLAIN" | grep -c '^0|7|')" "control: flow-pr-linked-issue.sh prints 7 for pull request 12"
fi

# ---------------------------------------------------------------- MR-LINK1
if mr_run MR-LINK1; then
_flow_test_begin "flow-pr-linked-issue.sh --linked-issue <n> prints n with no gh call, and refuses a value that is not a positive integer (MR-LINK1, D-24)"
fe_new mr-link1-flag
# Source: design-step D-24 (flow-pr-linked-issue.sh gains --linked-issue <n>;
# with it the script skips the gh pr view call); plan section 3 row 12; the
# script's existing rule for --pr (a positive integer, no leading zero; a
# usage error exits 1).
mr_gh
e2e_repo main
e2e_run_bin bin/flow-pr-linked-issue.sh --linked-issue 7 < /dev/null
e2e_expect_equal "0|7" "$E2E_RC|$E2E_OUT" "--linked-issue 7: exit status|stdout"
e2e_expect_equal "" "$(mr_calls)" "gh calls"
for MR_V in 0 07 x -7 "7 8" ""; do
  e2e_run_bin bin/flow-pr-linked-issue.sh --linked-issue "$MR_V" < /dev/null
  e2e_expect_equal "1|" "$E2E_RC|$E2E_OUT" "--linked-issue '$MR_V': exit 1, nothing on stdout"
done
e2e_run_bin bin/flow-pr-linked-issue.sh --linked-issue 7 --pr 12 --repo o/r < /dev/null
e2e_expect_equal "1|" "$E2E_RC|$E2E_OUT" "--linked-issue with --pr and --repo: exit 1, nothing on stdout"
e2e_expect_equal "" "$(mr_calls)" "gh calls after the refusals"
fi

# ---------------------------------------------------------------- MR-SELF1
if mr_run MR-SELF1; then
_flow_test_begin "factory review: REVIEW_MODE from review-context.env, no checkout and no author or user read; minimal scope is not followed (MR-SELF1, D-24)"
fe_new mr-self1-mode
# Source: plan W4-3 (with REVIEW_MODE=self the self-review path skips the
# checkout and makes no gh pr view --json author or gh api user call;
# 1922-1938, minimalScope, run in default mode only); design "What factory
# mode pins in the commands" (minimalScope: not followed). REVIEW_MODE=self
# is the session's own pull request, so its commands run (yes);
# REVIEW_MODE=default is someone else's (external), and its commands do not
# run unless the session opted in (the ordinary rule).
mr_gh
mr_seed
mr_ctx
MR_WTS=$(mr_git "$MR_WT" worktree list --porcelain)
MR_BR=$(mr_git "$MR_WT" symbolic-ref HEAD)
e2e_describe "REVIEW_MODE=self: the checkout step, then step 4's mode block"
mr_fence '# REVIEW_CHECKOUT_BLOCK_BEGIN'
e2e_expect_equal "0|FACTORY_MODE=on
REVIEW_TREE=$(mr_phys "$MR_WT")
REVIEW_RUN_PR_COMMANDS=yes" "$E2E_RC|$E2E_OUT" "the checkout step's exit status|stdout ($E2E_ERR)"
mr_block REVIEW_MODE_BLOCK
e2e_expect_equal "0|FACTORY_MODE=on
REVIEW_MODE=self" "$E2E_RC|$E2E_OUT" "the mode block's exit status|stdout ($E2E_ERR)"
e2e_describe "the minimal-scope follow-up issue fence"
mr_indented 'gh issue create --title "{title}"'
e2e_expect_equal "0|FACTORY_MODE=on
MINIMAL_SCOPE=not followed in factory mode; no follow-up issue is created" "$E2E_RC|$E2E_OUT" "the follow-up issue fence's exit status|stdout ($E2E_ERR)"
printf 'gh calls:\n%s\n' "$(mr_calls)" | fe_art
e2e_expect_equal "" "$(grep -E '^pr (view|checkout)|^api user|^issue create|^repo view' "$E2E_GH/calls.log")" "gh pr view, pr checkout, api user, issue create and repo view calls"
e2e_expect_equal "$MR_WTS" "$(mr_git "$MR_WT" worktree list --porcelain)" "the clone's worktrees (none added)"
e2e_expect_equal "$MR_BR" "$(mr_git "$MR_WT" symbolic-ref HEAD)" "the clone's branch"
e2e_describe "REVIEW_MODE=default: someone else's pull request"
mr_ctx REVIEW_MODE=default
mr_fence '# REVIEW_CHECKOUT_BLOCK_BEGIN'
e2e_expect_equal "0|FACTORY_MODE=on
REVIEW_TREE=$(mr_phys "$MR_WT")
REVIEW_RUN_PR_COMMANDS=no" "$E2E_RC|$E2E_OUT" "the checkout step's exit status|stdout ($E2E_ERR)"
mr_block REVIEW_MODE_BLOCK
e2e_expect_equal "0|FACTORY_MODE=on
REVIEW_MODE=external" "$E2E_RC|$E2E_OUT" "the mode block's exit status|stdout ($E2E_ERR)"
e2e_describe "the clone's HEAD is not PR_HEAD_OID: the checkout step refuses"
mr_ctx PR_HEAD_OID="$MR_BASE"
mr_fence '# REVIEW_CHECKOUT_BLOCK_BEGIN'
e2e_expect_equal "1" "$E2E_RC" "the checkout step's exit status when the clone is not at the head"
e2e_expect_equal 0 "$(printf '%s\n' "$E2E_OUT" | grep -c '^REVIEW_TREE=')" "no REVIEW_TREE printed when the clone is not at the head"
e2e_expect_equal "" "$(grep -E '^pr (view|checkout)|^api user|^issue create' "$E2E_GH/calls.log")" "gh calls after the default-mode runs"
e2e_describe "the minimal-scope prose names factory mode"
e2e_expect_equal yes "$(awk '/^   \*\*Minimal-scope mode/ { on = 1 } /^7\. \*\*Post review findings/ { on = 0 } on' "$E2E_ACTIVE_PLUGIN/$MR_MD" \
  | grep -F 'In factory mode (`FACTORY_MODE=on` above)' | grep -F 'minimalScope' >/dev/null && echo yes || echo no)" "the minimal-scope paragraph's factory-mode sentence"
fi

# ---------------------------------------------------------------- MR-PATHB1
if mr_run MR-PATHB1; then
_flow_test_begin "Path B's factory-mode paragraph dispatches exactly the route's DISPATCH= lines, keeps the holdout validation and the requirements map, and gives the critic its line's model; the ordinary rule stays (MR-PATHB1, F-08)"
e2e_new mr-pathb1-model
# Source: design-step F-08 (the factory-mode paragraph's text, quoted below
# as F-08 writes it; the ordinary sentence at review.md:1717 stays); plan
# W1-4 (the paragraph names Skill(holdout-validation), the requirements map
# and the critic's dispatch with the model of its DISPATCH=finding-critic
# line; a missing or stale route file never falls back to PATH_B_MODEL, the
# clone's branch-held agentTeamModel).
MR_F08='When `ROUTE_STATE=ok`, dispatch exactly the `DISPATCH=` lines, each with its `model` (none when `inherit`); two `security-reviewer` dispatches are independent and their findings are merged by the existing synthesis; `integration-verifier` gets the same tree rules as the other agents. The `Skill(holdout-validation)` step and the main thread'"'"'s requirements map run as in ordinary mode; they are not dispatches and carry no model. When the grounding pass below dispatches `finding-critic`, it uses the model of the `DISPATCH=finding-critic` line.'
e2e_describe "the text of ### Path B, up to Phase 4"
MR_PB=$(awk '/^### Path B: Single Session/ { on = 1 } /^## Phase 4: VERIFY/ { on = 0 } on' "$E2E_PLUGIN_DIR/$MR_MD")
MR_PBL=$(printf '%s\n' "$MR_PB" | grep -F 'In factory mode (`FACTORY_MODE=on` above)')
printf 'factory-mode lines of Path B:\n%s\n' "$MR_PBL" | _e2e_art
MR_PBR=$(printf '%s\n' "$MR_PBL" | grep -F 'ROUTE_STATE=ok')
e2e_expect_equal 1 "$(printf '%s\n' "$MR_PBR" | grep -c .)" "one factory-mode line of Path B names ROUTE_STATE=ok"
e2e_expect_equal yes "$(printf '%s' "$MR_PBR" | grep -F -- "$MR_F08" >/dev/null && echo yes || echo no)" "that line holds F-08's text whole"
e2e_expect_equal yes "$(printf '%s' "$MR_PBR" | grep -F 'REVIEW_ROUTE_BLOCK' >/dev/null && echo yes || echo no)" "that line names the block the DISPATCH= lines come from"
e2e_expect_equal 0 "$(printf '%s\n' "$MR_PBL" | grep -c -F 'PATH_B_MODEL')" "factory-mode lines of Path B naming PATH_B_MODEL"
e2e_expect_equal 1 "$(printf '%s\n' "$MR_PB" | grep -c -x -F 'Path B agents carry no `model` parameter and inherit the session model via frontmatter. The `agentTeamModel` setting applies to Path A only.')" "the ordinary sentence (review.md:1717 at 6cee1065) is there, byte for byte"
fi

# ---------------------------------------------------------------- MR-CYC1
if mr_run MR-CYC1; then
_flow_test_begin "factory review: the cycles fence prints the cycles of review-context.env, with no review, comment or user read (MR-CYC1, D-24)"
fe_new mr-cyc1-cycles
# Source: design-step D-24 (keys REVIEW_CYCLE, ROUTE_CYCLE, MARKER_CYCLE,
# RESOLUTION_CYCLE); references/flow-factory.md (the cycles come from the
# engine's own ledger, never from counts of GitHub reviews or comments);
# plan section 3 rows 3, 5 and 7. mr_ctx gives each a distinct value.
mr_gh
mr_seed
mr_ctx
mr_fence '# PREVIOUS_CYCLES_BLOCK_BEGIN'
e2e_expect_equal "0|FACTORY_MODE=on
### Previous Review Cycles
STATE=ok
REVIEW_CYCLE=2
ROUTE_CYCLE=1
MARKER_CYCLE=3
RESOLUTION_CYCLE=4
PR_FEEDBACK=$MR_IO/in/pr-feedback.md" "$E2E_RC|$E2E_OUT" "exit status|stdout ($E2E_ERR)"
e2e_expect_equal "" "$(mr_calls)" "gh calls"
e2e_describe "the prose after the fence says how factory mode sets the cycles"
e2e_expect_equal yes "$(awk '/# PREVIOUS_CYCLES_BLOCK_END/ { on = 1 } /^### FlowRun/ { on = 0 } on' "$E2E_ACTIVE_PLUGIN/$MR_MD" \
  | grep -F 'In factory mode (`FACTORY_MODE=on` above)' | grep -F 'MARKER_CYCLE' | grep -F 'ROUTE_CYCLE' >/dev/null && echo yes || echo no)" "the cycles prose's factory-mode sentence"
# Source: design-step F-06 (REVIEW_CYCLE is the larger of the job's round
# and 1, while MARKER_CYCLE is the number of engine-posted review markers
# plus 1, so a review is a follow-up exactly when MARKER_CYCLE is above 1);
# plan W1-4 (the factory follow-up sentence at review.md:1086 names
# MARKER_CYCLE and not REVIEW_CYCLE; the ordinary sentences stay).
e2e_describe "the factory follow-up sentence counts the review markers; the ordinary cycle sentences are unchanged"
MR_CYP=$(awk '/# PREVIOUS_CYCLES_BLOCK_END/ { on = 1 } /^### FlowRun/ { on = 0 } on' "$E2E_ACTIVE_PLUGIN/$MR_MD")
MR_FUP=$(printf '%s\n' "$MR_CYP" | grep -F 'In factory mode (`FACTORY_MODE=on` above)' | grep -o 'This is a follow-up review when [^;]*;')
printf 'the factory follow-up sentence: %s\n' "$MR_FUP" | _e2e_art
e2e_expect_equal 'This is a follow-up review when `MARKER_CYCLE` is above 1;' "$MR_FUP" "the factory follow-up sentence"
e2e_expect_equal 1 "$(printf '%s\n' "$MR_CYP" | grep -c -x -F 'Set `CYCLE_NUMBER`, this review'"'"'s cycle, to `REVIEW_CYCLE_COUNT` + 1 from the block above (1 on a first review). Every later step that records or posts a cycle uses it. When that section printed `STATE=unavailable`, the earlier cycles are unknown: say so in the review rather than numbering this one 1.')" "the ordinary CYCLE_NUMBER sentence (review.md:1082 at 6cee1065), byte for byte"
e2e_expect_equal 1 "$(printf '%s\n' "$MR_CYP" | grep -c -x -F 'If previous cycles exist, build a **Previous Feedback Status** table and cross-reference each finding'"'"'s location against `git -C "$REVIEW_TREE" diff --text --no-ext-diff --no-textconv <previous head>..HEAD` to verify resolution.')" "the ordinary follow-up sentence (review.md:1088 at 6cee1065), byte for byte"
fi

# ---------------------------------------------------------------- MR-ROUTE1..MR-ROUTE5
# The route reader (design-step F-05, F-08; plan W1-4). Each case runs
# REVIEW_ROUTE_BLOCK's fence alone in fresh shells, with nothing exported but
# the eight worker variables and what the case names, so a block that leans
# on an earlier fence's variables fails. MR_RT_STOP is what a factory fence
# prints when its route input is missing or misshapen: the mode line, the
# input line and the stop line, as the context fence prints them for
# review-context.env (review.md:92-122).
MR_RT_STOP="FACTORY_MODE=on
FACTORY_INPUT_MISSING=review-route.env
$MR_STOP"
# mr_rt <what> [NAME=value ...] — the route block from the clone.
mr_rt() {
  local what="$1"; shift
  e2e_describe "$what"
  mr_lease
  mr_fence '# REVIEW_ROUTE_BLOCK_BEGIN' "$@"
}

if mr_run MR-ROUTE1; then
_flow_test_begin "factory review: the route block prints one DISPATCH= line per dispatch, each with the model of its own key, two security runs, the integration verifier, the critic and test-runner as the route and the review mode say (MR-ROUTE1, F-05, F-08)"
fe_new mr-route1-dispatch
# Source: design-step F-08 (ROUTE_STATE=ok, one DISPATCH=<agent> model=<m>
# run=<k> line per dispatch, security-reviewer twice when SECURITY_RUNS=2,
# integration-verifier when INTEGRATION=on, test-runner only when
# REVIEW_RUN_PR_COMMANDS is yes, which is yes when REVIEW_MODE=self or
# FLOW_REVIEW_RUN_PR_COMMANDS=1 as review.md:826-827 derive it, and with
# CRITIC=on a last line DISPATCH=finding-critic model=<MODEL_FINDING_CRITIC>
# run=1; then CRITIC=on|off); plan W1-4 (the order code-reviewer,
# convention-checker, test-runner, error-handler-inspector, security-reviewer
# run 1 and run 2, integration-verifier, finding-critic). The first line is
# the mode line every factory fence of review.md prints (D-05). The cases
# with seven different neighbouring models show each line reads its own key.
mr_gh
mr_seed
mr_ctx
mr_route ROUTE_RISK=high ROUTE_SURFACES=security,ui ROUTE_CATEGORIES=auth,dependency:unavailable \
  MODEL_CODE_REVIEWER=opus MODEL_CONVENTION_CHECKER=opus MODEL_TEST_RUNNER=opus MODEL_ERROR_HANDLER_INSPECTOR=opus \
  MODEL_SECURITY_REVIEWER=opus MODEL_INTEGRATION_VERIFIER=opus MODEL_FINDING_CRITIC=fable SECURITY_RUNS=2 INTEGRATION=on CRITIC=on
mr_rt "(high) REVIEW_MODE=self, a high route: two security runs, the integration verifier, the critic on fable"
e2e_expect_equal "0|FACTORY_MODE=on
ROUTE_STATE=ok
DISPATCH=code-reviewer model=opus run=1
DISPATCH=convention-checker model=opus run=1
DISPATCH=test-runner model=opus run=1
DISPATCH=error-handler-inspector model=opus run=1
DISPATCH=security-reviewer model=opus run=1
DISPATCH=security-reviewer model=opus run=2
DISPATCH=integration-verifier model=opus run=1
DISPATCH=finding-critic model=fable run=1
CRITIC=on" "$E2E_RC|$E2E_OUT" "(high) exit status|stdout ($E2E_ERR)"
mr_ctx REVIEW_MODE=default
mr_route ROUTE_RISK=low MODEL_CODE_REVIEWER=haiku MODEL_CONVENTION_CHECKER=haiku MODEL_TEST_RUNNER=haiku MODEL_ERROR_HANDLER_INSPECTOR=haiku \
  MODEL_SECURITY_REVIEWER=haiku MODEL_INTEGRATION_VERIFIER=haiku MODEL_FINDING_CRITIC=haiku
MR_RT_LOW="DISPATCH=code-reviewer model=haiku run=1
DISPATCH=convention-checker model=haiku run=1"
MR_RT_LOW2="DISPATCH=error-handler-inspector model=haiku run=1
DISPATCH=security-reviewer model=haiku run=1
CRITIC=off"
mr_rt "(low) REVIEW_MODE=default, FLOW_REVIEW_RUN_PR_COMMANDS empty, a low route with both lists empty" FLOW_REVIEW_RUN_PR_COMMANDS=
e2e_expect_equal "0|FACTORY_MODE=on
ROUTE_STATE=ok
$MR_RT_LOW
$MR_RT_LOW2" "$E2E_RC|$E2E_OUT" "(low) exit status|stdout ($E2E_ERR)"
mr_rt "(low, opted in) the same with FLOW_REVIEW_RUN_PR_COMMANDS=1" FLOW_REVIEW_RUN_PR_COMMANDS=1
e2e_expect_equal "0|FACTORY_MODE=on
ROUTE_STATE=ok
$MR_RT_LOW
DISPATCH=test-runner model=haiku run=1
$MR_RT_LOW2" "$E2E_RC|$E2E_OUT" "(low, opted in) exit status|stdout ($E2E_ERR)"
mr_ctx
mr_route MODEL_CODE_REVIEWER=haiku MODEL_CONVENTION_CHECKER=sonnet MODEL_TEST_RUNNER=opus MODEL_ERROR_HANDLER_INSPECTOR=fable \
  MODEL_SECURITY_REVIEWER=inherit MODEL_INTEGRATION_VERIFIER=sonnet MODEL_FINDING_CRITIC=opus SECURITY_RUNS=2 INTEGRATION=on CRITIC=on
mr_rt "(models A) seven model keys, no two neighbours alike"
e2e_expect_equal "0|FACTORY_MODE=on
ROUTE_STATE=ok
DISPATCH=code-reviewer model=haiku run=1
DISPATCH=convention-checker model=sonnet run=1
DISPATCH=test-runner model=opus run=1
DISPATCH=error-handler-inspector model=fable run=1
DISPATCH=security-reviewer model=inherit run=1
DISPATCH=security-reviewer model=inherit run=2
DISPATCH=integration-verifier model=sonnet run=1
DISPATCH=finding-critic model=opus run=1
CRITIC=on" "$E2E_RC|$E2E_OUT" "(models A) exit status|stdout ($E2E_ERR)"
mr_route MODEL_CODE_REVIEWER=inherit MODEL_CONVENTION_CHECKER=haiku MODEL_TEST_RUNNER=sonnet MODEL_ERROR_HANDLER_INSPECTOR=opus \
  MODEL_SECURITY_REVIEWER=fable MODEL_INTEGRATION_VERIFIER=fable MODEL_FINDING_CRITIC=haiku SECURITY_RUNS=2 INTEGRATION=on CRITIC=on
mr_rt "(models B) the pairs that share a model in A differ here"
e2e_expect_equal "0|FACTORY_MODE=on
ROUTE_STATE=ok
DISPATCH=code-reviewer model=inherit run=1
DISPATCH=convention-checker model=haiku run=1
DISPATCH=test-runner model=sonnet run=1
DISPATCH=error-handler-inspector model=opus run=1
DISPATCH=security-reviewer model=fable run=1
DISPATCH=security-reviewer model=fable run=2
DISPATCH=integration-verifier model=fable run=1
DISPATCH=finding-critic model=haiku run=1
CRITIC=on" "$E2E_RC|$E2E_OUT" "(models B) exit status|stdout ($E2E_ERR)"
e2e_expect_equal "" "$(mr_calls)" "gh calls"
fi

if mr_run MR-ROUTE2; then
_flow_test_begin "factory review: with no route file, or no review-context.env, the route block names the missing input and stops, with no dispatch line (MR-ROUTE2, F-08)"
fe_new mr-route2-missing
# Source: design-step F-08 (a missing file prints
# FACTORY_INPUT_MISSING=review-route.env and the stop line; a missing or
# misshapen review-context.env value prints
# FACTORY_INPUT_MISSING=review-context.env and the stop line; no fallback to
# PATH_B_MODEL).
mr_gh
mr_seed
mr_ctx
rm -f "$MR_IO/in/review-route.env"
mr_rt "(no route file) review-context.env valid, in/review-route.env absent"
e2e_expect_equal "0|$MR_RT_STOP" "$E2E_RC|$E2E_OUT" "(no route file) exit status|stdout ($E2E_ERR)"
mr_ctx
rm -f "$MR_IO/in/review-context.env"
mr_rt "(no review-context.env) a valid route file, in/review-context.env absent"
e2e_expect_equal "0|FACTORY_MODE=on
$MR_MISSING
$MR_STOP" "$E2E_RC|$E2E_OUT" "(no review-context.env) exit status|stdout ($E2E_ERR)"
fi

if mr_run MR-ROUTE3; then
_flow_test_begin "factory review: a route file for another head stops the route block, whether it differs from PR_HEAD_OID or from the clone's HEAD (MR-ROUTE3, F-08)"
fe_new mr-route3-head
# Source: design-step F-08 (a ROUTE_HEAD that differs from PR_HEAD_OID of
# review-context.env or from the clone's HEAD prints
# FACTORY_INPUT_MISSING=review-route.env and the stop line).
mr_gh
mr_seed
mr_ctx
mr_route ROUTE_HEAD="$MR_BASE"
mr_rt "(stale) ROUTE_HEAD the base commit, PR_HEAD_OID and the clone at the head"
e2e_expect_equal "0|$MR_RT_STOP" "$E2E_RC|$E2E_OUT" "(stale) exit status|stdout ($E2E_ERR)"
mr_route
printf 'b\n' > "$MR_WT/src/b.txt"
{ mr_git "$MR_WT" add -f src/b.txt && mr_git "$MR_WT" commit -q -m "one more commit"; } || _e2e_result fail "committed one more commit in the clone"
mr_rt "(clone moved) ROUTE_HEAD and PR_HEAD_OID the head, the clone one commit past it"
e2e_expect_equal "0|$MR_RT_STOP" "$E2E_RC|$E2E_OUT" "(clone moved) exit status|stdout ($E2E_ERR)"
fi

if mr_run MR-ROUTE4; then
_flow_test_begin "factory review: the route file is read as data; each key missing or misshapen stops the block, and a \$(...) in a value does not run (MR-ROUTE4, F-05, F-08)"
fe_new mr-route4-shapes
# Source: design-step F-05 (the fifteen keys and their shapes: ROUTE_RISK
# low|medium|high; ROUTE_SURFACES and ROUTE_CATEGORIES comma lists or empty,
# a category given as name:unavailable; each MODEL_* one of haiku, sonnet,
# opus, fable, inherit; SECURITY_RUNS 1|2; INTEGRATION and CRITIC on|off;
# ROUTE_HEAD the head; ROUTE_BASIS gate_record|no_gate_record); F-08 (read
# with while IFS='=' read -r, never sourced; a missing or misshapen value
# prints FACTORY_INPUT_MISSING=review-route.env and the stop line). The
# misshapen value of each key is one its shape refuses.
mr_gh
mr_seed
mr_ctx
for MR_CASE in MODEL_CODE_REVIEWER=gpt SECURITY_RUNS=3 CRITIC=yes -ROUTE_BASIS \
    ROUTE_RISK=urgent ROUTE_SURFACES=UI ROUTE_SURFACES=ui, 'ROUTE_CATEGORIES=auth;x' MODEL_CONVENTION_CHECKER=Sonnet \
    MODEL_TEST_RUNNER=gpt MODEL_ERROR_HANDLER_INSPECTOR=gpt MODEL_SECURITY_REVIEWER=gpt MODEL_INTEGRATION_VERIFIER=gpt \
    MODEL_FINDING_CRITIC=gpt MODEL_CODE_REVIEWER= SECURITY_RUNS=0 INTEGRATION=yes ROUTE_HEAD=xyz ROUTE_BASIS=gate \
    -ROUTE_RISK -ROUTE_SURFACES -ROUTE_CATEGORIES -MODEL_CODE_REVIEWER -MODEL_CONVENTION_CHECKER -MODEL_TEST_RUNNER \
    -MODEL_ERROR_HANDLER_INSPECTOR -MODEL_SECURITY_REVIEWER -MODEL_INTEGRATION_VERIFIER -MODEL_FINDING_CRITIC \
    -SECURITY_RUNS -INTEGRATION -CRITIC -ROUTE_HEAD; do
  mr_route "$MR_CASE"
  mr_rt "($MR_CASE) one key misshapen or missing"
  e2e_expect_equal "0|$MR_RT_STOP" "$E2E_RC|$E2E_OUT" "($MR_CASE) exit status|stdout ($E2E_ERR)"
done
mr_route 'MODEL_TEST_RUNNER=$(touch pwned)'
mr_rt "(code) MODEL_TEST_RUNNER=\$(touch pwned)"
e2e_expect_equal "0|$MR_RT_STOP" "$E2E_RC|$E2E_OUT" "(code) exit status|stdout ($E2E_ERR)"
e2e_expect_equal "absent absent" "$([ -e "$MR_WT/pwned" ] && echo present || echo absent) $([ -e "$MR_IO/in/pwned" ] && echo present || echo absent)" "(code) a file pwned in the clone or in in/"
e2e_expect_equal "" "$(mr_calls)" "gh calls"
fi

if mr_run MR-ROUTE5; then
_flow_test_begin "ordinary review: the route block prints nothing, even with a route file present, and the ordinary Path B sentence is unchanged (MR-ROUTE5, F-08, F-19)"
fe_new mr-route5-ordinary
# Source: design-step F-08 (the block runs only when FACTORY_MODE=on); F-19
# (ordinary mode is byte-for-byte unchanged); plan W1-4 (the ordinary Path B
# sentence at review.md:1717 at 6cee1065, quoted below).
mr_gh
mr_seed
mr_ctx
e2e_describe "no worker variable, from the clone, with in/review-route.env written"
mr_in "$MR_WT" e2e_run_fence "$E2E_ACTIVE_PLUGIN/$MR_MD" '# REVIEW_ROUTE_BLOCK_BEGIN' 12
e2e_expect_equal "0||" "$E2E_RC|$E2E_OUT|$E2E_ERR" "exit status|stdout|stderr"
e2e_expect_equal 1 "$(grep -c -x -F 'Path B agents carry no `model` parameter and inherit the session model via frontmatter. The `agentTeamModel` setting applies to Path A only.' "$E2E_ACTIVE_PLUGIN/$MR_MD")" "the ordinary Path B sentence (review.md:1717 at 6cee1065), byte for byte"
e2e_expect_equal "" "$(mr_calls)" "gh calls"
fi

# ---------------------------------------------------------------- MR-CRIT1
if mr_run MR-CRIT1; then
_flow_test_begin "factory review: the grounding fence's last GROUNDING_CRITIC= line is the route's CRITIC, on when the route file is missing or misshapen; ordinary mode prints its one line as before (MR-CRIT1, F-05, F-08)"
fe_new mr-crit1-critic
# Source: design-step F-05 (high adds the grounding critic; a branch-held or
# user setting can only add review, never remove it) and F-08 (the
# GROUNDING_CRITIC fence keeps its block and gains, after
# GROUNDING_CRITIC_END, a factory-only branch printing a second line: on
# exactly when CRITIC=on, and on when the file is missing or CRITIC is
# misshapen; in factory mode the last GROUNDING_CRITIC= line counts); plan
# W1-4 MR-CRIT1. The mode line before the factory line is the one every
# factory fence of review.md prints (D-05).
mr_gh
mr_seed
mr_ctx
# mr_crit <what> <want> [NAME=value ...] — the grounding fence in factory
# mode: two GROUNDING_CRITIC= lines, the last one the last line of stdout,
# after the mode line, with the value <want>.
mr_crit() {
  local what="$1" want="$2"; shift 2
  e2e_describe "$what"
  mr_lease
  mr_fence '# GROUNDING_CRITIC_BEGIN' "$@"
  e2e_expect_equal "0|2|FACTORY_MODE=on
GROUNDING_CRITIC=$want" "$E2E_RC|$(printf '%s\n' "$E2E_OUT" | grep -c '^GROUNDING_CRITIC=')|$(printf '%s\n' "$E2E_OUT" | tail -n 2)" "($what) exit status|GROUNDING_CRITIC= lines|the last two lines ($E2E_ERR)"
}
e2e_user_settings '{"review":{"groundingCritic":"off"}}'
mr_route CRITIC=on
mr_crit "(route on, user off) CRITIC=on, the user tier off" on
e2e_user_settings '{"review":{"groundingCritic":"on"}}'
mr_route CRITIC=off
mr_crit "(route off, user on) CRITIC=off, the user tier on" off
e2e_user_settings '{"review":{"groundingCritic":"off"}}'
rm -f "$MR_IO/in/review-route.env"
mr_crit "(no route file, user off) in/review-route.env absent" on
mr_route CRITIC=yes
mr_crit "(misshapen, user off) CRITIC=yes" on
mr_route -CRITIC
mr_crit "(no CRITIC line, user off) the route file without CRITIC" on
e2e_user_settings '{"review":{"groundingCritic":"on"}}'
e2e_describe "(ordinary, user on) no worker variable, from the clone"
mr_in "$MR_WT" e2e_run_fence "$E2E_ACTIVE_PLUGIN/$MR_MD" '# GROUNDING_CRITIC_BEGIN' 12
e2e_expect_equal "0|GROUNDING_CRITIC=on" "$E2E_RC|$E2E_OUT" "(ordinary) exit status|stdout, one GROUNDING_CRITIC= line ($E2E_ERR)"
fi

# ---------------------------------------------------------------- MR-RES1
if mr_run MR-RES1; then
_flow_test_begin "factory review: a review with no findings still writes out/resolution-marker.md with empty arrays, by a factory-mode exception beside the ordinary skip rule (MR-RES1, F-08)"
fe_new mr-res1-zero
# Source: design-step F-08 and F-14 ("every review posts a resolution
# marker", so a stale ESCALATED cannot outlive a later clean review); plan
# W1-4 MR-RES1: (a) the zero-findings skip rule names the factory-mode
# exception and quotes the empty marker for out/resolution-marker.md; (b) the
# resolution block in factory mode with that body and CYCLE_NUMBER=1 writes
# it; (c) the ordinary rule's two lines at review.md:2648-2649 at 6cee1065,
# quoted below with their three leading spaces, stay consecutive.
e2e_describe "(a) the self-review resolution marker step names the factory-mode exception"
MR_RS=$(awk '/^   \*\*Self-review resolution marker/ { on = 1 } /# RESOLUTION_COMMENT_BLOCK_BEGIN/ { on = 0 } on' "$E2E_PLUGIN_DIR/$MR_MD")
MR_RSL=$(printf '%s\n' "$MR_RS" | grep -F 'In factory mode (`FACTORY_MODE=on` above)')
printf 'factory-mode lines of the step:\n%s\n' "$MR_RSL" | _e2e_art
e2e_expect_equal yes "$(printf '%s\n' "$MR_RSL" | grep -F '`<!-- FLOW_RESOLUTION_CYCLE:<MARKER_CYCLE> RESOLVED:[] ESCALATED:[] DISPUTED:[] -->`' | grep -F 'out/resolution-marker.md' | grep -F 'zero findings' >/dev/null && echo yes || echo no)" "(a) a factory-mode line quotes the empty marker for out/resolution-marker.md with zero findings"
e2e_describe "(c) the ordinary skip rule, its two lines consecutive"
e2e_expect_equal 1 "$("$(fe_python)" -I - "$E2E_PLUGIN_DIR/$MR_MD" <<'PY'
import sys
lines = open(sys.argv[1], encoding="utf-8").read().split("\n")
a = "   author resolves) into a single self-review action. Skip ONLY when there were zero findings (an"
b = "   approve-style self-review with an empty `FINDINGS:[]` \u2014 nothing to resolve)."
print(sum(1 for i in range(len(lines) - 1) if lines[i] == a and lines[i + 1] == b))
PY
)" "(c) the ordinary rule's two lines (review.md:2648-2649 at 6cee1065), consecutive and byte for byte"
e2e_describe "(b) the resolution block in factory mode, zero findings, MARKER_CYCLE=1"
mr_gh
mr_seed
mr_ctx MARKER_CYCLE=1
mkdir -p "$E2E_DIR/tmp"
MR_KEEP="$E2E_FENCE_SHELLS"; MR_FIRST=""
for MR_SH in $MR_KEEP; do
  rm -f "$MR_IO/out/resolution-marker.md"
  MR_RF=$(mktemp "$E2E_DIR/tmp/tmp.XXXXXX")
  printf '%s\n' '<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[] ESCALATED:[] DISPUTED:[] -->' > "$MR_RF"
  E2E_FENCE_SHELLS="$MR_SH"
  mr_lease
  mr_block RESOLUTION_COMMENT_BLOCK TMPDIR="$E2E_DIR/tmp" PR_NUM=12 CYCLE_NUMBER=1 RES_BODY_FILE="$MR_RF"
  e2e_expect_equal "0|FACTORY_MODE=on
RESOLUTION_MARKER_WRITTEN=$MR_IO/out/resolution-marker.md" "$E2E_RC|$E2E_OUT" "(b, $MR_SH) exit status|stdout ($E2E_ERR)"
  e2e_expect_equal '<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[] ESCALATED:[] DISPUTED:[] -->' "$(cat "$MR_IO/out/resolution-marker.md" 2>&1)" "(b, $MR_SH) out/resolution-marker.md"
done
E2E_FENCE_SHELLS="$MR_KEEP"
e2e_expect_equal "" "$(mr_calls)" "gh calls"
fi

# ---------------------------------------------------------------- MR-ENV1
if mr_run MR-ENV1; then
_flow_test_begin "factory review: review-context.env is read as data; an extra name is not set, a \$(...) in a value does not run, and a misshapen value stops the fence (MR-ENV1, D-24)"
fe_new mr-env1-reader
# Source: design-step D-24 (a while IFS='=' read -r loop keeps only the ten
# names, each value only in its shape; never source or eval; a missing or
# misshapen value prints FACTORY_INPUT_MISSING=review-context.env and the
# stop line); references/flow-factory.md (the shapes). Each case runs every
# fence that reads the file; the EVIL check is a line appended to the fence
# text that prints the variable after the fence ran.
mr_gh
mr_seed
mr_feedback
# mr_env_fences <case> — each fence that reads review-context.env, with an
# EXIT trap printing EVIL; sets MR_ENV_OUT to every run's stdout. The
# manifest block gets the values the model carries to it.
mr_env_fences() {
  local kind loc
  MR_ENV_OUT=""
  while IFS='	' read -r kind loc; do
    mr_lease
    case "$kind" in
      fence) e2e_fence "$E2E_ACTIVE_PLUGIN/$MR_MD" "$loc" > "$E2E_DIR/fence.sh.raw" ;;
      block) (cd "$E2E_ACTIVE_PLUGIN" && flow_block "$MR_MD" "$loc") > "$E2E_DIR/fence.sh.raw" ;;
    esac
    { printf '%s\n' "trap 'printf \"EVIL=<%s>\\\\n\" \"\${EVIL-unset}\"' EXIT"; cat "$E2E_DIR/fence.sh.raw"; } > "$E2E_DIR/fence.sh.evil"
    mv "$E2E_DIR/fence.sh.evil" "$E2E_DIR/fence.sh.raw"
    local keep="$E2E_REPO"; E2E_REPO="$MR_WT"
    _e2e_run_code "$MR_MD ($loc, with an EXIT trap printing EVIL) [$1]" 12 "${MR_ENV[@]}" REVIEW_PATH=B PR_NUM=12 CYCLE_NUMBER=3 COUNT_TOTAL=0
    E2E_REPO="$keep"
    MR_ENV_OUT="$MR_ENV_OUT
=== $loc
$E2E_OUT"
  done <<'L'
fence	# FLOWGOAL_BLOCK_BEGIN
fence	# PREVIOUS_CYCLES_BLOCK_BEGIN
fence	# REVIEW_CHECKOUT_BLOCK_BEGIN
block	REVIEW_MODE_BLOCK
block	REVIEW_CYCLE_MANIFEST_BLOCK
L
}
e2e_describe "(a) the ten keys and an extra line EVIL=1"
mr_ctx EVIL=1
mr_env_fences evil
e2e_expect_equal 5 "$(printf '%s\n' "$MR_ENV_OUT" | grep -c -x 'EVIL=<unset>')" "EVIL unset after each of the five fences"
e2e_expect_equal 5 "$(printf '%s\n' "$MR_ENV_OUT" | grep -c -x 'FACTORY_MODE=on')" "each of the five fences ran in factory mode"
e2e_expect_equal 0 "$(printf '%s\n' "$MR_ENV_OUT" | grep -c -x -F "$MR_STOP")" "no fence stopped"
: > "$E2E_GH/calls.log"
MR_BEFORE=$(mr_git "$MR_WT" status --porcelain --untracked-files=all)
for MR_CASE in 'PR_BASE_REF=main$(touch x)' 'PR_BASE_OID=--output=x' 'PR_HEAD_OID=--output=x' 'REVIEW_MODE=both' 'LINKED_ISSUE=7;id' 'MARKER_CYCLE=' 'PR_NUM=12 '; do
  e2e_describe "($MR_CASE) one value misshapen"
  mr_ctx "$MR_CASE"
  mr_env_fences "$MR_CASE"
  e2e_expect_equal 5 "$(printf '%s\n' "$MR_ENV_OUT" | grep -c -x -F "$MR_MISSING")" "($MR_CASE) each of the five fences prints $MR_MISSING"
  e2e_expect_equal 5 "$(printf '%s\n' "$MR_ENV_OUT" | grep -A1 -x -F "$MR_MISSING" | grep -c -x -F "$MR_STOP")" "($MR_CASE) each prints the stop line after it"
  e2e_expect_equal 0 "$(printf '%s\n' "$MR_ENV_OUT" | grep -c -E '^(### |REVIEW_TREE=|REVIEW_MODE=|REVIEW_CYCLE_RECORD=)')" "($MR_CASE) no section, tree, mode or record printed"
  e2e_expect_equal "absent absent" "$([ -e "$MR_WT/x" ] && echo present || echo absent) $([ -e "$MR_WT/--output=x" ] && echo present || echo absent)" "($MR_CASE) files x and --output=x in the clone"
  e2e_expect_equal "$MR_BEFORE" "$(mr_git "$MR_WT" status --porcelain --untracked-files=all)" "($MR_CASE) the clone's status"
done
e2e_describe "(missing) review-context.env absent"
rm -f "$MR_IO/in/review-context.env"
mr_env_fences missing
e2e_expect_equal 5 "$(printf '%s\n' "$MR_ENV_OUT" | grep -c -x -F "$MR_MISSING")" "(missing) each of the five fences prints $MR_MISSING"
e2e_expect_equal "" "$(mr_calls)" "gh calls in every misshapen or missing case"
fi

# ---------------------------------------------------------------- MR-POST1
if mr_run MR-POST1; then
_flow_test_begin "factory review: the posting blocks write out/review-body.md and out/resolution-marker.md with their markers and post nothing, and the review-cycle record goes to the job's linked issue (MR-POST1, D-13, D-24)"
fe_new mr-post1-out
# Source: plan W4-3 (:2208 and :2303 write $FLOW_FACTORY_IO/out/review-body.md
# and out/resolution-marker.md in place of the posts); references/flow-
# factory.md "Out files" (review: review-body.md, resolution-marker.md); the
# posting block's own body (the body, then the marker line it appends) and
# the resolution body as written (it already ends with its marker).
mr_gh
mr_seed
mr_ctx
mr_post_inputs
mr_fence '# FINDING_POST_BLOCK_BEGIN' "${MR_POST_ENV[@]}"
e2e_expect_equal 0 "$E2E_RC" "the posting block's exit status ($E2E_ERR)"
e2e_expect_equal "FACTORY_MODE=on" "$(printf '%s\n' "$E2E_OUT" | head -n 1)" "the posting block's first line"
mr_has "REVIEW_BODY_WRITTEN=$MR_IO/out/review-body.md" "posting block"
mr_has "COUNT_TOTAL=0" "posting block"
e2e_expect_equal "## Self-review

One finding, fixed forward.

<!-- FLOW_REVIEW_CYCLE:3 FINDINGS:[] -->" "$(cat "$MR_IO/out/review-body.md" 2>&1)" "out/review-body.md"
mr_res_block
e2e_expect_equal yes "$MR_RES_SAME" "the resolution block prints the same under every shell"
e2e_expect_equal "0|FACTORY_MODE=on
RESOLUTION_MARKER_WRITTEN=$MR_IO/out/resolution-marker.md" "$E2E_RC|$E2E_OUT" "the resolution block's exit status|stdout ($E2E_ERR)"
e2e_expect_equal "Resolved in this pull request.
<!-- FLOW_RESOLUTION_CYCLE:3 RESOLVED:[F1] ESCALATED:[] DISPUTED:[] -->" "$(cat "$MR_IO/out/resolution-marker.md" 2>&1)" "out/resolution-marker.md"
mr_block REVIEW_CYCLE_MANIFEST_BLOCK REVIEW_PATH=B PR_NUM=12 CYCLE_NUMBER=3 COUNT_TOTAL=0
e2e_expect_equal 0 "$E2E_RC" "the manifest block's exit status ($E2E_ERR)"
e2e_expect_equal "FACTORY_MODE=on" "$(printf '%s\n' "$E2E_OUT" | head -n 1)" "the manifest block's first line"
e2e_expect_equal yes "$(grep -q 'review-cycle' "$MR_WT/.decisions/issue-7.md" 2>/dev/null && grep -q 'pr.*12' "$MR_WT/.decisions/issue-7.md" && echo yes || echo no)" "the review-cycle record is in issue 7's journal (the job's LINKED_ISSUE)"
printf 'gh calls:\n%s\n' "$(mr_calls)" | fe_art
e2e_expect_equal "" "$(mr_calls)" "gh calls (none: no repo view, no pr review, no pr comment, no pull request read for the issue)"
fi

# ---------------------------------------------------------------- MR-GH1
if mr_run MR-GH1; then
_flow_test_begin "factory review: every fence that branches on the mode runs in factory mode, prints FACTORY_MODE=on, and the union of their gh calls holds only D-24's reads; with an invalid context none prints on (MR-GH1, D-05, D-24)"
fe_new mr-gh1-fences
# Source: design-step D-24 (the allowed reads: repo view, issue view --json
# state[,assignees], pr list --head, auth status, api user); D-05 (on prints
# FACTORY_MODE=on; anything else the stop line); plan W4-3 (MR-GH1). The list
# MR_LIST is this task's list of fences, and must be every fence of review.md
# that runs flow-worker-mode.sh besides the ASK_POLICY_BLOCK.
mr_gh
mr_seed
mr_ctx
mr_feedback
mr_post_inputs
MR_N=$("$(fe_python)" -I - "$E2E_ACTIVE_PLUGIN/$MR_MD" <<'PY'
import re, sys
text = open(sys.argv[1], encoding="utf-8").read()
n = 0
for m in re.finditer(r"^[ \t]*```(?:!|bash)[ \t]*\n(.*?)^[ \t]*```[ \t]*$", text, re.S | re.M):
    body = m.group(1)
    if "flow-worker-mode.sh" in body and "ASK_POLICY_BLOCK_BEGIN" not in body:
        n += 1
print(n)
PY
)
e2e_expect_equal "$(printf '%s\n' "$MR_LIST" | grep -c .)" "$MR_N" "fences of review.md running flow-worker-mode.sh (outside ASK_POLICY_BLOCK) equal the list's length"
# mr_gh1 <what> — run every fence of the list; set MR_RAN and MR_ON.
mr_gh1() {
  local kind loc
  MR_RAN=0; MR_ON=0; MR_STOPS=0; MR_MISS=0
  while IFS='	' read -r kind loc; do
    mr_lease
    case "$kind" in
      fence)
        case "$loc" in
          *FINDING_POST*) mr_fence "$loc" "${MR_POST_ENV[@]}" ;;
          *) mr_fence "$loc" ;;
        esac ;;
      block)
        case "$loc" in
          RESOLUTION_COMMENT_BLOCK) mr_res_block ;;
          REVIEW_CYCLE_MANIFEST_BLOCK) mr_block "$loc" REVIEW_PATH=B PR_NUM=12 CYCLE_NUMBER=3 COUNT_TOTAL=0 ;;
          *) mr_block "$loc" ;;
        esac ;;
      indented) mr_indented "$loc" ;;
      grounding) mr_fence "$loc" ;;
    esac
    MR_RAN=$((MR_RAN + 1))
    printf '(%s) %s: exit %s\n%s\n' "$1" "$loc" "$E2E_RC" "$(printf '%s\n' "$E2E_OUT" | head -n 3)" | fe_art
    case "$kind" in
      grounding) [ "$(printf '%s\n' "$E2E_OUT" | sed -n 2p)" = FACTORY_MODE=on ] && MR_ON=$((MR_ON + 1)) ;;
      *) [ "$(printf '%s\n' "$E2E_OUT" | head -n 1)" = FACTORY_MODE=on ] && MR_ON=$((MR_ON + 1)) ;;
    esac
    [ "$(mr_line "$MR_STOP")" = 0 ] || MR_STOPS=$((MR_STOPS + 1))
    [ "$(printf '%s\n' "$E2E_OUT" | grep -c '^FACTORY_INPUT_MISSING=')" = 0 ] || MR_MISS=$((MR_MISS + 1))
  done <<L
$MR_LIST
L
}
e2e_describe "(valid) job 7's valid context, the in/ files written"
mr_gh1 valid
e2e_expect_equal "$MR_N $MR_N 0 0" "$MR_RAN $MR_ON $MR_STOPS $MR_MISS" "(valid) fences run, fences whose first line is FACTORY_MODE=on, fences that stopped, fences missing an input"
printf 'gh calls (union):\n%s\n' "$(mr_calls)" | fe_art
e2e_expect_equal "" "$(mr_bad_calls)" "(valid) gh calls outside D-24's allowed reads"
e2e_expect_equal "" "$(cat "$E2E_GH/unhandled.log")" "(valid) gh calls the stub could not answer"
e2e_describe "(invalid) the same fences with a directive that is not the job's current one"
: > "$E2E_GH/calls.log"
MR_ENV_KEEP=("${MR_ENV[@]}")
MR_ENV=("${MR_ENV[@]/FLOW_FACTORY_DIRECTIVE=issue-7-j1-build-1/FLOW_FACTORY_DIRECTIVE=issue-7-j1-build-9}")
mr_gh1 invalid
e2e_expect_equal "$MR_N 0 $MR_N" "$MR_RAN $MR_ON $MR_STOPS" "(invalid) fences run, fences printing FACTORY_MODE=on first, fences that stopped"
e2e_expect_equal "" "$(mr_calls)" "(invalid) gh calls"
MR_ENV=("${MR_ENV_KEEP[@]}")
fi

# ---------------------------------------------------------------- MR-GUARD1, MR-GUARD2
if mr_run MR-GUARD1 || mr_run MR-GUARD2; then
_flow_test_begin "off mode on a pull request with the factory enabled: a live job for the linked issue stops the context fence; no job leaves its output as it is (MR-GUARD1, MR-GUARD2, D-21)"
e2e_new mr-guard-off
# Source: design-step D-21 (in review.md on a PR, only when cascade-resolve.sh
# --no-repo-settings prints exactly true and the mode is off, run
# flow-live-job.sh <linked issue>; a live job prints `factory job <key> is in
# <state>; cancel it or act through the factory` and the fence stops; with
# no job nothing is printed); plan W4-1 MS-GUARD1/MS-GUARD4 (the shapes these
# follow). The plugin copy's bin/flow-factory.sh is a stand-in: context
# --mode prints FACTORY_MODE=off, status --json --issue <n> prints
# status-out.txt; it logs its arguments.
mr_gh
e2e_repo main
printf '%s\n' "$E2E_REPO" > "$E2E_GH/git-dir"
printf '{"title":"T","headRefName":"feature/issue-7-x","baseRefName":"main","changedFiles":1,"additions":1,"deletions":0,"labels":[],"author":{"login":"e2e-user"},"reviews":[],"headRefOid":"%s","baseRefOid":"%s","closingIssuesReferences":[{"number":7,"repository":{"name":"r","owner":{"login":"o"}}}]}\n' \
  "$(_fe_in_scratch git rev-parse HEAD)" "$(_fe_in_scratch git rev-parse HEAD)" > "$E2E_GH/pr-12.json"
e2e_plugin_copy bin/flow-factory.sh '#!/bin/sh
d=$(dirname "$0")
printf "%s\n" "$*" >> "$d/stand-in.log"
case "$*" in
  "context --mode") printf "%s\n" FACTORY_MODE=off ;;
  "status --json --issue "*) cat "$d/status-out.txt" ;;
  *) exit 9 ;;
esac'
MR_SB="$E2E_ACTIVE_PLUGIN/bin"
# mr_guard_run <tag> — the context fence, argument 12, no worker variable;
# MR_G_<tag> holds exit status, stdout and stderr.
mr_guard_run() {
  : > "$MR_SB/stand-in.log"
  e2e_run_fence "$E2E_ACTIVE_PLUGIN/$MR_MD" '# FLOWGOAL_BLOCK_BEGIN' 12
  printf -v "MR_G_$1" '%s' "$E2E_RC
--- stdout
$E2E_OUT
--- stderr
$E2E_ERR"
}
e2e_describe "(unset) flow.factory.enabled unset"
printf '{"jobs":[],"unreadable":[]}\n' > "$MR_SB/status-out.txt"
mr_guard_run unset
e2e_expect_equal "" "$(grep '^status' "$MR_SB/stand-in.log")" "(unset) status calls of the stand-in"
e2e_user_settings '{"flow":{"factory":{"enabled":true}}}'
if mr_run MR-GUARD2; then
  e2e_describe "(MR-GUARD2) enabled true, status lists no job for issue 7"
  mr_guard_run none
  e2e_expect_equal "status --json --issue 7 --jobs-only" "$(grep '^status' "$MR_SB/stand-in.log" | sort -u)" "(MR-GUARD2) the guard asked status about issue 7, the linked issue"
  e2e_expect_equal "$MR_G_unset" "$MR_G_none" "(MR-GUARD2) exit status, stdout and stderr equal the enabled-unset run"
fi
if mr_run MR-GUARD1; then
  e2e_describe "(MR-GUARD1) enabled true, status lists job issue-7-j1 in build"
  printf '{"jobs":[{"key":"issue-7-j1","state":"build"}],"unreadable":[]}\n' > "$MR_SB/status-out.txt"
  : > "$E2E_GH/calls.log"
  mr_guard_run live
  e2e_expect_equal 0 "$E2E_RC" "(MR-GUARD1) exit status ($E2E_ERR)"
  e2e_expect_equal "factory job issue-7-j1 is in build; cancel it or act through the factory" "$(printf '%s\n' "$E2E_OUT" | tail -n 1)" "(MR-GUARD1) the last line of stdout"
  e2e_expect_equal 0 "$(printf '%s\n' "$E2E_OUT" | grep -c -E '^### (FlowGoal|Review Exceptions|Previous Reviews|Diff Files)$')" "(MR-GUARD1) sections after the guard"
  e2e_expect_equal "" "$(grep -E '^api |headRefOid|baseRefOid' "$E2E_GH/calls.log")" "(MR-GUARD1) gh calls after the linked issue (files, head, contents, base)"
  e2e_describe "(MR-GUARD1) the prose after the fence says to stop on that line"
  e2e_expect_equal yes "$(awk '/# REVIEW_EXCEPTIONS_BLOCK_END/ { on = 1 } /^### Deriving the risk map/ { on = 0 } on' "$E2E_ACTIVE_PLUGIN/$MR_MD" \
    | grep -F 'factory job ' | grep -i 'stop' >/dev/null && echo yes || echo no)" "(MR-GUARD1) the stop rule under the context fence"
fi
fi

# An id that names no scenario is reported in a scenario of its own, so the
# failure has an artifact to go to even when no scenario ran.
_mr_unknown=""
for _mr_id in ${MR_ONLY:-}; do
  case "$_mr_ran" in *" $_mr_id "*) ;; *) _mr_unknown="$_mr_unknown $_mr_id" ;; esac
done
if [ -n "$_mr_unknown" ]; then
  _flow_test_begin "MR_ONLY names only scenarios of this file"
  e2e_new mr-only-unknown-id
  e2e_describe "MR_ONLY='${MR_ONLY}' names ids that are not scenarios of this file:$_mr_unknown"
  for _mr_id in $_mr_unknown; do
    _e2e_result fail "MR_ONLY names $_mr_id, which is not a scenario of this file"
  done
fi
