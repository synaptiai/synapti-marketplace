"""[flow] The factory's spec and stage-output readers (phase 1d, #357;
design-step D-07, D-10, D-11, D-13, D-19, D-28, D-34).

  HEADINGS                    the three build-relevant journal sections
  marker(job_key)             the job's marker line
  section_lines(text, heading) -> [line, ...] or None
                              the section as bin/journal-read-section.sh
                              prints it (heading line first), fence-aware
  sections(text, job_key)     {heading: normalised body, or None when the
                              section is absent or not marked}
  spec_text(text, job_key)    the D-07 text
  read_journal(fdir, clone, copy_dir, commit, n)
                              -> (path, text, present): the journal blob at
                              commit, through the engine's git
  spec_hash(fdir, clone, copy_dir, commit, n, job_key) -> 64 hex
  criteria_items(text, job_key) -> [item text, ...] (boxes removed)
  read_files_txt(path)        -> [path, ...] (D-11)
  read_pr_md(path, job_key)   -> (title, body) (D-10)
  read_text_out(path, prefix) -> text (review-body.md, resolution.md)
  read_replies_jsonl(path, out_dir) -> [{"comment_id", "body_file"}, ...]
  replies_lines(data) -> the same, from replies.jsonl's bytes, no body read
  question_id(job, k)         -> "SPEC-<issue>-<k>"
  current_question_id(job)    -> the id the job waits for, or None
  notice_body(job, text, spec_hash, k, criteria_commit=None, spec_file=None)
                              -> the spec-approval notice (D-19)
  notice_fits(body)           -> bool

Every reader of a worker-written file goes through jobs.read_worker_file
(no link, a regular file, a size cap) and raises Refused with the stage's
failure detail as its text: `files_txt_missing`, `files_txt_invalid line=3`,
`pr_md_invalid marker`, and so on. A journal blob is read through the
engine's git (never the working tree), which sets GIT_NO_REPLACE_OBJECTS
(D-32); a blob over 1 MiB is refused `blob_too_large <path>` unread.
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

import _flow_factory as ff
from _flow_factory import Refused
import _flow_factory_jobs as jobs
import _flow_factory_git as fgit
import _flow_factory_github as fgithub
from _journal_atomic import _closes_fence, _fence_delim

HEADINGS = ("## Specification", "## Factory criteria", "## Design")
BLOB_CAP = 1024 * 1024
ABSENT = "<absent>"
CAPTURE_LINE = re.compile(r"^(_Captured by .* on )([0-9]{4}-[0-9]{2}-[0-9]{2})(\..*)$")
ITEM = re.compile(r"^- \[( |x|X)\] (.*)$")
OPEN_ITEM = re.compile(r"^- \[ \] ")
FILES_TXT_CAP = 256 * 1024
FILES_TXT_LINES = 2000
TEXT_OUT_CAP = 65536
REPLIES_CAP = 256 * 1024
REPLIES_LINES = 1000
PR_TITLE_MAX = 256
NOTICE_MARKER_ROOM = 200
TEMPLATE = os.path.join(ff.PLUGIN_ROOT, "templates", "factory", "spec-approval.comment.md")
_CONTROL = re.compile(r"[\x00-\x1f\x7f]")


def marker(job_key):
    return f"<!-- flow-factory job={job_key} -->"


def _lines(text):
    """text split at LF; a last empty field after a final LF is dropped."""
    lines = text.split("\n")
    if lines and lines[-1] == "":
        lines.pop()
    return lines


def section_lines(text, heading):
    """The first `heading` section of text as journal-read-section.sh prints
    it: the heading line, then every line up to the next `## ` line outside
    a fence (a fence opens on a line whose first non-space run is three or
    more backticks or tildes and closes on the same character with a run at
    least as long, _journal_atomic's rule). None when there is no heading
    outside a fence. A heading line's one trailing CR is not part of the
    match."""
    out = None
    opened = None
    for line in _lines(text):
        d = _fence_delim(line)
        if opened is not None:
            if _closes_fence(d, opened):
                opened = None
            if out is not None:
                out.append(line)
            continue
        if d is not None:
            opened = d
            if out is not None:
                out.append(line)
            continue
        if out is None:
            if line.rstrip("\r") == heading:
                out = [line]
            continue
        if line.startswith("## "):
            break
        out.append(line)
    return out


def _normalise(body_lines, job_key):
    """The D-07 body of a section's lines after its heading, or None when
    its first non-blank line is not the job's marker."""
    i = 0
    while i < len(body_lines) and body_lines[i].strip() == "":
        i += 1
    if i >= len(body_lines) or body_lines[i].rstrip(" \t\r") != marker(job_key):
        return None
    rest = [line.rstrip(" \t\r") for line in body_lines[i + 1:]]
    for j, line in enumerate(rest):
        m = CAPTURE_LINE.match(line)
        if m:
            rest[j] = m.group(1) + "<date>" + m.group(3)
            break
    while rest and rest[-1] == "":
        rest.pop()
    return "\n".join(rest)


def sections(text, job_key):
    """{heading: the normalised body of the marked section, or None}."""
    out = {}
    for h in HEADINGS:
        lines = section_lines(text, h)
        out[h] = None if lines is None else _normalise(lines[1:], job_key)
    return out


def spec_text(text, job_key):
    """The D-07 text: per heading in HEADINGS, `<heading>\\n<body>\\n`, or
    `<heading>\\n<absent>\\n` for a section that is absent or not marked."""
    parts = []
    for h, body in sections(text, job_key).items():
        parts.append(f"{h}\n{ABSENT if body is None else body}\n")
    return "".join(parts)


def _sha256(text):
    return hashlib.sha256(text.encode("utf-8", "surrogateescape")).hexdigest()


def read_blob(fdir, clone, copy_dir, commit, path, cap):
    """(bytes or None, present): the blob at <commit>:<path> through the
    engine's git, None and False when the commit holds no such path. Raises
    Refused(`blob_too_large <path>`) when its size (`git cat-file -s`) is over
    cap, and GitFailed when the commit cannot be read."""
    rc, out, _ = fgit.git(fdir, ["cat-file", "-t", f"{commit}:{path}"], clone, clone=clone, copy_dir=copy_dir)
    if rc != 0 or out.strip() != "blob":
        fgit._must(fdir, ["rev-parse", "--verify", "-q", f"{commit}^{{commit}}"], clone, copy_dir)
        return None, False
    size = int(fgit._must(fdir, ["cat-file", "-s", f"{commit}:{path}"], clone, copy_dir).strip())
    if size > cap:
        raise Refused(f"blob_too_large {path}")
    rc, data, err = fgit.git_bytes(fdir, ["cat-file", "blob", f"{commit}:{path}"], clone, clone=clone,
                                   copy_dir=copy_dir)
    if rc != 0:
        raise fgit.GitFailed(f"git cat-file {ff.exit_text(rc, ff.first_text(err))}")
    if len(data) > cap:
        raise Refused(f"blob_too_large {path}")
    return data, True


def read_journal(fdir, clone, copy_dir, commit, n):
    """(path, text, present) of the journal blob at commit: the engine's
    journal path (fgit.journal_path), the blob decoded as UTF-8 (a byte that
    is not UTF-8 kept as a surrogate), "" and False when it is absent.
    Refused(`journal_dir_outside_checkout`) when the journal dir is outside
    the main checkout (D-07 step 6)."""
    path = fgit.journal_path(fdir, n)
    if not path:
        raise Refused("journal_dir_outside_checkout")
    data, present = read_blob(fdir, clone, copy_dir, commit, path, BLOB_CAP)
    return path, ("" if data is None else data.decode("utf-8", "surrogateescape")), present


def spec_hash(fdir, clone, copy_dir, commit, n, job_key):
    """The full sha256 of the D-07 text of the journal blob at commit."""
    _, text, _ = read_journal(fdir, clone, copy_dir, commit, n)
    return _sha256(spec_text(text, job_key))


def text_hash(text, job_key):
    """The sha256 of the D-07 text of a journal's text."""
    return _sha256(spec_text(text, job_key))


def criteria_items(text, job_key):
    """The items of the marked `## Factory criteria` (`- [ ]`, `- [x]` or
    `- [X]` lines), each without its box; [] when the section is absent or
    not marked."""
    body = sections(text, job_key)["## Factory criteria"]
    if body is None:
        return []
    out = []
    for line in body.split("\n"):
        m = ITEM.match(line)
        if m:
            out.append(m.group(2))
    return out


def criteria_lines(text, job_key):
    """The whole item lines of the marked `## Factory criteria`, box
    included (the verdict step's criteria.md)."""
    body = sections(text, job_key)["## Factory criteria"]
    return [] if body is None else [line for line in body.split("\n") if ITEM.match(line)]


def open_items(text, job_key):
    """How many `- [ ]` lines the marked `## Factory criteria` holds."""
    body = sections(text, job_key)["## Factory criteria"]
    return 0 if body is None else sum(1 for line in body.split("\n") if OPEN_ITEM.match(line))


# ---------------------------------------------------------------- out/ files

def _worker_bytes(path, cap, prefix):
    """read_worker_file's bytes, its refusals mapped to <prefix>_missing or
    <prefix>_invalid <why>."""
    try:
        return jobs.read_worker_file(path, cap)
    except Refused as r:
        why = str(r).rsplit("reason=", 1)[-1] if "reason=" in str(r) else str(r)
        if why == "missing":
            raise Refused(f"{prefix}_missing")
        raise Refused(f"{prefix}_invalid {why}")


def _utf8(data, prefix):
    try:
        return data.decode("utf-8")
    except UnicodeDecodeError:
        raise Refused(f"{prefix}_invalid not_utf8")


def path_ok(p):
    """D-11's rules for one repository-relative path."""
    if not p or "\0" in p or p.startswith("/") or p.startswith("./") or p.endswith("/") or "\r" in p:
        return False
    return ".." not in p.split("/")


def read_files_txt(path):
    """out/files.txt (D-11): UTF-8, LF, at most 2,000 lines and 256 KiB,
    each line a repository-relative path; duplicates kept once, in order.
    An empty file is valid."""
    text = _utf8(_worker_bytes(path, FILES_TXT_CAP, "files_txt"), "files_txt")
    lines = _lines(text)
    if len(lines) > FILES_TXT_LINES:
        raise Refused("files_txt_invalid too_many_lines")
    out = []
    for i, line in enumerate(lines, 1):
        if not path_ok(line):
            raise Refused(f"files_txt_invalid line={i}")
        if line not in out:
            out.append(line)
    return out


def read_pr_md(path, job_key):
    """out/pr.md (D-10): (title, body)."""
    text = _utf8(_worker_bytes(path, TEXT_OUT_CAP, "pr_md"), "pr_md")
    lines = text.split("\n")
    if not lines or lines[0] != f"<!-- factory-pr job={job_key} -->":
        raise Refused("pr_md_invalid marker")
    if len(lines) < 2 or not lines[1].startswith("# "):
        raise Refused("pr_md_invalid title")
    title = lines[1][2:]
    if not (1 <= len(title) <= PR_TITLE_MAX) or _CONTROL.search(title) or not title.strip():
        raise Refused("pr_md_invalid title")
    if len(lines) < 3 or lines[2] != "":
        raise Refused("pr_md_invalid blank_line")
    body = "\n".join(lines[3:])
    if not body.strip():
        raise Refused("pr_md_invalid body")
    if "\r" in text:
        raise Refused("pr_md_invalid line_end")
    return title, body


def read_text_out(path, prefix):
    """review-body.md or resolution.md: UTF-8, at most 65,536 bytes, one or
    more non-blank lines. prefix: review_body or resolution."""
    text = _utf8(_worker_bytes(path, TEXT_OUT_CAP, prefix), prefix)
    if not text.strip():
        raise Refused(f"{prefix}_invalid empty")
    return text


def replies_lines(data):
    """The line rules of out/replies.jsonl (D-13) applied to its bytes, with
    no body file read: UTF-8, at most 1,000 lines, each one JSON object of
    exactly {"comment_id": <positive integer>, "body_file":
    "replies/<name>"}. Returns the lines as such objects, in order; any fault
    is `replies_invalid line=<n>` (line=0 for bytes that are not UTF-8).
    read_replies_jsonl and the launcher's check_review_out both call it, so
    the two never differ (#359 design-step F-09)."""
    try:
        text = data.decode("utf-8")
    except UnicodeDecodeError:
        raise Refused("replies_invalid line=0")
    lines = _lines(text)
    if len(lines) > REPLIES_LINES:
        raise Refused(f"replies_invalid line={REPLIES_LINES + 1}")
    out = []
    for i, line in enumerate(lines, 1):
        bad = Refused(f"replies_invalid line={i}")
        try:
            obj = json.loads(line)
        except ValueError:
            raise bad
        if not isinstance(obj, dict) or set(obj) != {"comment_id", "body_file"}:
            raise bad
        cid, bf = obj["comment_id"], obj["body_file"]
        if not isinstance(cid, int) or isinstance(cid, bool) or cid <= 0 or not isinstance(bf, str):
            raise bad
        parts = bf.split("/")
        if not path_ok(bf) or len(parts) != 2 or parts[0] != "replies":
            raise bad
        out.append({"comment_id": cid, "body_file": bf})
    return out


def read_replies_jsonl(path, out_dir):
    """out/replies.jsonl (D-13): at most 1,000 lines and 256 KiB, each one
    JSON object {"comment_id": <positive integer>, "body_file":
    "replies/<name>"}, whose body file is a regular UTF-8 file under
    out/replies/ of at most 65,536 bytes with a non-blank line. Any fault is
    `replies_invalid line=<n>`. Every line is checked (replies_lines) before
    any body file is read."""
    try:
        data = jobs.read_worker_file(path, REPLIES_CAP)
    except Refused:
        raise Refused("replies_invalid line=0")
    out = replies_lines(data)
    for i, item in enumerate(out, 1):
        bad = Refused(f"replies_invalid line={i}")
        try:
            jobs.real_dir_or_refuse(os.path.join(out_dir, "replies"), out_dir)
            body = jobs.read_worker_file(os.path.join(out_dir, item["body_file"]), TEXT_OUT_CAP).decode("utf-8")
        except (Refused, UnicodeDecodeError):
            raise bad
        if not body.strip():
            raise bad
    return out


# ---------------------------------------------------------------- the notice

def criteria_line(criteria_commit):
    """D-19's judged-criteria line for a build whose criteria items changed
    (row 20c, D-34)."""
    return (f"The build was judged against the criteria at {criteria_commit[:12]}. It changed the criteria, "
            "so after approval the job builds again and that build is judged against the approved criteria.")


def _fill(template, fills, last):
    """template with each {name} replaced by exact replacement, a line that
    only a placeholder emptied removed, and the `last` placeholder (the
    spec block, worker text) filled after every other one, so text in it is
    never expanded."""
    out = []
    for line in template.split("\n"):
        filled = line
        for k, v in fills.items():
            filled = filled.replace(k, v)
        if filled.strip() == "" and line.strip() != "":
            continue
        out.append(filled)
    text = "\n".join(out)
    for k, v in last.items():
        text = text.replace(k, v)
    return text


def notice_body(job, text, spec_hash_hex, k, criteria_commit=None, spec_file=None):
    """The spec-approval notice (D-19), without the outbox's marker line:
    (1) the D-07 text escaped with escape_ticks only, between fence lines of
    backticks one longer than its longest backtick run and at least three,
    the template filled around it as one EngineText; (2) clean_post once over
    the whole with no length cap; (3) Refused(`notice_unstable`) unless a
    second clean_post leaves it unchanged. With criteria_commit, the body
    holds D-19's judged-criteria line."""
    escaped = fgithub.escape_ticks(text)
    longest = max((len(m.group()) for m in re.finditer(r"`+", escaped)), default=0)
    fence = "`" * max(3, longest + 1)
    # The D-07 text ends with a line end, so the closing fence line follows
    # it directly.
    block = f"{fence}\n{escaped}{'' if escaped.endswith(chr(10)) else chr(10)}{fence}"
    with open(TEMPLATE, encoding="utf-8") as f:
        template = f.read()
    path = spec_file or job.get("spec_file") or "the issue's journal file"
    fills = {"{spec_hash12}": spec_hash_hex[:12], "{spec_hash}": spec_hash_hex, "{qid}": question_id(job, k),
             "{job_key}": str(job.get("key")), "{spec_file}": fgithub.escape_ticks(path),
             # The commit the hash was taken at (D-19); twelve zeros when
             # the job has none yet, so the spec check's length is the
             # posted notice's.
             "{spec_commit12}": (job.get("spec_commit") or "0" * 12)[:12],
             "{criteria_line}": criteria_line(criteria_commit) if criteria_commit else ""}
    body = fgithub.EngineText(_fill(template, fills, {"{spec_block}": block}))
    cleaned = fgithub.clean_post(body, sys.maxsize)
    if fgithub.clean_post(cleaned, sys.maxsize) != cleaned:
        raise Refused("notice_unstable")
    return cleaned


def question_id(job, k):
    """The id of round k's spec question of the job: SPEC-<issue>-<k>. A
    factory holds one job per issue at a time, so no two jobs hold the same
    id, and the terminal answer's lookup by id (J/questions/<id>.json) finds
    one job; the notice, the spec item and both answer forms name it."""
    return f"SPEC-{int(job['issue'])}-{int(k)}"


def current_question_id(job):
    """The spec question the job waits for an answer to: round spec_round + 1
    (the round effect_spec_notice asks) while the job is in
    needs_spec_approval; None in any other state. An answer naming another
    round's id (an earlier notice's) is refused on both answer paths, so it
    cannot redraft a second time."""
    if job.get("state") != "needs_spec_approval":
        return None
    return question_id(job, int(job.get("spec_round") or 0) + 1)


def notice_fits(body):
    """Whether body and a 200-character marker line fit the outbox's
    POST_LIMIT (D-07 step 7)."""
    return len(body) + NOTICE_MARKER_ROOM <= fgithub.POST_LIMIT
