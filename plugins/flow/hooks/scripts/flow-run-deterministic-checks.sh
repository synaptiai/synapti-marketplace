#!/usr/bin/env bash
# [flow] Run a FlowGoal's deterministic verification commands and emit a
# structured report. Used by both flow-goal-stop.sh (warn/block modes) and
# flow-goal-evaluator.sh (evaluator-loop mode); the report tells the caller
# which ACs are pending evidence, which passed, and which failed.
#
# Usage:
#   flow-run-deterministic-checks.sh <goal-yaml-path>
#
# Stdout: JSON document with shape:
#   {
#     "goal_id": "issue-42",
#     "trusted": true,                          # goal matches the per-user trust ledger
#     "checked": [{"id": "AC1", "exit_code": 0, "must_pass": true}, ...],
#     "passing":         ["AC1", "AC3"],
#     "failing":         ["AC2"],
#     "incomplete_acs":  ["AC4", "AC5"],       # no verification_command, OR not executed
#     "not_executed":    ["AC5"],              # subset of incomplete_acs: has a command
#                                              # that was skipped (untrusted + exec off)
#     "path_violations": ["src/billing/x.ts"], # files outside allowed_paths
#     "no_command":      ["AC4"]               # subset of incomplete_acs: no
#                                              # verification_command at all
#   }
#
# Exits:
#   0 — report generated (caller decides what to do with it)
#   1 — input error (missing file, malformed YAML)
#   2 — infrastructure error (python3/PyYAML missing)
#
# Environment: Flow's own python3 here runs with the cleaned PYTHONPATH and
# PYTHONSAFEPATH=1 set below. The verification commands are the user's, and
# run with the PYTHONPATH and PYTHONSAFEPATH the user had, each unset when it
# was unset (user_env() in the Python below; #345).
#
# Why this is a separate script: the report shape is reused by warn-mode
# (which formats it into a stderr warning) and by evaluator-loop mode
# (which feeds it to the judge subprocess). Keeping the deterministic
# work here makes the Stop hook scripts smaller and individually testable.

set -uo pipefail
# An exported CDPATH makes cd print the directory it found, which turns a
# captured `cd X && pwd` into two lines.
unset CDPATH
# Paths handed to python3 are converted for a native Windows python3 (#246).
. "$(cd "$(dirname "${BASH_SOURCE[0]}")/../../bin" && pwd)/lib/py-path.sh" 2>/dev/null || py_path() { printf '%s' "$1"; }
# Keep the repository out of PYTHONPATH before python3 starts: the interpreter
# imports sitecustomize from each element at startup. An isolated python3 (-I:
# it reads neither PYTHONPATH nor the working directory) keeps only elements
# that are directories outside the repository and not at or above the working
# directory, comparing directories by identity, not by how the path is spelled;
# tests/syspath-guard.test.sh has the reasons. FLOW_USER_PYTHONPATH keeps the
# original for commands run for the user.
[ -n "${FLOW_USER_PYTHONPATH+x}" ] || export FLOW_USER_PYTHONPATH="${PYTHONPATH-}" FLOW_USER_PYTHONPATH_SET="${PYTHONPATH+1}" FLOW_USER_PYTHONSAFEPATH="${PYTHONSAFEPATH-}" FLOW_USER_PYTHONSAFEPATH_SET="${PYTHONSAFEPATH+1}"
_flow_pp=""; if [ -n "${PYTHONPATH-}" ]; then _flow_pp=$(python3 -I -c 'exec("import os, sys\ndef ids(p):\n    out = set()\n    while True:\n        try:\n            st = os.stat(p)\n        except OSError:\n            return out\n        out.add((st.st_dev, st.st_ino))\n        q = os.path.dirname(p)\n        if q == p:\n            return out\n        p = q\ntry:\n    cwd = os.getcwd()\nexcept OSError:\n    sys.exit(0)\ntop = d = cwd\nwhile True:\n    if os.path.lexists(os.path.join(d, \".git\")):\n        top = d\n        break\n    q = os.path.dirname(d)\n    if q == d:\n        break\n    d = q\nst = os.stat(top)\ntop_id = (st.st_dev, st.st_ino)\nup = ids(cwd)\nkeep = []\nfor e in os.environ.get(\"PYTHONPATH\", \"\").split(\":\"):\n    if not e.startswith(\"/\"):\n        continue\n    r = os.path.realpath(e)\n    if \":\" in r or chr(10) in r or not os.path.isdir(r):\n        continue\n    try:\n        st = os.stat(r)\n    except OSError:\n        continue\n    if (st.st_dev, st.st_ino) in up or top_id in ids(r):\n        continue\n    keep.append(r)\nsys.stdout.buffer.write(os.fsencode(\":\".join(keep)))")' 2>/dev/null) || _flow_pp=""; fi
if [ -n "$_flow_pp" ]; then export PYTHONPATH="$_flow_pp"; else unset PYTHONPATH; fi
export PYTHONSAFEPATH=1

# Graceful degradation — matches the pattern across other flow hooks.
if ! command -v python3 >/dev/null 2>&1; then
  echo '{"error": "python3 unavailable"}' >&2
  echo '{}'
  exit 0
fi
if ! python3 -c "import os, sys; sys.path[:] = [p for p in sys.path if p and os.path.isabs(p) and not (os.path.isdir(p) and os.access(os.curdir, os.X_OK) and os.path.samefile(p, os.curdir))]; import yaml" >/dev/null 2>&1; then
  echo '{"error": "PyYAML unavailable"}' >&2
  echo '{}'
  exit 0
fi

GOAL_YAML="${1:-}"
[ -z "$GOAL_YAML" ] && { echo "flow-run-deterministic-checks.sh: <goal-yaml-path> argument required" >&2; exit 1; }
[ -f "$GOAL_YAML" ] || { echo "flow-run-deterministic-checks.sh: goal yaml '$GOAL_YAML' does not exist" >&2; exit 1; }

# Resolve the two gates for executing verification_command strings. A goal
# YAML's verification_command runs under `bash -c`; if a hostile repo ships a
# goal with lifecycle.status: active, the Stop hook would otherwise execute
# attacker-supplied commands on first turn after `gh pr checkout`.
#
#   1. flow.goals.executeVerificationCommands (default false) — global opt-in.
#   2. The per-user trust ledger (bin/flow-goal-trust.sh check) — the goal
#      was created through flow in this user's environment and its AC ids +
#      commands still hash to the recorded value. A hostile checkout cannot
#      write to the per-user state directory (cascade-resolve.sh
#      --state-dir), so a goal that arrived with the repo is never trusted
#      until the user records it.
#
# Commands run when EITHER gate opens. Otherwise ACs with a command are
# reported in `incomplete_acs` AND `not_executed` with reason
# `not_executed (goal not trusted; flow.goals.executeVerificationCommands is false)`.
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PLUGIN_ROOT="${CLAUDE_PLUGIN_ROOT:-${SCRIPT_DIR}/../..}"
# The plugin's bin, for the python3 block below (_flow_cli.open_regular).
export FLOW_PY_BIN="$PLUGIN_ROOT/bin"
EXEC_VERIFY=$("${PLUGIN_ROOT}/bin/cascade-resolve.sh" --default "false" '.flow.goals.executeVerificationCommands' 2>/dev/null)
[ -z "$EXEC_VERIFY" ] && EXEC_VERIFY="false"
export FLOW_EXEC_VERIFY="$EXEC_VERIFY"

GOAL_TRUSTED="false"
if [ -x "${PLUGIN_ROOT}/bin/flow-goal-trust.sh" ] && \
   "${PLUGIN_ROOT}/bin/flow-goal-trust.sh" check --goal-file "$GOAL_YAML" >/dev/null 2>&1; then
  GOAL_TRUSTED="true"
fi
export FLOW_GOAL_TRUSTED="$GOAL_TRUSTED"
# FLOW_CHECKS_NO_EXEC=1 closes both gates whatever the ledger or the setting
# says: flow-goal-stop.sh and flow-goal-evaluator.sh set it in a factory
# worker (any of FLOW_FACTORY_JOB, FLOW_FACTORY_DIRECTIVE or FLOW_FACTORY_IO
# set), where the worker can write both the goal file
# and the ledger in its FLOW_STATE_DIR, and a hook runs outside the worker's
# sandbox (plan 1c B8 step 8). It only closes the gates.
if [ "${FLOW_CHECKS_NO_EXEC:-}" = 1 ]; then
  export FLOW_EXEC_VERIFY=false FLOW_GOAL_TRUSTED=false FLOW_CHECKS_NO_EXEC_REASON=1
fi

python3 - "$GOAL_YAML" <<'PYTHON'
# Keep the working directory (the repository) off sys.path before any other
# import; tests/syspath-guard.test.sh has the reasons.
import os, sys
try:
    _flow_cwd = os.path.realpath(os.getcwd())
except OSError:
    _flow_cwd = None
sys.path[:] = [p for p in sys.path if p and os.path.isabs(p) and os.path.realpath(p) != _flow_cwd]
import json
import os
import signal
import subprocess
import sys
import time

sys.path.insert(0, os.environ["FLOW_PY_BIN"])
import yaml
from _flow_cli import open_regular

goal_path = sys.argv[1]

try:
    # Never waits on, or reads, anything but a regular file.
    with open_regular(goal_path) as f:
        goal = yaml.safe_load(f)
except OSError as e:
    print(f"flow-run-deterministic-checks.sh: cannot read the goal: {e.strerror or e}", file=sys.stderr)
    print(json.dumps({"error": f"cannot read: {e.strerror or e}"}))
    sys.exit(1)
except yaml.YAMLError as e:
    print(f"flow-run-deterministic-checks.sh: goal YAML parse error: {e}", file=sys.stderr)
    print(json.dumps({"error": f"yaml: {e}"}))
    sys.exit(1)

if not isinstance(goal, dict):
    print("flow-run-deterministic-checks.sh: goal YAML is not a mapping", file=sys.stderr)
    print(json.dumps({"error": "not a mapping"}))
    sys.exit(1)

metadata = goal.get("metadata") or {}
goal_id = metadata.get("id", "<unknown>")
acs = (goal.get("objective") or {}).get("acceptance_criteria", []) or []

exec_verify = os.environ.get("FLOW_EXEC_VERIFY", "false").lower() == "true"
trusted = os.environ.get("FLOW_GOAL_TRUSTED", "false").lower() == "true"
no_exec = os.environ.get("FLOW_CHECKS_NO_EXEC_REASON") == "1"

# The verification commands are the user's own, so they run with the
# PYTHONPATH and PYTHONSAFEPATH the user had (#345), not the cleaned
# PYTHONPATH and PYTHONSAFEPATH=1 this script set for Flow's own Python: with
# PYTHONSAFEPATH=1, `python3 -c "import calc"` does not find calc.py in the
# project directory. The first Flow script in the chain recorded them with the
# PYTHONPATH sanitizer (FLOW_USER_*; the _SET twins say whether each was set
# at all, so an empty value and an unset one stay apart). This process and
# Flow's own python3 keep the hardened values; the bookkeeping variables do
# not reach the command.
def user_env():
    env = dict(os.environ)
    pp = env.pop("FLOW_USER_PYTHONPATH", None)
    pp_set = env.pop("FLOW_USER_PYTHONPATH_SET", None)
    sp = env.pop("FLOW_USER_PYTHONSAFEPATH", None)
    sp_set = env.pop("FLOW_USER_PYTHONSAFEPATH_SET", None)
    # Recorded without the _SET twin (by a caller that predates it): an
    # empty value is taken as unset, as before.
    if pp_set == "1" or (pp_set is None and pp):
        env["PYTHONPATH"] = pp or ""
    else:
        env.pop("PYTHONPATH", None)
    if sp_set == "1":
        env["PYTHONSAFEPATH"] = sp or ""
    else:
        # Not recorded, or unset for the user: the 1 here is this script's.
        env.pop("PYTHONSAFEPATH", None)
    return env

command_env = user_env()

# How long a verification command may run, how long the programs it started
# get to end after SIGTERM before SIGKILL, and how long its output is read
# after that.
COMMAND_SECONDS = 30
TERM_GRACE_SECONDS = 2
DRAIN_SECONDS = 5


def ended_unreaped(proc):
    """Whether proc has exited, read without reaping it, so its pid (the id of
    its process group) cannot be given to another process before the group is
    signalled. Where os.waitid is missing it is read with poll(), which reaps."""
    if hasattr(os, "waitid"):
        try:
            return os.waitid(os.P_PID, proc.pid, os.WEXITED | os.WNOHANG | os.WNOWAIT) is not None
        except ChildProcessError:
            return proc.returncode is not None
    return proc.poll() is not None


def stop_group(proc):
    """Stop the command and every program it started. It runs in a session
    and process group of its own whose id is its pid: SIGTERM to the group,
    up to TERM_GRACE_SECONDS for the command to end, then SIGKILL to the group,
    so a program that ignores SIGTERM or outlives the command stops too. The
    group is never this script's own. Where there are no process groups, or
    no group of that id, only the command itself is killed."""
    try:
        os.killpg(proc.pid, signal.SIGTERM)
    except (AttributeError, OSError):
        try:
            proc.kill()
        except OSError:
            pass
    deadline = time.monotonic() + TERM_GRACE_SECONDS
    while time.monotonic() < deadline and not ended_unreaped(proc):
        time.sleep(0.05)
    try:
        os.killpg(proc.pid, signal.SIGKILL)
    except (AttributeError, OSError):
        pass
    try:
        proc.kill()
    except OSError:
        pass
    proc.wait()


def run_command(cmd):
    """The exit status of one verification command, 124 when it outlived
    COMMAND_SECONDS. Its output is read so a full pipe cannot stall it, and
    is not kept. After a stop, the output is read for at most DRAIN_SECONDS,
    so a program outside the group that holds the pipe open cannot keep this
    script waiting."""
    proc = subprocess.Popen(
        ["bash", "-c", cmd],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        env=command_env,
        start_new_session=True,
    )
    timed_out = False
    try:
        proc.communicate(timeout=COMMAND_SECONDS)
    except subprocess.TimeoutExpired:
        timed_out = True
    except BaseException:
        stop_group(proc)
        raise
    if timed_out:
        stop_group(proc)
        try:
            proc.communicate(timeout=DRAIN_SECONDS)
        except subprocess.TimeoutExpired:
            pass
        for pipe in (proc.stdout, proc.stderr):
            try:
                pipe.close()
            except OSError:
                pass
        return 124
    return proc.returncode

report = {
    "goal_id": goal_id,
    "trusted": trusted,
    "checked": [],
    "passing": [],
    "failing": [],
    "incomplete_acs": [],
    "not_executed": [],
    "path_violations": [],
    "no_command": [],
}

# Per-AC deterministic check.
for ac in acs:
    if not isinstance(ac, dict):
        continue
    ac_id = ac.get("id", "<unknown>")
    cmd = ac.get("verification_command")
    must_pass = ac.get("must_pass", True)

    if not cmd:
        # Fuzzy criterion — no deterministic check possible. Report as
        # incomplete so the warn-mode hook surfaces it and the evaluator-loop
        # hook hands it to the LLM judge.
        report["incomplete_acs"].append(ac_id)
        report["no_command"].append(ac_id)
        continue

    # Execution gate: run the command only when the user opted in globally
    # OR this goal is trusted per the ledger. This is a security boundary —
    # a goal YAML's verification_command runs under `bash -c`, and a hostile
    # repo's active goal would otherwise execute attacker-controlled bash on
    # the first Stop event after checkout.
    if not (exec_verify or trusted):
        report["incomplete_acs"].append(ac_id)
        report["not_executed"].append(ac_id)
        report["checked"].append({
            "id": ac_id,
            "exit_code": None,
            "must_pass": must_pass,
            "reason": "not_executed (factory worker: verification commands do not run in hooks)" if no_exec
            else "not_executed (goal not trusted; flow.goals.executeVerificationCommands is false)",
        })
        continue

    # Run with a hard timeout to keep the Stop hook responsive. 30s is a
    # generous upper bound for test/lint commands; goal authors needing
    # longer-running checks should run them via /flow:goal evaluate
    # (which has no Stop-hook timeout pressure). A command that outlives it
    # is stopped with every program it started (run_command).
    try:
        exit_code = run_command(cmd)
    except Exception as e:
        # Command couldn't even be launched (e.g., bash missing). Surface
        # as incomplete; the warn message will be clear.
        report["checked"].append({
            "id": ac_id,
            "exit_code": None,
            "must_pass": must_pass,
            "error": str(e),
        })
        report["incomplete_acs"].append(ac_id)
        continue

    report["checked"].append({
        "id": ac_id,
        "exit_code": exit_code,
        "must_pass": must_pass,
    })
    if exit_code == 0:
        report["passing"].append(ac_id)
    else:
        # Failing OR not-must-pass-but-failing both go here; the caller
        # checks must_pass when deciding whether to block.
        report["failing"].append(ac_id)

# Path-boundary check (only if allowed_paths is set).
allowed_paths = ((goal.get("constraints") or {}).get("allowed_paths") or [])
if allowed_paths:
    try:
        result = subprocess.run(
            ["git", "diff", "--name-only"],
            capture_output=True,
            text=True,
            timeout=10,
        )
        if result.returncode == 0:
            changed_files = [f for f in result.stdout.splitlines() if f]
            # Match allowed_paths with PurePath.match — supports recursive `**`
            # patterns (e.g., `src/**` matches `src/foo/bar.ts`). fnmatch does
            # NOT do recursive `**`; pathlib does. For simple patterns without
            # `**`, behavior is the same.
            from pathlib import PurePath
            for f in changed_files:
                target = PurePath(f)
                allowed = any(target.match(pat) for pat in allowed_paths)
                if not allowed:
                    report["path_violations"].append(f)
    except (subprocess.TimeoutExpired, OSError):
        # Git not available or slow — skip. The path-boundary check is
        # opportunistic, not load-bearing for the warn mode.
        pass

print(json.dumps(report))
PYTHON
