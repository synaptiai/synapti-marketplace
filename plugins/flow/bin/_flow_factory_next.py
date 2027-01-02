"""[flow] The factory's `next` pass (plan 1a T11): sync with GitHub, apply
every job's stored events in the table's order, check the leases, and start
the launches that are due.

  cmd_next(argv)   `flow-factory.sh next --executor interactive|headless`

One pass, within flow.factory.nextBudgetSeconds. Before each step and each
job it compares the time left with MIN_LEFT seconds, and when less is left it
starts nothing more and prints its output.

Phase A (global lock): state.json pass_seq + 1, the job scan, the slot
counts, and whether the sync and the environment re-run are due.

Sync: the real gh, every call bounded by the time left. A job with a PR is
read with `gh api repos/<o>/<r>/pulls/<pr>`; a merge, a close or a head the
factory did not push adds its fact name to job.json pending_changes. The
creation scan reads the labelled open issues and asks the table's creation
row; a job it creates waits for the next pass. A call that times out or
exits non-zero gives no facts and leaves last_sync_at unchanged.

Environment re-run (_flow_factory_staleness.environment_recheck) when due.
While it fails, no launch_due is raised for any job.

Phase B (each job under its job lock): the events, in the table's
event_order: pass_first's github_change, the stored person events,
github_change while pending_changes is not empty, judge results, stage
results, the shell's pending-report lines (only from the lease's own
launcher), lease expiry, worker_parked and question_stored, sync_tick. A job
whose state changed ignores its later events of the pass; their files stay.

Phase C (global lock, then the job lock): launch_due for every job in a
state a worker, judge or directive runs, with no open directive, unless the
pass is paused (usage limit) or the environment re-run failed. A launching
row allocates the slot, creates the directive and sets job.directive under
both locks, so a second `next` sees it; the launcher
(`flow-factory.sh launch <id>`) is started after the locks are released.

Output: {"status": ...} JSON lines, then the person items for the
interactive executor (plan 1c B15: `ask <qid>` and the fenced question,
`confirm <intent>` and the confirm-notice block, or for a held push the
confirm-push-notice block, or `run in a terminal:
flow-factory.sh confirm <intent>`), then one of wait, idle or done. Exit 0,
or 3 when the table refused a move in the pass. Inside a sandboxed Bash
(_flow_factory_caller.sandbox_sign) next prints only
FACTORY_REFUSED=session_sandboxed sign=<variable> next: <the fix>, exit 5,
before any GitHub call or launch (decisions O5; plan 1c B18).

The facts 1a computes come from this module (Context.built): probes_stale,
clone_config_changed and tree_dirty (in that order: tree_dirty is not run
and reads false when the clone's config changed, it holds a nested
repository, or HEAD's tree names a path that is not valid UTF-8),
attempts_exhausted, slot_free, slot_available,
orphan_group_alive, group_gone, unvouched_session_action and the sync's
pr_* facts. A pr_* fact other than pr_exists reads true while its name is in
job.json pending_changes, so a pass whose gh call failed reads the last
change the sync saw, not "false".

Every change the pass makes to job.json orphan_groups, snapshots or
pending_changes writes an events.jsonl line in the same job-lock hold, so
`rebuild` restores the field from the log. Each line carries the field's
whole new list, and the last line of a type gives the value:
  {"type":"orphan_group","directive":…,"pgid":…,"start":…,"stage":…,
   "recorded_at":…,"orphan_groups":[…]}        a group not confirmed gone
  {"type":"snapshot","ref":…,"k":…,"reason":…,"at":…,"snapshots":[…]}
  {"type":"pending_changes","added":[…],"pending_changes":[…]}
                                                the sync's new changes
A row that clears a pending change writes no such line: rebuild replays that
clear from the row's transition line, as apply() does.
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

import hashlib
import json
import re
import signal
import subprocess
import time
import uuid
from datetime import UTC, datetime
from urllib.parse import quote

_BIN_DIR = os.path.dirname(os.path.realpath(__file__))
if _BIN_DIR not in sys.path:
    sys.path.append(_BIN_DIR)

import _flow_factory as ff
from _flow_factory import Refused
import _flow_factory_jobs as jobs
import _flow_factory_schema as schema
import _flow_factory_git as fgit
import _flow_factory_caller as fcaller
import _flow_factory_executor as fexec
import _flow_factory_questions as fquestions
import _flow_factory_staleness as staleness
import _flow_factory_issue as fissue
import _flow_factory_text as ftext
import _flow_factory_tiers as ftiers
import _flow_factory_github as fgithub
import _flow_factory_intake as fintake
import _flow_factory_spec as fspec
import _flow_factory_markers as fmarkers
import _flow_factory_categories as fcat
# Through the module, never a from-import: the test entry point wraps
# choose and choose_creation on the module.
import _flow_factory_table as ftable
from _journal_atomic import JournalAtomicError, _atomic_write, _read_with_no_follow

PROG = "flow-factory.sh next"
# The prepare failure kinds a retry cannot change (T:facts.failure_needs_person:
# bootstrap failed, a copy entry was refused, the tree is dirty), as
# bin/_flow_factory_prepare.py writes them in terminal_reason.
PREPARE_PERSON_KINDS = ("bootstrap_failed", "copy_refused", "tree_dirty")
MIN_LEFT = 2.0
# The rows after which a worker stage may resume its session (row 66b's
# launch effect; T11 Phase C step 3).
RESUME_ROWS = ("39", "39l", "44", "44r")
# The rows whose relaunch follows a snapshot of the tree (39d, 39ld).
SNAPSHOT_ROWS = ("39d", "39ld")
PERSON_EVENTS_PREFIX = "person_"
STAGE_EVENTS = ("stage_succeeded", "stage_failed")
PENDING_LATE_EVENTS = ("worker_parked", "question_stored")
CLONE_FACTS = ("clone_config_changed", "tree_dirty")
# The seam's bodies outcomes (plan 2.11 kind 4): (result outcome, result
# event, pending event).
BODY_OUTCOMES = {
    "succeeded": ("completed", "stage_succeeded", "stage_succeeded"),
    "failed": ("error", "stage_failed", "stage_failed"),
    "judge_accept": ("completed", None, "judge_accept"),
    "judge_reject": ("completed", None, "judge_reject"),
    "judge_needs_info": ("completed", None, "judge_needs_info"),
    "judge_approve": ("completed", None, "judge_approve"),
    "judge_escalate": ("completed", None, "judge_escalate"),
}
DEFAULT_TIMEOUT_SECONDS = 1800
# The prepare directive's timeout for each bootstrap command (plan 1c B7
# step 1; value Inferred: no settings key, design-step "Does not add"). The
# launcher runs prepare in another interpreter, so the value travels in the
# directive's timeout_seconds; the test entry point E sets this constant
# (fixture key timeouts.bootstrap_seconds).
BOOTSTRAP_TIMEOUT_SECONDS = 1800
# The gate directive's run limit when gate.timeoutSeconds is unset
# (design-step E-09; user answers q-20261215T115826Z-dad495 and
# q-20261215T144122Z-7e045c): four times the 1,800 s a bootstrap command or a
# worker stage gets. With gate.timeoutSeconds set, the limit is n x that
# value + GATE_RUN_MARGIN_SECONDS for n commands, with no cap. The test entry
# point E sets this constant (fixture key timeouts.gate_run_seconds); it is
# read when the directive is made.
GATE_RUN_SECONDS = 7200
# What a gate run does besides its commands: the fetches, the checks and the
# risk check's 300 s (launch.py RISK_CHECK_SECONDS).
GATE_RUN_MARGIN_SECONDS = 600
# The most changed paths row 23b's notice lists (design-step E-11).
GATE_NOTICE_FILES = 50
# The 1b caller handlers next runs in JobPass.apply (plan B13 table, B14 step 7).
# The worker stages whose launch writes in/ files of its own (#359
# design-step F-05 launch, F-06, F-07).
LAUNCH_FILE_STAGES = ("review", "rework")
CALLER_1B = ("pr_close", "answer", "notice", "refuse_note", "issue_md", "intake_record", "hold_intent", "write")
# The 1c caller handlers (plan 1c B7 step 4; B13, B14 and B15 add theirs).
CALLER_1C = ("prepare_reuse", "prepared", "rebootstrap",
             "question_hold", "question_park", "question_answer", "question_refuse", "question_wait",
             "blocked_questions", "question_ask", "confirm_item", "confirm_at_write")
# The 1d spec handlers (design-step D-07, D-12, D-17, D-18, D-19, D-29,
# D-34), run in this order after the others, so a notice names the hash the
# same decision recorded.
CALLER_1D = ("spec_record", "spec_rehash", "spec_unapproved", "goal_freeze", "criteria_unjudged", "spec_notice",
             "spec_approval", "spec_refuse", "spec_redraft")
# The stages after whose stage_succeeded the spec is hashed again (D-29).
SPEC_REHASH_STAGES = ("build", "review", "rework", "resolve")
# The rows that record the hash themselves (D-29, D-34).
SPEC_REHASH_ROWS = ("20b", "20c")
# The 1e gate handlers (design-step E-10, E-11), run after the 1d ones.
CALLER_1E = ("gate_record", "gate_invalidate", "gate_rerun", "gate_reuse", "gate_notice")
# The gate record results a gate stage_succeeded carries (design-step E-09).
GATE_RESULTS = ("pass", "fail", "protected", "gate_commands_missing")
# The 1e push and PR handlers (design-step E-12, E-15), run last, after the
# handlers that only record outbox items, since a push cannot be undone.
CALLER_1E_PUSH = ("push", "pr_write", "pr_record", "push_check")
# The stages whose stage_succeeded makes the stage's writes (#359 design-step
# F-12), and the rows that never make them (40 holds one, 21f refuses the
# push).
STAGE_WRITE_STATES = ("review", "rework", "resolve")
STAGE_WRITE_SKIP_ROWS = ("40", "21f")
# The write kinds of the stage's writes, the outbox kind each is posted as,
# and the ledger kind of a marker (design-step F-11, F-13).
MARKER_WRITE = {"review marker": ("pr_review", "review"), "resolution marker": ("pr_comment", "resolution")}
MARKER_KEY = ("issueUpdate",)
# The first words of the StageFails details (design-step E-12, E-15): the
# only stage_failed records whose args.replaces the pending reader honours.
STAGE_FAILS_DETAILS = ("push_rejected", "push_failed", "push_head_not_stage_head", "pr_adopt_refused",
                       "pr_head_mismatch", "pr_md_invalid", "pr_write_refused", "marker_write_refused",
                       "marker_adopt_refused", "marker_body_invalid", "marker_too_large", "marker_read_failed")
# The pending events that carry a run's result: the stage events, the
# judges' (judge_*) and a park the launcher decided (plan 1c B13 step 3).
RESULT_EVENTS = STAGE_EVENTS + ("worker_parked",)
# Rows whose handlers change a spec-input source outside the sync, so
# J/sync/issue-set.json is deleted with them (plan 2.2, B14 step 7).
ANSWER_FILE_ROWS = ("8a", "9a", "44v", "44u", "44w", "44x", "44q", "44")
# The parked states whose entry and exit move a label (B14 step 8).
LABELLED_PARKS = {"needs_info": "needsInfo", "needs_human": "needsHuman"}
LABEL_DEFAULTS = {"inProgress": "flow:in-progress", "needsInfo": "flow:needs-info", "needsHuman": "flow:needs-human",
                  "ready": "flow:ready", "specReview": "flow:spec-review", "priorityHigh": "flow:priority-high"}
NOTICE_KEY = ["issueUpdate"]
ASSIGN_KEY = ["issueAssign", "issueUpdate"]

# The status line groups, in the order `next` prints them (plan 2.6, T11
# Output): the probe lines first, then the rest.
GROUPS = ("probe", "sync", "unreadable", "usage", "budget", "orphan", "blocked", "clone", "refused", "other")


class FactFailed(Exception):
    """A built fact could not be computed this pass (a git command in the
    clone failed); the event is left for the next pass."""


class QuestionRefused(Exception):
    """A question handler refused (row 67c: the clone's config changed, the
    store write failed): its line is printed, nothing is written and the
    stored event is dropped, so it is not tried again every pass."""

    def __init__(self, line):
        super().__init__(line)
        self.line = line


class IntentUnknown(Refused):
    """The pending intent's outbox item is not found: J/outbox is a link, or
    the item does not read or validate (plan 2.3, INTENT_UNKNOWN=<id>)."""

    def __init__(self, iid):
        self.line = f"INTENT_UNKNOWN={iid}"
        super().__init__(f"intent_unknown {iid}")


# ---------------------------------------------------------------- small helpers

_epoch = jobs.epoch


def _utc_at(epoch):
    return datetime.fromtimestamp(epoch, UTC).strftime("%Y-%m-%dT%H:%M:%SZ")


def _number(value, default, minimum=0, maximum=None, clamp=False):
    """A settings number checked against its schema bounds, since
    jobs.setting returns values unchecked: not a number (true included) or
    below minimum gives default; above maximum gives maximum when clamp is
    set (concurrency, design settings_keys "maximum 4"), else default (a port
    or hold key)."""
    if isinstance(value, bool) or not isinstance(value, (int, float)) or value < minimum:
        return default
    if maximum is not None and value > maximum:
        return maximum if clamp else default
    return value


def _read_json(path):
    """The JSON value of a regular file read without following a symlink;
    None when there is no such file or it cannot be read or parsed, and when
    the folder that holds it is a symbolic link or not a folder (a linked
    J/directives, J/sync or J/results is never read through: journal wave 4,
    linked job folders)."""
    if not os.path.lexists(path) or _linked_dir(os.path.dirname(path)):
        return None
    try:
        return json.loads(_read_with_no_follow(path))
    except (JournalAtomicError, UnicodeDecodeError, ValueError):
        return None


def _linked_dir(path):
    """Whether the job folder entry at path is a symbolic link, or something
    other than a folder: such a J/sync, J/results or J/archive (or an entry
    of J/archive) is never read through or written through (journal wave 4,
    linked job folders)."""
    return os.path.islink(path) or (os.path.lexists(path) and not os.path.isdir(path))


def _write_json(path, data, def_name):
    """Validate against the directive schema (def_name, or the top level
    for None) and replace the file atomically."""
    data = jobs._jsonable(data)
    errors = schema.validate(data, jobs.DIRECTIVE_SCHEMA, def_name)
    if errors:
        raise Refused(f"{def_name or 'directive'}_invalid {errors[0]}")
    try:
        _atomic_write(path, json.dumps(data, sort_keys=True, indent=2) + "\n")
    except JournalAtomicError as e:
        raise Refused(f"{def_name or 'directive'}_unwritable {e.summary}") from e


def _group_exists(pgid):
    try:
        os.killpg(pgid, 0)
    except ProcessLookupError:
        return False
    except PermissionError:
        return True
    except OSError:
        return False
    return True


def _wait_gone(pgid, seconds):
    end = time.monotonic() + max(0.0, seconds)
    while True:
        if not _group_exists(pgid):
            return True
        if time.monotonic() >= end:
            return False
        time.sleep(0.05)


def kill_group(pgid, start, wait):
    """SIGTERM to the process group, up to wait seconds for it to go, then
    SIGKILL and up to one more second; whether the group is confirmed gone
    (os.killpg(pgid, 0) gives ESRCH). A process group id is not given to a
    new process while any member of the group lives, so a group whose number
    now belongs to a leader with another start time is a new group, and the
    recorded one is gone: it is left alone (amendment A+8). With no recorded
    start (the launcher's ps failed), a live group whose leader still runs
    cannot be told apart from a new one: it is not signalled and not taken as
    gone. A live group with no leader can only be the recorded one (its
    number is not reused while a member lives), so it is signalled."""
    if not isinstance(pgid, int) or isinstance(pgid, bool) or pgid <= 1:
        return True
    if not _group_exists(pgid):
        return True
    leader = fcaller.lstart(pgid)
    if not isinstance(start, str) and leader is not None:
        return False
    if leader is not None and leader != start:
        return True
    try:
        os.killpg(pgid, signal.SIGTERM)
    except OSError:
        pass
    if _wait_gone(pgid, wait):
        return True
    try:
        os.killpg(pgid, signal.SIGKILL)
    except OSError:
        pass
    return _wait_gone(pgid, 1.0)


def orphan_alive(entry):
    """An orphan_groups entry whose pgid is alive and whose leader runs with
    the recorded start time (A+8): a reused number is not this group."""
    pgid = entry.get("pgid") if isinstance(entry, dict) else None
    if not isinstance(pgid, int) or isinstance(pgid, bool) or pgid <= 1:
        return False
    return _group_exists(pgid) and fcaller.lstart(pgid) == entry.get("start")


def launcher_running(pid, start):
    """(alive, running): the pid runs with this start time, and it is not
    stopped (ps stat does not start with T)."""
    if not isinstance(pid, int) or isinstance(pid, bool) or pid <= 1 or not isinstance(start, str):
        return False, False
    if fcaller.lstart(pid) != start:
        return False, False
    try:
        stat = subprocess.run(["/bin/ps", "-o", "stat=", "-p", str(pid)], env={"LC_ALL": "C"},
                              capture_output=True, text=True, timeout=10, check=False).stdout.strip()
    except (OSError, subprocess.SubprocessError):
        stat = ""
    if not stat or stat.startswith("Z"):
        return False, False
    return True, not stat.startswith("T")


def label_name(name):
    """flow.factory.labels.<name>, read user-only, else its default."""
    v = jobs.setting(f"flow.factory.labels.{name}", LABEL_DEFAULTS[name])
    return v if isinstance(v, str) and v else LABEL_DEFAULTS[name]


def _pos_pr(pr):
    """A PR number: an int of 1 or more, never a bool."""
    return isinstance(pr, int) and not isinstance(pr, bool) and pr >= 1


def _pr_and_head(job):
    """Whether the job names its PR and a head commit: the launch writers
    and row 22's writer read both (#359 design-step F-06)."""
    return _pos_pr(job.get("pr")) and fgit._hex_sha(job.get("head_sha"))


def _me():
    pid = os.getpid()
    return {"pid": pid, "start": fcaller.lstart(pid) or "", "ancestry": [pid, os.getppid()]}


# ---------------------------------------------------------------- the pass

class Pass:
    def __init__(self, paths, executor, started):
        self.paths = paths
        self.executor = executor
        self.started = started
        self.deadline = started + _number(jobs.setting("flow.factory.nextBudgetSeconds", 60), 60, 1)
        self.table = ftable.load_table()
        self.lines = {g: [] for g in GROUPS}
        self.refused = False
        self.pass_id = None
        self.state = None
        self.scanned = []
        self.sync_error = None
        self.moved = set()
        self.skipped = set()
        # Jobs this pass did not reach: out of budget, or another process
        # held their lock. They may have work, so the pass is not idle.
        self.not_reached = set()
        self.fresh_changes = {}
        self.env_failed = False
        self._platform = None
        self._record = None
        self._settings = {}
        self.me = _me()
        # A usage limit a shell report brought in: state.json paused_until,
        # written under the global lock after Phase B.
        self.pending_pause = None
        # The 1b sync's reads, kept in memory for this pass only (plan 3.2):
        # {n: {"snapshot": B4's snapshot}} for each job whose reads all
        # answered. A job with no entry has no issue facts this pass.
        self.issue_sync = {}
        self.perms = None
        self.default_branch = None
        # Per-pass values read the first time they are needed (plan 3.2
        # item 1): False until read, then the value or None.
        self._login = False
        self._repo = False
        # The tier resolver of each job, after its base fetch (B14 step 3).
        self.tier_memo = {}
        # The result of that base fetch, (ok, why) per job (design-step E-02
        # step 1): the prelaunch fact and the pre-push check read B from it,
        # so a pass makes one base fetch per job.
        self.base_memo = {}
        # The PR head SHA the sync read this pass, per job (E-10's
        # gate_at_head); a job whose PR was not read has none.
        self.pr_heads = {}
        # The PR heads the sync read that equal the job's push_pending: the
        # engine's own push, adopted under the job lock in phase B
        # (design-step E-12), never read as a foreign change.
        self.adopted = {}
        # The interactive executor's reads for the 1c facts (plan 1c B12),
        # each read once per pass: the heartbeat while present, the
        # caller's own mode record and whether the interactive group is
        # stale.
        self._exec_reads = {}
        # The person items the handlers recorded this pass (plan 1c B15):
        # ("ask", n, qid) for row 67, ("confirm", n, intent id) for rows 40
        # and 40g. person_items reads them again, with every other item the
        # jobs' state holds, at the end of the pass.
        self.items = []
        # wait's read-only sync (plan 1c B16): the labelled open issues with
        # no open job for which creation row 1 would win.
        self.wake_issues = []
        # The marker trust list of this pass (#359 design-step F-15): None
        # until resolved, then ("ok", answer) or ("failed", TrustUnavailable);
        # a budget skip is never kept.
        self._trust = None
        # The jobs whose MARKER_READ_FAILED line the marker_agreement fact
        # printed in this pass, so JobPass.events does not print it again.
        self.marker_printed = set()
        # The sync's marker reads of each ready job with a PR (#359
        # design-step F-24), kept in memory for this pass only:
        # {n: {"comments": [...], "reviews": [...]}} or {n: {"failed": the
        # MarkerReadFailed}}. A job the time budget left unread has no entry.
        self.marker_reads = {}

    # the interactive executor (plan 1c B12) ----------------------------------
    def _exec_read(self, name, fn):
        if name not in self._exec_reads:
            try:
                self._exec_reads[name] = fn()
            except (OSError, ValueError, Refused):
                self._exec_reads[name] = None
        return self._exec_reads[name]

    def presence(self):
        """The heartbeat record while an interactive executor is present
        (fexec.presence), or None."""
        return self._exec_read("presence", lambda: fexec.presence(self.paths, time.time()))

    def interactive_stale(self):
        return self._exec_read("stale", lambda: staleness.interactive_stale(self.paths.fdir)) is not False

    def own_session(self):
        """The caller's own session mode record (fexec.own_session), or None."""
        return self._exec_read("own", lambda: fexec.own_session(self.paths))

    def interactive_presence(self):
        """T:facts.interactive_presence: a present executor whose heartbeat
        says P14 passed, while the interactive group is not stale, whatever
        executor runs this pass (decisions "Settled"). The P14 result is the
        heartbeat's own (the record T:facts names), which the writer copied
        from the probe record."""
        hb = self.presence()
        return isinstance(hb, dict) and hb.get("p14") == "go" and not self.interactive_stale()

    def executor_can_confirm(self, state):
        """T:facts.executor_can_confirm: this pass runs the interactive
        executor; the present heartbeat (P14 not needed) is the caller's own
        session's (its claude pid and start are those of the caller's own
        mode record, so another session's heartbeat never vouches for this
        pass); both say default mode; the interactive group is not stale;
        and the job is not in approve, where no row launches with a confirm
        ask (map-seams R3). Anything that cannot be read gives false."""
        if self.executor != "interactive" or state == "approve":
            return False
        hb = self.presence()
        own = self.own_session()
        if not isinstance(hb, dict) or not isinstance(own, dict):
            return False
        if hb.get("claude_pid") != own.get("claude_pid") or hb.get("claude_start") != own.get("claude_start"):
            return False
        if hb.get("permission_mode") != "default" or own.get("permission_mode") != "default":
            return False
        return not self.interactive_stale()

    # time and settings ---------------------------------------------------
    def left(self):
        return self.deadline - time.time()

    def enough(self):
        return self.left() >= MIN_LEFT

    def lock_wait(self):
        return max(0.1, min(jobs.LOCK_TIMEOUT, self.left() - 1))

    def setting(self, key, default=None):
        return jobs.setting(key, default)

    def num(self, key, default, minimum=0, maximum=None, clamp=False):
        return _number(self.setting(f"flow.factory.{key}", default), default, minimum, maximum, clamp)

    def status(self, group, line):
        if line not in self.lines[group]:
            self.lines[group].append(line)

    def platform(self):
        if self._platform is None:
            self._platform = staleness.platform_state(self.paths.fdir, jobs.setting)
        return self._platform

    def record(self):
        if self._record is None:
            self._record = ff.read_record(os.path.join(self.paths.fdir, "probes.json"))
        return self._record

    # phase A ---------------------------------------------------------------
    def phase_a(self):
        with jobs.global_lock(self.paths, timeout=self.lock_wait()):
            state = jobs.read_state(self.paths)
            seq = state.get("pass_seq")
            state["pass_seq"] = (seq if isinstance(seq, int) and not isinstance(seq, bool) and seq >= 0 else 0) + 1
            jobs.write_state(self.paths, state)
            self.scanned = jobs.jobs(self.paths)
        self.state = state
        self.pass_id = f"p{state['pass_seq']}"
        now = time.time()
        interval = self.num("syncIntervalSeconds", 60)
        last = _epoch(state.get("last_sync_at"))
        self.sync_due = last is None or now - last >= interval
        self.env_due = staleness.environment_due(state, jobs.setting, now)
        until = _epoch(state.get("paused_until"))
        self.paused_until = state.get("paused_until") if until is not None and until > now else None

    def counts(self, job_list):
        holds = sum(1 for _, j in job_list if isinstance(j, dict) and j.get("holds_slot") is True)
        open_jobs = sum(1 for _, j in job_list if isinstance(j, dict)
                        and self.table.kind(j.get("state")) != "terminal" and j.get("state") != "queued")
        return holds, open_jobs

    # per-pass values ------------------------------------------------------
    def repo(self):
        """The owner/name the sync and the writes name, read once per pass."""
        if self._repo is False:
            git = ff.which_real("git")
            self._repo = ff.gh_default_repo(git) if git else None
        return self._repo

    def engine_login(self):
        """The engine's own login, read with `gh api user` the first time
        anything in the pass needs it and kept for the rest of the pass only;
        None when the read failed (plan 3.2 item 1)."""
        if self._login is False:
            ok, data = self.gh(["api", "user"])
            login = data.get("login") if ok and isinstance(data, dict) else None
            self._login = login if isinstance(login, str) and login else None
        return self._login

    # the marker trust list (#359 design-step F-15) ------------------------
    def trust(self):
        """merge's marker trust list (fmarkers.trust_list, the engine's one
        caller), resolved at most once per pass under the pass's own
        deadline. The answer, or the TrustUnavailable, is kept for the rest
        of the pass; a TrustSkipped (a budget skip) is raised to this caller
        only and never kept, so a later call tries again with what is then
        left. Prints and writes nothing, so wait's read-only pass and the
        sync's reads may call it."""
        if self._trust is None:
            try:
                self._trust = ("ok", fmarkers.trust_list(self.paths, deadline=self.deadline))
            except fmarkers.TrustUnavailable as e:
                self._trust = ("failed", e)
        kind, value = self._trust
        if kind == "failed":
            raise value
        return value

    def record_trust(self):
        """The pass's trust lookup, recorded once, after phase C (only
        next_pass calls it): on an answer the TRUST status line and one
        TRUST_WARN line per warning, and F/trust-resolved.json written
        atomically only when the install, the user file, the source or the
        list differ from the file, so changed_at is when the answer last
        changed; on a failure the WARN marker_trust_unavailable line and no
        write. A pass that resolved nothing records nothing."""
        if self._trust is None:
            return
        kind, value = self._trust
        if kind == "failed":
            self.status("other", f"WARN marker_trust_unavailable why={' '.join(str(value).split())}")
            return

        def shown(v):
            return v if isinstance(v, str) and v else "none"

        self.status("other", f"TRUST install={shown(value['install'])} user_settings={shown(value['user_settings'])} "
                             f"source={shown(value['source'])}")
        for w in value["warnings"]:
            self.status("other", f"TRUST_WARN {w}")
        rec = {k: value[k] for k in ("install", "user_settings", "source", "list")}
        path = os.path.join(self.paths.fdir, "trust-resolved.json")
        old = _read_json(path)
        if isinstance(old, dict) and all(old.get(k) == v for k, v in rec.items()):
            return
        rec["changed_at"] = ff.utc_now()
        try:
            _atomic_write(path, json.dumps(rec, sort_keys=True, indent=2) + "\n")
        except (JournalAtomicError, OSError) as e:
            self.status("other", f"WARN trust_record_unwritable {' '.join(str(e).split())}")

    # sync ------------------------------------------------------------------
    def gh(self, args):
        """(ok, parsed JSON) of one gh call within the time left. The first
        call that fails for a reason other than the time left is kept in
        sync_error, for the sync_failed status line."""
        gh = ff.which_real("gh")
        timeout = min(15, self.left() - 2)
        if timeout < 1:
            return False, None
        if not gh:
            self.sync_error = self.sync_error or "gh not found on PATH"
            return False, None
        env = {k: v for k, v in os.environ.items() if k not in ("FLOW_TIER_DIR", "FLOW_TIER_CALL")}
        env["GH_PROMPT_DISABLED"] = "1"
        rc, out, err = ff.run_cmd([gh] + args, self.paths.main, env, timeout=timeout)
        if rc != 0:
            first = next((x.strip() for x in (err or "").splitlines() if x.strip()), "")
            self.sync_error = self.sync_error or " ".join(f"gh exited {rc}: {first}".split())[:300]
            return False, None
        try:
            return True, json.loads(out)
        except ValueError:
            self.sync_error = self.sync_error or "gh printed output that is not JSON"
            return False, None

    def sync(self, read_only=False):
        """The GitHub sync's reads (plan 3.2). read_only (wait, plan 1c B16):
        the same reads, but no job is created (the issues creation row 1
        would create go to wake_issues) and last_sync_at is not written, so
        the next `next` still finds the sync due and raises what it reads."""
        if not self.sync_due or not self.enough():
            return
        repo = self.repo()
        if not repo:
            self.status("sync", f"PAUSED sync_repo_unknown next: run gh repo set-default in {self.paths.main}")
            return
        complete = True
        self.sync_error = None
        for n, job in self.scanned:
            if not isinstance(job, dict) or self.table.kind(job.get("state")) == "terminal":
                continue
            pr = job.get("pr")
            if not isinstance(pr, int) or isinstance(pr, bool) or pr < 1:
                continue
            if not self.enough():
                complete = False
                break
            ok, data = self.gh(["api", f"repos/{repo}/pulls/{pr}"])
            if not ok or not isinstance(data, dict):
                complete = False
                continue
            merged = data.get("merged") is True or bool(data.get("merged_at"))
            closed = data.get("state") == "closed" and not merged
            head = (data.get("head") or {}).get("sha") if isinstance(data.get("head"), dict) else None
            known = job.get("head_sha")
            if isinstance(head, str):
                self.pr_heads[n] = head
            foreign = isinstance(head, str) and isinstance(known, str) and head != known
            if isinstance(head, str) and head == job.get("push_pending"):
                # The engine's own push whose job write was lost (design-step
                # E-12): adopted in phase B, not a foreign change.
                self.adopted[n] = head
                foreign = False
            self.fresh_changes[n] = [f for f, v in (("pr_merged_by_person", merged), ("pr_closed_by_person", closed),
                                                    ("foreign_head_change", foreign)) if v]
        # The 1b issue reads (plan 3.2 items 4 and 5): read only, kept in
        # memory, written per job in phase B under its lock. A job whose
        # reads do not all answer gets no entry, so its issue facts wait for
        # a later pass (plan 3.1); the sync then counts as incomplete.
        self.perms = fissue.Permissions(self.gh, repo, jobs.setting)
        issues_complete = self.read_issues(repo)
        if complete and self.enough():
            label = quote(str(self.setting("flow.factory.label", "flow:factory")), safe=":")
            # --paginate --slurp: every page, as a list of pages.
            ok, pages = self.gh(["api", "--paginate", "--slurp",
                                 f"repos/{repo}/issues?labels={label}&state=open&per_page=100"])
            if ok and isinstance(pages, list) and all(isinstance(pg, list) for pg in pages):
                if not self.create_jobs(repo, [i for pg in pages for i in pg], read_only=read_only):
                    complete = False
            else:
                complete = False
        else:
            complete = False
        complete = complete and issues_complete
        # After the listing and create_jobs, so a slow marker read or trust
        # block never costs them their time; nothing here changes complete.
        self.read_ready_markers(repo)
        if not complete and self.sync_error:
            # A sync that ran out of time says nothing; one that GitHub
            # refused says why, every pass, until it completes.
            self.status("sync", f"PAUSED sync_failed {self.sync_error} next: check gh auth status in "
                                f"{self.paths.main}")
        if complete and not read_only:
            with jobs.global_lock(self.paths, timeout=self.lock_wait()):
                state = jobs.read_state(self.paths)
                state["last_sync_at"] = ff.utc_now()
                jobs.write_state(self.paths, state)

    def read_ready_markers(self, repo):
        """The marker reads of the sync (#359 design-step F-24): for each job
        in ready with a PR, both marker lists read with read_markers under
        the pass's deadline, while enough() holds, and kept in marker_reads;
        the trust list resolved once before them (Pass.trust()), only when
        such a job exists. A budget skip of the trust lookup or of a job's
        read keeps nothing for the jobs it leaves, so they get no fingerprint
        in this pass; a failure is kept. Prints and writes nothing."""
        ready = [(n, job["pr"]) for n, job in self.scanned
                 if isinstance(job, dict) and job.get("state") == "ready" and _pos_pr(job.get("pr"))]
        if not ready:
            return
        try:
            self.trust()
        except fmarkers.TrustSkipped:
            return
        except fmarkers.TrustUnavailable:
            # Kept by Pass.trust(): the fingerprints read it as unreadable.
            pass
        gh = ff.which_real("gh")
        for n, pr in ready:
            if not self.enough():
                return
            try:
                comments, reviews = fmarkers.read_markers(gh, repo, pr, self.paths.main, self.deadline)
            except fmarkers.MarkerReadSkipped:
                return
            except fmarkers.MarkerReadFailed as e:
                self.marker_reads[n] = {"failed": e}
                continue
            self.marker_reads[n] = {"comments": comments, "reviews": reviews}

    def markers_read(self, n):
        """Whether the sync read job n's marker lists and the pass resolved
        its trust list, both without a failure (wait's test, F-24)."""
        read = self.marker_reads.get(n)
        return read is not None and "failed" not in read and self._trust is not None and self._trust[0] == "ok"

    def read_issues(self, repo):
        """B4's reads for every non-terminal job, kept in self.issue_sync.
        False when the engine login could not be read (no job gets an entry,
        plan 3.2 item 1) or the time ran out before a job (later jobs wait
        for the next pass). A job whose own reads failed gets no entry, so
        its issue facts wait (plan 3.1), and the failure is reported by the
        sync_failed line; it does not hold back last_sync_at, so one job's
        unreadable issue does not make every pass sync again (Inferred)."""
        login = self.engine_login()
        if login is None:
            return False
        for n, job in self.scanned:
            if not isinstance(job, dict) or self.table.kind(job.get("state")) == "terminal":
                continue
            if not self.enough():
                return False
            first, self.sync_error = self.sync_error, None
            snap = fissue.read_issue(self.gh, repo, n, job, self.perms)
            why, self.sync_error = self.sync_error, first
            if snap is not None:
                self.issue_sync[n] = {"snapshot": snap}
            else:
                self.status("sync", f"ISSUE_READ_FAILED job={job.get('key')} {why or 'the answer was not usable'}")
        return True

    # creation (row 1) ------------------------------------------------------
    def create_jobs(self, repo, issues, read_only=False):
        """Creation row 1 for each labelled open issue; False when a read
        it needed did not answer (the issue waits for the next sync).
        read_only: decide only, and list the winners in wake_issues."""
        complete = True
        for item in issues:
            if not self.enough():
                return False
            if not isinstance(item, dict) or "pull_request" in item:
                continue
            n = item.get("number")
            if not isinstance(n, int) or isinstance(n, bool) or n < 1:
                continue
            try:
                if self.create_one(repo, n, item, read_only=read_only) is False:
                    complete = False
            except Refused as r:
                self.status("other", f"FACTORY_REFUSED={r} job=issue-{n}")
        return complete

    def base_branch(self, repo):
        """default_branch of `gh api repos/O/R`, read once per sync (the base
        of a job created in this pass); None when the read failed."""
        if self.default_branch is None:
            ok, data = self.gh(["api", f"repos/{repo}"])
            b = data.get("default_branch") if ok and isinstance(data, dict) else None
            self.default_branch = b if ftiers.base_ref({"base": b}) else None
        return self.default_branch

    def terminal_vouches(self, n, existing):
        """The vouch_at of every terminal job of issue n: the current
        job.json when it is terminal, and each archived one (creation row 1's
        fifth condition). An unreadable archived job gives None, which the
        condition reads as a vouch at or after the label. A linked J/archive,
        or a linked archive/jN, is read as one unreadable job: nothing is read
        through the link, and creation waits."""
        out = []
        if isinstance(existing, dict) and self.table.kind(existing.get("state")) == "terminal":
            out.append(existing.get("vouch_at"))
        names = self._archive_names(n)
        if names is None:
            return out + [None]
        adir = os.path.join(jobs.job_dir(self.paths, n), "archive")
        for name in sorted(names):
            if not (name.startswith("j") and name[1:].isdigit()):
                continue
            if _linked_dir(os.path.join(adir, name)):
                out.append(None)
                continue
            old = _read_json(os.path.join(adir, name, "job.json"))
            out.append(old.get("vouch_at") if isinstance(old, dict) else None)
        return out

    def _archive_names(self, n):
        """The names in J/archive ([] when there is none); None when J/archive
        is a link, not a folder, or cannot be listed: it may hold archived
        jobs, so it is never read as empty (as J/pending, pending_unlisted)."""
        adir = os.path.join(jobs.job_dir(self.paths, n), "archive")
        if _linked_dir(adir):
            return None
        try:
            return os.listdir(adir)
        except FileNotFoundError:
            return []
        except OSError:
            return None

    def _archive_seq(self, n):
        """The largest archived job number, 0 with no archive; None when
        J/archive cannot be read, so the next key cannot be known."""
        names = self._archive_names(n)
        if names is None:
            return None
        seqs = [int(x[1:]) for x in names if x.startswith("j") and x[1:].isdigit()]
        return max(seqs, default=0)

    def _key_seq(self, key):
        try:
            return int(key.rsplit("-j", 1)[1])
        except (AttributeError, IndexError, ValueError):
            return 0

    def create_one(self, repo, n, item, read_only=False):
        existing = jobs.read_job(self.paths, n)
        if isinstance(existing, jobs.Unreadable):
            return None
        if isinstance(existing, dict) and self.table.kind(existing.get("state")) != "terminal":
            return None
        archived = self._archive_seq(n)
        if archived is None:
            # An archive that cannot be read may hold the next key's job:
            # creation waits, as for a linked J/archive (terminal_vouches
            # gives None for it), without holding back the sync (Inferred).
            return None
        seq = max(archived, self._key_seq(existing.get("key")) if isinstance(existing, dict) else 0) + 1
        key = f"issue-{n}-j{seq}"
        unjobbed = fissue.read_unjobbed(self.gh, repo, n, self.perms, jobs.setting)
        if unjobbed is None:
            return False
        local = {"open_job": False, "terminal_vouch_at": self.terminal_vouches(n, existing)}
        ctx = ftable.Context(built={ftable.CREATION_FACT: lambda: fissue.creation_conditions(unjobbed, local,
                                                                                               jobs.setting)},
                             setting=jobs.setting, pass_id=self.pass_id, channel="engine", caller=self.me,
                             now=ff.utc_now())
        d = ftable.choose_creation(self.table, key, ctx)
        if isinstance(d, ftable.Blocked):
            self.status("blocked", f"BLOCKED_UNBUILT job={key} state=none event=issue_labelled fact={d.fact} "
                                   f"phase={d.phase}")
            return None
        if not isinstance(d, ftable.Winner):
            return None
        if read_only:
            self.wake_issues.append(n)
            return None
        base = self.base_branch(repo)
        if base is None:
            return False
        label = unjobbed["label_event"]
        with jobs.global_lock(self.paths, timeout=self.lock_wait()):
            with jobs.job_lock(self.paths, n, timeout=self.lock_wait()):
                again = jobs.read_job(self.paths, n)
                if isinstance(again, jobs.Unreadable):
                    return
                if isinstance(again, dict):
                    if self.table.kind(again.get("state")) != "terminal" or again.get("key") != (
                            existing or {}).get("key"):
                        return
                    self._archive(n, again)
                now = ff.utc_now()
                job = {"apiVersion": "flow.synapti.ai/v1", "kind": "FlowFactoryJob", "key": key, "issue": n,
                       "state": d.to, "attempt": 0, "stage_launches": {}, "sessions": {}, "holds_slot": False,
                       "directive": None, "cost": {"usd_total": 0, "runs": [], "stage_usd": {}, "dearest_turn_usd": 0},
                       "created_at": now, "updated_at": now, "vouch_at": label["created_at"],
                       "vouch_event_id": label["id"], "base": base}
                jobs.write_job(self.paths, job)
                jobs.append_event(self.paths, n, {
                    "type": "created", "job": key, "pass": self.pass_id, "row": d.row, "event": d.event,
                    "from": None, "to": d.to, "stay": False, "effects_applied": list(d.effects),
                    "effects_deferred": [], "attempt": 0, "channel": "engine", "caller": self.me, "record": job})
                # No comment has been read for the new job: a notice it
                # records before its first sync does not move the command
                # floor past vouch_at (the commands module's marker floor).
                jobs.append_event(self.paths, n, {"type": "commands_scanned", "job": key, "through": None,
                                                  "pass": self.pass_id})

    def _archive(self, n, old):
        """Move the terminal job's own files into J/archive/j<seq>/ before a
        new job of the issue is written: each J/round-<k>/ (its ledger, gate
        records, route.env and feedback files), J/review/, J/in-copies/,
        stage-start-head and answers.json, then job.json, events.jsonl and
        pending/. A stage-start-head left in J would let the new job's checks
        start from the old job's start commit, and an answers.json left in J
        would put the old job's needs-info answers into the new job's spec
        input. The readers of the round
        folders (ledger_entries, the gate record lookup, route.env,
        _marker_cover, rebuild's lost ledgers) read every round-<k> of J
        with no job key, so a round left behind would be read as the new
        job's. The round folders go before job.json: a creation that stops
        part way keeps job.json in J, so the next one archives the rest. A
        name already in the archive folder is left where it is."""
        jdir = jobs.job_dir(self.paths, n)
        dest = os.path.join(jdir, "archive", f"j{self._key_seq(old.get('key')) or 1}")
        jobs._ensure(self.paths, dest)
        rounds = sorted((m.group(0) for m in map(fmarkers._ROUND.fullmatch, os.listdir(jdir)) if m),
                        key=lambda name: int(name[len("round-"):]))
        for name in rounds + ["review", "in-copies", "stage-start-head", "answers.json",
                              "job.json", "events.jsonl", "pending"]:
            src = os.path.join(jdir, name)
            if os.path.lexists(src) and not os.path.lexists(os.path.join(dest, name)):
                os.rename(src, os.path.join(dest, name))

    # environment re-run ----------------------------------------------------
    def environment(self):
        if self.env_due and self.enough():
            res = staleness.environment_recheck(self.paths.fdir, self.deadline)
            self.env_failed = not res.get("ok")
        else:
            self.env_failed = bool(self.state.get("env_failed_check"))

    # phase B ---------------------------------------------------------------
    def order(self):
        """scanned sorted once per pass, after the sync: labels.priorityHigh
        first, then issue number (design stages L35, plan 3.2). The label is
        this pass's sync's where the job has an entry, else job.json's
        priority_high, which the last completed sync wrote."""
        high = label_name("priorityHigh")

        def key(item):
            n, job = item
            entry = self.issue_sync.get(n)
            if entry is not None:
                prio = high in (entry["snapshot"].get("labels") or [])
            else:
                prio = isinstance(job, dict) and job.get("priority_high") is True
            return (0 if prio else 1, n)
        self.scanned = sorted(self.scanned, key=key)

    def phase_b(self):
        self.holds, self.open_jobs = self.counts(self.scanned)
        for n, job in self.scanned:
            if isinstance(job, jobs.Unreadable):
                self.status("unreadable", f"UNREADABLE job={job.folder} next: flow-factory.sh rebuild {n}")
                continue
            if self.table.kind(job.get("state")) == "terminal":
                continue
            if not self.enough():
                self.skipped.add(n)
                self.not_reached.add(n)
                continue
            try:
                with jobs.job_lock(self.paths, n, timeout=self.lock_wait()):
                    current = jobs.read_job(self.paths, n)
                    if not isinstance(current, dict):
                        continue
                    jp = JobPass(self, n, current)
                    jp.sync_writes()
                    jp.events()
                    if jp.moved:
                        self.moved.add(n)
                    if jp.failed:
                        # An event that could not be decided (a fact could
                        # not be read, or it reads a fact not built yet) or
                        # whose effect failed waits for a later pass, and the
                        # job stays where it was only because that event has
                        # not applied: phase C must not launch it now (a
                        # person_cancel whose PR close failed, a closed PR
                        # whose issue reads did not answer, or a change
                        # request in approve read by an unbuilt fact, would
                        # otherwise start a stage the event may stop).
                        self.skipped.add(n)
            except Refused as r:
                self.skipped.add(n)
                if str(r).startswith("lock_timeout"):
                    self.not_reached.add(n)
                else:
                    self.status("other", f"FACTORY_REFUSED={r} job=issue-{n}")

    # phase C ---------------------------------------------------------------
    def phase_c(self):
        if self.paused_until:
            self.status("usage", f"PAUSED usage_limit until={self.paused_until}")
            return
        if self.env_failed:
            return
        due_states = self.table.events.get("launch_due", {}).get("occurs_in", [])
        for n, job in self.scanned:
            if not isinstance(job, dict) or n in self.moved or n in self.skipped:
                continue
            if job.get("state") not in due_states:
                continue
            if not self.enough():
                self.not_reached.add(n)
                return
            try:
                with jobs.global_lock(self.paths, timeout=self.lock_wait()):
                    all_jobs = jobs.jobs(self.paths)
                    holds, open_jobs = self.counts(all_jobs)
                    with jobs.job_lock(self.paths, n, timeout=self.lock_wait()):
                        current = jobs.read_job(self.paths, n)
                        if not isinstance(current, dict) or current.get("state") not in due_states:
                            continue
                        if isinstance(current.get("held_result"), dict) and current.get("confirmed_intent"):
                            # A held result whose replay failed or was blocked
                            # waits for the next pass's replay (B14 step 10):
                            # the stage it finished is not launched again.
                            continue
                        jp = JobPass(self, n, current, holds=holds, open_jobs=open_jobs, holders=all_jobs)
                        did = jp.launch_due()
                if did:
                    self.spawn_launch(n, did)
            except Refused as r:
                if str(r).startswith("lock_timeout"):
                    self.not_reached.add(n)
                else:
                    self.status("other", f"FACTORY_REFUSED={r} job=issue-{n}")

    def spawn_launch(self, n, did):
        """`flow-factory.sh launch <id>`, cwd the main checkout, in a session
        of its own, stdin on /dev/null; not waited for (it double-forks the
        launcher and ends). Its stdout and stderr go to
        J/results/<id>.launch.log and its pid and start time to
        J/results/<id>.launch (launch_record_path), so a later pass can tell a
        launch that ended without claiming the directive (refused before it
        read it, so it wrote no event) from one still running
        (JobPass.unclaimed_restart). A linked J/results, or a log that cannot
        be opened without following a link, gets /dev/null and no record."""
        wrapper = os.path.join(ff.BIN_DIR, "flow-factory.sh")
        log = launch_log_open(self.paths, n, did)
        try:
            proc = subprocess.Popen([wrapper, "launch", did], cwd=self.paths.main, stdin=subprocess.DEVNULL,
                                    stdout=log if log is not None else subprocess.DEVNULL,
                                    stderr=log if log is not None else subprocess.DEVNULL,
                                    start_new_session=True, close_fds=True)
        except OSError as e:
            self.status("other", f"LAUNCH_NOT_STARTED directive={did} {e.strerror or e}")
            return
        finally:
            if log is not None:
                os.close(log)
        if log is None:
            return
        start = fcaller.lstart(proc.pid)
        record = {"pid": proc.pid, "start": start, "exit": proc.poll() if start is None else None,
                  "spawned_at": ff.utc_now(), "pass": self.pass_id}
        try:
            _atomic_write(launch_record_path(self.paths, n, did), json.dumps(record, sort_keys=True) + "\n")
        except (JournalAtomicError, OSError):
            pass

    # output ----------------------------------------------------------------
    def final_word(self):
        found = jobs.jobs(self.paths)
        if not any(isinstance(j, jobs.Unreadable) or self.table.kind(j.get("state")) != "terminal"
                   for _, j in found):
            return "done"
        if self.not_reached:
            # Another pass may hold the job and be launching it: its state
            # read now is not the state this pass would have left.
            return "wait"
        if _live_lease_found(self.paths):
            return "wait"
        for n, job in found:
            if not isinstance(job, dict) or self.table.kind(job.get("state")) == "terminal":
                continue
            jdir = jobs.job_dir(self.paths, n)
            pdir = os.path.join(jdir, "pending")
            # A linked J/pending is never listed: the pass refuses the job
            # (factory_dir_refused), so nothing behind the link waits. A
            # real J/pending that cannot be listed is refused the same way
            # (pending_unlisted) and waits for a person.
            if not _linked_dir(pdir) and os.path.isdir(pdir):
                try:
                    names = os.listdir(pdir)
                except OSError:
                    names = []
                if any(jobs.PENDING_NAME.match(x) for x in names):
                    return "wait"
            did = job.get("directive")
            if did:
                # A linked J/directives is never read through: the pass
                # refuses the job, and nothing handles a pending-report file
                # behind the link.
                ddir = os.path.join(jdir, "directives")
                if not _linked_dir(ddir) and os.path.lexists(os.path.join(ddir, did + ".pending-report.jsonl")):
                    return "wait"
                if directive_open(self.paths, n, did):
                    return "wait"
        return "idle"

    def orphan_lines(self):
        for n, job in jobs.jobs(self.paths):
            if not isinstance(job, dict):
                continue
            for entry in job.get("orphan_groups") or []:
                if orphan_alive(entry):
                    self.status("orphan", f"ORPHAN_GROUP job={job['key']} pgid={entry['pgid']} stage={entry['stage']}")

    # the outbox drain (B14 step 5) -----------------------------------------
    def drain(self):
        """Between phase B and phase C: each job with an outbox, terminal
        jobs included, under its own job lock (never the global lock), runs
        B6's drain with the pass's engine login and the job's tier memo. A
        job left when the time runs out is drained in the next pass. Then
        the park lines of plan 2.3 for each job in waiting_operator."""
        gh_real = ff.which_real("gh")
        login = None
        for n, job in jobs.jobs(self.paths):
            if not isinstance(job, dict):
                continue
            odir = os.path.join(jobs.job_dir(self.paths, n), "outbox")
            if not os.path.lexists(odir):
                continue
            if _linked_dir(odir):
                # A link or something other than a folder is never listed
                # here; the drain says why the job's writes wait
                # (OUTBOX_UNREADABLE) without reading through it.
                has = True
            else:
                try:
                    has = any(x.endswith(".json") for x in os.listdir(odir))
                except OSError:
                    # A folder that cannot be listed: the drain gives its
                    # OUTBOX_UNREADABLE reason=unlisted line.
                    has = True
            if not has:
                continue
            if not self.enough():
                break
            if login is None:
                login = self.engine_login()
                if login is None or not gh_real:
                    self.status("other", "ENGINE_LOGIN_UNKNOWN next: check gh auth status in "
                                         f"{self.paths.main}" if login is None else "PAUSED gh_not_found")
                    break
            try:
                with jobs.job_lock(self.paths, n, timeout=self.lock_wait()):
                    current = jobs.read_job(self.paths, n)
                    if not isinstance(current, dict):
                        continue
                    jp = JobPass(self, n, current)
                    for line in fgithub.drain(self.paths, current, gh_real, lambda k, jp=jp: jp.tiers()(k), login,
                                              enough=self.enough):
                        self.status("other", line)
            except Refused as r:
                if not str(r).startswith("lock_timeout"):
                    self.status("other", f"FACTORY_REFUSED={r} job=issue-{n}")
        if self._login is None:
            # The pass read the login and the read failed (a row's write
            # needed it): say so even when no job had an item to drain
            # (plan R95, Inferred: the line names the pass, not an item).
            self.status("other", f"ENGINE_LOGIN_UNKNOWN next: check gh auth status in {self.paths.main}")
        for n, job in jobs.jobs(self.paths):
            if not isinstance(job, dict) or job.get("state") != "waiting_operator":
                continue
            pi = job.get("pending_intent")
            if isinstance(pi, dict):
                self.status("other", f"WAITING_OPERATOR job={job['key']} intent={pi.get('id')} kind={pi.get('kind')} "
                                     f"keys={','.join(pi.get('key') or [])} next: flow-factory.sh confirm "
                                     f"{pi.get('id')} in a terminal, or change the key")
            elif job.get("reason") == "tier_confirm":
                self.status("other", f"WAITING_OPERATOR job={job['key']} reason=tier_confirm "
                                     f"keys={','.join(job.get('pending_keys') or [])} next: change the key, or "
                                     f"confirm from an interactive executor in default mode")

    # person items (plan 1c B15) ------------------------------------------
    def person_items(self):
        """The lines of the person items for the interactive executor, none
        for the headless one (Inferred). An item is read from the jobs' state
        as it is at the end of the pass: the ones the handlers recorded first,
        then each held question (fquestions.held_ids) and each waiting_operator
        job's pending intent, so an item a headless pass or an earlier pass
        made is shown too, and one a later step settled is not. The notices a
        drain parked for a confirm outside waiting_operator are listed as
        confirm items too. An item that cannot be read is left out, so the
        pass's lines still print."""
        if self.executor != "interactive":
            return []
        found = [(n, j) for n, j in jobs.jobs(self.paths) if isinstance(j, dict)
                 and self.table.kind(j.get("state")) != "terminal"]
        cands = list(self.items)
        for n, job in found:
            try:
                cands += [("ask", n, q) for q in fquestions.held_ids(self.paths, job)]
                pi = job.get("pending_intent")
                if job.get("state") == "waiting_operator" and isinstance(pi, dict) and isinstance(pi.get("id"), str):
                    cands.append(("confirm", n, pi["id"]))
                cands += [("confirm", n, i) for i in self.confirm_notice_ids(n, job)]
                if job.get("state") == "needs_spec_approval":
                    cands.append(("spec", n, job.get("key")))
            except Exception:
                # An item that cannot be read is left out; the pass has
                # already written its state, and its lines must still print.
                continue
        by_n = dict(found)
        out, seen = [], set()
        for kind, n, ident in cands:
            job = by_n.get(n)
            if (kind, ident) in seen or job is None:
                continue
            try:
                if kind == "ask":
                    lines = self.ask_lines(job, ident)
                elif kind == "spec":
                    lines = self.spec_lines(job)
                else:
                    lines = self.confirm_lines(job, ident)
            except Exception:
                lines = None
            if lines:
                seen.add((kind, ident))
                out += lines
        return out

    def spec_lines(self, job):
        """For a job in needs_spec_approval with a recorded spec hash:
        `spec <key>` and one line with the hash, the spec file, the commit
        the hash was taken at and the question id of a redraft
        (fspec.question_id, round spec_round + 1), when this pass's executor
        can confirm;
        otherwise the approval as one `run in a terminal:` line, as
        confirm_lines prints a confirm (design interactive_executor item 2)."""
        h = job.get("spec_hash")
        if job.get("state") != "needs_spec_approval" or not isinstance(h, str):
            return None
        if not self.executor_can_confirm(job.get("state")):
            return [f"run in a terminal: flow-factory.sh approve-spec {job['key']} --spec-hash {h}"]
        k = int(job.get("spec_round") or 0) + 1
        return [f"spec {job['key']}",
                f"spec_hash={h} spec_file={job.get('spec_file')} spec_commit={job.get('spec_commit')} "
                f"question={fspec.question_id(job, k)}"]

    def ask_lines(self, job, qid):
        """`ask <qid>` and the question as the clone's store holds it, fenced
        as worker text and capped (fquestions.notice_lines; T:67), while its
        hold is held for the job's current directive; the hold record's text
        when the store cannot be read."""
        if qid not in fquestions.held_ids(self.paths, job):
            return None
        stored = fquestions.read_store(self.paths, job, only=qid).records.get(qid)
        if not isinstance(stored, dict):
            rec = fquestions.hold_of(self.paths, job["key"], qid) or {}
            stored = {"situation": rec.get("text") or "", "options": []}
        return [f"ask {qid}"] + fquestions.notice_lines(stored)

    def confirm_notice_ids(self, n, job):
        """The ids of the job's outbox notices that wait for a confirm outside
        waiting_operator (the person module's "notice" case: a non-blocking
        item the drain parked, not confirmed, sent or dropped, in a state
        that is not terminal), in name order. A linked or missing J/outbox
        gives none."""
        import _flow_factory_person as fperson
        jdir = jobs.job_dir(self.paths, n)
        odir = os.path.join(jdir, "outbox")
        if _linked_dir(odir) or not os.path.isdir(odir):
            return []
        out = []
        for name in sorted(os.listdir(odir)):
            iid = name[:-len(".json")] if name.endswith(".json") else None
            if not iid or not fperson.ITEM_ID.match(iid):
                continue
            where = fperson._Intent(iid, os.path.join(odir, name), os.path.join(jdir, "events.jsonl"), n, job)
            changed, item, _rec, _body, h = fperson._check_intent(where)
            if changed is None and fperson._confirm_case(self.table, job, iid, item, h) == "notice":
                out.append(iid)
        return out

    def confirm_lines(self, job, iid):
        """For an intent the person can confirm now (the person module's
        _confirm_case gives release, the job's pending intent while it waits
        in waiting_operator, or notice): `confirm <intent>` and the
        confirm-notice template filled with the intent block status --intent
        prints (the stored literal and body, fenced, and the recorded
        sha256), when this pass's executor can confirm (T:40,
        executor_can_confirm); otherwise one `run in a terminal:` line
        (design interactive_executor L5, L45). An intent that no longer
        matches its recorded hash gives no item. A held push, which is no
        outbox item (design-step E-16) and has no stored command or hash, is
        shown by the person module's held_block (its commit, branch and
        refspec, as status --intent prints them) while the job waits on it
        with the recorded sha, inside the confirm-push-notice template,
        which names the commit, the branch and the checks release_push and
        the push make (the clone's HEAD, the job's branch, the protected
        check), never a stored command."""
        import _flow_factory_person as fperson
        where = fperson._find_intent(self.paths, iid)
        if where.n is None or where.job.get("key") != job.get("key"):
            return None
        if where.held is not None:
            if fperson.held_changed(where, job) is not None or fperson.held_case(job, iid) != "release":
                return None
            lines = fperson.held_block(where, job)
            # held_case "release" means the job waits on this intent, so the
            # branch held_block shows is the pending intent's.
            template = "confirm-push-notice"
            push = {"sha": fperson._show(str(where.held.get("sha"))),
                    "branch": fperson._show(str(job["pending_intent"].get("branch")))}
        else:
            changed, item, recorded, body, h = fperson._check_intent(where)
            if changed is not None or fperson._confirm_case(self.table, job, iid, item, h) not in ("release", "notice"):
                return None
            lines = fperson.intent_block(where, item, recorded, body)
            template, push = "confirm-notice", {}
        if not self.executor_can_confirm(job.get("state")):
            return [f"run in a terminal: flow-factory.sh confirm {iid}"]
        block = "\n".join(lines)
        values = {"intent": block, "id": iid, "job": job["key"], **push}
        text = fintake._PLACEHOLDER.sub(lambda m: values.get(m.group(1), m.group(0)),
                                        fintake._load_template(template))
        return [f"confirm {iid}"] + text.rstrip("\n").split("\n")

    # output ----------------------------------------------------------------
    def result(self):
        """(final word, status lines, person item lines) of the pass, in the
        order next prints them (plan 1c B15: B17's run reads them in
        process)."""
        try:
            self.lines["probe"] = staleness.status_lines(self.paths.fdir, jobs.setting) + self.lines["probe"]
        except Refused as r:
            self.status("probe", f"FACTORY_REFUSED={r}")
        self.orphan_lines()
        word = self.final_word()
        items = self.person_items()
        return word, [line for g in GROUPS for line in self.lines[g]], items

    def output(self):
        """Print the pass's result; the exit status: 3 when the table refused
        a move in the pass, else 0."""
        print_result(self.result())
        return 3 if self.refused else 0


_directive_path = jobs.directive_path
_lease_path = jobs.lease_path
_result_path = jobs.result_path
_report_path = jobs.report_path


def _result_present(paths, n, did):
    """Whether the directive's result file is there: a regular file in a
    J/results that is not a symbolic link. A linked J/results, or a result
    that is itself a link, is treated as absent, so a link cannot mark a
    directive finished (journal wave 4, linked job folders)."""
    path = _result_path(paths, n, did)
    rdir = os.path.dirname(path)
    if os.path.islink(rdir) or os.path.islink(path):
        return False
    return os.path.lexists(path)


def _live_lease_found(paths):
    """Whether a job folder's own J/directives holds a live lease: one that
    is not revoked and whose launcher runs with the start time it records
    (the rule of the caller module's live_leases). A job folder or a
    J/directives that is a link or not a folder is not read through, and a
    lease file that is itself a link is not read (journal wave 4, linked job
    folders): a lease found that way is not the job's. A folder that cannot
    be listed holds no lease that can be read."""
    jroot = os.path.join(paths.fdir, "jobs")
    if _linked_dir(jroot):
        return False
    try:
        folders = sorted(os.listdir(jroot))
    except OSError:
        return False
    for name in folders:
        jdir = os.path.join(jroot, name)
        ddir = os.path.join(jdir, "directives")
        if _linked_dir(jdir) or _linked_dir(ddir):
            continue
        try:
            files = sorted(os.listdir(ddir))
        except OSError:
            continue
        for x in files:
            if not x.endswith(".lease.json"):
                continue
            lease = _read_json(os.path.join(ddir, x))
            if isinstance(lease, dict) and lease.get("revoked_at") is None \
                    and fcaller._alive(lease.get("launcher_pid"), lease.get("launcher_start")):
                return True
    return False


# The job-level launch refusals that may clear without a person's action in
# the engine (plan B8 step 3a): a job whose current directive was refused for
# one of them gets a new directive only syncIntervalSeconds after it.
BOUNDED_REFUSALS = ("worker_config_loading", "worker_token_missing", "worker_token_unchecked", "sandbox_unavailable",
                    "fetch_failed", "worker_tmp_refused", "gate_settings_unreadable")


def last_refusal(paths, n, did):
    """(time, detail) of the last launch_not_started event of directive did
    in J/events.jsonl, or None."""
    path = os.path.join(jobs.job_dir(paths, n), "events.jsonl")
    found = None
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            for line in f:
                if '"launch_not_started"' not in line or did not in line:
                    continue
                try:
                    e = json.loads(line)
                except ValueError:
                    continue
                if isinstance(e, dict) and e.get("type") == "launch_not_started" and e.get("directive") == did:
                    found = (e.get("time"), e.get("detail") or e.get("reason") or "")
    except OSError:
        return None
    return found


def launch_record_path(paths, n, did):
    return os.path.join(jobs.job_dir(paths, n), "results", did + ".launch")


def launch_log_path(paths, n, did):
    return os.path.join(jobs.job_dir(paths, n), "results", did + ".launch.log")


def launch_log_open(paths, n, did):
    """A write descriptor for J/results/<id>.launch.log, emptied, opened
    without following a link; None when J/results is linked or cannot be
    made, or the log cannot be opened."""
    rdir = os.path.join(jobs.job_dir(paths, n), "results")
    try:
        if _linked_dir(jobs.job_dir(paths, n)) or _linked_dir(rdir):
            return None
        jobs._ensure(paths, rdir)
        return os.open(launch_log_path(paths, n, did),
                       os.O_WRONLY | os.O_CREAT | os.O_TRUNC | os.O_NOFOLLOW | getattr(os, "O_CLOEXEC", 0), 0o600)
    except (OSError, Refused):
        return None


def launch_log_line(paths, n, did):
    """The launch's last non-empty output line (its refusal), at most 300
    characters with control characters replaced, or "no output"."""
    path = launch_log_path(paths, n, did)
    try:
        fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW)
    except OSError:
        return "no output"
    try:
        size = os.fstat(fd).st_size
        os.lseek(fd, max(0, size - 65536), os.SEEK_SET)
        data = os.read(fd, 65536)
    except OSError:
        data = b""
    finally:
        os.close(fd)
    lines = [x.strip() for x in data.decode("utf-8", "replace").splitlines() if x.strip()]
    if not lines:
        return "no output"
    return re.sub(r"[\x00-\x1f\x7f]", "?", lines[-1])[:300]


def launch_ended(record):
    """Whether the launch a launch record names has ended: its exit status was
    seen at spawn, or its pid no longer runs with the recorded start time.
    False when the record cannot tell (no record, no start time)."""
    if not isinstance(record, dict):
        return False
    if isinstance(record.get("exit"), int) and not isinstance(record.get("exit"), bool):
        return True
    pid, start = record.get("pid"), record.get("start")
    if not isinstance(pid, int) or isinstance(pid, bool) or pid <= 1 or not isinstance(start, str):
        return False
    return fcaller.lstart(pid) != start


def directive_open(paths, n, did):
    """Whether the job's current directive is still running or about to: it
    exists, has no result, its lease (when there is one) is not revoked, and
    no launch refusal is recorded on it. A finished directive is any other."""
    if not did:
        return False
    directive = _read_json(_directive_path(paths, n, did))
    if not isinstance(directive, dict):
        return False
    if directive.get("not_started_reason"):
        return False
    if _result_present(paths, n, did):
        return False
    lease = _read_json(_lease_path(paths, n, did))
    if isinstance(lease, dict) and lease.get("revoked_at") is not None:
        return False
    return True


# ---------------------------------------------------------------- one job

class JobPass:
    """One job's share of the pass, under its job lock."""

    def __init__(self, p, n, job, holds=None, open_jobs=None, holders=None):
        self.p = p
        self.paths = p.paths
        self.n = n
        self.job = job
        self.key = job["key"]
        self.jdir = jobs.job_dir(p.paths, n)
        self.moved = False
        # True once decide() returned "failed" or "blocked" in this pass: a
        # fact could not be read (FactFailed), an effect failed
        # (EFFECT_FAILED), or the event reads a fact not built yet
        # (BLOCKED_UNBUILT). Phase B then keeps the job out of phase C.
        self.failed = False
        self.holds = p.holds if holds is None else holds
        self.open_jobs = p.open_jobs if open_jobs is None else open_jobs
        # Phase C's rescan under the global lock, whose slot indexes a launch
        # takes the lowest free one from (create_directive).
        self.holders = holders
        self._clone = None
        self._clone_event = False
        self.group_gone = True
        self.unvouched = True
        # The stored pending event's facts and raise time, for the
        # via_comment and retry_by_triage_only callables and the re-vouch
        # input (B14 step 4); empty for an engine event.
        self.pending_facts = {}
        self.event_at = None
        self.ctx_args = {}
        self.blocked = set()
        # The spec at the clone's HEAD, read once in the pass's fact step,
        # before any event of the pass is applied (design-step D-18).
        self._spec_head = None
        # The prelaunch protected check's answer, once per pass (E-08).
        self._prelaunch = None
        # H as Context.prepush read it in the main checkout, kept for the
        # rest of the decision (design-step E-13, E-16).
        self.push_head = None
        # The stored pending event being decided (its file name and record),
        # so a StageFails can replace it (design-step E-12).
        self.pending_name = None
        self.pending_rec = None
        # The id of the intent whose held result replay() is deciding now
        # (design-step E-16), else None.
        self.replaying = None
        # The review count of the review result being decided, (directive id,
        # count), and the last marker agreement read (#359 F-14, F-16).
        self._review_count = None
        self.marker_result = None

    # facts -------------------------------------------------------------
    def clone_facts(self):
        """(clone_config_changed, tree_dirty), computed once per pass (and
        again after the tree changed): the config comparison first, then the
        nested repositories, then the names of HEAD's tree that are not
        valid UTF-8 (checkout_unwritable), then tree_dirty only when none
        found one."""
        if self._clone is not None:
            return self._clone
        wt = self.job.get("worktree")
        if not isinstance(wt, str) or not os.path.isdir(wt):
            self._clone = (False, False)
            return self._clone
        copy_dir = os.path.join(self.jdir, "clone-config")
        found = None
        try:
            c = fgit.config_changed(wt, copy_dir)
            if c is not None:
                found = ("config", c[0], c[1])
            else:
                nested = fgit.nested_repositories(self.paths.fdir, wt)
                if nested:
                    found = ("nested", nested[0])
                else:
                    # Before tree_dirty, so a dirty tree cannot hide it: a
                    # committed name the launcher's fresh reset could not
                    # write (checkout_unwritable) parks the job as a nested
                    # repository does. A failed listing parks below.
                    name = self.unwritable_name(wt, copy_dir)
                    if name is not None:
                        found = ("unwritable", name)
        except fgit.CloneConfigChanged as e:
            found = ("config", e.file, e.key)
        except fgit.GitTimedOut as e:
            # Out of the pass's time: not an answer either way, and no reason
            # to park; the event waits for the next pass.
            self.p.status("other", f"GIT_TIMED_OUT job={self.key} {e}")
            raise FactFailed(str(e)) from e
        except fgit.GitFailed as e:
            # Never read a failed scan as "no nested repository": park.
            found = ("failed", str(e))
        dirty = False
        if found is None:
            try:
                # The job's state is the stage whose allowed paths apply
                # (design-step D-14), so the fact and the launcher's
                # clean-tree check list the same paths.
                dirty = fgit.tree_dirty(self.paths.fdir, wt, copy_dir, self.n, self.job.get("goal_id"),
                                        self.job.get("state"))
            except fgit.CloneConfigChanged as e:
                found = ("config", e.file, e.key)
            except fgit.GitFailed as e:
                self.p.status("other", f"GIT_FAILED job={self.key} {e}")
                raise FactFailed(str(e)) from e
        if found is not None:
            self.clone_changed_line(wt, found)
        self._clone = (found is not None, dirty)
        return self._clone

    def unwritable_name(self, wt, copy_dir):
        """The first path of HEAD's tree in the clone, in git's order, that
        is not valid UTF-8, shown as the launcher's checkout_unwritable
        refusal shows it (each byte that is not UTF-8 as U+FFFD, then the
        status cleaning of control and format characters); None when every
        name is valid UTF-8. The names come from HEAD's tree, never the
        working tree or the clone's index. Raises GitFailed."""
        for name in fgit.tree_names(self.paths.fdir, wt, copy_dir):
            try:
                name.decode("utf-8")
            except UnicodeDecodeError:
                import _flow_factory_person as fperson
                return fperson._show(name.decode("utf-8", "replace"))
        return None

    def clone_changed_line(self, wt, found):
        if found[0] == "config":
            _, f, k = found
            self.p.status("clone", jobs.clone_changed_line(self.key, wt, self.jdir, f, k))
            ev = {"file": f, "key": k}
        elif found[0] == "nested":
            self.p.status("clone", f"NESTED_REPOSITORY job={self.key} path={found[1]}")
            ev = {"nested_repository": found[1]}
        elif found[0] == "unwritable":
            self.p.status("clone", f"CHECKOUT_UNWRITABLE job={self.key} path={found[1]}")
            ev = {"checkout_unwritable": found[1]}
        else:
            msg = found[1]
            if msg.startswith("nested_repository_scan_limit"):
                self.p.status("clone", f"NESTED_REPOSITORY_SCAN_LIMIT job={self.key} dir={msg.split(': ', 1)[-1]}")
            else:
                self.p.status("clone", f"GIT_FAILED job={self.key} {msg}")
            ev = {"git_failed": msg}
        if not self._clone_event:
            self._clone_event = True
            jobs.append_event(self.paths, self.n, dict({"type": "clone_config_changed", "job": self.key,
                                                        "pass": self.p.pass_id}, **ev))

    # 1b fact inputs (plan 5.3 Fact inputs, B14 steps 0 and 3) ----------------
    def tiers(self):
        """The job's tier resolver for this pass: the first call fetches
        origin/<base> into the main checkout (design worker_github_access
        L10), then reads the four sources once. A job with no base, a failed
        fetch or a ref that does not resolve reads the project source as
        confirm (plan 3.1), with one status line."""
        memo = self.p.tier_memo
        if self.n not in memo:
            base = self.job.get("base")
            ref = ftiers.base_ref(self.job)
            shown = base if isinstance(base, str) and base else "-"
            if ref is None:
                self.p.status("other", f"BASE_REF_UNRESOLVED job={self.key} ref=origin/{shown}")
                self.p.base_memo[self.n] = (False, f"base_invalid {base!r}")
            else:
                ok, why = ftiers.fetch_base(self.paths.main, base, self.paths.fdir)
                # Only this fetch's result is kept for the checks that read B
                # (E-02 step 1); nothing they do changes tier resolution.
                self.p.base_memo[self.n] = (ok, why)
                if not ok:
                    self.p.status("other", f"BASE_FETCH_FAILED job={self.key} ref=origin/{base} {why}")
                    ref = None
            t = ftiers.resolver(self.paths.main, ref, self.paths.fdir)
            if ref is not None and str(t.base_problem or "").startswith("ref_unresolved"):
                self.p.status("other", f"BASE_REF_UNRESOLVED job={self.key} ref=origin/{base}")
            memo[self.n] = t
        return memo[self.n]

    def base_sha(self):
        """B for this pass's checks (design-step E-02 step 1): the commit the
        main checkout's refs/remotes/origin/<base> names after tiers()'s one
        base fetch of the pass (run first when no fetch ran yet). A failed
        fetch or a ref that does not resolve raises CannotCheck: never read
        as "no change"."""
        if self.n not in self.p.base_memo:
            self.tiers()
        ok, why = self.p.base_memo.get(self.n, (False, "no base fetch"))
        if not ok:
            raise ff.CannotCheck(why or "fetch_failed", "fetch")
        base = self.job.get("base")
        b = fgit._commit_in(self.paths.fdir, self.paths.main, f"refs/remotes/origin/{base}")
        if b is None:
            raise ff.CannotCheck(f"base_unresolved refs/remotes/origin/{base}", "git")
        return b

    def outbox_linked(self):
        """Whether J/outbox is a symbolic link or something other than a
        folder. Such an outbox is treated as not found at every read and
        write of the row paths, as the drain and the person commands treat
        it (journal wave 4, linked folders): its items are never read,
        run, saved or listed. A linked item file inside a real folder is
        already not found by the GitHub writes module's reader."""
        return _linked_dir(os.path.join(self.jdir, "outbox"))

    def pending_item(self, iid):
        """The job's outbox item iid as recorded. Raises IntentUnknown when
        J/outbox is a link or the item does not read or validate, and the
        GitHub writes module's IntentChanged when it is not the item its
        intent_recorded line records (check_item)."""
        if self.outbox_linked():
            raise IntentUnknown(iid)
        item = fgithub._valid(os.path.join(self.jdir, "outbox", f"{iid}.json"), iid, self.key) \
            if isinstance(iid, str) and "/" not in iid else None
        if item is None:
            raise IntentUnknown(iid)
        changed = fgithub.check_item(os.path.join(self.jdir, "events.jsonl"), item)
        if changed:
            raise changed
        return item

    def confirm_writes(self, writes):
        """Context.confirm_writes: B7's confirm keys of the winner's writes,
        through the job's tier memo. A confirmed intent behind a linked
        J/outbox covers no write kind; the marker kinds made for the
        decided result's directive (ctx.args) are covered (design-step
        F-17). The push credit (design-step E-16)
        compares with the commit this decision would push: the H
        Context.prepush kept, or, when it did not run (a seam gave
        prepush_fails), main_view's H read here only when push is among the
        writes and its key resolves to confirm; an H that cannot be read
        leaves push not covered."""
        job = dict(self.job, confirmed_intent=None) if self.outbox_linked() else self.job
        push_sha = None
        if "push" in writes:
            push_sha = self.push_head
            if push_sha is None and self.tiers()("push") == "confirm":
                try:
                    push_sha = self.push_sha()
                except (fgit.GitFailed, fgit.CloneConfigChanged, Refused, OSError, ValueError):
                    push_sha = None
        return ftiers.confirm_writes(list(writes), job, self.tiers(), fdir=self.paths.fdir, push_sha=push_sha,
                                     directive=self.ctx_args.get("directive"))

    def issue_facts(self):
        entry = self.p.issue_sync.get(self.n)
        if entry is None:
            raise FactFailed(f"no issue sync for {self.key} in this pass")
        return fissue.facts(entry["snapshot"], self.job, jobs.setting)

    def revouch_input(self, snapshot, waiting):
        """ctx.sync["revouch"]: the sha256 of each waiting untrusted reply
        (plan 5.3 Context), less a reply edited at or after the time of the
        event being applied, or edited at a time that cannot be read (R7:
        the person vouched for the text as it was when they asked)."""
        floor = _epoch(self.event_at) if self.event_at else None
        edits = snapshot.get("edits") if isinstance(snapshot.get("edits"), dict) else {}
        bodies = {c.get("id"): c.get("body") for c in snapshot.get("comments") or []}
        created = {c.get("id"): c.get("created_at") for c in snapshot.get("comments") or []}
        out = {}
        for cid in waiting:
            body = bodies.get(cid)
            if not isinstance(body, str):
                continue
            if self.event_at is not None:
                # A reply posted at or after the retry was not seen by the
                # person who retried, so it is not re-vouched either
                # (Inferred, the same reading as R7).
                at = _epoch(created.get(cid))
                late = floor is None or at is None or at >= floor
                for e in edits.get(f"comment:{cid}") or []:
                    at = _epoch(e.get("edited_at")) if isinstance(e, dict) else None
                    if floor is None or at is None or at >= floor:
                        late = True
                if late:
                    continue
            out[str(cid)] = ftext.body_sha256(body)
        return out

    def sync_values(self):
        """ctx.sync for one decision (plan 5.3 Context): a dict in every
        decision; revouch, answers and untrusted_replies only when the job
        has a complete issue-sync entry this pass."""
        sync = {"pending_keys": None}
        entry = self.p.issue_sync.get(self.n)
        if entry is not None:
            trusted, untrusted = fissue.needs_info_answers(entry["snapshot"], self.job)
            sync["answers"] = list(trusted)
            sync["untrusted_replies"] = list(untrusted)
            sync["revouch"] = self.revouch_input(entry["snapshot"], untrusted)
        return sync

    def built_1b(self, sync):
        job = self.job

        def issue_fact(name):
            return lambda: bool(self.issue_facts()[name])

        def pending_bool(name):
            def f():
                v = self.pending_facts.get(name) if isinstance(self.pending_facts, dict) else None
                return v if isinstance(v, bool) else False
            return f

        def tier_confirm_blocking():
            try:
                keys = ftiers.confirm_path_keys(self.paths.main, None, self.job, tiers=self.tiers())
            except ValueError as e:
                raise FactFailed(str(e)) from e
            # Row 40b's pending_keys handler reads the keys found in this
            # decision (plan 5.3 Context).
            sync["pending_keys"] = list(keys)
            return bool(keys)

        def intent_key_not_confirm():
            if not isinstance(self.job.get("pending_intent"), dict):
                return False
            return ftiers.intent_key_not_confirm(self.paths.main, None, self.job, tiers=self.tiers())

        def intent_effect_observed():
            pi = self.job.get("pending_intent")
            if not isinstance(pi, dict):
                return False
            if pi.get("kind") == "push":
                # A held push is no outbox item: observed when the PR head
                # the sync read this pass is its commit (design-step E-16).
                return isinstance(pi.get("sha"), str) and self.p.pr_heads.get(self.n) == pi["sha"]
            # An item that is not found, or is not the one recorded, has no
            # effect of its own to observe (T:facts.intent_effect_observed:
            # the pending intent's effect). It is false, with a status line
            # in every pass, so the job's other exits still apply and the
            # park is not silent (plan 5.2, "Outbox file edited").
            try:
                self.pending_item(pi.get("id"))
            except (IntentUnknown, fgithub.IntentChanged) as e:
                head, _, tail = e.line.partition(" ")
                self.p.status("other", f"{head} job={self.key}" + (f" {tail}" if tail else ""))
                return False
            login = self.p.engine_login()
            gh_real = ff.which_real("gh")
            if login is None or not gh_real:
                raise FactFailed("engine login unknown" if login is None else "gh not found")
            try:
                return fgithub.lookup(gh_real, self.job, pi.get("id"), login, paths=self.paths) is not None
            except fgithub.ReadFailed as e:
                raise FactFailed(f"lookup {e}") from e

        out = {f: issue_fact(f) for f in ("untrusted_edit", "needs_info_answer", "untrusted_needs_info_answer",
                                           "cancel_signal", "untrusted_close", "dependency_open")}
        out.update({"via_comment": pending_bool("via_comment"),
                    "retry_by_triage_only": pending_bool("retry_by_triage_only"),
                    "tier_confirm_blocking": tier_confirm_blocking,
                    "intent_key_not_confirm": intent_key_not_confirm,
                    "intent_effect_observed": intent_effect_observed})
        del job
        return out

    def held_question(self, args):
        """T:facts.held_question: the hold record of this job for the
        pending answer's qid is held, and its directive is the job's current
        one (plan 1c B12)."""
        rec = fquestions.hold_of(self.paths, self.key, (args or {}).get("qid"))
        did = self.job.get("directive")
        return isinstance(rec, dict) and rec.get("hold") == "held" and isinstance(did, str) \
            and rec.get("directive") == did

    def failure_needs_person(self, result):
        """T:facts.failure_needs_person: the result is a prepare directive's
        (the directive it names has kind directive and stage prepare) and its
        terminal_reason is a kind a retry cannot change (design step
        invariant 10). The result's kind is read, never the live tree
        (map-seams R5)."""
        if not isinstance(result, dict) or result.get("terminal_reason") not in PREPARE_PERSON_KINDS:
            return False
        did = result.get("directive")
        if not isinstance(did, str) or did != self.job.get("directive"):
            return False
        directive = _read_json(_directive_path(self.paths, self.n, did))
        return isinstance(directive, dict) and directive.get("kind") == "directive" \
            and directive.get("stage") == "prepare"

    def built(self, sync=None, args=None, result=None):
        job = self.job
        concurrency = self.p.num("concurrency", 1, 1, maximum=4, clamp=True)
        max_open = self.p.num("maxOpenJobs", 5, 1)
        changes = job.get("pending_changes") or []
        return dict(self.built_1b(sync if sync is not None else {"pending_keys": None}), **{
            "probes_stale": lambda: bool(self.p.platform()["stale"]),
            "clone_config_changed": lambda: self.clone_facts()[0],
            "tree_dirty": lambda: self.clone_facts()[1],
            "slot_free": lambda: self.holds < concurrency and self.open_jobs < max_open,
            "slot_available": lambda: job.get("holds_slot") is True or self.holds < concurrency,
            "orphan_group_alive": lambda: any(orphan_alive(e) for e in job.get("orphan_groups") or []),
            "group_gone": lambda: bool(self.group_gone),
            "unvouched_session_action": lambda: bool(self.unvouched),
            "pr_exists": lambda: isinstance(job.get("pr"), int) and not isinstance(job.get("pr"), bool),
            "pr_merged_by_person": lambda: "pr_merged_by_person" in changes,
            "pr_closed_by_person": lambda: "pr_closed_by_person" in changes,
            "foreign_head_change": lambda: "foreign_head_change" in changes,
            "interactive_presence": self.p.interactive_presence,
            "executor_can_confirm": lambda: self.p.executor_can_confirm(job.get("state")),
            "held_question": lambda: self.held_question(args),
            "failure_needs_person": lambda: self.failure_needs_person(result),
            "spec_approval_required": self.spec_fact("spec_approval_required", self.spec_approval_required),
            "spec_change_needs_approval": self.spec_fact("spec_change_needs_approval",
                                                         self.spec_change_needs_approval),
            "approval_matches_current": self.spec_fact("approval_matches_current",
                                                       lambda: self.approval_problem(args) is None),
            "build_criteria_changed": self.spec_fact("build_criteria_changed",
                                                     lambda: self.build_criteria_changed(result)),
            "prelaunch_protected_failed": self.spec_fact("prelaunch_protected_failed", self.prelaunch_failed),
            "protected_change": self.spec_fact("protected_change", lambda: self.protected_change(result)),
            "gate_commands_missing": self.spec_fact(
                "gate_commands_missing", lambda: self.gate_record(result)["result"] == "gate_commands_missing"),
            "gate_pass": self.spec_fact("gate_pass", lambda: self.gate_record(result)["result"] == "pass"),
            "diff_risk_needs_approval": self.spec_fact("diff_risk_needs_approval",
                                                       lambda: self.diff_risk_needs_approval(result)),
            "gate_at_head": self.spec_fact("gate_at_head", self.gate_at_head),
            "valid_review_at_head": self.fact_1f("valid_review_at_head", lambda: self.review_valid(args, result)),
            "ledger_passes": self.fact_1f("ledger_passes", lambda: self.ledger_passes(args, result)),
            "escalated": self.fact_1f("escalated", lambda: bool(self.review_count(args)["escalated"])),
            "unresolved_findings": self.fact_1f("unresolved_findings",
                                                lambda: bool(self.review_count(args)["unresolved"])),
            "head_moved": self.fact_1f("head_moved", lambda: self.head_moved(result)),
            "marker_agreement": self.fact_1f("marker_agreement", self.marker_agreement),
        })

    # 1e facts (design-step E-08, E-10, E-13) ------------------------------------
    def prelaunch_failed(self):
        """T:facts.prelaunch_protected_failed (E-08): the protected check of
        committed content before any launch, of any kind, once per pass.
        False with no git run when the job has no clone folder or no prepare
        copy of the clone config (J/clone-config); otherwise main_view at
        this pass's B, then the check with when=launch. A check that cannot
        run raises (CannotCheck), so the event waits."""
        if self._prelaunch is not None:
            return self._prelaunch
        wt = self.job.get("worktree")
        copy_dir = fgit._job_copy_dir(self.paths.fdir, self.job)
        if not isinstance(wt, str) or not os.path.isdir(wt) or copy_dir is None or not os.path.isdir(copy_dir):
            self._prelaunch = False
            return False
        import _flow_factory_gate as fgate
        found = fgate.prelaunch_check(self.paths.fdir, self.job, self.paths, base_sha=self.base_sha())
        if not found:
            # The finding clone_facts parks on after a stage: a committed
            # name the launcher would refuse checkout_unwritable. Counted
            # here so row 43p holds the launch instead of starting one the
            # launcher refuses on every pass. A failed listing raises, so
            # the event waits (spec_fact); it is never read as no finding.
            name = self.unwritable_name(wt, copy_dir)
            if name is not None:
                self.clone_changed_line(wt, ("unwritable", name))
                found = True
        self._prelaunch = bool(found)
        return self._prelaunch

    def prepush_failed(self):
        """Context.prepush (E-13): the protected check right before a push,
        main_view at this pass's B and the check with when=push. H, as read
        in the main checkout, is kept on the JobPass for the rest of the
        decision. Raises CannotCheck when the check cannot run."""
        import _flow_factory_gate as fgate
        self.push_head = None
        view = fgit.main_view(self.paths.fdir, self.job, self.paths, base_sha=self.base_sha())
        if "clone_config" not in view:
            self.push_head = view["head_sha"]
        return bool(fgate.protected_violations(self.paths.fdir, self.job, self.paths, view, "push"))

    @staticmethod
    def gate_record(result):
        """The gate record of the gate stage result being decided (E-10);
        ValueError when the result carries none, so a fact is never guessed."""
        rec = result.get("gate") if isinstance(result, dict) else None
        if not isinstance(rec, dict) or rec.get("result") not in GATE_RESULTS:
            raise ValueError("gate_record_missing")
        return rec

    def protected_change(self, result):
        """T:facts.protected_change (E-10): a protected finding in the
        record, or a goal file whose hash is not the frozen one."""
        rec = self.gate_record(result)
        return bool(rec.get("protected_violations")) or rec.get("goal_hash_ok") is False

    def diff_risk_needs_approval(self, result):
        """T:facts.diff_risk_needs_approval (E-10, user answer
        q-20261215T115825Z-f12d38): the gate passed with a high (or unknown)
        diff risk and no approval names this head: job.spec_approval.head
        equals the record's H and job.spec_hash starts with the approval's
        spec_hash. A spec-stage approval (head null) does not count, and
        flow.factory.specApproval does not change the rule."""
        rec = self.gate_record(result)
        if rec["result"] != "pass":
            return False
        risk = rec.get("diff_risk")
        if not isinstance(risk, dict) or risk.get("level") not in ("high", "normal", "unknown"):
            raise ValueError("gate_diff_risk_missing")
        if risk["level"] == "normal":
            return False
        appr = self.job.get("spec_approval")
        if not isinstance(appr, dict):
            return True
        h, typed, spec = appr.get("head"), appr.get("spec_hash"), self.job.get("spec_hash")
        approved = isinstance(h, str) and h == rec.get("head_sha") and isinstance(typed, str) \
            and re.fullmatch(r"[0-9a-f]{12,64}", typed) is not None and isinstance(spec, str) \
            and spec.startswith(typed)
        return not approved

    def gate_at_head(self):
        """T:facts.gate_at_head (E-10): job.gate is a pass whose head_sha
        equals the clone's HEAD (read in the main checkout), the remote job
        branch (refs/remotes/origin/<branch> after main_view's own fetch of
        it) and the PR head the sync read this pass. Any one differing, the
        branch fetch failing or the PR head not read makes it false."""
        g = self.job.get("gate")
        if not isinstance(g, dict) or g.get("result") != "pass" or not fgit._hex_sha(g.get("head_sha")):
            return False
        h = g["head_sha"]
        view = fgit.main_view(self.paths.fdir, self.job, self.paths, base_sha=self.base_sha())
        if "clone_config" in view or view["head_sha"] != h or not view.get("branch_fetched"):
            return False
        branch = self.job.get("branch")
        remote = fgit._commit_in(self.paths.fdir, self.paths.main, f"refs/remotes/origin/{branch}")
        return remote == h and self.p.pr_heads.get(self.n) == h

    # 1f facts (#359 design-step F-14, F-16) -----------------------------------
    def fact_1f(self, name, fn):
        """A 1f fact's callable. A value that cannot be read is not guessed:
        the decision fails (FactFailed), its event waits, and one status line
        names the fact; a FactFailed the fact raised itself (a budget skip, a
        ready read failure it already reported) passes with no line. A
        StageFails (a body check_bodies refuses, a sync read that failed)
        passes to decide with the fact's name."""
        def f():
            try:
                return fn()
            except FactFailed:
                raise
            except ff.StageFails as e:
                e.fact = name
                raise
            except (fgit.GitFailed, fgit.CloneConfigChanged, Refused, OSError, ValueError) as e:
                self.p.status("blocked", f"FACT_UNAVAILABLE job={self.key} fact={name} {' '.join(str(e).split())}")
                raise FactFailed(str(e)) from e
        return f

    def fact_round(self):
        r = self.job.get("round")
        return r if isinstance(r, int) and not isinstance(r, bool) else 0

    def gate_record_at(self, head):
        """The gate record at head kept in the round folders: the file
        J/round-<k>/gate-<head>.json of the highest round k that holds one
        (one head can be gated in two rounds), or None. Never job.gate. A
        file there that does not read as an object raises ValueError."""
        if not fgit._hex_sha(head):
            return None
        try:
            names = os.listdir(self.jdir)
        except FileNotFoundError:
            return None
        rounds = sorted((int(m.group(1)) for m in map(re.compile(r"round-(0|[1-9][0-9]*)").fullmatch, names) if m),
                        reverse=True)
        for k in rounds:
            path = os.path.join(self.jdir, f"round-{k}", f"gate-{head}.json")
            if not os.path.lexists(path):
                continue
            rec = _read_json(path)
            if not isinstance(rec, dict):
                raise ValueError(f"gate_record_unreadable round-{k}")
            return rec
        return None

    def ledger(self):
        try:
            return fmarkers.ledger_entries(self.paths, self.job)
        except fmarkers.LedgerUnreadable as e:
            self.p.status("blocked", f"FACT_UNAVAILABLE job={self.key} fact=ledger {' '.join(str(e).split())}")
            raise FactFailed(str(e)) from e

    def review_route(self):
        """The route the review being decided ran under: J/round-<k>/route.env
        of its launch, k the job's round, with the six keys a ledger review
        entry records (design-step F-13). None of it is guessed: no file is
        StageFails marker_body_invalid route_missing."""
        import _flow_factory_launch as flaunch
        env = flaunch.read_env_file(os.path.join(self.jdir, f"round-{self.fact_round()}", "route.env"))
        if env is None:
            raise ff.StageFails("marker_body_invalid route_missing")
        runs = env.get("SECURITY_RUNS")
        return {"risk": env.get("ROUTE_RISK"), "security_runs": int(runs) if runs in ("1", "2") else None,
                "integration": env.get("INTEGRATION") == "on", "critic": env.get("CRITIC") == "on",
                "head": env.get("ROUTE_HEAD"), "basis": env.get("ROUTE_BASIS")}

    def review_count(self, args):
        """merge's count of the two bodies the review being decided would post
        after line 1, as check_bodies assembles them from the engine copies
        under J/review/<directive id>/ (the cycle marker taken out of the
        worker text, the tokens in prose broken, the canonical cycle line
        appended), never of the raw copies. No copies is StageFails
        marker_body_invalid copies_missing; a body check_bodies refuses
        raises its own StageFails."""
        did = (args or {}).get("directive")
        if self._review_count is not None and self._review_count[0] == did:
            return self._review_count[1]
        import _flow_factory_launch as flaunch
        texts = {}
        for name in ("review-body.md", "resolution-marker.md"):
            path = os.path.join(flaunch.review_copy_dir(self.paths, self.n, did), name) if isinstance(did, str) \
                and did else None
            if path is None or not os.path.lexists(path):
                raise ff.StageFails("marker_body_invalid copies_missing")
            try:
                texts[name] = _read_with_no_follow(path)
            except (JournalAtomicError, UnicodeDecodeError):
                raise ff.StageFails("marker_body_invalid copies_unreadable")
        try:
            rev = fmarkers.parse_cycle(texts["review-body.md"], "review")
            res = fmarkers.parse_cycle(texts["resolution-marker.md"], "resolution")
        except fmarkers.CycleInvalid as e:
            raise ff.StageFails(f"marker_body_invalid {e}")
        bodies = fmarkers.check_bodies(review=(texts["review-body.md"], fmarkers.cycle_line(rev)),
                                       resolution=(texts["resolution-marker.md"], fmarkers.cycle_line(res)))
        count = fmarkers.merge_count(bodies["review"], bodies["resolution"])
        self._review_count = (did, count)
        return count

    def heavy_enough(self, have, record):
        """F-14 (c): the route a review ran under is at least as heavy, on
        every axis, as the route computed from the gate record at H (a
        record with no usable categories gives the heaviest route, F-05)."""
        import _flow_factory_categories as fcat
        need = fcat.route(self.job, record, ftiers.review_routing(self.paths), None)
        if not isinstance(have, dict) or have.get("risk") not in fcat.LEVELS:
            return False
        runs = have.get("security_runs")
        return fcat.LEVELS.index(have["risk"]) >= fcat.LEVELS.index(need["risk"]) \
            and isinstance(runs, int) and runs >= need["security_runs"] \
            and (have.get("integration") is True or not need["integration"]) \
            and (have.get("critic") is True or not need["critic"])

    def review_valid(self, args, result):
        """T:facts.valid_review_at_head (F-14): (a) the latest engine-posted
        review entry has the job's round (null read as 0) and head_end H;
        (b) the latest ledger entry is not a resolution a rework stage posted
        after it; (c) a gate record at H exists and the entry's route is at
        least as heavy on every axis as the route computed from it; no
        record makes (c) false, never an error. H and the record per state:
        in gate the gate result being decided and its own record
        (gate_record), in review the result's head with the review's own
        entries as if posted, elsewhere job.head_sha; in review and
        elsewhere the record is gate_record_at(H)."""
        state = self.job.get("state")
        if state == "review":
            head = self.result_head(result)
            review = {"kind": "review", "round": self.fact_round(), "head_end": head, "route": self.review_route()}
            entries = [review, {"kind": "resolution", "stage": "review"}]
            record = self.gate_record_at(head)
        else:
            entries = self.ledger()
            review, _ = fmarkers.latest_pair(entries)
            if state == "gate":
                record = self.gate_record(result)
                head = record.get("head_sha")
            else:
                head = self.job.get("head_sha")
                record = self.gate_record_at(head)
        if review is None or review.get("round") != self.fact_round() or not fgit._hex_sha(head) \
                or review.get("head_end") != head:
            return False
        # (b): the latest entry, when it is not the review itself, comes after
        # it; a rework resolution there ends the review's validity.
        last = entries[-1]
        if last is not review and last.get("kind") == "resolution" and last.get("stage") == "rework":
            return False
        if record is None:
            return False
        return self.heavy_enough(review.get("route"), record)

    def ledger_passes(self, args, result):
        """T:facts.ledger_passes (F-14): the review is valid at H, and merge's
        count of the latest pair gives no unresolved id and an empty
        ESCALATED. In review the count is of the bodies the review would
        post (review_count); in every other state of the stored lists of
        latest_pair's two ledger entries (findings with its repeats,
        resolved, escalated), with no GitHub read."""
        if not self.review_valid(args, result):
            return False
        if self.job.get("state") == "review":
            c = self.review_count(args)
            return not c["unresolved"] and not c["escalated"]
        review, resolution = fmarkers.latest_pair(self.ledger())
        findings = [x for x in review.get("findings") or [] if isinstance(x, str) and x]
        resolved = [x for x in (resolution or {}).get("resolved") or [] if isinstance(x, str) and x]
        escalated = [x for x in (resolution or {}).get("escalated") or [] if isinstance(x, str) and x]
        left = {}
        for x in resolved:
            left[x] = left.get(x, 0) + 1
        unresolved = []
        for x in findings:
            if left.get(x, 0) > 0:
                left[x] -= 1
            else:
                unresolved.append(x)
        return not unresolved and not escalated

    def head_moved(self, result):
        """T:facts.head_moved (F-14): the result's head differs from the head
        J/stage-start-head records for the job's stage."""
        import _flow_factory_launch as flaunch
        start = flaunch.read_stage_start(self.paths, self.n, self.job.get("state"))
        if start is None:
            raise ValueError("stage_start_head_missing")
        return self.result_head(result) != start

    def marker_agreement(self):
        """T:facts.marker_agreement (F-16): the job's PR markers, the read the
        pass's sync kept for it (F-24) or else one read_markers call with no
        deadline, and the trust list from
        Pass.trust(), judged by fmarkers.agreement. A budget skip (of either
        read) is FactFailed with nothing written. A read failure: in sync
        StageFails marker_read_failed <why>, so the stored result fails; in
        ready FactFailed, the MARKER_READ_FAILED line, and a
        marker_read_failed event line unless the job's latest marker read
        line is one already (its since kept); never disagreement. A ready
        read where both worked appends marker_read_ok after a failure."""
        state = self.job.get("state")
        pr = self.job.get("pr")
        try:
            trust = self.p.trust()
            if not isinstance(pr, int) or isinstance(pr, bool) or pr < 1:
                raise fmarkers.MarkerReadFailed("no_pr")
            read = self.p.marker_reads.get(self.n)
            if read is not None and "failed" in read:
                raise read["failed"]
            if read is not None:
                comments, reviews = read["comments"], read["reviews"]
            else:
                # No read the sync kept: the fact's own, each call under the
                # github module's own limit, as its other reads.
                repo = self.p.repo()
                if not repo:
                    raise fmarkers.MarkerReadFailed("repo_unknown")
                comments, reviews = fmarkers.read_markers(ff.which_real("gh"), repo, pr, self.paths.main, None)
        except (fmarkers.TrustSkipped, fmarkers.MarkerReadSkipped) as e:
            raise FactFailed(f"marker read left for the time budget ({e})")
        except (fmarkers.TrustUnavailable, fmarkers.MarkerReadFailed) as e:
            why = " ".join(str(e).split()) or type(e).__name__
            if state == "sync":
                raise ff.StageFails(f"marker_read_failed {why}")
            if state == "ready":
                self.marker_read_failed(why)
            raise FactFailed(why)
        try:
            a = fmarkers.agreement(self.paths, self.job, comments, reviews, trust["list"])
        except fmarkers.LedgerUnreadable as e:
            self.p.status("blocked", f"FACT_UNAVAILABLE job={self.key} fact=ledger {' '.join(str(e).split())}")
            raise FactFailed(str(e)) from e
        if state == "ready":
            self.marker_read_ok()
        self.marker_result = a
        return bool(a["agree"])

    def marker_read_line(self):
        return fmarkers.marker_read_state(fmarkers.read_events(self.paths, self.n))

    def marker_read_failed(self, why):
        """A ready job's failed marker read: the MARKER_READ_FAILED line with
        the since of the job's latest marker read line when that is a
        marker_read_failed line, else a new such line with since now."""
        cur = self.marker_read_line()
        if isinstance(cur, dict) and cur.get("type") == "marker_read_failed" and isinstance(cur.get("since"), str):
            since = cur["since"]
        else:
            since = ff.utc_now()
            jobs.append_event(self.paths, self.n, {"type": "marker_read_failed", "job": self.key,
                                                   "pass": self.p.pass_id, "why": why, "since": since})
        self.p.status("other", f"MARKER_READ_FAILED job={self.key} since={since} why={why}")
        self.p.marker_printed.add(self.n)

    def marker_read_ok(self):
        cur = self.marker_read_line()
        if isinstance(cur, dict) and cur.get("type") == "marker_read_failed":
            jobs.append_event(self.paths, self.n, {"type": "marker_read_ok", "job": self.key,
                                                   "pass": self.p.pass_id})

    def marker_wait_line(self):
        """Phase B's last step for the job (F-16, Q6 "on each pass"): while
        the job is in ready and its latest marker read line is
        marker_read_failed, the MARKER_READ_FAILED line from that line,
        unless the fact printed it in this pass. A local read only."""
        if self.job.get("state") != "ready" or self.n in self.p.marker_printed:
            return
        cur = self.marker_read_line()
        if isinstance(cur, dict) and cur.get("type") == "marker_read_failed":
            self.p.status("other", f"MARKER_READ_FAILED job={self.key} since={cur.get('since')} why={cur.get('why')}")

    # 1d spec facts (design-step D-07, D-17, D-18, D-34) ----------------------
    def spec_fact(self, name, fn):
        """A 1d fact's callable: a value that cannot be read is not guessed;
        the decision fails (FactFailed), its event waits, and one status line
        names the fact."""
        def f():
            try:
                return fn()
            except (FactFailed, fgit.GitFailed, fgit.CloneConfigChanged, Refused, OSError, ValueError) as e:
                self.p.status("blocked", f"FACT_UNAVAILABLE job={self.key} fact={name} {' '.join(str(e).split())}")
                raise FactFailed(str(e)) from e
        return f

    def clone_dirs(self):
        wt = self.job.get("worktree")
        if not isinstance(wt, str) or not os.path.isdir(wt):
            # Refused, which both the facts (spec_fact) and the effects
            # (apply's except) catch.
            raise Refused("job_clone_missing")
        return wt, os.path.join(self.jdir, "clone-config")

    def spec_at(self, commit):
        """{commit, path, text, hash} of the journal blob at commit in the job
        clone, read through the engine's git, never the working tree (D-07)."""
        wt, copy_dir = self.clone_dirs()
        sha = fgit._must(self.paths.fdir, ["rev-parse", "--verify", "-q", f"{commit}^{{commit}}"], wt,
                         copy_dir).strip()
        path, text, _ = fspec.read_journal(self.paths.fdir, wt, copy_dir, sha, self.n)
        return {"commit": sha, "path": path, "text": text, "hash": fspec.text_hash(text, self.key)}

    def spec_head(self):
        """The spec at the clone's HEAD as the pass's fact step read it, once
        per pass, so every fact of the pass compares the same text (D-18,
        D-34)."""
        if self._spec_head is None:
            self._spec_head = self.spec_at("HEAD")
        return self._spec_head

    def read_risk(self):
        """J/spec/risk.json, which the launcher's spec check wrote (D-17);
        ValueError when it is missing or unreadable."""
        data = _read_json(os.path.join(self.jdir, "spec", "risk.json"))
        if not isinstance(data, dict) or data.get("check") not in ("high", "normal", "unknown"):
            raise ValueError("risk_json_missing" if not os.path.lexists(os.path.join(self.jdir, "spec", "risk.json"))
                             else "risk_json_unreadable")
        return data

    @staticmethod
    def spec_risk(job, risk):
        """spec_risk {intake, check, effective} (D-17)."""
        intake = job.get("intake") if isinstance(job.get("intake"), dict) else {}
        effective = "high" if intake.get("risk") == "high" or risk["check"] in ("high", "unknown") else "normal"
        return {"intake": intake.get("risk"), "check": risk["check"], "effective": effective}

    def needs_approval(self, job):
        """Whether a spec change needs approval (D-18): spec_risk.effective
        high, specApproval all, or an approval already given."""
        risk = job.get("spec_risk") if isinstance(job.get("spec_risk"), dict) else {}
        return risk.get("effective") == "high" or self.p.setting("flow.factory.specApproval") == "all" \
            or bool(job.get("spec_approval"))

    def spec_approval_required(self):
        """T:facts.spec_approval_required (D-17)."""
        risk = self.spec_risk(self.job, self.read_risk())
        return risk["effective"] == "high" or self.p.setting("flow.factory.specApproval") == "all"

    def spec_change_needs_approval(self):
        """T:facts.spec_change_needs_approval (D-18): the hash at HEAD differs
        from job.spec_hash and approval is required. A job with no recorded
        spec_hash has no spec a stage could change (it never passed rows 13
        or 14), so the fact is false and the clone is not read."""
        if not isinstance(self.job.get("spec_hash"), str) or not self.needs_approval(self.job):
            return False
        return self.spec_head()["hash"] != self.job["spec_hash"]

    def approval_problem(self, args):
        """None when the approval matches (T:facts.approval_matches_current,
        D-18), else the refusal reason: spec_hash_old when the named hash is
        not a prefix of the hash at HEAD or that hash is not job.spec_hash
        (the one whose notice was posted); head_not_current when resume_state
        is gate and the named head is not the clone's HEAD."""
        args = args or {}
        h = args.get("spec_hash")
        cur = self.spec_head()
        if not isinstance(h, str) or not re.fullmatch(r"[0-9a-f]{12,64}", h) or not cur["hash"].startswith(h) \
                or cur["hash"] != self.job.get("spec_hash"):
            return "spec_hash_old"
        if self.job.get("resume_state") == "gate":
            head = args.get("head")
            if not isinstance(head, str) or not re.fullmatch(r"[0-9a-f]{12,64}", head) \
                    or not cur["commit"].startswith(head):
                return "head_not_current"
        return None

    def build_criteria_changed(self, result):
        """T:facts.build_criteria_changed (D-34): the criteria item texts at
        the clone's HEAD (the text the pass's other facts read) differ from
        those at the result's verdict.criteria_commit; false for a result
        with no verdict object; no value when criteria_commit is null."""
        verdict = result.get("verdict") if isinstance(result, dict) else None
        if not isinstance(verdict, dict):
            return False
        cc = verdict.get("criteria_commit")
        if not isinstance(cc, str) or not cc:
            raise ValueError("verdict.criteria_commit is null")
        old = self.spec_at(cc)
        return fspec.criteria_items(self.spec_head()["text"], self.key) != fspec.criteria_items(old["text"], self.key)

    def ctx(self, channel, caller, args=None, facts=None, result=None):
        """The one place next builds a job's Context: every 1b callable,
        confirm_writes and ctx.sync in every decision (plan 5.3)."""
        sync = self.sync_values()
        return ftable.Context(built=self.built(sync, args, result), setting=jobs.setting, pass_id=self.p.pass_id,
                              channel=channel, caller=caller, now=ff.utc_now(), confirm_writes=self.confirm_writes,
                              sync=sync, args=dict(args or {}), facts=dict(facts or {}), result=result,
                              prepush=self.spec_fact("prepush_protected_failed", self.prepush_failed))

    # deciding and applying -----------------------------------------------
    def decide(self, event, channel="engine", caller=None, args=None, facts=None, result=None):
        """Choose and apply one event. Returns "applied", "nomove", "blocked"
        (the event reads a fact not built yet; nothing changed), "refused" or
        "failed" (a fact or an effect could not be run; nothing changed). On
        "blocked" and "failed" self.failed is set, so the job is not launched
        in this pass while the event still waits."""
        state = self.job["state"]
        # H is kept for one decision only (design-step E-16).
        self.push_head = None
        # So is the marker_agreement result the foreign-marker step reads
        # (#359 plan W5-1).
        self.marker_result = None
        # Rows 41 and 41k hand two effect texts to the write handler; the
        # held write runs once per decision.
        self.wrote = False
        if facts is None:
            # An engine event: no stored record, so no comment facts and no
            # event time.
            self.event_at = None
        self.pending_facts = facts if isinstance(facts, dict) else {}
        self.ctx_args = dict(args or {})
        ctx = self.ctx(channel, caller, args, facts, result)
        try:
            d = ftable.choose(self.p.table, self.job, event, ctx)
        except FactFailed:
            self.failed = True
            return "failed"
        except ff.StageFails as e:
            # A fact found the stage result being decided unusable (#359
            # design-step F-14, F-16: a body check_bodies refuses, a marker
            # read that failed in sync): no row applies and the result is
            # replaced by a failed one, as an effect's StageFails is.
            return self.replace_result(event, ctx, " ".join(str(e).split()),
                                       f"fact={getattr(e, 'fact', None) or 'none'}")
        if isinstance(d, ftable.Blocked):
            if (state, event) not in self.blocked:
                self.blocked.add((state, event))
                jobs.append_event(self.paths, self.n, {"type": "blocked_unbuilt", "job": self.key,
                                                       "pass": self.p.pass_id, "state": state, "event": event,
                                                       "fact": d.fact, "phase": d.phase})
            self.p.status("blocked", f"BLOCKED_UNBUILT job={self.key} state={state} event={event} fact={d.fact} "
                                     f"phase={d.phase}")
            self.failed = True
            return "blocked"
        if isinstance(d, ftable.Refusal):
            self.refuse(d.line)
            return "refused"
        if isinstance(d, ftable.NoMove):
            return "nomove"
        return self.apply(d, ctx)

    def refuse(self, line):
        jobs.append_event(self.paths, self.n, {"type": "refused", "job": self.key, "pass": self.p.pass_id,
                                               "line": line})
        self.p.status("refused", line)
        self.p.refused = True

    def apply(self, d, ctx, launch=None):
        try:
            new, line, to_run, _ = ftable.apply(self.p.table, self.job, d, ctx)
        except ftable.TransitionRefused as e:
            self.refuse(e.line)
            return "refused"
        handlers = [h for h, _ in to_run]
        leaving = new["state"] != self.job["state"]
        killed = False
        before = self.outbox_ids()
        try:
            if "kill" in handlers or leaving:
                self.kill_current(new, d, ctx.args)
                killed = True
            for h, e in to_run:
                if h == "snapshot":
                    self.snapshot(new, d.row)
                elif h == "reset":
                    self.reset()
            # Carry item 2: the handled caller effects run inside the same
            # try, after kill_current, so a failure keeps what the kill did.
            self.caller_effects(d, ctx, new, line, to_run)
        except ff.StageFails as e:
            # The stage result being decided must become a failed one
            # (design-step E-12, E-16): no row applies, what the kill and a
            # landed push did is kept, and nothing this decision recorded
            # may be sent.
            detail = " ".join(str(e).split())
            self.drop_recorded(before)
            self.keep_kill(new, True)
            return self.stage_fails(d, ctx, detail)
        except (fgit.GitFailed, fgit.CloneConfigChanged, Refused, QuestionRefused, ValueError, OSError,
                subprocess.SubprocessError) as e:
            # No write of a decision that did not apply may be sent: every
            # outbox item this decision recorded is dropped, and what the
            # kill did is kept (B14 steps 7 and 9).
            self.drop_recorded(before)
            self.keep_kill(new, killed or "snapshot" in handlers)
            if isinstance(e, (fgithub.IntentNotPending, QuestionRefused)) or \
                    (d.row == "41" and isinstance(e, (fgithub.IntentChanged, IntentUnknown))):
                # R68, R32: a confirm that names another intent, or an
                # intent whose item is not found or not the one recorded,
                # is refused with its line and runs nothing; its stored
                # event is dropped, so it is not tried again every pass
                # (plan 2.3, 5.2). Rows 41e and 41k, which a pass raises
                # again by itself, report EFFECT_FAILED instead.
                self.refuse(e.line)
                return "refused"
            self.p.status("other", f"EFFECT_FAILED job={self.key} row={d.row} {' '.join(str(e).split())}")
            self.failed = True
            return "failed"
        if launch is not None:
            launch(new)
        if "terminal" in handlers:
            self.terminal(new)
        if leaving:
            new["lease_grace"] = None
        new["updated_at"] = ff.utc_now()
        jobs.write_job(self.paths, new)
        jobs.append_event(self.paths, self.n, line)
        if self.job.get("holds_slot") is True and new.get("holds_slot") is not True:
            jobs.append_event(self.paths, self.n, {"type": "slot", "job": self.key, "pass": self.p.pass_id,
                                                   "freed": True})
        if "status_line" in handlers:
            self.row_status_lines(new, d.row)
        self.job = new
        if leaving:
            self.moved = True
        if "replay" in handlers:
            self.replay()
        return "applied"

    def keep_kill(self, new, kept_any):
        """After a decision that did not apply: write job.json with the
        fields kill_current and the snapshot set (cost, last_session_total,
        sessions, orphan_groups, snapshots), and the fields a push and a PR
        write that landed set (head_sha, push_pending, pr: design-step E-12,
        E-15), not the move (B14 step 9)."""
        pushed = ("head_sha", "push_pending", "pr")
        if not kept_any and all(new.get(f) == self.job.get(f) for f in pushed):
            return
        kept = dict(self.job)
        for f in ("cost", "last_session_total", "sessions", "orphan_groups", "snapshots") + pushed:
            if f in new:
                kept[f] = new[f]
        kept["updated_at"] = ff.utc_now()
        jobs.write_job(self.paths, kept)
        self.job = kept

    def outbox_ids(self):
        """The intent ids of the items in J/outbox now (none when there is
        no readable outbox folder, or J/outbox is a link)."""
        odir = os.path.join(self.jdir, "outbox")
        if self.outbox_linked():
            return set()
        try:
            return {x[:-len(".json")] for x in os.listdir(odir) if x.endswith(".json")}
        except OSError:
            return set()

    def drop_recorded(self, before):
        """Drop every outbox item recorded since `before` (the ids there when
        the decision started), the caller handlers' and the intake module's
        alike: the decision did not apply, so its writes must never run."""
        for iid in sorted(self.outbox_ids() - before):
            try:
                self.drop_intent(self.job, iid)
            except (Refused, ValueError, OSError) as e:
                self.p.status("other", f"WRITE_NOT_DROPPED job={self.key} intent={iid} {' '.join(str(e).split())}")

    def drop_intent(self, job, iid):
        """B6's drop_intent, except that behind a linked J/outbox the item
        is not found: the intent_dropped line is written as drop_intent
        writes it for an item that does not read, and nothing is saved
        through the link."""
        if not self.outbox_linked():
            fgithub.drop_intent(self.paths, job, iid)
            return
        jobs._need_job_lock(self.n)
        if not (isinstance(iid, str) and re.fullmatch(r"[0-9a-z-]+", iid) and iid.startswith(self.key + "-")):
            raise ValueError(f"intent {iid!r}")
        h = fgithub._history(os.path.join(self.jdir, "events.jsonl"), iid)
        if h["rec"] is None or h["sent"] or h["dropped"]:
            return
        fgithub._drop(self.paths, self.n, self.key, iid, None, None)

    # 1b caller handlers (plan B13 table, B14 steps 6 to 8) ---------------------
    def repo(self):
        repo = self.p.repo()
        if not repo:
            raise Refused("repository_unknown")
        return repo

    def login(self):
        login = self.p.engine_login()
        if login is None:
            raise Refused("engine_login_unknown")
        return login

    def record(self, new, row, kind, argv, body, key, blocking, ref=None, state=None, directive=None,
               marker_kind=None, rest=None):
        return fgithub.record_job_intent(self.paths, new, row, kind, argv, body, list(key), blocking, ref=ref,
                                         state=state, repo=self.repo(), directive=directive,
                                         marker_kind=marker_kind, rest=rest)

    def caller_effects(self, d, ctx, new, line, to_run):
        """Run the 1b caller handlers of the decision on new, under the job
        lock, before job.json and the transition line are written; each
        field a handler sets goes into the line's fields (plan 2.2)."""
        fields = line.setdefault("fields", {})
        frm, to = d.state, new["state"]
        # The parked-state notices first: they only record outbox items, and
        # a failure there must come before any step that cannot be undone
        # (the answers file, a write run, a dropped intent, the labels_set
        # line), so a decision that fails leaves nothing but items
        # drop_recorded drops. The dropped intent and the labels_set line come
        # last, after every handler ran.
        labels_line = self.parked_notices(d, new, frm, to, ctx) if frm != to else None
        names = set(h for h, _ in to_run) | set(ftable.EFFECTS[e][1] for e in d.effects
                                               if ftable.EFFECTS[e][0] == "handled")
        args = ctx.args or {}
        # Row 44 (needs_human, person_answer, no guard) records no answer in
        # its effects; an NI answer given there must still reach the answers
        # file before the job resumes (journal wave 3, open for B14).
        row44 = d.row == "44" and d.event == "person_answer" and "answer" not in names \
            and isinstance(args.get("qid"), str) and args["qid"].startswith("NI-") and isinstance(args.get("text"), str)
        # A worker question's answer (a q- id) goes to the clone's question
        # store, never to the answers file, so the issue set stays (plan 1c
        # B14 step 3; decisions Q1). Row 44 has no "record the answer"
        # effect, so its store write runs after the handlers.
        worker_answer = d.event == "person_answer" and isinstance(args.get("qid"), str) \
            and bool(fquestions.STORE_QID.match(args["qid"]))
        store44 = worker_answer and d.row == "44" and "answer" not in names
        answers = ("answer" in names and not worker_answer) or row44
        if "revouch" in names or (answers and (d.row in ANSWER_FILE_ROWS or d.event == "person_answer")):
            # A spec-input source changes outside the sync, so the issue set
            # goes (plan 2.2). Before the answers file is written: deleting
            # it early only makes row 66i wait for the next sync. Never
            # through a linked J/sync: the file there is not the job's, and
            # row 66i refuses a linked J/sync anyway.
            sdir = os.path.join(self.jdir, "sync")
            path = os.path.join(sdir, "issue-set.json")
            if not _linked_dir(sdir) and os.path.lexists(path):
                os.unlink(path)
        ran = set()
        for h, effect in to_run:
            if h not in CALLER_1B + CALLER_1C:
                continue
            if h.startswith("question_") or h == "blocked_questions":
                # One run per decision: a group may hold two of the row's
                # effects (rows 67 and 67c).
                if h in ran:
                    continue
                ran.add(h)
            if h == "pr_close":
                pr = new.get("pr")
                if isinstance(pr, int) and not isinstance(pr, bool) and pr >= 1:
                    self.record(new, d.row, "pr_close", fgithub.literal_pr_close(self.repo(), pr), None,
                                NOTICE_KEY, False, state=to)
            elif h == "answer":
                self.effect_answer(d, ctx, new)
            elif h == "notice":
                self.effect_notice(d, ctx, new, fields)
            elif h == "intake_record":
                judge = self.judge(ctx)
                fields.update(fintake.effect_accept(self.paths, new, judge, repo=self.repo()))
            elif h == "refuse_note":
                self.effect_refuse_note(d, ctx, new, effect)
            elif h == "issue_md":
                self.effect_issue_md(new, fields)
            elif h == "hold_intent":
                self.effect_hold(d, ctx, new, fields)
            elif h == "write":
                self.effect_write(d, new, fields)
            elif h == "prepare_reuse":
                self.effect_prepare_reuse(d, fields)
            elif h == "prepared":
                self.effect_prepared(ctx, new, fields)
            elif h == "rebootstrap":
                self.effect_rebootstrap(new, fields)
            elif h == "question_hold":
                self.effect_question_hold(d, ctx)
            elif h == "question_park":
                self.effect_question_park(ctx)
            elif h == "question_answer":
                self.effect_question_answer(ctx)
            elif h == "question_refuse":
                self.effect_question_refuse(d, ctx)
            elif h == "question_wait":
                self.effect_question_wait(ctx)
            elif h == "question_ask":
                qid = self._qid(ctx)
                if qid:
                    self.p.items.append(("ask", self.n, qid))
            elif h == "blocked_questions":
                self.effect_blocked_questions(ctx, new, fields)
        self.spec_effects(d, ctx, new, fields, names)
        self.gate_effects(d, ctx, new, fields, names)
        self.push_effects(d, ctx, new, fields, names)
        self.stage_writes(d, ctx, new, names)
        if "review_context" in names:
            self.review_context(new)
        if "confirm_item" in names:
            # After the handlers: row 40's hold_intent records the intent.
            pi = new.get("pending_intent")
            if isinstance(pi, dict) and isinstance(pi.get("id"), str):
                self.p.items.append(("confirm", self.n, pi["id"]))
        if row44:
            fintake.effect_answer(self.paths, new, args["qid"], args["text"])
        if store44:
            self.store_answer(ctx, parked=True)
        old_pi = self.job.get("pending_intent")
        if "intent_clear" in names and isinstance(old_pi, dict) and new.get("pending_intent") is None:
            self.drop_intent(new, old_pi.get("id"))
        if labels_line is not None:
            jobs.append_event(self.paths, self.n, labels_line)
        # Last, after every step that can raise: a line appended before a
        # failed step would stay with no transition and be appended again.
        self.foreign_markers(d)

    def foreign_markers(self, d):
        """Rows 31b and 38 (#359 design-step F-16): for a decision whose
        effects hold reason marker_disagreement and whose marker_agreement
        result disagrees, one foreign_markers line naming, per kind, null
        when it agrees, else the item _kind_agreement names and the reason.
        The one writer of the line; never the reason job handler, which
        rebuild runs again."""
        a = self.marker_result
        if "reason marker_disagreement" not in d.effects or not isinstance(a, dict) or a.get("agree"):
            return

        def kind(k):
            r = a.get(k) if isinstance(a.get(k), dict) else {}
            if r.get("agree"):
                return None
            return {"id": r.get("id"), "login": r.get("login"), "association": r.get("association"),
                    "reason": r.get("reason")}
        jobs.append_event(self.paths, self.n, {"type": "foreign_markers", "job": self.key, "time": ff.utc_now(),
                                               "pass": self.p.pass_id, "review": kind("review"),
                                               "resolution": kind("resolution")})

    # 1d spec handlers (design-step D-07, D-12, D-17, D-18, D-19, D-29, D-34)
    def spec_effects(self, d, ctx, new, fields, names):
        """The 1d handlers of the decision, in CALLER_1D's order, and the
        caller step spec_rehash_after_stage (D-29): after the row chosen for a
        build, review, rework or resolve stage_succeeded other than 20b and
        20c, the same handler as row 20's. Every field set goes into the
        transition line's fields, so rebuild keeps it."""
        after = d.event == "stage_succeeded" and d.state in SPEC_REHASH_STAGES and d.row not in SPEC_REHASH_ROWS
        if after:
            names = set(names) | {"spec_unapproved"}
        if not any(h in names for h in CALLER_1D):
            return
        result = ctx.result if isinstance(ctx.result, dict) else {}
        verdict = result.get("verdict") if isinstance(result.get("verdict"), dict) else None
        args = ctx.args or {}

        def put(field, value):
            new[field] = json.loads(json.dumps(value))
            fields[field] = json.loads(json.dumps(value))

        cur = None
        if "spec_record" in names:
            # Rows 13 and 14: the spec stage's text at HEAD, its risk (D-17).
            cur = self.spec_at("HEAD")
            put("spec_hash", cur["hash"])
            put("spec_commit", cur["commit"])
            put("spec_file", cur["path"])
            put("spec_risk", self.spec_risk(new, self.read_risk()))
        if "spec_rehash" in names:
            # Rows 20b, 20c and 52s: the hash at HEAD after the row's earlier
            # effects, with the commit it was taken at (D-19).
            cur = self.spec_at("HEAD")
            put("spec_hash", cur["hash"])
            put("spec_commit", cur["commit"])
            put("spec_file", cur["path"])
        if "spec_unapproved" in names and isinstance(new.get("spec_hash"), str):
            # Row 20 and spec_rehash_after_stage (D-29): a changed hash is
            # always disclosed; it is recorded only when approval is not
            # required, so a job that needs one keeps its approved hash and
            # the next worker stage takes row 20b.
            now = self.spec_at("HEAD")
            if now["hash"] != new["spec_hash"]:
                put("spec_changed_unapproved", True)
                if not self.needs_approval(new):
                    put("spec_hash", now["hash"])
                    put("spec_commit", now["commit"])
                    put("spec_file", now["path"])
        if "goal_freeze" in names and d.state == "build" and verdict is not None \
                and isinstance(verdict.get("commit"), str) and isinstance(verdict.get("goal_sha256"), str):
            # D-12: from the build result's verdict, never from the clone's
            # HEAD or its object store; then the verdict commit is no longer
            # lost (D-28).
            put("goal_freeze", {"sha256": verdict["goal_sha256"], "commit": verdict["commit"]})
        if "criteria_unjudged" in names and d.facts.get("build_criteria_changed") is True \
                and new.get("criteria_unjudged") is None and verdict is not None \
                and isinstance(verdict.get("criteria_commit"), str):
            # D-34: set once, to the commit whose criteria the build was
            # judged on; no later build clears or overwrites it.
            put("criteria_unjudged", verdict["criteria_commit"])
        if "spec_notice" in names:
            cc = verdict.get("criteria_commit") if d.row == "20c" and verdict is not None else None
            self.effect_spec_notice(d, new, cur or self.spec_at(new["spec_commit"]), cc)
        if "spec_approval" in names:
            rec = {"spec_hash": args.get("spec_hash"), "channel": ctx.channel, "at": ctx.now}
            if self.job.get("resume_state") == "gate" and isinstance(args.get("head"), str):
                # A gate-origin approval (E-11): the full commit the approval
                # matched (approval_problem's prefix check of the clone's
                # HEAD), never the prefix typed, so a later commit sharing the
                # prefix does not inherit it. A --head given at the spec stage
                # is not stored: such an approval has head null (E-10).
                cur = self.spec_head()
                if cur["commit"].startswith(args["head"]):
                    rec["head"] = cur["commit"]
            put("spec_approval", rec)
        if "spec_refuse" in names:
            why = self.approval_problem(args) or "spec_hash_old"
            fields["refused_reason"] = why
            self.p.status("refused", f"EVENT_REFUSED={d.event} job={self.key} row={d.row} reason={why}")
        # The steps that cannot be undone come last, after the notice that
        # can still fail the decision (as caller_effects orders its own):
        # rows 13 and 14 remove an old change request, so later stages do
        # not see it; goal_freeze's verdict commit is no longer lost (D-28).
        if "spec_record" in names:
            change = os.path.join(self.jdir, "in-copies", "spec-change.md")
            if os.path.lexists(change):
                os.unlink(change)
        if "goal_freeze" in new and fields.get("goal_freeze") is not None:
            pend = os.path.join(self.jdir, "verdict", "pending.json")
            rec = _read_json(pend)
            if isinstance(rec, dict) and rec.get("commit") == fields["goal_freeze"]["commit"]:
                os.unlink(pend)
        if "spec_notice" in names:
            # The question file of the notice's id, so the terminal answer
            # (answer SPEC-<issue>-<k> --choice 1 --text ...) finds the job;
            # the id holds the issue number, so no other job holds it.
            k = int(new.get("spec_round") or 0) + 1
            qid = fspec.question_id(new, k)
            qdir = os.path.join(self.jdir, "questions")
            jobs._ensure(self.paths, qdir)
            _atomic_write(os.path.join(qdir, f"{qid}.json"),
                          json.dumps({"job": self.key, "id": qid, "text": "redraft", "round": k},
                                     sort_keys=True, indent=1) + "\n")
        if "spec_redraft" in names:
            # Row 16: the person's change request, quoted as issue text, for
            # the spec prompt (in/spec-change.md through rewrite_in).
            change = os.path.join(self.jdir, "in-copies", "spec-change.md")
            text = args.get("text")
            if isinstance(text, str) and text.strip():
                jobs._ensure(self.paths, os.path.dirname(change))
                _atomic_write(change, "\n".join(ftext._fence("SPEC_CHANGE", ftext._quote(text))))
            elif os.path.lexists(change):
                os.unlink(change)
            # The answered question's file is marked answered (its row and
            # time), as a worker question's hold is; it stays, so a later
            # answer to it still finds the job and is refused by name
            # (fspec.current_question_id) rather than as an unknown id.
            qid = args.get("qid")
            if isinstance(qid, str) and qid == fspec.question_id(self.job, int(self.job.get("spec_round") or 0) + 1):
                qpath = os.path.join(self.jdir, "questions", f"{qid}.json")
                q = _read_json(qpath) if os.path.isfile(qpath) and not os.path.islink(qpath) else None
                if isinstance(q, dict) and q.get("job") == self.key and q.get("id") == qid:
                    q["answered"] = {"row": d.row, "at": ctx.now}
                    _atomic_write(qpath, json.dumps(q, sort_keys=True, indent=1) + "\n")

    # 1e gate handlers (design-step E-09, E-10, E-11) -------------------------
    def gate_effects(self, d, ctx, new, fields, names):
        """The gate handlers of the decision. Each that changes job.gate puts
        the new value in the transition line's fields, so rebuild can replay
        it, whichever row ran it (the handlers are keyed by effect text)."""
        if not any(h in names for h in CALLER_1E):
            return

        def put_gate(value):
            if new.get("gate") != value:
                new["gate"] = json.loads(json.dumps(value))
                fields["gate"] = json.loads(json.dumps(value))

        if "gate_record" in names:
            # Row 23: the record of the gate result being applied (E-10).
            rec = self.gate_record(ctx.result)
            k = rec.get("round") if isinstance(rec.get("round"), int) else 0
            put_gate({"head_sha": rec["head_sha"], "base_sha": rec["base_sha"], "round": k,
                      "result": rec["result"],
                      "record": os.path.join(self.jdir, f"round-{k}", f"gate-{rec['head_sha']}.json")})
        if "gate_invalidate" in names or "gate_rerun" in names:
            # Rows 52, 52e, 52s, 52h, 52hs, 52w, 52wp and 32b: the next gate
            # runs in full; the record files are kept.
            put_gate(None)
        if "gate_notice" in names:
            self.effect_gate_notice(d, ctx, new)

    def effect_gate_notice(self, d, ctx, new):
        """Row 23b's approval notice (E-11): an outbox comment through the
        spec-approval notice path, naming H and the approve-spec form with
        --head, with the diff summary: RISK= and its reason, the count of
        changed files and the first GATE_NOTICE_FILES paths, cleaned by
        clean_post."""
        rec = self.gate_record(ctx.result)
        risk = rec.get("diff_risk") if isinstance(rec.get("diff_risk"), dict) else {}
        files = [f for f in risk.get("files") or [] if isinstance(f, str)]
        head = rec["head_sha"]
        spec = new.get("spec_hash") if isinstance(new.get("spec_hash"), str) else ""
        lines = [f"The factory's gate for this issue passed at head {head}, and the diff is high risk, so the job "
                 "waits until a person approves this head.", "",
                 f"RISK={risk.get('level')}" + (f" ({risk['reason']})" if risk.get("reason") else ""),
                 f"Changed files: {len(files)}" + (f", the first {GATE_NOTICE_FILES} below." if
                                                   len(files) > GATE_NOTICE_FILES else "."), ""]
        lines += [f"- `{fgithub.escape_ticks(f)}`" for f in files[:GATE_NOTICE_FILES]]
        lines += ["", f"To approve this head, comment `/flow-factory approve-spec {spec[:12]} {head[:12]}`, or run "
                      f"`flow-factory.sh approve-spec {self.key} --spec-hash {spec[:12]} --head {head[:12]}` in a "
                      "terminal. An approval counts only for this head; a later commit needs a new one."]
        body = fgithub.clean_post(fgithub.EngineText("\n".join(lines)), fgithub.POST_LIMIT - 200)
        self.record(new, d.row, "comment", fgithub.literal_comment(self.repo(), self.n), body, NOTICE_KEY, False,
                    state=new["state"])

    def effect_spec_notice(self, d, new, cur, criteria_commit):
        """The spec-approval notice for new's hash (D-19), recorded through
        the outbox as the EngineText fspec.notice_body made; a body that
        would not fit the outbox is refused (notice_too_long) rather than cut.
        Its question id is fspec.question_id; spec_effects writes the
        question file with the steps that cannot be undone."""
        k = int(new.get("spec_round") or 0) + 1
        body = fspec.notice_body(new, fspec.spec_text(cur["text"], self.key), new["spec_hash"], k,
                                 criteria_commit=criteria_commit, spec_file=cur["path"])
        if not fspec.notice_fits(body):
            raise Refused("notice_too_long")
        self.record(new, d.row, "comment", fgithub.literal_comment(self.repo(), self.n), body, NOTICE_KEY, False,
                    state=new["state"])

    # 1c caller handlers (plan 1c B7 step 4) -------------------------------------
    def effect_prepare_reuse(self, d, fields):
        """Row 66 from prepare: the prepare directive it launches does the
        snapshot, the reset and the fast-forward of a reused clone (it runs
        git in the clone under its own lease, and finds a clone a failed first
        prepare left, which job.json does not name). This handler records
        which clone that is on the transition line: reuse_clone, the job's
        worktree when it is a folder, else null (name Inferred)."""
        if d.state != "prepare":
            return
        wt = self.job.get("worktree")
        fields["reuse_clone"] = wt if isinstance(wt, str) and os.path.isdir(wt) and not os.path.islink(wt) \
            else None

    def effect_prepared(self, ctx, new, fields):
        """Row 11: branch, goal_id, worktree and io_dir from the prepare
        result's `prepared` (the prepare directive wrote the ignore rules, the
        io folder and in/job.env). A result with no `prepared` (a seam body
        under E) changes nothing."""
        prepared = ctx.result.get("prepared") if isinstance(ctx.result, dict) else None
        if not isinstance(prepared, dict):
            return
        for k in ("branch", "goal_id", "worktree", "io_dir"):
            v = prepared.get(k)
            if not isinstance(v, str) or not v:
                raise Refused(f"prepare_result_invalid {k}")
            new[k] = v
            fields[k] = v

    def effect_rebootstrap(self, new, fields):
        """Row 32: the rerunOn re-bootstrap (decisions "The rerunOn
        re-bootstrap"), the bootstrap commands run again when a file the
        sync's merge changed matches a rerunOn glob. fields rebootstrap: ran
        or skipped."""
        import _flow_factory_prepare as fprepare
        fields["rebootstrap"] = fprepare.rebootstrap(self.paths, new, self.p.record())

    # 1c question handlers (plan 1c B13 step 2) ---------------------------------
    def _qid(self, ctx):
        qid = (ctx.args or {}).get("qid")
        return qid if isinstance(qid, str) and fquestions.STORE_QID.match(qid) else None

    def effect_question_hold(self, d, ctx):
        """Row 67: the raised question's hold record becomes held from now,
        for the job's current directive. The launcher's watch reads it and
        suspends the stage timeout up to askHoldSeconds (B13 step 3). An
        event with no qid (stored by hand, as B12's tests store one) has no
        record to mark."""
        qid = self._qid(ctx)
        rec = fquestions.hold_of(self.paths, self.key, qid) if qid else None
        if rec is None or rec.get("hold") is not None:
            return
        fquestions.set_hold(self.paths, self.job, qid, hold="held", held_since=ctx.now,
                            directive=rec.get("directive") or self.job.get("directive"))

    def effect_question_park(self, ctx):
        """Row 67b: await must print PARK. With no heartbeat record await
        already parks a null hold; beside a heartbeat record (a stale one:
        no presence) it waits for the engine's decision, so the hold is
        parked here (Inferred; plan B13 EX4 keeps it null with no heartbeat)."""
        qid = self._qid(ctx)
        rec = fquestions.hold_of(self.paths, self.key, qid) if qid else None
        if rec is None or rec.get("hold") is not None:
            return
        if os.path.lexists(os.path.join(self.paths.fdir, "executors", "interactive.json")):
            fquestions.set_hold(self.paths, self.job, qid, hold="parked")

    def effect_question_answer(self, ctx):
        """Row 67c: the held question's answer, through store_answer."""
        self.store_answer(ctx)

    def store_answer(self, ctx, parked=False):
        """The one writer of a worker question's answer (rows 67c, 44 and the
        rows that record the answer in needs_human; plan 1c B13 contract and
        B14 step 3): the clone-config compare, then flow-question.sh answer
        <qid> --choice <n> --journal with cwd the clone, the guarded
        environment with the worker's settings tier and F/python-bin first
        on PATH; then the hold answered, with the engine's answer_event,
        which await compares with the store's answer. On the parked path
        (parked) the qid must be one the job waits for (blocked_ids). A store
        that already reads answered with the chosen option (a pass that
        stopped after its store write) is not answered again, since
        flow-question.sh refuses a question that is not open."""
        args = ctx.args or {}
        qid, choice = self._qid(ctx), args.get("choice")
        if qid is None or not isinstance(choice, int) or isinstance(choice, bool) or choice < 1:
            raise QuestionRefused(f"ANSWER_REFUSED=choice_invalid job={self.key} qid={args.get('qid')}")
        if parked and qid not in fquestions.blocked_ids(self.job):
            raise QuestionRefused(f"ANSWER_REFUSED=question_not_waiting job={self.key} qid={qid}")
        if fquestions.hold_of(self.paths, self.key, qid) is None:
            raise QuestionRefused(f"ANSWER_REFUSED=question_store_unwritable job={self.key} qid={qid} (no hold record)")
        wt = self.job.get("worktree")
        if not isinstance(wt, str) or not os.path.isdir(wt) or os.path.islink(wt):
            raise QuestionRefused(f"ANSWER_REFUSED=question_store_unwritable job={self.key} qid={qid} (no clone)")
        changed = fgit.config_changed(wt, os.path.join(self.jdir, "clone-config"))
        if changed:
            raise QuestionRefused(f"ANSWER_REFUSED=clone_config_changed job={self.key} qid={qid} "
                                  f"file={changed[0]} key={changed[1]}")
        stored = fquestions.read_store(self.paths, self.job, only=qid).records.get(qid)
        if not self._store_answered(stored, choice):
            interpreter = self.p.record().get("interpreter")
            if not isinstance(interpreter, str) or not os.path.isabs(interpreter):
                raise QuestionRefused(f"ANSWER_REFUSED=question_store_unwritable job={self.key} qid={qid} "
                                      f"(no interpreter)")
            env = fquestions.worker_tier_env(self.paths.fdir)
            env["PATH"] = fquestions.python_bin(self.paths, interpreter) + os.pathsep + env.get("PATH", "")
            try:
                r = subprocess.run([os.path.join(ff.BIN_DIR, "flow-question.sh"), "answer", qid, "--choice",
                                    str(choice), "--journal"], cwd=wt, env=env, stdin=subprocess.DEVNULL,
                                   stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=120, check=False)
            except subprocess.TimeoutExpired:
                raise QuestionRefused(f"ANSWER_REFUSED=question_store_unwritable job={self.key} qid={qid} (timed out)")
            if r.returncode != 0:
                raise QuestionRefused(f"ANSWER_REFUSED=question_store_unwritable job={self.key} qid={qid} "
                                      f"(exit {r.returncode})")
            stored = fquestions.read_store(self.paths, self.job, only=qid).records.get(qid)
        answer = stored.get("answer") if isinstance(stored, dict) else None
        if not isinstance(answer, str) or stored.get("status") != "answered":
            raise QuestionRefused(f"ANSWER_REFUSED=question_store_unwritable job={self.key} qid={qid} "
                                  f"(the store does not read answered)")
        fquestions.set_hold(self.paths, self.job, qid, hold="answered",
                            answer_event={"event": "person_answer", "choice": choice, "answer": answer, "at": ctx.now})

    @staticmethod
    def _store_answered(stored, choice):
        """The store record already reads answered with option choice."""
        if not isinstance(stored, dict) or stored.get("status") != "answered":
            return False
        options = stored.get("options")
        return isinstance(options, list) and 1 <= choice <= len(options) \
            and isinstance(stored.get("answer"), str) and stored["answer"] == options[choice - 1]

    def effect_question_wait(self, ctx):
        """Row 44q: the job stays parked until every blocked question has an
        answer (open_questions_remaining comes from the seam until 1g); the
        line names the ids still waiting."""
        left = [q for q in fquestions.blocked_ids(self.job)
                if (fquestions.hold_of(self.paths, self.key, q) or {}).get("hold") != "answered"
                and q != self._qid(ctx)]
        self.p.status("other", f"QUESTIONS_WAITING job={self.key} remaining={','.join(left) if left else 'none'}")

    def effect_question_refuse(self, d, ctx):
        """Row 67d: no held question of the current directive has that id;
        the line is printed and nothing else changes."""
        qid = (ctx.args or {}).get("qid")
        self.p.status("refused", f"EVENT_REFUSED={d.event} job={self.key} row={d.row} no held question with that id "
                                 f"qid={qid if isinstance(qid, str) and fquestions.QID.match(qid) else '?'}")

    def effect_blocked_questions(self, ctx, new, fields):
        """Rows 43 and 43qr: blocked_questions, the park's qid and every other
        parked hold of the parked run's directive."""
        new["blocked_questions"] = self.blocked_ids(ctx) or None
        fields["blocked_questions"] = new["blocked_questions"]

    def blocked_ids(self, ctx):
        """The ids a park blocks on: the park's qid plus every other parked
        hold of the parked run's directive, sorted."""
        args = ctx.args or {}
        ids = set()
        qid = self._qid(ctx)
        if qid:
            ids.add(qid)
        did = args.get("directive")
        for rec in fquestions._records(self.paths, self.key, self.n):
            if rec.get("hold") == "parked" and did and rec.get("directive") == did \
                    and fquestions.STORE_QID.match(rec["id"]):
                ids.add(rec["id"])
        return sorted(ids)

    def judge(self, ctx):
        judge = (ctx.result or {}).get("judge") if isinstance(ctx.result, dict) else None
        if not isinstance(judge, dict):
            raise Refused("judge_result_missing")
        return judge

    def effect_answer(self, d, ctx, new):
        if d.row == "8":
            ids = list((ctx.sync or {}).get("answers") or [])
            jobs.append_event(self.paths, self.n, {"type": "answer_comments", "job": self.key, "pass": self.p.pass_id,
                                                   "comments": ids})
            return
        args = ctx.args or {}
        if isinstance(args.get("qid"), str) and fquestions.STORE_QID.match(args["qid"]):
            self.store_answer(ctx, parked=True)
            return
        fintake.effect_answer(self.paths, new, args.get("qid"), args.get("text") if isinstance(args.get("text"), str)
                              else "")

    def effect_notice(self, d, ctx, new, fields):
        repo = self.repo()
        if d.row == "4":
            needs_info = fintake.effect_needs_info(self.paths, new, self.judge(ctx), ctx.now, repo=repo)
            new["needs_info"] = needs_info
            fields["needs_info"] = needs_info
        elif d.row == "5":
            fintake.effect_reject(self.paths, new, self.judge(ctx), repo=repo)
        elif d.row == "8u":
            for cid in (ctx.sync or {}).get("untrusted_replies") or []:
                fintake.effect_revouch_notice(self.paths, new, cid, repo=repo)
                self.p.status("other", f"REVOUCH_NEEDED job={self.key} comment={cid}")
        # Row 6's notice is posted by effect_accept with its record.

    def effect_refuse_note(self, d, ctx, new, effect):
        ch = ctx.channel if isinstance(ctx.channel, str) else ""
        ref = int(ch.split(":", 1)[1]) if ch.startswith("comment:") and ch.split(":", 1)[1].isdigit() else None
        text = effect[len("refuse: "):] if effect.startswith("refuse: ") else effect
        self.p.status("refused", f"EVENT_REFUSED={d.event} job={self.key} row={d.row} {text}")
        # Engine text only (the job key, the event name and the table's
        # refusal text), so it is marked as the engine's own.
        body = fgithub.EngineText(f"Job {self.key} did not act on {d.event.replace('_', ' ')}: {text}")
        self.record(new, d.row, "comment", fgithub.literal_comment(self.repo(), self.n), body, NOTICE_KEY, False,
                    ref=ref, state=new["state"])

    def effect_issue_md(self, new, fields):
        """Row 66i (B14 step 6): issue.md and baseline_digest from the
        persisted issue set, never from the sync's memory; a missing set, or
        one whose digest is not its items' or job.json's issue_digest, is
        issue_set_stale, and so is a J/sync that is a link or not a folder."""
        sdir = os.path.join(self.jdir, "sync")
        if _linked_dir(sdir):
            raise Refused("issue_set_stale")
        data = _read_json(os.path.join(sdir, "issue-set.json"))
        if not isinstance(data, dict) or not isinstance(data.get("items"), list):
            raise Refused("issue_set_stale")
        dig = data.get("digest")
        try:
            ok = dig == ftext.digest(data["items"]) and dig == new.get("issue_digest")
            text = ftext.render_issue_md(data["items"], data.get("others") or [])
        except (ValueError, TypeError):
            ok = False
        if not ok:
            raise Refused("issue_set_stale")
        copies = os.path.join(self.jdir, "in-copies")
        jobs._ensure(self.paths, copies)
        try:
            _atomic_write(os.path.join(copies, "issue.md"), text)
        except JournalAtomicError as e:
            raise Refused(f"issue_md_unwritable {e.summary}") from e
        new["baseline_digest"] = dig
        fields["baseline_digest"] = dig

    def assign_literal(self):
        return fgithub.literal_assign_label(self.repo(), self.n, self.login(), label_name("inProgress"))

    def effect_hold(self, d, ctx, new, fields):
        """Row 40: one blocking write of the row that would have applied, as
        the pending intent, and the held event (plan 2.2, design-step E-16,
        F-17). When that row has the push effect (rows 21, 30 and 34) or
        lists push in its writes (rows 20b and 26-29r) and the push credit
        does not cover H, the push is held first, whatever tiers.push
        resolves to, after H is compared with the head of the stage result
        being decided (push_head_not_stage_head): a marker released before
        the push would name a head the remote lacks. Otherwise the first
        confirm-tier write not covered, in the row's write order:
        prepare's assignment and in-progress label, row 21's PR create or
        edit, the review or resolution marker, or the first listed reply
        not sent yet (hold_marker, built as the stage's writes build it).
        The marker kinds made for the result's directive are covered
        (ftiers._covered). Any other write kind (the ready mark, the undo
        of ready) keeps intent_kind_not_built."""
        facts = dict(d.facts, **{ftable.BWC: False})
        under = ftable._decide(self.p.table, d.state, d.event, facts)
        writes = list(under.writes) if isinstance(under, ftable.Winner) else []
        effects = list(under.effects) if isinstance(under, ftable.Winner) else []
        held = {"event": d.event, "args": dict(ctx.args or {}), "channel": ctx.channel, "caller": ctx.caller,
                "facts": dict(ctx.facts or {})}
        refused = Refused(f"intent_kind_not_built writes={','.join(writes) or 'none'}")
        h = None
        if "push" in effects or "push" in writes:
            # H is needed for the held push's sha; one that cannot be read
            # fails the decision as an effect failure.
            h = self.push_sha()
            stage_head = self.result_head(ctx.result)
            if stage_head != h:
                raise ff.StageFails(f"push_head_not_stage_head {h[:12]} {stage_head[:12]}")
        job = dict(self.job, confirmed_intent=None) if self.outbox_linked() else self.job
        covered = ftiers._covered(job, self.paths.fdir, push_sha=h, directive=(ctx.args or {}).get("directive"))
        if h is not None and "push" not in covered:
            pi = self.hold_push(new, h)
        else:
            tiers = self.tiers()
            pick = None
            for w in writes:
                if w in covered or w not in ftiers.WRITE_KINDS:
                    continue
                if tiers(ftiers.WRITE_KINDS[w] or ("issueUpdate" if self.job.get("pr") else "prCreate")) == "confirm":
                    pick = w
                    break
            if pick is None and set(writes) & {"assignment", "in-progress label"}:
                pick = "assignment"
            if pick in ("assignment", "in-progress label"):
                iid = self.record(new, "40", "assign_label", self.assign_literal(), None, ASSIGN_KEY, True,
                                  state=new["state"])
                pi = {"id": iid, "kind": "assign_label", "key": list(ASSIGN_KEY)}
            elif pick == "PR create or edit" and "push" in effects:
                title, body = self.pr_copy(ctx)
                kind, argv, key = self.pr_literal(new, title)
                iid = self.record(new, "40", kind, argv, body, key, True, state=new["state"])
                pi = {"id": iid, "kind": kind, "key": list(key)}
            elif pick in ("review marker", "resolution marker", "replies") and isinstance(under, ftable.Winner):
                pi = self.hold_marker(new, under, ctx, pick)
            else:
                raise refused
        for f, v in (("pending_intent", pi), ("held_result", held)):
            new[f] = v
            fields[f] = v

    def hold_push(self, new, h):
        """A held push (design-step E-16): not an outbox item. Its id
        <job key>-40-<k> takes k from write_seq as record_job_intent does;
        one push_held {id, sha, branch} line, which anchors what the person
        is shown and what row 41 may push, and one status line, which says when
        it is released with no confirmation (its key does not resolve to
        confirm, so row 41k releases it at the next pass)."""
        seq = new.get("write_seq")
        seq = seq if isinstance(seq, int) and not isinstance(seq, bool) and seq > 0 else 0
        name = re.compile("^" + re.escape(self.key) + r"-[0-9a-z]+-([0-9]+)\.json$")
        found = []
        if not self.outbox_linked():
            try:
                found = [int(m.group(1)) for m in (name.match(x) for x in os.listdir(os.path.join(self.jdir, "outbox")))
                         if m]
            except OSError:
                found = []
        k = 1 + max([seq] + found)
        iid = f"{self.key}-40-{k}"
        new["write_seq"] = k
        branch = self.job.get("branch")
        pi = {"id": iid, "kind": "push", "key": ["push"], "sha": h, "branch": branch}
        jobs.append_event(self.paths, self.n, {"type": "push_held", "job": self.key, "pass": self.p.pass_id,
                                               "id": iid, "sha": h, "branch": branch})
        when = f"waits for confirm {iid}" if self.tiers()("push") == "confirm" \
            else "released at the next pass with no confirmation"
        self.p.status("other", f"PUSH_HELD job={self.key} intent={iid} sha={h[:12]} branch={branch} {when}")
        return pi

    def effect_write(self, d, new, fields):
        gh_real = ff.which_real("gh")
        if d.row == "11":
            ci = new.get("confirmed_intent")
            if ci:
                # A confirmed item behind a linked J/outbox is not found.
                item = None if self.outbox_linked() else fgithub.sent_item(self.jdir, ci, self.key)
                if isinstance(item, dict) and item.get("kind") == "assign_label":
                    return
            self.record(new, "11", "assign_label", self.assign_literal(), None, ASSIGN_KEY, True, state=new["state"])
            return
        if d.row not in ("41", "41e", "41k"):
            raise Refused(f"write_row_not_built row={d.row}")
        if self.wrote:
            return
        self.wrote = True
        pi = self.job.get("pending_intent")
        iid = (self.ctx_args.get("intent") if d.row == "41" else (pi or {}).get("id"))
        if isinstance(pi, dict) and pi.get("kind") == "push":
            self.release_push(d, new, fields, pi, iid)
            return
        lines = []
        if d.row == "41e":
            # T:41e records the observed effect; it never runs the write,
            # whose keys may still resolve to confirm.
            self.observe_intent(iid, gh_real, lines)
        else:
            # Behind a linked J/outbox, or when the item does not read, the
            # pending item is not found; a confirm naming another intent is
            # still IntentNotPending, which run_literal raises first.
            if isinstance(pi, dict) and iid == pi.get("id") and \
                    (self.outbox_linked() or fgithub._valid(os.path.join(self.jdir, "outbox", f"{iid}.json"),
                                                            iid, self.key) is None):
                raise IntentUnknown(iid)
            try:
                answer = {}
                effect = fgithub.run_literal(self.paths, dict(self.job, write_seq=new.get("write_seq")), iid,
                                             gh_real, self.login(), tiers=lambda k: self.tiers()(k), lines=lines,
                                             answer=answer)
                if isinstance(pi, dict) and pi.get("kind") in fgithub.PR_KINDS:
                    # A released PR write takes E-15's "After the write"
                    # steps (design-step E-16).
                    self.after_pr_write(new, effect, self.job.get("head_sha"))
                if isinstance(pi, dict) and pi.get("kind") in ("pr_review", "pr_comment"):
                    # Keyed on the kind, never on the row: a marker row 41
                    # or 41k releases gets its ledger entry and marker_posted
                    # line before the replay (design-step F-13, F-17).
                    self.release_marker(pi, iid, effect, answer)
            except ff.StageFails as e:
                for line in lines:
                    self.p.status("other", line)
                self.held_failure(new, fields, iid, " ".join(str(e).split()))
                return
        for line in lines:
            self.p.status("other", line)
        for f, v in (("confirmed_intent", iid), ("pending_intent", None), ("pending_keys", None)):
            new[f] = v
            fields[f] = v

    def release_push(self, d, new, fields, pi, iid):
        """Rows 41, 41e and 41k for a held push (design-step E-16). Row 41's
        id must be the pending one (IntentNotPending otherwise). 41e records
        the push the person made (the PR head is its sha) and runs no git.
        41 and 41k: the push_held line naming iid anchors the push, as it
        anchors what the person was shown. A pending sha that is not the
        line's is refused (push_sha_moved); a job branch or a pending branch
        that is not the line's branch, or a line with no branch, is refused
        (push_branch_moved); and so is a clone HEAD that is no longer sha
        (push_head_moved); each way the push stays held. Otherwise
        push_job_branch pushes sha to that
        branch with expect the head of the held stage result's file (none when
        the file or the field is missing). A PushRefused appends push_refused
        and runs no git, and the row applies, so the replayed result meets
        row 21f; a StageFails takes E-16's steps; a pushed line naming the
        intent marks it sent, the push credit _covered reads."""
        if iid != pi.get("id"):
            raise fgithub.IntentNotPending(iid, pi.get("id"))
        sha = pi.get("sha")
        if d.row == "41e":
            jobs.append_event(self.paths, self.n, {"type": "pushed", "job": self.key, "pass": self.p.pass_id,
                                                   "sha": sha, "intent": iid, "observed": True})
            new["head_sha"] = sha
            new["push_pending"] = None
        else:
            import _flow_factory_person as fperson
            line = fperson.held_line(os.path.join(self.jdir, "events.jsonl"), iid) or {}
            if sha != line.get("sha"):
                raise Refused(f"push_sha_moved intent={iid} sha={fperson._show(str(sha))} "
                              f"held_sha={fperson._show(str(line.get('sha') or 'none'))}")
            held_branch = line.get("branch") if isinstance(line.get("branch"), str) and line.get("branch") else None
            if held_branch is None or pi.get("branch") != held_branch or self.job.get("branch") != held_branch:
                raise Refused(f"push_branch_moved intent={iid} branch={fperson._show(str(pi.get('branch')))} "
                              f"job_branch={fperson._show(str(self.job.get('branch')))} "
                              f"held_branch={fperson._show(str(held_branch or 'none'))}")
            h = self.push_sha()
            if h != sha:
                raise Refused(f"push_head_moved intent={iid} sha={str(sha)[:12]} head={h[:12]}")
            try:
                fgit.push_job_branch(self.paths.fdir, self.job, self.paths, sha, new, base_sha=self.base_sha(),
                                     expect=self.held_head())
            except ff.PushRefused as e:
                jobs.append_event(self.paths, self.n, {"type": "push_refused", "job": self.key,
                                                       "pass": self.p.pass_id, "id": iid,
                                                       "detail": " ".join(str(e).split())})
                self.p.status("other", f"PUSH_REFUSED job={self.key} intent={iid} {' '.join(str(e).split())}")
            except ff.StageFails as e:
                self.held_failure(new, fields, iid, " ".join(str(e).split()))
                return
            else:
                jobs.append_event(self.paths, self.n, {"type": "pushed", "job": self.key, "pass": self.p.pass_id,
                                                       "sha": sha, "intent": iid})
        for f, v in (("confirmed_intent", iid), ("pending_intent", None), ("pending_keys", None)):
            new[f] = v
            fields[f] = v

    def held_head(self):
        """The head of the result file held_result.args.directive names, read
        as replay() reads it, or "none" when the file or the field is missing
        (held_result is the parked event and holds no head)."""
        held = self.job.get("held_result")
        did = (held.get("args") or {}).get("directive") if isinstance(held, dict) else None
        if not isinstance(did, str) or not did or not _result_present(self.paths, self.n, did):
            return "none"
        return self.result_head(_read_json(_result_path(self.paths, self.n, did)))

    def held_failure(self, new, fields, iid, detail):
        """A StageFails raised while a held write is released (design-step
        E-16), whose stored result row 40 already consumed: the release row
        applies, and (ii) a pending stage_failed for held_result's directive
        with args.held = iid is written unless one is there already, (iii)
        stage_result_replaced {directive, from: "held <iid>", detail}, (iv)
        pending_intent, held_result and confirmed_intent cleared on new, so
        the row's replay has nothing to replay."""
        held = self.job.get("held_result") if isinstance(self.job.get("held_result"), dict) else {}
        did = (held.get("args") or {}).get("directive")
        self.held_stage_failed(held, did, iid, detail)
        for f in ("pending_intent", "held_result", "confirmed_intent", "pending_keys"):
            new[f] = None
            fields[f] = None

    def held_stage_failed(self, held, did, iid, detail):
        """Steps (ii) and (iii) of E-16's held case."""
        exists = False
        for name, rec in jobs.pending_events(self.paths, self.n):
            if isinstance(rec, dict) and rec.get("event") == "stage_failed" \
                    and (rec.get("args") or {}).get("held") == iid:
                exists = True
        if not exists:
            self.write_held_failure(held, did, iid, detail)
        jobs.append_event(self.paths, self.n, {"type": "stage_result_replaced", "job": self.key,
                                               "pass": self.p.pass_id, "directive": did, "from": f"held {iid}",
                                               "detail": detail})
        self.p.status("other", f"STAGE_RESULT_REPLACED job={self.key} directive={did} from=held {detail}")

    def write_held_failure(self, held, did, iid, detail):
        """Step (ii) of E-16's held case: the new pending stage_failed."""
        caller = held.get("caller") if isinstance(held.get("caller"), dict) else _me()
        channel = held.get("channel") if isinstance(held.get("channel"), str) else "engine"
        return jobs.store_pending(self.paths, self.n, "stage_failed", {"directive": did, "detail": detail,
                                                                       "held": iid}, channel, caller, {})

    def observe_intent(self, iid, gh_real, lines):
        """Row 41e: record the pending intent's effect as found on GitHub,
        as run_literal records a found effect, and run nothing. An item a
        write_recorded line names is taken as sent; an effect no longer seen
        raises Refused("effect_not_observed"), so the decision fails and the
        job stays parked."""
        pi = self.job.get("pending_intent")
        if not isinstance(pi, dict) or iid != pi.get("id"):
            raise fgithub.IntentNotPending(iid, pi.get("id") if isinstance(pi, dict) else None)
        if self.outbox_linked():
            raise Refused(f"intent_unknown {iid}")
        path = os.path.join(self.jdir, "outbox", f"{iid}.json")
        item = fgithub._valid(path, iid, self.key)
        if item is None:
            raise Refused(f"intent_unknown {iid}")
        changed, _, h = fgithub._checked(os.path.join(self.jdir, "events.jsonl"), item)
        if changed:
            raise changed
        if h["sent"]:
            fgithub._resent(path, item, h)
            return
        if h["dropped"]:
            raise Refused(f"intent_dropped {iid}")
        try:
            effect = fgithub._look(gh_real, item, self.login(), self.paths.main)
        except fgithub.ReadFailed as e:
            raise Refused(f"write_failed {iid}: lookup: {e}") from e
        if not effect:
            raise Refused(f"effect_not_observed {iid}")
        fgithub._sent(self.paths, self.n, path, item, effect)
        lines.append(f"WRITE_SKIPPED job={self.key} intent={iid} found={fgithub._found_text(effect)}")

    def parked_notices(self, d, new, frm, to, ctx=None):
        """B14 step 8: on entry to needs_info a label_add of labels.needsInfo;
        on entry to needs_human the needs-human notice and a label_add of
        labels.needsHuman; on entry to waiting_operator with reason
        tier_confirm the tier-confirm notice; on leaving needs_info or
        needs_human a label_remove of each label in labels_set. Notices,
        never blocking, under issueUpdate, recorded for the row. Returns the
        labels_set line when the list changed, else None."""
        repo = self.repo()
        labels = [x for x in new.get("labels_set") or [] if isinstance(x, str)]
        changed = False
        if frm in LABELLED_PARKS:
            for label in labels:
                self.record(new, d.row, "label_remove", fgithub.literal_label_remove(repo, self.n, label), None,
                            NOTICE_KEY, False, state=to)
            changed = bool(labels)
            labels = []
        if to == "needs_human":
            fintake.effect_needs_human(self.paths, new, repo=repo, row=d.row)
            if new.get("reason") == "question" and ctx is not None:
                self.question_notice(d, ctx, new, repo)
        elif to == "waiting_operator" and new.get("reason") == "tier_confirm" and new.get("pending_keys"):
            fintake.effect_tier_confirm(self.paths, new, list(new["pending_keys"]), repo=repo, row=d.row)
        if to in LABELLED_PARKS:
            label = label_name(LABELLED_PARKS[to])
            self.record(new, d.row, "label_add", fgithub.literal_label_add(repo, self.n, label), None, NOTICE_KEY,
                        False, state=to)
            if label not in labels:
                labels.append(label)
            changed = True
        if changed:
            new["labels_set"] = labels
            # Appended by caller_effects once every other effect ran.
            return {"type": "labels_set", "job": self.key, "time": ff.utc_now(), "labels_set": list(labels)}
        return None

    def question_notice(self, d, ctx, new, repo):
        """Plan 1c B14: on entry to needs_human with reason question, one
        question notice for the ids rows 43 and 43qr block on (the same ids
        effect_blocked_questions sets, computed here because this notice is
        recorded before the handlers run): each qid, its question and
        options as the clone's store holds them, fenced as worker text by
        fquestions.notice_lines, and the answer form of design runner L14.
        Posted alongside the needs-human notice (Inferred: the plan names the
        question notice and does not drop the other)."""
        ids = self.blocked_ids(ctx)
        if not ids:
            return
        parts = []
        for qid in ids:
            stored = fquestions.read_store(self.paths, self.job, only=qid).records.get(qid)
            if not isinstance(stored, dict):
                rec = fquestions.hold_of(self.paths, self.key, qid) or {}
                stored = {"situation": rec.get("text") or "", "options": []}
            parts.append(f"Question {qid}:")
            parts += fquestions.notice_lines(stored)
            parts.append(f"To answer it, comment /flow-factory answer {qid} followed by the number of the option "
                         f"you choose.")
            parts.append("")
        fintake.effect_question_notice(self.paths, new, "\n".join(parts).rstrip("\n"), repo=repo, row=d.row)

    def replay(self):
        """B14 step 10: decide held_result's event once in the resume state,
        with the held channel, caller and facts, without the directive,
        result-file and charge checks (they ran when it first arrived); on
        applied, nomove or refused clear held_result and confirmed_intent
        with a replayed line; on failed or blocked keep both for the next
        pass."""
        held = self.job.get("held_result")
        intent = self.job.get("confirmed_intent")
        if not isinstance(held, dict) or not intent or not isinstance(held.get("event"), str):
            return None
        args = held.get("args") if isinstance(held.get("args"), dict) else {}
        facts = held.get("facts") if isinstance(held.get("facts"), dict) else {}
        v = facts.get("unvouched_session_action")
        self.unvouched = v if isinstance(v, bool) else True
        did = args.get("directive")
        # Never through a linked J/results (_result_present): a missing or
        # linked result gives None.
        result = _read_json(_result_path(self.paths, self.n, did)) \
            if isinstance(did, str) and did and _result_present(self.paths, self.n, did) else None
        # moved, after the replay, says whether this job moved in the pass:
        # by the row that released the park (the replay inside apply), or by
        # the replayed decision itself.
        moved_before, self.moved = self.moved, False
        self.replaying = intent
        try:
            outcome = self.decide(held["event"], held.get("channel"), held.get("caller"), args=args, facts=facts,
                                  result=result if isinstance(result, dict) else None)
        finally:
            self.replaying = None
        parked = outcome == "applied" and self.job.get("state") == "waiting_operator" \
            and isinstance(self.job.get("held_result"), dict) and isinstance(self.job.get("pending_intent"), dict)
        if parked:
            # The replayed decision parked again by row 40 (design-step
            # E-16): its new held result and pending intent stay.
            jobs.append_event(self.paths, self.n, {
                "type": "replayed", "job": self.key, "time": ff.utc_now(), "intent": intent, "event": held["event"],
                "args": args, "outcome": "parked", "fields": {}})
        elif outcome in ("applied", "nomove", "refused"):
            new = dict(self.job, held_result=None, confirmed_intent=None, updated_at=ff.utc_now())
            jobs.write_job(self.paths, new)
            jobs.append_event(self.paths, self.n, {
                "type": "replayed", "job": self.key, "time": ff.utc_now(), "intent": intent, "event": held["event"],
                "args": args, "outcome": outcome, "fields": {"held_result": None, "confirmed_intent": None}})
            self.job = new
        self.moved = moved_before or self.moved
        return outcome

    # 1e push and PR handlers (design-step E-12, E-15, E-16) ------------------
    def push_effects(self, d, ctx, new, fields, names):
        """The push of rows 21, 30 and 34, then row 21's PR write, last of
        the decision's handlers. Row 21 reads the engine copy J/pr/<did>.md
        first (pr_md_invalid missing_copy before any git push or gh call).
        The push takes its sha from main_view at the effect (design-step
        E-12: the check inside the push and the push use one commit), with
        expect = the head of the stage result being decided."""
        if not any(h in names for h in CALLER_1E_PUSH):
            return
        copy = self.pr_copy(ctx) if "pr_write" in names else None
        sha = None
        if "push" in names:
            sha = self.push_sha(fresh=True)
            fgit.push_job_branch(self.paths.fdir, self.job, self.paths, sha, new, base_sha=self.base_sha(),
                                 expect=self.result_head(ctx.result))
        if "pr_write" in names:
            self.pr_write(d, new, sha or new.get("head_sha"), copy)

    # 1f stage writes (#359 design-step F-11, F-12, F-13, F-17) --------------
    def stage_writes(self, d, ctx, new, names):
        """The stage's writes of a review, rework or resolve stage_succeeded
        whose row (not 40, not 21f) lists writes (row 20b's map read for the
        from state), after push_effects: step 0 every body checked
        (write_bodies) before anything is written; step 1 the push of a row
        whose writes list push and that has no push effect (rows 20b and
        26-29r), with expect the result's head as push_effects calls it, and
        none when the job's last pushed line already names that head (the
        replay after a later post failed), StageFails push_head_not_stage_head
        then when the result names another head; steps 2 and 3 the review and the
        resolution marker, each unless the ledger holds an entry of its kind
        for the directive, recorded with the marker_rest of the engine copy
        and run at once (look-first adopts a post whose answer was lost);
        step 4 one reply per reply_targets line not sent yet, every other
        line of the copy a reply_skipped line, the replies sharing one list
        cache. Each marker post is recorded by record_marker."""
        if d.event != "stage_succeeded" or d.state not in STAGE_WRITE_STATES or d.row in STAGE_WRITE_SKIP_ROWS:
            return
        writes = list(getattr(d, "writes", None) or [])
        if not writes:
            return
        did = (ctx.args or {}).get("directive")
        head = self.result_head(ctx.result)
        bodies = self.write_bodies(d.state, did, writes)
        posts = [w for w in writes if w in MARKER_WRITE or w == "replies"]
        pr = new.get("pr")
        if posts and not (isinstance(pr, int) and not isinstance(pr, bool) and pr >= 1):
            raise Refused("marker_no_pr")
        if "push" in writes and "push" not in names:
            sha = self.push_sha(fresh=True)
            if not (self.last_pushed() == sha and not new.get("push_pending")):
                fgit.push_job_branch(self.paths.fdir, self.job, self.paths, sha, new, base_sha=self.base_sha(),
                                     expect=head)
            elif head != sha:
                # The push is skipped because sha already landed; the stage
                # result must still name that head, as push_job_branch's
                # expect check requires.
                raise ff.StageFails(f"push_head_not_stage_head {sha[:12]} {str(head)[:12]}")
        if not posts:
            return
        repo, gh_real, login = self.repo(), ff.which_real("gh"), self.login()
        try:
            entries = fmarkers.ledger_entries(self.paths, self.job)
        except fmarkers.LedgerUnreadable as e:
            raise Refused(" ".join(str(e).split()))
        done = {e.get("kind") for e in entries if e.get("directive") == did}
        lines = []
        try:
            for w in ("review marker", "resolution marker"):
                if w in writes and MARKER_WRITE[w][1] in done:
                    self.posted_line_back(did, MARKER_WRITE[w][1], entries)
                    continue
                if w not in writes:
                    continue
                kind, mark = MARKER_WRITE[w]
                argv = fgithub.literal_pr_review(repo, pr) if kind == "pr_review" else fgithub.literal_pr_comment(repo, pr)
                iid = self.record(new, d.row, kind, argv, None, MARKER_KEY, True, directive=did, marker_kind=mark,
                                  rest=bodies[mark])
                answer = {}
                effect = fgithub.run_recorded(self.paths, new, iid, gh_real, login, tiers=lambda k: self.tiers()(k),
                                              lines=lines, answer=answer)
                self.record_marker({"kind": mark, "directive": did, "intent": iid, "effect": effect,
                                    "cycle": bodies["cycles"][mark], "head_end": head}, answer)
            if "replies" in writes:
                lists = {}
                for cid, rest in bodies["replies"]:
                    iid = self.record(new, d.row, "pr_reply", fgithub.literal_pr_reply(repo, pr, cid), None,
                                      MARKER_KEY, True, directive=did, marker_kind="reply", rest=rest)
                    fgithub.run_recorded(self.paths, new, iid, gh_real, login, tiers=lambda k: self.tiers()(k),
                                         lines=lines, lists=lists)
                for cid in bodies["skipped"]:
                    jobs.append_event(self.paths, self.n, {"type": "reply_skipped", "job": self.key,
                                                           "pass": self.p.pass_id, "directive": did,
                                                           "comment_id": cid})
        finally:
            for line in lines:
                self.p.status("other", line)

    def last_pushed(self):
        """The sha of the job's last pushed line, or None."""
        sha = None
        for line in fmarkers.read_events(self.paths, self.n):
            if isinstance(line, dict) and line.get("type") == "pushed":
                sha = line.get("sha")
        return sha

    def copy_text(self, did, name):
        """The engine copy J/review/<did>/<name>, read with no link
        followed; StageFails marker_body_invalid when it is missing or
        does not read (check_review_out made it at the stage's end)."""
        import _flow_factory_launch as flaunch
        if not isinstance(did, str) or not re.fullmatch(r"[0-9a-z_-]+", did):
            raise ff.StageFails("marker_body_invalid copies_missing")
        path = os.path.join(flaunch.review_copy_dir(self.paths, self.n, did), name)
        if not os.path.lexists(path):
            raise ff.StageFails("marker_body_invalid copies_missing")
        try:
            return _read_with_no_follow(path)
        except (JournalAtomicError, UnicodeDecodeError, OSError):
            raise ff.StageFails("marker_body_invalid copies_unreadable")

    def copy_cycle(self, did, stage, mark):
        """The parsed cycle marker of mark (review or resolution) in the
        engine copy the stage's out file was copied to: review-body.md and
        resolution-marker.md of a review, resolution.md of a rework."""
        name = "review-body.md" if mark == "review" else "resolution-marker.md" if stage == "review" \
            else "resolution.md"
        text = self.copy_text(did, name)
        try:
            return text, fmarkers.parse_cycle(text, mark)
        except fmarkers.CycleInvalid as e:
            raise ff.StageFails(f"marker_body_invalid {e}")

    def write_bodies(self, stage, did, writes):
        """Step 0 of the stage's writes: the bodies after line 1 of every
        marker and reply the writes post, all checked by check_bodies
        before the first write (marker_too_large and marker_body_invalid are
        StageFails). Returns {review, resolution: marker_rest or absent,
        cycles: {mark: cycle number}, replies: [(comment id, reply_rest)]
        not sent yet, skipped: [comment ids the launch did not list]}."""
        out = {"cycles": {}, "replies": [], "skipped": []}
        pairs = {}
        for w in ("review marker", "resolution marker"):
            if w in writes:
                mark = MARKER_WRITE[w][1]
                text, cyc = self.copy_cycle(did, stage, mark)
                pairs[mark] = (text, fmarkers.cycle_line(cyc))
                out["cycles"][mark] = cyc["cycle"]
        texts = []
        if "replies" in writes:
            listed = {x["comment_id"] for x in ftiers.reply_targets(self.jdir, self.job, did)}
            sent = ftiers.sent_replies(self.jdir, self.job, did)
            for x in ftiers.reply_lines(self.jdir, did):
                if x["comment_id"] not in listed:
                    out["skipped"].append(x["comment_id"])
                elif x["comment_id"] not in sent:
                    texts.append((x["comment_id"], self.copy_text(did, x["body_file"])))
        checked = fmarkers.check_bodies(review=pairs.get("review"), resolution=pairs.get("resolution"),
                                        replies=[t for _, t in texts])
        for mark in pairs:
            out[mark] = checked[mark]
        out["replies"] = [(cid, rest) for (cid, _), rest in zip(texts, checked["replies"])]
        return out

    def review_stage_of(self, did):
        m = re.fullmatch(r"issue-[1-9][0-9]*-j[1-9][0-9]*-(review|rework|resolve)-[1-9][0-9]*", str(did))
        if m is None:
            raise Refused(f"marker_directive_invalid {str(did)[:80]}")
        return m.group(1)

    def record_marker(self, inputs, answer):
        """After a marker post, under the job lock (design-step F-13): the
        ledger entry in J/round-<k>/ledger.json first, then a marker_posted
        line with every entry field and the author_association GitHub
        returned. sha256 and the four lists are of the body GitHub returned
        (answer), never of the bytes sent; route, for a review, from the
        launch's J/round-<k>/route.env. inputs: kind (review or
        resolution), directive, intent, effect, cycle, head_end. The entry
        comes first, and when the ledger already holds an entry with this
        intent (a replay after a stop or a failed line between the two
        writes) no entry is appended: only the line the stop lost is
        written, when no marker_posted line names the intent
        (posted_line_back). The stage's writes, which also skip the post
        when the ledger holds the directive's entry of the kind, and the
        release of a held marker (rows 41 and 41k) both call this, and
        nothing else writes a ledger entry."""
        try:
            entries = fmarkers.ledger_entries(self.paths, self.job)
        except fmarkers.LedgerUnreadable as e:
            raise Refused(" ".join(str(e).split()))
        same = [e for e in entries if e.get("intent") == inputs.get("intent")]
        if same:
            self.posted_line_back(inputs["directive"], inputs["kind"], same)
            return
        body = answer.get("body") if isinstance(answer, dict) else None
        if not isinstance(body, str):
            raise Refused(f"marker_answer_no_body {inputs.get('intent')}")
        kind = inputs["kind"]
        effect = inputs.get("effect") if isinstance(inputs.get("effect"), dict) else {}
        count = fmarkers.merge_count(body if kind == "review" else None, body if kind == "resolution" else None)
        rnd = self.fact_round()
        entry = {"kind": kind, "stage": self.review_stage_of(inputs["directive"]), "round": rnd,
                 "directive": inputs["directive"], "intent": inputs["intent"],
                 "id": effect.get("review_id" if kind == "review" else "comment_id"),
                 "head_end": inputs["head_end"], "sha256": ftext.body_sha256(body), "cycle": inputs["cycle"],
                 "findings": count["findings"], "resolved": count["resolved"], "escalated": count["escalated"],
                 "disputed": count["disputed"], "route": self.review_route() if kind == "review" else None}
        fmarkers.ledger_append(self.paths, self.job, rnd, entry)
        jobs.append_event(self.paths, self.n, dict({"type": "marker_posted", "job": self.key, "pass": self.p.pass_id},
                                                   **entry, author_association=answer.get("author_association")))

    def posted_line_back(self, did, mark, entries):
        """On a replay that finds the ledger entry of directive did and kind
        mark (record_marker's first write), the marker_posted line of each
        such entry whose intent no marker_posted line names: a stop between
        record_marker's two writes left the entry alone, and rebuild
        restores a lost ledger file only from these lines. No answer of
        GitHub is at hand, so the line's author_association is null."""
        named = {d.get("intent") for d in fmarkers.read_events(self.paths, self.n)
                 if isinstance(d, dict) and d.get("type") == "marker_posted"}
        for e in entries:
            if e.get("directive") == did and e.get("kind") == mark and e.get("intent") not in named:
                jobs.append_event(self.paths, self.n, dict({"type": "marker_posted", "job": self.key,
                                                            "pass": self.p.pass_id}, **e, author_association=None))
                named.add(e.get("intent"))

    def release_marker(self, pi, iid, effect, answer):
        """The ledger record of a released review or resolution marker
        (rows 41 and 41k, keyed on the item's kind): its directive and
        marker from the intent_recorded line, its cycle from the engine
        copy, head_end the head of the held result."""
        rec = fgithub._records(os.path.join(self.jdir, "events.jsonl")).get(iid) or {}
        did, mark = rec.get("directive"), rec.get("marker")
        if mark not in ("review", "resolution"):
            raise Refused(f"marker_release_unrecorded {iid}")
        _, cyc = self.copy_cycle(did, self.review_stage_of(did), mark)
        self.record_marker({"kind": mark, "directive": did, "intent": iid, "effect": effect,
                            "cycle": cyc["cycle"], "head_end": self.held_head()}, answer)

    def hold_marker(self, new, under, ctx, pick):
        """Row 40's hold of the first confirm-tier marker write not covered
        (design-step F-17), built as the stage's writes build it: the review
        or resolution marker, or the first listed reply not sent yet."""
        did = (ctx.args or {}).get("directive")
        writes = list(under.writes)
        bodies = self.write_bodies(under.state, did, writes)
        pr = new.get("pr")
        if not (isinstance(pr, int) and not isinstance(pr, bool) and pr >= 1):
            raise Refused("marker_no_pr")
        repo = self.repo()
        if pick == "replies":
            if not bodies["replies"]:
                raise Refused("intent_kind_not_built writes=replies")
            cid, rest = bodies["replies"][0]
            kind, mark, argv = "pr_reply", "reply", fgithub.literal_pr_reply(repo, pr, cid)
        else:
            kind, mark = MARKER_WRITE[pick]
            argv = fgithub.literal_pr_review(repo, pr) if kind == "pr_review" else fgithub.literal_pr_comment(repo, pr)
            rest = bodies[mark]
        iid = self.record(new, "40", kind, argv, None, MARKER_KEY, True, state=new["state"], directive=did,
                          marker_kind=mark, rest=rest)
        return {"id": iid, "kind": kind, "key": list(MARKER_KEY)}

    def push_sha(self, fresh=False):
        """H for this decision: the commit Context.prepush read, else (or
        with fresh) main_view's H at this pass's B. A clone config difference
        or a check that cannot run raises Refused (an effect failure)."""
        if not fresh and fgit._hex_sha(self.push_head):
            return self.push_head
        view = fgit.main_view(self.paths.fdir, self.job, self.paths, base_sha=self.base_sha())
        if "clone_config" in view:
            raise Refused(f"push_head_unreadable clone_config {' '.join(str(x) for x in view['clone_config'])}")
        self.push_head = view["head_sha"]
        return self.push_head

    @staticmethod
    def result_head(result):
        """The head a stage result records (the commit its stage-end checks
        ran on, design-step E-12), or "none" when it has none."""
        h = result.get("head") if isinstance(result, dict) else None
        return h if fgit._hex_sha(h) else "none"

    def pr_copy(self, ctx):
        """(title, body) of the engine copy J/pr/<directive id>.md of the
        result being decided, read with read_pr_md's checks (design-step
        E-15 Copy). A copy that is missing, not a regular file or invalid
        raises StageFails("pr_md_invalid missing_copy"); out/pr.md is never
        read."""
        import stat
        did = (ctx.args or {}).get("directive")
        missing = ff.StageFails("pr_md_invalid missing_copy")
        if not isinstance(did, str) or not re.fullmatch(r"[0-9a-z_-]+", did):
            raise missing
        path = os.path.join(self.jdir, "pr", did + ".md")
        try:
            if not stat.S_ISREG(os.lstat(path).st_mode) or _linked_dir(os.path.join(self.jdir, "pr")):
                raise missing
            return fspec.read_pr_md(path, self.key)
        except (Refused, OSError, ValueError) as e:
            raise missing from e

    def pr_literal(self, new, title):
        """(kind, argv, tier key) of row 21's PR write: pr_edit of job.pr
        (issueUpdate) when the job has a PR, else a draft pr_create
        (prCreate) whose title is cleaned as the body is (design-step E-15)."""
        repo = self.repo()
        pr = new.get("pr")
        if isinstance(pr, int) and not isinstance(pr, bool) and pr >= 1:
            return "pr_edit", fgithub.literal_pr_edit(repo, pr), ["issueUpdate"]
        cleaned = fgithub.clean_pr_text(title, self.n, repo)
        return "pr_create", fgithub.literal_pr_create(repo, new.get("branch"), new.get("base"), cleaned), \
            ["prCreate"]

    def pr_write(self, d, new, h, copy):
        """Row 21's PR create or edit (design-step E-15 "When the write
        runs"): recorded blocking and run at once with run_recorded, then
        "After the write". When confirmed_intent names a sent pr_create or
        pr_edit of this job whose effect head is H, the released write was
        this write, and nothing is recorded or run (E-16)."""
        ci = self.job.get("confirmed_intent")
        if isinstance(ci, str) and ci and not self.outbox_linked():
            item = fgithub.sent_item(self.jdir, ci, self.key)
            if isinstance(item, dict) and item.get("kind") in fgithub.PR_KINDS:
                _changed, _body, hist = fgithub._checked(os.path.join(self.jdir, "events.jsonl"), item)
                effect = hist.get("effect") if isinstance(hist, dict) else None
                if isinstance(effect, dict) and effect.get("head") == h:
                    return
        title, body = copy
        kind, argv, key = self.pr_literal(new, title)
        iid = self.record(new, d.row, kind, argv, body, key, True)
        lines = []
        effect = fgithub.run_recorded(self.paths, new, iid, ff.which_real("gh"), self.login(),
                                      tiers=lambda k: self.tiers()(k), lines=lines)
        for line in lines:
            self.p.status("other", line)
        self.after_pr_write(new, effect, h)

    def after_pr_write(self, new, effect, h):
        """E-15 "After the write": job.pr set on new and a pr_recorded {pr,
        head} line, both before the head check, so keep_kill keeps the PR
        and a retried open_pr edits it; the PR head GitHub answered must be
        the pushed commit, else StageFails("pr_head_mismatch")."""
        pr = effect.get("pr") if isinstance(effect, dict) else None
        head = effect.get("head") if isinstance(effect, dict) else None
        if not isinstance(pr, int) or isinstance(pr, bool) or pr < 1:
            raise Refused(f"pr_effect_invalid {str(effect)[:120]}")
        new["pr"] = pr
        jobs.append_event(self.paths, self.n, {"type": "pr_recorded", "job": self.key, "pass": self.p.pass_id,
                                               "pr": pr, "head": head})
        if not isinstance(h, str) or head != h:
            raise ff.StageFails("pr_head_mismatch")

    def stage_fails(self, d, ctx, detail):
        """apply's StageFails branch, after drop_recorded and keep_kill
        (design-step E-12, E-16): replace_result for the row's event."""
        return self.replace_result(d.event, ctx, detail, f"row={d.row}")

    def replace_result(self, event, ctx, detail, where):
        """The stage result being decided replaced by a failed one, for an
        effect's StageFails (stage_fails) and a fact's (decide; #359 F-16).
        Inside replay(): E-16's held case for the intent just released, and
        outcome nomove. For a stored stage result: (i) stage_result_replaced
        {directive, from, detail}, (ii) a pending <same 20
        digits>-stage_failed.json with args.replaces, (iii) the old file
        dropped; outcome "replaced". Anything else is an effect failure, its
        line naming where (the row, or the fact)."""
        did = (ctx.args or {}).get("directive")
        if self.replaying:
            held = self.job.get("held_result") if isinstance(self.job.get("held_result"), dict) else {}
            self.held_stage_failed(held, did, self.replaying, detail)
            return "nomove"
        name, rec = self.pending_name, self.pending_rec
        if isinstance(name, str) and isinstance(rec, dict) and event == "stage_succeeded" \
                and isinstance(did, str) and did:
            jobs.append_event(self.paths, self.n, {"type": "stage_result_replaced", "job": self.key,
                                                   "pass": self.p.pass_id, "directive": did, "from": name,
                                                   "detail": detail})
            new_rec = dict(rec, event="stage_failed",
                           args=dict(rec.get("args") or {}, detail=detail, replaces=name))
            try:
                self.write_replacement(name[:20] + "-stage_failed.json", new_rec)
            except Refused as e:
                # The replacement cannot be written (one is there already,
                # from a stop after step (ii)): the old file stays, and the
                # next pass's reader drops it if the replacement names it.
                self.p.status("other", f"EFFECT_FAILED job={self.key} {where} {detail} {e}")
                self.failed = True
                return "failed"
            jobs.drop_pending(self.paths, self.n, name)
            self.p.status("other", f"STAGE_RESULT_REPLACED job={self.key} directive={did} from={name} {detail}")
            self.failed = True
            return "replaced"
        self.p.status("other", f"EFFECT_FAILED job={self.key} {where} {detail}")
        self.failed = True
        return "failed"

    def write_replacement(self, name, rec):
        """Step (ii) of E-12's replacement: the new pending file, written
        exclusively under the name given."""
        return jobs.store_pending(self.paths, self.n, rec["event"], rec.get("args") or {}, rec.get("channel"),
                                  rec.get("caller"), rec.get("facts") if isinstance(rec.get("facts"), dict) else {},
                                  comment=rec.get("comment"), name=name)

    def row_status_lines(self, job, row):
        if row == "43g":
            for entry in job.get("orphan_groups") or []:
                if orphan_alive(entry):
                    self.p.status("orphan", f"ORPHAN_GROUP job={self.key} pgid={entry['pgid']} stage={entry['stage']}")

    # effects -------------------------------------------------------------
    def snapshot(self, new, row):
        wt = self.job.get("worktree")
        if not isinstance(wt, str) or not os.path.isdir(wt):
            return
        ref = fgit.snapshot(self.paths.fdir, wt, os.path.join(self.jdir, "clone-config"), self.n, f"row {row}")
        k = int(ref.rsplit("-", 1)[1])
        entry = {"ref": ref, "k": k, "reason": f"row {row}", "at": ff.utc_now()}
        new["snapshots"] = list(new.get("snapshots") or []) + [entry]
        jobs.append_event(self.paths, self.n, dict({"type": "snapshot", "job": self.key, "pass": self.p.pass_id},
                                                   **entry, snapshots=new["snapshots"]))
        self._clone = None

    def reset(self):
        wt = self.job.get("worktree")
        if not isinstance(wt, str) or not os.path.isdir(wt):
            return
        fgit.reset_and_clean(self.paths.fdir, wt, os.path.join(self.jdir, "clone-config"))
        self._clone = None

    def terminal(self, new):
        # The job's questions are copied into J/questions-final before the
        # clone can be reused (plan 1c B13 step 4). The copy never stops the
        # terminal move: whatever goes wrong is a status line.
        try:
            for line in fquestions.copy_on_terminal(self.paths, self.job):
                self.p.status("other", line)
        except Exception as e:  # noqa: BLE001 - the job still ends
            self.p.status("other", f"QUESTION_STORE_UNREADABLE job={self.key} question_copy_failed "
                                   f"({' '.join(str(e).split())}) at=terminal")
        # The read-only token leaves the job's gh folder (plan 1c B9 step 2).
        jobs.remove_worker_token(self.job)
        # The worker's temp folder goes too (lead decisions after waves 5-7).
        jobs.remove_worker_tmp(self.job)
        try:
            fgit.copy_refs_to_main(self.paths.fdir, self.job.get("worktree"), self.paths.main, self.n)
        except (fgit.GitFailed, fgit.CloneConfigChanged) as e:
            self.p.status("other", f"TERMINAL_CLEANUP_FAILED job={self.key} {e}")

    def kill_current(self, new, d=None, args=None):
        """Revoke the current directive's live lease, SIGKILL its launcher and
        kill claude's group; charge the run the launcher can no longer
        charge; record a group not confirmed gone in orphan_groups. Nothing
        is killed for a lease already revoked (liveness did it) or no lease.

        The result-in-hand rule (design-step E-12): when the decision holds
        the current directive's result (its event is a result event whose
        args.directive is that directive, and the result file is present),
        the revocation writes revoked_holding_result, the state in which a
        kept or replacement record of that result is next decided: the
        resume_state row 40 records, else the job's state before the
        decision. A lease already revoked that carries the marker loses it
        when the decision does not hold the result and moves the job to
        another state than the marker names."""
        did = self.job.get("directive")
        if not did:
            return
        lease = _read_json(_lease_path(self.paths, self.n, did))
        if not isinstance(lease, dict):
            return
        holds = d is not None and (d.event in RESULT_EVENTS or d.event.startswith("judge_")) \
            and isinstance(args, dict) and args.get("directive") == did and _result_present(self.paths, self.n, did)
        if lease.get("revoked_at") is not None:
            mark = lease.get("revoked_holding_result")
            if mark is not None and not holds and mark != new.get("state"):
                lease.pop("revoked_holding_result", None)
                _write_json(_lease_path(self.paths, self.n, did), lease, "lease")
            return
        marker = None
        if holds:
            marker = new.get("resume_state") if new.get("state") == "waiting_operator" else self.job["state"]
        gone = self.revoke_and_kill(did, lease, new, marker)
        self.charge_lost_run(did, lease, new)
        self.group_gone = gone
        self._clone = None

    def revoke_and_kill(self, did, lease, new, marker=None):
        lease["revoked_at"] = ff.utc_now()
        if isinstance(marker, str):
            lease["revoked_holding_result"] = marker
        _write_json(_lease_path(self.paths, self.n, did), lease, "lease")
        lp, ls = lease.get("launcher_pid"), lease.get("launcher_start")
        if isinstance(lp, int) and not isinstance(lp, bool) and lp > 1 and fcaller.lstart(lp) == ls:
            try:
                os.kill(lp, signal.SIGKILL)
            except OSError:
                pass
        pgid, cstart = lease.get("child_pgid"), lease.get("child_start")
        gone = kill_group(pgid, cstart, min(2.0, max(0.0, self.p.left())))
        if not gone and isinstance(pgid, int) and not isinstance(cstart, str):
            # No start was recorded: the group is recorded with its leader's
            # start now, so orphan_alive follows it from here on.
            cstart = fcaller.lstart(pgid)
        if not gone and isinstance(pgid, int) and isinstance(cstart, str):
            directive = _read_json(_directive_path(self.paths, self.n, did)) or {}
            entry = {"pgid": pgid, "start": cstart, "stage": directive.get("stage") or self.job["state"],
                     "recorded_at": ff.utc_now()}
            new["orphan_groups"] = list(new.get("orphan_groups") or []) + [entry]
            jobs.append_event(self.paths, self.n, dict({"type": "orphan_group", "job": self.key,
                                                        "pass": self.p.pass_id, "directive": did},
                                                       **entry, orphan_groups=new["orphan_groups"]))
        # A killed launcher could not remove the read-only token; the job
        # waits without it (plan 1c B9 step 2).
        jobs.remove_worker_token(self.job)
        return gone

    def charged(self, job, did):
        """Whether the run of directive did is charged in job: a cost.runs
        entry for it whose basis is not verdict_judge (the verdict judge's
        cost is a run of its own, design-step D-28, counted by
        verdict_charged)."""
        return any(isinstance(r, dict) and r.get("directive") == did and r.get("basis") != "verdict_judge"
                   for r in (job.get("cost") or {}).get("runs") or [])

    def verdict_charged(self, job, did):
        return any(isinstance(r, dict) and r.get("directive") == did and r.get("basis") == "verdict_judge"
                   for r in (job.get("cost") or {}).get("runs") or [])

    def add_verdict_charge(self, new, did, stage, usd):
        """The verdict judge's cost as its own run (design-step D-28): a
        cost.runs entry and a charge event with session_id null and basis
        verdict_judge, once; cost.dearest_turn_usd as it stands goes into the
        event and does not change."""
        if usd is None or self.verdict_charged(new, did):
            return
        self.add_charge(new, did, stage, None, {"charged_usd": usd, "basis": "verdict_judge", "total_cost_usd": usd,
                                                "since_last_usd": None}, None)

    def add_charge(self, new, did, stage, sid, charge, dearest):
        """Add one run's charge to new (cost.usd_total, stage_usd, runs,
        dearest_turn_usd, sessions) and append the charge event, as the
        launcher's own report does."""
        cost = new.setdefault("cost", {"usd_total": 0, "runs": [], "stage_usd": {}, "dearest_turn_usd": 0})
        charged = jobs.usd(charge["charged_usd"])
        cost["usd_total"] = jobs.usd(cost.get("usd_total", 0)) + charged
        cost.setdefault("stage_usd", {})
        cost["stage_usd"][stage] = jobs.usd(cost["stage_usd"].get(stage, 0)) + charged
        cost.setdefault("runs", []).append({"directive": did, "session_id": sid, "charged_usd": charged,
                                            "basis": charge["basis"],
                                            "total_cost_usd": jobs.usd(charge.get("total_cost_usd")),
                                            "since_last_usd": jobs.usd(charge.get("since_last_usd"))})
        if dearest is not None:
            cost["dearest_turn_usd"] = max(jobs.usd(cost.get("dearest_turn_usd", 0)), dearest)
        if sid and charge.get("total_cost_usd") is not None:
            totals = dict(new.get("last_session_total") or {})
            totals[sid] = jobs.usd(charge["total_cost_usd"])
            new["last_session_total"] = totals
        if sid and stage in self.p.table.states:
            new.setdefault("sessions", {})[stage] = sid
        jobs.append_event(self.paths, self.n, {
            "type": "charge", "job": self.key, "pass": self.p.pass_id, "directive": did, "stage": stage,
            "session_id": sid, "charged_usd": charged, "basis": charge["basis"],
            "total_cost_usd": jobs.usd(charge.get("total_cost_usd")),
            "since_last_usd": jobs.usd(charge.get("since_last_usd")),
            "dearest_turn_usd": cost.get("dearest_turn_usd", 0)})

    def stream_session(self, did, directive):
        rdir = os.path.join(self.jdir, "results")
        stream = os.path.join(rdir, did + ".stream.jsonl")
        # Never through a linked J/results, or a linked stream file.
        linked = _linked_dir(rdir) or os.path.islink(stream)
        init = {} if linked else ff.init_event(ff.stream_events(stream)) or {}
        sid = init.get("session_id") if isinstance(init.get("session_id"), str) else None
        if directive.get("kind") != "worker":
            return None
        return sid or directive.get("session_id")

    def charge_lost_run(self, did, lease, new):
        """Charge a run whose launcher died or was killed (limit plus the
        allowance, basis limit_plus_turn), once: only when no result file
        exists, no pending-report line from this lease's launcher holds the
        launcher's own report, no charge for the directive is recorded, and
        claude was started (the lease names a child)."""
        if self.charged(new, did) or _result_present(self.paths, self.n, did):
            return
        if lease.get("child_pid") is None:
            return
        for line in self.report_lines(did):
            if isinstance(line, dict) and line.get("caller_pid") == lease.get("launcher_pid") \
                    and line.get("caller_start") == lease.get("launcher_start"):
                return
        directive = _read_json(_directive_path(self.paths, self.n, did)) or {}
        limit = directive.get("max_budget_usd")
        if limit is None:
            return
        charge = jobs.charge_run(None, directive.get("start_mode") or "fresh", None, limit,
                                 jobs.turn_allowance(new))
        stage = directive.get("stage") or self.job["state"]
        self.add_charge(new, did, stage, self.stream_session(did, directive), charge, None)
        # A build whose launcher was lost after the verdict judge replied:
        # the reply's cost too (design-step D-28, Time and cost limits).
        self.add_verdict_charge(new, did, stage, self.lost_verdict_cost(did))

    def lost_verdict_cost(self, did):
        """The total_cost_usd of <results dir>/<did>.verdict.json when it is
        a JSON object with a number there (read with the judge reply's cap),
        else None."""
        path = os.path.join(self.jdir, "results", did + ".verdict.json")
        if _linked_dir(os.path.join(self.jdir, "results")) or os.path.islink(path) or not os.path.isfile(path):
            return None
        try:
            with open(path, "rb") as f:
                raw = f.read(4 * 1024 * 1024 + 1)
            obj = json.loads(raw.decode("utf-8")) if len(raw) <= 4 * 1024 * 1024 else None
        except (OSError, ValueError, UnicodeDecodeError):
            return None
        cost = ff.cost_number(obj.get("total_cost_usd")) if isinstance(obj, dict) else None
        return jobs.usd(cost) if cost is not None else None

    # the sync's writes (B14 step 1, plan 3.2) ---------------------------------
    def sync_writes(self):
        """Under the job lock, before load_pending, for a job with a complete
        issue-sync entry: B5's commands stored (and commands_seen), the
        label-removal notes, then J/sync/issue-set.json and job.json's
        issue_digest and priority_high, from the snapshot with the answers
        file read now."""
        entry = self.p.issue_sync.get(self.n)
        if entry is None:
            return
        import _flow_factory_commands as fcommands
        snap = entry["snapshot"]
        try:
            repo, login = self.repo(), self.login()
            reads = fcommands.marker_reads(self.paths, self.n, self.key)
            for cmd in fcommands.scan(snap, self.job, self.p.perms, login, self.p.table, reads=reads, paths=self.paths):
                for line in fcommands.store(self.paths, self.job, cmd, repo=repo, caller=self.p.me):
                    self.p.status("sync", line)
            # Only now has every command of this read been judged, so only
            # now may a later notice's floor rest on it.
            fcommands.record_scan(self.paths, self.job, snap, self.p.pass_id)
            label = jobs.setting("flow.factory.label", "flow:factory")
            for note in fcommands.label_notes(snap, self.job, label):
                fcommands.store_label_note(self.paths, self.job, note, repo=repo)
            data = self.issue_set_data(snap)
            sdir = os.path.join(self.jdir, "sync")
            jobs._ensure(self.paths, sdir)
            _atomic_write(os.path.join(sdir, "issue-set.json"),
                          json.dumps(dict(data, synced_at=ff.utc_now()), sort_keys=True, ensure_ascii=False) + "\n")
        except (Refused, ValueError, JournalAtomicError) as e:
            self.p.status("sync", f"SYNC_WRITE_FAILED job={self.key} {' '.join(str(e).split())}")
            return
        high = label_name("priorityHigh") in (snap.get("labels") or [])
        if self.job.get("issue_digest") != data["digest"] or self.job.get("priority_high") is not high:
            self.job = dict(self.job, issue_digest=data["digest"], priority_high=high, updated_at=ff.utc_now())
            jobs.write_job(self.paths, self.job)

    def issue_set_data(self, snap):
        """ftext.issue_set of the snapshot with the answers file read now
        (sync_writes; wait computes the digest from it in memory, plan 1c
        B16). An answers file that is not a list raises Refused."""
        answers = _read_json(os.path.join(self.jdir, "answers.json")) \
            if os.path.lexists(os.path.join(self.jdir, "answers.json")) else []
        if not isinstance(answers, list):
            raise Refused(f"answers_unreadable {os.path.join(self.jdir, 'answers.json')}")
        return ftext.issue_set(dict(snap, answers=[{"qid": a.get("qid"), "text": a.get("text")}
                                                   for a in answers if isinstance(a, dict)]),
                               self.job.get("needs_info"), self.job.get("revouched_replies"))

    def sync_fingerprint(self, digest=None):
        """sync_seen's value (plan 3.1, the github_change raise rule): a
        sha256 over the job's state, the 1b issue facts, issue_digest and the
        ids of the comments and events observed; None with no entry. digest
        replaces job.json's issue_digest (wait's in-memory digest, plan 1c
        B16; None: job.json's value)."""
        entry = self.p.issue_sync.get(self.n)
        if entry is None:
            return None
        snap = entry["snapshot"]
        data = {"state": self.job.get("state"), "facts": self.issue_facts(),
                "issue_digest": self.job.get("issue_digest") if digest is None else digest,
                "comments": sorted(c.get("id") for c in snap.get("comments") or [] if isinstance(c.get("id"), int)),
                "events": sorted(e.get("id") for e in snap.get("events") or [] if isinstance(e.get("id"), int))}
        if self.job.get("state") == "ready" and _pos_pr(self.job.get("pr")):
            # A ready job's PR markers, from any author with each one's
            # association, and the trust list merge would read them with
            # (#359 design-step F-24); a job the sync left unread for the
            # time budget has no fingerprint in this pass.
            read = self.p.marker_reads.get(self.n)
            if read is None:
                return None
            data["markers"] = "unreadable" if "failed" in read else \
                fmarkers.markers_digest(read["comments"], read["reviews"])
            trust = self.p._trust
            data["trust"] = ftext.digest(trust[1]["list"]) if trust is not None and trust[0] == "ok" else "unreadable"
        return hashlib.sha256(json.dumps(data, sort_keys=True).encode("utf-8")).hexdigest()

    # the events ----------------------------------------------------------
    def events(self):
        """The job's events of this pass, then the waiting ready job's
        MARKER_READ_FAILED line (#359 F-16), which a pass with no event
        prints too. Before the events, a ready job whose sync read both its
        marker lists and its trust list after a failure gets its
        marker_read_ok line (F-24), so a recovery that changed nothing, which
        raises no event, ends the wait line too."""
        try:
            if self.job.get("state") == "ready" and self.p.markers_read(self.n):
                self.marker_read_ok()
            self.job_events()
        finally:
            self.marker_wait_line()

    def job_events(self):
        p = self.p
        adopted = p.adopted.get(self.n)
        if isinstance(adopted, str) and adopted == self.job.get("push_pending"):
            # The PR head the sync read is the engine's own push whose job
            # write was lost (design-step E-12).
            self.job = dict(self.job, head_sha=adopted, push_pending=None, updated_at=ff.utc_now())
            jobs.write_job(self.paths, self.job)
            jobs.append_event(self.paths, self.n, {"type": "push_adopted", "job": self.key, "pass": p.pass_id,
                                                   "sha": adopted})
        # A release whose replay did not finish (the process died between
        # the release and the replayed line, or the replay failed or was
        # blocked): replay first, then the events of event_order unless the
        # replay moved the job (B14 step 10).
        if self.job.get("state") != "waiting_operator" and isinstance(self.job.get("held_result"), dict) \
                and self.job.get("confirmed_intent"):
            self.replay()
            if self.moved:
                return
        # The sync's new changes join pending_changes first.
        fresh = p.fresh_changes.get(self.n) or []
        changes = list(self.job.get("pending_changes") or [])
        added = [f for f in fresh if f not in changes]
        if added:
            self.job = dict(self.job, pending_changes=changes + added, updated_at=ff.utc_now())
            jobs.write_job(self.paths, self.job)
            jobs.append_event(self.paths, self.n, {"type": "pending_changes", "job": self.key, "pass": self.p.pass_id,
                                                   "added": added, "pending_changes": changes + added})
        # The engine's poll count, before any event (plan 1c B13 contract):
        # a hold that must park is parked before an answer to it is decided.
        self.hold_count()
        pending = self.load_pending()
        order = self.p.table.data["event_order"]
        seen = self.sync_fingerprint()
        live = seen is not None and seen != self.job.get("sync_seen") and \
            self.job["state"] in p.table.events.get("github_change", {}).get("occurs_in", [])
        github_raised = False
        pf = p.table.pass_first
        if pf.get("event") == "github_change" and all(
                (f in (self.job.get("pending_changes") or [])) == v for f, v in pf.get("when", {}).items()):
            github_raised = True
            self.run_engine_event("github_change")
        for event in order:
            if self.moved:
                return
            if event == "github_change":
                if not github_raised and (self.job.get("pending_changes") or live):
                    github_raised = True
                    outcome = self.run_engine_event("github_change")
                    if outcome in ("applied", "nomove") and seen is not None:
                        # Stored only once github_change was evaluated
                        # (plan 3.1); a moved job re-raises in its new state.
                        self.job = dict(self.job, sync_seen=seen, updated_at=ff.utc_now())
                        jobs.write_job(self.paths, self.job)
            elif event == "lease_expired":
                self.apply_reports()
                if not self.moved:
                    self.liveness()
            elif event == "sync_tick":
                if self.job["state"] in p.table.events.get("sync_tick", {}).get("occurs_in", []):
                    self.run_engine_event("sync_tick")
            elif event == "launch_due":
                continue
            elif event == "question_stored":
                self.question_scan()
            for name, rec in pending.get(event, []):
                if self.moved:
                    return
                self.apply_pending(event, name, rec)

    def _worker_state(self):
        """Whether the job is in a state question_stored occurs in and names
        a clone that is a real folder (no clone yet: no store to read)."""
        occurs = self.p.table.events.get("question_stored", {}).get("occurs_in", [])
        wt = self.job.get("worktree")
        return self.job.get("state") in occurs and isinstance(wt, str) and os.path.isdir(wt) \
            and not os.path.islink(wt)

    def hold_count(self):
        """count_polls for the job's held questions, with this pass's
        interactive_presence; one status line per park or refused read."""
        if not self._worker_state():
            return
        for line in fquestions.count_polls(self.paths, self.job, self.p.interactive_presence()):
            word, _, rest = line.partition(" ")
            self.p.status("other", f"{word.upper()} {rest}")

    def question_scan(self):
        """T:events.question_stored, raised by the scan of the job's clone
        store (plan 1c B13 contract): for each blocking open question of the
        job's issue with no J/questions/<qid>.json, the hold record is written
        under the job lock, then the event is decided; one decided later (a
        fact failed or is unbuilt) is stored for the next pass, since the
        record keeps the scan from raising it again."""
        if not self._worker_state():
            return
        s = fquestions.scan(self.paths, self.job)
        for name, why in s.refused:
            self.p.status("other", f"QUESTION_STORE_REFUSED job={self.key} file={name} reason={why}")
        if s.unreadable:
            self.p.status("other", f"QUESTION_STORE_UNREADABLE job={self.key} {s.unreadable}")
        for q in s.questions:
            if self.moved:
                return
            qid = q["id"]
            if os.path.lexists(os.path.join(self.jdir, "questions", qid + ".json")):
                continue
            try:
                fquestions.write_raised(self.paths, self.job, q)
            except Refused as r:
                self.p.status("other", f"QUESTION_STORE_REFUSED job={self.key} {' '.join(str(r).split()[1:])}")
                continue
            if self.decide("question_stored", "engine", None, args={"qid": qid}) in ("failed", "blocked"):
                jobs.store_pending(self.paths, self.n, "question_stored", {"qid": qid}, "engine",
                                   {"pid": os.getpid(), "start": "", "ancestry": []}, {})

    def result_lines(self, did, result):
        """The question line a run's result names (the launcher's
        question_store_refused or question_unanswered detail), printed by the
        pass that applies the result."""
        detail = result.get("detail") if isinstance(result, dict) else None
        if isinstance(detail, str) and detail.startswith("question_"):
            word, _, rest = detail.partition(" ")
            self.p.status("other", f"{word.upper()} job={self.key} directive={did} {rest}")

    def run_engine_event(self, event):
        self.unvouched = True
        self.event_at = None
        return self.decide(event, "engine", None)

    def load_pending(self):
        """{event: [(name, record)]} of J/pending, seq order; a file that
        cannot be read, or names no event of the table, is refused and
        removed."""
        out = {}
        try:
            found = jobs.pending_events(self.paths, self.n)
        except OSError:
            # A real J/pending that cannot be listed or read: the job is
            # refused for this pass, as a linked one is (factory_dir_refused),
            # and its events wait for a person.
            raise Refused(f"pending_unlisted {os.path.relpath(os.path.join(self.jdir, 'pending'), self.paths.main)}")
        for name, rec in found:
            event = name.split("-", 1)[1][:-len(".json")]
            if isinstance(rec, jobs.Unreadable) or event not in self.p.table.events or rec.get("event") != event:
                self.refuse(f"EVENT_REFUSED={event} state={self.job['state']}")
                jobs.drop_pending(self.paths, self.n, name)
                continue
            out.setdefault(event, []).append((name, rec))
        # A stage result a StageFails replaced (design-step E-12 Recovery):
        # the file a stage_failed record names in args.replaces is dropped
        # before anything is decided, but only for a record whose name has
        # the same 20 digits and whose detail starts with a StageFails
        # detail; any other record's args.replaces is ignored.
        drop = set()
        for name, rec in out.get("stage_failed", []):
            a = rec.get("args") if isinstance(rec.get("args"), dict) else {}
            old, detail = a.get("replaces"), a.get("detail")
            if isinstance(old, str) and old != name and old[:20] == name[:20] and isinstance(detail, str) \
                    and detail.split(" ", 1)[0] in STAGE_FAILS_DETAILS:
                drop.add(old)
        for event in list(out):
            kept = []
            for name, rec in out[event]:
                if name in drop:
                    jobs.drop_pending(self.paths, self.n, name)
                else:
                    kept.append((name, rec))
            out[event] = kept
        return out

    def report_refused(self, did, reason, source):
        jobs.append_event(self.paths, self.n, {"type": "report_refused", "job": self.key, "pass": self.p.pass_id,
                                               "directive": did, "reason": reason, "source": source})

    def directive_check(self, did):
        """None when a result for did may be applied: did is the job's
        current directive and its lease, when there is one, is not revoked.
        Else the reason it is refused."""
        if not isinstance(did, str) or did != self.job.get("directive"):
            return "not_current"
        lease = _read_json(_lease_path(self.paths, self.n, did))
        if isinstance(lease, dict) and lease.get("revoked_at") is not None:
            # The result-in-hand rule (design-step E-12): a lease revoked by
            # the decision that held this result passes in the state its
            # marker names, while the result file is present.
            if lease.get("revoked_holding_result") == self.job.get("state") \
                    and _result_present(self.paths, self.n, did):
                return None
            return "lease_revoked"
        return None

    def apply_pending(self, event, name, rec):
        args = rec.get("args") or {}
        is_result = event in RESULT_EVENTS or event.startswith("judge_")
        if is_result:
            did = args.get("directive")
            why = self.directive_check(did)
            if why is None and not _result_present(self.paths, self.n, did):
                why = "no_result"
            if why is not None:
                self.report_refused(did, why, name)
                jobs.drop_pending(self.paths, self.n, name)
                return
            self.charge_from_result(did)
        facts = rec.get("facts") if isinstance(rec.get("facts"), dict) else {}
        v = facts.get("unvouched_session_action")
        self.unvouched = v if isinstance(v, bool) else True
        # The event's own time, for the re-vouch input (R7): the comment's
        # creation for a comment command, else when it was stored.
        comment = rec.get("comment") if isinstance(rec.get("comment"), dict) else {}
        self.event_at = comment.get("created_at") or rec.get("raised_at")
        result = _read_json(_result_path(self.paths, self.n, args.get("directive"))) if is_result else None
        if is_result:
            self.result_lines(args.get("directive"), result)
        self.pending_name, self.pending_rec = name, rec
        try:
            outcome = self.decide(event, rec.get("channel"), rec.get("caller"), args=args, facts=facts,
                                  result=result if isinstance(result, dict) else None)
        finally:
            self.pending_name, self.pending_rec = None, None
        if outcome in ("applied", "nomove", "refused"):
            jobs.drop_pending(self.paths, self.n, name)

    def charge_from_result(self, did):
        """A result the launcher wrote without charging the job (its bare
        result after a failure, or a result whose charge it never applied):
        charge it now from the result's own charge, once, and its verdict
        judge's cost (verdict.charged_usd) as a run of its own, once."""
        result = _read_json(_result_path(self.paths, self.n, did))
        if not isinstance(result, dict):
            return
        verdict = result.get("verdict") if isinstance(result.get("verdict"), dict) else {}
        vcost = verdict.get("charged_usd")
        worker = not self.charged(self.job, did) and result.get("charged_usd") is not None \
            and bool(result.get("charge_basis"))
        judge = vcost is not None and not self.verdict_charged(self.job, did)
        if not worker and not judge:
            return
        directive = _read_json(_directive_path(self.paths, self.n, did)) or {}
        stage = directive.get("stage") or self.job["state"]
        sid = result.get("session_id") if isinstance(result.get("session_id"), str) else None
        new = dict(self.job)
        new["cost"] = json.loads(json.dumps(jobs._jsonable(self.job.get("cost") or {})))
        if worker:
            self.add_charge(new, did, stage, sid, {"charged_usd": result["charged_usd"],
                                                   "basis": result["charge_basis"],
                                                   "total_cost_usd": result.get("total_cost_usd"),
                                                   "since_last_usd": result.get("since_last_usd")}, None)
        if judge:
            self.add_verdict_charge(new, did, stage, jobs.usd(vcost))
        new["updated_at"] = ff.utc_now()
        jobs.write_job(self.paths, new)
        self.job = new

    # pending-report lines --------------------------------------------------
    def report_lines(self, did):
        path = _report_path(self.paths, self.n, did)
        if not os.path.lexists(path):
            return []
        try:
            text = _read_with_no_follow(path)
        except (JournalAtomicError, UnicodeDecodeError):
            return [None]
        out = []
        for raw in text.splitlines():
            if not raw.strip():
                continue
            try:
                out.append(json.loads(raw))
            except ValueError:
                out.append(None)
        return out

    def apply_reports(self):
        """The shell's pending-report lines of every directive of the job. A
        line is applied only when it is for the current directive, its lease
        is not revoked, and caller_pid and caller_start are the lease's
        launcher_pid and launcher_start; every other line is recorded as
        report_refused. The file is removed once its lines are handled."""
        ddir = os.path.join(self.jdir, "directives")
        if _linked_dir(ddir):
            # Never listed, read or removed through a link.
            return
        try:
            names = sorted(x for x in os.listdir(ddir) if x.endswith(".pending-report.jsonl"))
        except OSError:
            return
        for fname in names:
            if self.moved:
                return
            did = fname[:-len(".pending-report.jsonl")]
            path = os.path.join(ddir, fname)
            if os.path.islink(path) or not os.path.isfile(path):
                self.report_refused(did, "not_a_regular_file", fname)
                os.unlink(path)
                continue
            lease = _read_json(_lease_path(self.paths, self.n, did))
            keep = False
            for line in self.report_lines(did):
                why = self.directive_check(did)
                if why is None and not isinstance(lease, dict):
                    why = "no_lease"
                if why is None and not (isinstance(line, dict) and isinstance(line.get("report"), dict)
                                        and line.get("directive") == did):
                    why = "malformed"
                if why is None and (line.get("caller_pid") != lease.get("launcher_pid")
                                    or line.get("caller_start") != lease.get("launcher_start")):
                    why = "not_launcher"
                if why is None and (_linked_dir(os.path.join(self.jdir, "results")) or os.path.islink(
                        os.path.join(self.jdir, "results", did + ".stream.jsonl"))):
                    # The result and the stream would be read and written
                    # through the link.
                    why = "results_linked"
                if why is None and os.path.lexists(_result_path(self.paths, self.n, did)):
                    why = "result_exists"
                if why is not None:
                    self.report_refused(did, why, "pending-report")
                    continue
                if self.apply_report(did, line["report"], line) == "keep":
                    keep = True
            if not keep:
                try:
                    os.unlink(path)
                except FileNotFoundError:
                    pass

    def apply_report(self, did, report, line):
        """In the engine, what the launcher's in-process report does: the
        result file, the charge from the run's own stream, the charge and
        result_applied events, then the stage event. A stage event that cannot
        be decided now (a fact failed, or one is unbuilt) is stored as the
        launcher's pending event, as the launcher's own report stores it, so
        apply_pending keeps it until it can be; dropped with the line, the
        next pass would launch the stage afresh."""
        directive = _read_json(_directive_path(self.paths, self.n, did)) or {}
        stage = directive.get("stage") or self.job["state"]
        mode = directive.get("start_mode") or "fresh"
        stream = os.path.join(self.jdir, "results", did + ".stream.jsonl")
        result_event = ff.result_event(stream)
        resumed = (self.job.get("sessions") or {}).get(stage) if mode == "resume" else None
        previous = (self.job.get("last_session_total") or {}).get(resumed) if resumed else None
        limit = directive.get("max_budget_usd")
        if limit is None:
            self.report_refused(did, "unclaimed", "pending-report")
            return "drop"
        new = json.loads(json.dumps(jobs._jsonable(self.job)))
        charge = jobs.charge_run(result_event, mode, previous, limit, jobs.turn_allowance(new))
        record = dict(report)
        record["directive"] = did
        record["charged_usd"] = jobs.usd(charge["charged_usd"])
        record["charge_basis"] = charge["basis"]
        record["total_cost_usd"] = jobs.usd(charge["total_cost_usd"])
        record["since_last_usd"] = jobs.usd(charge["since_last_usd"])
        try:
            _write_json(_result_path(self.paths, self.n, did), record, "result")
        except Refused as r:
            self.report_refused(did, f"result_invalid {r}", "pending-report")
            return "drop"
        sid = record.get("session_id") if isinstance(record.get("session_id"), str) else None
        if not self.charged(new, did):
            self.add_charge(new, did, stage, sid, charge, jobs.dearest_turn(stream))
        verdict = record.get("verdict") if isinstance(record.get("verdict"), dict) else {}
        if verdict.get("charged_usd") is not None:
            self.add_verdict_charge(new, did, stage, jobs.usd(verdict["charged_usd"]))
        new["updated_at"] = ff.utc_now()
        jobs.write_job(self.paths, new)
        self.job = new
        jobs.append_event(self.paths, self.n, {"type": "result_applied", "job": self.key, "pass": self.p.pass_id,
                                               "directive": did, "outcome": record.get("outcome"),
                                               "event": record.get("event")})
        event = record.get("event")
        if event in RESULT_EVENTS:
            self.unvouched = True
            args = {"directive": did, "outcome": record.get("outcome")}
            if event == "worker_parked":
                args["qid"] = record.get("parked_qid")
            self.result_lines(did, record)
            if self.decide(event, "launcher", None, args=args, facts={}, result=record) in ("failed", "blocked"):
                caller = {"pid": line["caller_pid"], "start": line["caller_start"], "ancestry": []}
                jobs.store_pending(self.paths, self.n, event, args, "launcher", caller, {})
        elif record.get("outcome") == "usage_limit":
            self.pause_usage()
        # The PASS result is applied: its verdict commit is no longer lost
        # (design-step D-28), so J/verdict/pending.json goes last.
        if verdict.get("overall") == "PASS" and verdict.get("commit"):
            try:
                os.unlink(os.path.join(self.jdir, "verdict", "pending.json"))
            except FileNotFoundError:
                pass
        return "drop"

    def pause_usage(self):
        # The global lock cannot be taken under a job lock: cmd_next writes
        # the pause after Phase B (3600 s, amendments A.8).
        self.p.pending_pause = _utc_at(time.time() + 3600)

    # liveness --------------------------------------------------------------
    def liveness(self):
        """Lease expiry of the current directive (T11 Liveness): a lease
        whose heartbeat is older than leaseSeconds is revoked, its launcher
        and claude's group killed, and its run charged, unless the launcher
        is alive and running, which first gets one heartbeat interval of
        grace (A+11). A claimed directive whose launcher never wrote a lease
        within leaseSeconds expires the same way, with nothing to kill."""
        did = self.job.get("directive")
        if not did or not self.current_open(did):
            if self.job.get("lease_grace"):
                self.write_grace(None)
            return
        directive = _read_json(_directive_path(self.paths, self.n, did)) or {}
        lease = _read_json(_lease_path(self.paths, self.n, did))
        lease_seconds = self.p.num("leaseSeconds", 180, 1)
        now = time.time()
        new = json.loads(json.dumps(jobs._jsonable(self.job)))
        if not isinstance(lease, dict):
            since = _epoch(directive.get("started_at")) or _epoch(directive.get("created_at"))
            if since is None or now - since < lease_seconds:
                return
            self.group_gone = True
            jobs.remove_worker_token(self.job)
        else:
            beat = _epoch(lease.get("heartbeat_at"))
            if beat is not None and now - beat < lease_seconds:
                if self.job.get("lease_grace"):
                    self.write_grace(None)
                return
            alive, running = launcher_running(lease.get("launcher_pid"), lease.get("launcher_start"))
            if alive and running:
                grace = _epoch(self.job.get("lease_grace"))
                if grace is None:
                    self.write_grace(_utc_at(now + self.p.num("heartbeatSeconds", 60, 1)))
                    return
                if now < grace:
                    return
            self.group_gone = self.revoke_and_kill(did, lease, new)
            self.charge_lost_run(did, lease, new)
        new["lease_grace"] = None
        self.job = new
        self._clone = None
        outcome = self.decide("lease_expired", "engine", None)
        if outcome != "applied":
            # The revocation, the kill and the charge stand either way.
            self.job["updated_at"] = ff.utc_now()
            jobs.write_job(self.paths, self.job)

    def current_open(self, did):
        """directive_open, except that a directive with no lease is not open
        once the engine has decided the stage's relaunch (job.relaunch, which
        any relaunch row sets; with no lease it is the expiry of a directive
        whose launcher never wrote one): the relaunch is the stage's next
        directive, and the expired one is not expired again by every later
        pass."""
        if not directive_open(self.paths, self.n, did):
            return False
        if self.job.get("relaunch") and not os.path.lexists(_lease_path(self.paths, self.n, did)):
            return False
        return True

    def unclaimed_ended(self, did):
        """Whether the current directive's launch ended without claiming it:
        started_at null, no lease, and its launch record shows the process
        gone. A launch refused before it read the directive writes no event;
        such a directive takes launch_due again (unclaimed_restart). False
        when the launch still runs, it claimed the directive, or no record
        tells (that directive is left to the lease expiry)."""
        directive = _read_json(_directive_path(self.paths, self.n, did))
        if not isinstance(directive, dict) or directive.get("started_at") is not None:
            return False
        if os.path.lexists(_lease_path(self.paths, self.n, did)):
            return False
        return launch_ended(_read_json(launch_record_path(self.paths, self.n, did)))

    def unclaimed_restart(self, did):
        """After launch_due chose a launching row for a directive whose launch
        ended unclaimed: remove its launch record (a second pass then sees
        none and starts nothing), record the launch's last output line as a
        launch_not_started event, and return the same id, which phase C
        starts again. No attempt is counted and the slot stays. None when the
        record cannot be removed."""
        try:
            os.unlink(launch_record_path(self.paths, self.n, did))
        except FileNotFoundError:
            pass
        except OSError:
            return None
        line = launch_log_line(self.paths, self.n, did)
        jobs.append_event(self.paths, self.n, {"type": "launch_not_started", "job": self.key, "pass": self.p.pass_id,
                                               "directive": did, "reason": "launch_ended_unclaimed", "detail": line})
        self.p.status("other", f"LAUNCH_RESTARTED directive={did} after: {line}")
        return did

    def write_grace(self, value):
        self.job = dict(self.job, lease_grace=value, updated_at=ff.utc_now())
        jobs.write_job(self.paths, self.job)

    # phase C ---------------------------------------------------------------
    def launch_due(self):
        """launch_due for this job, under the global and the job lock. Returns
        the directive id to start once the locks are released, or None."""
        did = self.job.get("directive")
        # A directive whose launch ended without claiming it takes the same
        # choice as a new launch (the tier, cost and protected guards and the
        # worker pre-check), and a launching row starts it again.
        reuse = None
        if did and self.current_open(did):
            if not self.unclaimed_ended(did):
                return None
            reuse = did
        if self.unapplied_results():
            return None
        state = self.job["state"]
        kind = self.p.table.states.get(state, {}).get("run_by")
        seam = ftable.current_seam()
        body = None
        if kind != "worker":
            body = (seam or {}).get("bodies", {}).get(f"{kind}:{state}")
        self.unvouched = True
        self.pending_facts = {}
        self.event_at = None
        ctx = self.ctx("engine", None)
        try:
            d = ftable.choose(self.p.table, self.job, "launch_due", ctx)
        except FactFailed:
            return None
        if not isinstance(d, ftable.Winner):
            self.record_decision(d, state)
            return None
        launching = any(ftable.EFFECTS.get(e) == ("handled", "launch") for e in d.effects)
        if not launching:
            self.apply(d, ctx)
            return None
        files = None
        if kind == "worker":
            # The pre-check first: a pause the user must act on (the budget,
            # the prompt, a sandbox refusal) shows before the wait for a PR,
            # which ends by itself.
            line = self.worker_precheck(state)
            if line:
                return None
            if state in LAUNCH_FILE_STAGES and not _pr_and_head(self.job):
                # Before any PR read: the in/ files name the PR and its head.
                self.p.status("other", f"LAUNCH_WAIT job={self.key} reason=no_pr")
                return None
            if state in LAUNCH_FILE_STAGES:
                files = self.launch_files(state)
                if files is None:
                    return None
        elif body is None and not (kind == "judge" and state == "intake") \
                and not (kind == "directive" and state in ("prepare", "gate")):
            # The intake judge (B14 step 11), the prepare directive (1c B7)
            # and the gate directive (1e, E-09) are launched for real; other
            # judges and engine directives keep the seam body until their
            # phase.
            sys.stderr.write(f"SEAM_MISSING=bodies:{kind}:{state} state={state} event=launch_due\n")
            return None
        made = {}

        def launch(new):
            if reuse is not None:
                made["id"] = reuse
            else:
                made["id"] = self.create_directive(new, state, kind, body)
            if kind == "worker":
                self.write_launch_files(state, made["id"], files)

        if self.apply(d, ctx, launch=launch) != "applied":
            return None
        if reuse is not None:
            return self.unclaimed_restart(reuse) if body is None else None
        return made.get("id") if body is None else None

    def launch_wait(self, reason):
        """A review or rework launch that waits (#359 design-step F-07): one
        LAUNCH_WAIT line, no directive, no attempt counted, nothing written.
        Returns None, launch_files' answer for a launch that waits."""
        self.p.status("other", f"LAUNCH_WAIT job={self.key} reason={reason}")
        return None

    def launch_files(self, stage):
        """The texts a review or rework launch writes (#359 design-step F-05
        launch, F-06, F-07), every one computed before any is written, so a
        read that fails leaves none of them written: for review the route of
        the head L = job.head_sha (the gate record at L from the round
        folders, never job.gate; the user's routing; the round's latest
        review entry as previous); for both review-context.env and
        pr-feedback.md; for rework the ids of the top-level inline items
        listed. A dict of the texts, or None after a LAUNCH_WAIT line."""
        try:
            trust = self.p.trust()
        except fmarkers.TrustSkipped:
            return self.launch_wait("budget")
        except fmarkers.TrustUnavailable:
            return self.launch_wait("trust_list_unreadable")
        out = {"route": None, "ids": None}
        try:
            if stage == "review":
                record = self.gate_record_at(self.job.get("head_sha"))
                k = self.fact_round()
                review, _ = fmarkers.latest_pair(
                    e for e in fmarkers.ledger_entries(self.paths, self.job) if e.get("round") == k)
                previous = review.get("route") if isinstance(review, dict) else None
                out["route"] = fcat.route_env_text(fcat.route(self.job, record, ftiers.review_routing(self.paths),
                                                              previous if isinstance(previous, dict) else None))
            out["context"] = fmarkers.review_context_text(self.paths, self.job)
            repo = self.p.repo()
            if not repo:
                return self.launch_wait("pr_feedback_unreadable")
            out["feedback"], ids = fmarkers.pr_feedback_text(self.paths, self.job, ff.which_real("gh"), repo, trust)
        except fgithub.ReadFailed:
            return self.launch_wait("pr_feedback_unreadable")
        except fmarkers.LedgerUnreadable:
            return self.launch_wait("ledger_unreadable")
        except (Refused, ValueError) as e:
            return self.launch_wait((str(e).split() or ["launch_files_unreadable"])[0])
        if stage == "rework":
            out["ids"] = fmarkers.feedback_ids_text(ids)
        return out

    def write_launch_files(self, stage, did, files):
        """Write what launch_files computed (#359 design-step F-07), under the
        job lock, before rewrite_in copies J/in-copies to in/: for review
        J/round-<k>/route.env and its copy J/in-copies/review-route.env; for
        review and rework J/in-copies/review-context.env and pr-feedback.md;
        for rework J/round-<k>/feedback-<did>.json, which is not copied. Every
        launch other than review removes J/in-copies/review-route.env, so a
        rework after a review gets no route file in in/. Each file is
        written atomically, as write_stage_feedback writes its own."""
        import _flow_factory_launch as flaunch
        copies = os.path.join(self.jdir, "in-copies")
        rdir = os.path.join(self.jdir, f"round-{self.fact_round()}")
        if stage != "review":
            flaunch._unlink_quiet(os.path.join(copies, fcat.ROUTE_COPY))
        if not files:
            return
        if files["route"] is not None or files["ids"] is not None:
            flaunch._real_dir(rdir)
        flaunch._real_dir(copies)
        if files["route"] is not None:
            _atomic_write(os.path.join(rdir, fcat.ROUTE_FILE), files["route"])
            _atomic_write(os.path.join(copies, fcat.ROUTE_COPY), files["route"])
        _atomic_write(os.path.join(copies, "review-context.env"), files["context"])
        _atomic_write(os.path.join(copies, "pr-feedback.md"), files["feedback"])
        if files["ids"] is not None:
            _atomic_write(os.path.join(rdir, f"feedback-{did}.json"), files["ids"])

    def review_context(self, new):
        """Row 22's effect "write review-context.env and pr-feedback.md"
        (#359 design-step F-06): J/in-copies/review-context.env only, from
        review_context_text; pr-feedback.md is the launch's. A job with no
        PR or no head gets no file and a WARN line, and the effect does not
        fail, so the row still applies."""
        if not _pr_and_head(new):
            self.p.status("other", f"WARN review_context_skipped job={self.key} reason=no_pr")
            return
        import _flow_factory_launch as flaunch
        text = fmarkers.review_context_text(self.paths, new)
        copies = os.path.join(self.jdir, "in-copies")
        flaunch._real_dir(copies)
        _atomic_write(os.path.join(copies, "review-context.env"), text)

    def record_decision(self, d, state):
        """A launch_due that did not win a row: Blocked is recorded (one
        blocked_unbuilt event, the job's only launch_due of the pass) and
        printed; a refusal is recorded and printed; NoMove is nothing."""
        if isinstance(d, ftable.Blocked):
            jobs.append_event(self.paths, self.n, {"type": "blocked_unbuilt", "job": self.key, "pass": self.p.pass_id,
                                                   "state": state, "event": "launch_due", "fact": d.fact,
                                                   "phase": d.phase})
            self.p.status("blocked", f"BLOCKED_UNBUILT job={self.key} state={state} event=launch_due fact={d.fact} "
                                     f"phase={d.phase}")
        elif isinstance(d, ftable.Refusal):
            self.refuse(d.line)

    def unapplied_results(self):
        """Whether a stage or judge result of the job waits in pending/. A
        J/pending that is a link, or a real one that cannot be listed, is
        never listed here: the job's results are not known, so the stage is
        not launched again. These two branches are a backstop that no test
        reaches: phase B refuses such a job first (factory_dir_refused or
        pending_unlisted) and phase C skips every job phase B refused, so
        within one pass they matter only if J/pending is replaced between
        phase B and phase C."""
        pdir = os.path.join(self.jdir, "pending")
        if _linked_dir(pdir):
            return True
        if not os.path.lexists(pdir):
            return False
        try:
            names = os.listdir(pdir)
        except OSError:
            return True
        for x in names:
            if not jobs.PENDING_NAME.match(x):
                continue
            event = x.split("-", 1)[1][:-len(".json")]
            if event in RESULT_EVENTS or event.startswith("judge_"):
                return True
        return False

    def worker_precheck(self, stage):
        """A status line when a worker launch would only be refused: the stage
        budget is unset (missing or not positive) or has no room for another
        run, the prompt template is missing or holds {pr} while the job has no
        PR number (design-step D-23), a record-level sandbox refusal
        holds (jobs.worker_launch_refusal: P16, the settings fingerprint,
        allowedHosts, mcpConfig), or the job's current directive was refused
        for a job-level reason less than syncIntervalSeconds ago (plan B8 step
        3a). None when the launch may go ahead."""
        budget = self.p.setting(f"flow.factory.worker.stages.{stage}.maxBudgetUsd")
        line = jobs.worker_budget_paused(self.key, stage, budget, self.job, jobs.hold_reserve(self.p.record()))
        if line:
            self.p.status("budget", line)
            return line
        mode = self.start_mode(stage)
        template = "resume" if mode == "resume" else stage
        if not os.path.isfile(os.path.join(ff.PLUGIN_ROOT, "templates", "factory", f"{template}.prompt.md")):
            line = (f"PAUSED prompt_missing job={self.key} stage={stage} next: add templates/factory/"
                    f"{template}.prompt.md to the plugin")
            self.p.status("other", line)
            return line
        # The launch would refuse a template whose {pr} it cannot fill
        # (design-step D-23); the job waits for its PR number instead.
        import _flow_factory_launch as flaunch
        unfilled = flaunch.prompt_unfilled(ff.PLUGIN_ROOT, {"start_mode": mode, "stage": stage}, self.job)
        if unfilled:
            line = f"PAUSED prompt_unfilled job={self.key} stage={stage} next: the job has no PR number yet"
            self.p.status("other", line)
            return line
        refusal = jobs.worker_launch_refusal(self.p.record())
        if refusal:
            reason, words, nxt = refusal
            line = f"PAUSED {reason} job={self.key} stage={stage}{' ' + words if words else ''} next: {nxt}"
            self.p.status("other", line)
            return line
        did = self.job.get("directive")
        directive = _read_json(_directive_path(self.paths, self.n, did)) if did else None
        reason = directive.get("not_started_reason") if isinstance(directive, dict) else None
        if reason in BOUNDED_REFUSALS:
            last = last_refusal(self.paths, self.n, did)
            at = _epoch(last[0]) if last else None
            if at is not None and time.time() - at < self.p.num("syncIntervalSeconds", 60):
                first = (last[1] or reason).splitlines()
                line = f"PAUSED {reason} job={self.key} stage={stage} next: {' '.join(first)}"
                self.p.status("other", line)
                return line
        return None

    def start_mode(self, stage, job=None):
        job = job or self.job
        cause = (job.get("relaunch") or {}).get("cause_row") or "first"
        kind = self.p.table.states.get(stage, {}).get("run_by")
        if cause in RESUME_ROWS and kind == "worker" and (job.get("sessions") or {}).get(stage):
            try:
                if staleness.resume_allowed(self.p.record()):
                    return "resume"
            except Refused:
                return "fresh"
        return "fresh"

    def create_directive(self, new, stage, kind, body):
        """Write the stage's next directive and make it the job's current one
        (on new, which the caller writes). With a seam body (the test entry
        point only), the body's result and event are written at once and no
        process starts."""
        mode = self.start_mode(stage, new)
        relaunch = new.get("relaunch") or {}
        cause = relaunch.get("cause_row") or "first"
        k = int((new.get("stage_launches") or {}).get(stage, 0)) + 1
        ddir = os.path.join(self.jdir, "directives")
        jobs._ensure(self.paths, ddir)
        while os.path.lexists(os.path.join(ddir, f"{self.key}-{stage}-{k}.json")):
            k += 1
        did = f"{self.key}-{stage}-{k}"
        worker = kind == "worker"
        snapshot_ref = None
        if worker and mode == "fresh" and cause in SNAPSHOT_ROWS and new.get("snapshots"):
            snapshot_ref = new["snapshots"][-1]["ref"]
        tools = self.p.setting(f"flow.factory.worker.stages.{stage}.allowedTools") if worker else None
        timeout = self.p.setting(f"flow.factory.worker.stages.{stage}.timeoutSeconds") if worker else None
        directive = {
            "id": did, "job": self.key, "issue": self.n, "kind": kind, "stage": stage,
            "start_mode": mode if worker else "fresh", "cause_row": cause, "created_in_pass": self.p.pass_id,
            "created_at": ff.utc_now(),
            "session_id": ((new.get("sessions") or {}).get(stage) if mode == "resume" else str(uuid.uuid4()))
            if worker else None,
            "prompt_template": (f"templates/factory/{'resume' if mode == 'resume' else stage}.prompt.md"
                                if worker else None),
            "model": None,
            "timeout_seconds": int(_number(timeout, DEFAULT_TIMEOUT_SECONDS, 1)) if worker
            else (int(BOOTSTRAP_TIMEOUT_SECONDS) if kind == "directive" and stage == "prepare"
                  else (self.gate_run_seconds() if kind == "directive" and stage == "gate" else None)),
            "allowed_tools": ([t for t in tools if isinstance(t, str)] if isinstance(tools, list) else [])
            if worker else None,
            "max_budget_usd": None, "snapshot_ref": snapshot_ref, "started_at": None, "not_started_reason": None}
        if body is not None:
            directive["started_at"] = ff.utc_now()
        _write_json(os.path.join(ddir, did + ".json"), directive, None)
        new.setdefault("stage_launches", {})[stage] = k
        new["directive"] = did
        new["relaunch"] = None
        new["lease_grace"] = None
        if new.get("holds_slot") is not True or jobs.slot_index(new) is None:
            # The lowest index no other holder has, from the rescan under the
            # global lock (decisions "A slot number is the lowest free
            # number"); a holder recorded with no index takes one here too.
            new["holds_slot"] = True
            new["slot"] = jobs.free_slot(self.holders if self.holders is not None else [], self.n)
            jobs.append_event(self.paths, self.n, {"type": "slot", "job": self.key, "pass": self.p.pass_id,
                                                   "taken": True, "index": new["slot"]})
        if body is not None:
            self.inline_body(did, body)
        return did

    def gate_run_seconds(self):
        """The gate directive's run limit (E-09): n x gate.timeoutSeconds +
        GATE_RUN_MARGIN_SECONDS for the n commands of the gate settings at
        this pass's B when gate.timeoutSeconds is set, with no cap; otherwise
        GATE_RUN_SECONDS. Settings that cannot be read here (no B, an
        unreadable file) get GATE_RUN_SECONDS: the gate itself reads them
        again at B and records what it finds."""
        try:
            gs = ftiers.gate_settings(self.paths, self.base_sha())
        except (Refused, fgit.GitFailed, OSError, ValueError):
            return int(GATE_RUN_SECONDS)
        per, commands = gs.get("timeout_seconds"), gs.get("commands") or []
        if gs.get("problem") is not None and gs["problem"] != "absent" or not isinstance(per, int) \
                or isinstance(per, bool) or not commands:
            return int(GATE_RUN_SECONDS)
        return len(commands) * per + GATE_RUN_MARGIN_SECONDS

    def inline_body(self, did, body):
        """Under the test entry point's seam only: the outcome of a judge or
        engine directive whose body a later phase builds (plan 2.11 kind 4)."""
        outcome, result_event, pending_event = BODY_OUTCOMES.get(body, (None, None, None))
        if outcome is None:
            raise Refused(f"seam_body_unknown {body}")
        rdir = os.path.join(self.jdir, "results")
        jobs._ensure(self.paths, rdir)
        _write_json(os.path.join(rdir, did + ".json"), {
            "directive": did, "outcome": outcome, "written_at": ff.utc_now(), "event": result_event,
            "session_id": None, "num_turns": None, "api_error_status": None, "is_error": None,
            "permission_denials": None, "terminal_reason": None, "charged_usd": None, "charge_basis": None,
            "total_cost_usd": None, "since_last_usd": None}, "result")
        jobs.store_pending(self.paths, self.n, pending_event, {"directive": did, "outcome": outcome}, "launcher",
                           self.p.me, {})


# ---------------------------------------------------------------- entry

def _usage(message):
    sys.stderr.write(f"{PROG}: {message}\n")
    return 2


def print_result(result):
    """next's stdout: each status line as {"status": ...} JSON, then the
    person item lines, then the final word."""
    word, lines, items = result
    for line in lines:
        print(json.dumps({"status": line}, separators=(",", ":")))
    for line in items:
        print(line)
    print(word)
    sys.stdout.flush()


def next_pass(executor, started=None):
    """One pass of next for the executor, printing nothing; returns the
    Pass, whose result() gives the final word, the status lines and the
    person items, and whose refused says whether the table refused a move
    (plan 1c B15 step 1; B17's run calls it in process)."""
    started = time.time() if started is None else started
    paths = jobs.resolve()
    if executor == "interactive":
        # The session's presence (design interactive_executor L20): one
        # heartbeat per pass, never from a worker's claude (plan B11 step 3).
        fexec.write_heartbeat(paths)
    p = Pass(paths, executor, started)
    # The read-only git commands that compute this pass's facts end by the
    # pass's deadline; commands that change a clone are not cut off.
    fgit.set_deadline(p.deadline)
    p.phase_a()
    # The platform check runs once per pass; an unreadable record refuses
    # here, before any job is touched.
    p.platform()
    p.sync()
    p.order()
    p.environment()
    p.phase_b()
    p.drain()
    if p.pending_pause:
        with jobs.global_lock(paths, timeout=p.lock_wait()):
            state = jobs.read_state(paths)
            old = state.get("paused_until")
            if not (isinstance(old, str) and old > p.pending_pause):
                state["paused_until"] = p.pending_pause
            jobs.write_state(paths, state)
        p.paused_until = p.pending_pause
    p.phase_c()
    p.record_trust()
    return p


def cmd_next(argv):
    # Inside a sandboxed Bash, before any GitHub call or launch (decisions
    # O5; plan 1c B18 step 1): the launcher it would start could stay in the
    # session's sandbox.
    line = fcaller.sandboxed_refusal()
    if line:
        raise Refused(line)
    executor = None
    args = list(argv)
    while args:
        a = args.pop(0)
        if a == "--executor":
            if not args:
                return _usage("--executor needs interactive or headless")
            executor = args.pop(0)
        elif a.startswith("--executor="):
            executor = a.split("=", 1)[1]
        elif a == "--scheduled":
            # Claims the launch context FLOW_FACTORY_LAUNCH_CONTEXT names; main
            # checked the claim before the enabled gate (plan 1c B17 step 3a).
            pass
        else:
            return _usage(f"unknown argument {a}")
    if executor is None:
        return _usage("--executor interactive|headless is required")
    if executor not in ("interactive", "headless"):
        return _usage(f"--executor must be interactive or headless, not {executor}")
    return next_pass(executor).output()
