"""[flow] The interactive executor's records (plan 1c B11; design
interactive_executor L20 "Presence", person_channels L38).

A session is its nearest ancestor process whose program's name is exactly
`claude`, identified by that pid and its start time (the caller module's
2.4 form). No environment variable is read to find it: any variable can be
set by the caller, and CLAUDE_SESSION_ID is not in a Claude Code Bash
tool's environment.

The session's mode record
  <sessions_root>/flow-factory/sessions/modes/<claude pid>-<k>.json
is written by flow's PreToolUse hook (hooks/scripts/lib/tier-factory.sh,
_tf_mode_write) on each next, wait, runner start and person subcommand call
of a session, from the hook payload: claude_pid, claude_start, session_id,
permission_mode, at, and command (the subcommand and its arguments) when
tier-gate asked the person about the call. <k> is the first 12 hex digits
of the sha256 of the start text. <sessions_root> is the probe record's
top-level sessions_root, never this process's XDG_STATE_HOME or HOME, which
a session command can move for one call. The engine is the folder's one
other writer: it clears command once an asked call has used the record.

The heartbeat F/executors/interactive.json (heartbeat_at, claude_pid,
claude_start, session_id, permission_mode, p9, p14) is written by
`next --executor interactive` (and `wait`) and read by presence.

API:
  claude_ancestor() -> (pid, start) or None
  record_key(start) -> str
  modes_dir(paths) -> str or None
  own_session(paths, command=None) -> dict or None
  write_heartbeat(paths) -> dict or None
  presence(paths, now) -> dict or None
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

import calendar
import hashlib
import json
import subprocess
import time

import _flow_factory as ff
import _flow_factory_caller as fcaller
import _flow_factory_jobs as jobs
from _journal_atomic import JournalAtomicError, _atomic_write

# own_session's windows (plan B11; both Inferred): a record for a call
# tier-gate did not ask about must be written at most CALL_WINDOW seconds
# before the calling engine process started; one for an asked call, whose
# command starts only after the person answers, at most ASK_WINDOW. ps
# start times have one-second steps, so each allows SLACK more.
CALL_WINDOW = 10
ASK_WINDOW = 900
SLACK = 1
RECORD_CAP = 64 * 1024
PRESENCE_DEFAULT = 300


def claude_ancestor():
    """(pid, start) of the nearest ancestor (this process excluded) whose
    command's program is named exactly claude, or None, also when the
    ancestry cannot be read."""
    try:
        anc = fcaller.ancestry()
    except fcaller.AncestryUnreadable:
        return None
    for pid, _ppid, start, command in anc[1:]:
        if os.path.basename(command.split(" ", 1)[0]) == "claude":
            return pid, start
    return None


def record_key(start):
    return hashlib.sha256(start.encode("utf-8", "surrogateescape")).hexdigest()[:12]


def modes_dir(paths):
    """<sessions_root>/flow-factory/sessions/modes from the probe record, or
    None when the record cannot be read or holds no absolute sessions_root."""
    try:
        record = ff.read_record(os.path.join(paths.fdir, "probes.json"))
    except ff.Refused:
        return None
    root = record.get("sessions_root")
    if not isinstance(root, str) or not os.path.isabs(root):
        return None
    return os.path.join(root, "flow-factory", "sessions", "modes")


def _epoch_utc(text):
    """Seconds since the epoch of a %Y-%m-%dT%H:%M:%SZ time, or None."""
    if not isinstance(text, str):
        return None
    try:
        return calendar.timegm(time.strptime(text, "%Y-%m-%dT%H:%M:%SZ"))
    except ValueError:
        return None


def _start_epoch(pid):
    """The start of pid in seconds since the epoch, read with ps under
    LC_ALL=C and TZ=UTC0 so no time zone of this process enters it; None
    when ps cannot read it."""
    try:
        r = subprocess.run(["/bin/ps", "-o", "lstart=", "-p", str(pid)], env={"LC_ALL": "C", "TZ": "UTC0"},
                           stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                           timeout=fcaller.PS_TIMEOUT, check=False)
    except (OSError, subprocess.SubprocessError, ValueError):
        return None
    text = r.stdout.decode("utf-8", "surrogateescape").strip()
    if r.returncode != 0 or not text:
        return None
    try:
        return calendar.timegm(time.strptime(text, "%a %b %d %H:%M:%S %Y"))
    except ValueError:
        return None


def _read_json(path):
    """The JSON object at path, read only as a regular file that is not a
    link and at most RECORD_CAP bytes, or None."""
    try:
        data = jobs.read_worker_file(path, RECORD_CAP)
    except jobs.Refused:
        return None
    try:
        value = json.loads(data.decode("utf-8"))
    except (UnicodeDecodeError, ValueError):
        return None
    return value if isinstance(value, dict) else None


def own_session(paths, command=None):
    """The caller's session mode record, or None (mode unknown).

    The record is the file the caller's claude ancestor names, and counts
    only when its own claude_pid and claude_start are that ancestor's. With
    command None (next, wait, answer --choice) its at must be at most
    CALL_WINDOW seconds before this process started; a later at is taken.
    With command, the caller's subcommand and arguments as one string (a
    call tier-gate asked the person about), the record's command must equal
    it and its at be at most ASK_WINDOW seconds before this process started;
    the record is then rewritten without command, so one approval serves one
    call, and a record that cannot be rewritten gives None."""
    anc = claude_ancestor()
    if anc is None:
        return None
    folder = modes_dir(paths)
    if folder is None:
        return None
    pid, start = anc
    path = os.path.join(folder, "%d-%s.json" % (pid, record_key(start)))
    rec = _read_json(path)
    if rec is None or rec.get("claude_pid") != pid or rec.get("claude_start") != start:
        return None
    at = _epoch_utc(rec.get("at"))
    me = _start_epoch(os.getpid())
    if at is None or me is None:
        return None
    if command is None:
        return rec if me - at <= CALL_WINDOW + SLACK else None
    if rec.get("command") != command or me - at > ASK_WINDOW + SLACK:
        return None
    cleared = {k: v for k, v in rec.items() if k != "command"}
    try:
        _atomic_write(path, json.dumps(cleared, sort_keys=True) + "\n")
    except JournalAtomicError:
        return None
    return rec


def _lease_child(paths, pid, start):
    """Whether (pid, start) is the claude child of a live lease of this
    factory."""
    for lease in fcaller.live_leases(paths.fdir):
        child, child_start = lease.get("child_pid"), lease.get("child_start")
        if child == pid and (child_start == start or child_start is None):
            return True
    return False


def _probe_result(record, probe):
    entry = (record.get("probes") or {}).get(probe) if isinstance(record.get("probes"), dict) else None
    return entry.get("result") if isinstance(entry, dict) else None


def heartbeat_path(paths):
    return os.path.join(paths.fdir, "executors", "interactive.json")


def write_heartbeat(paths):
    """Write F/executors/interactive.json for the caller's session and return
    it; None, writing nothing, when the caller has no claude ancestor, when
    that ancestor is a live lease's child (a worker never registers as the
    executor), or when the record cannot be written. permission_mode and
    session_id come from the session's own mode record (own_session);
    without one the mode is unknown."""
    anc = claude_ancestor()
    if anc is None:
        return None
    pid, start = anc
    if _lease_child(paths, pid, start):
        return None
    rec = own_session(paths) or {}
    try:
        record = ff.read_record(os.path.join(paths.fdir, "probes.json"))
    except ff.Refused:
        record = {}
    mode = rec.get("permission_mode")
    hb = {"heartbeat_at": ff.utc_now(), "claude_pid": pid, "claude_start": start,
          "session_id": rec.get("session_id"),
          "permission_mode": mode if isinstance(mode, str) and mode else "unknown",
          "p9": _probe_result(record, "P9"), "p14": _probe_result(record, "P14")}
    folder = os.path.dirname(heartbeat_path(paths))
    try:
        if os.path.islink(folder):
            return None
        if not os.path.isdir(folder):
            os.mkdir(folder, 0o700)
        _atomic_write(heartbeat_path(paths), json.dumps(hb, sort_keys=True, indent=2) + "\n")
    except (OSError, JournalAtomicError):
        return None
    return hb


def _presence_timeout():
    value = jobs.setting("flow.factory.presenceTimeoutSeconds", PRESENCE_DEFAULT)
    if isinstance(value, bool) or not isinstance(value, int) or value < 1:
        return PRESENCE_DEFAULT
    return value


def presence(paths, now):
    """The heartbeat record while it shows a present interactive executor,
    else None: its claude pid runs with the recorded start, its program is
    named claude, it is no live lease's child, and heartbeat_at is younger
    than flow.factory.presenceTimeoutSeconds (300) at now."""
    path = heartbeat_path(paths)
    if os.path.islink(os.path.dirname(path)):
        return None
    hb = _read_json(path)
    if hb is None:
        return None
    pid, start = hb.get("claude_pid"), hb.get("claude_start")
    if not fcaller._alive(pid, start):
        return None
    try:
        anc = fcaller.ancestry(pid)
    except fcaller.AncestryUnreadable:
        return None
    if not anc or os.path.basename(anc[0][3].split(" ", 1)[0]) != "claude":
        return None
    if _lease_child(paths, pid, start):
        return None
    at = _epoch_utc(hb.get("heartbeat_at"))
    if at is None or now - at >= _presence_timeout():
        return None
    return hb
