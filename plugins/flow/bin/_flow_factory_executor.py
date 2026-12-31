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
  cmd_wait(argv) -> exit status (`flow-factory.sh wait`, plan 1c B16)

wait --max-seconds <n> (design interactive_executor L12, L20) writes the
heartbeat, takes a snapshot, prints `WAIT_STARTED max_seconds=<n>`, then
looks again every WAIT_POLL seconds (and refreshes the heartbeat every
HEARTBEAT_EVERY seconds) until something `next` would act on appears, which
it names in one line, `WOKE <source> <name>=<value>...`, or until n seconds
have passed, `WAIT_TIMEOUT max_seconds=<n>`; exit 0 either way, 2 on a usage
error (line names and the poll Inferred). The sources, each compared with
the snapshot taken at the start:
  directive_result  the current directive of a job gains its result file
  job_changed       a job appears, or its state, directive, pending events
                    or pending-report file change (a person's command, or
                    another executor's pass)
  question          a blocking open question of the job's issue in a job's
                    clone store has no hold record yet (the B13 scan, read
                    only; `next`'s scan writes the record, so a question it
                    has seen does not wake again; this one is not compared
                    with the snapshot)
  lease_stale       a lease that was live and fresh (not revoked, launcher
                    running, heartbeat younger than leaseSeconds) no longer is
  base_moved        refs/remotes/origin/<base> of a job's base, in the main
                    checkout, names another commit
  github_change     at a due sync (state.json's last_sync_at, and at most
                    once per syncIntervalSeconds of wait's own), the sync's
                    reads made read only (Pass.sync(read_only=True): no job
                    created, nothing written): a job's sync fingerprint,
                    with the issue digest computed in memory from those
                    reads, differs from the job's baseline. The baseline is
                    job.json's sync_seen where next rewrites it (a string,
                    and the job's state reads no fact github_change would
                    be Blocked on), so a change recorded after the
                    session's last next and before wait started wakes it;
                    elsewhere (in 1c waiting_operator, needs_human and the
                    states whose github_change reads a later phase's fact,
                    where next never writes sync_seen, so a compare with it
                    would wake every call) it is the fingerprint of wait's
                    own first read. That first read is made at the start
                    whether or not a sync is due, so a change that lands
                    before the first due sync still wakes it; a start read
                    made before a sync is due only takes the baselines,
                    wakes on nothing and does not count against the
                    interval, so the first due read is made when next's own
                    sync would be (waking before it would wake every call
                    until then, since next acts only at its due sync). The
                    start read is one more set of GitHub reads per call
  pr_change         a PR read gives a change not yet in the job's
                    pending_changes
  issue_labelled    a labelled open issue for which creation row 1 wins
wait writes nothing but the heartbeat (and, through the engine's git, F/git).
Inside a sandboxed Bash (_flow_factory_caller.sandbox_sign) wait, like next,
prints FACTORY_REFUSED=session_sandboxed sign=<variable> next: <the fix>,
exit 5, before the heartbeat and any GitHub read (decisions O5; plan 1c B18).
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
import re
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


# ---------------------------------------------------------------- wait

# wait's poll and heartbeat intervals (plan 1c B16: the heartbeat every 60 s,
# design interactive_executor L20; the poll Inferred).
WAIT_POLL = 2
HEARTBEAT_EVERY = 60


def _wait_usage(message):
    sys.stderr.write(f"flow-factory.sh wait: {message}\n")
    return 2


def _whole(value, default, minimum):
    if isinstance(value, bool) or not isinstance(value, int) or value < minimum:
        return default
    return value


class _Waiter:
    """wait's snapshot and its compares (see the module doc)."""

    def __init__(self, paths):
        import _flow_factory_next as fnext
        import _flow_factory_questions as fquestions
        self.paths = paths
        self.fnext = fnext
        self.fquestions = fquestions
        self.pass_ = fnext.Pass(paths, "interactive", time.time())
        self.table = self.pass_.table
        self.fingerprints = {}
        self.last_read = None
        # The ready jobs with a PR whose marker read at the start read failed
        # or was left for the time budget (#359 design-step F-24): each takes,
        # at its first later read with a fingerprint, the baseline a start
        # read would have taken.
        self.marker_gap = set()

    # local state ---------------------------------------------------------
    def _jobs(self):
        out = {}
        for n, job in jobs.jobs(self.paths):
            if not isinstance(job, dict):
                out[n] = ("unreadable",)
                continue
            jdir = jobs.job_dir(self.paths, n)
            pdir = os.path.join(jdir, "pending")
            pending = ()
            if not self.fnext._linked_dir(pdir) and os.path.isdir(pdir):
                try:
                    pending = tuple(sorted(x for x in os.listdir(pdir) if jobs.PENDING_NAME.match(x)))
                except OSError:
                    pending = ("unlisted",)
            did = job.get("directive")
            result = bool(did) and self.fnext._result_present(self.paths, n, did)
            ddir = os.path.join(jdir, "directives")
            report = bool(did) and not self.fnext._linked_dir(ddir) and \
                os.path.lexists(os.path.join(ddir, f"{did}.pending-report.jsonl"))
            out[n] = (job.get("key"), job.get("state"), did, result, pending, report)
        return out

    def _leases(self):
        """The paths of the live, fresh leases of the factory's own job
        folders (links are not read through, as _live_lease_found)."""
        out = set()
        lease_seconds = _whole(jobs.setting("flow.factory.leaseSeconds", 180), 180, 1)
        jroot = os.path.join(self.paths.fdir, "jobs")
        if self.fnext._linked_dir(jroot):
            return out
        try:
            folders = sorted(os.listdir(jroot))
        except OSError:
            return out
        now = time.time()
        for name in folders:
            ddir = os.path.join(jroot, name, "directives")
            if self.fnext._linked_dir(os.path.join(jroot, name)) or self.fnext._linked_dir(ddir):
                continue
            try:
                files = sorted(os.listdir(ddir))
            except OSError:
                continue
            for x in files:
                if not x.endswith(".lease.json"):
                    continue
                path = os.path.join(ddir, x)
                lease = self.fnext._read_json(path)
                if not isinstance(lease, dict) or lease.get("revoked_at") is not None:
                    continue
                beat = jobs.epoch(lease.get("heartbeat_at"))
                if beat is None or now - beat >= lease_seconds:
                    continue
                if fcaller._alive(lease.get("launcher_pid"), lease.get("launcher_start")):
                    out.add(path)
        return out

    def _bases(self, job_list):
        import _flow_factory_git as fgit
        out = {}
        for _n, job in job_list:
            if not isinstance(job, dict) or self.table.kind(job.get("state")) == "terminal":
                continue
            base = job.get("base")
            if not fgit.branch_ok(base) or base in out:
                continue
            ref = f"refs/remotes/origin/{base}"
            try:
                rc, out_text, _err = fgit.git(self.paths.fdir, ["rev-parse", "--verify", "-q", ref + "^{commit}"],
                                              self.paths.main, timeout=30)
            except fgit.GitFailed:
                rc, out_text = None, ""
            out[base] = out_text.strip() if rc == 0 else None
        return out

    def local(self):
        job_list = jobs.jobs(self.paths)
        return {"jobs": self._jobs(), "leases": self._leases(), "bases": self._bases(job_list)}

    def compare_local(self, start, now):
        for n, rec in sorted(now["jobs"].items()):
            old = start["jobs"].get(n)
            if old == rec:
                continue
            key = rec[0] if len(rec) > 1 else f"issue-{n}"
            if old is not None and len(old) > 1 and len(rec) > 1 and old[2] == rec[2] and rec[3] and not old[3]:
                return f"WOKE directive_result job={key} directive={rec[2]}"
            return f"WOKE job_changed job={key}"
        for path in sorted(start["leases"] - now["leases"]):
            return f"WOKE lease_stale directive={os.path.basename(path)[:-len('.lease.json')]}"
        for base, sha in sorted(start["bases"].items()):
            if base in now["bases"] and now["bases"][base] != sha:
                return f"WOKE base_moved ref=refs/remotes/origin/{base}"
        return None

    # questions ---------------------------------------------------------------
    def questions(self):
        occurs = self.table.events.get("question_stored", {}).get("occurs_in", [])
        for n, job in jobs.jobs(self.paths):
            if not isinstance(job, dict) or job.get("state") not in occurs:
                continue
            wt = job.get("worktree")
            if not (isinstance(wt, str) and os.path.isdir(wt) and not os.path.islink(wt)):
                continue
            try:
                found = self.fquestions.scan(self.paths, job).questions
            except Exception:
                continue
            for q in found:
                qid = q.get("id")
                if isinstance(qid, str) and not os.path.lexists(
                        os.path.join(jobs.job_dir(self.paths, n), "questions", qid + ".json")):
                    return f"WOKE question job={job.get('key')} qid={qid}"
        return None

    # GitHub ------------------------------------------------------------------
    def github(self, start=False):
        """The read-only sync when one is due; a WOKE line or None. At the
        start (start) the reads are made even when no sync is due, and then
        only take each job's baseline (its sync_seen where next rewrites
        it, else this read's fingerprint): next acts on a GitHub change, a
        PR change or a labelled issue only at its own due sync, so waking on
        them before it would wake every call until then."""
        now = time.time()
        try:
            state = jobs.read_state(self.paths)
        except ff.Refused:
            return None
        interval = _whole(jobs.setting("flow.factory.syncIntervalSeconds", 60), 60, 0)
        last = jobs.epoch(state.get("last_sync_at"))
        due = last is None or now - last >= interval
        if not due and not start:
            return None
        if due and self.last_read is not None and now - self.last_read < max(interval, WAIT_POLL):
            return None
        if due:
            self.last_read = now
        p = self.fnext.Pass(self.paths, "interactive", now)
        p.scanned = jobs.jobs(self.paths)
        p.sync_due = True
        p.sync(read_only=True)
        for n in (p.wake_issues if due else ()):
            return f"WOKE issue_labelled issue={n}"
        occurs = self.table.events.get("github_change", {}).get("occurs_in", [])
        for n, job in p.scanned:
            if not isinstance(job, dict) or self.table.kind(job.get("state")) == "terminal":
                continue
            fresh = [f for f in p.fresh_changes.get(n) or [] if f not in (job.get("pending_changes") or [])]
            if fresh and due:
                return f"WOKE pr_change job={job.get('key')} change={fresh[0]}"
            if job.get("state") not in occurs:
                continue
            jp = self.fnext.JobPass(p, n, job, holds=0, open_jobs=0)
            entry = p.issue_sync.get(n)
            if entry is None:
                continue
            ident = (n, job.get("key"))
            if job.get("state") == "ready" and self.fnext._pos_pr(job.get("pr")) and not p.markers_read(n):
                # A marker or trust read that failed or was not made gives
                # no fingerprint, so a lasting failure never wakes wait.
                if start:
                    self.marker_gap.add(ident)
                continue
            try:
                fp = jp.sync_fingerprint(digest=jp.issue_set_data(entry["snapshot"])["digest"])
            except (ff.Refused, ValueError, KeyError, self.fnext.FactFailed):
                continue
            if fp is None:
                continue
            if ident not in self.fingerprints:
                base = fp
                if (start or ident in self.marker_gap) and isinstance(job.get("sync_seen"), str) \
                        and self._sync_seen_kept(job):
                    base = job["sync_seen"]
                self.marker_gap.discard(ident)
                self.fingerprints[ident] = base
            if due and fp != self.fingerprints[ident]:
                return f"WOKE github_change job={job.get('key')}"
        return None

    def _sync_seen_kept(self, job):
        """Whether next rewrites the job's sync_seen at its sync: its state's
        github_change reads no fact it would be Blocked on (an unbuilt fact
        the seam, when there is one, does not give), so the event is
        evaluated and sync_seen stored on applied or nomove (the github_change
        raise rule)."""
        import _flow_factory_table as ftable
        seam = ftable.current_seam()
        for f in ftable.facts_read(self.table, job.get("state"), "github_change"):
            if ftable.PROVIDERS[f].kind == "unbuilt" and (
                    seam is None or ftable._seam_unbuilt(seam, job.get("key"), f) is None):
                return False
        return True


def cmd_wait(argv):
    # Inside a sandboxed Bash, before the heartbeat and the sync's GitHub
    # reads, the same line as next's (decisions O5; plan 1c B18 step 1).
    line = fcaller.sandboxed_refusal()
    if line:
        raise ff.Refused(line)
    max_seconds = None
    args = list(argv)
    while args:
        a = args.pop(0)
        if a == "--max-seconds" and args:
            value = args.pop(0)
        elif a.startswith("--max-seconds="):
            value = a.split("=", 1)[1]
        else:
            return _wait_usage(f"unknown argument {a} (takes --max-seconds <n>)")
        # ASCII digits only: str.isdigit and str.isdecimal also accept
        # other scripts' digits ("²", which int() refuses; "١", which it
        # reads as 1).
        if not re.fullmatch(r"[0-9]+", value) or int(value) < 1:
            return _wait_usage(f"--max-seconds takes a whole number of seconds of at least 1, not {value!r}")
        max_seconds = int(value)
    if max_seconds is None:
        return _wait_usage("--max-seconds <n> is required")
    begun = time.monotonic()
    paths = jobs.resolve()
    write_heartbeat(paths)
    beat = time.monotonic()
    w = _Waiter(paths)
    start = w.local()
    line = w.questions() or w.github(start=True)
    print(f"WAIT_STARTED max_seconds={max_seconds}", flush=True)
    while line is None:
        left = max_seconds - (time.monotonic() - begun)
        if left <= 0:
            print(f"WAIT_TIMEOUT max_seconds={max_seconds}", flush=True)
            return 0
        time.sleep(min(WAIT_POLL, left))
        if time.monotonic() - beat >= HEARTBEAT_EVERY:
            write_heartbeat(paths)
            beat = time.monotonic()
        line = w.compare_local(start, w.local()) or w.questions() or w.github()
    print(line, flush=True)
    return 0
