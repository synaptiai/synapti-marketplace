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
