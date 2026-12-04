"""A stand-in for srt 0.0.81 (@anthropic-ai/sandbox-runtime), for the
factory's sandbox runner scenarios. It takes srt's argv and settings file and
plays srt's sandbox around one shell command, so a scenario can run the
engine's bootstrap commands and the launcher's self-test without the real
runner.

Argv, as srt's CLI reads it (dist/cli.js of 0.0.81): -d / --debug,
-s / --settings <path>, -c <command string>; without -c the remaining
arguments are the command, shell-quoted and joined as srt does.

The settings file is read as srt reads it: a file named with --settings that
is missing, empty, not JSON, or lacks one of network.allowedDomains,
network.deniedDomains, filesystem.denyRead, filesystem.allowWrite and
filesystem.denyWrite is refused with srt's own lines (captured from srt
0.0.81 on macOS):
  Error: <path> does not hold a valid config — network: Required; filesystem: Required
  Refusing to run with the built-in defaults, which would drop this file's rules (its denyRead, allowRead and credential entries included).
and exit 1, running nothing. So a Claude Code settings file passed as it is
(its rules under "sandbox") is refused, as srt refuses it.

The sandbox is played by srt_gate.sh: the command runs under bash with a
DEBUG trap that reads each simple command's text before it runs, and skips
the command, printing the refusal in srt's forms, when it
  - names an http(s) URL whose host is off network.allowedDomains (or on
    deniedDomains): with -d, srt's own debug line
    `[SandboxDebug] Connection blocked to <host>:<port>` on stderr, then the
    client's `<program>: (56) CONNECT tunnel failed, response 403`; status 56;
  - names a path under a filesystem.denyRead entry or a credentials.files
    entry of mode deny: `<program>: <path>: Operation not permitted`; status 1;
  - writes a path (a > or >> redirection, or an argument of touch or mkdir)
    that is under a denyWrite entry, or under no allowWrite entry and not
    under /tmp/claude (srt's default-writable folder):
    `<program>: <path>: Operation not permitted`; status 1.
Paths are compared as spelled and as their real path; ~ is the home folder
and a relative allowWrite entry is relative to the working directory. A word
of the form $NAME or ${NAME} is expanded from the environment first. Only
the top-level simple commands are read: a program the command starts is not
(a nested bash -c, or npm), as a text check cannot see inside it. The
variables of credentials.envVars of mode deny are removed, and every proxy
variable points at a closed local port, so no command reaches a network.
When the command's last simple command was refused, srt's exit status is
that refusal's; otherwise the command's own.

Files beside it:
  sandbox-runner.log      one JSON line per call: {"argv": [...], "cwd": ...}
  sandbox-settings-<n>.json  a copy of the settings file of call n
  srt-mode                first line: unavailable (after the settings check,
                          srt's initialize failure: `Error: Sandbox
                          dependencies not available: bubblewrap (bwrap) not
                          installed, socat not installed`, exit 1, nothing
                          run), leak (denied reads are let through) or
                          leak-write (writes outside the allowed folders are
                          let through)
"""
import json
import os
import shlex
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
CLOSED_PROXY = "http://127.0.0.1:9"
PROXY_VARS = ("HTTP_PROXY", "http_proxy", "HTTPS_PROXY", "https_proxy", "ALL_PROXY", "all_proxy")
DEFAULT_WRITABLE = ("/tmp/claude",)
REFUSE = "Refusing to run with the built-in defaults, which would drop this file's rules " \
         "(its denyRead, allowRead and credential entries included)."
REQUIRED = (("network", ("allowedDomains", "deniedDomains")),
            ("filesystem", ("denyRead", "allowWrite", "denyWrite")))


def fail(lines):
    for line in lines:
        print(line, file=sys.stderr)
    sys.exit(1)


def parse(argv):
    debug, settings, command, rest = False, None, None, []
    i = 0
    while i < len(argv):
        a = argv[i]
        if rest:
            rest.append(a)
        elif a in ("-d", "--debug"):
            debug = True
        elif a in ("-s", "--settings") and i + 1 < len(argv):
            i += 1
            settings = argv[i]
        elif a.startswith("--settings="):
            settings = a.split("=", 1)[1]
        elif a == "-c" and i + 1 < len(argv):
            i += 1
            command = argv[i]
        elif a == "--":
            rest = [None]
        elif a.startswith("-"):
            pass  # srt allows unknown options
        else:
            rest.append(a)
        i += 1
    rest = [a for a in rest if a is not None]
    if command is None and rest:
        command = " ".join(shlex.quote(a) for a in rest)
    return debug, settings, command


def load(path):
    if path is None:
        path = os.path.join(os.path.expanduser("~"), ".srt-settings.json")
    if not os.path.exists(path):
        fail([f"Error: {path} does not exist.", REFUSE])
    try:
        with open(path, encoding="utf-8") as f:
            text = f.read()
    except OSError as e:
        fail([f"Error: {path} cannot be read: {e}", REFUSE])
    if not text.strip():
        fail([f"Error: {path} is empty. Delete it, or put a config in it.", REFUSE])
    try:
        cfg = json.loads(text)
    except ValueError as e:
        fail([f"Error: {path} is not valid JSON: {e}", REFUSE])
    missing = []
    for top, keys in REQUIRED:
        part = cfg.get(top) if isinstance(cfg, dict) else None
        if not isinstance(part, dict):
            missing.append(top)
            continue
        missing += [f"{top}.{k}" for k in keys if not isinstance(part.get(k), list)]
    if missing:
        fail([f"Error: {os.path.basename(path)} does not hold a valid config — "
              + "; ".join(f"{m}: Required" for m in missing), REFUSE])
    return text, cfg


def entry(e):
    return e.get("path") if isinstance(e, dict) else e


def spellings(p, cwd):
    if not isinstance(p, str) or not p:
        return []
    home = os.environ.get("HOME", "")
    if p == "~" or p.startswith("~/"):
        p = home + p[1:]
    if not p.startswith("/"):
        p = os.path.join(cwd, p)
    p = os.path.normpath(p)
    if p.endswith("/**"):
        p = p[:-3]
    return list(dict.fromkeys([p, os.path.realpath(p)]))


def main():
    debug, settings_path, command = parse(sys.argv[1:])
    log = os.path.join(HERE, "sandbox-runner.log")
    n = 1
    if os.path.exists(log):
        with open(log, encoding="utf-8") as f:
            n = sum(1 for _ in f) + 1
    with open(log, "a", encoding="utf-8") as f:
        f.write(json.dumps({"argv": sys.argv[1:], "cwd": os.getcwd()}) + "\n")
    if settings_path is not None and os.path.isfile(settings_path):
        with open(settings_path, "rb") as src, open(os.path.join(HERE, f"sandbox-settings-{n}.json"), "wb") as dst:
            dst.write(src.read())
    _, cfg = load(settings_path)
    mode = ""
    try:
        with open(os.path.join(HERE, "srt-mode"), encoding="utf-8") as f:
            mode = f.readline().strip()
    except OSError:
        pass
    if debug:
        print("[SandboxDebug] Initializing sandbox...", file=sys.stderr)
    if mode == "unavailable":
        fail(["Error: Sandbox dependencies not available: bubblewrap (bwrap) not installed, socat not installed"])
    if command is None:
        fail(["Error: No command specified. Use -c <command> or provide command arguments."])
    if debug:
        print(f"[SandboxDebug] Command string mode (-c): {command}", file=sys.stderr)
        print("[SandboxDebug] " + json.dumps({"allowedHosts": cfg["network"]["allowedDomains"]}, indent=2),
              file=sys.stderr)
    cwd = os.getcwd()
    fs = cfg["filesystem"]
    deny_read = [s for p in fs["denyRead"] for s in spellings(entry(p), cwd)]
    creds = cfg.get("credentials") if isinstance(cfg.get("credentials"), dict) else {}
    deny_read += [s for c in creds.get("files", []) if isinstance(c, dict) and c.get("mode") == "deny"
                  for s in spellings(c.get("path"), cwd)]
    allow_write = [s for p in list(fs["allowWrite"]) + list(DEFAULT_WRITABLE) for s in spellings(entry(p), cwd)]
    deny_write = [s for p in fs["denyWrite"] for s in spellings(entry(p), cwd)]
    env = dict(os.environ)
    for name in PROXY_VARS:
        env[name] = CLOSED_PROXY
    env.pop("NO_PROXY", None)
    env.pop("no_proxy", None)
    for c in creds.get("envVars", []):
        if isinstance(c, dict) and c.get("mode") == "deny" and isinstance(c.get("name"), str):
            env.pop(c["name"], None)
    env["FX_DENY_READ"] = "" if mode == "leak" else "\n".join(deny_read)
    env["FX_WRITE_ROOTS"] = "\n".join(allow_write)
    env["FX_DENY_WRITE"] = "\n".join(deny_write)
    env["FX_WRITE_OFF"] = "1" if mode == "leak-write" else ""
    env["FX_HOSTS"] = "\n".join(cfg["network"]["allowedDomains"])
    env["FX_DENIED_HOSTS"] = "\n".join(cfg["network"]["deniedDomains"])
    env["FX_DEBUG"] = "1" if debug else ""
    sys.stdout.flush()
    sys.stderr.flush()
    os.execve("/bin/bash", ["bash", os.path.join(HERE, "srt_gate.sh"), command], env)


if __name__ == "__main__":
    main()
