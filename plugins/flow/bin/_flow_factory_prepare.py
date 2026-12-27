"""[flow] The factory's prepare directive and the rerunOn re-bootstrap (plan 1c
B7; design stages L47-L58, worktrees_ports_bootstrap_auth L33-L51).

The launcher runs prepare in its own process (Launcher.run_prepare), with the
lease it writes for every directive. run_prepare does, in order:

  1. fetch: origin/<base> into the main checkout, and the job's branch too
     when the job has a PR (fgit.fetch_origin);
  2. the job's folders in the worker area (jobs.job_folders: io, io/in,
     io/out, state, mode 0700, never through a link);
  3. the clone, <area>/worktrees/issue-N:
     - a new one: branch_name and the goal id, then `git clone --no-checkout
       --no-hardlinks <main checkout>` into a folder beside it, origin set to
       the main checkout's origin URL, the refs the clone copied from the
       main checkout's branches removed, the base fetched from the main
       checkout (fgit.fetch_into_clone, first=True), the branch checked out
       at refs/remotes/origin/<base>, the clone's .git/config (and
       config.worktree) copied to J/clone-config, then the folder renamed
       into place. A clone folder is never there without its copy, except
       when something other than the engine made it;
     - a reused one (row 50, the paths into prepare after rows 44c, 44d, 51
       and 51b, or a prepare that failed after the clone was made): every git
       command compares the clone's config with J/clone-config first
       (CloneConfigChanged, nothing run); a dirty tree is snapshotted to
       refs/flow-factory/issue-N/snapshot-<k> and reset (row 66), the base
       and the job's branch fetched in from the main checkout, the branch
       checked out, and, when the job has a PR, fast-forwarded to origin's
       branch (a branch that cannot fast-forward fails tree_dirty);
  4. the ignore rules: <runtime dir>/runs/.gitignore holding `*`, and each
     of fgit.ignore_lines appended once to .git/info/exclude;
  5. io/in/job.env with the job's four values;
  6. bootstrap (view B: tiers.bootstrap_settings): the copy entries checked
     (check_copy); on a reused clone, the pre-launch config-loading check
     (launch.prelaunch_config_loading), whose first path fails tree_dirty;
     the commands, each under the sandbox runner (fsandbox.run) with the
     job's sandbox settings (launch.launch_settings), the clone as working
     folder and bootstrap_env, after the runner's self-test; then the copy
     entries copied from the main checkout; the ignored config-loading files
     bootstrap made or changed are listed with their sha256 in
     J/bootstrap-config-loading.json (decisions O8);
  7. the clean-tree guard: git status, less the ignore list, is empty.

The result is {"outcome", "terminal_reason", "detail", "prepared"}: completed
with prepared = {branch, goal_id, worktree, io_dir}, which row 11 writes into
job.json, or error with terminal_reason one of
  bootstrap_failed, copy_refused, tree_dirty     (failure_needs_person, T:12)
  fetch_failed, clone_config_changed, clone_refused, git_failed,
  worker_area_refused, worker_area_changed, worker_folder_refused,
  worker_file_refused, base_invalid, io_failed, internal_error
and detail naming the cause (a refused host as host=<h>, a write the sandbox
refused as refused_write=<path>: a path printed with "Operation not
permitted" that does not exist after the command; srt prints a refused read
and a refused write the same way on macOS, so the effect decides).

rebootstrap(paths, job, record) is row 32's re-bootstrap: the commands again
when a file changed by the clone's last commit (HEAD^1..HEAD, the sync's
merge) matches a rerunOn glob.

API:
  BOOTSTRAP_CACHE_VARS
  branch_name(title, n, taken, check=None) -> str
  check_copy(paths, n, clone, copy_dir, entry) -> None (PrepareFailed)
  run_prepare(paths, job, directive, record, lock=None, on_child=None) -> result dict
  rebootstrap(paths, job, record) -> "ran" | "skipped"   (Refused)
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

import fnmatch
import json
import re
import shutil
import stat
import traceback

_BIN_DIR = os.path.dirname(os.path.realpath(__file__))
if _BIN_DIR not in sys.path:
    sys.path.append(_BIN_DIR)

import _flow_factory as ff
from _flow_factory import Refused
import _flow_factory_jobs as jobs
import _flow_factory_gate as fgate
import _flow_factory_git as fgit
import _flow_factory_tiers as ftiers
import _flow_factory_sandbox as fsandbox
# The launch module imports this one at its top; each name below is read
# from it at call time, so the import order does not matter.
import _flow_factory_launch as flaunch
from _journal_atomic import JournalAtomicError, _atomic_write

# Package-manager caches point into the job's state folder, which the sandbox
# lets bootstrap write (spec "Bootstrap"; list Inferred).
BOOTSTRAP_CACHE_VARS = ("XDG_CACHE_HOME", "npm_config_cache", "PIP_CACHE_DIR")
SLUG_MAX = 40
CONFIG_CAP = 1024 * 1024
COPY_CAP = 16 * 1024 * 1024
_NOT_PERMITTED = re.compile(r"^[^:\n]*: (/[^\n]*?): Operation not permitted$")
_SCOPE = re.compile(r"^scope:\s*$")
_SCOPE_BRANCH = re.compile(r"^\s+branch:\s*(.*?)\s*$")


class PrepareFailed(Exception):
    def __init__(self, kind, detail):
        Exception.__init__(self, f"{kind} {detail}")
        self.kind = kind
        self.detail = detail


# ---------------------------------------------------------------- names

def branch_name(title, n, taken, check=None):
    """feature/issue-<n>-<slug>, or the first of -2, -3, ... not in taken.
    The slug is the title in lower case with every run of characters outside
    [a-z0-9] made one -, trimmed of - at both ends and cut to SLUG_MAX
    characters, or `issue` when nothing is left. check(name) -> bool, when
    given, must accept the name (git check-ref-format --branch). At most
    len(taken) + 1 names are tried: a check that refuses them all raises
    GitFailed."""
    slug = re.sub(r"[^a-z0-9]+", "-", (title or "").lower()).strip("-")[:SLUG_MAX].strip("-") or "issue"
    base = f"feature/issue-{int(n)}-{slug}"
    for k in range(1, len(taken) + 2):
        name = base if k == 1 else f"{base}-{k}"
        if name not in taken and (check is None or check(name)):
            return name
    raise fgit.GitFailed(f"git check-ref-format refused {base} and every suffix to -{len(taken) + 1}")


def _check_ref_format(fdir, main):
    """check(name) for branch_name: True when git check-ref-format --branch
    accepts the name. Every name branch_name builds is made of [a-z0-9-/],
    which git accepts, so a refusal is git failing: GitFailed (git_failed),
    never False, which would send branch_name on to -2, -3, ... for ever."""
    def check(name):
        rc, _, err = fgit.git(fdir, ["check-ref-format", "--branch", name], main)
        if rc != 0:
            raise fgit.GitFailed(f"git check-ref-format {ff.exit_text(rc, ff.first_text(err))}")
        return True
    return check


def _title(paths, n):
    """The issue's title, from the issue set row 66i rendered issue.md from
    (J/sync/issue-set.json, an engine file), or "" (source Inferred)."""
    path = os.path.join(jobs.job_dir(paths, n), "sync", "issue-set.json")
    try:
        if os.path.islink(path):
            return ""
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
    except (OSError, ValueError):
        return ""
    for item in data.get("items") or [] if isinstance(data, dict) else []:
        if isinstance(item, list) and len(item) == 2 and item[0] == "title" and isinstance(item[1], str):
            return item[1]
    return ""


def _goal_files(paths, ref):
    """{name: bytes} of the *.goal.yaml files in <runtime dir>/goals at ref,
    read through tiers.read_at (regular files only)."""
    _, runtime = fgit._flow_dirs(paths.fdir)
    folder = f"{runtime}/goals"
    rc, out, err = fgit.git(paths.fdir, ["ls-tree", "-z", "--name-only", ref, "--", folder + "/"], paths.main)
    if rc != 0:
        raise fgit.GitFailed(f"git ls-tree {ff.exit_text(rc, ff.first_text(err))}")
    files = {}
    for path in out.split("\0"):
        name = path.rsplit("/", 1)[-1]
        if not path or not name.endswith(".goal.yaml"):
            continue
        try:
            data, _ = ftiers.read_at(paths.main, ref, path, paths.fdir, label="goal")
        except ftiers.Unreadable:
            continue
        if data is not None:
            files[name] = data
    return files


def _scope_branch(data):
    """The scope.branch value of a goal file's text, or None."""
    inside = False
    for line in data.decode("utf-8", "replace").splitlines():
        if _SCOPE.match(line):
            inside = True
            continue
        if inside:
            if line and not line[0].isspace():
                break
            m = _SCOPE_BRANCH.match(line)
            if m:
                return m.group(1).strip("'\"")
    return None


def _taken_branches(paths, n, ref, goals):
    """The branch names prepare may not pick (design stages L48): the main
    checkout's branches, the branches on origin, every other job's recorded
    branch (its clone's branch), and every scope.branch of a goal file at
    origin/<base>."""
    taken = set()
    out = fgit._must(paths.fdir, ["for-each-ref", "--format=%(refname)", "refs/heads/", "refs/remotes/origin/"],
                     None, None, cwd=paths.main)
    for ref_name in out.splitlines():
        for prefix in ("refs/heads/", "refs/remotes/origin/"):
            if ref_name.startswith(prefix):
                taken.add(ref_name[len(prefix):])
    rc, out, err = fgit.git(paths.fdir, list(fgit.ORIGIN_CREDENTIAL) + ["ls-remote", "--heads", "origin"],
                            paths.main)
    if rc != 0:
        raise PrepareFailed("fetch_failed", f"git ls-remote {ff.exit_text(rc, ff.first_text(err))}")
    for line in out.splitlines():
        name = line.split("\t", 1)[-1]
        if name.startswith("refs/heads/"):
            taken.add(name[len("refs/heads/"):])
    for m, job in jobs.jobs(paths):
        if m != n and isinstance(job, dict) and isinstance(job.get("branch"), str):
            taken.add(job["branch"])
    for data in goals.values():
        b = _scope_branch(data)
        if b:
            taken.add(b)
    return taken


def _goal_id(n, goals):
    """issue-N, or issue-N-f<k> with the first k from 1 whose goal file is
    not at origin/<base> when issue-N.goal.yaml is there (k Inferred).
    Names are compared folded: on a file system that ignores case,
    Issue-7.goal.yaml is the file issue-7.goal.yaml."""
    names = {ftiers._folded(x) for x in goals}
    if f"issue-{n}.goal.yaml" not in names:
        return f"issue-{n}"
    k = 1
    while f"issue-{n}-f{k}.goal.yaml" in names:
        k += 1
    return f"issue-{n}-f{k}"


# ---------------------------------------------------------------- files

def _remove(path):
    """Remove an engine-made folder or file, never following a link."""
    try:
        st = os.lstat(path)
    except FileNotFoundError:
        return
    if stat.S_ISDIR(st.st_mode):
        shutil.rmtree(path)
    else:
        os.unlink(path)


def _write_bytes(path, data, mode):
    """Write data to path through a new file beside it and a rename (the
    bytes as they are; _atomic_write takes UTF-8 text only)."""
    tmp = f"{path}.flow-prepare.tmp"
    _remove(tmp)
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL | getattr(os, "O_NOFOLLOW", 0), mode)
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(data)
            f.flush()
            os.fsync(f.fileno())
        os.chmod(tmp, mode)
        os.replace(tmp, path)
    except BaseException:
        _remove(tmp)
        raise


def _real_dirs(root, rel):
    """Make root/rel and each folder between, refusing a link or a file on
    the way (clone_refused). root itself must be a real folder."""
    level = root
    for part in [p for p in rel.split("/") if p]:
        level = os.path.join(level, part)
        try:
            st = os.lstat(level)
        except FileNotFoundError:
            os.mkdir(level, 0o755)
            continue
        if not stat.S_ISDIR(st.st_mode):
            raise PrepareFailed("clone_refused", f"path={level} reason={'link' if stat.S_ISLNK(st.st_mode) else 'not_folder'}")
    return level


def _write_ignore_rules(paths, clone):
    """<runtime dir>/runs/.gitignore = `*`; each ignore line appended once to
    .git/info/exclude (design stages L52-L58)."""
    _, runtime = fgit._flow_dirs(paths.fdir)
    runs = _real_dirs(clone, f"{runtime}/runs")
    _atomic_write(os.path.join(runs, ".gitignore"), "*\n")
    info = _real_dirs(clone, ".git/info")
    exclude = os.path.join(info, "exclude")
    text = ""
    if os.path.lexists(exclude):
        try:
            text = jobs.read_worker_file(exclude, CONFIG_CAP).decode("utf-8")
        except (Refused, UnicodeDecodeError) as e:
            raise PrepareFailed("clone_refused", f"path={exclude} {e}")
    have = set(text.splitlines())
    add = [line for line in fgit.ignore_lines(paths.fdir) if line not in have]
    if add:
        if text and not text.endswith("\n"):
            text += "\n"
        _atomic_write(exclude, text + "".join(x + "\n" for x in add))


def _record_snapshot(paths, n, job_key, did, ref, reason, lock):
    """job.json snapshots and a snapshot event, as a fresh worker launch
    records them (launch._fresh_tree)."""
    with lock():
        job = jobs.read_job(paths, n)
        at = ff.utc_now()
        entry = {"ref": ref, "k": int(ref.rsplit("-", 1)[1]), "reason": reason, "at": at}
        if isinstance(job, dict):
            job["snapshots"] = list(job.get("snapshots") or []) + [entry]
            job["updated_at"] = at
            jobs.write_job(paths, job)
            snaps = job["snapshots"]
        else:
            snaps = [entry]
        jobs.append_event(paths, n, dict({"type": "snapshot", "job": job_key, "directive": did}, **entry,
                                         snapshots=snaps))


# ---------------------------------------------------------------- the clone

def _new_clone(paths, n, wt, copy_dir, base, branch):
    """The clone in a folder beside wt, renamed to wt once its config copy
    is in J/clone-config."""
    F = paths.fdir
    if os.path.lexists(copy_dir):
        # A copy with no clone (a prepare stopped after the copy, before the
        # rename): it belongs to no clone now.
        _remove(copy_dir)
    tmp = os.path.join(os.path.dirname(wt), f".issue-{int(n)}.new")
    _remove(tmp)
    main = os.path.abspath(paths.main)
    rc, _, err = fgit.git(F, ["clone", "-q", "--no-checkout", "--no-hardlinks", "--", main, tmp],
                          os.path.dirname(wt), timeout=600)
    if rc != 0:
        raise fgit.GitFailed(f"git clone {ff.exit_text(rc, ff.first_text(err))}")
    gitdir = os.path.join(tmp, ".git")
    pin = {"GIT_DIR": gitdir, "GIT_COMMON_DIR": gitdir, "GIT_WORK_TREE": tmp}

    def tgit(args):
        # No worker has run in the new clone and its copy does not exist
        # yet: the commands before the copy run without the compare, pinned
        # to the clone's own .git.
        rc, out, err = fgit.git(F, args, tmp, extra_env=pin, timeout=600)
        if rc != 0:
            raise fgit.GitFailed(f"git {args[0]} {ff.exit_text(rc, ff.first_text(err))}")
        return out

    url = fgit._must(F, ["config", "--get", "remote.origin.url"], None, None, cwd=main).strip()
    tgit(["remote", "set-url", "origin", url])
    # The clone copied the main checkout's branches as its origin refs and
    # its current branch as a branch: none of them is origin's. Only the
    # main checkout's refs/remotes/origin/* come in (fetch_into_clone).
    for ref in tgit(["for-each-ref", "--format=%(refname)", "refs/remotes/"]).split():
        tgit(["update-ref", "--no-deref", "-d", ref])
    fgit.fetch_into_clone(tmp, main, copy_dir, first=True, fdir=F)
    tgit(["checkout", "-q", "--no-track", "-b", branch, f"refs/remotes/origin/{base}"])
    for ref in tgit(["for-each-ref", "--format=%(refname)", "refs/heads/"]).split():
        if ref != f"refs/heads/{branch}":
            tgit(["update-ref", "--no-deref", "-d", ref])
    # The clone key (design-step D-21): the wrapper's and the caller module's
    # cwd lookups find no factory in a repository that has it, or in one
    # nested in such a repository, so a probe record a worker plants in its
    # clone is never read. Set before the config copy, so the engine's
    # compare keeps holding.
    tgit(["config", "flow.factoryClone", f"issue-{int(n)}"])
    os.mkdir(copy_dir, 0o700)
    for name in ff.CLONE_CONFIG_FILES:
        src = os.path.join(gitdir, name)
        if os.path.isfile(src) and not os.path.islink(src):
            with open(src, "rb") as f:
                data = f.read()
            _write_bytes(os.path.join(copy_dir, name), data, 0o600)
    os.rename(tmp, wt)


def _reuse_clone(paths, n, job, did, wt, copy_dir, base, branch, goal_id, pr, lock):
    """A clone that is there already: snapshot and reset a dirty tree, fetch
    the base and the branch in, check the branch out, and fast-forward it to
    origin's branch when the job has a PR. Every command compares the
    clone's config first."""
    F = paths.fdir
    if fgit.tree_dirty(F, wt, copy_dir, n, goal_id, "prepare"):
        reason = f"prepare {did}"
        ref = fgit.snapshot(F, wt, copy_dir, n, reason)
        _record_snapshot(paths, n, job["key"], did, ref, reason, lock)
        fgit.reset_and_clean(F, wt, copy_dir)
    fgit.fetch_into_clone(wt, paths.main, copy_dir, fdir=F)
    head = fgit.git(F, ["symbolic-ref", "-q", "--short", "HEAD"], wt, clone=wt, copy_dir=copy_dir)[1].strip()
    if head != branch:
        fgit._must(F, ["checkout", "-q", branch], wt, copy_dir)
    if pr:
        rc, _, err = fgit.git(F, ["merge", "-q", "--ff-only", f"refs/remotes/origin/{branch}"], wt, clone=wt,
                              copy_dir=copy_dir)
        if rc != 0:
            raise PrepareFailed("tree_dirty", f"branch={branch} not_fast_forward origin/{branch}")


# ---------------------------------------------------------------- bootstrap

def check_copy(paths, n, clone, copy_dir, entry):
    """Refuse a bootstrap.copy entry (copy_refused, design
    worktrees_ports_bootstrap_auth L35): a path that is absolute or leaves
    the repository (.. or .), a config-loading path, a path the plugin's
    default protected set names (design-step E-18), a source in the main
    checkout that is a link at any level, missing or not a regular file, a
    destination in the clone with a link on its way, or a path the clone's
    git does not ignore (a tracked file included)."""
    def refuse(reason):
        raise PrepareFailed("copy_refused", f"entry={entry} reason={reason}")

    parts = entry.split("/")
    if entry.startswith("/") or any(p in ("", ".", "..") for p in parts):
        refuse("outside")
    if flaunch.config_loading(entry):
        refuse("config_loading")
    try:
        protected = fgate.protected_default(paths.fdir)
    except ff.CannotCheck as e:
        raise fgit.GitFailed(str(e))
    if any(fgate.path_matches(p, entry) for p in protected):
        refuse("protected")
    for root, side in ((paths.main, "source"), (clone, "destination")):
        level = root
        for i, part in enumerate(parts):
            level = os.path.join(level, part)
            try:
                st = os.lstat(level)
            except FileNotFoundError:
                if side == "source":
                    refuse("missing")
                break
            if stat.S_ISLNK(st.st_mode):
                refuse(f"{side}_link")
            last = i == len(parts) - 1
            if last and side == "source" and not stat.S_ISREG(st.st_mode):
                refuse("not_regular")
            if not last and not stat.S_ISDIR(st.st_mode):
                refuse(f"{side}_not_folder")
    rc, _, err = fgit.git(paths.fdir, ["check-ignore", "-q", "--", entry], clone, clone=clone, copy_dir=copy_dir)
    if rc == 1:
        refuse("not_ignored")
    if rc != 0:
        raise fgit.GitFailed(f"git check-ignore {ff.exit_text(rc, ff.first_text(err))}")


def _copy(paths, clone, entry):
    src = os.path.join(paths.main, entry)
    flags = os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0)
    fd = os.open(src, flags)
    try:
        st = os.fstat(fd)
        if not stat.S_ISREG(st.st_mode) or st.st_size > COPY_CAP:
            raise PrepareFailed("copy_refused", f"entry={entry} reason=not_regular")
        data = b""
        while True:
            chunk = os.read(fd, 1 << 20)
            if not chunk:
                break
            data += chunk
    finally:
        os.close(fd)
    parent = _real_dirs(clone, os.path.dirname(entry)) if "/" in entry else clone
    dst = os.path.join(parent, os.path.basename(entry))
    if os.path.islink(dst):
        raise PrepareFailed("copy_refused", f"entry={entry} reason=destination_link")
    _write_bytes(dst, data, stat.S_IMODE(st.st_mode) & 0o777)


def _ignored_config_loading(paths, clone, copy_dir):
    """{path: sha256 or None} of the clone's ignored config-loading files."""
    out = fgit._must(paths.fdir, ["--no-optional-locks", "status", "--porcelain=v1", "-z", "--ignored",
                                  "--untracked-files=all", "--", "."], clone, copy_dir)
    found = {}
    for entry in out.split("\0"):
        if len(entry) < 4 or entry[:2] != "!!":
            continue
        rel = entry[3:]
        if flaunch.config_loading(rel):
            found[rel] = flaunch._sha256_of(os.path.join(clone, rel))
    return found


def bootstrap_env(paths, job, record, state):
    """The bootstrap commands' environment, built from nothing as the
    worker's is (design worktrees_ports_bootstrap_auth L39): the keep list
    and worker.extraEnv, no token, SSH agent or tier variable
    (launch.NEVER_PASSED), PATH as the worker's, the slot's PORT,
    FLOW_FACTORY_PORT_BASE, FLOW_FACTORY_SLOT and COMPOSE_PROJECT_NAME, and
    the package caches in <state>/cache. No FLOW_STATE_DIR or job variable:
    bootstrap is not a worker."""
    base = dict(os.environ)
    env = {k: base[k] for k in flaunch.KEEP_ENV_NAMES if k in base}
    for k, v in base.items():
        if flaunch.KEEP_ENV_PATTERN.match(k):
            env[k] = v
    extra = jobs.setting("flow.factory.worker.extraEnv") or []
    for k in extra if isinstance(extra, list) else []:
        if isinstance(k, str) and flaunch.ENV_NAME.match(k) and k in base:
            env[k] = base[k]
    for k in flaunch.NEVER_PASSED:
        env.pop(k, None)
    interpreter = record.get("interpreter") if isinstance(record, dict) else None
    env["PATH"] = flaunch.worker_path(interpreter if isinstance(interpreter, str) else "", base.get("PATH", ""))
    for k in jobs.SLOT_NAMES:
        env.pop(k, None)
    real_git = ff.which_real("git")
    env.update(jobs.slot_env(job, ff.gh_default_repo(real_git) if real_git else None, paths.main))
    cache = os.path.join(state, "cache")
    jobs._real_folder(cache)
    for k in BOOTSTRAP_CACHE_VARS:
        env[k] = cache
    return env


def _run_commands(paths, n, job, record, commands, timeout, on_child=None):
    """Each command under the sandbox runner, in order, after the runner's
    self-test; the first failure raises bootstrap_failed. on_child(pid or
    None) is told of each runner process group as it starts and ends."""
    clone = job["worktree"]
    try:
        settings = flaunch.launch_settings(paths, job, record)
    except Refused as r:
        words = str(r).split(" ", 1)[1] if " " in str(r) else str(r)
        raise PrepareFailed("bootstrap_failed", words)
    runner = fsandbox.find_runner(os.environ.get("PATH", ""))
    result = fsandbox.self_test(settings, runner)
    if result != "ok":
        raise PrepareFailed("bootstrap_failed", f"sandbox_unavailable self_test={result}")
    env = bootstrap_env(paths, job, record, os.path.join(os.path.dirname(job["io_dir"]), "state"))
    for i, command in enumerate(commands, 1):
        res = fsandbox.run(command, settings, clone, env, timeout, runner, on_child)
        if res.problem == "timeout":
            raise PrepareFailed("bootstrap_failed", f"command={i} timeout={timeout}")
        if res.problem is not None:
            raise PrepareFailed("bootstrap_failed", f"command={i} sandbox_unavailable {res.problem}")
        if res.exit != 0:
            words = [f"command={i}", f"exit={res.exit}"]
            if res.refused_host:
                words.append(f"host={res.refused_host}")
            for line in res.output.splitlines():
                m = _NOT_PERMITTED.match(line)
                if m and not os.path.lexists(m.group(1)):
                    words.append(f"refused_write={m.group(1)}")
                    break
            raise PrepareFailed("bootstrap_failed", " ".join(words))


def _write_bootstrap_list(paths, n, before, after):
    """J/bootstrap-config-loading.json: the entries already listed whose file
    still has its sha256, then each ignored config-loading file that is new
    or changed since before (decisions O8; a file read_worker_file refuses is
    not listed)."""
    listed = flaunch._bootstrap_list(paths, n)
    out = {rel: sha for rel, sha in listed.items() if after.get(rel) == sha}
    for rel, sha in sorted(after.items()):
        if sha is not None and before.get(rel) != sha:
            out[rel] = sha
    _atomic_write(os.path.join(jobs.job_dir(paths, n), "bootstrap-config-loading.json"),
                  json.dumps([{"path": p, "sha256": s} for p, s in sorted(out.items())], indent=1) + "\n")


def _bootstrap(paths, n, job, record, settings, timeout, reused, copy_dir, on_child):
    clone = job["worktree"]
    for entry in settings["copy"]:
        check_copy(paths, n, clone, copy_dir, entry)
    if settings["commands"]:
        if reused:
            # The rebuilt check (design-step E-08) raises CannotCheck when it
            # cannot run; prepare records it as git_failed, whatever its
            # cause, never its first word.
            try:
                found = flaunch.prelaunch_config_loading(paths, n, job, record)
            except ff.CannotCheck as e:
                raise PrepareFailed("git_failed", str(e))
            if found:
                rel, key = found[0]
                raise PrepareFailed("tree_dirty", f"path={rel}" + (f" key={key}" if key else ""))
        before = _ignored_config_loading(paths, clone, copy_dir)
        _run_commands(paths, n, job, record, settings["commands"], timeout, on_child)
        _write_bootstrap_list(paths, n, before, _ignored_config_loading(paths, clone, copy_dir))
    for entry in settings["copy"]:
        _copy(paths, clone, entry)


# ---------------------------------------------------------------- prepare

def run_prepare(paths, job, directive, record, lock=None, on_child=None):
    """The prepare directive (module doc). lock() is the context manager that
    holds the job's lock (default jobs.job_lock), for the snapshot record and
    the clone_config_changed event. on_child(pid or None) is told of each
    bootstrap command's runner process group as it starts and ends, so the
    launcher can name it in the lease (a lease's kill then reaches it)."""
    n = int(job["issue"])
    if lock is None:
        def lock():
            return jobs.job_lock(paths, n)
    try:
        prepared = _prepare(paths, n, job, directive, record if isinstance(record, dict) else {}, lock, on_child)
        return {"outcome": "completed", "terminal_reason": None, "detail": None, "prepared": prepared}
    except PrepareFailed as e:
        kind, detail = e.kind, e.detail
    except fgit.CloneConfigChanged as e:
        kind, detail = "clone_config_changed", f"file={e.file} key={e.key}"
        try:
            with lock():
                jobs.append_event(paths, n, {"type": "clone_config_changed", "job": job.get("key"),
                                             "directive": directive.get("id"), "file": e.file, "key": e.key})
        except Refused:
            pass
    except ftiers.BootstrapUnreadable as e:
        kind, detail = "bootstrap_failed", f"settings_unreadable {e}"
    except fgit.GitFailed as e:
        kind, detail = "git_failed", str(e)
    except Refused as r:
        kind, detail = str(r).split(" ", 1)[0], str(r)
    except (OSError, JournalAtomicError) as e:
        kind, detail = "io_failed", f"{type(e).__name__}: {e}"
    except Exception as e:  # noqa: BLE001 - a prepare that crashed is a failed prepare, retried as such
        kind, detail = "internal_error", "".join(traceback.format_exception_only(e)).strip()
    return {"outcome": "error", "terminal_reason": kind, "detail": " ".join(detail.split()), "prepared": None}


def _prepare(paths, n, job, directive, record, lock, on_child=None):
    F = paths.fdir
    base = job.get("base")
    if not fgit.branch_ok(base):
        raise PrepareFailed("base_invalid", f"base={base!r}")
    pr = job.get("pr")
    pr = isinstance(pr, int) and not isinstance(pr, bool) and pr >= 1
    branch = job.get("branch") if isinstance(job.get("branch"), str) and job.get("branch") else None
    ok, why = fgit.fetch_origin(paths.main, [base] + ([branch] if pr and branch else []), F)
    if not ok:
        raise PrepareFailed("fetch_failed", why)
    folders = jobs.job_folders(paths, n)
    wt, io_dir = folders["worktree"], folders["io_dir"]
    copy_dir = os.path.join(jobs.job_dir(paths, n), "clone-config")
    ref = f"refs/remotes/origin/{base}"
    goals = _goal_files(paths, ref)
    goal_id = job.get("goal_id") if isinstance(job.get("goal_id"), str) and job.get("goal_id") else None
    reused = os.path.lexists(wt)
    if reused:
        st = os.lstat(wt)
        if not stat.S_ISDIR(st.st_mode):
            raise PrepareFailed("clone_refused",
                                f"path={wt} reason={'link' if stat.S_ISLNK(st.st_mode) else 'not_folder'}")
        if branch is None:
            # A prepare that failed after it made the clone: the branch is
            # the one the clone has checked out.
            head = fgit._must(F, ["symbolic-ref", "-q", "--short", "HEAD"], wt, copy_dir).strip()
            if not (head.startswith(f"feature/issue-{n}-") and fgit.branch_ok(head)):
                raise PrepareFailed("clone_refused", f"path={wt} reason=branch_unknown head={head or 'none'}")
            branch = head
        goal_id = goal_id or _goal_id(n, goals)
        _reuse_clone(paths, n, job, directive.get("id"), wt, copy_dir, base, branch, goal_id, pr, lock)
    else:
        if branch is None:
            branch = branch_name(_title(paths, n), n, _taken_branches(paths, n, ref, goals),
                                 _check_ref_format(F, paths.main))
        goal_id = goal_id or _goal_id(n, goals)
        _new_clone(paths, n, wt, copy_dir, base, branch)
    _write_ignore_rules(paths, wt)
    view = dict(job, branch=branch, goal_id=goal_id, worktree=wt, io_dir=io_dir)
    _atomic_write(os.path.join(io_dir, "in", "job.env"), flaunch.job_env_text(view))
    timeout = directive.get("timeout_seconds")
    timeout = timeout if isinstance(timeout, int) and not isinstance(timeout, bool) and timeout > 0 else 1800
    settings = ftiers.bootstrap_settings(paths, base)
    _bootstrap(paths, n, view, record, settings, timeout, reused, copy_dir, on_child)
    out = fgit._must(F, ["--no-optional-locks", "status", "--porcelain=v1", "-z", "--untracked-files=all", "--",
                         "."] + fgit._excludes(F, n, goal_id), wt, copy_dir)
    first = out.split("\0", 1)[0]
    if first:
        raise PrepareFailed("tree_dirty", f"path={first[3:]}")
    return {"branch": branch, "goal_id": goal_id, "worktree": wt, "io_dir": io_dir}


# ---------------------------------------------------------------- rerunOn

def rebootstrap(paths, job, record):
    """Row 32's re-bootstrap (decisions "The rerunOn re-bootstrap"): when a
    file the clone's last commit changed (HEAD^1..HEAD, the sync's merge;
    Inferred) matches a rerunOn glob (fnmatch, matched against the
    repository-relative path), run the bootstrap commands again as prepare
    does, after the pre-launch config-loading check, and rewrite
    J/bootstrap-config-loading.json. Returns "ran" or "skipped". Raises
    Refused(bootstrap_failed ...), Refused(tree_dirty ...), or
    Refused(git_failed <detail>) when the pre-launch check cannot run (its
    CannotCheck, design-step E-08)."""
    n = int(job["issue"])
    clone = job.get("worktree")
    if not isinstance(clone, str) or not os.path.isdir(clone):
        return "skipped"
    copy_dir = os.path.join(jobs.job_dir(paths, n), "clone-config")
    try:
        settings = ftiers.bootstrap_settings(paths, job.get("base"))
        globs = settings["rerunOn"]
        if not globs or not settings["commands"]:
            return "skipped"
        out = fgit._must(paths.fdir, ["diff", "--name-only", "-z", "HEAD^1", "HEAD", "--"], clone, copy_dir)
        changed = [p for p in out.split("\0") if p]
        if not any(fnmatch.fnmatchcase(p, g) for p in changed for g in globs):
            return "skipped"
        try:
            found = flaunch.prelaunch_config_loading(paths, n, job, record)
        except ff.CannotCheck as e:
            raise PrepareFailed("git_failed", str(e))
        if found:
            raise PrepareFailed("tree_dirty", f"path={found[0][0]}")
        before = _ignored_config_loading(paths, clone, copy_dir)
        _run_commands(paths, n, job, record, settings["commands"], 1800)
        _write_bootstrap_list(paths, n, before, _ignored_config_loading(paths, clone, copy_dir))
    except PrepareFailed as e:
        raise Refused(f"{e.kind} {e.detail}")
    except ftiers.BootstrapUnreadable as e:
        raise Refused(f"bootstrap_failed settings_unreadable {e}")
    return "ran"
