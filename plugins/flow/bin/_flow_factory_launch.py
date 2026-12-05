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

Before a worker claim (plan 1c B8): the base branch is fetched into the
main checkout before the job lock is taken; then, under it and for fresh and
resume launches alike, the launch is refused, with no attempt counted, while
P16 or its unavailable_refused part is not go or the settings fingerprint P16
recorded is not the builder's (sandbox_unchecked), an allowedHosts entry is
not a host name (sandbox_unchecked allowed_host), worker.mcpConfig is set
(worker_mcp_unchecked), the fetch failed (fetch_failed), the sandbox
runner's self-test fails (sandbox_unavailable), or, after the main
checkout's origin refs are fetched into the clone, the clone holds a
config-loading file (worker_config_loading, prelaunch_config_loading). The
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
import shutil
import signal
import socket
import stat
import subprocess
import threading
import time
import traceback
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
import _flow_factory_questions as fquestions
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
# --disallowedTools: the Bash prefixes of design execution_model L78. The
# protected-path Edit and Write rules come in phase 1e.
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


def rewrite_in(paths, n, job):
    """Write J/in-copies/job.env from job.json, then make <io_dir>/in hold
    exactly the files of J/in-copies: every other entry is removed (a
    symlink is unlinked, never followed)."""
    jdir = _job_dir(paths, n)
    copies = os.path.join(jdir, "in-copies")
    _real_dir(copies)
    _atomic_write(os.path.join(copies, "job.env"), job_env_text(job))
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


def worker_command(claude, *, install, job, directive, model, settings):
    """The worker's claude -p argv (plan 2.10; no --max-turns, amendments
    A.6), with --settings naming the sandbox settings file (plan B8). The
    prompt goes on stdin."""
    mcp = jobs.setting("flow.factory.worker.mcpConfig")
    cmd = [claude, "-p", "--plugin-dir", install, "--add-dir", job["io_dir"],
           "--setting-sources", "project,local", "--settings", settings, "--strict-mcp-config",
           "--mcp-config", mcp if isinstance(mcp, str) and mcp.strip() else NO_MCP,
           "--output-format", "stream-json", "--verbose", "--permission-mode", "acceptEdits",
           "--allowedTools", ",".join(directive.get("allowed_tools") or []),
           "--permission-prompts", "none",
           "--disallowedTools", *DISALLOWED_TOOLS,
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
    (design gate_and_commit_binding L18)."""
    rel = rel.replace(os.sep, "/")
    base = rel.rsplit("/", 1)[-1]
    return bool(ff.CONFIG_LOADING_CLAUDE.match(rel)) or rel == ".mcp.json" \
        or base in ("CLAUDE.md", "CLAUDE.local.md") or rel.startswith((".flow/workflows/", ".flow/triggers/"))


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


def prelaunch_config_loading(paths, n, job, record):
    """The config-loading paths found in the clone, as (relative path, key or
    None), by the two halves of design gate_and_commit_binding L23-L24: every
    tracked change under the set in `git diff --name-status <merge-base of
    HEAD and origin/<base>>` whose content differs from origin/<base>, and
    every untracked or ignored file under the set in `git status --porcelain
    -z --ignored --untracked-files=all`, less an ignored path that
    J/bootstrap-config-loading.json lists with its current sha256 (decisions
    O8). Then the clone's .claude/settings.json and settings.local.json,
    whatever their tracked state: one that does not parse, one that widens the
    file tools (permissions.additionalDirectories, or an Edit or Write allow
    rule outside the clone), and, while the record's P16 facts do not hold
    hooks_sandboxed true, one holding a key that runs a command, enabling a
    plugin (enabledPlugins) or setting an env block. Runs git
    through fgit with the clone-config compare (CloneConfigChanged)."""
    clone = job["worktree"]
    copy_dir = os.path.join(_job_dir(paths, n), "clone-config")
    base = job.get("base") or ""
    ref = f"refs/remotes/origin/{base}"
    found = []

    def run(args):
        return fgit._must(paths.fdir, args, clone, copy_dir)

    mb = run(["merge-base", "HEAD", ref]).strip()
    names = run(["diff", "--name-status", "-z", "--no-renames", mb, "--"]).split("\0")
    for i in range(0, len(names) - 1, 2):
        rel = names[i + 1]
        if not rel or not config_loading(rel):
            continue
        rc, at_base, _ = fgit.git(paths.fdir, ["cat-file", "blob", f"{ref}:{rel}"], clone, clone=clone,
                                  copy_dir=copy_dir)
        path = os.path.join(clone, rel)
        if names[i].startswith("D"):
            if rc != 0:
                continue
        elif rc == 0 and os.path.isfile(path) and not os.path.islink(path):
            sha = _sha256_of(path)
            if sha is not None and sha == hashlib.sha256(at_base.encode("utf-8", "surrogateescape")).hexdigest():
                continue
        found.append((rel, None))
    listed = _bootstrap_list(paths, n)
    status = run(["--no-optional-locks", "status", "--porcelain=v1", "-z", "--ignored", "--untracked-files=all",
                  "--", "."]).split("\0")
    for entry in status:
        if len(entry) < 4 or entry[:2] not in ("??", "!!"):
            continue
        rel = entry[3:]
        if not config_loading(rel):
            continue
        if entry[:2] == "!!" and rel in listed and _sha256_of(os.path.join(clone, rel)) == listed[rel]:
            continue
        found.append((rel, None))
    # git status lists no FIFO or other non-regular file, so each listed path
    # is read too: one that is now a link, a FIFO or another kind of file,
    # over the cap or changed is returned (decisions O8).
    seen = {rel for rel, _ in found}
    for rel, sha in sorted(listed.items()):
        path = os.path.join(clone, rel)
        if rel not in seen and config_loading(rel) and os.path.lexists(path) and _sha256_of(path) != sha:
            found.append((rel, None))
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


def render_prompt(plugin, directive, job, question_line=""):
    """The prompt text: the stage template for a fresh launch, {issue},
    {job_key} and {pr} replaced from job.json by exact replacement of those
    three strings only (design-step D-23), with a line naming the snapshot
    ref when one was made; resume.prompt.md for a resume, its placeholders
    filled and the lines they emptied removed. question_line fills
    {question_line} (Launcher.run passes a row 44 relaunch's answered
    questions, fquestions.question_lines); it is filled last, so worker text
    that holds another placeholder is not expanded."""
    snap = directive.get("snapshot_ref")
    snapshot_line = f"Edits from an earlier session are kept in {snap}." if snap else ""
    if directive["start_mode"] == "resume":
        with open(os.path.join(plugin, "templates", "factory", "resume.prompt.md"), encoding="utf-8") as f:
            text = f.read()
        fills = {"{reason}": RESUME_REASONS.get(directive.get("cause_row"), RESUME_REASON_OTHER),
                 "{snapshot_line}": snapshot_line,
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
    if snapshot_line:
        text = text + ("" if text.endswith("\n") or not text else "\n") + snapshot_line + "\n"
    return text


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
            # Phase 1b launches the intake judge and 1c the prepare
            # directive; other judges and engine directives come later.
            judge = kind == "judge" and stage == "intake"
            prepare = kind == "directive" and stage == "prepare"
            if kind != "worker" and not judge and not prepare:
                return _not_started(paths, n, job_key, directive, "kind_not_built",
                                    f"FACTORY_REFUSED=kind_not_built directive={did} kind={kind}")
            # Every judge and engine directive has a null session_id
            # (create_directive): flow-judge.sh starts a session of its own,
            # and prepare runs no session.
            if not judge and not prepare and not directive.get("session_id"):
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
            # environment group (launch_gate).
            if not prepare and not shutil.which("claude"):
                raise Refused(f"claude_missing directive={did}")
            line = staleness.launch_gate(paths.fdir, kind, jobs.setting)
            if line:
                return _not_started(paths, n, job_key, directive, "probes_stale", line)
            if judge:
                _claim_judge(paths, n, did, directive, record)
            elif prepare:
                _claim_prepare(paths, n, did, directive)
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
    runner = fsandbox.find_runner(os.environ.get("PATH", ""))
    result = fsandbox.self_test(settings, runner)
    if result != "ok":
        return _not_started(paths, n, job_key, directive, "sandbox_unavailable",
                            f"FACTORY_REFUSED=sandbox_unavailable directive={did} self_test={result}")
    copy_dir = os.path.join(_job_dir(paths, n), "clone-config")
    try:
        fgit.fetch_into_clone(job["worktree"], paths.main, copy_dir, fdir=paths.fdir)
        found = prelaunch_config_loading(paths, n, job, record)
    except fgit.CloneConfigChanged as e:
        jobs.append_event(paths, n, {"type": "clone_config_changed", "job": job_key, "directive": did,
                                     "file": e.file, "key": e.key})
        raise Refused(f"clone_config_changed directive={did} file={e.file} key={e.key}")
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
    # in/ first: a refusal there leaves the tree as it was, so a retry
    # still finds the dirty tree and snapshots it.
    try:
        rewrite_in(paths, n, job)
    except (OSError, JournalAtomicError) as e:
        raise Refused(f"io_dir_unwritable directive={did} {getattr(e, 'strerror', None) or e}")
    if directive["start_mode"] == "fresh":
        snap = _fresh_tree(paths, n, job, did)
        if snap:
            directive["snapshot_ref"] = snap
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


def _fresh_tree(paths, n, job, did):
    """Before a fresh launch: refuse a clone whose config changed or that
    holds an untracked nested repository (amendments A.11: no snapshot, no
    reset); snapshot a dirty tree, untracked files included, then reset and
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
        if not fgit.tree_dirty(paths.fdir, clone, copy_dir, n, job.get("goal_id")):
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
    def __init__(self, fdir, did):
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
        self.paths = jobs.resolve(create=False)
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
    def group_alive(self):
        try:
            os.killpg(self.pgid, 0)
        except ProcessLookupError:
            return False
        except PermissionError:
            return True
        return True

    def signal_group(self, sig):
        try:
            os.killpg(self.pgid, sig)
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
        # The sandbox settings are written anew before every run (plan B8
        # step 2), so a worker's edit of the file never reaches the next one.
        sandbox_file = settings_path(self.paths, self.n)
        _atomic_write(sandbox_file, json.dumps(launch_settings(self.paths, job, record, tmp), indent=1) + "\n")
        cmd = worker_command(claude, install=plugin, job=job, directive=directive, model=directive["model"],
                             settings=sandbox_file)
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
        _atomic_write(prompt_path, render_prompt(plugin, directive, job, question_line))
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
        timed_out = self.watch(timeout, heartbeat, stage)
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
        timed_out = self.watch(timeout + JUDGE_MARGIN_SECONDS, heartbeat, "intake")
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

    def watch(self, timeout, heartbeat, stage):
        """Wait until claude has ended and its whole process group is gone,
        renewing the heartbeat; at the timeout send SIGTERM to the group,
        then SIGKILL 30 s later. Returns whether the timeout fired."""
        began = time.monotonic()
        next_beat = began + heartbeat
        term_at = kill_at = None
        # The stage timeout is suspended while a hold of this directive is
        # held, for askHoldSeconds at most (plan 1c B13 step 3): the time
        # spent held is added to the deadline.
        cap = jobs.ask_hold_seconds() if self.directive.get("kind") == "worker" else 0
        suspended, last, held, next_hold = 0.0, began, False, began
        while True:
            self.proc.poll()
            if self.proc.returncode is not None and not self.group_alive():
                break
            now = time.monotonic()
            if cap and now >= next_hold:
                held = self.hold_held()
                next_hold = now + 1
            if held and term_at is None:
                suspended = min(float(cap), suspended + (now - last))
            last = now
            if term_at is None and now >= began + timeout + suspended:
                self.log(f"stage timeout after {timeout} s: SIGTERM to group {self.pgid}")
                self.signal_group(signal.SIGTERM)
                term_at = now
            if term_at is not None and kill_at is None and now >= term_at + KILL_AFTER_SECONDS:
                self.log(f"group {self.pgid} still there {KILL_AFTER_SECONDS} s after SIGTERM: SIGKILL")
                self.signal_group(signal.SIGKILL)
                kill_at = now
            if kill_at is not None and now >= kill_at + GONE_AFTER_KILL_SECONDS:
                self.log(f"group {self.pgid} still there {GONE_AFTER_KILL_SECONDS} s after SIGKILL; reporting")
                break
            if now >= next_beat:
                self.beat()
                next_beat = time.monotonic() + heartbeat
            time.sleep(POLL_SECONDS)
        if self.proc.returncode is None:
            try:
                self.proc.wait(timeout=5)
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
        if "job" not in self.apply_done and any(isinstance(r, dict) and r.get("directive") == self.did
                                                for r in charged):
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
        if event and "pending" not in self.apply_done:
            caller = {"pid": self.pid, "start": self.start or "", "ancestry": ancestry_pids(self.pid)}
            args = {"directive": self.did, "outcome": outcome}
            if event == "worker_parked":
                args["qid"] = self.park_qid
            jobs.store_pending(self.paths, self.n, event, args, "launcher", caller, {})
            self.apply_done.add("pending")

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
        if self.pgid is not None:
            if self.group_alive():
                self.signal_group(signal.SIGKILL)
            end = time.monotonic() + 10
            while self.group_alive() and time.monotonic() < end:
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
