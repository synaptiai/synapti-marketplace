"""The factory engine's tier keys (plan 1b, B7; design github_writes_and_tiers
L48, execution_model L46-L53).

The engine resolves a tier key as the strictest value of four sources: the
project file (.claude/settings.flow.json) as it is on the job's base branch
in the main checkout (refs/remotes/origin/<base>, after the engine's own
fetch), the main checkout's local file (.claude/settings.flow.local.json),
the user file, and the plugin default (tiers.<key> in the plugin's
settings.json). Order: confirm > journal > autonomous. tier-gate's cascade
takes the first source with a value instead; with project=confirm and
local=autonomous the engine still reads confirm.

Fail closed: a base ref that does not resolve, a job with no base, a source
that cannot be read, or a value that is none of the three names counts as
confirm. A source with no file, or with no value for the key, gives none.
The reads of the project file are not bounded by the pass's deadline (as
fetches are not): a read cut off by it would count as confirm and park a job
that has none. Nothing is kept between reads: every resolver reads the four sources again,
so a key changed between two passes is seen by the second (R40). A caller
that needs one read per pass builds one resolver and passes it on.

API:
  VALUES, WRITE_KINDS
  base_ref(job) -> "refs/remotes/origin/<base>" or None
  fetch_base(main, base, fdir=None) -> (ok, reason)
  read_at(main, ref, path, fdir=None) -> (bytes or None, problem or None)
  bootstrap_settings(paths, base, at=None) -> {"commands", "copy", "rerunOn": [str]}
      (BootstrapUnreadable)
  gate_settings(paths, base_sha) -> {"commands", "timeout_seconds",
      "protected_paths", "auth_paths", "blob", "problem"}
  review_routing(paths) -> {"models": {"low", "medium", "high"}, "strongest"}
  resolver(main, base_ref, fdir=None) -> Tiers, a callable tiers(key) with
      .base_problem: None, "no_base", "ref_unresolved <ref>" or
      "project_unreadable <reason>" (the caller prints BASE_REF_UNRESOLVED or
      BASE_FETCH_FAILED); .problems: every source that counted as confirm
  resolve(main, base_ref, key, fdir=None) -> "autonomous"|"journal"|"confirm"
  path_keys(state) -> [key]
  confirm_path_keys(main, base_ref, job, tiers=None, fdir=None) -> [key]
  tier_confirm_blocking(main, base_ref, job, tiers=None, fdir=None) -> bool
  intent_key_not_confirm(main, base_ref, job, tiers=None, fdir=None) -> bool
  confirm_writes(writes, job, tiers, fdir=None) -> [key]

main is the main checkout's top; fdir is the factory directory F (default:
<main>/<runtime dir>/factory, which must exist, since the engine's git keeps
its empty config there; confirm_writes, which takes no main, finds the main
checkout from the working directory). Where a function takes tiers, a
callable tiers(key) -> value, it is used in place of a new resolver.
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
import shutil
import subprocess
import tempfile
import unicodedata

import _flow_factory as ff
import _flow_factory_git as fgit

VALUES = ("autonomous", "journal", "confirm")
_RANK = {v: i for i, v in enumerate(VALUES)}
PROJECT_PATH = ".claude/settings.flow.json"

# The keys of the blocking writes left on the path to ready, by state (design
# execution_model L46-L53; T:facts.tier_confirm_blocking). The design lists
# each stage's own writes; a job parks before it spends anything when any
# write still ahead of it is confirm (github_writes_and_tiers L68: with
# tiers.push confirm a job no longer spends its spec and build budget only to
# park at the push), so a state's keys are those of its own stage and every
# later one, each key once at its first use, in the design's stage order:
# prepare, open_pr, review/rework/sync/resolve, ready, approve. push and
# prCreate are on the path: the engine makes both writes, the push of the
# job branch and the pull request.
_FROM_PREPARE = ("issueAssign", "issueUpdate", "push", "prCreate")
_FROM_OPEN_PR = ("push", "prCreate", "issueUpdate")
_FROM_REVIEW = ("push", "issueUpdate")
_FROM_READY = ("issueUpdate",)
PATH_KEYS = {
    "intake": _FROM_PREPARE, "prepare": _FROM_PREPARE,
    "spec": _FROM_OPEN_PR, "build": _FROM_OPEN_PR, "open_pr": _FROM_OPEN_PR,
    "gate": _FROM_REVIEW, "review": _FROM_REVIEW, "rework": _FROM_REVIEW,
    "sync": _FROM_REVIEW, "resolve": _FROM_REVIEW,
    "ready": _FROM_READY, "approve": _FROM_READY,
}

# The write kinds of rules.blocking_write.kinds and their tier keys (plan
# 5.3, design github_writes_and_tiers L58-L64). "PR create or edit" is
# prCreate for a job with no PR and issueUpdate for one with a PR (T:21).
WRITE_KINDS = {
    "assignment": "issueAssign",
    "in-progress label": "issueUpdate",
    "push": "push",
    "PR create or edit": None,
    "review marker": "issueUpdate",
    "resolution marker": "issueUpdate",
    "replies": "issueUpdate",
    "ready mark": "issueUpdate",
    "undo of ready": "issueUpdate",
}

# The branch name check lives in the git module beside the fetch that uses
# it; _branch_ok stays as its name here (bin/_flow_factory.py calls it).
_branch_ok = fgit.branch_ok


def base_ref(job):
    """refs/remotes/origin/<base> for the job's recorded base branch, or None
    when it has none or the name is not one the engine reads."""
    base = job.get("base") if isinstance(job, dict) else None
    return f"refs/remotes/origin/{base}" if _branch_ok(base) else None


def _fdir(main, fdir):
    return fdir if fdir is not None else os.path.join(main, ff.factory_rel(main))


def fetch_base(main, base, fdir=None):
    """Fetch origin's <base> into refs/remotes/origin/<base> of the main
    checkout with the engine's git, through fgit.fetch_origin (design
    worker_github_access L10). (True, "") or (False, reason); a name that is
    not a branch name is refused with no git run."""
    if not _branch_ok(base):
        return False, f"base_invalid {base!r}"
    return fgit.fetch_origin(main, [base], _fdir(main, fdir))


class _Unreadable(Exception):
    pass


# The name callers outside this module catch (read_at's refusals).
Unreadable = _Unreadable


class BootstrapUnreadable(Exception):
    """bootstrap_settings could not read a source; the text says which and
    why."""


def _tiers_of(text, name):
    """The tiers object of a settings file's text: a dict, or {} when the
    file has none; _Unreadable when the text is not a JSON object or its
    tiers is not an object."""
    try:
        doc = json.loads(text)
    except ValueError as e:
        raise _Unreadable(f"{name}: not JSON ({e.msg})")
    if not isinstance(doc, dict):
        raise _Unreadable(f"{name}: not a JSON object")
    tiers = doc.get("tiers")
    if tiers is None:
        return {}
    if not isinstance(tiers, dict):
        raise _Unreadable(f"{name}: tiers is not an object")
    return tiers


def _read_file(path, name):
    """The tiers of the file at path; {} when there is none."""
    if not path or not os.path.lexists(path):
        return {}
    try:
        with open(path, encoding="utf-8") as f:
            text = f.read()
    except (OSError, UnicodeDecodeError) as e:
        raise _Unreadable(f"{name}: {type(e).__name__}")
    return _tiers_of(text, name)


def _cascade_run(main, flag):
    """The stdout and stderr of cascade-resolve.sh <flag>, run in the main
    checkout as jobs.setting runs it; _Unreadable when it fails."""
    cmd = [os.path.join(ff.BIN_DIR, "cascade-resolve.sh"), flag]
    env = dict(os.environ, CLAUDE_PLUGIN_ROOT=ff.PLUGIN_ROOT)
    try:
        p = subprocess.run(cmd, cwd=main, capture_output=True, text=True, timeout=30, env=env,
                           stdin=subprocess.DEVNULL)
    except (OSError, subprocess.SubprocessError) as e:
        raise _Unreadable(f"cascade-resolve.sh {flag}: {type(e).__name__}")
    if p.returncode != 0:
        raise _Unreadable(f"cascade-resolve.sh {flag}: exited {p.returncode}")
    return p.stdout, p.stderr


def _cascade(main, flag):
    return _cascade_run(main, flag)[0]


def _local_path(main):
    out = _cascade(main, "--repo-settings-paths")
    parts = out.split("\0")
    if len(parts) < 2 or not parts[0]:
        raise _Unreadable("cascade-resolve.sh --repo-settings-paths: no local path")
    return parts[0] if os.path.isabs(parts[0]) else os.path.join(main, parts[0])


# The line cascade-resolve.sh writes to stderr when it ignores the
# FLOW_USER_SETTINGS the person set (_cr_user_value): only the resolver reads
# that variable and decides whether it counts.
_USER_SETTINGS_IGNORED = "cascade-resolve: WARN: ignoring FLOW_USER_SETTINGS:"


# Where cascade-resolve.sh looks for the user settings file when it does
# not take a FLOW_USER_SETTINGS: below the home --user-home prints.
_USER_DEFAULT = (".claude", "settings.flow.json")


def _user_path_named(main):
    """(the user settings file cascade-resolve.sh reads or None, why a
    caller must not read the user tier as the person's settings, or None).
    why is "user_settings_ignored" when the resolver ignored a
    FLOW_USER_SETTINGS the person set, and "user_file_not_regular" when it
    names no file while something that is not a regular file (a symbolic
    link to nothing, a folder) is at the default place under the home
    cascade-resolve.sh --user-home prints: the resolver reads only a regular
    file there and says nothing, so the person's settings would be dropped
    with no warning. A symbolic link to a regular file is read, as the
    resolver reads it."""
    out, err = _cascade_run(main, "--user-settings-path")
    path = out.strip("\n") or None
    if any(line.startswith(_USER_SETTINGS_IGNORED) for line in err.splitlines()):
        return path, "user_settings_ignored"
    if path is None:
        home = _cascade(main, "--user-home").strip("\n")
        if not os.path.isabs(home):
            raise _Unreadable("cascade-resolve.sh --user-home: no absolute path")
        # The resolver prints the default place whenever a regular file is
        # there (a symbolic link to one included), so anything it left out
        # is not one.
        if os.path.lexists(os.path.join(home, *_USER_DEFAULT)):
            return None, "user_file_not_regular"
    return path, None


def _user_path(main):
    """The user settings file cascade-resolve.sh reads, or None.
    _Unreadable("user_settings_ignored") when it ignored a FLOW_USER_SETTINGS
    the person set (a folder, a relative path, a path inside the repository,
    a file that does not exist): the file it would read instead is not the
    one they meant, so a caller must not read it as their settings.
    _Unreadable("user_file_not_regular") when the default user settings file
    is there but is not a regular file (_user_path_named). Each caller fails
    closed on either: gate_settings is unreadable, bootstrap_settings is
    refused, and Tiers counts the user source as confirm."""
    path, why = _user_path_named(main)
    if why:
        raise _Unreadable(why)
    return path


def _folded(name):
    """name as a file system that ignores case and normalisation compares
    it: full Unicode case folding, so the long s (U+017F) reads as s and the
    ligature U+FB02 as fl, as APFS was found to do."""
    return unicodedata.normalize("NFD", unicodedata.normalize("NFD", name).casefold())


def _checkout_paths(F, main, commit, ref):
    """The [mode, id, stage, path] of every path a checkout of commit writes,
    from git read-tree into a temporary index (removed afterwards) and git
    ls-files. A walk of the commit's trees by name could miss what a checkout
    still writes: a top-level entry whose own name is
    '.claude/settings.flow.json', or two '.claude' trees in one tree, which a
    checkout merges (both probed with git 2.55.0, 2026-11-19). A commit
    read-tree refuses ('..' or '.git' as a name) is refused here too. fgit
    runs git with no hooks and no fsmonitor; split and sparse index are off,
    so the index is one plain file in the temporary directory."""
    tmp = tempfile.mkdtemp(prefix="flow-tiers-index-")
    try:
        env = {"GIT_INDEX_FILE": os.path.join(tmp, "index")}
        cfg = ["-c", "core.splitIndex=false", "-c", "index.sparse=false", "-c", "core.sparseCheckout=false"]
        rc, _, err = fgit.git(F, cfg + ["read-tree", commit], main, extra_env=env)
        if rc != 0:
            raise _Unreadable(f"project: git read-tree {ff.exit_text(rc, ff.first_text(err))} at {ref}")
        # ls-files lists only the paths under its working directory, so it
        # runs at the checkout's top, wherever in the checkout main is.
        rc, out, err = fgit.git(F, ["rev-parse", "--show-toplevel"], main)
        top = out.rstrip("\n")
        if rc != 0 or not os.path.isabs(top):
            raise _Unreadable(f"project: git rev-parse --show-toplevel {ff.exit_text(rc, ff.first_text(err))}")
        rc, out, err = fgit.git(F, cfg + ["ls-files", "-s", "-z"], top, extra_env=env)
        if rc != 0:
            raise _Unreadable(f"project: git ls-files {ff.exit_text(rc, ff.first_text(err))}")
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    entries = []
    for entry in out.split("\0"):
        if not entry:
            continue
        meta, tab, path = entry.partition("\t")
        fields = meta.split(" ")
        if not tab or len(fields) != 3 or not re.fullmatch(r"[0-9a-f]{40,64}", fields[1]):
            raise _Unreadable(f"project: git ls-files printed an entry it should not at {ref}")
        entries.append(fields + [path])
    return entries


def _entry_at(parts, want, ref, label):
    """True when the checkout entry parts is the file want, None when it is
    unrelated; _Unreadable when a checkout could find another entry under
    want's name, or want's place holds no regular file (see read_at)."""
    shown = "/".join(want)
    for i, w in enumerate(want):
        if _folded(parts[i]) != _folded(w):
            return None
        if i == len(parts) - 1 and i < len(want) - 1:
            if parts == want[:i + 1]:
                raise _Unreadable(f"{label}: {'/'.join(want[:i + 1])} at {ref} is not a directory")
            raise _Unreadable(f"{label}: an entry at {ref} is named {'/'.join(want[:i + 1])} only on a "
                              "case-insensitive file system")
    if parts[:len(want)] != want:
        raise _Unreadable(f"{label}: an entry at {ref} is named {shown} only on a case-insensitive file system")
    if len(parts) > len(want):
        raise _Unreadable(f"{label}: {shown} at {ref} is not a regular file")
    return True


def read_at(main, ref, path, fdir=None, label="project"):
    """The bytes of the file at path (relative, '/'-separated) in commit ref,
    through the engine's git in the main checkout. Returns (data, problem):
    (None, None) when the commit has no such file; (None, "ref_unresolved
    <ref>") when ref does not resolve to a commit. _Unreadable (text starting
    with label) for anything else that fails.

    The file is the entry a checkout writes at exactly path
    (_checkout_paths), and only a regular file (mode 100644 or 100755) is
    read: a symbolic link would be read as its target's text, a submodule as
    no file. Refused instead:
    - an entry at one of path's folders itself (a symbolic link, file or
      submodule): git lists nothing under it, while a checkout can find the
      file through a link;
    - an entry below path (a directory there);
    - any other entry whose names fold to path's names, or to the names of
      one of its folders: a checkout on a file system that ignores case
      (macOS by default) finds it under the expected name. _folded
      normalises Unicode as well.
    read-tree of one commit lists each path once, at stage 0: two entries at
    one path (two '.claude' trees that both hold the file, or the
    slash-named entry beside a '.claude' tree) leave the one a checkout
    writes."""
    want = path.split("/")
    if not want or any(not w or w in (".", "..") for w in want):
        raise ValueError(f"read_at path {path!r}")
    try:
        F = _fdir(main, fdir)
        rc, out, err = fgit.git(F, ["rev-parse", "--verify", "-q", f"{ref}^{{commit}}"], main)
        if rc is None:
            raise _Unreadable(f"{label}: git rev-parse {ff.exit_text(rc, ff.first_text(err))}")
        commit = out.strip()
        if rc != 0 or not re.fullmatch(r"[0-9a-f]{40,64}", commit):
            return None, f"ref_unresolved {ref}"
        found = None
        for mode, oid, _stage, entry in _checkout_paths(F, main, commit, ref):
            if _entry_at(entry.split("/"), want, ref, label):
                found = (mode, oid)
        if found is None:
            return None, None
        mode, oid = found
        if mode not in ("100644", "100755"):
            raise _Unreadable(f"{label}: {path} at {ref} is not a regular file")
        rc, out, err = fgit.git(F, ["cat-file", "blob", oid], main)
        if rc != 0:
            raise _Unreadable(f"{label}: git cat-file {ff.exit_text(rc, ff.first_text(err))}")
    except (fgit.GitFailed, ff.Refused) as e:
        raise _Unreadable(f"{label}: {e}")
    return out.encode("utf-8", "surrogateescape"), None


def _project_at(main, ref, fdir):
    """The tiers of the project file in commit ref (read_at); {} when the
    commit has no such file. Returns (tiers, problem): problem
    "ref_unresolved <ref>" when ref does not resolve to a commit;
    _Unreadable for anything else that fails."""
    data, problem = read_at(main, ref, PROJECT_PATH, fdir)
    if problem or data is None:
        return {}, problem
    return _tiers_of(data.decode("utf-8", "surrogateescape"), f"{ref}:{PROJECT_PATH}"), None


# The three view-B keys and the type each must have: a list of non-empty
# strings (schema.json flow.factory.bootstrap).
BOOTSTRAP_KEYS = ("commands", "copy", "rerunOn")


def bootstrap_settings(paths, base, at=None):
    """The bootstrap settings of view B (design settings_keys L43): the
    project file at refs/remotes/origin/<base> in the main checkout (after
    the engine's fetch), or at the commit at when it is given, and the user
    file, never the local file, the clone or the job branch. at lets a caller
    read both bootstrap and gate settings at one base commit, so a fetch by
    another process in between cannot change what it reads. {"commands": [...], "copy": [...], "rerunOn": [...]},
    each the project's entries, then the user's, without duplicates. The one
    reader of bootstrap.* (design-step invariants). BootstrapUnreadable when
    base is not a branch name, the ref does not resolve, either file cannot
    be read or is not a JSON object, a value is not a list of non-empty
    strings, the cascade ignored the FLOW_USER_SETTINGS the person set
    (user_settings_ignored, _user_path), or the default user settings file
    is not a regular file (user_file_not_regular, _user_path); a file or
    section that is absent gives no entries."""
    # The settings read here, by their full names (the one place in bin/
    # that names them; references/gate-configuration.md lists them).
    names = ("flow.factory.bootstrap.commands", "flow.factory.bootstrap.copy", "flow.factory.bootstrap.rerunOn")
    if tuple(x.rsplit(".", 1)[1] for x in names) != BOOTSTRAP_KEYS:
        raise BootstrapUnreadable("bootstrap keys out of step")
    if not _branch_ok(base):
        raise BootstrapUnreadable(f"base_invalid {base!r}")
    if at is not None and not (isinstance(at, str) and _HEX_SHA.fullmatch(at)):
        raise BootstrapUnreadable(f"at_invalid {at!r}")
    ref = at if at is not None else f"refs/remotes/origin/{base}"

    def section(text, src):
        try:
            doc = json.loads(text)
        except ValueError as e:
            raise BootstrapUnreadable(f"{src}: not JSON ({e.msg})")
        node = doc
        for name in ("flow", "factory", "bootstrap"):
            if not isinstance(node, dict):
                raise BootstrapUnreadable(f"{src}: not a JSON object at {name}")
            node = node.get(name)
            if node is None:
                return {}
        if not isinstance(node, dict):
            raise BootstrapUnreadable(f"{src}: bootstrap is not an object")
        for key, value in node.items():
            if key not in BOOTSTRAP_KEYS:
                raise BootstrapUnreadable(f"{src}: bootstrap.{key} is not a bootstrap key")
            if not isinstance(value, list) or not all(isinstance(v, str) and v for v in value):
                raise BootstrapUnreadable(f"{src}: bootstrap.{key} is not a list of non-empty strings")
        return node

    try:
        data, problem = read_at(paths.main, ref, PROJECT_PATH, paths.fdir)
    except _Unreadable as e:
        raise BootstrapUnreadable(str(e))
    if problem:
        raise BootstrapUnreadable(problem)
    try:
        project = {} if data is None else section(data.decode("utf-8"), f"{ref}:{PROJECT_PATH}")
    except UnicodeDecodeError:
        raise BootstrapUnreadable(f"{ref}:{PROJECT_PATH}: not UTF-8")
    try:
        user_path = _user_path(paths.main)
    except _Unreadable as e:
        raise BootstrapUnreadable(str(e))
    user = {}
    if user_path and os.path.lexists(user_path):
        try:
            with open(user_path, encoding="utf-8") as f:
                user = section(f.read(), "user")
        except (OSError, UnicodeDecodeError) as e:
            raise BootstrapUnreadable(f"user: {type(e).__name__}")
    out = {}
    for key in BOOTSTRAP_KEYS:
        joined = []
        for value in project.get(key, []) + user.get(key, []):
            if value not in joined:
                joined.append(value)
        out[key] = joined
    return out


_HEX_SHA = re.compile(r"[0-9a-f]{40}([0-9a-f]{24})?")

# A protectedPaths entry with one of these characters cannot be one Edit(...)
# argument of the worker's variadic --disallowedTools, which a comma, white
# space or a parenthesis would split, and a leading - would read as an option.
_PATTERN_CHARS = re.compile(r"[\s,()]")


def _pattern_problem(pattern):
    """Why a protectedPaths entry is refused, or None. Besides the characters
    above, refused: a shape that never matches a repository-relative path
    under glob.translate (empty, starting with / or ./, ending with /, or a
    . or .. path segment), so a person who writes secret/ or /secret/** from
    .gitignore habit is told instead of getting no protection."""
    if not isinstance(pattern, str):
        return "is not a string"
    if _PATTERN_CHARS.search(pattern) or pattern.startswith("-"):
        return "holds a comma, white space, a parenthesis or a leading -"
    if not pattern or pattern.startswith("/") or pattern.endswith("/"):
        return "is empty, starts with / or ends with /"
    if any(seg in (".", "..") for seg in pattern.split("/")):
        return "holds a . or .. path segment"
    return None


def gate_settings(paths, base_sha):
    """The gate settings of view B (design-step E-03): the project file at
    the commit base_sha in the main checkout (read_at) and the user file,
    never the local file, the clone or the job branch. Returns
    {"commands", "timeout_seconds", "protected_paths", "auth_paths", "blob",
    "problem"}:
    - commands: the project's gate.commands, then the user's, a later
      duplicate dropped;
    - timeout_seconds: the larger of the two gate.timeoutSeconds, None when
      neither sets it (no default: unset means no per-command limit);
    - protected_paths: the project's protectedPaths and the user's, joined,
      each once;
    - auth_paths: the project's authPaths, then the user's, a later
      duplicate dropped (#359 design-step F-04; the auth category's paths);
    - blob: the blob id of the project file at base_sha, or "none";
    - problem: None; "absent" when base_sha has no project file (the user
      file's values are kept); or "unreadable <why>" when base_sha is not a
      commit SHA or does not resolve, read_at refuses the file (a git
      failure, an entry that is not a regular file), either file is not
      JSON, a value has the wrong type, a protectedPaths or authPaths
      entry in either file is refused (_pattern_problem), the cascade
      ignored the FLOW_USER_SETTINGS the person set ("unreadable
      user_settings_ignored", _user_path), or the default user settings
      file is not a regular file ("unreadable user_file_not_regular",
      _user_path). With "unreadable"
      every list is
      empty, timeout_seconds is None and blob is "none": an unreadable file
      never gives a smaller protected set, since protected_sets raises on
      it."""
    # The settings read here, by their full names (the one place in bin/
    # that names them; references/gate-configuration.md lists them).
    names = ("flow.factory.gate.commands", "flow.factory.gate.timeoutSeconds", "flow.factory.protectedPaths",
             "flow.factory.authPaths")

    def unreadable(why):
        return {"commands": [], "timeout_seconds": None, "protected_paths": [], "auth_paths": [], "blob": "none",
                "problem": f"unreadable {why}"}

    class _Bad(Exception):
        pass

    def section(text, src):
        """(commands, timeout or None, protected, auth) of one file's text."""
        try:
            doc = json.loads(text)
        except ValueError as e:
            raise _Bad(f"{src}: not JSON ({e.msg})")
        node = doc
        for name in ("flow", "factory"):
            if not isinstance(node, dict):
                raise _Bad(f"{src}: not a JSON object at {name}")
            node = node.get(name)
            if node is None:
                return [], None, [], []
        if not isinstance(node, dict):
            raise _Bad(f"{src}: flow.factory is not an object")
        gate = node.get(names[0].split(".")[2])
        protected = node.get(names[2].rsplit(".", 1)[1])
        auth = node.get(names[3].rsplit(".", 1)[1])
        commands, timeout = [], None
        if gate is not None:
            if not isinstance(gate, dict):
                raise _Bad(f"{src}: gate is not an object")
            keys = tuple(x.rsplit(".", 1)[1] for x in names[:2])
            for key in gate:
                if key not in keys:
                    raise _Bad(f"{src}: gate.{key} is not a gate key")
            commands = gate.get(keys[0], [])
            if not isinstance(commands, list) or not all(isinstance(c, str) and c for c in commands):
                raise _Bad(f"{src}: gate.commands is not a list of non-empty strings")
            timeout = gate.get(keys[1])
            if timeout is not None and (isinstance(timeout, bool) or not isinstance(timeout, int)
                                        or not 1 <= timeout <= 86400):
                raise _Bad(f"{src}: gate.timeoutSeconds is not a whole number from 1 to 86400")
        lists = []
        for key, value in (("protectedPaths", protected), ("authPaths", auth)):
            if value is None:
                value = []
            if not isinstance(value, list):
                raise _Bad(f"{src}: {key} is not a list")
            for entry in value:
                why = _pattern_problem(entry)
                if why:
                    raise _Bad(f"{src}: {key} entry {entry!r} {why}")
            lists.append(value)
        return commands, timeout, lists[0], lists[1]

    if not (isinstance(base_sha, str) and _HEX_SHA.fullmatch(base_sha)):
        return unreadable(f"base_sha_invalid {base_sha!r}")
    src = f"{base_sha}:{PROJECT_PATH}"
    try:
        data, problem = read_at(paths.main, base_sha, PROJECT_PATH, paths.fdir)
    except _Unreadable as e:
        return unreadable(str(e))
    if problem:
        return unreadable(problem)
    try:
        if data is None:
            project = ([], None, [], [])
        else:
            try:
                project = section(data.decode("utf-8"), src)
            except UnicodeDecodeError:
                raise _Bad(f"{src}: not UTF-8")
        try:
            user_path = _user_path(paths.main)
        except _Unreadable as e:
            raise _Bad(str(e))
        user = ([], None, [], [])
        if user_path and os.path.lexists(user_path):
            try:
                with open(user_path, encoding="utf-8") as f:
                    user = section(f.read(), "user")
            except (OSError, UnicodeDecodeError) as e:
                raise _Bad(f"user: {type(e).__name__}")
    except _Bad as e:
        return unreadable(str(e))

    def joined(a, b):
        out = []
        for value in a + b:
            if value not in out:
                out.append(value)
        return out

    timeouts = [t for t in (project[1], user[1]) if t is not None]
    blob = "none"
    if data is not None:
        # The blob id git gives these bytes, in the object format the length
        # of base_sha names, computed here rather than asked of git by path,
        # since read_at chose the entry a checkout writes.
        algo = hashlib.sha1 if len(base_sha) == 40 else hashlib.sha256
        blob = algo(b"blob %d\0" % len(data) + data).hexdigest()
    return {"commands": joined(project[0], user[0]), "timeout_seconds": max(timeouts) if timeouts else None,
            "protected_paths": joined(project[2], user[2]), "auth_paths": joined(project[3], user[3]), "blob": blob,
            "problem": "absent" if data is None else None}


# The model names a review dispatch takes (commands/review.md accepts these
# five for an Agent dispatch's model).
ROUTING_MODELS = ("haiku", "sonnet", "opus", "fable", "inherit")
_ROUTING_LEVELS = ("low", "medium", "high")
# A value a WARN line can carry as it is; any other value is shown as JSON,
# so a value cannot start a line of its own.
_PLAIN_VALUE = re.compile(r"[A-Za-z0-9._-]{1,64}")


def _shown(value):
    return value if isinstance(value, str) and _PLAIN_VALUE.fullmatch(value) else json.dumps(value)


def review_routing(paths):
    """The review.routing settings (#359 design-step F-05): read from the
    user settings file only (_user_path), never from the main checkout's
    project or local file, a job clone's files, jobs.setting or the
    cascade's value mode, since only the user may make a review lighter.
    Returns {"models": {"low", "medium", "high"}, "strongest"}, each a name
    of ROUTING_MODELS.

    A key the user file leaves out (or sets to null) takes the plugin's
    settings.json value. A value that is not one of ROUTING_MODELS takes the
    plugin's value, and "WARN review_routing_invalid key=<key> value=<value>"
    goes to stderr (a key review.routing does not have gets the same line
    and is not used). When the user file cannot be read (cascade-resolve.sh
    fails, it does not give back a FLOW_USER_SETTINGS that is set, the
    default user settings file is there but is not a regular file, the file
    is not UTF-8 JSON, or review, routing or models is not an object) or the
    plugin's own values cannot be read, every model is the plugin's
    strongest ("opus" when the plugin file gives none) and "WARN
    review_routing_unreadable why=<why>" goes to stderr: an unreadable file
    must never give a lighter review than the one the user chose."""
    # The settings read here, by their full names (the one place in bin/
    # that names them; references/gate-configuration.md lists them).
    names = ("review.routing.models.low", "review.routing.models.medium", "review.routing.models.high",
             "review.routing.strongest")
    keys = tuple(x.split(".", 2)[2] for x in names)

    class _Bad(Exception):
        pass

    def routing_of(doc, src):
        """The review.routing object of one settings document, {} when it
        has none; _Bad when a level on the way is not an object."""
        if not isinstance(doc, dict):
            raise _Bad(f"{src}_not_object")
        node = doc
        for name in ("review", "routing"):
            node = node.get(name)
            if node is None:
                return {}
            if not isinstance(node, dict):
                raise _Bad(f"{src}_{name}_not_object")
        models = node.get("models")
        if models is not None and not isinstance(models, dict):
            raise _Bad(f"{src}_models_not_object")
        return node

    def flat(node):
        """{key: value} for the keys of names a routing object sets (a null
        value counts as not set), and the keys it holds that are not
        settings, as [(key, value)]."""
        got, extra = {}, []
        for k, v in node.items():
            if k == "models":
                for m, mv in (v or {}).items():
                    key = f"models.{m}"
                    if key not in keys:
                        extra.append((key, mv))
                    elif mv is not None:
                        got[key] = mv
            elif k not in keys:
                extra.append((k, v))
            elif v is not None:
                got[k] = v
        return got, extra

    def heaviest(why, strongest):
        print(f"WARN review_routing_unreadable why={why}", file=sys.stderr)
        return {"models": {level: strongest for level in _ROUTING_LEVELS}, "strongest": strongest}

    try:
        with open(os.path.join(ff.PLUGIN_ROOT, "settings.json"), encoding="utf-8") as f:
            plugin, _ = flat(routing_of(json.load(f), "plugin"))
        if any(plugin.get(k) not in ROUTING_MODELS for k in keys):
            raise _Bad("plugin_defaults_missing")
    except (OSError, UnicodeDecodeError, ValueError, _Bad) as e:
        why = str(e) if isinstance(e, _Bad) else f"plugin_{type(e).__name__}"
        return heaviest(why, "opus")
    strongest = plugin["strongest"]
    try:
        try:
            user_path, why = _user_path_named(paths.main)
        except _Unreadable:
            raise _Bad("user_path_unreadable")
        if why:
            # The cascade ignored the file the person named (a folder, a
            # relative path, a path inside the repository), so the file it
            # would read is not the one they meant; or the default user
            # file is there but is not a regular file, which the cascade
            # skips with no warning.
            raise _Bad(why)
        user = {}
        if user_path and os.path.lexists(user_path):
            try:
                with open(user_path, encoding="utf-8") as f:
                    text = f.read()
            except (OSError, UnicodeDecodeError) as e:
                raise _Bad(f"user_{type(e).__name__}")
            try:
                doc = json.loads(text)
            except ValueError:
                raise _Bad("user_not_json")
            user, extra = flat(routing_of(doc, "user"))
            for k, v in extra:
                print(f"WARN review_routing_invalid key={_shown(k)} value={_shown(v)}", file=sys.stderr)
    except _Bad as e:
        return heaviest(str(e), strongest)
    out = {}
    for k in keys:
        value = user.get(k, plugin[k])
        if value not in ROUTING_MODELS:
            print(f"WARN review_routing_invalid key={k} value={_shown(value)}", file=sys.stderr)
            value = plugin[k]
        out[k] = value
    return {"models": {level: out[f"models.{level}"] for level in _ROUTING_LEVELS}, "strongest": out["strongest"]}


class Tiers:
    """The four sources, read once when made. Call it with a key."""

    def __init__(self, main, base_ref, fdir=None):
        self.base_problem = None
        self.problems = []
        self.sources = {}
        if base_ref is None:
            self.base_problem = "no_base"
            self.sources["project"] = None
        else:
            try:
                tiers, problem = _project_at(main, base_ref, fdir)
                self.base_problem = problem
                self.sources["project"] = None if problem else tiers
            except _Unreadable as e:
                self.base_problem = f"project_unreadable {e}"
                self.sources["project"] = None
        if self.sources["project"] is None:
            self.problems.append(f"project {self.base_problem}")
        for name, path_of in (("local", _local_path), ("user", _user_path),
                              ("plugin", lambda _m: os.path.join(ff.PLUGIN_ROOT, "settings.json"))):
            try:
                self.sources[name] = _read_file(path_of(main), name)
            except _Unreadable as e:
                self.sources[name] = None
                self.problems.append(str(e))

    def __call__(self, key):
        found = []
        for name in ("project", "local", "user", "plugin"):
            tiers = self.sources[name]
            if tiers is None:
                found.append("confirm")
                continue
            value = tiers.get(key)
            if value is None:
                continue
            found.append(value if isinstance(value, str) and value in _RANK else "confirm")
        if not found:
            return "confirm"
        return max(found, key=_RANK.__getitem__)


def resolver(main, base_ref, fdir=None):
    """A Tiers over the four sources as they are now."""
    return Tiers(main, base_ref, fdir)


def resolve(main, base_ref, key, fdir=None):
    """The strictest value of key over the four sources, read now."""
    return Tiers(main, base_ref, fdir)(key)


def path_keys(state):
    """The tier keys of the blocking writes left on the path to ready from
    state; ValueError for a state with no such path."""
    if state not in PATH_KEYS:
        raise ValueError(f"no tier path for state {state!r}")
    return list(PATH_KEYS[state])


def _job_path_keys(job):
    state = job.get("state")
    if state == "waiting_operator":
        # A parked job resumes into resume_state; rows 41b and 41p read the
        # keys left on that path. Every park row records a resume state that
        # has one (T: records.resume_state of the rows into waiting_operator);
        # a job.json without one, or with another, reads every key any path
        # has, so the park is kept rather than the pass failing on the fact.
        state = job.get("resume_state")
        return list(PATH_KEYS.get(state, _FROM_PREPARE))
    return path_keys(state)


def confirm_path_keys(main, base_ref, job, tiers=None, fdir=None):
    """The keys on the job's path that resolve to confirm, in path order
    (the list row 40b records as pending_keys)."""
    keys = _job_path_keys(job)
    tiers = tiers or Tiers(main, base_ref, fdir)
    return [k for k in keys if tiers(k) == "confirm"]


def tier_confirm_blocking(main, base_ref, job, tiers=None, fdir=None):
    """True exactly when confirm_path_keys is not empty."""
    return bool(confirm_path_keys(main, base_ref, job, tiers, fdir))


def intent_key_not_confirm(main, base_ref, job, tiers=None, fdir=None):
    """True when the job has a pending intent with at least one key and none
    of its keys resolves to confirm; False otherwise, with nothing read when
    there is no pending intent."""
    intent = job.get("pending_intent")
    if not isinstance(intent, dict):
        return False
    keys = intent.get("key")
    if not isinstance(keys, list) or not keys:
        return False
    tiers = tiers or Tiers(main, base_ref, fdir)
    return all(tiers(k) != "confirm" for k in keys)


def _round_of(job):
    r = job.get("round")
    return r if isinstance(r, int) and not isinstance(r, bool) and r >= 0 else 0


def reply_lines(jdir, directive):
    """The lines of the engine copy J/review/<directive>/replies.jsonl, in
    order, each {"comment_id", "body_file"}; none when the copy is missing
    or does not read as replies_lines reads it."""
    if not isinstance(directive, str) or not re.fullmatch(r"[0-9a-z_-]+", directive):
        return []
    import _flow_factory_spec as fspec
    try:
        with open(os.path.join(jdir, "review", directive, "replies.jsonl"), "rb") as fh:
            return fspec.replies_lines(fh.read())
    except (OSError, ff.Refused):
        return []


def reply_targets(jdir, job, directive):
    """The replies step 4 of the stage's writes posts for a rework result
    (#359 design-step F-12, F-17): the reply_lines whose comment_id is in
    the inline list of the launch's J/round-<k>/feedback-<directive>.json
    (k the job's round). Only that file names the ids the launch listed:
    pr-feedback.md quotes other people's text, so an id is never read
    from it. A feedback file that is missing or does not parse as
    {"inline": [<id>, ...]} lists nothing, so no reply is posted."""
    lines = reply_lines(jdir, directive)
    if not lines:
        return []
    try:
        with open(os.path.join(jdir, f"round-{_round_of(job)}", f"feedback-{directive}.json"),
                  encoding="utf-8") as fh:
            listed = json.load(fh)
    except (OSError, ValueError):
        return []
    inline = listed.get("inline") if isinstance(listed, dict) else None
    if not isinstance(inline, list):
        return []
    ids = {x for x in inline if isinstance(x, int) and not isinstance(x, bool) and x > 0}
    return [x for x in lines if x["comment_id"] in ids]


def _sent_markers(jdir, job, directive):
    """(marks, comment ids): the markers (review, resolution) of the sent
    pr_review and pr_comment items of the job for directive, and the
    comment ids its sent pr_reply items answer. An item counts when its
    intent_recorded line has the job, a marker kind, the directive and the
    kind's marker (as _drop_marker_leftovers matches them) and sent_item
    accepts it (a write_recorded line names it)."""
    import _flow_factory_github as github
    key = job.get("key")
    marks, replied = set(), set()
    outbox = os.path.join(jdir, "outbox")
    try:
        found = [] if os.path.islink(outbox) else github._job_items(outbox, key)
    except OSError:
        found = []
    recs = github._records(os.path.join(jdir, "events.jsonl")) if found else {}
    for _, path, _ in found:
        iid = os.path.basename(path)[:-len(".json")]
        d = recs.get(iid)
        kind = d.get("kind") if isinstance(d, dict) else None
        if kind not in github.MARKER_KINDS or d.get("job") != key or d.get("directive") != directive \
                or d.get("marker") != github.MARKER_OF[kind]:
            continue
        item = github.sent_item(jdir, iid, key)
        if item is None:
            continue
        if kind == "pr_reply":
            try:
                replied.add(github._target(kind, item.get("argv"))["comment"])
            except ValueError:
                continue
        else:
            marks.add(d["marker"])
    return marks, replied


def sent_replies(jdir, job, directive):
    """The comment ids the job's sent pr_reply items for directive answer."""
    return _sent_markers(jdir, job, directive)[1]


def _marker_cover(jdir, job, directive):
    """The marker write kinds the job has made for the stage result of
    directive (design-step F-17): review marker and resolution marker when
    the ledger holds an entry of that kind for the directive, or a sent
    item of that kind, directive and marker exists (_sent_markers), so a
    release whose ledger write a stop lost is not held again; replies when
    every reply reply_targets names has a sent pr_reply for the directive
    and that comment id, the empty set included."""
    import _flow_factory_markers as markers
    out = set()
    try:
        names = os.listdir(jdir)
    except OSError:
        names = []
    for name in names:
        if not re.fullmatch(r"round-(0|[1-9][0-9]*)", name):
            continue
        try:
            entries = markers._read_ledger(os.path.join(jdir, name, markers.LEDGER))
        except markers.LedgerUnreadable:
            entries = []
        for e in entries:
            if e.get("directive") == directive and e.get("kind") in ("review", "resolution"):
                out.add(f"{e['kind']} marker")
    marks, replied = _sent_markers(jdir, job, directive)
    out |= {f"{m} marker" for m in marks}
    if all(x["comment_id"] in replied for x in reply_targets(jdir, job, directive)):
        out.add("replies")
    return out


def _covered(job, fdir, push_sha=None, directive=None):
    """The write kinds the sent outbox item named by job.confirmed_intent
    covers: assign_label the assignment and the in-progress label; label_add
    of labels.inProgress the in-progress label; pr_create and pr_edit the PR
    create or edit. Nothing when there is no such item, it belongs to another
    job, it cannot be read, no write_recorded line names it, or it is not the
    item its intent_recorded line records (an edited kind or argv): sent,
    kind and argv are read through the GitHub writes module's sent_item,
    never from the editable item alone.

    The push credit (design-step E-16) does not read confirmed_intent: push
    is covered when push_sha is the commit this decision would push and the
    job's events.jsonl holds a pushed line whose sha is push_sha and whose
    intent is a held push of this job (<job key>-40-<k>). push_sha None
    covers no push.

    With directive, the id of the stage result being decided, the marker
    kinds _marker_cover finds made for it are covered too (#359 design-step
    F-17); directive None covers none of them."""
    out = set()
    if not isinstance(job.get("issue"), int):
        return out
    try:
        # The default is the main checkout's factory directory, found from
        # the working directory; when it cannot be found nothing is covered.
        if fdir is None:
            fdir = _fdir(ff.main_checkout(), None)
    except ff.Refused:
        return out
    jdir = os.path.join(fdir, "jobs", f"issue-{job['issue']}")
    if isinstance(push_sha, str) and push_sha and _pushed_held(jdir, job.get("key"), push_sha):
        out.add("push")
    if isinstance(directive, str) and directive and not os.path.islink(jdir):
        out |= _marker_cover(jdir, job, directive)
    iid = job.get("confirmed_intent")
    if not iid:
        return out
    if not re.fullmatch(r"issue-[0-9]+-j[0-9]+-[0-9a-z]+-[0-9]+", str(iid)):
        return out
    # Imported here, as jobs is below: no import cycle (the GitHub writes
    # module does not import this one), and only this reader needs it.
    import _flow_factory_github as github
    item = github.sent_item(jdir, iid, job.get("key"))
    if item is None:
        return out
    kind = item.get("kind")
    if kind == "assign_label":
        return out | {"assignment", "in-progress label"}
    if kind in github.PR_KINDS:
        return out | {"PR create or edit"}
    if kind == "label_add":
        import _flow_factory_jobs as jobs
        label = jobs.setting("flow.factory.labels.inProgress")
        argv = item.get("argv") if isinstance(item.get("argv"), list) else []
        if isinstance(label, str) and label and any(a == label or (isinstance(a, str) and a.endswith("=" + label))
                                                    for a in argv):
            return out | {"in-progress label"}
    return out


def _pushed_held(jdir, key, sha):
    """True when J/events.jsonl holds a pushed line for sha whose intent is a
    held push of the job key (<key>-40-<k>). A file that cannot be read, or
    a linked job folder or events file, gives False."""
    if not isinstance(key, str) or not key:
        return False
    held = re.compile(re.escape(key) + r"-40-[0-9]+")
    path = os.path.join(jdir, "events.jsonl")
    try:
        if os.path.islink(path) or os.path.islink(jdir):
            return False
        with open(path, encoding="utf-8") as f:
            for raw in f:
                try:
                    line = json.loads(raw)
                except ValueError:
                    continue
                if isinstance(line, dict) and line.get("type") == "pushed" and line.get("sha") == sha \
                        and isinstance(line.get("intent"), str) and held.fullmatch(line["intent"]):
                    return True
    except (OSError, UnicodeDecodeError):
        return False
    return False


def confirm_writes(writes, job, tiers, fdir=None, push_sha=None, directive=None):
    """The keys of the given write kinds that resolve to confirm, each once,
    in the order of first use; the kinds the job's confirmed intent covers
    are left out, push when push_sha is a commit a confirmed held push
    already sent (design-step E-16), and the marker kinds made for the
    stage result directive names (design-step F-17). ValueError for a kind
    the map does not hold. fdir None reads the confirmed intent from the
    main checkout's factory directory."""
    for w in writes:
        if w not in WRITE_KINDS:
            raise ValueError(f"no tier key for write kind {w!r}")
    covered = _covered(job, fdir, push_sha=push_sha, directive=directive) if writes else set()
    out = []
    for w in writes:
        if w in covered:
            continue
        key = WRITE_KINDS[w] or ("issueUpdate" if job.get("pr") else "prCreate")
        if key not in out and tiers(key) == "confirm":
            out.append(key)
    return out
