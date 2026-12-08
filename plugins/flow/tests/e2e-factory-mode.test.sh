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
# Every other fence whose text runs flow-worker-mode.sh (the factory-mode
# fences of the commands, the skills and the skills' reference files), one
# file each under $E2E_DIR/wm, named <path with / as %>#<n>: the n-th such
# fence of the file. The reference files' blocks must be exactly
# FM_HALT4_REFS (W3-3 moved them out of the skills); the W4 fences' markers
# are added to FM_HALT_SITES or found here.
FM_HALT4_REFS="references/branch-and-task-management.md:BTM_FACTORY_PRECONDITIONS references/specification-capture.md:SPEC_FACTORY_DRAFT references/specification-capture.md:SPEC_FACTORY_MARKER references/specification-capture.md:SPEC_FACTORY_REWRITE"
FM_WM="$E2E_DIR/wm"
mkdir -p "$FM_WM"
"$(fe_python)" -I - "$E2E_ACTIVE_PLUGIN" "$FM_WM" <<'PY' || _e2e_result fail "read the fences that run flow-worker-mode.sh"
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
FM_NWM=$(find "$FM_WM" -type f | wc -l | tr -d ' ')
printf 'other fences that run flow-worker-mode.sh: %s\n' "$FM_NWM" | _e2e_art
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
# call, prints its no-issue state).
FM_OFF_ONE_SIDE='references/specification-capture.md	head	# SPEC_FACTORY_MARKER_BEGIN	SPEC_CAPTURE_BLOCK: not_factory_mode	new reference file: the factory block of Step 1
references/specification-capture.md	head	# SPEC_FACTORY_DRAFT_BEGIN	SPEC_CAPTURE_BLOCK: not_factory_mode	new reference file: the factory block of Step 3
references/specification-capture.md	head	# SPEC_FACTORY_REWRITE_BEGIN	SPEC_CAPTURE_BLOCK: not_factory_mode	new reference file: the factory block of Step 4
references/branch-and-task-management.md	head	# BTM_FACTORY_PRECONDITIONS_BEGIN	(nothing)	new reference file: the factory block of the Pre-Conditions
commands/pr.md	head	# PR_DECISIONS_BEGIN	### Decisions taken on a recommendation\nSTATE=unavailable\nREASON=ISSUE_NUM is not set	new block: the step 8 list of the questions answered on a recommendation; run alone it has no ISSUE_NUM
commands/pr.md	head	# PR_FACTORY_OUT_BEGIN	PR_FACTORY_OUT: not_factory_mode	new block: step 9 in factory mode writes out/pr.md; with no worker variable it prints its one off line
commands/address.md	head	# ADDRESS_FACTORY_REPLIES_BLOCK_BEGIN	ADDRESS_FACTORY_REPLIES_BLOCK: not_factory_mode	new block: step 8 in factory mode writes out/replies/<id>.md and a line of out/replies.jsonl; with no worker variable it prints its one off line
commands/address.md	head	# ADDRESS_FACTORY_RESOLUTION_BLOCK_BEGIN	ADDRESS_FACTORY_RESOLUTION_BLOCK: not_factory_mode	new block: step 9 in factory mode writes out/resolution.md; with no worker variable it prints its one off line
commands/resolve.md	head	# RESOLVE_FACTORY_ANSWER_BEGIN	RESOLVE_FACTORY_ANSWER: not_factory_mode	new block: the conflict-answers lookup; with no worker variable it prints its one off line
commands/resolve.md	head	# RESOLVE_FACTORY_ASK_BEGIN	RESOLVE_FACTORY_ASK: not_factory_mode	new block: stores a conflict question with the job issue; with no worker variable it prints its one off line'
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
        text = "\n".join(body) + "\n"
        mk = re.search(r"^[ \t]*# ([A-Z0-9_]+)_BEGIN[ \t]*$", text, re.M)
        if mk:
            key = "%s:%s" % (kind, mk.group(1))
        else:
            count[kind] = count.get(kind, 0) + 1
            key = "%s#%d" % (kind, count[kind])
        res.append((key, text))
    return res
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
