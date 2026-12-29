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
                                      StageFails marker_body_invalid or
                                      marker_too_large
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
  ledger_append(paths, job, round, entry)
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


def marker_rest(worker_text, cycle_line):
    """The bytes of a marker body after line 1: the worker's text with its
    cycle marker taken out and the ledger tokens broken, cleaned by
    clean_post within what the cycle line leaves, LF, then the canonical
    cycle line as engine text. StageFails marker_too_large, before
    clean_post runs, when the cycle line leaves no room."""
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
    tokens broken, cleaned by clean_post. A reply has no cycle line."""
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


def _kind_agreement(kind, items, latest, recorded, trust):
    out = {"agree": False, "reason": None, "id": None, "login": None, "association": None}
    if any(not isinstance(it, dict) or not isinstance(it.get("body"), str) for it in items):
        out["reason"] = "unparseable"
        return out
    trusted = [it for it in items if isinstance(it.get("author_association"), str)
               and it["author_association"] in trust and is_marker(it["body"], kind)]
    last = trusted[-1] if trusted else None
    if last is None:
        if latest is None:
            out["agree"] = True
        else:
            out.update(reason="missing", id=latest.get("id"))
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
    rdir = os.path.join(jobs.job_dir(paths, job["issue"]), f"round-{round}")
    path = os.path.join(rdir, LEDGER)
    entries = _read_ledger(path) + [entry]
    errors = schema.validate(entries, LEDGER_SCHEMA)
    if errors:
        raise ff.Refused(f"ledger_invalid {errors[0]}")
    jobs._ensure(paths, rdir)
    jatomic._atomic_write(path, ledger_text(entries))
    return entries
