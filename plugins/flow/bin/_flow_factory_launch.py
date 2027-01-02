"""[flow] The factory launcher: `launch` claims a worker directive and starts
a detached launcher, which runs one `claude -p` worker, keeps its lease,
stops it at the stage timeout, charges the run and stores its result.

Two entry points:

  cmd_launch(argv)   `flow-factory.sh launch <directive-id>`, reached through
                     _flow_factory.py main. Under the job lock it checks the
                     directive and the launch conditions, and for a fresh
                     launch snapshots and resets a dirty job clone; for every
                     launch it rewrites the io directory's in/ from the job
                     folder's own copies. It then claims the directive
                     (started_at, max_budget_usd, model), double-forks, and
                     prints LAUNCHED directive=<id>. The grandchild execs the
                     launcher marker:
                       <recorded interpreter> -E <plugin>/bin/_flow_factory_launch.py
                         --factory-dir <F> <directive-id>
  cmd_report(argv)   `flow-factory.sh report`: the engine form refuses every
                     caller with PERSON_ONLY_REFUSED=not_launcher, because the
                     launcher applies its own report in its own process.

The launcher (this file run as a script) writes the lease, starts claude in
a session of its own, renews heartbeat_at every heartbeatSeconds under the
job lock, and at the directive's timeout_seconds sends SIGTERM to claude's
process group, then SIGKILL 30 s later. It waits until the whole group is
gone, not only claude, then parses the stream's top-level events, charges
the run (charge_run), and, under the job lock, writes results/<id>.json, the
job's cost and session, a charge event and a pending stage_succeeded or
stage_failed event (channel launcher). A usage limit stores no event and
sets state.json paused_until. When the recorded interpreter is no longer an
executable file at that point, it runs `flow-factory.sh report <id>` as its
direct child with the result record on stdin instead, and the wrapper
answers in shell. The launcher never sets revoked_at: only the engine
revokes a lease.

An intake judge directive (plan 1b, B11) is launched the same way, with no
clone, io folder, template or stage budget: the launcher runs
bin/flow-judge.sh --judge intake with the model (judges.intakeModel, else the
probe record's) and timeout fixed at claim time, in an environment that
judge_env builds anew, gives it intake_stdin(issue.md, fact sheet), and
maps its reply with _flow_factory_intake.map_result into a judge_* or
stage_failed pending event, charging the reply's total_cost_usd.

A prepare directive (plan 1c B7) is launched the same way, with no claude
lookup, template or stage budget: the claim writes only started_at, and the
launcher runs _flow_factory_prepare.run_prepare in its own process while a
thread renews the lease's heartbeat, then writes the result (prepared, or
terminal_reason and detail) and a pending stage_succeeded or stage_failed,
charging nothing.

A gate directive (phase 1e, design-step E-09) is launched as prepare is: no
claude lookup, template or session, a claim that writes only started_at, and
a run in the launcher's own process (_flow_factory_gate.gate_run) while a
thread renews the heartbeat. Its timeout_seconds is the gate's run limit and
must be a positive integer, or the launch is refused directive_unknown; the
heartbeat stops at that deadline plus one heartbeatSeconds, so a launcher
stuck outside a command loses its lease. Its result carries the gate record
(gate) or the detail of why the gate could not run.

Before a worker claim (plan 1c B8): the base branch is fetched into the
main checkout before the job lock is taken; then, under it and for fresh and
resume launches alike, the launch is refused, with no attempt counted, while
P16 or its unavailable_refused part is not go or the settings fingerprint P16
recorded is not the builder's (sandbox_unchecked), an allowedHosts entry is
not a host name (sandbox_unchecked allowed_host), worker.mcpConfig is set
(worker_mcp_unchecked), the fetch failed (fetch_failed), the sandbox
runner's self-test fails (sandbox_unavailable), or, after the main
checkout's origin refs are fetched into the clone, the clone holds a
config-loading file (worker_config_loading, prelaunch_config_loading), or
the gate or bootstrap settings at the base cannot be read, so the worker's
protected-path deny rules cannot be built (gate_settings_unreadable). The
launcher writes J/sandbox-settings.json before every run and passes it with
--settings. A claude that exits before any event saying the sandbox could
not start, or a stream holding Claude Code's "Sandbox is required but failed
to initialize" text, ends not_started with sandbox_unavailable.

Refusals print one line and exit 5 (plan 1a, 2.6), or exit 4 for report.
Refusals from the probe gate, a missing prompt template, the stage budget
and a judge or directive kind also set the directive's not_started_reason
and append a launch_not_started event; no attempt is counted. Every other
refusal after the directive is read appends a launch_not_started event
naming its reason and leaves the directive open, so its lease expiry
counts the attempt as before.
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

if __name__ == "__main__":
    # The engine modules import this one by name (plan 2.7 identity rule).
    sys.modules["_flow_factory_launch"] = sys.modules["__main__"]

import hashlib
import json
import re
import secrets
import shutil
import signal
import socket
import stat
import subprocess
import tempfile
import threading
import time
import traceback
import unicodedata
from datetime import UTC, datetime, timedelta
from decimal import Decimal

_BIN_DIR = os.path.dirname(os.path.realpath(__file__))
if _BIN_DIR not in sys.path:
    sys.path.append(_BIN_DIR)

# Every module the launcher uses is imported here, before claude starts, so
# removing the interpreter during the run cannot break a later import.
import _flow_factory as ff
from _flow_factory import Refused
import _flow_factory_jobs as jobs
import _flow_factory_git as fgit
import _flow_factory_intake as intake
import _flow_factory_schema as schema
import _flow_factory_sandbox as fsandbox
import _flow_factory_prepare as fprepare
import _flow_factory_gate as fgate
import _flow_factory_tiers as ftiers
import _flow_factory_pr_text as fprtext
import _flow_attribution
import _flow_factory_questions as fquestions
import _flow_factory_spec as fspec
import _flow_factory_markers as fmarkers
import _flow_factory_text as ftext
# Imported here with the other modules (design-step D-28 (b)): it raises
# SystemExit, which no `except Exception` catches, when PyYAML is missing.
import _flow_evidence_bundle as evbundle
import yaml
# The one start-time form every reader and writer of a lease compares.
from _flow_factory_caller import lstart
import _flow_stream  # noqa: F401  (ff.result_event and ff.stream_events import it lazily)
from _journal_atomic import JournalAtomicError, _atomic_write, _read_with_no_follow

DIRECTIVE_ID = re.compile(r"^(issue-([1-9][0-9]*)-j[1-9][0-9]*)-(intake|prepare|spec|build|open_pr|gate|review"
                          r"|rework|sync|resolve|approve|merging)-[1-9][0-9]*$")
# The worker environment (plan 2.10; design execution_model L106-L112):
# phase 0's keep list (ported from flow-eval-run.sh), GH_HOST, GNUPGHOME and
# GPG_TTY, plus the worker.extraEnv names; never the names below, whatever
# the keep list or extraEnv says.
KEEP_ENV_NAMES = tuple(ff.KEEP_ENV_NAMES) + ("GH_HOST", "GNUPGHOME", "GPG_TTY")
KEEP_ENV_PATTERN = ff.KEEP_ENV_PATTERN
NEVER_PASSED = ("CLAUDECODE", "FLOW_TIER_DIR", "FLOW_TIER_CALL", "CLAUDE_HOOK_GOAL_JUDGE_MODE",
                "CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS", "GH_TOKEN", "GITHUB_TOKEN", "GH_ENTERPRISE_TOKEN",
                "GITHUB_ENTERPRISE_TOKEN", "SSH_AUTH_SOCK", "GIT_ASKPASS", "GIT_SSH", "GIT_SSH_COMMAND")
ENV_NAME = re.compile(r"^[A-Z_][A-Z0-9_]*\Z")
# --disallowedTools: the Bash prefixes of design execution_model L78, then
# one Edit(<path>) rule per protected pattern and per script the base's gate
# and bootstrap commands name (deny_rules, design-step E-17). No Write( rule:
# an Edit rule covers Write (decision B8).
DISALLOWED_BASH = ("git push", "gh api", "gh issue create", "gh issue comment", "gh issue edit", "gh issue close",
                   "gh pr create", "gh pr comment", "gh pr review", "gh pr edit", "gh pr ready", "gh pr close",
                   "gh pr merge", "gh pr checkout")
DISALLOWED_TOOLS = tuple(f"Bash({p}:*)" for p in DISALLOWED_BASH)
NO_MCP = '{"mcpServers":{}}'
KILL_AFTER_SECONDS = 30
# How long the launcher waits for the group after SIGKILL before it gives
# up on it and reports anyway.
GONE_AFTER_KILL_SECONDS = 30
HEARTBEAT_LOCK_SECONDS = 5
POLL_SECONDS = 0.2
USAGE_LIMIT_PAUSE_SECONDS = 3600
# The intake judge: the launcher's own limit is the judge's timeout plus
# this margin (plan B11 step 2), and a reply longer than the limit is
# malformed.
JUDGE_MARGIN_SECONDS = 60
JUDGE_REPLY_LIMIT = 4 * 1024 * 1024
# The verdict step (design-step D-28): the goal record's own time limit, the
# caps of the build's goal blob and of its two evidence files, and of the
# judge's reply kept for the next attempt.
GOAL_RECORD_SECONDS = 60
GOAL_CAP = 256 * 1024
BUNDLE_CAP = 262144
HOLDOUT_CAP = 65536
FEEDBACK_CAP = 65536
# One worker line or path in in/stage-feedback.md is cut at this many
# characters.
FEEDBACK_ITEM_CAP = 1000
RISK_CHECK_SECONDS = 300
VERDICT_OVERALL = re.compile(r"^### Overall: (PASS|FAIL|NEEDS-HUMAN-REVIEW)\s*$")
VERDICT_WORDS = ("PASS", "FAIL", "NEEDS-HUMAN-REVIEW")
# The {reason} of resume.prompt.md, by the row that relaunched the stage
# (the only rows that resume: 39, 39l, 44, 44r).
RESUME_REASONS = {
    "39": "the stage's last run failed",
    "39l": "the stage's last run stopped when its launcher stopped",
    "44": "a question the stage was blocked on was answered",
    "44r": "a person asked for the stage to be retried",
}
RESUME_REASON_OTHER = "the stage's earlier run stopped"


# ---------------------------------------------------------------- helpers

def _utc(dt=None):
    return (dt or datetime.now(UTC)).strftime("%Y-%m-%dT%H:%M:%SZ")


def ancestry_pids(pid):
    """[pid, its parent, ..., 1], read with /bin/ps one process at a time;
    the walk stops where ps prints nothing."""
    out, seen = [], set()
    while pid and pid not in seen:
        seen.add(pid)
        out.append(pid)
        if pid == 1:
            break
        try:
            text = subprocess.run(["/bin/ps", "-o", "ppid=", "-p", str(pid)], env={"LC_ALL": "C"},
                                  capture_output=True, text=True, check=False, timeout=10).stdout.strip()
        except (OSError, subprocess.SubprocessError):
            break
        if not text.isdigit():
            break
        pid = int(text)
    return out


def _num(value):
    """A Decimal (or None) as the JSON number it is written as."""
    return None if value is None else ff.as_number(jobs.usd(value))


def _read_json_or_raise(path):
    """The JSON value of a regular file read without following a symlink, or
    None when there is no such file. Raises ValueError for a file that
    cannot be read or parsed."""
    if not os.path.lexists(path):
        return None
    try:
        return json.loads(_read_with_no_follow(path))
    except (JournalAtomicError, UnicodeDecodeError, ValueError) as e:
        raise ValueError(str(e))


def _write_checked(path, data, def_name):
    """Validate data against the directive schema (its $defs entry def_name,
    or the top level for None), then replace the file atomically."""
    errors = schema.validate(data, jobs.DIRECTIVE_SCHEMA, def_name)
    if errors:
        raise Refused(f"{def_name or 'directive'}_invalid {errors[0]}")
    try:
        _atomic_write(path, json.dumps(data, sort_keys=True, indent=2) + "\n")
    except JournalAtomicError as e:
        raise Refused(f"{def_name or 'directive'}_unwritable {e.summary}")


def _real_dir(path):
    """Make path a real directory, never through a symlink: a symlink or a
    file there is removed first. The parent must exist. Plain os calls, as
    the engine's git module does: ensure_repo_dir runs flow's git wrapper
    in a Claude Code session."""
    try:
        st = os.lstat(path)
    except FileNotFoundError:
        st = None
    if st is not None and not stat.S_ISDIR(st.st_mode):
        os.unlink(path)
        st = None
    if st is None:
        os.mkdir(path, 0o700)


_job_dir = jobs.job_dir
_directive_path = jobs.directive_path
_lease_path = jobs.lease_path
_results_dir = jobs.results_dir


def _record(paths):
    return ff.read_record(os.path.join(paths.fdir, "probes.json"))


def _model(directive, record):
    """directive.model, else worker.model, else the probe record's platform
    model (plan 2.10 Model)."""
    if directive.get("model"):
        return directive["model"]
    m = jobs.setting("flow.factory.worker.model")
    if isinstance(m, str) and m:
        return m
    keyed = ((record.get("groups") or {}).get("platform") or {}).get("keyed_on") or {}
    m = keyed.get("model")
    return m if isinstance(m, str) and m else None


_inside = jobs._inside


def job_env_text(job):
    """in/job.env: the four job values, one NAME=value line each."""
    vals = (("FLOW_FACTORY_JOB_KEY", job.get("key")), ("FLOW_FACTORY_ISSUE", job.get("issue")),
            ("FLOW_FACTORY_BRANCH", job.get("branch")), ("FLOW_FACTORY_GOAL_ID", job.get("goal_id")))
    return "".join(f"{k}={'' if v is None else v}\n" for k, v in vals)


def rewrite_in(paths, n, job, did=None):
    """Write J/in-copies/job.env from job.json, then make <io_dir>/in hold
    exactly the files of J/in-copies: every other entry is removed (a
    symlink is unlinked, never followed). Each job.env line must be
    NAME=value with a name of the list and no newline, CR or NUL in the
    value, else Refused(in_env_invalid <name>) and nothing is written
    (map-design 8.4)."""
    text = job_env_text(job)
    vals = dict(zip(JOB_ENV_NAMES, (job.get("key"), job.get("issue"), job.get("branch"), job.get("goal_id"))))
    for name, value in vals.items():
        if value is not None and any(c in str(value) for c in "\n\r\0"):
            raise Refused(f"in_env_invalid {name}" + (f" directive={did}" if did else ""))
    for line in text.splitlines():
        m = _JOB_ENV_LINE.match(line)
        if not m or m.group(1) not in JOB_ENV_NAMES:
            raise Refused("in_env_invalid " + (m.group(1) if m else "line") + (f" directive={did}" if did else ""))
    jdir = _job_dir(paths, n)
    copies = os.path.join(jdir, "in-copies")
    _real_dir(copies)
    _atomic_write(os.path.join(copies, "job.env"), text)
    names = sorted(x for x in os.listdir(copies) if os.path.isfile(os.path.join(copies, x))
                   and not os.path.islink(os.path.join(copies, x)))
    in_dir = os.path.join(job["io_dir"], "in")
    _real_dir(in_dir)
    for entry in os.listdir(in_dir):
        p = os.path.join(in_dir, entry)
        if entry in names and os.path.isfile(p) and not os.path.islink(p):
            continue
        if os.path.isdir(p) and not os.path.islink(p):
            shutil.rmtree(p)
        else:
            os.unlink(p)
    for name in names:
        with open(os.path.join(copies, name), encoding="utf-8") as f:
            _atomic_write(os.path.join(in_dir, name), f.read())


def worker_path(record_interpreter, path):
    """The recorded interpreter's directory, then the caller's PATH without
    any directory that has ../scripts/lib/tier-runtime.sh beside it (flow's
    shims; the which_real rule)."""
    keep = [os.path.dirname(record_interpreter)]
    for d in (path or "").split(os.pathsep):
        if not d:
            continue
        if os.path.isfile(os.path.join(d, "..", "scripts", "lib", "tier-runtime.sh")):
            continue
        keep.append(d)
    return os.pathsep.join(keep)


def worker_env(base, *, record_interpreter, install, job, directive, paths, extra_names, gh_repo):
    """The worker environment, built from nothing (plan 2.10)."""
    env = {k: base[k] for k in KEEP_ENV_NAMES if k in base}
    for k, v in base.items():
        if KEEP_ENV_PATTERN.match(k):
            env[k] = v
    for k in extra_names:
        if k in base:
            env[k] = base[k]
    for k in NEVER_PASSED:
        env.pop(k, None)
    io_dir = job["io_dir"]
    env.update({
        "PATH": worker_path(record_interpreter, base.get("PATH", "")),
        "CLAUDE_PLUGIN_ROOT": install,
        "FLOW_STATE_DIR": os.path.join(os.path.dirname(io_dir), "state"),
        "FLOW_FACTORY_JOB": job["key"],
        "FLOW_FACTORY_DIRECTIVE": directive["id"],
        "FLOW_FACTORY_IO": io_dir,
        "FLOW_FACTORY_MAIN": paths.main,
        "FLOW_FACTORY_JOB_KEY": job["key"],
        "FLOW_FACTORY_ISSUE": str(job["issue"]),
        "FLOW_FACTORY_BRANCH": job.get("branch") or "",
        "FLOW_FACTORY_GOAL_ID": job.get("goal_id") or "",
        "GH_PROMPT_DISABLED": "1",
        # The job's short temp folder (lead decisions after waves 5-7, B8),
        # after extraEnv, so neither it nor the person's value wins. Claude
        # Code resets TMPDIR for sandboxed commands and reads this name.
        "CLAUDE_CODE_TMPDIR": jobs.worker_tmp_path(io_dir),
        # Enough time for flow's SessionEnd hooks to finish (ff's comment).
        ff.SESSION_END_HOOKS_TIMEOUT[0]: ff.SESSION_END_HOOKS_TIMEOUT[1],
    })
    # The slot the launch took gives the ports at each launch (map-clones
    # R2), after extraEnv, so the engine's values win; a job with no slot
    # gets none of the names.
    for k in jobs.SLOT_NAMES:
        env.pop(k, None)
    env.update(jobs.slot_env(job, gh_repo, paths.main))
    if gh_repo:
        env["GH_REPO"] = gh_repo
    else:
        env.pop("GH_REPO", None)
    # The job's own gh config folder (decisions Q3; plan 1c B9), after
    # extraEnv, so the engine's values win: gh reads the read-only token from
    # its hosts.yml, and git reads gitconfig there as its global config. No
    # file is written here: write_gh_config does that for a launch.
    gh = jobs.gh_dir(io_dir)
    env.update({"GH_CONFIG_DIR": gh, "XDG_CONFIG_HOME": gh, "GIT_CONFIG_GLOBAL": os.path.join(gh, "gitconfig")})
    return env


GH_HOST_NAME = re.compile(r"^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?(:[0-9]{1,5})?\Z")


def _git_value(value):
    """A git config value written as a quoted string."""
    return '"' + value.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n").replace("\t", "\\t") + '"'


def write_gh_config(gh, token, person, host="github.com"):
    """Write the worker's gh and git config into the folder gh (made 0700 if
    missing; a link or a file there is replaced): hosts.yml holding token for
    host (github.com, or a valid GH_HOST), and gitconfig, which resets the
    credential helpers, adds gh's, and copies the person's identity and
    signing keys (person: jobs.person_git_config's answer). Both 0600,
    written anew on every launch (plan 1c B9 step 2)."""
    _real_dir(gh)
    os.chmod(gh, 0o700)
    host = host if isinstance(host, str) and GH_HOST_NAME.match(host) else "github.com"
    _atomic_write(os.path.join(gh, "hosts.yml"),
                  f"{host}:\n    oauth_token: {json.dumps(token)}\n    user: flow-factory-worker\n"
                  "    git_protocol: https\n")
    person = person if isinstance(person, dict) else {}
    lines = ["[credential]", '\thelper = ""', '\thelper = "!gh auth git-credential"']
    sections = (("user", ("name", "email", "signingKey")), ("commit", ("gpgSign",)), ("tag", ("gpgSign",)),
                ("gpg", ("format", "program")), ('gpg "ssh"', ("program", "allowedSignersFile")))
    for section, names in sections:
        prefix = section.replace(' "', ".").rstrip('"')
        found = [(n, person[f"{prefix}.{n}"]) for n in names if isinstance(person.get(f"{prefix}.{n}"), str)]
        if found:
            lines.append(f"[{section}]")
            lines += [f"\t{n} = {_git_value(v)}" for n, v in found]
    _atomic_write(os.path.join(gh, "gitconfig"), "\n".join(lines) + "\n")


def judge_env(base, *, record_interpreter):
    """The intake judge's environment, built from nothing as worker_env
    builds the worker's (plan B11 step 2): the keep list and patterns from the
    launcher's own environment (HOME among them), PATH through worker_path,
    no never-passed name (CLAUDE_HOOK_GOAL_JUDGE_MODE among them, which would
    make flow-judge.sh refuse) and none of the job variables: the judge is
    not a worker and has no tools."""
    env = {k: base[k] for k in KEEP_ENV_NAMES if k in base}
    for k, v in base.items():
        if KEEP_ENV_PATTERN.match(k):
            env[k] = v
    for k in NEVER_PASSED:
        env.pop(k, None)
    env["PATH"] = worker_path(record_interpreter, base.get("PATH", ""))
    return env


def worker_command(claude, *, install, job, directive, model, settings, deny=()):
    """The worker's claude -p argv (plan 2.10; no --max-turns, amendments
    A.6), with --settings naming the sandbox settings file (plan B8) and,
    after the Bash rules of --disallowedTools, the Edit rules deny names
    (deny_rules, design-step E-17). The prompt goes on stdin."""
    mcp = jobs.setting("flow.factory.worker.mcpConfig")
    cmd = [claude, "-p", "--plugin-dir", install, "--add-dir", job["io_dir"],
           "--setting-sources", "project,local", "--settings", settings, "--strict-mcp-config",
           "--mcp-config", mcp if isinstance(mcp, str) and mcp.strip() else NO_MCP,
           "--output-format", "stream-json", "--verbose", "--permission-mode", "acceptEdits",
           "--allowedTools", ",".join(directive.get("allowed_tools") or []),
           "--permission-prompts", "none",
           "--disallowedTools", *DISALLOWED_TOOLS, *deny,
           "--max-budget-usd", jobs.usd_arg(directive["max_budget_usd"]),
           "--model", model]
    if directive["start_mode"] == "resume":
        cmd += ["--resume", job["sessions"][directive["stage"]], "--fork-session"]
    else:
        cmd += ["--session-id", directive["session_id"]]
    return cmd


# ---------------------------------------------------------------- the sandbox

SIBLING_NAME = re.compile(r"^issue-[1-9][0-9]*$")
# The settings keys that make Claude Code run a command (settings-reference,
# 2026-11-25: the rows "with your own command" and "Run your own commands").
COMMAND_KEYS = ("hooks", "statusLine", "apiKeyHelper", "awsAuthRefresh", "awsCredentialExport", "gcpAuthRefresh",
                "otelHeadersHelper", "fileSuggestion")
SCOPE_FILES = (".claude/settings.json", ".claude/settings.local.json")
CONFIG_FILE_CAP = 1024 * 1024
# A claude that exits before any event with the word sandbox on stderr (the
# settings file's own name taken out first) could not start its sandbox
# (decisions "Free checks": no startup text is documented, so the word is
# matched). The second is the start of Claude Code's documented tool result
# for a sandbox that passed the startup check and then failed.
SANDBOX_START_FAILED = re.compile(r"\bsandbox\b", re.I)
SANDBOX_FAILED_TEXT = "Sandbox is required but failed to initialize"


def settings_path(paths, n):
    """J/sandbox-settings.json, written before every launch (spec Record shapes)."""
    return os.path.join(_job_dir(paths, n), "sandbox-settings.json")


def launch_settings(paths, job, record, tmp=None):
    """The worker sandbox settings for this job: allowWrite its io and state
    folders (and tmp, the worker's temp folder, with its real path when that
    differs: /tmp is a link on macOS), deny rules for the main checkout, the other jobs' folders in the
    worker area that exist now, the job's own gh folder, the sessions folder
    and the person's configuration folders (plan B8), and the worker
    attribution setting (design-step D-22). Raises Refused for an
    allowedHosts entry the builder refuses."""
    io_dir = job["io_dir"]
    job_root = os.path.dirname(io_dir)
    area = os.path.dirname(os.path.dirname(job_root))
    own = os.path.basename(job_root)
    siblings = []
    for sub in ("worktrees", "jobs"):
        folder = os.path.join(area, sub)
        try:
            names = sorted(os.listdir(folder))
        except OSError:
            continue
        siblings += [os.path.join(folder, x) for x in names if SIBLING_NAME.match(x) and x != own]
    sessions = record.get("sessions_root") if isinstance(record, dict) else None
    places = {"clone": job["worktree"], "main": paths.main, "gh": os.path.join(job_root, "gh"),
              "siblings": siblings,
              "sessions": os.path.join(sessions, "flow-factory", "sessions")
              if isinstance(sessions, str) and os.path.isabs(sessions) else None,
              "env": {k: os.environ[k] for k in ("CLAUDE_CONFIG_DIR", "GH_CONFIG_DIR", "XDG_CONFIG_HOME")
                      if os.environ.get(k)}}
    if tmp:
        real = os.path.realpath(tmp)
        places["tmp"] = [tmp] + ([real] if real != tmp else [])
    s = ff.worker_sandbox_settings(io_dir, os.path.join(job_root, "state"),
                                   jobs.setting("flow.factory.worker.allowedHosts"), places)
    # Set after the builder returns, not inside it (design-step D-22), so the
    # fingerprint P16 recorded still matches.
    s["attribution"] = dict(ff.WORKER_ATTRIBUTION)
    return s


def config_loading(rel):
    """Whether a path relative to the clone is in the config-loading set
    (design gate_and_commit_binding L18): a pattern of
    ff.CONFIG_LOADING_PATTERNS matches it with the engine's matcher
    (design-step E-05), which folds case and Unicode form, as APFS does."""
    rel = rel.replace(os.sep, "/")
    return any(fgate.path_matches(p, rel) for p in ff.CONFIG_LOADING_PATTERNS)


# The next step a gate_settings_unreadable refusal names.
GATE_SETTINGS_NEXT = ("fix flow.factory.gate, flow.factory.bootstrap or flow.factory.protectedPaths in "
                      ".claude/settings.flow.json on the base branch or in the user settings file")
# A character that cannot go into one argument of the variadic
# --disallowedTools: a comma, white space, a parenthesis, or a leading -
# (design-step E-03, E-17).
_RULE_UNSAFE = re.compile(r"[,\s()]|^-")


def deny_rules(paths, job, base_sha, stage):
    """The worker's protected-path Edit rules (design-step E-17), read at
    the base commit base_sha in the main checkout: one Edit(<pattern>) for
    each pattern of the plugin's default protected set (the goals pattern
    left out in build, which writes its own goal file), the base's and the
    user's protectedPaths, and each pattern of the protected and
    config-loading sets re-rooted under a folder that is a symlink at B
    (E-05); then one Edit(<path>) for each word of gate.commands and
    bootstrap.commands (split as E-05 splits them, so the value part of a
    --name=value word is a word too) that names a regular blob in the tree
    at B, matched with E-05's folded comparison and written as B's tree
    spells the path. A pattern or path holding a comma, white space, a
    parenthesis or a leading - gets no rule; the protected check still
    covers it. Raises CannotCheck (cause settings) when the gate or
    bootstrap settings at B cannot be read, so a worker never starts with a
    smaller deny set; cause git when B's tree cannot be read."""
    F = paths.fdir
    tree = fgate._tree(F, paths.main, base_sha)
    sets = fgate.protected_sets(F, job, paths, base_sha, base_sha, trees=(tree, tree))
    default = fgate.protected_default(F)
    goals = default[-1]
    patterns = [p for p in sets["patterns"]["protected"] if not (stage == "build" and p == goals)]
    patterns += [p for p in sets["patterns"]["config_loading"] if p not in ff.CONFIG_LOADING_PATTERNS]
    blobs = {}
    for raw, (mode, _) in tree.items():
        if mode in ("100644", "100755"):
            rel = os.fsdecode(raw)
            blobs.setdefault(fgate.fold(rel), []).append(rel)
    gs = ftiers.gate_settings(paths, base_sha)
    boot = ftiers.bootstrap_settings(paths, job.get("base"), at=base_sha)
    scripts = []
    for command in list(gs["commands"]) + list(boot["commands"]):
        for word in fgate._words(command):
            comps = fgate._word_parts(word)
            if comps is None:
                continue
            scripts += sorted(blobs.get(fgate.fold("/".join(comps)), []))
    rules = []
    for p in patterns + scripts:
        rule = f"Edit({p})"
        if not _RULE_UNSAFE.search(p) and rule not in rules:
            rules.append(rule)
    return rules


def _deny_at(paths, job, base_sha, stage):
    """deny_rules, with a settings file at B that cannot be read raised as
    CannotCheck cause settings whatever reader found it."""
    try:
        return deny_rules(paths, job, base_sha, stage)
    except ftiers.BootstrapUnreadable as e:
        raise ff.CannotCheck(f"bootstrap_settings unreadable {e}", "settings")


def _sha256_of(path):
    """The sha256 of a regular file of at most 1 MiB read as a worker file,
    or None (a link, a FIFO, another kind of file, too large, missing)."""
    try:
        return hashlib.sha256(jobs.read_worker_file(path, CONFIG_FILE_CAP)).hexdigest()
    except Refused:
        return None


def _bootstrap_list(paths, n):
    """{path: sha256} from J/bootstrap-config-loading.json ([{path, sha256}],
    decisions O8); {} when there is none or it cannot be read."""
    try:
        data = _read_json_or_raise(os.path.join(_job_dir(paths, n), "bootstrap-config-loading.json"))
    except (ValueError, OSError):
        return {}
    out = {}
    for e in data if isinstance(data, list) else []:
        if isinstance(e, dict) and isinstance(e.get("path"), str) and isinstance(e.get("sha256"), str):
            out[e["path"]] = e["sha256"]
    return out


def _outside_clone(spec, clone):
    """Whether an Edit or Write rule's path reaches outside the clone: an
    absolute (//) path not under it, a ~ path, or a path that leaves it
    through .. (rule forms: permissions.md#read-and-edit)."""
    if spec.startswith("//"):
        target = spec[1:]
    elif spec == "~" or spec.startswith("~/"):
        return True
    elif spec.startswith("/"):
        target = os.path.join(clone, spec[1:])
    else:
        target = os.path.join(clone, spec)
    target = os.path.normpath(target.replace("**", "x").replace("*", "x"))
    c = os.path.normpath(clone)
    return not (target == c or target.startswith(c + os.sep))


def _scope_problem(data, clone, hooks_sandboxed):
    """The first key of a parsed .claude settings file that widens the file
    tools' scope or runs a command, or None."""
    if not isinstance(data, dict):
        return "not_an_object"
    perms = data.get("permissions")
    if isinstance(perms, dict):
        if perms.get("additionalDirectories"):
            return "permissions.additionalDirectories"
        allow = perms.get("allow")
        if allow is not None and not isinstance(allow, list):
            return "permissions.allow"
        for rule in allow or []:
            m = re.match(r"^(Edit|Write)\((.*)\)$", rule) if isinstance(rule, str) else None
            if m and _outside_clone(m.group(2), clone):
                return "permissions.allow"
    if not hooks_sandboxed:
        for k in COMMAND_KEYS:
            if data.get(k) not in (None, {}, [], ""):
                return k
        # A plugin the clone's settings enable loads with its hooks in a
        # project,local worker, and a project env block (PATH, BASH_ENV)
        # reaches every hook's environment: the same rule as hooks (lead
        # decisions after waves 5-7). A plugin set to false enables nothing;
        # any other value, or a map that is not an object, is refused.
        plugins = data.get("enabledPlugins")
        if plugins not in (None, {}, [], "") and (
                not isinstance(plugins, dict) or any(v is not False for v in plugins.values())):
            return "enabledPlugins"
        if data.get("env") not in (None, {}, [], ""):
            return "env"
    return None


def prelaunch_config_loading(paths, n, job, record, base_sha=None):
    """The config-loading paths found in the clone, as (relative path, key or
    None), right before a launch (design gate_and_commit_binding L23-L24,
    design-step E-08), in four parts:
      - fgit.main_view: B (base_sha when given, else origin/<base> after a
        fetch into the main checkout) and H, the clone's HEAD copied into
        the main checkout as refs/flow-factory/issue-<n>/head;
      - the committed half: the protected check of the gate module with
        when=launch over the config-loading set only, read in the main
        checkout (a path whose blob at H equals its blob at B is let
        through);
      - the working-tree, untracked and ignored halves, read in the clone
        under an index the engine builds from H's tree in the main checkout
        (`git diff --name-status` of that index against the working tree,
        naming no commit, and `git status --porcelain -z --ignored
        --untracked-files=all`): a changed config-loading path whose content
        differs from its blob at B read in the main checkout, and every
        untracked or ignored one, less an ignored path that
        J/bootstrap-config-loading.json lists with its current sha256
        (decisions O8);
      - the scope half: the clone's .claude/settings.json and
        settings.local.json, whatever their tracked state, that do not
        parse, widen the file tools, or, while the record's P16 facts do not
        hold hooks_sandboxed true, run a command, enable a plugin or set an
        env block.
    A clone config difference is raised as fgit.CloneConfigChanged (file,
    key), as the fgit calls inside raise it. A check that cannot run raises
    ff.CannotCheck (its text starts with cannot_check, its cause is fetch,
    settings or git); each caller maps it, and it is never read as "no
    change"."""
    clone = job["worktree"]
    copy_dir = os.path.join(_job_dir(paths, n), "clone-config")
    base = job.get("base") or ""
    F = paths.fdir
    # P16's hook-check part passes a job naming only worktree and base; the
    # view reads the clone-config copy of issue n.
    vjob = job if job.get("issue") == n else dict(job, issue=n)
    view = fgit.main_view(F, vjob, paths, base_sha=base_sha, head_ref=f"refs/flow-factory/issue-{n}/head")
    found = []
    for f in fgate.protected_violations(F, vjob, paths, view, "launch", sets=("config_loading",)):
        if f["set"] == "clone_config":
            raise fgit.CloneConfigChanged(f["path"], f["change"])
        found.append((f["path"], None))
    b, h = view["base_sha"], view["head_sha"]
    env, tmp = _main_index_env(F, paths.main, h)
    try:
        names = fgit._must(F, ["-c", "core.untrackedCache=false", "diff", "--name-status", "-z", "--no-renames",
                               "--"], clone, copy_dir, env).split("\0")
        found += _tracked_config_loading(paths, clone, b, names)
        found += [(rel, None) for rel in ignored_config_loading(paths, n, clone, copy_dir, env)]
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    found += _scope_files(clone, record)
    out = []
    for item in found:
        if item not in out:
            out.append(item)
    return out


def _main_index_env(fdir, main, head):
    """(env, folder): GIT_INDEX_FILE naming an index made by `read-tree
    <head>` in the main checkout, in a temporary folder under the factory's
    git folder (design-step E-08), so the clone's working-tree halves never
    read the clone's own index or its object store's idea of HEAD. The
    caller removes the folder."""
    tmp = tempfile.mkdtemp(prefix="index-", dir=fgit._git_dir(fdir))
    env = {"GIT_INDEX_FILE": os.path.join(tmp, "index")}
    try:
        rc, _, err = fgit.git(fdir, ["read-tree", head], main, extra_env=env)
        if rc != 0:
            raise ff.CannotCheck(f"read_tree_failed {head[:12]} {ff.exit_text(rc, ff.first_text(err))}", "git")
    except BaseException:
        shutil.rmtree(tmp, ignore_errors=True)
        raise
    return env, tmp


def _tracked_config_loading(paths, clone, base_sha, names):
    """The working-tree half of prelaunch_config_loading: each config-loading
    path of the `diff --name-status -z` fields whose content differs from its
    blob at B, read in the main checkout (a deletion of a path B holds
    included)."""
    found = []
    for i in range(0, len(names) - 1, 2):
        rel = names[i + 1]
        if not rel or not config_loading(rel):
            continue
        rc, at_base, _ = fgit.git_bytes(paths.fdir, ["cat-file", "blob", f"{base_sha}:{rel}"], paths.main)
        path = os.path.join(clone, rel)
        if names[i].startswith("D"):
            if rc != 0:
                continue
        elif rc == 0 and os.path.isfile(path) and not os.path.islink(path):
            sha = _sha256_of(path)
            if sha is not None and sha == hashlib.sha256(at_base).hexdigest():
                continue
        found.append((rel, None))
    return found


def _scope_files(clone, record):
    """The scope half of prelaunch_config_loading: the clone's
    .claude/settings.json and settings.local.json that do not parse, widen
    the file tools or (while P16 has not shown hooks sandboxed) run a
    command."""
    found = []
    p16 = ((record.get("probes") or {}).get("P16") or {}) if isinstance(record, dict) else {}
    facts = p16.get("facts") if isinstance(p16.get("facts"), dict) else {}
    hooks_sandboxed = facts.get("hooks_sandboxed") is True
    for rel in SCOPE_FILES:
        path = os.path.join(clone, rel)
        if not os.path.lexists(path):
            continue
        try:
            data = json.loads(jobs.read_worker_file(path, CONFIG_FILE_CAP).decode("utf-8"))
        except (Refused, ValueError):
            found.append((rel, "unreadable"))
            continue
        key = _scope_problem(data, clone, hooks_sandboxed)
        if key:
            found.append((rel, key))
    return found


# ---------------------------------------------------------------- the stage's files (phase 1d)

# The out/ files each stage writes, removed at every launch of the stage,
# fresh or resume (design-step D-13): a required file counts only when the
# attempt that is checked wrote it. replies/ is a folder.
STAGE_OUT_FILES = {
    "spec": ("files.txt",),
    "build": ("verdict-bundle.md", "verdict-holdout.md"),
    "open_pr": ("pr.md",),
    "review": ("review-body.md", "resolution-marker.md"),
    "rework": ("resolution.md", "replies.jsonl", "replies/"),
}
# A baseline is written anew only at a launch with one of these cause rows.
BASELINE_ROWS = ("first", "52e")
JOB_ENV_NAMES = ("FLOW_FACTORY_JOB_KEY", "FLOW_FACTORY_ISSUE", "FLOW_FACTORY_BRANCH", "FLOW_FACTORY_GOAL_ID")
_JOB_ENV_LINE = re.compile(r"^([A-Z_][A-Z0-9_]*)=([^\n\r\0]*)$")


def read_env_file(path):
    """A NAME=value file the engine wrote (J/in-copies/review-context.env,
    J/round-<k>/route.env): {name: value}, or None when nothing is at path.
    Read without following a link. Every line must be NAME=value as
    _JOB_ENV_LINE reads it, each name once; any other line, a link, or
    anything that is not a regular file raises ValueError(<why>)."""
    if not os.path.lexists(path):
        return None
    try:
        text = _read_with_no_follow(path)
    except JournalAtomicError:
        raise ValueError("unreadable")
    lines = text.split("\n")
    if lines and lines[-1] == "":
        lines.pop()
    out = {}
    for i, line in enumerate(lines, 1):
        m = _JOB_ENV_LINE.match(line)
        if not m or m.group(1) in out:
            raise ValueError(f"line={i}")
        out[m.group(1)] = m.group(2)
    return out


def _unlink_quiet(path):
    try:
        os.unlink(path)
    except FileNotFoundError:
        pass


def removed_outputs_path(paths, n, did):
    """<results dir>/<did>.removed-outputs.json: the out/ names a launch
    removed, which the launcher's resume prompt names (design-step D-13)."""
    return os.path.join(_results_dir(paths, n), did + ".removed-outputs.json")


def remove_stage_outputs(paths, n, job, did, stage):
    """Before the worker starts, fresh or resume (design-step D-13): refuse
    an <io_dir>/out that is a link or not a folder (out_dir_refused), then
    unlink each of the stage's out/ files, never following a link, and
    remove out/replies/ with its entries only when lstat shows a real
    folder (a link there is unlinked). Writes the removed names to
    removed_outputs_path. Under the job lock."""
    io_dir = job["io_dir"]
    out = os.path.join(io_dir, "out")
    if os.path.lexists(out):
        try:
            jobs.real_dir_or_refuse(out, io_dir)
        except Refused as r:
            why = str(r).rsplit("reason=", 1)[-1] if "reason=" in str(r) else str(r)
            raise Refused(f"out_dir_refused directive={did} path={out} reason={why}")
    removed = []
    for name in STAGE_OUT_FILES.get(stage, ()):
        p = os.path.join(out, name.rstrip("/"))
        try:
            st = os.lstat(p)
        except FileNotFoundError:
            continue
        if name.endswith("/") and stat.S_ISDIR(st.st_mode):
            shutil.rmtree(p)
        else:
            os.unlink(p)
        removed.append(name)
    _real_dir(_results_dir(paths, n))
    _atomic_write(removed_outputs_path(paths, n, did), json.dumps(removed) + "\n")
    return removed


def stage_start_path(paths, n):
    return os.path.join(_job_dir(paths, n), "stage-start-head")


def _read_stage_file(paths, n, stage):
    try:
        data = _read_json_or_raise(stage_start_path(paths, n))
    except (ValueError, OSError):
        return None
    if not isinstance(data, dict) or data.get("stage") != stage or not isinstance(data.get("head"), str):
        return None
    return data


def read_stage_start(paths, n, stage):
    """The head J/stage-start-head records for stage, or None when the file
    is missing, unreadable or names another stage."""
    data = _read_stage_file(paths, n, stage)
    return None if data is None else data["head"]


def read_stage_exclude(paths, n, stage):
    """The commit ids J/stage-start-head records as other people's for stage
    (its exclude list; [] for a file written without one)."""
    data = _read_stage_file(paths, n, stage) or {}
    ex = data.get("exclude")
    return [x for x in ex if isinstance(x, str) and re.fullmatch(r"[0-9a-f]{40,64}", x)] if isinstance(ex, list) \
        else []


def _origin_commits(paths, job, clone, copy_dir):
    """The commits refs/remotes/origin/<base> and refs/remotes/origin/<job
    branch> name in the clone, those that exist, in that order."""
    found = []
    for name in (job.get("base"), job.get("branch")):
        if not isinstance(name, str) or not name:
            continue
        rc, out, err = fgit.git(paths.fdir, ["rev-parse", "--verify", "-q", f"refs/remotes/origin/{name}^{{commit}}"],
                                clone, clone=clone, copy_dir=copy_dir)
        if rc == 0:
            if out.strip():
                found.append(out.strip())
        elif rc != 1:
            raise fgit.GitFailed(f"git rev-parse {ff.exit_text(rc, ff.first_text(err))}")
    return found


def write_stage_start(paths, n, job, directive):
    """J/stage-start-head for every worker stage (design-step D-14): the
    clone's HEAD and, as exclude, the commits refs/remotes/origin/<base>
    and refs/remotes/origin/<job branch> name in the clone, those that
    exist. Written at a launch whose cause_row is first or 52e, or when the
    file is missing or names another stage; a relaunch keeps the head and
    adds the origin commits it finds to exclude (every launch copies the
    main checkout's origin refs into the clone first, fetch_into_clone, so
    the worker does not set them)."""
    stage = directive["stage"]
    clone = job["worktree"]
    copy_dir = os.path.join(_job_dir(paths, n), "clone-config")
    if directive.get("cause_row") not in BASELINE_ROWS and read_stage_start(paths, n, stage) is not None:
        head = read_stage_start(paths, n, stage)
        exclude = read_stage_exclude(paths, n, stage)
    else:
        head = fgit._must(paths.fdir, ["rev-parse", "--verify", "-q", "HEAD^{commit}"], clone, copy_dir).strip()
        exclude = []
    for c in _origin_commits(paths, job, clone, copy_dir):
        if c not in exclude:
            exclude.append(c)
    _atomic_write(stage_start_path(paths, n), json.dumps({"stage": stage, "head": head, "exclude": exclude}) + "\n")


def verdict_dir(paths, n, did=None):
    d = os.path.join(_job_dir(paths, n), "verdict")
    return os.path.join(d, did) if did else d


def pending_verdict_path(paths, n):
    return os.path.join(verdict_dir(paths, n), "pending.json")


def feedback_path(paths, n):
    return os.path.join(_job_dir(paths, n), "in-copies", "verdict-feedback.md")


def stage_feedback_path(paths, n):
    return os.path.join(_job_dir(paths, n), "in-copies", "stage-feedback.md")


def _feedback_safe(text):
    """text as UTF-8 can hold it: git gives a path that is not UTF-8 with its
    bytes kept as surrogate escapes, and each such byte becomes U+FFFD."""
    return text.encode("utf-8", "surrogateescape").decode("utf-8", "replace")


def _feedback_item(text):
    """One worker line or path for in/stage-feedback.md, cut to
    FEEDBACK_ITEM_CAP characters."""
    return text if len(text) <= FEEDBACK_ITEM_CAP else text[:FEEDBACK_ITEM_CAP] + " (cut here)"


# GitHub's pull request body limit (inferred from GitHub's documentation, not
# checked; its unit is not known), and the characters the engine keeps for
# its marker line, blank lines and fixed sentence around the worker's body
# (design-step E-15).
PR_BODY_MAX = 65536
PR_BODY_RESERVE = 512


def pr_copy_path(paths, n, did):
    """J/pr/<directive id>.md, the engine's copy of out/pr.md."""
    return os.path.join(_job_dir(paths, n), "pr", did + ".md")


def check_pr_md(paths, job, directive_id, pr_path):
    """The open_pr stage's out/pr.md (design-step E-15): read once, its bytes
    written to a temporary file in J/pr/ and checked there with
    fspec.read_pr_md (the job key), then with the engine's attribution rule
    over the title and the body (pr_md_invalid attribution), the title's
    length after cleaning with the job's issue number against PR_TITLE_MAX
    (pr_md_invalid title), and the body's length after the same cleaning
    plus PR_BODY_RESERVE against PR_BODY_MAX (pr_md_invalid too_large). The
    cleaning is _flow_factory_pr_text.clean_pr_text with no repository, so
    every owner/repo#K counts as another issue's, as the PR_FACTORY_OUT
    writer counts it. On success the checked bytes become
    J/pr/<directive id>.md, the only copy the engine reads later, so a later
    write to out/pr.md changes nothing. Returns (title, body); raises
    Refused(pr_md_invalid <why>) or read_pr_md's refusals."""
    n = int(job["issue"])
    data = fspec._worker_bytes(pr_path, fspec.TEXT_OUT_CAP, "pr_md")
    folder = os.path.dirname(pr_copy_path(paths, n, directive_id))
    _real_dir(folder)
    fd, tmp = tempfile.mkstemp(prefix=".pr-", dir=folder)
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(data)
        title, body = fspec.read_pr_md(tmp, job["key"])
        if _flow_attribution.attribution_lines(title.encode("utf-8")) or \
                _flow_attribution.attribution_lines(body.encode("utf-8")):
            raise Refused("pr_md_invalid attribution")
        if len(fprtext.clean_pr_text(title, n, None)) > fspec.PR_TITLE_MAX:
            raise Refused("pr_md_invalid title")
        if len(fprtext.clean_pr_text(body, n, None)) + PR_BODY_RESERVE > PR_BODY_MAX:
            raise Refused("pr_md_invalid too_large")
        os.replace(tmp, pr_copy_path(paths, n, directive_id))
    except BaseException:
        _unlink_quiet(tmp)
        raise
    return title, body


def review_copy_dir(paths, n, did=None):
    """J/review/, or J/review/<directive id>/: the engine's copies of a review
    or rework stage's out files (#359 design-step F-09)."""
    d = os.path.join(_job_dir(paths, n), "review")
    return os.path.join(d, did) if did else d


# The out files each stage's check reads, in order (#359 design-step F-09).
REVIEW_OUT = {"review": ("review-body.md", "resolution-marker.md"), "rework": ("resolution.md",)}
_CYCLE = re.compile(r"[1-9][0-9]*")


def _review_refused(name, r):
    """A refusal of fspec._worker_bytes or fspec.read_text_out, which they
    make with name as the prefix (<name>_missing or <name>_invalid <why>),
    as review_out_invalid <name> <why>."""
    text = str(r)
    rest = text[len(name):] if text.startswith(name) else " " + text
    why = "missing" if rest == "_missing" else rest[len("_invalid "):] if rest.startswith("_invalid ") \
        else rest.strip()
    return Refused(f"review_out_invalid {name} {why}")


def _review_cycle(paths, n, name):
    """name (MARKER_CYCLE or RESOLUTION_CYCLE) of the engine's own
    J/in-copies/review-context.env, never the worker's in/ copy."""
    path = os.path.join(_job_dir(paths, n), "in-copies", "review-context.env")
    try:
        env = read_env_file(path)
    except ValueError as e:
        raise Refused(f"review_out_invalid review-context.env {e}")
    if env is None:
        raise Refused("review_out_invalid review-context.env missing")
    value = env.get(name)
    if value is None or not _CYCLE.fullmatch(value):
        raise Refused(f"review_out_invalid review-context.env {name}")
    return int(value)


def _check_cycle(folder, name, kind, expected):
    """The one cycle marker of kind in the copy folder/name, at cycle
    expected; returns the parsed marker (fmarkers.parse_cycle)."""
    try:
        text = fspec.read_text_out(os.path.join(folder, name), name)
    except Refused as r:
        raise _review_refused(name, r)
    try:
        cycle = fmarkers.parse_cycle(text, kind)
    except fmarkers.CycleInvalid as e:
        raise Refused(f"review_out_invalid {name} {e}")
    if cycle["cycle"] != expected:
        raise Refused(f"review_out_invalid {name} cycle_mismatch")
    return cycle


def _fold_name(name):
    """name as a file system that ignores case or Unicode normalisation
    (APFS by default) may see it: os.path.normcase, then casefold, with NFC
    before and after. Two body names with one fold name one file there."""
    return unicodedata.normalize("NFC", unicodedata.normalize("NFC", os.path.normcase(name)).casefold())


def _write_new(path, data):
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL | getattr(os, "O_NOFOLLOW", 0), 0o600)
    with os.fdopen(fd, "wb") as f:
        f.write(data)


def check_review_out(paths, job, directive_id):
    """The out files of a review or rework stage (#359 design-step F-09),
    checked in check_pr_md's order: (1) each out file read once
    (fspec._worker_bytes and its cap): review-body.md and
    resolution-marker.md for review; resolution.md, then, when present,
    replies.jsonl, whose bytes fspec.replies_lines checks before any body
    is read, and each distinct body it names, read once; a file whose text
    is posted refused when it holds a NUL byte (review_out_invalid <name>
    nul, for a reply body replies_invalid line=<n>), since merge's shell
    drops or keeps the NUL, so merge reads a ledger token the engine's
    checks saw split or reads the body as binary (a name whose
    _fold_name is an earlier line's, spelt otherwise, is refused at its line
    before the read: on a disk that ignores case or normalisation the two
    are one file, and its second copy could not be made), after
    jobs.real_dir_or_refuse(<out>/replies, <out>), since the open's
    O_NOFOLLOW refuses a link only as the last part of the path; (2) those
    bytes written to a new temporary folder under J/review/; (3) every check
    run on that folder, never on out/: one cycle marker per text file
    (fmarkers.parse_cycle) at MARKER_CYCLE of J/in-copies/review-context.env
    for review and RESOLUTION_CYCLE for rework, no FINDINGS id on two rows,
    fspec.read_replies_jsonl on the copy and no comment_id on two lines;
    (4) only then the folder renamed to J/review/<directive id>/, replacing
    one an earlier end of the same directive left. On any refusal or error
    the temporary folder is removed; a copy that cannot be written (a full
    disk) is review_out_invalid <name> unwritable. Returns {"review": marker or None,
    "resolution": marker, "replies": [lines]}; raises
    Refused(review_out_invalid <file> <why>)."""
    n = int(job["issue"])
    m = DIRECTIVE_ID.match(directive_id)
    stage = m.group(3) if m else None
    if stage not in REVIEW_OUT:
        raise Refused(f"review_out_invalid directive {directive_id}")
    expected = _review_cycle(paths, n, "MARKER_CYCLE" if stage == "review" else "RESOLUTION_CYCLE")
    out = os.path.join(job["io_dir"], "out")
    files = {}
    for name in REVIEW_OUT[stage]:
        try:
            files[name] = fspec._worker_bytes(os.path.join(out, name), fspec.TEXT_OUT_CAP, name)
        except Refused as r:
            raise _review_refused(name, r)
        if b"\0" in files[name]:
            raise Refused(f"review_out_invalid {name} nul")
    lines = None
    if stage == "rework" and os.path.lexists(os.path.join(out, "replies.jsonl")):
        name = "replies.jsonl"
        try:
            data = jobs.read_worker_file(os.path.join(out, name), fspec.REPLIES_CAP)
        except Refused:
            raise Refused("review_out_invalid replies.jsonl replies_invalid line=0")
        try:
            lines = fspec.replies_lines(data)
        except Refused as r:
            raise Refused(f"review_out_invalid replies.jsonl {r}")
        files[name] = data
        folded = {}
        for i, item in enumerate(lines, 1):
            body = item["body_file"]
            if body in files:
                continue
            if folded.setdefault(_fold_name(body), body) != body:
                raise Refused(f"review_out_invalid replies.jsonl replies_invalid line={i}")
            try:
                jobs.real_dir_or_refuse(os.path.join(out, "replies"), out)
            except Refused as r:
                why = str(r).rsplit("reason=", 1)[-1] if "reason=" in str(r) else str(r)
                raise Refused(f"review_out_invalid replies.jsonl replies_folder={why}")
            try:
                files[body] = jobs.read_worker_file(os.path.join(out, body), fspec.TEXT_OUT_CAP)
            except Refused:
                raise Refused(f"review_out_invalid replies.jsonl replies_invalid line={i}")
            if b"\0" in files[body]:
                raise Refused(f"review_out_invalid replies.jsonl replies_invalid line={i}")
    parent = review_copy_dir(paths, n)
    _real_dir(parent)
    tmp = tempfile.mkdtemp(prefix=".review-", dir=parent)
    try:
        for name, data in files.items():
            try:
                if "/" in name:
                    _real_dir(os.path.join(tmp, name.split("/")[0]))
                _write_new(os.path.join(tmp, name), data)
            except OSError:
                raise Refused(f"review_out_invalid {name} unwritable")
        result = {"review": None, "resolution": None, "replies": []}
        if stage == "review":
            result["review"] = _check_cycle(tmp, "review-body.md", "review", expected)
            ids = result["review"]["findings"]
            if len(set(ids)) != len(ids):
                raise Refused("review_out_invalid review-body.md duplicate_finding_id")
            result["resolution"] = _check_cycle(tmp, "resolution-marker.md", "resolution", expected)
        else:
            result["resolution"] = _check_cycle(tmp, "resolution.md", "resolution", expected)
            if lines is not None:
                try:
                    result["replies"] = fspec.read_replies_jsonl(os.path.join(tmp, "replies.jsonl"), tmp)
                except Refused as r:
                    raise Refused(f"review_out_invalid replies.jsonl {r}")
                seen = [x["comment_id"] for x in result["replies"]]
                if len(set(seen)) != len(seen):
                    raise Refused("review_out_invalid replies.jsonl duplicate_comment_id")
        dest = review_copy_dir(paths, n, directive_id)
        if os.path.lexists(dest):
            if os.path.isdir(dest) and not os.path.islink(dest):
                shutil.rmtree(dest)
            else:
                os.unlink(dest)
        os.rename(tmp, dest)
    except BaseException:
        shutil.rmtree(tmp, ignore_errors=True)
        raise
    return result


def copied_head(paths, n, job, lock=None):
    """The clone's HEAD copied into the main checkout as
    refs/flow-factory/issue-<n>/head (fgit.copy_head, design-step E-02),
    for the post-stage checks that read the job's commits there. A clone
    config difference is raised as fgit.CloneConfigChanged, as a git call in
    the clone raises it; a copy that fails is raised as fgit.GitFailed, so
    the stage fails with today's git-failure detail."""
    vjob = job if job.get("issue") == n else dict(job, issue=n)
    try:
        head = fgit.copy_head(paths.fdir, vjob, paths, head_ref=f"refs/flow-factory/issue-{n}/head", lock=lock)
    except ff.CannotCheck as e:
        raise fgit.GitFailed(str(e))
    if isinstance(head, dict):
        raise fgit.CloneConfigChanged(*head["clone_config"])
    return head


def main_parents(paths, commit):
    """The parents of commit, read in the main checkout, or raises
    fgit.GitFailed."""
    rc, out, err = fgit.git(paths.fdir, ["rev-list", "--parents", "-n", "1", commit, "--"], paths.main)
    words = (out or "").split()
    if rc != 0 or not words or words[0] != commit:
        raise fgit.GitFailed(f"git rev-list {ff.exit_text(rc, ff.first_text(err))}")
    return words[1:]


def stage_feedback_text(paths, n, job, stage, start, exclude):
    """The text of in/stage-feedback.md, or None when the stage's commits
    since start (less the exclude commits) carry no attribution line and,
    for spec and open_pr, add no path the stage may not commit. Everything
    but the commit ids, the allowed paths and the fixed sentences is the
    worker's, and goes inside an UNTRUSTED_WORKER fence, quoted, each line
    or path cut at FEEDBACK_ITEM_CAP characters. When the whole would pass
    FEEDBACK_CAP bytes, the commits and paths that do not fit are left out
    and counted; the start commit and the instructions always stay."""
    F = paths.fdir
    clone = job["worktree"]
    copy_dir = os.path.join(_job_dir(paths, n), "clone-config")
    flagged = fgit.attribution_found(F, clone, copy_dir, start, exclude)
    bad, allowed = [], []
    if stage in ("spec", "open_pr"):
        allowed = fgit.allowed_paths(F, n, job.get("goal_id"), stage)
        head = copied_head(paths, n, job)
        bad = [_feedback_safe(p) for p in fgit.committed_paths(F, paths.main, start, head)
               if not fgit.is_allowed(p, allowed)]
    if not flagged and not bad:
        return None
    head = ["# This stage's commits fail the factory's checks", "",
            f"This stage started at commit {start}. When the stage ends, the factory checks the commits made "
            "since then. The commits below fail that check, and they are still on the branch.", ""]
    what = " and ".join(x for x in ("no commit message holds such a line" if flagged else "",
                                     "no commit adds or changes the paths listed above" if bad else "") if x)
    how = (f"run git reset --soft {start}; take each listed path out of the index and put it back as it was at "
           f"{start} (git restore --source={start} --staged --worktree -- <path>, or git rm --cached -- <path> "
           "and delete the file when that commit does not have it); then commit again"
           + (" with a message that holds no such line" if flagged else "")) if bad else \
        f"run git reset --soft {start}, then commit again with a message that holds no such line"
    tail = ["## What to do", "",
            f"Rewrite the commits made since {start} so that {what}. For example: {how}. Keep your other "
            "changes. When the commits since then include a merge, or commits that are already on origin, do not "
            "fold those into a new commit: rewrite only the commits this file names and keep the others. The "
            "factory checks the commits again when the stage ends."]
    allowed_block = []
    if bad:
        allowed_block = ["The paths this stage may commit:", ""] + ([f"- {p}" for p in allowed] or ["- none"]) + [""]
    # Room for the worker's part: the cap less the fixed text and a margin
    # for the lines that count what was left out.
    room = FEEDBACK_CAP - len("\n".join(head + allowed_block + tail).encode("utf-8")) - 1024
    body = []

    def fits(lines):
        nonlocal room
        size = len("\n".join(lines).encode("utf-8")) + 1
        if size > room:
            return False
        room -= size
        return True
    if flagged:
        intro = ["## Commits whose message holds an attribution line", "",
                 "An attribution line is a Co-Authored-By trailer that names Claude or an anthropic.com "
                 "address, a Claude-Session trailer, the Claude Code footer (Generated with Claude Code) as a "
                 "whole line, or a line that is only a Claude Code session URL.", ""]
        fits(intro)
        body += intro
        for k, (commit, lines) in enumerate(flagged):
            block = [f"- {commit}", ""] + ftext._fence(
                f"ATTRIBUTION commit={commit}", ftext._quote("\n".join(_feedback_item(x) for x in lines)),
                prefix="UNTRUSTED_WORKER")
            if not fits(block):
                body += [f"({len(flagged) - k} more commits with an attribution line are not listed here.)", ""]
                break
            body += block
    if bad:
        body += ["## Committed paths this stage may not commit", ""]
        shown = []
        for p in bad:
            # Counted as the file holds it: quoted, as _quote writes it.
            if not fits(ftext._quote(_feedback_item(p))):
                break
            shown.append(_feedback_item(p))
        body += ftext._fence("COMMITTED_PATHS", ftext._quote("\n".join(shown)), prefix="UNTRUSTED_WORKER")
        if len(shown) < len(bad):
            body += [f"({len(bad) - len(shown)} more paths are not listed here.)", ""]
        body += allowed_block
    return "\n".join(head + body + tail) + "\n"


def write_stage_feedback(paths, n, job, did, directive):
    """Before rewrite_in copies J/in-copies to in/, at every launch: when
    the cause row is not first or 52e (a relaunch keeps the stage's start
    commit) and the stage-start-head file holds the stage's start commit,
    write J/in-copies/stage-feedback.md whenever stage_feedback_text,
    read from the clone now (the commits origin holds then left out),
    finds commits with an attribution line or committed paths the stage
    may not commit; whatever the last attempt's result was, so an attempt
    that ended with no result or failed another way does not take the
    file away while those commits are still in range. Otherwise, at a
    stage entry (first, 52e) or when nothing is flagged, remove it. The
    engine does not change the branch: the worker rewrites its own
    commits, and the post-stage checks judge them again. Under the job
    lock."""
    path = stage_feedback_path(paths, n)
    stage = directive["stage"]
    text = None
    if directive.get("cause_row") not in BASELINE_ROWS:
        start = read_stage_start(paths, n, stage)
        if start is not None:
            clone = job["worktree"]
            copy_dir = os.path.join(_job_dir(paths, n), "clone-config")
            exclude = read_stage_exclude(paths, n, stage)
            exclude += [c for c in _origin_commits(paths, job, clone, copy_dir) if c not in exclude]
            text = stage_feedback_text(paths, n, job, stage, start, exclude)
    if text is None:
        _unlink_quiet(path)
        return False
    _real_dir(os.path.dirname(path))
    _atomic_write(path, text)
    return True


def pending_verdict_check(paths, n, job):
    """At every build launch, after rewrite_in (and _fresh_tree on a fresh
    launch), before the worker starts (design-step D-28, A verdict commit
    whose result was lost): when J/verdict/pending.json names the job's
    frozen verdict commit, it was applied and nothing moves; otherwise,
    only when HEAD is its commit, that commit's only parent is its
    judged_head, <judged_head>..HEAD names only its goal_path and the goal
    blob at HEAD has its goal_sha256, the branch moves back to judged_head
    (read-tree HEAD, then a hard reset); in every case the file is then
    removed. Under the job lock."""
    path = pending_verdict_path(paths, n)
    if not os.path.lexists(path):
        return
    try:
        pend = _read_json_or_raise(path)
    except ValueError:
        pend = None
    freeze = job.get("goal_freeze") if isinstance(job.get("goal_freeze"), dict) else {}
    if isinstance(pend, dict) and pend.get("commit") and pend.get("commit") != freeze.get("commit"):
        clone = job["worktree"]
        copy_dir = os.path.join(_job_dir(paths, n), "clone-config")
        F = paths.fdir
        head = fgit._must(F, ["rev-parse", "--verify", "-q", "HEAD^{commit}"], clone, copy_dir).strip()
        judged, goal = pend.get("judged_head"), pend.get("goal_path")
        if head == pend.get("commit") and isinstance(judged, str) and isinstance(goal, str):
            parents = fgit._must(F, ["rev-list", "--parents", "-n", "1", head], clone, copy_dir).split()[1:]
            names = [x for x in fgit._must(F, ["diff", "--name-only", "-z", f"{judged}..HEAD", "--"], clone,
                                           copy_dir).split("\0") if x]
            rc, data, _ = fgit.git_bytes(F, ["cat-file", "blob", f"HEAD:{goal}"], clone, clone=clone,
                                         copy_dir=copy_dir)
            if parents == [judged] and names == [goal] and rc == 0 \
                    and hashlib.sha256(data).hexdigest() == pend.get("goal_sha256"):
                fgit._must(F, ["read-tree", "HEAD"], clone, copy_dir)
                fgit._must(F, ["reset", "-q", "--hard", judged], clone, copy_dir)
    _unlink_quiet(path)


def _built_index_env(fdir, clone, copy_dir):
    """(env, folder): GIT_INDEX_FILE naming an index made by `read-tree HEAD`
    in a temporary folder under the factory's git folder (design-step D-14).
    The caller removes the folder."""
    tmp = tempfile.mkdtemp(prefix="index-", dir=fgit._git_dir(fdir))
    env = {"GIT_INDEX_FILE": os.path.join(tmp, "index")}
    fgit._must(fdir, ["read-tree", "HEAD"], clone, copy_dir, env)
    return env, tmp


def ignored_config_loading(paths, n, clone, copy_dir, env):
    """The config-loading paths among the clone's untracked and ignored
    files (design-step D-14; 1c's ignored half of prelaunch_config_loading):
    `git -c core.untrackedCache=false status --porcelain -z --ignored
    --untracked-files=all` with env (the engine-built index), less an
    ignored path J/bootstrap-config-loading.json lists with its current
    sha256 (decisions O8), plus each listed path that is now a link, a FIFO,
    over the cap or changed."""
    found = []
    status = fgit._must(paths.fdir, ["-c", "core.untrackedCache=false", "--no-optional-locks", "status",
                                     "--porcelain=v1", "-z", "--ignored", "--untracked-files=all", "--", "."],
                        clone, copy_dir, env).split("\0")
    listed = _bootstrap_list(paths, n)
    for entry in status:
        if len(entry) < 4 or entry[:2] not in ("??", "!!"):
            continue
        rel = entry[3:]
        if not config_loading(rel):
            continue
        if entry[:2] == "!!" and rel in listed and _sha256_of(os.path.join(clone, rel)) == listed[rel]:
            continue
        found.append(rel)
    # git status lists no FIFO or other non-regular file, so each listed path
    # is read too: one that is now a link, a FIFO or another kind of file,
    # over the cap or changed is returned (decisions O8).
    seen = set(found)
    for rel, sha in sorted(listed.items()):
        path = os.path.join(clone, rel)
        if rel not in seen and config_loading(rel) and os.path.lexists(path) and _sha256_of(path) != sha:
            found.append(rel)
    return found


def _cells(line):
    """A table row's cells, split at every | not preceded by a backslash,
    each trimmed; the empty cell before the first | is left out."""
    return [c.strip() for c in re.split(r"(?<!\\)\|", line.strip())][1:]


def _table_passes(text, k):
    """Design-step D-28 (d): under the `### Per-Criterion Verdict` heading,
    up to the next line that starts with `### `, the rows whose first cell
    is a whole number are exactly 1 to k in order, and each row has exactly
    one cell after the first that is a verdict word, PASS."""
    lines = text.split("\n")
    start = next((i for i, line in enumerate(lines) if line.strip() == "### Per-Criterion Verdict"), None)
    if start is None:
        return False
    rows = []
    for line in lines[start + 1:]:
        if line.startswith("### "):
            break
        if not line.strip().startswith("|"):
            continue
        cells = _cells(line)
        if cells and cells[0].isdigit() and cells[0].isascii():
            rows.append(cells)
    if [int(r[0]) for r in rows] != list(range(1, k + 1)):
        return False
    return all([c for c in r[1:] if c in VERDICT_WORDS] == ["PASS"] for r in rows)


def _fresh_fills(job):
    """The placeholders a fresh launch's stage template may hold and their
    values from job.json (design-step D-23): {issue}, {job_key}, and {pr}
    when job.pr is a positive integer."""
    fills = {"{issue}": str(job.get("issue")), "{job_key}": str(job.get("key"))}
    if _positive_pr(job):
        fills["{pr}"] = str(job["pr"])
    return fills


def _positive_pr(job):
    pr = job.get("pr") if isinstance(job, dict) else None
    return isinstance(pr, int) and not isinstance(pr, bool) and pr > 0


def prompt_unfilled(plugin, directive, job):
    """The placeholder a fresh launch cannot fill, or None (design-step
    D-23): "pr" when the stage template holds {pr} while job.pr is not a
    positive integer. A resume launch fills none of the three, so it is
    never refused here. _claim_worker refuses the launch and next's
    worker_precheck pauses the job on it."""
    if directive.get("start_mode") == "resume":
        return None
    try:
        with open(template_path(plugin, directive), encoding="utf-8") as f:
            text = f.read()
    except (OSError, UnicodeDecodeError):
        return None
    if "{pr}" in text and not _positive_pr(job):
        return "pr"
    return None


def render_prompt(plugin, directive, job, question_line="", outputs_line="", verdict_line="", feedback_line=""):
    """The prompt text: the stage template for a fresh launch, {issue},
    {job_key} and {pr} replaced from job.json by exact replacement of those
    three strings only (design-step D-23), and nothing else: the templates
    start with a slash command, which takes the rest of the prompt as its
    argument, so a snapshot ref goes to in/snapshot.md (snapshot_note), not
    into the prompt; resume.prompt.md for a resume, its placeholders
    filled and the lines they emptied removed. question_line fills
    {question_line} (Launcher.run passes a row 44 relaunch's answered
    questions, fquestions.question_lines); it is filled last, so worker text
    that holds another placeholder is not expanded. outputs_line and
    verdict_line fill {outputs_line} (the out/ files the launch removed) and
    {verdict_line} (in/verdict-feedback.md is there), design-step D-13 and
    D-28; each line is dropped when empty. feedback_line fills
    {feedback_line} of a resume (in/stage-feedback.md is there), dropped
    when empty; a fresh launch's template says itself to read that file
    first when it exists."""
    snap = directive.get("snapshot_ref")
    snapshot_line = snapshot_note_text(snap).rstrip("\n") if snap else ""
    if directive["start_mode"] == "resume":
        with open(os.path.join(plugin, "templates", "factory", "resume.prompt.md"), encoding="utf-8") as f:
            text = f.read()
        fills = {"{reason}": RESUME_REASONS.get(directive.get("cause_row"), RESUME_REASON_OTHER),
                 "{snapshot_line}": snapshot_line,
                 "{outputs_line}": outputs_line,
                 "{verdict_line}": verdict_line,
                 "{feedback_line}": feedback_line,
                 "{question_line}": question_line}
        out = []
        for line in text.splitlines():
            filled = line
            for k, v in fills.items():
                filled = filled.replace(k, v)
            if filled.strip() == "" and line.strip() != "":
                continue
            out.append(filled)
        return "\n".join(out) + "\n"
    with open(os.path.join(plugin, "templates", "factory", f"{directive['stage']}.prompt.md"),
              encoding="utf-8") as f:
        text = f.read()
    # Each name is replaced once over the template text, never a format
    # string: any other {name} in the template stays as it is.
    for k, v in _fresh_fills(job).items():
        text = text.replace(k, v)
    return text


def snapshot_note_text(ref):
    """in/snapshot.md: the line the resume prompt gives for a snapshot ref."""
    return f"Edits from an earlier session are kept in {ref}.\n"


def snapshot_note(paths, n, job, ref):
    """At a fresh launch, after the snapshot: write J/in-copies/snapshot.md
    and in/snapshot.md naming ref, or, with no ref, remove both, so a note
    from an earlier launch is not read as this one's. A resume keeps the
    note of the fresh launch it continues (rewrite_in copies it)."""
    copy = os.path.join(_job_dir(paths, n), "in-copies", "snapshot.md")
    live = os.path.join(job["io_dir"], "in", "snapshot.md")
    if not ref:
        _unlink_quiet(copy)
        _unlink_quiet(live)
        return
    _atomic_write(copy, snapshot_note_text(ref))
    _atomic_write(live, snapshot_note_text(ref))


def template_path(plugin, directive):
    name = "resume" if directive["start_mode"] == "resume" else directive["stage"]
    return os.path.join(plugin, "templates", "factory", f"{name}.prompt.md")


# ---------------------------------------------------------------- launch

def _print(line):
    print(line)
    sys.stdout.flush()


def _not_started(paths, n, job_key, directive, reason, line):
    """Record a refused launch (not_started_reason and a launch_not_started
    event) and print its line; exit status 5. Under the job lock."""
    if reason is not None:
        directive["not_started_reason"] = reason
        _write_checked(_directive_path(paths, n, directive["id"]), directive, None)
    jobs.append_event(paths, n, {"type": "launch_not_started", "job": job_key, "directive": directive["id"],
                                 "reason": reason or line, "detail": line})
    _print(line)
    return 5


def cmd_launch(argv):
    if len(argv) != 1 or argv[0].startswith("-"):
        print("flow-factory.sh launch: usage: flow-factory.sh launch <directive-id>", file=sys.stderr)
        return 2
    did = argv[0]
    m = DIRECTIVE_ID.match(did)
    if not m:
        raise Refused("directive_id_invalid")
    job_key, n, stage = m.group(1), int(m.group(2)), m.group(3)
    paths = jobs.resolve(create=False)
    record = _record(paths)
    interpreter = record.get("interpreter")
    if not isinstance(interpreter, str) or not os.path.isabs(interpreter):
        raise Refused("interpreter_missing recorded=none next: flow-factory.sh probe --environment")
    fetch = _base_fetch(paths, n, did)
    with jobs.job_lock(paths, n):
        try:
            directive = _read_json_or_raise(_directive_path(paths, n, did))
        except ValueError:
            directive = None
        if not isinstance(directive, dict) or schema.validate(directive, jobs.DIRECTIVE_SCHEMA):
            raise Refused(f"directive_unknown directive={did}")
        job = jobs.read_job(paths, n)
        if (not isinstance(job, dict) or directive.get("id") != did or directive.get("job") != job_key
                or job.get("key") != job_key or job.get("directive") != did):
            raise Refused(f"directive_unknown directive={did}")
        if directive.get("started_at") is not None:
            raise Refused(f"directive_started directive={did}")
        # A refusal from here on is also an event, so the reason is on
        # record. One before it is on record only through the launch's
        # output, which next keeps in J/results/<id>.launch.log.
        try:
            kind = directive["kind"]
            # Phase 1b launches the intake judge, 1c the prepare directive
            # and 1e the gate directive; other judges and engine directives
            # come later.
            judge = kind == "judge" and stage == "intake"
            prepare = kind == "directive" and stage == "prepare"
            gate = kind == "directive" and stage == "gate"
            if kind != "worker" and not judge and not prepare and not gate:
                return _not_started(paths, n, job_key, directive, "kind_not_built",
                                    f"FACTORY_REFUSED=kind_not_built directive={did} kind={kind}")
            # Every judge and engine directive has a null session_id
            # (create_directive): flow-judge.sh starts a session of its own,
            # and prepare and the gate run no session. A gate directive needs
            # a positive run limit: with none the gate would have no bound
            # (design-step E-09), and next always writes one.
            if not judge and not prepare and not gate and not directive.get("session_id"):
                raise Refused(f"directive_unknown directive={did}")
            if gate and not _positive_int(directive.get("timeout_seconds")):
                raise Refused(f"directive_unknown directive={did}")
            # The probe gate (T10, plan 2.12). A missing module refuses: an
            # unchecked record never launches.
            try:
                import _flow_factory_staleness as staleness
            except ModuleNotFoundError as e:
                if e.name != "_flow_factory_staleness":
                    raise
                raise Refused("probes_unchecked (the staleness module is missing)")
            # claude is looked up before the gate, which runs `claude --version`
            # and would report a missing claude as a stale platform. Prepare
            # runs no claude, and an engine directive waits only for the
            # environment group (launch_gate). Prepare and the gate run no
            # claude.
            if not prepare and not gate and not shutil.which("claude"):
                raise Refused(f"claude_missing directive={did}")
            line = staleness.launch_gate(paths.fdir, kind, jobs.setting)
            if line:
                return _not_started(paths, n, job_key, directive, "probes_stale", line)
            if judge:
                _claim_judge(paths, n, did, directive, record)
            elif prepare:
                _claim_prepare(paths, n, did, directive)
            elif gate:
                _claim_gate(paths, n, did, directive)
            else:
                status = _claim_worker(paths, n, job_key, did, stage, directive, job, record, fetch)
                if status is not None:
                    return status
        except Refused as r:
            jobs.append_event(paths, n, {"type": "launch_not_started", "job": job_key, "directive": did,
                                         "reason": str(r).split()[0], "detail": str(r)})
            raise
    _spawn(interpreter, paths.fdir, did)
    _print(f"LAUNCHED directive={did}")
    return 0


def _base_fetch(paths, n, did):
    """Before the job lock (plan B8 step 3): for a worker directive, fetch
    origin/<base> into the main checkout, so the network call does not hold
    the job lock. (ok, reason, base), or None when the directive is not a
    worker's or cannot be read yet (the claim refuses it under the lock)."""
    try:
        directive = _read_json_or_raise(_directive_path(paths, n, did))
        job = jobs.read_job(paths, n)
    except (ValueError, OSError, Refused):
        return None
    if not isinstance(directive, dict) or directive.get("kind") != "worker" or not isinstance(job, dict):
        return None
    base = job.get("base")
    if not isinstance(base, str) or not base:
        return None
    ok, reason = fgit.fetch_origin(paths.main, [base], paths.fdir)
    return ok, reason, base


def _tmp_refusal_parts(refused):
    """("path=<p> reason=<why>", "remove <p>") from make_worker_tmp's
    Refused."""
    words = str(refused).split(" ", 1)[1] if " " in str(refused) else ""
    m = re.match(r"^path=(\S+)", words)
    return words, (f"remove {m.group(1)}" if m else "remove the job's temp folder")


def _sandbox_checks(paths, n, job_key, did, directive, job, record, fetch):
    """The launch refusals of plan B8 step 3, before the claim and for fresh
    and resume launches alike: the exit status of a refused launch, else
    None. No attempt is counted."""
    refusal = jobs.worker_launch_refusal(record)
    if not refusal:
        refusal = jobs.read_worker_token(record)[1]
    if refusal:
        reason, words, nxt = refusal
        return _not_started(paths, n, job_key, directive, reason,
                            f"FACTORY_REFUSED={reason} directive={did}{' ' + words if words else ''} next: {nxt}")
    try:
        tmp = jobs.make_worker_tmp(job["io_dir"])
    except Refused as r:
        words, nxt = _tmp_refusal_parts(r)
        return _not_started(paths, n, job_key, directive, "worker_tmp_refused",
                            f"FACTORY_REFUSED=worker_tmp_refused directive={did} {words} next: {nxt}")
    try:
        settings = launch_settings(paths, job, record, tmp)
    except Refused as r:
        words = str(r).split(" ", 1)[1] if " " in str(r) else ""
        nxt = jobs.WORKER_REFUSAL_NEXT[("sandbox_unchecked", "allowed_host")]
        return _not_started(paths, n, job_key, directive, "sandbox_unchecked",
                            f"FACTORY_REFUSED=sandbox_unchecked directive={did} {words} next: {nxt}")
    if fetch is None or not fetch[0]:
        why = fetch[1] if fetch else "fetch_failed the base branch could not be read"
        base = fetch[2] if fetch else job.get("base")
        return _not_started(paths, n, job_key, directive, "fetch_failed",
                            f"FACTORY_REFUSED=fetch_failed directive={did}\n"
                            f"BASE_FETCH_FAILED job={job_key} ref=origin/{base} {why}")
    # B: the base the fetch above brought into the main checkout. The worker
    # starts only when its protected-path deny rules can be built from the
    # gate and bootstrap settings at B (design-step E-17); the launcher
    # process reads them again before claude starts (Launcher.run).
    base_sha = fgit._commit_in(paths.fdir, paths.main, f"refs/remotes/origin/{job.get('base')}")
    if base_sha is None:
        raise Refused(f"git_failed directive={did} cannot_check base_unresolved refs/remotes/origin/{job.get('base')}")
    try:
        _deny_at(paths, job, base_sha, directive.get("stage"))
    except ff.CannotCheck as e:
        if e.cause != "settings":
            raise Refused(f"git_failed directive={did} {e}")
        return _not_started(paths, n, job_key, directive, "gate_settings_unreadable",
                            f"FACTORY_REFUSED=gate_settings_unreadable directive={did} {e} next: {GATE_SETTINGS_NEXT}")
    runner = fsandbox.find_runner(os.environ.get("PATH", ""))
    result = fsandbox.self_test(settings, runner)
    if result != "ok":
        return _not_started(paths, n, job_key, directive, "sandbox_unavailable",
                            f"FACTORY_REFUSED=sandbox_unavailable directive={did} self_test={result}")
    copy_dir = os.path.join(_job_dir(paths, n), "clone-config")
    try:
        fgit.fetch_into_clone(job["worktree"], paths.main, copy_dir, fdir=paths.fdir)
        found = prelaunch_config_loading(paths, n, job, record, base_sha=base_sha)
    except fgit.CloneConfigChanged as e:
        jobs.append_event(paths, n, {"type": "clone_config_changed", "job": job_key, "directive": did,
                                     "file": e.file, "key": e.key})
        raise Refused(f"clone_config_changed directive={did} file={e.file} key={e.key}")
    except ff.CannotCheck as e:
        # The launch passes its own B, so no base fetch runs in the check:
        # the cause is settings (gate or bootstrap settings at B unreadable)
        # or git (design-step E-08).
        if e.cause == "settings":
            return _not_started(paths, n, job_key, directive, "gate_settings_unreadable",
                                f"FACTORY_REFUSED=gate_settings_unreadable directive={did} {e} "
                                f"next: {GATE_SETTINGS_NEXT}")
        raise Refused(f"git_failed directive={did} {e}")
    except fgit.GitFailed as e:
        raise Refused(f"git_failed directive={did} {e}")
    if found:
        rel, key = found[0]
        return _not_started(paths, n, job_key, directive, "worker_config_loading",
                            f"FACTORY_REFUSED=worker_config_loading directive={did} path={rel}"
                            + (f" key={key}" if key else ""))
    return None


def _claim_worker(paths, n, job_key, did, stage, directive, job, record, fetch=None):
    """The worker half of cmd_launch, under the job lock: the exit status of
    a launch that is not started, else None once the directive is claimed.
    A Refused goes to cmd_launch, which records it."""
    plugin = ff.PLUGIN_ROOT
    if not os.path.isfile(template_path(plugin, directive)):
        return _not_started(paths, n, job_key, directive, "prompt_missing",
                            f"FACTORY_REFUSED=prompt_missing stage={stage}")
    # render_prompt runs later, in run_worker; a placeholder it could not
    # fill is refused here, before the claim (design-step D-23).
    unfilled = prompt_unfilled(plugin, directive, job)
    if unfilled:
        return _not_started(paths, n, job_key, directive, "prompt_unfilled",
                            f"FACTORY_REFUSED=prompt_unfilled stage={stage} placeholder={unfilled}")
    if _inside(plugin, paths.main) or _inside(plugin, job.get("worktree")):
        raise Refused("plugin_inside_repository")
    io_dir = job.get("io_dir")
    if not isinstance(io_dir, str) or not os.path.isabs(io_dir) or os.path.islink(io_dir) \
            or not os.path.isdir(io_dir):
        raise Refused(f"io_dir_missing directive={did}")
    # The worker's FLOW_STATE_DIR, <io_dir>/../state: made 0700 when missing
    # (a job prepare made before phase 1c has none), refused when a link or
    # a file is in its place.
    jobs.job_state_dir(io_dir)
    worktree = job.get("worktree")
    if not isinstance(worktree, str) or not os.path.isabs(worktree) or os.path.islink(worktree) \
            or not os.path.isdir(worktree):
        raise Refused(f"worktree_missing directive={did}")
    if directive["start_mode"] == "resume" and not (job.get("sessions") or {}).get(stage):
        raise Refused(f"resume_session_missing directive={did} stage={stage}")
    budget = jobs.setting(f"flow.factory.worker.stages.{stage}.maxBudgetUsd")
    if isinstance(budget, bool) or not isinstance(budget, (int, float)) or budget <= 0:
        raise Refused(f"stage_budget_unset stage={stage}")
    spent = (job.get("cost") or {}).get("stage_usd", {}).get(stage, 0)
    allowance = jobs.turn_allowance(job)
    # The hold reserve comes out of the run's share of the stage budget, not
    # above it (plan 1c B13 step 3, amendments A.10): the run is given limit
    # + reserve, so its total stays inside min(third, budget - spent).
    reserve = jobs.hold_reserve(record)
    limit = jobs.launch_limit(budget, spent, allowance + reserve)
    if limit is None:
        return _not_started(paths, n, job_key, directive, "stage_budget_exhausted",
                            jobs.stage_budget_line(stage, budget, spent, allowance, reserve))
    limit = limit + reserve
    cap = directive.get("max_budget_cap_usd")
    if not isinstance(cap, bool) and isinstance(cap, (int, float)) and cap > 0:
        # Only the probes' scratch directives carry a cap (B2): their runs
        # are bounded by it whatever the person's stage budgets are.
        limit = min(limit, jobs.usd(cap))
    model = _model(directive, record)
    if not model:
        raise Refused(f"model_unknown directive={did} next: set flow.factory.worker.model or "
                      "run flow-factory.sh probe --platform")
    status = _sandbox_checks(paths, n, job_key, did, directive, job, record, fetch)
    if status is not None:
        return status
    # A new build of the job does not get an earlier build's verdict reply:
    # removed before rewrite_in copies J/in-copies to in/ (design-step D-28).
    if stage == "build" and directive.get("cause_row") == "first":
        _unlink_quiet(feedback_path(paths, n))
    # The worker's commits that would fail a check (an attribution line, a
    # path the stage may not commit) are named in in/stage-feedback.md,
    # written (or removed) before rewrite_in copies J/in-copies to in/.
    try:
        write_stage_feedback(paths, n, job, did, directive)
    except fgit.CloneConfigChanged as e:
        jobs.append_event(paths, n, {"type": "clone_config_changed", "job": job["key"], "directive": did,
                                     "file": e.file, "key": e.key})
        raise Refused(f"clone_config_changed directive={did} file={e.file} key={e.key}")
    except fgit.GitFailed as e:
        raise Refused(f"git_failed directive={did} {e}")
    except (OSError, JournalAtomicError) as e:
        raise Refused(f"io_dir_unwritable directive={did} {getattr(e, 'strerror', None) or e}")
    # in/ first: a refusal there leaves the tree as it was, so a retry
    # still finds the dirty tree and snapshots it.
    try:
        rewrite_in(paths, n, job, did)
    except (OSError, JournalAtomicError) as e:
        raise Refused(f"io_dir_unwritable directive={did} {getattr(e, 'strerror', None) or e}")
    if directive["start_mode"] == "fresh":
        snap = _fresh_tree(paths, n, job, did, stage)
        if snap:
            directive["snapshot_ref"] = snap
    try:
        if directive["start_mode"] == "fresh":
            snapshot_note(paths, n, job, directive.get("snapshot_ref"))
        if stage == "build":
            pending_verdict_check(paths, n, job)
        remove_stage_outputs(paths, n, job, did, stage)
        write_stage_start(paths, n, job, directive)
    except fgit.CloneConfigChanged as e:
        jobs.append_event(paths, n, {"type": "clone_config_changed", "job": job["key"], "directive": did,
                                     "file": e.file, "key": e.key})
        raise Refused(f"clone_config_changed directive={did} file={e.file} key={e.key}")
    except fgit.GitFailed as e:
        raise Refused(f"git_failed directive={did} {e}")
    except (OSError, JournalAtomicError) as e:
        raise Refused(f"io_dir_unwritable directive={did} {getattr(e, 'strerror', None) or e}")
    directive["started_at"] = _utc()
    directive["max_budget_usd"] = _num(limit)
    directive["model"] = model
    _write_checked(_directive_path(paths, n, did), directive, None)
    return None


def _judge_model(record):
    """flow.factory.judges.intakeModel (user-only), else the probe record's
    platform model (plan 2.5); never flow.factory.worker.model."""
    m = jobs.setting("flow.factory.judges.intakeModel")
    if isinstance(m, str) and m:
        return m
    keyed = ((record.get("groups") or {}).get("platform") or {}).get("keyed_on") or {}
    m = keyed.get("model")
    return m if isinstance(m, str) and m else None


def _judge_timeout():
    """flow.factory.worker.stages.intake.timeoutSeconds (user-only, a whole
    number of at least 1), else 1800 (plan 2.5)."""
    t = jobs.setting("flow.factory.worker.stages.intake.timeoutSeconds")
    return t if isinstance(t, int) and not isinstance(t, bool) and t > 0 else 1800


def issue_md_path(paths, n):
    """J/in-copies/issue.md, which row 66i writes before the judge runs."""
    return os.path.join(_job_dir(paths, n), "in-copies", "issue.md")


def _claim_judge(paths, n, did, directive, record):
    """Claim an intake judge directive (plan B11 step 2). It needs no clone,
    io folder, prompt template or stage budget (the judge has no tools and
    no --max-budget-usd); it needs issue.md. The model and timeout are fixed
    here and written into the directive. Under the job lock."""
    path = issue_md_path(paths, n)
    if not os.path.isfile(path) or os.path.islink(path):
        raise Refused(f"issue_md_missing directive={did}")
    model = _judge_model(record)
    if not model:
        raise Refused(f"model_unknown directive={did} next: set flow.factory.judges.intakeModel or run "
                      "flow-factory.sh probe --platform")
    directive["started_at"] = _utc()
    directive["model"] = model
    directive["timeout_seconds"] = _judge_timeout()
    _write_checked(_directive_path(paths, n, did), directive, None)


def _claim_prepare(paths, n, did, directive):
    """Claim a prepare directive (plan 1c B7 step 2e): started_at only. Its
    timeout_seconds, each bootstrap command's limit, is the one next wrote
    (create_directive), not one fixed here; no worker attempt or budget is
    charged to an engine directive (map-clones R12). Under the job lock."""
    directive["started_at"] = _utc()
    _write_checked(_directive_path(paths, n, did), directive, None)


def _claim_gate(paths, n, did, directive):
    """Claim a gate directive (design-step E-09): started_at only, as
    _claim_prepare does. Its timeout_seconds is the gate's run limit, the one
    next wrote; nothing is charged. Under the job lock."""
    directive["started_at"] = _utc()
    _write_checked(_directive_path(paths, n, did), directive, None)


def _positive_int(value):
    return isinstance(value, int) and not isinstance(value, bool) and value > 0


def _fresh_tree(paths, n, job, did, stage):
    """Before a fresh launch: refuse a clone whose config changed or that
    holds an untracked nested repository (amendments A.11: no snapshot, no
    reset), or whose HEAD names a path that is not valid UTF-8
    (checkout_unwritable, no snapshot, no reset); snapshot a dirty tree, untracked files included, then reset and
    clean it. The snapshot is added to job.json snapshots, with a snapshot
    event carrying the whole list, before the reset: a write that fails
    leaves the edits in the tree as well as in the ref. Returns the snapshot
    ref, or None for a clean tree. Under the job lock."""
    clone = job["worktree"]
    copy_dir = os.path.join(_job_dir(paths, n), "clone-config")
    try:
        nested = fgit.nested_repositories(paths.fdir, clone)
        if nested:
            jobs.append_event(paths, n, {"type": "clone_config_changed", "job": job["key"], "directive": did,
                                         "nested_repository": nested[0]})
            raise Refused(f"nested_repository directive={did} path={nested[0]}")
        # A committed path name that is not valid UTF-8 (APFS refuses to
        # create such a file, so the reset below would fail) is refused by
        # name, before the snapshot and the reset, so nothing is written for
        # a launch that does not start. The names are read from HEAD's tree,
        # not the working tree or the clone's index, and the check is the
        # same on every platform. The path is shown with each byte that is
        # not UTF-8 as U+FFFD and each control character other than tab, and
        # each format character, escaped, so a crafted name cannot add a line
        # or redraw the refusal.
        for name in fgit.tree_names(paths.fdir, clone, copy_dir):
            try:
                name.decode("utf-8")
            except UnicodeDecodeError:
                import _flow_factory_person as fperson
                shown = fperson._show(name.decode("utf-8", "replace"))
                jobs.append_event(paths, n, {"type": "checkout_unwritable", "job": job["key"], "directive": did,
                                             "path": shown})
                raise Refused(f"checkout_unwritable directive={did} path={shown}")
        if not fgit.tree_dirty(paths.fdir, clone, copy_dir, n, job.get("goal_id"), stage):
            return None
        reason = f"fresh launch of {did}"
        ref = fgit.snapshot(paths.fdir, clone, copy_dir, n, reason)
        at = _utc()
        entry = {"ref": ref, "k": int(ref.rsplit("-", 1)[1]), "reason": reason, "at": at}
        job["snapshots"] = list(job.get("snapshots") or []) + [entry]
        job["updated_at"] = at
        jobs.write_job(paths, job)
        jobs.append_event(paths, n, dict({"type": "snapshot", "job": job["key"], "directive": did},
                                         **entry, snapshots=job["snapshots"]))
        fgit.reset_and_clean(paths.fdir, clone, copy_dir)
        return ref
    except fgit.CloneConfigChanged as e:
        jobs.append_event(paths, n, {"type": "clone_config_changed", "job": job["key"], "directive": did,
                                     "file": e.file, "key": e.key})
        raise Refused(f"clone_config_changed directive={did} file={e.file} key={e.key}")
    except fgit.GitFailed as e:
        raise Refused(f"git_failed directive={did} {e}")


def _spawn(interpreter, fdir, did):
    """Double fork with os.setsid; the grandchild points 0, 1 and 2 at
    /dev/null and execs the launcher marker. Returns once the intermediate
    child has ended."""
    sys.stdout.flush()
    sys.stderr.flush()
    argv = [interpreter, "-E", os.path.join(ff.BIN_DIR, "_flow_factory_launch.py"), "--factory-dir",
            os.path.abspath(fdir), did]
    pid = os.fork()
    if pid == 0:
        # The intermediate child: a new session, one more fork, then gone,
        # so the launcher's parent is pid 1 and it has no terminal.
        status = 0
        try:
            os.setsid()
            if os.fork() == 0:
                status = 127
                null = os.open(os.devnull, os.O_RDWR)
                for fd in (0, 1, 2):
                    os.dup2(null, fd)
                if null > 2:
                    os.close(null)
                os.execv(interpreter, argv)
        except BaseException:  # noqa: BLE001 - a forked child must never return into main()
            status = status or 1
        os._exit(status)
    os.waitpid(pid, 0)


def cmd_report(argv):
    """The engine form of report accepts no caller: the launcher applies its
    own report in its own process (plan 2.4). A live lease's launcher or
    claude ancestor is refused earlier, by the early check."""
    print("PERSON_ONLY_REFUSED=not_launcher")
    return 4


# ---------------------------------------------------------------- launcher

class Launcher:
    def __init__(self, fdir, did, paths=None):
        """paths, when given, are the factory's paths, used in place of the
        ones jobs.resolve finds from the working directory (the P1 probe
        runs the post-stage checks on its scratch factory this way)."""
        m = DIRECTIVE_ID.match(did)
        if not m:
            raise Refused("directive_id_invalid")
        self.did = did
        self.job_key = m.group(1)
        self.n = int(m.group(2))
        # The marker's F names where the log goes until the paths are
        # resolved; a failure before then is logged by launcher_main.
        self.rdir = os.path.join(os.path.abspath(fdir), "jobs", f"issue-{self.n}", "results")
        self.pid = os.getpid()
        self.start = lstart(self.pid)
        self.paths = None
        self.proc = None
        self.pgid = None
        # The qid of a run the worker_parked rule parked (plan 1c B13 step 3).
        self.park_qid = None
        self.lease = None
        self.directive = self.job = None
        self.stream = None
        self.interpreter = ""
        # The verdict judge's process and group (design-step D-28 (c)): its
        # own fields, so self.proc and self.pgid keep the worker's.
        self.verdict_proc = None
        self.verdict_pgid = None
        # The post-stage checks' outcome, kept so a finish that fail_closed
        # enters again runs neither step again; the verdict object; the goal
        # bytes step (5) read and the commit it read them at.
        self.checked = None
        # C, the commit the stage checks ended on (design-step E-12), and
        # the job they read it for (the head step copies that job's clone:
        # P1's verdict step runs post_stage on a Launcher that never read a
        # job of its own).
        self.stage_c = None
        self.stage_job = None
        self.verdict = None
        self.goal_read = None
        self.scratch = False
        # True once the run's report is applied under the job lock: from then
        # on a failure (a pause that cannot be written) does not finish the
        # run again, which charged it a second time.
        self.applied = False
        # The steps of _apply_locked done so far in this process, so a retry
        # after a failure part way does the rest and repeats none.
        self.apply_done = set()
        # Taken around every job-lock hold of a prepare run, by the run and
        # by its heartbeat thread alike: the job-lock bookkeeping is per
        # process, so two threads must not hold it at once.
        self.mutex = threading.Lock()
        self.paths = paths if paths is not None else jobs.resolve(create=False)
        if os.path.realpath(self.paths.fdir) != os.path.realpath(fdir):
            raise Refused(f"factory_dir_mismatch marker={fdir} current={self.paths.fdir}")
        self.rdir = _results_dir(self.paths, self.n)

    def log(self, text):
        try:
            _real_dir(self.rdir)
            with open(os.path.join(self.rdir, self.did + ".launcher.log"), "a", encoding="utf-8") as f:
                f.write(f"{_utc()} {text}\n")
        except OSError:
            pass

    # The lease ---------------------------------------------------------
    def write_lease(self, **fields):
        path = _lease_path(self.paths, self.n, self.did)
        if self.lease is None:
            now = _utc()
            kind = (self.directive or {}).get("kind") or "worker"
            self.lease = {"directive": self.did, "kind": kind, "host": socket.gethostname(),
                          "launcher_pid": self.pid, "launcher_start": self.start, "started_at": now,
                          "heartbeat_at": now, "child_pid": None, "child_pgid": None, "child_start": None,
                          "revoked_at": None}
        else:
            # Keep what the engine wrote (revoked_at) and change only these
            # fields.
            try:
                on_disk = _read_json_or_raise(path)
            except ValueError:
                on_disk = None
            if isinstance(on_disk, dict):
                self.lease = on_disk
        self.lease.update(fields)
        _write_checked(path, self.lease, "lease")

    def beat(self):
        try:
            with jobs.job_lock(self.paths, self.n, timeout=HEARTBEAT_LOCK_SECONDS):
                self.write_lease(heartbeat_at=_utc())
        except Refused as r:
            self.log(f"heartbeat skipped: {r}")

    # The run -----------------------------------------------------------
    def group_alive(self, pgid):
        try:
            os.killpg(pgid, 0)
        except ProcessLookupError:
            return False
        except PermissionError:
            return True
        return True

    def signal_group(self, pgid, sig):
        try:
            os.killpg(pgid, sig)
        except OSError:
            pass

    def run(self):
        with jobs.job_lock(self.paths, self.n):
            directive = _read_json_or_raise(_directive_path(self.paths, self.n, self.did))
            job = jobs.read_job(self.paths, self.n)
            # Not the job's current directive any more: the engine expired it
            # (no lease within leaseSeconds) and made the stage's next one.
            if not isinstance(directive, dict) or not isinstance(job, dict) or not directive.get("started_at") \
                    or job.get("directive") != self.did:
                raise Refused(f"directive_unknown directive={self.did}")
            self.directive = directive
            self.write_lease()
        self.directive, self.job = directive, job
        record = _record(self.paths)
        self.interpreter = record.get("interpreter") or ""
        if directive.get("kind") == "judge":
            self.run_judge()
            return
        if directive.get("kind") == "directive" and directive.get("stage") == "prepare":
            self.run_prepare(record)
            return
        if directive.get("kind") == "directive" and directive.get("stage") == "gate":
            self.run_gate(record)
            return
        plugin = ff.PLUGIN_ROOT
        stage = directive["stage"]
        extra = jobs.setting("flow.factory.worker.extraEnv") or []
        extra = [x for x in extra if isinstance(x, str) and ENV_NAME.match(x)] if isinstance(extra, list) else []
        heartbeat = jobs.setting("flow.factory.heartbeatSeconds")
        heartbeat = heartbeat if isinstance(heartbeat, int) and not isinstance(heartbeat, bool) and heartbeat > 0 \
            else 60
        timeout = directive.get("timeout_seconds") or 1800
        real_git = ff.which_real("git")
        gh_repo = ff.gh_default_repo(real_git) if real_git else None
        claude = shutil.which("claude")
        if not claude:
            raise Refused(f"claude_missing directive={self.did}")
        # The temp folder is made and checked again here, just before claude
        # starts, since the claim's check ran in another process.
        try:
            tmp = jobs.make_worker_tmp(job["io_dir"])
        except Refused as r:
            words, nxt = _tmp_refusal_parts(r)
            self.token_not_started("worker_tmp_refused", words, nxt)
            return
        env = worker_env(dict(os.environ), record_interpreter=self.interpreter, install=plugin, job=job,
                         directive=directive, paths=self.paths, extra_names=extra, gh_repo=gh_repo)
        # The read-only token is read again here, in this process, and
        # compared with the one P3 checked (plan 1c B9 step 3).
        token, refusal = jobs.read_worker_token(record)
        if refusal:
            self.token_not_started(*refusal)
            return
        try:
            write_gh_config(env["GH_CONFIG_DIR"], token, jobs.person_git_config(), env.get("GH_HOST"))
            del token
            self.run_worker(directive, job, record, plugin, env, stage, heartbeat, timeout, claude, tmp)
        finally:
            # Whatever the outcome, the token does not outlive the run.
            jobs.remove_worker_token(job)

    def run_worker(self, directive, job, record, plugin, env, stage, heartbeat, timeout, claude, tmp):
        """Write the sandbox settings and the prompt, start claude, watch it
        and finish the run (plan 2.10, B8)."""
        # The deny rules are built here, in this process, from the settings at
        # the B the main checkout's origin/<base> names now (no fetch): the
        # claim's read ran in another process (design-step E-17). Settings
        # that cannot be read end the run not started, never a worker with a
        # smaller deny set.
        base = job.get("base")
        base_sha = fgit._commit_in(self.paths.fdir, self.paths.main, f"refs/remotes/origin/{base}")
        if base_sha is None:
            raise Refused(f"git_failed directive={self.did} cannot_check base_unresolved refs/remotes/origin/{base}")
        try:
            deny = _deny_at(self.paths, job, base_sha, stage)
        except ff.CannotCheck as e:
            if e.cause != "settings":
                raise Refused(f"git_failed directive={self.did} {e}")
            self.token_not_started("gate_settings_unreadable", str(e), GATE_SETTINGS_NEXT)
            return
        # The sandbox settings are written anew before every run (plan B8
        # step 2), so a worker's edit of the file never reaches the next one.
        sandbox_file = settings_path(self.paths, self.n)
        _atomic_write(sandbox_file, json.dumps(launch_settings(self.paths, job, record, tmp), indent=1) + "\n")
        cmd = worker_command(claude, install=plugin, job=job, directive=directive, model=directive["model"],
                             settings=sandbox_file, deny=deny)
        _real_dir(self.rdir)
        prompt_path = os.path.join(self.rdir, self.did + ".prompt.md")
        question_line = ""
        if directive.get("start_mode") == "resume" and directive.get("cause_row") == "44":
            # The answered questions rows 43 and 43qr recorded (plan 1c B13
            # step 5); a record that cannot be read names nothing.
            try:
                question_line = fquestions.question_lines(self.paths, job, job.get("blocked_questions"))
            except Exception:  # noqa: BLE001 - the prompt goes without the line
                question_line = ""
        outputs_line = verdict_line = ""
        if directive.get("start_mode") == "resume":
            try:
                removed = _read_json_or_raise(removed_outputs_path(self.paths, self.n, self.did)) or []
            except ValueError:
                removed = []
            if removed:
                outputs_line = (f"The stage's output files in out/ ({', '.join(str(x) for x in removed)}) were "
                                "removed; write them again before you stop.")
            if os.path.isfile(os.path.join(job["io_dir"], "in", "verdict-feedback.md")):
                verdict_line = ("The factory's verdict judge did not pass the last attempt; its reply is in "
                                "in/verdict-feedback.md. Read it before you write the evidence files again.")
        feedback_line = ""
        if directive.get("start_mode") == "resume" and \
                os.path.isfile(os.path.join(job["io_dir"], "in", "stage-feedback.md")):
            feedback_line = ("This stage's commits fail the factory's checks; in/stage-feedback.md names "
                             "them and says how to fix them. Fix the commits before you stop.")
        _atomic_write(prompt_path, render_prompt(plugin, directive, job, question_line, outputs_line, verdict_line,
                                                 feedback_line))
        self.questions_at_start(job)
        self.stream = os.path.join(self.rdir, self.did + ".stream.jsonl")
        flags = os.O_WRONLY | os.O_CREAT | os.O_TRUNC | os.O_NOFOLLOW
        with open(prompt_path, "rb") as pin, \
                os.fdopen(os.open(self.stream, flags, 0o600), "wb") as sout, \
                os.fdopen(os.open(os.path.join(self.rdir, self.did + ".stderr.log"), flags, 0o600), "wb") as serr:
            self.proc = subprocess.Popen(cmd, stdin=pin, stdout=sout, stderr=serr, cwd=job["worktree"], env=env,
                                         start_new_session=True)
        self.pgid = self.proc.pid
        # A null child_start leaves the engine unable to tell this group from
        # a new one, so it never kills it: ps is asked again before that.
        child_start = None
        for _ in range(3):
            child_start = lstart(self.proc.pid)
            if child_start or self.proc.poll() is not None:
                break
            time.sleep(0.2)
        with jobs.job_lock(self.paths, self.n):
            self.write_lease(child_pid=self.proc.pid, child_pgid=self.pgid, child_start=child_start,
                             heartbeat_at=_utc())
        timed_out = self.watch(self.proc, self.pgid, timeout, heartbeat, stage)
        self.finish(timed_out)

    def questions_at_start(self, job):
        """The ids in the clone's question store before claude starts, into
        the directive as questions_at_start (null when the store cannot be
        read, so the post-stage check counts every question as the run's),
        under the job lock (plan 1c B13 contract)."""
        ids = fquestions.store_ids(self.paths, job)
        with jobs.job_lock(self.paths, self.n):
            path = _directive_path(self.paths, self.n, self.did)
            directive = _read_json_or_raise(path)
            directive["questions_at_start"] = ids
            _write_checked(path, directive, None)
        self.directive["questions_at_start"] = ids

    def run_judge(self):
        """The intake judge (plan B11 step 2): bin/flow-judge.sh --judge
        intake with the directive's model and timeout, in an environment
        built from nothing (judge_env), its stdin intake_stdin(issue.md, fact
        sheet), its stdout kept as results/<id>.reply.json. The launcher's
        own limit is the timeout plus JUDGE_MARGIN_SECONDS, so flow-judge.sh's
        timeout(1) fires first and this one only catches a hung
        flow-judge.sh."""
        directive, job = self.directive, self.job
        heartbeat = jobs.setting("flow.factory.heartbeatSeconds")
        heartbeat = heartbeat if isinstance(heartbeat, int) and not isinstance(heartbeat, bool) and heartbeat > 0 \
            else 60
        timeout = directive.get("timeout_seconds") or _judge_timeout()
        try:
            issue_md = _read_with_no_follow(issue_md_path(self.paths, self.n))
        except (JournalAtomicError, UnicodeDecodeError) as e:
            raise Refused(f"issue_md_unreadable directive={self.did} {e}")
        stdin = intake.intake_stdin(issue_md, intake.fact_sheet(job))
        env = judge_env(dict(os.environ), record_interpreter=self.interpreter)
        cmd = [os.path.join(ff.BIN_DIR, "flow-judge.sh"), "--judge", "intake", "--model", directive["model"],
               "--timeout-seconds", str(timeout)]
        _real_dir(self.rdir)
        prompt_path = os.path.join(self.rdir, self.did + ".prompt.md")
        flags = os.O_WRONLY | os.O_CREAT | os.O_TRUNC | os.O_NOFOLLOW
        with os.fdopen(os.open(prompt_path, flags, 0o600), "wb") as f:
            f.write(stdin)
        self.stream = os.path.join(self.rdir, self.did + ".reply.json")
        with open(prompt_path, "rb") as pin, \
                os.fdopen(os.open(self.stream, flags, 0o600), "wb") as sout, \
                os.fdopen(os.open(os.path.join(self.rdir, self.did + ".stderr.log"), flags, 0o600), "wb") as serr:
            self.proc = subprocess.Popen(cmd, stdin=pin, stdout=sout, stderr=serr, cwd=self.paths.main, env=env,
                                         start_new_session=True)
        self.pgid = self.proc.pid
        child_start = None
        for _ in range(3):
            child_start = lstart(self.proc.pid)
            if child_start or self.proc.poll() is not None:
                break
            time.sleep(0.2)
        with jobs.job_lock(self.paths, self.n):
            self.write_lease(child_pid=self.proc.pid, child_pgid=self.pgid, child_start=child_start,
                             heartbeat_at=_utc())
        timed_out = self.watch(self.proc, self.pgid, timeout + JUDGE_MARGIN_SECONDS, heartbeat, "intake")
        self.finish(timed_out)

    def run_prepare(self, record):
        """The prepare directive (plan 1c B7), run in this process by
        _flow_factory_prepare.run_prepare while a thread renews the lease's
        heartbeat every heartbeatSeconds; then its result, written as a
        judge's is: outcome completed with event stage_succeeded and
        `prepared`, or outcome error with event stage_failed, the kind in
        terminal_reason and its words in `detail`; nothing charged."""
        heartbeat = jobs.setting("flow.factory.heartbeatSeconds")
        heartbeat = heartbeat if isinstance(heartbeat, int) and not isinstance(heartbeat, bool) and heartbeat > 0 \
            else 60
        stop = threading.Event()

        def beats():
            while not stop.wait(heartbeat):
                with self.mutex:
                    self.beat()

        import contextlib

        @contextlib.contextmanager
        def lock():
            with self.mutex, jobs.job_lock(self.paths, self.n):
                yield

        def child(pid):
            # Each bootstrap command's runner group, named in the lease as a
            # worker's claude is, so a kill of the lease (a cancel, a row
            # that leaves prepare, an expiry) reaches the command too.
            start = lstart(pid) if pid else None
            try:
                with lock():
                    self.write_lease(child_pid=pid, child_pgid=pid, child_start=start, heartbeat_at=_utc())
            except Refused as r:
                self.log(f"lease child not written: {r}")

        beater = threading.Thread(target=beats, daemon=True)
        beater.start()
        try:
            out = fprepare.run_prepare(self.paths, self.job, self.directive, record, lock=lock, on_child=child)
        finally:
            stop.set()
            beater.join(timeout=HEARTBEAT_LOCK_SECONDS + 5)
        failed = out["outcome"] != "completed"
        event = "stage_failed" if failed else "stage_succeeded"
        result = {"directive": self.did, "outcome": out["outcome"], "written_at": _utc(), "event": event,
                  "session_id": None, "num_turns": None, "api_error_status": None, "is_error": None,
                  "permission_denials": None, "terminal_reason": out["terminal_reason"], "charged_usd": None,
                  "charge_basis": None, "total_cost_usd": None, "since_last_usd": None}
        if failed:
            result["detail"] = out["detail"] or out["terminal_reason"]
        else:
            result["prepared"] = out["prepared"]
        self.log(f"prepare {out['outcome']} {out['terminal_reason'] or ''} {out['detail'] or ''}".rstrip())
        none = {"charged_usd": None, "basis": None, "total_cost_usd": None, "since_last_usd": None}
        self.apply(result, none, None, None, event, out["outcome"])
        self.applied = True

    def run_gate(self, record):
        """The gate directive (design-step E-09), run in this process by
        _flow_factory_gate.gate_run while a thread renews the lease's
        heartbeat every heartbeatSeconds until the run deadline plus one
        heartbeatSeconds, and no longer: a launcher stuck past it loses its
        lease, and next's liveness check revokes it and kills its group. The
        result is written as prepare's: outcome completed with event
        stage_succeeded and the record in gate (and the reason in detail when
        the settings could not be read), or outcome error with event
        stage_failed, the first word of the detail in terminal_reason;
        nothing charged."""
        heartbeat = jobs.setting("flow.factory.heartbeatSeconds")
        heartbeat = heartbeat if isinstance(heartbeat, int) and not isinstance(heartbeat, bool) and heartbeat > 0 \
            else 60
        limit = self.directive.get("timeout_seconds")
        if not _positive_int(limit):
            raise Refused(f"directive_unknown directive={self.did}")
        deadline = time.monotonic() + limit
        stop = threading.Event()

        def beats():
            while not stop.wait(heartbeat):
                if time.monotonic() > deadline + heartbeat:
                    self.log("heartbeat stopped: the gate's run deadline has passed")
                    return
                with self.mutex:
                    self.beat()

        import contextlib

        @contextlib.contextmanager
        def lock():
            with self.mutex, jobs.job_lock(self.paths, self.n):
                yield

        def child(pid):
            # The risk check's and each command's process group, named in the
            # lease as a worker's claude is, so a kill of the lease (a cancel,
            # a row that leaves gate, an expiry) reaches it too.
            start = lstart(pid) if pid else None
            try:
                with lock():
                    self.write_lease(child_pid=pid, child_pgid=pid, child_start=start, heartbeat_at=_utc())
            except Refused as r:
                self.log(f"lease child not written: {r}")

        beater = threading.Thread(target=beats, daemon=True)
        beater.start()
        try:
            out = fgate.gate_run(self.paths, self.job, record, deadline, lock=lock, on_child=child)
        finally:
            stop.set()
            beater.join(timeout=HEARTBEAT_LOCK_SECONDS + 5)
        failed = out["outcome"] != "completed"
        event = "stage_failed" if failed else "stage_succeeded"
        result = {"directive": self.did, "outcome": out["outcome"], "written_at": _utc(), "event": event,
                  "session_id": None, "num_turns": None, "api_error_status": None, "is_error": None,
                  "permission_denials": None, "terminal_reason": out["terminal_reason"], "charged_usd": None,
                  "charge_basis": None, "total_cost_usd": None, "since_last_usd": None}
        if out["detail"]:
            result["detail"] = out["detail"]
        if not failed:
            result["gate"] = out["gate"]
        self.log(f"gate {out['outcome']} {(out['gate'] or {}).get('result') or ''} {out['detail'] or ''}".rstrip())
        none = {"charged_usd": None, "basis": None, "total_cost_usd": None, "since_last_usd": None}
        self.apply(result, none, None, None, event, out["outcome"])
        self.applied = True

    def finish_judge(self, timed_out):
        """The judge's result (plan 5.3 "Judge reply"): map_result over its
        stdout; a judge_* reply is written as outcome completed, event null
        and the validated reply as judge, with a pending judge_* event; any
        other stdout (a timeout included) as outcome error (timeout when the
        launcher's own limit fired), event stage_failed, no judge, with a
        pending stage_failed. The cost is the reply's total_cost_usd
        whenever it is a number, a malformed reply's included; a reply with
        no cost charges nothing. The judge has no session to resume, so none
        is recorded. Applied in this process whether or not the recorded
        interpreter is still there: the engine's shell report path cannot
        carry a judge reply."""
        try:
            with open(self.stream, "rb") as f:
                out = f.read(JUDGE_REPLY_LIMIT + 1)
        except OSError:
            out = b""
        if len(out) > JUDGE_REPLY_LIMIT:
            out = b""
        event, judge = intake.map_result(out) if not timed_out else (intake.FAILED, None)
        env = intake.reply_envelope(out) or {}
        cost = ff.cost_number(env.get("total_cost_usd"))
        charged = jobs.usd(cost) if cost is not None else None
        charge = {"charged_usd": charged, "basis": "first_total" if charged is not None else None,
                  "total_cost_usd": charged, "since_last_usd": None}

        def typed(key, kinds):
            v = env.get(key)
            return v if isinstance(v, kinds) and not (kinds is not bool and isinstance(v, bool)) else None

        failed = judge is None
        outcome = ("timeout" if timed_out else "error") if failed else "completed"
        record = {"directive": self.did, "outcome": outcome, "written_at": _utc(),
                  "event": "stage_failed" if failed else None, "session_id": None,
                  "num_turns": typed("num_turns", int), "api_error_status": None,
                  "is_error": typed("is_error", bool), "permission_denials": typed("permission_denials", list),
                  "terminal_reason": typed("terminal_reason", str), "charged_usd": _num(charged),
                  "charge_basis": charge["basis"], "total_cost_usd": _num(charged), "since_last_usd": None}
        if record["num_turns"] is not None and record["num_turns"] < 0:
            record["num_turns"] = None
        if not failed:
            record["judge"] = judge
        self.apply(record, charge, None, None, event, outcome)
        self.applied = True

    def watch(self, proc, pgid, timeout, heartbeat, stage):
        """Wait until proc has ended and its whole process group pgid is
        gone, renewing the heartbeat; at the timeout send SIGTERM to the
        group, then SIGKILL 30 s later. Returns whether the timeout fired.
        The worker launch and the intake judge pass self.proc and self.pgid,
        the verdict step its judge's own (design-step D-28 (c))."""
        began = time.monotonic()
        next_beat = began + heartbeat
        term_at = kill_at = None
        # The stage timeout is suspended while a hold of this directive is
        # held, for askHoldSeconds at most (plan 1c B13 step 3): the time
        # spent held is added to the deadline. Never for the verdict judge.
        cap = jobs.ask_hold_seconds() if self.directive.get("kind") == "worker" and stage != "verdict" else 0
        suspended, last, held, next_hold = 0.0, began, False, began
        while True:
            proc.poll()
            if proc.returncode is not None and not self.group_alive(pgid):
                break
            now = time.monotonic()
            if cap and now >= next_hold:
                held = self.hold_held()
                next_hold = now + 1
            if held and term_at is None:
                suspended = min(float(cap), suspended + (now - last))
            last = now
            if term_at is None and now >= began + timeout + suspended:
                self.log(f"stage timeout after {timeout} s: SIGTERM to group {pgid}")
                self.signal_group(pgid, signal.SIGTERM)
                term_at = now
            if term_at is not None and kill_at is None and now >= term_at + KILL_AFTER_SECONDS:
                self.log(f"group {pgid} still there {KILL_AFTER_SECONDS} s after SIGTERM: SIGKILL")
                self.signal_group(pgid, signal.SIGKILL)
                kill_at = now
            if kill_at is not None and now >= kill_at + GONE_AFTER_KILL_SECONDS:
                self.log(f"group {pgid} still there {GONE_AFTER_KILL_SECONDS} s after SIGKILL; reporting")
                break
            if now >= next_beat:
                self.beat()
                next_beat = time.monotonic() + heartbeat
            time.sleep(POLL_SECONDS)
        if proc.returncode is None:
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                pass
        return term_at is not None

    def hold_held(self):
        try:
            return fquestions.held_for(self.paths, self.job_key, self.n, self.did)
        except (OSError, ValueError):
            return False

    def question_rules(self, outcome, event):
        """(outcome, event, detail) after the question rules, under the job
        lock (plan 1c B13 contract). First worker_parked: when the io poll
        record's last line printed PARK, its qid is checked with the scan's
        reader (validate_hint; a qid that fails keeps today's mapping and the
        detail names question_store_refused), its hold record written when
        it has none, and when one of await's PARK conditions holds now from
        engine-readable state (the hold, the heartbeat record, held_since,
        the engine's count plus the lines past poll_bytes) the hold is parked
        and the event is worker_parked. Then, for stage_succeeded only, the
        post-stage check: a Blocking: yes question the run stored with no
        engine answer, a hold still held with none, or a store that cannot be
        read fails the stage (outcome error, question_unanswered or
        question_store_unreadable)."""
        detail = None
        with jobs.job_lock(self.paths, self.n):
            job = jobs.read_job(self.paths, self.n)
            if not isinstance(job, dict):
                raise Refused(f"job_unreadable job=issue-{self.n}")
            qid = fquestions.hint_qid(job)
            if qid and (fquestions.hold_of(self.paths, job.get("key"), qid) or {}).get("hold") == "answered":
                # The engine answered it (rows 67c, 44): the PARK line is an
                # earlier run's, as when a run resumed after a park reads
                # the answer from the store and never calls await (plan 1c
                # B14), so it is no hint.
                qid = None
            if qid:
                q, why = fquestions.validate_hint(self.paths, job, qid)
                if q is None:
                    detail = f"question_store_refused qid={qid} reason={why}"
                else:
                    rec = fquestions.hold_of(self.paths, job["key"], qid) or fquestions.write_raised(
                        self.paths, job, q, directive=self.did, stage=self.directive["stage"])
                    heartbeat = os.path.lexists(os.path.join(self.paths.fdir, "executors", "interactive.json"))
                    if fquestions.park_due(rec, heartbeat, fquestions.launcher_polls(job, rec)):
                        if rec.get("hold") != "parked":
                            fquestions.set_hold(self.paths, job, qid, hold="parked")
                        self.park_qid = qid
                        self.log(f"worker_parked qid={qid}")
                        return outcome, "worker_parked", None
            if event == "stage_succeeded":
                bad, why = fquestions.unanswered(self.paths, job, self.directive.get("questions_at_start"))
                if why:
                    return "error", "stage_failed", why if why.startswith("question_") \
                        else f"question_store_unreadable ({why})"
                if bad:
                    return "error", "stage_failed", "question_unanswered " + " ".join("qid=" + x for x in bad)
        return outcome, event, detail

    # The post-stage checks (phase 1d, design-step D-13, D-28) -----------
    def post_stage(self, outcome, event, detail):
        """Steps (0)-(5) (stage_checks) and, for a build, step (6)
        (verdict_step), each wrapped so any exception fails the stage with
        `stage_checks_failed <type>`. Their outcome is kept in self.checked,
        so a finish that fail_closed enters again runs neither again."""
        if self.checked is not None:
            c = self.checked
            return c["outcome"], c["event"], c["detail"]
        try:
            outcome, event, d = self.stage_checks(outcome, event)
        except Exception as e:  # noqa: BLE001 - any failure fails the check closed
            self.log(f"stage checks failed: {type(e).__name__}: {e}")
            outcome, event, d = "error", "stage_failed", f"stage_checks_failed {type(e).__name__}"
        detail = d or detail
        if event == "stage_succeeded" and self.directive["stage"] == "build" and not self.scratch:
            try:
                outcome, event, d = self.verdict_step(outcome, event)
            except Exception as e:  # noqa: BLE001 - any failure fails the check closed
                self.log(f"verdict step failed: {type(e).__name__}: {e}\n" + traceback.format_exc())
                outcome, event, d = "error", "stage_failed", f"stage_checks_failed {type(e).__name__}"
                if self.verdict is not None:
                    self.verdict["detail"] = d
            detail = d or detail
        head = None
        if event == "stage_succeeded" and not self.scratch:
            try:
                head, d = self.head_step()
            except Exception as e:  # noqa: BLE001 - any failure fails the check closed
                self.log(f"head step failed: {type(e).__name__}: {e}")
                head, d = None, f"stage_checks_failed {type(e).__name__}"
            if d:
                outcome, event, detail = "error", "stage_failed", d
                if self.verdict is not None:
                    self.verdict["detail"] = d
        if event == "stage_succeeded":
            _unlink_quiet(stage_feedback_path(self.paths, self.n))
        self.checked = {"outcome": outcome, "event": event, "detail": detail, "head": head}
        return outcome, event, detail

    def head_step(self):
        """The stage result's head (design-step E-12): the clone's HEAD,
        copied into the main checkout under the job lock after the stage
        checks and, for a build, the verdict step. It must be C, the commit
        the checks ended on (finalize's commit, or the head they started
        on), or, for a build that passed, the verdict commit, whose only
        parent must be C. (head, None), or (None, the failure detail)."""
        c, job = self.stage_c, self.stage_job
        if c is None or job is None:
            return None, "stage_checks_failed head_after_checks"
        head = copied_head(self.paths, self.n, job, lock=lambda: jobs.job_lock(self.paths, self.n))
        want = c
        if self.verdict is not None and self.verdict.get("overall") == "PASS":
            want = self.verdict.get("commit")
            if not want or main_parents(self.paths, want) != [c]:
                return None, "stage_checks_failed head_after_checks"
        if head != want:
            return None, "stage_checks_failed head_after_checks"
        return head, None

    def stage_checks(self, outcome, event):
        """Steps (0)-(5) of design-step D-13, under the job lock: (0) the
        branch, (1) the committed paths of spec and open_pr and, for every
        stage, no attribution line in the worker's commits, (2) the index
        flags, (3) the finalize commit, (4) the clean tree and the ignored
        config-loading files, (5) the stage's outputs (skipped by the probe
        scratch directive). (outcome, event, detail)."""
        with jobs.job_lock(self.paths, self.n):
            job = jobs.read_job(self.paths, self.n)
            if not isinstance(job, dict):
                raise Refused(f"job_unreadable job=issue-{self.n}")
            why = self._stage_checks_locked(job)
        if why:
            return "error", "stage_failed", why
        return outcome, event, None

    def _clone(self, job):
        return job["worktree"], os.path.join(_job_dir(self.paths, self.n), "clone-config")

    def _empty_hooks(self):
        """J/empty-hooks, an empty folder (made when missing); one that holds
        anything is refused."""
        d = os.path.join(_job_dir(self.paths, self.n), "empty-hooks")
        _real_dir(d)
        if os.listdir(d):
            raise Refused(f"empty_hooks_not_empty path={d}")
        return d

    def _branch_problem(self, job, clone, copy_dir):
        """None when `git symbolic-ref -q HEAD` names the job branch; else
        the HEAD git names, or detached."""
        rc, out, err = fgit.git(self.paths.fdir, ["symbolic-ref", "-q", "HEAD"], clone, clone=clone, copy_dir=copy_dir)
        if rc == 1:
            return "detached"
        if rc != 0:
            raise fgit.GitFailed(f"git symbolic-ref {ff.exit_text(rc, ff.first_text(err))}")
        ref = out.strip()
        return None if ref == f"refs/heads/{job.get('branch')}" else ref

    def _stage_checks_locked(self, job):
        F, n, stage = self.paths.fdir, self.n, self.directive["stage"]
        clone, copy_dir = self._clone(job)
        goal_id = job.get("goal_id")
        self.scratch = job.get("probe_scratch") is True and self.did == ff.SCRATCH_DIRECTIVE
        self.stage_c = None
        moved = self._branch_problem(job, clone, copy_dir)
        if moved:
            return f"branch_moved {moved}"
        # H0: the clone's HEAD copied into the main checkout, for every stage
        # (design-step E-02, E-12). The job lock is held here and is not
        # re-entrant, so the copy takes none of its own.
        h0 = copied_head(self.paths, n, job)
        if stage in ("spec", "open_pr"):
            start = read_stage_start(self.paths, n, stage)
            if start is None:
                return "stage_start_head_missing"
            allowed = fgit.allowed_paths(F, n, goal_id, stage)
            bad = [p for p in fgit.committed_paths(F, self.paths.main, start, h0) if not fgit.is_allowed(p, allowed)]
            if bad:
                return "stage_committed " + " ".join(bad)
        # The worker's commits in this stage (from the stage's start head to
        # HEAD before the finalize commit, less the commits origin held at
        # that start) carry no attribution line.
        start = read_stage_start(self.paths, n, stage)
        if start is None:
            return "stage_start_head_missing"
        found = fgit.attribution_commits(F, clone, copy_dir, start, read_stage_exclude(self.paths, n, stage))
        if found:
            # A relaunch keeps the start head; the next launch names these
            # commits in in/stage-feedback.md (write_stage_feedback), and the
            # worker rewrites them.
            return "commit_attribution " + " ".join(sha[:12] for sha in found)
        flagged = fgit.index_flagged(F, clone, copy_dir)
        if flagged:
            return "index_flags " + " ".join(flagged)
        gitconfig = os.path.join(jobs.gh_dir(job["io_dir"]), "gitconfig")
        done = fgit.finalize(F, clone, copy_dir, n, goal_id, stage, self._empty_hooks(), gitconfig)
        if done[0] == "dirty":
            return done[2]
        if done[0] == "failed":
            return f"finalize_failed {done[1]}"
        c = done[1] or h0
        if done[1]:
            # The commit finalize made must sit right on H0: a commit made
            # between the H0 read and finalize would otherwise be under C.
            if copied_head(self.paths, n, job) != c or main_parents(self.paths, c) != [h0]:
                return "stage_checks_failed head_after_checks"
        self.stage_c, self.stage_job = c, job
        left = fgit.dirty_paths(F, clone, copy_dir, n, goal_id, stage, bounded=False)
        if left:
            return fgit.dirty_detail(F, n, left)
        env, tmp = _built_index_env(F, clone, copy_dir)
        try:
            written = ignored_config_loading(self.paths, n, clone, copy_dir, env)
        finally:
            shutil.rmtree(tmp, ignore_errors=True)
        if written:
            return "config_path_written " + " ".join(written)
        if self.scratch:
            return None
        try:
            return self._outputs(job, stage, clone, copy_dir)
        except Refused as r:
            return str(r)

    def _journal_at(self, job, clone, copy_dir, commit):
        return fspec.read_journal(self.paths.fdir, clone, copy_dir, commit, self.n)

    def _sections_problem(self, job, text, path, present):
        secs = fspec.sections(text, job["key"])
        for h in fspec.HEADINGS:
            if secs[h] is None:
                return f"spec_marker_missing section={h}" + ("" if present else f" journal={path}")
        return None

    def _needs_approval(self, job):
        """spec_change_needs_approval's condition on the job (design-step
        D-18): spec_risk.effective high, specApproval all, or spec_approval
        set."""
        risk = job.get("spec_risk") if isinstance(job.get("spec_risk"), dict) else {}
        return risk.get("effective") == "high" or jobs.setting("flow.factory.specApproval") == "all" \
            or bool(job.get("spec_approval"))

    def _notice_problem(self, job, text, path, criteria_forms):
        """spec_too_long or notice_unstable when the spec-approval notice for
        text does not fit the outbox (design-step D-07 step 7, D-19), for
        each criteria commit in criteria_forms (None: no judged-criteria
        line)."""
        k = int(job.get("spec_round") or 0) + 1
        h = fspec.text_hash(text, job["key"])
        for cc in criteria_forms:
            body = fspec.notice_body(job, fspec.spec_text(text, job["key"]), h, k, criteria_commit=cc, spec_file=path)
            if not fspec.notice_fits(body):
                return "spec_too_long"
        return None

    def _evidence(self, out, name, cap, prefix, check):
        """A build's evidence file (design-step D-28): read without
        following a link, copied to J/verdict/<did>/; the failure detail or
        None."""
        try:
            data = jobs.read_worker_file(os.path.join(out, name), cap)
        except Refused as r:
            why = str(r).rsplit("reason=", 1)[-1] if "reason=" in str(r) else str(r)
            return f"{prefix}_missing" if why == "missing" else f"{prefix}_invalid {why}"
        try:
            text = data.decode("utf-8")
        except UnicodeDecodeError:
            return f"{prefix}_invalid not_utf8"
        why = check(text)
        if why:
            return f"{prefix}_invalid {why}"
        vdir = verdict_dir(self.paths, self.n, self.did)
        os.makedirs(verdict_dir(self.paths, self.n), 0o700, exist_ok=True)
        _real_dir(vdir)
        _atomic_write(os.path.join(vdir, "bundle.md" if prefix == "verdict_bundle" else "holdout.md"), text)
        return None

    def _outputs(self, job, stage, clone, copy_dir):
        """Step (5): the stage's required outputs (design-step D-13), the
        failure detail or None."""
        F, n = self.paths.fdir, self.n
        out = os.path.join(job["io_dir"], "out")
        key = job["key"]
        if stage == "spec":
            path, text, present = self._journal_at(job, clone, copy_dir, "HEAD")
            why = self._sections_problem(job, text, path, present)
            if why:
                return why
            if fspec.open_items(text, key) < 1:
                return "criteria_missing"
            files = fspec.read_files_txt(os.path.join(out, "files.txt"))
            if not any(line.strip() for line in fspec.sections(text, key)["## Design"].split("\n")):
                return "design_empty"
            why = self._notice_problem(job, text, path, (None,))
            if why:
                return why
            return self._risk_check(job, files)
        if stage == "build":
            return self._build_outputs(job, clone, copy_dir, out)
        if stage == "open_pr":
            check_pr_md(self.paths, job, self.did, os.path.join(out, "pr.md"))
            if not job.get("spec_hash"):
                return "spec_hash_unrecorded"
            _, text, _ = self._journal_at(job, clone, copy_dir, "HEAD")
            if fspec.text_hash(text, key) != job["spec_hash"]:
                return "spec_changed_in_open_pr"
            return None
        if stage in ("review", "rework"):
            check_review_out(self.paths, job, self.did)
        if stage in ("review", "rework", "resolve") and self._needs_approval(job):
            path, text, _ = self._journal_at(job, clone, copy_dir, "HEAD")
            if fspec.text_hash(text, key) != job.get("spec_hash"):
                return self._notice_problem(job, text, path, (None,))
        return None

    def _build_outputs(self, job, clone, copy_dir, out):
        F, n, key = self.paths.fdir, self.n, job["key"]
        goal_id = job.get("goal_id")
        if not job.get("goal_freeze"):
            start = read_stage_start(self.paths, n, "build")
            if start is None:
                return "stage_start_head_missing"
            allowed = fgit.allowed_paths(F, n, goal_id, "build")
            head = copied_head(self.paths, n, job)
            if not [p for p in fgit.committed_paths(F, self.paths.main, start, head)
                    if not fgit.is_allowed(p, allowed)]:
                return "build_no_commits"
        gpath = fgit.goal_path(F, goal_id)
        if not gpath:
            return "goal_not_active missing"
        data, present = fspec.read_blob(F, clone, copy_dir, "HEAD", gpath, GOAL_CAP)
        if not present:
            return "goal_not_active missing"
        try:
            goal = yaml.safe_load(data.decode("utf-8"))
        except (UnicodeDecodeError, yaml.YAMLError):
            return "goal_not_active unreadable"
        life = goal.get("lifecycle") if isinstance(goal, dict) else None
        status = life.get("status") if isinstance(life, dict) else None
        if status != "active":
            return f"goal_not_active {status if isinstance(status, str) else 'unreadable'}"
        scope = goal.get("scope") if isinstance(goal.get("scope"), dict) else {}
        if scope.get("branch") != job.get("branch"):
            return "goal_branch_mismatch"
        head = fgit._must(F, ["rev-parse", "--verify", "-q", "HEAD^{commit}"], clone, copy_dir).strip()
        self.goal_read = {"bytes": data, "head": head, "path": gpath, "dict": goal}
        path, text, present = self._journal_at(job, clone, copy_dir, "HEAD")
        why = self._sections_problem(job, text, path, present)
        if why:
            return why
        why = self._evidence(out, "verdict-bundle.md", BUNDLE_CAP, "verdict_bundle",
                             lambda t: None if any(x.startswith("## Criterion ") for x in t.split("\n"))
                             else "no_criterion")
        if why:
            return why
        why = self._evidence(out, "verdict-holdout.md", HOLDOUT_CAP, "verdict_holdout",
                             lambda t: None if t.strip() else "empty")
        if why:
            return why
        if self._needs_approval(job) and fspec.text_hash(text, key) != job.get("spec_hash"):
            return self._notice_problem(job, text, path, (None, "0" * 12))
        return None

    def _risk_check(self, job, files):
        """The spec stage's risk check (design-step D-17): the engine's copy
        J/spec/files.txt, then flow-risk-check.sh --files-from it
        --settings-ref refs/remotes/origin/<base>, cwd the main checkout,
        written to J/spec/risk.json; the failure detail or None."""
        sdir = os.path.join(_job_dir(self.paths, self.n), "spec")
        _real_dir(sdir)
        listed = os.path.join(sdir, "files.txt")
        _atomic_write(listed, "".join(f + "\n" for f in files))
        risk_json = os.path.join(sdir, "risk.json")
        _unlink_quiet(risk_json)
        env = {k: v for k, v in os.environ.items() if k not in ("FLOW_TIER_DIR", "FLOW_TIER_CALL")}
        p = subprocess.run([os.path.join(ff.BIN_DIR, "flow-risk-check.sh"), "--files-from", listed,
                            "--settings-ref", f"refs/remotes/origin/{job.get('base') or ''}"],
                           cwd=self.paths.main, env=env, stdin=subprocess.DEVNULL, capture_output=True, text=True,
                           timeout=RISK_CHECK_SECONDS, check=False)
        if p.returncode != 0:
            return f"risk_check_failed exit={p.returncode}"
        risk = None
        for line in p.stdout.splitlines():
            if line.startswith("RISK="):
                risk = line[5:].strip()
        if risk not in ("high", "normal", "unknown"):
            return "risk_check_failed no_risk_line"
        intake = job.get("intake") if isinstance(job.get("intake"), dict) else {}
        _atomic_write(risk_json, json.dumps({"check": risk, "intake": intake.get("risk")}) + "\n")
        return None

    # The verdict step (design-step D-28) ----------------------------------
    def verdict_step(self, outcome, event):
        """Step (6) of design-step D-13 for a build: judge the build with
        bin/flow-judge.sh --judge verdict on the criteria at job.spec_commit
        and the worker's evidence files, and on PASS alone commit the goal's
        move to achieved. (outcome, event, detail); self.verdict holds the
        result's verdict object."""
        self.verdict = {"overall": "unavailable", "detail": "", "charged_usd": None, "criteria_changed": False,
                        "criteria_commit": None, "judged_head": None, "commit": None, "goal_sha256": None}
        overall, why = self._judge()
        v = self.verdict
        if overall == "PASS":
            # why is the verdict record's failure, None when it committed.
            if why is None:
                v["overall"] = "PASS"
                _unlink_quiet(feedback_path(self.paths, self.n))
                return outcome, event, None
            # The judge said PASS; the record or the branch move failed, so
            # nothing is committed and the stage fails.
            v["overall"] = "PASS"
            v["detail"] = why
            return "error", "stage_failed", why
        if overall in ("FAIL", "NEEDS-HUMAN-REVIEW"):
            v["overall"] = overall
            v["detail"] = f"goal_not_achieved verdict={overall}"
            return "error", "stage_failed", v["detail"]
        v["detail"] = why
        return "error", "stage_failed", why

    def _judge(self):
        """Steps (a)-(e), and (f) for a PASS under the same job lock as (e):
        ("PASS", None) when the verdict commit was made, ("PASS", the record's
        failure detail) when it was not, (FAIL or NEEDS-HUMAN-REVIEW, None)
        for those replies on a clone that did not move, else (None, the
        failure detail)."""
        v = self.verdict
        F, n, did = self.paths.fdir, self.n, self.did
        with jobs.job_lock(self.paths, self.n):
            job = jobs.read_job(self.paths, n)
            clone, copy_dir = self._clone(job)
            head = fgit._must(F, ["rev-parse", "--verify", "-q", "HEAD^{commit}"], clone, copy_dir).strip()
            if head != (self.goal_read or {}).get("head"):
                return None, "verdict_head_moved"
            v["judged_head"] = head
            sh, sc = job.get("spec_hash"), job.get("spec_commit")
            if not sh or not sc:
                return None, "spec_hash_unrecorded"
            v["criteria_commit"] = sc
            _, text, _ = self._journal_at(job, clone, copy_dir, sc)
            if fspec.text_hash(text, job["key"]) != sh:
                return None, "verdict_spec_mismatch"
            lines = fspec.criteria_lines(text, job["key"])
            if not lines:
                return None, "verdict_no_criteria"
            _, at_head, _ = self._journal_at(job, clone, copy_dir, head)
            v["criteria_changed"] = fspec.criteria_items(text, job["key"]) != fspec.criteria_items(at_head, job["key"])
            vdir = verdict_dir(self.paths, n, did)
            criteria = os.path.join(vdir, "criteria.md")
            _atomic_write(criteria, "\n".join(lines) + "\n")
        try:
            prompt = evbundle.assemble_verdict_input(criteria, os.path.join(vdir, "bundle.md"),
                                                     os.path.join(vdir, "holdout.md"))
        except Exception as e:  # noqa: BLE001 - the assembler's refusal is a reason, not a crash
            self.log(f"verdict input refused: {type(e).__name__}: {e}")
            return None, "goal_not_achieved verdict=unavailable reason=input_refused"
        _real_dir(self.rdir)
        prompt_path = os.path.join(self.rdir, did + ".verdict-prompt.md")
        reply_path = os.path.join(self.rdir, did + ".verdict.json")
        flags = os.O_WRONLY | os.O_CREAT | os.O_TRUNC | os.O_NOFOLLOW
        with os.fdopen(os.open(prompt_path, flags, 0o600), "w", encoding="utf-8") as f:
            f.write(prompt)
        heartbeat = jobs.setting("flow.factory.heartbeatSeconds")
        heartbeat = heartbeat if isinstance(heartbeat, int) and not isinstance(heartbeat, bool) and heartbeat > 0 \
            else 60
        env = judge_env(dict(os.environ), record_interpreter=self.interpreter)
        try:
            with open(prompt_path, "rb") as pin, \
                    os.fdopen(os.open(reply_path, flags, 0o600), "wb") as sout, \
                    os.fdopen(os.open(os.path.join(self.rdir, did + ".verdict-stderr.log"), flags, 0o600),
                              "wb") as serr:
                self.verdict_proc = subprocess.Popen([os.path.join(ff.BIN_DIR, "flow-judge.sh"), "--judge", "verdict"],
                                                     stdin=pin, stdout=sout, stderr=serr, cwd=self.paths.main,
                                                     env=env, start_new_session=True)
            self.verdict_pgid = self.verdict_proc.pid
            child_start = None
            for _ in range(3):
                child_start = lstart(self.verdict_proc.pid)
                if child_start or self.verdict_proc.poll() is not None:
                    break
                time.sleep(0.2)
            with jobs.job_lock(self.paths, self.n):
                self.write_lease(child_pid=self.verdict_proc.pid, child_pgid=self.verdict_pgid,
                                 child_start=child_start, heartbeat_at=_utc())
            timed_out = self.watch(self.verdict_proc, self.verdict_pgid, 600 + JUDGE_MARGIN_SECONDS, heartbeat,
                                   "verdict")
        finally:
            if self.verdict_pgid is not None and self.group_alive(self.verdict_pgid):
                self.signal_group(self.verdict_pgid, signal.SIGKILL)
        overall, why = self._reply(reply_path, timed_out, len(lines))
        if overall is None:
            return None, why
        with jobs.job_lock(self.paths, self.n):
            job = jobs.read_job(self.paths, n)
            clone, copy_dir = self._clone(job)
            moved = self._branch_problem(job, clone, copy_dir)
            now = fgit._must(F, ["rev-parse", "--verify", "-q", "HEAD^{commit}"], clone, copy_dir).strip()
            left = fgit.dirty_paths(F, clone, copy_dir, n, job.get("goal_id"), "verdict", bounded=False)
            if moved or now != head or left:
                if not moved and now == head:
                    restore = [p for p in (fgit.goal_path(F, job.get("goal_id")), fgit.journal_path(F, n)) if p]
                    fgit._must(F, ["checkout", "HEAD", "--"] + restore, clone, copy_dir,
                               {"GIT_LITERAL_PATHSPECS": "1"})
                return None, "verdict_head_moved"
            if overall == "PASS":
                # Step (f) runs still under the job lock step (e) took
                # (design-step D-28), so nothing the engine runs can move the
                # clone between the check and the commit.
                try:
                    return "PASS", self._record_verdict(job)
                except (fgit.GitFailed, fgit.GitTimedOut) as e:
                    return "PASS", f"verdict_record_failed {e}"
        self._feedback(reply_path)
        return overall, None

    def _reply(self, reply_path, timed_out, k):
        """Step (d), the reply rules: (overall, None) or (None, detail)."""
        def unavailable(reason):
            return None, f"goal_not_achieved verdict=unavailable reason={reason}"
        try:
            with open(reply_path, "rb") as f:
                raw = f.read(JUDGE_REPLY_LIMIT + 1)
        except OSError:
            raw = b""
        try:
            obj = json.loads(raw.decode("utf-8")) if len(raw) <= JUDGE_REPLY_LIMIT else None
        except (UnicodeDecodeError, ValueError):
            obj = None
        if isinstance(obj, dict):
            cost = ff.cost_number(obj.get("total_cost_usd"))
            if cost is not None:
                self.verdict["charged_usd"] = _num(jobs.usd(cost))
        if timed_out:
            return unavailable("launcher_timeout")
        rc = self.verdict_proc.returncode if self.verdict_proc is not None else None
        if rc != 0:
            return unavailable(f"exit={rc}")
        if len(raw) > JUDGE_REPLY_LIMIT:
            return unavailable("reply_too_large")
        if not isinstance(obj, dict) or not isinstance(obj.get("result"), str):
            return unavailable("no_overall")
        if obj.get("is_error") is True:
            return unavailable("is_error")
        text = obj["result"]
        found = [m.group(1) for m in (VERDICT_OVERALL.match(line) for line in text.split("\n")) if m]
        if not found:
            return unavailable("no_overall")
        if len(found) > 1:
            return unavailable("reply_shape")
        if found[0] != "PASS":
            return found[0], None
        return ("PASS", None) if _table_passes(text, k) else unavailable("reply_shape")

    def _feedback(self, reply_path):
        """On FAIL or NEEDS-HUMAN-REVIEW: the judge's .result, cut at a line
        end to at most 65,536 bytes with a last line saying so, quoted in
        the engine's untrusted fence, to J/in-copies/verdict-feedback.md
        (design-step D-28, Feedback to the next attempt)."""
        try:
            with open(reply_path, "rb") as f:
                text = json.loads(f.read(JUDGE_REPLY_LIMIT).decode("utf-8")).get("result") or ""
        except (OSError, ValueError, UnicodeDecodeError, AttributeError):
            return
        data = text.encode("utf-8")
        lines = text.split("\n")
        if len(data) > FEEDBACK_CAP:
            keep, size = [], 0
            for line in lines:
                size += len(line.encode("utf-8")) + 1
                if size > FEEDBACK_CAP - 200:
                    break
                keep.append(line)
            lines = keep + ["(the reply was longer; it was cut here)"]
        body = "\n".join(ftext._fence("VERDICT_REPLY", ftext._quote("\n".join(lines)), prefix="UNTRUSTED_JUDGE"))
        copies = os.path.join(_job_dir(self.paths, self.n), "in-copies")
        _real_dir(copies)
        _atomic_write(os.path.join(copies, "verdict-feedback.md"), body + "\n")

    def _record_verdict(self, job):
        """Step (f), under the job lock: the goal record in J/verdict/<did>/rec/,
        the verdict commit built from objects, its read-back, pending.json,
        the branch move and the working tree's goal. None on success, else
        the failure detail; nothing in the clone moved unless the branch
        move succeeded."""
        v = self.verdict
        F, n, did = self.paths.fdir, self.n, self.did
        clone, copy_dir = self._clone(job)
        judged = v["judged_head"]
        gread = self.goal_read
        gpath = gread["path"]
        _, runtime = fgit._flow_dirs(F)
        vdir = verdict_dir(self.paths, n, did)
        rec = os.path.join(vdir, "rec")
        if os.path.lexists(rec):
            shutil.rmtree(rec) if os.path.isdir(rec) and not os.path.islink(rec) else os.unlink(rec)
        os.mkdir(rec, 0o700)
        rc, _, err = fgit.git(F, ["init", "-q", rec], vdir)
        if rc != 0:
            return f"verdict_record_failed {ff.first_text(err)}"
        jgoal = os.path.join(rec, gpath)
        os.makedirs(os.path.dirname(jgoal), 0o700, exist_ok=True)
        with open(jgoal, "wb") as f:
            f.write(gread["bytes"])
        fragment = {"lifecycle": {"status": "achieved", "last_evaluation": {
            "result": "pass", "reason": f"factory verdict judge {secrets.token_hex(16)}", "at": _utc()}}}
        frag = os.path.join(vdir, "lifecycle.json")
        _atomic_write(frag, json.dumps(fragment) + "\n")
        env = judge_env(dict(os.environ), record_interpreter=self.interpreter)
        env.update(fgit.git_env(F))
        env.update(GIT_DIR=os.path.join(rec, ".git"), GIT_WORK_TREE=rec, PYTHONSAFEPATH="1")
        env.pop("GIT_COMMON_DIR", None)
        env.pop("GIT_INDEX_FILE", None)
        proc = subprocess.Popen([os.path.join(ff.BIN_DIR, "flow-goal-record.sh"), "--update-lifecycle", "--goal-id",
                                 job["goal_id"], "--lifecycle-file", frag, "--from-status", "active", "--merge",
                                 "--runtime-dir", runtime], cwd=rec, env=env, stdin=subprocess.DEVNULL,
                                stdout=subprocess.PIPE, stderr=subprocess.PIPE, start_new_session=True)
        try:
            _, err = proc.communicate(timeout=GOAL_RECORD_SECONDS)
        except subprocess.TimeoutExpired:
            ff.kill_group(proc)
            proc.wait()
            return "verdict_record_failed timeout"
        finally:
            ff.kill_group(proc)
        if proc.returncode != 0:
            why = ff.first_text(err.decode("utf-8", "replace")) or ff.exit_text(proc.returncode)
            return f"verdict_record_failed {why}"
        try:
            with open(jgoal, "rb") as f:
                written = f.read()
            got = yaml.safe_load(written.decode("utf-8"))
        except (OSError, UnicodeDecodeError, yaml.YAMLError):
            return "verdict_record_failed goal_changed"
        want = dict(gread["dict"])
        want["lifecycle"] = {**(gread["dict"].get("lifecycle") or {}), **fragment["lifecycle"]}
        if got != want:
            return "verdict_record_failed goal_changed"

        def g(args, input=None, extra=None):
            return fgit.git_bytes(F, args, clone, clone=clone, copy_dir=copy_dir, input=input, extra_env=extra)

        rc, out, err = g(["hash-object", "-w", "--no-filters", jgoal])
        if rc != 0:
            return f"verdict_record_failed {ff.first_text(err)}"
        blob = out.decode().strip()
        tmp = tempfile.mkdtemp(prefix="verdict-", dir=fgit._git_dir(F))
        try:
            idx = {"GIT_INDEX_FILE": os.path.join(tmp, "index")}
            for args in (["read-tree", judged], ["update-index", "--cacheinfo", f"100644,{blob},{gpath}"]):
                rc, out, err = g(args, extra=idx)
                if rc != 0:
                    return f"verdict_record_failed {ff.first_text(err)}"
            rc, out, err = g(["write-tree"], extra=idx)
            if rc != 0:
                return f"verdict_record_failed {ff.first_text(err)}"
            tree = out.decode().strip()
        finally:
            shutil.rmtree(tmp, ignore_errors=True)
        gitconfig = os.path.join(jobs.gh_dir(job["io_dir"]), "gitconfig")
        rc, out, err = fgit.git(F, ["config", "--file", gitconfig, "--type=bool", "--get", "commit.gpgSign"],
                                self.paths.main)
        if rc == 0 and out.strip() == "true":
            sign = ["-S"]
        elif (rc == 0 and out.strip() == "false") or rc == 1:
            sign = []
        else:
            return f"verdict_record_failed {ff.first_text(err) or ff.exit_text(rc)}"
        try:
            ident = fgit.commit_identity(F, clone, copy_dir, gitconfig)
        except fgit.GitFailed as e:
            return f"verdict_record_failed {e}"
        rc, out, err = g(["commit-tree", tree, "-p", judged, "-m", f"chore(flow): record goal verdict for #{n}"]
                         + sign, extra=dict(ident, GIT_CONFIG_GLOBAL=gitconfig))
        if rc != 0:
            return f"verdict_record_failed {ff.first_text(err)}"
        commit = out.decode().strip()
        if not self._read_back(g, blob, tree, commit, judged, gpath, written):
            return "verdict_record_failed object_mismatch"
        sha = hashlib.sha256(written).hexdigest()
        pending = pending_verdict_path(self.paths, n)
        _atomic_write(pending, json.dumps({"directive": did, "judged_head": judged, "goal_path": gpath,
                                           "goal_sha256": sha, "commit": commit}) + "\n")
        if self._branch_problem(job, clone, copy_dir):
            _unlink_quiet(pending)
            return "verdict_head_moved"
        rc, _, _ = fgit.git(F, ["update-ref", f"refs/heads/{job['branch']}", commit, judged], clone, clone=clone,
                            copy_dir=copy_dir)
        if rc != 0:
            _unlink_quiet(pending)
            return "verdict_head_moved"
        rc, _, err = fgit.git(F, ["checkout", "HEAD", "--", gpath], clone, clone=clone, copy_dir=copy_dir,
                              extra_env={"GIT_LITERAL_PATHSPECS": "1"})
        if rc != 0:
            back, _, _ = fgit.git(F, ["update-ref", f"refs/heads/{job['branch']}", judged, commit], clone,
                                  clone=clone, copy_dir=copy_dir)
            if back == 0:
                _unlink_quiet(pending)
            return f"verdict_record_failed {ff.first_text(err)}"
        v["commit"] = commit
        v["goal_sha256"] = sha
        return None

    @staticmethod
    def _read_back(g, blob, tree, commit, judged, gpath, want_bytes):
        """Step (f)(4a): B, T and V re-hash to their own names, V holds the J
        goal's bytes at the goal path, the diff from the judged head is one
        record for the goal path with mode 100644 and id B, and V's only
        parent is the judged head. Any non-zero exit is a mismatch."""
        for name, kind in ((blob, "blob"), (tree, "tree"), (commit, "commit")):
            rc, data, _ = g(["cat-file", kind, name])
            if rc != 0:
                return False
            rc, out, _ = g(["hash-object", "-t", kind, "--stdin"], input=data)
            if rc != 0 or out.decode().strip() != name:
                return False
        rc, data, _ = g(["cat-file", "blob", f"{commit}:{gpath}"])
        if rc != 0 or data != want_bytes:
            return False
        rc, out, _ = g(["diff-tree", "-r", "--raw", "-z", "--no-renames", judged, commit])
        if rc != 0:
            return False
        fields = [x for x in out.split(b"\0") if x]
        if len(fields) != 2:
            return False
        meta = fields[0].decode().split()
        if len(meta) != 5 or meta[1] != "100644" or meta[3] != blob or fields[1].decode() != gpath:
            return False
        rc, data, _ = g(["cat-file", "commit", commit])
        if rc != 0:
            return False
        header = data.split(b"\n\n", 1)[0].decode("utf-8", "replace").split("\n")
        return [x[7:] for x in header if x.startswith("parent ")] == [judged]

    def sandbox_failed(self, events, result):
        """Whether the run shows Claude Code's sandbox could not start (plan B8
        step 4): claude exited non-zero before any event with the word on
        stderr, or a run with no successful result got a tool result marked
        as an error that starts with the documented text of a sandbox that
        failed to initialize. A worker's own output quoting the text is not
        such a tool result, and a run that succeeded is never read so."""
        rc = self.proc.returncode if self.proc is not None else None
        if not events:
            if not (isinstance(rc, int) and rc > 0):
                return False
            try:
                with open(os.path.join(self.rdir, self.did + ".stderr.log"), "rb") as f:
                    err = f.read(64 * 1024).decode("utf-8", "replace")
            except OSError:
                err = ""
            err = err.replace(settings_path(self.paths, self.n), "").replace("sandbox-settings", "")
            return bool(SANDBOX_START_FAILED.search(err))
        if isinstance(result, dict) and result.get("is_error") is False:
            return False
        for e in events:
            content = ff.event_message(e).get("content") if e.get("type") == "user" else None
            for c in content if isinstance(content, list) else []:
                if isinstance(c, dict) and c.get("type") == "tool_result" and c.get("is_error") is True \
                        and ff.result_text(c.get("content")).lstrip().startswith(SANDBOX_FAILED_TEXT):
                    return True
        return False

    def outcome(self, result, timed_out):
        """(outcome, event) of the run (plan T7 step 2.6)."""
        if timed_out:
            return "timeout", "stage_failed"
        if self.sandbox_failed(ff.stream_events(self.stream), result):
            return "not_started", None
        if not isinstance(result, dict):
            rc = self.proc.returncode
            return ("killed" if isinstance(rc, int) and rc < 0 else "no_result"), "stage_failed"
        status, kind = result.get("api_error_status"), result.get("api_error")
        if status == 429 or (isinstance(kind, str) and "usage_limit" in kind):
            return "usage_limit", None
        if kind is not None or status is not None or result.get("terminal_reason") == "api_error":
            return "api_error", "stage_failed"
        if result.get("is_error") is True:
            return "error", "stage_failed"
        return "completed", "stage_succeeded"

    def finish(self, timed_out):
        if self.directive.get("kind") == "judge":
            self.finish_judge(timed_out)
            return
        directive, job = self.directive, self.job
        stage, mode = directive["stage"], directive["start_mode"]
        events = ff.stream_events(self.stream)
        result = ff.result_event(self.stream)
        init = ff.init_event(events)
        outcome, event = self.outcome(result, timed_out)
        detail = None
        if event is not None and outcome != "timeout":
            try:
                outcome, event, detail = self.question_rules(outcome, event)
            except Exception as e:  # noqa: BLE001 - any failure fails the check closed
                self.log(f"question rules failed: {type(e).__name__}: {e}")
                if event == "stage_succeeded":
                    outcome, event = "error", "stage_failed"
                detail = "question_store_unreadable (the question check failed)"
        if event == "stage_succeeded" and directive.get("kind") == "worker":
            outcome, event, detail = self.post_stage(outcome, event, detail)
        if outcome == "not_started":
            self.sandbox_not_started(events)
            if not events:
                result = None
        resumed = (job.get("sessions") or {}).get(stage) if mode == "resume" else None
        sid = (init or {}).get("session_id") if isinstance((init or {}).get("session_id"), str) else None
        sid = sid or (resumed if mode == "resume" else directive.get("session_id"))
        allowance = jobs.turn_allowance(job)
        previous = (job.get("last_session_total") or {}).get(resumed) if resumed else None
        charge = jobs.charge_run(result, mode, previous, directive["max_budget_usd"], allowance)
        if outcome == "not_started" and not events:
            # claude never started a session: nothing to charge.
            charge = {"charged_usd": None, "basis": None, "total_cost_usd": None, "since_last_usd": None}
        dearest = jobs.dearest_turn(self.stream)
        r = result if isinstance(result, dict) else {}

        def typed(key, kinds):
            v = r.get(key)
            return v if isinstance(v, kinds) and not (kinds is not bool and isinstance(v, bool)) else None

        record = {"directive": self.did, "outcome": outcome, "written_at": _utc(), "event": event,
                  "session_id": sid, "num_turns": typed("num_turns", int),
                  "api_error_status": typed("api_error_status", int), "is_error": typed("is_error", bool),
                  "permission_denials": typed("permission_denials", list),
                  "terminal_reason": typed("terminal_reason", str),
                  "charged_usd": _num(charge["charged_usd"]), "charge_basis": charge["basis"],
                  "total_cost_usd": _num(charge["total_cost_usd"]),
                  "since_last_usd": _num(charge["since_last_usd"])}
        if record["num_turns"] is not None and record["num_turns"] < 0:
            record["num_turns"] = None
        if detail:
            record["detail"] = detail
        if self.park_qid:
            record["parked_qid"] = self.park_qid
        if self.verdict is not None:
            record["verdict"] = dict(self.verdict)
        # The commit the stage-end checks ended on (design-step E-12), for
        # the push's expect: every worker stage_succeeded result but the
        # probe scratch directive's.
        head = (self.checked or {}).get("head")
        if event == "stage_succeeded" and head:
            record["head"] = head
        if not (os.path.isfile(self.interpreter) and os.access(self.interpreter, os.X_OK)):
            self.shell_report(record)
            return
        self.apply(record, charge, dearest, sid, event, outcome)
        self.applied = True
        if outcome == "usage_limit":
            self.pause()

    def token_not_started(self, reason, words, nxt):
        """A launch the worker token stopped in this process, before claude
        started: the directive's not_started_reason, a launch_not_started
        event and a not_started result (no event, no charge), under the job
        lock (plan 1c B9 step 3)."""
        line = f"FACTORY_REFUSED={reason} directive={self.did}{' ' + words if words else ''} next: {nxt}"
        with jobs.job_lock(self.paths, self.n):
            path = _directive_path(self.paths, self.n, self.did)
            directive = _read_json_or_raise(path)
            directive["not_started_reason"] = reason
            _write_checked(path, directive, None)
            jobs.append_event(self.paths, self.n, {"type": "launch_not_started", "job": self.job_key,
                                                   "directive": self.did, "reason": reason, "detail": line})
            _real_dir(self.rdir)
            _write_checked(os.path.join(self.rdir, self.did + ".json"), {
                "directive": self.did, "outcome": "not_started", "written_at": _utc(), "event": None,
                "session_id": None, "num_turns": None, "api_error_status": None, "is_error": None,
                "permission_denials": None, "terminal_reason": None, "charged_usd": None, "charge_basis": None,
                "total_cost_usd": None, "since_last_usd": None}, "result")
        self.applied = True
        self.log(line)

    def sandbox_not_started(self, events):
        """A run the sandbox stopped: the directive's not_started_reason and a
        launch_not_started event, under the job lock, so the next pass sees a
        refused directive (no attempt counted) and waits syncIntervalSeconds
        before another (plan B8 steps 3a and 4)."""
        line = (f"FACTORY_REFUSED=sandbox_unavailable directive={self.did} "
                + ("claude_exited_before_any_event" if not events else "sandbox_failed_to_initialize"))
        with jobs.job_lock(self.paths, self.n):
            path = _directive_path(self.paths, self.n, self.did)
            directive = _read_json_or_raise(path)
            directive["not_started_reason"] = "sandbox_unavailable"
            _write_checked(path, directive, None)
            jobs.append_event(self.paths, self.n, {"type": "launch_not_started", "job": self.job_key,
                                                   "directive": self.did, "reason": "sandbox_unavailable",
                                                   "detail": line})
        self.log(line)

    def apply(self, record, charge, dearest, sid, event, outcome):
        """Under the job lock: the result file, the job's cost and session,
        the charge event and the pending stage event (plan 2.4)."""
        deadline = time.monotonic() + 300
        while True:
            try:
                with jobs.job_lock(self.paths, self.n):
                    self._apply_locked(record, charge, dearest, sid, event, outcome)
                return
            except Refused as r:
                if not str(r).startswith("lock_timeout") or time.monotonic() > deadline:
                    raise
                self.log(f"report waiting for the job lock: {r}")

    def _apply_locked(self, record, charge, dearest, sid, event, outcome):
        stage = self.directive["stage"]
        job = jobs.read_job(self.paths, self.n)
        if not isinstance(job, dict):
            raise Refused(f"job_unreadable job=issue-{self.n}")
        result_path = os.path.join(self.rdir, self.did + ".json")
        if not os.path.lexists(result_path):
            _write_checked(result_path, record, "result")
        cost = job["cost"]
        charged = cost.get("runs") or []
        # The verdict judge's charge is a run of its own (basis
        # verdict_judge, design-step D-28): it is counted apart.
        if "job" not in self.apply_done and any(isinstance(r, dict) and r.get("directive") == self.did
                                                and r.get("basis") != "verdict_judge" for r in charged):
            # job.json already holds this run's charge (as the engine's
            # charged() check reads it): it is not charged again.
            self.log(f"report already charged in job.json for {self.did}; not charged again")
            self.apply_done.add("job")
        if "job" not in self.apply_done and charge["charged_usd"] is None:
            # A judge reply with no cost: nothing to charge.
            self.apply_done.update(("job", "charge_event"))
        if "job" not in self.apply_done:
            charged_usd = charge["charged_usd"]
            cost["usd_total"] = jobs.usd(cost.get("usd_total", 0)) + charged_usd
            cost.setdefault("stage_usd", {})
            cost["stage_usd"][stage] = jobs.usd(cost["stage_usd"].get(stage, 0)) + charged_usd
            cost.setdefault("runs", []).append({"directive": self.did, "session_id": sid,
                                                "charged_usd": charged_usd, "basis": charge["basis"],
                                                "total_cost_usd": charge["total_cost_usd"],
                                                "since_last_usd": charge["since_last_usd"]})
            if dearest is not None:
                cost["dearest_turn_usd"] = max(jobs.usd(cost.get("dearest_turn_usd", 0)), dearest)
            if sid and charge["total_cost_usd"] is not None:
                totals = job.get("last_session_total") or {}
                totals[sid] = charge["total_cost_usd"]
                job["last_session_total"] = totals
            if sid:
                job.setdefault("sessions", {})[stage] = sid
            job["updated_at"] = _utc()
            jobs.write_job(self.paths, job)
            self.apply_done.add("job")
        if "charge_event" not in self.apply_done:
            jobs.append_event(self.paths, self.n, {
                "type": "charge", "job": job["key"], "directive": self.did, "stage": stage, "session_id": sid,
                "charged_usd": charge["charged_usd"], "basis": charge["basis"],
                "total_cost_usd": charge["total_cost_usd"], "since_last_usd": charge["since_last_usd"],
                "dearest_turn_usd": cost.get("dearest_turn_usd", 0)})
            self.apply_done.add("charge_event")
        verdict = record.get("verdict") if isinstance(record.get("verdict"), dict) else None
        if verdict and verdict.get("charged_usd") is not None:
            self._verdict_charge(stage, jobs.usd(verdict["charged_usd"]))
        if event and "pending" not in self.apply_done:
            caller = {"pid": self.pid, "start": self.start or "", "ancestry": ancestry_pids(self.pid)}
            args = {"directive": self.did, "outcome": outcome}
            if event == "worker_parked":
                args["qid"] = self.park_qid
            jobs.store_pending(self.paths, self.n, event, args, "launcher", caller, {})
            self.apply_done.add("pending")
        # The PASS result is applied: the verdict commit is no longer lost
        # (design-step D-28), so pending.json goes last.
        if verdict and verdict.get("overall") == "PASS" and verdict.get("commit"):
            _unlink_quiet(pending_verdict_path(self.paths, self.n))

    def _verdict_charge(self, stage, usd):
        """The verdict judge's cost as its own run (design-step D-28): a
        cost.runs entry and a charge event with the build directive's id,
        session_id null and basis verdict_judge, added once (its own
        apply_done keys and a check of job.json); dearest_turn_usd is
        cost.dearest_turn_usd as it stands and never changes."""
        job = jobs.read_job(self.paths, self.n)
        cost = job["cost"]
        if "verdict_job" not in self.apply_done:
            if not any(isinstance(r, dict) and r.get("directive") == self.did and r.get("basis") == "verdict_judge"
                       for r in cost.get("runs") or []):
                cost["usd_total"] = jobs.usd(cost.get("usd_total", 0)) + usd
                cost.setdefault("stage_usd", {})
                cost["stage_usd"][stage] = jobs.usd(cost["stage_usd"].get(stage, 0)) + usd
                cost.setdefault("runs", []).append({"directive": self.did, "session_id": None, "charged_usd": usd,
                                                    "basis": "verdict_judge", "total_cost_usd": usd,
                                                    "since_last_usd": None})
                job["updated_at"] = _utc()
                jobs.write_job(self.paths, job)
            else:
                self.apply_done.add("verdict_event")
            self.apply_done.add("verdict_job")
        if "verdict_event" not in self.apply_done:
            jobs.append_event(self.paths, self.n, {
                "type": "charge", "job": job["key"], "directive": self.did, "stage": stage, "session_id": None,
                "charged_usd": usd, "basis": "verdict_judge", "total_cost_usd": usd, "since_last_usd": None,
                "dearest_turn_usd": cost.get("dearest_turn_usd", 0)})
            self.apply_done.add("verdict_event")

    def pause(self):
        """A usage limit: state.json paused_until, now + 3600 s (no result
        field gives a reset time; amendments A.8), never earlier than a pause
        already set. The global lock, after the job lock is released."""
        until = _utc(datetime.now(UTC) + timedelta(seconds=USAGE_LIMIT_PAUSE_SECONDS))
        deadline = time.monotonic() + 300
        while True:
            try:
                with jobs.global_lock(self.paths):
                    state = jobs.read_state(self.paths)
                    old = state.get("paused_until")
                    if not (isinstance(old, str) and old > until):
                        state["paused_until"] = until
                    jobs.write_state(self.paths, state)
                return
            except Refused as r:
                if not str(r).startswith("lock_timeout") or time.monotonic() > deadline:
                    raise
                self.log(f"pause waiting for the global lock: {r}")

    def shell_report(self, record):
        """The recorded interpreter is gone: `flow-factory.sh report <id>` as
        this process's direct child, from the main checkout, with the result
        record on stdin. The wrapper appends a pending-report line naming
        this process; the engine applies it once the interpreter is back."""
        wrapper = os.path.join(ff.BIN_DIR, "flow-factory.sh")
        p = subprocess.run([wrapper, "report", self.did], input=json.dumps(record), text=True,
                           capture_output=True, cwd=self.paths.main, timeout=120, check=False)
        self.log(f"shell report: exit {p.returncode} {p.stdout.strip()} {p.stderr.strip()}")

    def fail_closed(self, exc):
        """After an exception. A run that started is stopped (SIGKILL to its
        group) and then finished as usual, so it is charged (its limit plus
        the allowance when the stream has no result event) and leaves a
        pending stage_failed. When that fails too, or claude never started,
        a result is written without touching job.json: not_started (no event,
        no charge) before claude started; after it, no_result with the
        limit_plus_turn charge and a pending stage_failed, for the engine to
        apply."""
        self.log("launcher failed:\n" + "".join(traceback.format_exception(exc)))
        if self.paths is None:
            return
        if self.verdict_pgid is not None and self.group_alive(self.verdict_pgid):
            self.signal_group(self.verdict_pgid, signal.SIGKILL)
        if self.pgid is not None:
            if self.group_alive(self.pgid):
                self.signal_group(self.pgid, signal.SIGKILL)
            end = time.monotonic() + 10
            while self.group_alive(self.pgid) and time.monotonic() < end:
                if self.proc is not None:
                    self.proc.poll()
                time.sleep(POLL_SECONDS)
            if self.directive is not None and self.stream is not None and not self.applied:
                try:
                    self.finish(False)
                    return
                except BaseException as e:  # noqa: BLE001 - fall back to the bare record below
                    self.log("finishing after the failure failed:\n" + "".join(traceback.format_exception(e)))
        try:
            self._bare_result()
        except BaseException as e:  # noqa: BLE001 - the last record of a launcher that already failed
            self.log(f"no result written: {e}")

    def _bare_result(self):
        started = self.proc is not None
        charge = {"charged_usd": None, "basis": None}
        # A judge has no budget limit to charge (its directive's
        # max_budget_usd is null): nothing is charged.
        if started and (self.directive or {}).get("kind") != "judge":
            job = jobs.read_job(self.paths, self.n)
            allowance = jobs.turn_allowance(job if isinstance(job, dict) else {})
            charge = jobs.charge_run(None, self.directive["start_mode"], None, self.directive["max_budget_usd"],
                                     allowance)
        with jobs.job_lock(self.paths, self.n):
            path = os.path.join(self.rdir, self.did + ".json")
            if os.path.lexists(path):
                return
            _real_dir(self.rdir)
            _write_checked(path, {
                "directive": self.did, "outcome": "no_result" if started else "not_started",
                "written_at": _utc(), "event": "stage_failed" if started else None,
                "session_id": (self.directive or {}).get("session_id") if started else None,
                "num_turns": None, "api_error_status": None, "is_error": None, "permission_denials": None,
                "terminal_reason": None, "charged_usd": _num(charge["charged_usd"]),
                "charge_basis": charge["basis"], "total_cost_usd": None, "since_last_usd": None}, "result")
            if started:
                caller = {"pid": self.pid, "start": self.start or "", "ancestry": ancestry_pids(self.pid)}
                jobs.store_pending(self.paths, self.n, "stage_failed",
                                   {"directive": self.did, "outcome": "no_result"}, "launcher", caller, {})
            else:
                # Nothing reads a not_started result; the event says why the
                # directive closed with no run (the launcher log has the rest).
                jobs.append_event(self.paths, self.n, {"type": "launch_not_started", "job": self.job_key,
                                                       "directive": self.did, "reason": "launcher_failed"})


def _marker_log(fdir, did, text):
    """A launcher that failed before it resolved its paths: append text to
    the launcher log under the marker's F, only when that results folder is
    already a real directory (nothing is created or replaced for a folder
    the launcher could not confirm)."""
    m = DIRECTIVE_ID.match(did)
    rdir = os.path.join(os.path.abspath(fdir), "jobs", f"issue-{int(m.group(2))}", "results")
    try:
        if not stat.S_ISDIR(os.lstat(rdir).st_mode):
            return
        with open(os.path.join(rdir, did + ".launcher.log"), "a", encoding="utf-8") as f:
            f.write(f"{_utc()} {text}\n")
    except OSError:
        pass


def launcher_main(argv):
    if len(argv) != 3 or argv[0] != "--factory-dir" or not DIRECTIVE_ID.match(argv[2]):
        return 2
    launcher = None
    try:
        launcher = Launcher(argv[1], argv[2])
        launcher.run()
        return 0
    except BaseException as e:  # noqa: BLE001 - nothing reads this process's output
        if launcher is not None:
            launcher.fail_closed(e)
        else:
            _marker_log(argv[1], argv[2], "launcher failed before its paths were resolved:\n"
                        + "".join(traceback.format_exception(e)))
        return 1


if __name__ == "__main__":
    sys.exit(launcher_main(sys.argv[1:]))
