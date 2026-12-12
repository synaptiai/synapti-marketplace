"""The factory engine's git: every git command the engine runs in a job clone
or in the main checkout (plan 1a, section 2.15; design
worktrees_ports_bootstrap_auth L43 and L49-L50, execution_model L90-L92).

A worker can run git in its job clone, and git reads its configuration from
the repository it runs in, so a key such as core.fsmonitor, core.hooksPath or
filter.<x>.clean would make the engine's own git run the worker's program.
So every command here:
- is the real git (which_real: never flow's git wrapper), run with
  `-c core.hooksPath=<F>/git/empty-hooks -c core.fsmonitor=false`;
- runs with git_env(F): the caller's environment without FLOW_TIER_DIR,
  FLOW_TIER_CALL and the variables that point git at another repository or
  config, plus GIT_CONFIG_NOSYSTEM=1, GIT_CONFIG_GLOBAL=<F>/git/global.config
  (the engine's own, empty) and GIT_TERMINAL_PROMPT=0;
- when it runs in a job clone, first compares the clone's .git/config, and
  .git/config.worktree when present, with the copy prepare took
  (J/clone-config/). Any difference, a missing copy, or a file that cannot
  be read raises CloneConfigChanged(file, key), and no git command runs in
  the clone. The comparison itself reads each file with `git config --file`
  run outside the clone;
- reads no replace refs (GIT_NO_REPLACE_OBJECTS=1, design-step D-32): a
  worker can write .git/refs/replace/, and replace refs are not pushed, so
  without it the engine would hash, compare and commit on objects the branch
  does not hold.

What a stage left in a clone is listed through an index the engine builds
(`read-tree HEAD` into a temporary file, design-step D-14), never through
the clone's own .git/index, which the worker can write: a fresh index holds
no stat data, no skip-worktree or assume-unchanged flag and no untracked
cache, so git compares every tracked file by content.

Every git step whose exit status is not 0, or that gets no answer, raises
GitFailed: a failed status is never read as a clean tree, and a failed
snapshot never returns a ref (the caller would then reset the edits away).

API:
  git_env(fdir) -> dict
  git_argv(fdir, args) -> list            the argv git() runs
  real_git() -> path                      raises GitFailed("git_missing")
  git(fdir, args, cwd, clone=None, copy_dir=None, timeout=60, extra_env=None)
      -> (rc, out, err)
  config_changed(clone, copy_dir) -> (file, key) or None
  ignore_lines(fdir) -> [info/exclude line, ...]
  git_bytes(fdir, args, cwd, clone=None, copy_dir=None, input=None, timeout=60, extra_env=None)
      -> (rc, out bytes, err text)
  journal_path(fdir, n) -> path or None
  goal_path(fdir, goal_id) -> path or None
  allowed_paths(fdir, n, goal_id, stage) -> [path, ...]
  is_allowed(path, allowed) -> bool
  dirty_paths(fdir, clone, copy_dir, n, goal_id, stage, keep_allowed=False) -> [path, ...]
  tree_dirty(fdir, clone, copy_dir, n, goal_id, stage) -> bool
  committed_paths(fdir, clone, copy_dir, start, head="HEAD") -> [path, ...]
  index_flagged(fdir, clone, copy_dir) -> [path, ...]
  commit_identity(fdir, clone, copy_dir, gitconfig) -> {GIT_AUTHOR_*, GIT_COMMITTER_*}
  commit_only(fdir, clone, copy_dir, paths, gitconfig, empty_hooks, message) -> sha
  finalize(fdir, clone, copy_dir, n, goal_id, stage, empty_hooks, gitconfig)
      -> ("ok", sha or None) | ("dirty", [path, ...], detail) | ("failed", first error line)
  nested_repositories(fdir, clone) -> [clone-relative path, ...]
  snapshot(fdir, clone, copy_dir, n, reason) -> ref
  reset_and_clean(fdir, clone, copy_dir)
  copy_refs_to_main(fdir, clone, main, n) -> [main ref written, ...]
  fetch_origin(main, branches, fdir=None) -> (ok, reason)
  fetch_into_clone(clone, main, copy_dir, first=False, fdir=None)
  branch_ok(name) -> bool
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

import json
import re
import shutil
import subprocess
import tempfile
import time

import _flow_attribution
import _flow_factory as p0
from _journal_atomic import JournalAtomicError, _atomic_write

BIN = os.path.dirname(os.path.abspath(__file__))
SNAPSHOT_IDENTITY = {"GIT_AUTHOR_NAME": "flow-factory", "GIT_AUTHOR_EMAIL": "engine@flow-factory.invalid",
                     "GIT_COMMITTER_NAME": "flow-factory", "GIT_COMMITTER_EMAIL": "engine@flow-factory.invalid"}
# Variables dropped from the environment git runs with: flow's tier
# variables (design worktrees L43), and every variable that would point git
# at another repository, index, attribute source or config than the ones its
# working directory and git_env name.
DROPPED_VARS = (("FLOW_TIER_DIR", "FLOW_TIER_CALL", "GIT_ATTR_SOURCE", "GIT_CONFIG", "GIT_CONFIG_SYSTEM",
                 "GIT_CONFIG_GLOBAL") + tuple(p0.GIT_LOCATION_VARS))
NO_COPY = "<no prepare copy>"
# A branch name the engine fetches and reads: letters, digits, '.', '_',
# '-' and '/', not starting with '-' or '/', with no '..', '//' or '@{', not
# ending in '/' or '.', no part starting with '.', and no part ending in
# '.lock'. A name git would allow beyond this is refused, which reads as
# confirm.
_BRANCH = re.compile(r"^[A-Za-z0-9_][A-Za-z0-9._/-]*\Z")
# git's refusal when another process holds a ref's lock file.
_LOCK_HELD = re.compile(r"cannot lock ref|\.lock'?: File exists|Unable to create '[^']*\.lock'")
# The flags of every engine fetch: no FETCH_HEAD (a person's own /flow:review
# reads it), no tags, no submodules, no gc (design worker_github_access L10).
FETCH_FLAGS = ("-q", "--no-write-fetch-head", "--no-tags", "--no-recurse-submodules", "--no-auto-gc")
# The engine's own fetch from origin gets the person's gh login as its one
# credential helper; the empty value first clears every helper a config file
# names (decisions Q4). Workers never get it.
ORIGIN_CREDENTIAL = ("-c", "credential.helper=", "-c", "credential.helper=!gh auth git-credential")
# The bounds of nested_repositories' walk of one untracked folder: levels
# (the folder itself is level 1) and directory entries read in all.
NESTED_SCAN_MAX_DEPTH = 20
NESTED_SCAN_MAX_ENTRIES = 10000


class CloneConfigChanged(Exception):
    """The job clone's config differs from the prepare copy (or the copy is
    missing, or a file cannot be read). file is "config" or
    "config.worktree"; key is the lowercased key, or a <...> reason."""

    def __init__(self, file, key):
        super().__init__(f"{file} {key}")
        self.file = file
        self.key = key


class GitFailed(Exception):
    """A git step exited non-zero or got no answer; the message names the
    step and git's first line on stderr."""


class GitTimedOut(GitFailed):
    """A git step stopped at its timeout, or was not started because the
    deadline set by set_deadline had passed: no answer, not a refusal."""


# The wall-clock time (time.time()) after which no bounded git command runs
# and by which every one ends: the next pass sets its own deadline, so the
# read-only commands that compute its facts (tree_dirty, nested_repositories)
# cannot run past nextBudgetSeconds (AC4). Commands that change the clone or
# the main checkout (snapshot, reset, clean, fetch) are never bounded by it:
# cut off part way they would leave a lock file or a half-applied effect.
# None: only each call's timeout.
_DEADLINE = [None]


def set_deadline(at):
    """Bound every later read-only fact command to end by at (time.time()),
    or clear the bound with None."""
    _DEADLINE[0] = at


def real_git():
    """The real git: the first on PATH outside a flow wrapper directory."""
    path = p0.which_real("git")
    if not path:
        raise GitFailed("git_missing: no git on PATH outside a flow wrapper directory")
    return os.path.abspath(path)


def _git_dir(fdir):
    """<F>/git, with an empty global.config and an empty empty-hooks/,
    created when missing (F itself must exist). A
    global.config that is not an empty regular file is written empty again;
    an empty-hooks that holds anything is refused."""
    gdir = os.path.join(fdir, "git")
    hooks = os.path.join(gdir, "empty-hooks")
    conf = os.path.join(gdir, "global.config")
    try:
        # Not ensure_repo_dir: its per-user check runs cascade-resolve.sh,
        # which runs the first git on PATH, flow's wrapper in a session. F
        # was checked when it was made; below it, each name must be a real
        # directory, never a symlink.
        for d in (gdir, hooks):
            if os.path.islink(d) or (os.path.lexists(d) and not os.path.isdir(d)):
                raise GitFailed(f"engine_git_dir: {d} is not a directory")
            if not os.path.lexists(d):
                os.mkdir(d)
        if os.path.islink(conf) or not os.path.isfile(conf) or os.path.getsize(conf) != 0:
            if os.path.islink(conf):
                os.unlink(conf)
            _atomic_write(conf, "")
        if os.listdir(hooks):
            raise GitFailed(f"empty_hooks_not_empty: {hooks} holds files")
    except (JournalAtomicError, OSError) as e:
        raise GitFailed(f"engine_git_dir: {gdir}: {e}")
    return gdir


def git_env(fdir):
    """The environment for every engine git command (see the module doc)."""
    gdir = _git_dir(fdir)
    env = {k: v for k, v in os.environ.items() if k not in DROPPED_VARS}
    env.update(GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL=os.path.join(gdir, "global.config"),
               GIT_TERMINAL_PROMPT="0", GIT_NO_REPLACE_OBJECTS="1")
    return env


def git_argv(fdir, args):
    """The argv git() runs: the real git, the two -c flags, then args."""
    hooks = os.path.join(fdir, "git", "empty-hooks")
    return [real_git(), "-c", f"core.hooksPath={hooks}", "-c", "core.fsmonitor=false"] + list(args)


def _read_copy(git, copy_dir):
    """{file: pairs or None} of the prepare copy, or raise
    CloneConfigChanged naming the file that is missing or unreadable."""
    readings = {}
    for name in p0.CLONE_CONFIG_FILES:
        path = os.path.join(copy_dir, name)
        if not os.path.isfile(path) or os.path.islink(path):
            if name == "config":
                raise CloneConfigChanged("config", NO_COPY)
            readings[name] = None
            continue
        pairs, why = p0.read_config_file(git, path, copy_dir)
        if why is not None:
            raise CloneConfigChanged(name, "<prepare copy unreadable>")
        readings[name] = pairs
    return readings


def _compare(clone, copy_dir):
    """None when the clone's config files equal the prepare copy; else
    (file, key) of the first difference. Runs no git in the clone: each file
    is read with `git config --file`, cwd the copy's folder.

    Before the config files: the clone's .git must be a real folder (not a
    symlink or a gitdir file) and must hold no commondir file. Git takes its
    repository config from the folder a commondir file names, so with one
    the clone's own .git/config can stay byte-identical while git reads a
    config the worker wrote (a filter it then runs)."""
    gitdir = os.path.join(clone, ".git")
    if os.path.islink(gitdir) or not os.path.isdir(gitdir):
        return (".git", "<not a directory>")
    if os.path.lexists(os.path.join(gitdir, "commondir")):
        return ("commondir", "<present>")
    git = real_git()
    try:
        before = _read_copy(git, copy_dir)
    except CloneConfigChanged as e:
        return (e.file, e.key)
    after, why = p0.read_clone_config(git, clone, copy_dir)
    if why is not None:
        name = "config.worktree" if "config.worktree" in why else "config"
        return (name, "<unreadable>")
    diffs = p0.config_differences(before, after)
    if not diffs:
        return None
    name, _, key = diffs[0].partition(" ")
    return (name, key)


def config_changed(clone, copy_dir):
    """(file, key) when the clone's config differs from the prepare copy (or
    the copy is missing), else None. The provider of the clone_config_changed
    fact; runs no git in the clone."""
    return _compare(clone, copy_dir)


def _run(argv, cwd, env, timeout, bounded=False):
    """(rc, stdout, stderr) like p0.run_cmd, but decoding bytes that are not
    UTF-8 (a file name a worker chose) without failing. bounded: also end by
    the deadline set_deadline set (read-only fact commands only)."""
    timeout = p0.CALL_TIMEOUT["seconds"] or timeout
    if bounded and _DEADLINE[0] is not None:
        left = _DEADLINE[0] - time.time()
        if left < 1:
            return None, "", f"{p0.TIMED_OUT} 0 s (the deadline had passed; not started)"
        timeout = min(timeout, left)
    try:
        proc = subprocess.Popen(argv, cwd=cwd, env=env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                stderr=subprocess.PIPE, encoding="utf-8", errors="surrogateescape",
                                start_new_session=True)
    except OSError as e:
        return None, "", type(e).__name__
    with proc:
        try:
            out, err = proc.communicate(timeout=timeout)
        except subprocess.TimeoutExpired:
            p0.kill_group(proc)
            return None, "", f"{p0.TIMED_OUT} {timeout} s"
        except BaseException:
            p0.kill_group(proc)
            raise
    return proc.returncode, out, err


def _prepared_env(fdir, cwd, clone, copy_dir, extra_env):
    """git()'s config compare and environment (see git)."""
    if clone is not None:
        changed = _compare(clone, copy_dir)
        if changed is not None:
            raise CloneConfigChanged(*changed)
    env = git_env(fdir)
    if clone is not None and os.path.realpath(cwd) == os.path.realpath(clone):
        # Pin the repository to the clone's own .git, so nothing in the clone
        # (a commondir or gitdir file written after the check above) can send
        # git to another folder's config.
        gitdir = os.path.join(os.path.abspath(clone), ".git")
        env.update(GIT_DIR=gitdir, GIT_COMMON_DIR=gitdir, GIT_WORK_TREE=os.path.abspath(clone))
    if extra_env:
        env.update(extra_env)
    return env


def git(fdir, args, cwd, clone=None, copy_dir=None, timeout=60, extra_env=None, bounded=False):
    """Run the real git with the engine's flags and environment. With clone,
    compare its config with copy_dir first and raise CloneConfigChanged on
    any difference, running nothing. extra_env is added after git_env (the
    snapshot's temporary index and identity)."""
    env = _prepared_env(fdir, cwd, clone, copy_dir, extra_env)
    return _run(git_argv(fdir, args), cwd, env, timeout, bounded)


def _run_bytes(argv, cwd, env, timeout, data):
    """(rc, stdout bytes, stderr text): _run with stdin a pipe fed data and
    stdout read as bytes, never decoded (so no CR is turned into LF)."""
    timeout = p0.CALL_TIMEOUT["seconds"] or timeout
    try:
        proc = subprocess.Popen(argv, cwd=cwd, env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                stderr=subprocess.PIPE, start_new_session=True)
    except OSError as e:
        return None, b"", type(e).__name__
    with proc:
        try:
            out, err = proc.communicate(input=data or b"", timeout=timeout)
        except subprocess.TimeoutExpired:
            p0.kill_group(proc)
            return None, b"", f"{p0.TIMED_OUT} {timeout} s"
        except BaseException:
            p0.kill_group(proc)
            raise
    return proc.returncode, out, err.decode("utf-8", "surrogateescape")


def git_bytes(fdir, args, cwd, clone=None, copy_dir=None, input=None, timeout=60, extra_env=None):
    """git() for a read whose bytes are compared or hashed: the same config
    compare, environment, GIT_DIR pinning and argv, with stdin a pipe fed
    input (bytes; empty when None) and stdout returned as bytes. Like git()
    it never raises on a non-zero exit: (rc, stdout bytes, stderr text)."""
    env = _prepared_env(fdir, cwd, clone, copy_dir, extra_env)
    return _run_bytes(git_argv(fdir, args), cwd, env, timeout, input)


def _must(fdir, args, clone, copy_dir, extra_env=None, cwd=None, bounded=False):
    """git() in the clone (or cwd), raising GitFailed unless it exits 0."""
    rc, out, err = git(fdir, args, cwd or clone, clone=clone, copy_dir=copy_dir, extra_env=extra_env,
                       bounded=bounded)
    if rc != 0:
        cls = GitTimedOut if rc is None and str(err).startswith(p0.TIMED_OUT) else GitFailed
        raise cls(f"git {args[0]} {p0.exit_text(rc, p0.first_text(err))}")
    return out


def _main_of(fdir):
    """The main checkout F belongs to: the nearest folder at or above F with
    a .git entry."""
    d = os.path.abspath(fdir)
    while True:
        if os.path.lexists(os.path.join(d, ".git")):
            return d
        up = os.path.dirname(d)
        if up == d:
            raise GitFailed(f"main_checkout_unknown: no .git at or above {fdir}")
        d = up


_DIRS = {}


def _flow_dirs(fdir):
    """(journal dir, runtime dir), each relative to the main checkout's top,
    or None for a journal dir outside it. Resolved once per F, in the main
    checkout, never in the clone. The runtime dir is the one F was made in
    (F is <main>/<runtime dir>/factory); the journal dir is
    bin/journal-dir.sh's answer there."""
    key = os.path.abspath(fdir)
    if key in _DIRS:
        return _DIRS[key]
    main = _main_of(fdir)
    runtime = os.path.relpath(os.path.dirname(key), main)
    # The script runs git itself: flow's wrapper directories are left off
    # its PATH, so that is the real git, never flow's tier wrapper.
    env = {k: v for k, v in os.environ.items() if k not in ("FLOW_TIER_DIR", "FLOW_TIER_CALL")}
    env["PATH"] = os.pathsep.join(d for d in env.get("PATH", "").split(os.pathsep)
                                  if not os.path.isfile(os.path.join(d or ".", "..", "scripts", "lib",
                                                                     "tier-runtime.sh")))
    rc, out, err = _run(["bash", os.path.join(BIN, "journal-dir.sh")], main, env, 30)
    journal = p0.first_text(out or "")
    if rc != 0 or not journal:
        raise GitFailed(f"journal_dir_unresolved: journal-dir.sh {p0.exit_text(rc, p0.first_text(err))}")
    if os.path.isabs(journal):
        rel = os.path.relpath(os.path.realpath(journal), os.path.realpath(main))
        journal = None if rel == ".." or rel.startswith("../") else rel
    else:
        journal = os.path.normpath(journal)
    _DIRS[key] = (journal, runtime)
    return _DIRS[key]


def _glob_escape(path):
    return re.sub(r"([*?\[\\])", r"\\\1", path)


def ignore_lines(fdir):
    """The prepare ignore list (design stages L52-L58) as info/exclude
    lines: the goal lock files, watch/, .claude/*.lock, and, when the
    journal dir is inside the main checkout, its lock files and auto-log/.
    Prepare writes these lines and dirty_paths leaves out the same paths
    (_excludes), so the two cannot drift (map-clones R8). runs/ is ignored by
    the runs/.gitignore prepare writes."""
    journal, runtime = _flow_dirs(fdir)
    j = _glob_escape(journal) if journal else None
    r = _glob_escape(runtime)
    lines = [f"{r}/goals/*.lock", f"{r}/watch/", ".claude/*.lock"]
    if j:
        lines += [f"{j}/*.lock", f"{j}/auto-log/"]
    return lines


# The stages whose allowed list holds only the journal, and the one that
# allows nothing (the verdict step's re-check, design-step D-28 (e)).
JOURNAL_ONLY_STAGES = ("spec",)
NOTHING_ALLOWED_STAGES = ("verdict",)


def _excludes(fdir, n=None, goal_id=None, stage="prepare"):
    """The pathspecs a dirty-path listing leaves out: the prepare ignore
    list (ignore_lines, a folder line as <folder>/**) and runs/; with n, also
    the stage's allowed paths (allowed_paths; prepare's post-bootstrap
    status passes n and goal_id). glob magic, so `*` does not match `/`, as
    in an info/exclude line."""
    _, runtime = _flow_dirs(fdir)
    r = _glob_escape(runtime)
    pats = [x + "**" if x.endswith("/") else x for x in ignore_lines(fdir)]
    out = pats[:3] + [f"{r}/runs/**"] + pats[3:]
    if n is not None:
        out += [_glob_escape(p) for p in allowed_paths(fdir, n, goal_id, stage)]
    return [f":(exclude,glob){p}" for p in out]


def journal_path(fdir, n):
    """<journal dir>/issue-<n>.md relative to the clone's top, or None when
    the journal dir is outside the main checkout."""
    journal, _ = _flow_dirs(fdir)
    return f"{journal}/issue-{int(n)}.md" if journal else None


def goal_path(fdir, goal_id):
    """<runtime dir>/goals/<goal id>.goal.yaml, or None with no goal id."""
    _, runtime = _flow_dirs(fdir)
    return f"{runtime}/goals/{goal_id}.goal.yaml" if goal_id else None


def allowed_paths(fdir, n, goal_id, stage):
    """The paths a stage may leave changed (design-step D-14): spec only the
    journal; the verdict re-check none; every other stage (prepare
    included) the journal and the job's goal file. Compared whole, never by
    prefix."""
    if stage in NOTHING_ALLOWED_STAGES:
        return []
    out = [journal_path(fdir, n)]
    if stage not in JOURNAL_ONLY_STAGES:
        out.append(goal_path(fdir, goal_id))
    return [p for p in out if p]


def is_allowed(path, allowed):
    """Whether path is one of the allowed paths: the whole path, never a
    prefix or a stem (design-step D-14)."""
    return path in allowed


def _record_paths(out, status_field):
    """The paths of a -z listing: `git status --porcelain=v1 -z` records
    (status_field False: "XY path", a rename or copy followed by its other
    path as a field of its own) or `git diff --name-status -z` records
    (status_field True: a status field, then one path, or two for R/C). Both
    paths of a rename or copy count."""
    fields = out.split("\0")
    paths = []
    i = 0
    while i < len(fields):
        entry = fields[i]
        i += 1
        if not entry:
            continue
        if status_field:
            xy = entry
            if i >= len(fields):
                break
            paths.append(fields[i])
            i += 1
        else:
            if len(entry) < 4:
                continue
            xy = entry[:2]
            paths.append(entry[3:])
        if "R" in xy or "C" in xy:
            if i < len(fields) and fields[i]:
                paths.append(fields[i])
            i += 1
    return [p for p in paths if p]


def _changed(fdir, clone, copy_dir, bounded):
    """Every path the clone's working tree or its own index has changed
    against HEAD, less the prepare ignore paths: the working tree compared
    with an index made by `read-tree HEAD` (no stat data, no flags, no
    untracked cache), untracked files included, plus the clone's own staged
    paths (`diff --cached`, which compares object ids only)."""
    tmp = tempfile.mkdtemp(prefix="dirty-", dir=_git_dir(fdir))
    try:
        env = {"GIT_INDEX_FILE": os.path.join(tmp, "index")}
        _must(fdir, ["read-tree", "HEAD"], clone, copy_dir, env, bounded=bounded)
        out = _must(fdir, ["-c", "core.untrackedCache=false", "--no-optional-locks", "status", "--porcelain=v1",
                           "-z", "--untracked-files=all", "--", "."] + _excludes(fdir), clone, copy_dir, env,
                    bounded=bounded)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    staged = _must(fdir, ["--no-optional-locks", "diff", "--cached", "--name-status", "-z", "HEAD", "--", "."]
                   + _excludes(fdir), clone, copy_dir, bounded=bounded)
    return set(_record_paths(out, False)) | set(_record_paths(staged, True))


def byte_sorted(paths):
    """paths sorted by their bytes (git's order)."""
    return sorted(paths, key=lambda p: p.encode("utf-8", "surrogateescape"))


def dirty_paths(fdir, clone, copy_dir, n, goal_id, stage, keep_allowed=False, bounded=True):
    """What a stage left (design-step D-14), in byte order: every changed,
    staged, deleted, unmerged or untracked path (both paths of a rename or
    copy), less the prepare ignore paths and, unless keep_allowed, the
    stage's allowed paths (allowed_paths, whole paths)."""
    changed = _changed(fdir, clone, copy_dir, bounded)
    if not keep_allowed:
        allowed = set(allowed_paths(fdir, n, goal_id, stage))
        changed = {p for p in changed if not is_allowed(p, allowed)}
    return byte_sorted(changed)


def tree_dirty(fdir, clone, copy_dir, n, goal_id, stage):
    """Whether the clone has any change, untracked files included, other
    than the stage's allowed paths and the prepare ignore paths
    (dirty_paths)."""
    return bool(dirty_paths(fdir, clone, copy_dir, n, goal_id, stage))


def committed_paths(fdir, clone, copy_dir, start, head="HEAD"):
    """The paths `git diff --name-status -z <start>..<head>` names, both
    paths of a rename or copy, in byte order (design-step D-14)."""
    out = _must(fdir, ["diff", "--name-status", "-z", f"{start}..{head}", "--"], clone, copy_dir)
    return byte_sorted(set(_record_paths(out, True)))


def attribution_line(line):
    """Whether one commit message line is an attribution line: the shared
    rule of _flow_attribution (a Co-Authored-By or Claude-Session trailer,
    the Claude Code footer, or a line that is only a Claude Code session URL,
    the line read as markdown first)."""
    return _flow_attribution.attribution_line(line)


def attribution_commits(fdir, clone, copy_dir, start, exclude=()):
    """The ids, oldest first (`git rev-list --reverse`), of the commits
    reachable from HEAD and not from start or any of the exclude commits
    whose message has an attribution line. Each message is read as the
    repair reads it (_commit_object, raw bytes) and split into lines by the
    shared rule (_flow_attribution.split_lines), so a commit is named here
    exactly when without_attribution would change its message."""
    ids = _must(fdir, ["rev-list", "--reverse", "HEAD", "--not", start] + list(exclude), clone, copy_dir).split()
    return [c for c in ids if _flow_attribution.attribution_lines(_commit_object(fdir, clone, copy_dir, c)["message"])]


# ------------------------------------------------- the engine's branch repair
# Before a relaunch that follows a commit_attribution or stage_committed
# failure (_flow_factory_launch.repair_branch), the engine changes the job
# branch itself, so a retry does not fail on the same commits again.

_IDENT = re.compile(rb"(.*) <([^<>]*)> (-?[0-9]+) ([+-][0-9]{4})")


def sign_args(fdir, clone, copy_dir, gitconfig):
    """["-S"] when commit.gpgSign is true as `git commit` reads it in the
    clone with GIT_CONFIG_GLOBAL=<gitconfig> (the finalize commit's
    reading), else []. `git commit-tree` does not read commit.gpgSign
    itself, so the repair passes -S. Raises GitFailed when git cannot read
    the setting."""
    rc, out, err = git(fdir, ["config", "--type=bool", "--get", "commit.gpgSign"], clone, clone=clone,
                       copy_dir=copy_dir, extra_env={"GIT_CONFIG_GLOBAL": gitconfig})
    if rc == 0 and out.strip() == "true":
        return ["-S"]
    if (rc == 0 and out.strip() == "false") or rc == 1:
        return []
    raise GitFailed(f"git config {p0.exit_text(rc, p0.first_text(err))}")


def _commit_object(fdir, clone, copy_dir, commit):
    """{tree, parents, author, committer, headers, message} of a commit
    object read with `git cat-file commit`, every value bytes (headers: the
    names of the other header lines, such as gpgsig or encoding)."""
    rc, raw, err = git_bytes(fdir, ["cat-file", "commit", commit], clone, clone=clone, copy_dir=copy_dir)
    if rc != 0:
        raise GitFailed(f"git cat-file {p0.exit_text(rc, p0.first_text(err))}")
    head, _, message = raw.partition(b"\n\n")
    obj = {"tree": None, "parents": [], "author": None, "committer": None, "headers": [], "message": message}
    for line in head.split(b"\n"):
        if line.startswith(b" "):
            continue
        key, _, value = line.partition(b" ")
        if key == b"tree":
            obj["tree"] = value
        elif key == b"parent":
            obj["parents"].append(value)
        elif key in (b"author", b"committer"):
            obj[key.decode()] = value
        else:
            obj["headers"].append(key)
    return obj


def _ident_env(prefix, value):
    m = _IDENT.fullmatch(value or b"")
    if not m:
        raise GitFailed(f"repair_ident_unreadable {prefix.lower()}")
    name, email, when, tz = (x.decode("utf-8", "surrogateescape") for x in m.groups())
    return {f"GIT_{prefix}_NAME": name, f"GIT_{prefix}_EMAIL": email, f"GIT_{prefix}_DATE": f"@{when} {tz}"}


def without_attribution(message):
    """message (bytes) without its attribution lines, each with its line end;
    every other byte kept, no line end added (_flow_attribution.drop, the
    lines split as attribution_commits splits them)."""
    return _flow_attribution.drop(message)


# Header lines a repair does not keep (rewrite_attribution's doc): a new
# commit may lack them, and the read-back leaves them out of its compare.
_UNKEPT_HEADERS = (b"gpgsig", b"gpgsig-sha256", b"mergetag")


def _kept_headers(obj):
    return [h for h in obj["headers"] if h not in _UNKEPT_HEADERS]


def _commit_tree(fdir, clone, copy_dir, tree, parents, message, env, sign):
    """A new commit object from tree, parents and message (bytes, given as
    is with -F), with env (author, committer, GIT_CONFIG_GLOBAL) and sign;
    its id."""
    tmp = tempfile.mkdtemp(prefix="repair-", dir=_git_dir(fdir))
    try:
        path = os.path.join(tmp, "message")
        with open(path, "wb") as f:
            f.write(message)
        args = ["commit-tree", tree]
        for p in parents:
            args += ["-p", p]
        rc, out, err = git_bytes(fdir, args + ["-F", path] + sign, clone, clone=clone, copy_dir=copy_dir,
                                 extra_env=env)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    if rc != 0:
        raise GitFailed(f"git commit-tree {p0.exit_text(rc, p0.first_text(err))}")
    return out.decode().strip()


def _move_branch(fdir, clone, copy_dir, ref, new, old, why):
    """`git update-ref -m <why> <ref> <new> <old>`: moves the branch only
    when it still names old. Raises GitFailed when it does not."""
    rc, _, err = git(fdir, ["update-ref", "-m", why, ref, new, old], clone, clone=clone, copy_dir=copy_dir)
    if rc != 0:
        raise GitFailed(f"repair_branch_moved git update-ref {p0.exit_text(rc, p0.first_text(err))}")


def rewrite_attribution(fdir, clone, copy_dir, ref, start, exclude, gitconfig):
    """Remove the attribution lines from the messages of the commits
    attribution_commits would name (the range HEAD --not start exclude),
    and change nothing else. Each flagged commit is made again with its
    message less those lines (without_attribution), and each later commit
    of the range with a parent made again is made again with its own
    message; every one keeps its tree, its parents (a made-again parent by
    its new id, any other as it is), and its author and committer lines,
    name, email, date and time zone (GIT_AUTHOR_* and GIT_COMMITTER_*). A
    commit's signature or mergetag header is not kept; the new commit is
    signed when commit.gpgSign is set (sign_args). Each new commit is read
    back and compared with what was asked, its header names too (gpgsig,
    gpgsig-sha256 and mergetag left out), so a header git adds, such as the
    encoding header commit-tree writes under a non-UTF-8
    i18n.commitEncoding, refuses the repair; then ref moves from the old
    HEAD to the new one with update-ref's compare. The working tree and the
    index are not touched (every tree is the same). A commit with an
    encoding header, a read-back that differs (repair_read_back,
    repair_header_changed), or a branch that moved raise GitFailed with
    nothing moved. Returns None when nothing is flagged,
    else {old_head, new_head, rewritten: [[old id, new id], ...]}."""
    old = _must(fdir, ["rev-parse", "--verify", "-q", "HEAD^{commit}"], clone, copy_dir).strip()
    ids = _must(fdir, ["rev-list", "--topo-order", "--reverse", "HEAD", "--not", start] + list(exclude),
                clone, copy_dir).split()
    objs = {c: _commit_object(fdir, clone, copy_dir, c) for c in ids}
    flagged = {c for c in ids if without_attribution(objs[c]["message"]) != objs[c]["message"]}
    if not flagged:
        return None
    sign = sign_args(fdir, clone, copy_dir, gitconfig)
    made, rewritten = {}, []
    for c in ids:
        o = objs[c]
        parents = [made.get(p.decode(), p.decode()) for p in o["parents"]]
        if c not in flagged and parents == [p.decode() for p in o["parents"]]:
            continue
        if b"encoding" in o["headers"]:
            raise GitFailed(f"repair_encoding_header {c}")
        message = without_attribution(o["message"]) if c in flagged else o["message"]
        env = {"GIT_CONFIG_GLOBAL": gitconfig}
        env.update(_ident_env("AUTHOR", o["author"]))
        env.update(_ident_env("COMMITTER", o["committer"]))
        new = _commit_tree(fdir, clone, copy_dir, o["tree"].decode(), parents, message, env, sign)
        n_obj = _commit_object(fdir, clone, copy_dir, new)
        if (n_obj["tree"], [p.decode() for p in n_obj["parents"]], n_obj["author"], n_obj["committer"],
                n_obj["message"]) != (o["tree"], parents, o["author"], o["committer"], message):
            raise GitFailed(f"repair_read_back {c}")
        if _kept_headers(n_obj) != _kept_headers(o):
            raise GitFailed(f"repair_header_changed {c} "
                            + ",".join(h.decode("utf-8", "replace") for h in _kept_headers(n_obj)))
        made[c] = new
        rewritten.append([c, new])
    new_head = made.get(old, old)
    _move_branch(fdir, clone, copy_dir, ref, new_head, old, "flow factory: remove attribution lines")
    return {"old_head": old, "new_head": new_head, "rewritten": rewritten}


def _tree_entry(fdir, clone, copy_dir, commit, path):
    """(mode, object id) of path in commit, or None when it is absent."""
    out = _must(fdir, ["ls-tree", "-z", commit, "--", path], clone, copy_dir,
                extra_env={"GIT_LITERAL_PATHSPECS": "1"})
    for rec in out.split("\0"):
        meta, _, name = rec.partition("\t")
        if name == path:
            mode, _, rest = meta.partition(" ")
            return mode, rest.split(" ")[-1]
    return None


def restore_paths(fdir, clone, copy_dir, ref, start, paths, gitconfig, message):
    """One commit on HEAD that puts each of paths back to its state at start
    (removed when start has none), every other path as HEAD has it; made
    from a temporary index with the finalize commit's identity
    (commit_identity) and signing (sign_args), and ref moved to it with
    update-ref's compare. Then, for each path whose index entry and
    working-tree file both still equal the old HEAD (no uncommitted change,
    read with a fresh index as _changed reads, so no index flag hides one),
    the clone's index and file are set to the new state; a path with an
    uncommitted change is left as the worker left it (its work is kept) and
    listed in kept_dirty. Raises GitFailed with nothing moved when making
    the commit fails or the branch moved. The index entries and files are
    set after the branch moved, so a git failure there raises with the
    branch moved and those paths dirty (the stage then fails tree_dirty on
    them). Returns {old_head, new_head, restored, kept_dirty}."""
    old = _must(fdir, ["rev-parse", "--verify", "-q", "HEAD^{commit}"], clone, copy_dir).strip()
    lit = {"GIT_LITERAL_PATHSPECS": "1"}
    staged = set(_record_paths(_must(fdir, ["--no-optional-locks", "diff", "--cached", "--name-status", "-z", "HEAD",
                                            "--"] + list(paths), clone, copy_dir, lit), True))
    tmp = tempfile.mkdtemp(prefix="restore-", dir=_git_dir(fdir))
    try:
        idx = dict(lit, GIT_INDEX_FILE=os.path.join(tmp, "index"))
        _must(fdir, ["read-tree", "HEAD"], clone, copy_dir, idx)
        out = _must(fdir, ["-c", "core.untrackedCache=false", "--no-optional-locks", "status", "--porcelain=v1",
                           "-z", "--untracked-files=all", "--"] + list(paths), clone, copy_dir, idx)
        changed = set(_record_paths(out, False))
        for p in paths:
            entry = _tree_entry(fdir, clone, copy_dir, start, p)
            if entry:
                _must(fdir, ["update-index", "--add", "--cacheinfo", f"{entry[0]},{entry[1]},{p}"], clone, copy_dir,
                      idx)
            else:
                _must(fdir, ["update-index", "--force-remove", "--", p], clone, copy_dir, idx)
        tree = _must(fdir, ["write-tree"], clone, copy_dir, idx).strip()
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    env = dict(commit_identity(fdir, clone, copy_dir, gitconfig), GIT_CONFIG_GLOBAL=gitconfig)
    new = _commit_tree(fdir, clone, copy_dir, tree, [old], message.encode("utf-8"), env,
                       sign_args(fdir, clone, copy_dir, gitconfig))
    _move_branch(fdir, clone, copy_dir, ref, new, old, "flow factory: restore paths the stage may not commit")
    kept = byte_sorted(p for p in paths if p in staged or p in changed)
    for p in paths:
        if p in kept:
            continue
        if _tree_entry(fdir, clone, copy_dir, start, p):
            _must(fdir, ["checkout", new, "--", p], clone, copy_dir, lit)
        else:
            _must(fdir, ["rm", "-q", "-f", "--ignore-unmatch", "--", p], clone, copy_dir, lit)
    return {"old_head": old, "new_head": new, "restored": byte_sorted(paths), "kept_dirty": kept}


def index_flagged(fdir, clone, copy_dir):
    """The paths of the clone's own index whose `git ls-files -v` tag is S
    (skip-worktree) or lower case (assume-unchanged), in byte order."""
    out = _must(fdir, ["ls-files", "-v", "-z"], clone, copy_dir)
    found = []
    for entry in out.split("\0"):
        if len(entry) < 3:
            continue
        tag = entry[0]
        if tag == "S" or tag.islower():
            found.append(entry[2:])
    return byte_sorted(set(found))


def commit_identity(fdir, clone, copy_dir, gitconfig):
    """The author and committer of an engine commit in the clone, as the
    GIT_AUTHOR_* and GIT_COMMITTER_* variables, so the commit never depends
    on the identity git would work out from the OS account (which fails on a
    machine with no user.email anywhere and a host name with no domain).
    Each of user.name and user.email is read as git reads it in the clone
    with GIT_CONFIG_GLOBAL=<gitconfig> (the clone's own config, then the
    person's identity the job's gitconfig copies, design-step D-15). The
    two are one identity: the configured pair is used only when both are set
    and not empty, else the engine's pair (SNAPSHOT_IDENTITY) whole, so a
    config with only a name never gives "<name> <engine email>". Raises
    GitFailed when git cannot read the config."""
    found = {}
    for key in ("user.name", "user.email"):
        rc, out, err = git(fdir, ["config", "--get", key], clone, clone=clone, copy_dir=copy_dir,
                           extra_env={"GIT_CONFIG_GLOBAL": gitconfig})
        value = out.rstrip("\n") if rc == 0 else ""
        if rc not in (0, 1):
            cls = GitTimedOut if rc is None and str(err).startswith(p0.TIMED_OUT) else GitFailed
            raise cls(f"git config {p0.exit_text(rc, p0.first_text(err))}")
        found[key] = value
    if not (found["user.name"].strip() and found["user.email"].strip()):
        found = {"user.name": SNAPSHOT_IDENTITY["GIT_AUTHOR_NAME"], "user.email": SNAPSHOT_IDENTITY["GIT_AUTHOR_EMAIL"]}
    return {"GIT_AUTHOR_NAME": found["user.name"], "GIT_AUTHOR_EMAIL": found["user.email"],
            "GIT_COMMITTER_NAME": found["user.name"], "GIT_COMMITTER_EMAIL": found["user.email"]}


def commit_only(fdir, clone, copy_dir, paths, gitconfig, empty_hooks, message):
    """Stage the paths (`git update-index --add --remove -- <paths>`, which
    also takes a path the worker deleted after `git rm`, where `git add`
    refuses a pathspec that matches nothing), then `git -c
    core.hooksPath=<empty_hooks> commit --only -m <message> -- <paths>`, with
    GIT_CONFIG_GLOBAL=<gitconfig> (the job's gh folder gitconfig: the
    person's identity and signing, design-step D-15) and literal pathspecs.
    Returns the new HEAD. Raises GitFailed whose text is git's first error
    line. The author and committer are set explicitly (commit_identity)."""
    env = {"GIT_CONFIG_GLOBAL": gitconfig, "GIT_LITERAL_PATHSPECS": "1"}
    env.update(commit_identity(fdir, clone, copy_dir, gitconfig))
    for args in (["update-index", "--add", "--remove", "--"] + list(paths),
                 ["-c", f"core.hooksPath={empty_hooks}", "commit", "-q", "--only", "-m", message, "--"]
                 + list(paths)):
        rc, out, err = git(fdir, args, clone, clone=clone, copy_dir=copy_dir, extra_env=env)
        if rc != 0:
            raise GitFailed(p0.first_text(err) or p0.first_text(out) or f"git {args[0]} {p0.exit_text(rc)}")
    return _must(fdir, ["rev-parse", "--verify", "-q", "HEAD^{commit}"], clone, copy_dir).strip()


def finalize(fdir, clone, copy_dir, n, goal_id, stage, empty_hooks, gitconfig):
    """The finalize commit (design-step D-15): ("dirty", paths, detail) when
    a dirty path is outside the stage's allowed list (the detail adds
    expected_journal=<the engine's journal path> when such a path is named
    issue-<n>.md, design-step D-33); else the dirty allowed paths committed
    with commit_only and ("ok", the new HEAD), ("ok", None) when nothing was
    dirty, or ("failed", git's first error line)."""
    allowed = allowed_paths(fdir, n, goal_id, stage)
    dirty = dirty_paths(fdir, clone, copy_dir, n, goal_id, stage, keep_allowed=True, bounded=False)
    outside = [p for p in dirty if not is_allowed(p, allowed)]
    if outside:
        return ("dirty", outside, dirty_detail(fdir, n, outside))
    mine = [p for p in dirty if is_allowed(p, allowed)]
    if not mine:
        return ("ok", None)
    try:
        sha = commit_only(fdir, clone, copy_dir, mine, gitconfig, empty_hooks,
                          f"chore(flow): record journal and goal for #{int(n)}")
    except GitFailed as e:
        return ("failed", str(e))
    return ("ok", sha)


def dirty_detail(fdir, n, paths):
    """`tree_dirty <paths>`, plus ` expected_journal=<the engine's journal
    path>` when a path's file name is issue-<n>.md and it is not that path
    (design-step D-33)."""
    detail = "tree_dirty " + " ".join(paths)
    jp = journal_path(fdir, n)
    name = f"issue-{int(n)}.md"
    if jp and any(p.rsplit("/", 1)[-1] == name and p != jp for p in paths):
        detail += f" expected_journal={jp}"
    return detail


def _copy_dir_of(fdir, clone):
    """J/clone-config of the job whose job.json names clone as its worktree
    (both sides resolved), or None when no job does."""
    want = os.path.realpath(clone)
    jobs = os.path.join(fdir, "jobs")
    try:
        names = sorted(os.listdir(jobs))
    except OSError:
        return None
    for name in names:
        if not re.fullmatch(r"issue-[1-9][0-9]*", name):
            continue
        try:
            with open(os.path.join(jobs, name, "job.json"), encoding="utf-8") as f:
                worktree = json.load(f).get("worktree")
        except (OSError, ValueError, AttributeError):
            continue
        if isinstance(worktree, str) and worktree and os.path.realpath(worktree) == want:
            return os.path.join(jobs, name, "clone-config")
    return None


def _has_git_entry(clone, rel):
    """Whether <clone>/<rel>/.git exists (a folder, a file or a symlink),
    read with lstat: nothing inside the folder is followed or run."""
    try:
        os.lstat(os.path.join(clone, rel, ".git"))
    except (FileNotFoundError, NotADirectoryError):
        return False
    except OSError as e:
        raise GitFailed(f"nested_repository_unreadable: {rel}: {e}")
    return True


def _walk_untracked(clone, rel):
    """The folders below the untracked folder <clone>/<rel> that hold a .git
    entry, as clone-relative paths. Read with os.scandir and lstat only: no
    git runs, no symlink is followed (a symlinked folder is skipped), and the
    walk does not descend into a folder once it has a .git entry. Past
    NESTED_SCAN_MAX_DEPTH levels (rel itself is level 1) or
    NESTED_SCAN_MAX_ENTRIES entries in all, it raises GitFailed, so the
    engine parks rather than misses a repository."""
    found = []
    seen = 0
    stack = [(rel, 1)]
    while stack:
        d, depth = stack.pop()
        if depth > NESTED_SCAN_MAX_DEPTH:
            raise GitFailed(f"nested_repository_scan_limit: {rel}")
        try:
            with os.scandir(os.path.join(clone, d)) as it:
                entries = list(it)
        except OSError as e:
            raise GitFailed(f"nested_repository_unreadable: {d}: {e}")
        seen += len(entries)
        if seen > NESTED_SCAN_MAX_ENTRIES:
            raise GitFailed(f"nested_repository_scan_limit: {rel}")
        for entry in entries:
            try:
                is_dir = entry.is_dir(follow_symlinks=False)
            except OSError as e:
                raise GitFailed(f"nested_repository_unreadable: {d}/{entry.name}: {e}")
            if not is_dir:
                continue
            sub = f"{d}/{entry.name}"
            if _has_git_entry(clone, sub):
                found.append(sub)
            else:
                stack.append((sub, depth + 1))
    return found


def nested_repositories(fdir, clone):
    """The clone's untracked folders that hold a .git entry, as
    clone-relative paths without the trailing slash, sorted (amendment
    A.11). `status --untracked-files=normal` lists an untracked nested
    repository as one folder entry, at the top level or below a tracked
    folder; each such entry is checked for .git with lstat, and no git
    command runs inside it. An untracked folder without its own .git is
    walked (_walk_untracked) for repositories further down, which status
    lists only as that folder. The clone's config is compared with its prepare
    copy (the job whose worktree is clone) first, as for every command in a
    clone: a difference, or no job naming the clone, raises
    CloneConfigChanged. Returns [] and runs no git when clone is None or not
    a directory."""
    if clone is None or not os.path.isdir(clone):
        return []
    copy_dir = _copy_dir_of(fdir, clone)
    if copy_dir is None:
        raise CloneConfigChanged("config", NO_COPY)
    out = _must(fdir, ["--no-optional-locks", "status", "--porcelain=v1", "-z", "--untracked-files=normal"],
                clone, copy_dir, bounded=True)
    fields = out.split("\0")
    found = []
    i = 0
    while i < len(fields):
        entry = fields[i]
        i += 1
        if len(entry) < 4:
            continue
        xy, path = entry[:2], entry[3:]
        if "R" in xy or "C" in xy:
            # A rename or copy is followed by its old path as a field of its
            # own, with no status in front: skip it, so a file name cannot
            # pose as an entry.
            i += 1
            continue
        if xy != "??" or not path.endswith("/"):
            continue
        rel = path.rstrip("/")
        if not _has_git_entry(clone, rel):
            found.extend(_walk_untracked(clone, rel))
            continue
        found.append(rel)
    return sorted(found)


def _next_k(fdir, clone, copy_dir, n):
    out = _must(fdir, ["for-each-ref", "--format=%(refname)", f"refs/flow-factory/issue-{int(n)}/"],
                clone, copy_dir)
    ks = [int(m.group(1)) for m in re.finditer(r"/snapshot-([1-9][0-9]*)$", out, re.MULTILINE)]
    return max(ks, default=0) + 1


def snapshot(fdir, clone, copy_dir, n, reason):
    """Commit the clone's whole working tree, untracked (not ignored) files
    included, with HEAD as parent, to refs/flow-factory/issue-<n>/snapshot-<k>
    (k one more than the largest there), through a temporary index, so the
    clone's own index and HEAD do not change. Returns the ref."""
    k = _next_k(fdir, clone, copy_dir, n)
    ref = f"refs/flow-factory/issue-{int(n)}/snapshot-{k}"
    tmp = tempfile.mkdtemp(prefix="snapshot-", dir=_git_dir(fdir))
    try:
        env = dict(SNAPSHOT_IDENTITY, GIT_INDEX_FILE=os.path.join(tmp, "index"))
        _must(fdir, ["read-tree", "HEAD"], clone, copy_dir, env)
        _must(fdir, ["add", "-A"], clone, copy_dir, env)
        tree = _must(fdir, ["write-tree"], clone, copy_dir, env).strip()
        head = _must(fdir, ["rev-parse", "--verify", "-q", "HEAD^{commit}"], clone, copy_dir, env).strip()
        commit = _must(fdir, ["-c", "user.name=flow-factory", "-c", "user.email=engine@flow-factory.invalid",
                              "commit-tree", "--no-gpg-sign", tree, "-p", head, "-m",
                              f"flow-factory snapshot {k}: {reason}"], clone, copy_dir, env).strip()
        # An empty old value: the ref must not exist yet.
        _must(fdir, ["update-ref", "-m", f"flow-factory snapshot {k}", ref, commit, ""], clone, copy_dir, env)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    return ref


def reset_and_clean(fdir, clone, copy_dir):
    """`git read-tree HEAD` on the clone's own index first (design-step
    D-14: the reset then finds no stat data or flag a worker forged, and
    rewrites every tracked file that differs from HEAD), then `git reset
    --hard HEAD`, then `git clean -fd` (ignored files stay): design
    execution_model L92."""
    _must(fdir, ["read-tree", "HEAD"], clone, copy_dir)
    _must(fdir, ["reset", "-q", "--hard", "HEAD"], clone, copy_dir)
    _must(fdir, ["clean", "-q", "-fd"], clone, copy_dir)


def _job_branch(fdir, n):
    try:
        with open(os.path.join(fdir, "jobs", f"issue-{int(n)}", "job.json"), encoding="utf-8") as f:
            branch = json.load(f).get("branch")
    except (OSError, ValueError):
        return None
    return branch if isinstance(branch, str) and branch else None


def copy_refs_to_main(fdir, clone, main, n):
    """Fetch the clone's job branch (to refs/flow-factory/issue-<n>/branch)
    and its refs/flow-factory/issue-<n>/snapshot-* refs into the main
    checkout, with the clone's config compared with J/clone-config first.
    Does nothing, and runs no git, when clone is None or not a directory.
    Returns the main checkout's refs that the fetch wrote or kept."""
    if clone is None or not os.path.isdir(clone):
        return []
    n = int(n)
    copy_dir = os.path.join(fdir, "jobs", f"issue-{n}", "clone-config")
    ns = f"refs/flow-factory/issue-{n}"
    src = os.path.abspath(clone)
    specs = [f"+{ns}/snapshot-*:{ns}/snapshot-*"]
    branch = _job_branch(fdir, n)
    if branch:
        listed = _must(fdir, ["ls-remote", "--", src, f"refs/heads/{branch}"], clone, copy_dir, cwd=main)
        if any(line.split("\t", 1)[-1] == f"refs/heads/{branch}" for line in listed.splitlines()):
            specs.append(f"+refs/heads/{branch}:{ns}/branch")
    _must(fdir, ["fetch", "-q", "--no-tags", "--no-write-fetch-head", "--no-recurse-submodules", "--no-auto-gc",
                 "--", src] + specs, clone, copy_dir, cwd=main)
    out = _must(fdir, ["for-each-ref", "--format=%(refname)", f"{ns}/"], None, None, cwd=main)
    return sorted(line for line in out.splitlines() if line)


def branch_ok(base):
    """Whether base is a branch name the engine fetches and reads (_BRANCH).
    git refuses a ref with any slash-separated part ending in .lock, not
    only the last one."""
    return (isinstance(base, str) and bool(_BRANCH.match(base)) and ".." not in base and "//" not in base
            and not base.endswith(("/", ".")) and "/." not in base and len(base) <= 200
            and not any(part.endswith(".lock") for part in base.split("/")))


def _factory_dir(main, fdir):
    return fdir if fdir is not None else os.path.join(main, p0.factory_rel(main))


def fetch_origin(main, branches, fdir=None):
    """Fetch origin's branches into refs/remotes/origin/<b> of the main
    checkout, one +refs/heads/<b>:refs/remotes/origin/<b> refspec each, so
    the main checkout's own remote.origin.fetch never decides where they go
    (design worker_github_access L10). The person's gh login is the one
    credential helper (decisions Q4). A held ref lock is tried once more
    after a second. (True, "") or (False, reason); a name that is not a
    branch name is refused with no git run."""
    branches = list(branches)
    for b in branches:
        if not branch_ok(b):
            return False, f"branch_invalid {b!r}"
    args = list(ORIGIN_CREDENTIAL) + ["fetch"] + list(FETCH_FLAGS) + ["origin"] + [
        f"+refs/heads/{b}:refs/remotes/origin/{b}" for b in branches]
    try:
        F = _factory_dir(main, fdir)
        rc, _, err = git(F, args, main)
        if rc != 0 and _LOCK_HELD.search(err or ""):
            # Another fetch holds the ref's lock: try once more after a
            # second (design worker_github_access L10).
            time.sleep(1)
            rc, _, err = git(F, args, main)
    except (GitFailed, p0.Refused) as e:
        return False, f"fetch_failed {e}"
    if rc != 0:
        why = p0.first_text(err)
        return False, f"fetch_failed git fetch {p0.exit_text(rc)}" + (f": {why}" if why else "")
    return True, ""


def fetch_into_clone(clone, main, copy_dir, first=False, fdir=None):
    """Copy the main checkout's refs/remotes/origin/* into the clone's
    refs/remotes/origin/*, from the main checkout's path: no network and no
    credential helper (design worker_github_access L10, "then into the job
    clone"). The clone's config is compared with copy_dir first, and a
    difference raises CloneConfigChanged with nothing run (design
    worktrees_ports_bootstrap_auth L49). first=True is prepare's first fetch
    into a new clone, before any worker ran in it and before the copy is
    taken: the one call without the compare. It raises GitFailed when
    copy_dir names a copy that exists; any other call without copy_dir
    raises GitFailed. Raises GitFailed when the fetch fails."""
    if first:
        if copy_dir is not None and os.path.lexists(copy_dir):
            raise GitFailed(f"first_fetch_has_copy: {copy_dir}")
        compare_clone, compare_copy = None, None
    else:
        if copy_dir is None:
            raise GitFailed(f"fetch_into_clone_without_copy: {clone}")
        compare_clone, compare_copy = clone, copy_dir
    F = _factory_dir(main, fdir)
    args = ["-c", "credential.helper=", "fetch"] + list(FETCH_FLAGS) + [
        "--", os.path.abspath(main), "+refs/remotes/origin/*:refs/remotes/origin/*", "^refs/remotes/origin/HEAD"]
    env = None
    if compare_clone is None:
        # No compare, so pin the repository to the clone's own .git as git()
        # does when it compares.
        gitdir = os.path.join(os.path.abspath(clone), ".git")
        env = {"GIT_DIR": gitdir, "GIT_COMMON_DIR": gitdir, "GIT_WORK_TREE": os.path.abspath(clone)}
    rc, _, err = git(F, args, clone, clone=compare_clone, copy_dir=compare_copy, extra_env=env)
    if rc != 0:
        cls = GitTimedOut if rc is None and str(err).startswith(p0.TIMED_OUT) else GitFailed
        raise cls(f"git fetch {p0.exit_text(rc, p0.first_text(err))}")
