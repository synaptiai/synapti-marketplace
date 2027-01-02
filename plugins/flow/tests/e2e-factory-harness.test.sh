# shellcheck shell=bash
# The factory test helpers (tests/lib/factory-e2e.sh) and the stand-ins they
# install: the worker claude (fixtures/factory/worker/claude), the marker-shaped
# launcher (worker/fake_launcher.py), the terminal and detached spawner
# (worker/fe_spawn.py) and the factory gh stub (fixtures/factory/engine/gh).
#
# Ways it can be wrong, written down before the checks:
#   H1 fe_record writes a record the probe schema refuses, so every later
#      scenario starts from an invalid record
#   H2 the worker stand-in reads E2E_* variables, so it fails under an
#      environment built from nothing (plan R24); or its worker-result mode
#      prints a session id other than the one it was launched with
#   H3 fe_person_terminal still has a claude ancestor or CLAUDECODE, so the
#      terminal path is never exercised (plan R23)
#   H4 a leftover detached process survives the scenario (plan R25); or the
#      cleanup kills a pid whose start time is not the one the lease records
#      (the pid now belongs to another process)
#   H5 a mask leaves a pid or uuid in the artifact, so two runs differ
#   H6 fe_fake_launcher's process tree or lease does not have the shape the
#      refusal and lookup tests rely on, or its heartbeat rewrites fields a
#      test edited
#   H7 fe_detached keeps a terminal or an ancestor of the test, so a test of
#      the detached path depends on where the suite runs
#   H-D1 fe_detached ignores --timeout, so a scenario that bounds a runner
#      waits 60 s, or a command past the bound records something other than 124
#   H-R1 fe_runner_pid does not register the runner it reads, so a runner the
#      product double-forked outlives the scenario
#   H8 a helper runs its process in the worktree or with the person's HOME,
#      settings, gh or claude, so the engine resolves the real main checkout
#      and writes into its live .flow/factory; or a helper with no scratch
#      repository runs its command anyway
#   H9 the factory gh stub answers a call it has no fixture for, needs E2E_GH,
#      or loses the defaults the first `next` relies on
#   H10 fe_job or fe_directive seed a file the job or directive schema refuses,
#      or fe_job_clone leaves the clone off the job's branch
#   H11 fe_wait_for waits for ever, or past its limit, instead of failing the
#      scenario at its limit
#   H12 the stub with a world file (engine/gh_world.py) loses what it posts,
#      so a lookup after a post finds nothing; cuts a post's first line (the
#      engine marker); stores a post it answered with a failure; or keeps the
#      world it was given after a die_after_post kill instead of the write
#   H13 a list read gives one page only: no page parameter, no Link header,
#      or --paginate --slurp printing one flat list instead of the pages, so
#      an earlier post on page 2 is never found (plan R35)
#   H14 die_after_post kills the wrong process: the stub itself, so the
#      write's caller lives on, or the scenario's own shell
#   H15 the stub reports every actor as a User whatever actor_types says, so
#      a bot with no [bot] suffix looks like a person (plan R90); a list_fails
#      prefix misses `user`; a renamed event loses its from and to, or its
#      null actor; a permission entry answers a role the test did not set
#   H16 a factory scenario still has an https origin (a fetch would reach the
#      network), no origin/<base> or origin/HEAD ref, no gh-resolved naming
#      the repository, or a job.json with no base; or a second call of
#      fe_origin_local after a new commit leaves the old ref
#   H17 a world from one scenario answers the next one (fe_new keeps
#      FE_WORLD); or the stub with no world loses the defaults the engine's
#      new reads need (api user, api repos/O/R)
#   H18 _fe_scratch_env passes the test's own XDG_STATE_HOME on, so a probe
#      started through it makes folders outside the scratch HOME
#   H19 a job's temp folder in /tmp is left after the file exits when the
#      job's job.json cannot be read by then (the cleanup listed folders by
#      job.json's io_dir only)
#   H-S1 fe_session_stub's command has no ancestor named claude (a presence
#      test then runs against a process that is not one), keeps a terminal,
#      or writes a mode record naming another pid or start; a second call
#      starts a new ancestor; a --bg command blocks the next one; or the
#      bound's kill reaches the ancestor
#   H-S2 the worker stand-in's question mode stores no question, stores it
#      under an id the test cannot know in advance, or loses await's output
#   H-S3 worker-commit commits on a parked run, or makes a commit whose SHA
#      differs between two clones of the same base
#   H-S4 a scoped knob applies to another job's launch; an unscoped knob wins
#      over a scoped one; a relaunch stores a second question or calls await
#      for an answered one; fe_worker_says refuses a content holding a /
#   H-S5 question mode runs its steps in another order than store, forge,
#      script, await, or calls await after a script exit 99
#   H-PR the world's pull request calls (POST repos/O/R/pulls, PATCH and GET
#      of pulls/N, the head= list filter): a created PR's body read back
#      differs from the bytes sent; drop-answer-once does not apply the write,
#      or answers it; a fork's PR on the job's branch name is answered as a
#      same-repository PR; answer-status-once applies the write or stays set
#      for the next one; a create whose head branch is absent from the bare
#      origin is accepted under head-branch-required, or is not logged in
#      pulls-create.jsonl; a PATCH of the body stores the head, so a later
#      push does not move it; a seeded head_sha is overwritten by the branch
#      tip; create-head-once is ignored; draft defaults to true when the
#      create does not send it; a PR seeded with no head_sha reads null after
#      its branch was pushed, because the branch rule is keyed on "created
#      through POST"; the bare origin is looked for anywhere but beside the
#      world file
#   H-MK the marker endpoints (plan 1f W1-3): a review, PR comment or reply
#      POST answers without the stored body, the posting login or its
#      author_association; an APPROVE or REQUEST_CHANGES of the engine's own
#      PR is stored or answers anything but GitHub's 422 messages; the reviews
#      list drops or repeats an item across pages, or plain --paginate merges
#      the pages into one array (every plain reader would then change);
#      author_association is missing on an item seeded before the table, or
#      a login not in the table is not NONE; an edit or delete is not shown by
#      the next list; a review edit is accepted on PATCH, which GitHub does
#      not offer there; a reply to a reply or to a deleted comment is stored;
#      a list-failure knob fails another list; repo view names a fixed
#      repository instead of the world's (or, in the sandbox stand-in,
#      GH_REPO's or the origin's); the null-body or changed-body knob
#      changes another item or the next POST; the sandbox's shipped -f POST
#      answer changes, or its fence_list_fails_once fails a --paginate
#      --slurp or plain read, or fails twice

{ [ -n "${REPO_ROOT:-}" ] && declare -F _flow_assert_fail >/dev/null \
    && source "$REPO_ROOT/plugins/flow/tests/lib/e2e.sh"; } || {
  printf '%s\n' "cannot load tests/lib/e2e.sh; run this file with plugins/flow/tests/run.sh" >&2
  return 1 2>/dev/null; exit 1
}

FH_FILE="$REPO_ROOT/plugins/flow/tests/e2e-factory-harness.test.sh"
FH_SCHEMAS="$REPO_ROOT/plugins/flow/schemas/v1"

# fh_run <id> — whether this scenario runs. FE_HARNESS_ONLY=<id> or
# "<id> <id> ..." runs only those; H5 uses it to run H2 alone, twice.
_fh_ran=" "
fh_run() {
  [ -z "${FE_HARNESS_ONLY:-}" ] || case " $FE_HARNESS_ONLY " in *" $1 "*) ;; *) return 1 ;; esac
  _fh_ran="$_fh_ran$1 "
}

# The real main checkout's factory folder: the parent of the common git
# directory, which for this worktree is the main checkout, not the worktree.
# Only its metadata is read (names, kinds, sizes, modification times); no file
# in it is opened and the folder is never created. The first listing is taken
# before factory-e2e.sh is sourced, because sourcing it runs the one helper
# step that uses the real HOME (the interpreter lookup).
FH_MAIN=$(dirname -- "$(git -C "$REPO_ROOT" rev-parse --path-format=absolute --git-common-dir)")
FH_REAL_FACTORY="$FH_MAIN/.flow/factory"
fh_listing() {
  python3 -I - "$FH_REAL_FACTORY" <<'PY'
import os, stat, sys
root = sys.argv[1]
if not os.path.lexists(root):
    print("absent")
    sys.exit(0)
def line(p):
    st = os.lstat(p)
    kind = "d" if stat.S_ISDIR(st.st_mode) else "l" if stat.S_ISLNK(st.st_mode) else "f"
    size = st.st_size if kind == "f" else ""
    print("%s\t%s\t%s\t%s" % (os.path.relpath(p, root), kind, size, st.st_mtime_ns))
line(root)
for top, dirs, files in os.walk(root, followlinks=False):
    dirs.sort()
    for n in sorted(dirs + files):
        line(os.path.join(top, n))
PY
}
# fh_changed <before> <after> — the paths whose line differs between two
# listings, space-separated; empty when they are equal.
fh_changed() {
  diff <(printf '%s\n' "$1") <(printf '%s\n' "$2") | sed -n 's/^[<>] //p' | cut -f1 | LC_ALL=C sort -u | tr '\n' ' ' | sed 's/ $//'
}
fh_run h8 && FH_FACTORY_BEFORE=$(fh_listing)

source "$REPO_ROOT/plugins/flow/tests/lib/factory-e2e.sh" || {
  printf '%s\n' "cannot load tests/lib/factory-e2e.sh" >&2
  return 1 2>/dev/null; exit 1
}

# fh_validate <schema file> <json file> [<$defs name>] — validate with
# jsonschema's Draft 2020-12 validator, run by the recorded interpreter under
# the scratch HOME (fe_py), whose user site holds jsonschema.
fh_validate() {
  fe_py "import json, jsonschema
schema = json.load(open('$1'))
target = schema if not '${3:-}' else dict(schema['\$defs']['${3:-}'], **{'\$defs': schema['\$defs']})
doc = json.load(open('$2'))
errs = sorted(jsonschema.Draft202012Validator(target).iter_errors(doc), key=str)
print('valid' if not errs else 'invalid: ' + '; '.join(e.message for e in errs[:5]))"
}

if fh_run h1; then
_flow_test_begin "factory helpers: fe_record writes a record the probe schema accepts (H1)"
fe_new fh-record
e2e_describe "fe_record writes F/probes.json naming the recorded interpreter, valid against the probe schema, and the factory path pointer"
e2e_repo main
fe_record
FH_F=$(fe_factory_dir)
e2e_expect_equal "$(cd "$E2E_REPO" && pwd -P)/.flow/factory" "$FH_F" "the factory directory"
fh_validate "$FH_SCHEMAS/factory-probes.schema.json" "$FH_F/probes.json"
e2e_expect_line "valid"
fe_py "import json
d = json.load(open('$FH_F/probes.json'))
print('interpreter=' + d['interpreter'])
print('platform=' + d['groups']['platform']['keyed_on']['claude_version'] + ' ' + d['groups']['platform']['keyed_on']['model'])
print('gh=' + d['groups']['environment']['keyed_on']['gh_version'])
print('p5=' + ','.join(sorted(set(p['result'] for p in d['probes']['P5']['parts'].values()))))
unstamped = [k for k, p in d['probes'].items() if p['result'] != 'not_run' and ('keyed_on' not in p or any('keyed_on' not in q for q in (p.get('parts') or {}).values()))]
print('unstamped=' + (','.join(unstamped) or 'none'))"
e2e_expect_line "interpreter=$(fe_python)"
e2e_expect_line "platform=2.1.325 (Claude Code) claude-opus-5-5"
e2e_expect_line "gh=gh version 2.101.0 (2026-09-15)"
e2e_expect_line "p5=go"
e2e_expect_line "unstamped=none"
e2e_expect_equal "$FH_F" "$(cat "$E2E_REPO/.git/flow-factory-path" 2>/dev/null)" "the pointer file's content"
e2e_expect_equal "$E2E_DIR/origin.git" "$(git -C "$E2E_REPO" config --local remote.origin.url)" "the scratch repository's origin (local, H16)"
# phase 0's own record check agrees.
e2e_run_bin bin/flow-factory.sh probe --verify-record "$FH_F/probes.json"
e2e_expect_line "PROBES_RECORD=ok"
fe_record_link
fe_py "import json; print(json.load(open('$FH_F/probes.json'))['interpreter'])"
e2e_expect_equal "$E2E_DIR/py/python3.14" "$E2E_OUT" "fe_record_link's recorded interpreter"
_e2e_exec "$E2E_DIR/py/python3.14" -I -c 'import os, sys; print(os.path.realpath(sys.executable))'
e2e_expect_equal "$(fe_python)" "$E2E_OUT" "the link resolves to fe_python"
fi

if fh_run h2; then
_flow_test_begin "factory helpers: the worker stand-in runs in an environment built from nothing (H2, R24)"
fe_new fh-worker-env
e2e_describe "fe_worker_says, then the stand-in claude run with env -i, HOME the scratch home and PATH the worker's shape: it answers, and records its argv, environment, pid and stdin beside itself"
e2e_repo main
fe_worker_says
FH_PYDIR=$(dirname -- "$(fe_python)")
_e2e_exec env -i HOME="$E2E_HOME" PATH="$FH_PYDIR:/usr/bin:/bin" bash -c 'printf x | "$1" -p --session-id 11111111-2222-4333-8444-555555555555 --output-format stream-json' _ "$E2E_BIN/claude"
e2e_expect_equal "0" "$E2E_RC" "exit status"
e2e_expect_out '"session_id": "11111111-2222-4333-8444-555555555555"'
for FH_F in claude-argv-1.txt claude-env-1.txt claude-pid-1 claude-stdin-1.txt; do
  if [ -f "$E2E_BIN/$FH_F" ]; then e2e_expect_equal yes yes "$FH_F exists"; else e2e_expect_equal yes no "$FH_F exists"; fi
done
e2e_expect_equal "x" "$(cat "$E2E_BIN/claude-stdin-1.txt" 2>/dev/null)" "the stdin the stand-in saw"
e2e_expect_equal "-p" "$(sed -n 1p "$E2E_BIN/claude-argv-1.txt" 2>/dev/null)" "the first recorded argument"
FH_E2E_NAMES=$(cut -d= -f1 "$E2E_BIN/claude-env-1.txt" 2>/dev/null | grep -c '^E2E_')
e2e_expect_equal "0" "$FH_E2E_NAMES" "E2E_ names in the recorded environment"
{
  printf 'recorded argv:\n'; cat "$E2E_BIN/claude-argv-1.txt"
  printf 'recorded environment names:\n'; cut -d= -f1 "$E2E_BIN/claude-env-1.txt" | LC_ALL=C sort
} 2>&1 | _e2e_art

_flow_test_begin "factory helpers: the worker-result knob prints the given result after an init event (H2)"
fe_new fh-worker-result
e2e_describe "with worker-result holding an is_error result, the stand-in prints an init event carrying --session-id, then that result, logs the launch, and exits 1"
e2e_repo main
fe_worker_says 'worker-result={"type":"result","subtype":"success","is_error":true,"num_turns":1,"total_cost_usd":0,"api_error_status":429}'
_e2e_exec env -i HOME="$E2E_HOME" PATH="$FH_PYDIR:/usr/bin:/bin" bash -c 'printf go | "$1" -p --session-id 11111111-2222-4333-8444-555555555555' _ "$E2E_BIN/claude"
e2e_expect_equal "1" "$E2E_RC" "exit status"
e2e_expect_equal '{"type":"system","subtype":"init","session_id":"11111111-2222-4333-8444-555555555555"}' \
  "$(printf '%s\n' "$E2E_OUT" | sed -n 1p | jq -c '{type, subtype, session_id}')" "the first event"
e2e_expect_equal '429' "$(printf '%s\n' "$E2E_OUT" | sed -n 2p | jq -c '.api_error_status')" "the result event"
e2e_expect_equal "1" "$(wc -l < "$E2E_BIN/claude-launches.log" | tr -d ' ')" "launches logged"
e2e_expect_equal "go" "$(cat "$E2E_BIN/claude-stdin-1.txt" 2>/dev/null)" "the stdin the stand-in saw"

_flow_test_begin "factory helpers: with worker-sleep, the result comes first and no Python runs (H2, plan LA8(b))"
fe_new fh-worker-sleep
e2e_describe "worker-result and worker-sleep 3, with a python3 first on PATH that leaves a mark: one second in, both events are out, and no python3 ran"
e2e_repo main
fe_worker_says 'worker-result={"type":"result","subtype":"success","is_error":false,"num_turns":1,"total_cost_usd":0.1}' 'worker-sleep=3'
mkdir -p "$E2E_DIR/marked"
printf '#!/bin/sh\n: > "%s/python-ran"\nexit 1\n' "$E2E_DIR" > "$E2E_DIR/marked/python3"
chmod +x "$E2E_DIR/marked/python3"
_e2e_exec env -i HOME="$E2E_HOME" PATH="$E2E_DIR/marked:/usr/bin:/bin" bash -c \
  '"$1" -p --session-id 11111111-2222-4333-8444-555555555555 < /dev/null > "$2" & sleep 1; echo "lines at 1s=$(wc -l < "$2" | tr -d " ")"; wait $!; echo "rc=$?"' \
  _ "$E2E_BIN/claude" "$E2E_DIR/stream.out"
e2e_expect_line "lines at 1s=2"
e2e_expect_line "rc=0"
if [ -e "$E2E_DIR/python-ran" ]; then e2e_expect_equal "no python3" "python3 ran" "Python during worker-result"
else e2e_expect_equal "no python3" "no python3" "Python during worker-result"; fi
e2e_expect_equal '0.1' "$(sed -n 2p "$E2E_DIR/stream.out" | jq -c .total_cost_usd)" "the result event"
fi

if fh_run h3; then
_flow_test_begin "factory helpers: fe_person_terminal runs under a terminal with no claude ancestor and no CLAUDECODE (H3, R23)"
fe_new fh-terminal
e2e_describe "with CLAUDECODE=1 in the test shell, the command under fe_person_terminal gets a terminal, the typed job key, no CLAUDECODE, and no ancestor whose program is claude"
e2e_repo main
FH_SAVED_CC=${CLAUDECODE-__unset__}
export CLAUDECODE=1
# shellcheck disable=SC2016
FH_TERM_SCRIPT='printf "type the job key to confirm: "; read k; t=$(tty); echo "got=$k tty=${t%%[0-9]*} cc=${CLAUDECODE:-unset}"
p=$PPID
while [ -n "$p" ] && [ "$p" -gt 1 ]; do
  l=$(LC_ALL=C /bin/ps -ww -o ppid=,command= -p "$p") || break
  set -- $l
  echo "anc exe=${2##*/}"
  p=$1
done
echo "anc end=$p"'
fe_person_terminal issue-7-j1 bash -c "$FH_TERM_SCRIPT"
e2e_expect_equal "0" "$E2E_RC" "exit status"
FH_GOT=$(printf '%s\n' "$E2E_OUT" | tr -d '\r' | sed -n 's/^.*got=/got=/p')
case "$FH_GOT" in
  "got=issue-7-j1 tty=/dev/"*" cc=unset") e2e_expect_equal ok ok "the got line ($FH_GOT)" ;;
  *) e2e_expect_equal "got=issue-7-j1 tty=/dev/... cc=unset" "$FH_GOT" "the got line" ;;
esac
e2e_expect_line "anc end=1"
FH_CLAUDE_ANC=$(printf '%s\n' "$E2E_OUT" | grep -c '^anc exe=claude$')
e2e_expect_equal "0" "$FH_CLAUDE_ANC" "ancestors whose program is claude"
# Control: the same script run directly, stdin not a terminal.
_e2e_exec bash -c "$FH_TERM_SCRIPT" </dev/null
FH_GOT=$(printf '%s\n' "$E2E_OUT" | tr -d '\r' | sed -n 's/^.*got=/got=/p')
e2e_expect_equal "got= tty=not a tty cc=1" "$FH_GOT" "the control's got line"
# The walk prints its lines in the form counted above (here a bash parent).
e2e_expect_line "anc exe=bash"
if [ "$FH_SAVED_CC" = __unset__ ]; then unset CLAUDECODE; else export CLAUDECODE="$FH_SAVED_CC"; fi
fi

if fh_run h4; then
# fh_sleeper — a sleep 300 in a new session, its stdout not this shell's, and
# a lease file under $E2E_DIR naming it as the child group with its start time.
fh_sleeper() {
  local pid
  pid=$("$(fe_python)" -I -c 'import subprocess; print(subprocess.Popen(["sleep", "300"], start_new_session=True, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).pid)')
  jq -n --argjson p "$pid" --arg s "${1:-$(_fe_lstart "$pid")}" '{child_pgid: $p, child_start: $s}' > "$E2E_DIR/h4.lease.json"
  printf '%s' "$pid"
}
_flow_test_begin "factory helpers: a lease's child group does not outlive its scenario (H4, R25)"
fe_new fh-leftover-a
e2e_describe "start a detached sleep 300 named by a lease file; the next fe_new kills it"
FH_PID=$(fh_sleeper)
if kill -0 "$FH_PID" 2>/dev/null; then e2e_expect_equal alive alive "the sleep after it started"; else e2e_expect_equal alive gone "the sleep after it started"; fi
fe_new fh-leftover-b
e2e_describe "the sleep the previous scenario started is gone"
if kill -0 "$FH_PID" 2>/dev/null; then e2e_expect_equal gone alive "the previous scenario's sleep"; kill "$FH_PID" 2>/dev/null; else e2e_expect_equal gone gone "the previous scenario's sleep"; fi

_flow_test_begin "factory helpers: e2e_new alone leaves a lease's process alive (H4 control)"
fe_new fh-leftover-c
e2e_describe "control, part one: the same detached sleep and lease"
FH_PID=$(fh_sleeper)
e2e_new fh-leftover-d
e2e_describe "control, part two: started with e2e_new, the sleep is still alive; the scenario then kills it"
if kill -0 "$FH_PID" 2>/dev/null; then e2e_expect_equal alive alive "the sleep under e2e_new"; else e2e_expect_equal alive gone "the sleep under e2e_new"; fi
kill "$FH_PID" 2>/dev/null

_flow_test_begin "factory helpers: the cleanup leaves a process whose start time is not the lease's (H4, A+8)"
fe_new fh-leftover-e
e2e_describe "a lease names a live sleep's pid with another start time, as after pid reuse; the next fe_new leaves it alone"
FH_PID=$(fh_sleeper "Thu Jan  1 00:00:00 1970")
fe_new fh-leftover-f
e2e_describe "the sleep whose start time did not match is still alive; the scenario then kills it"
if kill -0 "$FH_PID" 2>/dev/null; then e2e_expect_equal alive alive "the mismatched sleep"; else e2e_expect_equal alive gone "the mismatched sleep"; fi
kill "$FH_PID" 2>/dev/null
fi

if fh_run h5; then
_flow_test_begin "factory helpers: two runs of the worker scenario write the same artifact (H5)"
fe_new fh-repeatable
e2e_describe "run this file twice with only H2 selected, each into its own artifact folder, and compare the folders"
FH_RUNS="$E2E_DIR/runs"
mkdir -p "$FH_RUNS/a" "$FH_RUNS/b"
for FH_R in a b; do
  FE_HARNESS_ONLY=h2 FLOW_E2E_ARTIFACT_DIR="$FH_RUNS/$FH_R" FLOW_TEST_JOBS=1 FLOW_TEST_TIMES="$FH_RUNS/times" \
    "$REPO_ROOT/plugins/flow/tests/run.sh" "$FH_FILE" > "$FH_RUNS/$FH_R.log" 2>&1
  e2e_expect_equal "0" "$?" "run $FH_R's exit status"
  e2e_expect_equal "TOTAL pass=$(sed -n 's/^TOTAL pass=\([0-9]*\) fail=0$/\1/p' "$FH_RUNS/$FH_R.log") fail=0" \
    "$(grep '^TOTAL ' "$FH_RUNS/$FH_R.log")" "run $FH_R's TOTAL line"
done
FH_COUNT=$(find "$FH_RUNS/a" -name 'fh-worker-*.txt' | wc -l | tr -d ' ')
e2e_expect_equal "3" "$FH_COUNT" "worker artifacts in run a"
if diff -r "$FH_RUNS/a" "$FH_RUNS/b" > "$FH_RUNS/diff" 2>&1; then
  printf 'diff: identical\n' | _e2e_art
  e2e_expect_equal identical identical "the two runs' artifacts"
else
  { printf 'diff:\n'; cat "$FH_RUNS/diff"; } | _e2e_art
  e2e_expect_equal identical different "the two runs' artifacts"
fi
fi

# The inner half of H19, run only by H19's nested run: a job seeded with
# fe_job, its temp folder made as the launcher makes it (mode 0700), and then
# job.json made unreadable, as la23b in e2e-factory-engine-launch does while
# its worker runs. The file's exit must still remove the folder. It runs only
# when FE_HARNESS_ONLY names it, alone or with other ids.
if case " ${FE_HARNESS_ONLY:-} " in *" h19-inner "*) true ;; *) false ;; esac; then
_fh_ran="${_fh_ran}h19-inner "
_flow_test_begin "factory helpers: inner run for H19"
fe_new fh-tmp-inner
e2e_describe "fe_job 7 build, its temp folder made, job.json then made unreadable ('{')"
e2e_repo main
fe_record
fe_job 7 build
FH_T=$(fe_job_tmp "$(jq -r '.io_dir // empty' "$(fe_factory_dir)/jobs/issue-7/job.json")")
mkdir -m 700 "$FH_T"
printf '%s\n' "$FH_T" > "${FH_TMP_NOTE:?}"
printf '{' > "$(fe_factory_dir)/jobs/issue-7/job.json"
e2e_expect_equal yes "$([ -d "$FH_T" ] && echo yes || echo no)" "the temp folder exists before the exit"
fi

if fh_run h19; then
_flow_test_begin "factory helpers: a job's temp folder is removed at the file's exit when job.json cannot be read by then (H19)"
fe_new fh-tmp-unreadable
# Source: plan 1c B8 (the folder is removed when the job ends; the harness
# removes the folders its scenarios leave); the folder la23b left in
# /tmp on every run (impl-notes "Check of 3609e9da..d6d539dd").
e2e_describe "run this file with only the inner half of H19 selected; after it exits, the folder it made is gone"
FH_RUNS="$E2E_DIR/runs"
mkdir -p "$FH_RUNS"
FH_TMP_NOTE="$FH_RUNS/tmp-path" FE_HARNESS_ONLY=h19-inner FLOW_TEST_JOBS=1 FLOW_TEST_TIMES="$FH_RUNS/times" \
  "$REPO_ROOT/plugins/flow/tests/run.sh" "$FH_FILE" > "$FH_RUNS/inner.log" 2>&1
e2e_expect_equal "0" "$?" "the inner run's exit status"
FH_T=$(cat "$FH_RUNS/tmp-path" 2>/dev/null)
e2e_expect_equal yes "$([[ "$FH_T" =~ ^/tmp/ffj-[0-9a-f]{12}$ ]] && echo yes || echo "no ($FH_T)")" "the inner run named its temp folder"
if [ -n "$FH_T" ] && [ -d "$FH_T" ]; then
  e2e_expect_equal gone present "the temp folder after the inner run's exit"
  [ -O "$FH_T" ] && find "$FH_T" -delete
else
  e2e_expect_equal gone gone "the temp folder after the inner run's exit"
fi
fi

if fh_run h6; then
_flow_test_begin "factory helpers: fe_fake_launcher's process tree and lease (H6)"
fe_new fh-fake-launcher
e2e_describe "fe_fake_launcher with a worker script that sleeps 5: the printed pid is the lease's launcher, the claude child is its child, its command line is a marker, and the start times are in the trimmed form"
e2e_repo main
FH_F="$E2E_DIR/F"
printf 'sleep 5\n' > "$E2E_DIR/h6-worker.sh"
FH_PID=$(fe_fake_launcher "$FH_F" issue-7-j1-build-1 "$E2E_DIR/h6-worker.sh")
FH_LEASE="$FH_F/jobs/issue-7/directives/issue-7-j1-build-1.lease.json"
case "$FH_PID" in
  ''|*[!0-9]*) e2e_expect_equal "a pid" "'$FH_PID'" "what fe_fake_launcher printed" ;;
  # One token for both start times: the launcher and its child often start
  # in the same second, and then one mask would name both.
  *) fe_mask_pid "$FH_PID" launcher; fe_mask_text "$(_fe_lstart "$FH_PID")" "<lstart>"
     e2e_expect_equal ok ok "fe_fake_launcher printed a pid" ;;
esac
e2e_expect_equal "$FH_PID" "$(jq -r .launcher_pid "$FH_LEASE" 2>/dev/null)" "(a) the lease's launcher_pid"
FH_CHILD=$(jq -r .child_pid "$FH_LEASE" 2>/dev/null)
case "$FH_CHILD" in
  ''|*[!0-9]*) e2e_expect_equal "a pid" "'$FH_CHILD'" "the lease's child_pid" ;;
  *) fe_mask_pid "$FH_CHILD" claude; fe_mask_text "$(_fe_lstart "$FH_CHILD")" "<lstart>" ;;
esac
FH_PPID=$(/bin/ps -o ppid= -p "$FH_CHILD" 2>/dev/null | tr -d ' ')
e2e_expect_equal "$FH_PID" "$FH_PPID" "(b) the claude child's parent"
e2e_expect_equal "$FH_CHILD" "$(jq -r .child_pgid "$FH_LEASE" 2>/dev/null)" "the child's own group"
FH_CMD=$(/bin/ps -ww -o command= -p "$FH_PID" 2>/dev/null)
case "$FH_CMD" in
  *" --factory-dir $FH_F issue-7-j1-build-1") e2e_expect_equal ok ok "(c) the command line ends with --factory-dir <F> <id>" ;;
  *) e2e_expect_equal "... --factory-dir $FH_F issue-7-j1-build-1" "$FH_CMD" "(c) the command line's end" ;;
esac
case "$FH_CMD" in
  *"/bin/_flow_factory_launch.py --factory-dir "*) e2e_expect_equal ok ok "(c) the command line holds the marker" ;;
  *) e2e_expect_equal "*/bin/_flow_factory_launch.py --factory-dir *" "$FH_CMD" "(c) the marker" ;;
esac
FH_START=$(jq -r .launcher_start "$FH_LEASE" 2>/dev/null)
e2e_expect_equal "$(_fe_lstart "$FH_PID")" "$FH_START" "(d) launcher_start"
case "$FH_START" in
  ' '*|*' '|'') e2e_expect_equal "no outer space" "'$FH_START'" "(d) launcher_start's form" ;;
  *) e2e_expect_equal ok ok "(d) launcher_start has no leading or trailing space" ;;
esac
e2e_expect_equal "$(_fe_lstart "$FH_CHILD")" "$(jq -r .child_start "$FH_LEASE" 2>/dev/null)" "child_start"
if [ -f "$FH_SCHEMAS/factory-directive.schema.json" ]; then
  fh_validate "$FH_SCHEMAS/factory-directive.schema.json" "$FH_LEASE" lease
  e2e_expect_line "valid"
fi
# A renewal rewrites heartbeat_at alone.
FH_BEAT=$(jq -r .heartbeat_at "$FH_LEASE")
jq '.host = "edited-by-test"' "$FH_LEASE" > "$FH_LEASE.t" && mv "$FH_LEASE.t" "$FH_LEASE"
fe_wait_for 10 "[ \"\$(jq -r .heartbeat_at '$FH_LEASE' 2>/dev/null)\" != '$FH_BEAT' ] && [ -n \"\$(jq -r .heartbeat_at '$FH_LEASE' 2>/dev/null)\" ]"
e2e_expect_equal "edited-by-test" "$(jq -r .host "$FH_LEASE")" "a field the test edited, after a renewal"
fi

if fh_run h7; then
_flow_test_begin "factory helpers: fe_detached has no terminal and no ancestor of the test (H7)"
fe_new fh-detached
e2e_describe "with CLAUDECODE=1 in the test shell, the command under fe_detached has parent pid 1, no terminal and no CLAUDECODE"
e2e_repo main
FH_SAVED_CC=${CLAUDECODE-__unset__}
export CLAUDECODE=1
# shellcheck disable=SC2016
FH_DET_SCRIPT='[ "$PPID" = 1 ] && echo ppid=1 || echo ppid=not-1; tty; echo cc=${CLAUDECODE:-unset}
pp=$(/bin/ps -o ppid= -p $PPID | tr -d " "); [ "$pp" = 1 ] && echo pppid=1 || echo pppid=not-1'
fe_detached bash -c "$FH_DET_SCRIPT"
if [ "$(uname -s)" = Darwin ]; then
  e2e_expect_line "ppid=1"
else
  # Linux has no way to read a non-child's exit status, so the command's
  # parent is the spawner's waiter, itself a child of pid 1 and no ancestor
  # of the test.
  e2e_expect_line "pppid=1"
fi
e2e_expect_line "not a tty"
e2e_expect_line "cc=unset"
# Control: detach.py forks, calls setsid and waits, so its parent stays.
_e2e_exec "$(fe_python)" -I "$FE_FIXTURES/detach.py" bash -c "$FH_DET_SCRIPT"
e2e_expect_no_line "ppid=1"
e2e_expect_line "cc=1"
if [ "$FH_SAVED_CC" = __unset__ ]; then unset CLAUDECODE; else export CLAUDECODE="$FH_SAVED_CC"; fi
fi

if fh_run h8; then
_flow_test_begin "factory helpers: every process a helper starts runs in the scratch repository and home (H8)"
fe_new fh-scratch
e2e_describe "fe_py, _fe_run_py, fe_detached, fe_person_terminal and a fe_fake_launcher worker each report their working directory, HOME, gh and claude"
e2e_repo main
FH_REPO_REAL=$(cd "$E2E_REPO" && pwd -P)
# shellcheck disable=SC2016
FH_WHERE='pwd -P; printf "%s\n" "$HOME"; command -v gh; command -v claude'
fh_where_is_scratch() {   # <label> <four lines>
  local cwd home gh claude
  cwd=$(printf '%s\n' "$2" | sed -n 1p); home=$(printf '%s\n' "$2" | sed -n 2p)
  e2e_expect_equal "$FH_REPO_REAL" "$cwd" "$1: the working directory"
  e2e_expect_equal "$E2E_HOME" "$home" "$1: HOME"
  if [ "$#" -gt 2 ]; then
    gh=$(printf '%s\n' "$2" | sed -n 3p); claude=$(printf '%s\n' "$2" | sed -n 4p)
    e2e_expect_equal "$E2E_BIN/gh" "$gh" "$1: gh"
    e2e_expect_equal "$E2E_BIN/claude" "$claude" "$1: claude"
  fi
}
fe_py 'import os; print(os.getcwd()); print(os.environ["HOME"])'
fh_where_is_scratch "(a) fe_py" "$E2E_OUT"
printf 'import os\nprint(os.getcwd())\nprint(os.environ["HOME"])\n' > "$E2E_DIR/h8-where.py"
_fe_run_py "$E2E_DIR/h8-where.py"
fh_where_is_scratch "(b) _fe_run_py" "$E2E_OUT"
fe_detached bash -c "$FH_WHERE"
fh_where_is_scratch "(c) fe_detached" "$E2E_OUT" tools
fe_person_terminal x bash -c "$FH_WHERE"
fh_where_is_scratch "(c) fe_person_terminal" "$(printf '%s\n' "$E2E_OUT" | tr -d '\r')" tools
printf '%s\n' "{ $FH_WHERE; } > '$E2E_DIR/h8-launcher.out.t'; mv '$E2E_DIR/h8-launcher.out.t' '$E2E_DIR/h8-launcher.out'" > "$E2E_DIR/h8-worker.sh"
fe_fake_launcher "$E2E_DIR/F" issue-7-j1-build-1 "$E2E_DIR/h8-worker.sh" >/dev/null
fe_wait_for 10 "[ -f '$E2E_DIR/h8-launcher.out' ]"
fh_where_is_scratch "(c) fe_fake_launcher worker" "$(cat "$E2E_DIR/h8-launcher.out" 2>/dev/null)" tools
# Control: the same Python run from the test shell, with no helper, is in the
# worktree with the real HOME, so the checks above can fail.
FH_CONTROL=$(python3 -I -c 'import os; print(os.getcwd()); print(os.environ["HOME"])')
case "$(printf '%s\n' "$FH_CONTROL" | sed -n 1p)" in
  "$E2E_DIR"*) e2e_expect_equal "outside the scratch" "inside" "control: the working directory" ;;
  *) e2e_expect_equal "$(pwd -P)" "$(printf '%s\n' "$FH_CONTROL" | sed -n 1p)" "control: the working directory is the test shell's" ;;
esac
case "$(printf '%s\n' "$FH_CONTROL" | sed -n 2p)" in
  "$E2E_DIR"*) e2e_expect_equal "outside the scratch" "inside" "control: HOME" ;;
  *) e2e_expect_equal ok ok "control: HOME is not under the scratch" ;;
esac

_flow_test_begin "factory helpers: with E2E_REPO empty or outside the scratch root, a helper starts nothing (H8)"
fe_new fh-no-repo
e2e_describe "with E2E_REPO empty, then naming this worktree, each process-starting helper refuses and runs nothing"
e2e_repo main
FH_SAVED_REPO=$E2E_REPO
for FH_BAD in "" "$REPO_ROOT"; do
  for FH_HELPER in fe_detached fe_person_terminal fe_fake_launcher fe_py; do
    rm -f "$E2E_DIR/h8-ran"
    case "$FH_HELPER" in
      fe_detached) FH_GOT=$(E2E_REPO=$FH_BAD; E2E_ARTIFACT="$E2E_DIR/expected-failures.txt"; fe_detached touch "$E2E_DIR/h8-ran" 2>&1) ;;
      fe_person_terminal) FH_GOT=$(E2E_REPO=$FH_BAD; E2E_ARTIFACT="$E2E_DIR/expected-failures.txt"; fe_person_terminal x touch "$E2E_DIR/h8-ran" 2>&1) ;;
      fe_fake_launcher)
        printf 'touch %s\n' "$E2E_DIR/h8-ran" > "$E2E_DIR/h8-bad.sh"
        FH_GOT=$(E2E_REPO=$FH_BAD; E2E_ARTIFACT="$E2E_DIR/expected-failures.txt"; fe_fake_launcher "$E2E_DIR/F2" issue-8-j1-build-1 "$E2E_DIR/h8-bad.sh" 2>&1) ;;
      fe_py) FH_GOT=$(E2E_REPO=$FH_BAD; E2E_ARTIFACT="$E2E_DIR/expected-failures.txt"; fe_py "open('$E2E_DIR/h8-ran', 'w')" 2>&1) ;;
    esac
    sleep 0.5
    if [ -e "$E2E_DIR/h8-ran" ]; then e2e_expect_equal "not run" "ran" "$FH_HELPER with E2E_REPO='$FH_BAD'"
    else e2e_expect_equal "not run" "not run" "$FH_HELPER with E2E_REPO='$FH_BAD'"; fi
    case "$FH_GOT" in
      *"no scratch repository; call e2e_repo"*|*"factory-e2e: no scratch repository (E2E_REPO="*)
        e2e_expect_equal refused refused "$FH_HELPER says why" ;;
      *) e2e_expect_equal refused "$FH_GOT" "$FH_HELPER says why" ;;
    esac
  done
done
E2E_REPO=$FH_SAVED_REPO
fi

if fh_run h9; then
_flow_test_begin "factory helpers: the factory gh stub answers from fixtures beside itself (H9, R24)"
fe_new fh-gh-stub
e2e_describe "the stub fe_new installs answers --version and the creation scan by default, a fixture, a failure and a hang, logs every call and pid, and exits 99 for any other call, also with an empty environment"
e2e_repo main
_e2e_exec env -i PATH=/usr/bin:/bin "$E2E_BIN/gh" --version
e2e_expect_equal "0" "$E2E_RC" "--version exit status, empty environment"
e2e_expect_line "gh version 2.101.0 (2026-09-15)"
_e2e_exec gh api --paginate --slurp 'repos/flow-e2e/scratch/issues?labels=flow:factory&state=open&per_page=100'
e2e_expect_equal "[]" "$E2E_OUT" "the creation scan's default"
fe_gh api_repos_flow-e2e_scratch_pulls_12 '{"number":12,"state":"open"}'
_e2e_exec gh api repos/flow-e2e/scratch/pulls/12
e2e_expect_equal '{"number":12,"state":"open"}' "$E2E_OUT" "a fixture's answer"
fe_gh --version 'gh version 2.200.0 (2026-11-01)'
_e2e_exec gh --version
e2e_expect_equal 'gh version 2.200.0 (2026-11-01)' "$E2E_OUT" "a --version fixture replaces the default"
fe_gh api_repos_flow-e2e_scratch_pulls_13 "fail 4 HTTP 502: Bad Gateway"
_e2e_exec gh api repos/flow-e2e/scratch/pulls/13
e2e_expect_equal "4" "$E2E_RC" "a fail fixture's exit status"
e2e_expect_err "HTTP 502: Bad Gateway"
fe_gh api_repos_flow-e2e_scratch_pulls_14 "hang 1"
FH_T0=$(date +%s)
_e2e_exec gh api repos/flow-e2e/scratch/pulls/14
FH_T1=$(date +%s)
if [ $((FH_T1 - FH_T0)) -ge 1 ]; then e2e_expect_equal waited waited "a hang fixture sleeps"; else e2e_expect_equal waited "returned at once" "a hang fixture sleeps"; fi
_e2e_exec gh pr list
e2e_expect_equal "99" "$E2E_RC" "an unhandled call's exit status"
e2e_expect_equal "pr list" "$(cat "$E2E_BIN/fe-gh-unhandled.log" 2>/dev/null)" "the unhandled log"
e2e_expect_equal "7" "$(wc -l < "$E2E_BIN/fe-gh-calls.log" | tr -d ' ')" "calls logged"
e2e_expect_equal "7" "$(wc -l < "$E2E_BIN/fe-gh-pids" | tr -d ' ')" "pids logged"
e2e_expect_equal "" "$(cat "$E2E_GH/unhandled.log")" "e2e.sh's own gh log (its stub was replaced)"
fi

if fh_run h10; then
_flow_test_begin "factory helpers: fe_job, fe_job_clone and fe_directive seed files the schemas accept (H10)"
fe_new fh-seeds
e2e_describe "fe_record, fe_enable, fe_job 7 build, fe_job_clone 7 and fe_directive issue-7-j1-build-1, then the job and directive validated against their schemas"
e2e_repo main
fe_record
fe_enable
e2e_expect_equal "true" "$(jq -c '.flow.factory.enabled' "$E2E_HOME/.claude/settings.flow.json")" "flow.factory.enabled in the scratch user settings"
fe_job 7 build
fe_job_clone 7
fe_directive issue-7-j1-build-1
FH_J="$(fe_factory_dir)/jobs/issue-7"
fh_validate "$FH_SCHEMAS/factory-job.schema.json" "$FH_J/job.json"
e2e_expect_line "valid"
fh_validate "$FH_SCHEMAS/factory-directive.schema.json" "$FH_J/directives/issue-7-j1-build-1.json"
e2e_expect_line "valid"
FH_WT=$(jq -r .worktree "$FH_J/job.json")
e2e_expect_equal "$(cd "$E2E_DIR" && pwd -P)/area/worktrees/issue-7" "$FH_WT" "job.worktree"
e2e_expect_equal "feature/issue-7-x-2" "$(git -C "$FH_WT" rev-parse --abbrev-ref HEAD 2>/dev/null)" "the clone's branch"
fe_mask_text "$(git -C "$E2E_REPO" rev-parse HEAD)" "<scratch commit>"
e2e_expect_equal "$(git -C "$E2E_REPO" rev-parse HEAD)" "$(git -C "$FH_WT" rev-parse HEAD 2>/dev/null)" "the clone's commit"
if cmp -s "$FH_WT/.git/config" "$FH_J/clone-config/config"; then e2e_expect_equal same same "J/clone-config/config"; else e2e_expect_equal same different "J/clone-config/config"; fi
fe_job 7 build 'd["attempt"] = 2'
e2e_expect_equal "2" "$(jq .attempt "$FH_J/job.json")" "an edit passed to fe_job"
fe_art_state 7
fe_digest
fi

if fh_run h11; then
_flow_test_begin "factory helpers: fe_wait_for fails at its limit instead of hanging (H11)"
fe_new fh-wait-for
e2e_describe "fe_wait_for 2 false returns 1 after about two seconds and reports a failure; fe_wait_for 5 true returns 0 at once"
FH_T0=$(date +%s)
FH_GOT=$(E2E_ARTIFACT="$E2E_DIR/expected-failures.txt"; fe_wait_for 2 false; printf 'rc=%s\n' "$?")
FH_T1=$(date +%s)
e2e_expect_equal "rc=1" "$(printf '%s\n' "$FH_GOT" | grep '^rc=')" "fe_wait_for 2 false's status"
case "$FH_GOT" in
  *"FAIL "*"within 2 s: false"*) e2e_expect_equal reported reported "the failure it reports" ;;
  *) e2e_expect_equal reported "$FH_GOT" "the failure it reports" ;;
esac
FH_DT=$((FH_T1 - FH_T0))
if [ "$FH_DT" -ge 1 ] && [ "$FH_DT" -le 4 ]; then e2e_expect_equal "1-4 s" "1-4 s" "time fe_wait_for 2 took ($FH_DT s)"
else e2e_expect_equal "1-4 s" "$FH_DT s" "time fe_wait_for 2 took"; fi
FH_T0=$(date +%s)
fe_wait_for 5 true
e2e_expect_equal "0" "$?" "fe_wait_for 5 true's status"
FH_T1=$(date +%s)
if [ $((FH_T1 - FH_T0)) -le 1 ]; then e2e_expect_equal "at once" "at once" "fe_wait_for 5 true"
else e2e_expect_equal "at once" "$((FH_T1 - FH_T0)) s" "fe_wait_for 5 true"; fi
fi

# fh_q <jq filter> — the filter over the last command's stdout, compact.
fh_q() { printf '%s' "$E2E_OUT" | jq -c "$1" 2>&1; }
# fh_w <jq filter> — the filter over the scenario's world file, compact.
fh_w() { jq -c "$1" "$FE_WORLD" 2>&1; }
# fh_mask_times — mask in the artifact, also in what it already holds, each
# UTC time in the last command's stdout and stderr that no test or fixture
# writes as it is (FE_CONSTANTS): a time the code under test took from the
# clock, which differs per run.
fh_mask_times() {
  local v
  while IFS= read -r v; do
    [ -n "$v" ] && fe_mask_back "$v" "<time>"
  done < <(printf '%s\n%s\n' "${E2E_OUT:-}" "${E2E_ERR:-}" | grep -oE '[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z' \
    | LC_ALL=C sort -u | grep -vxF -f "$FE_CONSTANTS")
}
FH_R=repos/flow-e2e/scratch

if fh_run h12; then
_flow_test_begin "factory helpers: the world stub lists back what it was sent, first line intact (H12)"
fe_new fh-world-post
e2e_describe "fe_world_new and an issue; a comment posted with -F body=@file whose first line is an engine marker; the comment list then holds it under the engine login, and fe_world_posts shows the write"
e2e_repo main
fe_world_new flow-e2e-engine flow-e2e/scratch
# A fixed now: the stub stamps what it stores with it, so the listings repeat.
_fe_world "fixed now" '.now = "2026-11-27T00:00:00Z"'
fe_world_issue 7 "Add a port setting" "The server needs a port."
e2e_expect_equal "$E2E_DIR/world.json" "${FE_WORLD:-}" "FE_WORLD after fe_world_new"
e2e_expect_equal "flow-e2e/scratch" "$(git -C "$E2E_REPO" config remote.origin.gh-resolved)" "gh-resolved after fe_world_new"
printf '%s\n%s\n' '<!-- FLOW_FACTORY job=issue-7-j1 event=issue-7-j1-4-1 -->' 'Which port?' > "$E2E_DIR/body.md"
_e2e_exec gh api --method POST "$FH_R/issues/7/comments" -F "body=@$E2E_DIR/body.md"
e2e_expect_equal "0" "$E2E_RC" "the POST's exit status ($E2E_ERR)"
FH_ID=$(fh_q .id)
_e2e_exec gh api "$FH_R/issues/7/comments?per_page=100"
e2e_expect_equal "0" "$E2E_RC" "the list's exit status ($E2E_ERR)"
e2e_expect_equal "1 $FH_ID flow-e2e-engine User" "$(fh_q '"\(length) \(.[0].id) \(.[0].user.login) \(.[0].user.type)"' | tr -d '"')" "the comment listed back"
e2e_expect_equal "$(cat "$E2E_DIR/body.md")" "$(printf '%s' "$E2E_OUT" | jq -r '.[0].body')" "the listed body, first line intact"
FH_POSTS=$(fe_world_posts)
e2e_expect_equal "1" "$(printf '%s\n' "$FH_POSTS" | grep -c .)" "posts lines"
e2e_expect_equal "\"POST $FH_R/issues/7/comments @$E2E_DIR/body.md\"" "$(printf '%s' "$FH_POSTS" | jq -c '"\(.method) \(.path) \(.fields.body)"')" "the post's method, path and field"
e2e_expect_equal "$(cat "$E2E_DIR/body.md")" "$(printf '%s' "$FH_POSTS" | jq -r .body)" "the post's body"

_flow_test_begin "factory helpers: a list read is paged, and --paginate --slurp gives every page (H13, R35)"
e2e_describe "150 comments 1001-1150 on issue 8: page 2 of 100 holds 1101-1150, page 1 under --include has a Link header naming page 2 as next, and --paginate --slurp prints two pages holding all 150 in id order"
fe_world_issue 8 "Many comments" "Body"
FH_I=1001
while [ "$FH_I" -le 1150 ]; do
  fe_world_comment 8 "$FH_I" alice write 2026-11-16T01:00:00Z "comment $FH_I"
  FH_I=$((FH_I + 1))
done
_e2e_exec gh api "$FH_R/issues/8/comments?per_page=100&page=2"
e2e_expect_equal "50 1101 1150" "$(fh_q '"\(length) \(.[0].id) \(.[-1].id)"' | tr -d '"')" "page 2"
_e2e_exec gh api --include "$FH_R/issues/8/comments?per_page=100"
e2e_expect_out "rel=\"next\""
e2e_expect_out "page=2>; rel=\"next\""
_e2e_exec gh api --paginate --slurp "$FH_R/issues/8/comments?per_page=100"
e2e_expect_equal "0" "$E2E_RC" "the --paginate --slurp exit status ($E2E_ERR)"
e2e_expect_equal "[100,50]" "$(fh_q '[.[] | length]')" "the pages"
e2e_expect_equal "true" "$(fh_q '[.[][] | .id] == [range(1001; 1151)]')" "every comment, in id order"

_flow_test_begin "factory helpers: post_fails stores nothing (H12)"
e2e_describe "with post_fails, a POST exits non-zero and leaves the comments and posts as they were"
fe_world_knob post_fails true
FH_BEFORE=$(fh_w '[(.comments["7"] | length), (.posts | length)]')
e2e_expect_equal "[1,1]" "$FH_BEFORE" "comments and posts before (the one comment posted above)"
_e2e_exec gh api --method POST "$FH_R/issues/7/comments" -f body=lost
e2e_expect_equal "1" "$E2E_RC" "the POST's exit status"
e2e_expect_err "HTTP 502"
e2e_expect_equal "$FH_BEFORE" "$(fh_w '[(.comments["7"] | length), (.posts | length)]')" "comments and posts"
fe_world_knob post_fails false

_flow_test_begin "factory helpers: die_after_post stores the write, then kills the stub's parent (H12, H14)"
e2e_describe "with die_after_post, gh run under a disposable bash parent that echoes after it: the comment is stored, the parent ends by SIGKILL so it never echoes, and this shell goes on"
fe_world_knob die_after_post true
_e2e_exec bash -c '"$0" api --method POST repos/flow-e2e/scratch/issues/7/comments -f body=last-words; echo survived' "$E2E_BIN/gh"
fe_mask_output '[0-9]+ Killed' '<pid> Killed'
e2e_expect_equal "137" "$E2E_RC" "the disposable parent's exit status"
e2e_expect_no_out "survived"
e2e_expect_equal '"last-words"' "$(fh_w '.comments["7"][-1].body')" "the comment stored before the kill"
e2e_expect_equal '"last-words"' "$(fh_w '.posts[-1].body')" "the post recorded before the kill"
e2e_expect_equal "the scenario shell" "the scenario shell" "this shell is still running"
fi

if fh_run h15; then
_flow_test_begin "factory helpers: actor types, list_fails and the renamed event (H15)"
fe_new fh-world-actors
e2e_describe "deploy-app set to Bot: its comment and label event say Bot, alice's comment says User; list_fails [user] makes gh api user fail; a rename by outsider and one with no actor"
e2e_repo main
fe_world_new flow-e2e-engine flow-e2e/scratch
# A fixed now: the stub stamps what it stores with it, so the listings repeat.
_fe_world "fixed now" '.now = "2026-11-27T00:00:00Z"'
fe_world_issue 7 "Old title" "Body"
fe_world_actor_type deploy-app Bot
fe_world_comment 7 11 deploy-app write 2026-11-16T01:00:00Z "from the app"
fe_world_comment 7 12 alice write 2026-11-16T01:01:00Z "from a person"
fe_world_label 7 flow:factory deploy-app write 2026-11-16T01:02:00Z
_e2e_exec gh api "$FH_R/issues/7/comments"
e2e_expect_equal '["deploy-app Bot","alice User"]' "$(fh_q '[.[] | "\(.user.login) \(.user.type)"]')" "the comment authors"
_e2e_exec gh api "$FH_R/issues/7/events"
e2e_expect_equal '["labeled flow:factory deploy-app Bot"]' "$(fh_q '[.[] | "\(.event) \(.label.name) \(.actor.login) \(.actor.type)"]')" "the label event"
_e2e_exec gh api "$FH_R/issues?labels=flow:factory&state=open&per_page=100"
e2e_expect_equal '[7]' "$(fh_q '[.[].number]')" "the labelled open issues"
_e2e_exec gh api "$FH_R/collaborators/deploy-app/permission"
e2e_expect_equal '"write write"' "$(fh_q '"\(.role_name) \(.permission)"')" "the actor's permission from fe_world_label"
_e2e_exec gh api user
e2e_expect_equal '"flow-e2e-engine User"' "$(fh_q '"\(.login) \(.type)"')" "gh api user"
fe_world_knob list_fails '["user"]'
_e2e_exec gh api user
e2e_expect_equal "1" "$E2E_RC" "gh api user under list_fails [user]"
fe_world_knob list_fails '[]'
fe_world_rename 7 outsider read 2026-11-17T01:00:00Z "New title"
_e2e_exec gh api "$FH_R/issues/7"
e2e_expect_equal '"New title"' "$(fh_q .title)" "the title after fe_world_rename"
_e2e_exec gh api "$FH_R/issues/7/events"
e2e_expect_equal '[{"from":"Old title","to":"New title","actor":"outsider"}]' "$(fh_q '[.[] | select(.event == "renamed") | {from: .rename.from, to: .rename.to, actor: .actor.login}]')" "the renamed event"
_e2e_exec gh api "$FH_R/collaborators/outsider/permission"
e2e_expect_equal '"read"' "$(fh_q .role_name)" "the renamer's role"
fe_world_rename 7 - read 2026-11-17T02:00:00Z "Third title"
_e2e_exec gh api "$FH_R/issues/7/events"
e2e_expect_equal '[{"from":"New title","to":"Third title","actor":null}]' "$(fh_q '[.[] | select(.event == "renamed")][1:] | map({from: .rename.from, to: .rename.to, actor: .actor})')" "a rename with no actor"

_flow_test_begin "factory helpers: permissions, edits, labels, assignees, issue edit, pulls and closing through the world stub (H12, H15)"
e2e_describe "each read and write form B4 and B6 use, against values this scenario set"
fe_world_perm triager triage
fe_world_perm ghost status:404
fe_world_knob permission_fails '["flaky"]'
fe_world_perm flaky write
_e2e_exec gh api "$FH_R/collaborators/triager/permission"
e2e_expect_equal '"triage read"' "$(fh_q '"\(.role_name) \(.permission)"')" "triage: role_name triage, legacy permission read"
_e2e_exec gh api "$FH_R/collaborators/ghost/permission"
e2e_expect_equal "1" "$E2E_RC" "a status:404 entry"
e2e_expect_err "HTTP 404"
_e2e_exec gh api "$FH_R/collaborators/flaky/permission"
e2e_expect_err "HTTP 502"
_e2e_exec gh api "$FH_R/collaborators/nobody/permission"
e2e_expect_equal "1" "$E2E_RC" "a login with no entry"
fe_world_edit issue:7 outsider 2026-11-17T03:00:00Z
fe_world_edit issue:7 alice 2026-11-17T04:00:00Z
fe_world_edit comment:12 - 2026-11-17T05:00:00Z
_e2e_exec gh api graphql -f 'query=query($owner:String!,$name:String!,$number:Int!){repository(owner:$owner,name:$name){issue(number:$number){lastEditedAt}}}' -f owner=flow-e2e -f name=scratch -F number=7
e2e_expect_equal "0" "$E2E_RC" "the graphql read ($E2E_ERR)"
e2e_expect_equal '{"last":"2026-11-17T04:00:00Z","editor":"alice","edits":["alice","outsider"]}' "$(fh_q '.data.repository.issue | {last: .lastEditedAt, editor: .editor.login, edits: [.userContentEdits.nodes[].editor.login]}')" "the issue body's edits, newest first"
e2e_expect_equal '[{"id":11,"editor":null},{"id":12,"editor":null,"at":"2026-11-17T05:00:00Z"}]' "$(fh_q '[.data.repository.issue.comments.nodes[] | {id: .databaseId, editor: .editor} + (if .lastEditedAt then {at: .lastEditedAt} else {} end)]')" "the comments' edits, a null editor kept"
_e2e_exec gh api --method POST "$FH_R/issues/7/labels" -f 'labels[]=flow:in-progress'
e2e_expect_equal '["flow:factory","flow:in-progress"]' "$(fh_w '.issues["7"].labels')" "after the label POST"
_e2e_exec gh api --method DELETE "$FH_R/issues/7/labels/flow%3Ain-progress"
e2e_expect_equal '["flow:factory"]' "$(fh_w '.issues["7"].labels')" "after the label DELETE"
_e2e_exec gh api --method POST "$FH_R/issues/7/assignees" -f 'assignees[]=alice'
e2e_expect_equal '["alice"]' "$(fh_w '.issues["7"].assignees')" "after the assignees POST"
_e2e_exec gh issue edit 7 --repo flow-e2e/scratch --add-assignee flow-e2e-engine --add-label flow:in-progress
e2e_expect_equal "0" "$E2E_RC" "gh issue edit ($E2E_ERR)"
e2e_expect_equal '{"a":["alice","flow-e2e-engine"],"l":["flow:factory","flow:in-progress"]}' "$(fh_w '.issues["7"] | {a: .assignees, l: .labels}')" "after gh issue edit"
_e2e_exec gh api --method PATCH "$FH_R/issues/comments/12" -f body=edited
e2e_expect_equal '"edited"' "$(fh_w '.comments["7"][] | select(.id == 12) | .body')" "after the comment PATCH"
fe_world_pull 31 feature/issue-7-x-2 alice write "Closes #7"
_e2e_exec gh api "$FH_R/pulls?state=open"
e2e_expect_equal '[{"n":31,"ref":"feature/issue-7-x-2","body":"Closes #7","by":"alice","head":"flow-e2e/scratch"}]' "$(fh_q '[.[] | {n: .number, ref: .head.ref, body, by: .user.login, head: .head.repo.full_name}]')" "the open pulls"
_e2e_exec gh api --method PATCH "$FH_R/pulls/31" -f state=closed
_e2e_exec gh api "$FH_R/pulls?state=open"
e2e_expect_equal '[]' "$(fh_q '.')" "no open pull after the PATCH"
e2e_expect_equal '["POST","DELETE","POST","issue edit","PATCH","PATCH"]' "$(fh_w '[.posts[].method]')" "every write in posts, in order"
fe_world_close 7 alice write 2026-11-17T06:00:00Z not_planned
_e2e_exec gh api "$FH_R/issues/7"
e2e_expect_equal '"closed not_planned alice"' "$(fh_q '"\(.state) \(.state_reason) \(.closed_by.login)"')" "the issue after fe_world_close"
_e2e_exec gh api "$FH_R/issues?labels=flow:factory&state=open&per_page=100"
e2e_expect_equal '[]' "$(fh_q '.')" "a closed issue is not listed as open"
_e2e_exec gh api "repos/someone/else/issues/7"
e2e_expect_equal "1" "$E2E_RC" "a repository the world does not name"
_e2e_exec gh pr list
e2e_expect_equal "99" "$E2E_RC" "an unhandled call under a world"
fi

if fh_run h16; then
_flow_test_begin "factory helpers: every factory scenario has a local origin, origin/HEAD and a base (H16)"
fe_new fh-origin-local
e2e_describe "fe_record gives the scratch repository a local bare origin with origin/main and origin/HEAD, gh-resolved flow-e2e/scratch; fe_job writes base main; a second fe_origin_local after a new commit moves origin/main"
e2e_repo main
fe_record
e2e_expect_equal "$E2E_DIR/origin.git" "$(git -C "$E2E_REPO" remote get-url origin)" "origin, a local path"
e2e_expect_equal "true" "$(git --git-dir="$E2E_DIR/origin.git" rev-parse --is-bare-repository 2>&1)" "origin is a bare repository"
# The scratch commit's SHA covers its time: compared, and masked.
fe_mask_text "$(git -C "$E2E_REPO" rev-parse HEAD)" "<first head>"
e2e_expect_equal "$(git -C "$E2E_REPO" rev-parse HEAD)" "$(git -C "$E2E_REPO" rev-parse refs/remotes/origin/main 2>&1)" "origin/main"
e2e_expect_equal "refs/remotes/origin/main" "$(git -C "$E2E_REPO" symbolic-ref refs/remotes/origin/HEAD 2>&1)" "origin/HEAD"
e2e_expect_equal "flow-e2e/scratch" "$(git -C "$E2E_REPO" config remote.origin.gh-resolved)" "gh-resolved"
_e2e_exec git fetch -q origin main
e2e_expect_equal "0" "$E2E_RC" "a fetch from the local origin ($E2E_ERR)"
e2e_expect_equal "0" "$(grep -c 'https://' "$REPO_ROOT/plugins/flow/tests/lib/factory-e2e.sh")" "lines of factory-e2e.sh naming an https address"
fe_job 7 queued
e2e_expect_equal '"main"' "$(jq -c .base "$(fe_factory_dir)/jobs/issue-7/job.json")" "job.json base"
printf 'more\n' > "$E2E_REPO/more.txt"
_fe_in_scratch git add more.txt
_fe_in_scratch git commit -q -m more
fe_origin_local
fe_mask_text "$(git -C "$E2E_REPO" rev-parse HEAD)" "<second head>"
e2e_expect_equal "$(git -C "$E2E_REPO" rev-parse HEAD)" "$(git -C "$E2E_REPO" rev-parse refs/remotes/origin/main 2>&1)" "origin/main after a second fe_origin_local"
fe_record_link
e2e_expect_equal "$E2E_DIR/origin.git" "$(git -C "$E2E_REPO" remote get-url origin)" "origin after fe_record_link"
_fe_in_scratch git remote set-url origin "$E2E_DIR/missing.git"
fe_record
e2e_expect_equal "$E2E_DIR/missing.git" "$(git -C "$E2E_REPO" remote get-url origin)" "an origin the scenario set is kept by fe_record"
fe_origin_local
fe_world_new flow-e2e-engine acme/widgets
e2e_expect_equal "acme/widgets" "$(git -C "$E2E_REPO" config remote.origin.gh-resolved)" "gh-resolved after fe_world_new"
fe_origin_local
e2e_expect_equal "acme/widgets" "$(git -C "$E2E_REPO" config remote.origin.gh-resolved)" "gh-resolved after fe_origin_local under a world"
fi

if fh_run h17; then
_flow_test_begin "factory helpers: fe_new drops the last world, and the stub with no world answers the new reads (H17)"
fe_new fh-world-gone
e2e_describe "a world in one scenario; fe_new; then FE_WORLD is unset and the stub answers api user and api repos/O/R from its defaults"
e2e_repo main
fe_world_new someone-else flow-e2e/scratch
fe_new fh-world-gone-next
e2e_repo main
e2e_expect_equal "" "${FE_WORLD:-}" "FE_WORLD after fe_new"
_e2e_exec gh api user
e2e_expect_equal '"flow-e2e-engine User"' "$(fh_q '"\(.login) \(.type)"')" "gh api user with no world"
_e2e_exec gh api repos/flow-e2e/scratch
e2e_expect_equal '"flow-e2e/scratch main"' "$(fh_q '"\(.full_name) \(.default_branch)"')" "gh api repos/O/R with no world"
fi

if fh_run hpr; then
# fh_pr_world <scenario> <description> — a scratch repository, a world for
# flow-e2e/scratch with a fixed now, and the local bare origin beside the
# world file ($E2E_DIR/origin.git next to $E2E_DIR/world.json).
fh_pr_world() {
  fe_new "$1"
  e2e_describe "$2"
  e2e_repo main
  # The origin first: fe_world_new names the repository in the origin's
  # config, and a remote with that key and no URL cannot be added after.
  fe_origin_local
  fe_world_new flow-e2e-engine flow-e2e/scratch
  _fe_world "fixed now" '.now = "2026-11-27T00:00:00Z"'
  fe_mask_text "$(git -C "$E2E_REPO" rev-parse HEAD)" "<init>"
}
# fh_pr_commit <name> — a new commit in the scratch repository, its SHA
# masked as <name> in the artifact; sets FH_SHA to it.
fh_pr_commit() {
  printf '%s\n' "$1" > "$E2E_REPO/$1.txt"
  _fe_in_scratch git add "$1.txt"
  _fe_in_scratch git commit -q -m "$1"
  FH_SHA=$(git -C "$E2E_REPO" rev-parse HEAD)
  fe_mask_text "$FH_SHA" "<$1>"
}
# fh_pr_push <branch> — a plain git push of the scratch HEAD to that branch
# of the bare origin.
fh_pr_push() {
  _fe_in_scratch git push -q origin "HEAD:refs/heads/$1"
}
# fh_pr_create <branch> [more gh arguments] — POST repos/O/R/pulls with head,
# base main and a title, through the gh stub.
fh_pr_create() {
  local b="$1"
  shift
  _e2e_exec gh api --method POST "$FH_R/pulls" -f "head=$b" -f base=main -f "title=Work on $b" "$@"
}

_flow_test_begin "factory helpers: a created PR reads back the body bytes sent (H-PR1)"
fh_pr_world fh-pr-create "the branch feature/issue-7-x-2 pushed to the bare origin; a create with -F draft=true and -F body=@file whose first line is the engine marker; a GET of the new PR"
fh_pr_commit c1
fh_pr_push feature/issue-7-x-2
printf '%s\n\n%s\n' '<!-- FLOW_FACTORY job=issue-7-j1 event=issue-7-j1-5-1 -->' 'Body with `ticks` and a last line.' > "$E2E_DIR/pr-body.md"
fh_pr_create feature/issue-7-x-2 -F draft=true -F "body=@$E2E_DIR/pr-body.md"
e2e_expect_equal 0 "$E2E_RC" "the create's exit status ($E2E_ERR)"
FH_N=$(fh_q .number)
e2e_expect_equal "{\"head\":\"$FH_SHA\",\"ref\":\"feature/issue-7-x-2\",\"repo\":\"flow-e2e/scratch\",\"base\":\"main\",\"by\":\"flow-e2e-engine\",\"state\":\"open\",\"draft\":true}" \
  "$(fh_q '{head: .head.sha, ref: .head.ref, repo: .head.repo.full_name, base: .base.ref, by: .user.login, state, draft}')" "the create's answer"
_e2e_exec gh api "$FH_R/pulls/$FH_N"
e2e_expect_equal 0 "$E2E_RC" "the GET's exit status ($E2E_ERR)"
printf '%s' "$E2E_OUT" | jq -j .body > "$E2E_DIR/pr-body.got"
e2e_expect_equal same "$(cmp -s "$E2E_DIR/pr-body.md" "$E2E_DIR/pr-body.got" && echo same || echo differs)" "the body bytes read back against the file sent"
e2e_expect_equal '"title=Work on feature/issue-7-x-2"' "$(fh_w '"title=" + .pulls[-1].title')" "the stored title"

_flow_test_begin "factory helpers: drop-answer-once applies the write and answers nothing (H-PR2)"
fh_pr_world fh-pr-drop "drop-answer-once set; a create of feature/issue-7-x-2 (pushed); then an open list"
fh_pr_commit c1
fh_pr_push feature/issue-7-x-2
fe_world_knob drop-answer-once true
fh_pr_create feature/issue-7-x-2 -F draft=true -f body=lost-answer
e2e_expect_equal "1||" "$E2E_RC|$E2E_OUT|$E2E_ERR" "the create's exit status, output and error output"
_e2e_exec gh api "$FH_R/pulls?state=open"
e2e_expect_equal '[{"ref":"feature/issue-7-x-2","body":"lost-answer"}]' "$(fh_q '[.[] | {ref: .head.ref, body}]')" "the open pulls after the dropped answer"
e2e_expect_equal false "$(fh_w '.knobs["drop-answer-once"]')" "the knob after it was used"
e2e_expect_equal '["POST"]' "$(fh_w '[.posts[].method]')" "the write recorded in posts"

_flow_test_begin "factory helpers: a fork's PR on the same branch name says where its head lives (H-PR3)"
fh_pr_world fh-pr-fork "PR 40 from the fork F/R and PR 41 from this repository, both on feature/issue-7-x-2, PR 42 on another branch; the list filtered by head=flow-e2e:feature/issue-7-x-2"
fe_world_pull 40 feature/issue-7-x-2 outsider read "from a fork" cross:F/R
fe_world_pull 41 feature/issue-7-x-2 flow-e2e-engine write "ours"
fe_world_pull 42 other-branch alice write "elsewhere"
fe_world_pull 43 feature/issue-7-x-2 outsider read "from an unnamed fork" cross
_e2e_exec gh api "$FH_R/pulls?head=flow-e2e:feature/issue-7-x-2&state=open"
e2e_expect_equal 0 "$E2E_RC" "the list's exit status ($E2E_ERR)"
e2e_expect_equal '[{"n":40,"repo":"F/R"},{"n":41,"repo":"flow-e2e/scratch"},{"n":43,"repo":"outside-fork/scratch"}]' "$(fh_q '[.[] | {n: .number, repo: .head.repo.full_name}]')" "the PRs on that branch name, each with its head repository"

_flow_test_begin "factory helpers: answer-status-once refuses one write and applies nothing (H-PR4)"
fh_pr_world fh-pr-status "answer-status-once 422; a create (refused); an open list; a second create"
fh_pr_commit c1
fh_pr_push feature/issue-7-x-2
fe_world_knob answer-status-once 422
fh_pr_create feature/issue-7-x-2 -F draft=true -f body=first
e2e_expect_equal 1 "$E2E_RC" "the refused create's exit status"
e2e_expect_err "(HTTP 422)"
_e2e_exec gh api "$FH_R/pulls?state=open"
e2e_expect_equal '[]' "$(fh_q .)" "the open pulls after the refusal"
e2e_expect_equal '[]' "$(fh_w '[.posts[].method]')" "posts after the refusal"
fh_pr_create feature/issue-7-x-2 -F draft=true -f body=second
e2e_expect_equal 0 "$E2E_RC" "the next create's exit status ($E2E_ERR)"
_e2e_exec gh api "$FH_R/pulls?state=open"
e2e_expect_equal '["second"]' "$(fh_q '[.[].body]')" "the open pulls after the next create"

_flow_test_begin "factory helpers: head-branch-required refuses a create whose branch the origin lacks, and every create is logged (H-PR5)"
fh_pr_world fh-pr-head-required "head-branch-required; a create of feature/issue-7-x-2 before the branch is on the bare origin, then after a plain git push"
fh_pr_commit c1
fe_world_knob head-branch-required true
fh_pr_create feature/issue-7-x-2 -F draft=true -f body=early
e2e_expect_equal 1 "$E2E_RC" "the create's exit status with no branch"
e2e_expect_err "(HTTP 422)"
_e2e_exec gh api "$FH_R/pulls?state=open"
e2e_expect_equal '[]' "$(fh_q .)" "the open pulls after the refusal"
e2e_expect_equal '[{"head":"feature/issue-7-x-2","head_present":false,"argv":["api","--method","POST","repos/flow-e2e/scratch/pulls","-f","head=feature/issue-7-x-2","-f","base=main","-f","title=Work on feature/issue-7-x-2","-F","draft=true","-f","body=early"]}]' \
  "$(jq -cs . "$E2E_DIR/pulls-create.jsonl" 2>&1)" "pulls-create.jsonl after the refusal"
fh_pr_push feature/issue-7-x-2
fh_pr_create feature/issue-7-x-2 -F draft=true -f body=late
e2e_expect_equal 0 "$E2E_RC" "the create's exit status after the push ($E2E_ERR)"
e2e_expect_equal '[false,true]' "$(jq -cs '[.[].head_present]' "$E2E_DIR/pulls-create.jsonl" 2>&1)" "head_present of each logged create"

_flow_test_begin "factory helpers: a body PATCH leaves the head to the branch, and draft is recorded as sent (H-PR6)"
fh_pr_world fh-pr-patch "a create with -F draft=true after a push of A; a PATCH of the body; a GET; a push of B; a GET; then a create without draft on another branch"
fh_pr_commit a
FH_A=$FH_SHA
fh_pr_push feature/issue-7-x-2
fh_pr_create feature/issue-7-x-2 -F draft=true -f body=first
e2e_expect_equal 0 "$E2E_RC" "the create's exit status ($E2E_ERR)"
FH_N=$(fh_q .number)
e2e_expect_equal "\"$FH_A\"" "$(fh_q .head.sha)" "the create's head.sha"
printf 'edited body\nsecond line\n' > "$E2E_DIR/pr-edit.md"
_e2e_exec gh api --method PATCH "$FH_R/pulls/$FH_N" -F "body=@$E2E_DIR/pr-edit.md"
e2e_expect_equal 0 "$E2E_RC" "the PATCH's exit status ($E2E_ERR)"
_e2e_exec gh api "$FH_R/pulls/$FH_N"
printf '%s' "$E2E_OUT" | jq -j .body > "$E2E_DIR/pr-edit.got"
e2e_expect_equal same "$(cmp -s "$E2E_DIR/pr-edit.md" "$E2E_DIR/pr-edit.got" && echo same || echo differs)" "the body bytes after the PATCH"
e2e_expect_equal "\"$FH_A true\"" "$(fh_q '"\(.head.sha) \(.draft)"')" "head.sha and draft after the PATCH"
fh_pr_commit b
FH_B=$FH_SHA
fh_pr_push feature/issue-7-x-2
_e2e_exec gh api "$FH_R/pulls/$FH_N"
e2e_expect_equal "\"$FH_B\"" "$(fh_q .head.sha)" "head.sha after a later push"
fh_pr_push feature/issue-8-y-1
fh_pr_create feature/issue-8-y-1 -f body=no-draft-field
FH_N2=$(fh_q .number)
_e2e_exec gh api "$FH_R/pulls/$FH_N2"
e2e_expect_equal false "$(fh_q .draft)" "draft of a create that sent no draft field"

_flow_test_begin "factory helpers: a stored head_sha wins over the branch, and create-head-once stores one (H-PR7)"
fh_pr_world fh-pr-seeded-head "PR 12 seeded with head_sha X, then Y pushed to its branch; then create-head-once X and a create after a push of Y to another branch"
fh_pr_commit x
FH_X=$FH_SHA
fe_world_pull 12 feature/issue-7-x-2 flow-e2e-engine write "Closes #7"
_fe_world "PR 12 head X" --arg x "$FH_X" '.pulls |= map(if .number == 12 then .head_sha = $x else . end)'
fh_pr_commit y
fh_pr_push feature/issue-7-x-2
_e2e_exec gh api "$FH_R/pulls/12"
e2e_expect_equal "\"$FH_X\"" "$(fh_q .head.sha)" "the seeded PR's head.sha after a push of Y"
fh_pr_push feature/issue-9-z-1
fe_world_knob create-head-once "\"$FH_X\""
fh_pr_create feature/issue-9-z-1 -F draft=true -f body=held
e2e_expect_equal 0 "$E2E_RC" "the create's exit status ($E2E_ERR)"
FH_N=$(fh_q .number)
e2e_expect_equal "\"$FH_X\"" "$(fh_q .head.sha)" "the create's head.sha under create-head-once"
_e2e_exec gh api "$FH_R/pulls/$FH_N"
e2e_expect_equal "\"$FH_X\"" "$(fh_q .head.sha)" "a later GET's head.sha"
e2e_expect_equal null "$(fh_w '.knobs["create-head-once"]')" "the knob after it was used"

_flow_test_begin "factory helpers: a PR seeded without a head reads its branch on the bare origin (H-PR8)"
fh_pr_world fh-pr-seeded-branch "PR 13 seeded by fe_world_pull (no head_sha); GET before any push, after a push of P, after a push of Q, and with the bare origin moved away"
fe_world_pull 13 feature/issue-7-x-2 flow-e2e-engine write "Closes #7"
_e2e_exec gh api "$FH_R/pulls/13"
e2e_expect_equal null "$(fh_q .head.sha)" "head.sha before any push"
fh_pr_commit p
fh_pr_push feature/issue-7-x-2
_e2e_exec gh api "$FH_R/pulls/13"
e2e_expect_equal "\"$FH_SHA\"" "$(fh_q .head.sha)" "head.sha after a push of P"
fh_pr_commit q
fh_pr_push feature/issue-7-x-2
_e2e_exec gh api "$FH_R/pulls?state=open"
e2e_expect_equal "[\"$FH_SHA\"]" "$(fh_q '[.[].head.sha]')" "the list's head.sha after a push of Q"
mv "$E2E_DIR/origin.git" "$E2E_DIR/origin.away"
_e2e_exec gh api "$FH_R/pulls/13"
e2e_expect_equal null "$(fh_q .head.sha)" "head.sha with no origin.git beside the world file"
mv "$E2E_DIR/origin.away" "$E2E_DIR/origin.git"
fi

# The marker endpoints of the world stub and of the sandbox stand-in (plan
# 1f W1-3, design-step F-21 "Stand-ins"). Each expected value comes from
# GitHub's answer shape as P6 recorded it (issue #359 "P6 result": a COMMENT
# review's id and OWNER, the two 422 messages), from merge.md's own read, or
# from the knob's definition in the stand-in's docstring.
# fh_mk_world <scenario> <description> — a scratch repository and a world for
# flow-e2e/scratch with a fixed now and PR 7 by the engine login.
fh_mk_world() {
  fe_new "$1"
  e2e_describe "$2"
  e2e_repo main
  fe_world_new flow-e2e-engine flow-e2e/scratch
  _fe_world "fixed now" '.now = "2026-11-27T00:00:00Z"'
  fe_world_pull 7 feature/issue-3-x-2 flow-e2e-engine write "Closes #3"
}
# The trust list /flow:merge uses by default, and its two jq reads of the
# review list and of the conversation-comments list, quoted from merge.md
# (the scenario checks that merge.md still holds both).
FH_TRUST='["OWNER","MEMBER","COLLABORATOR"]'
FH_MERGE_REV='add | [.[] | select((.author_association as $a | $trust | index($a)) and (.body | test("<!-- FLOW_REVIEW_CYCLE:[0-9]+ ")))] | last | .body // ""'
FH_MERGE_RES='add | [.[] | select((.author_association as $a | $trust | index($a)) and (.body | test("<!-- FLOW_RESOLUTION_CYCLE:[0-9]+ ")))] | last | .body // ""'

if fh_run h-mk1; then
_flow_test_begin "factory helpers: the world stub's review, PR comment and reply POSTs answer what they stored (h-mk1)"
fh_mk_world fh-mk-posts "PR 7 by the engine login: a COMMENT review from a file and one from standard input, an APPROVE and a REQUEST_CHANGES (each 422), a PR comment, a reply to an inline comment; then the engine login set to MEMBER and one more of each; then drop-answer-once and answer-status-once on the new POSTs"
printf '%s\n%s\n' '<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[F1] -->' 'Review body.' > "$E2E_DIR/review.md"
_e2e_exec gh api --method POST "$FH_R/pulls/7/reviews" -f event=COMMENT -F "body=@$E2E_DIR/review.md"
e2e_expect_equal 0 "$E2E_RC" "the COMMENT review's exit status ($E2E_ERR)"
FH_RID=$(fh_q .id)
e2e_expect_equal number "$(fh_q '.id | type' | tr -d '"')" "the review answer's id type"
e2e_expect_equal '{"login":"flow-e2e-engine","assoc":"OWNER","state":"COMMENTED"}' "$(fh_q '{login: .user.login, assoc: .author_association, state}')" "the review answer's login, association and state"
printf '%s' "$E2E_OUT" | jq -j .body > "$E2E_DIR/review.got"
e2e_expect_equal same "$(cmp -s "$E2E_DIR/review.md" "$E2E_DIR/review.got" && echo same || echo differs)" "the review answer's body against the file sent"
_e2e_exec bash -c '"$0" api --method POST "$1/pulls/7/reviews" -f event=COMMENT -F body=@- < "$2"' gh "$FH_R" "$E2E_DIR/review.md"
e2e_expect_equal 0 "$E2E_RC" "the review from standard input ($E2E_ERR)"
printf '%s' "$E2E_OUT" | jq -j .body > "$E2E_DIR/review-stdin.got"
e2e_expect_equal same "$(cmp -s "$E2E_DIR/review.md" "$E2E_DIR/review-stdin.got" && echo same || echo differs)" "the answer's body against standard input"
e2e_expect_equal true "$(fh_q ".id > $FH_RID")" "a later review gets a higher id"
_e2e_exec gh api --method POST "$FH_R/pulls/7/reviews" -f event=APPROVE -f body=ok
e2e_expect_equal 1 "$E2E_RC" "an APPROVE of the engine's own PR"
e2e_expect_err "(HTTP 422)"
e2e_expect_equal '["Can not approve your own pull request"]' "$(fh_q .errors)" "the APPROVE answer's errors"
_e2e_exec gh api --method POST "$FH_R/pulls/7/reviews" -f event=REQUEST_CHANGES -f body=no
e2e_expect_equal 1 "$E2E_RC" "a REQUEST_CHANGES of the engine's own PR"
e2e_expect_err "(HTTP 422)"
e2e_expect_equal '["Can not request changes on your own pull request"]' "$(fh_q .errors)" "the REQUEST_CHANGES answer's errors"
e2e_expect_equal 2 "$(fh_w '.reviews["7"] | length')" "reviews stored after the two refusals"
e2e_expect_equal 2 "$(fh_w '.posts | length')" "posts after the two refusals"
_e2e_exec gh api --method POST "$FH_R/issues/7/comments" -f 'body=<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[F1] ESCALATED:[] DISPUTED:[] -->'
e2e_expect_equal 0 "$E2E_RC" "a comment POST on PR 7 ($E2E_ERR)"
e2e_expect_equal '{"login":"flow-e2e-engine","assoc":"OWNER","body":"<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[F1] ESCALATED:[] DISPUTED:[] -->"}' "$(fh_q '{login: .user.login, assoc: .author_association, body}')" "the PR comment answer"
fe_world_inline 7 alice "Please rename this." src/app.py
FH_IN=$FE_WORLD_LAST_ID
_e2e_exec gh api --method POST "$FH_R/pulls/7/comments/$FH_IN/replies" -f body=Renamed.
e2e_expect_equal 0 "$E2E_RC" "a reply POST ($E2E_ERR)"
e2e_expect_equal "{\"login\":\"flow-e2e-engine\",\"assoc\":\"OWNER\",\"body\":\"Renamed.\",\"to\":$FH_IN,\"path\":\"src/app.py\"}" "$(fh_q '{login: .user.login, assoc: .author_association, body, to: .in_reply_to_id, path}')" "the reply answer"
fe_world_assoc flow-e2e-engine MEMBER
_e2e_exec gh api --method POST "$FH_R/pulls/7/reviews" -f event=COMMENT -f body=second
e2e_expect_equal '"MEMBER"' "$(fh_q .author_association)" "a review answer after the engine login was set to MEMBER"
_e2e_exec gh api --method POST "$FH_R/issues/7/comments" -f body=second
e2e_expect_equal '"MEMBER"' "$(fh_q .author_association)" "a PR comment answer after the engine login was set to MEMBER"
_e2e_exec gh api --method POST "$FH_R/pulls/7/comments/$FH_IN/replies" -f body=second
e2e_expect_equal '"MEMBER"' "$(fh_q .author_association)" "a reply answer after the engine login was set to MEMBER"
fe_world_knob drop-answer-once true
_e2e_exec gh api --method POST "$FH_R/pulls/7/reviews" -f event=COMMENT -f body=dropped
e2e_expect_equal "1||" "$E2E_RC|$E2E_OUT|$E2E_ERR" "a review POST under drop-answer-once: exit status, output, error output"
e2e_expect_equal '"dropped"' "$(fh_w '.reviews["7"][-1].body')" "the dropped answer's review, stored"
fe_world_knob answer-status-once 502
_e2e_exec gh api --method POST "$FH_R/pulls/7/comments/$FH_IN/replies" -f body=refused
e2e_expect_equal 1 "$E2E_RC" "a reply POST under answer-status-once"
e2e_expect_err "(HTTP 502)"
e2e_expect_equal '["Renamed.","second"]' "$(fh_w '[.inline["7"][] | select(.in_reply_to_id != null) | .body]')" "replies stored after the refusal"
fe_world_knob answer-status-once 422
_e2e_exec gh api --method POST "$FH_R/issues/7/comments" -f body=refused
e2e_expect_equal 1 "$E2E_RC" "a PR comment POST under answer-status-once"
e2e_expect_equal 0 "$(fh_w '[.comments["7"][] | select(.body == "refused")] | length')" "the refused comment, not stored"
fi

if fh_run h-mk2; then
_flow_test_begin "factory helpers: the reviews list pages as the comments list does, and merge's own read finds every item (h-mk2)"
fh_mk_world fh-mk-paging "three reviews and three conversation comments on PR 7 by the engine login, read with per_page=2: --paginate --slurp prints one outer array of two pages, plain --paginate prints two arrays one after the other, and merge.md's jq -s read of the plain output finds all three and the last"
for FH_I in 1 2 3; do
  _e2e_exec gh api --method POST "$FH_R/pulls/7/reviews" -f event=COMMENT -f "body=<!-- FLOW_REVIEW_CYCLE:$FH_I FINDINGS:[] --> r$FH_I"
  _e2e_exec gh api --method POST "$FH_R/issues/7/comments" -f "body=<!-- FLOW_RESOLUTION_CYCLE:$FH_I RESOLVED:[] ESCALATED:[] DISPUTED:[] --> c$FH_I"
done
_e2e_exec gh api "$FH_R/pulls/7/reviews?per_page=2&page=2"
e2e_expect_equal '["<!-- FLOW_REVIEW_CYCLE:3 FINDINGS:[] --> r3"]' "$(fh_q '[.[].body]')" "page 2 of the reviews list"
_e2e_exec gh api --include "$FH_R/pulls/7/reviews?per_page=2"
e2e_expect_out "page=2>; rel=\"next\""
_e2e_exec gh api --paginate --slurp "$FH_R/pulls/7/reviews?per_page=2"
e2e_expect_equal 0 "$E2E_RC" "the --paginate --slurp exit status ($E2E_ERR)"
e2e_expect_equal '[["r1","r2"],["r3"]]' "$(fh_q '[.[] | [.[].body | split(" ")[-1]]]')" "the slurped pages, in post order"
_e2e_exec gh api --paginate "$FH_R/pulls/7/reviews?per_page=2"
e2e_expect_equal 0 "$E2E_RC" "the plain --paginate exit status ($E2E_ERR)"
e2e_expect_equal '["r1","r2"] ["r3"]' "$(printf '%s' "$E2E_OUT" | jq -c '[.[].body | split(" ")[-1]]' 2>&1 | tr '\n' ' ' | sed 's/ $//')" "the plain --paginate output: two arrays, one after the other"
e2e_expect_equal '"<!-- FLOW_REVIEW_CYCLE:3 FINDINGS:[] --> r3" 3' "$(printf '%s' "$E2E_OUT" | jq -s -c --argjson trust "$FH_TRUST" "$FH_MERGE_REV") $(printf '%s' "$E2E_OUT" | jq -s 'add | length')" "merge's review read: the last trusted marker, of three items"
_e2e_exec gh api --paginate "$FH_R/issues/7/comments?per_page=2"
e2e_expect_equal '"<!-- FLOW_RESOLUTION_CYCLE:3 RESOLVED:[] ESCALATED:[] DISPUTED:[] --> c3" 3' "$(printf '%s' "$E2E_OUT" | jq -s -c --argjson trust "$FH_TRUST" "$FH_MERGE_RES") $(printf '%s' "$E2E_OUT" | jq -s 'add | length')" "merge's resolution read over the PR's conversation comments"
e2e_expect_equal "1 1" "$(grep -cF -- "$FH_MERGE_REV" "$REPO_ROOT/plugins/flow/commands/merge.md") $(grep -cF -- "$FH_MERGE_RES" "$REPO_ROOT/plugins/flow/commands/merge.md")" "merge.md still holds the two trusted reads quoted here"
fi

if fh_run h-mk3; then
_flow_test_begin "factory helpers: author_association on every comment, review and inline comment, from a per-login table (h-mk3)"
fh_mk_world fh-mk-assoc "on PR 7: a conversation comment by the engine login, one by carol (set to MEMBER), a review by dave (not in the table), an inline comment by erin (not in the table), and an issue comment seeded by fe_world_comment by the engine login"
fe_world_issue 3 "Job issue" "Body"
fe_world_assoc carol MEMBER
fe_world_pr_comment 7 flow-e2e-engine "from the engine"
fe_world_pr_comment 7 carol "from carol"
fe_world_review 7 dave "from dave"
fe_world_inline 7 erin "from erin"
fe_world_comment 3 50 flow-e2e-engine write 2026-11-16T01:00:00Z "issue comment"
_e2e_exec gh api "$FH_R/issues/7/comments"
e2e_expect_equal '["flow-e2e-engine OWNER","carol MEMBER"]' "$(fh_q '[.[] | "\(.user.login) \(.author_association)"]')" "the PR's conversation comments"
_e2e_exec gh api "$FH_R/pulls/7/reviews"
e2e_expect_equal '["dave NONE COMMENTED"]' "$(fh_q '[.[] | "\(.user.login) \(.author_association) \(.state)"]')" "the PR's reviews"
_e2e_exec gh api "$FH_R/pulls/7/comments"
e2e_expect_equal '["erin NONE"]' "$(fh_q '[.[] | "\(.user.login) \(.author_association)"]')" "the PR's inline comments"
_e2e_exec gh api "$FH_R/issues/3/comments"
e2e_expect_equal '["flow-e2e-engine OWNER"]' "$(fh_q '[.[] | "\(.user.login) \(.author_association)"]')" "an issue comment seeded before the table was read"
_e2e_exec gh api "$FH_R/issues/comments/50"
e2e_expect_equal '"OWNER"' "$(fh_q .author_association)" "one comment read by id"
fe_world_assoc dave COLLABORATOR
_e2e_exec gh api "$FH_R/pulls/7/reviews"
e2e_expect_equal '["dave COLLABORATOR"]' "$(fh_q '[.[] | "\(.user.login) \(.author_association)"]')" "a review after its login was set in the table"
fi

if fh_run h-mk4; then
_flow_test_begin "factory helpers: an edited or deleted marker shows in the next list (h-mk4)"
fh_mk_world fh-mk-edit "on PR 7: reviews A and B and a conversation comment posted by the engine; a PUT of A's body, a PATCH on A's review path (404), a PATCH and a DELETE of the comment, fe_world_delete review B, then fe_world_patch and fe_world_delete of each kind"
_e2e_exec gh api --method POST "$FH_R/pulls/7/reviews" -f event=COMMENT -f body=A
FH_A=$(fh_q .id)
_e2e_exec gh api --method POST "$FH_R/pulls/7/reviews" -f event=COMMENT -f body=B
FH_B=$(fh_q .id)
_e2e_exec gh api --method POST "$FH_R/issues/7/comments" -f body=C
FH_C=$(fh_q .id)
_e2e_exec gh api --method PUT "$FH_R/pulls/7/reviews/$FH_A" -f body=A2
e2e_expect_equal 0 "$E2E_RC" "the PUT of a review body ($E2E_ERR)"
e2e_expect_equal '"A2"' "$(fh_q .body)" "the PUT's answer body"
_e2e_exec gh api "$FH_R/pulls/7/reviews"
e2e_expect_equal '["A2","B"]' "$(fh_q '[.[].body]')" "the reviews after the PUT"
_e2e_exec gh api --method PATCH "$FH_R/pulls/7/reviews/$FH_A" -f body=A3
e2e_expect_equal 1 "$E2E_RC" "a PATCH on the review path"
e2e_expect_err "(HTTP 404)"
_e2e_exec gh api "$FH_R/pulls/7/reviews"
e2e_expect_equal '["A2","B"]' "$(fh_q '[.[].body]')" "the reviews after the refused PATCH"
e2e_expect_equal '["POST","POST","POST","PUT"]' "$(fh_w '[.posts[].method]')" "posts: the refused PATCH is not one"
printf 'C2\nsecond line\n' > "$E2E_DIR/c2.md"
_e2e_exec gh api --method PATCH "$FH_R/issues/comments/$FH_C" -F "body=@$E2E_DIR/c2.md"
e2e_expect_equal 0 "$E2E_RC" "the PATCH of the comment ($E2E_ERR)"
_e2e_exec gh api "$FH_R/issues/7/comments"
e2e_expect_equal '["C2\nsecond line\n"]' "$(fh_q '[.[].body]')" "the PR's comments after the PATCH"
_e2e_exec gh api --method DELETE "$FH_R/issues/comments/$FH_C"
e2e_expect_equal "0|" "$E2E_RC|$E2E_OUT" "the DELETE's exit status and output ($E2E_ERR)"
_e2e_exec gh api "$FH_R/issues/7/comments"
e2e_expect_equal '[]' "$(fh_q '.')" "the PR's comments after the DELETE"
fe_world_delete review "$FH_B"
_e2e_exec gh api "$FH_R/pulls/7/reviews"
e2e_expect_equal "[{\"id\":$FH_A,\"body\":\"A2\"}]" "$(fh_q '[.[] | {id, body}]')" "the reviews after fe_world_delete review B"
fe_world_pr_comment 7 carol "carol's"
FH_D=$FE_WORLD_LAST_ID
fe_world_inline 7 erin "erin's"
FH_E=$FE_WORLD_LAST_ID
fe_world_patch review "$FH_A" "A by hand"
fe_world_patch comment "$FH_D" "carol's, edited"
fe_world_patch inline "$FH_E" "erin's, edited"
_e2e_exec gh api "$FH_R/pulls/7/reviews"
e2e_expect_equal '["A by hand"]' "$(fh_q '[.[].body]')" "the reviews after fe_world_patch"
_e2e_exec gh api "$FH_R/issues/7/comments"
e2e_expect_equal '["carol'"'"'s, edited"]' "$(fh_q '[.[].body]')" "the comments after fe_world_patch"
_e2e_exec gh api "$FH_R/pulls/7/comments"
e2e_expect_equal '["erin'"'"'s, edited"]' "$(fh_q '[.[].body]')" "the inline comments after fe_world_patch"
fe_world_delete comment "$FH_D"
fe_world_delete inline "$FH_E"
_e2e_exec gh api "$FH_R/issues/7/comments"
e2e_expect_equal '[]' "$(fh_q '.')" "the comments after fe_world_delete comment"
_e2e_exec gh api "$FH_R/pulls/7/comments"
e2e_expect_equal '[]' "$(fh_q '.')" "the inline comments after fe_world_delete inline"
fi

if fh_run h-mk5; then
_flow_test_begin "factory helpers: inline comments, replies and the three list-failure knobs (h-mk5)"
fh_mk_world fh-mk-inline "an inline comment by alice on PR 7 and the engine's reply to it; a reply to the reply (422), to an id that never existed and to a deleted comment (404); then each list-failure knob in turn"
fe_world_inline 7 alice "Use a constant." src/app.py
FH_I1=$FE_WORLD_LAST_ID
_e2e_exec gh api --method POST "$FH_R/pulls/7/comments/$FH_I1/replies" -f body=Done.
e2e_expect_equal 0 "$E2E_RC" "the reply ($E2E_ERR)"
FH_I2=$(fh_q .id)
_e2e_exec gh api "$FH_R/pulls/7/comments"
e2e_expect_equal "[{\"id\":$FH_I1,\"path\":\"src/app.py\",\"login\":\"alice\",\"to\":null,\"body\":\"Use a constant.\"},{\"id\":$FH_I2,\"path\":\"src/app.py\",\"login\":\"flow-e2e-engine\",\"to\":$FH_I1,\"body\":\"Done.\"}]" \
  "$(fh_q '[.[] | {id, path, login: .user.login, to: .in_reply_to_id, body}]')" "the inline list: the comment and its reply"
_e2e_exec gh api --method POST "$FH_R/pulls/7/comments/$FH_I2/replies" -f body=again
e2e_expect_equal 1 "$E2E_RC" "a reply to a reply"
e2e_expect_err "(HTTP 422)"
_e2e_exec gh api --method POST "$FH_R/pulls/7/comments/999/replies" -f body=again
e2e_expect_equal 1 "$E2E_RC" "a reply to an id that never existed"
e2e_expect_err "(HTTP 404)"
fe_world_inline 7 bob "Gone soon."
FH_I3=$FE_WORLD_LAST_ID
fe_world_delete inline "$FH_I3"
_e2e_exec gh api --method POST "$FH_R/pulls/7/comments/$FH_I3/replies" -f body=again
e2e_expect_equal 1 "$E2E_RC" "a reply to a deleted comment"
e2e_expect_err "(HTTP 404)"
e2e_expect_equal "0 1" "$(fh_w '[.inline["7"][] | select(.body == "again")] | length') $(fh_w '.posts | length')" "replies stored by the three refusals, and posts (the one reply that was answered)"
fe_world_knob inline_list_fails '[7]'
_e2e_exec gh api "$FH_R/pulls/7/comments"
e2e_expect_equal 1 "$E2E_RC" "the inline list under inline_list_fails"
e2e_expect_err "(HTTP 502)"
_e2e_exec gh api "$FH_R/pulls/7/reviews"
e2e_expect_equal 0 "$E2E_RC" "the reviews list under inline_list_fails ($E2E_ERR)"
fe_world_knob inline_list_fails '[]'
fe_world_knob reviews_list_fails '[7]'
_e2e_exec gh api --paginate --slurp "$FH_R/pulls/7/reviews?per_page=100"
e2e_expect_equal 1 "$E2E_RC" "the reviews list under reviews_list_fails"
e2e_expect_err "(HTTP 502)"
_e2e_exec gh api "$FH_R/issues/7/comments"
e2e_expect_equal 0 "$E2E_RC" "the conversation comments under reviews_list_fails ($E2E_ERR)"
fe_world_knob reviews_list_fails '[]'
fe_world_knob pr_comments_list_fails '[7]'
_e2e_exec gh api --paginate "$FH_R/issues/7/comments"
e2e_expect_equal 1 "$E2E_RC" "the PR's conversation comments under pr_comments_list_fails"
e2e_expect_err "(HTTP 502)"
_e2e_exec gh api "$FH_R/pulls/7/comments"
e2e_expect_equal 0 "$E2E_RC" "the inline list under pr_comments_list_fails ($E2E_ERR)"
fi

if fh_run h-mk6; then
_flow_test_begin "factory helpers: repo view names the world's repository; the null-body and changed-body knobs (h-mk6)"
fh_mk_world fh-mk-knobs "gh repo view --json nameWithOwner --jq .nameWithOwner under a world for flow-e2e/scratch and one for acme/widgets; null-body naming one review; store-body-changed-once on a comment POST, then a POST after it"
_e2e_exec gh repo view --json nameWithOwner --jq .nameWithOwner
e2e_expect_equal "0|flow-e2e/scratch" "$E2E_RC|$E2E_OUT" "repo view under the flow-e2e/scratch world ($E2E_ERR)"
_e2e_exec gh repo view --json nameWithOwner
e2e_expect_equal '{"nameWithOwner":"flow-e2e/scratch"}' "$(fh_q .)" "repo view --json with no --jq"
_e2e_exec gh pr list
e2e_expect_equal 99 "$E2E_RC" "another gh subcommand is still unhandled"
fe_world_review 7 dave "<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[] -->"
FH_V1=$FE_WORLD_LAST_ID
fe_world_review 7 dave "second"
fe_world_knob null-body "$FH_V1"
_e2e_exec gh api "$FH_R/pulls/7/reviews"
e2e_expect_equal '[null,"second"]' "$(fh_q '[.[].body]')" "the reviews under null-body naming the first"
fe_world_knob null-body null
fe_world_knob store-body-changed-once true
_e2e_exec gh api --method POST "$FH_R/issues/7/comments" -f 'body=<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[F1] ESCALATED:[] DISPUTED:[] -->'
e2e_expect_equal '"<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[F1] ESCALATED:[] DISPUTED:[] --x"' "$(fh_q .body)" "the answer under store-body-changed-once: the stored body, its last byte changed"
e2e_expect_equal '"<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[F1] ESCALATED:[] DISPUTED:[] --x"' "$(fh_w '.comments["7"][-1].body')" "the stored body"
e2e_expect_equal '"<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[F1] ESCALATED:[] DISPUTED:[] -->"' "$(fh_w '.posts[-1].body')" "the body sent, in posts"
e2e_expect_equal false "$(fh_w '.knobs["store-body-changed-once"]')" "the knob after it was used"
_e2e_exec gh api --method POST "$FH_R/pulls/7/reviews" -f event=COMMENT -f body=kept
e2e_expect_equal '"kept"' "$(fh_q .body)" "the next POST's body, as sent"
fe_world_new flow-e2e-engine acme/widgets
_e2e_exec gh repo view --json nameWithOwner --jq .nameWithOwner
e2e_expect_equal "0|acme/widgets" "$E2E_RC|$E2E_OUT" "repo view under the acme/widgets world ($E2E_ERR)"
fi

if fh_run h-mk7; then
_flow_test_begin "factory helpers: the sandbox stand-in's marker forms, knobs and repo view (h-mk7)"
fe_new fh-mk-sandbox
e2e_describe "the probe's sandbox gh (fixtures/factory/github) for probe-fixture/sandbox: the old -f review POST answers as before; -F body=@- POSTs of a review and of comments on PRs 7 and 8; plain and --slurp --paginate lists for PR 7; associations; repo view with no repository from GH_REPO and from the origin URL; resolution_stores_empty_resolved, store_body_changed and fence_list_fails_once"
e2e_repo main
FH_SBX="$E2E_DIR/sbx"
mkdir -p "$FH_SBX"
cp "$FE_FIXTURES/github/gh" "$FE_FIXTURES/github/gh_sandbox.py" "$FH_SBX/"
chmod +x "$FH_SBX/gh"
printf '{"repo": "probe-fixture/sandbox"}\n' > "$FH_SBX/gh-config.json"
FH_SR=repos/probe-fixture/sandbox
# The answer of the shipped -f form before this change, byte for byte.
_e2e_exec "$FH_SBX/gh" api --include --method POST "$FH_SR/pulls/7/reviews" -f event=COMMENT -f body=B
e2e_expect_equal "$(printf 'HTTP/2.0 200 OK\r\nContent-Type: application/json\r\n\r\n{"id": 1, "body": "B", "state": "COMMENT", "author_association": "OWNER", "user": {"login": "probe-owner"}}')" "$E2E_OUT" "the -f review POST's answer, as before"
printf '%s\n%s\n' '<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[F1] -->' 'Body.' > "$E2E_DIR/review.md"
_e2e_exec bash -c '"$0" api --include --method POST "$1/pulls/7/reviews" -f event=COMMENT -F body=@- < "$2"' "$FH_SBX/gh" "$FH_SR" "$E2E_DIR/review.md"
e2e_expect_equal 0 "$E2E_RC" "the review from standard input ($E2E_ERR)"
printf '%s' "$E2E_OUT" | tr -d '\r' | sed '1,/^$/d' | jq -j .body > "$E2E_DIR/review.got"
e2e_expect_equal same "$(cmp -s "$E2E_DIR/review.md" "$E2E_DIR/review.got" && echo same || echo differs)" "the answer's body against standard input"
printf '%s' '<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[F1] ESCALATED:[] DISPUTED:[] -->' > "$E2E_DIR/res.md"
_e2e_exec bash -c '"$0" api --include --method POST "$1/issues/7/comments" -F body=@- < "$2"' "$FH_SBX/gh" "$FH_SR" "$E2E_DIR/res.md"
e2e_expect_equal 0 "$E2E_RC" "a comment on PR 7 from standard input ($E2E_ERR)"
_e2e_exec bash -c 'printf other | "$0" api --include --method POST "$1/issues/8/comments" -F body=@-' "$FH_SBX/gh" "$FH_SR"
_e2e_exec "$FH_SBX/gh" api --paginate "$FH_SR/issues/7/comments"
e2e_expect_equal 0 "$E2E_RC" "the plain --paginate comments list ($E2E_ERR)"
e2e_expect_equal '["<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[F1] ESCALATED:[] DISPUTED:[] -->"]' "$(fh_q '[.[].body]')" "PR 7's comments: PR 8's is not listed"
e2e_expect_equal '"<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[F1] ESCALATED:[] DISPUTED:[] -->"' "$(printf '%s' "$E2E_OUT" | jq -s -c --argjson trust "$FH_TRUST" "$FH_MERGE_RES")" "merge's resolution read"
_e2e_exec "$FH_SBX/gh" api --paginate --slurp "$FH_SR/pulls/7/reviews?per_page=100"
e2e_expect_equal '[["B","<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[F1] -->\nBody.\n"]]' "$(fh_q '[.[] | [.[].body]]')" "PR 7's reviews, slurped"
_e2e_exec "$FH_SBX/gh" api --paginate "$FH_SR/pulls/7/reviews"
e2e_expect_equal '"<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[F1] -->\nBody.\n"' "$(printf '%s' "$E2E_OUT" | jq -s -c --argjson trust "$FH_TRUST" "$FH_MERGE_REV")" "merge's review read"
_e2e_exec "$FH_SBX/gh" api "$FH_SR/issues/7/comments?per_page=100"
e2e_expect_equal 2 "$(fh_q 'length')" "the shipped ?per_page=100 list, every comment as before (PR 7's and PR 8's)"
printf '{"repo": "probe-fixture/sandbox", "associations": {"probe-owner": "NONE"}}\n' > "$FH_SBX/gh-config.json"
_e2e_exec "$FH_SBX/gh" api --paginate --slurp "$FH_SR/issues/7/comments"
e2e_expect_equal '["NONE"]' "$(fh_q '[.[][].author_association]')" "a listed comment under associations"
_e2e_exec bash -c 'printf x | "$0" api --include --method POST "$1/issues/7/comments" -F body=@-' "$FH_SBX/gh" "$FH_SR"
e2e_expect_equal '"NONE"' "$(printf '%s' "$E2E_OUT" | tr -d '\r' | sed '1,/^$/d' | jq -c .author_association)" "a POST answer under associations"
printf '{"repo": "probe-fixture/sandbox", "resolution_stores_empty_resolved": true}\n' > "$FH_SBX/gh-config.json"
_e2e_exec bash -c '"$0" api --include --method POST "$1/issues/7/comments" -F body=@- < "$2"' "$FH_SBX/gh" "$FH_SR" "$E2E_DIR/res.md"
e2e_expect_equal '"<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[] ESCALATED:[] DISPUTED:[] -->"' "$(printf '%s' "$E2E_OUT" | tr -d '\r' | sed '1,/^$/d' | jq -c .body)" "the answer under resolution_stores_empty_resolved"
printf '{"repo": "probe-fixture/sandbox", "store_body_changed": true}\n' > "$FH_SBX/gh-config.json"
_e2e_exec bash -c 'printf abc | "$0" api --include --method POST "$1/pulls/7/reviews" -f event=COMMENT -F body=@-' "$FH_SBX/gh" "$FH_SR"
e2e_expect_equal '"abx"' "$(printf '%s' "$E2E_OUT" | tr -d '\r' | sed '1,/^$/d' | jq -c .body)" "the answer under store_body_changed"
_e2e_exec "$FH_SBX/gh" api --paginate --slurp "$FH_SR/pulls/7/reviews"
e2e_expect_equal '"abx"' "$(fh_q '.[0][-1].body')" "the stored body under store_body_changed"
printf '{"repo": "probe-fixture/sandbox", "fence_list_fails_once": true}\n' > "$FH_SBX/gh-config.json"
rm -f "$FH_SBX/gh-state.json"
_e2e_exec "$FH_SBX/gh" api --paginate "$FH_SR/issues/7/comments"
e2e_expect_equal "0|[]" "$E2E_RC|$E2E_OUT" "a fence read before any resolution comment is stored ($E2E_ERR)"
_e2e_exec bash -c '"$0" api --include --method POST "$1/issues/7/comments" -F body=@- < "$2"' "$FH_SBX/gh" "$FH_SR" "$E2E_DIR/res.md"
_e2e_exec "$FH_SBX/gh" api --paginate --slurp "$FH_SR/issues/7/comments?per_page=100"
e2e_expect_equal 0 "$E2E_RC" "a --paginate --slurp read after the resolution comment ($E2E_ERR)"
_e2e_exec "$FH_SBX/gh" api "$FH_SR/issues/7/comments?per_page=100"
e2e_expect_equal 0 "$E2E_RC" "a plain gh api read after the resolution comment ($E2E_ERR)"
_e2e_exec "$FH_SBX/gh" api --paginate "$FH_SR/issues/7/comments"
e2e_expect_equal 1 "$E2E_RC" "the first plain --paginate read after the resolution comment"
e2e_expect_err "(HTTP 502)"
_e2e_exec "$FH_SBX/gh" api --paginate "$FH_SR/issues/7/comments"
e2e_expect_equal 0 "$E2E_RC" "the next plain --paginate read ($E2E_ERR)"
_e2e_exec "$FH_SBX/gh" repo view --json nameWithOwner --jq .nameWithOwner
e2e_expect_equal 1 "$E2E_RC" "repo view with no repository, no GH_REPO and no origin"
_e2e_exec env GH_REPO=other-owner/other-repo "$FH_SBX/gh" repo view --json nameWithOwner --jq .nameWithOwner
e2e_expect_equal "0|other-owner/other-repo" "$E2E_RC|$E2E_OUT" "repo view with GH_REPO set ($E2E_ERR)"
_fe_in_scratch git remote add origin https://github.com/probe-fixture/sandbox.git
_e2e_exec "$FH_SBX/gh" repo view --json nameWithOwner --jq .nameWithOwner
e2e_expect_equal "0|probe-fixture/sandbox" "$E2E_RC|$E2E_OUT" "repo view from an https origin ($E2E_ERR)"
_fe_in_scratch git remote set-url origin git@github.com:someone/elsewhere.git
_e2e_exec "$FH_SBX/gh" repo view --json nameWithOwner --jq .nameWithOwner
e2e_expect_equal "0|someone/elsewhere" "$E2E_RC|$E2E_OUT" "repo view from an ssh origin ($E2E_ERR)"
_e2e_exec env GH_REPO=other-owner/other-repo "$FH_SBX/gh" repo view --json nameWithOwner --jq .nameWithOwner
e2e_expect_equal "0|other-owner/other-repo" "$E2E_RC|$E2E_OUT" "GH_REPO wins over the origin ($E2E_ERR)"
_e2e_exec "$FH_SBX/gh" repo view probe-fixture/sandbox --json nameWithOwner
e2e_expect_equal '"probe-fixture/sandbox"' "$(fh_q .nameWithOwner)" "the shipped repo view <repo> form"
fi

if fh_run h18; then
_flow_test_begin "factory helpers: _fe_scratch_env drops the test's XDG_STATE_HOME (H18)"
fe_new fh-xdg-state
e2e_describe "XDG_STATE_HOME exported in the test's shell; probe_area run through a helper that uses _fe_scratch_env makes its folder under the scratch HOME's .local/state"
e2e_repo main
FH_XDG_KEEP=${XDG_STATE_HOME-__unset__}
export XDG_STATE_HOME="$E2E_DIR/outer-state"
FH_AREA=$(_fe_in_scratch "$(fe_python)" -I -c 'import sys; sys.path.insert(0, sys.argv[1]); import _flow_factory as ff; print(ff.probe_area("P9"))' "$E2E_ACTIVE_PLUGIN/bin")
if [ "$FH_XDG_KEEP" = __unset__ ]; then unset XDG_STATE_HOME; else export XDG_STATE_HOME="$FH_XDG_KEEP"; fi
e2e_expect_equal "$(cd "$E2E_HOME" && pwd -P)/.local/state/flow-factory/probe/P9-1" "$FH_AREA" "the probe folder"
e2e_expect_equal "absent" "$([ -e "$E2E_DIR/outer-state" ] && echo present || echo absent)" "the exported state folder"
fi

# fh_clone <name> — a clone of the scratch repository at $E2E_DIR/<name>.
fh_clone() {
  _fe_in_scratch git clone -q "$E2E_REPO" "$E2E_DIR/$1" \
    || _e2e_result fail "cloned the scratch repository into $1"
}
# fh_stand_in <clone> <job key> <directive id> [io folder] — run the worker
# stand-in in the clone with the two job variables (and FLOW_FACTORY_IO) set,
# as the launcher would set them; no launcher runs.
fh_stand_in() {
  _e2e_exec env FLOW_FACTORY_JOB_KEY="$2" FLOW_FACTORY_DIRECTIVE="$3" FLOW_FACTORY_IO="${4:-}" bash -c \
    'cd "$1" && exec "$2" -p --session-id 11111111-2222-4333-8444-555555555555 --output-format stream-json < /dev/null' \
    _ "$E2E_DIR/$1" "$E2E_BIN/claude"
}
# fh_question <clone> <flow-question.sh arguments...> — flow-question.sh run in the clone.
fh_question() {
  local c="$1"
  shift
  _e2e_exec bash -c 'cd "$1" && shift && exec "$CLAUDE_PLUGIN_ROOT/bin/flow-question.sh" "$@"' _ "$E2E_DIR/$c" "$@"
}
# fh_question_files <clone> — how many question records the clone's store holds.
fh_question_files() {
  find "$E2E_DIR/$1/.flow/questions" -name 'q-*.yaml' -type f 2>/dev/null | wc -l | tr -d ' '
}
# The program the nearest claude-named ancestor runs, and its pid, printed by a
# command run below fe_session_stub: claude=<pid>.
FH_CLAUDE_PID='p=$$; while [ "$p" -gt 1 ]; do c=$(/bin/ps -ww -o command= -p "$p"); set -- $c; if [ "${1##*/}" = claude ]; then echo "claude=$p"; break; fi; p=$(/bin/ps -o ppid= -p "$p" | tr -d " "); done'
FH_QA=q-20261124T000000Z-00000a
# fh_await_waiting — run this scenario against a plugin copy whose
# flow-factory.sh answers await with WAITING: a scenario about the stand-in's
# steps after a non-PARK answer, which the real wrapper (PARK when no factory
# is found, B13 step 6a) does not give in a bare clone.
fh_await_waiting() {
  e2e_plugin_copy bin/flow-factory.sh '#!/usr/bin/env bash
[ "${1:-}" = await ] && { printf "%s\n" WAITING; exit 0; }
exit 5'
}

if fh_run hs1; then
_flow_test_begin "factory helpers: fe_session_stub runs a command below one claude-named ancestor, with no terminal (H-S1)"
fe_new fh-session-stub
e2e_describe "fe_session_stub s1 default: the command's ancestry (ps -o pid=,command=) holds exactly one process whose program is named claude, the stub's ancestor; in_session() is true with and without CLAUDECODE; no controlling terminal; the mode record names the ancestor's pid and start"
e2e_repo main
# shellcheck disable=SC2016
fe_session_stub s1 default bash -c 'p=$$; while [ "$p" -gt 1 ]; do /bin/ps -ww -o pid=,command= -p "$p"; p=$(/bin/ps -o ppid= -p "$p" | tr -d " "); done; tty; ( : < /dev/tty ) 2>/dev/null && echo devtty=open || echo devtty=none; echo "cc=${CLAUDECODE:-} sid=${CLAUDE_SESSION_ID-unset}"; "$1" -E -c "import sys; sys.path.insert(0, sys.argv[1]); import _flow_factory_caller as c; print(\"in_session=%s bare=%s\" % (c.in_session(), c.in_session({})))" "$2"' \
  _ "$(fe_python)" "$E2E_ACTIVE_PLUGIN/bin"
e2e_expect_equal 0 "$E2E_RC" "exit status"
IFS='	' read -r FH_APID FH_ASTART < "$E2E_DIR/session-s1.pid"
e2e_expect_equal "$FH_APID" "$(cat "$E2E_DIR/session-s1/ancestor.pid" 2>/dev/null)" "session-s1.pid's pid and ancestor.pid"
e2e_expect_equal "$(_fe_lstart "$FH_APID")" "$FH_ASTART" "the ancestor's start time in session-s1.pid"
FH_CLAUDES=$(printf '%s\n' "$E2E_OUT" | awk '$1 ~ /^[0-9]+$/ { n = split($2, a, "/"); if (a[n] == "claude") print $1 }')
# The command's own pids (its shell and the queued file's bash) vary by run.
for FH_P in $(printf '%s\n' "$E2E_OUT" | awk '$1 ~ /^[0-9]+$/ && $1 != "'"$FH_APID"'" { print $1 }'); do
  fe_mask_back "$FH_P" "<pid command>"
done
e2e_expect_equal "$FH_APID" "$FH_CLAUDES" "the one ancestor whose program is named claude"
e2e_expect_line "not a tty"
e2e_expect_line "devtty=none"
e2e_expect_line "cc=1 sid=unset"
e2e_expect_line "in_session=True bare=True"
FH_K=$(printf '%s' "$FH_ASTART" | _e2e_sha256_stdin | cut -c1-12)
FH_MODES="$E2E_HOME/.local/state/flow-factory/sessions/modes"
FH_REC="$FH_MODES/$FH_APID-$FH_K.json"
e2e_expect_equal "$FH_APID|$FH_ASTART|s1|default|no command" \
  "$(jq -r '"\(.claude_pid)|\(.claude_start)|\(.session_id)|\(.permission_mode)|\(.command // "no command")"' "$FH_REC" 2>&1)" "the mode record's fields"
e2e_expect_equal "1" "$(jq -r '.at | test("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$")' "$FH_REC" 2>&1 | grep -c true)" "the mode record's at is a UTC time"
e2e_expect_equal "700" "$(stat -c %a "$FH_MODES" 2>/dev/null || stat -f %Lp "$FH_MODES")" "the modes folder's mode"
{ printf 'mode record:\n'; cat "$FH_REC"; } | fe_art

_flow_test_begin "factory helpers: a second fe_session_stub call for the same id runs below the same ancestor (H-S1b)"
fe_session_stub s1 auto bash -c "$FH_CLAUDE_PID"
e2e_expect_line "claude=$FH_APID"
e2e_expect_equal "$FH_APID" "$(cut -f1 "$E2E_DIR/session-s1.pid")" "session-s1.pid after the second call"
e2e_expect_equal "auto" "$(jq -r .permission_mode "$FH_REC" 2>&1)" "the mode record after a call in auto"
e2e_expect_equal "1" "$(find "$FH_MODES" -name '*.json' | wc -l | tr -d ' ')" "mode records"
# --asked records the asked subcommand; --no-mode leaves the record as it is.
fe_session_stub --asked 'confirm 7' s1 default true
e2e_expect_equal "default|confirm 7" "$(jq -r '"\(.permission_mode)|\(.command)"' "$FH_REC" 2>&1)" "the record after --asked"
cp "$FH_REC" "$E2E_DIR/rec-before"
sleep 1
fe_session_stub --no-mode s1 auto true
if cmp -s "$FH_REC" "$E2E_DIR/rec-before"; then e2e_expect_equal same same "the record after --no-mode"
else e2e_expect_equal same changed "the record after --no-mode"; fi
fe_session_stub s1 default true
e2e_expect_equal "default|no command" "$(jq -r '"\(.permission_mode)|\(.command // "no command")"' "$FH_REC" 2>&1)" "the record after a call without --asked"

_flow_test_begin "factory helpers: a --bg command does not block a later one; the bound kills only the command's group (H-S1c)"
fe_session_stub --bg s1 default bash -c "sleep 5; echo first; $FH_CLAUDE_PID; exit 3"
FH_N1="$FE_SESSION_LAST"
FH_T0=$SECONDS
fe_session_stub s1 default bash -c "echo second; $FH_CLAUDE_PID"
e2e_expect_line "second"
e2e_expect_line "claude=$FH_APID"
if [ -f "$E2E_DIR/session-s1/queue/$FH_N1.rc" ]; then e2e_expect_equal running ended "the first command when the second returned"
else e2e_expect_equal running running "the first command when the second returned"; fi
e2e_expect_equal yes "$([ $((SECONDS - FH_T0)) -lt 5 ] && echo yes || echo no)" "the second command returned within 5 s"
fe_session_stub_wait s1 "$FH_N1"
e2e_expect_equal 3 "$E2E_RC" "the first command's exit status"
e2e_expect_line "first"
e2e_expect_line "claude=$FH_APID"
FE_SESSION_STUB_BOUND=2 fe_session_stub s1 default sleep 30
e2e_expect_equal 124 "$E2E_RC" "a command past the bound"
FH_N3="$FE_SESSION_LAST"
FH_G3=$(cat "$E2E_DIR/session-s1/queue/$FH_N3.pid" 2>/dev/null)
sleep 0.5
case "$(/bin/ps -o stat= -p "$FH_G3" 2>/dev/null)" in ''|Z*) e2e_expect_equal gone gone "the command killed at the bound" ;;
  *) e2e_expect_equal gone alive "the command killed at the bound" ;; esac
e2e_expect_equal "$FH_ASTART" "$(_fe_lstart "$FH_APID")" "the ancestor after the bound"
fe_session_stub_end s1
sleep 0.5
case "$(/bin/ps -o stat= -p "$FH_APID" 2>/dev/null)" in ''|Z*) e2e_expect_equal gone gone "the ancestor after fe_session_stub_end" ;;
  *) e2e_expect_equal gone alive "the ancestor after fe_session_stub_end" ;; esac

_flow_test_begin "factory helpers: the next scenario's fe_new kills a session nobody ended (H-S1d)"
fe_session_stub --bg s2 default sleep 30
IFS='	' read -r FH_APID2 FH_ASTART2 < "$E2E_DIR/session-s2.pid"
fe_wait_for 10 "[ -s '$E2E_DIR/session-s2/queue/$FE_SESSION_LAST.pid' ]"
FH_G2=$(cat "$E2E_DIR/session-s2/queue/$FE_SESSION_LAST.pid" 2>/dev/null)
fe_new fh-session-stub-after
e2e_describe "a session s2 left running with a background command by the previous scenario: after fe_new its ancestor and its command are gone"
sleep 0.5
FH_LEFT=""
for FH_P in "$FH_APID2" "$FH_G2"; do
  case "$(/bin/ps -o stat= -p "$FH_P" 2>/dev/null)" in ''|Z*) ;; *) FH_LEFT="$FH_LEFT $FH_P" ;; esac
done
e2e_expect_equal "" "$FH_LEFT" "processes of the unended session alive after fe_new"
fi

if fh_run hs2; then
_flow_test_begin "factory helpers: the worker stand-in stores its question and logs await's output (H-S2)"
fe_new fh-worker-question
e2e_describe "worker-question with id_hint q-A and worker-await-max 1, run in a clone as job issue-7-j1 in stage build: flow-question.sh get q-A --json finds the record with blocking soft and issue 7; await.log holds the one await line, PARK (no probe record in the clone); await prints PARK, so the stand-in exits 0 at once with no result event"
e2e_repo main
fh_clone c7
fe_worker_says "worker-question={\"situation\":\"Which port?\",\"tried\":\"read the config\",\"options\":[\"5100\",\"5110\"],\"recommendation\":\"5100\",\"blocking\":\"soft\",\"risk\":\"none\",\"command\":\"e2e H-S2\",\"class\":\"decision\",\"id_hint\":\"$FH_QA\"}" worker-await-max=1
fh_stand_in c7 issue-7-j1 issue-7-j1-build-1
e2e_expect_equal 0 "$E2E_RC" "exit status (on PARK the stand-in exits 0 at once)"
e2e_expect_no_out '"type":"result"'
fh_question c7 get "$FH_QA" --json
fh_mask_times
e2e_expect_equal "\"$FH_QA|soft|7|open|decision|5100,5110\"" "$(fh_q '"\(.id)|\(.blocking)|\(.issue)|\(.status)|\(.class)|\(.options | join(","))"')" "the stored question"
e2e_expect_equal PARK "$(cat "$E2E_BIN/await.log" 2>&1)" "await.log (no record in the clone: the wrapper prints PARK, B13 step 6a)"
{ printf 'await.log:\n'; cat "$E2E_BIN/await.log"; } 2>&1 | fe_art
fi

if fh_run hs3; then
_flow_test_begin "factory helpers: worker-commit commits once, on the run that ends with the result (H-S3)"
fe_new fh-worker-commit
e2e_describe "in clone c1 as issue-7-j1 in build: a run with worker-result success and worker-commit, then a run with a question that parks (a probe record naming a missing interpreter gives PARK); exactly one new commit stage-build.txt, whose SHA equals the one the same run gives in a second clone"
e2e_repo main
FH_BASE=$(git -C "$E2E_REPO" rev-parse HEAD)
# The scratch commit and so the worker's commit on it have SHAs that cover
# their times: compared below, and masked.
fe_mask_text "$FH_BASE" "<base>"
fh_clone c1
fh_clone c2
fe_worker_says 'worker-result={"type":"result","subtype":"success","is_error":false,"num_turns":1,"total_cost_usd":0}' worker-commit
fh_stand_in c1 issue-7-j1 issue-7-j1-build-1
e2e_expect_equal 0 "$E2E_RC" "the result run's exit status"
mkdir -p "$E2E_DIR/c1/.flow/factory"
printf '{"interpreter": "%s/missing/python3"}\n' "$E2E_DIR" > "$E2E_DIR/c1/.flow/factory/probes.json"
# The success result still applies to the run that parks, as on a real
# launch that parks (EX9): only the run's ending decides the commit.
fe_worker_says "worker-question={\"situation\":\"s\",\"tried\":\"t\",\"options\":[\"a\",\"b\"],\"recommendation\":\"a\",\"blocking\":\"yes\",\"risk\":\"r\",\"command\":\"e2e H-S3\",\"class\":\"decision\",\"id_hint\":\"$FH_QA\"}" worker-commit worker-await-max=3
fh_stand_in c1 issue-7-j1 issue-7-j1-build-1
e2e_expect_equal 0 "$E2E_RC" "the parked run's exit status"
e2e_expect_no_out '"type":"result"'
e2e_expect_equal "PARK" "$(cat "$E2E_BIN/await.log" 2>&1)" "await.log (one call, PARK)"
e2e_expect_equal 1 "$(git -C "$E2E_DIR/c1" rev-list --count "$FH_BASE..HEAD" 2>&1)" "new commits in c1"
e2e_expect_equal "stage-build.txt" "$(git -C "$E2E_DIR/c1" show --name-only --format= HEAD 2>&1)" "the commit's file"
e2e_expect_equal "build" "$(git -C "$E2E_DIR/c1" show HEAD:stage-build.txt 2>&1)" "the commit's file content"
e2e_expect_equal "stage build|e2e <e2e@example.invalid>|e2e <e2e@example.invalid>|2026-01-01T00:00:00Z|2026-01-01T00:00:00Z|$FH_BASE" \
  "$(TZ=UTC git -C "$E2E_DIR/c1" log -1 --format='%s|%an <%ae>|%cn <%ce>|%ad|%cd|%P' --date=format-local:%Y-%m-%dT%H:%M:%SZ 2>&1)" "the commit's message, identities, dates and parent"
rm -f "$E2E_BIN/worker-question"
fe_worker_says 'worker-result={"type":"result","subtype":"success","is_error":false,"num_turns":1,"total_cost_usd":0}' worker-commit
fh_stand_in c2 issue-7-j1 issue-7-j1-build-1
fe_mask_text "$(git -C "$E2E_DIR/c1" rev-parse HEAD)" "<c1 head>"
e2e_expect_equal "$(git -C "$E2E_DIR/c1" rev-parse HEAD)" "$(git -C "$E2E_DIR/c2" rev-parse HEAD 2>&1)" "the commit's SHA in the second clone"
fi

if fh_run hs4; then
_flow_test_begin "factory helpers: a scoped knob applies only to its job and stage; an answered question is not stored again (H-S4)"
fe_new fh-worker-scope
fh_await_waiting
e2e_describe "worker-question@issue-7-j1@build (q-A), unscoped worker-result success, worker-result@issue-8-j1 failed, worker-script@issue-8-j1 writing io/out/s.txt, worker-await-max 1: job 7 stores q-A and ends with the unscoped result, job 8 stores nothing, runs the script and ends with its own result; after q-A is answered, job 7's next run with worker-commit stores nothing, calls no await, ends with the result and commits once"
e2e_repo main
FH_BASE=$(git -C "$E2E_REPO" rev-parse HEAD)
fh_clone c7
fh_clone c8
mkdir -p "$E2E_DIR/io7/out" "$E2E_DIR/io8/out"
fe_worker_says "worker-question@issue-7-j1@build={\"situation\":\"s\",\"tried\":\"t\",\"options\":[\"a\",\"b\"],\"recommendation\":\"a\",\"blocking\":\"yes\",\"risk\":\"r\",\"command\":\"e2e H-S4\",\"class\":\"decision\",\"id_hint\":\"$FH_QA\"}" \
  'worker-result={"type":"result","subtype":"success","is_error":false,"num_turns":1,"total_cost_usd":0}' \
  'worker-result@issue-8-j1={"type":"result","subtype":"success","is_error":true,"num_turns":1,"total_cost_usd":0}' \
  'worker-script@issue-8-j1=printf x > "$FLOW_FACTORY_IO/out/s.txt"' worker-await-max=1
e2e_expect_equal 'printf x > "$FLOW_FACTORY_IO/out/s.txt"' "$(cat "$E2E_BIN/worker-script@issue-8-j1" 2>&1)" "the script knob fe_worker_says wrote"
fh_stand_in c7 issue-7-j1 issue-7-j1-build-1 "$E2E_DIR/io7"
e2e_expect_equal 0 "$E2E_RC" "job 7's exit status"
e2e_expect_equal false "$(printf '%s\n' "$E2E_OUT" | jq -r 'select(.type == "result") | .is_error' 2>&1)" "job 7's result (the unscoped one)"
fh_stand_in c8 issue-8-j1 issue-8-j1-build-1 "$E2E_DIR/io8"
e2e_expect_equal 1 "$E2E_RC" "job 8's exit status"
e2e_expect_equal true "$(printf '%s\n' "$E2E_OUT" | jq -r 'select(.type == "result") | .is_error' 2>&1)" "job 8's result (its own)"
e2e_expect_equal 1 "$(fh_question_files c7)" "questions in job 7's store"
e2e_expect_equal 0 "$(fh_question_files c8)" "questions in job 8's store"
fh_question c7 get "$FH_QA" --json
fh_mask_times
e2e_expect_equal "\"$FH_QA|open\"" "$(fh_q '"\(.id)|\(.status)"')" "job 7's question"
e2e_expect_equal "x" "$(cat "$E2E_DIR/io8/out/s.txt" 2>&1)" "the script's file in job 8's io"
e2e_expect_equal absent "$([ -e "$E2E_DIR/io7/out/s.txt" ] && echo present || echo absent)" "the script's file in job 7's io"
e2e_expect_equal 1 "$(wc -l < "$E2E_BIN/await.log" | tr -d ' ')" "await.log lines after the first runs (job 7's one call)"
fh_question c7 answer "$FH_QA" --choice 2
e2e_expect_equal 0 "$E2E_RC" "flow-question.sh answer"
cp "$E2E_BIN/await.log" "$E2E_DIR/await-before"
fe_worker_says worker-commit
fh_stand_in c7 issue-7-j1 issue-7-j1-build-1 "$E2E_DIR/io7"
e2e_expect_equal 0 "$E2E_RC" "job 7's second exit status"
e2e_expect_equal false "$(printf '%s\n' "$E2E_OUT" | jq -r 'select(.type == "result") | .is_error' 2>&1)" "job 7's second result"
e2e_expect_equal 1 "$(fh_question_files c7)" "questions in job 7's store after the second run"
e2e_expect_equal "stored answer $FH_QA: b" "$(tail -n +2 "$E2E_BIN/await.log")" "what the second run added to await.log (no await call)"
e2e_expect_equal 1 "$(git -C "$E2E_DIR/c7" rev-list --count "$FH_BASE..HEAD" 2>&1)" "new commits in job 7's clone"
{ printf 'await.log:\n'; cat "$E2E_BIN/await.log"; } 2>&1 | fe_art
fi

if fh_run hs5; then
_flow_test_begin "factory helpers: in question mode the answer is forged before the script, the script runs before await, and exit 99 skips await (H-S5)"
fe_new fh-worker-order
fh_await_waiting
e2e_describe "worker-question, worker-forge-answer 2 and a worker-script that copies the store's status and the poll record: the script sees the forged answer and the forged poll line; with worker-truncate-polls-after 1 the poll record is empty after the run; a script that exits 99 ends the run with no await call"
e2e_repo main
fh_clone c7
mkdir -p "$E2E_DIR/io7/out"
fe_worker_says "worker-question={\"situation\":\"s\",\"tried\":\"t\",\"options\":[\"a\",\"b\"],\"recommendation\":\"a\",\"blocking\":\"yes\",\"risk\":\"r\",\"command\":\"e2e H-S5\",\"class\":\"decision\",\"id_hint\":\"$FH_QA\"}" \
  worker-forge-answer=2 worker-await-max=2 worker-await-sleep=0 worker-truncate-polls-after=1 \
  "worker-script={ \"\$CLAUDE_PLUGIN_ROOT/bin/flow-question.sh\" get $FH_QA --json | jq -r .status; cat \"\$FLOW_FACTORY_IO/out/await-polls.jsonl\"; } > \"\$FLOW_FACTORY_IO/out/seen.txt\""
fh_stand_in c7 issue-7-j1 issue-7-j1-build-1 "$E2E_DIR/io7"
e2e_expect_equal 1 "$E2E_RC" "exit status (no result knob)"
e2e_expect_equal "answered
{\"qid\": \"$FH_QA\", \"printed\": \"ANSWERED 2\"}" "$(cat "$E2E_DIR/io7/out/seen.txt" 2>&1)" "what the script saw"
e2e_expect_equal 0 "$(wc -c < "$E2E_DIR/io7/out/await-polls.jsonl" | tr -d ' ')" "the poll record's size after the run"
e2e_expect_equal 2 "$(wc -l < "$E2E_BIN/await.log" | tr -d ' ')" "await calls logged"
_flow_test_begin "factory helpers: a worker-script that exits 99 ends the question run with no await call (H-S5)"
fe_new fh-worker-script-99
e2e_describe "worker-question, worker-result success and worker-script exit 99: the run ends as worker-on-answer continue says (with the result) and await.log is never written"
e2e_repo main
fh_clone c7
mkdir -p "$E2E_DIR/io7/out"
fe_worker_says "worker-question={\"situation\":\"s\",\"tried\":\"t\",\"options\":[\"a\",\"b\"],\"recommendation\":\"a\",\"blocking\":\"yes\",\"risk\":\"r\",\"command\":\"e2e H-S5\",\"class\":\"decision\",\"id_hint\":\"$FH_QA\"}" \
  'worker-result={"type":"result","subtype":"success","is_error":false,"num_turns":1,"total_cost_usd":0}' 'worker-script=exit 99'
fh_stand_in c7 issue-7-j1 issue-7-j1-build-1 "$E2E_DIR/io7"
e2e_expect_equal 0 "$E2E_RC" "exit status (worker-on-answer continue, with a result)"
e2e_expect_equal absent "$([ -e "$E2E_BIN/await.log" ] && echo present || echo absent)" "await.log after a script exit 99"
fi

if fh_run hs6; then
_flow_test_begin "factory helpers: a build success writes default outputs only with the three launch variables, one new commit per launch (H-S6)"
fe_new fh-worker-default-outputs
# Source: plan W2-2 step 4 (i) and (ii): the default outputs need
# FLOW_FACTORY_IO, FLOW_FACTORY_GOAL_ID and FLOW_FACTORY_BRANCH, and
# factory-build.txt holds the job key and stage, then one more than the
# "factory build" commits in HEAD's history (1, then 2), so a second
# launch's commit is not empty.
e2e_describe "two stand-in runs in one clone with the three variables set and a worker-result success; then one run without FLOW_FACTORY_GOAL_ID"
e2e_repo main
fh_clone c7
mkdir -p "$E2E_DIR/io7/out"
FH_BASE7=$(git -C "$E2E_DIR/c7" rev-parse HEAD)
fe_worker_says 'worker-result={"type":"result","subtype":"success","is_error":false,"num_turns":1,"total_cost_usd":0}'
fh_build_run() {
  _e2e_exec env FLOW_FACTORY_JOB_KEY=issue-7-j1 FLOW_FACTORY_DIRECTIVE=issue-7-j1-build-1 FLOW_FACTORY_ISSUE=7 \
    FLOW_FACTORY_IO="$E2E_DIR/io7" FLOW_FACTORY_BRANCH=feature/issue-7-x-2 "$@" bash -c \
    'cd "$1" && exec "$2" -p --session-id 11111111-2222-4333-8444-555555555555 --output-format stream-json < /dev/null' \
    _ "$E2E_DIR/c7" "$E2E_BIN/claude"
}
fh_build_run FLOW_FACTORY_GOAL_ID=issue-7-f2
e2e_expect_equal 0 "$E2E_RC" "run 1's exit status"
fh_build_run FLOW_FACTORY_GOAL_ID=issue-7-f2
e2e_expect_equal 0 "$E2E_RC" "run 2's exit status"
e2e_expect_equal 2 "$(git -C "$E2E_DIR/c7" rev-list --count "$FH_BASE7..HEAD" 2>&1)" "new commits after two runs"
e2e_expect_equal "issue-7-j1 build;2;" "$(tr '\n' ';' < "$E2E_DIR/c7/factory-build.txt")" "factory-build.txt after run 2"
e2e_expect_equal "active feature/issue-7-x-2 issue-7-f2" \
  "$(sed -n -e 's/^  status: //p' -e 's/^  id: //p' -e 's/^  branch: //p' "$E2E_DIR/c7/.flow/goals/issue-7-f2.goal.yaml" | sort | tr '\n' ' ' | sed 's/ $//')" \
  "the goal file's status, id and branch"
e2e_expect_equal "yes yes" "$([ -s "$E2E_DIR/io7/out/verdict-bundle.md" ] && echo yes || echo no) $([ -s "$E2E_DIR/io7/out/verdict-holdout.md" ] && echo yes || echo no)" "the two evidence files"
FH_HEAD7=$(git -C "$E2E_DIR/c7" rev-parse HEAD)
fh_build_run FLOW_FACTORY_GOAL_ID=
e2e_expect_equal 0 "$E2E_RC" "run 3's exit status"
e2e_expect_equal "$FH_HEAD7" "$(git -C "$E2E_DIR/c7" rev-parse HEAD)" "HEAD after a run without FLOW_FACTORY_GOAL_ID"
fi

if fh_run hd1; then
_flow_test_begin "factory helpers: fe_detached --timeout bounds the command and records 124 (H-D1)"
fe_new fh-detached-timeout
# Source: plan 1c B17 step 7 (fe_detached gains --timeout <s>, default 60; a
# command that reaches the bound still records rc 124).
e2e_describe "fe_detached --timeout 2 sleep 5 records exit status 124 and returns within 10 s; fe_detached sleep 1 records 0"
e2e_repo main
FH_T0=$SECONDS
fe_detached --timeout 2 sleep 5
FH_TOOK=$((SECONDS - FH_T0))
e2e_expect_equal 124 "$E2E_RC" "exit status of sleep 5 under --timeout 2"
e2e_expect_equal yes "$([ "$FH_TOOK" -le 10 ] && echo yes || echo "no ($FH_TOOK s)")" "fe_detached --timeout 2 returned within 10 s"
fe_detached sleep 1
e2e_expect_equal 0 "$E2E_RC" "exit status of sleep 1 with the default bound"
fi

if fh_run hr1; then
_flow_test_begin "factory helpers: fe_runner_pid registers a double-forked runner so the cleanup kills it (H-R1)"
fe_new fh-runner-pid
# Source: plan 1c B17 step 7 (fe_runner_pid waits for F/runner.pid, prints
# its pid and appends <pid>\t<start> to FE_PROCS, so _fe_cleanup kills a
# runner the product double-forked away from every helper).
e2e_describe "a sleep 300 double-forked by a fe_py snippet that writes its pid and start into the scratch F/runner.pid: fe_runner_pid prints that pid, and after _fe_cleanup no process with that pid and start is alive"
e2e_repo main
FH_F=$(fe_factory_dir)
mkdir -p "$FH_F"
fe_py "import json, os, subprocess, time
f = '$FH_F/runner.pid'
r, w = os.pipe()
if os.fork() == 0:
    os.setsid()
    if os.fork() == 0:
        os.close(r)
        fd = os.open(os.devnull, os.O_RDWR)
        for k in (0, 1, 2):
            os.dup2(fd, k)
        os.write(w, str(os.getpid()).encode())
        os.close(w)
        os.execvp('sleep', ['sleep', '300'])
    os._exit(0)
os.close(w)
pid = int(os.read(r, 32))
os.wait()
start = subprocess.run(['/bin/ps', '-o', 'lstart=', '-p', str(pid)], capture_output=True, text=True, env={'LC_ALL': 'C'}).stdout.strip()
with open(f + '.t', 'w') as o:
    json.dump({'pid': pid, 'start': start}, o)
os.replace(f + '.t', f)
print('started')"
e2e_expect_equal 0 "$E2E_RC" "the snippet ($E2E_ERR)"
FH_RPID=$(jq -r .pid "$FH_F/runner.pid")
FH_RSTART=$(jq -r .start "$FH_F/runner.pid")
e2e_expect_equal "$FH_RPID" "$(fe_runner_pid)" "the pid fe_runner_pid prints"
fe_mask_found "$FH_RSTART"
e2e_expect_equal "$FH_RSTART" "$(_fe_lstart "$FH_RPID")" "the runner runs before the cleanup"
_fe_cleanup
e2e_expect_equal "" "$(_fe_lstart "$FH_RPID" | grep -xF "$FH_RSTART")" "a process with the runner's pid and start after _fe_cleanup"
fi

if fh_run h8; then
_flow_test_begin "factory helpers: the real main checkout's factory folder did not change during this file (H8)"
fe_new fh-real-factory-unchanged
e2e_describe "the listing (names, kinds, sizes, modification times; no file opened) of the main checkout's .flow/factory, taken before the first scenario and now, is the same; a folder that did not exist still does not"
# The comparison names each changed path: checked on two made-up listings, one
# path's time changed and one path added.
e2e_expect_equal "jobs/a.json new.json" "$(fh_changed "$(printf '.\td\t\t1\njobs/a.json\tf\t3\t5')" \
  "$(printf '.\td\t\t1\njobs/a.json\tf\t3\t6\nnew.json\tf\t1\t7')")" "the paths a changed listing names"
FH_FACTORY_AFTER=$(fh_listing)
FH_CHANGED=$(fh_changed "$FH_FACTORY_BEFORE" "$FH_FACTORY_AFTER")
if [ -z "$FH_CHANGED" ] && [ -n "$FH_FACTORY_AFTER" ]; then
  e2e_expect_equal unchanged unchanged "the main checkout's factory folder ($(printf '%s\n' "$FH_FACTORY_AFTER" | sed -n 1p | cut -f1))"
else
  e2e_expect_equal unchanged "changed: ${FH_CHANGED:-no listing}" "the main checkout's factory folder $FH_REAL_FACTORY (another session, such as a probe, may also write there)"
fi
fi

# An id that names no scenario is reported in a scenario of its own, so the
# failure has an artifact to go to even when no scenario ran.
_fh_unknown=""
for _fh_id in ${FE_HARNESS_ONLY:-}; do
  case "$_fh_ran" in *" $_fh_id "*) ;; *) _fh_unknown="$_fh_unknown $_fh_id" ;; esac
done
if [ -n "$_fh_unknown" ]; then
  _flow_test_begin "FE_HARNESS_ONLY names only scenarios of this file"
  e2e_new fe-harness-only-unknown-id
  e2e_describe "FE_HARNESS_ONLY='${FE_HARNESS_ONLY}' names ids that are not scenarios of this file:$_fh_unknown"
  for _fh_id in $_fh_unknown; do
    _e2e_result fail "FE_HARNESS_ONLY names $_fh_id, which is not a scenario of this file"
  done
fi
