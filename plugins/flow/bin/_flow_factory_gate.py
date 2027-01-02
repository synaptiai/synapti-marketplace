"""The factory gate (phase 1e, design gate_and_commit_binding): the
protected and config-loading path sets, and the matcher they are read with.

PROTECTED_DEFAULT is the plugin's default protected set (design-step E-05,
design gate_and_commit_binding item 2). Its last entry names the runtime
folder by the placeholder RUNTIME_DIR, which the code that builds a job's
sets replaces with the runtime folder the factory folder lives in.
CONFIG_LOADING is phase 0's CONFIG_LOADING_PATTERNS, unchanged. Both are
matched with path_matches (bin/_flow_factory_match.py), re-exported here.

The protected check (design-step E-05 to E-08) reads only committed
content, in the main checkout: the trees at the base B and the job's head H
that fgit.main_view resolved, and the commits from their merge base M to H.
It reads nothing in the clone's working tree. A check that cannot run
raises CannotCheck (cause fetch, settings or git); it is never read as "no
change".

API:
  PROTECTED_DEFAULT                       tuple of patterns
  RUNTIME_DIR                             the placeholder in PROTECTED_DEFAULT
  CONFIG_LOADING                          tuple of patterns
  ALL_SETS                                ("protected", "config_loading", "goal")
  path_matches(pattern, rel) -> bool
  protected_default(fdir) -> [pattern, ...]   PROTECTED_DEFAULT for F's runtime folder
  protected_sets(fdir, job, paths, base_sha, head_sha, trees=None) -> dict
  protected_violations(fdir, job, paths, view, when, sets=ALL_SETS)
      -> [{"path", "change", "set", "when"}, ...]     raises CannotCheck
  prelaunch_check(fdir, job, paths, base_sha=None) -> [finding, ...]
                                                      raises CannotCheck
  gate_definition(paths, job, base_sha) -> {base_sha, commands, timeout_seconds,
      protected_paths, blob, gate_def_ref, problem}
  definition_sha256(definition) -> hex
  gate_run(paths, job, record, deadline, lock=None, on_child=None)
      -> {"outcome", "terminal_reason", "detail", "gate"}

The gate run (design-step E-09) runs in the launcher process of a gate
directive. It reads B, H, the settings and the goal file in the main
checkout; it runs the base's gate.commands in the worker sandbox, each
command bounded by the time left before the directive's run deadline (and by
gate.timeoutSeconds when that is set), with python and python3 on PATH
pinned to the recorded interpreter; it checks the clone again before it
writes the record J/round-<k>/gate-<H>.json. After the risk check (and on a
reused record whose category inputs changed) it computes the diff
categories (bin/_flow_factory_categories.py, #359 design-step F-04) into the
record and J/round-<k>/categories-<H>.json; a gate that stops at the
protected check computes none.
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

import glob
import hashlib
import json
import posixpath
import re
import shlex
import signal
import subprocess
import tempfile
import time
from collections import deque
from datetime import UTC, datetime

import _flow_factory as ff
# The categories module imports this one; its names are read at call time.
import _flow_factory_categories as fcat
import _flow_factory_git as fgit
import _flow_factory_jobs as jobs
import _flow_factory_sandbox as fsandbox
import _flow_factory_schema as schema
import _flow_factory_tiers as ftiers
# launch.py and prepare.py import this module, and it needs their names
# (launch_settings, RISK_CHECK_SECONDS, bootstrap_env): each is read from the
# module at call time, so the import order does not matter.
import _flow_factory_launch as flaunch
import _flow_factory_prepare as fprepare
from _journal_atomic import _atomic_write
from _flow_factory_match import fold, path_matches  # path_matches is also re-exported for the engine

RUNTIME_DIR = "<runtime dir>"
# The three CODEOWNERS places are the ones GitHub reads (inferred from
# GitHub's documented locations; design-step E-05).
PROTECTED_DEFAULT = (".claude/**", ".mcp.json", "**/CLAUDE.md", "**/CLAUDE.local.md", "AGENTS.md",
                     ".flow/workflows/**", ".flow/triggers/**", ".github/workflows/**", ".github/actions/**",
                     "CODEOWNERS", ".github/CODEOWNERS", "docs/CODEOWNERS", f"{RUNTIME_DIR}/goals/**")
CONFIG_LOADING = ff.CONFIG_LOADING_PATTERNS


ALL_SETS = ("protected", "config_loading", "goal")
_LINK, _GITLINK = "120000", "160000"
_REGULAR = ("100644", "100755")
_WILD = re.compile(r"[*?\[]")


def _cannot(detail, cause="git"):
    return ff.CannotCheck(detail, cause)


def protected_default(fdir):
    """PROTECTED_DEFAULT with RUNTIME_DIR replaced by the runtime folder F
    lives in (glob-escaped). Raises CannotCheck (cause git) when that folder
    cannot be resolved."""
    try:
        _, runtime = fgit._flow_dirs(fdir)
    except fgit.GitFailed as e:
        raise _cannot(f"runtime_dir {e}")
    return [p.replace(RUNTIME_DIR, glob.escape(runtime)) for p in PROTECTED_DEFAULT]


def _tree(fdir, main, commit):
    """{path bytes: (mode, oid)} of every entry of commit's tree that is not
    a tree (blobs, symlinks, gitlinks), read in the main checkout."""
    rc, out, err = fgit.git_bytes(fdir, ["ls-tree", "-r", "-z", "--full-tree", commit], main)
    if rc != 0:
        raise _cannot(f"ls_tree_failed {commit[:12]} {ff.exit_text(rc, ff.first_text(err))}")
    entries = {}
    for rec in out.split(b"\0"):
        if not rec:
            continue
        meta, _, path = rec.partition(b"\t")
        fields = meta.split(b" ")
        if len(fields) != 3 or not path:
            raise _cannot(f"ls_tree_output {commit[:12]}")
        entries[path] = (fields[0].decode("ascii"), fields[2].decode("ascii"))
    return entries


def _link_texts(fdir, main, tree):
    """{folded path: (path, target text)} of the symlinks of a _tree
    result, each target read from its blob. Raises CannotCheck (cause git)
    for a target longer than MAX_PATH_BYTES, which no checkout can create,
    before reading any blob. A tree that passed _case_collisions holds no
    two links that fold together, so no link is lost to the folded key."""
    links = sorted((raw, oid) for raw, (mode, oid) in tree.items() if mode == _LINK)
    if not links:
        return {}
    rc, out, err = fgit.git_bytes(fdir, ["cat-file", "--batch-check"], main,
                                  input="".join(oid + "\n" for _, oid in links).encode("ascii"))
    sizes = out.split(b"\n")
    if rc != 0 or len(sizes) < len(links):
        raise _cannot(f"cat_file_failed batch-check {ff.exit_text(rc, ff.first_text(err))}")
    texts = {}
    for (raw, oid), line in zip(links, sizes):
        fields = line.split(b" ")
        if len(fields) != 3 or fields[0].decode("ascii", "replace") != oid or not fields[2].isdigit():
            raise _cannot(f"cat_file_output {oid[:12]}")
        if int(fields[2]) > MAX_PATH_BYTES:
            raise _cannot(f"link_target_too_long {os.fsdecode(raw)[:120]!r} {int(fields[2])} bytes")
    for raw, oid in links:
        rel = os.fsdecode(raw)
        texts[fold(rel)] = (rel, os.fsdecode(_blob(fdir, main, oid)))
    return texts


def _case_collisions(tree, at):
    """Raises CannotCheck (cause git) when a name a _tree result holds
    folds together with another of its names and a symlink is involved: a
    symlink and another entry or a folder above one, or a folder above a
    symlink and another entry. Which of the two a checkout keeps differs by
    platform and file system: a case-insensitive checkout keeps one of
    them, Linux keeps both. Names that fold together with no symlink among
    them, such as two plain folders, pass, and so do two folders when one
    of them holds a symlink, since a walk follows a link only by its exact
    name (_walk). A tree that holds a symlink and a name longer than
    MAX_PATH_BYTES, which no checkout can create, raises CannotCheck too,
    which bounds the work. at names the tree in the detail (B or H)."""
    if not any(mode == _LINK for mode, _ in tree.values()):
        return
    names = {}
    for raw, (mode, _) in tree.items():
        if len(raw) > MAX_PATH_BYTES:
            raise _cannot(f"path_too_long at={at} {os.fsdecode(raw)[:120]!r} {len(raw)} bytes")
        rel = os.fsdecode(raw)
        link = mode == _LINK
        cut, kind = len(rel), ("link" if link else "entry")
        while cut > 0:
            name = rel[:cut]
            kinds = names.setdefault(fold(name), {}).setdefault(name, set())
            if kind in kinds and kind in ("folder", "link_folder"):
                # The folders above it hold this kind already.
                break
            kinds.add(kind)
            cut, kind = rel.rfind("/", 0, cut), ("link_folder" if link else "folder")
    for spelled in names.values():
        leaves = [name for name, kinds in spelled.items() if kinds & {"link", "entry"}]
        links = [name for name, kinds in spelled.items() if "link" in kinds]
        holders = [name for name, kinds in spelled.items() if "link_folder" in kinds]
        if (links and (len(spelled) > 1 or any(len(spelled[name]) > 1 for name in links))) or \
                (holders and leaves):
            shown = " ".join(f"{name[:120]!r}:{'+'.join(sorted(k))}" for name, k in sorted(spelled.items()))
            raise _cannot(f"link_case_collision at={at} {shown}")


def _folded_index(tree):
    """{folded path: [path, ...]} of a _tree result, paths decoded."""
    out = {}
    for raw in tree:
        rel = os.fsdecode(raw)
        out.setdefault(fold(rel), []).append(rel)
    return out


def _blob(fdir, main, oid):
    rc, out, err = fgit.git_bytes(fdir, ["cat-file", "blob", oid], main)
    if rc != 0:
        raise _cannot(f"cat_file_failed {oid[:12]} {ff.exit_text(rc, ff.first_text(err))}")
    return out


# The most links one path walk follows, or one path is re-rooted through,
# as a path walk's ELOOP bound: past it the check cannot run.
MAX_LINK_HOPS = 40
# The longest symlink target, and the longest path a walk reaches, in
# bytes: PATH_MAX on Linux (macOS's is 1024), so no checkout holds a longer
# one. Past it the check cannot run; the bound also keeps each walk short.
MAX_PATH_BYTES = 4096


class _Loop(Exception):
    """A path walk met more than MAX_LINK_HOPS links."""


def _walk(comps, links, collect=True):
    """The walk the operating system does for a path (realpath), read in one
    tree: comps are the path's components from the repository root, links is
    {folded path: (path, target text)}, the symlinks of that tree. Empty and
    . components are dropped; a .. removes the last resolved component;
    after each other component, a resolved path that is a link is replaced
    by the link's target, read against the resolved folder the link is in.
    A link is looked up by its exact path: a resolved path that names a link
    only once folded raises CannotCheck (cause git, link_case_mismatch),
    since a case-insensitive file system follows that link and Linux finds
    no such path. Returns (resolved, walked, outside): resolved is the
    components of the path reached, or None when the path leaves the
    repository (an absolute or empty target, or a .. at the root); outside
    is then where it goes: ("up", n, rest) for n folders above the root and
    the components after them as written, or ("absolute", text, rest) for
    an absolute or empty target text and the components after it. walked
    lists each resolved path the walk tested, the links it followed and the
    folders a later .. left included (left empty unless collect). Raises
    _Loop past MAX_LINK_HOPS links, and CannotCheck (cause git,
    link_walk_too_long) when the resolved path grows past MAX_PATH_BYTES."""
    resolved, walked, todo, hops = [], [], deque(comps), 0
    path, sizes = "", []
    while todo:
        c = todo.popleft()
        if c in ("", "."):
            continue
        if c == "..":
            if not resolved:
                return None, walked, _outside(("up", 1), todo)
            resolved.pop()
            path = path[:len(path) - sizes.pop()]
            continue
        resolved.append(c)
        sizes.append(len(c) + (1 if path else 0))
        path = f"{path}/{c}" if path else c
        if len(path.encode("utf-8", "surrogateescape")) > MAX_PATH_BYTES:
            raise _cannot(f"link_walk_too_long {path[:120]!r}")
        if collect:
            walked.append(path)
        entry = links.get(fold(path))
        if entry is None:
            continue
        if entry[0] != path:
            raise _cannot(f"link_case_mismatch {path[:120]!r} {entry[0][:120]!r}")
        hops += 1
        if hops > MAX_LINK_HOPS:
            raise _Loop(path)
        text = entry[1]
        if not text or text.startswith("/"):
            return None, walked, _outside(("absolute", text), todo)
        resolved.pop()
        path = path[:len(path) - sizes.pop()]
        todo.extendleft(reversed(text.split("/")))
    return resolved, walked, None


def _outside(start, todo):
    """The destination _walk returns for a path that left the repository:
    start, ("up", 1) or ("absolute", text), with each further leading ..
    counted into "up" and the other components after it kept as written
    (empty and . dropped), since the walk cannot see the links outside."""
    kind, value = start
    rest = []
    for c in todo:
        if c in ("", "."):
            continue
        if c == ".." and kind == "up" and not rest:
            value += 1
            continue
        rest.append(c)
    return (kind, value, tuple(rest))


def _link_target(link, target, links):
    """(components, walked) for a symlink at link (relative to the
    repository) with this target text, read with the links of the same tree
    as in _walk. The components name the path the target reaches, read
    against the link's folder: the part up to the target's last .. is
    walked as the operating system does (_walk), so each .. applies to the
    folder the links before it reach; the components after it are kept as
    written, for the caller to follow link after link. [] names the
    repository root. components is None when the target is absolute or
    empty, or when the walk leaves the repository. walked is _walk's list
    for the part before the last .. ([] without one). Raises CannotCheck
    (cause git) past MAX_LINK_HOPS links in that walk, and as _walk does."""
    if not target or target.startswith("/"):
        return None, []
    comps = [c for c in posixpath.dirname(link).split("/") if c] + target.split("/")
    last = max((i for i, c in enumerate(comps) if c == ".."), default=-1)
    if last < 0:
        return [c for c in comps if c and c != "."], []
    try:
        head, walked, _ = _walk(comps[:last + 1], links)
    except _Loop as e:
        raise _cannot(f"link_hops_exceeded {str(e)[:120]!r}")
    if head is None:
        return None, walked
    return head + [c for c in comps[last + 1:] if c and c != "."], walked


def _targets(links):
    """A function of a folded link path giving _link_target's result for
    that link of links ({folded path: (path, target text)}), each computed
    once and only when asked for, so a link no pattern or script reaches
    never stops the check."""
    cache = {}

    def target(key):
        if key not in cache:
            link, text = links[key]
            cache[key] = _link_target(link, text, links)
        return cache[key]
    return target


def _hop(path, hops):
    """hops + 1, or CannotCheck (cause git) past MAX_LINK_HOPS."""
    if hops + 1 > MAX_LINK_HOPS:
        raise _cannot(f"link_hops_exceeded {path[:120]!r}")
    return hops + 1


def _pattern_split(pattern):
    """(literal, rest): the pattern's components before its first one
    holding *, ? or [, at most all but the last, and the components after
    them. The proper prefixes of literal are the pattern's parent folders
    (design-step E-05)."""
    comps = pattern.split("/")
    k = 0
    while k < len(comps) - 1 and not _WILD.search(comps[k]):
        k += 1
    return comps[:k], comps[k:]


def _reroot_patterns(patterns, links, target_of):
    """patterns followed by each pattern re-rooted through the links B holds
    (design-step E-05), to a fixed point: a pattern whose literal leading
    part has a link at one of its folders gets that link's target in place
    of the folder, and a pattern a link's own path matches gets the target
    (and, for a pattern ending /**, everything below the target). Each new
    pattern is re-rooted again, so a chain of links, or a link under a
    folder that is a link, is followed to its end, and each step's pattern
    stays in the set, so its folders count as parent folders. links is
    {folded path: (path, target text)} and target_of is _targets(links), so
    a .. in a target is read against the folder the links before it reach.
    Raises CannotCheck past MAX_LINK_HOPS links on one chain. Returns
    (patterns, literal parts, walked): the literal part of each pattern for
    its parent folders, and the paths the walks of the targets used tested
    (_link_target), which count as parent folders too."""
    out = list(patterns)
    literal = {p: _pattern_split(p)[0] for p in patterns}
    walked = set()
    work = [(p, literal[p], _pattern_split(p)[1], 0) for p in patterns]
    while work:
        pattern, lit, rest, hops = work.pop(0)
        news = []
        for key, (link, _) in links.items():
            at = next((i for i in range(len(lit)) if fold("/".join(lit[:i + 1])) == key), None)
            if at is None and not path_matches(pattern, link):
                continue
            target, seen = target_of(key)
            walked.update(seen)
            if target is None:
                continue
            if at is not None:
                news.append((target + lit[at + 1:], rest))
            elif target and pattern.endswith("/**"):
                news.append((target, ["**"]))
                news.append((target[:-1], [glob.escape(target[-1])]))
            elif not target and pattern.endswith("/**"):
                news.append(([], ["**"]))
            elif target:
                news.append((target[:-1], [glob.escape(target[-1])]))
        for new_lit, new_rest in news:
            new = "/".join([glob.escape(c) for c in new_lit] + new_rest)
            if new in literal:
                continue
            n = _hop(new, hops)
            literal[new] = new_lit
            out.append(new)
            work.append((new, new_lit, new_rest, n))
    return out, literal, walked


def _reroot_path(comps, links, target_of):
    """comps, a literal path, and the path re-rooted through each link B
    holds at it or at a folder above it, to a fixed point, every step kept,
    then each path the walks of the targets used tested (_link_target):
    [components, ...]. links and target_of as in _reroot_patterns; raises
    CannotCheck past MAX_LINK_HOPS links on one chain."""
    seen = {fold("/".join(comps))}
    out = [comps]
    walked = []
    work = [(comps, 0)]
    while work:
        path, hops = work.pop(0)
        for i in range(len(path)):
            key = fold("/".join(path[:i + 1]))
            if key not in links:
                continue
            target, tested = target_of(key)
            walked.extend(tested)
            if target is None:
                continue
            new = target + path[i + 1:]
            if not new or fold("/".join(new)) in seen:
                continue
            n = _hop("/".join(new), hops)
            seen.add(fold("/".join(new)))
            out.append(new)
            work.append((new, n))
    return out + [w.split("/") for w in dict.fromkeys(walked)]


def _reach(link, target, links):
    """Where a symlink at link with this target, read with the links of the
    same tree ({folded path: (path, target text)}), leads when the operating
    system walks it (_walk): ("outside", destination) for an absolute or
    empty target, a link on the way with one, or a .. at the root of the
    folder the walk has reached, with _walk's destination; "loop" past
    MAX_LINK_HOPS links; "inside" otherwise. Raises CannotCheck as _walk
    does."""
    if not target or target.startswith("/"):
        return ("outside", ("absolute", target, ()))
    try:
        resolved, _, outside = _walk([c for c in posixpath.dirname(link).split("/") if c] + target.split("/"),
                                     links, collect=False)
    except _Loop:
        return "loop"
    return ("outside", outside) if resolved is None else "inside"


def _leaves_repo(link, target, links):
    """Whether a symlink at link reaches a path outside the repository
    (_reach): outside, or past MAX_LINK_HOPS links, which the check cannot
    follow to its end."""
    return _reach(link, target, links) != "inside"


def _words(command):
    """The words of one command (design-step E-05): shlex in punctuation
    mode, split at whitespace and at ; & | < > ( ), plus the value part of
    each word that starts with -- and holds =. No other word is split."""
    try:
        lex = shlex.shlex(command, posix=True, punctuation_chars=True)
        lex.whitespace_split = True
        # shlex ends a word at a # and drops the rest of the line as a
        # comment, while bash reads a # inside a word as a plain character
        # (echo a#b; bash scripts/ci.sh runs scripts/ci.sh). With no comment
        # characters every word after it is still looked up, which can only
        # protect more, never less.
        lex.commenters = ""
        words = list(lex)
    except ValueError as e:
        raise _cannot(f"command_unsplittable {command[:80]!r}: {e}", "settings")
    out = []
    for w in words:
        out.append(w)
        if w.startswith("--") and "=" in w:
            out.append(w.split("=", 1)[1])
    return out


def _word_parts(word):
    """The components of a word as a repository path: a leading ./ removed,
    then empty and . components dropped. None for an absolute word, a word
    with a .. component (never resolved), or an empty one."""
    if word.startswith("/"):
        return None
    if word.startswith("./"):
        word = word[2:]
    comps = [c for c in word.split("/") if c and c != "."]
    if not comps or ".." in comps:
        return None
    return comps


def _allow_patterns(fdir):
    """The allowlist (design-step E-05): the lock-file lines of
    fgit.ignore_lines, a folder line as <folder>/**, with ignore_lines'
    backslash escapes turned into the [x] form glob.translate reads."""
    try:
        lines = fgit.ignore_lines(fdir)
    except fgit.GitFailed as e:
        raise _cannot(f"ignore_lines {e}")
    out = []
    for line in lines:
        line = re.sub(r"\\(.)", lambda m: "[" + m.group(1) + "]", line)
        out.append(line + "**" if line.endswith("/") else line)
    return out


def protected_sets(fdir, job, paths, base_sha, head_sha, trees=None):
    """The path sets of one check (design-step E-03, E-05), all read at the
    commits base_sha (B) and head_sha (H) in the main checkout:
      {"patterns": {"protected": [...], "config_loading": [...]},
       "exact": {folded path: "protected"},       script paths, the folders
                                                  above them, and their paths
                                                  through links B holds
       "parents": {folded path: {set, ...}},      parent folders of patterns
       "anywhere": {set, ...},                    the sets holding a pattern
                                                  whose first component has a
                                                  wildcard (**/CLAUDE.md), so
                                                  any folder can be above it
       "allow": [...], "goal_area": pattern, "goal_file": path or None}
    The protected patterns are PROTECTED_DEFAULT and the base and user
    protectedPaths (gate_settings at B); the scripts come from gate.commands
    and bootstrap.commands (bootstrap_settings at B). Each pattern and each
    script path is also re-rooted under the target at B of a symlink B holds
    at a parent folder of it or at a path it matches, again and again until
    no link is left on the way (CannotCheck past MAX_LINK_HOPS); a .. in a
    target is read against the folder the links before it reach, and each
    path that walk tests counts as a parent folder of the pattern, or as a
    folder above the script path. Raises CannotCheck with cause settings
    when the settings at B cannot be read: an unreadable file never gives a
    smaller set, and with cause git when a symlink at B or at H has a name
    that folds together with another name the same tree holds
    (_case_collisions). trees is (tree at B, tree at H) when the caller
    read them."""
    tb, th = trees if trees is not None else (_tree(fdir, paths.main, base_sha), _tree(fdir, paths.main, head_sha))
    _case_collisions(tb, "B")
    if th is not tb:
        _case_collisions(th, "H")
    gs = ftiers.gate_settings(paths, base_sha)
    problem = gs.get("problem")
    if isinstance(problem, str) and problem.startswith("unreadable"):
        raise _cannot(f"gate_settings {problem}", "settings")
    try:
        boot = ftiers.bootstrap_settings(paths, job.get("base"), at=base_sha)
    except ftiers.BootstrapUnreadable as e:
        raise _cannot(f"bootstrap_settings unreadable {e}", "settings")
    patterns = {"protected": protected_default(fdir) + list(gs["protected_paths"]),
                "config_loading": list(CONFIG_LOADING)}

    # Symlinks B holds, with their target texts at B.
    links = _link_texts(fdir, paths.main, tb)
    target_of = _targets(links)

    # Each pattern re-rooted through the links B holds, to a fixed point.
    parents = {}
    for name in ("protected", "config_loading"):
        patterns[name], literal, walked = _reroot_patterns(patterns[name], links, target_of)
        folders = [literal[p] for p in patterns[name]] + [w.split("/") for w in walked]
        for lit in folders:
            for i in range(len(lit)):
                parents.setdefault(fold("/".join(lit[:i + 1])), set()).add(name)

    # The scripts the commands name (E-05): a word, or a folder above it,
    # that names an entry other than a tree at B or at H, and each path it
    # reaches through links B holds, with the folders above that path.
    fb, fh = _folded_index(tb), _folded_index(th)
    exact = {}
    for command in list(gs["commands"]) + list(boot["commands"]):
        for word in _words(command):
            comps = _word_parts(word)
            if comps is None:
                continue
            prefixes = ["/".join(comps[:i + 1]) for i in range(len(comps))]
            if not any(fold(p) in fb or fold(p) in fh for p in prefixes):
                continue
            for path in _reroot_path(comps, links, target_of):
                for i in range(len(path)):
                    exact[fold("/".join(path[:i + 1]))] = "protected"

    try:
        _, runtime = fgit._flow_dirs(fdir)
        goal_file = fgit.goal_path(fdir, job.get("goal_id"))
    except fgit.GitFailed as e:
        raise _cannot(f"runtime_dir {e}")
    anywhere = {name for name in ("protected", "config_loading")
                if any(len(p.split("/")) > 1 and _WILD.search(p.split("/")[0]) for p in patterns[name])}
    return {"patterns": patterns, "exact": exact, "parents": parents, "anywhere": anywhere,
            "allow": _allow_patterns(fdir),
            "goal_area": f"{glob.escape(runtime)}/goals/**", "goal_file": goal_file}


def _committed(fdir, repo, base_sha, head_sha):
    """(M, changes): the merge base of H and B, and the entries diff-tree
    lists from M to H, each (old mode, new mode, status, path bytes). Both
    run in repo, the main checkout (design-step E-02, E-06 steps 2-3)."""
    rc, out, err = fgit.git(fdir, ["merge-base", head_sha, base_sha], repo)
    m = (out or "").strip()
    if rc != 0 or not fgit._hex_sha(m):
        raise _cannot(f"merge_base_failed {head_sha[:12]} {base_sha[:12]} {ff.exit_text(rc, ff.first_text(err))}")
    rc, out, err = fgit.git_bytes(fdir, ["diff-tree", "-r", "-z", "--raw", "--no-renames", "--no-abbrev",
                                         m, head_sha], repo)
    if rc != 0:
        raise _cannot(f"diff_tree_failed {ff.exit_text(rc, ff.first_text(err))}")
    parts = out.split(b"\0")
    changes = []
    i = 0
    while i < len(parts) - 1:
        meta = parts[i]
        if not meta:
            i += 1
            continue
        fields = meta.lstrip(b":").split(b" ")
        if len(fields) != 5:
            raise _cannot("diff_tree_output")
        changes.append((fields[0].decode("ascii"), fields[1].decode("ascii"), fields[4].decode("ascii")[:1],
                        parts[i + 1]))
        i += 2
    return m, changes


def protected_violations(fdir, job, paths, view, when, sets=ALL_SETS):
    """The protected check (design-step E-06), over committed content only:
    the trees at B and H and the commits M..H, all read in the main
    checkout, nothing in the clone. view is main_view's result. Returns a
    list of {"path", "change", "set", "when"}, one per path and set, in
    path then set order. change is diff-tree's status letter (A, M, D or
    T); for a clone_config finding, path is the config file and change the
    key. sets names which of protected, config_loading and goal the
    committed half reports. A symlink added or changed whose target at H
    leaves the repository when the operating system walks it through H's
    links (_leaves_repo) is a finding in each set of protected_sets'
    "anywhere". So is a symlink H holds whose entry is unchanged, when the
    commits change a symlink or submodule entry (a folder that becomes a
    link, or a link that becomes a folder, included) and the link leaves
    the repository at H (or loops there) and did not reach the same place
    at B: it was inside at B, looped at B and leaves at H, or left for
    another place outside (_reach); one that left at B and loops at H
    stays quiet. Its change is M. A submodule counts only at or above
    protected and config-loading paths. A symlink whose name folds together
    with another name at B or at H (_case_collisions), a walk that names
    a link only once folded, a target longer than MAX_PATH_BYTES, or a walk
    that reaches a longer path stop the check (protected_sets, _walk). Raises
    CannotCheck when the check cannot run: never read as "no change"."""
    # The three moments the check runs at (design-step E-06). The tuple is a
    # comparison operand, the one form E-14's no-other-push pin allows here.
    if when not in ("launch", "gate", "push"):
        raise ValueError(f"protected_violations when {when!r}")
    sets = tuple(sets)
    if not sets or any(s not in ALL_SETS for s in sets):
        raise ValueError(f"protected_violations sets {sets!r}")
    if "clone_config" in view:
        file, key = view["clone_config"]
        return [{"path": file, "change": key, "set": "clone_config", "when": when}]
    b, h = view.get("base_sha"), view.get("head_sha")
    if not (fgit._hex_sha(b) and fgit._hex_sha(h)):
        raise _cannot(f"view_invalid {b!r} {h!r}")
    main = paths.main
    _, changes = _committed(fdir, main, b, h)
    tb, th = _tree(fdir, main, b), _tree(fdir, main, h)
    ps = protected_sets(fdir, job, paths, b, h, trees=(tb, th))
    freeze = job.get("goal_freeze") if isinstance(job.get("goal_freeze"), dict) else None
    goal_file = ps["goal_file"]
    found = {}
    cache = []

    def links_h():
        if not cache:
            cache.append(_link_texts(fdir, main, th))
        return cache[0]

    link_changed = False
    checked = set()
    for old_mode, new_mode, status, raw in changes:
        rel = os.fsdecode(raw)
        if tb.get(raw) == th.get(raw):
            # The content at H equals B's, or both lack the path (E-06 step 3).
            continue
        if old_mode in (_LINK, _GITLINK) or new_mode in (_LINK, _GITLINK):
            link_changed = True
        if any(path_matches(a, rel) for a in ps["allow"]):
            continue
        hits = set()
        if path_matches(ps["goal_area"], rel):
            # The goal rules decide under goals/ (E-07): the job's goal
            # file before the freeze may be new; after it, the freeze
            # check below decides; any other file there is a violation.
            if rel != goal_file:
                hits.add("goal")
            elif freeze is None and raw in tb:
                hits.add("goal")
        elif any(path_matches(p, rel) for p in ps["patterns"]["protected"]):
            hits.add("protected")
        if any(path_matches(p, rel) for p in ps["patterns"]["config_loading"]):
            hits.add("config_loading")
        folded = fold(rel)
        if folded in ps["exact"]:
            hits.add(ps["exact"][folded])
        if (old_mode in (_LINK, _GITLINK) or new_mode in (_LINK, _GITLINK)) and folded in ps["parents"]:
            hits |= ps["parents"][folded]
        if new_mode == _LINK:
            checked.add(raw)
        if new_mode == _LINK and _leaves_repo(rel, links_h()[fold(rel)][1], links_h()):
            # A symlink reaching outside the repository. Claude Code loads
            # each set's patterns that can match below any folder (such as
            # **/CLAUDE.md) through it. A submodule elsewhere is not a
            # finding: job clones never check submodules out (residual risk).
            hits |= ps["anywhere"]
        for s in hits:
            if s in sets:
                found[(raw, s)] = status
    if link_changed:
        # A changed link or submodule entry changes the path walk of every
        # other link, so each symlink H holds is walked again: one the
        # commits leave alone is a finding when it leaves the repository (or
        # loops) at H and did not already reach the same place at B: the
        # base's own outside links stay quiet while they reach the same
        # place outside, or loop at H (the operating system then stops with
        # ELOOP and loads nothing), and the base's loops stay quiet while
        # they still loop; a link that looped at B and leaves the repository
        # at H, or that the branch moves to another place outside, is a
        # finding.
        links_b = []
        for rel, text in sorted(links_h().values()):
            raw = os.fsencode(rel)
            if raw in checked or any(path_matches(a, rel) for a in ps["allow"]):
                continue
            at_h = _reach(rel, text, links_h())
            if at_h == "inside":
                continue
            if not links_b:
                links_b.append(_link_texts(fdir, main, tb))
            entry = links_b[0].get(fold(rel))
            if entry is not None and entry[0] == rel:
                at_b = _reach(rel, entry[1], links_b[0])
                if at_b == at_h or (isinstance(at_b, tuple) and at_h == "loop"):
                    continue
            for s in ps["anywhere"]:
                if s in sets:
                    found.setdefault((raw, s), "M")
    if freeze is not None and "goal" in sets and goal_file:
        raw = os.fsencode(goal_file)
        entry = th.get(raw)
        if entry is None:
            found[(raw, "goal")] = "D"
        elif entry[0] not in _REGULAR or \
                hashlib.sha256(_blob(fdir, main, entry[1])).hexdigest() != freeze.get("sha256"):
            found[(raw, "goal")] = found.get((raw, "goal"), "M")
    order = {s: i for i, s in enumerate(ALL_SETS)}
    return [{"path": os.fsdecode(raw), "change": change, "set": s, "when": when}
            for (raw, s), change in sorted(found.items(), key=lambda kv: (kv[0][0], order[kv[0][1]]))]


def prelaunch_check(fdir, job, paths, base_sha=None):
    """The check before a launch (design-step E-08): an empty list, with no
    git run, when the job has no clone folder or no prepare copy of the
    clone config (J/clone-config); otherwise main_view, then
    protected_violations with when=launch and all three sets. Raises
    CannotCheck when the check cannot run."""
    clone = job.get("worktree")
    if not isinstance(clone, str) or not clone or not os.path.isdir(clone):
        return []
    copy_dir = fgit._job_copy_dir(fdir, job)
    if copy_dir is None or not os.path.isdir(copy_dir):
        return []
    view = fgit.main_view(fdir, job, paths, base_sha=base_sha)
    return protected_violations(fdir, job, paths, view, "launch")


# ---------------------------------------------------------------- the gate run

# The tail of each command's output the record points to.
OUTPUT_TAIL = 64 * 1024


class _Failed(Exception):
    """The gate could not run: the stage fails with this detail."""


def gate_definition(paths, job, base_sha):
    """The gate's base and settings (design-step E-09): gate_settings at the
    commit base_sha in the main checkout and the user file, with no fetch, so
    a caller can read it while the clone's refs/remotes/origin/<base> has
    moved. gate_def_ref is refs/remotes/origin/<base>@<B> and the blob id of
    the settings file at B (or none), joined by a space."""
    gs = ftiers.gate_settings(paths, base_sha)
    return {"base_sha": base_sha, "commands": list(gs["commands"]), "timeout_seconds": gs["timeout_seconds"],
            "protected_paths": list(gs["protected_paths"]), "blob": gs["blob"],
            "gate_def_ref": f"refs/remotes/origin/{job.get('base')}@{base_sha} {gs['blob']}",
            "problem": gs["problem"]}


def definition_sha256(definition):
    """sha256 of the canonical JSON of {commands, timeout_seconds,
    protected_paths} (design-step E-09 step 2): the project file at B and the
    user file both count."""
    d = {k: definition[k] for k in ("commands", "timeout_seconds", "protected_paths")}
    return hashlib.sha256(json.dumps(d, sort_keys=True, separators=(",", ":")).encode("utf-8")).hexdigest()


def _now():
    return datetime.now(UTC).strftime("%Y-%m-%dT%H:%M:%SZ")


def _round(job):
    r = job.get("round")
    return r if isinstance(r, int) and not isinstance(r, bool) and r >= 0 else 0


def _reusable(paths, job, jdir, head, base, dsha, interpreter):
    """(path, record) of the pass record job.gate names when its head, base,
    definition_sha256 and interpreter are this run's (E-09 step 2); None
    otherwise, or when job.gate is null or names a file outside the job
    folder."""
    pointer = job.get("gate")
    if not isinstance(pointer, dict) or not isinstance(pointer.get("record"), str):
        return None
    path = pointer["record"]
    real = os.path.realpath(path)
    if not os.path.isabs(path) or not real.startswith(os.path.realpath(jdir) + os.sep):
        return None
    try:
        with open(real, encoding="utf-8") as f:
            old = json.load(f)
    except (OSError, ValueError):
        return None
    if not isinstance(old, dict):
        return None
    if (old.get("head_sha"), old.get("base_sha"), old.get("definition_sha256"), old.get("interpreter"),
            old.get("result")) != (head, base, dsha, interpreter, "pass"):
        return None
    return path, old


def _goal_at(fdir, paths, job, head):
    """(advisory checks, goal status, goal_hash_ok) from the job's goal file
    at H, read in the main checkout (E-07, E-09 step 8). The checks are the
    verification commands of its acceptance criteria, listed and never run.
    goal_hash_ok is None while goal_freeze is null, else whether the file's
    sha256 at H is the frozen one (False when H has no such file)."""
    try:
        rel = fgit.goal_path(fdir, job.get("goal_id"))
    except fgit.GitFailed:
        rel = None
    data = None
    if rel:
        rc, out, _ = fgit.git_bytes(fdir, ["cat-file", "blob", f"{head}:{rel}"], paths.main)
        data = out if rc == 0 else None
    freeze = job.get("goal_freeze") if isinstance(job.get("goal_freeze"), dict) else None
    hash_ok = None
    if freeze is not None:
        hash_ok = data is not None and hashlib.sha256(data).hexdigest() == freeze.get("sha256")
    checks, status = [], None
    if data is not None:
        import yaml
        try:
            doc = yaml.safe_load(data.decode("utf-8"))
        except (yaml.YAMLError, UnicodeDecodeError):
            doc = None
        if isinstance(doc, dict):
            life = doc.get("lifecycle")
            if isinstance(life, dict) and isinstance(life.get("status"), str):
                status = life["status"]
            obj = doc.get("objective")
            items = obj.get("acceptance_criteria") if isinstance(obj, dict) else None
            for item in items if isinstance(items, list) else []:
                command = item.get("verification_command") if isinstance(item, dict) else None
                if isinstance(command, str) and command:
                    checks.append({"command": command, "run": False})
    return checks, status, hash_ok


def _gate_bin(paths, jdir, interpreter):
    """J/gate-bin with python3 and python links to the recorded interpreter,
    made again on every run (E-09 step 7)."""
    gbin = os.path.join(jdir, "gate-bin")
    jobs._ensure(paths, gbin)
    for name in ("python3", "python"):
        link = os.path.join(gbin, name)
        if os.path.lexists(link):
            os.unlink(link)
        os.symlink(interpreter, link)
    return gbin


def _risk(paths, job, rdir, head, base, files, on_child):
    """flow-risk-check.sh --files-from J/round-<k>/gate-files-<H>.txt
    --settings-ref <B>, cwd the main checkout, in a process group of its own
    that on_child names in the lease, stopped at RISK_CHECK_SECONDS (E-09
    step 6). Returns {level, high, reason, files}; raises _Failed
    risk_check_failed for a time-out, a non-zero exit or no RISK= line."""
    listed = os.path.join(rdir, f"gate-files-{head}.txt")
    _atomic_write(listed, "".join(f + "\n" for f in files))
    env = {k: v for k, v in os.environ.items() if k not in ("FLOW_TIER_DIR", "FLOW_TIER_CALL")}
    limit = flaunch.RISK_CHECK_SECONDS
    with tempfile.TemporaryFile() as out:
        proc = subprocess.Popen([os.path.join(ff.BIN_DIR, "flow-risk-check.sh"), "--files-from", listed,
                                 "--settings-ref", base], cwd=paths.main, env=env, stdin=subprocess.DEVNULL,
                                stdout=out, stderr=subprocess.DEVNULL, start_new_session=True)
        timed_out = False
        try:
            if on_child is not None:
                on_child(proc.pid)
            try:
                rc = proc.wait(timeout=limit)
            except subprocess.TimeoutExpired:
                timed_out = True
                try:
                    os.killpg(proc.pid, signal.SIGKILL)
                except OSError:
                    pass
                proc.wait()
        finally:
            if on_child is not None:
                on_child(None)
        if timed_out:
            raise _Failed(f"risk_check_failed timeout={limit}")
        if rc != 0:
            raise _Failed(f"risk_check_failed exit={rc}")
        out.seek(0)
        text = out.read().decode("utf-8", "replace")
    level, reasons = None, []
    for line in text.splitlines():
        if line.startswith("RISK="):
            level = line[5:].strip()
        elif line.startswith(("REASON=", "RISK_FILE=")):
            reasons.append(line.split("=", 1)[1])
    if level not in ("high", "normal", "unknown"):
        raise _Failed("risk_check_failed no_risk_line")
    # RISK=unknown counts as high, as at the spec stage (E-09 step 6).
    return {"level": level, "high": level != "normal", "reason": "; ".join(reasons) or None, "files": files}


def _categories(paths, job, view, merge_base, diff_risk, base, deadline, clock, gbin):
    """(categories, categories_sha256) of the gate's category step (#359
    design-step F-04): fcat.categories over M..H with the settings at B,
    each helper bounded by the run deadline too, with J/gate-bin first on
    its PATH, so its python3 is the recorded interpreter (E-09 step 7)."""
    settings = ftiers.gate_settings(paths, base)
    return (fcat.categories(paths, job, view, merge_base, diff_risk, settings, deadline=deadline, clock=clock,
                            bin_dir=gbin),
            fcat.categories_sha256(paths, settings, base))


def _not_run(commands):
    return [{"command": c, "run": False, "exit": None, "seconds": None, "timed_out": False, "output": None}
            for c in commands]


def _sandbox(paths, job, record, env):
    """Step 5: the worker sandbox settings, the runner, and the runner's
    self-test in the commands' own environment; (settings, runner), or
    _Failed sandbox_unavailable."""
    try:
        settings = flaunch.launch_settings(paths, job, record)
    except ff.Refused as r:
        raise _Failed(f"sandbox_unavailable {r}")
    runner = fsandbox.find_runner(os.environ.get("PATH", ""))
    test = fsandbox.self_test(settings, runner, env=env)
    if test != "ok":
        raise _Failed(f"sandbox_unavailable self_test={test}")
    return settings, runner


def _commands(job, rdir, head, definition, deadline, settings, runner, env, on_child, clock):
    """Step 7: each command under fsandbox.run in the clone, stopping at the
    first failure. The time each command may take is the time left before
    the run deadline, or gate.timeoutSeconds when that is set and smaller.
    Returns (command entries, failed). Raises _Failed gate_timeout
    command=<i> when the deadline passed before command i or stopped it."""
    per = definition["timeout_seconds"]
    commands = definition["commands"]
    entries = []
    for i, command in enumerate(commands, 1):
        remaining = deadline - clock()
        if remaining <= 0:
            raise _Failed(f"gate_timeout command={i}")
        by_command = per is not None and per <= remaining
        limit = per if by_command else remaining
        start = clock()
        res = fsandbox.run(command, settings, job["worktree"], env, limit, runner, on_child)
        seconds = round(max(clock() - start, 0.0), 3)
        if res.problem == "timeout" and not by_command:
            raise _Failed(f"gate_timeout command={i}")
        if res.problem not in (None, "timeout"):
            raise _Failed(f"sandbox_unavailable command={i} {res.problem}")
        output = os.path.join(rdir, f"gate-{head}-{i}.out")
        tail = res.output.encode("utf-8", "replace")[-OUTPUT_TAIL:]
        _atomic_write(output, tail.decode("utf-8", "replace"))
        timed_out = res.problem == "timeout"
        entries.append({"command": command, "run": True, "exit": None if timed_out else res.exit,
                        "seconds": seconds, "timed_out": timed_out, "output": output})
        if timed_out or res.exit != 0:
            return entries + _not_run(commands[i:]), True
    return entries, False


def _error(detail):
    return {"outcome": "error", "terminal_reason": detail.split(" ", 1)[0], "detail": detail, "gate": None}


def _cannot_detail(e):
    text = str(e)
    if text.startswith("cannot_check "):
        text = text[len("cannot_check "):]
    return f"{'fetch_failed' if e.cause == 'fetch' else 'git_failed'} {text}"


def gate_run(paths, job, record, deadline, lock=None, on_child=None, clock=time.monotonic):
    """The gate (design-step E-09 steps 1-10), for the launcher of a gate
    directive. deadline is on clock's scale: the directive's started time
    plus its timeout_seconds. lock (a context-manager callable) is held only
    around the copy of the clone's HEAD and the read of H, and around the
    record write; never across a fetch, the risk check or a command.
    on_child(pid or None) is told of the risk check's and each command's
    process group. Returns {"outcome", "terminal_reason", "detail", "gate"}:
    completed with the record in gate (pass, fail, protected,
    gate_commands_missing, detail the reason when the settings could not be
    read), or error with the detail of why the gate could not run."""
    fdir = paths.fdir
    try:
        return _gate(paths, fdir, job, record, deadline, lock, on_child, clock)
    except _Failed as e:
        return _error(str(e))
    except ff.CannotCheck as e:
        return _error(_cannot_detail(e))
    except ff.Refused as r:
        # A job folder the gate cannot make or use (jobs._ensure,
        # _real_folder): the gate could not run.
        return _error(str(r))


def _gate(paths, fdir, job, record, deadline, lock, on_child, clock):
    import contextlib
    hold = lock if lock is not None else contextlib.nullcontext
    jdir = jobs.job_dir(paths, job["issue"])
    k = _round(job)
    rdir = os.path.join(jdir, f"round-{k}")
    interpreter = record.get("interpreter") if isinstance(record, dict) else None
    if not isinstance(interpreter, str) or not os.path.isabs(interpreter):
        raise _Failed("interpreter_missing")

    # 1. The view: B and H read in the main checkout.
    view = fgit.main_view(fdir, job, paths, lock=lock)
    if "clone_config" in view:
        file, key = view["clone_config"]
        raise _Failed(f"clone_config_changed file={file} key={key}")
    base, head = view["base_sha"], view["head_sha"]
    merge_base, changes = _committed(fdir, paths.main, base, head)
    files = [os.fsdecode(raw) for _, _, _, raw in changes]
    definition = gate_definition(paths, job, base)
    dsha = definition_sha256(definition)
    advisory, goal_status, goal_hash_ok = _goal_at(fdir, paths, job, head)
    rec = {"head_sha": head, "base_sha": base, "merge_base": merge_base,
           "gate_def_ref": definition["gate_def_ref"], "interpreter": interpreter, "commands": [],
           "advisory_checks": advisory, "protected_violations": [], "goal_status": goal_status,
           "goal_hash_ok": goal_hash_ok, "diff_risk": None, "timeout_seconds": definition["timeout_seconds"],
           "round": k, "ran_at": None, "reused_from": None, "definition_sha256": dsha, "result": None}
    reason = None
    categories = None

    # 2. Reuse of the pass record job.gate names.
    old = _reusable(paths, job, jdir, head, base, dsha, interpreter)

    # 3. The settings and the protected check.
    problem = definition["problem"]
    findings = None
    if isinstance(problem, str) and problem.startswith("unreadable"):
        reason = problem
        rec["result"] = "gate_commands_missing"
    else:
        try:
            findings = protected_violations(fdir, job, paths, view, "gate")
        except ff.CannotCheck as e:
            if e.cause != "settings":
                raise
            reason = _cannot_detail(e).split(" ", 1)[1]
            rec["result"] = "gate_commands_missing"
    if findings:
        rec["protected_violations"] = findings
        rec["commands"] = _not_run(definition["commands"])
        rec["result"] = "protected"
    elif rec["result"] is None and old is not None:
        path, prior = old
        rec["commands"] = prior.get("commands") or []
        rec["diff_risk"] = prior.get("diff_risk")
        rec["reused_from"] = path
        rec["result"] = "pass"
        # The category step (#359 F-04): the prior record's categories are
        # kept only while their inputs are unchanged; the reuse rule above
        # does not cover them.
        csha = fcat.categories_sha256(paths, ftiers.gate_settings(paths, base), base)
        if prior.get("categories_sha256") == csha and isinstance(prior.get("categories"), list):
            categories = (prior["categories"], csha)
        else:
            categories = _categories(paths, job, view, merge_base, rec["diff_risk"], base, deadline, clock,
                                     _gate_bin(paths, jdir, interpreter))
    elif rec["result"] is None and not definition["commands"]:
        # 4. No command list.
        rec["result"] = "gate_commands_missing"
    elif rec["result"] is None:
        jobs._ensure(paths, rdir)
        gbin = _gate_bin(paths, jdir, interpreter)
        state = os.path.join(os.path.dirname(job["io_dir"]), "state")
        jobs._real_folder(state)
        env = fprepare.bootstrap_env(paths, job, record, state)
        env["PATH"] = gbin + os.pathsep + env.get("PATH", "")
        # 5. The sandbox self-test, 6. the diff risk, 7. the commands.
        settings, runner = _sandbox(paths, job, record, env)
        rec["diff_risk"] = _risk(paths, job, rdir, head, base, files, on_child)
        # The category step (#359 F-04), after the risk check.
        categories = _categories(paths, job, view, merge_base, rec["diff_risk"], base, deadline, clock, gbin)
        rec["commands"], failed = _commands(job, rdir, head, definition, deadline, settings, runner, env,
                                            on_child, clock)
        rec["result"] = "fail" if failed else "pass"

    # 9. The re-check, when commands ran or a record was reused.
    if rec["reused_from"] is not None or any(c["run"] for c in rec["commands"]):
        again = fgit.main_view(fdir, job, paths, base_sha=base, lock=lock)
        if "clone_config" in again:
            file, key = again["clone_config"]
            rec["protected_violations"] = [{"path": file, "change": key, "set": "clone_config", "when": "gate"}]
            rec["result"] = "protected"
        elif again["head_sha"] != head:
            rec["protected_violations"] = [{"path": "HEAD", "change": f"{head[:12]}->{again['head_sha'][:12]}",
                                            "set": "head_moved", "when": "gate"}]
            rec["result"] = "protected"

    # 10. The record.
    rec["ran_at"] = _now()
    if categories is not None:
        rec["categories"], rec["categories_sha256"] = categories
    errors = schema.validate(rec, jobs.DIRECTIVE_SCHEMA, "gate_record")
    if errors:
        raise _Failed(f"record_invalid {errors[0]}")
    with hold():
        jobs._ensure(paths, rdir)
        if categories is not None:
            _atomic_write(os.path.join(rdir, f"categories-{head}.json"),
                          json.dumps(categories[0], sort_keys=True, indent=2) + "\n")
        _atomic_write(os.path.join(rdir, f"gate-{head}.json"), json.dumps(rec, sort_keys=True, indent=2) + "\n")
    return {"outcome": "completed", "terminal_reason": None, "detail": reason, "gate": rec}
