#!/usr/bin/env bash
# [flow] Record, update or remove a FlowGoal in
# <runtime dir>/goals/<id>.goal.yaml. The runtime directory is
# flow.runtime.stateDir (bin/flow-runtime-dir.sh, default .flow).
#
# Three modes:
#   --create:           write a new goal YAML from scratch. A goal already
#                       there under that id is replaced only when its
#                       lifecycle.status is failed or cancelled. The create
#                       refuses, exit 1, one that is achieved (it never
#                       changes) or in progress (draft, active,
#                       waiting_for_user, waiting_for_ci, blocked:
#                       /flow:goal clear cancels it first); and, exit 2, one
#                       it cannot read: a symlink or a file that is not
#                       regular, not UTF-8, not valid YAML or nested too
#                       deep, a goal or a lifecycle that is not a mapping, or a
#                       lifecycle.status that is missing, not text (a list,
#                       a mapping, null, a number) or none of the eight
#                       statuses. goal-contract-capture does the same
#                       pre-flight check; this is a second line of defense
#                       against race conditions and a caller that read the
#                       goals in the wrong place
#   --update-lifecycle: merge a new lifecycle block into an existing goal
#                       (used by goal-lifecycle skill)
#   --remove-achieved:  remove <runtime dir>/goals/<id>.goal.yaml, for a
#                       factory worker only: in factory mode an achieved goal
#                       under the job's goal id is from an earlier build, and
#                       --create refuses to replace it. It removes the file
#                       only when flow-worker-mode.sh prints exactly
#                       FACTORY_MODE=on (a worker in a valid job), --goal-id
#                       is FLOW_FACTORY_GOAL_ID, and the file is a regular
#                       file, not a symlink, whose lifecycle.status is
#                       achieved. It opens <runtime dir>/goals once, not
#                       through a symlink, checks it is the directory it
#                       checked, and reads and removes the goal through it.
#                       /flow:start's goal block calls it: Claude Code
#                       refuses at load a command block holding rm of a path
#                       built from a variable
#
# Atomicity: all writes through bin/_journal_atomic.py — O_NOFOLLOW + flock +
# tempfile+rename + fsync. Schema validation via jsonschema when available.
#
# Trust: after a successful --create, the goal is recorded in the per-user
# trust ledger (bin/flow-goal-trust.sh record) so the Stop hook may execute
# its verification commands without flow.goals.executeVerificationCommands.
# A ledger failure never fails the create — it is reported on stderr.
#
# Usage:
#   flow-goal-record.sh --create --goal-file <path-to-yaml>
#   flow-goal-record.sh --update-lifecycle --goal-id <id> --lifecycle-file <path-to-yaml-fragment>
#                       [--from-status <status>] [--merge | --patch] [--increment-turns]
#   flow-goal-record.sh --remove-achieved --goal-id <id>
#
#   --merge            the fragment's lifecycle fields are merged into the
#                      goal's current lifecycle instead of replacing it
#   --patch            the same as --merge, for a command block that cannot
#                      name the word: block-unchecked-merge.sh reads a command
#                      that names it next to a $(...) as a possible gh pr merge
#   --increment-turns  lifecycle.turns_evaluated becomes its current value + 1
#   --runtime-dir DIR  the runtime directory the caller already resolved (a
#                      hook asks once per run); otherwise it is resolved here;
#                      any mode takes it
#   A mode refuses, exit 1, any other option of the list above, even with an
#   empty value: --create takes only --goal-file, and --remove-achieved only
#   --goal-id.
#   --merge and --increment-turns read the current lifecycle under the
#   goal's lock, so a caller that changes one field never writes back a
#   stale copy of the others.
#
# <runtime dir>/goals is the repository top's, wherever below the top this
# runs (bin/flow-active-goal.sh reads the same directory; from_repo_top() in
# bin/_repo_dir.py), and the paths printed are relative when the working
# directory is the top. It is created if it is missing, and never through a
# symlink: when a directory on the way to it is one (a repository can commit such a link to a
# directory outside the checkout), nothing is written and the helper exits 2.
#
# Every message is one line of text: a value in it is escaped and, when no
# earlier check has bounded it, cut (bin/_flow_cli.py).
#
# Exits:
#   0 — goal recorded, updated or removed (a trust ledger that could not be
#       written is a note); or --help
#   1 — the arguments or the input: an argument that is not an option, or an
#       option with no value; none of --create, --update-lifecycle and
#       --remove-achieved; an option the mode does not use; no --goal-file for --create, no --goal-id or
#       --lifecycle-file for --update-lifecycle, no --goal-id for
#       --remove-achieved; a --goal-id holding '..' or '/', or too long for
#       the names written for it; a --goal-file or --lifecycle-file that is
#       not there or not a regular file, or that cannot be read for a reason
#       of its path; a file that is not UTF-8, not valid YAML (a value PyYAML
#       cannot build included) or nested too deep to read; a goal whose top
#       level or metadata is not a mapping, with no metadata.id, or one that
#       holds '..' or '/' or is too long for the names written for it; a
#       fragment with no top-level lifecycle block, or whose lifecycle is not
#       a mapping or whose status is not text; a goal that does not
#       match the schema (with jsonschema installed); an existing goal that
#       is achieved or in progress (--create); a goal to update that does not
#       exist, is not a mapping, has a lifecycle that is not a mapping, a
#       status that is not text or a turns_evaluated that is not a whole
#       number (with --increment-turns), is terminal, or is not in the
#       --from-status given; a transition the lifecycle does not permit;
#       for --remove-achieved, a process that is not a worker in a valid job
#       (flow-worker-mode.sh printed anything but FACTORY_MODE=on), a
#       --goal-id that is not FLOW_FACTORY_GOAL_ID, no goal file (also one
#       that went after the first check, before it was read or removed), or
#       a goal whose lifecycle.status is not achieved
#   2 — python3 or PyYAML missing; an input that cannot be read for a reason
#       of the system; <runtime dir>/goals refused or not made (a symlink
#       included); an existing goal that cannot be read (not UTF-8, not valid
#       YAML, nested too deep, a symlink or not a regular file), or whose
#       status cannot be determined: not a mapping, a lifecycle that is not
#       a mapping, or a lifecycle.status missing, not text or not a status
#       (--create, --remove-achieved); for --remove-achieved, a goal that
#       changed while it was read, a goals directory that changed between
#       its checks and its opening or cannot be opened, or a system that
#       cannot remove a file through an open directory (Windows); the goal's
#       lock refused; the write or the removal refused or failing

set -euo pipefail
# An exported CDPATH makes cd print the directory it found, which turns a
# captured `cd X && pwd` into two lines.
unset CDPATH
# Paths handed to python3 are converted for a native Windows python3 (#246).
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/py-path.sh" 2>/dev/null || py_path() { printf '%s' "$1"; }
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

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

if ! command -v python3 >/dev/null 2>&1; then
  echo "flow-goal-record.sh: python3 required but not installed" >&2
  exit 2
fi
if ! python3 -c "import os, sys; sys.path[:] = [p for p in sys.path if p and os.path.isabs(p) and not (os.path.isdir(p) and os.access(os.curdir, os.X_OK) and os.path.samefile(p, os.curdir))]; import yaml" >/dev/null 2>&1; then
  echo "flow-goal-record.sh: PyYAML required (apt install python3-yaml / pip install pyyaml)" >&2
  exit 2
fi

# --help, where an option is expected. Every other argument is python3's to
# read, and to refuse: a message that prints a value is written by one
# printer, whatever the shell's locale.
wants_help() {
  while [ $# -gt 0 ]; do
    case "$1" in
      --create|--update-lifecycle|--remove-achieved|--merge|--patch|--increment-turns) shift ;;
      --goal-file|--goal-id|--lifecycle-file|--from-status|--runtime-dir) [ $# -ge 2 ] || return 1; shift 2 ;;
      -h|--help) return 0 ;;
      *) return 1 ;;
    esac
  done
  return 1
}
if wants_help "$@"; then
  awk 'NR == 1 { next } !/^#/ { exit } { sub(/^# ?/, ""); print }' "$0"
  exit 0
fi

# All diagnostics go to stderr; python3 also records a created goal in the
# trust ledger, so that its note is printed the same way.
# The bash this script runs under, which runs the trust ledger script: a
# native Windows python3 looks a bare `bash` up in System32 before PATH, where
# WSL's bash.exe can sit, so it is handed the path, as python3 reads it.
FLOW_RECORD_BASH=$(py_path "${BASH:-bash}"); export FLOW_RECORD_BASH
python3 - "$SCRIPT_DIR" "$@" <<'PYTHON'
# Keep the working directory (the repository) off sys.path before any other
# import; tests/syspath-guard.test.sh has the reasons.
import os, sys
try:
    _flow_cwd = os.path.realpath(os.getcwd())
except OSError:
    _flow_cwd = None
sys.path[:] = [p for p in sys.path if p and os.path.isabs(p) and os.path.realpath(p) != _flow_cwd]
import sys

script_dir = sys.argv[1]
sys.path.insert(0, script_dir)

import errno
import os
import stat
import subprocess
import yaml
from _flow_cli import Messages, name_max, open_regular, schema_problem, shown, yaml_problem
from _repo_dir import from_repo_top, runtime_dir
from _journal_atomic import (
    JournalAtomicError,
    acquire_lock,
    ensure_repo_dir,
    write_yaml_file,
    yaml_text,
    _read_with_no_follow,
    _atomic_write,
)

messages = Messages("flow-goal-record.sh")
say, refuse = messages.say, messages.refuse

def _make_goals_dir():
    """Create <runtime dir>/goals; refuse, exit 2, when a directory on the way is a symlink or not a directory."""
    try:
        ensure_repo_dir(GOALS_DIR, create=True)
    except JournalAtomicError as e:
        refuse(f"{e}", e.exit_code)


options = messages.read_arguments(
    sys.argv[2:],
    ("--goal-file", "--goal-id", "--lifecycle-file", "--from-status", "--runtime-dir"),
    ("--create", "--update-lifecycle", "--remove-achieved", "--merge", "--patch", "--increment-turns"),
)
# The runtime directory is relative to the repository top: run from a
# subdirectory, the goals are still the top's, joined to it by
# from_repo_top() exactly as bin/flow-active-goal.sh reads them (relative when
# the working directory is the top, so what is printed there does not change).
GOALS_DIR = from_repo_top(os.path.join(runtime_dir(options["--runtime-dir"] or None), "goals"))
# The last of --create, --update-lifecycle and --remove-achieved given wins,
# as the shell's loop had it.
mode = ""
for arg in sys.argv[2:]:
    if arg == "--create" and options["--create"]:
        mode = "create"
    elif arg == "--update-lifecycle" and options["--update-lifecycle"]:
        mode = "update-lifecycle"
    elif arg == "--remove-achieved" and options["--remove-achieved"]:
        mode = "remove-achieved"
goal_file_arg = options["--goal-file"]
goal_id_arg = options["--goal-id"]
lifecycle_file_arg = options["--lifecycle-file"]
from_status_arg = options["--from-status"]
merge_arg = options["--merge"] or options["--patch"]
increment_turns_arg = options["--increment-turns"]

# A goal's id names <runtime dir>/goals/<id>.goal.yaml, <id>.goal.yaml.lock and,
# while it is written, <id>.goal.yaml.<8 random characters>.tmp, the
# longest. The schema's pattern holds an id to 64 characters; where the file
# system takes shorter names, the limit is lower. A name longer than that
# fails to be made, and its error prints the whole path.
MAX_ID = 64
LONGEST_EXTRA = len(".goal.yaml.") + 8 + len(".tmp")
ID_LIMIT = min(MAX_ID, name_max() - LONGEST_EXTRA)


def check_input(flag, path):
    """A --goal-file or --lifecycle-file that is there and a regular file."""
    if not os.path.exists(path):
        refuse(f"{flag} {shown(path)} does not exist")
    if not os.path.isfile(path):
        refuse(f"{flag} {shown(path)} is not a regular file")


def read_yaml(flag, path):
    """The YAML at `path`; whatever stops the read is refused in one line."""
    try:
        with open_regular(path) as f:
            return yaml.safe_load(f)
    except RecursionError:
        refuse(f"{flag} is nested too deep to read")
    except UnicodeDecodeError as e:
        refuse(f"{flag} is not UTF-8: {shown(e)}")
    except OSError as e:
        messages.cannot("read", flag, path, e)
    except yaml.YAMLError as e:
        refuse(f"{flag} is not valid YAML: {yaml_problem(e)}")
    except Exception as e:
        # Parsed, but PyYAML could not build a value from it: its
        # constructors raise ValueError, AttributeError or KeyError.
        refuse(f"{flag} is not valid YAML: {type(e).__name__}: {shown(e)}")


def read_existing(target, what, read=None):
    """The goal already at `target`, parsed. Whatever stops the read (a
    symlink or a file that is not regular, which _read_with_no_follow refuses;
    a read that fails; text that is not UTF-8, not valid YAML, a value PyYAML
    cannot build, or nesting too deep) is refused in one line, exit 2: the
    goal's status cannot be determined, so nothing is written over it.
    `read`, when given, returns the text in place of _read_with_no_follow."""
    try:
        return yaml.safe_load(read() if read else _read_with_no_follow(target))
    except JournalAtomicError as e:
        refuse(f"{what} — {e}", 2)
    except RecursionError:
        refuse(f"{what} — existing goal at {target} is nested too deep to read", 2)
    except UnicodeDecodeError as e:
        refuse(f"{what} — existing goal at {target} is not UTF-8: {shown(e)}", 2)
    except OSError as e:
        refuse(f"{what} — existing goal at {target} cannot be read: {e.strerror or shown(e)}", 2)
    except yaml.YAMLError as e:
        refuse(f"{what} — existing goal at {target} is not valid YAML: {yaml_problem(e)}", 2)
    except Exception as e:
        refuse(f"{what} — existing goal at {target} is not valid YAML: {type(e).__name__}: {shown(e)}", 2)


if not mode:
    refuse("--create, --update-lifecycle or --remove-achieved is required")
# An option the mode does not use is refused, given with a value or with an
# empty one: a caller that passes it expects it to do something. The mode
# flags themselves are not checked here: the last one given wins.
MODE_OPTIONS = {
    "create": {"--goal-file"},
    "update-lifecycle": {"--goal-id", "--lifecycle-file", "--from-status", "--merge", "--patch", "--increment-turns"},
    "remove-achieved": {"--goal-id"},
}
_args = sys.argv[2:]
while _args:
    _opt = _args.pop(0)
    if _opt in ("--goal-file", "--goal-id", "--lifecycle-file", "--from-status", "--runtime-dir"):
        _args = _args[1:]
    elif _opt in ("--create", "--update-lifecycle", "--remove-achieved"):
        continue
    if _opt != "--runtime-dir" and _opt not in MODE_OPTIONS[mode]:
        refuse(f"{_opt} is not an option of --{mode}")
if mode == "create":
    if not goal_file_arg:
        refuse("--goal-file is required for --create")
    check_input("--goal-file", goal_file_arg)
else:
    if not goal_id_arg:
        refuse(f"--goal-id is required for --{mode}")
    if mode == "update-lifecycle":
        if not lifecycle_file_arg:
            refuse("--lifecycle-file is required for --update-lifecycle")
        check_input("--lifecycle-file", lifecycle_file_arg)
    if ".." in goal_id_arg or "/" in goal_id_arg:
        refuse(f"--goal-id contains '..' or '/' — refusing (got: {shown(goal_id_arg)})")
    if len(goal_id_arg) > ID_LIMIT:
        refuse(f"--goal-id is too long: {len(goal_id_arg)} characters; at most {ID_LIMIT}")

# Lifecycle state-machine table. Source-of-truth: goal-lifecycle/SKILL.md.
# Terminal states are not present as keys — any transition out of them is
# rejected. blocked → achieved direct is rejected (must go through active).
LIFECYCLE_TRANSITIONS = {
    "draft":              {"active", "cancelled"},
    "active":             {"waiting_for_user", "waiting_for_ci", "blocked", "achieved", "failed", "cancelled"},
    "waiting_for_user":   {"active", "cancelled"},
    "waiting_for_ci":     {"active", "cancelled"},
    "blocked":            {"active", "cancelled", "failed"},
    # terminal: achieved, failed, cancelled — no outgoing transitions
}
TERMINAL_STATES = {"achieved", "failed", "cancelled"}
STATUSES = set(LIFECYCLE_TRANSITIONS) | TERMINAL_STATES

# When jsonschema is unavailable, emit a stderr WARN dedup'd PER DAY via a
# sentinel file. The original
# implementation used a module-level Python sentinel that reset on
# every bash invocation (because each bash call spawns a fresh Python), so
# the WARN fired on every /flow:goal command — noise that drowned out real
# diagnostics.
#
# Sentinel location: ${TMPDIR}/flow-warn-jsonschema-${USER}-YYYY-MM-DD rather
# than $HOME/.claude/ because overriding HOME (which tests sometimes do for
# isolation) breaks Python's user-site-packages lookup and would hide PyYAML.
# TMPDIR is honored, USER prevents cross-user collision on shared hosts.
# The directory can be shared (/tmp), so the sentinel is made with O_EXCL: a
# name another user put there first, a symlink included, is left alone, never
# followed to a file of this user's and emptied.
def _validate_goal(goal):
    import datetime, tempfile, getpass
    schemas_dir = os.path.join(script_dir, "..", "schemas", "v1")
    schema_path = os.path.normpath(os.path.join(schemas_dir, "goal.schema.json"))
    try:
        import json, jsonschema
    except ImportError:
        today = datetime.date.today().isoformat()
        try:
            user = getpass.getuser() or "default"
        except Exception:
            user = "default"
        # Sanitize username (could contain unsafe chars on misconfigured hosts).
        user = "".join(c for c in user if c.isalnum() or c in "_-")[:32] or "default"
        sentinel_dir = tempfile.gettempdir()
        sentinel = os.path.join(sentinel_dir, f"flow-warn-jsonschema-{user}-{today}")
        if not os.path.exists(sentinel):
            say(
                "WARN jsonschema unavailable — goal validation skipped. "
                "Install via 'pip install jsonschema' for safety (malformed goal YAMLs will land on disk and may break the evaluator). "
                "This warning fires once per day per user."
            )
            try:
                os.close(os.open(sentinel, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600))
            except OSError:
                # If we can't write the sentinel, WARN will re-fire on the
                # next invocation — better than masking the diagnostic.
                pass
        return  # validation skipped
    with open(schema_path, "r", encoding="utf-8") as f:
        schema = json.load(f)
    try:
        jsonschema.validate(instance=goal, schema=schema)
    except jsonschema.ValidationError as e:
        # Where and which rule, never e.message, which quotes the whole value.
        raise JournalAtomicError(
            f"goal YAML does not match schema {schema_problem(e)}",
            exit_code=1,
        )


def existing_status_of(existing, target, what):
    """The lifecycle.status of the goal already at `target`, parsed by
    read_existing(). A goal whose status cannot be determined (not a mapping,
    a lifecycle that is not a mapping, a status that is missing, not text or
    none of the eight) is refused in one line, exit 2: nothing is written over
    it or removed."""
    if not isinstance(existing, dict):
        # Valid YAML that is not a mapping — a list, a scalar, an empty
        # document. Falling through here overwrote it, which is the same
        # destructive answer as "no file exists" for a file that does.
        # Unreadable is unreadable however it got that way; read_existing()
        # refuses the parse-error form of exactly this.
        refuse(
            f"{what} — existing goal at {target} is not a mapping "
            f"({type(existing).__name__}); its status cannot be determined; investigate manually.",
            2,
        )
    existing_lifecycle = existing.get("lifecycle")
    if existing_lifecycle is not None and not isinstance(existing_lifecycle, dict):
        # `lifecycle: active` written as a scalar would raise
        # AttributeError on .get below; and treating it as absent would
        # read a goal whose status nobody can determine as a goal safe to
        # clobber.
        refuse(
            f"{what} — existing goal at {target} has a lifecycle that is "
            f"not a mapping ({type(existing_lifecycle).__name__}); investigate manually.",
            2,
        )
    existing_status = (existing_lifecycle or {}).get("status")
    # A status that is not one of the lifecycle's (missing, null, a
    # number, a list, a mapping, a word no status is) says nothing about
    # whether the goal is done: it is refused, never read as no goal. A
    # list or a mapping is never looked up in a set, which raised.
    if not isinstance(existing_status, str) or existing_status not in STATUSES:
        if existing_lifecycle is None:
            found = "it has no lifecycle"
        elif "status" not in existing_lifecycle:
            found = "it has no lifecycle.status"
        elif isinstance(existing_status, str):
            found = f"lifecycle.status '{shown(existing_status)}' is not a status"
        else:
            kinds = ((type(None), "null"), (bool, "a boolean"), ((int, float), "a number"),
                     (list, "a list"), (dict, "a mapping"))
            kind = next((k for t, k in kinds if isinstance(existing_status, t)), type(existing_status).__name__)
            found = f"lifecycle.status is {kind}, not text"
        refuse(
            f"{what} — {target} has a lifecycle that cannot be read ({found}); "
            "investigate manually.",
            2,
        )
    return existing_status


if mode == "create":
    goal = read_yaml("--goal-file", goal_file_arg)
    if not isinstance(goal, dict):
        refuse("goal YAML must be a top-level mapping")

    metadata = goal.get("metadata") or {}
    if not isinstance(metadata, dict):
        refuse("goal.metadata must be a mapping")
    goal_id = metadata.get("id")
    if not goal_id or not isinstance(goal_id, str):
        refuse("goal.metadata.id is required and must be a string")

    # Defense against path traversal in id (schema regex rejects it too;
    # this is belt-and-suspenders).
    if ".." in goal_id or "/" in goal_id:
        refuse(f"goal.metadata.id contains '..' or '/' — refusing (got: {shown(goal_id)})")
    if len(goal_id) > ID_LIMIT:
        refuse(f"goal.metadata.id is too long: {len(goal_id)} characters; at most {ID_LIMIT}")

    try:
        _validate_goal(goal)
    except JournalAtomicError as e:
        refuse(f"{e}", e.exit_code)

    # The goal's text is made here, once, and written as it is. PyYAML reads
    # some files it cannot write (nesting too deep), and that is the file's
    # fault: found here, before <runtime dir>/goals is made, it is refused.
    try:
        goal_text = yaml_text(goal)
    except RecursionError:
        refuse("goal is nested too deep to write")
    except Exception as e:
        refuse(f"goal cannot be written as YAML: {type(e).__name__}: {shown(e)}")

    _make_goals_dir()
    target = os.path.join(GOALS_DIR, f"{goal_id}.goal.yaml")
    lockfile = target + ".lock"

    # Pre-flight: replace only a failed or cancelled goal, as
    # goal-contract-capture's pre-flight does. The skill should have caught
    # the rest; this is the second line of defense against TOCTOU and a
    # caller that read the goals in the wrong place. Goal YAML files are pure
    # YAML (no frontmatter), so we parse directly with safe_load — no
    # parse_frontmatter branch needed.
    if os.path.lexists(target):
        existing = read_existing(target, "refusing to overwrite")
        existing_status = existing_status_of(existing, target, "refusing to overwrite")
        if existing_status not in TERMINAL_STATES:
            say(f"refusing to overwrite — {target} exists with non-terminal status '{existing_status}'")
            refuse("use /flow:goal clear to cancel before re-creating")
        # An achieved goal never changes (goal-lifecycle/SKILL.md): it is the
        # record the merge gate and the audit trail read. A failed or
        # cancelled goal is replaced, so /flow:goal clear and then
        # /flow:start work under the same id.
        if existing_status == "achieved":
            say(f"refusing to overwrite — {target} exists with terminal status 'achieved'")
            refuse("an achieved goal never changes; remove its file before creating a goal under the same id, or use a new id")

    try:
        write_yaml_file(target, lockfile, goal, text=goal_text)
    except JournalAtomicError as e:
        refuse(f"{e}", e.exit_code)
    say(f"created {target}")

    # Record the freshly created goal in the per-user trust ledger. Best-effort:
    # the goal is already on disk and valid; a ledger problem is a note, not a
    # failure (the Stop hook simply treats the goal as untrusted until recorded).
    # The script runs through bash, not by its own name: a native Windows
    # python3 cannot start a .sh file, so the goal was never recorded there.
    # A ledger script that cannot be started (gone, or no bash) is the same
    # note: the goal stands.
    trust = os.path.join(script_dir, "flow-goal-trust.sh")
    try:
        ledger = subprocess.run(
            [os.environ.get("FLOW_RECORD_BASH") or "bash", trust, "record", "--goal-file", target],
            stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True, errors="replace",
        )
        problem = None if ledger.returncode == 0 else shown(ledger.stderr.strip())
    except OSError as e:
        problem = e.strerror or shown(e)
    if problem is not None:
        say(
            f"note — trust ledger record failed; run '{trust} record --goal-file {target}' "
            f"to let the Stop hook execute this goal's verification commands ({problem})"
        )

elif mode == "update-lifecycle":
    # A goal reached through a symlinked runtime directory or goals is outside the
    # repository: acquire_lock() below refuses it, before anything is written.
    target = os.path.join(GOALS_DIR, f"{goal_id_arg}.goal.yaml")
    lockfile = target + ".lock"

    if not os.path.lexists(target):
        refuse(f"{target} does not exist — cannot update")

    # Read the lifecycle fragment the caller provided.
    lifecycle_fragment = read_yaml("--lifecycle-file", lifecycle_file_arg)
    if not isinstance(lifecycle_fragment, dict) or "lifecycle" not in lifecycle_fragment:
        refuse("--lifecycle-file must contain a top-level 'lifecycle:' block")
    # An empty block (lifecycle: with nothing under it) replaces the lifecycle
    # with an empty one, as before; anything else must be a mapping whose
    # status, when it has one, is text, which the transition table can hold.
    fragment_lifecycle = lifecycle_fragment["lifecycle"]
    if fragment_lifecycle is not None and not isinstance(fragment_lifecycle, dict):
        refuse(f"--lifecycle-file's lifecycle must be a mapping, not {type(fragment_lifecycle).__name__}")
    new_status = (fragment_lifecycle or {}).get("status")
    if new_status is not None and not isinstance(new_status, str):
        refuse(f"--lifecycle-file's lifecycle.status must be text, not {type(new_status).__name__}")

    # Lock + read + merge + write atomically. A refused lockfile exits 2, as
    # the header says, rather than escaping as a traceback and exit 1.
    try:
        lock_fd = acquire_lock(lockfile)
    except JournalAtomicError as e:
        refuse(f"{e}", e.exit_code)
    try:
        existing = read_existing(target, "refusing to update")
        if not isinstance(existing, dict):
            refuse(f"existing goal {target} is not a valid YAML mapping")

        # Enforce the lifecycle transition table BEFORE merging. Terminal
        # states are immutable; out-of-table transitions are refused. If
        # --from-status was provided, also assert it matches the on-disk
        # state (race detection for concurrent updates).
        # An absent lifecycle is a goal mid-creation and reads as status None.
        # A lifecycle that is PRESENT but is not a mapping — `lifecycle: []`,
        # `lifecycle: ""`, `lifecycle: 0`, a scalar — is falsy too, so `or {}`
        # collapsed it to the same None. Every guard below keys off
        # current_status, and the transition table is explicitly skipped when it
        # is None, so that collapse accepted any new status at all, including
        # active → achieved with no evaluation behind it.
        existing_lifecycle = existing.get("lifecycle")
        if existing_lifecycle is not None and not isinstance(existing_lifecycle, dict):
            refuse(
                f"refusing — existing goal {target} has a lifecycle that is not a mapping "
                f"({type(existing_lifecycle).__name__}); its current status cannot be determined, so no "
                f"transition can be checked against it."
            )
        current_status = (existing_lifecycle or {}).get("status")
        if current_status is not None and not isinstance(current_status, str):
            refuse(
                f"refusing — existing goal {target} has a lifecycle.status that is not text "
                f"({type(current_status).__name__}); no transition can be checked against it."
            )

        if from_status_arg and from_status_arg != current_status:
            refuse(
                f"race detected — observed lifecycle.status='{shown(current_status)}', "
                f"caller expected '{shown(from_status_arg)}'. Refusing to overwrite."
            )

        if current_status in TERMINAL_STATES:
            refuse(
                f"refusing — lifecycle.status='{current_status}' is terminal; "
                f"terminal goals are immutable per goal-lifecycle/SKILL.md."
            )

        if current_status is not None and new_status is not None:
            allowed = LIFECYCLE_TRANSITIONS.get(current_status, set())
            if new_status not in allowed and new_status != current_status:
                refuse(
                    f"refusing — '{shown(current_status)}' → '{shown(new_status)}' is not a permitted transition. "
                    f"Allowed from '{shown(current_status)}': {sorted(allowed) or 'none (terminal)'}."
                )

        # Replace the lifecycle block by default, so the caller has full
        # control over the final shape. --merge keeps every field the fragment
        # does not name; --increment-turns counts from the value on disk.
        new_lifecycle = fragment_lifecycle or {}
        if merge_arg:
            new_lifecycle = {**(existing_lifecycle or {}), **new_lifecycle}
        if increment_turns_arg:
            turns = (existing_lifecycle or {}).get("turns_evaluated") or 0
            if isinstance(turns, bool) or not isinstance(turns, int):
                refuse(
                    f"refusing — existing goal {target} has a lifecycle.turns_evaluated that is not "
                    f"a whole number ({type(turns).__name__}); it cannot be counted on from."
                )
            new_lifecycle = dict(new_lifecycle)
            new_lifecycle["turns_evaluated"] = turns + 1
        existing["lifecycle"] = new_lifecycle

        try:
            _validate_goal(existing)
        except JournalAtomicError as e:
            refuse(f"post-merge {e}", e.exit_code)

        # Write atomically (re-uses lock we already hold). A merged goal
        # nested too deep to write is refused before anything is written.
        try:
            new_content = yaml.safe_dump(
                existing, sort_keys=False, default_flow_style=False, allow_unicode=True,
            )
        except RecursionError:
            refuse("goal is nested too deep to write, with the lifecycle merged in")
        except Exception as e:
            refuse(f"goal cannot be written as YAML, with the lifecycle merged in: {type(e).__name__}: {shown(e)}")
        try:
            _atomic_write(target, new_content)
        except JournalAtomicError as e:
            refuse(f"{e}", e.exit_code)
    finally:
        try:
            os.close(lock_fd)
        except OSError:
            pass

    new_status = (lifecycle_fragment["lifecycle"] or {}).get("status", "<unset>")
    say(f"updated {target} lifecycle.status to '{shown(new_status)}'")

elif mode == "remove-achieved":
    # In factory mode an achieved goal under the job's goal id is from an
    # earlier build of the same job, and --create refuses to replace it, so
    # /flow:start's goal block removes it first, through this mode: Claude
    # Code refuses at load a command block holding rm of a path built from a
    # variable. Only a worker of a valid job removes, and only its own
    # achieved goal; anything else is refused and the file kept.
    target = os.path.join(GOALS_DIR, f"{goal_id_arg}.goal.yaml")
    lockfile = target + ".lock"

    # A worker in a valid job: flow-worker-mode.sh prints exactly
    # FACTORY_MODE=on. off (no worker variable), invalid, nothing, or a
    # script that cannot start are all refused. It runs through bash, as the
    # trust ledger script does, with stdin closed.
    worker_mode = os.path.join(script_dir, "flow-worker-mode.sh")
    try:
        probe = subprocess.run(
            [os.environ.get("FLOW_RECORD_BASH") or "bash", worker_mode],
            stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
            text=True, errors="replace",
        )
        answer, answer_rc = probe.stdout, probe.returncode
    except OSError as e:
        answer, answer_rc = "", e.strerror or shown(e)
    if answer_rc != 0 or answer != "FACTORY_MODE=on\n":
        printed = shown(answer.split("\n", 1)[0]) or "nothing"
        why = f"printed {printed}" if answer_rc == 0 else f"printed {printed} and exited {answer_rc}"
        refuse(f"refusing to remove {target}: not a factory worker in a valid job (flow-worker-mode.sh {why})")

    # The job's own goal only.
    job_goal_id = os.environ.get("FLOW_FACTORY_GOAL_ID", "")
    if goal_id_arg != job_goal_id:
        refuse(
            f"refusing to remove {target}: --goal-id {shown(goal_id_arg)} is not this job's goal id "
            f"(FLOW_FACTORY_GOAL_ID is {shown(job_goal_id) or 'empty'})"
        )

    if not os.path.lexists(target):
        refuse(f"refusing to remove — {target} does not exist")

    # The goal is read and removed through the goals directory opened once,
    # so the file removed is in the directory that was checked, even when a
    # name on the way to it is replaced while this runs. Its identity is
    # taken before the checks and compared with the directory opened after
    # them. A system that cannot name a file relative to an open directory
    # (Windows) cannot remove this way; no factory worker runs there.
    name = os.path.basename(target)
    if not {os.open, os.stat, os.unlink} <= os.supports_dir_fd or not hasattr(os, "O_DIRECTORY"):
        refuse(f"refusing to remove — {target}: this system cannot remove a file through an open directory", 2)
    try:
        checked = os.lstat(GOALS_DIR)
    except OSError as e:
        refuse(f"refusing to remove — {GOALS_DIR} cannot be read: {e.strerror or shown(e)}", 2)

    # acquire_lock() refuses, exit 2, a goals directory reached through a
    # symlink and a lockfile that is one.
    try:
        lock_fd = acquire_lock(lockfile)
    except JournalAtomicError as e:
        refuse(f"refusing to remove — {e}", e.exit_code)
    dir_fd = None
    try:
        try:
            dir_fd = os.open(GOALS_DIR, os.O_RDONLY | os.O_DIRECTORY | getattr(os, "O_NOFOLLOW", 0))
            opened = os.fstat(dir_fd)
        except OSError as e:
            refuse(f"refusing to remove — {GOALS_DIR} cannot be opened as a directory, not through a symlink: "
                   f"{e.strerror or shown(e)}", 2)
        if (opened.st_dev, opened.st_ino) != (checked.st_dev, checked.st_ino):
            refuse(f"refusing to remove — {GOALS_DIR} changed while it was checked", 2)

        def gone():
            refuse(f"refusing to remove — {target} does not exist")

        # The goal opened without following a symlink and without waiting
        # (a FIFO in its place); a symlink or a file that is not regular is
        # refused, exit 2, and never read or removed. A goal that went since
        # the first check is not there, exit 1.
        try:
            fd = os.open(name, os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0) | getattr(os, "O_NONBLOCK", 0),
                         dir_fd=dir_fd)
        except FileNotFoundError:
            gone()
        except OSError as e:
            if e.errno in (errno.ELOOP, errno.EMLINK):
                refuse(f"refusing to remove — {target} is a symlink", 2)
            refuse(f"refusing to remove — {target} cannot be read: {e.strerror or shown(e)}", 2)
        with os.fdopen(fd, "rb") as f:
            read_st = os.fstat(f.fileno())
            if not stat.S_ISREG(read_st.st_mode):
                refuse(f"refusing to remove — {target} is not a regular file", 2)
            try:
                data = f.read()
            except OSError as e:
                refuse(f"refusing to remove — {target} cannot be read: {e.strerror or shown(e)}", 2)
        existing = read_existing(target, "refusing to remove", lambda: data.decode("utf-8"))
        status = existing_status_of(existing, target, "refusing to remove")
        if status != "achieved":
            refuse(f"refusing to remove — {target} has lifecycle.status '{status}', not achieved")
        # The file removed is the one read: a file put in its place while it
        # was read is left alone.
        try:
            now = os.stat(name, dir_fd=dir_fd, follow_symlinks=False)
        except FileNotFoundError:
            gone()
        except OSError as e:
            refuse(f"refusing to remove — {target} cannot be read: {e.strerror or shown(e)}", 2)
        if (read_st.st_dev, read_st.st_ino) != (now.st_dev, now.st_ino):
            refuse(f"refusing to remove — {target} changed while it was read", 2)
        try:
            os.unlink(name, dir_fd=dir_fd)
        except FileNotFoundError:
            gone()
        except OSError as e:
            refuse(f"refusing to remove — {target} cannot be removed: {e.strerror or shown(e)}", 2)
    finally:
        for _fd in (dir_fd, lock_fd):
            if _fd is not None:
                try:
                    os.close(_fd)
                except OSError:
                    pass
    say(f"removed {target}")
PYTHON
