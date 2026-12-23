"""The factory engine's git: every git command the engine runs in a job clone
or in the main checkout (plan 1a, section 2.15; design
worktrees_ports_bootstrap_auth L43 and L49-L50, execution_model L90-L92).

A worker can run git in its job clone, and git reads its configuration from
the repository it runs in, so a key such as core.fsmonitor, core.hooksPath or
filter.<x>.clean would make the engine's own git run the worker's program.
So every command here:
- is the real git (which_real: never flow's git wrapper), run with
  `-c core.hooksPath=<F>/git/empty-hooks -c core.fsmonitor=false
  -c core.commitGraph=false -c advice.graftFileDeprecated=false`;
- runs with git_env(F): the caller's environment without FLOW_TIER_DIR,
  FLOW_TIER_CALL and the variables that point git at another repository or
  config, plus GIT_CONFIG_NOSYSTEM=1, GIT_CONFIG_GLOBAL=<F>/git/global.config
  (the engine's own, empty), GIT_TERMINAL_PROMPT=0 and
  GIT_GRAFT_FILE=<F>/git/empty-grafts (the engine's own, empty);
- when it runs in a job clone, first compares the clone's .git/config, and
  .git/config.worktree when present, with the copy prepare took
  (J/clone-config/). Any difference, a missing copy, or a file that cannot
  be read raises CloneConfigChanged(file, key), and no git command runs in
  the clone. The comparison itself reads each file with `git config --file`
  run outside the clone;
- reads no replace refs (GIT_NO_REPLACE_OBJECTS=1, design-step D-32): a
  worker can write .git/refs/replace/, and replace refs are not pushed, so
  without it the engine would hash, compare and commit on objects the branch
  does not hold;
- reads no commit-graph file and no graft file a worker wrote (design-step
  E-02, second layer): a worker can write a clone's .git/objects, and git
  takes a commit's parents from a commit-graph file when one is present, so
  a forged one would change a merge base. The graft advice is off because
  git prints an 8-line "hint:" on stderr whenever it opens a graft file, an
  empty one included, and engine failure reasons are taken from the first
  stderr line.

The protected check, the gate and the push read the base B and the job's
head H in the main checkout, never in the clone (design-step E-02):
main_view fetches the base there, then copies the clone's HEAD into a ref
of the main checkout (copy_head), so every later read is by SHA in the main
checkout.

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
  committed_paths(fdir, main, start, head) -> [path, ...]   read in the main checkout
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
  copy_head(fdir, job, paths, head_ref=None, lock=None) -> H or {"clone_config": [file, key]}
  main_view(fdir, job, paths, base_sha=None, head_ref=None, lock=None)
      -> {"base_sha", "head_sha", "branch_fetched"} or {"clone_config": [file, key]}
      raises p0.CannotCheck
  origin_push_url(fdir, main) -> URL or None
  push_job_branch(fdir, job, paths, sha, new, base_sha=None, expect=None)
      the engine's one git push; the caller holds the job lock; raises
      p0.PushRefused, p0.CannotCheck, p0.Refused or p0.StageFails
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

import contextlib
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
# The engine push's own settings (design-step E-12 step 4): the main
# checkout's .git/config, which git_env keeps, could otherwise make the push
# also send annotated tags (push.followTags; pushing a tag is a Tier 3
# action), sign it, or send push options. An empty push.pushOption clears
# the list.
PUSH_CONFIG = ("-c", "push.followTags=false", "-c", "push.gpgSign=false", "-c", "push.pushOption=")
# The engine push's own time limit, in seconds: the call uploads the job's
# new objects, which can take far longer than git()'s 60 s for a metadata
# call (a large first pack, a slow uplink). A push stopped at this limit is
# no_answer and is tried again at the next pass.
PUSH_TIMEOUT = 1800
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
    """<F>/git, with an empty global.config, an empty empty-grafts and an
    empty empty-hooks/, created when missing (F itself must exist). A
    global.config or empty-grafts that is not an empty regular file is
    written empty again; an empty-hooks that holds anything is refused."""
    gdir = os.path.join(fdir, "git")
    hooks = os.path.join(gdir, "empty-hooks")
    conf = os.path.join(gdir, "global.config")
    grafts = os.path.join(gdir, "empty-grafts")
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
        for empty in (conf, grafts):
            if os.path.islink(empty) or not os.path.isfile(empty) or os.path.getsize(empty) != 0:
                if os.path.islink(empty):
                    os.unlink(empty)
                _atomic_write(empty, "")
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
               GIT_TERMINAL_PROMPT="0", GIT_NO_REPLACE_OBJECTS="1",
               GIT_GRAFT_FILE=os.path.join(gdir, "empty-grafts"))
    return env


def git_argv(fdir, args):
    """The argv git() runs: the real git, the four -c flags, then args."""
    hooks = os.path.join(fdir, "git", "empty-hooks")
    return [real_git(), "-c", f"core.hooksPath={hooks}", "-c", "core.fsmonitor=false",
            "-c", "core.commitGraph=false", "-c", "advice.graftFileDeprecated=false"] + list(args)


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


def committed_paths(fdir, main, start, head):
    """The paths `git diff --name-status -z <start>..<head>` names, both
    paths of a rename or copy, in byte order (design-step D-14), read in the
    main checkout (design-step E-02): head is the commit copy_head copied
    there, and nothing of the job clone's object store or refs is read.
    Raises GitFailed when start or head names no commit in the main checkout
    (a check that cannot run, never "no change") or the diff fails."""
    for name in (start, head):
        if not _hex_sha(name) or _commit_in(fdir, main, name) != name:
            raise GitFailed(f"git diff cannot_check {str(name)[:80]!r} names no commit in the main checkout")
    rc, out, err = git(fdir, ["diff", "--name-status", "-z", f"{start}..{head}", "--"], main)
    if rc != 0:
        cls = GitTimedOut if rc is None and str(err).startswith(p0.TIMED_OUT) else GitFailed
        raise cls(f"git diff {p0.exit_text(rc, p0.first_text(err))}")
    return byte_sorted(set(_record_paths(out, True)))


def attribution_line(line):
    """Whether one commit message line is an attribution line: the shared
    rule of _flow_attribution (a Co-Authored-By trailer that names Claude or
    an anthropic.com address, a Claude-Session trailer, the Claude Code
    footer as the whole line, or a line that is only a Claude Code session
    URL, the line read as markdown first)."""
    return _flow_attribution.attribution_line(line)


def attribution_found(fdir, clone, copy_dir, start, exclude=()):
    """[(commit id, [attribution line, ...]), ...], oldest first (`git
    rev-list --reverse`), for the commits reachable from HEAD and not from
    start or any of the exclude commits whose message has an attribution
    line. Each message is read as raw bytes (_commit_object) and split into
    lines by the shared rule (_flow_attribution.split_lines)."""
    ids = _must(fdir, ["rev-list", "--reverse", "HEAD", "--not", start] + list(exclude), clone, copy_dir).split()
    found = []
    for c in ids:
        lines = _flow_attribution.attribution_lines(_commit_object(fdir, clone, copy_dir, c)["message"])
        if lines:
            found.append((c, lines))
    return found


def attribution_commits(fdir, clone, copy_dir, start, exclude=()):
    """The ids of the commits attribution_found names, oldest first."""
    return [c for c, _ in attribution_found(fdir, clone, copy_dir, start, exclude)]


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


def tree_names(fdir, clone, copy_dir, rev="HEAD"):
    """Every path rev's tree holds in the clone (`ls-tree -r -z
    --full-tree --name-only`), as bytes, in git's order: the committed
    names, whatever the working tree or the clone's index holds. Raises
    GitFailed unless git exits 0."""
    rc, out, err = git_bytes(fdir, ["ls-tree", "-r", "-z", "--full-tree", "--name-only", rev, "--"], clone,
                             clone=clone, copy_dir=copy_dir)
    if rc != 0:
        cls = GitTimedOut if rc is None and str(err).startswith(p0.TIMED_OUT) else GitFailed
        raise cls(f"git ls-tree {p0.exit_text(rc, p0.first_text(err))}")
    return [p for p in out.split(b"\0") if p]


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


def _hex_sha(value):
    """Whether value is a full object id: 40 or 64 lowercase hex."""
    return isinstance(value, str) and re.fullmatch(r"[0-9a-f]{40}|[0-9a-f]{64}", value) is not None


def _commit_in(fdir, repo, name):
    """The commit name resolves to in repo (the main checkout), or None."""
    rc, out, _ = git(fdir, ["rev-parse", "--verify", "-q", f"{name}^{{commit}}"], repo)
    sha = (out or "").strip()
    return sha if rc == 0 and _hex_sha(sha) else None


def _issue_of(job):
    n = job.get("issue")
    return n if isinstance(n, int) and not isinstance(n, bool) and n > 0 else None


def _job_copy_dir(fdir, job):
    """J/clone-config of the job: by its issue number, or, for a job that
    names only a worktree (P16's hook-check part), the job whose job.json
    names that worktree; None when there is none."""
    n = _issue_of(job)
    if n is not None:
        return os.path.join(fdir, "jobs", f"issue-{n}", "clone-config")
    return _copy_dir_of(fdir, job.get("worktree"))


def copy_head(fdir, job, paths, head_ref=None, lock=None):
    """Copy the job clone's HEAD into the main checkout (design-step E-02
    steps 3-4) and return H, the commit head_ref then names there, or
    {"clone_config": [file, key]} when the clone's config differs from its
    prepare copy, in which case no git runs in the clone.

    HEAD is fetched, not the job branch: a clone always has a HEAD. head_ref
    defaults to refs/flow-factory/issue-<n>/head, n being job["issue"]. lock,
    a context-manager callable or None, is held around the fetch and the read
    of H only. Raises p0.CannotCheck (cause git) when the copy or the read
    fails: a failed copy is never "no change"."""
    clone = job.get("worktree")
    n = _issue_of(job)
    if head_ref is None:
        if n is None:
            raise p0.CannotCheck(f"copy_failed no head ref: the job names no issue ({job.get('issue')!r})", "git")
        head_ref = f"refs/flow-factory/issue-{n}/head"
    if not isinstance(clone, str) or not clone or not os.path.isdir(clone):
        raise p0.CannotCheck(f"copy_failed no clone folder {clone!r}", "git")
    copy_dir = _job_copy_dir(fdir, job)
    if copy_dir is None:
        return {"clone_config": ["config", NO_COPY]}
    changed = config_changed(clone, copy_dir)
    if changed is not None:
        return {"clone_config": list(changed)}
    held = lock() if lock is not None else contextlib.nullcontext()
    try:
        with held:
            _must(fdir, ["fetch"] + list(FETCH_FLAGS) + ["--", os.path.abspath(clone), f"+HEAD:{head_ref}"],
                  clone, copy_dir, cwd=paths.main)
            head = _commit_in(fdir, paths.main, head_ref)
    except CloneConfigChanged as e:
        return {"clone_config": [e.file, e.key]}
    except GitFailed as e:
        raise p0.CannotCheck(f"copy_failed {e}", "git")
    if head is None:
        raise p0.CannotCheck(f"copy_failed {head_ref} names no commit in the main checkout", "git")
    return head


def main_view(fdir, job, paths, base_sha=None, head_ref=None, lock=None):
    """The base B and the job's head H, both read in the main checkout
    (design-step E-02), for the protected check, the gate and the push.

    1. With base_sha None, origin's base branch is fetched into the main
       checkout; a failed fetch raises p0.CannotCheck (cause fetch). With
       base_sha given, nothing is fetched for the base, and base_sha must
       name a commit in the main checkout. When the job has a PR, its branch
       is fetched in a fetch of its own, whose failure only makes
       branch_fetched false (a deleted remote branch must not fail the base
       fetch).
    2. B is refs/remotes/origin/<base> in the main checkout (or base_sha).
    3-4. copy_head: the clone's config is compared with its prepare copy (a
       difference is returned as {"clone_config": [file, key]}, with no git
       run in the clone), then the clone's HEAD is fetched into head_ref and
       H read from it, holding lock (when given) around those two steps only.
    5. fetch_into_clone, so the clone's refs/remotes/origin/* are fresh for
       the next worker; nothing reads them.
    Returns {"base_sha", "head_sha", "branch_fetched"}. Any step that cannot
    run raises p0.CannotCheck; it is never read as "no change"."""
    main = paths.main
    base = job.get("base")
    if not branch_ok(base):
        raise p0.CannotCheck(f"base_invalid {base!r}", "git")
    if base_sha is None:
        ok, why = fetch_origin(main, [base], fdir)
        if not ok:
            raise p0.CannotCheck(why, "fetch")
    branch_fetched = False
    branch = job.get("branch")
    if job.get("pr") and branch_ok(branch):
        branch_fetched, _ = fetch_origin(main, [branch], fdir)
    if base_sha is None:
        b = _commit_in(fdir, main, f"refs/remotes/origin/{base}")
        if b is None:
            raise p0.CannotCheck(f"base_unresolved refs/remotes/origin/{base}", "git")
    else:
        if not _hex_sha(base_sha) or _commit_in(fdir, main, base_sha) != base_sha:
            raise p0.CannotCheck(f"base_unresolved {str(base_sha)[:80]!r} names no commit in the main checkout",
                                 "git")
        b = base_sha
    head = copy_head(fdir, job, paths, head_ref=head_ref, lock=lock)
    if isinstance(head, dict):
        return head
    try:
        fetch_into_clone(job["worktree"], main, _job_copy_dir(fdir, job), fdir=fdir)
    except CloneConfigChanged as e:
        return {"clone_config": [e.file, e.key]}
    except GitFailed as e:
        raise p0.CannotCheck(f"fetch_into_clone_failed {e}", "git")
    return {"base_sha": b, "head_sha": head, "branch_fetched": bool(branch_fetched)}


def origin_push_url(fdir, main):
    """The main checkout's remote.origin.url, read with `git config --get`
    under git_env(fdir), the environment the engine's push runs under
    (design-step E-12 step 4), or None when it has none."""
    rc, out, _ = git(fdir, ["config", "--get", "remote.origin.url"], main)
    url = (out or "").strip()
    return url if rc == 0 and url else None


def _no_answer(rc, err):
    """Whether a git call got no answer (stopped at its time limit), as
    opposed to failing to start or exiting non-zero."""
    return rc is None and str(err).startswith(p0.TIMED_OUT)


def _push_rejected(out, ref):
    """The reason of the porcelain line that shows ref rejected (flag "!"),
    or None when no line does. A porcelain line is
    "<flag>\t<from>:<to>\t<summary>"."""
    for line in (out or "").splitlines():
        parts = line.split("\t")
        if len(parts) >= 2 and parts[0] == "!" and parts[1].endswith(":" + ref):
            return (parts[2].strip() if len(parts) > 2 else "") or "rejected"
    return None


def _push_fields(paths, job, new, fields):
    """Set fields in job.json as it is on disk, nothing else of it changed
    (never the decision's new job, which must not reach disk before its
    effects finish), and in new. The caller holds the job lock."""
    import _flow_factory_jobs as jobs
    n = job["issue"]
    disk = jobs.read_job(paths, n)
    if not isinstance(disk, dict):
        raise p0.Refused(f"job_unreadable job=issue-{n}")
    disk.update(fields)
    jobs.write_job(paths, disk)
    if new is not None:
        new.update(fields)


def push_job_branch(fdir, job, paths, sha, new, base_sha=None, expect=None):
    """The engine's one git push (design-step E-12): push sha, the job's
    head H, to the job branch on origin, from the main checkout. The caller
    must hold the job lock (jobs.job_lock); without it this raises
    Refused("lock_not_held ...") and runs no git.

    1. main_view (with base_sha when given). A clone config difference is a
       clone_config finding. Then Refused("push_sha_not_head <sha12> <H12>")
       when sha is not main_view's H, before any check; the protected check
       (when push) on sha, whose findings raise PushRefused; then, when
       expect is not None (the head of the stage result being decided, or
       the string "none" for a result with no head), StageFails
       ("push_head_not_stage_head <sha12> <expect12>") when it differs from
       sha. A check that cannot run raises CannotCheck.
    2. ls-remote of the job branch at origin's URL; when it already holds
       sha, no push runs and step 5 follows. A failed ls-remote is never
       read as "branch absent": no answer raises Refused("push_failed
       no_answer"), any other failure StageFails("push_failed <first
       line>").
    3. The event line push_started {sha}, and push_pending = sha written on
       disk and on new, before git runs.
    4. git ORIGIN_CREDENTIAL PUSH_CONFIG push --porcelain
       --no-recurse-submodules <url> <sha>:refs/heads/<branch>, in the main
       checkout, url being remote.origin.url there (never pushurl), with
       PUSH_TIMEOUT (1800 s) as its time limit; ls-remote and the config
       read keep git()'s 60 s. Never forced. No answer raises
       Refused("push_failed no_answer"); the ref rejected in the porcelain
       output ("!") clears push_pending on disk
       and on new and raises StageFails("push_rejected <reason>"); any other
       failure keeps push_pending (a dropped connection may have landed the
       push) and raises StageFails("push_failed <first line>").
    5. head_sha = sha and push_pending = null, on disk and on new, then the
       event line pushed {sha}.
    No commit message is read."""
    import _flow_factory_gate as gate
    import _flow_factory_jobs as jobs
    n = _issue_of(job)
    if n is None:
        raise p0.Refused(f"push_job_invalid issue {job.get('issue')!r}")
    jobs._need_job_lock(n)
    if not _hex_sha(sha):
        raise p0.Refused(f"push_sha_invalid {str(sha)[:80]!r}")
    branch = job.get("branch")
    if not branch_ok(branch):
        raise p0.Refused(f"branch_invalid {str(branch)[:80]!r}")
    view = main_view(fdir, job, paths, base_sha=base_sha)
    if "clone_config" not in view and view["head_sha"] != sha:
        raise p0.Refused(f"push_sha_not_head {sha[:12]} {view['head_sha'][:12]}")
    # "push" is the check's moment here (E-14 allowlist).
    findings = gate.protected_violations(fdir, job, paths, view, "push")
    if findings:
        raise p0.PushRefused(findings)
    if expect is not None and expect != sha:
        raise p0.StageFails(f"push_head_not_stage_head {sha[:12]} {str(expect)[:12]}")
    main = paths.main
    url = origin_push_url(fdir, main)
    if url is None:
        raise p0.StageFails("push_failed the main checkout has no remote.origin.url")
    ref = f"refs/heads/{branch}"
    rc, out, err = git(fdir, list(ORIGIN_CREDENTIAL) + ["ls-remote", "--", url, ref], main)
    if rc != 0:
        if _no_answer(rc, err):
            raise p0.Refused("push_failed no_answer")
        raise p0.StageFails(f"push_failed {p0.first_text(err or '') or p0.exit_text(rc)}")
    if not any(line.split("\t") == [sha, ref] for line in (out or "").splitlines()):
        jobs.append_event(paths, n, {"type": "push_started", "job": job.get("key"), "sha": sha})
        _push_fields(paths, job, new, {"push_pending": sha})
        # "push" is the git subcommand here (E-14 allowlist).
        rc, out, err = git(fdir, list(ORIGIN_CREDENTIAL) + list(PUSH_CONFIG)
                           + ["push", "--porcelain", "--no-recurse-submodules", url, f"{sha}:{ref}"], main,
                           timeout=PUSH_TIMEOUT)
        if rc != 0:
            if _no_answer(rc, err):
                raise p0.Refused("push_failed no_answer")
            rejected = _push_rejected(out, ref)
            if rejected is not None:
                _push_fields(paths, job, new, {"push_pending": None})
                raise p0.StageFails(f"push_rejected {rejected}")
            raise p0.StageFails(f"push_failed {p0.first_text(err or '') or p0.exit_text(rc)}")
    _push_fields(paths, job, new, {"head_sha": sha, "push_pending": None})
    jobs.append_event(paths, n, {"type": "pushed", "job": job.get("key"), "sha": sha})
