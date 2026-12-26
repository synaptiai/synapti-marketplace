"""[flow] The factory engine's job store, locks, settings and per-run charge.

Every engine module reads and writes job state through this module:

  resolve(cwd=None, create=True) -> Paths     the main checkout, F and the plugin root; changes into the
                                              main checkout, and creates F (with F/.gitignore) when create
  factory_path_check(paths) -> str or None    the factory_path_changed refusal line when the pointer
                                              <git common dir>/flow-factory-path names another folder
  global_lock(paths, timeout) / job_lock(paths, n, timeout)
                                              context managers; Refused("lock_timeout lock=<global|issue-N>")
                                              at the timeout, Refused("lock_order") for the global lock
                                              while this process holds a job lock
  read_job(paths, n) -> dict, Unreadable or None (no job folder, or a folder with neither job.json
                                              nor events.jsonl)
  write_job(paths, job), append_event(paths, n, line)   only while this process holds job n's lock
  store_pending(paths, n, event, args, channel, caller, facts) -> file name
  pending_events(paths, n) -> [(name, dict or Unreadable)], oldest first; drop_pending(paths, n, name)
  read_state(paths), write_state(paths, state)          write only while this process holds the global lock
  jobs(paths) -> [(n, dict or Unreadable)], by issue number
  setting(key, default=None)                  one cascade-resolve.sh call per key and default, cached
  area_name(paths) -> str                     <owner>_<repo>-<12 hex>, or local_<main dir>-<12 hex>
  current_area(paths) -> str                  the area the settings give now; Refused(worker_area_refused)
  record_area(record, current) -> bool        put worker_area and sessions_root in a probe record held by
                                              the caller (under the probe lock); Refused(worker_area_changed)
  area(paths) -> str                          current_area, recorded under the probe lock
  job_folders(paths, n) -> dict               the job's folders in the area, made 0700, never through a link
  job_state_dir(io_dir) -> str                <io_dir>/../state, made when missing, never through a link
  read_worker_file(path, cap, offset=0) -> bytes, real_dir_or_refuse(path, root)
                                              the only reads of a file a worker can write;
                                              Refused(worker_file_refused path=<p> reason=<why>)
  reset_worker_area() -> int                  probe --environment --reset-worker-area
  worker_launch_refusal(record) -> (reason, words, next) or None
                                              P16, the settings fingerprint, allowedHosts and
                                              mcpConfig, read before any worker launch
  charge_run, launch_limit, turn_allowance, dearest_turn, usd_arg, stage_budget_line
  hold_reserve(record) -> Decimal             askHoldPolls x P14's per_poll_usd, 0 without a go P14 or it
  ask_hold_polls(), ask_hold_seconds()        the two hold settings, defaults 18 and 1800

Every amount this module returns is a Decimal. Values written to job.json and
events.jsonl may hold Decimals: they are written as JSON numbers.

Lock order: the global lock (F/.lock) is always taken before a job lock
(J/.lock), never while a job lock is held. job.json's own lock
(job.json.lock) is taken only by write_json_file, under the job lock, so it
never waits; events.jsonl is appended through append_jsonl, which locks
events.jsonl.lock, not the job lock, so a write under the job lock cannot
wait on itself.
"""

# The guard below must stay verbatim (tests/syspath-guard.test.sh matches it)
# and must run before the other imports, so ruff's rules on one import per
# line and imports at the top do not apply to this file.
# ruff: noqa: E401, E402
# Keep the working directory (the repository) off sys.path before any other
# import; tests/syspath-guard.test.sh has the reasons.
import os, sys
try:
    _flow_cwd = os.path.realpath(os.getcwd())
except OSError:
    _flow_cwd = None
sys.path[:] = [p for p in sys.path if p and os.path.isabs(p) and os.path.realpath(p) != _flow_cwd]

import collections
import contextlib
import errno
import hashlib
import json
import re
import stat
import subprocess
import time
from datetime import UTC, datetime
from decimal import ROUND_DOWN, ROUND_UP, Decimal

_BIN_DIR = os.path.dirname(os.path.realpath(__file__))
if _BIN_DIR not in sys.path:
    sys.path.append(_BIN_DIR)

# When bin/_flow_factory.py runs as a script it is __main__, and its
# __main__ block makes `_flow_factory` name that same module, so Refused here
# is the class main() catches.
import _flow_factory as ff
from _flow_factory import Refused
import _flow_factory_schema as schema
from _journal_atomic import (JournalAtomicError, TargetExists, _atomic_write, _read_with_no_follow,
                             acquire_lock, append_jsonl, ensure_repo_dir, write_json_file)

LOCK_TIMEOUT = 10
JOB_SCHEMA = os.path.join(ff.PLUGIN_ROOT, "schemas", "v1", "factory-job.schema.json")
DIRECTIVE_SCHEMA = os.path.join(ff.PLUGIN_ROOT, "schemas", "v1", "factory-directive.schema.json")
JOB_FOLDER = re.compile(r"^issue-([1-9][0-9]*)\Z")
EVENT_NAME = re.compile(r"^[a-z][a-z0-9_]*\Z")
COMMENT_CHANNEL = re.compile(r"^comment:([0-9]+)\Z")
PENDING_NAME = re.compile(r"^[0-9]{20}-[a-z][a-z0-9_]*\.json\Z")
CENT = Decimal("0.01")
MIN_ALLOWANCE = Decimal("0.50")
# The kind "terminal" states of references/factory-transitions.json.
TERMINAL_STATES = ("merged", "rejected", "cancelled")
# The area name's hash prefix: hex digits of sha256 of the main checkout's
# real path.
AREA_HASH_HEX = 12
AREA_RESET = "flow-factory.sh probe --environment --reset-worker-area"
# The runs a stage may make: each failed run adds 1 to attempt, rows 39,
# 39d, 39l and 39ld relaunch while attempt < 2, and rows 43a and 43l park a
# failure at attempt 2 (amendments.md A.10).
RUNS_PER_STAGE = 3
# flow.factory.askHoldPolls and askHoldSeconds defaults (settings.json).
ASK_HOLD_POLLS = 18
ASK_HOLD_SECONDS = 1800

Paths = collections.namedtuple("Paths", "main fdir plugin")
Unreadable = collections.namedtuple("Unreadable", "folder reason")

# The job locks this process holds (issue numbers), and how many global
# locks: the lock order and the writers' checks read them.
_held_jobs = set()
_held_global = [0]
_settings_cache = {}


def _refuse_dir(e):
    return Refused(f"factory_dir_refused {e.summary}")


def resolve(cwd=None, create=True):
    """Paths(main checkout, F, plugin root), with the process changed into
    the main checkout, as p0 factory_dir. F is created (with F/.gitignore)
    only when create is true, so a refusal or a read-only check leaves no
    new factory folder."""
    main = ff.main_checkout(cwd)
    rel = ff.factory_rel(main)
    os.chdir(main)
    if create:
        try:
            ensure_repo_dir(rel, create=True)
            ignore = os.path.join(rel, ".gitignore")
            if not os.path.isfile(ignore):
                _atomic_write(ignore, "*\n")
        except JournalAtomicError as e:
            raise _refuse_dir(e)
    return Paths(main, os.path.join(main, rel), ff.PLUGIN_ROOT)


def factory_path_check(paths):
    """The factory_path_changed refusal line when the pointer
    <git common dir>/flow-factory-path exists and names a folder other than
    F; else None. A pointer that exists but cannot be read counts as naming
    another folder (recorded=unreadable)."""
    try:
        common = subprocess.run(["git", "rev-parse", "--path-format=absolute", "--git-common-dir"],
                                capture_output=True, text=True, check=True, cwd=paths.main,
                                timeout=30).stdout.strip()
    except (OSError, subprocess.SubprocessError):
        raise Refused("not_in_repository")
    pointer = os.path.join(common, "flow-factory-path")
    if not os.path.lexists(pointer):
        return None
    try:
        recorded = _read_with_no_follow(pointer).strip()
    except (JournalAtomicError, UnicodeDecodeError):
        recorded = "unreadable"
    if recorded and os.path.realpath(recorded) == os.path.realpath(paths.fdir):
        return None
    return f"FACTORY_REFUSED=factory_path_changed recorded={recorded or 'unreadable'} current={paths.fdir}"


def _inside(path, folder):
    """Whether path's real path is folder's real path or below it."""
    if not folder:
        return False
    p, f = os.path.realpath(path), os.path.realpath(folder)
    return p == f or p.startswith(f.rstrip(os.sep) + os.sep)


def _state_root():
    """$XDG_STATE_HOME when it is absolute, else <home>/.local/state."""
    state = os.environ.get("XDG_STATE_HOME", "")
    return state if os.path.isabs(state) else os.path.join(ff.user_home(), ".local", "state")


def _worker_root():
    """flow.factory.worktreeRoot, else <state root>/flow-factory, as its
    real path. A root that is not an absolute path, or whose real path is
    under ~/.claude, $CLAUDE_CONFIG_DIR or the main checkout, is refused."""
    root = setting("flow.factory.worktreeRoot")
    if root is None:
        root = os.path.join(_state_root(), "flow-factory")
    elif not isinstance(root, str) or not os.path.isabs(root):
        raise Refused("worker_area_refused reason=relative")
    return os.path.realpath(root)


def area_name(paths):
    """<owner>_<repo>-<hash> for a GitHub origin, else local_<basename of
    the main checkout's real path>-<hash>: a local path, another host and no
    origin alike. The hash is the first AREA_HASH_HEX hex digits of sha256 of
    the main checkout's real path; each name keeps only [A-Za-z0-9._-]."""
    import _flow_factory_git as fgit
    main = os.path.realpath(paths.main)
    try:
        rc, out, _ = fgit.git(paths.fdir, ["config", "--get", "remote.origin.url"], paths.main, timeout=30)
    except fgit.GitFailed:
        rc, out = 1, ""
    kind, repo = ff.git_address(out.strip()) if rc == 0 and out.strip() else ("unknown", None)
    if kind == "github":
        owner, _, name = repo.partition("/")
        base = f"{owner}_{name}"
    else:
        base = "local_" + os.path.basename(main)
    base = re.sub(r"[^A-Za-z0-9._-]", "_", base)
    return f"{base}-{hashlib.sha256(main.encode()).hexdigest()[:AREA_HASH_HEX]}"


def current_area(paths):
    """The worker area the settings and the main checkout give now; nothing
    is read from the probe record or made on disk."""
    root = _worker_root()
    refuse = (("claude_dir", os.path.join(ff.user_home(), ".claude")),
              ("config_dir", os.environ.get("CLAUDE_CONFIG_DIR", "")),
              ("main_checkout", paths.main))
    for reason, folder in refuse:
        if folder and os.path.isabs(folder) and _inside(root, folder):
            raise Refused(f"worker_area_refused reason={reason}")
    return os.path.join(root, area_name(paths))


def record_area(record, current):
    """Record current as the probe record's worker_area, with sessions_root,
    when no worker_area is recorded (True: the caller writes the record);
    False when the recorded one is current; Refused(worker_area_changed)
    when it is another. The caller holds the probe lock."""
    recorded = record.get("worker_area")
    if not recorded:
        record["worker_area"] = current
        record["sessions_root"] = _state_root()
        return True
    if isinstance(recorded, str) and os.path.realpath(ff.expand_home(recorded)) == os.path.realpath(current):
        return False
    raise Refused(f"worker_area_changed recorded={recorded} current={current} next: {AREA_RESET}")


def area(paths):
    """This repository's worker area: current_area, recorded in probes.json
    under the probe lock the first time (record_area). Called only by
    prepare and the probes; a launch takes its paths from job.json."""
    current = current_area(paths)
    record_path = os.path.join(paths.fdir, "probes.json")
    # A probe holds the probe lock for its whole run, so a recorded area is
    # checked without it; the lock is taken only to record one.
    if not record_area(ff.read_record(record_path), current):
        return current
    with ff.factory_lock(paths.fdir):
        record = ff.read_record(record_path)
        if record_area(record, current):
            ff.write_record(record_path, record)
    return current


def _real_folder(path):
    """Make path a folder of mode 0700 when nothing is there; refuse a link
    or anything that is not a folder, leaving it as it is."""
    try:
        st = os.lstat(path)
    except FileNotFoundError:
        try:
            os.mkdir(path, 0o700)
        except OSError as e:
            raise Refused(f"worker_folder_refused path={path} reason=unwritable ({e.strerror})")
        st = os.lstat(path)
    if stat.S_ISLNK(st.st_mode):
        raise Refused(f"worker_folder_refused path={path} reason=link")
    if not stat.S_ISDIR(st.st_mode):
        raise Refused(f"worker_folder_refused path={path} reason=not_folder")


def job_folders(paths, n):
    """{"worktree", "io_dir", "state"} of job n in the worker area: every
    folder from the area down (worktrees, jobs/issue-N, io, io/in, io/out
    and state) made with mode 0700 and never through a link. The clone's own
    folder, worktrees/issue-N, is left to git clone."""
    n = _issue(n)
    a = area(paths)
    root = os.path.dirname(a)
    try:
        os.makedirs(root, 0o700, exist_ok=True)
    except OSError as e:
        raise Refused(f"worker_folder_refused path={root} reason=unwritable ({e.strerror})")
    job = os.path.join(a, "jobs", f"issue-{n}")
    for path in (a, os.path.join(a, "worktrees"), os.path.join(a, "jobs"), job, os.path.join(job, "io"),
                 os.path.join(job, "io", "in"), os.path.join(job, "io", "out"), os.path.join(job, "state")):
        _real_folder(path)
    return {"worktree": os.path.join(a, "worktrees", f"issue-{n}"), "io_dir": os.path.join(job, "io"),
            "state": os.path.join(job, "state")}


def job_state_dir(io_dir):
    """<the job's area folder>/state, from the job's recorded io_dir: made
    with mode 0700 when missing, refused when it is a link or not a folder."""
    path = os.path.join(os.path.dirname(io_dir), "state")
    _real_folder(path)
    return path


def _worker_refused(path, why):
    return Refused(f"worker_file_refused path={path} reason={why}")


def real_dir_or_refuse(path, root):
    """Refuse unless path and every level from root down to it is a real
    folder (lstat: no link, nothing else). Removes and makes nothing."""
    rel = os.path.relpath(os.path.abspath(path), os.path.abspath(root))
    if rel == os.pardir or rel.startswith(os.pardir + os.sep) or os.path.isabs(rel):
        raise _worker_refused(path, "outside")
    level = os.path.abspath(root)
    levels = [level]
    for part in ([] if rel == os.curdir else rel.split(os.sep)):
        level = os.path.join(level, part)
        levels.append(level)
    for p in levels:
        try:
            st = os.lstat(p)
        except FileNotFoundError:
            raise _worker_refused(p, "missing")
        except OSError as e:
            raise _worker_refused(p, f"unreadable ({e.strerror})")
        if stat.S_ISLNK(st.st_mode):
            raise _worker_refused(p, "link")
        if not stat.S_ISDIR(st.st_mode):
            raise _worker_refused(p, "not_folder")


def read_worker_file(path, cap, offset=0):
    """The bytes of path from offset, for a file a worker can write: opened
    with O_NOFOLLOW and O_NONBLOCK (a link is refused, a FIFO opens at once),
    refused unless fstat shows a regular file of at most cap bytes, and
    refused when more than cap bytes come back (it grew after the fstat)."""
    flags = os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0) | getattr(os, "O_NONBLOCK", 0)
    try:
        fd = os.open(path, flags)
    except FileNotFoundError:
        raise _worker_refused(path, "missing")
    except OSError as e:
        if e.errno in (errno.ELOOP, errno.EMLINK):
            raise _worker_refused(path, "link")
        raise _worker_refused(path, f"unreadable ({e.strerror})")
    try:
        st = os.fstat(fd)
        if not stat.S_ISREG(st.st_mode):
            raise _worker_refused(path, "not_regular")
        if st.st_size > cap:
            raise _worker_refused(path, "too_large")
        chunks, got, at = [], 0, offset
        while got <= cap:
            chunk = os.pread(fd, cap + 1 - got, at)
            if not chunk:
                break
            chunks.append(chunk)
            got += len(chunk)
            at += len(chunk)
        if got > cap:
            raise _worker_refused(path, "too_large")
        return b"".join(chunks)
    except OSError as e:
        raise _worker_refused(path, f"unreadable ({e.strerror})")
    finally:
        os.close(fd)


def reset_worker_area():
    """probe --environment --reset-worker-area: only from a controlling
    terminal with no Claude session above it, and only while no job that is
    not in a terminal state has its worktree under the recorded area. Removes
    worker_area and sessions_root from the probe record; no folder is
    removed. Prints one PROBE_RESET_WORKER_AREA= line and returns 0."""
    import _flow_factory_caller as fcaller
    try:
        session = fcaller.in_session()
    except fcaller.AncestryUnreadable:
        session = True
    if session or not ff.has_terminal():
        raise Refused("worker_area_reset_needs_terminal")
    paths = resolve(create=False)
    record_path = os.path.join(paths.fdir, "probes.json")
    if not os.path.isdir(paths.fdir):
        print("PROBE_RESET_WORKER_AREA=none")
        return 0
    with ff.factory_lock(paths.fdir):
        record = ff.read_record(record_path)
        ff.check_schema(record)
        recorded = record.get("worker_area")
        if not recorded and "sessions_root" not in record:
            print("PROBE_RESET_WORKER_AREA=none")
            return 0
        live = []
        for n, job in jobs(paths):
            if isinstance(job, Unreadable):
                raise Refused(f"worker_area_job_unreadable job=issue-{n} ({job.reason})")
            if job.get("state") in TERMINAL_STATES:
                continue
            wt = job.get("worktree")
            if recorded and isinstance(wt, str) and _inside(wt, ff.expand_home(recorded)):
                live.append(f"issue-{n}")
        if live:
            raise Refused(f"worker_area_in_use area={recorded} jobs={','.join(live)}")
        record.pop("worker_area", None)
        record.pop("sessions_root", None)
        ff.write_record(record_path, record)
    print(f"PROBE_RESET_WORKER_AREA=removed area={recorded or 'none'}")
    return 0


def _rel(paths, path):
    return os.path.relpath(path, paths.main)


def _ensure(paths, path):
    """Create a directory under F with the repository directory rule (no
    symlink, nothing but directories below the main checkout)."""
    try:
        ensure_repo_dir(_rel(paths, path), create=True)
    except JournalAtomicError as e:
        raise _refuse_dir(e)


def _check_dir(paths, path):
    """The same rule without creating anything."""
    try:
        ensure_repo_dir(_rel(paths, path))
    except JournalAtomicError as e:
        raise _refuse_dir(e)


def _issue(n):
    if isinstance(n, bool) or not isinstance(n, int) or n < 1:
        raise Refused(f"job_unknown job={n}")
    return n


def job_dir(paths, n):
    return os.path.join(paths.fdir, "jobs", f"issue-{_issue(n)}")


def directive_path(paths, n, did):
    """J/directives/<did>.json."""
    return os.path.join(job_dir(paths, n), "directives", did + ".json")


def lease_path(paths, n, did):
    """J/directives/<did>.lease.json."""
    return os.path.join(job_dir(paths, n), "directives", did + ".lease.json")


def report_path(paths, n, did):
    """J/directives/<did>.pending-report.jsonl (the shell report's lines)."""
    return os.path.join(job_dir(paths, n), "directives", did + ".pending-report.jsonl")


def results_dir(paths, n):
    """J/results."""
    return os.path.join(job_dir(paths, n), "results")


def result_path(paths, n, did):
    """J/results/<did>.json."""
    return os.path.join(results_dir(paths, n), did + ".json")


def epoch(text):
    """Seconds since the epoch of a UTC text as utc_now writes it
    (2026-11-16T00:00:00Z), with or without fractions of a second; None for
    anything else."""
    if not isinstance(text, str):
        return None
    for fmt in ("%Y-%m-%dT%H:%M:%SZ", "%Y-%m-%dT%H:%M:%S.%fZ"):
        try:
            return datetime.strptime(text, fmt).replace(tzinfo=UTC).timestamp()
        except ValueError:
            continue
    return None


def _acquire(path, timeout, name):
    try:
        return acquire_lock(path, timeout=timeout)
    except JournalAtomicError as e:
        if str(e).startswith("timed out after"):
            raise Refused(f"lock_timeout lock={name}")
        raise Refused(f"lock_unusable lock={name} {e.summary}")


@contextlib.contextmanager
def global_lock(paths, timeout=LOCK_TIMEOUT):
    """F/.lock, held for the with block. Refused("lock_order") while this
    process holds a job lock."""
    if _held_jobs:
        raise Refused("lock_order")
    _ensure(paths, paths.fdir)
    fd = _acquire(os.path.join(paths.fdir, ".lock"), timeout, "global")
    _held_global[0] += 1
    try:
        yield
    finally:
        _held_global[0] -= 1
        os.close(fd)


@contextlib.contextmanager
def job_lock(paths, n, timeout=LOCK_TIMEOUT):
    """J/.lock of issue n, held for the with block. A second hold of the same
    job's lock in this process is refused at once (flock locks per open file,
    so it would wait on itself until the timeout)."""
    jdir = job_dir(paths, n)
    if n in _held_jobs:
        raise Refused(f"lock_reentered lock=issue-{n}")
    _ensure(paths, jdir)
    fd = _acquire(os.path.join(jdir, ".lock"), timeout, f"issue-{n}")
    _held_jobs.add(n)
    try:
        yield
    finally:
        _held_jobs.discard(n)
        os.close(fd)


def _need_job_lock(n):
    if n not in _held_jobs:
        raise Refused(f"lock_not_held lock=issue-{n}")


def _jsonable(value):
    """value with every Decimal made the int or float JSON keeps."""
    if isinstance(value, Decimal):
        return ff.as_number(value)
    if isinstance(value, dict):
        return {k: _jsonable(v) for k, v in value.items()}
    if isinstance(value, (list, tuple)):
        return [_jsonable(v) for v in value]
    return value


def _first_error_path(errors):
    return errors[0].split(": ", 1)[0]


def read_job(paths, n):
    """Job n's job.json, validated against the job schema: the dict, an
    Unreadable(folder, reason) with reason invalid_json, schema: <path of
    the first error>, unreadable (a symlink, not a regular file, or a read
    error) or missing (no job.json beside an event log); or None when there
    is no such job (no folder, or a folder with neither file)."""
    jdir = job_dir(paths, n)
    folder = os.path.basename(jdir)
    _check_dir(paths, os.path.dirname(jdir))
    if not os.path.isdir(jdir) or os.path.islink(jdir):
        if os.path.islink(jdir):
            return Unreadable(folder, "unreadable")
        return None
    path = os.path.join(jdir, "job.json")
    if not os.path.lexists(path):
        return Unreadable(folder, "missing") if os.path.lexists(os.path.join(jdir, "events.jsonl")) else None
    try:
        text = _read_with_no_follow(path)
    except (JournalAtomicError, UnicodeDecodeError):
        return Unreadable(folder, "unreadable")
    try:
        job = json.loads(text)
    except ValueError:
        return Unreadable(folder, "invalid_json")
    errors = schema.validate(job, JOB_SCHEMA)
    if errors:
        return Unreadable(folder, "schema: " + _first_error_path(errors))
    return job


def write_job(paths, job):
    """Replace job.json of the job's issue, under J/job.json.lock, after
    validating it. Only while this process holds that job's lock."""
    n = job.get("issue") if isinstance(job, dict) else None
    _issue(n)
    _need_job_lock(n)
    data = _jsonable(job)
    errors = schema.validate(data, JOB_SCHEMA)
    if errors:
        raise Refused(f"job_invalid {errors[0]}")
    jdir = job_dir(paths, n)
    _ensure(paths, jdir)
    try:
        write_json_file(os.path.join(jdir, "job.json"), os.path.join(jdir, "job.json.lock"), data)
    except JournalAtomicError as e:
        raise Refused(f"job_unwritable job=issue-{n} {e.summary}")


def append_event(paths, n, line):
    """Append one line to J/events.jsonl through append_jsonl. The line needs
    type and job; time defaults to now and pass to null. Only while this
    process holds job n's lock."""
    _need_job_lock(_issue(n))
    if not isinstance(line, dict) or not isinstance(line.get("type"), str) or not isinstance(line.get("job"), str):
        raise Refused("event_invalid (needs type and job)")
    data = dict(_jsonable(line))
    data.setdefault("time", ff.utc_now())
    data.setdefault("pass", None)
    jdir = job_dir(paths, n)
    _ensure(paths, jdir)
    try:
        append_jsonl(os.path.join(jdir, "events.jsonl"), data, lock_timeout=LOCK_TIMEOUT)
    except JournalAtomicError as e:
        raise Refused(f"events_unwritable job=issue-{n} {e.summary}")


def store_pending(paths, n, event, args, channel, caller, facts, comment=None, name=None):
    """Write J/pending/<time_ns, 20 digits>-<event>.json, validated against
    the pending_event shape; return its file name. Never replaces a file.
    With name (<20 digits>-<event>.json, the event's own name), that exact
    file is written exclusively, and one already there raises Refused: the
    replacement a StageFails writes beside the record it replaces
    (design-step E-12).
    comment is the {id, author, permission, created_at} of the /flow-factory
    comment an event came from: required on a comment:<id> channel, with
    that id, and refused on any other channel (the schema cannot say so)."""
    if not isinstance(event, str) or not EVENT_NAME.match(event):
        raise Refused(f"event_invalid {event!r}")
    m = COMMENT_CHANNEL.match(channel) if isinstance(channel, str) else None
    if m:
        cid = comment.get("id") if isinstance(comment, dict) else None
        if type(cid) is not int or cid != int(m.group(1)):
            raise Refused(f"pending_invalid {channel} needs its comment object with id {m.group(1)}")
    elif comment is not None:
        raise Refused(f"pending_invalid a comment object on channel {channel!r}")
    record = {"event": event, "args": args, "channel": channel, "caller": caller, "facts": facts,
              "raised_at": ff.utc_now()}
    if comment is not None:
        record["comment"] = comment
    record = _jsonable(record)
    errors = schema.validate(record, DIRECTIVE_SCHEMA, "pending_event")
    if errors:
        raise Refused(f"pending_invalid {errors[0]}")
    pdir = os.path.join(job_dir(paths, n), "pending")
    if name is not None and (not isinstance(name, str) or not PENDING_NAME.match(name)
                             or name[21:-5] != event):
        raise Refused(f"pending_invalid name {name!r}")
    _ensure(paths, pdir)
    given = name
    while True:
        name = given or f"{time.time_ns():020d}-{event}.json"
        try:
            _atomic_write(os.path.join(pdir, name), json.dumps(record, sort_keys=True, indent=2) + "\n",
                          exclusive=True)
            return name
        except TargetExists:
            if given:
                raise Refused(f"pending_exists job=issue-{n} {given}")
            continue
        except JournalAtomicError as e:
            raise Refused(f"pending_unwritable job=issue-{n} {e.summary}")


def pending_events(paths, n):
    """[(file name, record or Unreadable)] of J/pending, oldest first. A file
    whose name is not <20 digits>-<event>.json is not listed."""
    pdir = os.path.join(job_dir(paths, n), "pending")
    _check_dir(paths, pdir)
    if not os.path.isdir(pdir):
        return []
    out = []
    for name in sorted(os.listdir(pdir)):
        if not PENDING_NAME.match(name):
            continue
        try:
            record = json.loads(_read_with_no_follow(os.path.join(pdir, name)))
        except (JournalAtomicError, UnicodeDecodeError):
            out.append((name, Unreadable(name, "unreadable")))
            continue
        except ValueError:
            out.append((name, Unreadable(name, "invalid_json")))
            continue
        errors = schema.validate(record, DIRECTIVE_SCHEMA, "pending_event")
        out.append((name, Unreadable(name, "schema: " + _first_error_path(errors)) if errors else record))
    return out


def drop_pending(paths, n, name):
    """Remove one pending file by its name; a name already gone is fine."""
    if not isinstance(name, str) or not PENDING_NAME.match(name):
        raise Refused(f"pending_name_invalid {name!r}")
    pdir = os.path.join(job_dir(paths, n), "pending")
    _check_dir(paths, pdir)
    try:
        os.unlink(os.path.join(pdir, name))
    except FileNotFoundError:
        pass
    except OSError as e:
        raise Refused(f"pending_unwritable job=issue-{n} {e.strerror or e}")


def _new_state():
    return {"apiVersion": "flow.synapti.ai/v1", "kind": "FlowFactoryState", "last_sync_at": None,
            "env_recheck_at": None, "env_failed_check": None, "paused_until": None, "pass_seq": 0}


def read_state(paths):
    """F/state.json, or a new state when there is none. One that exists but
    cannot be read is refused (state_unreadable), never replaced, so a pause
    it records is not lost."""
    _check_dir(paths, paths.fdir)
    path = os.path.join(paths.fdir, "state.json")
    try:
        text = _read_with_no_follow(path)
    except (JournalAtomicError, UnicodeDecodeError):
        raise Refused("state_unreadable")
    if not text:
        return _new_state()
    try:
        state = json.loads(text)
    except ValueError:
        raise Refused("state_unreadable")
    if not isinstance(state, dict) or state.get("kind") != "FlowFactoryState":
        raise Refused("state_unreadable")
    return state


def write_state(paths, state):
    """Replace F/state.json. Only while this process holds the global lock."""
    if not _held_global[0]:
        raise Refused("lock_not_held lock=global")
    _ensure(paths, paths.fdir)
    try:
        write_json_file(os.path.join(paths.fdir, "state.json"), os.path.join(paths.fdir, "state.json.lock"),
                        _jsonable(state))
    except JournalAtomicError as e:
        raise Refused(f"state_unwritable {e.summary}")


def jobs(paths):
    """[(n, job dict or Unreadable)] for every folder F/jobs/issue-<n>, by n.
    A folder with neither job.json nor events.jsonl is not a job yet and is
    left out."""
    jroot = os.path.join(paths.fdir, "jobs")
    _check_dir(paths, jroot)
    if not os.path.isdir(jroot):
        return []
    found = []
    for name in os.listdir(jroot):
        m = JOB_FOLDER.match(name)
        if m:
            found.append(int(m.group(1)))
    out = []
    for n in sorted(found):
        rec = read_job(paths, n)
        if rec is not None:
            out.append((n, rec))
    return out


# The next step a person takes for each record-level worker refusal (plan B8
# step 3a): (reason, detail) -> the text after "next:".
WORKER_REFUSAL_NEXT = {("sandbox_unchecked", ""): "flow-factory.sh probe --platform",
                       ("sandbox_unchecked", "worker_settings_changed"): "flow-factory.sh probe --platform",
                       ("sandbox_unchecked", "allowed_host"): "fix flow.factory.worker.allowedHosts in the user settings",
                       ("worker_mcp_unchecked", ""): "remove flow.factory.worker.mcpConfig from the user settings",
                       ("worker_token_missing", ""): "set flow.factory.worker.ghTokenKeychainService in the user "
                                                     "settings",
                       ("worker_token_unchecked", ""): "flow-factory.sh probe --environment",
                       ("worker_signing_unavailable", ""): "make commit signing work with no terminal and no SSH "
                                                           "agent, or turn commit.gpgsign off, then flow-factory.sh "
                                                           "probe --platform"}
# The person's global git config keys a worker's own git config copies (plan
# 1c B9): the identity, then the signing keys.
PERSON_GIT_KEYS = ("user.name", "user.email", "user.signingKey", "commit.gpgSign", "tag.gpgSign", "gpg.format",
                   "gpg.program", "gpg.ssh.program", "gpg.ssh.allowedSignersFile")


def person_git_config():
    """{key: value} of the PERSON_GIT_KEYS the person's global git config
    sets (with the files it includes), the last value of each, keys spelt as
    in PERSON_GIT_KEYS; a key written with no value reads "true". None when
    git is missing or cannot read the config (an exit other than 0, or 1 for
    nothing set)."""
    git = ff.which_real("git")
    if not git:
        return None
    pattern = "^(" + "|".join(re.escape(k.lower()) for k in PERSON_GIT_KEYS) + ")$"
    try:
        p = subprocess.run([git, "config", "--global", "--includes", "-z", "--get-regexp", pattern],
                           capture_output=True, timeout=10, cwd="/", stdin=subprocess.DEVNULL,
                           env=ff.without_git_location(dict(os.environ)))
    except (OSError, subprocess.SubprocessError):
        return None
    if p.returncode == 1:
        return {}
    if p.returncode != 0:
        return None
    canon = {k.lower(): k for k in PERSON_GIT_KEYS}
    out = {}
    for item in p.stdout.split(b"\0"):
        key, sep, value = item.partition(b"\n")
        k = canon.get(key.decode("utf-8", "replace").lower())
        if k:
            out[k] = value.decode("utf-8", "replace") if sep else "true"
    return out


def git_true(value):
    """Whether a git config value reads as boolean true."""
    return isinstance(value, str) and value.strip().lower() in ("true", "yes", "on", "1")


def _part_result(probes, pid, name):
    p = probes.get(pid) if isinstance(probes, dict) else None
    parts = p.get("parts") if isinstance(p, dict) and isinstance(p.get("parts"), dict) else {}
    v = parts.get(name)
    return v.get("result") if isinstance(v, dict) and isinstance(v.get("result"), str) else "none"


def signing_refusal(record):
    """The words of a worker_signing_unavailable refusal, or None (plan 1c B9;
    design probes P3 fallback): the person's global config signs commits
    (commit.gpgsign true) while P3's signing part or P16's worker_signing
    part is not go, or the config cannot be read."""
    conf = person_git_config()
    if conf is None:
        return "git_config_unreadable"
    if not git_true(conf.get("commit.gpgSign")):
        return None
    probes = record.get("probes") if isinstance(record, dict) else None
    p3, p16 = _part_result(probes, "P3", "signing"), _part_result(probes, "P16", "worker_signing")
    if p3 == "go" and p16 == "go":
        return None
    return f"commit.gpgsign=true p3_signing={p3} p16_worker_signing={p16}"


def worker_token_unchecked(record):
    """Whether the record shows no token check workers may rely on (plan 1c
    B9): the environment group holds no worker_token_sha256, or P3's
    worker_token part is not go."""
    groups = record.get("groups") if isinstance(record, dict) and isinstance(record.get("groups"), dict) else {}
    env = groups.get("environment") if isinstance(groups.get("environment"), dict) else {}
    keyed = env.get("keyed_on") if isinstance(env.get("keyed_on"), dict) else {}
    probes = record.get("probes") if isinstance(record, dict) else None
    return not keyed.get(ff.WORKER_TOKEN_KEY) or _part_result(probes, "P3", "worker_token") != "go"


# How long the launcher waits for the Keychain read of the worker token.
TOKEN_READ_SECONDS = 10


def read_worker_token(record):
    """(token, None), or (None, (reason, words, next)) for a launch the
    token stops (plan 1c B9 step 3): the Keychain item the setting names is
    empty or unreadable (worker_token_missing), or the token's sha256 prefix
    is not the one P3 checked (worker_token_unchecked). The token is never
    printed, logged or written here."""
    service = ff.token_service(setting)
    if service is None:
        return None, ("worker_token_missing", "", WORKER_REFUSAL_NEXT[("worker_token_missing", "")])
    token, why = ff.read_keychain_token(service, timeout=TOKEN_READ_SECONDS)
    if token is None:
        return None, ("worker_token_missing", f"service={service} {why}",
                      f"put the read-only token in the Keychain item {service}")
    groups = record.get("groups") if isinstance(record, dict) and isinstance(record.get("groups"), dict) else {}
    env = groups.get("environment") if isinstance(groups.get("environment"), dict) else {}
    keyed = env.get("keyed_on") if isinstance(env.get("keyed_on"), dict) else {}
    if ff.token_fingerprint(token) != keyed.get(ff.WORKER_TOKEN_KEY):
        return None, ("worker_token_unchecked", "token_changed", WORKER_REFUSAL_NEXT[("worker_token_unchecked", "")])
    return token, None


def gh_dir(io_dir):
    """The job's gh config folder, <io_dir>/../gh (B3's rule)."""
    return os.path.join(os.path.dirname(io_dir), "gh")


# The worker's temp folder (lead decisions after waves 5-7, B8): Claude Code
# appends /claude-<uid>/ to CLAUDE_CODE_TMPDIR and falls back to the system
# default for a value much over about 30 bytes (the 2.1.330 binary's hint),
# so the folder is short and outside the worker area. The 12 hex are of the
# sha256 of the job's io_dir, which names the area and the issue: the job key
# alone (issue-<n>-j1) is the same in every repository on the machine.
WORKER_TMP_ROOT = "/tmp"
WORKER_TMP_HEX = 12


def worker_tmp_path(io_dir):
    """/tmp/ffj-<12 hex of the sha256 of io_dir>."""
    h = hashlib.sha256(io_dir.encode("utf-8", "surrogateescape")).hexdigest()[:WORKER_TMP_HEX]
    return os.path.join(WORKER_TMP_ROOT, "ffj-" + h)


def make_worker_tmp(io_dir):
    """The job's temp folder, made with mode 0700 when missing and set to
    0700 when it is there; refused, and left as it is, when a link (the
    last name; /tmp itself is a link on macOS), not a folder, or not owned
    by this user: Refused("worker_tmp_refused path=<p> reason=<why>")."""
    path = worker_tmp_path(io_dir)
    try:
        os.mkdir(path, 0o700)
    except FileExistsError:
        pass
    except OSError as e:
        raise Refused(f"worker_tmp_refused path={path} reason=unwritable ({e.strerror})")
    try:
        fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_DIRECTORY)
    except OSError as e:
        try:
            st = os.lstat(path)
            why = "link" if stat.S_ISLNK(st.st_mode) else "not_folder" if not stat.S_ISDIR(st.st_mode) \
                else f"unreadable ({e.strerror})"
        except OSError:
            why = f"unreadable ({e.strerror})"
        raise Refused(f"worker_tmp_refused path={path} reason={why}")
    try:
        st = os.fstat(fd)
        if st.st_uid != os.geteuid():
            raise Refused(f"worker_tmp_refused path={path} reason=not_owned")
        if stat.S_IMODE(st.st_mode) != 0o700:
            os.fchmod(fd, 0o700)
    finally:
        os.close(fd)
    return path


def remove_worker_tmp(job):
    """Remove the job's temp folder when the job ends (lead decisions after
    waves 5-7, B8): a link in its place is unlinked, never followed; a folder
    of this user's is deleted with find -delete, which does not follow the
    links inside it; anything else is left. Errors are ignored."""
    io_dir = job.get("io_dir") if isinstance(job, dict) else None
    if not isinstance(io_dir, str) or not os.path.isabs(io_dir):
        return
    path = worker_tmp_path(io_dir)
    try:
        st = os.lstat(path)
    except OSError:
        return
    try:
        if stat.S_ISLNK(st.st_mode):
            os.unlink(path)
        elif stat.S_ISDIR(st.st_mode) and st.st_uid == os.geteuid():
            subprocess.run(["find", path, "-delete"], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                           stderr=subprocess.DEVNULL, timeout=120, check=False)
    except (OSError, subprocess.SubprocessError):
        pass


def remove_worker_token(job):
    """Remove the read-only token's hosts.yml from the job's gh folder, if
    there is one (unlink: a link is removed, never followed), so the token
    does not outlive the run (plan 1c B9 step 2). Errors are ignored: a
    folder that cannot be read holds no file this could remove."""
    io_dir = job.get("io_dir") if isinstance(job, dict) else None
    if not isinstance(io_dir, str) or not os.path.isabs(io_dir):
        return
    path = os.path.join(gh_dir(io_dir), "hosts.yml")
    try:
        if os.path.lexists(path):
            os.unlink(path)
    except OSError:
        pass


def worker_launch_refusal(record):
    """The record-level reason no worker may launch now, as (reason, words,
    next), or None (plan B8 steps 3, 3a and 7, B9 step 3): P16 or its
    unavailable_refused part not go (sandbox_unchecked); the platform
    group's worker_settings_sha256 missing or not the builder's current
    fingerprint (sandbox_unchecked worker_settings_changed); a
    worker.allowedHosts entry the builder refuses (sandbox_unchecked
    allowed_host=<entry>); worker.mcpConfig set (worker_mcp_unchecked); the
    token setting unset (worker_token_missing); no token fingerprint, or P3's
    worker_token part not go (worker_token_unchecked); the person's config
    signing while signing is not shown to work for workers
    (worker_signing_unavailable).
    words is what goes between the job or directive and "next:". Both
    worker_precheck and the launcher's claim call it."""
    probes = record.get("probes") if isinstance(record, dict) else None
    p16 = probes.get("P16") if isinstance(probes, dict) else None
    parts = p16.get("parts") if isinstance(p16, dict) and isinstance(p16.get("parts"), dict) else {}
    unavailable = parts.get("unavailable_refused")
    if not (isinstance(p16, dict) and p16.get("result") == "go" and isinstance(unavailable, dict)
            and unavailable.get("result") == "go"):
        return "sandbox_unchecked", "", WORKER_REFUSAL_NEXT[("sandbox_unchecked", "")]
    groups = record.get("groups") if isinstance(record.get("groups"), dict) else {}
    platform = groups.get("platform") if isinstance(groups.get("platform"), dict) else {}
    keyed = platform.get("keyed_on") if isinstance(platform.get("keyed_on"), dict) else {}
    if keyed.get(ff.WORKER_SETTINGS_KEY) != ff.worker_settings_fingerprint():
        return ("sandbox_unchecked", "worker_settings_changed",
                WORKER_REFUSAL_NEXT[("sandbox_unchecked", "worker_settings_changed")])
    try:
        ff.worker_sandbox_settings(None, None, setting("flow.factory.worker.allowedHosts"))
    except Refused as e:
        return ("sandbox_unchecked", str(e).split(" ", 1)[1],
                WORKER_REFUSAL_NEXT[("sandbox_unchecked", "allowed_host")])
    mcp = setting("flow.factory.worker.mcpConfig")
    if mcp is not None and not (isinstance(mcp, str) and not mcp.strip()):
        return "worker_mcp_unchecked", "", WORKER_REFUSAL_NEXT[("worker_mcp_unchecked", "")]
    if ff.token_service(setting) is None:
        return "worker_token_missing", "", WORKER_REFUSAL_NEXT[("worker_token_missing", "")]
    if worker_token_unchecked(record):
        return "worker_token_unchecked", "", WORKER_REFUSAL_NEXT[("worker_token_unchecked", "")]
    words = signing_refusal(record)
    if words:
        return "worker_signing_unavailable", words, WORKER_REFUSAL_NEXT[("worker_signing_unavailable", "")]
    return None


def setting(key, default=None):
    """The value of one settings key (dotted, e.g. flow.factory.leaseSeconds)
    from the user's settings, else the plugin's own settings.json, else
    default; read with cascade-resolve.sh --no-repo-settings, so no file in
    the repository can set it and the answer does not depend on the working
    directory. JSON values (numbers as int or float); None when nothing gives
    one. Cached per key and default for the life of the process."""
    if not isinstance(key, str) or not re.match(r"^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z][A-Za-z0-9_]*)*\Z", key):
        raise ValueError(f"setting key {key!r}")
    cache_key = (key, json.dumps(default, sort_keys=True))
    if cache_key in _settings_cache:
        return _settings_cache[cache_key]
    cmd = [os.path.join(ff.BIN_DIR, "cascade-resolve.sh"), "--no-repo-settings", "--compact"]
    if default is not None:
        cmd += ["--default", json.dumps(default)]
    cmd.append("." + key)
    env = dict(os.environ, CLAUDE_PLUGIN_ROOT=ff.PLUGIN_ROOT)
    value = default
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=30, env=env, stdin=subprocess.DEVNULL)
        if p.stderr:
            sys.stderr.write(p.stderr)
        out = p.stdout.strip()
        if p.returncode == 0 and out:
            value = json.loads(out)
    except (OSError, subprocess.SubprocessError, ValueError):
        value = default
    _settings_cache[cache_key] = value
    return value


# Slots and ports (design worktrees_ports_bootstrap_auth L27-L31,
# execution_model L120-L121; decisions "COMPOSE_PROJECT_NAME"). The highest
# slot is 3, since concurrency reads as at most 4; each slot has three ports.
SLOT_NAMES = ("PORT", "FLOW_FACTORY_PORT_BASE", "FLOW_FACTORY_SLOT", "COMPOSE_PROJECT_NAME")
MAX_SLOT = 3
PORTS_PER_SLOT = 3
PORT_BASE_DEFAULT = 5100
PORT_STEP_DEFAULT = 10


def slot_index(job):
    """The slot index job.json records (0 to MAX_SLOT), else None."""
    s = job.get("slot") if isinstance(job, dict) else None
    return s if isinstance(s, int) and not isinstance(s, bool) and 0 <= s <= MAX_SLOT else None


def free_slot(job_list, n):
    """The lowest index no job but n holds, from (number, job) pairs read
    under the global lock: a holder is a job with holds_slot true and a
    recorded index (a holder with none takes one at its next launch)."""
    taken = {slot_index(j) for m, j in job_list
             if m != n and isinstance(j, dict) and j.get("holds_slot") is True}
    s = 0
    while s in taken:
        s += 1
    return s


def port_settings():
    """(base, step) from flow.factory.ports, each bound enforced here
    (schema.json): a base outside 1024-65535 reads as 5100, a step below 3 as
    10; when slot MAX_SLOT's last port would pass 65535 the step reads as 10,
    and when it still would, the base reads as 5100."""
    def whole(v):
        return isinstance(v, int) and not isinstance(v, bool)
    base = setting("flow.factory.ports.base")
    step = setting("flow.factory.ports.step")
    base = base if whole(base) and 1024 <= base <= 65535 else PORT_BASE_DEFAULT
    step = step if whole(step) and step >= PORTS_PER_SLOT else PORT_STEP_DEFAULT

    def top(b, s):
        return b + s * MAX_SLOT + PORTS_PER_SLOT - 1
    if top(base, step) > 65535:
        step = PORT_STEP_DEFAULT
    if top(base, step) > 65535:
        base = PORT_BASE_DEFAULT
    return base, step


def compose_name(repo, main, n):
    """<repo>-issue-<n>: the name part of the owner/name gh uses, else the
    main checkout's folder name; lower case, and each character Compose does
    not take in a project name ([a-z0-9_-], starting with a letter or digit)
    made _."""
    name = repo.rsplit("/", 1)[-1] if repo else os.path.basename(os.path.realpath(main))
    name = re.sub(r"[^a-z0-9_-]", "_", name.lower())
    if not re.match(r"^[a-z0-9]", name):
        name = "r" + name
    return f"{name}-issue-{n}"


def slot_env(job, repo, main):
    """The four slot names for a job's worker, bootstrap or gate
    environment, as strings: PORT and FLOW_FACTORY_PORT_BASE the slot's first
    port (base + step*slot; the next two ports are the slot's too),
    FLOW_FACTORY_SLOT and COMPOSE_PROJECT_NAME. Empty when the job holds no
    slot with an index: the caller then removes the four names, so a value
    the person's environment gives never reaches the job."""
    s = slot_index(job) if isinstance(job, dict) and job.get("holds_slot") is True else None
    if s is None:
        return {}
    base, step = port_settings()
    port = str(base + step * s)
    return {"PORT": port, "FLOW_FACTORY_PORT_BASE": port, "FLOW_FACTORY_SLOT": str(s),
            "COMPOSE_PROJECT_NAME": compose_name(repo, main, job["issue"])}


def usd(value):
    """A dollar amount as a Decimal (through its text, so 4.4 is 4.4, not
    4.4000000000000003552713678800500929355621337890625); None stays None."""
    if value is None or isinstance(value, Decimal):
        return value
    if isinstance(value, bool) or not isinstance(value, (int, float, str)):
        raise ValueError(f"not an amount: {value!r}")
    return Decimal(str(value))


def charge_run(result_event, kind, previous_session_total, limit_usd, allowance_usd):
    """What one run is charged: {"charged_usd", "basis", "total_cost_usd",
    "since_last_usd"}, every amount a Decimal or None.

    kind is the directive's start_mode, fresh or resume. basis is
      since_last        the sum of costUSD over every model in the result's
                        model_usage_since_last_result (every model gives one)
      session_increase  a resumed run without that sum: total_cost_usd less
                        previous_session_total (0 when none), never below 0
      first_total       a fresh run without that sum: total_cost_usd
      limit_plus_turn   no result event, or one with no cost at all:
                        limit_usd + allowance_usd
    A resumed run's total_cost_usd is the whole session's, so it is never
    charged as such (plan R10)."""
    if kind not in ("fresh", "resume"):
        raise ValueError(f"charge_run kind {kind!r}")
    if isinstance(result_event, dict):
        _, total, since = ff.run_costs(result_event)
        total = usd(total)
        if since is not None:
            return {"charged_usd": since, "basis": "since_last", "total_cost_usd": total, "since_last_usd": since}
        if total is not None:
            if kind == "resume":
                charged = max(total - (usd(previous_session_total) or Decimal(0)), Decimal(0))
                return {"charged_usd": charged, "basis": "session_increase", "total_cost_usd": total,
                        "since_last_usd": None}
            return {"charged_usd": total, "basis": "first_total", "total_cost_usd": total, "since_last_usd": None}
    return {"charged_usd": usd(limit_usd) + usd(allowance_usd), "basis": "limit_plus_turn",
            "total_cost_usd": None, "since_last_usd": None}


def launch_limit(stage_budget_usd, stage_spent_usd, allowance_usd):
    """The --max-budget-usd of the stage's next run, or None when there is
    no room for one (stage_budget_exhausted): min(a third of the budget
    rounded down to the cent, budget - spent) - allowance, rounded down to
    the cent, and None when that is 0 or less (amendments.md A.10)."""
    budget, spent, allowance = usd(stage_budget_usd), usd(stage_spent_usd), usd(allowance_usd)
    third = (budget / RUNS_PER_STAGE).quantize(CENT, rounding=ROUND_DOWN)
    limit = (min(third, budget - spent) - allowance).quantize(CENT, rounding=ROUND_DOWN)
    return limit if limit > 0 else None


def stage_budget_line(stage, stage_budget_usd, stage_spent_usd, allowance_usd, reserve=Decimal(0)):
    """The stage_budget_exhausted refusal line: remaining is the most one run
    may use before the allowance, needed the allowance plus the hold reserve
    (hold_reserve), each to the cent; a reserve above 0 is named as
    reserve=<r>, and with none the line is as it was before phase 1c."""
    budget, spent = usd(stage_budget_usd), usd(stage_spent_usd)
    third = (budget / RUNS_PER_STAGE).quantize(CENT, rounding=ROUND_DOWN)
    remaining = min(third, budget - spent).quantize(CENT, rounding=ROUND_DOWN)
    reserve = usd(reserve)
    needed = (usd(allowance_usd) + reserve).quantize(CENT)
    line = f"FACTORY_REFUSED=stage_budget_exhausted stage={stage} remaining={remaining} needed={needed}"
    return line + (f" reserve={reserve.quantize(CENT)}" if reserve > 0 else "")


def ask_hold_polls():
    """flow.factory.askHoldPolls: an int of at least 1, else the default 18."""
    value = setting("flow.factory.askHoldPolls", ASK_HOLD_POLLS)
    return value if isinstance(value, int) and not isinstance(value, bool) and value >= 1 else ASK_HOLD_POLLS


def ask_hold_seconds():
    """flow.factory.askHoldSeconds: an int of at least 1, else the default 1800."""
    value = setting("flow.factory.askHoldSeconds", ASK_HOLD_SECONDS)
    return value if isinstance(value, int) and not isinstance(value, bool) and value >= 1 else ASK_HOLD_SECONDS


def hold_reserve(record):
    """The hold reserve of a worker run (plan 1c B13 step 3, lead decision
    after B20s): askHoldPolls times the per-poll cost P14's facts record as
    per_poll_usd (P14's run's cost over its turns), rounded up to the cent.
    0 when the record is not a mapping, P14's result is not go, or its facts
    have no per_poll_usd of at least 0. The launcher's claim, next's
    worker_precheck and status all call this one function."""
    probes = record.get("probes") if isinstance(record, dict) else None
    entry = probes.get("P14") if isinstance(probes, dict) else None
    if not isinstance(entry, dict) or entry.get("result") != "go":
        return Decimal(0)
    facts = entry.get("facts") if isinstance(entry.get("facts"), dict) else {}
    per_poll = facts.get("per_poll_usd")
    if isinstance(per_poll, bool) or not isinstance(per_poll, (int, float)) or per_poll < 0:
        return Decimal(0)
    return (usd(per_poll) * ask_hold_polls()).quantize(CENT, rounding=ROUND_UP)


def clone_changed_line(key, worktree, jdir, f, k):
    """The CLONE_CONFIG_CHANGED status line, with the step that undoes the
    change: a config file is restored from the prepare copy; a commondir
    file is removed; a .git that is not a real folder is replaced by one. The
    one line next and status both print."""
    if f == "commondir":
        step = f"remove {worktree}/.git/commondir"
    elif f == ".git":
        step = f"make {worktree}/.git a real folder again (it is a symlink or a file)"
    else:
        step = f"restore {worktree}/.git/{f} from {jdir}/clone-config/{f}"
    return f"CLONE_CONFIG_CHANGED job={key} file={f} key={k} next: {step}"


def worker_budget_paused(key, stage, budget, job, reserve=Decimal(0)):
    """The PAUSED status line when a worker launch of stage would only be
    refused for its budget, or None: stage_budget_unset when budget (the
    stage's maxBudgetUsd setting) is missing or not positive, which launch
    refuses; stage_budget_exhausted when launch_limit leaves no room for the
    allowance plus reserve (hold_reserve). The one rule next's
    worker_precheck and status both print."""
    if isinstance(budget, bool) or not isinstance(budget, (int, float)) or budget <= 0:
        return (f"PAUSED stage_budget_unset job={key} stage={stage} next: set "
                f"flow.factory.worker.stages.{stage}.maxBudgetUsd to a positive amount")
    spent = (job.get("cost") or {}).get("stage_usd", {}).get(stage, 0)
    if launch_limit(budget, spent, turn_allowance(job) + usd(reserve)) is None:
        return (f"PAUSED stage_budget_exhausted job={key} stage={stage} next: raise "
                f"flow.factory.worker.stages.{stage}.maxBudgetUsd or cancel the job")
    return None


def usd_arg(limit):
    """A limit as the --max-budget-usd argument: 0.50 -> 0.5, 6.16 -> 6.16."""
    return format(usd(limit).normalize(), "f")


def turn_allowance(job):
    """How far one run may pass its limit: twice the dearest single turn seen
    in the job so far, at least $0.50 (amendments.md A.7), rounded up to the
    cent, so the rounding only ever makes the next limit smaller."""
    cost = job.get("cost") if isinstance(job, dict) else None
    dearest = cost.get("dearest_turn_usd") if isinstance(cost, dict) else None
    dearest = usd(dearest) if dearest is not None else Decimal(0)
    return max(MIN_ALLOWANCE, 2 * dearest).quantize(CENT, rounding=ROUND_UP)


def dearest_turn(stream_path):
    """The largest single main-thread assistant turn's cost in a run's
    stream-json, priced from the run's model (the init event's) with
    MODEL_PRICES. Decimal 0 when the stream has no assistant turn (decided
    before the model is looked up); None when a turn has no usage or the
    model has no price."""
    events = ff.read_jsonl(stream_path)
    usages = ff.turn_usages(events)
    if not usages:
        return Decimal(0)
    prices = ff.MODEL_PRICES.get(ff.run_model(events))
    if prices is None:
        return None
    dearest = Decimal(0)
    for u in usages:
        cost = ff.price_usage(u, prices)
        if cost is None:
            return None
        dearest = max(dearest, cost)
    return dearest
