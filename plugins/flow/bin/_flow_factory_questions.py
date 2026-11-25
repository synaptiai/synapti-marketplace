"""[flow] The engine's question records (plan 1c B12; decisions Q6: the engine
owns the hold record).

A job's question record is J/questions/<qid>.json. Intake writes one per
needs-info question (NI-<k>) with job, id, text and round. A worker's
blocking question (q-<time>-<hex>, flow-question.sh's id form) gets one more
set of fields, which phase 1c B13 writes:
  stage         the stage whose worker asked it
  directive     that worker's directive id
  hold          held (the worker polls await), parked, answered or null
  held_since    when the hold began
  polls         the number of await polls the engine has read
  poll_bytes    how far into the io poll record the engine has read
  answer_event  the person_answer event that answered it, or null

This module has the reader only; the writers come with B13.

API:
  QID                       the two id forms a record can have
  hold_of(paths, job_key, qid) -> dict or None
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

import json
import re

import _flow_factory_jobs as jobs

# NI-<k> (intake) or flow-question.sh's id (q-<UTC time>-<6 hex>).
QID = re.compile(r"^(NI-[1-9][0-9]*|q-[0-9]{8}T[0-9]{6}Z-[0-9a-f]{6})$")
JOB_KEY = re.compile(r"^issue-([1-9][0-9]*)-j[1-9][0-9]*$")
HOLDS = ("held", "parked", "answered", None)
# A record holds a question's text and a few fields; anything larger is not
# one the engine wrote.
RECORD_CAP = 256 * 1024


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
    folder = os.path.join(jobs.job_dir(paths, int(m.group(1))), "questions")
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
