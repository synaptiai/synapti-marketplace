"""The factory engine's GitHub writes (plan 1b, B6; design stages L7-L17,
person_channels L42, interactive_executor L8).

Every write the engine makes follows four steps: look first (for the
engine's marker, or for the effect itself), record the intent, resolve its
tier keys, and run it with the real gh. An intent is an outbox item,
J/outbox/<id>.json (schemas/v1/factory-outbox.schema.json), plus an
intent_recorded line in J/events.jsonl written before the item and before
anything runs. The line holds the sha256 and the item's job, row,
state_at_write, ref, kind, blocking and key; every later check compares the
item with the line, never with the item's own sha256 field, so an edit to
the item or its body file after it was recorded is refused with
INTENT_CHANGED (with field=<name> when a field differs). The body that is
hashed is the file the argv's -F body=@ names; since the argv is hashed too,
only the J/outbox/<id>.body.md the record wrote can match, and body_file
must name that file. The bytes hashed are the bytes posted: gh reads them
on its standard input (-F body=@- at run time), never the file again.

The events file, not the item, says what has happened to an intent. Each
line is appended before the item is saved, so a process that dies between
the two leaves a line the next pass acts on. A write_recorded line means it
was sent, wherever it stands: an item it names is never run again and is
saved as sent whatever its status says, and an item that says sent with no
such line is refused (field=status). An intent_dropped line means it was
dropped, and an unsent item whose status says otherwise is refused
(field=status). An intent_confirmed line (a person confirmed the
notice) and an intent_pending_confirm line (the drain made the notice wait
for a confirm) count only after the last intent_recorded line for the id
and for the same job, and only for a notice; the drain decides from them,
not from the status, and an item that says pending_confirm or confirmed
with no such line is refused. The dedupe in record_job_intent reads the
intent_recorded lines too.

The literals are fixed forms (see the literal_* builders): gh api calls for
comments, labels and the PR close, and gh issue edit for the assignment and
the in-progress label together (assign_label). A comment's body is stored in
J/outbox/<id>.body.md, cleaned with clean_post and with the engine marker
<!-- FLOW_FACTORY job=<job key> event=<id> --> as its first line, and the
literal ends with -F body=@<that file's absolute path> (design stages L13).
A body is model text unless the caller passes an EngineText: clean_post
escapes every backtick of any other str, so a caller that forgets to mark
or escape cannot leave a model backtick that GitHub pairs with a mention's
fence.
record_job_intent adds the marker and that argument itself, since both need
the id it makes. The pull request writes pr_create (a draft) and pr_edit
(the body only) store their body the same way, assembled by pr_body, and
are recorded with no ref (design-step E-15). The marker kinds pr_review,
pr_comment and pr_reply (#359 design-step F-11) act on the job's PR: the
review marker, the resolution marker and a reply to an inline comment.
record_job_intent builds their body from the rest its caller passes, and
their items and intent_recorded lines also hold directive and marker. Like
the PR kinds they run only inline or on row 41's release, never in the
drain; their look-first adopts a post of the same kind, directive and
marker only when its bytes after line 1 are this body's.

API:
  intent_digest(argv, body: bytes) -> hex
  marker(job_key, intent_id) -> the marker line
  EngineText(str): a body the engine composed, whose backticks clean_post
      keeps; any other str has every backtick escaped
  clean_post(text, limit=60000) -> EngineText
  escape_ticks(text) -> text (model text, before it goes into an EngineText)
  literal_comment(repo, n), literal_label_add(repo, n, label),
  literal_label_remove(repo, n, label),
  literal_assign_label(repo, n, login, label), literal_pr_close(repo, pr),
  literal_pr_create(repo, head, base, title), literal_pr_edit(repo, pr),
  literal_pr_review(repo, pr), literal_pr_comment(repo, pr),
  literal_pr_reply(repo, pr, comment_id)
      -> argv (the body argument of a comment, a PR write or a marker
      write is added when it is recorded, as the last two elements)
  pr_body(job, id, text, *, repo) -> the PR body: the marker, the worker's
      body cleaned with clean_pr_text (bin/_flow_factory_pr_text.py, where
      the comment cleaning rules also live) and never cut, the fixed
      sentence; StageFails("pr_md_invalid too_large") over 65,536
      characters
  record_job_intent(paths, job, row, kind, argv, body, key, blocking, ref=None,
                    state=None, *, repo, directive=None, marker_kind=None,
                    rest=None) -> id, or None for a pr_close on a job
                    with no PR; repo is the pass's repository; the last
                    three for a marker kind only
  record_probe_intent(folder, n, argv, body) -> "probe-p9-<n>"
  drain(paths, job, gh_real, tiers, login, enough=None) -> [status line]
  run_literal(paths, job, id, gh_real, login, tiers=None, lines=None,
              answer=None, lists=None) -> effect
  run_recorded(paths, job, id, gh_real, login, tiers=None, lines=None,
               answer=None, lists=None) -> effect
      (run_literal with no pending-intent check: the inline PR or marker
      write; answer gets a marker's body and author_association)
  drop_intent(paths, job, id) -> None (the item becomes dropped)
  lookup(gh_real, job, id, login, paths=None) -> effect or None
  check_item(events_path, item) -> None or IntentChanged
  sent_item(job_dir, id, job_key) -> the item, when a write_recorded line
      names it and check_item accepts it; else None
  IntentNotPending, IntentChanged (both jobs.Refused, with .line), ReadFailed

record_job_intent, drain, run_literal and drop_intent need the job's lock (the caller
holds it); record_probe_intent takes no lock. An effect is one of
{comment_id}, {review_id}, {label}, {pr} or {pr, head}: the label for
label_add, label_remove and assign_label, the PR number for pr_close, the
PR number and its head commit for pr_create and pr_edit (design-step E-15),
the review's id for pr_review and the comment's for pr_comment and pr_reply
(design-step F-11).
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
import stat
import subprocess
from urllib.parse import quote, unquote

import _flow_factory as ff
import _flow_factory_jobs as jobs
import _flow_factory_schema as schema
from _flow_factory import Refused, StageFails
from _flow_factory_pr_text import (_MENTION, _MENTION_AT, _TICKS, _code, _fences, _mentions,  # noqa: F401
                                   _odd_backslashes, break_markers, clean_pr_text, escape_ticks,
                                   fence_commands)
from _journal_atomic import JournalAtomicError, _atomic_write

OUTBOX_SCHEMA = os.path.join(ff.PLUGIN_ROOT, "schemas", "v1", "factory-outbox.schema.json")
KINDS = ("comment", "label_add", "label_remove", "assign_label", "pr_close", "pr_create", "pr_edit",
         "pr_review", "pr_comment", "pr_reply")
# The kinds whose literal ends in -F body=@<J/outbox/<id>.body.md>, posted
# from standard input; the PR kinds and the marker kinds are also the ones a
# 4xx answer fails the stage for (run_recorded).
BODY_KINDS = ("comment", "pr_create", "pr_edit", "pr_review", "pr_comment", "pr_reply")
PR_KINDS = ("pr_create", "pr_edit")
# The marker kinds (design-step F-11), each acting on the job's PR: the
# review marker (a PR review), the resolution marker (a PR conversation
# comment) and a reply to an inline comment. Like the PR kinds they run only
# where they are recorded (stage_writes) or released (row 41), never in the
# drain.
MARKER_KINDS = ("pr_review", "pr_comment", "pr_reply")
# The item's marker field for each marker kind.
MARKER_OF = {"pr_review": "review", "pr_comment": "resolution", "pr_reply": "reply"}
# GitHub's body limit, in characters (inferred from GitHub's documentation,
# not checked; design-step E-15 "Size").
PR_BODY_MAX = 65536
# The last part of every engine PR body (design gate_and_commit_binding item
# 5, stages item 12; design-step E-15).
PR_SENTENCE = ("The only check this branch could not change is the base-branch gate command list "
               "(`gate.commands`); every other check, including this job's acceptance evidence, was "
               "written by the job's own worker.")
TIER_KEYS = ("push", "prCreate", "issueAssign", "issueCreate", "issueUpdate", "merge", "release")
# The terminal states of references/factory-transitions.json.
TERMINAL = jobs.TERMINAL_STATES
# The probe intent's marker names the probes' job key (_flow_factory.py
# PROBE_JOB_MARKER).
PROBE_JOB = "issue-0-j1"
POST_LIMIT = 60000
CRUMB = os.path.join(ff.PLUGIN_ROOT, "bin", "flow-tier-crumb.sh")
# Per gh call, as Pass.gh bounds its own calls.
GH_TIMEOUT = 15
# The item fields the intent_recorded line holds besides the hash; the drain,
# run_literal and lookup act on none of them until they equal the line's.
# directive and marker (1f, design-step F-11) are null for every kind but
# the marker kinds, and a line or item written before 1f has neither key:
# _checked reads an absent one as null on both sides.
RECORD_FIELDS = ("job", "row", "state_at_write", "ref", "kind", "blocking", "key", "directive", "marker")
NULLABLE_FIELDS = ("directive", "marker")

_ROW = re.compile(r"^[0-9]+[a-z]*\Z")
_REPO = r"[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+"
_ISSUE_PATH = re.compile(r"^repos/(" + _REPO + r")/issues/([1-9][0-9]*)/(comments|labels)\Z")
_LABEL_PATH = re.compile(r"^repos/(" + _REPO + r")/issues/([1-9][0-9]*)/labels/([^/\s]+)\Z")
_PULL_PATH = re.compile(r"^repos/(" + _REPO + r")/pulls/([1-9][0-9]*)\Z")
_PULLS_PATH = re.compile(r"^repos/(" + _REPO + r")/pulls\Z")
_REVIEWS_PATH = re.compile(r"^repos/(" + _REPO + r")/pulls/([1-9][0-9]*)/reviews\Z")
_REPLY_PATH = re.compile(r"^repos/(" + _REPO + r")/pulls/([1-9][0-9]*)/comments/([1-9][0-9]*)/replies\Z")
_MARKER = re.compile(r"<!-- FLOW_FACTORY job=(\S+) event=(\S+) -->\Z")
_HEX = re.compile(r"[0-9a-f]{40}(?:[0-9a-f]{24})?\Z")
# gh's error line for an answer GitHub gave: "... (HTTP <status>)".
_HTTP_STATUS = re.compile(r"\(HTTP ([0-9]{3})\)")
# GitHub answers some rate limits with 403 and one of the messages "API rate
# limit exceeded ..." or "You have exceeded a secondary rate limit ...",
# which gh prints beside the status (inferred, not checked against GitHub).
_RATE_LIMIT = re.compile(r"rate limit", re.IGNORECASE)


class IntentNotPending(Refused):
    """run_literal of an id that is not the job's pending intent (R68)."""

    def __init__(self, iid, pending):
        self.line = f"INTENT_NOT_PENDING={iid} pending={pending or 'none'}"
        super().__init__(f"intent_not_pending {iid} pending={pending or 'none'}")


class IntentChanged(Refused):
    """The item is not the one recorded: its hash differs, or, with field,
    that field differs from the intent_recorded line (or the item says
    confirmed with no intent_confirmed line, field status)."""

    def __init__(self, iid, recorded, current, field=None):
        tail = f" recorded={recorded or 'none'} current={current or 'none'}" + (f" field={field}" if field else "")
        self.line = f"INTENT_CHANGED={iid}{tail}"
        super().__init__(f"intent_changed {iid}{tail}")


class ReadFailed(Exception):
    """A look-first read that did not answer: never the same as not found."""


# hashes, markers and cleaning ------------------------------------------------
def intent_digest(argv, body):
    """sha256 over the argv elements, each followed by a NUL byte, and then
    the body bytes (b"" for a write with no body) (plan 2.2)."""
    data = b"\0".join(a.encode("utf-8") for a in argv) + b"\0" + (body or b"")
    return hashlib.sha256(data).hexdigest()


def marker(job_key, iid):
    return f"<!-- FLOW_FACTORY job={job_key} event={iid} -->"


def _line1(text):
    """Line 1 split at LF only, one trailing CR removed (as the text module
    reads a comment's first line)."""
    line = text.split("\n", 1)[0] if isinstance(text, str) else ""
    return line[:-1] if line.endswith("\r") else line


class EngineText(str):
    """Text the engine composed itself (a filled template, a status note),
    whose backticks are its own code spans. clean_post keeps the backticks
    of an EngineText and escapes every backtick of any other str, so a body
    is treated as model text unless the engine marks it. A model value put
    into an EngineText must be escaped (escape_ticks) by whoever puts it
    there. An operation that builds new text from an EngineText (joining,
    +, slicing, replace, strip, formatting with values, a JSON round trip)
    gives a plain str, which clean_post then escapes: losing the mark can
    only escape too much, never too little. Only operations that return the
    same content unchanged (format() with no fields, copy) keep the mark."""
    __slots__ = ()


# An @ and the login, team or underscore characters after it, up to the end
# of the text, not right after a word character.
_TAIL_AT = re.compile(r"(?<![A-Za-z0-9_])@[A-Za-z0-9_./-]*\Z")


def _cap(text, limit):
    """text cut to limit characters. The cut is moved to before a mention
    fence it would fall inside, so no fence is left open, and then to before
    an @ whose word runs up to the cut: a word that was not a mention, such
    as @octocat_ or a login longer than GitHub allows, can be one once its
    end is cut off."""
    if len(text) <= limit:
        return text
    cut = limit
    for pairs in _fences(text).values():
        for a, b in pairs:
            if a < cut < b:
                cut = a
    m = _TAIL_AT.search(text, 0, cut)
    if m:
        cut = m.start()
    return text[:cut]


def clean_post(text, limit=POST_LIMIT):
    """text made safe to post (design trust_and_untrusted_text L59): every
    backtick escaped (escape_ticks) unless text is an EngineText, so a plain
    str is model text by default; then CRLF and CR made LF, every '<!--'
    broken up, every line whose stripped form starts with /flow-factory put
    in a code span, every @mention put in a code span (see _mentions), then
    cut to limit characters (60,000 by default; a caller that puts a marker
    line first passes what is left) without cutting through a mention's
    fence. Escaping comes first, so the cap holds for the escaped text. The
    result is an EngineText, since its backticks are now the engine's
    (mention fences and command-line spans) or escaped, so cleaning cleaned
    text changes nothing. The caller's marker goes before it, never through
    it."""
    t = text if isinstance(text, EngineText) else escape_ticks(text)
    t = t.replace("\r\n", "\n").replace("\r", "\n")
    t = fence_commands(break_markers(t))
    return EngineText(_cap(_mentions(t), limit))


def _issue_of(job_key):
    m = re.fullmatch(r"issue-([1-9][0-9]*)-j[1-9][0-9]*", job_key or "")
    _need(m, f"job {job_key!r}")
    return int(m.group(1))


def pr_body(job, iid, text, *, repo):
    """The body of the job's pull request write iid (design-step E-15,
    spec.md "PR body bytes"): the engine marker naming iid, a blank line,
    the worker's body (out/pr.md line 4 onward) cleaned with clean_pr_text
    for the job's issue in repo and never cut, a blank line, and
    PR_SENTENCE. Over PR_BODY_MAX characters raises
    StageFails("pr_md_invalid too_large"), so nothing is recorded or sent."""
    _need(isinstance(text, str), "a pull request write needs its text")
    key = job.get("key")
    body = (marker(key, iid) + "\n\n" + clean_pr_text(text, _issue_of(key), repo)
            + "\n\n" + PR_SENTENCE)
    if len(body) > PR_BODY_MAX:
        raise StageFails("pr_md_invalid too_large")
    return body


# literals --------------------------------------------------------------------
def _need(cond, what):
    if not cond:
        raise ValueError(what)


def _repo_n(repo, n):
    _need(isinstance(repo, str) and re.fullmatch(_REPO, repo), f"repository {repo!r}")
    _need(isinstance(n, int) and not isinstance(n, bool) and n > 0, f"number {n!r}")


def _label_ok(label):
    _need(isinstance(label, str) and label and "," not in label and "\n" not in label, f"label {label!r}")


def literal_comment(repo, n):
    _repo_n(repo, n)
    return ["gh", "api", "--method", "POST", f"repos/{repo}/issues/{n}/comments"]


def literal_label_add(repo, n, label):
    _repo_n(repo, n)
    _label_ok(label)
    return ["gh", "api", "--method", "POST", f"repos/{repo}/issues/{n}/labels", "-f", f"labels[]={label}"]


def literal_label_remove(repo, n, label):
    _repo_n(repo, n)
    _label_ok(label)
    return ["gh", "api", "--method", "DELETE", f"repos/{repo}/issues/{n}/labels/{quote(label, safe='')}"]


def literal_assign_label(repo, n, login, label):
    _repo_n(repo, n)
    _label_ok(label)
    _need(isinstance(login, str) and re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9-]*(\[bot\])?", login), f"login {login!r}")
    return ["gh", "issue", "edit", str(n), "--repo", repo, "--add-assignee", login, "--add-label", label]


def literal_pr_close(repo, pr):
    _repo_n(repo, pr)
    return ["gh", "api", "--method", "PATCH", f"repos/{repo}/pulls/{pr}", "-f", "state=closed"]


def _one_line(value, what):
    _need(isinstance(value, str) and value.strip() and not re.search(r"[\x00-\x1f\x7f]", value),
          f"{what} {value!r}")


def literal_pr_create(repo, head, base, title):
    """The draft PR create; title is already cleaned (clean_pr_text). The
    body pair is added when the intent is recorded, as the last two
    elements, so -F draft=true stays before it (design-step E-15)."""
    _need(isinstance(repo, str) and re.fullmatch(_REPO, repo), f"repository {repo!r}")
    _one_line(head, "head")
    _one_line(base, "base")
    _one_line(title, "title")
    return ["gh", "api", "--method", "POST", f"repos/{repo}/pulls", "-f", f"head={head}", "-f", f"base={base}",
            "-f", f"title={title}", "-F", "draft=true"]


def literal_pr_edit(repo, pr):
    """The body edit of the job's PR; the body pair is added when the
    intent is recorded."""
    _repo_n(repo, pr)
    return ["gh", "api", "--method", "PATCH", f"repos/{repo}/pulls/{pr}"]


def literal_pr_review(repo, pr):
    """The review marker on the job's PR: a COMMENT review, whose answer
    names its id (gh pr review --comment prints none; design-step F-11). The
    body pair is added when the intent is recorded, as the last two
    elements, so -f event=COMMENT stays before it."""
    _repo_n(repo, pr)
    return ["gh", "api", "--method", "POST", f"repos/{repo}/pulls/{pr}/reviews", "-f", "event=COMMENT"]


def literal_pr_comment(repo, pr):
    """The resolution marker: a conversation comment on the job's PR (a
    kind of its own, so comment keeps acting only on the job's issue)."""
    _repo_n(repo, pr)
    return ["gh", "api", "--method", "POST", f"repos/{repo}/issues/{pr}/comments"]


def literal_pr_reply(repo, pr, comment_id):
    """A reply to the inline comment comment_id of the job's PR."""
    _repo_n(repo, pr)
    _need(isinstance(comment_id, int) and not isinstance(comment_id, bool) and comment_id > 0,
          f"comment id {comment_id!r}")
    return ["gh", "api", "--method", "POST", f"repos/{repo}/pulls/{pr}/comments/{comment_id}/replies"]


def _target(kind, argv):
    """What the literal acts on, from its exact form: {repo, n} plus label,
    login or the body path; ValueError for any other form."""
    _need(isinstance(argv, list) and all(isinstance(a, str) for a in argv) and argv[:1] == ["gh"],
          f"literal {argv!r}")
    if kind == "assign_label":
        _need(len(argv) == 10 and argv[1:3] == ["issue", "edit"] and argv[4] == "--repo"
              and argv[6] == "--add-assignee" and argv[8] == "--add-label", f"literal {argv!r}")
        _need(re.fullmatch(r"[1-9][0-9]*", argv[3]) and re.fullmatch(_REPO, argv[5]), f"literal {argv!r}")
        return {"repo": argv[5], "n": int(argv[3]), "login": argv[7], "label": argv[9]}
    _need(argv[1:3] == ["api", "--method"] and len(argv) >= 5, f"literal {argv!r}")
    method, path, rest = argv[3], argv[4], argv[5:]
    if kind in ("comment", "pr_comment"):
        m = _ISSUE_PATH.match(path)
        _need(method == "POST" and m and m.group(3) == "comments" and len(rest) == 2 and rest[0] == "-F"
              and rest[1].startswith("body=@"), f"literal {argv!r}")
        return {"repo": m.group(1), "n": int(m.group(2)), "body": rest[1][len("body=@"):]}
    if kind == "pr_review":
        m = _REVIEWS_PATH.match(path)
        _need(method == "POST" and m and rest[:3] == ["-f", "event=COMMENT", "-F"] and len(rest) == 4
              and rest[3].startswith("body=@"), f"literal {argv!r}")
        return {"repo": m.group(1), "n": int(m.group(2)), "body": rest[3][len("body=@"):]}
    if kind == "pr_reply":
        m = _REPLY_PATH.match(path)
        _need(method == "POST" and m and len(rest) == 2 and rest[0] == "-F" and rest[1].startswith("body=@"),
              f"literal {argv!r}")
        return {"repo": m.group(1), "n": int(m.group(2)), "comment": int(m.group(3)),
                "body": rest[1][len("body=@"):]}
    if kind == "label_add":
        m = _ISSUE_PATH.match(path)
        _need(method == "POST" and m and m.group(3) == "labels" and len(rest) == 2 and rest[0] == "-f"
              and rest[1].startswith("labels[]="), f"literal {argv!r}")
        return {"repo": m.group(1), "n": int(m.group(2)), "label": rest[1][len("labels[]="):]}
    if kind == "label_remove":
        m = _LABEL_PATH.match(path)
        _need(method == "DELETE" and m and not rest, f"literal {argv!r}")
        return {"repo": m.group(1), "n": int(m.group(2)), "label": unquote(m.group(3))}
    if kind == "pr_close":
        m = _PULL_PATH.match(path)
        _need(method == "PATCH" and m and rest == ["-f", "state=closed"], f"literal {argv!r}")
        return {"repo": m.group(1), "n": int(m.group(2))}
    if kind == "pr_create":
        m = _PULLS_PATH.match(path)
        _need(method == "POST" and m and len(rest) == 10 and rest[0::2] == ["-f", "-f", "-f", "-F", "-F"]
              and rest[1].startswith("head=") and rest[3].startswith("base=") and rest[5].startswith("title=")
              and rest[7] == "draft=true" and rest[9].startswith("body=@"), f"literal {argv!r}")
        return {"repo": m.group(1), "n": None, "head": rest[1][len("head="):], "base": rest[3][len("base="):],
                "title": rest[5][len("title="):], "body": rest[9][len("body=@"):]}
    if kind == "pr_edit":
        m = _PULL_PATH.match(path)
        _need(method == "PATCH" and m and len(rest) == 2 and rest[0] == "-F" and rest[1].startswith("body=@"),
              f"literal {argv!r}")
        return {"repo": m.group(1), "n": int(m.group(2)), "body": rest[1][len("body=@"):]}
    raise ValueError(f"kind {kind!r}")


# outbox files ----------------------------------------------------------------
def _unwritable(path, e):
    return Refused(f"outbox_unwritable {path}: {' '.join(str(e).split())}")


def _item_name(job_key):
    return re.compile("^" + re.escape(job_key) + r"-[0-9a-z]+-([0-9]+)\.json$")


def _read_json(path):
    try:
        if os.path.islink(path):
            return None
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
    except (OSError, ValueError, UnicodeDecodeError):
        return None
    return data if isinstance(data, dict) else None


def _job_items(outbox, job_key):
    """[(k, path, item or None)] of the job's items, by k. Body files and
    other jobs' items are left out by their names."""
    name = _item_name(job_key)
    out = []
    for f in os.listdir(outbox):
        m = name.match(f)
        if m:
            path = os.path.join(outbox, f)
            out.append((int(m.group(1)), path, _read_json(path)))
    return sorted(out, key=lambda x: x[0])


def _save(path, item):
    errors = schema.validate(item, OUTBOX_SCHEMA)
    if errors:
        raise Refused(f"outbox_item_invalid {item.get('id')}: {errors[0]}")
    try:
        _atomic_write(path, json.dumps(item, indent=1, sort_keys=True) + "\n")
    except JournalAtomicError as e:
        raise _unwritable(path, e)


def _write_intent(outbox, events_path, iid, mark, fields, argv, body, append, number=None, repo=None, pr=None):
    """Write the body file, the intent_recorded line and the item, in that
    order, so a process that dies part way leaves a record with no item
    (which nothing reads, and the same write is recorded again) and never an
    item with no record (which would stop the same write being recorded
    again and could never run). A failure removes the body file and raises
    outbox_unwritable naming the file that could not be written. With a
    number, the literal must act on that issue or pull request number, and
    with a repo, in that repository (ignoring case); with pr, a dict of
    literal fields (head, base), each must equal the literal's. A comment's
    body goes to clean_post as the caller passed it, so an EngineText keeps
    its mark; a pull request write's body is already assembled (pr_body),
    and so is a marker kind's (record_job_intent: the marker, LF, the rest
    its caller passed), its line 1 this intent's marker. Each of those kinds
    gets the body pair -F body=@<body file> as the literal's last two
    elements. A field of RECORD_FIELDS that fields lacks is written as null
    on the line (the P9 probe intent has no directive or marker)."""
    text, body_bytes, body_file, body_path = None, b"", None, None
    if fields["kind"] == "comment":
        _need(isinstance(body, str), "a comment needs its text")
        text = mark + "\n" + clean_post(body, POST_LIMIT - len(mark) - 1)
    elif fields["kind"] in PR_KINDS + MARKER_KINDS:
        _need(isinstance(body, str) and body.startswith(mark + "\n"),
              f"a {fields['kind']} write needs its assembled body")
        text = body
    if text is not None:
        body_bytes = text.encode("utf-8")
        body_file = iid + ".body.md"
        body_path = os.path.join(outbox, body_file)
        argv = list(argv) + ["-F", "body=@" + body_path]
    else:
        _need(body is None, f"a {fields['kind']} write has no body")
    t = _target(fields["kind"], argv)
    _need(number is None or t["n"] == number, f"literal for #{t['n']}, not the job's #{number}")
    _need(repo is None or t["repo"].lower() == repo.lower(), f"literal for {t['repo']}, not {repo}")
    for k, v in (pr or {}).items():
        _need(t.get(k) == v, f"literal {k} {t.get(k)!r}, not the job's {v!r}")
    sha = intent_digest(argv, body_bytes)
    item = dict(fields, id=iid, argv=list(argv), body_file=body_file, sha256=sha, status="recorded", effect=None)
    errors = schema.validate(item, OUTBOX_SCHEMA)
    _need(not errors, f"outbox item {errors[:1]}")
    item_path = os.path.join(outbox, iid + ".json")
    made, where = [], outbox
    try:
        if text is not None:
            where = body_path
            _atomic_write(body_path, text)
            made.append(body_path)
        where = events_path
        line = {"type": "intent_recorded", "job": fields["job"], "time": ff.utc_now(), "id": iid, "sha256": sha}
        line.update({f: fields.get(f) for f in RECORD_FIELDS if f != "job"})
        append(line)
        where = item_path
        _atomic_write(item_path, json.dumps(item, indent=1, sort_keys=True) + "\n", exclusive=True)
        return item
    except (OSError, JournalAtomicError, Refused) as e:
        for p in made:
            try:
                os.remove(p)
            except OSError:
                pass
        raise _unwritable(where, e)


def _check_fields(kind, key, blocking, ref):
    _need(kind in KINDS, f"kind {kind!r}")
    _need(isinstance(key, list) and key and all(k in TIER_KEYS for k in key) and len(set(key)) == len(key),
          f"key {key!r}")
    _need(isinstance(blocking, bool), "blocking")
    _need(ref is None or (isinstance(ref, int) and not isinstance(ref, bool) and ref > 0), f"ref {ref!r}")


def record_job_intent(paths, job, row, kind, argv, body, key, blocking, ref=None, state=None, *, repo,
                      directive=None, marker_kind=None, rest=None):
    """Record one write of the job and return its intent id (plan 2.2): k is
    1 + the larger of job.json write_seq and the largest k of the job's items
    in J/outbox, and job["write_seq"] is set to it (the caller writes
    job.json). row is the row id, or "note" (or None) for a write no row
    makes; state is the state the write belongs to (default the job's).
    With a ref, an intent_recorded line of the job with the same kind, row
    and ref whose item file is still in J/outbox is found and its id
    returned, recording nothing (the line, not the item, which can be
    edited). The literal must act on the job's issue, or for a pr_close on
    the job's pr, in repo (the pass's repository, owner/name, compared
    ignoring case as GitHub does), else ValueError. A pr_close on a job with
    no PR records nothing and returns None. A pr_create or pr_edit first
    drops the job's earlier PR writes that never ran (_drop_pr_leftovers).
    A marker kind (pr_review, pr_comment, pr_reply; design-step F-11) acts
    on the job's PR, with no ref and body None: it takes directive (the
    result's directive id), marker_kind (review, resolution or reply, the
    one MARKER_OF names for the kind; the item's field is marker) and rest,
    the body after line 1 (str, or UTF-8 bytes), and builds the body as
    marker(job key, id), LF, rest once it has the id, so no caller predicts
    the id; it first drops the job's earlier items of the same kind,
    directive and marker (and, for pr_reply, the same comment id) that
    never ran (_drop_marker_leftovers). Every other kind takes none of the
    three. Raises Refused("outbox_unwritable ...") for
    any failure to write, the job lock not held included."""
    _check_fields(kind, key, blocking, ref)
    # A ref lookup returns a dropped item too, which run_literal then refuses
    # on every pass, so the PR writes are recorded with no ref (E-15).
    _need(kind not in PR_KINDS + MARKER_KINDS or ref is None, f"a {kind} is recorded with no ref")
    _need(isinstance(repo, str) and re.fullmatch(_REPO, repo), f"repository {repo!r}")
    n, job_key = job.get("issue"), job.get("key")
    _need(isinstance(job_key, str) and re.fullmatch(r"issue-[1-9][0-9]*-j[1-9][0-9]*", job_key)
          and job_key.startswith(f"issue-{n}-"), f"job {job_key!r}")
    word = "note" if row in (None, "note") else row
    _need(word == "note" or (isinstance(word, str) and _ROW.match(word)), f"row {row!r}")
    item_row = None if word == "note" else word
    reply_to = None
    if kind in MARKER_KINDS:
        _need(body is None, f"a {kind} takes its text as rest, not body")
        if isinstance(rest, bytes):
            rest = rest.decode("utf-8")
        _need(isinstance(rest, str), f"a {kind} needs its rest")
        _need(marker_kind == MARKER_OF[kind], f"marker {marker_kind!r} for a {kind}")
        _need(isinstance(directive, str) and directive.startswith(job_key + "-"), f"directive {directive!r}")
        if kind == "pr_reply":
            # The body pair is not there yet; _target needs one to read the form.
            reply_to = _target(kind, list(argv) + ["-F", "body=@"])["comment"]
    else:
        _need(directive is None and marker_kind is None and rest is None,
              f"a {kind} takes no directive, marker or rest")
    number, pr_fields = n, None
    if kind in ("pr_close", "pr_edit") + MARKER_KINDS:
        pr = job.get("pr")
        if not isinstance(pr, int) or isinstance(pr, bool) or pr < 1:
            _need(kind == "pr_close", f"a {kind} needs the job's PR")
            return None
        number = pr
    elif kind == "pr_create":
        # No number yet; the literal must name the job's branch and base.
        number, pr_fields = None, {"head": job.get("branch"), "base": job.get("base")}
    jdir = jobs.job_dir(paths, n)
    events_path = os.path.join(jdir, "events.jsonl")
    outbox = os.path.join(jdir, "outbox")
    try:
        jobs._need_job_lock(n)
    except Refused as e:
        raise _unwritable(os.path.join(jdir, "events.jsonl"), e)
    try:
        jobs._ensure(paths, outbox)
        found = _job_items(outbox, job_key)
    except (Refused, OSError) as e:
        raise _unwritable(outbox, e)
    if ref is not None:
        for d in _records(events_path).values():
            if d.get("job") == job_key and d.get("kind") == kind and d.get("row") == item_row \
                    and d.get("ref") == ref and os.path.lexists(os.path.join(outbox, f"{d['id']}.json")):
                return d["id"]
    seq = job.get("write_seq")
    seq = seq if isinstance(seq, int) and not isinstance(seq, bool) and seq > 0 else 0
    k = 1 + max([seq] + [x[0] for x in found])
    iid = f"{job_key}-{word}-{k}"
    fields = {"job": job_key, "row": item_row, "state_at_write": state or job.get("state"), "ref": ref,
              "kind": kind, "blocking": blocking, "key": list(key), "directive": directive, "marker": marker_kind}
    if kind in PR_KINDS:
        # Raises StageFails("pr_md_invalid too_large") before anything is written.
        body = pr_body(job, iid, body, repo=repo)
        _drop_pr_leftovers(paths, job, events_path, found)
    elif kind in MARKER_KINDS:
        body = marker(job_key, iid) + "\n" + rest
        _drop_marker_leftovers(paths, job, events_path, found, kind, directive, marker_kind, reply_to)
    _write_intent(outbox, events_path, iid, marker(job_key, iid), fields, argv, body,
                  lambda line: jobs.append_event(paths, n, line), number=number, repo=repo, pr=pr_fields)
    job["write_seq"] = k
    return iid


def _drop_pr_leftovers(paths, job, events_path, found):
    """Before a new pull request write of the job is recorded: drop each
    pr_create or pr_edit item in J/outbox (found, _job_items' list) that
    neither ran nor was dropped, except the job's pending intent (row 41
    releases it). Such an item is one a process left when it died between
    the record and the run; the drain never runs it, so without this it
    would stay recorded for ever. Its kind is read from its intent_recorded
    line, not from the editable item. A dropped pr_create still counts for
    the adoption of its PR (_look_pr reads dropped ids too)."""
    pending = job.get("pending_intent")
    keep = pending.get("id") if isinstance(pending, dict) else None
    recs = _records(events_path)
    for _, path, _ in found:
        iid = os.path.basename(path)[:-len(".json")]
        d = recs.get(iid)
        if iid == keep or not isinstance(d, dict) or d.get("job") != job.get("key") \
                or d.get("kind") not in PR_KINDS:
            continue
        try:
            drop_intent(paths, job, iid)
        except (Refused, OSError) as e:
            raise _unwritable(events_path, e)


def _drop_marker_leftovers(paths, job, events_path, found, kind, directive, mark, reply_to):
    """Before a new marker item of the job is recorded: drop each item in
    J/outbox (found) whose intent_recorded line has the same job, kind,
    directive and marker, that neither ran nor was dropped, except the job's
    pending intent (row 41 releases it), as _drop_pr_leftovers does for the
    PR kinds (design-step F-11). For pr_reply the item must also answer the
    same inline comment (reply_to): the line does not hold the comment id,
    so it is read from the item's argv once check_item accepts the item
    (an edited item never runs anyway). The drain never runs a marker kind,
    so a leftover would otherwise stay recorded for ever; a dropped one that
    did post before its process died is still adopted by the look-first
    (_recorded_ids reads dropped ids too)."""
    pending = job.get("pending_intent")
    keep = pending.get("id") if isinstance(pending, dict) else None
    recs = _records(events_path)
    for _, path, item in found:
        iid = os.path.basename(path)[:-len(".json")]
        d = recs.get(iid)
        if iid == keep or not isinstance(d, dict) or d.get("job") != job.get("key") or d.get("kind") != kind \
                or d.get("directive") != directive or d.get("marker") != mark:
            continue
        if kind == "pr_reply":
            if not isinstance(item, dict) or item.get("id") != iid or _checked(events_path, item)[0] is not None:
                continue
            try:
                if _target(kind, item.get("argv")).get("comment") != reply_to:
                    continue
            except ValueError:
                continue
        try:
            drop_intent(paths, job, iid)
        except (Refused, OSError) as e:
            raise _unwritable(events_path, e)


def record_probe_intent(folder, n, argv, body):
    """Record the P9 probe's comment intent probe-p9-<n> in
    <folder>/outbox, with its intent_recorded line in <folder>/events.jsonl
    (no lock). An item already there, or a folder, outbox or events file
    that is a symbolic link, is refused as outbox_unwritable."""
    _need(isinstance(n, int) and not isinstance(n, bool) and n > 0, f"probe number {n!r}")
    iid = f"probe-p9-{n}"
    outbox = os.path.join(folder, "outbox")
    for path in (folder, outbox):
        try:
            if not stat.S_ISDIR(os.lstat(path).st_mode):
                raise _unwritable(path, "not a folder (a symbolic link is not followed)")
        except FileNotFoundError:
            if path == folder:
                raise _unwritable(path, "no such folder")
            try:
                os.mkdir(outbox, 0o700)
            except OSError as e:
                raise _unwritable(outbox, e)
        except OSError as e:
            raise _unwritable(path, e)
    fields = {"job": None, "row": None, "state_at_write": None, "ref": None, "kind": "comment",
              "blocking": False, "key": ["issueUpdate"]}
    events_path = os.path.join(folder, "events.jsonl")
    _write_intent(outbox, events_path, iid, marker(PROBE_JOB, iid), fields, argv, body,
                  lambda line: _append_nofollow(events_path, line))
    return iid


def _append_nofollow(path, line):
    """ff.append_jsonl that will not write through a symbolic link."""
    fd = os.open(path, os.O_WRONLY | os.O_APPEND | os.O_CREAT | os.O_NOFOLLOW, 0o600)
    try:
        os.write(fd, (json.dumps(line) + "\n").encode("utf-8"))
    finally:
        os.close(fd)


# the hash check --------------------------------------------------------------
def _lines(events_path):
    """The events file's lines that are objects with a string id, in order;
    [] when it cannot be read."""
    out = []
    try:
        with open(events_path, encoding="utf-8") as f:
            for ln in f:
                try:
                    d = json.loads(ln)
                except ValueError:
                    continue
                if isinstance(d, dict) and isinstance(d.get("id"), str):
                    out.append(d)
    except (OSError, UnicodeDecodeError):
        return []
    return out


def _records(events_path):
    """{id: the last intent_recorded line for it}, in the order of the lines."""
    out = {}
    for d in _lines(events_path):
        if d.get("type") == "intent_recorded":
            out.pop(d["id"], None)
            out[d["id"]] = d
    return out


def _history(events_path, iid):
    """What the events file says of iid: {rec: the last intent_recorded line
    or None, confirmed: an intent_confirmed line of rec's job after rec,
    parked: an intent_pending_confirm line of rec's job after rec, sent: a
    write_recorded line (anywhere), effect: the last one's effect, dropped:
    an intent_dropped line (anywhere)}."""
    h = {"rec": None, "confirmed": False, "parked": False, "sent": False, "effect": None, "dropped": False}
    for d in _lines(events_path):
        if d["id"] != iid:
            continue
        t = d.get("type")
        if t == "intent_recorded":
            h["rec"], h["confirmed"], h["parked"] = d, False, False
        elif t in ("intent_confirmed", "intent_pending_confirm"):
            flag = "confirmed" if t == "intent_confirmed" else "parked"
            h[flag] = h[flag] or (h["rec"] is not None and d.get("job") == h["rec"].get("job"))
        elif t == "write_recorded":
            h["sent"], h["effect"] = True, d.get("effect")
        elif t == "intent_dropped":
            h["dropped"] = True
    return h


def _body(item):
    """The bytes the literal posts: b"" for a write with no body. The body
    of a comment or a pull request write (BODY_KINDS) is read once from
    the file its argv names after -F body=@; body_file must be <id>.body.md, and the argv path is part
    of the hash, so a recorded hash matches only when that path is the
    J/outbox/<id>.body.md the record wrote. These bytes, once checked, are
    the ones gh posts (_run). None when body_file is another name, or the
    file is a symbolic link, not a regular file, or cannot be read."""
    bf = item.get("body_file")
    if item.get("kind") not in BODY_KINDS:
        return b"" if bf is None else None
    try:
        path = _target(item.get("kind"), item.get("argv"))["body"]
    except ValueError:
        return None
    if bf != f"{item.get('id')}.body.md":
        return None
    try:
        fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    except OSError:
        return None
    try:
        if not stat.S_ISREG(os.fstat(fd).st_mode):
            return None
        chunks = []
        while True:
            chunk = os.read(fd, 1 << 16)
            if not chunk:
                return b"".join(chunks)
            chunks.append(chunk)
    except OSError:
        return None
    finally:
        os.close(fd)


def _current(item):
    """(the hash of the item's argv and body, the body bytes), or
    (None, None)."""
    argv = item.get("argv")
    if not isinstance(argv, list) or not all(isinstance(a, str) for a in argv):
        return None, None
    body = _body(item)
    return (None, None) if body is None else (intent_digest(argv, body), body)


def _same(a, b):
    return json.dumps(a, sort_keys=True) == json.dumps(b, sort_keys=True)


def check_item(events_path, item):
    """None when the item is the one its intent_recorded line records and may
    be acted on, else the IntentChanged to report: the hash of the argv and
    the posted body differs from the line's (or either is missing); a field
    of RECORD_FIELDS differs from the line's (field=<name>); or the status
    disagrees with the events file (field=status): sent when no
    write_recorded line names the id; or, when none does, not dropped when
    an intent_dropped line does, dropped when none does, pending_confirm or
    confirmed on a blocking item (only notices wait for a confirm, plan 2.2
    and Q16), confirmed with no intent_confirmed line of the job after the
    record, or pending_confirm with no intent_pending_confirm line of the
    job after the record. An item a write_recorded line names passes
    whatever its status: it was sent (_sent appends the line before it
    saves the item, so a process that died between them leaves the item in
    its old status), and the drain and run_literal save it as sent and
    never run it. So does a recorded item with an intent_pending_confirm or
    intent_confirmed line: the line is written first, and the drain acts on
    the line, not on the status."""
    return _checked(events_path, item)[0]


def _checked(events_path, item):
    """(check_item's answer, the body bytes hashed, the history)."""
    iid = item.get("id")
    h = _history(events_path, iid)
    rec = h["rec"]
    recorded = rec.get("sha256") if rec is not None and isinstance(rec.get("sha256"), str) else None
    current, body = _current(item)
    if recorded is None or current is None or recorded != current:
        return IntentChanged(iid, recorded, current), None, h
    for f in RECORD_FIELDS:
        # directive and marker: a line or item written before 1f has neither
        # key, read as null on both sides (design-step F-11); every older
        # field must be on the line.
        if (f not in rec and f not in NULLABLE_FIELDS) or not _same(rec.get(f), item.get(f)):
            return IntentChanged(iid, recorded, current, field=f), None, h
    status = item.get("status")
    if h["sent"]:
        return None, body, h
    if status == "sent" or (h["dropped"] and status != "dropped") \
            or (status == "dropped" and not h["dropped"]) \
            or (status in ("pending_confirm", "confirmed") and item.get("blocking") is not False) \
            or (status == "confirmed" and not h["confirmed"]) \
            or (status == "pending_confirm" and not h["parked"]):
        return IntentChanged(iid, recorded, current, field="status"), None, h
    return None, body, h


def sent_item(job_dir, iid, job_key):
    """The job's outbox item iid (J/outbox/<iid>.json, J the job_dir) when a
    write_recorded line names it and check_item accepts it, so its kind and
    argv are the ones recorded and it was sent; else None. For a reader
    outside this module (the tier keys' confirmed intent, B7), which checks
    the shape of iid first, so it names a file in J/outbox."""
    item = _valid(os.path.join(job_dir, "outbox", f"{iid}.json"), iid, job_key)
    if item is None:
        return None
    changed, _, h = _checked(os.path.join(job_dir, "events.jsonl"), item)
    return item if changed is None and h["sent"] else None


def _valid(path, iid, job_key):
    """The item at path when it reads, validates, is named by its own id and
    belongs to job_key; else None."""
    item = _read_json(path)
    if item is None or item.get("id") != iid or item.get("job") != job_key or schema.validate(item, OUTBOX_SCHEMA):
        return None
    return item


# gh --------------------------------------------------------------------------
def _gh(gh_real, args, cwd, data=None):
    """(exit status, stdout, stderr) of gh_real with these arguments, run
    without a shell, with FLOW_TIER_* removed and prompts off; with data,
    those bytes are gh's standard input."""
    if not isinstance(gh_real, str) or not os.path.isabs(gh_real):
        return None, "", "no gh"
    env = {k: v for k, v in os.environ.items() if not k.startswith("FLOW_TIER_")}
    env["GH_PROMPT_DISABLED"] = "1"
    if data is None:
        return ff.run_cmd([gh_real] + list(args), cwd, env, timeout=GH_TIMEOUT)
    return _run_input([gh_real] + list(args), cwd, env, data, GH_TIMEOUT)


def _run_input(cmd, cwd, env, data, timeout):
    """ff.run_cmd with data (bytes) on the command's standard input instead
    of no input: the same timeout and the same kill of its process group."""
    timeout = ff.CALL_TIMEOUT["seconds"] or timeout
    try:
        proc = subprocess.Popen(cmd, cwd=cwd, env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                stderr=subprocess.PIPE, start_new_session=True)
    except OSError as e:
        return None, "", type(e).__name__
    with proc:
        try:
            out, err = proc.communicate(input=data, timeout=timeout)
        except subprocess.TimeoutExpired as e:
            ended = ff.ended_unreaped(proc)
            ff.kill_group(proc)
            if ended:
                return proc.returncode, ff.as_text(e.stdout), ff.as_text(e.stderr)
            return None, "", f"{ff.TIMED_OUT} {timeout} s"
        except BaseException:
            ff.kill_group(proc)
            raise
    return proc.returncode, ff.as_text(out), ff.as_text(err)


def _why(rc, err):
    first = next((x.strip() for x in (err or "").splitlines() if x.strip()), "")
    return " ".join(f"gh exited {rc}: {first}".split())[:300]


def _read(gh_real, args, cwd):
    rc, out, err = _gh(gh_real, args, cwd)
    if rc != 0:
        raise ReadFailed(_why(rc, err))
    try:
        return json.loads(out)
    except ValueError:
        raise ReadFailed("gh printed output that is not JSON")


def _pr_effect(pull, n):
    """{pr, head} from a pull request object: head only when it is a full
    commit SHA, since the outbox schema allows nothing else there."""
    head = (pull.get("head") or {}).get("sha") if isinstance(pull.get("head"), dict) else None
    return {"pr": n, "head": head} if isinstance(head, str) and _HEX.match(head) else {"pr": n}


def _recorded_ids(item, t, kind):
    """The ids of the intents of item's job and of kind that an
    intent_recorded line names, dropped or not, read from the events file
    of the job folder the item's body file sits in (J/outbox/<id>.body.md,
    a path the item's hash covers). For a marker kind, only those whose line
    also names item's directive and marker (design-step F-11: round 1's
    review is never adopted for round 2's directive)."""
    jdir = os.path.dirname(os.path.dirname(t["body"]))
    return {i for i, d in _records(os.path.join(jdir, "events.jsonl")).items()
            if d.get("job") == item.get("job") and d.get("kind") == kind
            and (kind not in MARKER_KINDS
                 or (d.get("directive") == item.get("directive") and d.get("marker") == item.get("marker")))}


def _marker_names(body, job_key, ids):
    """True when line 1 of body is an engine marker of job_key naming one of ids."""
    m = _MARKER.fullmatch(_line1(body))
    return bool(m) and m.group(1) == job_key and m.group(2) in ids


def _look_pr(gh_real, item, login, cwd, t, job):
    """The look-first of the pull request kinds (design-step E-15).
    pr_create: the open PRs whose head is <owner>:<branch>; one is adopted
    only when its head repository is this repository, its base is the
    literal's, its author is login, line 1 of its body is this job's marker
    naming a pr_create intent the job recorded (dropped or not: the replay
    after a lost answer has a new id), and its head is job.head_sha, the
    pushed commit; any other open PR there raises
    StageFails("pr_adopt_refused <n>"). pr_edit: the PR counts as edited
    only when line 1 of its body is this job's marker naming a pr_edit
    intent the job recorded and the bytes after line 1 equal the item's
    body file after its line 1 (whose marker names the item's own id)."""
    repo, kind = t["repo"], item["kind"]
    if kind == "pr_edit":
        pull = _read(gh_real, ["api", f"repos/{repo}/pulls/{t['n']}"], cwd)
        if not isinstance(pull, dict):
            raise ReadFailed("the pull request is not an object")
        body = _body(item)
        text = pull.get("body")
        if body is None or not isinstance(text, str):
            return None
        if _marker_names(text, item.get("job"), _recorded_ids(item, t, "pr_edit")) \
                and text.encode("utf-8").partition(b"\n")[2] == body.partition(b"\n")[2]:
            return _pr_effect(pull, t["n"])
        return None
    if not isinstance(job, dict):
        raise ReadFailed("no job to read the pushed commit from")
    owner = repo.split("/", 1)[0]
    pages = _read(gh_real, ["api", "--paginate", "--slurp",
                            f"repos/{repo}/pulls?state=open&head={quote(owner + ':' + t['head'], safe=':/')}"
                            "&per_page=100"], cwd)
    if not isinstance(pages, list) or not all(isinstance(p, list) for p in pages):
        raise ReadFailed("the pull request list is not a list of pages")
    ids = _recorded_ids(item, t, "pr_create")
    found = None
    for page in pages:
        for pull in page:
            if not isinstance(pull, dict):
                raise ReadFailed("a pull request is not an object")
            n = pull.get("number")
            head = pull.get("head") if isinstance(pull.get("head"), dict) else {}
            base = pull.get("base") if isinstance(pull.get("base"), dict) else {}
            head_repo = head.get("repo") if isinstance(head.get("repo"), dict) else {}
            user = pull.get("user") if isinstance(pull.get("user"), dict) else {}
            ours = (isinstance(head_repo.get("full_name"), str) and head_repo["full_name"].lower() == repo.lower()
                    and base.get("ref") == t["base"] and user.get("login") == login
                    and isinstance(pull.get("body"), str)
                    and _marker_names(pull["body"], item.get("job"), ids)
                    and isinstance(job.get("head_sha"), str) and head.get("sha") == job["head_sha"]
                    and isinstance(n, int) and not isinstance(n, bool) and n > 0)
            if not ours:
                raise StageFails(f"pr_adopt_refused {n}")
            found = found or _pr_effect(pull, n)
    return found


def _list_url(kind, t):
    """The list a marker kind's item is found in (design-step F-11)."""
    path = {"pr_review": "pulls/{n}/reviews", "pr_comment": "issues/{n}/comments",
            "pr_reply": "pulls/{n}/comments"}[kind].format(n=t["n"])
    return f"repos/{t['repo']}/{path}?per_page=100"


def _list_items(gh_real, kind, t, cwd, lists=None):
    """Every item of every page of the marker kind's list that is a JSON
    object (any other item is skipped, as the comment look-first skips one).
    lists, when given, is a cache keyed by the list's URL: a list read once
    is not read again through it (the replies of one decision, F-11).
    ReadFailed when the read does not answer or is not a list of pages."""
    url = _list_url(kind, t)
    if lists is not None and url in lists:
        pages = lists[url]
    else:
        pages = _read(gh_real, ["api", "--paginate", "--slurp", url], cwd)
        if not isinstance(pages, list) or not all(isinstance(p, list) for p in pages):
            raise ReadFailed("the list is not a list of pages")
        if lists is not None:
            lists[url] = pages
    return [x for page in pages for x in page if isinstance(x, dict)]


def _rest(b):
    """The bytes after line 1 (line 1 ends at the first LF)."""
    return b.partition(b"\n")[2]


def _marker_effect(kind, xid):
    return {"review_id": xid} if kind == "pr_review" else {"comment_id": xid}


def _id_ok(x):
    return isinstance(x, int) and not isinstance(x, bool) and x > 0


def _answer_fields(x):
    """{body, author_association} of a GitHub item or answer, each null
    when it is missing or not a string."""
    body, assoc = x.get("body"), x.get("author_association")
    return {"body": body if isinstance(body, str) else None,
            "author_association": assoc if isinstance(assoc, str) else None}


def _look_marker(gh_real, item, login, cwd, t, found=None, lists=None):
    """The look-first of the marker kinds (design-step F-11): every page of
    the kind's list, an item by login whose line 1 is this job's marker
    naming an intent recorded with the item's kind, directive and marker
    (dropped or not: the replay after a lost answer has a new id), and for
    pr_reply whose in_reply_to_id is the literal's comment. It is adopted
    only when its bytes after line 1 equal the item's body file's after its
    line 1; any such item whose bytes differ raises
    StageFails("marker_adopt_refused <its id>"). found, when given, gets
    the adopted item's body and author_association."""
    kind = item["kind"]
    mine = _body(item)
    if mine is None:
        raise ReadFailed("the body file cannot be read")
    ids = _recorded_ids(item, t, kind)
    hit = None
    for x in _list_items(gh_real, kind, t, cwd, lists):
        user, xid, text = x.get("user"), x.get("id"), x.get("body")
        if not (isinstance(user, dict) and user.get("login") == login and _id_ok(xid) and isinstance(text, str)
                and _marker_names(text, item.get("job"), ids)):
            continue
        if kind == "pr_reply" and x.get("in_reply_to_id") != t["comment"]:
            continue
        if _rest(text.encode("utf-8")) != _rest(mine):
            raise StageFails(f"marker_adopt_refused {xid}")
        hit = hit or x
    if hit is None:
        return None
    if found is not None:
        found.update(_answer_fields(hit))
    return _marker_effect(kind, hit["id"])


def _sent_answer(gh_real, item, body, effect, cwd, lists=None):
    """For a marker intent that a write_recorded line names (a process that
    died between the post and the ledger write): {body, author_association}
    of the item the effect names, read again from the kind's list. Raises
    ReadFailed when the read fails, StageFails("marker_adopt_refused <id>
    missing") when it works and holds no such item (a person deleted it; a
    replay could never find it), and StageFails("marker_adopt_refused <id>")
    when its bytes after line 1 differ from the body's (a person's edit is
    never recorded as the engine's own body; design-step F-11)."""
    kind = item["kind"]
    xid = (effect or {}).get("review_id" if kind == "pr_review" else "comment_id")
    t = _target(kind, item["argv"])
    hit = next((x for x in _list_items(gh_real, kind, t, cwd, lists) if _id_ok(x.get("id")) and x["id"] == xid),
               None)
    if hit is None:
        raise StageFails(f"marker_adopt_refused {xid} missing")
    text = hit.get("body")
    if not isinstance(text, str) or _rest(text.encode("utf-8")) != _rest(body or b""):
        raise StageFails(f"marker_adopt_refused {xid}")
    return _answer_fields(hit)


def _look(gh_real, item, login, cwd, job=None, found=None, lists=None):
    """The write's effect when it is already on GitHub, else None; ReadFailed
    when a read does not answer or there is no engine login. For pr_create,
    job is the job whose head_sha is the pushed commit (ReadFailed without
    it), and an open PR on the branch that is not the engine's own raises
    StageFails (_look_pr). A marker kind is _look_marker, with found and
    lists passed on."""
    if not isinstance(login, str) or not login:
        raise ReadFailed("engine_login_unknown")
    kind = item["kind"]
    t = _target(kind, item["argv"])
    repo, n = t["repo"], t["n"]
    if kind in PR_KINDS:
        return _look_pr(gh_real, item, login, cwd, t, job)
    if kind in MARKER_KINDS:
        return _look_marker(gh_real, item, login, cwd, t, found, lists)
    if kind == "comment":
        mark = marker(item.get("job") or PROBE_JOB, item["id"])
        pages = _read(gh_real, ["api", "--paginate", "--slurp", f"repos/{repo}/issues/{n}/comments?per_page=100"], cwd)
        if not isinstance(pages, list) or not all(isinstance(p, list) for p in pages):
            raise ReadFailed("the comment list is not a list of pages")
        for page in pages:
            for c in page:
                user = c.get("user") if isinstance(c, dict) else None
                cid = c.get("id") if isinstance(c, dict) else None
                if isinstance(user, dict) and user.get("login") == login and isinstance(cid, int) \
                        and _line1(c.get("body")) == mark:
                    return {"comment_id": cid}
        return None
    if kind == "pr_close":
        pull = _read(gh_real, ["api", f"repos/{repo}/pulls/{n}"], cwd)
        if not isinstance(pull, dict):
            raise ReadFailed("the pull request is not an object")
        return {"pr": n} if pull.get("state") == "closed" else None
    issue = _read(gh_real, ["api", f"repos/{repo}/issues/{n}"], cwd)
    if not isinstance(issue, dict):
        raise ReadFailed("the issue is not an object")
    labels = {x.get("name") for x in issue.get("labels") or [] if isinstance(x, dict)}
    if kind == "label_add":
        return {"label": t["label"]} if t["label"] in labels else None
    if kind == "label_remove":
        return {"label": t["label"]} if t["label"] not in labels else None
    assignees = {x.get("login") for x in issue.get("assignees") or [] if isinstance(x, dict)}
    return {"label": t["label"]} if t["login"] in assignees and t["label"] in labels else None


def _run(gh_real, item, body, cwd):
    """(effect, None) once the literal ran, or (None, why not). The body of
    a comment or a pull request write is body, the bytes check_item hashed,
    given to gh on its standard input: the literal's last element,
    body=@<file>, becomes body=@- here only, so a file changed after the
    check is never what gh posts. A pull request write's effect is {pr,
    head} from gh's answer."""
    return _run_answer(gh_real, item, body, cwd)[:2]


def _run_answer(gh_real, item, body, cwd):
    """_run's (effect, why), third, gh's standard error when it failed
    (else None), which run_recorded reads for GitHub's HTTP status, and
    fourth, for a marker kind, the answer GitHub gave (a dict, whose body
    and author_association run_recorded hands back), else None."""
    kind = item["kind"]
    t = _target(kind, item["argv"])
    if kind in BODY_KINDS:
        rc, out, err = _gh(gh_real, item["argv"][1:-1] + ["body=@-"], cwd, data=body)
    else:
        rc, out, err = _gh(gh_real, item["argv"][1:], cwd)
    if rc != 0:
        return None, _why(rc, err), err or "", None
    if kind in MARKER_KINDS:
        try:
            got = json.loads(out)
        except ValueError:
            got = None
        xid = got.get("id") if isinstance(got, dict) else None
        if not _id_ok(xid):
            return None, f"gh printed no {'review' if kind == 'pr_review' else 'comment'} id", None, None
        return _marker_effect(kind, xid), None, None, got
    if kind in PR_KINDS:
        try:
            pull = json.loads(out)
        except ValueError:
            pull = None
        n = pull.get("number") if isinstance(pull, dict) else None
        if not isinstance(n, int) or isinstance(n, bool) or n < 1 or (t["n"] is not None and n != t["n"]):
            return None, "gh printed no pull request number", None, None
        return _pr_effect(pull, n), None, None, None
    if kind == "comment":
        try:
            cid = json.loads(out).get("id")
        except (ValueError, AttributeError):
            cid = None
        if not isinstance(cid, int) or isinstance(cid, bool) or cid < 1:
            return None, "gh printed no comment id", None, None
        return {"comment_id": cid}, None, None, None
    if kind == "pr_close":
        return {"pr": t["n"]}, None, None, None
    return {"label": t["label"]}, None, None, None


def _found_text(effect):
    return str(next(iter(effect.values())))


def _crumbs(main, n, item, tiers):
    """One breadcrumb per key of the item that resolves to journal. A
    breadcrumb that cannot be written does not undo the write."""
    summary = item["id"] + " " + " ".join(item["argv"])
    env = {k: v for k, v in os.environ.items() if not k.startswith("FLOW_TIER_")}
    for key in item["key"]:
        if tiers(key) == "journal":
            ff.run_cmd(["/bin/bash", CRUMB, "--issue", str(n), "--main", main, key, summary], main, env, timeout=30)


def _drop(paths, n, job_key, iid, path, item):
    """The intent_dropped line first, then the item (when it reads) saved as
    dropped, so an item is never dropped in its file only. A process that
    dies between the two leaves an unsent item the events file calls
    dropped: it is refused (INTENT_CHANGED field=status) and never runs."""
    jobs.append_event(paths, n, {"type": "intent_dropped", "job": job_key, "time": ff.utc_now(), "id": iid})
    if item is not None:
        _save(path, dict(item, status="dropped"))


def _sent(paths, n, path, item, effect):
    """The write_recorded line first, then the item saved as sent, so an
    item is never sent in its file only. A process that dies between the
    two leaves an item in its old status that a write_recorded line names:
    the next drain or run_literal saves it as sent (_resent) and runs
    nothing."""
    jobs.append_event(paths, n, {"type": "write_recorded", "job": item["job"], "time": ff.utc_now(),
                                 "id": item["id"], "effect": effect})
    item = dict(item, status="sent", effect=effect)
    _save(path, item)
    return item


def _resent(path, item, h):
    """Save an item a write_recorded line names (h, its history) as sent
    with that line's effect, when its file says otherwise."""
    if item.get("status") != "sent" or not _same(item.get("effect"), h["effect"]):
        _save(path, dict(item, status="sent", effect=h["effect"]))


# drain, run_literal, lookup --------------------------------------------------
def drain(paths, job, gh_real, tiers, login, enough=None):
    """Run the job's unsent outbox items (plan 2.2 'Who runs an item', B6
    step 3) and return the status lines. Never touches the job's pending
    intent. Every unsent item is first checked against its intent_recorded
    line (check_item), so every later decision reads recorded values, and
    whether a notice waits for a confirm or was confirmed is read from the
    events file (an intent_pending_confirm or intent_confirmed line of the
    job after the last intent_recorded line), not from its status, and
    whether it was sent from its write_recorded line: an item that line
    names is saved as sent if its file says otherwise and nothing runs,
    and an item that says sent with no such line is refused. On a
    terminal job only the items of that state run and every other unsent
    item is dropped; a notice waiting for a confirm whose job has left its
    state is dropped (B6 step 7). A pr_create or pr_edit is never run or
    looked up here (it runs inline, design-step E-15; record_job_intent
    drops one left behind), nor is a pr_review, pr_comment or pr_reply
    (design-step F-11). Then the effect is looked for, and a write
    found is recorded with no run and no breadcrumb (design
    github_writes_and_tiers L50: the breadcrumb goes with the run). Then the
    keys decide: all autonomous or journal runs it (one breadcrumb per
    journal key), any confirm leaves a blocking item recorded and makes a
    notice pending_confirm, with an intent_pending_confirm line appended
    before the item is saved. A confirmed notice runs whatever its keys say.
    enough, when given, is asked before every gh call; when it says no the
    drain prints WRITE_DEFERRED for the item it stopped at and stops, and
    the rest waits for the next pass (plan 3.2). A drop appends an intent_dropped line. A J/outbox that is a
    symbolic link, not a folder or cannot be listed gives one
    OUTBOX_UNREADABLE line and nothing runs."""
    n, job_key, state = job["issue"], job["key"], job.get("state")
    jobs._need_job_lock(n)
    if not isinstance(login, str) or not login:
        return [f"ENGINE_LOGIN_UNKNOWN job={job_key}"]
    jdir = jobs.job_dir(paths, n)
    outbox = os.path.join(jdir, "outbox")
    events_path = os.path.join(jdir, "events.jsonl")
    if os.path.islink(outbox):
        return [f"OUTBOX_UNREADABLE job={job_key} reason=symlink"]
    if not os.path.lexists(outbox):
        return []
    if not os.path.isdir(outbox):
        return [f"OUTBOX_UNREADABLE job={job_key} reason=not_a_folder"]
    try:
        listed = _job_items(outbox, job_key)
    except OSError:
        return [f"OUTBOX_UNREADABLE job={job_key} reason=unlisted"]
    pending = job.get("pending_intent")
    pending_id = pending.get("id") if isinstance(pending, dict) else None
    lines = []
    for _, path, _ in listed:
        name = os.path.basename(path)
        item = _valid(path, name[:-len(".json")], job_key)
        if item is None:
            lines.append(f"OUTBOX_ITEM_INVALID job={job_key} file={name}")
            continue
        status, iid = item["status"], item["id"]
        if iid == pending_id:
            continue
        changed, body, h = _checked(events_path, item)
        if changed:
            # Only an edit makes a sent item with no write_recorded line or
            # a dropped one with no intent_dropped line (each line is
            # written first); say so, and run nothing.
            lines.append(changed.line)
            continue
        if h["sent"]:
            # The write ran: a process that died after the write_recorded
            # line and before the item was saved left its old status.
            _resent(path, item, h)
            continue
        if status == "dropped":
            continue
        # From here every decision reads the item as checked against its
        # intent_recorded line, and the events file for what has happened
        # to it: a notice is confirmed or waiting for a confirm when a line
        # of its job after the record says so, whatever its status says.
        at = item["state_at_write"]
        confirmed = h["confirmed"] and item["blocking"] is False
        parked = h["parked"] and item["blocking"] is False and not confirmed
        if (state in TERMINAL and at != state) or (parked and at != state):
            _drop(paths, n, job_key, iid, path, item)
            lines.append(f"WRITE_DROPPED job={job_key} intent={iid} state_at_write={at} state={state}")
            continue
        if item["kind"] in PR_KINDS + MARKER_KINDS:
            # A pull request write runs only where it is recorded (pr_write)
            # or released (row 41), whose "After the write" steps set
            # job.pr and check the head; a marker write only where it is
            # recorded (stage_writes) or released (row 41), whose ledger
            # entry needs the answer the drain has no place for. One left
            # here by a process that died is dropped when the job's next
            # write of its kind is recorded (record_job_intent); the drain
            # never runs or looks it up.
            continue
        deferred = f"WRITE_DEFERRED job={job_key} intent={iid} reason=budget"
        if enough is not None and not enough():
            lines.append(deferred)
            break
        try:
            effect = _look(gh_real, item, login, paths.main)
        except ReadFailed as e:
            lines.append(f"WRITE_FAILED job={job_key} intent={iid} lookup: {e}")
            continue
        if effect:
            _sent(paths, n, path, item, effect)
            lines.append(f"WRITE_SKIPPED job={job_key} intent={iid} found={_found_text(effect)}")
            continue
        if not confirmed and any(tiers(k) == "confirm" for k in item["key"]):
            if not item["blocking"] and status != "pending_confirm":
                # The line first: an item saved as pending_confirm with no
                # line is refused, and a line with the item still recorded
                # (a process that died between them) is saved here again.
                if not parked:
                    jobs.append_event(paths, n, {"type": "intent_pending_confirm", "job": job_key,
                                                 "time": ff.utc_now(), "id": iid})
                _save(path, dict(item, status="pending_confirm"))
                lines.append(f"PENDING_CONFIRM job={job_key} intent={iid} kind={item['kind']}")
            continue
        if enough is not None and not enough():
            lines.append(deferred)
            break
        effect, why = _run(gh_real, item, body, paths.main)
        if effect is None:
            lines.append(f"WRITE_FAILED job={job_key} intent={iid} {why}")
            continue
        _sent(paths, n, path, item, effect)
        _crumbs(paths.main, n, item, tiers)
        lines.append(f"WRITE_SENT job={job_key} intent={iid} kind={item['kind']}")
    return lines


def run_literal(paths, job, iid, gh_real, login, tiers=None, lines=None, answer=None, lists=None):
    """Run the job's pending intent (rows 41 and 41k) and return its effect:
    raises IntentNotPending unless iid is job.pending_intent.id, then does
    what run_recorded does, answer and lists included."""
    jobs._need_job_lock(job["issue"])
    pending = job.get("pending_intent")
    pending_id = pending.get("id") if isinstance(pending, dict) else None
    if iid != pending_id:
        raise IntentNotPending(iid, pending_id)
    return run_recorded(paths, job, iid, gh_real, login, tiers, lines, answer=answer, lists=lists)


def run_recorded(paths, job, iid, gh_real, login, tiers=None, lines=None, answer=None, lists=None):
    """Run the job's recorded intent iid now and return its effect, whether
    or not it is the job's pending intent (design-step E-15: the inline PR
    write). Raises IntentChanged when the item's hash is not the recorded
    one; then looks first, and an effect found is recorded (a WRITE_SKIPPED
    line appended to lines) with nothing run. With tiers, one breadcrumb per
    journal key after a run. An intent a write_recorded line names returns
    that line's effect with no gh call (it already ran: the item the drain
    ran, or a run before a process died) and saves the item as sent if its
    file says otherwise; one an intent_dropped line names raises
    Refused("intent_dropped ..."). A failed lookup or run raises
    Refused("write_failed ..."), except that a pr_create or pr_edit that gh
    says GitHub answered with an HTTP status from 400 to 499 other than 408
    and 429 (and other than a 403 for a rate limit, _refused_status) raises
    StageFails("pr_write_refused <status>"), a marker kind
    StageFails("marker_write_refused <status>"), and a pr_create
    whose look-first finds an open PR on the branch that is not the
    engine's own raises StageFails("pr_adopt_refused <n>"); no engine login
    raises Refused("engine_login_unknown").

    For a marker kind (design-step F-11), answer, when given, is filled
    with body and author_association (each null when the source has none):
    from GitHub's answer to the POST, from the item the look-first adopted,
    or, for an intent a write_recorded line names, from the item the effect
    names, read again from the kind's list (_sent_answer: a failed read is
    write_failed; a missing item or one whose bytes after line 1 differ
    raises StageFails marker_adopt_refused, and answer is left as it was).
    lists, when given, caches the list reads of the look-first, so the
    replies of one decision read the PR's inline comment list once; it is
    emptied when the write fails."""
    try:
        return _run_recorded(paths, job, iid, gh_real, login, tiers, lines, answer, lists)
    except (Refused, StageFails):
        if lists is not None:
            lists.clear()
        raise


def _run_recorded(paths, job, iid, gh_real, login, tiers, lines, answer, lists):
    n, job_key = job["issue"], job["key"]
    jobs._need_job_lock(n)
    jdir = jobs.job_dir(paths, n)
    outbox = os.path.join(jdir, "outbox")
    path = os.path.join(outbox, f"{iid}.json")
    item = _valid(path, iid, job_key)
    if item is None:
        raise Refused(f"intent_unknown {iid}")
    changed, body, h = _checked(os.path.join(jdir, "events.jsonl"), item)
    if changed:
        raise changed
    marker_kind = item["kind"] in MARKER_KINDS
    if h["sent"]:
        _resent(path, item, h)
        if marker_kind:
            try:
                got = _sent_answer(gh_real, item, body, h["effect"], paths.main, lists)
            except ReadFailed as e:
                raise Refused(f"write_failed {iid}: lookup: {e}")
            if answer is not None:
                answer.update(got)
        return h["effect"]
    if h["dropped"]:
        raise Refused(f"intent_dropped {iid}")
    if not isinstance(login, str) or not login:
        raise Refused("engine_login_unknown")
    found = {}
    try:
        effect = _look(gh_real, item, login, paths.main, job, found=found, lists=lists)
    except ReadFailed as e:
        raise Refused(f"write_failed {iid}: lookup: {e}")
    if effect:
        _sent(paths, n, path, item, effect)
        if marker_kind and answer is not None:
            answer.update(found)
        if lines is not None:
            lines.append(f"WRITE_SKIPPED job={job_key} intent={iid} found={_found_text(effect)}")
        return effect
    effect, why, err, got = _run_answer(gh_real, item, body, paths.main)
    if effect is None:
        status = _refused_status(err) if item["kind"] in PR_KINDS + MARKER_KINDS else None
        if status is not None:
            raise StageFails(f"{'marker' if marker_kind else 'pr'}_write_refused {status}")
        raise Refused(f"write_failed {iid}: {why}")
    _sent(paths, n, path, item, effect)
    if marker_kind and answer is not None:
        # GitHub's answer, even when its body differs from the bytes sent:
        # the ledger records the body merge reads (design-step F-11, F-13).
        answer.update(_answer_fields(got))
    if tiers is not None:
        _crumbs(paths.main, n, item, tiers)
    return effect


def _refused_status(err):
    """The HTTP status of a refusal GitHub gave, read from gh's standard
    error ("(HTTP <status>)" on any line): a status from 400 to 499 other
    than 408 (timeout) and 429 (rate limit), else None (no answer, a server
    error, or a status worth retrying). A 403 counts as a rate limit, like
    429, when any line of the standard error says "rate limit" in any case
    (GitHub answers some rate limits with 403; design-step F-11)."""
    for m in _HTTP_STATUS.finditer(err or ""):
        status = int(m.group(1))
        if status == 403 and _RATE_LIMIT.search(err):
            continue
        if 400 <= status <= 499 and status not in (408, 429):
            return status
    return None


def drop_intent(paths, job, iid):
    """Drop the job's intent iid (plan 2.2 'Dropped items'; B14 step 7 for
    rows 50, 51w, 51bw, 52wp and 53uw): an intent_dropped line, then the
    item saved as dropped. Nothing happens to an intent with no
    intent_recorded line (it can never run), one a write_recorded line
    names (it ran) or one already dropped. The line is written even
    when the item does not read, since the line is what every check reads.
    Needs the job lock."""
    n, job_key = job["issue"], job["key"]
    jobs._need_job_lock(n)
    _need(isinstance(iid, str) and re.fullmatch(r"[0-9a-z-]+", iid) and iid.startswith(job_key + "-"),
          f"intent {iid!r}")
    jdir = jobs.job_dir(paths, n)
    h = _history(os.path.join(jdir, "events.jsonl"), iid)
    if h["rec"] is None or h["sent"] or h["dropped"]:
        return
    path = os.path.join(jdir, "outbox", f"{iid}.json")
    _drop(paths, n, job_key, iid, path, _valid(path, iid, job_key))


def lookup(gh_real, job, iid, login, paths=None):
    """The effect of the job's intent iid when it is on GitHub, else None.
    Raises ReadFailed when a read does not answer, the item cannot be read,
    the item is not the one recorded ('intent_changed ...', check_item), or
    login is not a login. paths defaults to the main checkout found from the
    working directory. For a pr_create, an open PR on the branch that the
    adoption rule refuses is not the effect: None."""
    if paths is not None:
        fdir, cwd = paths.fdir, paths.main
    else:
        try:
            cwd = ff.main_checkout()
            fdir = os.path.join(cwd, ff.factory_rel(cwd))
        except Refused as e:
            raise ReadFailed(f"no factory directory: {e}")
    n = job.get("issue")
    if not isinstance(n, int) or isinstance(n, bool) or n < 1 or not isinstance(iid, str) or "/" in iid:
        raise ReadFailed("item_unreadable")
    jdir = os.path.join(fdir, "jobs", f"issue-{n}")
    outbox = os.path.join(jdir, "outbox")
    item = _valid(os.path.join(outbox, f"{iid}.json"), iid, job.get("key"))
    if item is None:
        raise ReadFailed("item_unreadable")
    changed = check_item(os.path.join(jdir, "events.jsonl"), item)
    if changed:
        raise ReadFailed(str(changed))
    try:
        return _look(gh_real, item, login, cwd, job)
    except StageFails:
        # An open PR on the branch that is not the engine's own: the
        # effect is not on GitHub.
        return None
