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
import posixpath
import re
import shlex

import _flow_factory as ff
import _flow_factory_git as fgit
import _flow_factory_tiers as ftiers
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


def _link_target(link, target):
    """The path a symlink at link (relative to the repository) points to,
    read relative to the link's folder with empty and . components dropped,
    or None when the target is absolute or holds a .. component (it cannot
    be re-rooted inside the clone)."""
    if not target or target.startswith("/"):
        return None
    comps = [c for c in posixpath.dirname(link).split("/") + target.split("/") if c not in ("", ".")]
    if not comps or ".." in comps:
        return None
    return "/".join(comps)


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
    comps = [c for c in word.split("/") if c not in ("", ".")]
    if not comps or ".." in comps:
        return None
    return comps


def _parent_folders(pattern):
    """The parent folders of a pattern (design-step E-05): each proper
    prefix, ending just before a /, of the pattern's part before its first
    component holding *, ? or [."""
    comps = pattern.split("/")
    out = []
    for i, c in enumerate(comps[:-1]):
        if _WILD.search(c):
            break
        out.append("/".join(comps[:i + 1]))
    return out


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
       "allow": [...], "goal_area": pattern, "goal_file": path or None}
    The protected patterns are PROTECTED_DEFAULT and the base and user
    protectedPaths (gate_settings at B); the scripts come from gate.commands
    and bootstrap.commands (bootstrap_settings at B). Each pattern is also
    re-rooted under the target at B of a symlink B holds at a parent folder
    of it or at a path it matches. Raises CannotCheck with cause settings
    when the settings at B cannot be read: an unreadable file never gives a
    smaller set. trees is (tree at B, tree at H) when the caller read them."""
    tb, th = trees if trees is not None else (_tree(fdir, paths.main, base_sha), _tree(fdir, paths.main, head_sha))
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

    # Symlinks B holds, with their targets at B.
    links = []
    for raw, (mode, oid) in sorted(tb.items()):
        if mode == _LINK:
            rel = os.fsdecode(raw)
            links.append((rel, _link_target(rel, os.fsdecode(_blob(fdir, paths.main, oid)))))

    # Each pattern re-rooted under the target of a link B holds.
    for name in ("protected", "config_loading"):
        added = []
        for pattern in patterns[name]:
            parents = {fold(p): p for p in _parent_folders(pattern)}
            for link, target in links:
                if target is None:
                    continue
                if fold(link) in parents:
                    rest = pattern.split("/")[len(parents[fold(link)].split("/")):]
                    new = "/".join([glob.escape(target)] + rest)
                elif path_matches(pattern, link):
                    new = glob.escape(target) + "/**" if pattern.endswith("/**") else glob.escape(target)
                else:
                    continue
                if new not in patterns[name] and new not in added:
                    added.append(new)
        patterns[name] += added

    parents = {}
    for name in ("protected", "config_loading"):
        for pattern in patterns[name]:
            for p in _parent_folders(pattern):
                parents.setdefault(fold(p), set()).add(name)

    # The scripts the commands name (E-05): a word, or a folder above it,
    # that names an entry other than a tree at B or at H.
    fb, fh = _folded_index(tb), _folded_index(th)
    link_at_b = {fold(os.fsdecode(raw)): os.fsdecode(raw) for raw, (mode, _) in tb.items() if mode == _LINK}
    targets = dict(links)
    exact = {}
    for command in list(gs["commands"]) + list(boot["commands"]):
        for word in _words(command):
            comps = _word_parts(word)
            if comps is None:
                continue
            prefixes = ["/".join(comps[:i + 1]) for i in range(len(comps))]
            if not any(fold(p) in fb or fold(p) in fh for p in prefixes):
                continue
            for p in prefixes:
                exact[fold(p)] = "protected"
            for i, p in enumerate(prefixes):
                link = link_at_b.get(fold(p))
                target = targets.get(link) if link is not None else None
                if target:
                    exact[fold("/".join([target] + comps[i + 1:]))] = "protected"

    try:
        _, runtime = fgit._flow_dirs(fdir)
        goal_file = fgit.goal_path(fdir, job.get("goal_id"))
    except fgit.GitFailed as e:
        raise _cannot(f"runtime_dir {e}")
    return {"patterns": patterns, "exact": exact, "parents": parents, "allow": _allow_patterns(fdir),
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
    committed half reports. Raises CannotCheck when the check cannot run:
    never read as "no change"."""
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
    for old_mode, new_mode, status, raw in changes:
        rel = os.fsdecode(raw)
        if tb.get(raw) == th.get(raw):
            # The content at H equals B's, or both lack the path (E-06 step 3).
            continue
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
        for s in hits:
            if s in sets:
                found[(raw, s)] = status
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
