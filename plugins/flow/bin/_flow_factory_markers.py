"""The factory's review and resolution markers (#359 design-step F-01, F-09,
F-10, F-13, F-14, F-16, F-24): the cycle-line grammar and its canonical
line, the bodies the engine posts, merge's count, the ledger's reader and
writer, the marker read, the digest a ready job's fingerprint takes, and
marker agreement.

Standard library plus the engine modules it calls, each imported as
`import ... as` and read at call time (the pattern of prepare.py).

API:
  parse_cycle(text, kind) -> cycle    the one cycle marker of kind (review or
                                      resolution) in text, checked field by
                                      field; CycleInvalid(why) otherwise
  cycle_line(cycle) -> text           the canonical line of a parsed marker:
                                      one space before -->, ids joined by ,
  marker_rest(worker_text, cycle_line) and reply_rest(text) -> text
                                      the bytes of a body after line 1, which
                                      do not depend on the engine marker
  marker_body(mark, worker_text, cycle_line) and reply_body(mark, text)
                                      mark, LF, then the rest
  check_bodies(review=None, resolution=None, replies=()) -> {kind: rest}
                                      review and resolution are
                                      (worker_text, cycle_line) pairs,
                                      replies a list of texts; each body is
                                      assembled and its tokens counted;
                                      StageFails marker_body_invalid,
                                      marker_body_invalid nul (a NUL in
                                      worker text) or marker_too_large
  merge_count(review_body, resolution_body)
                                      -> {findings, resolved, escalated,
                                      disputed, unresolved}, as merge counts
  latest_pair(entries) -> (review entry, resolution entry), either None
  read_markers(gh_real, repo, pr, cwd, deadline) -> (comments, reviews)
                                      MarkerReadFailed or MarkerReadSkipped
  is_marker(body, kind) -> bool       merge's own selection pattern
  markers_digest(comments, reviews) -> sha256 hex, or "unreadable" when
                                      either list is not a list
  agreement(paths, job, comments, reviews, trust) -> {agree, review,
                                      resolution}; trust is the list of
                                      trusted associations; each kind is
                                      {agree, reason, id, login,
                                      association}
  ledger_entries(paths, job), ledger_text(entries),
  ledger_append(paths, job, round, entry),
  ledger_write(paths, job, round, entries)
  trust_list(paths, deadline=None) -> {list, source, install,
                                      user_settings, warnings}: merge's own
                                      trust block, run from the engine's
                                      install in the main checkout;
                                      TrustUnavailable or TrustSkipped
  merge_fence(text) -> the Finding-Ledger fence of merge's command file
  run_merge_fence(plugin_root, pr, cwd, env, limit) -> (exit, stdout,
                                      stderr), exit None with no answer
  review_context_text(paths, job) -> the ten keys of in/review-context.env
  pr_feedback_text(paths, job, gh_real, repo, trust) -> (text, inline ids)
  render_pr_feedback(pr, head, title, body, items) -> text
  feedback_ids_text(ids) -> the bytes of J/round-<k>/feedback-<id>.json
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
import time
from collections import Counter

import _flow_factory as ff
import _flow_factory_git as fgit
import _flow_factory_github as fgithub
import _flow_factory_jobs as jobs
import _flow_factory_schema as schema
import _flow_factory_text as ftext
import _journal_atomic as jatomic

LEDGER = "ledger.json"
LEDGER_SCHEMA = os.path.join(ff.PLUGIN_ROOT, "schemas", "v1", "factory-ledger.schema.json")

# GitHub's body limit, and the room left for the engine marker line on line 1
# for any job key and intent id (design-step F-10; inferred).
POST_MAX = 65536
MARK_ROOM = 200

TOKENS = ("FINDINGS:[", "RESOLVED:[", "ESCALATED:[", "DISPUTED:[")
KIND_TOKENS = {"review": ("FINDINGS:[",), "resolution": ("RESOLVED:[", "ESCALATED:[", "DISPUTED:[")}
PREFIX = {"review": "<!-- FLOW_REVIEW_CYCLE:", "resolution": "<!-- FLOW_RESOLUTION_CYCLE:"}
# A marker found anywhere on a line, any number of spaces before -->, every
# array inside one line (design-step F-09; flow-check-resolution-body.sh:79).
GRAMMAR = {
    "review": re.compile(r"<!-- FLOW_REVIEW_CYCLE:([0-9]+) FINDINGS:\[([^\]\n]*)\] *-->"),
    "resolution": re.compile(r"<!-- FLOW_RESOLUTION_CYCLE:([0-9]+) RESOLVED:\[([^\]\n]*)\] "
                             r"ESCALATED:\[([^\]\n]*)\] DISPUTED:\[([^\]\n]*)\] *-->"),
}
# merge.md's selection patterns (:373, :385), with ASCII digits only.
SELECT = {"review": re.compile(r"<!-- FLOW_REVIEW_CYCLE:[0-9]+ "),
          "resolution": re.compile(r"<!-- FLOW_RESOLUTION_CYCLE:[0-9]+ ")}
# merge.md's extraction (:379, :425, :428), one line at a time.
ARRAY = {name: re.compile(name + r":\[([^\]\n]*)\]") for name in ("FINDINGS", "RESOLVED", "ESCALATED", "DISPUTED")}

# The row allowlists (references/finding-ledger-parser.md:24-49).
ID = re.compile(r"[A-Za-z][A-Za-z0-9_-]*")
TEXT_FIELD = re.compile(r"[A-Za-z0-9._~/:@+= %-]+")
PRIORITY = ("P1", "P2", "P3")
STATUS = ("open",)
CONFIDENCE = ("HIGH", "MEDIUM", "LOW")
DISPOSITION = ("consensus", "validated", "refined", "kept", "unchallenged")
ROW_FIELDS = ("id", "priority", "category", "location", "status", "confidence", "disposition")


class CycleInvalid(ValueError):
    """A cycle marker the grammar refuses; the text says why."""


class MarkerReadFailed(Exception):
    """A marker list read that failed or got no answer, or an answer that is
    not a list of pages: never the same as no markers."""


class MarkerReadSkipped(Exception):
    """A marker read left out for the time budget: no call was made."""


class LedgerUnreadable(ValueError):
    """A ledger file that does not parse or does not validate."""


# the grammar ----------------------------------------------------------------
def _ids(content, name):
    """The ids of one array, spaces removed (as merge's tr -d ' '), each one
    on the consumers' ID allowlist; an empty array is no ids."""
    text = content.replace(" ", "")
    if text == "":
        return []
    ids = text.split(",")
    for i in ids:
        if not ID.fullmatch(i):
            raise CycleInvalid(f"id_invalid {name}")
    return ids


def _row(text):
    """One FINDINGS row checked field by field: 5 or 7 fields, the ID with
    its spaces removed, the other fields exactly on their allowlists."""
    fields = text.split("|")
    if len(fields) not in (5, 7):
        raise CycleInvalid(f"row_fields {len(fields)}")
    fields[0] = fields[0].replace(" ", "")
    checks = (lambda v: ID.fullmatch(v), lambda v: v in PRIORITY, lambda v: TEXT_FIELD.fullmatch(v),
              lambda v: TEXT_FIELD.fullmatch(v), lambda v: v in STATUS, lambda v: v in CONFIDENCE,
              lambda v: v in DISPOSITION)
    for name, check, value in zip(ROW_FIELDS, checks, fields):
        if not check(value):
            raise CycleInvalid(f"field_invalid {name}")
    return fields


def parse_cycle(text, kind):
    """The one cycle marker of kind in text: {kind, cycle, rows, findings,
    resolved, escalated, disputed}. Refused (CycleInvalid) when text holds
    the kind's marker start other than once, when the marker there does not
    match the grammar, or when a row field or an id is off its allowlist."""
    if not isinstance(text, str):
        raise CycleInvalid("not_text")
    found = text.count(PREFIX[kind])
    if found != 1:
        raise CycleInvalid(f"marker_count {found}")
    m = GRAMMAR[kind].match(text, text.index(PREFIX[kind]))
    if m is None:
        raise CycleInvalid("marker_shape")
    out = {"kind": kind, "cycle": int(m.group(1)), "rows": [], "findings": [], "resolved": [],
           "escalated": [], "disputed": []}
    if kind == "review":
        content = m.group(2)
        if content.replace(" ", "") != "":
            out["rows"] = [_row(r) for r in content.split(",")]
        out["findings"] = [r[0] for r in out["rows"]]
    else:
        out["resolved"] = _ids(m.group(2), "RESOLVED")
        out["escalated"] = _ids(m.group(3), "ESCALATED")
        out["disputed"] = _ids(m.group(4), "DISPUTED")
    return out


def cycle_line(cycle):
    """The canonical line the engine posts for a parsed marker."""
    if cycle["kind"] == "review":
        rows = ",".join("|".join(r) for r in cycle["rows"])
        return f"<!-- FLOW_REVIEW_CYCLE:{cycle['cycle']} FINDINGS:[{rows}] -->"
    return (f"<!-- FLOW_RESOLUTION_CYCLE:{cycle['cycle']} RESOLVED:[{','.join(cycle['resolved'])}] "
            f"ESCALATED:[{','.join(cycle['escalated'])}] DISPUTED:[{','.join(cycle['disputed'])}] -->")


# the bodies -----------------------------------------------------------------
def _break_tokens(text):
    """Every ledger token in text broken by a space after its colon, so
    merge's grep, which reads the whole body, never reads one."""
    for tok in TOKENS:
        text = text.replace(tok, tok[:-1] + " [")
    return text


def _no_nul(text):
    """StageFails marker_body_invalid nul for worker text holding a NUL:
    _break_tokens and the token checks read FINDINGS:<NUL>[ as no token,
    but merge reads the body with jq -r into a shell variable: bash drops
    the NUL and then counts a token, zsh keeps it and grep reads the body
    as binary. check_review_out refuses such out files; this holds for an
    engine copy made before it did."""
    if "\0" in text:
        raise ff.StageFails("marker_body_invalid nul")


def marker_rest(worker_text, cycle_line):
    """The bytes of a marker body after line 1: the worker's text with its
    cycle marker taken out and the ledger tokens broken, cleaned by
    clean_post within what the cycle line leaves, LF, then the canonical
    cycle line as engine text. StageFails marker_too_large, before
    clean_post runs, when the cycle line leaves no room; worker text
    holding a NUL is StageFails marker_body_invalid nul (_no_nul)."""
    _no_nul(worker_text)
    kind = "review" if cycle_line.startswith(PREFIX["review"]) else "resolution"
    limit = POST_MAX - MARK_ROOM - len(cycle_line) - 2
    if limit < 0:
        raise ff.StageFails("marker_too_large")
    text = _break_tokens(GRAMMAR[kind].sub("", worker_text))
    return fgithub.EngineText(fgithub.clean_post(text, limit) + "\n" + cycle_line)


def marker_body(mark, worker_text, cycle_line):
    return mark + "\n" + marker_rest(worker_text, cycle_line)


def reply_rest(text):
    """The bytes of a reply body after line 1: the text with the ledger
    tokens broken, cleaned by clean_post. A reply has no cycle line. Text
    holding a NUL is StageFails marker_body_invalid nul (_no_nul)."""
    _no_nul(text)
    return fgithub.clean_post(_break_tokens(text), POST_MAX - MARK_ROOM)


def reply_body(mark, text):
    return mark + "\n" + reply_rest(text)


# Line 1 of the bodies check_bodies assembles; nothing after it depends on it.
_CHECK_MARK = "<!-- FLOW_FACTORY job=check event=check -->"


def _tokens_ok(rest, line, carried):
    for tok in TOKENS:
        want = 1 if tok in carried else 0
        if rest.count(tok) != want or (line is not None and line.count(tok) != want):
            raise ff.StageFails("marker_body_invalid")


def check_bodies(review=None, resolution=None, replies=()):
    """Assemble every body of a decision through marker_body and
    reply_body and check what follows line 1: each token the kind carries
    exactly once, in the cycle line, and no other. Returns {"review": rest,
    "resolution": rest, "replies": [rest, ...]} for what was given."""
    out = {}
    for kind, pair in (("review", review), ("resolution", resolution)):
        if pair is None:
            continue
        worker_text, line = pair
        rest = marker_body(_CHECK_MARK, worker_text, line).split("\n", 1)[1]
        _tokens_ok(rest, line, KIND_TOKENS[kind])
        out[kind] = rest
    out["replies"] = []
    for text in replies:
        rest = reply_body(_CHECK_MARK, text).split("\n", 1)[1]
        _tokens_ok(rest, None, ())
        out["replies"].append(rest)
    return out


# merge's count --------------------------------------------------------------
def _contents(body, name):
    return [m.group(1) for m in ARRAY[name].finditer(body)] if isinstance(body, str) else []


def merge_count(review_body, resolution_body):
    """merge.md's extraction (:379, :425-439) over the whole bodies, one
    line at a time: FINDINGS ids the first | field of each row, RESOLVED and
    DISPUTED ids split at commas, spaces removed, repeats kept; ESCALATED
    the ids of every array whose text without spaces is not empty, so it is
    empty exactly when merge's ESCALATED string is; unresolved the
    multiset difference FINDINGS minus RESOLVED, as sort without -u and
    comm -23 pair lines, empty ids dropped as grep -v '^$' drops them."""
    findings = [p.split("|", 1)[0].replace(" ", "") for c in _contents(review_body, "FINDINGS") for p in c.split(",")]
    resolved = [p.replace(" ", "") for c in _contents(resolution_body, "RESOLVED") for p in c.split(",")]
    disputed = [p.replace(" ", "") for c in _contents(resolution_body, "DISPUTED") for p in c.split(",")]
    escalated = []
    for c in _contents(resolution_body, "ESCALATED"):
        text = c.replace(" ", "")
        if text:
            escalated.extend(text.split(","))
    findings = [x for x in findings if x]
    resolved = [x for x in resolved if x]
    left = Counter(resolved)
    unresolved = []
    for f in findings:
        if left[f] > 0:
            left[f] -= 1
        else:
            unresolved.append(f)
    return {"findings": findings, "resolved": resolved, "escalated": escalated,
            "disputed": [x for x in disputed if x], "unresolved": unresolved}


def latest_pair(entries):
    """The last review entry and the last resolution entry, in ledger order
    (design-step F-14); either is None when the ledger has none."""
    review = resolution = None
    for e in entries:
        if isinstance(e, dict) and e.get("kind") == "review":
            review = e
        elif isinstance(e, dict) and e.get("kind") == "resolution":
            resolution = e
    return review, resolution


# the marker read ------------------------------------------------------------
def read_markers(gh_real, repo, pr, cwd, deadline):
    """Every page of the PR's conversation comments and of its reviews, as
    two lists of items in order. Each gh call has its own limit, computed
    just before it: min(GH_TIMEOUT, deadline - now - 2), or GH_TIMEOUT with
    no deadline; a limit under 1 s makes no call (MarkerReadSkipped). An
    item that is not an object is returned as it is."""
    if not isinstance(gh_real, str) or not os.path.isabs(gh_real):
        raise MarkerReadFailed("no gh")
    env = {k: v for k, v in os.environ.items() if not k.startswith("FLOW_TIER_")}
    env["GH_PROMPT_DISABLED"] = "1"
    lists = []
    for path in (f"repos/{repo}/issues/{pr}/comments?per_page=100", f"repos/{repo}/pulls/{pr}/reviews?per_page=100"):
        limit = fgithub.GH_TIMEOUT
        if deadline is not None:
            limit = min(limit, deadline - time.time() - 2)
        if limit < 1:
            raise MarkerReadSkipped("budget")
        rc, out, err = ff.run_cmd([gh_real, "api", "--paginate", "--slurp", path], cwd, env, timeout=limit)
        if rc != 0:
            raise MarkerReadFailed(fgithub._why(rc, err))
        try:
            pages = json.loads(out)
        except ValueError:
            raise MarkerReadFailed("gh printed output that is not JSON")
        if not isinstance(pages, list) or not all(isinstance(p, list) for p in pages):
            raise MarkerReadFailed("the list is not a list of pages")
        lists.append([item for page in pages for item in page])
    return lists[0], lists[1]


def is_marker(body, kind):
    """Whether merge selects body as a marker of kind (review or
    resolution): its pattern anywhere in a string body."""
    return isinstance(body, str) and SELECT[kind].search(body) is not None


def markers_digest(comments, reviews):
    """The sha256 of the sorted (endpoint, id, author_association, body
    sha256) of every item is_marker selects, from any author; (endpoint, id,
    association, null) for an item whose body is not a string; (endpoint,
    null, null, null) for an item that is not an object. "unreadable" when
    either list is not a list (a read that failed)."""
    if not isinstance(comments, list) or not isinstance(reviews, list):
        return "unreadable"
    rows = []
    for endpoint, kind, items in (("comments", "resolution", comments), ("reviews", "review", reviews)):
        for it in items:
            if not isinstance(it, dict):
                rows.append([endpoint, None, None, None])
                continue
            body = it.get("body")
            if not isinstance(body, str):
                rows.append([endpoint, it.get("id"), it.get("author_association"), None])
            elif is_marker(body, kind):
                rows.append([endpoint, it.get("id"), it.get("author_association"), ftext.body_sha256(body)])
    rows.sort(key=lambda r: json.dumps(r, sort_keys=True))
    return hashlib.sha256(json.dumps(rows, sort_keys=True, separators=(",", ":")).encode("utf-8")).hexdigest()


def _same_id(a, b):
    return isinstance(a, int) and not isinstance(a, bool) and isinstance(b, int) and not isinstance(b, bool) and a == b


def _who(item):
    """{id, login, association} of a listed item, each null when it is not
    there (row 31b's foreign_markers line, #359 plan W5-1)."""
    if not isinstance(item, dict):
        return {"id": None, "login": None, "association": None}
    user = item.get("user")
    xid, assoc = item.get("id"), item.get("author_association")
    login = user.get("login") if isinstance(user, dict) else None
    return {"id": xid if isinstance(xid, int) and not isinstance(xid, bool) else None,
            "login": login if isinstance(login, str) else None,
            "association": assoc if isinstance(assoc, str) else None}


def _kind_agreement(kind, items, latest, recorded, trust):
    """One kind's agreement, and, when it fails, the item it names: for
    foreign, edited and stale the last trusted marker; for unparseable the
    first item whose body is not a string; for missing the ledger's latest
    id, with the login and association of the listed item of that id
    (untrusted) or null."""
    out = {"agree": False, "reason": None, "id": None, "login": None, "association": None}
    bad = next((it for it in items if not isinstance(it, dict) or not isinstance(it.get("body"), str)), None)
    if bad is not None or any(it is None for it in items):
        out.update(_who(bad), reason="unparseable")
        return out
    trusted = [it for it in items if isinstance(it.get("author_association"), str)
               and it["author_association"] in trust and is_marker(it["body"], kind)]
    last = trusted[-1] if trusted else None
    if last is None:
        if latest is None:
            out["agree"] = True
        else:
            listed = next((it for it in items if _same_id(it.get("id"), latest.get("id"))), None)
            out.update(_who(listed), reason="missing", id=latest.get("id"))
        return out
    user = last.get("user")
    out.update(id=last.get("id"), login=user.get("login") if isinstance(user, dict) else None,
               association=last.get("author_association"))
    if latest is None:
        out["reason"] = "foreign"
    elif _same_id(last.get("id"), latest.get("id")):
        if ftext.body_sha256(last["body"]) == latest.get("sha256"):
            out["agree"] = True
        else:
            out["reason"] = "edited"
    elif any(_same_id(last.get("id"), e.get("id")) for e in recorded):
        out["reason"] = "stale"
    else:
        out["reason"] = "foreign"
    return out


def agreement(paths, job, comments, reviews, trust):
    """Marker agreement (design-step F-16), decided per kind: the last
    marker merge would read on each endpoint (an author whose association is
    in trust, merge's pattern) is the ledger's latest entry of that kind,
    by id, with the sha256 of its current body; or neither side has one."""
    entries = ledger_entries(paths, job)
    review, resolution = latest_pair(entries)
    out = {
        "review": _kind_agreement("review", reviews, review,
                                  [e for e in entries if e.get("kind") == "review"], trust),
        "resolution": _kind_agreement("resolution", comments, resolution,
                                      [e for e in entries if e.get("kind") == "resolution"], trust),
    }
    out["agree"] = out["review"]["agree"] and out["resolution"]["agree"]
    return out


# The event lines of a ready job's marker read (#359 plan W4-1).
READ_LINES = ("marker_read_failed", "marker_read_ok")


def marker_read_state(lines):
    """The job's latest marker read line (design-step F-16): the last
    marker_read_failed or marker_read_ok line of the events after the job's
    last transition line whose to is ready; with no such transition, of the
    whole file (a job seeded straight into ready). None when there is none.
    lines are the events file's lines in order; anything that is not an
    object is skipped."""
    start = 0
    for i, d in enumerate(lines):
        if isinstance(d, dict) and d.get("type") == "transition" and d.get("to") == "ready":
            start = i + 1
    found = None
    for d in lines[start:]:
        if isinstance(d, dict) and d.get("type") in READ_LINES:
            found = d
    return found


def read_events(paths, n):
    """The lines of job n's events.jsonl that parse as JSON, in order; []
    when the file is missing or cannot be read. A local read, for the
    marker read state only."""
    path = os.path.join(jobs.job_dir(paths, n), "events.jsonl")
    try:
        text = jatomic._read_with_no_follow(path)
    except (jatomic.JournalAtomicError, UnicodeDecodeError, OSError):
        return []
    out = []
    for line in text.splitlines():
        try:
            out.append(json.loads(line))
        except ValueError:
            continue
    return out


# the ledger -----------------------------------------------------------------
_ROUND = re.compile(r"round-(0|[1-9][0-9]*)")


def _read_ledger(path):
    try:
        with open(path, encoding="utf-8") as fh:
            data = json.load(fh)
    except FileNotFoundError:
        return []
    except (OSError, ValueError) as e:
        raise LedgerUnreadable(f"ledger_unreadable {os.path.basename(os.path.dirname(path))} {type(e).__name__}")
    if schema.validate(data, LEDGER_SCHEMA):
        raise LedgerUnreadable(f"ledger_unreadable {os.path.basename(os.path.dirname(path))} invalid")
    return data


def ledger_entries(paths, job):
    """Every entry of the job's ledger: each J/round-<k>/ledger.json in
    order of k, entries in list order. LedgerUnreadable for a file that does
    not parse or does not validate."""
    jdir = jobs.job_dir(paths, job["issue"])
    try:
        names = os.listdir(jdir)
    except FileNotFoundError:
        return []
    out = []
    for k in sorted(int(m.group(1)) for m in map(_ROUND.fullmatch, names) if m):
        out.extend(_read_ledger(os.path.join(jdir, f"round-{k}", LEDGER)))
    return out


def ledger_text(entries):
    """The canonical bytes of a ledger file: json.dumps with sorted keys and
    an indent of 2, then LF (the form of the gate record)."""
    return json.dumps(entries, sort_keys=True, indent=2) + "\n"


def ledger_append(paths, job, round, entry):
    """Append entry to J/round-<round>/ledger.json, written whole and
    atomically as ledger_text; nothing is written, and Refused
    ledger_invalid is raised, when the new list does not validate."""
    path = os.path.join(jobs.job_dir(paths, job["issue"]), f"round-{round}", LEDGER)
    return ledger_write(paths, job, round, _read_ledger(path) + [entry])


def ledger_write(paths, job, round, entries):
    """Write J/round-<round>/ledger.json as entries, whole, in one atomic
    write of ledger_text, so the file is either as it was or holds every
    entry; nothing is written, and Refused ledger_invalid is raised, when
    the list does not validate."""
    rdir = os.path.join(jobs.job_dir(paths, job["issue"]), f"round-{round}")
    errors = schema.validate(entries, LEDGER_SCHEMA)
    if errors:
        raise ff.Refused(f"ledger_invalid {errors[0]}")
    jobs._ensure(paths, rdir)
    jatomic._atomic_write(os.path.join(rdir, LEDGER), ledger_text(entries))
    return entries


# the trust list ---------------------------------------------------------------
# The engine resolves the marker trust list by running merge's own trust
# block, read from its own install, in the main checkout (design-step F-15).
# Nothing here copies the block's rules.
TRUST_SECONDS = 30
TRUST_BEGIN = "# MARKERTRUST_GATE_BEGIN"
TRUST_END = "# MARKERTRUST_GATE_END"
# Run after the block in the same shell, environment, folder and time limit:
# the resolver's second call keeps the exit status the block throws away,
# then the five values are printed, one per line.
TRUST_TAIL = (
    '__use=\n'
    'if [ -n "$FLOW_INSTALL" ]; then "$FLOW_INSTALL/bin/cascade-resolve.sh" --user-settings-path >/dev/null 2>&1; '
    '__use=$?; fi\n'
    'printf "TRUST_LIST=%s\\nTRUST_SOURCE=%s\\nFLOW_INSTALL=%s\\nUSER_SETTINGS=%s\\nUSER_SETTINGS_EXIT=%s\\n" '
    '"$TRUST_LIST" "${TRUST_SOURCE:-}" "$FLOW_INSTALL" "$USER_SETTINGS" "$__use"\n')
TRUST_KEYS = ("TRUST_LIST", "TRUST_SOURCE", "FLOW_INSTALL", "USER_SETTINGS", "USER_SETTINGS_EXIT")
# The block's warning for a settings file jq could not run on.
JQ_CANNOT_RUN = re.compile(r"^WARN: failed to parse .* \(jq exit=(126|127), ")


class TrustUnavailable(Exception):
    """The trust list could not be resolved: trust_block_unreadable <why>."""


class TrustSkipped(Exception):
    """The trust lookup was left out, or cut, for the caller's time budget:
    never a failure."""


def _merge_text(plugin_root):
    with open(os.path.join(plugin_root, "commands", "merge.md"), encoding="utf-8") as fh:
        return fh.read()


def _trust_block(text):
    """The lines strictly between the one BEGIN and the one END marker (a
    marker line may be indented), as flow_block cuts them; None when either
    marker is missing or repeated, END comes first, or nothing but blank
    lines lies between them."""
    lines = text.split("\n")
    begins = [i for i, x in enumerate(lines) if x.lstrip(" \t") == TRUST_BEGIN]
    ends = [i for i, x in enumerate(lines) if x.lstrip(" \t") == TRUST_END]
    if len(begins) != 1 or len(ends) != 1 or ends[0] < begins[0]:
        return None
    body = lines[begins[0] + 1:ends[0]]
    if not any(x.strip() for x in body):
        return None
    return "\n".join(body) + "\n"


def _unreadable(why):
    return TrustUnavailable(f"trust_block_unreadable {why}")


def trust_list(paths, deadline=None):
    """merge's marker trust list as merge resolves it (design-step F-15):
    the trust block of the engine's own install, run with bash in the main
    checkout with the engine's HOME, PATH, CLAUDE_CONFIG_DIR and
    FLOW_USER_SETTINGS, CLAUDE_PLUGIN_ROOT the engine's install and
    CLAUDE_PROJECT_DIR the main checkout, under min(TRUST_SECONDS, deadline
    - now - 2) or TRUST_SECONDS with no deadline. Returns {list, source,
    install, user_settings, warnings}, the first four None where the block
    left them empty (merge's default case is an answer). TrustSkipped when
    the limit is under 1 s (nothing runs) or the run was killed at a limit
    the deadline set; TrustUnavailable for a missing jq or git, a jq that
    could not run, a failing user-settings resolver, a time-out at
    TRUST_SECONDS, or an answer that is not a list of strings. Prints and
    records nothing."""
    for tool in ("jq", "git"):
        if not ff.which_real(tool):
            raise _unreadable(f"missing_tool {tool}")
    try:
        block = _trust_block(_merge_text(ff.PLUGIN_ROOT))
    except (OSError, UnicodeDecodeError) as e:
        raise _unreadable(f"merge_unreadable {type(e).__name__}")
    if block is None:
        raise _unreadable("markers")
    env = {"CLAUDE_PLUGIN_ROOT": ff.PLUGIN_ROOT, "CLAUDE_PROJECT_DIR": paths.main}
    for name in ("HOME", "PATH", "CLAUDE_CONFIG_DIR", "FLOW_USER_SETTINGS"):
        if name in os.environ:
            env[name] = os.environ[name]
    full = TRUST_SECONDS
    limit = full if deadline is None else min(full, deadline - time.time() - 2)
    if limit < 1:
        raise TrustSkipped("budget")
    rc, out, err = ff.run_cmd(["bash", "-c", block + TRUST_TAIL], paths.main, env, timeout=limit)
    if rc is None:
        if str(err).startswith(ff.TIMED_OUT):
            if limit < full:
                raise TrustSkipped("budget")
            raise _unreadable("timeout")
        raise _unreadable(f"no_start {err}")
    if rc != 0:
        raise _unreadable(f"exit={rc}")
    lines = out.split("\n")
    if len(lines) != len(TRUST_KEYS) + 1 or lines[-1] != "":
        raise _unreadable("output")
    vals = {}
    for key, line in zip(TRUST_KEYS, lines):
        if not line.startswith(key + "="):
            raise _unreadable("output")
        vals[key] = line[len(key) + 1:]
    warnings = [x for x in err.split("\n") if x.strip()]
    for w in warnings:
        m = JQ_CANNOT_RUN.match(w)
        if m:
            raise _unreadable(f"jq exit={m.group(1)}")
    if vals["FLOW_INSTALL"] and vals["USER_SETTINGS_EXIT"] != "0":
        raise _unreadable(f"user_settings_exit={vals['USER_SETTINGS_EXIT'] or 'none'}")
    try:
        lst = json.loads(vals["TRUST_LIST"])
    except ValueError:
        raise _unreadable("list")
    if not isinstance(lst, list) or not all(isinstance(x, str) for x in lst):
        raise _unreadable("list")
    return {"list": lst, "source": vals["TRUST_SOURCE"] or None, "install": vals["FLOW_INSTALL"] or None,
            "user_settings": vals["USER_SETTINGS"] or None, "warnings": warnings}


# merge's Finding-Ledger fence ---------------------------------------------------
LEDGER_HEADING = "### Finding-Ledger Check"
LEDGER_GATE_LINE = "printf '%s\\n' \"### Finding-Ledger Gate\""


def merge_fence(text):
    """The text of the one ```! fence that follows the line ### Finding-Ledger
    Check, up to the next line that is exactly ```, each line ending in LF.
    Refused merge_fence_unreadable unless the heading occurs once, a ```!
    fence follows it and closes, and the fence holds the printf of
    ### Finding-Ledger Gate (design-step F-20 step 3)."""
    lines = text.split("\n")
    heads = [i for i, x in enumerate(lines) if x == LEDGER_HEADING]
    if len(heads) != 1:
        raise ff.Refused(f"merge_fence_unreadable heading_count {len(heads)}")
    i = heads[0] + 1
    while i < len(lines) and not lines[i].startswith("```"):
        i += 1
    if i >= len(lines) or lines[i].rstrip() != "```!":
        raise ff.Refused("merge_fence_unreadable no_fence")
    body = []
    for x in lines[i + 1:]:
        if x == "```":
            break
        body.append(x)
    else:
        raise ff.Refused("merge_fence_unreadable not_closed")
    if LEDGER_GATE_LINE not in body:
        raise ff.Refused("merge_fence_unreadable no_gate_line")
    return "".join(x + "\n" for x in body)


def run_merge_fence(plugin_root, pr, cwd, env, limit):
    """merge's Finding-Ledger fence, read from plugin_root's command file
    and checked by merge_fence before anything runs, run with bash -c in
    cwd with env plus ARGUMENTS=<pr>, under limit: ff.run_cmd's (exit,
    stdout, stderr), exit None when the fence got no answer."""
    try:
        text = _merge_text(plugin_root)
    except (OSError, UnicodeDecodeError) as e:
        raise ff.Refused(f"merge_fence_unreadable {type(e).__name__}")
    fence = merge_fence(text)
    run_env = dict(env)
    run_env["ARGUMENTS"] = str(pr)
    return ff.run_cmd(["bash", "-c", fence], cwd, run_env, timeout=limit)


# the in/ texts ------------------------------------------------------------------
_GATE_RECORD = re.compile(r"gate-([0-9a-f]{40}|[0-9a-f]{64})\.json")


def _pos_int(x):
    return isinstance(x, int) and not isinstance(x, bool) and x > 0


def _need_pr(job):
    head = job.get("head_sha")
    if not _pos_int(job.get("pr")) or not isinstance(head, str) or not fgit._hex_sha(head):
        raise ff.Refused("review_context_no_pr")


def newest_gate_base(paths, job):
    """The base_sha of the job's newest gate record: the record file
    J/round-<k>/gate-<head>.json with the latest ran_at in the highest
    round k that holds one (design-step F-06); None when there is none."""
    jdir = jobs.job_dir(paths, job["issue"])
    try:
        names = os.listdir(jdir)
    except FileNotFoundError:
        return None
    for k in sorted((int(m.group(1)) for m in map(_ROUND.fullmatch, names) if m), reverse=True):
        rdir = os.path.join(jdir, f"round-{k}")
        if not os.path.isdir(rdir):
            continue
        found = []
        for f in sorted(os.listdir(rdir)):
            if not _GATE_RECORD.fullmatch(f):
                continue
            try:
                with open(os.path.join(rdir, f), encoding="utf-8") as fh:
                    rec = json.load(fh)
            except (OSError, ValueError):
                continue
            if isinstance(rec, dict) and isinstance(rec.get("ran_at"), str) and isinstance(rec.get("base_sha"), str) \
                    and fgit._hex_sha(rec["base_sha"]):
                found.append((rec["ran_at"], f, rec["base_sha"]))
        if found:
            return max(found)[2]
    return None


def review_context_text(paths, job):
    """in/review-context.env (design-step F-06): the ten keys in the order
    of the reference, from the job, the newest gate record's base (or, with
    none, the commit of refs/remotes/origin/<base> in the main checkout, the
    base the gate reads) and the ledger's counts. Refused
    review_context_no_pr when the job has no PR or no head."""
    _need_pr(job)
    base = newest_gate_base(paths, job)
    if base is None:
        base = fgit._commit_in(paths.fdir, paths.main, f"refs/remotes/origin/{job.get('base')}") \
            if fgit.branch_ok(job.get("base")) else None
    if base is None:
        raise ff.Refused("review_context_no_base")
    entries = ledger_entries(paths, job)
    reviews = sum(1 for e in entries if e.get("kind") == "review")
    resolutions = sum(1 for e in entries if e.get("kind") == "resolution")
    rnd = job.get("round") or 0
    return render_review_context(job["pr"], job["head_sha"], job["base"], base, job["issue"],
                                 max(rnd, 1), reviews + 1, resolutions + 1)


def render_review_context(pr, head, base_ref, base_oid, issue, review_cycle, marker_cycle, resolution_cycle):
    """The text of in/review-context.env from its values: the ten keys in
    the order of the reference, LF line ends and a final LF. REVIEW_MODE is
    always self and ROUTE_CYCLE always 1."""
    pairs = (("PR_NUM", pr), ("PR_HEAD_OID", head), ("PR_BASE_REF", base_ref),
             ("PR_BASE_OID", base_oid), ("LINKED_ISSUE", issue), ("REVIEW_MODE", "self"),
             ("REVIEW_CYCLE", review_cycle), ("ROUTE_CYCLE", 1), ("MARKER_CYCLE", marker_cycle),
             ("RESOLUTION_CYCLE", resolution_cycle))
    return "".join(f"{k}={v}\n" for k, v in pairs)


def _word(x):
    """A heading field: one line, no spaces, never empty."""
    text = "".join(ftext._neutralise(ftext._one_line(x)).split()) if isinstance(x, str) else ""
    return text or "unknown"


def render_pr_feedback(pr, head, title, body, items):
    """in/pr-feedback.md: the header, the PR title and body, then one block
    per item (references/flow-factory.md, in/pr-feedback.md). items are
    dicts {kind, id, login, at, text} and, for inline, {path, line}; every
    text is quoted with the engine's untrusted fence, prefix UNTRUSTED_PR."""
    out = [f"<!-- factory-pr-feedback pr={pr} head={head} -->"]
    out += ftext._fence("TITLE", ["> " + ftext._neutralise(ftext._one_line(title or ""))], prefix="UNTRUSTED_PR")
    out += ftext._fence("BODY", ftext._quote(body or ""), prefix="UNTRUSTED_PR")
    for it in items:
        out.append(f"### {it['kind']} {it['id']} by @{_word(it['login'])} at {_word(it['at'])}")
        if it["kind"] == "inline" and isinstance(it.get("path"), str) and _pos_int(it.get("line")):
            out.append(f"path: {ftext._neutralise(ftext._one_line(it['path']))} line: {it['line']}")
        out += ftext._fence(f"ITEM id={it['id']}", ftext._quote(it["text"]), prefix="UNTRUSTED_PR")
    return "\n".join(out) + "\n"


def _reply_ids(paths, job):
    """The comment ids of the job's sent pr_reply items: the effect of the
    write_recorded line of each item the outbox check accepts as sent."""
    jdir = jobs.job_dir(paths, job["issue"])
    outbox = os.path.join(jdir, "outbox")
    if not os.path.isdir(outbox):
        return set()
    out = set()
    for _, _, item in fgithub._job_items(outbox, job["key"]):
        if not isinstance(item, dict) or item.get("kind") != "pr_reply" or not isinstance(item.get("id"), str):
            continue
        if fgithub.sent_item(jdir, item["id"], job["key"]) is None:
            continue
        effect = fgithub._history(os.path.join(jdir, "events.jsonl"), item["id"])["effect"]
        cid = effect.get("comment_id") if isinstance(effect, dict) else None
        if _pos_int(cid):
            out.add(cid)
    return out


def pr_feedback_text(paths, job, gh_real, repo, trust):
    """in/pr-feedback.md for the job's PR (design-step F-07): the title and
    body, then every review, inline comment and conversation comment, every
    page, whose author_association is on trust["list"] or that the engine
    posted, matched per endpoint (a review by a review entry of the ledger,
    a conversation comment by a resolution entry, an inline comment by a
    sent pr_reply's comment_id). Returns (text, the ids of the listed
    inline comments that are not replies). A list item that is not an
    object is skipped. Refused review_context_no_pr with no PR or head;
    fgithub.ReadFailed when a read fails or gets no answer."""
    _need_pr(job)
    pr, cwd = job["pr"], paths.main
    pull = fgithub._read(gh_real, ["api", f"repos/{repo}/pulls/{pr}"], cwd)
    if not isinstance(pull, dict):
        raise fgithub.ReadFailed("the pull request is not an object")
    t, lists = {"n": pr, "repo": repo}, {}
    entries = ledger_entries(paths, job)
    engine = {"pr_review": {e.get("id") for e in entries if e.get("kind") == "review"},
              "pr_comment": {e.get("id") for e in entries if e.get("kind") == "resolution"},
              "pr_reply": _reply_ids(paths, job)}
    trusted = [x for x in (trust or {}).get("list") or [] if isinstance(x, str)]
    items, inline_ids = [], []
    for kind, label, at in (("pr_review", "review", "submitted_at"), ("pr_reply", "inline", "created_at"),
                            ("pr_comment", "conversation", "created_at")):
        for x in fgithub._list_items(gh_real, kind, t, cwd, lists):
            xid = x.get("id")
            if not _pos_int(xid):
                continue
            assoc = x.get("author_association")
            if not ((isinstance(assoc, str) and assoc in trusted) or xid in engine[kind]):
                continue
            user = x.get("user")
            body = x.get("body")
            line = x.get("line") if _pos_int(x.get("line")) else x.get("original_line")
            items.append({"kind": label, "id": xid, "login": user.get("login") if isinstance(user, dict) else None,
                          "at": x.get(at), "text": body if isinstance(body, str) else "",
                          "path": x.get("path"), "line": line})
            if label == "inline" and x.get("in_reply_to_id") is None:
                inline_ids.append(xid)
    text = render_pr_feedback(pr, job["head_sha"], pull.get("title") if isinstance(pull.get("title"), str) else "",
                              pull.get("body") if isinstance(pull.get("body"), str) else "", items)
    return text, inline_ids


def feedback_ids_text(ids):
    """The canonical bytes of J/round-<k>/feedback-<directive id>.json:
    {"inline": [<id>, ...]} in ledger_text's form."""
    return ledger_text({"inline": list(ids)})
