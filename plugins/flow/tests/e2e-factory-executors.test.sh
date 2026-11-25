# shellcheck shell=bash
# flow-test: alone
# flow-test: own-part
# The interactive executor's records (bin/_flow_factory_executor.py, plan 1c
# B11): the session's mode record that flow's PreToolUse hook writes
# (hooks/scripts/tier-gate.sh, lib/tier-factory.sh), the heartbeat that
# `next --executor interactive` writes, and the engine's readers own_session
# and presence. Every session is fe_session_stub's claude-named ancestor; the
# hook runs with a PreToolUse payload below it, the way Claude Code runs it.
# The file waits past a time window (EX-H9), so it runs alone.
#
# Ways it can be wrong, written down before the checks:
#   EX-H1 the heartbeat carries another process than the session's nearest
#         claude ancestor, or not its mode, session id and P9/P14 results
#   EX11  a worker (a claude that is a live lease's child) writes a heartbeat
#   EX-H2 two sessions read each other's mode
#   EX-H3 the session is found by CLAUDE_SESSION_ID, so a session without it
#         has no mode
#   EX-H4 the variables CLAUDE_SESSION_ID or CLAUDE_CODE_SESSION_ID pick
#         another session's mode
#   EX-H5 the hook's file name or start text is not the one own_session looks
#         up; EX-H5b a person call in auto mode leaves the earlier default
#   EX-H6 a record found under the ancestor's file name is trusted without
#         its own claude_pid and claude_start
#   EX-H7 a call from a repository with no factory folder writes no record,
#         so a `cd <checkout> && next` session has no mode
#   EX-H8 a record left from an earlier call (at older than the window)
#         counts, or a later one does not
#   EX-H9 an asked call's record is refused after the 10 s window, serves a
#         second call or another command, or a record without command serves
#         an asked call
#   EX-H10 own_session takes its folder from the caller's XDG_STATE_HOME or
#         HOME instead of the probe record's sessions_root
#   EX-P1 presence holds for an ended session, an old heartbeat or a worker
#   S4    executor_can_confirm comes from the heartbeat alone, so a headless
#         pass beside a default-mode session launches a confirm item (T:66bp)
#   S5    the mode does not decide it: auto mode launches, or default parks
#   S5b   another session's heartbeat vouches for the caller's pass
#   S5w   a mode record older than the call window still gives the mode
#   S6    executor_can_confirm waits on P14, or interactive_presence ignores it
#   S7    presence holds for an old heartbeat, an ended or non-claude pid, a
#         lease's child or a stale interactive group, or fails a fresh one
#   S8    failure_needs_person reads the live tree, another directive's
#         result, or a kind a retry can change
#   S12   an approve job with a default-mode session has no row (refused)
#   S13   row 41p cannot be reached with a real executor_can_confirm
#
# Every expected value is written by hand from plan B11 or the design line
# named in each scenario; none is taken from the code under test.

{ [ -n "${REPO_ROOT:-}" ] && declare -F _flow_assert_fail >/dev/null \
    && source "$REPO_ROOT/plugins/flow/tests/lib/e2e.sh"; } || {
  printf '%s\n' "cannot load tests/lib/e2e.sh; run this file with plugins/flow/tests/run.sh" >&2
  return 1 2>/dev/null; exit 1
}
source "$REPO_ROOT/plugins/flow/tests/lib/factory-e2e.sh" || {
  printf '%s\n' "cannot load tests/lib/factory-e2e.sh" >&2
  return 1 2>/dev/null; exit 1
}

ex_run() { [ -z "${EX_ONLY:-}" ] || [ "$EX_ONLY" = "$1" ]; }

# ex_base — a scratch repository with a probe record (sessions_root the
# scratch HOME's .local/state), the factory enabled and an empty world.
ex_base() {
  e2e_repo main
  fe_record
  fe_enable
  fe_world_new flow-e2e-engine flow-e2e/scratch
  fe_gh --version 'gh version 2.101.0 (2026-09-15)'
  EX_F=$(fe_factory_dir)
  EX_HB="$EX_F/executors/interactive.json"
  EX_MODES="$E2E_HOME/.local/state/flow-factory/sessions/modes"
}
# ex_anc <session> — EX_PID and EX_START of the session's ancestor.
ex_anc() { IFS='	' read -r EX_PID EX_START < "$E2E_DIR/session-$1.pid"; }
# ex_rec_file <session> — <modes>/<claude pid>-<k>.json (plan B11: <k> the
# first 12 hex digits of the sha256 of the start text).
ex_rec_file() {
  ex_anc "$1"
  printf '%s/%s-%s.json' "$EX_MODES" "$EX_PID" "$(printf '%s' "$EX_START" | _e2e_sha256_stdin | cut -c1-12)"
}
# ex_next [stub options] <session> <mode> [NAME=value ...] — next --executor
# interactive through the shipped wrapper, below the session's ancestor.
ex_next() {
  local opts=()
  while :; do case "${1:-}" in --no-mode) opts+=("$1"); shift ;; *) break ;; esac; done
  local id="$1" mode="$2"
  shift 2
  fe_session_stub ${opts[@]+"${opts[@]}"} "$id" "$mode" env "$@" "$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh" next --executor interactive
}
# ex_hb <jq filter> — of the heartbeat record, or "none".
ex_hb() { [ -f "$EX_HB" ] || { printf none; return; }; jq -r "$1" "$EX_HB" 2>&1; }
EX_HBF='"\(.claude_pid)|\(.claude_start)|\(.session_id)|\(.permission_mode)"'
# ex_py <session> <statements> [NAME=value ...] — python below the session's
# ancestor (--no-mode, so the stub leaves the record as it is), with bin/ on
# sys.path, jobs, fexec and json imported and paths resolved.
ex_py() {
  local id="$1" code="$2"
  shift 2
  fe_session_stub --no-mode "$id" default env "$@" "$(fe_python)" -E -c "import sys
sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[1])
import json
import _flow_factory_jobs as jobs
import _flow_factory_executor as fexec
paths = jobs.resolve(create=False)
$code" "$E2E_ACTIVE_PLUGIN/bin"
}
# ex_own <session> [command] [NAME=value ...] — own_session's return value as
# JSON (without at), or None.
ex_own() {
  local id="$1" cmd="${2:-}"
  shift; [ $# -gt 0 ] && shift
  if [ -n "$cmd" ]; then
    ex_py "$id" "import os
r = fexec.own_session(paths, command=os.environ['EX_OWN_COMMAND'])
print('None' if r is None else '%s|%s|%s|%s' % (r.get('claude_pid'), r.get('session_id'), r.get('permission_mode'), r.get('command', 'no command')))" "EX_OWN_COMMAND=$cmd" "$@"
  else
    ex_py "$id" "r = fexec.own_session(paths)
print('None' if r is None else '%s|%s|%s|%s' % (r.get('claude_pid'), r.get('session_id'), r.get('permission_mode'), r.get('command', 'no command')))" "$@"
  fi
  if [ "$E2E_RC" = 0 ]; then printf '%s' "$E2E_OUT"; else printf 'exit %s: %s %s' "$E2E_RC" "$E2E_OUT" "$E2E_ERR"; fi
}
# ex_hook <session> <mode> <command> [cwd] — tier-gate with a PreToolUse
# payload (session_id <session>) below the session's ancestor.
ex_hook() {
  local p="$E2E_DIR/payload-$1.json"
  jq -cn --arg m "$2" --arg c "$3" --arg cwd "${4:-$E2E_REPO}" --arg s "$1" \
    '{session_id:$s,cwd:$cwd,permission_mode:$m,hook_event_name:"PreToolUse",tool_name:"Bash",tool_input:{command:$c}}' > "$p"
  printf 'hook tier-gate.sh below session %s, payload: %s\n' "$1" "$(cat "$p")" | fe_art
  fe_session_stub --no-mode "$1" default /bin/bash -c '"$1" < "$2"' ex-hook \
    "$E2E_ACTIVE_PLUGIN/hooks/scripts/tier-gate.sh" "$p"
}
ex_decision() { printf '%s' "$E2E_OUT" | jq -r '.hookSpecificOutput.permissionDecision // "none"' 2>/dev/null || printf none; }
# ex_seed <session> <mode> <at offset seconds> [command] — a mode record
# written by hand for the session's ancestor, at = now + offset.
ex_seed() {
  local f at
  f=$(ex_rec_file "$1")
  ex_anc "$1"
  mkdir -p "$EX_MODES" && chmod 700 "$E2E_HOME/.local/state/flow-factory" "$E2E_HOME/.local/state/flow-factory/sessions" "$EX_MODES"
  at=$("$(fe_python)" -I -c 'import sys, time; print(time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() + int(sys.argv[1]))))' "$3")
  jq -n --argjson pid "$EX_PID" --arg start "$EX_START" --arg sid "$1" --arg mode "$2" --arg at "$at" --arg cmd "${4:-}" \
    '{claude_pid: $pid, claude_start: $start, session_id: $sid, permission_mode: $mode, at: $at}
     + (if $cmd == "" then {} else {command: $cmd} end)' > "$f"
  printf 'seeded mode record %s: %s\n' "${f#"$E2E_HOME"/}" "$(jq -c . "$f")" | fe_art
}
# ex_art_records — the heartbeat and every mode record, into the artifact.
ex_art_records() {
  local f
  [ -f "$EX_HB" ] && printf 'heartbeat: %s\n' "$(jq -c . "$EX_HB")" | fe_art
  for f in "$EX_MODES"/*.json; do
    [ -f "$f" ] && printf 'mode record %s: %s\n' "${f##*/}" "$(jq -c . "$f")" | fe_art
  done
  return 0
}

# ---------------------------------------------------------------- EX-H1
if ex_run H1; then
_flow_test_begin "executor: next --executor interactive writes the heartbeat with the session's claude pid, start, session id, mode and P9/P14 results (EX-H1, EX-H3)"
fe_new ex-h1-heartbeat
# Source: plan B11 interface contract (F/executors/interactive.json:
# heartbeat_at, claude_pid, claude_start, session_id and permission_mode
# from the writer's own mode record, p9, p14 from the probe record); design
# interactive_executor L20; EX-H3 (CLAUDE_SESSION_ID unset).
ex_base
e2e_describe "session s1 in default mode, CLAUDE_SESSION_ID unset; next --executor interactive through the shipped wrapper"
ex_next s1 default -u CLAUDE_SESSION_ID
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
ex_anc s1
e2e_expect_equal "$EX_PID|$EX_START|s1|default" "$(ex_hb "$EX_HBF")" "the heartbeat's session"
e2e_expect_equal "go|go" "$(ex_hb '"\(.p9)|\(.p14)"')" "P9 and P14 as the probe record holds them (fe_record: go)"
e2e_expect_equal yes "$(ex_hb .heartbeat_at | grep -qE '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$' && echo yes || echo no)" "heartbeat_at is a UTC time"
ex_art_records
fe_session_stub_end s1
fi

# ---------------------------------------------------------------- EX11
if ex_run 11; then
_flow_test_begin "executor: a claude that is a live lease's child writes no heartbeat (EX11)"
fe_new ex11-worker-heartbeat
# Source: plan B11 step 1 (write_heartbeat refuses when its claude ancestor
# is a live lease's child); design interactive_executor L20 (a worker cannot
# register as the executor); person_channels L19 (next is refused to a
# lease's descendant before any of that).
ex_base
e2e_describe "session s1's ancestor recorded as the child of a live lease of job 7; next --executor interactive, then write_heartbeat called directly"
fe_session_stub --no-mode s1 default true
ex_anc s1
( exec sleep 120 ) < /dev/null > /dev/null 2>&1 &
EX_L=$!
_fe_register "$EX_L"
mkdir -p "$EX_F/jobs/issue-7/directives"
jq -n --argjson lp "$EX_L" --arg ls "$(_fe_lstart "$EX_L")" --argjson cp "$EX_PID" --arg cs "$EX_START" \
  '{directive: "issue-7-j1-build-1", launcher_pid: $lp, launcher_start: $ls, child_pid: $cp, child_start: $cs, revoked_at: null}' \
  > "$EX_F/jobs/issue-7/directives/issue-7-j1-build-1.lease.json"
ex_next s1 default
e2e_expect_equal 4 "$E2E_RC" "next below a lease's child: exit status"
e2e_expect_line "PERSON_ONLY_REFUSED=lease_ancestor"
e2e_expect_equal none "$(ex_hb .claude_pid)" "the heartbeat after next"
ex_py s1 "print(fexec.write_heartbeat(paths))"
e2e_expect_equal 0 "$E2E_RC" "write_heartbeat: exit status ($E2E_ERR)"
e2e_expect_line "None"
e2e_expect_equal none "$(ex_hb .claude_pid)" "the heartbeat after write_heartbeat"
fe_session_stub_end s1
fi

# ---------------------------------------------------------------- EX-H2
if ex_run H2; then
_flow_test_begin "executor: two sessions, one default and one auto, each read their own mode (EX-H2, EX-H4)"
fe_new ex-h2-two-sessions
# Source: plan B11 interface contract (a session is its nearest claude
# ancestor, never a variable); map-interactive R9; EX-H4 (the s2 stub's
# command with CLAUDE_SESSION_ID and CLAUDE_CODE_SESSION_ID set to s1).
ex_base
e2e_describe "sessions s1 (default) and s2 (auto); own_session in each; next in s1, then in s2 with both session variables naming s1"
fe_session_stub s1 default true
fe_session_stub s2 auto true
ex_anc s1; EX_P1="$EX_PID"
ex_anc s2; EX_P2="$EX_PID"
e2e_expect_equal "$EX_P1|s1|default|no command" "$(ex_own s1)" "own_session in s1"
e2e_expect_equal "$EX_P2|s2|auto|no command" "$(ex_own s2)" "own_session in s2"
ex_next s1 default
e2e_expect_equal 0 "$E2E_RC" "next in s1: exit status ($E2E_ERR)"
e2e_expect_equal "$EX_P1|s1|default" "$(ex_hb '"\(.claude_pid)|\(.session_id)|\(.permission_mode)"')" "the heartbeat after next in s1"
ex_next s2 auto CLAUDE_SESSION_ID=s1 CLAUDE_CODE_SESSION_ID=s1
e2e_expect_equal 0 "$E2E_RC" "next in s2: exit status ($E2E_ERR)"
e2e_expect_equal "$EX_P2|s2|auto" "$(ex_hb '"\(.claude_pid)|\(.session_id)|\(.permission_mode)"')" "the heartbeat after next in s2 with the variables naming s1"
ex_art_records
fe_session_stub_end s1
fe_session_stub_end s2
fi

# ---------------------------------------------------------------- EX-H5
if ex_run H5; then
_flow_test_begin "executor: the real hook's record is the one own_session reads; a person call in auto mode leaves auto (EX-H5, EX-H5b)"
fe_new ex-h5-hook-record
# Source: plan B11 test plan EX-H5 (the hook's file name and start-time text
# read by own_session) and EX-H5b (decisions O10: reject in auto after a
# default next leaves the record at auto).
ex_base
e2e_describe "session s1 with no record; the hook for next in default mode; next; the hook for reject 7 in auto mode"
fe_session_stub --no-mode s1 default true
EX_REC=$(ex_rec_file s1)
ex_anc s1
e2e_expect_equal none "$([ -f "$EX_REC" ] && echo present || echo none)" "the record before the hook"
ex_hook s1 default 'flow-factory.sh next --executor interactive'
e2e_expect_equal 0 "$E2E_RC" "the hook's exit status"
ex_next --no-mode s1 default
e2e_expect_equal 0 "$E2E_RC" "next: exit status ($E2E_ERR)"
e2e_expect_equal "$EX_PID|$EX_START|s1|default" "$(ex_hb "$EX_HBF")" "the heartbeat from the hook's record"
ex_hook s1 auto 'flow-factory.sh reject 7'
e2e_expect_equal deny "$(ex_decision)" "reject 7 in auto mode"
e2e_expect_equal "auto|no command" "$(jq -r '"\(.permission_mode)|\(.command // "no command")"' "$EX_REC" 2>&1)" "the record after reject in auto mode"
e2e_expect_equal "$EX_PID|s1|auto|no command" "$(ex_own s1)" "own_session after reject in auto mode"
ex_art_records
fe_session_stub_end s1
fi

# ---------------------------------------------------------------- EX-H7
if ex_run H7; then
_flow_test_begin "executor: a session in a repository with no factory folder that runs cd <checkout> && next gets its record, which that next reads (EX-H7)"
fe_new ex-h7-cd-next
# Source: plan B11 step 2 (the writer runs before tier-gate's in-a-factory
# check, for every payload with factory text) and B21 step 8's call form.
ex_base
( _e2e_git_env; cd "$E2E_DIR" && git init -q own ) || _flow_assert_fail "$E2E_NAME: could not make the session's repository"
e2e_describe "payload cwd a repository with no factory folder; command cd <scratch checkout> && flow-factory.sh next --executor interactive in auto mode; then that next"
fe_session_stub --no-mode s1 default true
EX_REC=$(ex_rec_file s1)
ex_anc s1
ex_hook s1 auto "cd $E2E_REPO && flow-factory.sh next --executor interactive" "$E2E_DIR/own"
e2e_expect_equal "$EX_PID|auto" "$(jq -r '"\(.claude_pid)|\(.permission_mode)"' "$EX_REC" 2>&1)" "the record in the per-user folder"
ex_next --no-mode s1 auto
e2e_expect_equal 0 "$E2E_RC" "next: exit status ($E2E_ERR)"
e2e_expect_equal "$EX_PID|$EX_START|s1|auto" "$(ex_hb "$EX_HBF")" "the heartbeat"
fe_session_stub_end s1
fi

# ---------------------------------------------------------------- EX-H6
if ex_run H6; then
_flow_test_begin "executor: a record under another ancestor's file name is not that ancestor's (EX-H6)"
fe_new ex-h6-renamed
# Source: plan B11 interface contract (the file name is a lookup key, the
# record's claude_pid and claude_start are the check).
ex_base
e2e_describe "s1's default record renamed to s2's file name; own_session in s2"
fe_session_stub s1 default true
EX_R1=$(ex_rec_file s1)
fe_session_stub --no-mode s2 default true
EX_R2=$(ex_rec_file s2)
mv "$EX_R1" "$EX_R2"
e2e_expect_equal None "$(ex_own s2)" "own_session in s2"
fe_session_stub_end s1
fe_session_stub_end s2
fi

# ---------------------------------------------------------------- EX-H8
if ex_run H8; then
_flow_test_begin "executor: own_session takes a record written at most 10 s before the caller started, or later (EX-H8)"
fe_new ex-h8-window
# Source: plan B11 interface contract (at not more than 10 seconds before
# the start of the calling engine process, one second either way; a later
# at is accepted).
ex_base
e2e_describe "session s1; a record with at 30 s ago; at now; at 5 s ahead"
fe_session_stub --no-mode s1 default true
ex_anc s1
ex_seed s1 default -30
e2e_expect_equal None "$(ex_own s1)" "a record 30 s old"
ex_seed s1 default 0
e2e_expect_equal "$EX_PID|s1|default|no command" "$(ex_own s1)" "a record written now"
ex_seed s1 auto 5
e2e_expect_equal "$EX_PID|s1|auto|no command" "$(ex_own s1)" "a record written after the caller started"
fe_session_stub_end s1
fi

# ---------------------------------------------------------------- EX-H9
if ex_run H9; then
_flow_test_begin "executor: an asked call's record serves that call once, for 900 s, and only that command (EX-H9)"
fe_new ex-h9-asked
# Source: plan B11 interface contract ("Calls tier-gate asks the person
# about": the hook records command; own_session(paths, command=...) takes
# only a record whose command equals the call's and whose at is at most
# 900 s before the caller's start, then clears command; a record without
# command gives None for an asked call). The intent is stored as
# e2e-tier-factory's TF5 stores one, so the hook's ask can show it.
ex_base
fe_job 7 needs_info
fe_py "import sys
sys.dont_write_bytecode = True
import _flow_factory_jobs as jobs
import _flow_factory_github as G
P = jobs.resolve()
with jobs.job_lock(P, 7):
    j = jobs.read_job(P, 7)
    i = G.record_job_intent(P, j, '4', 'comment', G.literal_comment('flow-e2e/scratch', 7), 'Please look.', ['issueUpdate'], False, repo='flow-e2e/scratch')
    jobs.write_job(P, j)
print(i)"
EX_ID="$E2E_OUT"
e2e_expect_equal "0 issue-7-j1-4-1" "$E2E_RC $EX_ID" "the intent id"
# The intent's sha256 covers the body file's scratch path, so it differs per
# run: it is computed here, outside the artifact (plan 2.2: sha256 over the
# argv elements joined by NUL, a NUL, then the body), and masked.
EX_SHA=$("$(fe_python)" -I -c 'import hashlib, json, os, sys
out = sys.argv[1]
argv = json.load(open(os.path.join(out, sys.argv[2] + ".json")))["argv"]
body = open(os.path.join(out, sys.argv[2] + ".body.md"), "rb").read()
print(hashlib.sha256(b"\0".join(a.encode("utf-8") for a in argv) + b"\0" + body).hexdigest())' \
  "$EX_F/jobs/issue-7/outbox" "$EX_ID")
[ -n "$EX_SHA" ] && fe_mask_text "$EX_SHA" "<intent sha256>"
e2e_describe "the hook for confirm $EX_ID in default mode (asked); 15 s later own_session for that command twice; the hook again, then own_session for another id; the hook for next, then own_session for confirm"
fe_session_stub --no-mode s1 default true
ex_anc s1
EX_REC=$(ex_rec_file s1)
ex_hook s1 default "flow-factory.sh confirm $EX_ID"
e2e_expect_equal ask "$(ex_decision)" "confirm in default mode"
e2e_expect_equal yes "$(printf '%s' "$E2E_OUT" | grep -qF "INTENT id=$EX_ID job=issue-7-j1 key=issueUpdate sha256=$EX_SHA" && echo yes || echo no)" "the ask shows the intent with the sha256 computed here"
e2e_expect_equal "default|confirm $EX_ID" "$(jq -r '"\(.permission_mode)|\(.command // "no command")"' "$EX_REC" 2>&1)" "the record of the asked call"
sleep 15
e2e_expect_equal "$EX_PID|s1|default|confirm $EX_ID" "$(ex_own s1 "confirm $EX_ID")" "own_session for the asked command, 15 s later"
e2e_expect_equal "no command" "$(jq -r '.command // "no command"' "$EX_REC" 2>&1)" "the record's command after the call"
e2e_expect_equal None "$(ex_own s1 "confirm $EX_ID")" "a second call with the same command"
ex_hook s1 default "flow-factory.sh confirm $EX_ID"
e2e_expect_equal None "$(ex_own s1 "confirm issue-7-j1-4-2")" "own_session for another id"
ex_hook s1 default 'flow-factory.sh next --executor interactive'
e2e_expect_equal None "$(ex_own s1 "confirm $EX_ID")" "a record without command, for an asked call"
ex_art_records
fe_session_stub_end s1
fi

# ---------------------------------------------------------------- EX-H10
if ex_run H10; then
_flow_test_begin "executor: own_session reads the probe record's sessions_root, never the caller's XDG_STATE_HOME or HOME (EX-H10)"
fe_new ex-h10-moved-root
# Source: plan B11 interface contract (the engine reads the probe record's
# top-level sessions_root; with none, own_session returns None).
ex_base
e2e_describe "session s2 in auto mode; a default record forged with s2's pid, start and a fresh at under \$E2E_DIR/x and under \$E2E_DIR/h/.local/state; next with XDG_STATE_HOME, then HOME moved; own_session the same way; sessions_root removed"
fe_session_stub s2 auto true
ex_anc s2
EX_K=$(printf '%s' "$EX_START" | _e2e_sha256_stdin | cut -c1-12)
EX_AT=$(date -u +%Y-%m-%dT%H:%M:%SZ)
for EX_D in "$E2E_DIR/x" "$E2E_DIR/h/.local/state"; do
  mkdir -p "$EX_D/flow-factory/sessions/modes"
  jq -n --argjson pid "$EX_PID" --arg start "$EX_START" --arg at "$EX_AT" \
    '{claude_pid: $pid, claude_start: $start, session_id: "forged", permission_mode: "default", at: $at}' \
    > "$EX_D/flow-factory/sessions/modes/$EX_PID-$EX_K.json"
done
# The moved HOME holds the same user settings, so the factory stays enabled.
mkdir -p "$E2E_DIR/h/.claude"
cp "$E2E_HOME/.claude/settings.flow.json" "$E2E_DIR/h/.claude/settings.flow.json"
ex_next s2 auto "XDG_STATE_HOME=$E2E_DIR/x"
e2e_expect_equal 0 "$E2E_RC" "next with XDG_STATE_HOME moved: exit status ($E2E_ERR)"
e2e_expect_equal "s2|auto" "$(ex_hb '"\(.session_id)|\(.permission_mode)"')" "the heartbeat with XDG_STATE_HOME moved"
ex_next s2 auto "HOME=$E2E_DIR/h"
e2e_expect_equal 0 "$E2E_RC" "next with HOME moved: exit status ($E2E_ERR)"
e2e_expect_equal "s2|auto" "$(ex_hb '"\(.session_id)|\(.permission_mode)"')" "the heartbeat with HOME moved"
fe_session_stub s2 auto true
e2e_expect_equal "$EX_PID|s2|auto|no command" "$(ex_own s2 "" "XDG_STATE_HOME=$E2E_DIR/x")" "own_session with XDG_STATE_HOME moved"
e2e_expect_equal "$EX_PID|s2|auto|no command" "$(ex_own s2 "" "HOME=$E2E_DIR/h")" "own_session with HOME moved"
jq 'del(.sessions_root)' "$EX_F/probes.json" > "$E2E_DIR/probes.t" && mv "$E2E_DIR/probes.t" "$EX_F/probes.json"
fe_session_stub s2 auto true
e2e_expect_equal None "$(ex_own s2)" "own_session with no sessions_root in the record"
fe_session_stub_end s2
fi

# ---------------------------------------------------------------- EX-P1
if ex_run P1; then
_flow_test_begin "executor: presence holds while the heartbeat's claude runs, is not a lease's child and is younger than presenceTimeoutSeconds (EX-P1)"
fe_new ex-p1-presence
# Source: plan B11 interface contract (presence: pid alive with the recorded
# start, program name claude, no live lease's child, heartbeat_at younger
# than presenceTimeoutSeconds); design interactive_executor L20 (300 s).
ex_base
e2e_describe "next in session s1; presence now; at heartbeat_at + 301 s; with presenceTimeoutSeconds 1000 at + 301 s; after the session ended"
ex_next s1 default
e2e_expect_equal 0 "$E2E_RC" "next: exit status ($E2E_ERR)"
ex_anc s1
EX_PRES='import calendar, time
hb = json.load(open(paths.fdir + "/executors/interactive.json"))
t = calendar.timegm(time.strptime(hb["heartbeat_at"], "%Y-%m-%dT%H:%M:%SZ"))
for off in (0, 301):
    r = fexec.presence(paths, t + off)
    print(off, "None" if r is None else "%s|%s" % (r["claude_pid"], r["permission_mode"]))'
ex_py s1 "$EX_PRES"
e2e_expect_line "0 $EX_PID|default"
e2e_expect_line "301 None"
fe_settings "$(jq -c '.flow.factory.presenceTimeoutSeconds = 1000' "$E2E_HOME/.claude/settings.flow.json")"
ex_py s1 "$EX_PRES"
e2e_expect_line "301 $EX_PID|default"
fe_session_stub_end s1
sleep 0.5
fe_py "import json, time
import _flow_factory_jobs as jobs
import _flow_factory_executor as fexec
print('ended', fexec.presence(jobs.resolve(create=False), time.time()))"
e2e_expect_line "ended None"
fi

# ---------------------------------------------------------------- B12 helpers
# The four 1c facts through next (plan 1c B12): executor_can_confirm read
# through launch_due in build (T:40b when false, T:66bp when true, with
# tiers.push confirm), interactive_presence through question_stored (T:67
# when true, T:67b when false), failure_needs_person through prepare's
# stage_failed (T:12 when true). Every run of next is the test entry point E
# with a seam for the 1d-1g facts only.
#
# ex_jobs_base — ex_base, plus issue 7 (and 8) in the world.
ex_jobs_base() {
  ex_base
  fe_world_issue 7 "Add a port setting" "The service needs a port setting."
  fe_world_issue 8 "Add a host setting" "The service needs a host setting."
  printf '{}\n' > "$E2E_DIR/empty.json"
}
# ex_build7 — job 7 in build, launch due (no directive, no slot held), with
# its clone, a worker stand-in that succeeds and build's first-launch prompt.
ex_build7() {
  fe_job 7 build "d['vouch_at'] = '2026-11-16T00:00:00Z'; d['build_started'] = True"
  fe_job_clone 7
  e2e_plugin_copy templates/factory/build.prompt.md 'RUN: true'
  fe_worker_says 'worker-result={"type":"result","subtype":"success","is_error":false,"num_turns":1,"total_cost_usd":0.05}'
}
# ex_tier <jq filter> — edit the user settings file.
ex_tier() { fe_settings "$(jq -c "$1" "$E2E_HOME/.claude/settings.flow.json")"; }
# ex_e [--no-mode] <session> <mode> <executor> [fixture] — E's next below the
# session's ancestor (fixture default ordinary.json).
ex_e() {
  local opts=()
  if [ "${1:-}" = --no-mode ]; then opts+=(--no-mode); shift; fi
  _fe_py_cmd fe_e "${4:-ordinary.json}" next --executor "$3" || return 1
  fe_session_stub ${opts[@]+"${opts[@]}"} "$1" "$2" "${FE_CMD[@]}"
}
# ex_rows <n> — the job's transition rows, in order.
ex_rows() { jq -r 'select(.type == "transition") | .row' "$EX_F/jobs/issue-$1/events.jsonl" 2>/dev/null | tr '\n' ' ' | sed 's/ $//'; }
# ex_last <n> <event> — the row of the job's last transition line for event.
ex_last() { jq -r --arg e "$2" 'select(.type == "transition" and .event == $e) | .row' "$EX_F/jobs/issue-$1/events.jsonl" 2>/dev/null | tail -n 1; }
ex_job() { jq -r "$2" "$EX_F/jobs/issue-$1/job.json" 2>/dev/null; }
# ex_wait_worker <directive> — wait for job 7's worker result and launcher.
ex_wait_worker() {
  local lp
  fe_wait_for 45 "[ -f '$EX_F/jobs/issue-7/results/$1.json' ]"
  lp=$(jq -r '.launcher_pid // empty' "$EX_F/jobs/issue-7/directives/$1.lease.json" 2>/dev/null)
  [ -z "$lp" ] || fe_wait_for 15 "! kill -0 $lp 2>/dev/null"
}
# ex_heartbeat <session> — the session's heartbeat, written by
# write_heartbeat below its ancestor, from a mode record written just before.
ex_heartbeat() {
  fe_session_stub "$1" "$2" true
  ex_py "$1" "print('heartbeat', fexec.write_heartbeat(paths) is not None)"
  e2e_expect_line "heartbeat True"
}
EX_QSEQ=0
# ex_question <n> — a stored question_stored event of job n, as the launcher
# stores one.
ex_question() {
  EX_QSEQ=$((EX_QSEQ + 1))
  mkdir -p "$EX_F/jobs/issue-$1/pending"
  jq -n '{event: "question_stored", args: {}, channel: "launcher",
    caller: {pid: 4242, start: "Mon Nov 16 00:00:00 2026", ancestry: [4242, 1]}, facts: {},
    raised_at: "2026-11-16T00:00:00Z"}' > "$EX_F/jobs/issue-$1/pending/$(printf '%020d' "$EX_QSEQ")-question_stored.json"
}
# ex_build8 — job 8 in build with a running worker: its current directive
# and a live lease (launcher and child a sleep of the scenario's).
ex_build8() {
  local s
  fe_job 8 build "d['vouch_at'] = '2026-11-16T00:00:00Z'; d['build_started'] = True; d['holds_slot'] = True; d['directive'] = 'issue-8-j1-build-1'"
  fe_directive issue-8-j1-build-1 "d['started_at'] = '2026-11-16T00:00:00Z'"
  ( exec sleep 300 ) < /dev/null > /dev/null 2>&1 &
  EX_W8=$!
  _fe_register "$EX_W8"
  s=$(_fe_lstart "$EX_W8")
  ex_lease8 "$EX_W8" "$s"
}
# ex_lease8 <child pid> <child start> — job 8's lease, launcher and heartbeat
# live, naming that child.
ex_lease8() {
  jq -n --argjson lp "$EX_W8" --arg ls "$(_fe_lstart "$EX_W8")" --argjson cp "$1" --arg cs "$2" --arg now "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    '{directive: "issue-8-j1-build-1", kind: "worker", host: "fe-host", launcher_pid: $lp, launcher_start: $ls,
      started_at: $now, heartbeat_at: $now, child_pid: $cp, child_pgid: $cp, child_start: $cs, revoked_at: null}' \
    > "$EX_F/jobs/issue-8/directives/issue-8-j1-build-1.lease.json"
}
# ex_presence <what> <want row> — job 8's question_stored through a headless
# pass of E whose seam gives no unbuilt fact (so no launch is decided): the
# row that applied, 67 when interactive_presence is true, 67b when false.
ex_presence() {
  ex_question 8
  fe_e "$E2E_DIR/empty.json" next --executor headless
  e2e_expect_equal 0 "$E2E_RC" "$1: next exit status ($E2E_ERR)"
  e2e_expect_equal "$2" "$(ex_last 8 question_stored)" "$1: the question_stored row"
}

# ---------------------------------------------------------------- S4
if ex_run S4; then
_flow_test_begin "executor: a headless next beside a live default-mode session parks a confirm item (T:40b), and leaves the park when the key changes (T:41b) (S4, AC9)"
fe_new ex-s4-headless-confirm
# Source: plan B12 risk row and S4; T:facts.executor_can_confirm ("False for
# the headless runner"); T:40b's guard (tier_confirm_blocking true,
# executor_can_confirm false) and its effects (waiting_operator, reason
# tier_confirm); design e2e_tests L98 ("leaves when the key changes (row
# 41b)"); T:41b's guard (park_tier_confirm true, tier_confirm_blocking
# false). The headless next runs below the default-mode session itself, so
# only the executor flag can make the fact false.
ex_jobs_base
ex_build7
ex_tier '.tiers.push = "confirm"'
e2e_describe "session s1 in default mode with a fresh heartbeat; job 7 in build, launch due, tiers.push confirm; next --executor headless below s1's ancestor; then tiers.push journal and one more headless pass"
ex_heartbeat s1 default
ex_e s1 default headless
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal 40b "$(ex_rows 7)" "rows after the headless pass"
e2e_expect_equal "waiting_operator tier_confirm null" "$(ex_job 7 '"\(.state) \(.reason) \(.directive)"')" "state, reason, directive"
ex_tier '.tiers.push = "journal"'
ex_e s1 default headless
e2e_expect_equal 0 "$E2E_RC" "next exit status after the key changed ($E2E_ERR)"
e2e_expect_equal "40b 41b" "$(ex_rows 7 | cut -d' ' -f1-2)" "rows after the key changed"
e2e_expect_equal no "$([ "$(ex_job 7 .state)" = waiting_operator ] && echo yes || echo no)" "the job left waiting_operator"
D=$(ex_job 7 .directive); [ "$D" != null ] && ex_wait_worker "$D"
fe_art_state 7
fe_session_stub_end s1
fi

# ---------------------------------------------------------------- S5
if ex_run S5; then
_flow_test_begin "executor: an interactive next parks a confirm item in auto mode (T:40b) and launches in default mode (T:66bp) (S5, AC9)"
fe_new ex-s5-auto
# Source: plan B12 S5; design e2e_tests L98; T:facts.executor_can_confirm
# ("false in auto mode"); T:40b and T:66bp's guards.
ex_jobs_base
ex_build7
ex_tier '.tiers.push = "confirm"'
e2e_describe "session s1 in auto mode; job 7 in build, launch due, tiers.push confirm; next --executor interactive below s1"
ex_e s1 auto interactive
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal "auto" "$(ex_hb .permission_mode)" "the heartbeat's mode"
e2e_expect_equal 40b "$(ex_rows 7)" "rows in auto mode"
e2e_expect_equal "waiting_operator tier_confirm" "$(ex_job 7 '"\(.state) \(.reason)"')" "state, reason"
fe_art_state 7
fe_session_stub_end s1
fe_new ex-s5-default
e2e_describe "the same in default mode"
ex_jobs_base
ex_build7
ex_tier '.tiers.push = "confirm"'
ex_e s1 default interactive
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal 66bp "$(ex_rows 7)" "rows in default mode"
e2e_expect_equal "build issue-7-j1-build-1" "$(ex_job 7 '"\(.state) \(.directive)"')" "state, directive"
ex_wait_worker issue-7-j1-build-1
fe_art_state 7
fe_session_stub_end s1
fi

# ---------------------------------------------------------------- S5b
if ex_run S5b; then
_flow_test_begin "executor: another session's heartbeat written during an auto session's pass never vouches for it (S5b, AC9)"
fe_new ex-s5b-other-session
# Source: plan B12 interface contract (the heartbeat's claude_pid and
# claude_start must be the caller's own claude ancestor; a heartbeat that
# another session rewrote between this pass's write and its read gives
# false); spec ("a heartbeat written by another session never vouches for
# the caller"); T:40b. The order is made with the global lock: s2's next
# writes its heartbeat, then waits for the lock in its first phase while s1
# writes its own default-mode heartbeat; the lock is then let go.
ex_jobs_base
ex_build7
ex_tier '.tiers.push = "confirm"'
e2e_describe "sessions s1 (default) and s2 (auto); the global lock held; s2's next --executor interactive in the background; once the heartbeat names s2, s1 writes its heartbeat; the lock let go"
fe_session_stub s1 default true
fe_session_stub s2 auto true
ex_anc s1; EX_P1="$EX_PID"
ex_anc s2; EX_P2="$EX_PID"
fe_bg lock fe_py "import os, time
import _flow_factory_jobs as jobs
p = jobs.resolve(create=False)
with jobs.global_lock(p, timeout=5):
    print('held', flush=True)
    t = time.time()
    while not os.path.exists('$E2E_DIR/release') and time.time() - t < 30:
        time.sleep(0.05)"
fe_wait_for 15 "grep -q held '$E2E_DIR/bg-lock.out'"
_fe_py_cmd fe_e ordinary.json next --executor interactive
fe_session_stub --bg s2 auto "${FE_CMD[@]}"
EX_N2="$FE_SESSION_LAST"
fe_wait_for 15 "[ \"\$(jq -r .claude_pid '$EX_HB' 2>/dev/null)\" = '$EX_P2' ]"
e2e_expect_equal "$EX_P2|auto" "$(ex_hb '"\(.claude_pid)|\(.permission_mode)"')" "the heartbeat s2's next wrote"
ex_heartbeat s1 default
e2e_expect_equal "$EX_P1|default" "$(ex_hb '"\(.claude_pid)|\(.permission_mode)"')" "the heartbeat s1 wrote while s2 waits"
: > "$E2E_DIR/release"
fe_bg_wait lock 15
fe_session_stub_wait s2 "$EX_N2"
e2e_expect_equal 0 "$E2E_RC" "s2's next exit status ($E2E_ERR)"
e2e_expect_equal 40b "$(ex_rows 7)" "rows of s2's pass"
e2e_expect_equal "waiting_operator tier_confirm null" "$(ex_job 7 '"\(.state) \(.reason) \(.directive)"')" "state, reason, directive"
fe_art_state 7
fe_session_stub_end s1
fe_session_stub_end s2
fi

# ---------------------------------------------------------------- S5w
if ex_run S5w; then
_flow_test_begin "executor: a mode record older than the call window leaves the mode unknown, so a confirm item parks (S5w, AC9)"
fe_new ex-s5w-old-record
# Source: plan B12 S5w (B11's EX-H8 inputs); B11 interface contract (with no
# command the record's at must be at most 10 s before the caller started);
# T:facts.executor_can_confirm ("false when the mode is unknown"); T:40b,
# T:66bp.
ex_jobs_base
ex_build7
ex_tier '.tiers.push = "confirm"'
e2e_describe "session s1; its default-mode record seeded with at 30 s before the next that reads it (the stub writes none); next --executor interactive below s1"
fe_session_stub --no-mode s1 default true
ex_seed s1 default -30
ex_e --no-mode s1 default interactive
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal unknown "$(ex_hb .permission_mode)" "the heartbeat's mode"
e2e_expect_equal 40b "$(ex_rows 7)" "rows with the old record"
fe_art_state 7
fe_session_stub_end s1
fe_new ex-s5w-fresh-record
e2e_describe "the same with the record's at now"
ex_jobs_base
ex_build7
ex_tier '.tiers.push = "confirm"'
fe_session_stub --no-mode s1 default true
ex_seed s1 default 0
ex_e --no-mode s1 default interactive
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal default "$(ex_hb .permission_mode)" "the heartbeat's mode"
e2e_expect_equal 66bp "$(ex_rows 7)" "rows with the fresh record"
ex_wait_worker issue-7-j1-build-1
fe_art_state 7
fe_session_stub_end s1
fi

# ---------------------------------------------------------------- S6
if ex_run S6; then
_flow_test_begin "executor: with P14 not go, a default-mode session can still confirm (T:66bp) but holds no question (T:67b) (S6)"
fe_new ex-s6-p14
# Source: plan B12 S6; design e2e_tests L89; T:facts.executor_can_confirm
# ("without the P14 condition, because confirming holds no question") and
# T:facts.interactive_presence ("The record must also say P14 passed");
# T:66bp, T:67b. Job 8 is a second job whose worker stored a question.
ex_jobs_base
fe_record "d['probes']['P14']['result'] = 'no-go'"
ex_build7
ex_build8
ex_tier '.tiers.push = "confirm" | .flow.factory.concurrency = 2'
e2e_describe "concurrency 2; P14 no-go in the probe record; session s1 in default mode; job 7 in build, launch due, tiers.push confirm; job 8 in build with a running worker; next --executor interactive below s1; then job 8's stored question in a headless pass"
ex_e s1 default interactive
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal "default|no-go" "$(ex_hb '"\(.permission_mode)|\(.p14)"')" "the heartbeat's mode and P14"
e2e_expect_equal 66bp "$(ex_rows 7)" "job 7's rows: executor_can_confirm true"
ex_wait_worker issue-7-j1-build-1
ex_presence "P14 no-go" 67b
fe_art_state 7
fe_art_state 8
fe_session_stub_end s1
fi

# ---------------------------------------------------------------- S7
if ex_run S7; then
_flow_test_begin "executor: no presence for an old heartbeat, an ended session, a process not named claude, a worker, or a stale interactive group; presence for a fresh one (S7)"
fe_new ex-s7-presence-edges
# Source: plan B12 S7 (map-seams S7); T:facts.interactive_presence (the
# claude pid alive, no lease's child, heartbeat_at younger than
# presenceTimeoutSeconds, 300; the record says P14 passed); plan B12
# interface contract (the interactive group not stale; staleness's
# interactive check: the group's claude version is the installed one);
# T:67, T:67b. Each false case is next to the true control it changes one
# input of.
ex_jobs_base
ex_build8
e2e_describe "job 8 in build with a running worker; session s1's fresh default heartbeat; then job 8's stored question in a headless pass with that heartbeat, with heartbeat_at 301 s old, 299 s old, naming a pid that has ended, naming a sleep, naming s1 while s1 is job 8's lease child, and with the interactive group stale"
ex_heartbeat s1 default
cp "$EX_HB" "$E2E_DIR/hb-fresh.json"
ex_presence "fresh heartbeat" 67
ex_ago() { "$(fe_python)" -I -c 'import sys, time; print(time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() - int(sys.argv[1]))))' "$1"; }
jq --arg t "$(ex_ago 301)" '.heartbeat_at = $t' "$E2E_DIR/hb-fresh.json" > "$EX_HB"
ex_presence "heartbeat 301 s old" 67b
jq --arg t "$(ex_ago 290)" '.heartbeat_at = $t' "$E2E_DIR/hb-fresh.json" > "$EX_HB"
ex_presence "heartbeat 290 s old" 67
EX_DEAD=$(_fe_in_scratch sh -c 'echo $$')
jq --argjson p "$EX_DEAD" '.claude_pid = $p' "$E2E_DIR/hb-fresh.json" > "$EX_HB"
ex_presence "a pid that has ended" 67b
( exec sleep 120 ) < /dev/null > /dev/null 2>&1 &
EX_SL=$!
_fe_register "$EX_SL"
jq --argjson p "$EX_SL" --arg s "$(_fe_lstart "$EX_SL")" '.claude_pid = $p | .claude_start = $s' "$E2E_DIR/hb-fresh.json" > "$EX_HB"
ex_presence "a pid whose program is not claude" 67b
cp "$E2E_DIR/hb-fresh.json" "$EX_HB"
ex_anc s1
ex_lease8 "$EX_PID" "$EX_START"
ex_presence "s1 as job 8's lease child" 67b
ex_lease8 "$EX_W8" "$(_fe_lstart "$EX_W8")"
ex_presence "the lease child back to the worker" 67
fe_record "d['groups']['interactive']['keyed_on']['claude_version'] = '2.1.300 (Claude Code)'"
ex_presence "the interactive group stale" 67b
fe_art_state 8
fe_session_stub_end s1
fe_new ex-s7-stale-confirm
# Source: plan B12 interface contract (executor_can_confirm needs the
# interactive group not stale); T:40b.
e2e_describe "the interactive group stale; session s1 in default mode; job 7 in build, launch due, tiers.push confirm; next --executor interactive below s1"
ex_jobs_base
fe_record "d['groups']['interactive']['keyed_on']['claude_version'] = '2.1.300 (Claude Code)'"
ex_build7
ex_tier '.tiers.push = "confirm"'
ex_e s1 default interactive
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal 40b "$(ex_rows 7)" "rows with the interactive group stale"
fe_art_state 7
fe_session_stub_end s1
fi

# ---------------------------------------------------------------- S8
if ex_run S8; then
_flow_test_begin "executor: prepare's failure needs a person only for bootstrap_failed, copy_refused and tree_dirty in a prepare directive's result (S8)"
# Source: plan B12 S8 and failure modes (map-seams R5: the fact reads the
# result's kind, not the live tree); T:facts.failure_needs_person; design
# step invariant 10 (it reads terminal_reason only from a result whose
# directive is kind directive, stage prepare); T:12 (needs_human, reason
# prepare_failed), T:39 (attempt + 1, relaunch), T:43x (clone config
# changed).
# ex_prep_failed <terminal reason> [directive edits] — job 7 in prepare, its
# current directive issue-7-j1-prepare-1 (an engine directive), its error
# result with that terminal_reason and the launcher's stage_failed event.
ex_prep_failed() {
  local j="$EX_F/jobs/issue-7" did=issue-7-j1-prepare-1
  fe_job 7 prepare "d['vouch_at'] = '2026-11-16T00:00:00Z'; d['directive'] = '$did'; d['holds_slot'] = True; ${3:-}"
  fe_directive "$did" "d['kind'] = 'directive'; d['session_id'] = None; d['prompt_template'] = None; d['allowed_tools'] = None; d['timeout_seconds'] = 1800; ${2:-}"
  mkdir -p "$j/results" "$j/pending"
  jq -n --arg d "$did" --arg r "$1" '{directive: $d, outcome: "error", written_at: "2026-11-16T00:00:00Z",
    event: "stage_failed", session_id: null, num_turns: null, api_error_status: null, is_error: null,
    permission_denials: null, terminal_reason: $r, charged_usd: null, charge_basis: null, total_cost_usd: null,
    since_last_usd: null}' > "$j/results/$did.json"
  jq -n --arg d "$did" '{event: "stage_failed", args: {directive: $d}, channel: "launcher",
    caller: {pid: 4242, start: "Mon Nov 16 00:00:00 2026", ancestry: [4242, 1]}, facts: {},
    raised_at: "2026-11-16T00:00:00Z"}' > "$j/pending/$(printf '%020d' 1)-stage_failed.json"
}
for EX_CASE in bootstrap_failed:12:needs_human copy_refused:12:needs_human tree_dirty:12:needs_human fetch_failed:39:prepare clone_refused:39:prepare spec_stage:39:prepare config_changed:43x:needs_human; do
  EX_K=${EX_CASE%%:*}; EX_WANT=${EX_CASE#*:}
  fe_new "ex-s8-$EX_K"
  ex_jobs_base
  case "$EX_K" in
    spec_stage)
      e2e_describe "job 7 in prepare; its current directive's record names stage spec; the result's terminal_reason bootstrap_failed"
      ex_prep_failed bootstrap_failed "d['stage'] = 'spec'" ;;
    config_changed)
      e2e_describe "job 7 in prepare with its clone, whose config changed; the result's terminal_reason fetch_failed"
      ex_prep_failed fetch_failed
      fe_job_clone 7
      _fe_in_scratch git -C "$(ex_job 7 .worktree)" config filter.fe.clean true ;;
    tree_dirty)
      e2e_describe "job 7 in prepare with its clone clean (the reset ran); the result's terminal_reason tree_dirty"
      ex_prep_failed tree_dirty
      fe_job_clone 7 ;;
    *)
      e2e_describe "job 7 in prepare; the result's terminal_reason $EX_K"
      ex_prep_failed "$EX_K" ;;
  esac
  fe_e ordinary.json next --executor headless
  e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
  e2e_expect_equal "${EX_WANT%%:*}" "$(ex_last 7 stage_failed)" "the stage_failed row"
  e2e_expect_equal "${EX_WANT#*:}" "$(ex_job 7 .state)" "state"
  [ "${EX_WANT%%:*}" = 12 ] && e2e_expect_equal prepare_failed "$(ex_job 7 .reason)" "reason"
  fe_art_state 7
done
fi

# ---------------------------------------------------------------- S12
if ex_run S12; then
_flow_test_begin "executor: in approve a default-mode session cannot confirm, so the confirm item parks and the pair is not refused (S12)"
fe_new ex-s12-approve
# Source: plan B12 S12 (map-seams R3); plan B12 interface contract (the job's
# state not approve); T:40b and T:40l (approve is in their from lists; 66bp
# and 66p, the rows with executor_can_confirm true, are not, so with it true
# no row wins and the pair is refused). In approve the one path key is
# issueUpdate, which is also the key of 40b's undo of ready, so the
# blocking-write rule moves the park to row 40l (T:40b's effect text: "a key
# that is confirm and unconfirmed for that undo parks through row 40l
# instead"); the plan's T:40b is not reachable with tiers.issueUpdate
# confirm.
ex_jobs_base
fe_job 7 approve "d['vouch_at'] = '2026-11-16T00:00:00Z'; d['build_started'] = True"
ex_tier '.tiers.issueUpdate = "confirm"'
printf '%s\n' '{"default_unbuilt": false, "unbuilt": {"*": {"automerge_enabled": true}}}' > "$E2E_DIR/approve.json"
e2e_describe "job 7 in approve, launch due, tiers.issueUpdate confirm; the seam gives automerge_enabled true and the other unbuilt facts false; session s1 in default mode; next --executor interactive below s1"
ex_e s1 default interactive "$E2E_DIR/approve.json"
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR $E2E_OUT)"
e2e_expect_no_line TRANSITION_REFUSED
e2e_expect_equal 40l "$(ex_rows 7)" "rows"
e2e_expect_equal waiting_operator "$(ex_job 7 .state)" "state"
fe_art_state 7
fe_session_stub_end s1
fi

# ---------------------------------------------------------------- S13
if ex_run S13; then
_flow_test_begin "executor: a tier-confirm park whose session can confirm resumes through row 41p, with only its 1g fact from the seam (S13)"
fe_new ex-s13-41p
# Source: plan B12 S13; decisions "Row 41p" (shown with a real
# executor_can_confirm and only its 1g fact from the seam); T:41p (park
# tier_confirm, tier_confirm_blocking true, executor_can_confirm true ->
# resume_state).
ex_jobs_base
fe_job 7 waiting_operator "d['vouch_at'] = '2026-11-16T00:00:00Z'; d['reason'] = 'tier_confirm'; d['resume_state'] = 'intake'"
ex_tier '.tiers.prCreate = "confirm"'
printf '%s\n' '{"unbuilt": {"*": {"pending_undo_ready": false}}}' > "$E2E_DIR/undo.json"
e2e_describe "job 7 in waiting_operator, reason tier_confirm, resume_state intake, tiers.prCreate confirm; the seam gives pending_undo_ready false and nothing else; session s1 in default mode; next --executor interactive below s1"
ex_e s1 default interactive "$E2E_DIR/undo.json"
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
e2e_expect_equal 41p "$(ex_last 7 sync_tick)" "the sync_tick row"
e2e_expect_equal intake "$(ex_job 7 .state)" "state"
fe_art_state 7
fe_session_stub_end s1
fi
