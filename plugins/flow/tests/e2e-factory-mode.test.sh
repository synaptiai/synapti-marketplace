# shellcheck shell=bash
# Factory mode: who is a worker, what `flow-factory.sh context --mode`
# answers, how the commands' readers of the ask policy stop, and that off
# mode is unchanged (phase 1d, #357; design-step D-01, D-02, D-03, D-05,
# D-21, D-27, D-30, D-31).
# flow-test: own-part
#
# A process is a worker when any of FLOW_FACTORY_JOB, FLOW_FACTORY_DIRECTIVE
# or FLOW_FACTORY_IO is set (D-01, _flow_factory_caller.WORKER_VARS). For a
# worker, `context --mode` prints exactly one line FACTORY_MODE=on|invalid and
# exits 0 whatever happens (D-02); `on` only when D-03's eight checks hold, in
# order: variables, job_key, factory_dir, job, io, lease, worktree/toplevel,
# then the four FLOW_FACTORY_* values job.json names. No check reads the
# process ancestry, so a worker in the sandbox, where /bin/ps cannot run, is
# told `on`. A job clone carries the key flow.factoryClone (written by
# prepare's _new_clone), and the cwd lookups of the wrapper and of
# _flow_factory_caller treat a repository with that key, or one nested in
# such a repository, as having no factory (D-21). Fences reach the mode only
# through bin/flow-worker-mode.sh, and no fence of a changed command or skill
# names the factory (D-27).
#
# Ways it can be wrong, written down before the checks:
#   FM-F1  a process with only FLOW_FACTORY_IO set is told off, or the off
#          path starts Python (D-01)
#   FM-F2  a worker whose /bin/ps cannot run (the sandbox) is told invalid:
#          the job source still needs the launcher ancestry (D-03)
#   FM-F3  a caller outside the job's clone, or one whose lease is revoked or
#          older than leaseSeconds, is told on (D-03 checks 6 and 7)
#   FM-F4  another job's io folder is accepted (D-03 check 5)
#   FM-F5  a wrapper refusal (no probe record) or a dispatcher refusal
#          (not_built) reaches the caller as FACTORY_REFUSED and exit 5, not
#          as one mode line and exit 0 (D-02)
#   FM-F6  two live jobs make a valid worker invalid: the job is taken as "the
#          one live job with a writable io folder" instead of the one the
#          variables name (D-03)
#   FM-F7  a FLOW_FACTORY_* value that differs from job.json is accepted
#   FM-F8  a probe record planted inside a job clone is read: prepare writes
#          no clone key, or a cwd lookup (the wrapper's or the caller
#          module's) does not check it, so context --mode and await read the
#          planted factory and status runs its interpreter (D-21)
#   FM-F9  the clone key is checked only in the repository the lookup found,
#          so a repository nested in the clone hides it (D-21)
#   FM-F10 flow-worker-mode.sh takes arguments, or answers otherwise than the
#          wrapper
#   FM-F11 the wrapper's shell copies of the worker variables differ from
#          WORKER_VARS, or the person module keeps a list of its own
#   FM-F12 a fence of start, pr, commit, review, address, resolve or the four
#          changed skills is denied by tier-gate with no factory, with one,
#          without jq or in a valid worker; writes a session mode record in a
#          repository with no factory; or names the factory (D-27)
#   FM-F13 status --issue N is parsed but lists every job, or accepts a value
#          that is not a positive integer; the --json jobs lack spec_file or
#          spec_commit, or always carry null there (D-21, W3-2's ask text)
#   FM-F14 flow-live-job.sh prints a line when the issue has no job or a
#          terminal one, misses a live job in a state other than build,
#          takes another argument shape, or hides a refusal (D-21)
#   FM-F15 flow-live-job.sh run from a job clone, or from a repository nested
#          in one, reads a factory planted there instead of printing
#          `factory: unavailable (job_clone)` (D-21)
#   FM-F16 flow-live-job.sh takes status output that is not one status JSON
#          document (two jobs, a key or state that is not a string, lists
#          that are not arrays, text that is not JSON, JSON followed by more
#          text, two documents) as a live job or as no job, or hides a status
#          that exited non-zero without a refusal line (D-21)
#   FM-F17 a reader of the ask policy (the ten ASK_POLICY_BLOCKs and
#          resume's RESUME_QUESTIONS_BLOCK) prints halt with no stop line
#          after it, shows questions before stopping, or its fallback gives
#          attended in a worker or autonomous for a mode script that cannot
#          start (D-05)
#   FM-F18 a shell site in bin/ or hooks/ that decides "worker" tests only
#          some of the three variables (D-30)
#   FM-F19 with no worker variable, a fence of a changed command or skill
#          prints on stdout or stderr, or exits, otherwise than at the base
#          commit 57c9667b, or the comparison runs the base side with this
#          tree's scripts (D-31)
#   FM-F20 a ! fence of a command or skill holds rm with a variable in
#          its operands, which Claude Code refuses at load whatever the
#          permission mode, or the scan that looks for one reads no fence
#          (D-06)
#
# FM_ONLY="<id> <id> ..." runs only those scenarios; an id that names no
# scenario fails the file.

{ [ -n "${REPO_ROOT:-}" ] && declare -F _flow_assert_fail >/dev/null \
    && source "$REPO_ROOT/plugins/flow/tests/lib/e2e.sh"; } || {
  printf '%s\n' "cannot load tests/lib/e2e.sh; run this file with plugins/flow/tests/run.sh" >&2
  return 1 2>/dev/null; exit 1
}
# shellcheck source=lib/factory-e2e.sh
source "$REPO_ROOT/plugins/flow/tests/lib/factory-e2e.sh"

# FM_ONLY="<id> <id> ..." runs only those scenarios; an id that names no
# scenario fails the file.
_fm_ran=" "
fm_run() {
  [ -z "${FM_ONLY:-}" ] || case " $FM_ONLY " in *" $1 "*) ;; *) return 1 ;; esac
  _fm_ran="$_fm_ran$1 "
}

FM_D7=issue-7-j1-build-1

# ---------------------------------------------------------------- helpers
# fm_at <offset seconds> — a UTC time now + offset, as the engine writes it.
fm_at() { "$(fe_python)" -I -c 'import sys, time; print(time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() + int(sys.argv[1]))))' "$1"; }
# fm_phys <dir> — the folder's real path.
fm_phys() { (cd "$1" && pwd -P); }
# fm_spell <path> — a path below the scenario folder as the scratch root
# spells it (_e2e_exec runs only below that spelling).
fm_spell() {
  local real
  real=$(fm_phys "$E2E_DIR")
  case "$1" in "$real"/*) printf '%s%s' "$E2E_DIR" "${1#"$real"}" ;; *) printf '%s' "$1" ;; esac
}
fm_wt() { printf '%s/area/worktrees/issue-%s' "$E2E_DIR" "$1"; }
fm_io() { printf '%s/area/jobs/issue-%s/io' "$(fm_phys "$E2E_DIR")" "$1"; }
# fm_lease <n> <heartbeat offset> [revoked] — job n's lease for its build
# directive, written by hand in the shape live_lease_jobs reads: a launcher
# pid no process has, so only its fields make it live.
fm_lease() {
  local n="$1" at rev=null
  at=$(fm_at "$2")
  [ "${3:-}" = revoked ] && rev="\"$at\""
  mkdir -p "$FM_F/jobs/issue-$n/directives"
  jq -n --arg d "issue-$n-j1-build-1" --arg at "$at" --argjson rev "$rev" \
    '{directive: $d, kind: "worker", host: "h", launcher_pid: 999999, launcher_start: "Thu Jan  1 00:00:00 1970",
      started_at: $at, heartbeat_at: $at, child_pid: null, child_pgid: null, child_start: null, revoked_at: $rev}' \
    > "$FM_F/jobs/issue-$n/directives/issue-$n-j1-build-1.lease.json"
  printf 'lease: job %s, heartbeat now%+ds%s\n' "$n" "$2" "${3:+, revoked}" | _e2e_art
}
# fm_job <n> — job n in build with its clone (fe_job_clone: no clone key), its
# current directive issue-<n>-j1-build-1 and a live lease.
fm_job() {
  fe_job "$1" build "d['directive'] = 'issue-$1-j1-build-1'"
  fe_job_clone "$1"
  fe_directive "issue-$1-j1-build-1"
  fm_lease "$1" 0
}
# fm_seed [no-record] — the main checkout (with a probe record unless
# no-record) and job 7 of fm_job.
fm_seed() {
  e2e_repo main
  [ "${1:-}" = no-record ] || fe_record
  FM_F=$(fe_factory_dir)
  FM_MAIN="$E2E_REPO"
  fm_job 7
}
# fm_nops — run a plugin copy whose wrapper and caller module run a ps that
# fails as the macOS sandbox refuses /bin/ps (exit 126), the stand-in EX-A4
# uses (e2e-factory-executors.test.sh).
fm_nops() {
  e2e_copy_plugin "$E2E_PLUGIN_DIR" "$E2E_DIR/plugin" || _e2e_result fail "copied the plugin"
  E2E_ACTIVE_PLUGIN="$E2E_DIR/plugin"
  FM_PS="$E2E_DIR/ps-denied"
  printf '#!/bin/bash\nprintf "%%s\\n" "$*" >> %q\nprintf "%%s\\n" "/bin/bash: /bin/ps: Operation not permitted" >&2\nexit 126\n' "$E2E_DIR/ps-calls.log" > "$FM_PS"
  chmod +x "$FM_PS"
  sed -i.bak "s|/bin/ps|$FM_PS|g" "$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh"
  sed -i.bak "s|^PS = \"/bin/ps\"$|PS = \"$FM_PS\"|" "$E2E_ACTIVE_PLUGIN/bin/_flow_factory_caller.py"
  rm -f "$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh.bak" "$E2E_ACTIVE_PLUGIN/bin/_flow_factory_caller.py.bak"
  e2e_expect_equal 0 "$(grep -c ' /bin/ps' "$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh")" "the copy's wrapper runs no /bin/ps"
  e2e_expect_equal 1 "$(grep -c "^PS = \"$FM_PS\"\$" "$E2E_ACTIVE_PLUGIN/bin/_flow_factory_caller.py")" "the copy's caller names the refused ps"
  # The copy's wrapper names the stand-in by its scratch path, so its sha256
  # differs between runs; the artifact names it by a fixed token.
  fe_mask_text "$(_e2e_sha256 "$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh")" "<sha256 of the ps-refused wrapper>"
  printf 'plugin: a copy whose /bin/ps is refused (exit 126)\n' | _e2e_art
}
# fm_in <cwd> [NAME=value ...] <script> [arguments] — e2e_run_bin with <cwd>
# (scratch spelling) as the working directory.
fm_in() {
  local keep="$E2E_REPO"
  E2E_REPO="$1"; shift
  e2e_run_bin "$@"
  E2E_REPO="$keep"
}
# fm_ctx <n> <cwd> [NAME=value ...] — context --mode from <cwd> with job n's
# eight worker variables as the launcher sets them (worker_env); later
# NAME=value words override them.
fm_ctx() {
  local n="$1" cwd="$2"
  shift 2
  fm_in "$cwd" FLOW_FACTORY_JOB="issue-$n-j1" FLOW_FACTORY_DIRECTIVE="issue-$n-j1-build-1" \
    FLOW_FACTORY_IO="${FM_IO_OVERRIDE:-$(fm_io "$n")}" FLOW_FACTORY_MAIN="$FM_MAIN" FLOW_FACTORY_JOB_KEY="issue-$n-j1" \
    FLOW_FACTORY_ISSUE="$n" FLOW_FACTORY_BRANCH="feature/issue-$n-x-2" FLOW_FACTORY_GOAL_ID="issue-$n-f2" \
    "$@" bin/flow-factory.sh context --mode < /dev/null
}
# fm_expect <mode> [check] — exit 0, stdout exactly FACTORY_MODE=<mode>, and
# with a check, stderr exactly the line naming it.
fm_expect() {
  e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
  e2e_expect_equal "FACTORY_MODE=$1" "$E2E_OUT" "stdout is exactly one mode line"
  if [ -n "${2:-}" ]; then
    e2e_expect_equal "flow-factory.sh context: check failed: $2" "$E2E_ERR" "stderr names the failed check"
  fi
}
# fm_has_err <text> — stderr holds the text.
fm_has_err() {
  case "$E2E_ERR" in
    *"$1"*) e2e_expect_equal yes yes "stderr holds $1" ;;
    *) e2e_expect_equal "stderr holding $1" "$E2E_ERR" "stderr" ;;
  esac
}

# fm_prep — job 7's clone made by the real prepare directive, as
# e2e-factory-clones seeds it (cl_prep, cl_launch): the main checkout with a
# probe record and a local bare origin, the factory enabled, job 7 in
# prepare, its prepare directive launched through the shipped wrapper. Then
# job.json is moved to build by hand with the result's prepared fields (row
# 11 would write them on a later pass), with a current build directive and a
# live lease. Sets FM_WT (scratch spelling), FM_IO, FM_BRANCH, FM_GOAL.
fm_prep() {
  local pd=issue-7-j1-prepare-1 res lp
  e2e_repo main
  fe_record
  fe_enable
  FM_F=$(fe_factory_dir)
  FM_MAIN="$E2E_REPO"
  fe_job 7 prepare "d['vouch_at'] = '2026-11-16T00:00:00Z'; d['branch'] = None; d['goal_id'] = None; d['worktree'] = None; d['io_dir'] = None; d['directive'] = '$pd'; d['holds_slot'] = True; d['slot'] = 0"
  fe_directive "$pd" "d['kind'] = 'directive'; d['session_id'] = None; d['prompt_template'] = None; d['allowed_tools'] = None; d['timeout_seconds'] = 1800"
  e2e_run_bin bin/flow-factory.sh launch "$pd"
  e2e_expect_line "LAUNCHED directive=$pd"
  res="$FM_F/jobs/issue-7/results/$pd.json"
  fe_wait_for 90 "[ -f '$res' ]" || return 1
  lp=$(jq -r '.launcher_pid // empty' "$FM_F/jobs/issue-7/directives/$pd.lease.json" 2>/dev/null)
  [ -z "$lp" ] || fe_wait_for 15 "! kill -0 $lp 2>/dev/null"
  e2e_expect_equal "completed" "$(jq -r .outcome "$res" 2>/dev/null)" "the prepare result"
  FM_WT=$(fm_spell "$(jq -r .prepared.worktree "$res")")
  FM_IO=$(jq -r .prepared.io_dir "$res")
  FM_BRANCH=$(jq -r .prepared.branch "$res")
  FM_GOAL=$(jq -r .prepared.goal_id "$res")
  fe_mask_text "$(printf '%s' "$(fm_phys "$E2E_REPO")" | { shasum -a 256 2>/dev/null || sha256sum; } | cut -c1-12)" "<hash>"
  fe_mask_text "$(fm_phys "$E2E_DIR")" "<scratch>"
  fe_mask_text "$E2E_DIR" "<scratch>"
  fe_py "import json
p = '$FM_F/jobs/issue-7/job.json'
d = json.load(open(p))
d.update(state='build', directive='$FM_D7', worktree=json.load(open('$res'))['prepared']['worktree'],
         io_dir='$FM_IO', branch='$FM_BRANCH', goal_id='$FM_GOAL')
json.dump(d, open(p, 'w'), indent=1)
print('job moved to build')"
  e2e_expect_line "job moved to build"
  fe_directive "$FM_D7"
  fm_lease 7 0
}
# fm_prep_ctx [NAME=value ...] — context --mode from the prepared clone with
# its worker variables.
fm_prep_ctx() {
  fm_in "$FM_WT" FLOW_FACTORY_JOB=issue-7-j1 FLOW_FACTORY_DIRECTIVE="$FM_D7" FLOW_FACTORY_IO="$FM_IO" \
    FLOW_FACTORY_MAIN="$FM_MAIN" FLOW_FACTORY_JOB_KEY=issue-7-j1 FLOW_FACTORY_ISSUE=7 FLOW_FACTORY_BRANCH="$FM_BRANCH" \
    FLOW_FACTORY_GOAL_ID="$FM_GOAL" "$@" bin/flow-factory.sh context --mode < /dev/null
}
# fm_plant <folder> — a probe record copied from the real one (so it names
# the real interpreter, which ff_vetted accepts) into <folder>/.flow/factory,
# hidden by a .gitignore of *.
fm_plant() {
  mkdir -p "$1/.flow/factory"
  cp "$FM_F/probes.json" "$1/.flow/factory/probes.json"
  printf '*\n' > "$1/.flow/factory/.gitignore"
  printf 'planted: a copy of the probe record in %s/.flow/factory\n' "$(fm_spell "$1")" | fe_art
}

# ---------------------------------------------------------------- FM-CTX1
if fm_run FM-CTX1; then
_flow_test_begin "factory mode: only FLOW_FACTORY_IO set is a worker, told invalid at the variables check (FM-CTX1, D-01)"
fe_new fm-ctx1-io-only
# Source: design-step D-01 (any of JOB, DIRECTIVE, IO marks a worker; the
# wrapper's fast path tests all three); D-03 check 1 (all four of JOB,
# DIRECTIVE, IO, MAIN set, named `variables`). Risk row "which variables mark
# a worker": wrong version gives FACTORY_MODE=off.
e2e_describe "a valid probe record and job 7; only FLOW_FACTORY_IO set (to a folder that does not exist), from the main checkout"
fm_seed
e2e_run_bin FLOW_FACTORY_IO="$E2E_DIR/x" bin/flow-factory.sh context --mode < /dev/null
fm_expect invalid variables
fi

# ---------------------------------------------------------------- FM-CTX2..6, 10
if fm_run FM-CTX2 || fm_run FM-CTX3 || fm_run FM-CTX4 || fm_run FM-CTX5 || fm_run FM-CTX6 || fm_run FM-CTX10; then
_flow_test_begin "factory mode: with ps refused, a valid worker in its clone is on; each failed check gives invalid naming it (FM-CTX2-6, FM-CTX10, D-03)"
fe_new fm-ctx2-checks
# Source: design-step D-03 (the eight checks, in order, each naming itself on
# stderr; no ancestry read; lease live by its fields within leaseSeconds,
# default 180 s, the rule live_lease_jobs applies); risk row "context --mode
# job binding" (cwd the main checkout: invalid, `toplevel`; lease revoked:
# invalid, `lease`).
e2e_describe "a plugin copy whose /bin/ps is refused; job 7 in build with its clone, current directive $FM_D7 and a live lease (heartbeat now); job 8 in build for its io folder"
fm_seed
fe_job 8 build
fm_nops
if fm_run FM-CTX2; then
  e2e_describe "(FM-CTX2) the eight variables of job 7, from its clone"
  fm_ctx 7 "$(fm_wt 7)"
  fm_expect on
  e2e_expect_equal "" "$E2E_ERR" "stderr is empty"
  e2e_expect_equal yes "$([ -s "$E2E_DIR/ps-calls.log" ] && echo yes || echo no)" "the refused ps was tried"
fi
if fm_run FM-CTX3; then
  e2e_describe "(FM-CTX3) the same variables, from the main checkout"
  fm_ctx 7 "$E2E_REPO"
  fm_expect invalid toplevel
fi
if fm_run FM-CTX6; then
  e2e_describe "(FM-CTX6) FLOW_FACTORY_IO names job 8's io folder"
  FM_IO_OVERRIDE=$(fm_io 8) fm_ctx 7 "$(fm_wt 7)"
  fm_expect invalid io
fi
if fm_run FM-CTX10; then
  e2e_describe "(FM-CTX10) FLOW_FACTORY_GOAL_ID=issue-7-f9 while job.json says issue-7-f2"
  fm_ctx 7 "$(fm_wt 7)" FLOW_FACTORY_GOAL_ID=issue-7-f9
  fm_expect invalid FLOW_FACTORY_GOAL_ID
fi
if fm_run FM-CTX4; then
  e2e_describe "(FM-CTX4) the lease revoked"
  fm_lease 7 0 revoked
  fm_ctx 7 "$(fm_wt 7)"
  fm_expect invalid lease
fi
if fm_run FM-CTX5; then
  e2e_describe "(FM-CTX5) the lease's heartbeat 400 s old (leaseSeconds unset: 180)"
  fm_lease 7 -400
  fm_ctx 7 "$(fm_wt 7)"
  fm_expect invalid lease
  e2e_describe "(FM-CTX5) control: the heartbeat 60 s old is within 180 s"
  fm_lease 7 -60
  fm_ctx 7 "$(fm_wt 7)"
  fm_expect on
fi
fi

# ---------------------------------------------------------------- FM-CTX7
if fm_run FM-CTX7; then
_flow_test_begin "factory mode: a worker with no probe record anywhere gets one invalid line, exit 0 (FM-CTX7, D-02)"
fe_new fm-ctx7-no-record
# Source: design-step D-02 (a wrapper refusal prints FACTORY_MODE=invalid for
# context --mode, the reason on stderr, exit 0); D-03 check 3 (the cwd's
# factory, else FLOW_FACTORY_MAIN's, as for await).
e2e_describe "a plugin copy whose /bin/ps is refused; job 7 with its clone and no probe record in the main checkout; the eight variables, from the clone"
fm_seed no-record
fm_nops
fm_ctx 7 "$(fm_wt 7)"
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_equal "FACTORY_MODE=invalid" "$E2E_OUT" "stdout is exactly one mode line"
fm_has_err no_probe_record
fi

# ---------------------------------------------------------------- FM-CTX8
if fm_run FM-CTX8; then
_flow_test_begin "factory mode: with no worker variable context --mode is off and starts no Python (FM-CTX8, D-01)"
fe_new fm-ctx8-off
# Source: design-step D-01 (not a worker when none of the three is set);
# design Invariant 1 (off mode is one shell exec of the fast path).
e2e_describe "a valid probe record; python3, python3.14 and python stand-ins that log first on PATH; FLOW_FACTORY_MAIN set alone"
e2e_repo main
fe_record
mkdir -p "$E2E_DIR/fake-python"
for FM_N in python3 python3.14 python; do
  printf '#!/bin/bash\nprintf "%%s %%s\\n" "$0" "$*" >> %q\nexit 0\n' "$E2E_DIR/python-ran" > "$E2E_DIR/fake-python/$FM_N"
  chmod +x "$E2E_DIR/fake-python/$FM_N"
done
e2e_run_bin PATH="$E2E_DIR/fake-python:$E2E_BIN:$PATH" FLOW_FACTORY_MAIN="$E2E_REPO" bin/flow-factory.sh context --mode < /dev/null
fm_expect off
e2e_expect_equal "" "$E2E_ERR" "stderr is empty"
e2e_expect_equal absent "$([ -e "$E2E_DIR/python-ran" ] && echo present || echo absent)" "the python log"
fi

# ---------------------------------------------------------------- FM-CTX9
if fm_run FM-CTX9; then
_flow_test_begin "factory mode: two live jobs; the variables of job 7 from its clone are on (FM-CTX9, D-03)"
fe_new fm-ctx9-two-jobs
# Source: design-step D-03 ("Unlike await, the job is the one the variables
# name, not the only writable live job, so two live jobs do not make every
# unsandboxed caller fail"). With ps refused and no sandbox both io folders
# are writable, so await's rule would find two.
e2e_describe "a plugin copy whose /bin/ps is refused; jobs 7 and 8 in build, each with a clone, its directive and a live lease; job 7's variables from its clone, then job 8's from its clone"
fm_seed
fm_job 8
fm_nops
fm_ctx 7 "$(fm_wt 7)"
fm_expect on
fm_ctx 8 "$(fm_wt 8)"
fm_expect on
fi

# ---------------------------------------------------------------- FM-CTX11
if fm_run FM-CTX11; then
_flow_test_begin "factory mode: a clone made by prepare carries the clone key, so a record planted in it is not read by context --mode, await or status (FM-CTX11, D-21)"
fe_new fm-ctx11-clone-key
# Source: design-step D-21 (_new_clone sets flow.factoryClone=issue-<N>
# before the config copy; ff_cwd_lookup refuses job_clone in its hard form
# and returns no factory in its soft form; _cwd_factory_dir returns None);
# D-03 check 3 (from a clone the factory is FLOW_FACTORY_MAIN's).
# EX-A4 (e2e-factory-executors.test.sh) for await from a clone: WAITING with a
# held hold record and a heartbeat record.
e2e_describe "job 7's clone made by the real prepare directive, then job 7 moved to build with a live lease; a plugin copy whose /bin/ps is refused; a copy of the real probe record planted in the clone's .flow/factory behind a .gitignore of *"
fm_prep
fm_nops
FM_REAL_WT=$(fm_phys "$FM_WT")
e2e_expect_equal "issue-7" "$(_fe_in_scratch git -C "$FM_REAL_WT" config --get flow.factoryClone 2>/dev/null)" "the clone's flow.factoryClone"
e2e_expect_equal "issue-7" "$(_fe_in_scratch git config -f "$FM_F/jobs/issue-7/clone-config/config" --get flow.factoryClone 2>/dev/null)" "the key in J/clone-config"
fm_plant "$FM_REAL_WT"
e2e_describe "context --mode with job 7's variables from the clone"
fm_prep_ctx
fm_expect on
e2e_describe "status --json from the clone (the hard lookup): refused job_clone"
fm_in "$FM_WT" bin/flow-factory.sh status --json < /dev/null
e2e_expect_equal "5 FACTORY_REFUSED=job_clone" "$E2E_RC $E2E_OUT" "status from the clone ($E2E_ERR)"
e2e_describe "await from the clone with job 7's variables: a held hold record of q-fm11 and a heartbeat record in the main checkout's factory; await reads that job, so prints WAITING"
mkdir -p "$FM_F/jobs/issue-7/questions" "$FM_F/executors"
jq -n --arg at "$(fm_at 0)" '{job: "issue-7-j1", id: "q-20261205T000000Z-0000aa", text: "Which port?", stage: "build",
  directive: "issue-7-j1-build-1", hold: "held", held_since: $at, polls: 0, poll_bytes: 0, answer_event: null}' \
  > "$FM_F/jobs/issue-7/questions/q-20261205T000000Z-0000aa.json"
jq -n --arg at "$(fm_at 0)" '{heartbeat_at: $at, claude_pid: 999998, claude_start: "x", session_id: "s1",
  permission_mode: "default", p9: "go", p14: "go"}' > "$FM_F/executors/interactive.json"
fm_in "$FM_WT" FLOW_FACTORY_JOB=issue-7-j1 FLOW_FACTORY_DIRECTIVE="$FM_D7" FLOW_FACTORY_IO="$FM_IO" \
  FLOW_FACTORY_MAIN="$FM_MAIN" FLOW_FACTORY_JOB_KEY=issue-7-j1 bin/flow-factory.sh await q-20261205T000000Z-0000aa --max-seconds 1 < /dev/null
e2e_expect_equal "0 WAITING" "$E2E_RC $E2E_OUT" "await from the clone ($E2E_ERR)"
fi

# ---------------------------------------------------------------- FM-CTX12
if fm_run FM-CTX12; then
_flow_test_begin "factory mode: the dispatcher's not_built refusal reaches a worker as one invalid line, exit 0 (FM-CTX12, D-02)"
fe_new fm-ctx12-not-built
# Source: design-step D-02 (the wrapper runs the interpreter as a child for
# context --mode and prints FACTORY_MODE=invalid when its stdout is not one
# mode line, the child's output on stderr).
e2e_describe "a plugin copy whose /bin/ps is refused and with no bin/_flow_factory_person.py; job 7 valid; its variables from its clone"
fm_seed
fm_nops
rm -f "$E2E_ACTIVE_PLUGIN/bin/_flow_factory_person.py"
fm_ctx 7 "$(fm_wt 7)"
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_equal "FACTORY_MODE=invalid" "$E2E_OUT" "stdout is exactly one mode line"
fm_has_err "FACTORY_REFUSED=not_built"
fi

# ---------------------------------------------------------------- FM-CTX13
if fm_run FM-CTX13; then
_flow_test_begin "factory mode: a repository nested in a job clone and hidden by a committed .gitignore line still counts as the clone (FM-CTX13, D-21)"
fe_new fm-ctx13-nested
# Source: design-step D-21 (the lookup checks each enclosing repository, from
# the folder above the found top up to /, because a worker can git init a
# nested repository, plant a record there and hide it with a committed
# .gitignore line; _cwd_factory_dir returns None the same way).
e2e_describe "job 7's clone made by the real prepare directive; in it a folder sub with its own git init and a planted copy of the probe record; a .gitignore line sub/ committed in the clone"
fm_prep
FM_REAL_WT=$(fm_phys "$FM_WT")
mkdir -p "$FM_REAL_WT/sub"
_fe_in_scratch git -C "$FM_REAL_WT/sub" init -q || _e2e_result fail "git init in the clone's sub folder"
fm_plant "$FM_REAL_WT/sub"
printf 'sub/\n' >> "$FM_REAL_WT/.gitignore"
{ _fe_in_scratch git -C "$FM_REAL_WT" add .gitignore && _fe_in_scratch git -C "$FM_REAL_WT" -c user.name=e2e -c user.email=e2e@example.invalid -c commit.gpgsign=false commit -q -m "ignore sub"; } \
  || _e2e_result fail "committed the .gitignore line in the clone"
e2e_expect_equal "" "$(_fe_in_scratch git -C "$FM_REAL_WT/sub" config --get flow.factoryClone 2>/dev/null)" "the nested repository has no key of its own"
fm_in "$FM_WT/sub" bin/flow-factory.sh status --json < /dev/null
e2e_expect_equal "5 FACTORY_REFUSED=job_clone" "$E2E_RC $E2E_OUT" "status from <clone>/sub ($E2E_ERR)"
FM_KEEP="$E2E_REPO"; E2E_REPO="$FM_WT/sub"
fe_py "import _flow_factory_caller as c
print('cwd factory', c._cwd_factory_dir())"
E2E_REPO="$FM_KEEP"
e2e_expect_line "cwd factory None"
# The nested repository's own config is the worker's to write: core.worktree
# naming a folder outside the clone moves what git reports as its toplevel
# there, so a walk that starts from that toplevel never reaches the clone.
# The walk starts from the caller's own folder instead.
e2e_describe "the nested repository's config sets core.worktree to a folder outside the clone; status and _cwd_factory_dir from <clone>/sub again"
mkdir -p "$E2E_DIR/outside"
_fe_in_scratch git -C "$FM_REAL_WT/sub" config core.worktree "$(fm_phys "$E2E_DIR/outside")" \
  || _e2e_result fail "set core.worktree in the nested repository"
e2e_expect_equal "$(fm_phys "$E2E_DIR/outside")" "$(_fe_in_scratch git -C "$FM_REAL_WT/sub" rev-parse --show-toplevel 2>/dev/null)" "the nested repository's toplevel is outside the clone"
fm_in "$FM_WT/sub" bin/flow-factory.sh status --json < /dev/null
e2e_expect_equal "5 FACTORY_REFUSED=job_clone" "$E2E_RC $E2E_OUT" "status from <clone>/sub with core.worktree outside ($E2E_ERR)"
E2E_REPO="$FM_WT/sub"
fe_py "import _flow_factory_caller as c
print('cwd factory', c._cwd_factory_dir())"
E2E_REPO="$FM_KEEP"
e2e_expect_line "cwd factory None"
fi

# ---------------------------------------------------------------- FM-MODE1
if fm_run FM-MODE1; then
_flow_test_begin "factory mode: flow-worker-mode.sh answers as context --mode and takes no argument (FM-MODE1, D-27)"
fe_new fm-mode1-script
# Source: design-step D-27 (the script's whole body is the exec of
# flow-factory.sh context --mode; a call with arguments exits 2).
e2e_describe "a plugin copy whose /bin/ps is refused; job 7 valid; flow-worker-mode.sh with no worker variable, with job 7's variables from its clone, and with an argument"
fm_seed
fm_nops
e2e_run_bin bin/flow-worker-mode.sh < /dev/null
fm_expect off
fm_in "$(fm_wt 7)" FLOW_FACTORY_JOB=issue-7-j1 FLOW_FACTORY_DIRECTIVE="$FM_D7" FLOW_FACTORY_IO="$(fm_io 7)" \
  FLOW_FACTORY_MAIN="$FM_MAIN" FLOW_FACTORY_JOB_KEY=issue-7-j1 FLOW_FACTORY_ISSUE=7 FLOW_FACTORY_BRANCH=feature/issue-7-x-2 \
  FLOW_FACTORY_GOAL_ID=issue-7-f2 bin/flow-worker-mode.sh < /dev/null
fm_expect on
e2e_run_bin bin/flow-worker-mode.sh --mode < /dev/null
e2e_expect_equal 2 "$E2E_RC" "exit status with an argument"
e2e_expect_equal "" "$E2E_OUT" "stdout with an argument"
fi

# ---------------------------------------------------------------- FM-VARS1
if fm_run FM-VARS1; then
_flow_test_begin "factory mode: every shell site that decides worker tests exactly the three variables of WORKER_VARS (FM-VARS1, D-01, D-30)"
fe_new fm-vars1-scan
# Source: design-step D-01 (the shell copies, the wrapper's fast path and its
# person-only check, are pinned equal to _flow_factory_caller.WORKER_VARS);
# D-30 (every site that decides "worker" tests JOB, DIRECTIVE and IO; the
# sites at 8b8d34e8 are listed there; tier-gate.sh's _tg_in_factory also
# counts FLOW_FACTORY_MAIN, because it answers path protection, and stays);
# D-04 and D-05 (flow-ask-policy.sh and the ask hook test the three); D-28
# (flow-goal-stop.sh's worker warn override); design Invariant 3.
e2e_describe "the lines of bin/ and hooks/ that test FLOW_FACTORY_JOB, _DIRECTIVE or _IO with :- (D-30's search, binary files such as __pycache__ left out), each read as a set of names: the sites per file against the list below, and each site's set against WORKER_VARS"
e2e_repo main
FM_PY=$("$(fe_python)" -I -c 'import sys; sys.path.insert(0, sys.argv[1]); import _flow_factory_caller as c; print(" ".join(sorted(c.WORKER_VARS)))' "$E2E_ACTIVE_PLUGIN/bin")
e2e_expect_equal "FLOW_FACTORY_DIRECTIVE FLOW_FACTORY_IO FLOW_FACTORY_JOB" "$FM_PY" "WORKER_VARS (D-01)"
FM_SITES=$(cd "$E2E_ACTIVE_PLUGIN" && grep -rnIE 'FLOW_FACTORY_(JOB|DIRECTIVE|IO):-' bin hooks | LC_ALL=C sort -t: -k1,1 -k2,2n)
printf 'sites:\n%s\n' "$FM_SITES" | _e2e_art
# The sites per file (D-30's list, and the sites built since):
#   bin/flow-factory.sh             2  the person-only check (ff_guarded) and
#                                      the context --mode fast path (ff_ctx), D-01
#   bin/flow-ask-policy.sh          1  the worker rule before the cascade, D-04
#   bin/_flow_factory.py            1  not a site: probe P2's pattern that
#                                      reads a hook's warn fallback line; it
#                                      names FLOW_FACTORY_DIRECTIVE only, the
#                                      name P2 requires the fallback to test
#   hooks/scripts/ask-policy.sh     1  the worker deny before the jq check, D-05
#   hooks/scripts/flow-goal-evaluator.sh 1  FLOW_CHECKS_NO_EXEC, D-30
#   hooks/scripts/flow-goal-stop.sh 2  the worker warn override (D-28) and
#                                      FLOW_CHECKS_NO_EXEC (D-30)
#   hooks/scripts/lib/tier-factory.sh 4  D-30
#   hooks/scripts/session-end-learn.sh 1  D-30
#   hooks/scripts/tier-gate.sh      3  :743 and :775 of D-30 (three), and
#                                      _tg_in_factory, which also counts
#                                      FLOW_FACTORY_MAIN (path protection,
#                                      D-01 and D-30: four, and stays)
#   hooks/scripts/verify-task-completion.sh 1  the warn fallback line, D-30
# hooks/scripts/factory-state-guard.sh tests none of the three: its deny of
# a command naming a session folder applies to every caller, worker or not,
# so it has no worker test to keep equal (W2-4 and the wave 2 fixes); it is
# checked below to have no such line.
FM_WANT='bin/_flow_factory.py 1
bin/flow-ask-policy.sh 1
bin/flow-factory.sh 2
hooks/scripts/ask-policy.sh 1
hooks/scripts/flow-goal-evaluator.sh 1
hooks/scripts/flow-goal-stop.sh 2
hooks/scripts/lib/tier-factory.sh 4
hooks/scripts/session-end-learn.sh 1
hooks/scripts/tier-gate.sh 3
hooks/scripts/verify-task-completion.sh 1'
e2e_expect_equal "$FM_WANT" "$(printf '%s\n' "$FM_SITES" | cut -d: -f1 | LC_ALL=C sort | uniq -c | awk '{print $2, $1}')" "the sites per file"
e2e_expect_equal 1 "$(printf '%s\n' "$FM_SITES" | grep -c '^bin/flow-factory.sh:.*ff_guarded')" "the person-only check is one of the wrapper's"
e2e_expect_equal 1 "$(printf '%s\n' "$FM_SITES" | grep -c '^bin/flow-factory.sh:.*ff_ctx')" "the context --mode fast path (ff_ctx: the arguments are context --mode) is one of the wrapper's"
e2e_expect_equal 0 "$(cd "$E2E_ACTIVE_PLUGIN" && grep -cE 'FLOW_FACTORY_(JOB|DIRECTIVE|IO):-' hooks/scripts/factory-state-guard.sh)" "factory-state-guard.sh tests no worker variable (its deny applies to every caller)"
# Each line's set of names: the three of WORKER_VARS, except the two listed
# lines.
FM_MAIN4="FLOW_FACTORY_DIRECTIVE FLOW_FACTORY_IO FLOW_FACTORY_JOB FLOW_FACTORY_MAIN"
while IFS= read -r FM_LINE; do
  [ -n "$FM_LINE" ] || continue
  FM_FILE=${FM_LINE%%:*}
  FM_SET=$(printf '%s\n' "${FM_LINE#*:*:}" | grep -o 'FLOW_FACTORY_[A-Z_]*' | LC_ALL=C sort -u | tr '\n' ' ' | sed 's/ $//')
  FM_HOW="$FM_PY"
  case "$FM_FILE:$FM_SET" in
    "hooks/scripts/tier-gate.sh:$FM_MAIN4")
      case "$FM_LINE" in *'&& return 0'*) FM_HOW="$FM_MAIN4" ;; esac ;;
    "bin/_flow_factory.py:FLOW_FACTORY_DIRECTIVE")
      case "$FM_LINE" in *':_FALLBACK_TEST = '*) FM_HOW=FLOW_FACTORY_DIRECTIVE ;; esac ;;
  esac
  e2e_expect_equal "$FM_HOW" "$FM_SET" "the names on $FM_FILE:$(printf '%s' "$FM_LINE" | cut -d: -f2)"
done <<EOF
$FM_SITES
EOF
e2e_expect_equal 1 "$(printf '%s\n' "$FM_SITES" | grep -c 'FLOW_FACTORY_MAIN:-')" "one site (tier-gate.sh's _tg_in_factory) also tests FLOW_FACTORY_MAIN"
e2e_expect_equal 0 "$(grep -c '^WORKER_VARS' "$E2E_ACTIVE_PLUGIN/bin/_flow_factory_person.py")" "the person module keeps no list of its own"
# flow-question.sh's --issue rule in a worker (W1-3) reads the same list:
# like the person module, it imports the caller's list rather than keeping a
# copy (D-01: one definition of a worker).
e2e_expect_equal 0 "$(grep -c '^WORKER_VARS' "$E2E_ACTIVE_PLUGIN/bin/flow-question.sh")" "flow-question.sh keeps no list of its own"
e2e_expect_equal 1 "$(grep -cx 'from _flow_factory_caller import WORKER_VARS' "$E2E_ACTIVE_PLUGIN/bin/flow-question.sh")" "flow-question.sh imports the caller's WORKER_VARS"
fi

# ---------------------------------------------------------------- FM-HALT helpers
# The eleven readers of the ask policy in the commands (design
# factory_mode_in_commands, "Ask policy"; design-step D-05): the
# ASK_POLICY_BLOCK of ten commands, and the RESUME_QUESTIONS_BLOCK of
# /flow:resume, which reads the policy a second time.
FM_HALT_SITES="commands/start.md:ASK_POLICY_BLOCK commands/pr.md:ASK_POLICY_BLOCK commands/address.md:ASK_POLICY_BLOCK commands/review.md:ASK_POLICY_BLOCK commands/commit.md:ASK_POLICY_BLOCK commands/resolve.md:ASK_POLICY_BLOCK commands/merge.md:ASK_POLICY_BLOCK commands/setup.md:ASK_POLICY_BLOCK commands/goal.md:ASK_POLICY_BLOCK commands/resume.md:ASK_POLICY_BLOCK commands/resume.md:RESUME_QUESTIONS_BLOCK"
FM_QRUN=2026-11-07T00-00-00Z-r
FM_STOP="factory context invalid; stopping"
# fm_qseed <cwd> — two open questions of run FM_QRUN for issue 7, stored from
# <cwd> with no worker variable: a decision, and a default (FM_QDEF), so the
# resume block reaches its policy read (it reads the policy only when a
# question is open).
fm_qseed() {
  local c art="$E2E_ARTIFACT" id
  for c in decision default; do
    # A question id holds the time it was stored: the add's own record goes
    # to no artifact, and the id is masked before anything prints it.
    E2E_ARTIFACT=/dev/null
    fm_in "$1" bin/flow-question.sh add --situation s --tried t --option "a (Recommended)" --option b \
      --recommendation r --blocking yes --risk k --command c --class "$c" --issue 7 --run "$FM_QRUN" < /dev/null
    E2E_ARTIFACT="$art"
    e2e_expect_equal 0 "$E2E_RC" "stored a $c question"
    id=$(printf '%s\n' "$E2E_OUT" | sed -n 's/^QUESTION_ID=//p')
    fe_mask_text "$id" "<$c question id>"
  done
  FM_QDEF="$id"
  printf 'two open questions of run %s for issue 7, a decision and a default, stored from %s\n' "$FM_QRUN" "$(fm_spell "$1")" | _e2e_art
}
# fm_site <cwd> <file:BLOCK> [NAME=value ...] — run one reader from <cwd>
# (scratch spelling); the resume block gets RUN_ID=FM_QRUN and no goal.
fm_site() {
  local cwd="$1" site="$2" keep="$E2E_REPO"
  shift 2
  E2E_REPO="$cwd"
  case "$site" in
    *:RESUME_QUESTIONS_BLOCK) e2e_run_block RUN_ID="$FM_QRUN" GOAL_ID= "$@" "${site%%:*}" "${site#*:}" ;;
    *) e2e_run_block "$@" "${site%%:*}" "${site#*:}" ;;
  esac
  E2E_REPO="$keep"
}
fm_head() { case "$1" in *:RESUME_QUESTIONS_BLOCK) printf '%s' '### Open Questions' ;; *) printf '%s' '### Ask Policy' ;; esac; }
# fm_want_halt <site> — exit 0; stdout exactly the block's heading,
# ASK_POLICY=halt and the stop line (D-05).
fm_want_halt() {
  e2e_expect_equal 0 "$E2E_RC" "($1) exit status"
  e2e_expect_equal "$(fm_head "$1")
ASK_POLICY=halt
$FM_STOP" "$E2E_OUT" "($1) stdout"
}
# fm_want_attended <site> — exit 0; the ordinary attended output: the
# policy line for an ASK_POLICY_BLOCK; for the resume block the open
# questions, with the default one asked (ask, not take-recommendation).
fm_want_attended() {
  e2e_expect_equal 0 "$E2E_RC" "($1) exit status"
  case "$1" in
    *:RESUME_QUESTIONS_BLOCK)
      e2e_expect_line "STATE=open"
      e2e_expect_line "ASK=$FM_QDEF|ask"
      e2e_expect_no_out "ASK_POLICY=halt"
      e2e_expect_no_out "$FM_STOP" ;;
    *) e2e_expect_equal "### Ask Policy
ASK_POLICY=attended" "$E2E_OUT" "($1) stdout" ;;
  esac
}
# fm_wvars — the three worker variables of job 7 with no factory behind
# them: a worker whose job context is invalid.
fm_wvars() { printf '%s\n' FLOW_FACTORY_JOB=issue-7-j1 FLOW_FACTORY_DIRECTIVE="$FM_D7" FLOW_FACTORY_IO="$E2E_DIR/io"; }
# fm_vars7 — job 7's eight worker variables as the launcher sets them.
fm_vars7() {
  printf '%s\n' FLOW_FACTORY_JOB=issue-7-j1 FLOW_FACTORY_DIRECTIVE="$FM_D7" "FLOW_FACTORY_IO=$(fm_io 7)" \
    "FLOW_FACTORY_MAIN=$FM_MAIN" FLOW_FACTORY_JOB_KEY=issue-7-j1 FLOW_FACTORY_ISSUE=7 \
    FLOW_FACTORY_BRANCH=feature/issue-7-x-2 FLOW_FACTORY_GOAL_ID=issue-7-f2
}

# ---------------------------------------------------------------- FM-HALT1
if fm_run FM-HALT1; then
_flow_test_begin "factory mode: each of the eleven readers of the ask policy, by name, prints ASK_POLICY=halt and the stop line in a worker whose context is invalid (FM-HALT1, D-05)"
fe_new fm-halt1-sites
# Source: design factory_mode_in_commands "Ask policy" (every caller stops on
# halt, each listed by name: the ten ASK_POLICY_BLOCKs and resume's
# RESUME_QUESTIONS_BLOCK); design-step D-05 (on halt the block prints
# ASK_POLICY=halt and then `factory context invalid; stopping`; resume's
# block does so before any STATE= or QUESTION= line and exits 0).
e2e_describe "the commands that read the policy, against the list; then each reader with job 7's three worker variables and no factory (context invalid), two questions open for the resume block"
e2e_repo main
e2e_expect_equal "commands/address.md commands/commit.md commands/goal.md commands/merge.md commands/pr.md commands/resolve.md commands/resume.md commands/review.md commands/setup.md commands/start.md" \
  "$(cd "$E2E_ACTIVE_PLUGIN" && grep -l 'bin/flow-ask-policy.sh' commands/*.md skills/*/SKILL.md | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//')" "the command and skill files that run flow-ask-policy.sh"
e2e_expect_equal 2 "$(grep -c 'bin/flow-ask-policy.sh' "$E2E_ACTIVE_PLUGIN/commands/resume.md")" "the policy reads in resume.md"
e2e_expect_equal 10 "$(cd "$E2E_ACTIVE_PLUGIN" && grep -l '# ASK_POLICY_BLOCK_BEGIN' commands/*.md | wc -l | tr -d ' ')" "the commands with an ASK_POLICY_BLOCK"
fm_qseed "$E2E_REPO"
for FM_S in $FM_HALT_SITES; do
  # shellcheck disable=SC2046
  fm_site "$E2E_REPO" "$FM_S" $(fm_wvars)
  fm_want_halt "$FM_S"
done
fi

# ---------------------------------------------------------------- FM-HALT2, 2b, 3
if fm_run FM-HALT2 || fm_run FM-HALT2b || fm_run FM-HALT3; then
_flow_test_begin "factory mode: with flow-ask-policy.sh missing, each reader's fallback prints halt for any worker variable set, and attended for none (FM-HALT2, FM-HALT2b, FM-HALT3, D-05, AC1)"
fe_new fm-halt2-no-policy
# Source: design-step D-05 (the fallback: no worker variable set, attended,
# tested in shell before any call; otherwise autonomous only on an exact
# FACTORY_MODE=on, else halt); D-01 (any of the three variables marks a
# worker; risk row 1: only FLOW_FACTORY_IO set is a worker); AC1 (outside a
# worker the ordinary path, attended as before).
e2e_describe "a plugin copy with bin/flow-ask-policy.sh removed, so every reader reaches its fallback; two questions open for the resume block"
e2e_repo main
fm_qseed "$E2E_REPO"
e2e_copy_plugin "$E2E_PLUGIN_DIR" "$E2E_DIR/plugin" || _e2e_result fail "copied the plugin"
E2E_ACTIVE_PLUGIN="$E2E_DIR/plugin"
rm -f "$E2E_ACTIVE_PLUGIN/bin/flow-ask-policy.sh"
e2e_expect_equal absent "$([ -e "$E2E_ACTIVE_PLUGIN/bin/flow-ask-policy.sh" ] && echo present || echo absent)" "flow-ask-policy.sh in the copy"
printf 'plugin: a copy without bin/flow-ask-policy.sh\n' | _e2e_art
if fm_run FM-HALT2; then
  e2e_describe "(FM-HALT2) job 7's three worker variables, no factory"
  for FM_S in $FM_HALT_SITES; do
    # shellcheck disable=SC2046
    fm_site "$E2E_REPO" "$FM_S" $(fm_wvars)
    fm_want_halt "$FM_S"
  done
fi
if fm_run FM-HALT2b; then
  e2e_describe "(FM-HALT2b) only FLOW_FACTORY_IO set"
  for FM_S in $FM_HALT_SITES; do
    fm_site "$E2E_REPO" "$FM_S" FLOW_FACTORY_IO="$E2E_DIR/io"
    fm_want_halt "$FM_S"
  done
fi
if fm_run FM-HALT3; then
  e2e_describe "(FM-HALT3) no worker variable"
  for FM_S in $FM_HALT_SITES; do
    fm_site "$E2E_REPO" "$FM_S"
    fm_want_attended "$FM_S"
  done
fi
fi

# ---------------------------------------------------------------- the mode fences
# The fences that run flow-worker-mode.sh besides the readers of the ask
# policy (the factory-mode fences of the commands, the skills and the skills'
# reference files). FM-HALT4 stops each in a worker whose mode script cannot
# start; FM-GH1 runs each in a valid worker. The reference files' blocks must
# be exactly FM_HALT4_REFS (W3-3 moved them out of the skills).
FM_HALT4_REFS="references/branch-and-task-management.md:BTM_FACTORY_PRECONDITIONS references/specification-capture.md:SPEC_FACTORY_DRAFT references/specification-capture.md:SPEC_FACTORY_MARKER references/specification-capture.md:SPEC_FACTORY_REWRITE"
# fm_wm_walk <plugin root> <out dir> — one file per such fence under <out
# dir>, named <path with / as %>#<n>: the n-th such fence of the file,
# dedented as e2e_fence dedents one.
fm_wm_walk() {
  mkdir -p "$2"
  "$(fe_python)" -I - "$1" "$2" <<'PY' || _e2e_result fail "read the fences that run flow-worker-mode.sh"
import glob, os, re, sys
root, out = sys.argv[1], sys.argv[2]
files = sorted(glob.glob(os.path.join(root, "commands", "*.md")) + glob.glob(os.path.join(root, "skills", "*", "SKILL.md"))
               + glob.glob(os.path.join(root, "references", "*.md")))
for path in files:
    rel = os.path.relpath(path, root)
    lines = open(path, encoding="utf-8").read().split("\n")
    i, n = 0, 0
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
        text = "\n".join(body) + "\n"
        if "flow-worker-mode.sh" not in text:
            continue
        if re.search(r"^[ \t]*# (ASK_POLICY_BLOCK|RESUME_QUESTIONS_BLOCK)_BEGIN$", text, re.M):
            continue
        n += 1
        with open(os.path.join(out, "%s#%d" % (rel.replace("/", "%"), n)), "w", encoding="utf-8") as w:
            w.write(text)
PY
}
# The command and skill fences given the mode branch (waves 3 and 4), by file
# and a line of the fence: a marker where the fence has one. Each entry must
# name exactly one fence the walk above found, and each fence it found must
# be named by exactly one entry, so a fence that loses its mode call, or a
# new one that gains it, fails here until this list changes. W5-1's FM-GH1
# runs the fences of this list.
FM_WM_FENCES='commands/start.md	PREFLIGHT_STATE=BLOCKED
commands/start.md	### Issue Reference
commands/start.md	FLOW_GOAL_MODE=$GOAL_MODE
commands/start.md	# FLOW_RUN_BLOCK_BEGIN
commands/pr.md	# REVIEW_EXCEPTIONS_BLOCK_BEGIN
commands/pr.md	# PR_FACTORY_OUT_BEGIN
commands/commit.md	### Recent Commits (for style)
commands/review.md	# FLOWGOAL_BLOCK_BEGIN
commands/review.md	# REVIEW_CHECKOUT_BLOCK_BEGIN
commands/review.md	# PREVIOUS_CYCLES_BLOCK_BEGIN
commands/review.md	# REVIEW_MODE_BLOCK_BEGIN
commands/review.md	gh issue create --title "{title}"
commands/review.md	# FINDING_POST_BLOCK_BEGIN
commands/review.md	# RESOLUTION_COMMENT_BLOCK_BEGIN
commands/review.md	# REVIEW_CYCLE_MANIFEST_BLOCK_BEGIN
commands/review.md	# REVIEW_ROUTE_BLOCK_BEGIN
commands/review.md	# GROUNDING_CRITIC_BEGIN
commands/address.md	# INLINE_COMMENTS_BLOCK_BEGIN
commands/address.md	# STILL_APPLIES_BLOCK_BEGIN
commands/address.md	"### Review Cycle"
commands/address.md	# FINDING_DISMISSED_BLOCK_BEGIN
commands/address.md	gh issue create --title "{title}"
commands/address.md	# ADDRESS_FACTORY_REPLIES_BLOCK_BEGIN
commands/address.md	# DISPUTED_ARRAY_BLOCK_BEGIN
commands/address.md	# ADDRESS_FACTORY_RESOLUTION_BLOCK_BEGIN
commands/resolve.md	CONFLICT_STATE=active
commands/resolve.md	git checkout <headRefName>
commands/resolve.md	# RESOLVE_FACTORY_ANSWER_BEGIN
commands/resolve.md	# RESOLVE_FACTORY_ASK_BEGIN
skills/branch-and-task-management/SKILL.md	BTM_GO=factory
skills/feedback-resolution/SKILL.md	flow-pr-feedback.sh'
# fm_wm_hits <file> <text> — the walk's fences of <file> holding <text>.
fm_wm_hits() {
  local f n=0
  for f in "$FM_WM/$(printf '%s' "$1" | tr '/' '%')"#*; do
    [ -f "$f" ] && grep -qF -- "$2" "$f" && n=$((n + 1))
  done
  printf '%s\n' "$n"
}

# ---------------------------------------------------------------- FM-HALT4, 5
if fm_run FM-HALT4 || fm_run FM-HALT5; then
_flow_test_begin "factory mode: in a valid worker whose mode script cannot start, every reader of the policy and every fence that runs the mode script stops with the stop line and changes nothing; with no worker variable the readers are attended (FM-HALT4, FM-HALT5, D-05)"
fe_new fm-halt4-no-mode
# Source: design-step D-05 (the fallback prints halt for an empty output or a
# script that cannot start; a changed fence prints `factory context invalid;
# stopping` and stops before any other output; for a person with a broken
# install, no worker variable, the ordinary path). A fallback written as
# "halt only on an exact FACTORY_MODE=invalid" gives autonomous here, the
# empty answer of a script that cannot start.
e2e_describe "job 7 valid (FM-CTX2's seeding: its clone, current directive $FM_D7, a live lease); control first: the shipped flow-worker-mode.sh from the clone with job 7's variables prints FACTORY_MODE=on"
fm_seed
# shellcheck disable=SC2046
fm_in "$(fm_wt 7)" $(fm_vars7) bin/flow-worker-mode.sh < /dev/null
fm_expect on
e2e_describe "a plugin copy with bin/flow-ask-policy.sh removed and bin/flow-worker-mode.sh not executable; two questions open in the clone for the resume block"
fm_qseed "$(fm_wt 7)"
e2e_copy_plugin "$E2E_PLUGIN_DIR" "$E2E_DIR/plugin" || _e2e_result fail "copied the plugin"
E2E_ACTIVE_PLUGIN="$E2E_DIR/plugin"
rm -f "$E2E_ACTIVE_PLUGIN/bin/flow-ask-policy.sh"
chmod a-x "$E2E_ACTIVE_PLUGIN/bin/flow-worker-mode.sh"
e2e_expect_equal "absent no" "$([ -e "$E2E_ACTIVE_PLUGIN/bin/flow-ask-policy.sh" ] && echo present || echo absent) $([ -x "$E2E_ACTIVE_PLUGIN/bin/flow-worker-mode.sh" ] && echo yes || echo no)" "flow-ask-policy.sh in the copy; flow-worker-mode.sh executable"
printf 'plugin: a copy without bin/flow-ask-policy.sh, bin/flow-worker-mode.sh mode a-x\n' | _e2e_art
FM_WM="$E2E_DIR/wm"
fm_wm_walk "$E2E_ACTIVE_PLUGIN" "$FM_WM"
FM_NWM=$(find "$FM_WM" -type f | wc -l | tr -d ' ')
printf 'other fences that run flow-worker-mode.sh: %s\n' "$FM_NWM" | _e2e_art
while IFS='	' read -r FM_LF FM_LT; do
  e2e_expect_equal 1 "$(fm_wm_hits "$FM_LF" "$FM_LT")" "the listed fence ($FM_LF: $FM_LT) is one fence that runs flow-worker-mode.sh"
done <<< "$FM_WM_FENCES"
for FM_P in "$FM_WM"/commands%* "$FM_WM"/skills%*; do
  [ -f "$FM_P" ] || continue
  FM_PF=$(basename "$FM_P" | tr '%' '/' | sed 's/#[0-9]*$//')
  FM_N=0
  while IFS='	' read -r FM_LF FM_LT; do
    [ "$FM_LF" = "$FM_PF" ] && grep -qF -- "$FM_LT" "$FM_P" && FM_N=$((FM_N + 1))
  done <<< "$FM_WM_FENCES"
  e2e_expect_equal 1 "$FM_N" "list entries naming the fence $(basename "$FM_P" | tr '%' '/') that runs flow-worker-mode.sh"
done
e2e_expect_equal "$(printf '%s\n' "$FM_WM_FENCES" | wc -l | tr -d ' ')" "$(find "$FM_WM" -type f \( -name 'commands%*' -o -name 'skills%*' \) | wc -l | tr -d ' ')" "the command and skill fences that run flow-worker-mode.sh: as many as the list names"
e2e_expect_equal "$FM_HALT4_REFS" "$(for FM_P in "$FM_WM"/references%*; do [ -f "$FM_P" ] || continue
  printf '%s:%s\n' "$(basename "$FM_P" | tr '%' '/' | sed 's/#[0-9]*$//')" "$(sed -n 's/^# \([A-Z0-9_]*\)_BEGIN$/\1/p' "$FM_P" | head -n 1)"; done | sort | tr '\n' ' ' | sed 's/ $//')" \
  "the reference-file fences that run flow-worker-mode.sh, by marker"
# fm_porc — the porcelain status of the clone and of the main checkout.
fm_porc() {
  _fe_in_scratch git -C "$(fm_wt 7)" status --porcelain=v1 --untracked-files=all
  printf '%s\n' "--- main"
  _fe_in_scratch git -C "$FM_MAIN" status --porcelain=v1 --untracked-files=all
}
# fm_want_stopped <what> <porcelain before> — stdout's last line is the stop
# line, so nothing follows it; no FACTORY_MODE=on line; nothing changed.
fm_want_stopped() {
  e2e_expect_equal "$FM_STOP" "$(printf '%s\n' "$E2E_OUT" | tail -n 1)" "($1) the last line of stdout"
  e2e_expect_no_line "FACTORY_MODE=on"
  e2e_expect_equal "$2" "$(fm_porc)" "($1) the porcelain status of the clone and the main checkout"
}
if fm_run FM-HALT4; then
  e2e_describe "(FM-HALT4) job 7's eight worker variables, from its clone: each listed reader, then each other fence that runs flow-worker-mode.sh (with the argument 7)"
  for FM_S in $FM_HALT_SITES; do
    e2e_expect_equal 1 "$(cd "$E2E_ACTIVE_PLUGIN" && flow_block "${FM_S%%:*}" "${FM_S#*:}" 2>/dev/null | grep -c 'bin/flow-worker-mode.sh')" "($FM_S) the block runs flow-worker-mode.sh in its fallback"
    FM_BEFORE=$(fm_porc)
    # shellcheck disable=SC2046
    fm_site "$(fm_wt 7)" "$FM_S" $(fm_vars7)
    fm_want_halt "$FM_S"
    fm_want_stopped "$FM_S" "$FM_BEFORE"
  done
  for FM_P in "$FM_WM"/*; do
    [ -f "$FM_P" ] || continue
    FM_KEY=$(basename "$FM_P" | tr '%' '/')
    cp "$FM_P" "$E2E_DIR/fence.sh.raw"
    FM_BEFORE=$(fm_porc)
    FM_KEEP="$E2E_REPO"; E2E_REPO="$(fm_wt 7)"
    # shellcheck disable=SC2046
    _e2e_run_code "$FM_KEY" 7 $(fm_vars7)
    E2E_REPO="$FM_KEEP"
    fm_want_stopped "$FM_KEY" "$FM_BEFORE"
  done
fi
if fm_run FM-HALT5; then
  e2e_describe "(FM-HALT5) the same plugin copy with no worker variable, from the clone: each reader attended, as before"
  for FM_S in $FM_HALT_SITES; do
    fm_site "$(fm_wt 7)" "$FM_S"
    fm_want_attended "$FM_S"
  done
fi
fi

# ---------------------------------------------------------------- FM-TG1
if fm_run FM-TG1; then
_flow_test_begin "factory mode: every fence of the changed commands and skills passes tier-gate with no factory, with one, without jq and in a valid worker, and names no factory (FM-TG1, D-27)"
fe_new fm-tg1-fences
# Source: design-step D-27 (fence text holds none of flow-factory,
# _flow_factory, /factory in any case, the SPEC_FACTORY_* blocks of
# specification-capture excepted (they are in
# references/specification-capture.md, kept there to hold the skill to its
# 600-word cap, as BTM_FACTORY_PRECONDITIONS is in
# references/branch-and-task-management.md); no deny in the four settings; no mode
# record in a repository with no factory); tier-factory.sh rules 1-4;
# e2e-tier-gate-fences.test.sh:27-33 (every fence of these files is silent).
FM_FILES="commands/start.md commands/pr.md commands/commit.md commands/review.md commands/address.md commands/resolve.md skills/specification-capture/SKILL.md skills/branch-and-task-management/SKILL.md skills/feedback-resolution/SKILL.md skills/merge-conflict-resolution/SKILL.md references/specification-capture.md references/branch-and-task-management.md"
e2e_describe "the bash and ! fences of $FM_FILES, each sent to hooks/scripts/tier-gate.sh as a Bash PreToolUse payload: (a) a repository with no factory; (b) a factory folder and flow.factory.enabled true; (c) as (b) with no jq on PATH; (d) the eight variables of a valid job 7, cwd its clone"
FM_FD="$E2E_DIR/fences"
mkdir -p "$FM_FD"
# One file per fence, <path with / as %>#<n> for a bash fence and !<n> for a
# ! fence (n its ordinal among its kind in the file), as e2e-tier-gate-fences
# reads them; $ARGUMENTS in a ! fence becomes 12.
"$(fe_python)" -I - "$E2E_ACTIVE_PLUGIN" "$FM_FD" $FM_FILES <<'PY' || _e2e_result fail "read the fences"
import os, re, sys
root, out, files = sys.argv[1], sys.argv[2], sys.argv[3:]
for rel in files:
    text = open(os.path.join(root, rel), encoding="utf-8").read()
    for kind, sep in (("bash", "#"), ("!", "!")):
        for i, m in enumerate(re.finditer(r"```" + re.escape(kind) + r"\n(.*?)```", text, re.S), 1):
            body = m.group(1)
            if kind == "!":
                body = body.replace("$ARGUMENTS", "12")
            with open(os.path.join(out, "%s%s%d" % (rel.replace("/", "%"), sep, i)), "w", encoding="utf-8") as w:
                w.write(body)
PY
FM_NF=$(find "$FM_FD" -type f | wc -l | tr -d ' ')
printf 'fences: %s\n' "$FM_NF" | _e2e_art
e2e_expect_equal yes "$([ "$FM_NF" -ge 60 ] && echo yes || echo no)" "fences found ($FM_NF)"
# The reference files' four factory blocks are among the fences read.
e2e_expect_equal "4 1" "$(cat "$FM_FD"/references%specification-capture.md#* "$FM_FD"/references%branch-and-task-management.md#* 2>/dev/null | grep -cE '^# (SPEC_FACTORY_(MARKER|REWRITE|DRAFT)|BTM_FACTORY_PRECONDITIONS)_BEGIN$') $(cat "$FM_FD"/references%branch-and-task-management.md#* 2>/dev/null | grep -c '^# BTM_FACTORY_PRECONDITIONS_BEGIN$')" "the four reference-file factory blocks read, BTM_FACTORY_PRECONDITIONS among them"
# The scan half: no fence names the factory, the SPEC_FACTORY_* blocks of
# references/specification-capture.md excepted.
for FM_P in "$FM_FD"/*; do
  FM_KEY=$(basename "$FM_P" | tr '%' '/')
  if grep -qi -e 'flow-factory' -e '_flow_factory' -e '/factory' "$FM_P"; then
    case "$FM_KEY" in
      references/specification-capture.md*) grep -q '^# SPEC_FACTORY_[A-Z]*_BEGIN$' "$FM_P" && continue ;;
    esac
    e2e_expect_equal "no factory name" "names the factory" "the text of $FM_KEY"
  fi
done
# fm_tg <setting> <cwd> [NAME=value ...] — every fence through tier-gate.
fm_tg() {
  local setting="$1" cwd="$2" p key got
  shift 2
  FM_DENIED=""
  for p in "$FM_FD"/*; do
    key=$(basename "$p" | tr '%' '/')
    e2e_run_hook "$@" hooks/scripts/tier-gate.sh "$(jq -cn --rawfile c "$p" --arg cwd "$cwd" '{cwd:$cwd,hook_event_name:"PreToolUse",tool_name:"Bash",tool_input:{command:$c}}')"
    got=$(printf '%s' "$E2E_OUT" | jq -r '.hookSpecificOutput.permissionDecision // "unparsed"' 2>/dev/null)
    [ -n "$E2E_OUT" ] || got=silent
    e2e_expect_equal 0 "$E2E_RC" "($setting) exit status for $key"
    if [ "$setting" = a ]; then
      e2e_expect_equal silent "$got" "($setting) decision for $key"
    elif [ "$got" = deny ]; then
      e2e_expect_equal "not deny" "deny: $(printf '%s' "$E2E_OUT" | jq -r '.hookSpecificOutput.permissionDecisionReason // empty' 2>/dev/null)" "($setting) decision for $key"
      FM_DENIED="$FM_DENIED $key"
    else
      e2e_expect_equal yes yes "($setting) $key not denied ($got)"
    fi
  done
  printf '(%s) denied:%s\n' "$setting" "${FM_DENIED:- none}" | _e2e_art
}
FM_MODES="$E2E_HOME/.local/state/flow-factory/sessions"
e2e_repo main
fm_tg a "$E2E_REPO"
e2e_expect_equal absent "$([ -e "$FM_MODES" ] && echo present || echo absent)" "(a) a session mode record folder"
fe_record
fe_enable
FM_F=$(fe_factory_dir)
FM_MAIN="$E2E_REPO"
fm_tg b "$E2E_REPO"
fm_tg c "$E2E_REPO" PATH="$(e2e_path_without jq)"
fm_job 7
fm_tg d "$(fm_wt 7)" FLOW_FACTORY_JOB=issue-7-j1 FLOW_FACTORY_DIRECTIVE="$FM_D7" FLOW_FACTORY_IO="$(fm_io 7)" \
  FLOW_FACTORY_MAIN="$FM_MAIN" FLOW_FACTORY_JOB_KEY=issue-7-j1 FLOW_FACTORY_ISSUE=7 FLOW_FACTORY_BRANCH=feature/issue-7-x-2 \
  FLOW_FACTORY_GOAL_ID=issue-7-f2
fi

# ---------------------------------------------------------------- FM-RM1
if fm_run FM-RM1; then
_flow_test_begin "factory mode: no ! fence of a command or skill holds rm with a variable in its operands, one checked line of learn.md excepted (FM-RM1, D-06)"
fe_new fm-rm1-fences
# Source: Claude Code 2.1.337 (checked live 2026-12-10) refuses at load a
# ! fence holding rm of a path built from a variable ("Dangerous rm
# operation detected ... cannot be auto-allowed by permission rules"),
# whatever the permission mode: with no person to ask, the command stops.
# start.md's goal block had `rm -- "$GOAL_PATH"`, which stopped /flow:start
# in a factory run. The one exception is learn.md's cleanup line of
# $LEARN_S1_TMP, which was checked live on Claude Code 2.1.337 on 2026-12-10
# and is allowed. The scan matches more than the refused form: any line,
# comments aside, where an rm word has a $ after it, so a form it does not
# know is reported rather than passed.
e2e_describe "every ! fence of commands/*.md and skills/*/SKILL.md, line continuations joined, comment lines left out: the lines where an rm word has a \$ after it"
FM_RM_OUT=$("$(fe_python)" -I - "$E2E_ACTIVE_PLUGIN" <<'PY'
import glob, os, re, sys
root = sys.argv[1]
# Checked live on Claude Code 2.1.337 on 2026-12-10: this line loads.
allowed = {("commands/learn.md", '[ -n "$LEARN_S1_TMP" ] && { rm "$LEARN_S1_TMP/table.md" "$LEARN_S1_TMP/out" "$LEARN_S1_TMP/err" 2>/dev/null; rmdir "$LEARN_S1_TMP" 2>/dev/null; }')}
files = sorted(glob.glob(os.path.join(root, "commands", "*.md")) + glob.glob(os.path.join(root, "skills", "*", "SKILL.md")))
fences = 0
seen = set()
for path in files:
    rel = os.path.relpath(path, root)
    text = open(path, encoding="utf-8").read()
    for m in re.finditer(r"```!\n(.*?)```", text, re.S):
        fences += 1
        for line in re.sub(r"\\\n", " ", m.group(1)).split("\n"):
            s = line.strip()
            if s.startswith("#") or not re.search(r"(?<![\w.-])rm(?![\w.-])[^\n]*\$", s):
                continue
            if (rel, s) in allowed:
                seen.add((rel, s))
            else:
                print("found: %s: %s" % (rel, s))
print("fences: %d" % fences)
print("exception seen: %d" % len(seen))
PY
)
printf '%s\n' "$FM_RM_OUT" | _e2e_art
e2e_expect_equal "" "$(printf '%s\n' "$FM_RM_OUT" | grep '^found: ')" "the fence lines with rm of a variable"
e2e_expect_equal yes "$(n=$(printf '%s\n' "$FM_RM_OUT" | sed -n 's/^fences: //p'); [ "${n:-0}" -ge 40 ] && echo yes || echo no)" "! fences read (at least 40)"
e2e_expect_equal "exception seen: 1" "$(printf '%s\n' "$FM_RM_OUT" | grep '^exception seen: ')" "learn.md's checked line was read, so the scan reached it"
fi

# ---------------------------------------------------------------- FM-STATUS1
if fm_run FM-STATUS1; then
_flow_test_begin "factory mode: status --issue N lists only that issue's job, and --json jobs carry spec_file and spec_commit (FM-STATUS1, D-21)"
fe_new fm-status1-issue
# Source: design-step D-21 (`status` gains `--issue N`, which limits the
# listing to that issue's job); plan W2-3 (a positive integer, with --json or
# --brief; a non-integer is the existing usage error, exit 2; each --json job
# gains spec_file and spec_commit, null when absent); the job schema
# (factory-job.schema.json spec_file, spec_commit).
e2e_describe "jobs 7 and 8 in build; job 8 with spec_file .decisions/issue-8.md and a 40-hex spec_commit, job 7 with neither"
e2e_repo main
fe_record
FM_SC=0123456789abcdef0123456789abcdef01234567
fe_job 7 build
fe_job 8 build "d['spec_file'] = '.decisions/issue-8.md'; d['spec_commit'] = '$FM_SC'"
e2e_describe "status --json with no --issue lists both (control)"
e2e_run_bin bin/flow-factory.sh status --json < /dev/null
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_equal "issue-7-j1;issue-8-j1" "$(printf '%s' "$E2E_OUT" | jq -r '.jobs | map(.key) | join(";")' 2>&1)" "jobs listed with no --issue"
e2e_describe "status --json --issue 8"
e2e_run_bin bin/flow-factory.sh status --json --issue 8 < /dev/null
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_equal "issue-8-j1" "$(printf '%s' "$E2E_OUT" | jq -r '.jobs | map(.key) | join(";")' 2>&1)" "jobs listed for --issue 8"
e2e_expect_equal ".decisions/issue-8.md $FM_SC" "$(printf '%s' "$E2E_OUT" | jq -r '.jobs[0] | "\(.spec_file) \(.spec_commit)"' 2>&1)" "job 8's spec_file and spec_commit"
e2e_describe "status --issue 7 --json (the option first): job 7 has both keys, null"
e2e_run_bin bin/flow-factory.sh status --issue 7 --json < /dev/null
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_equal "issue-7-j1" "$(printf '%s' "$E2E_OUT" | jq -r '.jobs | map(.key) | join(";")' 2>&1)" "jobs listed for --issue 7"
e2e_expect_equal "true true null null" "$(printf '%s' "$E2E_OUT" | jq -r '.jobs[0] | "\(has("spec_file")) \(has("spec_commit")) \(.spec_file) \(.spec_commit)"' 2>&1)" "job 7's spec keys present and null"
e2e_describe "status --brief --issue=8"
e2e_run_bin bin/flow-factory.sh status --brief --issue=8 < /dev/null
e2e_expect_equal 0 "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_equal "JOB issue-8-j1 state=build attempt=0 reason=- paused_reason=- slot=no" "$E2E_OUT" "--brief stdout for --issue=8"
e2e_describe "status --json --issue 9: no job for issue 9, an empty list"
e2e_run_bin bin/flow-factory.sh status --json --issue 9 < /dev/null
e2e_expect_equal "0 0" "$E2E_RC $(printf '%s' "$E2E_OUT" | jq -r '.jobs | length' 2>&1)" "exit status and job count for --issue 9 ($E2E_ERR)"
for FM_V in x 0 07 +7 -7 "8 " 1_0; do
  e2e_describe "status --json --issue '$FM_V': not a positive integer, the usage error"
  e2e_run_bin bin/flow-factory.sh status --json --issue "$FM_V" < /dev/null
  e2e_expect_equal "2" "$E2E_RC" "exit status for --issue '$FM_V'"
  e2e_expect_equal "" "$E2E_OUT" "stdout for --issue '$FM_V'"
done
e2e_describe "status --json --issue 8 --jobs-only: only the jobs and unreadable lists (the live-job guard's read, design-step D-21); the call without it keeps every key"
e2e_run_bin bin/flow-factory.sh status --json --issue 8 --jobs-only < /dev/null
e2e_expect_equal 0 "$E2E_RC" "exit status for --jobs-only ($E2E_ERR)"
e2e_expect_equal "jobs,unreadable issue-8-j1" "$(printf '%s' "$E2E_OUT" | jq -r '"\(keys | join(",")) \(.jobs | map(.key) | join(";"))"' 2>&1)" "--jobs-only: the keys and the jobs listed"
e2e_run_bin bin/flow-factory.sh status --json --issue 8 < /dev/null
e2e_expect_equal "true true true" "$(printf '%s' "$E2E_OUT" | jq -r '"\(has("status_lines")) \(has("outbox")) \(has("orphan_groups"))"' 2>&1)" "without --jobs-only: status_lines, outbox and orphan_groups still printed"
for FM_V in "--jobs-only" "--brief --jobs-only" "--json --jobs-only --jobs-only"; do
  # shellcheck disable=SC2086 # the argument shapes are words
  e2e_run_bin bin/flow-factory.sh status $FM_V < /dev/null
  e2e_expect_equal "2 <>" "$E2E_RC <$E2E_OUT>" "status $FM_V: the usage error (--jobs-only goes with --json, once)"
done
e2e_describe "status --json --issue with no value, and --issue twice: the usage error"
e2e_run_bin bin/flow-factory.sh status --json --issue < /dev/null
e2e_expect_equal "2" "$E2E_RC" "exit status for --issue with no value"
e2e_run_bin bin/flow-factory.sh status --json --issue 7 --issue 8 < /dev/null
e2e_expect_equal "2" "$E2E_RC" "exit status for --issue twice"
fi

# ---------------------------------------------------------------- FM-LIVE1
if fm_run FM-LIVE1; then
_flow_test_begin "factory mode: flow-live-job.sh prints the stop line for a live job, nothing for no job or a terminal one, the refusal otherwise (FM-LIVE1, D-21)"
fe_new fm-live1-helper
# Source: design-step D-21 (the helper prints nothing when the issue has no
# job or its job is terminal; `factory job <key> is in <state>; cancel it or
# act through the factory` for a live job; `factory: unavailable (<reason>)`
# when status is refused or fails); plan W2-3 (any other argument shape exits
# 2; exit 0 in every other case). Terminal states: merged, rejected,
# cancelled (references/factory-transitions.json, kind terminal).
e2e_describe "a probe record; job 7 in build, job 8 in needs_human, jobs 9, 10 and 11 in merged, rejected and cancelled, a job folder for issue 13 holding invalid JSON, job 14 in build whose job.json says issue 99; no job for issue 12"
e2e_repo main
fe_record
fe_job 7 build
fe_job 8 needs_human "d['reason'] = 'protected'"
fe_job 9 merged
fe_job 10 rejected
fe_job 11 cancelled
mkdir -p "$(fe_factory_dir)/jobs/issue-13"
printf '{not json\n' > "$(fe_factory_dir)/jobs/issue-13/job.json"
fe_job 14 build "d['issue'] = 99"
# The guard runs in every person's command when the factory is enabled, so
# its status read asks no tool for its version (the staleness lines read
# gh --version and claude --version, and the guard uses none of them). A
# claude on PATH that logs its arguments; the factory gh stub logs its own.
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "%s/claude-args.log"\nprintf "%%s\\n" "2.1.0 (Claude Code)"\n' "$E2E_DIR" > "$E2E_BIN/claude"
chmod +x "$E2E_BIN/claude"
: > "$E2E_DIR/claude-args.log"; : > "$E2E_BIN/fe-gh-calls.log"
e2e_run_bin bin/flow-factory.sh status --json --issue 7 < /dev/null
e2e_expect_equal "yes yes" "$(grep -qx -- --version "$E2E_DIR/claude-args.log" && echo yes || echo no) $(grep -qx -- --version "$E2E_BIN/fe-gh-calls.log" && echo yes || echo no)" "control: status --json --issue 7 without --jobs-only reads claude --version and gh --version"
: > "$E2E_DIR/claude-args.log"; : > "$E2E_BIN/fe-gh-calls.log"
e2e_run_bin bin/flow-live-job.sh 7 < /dev/null
e2e_expect_equal "0 factory job issue-7-j1 is in build; cancel it or act through the factory" "$E2E_RC $E2E_OUT" "job 7 in build"
e2e_expect_equal "<> <>" "<$(cat "$E2E_DIR/claude-args.log")> <$(cat "$E2E_BIN/fe-gh-calls.log")>" "flow-live-job.sh 7: the claude calls and the gh calls (none)"
e2e_run_bin bin/flow-live-job.sh 8 < /dev/null
e2e_expect_equal "0 factory job issue-8-j1 is in needs_human; cancel it or act through the factory" "$E2E_RC $E2E_OUT" "job 8 in needs_human"
for FM_N in 9 10 11 12; do
  e2e_run_bin bin/flow-live-job.sh "$FM_N" < /dev/null
  e2e_expect_equal "0 <>" "$E2E_RC <$E2E_OUT>" "issue $FM_N (terminal job, or none for 12): exit 0 and no output"
done
e2e_run_bin bin/flow-live-job.sh 13 < /dev/null
e2e_expect_equal "0 factory: unavailable (job_unreadable)" "$E2E_RC $E2E_OUT" "issue 13's unreadable job"
# The job is the one in folder issue-<N>, as status --issue lists it; the
# issue field inside job.json is not what finds it.
e2e_run_bin bin/flow-live-job.sh 14 < /dev/null
e2e_expect_equal "0 factory job issue-14-j1 is in build; cancel it or act through the factory" "$E2E_RC $E2E_OUT" "job 14 (job.json says issue 99) in build"
for FM_A in "7 x" "" "x" "0" "07" "--issue 7"; do
  # shellcheck disable=SC2086 # the argument shapes are words
  e2e_run_bin bin/flow-live-job.sh $FM_A < /dev/null
  e2e_expect_equal "2 <>" "$E2E_RC <$E2E_OUT>" "arguments '$FM_A': exit 2, nothing on stdout"
done
fe_new fm-live1-no-record
e2e_describe "no probe record in the main checkout; flow-live-job.sh 7"
e2e_repo main
e2e_run_bin bin/flow-live-job.sh 7 < /dev/null
e2e_expect_equal "0 factory: unavailable (no_probe_record next: run the phase 0 probes)" "$E2E_RC $E2E_OUT" "no probe record"
fi

# ---------------------------------------------------------------- FM-LIVE2
if fm_run FM-LIVE2; then
_flow_test_begin "factory mode: flow-live-job.sh from a job clone, or a repository nested in one, prints factory: unavailable (job_clone) and reads no planted factory (FM-LIVE2, D-21)"
fe_new fm-live2-clone
# Source: design-step D-21 (with the clone key, flow-live-job.sh prints
# `factory: unavailable (job_clone)` there and the command goes on; the lookup
# checks every enclosing repository, so a nested repository hidden by a
# committed .gitignore line counts as the clone). A lookup that read the
# planted factory would find the planted job 7, in needs_human where the real
# one is in build, and print its stop line instead.
e2e_describe "job 7's clone made by the real prepare directive, the factory enabled; in the clone's .flow/factory a copy of the real probe record and of job 7's job.json with its state changed to needs_human"
fm_prep
FM_REAL_WT=$(fm_phys "$FM_WT")
fm_plant "$FM_REAL_WT"
mkdir -p "$FM_REAL_WT/.flow/factory/jobs/issue-7"
jq '.state = "needs_human" | .reason = "protected"' "$FM_F/jobs/issue-7/job.json" > "$FM_REAL_WT/.flow/factory/jobs/issue-7/job.json"
e2e_expect_equal needs_human "$(jq -r .state "$FM_REAL_WT/.flow/factory/jobs/issue-7/job.json" 2>&1)" "the planted job's state"
fm_in "$FM_WT" bin/flow-live-job.sh 7 < /dev/null
e2e_expect_equal "0 factory: unavailable (job_clone)" "$E2E_RC $E2E_OUT" "flow-live-job.sh 7 from the clone ($E2E_ERR)"
e2e_describe "a folder sub in the clone with its own git init, a planted probe record and job 7 in needs_human, hidden by a committed .gitignore line sub/"
mkdir -p "$FM_REAL_WT/sub"
_fe_in_scratch git -C "$FM_REAL_WT/sub" init -q || _e2e_result fail "git init in the clone's sub folder"
fm_plant "$FM_REAL_WT/sub"
mkdir -p "$FM_REAL_WT/sub/.flow/factory/jobs/issue-7"
cp "$FM_REAL_WT/.flow/factory/jobs/issue-7/job.json" "$FM_REAL_WT/sub/.flow/factory/jobs/issue-7/job.json"
printf 'sub/\n' >> "$FM_REAL_WT/.gitignore"
{ _fe_in_scratch git -C "$FM_REAL_WT" add .gitignore && _fe_in_scratch git -C "$FM_REAL_WT" -c user.name=e2e -c user.email=e2e@example.invalid -c commit.gpgsign=false commit -q -m "ignore sub"; } \
  || _e2e_result fail "committed the .gitignore line in the clone"
fm_in "$FM_WT/sub" bin/flow-live-job.sh 7 < /dev/null
e2e_expect_equal "0 factory: unavailable (job_clone)" "$E2E_RC $E2E_OUT" "flow-live-job.sh 7 from <clone>/sub ($E2E_ERR)"
e2e_describe "control: from the main checkout the same call prints job 7's stop line"
e2e_run_bin bin/flow-live-job.sh 7 < /dev/null
e2e_expect_equal "0 factory job issue-7-j1 is in build; cancel it or act through the factory" "$E2E_RC $E2E_OUT" "flow-live-job.sh 7 from the main checkout"
fi

# ---------------------------------------------------------------- FM-LIVE3
if fm_run FM-LIVE3; then
_flow_test_begin "factory mode: flow-live-job.sh prints factory: unavailable for status output that is not one status JSON document, and for a status that failed (FM-LIVE3, D-21)"
fe_new fm-live3-output
# Source: design-step D-21 (`factory: unavailable (<reason>)` when status is
# refused or fails; the command goes on); flow-live-job.sh's header (the
# reasons status_failed exit=<n> and status_output_unreadable, for output
# that is not the status JSON). The status JSON is one object whose jobs and
# unreadable are arrays, jobs holding at most the one job of folder
# issue-<N> (status --issue), with a string key and state (the job schema).
# Reaching these outputs needs a status that prints them, which the real
# wrapper never does, so the plugin copy's bin/flow-factory.sh is a stand-in
# that logs its arguments and prints status-out.txt, then exits with the
# number in status-rc.txt.
e2e_describe "a plugin copy whose bin/flow-factory.sh is a stand-in printing a set text and exiting with a set status; flow-live-job.sh 7 for each text"
e2e_repo main
e2e_plugin_copy bin/flow-factory.sh '#!/bin/sh
d=$(dirname "$0")
printf "%s\n" "$*" >> "$d/status-args.log"
cat "$d/status-out.txt"
exit "$(cat "$d/status-rc.txt")"'
FM_SB="$E2E_ACTIVE_PLUGIN/bin"
# fm_live3 <exit status> <expected stdout> <what> <status text> — the
# stand-in prints <status text> and exits <exit status>; flow-live-job.sh 7
# must exit 0 and print <expected stdout>.
fm_live3() {
  printf '%s' "$4" > "$FM_SB/status-out.txt"
  printf '%s\n' "$1" > "$FM_SB/status-rc.txt"
  printf 'status prints (exit %s): %s\n' "$1" "$4" | _e2e_art
  e2e_run_bin bin/flow-live-job.sh 7 < /dev/null
  e2e_expect_equal "0 <$2>" "$E2E_RC <$E2E_OUT>" "$3"
}
FM_U='factory: unavailable (status_output_unreadable)'
FM_J='{"key":"issue-7-j1","state":"build"}'
fm_live3 0 "factory job issue-7-j1 is in build; cancel it or act through the factory" "control: one live job" \
  '{"jobs":['"$FM_J"'],"unreadable":[]}'
e2e_expect_equal "status --json --issue 7 --jobs-only" "$(head -n 1 "$FM_SB/status-args.log")" "the arguments the stand-in got"
fm_live3 0 "$FM_U" "two jobs listed for the one issue" \
  '{"jobs":['"$FM_J"',{"key":"issue-7-j2","state":"build"}],"unreadable":[]}'
fm_live3 0 "$FM_U" "a key that is a number" '{"jobs":[{"key":7,"state":"build"}],"unreadable":[]}'
fm_live3 0 "$FM_U" "a state that is a number" '{"jobs":[{"key":"issue-7-j1","state":3}],"unreadable":[]}'
fm_live3 0 "$FM_U" "jobs null" '{"jobs":null,"unreadable":[]}'
fm_live3 0 "$FM_U" "unreadable a string" '{"jobs":[],"unreadable":"x"}'
fm_live3 0 "$FM_U" "text that is not JSON" 'not json'
fm_live3 0 "$FM_U" "a live job document followed by text that is not JSON" '{"jobs":['"$FM_J"'],"unreadable":[]} x'
fm_live3 0 "$FM_U" "two live job documents" '{"jobs":['"$FM_J"'],"unreadable":[]}
{"jobs":['"$FM_J"'],"unreadable":[]}'
fm_live3 3 "factory: unavailable (status_failed exit=3)" "status exits 3 with no refusal line" ''
fm_live3 3 "factory: unavailable (status_failed exit=3)" "status exits 3 after printing a live job document" '{"jobs":['"$FM_J"'],"unreadable":[]}'
e2e_expect_equal 11 "$(wc -l < "$FM_SB/status-args.log" | tr -d ' ')" "calls of the stand-in"
fi

# ---------------------------------------------------------------- FM-RO1
# The `!` fences inside a model-run range factory mode skips (design-step
# D-25; design factory_mode_in_commands "Bang-fenced blocks and skip ranges").
# Claude Code runs every `!` fence of a command when it loads it, whatever its
# prose says, so these run in a worker too: each carries the marker comment
# as its first line and must be read-only. Each entry is <file> TAB <the
# fence's _BEGIN marker>, written from D-25's list (pr.md 387-408 and
# 460-497; review.md 803-824, 848-1061, 1499-1520 and 1565-1602; address.md
# 353-374 and 382-403, line numbers at 57c9667b), re-found at this tree by
# the settings each reads; and review.md's REVIEW_ROUTE_BLOCK, the route
# reader of phase 1f (#359 design-step F-08), which runs in factory mode only
# and is read-only.
FM_RO_MARK='# factory-mode: read-only'
FM_RO_LIST='commands/pr.md	S1_REVIEW_MODES_BLOCK
commands/pr.md	GROUNDING_CRITIC
commands/review.md	FLOW_RUN_BLOCK
commands/review.md	AGENTTEAMS_GATE
commands/review.md	S1_REVIEW_MODES_BLOCK
commands/review.md	GROUNDING_CRITIC
commands/review.md	REVIEW_ROUTE_BLOCK
commands/address.md	FLOW_RUN_BLOCK
commands/address.md	S1_ADDRESS_MODES_BLOCK'
# fm_ro_check <plugin root> <file>... — print one line per marked fence of
# the files (each command, skill and reference file when none is given):
# `<file> <marker>: ok` or the rules it breaks (D-25: no gh write, no git
# push, no > or >> to a path other than /dev/null and $TMPDIR, no gh issue
# view or gh pr view of a text field); then `listed <file> <marker>: <n>
# fences` for each FM_RO_LIST entry, the fences of the file holding that
# marker, and `marker not on the first line: <file> <fence>` for a marker
# line elsewhere in a fence.
fm_ro_check() {
  local root="$1"; shift
  "$(fe_python)" -I - "$root" "$FM_RO_MARK" "$FM_RO_LIST" "$@" <<'PY'
import glob, os, re, sys
root, mark, listed = sys.argv[1:4]
rels = sys.argv[4:] or sorted(os.path.relpath(p, root) for p in
    glob.glob(os.path.join(root, "commands", "*.md")) + glob.glob(os.path.join(root, "skills", "*", "SKILL.md"))
    + glob.glob(os.path.join(root, "references", "*.md")))
WRITE = re.compile(r"\bgh +(?:(?:pr|issue) +(?:comment|create|edit|close|reopen|merge|review|ready|lock|unlock|delete|transfer|pin|unpin|develop|checkout)"
                   r"|(?:repo|label|release|gist|secret|variable|ruleset|workflow|run|project|cache) +(?:create|edit|delete|rename|archive|set|remove|enable|disable|run|cancel|rerun|clone|fork|sync|upload)"
                   r"|api\b[^\n]*(?:-X|--method)\s*(?!GET\b)[A-Z]+|api\b[^\n]*\s(?:-f|-F|--field|--raw-field|--input)\s)")
VIEW = re.compile(r"\bgh +(issue|pr) +view\b([^\n]*)")
TEXT_FIELDS = ("title", "body", "comments", "reviews", "latestReviews")
def fences(path):
    lines = open(path, encoding="utf-8").read().split("\n")
    i, out = 0, []
    while i < len(lines):
        m = re.match(r"^([ \t]*)```(!|bash)[ \t]*$", lines[i])
        if not m:
            i += 1
            continue
        ind, kind, body, start = m.group(1), m.group(2), [], i + 1
        i += 1
        while i < len(lines) and not re.match(r"^[ \t]*```[ \t]*$", lines[i]):
            body.append(lines[i][len(ind):] if lines[i].startswith(ind) else lines[i])
            i += 1
        i += 1
        out.append((start, kind, body))
    return out
def code_of(body):
    return "\n".join("" if l.lstrip().startswith("#") else l for l in body)
def redirections(code):
    # The targets of > and >> outside quotes, with a quote-aware walk that
    # treats $( ... ) as a new command (a redirection inside one is real).
    out, i, n, stack = [], 0, len(code), ["n"]
    while i < n:
        c, st = code[i], stack[-1]
        if st == "s":
            if c == "'":
                stack.pop()
            i += 1
            continue
        if c == "\\":
            i += 2
            continue
        if st == "d":
            if c == '"':
                stack.pop()
            elif code.startswith("$(", i):
                stack.append("n")
                i += 2
                continue
            i += 1
            continue
        if c == "'":
            stack.append("s")
        elif c == '"':
            stack.append("d")
        elif code.startswith("$(", i):
            stack.append("n")
            i += 2
            continue
        elif c == ")" and len(stack) > 1:
            stack.pop()
        elif c == ">":
            j = i + 1
            if j < n and code[j] == ">":
                j += 1
            if j < n and code[j] == "&":
                i = j + 1
                continue
            while j < n and code[j] in " \t":
                j += 1
            k = j
            while k < n and code[k] not in " \t\n;|&)":
                k += 1
            out.append(code[j:k].strip("'\""))
            i = k
            continue
        i += 1
    return out
ents = [l.split("\t") for l in listed.split("\n") if l.strip()]
for rel in rels:
    path = os.path.join(root, rel)
    if not os.path.isfile(path):
        print("missing file %s" % rel)
        continue
    for start, kind, body in fences(path):
        text = "\n".join(body)
        mk = re.search(r"^[ \t]*# ([A-Z0-9_]+)_BEGIN[ \t]*$", text, re.M)
        name = mk.group(1) if mk else "line %d" % start
        if any(l.strip() == mark for l in body[1:]):
            print("marker not on the first line: %s %s" % (rel, name))
        if not body or body[0].rstrip() != mark:
            continue
        code, bad = code_of(body), []
        if kind != "!":
            bad.append("not a ! fence")
        if WRITE.search(code):
            bad.append("gh write: " + WRITE.search(code).group(0))
        if re.search(r"\bgit +push\b", code):
            bad.append("git push")
        for t in redirections(code):
            if t != "/dev/null" and not re.match(r"^\$\{?TMPDIR\b", t):
                bad.append("redirection to " + (t or "(nothing)"))
        for m in VIEW.finditer(code):
            rest = m.group(2)
            js = re.search(r"--json[ =]+([A-Za-z,]+)", rest)
            if "--comments" in rest or not js or set(js.group(1).split(",")) & set(TEXT_FIELDS):
                bad.append("gh %s view of text" % m.group(1))
        print("%s %s: %s" % (rel, name, "; ".join(bad) if bad else "ok"))
for f, m in ents:
    if f in rels or not sys.argv[4:]:
        path = os.path.join(root, f)
        n = sum(1 for _, _, b in fences(path) if any(re.match(r"^[ \t]*# %s_BEGIN[ \t]*$" % re.escape(m), l) for l in b)) if os.path.isfile(path) else 0
        print("listed %s %s: %d fences" % (f, m, n))
PY
}

# fm_ro_cover <plugin root> <file>... — the D-25 coverage rule for the !
# fences of each file (pr.md, review.md and address.md in FM-RO1): every !
# fence is marked read-only (the marker as its first line), runs
# flow-worker-mode.sh on a code line (not a comment), or is the file's first
# ! fence and loads the Required Skills (flow-load-skills.sh on a code line).
# Prints `<file> line <n>: <why>` for each other ! fence, nothing when all
# hold.
fm_ro_cover() {
  local root="$1"; shift
  "$(fe_python)" -I - "$root" "$FM_RO_MARK" "$@" <<'PY'
import os, re, sys
root, mark = sys.argv[1:3]
WM = re.compile(r"/bin/flow-worker-mode\.sh[\"']?(?:[ \t)]|$)")
SK = re.compile(r"/bin/flow-load-skills\.sh[\"']?(?:[ \t)]|$)")
for rel in sys.argv[3:]:
    lines = open(os.path.join(root, rel), encoding="utf-8").read().split("\n")
    i, k = 0, 0
    while i < len(lines):
        m = re.match(r"^([ \t]*)```!\s*$", lines[i])
        if not m:
            i += 1
            continue
        start, body = i + 1, []
        i += 1
        while i < len(lines) and not re.match(r"^[ \t]*```[ \t]*$", lines[i]):
            body.append(lines[i])
            i += 1
        i += 1
        k += 1
        code = [l for l in body if not l.lstrip().startswith("#")]
        if body and body[0].strip() == mark:
            continue
        if any(WM.search(l) for l in code):
            continue
        if k == 1 and any(SK.search(l) for l in code):
            continue
        why = "a skill-loading ! fence that is not the first ! fence" if any(SK.search(l) for l in code) \
            else "an unmarked ! fence that does not run flow-worker-mode.sh"
        print("%s line %d: %s" % (rel, start, why))
PY
}

if fm_run FM-RO1; then
_flow_test_begin "factory mode: every ! fence in a range factory mode skips carries the read-only marker as its first line, no other fence carries it, and each marked fence is read-only (FM-RO1, D-25)"
e2e_new fm-ro1-markers
# Source: design-step D-25 (the marker `# factory-mode: read-only` as the
# first line of each fence of its list; a marked fence holds no gh write, no
# git push, no > or >> to a path outside /dev/null and $TMPDIR, and no gh
# issue view or gh pr view of a text field). The expected set is FM_RO_LIST,
# written from D-25's list.
e2e_describe "every ! and bash fence of the commands, the skills and the reference files: which carry the marker, and the rules each marked fence must meet"
FM_RO_OUT=$(fm_ro_check "$E2E_ACTIVE_PLUGIN")
printf '%s\n' "$FM_RO_OUT" | _e2e_art
FM_RO_WANT=$(printf '%s\n' "$FM_RO_LIST" | while IFS='	' read -r FM_A FM_B; do printf '%s %s: ok\n' "$FM_A" "$FM_B"; done | LC_ALL=C sort)
e2e_expect_equal "$FM_RO_WANT" "$(printf '%s\n' "$FM_RO_OUT" | grep -v '^listed ' | LC_ALL=C sort)" "the marked fences, each with what it breaks (ok: nothing), against D-25's list"
while IFS='	' read -r FM_A FM_B; do
  e2e_expect_equal "listed $FM_A $FM_B: 1 fences" "$(printf '%s\n' "$FM_RO_OUT" | grep -F "listed $FM_A $FM_B: ")" "D-25's fence $FM_A $FM_B is one fence"
done <<< "$FM_RO_LIST"
# The check itself, on fences written to break one rule each: each must be
# named, so a scan that read nothing would not pass above.
e2e_describe "the check on a file of seven marked ! fences, each breaking one rule, and one marked fence that breaks none"
FM_RO_T="$E2E_DIR/ro-plugin"
mkdir -p "$FM_RO_T/commands"
{
  for FM_L in 'gh pr comment "$PR_NUM" --body x' 'git push origin HEAD' 'printf x > notes.txt' 'printf x >> "$HOME/log"' \
      'gh pr view "$PR_NUM" --json title,number' 'gh issue view 7 --comments' 'gh api --method POST repos/o/r/issues/7/comments -f body=x'; do
    printf '```!\n%s\n# T_BEGIN\n%s\n# T_END\ntrue\n```\n\n' "$FM_RO_MARK" "$FM_L"
  done
  printf '```!\n%s\n# OK_BEGIN\nX=$(gh pr view "$PR_NUM" --json state --jq .state 2>/dev/null)\nprintf "%%s\\n" "a > b" >&2\nprintf y > "$TMPDIR/x"\n# OK_END\ntrue\n```\n' "$FM_RO_MARK"
  printf '```bash\n# U_BEGIN\nprintf x\n%s\n# U_END\n```\n' "$FM_RO_MARK"
} > "$FM_RO_T/commands/t.md"
FM_RO_SELF=$(fm_ro_check "$FM_RO_T" commands/t.md | grep -v '^listed ')
printf '%s\n' "$FM_RO_SELF" | _e2e_art
e2e_expect_equal "commands/t.md T: gh write: gh pr comment
commands/t.md T: git push
commands/t.md T: redirection to notes.txt
commands/t.md T: redirection to \$HOME/log
commands/t.md T: gh pr view of text
commands/t.md T: gh issue view of text
commands/t.md T: gh write: gh api --method POST
commands/t.md OK: ok
marker not on the first line: commands/t.md U" "$FM_RO_SELF" "the check on the seven fences that break a rule, the one that breaks none, and a marker inside a fence"
# D-25's list is complete in pr.md, review.md and address.md: every other !
# fence of those files runs flow-worker-mode.sh, so it prints the factory
# mode and stops in a worker, or is the top skill-loading fence.
e2e_describe "the ! fences of pr.md, review.md and address.md: each is marked read-only, runs flow-worker-mode.sh, or is the top skill-loading fence"
FM_RO_COV=$(fm_ro_cover "$E2E_ACTIVE_PLUGIN" commands/pr.md commands/review.md commands/address.md)
printf 'unmarked ! fences:\n%s\n' "$FM_RO_COV" | _e2e_art
e2e_expect_equal "" "$FM_RO_COV" "the ! fences of pr.md, review.md and address.md that are not marked, run no flow-worker-mode.sh and are not the top skill-loading fence"
e2e_describe "the coverage rule on a file of six ! fences: the top skill-loading fence, a fence running flow-worker-mode.sh and a marked fence pass; a second skill-loading fence, a fence naming flow-worker-mode.sh only in a comment and a plain fence are named"
printf '%s\n' '```!' 'X=$("$R/bin/flow-load-skills.sh" pr)' 'true' '```' '' \
  '```!' 'FM=$("$R/bin/flow-worker-mode.sh" 2>/dev/null)' 'true' '```' '' \
  '```!' "$FM_RO_MARK" 'printf x' 'true' '```' '' \
  '```!' '"$R/bin/flow-load-skills.sh" review' 'true' '```' '' \
  '```!' '# runs "$R/bin/flow-worker-mode.sh" later' 'printf y' 'true' '```' '' \
  '```!' 'printf z' 'true' '```' > "$FM_RO_T/commands/c.md"
FM_RO_CSELF=$(fm_ro_cover "$FM_RO_T" commands/c.md)
printf '%s\n' "$FM_RO_CSELF" | _e2e_art
e2e_expect_equal "commands/c.md line 17: a skill-loading ! fence that is not the first ! fence
commands/c.md line 22: an unmarked ! fence that does not run flow-worker-mode.sh
commands/c.md line 28: an unmarked ! fence that does not run flow-worker-mode.sh" "$FM_RO_CSELF" "the coverage rule on the six fences"
fi

# ---------------------------------------------------------------- FM-GH1, FM-PATHS1 helpers
# The fences FM-GH1 runs: every fence of FM_WM_FENCES (the changed fences of
# start, pr, commit, review, address, resolve and two skills, each named by a
# line of its text) and the four factory blocks of the skills' reference
# files, by marker. A plugin copy whose listed fence lost its line runs one
# fence fewer for that file, and the per-file count fails.
FM_GH1_LIST="$FM_WM_FENCES
references/specification-capture.md	# SPEC_FACTORY_MARKER_BEGIN
references/specification-capture.md	# SPEC_FACTORY_REWRITE_BEGIN
references/specification-capture.md	# SPEC_FACTORY_DRAFT_BEGIN
references/branch-and-task-management.md	# BTM_FACTORY_PRECONDITIONS_BEGIN"
# The paths a worker stage may leave changed (design-step D-14; the journal
# and the job's goal file), for job 7 with goal issue-7-f2.
FM_PATHS_ALLOWED='.decisions/issue-7.md
.flow/goals/issue-7-f2.goal.yaml'
# fm_gh_stub — gh replaced by a stub that logs every call to
# $E2E_GH/calls.log and answers the reads P1's stand-in answers
# (P1_GH_FIXTURES: auth status, api user, issue view, repo view, pr list,
# issue list, label list); every other call is logged to unhandled.log and
# exits 99.
fm_gh_stub() {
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
  "auth status") printf '%s\n' "github.com" "  Logged in to github.com account e2e-user"; exit 0 ;;
  "api user") out "$d/user.json"; exit ;;
  "repo view") out "$d/repo.json"; exit ;;
  "issue view") out "$d/issue.json"; exit ;;
  "pr list"|"issue list"|"label list") printf '[]\n' > "$d/empty.json"; out "$d/empty.json"; exit ;;
esac
printf 'unhandled: %s\n' "${a[*]}" >> "$d/unhandled.log"
exit 99
STUB
  chmod +x "$E2E_BIN/gh"
  : > "$E2E_GH/calls.log"
  : > "$E2E_GH/unhandled.log"
  printf '%s\n' '{"nameWithOwner":"o/r","name":"r","owner":{"login":"o"},"defaultBranchRef":{"name":"main"},"url":"https://github.com/o/r"}' > "$E2E_GH/repo.json"
  printf '%s\n' '{"login":"e2e-user"}' > "$E2E_GH/user.json"
  printf '%s\n' '{"number":7,"title":"Factory mode","body":"Text.","state":"OPEN","labels":[],"assignees":[],"milestone":null,"comments":[]}' > "$E2E_GH/issue.json"
  printf 'gh: a stub logging every call; it answers auth status, api user, issue view (issue 7), repo view (o/r, default branch main), pr list, issue list and label list (empty), the reads of the P1 stand-in\n' | _e2e_art
}
# fm_gh_bad — the logged gh calls D-24 does not allow in factory mode
# (allowed: repo view, issue view --json state[,assignees], pr list --head,
# auth status, api user).
fm_gh_bad() {
  grep -vE '^(repo view( |$)|issue view [0-9]+ .*--json (state|state,assignees|assignees,state)( |$)|pr list --head |auth status( |$)|api user( |$))' "$E2E_GH/calls.log"
}
# fm_gh_seed — FM-CTX2's seeding (fm_seed: the main checkout with a probe
# record, job 7 in build with its clone, current directive FM_D7, a live
# lease), then: the clone's origin https://github.com/o/r.git (as prepare
# sets it to the main checkout's; the clone config the engine keeps copied
# again); prepare's two ignore steps as _write_ignore_rules applies them
# (fgit.ignore_lines written to .git/info/exclude, <runtime>/runs/.gitignore
# holding *); a head commit in the clone adding src/a.txt and the job's goal
# issue-7-f2 (active); the in/ files: issue.md, review-context.env (PR 12 at
# the head over main), pr-feedback.md (an inline item 901, a review with a
# review-cycle marker, a conversation item) and conflict-answers.md. Sets
# FM_WT, FM_IO, FM_HEAD, FM_BASE and FM_GENV.
fm_gh_seed() {
  fm_seed
  FM_WT=$(fm_wt 7)
  FM_IO=$(fm_io 7)
  _fe_in_scratch git -C "$FM_WT" remote set-url origin https://github.com/o/r.git || _e2e_result fail "set the clone's origin URL"
  cp "$FM_WT/.git/config" "$FM_F/jobs/issue-7/clone-config/config"
  "$(fe_python)" -I - "$E2E_ACTIVE_PLUGIN/bin" "$FM_F" "$FM_WT" <<'PY' || _e2e_result fail "applied prepare's ignore rules to the clone"
import os, sys
sys.path.insert(0, sys.argv[1])
import _flow_factory_git as fgit
fdir, clone = sys.argv[2:4]
_, runtime = fgit._flow_dirs(fdir)
os.makedirs(os.path.join(clone, runtime, "runs"), exist_ok=True)
with open(os.path.join(clone, runtime, "runs", ".gitignore"), "w", encoding="utf-8") as f:
    f.write("*\n")
os.makedirs(os.path.join(clone, ".git", "info"), exist_ok=True)
with open(os.path.join(clone, ".git", "info", "exclude"), "a", encoding="utf-8") as f:
    f.write("".join(x + "\n" for x in fgit.ignore_lines(fdir)))
PY
  printf 'ignore rules: %s/.git/info/exclude gains:\n%s\n' "$(fm_spell "$FM_WT")" "$(cd "$FM_WT" && tail -n 5 .git/info/exclude)" | fe_art
  mkdir -p "$FM_WT/src" "$FM_WT/.flow/goals"
  printf 'one\ntwo\nthree\nfour\nfive\n' > "$FM_WT/src/a.txt"
  python3 - "$REPO_ROOT/plugins/flow/tests/fixtures/goal/valid.yaml" "$FM_WT/.flow/goals/issue-7-f2.goal.yaml" <<'PY' || _e2e_result fail "wrote the job's goal"
import sys, yaml
g = yaml.safe_load(open(sys.argv[1], encoding="utf-8"))
g["metadata"]["id"] = "issue-7-f2"
g["lifecycle"]["status"] = "active"
yaml.safe_dump(g, open(sys.argv[2], "w", encoding="utf-8"), sort_keys=False)
PY
  { _fe_in_scratch git -C "$FM_WT" add -f src/a.txt .flow/goals/issue-7-f2.goal.yaml \
      && _fe_in_scratch git -C "$FM_WT" commit -q -m "head: the change"; } || _e2e_result fail "committed the head change in the clone"
  FM_BASE=$(_fe_in_scratch git -C "$FM_WT" rev-parse main)
  FM_HEAD=$(_fe_in_scratch git -C "$FM_WT" rev-parse HEAD)
  fe_mask_text "$FM_BASE" '<base oid>'
  fe_mask_text "$FM_HEAD" '<head oid>'
  mkdir -p "$FM_IO/in" "$FM_IO/out" "$E2E_DIR/tmp"
  # in/issue.md as the engine writes it (render_issue_md).
  "$(fe_python)" -I - "$E2E_ACTIVE_PLUGIN/bin" "$FM_IO/in/issue.md" <<'PY' || _e2e_result fail "wrote in/issue.md"
import sys
sys.path.insert(0, sys.argv[1])
import _flow_factory_text as ftext
with open(sys.argv[2], "w", encoding="utf-8") as f:
    text = ftext.render_issue_md([["title", "Factory mode"], ["body", "- [ ] The fences read the in/ files."]], [])
    f.write(text if text.endswith("\n") else text + "\n")
PY
  printf '%s\n' PR_NUM=12 "PR_HEAD_OID=$FM_HEAD" PR_BASE_REF=main "PR_BASE_OID=$FM_BASE" LINKED_ISSUE=7 REVIEW_MODE=self \
    REVIEW_CYCLE=2 ROUTE_CYCLE=1 MARKER_CYCLE=3 RESOLUTION_CYCLE=4 > "$FM_IO/in/review-context.env"
  # The route file beside it (#359 design-step F-05, F-08): a factory review
  # stops without one. The medium route at the head.
  printf '%s\n' ROUTE_RISK=medium ROUTE_SURFACES= ROUTE_CATEGORIES= MODEL_CODE_REVIEWER=sonnet MODEL_CONVENTION_CHECKER=sonnet \
    MODEL_TEST_RUNNER=sonnet MODEL_ERROR_HANDLER_INSPECTOR=sonnet MODEL_SECURITY_REVIEWER=sonnet MODEL_INTEGRATION_VERIFIER=sonnet \
    MODEL_FINDING_CRITIC=sonnet SECURITY_RUNS=1 INTEGRATION=off CRITIC=off "ROUTE_HEAD=$FM_HEAD" ROUTE_BASIS=gate_record > "$FM_IO/in/review-route.env"
  cat > "$FM_IO/in/pr-feedback.md" <<FB
<!-- factory-pr-feedback pr=12 head=$FM_HEAD -->
### inline 901 by @alice at 2026-12-01T10:01:00Z
path: src/a.txt line: 4
<<<UNTRUSTED_PR_ITEM id=901>>>
Rename four.
<<<END_UNTRUSTED_PR_ITEM id=901>>>

### review 902 by @bob at 2026-12-01T10:00:00Z
<<<UNTRUSTED_PR_ITEM id=902>>>
Please fix both.
<!-- FLOW_REVIEW_CYCLE:2 FINDINGS:[F1,F2] -->
<<<END_UNTRUSTED_PR_ITEM id=902>>>

### conversation 903 by @carol at 2026-12-01T10:03:00Z
<<<UNTRUSTED_PR_ITEM id=903>>>
Thanks.
<<<END_UNTRUSTED_PR_ITEM id=903>>>

FB
  printf '### src/a.txt base=%s hunk=%s\nchoice: keep-branch\n' "$FM_BASE" "$(printf '' | _e2e_sha256_stdin)" > "$FM_IO/in/conflict-answers.md"
  printf 'in/: issue.md, review-context.env (PR 12, head and base above, linked issue 7, review mode self, cycles 2 1 3 4), review-route.env (the medium route at the head), pr-feedback.md (inline 901 on src/a.txt line 4, review 902 with the marker FLOW_REVIEW_CYCLE:2 FINDINGS:[F1,F2], conversation 903), conflict-answers.md (one answer)\n' | _e2e_art
  printf 'Body of the pull request.\n\nCloses #7\n' > "$E2E_DIR/tmp/pr-body.md"
  : > "$E2E_DIR/tmp/rows"
  printf '## Self-review\n\nOne finding, fixed forward.\n' > "$E2E_DIR/tmp/body.md"
  : > "$E2E_DIR/tmp/hunk"
  # shellcheck disable=SC2207
  FM_GENV=($(fm_vars7) TMPDIR="$E2E_DIR/tmp")
}
# fm_gh_tmp <text> — a file made by mktemp directly in the fences' TMPDIR,
# holding the text (the blocks that post or write a file take only such a
# file, and some remove it).
fm_gh_tmp() {
  local f
  f=$(mktemp "$E2E_DIR/tmp/tmp.XXXXXX")
  printf '%s\n' "$1" > "$f"
  printf '%s\n' "$f"
}
# fm_gh_one <file> <locator> <fence file> [NAME=value ...] — run one fence
# of FM_GH1_LIST from job 7's clone with the eight worker variables, the
# argument and the inputs the model gives it (each fence's own, below).
# A fence that consumes a file, stores a question or names its run by the
# time (start's FlowRun block) runs under each shell on its own with a new
# input each time; E2E_OUT is then the first shell's.
fm_gh_one() {
  local rel="$1" loc="$2" src="$3" arg="" per=no keep="$E2E_REPO" sh shells="$E2E_FENCE_SHELLS" out="" first=""
  shift 3
  local inputs=()
  case "$rel" in
    commands/start.md) arg=7 ;;
    commands/review.md|commands/address.md|skills/feedback-resolution/SKILL.md) arg=12 ;;
  esac
  case "$rel	$loc" in
    *"	# PR_FACTORY_OUT_BEGIN") inputs=(PR_TITLE="Factory mode" PR_BODY_FILE="$E2E_DIR/tmp/pr-body.md") ;;
    *"	# FINDING_POST_BLOCK_BEGIN") inputs=(REVIEW_MODE=self PR_NUM=12 CYCLE_NUMBER=3 ROUTE_CYCLE=1 FINDING_TOTAL=0
        FINDING_ROWS_FILE="$E2E_DIR/tmp/rows" BODY_FILE="$E2E_DIR/tmp/body.md" REVIEW_RUN_PR_COMMANDS=yes) ;;
    commands/review.md*"	# RESOLUTION_COMMENT_BLOCK_BEGIN") per=review-resolution ;;
    *"	# REVIEW_CYCLE_MANIFEST_BLOCK_BEGIN") inputs=(REVIEW_PATH=B PR_NUM=12 CYCLE_NUMBER=3 COUNT_TOTAL=0) ;;
    *"	# STILL_APPLIES_BLOCK_BEGIN") inputs=(PR_NUM=12 COMMENT_ID=901) ;;
    *"	# FINDING_DISMISSED_BLOCK_BEGIN") per=dismissed ;;
    *"	# ADDRESS_FACTORY_REPLIES_BLOCK_BEGIN") per=replies ;;
    *"	# DISPUTED_ARRAY_BLOCK_BEGIN") inputs=(PR_NUM=12) ;;
    *"	# ADDRESS_FACTORY_RESOLUTION_BLOCK_BEGIN") per=address-resolution ;;
    commands/resolve.md*"	git checkout <headRefName>") inputs=(RESOLVE_TARGET=12); arg=12 ;;
    *"	# RESOLVE_FACTORY_ANSWER_BEGIN") inputs=(CONFLICT_PATH=src/a.txt BASE_SHA="$FM_BASE" HUNK_FILE="$E2E_DIR/tmp/hunk") ;;
    *"	# RESOLVE_FACTORY_ASK_BEGIN") per=ask ;;
    commands/start.md"	# FLOW_RUN_BLOCK_BEGIN") per=flowrun ;;
    *"	flow-pr-feedback.sh") inputs=(PR_NUM=12) ;;
    *"	# SPEC_FACTORY_MARKER_BEGIN") inputs=(FACTORY_STAGE=spec) ;;
    *"	# SPEC_FACTORY_REWRITE_BEGIN") inputs=(SPEC_BODY="Short spec." CRITERIA_BODY="- [ ] The fences read the in/ files." DESIGN_BODY="One block per step.") ;;
    *"	# SPEC_FACTORY_DRAFT_BEGIN") per=draft ;;
  esac
  E2E_REPO="$FM_WT"
  if [ "$per" = no ]; then
    cp "$src" "$E2E_DIR/fence.sh.raw"
    _e2e_run_code "$rel ($loc)" "$arg" "${FM_GENV[@]}" ${inputs[@]+"${inputs[@]}"} "$@"
  else
    for sh in $shells; do
      case "$per" in
        review-resolution) inputs=(PR_NUM=12 CYCLE_NUMBER=3 RES_BODY_FILE="$(fm_gh_tmp 'Resolved in this pull request.
<!-- FLOW_RESOLUTION_CYCLE:3 RESOLVED:[F1] ESCALATED:[] DISPUTED:[] -->')") ;;
        dismissed) inputs=(PR_NUM=12 CYCLE_NUMBER=2 FINDING_ID=F1 REASON=factually-incorrect
            DISMISS_FILE="$(fm_gh_tmp '{"category": "logic", "location": "src/a.txt:4", "evidence": "src/a.txt:4 already reads four"}')") ;;
        replies) inputs=(COMMENT_ID=901 REPLY_FILE="$(fm_gh_tmp 'Fixed in this cycle.')") ;;
        address-resolution) inputs=(CYCLE_NUMBER=4 RES_BODY_FILE="$(fm_gh_tmp 'Resolved in this cycle.
<!-- FLOW_RESOLUTION_CYCLE:4 RESOLVED:[F1] ESCALATED:[] DISPUTED:[F2] -->')") ;;
        ask) inputs=(CONFLICT_PATH=src/a.txt BASE_SHA="$FM_BASE" HUNK_FILE="$E2E_DIR/tmp/hunk" CONFLICT_KIND=semantic
            QUESTION_SITUATION="Both sides change line 2 of src/a.txt." QUESTION_TRIED="Read both sides; they compete."
            OPTION_1=keep-branch OPTION_2=keep-base QUESTION_RISK="The other side's line 2 is lost.") ;;
        draft) inputs=(SPEC_ELEMENT="non-goals" SPEC_DRAFT="No new command.") ;;
        flowrun) inputs=(FM_FLOW_RUN_SHELL="$sh") ;;
      esac
      cp "$src" "$E2E_DIR/fence.sh.raw"
      E2E_FENCE_SHELLS="$sh"
      _e2e_run_code "$rel ($loc) under $sh" "$arg" "${FM_GENV[@]}" "${inputs[@]}" "$@"
      [ -n "$first" ] || { first=1; out="$E2E_OUT|$E2E_ERR|$E2E_RC"; }
    done
    E2E_FENCE_SHELLS="$shells"
    E2E_OUT=${out%%|*}; out=${out#*|}; E2E_ERR=${out%|*}; E2E_RC=${out##*|}
  fi
  E2E_REPO="$keep"
}
# fm_gh_in <file> <patterns> — true when the file matches one of the case
# patterns, separated by | (a | inside a variable is not a case alternation).
fm_gh_in() {
  local q rest="$2|"
  while [ -n "$rest" ]; do
    q=${rest%%|*}; rest=${rest#*|}
    # shellcheck disable=SC2254
    case "$1" in $q) return 0 ;; esac
  done
  return 1
}
# fm_gh_run <what> <file pattern> [NAME=value ...] — run each entry of
# FM_GH1_LIST whose file matches the pattern (a case pattern), each walker
# fence holding the entry's line, with the lease written again first. Counts
# per file go to $E2E_DIR/gh1-<what>.counts (<file> <fences run>); FM_GH_ON,
# FM_GH_STOPS and FM_GH_MISS count the fences that printed FACTORY_MODE=on,
# the stop line, and a FACTORY_INPUT_MISSING= line.
fm_gh_run() {
  local what="$1" pat="$2" f l p
  shift 2
  FM_GH_ON=0; FM_GH_STOPS=0; FM_GH_MISS=0; FM_GH_RAN=0
  while IFS='	' read -r f l; do
    fm_gh_in "$f" "$pat" || continue
    for p in "$FM_WM/$(printf '%s' "$f" | tr '/' '%')"#*; do
      [ -f "$p" ] && grep -qF -- "$l" "$p" || continue
      fm_lease 7 0 > /dev/null
      fm_gh_one "$f" "$l" "$p" "$@"
      printf '%s\n' "$f" >> "$E2E_DIR/gh1-$what.counts"
      FM_GH_RAN=$((FM_GH_RAN + 1))
      printf '(%s) %s: %s: exit %s\n%s\n' "$what" "$f" "$l" "$E2E_RC" "$(printf '%s\n' "$E2E_OUT" | head -n 3)" | fe_art
      printf '%s\n' "$E2E_OUT" | grep -x 'FACTORY_MODE=on' >/dev/null && FM_GH_ON=$((FM_GH_ON + 1))
      printf '%s\n' "$E2E_OUT" | grep -xF "$FM_STOP" >/dev/null && FM_GH_STOPS=$((FM_GH_STOPS + 1))
      printf '%s\n' "$E2E_OUT" | grep '^FACTORY_INPUT_MISSING=' >/dev/null && FM_GH_MISS=$((FM_GH_MISS + 1))
    done
  done <<L
$FM_GH1_LIST
L
}
# fm_gh_counts <what> <file pattern> — per file: the list's entries and the
# fences run, one `<file> <listed> <run>` line each.
fm_gh_counts() {
  local f
  printf '%s\n' "$FM_GH1_LIST" | cut -f1 | LC_ALL=C sort -u | while read -r f; do
    fm_gh_in "$f" "$2" || continue
    printf '%s %s %s\n' "$f" "$(printf '%s\n' "$FM_GH1_LIST" | cut -f1 | grep -cxF "$f")" \
      "$(grep -cxF "$f" "$E2E_DIR/gh1-$1.counts" 2>/dev/null || true)"
  done
}
# fm_gh_want_counts <what> <file pattern> — each file ran as many fences as
# the list names for it.
fm_gh_want_counts() {
  local f n r
  while read -r f n r; do
    e2e_expect_equal "$n" "${r:-0}" "($1) fences of $f run in factory mode: as many as the list names"
  done <<L
$(fm_gh_counts "$1" "$2")
L
}

# ---------------------------------------------------------------- FM-GH1, FM-PATHS1
if fm_run FM-GH1 || fm_run FM-PATHS1; then
_flow_test_begin "factory mode: every changed fence runs in a valid worker, prints FACTORY_MODE=on, stops nowhere, misses no input and makes only D-24's gh reads; the fences of start, pr, review and address leave only the journal and the goal changed (FM-GH1, FM-PATHS1, D-05, D-14, D-24)"
fe_new fm-gh1-fences
# Source: design-step D-24 (in factory mode the reads that stay are gh repo
# view, issue view --json state[,assignees], pr list --head, auth status and
# api user; no pr view, pr diff or api comments|reviews|commits|contents|files
# call); D-05 (a fence prints FACTORY_MODE=on and runs its factory path, and
# prints the stop line otherwise); D-14 (a build, open_pr, review or rework
# stage may leave only <journal dir>/issue-N.md and <runtime dir>/goals/<goal
# id>.goal.yaml changed); plan W5-1 FM-GH1 (the per-file list, the invalid
# context case for start) and FM-PATHS1 (map-design 8.2: prepare's two
# ignore steps applied). The fences run are FM_GH1_LIST; with FM_ONLY naming
# FM-PATHS1 alone only start, pr, review and address run.
fm_gh_stub
fm_gh_seed
FM_WM="$E2E_DIR/wm"
fm_wm_walk "$E2E_ACTIVE_PLUGIN" "$FM_WM"
e2e_describe "(valid) job 7's valid context from its clone: the fences of start, pr, review and address"
fm_gh_run valid 'commands/start.md|commands/pr.md|commands/review.md|commands/address.md'
FM_GH_A="$FM_GH_RAN $FM_GH_ON $FM_GH_STOPS $FM_GH_MISS"
FM_PORC=$(_fe_in_scratch git -C "$FM_WT" status --porcelain=v1 --untracked-files=all)
printf 'clone status after the fences of start, pr, review and address:\n%s\n' "$FM_PORC" | fe_art
if fm_run FM-PATHS1; then
  e2e_expect_equal "" "$(printf '%s\n' "$FM_PORC" | sed -n 's/^.. //p' | sed 's/^.* -> //' | grep -vxF "$FM_PATHS_ALLOWED" | grep .)" \
    "(FM-PATHS1) paths the clone's status names outside D-14's allowed list (the journal and the job's goal file)"
fi
if fm_run FM-GH1; then
  e2e_describe "(valid) the fences of commit, resolve, the two skills and the reference files"
  fm_gh_run valid 'commands/commit.md|commands/resolve.md|skills/*|references/*'
  FM_GH_B="$FM_GH_RAN $FM_GH_ON $FM_GH_STOPS $FM_GH_MISS"
  FM_GH_N=$(printf '%s\n' "$FM_GH1_LIST" | grep -c .)
  e2e_expect_equal "$FM_GH_N $FM_GH_N 0 0" "$(( ${FM_GH_A%% *} + ${FM_GH_B%% *} )) $(( $(printf '%s' "$FM_GH_A" | cut -d' ' -f2) + $(printf '%s' "$FM_GH_B" | cut -d' ' -f2) )) $(( $(printf '%s' "$FM_GH_A" | cut -d' ' -f3) + $(printf '%s' "$FM_GH_B" | cut -d' ' -f3) )) $(( $(printf '%s' "$FM_GH_A" | cut -d' ' -f4) + $(printf '%s' "$FM_GH_B" | cut -d' ' -f4) ))" \
    "(valid) fences run, fences printing FACTORY_MODE=on, fences printing the stop line, fences printing FACTORY_INPUT_MISSING="
  fm_gh_counts valid '*' | _e2e_art
  fm_gh_want_counts valid '*'
  printf 'gh calls (union):\n%s\n' "$(LC_ALL=C sort -u "$E2E_GH/calls.log")" | fe_art
  e2e_expect_equal "" "$(fm_gh_bad | LC_ALL=C sort -u)" "(valid) gh calls outside D-24's allowed reads"
  e2e_expect_equal "" "$(cat "$E2E_GH/unhandled.log")" "(valid) gh calls the stub could not answer"
  e2e_describe "(invalid) start's fences with a directive that is not the job's current one: none prints FACTORY_MODE=on"
  : > "$E2E_GH/calls.log"
  FM_GENV_KEEP=("${FM_GENV[@]}")
  FM_GENV=("${FM_GENV[@]/FLOW_FACTORY_DIRECTIVE=$FM_D7/FLOW_FACTORY_DIRECTIVE=issue-7-j1-build-9}")
  fm_gh_run invalid 'commands/start.md'
  e2e_expect_equal "4 0 4" "$FM_GH_RAN $FM_GH_ON $FM_GH_STOPS" "(invalid) start's fences run, fences printing FACTORY_MODE=on, fences printing the stop line"
  e2e_expect_equal "" "$(cat "$E2E_GH/calls.log")" "(invalid) gh calls"
  FM_GENV=("${FM_GENV_KEEP[@]}")
fi
fi

# ---------------------------------------------------------------- FM-GH2
# Every gh call written in the commands a worker runs and the skills they
# load, each with its class (plan W5-1 FM-GH2), written by hand from those
# files. Each entry is <file> TAB <class> TAB <call: gh, its command and,
# when it is a word, its subcommand> TAB <count> TAB <where>:
#   a  one of D-24's reads, which P1's stand-in answers (repo view, issue
#      view --json state[,assignees], pr list --head, auth status, api user);
#      where is -
#   b  inside a fence factory mode replaces: where is the line FM_WM_FENCES
#      names that fence by
#   c  inside a step whose factory-mode sentence says it is not run: where is
#      <a line that starts the step> | <the first line after it>; a call on a
#      code line of a ! fence is never c, because Claude Code runs every !
#      fence of a command when it loads it
#   d  a row of the file's Tier Classification table, which names an action
#      and runs nothing; where is -
# The scan gives each call it finds to the first entry, in the order b, c,
# d, a, whose file and call match and whose class holds there; a call no
# entry takes fails, and so does an entry that takes more or fewer calls
# than its count.
FM_GH2_FILES="commands/start.md commands/pr.md commands/review.md commands/address.md commands/commit.md commands/resolve.md skills/specification-capture/SKILL.md skills/branch-and-task-management/SKILL.md skills/feedback-resolution/SKILL.md skills/merge-conflict-resolution/SKILL.md skills/goal-contract-capture/SKILL.md references/specification-capture.md references/branch-and-task-management.md references/feedback-resolution.md"
FM_GH2_LIST='commands/start.md	b	gh auth status	1	PREFLIGHT_STATE=BLOCKED
commands/start.md	b	gh issue view	1	PREFLIGHT_STATE=BLOCKED
commands/start.md	b	gh repo view	3	### Issue Reference
commands/start.md	b	gh issue view	2	### Issue Reference
commands/start.md	b	gh api	2	### Issue Reference
commands/start.md	c	gh issue edit	1	[ask: decision] If zero acceptance criteria found | Only after every criterion shows PASS
commands/start.md	c	gh issue edit	1	**Assign the issue** | **FlowGoal auto-creation
commands/start.md	d	gh issue edit	1	-
commands/pr.md	b	gh repo view	2	# REVIEW_EXCEPTIONS_BLOCK_BEGIN
commands/pr.md	b	gh issue view	1	# REVIEW_EXCEPTIONS_BLOCK_BEGIN
commands/pr.md	b	gh pr list	1	# REVIEW_EXCEPTIONS_BLOCK_BEGIN
commands/pr.md	c	gh pr create	1	9. **Push** | 10. **Create PR**
commands/pr.md	c	gh pr create	2	10. **Create PR** | 11. **Suggest reviewers**
commands/pr.md	c	gh pr view	2	12. **Verify** | 13. **Manifest emit**
commands/pr.md	c	gh repo view	1	13. **Manifest emit** | ### Blocks named by steps 8 and 9
commands/pr.md	c	gh pr view	1	13. **Manifest emit** | ### Blocks named by steps 8 and 9
commands/pr.md	c	gh pr list	1	13. **Manifest emit** | ### Blocks named by steps 8 and 9
commands/pr.md	c	gh issue list	1	13. **Manifest emit** | ### Blocks named by steps 8 and 9
commands/pr.md	d	gh pr create	1	-
commands/commit.md	b	gh repo view	1	### Recent Commits (for style)
commands/commit.md	b	gh issue view	1	### Recent Commits (for style)
commands/resolve.md	b	gh repo view	1	git checkout <headRefName>
commands/resolve.md	b	gh pr view	1	git checkout <headRefName>
commands/resolve.md	a	gh auth status	1	-
commands/review.md	b	gh repo view	4	# FLOWGOAL_BLOCK_BEGIN
commands/review.md	b	gh pr view	3	# FLOWGOAL_BLOCK_BEGIN
commands/review.md	b	gh pr checkout	2	# FLOWGOAL_BLOCK_BEGIN
commands/review.md	b	gh api	2	# FLOWGOAL_BLOCK_BEGIN
commands/review.md	b	gh pr diff	1	# FLOWGOAL_BLOCK_BEGIN
commands/review.md	b	gh repo view	1	# PREVIOUS_CYCLES_BLOCK_BEGIN
commands/review.md	b	gh api	3	# PREVIOUS_CYCLES_BLOCK_BEGIN
commands/review.md	b	gh api user	1	# PREVIOUS_CYCLES_BLOCK_BEGIN
commands/review.md	b	gh repo view	2	# REVIEW_CHECKOUT_BLOCK_BEGIN
commands/review.md	b	gh pr view	2	# REVIEW_CHECKOUT_BLOCK_BEGIN
commands/review.md	b	gh api user	1	# REVIEW_CHECKOUT_BLOCK_BEGIN
commands/review.md	b	gh pr checkout	2	# REVIEW_CHECKOUT_BLOCK_BEGIN
commands/review.md	b	gh auth git-credential	1	# REVIEW_CHECKOUT_BLOCK_BEGIN
commands/review.md	b	gh repo view	1	# REVIEW_MODE_BLOCK_BEGIN
commands/review.md	b	gh pr view	1	# REVIEW_MODE_BLOCK_BEGIN
commands/review.md	b	gh api user	1	# REVIEW_MODE_BLOCK_BEGIN
commands/review.md	b	gh issue create	1	gh issue create --title "{title}"
commands/review.md	b	gh repo view	1	# FINDING_POST_BLOCK_BEGIN
commands/review.md	b	gh pr review	1	# FINDING_POST_BLOCK_BEGIN
commands/review.md	b	gh repo view	1	# RESOLUTION_COMMENT_BLOCK_BEGIN
commands/review.md	b	gh pr comment	1	# RESOLUTION_COMMENT_BLOCK_BEGIN
commands/review.md	b	gh repo view	1	# REVIEW_CYCLE_MANIFEST_BLOCK_BEGIN
commands/review.md	c	gh issue view	2	Read the issue text — `gh issue view <LINKED_ISSUE> | RISK_MAP=<area>|<plausible wrong version>
commands/review.md	c	gh pr diff	1	The goal hunk comes from the file list the section already fetched | Then get the pull request
commands/review.md	c	gh api	1	The goal hunk comes from the file list the section already fetched | Then get the pull request
commands/review.md	c	gh pr checkout	1	### Path A: Agent Teams | ### Path B: Single Session
commands/review.md	c	gh pr view	1	Path B agents carry no `model` parameter | In factory mode (`FACTORY_MODE=on` above): the plan `REVIEW_ROUTE_BLOCK` printed
commands/review.md	c	gh pr diff	1	Path B agents carry no `model` parameter | In factory mode (`FACTORY_MODE=on` above): the plan `REVIEW_ROUTE_BLOCK` printed
commands/review.md	c	gh api	1	Path B agents carry no `model` parameter | In factory mode (`FACTORY_MODE=on` above): the plan `REVIEW_ROUTE_BLOCK` printed
commands/review.md	c	gh pr review	1	## Phase 4: VERIFY | 1. **TaskList**: Confirm all review facets complete
commands/review.md	c	gh pr review	4	- In factory mode (`FACTORY_MODE=on` above) the two tasks below | - On an external review, LOW-confidence
commands/review.md	c	gh pr comment	2	- In factory mode (`FACTORY_MODE=on` above) the two tasks below | - On an external review, LOW-confidence
commands/review.md	c	gh pr comment	1	the block posts nothing. It writes the body to | comment URL). If it is non-zero
commands/review.md	d	gh pr checkout	1	-
commands/review.md	d	gh pr review	1	-
commands/review.md	d	gh pr comment	1	-
commands/review.md	a	gh repo view	2	-
commands/address.md	b	gh repo view	3	# INLINE_COMMENTS_BLOCK_BEGIN
commands/address.md	b	gh pr view	1	# INLINE_COMMENTS_BLOCK_BEGIN
commands/address.md	b	gh api	4	# INLINE_COMMENTS_BLOCK_BEGIN
commands/address.md	b	gh repo view	1	# STILL_APPLIES_BLOCK_BEGIN
commands/address.md	b	gh api	1	# STILL_APPLIES_BLOCK_BEGIN
commands/address.md	b	gh repo view	1	"### Review Cycle"
commands/address.md	b	gh pr view	1	"### Review Cycle"
commands/address.md	b	gh repo view	1	# FINDING_DISMISSED_BLOCK_BEGIN
commands/address.md	b	gh issue create	1	gh issue create --title "{title}"
commands/address.md	b	gh repo view	1	# DISPUTED_ARRAY_BLOCK_BEGIN
commands/address.md	c	gh pr checkout	3	`gh pr checkout` stays inline | Pre-resolve check
commands/address.md	c	gh repo view	1	`gh pr checkout` stays inline | Pre-resolve check
commands/address.md	c	gh pr comment	2	subject: "Post resolution comment" | Group related feedback.
commands/address.md	c	gh repo view	1	8. **Reply to individual review comments** | 9. **Post resolution comment**
commands/address.md	c	gh api	1	8. **Reply to individual review comments** | 9. **Post resolution comment**
commands/address.md	c	gh repo view	1	9. **Post resolution comment** | 10. **Update the PR body**
commands/address.md	c	gh pr comment	2	9. **Post resolution comment** | 10. **Update the PR body**
commands/address.md	c	gh repo view	1	10. **Update the PR body** | 11. **TaskList**
commands/address.md	c	gh pr view	2	10. **Update the PR body** | 11. **TaskList**
commands/address.md	c	gh pr edit	2	10. **Update the PR body** | 11. **TaskList**
commands/address.md	c	gh pr edit	2	12. **Conditional re-request review** | [ask: decision] If cycle >= `reviewCycleLimit`
skills/branch-and-task-management/SKILL.md	b	gh repo view	1	BTM_GO=factory
skills/branch-and-task-management/SKILL.md	c	gh issue view	2	## Issue Context Loading | ## Impact Analysis
skills/feedback-resolution/SKILL.md	c	gh pr comment	2	## Verify and Re-Request | (end of file)
skills/feedback-resolution/SKILL.md	c	gh pr edit	2	## Verify and Re-Request | (end of file)'
# fm_gh2_scan <plugin root> — the scan: one line per entry whose count is not
# met, one per call no entry takes, then `calls=<n> entries=<n>`.
fm_gh2_scan() {
  "$(fe_python)" -I - "$1" "$FM_GH2_LIST" "$FM_WM_FENCES" $FM_GH2_FILES <<'PY'
import os, re, sys
root, listed, wm = sys.argv[1:4]
rels = sys.argv[4:]
GROUPS = ("agent-task alias api attestation auth browse cache co codespace completion config copilot extension gist "
          "gpg-key issue label org pr preview project release repo ruleset run search secret ssh-key status variable workflow").split()
CALL = re.compile(r"(?<![A-Za-z0-9_./$-])gh +(%s)\b( +([a-z][a-z-]*)\b)?" % "|".join(map(re.escape, GROUPS)))
ALLOWED = re.compile(r"^gh +(repo +view\b|auth +status\b|api +user\b|pr +list\b.*--head\b|issue +view\b.*--json[ =]+(state|state,assignees|assignees,state)\b(?![,\w]))")
FACTORY = re.compile(r"factory mode", re.I)
SKIP = re.compile(r"not run|run no |skip|instead|nothing is posted|posts? nothing|\bno [^.]*`gh ", re.I)
wm_set = [tuple(l.split("\t")) for l in wm.split("\n") if l.strip()]
ents = []
for l in listed.split("\n"):
    if not l.strip():
        continue
    f, c, k, n, w = l.split("\t")
    ents.append({"file": f, "cls": c, "call": k, "want": int(n), "where": w, "got": 0, "line": l})
calls = 0
problems = []
for rel in rels:
    path = os.path.join(root, rel)
    lines = open(path, encoding="utf-8").read().split("\n")
    fence_of, fences, i = {}, [], 0
    heading = {}
    cur = None
    while i < len(lines):
        m = re.match(r"^([ \t]*)```(\S*)[ \t]*$", lines[i])
        if m:
            start, kind = i, m.group(2)
            i += 1
            while i < len(lines) and not re.match(r"^[ \t]*```[ \t]*$", lines[i]):
                fence_of[i] = len(fences)
                heading[i] = cur
                i += 1
            fences.append((start, i, kind, "\n".join(lines[start + 1:i])))
            i += 1
            continue
        if re.match(r"^#{1,6} ", lines[i]):
            cur = lines[i].strip()
        heading[i] = cur
        i += 1
    def span(where):
        a, b = where.split(" | ", 1)
        s = next((j for j, l in enumerate(lines) if a in l), None)
        if s is None:
            return None
        e = len(lines) if b == "(end of file)" else next((j for j in range(s + 1, len(lines)) if b in lines[j]), None)
        return (s, e) if e is not None else None
    def holds(e, j, text):
        cls = e["cls"]
        fi = fence_of.get(j)
        if cls == "b":
            if fi is None or (rel, e["where"]) not in wm_set:
                return False
            _, _, kind, body = fences[fi]
            return kind in ("!", "bash") and "flow-worker-mode.sh" in body and e["where"] in body
        if cls == "c":
            sp = span(e["where"])
            if sp is None or not sp[0] <= j < sp[1]:
                return False
            if fi is not None and fences[fi][2] == "!" and not lines[j].lstrip().startswith("#"):
                return False
            return any(FACTORY.search(lines[x]) and SKIP.search(lines[x]) for x in range(sp[0], sp[1]))
        if cls == "d":
            return fi is None and lines[j].lstrip().startswith("|") and heading.get(j) == "## Tier Classification"
        if cls == "a":
            return bool(ALLOWED.match(text))
        return False
    order = {"b": 0, "c": 1, "d": 2, "a": 3}
    cands_all = sorted((e for e in ents if e["file"] == rel), key=lambda e: order.get(e["cls"], 9))
    for j, l in enumerate(lines):
        for m in CALL.finditer(l):
            calls += 1
            key = "gh " + m.group(1) + (" " + m.group(3) if m.group(3) else "")
            text = l[m.start():]
            if fence_of.get(j) is None:
                text = text.split("`", 1)[0]
            for e in cands_all:
                if e["call"] == key and holds(e, j, text):
                    e["got"] += 1
                    break
            else:
                problems.append("in no class: %s:%d: %s" % (rel, j + 1, text.strip()[:100]))
for e in ents:
    if e["got"] != e["want"]:
        problems.append("entry takes %d calls, its count is %d: %s" % (e["got"], e["want"], e["line"].replace("\t", " | ")))
for p in problems:
    print(p)
print("calls=%d entries=%d" % (calls, len(ents)))
PY
}

if fm_run FM-GH2; then
_flow_test_begin "factory mode: every gh call written in the commands a worker runs and the skills they load is a D-24 read, inside a fence factory mode replaces, in a step factory mode does not run, or a tier-table row, as the hand-written list says (FM-GH2, D-24)"
e2e_new fm-gh2-classes
# Source: plan W5-1 FM-GH2 (the classes; the expected list written by hand
# from start.md, pr.md, review.md, address.md, commit.md and the skills they
# load; a new gh call in no class fails); design-step D-24 (the allowed
# reads); D-25 (a ! fence runs when the command loads, so its calls are
# never in a skipped step); FM_WM_FENCES (the fences factory mode replaces).
# resolve.md is scanned too: /flow:resolve is a factory stage (W4-5).
e2e_describe "the files: $FM_GH2_FILES; the list: $(printf '%s\n' "$FM_GH2_LIST" | grep -c .) entries"
FM_GH2_OUT=$(fm_gh2_scan "$E2E_ACTIVE_PLUGIN")
printf '%s\n' "$FM_GH2_OUT" | _e2e_art
e2e_expect_equal "" "$(printf '%s\n' "$FM_GH2_OUT" | grep -v '^calls=')" "gh calls in no class, and entries whose count is not met"
e2e_expect_equal "calls=$(printf '%s\n' "$FM_GH2_LIST" | cut -f4 | awk '{ s += $1 } END { print s + 0 }') entries=$(printf '%s\n' "$FM_GH2_LIST" | grep -c .)" "$(printf '%s\n' "$FM_GH2_OUT" | grep '^calls=')" "the gh calls the scan found and the entries it read: as many as the list counts and holds"
e2e_expect_equal yes "$([ "$(printf '%s\n' "$FM_GH2_LIST" | grep -c .)" -ge 80 ] && echo yes || echo no)" "the list holds its entries (a quote inside it would cut it short)"
# The scan itself: a plugin copy whose address.md step 12 gains a prose
# line with a gh pr view of the body and no factory-mode sentence of its own.
e2e_describe "the scan on a plugin copy whose address.md step 12 gains the line: Read the body first with gh pr view --json body."
e2e_copy_plugin "$E2E_PLUGIN_DIR" "$E2E_DIR/plugin" || _e2e_result fail "copied the plugin"
"$(fe_python)" -I - "$E2E_DIR/plugin/commands/address.md" <<'PY' || _e2e_result fail "edited the copy's address.md"
import sys
p = sys.argv[1]
t = open(p, encoding="utf-8").read()
a = "12. **Conditional re-request review**:\n"
assert t.count(a) == 1
t = t.replace(a, a + "\n    Read the body first with `gh pr view --json body`.\n", 1)
open(p, "w", encoding="utf-8").write(t)
PY
FM_GH2_NEG=$(fm_gh2_scan "$E2E_DIR/plugin")
printf '%s\n' "$FM_GH2_NEG" | _e2e_art
e2e_expect_equal "in no class: commands/address.md: gh pr view --json body" "$(printf '%s\n' "$FM_GH2_NEG" | grep -v '^calls=' | sed 's/:[0-9]*: /: /')" "the scan names the new call and nothing else"
e2e_expect_equal 1 "$(printf '%s\n' "$FM_GH2_NEG" | grep -c '^calls=')" "the scan of the copy ran to its end"
fi

# ---------------------------------------------------------------- FM-IFACE1
# The factory interface (map-design 10.4; plan W5-1 FM-IFACE1): the in/ files
# and FLOW_FACTORY_* variables references/flow-factory.md names, against
# (a) what the engine writes: the variables worker_env sets (its own
# assignment and the slot names it takes from jobs.slot_env), job.env, which
# rewrite_in writes, and every file the engine writes into J/in-copies/,
# which rewrite_in copies into in/; plus the files the reference marks as
# written by phase 1f or 1g; and (b) what the commands, the skills, the
# skills' reference files and the stage prompts name. The names no command
# reads, each with its reason, are FM_IFACE_UNREAD.
FM_IFACE_UNREAD='in/job.env	the same four values reach a command as variables (references/flow-factory.md, in/job.env)
FLOW_FACTORY_MAIN	read by context --mode, await and the hooks to find the main checkout; a command reads the mode, not this
FLOW_FACTORY_PORT_BASE	a worker slot'"'"'s first port, for the project'"'"'s own servers and tests (jobs.slot_env)
FLOW_FACTORY_SLOT	the worker slot index, for the project'"'"'s own servers and tests (jobs.slot_env)'
if fm_run FM-IFACE1; then
_flow_test_begin "factory mode: the in/ files and FLOW_FACTORY_* variables references/flow-factory.md names are the ones the engine writes and the ones the commands read (FM-IFACE1)"
e2e_new fm-iface1-interface
# Source: map-design 10.4 (the interface list against what the engine writes
# and what the commands read); plan W5-1 FM-IFACE1; references/flow-factory.md
# (the tables of "The in/ files" and "FLOW_FACTORY_* variables").
e2e_describe "references/flow-factory.md's tables; bin/_flow_factory*.py read with ast; commands/, skills/, references/specification-capture.md, references/branch-and-task-management.md and templates/factory/ searched for the names"
"$(fe_python)" -I - "$E2E_ACTIVE_PLUGIN" "$FM_IFACE_UNREAD" > "$E2E_DIR/iface.out" <<'PY' || _e2e_result fail "read the interface names"
import ast, glob, os, re, sys
root, unread_text = sys.argv[1:3]
doc = open(os.path.join(root, "references", "flow-factory.md"), encoding="utf-8").read()
doc_files, marked = set(), set()
for m in re.finditer(r"^\| `in/([a-z-]+\.[a-z]+)` \|([^|]*)\|", doc, re.M):
    doc_files.add("in/" + m.group(1))
    if re.search(r"\bphase 1[fg]\b", m.group(2)):
        marked.add("in/" + m.group(1))
doc_vars = set(re.findall(r"^\| `(FLOW_FACTORY_[A-Z_]+)` \|", doc, re.M))
bins = sorted(glob.glob(os.path.join(root, "bin", "_flow_factory*.py")))
trees = {os.path.basename(p): ast.parse(open(p, encoding="utf-8").read()) for p in bins}
def func(tree, name):
    return next(n for n in ast.walk(tree) if isinstance(n, ast.FunctionDef) and n.name == name)
def is_join(n):
    return isinstance(n, ast.Call) and isinstance(n.func, ast.Attribute) and n.func.attr == "join"
# The module-level string constants of every engine module (such as
# _flow_factory_categories.py's ROUTE_COPY), so a join that names a file
# through one (fcat.ROUTE_COPY) is read as that name (plan 1f W6-1).
named = {}
for tree in trees.values():
    for n in tree.body:
        if isinstance(n, ast.Assign) and isinstance(n.value, ast.Constant) and isinstance(n.value.value, str):
            for t in n.targets:
                if isinstance(t, ast.Name):
                    named.setdefault(t.id, set()).add(n.value.value)
def const_of(a):
    if isinstance(a, ast.Constant) and isinstance(a.value, str):
        return a.value
    if isinstance(a, ast.Attribute) and len(named.get(a.attr, ())) == 1:
        return next(iter(named[a.attr]))
    return None
def consts(n):
    return [c for c in map(const_of, n.args) if c is not None]
launch = trees["_flow_factory_launch.py"]
we = func(launch, "worker_env")
eng_vars = set()
for n in ast.walk(we):
    if isinstance(n, ast.Dict):
        eng_vars |= {k.value for k in n.keys if isinstance(k, ast.Constant) and str(k.value).startswith("FLOW_FACTORY_")}
calls_slot = any(isinstance(n, ast.Call) and isinstance(n.func, ast.Attribute) and n.func.attr == "slot_env" for n in ast.walk(we))
if calls_slot:
    for n in ast.walk(trees["_flow_factory_jobs.py"]):
        if isinstance(n, ast.Assign) and any(isinstance(t, ast.Name) and t.id == "SLOT_NAMES" for t in n.targets):
            eng_vars |= {e.value for e in n.value.elts if str(e.value).startswith("FLOW_FACTORY_")}
eng_files = set()
for n in ast.walk(func(launch, "rewrite_in")):
    if is_join(n):
        eng_files |= {"in/" + c for c in consts(n) if re.match(r"^[a-z-]+\.[a-z]+$", c)}
for name, tree in trees.items():
    for fn in [n for n in ast.walk(tree) if isinstance(n, (ast.FunctionDef, ast.AsyncFunctionDef))]:
        copies = set()
        for n in ast.walk(fn):
            if isinstance(n, ast.Assign) and is_join(n.value) and consts(n.value)[-1:] == ["in-copies"]:
                copies |= {t.id for t in n.targets if isinstance(t, ast.Name)}
            if isinstance(n, ast.Assign) and isinstance(n.value, ast.Attribute) and n.value.attr == "jdir":
                pass
        for n in ast.walk(fn):
            if not is_join(n):
                continue
            args = n.args
            for k, a in enumerate(args[:-1]):
                nxt = args[k + 1]
                after_copies = (isinstance(a, ast.Constant) and a.value == "in-copies") or (isinstance(a, ast.Name) and a.id in copies)
                if after_copies and const_of(nxt) is not None and re.match(r"^[a-z-]+\.[a-z]+$", const_of(nxt)):
                    eng_files.add("in/" + const_of(nxt))
used = set()
for p in (glob.glob(os.path.join(root, "commands", "*.md")) + glob.glob(os.path.join(root, "skills", "*", "SKILL.md"))
          + [os.path.join(root, "references", "specification-capture.md"), os.path.join(root, "references", "branch-and-task-management.md")]
          + glob.glob(os.path.join(root, "templates", "factory", "*.md"))):
    used |= set(re.findall(r"(?<![A-Za-z0-9_.-])(FLOW_FACTORY_[A-Z][A-Z_]*[A-Z]|in/[a-z-]+\.[a-z]+)", open(p, encoding="utf-8").read()))
unread = {l.split("\t")[0] for l in unread_text.split("\n") if l.strip()}
doc_all = doc_files | doc_vars
print("doc files: " + " ".join(sorted(doc_files)))
print("doc variables: " + " ".join(sorted(doc_vars)))
print("marked 1f/1g: " + " ".join(sorted(marked)))
print("engine files: " + " ".join(sorted(eng_files)))
print("engine variables: " + " ".join(sorted(eng_vars)))
print("named by commands, skills and prompts: " + " ".join(sorted(used)))
print("CHECK files doc minus engine and 1f/1g: " + " ".join(sorted(doc_files - (eng_files | marked))))
print("CHECK files engine and 1f/1g minus doc: " + " ".join(sorted((eng_files | marked) - doc_files)))
print("CHECK variables doc minus engine: " + " ".join(sorted(doc_vars - eng_vars)))
print("CHECK variables engine minus doc: " + " ".join(sorted(eng_vars - doc_vars)))
print("CHECK named but not in the doc: " + " ".join(sorted(used - doc_all)))
print("CHECK in the doc, not named, not in the unread list: " + " ".join(sorted(doc_all - used - unread)))
print("CHECK in the unread list but named or not in the doc: " + " ".join(sorted(unread & used | unread - doc_all)))
PY
FM_IF_OUT=$(cat "$E2E_DIR/iface.out")
printf '%s\n' "$FM_IF_OUT" | _e2e_art
printf 'names no command reads:\n%s\n' "$FM_IFACE_UNREAD" | _e2e_art
e2e_expect_equal yes "$(printf '%s\n' "$FM_IF_OUT" | grep '^engine variables: FLOW_FACTORY_' >/dev/null && printf '%s\n' "$FM_IF_OUT" | grep '^engine files: in/' >/dev/null && echo yes || echo no)" "the ast read found variables and files"
for FM_C in "files doc minus engine and 1f/1g" "files engine and 1f/1g minus doc" "variables doc minus engine" "variables engine minus doc" \
    "named but not in the doc" "in the doc, not named, not in the unread list" "in the unread list but named or not in the doc"; do
  e2e_expect_equal "CHECK $FM_C: " "$(printf '%s\n' "$FM_IF_OUT" | grep -F "CHECK $FM_C: ")" "$FM_C"
done
fi

# ---------------------------------------------------------------- FM-ENV1
if fm_run FM-ENV1; then
_flow_test_begin "factory mode: the .env files the engine writes hold one KEY=value line each, with the names and shapes references/flow-factory.md lists, in its order (FM-ENV1)"
fe_new fm-env1-files
# Source: references/flow-factory.md "### in/job.env" (one NAME=value line
# each, LF ends, FLOW_FACTORY_JOB_KEY, FLOW_FACTORY_ISSUE,
# FLOW_FACTORY_BRANCH, FLOW_FACTORY_GOAL_ID in that order, a null value
# empty) and "### in/review-context.env" (one KEY=value line per key, the
# ten keys of its table, each with its shape); plan W5-1 FM-ENV1. The .env
# files the engine writes, read with ast: job.env (job_env_text, through
# rewrite_in and prepare) and review-context.env (the P1 probe's
# p1_review_inputs; phase 1f writes it for a real job). Phase 1f (#359
# design-step F-05, F-06; plan W1-4): p1_review_inputs also writes
# review-route.env, one KEY=value line for each of the fifteen keys of
# "### in/review-route.env" in the reference's order, each with its shape,
# for the medium route of F-05 at the fixture's head (models sonnet, one
# security run, no integration verifier, no critic, basis gate_record), and
# its cycles are 1 (F-06: the post block refuses cycle 0).
e2e_describe "bin/_flow_factory*.py read for the .env names it writes; job_env_text for a job with a goal id and one without; p1_review_inputs into a scratch io folder"
mkdir -p "$E2E_DIR/io/in"
"$(fe_python)" -I - "$E2E_ACTIVE_PLUGIN" "$E2E_DIR/io" > "$E2E_DIR/env.out" <<'PY' || _e2e_result fail "read the .env files"
import ast, glob, os, re, sys
root, io = sys.argv[1:3]
sys.path.insert(0, os.path.join(root, "bin"))
doc = open(os.path.join(root, "references", "flow-factory.md"), encoding="utf-8").read()
def section(h):
    return re.search(r"^### %s\n(.*?)(?=^#{2,3} )" % re.escape(h), doc, re.M | re.S).group(1)
job_names = re.findall(r"`(FLOW_FACTORY_[A-Z_]+)`", section("in/job.env"))
def table(text):
    out = []
    for m in re.finditer(r"^\| `([A-Z_]+)` \| ((?:[^|\\]|\\.)+) \|", text, re.M):
        cell = m.group(2).strip()
        if cell.startswith("`^"):
            out.append((m.group(1), re.compile(cell.strip("`").replace("\\|", "|"))))
        else:
            out.append((m.group(1), set(re.findall(r"`([^`]+)`", cell))))
    return out
shapes = table(section("in/review-context.env"))
route_shapes = table(section("in/review-route.env"))
names = set()
for p in sorted(glob.glob(os.path.join(root, "bin", "_flow_factory*.py"))):
    for n in ast.walk(ast.parse(open(p, encoding="utf-8").read())):
        if isinstance(n, ast.Constant) and isinstance(n.value, str) and re.match(r"^[a-z-]+\.env$", n.value):
            names.add(n.value)
print("env files written: " + " ".join(sorted(names)))
print("job.env names in the reference: " + " ".join(job_names))
LINE = re.compile(r"^([A-Z_][A-Z0-9_]*)=([^\n\r\0]*)$")
def check(label, text, want):
    bad = []
    if not text.endswith("\n"):
        bad.append("no LF at the end")
    lines = text[:-1].split("\n") if text.endswith("\n") else text.split("\n")
    got = []
    for l in lines:
        m = LINE.match(l)
        if not m:
            bad.append("not KEY=value: %r" % l)
            continue
        got.append((m.group(1), m.group(2)))
    if [k for k, _ in got] != want:
        bad.append("names %s" % " ".join(k for k, _ in got))
    print("%s: %s" % (label, "; ".join(bad) if bad else "ok"))
    return dict(got)
import _flow_factory_launch as fl
v = check("job.env, a job with a goal id", fl.job_env_text({"key": "issue-7-j1", "issue": 7, "branch": "feature/issue-7-x-2", "goal_id": "issue-7-f2"}), job_names)
print("job.env values: " + " ".join("%s=%s" % kv for kv in v.items()))
v = check("job.env, a job with no goal id", fl.job_env_text({"key": "issue-7-j1", "issue": 7, "branch": "feature/issue-7-x-2", "goal_id": None}), job_names)
print("job.env goal id when null: [%s]" % v.get("FLOW_FACTORY_GOAL_ID"))
import _flow_factory as ff
ff.p1_review_inputs(io, "a" * 40, "b" * 40)
text = open(os.path.join(io, "in", "review-context.env"), encoding="utf-8").read()
v = check("review-context.env of the P1 probe", text, [k for k, _ in shapes])
for k, s in shapes:
    ok = bool(s.match(v.get(k, ""))) if hasattr(s, "match") else v.get(k) in s
    if not ok:
        print("review-context.env %s=%s does not have its shape" % (k, v.get(k)))
print("review-context.env shapes checked: %d" % len(shapes))
print("review-context.env cycles: " + " ".join("%s=%s" % (k, v.get(k)) for k in ("REVIEW_CYCLE", "ROUTE_CYCLE", "MARKER_CYCLE", "RESOLUTION_CYCLE")))
rpath = os.path.join(io, "in", "review-route.env")
text = open(rpath, encoding="utf-8").read() if os.path.exists(rpath) else ""
v = check("review-route.env of the P1 probe", text, [k for k, _ in route_shapes])
for k, s in route_shapes:
    ok = bool(s.match(v.get(k, ""))) if hasattr(s, "match") else v.get(k) in s
    if not ok:
        print("review-route.env %s=%s does not have its shape" % (k, v.get(k)))
print("review-route.env shapes checked: %d" % len(route_shapes))
print("review-route.env values: " + " ".join("%s=%s" % kv for kv in v.items()))
PY
FM_ENV_OUT=$(cat "$E2E_DIR/env.out")
printf '%s\n' "$FM_ENV_OUT" | _e2e_art
e2e_expect_equal "env files written: job.env review-context.env review-route.env route.env
job.env names in the reference: FLOW_FACTORY_JOB_KEY FLOW_FACTORY_ISSUE FLOW_FACTORY_BRANCH FLOW_FACTORY_GOAL_ID
job.env, a job with a goal id: ok
job.env values: FLOW_FACTORY_JOB_KEY=issue-7-j1 FLOW_FACTORY_ISSUE=7 FLOW_FACTORY_BRANCH=feature/issue-7-x-2 FLOW_FACTORY_GOAL_ID=issue-7-f2
job.env, a job with no goal id: ok
job.env goal id when null: []
review-context.env of the P1 probe: ok
review-context.env shapes checked: 10
review-context.env cycles: REVIEW_CYCLE=1 ROUTE_CYCLE=1 MARKER_CYCLE=1 RESOLUTION_CYCLE=1
review-route.env of the P1 probe: ok
review-route.env shapes checked: 15
review-route.env values: ROUTE_RISK=medium ROUTE_SURFACES= ROUTE_CATEGORIES= MODEL_CODE_REVIEWER=sonnet MODEL_CONVENTION_CHECKER=sonnet MODEL_TEST_RUNNER=sonnet MODEL_ERROR_HANDLER_INSPECTOR=sonnet MODEL_SECURITY_REVIEWER=sonnet MODEL_INTEGRATION_VERIFIER=sonnet MODEL_FINDING_CRITIC=sonnet SECURITY_RUNS=1 INTEGRATION=off CRITIC=off ROUTE_HEAD=$(printf 'a%.0s' $(seq 1 40)) ROUTE_BASIS=gate_record" "$FM_ENV_OUT" "the .env files the engine writes, their names, order and shapes"
fi

# ---------------------------------------------------------------- FM-OFF1
# Off-mode identity (design-step D-31, design Invariant 1, AC1): with no worker
# variable set, every fence of the commands and skills factory mode changes
# prints, on stdout and stderr, what it prints at the base commit, with the
# same exit status, whether flow.factory.enabled is unset or true with no job
# for the issue.
#
# The base is a constant, the origin/main this branch started from, never the
# live merge-base. A later pull request that changes these fences on purpose
# re-pins FM_OFF_BASE to a commit whose output it accepts, or removes this
# scenario; it does not edit the masks to hide the change.
FM_OFF_BASE=57c9667b
FM_OFF_FILES="commands/start.md commands/pr.md commands/commit.md commands/review.md commands/address.md commands/resolve.md commands/merge.md commands/setup.md commands/goal.md commands/resume.md skills/specification-capture/SKILL.md skills/branch-and-task-management/SKILL.md skills/feedback-resolution/SKILL.md skills/merge-conflict-resolution/SKILL.md references/specification-capture.md references/branch-and-task-management.md"
# Fences that are not run, each <file> TAB <text on a line of the fence> TAB
# <reason>. Each must name exactly one fence on each side.
FM_OFF_SKIP='commands/start.md	git checkout -b "feature/issue-${ISSUE_NUM}-{kebab-desc}"	the branch description {kebab-desc} is the model'"'"'s
commands/start.md	S1_INPUT='"'"'{the path mktemp printed}'"'"'	S1_INPUT and ISSUE_NUM are written in by the model
commands/start.md	S1_INPUT='"'"'{the path the second mktemp printed}'"'"'	S1_INPUT, ISSUE_NUM and RUN_ID are written in by the model
commands/commit.md	S1_INPUT='"'"'{the path mktemp printed}'"'"'	S1_INPUT is written in by the model
commands/commit.md	S1_INPUT='"'"'{the path the second mktemp printed}'"'"'	S1_INPUT and ISSUE_NUM are written in by the model
commands/commit.md	git commit -F <the checked message file>	the message file is the model'"'"'s
commands/review.md	repos/<OWNER/NAME>/pulls/<PR_NUMBER>/files	the repository, pull request and goal path are written in by the model
commands/review.md	# Pseudocode (apply per facet	pseudocode the model applies, not a shell script
commands/review.md	gh issue create --title "{title}"	the title, body and labels are the model'"'"'s
commands/address.md	gh issue create --title "{title}"	the title, body and labels are the model'"'"'s
commands/address.md	--add-reviewer @{reviewer}	the reviewer is the model'"'"'s
commands/resolve.md	git checkout <headRefName>	the branch names are written in by the model
commands/merge.md	gh pr merge {PR_NUMBER}	the pull request, repository, strategy and branch flag are written in by the model
commands/goal.md	--arg v "<verdict>"	the verdict fields are the model'"'"'s
commands/setup.md	npm i -g @vtsls/language-server typescript	it installs language servers on the machine running the test
skills/branch-and-task-management/SKILL.md	git checkout -b "feature/issue-{N}-{desc}"	the issue number and description are the model'"'"'s'
# Fences that exist on one side only, each <file> TAB <base|head> TAB <text
# on a line of the fence> TAB <what a head fence prints on stdout with no
# worker variable, \n between lines, (nothing) for no output> TAB <reason>.
# A head fence is run on its own in both settings under each shell and must
# exit 0, print that and nothing on stderr. The two reference files are new
# since the base (W3-3 moved the factory blocks out of the skills, which hold
# 600 words at most); their expected lines are design-step D-05's off path:
# the precondition block prints nothing, each SPEC block one line. The six
# command blocks after them are new since the base too; with no worker
# variable each prints its one off line (PR_DECISIONS, which takes no mode
# call, prints its no-issue state). review.md's REVIEW_ROUTE_BLOCK (phase 1f,
# #359 design-step F-08) is new since the base and prints nothing with no
# worker variable.
FM_OFF_ONE_SIDE='references/specification-capture.md	head	# SPEC_FACTORY_MARKER_BEGIN	SPEC_CAPTURE_BLOCK: not_factory_mode	new reference file: the factory block of Step 1
references/specification-capture.md	head	# SPEC_FACTORY_DRAFT_BEGIN	SPEC_CAPTURE_BLOCK: not_factory_mode	new reference file: the factory block of Step 3
references/specification-capture.md	head	# SPEC_FACTORY_REWRITE_BEGIN	SPEC_CAPTURE_BLOCK: not_factory_mode	new reference file: the factory block of Step 4
references/branch-and-task-management.md	head	# BTM_FACTORY_PRECONDITIONS_BEGIN	(nothing)	new reference file: the factory block of the Pre-Conditions
commands/pr.md	head	# PR_DECISIONS_BEGIN	### Decisions taken on a recommendation\nSTATE=unavailable\nREASON=ISSUE_NUM is not set	new block: the step 8 list of the questions answered on a recommendation; run alone it has no ISSUE_NUM
commands/pr.md	head	# PR_FACTORY_OUT_BEGIN	PR_FACTORY_OUT: not_factory_mode	new block: step 9 in factory mode writes out/pr.md; with no worker variable it prints its one off line
commands/address.md	head	# ADDRESS_FACTORY_REPLIES_BLOCK_BEGIN	ADDRESS_FACTORY_REPLIES_BLOCK: not_factory_mode	new block: step 8 in factory mode writes out/replies/<id>.md and a line of out/replies.jsonl; with no worker variable it prints its one off line
commands/address.md	head	# ADDRESS_FACTORY_RESOLUTION_BLOCK_BEGIN	ADDRESS_FACTORY_RESOLUTION_BLOCK: not_factory_mode	new block: step 9 in factory mode writes out/resolution.md; with no worker variable it prints its one off line
commands/resolve.md	head	# RESOLVE_FACTORY_ANSWER_BEGIN	RESOLVE_FACTORY_ANSWER: not_factory_mode	new block: the conflict-answers lookup; with no worker variable it prints its one off line
commands/resolve.md	head	# RESOLVE_FACTORY_ASK_BEGIN	RESOLVE_FACTORY_ASK: not_factory_mode	new block: stores a conflict question with the job issue; with no worker variable it prints its one off line
commands/review.md	head	# REVIEW_ROUTE_BLOCK_BEGIN	(nothing)	new block: the factory route reader; with no worker variable it prints nothing'
# The masks applied to both sides before they are compared, besides the
# scratch root and the two plugin roots (both <plugin>), each with its
# reason; the regular expressions are in fm_off_norm.
#   <time>      a UTC time as date -u writes it in RUN_ID and in records
#               (%Y-%m-%dT%H%M%SZ, %Y-%m-%dT%H:%M:%SZ, %Y-%m-%dT%H-%M-%SZ)
#   <qid>       a question id: q-<UTC time>-<6 hex>
#   <tmp>       a mktemp name below the scenario's TMPDIR: tmp.<random>,
#               or a template's X run filled in
FM_OFF_DATE="2026-11-16T00:00:00Z"

# fm_off_extract <base root> <head root> <file> <out dir> — the fences of
# <file> on each side, under <out dir>/base and <out dir>/head, and the plan
# <out dir>/plan: one line per fence pair, run <TAB> key <TAB> base path
# <TAB> head path <TAB> args (1 when the text names $ARGUMENTS or $N); skip
# <TAB> key <TAB> reason; or error <TAB> text.
fm_off_extract() {
  "$(fe_python)" -I - "$@" "$FM_OFF_SKIP" "$FM_OFF_ONE_SIDE" <<'PY'
import os, re, sys
broot, hroot, rel, out, skip, one = sys.argv[1:7]
def fences(root):
    path = os.path.join(root, rel)
    if not os.path.exists(path):
        return []
    lines = open(path, encoding="utf-8").read().split("\n")
    res, i, count = [], 0, {}
    while i < len(lines):
        m = re.match(r"^([ \t]*)```(!|bash)[ \t]*$", lines[i])
        if not m:
            i += 1
            continue
        ind, kind, body = m.group(1), m.group(2), []
        i += 1
        while i < len(lines) and not re.match(r"^[ \t]*```[ \t]*$", lines[i]):
            body.append(lines[i][len(ind):] if lines[i].startswith(ind) else lines[i])
            i += 1
        i += 1
        # The read-only marker (design-step D-25) is a comment line this
        # branch adds as the first line of some ! fences. It is left out of
        # the head side's text, so the fence's other lines keep the line
        # numbers zsh prints in its errors; any other change still shows.
        dropped = root == hroot and kind == "!" and body[:1] == [READ_ONLY]
        if dropped:
            body = body[1:]
        text = "\n".join(body) + "\n"
        mk = re.search(r"^[ \t]*# ([A-Z0-9_]+)_BEGIN[ \t]*$", text, re.M)
        if mk:
            key = "%s:%s" % (kind, mk.group(1))
        else:
            count[kind] = count.get(kind, 0) + 1
            key = "%s#%d" % (kind, count[kind])
        res.append((key, text))
        if dropped:
            markers.append(key)
    return res
READ_ONLY = "# factory-mode: read-only"
markers = []
errors, plan = [], []
sides = {"base": fences(broot), "head": fences(hroot)}
for side, fs in sides.items():
    keys = [k for k, _ in fs]
    for k in sorted(set(keys)):
        if keys.count(k) > 1:
            errors.append("%s: the %s side has two fences keyed %s" % (rel, side, k))
    os.makedirs(os.path.join(out, side), exist_ok=True)
    for n, (k, t) in enumerate(fs, 1):
        with open(os.path.join(out, side, str(n)), "w", encoding="utf-8") as w:
            w.write(t)
skips = [l.split("\t") for l in skip.split("\n") if l.strip()]
ones = [l.split("\t") for l in one.split("\n") if l.strip()]
def find(side, text):
    return [k for k, t in sides[side] if text in t]
skipped = {}
for f, text, reason in skips:
    if f != rel:
        continue
    for side in ("base", "head"):
        hit = find(side, text)
        if len(hit) != 1:
            errors.append("%s: the skip list's '%s' names %d fences on the %s side" % (rel, text, len(hit), side))
        else:
            skipped.setdefault(hit[0], reason)
alone = {}
for f, side, text, want, reason in ones:
    if f != rel:
        continue
    hit = find(side, text)
    if len(hit) != 1:
        errors.append("%s: the one-side list's '%s' names %d fences on the %s side" % (rel, text, len(hit), side))
    else:
        alone[(side, hit[0])] = (want, reason)
bpos = {k: n for n, (k, _) in enumerate(sides["base"], 1)}
hpos = {k: n for n, (k, _) in enumerate(sides["head"], 1)}
for side, other in (("base", hpos), ("head", bpos)):
    for k, _ in sides[side]:
        if k not in other and (side, k) not in alone:
            errors.append("%s: fence %s is on the %s side only and not in the one-side list" % (rel, k, side))
for (side, k), (want, reason) in sorted(alone.items()):
    if side == "head":
        n = [i for i, (kk, _) in enumerate(sides["head"], 1) if kk == k][0]
        plan.append("alone\t%s\t%s: %s\t%s\t%s" % (k, side, reason, os.path.join(out, "head", str(n)), want))
    else:
        plan.append("alone\t%s\t%s: %s" % (k, side, reason))
for k, t in sides["head"]:
    if k not in bpos:
        continue
    if k in skipped:
        plan.append("skip\t%s\t%s" % (k, skipped[k]))
        continue
    args = int(bool(re.search(r"\$ARGUMENTS|\$[0-9]", t + sides["base"][bpos[k] - 1][1])))
    plan.append("run\t%s\t%s\t%s\t%d" % (k, os.path.join(out, "base", str(bpos[k])), os.path.join(out, "head", str(hpos[k])), args))
for k in markers:
    plan.append("marker\t%s\tthe read-only marker line left out of the head side" % k)
with open(os.path.join(out, "plan"), "w", encoding="utf-8") as w:
    for e in errors:
        w.write("error\t%s\n" % e)
    for p in plan:
        w.write(p + "\n")
PY
}

# fm_off_norm <raw file> <plugin root> — the raw records with the scratch
# root, the plugin root and the volatile values above masked, on stdout.
fm_off_norm() {
  "$(fe_python)" -I - "$1" "$2" "$E2E_ROOT" "$(cd "$E2E_ROOT" && pwd -P)" "$E2E_DIR/tmp" <<'PY'
import re, sys
raw, plugin, root, real, tmp = sys.argv[1:6]
t = open(raw, encoding="utf-8", errors="surrogateescape").read()
for p, tok in sorted(((tmp, "<tmp>"), (plugin, "<plugin>"), ("/private" + root, "<scratch>"), (root, "<scratch>"), (real, "<scratch>")),
                     key=lambda x: -len(x[0])):
    t = t.replace(p, tok)
t = re.sub(r"q-\d{8}T\d{6}Z-[0-9a-f]{6}", "<qid>", t)
t = re.sub(r"\d{4}-\d\d-\d\dT\d\d(:?\d\d:?\d\d|-\d\d-\d\d)(\.\d+)?Z", "<time>", t)
t = re.sub(r"<tmp>/[^\s'\"/:]*", "<tmp>/<name>", t)
sys.stdout.write(t)
PY
}

# fm_off_seed <setting> — move the last repository, HOME, origin and TMPDIR
# aside (one folder per seeding, so nothing is deleted while the scenario
# runs) and make them again at the same paths: the repository on main with
# one commit at FM_OFF_DATE, a local bare origin, on branch
# feature/issue-7-off-mode. Setting u: flow.factory.enabled unset; t: true,
# with a probe record and no job, so status lists no job for any issue.
fm_off_seed() {
  local d art="$E2E_ARTIFACT"
  FM_OFF_N=$((FM_OFF_N + 1))
  mkdir -p "$E2E_DIR/old/$FM_OFF_N"
  for d in repo home origin.git tmp; do
    [ -e "$E2E_DIR/$d" ] && mv "$E2E_DIR/$d" "$E2E_DIR/old/$FM_OFF_N/$d"
  done
  mkdir -p "$E2E_HOME" "$E2E_DIR/tmp"
  fe_user_site
  : > "$E2E_GH/unhandled.log"
  : > "$E2E_DIR/claude-calls.log"
  E2E_REPO="$E2E_DIR/repo"
  mkdir -p "$E2E_REPO"
  (
    _e2e_git_env
    export GIT_AUTHOR_DATE="$FM_OFF_DATE" GIT_COMMITTER_DATE="$FM_OFF_DATE"
    cd "$E2E_REPO" || exit 1
    git init -q --initial-branch=main && git config user.email e2e@example.invalid && git config user.name e2e \
      && git config commit.gpgsign false && printf 'e2e\n' > README.md && git add README.md && git commit -q -m init
  ) || _e2e_result fail "seeded the scratch repository"
  # The seeding writes the same lines on every call: they go to no artifact.
  E2E_ARTIFACT=/dev/null
  fe_origin_local main
  _fe_in_scratch git checkout -q -b feature/issue-7-off-mode || _e2e_result fail "made the feature branch"
  if [ "$1" = t ]; then
    E2E_ACTIVE_PLUGIN="$E2E_PLUGIN_DIR"
    fe_record
    fe_enable
  fi
  E2E_ARTIFACT="$art"
}

# fm_off_side <side> <root> <plan> <argument> <raw out> — run each fence of
# the plan in order from one side's tree, under each shell, with stdin
# /dev/null, TMPDIR the scenario's tmp folder and fixed git dates; append
# each run's exit status, stdout and stderr to <raw out>, then the gh calls
# no fixture answered, the claude calls and the repository's status.
fm_off_side() {
  local side="$1" root="$2" plan="$3" arg="$4" raw="$5" kind key bp hp args src sh art="$E2E_ARTIFACT"
  E2E_ACTIVE_PLUGIN="$root"
  : > "$raw"
  while IFS='	' read -r kind key bp hp args; do
    [ "$kind" = run ] || continue
    src="$bp"; [ "$side" = head ] && src="$hp"
    ARG="$arg" "$(fe_python)" -I -c '
import os, re, sys
text = open(sys.argv[1], encoding="utf-8").read()
raw = os.environ["ARG"]
args = raw.split()
def nth(m):
    n = int(m.group(1))
    return args[n] if n < len(args) else m.group(0)
text = re.sub(r"\$ARGUMENTS\[(\d+)\]", nth, text)
text = text.replace("$ARGUMENTS", raw)
text = re.sub(r"\$(\d+)", nth, text)
sys.stdout.write(text)
' "$src" > "$E2E_DIR/off-fence.sh" < /dev/null
    for sh in $E2E_FENCE_SHELLS; do
      E2E_ARTIFACT=/dev/null
      _e2e_exec env TMPDIR="$E2E_DIR/tmp" GIT_AUTHOR_DATE="$FM_OFF_DATE" GIT_COMMITTER_DATE="$FM_OFF_DATE" \
        "$sh" "$E2E_DIR/off-fence.sh" < /dev/null
      E2E_ARTIFACT="$art"
      printf '=== %s under %s\n--- exit %s\n--- stdout\n%s\n--- stderr\n%s\n' "$key" "$sh" "$E2E_RC" "$E2E_OUT" "$E2E_ERR" >> "$raw"
    done
  done < "$plan"
  {
    printf '=== gh calls no fixture answered\n'; cat "$E2E_GH/unhandled.log"
    printf '=== claude calls\n'; cat "$E2E_DIR/claude-calls.log"
    printf '=== repository status\n'; _fe_in_scratch git status --porcelain=v1 --untracked-files=all
  } >> "$raw"
}

if fm_run FM-OFF1; then
_flow_test_begin "factory mode: with no worker variable every fence of the changed commands and skills prints what it printed at the base commit (FM-OFF1, D-31, AC1)"
_fe_cleanup
e2e_new fm-off1-identity
# Source: design-step D-31 and design Invariant 1 (off mode is unchanged:
# byte-for-byte the base commit's stdout, stderr and exit status, each side
# with its own plugin tree; the base commit's own output with its own
# scripts is the definition of "as before"). e2e_new, not fe_new: the
# fences run against e2e.sh's gh stub, which answers from fixtures and logs
# every other call.
e2e_describe "base $FM_OFF_BASE (git archive of plugins/flow, without tests/ and evals/) against this tree; files: $FM_OFF_FILES; each file's fences in file order under: $E2E_FENCE_SHELLS; arguments 7 and 12 (12 only for a file whose fences name the arguments); flow.factory.enabled unset (u) and true with a probe record and no job (t); stdin /dev/null; no worker variable"
FM_OFF_N=0
FM_OB="$E2E_DIR/base"
mkdir -p "$FM_OB"
if ! (cd "$REPO_ROOT" && command git archive "$FM_OFF_BASE" plugins/flow ':(exclude)plugins/flow/tests' ':(exclude)plugins/flow/evals') | tar -x -C "$FM_OB"; then
  _e2e_result fail "unpacked $FM_OFF_BASE:plugins/flow (the base commit must be in this clone's history)"
fi
FM_OBR="$FM_OB/plugins/flow"
e2e_expect_equal yes "$([ -x "$FM_OBR/bin/cascade-resolve.sh" ] && echo yes || echo no)" "the base tree has an executable bin/cascade-resolve.sh"
printf 'skipped fences:\n%s\none side only:\n%s\n' "$FM_OFF_SKIP" "${FM_OFF_ONE_SIDE:-(none)}" | _e2e_art
# The gh answers of the pull request paths (review, address, resolve, merge
# with the argument 12) and of the issue paths (7); every other call is
# logged and compared.
e2e_gh_fixture user '{"login":"e2e-user"}'
e2e_gh_fixture auth 'Logged in to github.com account e2e-user'
e2e_gh_fixture repo '{"nameWithOwner":"flow-e2e/scratch","name":"scratch","owner":{"login":"flow-e2e"},"defaultBranchRef":{"name":"main"},"url":"https://github.com/flow-e2e/scratch","isPrivate":false}'
e2e_gh_fixture issue-7 '{"number":7,"title":"Off mode","body":"Text.","state":"OPEN","labels":[],"assignees":[],"author":{"login":"e2e-user"}}'
e2e_gh_fixture issue-12 '{"number":12,"title":"Off mode","body":"Text.","state":"OPEN","labels":[],"assignees":[],"author":{"login":"e2e-user"}}'
e2e_gh_fixture pr-12 '{"number":12,"baseRefName":"main","statusCheckRollup":[]}'
e2e_gh_fixture pr-head-12 '{"headRefName":"feature/issue-7-off-mode","headRefOid":"0000000000000000000000000000000000000000"}'
e2e_gh_fixture pr-reviews-12 '{"reviews":[]}'
# The linked-issue lookup (bin/flow-pr-linked-issue.sh --pr): no linked
# issue. With the factory enabled, address.md's guard makes this call where
# the base made none; answered alike on both sides, it adds no line to the
# unanswered calls, and with no linked issue the guard asks status nothing.
e2e_gh_fixture pr-closing-7 '{"closingIssuesReferences":[]}'
e2e_gh_fixture pr-closing-12 '{"closingIssuesReferences":[]}'
e2e_gh_fixture reviews-12 '[]'
e2e_gh_fixture comments-12 '[]'
e2e_gh_fixture pull-comments-12 '[]'
FM_OFF_ALL=0
for FM_F_REL in $FM_OFF_FILES; do
  FM_FX="$E2E_DIR/fx/$(printf '%s' "$FM_F_REL" | tr '/' '%')"
  mkdir -p "$FM_FX"
  fm_off_extract "$FM_OBR" "$E2E_PLUGIN_DIR" "$FM_F_REL" "$FM_FX" || _e2e_result fail "$FM_F_REL: read the fences"
  while IFS='	' read -r FM_K FM_A FM_B; do
    [ "$FM_K" = error ] && _e2e_result fail "$FM_A"
  done < "$FM_FX/plan"
  { printf '%s:\n' "$FM_F_REL"; grep -v '^error' "$FM_FX/plan" | cut -f1,2,3 | sed -e "s|$FM_FX/||g" -e 's/^/  /'; } | _e2e_art
  FM_ARGSETS=7
  awk -F'\t' '$1 == "run" && $5 == 1 { f = 1 } END { exit !f }' "$FM_FX/plan" && FM_ARGSETS="7 12"
  for FM_ARG in $FM_ARGSETS; do
    for FM_SET in u t; do
      FM_TAG="$(printf '%s' "$FM_F_REL" | tr '/' '%') arg=$FM_ARG set=$FM_SET"
      # The seeding is shown repeatable once per file and setting: the base
      # side runs twice with the argument 7.
      FM_SIDES="base1 head"; [ "$FM_ARG" = 7 ] && FM_SIDES="base1 base2 head"
      for FM_SIDE in $FM_SIDES; do
        fm_off_seed "$FM_SET"
        FM_ROOT="$FM_OBR"; [ "$FM_SIDE" = head ] && FM_ROOT="$E2E_PLUGIN_DIR"
        fm_off_side "${FM_SIDE%[12]}" "$FM_ROOT" "$FM_FX/plan" "$FM_ARG" "$FM_FX/raw-$FM_ARG-$FM_SET-$FM_SIDE"
        fm_off_norm "$FM_FX/raw-$FM_ARG-$FM_SET-$FM_SIDE" "$FM_ROOT" > "$FM_FX/norm-$FM_ARG-$FM_SET-$FM_SIDE"
      done
      FM_OFF_ALL=$((FM_OFF_ALL + 1))
      FM_RUNS=$(grep -c '^=== .* under ' "$FM_FX/norm-$FM_ARG-$FM_SET-base1")
      # The seeding is repeatable: two base runs give the same text.
      if [ "$FM_ARG" != 7 ]; then :
      elif cmp -s "$FM_FX/norm-$FM_ARG-$FM_SET-base1" "$FM_FX/norm-$FM_ARG-$FM_SET-base2"; then
        _e2e_result pass "$FM_TAG: two base runs print the same ($FM_RUNS fence runs)"
      else
        diff "$FM_FX/norm-$FM_ARG-$FM_SET-base1" "$FM_FX/norm-$FM_ARG-$FM_SET-base2" | head -n 40 | _e2e_art
        _e2e_result fail "$FM_TAG: two base runs print the same"
      fi
      if cmp -s "$FM_FX/norm-$FM_ARG-$FM_SET-base1" "$FM_FX/norm-$FM_ARG-$FM_SET-head"; then
        _e2e_result pass "$FM_TAG: this tree prints what $FM_OFF_BASE prints ($FM_RUNS fence runs, sha256 $(_e2e_sha256 "$FM_FX/norm-$FM_ARG-$FM_SET-head" | cut -c1-16))"
      else
        diff "$FM_FX/norm-$FM_ARG-$FM_SET-base1" "$FM_FX/norm-$FM_ARG-$FM_SET-head" | head -n 60 | _e2e_art
        _e2e_result fail "$FM_TAG: this tree prints what $FM_OFF_BASE prints"
      fi
    done
  done
  # Each head-only fence on its own: exit 0, the listed stdout, no stderr.
  while IFS='	' read -r FM_K FM_A FM_B FM_HP FM_WANT; do
    [ "$FM_K" = alone ] && [ -n "${FM_HP:-}" ] || continue
    [ "$FM_WANT" = "(nothing)" ] && FM_WANT=""
    FM_WANT=$(printf '%b' "$FM_WANT")
    for FM_SET in u t; do
      fm_off_seed "$FM_SET"
      E2E_ACTIVE_PLUGIN="$E2E_PLUGIN_DIR"
      for FM_SH in $E2E_FENCE_SHELLS; do
        _e2e_exec env TMPDIR="$E2E_DIR/tmp" "$FM_SH" "$FM_HP" < /dev/null
        e2e_expect_equal "0|$FM_WANT|" "$E2E_RC|$E2E_OUT|$E2E_ERR" "$FM_F_REL $FM_A set=$FM_SET under $FM_SH (head only, $FM_B): exit status|stdout|stderr"
      done
      e2e_expect_equal "" "$(_fe_in_scratch git status --porcelain=v1 --untracked-files=all)" "$FM_F_REL $FM_A set=$FM_SET: the repository's status after it"
      FM_OFF_ALL=$((FM_OFF_ALL + 1))
    done
  done < "$FM_FX/plan"
done
e2e_expect_equal yes "$([ "$FM_OFF_ALL" -ge 28 ] && echo yes || echo no)" "comparisons made ($FM_OFF_ALL)"
# The marker is left out only where D-25 puts it: as many fences as FM-RO1's
# list names, each of them.
e2e_expect_equal "$(printf '%s\n' "$FM_RO_LIST" | while IFS='	' read -r FM_A FM_B; do printf '%s !:%s\n' "$FM_A" "$FM_B"; done | LC_ALL=C sort)" \
  "$(for FM_F_REL in $FM_OFF_FILES; do awk -F'\t' -v f="$FM_F_REL" '$1 == "marker" { print f " " $2 }' "$E2E_DIR/fx/$(printf '%s' "$FM_F_REL" | tr '/' '%')/plan"; done | LC_ALL=C sort)" \
  "the fences whose read-only marker line was left out of the head side: D-25's list"
fi

# An id that names no scenario is reported in a scenario of its own, so the
# failure has an artifact to go to even when no scenario ran.
_fm_unknown=""
for _fm_id in ${FM_ONLY:-}; do
  case "$_fm_ran" in *" $_fm_id "*) ;; *) _fm_unknown="$_fm_unknown $_fm_id" ;; esac
done
if [ -n "$_fm_unknown" ]; then
  _flow_test_begin "FM_ONLY names only scenarios of this file"
  e2e_new fm-only-unknown-id
  e2e_describe "FM_ONLY='${FM_ONLY}' names ids that are not scenarios of this file:$_fm_unknown"
  for _fm_id in $_fm_unknown; do
    _e2e_result fail "FM_ONLY names $_fm_id, which is not a scenario of this file"
  done
fi
