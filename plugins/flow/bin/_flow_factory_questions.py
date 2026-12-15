"""[flow] The engine's question records and the question hold (plan 1c B12,
B13; decisions Q6: the engine owns the hold record).

A job's question record is J/questions/<qid>.json. Intake writes one per
needs-info question (NI-<k>) with job, id, text and round. A worker's
blocking question (q-<time>-<hex>, flow-question.sh's id form) gets one more
set of fields, which write_raised writes when a scan raises it:
  stage         the stage whose worker asked it
  directive     that worker's directive id
  hold          held (the worker polls await), parked, answered or null
  held_since    when the hold began
  polls         the number of await polls the engine has read
  poll_bytes    how far into the io poll record the engine has read
  answer_event  the engine's person_answer event that answered it, or null:
                {"event": "person_answer", "choice": <option number>,
                 "answer": <option text>, "at": <time>} (shape Inferred,
                B13 slice 1; the row 67c handler writes it)

The worker's store is flow-question.sh's: one YAML file per question,
<clone>/<runtime dir>/questions/<id>.yaml. The engine reads it itself
(read_store, scan), never through flow-question.sh, and never follows a link
or reads more than STORE_CAP bytes of a file.

await (cmd_await) runs in the worker, inside its sandbox, where /bin/ps cannot
run (impl-notes "B13 step 0"). So it finds its factory as the wrapper does,
with FLOW_FACTORY_MAIN as the last source (await only; user decision
q-20261126T134923Z-99b25f), judges a lease live from its fields (revoked_at
null, heartbeat_at within leaseSeconds), and takes its job from the one live
lease whose io folder it can write a probe file into (decisions "Free
checks"; the sandbox lets a worker write only its own job's io and state).
It writes only its poll record, <io>/out/await-polls.jsonl, takes no lock
and writes nothing under F.

API:
  QID, STORE_QID            the record id forms; flow-question.sh's id form
  hold_of(paths, job_key, qid) -> dict or None
  read_store(paths, job, only=None) -> Store(records, refused, unreadable)
  scan(paths, job, only=None) -> Scan(questions, refused, unreadable)
  write_raised(paths, job, question, directive=None, stage=None) -> record
  count_polls(paths, job, present, now=None) -> [status line]
  park_due(rec, heartbeat, polls, now=None) -> reason or None
  hint_qid(job), validate_hint(paths, job, qid), launcher_polls(job, rec)
  held_for(paths, job_key, n, directive), store_ids(paths, job)
  unanswered(paths, job, at_start) -> ([qid], unreadable)
  copy_on_terminal(paths, job) -> [status line]
  question_lines(paths, job, qids) -> the resume prompt's question text
  python_bin(paths, interpreter) -> F/python-bin
  redact_token(data) -> data with the read-only token and ghp_ forms as <token>
  cmd_await(argv), cmd_question(argv)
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

import collections
import json
import re
import stat
import subprocess
import time
from datetime import UTC, datetime

import _flow_factory as ff
from _flow_factory import Refused
import _flow_factory_jobs as jobs
from _journal_atomic import JournalAtomicError, _atomic_write

# NI-<k> (intake) or flow-question.sh's id (q-<UTC time>-<6 hex>).
QID = re.compile(r"^(NI-[1-9][0-9]*|q-[0-9]{8}T[0-9]{6}Z-[0-9a-f]{6})\Z")
# flow-question.sh's id pattern (bin/flow-question.sh ID_RE).
STORE_QID = re.compile(r"^q-[0-9]{8}T[0-9]{6}Z-[0-9a-f]{6}\Z")
STORE_NAME = re.compile(r"^(q-[0-9]{8}T[0-9]{6}Z-[0-9a-f]{6})\.yaml\Z")
RECORD_NAME = re.compile(r"^(q-[0-9]{8}T[0-9]{6}Z-[0-9a-f]{6})\.json\Z")
JOB_KEY = re.compile(r"^issue-([1-9][0-9]*)-j[1-9][0-9]*\Z")
JOB_FOLDER = re.compile(r"^issue-([1-9][0-9]*)\Z")
HOLDS = ("held", "parked", "answered", None)
# A record holds a question's text and a few fields; anything larger is not
# one the engine wrote.
RECORD_CAP = 256 * 1024
# A store file larger than this is refused, never partly read (Inferred).
STORE_CAP = 64 * 1024
# Lease files and job files await reads: the engine writes them small.
LEASE_CAP = 64 * 1024
POLLS = "await-polls.jsonl"
# The poll record's cap: askHoldPolls lines of up to 512 bytes, at least
# 64 KiB (Inferred).
POLL_LINE_BYTES = 512
POLL_MIN_CAP = 64 * 1024
LEASE_SECONDS = 180
# The longest --max-seconds await honours in one call.
MAX_WAIT = 600
RUNTIME_DIR_TIMEOUT = 30
# question --prompt: the whole quoted body, the situation and each option
# (spec Failure modes: capped at 4,000).
PROMPT_CAP = 4000
SITUATION_CAP = 2500
OPTION_CAP = 300
CONTROL = re.compile(r"[\x00-\x08\x0b-\x1f\x7f-\x9f]")

Store = collections.namedtuple("Store", "records refused unreadable")
Scan = collections.namedtuple("Scan", "questions refused unreadable")


def _jdir(paths, n):
    return jobs.job_dir(paths, n)


def _why(refusal):
    """The reason=<why> part of a worker_file_refused or
    worker_folder_refused Refused."""
    text = str(refusal)
    return text.rsplit(" reason=", 1)[1] if " reason=" in text else text


def hold_of(paths, job_key, qid):
    """The question record J/questions/<qid>.json of job job_key, or None.

    None when the job key or the qid is not of its form (so neither can name
    another path), when the questions folder or the record is a link, not a
    regular file, larger than RECORD_CAP or not a JSON object, when its hold
    is not one of HOLDS, and when the record's job or id is not job_key or
    qid: a record that names another job is never this job's."""
    if not isinstance(job_key, str) or not isinstance(qid, str):
        return None
    m = JOB_KEY.match(job_key)
    if not m or not QID.match(qid):
        return None
    folder = os.path.join(_jdir(paths, int(m.group(1))), "questions")
    if os.path.islink(folder) or not os.path.isdir(folder):
        return None
    try:
        data = jobs.read_worker_file(os.path.join(folder, qid + ".json"), RECORD_CAP)
    except jobs.Refused:
        return None
    try:
        rec = json.loads(data.decode("utf-8"))
    except (UnicodeDecodeError, ValueError):
        return None
    if not isinstance(rec, dict) or rec.get("job") != job_key or rec.get("id") != qid:
        return None
    if rec.get("hold") not in HOLDS:
        return None
    return rec


def held_ids(paths, job):
    """The ids of job's questions whose hold record is held, with no
    answer_event, for the job's current directive (the `ask <qid>` items of
    next --executor interactive, plan 1c B15), in name order. A linked or
    missing questions folder, or one that cannot be listed, gives none."""
    key = job.get("key") if isinstance(job, dict) else None
    m = JOB_KEY.match(key) if isinstance(key, str) else None
    if not m:
        return []
    folder = os.path.join(_jdir(paths, int(m.group(1))), "questions")
    if os.path.islink(folder) or not os.path.isdir(folder):
        return []
    try:
        names = sorted(os.listdir(folder))
    except OSError:
        return []
    out = []
    for name in names:
        nm = RECORD_NAME.match(name)
        rec = hold_of(paths, key, nm.group(1)) if nm else None
        if rec and rec.get("hold") == "held" and rec.get("answer_event") is None \
                and rec.get("directive") == job.get("directive"):
            out.append(nm.group(1))
    return out


def blocked_ids(job):
    """The question ids a parked job waits for: its blocked_questions when it
    is in needs_human with reason question, else none. Nothing clears
    blocked_questions, so the reason is read too."""
    if not isinstance(job, dict) or job.get("state") != "needs_human" or job.get("reason") != "question":
        return []
    return [q for q in job.get("blocked_questions") or [] if isinstance(q, str) and STORE_QID.match(q)]


def answer_counts(paths, job, qid, stages):
    """Whether an answer to the worker question qid counts for job (decisions
    Q1; plan 1c B14 contract), in one of two cases only: the job is parked
    (blocked_ids) and qid is one of its blocked ids, or the job is in one of
    stages (the worker stages, where question_stored occurs) and qid has this
    job's own hold record for the job's current directive (rows 67c and 67d
    decide the rest; a hold of an earlier stage's directive is refused here,
    as held_ids leaves it out). With paths None the hold cannot be read, so
    the second case does not count."""
    if not isinstance(qid, str) or not STORE_QID.match(qid) or not isinstance(job, dict):
        return False
    if qid in blocked_ids(job):
        return True
    if paths is None or job.get("state") not in stages:
        return False
    rec = hold_of(paths, job.get("key"), qid)
    did = job.get("directive")
    return rec is not None and isinstance(did, str) and rec.get("directive") == did


# ---------------------------------------------------------------- the token

_TOKEN = []


def _keychain_token():
    """The read-only token the Keychain holds for
    flow.factory.worker.ghTokenKeychainService, read once per process; None
    when unset, missing or unreadable."""
    if not _TOKEN:
        token = None
        try:
            service = ff.token_service(jobs.setting)
            if service:
                token, _why_not = ff.read_keychain_token(service)
        except (OSError, ValueError, Refused):
            token = None
        _TOKEN.append(token or None)
    return _TOKEN[0]


def redact_token(data):
    """data (str or bytes) with the read-only token's value and every match
    of GitHub's token forms (SECRET_FORMS[0]) replaced by <token>. The forms
    are replaced even when the Keychain cannot be read. A token the worker
    encoded (reversed, spaced, base64) is not found (a stated residual)."""
    text = isinstance(data, str)
    raw = data.encode("utf-8", "surrogateescape") if text else bytes(data)
    token = _keychain_token()
    if token:
        raw = raw.replace(token.encode("utf-8", "surrogateescape"), b"<token>")
    raw = ff.SECRET_FORMS[0][0].sub(b"<token>", raw)
    return raw.decode("utf-8", "surrogateescape") if text else raw


# ---------------------------------------------------------------- the store

def guarded_env(fdir):
    """The environment for a script run in a job clone (plan 1c B13 contract,
    "The guarded environment"): the engine's git variables, with the hooks
    folder and fsmonitor set through GIT_CONFIG_COUNT, since a script's own
    git gets no -c flags. Writes nothing (the folder names are F's; await
    runs where F cannot be written)."""
    import _flow_factory_git as fgit
    gdir = os.path.join(fdir, "git")
    env = {k: v for k, v in os.environ.items() if k not in fgit.DROPPED_VARS}
    env.pop("PYTHONPATH", None)
    env.update(GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL=os.path.join(gdir, "global.config"),
               GIT_TERMINAL_PROMPT="0", GIT_CONFIG_COUNT="2",
               GIT_CONFIG_KEY_0="core.hooksPath", GIT_CONFIG_VALUE_0=os.path.join(gdir, "empty-hooks"),
               GIT_CONFIG_KEY_1="core.fsmonitor", GIT_CONFIG_VALUE_1="false")
    return env


def worker_tier_env(fdir):
    """guarded_env with the worker's settings tier (map-interactive R11): the
    launcher's worker_env passes FLOW_USER_SETTINGS only when
    flow.factory.worker.extraEnv names it, so without that the worker's
    flow-question.sh reads the user settings file in HOME, and so must the
    engine's lookup of the worker's runtime folder."""
    env = guarded_env(fdir)
    extra = jobs.setting("flow.factory.worker.extraEnv") or []
    if not (isinstance(extra, list) and "FLOW_USER_SETTINGS" in extra):
        env.pop("FLOW_USER_SETTINGS", None)
    return env


def _runtime_dir(paths, clone):
    """(<runtime dir> of the clone, None) or (None, the unreadable reason):
    flow-question.sh's location rule, bin/flow-runtime-dir.sh run with cwd
    the clone, the guarded environment with the worker's settings tier and a
    timeout."""
    try:
        r = subprocess.run([os.path.join(ff.BIN_DIR, "flow-runtime-dir.sh")], cwd=clone, env=worker_tier_env(paths.fdir),
                           stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                           timeout=RUNTIME_DIR_TIMEOUT, check=False)
    except subprocess.TimeoutExpired:
        return None, "question_store_unreadable (the runtime folder lookup timed out)"
    except (OSError, ValueError):
        return None, "question_store_unreadable (the runtime folder lookup did not start)"
    if r.returncode != 0:
        return None, f"question_store_unreadable (the runtime folder lookup exited {r.returncode})"
    try:
        rel = r.stdout.decode("utf-8").strip()
    except UnicodeDecodeError:
        rel = ""
    if not rel or "\n" in rel or os.path.isabs(rel):
        return None, "question_store_unreadable (the runtime folder lookup printed no folder)"
    return rel, None


def read_store(paths, job, only=None, raw=None):
    """Store(records {qid: record}, refused [(name, reason)], unreadable) of
    job's clone store. Every record is a mapping whose id is its file's id;
    no other filter. unreadable names why the store could not be read at all
    (the clone's config changed, the runtime folder lookup failed, PyYAML
    is missing); a store folder that does not exist yet is empty. Each level
    from the clone down to the store folder must be a real folder (a link is
    refused, nothing is created or removed); only names <id>.yaml with the
    store's id pattern are read, each through read_worker_file (STORE_CAP),
    so a link, a FIFO, a device or a larger file is refused, never followed
    or partly read. With only, just that id's file is read. A dict given as
    raw gets each accepted record's file bytes, by id (copy_on_terminal)."""
    import _flow_factory_git as fgit
    clone = job.get("worktree") if isinstance(job, dict) else None
    n = job.get("issue") if isinstance(job, dict) else None
    if not isinstance(clone, str) or not os.path.isabs(clone) or not isinstance(n, int):
        return Store({}, [], "question_store_unreadable (the job names no clone)")
    try:
        st = os.lstat(clone)
    except OSError:
        return Store({}, [], "question_store_unreadable (the clone is missing)")
    if not stat.S_ISDIR(st.st_mode):
        return Store({}, [], "question_store_unreadable (the clone is not a folder)")
    try:
        changed = fgit.config_changed(clone, os.path.join(_jdir(paths, n), "clone-config"))
    except (fgit.GitFailed, OSError) as e:
        return Store({}, [], f"question_store_unreadable (the config compare failed: {e})")
    if changed:
        return Store({}, [], f"clone_config_changed file={changed[0]} key={changed[1]}")
    rel, why = _runtime_dir(paths, clone)
    if why:
        return Store({}, [], why)
    try:
        import yaml
    except ImportError:
        return Store({}, [], "question_store_unreadable (import yaml failed)")
    store = os.path.normpath(os.path.join(clone, rel, "questions"))
    shown = os.path.relpath(store, clone)
    try:
        jobs.real_dir_or_refuse(store, clone)
    except Refused as e:
        if _why(e) == "missing":
            return Store({}, [], None)
        return Store({}, [(shown, _why(e))], None)
    try:
        names = sorted(os.listdir(store))
    except OSError as e:
        return Store({}, [(shown, f"unreadable ({e.strerror})")], None)
    records, refused = {}, []
    for name in names:
        m = STORE_NAME.match(name)
        if not m or (only is not None and m.group(1) != only):
            continue
        qid = m.group(1)
        try:
            data = jobs.read_worker_file(os.path.join(store, name), STORE_CAP)
        except Refused as e:
            refused.append((name, _why(e)))
            continue
        try:
            rec = yaml.safe_load(data.decode("utf-8"))
        except UnicodeDecodeError:
            refused.append((name, "not_utf8"))
            continue
        except yaml.YAMLError:
            refused.append((name, "not_yaml"))
            continue
        if not isinstance(rec, dict):
            refused.append((name, "not_mapping"))
            continue
        if rec.get("id") != qid:
            refused.append((name, "id_mismatch"))
            continue
        records[qid] = rec
        if raw is not None:
            raw[qid] = data
    return Store(records, refused, None)


def _other_job(paths, n, qid):
    """The job key of another job (not issue n) that has a record for qid in
    its J/questions, or None."""
    jroot = os.path.join(paths.fdir, "jobs")
    try:
        names = os.listdir(jroot)
    except OSError:
        return None
    for name in sorted(names):
        m = JOB_FOLDER.match(name)
        if not m or int(m.group(1)) == n:
            continue
        path = os.path.join(jroot, name, "questions", qid + ".json")
        if not os.path.lexists(path):
            continue
        try:
            rec = json.loads(jobs.read_worker_file(path, RECORD_CAP).decode("utf-8"))
            key = rec.get("job") if isinstance(rec, dict) else None
        except (Refused, UnicodeDecodeError, ValueError):
            key = None
        return key if isinstance(key, str) and JOB_KEY.match(key) else name
    return None


def scan(paths, job, only=None):
    """Scan(questions, refused, unreadable): the store's records (read_store)
    that the engine may raise as question_stored: blocking yes, issue the
    job's, status open, and no other job holding a record for the id (that
    id is refused naming the other job). Writes nothing."""
    store = read_store(paths, job, only)
    questions, refused = [], list(store.refused)
    for qid in sorted(store.records):
        rec = store.records[qid]
        if not _raisable(job, rec):
            continue
        other = _other_job(paths, job["issue"], qid)
        if other:
            refused.append((qid, f"other_job={other}"))
            continue
        questions.append(rec)
    return Scan(questions, refused, store.unreadable)


def _raisable(job, rec):
    """T:events.question_stored: a Blocking: yes question of the job's issue
    that is still open (ff.question_blocking: also an unquoted yes)."""
    return ff.question_blocking(rec) and rec.get("issue") == job.get("issue") and rec.get("status") == "open"


def validate_hint(paths, job, qid):
    """(question, None) when the qid the worker's poll record hints at passes
    every check the scan makes (plan 1c B13 contract: the name, size and link
    checks, the clone-config compare, the runtime folder, the parse, blocking
    yes, the job's issue, status open, no record under another job); else
    (None, the reason): the unreadable reason's name, a file refusal's
    reason, missing, not_raised (a soft, another issue's or a closed
    question) or other_job=<key>."""
    if not isinstance(qid, str) or not STORE_QID.match(qid):
        return None, "id"
    store = read_store(paths, job, only=qid)
    if store.unreadable:
        return None, store.unreadable.split(" ", 1)[0]
    for name, why in store.refused:
        # The file itself, or the store folder (named by its path).
        if name == qid + ".yaml" or not STORE_NAME.match(name):
            return None, why
    rec = store.records.get(qid)
    if rec is None:
        return None, "missing"
    if not _raisable(job, rec):
        return None, "not_raised"
    other = _other_job(paths, job["issue"], qid)
    if other:
        return None, f"other_job={other}"
    return rec, None


# ---------------------------------------------------------------- the end

def copy_on_terminal(paths, job):
    """At a terminal state, copy the job's questions from its clone's store
    into J/questions-final/<id>.yaml (plan 1c B13 step 4), so question still
    reads them after the clone is reused or removed. The files are listed
    and read as read_store reads them (name pattern, real folders, through
    read_worker_file with STORE_CAP: a link, a FIFO, a device or a larger
    file is refused, never followed, read in part or waited on); only a
    mapping whose id is its file's and whose issue is the job's is copied
    (Inferred: soft questions too), byte for byte except that redact_token
    has replaced the token runs. Returns the status lines: one per refused
    file, or the reason the store could not be read. A job with no clone, or
    a clone with no store, gives none."""
    clone = job.get("worktree") if isinstance(job, dict) else None
    if not isinstance(clone, str) or not os.path.isabs(clone) or not os.path.isdir(clone) \
            or os.path.islink(clone):
        return []
    raw = {}
    store = read_store(paths, job, raw=raw)
    lines = [f"QUESTION_STORE_REFUSED job={job['key']} file={name} reason={why} at=terminal"
             for name, why in store.refused]
    if store.unreadable:
        lines.append(f"QUESTION_STORE_UNREADABLE job={job['key']} {store.unreadable} at=terminal")
    wanted = [qid for qid in sorted(store.records) if store.records[qid].get("issue") == job.get("issue")]
    if not wanted:
        return lines
    folder = os.path.join(_jdir(paths, job["issue"]), "questions-final")
    try:
        st = os.lstat(folder)
    except FileNotFoundError:
        os.mkdir(folder, 0o700)
        st = os.lstat(folder)
    if stat.S_ISLNK(st.st_mode) or not stat.S_ISDIR(st.st_mode):
        return lines + [f"QUESTION_STORE_REFUSED job={job['key']} file=questions-final reason=not_folder at=terminal"]
    for qid in wanted:
        # read_store decoded these bytes as UTF-8, so the text form writes
        # them back unchanged.
        text = redact_token(raw[qid].decode("utf-8"))
        try:
            _atomic_write(os.path.join(folder, qid + ".yaml"), text)
        except JournalAtomicError as e:
            lines.append(f"QUESTION_STORE_REFUSED job={job['key']} file={qid}.yaml reason=unwritable "
                         f"({' '.join(e.summary.split())}) at=terminal")
    return lines


def question_lines(paths, job, qids):
    """The resume prompt's {question_line} for a row 44 relaunch (plan 1c
    B13 step 5; design execution_model, Prompts: the prompt says which
    question was answered and that the answer is read with flow-question.sh
    get <id>): for each id of qids that has a hold record of the job, a line
    naming it and the command, then its text as the worker stored it, through
    redact_token (the prompt file is kept in J/results), control characters
    as ?, capped at SITUATION_CAP, quoted with "> ", runs of three or more <
    or > neutralised, fenced as UNTRUSTED_WORKER_TEXT. "" when none has."""
    import _flow_factory_text as ftext
    out = []
    for qid in qids if isinstance(qids, list) else []:
        if not isinstance(qid, str) or not STORE_QID.match(qid):
            continue
        rec = hold_of(paths, job.get("key"), qid)
        if rec is None:
            continue
        out.append(f"The question {qid} that this stage stored was answered. "
                   f"Read the answer with: flow-question.sh get {qid}")
        out.append("The question as it was stored:")
        body = ftext._quote(_clean(redact_token(str(rec.get("text") or "")), SITUATION_CAP))
        out += ftext._fence("TEXT", body, prefix="UNTRUSTED_WORKER")[:-1]
    return "\n".join(out)


# ---------------------------------------------------------------- writers

def _questions_dir(paths, n):
    """J/questions of issue n, made when missing; refused when it is a link
    or not a folder."""
    folder = os.path.join(_jdir(paths, n), "questions")
    try:
        st = os.lstat(folder)
    except FileNotFoundError:
        try:
            os.mkdir(folder, 0o700)
        except OSError as e:
            raise Refused(f"worker_folder_refused path={folder} reason=unwritable ({e.strerror})")
        return folder
    except OSError as e:
        raise Refused(f"worker_folder_refused path={folder} reason=unreadable ({e.strerror})")
    if stat.S_ISLNK(st.st_mode):
        raise Refused(f"worker_folder_refused path={folder} reason=link")
    if not stat.S_ISDIR(st.st_mode):
        raise Refused(f"worker_folder_refused path={folder} reason=not_folder")
    return folder


def _write_record(paths, n, rec):
    folder = _questions_dir(paths, n)
    try:
        _atomic_write(os.path.join(folder, rec["id"] + ".json"), json.dumps(rec, sort_keys=True) + "\n")
    except JournalAtomicError as e:
        raise Refused(f"question_record_unwritable qid={rec['id']} {e.summary}")


def write_raised(paths, job, question, directive=None, stage=None):
    """The hold record of a question the scan raises (B12's layout, hold
    null), written under the job's lock before the event is applied; the
    record already there is returned unchanged. A qid another job holds a
    record for is refused (question_store_refused) before anything is
    written. The text is the question's situation through redact_token."""
    n = job["issue"]
    jobs._need_job_lock(n)
    qid = question.get("id")
    if not isinstance(qid, str) or not STORE_QID.match(qid):
        raise Refused(f"question_store_refused qid={qid} reason=id")
    other = _other_job(paths, n, qid)
    if other:
        raise Refused(f"question_store_refused qid={qid} other_job={other}")
    existing = hold_of(paths, job["key"], qid)
    if existing is not None:
        return existing
    if os.path.lexists(os.path.join(_jdir(paths, n), "questions", qid + ".json")):
        raise Refused(f"question_store_refused qid={qid} reason=record_unreadable")
    rec = {"job": job["key"], "id": qid, "text": redact_token(str(question.get("situation") or "")),
           "stage": stage or job.get("state"), "directive": directive or job.get("directive"), "hold": None,
           "held_since": None, "polls": 0, "poll_bytes": 0, "answer_event": None}
    _write_record(paths, n, rec)
    return rec


def set_hold(paths, job, qid, **fields):
    """Update fields of job's hold record for qid under the job's lock and
    return it; None when there is no such record."""
    jobs._need_job_lock(job["issue"])
    rec = hold_of(paths, job["key"], qid)
    if rec is None:
        return None
    rec = dict(rec, **fields)
    _write_record(paths, job["issue"], rec)
    return rec


def _epoch(text):
    if not isinstance(text, str):
        return None
    try:
        return datetime.strptime(text, "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=UTC).timestamp()
    except ValueError:
        return None


def poll_cap():
    return max(jobs.ask_hold_polls() * POLL_LINE_BYTES, POLL_MIN_CAP)


def _lines_for(data, qid):
    """(the number of complete lines of data that name qid, the bytes those
    complete lines take). A last line with no newline is not counted."""
    end = data.rfind(b"\n") + 1
    count = 0
    for line in data[:end].split(b"\n"):
        if not line.strip():
            continue
        try:
            obj = json.loads(line.decode("utf-8"))
        except (UnicodeDecodeError, ValueError):
            continue
        if isinstance(obj, dict) and obj.get("qid") == qid:
            count += 1
    return count, end


def count_polls(paths, job, present, now=None):
    """The engine's poll count at a pass (plan 1c B13 contract), under the
    job's lock: for each held question of the job, the poll record's lines
    for its qid past poll_bytes are added to polls and poll_bytes moves past
    them. The question is parked when the poll record is shorter than
    poll_bytes (truncated or replaced), when read_worker_file refuses it (a
    link, a FIFO, a device, over the cap), at askHoldPolls, at askHoldSeconds
    since held_since, and when present (interactive_presence at this pass)
    is false. Returns one status line per park."""
    n = job["issue"]
    jobs._need_job_lock(n)
    now = time.time() if now is None else now
    folder = os.path.join(_jdir(paths, n), "questions")
    if os.path.islink(folder) or not os.path.isdir(folder):
        return []
    io_dir = job.get("io_dir")
    path = os.path.join(io_dir, "out", POLLS) if isinstance(io_dir, str) else None
    limit, seconds = jobs.ask_hold_polls(), jobs.ask_hold_seconds()
    lines = []
    for name in sorted(os.listdir(folder)):
        m = RECORD_NAME.match(name)
        if not m:
            continue
        qid = m.group(1)
        rec = hold_of(paths, job["key"], qid)
        if rec is None or rec.get("hold") != "held":
            continue
        polls = rec.get("polls") if isinstance(rec.get("polls"), int) and rec["polls"] >= 0 else 0
        start = rec.get("poll_bytes") if isinstance(rec.get("poll_bytes"), int) and rec["poll_bytes"] >= 0 else 0
        reason = None
        try:
            data = jobs.read_worker_file(path, poll_cap()) if path else b""
        except Refused as e:
            data = None
            why = _why(e)
            if why == "missing":
                data = b""
            else:
                lines.append(f"question_store_refused job={job['key']} qid={qid} reason={why}")
                reason = "refused"
        if reason is None and len(data) < start:
            reason = "truncated"
        if reason is None:
            got, used = _lines_for(data[start:], qid)
            polls, start = polls + got, start + used
            held_since = _epoch(rec.get("held_since"))
            if polls >= limit:
                reason = "polls"
            elif held_since is not None and now - held_since >= seconds:
                reason = "seconds"
            elif not present:
                reason = "no_presence"
        fields = {"polls": polls, "poll_bytes": start}
        if reason is not None:
            fields["hold"] = "parked"
            if reason != "refused":
                lines.append(f"question_parked job={job['key']} qid={qid} reason={reason}")
        if fields != {"polls": rec.get("polls"), "poll_bytes": rec.get("poll_bytes")}:
            _write_record(paths, n, dict(rec, **fields))
    return lines


def hint_qid(job):
    """The qid the io poll record's last complete line names when that line
    printed PARK, else None. The record is the worker's: it is only a hint
    of which qid to check, read without following a link or blocking."""
    io_dir = job.get("io_dir") if isinstance(job, dict) else None
    if not isinstance(io_dir, str):
        return None
    try:
        data = jobs.read_worker_file(os.path.join(io_dir, "out", POLLS), poll_cap())
    except Refused:
        return None
    end = data.rfind(b"\n")
    if end < 0:
        return None
    last = data[:end].rsplit(b"\n", 1)[-1]
    try:
        obj = json.loads(last.decode("utf-8"))
    except (UnicodeDecodeError, ValueError):
        return None
    if not isinstance(obj, dict):
        return None
    qid = obj.get("qid")
    if obj.get("printed") != "PARK" or not isinstance(qid, str) or not STORE_QID.match(qid):
        return None
    return qid


def launcher_polls(job, rec):
    """The engine's poll count for rec plus the poll record's lines for its
    qid past poll_bytes. A poll record the reader refuses, or one shorter
    than poll_bytes, counts as askHoldPolls: the engine parks such a hold at
    once."""
    polls = rec.get("polls") if isinstance(rec.get("polls"), int) and rec["polls"] >= 0 else 0
    start = rec.get("poll_bytes") if isinstance(rec.get("poll_bytes"), int) and rec["poll_bytes"] >= 0 else 0
    io_dir = job.get("io_dir")
    try:
        data = jobs.read_worker_file(os.path.join(io_dir, "out", POLLS), poll_cap()) if isinstance(io_dir, str) \
            else b""
    except Refused as e:
        if _why(e) != "missing":
            return jobs.ask_hold_polls()
        data = b""
    if len(data) < start:
        return jobs.ask_hold_polls()
    return polls + _lines_for(data[start:], rec.get("id"))[0]


def _records(paths, job_key, n):
    """[hold record] of every q- record of the job, by id."""
    folder = os.path.join(_jdir(paths, n), "questions")
    if os.path.islink(folder) or not os.path.isdir(folder):
        return []
    out = []
    try:
        names = sorted(os.listdir(folder))
    except OSError:
        return []
    for name in names:
        m = RECORD_NAME.match(name)
        rec = hold_of(paths, job_key, m.group(1)) if m else None
        if rec is not None:
            out.append(rec)
    return out


def held_for(paths, job_key, n, directive):
    """Whether a hold of the job is held for that directive (the launcher's
    stage timeout waits while one is)."""
    return any(r.get("hold") == "held" and r.get("directive") == directive for r in _records(paths, job_key, n))


def store_ids(paths, job):
    """The sorted ids in the job clone's store (questions_at_start), or None
    when the store cannot be read."""
    store = read_store(paths, job)
    if store.unreadable:
        return None
    return sorted(store.records)


def unanswered(paths, job, at_start):
    """The post-stage check (plan 1c B13 contract; person_channels L73):
    ([qid], None) of every Blocking: yes question of the job's issue, open or
    answered, not in at_start (all of them when at_start is None), with no
    engine person_answer event (no hold record, or answer_event null), and of
    every hold of the job that is held with answer_event null; or (None, the
    reason) when the store cannot be read."""
    store = read_store(paths, job)
    if store.unreadable:
        return None, store.unreadable
    bad = set()
    for qid, rec in store.records.items():
        if not ff.question_blocking(rec) or rec.get("issue") != job.get("issue") \
                or rec.get("status") not in ("open", "answered"):
            continue
        if isinstance(at_start, list) and qid in at_start:
            continue
        hold = hold_of(paths, job["key"], qid)
        if hold is None or hold.get("answer_event") is None:
            bad.add(qid)
    for rec in _records(paths, job["key"], job["issue"]):
        if rec.get("hold") == "held" and rec.get("answer_event") is None and STORE_QID.match(rec["id"]):
            bad.add(rec["id"])
    return sorted(bad), None


def python_bin(paths, interpreter):
    """F/python-bin, an engine-made folder (mode 0700, a link or a file there
    refused) holding python3: a two-line script that execs the recorded
    interpreter, written with _atomic_write, mode 0700. A script, not a link:
    a venv's interpreter reached through a link may not find its pyvenv.cfg.
    Rewritten when it names another interpreter."""
    folder = os.path.join(paths.fdir, "python-bin")
    try:
        st = os.lstat(folder)
    except FileNotFoundError:
        st = None
    except OSError as e:
        raise Refused(f"worker_folder_refused path={folder} reason=unreadable ({e.strerror})")
    if st is None:
        try:
            os.mkdir(folder, 0o700)
        except OSError as e:
            raise Refused(f"worker_folder_refused path={folder} reason=unwritable ({e.strerror})")
    elif stat.S_ISLNK(st.st_mode):
        raise Refused(f"worker_folder_refused path={folder} reason=link")
    elif not stat.S_ISDIR(st.st_mode):
        raise Refused(f"worker_folder_refused path={folder} reason=not_folder")
    os.chmod(folder, 0o700)
    script = "#!/bin/sh\nexec '" + interpreter.replace("'", "'\\''") + "' \"$@\"\n"
    path = os.path.join(folder, "python3")
    current = None
    if os.path.isfile(path) and not os.path.islink(path):
        try:
            current = jobs.read_worker_file(path, STORE_CAP).decode("utf-8")
        except (Refused, UnicodeDecodeError):
            current = None
    if current != script:
        try:
            _atomic_write(path, script)
        except JournalAtomicError as e:
            raise Refused(f"worker_folder_refused path={folder} reason=unwritable ({e.summary})")
    os.chmod(path, 0o700)
    return folder


# ---------------------------------------------------------------- await

def _has_record(fdir):
    return bool(fdir) and os.path.isfile(os.path.join(fdir, "probes.json"))


def await_paths():
    """The Paths await serves, found as the wrapper finds F for it: the
    outermost launcher ancestor's factory (none when the ancestry cannot be
    read, as inside the sandbox), else the cwd's; when that F holds no probe
    record, the factory of FLOW_FACTORY_MAIN by the same cwd rule (await
    only). None when none of them holds a record."""
    import _flow_factory_caller as fcaller
    try:
        fdir = fcaller._launcher_dir(fcaller.ancestry())
    except fcaller.AncestryUnreadable:
        fdir = None
    if not fdir:
        fdir = fcaller._cwd_factory_dir()
    if not _has_record(fdir):
        main = os.environ.get("FLOW_FACTORY_MAIN") or ""
        fdir = fcaller._cwd_factory_dir(main) if os.path.isabs(main) and os.path.isdir(main) else None
        if not _has_record(fdir):
            return None
    fdir = os.path.abspath(fdir)
    found = jobs.resolve(cwd=fdir, create=False)
    return jobs.Paths(found.main, fdir, found.plugin)


def _read_json(path, cap):
    try:
        obj = json.loads(jobs.read_worker_file(path, cap).decode("utf-8"))
    except (Refused, UnicodeDecodeError, ValueError):
        return None
    return obj if isinstance(obj, dict) else None


def _lease_seconds():
    value = jobs.setting("flow.factory.leaseSeconds", LEASE_SECONDS)
    return value if isinstance(value, int) and not isinstance(value, bool) and value >= 1 else LEASE_SECONDS


def live_lease_jobs(paths, now=None):
    """[job] for each live lease in F (revoked_at null, heartbeat_at within
    leaseSeconds; judged from its fields alone, since ps cannot run in the
    sandbox), whose directive is its job's current one."""
    now = time.time() if now is None else now
    window = _lease_seconds()
    jroot = os.path.join(paths.fdir, "jobs")
    out = []
    try:
        names = sorted(os.listdir(jroot))
    except OSError:
        return out
    for name in names:
        m = JOB_FOLDER.match(name)
        if not m:
            continue
        n = int(m.group(1))
        ddir = os.path.join(jroot, name, "directives")
        if os.path.islink(os.path.join(jroot, name)) or os.path.islink(ddir) or not os.path.isdir(ddir):
            continue
        job = None
        for lname in sorted(os.listdir(ddir)):
            if not lname.endswith(".lease.json"):
                continue
            lease = _read_json(os.path.join(ddir, lname), LEASE_CAP)
            if not lease or lease.get("revoked_at") is not None:
                continue
            beat = _epoch(lease.get("heartbeat_at"))
            if beat is None or now - beat >= window or beat - now > window:
                continue
            if job is None:
                job = jobs.read_job(paths, n)
            if isinstance(job, dict) and lease.get("directive") == job.get("directive") \
                    and lease.get("directive") == lname[:-len(".lease.json")]:
                out.append(job)
                break
    return out


def _io_writable(io_dir):
    """Whether this process can make a file in io_dir (a real folder): a
    probe file made with O_EXCL and O_NOFOLLOW, then removed."""
    if not isinstance(io_dir, str) or not os.path.isabs(io_dir):
        return False
    try:
        if not stat.S_ISDIR(os.lstat(io_dir).st_mode):
            return False
        probe = os.path.join(io_dir, ".await-probe-%d-%s" % (os.getpid(), os.urandom(4).hex()))
        fd = os.open(probe, os.O_WRONLY | os.O_CREAT | os.O_EXCL | getattr(os, "O_NOFOLLOW", 0), 0o600)
    except OSError:
        return False
    os.close(fd)
    try:
        os.unlink(probe)
    except OSError:
        pass
    return True


def _own_polls(path, qid):
    """The number of lines for qid in the poll record, or None when the
    record is refused (a link, not a regular file, over the cap)."""
    try:
        data = jobs.read_worker_file(path, poll_cap())
    except Refused as e:
        return 0 if _why(e) == "missing" else None
    return _lines_for(data, qid)[0]


def _append_poll(path, line):
    """Append one JSON line to the poll record: never through a link, and
    only to a regular file."""
    out = os.path.dirname(path)
    try:
        if not stat.S_ISDIR(os.lstat(out).st_mode):
            return
        fd = os.open(path, os.O_WRONLY | os.O_APPEND | os.O_CREAT | getattr(os, "O_NOFOLLOW", 0)
                     | getattr(os, "O_NONBLOCK", 0), 0o600)
    except OSError:
        return
    try:
        if stat.S_ISREG(os.fstat(fd).st_mode):
            os.write(fd, (json.dumps(line, sort_keys=True) + "\n").encode("utf-8"))
    except OSError:
        pass
    finally:
        os.close(fd)


def _answered(paths, job, qid, rec):
    """ANSWERED <choice> <text> when the hold is answered and the store's
    answer equals the engine's answer_event; else None."""
    event = rec.get("answer_event") if rec else None
    if not rec or rec.get("hold") != "answered" or not isinstance(event, dict):
        return None
    choice, answer = event.get("choice"), event.get("answer")
    if not isinstance(choice, int) or isinstance(choice, bool) or choice < 1 or not isinstance(answer, str):
        return None
    stored = read_store(paths, job, only=qid).records.get(qid)
    if not stored or stored.get("status") != "answered" or stored.get("answer") != answer:
        return None
    options = stored.get("options")
    if not isinstance(options, list) or len(options) < choice or options[choice - 1] != answer:
        return None
    return f"ANSWERED {choice} {' '.join(CONTROL.sub('?', answer).split())}"


def park_due(rec, heartbeat, polls, now=None):
    """The reason a hold must park now, or None (plan 1c B13 contract): the
    hold is parked; it is null and no heartbeat record exists; it is held
    and askHoldSeconds have passed since held_since; or polls reaches
    askHoldPolls. await passes its own poll lines plus this call; the
    launcher passes the engine's count plus the lines past poll_bytes."""
    now = time.time() if now is None else now
    hold = rec.get("hold") if rec else None
    if hold == "parked":
        return "parked"
    if hold is None and not heartbeat:
        return "no_presence"
    held_since = _epoch(rec.get("held_since")) if rec else None
    if hold == "held" and held_since is not None and now - held_since >= jobs.ask_hold_seconds():
        return "seconds"
    if polls >= jobs.ask_hold_polls():
        return "polls"
    return None


def _decide(paths, job, qid, rec, own, heartbeat):
    if (rec or {}).get("hold") == "parked":
        return "PARK"
    answered = _answered(paths, job, qid, rec)
    if answered:
        return answered
    return "PARK" if park_due(rec, heartbeat, own + 1) else "WAITING"


def _await(argv):
    """The line await prints (ANSWERED <choice> <text>, WAITING or PARK)."""
    args = list(argv)
    max_seconds = 0
    if "--max-seconds" in args:
        i = args.index("--max-seconds")
        if i + 1 >= len(args) or not re.fullmatch(r"[0-9]{1,6}", args[i + 1]):
            return "PARK"
        max_seconds = min(int(args[i + 1]), MAX_WAIT)
        del args[i:i + 2]
    if len(args) != 1 or not STORE_QID.match(args[0]):
        return "PARK"
    qid = args[0]
    paths = await_paths()
    if paths is None or jobs.factory_path_check(paths):
        return "PARK"
    writable = [job for job in live_lease_jobs(paths) if _io_writable(job.get("io_dir"))]
    if len(writable) != 1:
        return "PARK"
    job = writable[0]
    rec = hold_of(paths, job["key"], qid)
    if rec is None and qid not in [q["id"] for q in scan(paths, job, only=qid).questions]:
        # Not a question of this job: no poll line.
        return "PARK"
    poll = os.path.join(job["io_dir"], "out", POLLS)
    heartbeat = os.path.lexists(os.path.join(paths.fdir, "executors", "interactive.json"))
    deadline = time.time() + max_seconds
    while True:
        own = _own_polls(poll, qid)
        printed = "PARK" if own is None else _decide(paths, job, qid, rec, own, heartbeat)
        if printed != "WAITING" or time.time() >= deadline:
            break
        time.sleep(min(0.5, max(0.0, deadline - time.time())))
        rec = hold_of(paths, job["key"], qid) or rec
        heartbeat = os.path.lexists(os.path.join(paths.fdir, "executors", "interactive.json"))
    _append_poll(poll, {"qid": qid, "at": ff.utc_now(), "printed": printed.split(" ", 1)[0]})
    return printed


def cmd_await(argv):
    """await <qid> [--max-seconds <n>]: prints exactly one of ANSWERED
    <choice> <text>, WAITING or PARK, exit 0. Anything it cannot read or
    check gives PARK: a worker stops only on PARK."""
    try:
        printed = _await(argv)
    except Exception:
        # Whatever failed, the worker gets the one line it stops on.
        printed = "PARK"
    print(printed)
    return 0


# ---------------------------------------------------------------- question

def _question_paths():
    """The factory find_factory_dir names (a worker's launcher's, else the
    cwd's); no variable chooses it."""
    import _flow_factory_caller as fcaller
    try:
        fdir, how = fcaller.find_factory_dir()
    except fcaller.AncestryUnreadable:
        fdir, how = None, None
    if how == "launcher" and os.path.isdir(fdir):
        found = jobs.resolve(cwd=fdir, create=False)
        return jobs.Paths(found.main, fdir, found.plugin)
    return jobs.resolve(create=False)


def _find_job(paths, qid):
    jroot = os.path.join(paths.fdir, "jobs")
    try:
        names = sorted(os.listdir(jroot))
    except OSError:
        return None, None
    for name in names:
        m = JOB_FOLDER.match(name)
        if not m:
            continue
        job = jobs.read_job(paths, int(m.group(1)))
        if not isinstance(job, dict):
            continue
        rec = hold_of(paths, job.get("key"), qid)
        if rec is not None:
            return job, rec
    return None, None


def _stored(paths, job, qid):
    """The stored question: from J/questions-final/ once the job is in a
    terminal state, else from the clone's store; None when unreadable."""
    if job.get("state") in jobs.TERMINAL_STATES:
        path = os.path.join(_jdir(paths, job["issue"]), "questions-final", qid + ".yaml")
        try:
            import yaml
            rec = yaml.safe_load(jobs.read_worker_file(path, STORE_CAP).decode("utf-8"))
        except (Refused, ImportError, UnicodeDecodeError, ValueError):
            return None
        except Exception:
            return None
        return rec if isinstance(rec, dict) and rec.get("id") == qid else None
    return read_store(paths, job, only=qid).records.get(qid)


def _clean(text, cap):
    text = CONTROL.sub("?", str(text).replace("\r\n", "\n").replace("\t", " "))
    return text if len(text) <= cap else text[:cap] + " [cut]"


def prompt_lines(stored):
    """The stored question fenced as UNTRUSTED_WORKER_TEXT: the situation and
    the numbered options, the token redacted, control characters as ?,
    each line quoted with "> ", runs of three or more < or > neutralised,
    the body capped at PROMPT_CAP characters."""
    import _flow_factory_text as ftext
    parts = [_clean(redact_token(str(stored.get("situation") or "")), SITUATION_CAP), ""]
    options = stored.get("options") if isinstance(stored.get("options"), list) else []
    for i, option in enumerate(options[:3], 1):
        parts.append(f"{i}. " + " ".join(_clean(redact_token(str(option)), OPTION_CAP).split()))
    body, used = [], 0
    for line in ftext._quote("\n".join(parts)):
        if used + len(line) + 1 > PROMPT_CAP:
            room = PROMPT_CAP - used - 1
            if room > len("> [cut]"):
                body.append(line[:room - len(" [cut]")] + " [cut]")
            break
        body.append(line)
        used += len(line) + 1
    return ftext._fence("TEXT", body, prefix="UNTRUSTED_WORKER")


def notice_lines(stored):
    """The question notice's body for one stored question (plan 1c B14): the
    lines prompt_lines gives, without the empty line after the fence. The
    token is replaced there, once, for the notice and for question --prompt
    alike."""
    return prompt_lines(stored)[:-1]


def cmd_question(argv):
    """question <qid> [--prompt]: one line QUESTION=<qid> job=<key>
    hold=<hold> status=<the store's status> class=<the stored class: decision,
    permission or default, else ->, or with --prompt the stored
    question fenced (prompt_lines). Only reads."""
    args = list(argv)
    prompt = "--prompt" in args
    args = [a for a in args if a != "--prompt"]
    if len(args) != 1:
        sys.stderr.write("flow-factory.sh question: usage: flow-factory.sh question <qid> [--prompt]\n")
        return 2
    qid = args[0]
    if not QID.match(qid):
        raise Refused(f"question_unknown qid={qid}")
    paths = _question_paths()
    job, rec = _find_job(paths, qid)
    if job is None:
        raise Refused(f"question_unknown qid={qid}")
    stored = _stored(paths, job, qid)
    if not prompt:
        status = stored.get("status") if stored else "unreadable"
        hold = rec.get("hold") if rec.get("hold") is not None else "null"
        # The stored class, which the session sets AskUserQuestion's
        # metadata.source from (design interactive_executor L6; plan 1c B18):
        # one of the store's three classes, else "-". The store is the
        # worker's, so no other value is printed.
        qclass = stored.get("class") if stored else None
        qclass = qclass if qclass in ("decision", "permission", "default") else "-"
        print(f"QUESTION={qid} job={job['key']} hold={hold} status={status} class={qclass}")
        return 0
    if not stored:
        raise Refused(f"question_store_unreadable qid={qid}")
    print("\n".join(prompt_lines(stored)), end="\n")
    return 0
