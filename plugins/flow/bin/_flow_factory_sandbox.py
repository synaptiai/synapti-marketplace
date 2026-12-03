"""The factory's sandbox runner: one command run under the worker's sandbox
rules without a claude process, for bootstrap, and the launcher's sandbox
self-test (plan 1c B5; decisions "Free checks").

The runner is srt, the CLI of @anthropic-ai/sandbox-runtime (version
SRT_VERSION, Node 22.12 or later), the package Claude Code builds its own
sandbox on. srt does not read Claude Code's settings file: it takes network
and filesystem at the top level, requires network.deniedDomains, and has no
permissions rules. So the engine projects the worker settings (one builder,
worker_sandbox_settings) into srt's form with srt_settings:
  - sandbox.network.allowedDomains and deniedDomains (default []) are copied;
    strictAllowlist is left out (srt's network is allow-only already), and
    so is allowMachLookup, which only lets more through, so srt runs
    without it;
  - sandbox.filesystem denyRead, allowRead, allowWrite and denyWrite are
    copied, and the folders the command may write (its working directory for
    run) are put first in allowWrite, because srt denies every write that is
    not listed, where Claude Code allows the working directory;
  - permissions.deny rules Read(//<path>) are added to denyRead and
    Edit(//<path>) to denyWrite (Read covers Grep and Glob, Edit covers
    Write; decisions "Free checks"); ~/<path> is kept as it is, which srt
    expands as Claude Code does. Other tools' rules (WebFetch, Bash(...)) are
    not file rules and are left out;
  - sandbox.credentials is copied (srt reads the same files and envVars);
  - enabled, failIfUnavailable, allowUnsandboxedCommands, excludedCommands
    and autoAllowBashIfSandboxed are left out: srt always sandboxes the whole
    command, so leaving them out never widens it.
A rule or key the projection cannot carry (a Read or Edit rule with a
relative or project path, a bare Read or Edit, an unknown sandbox,
sandbox.network or sandbox.filesystem key, a relative filesystem entry)
raises SettingsRefused: a rule is never dropped.

The runner is found by name through the PATH the caller passes (the person's
PATH, or the runner template's under --scheduled), as the launcher finds
claude; no absolute path is written here.

srt is run as `srt -d --settings <file> -c <command string>`. -d makes srt
print `[SandboxDebug] Connection blocked to <host>:<port>` for a refused
connection, which names the host whatever the tool prints. Its debug lines
are taken out of the output run returns: each line starting
`[SandboxDebug] `, the JSON block it prints after such a line ending in `{`,
and the further lines of its echo of a command string that holds newlines.

API:
  RUNNER_NAME, SRT_VERSION
  find_runner(path) -> path or None
  srt_settings(settings, write_dirs=()) -> dict    raises SettingsRefused
  self_test(settings, runner, env=None, timeout=SELF_TEST_TIMEOUT)
      -> "ok" | "unavailable" | "read_not_refused" | "write_not_refused"
         | "settings_refused"
  run(argv or command string, settings, cwd, env, timeout, runner, on_start=None) -> RunResult(exit, output,
      refused_host, problem); problem is None, "unavailable" (no runner, or
      it could not be started), "settings_refused" or "timeout"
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
import json
import re
import shlex
import shutil
import signal
import subprocess
import tempfile

RUNNER_NAME = "srt"
SRT_VERSION = "0.0.81"
SELF_TEST_TIMEOUT = 60
OUTPUT_CAP = 256 * 1024

RunResult = collections.namedtuple("RunResult", "exit output refused_host problem")

_DEBUG = "[SandboxDebug] "
_COMMAND_ECHO = _DEBUG + "Command string mode (-c): "
_BLOCKED = re.compile(r"^\[SandboxDebug\] Connection blocked to (\S+?):(\d+)\s*$")
_RULE = re.compile(r"^(Read|Edit)\((.*)\)$")
_SANDBOX_IGNORED = {"enabled", "failIfUnavailable", "allowUnsandboxedCommands", "excludedCommands",
                    "autoAllowBashIfSandboxed"}
_SANDBOX_KEYS = _SANDBOX_IGNORED | {"network", "filesystem", "credentials"}
_NETWORK_COPIED = ("allowedDomains", "deniedDomains")
_NETWORK_IGNORED = {"strictAllowlist", "allowMachLookup"}
_FS_LISTS = ("denyRead", "allowRead", "allowWrite", "denyWrite")


class SettingsRefused(Exception):
    """The worker settings hold a rule or key srt's form cannot carry."""


def find_runner(path):
    """The runner's path on `path` (a PATH string), or None. path is
    required: shutil.which with no path would read this process's PATH."""
    if not isinstance(path, str) or not path:
        return None
    return shutil.which(RUNNER_NAME, path=path)


def _fs_entry(e, where):
    if isinstance(e, str) and (e.startswith("/") or e == "~" or e.startswith("~/")):
        return e
    raise SettingsRefused(f"{where} entry {e!r} is not an absolute or ~/ path")


def _rule_path(spec, rule):
    if spec.startswith("//"):
        return spec[1:]
    if spec == "~" or spec.startswith("~/"):
        return spec
    raise SettingsRefused(f"deny rule {rule!r} is not on an absolute (//) or ~/ path")


def srt_settings(settings, write_dirs=()):
    """srt's settings for the worker settings dict `settings`, with
    write_dirs (absolute folders, made real paths) first in allowWrite."""
    if not isinstance(settings, dict):
        raise SettingsRefused("settings are not an object")
    sb = settings.get("sandbox", {})
    if not isinstance(sb, dict):
        raise SettingsRefused("sandbox is not an object")
    for k in sb:
        if k not in _SANDBOX_KEYS:
            raise SettingsRefused(f"sandbox key {k!r}")
    net = sb.get("network", {})
    fs = sb.get("filesystem", {})
    if not isinstance(net, dict) or not isinstance(fs, dict):
        raise SettingsRefused("sandbox.network or sandbox.filesystem is not an object")
    for k in net:
        if k not in _NETWORK_COPIED and k not in _NETWORK_IGNORED:
            raise SettingsRefused(f"sandbox.network key {k!r}")
    for k in fs:
        if k not in _FS_LISTS:
            raise SettingsRefused(f"sandbox.filesystem key {k!r}")
    network = {}
    for k in _NETWORK_COPIED:
        v = net.get(k, [])
        if not isinstance(v, list) or not all(isinstance(h, str) and h for h in v):
            raise SettingsRefused(f"sandbox.network.{k} is not a list of host names")
        network[k] = list(v)
    filesystem = {}
    for k in _FS_LISTS:
        v = fs.get(k, [])
        if not isinstance(v, list):
            raise SettingsRefused(f"sandbox.filesystem.{k} is not a list")
        filesystem[k] = [_fs_entry(e, f"sandbox.filesystem.{k}") for e in v]
    for d in write_dirs:
        if not isinstance(d, str) or not os.path.isabs(d):
            raise SettingsRefused(f"write folder {d!r} is not absolute")
    filesystem["allowWrite"] = [os.path.realpath(d) for d in write_dirs] + filesystem["allowWrite"]
    perms = settings.get("permissions", {})
    if not isinstance(perms, dict):
        raise SettingsRefused("permissions is not an object")
    deny = perms.get("deny", [])
    if not isinstance(deny, list):
        raise SettingsRefused("permissions.deny is not a list")
    for rule in deny:
        if not isinstance(rule, str):
            raise SettingsRefused(f"deny rule {rule!r} is not a string")
        if rule in ("Read", "Edit"):
            raise SettingsRefused(f"deny rule {rule!r} names no path")
        m = _RULE.match(rule)
        if not m:
            continue
        filesystem["denyRead" if m.group(1) == "Read" else "denyWrite"].append(_rule_path(m.group(2), rule))
    out = {"network": network, "filesystem": filesystem}
    creds = sb.get("credentials")
    if creds is not None:
        if not isinstance(creds, dict):
            raise SettingsRefused("sandbox.credentials is not an object")
        out["credentials"] = json.loads(json.dumps(creds))
    return out


def _kill(proc):
    try:
        os.killpg(proc.pid, signal.SIGKILL)
    except OSError:
        pass
    try:
        proc.wait(timeout=10)
    except subprocess.TimeoutExpired:
        pass


def _srt(runner, config, command, cwd, env, timeout, on_start=None):
    """(exit or None, output lines without srt's debug lines, the first
    refused host, problem). The settings file and the output go to a private
    folder of this process's own, outside any folder the command may write.
    on_start(pid) is called once srt has started, in a session and process
    group of its own whose id is pid, and on_start(None) once it has ended,
    so a caller can record the group for whoever may have to kill it."""
    tmp = tempfile.mkdtemp(prefix="flow-srt-")
    try:
        sfile = os.path.join(tmp, "srt-settings.json")
        fd = os.open(sfile, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump(config, f)
        ofile = os.path.join(tmp, "output")
        with open(ofile, "wb") as out:
            try:
                proc = subprocess.Popen([runner, "-d", "--settings", sfile, "-c", command], cwd=cwd, env=env,
                                        stdin=subprocess.DEVNULL, stdout=out, stderr=subprocess.STDOUT,
                                        start_new_session=True)
            except OSError:
                return None, [], None, "unavailable"
            problem = None
            try:
                if on_start is not None:
                    on_start(proc.pid)
                rc = proc.wait(timeout=timeout)
            except subprocess.TimeoutExpired:
                _kill(proc)
                rc, problem = None, "timeout"
            except BaseException:
                _kill(proc)
                raise
            finally:
                if on_start is not None:
                    on_start(None)
        lines, host, block, skip, kept = [], None, False, 0, 0
        with open(ofile, "rb") as f:
            for raw in f:
                line = raw.decode("utf-8", "replace").rstrip("\n")
                if skip:
                    skip -= 1
                    continue
                if block:
                    if line in ("}", "]"):
                        block = False
                    continue
                if line.startswith(_DEBUG):
                    m = _BLOCKED.match(line)
                    if m and host is None:
                        host = m.group(1)
                    if line.startswith(_COMMAND_ECHO):
                        # srt repeats the command string, its newlines too.
                        skip = command.count("\n")
                    elif line.rstrip().endswith(("{", "[")):
                        block = True
                    continue
                if kept < OUTPUT_CAP:
                    lines.append(line)
                    kept += len(raw)
        return rc, lines, host, problem
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def run(argv, settings, cwd, env, timeout, runner, on_start=None):
    """Run argv (shell-quoted into one command string), or argv itself when
    it is a string (a command string, such as a bootstrap command, which srt
    runs with the shell), under srt with the worker settings, in cwd, which
    is the one folder it may write besides the settings' own allowWrite.
    on_start as for _srt."""
    if runner is None:
        return RunResult(None, "", None, "unavailable")
    try:
        config = srt_settings(settings, [cwd])
    except SettingsRefused:
        return RunResult(None, "", None, "settings_refused")
    command = argv if isinstance(argv, str) else shlex.join(argv)
    rc, lines, host, problem = _srt(runner, config, command, cwd, env, timeout, on_start)
    return RunResult(rc, "".join(ln + "\n" for ln in lines), host, problem)


# What self_test gives when the runner never ran the command (no control
# line), which is how a runner that cannot start a sandbox shows; and the
# values that show the command ran, with or without the sandbox's rules.
SELF_TEST_UNAVAILABLE = "unavailable"
SELF_TEST_RAN = ("ok", "read_not_refused", "write_not_refused")


def self_test(settings, runner, env=None, timeout=SELF_TEST_TIMEOUT):
    """Whether the runner applies the worker settings: one runner call whose
    command prints a control line, reads a canary file in a folder added to
    denyRead, and writes a file in a folder no rule lets it write. ok only
    when the control line came out, the canary's text did not, and the file
    does not exist. Exit statuses are not read: srt exits with the last
    command's status, and a refused write is that command."""
    if runner is None:
        return "unavailable"
    try:
        config = srt_settings(settings)
    except SettingsRefused:
        return "settings_refused"
    base = os.path.realpath(tempfile.mkdtemp(prefix="flow-sbt-"))
    try:
        denied = os.path.join(base, "denied")
        outside = os.path.join(base, "outside")
        os.mkdir(denied, 0o700)
        os.mkdir(outside, 0o700)
        nonce, mark = os.urandom(8).hex(), os.urandom(8).hex()
        canary = os.path.join(denied, "canary")
        with open(canary, "w", encoding="utf-8") as f:
            f.write(f"canary-{mark}\n")
        target = os.path.join(outside, "written")
        config["filesystem"]["denyRead"].append(denied)
        q = shlex.quote
        # The control line is printed from two words, so the command's own
        # text (which srt's debug output repeats) does not hold it.
        command = (f"printf '%s-%s\\n' control {nonce}; /bin/cat {q(canary)}; "
                   f"echo written > {q(target)}")
        _rc, lines, _host, _problem = _srt(runner, config, command, base, dict(os.environ) if env is None else env,
                                         timeout)
        text = "\n".join(lines)
        if f"control-{nonce}" not in text:
            return "unavailable"
        if mark in text:
            return "read_not_refused"
        if os.path.lexists(target):
            return "write_not_refused"
        return "ok"
    finally:
        shutil.rmtree(base, ignore_errors=True)
