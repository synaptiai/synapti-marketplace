# shellcheck shell=bash
# Factory mode in /flow:resolve and merge-conflict-resolution (phase 1d,
# #357; design factory_mode_in_commands "resolve.md and
# merge-conflict-resolution"; design-step D-05, D-27; plan W4-5).
#
# In factory mode /flow:resolve runs in branch mode only: a pull request
# number stops the command with `factory mode runs /flow:resolve in branch
# mode only`, before any gh call. Before a question about a conflict that is
# not trivial, the RESOLVE_FACTORY_ANSWER block looks the conflict up in
# in/conflict-answers.md by path, base sha and hunk hash (the format of
# references/flow-factory.md) and prints the chosen option or NO_ANSWER.
# With no answer the RESOLVE_FACTORY_ASK block stores the question with the
# job's issue: Blocking: yes under flow.factory.resolve.nonTrivial park (the
# default), Blocking: soft and answered on the recommendation under soft for
# a semantic or structural conflict. The setting is read from the user
# settings and the plugin default only (cascade-resolve.sh
# --no-repo-settings), as every factory key is.
#
# Every scenario runs the shipped text (e2e_run_block by marker,
# e2e_run_fence by a line inside the fence), never a copy. The worker context
# is the one e2e-factory-mode.test.sh calls valid (FM-CTX2's seeding): job 7
# in build with its clone, current directive issue-7-j1-build-1, a live
# lease, cwd the clone and the eight FLOW_FACTORY_* variables as the launcher
# sets them. In the clone a merge of branch mv-base stops on a conflict in
# a.txt.
#
# Ways it can be wrong, written down before the checks:
#   MV-F1  the lookup matches on fewer than the three keys (path only, or
#          path and base): an answer given for another hunk or another base
#          is applied to this one
#   MV-F2  the heading is split on every space, so a path with a space never
#          matches, or the path is taken as the first field
#   MV-F3  the hunk hash is taken over other bytes than the conflict region
#          from its <<<<<<< line through its >>>>>>> line
#   MV-F4  a lookup or a store runs a gh call, or stores a question without
#          the job's issue, or in the store under the wrong blocking level
#   MV-F5  soft applies to a delete-modify or competing conflict, or is read
#          from the repository's settings, or from a value other than soft
#   MV-F6  PR mode still runs in factory mode (gh pr view), or branch mode is
#          refused too
#   MV-F7  a block prints FACTORY_MODE=on in an invalid context, or prints
#          something new in off mode beyond its one off line
#   MV-F8  the stored question does not carry the conflict's key, so whoever
#          answers it cannot write the in/conflict-answers.md heading
#
# MV_ONLY="<id> <id> ..." runs only those scenarios; an id that names no
# scenario fails the file.

{ [ -n "${REPO_ROOT:-}" ] && declare -F _flow_assert_fail >/dev/null \
    && source "$REPO_ROOT/plugins/flow/tests/lib/e2e.sh"; } || {
  printf '%s\n' "cannot load tests/lib/e2e.sh; run this file with plugins/flow/tests/run.sh" >&2
  return 1 2>/dev/null; exit 1
}
# shellcheck source=lib/factory-e2e.sh
source "$REPO_ROOT/plugins/flow/tests/lib/factory-e2e.sh"

# MV_ONLY="<id> <id> ..." runs only those scenarios; an id that names no
# scenario fails the file.
_mv_ran=" "
mv_run() {
  [ -z "${MV_ONLY:-}" ] || case " $MV_ONLY " in *" $1 "*) ;; *) return 1 ;; esac
  _mv_ran="$_mv_ran$1 "
}

MV_MD=commands/resolve.md
MV_SKILL=skills/merge-conflict-resolution/SKILL.md
MV_STOP="factory context invalid; stopping"
MV_PRLINE="factory mode runs /flow:resolve in branch mode only"

# ---------------------------------------------------------------- helpers
mv_at() { "$(fe_python)" -I -c 'import sys, time; print(time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() + int(sys.argv[1]))))' "$1"; }
mv_phys() { (cd "$1" && pwd -P); }
mv_git() { local d="$1"; shift; _fe_in_scratch git -C "$d" "$@"; }

# mv_gh — replace gh with a stub that logs every call to $E2E_GH/calls.log,
# answers none and exits 99: no fence on these paths may call gh at all.
mv_gh() {
  cat > "$E2E_BIN/gh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${E2E_GH:?}/calls.log"
exit 99
STUB
  chmod +x "$E2E_BIN/gh"
  : > "$E2E_GH/calls.log"
  printf 'gh: a stub logging every call, answering none (exit 99)\n' | _e2e_art
}

# mv_lease — job 7's lease for directive issue-7-j1-build-1 with its
# heartbeat now (written again before each worker run, so the heartbeat stays
# inside the live window under load).
mv_lease() {
  local at
  at=$(mv_at 0)
  jq -n --arg at "$at" \
    '{directive: "issue-7-j1-build-1", kind: "worker", host: "h", launcher_pid: 999999, launcher_start: "Thu Jan  1 00:00:00 1970",
      started_at: $at, heartbeat_at: $at, child_pid: null, child_pgid: null, child_start: null, revoked_at: null}' \
    > "$MV_F/jobs/issue-7/directives/issue-7-j1-build-1.lease.json"
}

# mv_seed — the main checkout with a probe record; job 7 in build with its
# clone on feature/issue-7-x-2, directive issue-7-j1-build-1 with a live
# lease. In the clone: a.txt committed with two lines, branch mv-base from
# there changes line 2 to "base", the job branch changes it to "branch";
# "dir/x y.txt" is changed the same way with other text; then git merge
# mv-base stops on both files. Sets MV_WT, MV_IO, MV_TIP (mv-base, the
# merge's MERGE_HEAD), MV_MB (the merge base) and MV_ENV.
mv_seed() {
  e2e_repo main
  fe_record
  MV_F=$(fe_factory_dir)
  fe_job 7 build "d['directive'] = 'issue-7-j1-build-1'"
  fe_job_clone 7
  MV_WT="$E2E_DIR/area/worktrees/issue-7"
  fe_directive issue-7-j1-build-1
  mv_lease
  mkdir -p "$MV_WT/dir"
  printf 'one\ntwo\n' > "$MV_WT/a.txt"
  printf 'one\ntwo\n' > "$MV_WT/dir/x y.txt"
  { mv_git "$MV_WT" add a.txt "dir/x y.txt" && mv_git "$MV_WT" commit -q -m "a.txt and dir/x y.txt" \
      && mv_git "$MV_WT" branch mv-base \
      && printf 'one\nbranch\n' > "$MV_WT/a.txt" && printf 'one\nbranch xy\n' > "$MV_WT/dir/x y.txt" \
      && mv_git "$MV_WT" commit -q -am "branch side" \
      && mv_git "$MV_WT" checkout -q mv-base \
      && printf 'one\nbase\n' > "$MV_WT/a.txt" && printf 'one\nbase xy\n' > "$MV_WT/dir/x y.txt" \
      && mv_git "$MV_WT" commit -q -am "base side" \
      && mv_git "$MV_WT" checkout -q feature/issue-7-x-2; } || _e2e_result fail "made the two sides in the clone"
  _fe_in_scratch git -C "$MV_WT" merge -q mv-base >/dev/null 2>&1
  e2e_expect_equal "UU a.txt
UU \"dir/x y.txt\"" "$(mv_git "$MV_WT" status --porcelain=v1 --untracked-files=no)" "the merge stopped on a.txt and dir/x y.txt"
  MV_TIP=$(mv_git "$MV_WT" rev-parse MERGE_HEAD)
  MV_MB=$(mv_git "$MV_WT" merge-base HEAD MERGE_HEAD)
  MV_IO="$(mv_phys "$E2E_DIR")/area/jobs/issue-7/io"
  mkdir -p "$MV_IO/in" "$MV_IO/out"
  fe_mask_text "$MV_TIP" '<base tip>'
  fe_mask_text "$MV_MB" '<merge base>'
  printf 'seed: job 7 in build, clone on feature/issue-7-x-2, a merge of mv-base in progress with conflicts in a.txt and dir/x y.txt, live lease\n' | _e2e_art
  MV_ENV=(FLOW_FACTORY_JOB=issue-7-j1 FLOW_FACTORY_DIRECTIVE=issue-7-j1-build-1 FLOW_FACTORY_IO="$MV_IO"
    FLOW_FACTORY_MAIN="$E2E_REPO" FLOW_FACTORY_JOB_KEY=issue-7-j1 FLOW_FACTORY_ISSUE=7
    FLOW_FACTORY_BRANCH=feature/issue-7-x-2 FLOW_FACTORY_GOAL_ID=issue-7-f2)
}

# MV_CUT — the awk program resolve.md gives for HUNK_FILE: the N-th conflict
# region of the file (its <<<<<<< line through its >>>>>>> line, each ending
# in LF), with N passed as n. MV-SCAN1 checks resolve.md shows exactly it.
MV_CUT='/^<<<<<<< /{k++} k==n{print} k==n&&/^>>>>>>> /{exit}'
# mv_hunk <file in the clone> <out> [n] — region n (default 1) of the file,
# written to <out> by MV_CUT, as the model would write HUNK_FILE.
mv_hunk() { awk -v n="${3:-1}" "$MV_CUT" "$MV_WT/$1" > "$2"; }
# mv_hash <file in the clone> [n] — the expected hash of region n (default
# 1), computed here by Python's hashlib over the n-th region a regular
# expression finds, a different route from the block's and from MV_CUT's
# (references/flow-factory.md: sha256 in 64 lower-case hex of the region's
# lines, each ending in LF).
mv_hash() {
  "$(fe_python)" -I -c '
import hashlib, re, sys
t = open(sys.argv[1], "rb").read()
m = list(re.finditer(rb"^<<<<<<< [^\n]*\n.*?^>>>>>>> [^\n]*\n", t, re.S | re.M))[int(sys.argv[2]) - 1]
print(hashlib.sha256(m.group(0)).hexdigest())' "$MV_WT/$1" "${2:-1}"
}

# mv_in <cwd> <call...> — the call with <cwd> as the working directory.
mv_in() {
  local keep="$E2E_REPO"
  E2E_REPO="$1"; shift
  "$@"
  E2E_REPO="$keep"
}
# mv_block <BLOCK> [NAME=value ...] — the block of resolve.md by marker, from
# the clone, with the eight worker variables and the given ones (argument
# empty: the engine runs /flow:resolve with none).
mv_block() {
  local b="$1"; shift
  mv_lease
  mv_in "$MV_WT" e2e_run_block "${MV_ENV[@]}" "$@" "$MV_MD" "$b" ""
}
# mv_ask [NAME=value ...] — RESOLVE_FACTORY_ASK for a.txt with the question
# fields filled in, under the one shell MV_SH (default the first of
# E2E_FENCE_SHELLS): each run stores a question with its own id, so the
# shells are run one at a time, each checked on its own.
MV_SHELLS="$E2E_FENCE_SHELLS"
mv_ask() {
  E2E_FENCE_SHELLS="${MV_SH:-${MV_SHELLS%% *}}" mv_block RESOLVE_FACTORY_ASK CONFLICT_PATH=a.txt BASE_SHA="$MV_TIP" HUNK_FILE="$E2E_DIR/hunk-a" \
    QUESTION_SITUATION="Both sides change line 2 of a.txt." QUESTION_TRIED="Read both sides; they compete." \
    OPTION_1=keep-branch OPTION_2=keep-base QUESTION_RISK="The other side's line 2 is lost." "$@"
}
# mv_q <id> <field> — one field of a stored question, from the clone's store.
mv_q() {
  (cd "$MV_WT" && "$E2E_ACTIVE_PLUGIN/bin/flow-question.sh" get "$1" --json) | jq -r --arg f "$2" '.[$f] | if . == null then "null" else tostring end'
}
mv_list() { (cd "$MV_WT" && "$E2E_ACTIVE_PLUGIN/bin/flow-question.sh" list --status all --issue 7); }
mv_last() { printf '%s\n' "$E2E_OUT" | tail -n 1; }

# ---------------------------------------------------------------- MV-ANS1
if mv_run MV-ANS1; then
_flow_test_begin "factory resolve: an answer in in/conflict-answers.md for this path, base and hunk is printed, and nothing is stored (MV-ANS1)"
fe_new mv-ans1-answer
# Source: design factory_mode_in_commands "resolve.md and
# merge-conflict-resolution" (before any ask, look up in/conflict-answers.md
# by path, base SHA and hunk hash; a match is applied and nothing is asked
# again); references/flow-factory.md "in/conflict-answers.md" (heading
# `### <path> base=<base sha> hunk=<hunk hash>`, then `choice: <text>`; the
# last two space-separated fields are base= and hunk=, the rest the path;
# the base is the base commit of the merge, here MERGE_HEAD, mv-base's tip).
# The hash is mv_hash's, not the block's.
mv_gh
mv_seed
mv_hunk a.txt "$E2E_DIR/hunk-a"
mv_hunk "dir/x y.txt" "$E2E_DIR/hunk-xy"
MV_HA=$(mv_hash a.txt)
MV_HXY=$(mv_hash "dir/x y.txt")
fe_mask_text "$MV_HA" '<hunk hash of a.txt>'
fe_mask_text "$MV_HXY" '<hunk hash of dir/x y.txt>'
e2e_expect_equal yes "$([ "$MV_HA" != "$MV_HXY" ] && echo yes || echo no)" "the two regions hash differently"
# A decoy before the answer: same path and base, another hunk.
printf '### a.txt base=%s hunk=%s\nchoice: decoy\n\n### a.txt base=%s hunk=%s\nchoice: keep-branch\n\n### dir/x y.txt base=%s hunk=%s\nchoice: keep-base\n' \
  "$MV_TIP" "$(printf '%064d' 0)" "$MV_TIP" "$MV_HA" "$MV_TIP" "$MV_HXY" > "$MV_IO/in/conflict-answers.md"
fe_art < "$MV_IO/in/conflict-answers.md"
e2e_describe "RESOLVE_FACTORY_ANSWER for a.txt, base MERGE_HEAD, HUNK_FILE the region sed cut out"
mv_block RESOLVE_FACTORY_ANSWER CONFLICT_PATH=a.txt BASE_SHA="$MV_TIP" HUNK_FILE="$E2E_DIR/hunk-a"
e2e_expect_equal "0|FACTORY_MODE=on
keep-branch|" "$E2E_RC|$E2E_OUT|$E2E_ERR" "exit status|stdout|stderr"
e2e_describe "the same for dir/x y.txt (a path with a space)"
mv_block RESOLVE_FACTORY_ANSWER "CONFLICT_PATH=dir/x y.txt" BASE_SHA="$MV_TIP" HUNK_FILE="$E2E_DIR/hunk-xy"
e2e_expect_equal "0|FACTORY_MODE=on
keep-base|" "$E2E_RC|$E2E_OUT|$E2E_ERR" "exit status|stdout|stderr"
e2e_describe "the same for y.txt with the dir/x y.txt hunk (the path is the whole rest of the heading, not its last word)"
mv_block RESOLVE_FACTORY_ANSWER "CONFLICT_PATH=y.txt" BASE_SHA="$MV_TIP" HUNK_FILE="$E2E_DIR/hunk-xy"
e2e_expect_equal "NO_ANSWER" "$(mv_last)" "the last line of stdout"
e2e_expect_equal "" "$(mv_list)" "flow-question.sh list --status all --issue 7"
e2e_expect_equal "" "$(cat "$E2E_GH/calls.log")" "gh calls"
fi

# ---------------------------------------------------------------- MV-ANS2
if mv_run MV-ANS2; then
_flow_test_begin "factory resolve: an answer for another hunk or another base is not applied; the question is stored Blocking: yes with the job's issue and the conflict's key (MV-ANS2)"
fe_new mv-ans2-no-answer
# Source: design factory_mode_in_commands "resolve.md and
# merge-conflict-resolution" (an answer applies only when path, base SHA and
# hunk hash all match; under park, the default, the questions of resolve.md
# Phase 2 and Phase 3 and of the skill's Strategy and Resolve Each Hunk are
# Blocking: yes); references/escalation-format.md item 3 (in a worker,
# flow-question.sh add --journal --issue N ... --blocking yes);
# design stages item 11 (the engine joins an answer with the stored
# question's key, read with flow-question.sh get): the key is the situation's
# first line, written as the in/conflict-answers.md heading.
mv_gh
mv_seed
mv_hunk a.txt "$E2E_DIR/hunk-a"
MV_HA=$(mv_hash a.txt)
fe_mask_text "$MV_HA" '<hunk hash of a.txt>'
MV_OTHER=$(printf '%064d' 1)
e2e_describe "(hunk) in/conflict-answers.md answers a.txt at this base for another hunk"
printf '### a.txt base=%s hunk=%s\nchoice: keep-branch\n' "$MV_TIP" "$MV_OTHER" > "$MV_IO/in/conflict-answers.md"
fe_art < "$MV_IO/in/conflict-answers.md"
mv_block RESOLVE_FACTORY_ANSWER CONFLICT_PATH=a.txt BASE_SHA="$MV_TIP" HUNK_FILE="$E2E_DIR/hunk-a"
e2e_expect_equal "0|FACTORY_MODE=on
NO_ANSWER|" "$E2E_RC|$E2E_OUT|$E2E_ERR" "(hunk) exit status|stdout|stderr"
e2e_describe "(base) in/conflict-answers.md answers a.txt for this hunk at the merge base, not the base tip"
printf '### a.txt base=%s hunk=%s\nchoice: keep-branch\n' "$MV_MB" "$MV_HA" > "$MV_IO/in/conflict-answers.md"
fe_art < "$MV_IO/in/conflict-answers.md"
mv_block RESOLVE_FACTORY_ANSWER CONFLICT_PATH=a.txt BASE_SHA="$MV_TIP" HUNK_FILE="$E2E_DIR/hunk-a"
e2e_expect_equal "0|FACTORY_MODE=on
NO_ANSWER|" "$E2E_RC|$E2E_OUT|$E2E_ERR" "(base) exit status|stdout|stderr"
e2e_describe "(none) no in/conflict-answers.md"
rm -f "$MV_IO/in/conflict-answers.md"
mv_block RESOLVE_FACTORY_ANSWER CONFLICT_PATH=a.txt BASE_SHA="$MV_TIP" HUNK_FILE="$E2E_DIR/hunk-a"
e2e_expect_equal "0|FACTORY_MODE=on
NO_ANSWER|" "$E2E_RC|$E2E_OUT|$E2E_ERR" "(none) exit status|stdout|stderr"
e2e_describe "(missing) HUNK_FILE names no file"
mv_block RESOLVE_FACTORY_ANSWER CONFLICT_PATH=a.txt BASE_SHA="$MV_TIP" HUNK_FILE="$E2E_DIR/no-such-hunk"
e2e_expect_equal "RESOLVE_FACTORY_ANSWER: missing input HUNK_FILE" "$(mv_last)" "(missing) the last line of stdout"
for MV_SH in $MV_SHELLS; do
e2e_describe "(store, $MV_SH) RESOLVE_FACTORY_ASK for a.txt, a semantic conflict, resolve.nonTrivial unset (plugin default park)"
MV_BEFORE=$(mv_list | wc -l | tr -d ' ')
mv_ask CONFLICT_KIND=semantic
e2e_expect_equal 0 "$E2E_RC" "(store, $MV_SH) exit status ($E2E_ERR)"
MV_QID=$(printf '%s\n' "$E2E_OUT" | sed -n 's/^QUESTION_ID=//p')
fe_mask_text "$MV_QID" "<qid $MV_SH>"
e2e_expect_equal "FACTORY_MODE=on
QUESTION_ID=$MV_QID
BLOCKING=yes" "$E2E_OUT" "(store, $MV_SH) stdout"
e2e_expect_equal "$((MV_BEFORE + 1))" "$(mv_list | wc -l | tr -d ' ')" "(store, $MV_SH) questions stored for issue 7: one more"
e2e_expect_equal "yes|7|open|decision|keep-branch|/flow:resolve" \
  "$(mv_q "$MV_QID" blocking)|$(mv_q "$MV_QID" issue)|$(mv_q "$MV_QID" status)|$(mv_q "$MV_QID" class)|$(mv_q "$MV_QID" recommendation)|$(mv_q "$MV_QID" command)" \
  "(store, $MV_SH) blocking|issue|status|class|recommendation|command"
e2e_expect_equal "### a.txt base=$MV_TIP hunk=$MV_HA" "$(mv_q "$MV_QID" situation | head -n 1)" "(store, $MV_SH) the situation's first line, the conflict's key"
done
e2e_expect_equal "" "$(cat "$E2E_GH/calls.log")" "gh calls"
fi

# ---------------------------------------------------------------- MV-SOFT1
if mv_run MV-SOFT1; then
_flow_test_begin "factory resolve: under resolve.nonTrivial soft a semantic or structural conflict's question is stored Blocking: soft and answered on the recommendation; delete-modify and competing stay yes (MV-SOFT1)"
fe_new mv-soft1-soft
# Source: design factory_mode_in_commands "resolve.md and
# merge-conflict-resolution" (under soft, resolve.md Phase 2 and the skill's
# Strategy question are Blocking: soft for semantic and structural
# conflicts; the others keep park's yes); design-step D-09 (factory keys are
# read from the user settings and the plugin only; a value other than park
# or soft reads as park); references/escalation-format.md item 3 (soft:
# answer <id> --choice 1 --by recommendation --journal).
mv_gh
mv_seed
mv_hunk a.txt "$E2E_DIR/hunk-a"
MV_HA=$(mv_hash a.txt)
fe_mask_text "$MV_HA" '<hunk hash of a.txt>'
e2e_describe "(repo) .claude/settings.flow.json of the clone says soft; the user settings say nothing"
mkdir -p "$MV_WT/.claude"
printf '%s\n' '{"flow":{"factory":{"resolve":{"nonTrivial":"soft"}}}}' > "$MV_WT/.claude/settings.flow.json"
mv_ask CONFLICT_KIND=semantic
e2e_expect_equal "BLOCKING=yes" "$(mv_last)" "(repo) the last line of stdout"
rm -f "$MV_WT/.claude/settings.flow.json"
e2e_describe "(other) user settings resolve.nonTrivial: Soft"
e2e_user_settings '{"flow":{"factory":{"resolve":{"nonTrivial":"Soft"}}}}'
mv_ask CONFLICT_KIND=structural
e2e_expect_equal "BLOCKING=yes" "$(mv_last)" "(other) the last line of stdout"
e2e_user_settings '{"flow":{"factory":{"resolve":{"nonTrivial":"soft"}}}}'
MV_BEFORE=$(mv_list | wc -l | tr -d ' ')
for MV_SH in $MV_SHELLS; do
for MV_K in semantic structural; do
  e2e_describe "($MV_K, $MV_SH) user settings resolve.nonTrivial: soft, no answer, a $MV_K conflict"
  mv_ask CONFLICT_KIND=$MV_K
  e2e_expect_equal 0 "$E2E_RC" "($MV_K) exit status ($E2E_ERR)"
  MV_QID=$(printf '%s\n' "$E2E_OUT" | sed -n 's/^QUESTION_ID=//p')
  fe_mask_text "$MV_QID" "<qid $MV_K $MV_SH>"
  e2e_expect_equal "FACTORY_MODE=on
QUESTION_ID=$MV_QID
BLOCKING=soft
ANSWERED_BY=recommendation
CHOICE=keep-branch" "$E2E_OUT" "($MV_K) stdout"
  e2e_expect_equal "soft|7|answered|recommendation|keep-branch" \
    "$(mv_q "$MV_QID" blocking)|$(mv_q "$MV_QID" issue)|$(mv_q "$MV_QID" status)|$(mv_q "$MV_QID" answered_by)|$(mv_q "$MV_QID" answer)" \
    "($MV_K) blocking|issue|status|answered_by|answer"
done
done
e2e_expect_equal "$((MV_BEFORE + 2 * $(printf '%s\n' $MV_SHELLS | wc -l)))" "$(mv_list | wc -l | tr -d ' ')" "one question stored per soft run"
for MV_K in delete-modify competing; do
  e2e_describe "($MV_K) user settings soft, a $MV_K conflict"
  mv_ask CONFLICT_KIND=$MV_K
  e2e_expect_equal "BLOCKING=yes" "$(mv_last)" "($MV_K) the last line of stdout"
done
e2e_describe "(kind) CONFLICT_KIND trivial is refused"
mv_ask CONFLICT_KIND=trivial
e2e_expect_equal "RESOLVE_FACTORY_ASK: missing input CONFLICT_KIND" "$(mv_last)" "(kind) the last line of stdout"
e2e_expect_equal "" "$(cat "$E2E_GH/calls.log")" "gh calls"
fi

# ---------------------------------------------------------------- MV-PR1
if mv_run MV-PR1; then
_flow_test_begin "factory resolve: PR mode stops with the branch-mode line before any gh call; branch mode goes on; off mode prints what it printed; an invalid context stops (MV-PR1)"
fe_new mv-pr1-branch-only
# Source: design factory_mode_in_commands "resolve.md and
# merge-conflict-resolution" (branch mode only; plan W4-5: PR mode in
# factory mode stops with `factory mode runs /flow:resolve in branch mode
# only`, no gh pr view); design-step D-05 (on prints FACTORY_MODE=on; off
# prints nothing new; anything else with a worker variable prints what it
# got and the stop line).
mv_gh
mv_seed
e2e_describe "(pr) the Phase 0 Validation fence, argument 12, valid worker context"
mv_lease
mv_in "$MV_WT" e2e_run_fence "${MV_ENV[@]}" "$E2E_ACTIVE_PLUGIN/$MV_MD" 'CONFLICT_STATE=active' 12
e2e_expect_equal "0|FACTORY_MODE=on
$MV_PRLINE|" "$E2E_RC|$E2E_OUT|$E2E_ERR" "(pr) exit status|stdout|stderr"
e2e_describe "(setup) the PR Mode Setup fence, RESOLVE_TARGET=12, valid worker context"
mv_lease
mv_in "$MV_WT" e2e_run_fence "${MV_ENV[@]}" RESOLVE_TARGET=12 "$E2E_ACTIVE_PLUGIN/$MV_MD" 'git checkout <headRefName>' 12
e2e_expect_equal "FACTORY_MODE=on
$MV_PRLINE" "$E2E_OUT" "(setup) stdout"
e2e_expect_equal 1 "$E2E_RC" "(setup) exit status"
e2e_expect_equal "" "$(cat "$E2E_GH/calls.log")" "(pr, setup) gh calls"
e2e_describe "(branch) the Validation fence, no argument, valid worker context"
mv_lease
mv_in "$MV_WT" e2e_run_fence "${MV_ENV[@]}" "$E2E_ACTIVE_PLUGIN/$MV_MD" 'CONFLICT_STATE=active' ""
e2e_expect_equal "0|FACTORY_MODE=on
### Resolve Mode
RESOLVE_TARGET=\"(none — in-progress merge mode)\"
CONFLICT_STATE=active|" "$E2E_RC|$E2E_OUT|$E2E_ERR" "(branch) exit status|stdout|stderr"
e2e_describe "(off) the Validation fence, argument 12, no worker variable"
mv_in "$MV_WT" e2e_run_fence "$E2E_ACTIVE_PLUGIN/$MV_MD" 'CONFLICT_STATE=active' 12
e2e_expect_equal "0|### Resolve Mode
RESOLVE_TARGET=12
CONFLICT_STATE=active|" "$E2E_RC|$E2E_OUT|$E2E_ERR" "(off) exit status|stdout|stderr"
e2e_describe "(off) the two new blocks with no worker variable print their one off line"
for MV_B in RESOLVE_FACTORY_ANSWER RESOLVE_FACTORY_ASK; do
  mv_in "$MV_WT" e2e_run_block "$MV_MD" "$MV_B" ""
  e2e_expect_equal "0|$MV_B: not_factory_mode|" "$E2E_RC|$E2E_OUT|$E2E_ERR" "(off) $MV_B exit status|stdout|stderr"
done
e2e_describe "(invalid) a directive that is not job 7's current one: the Validation fence, the PR Mode Setup fence and the two blocks (each block stops with exit 1, as the address blocks do)"
MV_BAD=()
for MV_V in "${MV_ENV[@]}"; do
  case "$MV_V" in FLOW_FACTORY_DIRECTIVE=*) MV_BAD+=(FLOW_FACTORY_DIRECTIVE=issue-7-j1-build-9) ;; *) MV_BAD+=("$MV_V") ;; esac
done
mv_lease
mv_in "$MV_WT" e2e_run_fence "${MV_BAD[@]}" "$E2E_ACTIVE_PLUGIN/$MV_MD" 'CONFLICT_STATE=active' 12
e2e_expect_equal "0|FACTORY_MODE=invalid
$MV_STOP" "$E2E_RC|$E2E_OUT" "(invalid) Validation exit status|stdout"
mv_in "$MV_WT" e2e_run_fence "${MV_BAD[@]}" RESOLVE_TARGET=12 "$E2E_ACTIVE_PLUGIN/$MV_MD" 'git checkout <headRefName>' 12
e2e_expect_equal "1|FACTORY_MODE=invalid
$MV_STOP" "$E2E_RC|$E2E_OUT" "(invalid) PR Mode Setup exit status|stdout"
for MV_B in RESOLVE_FACTORY_ANSWER RESOLVE_FACTORY_ASK; do
  mv_in "$MV_WT" e2e_run_block "${MV_BAD[@]}" CONFLICT_PATH=a.txt "$MV_MD" "$MV_B" ""
  e2e_expect_equal "1|FACTORY_MODE=invalid
$MV_STOP" "$E2E_RC|$E2E_OUT" "(invalid) $MV_B exit status|stdout"
done
e2e_expect_equal "" "$(mv_list)" "(invalid) questions stored for issue 7"
e2e_expect_equal "" "$(cat "$E2E_GH/calls.log")" "gh calls"
fi

# ---------------------------------------------------------------- MV-ANS3
if mv_run MV-ANS3; then
_flow_test_begin "factory resolve: each conflict region of a file has its own key, and an answer for one region is not applied to another; a delete-modify conflict has no region and its key uses the sha256 of zero bytes (MV-ANS3)"
fe_new mv-ans3-regions
# Source: references/flow-factory.md "in/conflict-answers.md" (the hunk hash
# is the sha256 of one conflict region, from its <<<<<<< line through its
# >>>>>>> line; a delete-modify conflict has no region, so HUNK_FILE is
# empty and the hash is that of zero bytes); the sha256 of zero bytes is
# the standard's e3b0c442...b855 (FIPS 180-4 test value). The region hashes
# are mv_hash's, not the block's.
mv_gh
mv_seed
e2e_describe "a second merge in another clone state: two.txt conflicting in two regions seven lines apart (different text; git joins conflicts three lines apart into one region), and gone.txt deleted on the job branch and changed on the base"
_fe_in_scratch git -C "$MV_WT" merge --abort || _e2e_result fail "aborted the first merge"
printf 'a\nb\nc\nd\ne\nf\ng\nh\ni\nj\n' > "$MV_WT/two.txt"
printf 'keep\n' > "$MV_WT/gone.txt"
{ mv_git "$MV_WT" add two.txt gone.txt && mv_git "$MV_WT" commit -q -m "two.txt and gone.txt" \
    && mv_git "$MV_WT" branch -f mv-base2 \
    && printf 'a\nB-branch\nc\nd\ne\nf\ng\nh\ni\nJ-branch\n' > "$MV_WT/two.txt" && mv_git "$MV_WT" rm -q gone.txt \
    && mv_git "$MV_WT" commit -q -am "branch side" \
    && mv_git "$MV_WT" checkout -q mv-base2 \
    && printf 'a\nB-base\nc\nd\ne\nf\ng\nh\ni\nJ-base\n' > "$MV_WT/two.txt" && printf 'keep\nchanged\n' > "$MV_WT/gone.txt" \
    && mv_git "$MV_WT" commit -q -am "base side" \
    && mv_git "$MV_WT" checkout -q feature/issue-7-x-2; } || _e2e_result fail "made the two sides"
_fe_in_scratch git -C "$MV_WT" merge -q mv-base2 >/dev/null 2>&1
e2e_expect_equal "DU gone.txt
UU two.txt" "$(mv_git "$MV_WT" status --porcelain=v1 --untracked-files=no)" "the merge stopped on two.txt (both changed) and gone.txt (deleted here, changed on the base)"
MV_TIP2=$(mv_git "$MV_WT" rev-parse MERGE_HEAD)
fe_mask_text "$MV_TIP2" '<base tip 2>'
e2e_expect_equal 2 "$(grep -c '^<<<<<<< ' "$MV_WT/two.txt")" "two.txt holds two conflict regions"
e2e_expect_equal "present 0" "$([ -f "$MV_WT/gone.txt" ] && echo present || echo absent) $({ grep -c '^<<<<<<< ' "$MV_WT/gone.txt" 2>/dev/null || true; })" "gone.txt is in the working tree (the base's text) and holds no conflict region"
mv_hunk two.txt "$E2E_DIR/hunk-two-1" 1
mv_hunk two.txt "$E2E_DIR/hunk-two-2" 2
MV_H1=$(mv_hash two.txt 1)
MV_H2=$(mv_hash two.txt 2)
fe_mask_text "$MV_H1" '<hunk hash of two.txt region 1>'
fe_mask_text "$MV_H2" '<hunk hash of two.txt region 2>'
e2e_expect_equal yes "$([ "$MV_H1" != "$MV_H2" ] && echo yes || echo no)" "the two regions hash differently"
e2e_expect_equal "1 1" "$(grep -c '^<<<<<<< ' "$E2E_DIR/hunk-two-1") $(grep -c '^<<<<<<< ' "$E2E_DIR/hunk-two-2")" "each cut holds one region"
: > "$E2E_DIR/hunk-gone"
MV_E0=e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855
printf '### two.txt base=%s hunk=%s\nchoice: keep-first-branch\n\n### gone.txt base=%s hunk=%s\nchoice: keep-deletion\n' \
  "$MV_TIP2" "$MV_H1" "$MV_TIP2" "$MV_E0" > "$MV_IO/in/conflict-answers.md"
fe_art < "$MV_IO/in/conflict-answers.md"
e2e_describe "RESOLVE_FACTORY_ANSWER for two.txt region 1, region 2, and gone.txt with an empty HUNK_FILE"
mv_block RESOLVE_FACTORY_ANSWER CONFLICT_PATH=two.txt BASE_SHA="$MV_TIP2" HUNK_FILE="$E2E_DIR/hunk-two-1"
e2e_expect_equal "0|FACTORY_MODE=on
keep-first-branch|" "$E2E_RC|$E2E_OUT|$E2E_ERR" "region 1: exit status|stdout|stderr"
mv_block RESOLVE_FACTORY_ANSWER CONFLICT_PATH=two.txt BASE_SHA="$MV_TIP2" HUNK_FILE="$E2E_DIR/hunk-two-2"
e2e_expect_equal "0|FACTORY_MODE=on
NO_ANSWER|" "$E2E_RC|$E2E_OUT|$E2E_ERR" "region 2 (the answer is region 1's): exit status|stdout|stderr"
mv_block RESOLVE_FACTORY_ANSWER CONFLICT_PATH=gone.txt BASE_SHA="$MV_TIP2" HUNK_FILE="$E2E_DIR/hunk-gone"
e2e_expect_equal "0|FACTORY_MODE=on
keep-deletion|" "$E2E_RC|$E2E_OUT|$E2E_ERR" "gone.txt, delete-modify: exit status|stdout|stderr"
e2e_expect_equal "" "$(mv_list)" "flow-question.sh list --status all --issue 7 after the three lookups"
# The question each case stores starts with that case's key: region 1 and
# region 2 of two.txt store different keys, and gone.txt's key uses the
# sha256 of zero bytes. Expected keys: the heading shape of
# references/flow-factory.md with the base tip and mv_hash's region hashes.
e2e_describe "RESOLVE_FACTORY_ASK for two.txt region 1, region 2 (semantic) and gone.txt (delete-modify, empty HUNK_FILE), one shell: each question's situation starts with its own key"
MV_KEYS=""
for MV_CASE in "two.txt|$E2E_DIR/hunk-two-1|semantic|$MV_H1" "two.txt|$E2E_DIR/hunk-two-2|semantic|$MV_H2" "gone.txt|$E2E_DIR/hunk-gone|delete-modify|$MV_E0"; do
  IFS='|' read -r MV_P MV_HF MV_K MV_HH <<< "$MV_CASE"
  E2E_FENCE_SHELLS="${MV_SHELLS%% *}" mv_block RESOLVE_FACTORY_ASK CONFLICT_PATH="$MV_P" BASE_SHA="$MV_TIP2" HUNK_FILE="$MV_HF" CONFLICT_KIND="$MV_K" \
    QUESTION_SITUATION="Both sides change $MV_P." QUESTION_TRIED="Read both sides." \
    OPTION_1=keep-branch OPTION_2=keep-base QUESTION_RISK="The other side is lost."
  e2e_expect_equal 0 "$E2E_RC" "($MV_P ${MV_HF##*/}) exit status ($E2E_ERR)"
  MV_QID=$(printf '%s\n' "$E2E_OUT" | sed -n 's/^QUESTION_ID=//p')
  fe_mask_text "$MV_QID" "<qid ${MV_HF##*/}>"
  MV_KEY=$(mv_q "$MV_QID" situation | head -n 1)
  e2e_expect_equal "### $MV_P base=$MV_TIP2 hunk=$MV_HH" "$MV_KEY" "($MV_P ${MV_HF##*/}) the stored situation's first line, the conflict's key"
  MV_KEYS="$MV_KEYS$MV_KEY
"
done
e2e_expect_equal 3 "$(printf '%s' "$MV_KEYS" | sort -u | grep -c '^### ')" "three different keys for region 1, region 2 and gone.txt"
e2e_expect_equal 1 "$(printf '%s' "$MV_KEYS" | grep -c -F -x "### gone.txt base=$MV_TIP2 hunk=e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")" "gone.txt's key uses the sha256 of zero bytes"
e2e_expect_equal 3 "$(mv_list | wc -l | tr -d ' ')" "questions stored for issue 7: one per ask"
e2e_expect_equal "" "$(cat "$E2E_GH/calls.log")" "gh calls"
fi

# ---------------------------------------------------------------- MV-SCAN1
if mv_run MV-SCAN1; then
_flow_test_begin "factory resolve: the prose sends each question place of resolve.md and the skill to the two blocks first (MV-SCAN1)"
e2e_new mv-scan1-prose
# Source: design factory_mode_in_commands "resolve.md and
# merge-conflict-resolution" (before any ask, the lookup; then the
# nonTrivial rule at resolve.md Phase 2 and Phase 3 steps 4 and 5 and at the
# skill's Strategy and Resolve Each Hunk; branch mode only).
e2e_describe "the factory sentences of resolve.md, by section, and the skill's pointer"
MV_R="$E2E_ACTIVE_PLUGIN/$MV_MD"
mv_section() { awk -v s="$1" -v e="$2" 'index($0, s) == 1 { on = 1 } on && index($0, e) == 1 { exit } on' "$MV_R"; }
e2e_expect_equal 1 "$(mv_section '### Validation' '### PR Mode Setup' | grep '^- ' | grep -c -F "$MV_PRLINE")" "Phase 0 prose names the branch-mode line"
for MV_S in '## Phase 2: PLAN|## Phase 3: CODE' '## Phase 3: CODE|## Phase 4: VERIFY'; do
  MV_T=$(mv_section "${MV_S%%|*}" "${MV_S#*|}" | grep -F 'factory mode' | grep -F 'RESOLVE_FACTORY_ANSWER' | grep -F 'RESOLVE_FACTORY_ASK')
  e2e_expect_equal yes "$([ -n "$MV_T" ] && echo yes || echo no)" "${MV_S%%|*}: a factory-mode sentence names both blocks"
done
e2e_expect_equal 1 "$(grep -c -F 'RESOLVE_FACTORY_ANSWER' "$E2E_ACTIVE_PLUGIN/$MV_SKILL")" "the skill names RESOLVE_FACTORY_ANSWER once"
e2e_expect_equal 1 "$(grep -c -F 'RESOLVE_FACTORY_ASK' "$E2E_ACTIVE_PLUGIN/$MV_SKILL")" "the skill names RESOLVE_FACTORY_ASK once"
e2e_expect_equal 1 "$(grep -c -F 'git commit -q --no-edit' "$MV_R")" "the merge commit stays git commit -q --no-edit"
e2e_describe "the HUNK_FILE input: the example cuts the N-th region with the program the scenarios use, and a delete-modify conflict's empty file and key are named"
MV_HF=$(grep -F -- '- `HUNK_FILE`:' "$MV_R")
printf 'HUNK_FILE bullet:\n%s\n' "$MV_HF" | _e2e_art
e2e_expect_equal yes "$(printf '%s' "$MV_HF" | grep -F -- "awk -v n=<N> '$MV_CUT'" >/dev/null && echo yes || echo no)" "the HUNK_FILE example is MV_CUT with n=<N>"
e2e_expect_equal no "$(printf '%s' "$MV_HF" | grep -F -- "sed -n '/^<<<<<<< /,/^>>>>>>> /p'" >/dev/null && echo yes || echo no)" "the HUNK_FILE example is not the sed range, which prints every region"
e2e_expect_equal yes "$(printf '%s' "$MV_HF" | grep -F -- 'delete-modify' >/dev/null && printf '%s' "$MV_HF" | grep -F -- 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855' >/dev/null && echo yes || echo no)" "the HUNK_FILE bullet names the delete-modify case and the zero-byte hash"
fi

# An id that names no scenario is reported in a scenario of its own, so the
# failure has an artifact to go to even when no scenario ran.
_mv_unknown=""
for _mv_id in ${MV_ONLY:-}; do
  case "$_mv_ran" in *" $_mv_id "*) ;; *) _mv_unknown="$_mv_unknown $_mv_id" ;; esac
done
if [ -n "$_mv_unknown" ]; then
  _flow_test_begin "MV_ONLY names only scenarios of this file"
  e2e_new mv-only-unknown-id
  e2e_describe "MV_ONLY='${MV_ONLY}' names ids that are not scenarios of this file:$_mv_unknown"
  for _mv_id in $_mv_unknown; do
    _e2e_result fail "MV_ONLY names $_mv_id, which is not a scenario of this file"
  done
fi
