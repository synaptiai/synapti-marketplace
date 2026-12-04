"""[flow] The headless runner (plan 1c B17; design runner L1-L11, L26-L34).

  flow-factory.sh run --once|--until-idle|--watch [--detach] [--no-merge] [--scheduled]
  flow-factory.sh runner start
  flow-factory.sh runner print-launchd|print-cron

`run` checks, in this order: its arguments (exactly one of --once,
--until-idle and --watch, else a usage line and exit 2; without --no-merge
it is refused naming phase 2, exit 5, since phase 1 has no merge path), the
launch context, F/runner.lock, the enabled gate, and then runs the passes.

The launch context is accepted for exactly three callers; every other one is
refused with `FACTORY_REFUSED=launch_context check=<name> next: ...`, exit 5,
before any pass:
  (1) a person's terminal: this process has a controlling terminal and no
      claude ancestor (fcaller.in_session false);
  (2) the scheduled runner: --scheduled with FLOW_FACTORY_LAUNCH_CONTEXT set
      to launchd or cron, no terminal and no claude ancestor, and the P13
      record current for this context or re-checked go (B17 step 3);
  (3) `runner start` (only that form) from a caller with a claude ancestor,
      whose own session mode record (fexec.own_session with command
      `runner start`) says default mode: tier-gate asked the person about
      that call (decisions "`runner start` from a Claude session").

runner.lock is taken with timeout 0: a second runner prints one line and
exits 0, running no pass. The lock's descriptor is close-on-exec (os.open's
default), so the workers a pass launches do not hold it, and a runner killed
with SIGKILL leaves the lock free. Once the lock is held the runner writes
F/runner.pid, {"pid", "start"} with start in the `ps -o lstart=` form, and
removes it when it exits normally (SIGTERM included).

The loop calls next's pass in process (next_pass("headless"), so the test
entry point's seam reaches it) and sleeps PASS_SLEEP_SECONDS between passes.
--once runs one pass and exits with next's status (3 when the table refused
a move); --until-idle exits 0 once a pass ends idle or done having made no
transition and created no job; --watch runs until a signal stops it. Each
status line is printed and appended to F/runner.log as `<UTC time> <line>`,
the probe group's lines only on the runner's first pass and on a pass whose
sync was due (once per sync). --detach makes the checks above, then
double-forks: the runner continues in the grandchild, with no terminal, its
output only in runner.log, and the caller prints one line and exits 0.
`runner start` is `run --watch --detach --no-merge`.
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

import argparse
import json
import signal
import time

import _flow_factory as ff
import _flow_factory_caller as fcaller
import _flow_factory_jobs as jobs
from _flow_factory import Refused
from _journal_atomic import JournalAtomicError, _atomic_write, acquire_lock

PROG = "flow-factory.sh run"
# The sleep between passes (design runner L5). The test entry point's fixture
# key timeouts.pass_seconds sets it in its own process; the shipped engine
# reads no setting or variable for it.
PASS_SLEEP_SECONDS = 15
MODES = ("--once", "--until-idle", "--watch")
CONTEXTS = ("launchd", "cron")
MERGE_REFUSED = "FACTORY_REFUSED=merge_not_built next: run it with --no-merge (merging is phase 2)"
ALREADY_RUNNING = "RUNNER_ALREADY_RUNNING next: flow-factory.sh status"
TERMINAL_NEXT = ("next: run it from a terminal, or load the runner's plist (flow-factory.sh runner print-launchd) "
                 "and start the agent")


def _usage(message, prog=PROG):
    sys.stderr.write(f"{prog}: {message}\n")
    return 2


def _context_refused(check, nxt=TERMINAL_NEXT):
    return f"FACTORY_REFUSED=launch_context check={check} {nxt}"


def parse_run(argv):
    """{mode, detach, no_merge, scheduled} from run's arguments, or a usage
    message (str)."""
    opts = {"mode": None, "detach": False, "no_merge": False, "scheduled": False}
    modes = []
    for a in argv:
        if a in MODES:
            modes.append(a[2:])
        elif a == "--detach":
            opts["detach"] = True
        elif a == "--no-merge":
            opts["no_merge"] = True
        elif a == "--scheduled":
            opts["scheduled"] = True
        else:
            return f"unknown argument {a}"
    if len(modes) != 1:
        return "exactly one of --once, --until-idle and --watch is required"
    opts["mode"] = modes[0]
    return opts


# ------------------------------------------------------------ launch context

def launch_context_check(opts, paths, via_runner_start=False):
    """None when the caller is one of the three run accepts, else the
    refusal line (module doc)."""
    try:
        session = fcaller.in_session()
    except fcaller.AncestryUnreadable:
        return _context_refused("ancestry_unreadable")
    if session:
        if not via_runner_start:
            return _context_refused("claude_session", "next: start the runner with flow-factory.sh runner start "
                                                      "(asked in default mode), or run it in a terminal outside "
                                                      "Claude Code")
        import _flow_factory_executor as fexec
        own = fexec.own_session(paths, command="runner start")
        if not isinstance(own, dict) or own.get("permission_mode") != "default":
            return _context_refused("session_mode", "next: approve flow-factory.sh runner start in default mode, "
                                                    "or run it in a terminal outside Claude Code")
        return None
    if opts["scheduled"]:
        return scheduled_check(paths)
    if ff.has_terminal():
        return None
    return _context_refused("no_terminal")


def scheduled_check(paths):
    """Case (2) of the launch-context check (B17 step 3): the context the
    variable names, no terminal (the caller has no claude ancestor
    already), and P13 go and current for this context, or re-run now and
    go. A P13 recorded deferred, as it was before plan 1c B20 built its last
    parts, is not current and is re-run. The re-run is P13's own
    function (p13_in_context), with no --sandbox, the default GitHub API,
    no --model and the record's cap; its paid part follows the approval rule
    (decisions O6, O11). A P13 that is not go stops the runner with one
    RUNNER_STOPPED line, also in runner.log."""
    context = os.environ.get("FLOW_FACTORY_LAUNCH_CONTEXT", "")
    if context not in CONTEXTS:
        return _context_refused("context_unset", "next: " + ff.CONTEXT_UNSET_NEXT)
    if ff.has_terminal():
        return _context_refused("has_terminal", "next: --scheduled is for the runner launchd or cron starts, which "
                                                "has no terminal; run it without --scheduled")
    args = argparse.Namespace(sandbox=None, github_api=ff.DEFAULT_GITHUB_API, model=None, cap_usd=None,
                              plant_python_version="0.0.0-flow-factory-planted", plant_pyenv_version="system",
                              launch_context=True)
    # A TERM while P13 runs (launchd's unload) releases the factory lock and
    # stops and charges a claude -p run already started, as for a probe.
    ff.stop_on_signals()
    entries, current, _record = ff.p13_in_context(args, context)
    if "P13" in current:
        return None
    entry = entries.get("P13") or {}
    if entry.get("result") == "go":
        return None
    parts = entry.get("parts") if isinstance(entry.get("parts"), dict) else {}
    claude_p = parts.get("claude_p") or {}
    if claude_p.get("result") == "not_run" and claude_p.get("reason") == "approval":
        line = ("RUNNER_STOPPED probes_failed=launch_context check=claude_p next: approve the new launch context "
                f"from a terminal ({ff.APPROVE_STEP}) and restart the agent")
    else:
        name = next((k for k, v in sorted(parts.items()) if isinstance(v, dict)
                     and v.get("result") != "go"), "P13")
        line = (f"RUNNER_STOPPED probes_failed=launch_context check={name} next: fix the plist "
                "(flow-factory.sh runner print-launchd) and restart the agent")
    try:
        with open(os.path.join(paths.fdir, "runner.log"), "a", encoding="utf-8") as f:
            f.write(f"{ff.utc_now()} {line}\n")
    except OSError:
        pass
    return line


# ------------------------------------------------------------------- runner

class Runner:
    def __init__(self, paths, opts, detached):
        self.paths = paths
        self.opts = opts
        self.detached = detached
        self.log_path = os.path.join(paths.fdir, "runner.log")
        self.pid_path = os.path.join(paths.fdir, "runner.pid")
        self.passes = 0

    def emit(self, line):
        """Print the line (unless detached, where stdout is /dev/null) and
        append it to runner.log with the time."""
        if not self.detached:
            print(line)
            sys.stdout.flush()
        try:
            with open(self.log_path, "a", encoding="utf-8") as f:
                f.write(f"{ff.utc_now()} {line}\n")
        except OSError:
            pass

    def write_pid(self):
        start = fcaller.lstart(os.getpid())
        try:
            _atomic_write(self.pid_path, json.dumps({"pid": os.getpid(), "start": start}, sort_keys=True) + "\n")
        except JournalAtomicError:
            pass

    def remove_pid(self):
        try:
            with open(self.pid_path, encoding="utf-8") as f:
                mine = json.load(f).get("pid") == os.getpid()
        except (OSError, ValueError, AttributeError):
            mine = False
        if mine:
            try:
                os.unlink(self.pid_path)
            except OSError:
                pass

    def fingerprint(self):
        """The jobs and how far each has gone: a pass that changes it made a
        transition or created a job."""
        out = []
        for n, job in jobs.jobs(self.paths):
            events = os.path.join(jobs.job_dir(self.paths, n), "events.jsonl")
            try:
                size = os.path.getsize(events)
            except OSError:
                size = -1
            if isinstance(job, dict):
                out.append((n, job.get("state"), job.get("directive"), size))
            else:
                out.append((n, "unreadable", None, size))
        return out

    def one_pass(self):
        """Run one pass; (exit status, final word, whether it changed the
        jobs, whether the runner must stop). The factory path check and the
        enabled gate stop every runner; a pass refused for another reason
        (a lock another process held past its wait, a record being
        rewritten) stops only --once, and a --watch or --until-idle runner
        tries again after its sleep."""
        import _flow_factory_next as fnext
        line = jobs.factory_path_check(self.paths)
        if line:
            self.emit(line)
            return 5, None, False, True
        if jobs.setting("flow.factory.enabled") is not True:
            self.emit("FACTORY_REFUSED=disabled next: set flow.factory.enabled")
            return 5, None, False, True
        before = self.fingerprint()
        try:
            p = fnext.next_pass("headless")
        except Refused as r:
            self.emit(f"FACTORY_REFUSED={r}")
            return 5, None, False, False
        word, lines, _items = p.result()
        first = self.passes == 0
        self.passes += 1
        probe = set(p.lines.get("probe") or [])
        for ln in lines:
            if ln in probe and not (first or p.sync_due):
                continue
            self.emit(ln)
        self.emit(f"PASS {p.pass_id} {word}")
        return (3 if p.refused else 0), word, self.fingerprint() != before, False

    def loop(self):
        mode = self.opts["mode"]
        while True:
            rc, word, changed, stop = self.one_pass()
            if mode == "once" or stop:
                return rc
            if mode == "until-idle" and word in ("idle", "done") and not changed:
                return 0
            time.sleep(PASS_SLEEP_SECONDS)


def _on_term(signum, frame):
    raise SystemExit(128 + signum)


def _detach(log_path):
    """Double fork with os.setsid; returns True in the grandchild (stdin and
    stdout /dev/null, stderr runner.log) and False in the caller once the
    intermediate child has ended."""
    sys.stdout.flush()
    sys.stderr.flush()
    pid = os.fork()
    if pid == 0:
        status = 0
        try:
            os.setsid()
            if os.fork() == 0:
                null = os.open(os.devnull, os.O_RDWR)
                log = os.open(log_path, os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o600)
                os.dup2(null, 0)
                os.dup2(null, 1)
                os.dup2(log, 2)
                for fd in (null, log):
                    if fd > 2:
                        os.close(fd)
                return True
        except BaseException:  # noqa: BLE001 - a forked child must never return into main()
            status = 1
        os._exit(status)
    os.waitpid(pid, 0)
    return False


def run(opts, via_runner_start=False):
    if not opts["no_merge"]:
        print(MERGE_REFUSED)
        return 5
    paths = jobs.resolve()
    refused = launch_context_check(opts, paths, via_runner_start)
    if refused:
        print(refused)
        return 5
    detached = False
    if opts["detach"]:
        if _lock_held(paths):
            print(ALREADY_RUNNING)
            return 0
        log_path = os.path.join(paths.fdir, "runner.log")
        if not _detach(log_path):
            print(f"RUNNER_DETACHED log={log_path}")
            return 0
        detached = True
    if detached:
        try:
            return _hold_and_loop(paths, opts, detached)
        except SystemExit as e:
            # SIGTERM (_on_term) is how a --watch runner is stopped: exit
            # with its status, with no traceback in runner.log.
            sys.stderr.flush()
            os._exit(e.code if isinstance(e.code, int) else 1)
        except BaseException:  # noqa: BLE001 - the grandchild never returns into main()
            import traceback
            traceback.print_exc()
            sys.stderr.flush()
            os._exit(1)
        finally:
            sys.stderr.flush()
    return _hold_and_loop(paths, opts, detached)


def _lock_held(paths):
    """True when another process holds runner.lock now. Tried before
    --detach forks, so the caller is told; the runner takes the lock again
    after the fork, and one that loses it in between writes the same line
    to runner.log."""
    try:
        fd = acquire_lock(os.path.join(paths.fdir, "runner.lock"), timeout=0)
    except JournalAtomicError as e:
        if "timed out" in str(e):
            return True
        raise Refused(f"runner_lock_unopenable {e.summary}")
    os.close(fd)
    return False


def _hold_and_loop(paths, opts, detached):
    runner = Runner(paths, opts, detached)
    try:
        fd = acquire_lock(os.path.join(paths.fdir, "runner.lock"), timeout=0)
    except JournalAtomicError as e:
        if "timed out" in str(e):
            runner.emit(ALREADY_RUNNING)
            return _exit(0, detached)
        raise Refused(f"runner_lock_unopenable {e.summary}")
    old = signal.signal(signal.SIGTERM, _on_term)
    try:
        runner.write_pid()
        runner.emit(f"RUNNER_STARTED mode={opts['mode']}{' scheduled' if opts['scheduled'] else ''}")
        rc = runner.loop()
    finally:
        signal.signal(signal.SIGTERM, old)
        runner.remove_pid()
        os.close(fd)
    return _exit(rc, detached)


def _exit(rc, detached):
    if detached:
        sys.stderr.flush()
        os._exit(rc)
    return rc


def cmd_run(argv):
    opts = parse_run(argv)
    if isinstance(opts, str):
        return _usage(opts)
    return run(opts)


def cmd_runner(argv):
    prog = "flow-factory.sh runner"
    if argv == ["start"]:
        return run({"mode": "watch", "detach": True, "no_merge": True, "scheduled": False}, via_runner_start=True)
    if argv in (["print-launchd"], ["print-cron"]):
        # A template, printed without P13 (one plist serves both, so P13
        # cannot pass in a context before the template exists) and without
        # reading flow.factory.enabled: it starts nothing.
        paths = jobs.resolve(create=False)
        plist, cron = ff.launch_context_texts(paths.main, paths.fdir)
        print(plist.rstrip("\n") if argv[0] == "print-launchd" else cron)
        return 0
    return _usage("start, print-launchd or print-cron is required", prog)
