"""The diff categories the gate records and the review route they give
(#359 design-step F-04 and F-05).

categories() is the gate's category step: ten categories of the committed
change from the merge base M to the job's head H, read only in the main
checkout (the trees at B and H, the commits M..H, the CODEOWNERS file at B).
Two helpers run from the engine's own install, never from a copy in the
main checkout: flow-dep-diff.sh for the dependency category and
flow-contract-files.sh for the migration category. A helper that fails, is
stopped at its time limit, or says it could not read the change gives
"unavailable", which the route counts as a hit: a helper that did not answer
can only add review, never remove it.

route() is the review route for the launch head: the risk level, the
surfaces, the model of each reviewer, the number of security reviews, and
whether the integration verifier and the critic run. Only the gate record at
the head can make it lighter; with no usable record it is the heaviest one.
Intake text never lowers it. route_env_text() is the text of
J/round-<k>/route.env and of the worker's in/review-route.env.

API:
  ROUTE_FILE, ROUTE_COPY                  the two file names of the route
  NAMES                                   the ten category names, in order
  HELPER_SECONDS                          the longest a helper may run
  categories(paths, job, view, merge_base, risk, settings, deadline=None,
             clock=time.monotonic, bin_dir=None) -> [{name, hit, paths, detail}, ...]
  categories_sha256(paths, settings, base_sha) -> hex
  route(job, gate_record, user_routing, previous) -> route dict
  route_env_text(route) -> text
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
import subprocess
import time

import _flow_factory as ff
# The gate module imports this one; each name of it is read at call time, so
# the import order does not matter.
import _flow_factory_gate as fgate
import _flow_factory_tiers as ftiers
from _flow_factory_match import fold, path_matches

# The route's record in the round folder, and the worker's copy of it.
ROUTE_FILE = "route.env"
ROUTE_COPY = "review-route.env"

NAMES = ("ci", "deploy", "auth", "migration", "dependency", "protected", "codeowners", "flow-config",
         "gate-config", "riskarea")

# The longest one helper may run, in seconds. Read at call time, so a test
# can lower it; the time left before the gate's run deadline can lower it too.
HELPER_SECONDS = 120

# The built-in lists (design-step F-04). LISTS_VERSION names this set of
# lists; categories_sha256 covers it, so a reused gate record gets its
# categories again when the lists change. Change it with any list, and with
# any change to the auth rule (_WORD_BREAK and the AUTH_ names).
LISTS_VERSION = "1f-3"
CI = (".github/workflows/**", ".github/actions/**", ".gitlab-ci.yml", ".circleci/**", "Jenkinsfile",
      "azure-pipelines.yml", ".buildkite/**", ".travis.yml", "bitbucket-pipelines.yml")
# Each entry that names a place at the top has a **/ form too, so the same
# file in a package of a monorepo is a hit.
DEPLOY = ("Dockerfile", "**/Dockerfile", "docker-compose*.yml", "compose*.yaml", "k8s/**", "kubernetes/**",
          "helm/**", "charts/**", "**/*.tf", "terraform/**", "Procfile", "fly.toml", "vercel.json",
          "netlify.toml", "serverless.yml", "app.yaml", "**/docker-compose*.y*ml", "**/compose*.y*ml",
          "**/Dockerfile.*", "**/*.dockerfile", "**/k8s/**", "**/kubernetes/**", "**/helm/**", "**/charts/**",
          "**/terraform/**", "**/*.tfvars", "**/Procfile", "**/fly.toml", "**/vercel.json", "**/netlify.toml",
          "**/serverless.yml", "**/app.yaml")
# The auth rule (_auth_word): a word of a path segment that is one of
# AUTH_WORDS, or that starts with one of AUTH_STEMS and is not one of
# AUTH_NOT. A word the rule takes wrongly only adds review.
AUTH_WORDS = frozenset(("auth", "authn", "authz", "login", "logout", "session", "sessions", "oauth", "sso", "saml",
                        "oidc", "jwt", "jwts", "password", "passwords", "credential", "credentials", "permission",
                        "permissions", "acl", "acls", "rbac", "token", "tokens", "secret", "secrets"))
AUTH_STEMS = ("auth", "oauth", "passw", "credential", "permission", "login", "logout", "session")
AUTH_NOT = frozenset(("author", "authors", "authored", "authoring", "authorship"))
MIGRATION = ("**/migrations/**", "**/migrate/**", "**/*.migration.sql", "**/migration/**", "**/alembic/versions/**")
FLOW_CONFIG = (".claude/settings.flow*.json", ".flow/**", ".claude/**", "**/CLAUDE.md", "AGENTS.md")
GATE_CONFIG = ("package.json", "**/package.json", "Makefile", "**/Makefile", "**/*.mk", "pytest.ini", "tox.ini",
               "setup.cfg", "pyproject.toml", "**/conftest.py", "jest.config.*", "vitest.config.*", ".mocharc*",
               "karma.conf.*", "**/pytest.ini", "**/tox.ini", "**/setup.cfg", "**/pyproject.toml",
               "**/jest.config.*", "**/vitest.config.*", "**/.mocharc*", "**/karma.conf.*")
UI = ("**/*.tsx", "**/*.jsx", "**/*.vue", "**/*.svelte", "**/*.css", "**/*.scss", "**/*.sass", "**/*.less",
      "**/*.html", "**/*.astro")
# GitHub's CODEOWNERS places, in the order it reads them (inferred from
# GitHub's documentation).
CODEOWNERS_FILES = (".github/CODEOWNERS", "CODEOWNERS", "docs/CODEOWNERS")
DEP_LINES = ("DEP_ADDED=", "DEP_CHANGED=", "DEP_INSTALL_HOOK=", "DEP_REPLACED=")

UNAVAILABLE = "unavailable"


def _entry(name, hit, paths=(), detail=""):
    return {"name": name, "hit": hit, "paths": sorted(set(paths)), "detail": detail}


def _matching(patterns, rels):
    return [r for r in rels if any(path_matches(p, r) for p in patterns)]


def _limit(deadline, clock):
    """The time a helper may take now: HELPER_SECONDS, or the time left
    before the deadline when that is smaller."""
    limit = HELPER_SECONDS
    if deadline is not None:
        limit = min(limit, deadline - clock())
    return limit


def _run_helper(argv, stdin_text, limit, cwd=None, bin_dir=None):
    """(exit status or None, stdout text) of one helper run in cwd, in a
    process group of its own, with stdin_text on standard input, and bin_dir
    (the gate's J/gate-bin, whose python3 is the recorded interpreter) first
    on PATH when given, so a python3 shim on the caller's PATH is not run.
    At limit seconds the whole group is killed (ff.kill_group), so a process
    the helper started does not outlive the call, and the status is None, as
    it is when the helper cannot start or limit has already passed."""
    if limit <= 0:
        return None, ""
    env = {k: v for k, v in os.environ.items() if k not in ("FLOW_TIER_DIR", "FLOW_TIER_CALL")}
    if bin_dir:
        env["PATH"] = bin_dir + os.pathsep + env.get("PATH", "")
    try:
        proc = subprocess.Popen(argv, cwd=cwd, env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                stderr=subprocess.DEVNULL, start_new_session=True)
    except OSError:
        return None, ""
    try:
        out, _ = proc.communicate(input=stdin_text.encode("utf-8", "surrogateescape"), timeout=limit)
    except subprocess.TimeoutExpired:
        ff.kill_group(proc)
        try:
            proc.communicate(timeout=5)
        except (subprocess.TimeoutExpired, ValueError, OSError):
            pass
        return None, ""
    return proc.returncode, out.decode("utf-8", "replace")


# Where a path segment splits into words: at every run of characters that
# are not letters or digits (. _ - and the ( ) @ [ ] { } ~ of route-group,
# parallel-route and dynamic folder names), between a lower-case and an
# upper-case letter (AuthService), and where letters and digits meet
# (OAuth2, v2auth). _WORD_BREAK also splits before the last capital of a run
# of capitals followed by a lower-case letter (HTTPAuth, JWTToken);
# _WORD_BREAK_PLAIN does not, since that split cuts a plural acronym wrongly
# (ACLs into AC and Ls). A segment is read both ways (_auth_segment).
_BREAKS = (r"[\W_]+", r"(?<=[a-z])(?=[A-Z])", r"(?<=[A-Za-z])(?=[0-9])", r"(?<=[0-9])(?=[A-Za-z])")
_WORD_BREAK = re.compile("|".join(_BREAKS + (r"(?<=[A-Z])(?=[A-Z][a-z])",)))
_WORD_BREAK_PLAIN = re.compile("|".join(_BREAKS))


def _auth_word(word):
    """Whether one case-folded word is auth code: one of AUTH_WORDS, or a
    word that starts with one of AUTH_STEMS and is not one of AUTH_NOT."""
    return word in AUTH_WORDS or (word.startswith(AUTH_STEMS) and word not in AUTH_NOT)


def _auth_segment(rel):
    """Whether a path segment of rel holds an auth word (_auth_word): each
    segment is split at _WORD_BREAK and, apart, at _WORD_BREAK_PLAIN, and a
    word of either split counts. Splitting comes before case folding, since
    folding first would lose the case changes."""
    return any(_auth_word(fold(w)) for seg in rel.split("/") for brk in (_WORD_BREAK, _WORD_BREAK_PLAIN)
               for w in brk.split(seg) if w)


def _submodule_paths(changes):
    """The changed paths that are submodule changes: an entry whose old or
    new mode is 160000 (a gitlink), and .gitmodules, compared folded."""
    return [os.fsdecode(raw) for old, new, _, raw in changes
            if "160000" in (old, new) or fold(os.fsdecode(raw)) == fold(".gitmodules")]


def _migration(rels, main, deadline, clock, bin_dir):
    """The migration entry: the built-in globs, and the lines of
    flow-contract-files.sh (run from the engine's install with the changed
    paths on standard input, one per line) whose kind is migration. Its exit
    1 is no contract file; any exit but 0 and 1, a time-out or no answer is
    "unavailable" unless a glob already hit."""
    hits = _matching(MIGRATION, rels)
    sent = [r for r in rels if "\n" not in r and "\r" not in r]
    rc, text = _run_helper([os.path.join(ff.PLUGIN_ROOT, "bin", "flow-contract-files.sh")],
                           "".join(r + "\n" for r in sent), _limit(deadline, clock), cwd=main, bin_dir=bin_dir)
    if rc == 0:
        for line in text.splitlines():
            if line.startswith("CONTRACT_FILE="):
                path, _, kind = line[len("CONTRACT_FILE="):].rpartition("|")
                if kind == "migration" and path:
                    hits.append(path.replace("%7C", "|"))
    detail = "flow-contract-files.sh " + ("timeout_or_no_answer" if rc is None else f"exit={rc}")
    if hits:
        return _entry("migration", True, hits, detail)
    if rc in (0, 1) and len(sent) == len(rels):
        return _entry("migration", False, (), detail)
    if rc in (0, 1):
        detail += " a path holds a line break"
    return _entry("migration", UNAVAILABLE, (), detail)


def _dependency(main, merge_base, head, deadline, clock, bin_dir, submodules=()):
    """The dependency entry: flow-dep-diff.sh --base M --head H, run from the
    engine's install with cwd the main checkout. A DEP_ADDED, DEP_CHANGED,
    DEP_INSTALL_HOOK or DEP_REPLACED line is a hit, its manifest path in
    paths and the lines in detail; a non-zero exit, a time-out, no STATE
    line or STATE=unavailable is "unavailable". submodules
    (_submodule_paths), which the helper does not read, are a hit too, in
    paths, whatever the helper gives."""
    rc, text = _run_helper([os.path.join(ff.PLUGIN_ROOT, "bin", "flow-dep-diff.sh"), "--base", merge_base,
                            "--head", head], "", _limit(deadline, clock), cwd=main, bin_dir=bin_dir)
    sub = "submodule=" + ",".join(sorted(set(submodules))) if submodules else ""
    if rc is None:
        detail = "; ".join(x for x in ("flow-dep-diff.sh timeout_or_no_answer", sub) if x)
        return _entry("dependency", True if submodules else UNAVAILABLE, submodules, detail)
    lines = text.splitlines()
    states = [x[len("STATE="):] for x in lines if x.startswith("STATE=")]
    if rc != 0 or not states or UNAVAILABLE in states:
        detail = "; ".join(x for x in (f"flow-dep-diff.sh exit={rc} state={','.join(states) or 'none'}", sub) if x)
        return _entry("dependency", True if submodules else UNAVAILABLE, submodules, detail)
    found = [x for x in lines if x.startswith(DEP_LINES)]
    paths = list(submodules)
    for x in found:
        m = re.search(r" manifest=(.+?)(?::[0-9]+)?$", x)
        if m:
            paths.append(m.group(1))
    return _entry("dependency", bool(found) or bool(submodules), paths, "; ".join(found + ([sub] if sub else [])))


def _protected(paths, job, base, head, rels):
    """The protected entry: a changed path in the gate's protected set at B
    (its patterns and the script paths gate.commands and bootstrap.commands
    name); "unavailable" when that set cannot be read."""
    try:
        ps = fgate.protected_sets(paths.fdir, job, paths, base, head)
    except ff.CannotCheck as e:
        return _entry("protected", UNAVAILABLE, (), str(e))
    hits = [r for r in rels if any(path_matches(p, r) for p in ps["patterns"]["protected"]) or fold(r) in ps["exact"]]
    return _entry("protected", bool(hits), hits)


def _owner_globs(pattern):
    """The E-05 globs of one CODEOWNERS pattern: a leading / anchors it at
    the top, a pattern with no / before its last character matches at any
    depth, a trailing / matches everything below; a pattern without the
    trailing / also matches everything below a folder of that name, as
    GitHub reads it."""
    dir_only = pattern.endswith("/")
    anchored = pattern.startswith("/") or "/" in pattern[:-1]
    body = pattern.strip("/")
    if not body:
        return []
    glob_ = body if anchored else "**/" + body
    return [glob_ + "/**"] if dir_only else [glob_, glob_ + "/**"]


def _codeowners(paths, base, rels):
    """The codeowners entry: a changed path the last matching rule of the
    CODEOWNERS file at B gives an owner, or a change to a CODEOWNERS file.
    The file is the first of CODEOWNERS_FILES present at B. A rule whose
    pattern holds ! or a backslash is skipped and counted in detail."""
    changed_files = [r for r in rels if fold(r) in {fold(f) for f in CODEOWNERS_FILES}]
    text, name = None, None
    for f in CODEOWNERS_FILES:
        try:
            data, problem = ftiers.read_at(paths.main, base, f, paths.fdir, label="codeowners")
        except ftiers._Unreadable as e:
            return _entry("codeowners", True if changed_files else UNAVAILABLE, changed_files, str(e))
        if problem:
            return _entry("codeowners", True if changed_files else UNAVAILABLE, changed_files, problem)
        if data is not None:
            text, name = data.decode("utf-8", "replace"), f
            break
    if text is None:
        return _entry("codeowners", bool(changed_files), changed_files, "file=none")
    rules, skipped = [], 0
    for line in text.splitlines():
        words = line.split()
        if not words or words[0].startswith("#"):
            continue
        pattern = words[0]
        owners = []
        for w in words[1:]:
            if w.startswith("#"):
                break
            owners.append(w)
        if "!" in pattern or "\\" in pattern:
            skipped += 1
            continue
        rules.append((_owner_globs(pattern), bool(owners)))
    hits = list(changed_files)
    for r in rels:
        owned = False
        for globs, has_owner in rules:
            if any(path_matches(g, r) for g in globs):
                owned = has_owner
        if owned:
            hits.append(r)
    return _entry("codeowners", bool(hits), hits, f"file={name} rules={len(rules)} skipped={skipped}")


def _gate_config(rels, settings):
    """The gate-config entry: GATE_CONFIG, and every path a word of
    gate.commands names, or a path below a folder one names (the 1e scripts
    rule's words, _words and _word_parts)."""
    named, why = [], None
    for command in settings.get("commands") or []:
        try:
            words = fgate._words(command)
        except ff.CannotCheck as e:
            why = str(e)
            continue
        for w in words:
            comps = fgate._word_parts(w)
            if comps:
                named.append(fold("/".join(comps)))
    hits = _matching(GATE_CONFIG, rels)
    for r in rels:
        f = fold(r)
        if any(f == n or f.startswith(n + "/") for n in named):
            hits.append(r)
    if not hits and (why or _unreadable(settings)):
        return _entry("gate-config", UNAVAILABLE, (), why or settings.get("problem"))
    return _entry("gate-config", bool(hits), hits)


def _unreadable(settings):
    problem = settings.get("problem")
    return isinstance(problem, str) and problem.startswith("unreadable")


def categories(paths, job, view, merge_base, risk, settings, deadline=None, clock=time.monotonic, bin_dir=None):
    """The ten categories (design-step F-04) of the committed change M..H,
    read in the main checkout: view is main_view's result (B and H),
    merge_base is M, risk the gate record's diff_risk, settings the
    gate_settings at B (auth_paths and commands). deadline, on clock's
    scale, bounds each helper with HELPER_SECONDS; bin_dir goes first on the
    helpers' PATH (_run_helper). Returns one
    {name, hit, paths, detail} per name of NAMES, in that order; hit is
    true, false or "unavailable". Raises CannotCheck when the change itself
    cannot be read."""
    main = paths.main
    base, head = view["base_sha"], view["head_sha"]
    _, changes = fgate._committed(paths.fdir, main, base, head)
    rels = sorted({os.fsdecode(raw) for _, _, _, raw in changes})
    auth = [r for r in rels if _auth_segment(r)
            or any(path_matches(p, r) for p in settings.get("auth_paths") or [])]
    if auth or not _unreadable(settings):
        auth_entry = _entry("auth", bool(auth), auth)
    else:
        auth_entry = _entry("auth", UNAVAILABLE, (), settings.get("problem"))
    level = risk.get("level") if isinstance(risk, dict) else None
    riskarea = True if level == "high" else False if level == "normal" else UNAVAILABLE
    out = [_entry("ci", bool(_matching(CI, rels)), _matching(CI, rels)),
           _entry("deploy", bool(_matching(DEPLOY, rels)), _matching(DEPLOY, rels)),
           auth_entry,
           _migration(rels, main, deadline, clock, bin_dir),
           _dependency(main, merge_base, head, deadline, clock, bin_dir, _submodule_paths(changes)),
           _protected(paths, job, base, head, rels),
           _codeowners(paths, base, rels),
           _entry("flow-config", bool(_matching(FLOW_CONFIG, rels)), _matching(FLOW_CONFIG, rels)),
           _gate_config(rels, settings),
           _entry("riskarea", riskarea, (), f"diff_risk={level}")]
    return out


def _file_sha256(path):
    try:
        with open(path, "rb") as f:
            return hashlib.sha256(f.read()).hexdigest()
    except OSError:
        return "missing"


def categories_sha256(paths, settings, base_sha):
    """sha256 of the canonical JSON of the category inputs (design-step
    F-04): the resolved authPaths, design.riskAreas of the project file at
    B, LISTS_VERSION, and the sha256 of both helpers in the engine's
    install. A reused gate record whose value differs gets its categories
    again."""
    try:
        data, problem = ftiers.read_at(paths.main, base_sha, ftiers.PROJECT_PATH, paths.fdir)
        doc = json.loads(data.decode("utf-8")) if data is not None else {}
        design = doc.get("design") if isinstance(doc, dict) else None
        areas = design.get("riskAreas") if isinstance(design, dict) else None
        if problem:
            areas = f"unreadable {problem}"
    except (ftiers._Unreadable, ValueError, UnicodeDecodeError) as e:
        areas = f"unreadable {type(e).__name__}"
    doc = {"auth_paths": list(settings.get("auth_paths") or []), "risk_areas": areas, "lists": LISTS_VERSION,
           "helpers": {"flow-dep-diff.sh": _file_sha256(os.path.join(ff.PLUGIN_ROOT, "bin", "flow-dep-diff.sh")),
                       "flow-contract-files.sh": _file_sha256(os.path.join(ff.PLUGIN_ROOT, "bin",
                                                                           "flow-contract-files.sh"))}}
    return hashlib.sha256(json.dumps(doc, sort_keys=True, separators=(",", ":")).encode("utf-8")).hexdigest()


# ---------------------------------------------------------------- the route

LEVELS = ("low", "medium", "high")
# The reviewers whose model the route sets, in route.env's order.
AGENTS = ("code-reviewer", "convention-checker", "test-runner", "error-handler-inspector", "security-reviewer",
          "integration-verifier", "finding-critic")


def _usable(record):
    """Whether a gate record can give a route: a categories list holding the
    ten names and a diff_risk level. A record written before the category
    step existed, or one whose step did not run, is read as no record."""
    if not isinstance(record, dict):
        return False
    cats = record.get("categories")
    risk = record.get("diff_risk")
    if not isinstance(cats, list) or not isinstance(risk, dict):
        return False
    if risk.get("level") not in ("high", "normal", "unknown"):
        return False
    names = [c.get("name") for c in cats if isinstance(c, dict)]
    return len(names) == len(cats) and set(names) == set(NAMES)


def route(job, gate_record, user_routing, previous):
    """The review route (design-step F-05) for the launch head
    job.head_sha. gate_record is the gate record at that head or None;
    user_routing is ftiers.review_routing's result; previous is the route of
    the round's latest review entry (risk, security_runs, integration,
    critic) or None. Returns {risk, surfaces, categories, models,
    security_runs, integration, critic, head, basis}.

    Risk is high when the diff risk is high or unknown or the spec risk is
    not normal (null included), low when both are normal and no category is
    a hit or "unavailable", medium otherwise. The surface ui comes from a
    changed path on the UI list or an intake surface ui; security from an
    auth or dependency hit or "unavailable", or an intake surface security.
    Intake risk text is never read. With no usable gate record the route is
    the heaviest, basis no_gate_record. Then each axis (risk, security runs,
    integration, critic) takes the larger of this route's and previous's,
    and the models follow the result: every reviewer the level's model, the
    security reviewer the strongest one when it runs twice."""
    levels = user_routing["models"]
    strongest = user_routing["strongest"]
    if not _usable(gate_record):
        risk, surfaces, labels = "high", ["ui", "security"], []
        security, integration, critic, basis = True, True, True, "no_gate_record"
    else:
        diff = gate_record["diff_risk"]["level"]
        spec_risk = job.get("spec_risk")
        spec = spec_risk.get("effective") if isinstance(spec_risk, dict) else None
        counted = [c for c in gate_record["categories"] if c.get("hit") is not False]
        labels = [c["name"] if c.get("hit") is True else f"{c['name']}:{UNAVAILABLE}" for c in counted]
        labels.sort(key=lambda x: NAMES.index(x.split(":", 1)[0]))
        if diff in ("high", "unknown") or spec != "normal":
            risk = "high"
        elif counted:
            risk = "medium"
        else:
            risk = "low"
        intake = job.get("intake")
        said = intake.get("surfaces") if isinstance(intake, dict) else None
        said = {fold(s) for s in said if isinstance(s, str)} if isinstance(said, list) else set()
        files = gate_record["diff_risk"].get("files")
        # A record that does not list the changed paths cannot show there is
        # no UI path, so it counts as one.
        ui = not isinstance(files, list) or bool(_matching(UI, [f for f in files if isinstance(f, str)])) \
            or "ui" in said
        security = any(c["name"] in ("auth", "dependency") for c in counted) or "security" in said
        surfaces = [s for s, on in (("ui", ui), ("security", security)) if on]
        integration, critic, basis = ui, risk == "high", "gate_record"
    runs = 2 if security else 1
    if isinstance(previous, dict):
        if previous.get("risk") in LEVELS and LEVELS.index(previous["risk"]) > LEVELS.index(risk):
            risk = previous["risk"]
        if previous.get("security_runs") == 2:
            runs = 2
        integration = integration or previous.get("integration") is True
        critic = critic or previous.get("critic") is True
    models = {a: levels[risk] for a in AGENTS}
    if runs == 2:
        models["security-reviewer"] = strongest
    head = job.get("head_sha")
    return {"risk": risk, "surfaces": surfaces, "categories": labels, "models": models, "security_runs": runs,
            "integration": integration, "critic": critic, "head": head if isinstance(head, str) else "",
            "basis": basis}


def route_env_text(route_):
    """The text of route.env (design-step F-05): one KEY=value line per key,
    in this order, LF line ends and a final LF."""
    pairs = [("ROUTE_RISK", route_["risk"]), ("ROUTE_SURFACES", ",".join(route_["surfaces"])),
             ("ROUTE_CATEGORIES", ",".join(route_["categories"]))]
    pairs += [("MODEL_" + a.upper().replace("-", "_"), route_["models"][a]) for a in AGENTS]
    pairs += [("SECURITY_RUNS", str(route_["security_runs"])), ("INTEGRATION", "on" if route_["integration"] else "off"),
              ("CRITIC", "on" if route_["critic"] else "off"), ("ROUTE_HEAD", route_["head"]),
              ("ROUTE_BASIS", route_["basis"])]
    return "".join(f"{k}={v}\n" for k, v in pairs)
