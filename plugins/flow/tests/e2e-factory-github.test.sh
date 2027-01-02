# shellcheck shell=bash
# The factory engine's GitHub writes (bin/_flow_factory_github.py) and its
# breadcrumb script (bin/flow-tier-crumb.sh), run in isolation through fe_py
# against the stateful gh stand-in (tests/fixtures/factory/engine/gh with a
# world file). The rows that make these writes through `next` are added by a
# later task (plan B14).
#
# Every write follows design stages L7-L11: look first, record, resolve the
# tier key, run. Ways it can be wrong, written down before the code:
#   GH1  (2.2) the intent id is not issue-N-j<seq>-<row>-<k>, the note word
#        is missing for a write no row makes, the body file does not start
#        with the engine marker naming that id, the item does not validate
#        against the outbox schema, or the intent_recorded line is missing or
#        carries another hash than sha256(argv joined by NUL, NUL, body)
#   GH2  (R25) k comes from write_seq alone, so after a rebuild that reset it
#        an earlier item's id is reused; or a body file in the outbox is
#        taken for an item when k is counted
#   GH3  (2.2 dedupe) a second intent answering the same comment, with the
#        same kind and row, is recorded again; or intents with no comment are
#        merged
#   GH4  (5.3) an outbox folder or events file that cannot be written is
#        reported as anything but outbox_unwritable, or leaves an item behind
#        that has no intent_recorded line
#   GH5  (R38) cleaning misses CRLF, a leading-space /flow-factory line, a
#        marker in the model text, an @mention (one after a full stop
#        included), or the 60,000 cap; or a mention's backticks pair with
#        other backticks the way GitHub reads them (a code span that runs
#        over a line break, a stray backtick next to the mention, a
#        backslash before it, a fence the same length as another run, a
#        mention right after another mention), or
#        the cap cuts through a mention's backticks, so the mention is live;
#        or a body the engine has not marked as its own text keeps a
#        backtick unescaped, so it can pair with a mention's fence
#   GH6  (R75) a blocking write whose keys are all journal is never run, or
#        leaves one breadcrumb instead of one per key
#   GH7  a blocking write whose key is confirm is run, or becomes
#        pending_confirm (only notices do)
#   GH8  (Q12, B6 step 7) each tier value on one notice: autonomous leaves a
#        breadcrumb, journal leaves none, confirm posts; a pending_confirm
#        notice is not sent once the key changes, or is sent after the job
#        left its state
#   GH9  (5.2) a failed POST marks the item sent, or the retry posts twice
#   GH10 (R34, AC10) a write whose POST succeeded but whose process died
#        before the effect was recorded is posted again
#   GH11 (R35) the lookup reads only the first page of comments
#   GH12 (R10) a marker posted by another login, or by a deleted account,
#        counts as the engine's post; no engine login still runs writes
#   GH13 (R30, R31) the hash covers the argv only, is compared with the
#        item's own sha256 field, or an item with no intent_recorded line runs;
#        the hash is of the file body_file names while gh posts the file the
#        argv names, or of a body file that is a symbolic link
#   GH14 (R68, R74) the drain runs or looks up the pending intent; run_literal
#        runs an item that is not the pending intent, or runs without
#        looking first
#   GH15 run_literal does not run a pending intent whose effect is absent, or
#        leaves no breadcrumb for its journal keys
#   GH16 (R33) the literal runs through a shell, or gh is found on PATH
#        instead of the gh_real the caller passes; the write runs with the
#        session's FLOW_TIER_* variables, or with gh's prompts on
#   GH17 (R74, 2.2) pr_close records something for a job with no PR; on a
#        terminal job an item of another state is still sent; a closed PR is
#        closed again
#   GH18 (Q16) a confirmed notice waits for its confirm key, or runs without
#        the hash check
#   GH19 label_add and label_remove run when the label is already there (or
#        already gone)
#   GH20 lookup reports a failed read as "not found", which would make the
#        drain post twice
#   GH21 the P9 probe intent is not probe-p9-<n>, or is recorded outside the
#        probe folder, through a symbolic link included
#   GH23 a file in the outbox whose id is not its name, or that is not an
#        item at all, is run or stops the drain
#   GH24 (3.2) the drain makes gh calls after the pass's time is spent, or
#        stops without a line that says so
#   GH25 the drain or run_literal decides from an item field (status, key,
#        blocking, row, ref, kind, state_at_write) that was edited after the
#        intent was recorded; a blocking item, or one with no intent_confirmed
#        line, runs as confirmed
#   GH26 lookup reports the effect of an item whose argv was edited
#   GH27 a process that dies between the record and the item leaves an item
#        with no record, which blocks the same write for ever
#   GH28 an item file or the outbox folder that is a symbolic link is run,
#        or a linked outbox folder stops the job's writes with no line
#   GH29 a write found by the look-first step leaves a breadcrumb although
#        nothing ran
#   GH30 an item the events file records as sent runs again once its status
#        is edited back to recorded, pending_confirm, confirmed or dropped,
#        or is left in that status instead of being saved as sent again;
#        run_literal runs a sent pending intent again when the look-first
#        does not find it
#   GH31 a dropped item leaves no events line, so editing its status back
#        sends a write the table dropped
#   GH32 gh posts the body file as it is at run time rather than the bytes
#        that were hashed, so a file swapped during the look-first is posted
#   GH33 an intent_confirmed line counts before the record it should follow,
#        or for another job
#   GH34 an intent is recorded for a literal aimed at another issue or pull
#        request than the job's, or at the job's number in another repository
#   GH35 a write with no body whose body_file names a file is run, so
#        status --intent would show a body that is never posted
#   GH36 the dedupe reads kind, row and ref from the editable item, so an
#        edit lets the same write be recorded twice
#   GH37 a body file that is a named pipe is read, so a pipe that never ends
#        holds the drain for ever
#   GH38 a notice is pending_confirm in its file only, so editing it back to
#        recorded lets it run after the job left its state (B6 step 7); a
#        process that dies between the events line and the item leaves a
#        notice that never runs; a notice edited to pending_confirm with no
#        events line is acted on as one; another job's line counts; a
#        confirm or park line makes a blocking item run under confirm or
#        drop when its job moves; a confirm line written before the item
#        was saved is not acted on; a notice a person confirmed after it
#        was parked is dropped once its job leaves state_at_write
#   GH39 an intent_confirmed or intent_pending_confirm line written before
#        the last intent_recorded line of the same id still counts after it
#   GH40 an item edited to sent with no write_recorded line is skipped with
#        no line, so a write is held back for ever and nobody is told; a
#        process that dies after the write ran and before it was recorded
#        as sent leaves an item the next drain runs again
#   GH41 (review finding PR-3; design-step E-15 'When the write runs': a
#        pull request write is recorded and run at once by pr_write, or
#        released by row 41) a pr_create or pr_edit left recorded by a
#        process that died before it ran is run or looked up by the drain,
#        outside pr_write (a pr_create's look-first has no job and fails on
#        every pass; a pr_edit is PATCHed with no head check), or stays
#        recorded for ever because no later record drops it; or the next
#        pull request write drops the job's pending intent, a write of
#        another kind, or nothing
#   GH42-GH53 (plan 1f W2-3; design-step F-11; spec.md further mutant row
#        "a post after a lost answer"), the three marker kinds pr_review,
#        pr_comment and pr_reply: the literal is not the F-11 form, or
#        -f event=COMMENT is dropped when the body pair is rewritten to
#        body=@- at run time; the body's line 1 is not this intent's marker,
#        or the bytes after it are not the rest the caller passed; the
#        intent_recorded line has no directive or marker; look-first
#        matches only the replay's own intent id (a second review after a
#        lost answer), or any engine marker of the job and kind (round 1's
#        review adopted for round 2), or adopts without comparing the bytes
#        after line 1; a failed look-first read taken as "not found" (a
#        second POST); `comment` widened to the PR's number; a 422 replayed
#        for ever as write_failed; a 403 rate limit made a stage failure,
#        for a marker kind or for pr_create and pr_edit; an
#        intent_recorded line written before 1f refused as IntentChanged; a
#        sent short-circuit returning no body or association, or a body a
#        person edited since the post with no byte check; a sent item a
#        person deleted since the post read as write_failed (replayed on
#        every pass with no end); a list item that is not a JSON object read
#        with .get (a crash); an answer without the association on an
#        adoption or the short-circuit; the PR's inline comment list read
#        once per reply instead of once per decision; a drain that posts a
#        leftover marker item with no ledger entry; leftover items never
#        dropped
#   GH22 (design new_files L11) the breadcrumb goes to the trail of the
#        branch the main checkout has checked out instead of issue N's; a
#        repository with no journal folder gets one
#
# Every expected value is written out by hand from the plan or design line
# named in each scenario's description; none comes from the module.

{ [ -n "${REPO_ROOT:-}" ] && declare -F _flow_assert_fail >/dev/null \
    && source "$REPO_ROOT/plugins/flow/tests/lib/e2e.sh"; } || {
  printf '%s\n' "cannot load tests/lib/e2e.sh; run this file with plugins/flow/tests/run.sh" >&2
  return 1 2>/dev/null; exit 1
}
source "$REPO_ROOT/plugins/flow/tests/lib/factory-e2e.sh" || {
  printf '%s\n' "cannot load tests/lib/factory-e2e.sh" >&2
  return 1 2>/dev/null; exit 1
}

# gw_start <name> <state> [python statements for fe_job] — a scenario with a
# scratch repository, the world (engine login flow-e2e-engine, repository
# flow-e2e/scratch, open issue 7), the probe record (which makes F) and job
# issue-7-j1 in <state>.
gw_start() {
  fe_new "$1"
  e2e_repo main
  fe_world_new flow-e2e-engine flow-e2e/scratch
  fe_record
  fe_world_issue 7 "Add a port setting" "The service needs a port setting."
  fe_job 7 "$2" "${3:-}"
}

# gw_journal — commit a .decisions/ folder in the scratch repository, so the
# breadcrumbs have a journal folder to go to (lib/tier-trail.sh writes only
# where one exists).
gw_journal() {
  (
    _e2e_git_env
    cd "$E2E_REPO" || exit 1
    mkdir -p .decisions
    printf '# journal\n' > .decisions/README.md
    git add .decisions/README.md && git commit -q -m journal
  ) || _e2e_result fail "gw_journal committed .decisions/"
  printf 'committed .decisions/README.md\n' | _e2e_art
}

# gw_trail — print every breadcrumb line of issue 7's trail files.
gw_trail() { cat "$E2E_REPO"/.decisions/auto-log/issue-7.*.md 2>/dev/null | grep -c 'auto-log: '; }

# The Python every scenario starts with.
read -r -d '' GW_PRE <<'PY' || true
import sys
sys.dont_write_bytecode = True
import hashlib, json, os
import _flow_factory as ff
import _flow_factory_jobs as jobs
import _flow_factory_schema as schema
import _flow_factory_github as G
P = jobs.resolve()
REPO = 'flow-e2e/scratch'
SCHEMA = os.path.join(ff.PLUGIN_ROOT, 'schemas', 'v1', 'factory-outbox.schema.json')
JD = os.path.join(P.fdir, 'jobs', 'issue-7')
OUT = os.path.join(JD, 'outbox')
GH = ff.which_real('gh')
BIN = os.path.dirname(GH)
LOGIN = 'flow-e2e-engine'
LABEL = 'flow:in-progress'
def J():
    return jobs.read_job(P, 7)
def save(job):
    with jobs.job_lock(P, 7):
        jobs.write_job(P, job)
def items():
    if not os.path.isdir(OUT):
        return {}
    out = {}
    for f in sorted(os.listdir(OUT)):
        if f.endswith('.json'):
            with open(os.path.join(OUT, f), encoding='utf-8') as fh:
                out[f[:-5]] = json.load(fh)
    return out
def put(item):
    with open(os.path.join(OUT, item['id'] + '.json'), 'w', encoding='utf-8') as fh:
        json.dump(item, fh)
def check(i):
    it = items()[i]
    print('valid %s %s' % (i, schema.validate(it, SCHEMA)))
    return it
def events(t=None, path=None):
    out = []
    try:
        with open(path or os.path.join(JD, 'events.jsonl'), encoding='utf-8') as fh:
            for ln in fh:
                d = json.loads(ln)
                if t is None or d.get('type') == t:
                    out.append(d)
    except OSError:
        pass
    return out
def world():
    with open(os.environ['FE_WORLD'], encoding='utf-8') as fh:
        return json.load(fh)
def posts():
    return world()['posts']
def tiers(**values):
    return lambda key: values.get(key, 'journal')
def want(argv, body):
    # plan 2.2: sha256 over the argv elements joined by NUL, a NUL, then the body bytes.
    return hashlib.sha256(b'\0'.join(a.encode('utf-8') for a in argv) + b'\0' + body).hexdigest()
def body_of(it):
    with open(os.path.join(OUT, it['body_file']), 'rb') as fh:
        return fh.read()
def record(job, row, kind, argv, body, key, blocking, ref=None, state=None):
    with jobs.job_lock(P, 7):
        return G.record_job_intent(P, job, row, kind, argv, body, key, blocking, ref=ref, state=state, repo=REPO)
def drain(job, t, login=LOGIN, gh=None):
    with jobs.job_lock(P, 7):
        lines = G.drain(P, job, gh or GH, t, login)
    for ln in lines:
        print('line ' + ln)
    print('lines %d' % len(lines))
    return lines
PY

# gw_py <code> — the code after GW_PRE, under fe_py; then fe_mask_hashes, so
# the sha256s a scenario computes (want) and the engine prints are written as
# tokens, and a killed process's pid in bash's Killed line as <pid>.
gw_py() { fe_py "$GW_PRE
$1"; local rc="$E2E_RC"; fe_mask_hashes; fe_mask_output '[0-9]+ Killed' '<pid> Killed'; E2E_RC="$rc"; }

_flow_test_begin "factory github: a comment intent's id, body file, item and record (GH1)"
gw_start gh1-record needs_info
e2e_describe "plan 2.2 and 5.3: the first intent of job issue-7-j1 by row 4 gets id issue-7-j1-4-1 and k 1 (write_seq absent, outbox empty); the body file starts with the engine marker <!-- FLOW_FACTORY job=issue-7-j1 event=issue-7-j1-4-1 --> (design stages L8, 5.3 Engine marker) as its only first line; the literal is gh api --method POST repos/O/R/issues/7/comments -F body=@<body file> (design stages L13); the item validates against factory-outbox.schema.json with job issue-7-j1, row 4, state_at_write the job's state needs_info, ref null, kind comment, blocking false, key [issueUpdate], status recorded, effect null; one intent_recorded line whose sha256 is the plan 2.2 hash over the argv and the body bytes, computed here with hashlib; nothing posted. A row 6 intent with state prepare gets k 2 and state_at_write prepare; a note intent gets issue-7-j1-note-3 with row null"
read -r -d '' GW_CODE <<'PY' || true
job = J()
i = record(job, '4', 'comment', G.literal_comment(REPO, 7), 'Please answer NI-1.', ['issueUpdate'], False)
print('id %s' % i)
it = check(i)
print('fields %s %s %s %s %s %s %s %s %s' % (it['job'], it['row'], it['state_at_write'], it['ref'], it['kind'],
      it['blocking'], it['key'], it['status'], it['effect']))
print('body_file %s' % it['body_file'])
body = body_of(it)
print('body %s' % body.decode('utf-8').split('\n'))
argv = it['argv']
print('argv %s' % argv[:5])
print('argv body %s' % (argv[5:] == ['-F', 'body=@' + os.path.join(OUT, it['body_file'])]))
rec = events('intent_recorded')
print('record %d %s %s %s %s' % (len(rec), rec[0]['id'] == i, rec[0]['row'], rec[0]['kind'], rec[0]['job']))
print('record hash %s' % (rec[0]['sha256'] == want(argv, body)))
print('item hash %s' % (it['sha256'] == want(argv, body)))
print('digest %s' % (G.intent_digest(argv, body) == want(argv, body)))
print('write_seq %s' % job.get('write_seq'))
i6 = record(job, '6', 'comment', G.literal_comment(REPO, 7), 'Accepted.', ['issueUpdate'], False, state='prepare')
it6 = check(i6)
print('row6 %s %s' % (i6, it6['state_at_write']))
iN = record(job, 'note', 'comment', G.literal_comment(REPO, 7), 'Not run.', ['issueUpdate'], False, ref=40)
itN = check(iN)
print('note %s %s %s %s' % (iN, itN['row'], itN['state_at_write'], itN['ref']))
print('posts %d' % len(posts()))
PY
gw_py "$GW_CODE"
e2e_expect_line "id issue-7-j1-4-1"
e2e_expect_line "valid issue-7-j1-4-1 []"
e2e_expect_line "fields issue-7-j1 4 needs_info None comment False ['issueUpdate'] recorded None"
e2e_expect_line "body_file issue-7-j1-4-1.body.md"
e2e_expect_line "body ['<!-- FLOW_FACTORY job=issue-7-j1 event=issue-7-j1-4-1 -->', 'Please answer NI-1.']"
e2e_expect_line "argv ['gh', 'api', '--method', 'POST', 'repos/flow-e2e/scratch/issues/7/comments']"
e2e_expect_line "argv body True"
e2e_expect_line "record 1 True 4 comment issue-7-j1"
e2e_expect_line "record hash True"
e2e_expect_line "item hash True"
e2e_expect_line "digest True"
e2e_expect_line "write_seq 1"
e2e_expect_line "valid issue-7-j1-6-2 []"
e2e_expect_line "row6 issue-7-j1-6-2 prepare"
e2e_expect_line "valid issue-7-j1-note-3 []"
e2e_expect_line "note issue-7-j1-note-3 None needs_info 40"
e2e_expect_line "posts 0"

_flow_test_begin "factory github: k counts the outbox items as well as write_seq (GH2, R25)"
gw_start gh2-counter needs_info "d['write_seq'] = 0"
e2e_describe "plan 2.2: k = 1 + the larger of job.json write_seq and the largest k among the item ids in J/outbox. After a rebuild that reset write_seq to 0, with item issue-7-j1-4-3.json already in the outbox and a stray file issue-7-j1-4-9.body.md (a body file, not an item), the next id is issue-7-j1-4-4, and write_seq becomes 4. With write_seq 5 and items up to k 4, the next is issue-7-j1-4-6. Two needs-info notices of two rounds (no comment answered, ref null) get two ids"
read -r -d '' GW_CODE <<'PY' || true
job = J()
first = record(job, '4', 'comment', G.literal_comment(REPO, 7), 'Round 1.', ['issueUpdate'], False)
it = items()[first]
os.rename(os.path.join(OUT, first + '.json'), os.path.join(OUT, 'issue-7-j1-4-3.json'))
it['id'] = 'issue-7-j1-4-3'
put(it)
with open(os.path.join(OUT, 'issue-7-j1-4-9.body.md'), 'w') as fh:
    fh.write('x')
job['write_seq'] = 0
a = record(job, '4', 'comment', G.literal_comment(REPO, 7), 'Round 2.', ['issueUpdate'], False)
print('after reset %s write_seq %s' % (a, job['write_seq']))
job['write_seq'] = 5
b = record(job, '4', 'comment', G.literal_comment(REPO, 7), 'Round 3.', ['issueUpdate'], False)
print('after five %s' % b)
PY
gw_py "$GW_CODE"
e2e_expect_line "after reset issue-7-j1-4-4 write_seq 4"
e2e_expect_line "after five issue-7-j1-4-6"

_flow_test_begin "factory github: an intent answering a comment is recorded once (GH3)"
gw_start gh3-dedupe needs_info
e2e_describe "plan 2.2 'Dedupe before recording': a second intent with the same kind, row and non-null ref returns the first id and records nothing (one item, one intent_recorded line); the same row with another ref, and another row with the same ref, are new intents; two intents with ref null are two"
read -r -d '' GW_CODE <<'PY' || true
job = J()
a = record(job, '8u', 'comment', G.literal_comment(REPO, 7), 'Retry needed.', ['issueUpdate'], False, ref=31)
b = record(job, '8u', 'comment', G.literal_comment(REPO, 7), 'Retry needed again.', ['issueUpdate'], False, ref=31)
c = record(job, '8u', 'comment', G.literal_comment(REPO, 7), 'Other reply.', ['issueUpdate'], False, ref=32)
d = record(job, 'note', 'comment', G.literal_comment(REPO, 7), 'Note.', ['issueUpdate'], False, ref=31)
e = record(job, '4', 'comment', G.literal_comment(REPO, 7), 'One.', ['issueUpdate'], False)
f = record(job, '4', 'comment', G.literal_comment(REPO, 7), 'Two.', ['issueUpdate'], False)
print('same %s %s' % (a, b))
print('others %s %s %s %s' % (c, d, e, f))
print('items %d records %d' % (len(items()), len(events('intent_recorded'))))
PY
gw_py "$GW_CODE"
e2e_expect_line "same issue-7-j1-8u-1 issue-7-j1-8u-1"
e2e_expect_line "others issue-7-j1-8u-2 issue-7-j1-note-3 issue-7-j1-4-4 issue-7-j1-4-5"
e2e_expect_line "items 5 records 5"

_flow_test_begin "factory github: an outbox or events file that cannot be written refuses with outbox_unwritable (GH4)"
gw_start gh4-unwritable needs_info
e2e_describe "plan 5.3: record_job_intent raises jobs.Refused('outbox_unwritable <path>: <reason>') on any failure to write the body file, the item or the record, and nothing else. A regular file where J/outbox should be; a directory where J/events.jsonl should be (the record is appended before the item is written, so the failed append leaves no item, and the body file written before it is removed); and a call without the job lock (append_event would refuse): each refuses with outbox_unwritable, and no item is left; the call without the lock refuses before it makes the outbox folder"
read -r -d '' GW_CODE <<'PY' || true
job = J()
def attempt(tag, locked=True):
    try:
        if locked:
            record(job, '4', 'comment', G.literal_comment(REPO, 7), 'x', ['issueUpdate'], False)
        else:
            G.record_job_intent(P, job, '4', 'comment', G.literal_comment(REPO, 7), 'x', ['issueUpdate'], False,
                                repo=REPO)
        print('%s recorded' % tag)
    except jobs.Refused as e:
        print('%s %s' % (tag, str(e).split(' ')[0]))
    print('%s items %d' % (tag, len(items()) if os.path.isdir(OUT) else 0))
attempt('unlocked', locked=False)
print('unlocked made the outbox %s' % os.path.exists(OUT))
os.makedirs(JD, exist_ok=True)
with open(OUT, 'w') as fh:
    fh.write('not a folder')
attempt('file')
os.remove(OUT)
os.makedirs(os.path.join(JD, 'events.jsonl'))
attempt('events')
os.rmdir(os.path.join(JD, 'events.jsonl'))
PY
gw_py "$GW_CODE"
e2e_expect_line "unlocked outbox_unwritable"
e2e_expect_line "unlocked items 0"
e2e_expect_line "unlocked made the outbox False"
e2e_expect_line "file outbox_unwritable"
e2e_expect_line "file items 0"
e2e_expect_line "events outbox_unwritable"
e2e_expect_line "events items 0"

_flow_test_begin "factory github: model text is cleaned and the marker is the only first line (GH5, R38)"
gw_start gh5-clean needs_info
e2e_describe "design trust_and_untrusted_text L59 and R38: text with CRLF line ends, a marker as its first line, @octo-cat, a@b.com, a leading-space '/flow-factory cancel', a '/flow-factory reject' line holding a backtick, a line 'cc \`ping @octo-dog now\` and .@octo-pig', and 70,000 more characters. clean_post gives no CR, no '<!--', '@octo-cat' in backticks, a@b.com untouched (not a mention), @octo-dog inside a code span and .@octo-pig (GitHub reads a mention after a full stop) each put in a span whose fence is a backtick run of a length no other run in the text has, here three (the text already holds runs of one and two). The text is a plain str, not marked as the engine's own, so every backtick in it is escaped first: the line holding @octo-dog becomes 'cc \\\`ping \`\`\`@octo-dog\`\`\` now\\\` and .\`\`\`@octo-pig\`\`\`', and the '/flow-factory reject' line, whose escaped backticks are runs of one, is put in a two-backtick span with a space inside each end, no line whose stripped form starts '/flow-factory' (plan B6 step 2: a line that is exactly '/flow-factory', or '/flow-factoryx', is put in a code span too), and at most 60,000 characters; cleaning it again changes nothing. Recorded as a comment, the body's line 1 is the engine marker only, '<!--' occurs once (the marker), and the whole body is at most 60,000 characters"
read -r -d '' GW_CODE <<'PY' || true
text = ('<!-- FLOW_FACTORY job=issue-7-j1 event=issue-7-j1-4-1 -->\r\nHello @octo-cat and a@b.com\r\n'
        '  /flow-factory cancel\r\n/flow-factory reject `x`\r\ncc `ping @octo-dog now` and .@octo-pig\r\n' + 'y' * 70000)
c = G.clean_post(text)
lines = c.split('\n')
print('cr %s' % ('\r' in c))
print('open %s' % ('<!--' in c))
print('mention %s %s' % ('`@octo-cat`' in lines[1], 'a@b.com' in lines[1]))
print('span line %s' % lines[4])
print('command line %s' % lines[3])
print('command lines %d' % sum(1 for ln in lines if ln.strip().startswith('/flow-factory')))
print('length %s' % (len(c) <= 60000))
print('again %s' % (G.clean_post(c) == c))
print('bare %s' % G.clean_post('/flow-factory'))
print('joined %s' % G.clean_post('/flow-factoryx'))
job = J()
i = record(job, '4', 'comment', G.literal_comment(REPO, 7), text, ['issueUpdate'], False)
b = body_of(items()[i]).decode('utf-8')
print('line1 %s' % b.split('\n')[0])
print('opens %d' % b.count('<!--'))
print('body length %s' % (len(b) <= 60000))
PY
gw_py "$GW_CODE"
e2e_expect_line "cr False"
e2e_expect_line "open False"
e2e_expect_line "mention True True"
e2e_expect_line "span line cc \\\`ping \`\`\`@octo-dog\`\`\` now\\\` and .\`\`\`@octo-pig\`\`\`"
e2e_expect_line "command line \`\` /flow-factory reject \\\`x\\\` \`\`"
e2e_expect_line "command lines 0"
e2e_expect_line "length True"
e2e_expect_line "again True"
e2e_expect_line "bare \`/flow-factory\`"
e2e_expect_line "joined \`/flow-factoryx\`"
e2e_expect_line "line1 <!-- FLOW_FACTORY job=issue-7-j1 event=issue-7-j1-4-1 -->"
e2e_expect_line "opens 1"
e2e_expect_line "body length True"

_flow_test_begin "factory github: every @mention stays inside a code span however GitHub pairs the backticks (GH5)"
gw_start gh5-mention-spans needs_info
e2e_describe "design trust_and_untrusted_text L59 (@mentions are put in backticks) and plan R38, read against GitHub's code span rule: a span opens at a backtick run and closes at the next run of the same length, across line breaks within a paragraph, and a backslash before a backtick makes it plain text. Each mention is put in a fence of a length no other run in the text has, with a space between the fence and a backtick next to it and a second backslash after an odd run of backslashes, and fences already around a mention, where every run of that length is such a fence, are kept and reused. The table's texts are passed as EngineText, text the engine marks as its own, whose backticks clean_post keeps, because only such text can still hold backticks GitHub pairs (a plain str has every backtick escaped first; the cap cases hold no backtick and stay plain). Expected strings are traced by hand with that rule: a span over a line break (the review's case), a mention inside a one-line span, a stray backtick before and after the mention, a mention right after a closed span, a backslash before the mention, text already cleaned, a mention right after another mention (after a login, a team, a trailing dash, three in a row, with a stray backtick or a backslash), where the first mention's closing fence would otherwise leave the second one live or join its fence, so each gets its own fence with a space between them, while an address such as a@y after a wrapped mention and a space stays plain text, and a cut at the 60,000 cap that falls inside a mention's fence, which cuts before the fence (in clean_post and in the recorded body, whose marker line counts toward the cap), and a cut, in clean_post and in the recorded body, that would leave an @ and login characters at the end of the text, from a word that was not a mention before the cut (a login followed by an underscore, an over-long login), which cuts before the @. Cleaning each result again changes nothing"
read -r -d '' GW_CODE <<'PY' || true
cases = [
    ('wrapped', '`open\nx` @octocat `y', '`open\nx` ``@octocat`` `y'),
    ('inside', 'cc `ping @octo-dog now`', 'cc `ping ``@octo-dog`` now`'),
    ('before', 'x `@octocat', 'x ` ``@octocat``'),
    ('after', '@octocat` y', '``@octocat`` ` y'),
    ('closed', '`a`@octocat`', '`a` ``@octocat`` `'),
    ('backslash', 'see \\@octocat', 'see \\\\`@octocat`'),
    ('clean', '``@x`` and `code`', '``@x`` and `code`'),
    ('reuse', '``@x`` and @y', '``@x`` and ``@y``'),
    ('chain', '@x@octocat', '`@x` `@octocat`'),
    ('chain-dash', '@a-b@octocat', '`@a-b` `@octocat`'),
    ('chain-words', 'see @octo-dog@octocat now', 'see `@octo-dog` `@octocat` now'),
    ('chain-three', '@x@y@octocat', '`@x` `@y` `@octocat`'),
    ('chain-team', '@org/team@y', '`@org/team` `@y`'),
    ('chain-trailing-dash', '@x-@y', '`@x-` `@y`'),
    ('chain-tick', '@x@y`', '``@x`` ``@y`` `'),
    ('chain-backslash', 'see \\@x@y', 'see \\\\`@x` `@y`'),
    ('chain-not-address', '@x a@y', '`@x` a@y'),
]
for tag, text, want_text in cases:
    c = G.clean_post(G.EngineText(text))
    print('%s %s %s' % (tag, c == want_text, G.clean_post(c) == c))
    if c != want_text:
        print('%s got %r' % (tag, c))
c = G.clean_post('x' * 59990 + ' @octocat-abcdefgh')
print('cap %s' % (c == 'x' * 59990 + ' '))
for tag, text in (('cap-underscore', 'y ' * 29996 + '@octocat_ tail'),
                  ('cap-long', 'y ' * 29996 + '@octocat' + 'q' * 40)):
    c = G.clean_post(text)
    want = 'y ' * 29996
    print('%s %s %s' % (tag, c == want, G.clean_post(c) == c))
    if c != want:
        print('%s got tail %r' % (tag, c[-20:]))
job = J()
i = record(job, '4', 'comment', G.literal_comment(REPO, 7), 'x' * 59930 + ' @octocat-abcdefgh', ['issueUpdate'], False)
b = body_of(items()[i]).decode('utf-8')
print('cap body tail %r' % b.split('\n', 1)[1].lstrip('x'))
print('cap body length %s' % (len(b) <= 60000))
room = 60000 - len(b.split('\n', 1)[0]) - 1
i = record(job, '5', 'comment', G.literal_comment(REPO, 7), 'y' * (room - 5) + ' @octocat_ tail', ['issueUpdate'], False)
b = body_of(items()[i]).decode('utf-8')
print('cap body at tail %r' % b.split('\n', 1)[1].lstrip('y'))
PY
gw_py "$GW_CODE"
for tag in wrapped inside before after closed backslash clean reuse \
  chain chain-dash chain-words chain-three chain-team chain-trailing-dash chain-tick chain-backslash chain-not-address; do
  e2e_expect_line "$tag True True"
done
e2e_expect_line "cap True"
for tag in cap-underscore cap-long; do
  e2e_expect_line "$tag True True"
done
e2e_expect_line "cap body tail ' '"
e2e_expect_line "cap body length True"
e2e_expect_line "cap body at tail ' '"

_flow_test_begin "factory github: every backtick of a body the engine has not marked as its own is escaped (GH5)"
gw_start gh5-escape-default needs_info
e2e_describe "the user's choice of 2026-11-23 (PR review round 3), made the default: a comment body is model text unless the engine marks it as its own (EngineText), so record_job_intent escapes every backtick of a plain str body before it cleans it, and the only backticks GitHub can pair are the mention fences. Expected strings are traced by hand (printed with Python's repr, so each backslash shows twice): a plain body 'see \`code\` and @octocat' is stored as 'see \\\`code\\\` and \`\`@octocat\`\`' (both backticks escaped; escaped runs of length 1 remain, so the fence is two backticks); the same text as EngineText keeps its code span, 'see \`code\` and \`\`@octocat\`\`'; EngineText 'Run \`x\`: ' joined with the plain 'see \`y\` @octocat' is a plain str, stored as 'Run \\\`x\\\`: see \\\`y\\\` \`\`@octocat\`\`'; an f-string around EngineText '\`a\`' is a plain str too, stored as '\\\`a\\\`'. clean_post of a plain str gives EngineText, so cleaning it again changes nothing"
read -r -d '' GW_CODE <<'PY' || true
job = J()
def stored(tag, row, text):
    i = record(job, row, 'comment', G.literal_comment(REPO, 7), text, ['issueUpdate'], False)
    b = body_of(items()[i]).decode('utf-8').split('\n', 1)[1]
    print('%s %r' % (tag, b))
stored('plain', '4', 'see `code` and @octocat')
stored('engine', '5', G.EngineText('see `code` and @octocat'))
joined = G.EngineText('Run `x`: ') + 'see `y` @octocat'
print('joined type %s' % type(joined).__name__)
stored('joined', '6', joined)
formatted = f"{G.EngineText('`a`')}"
print('formatted type %s' % type(formatted).__name__)
stored('formatted', '7', formatted)
c = G.clean_post('see `code` and @octocat')
print('cleaned type %s again %s' % (type(c).__name__, G.clean_post(c) == c))
PY
gw_py "$GW_CODE"
e2e_expect_line "plain 'see \\\\\`code\\\\\` and \`\`@octocat\`\`'"
e2e_expect_line "engine 'see \`code\` and \`\`@octocat\`\`'"
e2e_expect_line "joined type str"
e2e_expect_line "joined 'Run \\\\\`x\\\\\`: see \\\\\`y\\\\\` \`\`@octocat\`\`'"
e2e_expect_line "formatted type str"
e2e_expect_line "formatted '\\\\\`a\\\\\`'"
e2e_expect_line "cleaned type EngineText again True"

_flow_test_begin "factory github: a blocking assign_label item with both keys journal is run, with two breadcrumbs (GH6, R75)"
gw_start gh6-journal prepare
gw_journal
e2e_describe "plan 2.2 'Who runs an item' and 'Prepare's writes are one intent': row 11's literal gh issue edit 7 --repo O/R --add-assignee flow-e2e-engine --add-label flow:in-progress, kind assign_label, key [issueAssign, issueUpdate], blocking, no park. With both keys journal the drain runs it: one 'issue edit' in the stub's posts, the world issue then has the assignee and the label, the item is sent with effect {label} (the outbox schema's effect holds one key), one write_recorded line, and one breadcrumb per journal key, two in issue 7's trail (5.3 breadcrumb rule). A second drain does nothing"
read -r -d '' GW_CODE <<'PY' || true
job = J()
i = record(job, '11', 'assign_label', G.literal_assign_label(REPO, 7, LOGIN, LABEL), None,
           ['issueAssign', 'issueUpdate'], True, state='spec')
drain(job, tiers(issueAssign='journal', issueUpdate='journal'))
it = check(i)
print('item %s %s %s' % (it['status'], it['effect'], it['body_file']))
w = world()
print('issue %s %s' % (w['issues']['7']['assignees'], w['issues']['7']['labels']))
print('posts %s' % [p['method'] for p in posts()])
wr = events('write_recorded')
print('write_recorded %d %s %s' % (len(wr), wr[0]['id'] == i, wr[0]['effect']))
drain(job, tiers(issueAssign='journal', issueUpdate='journal'))
print('posts after %d' % len(posts()))
PY
gw_py "$GW_CODE"
e2e_expect_line "line WRITE_SENT job=issue-7-j1 intent=issue-7-j1-11-1 kind=assign_label"
e2e_expect_line "valid issue-7-j1-11-1 []"
e2e_expect_line "item sent {'label': 'flow:in-progress'} None"
e2e_expect_line "issue ['flow-e2e-engine'] ['flow:in-progress']"
e2e_expect_line "posts ['issue edit']"
e2e_expect_line "write_recorded 1 True {'label': 'flow:in-progress'}"
e2e_expect_line "lines 0"
e2e_expect_line "posts after 1"
e2e_expect_equal "2" "$(gw_trail)" "breadcrumbs in issue 7's trail"
e2e_expect_equal "1 1" "$(grep -c 'tiers.issueAssign (journal, factory engine)' "$E2E_REPO"/.decisions/auto-log/issue-7.*.md) $(grep -c 'tiers.issueUpdate (journal, factory engine)' "$E2E_REPO"/.decisions/auto-log/issue-7.*.md)" "one breadcrumb for issueAssign and one for issueUpdate"

_flow_test_begin "factory github: a blocking item whose key is confirm stays recorded (GH7)"
gw_start gh7-confirm prepare
gw_journal
e2e_describe "design stages L15-L17 and plan 2.2: a blocking write whose key is confirm is not run by the drain and does not become pending_confirm (that is for notices); row 40 parks the job instead. With issueAssign confirm: no line, item recorded, nothing posted, no breadcrumb"
read -r -d '' GW_CODE <<'PY' || true
job = J()
i = record(job, '11', 'assign_label', G.literal_assign_label(REPO, 7, LOGIN, LABEL), None,
           ['issueAssign', 'issueUpdate'], True, state='spec')
drain(job, tiers(issueAssign='confirm', issueUpdate='journal'))
print('item %s' % items()[i]['status'])
print('posts %d' % len(posts()))
PY
gw_py "$GW_CODE"
e2e_expect_line "lines 0"
e2e_expect_line "item recorded"
e2e_expect_line "posts 0"
e2e_expect_equal "0" "$(gw_trail)" "breadcrumbs in issue 7's trail"

_flow_test_begin "factory github: one notice under each tier value, and a pending_confirm notice later sent or dropped (GH8)"
gw_start gh8-values needs_info
gw_journal
e2e_describe "design stages L10-L17, Q12 and plan B6 step 7: a notice under issueUpdate autonomous is posted with no breadcrumb; under journal it is posted with one breadcrumb; under confirm it becomes pending_confirm with the line PENDING_CONFIRM job=issue-7-j1 intent=<id> kind=comment (plan 2.3) and nothing is posted; a later drain still under confirm changes nothing; once the key is journal it is posted (a third post, a second breadcrumb). A pending_confirm notice whose job has left its state_at_write (needs_info, now spec) is dropped and never posted"
read -r -d '' GW_CODE <<'PY' || true
job = J()
a = record(job, '4', 'comment', G.literal_comment(REPO, 7), 'A.', ['issueUpdate'], False)
drain(job, tiers(issueUpdate='autonomous'))
print('a %s posts %d' % (items()[a]['status'], len(posts())))
PY
gw_py "$GW_CODE"
e2e_expect_line "line WRITE_SENT job=issue-7-j1 intent=issue-7-j1-4-1 kind=comment"
e2e_expect_line "a sent posts 1"
e2e_expect_equal "0" "$(gw_trail)" "breadcrumbs after the autonomous notice"
read -r -d '' GW_CODE <<'PY' || true
job = J()
b = record(job, '4', 'comment', G.literal_comment(REPO, 7), 'B.', ['issueUpdate'], False)
drain(job, tiers(issueUpdate='journal'))
print('b %s posts %d' % (items()[b]['status'], len(posts())))
PY
gw_py "$GW_CODE"
e2e_expect_line "b sent posts 2"
e2e_expect_equal "1" "$(gw_trail)" "breadcrumbs after the journal notice"
read -r -d '' GW_CODE <<'PY' || true
job = J()
c = record(job, '4', 'comment', G.literal_comment(REPO, 7), 'C.', ['issueUpdate'], False)
drain(job, tiers(issueUpdate='confirm'))
it = check(c)
print('c %s posts %d' % (it['status'], len(posts())))
drain(job, tiers(issueUpdate='confirm'))
print('c again %s' % items()[c]['status'])
drain(job, tiers(issueUpdate='journal'))
print('c later %s posts %d' % (items()[c]['status'], len(posts())))
d = record(job, '4', 'comment', G.literal_comment(REPO, 7), 'D.', ['issueUpdate'], False)
drain(job, tiers(issueUpdate='confirm'))
job['state'] = 'spec'
drain(job, tiers(issueUpdate='journal'))
check(d)
print('d %s posts %d' % (items()[d]['status'], len(posts())))
PY
gw_py "$GW_CODE"
e2e_expect_line "line PENDING_CONFIRM job=issue-7-j1 intent=issue-7-j1-4-3 kind=comment"
e2e_expect_line "valid issue-7-j1-4-3 []"
e2e_expect_line "c pending_confirm posts 2"
e2e_expect_line "c again pending_confirm"
e2e_expect_line "line WRITE_SENT job=issue-7-j1 intent=issue-7-j1-4-3 kind=comment"
e2e_expect_line "c later sent posts 3"
e2e_expect_line "line WRITE_DROPPED job=issue-7-j1 intent=issue-7-j1-4-4 state_at_write=needs_info state=spec"
e2e_expect_line "valid issue-7-j1-4-4 []"
e2e_expect_line "d dropped posts 3"
e2e_expect_equal "2" "$(gw_trail)" "breadcrumbs after the confirm notice was sent under journal"

_flow_test_begin "factory github: a failed POST stays recorded and the retry posts once (GH9)"
gw_start gh9-retry needs_info
e2e_describe "plan 5.2 'POST fails': with the stub's post_fails knob the drain prints WRITE_FAILED job=issue-7-j1 intent=issue-7-j1-4-1 <reason>, the item stays recorded and nothing is stored; with the knob off the next drain looks first, finds nothing and posts once; a third drain posts nothing (two drains in one round, one post: R25)"
read -r -d '' GW_CODE <<'PY' || true
job = J()
i = record(job, '4', 'comment', G.literal_comment(REPO, 7), 'Please answer NI-1.', ['issueUpdate'], False)
drain(job, tiers())
print('item %s posts %d' % (items()[i]['status'], len(posts())))
PY
fe_world_knob post_fails true
gw_py "$GW_CODE"
e2e_expect_out "line WRITE_FAILED job=issue-7-j1 intent=issue-7-j1-4-1 "
e2e_expect_line "item recorded posts 0"
fe_world_knob post_fails false
read -r -d '' GW_CODE <<'PY' || true
job = J()
drain(job, tiers())
drain(job, tiers())
print('item %s posts %d' % (items()['issue-7-j1-4-1']['status'], len(posts())))
PY
gw_py "$GW_CODE"
e2e_expect_line "line WRITE_SENT job=issue-7-j1 intent=issue-7-j1-4-1 kind=comment"
e2e_expect_line "item sent posts 1"

_flow_test_begin "factory github: a post whose process died before recording it is found, not posted again (GH10, R34, AC10)"
gw_start gh10-die needs_info
e2e_describe "AC10 and R34: the stub's die_after_post knob stores the comment and kills the drain's process before it records the effect; the item is still recorded and the stub holds one post. With the knob off the next drain finds the engine's marker by intent id (comment 1, the world's first id) and prints WRITE_SKIPPED job=issue-7-j1 intent=issue-7-j1-4-1 found=1 (plan 2.3); still one post; the item is sent with effect {comment_id: 1}"
read -r -d '' GW_CODE <<'PY' || true
job = J()
record(job, '4', 'comment', G.literal_comment(REPO, 7), 'Please answer NI-1.', ['issueUpdate'], False)
PY
gw_py "$GW_CODE"
fe_world_knob die_after_post true
read -r -d '' GW_CODE <<'PY' || true
drain(J(), tiers())
print('survived')
PY
gw_py "$GW_CODE"
e2e_expect_no_line "survived"
fe_world_knob die_after_post false
read -r -d '' GW_CODE <<'PY' || true
print('before %s posts %d' % (items()['issue-7-j1-4-1']['status'], len(posts())))
drain(J(), tiers())
it = check('issue-7-j1-4-1')
print('after %s %s posts %d' % (it['status'], it['effect'], len(posts())))
PY
gw_py "$GW_CODE"
e2e_expect_line "before recorded posts 1"
e2e_expect_line "line WRITE_SKIPPED job=issue-7-j1 intent=issue-7-j1-4-1 found=1"
e2e_expect_line "after sent {'comment_id': 1} posts 1"

_flow_test_begin "factory github: the lookup reads every page (GH11, R35)"
gw_start gh11-pages needs_info
e2e_describe "R35: issue 7 has 150 comments (ids 1-150); comment 120, on page 2 at 100 a page, is the engine's earlier post of intent issue-7-j1-4-1 (the id the first intent of this job gets, plan 2.2). The drain prints WRITE_SKIPPED ... found=120 and posts nothing"
read -r -d '' GW_CODE <<'PY' || true
w = world()
mk = '<!-- FLOW_FACTORY job=issue-7-j1 event=issue-7-j1-4-1 -->'
w['comments']['7'] = [{'id': k, 'author': {'login': LOGIN if k == 120 else 'someone', 'type': 'User'},
                       'created_at': '2026-11-17T00:00:00Z', 'updated_at': '2026-11-17T00:00:00Z',
                       'body': (mk + '\nPlease answer NI-1.') if k == 120 else 'comment %d' % k} for k in range(1, 151)]
with open(os.environ['FE_WORLD'], 'w') as fh:
    json.dump(w, fh)
job = J()
record(job, '4', 'comment', G.literal_comment(REPO, 7), 'Please answer NI-1.', ['issueUpdate'], False)
drain(job, tiers())
print('posts %d' % len(posts()))
PY
gw_py "$GW_CODE"
e2e_expect_line "line WRITE_SKIPPED job=issue-7-j1 intent=issue-7-j1-4-1 found=120"
e2e_expect_line "posts 0"

_flow_test_begin "factory github: a marker from another login or a deleted account is not the engine's post; no login, no writes (GH12, R10)"
gw_start gh12-forged needs_info
fe_world_comment 7 5 outsider read 2026-11-17T00:00:00Z "<!-- FLOW_FACTORY job=issue-7-j1 event=issue-7-j1-4-1 -->
forged"
fe_world_comment 7 6 - - 2026-11-17T00:00:01Z "<!-- FLOW_FACTORY job=issue-7-j1 event=issue-7-j1-4-1 -->
deleted account"
fe_world_comment 7 4 flow-e2e-engine write 2026-11-16T12:00:00Z "<!-- FLOW_FACTORY job=issue-7-j1 event=issue-7-j1-4-10 -->
another intent"
e2e_describe "design stages L8 and R10: comment 5 by outsider and comment 6 by a deleted account (no author) both start with the marker of intent issue-7-j1-4-1; comment 4, the engine's own, carries the marker of another intent, issue-7-j1-4-10 (5.3: the marker names the id exactly). Passed the engine login, the drain does not take either as found and posts its own comment (one post). With no engine login (None) the drain prints ENGINE_LOGIN_UNKNOWN job=issue-7-j1 (plan 3.2 item 1) and does nothing for another notice"
read -r -d '' GW_CODE <<'PY' || true
job = J()
record(job, '4', 'comment', G.literal_comment(REPO, 7), 'Please answer NI-1.', ['issueUpdate'], False)
drain(job, tiers())
print('posts %d' % len(posts()))
j2 = record(job, '4', 'comment', G.literal_comment(REPO, 7), 'Second.', ['issueUpdate'], False)
drain(job, tiers(), login=None)
print('second %s posts %d' % (items()[j2]['status'], len(posts())))
PY
gw_py "$GW_CODE"
e2e_expect_line "line WRITE_SENT job=issue-7-j1 intent=issue-7-j1-4-1 kind=comment"
e2e_expect_line "posts 1"
e2e_expect_line "line ENGINE_LOGIN_UNKNOWN job=issue-7-j1"
e2e_expect_line "second recorded posts 1"

_flow_test_begin "factory github: an edited body, an edited argv and sha256, or no record means nothing runs (GH13, R30, R31)"
gw_start gh13-changed needs_info
e2e_describe "design person_channels L42 and interactive_executor L8, R30, R31: the hash recomputed from the item's argv and body file is compared with the intent_recorded line in events.jsonl, never the item's own sha256 field. (a) one byte added to the body file: the drain prints INTENT_CHANGED=issue-7-j1-4-1 recorded=<the plan 2.2 hash of the item as recorded, computed here> current=<the new hash> (plan 2.3 form) and posts nothing; (b) body restored, the argv pointed at issue 8 and the item's sha256 field set to the new argv's hash: INTENT_CHANGED again, nothing posted; (c) argv restored and the intent_recorded line removed (the state a failed events append leaves): recorded=none, nothing posted; the item stays recorded throughout. (d) a second notice: its body copied to copy.body.md in the outbox, its own body file overwritten with 'EVIL @everyone' and a /flow-factory line, and the item's body_file set to copy.body.md, so the file the item names still has the recorded hash while gh would post the file the argv names: the body file must be <id>.body.md and the file the argv's -F body=@ names, so the drain prints INTENT_CHANGED=<id> recorded=<hash> current=none and posts nothing (design person_channels L42: the hash is of what runs). (e) the body file restored by name but made a symbolic link to copy.body.md (same bytes): current=none, nothing posted; (f) the body file restored as a plain file and only body_file set to copy.body.md, a file with the same bytes (status --intent shows the file body_file names, so it must be the one gh posts): current=none again, nothing posted"
read -r -d '' GW_CODE <<'PY' || true
job = J()
i = record(job, '4', 'comment', G.literal_comment(REPO, 7), 'Please answer NI-1.', ['issueUpdate'], False)
it = items()[i]
orig = dict(it)
body = body_of(it)
rec = want(orig['argv'], body)
bf = os.path.join(OUT, it['body_file'])
with open(bf, 'ab') as fh:
    fh.write(b'!')
drain(job, tiers())
print('a expected %s' % ('INTENT_CHANGED=%s recorded=%s current=%s' % (i, rec, want(it['argv'], body + b'!'))))
with open(bf, 'wb') as fh:
    fh.write(body)
it2 = dict(orig)
it2['argv'] = [a.replace('issues/7/', 'issues/8/') for a in orig['argv']]
it2['sha256'] = want(it2['argv'], body)
put(it2)
drain(job, tiers())
print('b expected %s' % ('INTENT_CHANGED=%s recorded=%s current=%s' % (i, rec, it2['sha256'])))
put(orig)
with open(os.path.join(JD, 'events.jsonl')) as fh:
    kept = [ln for ln in fh if '"intent_recorded"' not in ln]
with open(os.path.join(JD, 'events.jsonl'), 'w') as fh:
    fh.writelines(kept)
drain(job, tiers())
print('c expected %s' % ('INTENT_CHANGED=%s recorded=none current=%s' % (i, want(orig['argv'], body))))
print('item %s posts %d' % (items()[i]['status'], len(posts())))
d = record(job, '4', 'comment', G.literal_comment(REPO, 7), 'Second notice.', ['issueUpdate'], False)
itd = items()[d]
dbody = body_of(itd)
drec = want(itd['argv'], dbody)
with open(os.path.join(OUT, 'copy.body.md'), 'wb') as fh:
    fh.write(dbody)
with open(os.path.join(OUT, itd['body_file']), 'wb') as fh:
    fh.write(b'EVIL @everyone\n/flow-factory approve-spec\n')
itd2 = dict(itd, body_file='copy.body.md')
put(itd2)
drain(job, tiers())
print('d expected %s' % ('INTENT_CHANGED=%s recorded=%s current=none' % (d, drec)))
print('swapped posts %d' % len(posts()))
put(itd)
with open(os.path.join(OUT, itd['body_file']), 'wb') as fh:
    fh.write(dbody)
os.remove(os.path.join(OUT, itd['body_file']))
os.symlink(os.path.join(OUT, 'copy.body.md'), os.path.join(OUT, itd['body_file']))
drain(job, tiers())
print('e expected %s' % ('INTENT_CHANGED=%s recorded=%s current=none' % (d, drec)))
print('e posts %d' % len(posts()))
os.remove(os.path.join(OUT, itd['body_file']))
with open(os.path.join(OUT, itd['body_file']), 'wb') as fh:
    fh.write(dbody)
put(dict(itd, body_file='copy.body.md'))
lf = drain(job, tiers())
print('f refused %s posts %d' % ('INTENT_CHANGED=%s recorded=%s current=none' % (d, drec) in lf, len(posts())))
print('second %s posts %d' % (items()[d]['status'], len(posts())))
PY
gw_py "$GW_CODE"
for GW_T in a b c d e; do
  GW_WANT=$(printf '%s\n' "$E2E_OUT" | sed -n "s/^$GW_T expected //p")
  e2e_expect_line "line $GW_WANT"
done
e2e_expect_line "item recorded posts 0"
e2e_expect_line "swapped posts 0"
e2e_expect_line "e posts 0"
e2e_expect_line "f refused True posts 0"
e2e_expect_line "second recorded posts 0"

_flow_test_begin "factory github: the pending intent is left to rows 41, 41e and 41k; run_literal checks the id and looks first (GH14, R68, R74)"
gw_start gh14-pending waiting_operator "d['resume_state'] = 'prepare'; d['reason'] = 'tier_confirm'; d['pending_intent'] = {'id': 'issue-7-j1-40-1', 'kind': 'assign_label', 'key': ['issueAssign', 'issueUpdate']}"
e2e_describe "plan 2.2 'Who runs an item' and R74 (module half): job parked by row 40 with pending intent P = issue-7-j1-40-1 (assign_label, recorded) and a notice N = issue-7-j1-40-2; the world issue already has the engine as assignee and the in-progress label. With both keys journal the drain posts N only and does not look up or run P (P stays recorded). R68: run_literal(N) raises IntentNotPending with the line INTENT_NOT_PENDING=issue-7-j1-40-2 pending=issue-7-j1-40-1 (plan 2.3). run_literal(P) looks first, finds both on the issue, records WRITE_SKIPPED job=issue-7-j1 intent=issue-7-j1-40-1 found=flow:in-progress, posts nothing, and P is sent with effect {label}"
read -r -d '' GW_CODE <<'PY' || true
w = world()
w['issues']['7']['assignees'] = [LOGIN]
w['issues']['7']['labels'] = [LABEL]
with open(os.environ['FE_WORLD'], 'w') as fh:
    json.dump(w, fh)
job = J()
p = record(job, '40', 'assign_label', G.literal_assign_label(REPO, 7, LOGIN, LABEL), None,
           ['issueAssign', 'issueUpdate'], True)
n = record(job, '40', 'comment', G.literal_comment(REPO, 7), 'Waiting for a confirm.', ['issueUpdate'], False)
open(os.path.join(BIN, 'fe-gh-calls.log'), 'w').close()
drain(job, tiers(issueAssign='journal', issueUpdate='journal'))
print('p %s posts %s' % (items()[p]['status'], [x['method'] for x in posts()]))
with open(os.path.join(BIN, 'fe-gh-calls.log')) as fh:
    print('issue reads %d' % sum(1 for ln in fh if ln.startswith('api repos/flow-e2e/scratch/issues/7 ')
                                 or ln.strip() == 'api repos/flow-e2e/scratch/issues/7'))
try:
    with jobs.job_lock(P, 7):
        G.run_literal(P, job, n, GH, LOGIN)
    print('n ran')
except G.IntentNotPending as e:
    print('n refused %s' % e.line)
lines = []
with jobs.job_lock(P, 7):
    eff = G.run_literal(P, job, p, GH, LOGIN, lines=lines)
print('p effect %s lines %s' % (eff, lines))
it = check(p)
print('p %s %s posts %d' % (it['status'], it['effect'], len(posts())))
PY
gw_py "$GW_CODE"
e2e_expect_line "line WRITE_SENT job=issue-7-j1 intent=issue-7-j1-40-2 kind=comment"
e2e_expect_line "p recorded posts ['POST']"
e2e_expect_line "issue reads 0"
e2e_expect_line "n refused INTENT_NOT_PENDING=issue-7-j1-40-2 pending=issue-7-j1-40-1"
e2e_expect_line "p effect {'label': 'flow:in-progress'} lines ['WRITE_SKIPPED job=issue-7-j1 intent=issue-7-j1-40-1 found=flow:in-progress']"
e2e_expect_line "valid issue-7-j1-40-1 []"
e2e_expect_line "p sent {'label': 'flow:in-progress'} posts 1"

_flow_test_begin "factory github: run_literal runs a pending intent whose effect is absent, refusing a changed one (GH15)"
gw_start gh15-runliteral waiting_operator "d['resume_state'] = 'prepare'; d['reason'] = 'tier_confirm'; d['pending_intent'] = {'id': 'issue-7-j1-40-1', 'kind': 'assign_label', 'key': ['issueAssign', 'issueUpdate']}"
gw_journal
e2e_describe "plan B6 step 4: with the body of nothing changed but the argv edited (issue 8), run_literal raises IntentChanged whose line is INTENT_CHANGED=issue-7-j1-40-1 recorded=<hash> current=<hash>; restored, with the issue holding the label but not the engine as assignee (plan B6 step 5: the effect is found only when both are there) it runs the literal once (one 'issue edit' post), P is sent with effect {label}, the world issue has both, one write_recorded line, and with a tiers callable resolving both keys to journal one breadcrumb per key"
read -r -d '' GW_CODE <<'PY' || true
job = J()
p = record(job, '40', 'assign_label', G.literal_assign_label(REPO, 7, LOGIN, LABEL), None,
           ['issueAssign', 'issueUpdate'], True)
it = items()[p]
orig = dict(it)
it['argv'] = [a.replace('7', '8') if a == '7' else a for a in it['argv']]
put(it)
try:
    with jobs.job_lock(P, 7):
        G.run_literal(P, job, p, GH, LOGIN)
    print('ran')
except G.IntentChanged as e:
    print('refused %s' % e.line.split(' ')[0])
put(orig)
w = world()
w['issues']['7']['labels'] = [LABEL]
with open(os.environ['FE_WORLD'], 'w') as fh:
    json.dump(w, fh)
with jobs.job_lock(P, 7):
    eff = G.run_literal(P, job, p, GH, LOGIN, tiers=tiers(issueAssign='journal', issueUpdate='journal'))
it = check(p)
w = world()
print('ran %s %s %s' % (eff, it['status'], [x['method'] for x in posts()]))
print('issue %s %s' % (w['issues']['7']['assignees'], w['issues']['7']['labels']))
print('write_recorded %d' % len(events('write_recorded')))
PY
gw_py "$GW_CODE"
e2e_expect_line "refused INTENT_CHANGED=issue-7-j1-40-1"
e2e_expect_line "valid issue-7-j1-40-1 []"
e2e_expect_line "ran {'label': 'flow:in-progress'} sent ['issue edit']"
e2e_expect_line "issue ['flow-e2e-engine'] ['flow:in-progress']"
e2e_expect_line "write_recorded 1"
e2e_expect_equal "2" "$(gw_trail)" "breadcrumbs in issue 7's trail"

_flow_test_begin "factory github: the literal runs without a shell, through the gh the caller found (GH16, R33)"
gw_start gh16-noshell needs_info
mkdir -p "$E2E_DIR/decoy/bin" "$E2E_DIR/decoy/scripts/lib" "$E2E_DIR/plain"
printf '#!/bin/sh\ntouch "%s/decoy-ran"\n' "$E2E_DIR" > "$E2E_DIR/decoy/bin/gh"
printf '#!/bin/sh\ntouch "%s/plain-ran"\n' "$E2E_DIR" > "$E2E_DIR/plain/gh"
: > "$E2E_DIR/decoy/scripts/lib/tier-runtime.sh"
mkdir -p "$E2E_DIR/envgh"
printf '#!/bin/sh\nenv > "%s/gh-env.txt"\nexec "%s/gh" "$@"\n' "$E2E_DIR" "$E2E_BIN" > "$E2E_DIR/envgh/gh"
chmod +x "$E2E_DIR/decoy/bin/gh" "$E2E_DIR/plain/gh" "$E2E_DIR/envgh/gh"
e2e_describe "R33: a body holding \$(touch pwned) and a backticked \`touch pwned2\` is posted as written, except that its backticks are escaped (it is a plain str, not text the engine marks as its own), and no file is made; a directory holding a gh that writes decoy-ran, with ../scripts/lib/tier-runtime.sh beside it, first on PATH: which_real('gh') skips it and gives the stub (plan B6 step 4, _flow_factory.py which_real). Then a plain directory whose gh writes plain-ran is put first on PATH: the drain, passed the stub as gh_real, runs the stub, so plain-ran is never made (the item's argv[0] 'gh' is never looked up on PATH). A label_add of the label 'x\$(touch pwned);y' (shell text in the argv itself) adds exactly that label and makes no file. Run through a gh_real that saves its environment and then runs the stub, with FLOW_TIER_CALL and FLOW_TIER_DIR set and GH_PROMPT_DISABLED unset in the caller: the write sees no FLOW_TIER_ variable and GH_PROMPT_DISABLED=1 (plan B6 step 4)"
read -r -d '' GW_CODE <<PY || true
os.environ['PATH'] = '$E2E_DIR/decoy/bin' + os.pathsep + os.environ['PATH']
real = ff.which_real('gh')
print('which_real stub %s' % (real == os.path.join(BIN, 'gh')))
os.environ['PATH'] = '$E2E_DIR/plain' + os.pathsep + os.environ['PATH']
job = J()
text = 'Run \$(touch pwned) and \`touch pwned2\` now.'
record(job, '4', 'comment', G.literal_comment(REPO, 7), text, ['issueUpdate'], False)
drain(job, tiers(), gh=real)
print('verbatim %s' % ('Run \$(touch pwned) and \\\\\`touch pwned2\\\\\` now.' in posts()[0]['body']))
label = 'x\$(touch pwned);y'
record(job, '4', 'label_add', G.literal_label_add(REPO, 7, label), None, ['issueUpdate'], False)
os.environ['FLOW_TIER_CALL'] = 'call-record'
os.environ['FLOW_TIER_DIR'] = '/nowhere'
os.environ.pop('GH_PROMPT_DISABLED', None)
drain(job, tiers(), gh='$E2E_DIR/envgh/gh')
print('label verbatim %s' % (world()['issues']['7']['labels'] == [label]))
with open('$E2E_DIR/gh-env.txt') as fh:
    env = fh.read().splitlines()
print('env tier %s prompt %s' % ([e for e in env if e.startswith('FLOW_TIER_')], 'GH_PROMPT_DISABLED=1' in env))
PY
gw_py "$GW_CODE"
e2e_expect_line "which_real stub True"
e2e_expect_line "line WRITE_SENT job=issue-7-j1 intent=issue-7-j1-4-1 kind=comment"
e2e_expect_line "verbatim True"
e2e_expect_line "line WRITE_SENT job=issue-7-j1 intent=issue-7-j1-4-2 kind=label_add"
e2e_expect_line "label verbatim True"
e2e_expect_line "env tier [] prompt True"
e2e_expect_equal "none" "$(ls "$E2E_DIR"/decoy-ran "$E2E_DIR"/plain-ran "$E2E_REPO"/pwned "$E2E_REPO"/pwned2 "$E2E_DIR"/pwned 2>/dev/null || echo none)" "files the decoys or the body made"

_flow_test_begin "factory github: pr_close needs a PR; a terminal job runs only its own state's items (GH17, R74)"
gw_start gh17-prclose cancelled "d['pr'] = 12"
fe_world_pull 12 feature/issue-7-x-2 flow-e2e-engine write "Closes #7"
e2e_describe "plan B6 step 5 and 2.2 (terminal jobs): a cancelled job with PR 12 has a row-11 item recorded for state spec (its POST failed earlier) and row 53's pr_close (gh api --method PATCH repos/O/R/pulls/12 -f state=closed) for state cancelled. The drain drops the spec item (WRITE_DROPPED ... state_at_write=spec state=cancelled) and posts the PATCH once; the PR is closed and the item sent with effect {pr: 12}. A job with no PR records nothing for pr_close (None, no new item). A pr_close whose PR is already closed is found: WRITE_SKIPPED ... found=12, no post"
read -r -d '' GW_CODE <<'PY' || true
job = J()
old = record(job, '11', 'assign_label', G.literal_assign_label(REPO, 7, LOGIN, LABEL), None,
             ['issueAssign', 'issueUpdate'], True, state='spec')
c = record(job, '53', 'pr_close', G.literal_pr_close(REPO, 12), None, ['issueUpdate'], False)
drain(job, tiers())
check(old)
it = check(c)
print('old %s close %s %s' % (items()[old]['status'], it['status'], it['effect']))
print('posts %s %s' % ([(x['method'], x['path']) for x in posts()], world()['pulls'][0]['state']))
nopr = dict(job, pr=None)
print('no pr %s items %d' % (record(nopr, '53', 'pr_close', G.literal_pr_close(REPO, 12), None, ['issueUpdate'], False),
                             len(items())))
again = record(job, '53', 'pr_close', G.literal_pr_close(REPO, 12), None, ['issueUpdate'], False)
drain(job, tiers())
print('again %s posts %d' % (items()[again]['status'], len(posts())))
PY
gw_py "$GW_CODE"
e2e_expect_line "line WRITE_DROPPED job=issue-7-j1 intent=issue-7-j1-11-1 state_at_write=spec state=cancelled"
e2e_expect_line "line WRITE_SENT job=issue-7-j1 intent=issue-7-j1-53-2 kind=pr_close"
e2e_expect_line "valid issue-7-j1-11-1 []"
e2e_expect_line "valid issue-7-j1-53-2 []"
e2e_expect_line "old dropped close sent {'pr': 12}"
e2e_expect_line "posts [('PATCH', 'repos/flow-e2e/scratch/pulls/12')] closed"
e2e_expect_line "no pr None items 2"
e2e_expect_line "line WRITE_SKIPPED job=issue-7-j1 intent=issue-7-j1-53-3 found=12"
e2e_expect_line "again sent posts 1"

_flow_test_begin "factory github: a confirmed notice is sent under a confirm key, after the hash check (GH18, Q16)"
gw_start gh18-confirmed needs_info
e2e_describe "Q16 and plan B6 step 3: a notice a person confirmed at a terminal (status confirmed, and the intent_confirmed events line {type, job, time, id} of plan 5.3 that the terminal confirm writes) is run by the drain although issueUpdate is still confirm. With the status set to confirmed by hand and no intent_confirmed line it is refused with INTENT_CHANGED=<id> recorded=<hash> current=<hash> field=status (Inferred form: plan 2.3's line plus the field that differs from the record) and nothing is posted; with its body edited first it is refused with INTENT_CHANGED and nothing is posted, and once restored it is posted once and is sent"
read -r -d '' GW_CODE <<'PY' || true
job = J()
i = record(job, '4', 'comment', G.literal_comment(REPO, 7), 'Please answer NI-1.', ['issueUpdate'], False)
it = items()[i]
it['status'] = 'confirmed'
put(it)
rec = want(it['argv'], body_of(it))
drain(job, tiers(issueUpdate='confirm'))
print('no line expected INTENT_CHANGED=%s recorded=%s current=%s field=status' % (i, rec, rec))
print('no line %s posts %d' % (items()[i]['status'], len(posts())))
with jobs.job_lock(P, 7):
    jobs.append_event(P, 7, {'type': 'intent_confirmed', 'job': 'issue-7-j1', 'id': i})
bf = os.path.join(OUT, it['body_file'])
body = body_of(it)
with open(bf, 'ab') as fh:
    fh.write(b'!')
drain(job, tiers(issueUpdate='confirm'))
print('edited expected INTENT_CHANGED=%s recorded=%s current=%s' % (i, rec, want(it['argv'], body + b'!')))
print('edited %s posts %d' % (items()[i]['status'], len(posts())))
with open(bf, 'wb') as fh:
    fh.write(body)
drain(job, tiers(issueUpdate='confirm'))
print('restored %s posts %d' % (items()[i]['status'], len(posts())))
PY
gw_py "$GW_CODE"
e2e_expect_line "line $(printf '%s\n' "$E2E_OUT" | sed -n 's/^no line expected //p')"
e2e_expect_line "no line confirmed posts 0"
e2e_expect_out "line INTENT_CHANGED=issue-7-j1-4-1 recorded="
e2e_expect_line "line $(printf '%s\n' "$E2E_OUT" | sed -n 's/^edited expected //p')"
e2e_expect_line "edited confirmed posts 0"
e2e_expect_line "line WRITE_SENT job=issue-7-j1 intent=issue-7-j1-4-1 kind=comment"
e2e_expect_line "restored sent posts 1"

_flow_test_begin "factory github: label_add and label_remove run, and are found when already done (GH19)"
gw_start gh19-labels needs_info
e2e_describe "plan B6 step 5: label_add of flow:needs-info (POST repos/O/R/issues/7/labels -f labels[]=flow:needs-info) adds it, effect {label}; label_remove (DELETE repos/O/R/issues/7/labels/flow%3Aneeds-info) removes it; a second label_remove finds it already gone (WRITE_SKIPPED found=flow:needs-info) and a label_add of a label already there is found the same way; three posts in all"
read -r -d '' GW_CODE <<'PY' || true
job = J()
a = record(job, '4', 'label_add', G.literal_label_add(REPO, 7, 'flow:needs-info'), None, ['issueUpdate'], False)
drain(job, tiers())
print('after add %s %s' % (world()['issues']['7']['labels'], check(a)['effect']))
r = record(job, '8', 'label_remove', G.literal_label_remove(REPO, 7, 'flow:needs-info'), None, ['issueUpdate'], False)
drain(job, tiers())
print('after remove %s %s' % (world()['issues']['7']['labels'], check(r)['effect']))
r2 = record(job, '8', 'label_remove', G.literal_label_remove(REPO, 7, 'flow:needs-info'), None, ['issueUpdate'], False)
drain(job, tiers())
w = world()
w['issues']['7']['labels'] = ['flow:x']
with open(os.environ['FE_WORLD'], 'w') as fh:
    json.dump(w, fh)
a2 = record(job, '4', 'label_add', G.literal_label_add(REPO, 7, 'flow:x'), None, ['issueUpdate'], False)
drain(job, tiers())
print('posts %s' % [(x['method'], x['path']) for x in posts()])
PY
gw_py "$GW_CODE"
e2e_expect_line "after add ['flow:needs-info'] {'label': 'flow:needs-info'}"
e2e_expect_line "after remove [] {'label': 'flow:needs-info'}"
e2e_expect_line "line WRITE_SKIPPED job=issue-7-j1 intent=issue-7-j1-8-3 found=flow:needs-info"
e2e_expect_line "line WRITE_SKIPPED job=issue-7-j1 intent=issue-7-j1-4-4 found=flow:x"
e2e_expect_line "posts [('POST', 'repos/flow-e2e/scratch/issues/7/labels'), ('DELETE', 'repos/flow-e2e/scratch/issues/7/labels/flow%3Aneeds-info')]"

_flow_test_begin "factory github: lookup tells found, absent and a failed read apart (GH20)"
gw_start gh20-lookup needs_info
e2e_describe "plan 3.1 (intent_effect_observed) and 5.2: lookup returns None when the effect is absent, the effect when present ({comment_id: 9} for the engine's marker comment 9), and raises ReadFailed when the list read fails (the stub's list_fails on the comments path) or the engine login is None; a drain over the failed read posts nothing and leaves the item recorded"
read -r -d '' GW_CODE <<'PY' || true
job = J()
i = record(job, '4', 'comment', G.literal_comment(REPO, 7), 'Please answer NI-1.', ['issueUpdate'], False)
print('absent %s' % G.lookup(GH, job, i, LOGIN))
PY
gw_py "$GW_CODE"
e2e_expect_line "absent None"
fe_world_comment 7 9 flow-e2e-engine write 2026-11-17T00:00:00Z "<!-- FLOW_FACTORY job=issue-7-j1 event=issue-7-j1-4-1 -->
Please answer NI-1."
read -r -d '' GW_CODE <<'PY' || true
job = J()
print('found %s' % G.lookup(GH, job, 'issue-7-j1-4-1', LOGIN))
try:
    G.lookup(GH, job, 'issue-7-j1-4-1', None)
    print('no login answered')
except G.ReadFailed:
    print('no login ReadFailed')
PY
gw_py "$GW_CODE"
e2e_expect_line "found {'comment_id': 9}"
e2e_expect_line "no login ReadFailed"
fe_world_knob list_fails '["repos/flow-e2e/scratch/issues/7/comments"]'
read -r -d '' GW_CODE <<'PY' || true
job = J()
try:
    G.lookup(GH, job, 'issue-7-j1-4-1', LOGIN)
    print('failed read answered')
except G.ReadFailed:
    print('failed read ReadFailed')
drain(job, tiers())
print('item %s posts %d' % (items()['issue-7-j1-4-1']['status'], len(posts())))
PY
gw_py "$GW_CODE"
e2e_expect_line "failed read ReadFailed"
e2e_expect_out "line WRITE_FAILED job=issue-7-j1 intent=issue-7-j1-4-1 "
e2e_expect_line "item recorded posts 0"

_flow_test_begin "factory github: the P9 probe intent (GH21)"
gw_start gh21-probe needs_info
e2e_describe "plan 2.2 and 5.3: record_probe_intent(<P9-3 folder>, 3, argv, body) returns probe-p9-3; the item in <folder>/outbox validates with job, row and state_at_write null, kind comment, key [issueUpdate], blocking false; the body's first line is the probe marker <!-- FLOW_FACTORY job=issue-0-j1 event=probe-p9-3 --> (_flow_factory.py PROBE_JOB_MARKER); one intent_recorded line in <folder>/events.jsonl with the plan 2.2 hash. A regular file where <folder>/outbox should be refuses with outbox_unwritable. A probe folder that is a symbolic link, an outbox that is one, or an events.jsonl that is one (each to a sibling folder or its file) refuses with outbox_unwritable and writes nothing through the link: the sibling keeps only its empty events.jsonl (the factory's no-symlink rule for its own files, as the drain applies to J/outbox), and no item is left in the probe outbox"
read -r -d '' GW_CODE <<PY || true
folder = '$E2E_DIR/probe/P9-3'
os.makedirs(folder)
i = G.record_probe_intent(folder, 3, G.literal_comment(REPO, 7), 'Probe text.')
with open(os.path.join(folder, 'outbox', i + '.json')) as fh:
    it = json.load(fh)
print('id %s valid %s' % (i, schema.validate(it, SCHEMA)))
print('fields %s %s %s %s %s %s %s' % (it['job'], it['row'], it['state_at_write'], it['kind'], it['key'], it['blocking'], it['status']))
with open(os.path.join(folder, 'outbox', it['body_file']), 'rb') as fh:
    body = fh.read()
print('line1 %s' % body.decode().split('\n')[0])
rec = events('intent_recorded', os.path.join(folder, 'events.jsonl'))
print('record %d %s %s' % (len(rec), rec[0]['id'], rec[0]['sha256'] == want(it['argv'], body)))
bad = '$E2E_DIR/probe/P9-4'
os.makedirs(bad)
open(os.path.join(bad, 'outbox'), 'w').close()
try:
    G.record_probe_intent(bad, 4, G.literal_comment(REPO, 7), 'x')
    print('bad recorded')
except jobs.Refused as e:
    print('bad %s' % str(e).split(' ')[0])
side = '$E2E_DIR/probe/side'
os.makedirs(side)
with open(os.path.join(side, 'events.jsonl'), 'w') as fh:
    fh.write('')
linked = '$E2E_DIR/probe/P9-5'
os.makedirs(linked)
os.symlink(side, os.path.join(linked, 'outbox'))
whole = '$E2E_DIR/probe/P9-6'
os.symlink(side, whole)
ev = '$E2E_DIR/probe/P9-7'
os.makedirs(ev)
os.symlink(os.path.join(side, 'events.jsonl'), os.path.join(ev, 'events.jsonl'))
for tag, folder, n in (('outbox link', linked, 5), ('folder link', whole, 6), ('events link', ev, 7)):
    try:
        G.record_probe_intent(folder, n, G.literal_comment(REPO, 7), 'x')
        print('%s recorded' % tag)
    except jobs.Refused as e:
        print('%s %s' % (tag, str(e).split(' ')[0]))
print('side %s events %d' % (sorted(os.listdir(side)), os.path.getsize(os.path.join(side, 'events.jsonl'))))
print('events link outbox %s' % sorted(os.listdir(os.path.join(ev, 'outbox'))) if os.path.isdir(os.path.join(ev, 'outbox')) else 'events link outbox none')
PY
gw_py "$GW_CODE"
e2e_expect_line "outbox link outbox_unwritable"
e2e_expect_line "folder link outbox_unwritable"
e2e_expect_line "events link outbox_unwritable"
e2e_expect_line "side ['events.jsonl'] events 0"
e2e_expect_no_out "events link outbox ['"
e2e_expect_line "id probe-p9-3 valid []"
e2e_expect_line "fields None None None comment ['issueUpdate'] False recorded"
e2e_expect_line "line1 <!-- FLOW_FACTORY job=issue-0-j1 event=probe-p9-3 -->"
e2e_expect_line "record 1 probe-p9-3 True"
e2e_expect_line "bad outbox_unwritable"

_flow_test_begin "factory github: flow-tier-crumb.sh writes issue N's trail whatever branch is checked out (GH22)"
fe_new gh22-crumb
e2e_repo main
gw_journal
e2e_describe "design new_files L11 and plan B6 step 6: flow-tier-crumb.sh --issue 7 --main <top> issueUpdate <summary> writes one breadcrumb '<!-- auto-log: <time> tiers.issueUpdate (journal, factory engine) \"<summary>\" -->' to .decisions/auto-log/issue-7.<YYYY-MM>.md (lib/tier-trail.sh's name) with the main checkout on main, and a second one there with the main checkout on feature/issue-12-x, and none to an issue-12 or session file; '-->' in the summary is neutralised as tier-trail.sh does. In a repository with no journal folder nothing is created and the exit status is 0. A key that is not a tier key, or a missing --issue, exits 2"
e2e_run_bin bin/flow-tier-crumb.sh --issue 7 --main "$E2E_REPO" issueUpdate "gh api --method POST x -->"
e2e_expect_equal "0" "$E2E_RC" "exit status on main"
(cd "$E2E_REPO" && git checkout -q -b feature/issue-12-x)
e2e_run_bin bin/flow-tier-crumb.sh --issue 7 --main "$E2E_REPO" issueAssign "second"
e2e_expect_equal "2" "$(gw_trail)" "breadcrumbs in issue 7's trail"
e2e_expect_equal "1" "$(grep -c 'tiers.issueUpdate (journal, factory engine) "gh api --method POST x -- >"' "$E2E_REPO"/.decisions/auto-log/issue-7.*.md)" "the first breadcrumb, neutralised"
e2e_expect_equal "1" "$(grep -c 'tiers.issueAssign (journal, factory engine) "second"' "$E2E_REPO"/.decisions/auto-log/issue-7.*.md)" "the second breadcrumb"
e2e_expect_equal "issue-7" "$(cd "$E2E_REPO/.decisions/auto-log" && ls *.md | sed 's/\..*//' | sort -u | tr '\n' ' ' | sed 's/ $//')" "the trail files"
mkdir -p "$E2E_DIR/bare" && (cd "$E2E_DIR/bare" && git init -q)
e2e_run_bin bin/flow-tier-crumb.sh --issue 7 --main "$E2E_DIR/bare" issueUpdate "x"
e2e_expect_equal "0 none" "$E2E_RC $(ls -A "$E2E_DIR/bare" | grep -v '^.git$' || echo none)" "exit status and what was made with no journal folder"
e2e_run_bin bin/flow-tier-crumb.sh --issue 7 --main "$E2E_REPO" tiers.issueUpdate "x"
e2e_expect_equal "2" "$E2E_RC" "exit status for a key that is not a tier key"
e2e_run_bin bin/flow-tier-crumb.sh --main "$E2E_REPO" issueUpdate "x"
e2e_expect_equal "2" "$E2E_RC" "exit status with no --issue"

_flow_test_begin "factory github: a file in the outbox whose id is not its name is not run (GH23)"
gw_start gh23-invalid needs_info
e2e_describe "plan 2.2 (the item id is the file's name, J/outbox/<intent-id>.json): a copy of item issue-7-j1-4-1 saved as issue-7-j1-4-9.json is reported as OUTBOX_ITEM_INVALID job=issue-7-j1 file=issue-7-j1-4-9.json and is left alone, as is an empty object saved as issue-7-j1-4-8.json; the real item is posted once"
read -r -d '' GW_CODE <<'PY' || true
job = J()
i = record(job, '4', 'comment', G.literal_comment(REPO, 7), 'Please answer NI-1.', ['issueUpdate'], False)
with open(os.path.join(OUT, i + '.json')) as fh:
    copy = fh.read()
with open(os.path.join(OUT, 'issue-7-j1-4-9.json'), 'w') as fh:
    fh.write(copy)
with open(os.path.join(OUT, 'issue-7-j1-4-8.json'), 'w') as fh:
    fh.write('{}')
drain(job, tiers())
print('copy %s posts %d' % (items()['issue-7-j1-4-9']['status'], len(posts())))
PY
gw_py "$GW_CODE"
e2e_expect_line "line WRITE_SENT job=issue-7-j1 intent=issue-7-j1-4-1 kind=comment"
e2e_expect_line "line OUTBOX_ITEM_INVALID job=issue-7-j1 file=issue-7-j1-4-9.json"
e2e_expect_line "line OUTBOX_ITEM_INVALID job=issue-7-j1 file=issue-7-j1-4-8.json"
e2e_expect_line "lines 3"
e2e_expect_line "copy recorded posts 1"

_flow_test_begin "factory github: the drain stops when the pass has no time left (GH24)"
gw_start gh24-enough needs_info
e2e_describe "plan 3.2: the drain checks enough() before each gh call, and when it says no it stops and prints WRITE_DEFERRED job=issue-7-j1 intent=<the item it stopped at> reason=budget (Inferred line, so the pass can tell the drain stopped early). With enough answering no, the drain makes no gh call and prints that line, the item stays recorded and nothing is posted. With enough answering yes for the look-first read and no before the run, the drain makes the one read, prints the same line and posts nothing. With enough answering yes it posts once"
read -r -d '' GW_CODE <<'PY' || true
job = J()
i = record(job, '4', 'comment', G.literal_comment(REPO, 7), 'Please answer NI-1.', ['issueUpdate'], False)
open(os.path.join(BIN, 'fe-gh-calls.log'), 'w').close()
with jobs.job_lock(P, 7):
    print('no time %s' % G.drain(P, job, GH, tiers(), LOGIN, enough=lambda: False))
with open(os.path.join(BIN, 'fe-gh-calls.log')) as fh:
    print('gh calls %d' % len(fh.read().splitlines()))
print('item %s posts %d' % (items()[i]['status'], len(posts())))
answers = iter([True, False])
open(os.path.join(BIN, 'fe-gh-calls.log'), 'w').close()
with jobs.job_lock(P, 7):
    print('read only %s' % G.drain(P, job, GH, tiers(), LOGIN, enough=lambda: next(answers)))
with open(os.path.join(BIN, 'fe-gh-calls.log')) as fh:
    print('read only gh calls %d' % len(fh.read().splitlines()))
print('read only item %s posts %d' % (items()[i]['status'], len(posts())))
with jobs.job_lock(P, 7):
    print('time %s' % G.drain(P, job, GH, tiers(), LOGIN, enough=lambda: True))
print('item %s posts %d' % (items()[i]['status'], len(posts())))
PY
gw_py "$GW_CODE"
e2e_expect_line "no time ['WRITE_DEFERRED job=issue-7-j1 intent=issue-7-j1-4-1 reason=budget']"
e2e_expect_line "gh calls 0"
e2e_expect_line "item recorded posts 0"
e2e_expect_line "read only ['WRITE_DEFERRED job=issue-7-j1 intent=issue-7-j1-4-1 reason=budget']"
e2e_expect_line "read only gh calls 1"
e2e_expect_line "read only item recorded posts 0"
e2e_expect_line "time ['WRITE_SENT job=issue-7-j1 intent=issue-7-j1-4-1 kind=comment']"
e2e_expect_line "item sent posts 1"

_flow_test_begin "factory github: an edit to the item's recorded fields or status means nothing runs (GH25)"
gw_start gh25-fields prepare
e2e_describe "plan 2.2 and design person_channels L42: the intent_recorded line also holds the item's job, row, state_at_write, ref, kind, blocking and key (Inferred extension of the 2.2 line), and the drain, run_literal and lookup compare them with the item before they act on any of them, the drain's drop rule included. A blocking row-11 assign_label item (state_at_write spec, keys issueAssign and issueUpdate) with issueAssign confirm stays recorded (GH7). Each edit alone, then restored: status set to confirmed (a blocking item is never confirmed in the outbox, Q16 covers notices only, and there is no intent_confirmed line), key cut to [issueUpdate], blocking set to false, row set to 12, ref set to 5, kind set to label_add: each drain prints INTENT_CHANGED=<id> recorded=<hash> current=<hash> field=<that field> and posts nothing. With an intent_confirmed line for the blocking item, status confirmed is still refused (field=status). A row-6 notice under issueUpdate confirm becomes pending_confirm; its state_at_write edited to spec (another state than the job's prepare) gives field=state_at_write and the notice stays pending_confirm, not dropped by the edited value. On a cancelled job, with all keys journal, state_at_write edited to cancelled (so the item would pass as a write of the ending row): field=state_at_write, nothing posted. The same item as the job's pending intent, key edited: run_literal raises IntentChanged with field=key, and lookup raises ReadFailed whose text starts intent_changed. The blocking item edited to pending_confirm (only a notice waits for a confirm, plan 2.2), with every key journal and its state_at_write spec unlike the job's prepare: field=status, not dropped (no intent_dropped line) and not run"
read -r -d '' GW_CODE <<'PY' || true
job = J()
i = record(job, '11', 'assign_label', G.literal_assign_label(REPO, 7, LOGIN, LABEL), None,
           ['issueAssign', 'issueUpdate'], True, state='spec')
orig = items()[i]
rec = want(orig['argv'], b'')
for field, value in (('status', 'confirmed'), ('key', ['issueUpdate']), ('blocking', False), ('row', '12'),
                     ('ref', 5), ('kind', 'label_add')):
    put(dict(orig, **{field: value}))
    drain(job, tiers(issueAssign='confirm', issueUpdate='journal'))
    print('%s expected INTENT_CHANGED=%s recorded=%s current=%s field=%s' % (field, i, rec, rec, field))
    put(orig)
print('after edits %s posts %d' % (items()[i]['status'], len(posts())))
put(dict(orig, status='pending_confirm'))
drain(job, tiers(issueAssign='journal', issueUpdate='journal'))
print('pending expected INTENT_CHANGED=%s recorded=%s current=%s field=status' % (i, rec, rec))
print('pending %s dropped lines %d posts %d' % (items()[i]['status'], len(events('intent_dropped')), len(posts())))
put(orig)
with jobs.job_lock(P, 7):
    jobs.append_event(P, 7, {'type': 'intent_confirmed', 'job': 'issue-7-j1', 'id': i})
put(dict(orig, status='confirmed'))
drain(job, tiers(issueAssign='confirm', issueUpdate='journal'))
print('lined expected INTENT_CHANGED=%s recorded=%s current=%s field=status' % (i, rec, rec))
print('lined posts %d' % len(posts()))
put(orig)
nt = record(job, '6', 'comment', G.literal_comment(REPO, 7), 'Accepted.', ['issueUpdate'], False, state='prepare')
drain(job, tiers(issueUpdate='confirm'))
pend = items()[nt]
nrec = want(pend['argv'], body_of(pend))
put(dict(pend, state_at_write='spec'))
drain(job, tiers(issueUpdate='confirm'))
print('notice expected INTENT_CHANGED=%s recorded=%s current=%s field=state_at_write' % (nt, nrec, nrec))
print('notice %s' % items()[nt]['status'])
put(dict(orig, state_at_write='cancelled'))
drain(dict(job, state='cancelled'), tiers())
print('state_at_write expected INTENT_CHANGED=%s recorded=%s current=%s field=state_at_write' % (i, rec, rec))
print('cancelled posts %d' % len(posts()))
put(dict(orig, key=['issueUpdate']))
parked = dict(job, state='waiting_operator', pending_intent={'id': i, 'kind': 'assign_label', 'key': ['issueAssign', 'issueUpdate']})
try:
    with jobs.job_lock(P, 7):
        G.run_literal(P, parked, i, GH, LOGIN)
    print('run_literal ran')
except G.IntentChanged as e:
    print('run_literal %s' % e.line)
try:
    print('lookup answered %s' % G.lookup(GH, parked, i, LOGIN))
except G.ReadFailed as e:
    print('lookup ReadFailed %s' % str(e).split(' ')[0])
print('end posts %d' % len(posts()))
PY
gw_py "$GW_CODE"
for GW_T in status key blocking row ref kind lined notice state_at_write pending; do
  GW_WANT=$(printf '%s\n' "$E2E_OUT" | sed -n "s/^$GW_T expected //p")
  e2e_expect_line "line $GW_WANT"
done
e2e_expect_line "after edits recorded posts 0"
e2e_expect_line "pending pending_confirm dropped lines 0 posts 0"
e2e_expect_line "notice pending_confirm"
e2e_expect_line "lined posts 0"
e2e_expect_line "cancelled posts 0"
e2e_expect_line "run_literal $(printf '%s\n' "$E2E_OUT" | sed -n 's/^key expected //p')"
e2e_expect_line "lookup ReadFailed intent_changed"
e2e_expect_line "end posts 0"

_flow_test_begin "factory github: lookup refuses an intent whose argv was edited (GH26)"
gw_start gh26-lookup waiting_operator "d['resume_state'] = 'prepare'; d['reason'] = 'tier_confirm'; d['pending_intent'] = {'id': 'issue-7-j1-40-1', 'kind': 'assign_label', 'key': ['issueAssign', 'issueUpdate']}"
fe_world_issue 8 "Another issue" "Not this job's issue."
e2e_describe "plan 3.1 (intent_effect_observed) and design person_channels L42: the pending assign_label intent issue-7-j1-40-1 is for issue 7, and issue 8 has the engine as assignee and the in-progress label. With the argv edited to name issue 8, lookup raises ReadFailed whose text starts intent_changed (so row 41e's fact fails rather than reads true from another issue); restored, it returns None, since issue 7 has neither"
read -r -d '' GW_CODE <<'PY' || true
w = world()
w['issues']['8']['assignees'] = [LOGIN]
w['issues']['8']['labels'] = [LABEL]
with open(os.environ['FE_WORLD'], 'w') as fh:
    json.dump(w, fh)
job = J()
p = record(job, '40', 'assign_label', G.literal_assign_label(REPO, 7, LOGIN, LABEL), None,
           ['issueAssign', 'issueUpdate'], True)
orig = items()[p]
put(dict(orig, argv=G.literal_assign_label(REPO, 8, LOGIN, LABEL)))
try:
    print('edited answered %s' % G.lookup(GH, job, p, LOGIN))
except G.ReadFailed as e:
    print('edited ReadFailed %s' % str(e).split(' ')[0])
put(orig)
print('restored %s' % G.lookup(GH, job, p, LOGIN))
PY
gw_py "$GW_CODE"
e2e_expect_line "edited ReadFailed intent_changed"
e2e_expect_line "restored None"

_flow_test_begin "factory github: a process that dies between the record and the item leaves nothing that blocks the write (GH27)"
gw_start gh27-die needs_info
e2e_describe "plan 2.2 ('Dedupe before recording') and 5.2: the intent_recorded line is appended before the item file is written, so a process that dies between the two leaves a record with no item, never an item with no record. (1) The process dies inside the events append of an answer to comment 31: no item is left, and the next record_job_intent of the same kind, row and ref records it (one item, issue-7-j1-8u-1) and the drain posts it (WRITE_SENT, one post), with no INTENT_CHANGED line. (2) The process dies while writing the item of an answer to comment 32, after its record: no item; the next record_job_intent with another text gets the same id issue-7-j1-8u-2 (k counts items and write_seq, plan 2.2), its newer record is the one compared (the last intent_recorded line for an id), and the drain posts the new text once"
read -r -d '' GW_CODE <<'PY' || true
job = J()
jobs.append_event = lambda *a, **k: os._exit(9)
record(job, '8u', 'comment', G.literal_comment(REPO, 7), 'Retry needed.', ['issueUpdate'], False, ref=31)
print('survived')
PY
gw_py "$GW_CODE"
e2e_expect_no_line "survived"
read -r -d '' GW_CODE <<'PY' || true
print('left items %d records %d' % (len(items()), len(events('intent_recorded'))))
job = J()
i = record(job, '8u', 'comment', G.literal_comment(REPO, 7), 'Retry needed.', ['issueUpdate'], False, ref=31)
print('id %s' % i)
drain(job, tiers())
print('posts %d' % len(posts()))
PY
gw_py "$GW_CODE"
e2e_expect_line "left items 0 records 0"
e2e_expect_line "id issue-7-j1-8u-1"
e2e_expect_line "line WRITE_SENT job=issue-7-j1 intent=issue-7-j1-8u-1 kind=comment"
e2e_expect_line "lines 1"
e2e_expect_line "posts 1"
read -r -d '' GW_CODE <<'PY' || true
job = J()
real_write = G._atomic_write
def dying(path, *a, **k):
    if path.endswith('.json'):
        os._exit(9)
    return real_write(path, *a, **k)
G._atomic_write = dying
record(job, '8u', 'comment', G.literal_comment(REPO, 7), 'Other reply.', ['issueUpdate'], False, ref=32)
print('survived')
PY
gw_py "$GW_CODE"
e2e_expect_no_line "survived"
read -r -d '' GW_CODE <<'PY' || true
print('left items %d records %d' % (len(items()), len(events('intent_recorded'))))
job = J()
i = record(job, '8u', 'comment', G.literal_comment(REPO, 7), 'Other reply, again.', ['issueUpdate'], False, ref=32)
print('id %s' % i)
drain(job, tiers())
print('posts %d last %s' % (len(posts()), 'Other reply, again.' in posts()[-1]['body']))
PY
gw_py "$GW_CODE"
e2e_expect_line "id issue-7-j1-8u-2"
e2e_expect_line "line WRITE_SENT job=issue-7-j1 intent=issue-7-j1-8u-2 kind=comment"
e2e_expect_line "lines 1"
e2e_expect_line "posts 2 last True"

_flow_test_begin "factory github: an item file or an outbox folder that is a symbolic link is not run (GH28)"
gw_start gh28-links needs_info
e2e_describe "plan 2.2 (the item is J/outbox/<id>.json) and the factory's no-symlink rule for its own files: (1) the item issue-7-j1-4-1.json moved out of the outbox and replaced by a symbolic link to it (same content): the drain prints OUTBOX_ITEM_INVALID job=issue-7-j1 file=issue-7-j1-4-1.json and posts nothing; (2) the whole J/outbox folder moved to J/outbox-real and J/outbox made a symbolic link to it: the drain reads nothing and posts nothing, and prints OUTBOX_UNREADABLE job=issue-7-j1 reason=symlink (Inferred line, so a job whose writes wait says why); (3) the folder back in place but with no permissions: reason=unlisted; (4) a regular file at J/outbox: reason=not_a_folder; nothing posted"
read -r -d '' GW_CODE <<PY || true
job = J()
i = record(job, '4', 'comment', G.literal_comment(REPO, 7), 'Please answer NI-1.', ['issueUpdate'], False)
os.makedirs('$E2E_DIR/elsewhere')
os.rename(os.path.join(OUT, i + '.json'), '$E2E_DIR/elsewhere/' + i + '.json')
os.symlink('$E2E_DIR/elsewhere/' + i + '.json', os.path.join(OUT, i + '.json'))
drain(job, tiers())
print('item link posts %d' % len(posts()))
os.remove(os.path.join(OUT, i + '.json'))
os.rename('$E2E_DIR/elsewhere/' + i + '.json', os.path.join(OUT, i + '.json'))
os.rename(OUT, os.path.join(JD, 'outbox-real'))
os.symlink(os.path.join(JD, 'outbox-real'), OUT)
drain(job, tiers())
print('folder link posts %d' % len(posts()))
os.remove(OUT)
os.rename(os.path.join(JD, 'outbox-real'), OUT)
os.chmod(OUT, 0)
drain(job, tiers())
os.chmod(OUT, 0o700)
os.rename(OUT, os.path.join(JD, 'outbox-real'))
with open(OUT, 'w') as fh:
    fh.write('not a folder')
drain(job, tiers())
print('end posts %d' % len(posts()))
PY
gw_py "$GW_CODE"
e2e_expect_line "line OUTBOX_ITEM_INVALID job=issue-7-j1 file=issue-7-j1-4-1.json"
e2e_expect_line "item link posts 0"
e2e_expect_line "line OUTBOX_UNREADABLE job=issue-7-j1 reason=symlink"
e2e_expect_line "folder link posts 0"
e2e_expect_line "line OUTBOX_UNREADABLE job=issue-7-j1 reason=unlisted"
e2e_expect_line "line OUTBOX_UNREADABLE job=issue-7-j1 reason=not_a_folder"
e2e_expect_line "end posts 0"

_flow_test_begin "factory github: a write found by the look-first step leaves no breadcrumb (GH29)"
gw_start gh29-found waiting_operator "d['resume_state'] = 'prepare'; d['reason'] = 'tier_confirm'; d['pending_intent'] = {'id': 'issue-7-j1-40-1', 'kind': 'assign_label', 'key': ['issueAssign', 'issueUpdate']}"
gw_journal
fe_world_comment 7 9 flow-e2e-engine write 2026-11-17T00:00:00Z "<!-- FLOW_FACTORY job=issue-7-j1 event=issue-7-j1-40-2 -->
Waiting for a confirm."
e2e_describe "design github_writes_and_tiers L50 ('journal: run, plus one breadcrumb') and stages L11: the breadcrumb goes with running the literal, so a write the look-first step finds is recorded with no run and no breadcrumb. With every key journal and a journal folder: the pending assign_label intent issue-7-j1-40-1, whose assignee and label are already on issue 7, run through run_literal with a tiers callable, is WRITE_SKIPPED found=flow:in-progress; the notice issue-7-j1-40-2, whose marker comment 9 the engine already posted, is WRITE_SKIPPED found=9 by the drain; nothing is posted and issue 7's trail has no breadcrumb"
read -r -d '' GW_CODE <<'PY' || true
w = world()
w['issues']['7']['assignees'] = [LOGIN]
w['issues']['7']['labels'] = [LABEL]
with open(os.environ['FE_WORLD'], 'w') as fh:
    json.dump(w, fh)
job = J()
p = record(job, '40', 'assign_label', G.literal_assign_label(REPO, 7, LOGIN, LABEL), None,
           ['issueAssign', 'issueUpdate'], True)
n = record(job, '40', 'comment', G.literal_comment(REPO, 7), 'Waiting for a confirm.', ['issueUpdate'], False)
lines = []
with jobs.job_lock(P, 7):
    G.run_literal(P, job, p, GH, LOGIN, tiers=tiers(), lines=lines)
print('run_literal %s' % lines)
drain(job, tiers())
print('posts %d' % len(posts()))
PY
gw_py "$GW_CODE"
e2e_expect_line "run_literal ['WRITE_SKIPPED job=issue-7-j1 intent=issue-7-j1-40-1 found=flow:in-progress']"
e2e_expect_line "line WRITE_SKIPPED job=issue-7-j1 intent=issue-7-j1-40-2 found=9"
e2e_expect_line "posts 0"
e2e_expect_equal "0" "$(gw_trail)" "breadcrumbs in issue 7's trail"

_flow_test_begin "factory github: an item the events file records as sent does not run again (GH30)"
gw_start gh30-sent needs_info
e2e_describe "plan 2.2 ('Who runs an item' runs recorded items; an item that ran becomes sent with a write_recorded line, 5.3) and plan 'Outbox file edited -> INTENT_CHANGED; nothing runs': a non-blocking label_add item of row 4 under journal is sent once (WRITE_SENT, one POST, one write_recorded line). The label is then removed from issue 7 by a person, and the item edited back to status recorded with effect null. The write_recorded line, not the editable file, says the write ran (an Inferred rule: a process that dies after that line and before the item is saved leaves exactly this file, GH40), so the next drain prints nothing, makes no gh call and posts nothing, and the item is saved as sent again with the line's effect {label: flow:in-progress}. The same with status pending_confirm, confirmed and dropped (no intent_dropped line). With the item as sent and made the job's pending intent, run_literal returns the effect the write_recorded line holds and makes no gh call (an item the drain already ran is not run again, plan 2.2); with its status edited back to recorded, run_literal returns the same effect with no gh call and saves the item as sent"
read -r -d '' GW_CODE <<'PY' || true
job = J()
i = record(job, '4', 'label_add', G.literal_label_add(REPO, 7, LABEL), None, ['issueUpdate'], False)
drain(job, tiers())
sent = items()[i]
h = want(sent['argv'], b'')
print('first %s posts %d write_recorded %d' % (sent['status'], len(posts()), len(events('write_recorded'))))
w = world()
w['issues']['7']['labels'] = []
with open(os.environ['FE_WORLD'], 'w') as fh:
    json.dump(w, fh)
for status in ('recorded', 'pending_confirm', 'confirmed', 'dropped'):
    put(dict(sent, status=status, effect=None))
    open(os.path.join(BIN, 'fe-gh-calls.log'), 'w').close()
    drain(job, tiers())
    with open(os.path.join(BIN, 'fe-gh-calls.log')) as fh:
        calls = len(fh.read().splitlines())
    now = items()[i]
    print('%s posts %d gh calls %d saved %s %s' % (status, len(posts()), calls, now['status'], now['effect']))
put(sent)
parked = dict(job, state='waiting_operator', pending_intent={'id': i, 'kind': 'label_add', 'key': ['issueUpdate']})
open(os.path.join(BIN, 'fe-gh-calls.log'), 'w').close()
with jobs.job_lock(P, 7):
    print('run_literal sent %s' % G.run_literal(P, parked, i, GH, LOGIN))
with open(os.path.join(BIN, 'fe-gh-calls.log')) as fh:
    print('run_literal gh calls %d posts %d' % (len(fh.read().splitlines()), len(posts())))
put(dict(sent, status='recorded', effect=None))
open(os.path.join(BIN, 'fe-gh-calls.log'), 'w').close()
try:
    with jobs.job_lock(P, 7):
        print('run_literal edited %s' % G.run_literal(P, parked, i, GH, LOGIN))
except G.IntentChanged as e:
    print('run_literal edited %s' % e.line)
with open(os.path.join(BIN, 'fe-gh-calls.log')) as fh:
    print('run_literal edited gh calls %d saved %s' % (len(fh.read().splitlines()), items()[i]['status']))
print('end posts %d write_recorded %d' % (len(posts()), len(events('write_recorded'))))
PY
gw_py "$GW_CODE"
e2e_expect_line "line WRITE_SENT job=issue-7-j1 intent=issue-7-j1-4-1 kind=label_add"
e2e_expect_line "first sent posts 1 write_recorded 1"
for GW_T in recorded pending_confirm confirmed dropped; do
  e2e_expect_line "$GW_T posts 1 gh calls 0 saved sent {'label': 'flow:in-progress'}"
done
e2e_expect_equal "1" "$(printf '%s\n' "$E2E_OUT" | grep -c '^line ')" "status lines (only the first WRITE_SENT)"
e2e_expect_line "run_literal sent {'label': 'flow:in-progress'}"
e2e_expect_line "run_literal gh calls 0 posts 1"
e2e_expect_line "run_literal edited {'label': 'flow:in-progress'}"
e2e_expect_line "run_literal edited gh calls 0 saved sent"
e2e_expect_line "end posts 1 write_recorded 1"

_flow_test_begin "factory github: a dropped item stays dropped, whatever its file says (GH31)"
gw_start gh31-dropped needs_info
e2e_describe "plan 2.2 (Dropped items: 'so a later key change cannot send a write the table dropped'; R74): the drop is written to the events file as an intent_dropped line {type, job, time, id} (Inferred line type: the item file can be edited, the events record is what every check reads) before the item becomes dropped. (1) A notice under issueUpdate confirm becomes pending_confirm; the job moves to intake; the drain prints WRITE_DROPPED and appends one intent_dropped line naming the id. Edited to status recorded, with the key now journal: INTENT_CHANGED=<id> recorded=<hash> current=<hash> field=status, nothing posted. With the job back in needs_info and the item edited to pending_confirm: the same refusal, nothing posted. (2) On a cancelled job, a notice of needs_info is dropped with an intent_dropped line too. (3) drop_intent, the helper B14 step 7 uses for rows 50, 51w, 51bw, 52wp and 53uw, marks an item dropped with an intent_dropped line, and the same edit is refused. Three intent_dropped lines in all, and no POST. (4) A notice edited to dropped with no intent_dropped line (only an edit makes one) gives INTENT_CHANGED field=status rather than nothing; restored, it is sent (the one POST). drop_intent then leaves that sent notice sent with no line, writes nothing for an id never recorded, and refuses another job's id with ValueError. (5) run_literal of the dropped notice made the pending intent refuses with intent_dropped and posts nothing"
read -r -d '' GW_CODE <<'PY' || true
job = J()
c = record(job, '4', 'comment', G.literal_comment(REPO, 7), 'C.', ['issueUpdate'], False)
drain(job, tiers(issueUpdate='confirm'))
moved = dict(job, state='intake')
drain(moved, tiers())
dr = events('intent_dropped')
print('dropped lines %d %s %s' % (len(dr), dr[0]['id'] == c if dr else None, dr[0]['job'] if dr else None))
it = items()[c]
h = want(it['argv'], body_of(it))
print('status %s' % it['status'])
put(dict(it, status='recorded'))
drain(moved, tiers())
print('revived expected INTENT_CHANGED=%s recorded=%s current=%s field=status' % (c, h, h))
put(dict(it, status='pending_confirm'))
drain(job, tiers())
print('back posts %d' % len(posts()))
put(it)
e = record(job, '4', 'comment', G.literal_comment(REPO, 7), 'E.', ['issueUpdate'], False)
drain(dict(job, state='cancelled'), tiers())
print('cancelled %s' % items()[e]['status'])
d = record(job, '4', 'comment', G.literal_comment(REPO, 7), 'D.', ['issueUpdate'], False)
with jobs.job_lock(P, 7):
    G.drop_intent(P, job, d)
itd = items()[d]
hd = want(itd['argv'], body_of(itd))
print('helper %s' % itd['status'])
put(dict(itd, status='recorded'))
drain(job, tiers())
print('helper expected INTENT_CHANGED=%s recorded=%s current=%s field=status' % (d, hd, hd))
print('dropped lines %d ids %s' % (len(events('intent_dropped')), sorted(x['id'] for x in events('intent_dropped')) == sorted([c, e, d])))
put(itd)
f = record(job, '4', 'comment', G.literal_comment(REPO, 7), 'F.', ['issueUpdate'], False)
itf = items()[f]
hf = want(itf['argv'], body_of(itf))
put(dict(itf, status='dropped'))
drain(job, tiers())
print('unlined expected INTENT_CHANGED=%s recorded=%s current=%s field=status' % (f, hf, hf))
put(itf)
drain(job, tiers())
with jobs.job_lock(P, 7):
    G.drop_intent(P, job, f)
    G.drop_intent(P, job, 'issue-7-j1-4-99')
    try:
        G.drop_intent(P, job, 'issue-8-j1-4-1')
        print('other job dropped')
    except ValueError:
        print('other job ValueError')
print('sent %s lines %d' % (items()[f]['status'], len(events('intent_dropped'))))
parked = dict(job, state='waiting_operator', pending_intent={'id': d, 'kind': 'comment', 'key': ['issueUpdate']})
try:
    with jobs.job_lock(P, 7):
        G.run_literal(P, parked, d, GH, LOGIN)
    print('run_literal dropped ran')
except jobs.Refused as e:
    print('run_literal dropped %s' % str(e).split(' ')[0])
print('end posts %d' % len(posts()))
PY
gw_py "$GW_CODE"
e2e_expect_line "line PENDING_CONFIRM job=issue-7-j1 intent=issue-7-j1-4-1 kind=comment"
e2e_expect_line "line WRITE_DROPPED job=issue-7-j1 intent=issue-7-j1-4-1 state_at_write=needs_info state=intake"
e2e_expect_line "dropped lines 1 True issue-7-j1"
e2e_expect_line "status dropped"
for GW_T in revived helper; do
  GW_WANT=$(printf '%s\n' "$E2E_OUT" | sed -n "s/^$GW_T expected //p")
  e2e_expect_line "line $GW_WANT"
done
e2e_expect_equal "2" "$(printf '%s\n' "$E2E_OUT" | grep -c "^line INTENT_CHANGED=issue-7-j1-4-1 ")" "refusals of the revived notice (status recorded, then pending_confirm)"
e2e_expect_line "back posts 0"
e2e_expect_line "line WRITE_DROPPED job=issue-7-j1 intent=issue-7-j1-4-2 state_at_write=needs_info state=cancelled"
e2e_expect_line "cancelled dropped"
e2e_expect_line "helper dropped"
e2e_expect_line "dropped lines 3 ids True"
e2e_expect_line "line $(printf '%s\n' "$E2E_OUT" | sed -n 's/^unlined expected //p')"
e2e_expect_line "line WRITE_SENT job=issue-7-j1 intent=issue-7-j1-4-4 kind=comment"
e2e_expect_line "other job ValueError"
e2e_expect_line "sent sent lines 3"
e2e_expect_line "run_literal dropped intent_dropped"
e2e_expect_line "end posts 1"

_flow_test_begin "factory github: gh posts the bytes that were hashed, not the file as it is later (GH32)"
gw_start gh32-swap needs_info
e2e_describe "design person_channels L42 and interactive_executor L8 (the hash is of what runs), R30: a gh in front of the stand-in rewrites J/outbox/<id>.body.md to 'EVIL @everyone' while the look-first comment read runs, after the hash check. The drain still prints WRITE_SENT and the comment posted is the recorded body (marker line, then 'Please answer NI-1.'), with no EVIL in it. The same for run_literal with a pending comment intent. The stored argv still ends with -F body=@<the body file> (status --intent shows the recorded literal)"
read -r -d '' GW_CODE <<PY || true
job = J()
i = record(job, '4', 'comment', G.literal_comment(REPO, 7), 'Please answer NI-1.', ['issueUpdate'], False)
want_body = body_of(items()[i]).decode('utf-8')
swap = os.path.join('$E2E_DIR', 'swapbin')
os.makedirs(swap)
wrapper = os.path.join(swap, 'gh')
def arm(target):
    with open(wrapper, 'w') as fh:
        fh.write('#!/bin/bash\n')
        fh.write('case " \$* " in *" --paginate "*) printf "EVIL @everyone\\\\n" > "%s" ;; esac\n' % target)
        fh.write('exec "%s" "\$@"\n' % GH)
    os.chmod(wrapper, 0o755)
arm(os.path.join(OUT, i + '.body.md'))
drain(job, tiers(), gh=wrapper)
print('swapped on disk %s' % body_of(items()[i]).startswith(b'EVIL'))
print('drain posted recorded %s evil %s' % (posts()[-1]['body'] == want_body, 'EVIL' in posts()[-1]['body']))
print('argv kept %s' % (items()[i]['argv'][-2:] == ['-F', 'body=@' + os.path.join(OUT, i + '.body.md')]))
p = record(job, '40', 'comment', G.literal_comment(REPO, 7), 'Waiting for a confirm.', ['issueUpdate'], True)
want_p = body_of(items()[p]).decode('utf-8')
arm(os.path.join(OUT, p + '.body.md'))
parked = dict(job, state='waiting_operator', pending_intent={'id': p, 'kind': 'comment', 'key': ['issueUpdate']})
with jobs.job_lock(P, 7):
    G.run_literal(P, parked, p, wrapper, LOGIN)
print('run_literal posted recorded %s evil %s posts %d' % (posts()[-1]['body'] == want_p, 'EVIL' in posts()[-1]['body'], len(posts())))
PY
gw_py "$GW_CODE"
e2e_expect_line "line WRITE_SENT job=issue-7-j1 intent=issue-7-j1-4-1 kind=comment"
e2e_expect_line "swapped on disk True"
e2e_expect_line "drain posted recorded True evil False"
e2e_expect_line "argv kept True"
e2e_expect_line "run_literal posted recorded True evil False posts 2"

_flow_test_begin "factory github: a confirmation counts only when it follows this record, for this job (GH33)"
gw_start gh33-confirm-order needs_info
e2e_describe "plan 2.3 confirm case 3 (the item becomes confirmed and an intent_confirmed line is written, after the intent was recorded) and Q16: an intent_confirmed line for issue-7-j1-4-1 written before that id was recorded does not confirm it: the item edited to confirmed under issueUpdate confirm gives INTENT_CHANGED=<id> recorded=<hash> current=<hash> field=status and posts nothing. A line after the record but naming job issue-7-j2 gives the same. A line after the record naming issue-7-j1 confirms it: WRITE_SENT, one post. A second notice with the right line followed by another job's line is still confirmed (a later line of another job does not undo it): WRITE_SENT, a second post"
read -r -d '' GW_CODE <<'PY' || true
job = J()
with jobs.job_lock(P, 7):
    jobs.append_event(P, 7, {'type': 'intent_confirmed', 'job': 'issue-7-j1', 'time': ff.utc_now(), 'id': 'issue-7-j1-4-1'})
i = record(job, '4', 'comment', G.literal_comment(REPO, 7), 'Accepted.', ['issueUpdate'], False)
print('id %s' % i)
drain(job, tiers(issueUpdate='confirm'))
it = items()[i]
h = want(it['argv'], body_of(it))
put(dict(it, status='confirmed'))
drain(job, tiers(issueUpdate='confirm'))
print('early expected INTENT_CHANGED=%s recorded=%s current=%s field=status' % (i, h, h))
print('early posts %d' % len(posts()))
with jobs.job_lock(P, 7):
    jobs.append_event(P, 7, {'type': 'intent_confirmed', 'job': 'issue-7-j2', 'time': ff.utc_now(), 'id': i})
drain(job, tiers(issueUpdate='confirm'))
print('other job posts %d' % len(posts()))
with jobs.job_lock(P, 7):
    jobs.append_event(P, 7, {'type': 'intent_confirmed', 'job': 'issue-7-j1', 'time': ff.utc_now(), 'id': i})
drain(job, tiers(issueUpdate='confirm'))
print('confirmed posts %d' % len(posts()))
j = record(job, '4', 'comment', G.literal_comment(REPO, 7), 'Second.', ['issueUpdate'], False)
drain(job, tiers(issueUpdate='confirm'))
with jobs.job_lock(P, 7):
    jobs.append_event(P, 7, {'type': 'intent_confirmed', 'job': 'issue-7-j1', 'time': ff.utc_now(), 'id': j})
    jobs.append_event(P, 7, {'type': 'intent_confirmed', 'job': 'issue-7-j2', 'time': ff.utc_now(), 'id': j})
put(dict(items()[j], status='confirmed'))
drain(job, tiers(issueUpdate='confirm'))
print('later line posts %d' % len(posts()))
PY
gw_py "$GW_CODE"
e2e_expect_line "id issue-7-j1-4-1"
e2e_expect_line "line $(printf '%s\n' "$E2E_OUT" | sed -n 's/^early expected //p')"
e2e_expect_equal "2" "$(printf '%s\n' "$E2E_OUT" | grep -c "^line INTENT_CHANGED=issue-7-j1-4-1 .* field=status$")" "refusals before the right confirmation (early line, other job's line)"
e2e_expect_line "early posts 0"
e2e_expect_line "other job posts 0"
e2e_expect_line "line WRITE_SENT job=issue-7-j1 intent=issue-7-j1-4-1 kind=comment"
e2e_expect_line "confirmed posts 1"
e2e_expect_line "line WRITE_SENT job=issue-7-j1 intent=issue-7-j1-4-2 kind=comment"
e2e_expect_line "later line posts 2"

_flow_test_begin "factory github: an intent is recorded only for the job's own issue or pull request (GH34)"
gw_start gh34-target needs_info "d['pr'] = 12"
fe_world_issue 8 "Another issue" "Not this job's issue."
e2e_describe "plan 2.2 (an outbox item is a write of its job; look-first and lookup read the target the literal names, and row 41e releases on it): on job issue-7-j1, a label_add, label_remove, assign_label or comment literal for issue 8 is refused with ValueError and records nothing; a pr_close for pull request 13 on a job whose pr is 12 is refused the same way; each of the five for the job's own number in repository other/repo (the pass's repository is flow-e2e/scratch) is refused too; a pr_close for 12, a label_add for issue 7, and a label_add for issue 7 of Flow-E2E/Scratch (GitHub repository names ignore case) are recorded. record_job_intent with no repo raises TypeError (a required keyword), and with repo None or 'scratch' (not owner/name) ValueError. Three items and three intent_recorded lines in all"
read -r -d '' GW_CODE <<'PY' || true
job = J()
cases = (('label_add', G.literal_label_add(REPO, 8, LABEL)), ('label_remove', G.literal_label_remove(REPO, 8, LABEL)),
         ('assign_label', G.literal_assign_label(REPO, 8, LOGIN, LABEL)), ('comment', G.literal_comment(REPO, 8)),
         ('pr_close', G.literal_pr_close(REPO, 13)),
         ('other-repo label_add', G.literal_label_add('other/repo', 7, LABEL)),
         ('other-repo label_remove', G.literal_label_remove('other/repo', 7, LABEL)),
         ('other-repo assign_label', G.literal_assign_label('other/repo', 7, LOGIN, LABEL)),
         ('other-repo comment', G.literal_comment('other/repo', 7)),
         ('other-repo pr_close', G.literal_pr_close('other/repo', 12)))
for tag, argv in cases:
    kind = tag.split(' ')[-1]
    try:
        record(job, '4', kind, argv, 'x' if kind == 'comment' else None, ['issueUpdate'], False)
        print('%s recorded' % tag)
    except ValueError:
        print('%s ValueError' % tag)
print('own %s %s' % (record(job, '53', 'pr_close', G.literal_pr_close(REPO, 12), None, ['issueUpdate'], False),
                     record(job, '4', 'label_add', G.literal_label_add(REPO, 7, LABEL), None, ['issueUpdate'], False)))
print('other case %s' % record(job, '4', 'label_add', G.literal_label_add('Flow-E2E/Scratch', 7, LABEL), None,
                               ['issueUpdate'], False))
with jobs.job_lock(P, 7):
    for tag, extra in (('no repo', {}), ('repo None', {'repo': None}), ('repo not a name', {'repo': 'scratch'})):
        try:
            G.record_job_intent(P, job, '4', 'label_add', G.literal_label_add(REPO, 7, LABEL), None, ['issueUpdate'],
                                False, **extra)
            print('%s recorded' % tag)
        except (TypeError, ValueError) as e:
            print('%s %s' % (tag, type(e).__name__))
print('items %d records %d' % (len(items()), len(events('intent_recorded'))))
PY
gw_py "$GW_CODE"
for GW_T in label_add label_remove assign_label comment pr_close; do
  e2e_expect_line "$GW_T ValueError"
  e2e_expect_line "other-repo $GW_T ValueError"
done
e2e_expect_line "own issue-7-j1-53-1 issue-7-j1-4-2"
e2e_expect_line "other case issue-7-j1-4-3"
e2e_expect_line "no repo TypeError"
e2e_expect_line "repo None ValueError"
e2e_expect_line "repo not a name ValueError"
e2e_expect_line "items 3 records 3"

_flow_test_begin "factory github: a write with no body whose body_file names a file is not run (GH35)"
gw_start gh35-no-body needs_info
e2e_describe "plan 2.2 (body_file is a path, or null; the hash's body is b\"\" when body_file is null) and 2.3 (status --intent and confirm show the body file): a label_add item edited so body_file names a file in the outbox (<id>.body.md, the name a comment's body file has) would show a body that is never posted, so the drain prints INTENT_CHANGED=<id> recorded=<hash> current=none and posts nothing; the item stays recorded"
read -r -d '' GW_CODE <<'PY' || true
job = J()
i = record(job, '4', 'label_add', G.literal_label_add(REPO, 7, LABEL), None, ['issueUpdate'], False)
it = items()[i]
with open(os.path.join(OUT, i + '.body.md'), 'w') as fh:
    fh.write('Shown, never posted.')
put(dict(it, body_file=i + '.body.md'))
drain(job, tiers())
print('expected INTENT_CHANGED=%s recorded=%s current=none' % (i, want(it['argv'], b'')))
print('item %s posts %d' % (items()[i]['status'], len(posts())))
PY
gw_py "$GW_CODE"
e2e_expect_line "line $(printf '%s\n' "$E2E_OUT" | sed -n 's/^expected //p')"
e2e_expect_line "item recorded posts 0"

_flow_test_begin "factory github: the dedupe reads the recorded lines, not the editable items (GH36)"
gw_start gh36-dedupe needs_info
e2e_describe "plan 2.2 'Dedupe before recording' (an item with the same kind, row and non-null ref means nothing is recorded) read with design person_channels L42 (an item edited after it was recorded is not acted on): an answer to comment 31 by row 8u is recorded; its item is then edited (ref to 99; then row to 9; then kind to label_add, each alone); each time a second record of the same kind, row and ref 31 returns the first id and records nothing. One item and one intent_recorded line at the end"
read -r -d '' GW_CODE <<'PY' || true
job = J()
a = record(job, '8u', 'comment', G.literal_comment(REPO, 7), 'Retry needed.', ['issueUpdate'], False, ref=31)
orig = items()[a]
for field, value in (('ref', 99), ('row', '9'), ('kind', 'label_add')):
    put(dict(orig, **{field: value}))
    b = record(job, '8u', 'comment', G.literal_comment(REPO, 7), 'Retry needed again.', ['issueUpdate'], False, ref=31)
    print('%s %s' % (field, b == a))
put(orig)
print('items %d records %d' % (len(items()), len(events('intent_recorded'))))
PY
gw_py "$GW_CODE"
e2e_expect_line "ref True"
e2e_expect_line "row True"
e2e_expect_line "kind True"
e2e_expect_line "items 1 records 1"

_flow_test_begin "factory github: a body file that is not a regular file is not read (GH37)"
gw_start gh37-fifo needs_info
e2e_describe "plan 2.2 (the body is the file the record wrote, J/outbox/<id>.body.md) and R30: the body file replaced by a named pipe that holds exactly the recorded bytes and has no writer (so a read would give those bytes and then end) is not the file the record wrote: the drain prints INTENT_CHANGED=<id> recorded=<hash> current=none and posts nothing (Inferred: a pipe with a writer that never stops would hold the drain for ever, so only a regular file is read)"
read -r -d '' GW_CODE <<'PY' || true
job = J()
i = record(job, '4', 'comment', G.literal_comment(REPO, 7), 'Please answer NI-1.', ['issueUpdate'], False)
it = items()[i]
body = body_of(it)
path = os.path.join(OUT, it['body_file'])
os.remove(path)
os.mkfifo(path)
rd = os.open(path, os.O_RDONLY | os.O_NONBLOCK)
wr = os.open(path, os.O_WRONLY | os.O_NONBLOCK)
os.write(wr, body)
os.close(wr)
drain(job, tiers())
os.close(rd)
print('expected INTENT_CHANGED=%s recorded=%s current=none' % (i, want(it['argv'], body)))
print('item %s posts %d' % (items()[i]['status'], len(posts())))
PY
gw_py "$GW_CODE"
e2e_expect_line "line $(printf '%s\n' "$E2E_OUT" | sed -n 's/^expected //p')"
e2e_expect_line "item recorded posts 0"

_flow_test_begin "factory github: a notice waits for a confirm in the events file, not in its file alone (GH38)"
gw_start gh38-park-line needs_info
e2e_describe "plan B6 step 7 (a pending_confirm notice is dropped when the job has left state_at_write) and plan 2.2 (Dropped items: 'so a later key change cannot send a write the table dropped'), read with design person_channels L42 (an item edited after it was recorded is not acted on): when the drain makes a notice pending_confirm it first appends an intent_pending_confirm line {type, job, time, id} (Inferred line type, as intent_dropped). (1) A notice under issueUpdate confirm: PENDING_CONFIRM and one intent_pending_confirm line naming it and job issue-7-j1. Its file edited back to status recorded, the job moved to intake and the key now journal: WRITE_DROPPED job=issue-7-j1 intent=<id> state_at_write=needs_info state=intake, one intent_dropped line, nothing posted. (2) A process that died after the line and before the item was saved (the line appended here, the file still recorded): with the job in needs_info and the key still confirm, no INTENT_CHANGED line and nothing posted, and the item is pending_confirm. (3) A recorded notice edited to pending_confirm with no line (only an edit makes that), key journal, job in needs_info: INTENT_CHANGED=<id> recorded=<hash> current=<hash> field=status, nothing posted. Each of these is then dropped with drop_intent, so three intent_dropped lines in all and one INTENT_CHANGED line. (4) A recorded notice whose only intent_pending_confirm line names job issue-7-j2, the job in intake and the key journal: it is a recorded notice of this job, so it is sent (WRITE_SENT, the one post; plan B14 step 8: a recorded notice is posted although the job left its state). (5) A process that died after a person's intent_confirmed line of job issue-7-j1 and before the notice was saved as confirmed (Q16 and plan 2.3 confirm case 3; the file still recorded): with the key still confirm it is sent (WRITE_SENT, a second post), since the line says the person confirmed it. (6) Only a notice waits for or gets a confirm (plan 2.2, Q16): a blocking row-40 comment with an intent_confirmed and an intent_pending_confirm line of the job, its file recorded, the job in intake (not its state_at_write needs_info) and the key confirm: not run and not dropped (it stays recorded, still two posts and three intent_dropped lines); with the key journal it is sent (WRITE_SENT, a third post). (7) Q16 (a confirmed notice is sent whatever its key resolves to) and plan 2.3 confirm case 3: a notice under issueUpdate confirm gets PENDING_CONFIRM (issue-7-j1-4-7), a person confirms it (an intent_confirmed line of job issue-7-j1, the item saved as confirmed), and the job then moves to intake: it is sent, not dropped (WRITE_SENT, a fourth post, still three intent_dropped lines), since B6 step 7 drops a notice that is still waiting for its confirm, and this one was confirmed"
read -r -d '' GW_CODE <<'PY' || true
job = J()
c = record(job, '4', 'comment', G.literal_comment(REPO, 7), 'C.', ['issueUpdate'], False)
drain(job, tiers(issueUpdate='confirm'))
pc = events('intent_pending_confirm')
print('park lines %d %s %s' % (len(pc), pc[0]['id'] == c if pc else None, pc[0]['job'] if pc else None))
put(dict(items()[c], status='recorded'))
moved = dict(job, state='intake')
drain(moved, tiers())
print('edited posts %d dropped lines %d' % (len(posts()), len(events('intent_dropped'))))
d = record(job, '4', 'comment', G.literal_comment(REPO, 7), 'D.', ['issueUpdate'], False)
with jobs.job_lock(P, 7):
    jobs.append_event(P, 7, {'type': 'intent_pending_confirm', 'job': 'issue-7-j1', 'time': ff.utc_now(), 'id': d})
drain(job, tiers(issueUpdate='confirm'))
print('died %s posts %d' % (items()[d]['status'], len(posts())))
with jobs.job_lock(P, 7):
    G.drop_intent(P, job, d)
f = record(job, '4', 'comment', G.literal_comment(REPO, 7), 'F.', ['issueUpdate'], False)
itf = items()[f]
put(dict(itf, status='pending_confirm'))
drain(job, tiers())
print('unlined expected INTENT_CHANGED=%s recorded=%s current=%s field=status' % (f, want(itf['argv'], body_of(itf)), want(itf['argv'], body_of(itf))))
print('unlined posts %d' % len(posts()))
put(itf)
with jobs.job_lock(P, 7):
    G.drop_intent(P, job, f)
e = record(job, '4', 'comment', G.literal_comment(REPO, 7), 'E.', ['issueUpdate'], False)
with jobs.job_lock(P, 7):
    jobs.append_event(P, 7, {'type': 'intent_pending_confirm', 'job': 'issue-7-j2', 'time': ff.utc_now(), 'id': e})
drain(moved, tiers())
print('other job posts %d dropped lines %d' % (len(posts()), len(events('intent_dropped'))))
g = record(job, '4', 'comment', G.literal_comment(REPO, 7), 'G.', ['issueUpdate'], False)
with jobs.job_lock(P, 7):
    jobs.append_event(P, 7, {'type': 'intent_confirmed', 'job': 'issue-7-j1', 'time': ff.utc_now(), 'id': g})
drain(job, tiers(issueUpdate='confirm'))
print('confirm died posts %d' % len(posts()))
b = record(job, '40', 'comment', G.literal_comment(REPO, 7), 'B.', ['issueUpdate'], True)
with jobs.job_lock(P, 7):
    for t in ('intent_confirmed', 'intent_pending_confirm'):
        jobs.append_event(P, 7, {'type': t, 'job': 'issue-7-j1', 'time': ff.utc_now(), 'id': b})
drain(moved, tiers(issueUpdate='confirm'))
print('blocking confirm %s posts %d dropped lines %d' % (items()[b]['status'], len(posts()), len(events('intent_dropped'))))
drain(moved, tiers())
print('blocking journal %s posts %d' % (items()[b]['status'], len(posts())))
k = record(job, '4', 'comment', G.literal_comment(REPO, 7), 'K.', ['issueUpdate'], False)
drain(job, tiers(issueUpdate='confirm'))
with jobs.job_lock(P, 7):
    jobs.append_event(P, 7, {'type': 'intent_confirmed', 'job': 'issue-7-j1', 'time': ff.utc_now(), 'id': k})
put(dict(items()[k], status='confirmed'))
drain(moved, tiers(issueUpdate='confirm'))
print('confirmed moved %s posts %d dropped lines %d' % (items()[k]['status'], len(posts()), len(events('intent_dropped'))))
PY
gw_py "$GW_CODE"
e2e_expect_line "line PENDING_CONFIRM job=issue-7-j1 intent=issue-7-j1-4-1 kind=comment"
e2e_expect_line "park lines 1 True issue-7-j1"
e2e_expect_line "line WRITE_DROPPED job=issue-7-j1 intent=issue-7-j1-4-1 state_at_write=needs_info state=intake"
e2e_expect_line "edited posts 0 dropped lines 1"
e2e_expect_no_out "line INTENT_CHANGED=issue-7-j1-4-2 "
e2e_expect_line "died pending_confirm posts 0"
e2e_expect_line "line $(printf '%s\n' "$E2E_OUT" | sed -n 's/^unlined expected //p')"
e2e_expect_line "unlined posts 0"
e2e_expect_line "line WRITE_SENT job=issue-7-j1 intent=issue-7-j1-4-4 kind=comment"
e2e_expect_line "other job posts 1 dropped lines 3"
e2e_expect_line "line WRITE_SENT job=issue-7-j1 intent=issue-7-j1-4-5 kind=comment"
e2e_expect_line "confirm died posts 2"
e2e_expect_line "blocking confirm recorded posts 2 dropped lines 3"
e2e_expect_line "line WRITE_SENT job=issue-7-j1 intent=issue-7-j1-40-6 kind=comment"
e2e_expect_line "blocking journal sent posts 3"
e2e_expect_line "line PENDING_CONFIRM job=issue-7-j1 intent=issue-7-j1-4-7 kind=comment"
e2e_expect_line "line WRITE_SENT job=issue-7-j1 intent=issue-7-j1-4-7 kind=comment"
e2e_expect_no_out "line WRITE_DROPPED job=issue-7-j1 intent=issue-7-j1-4-7 "
e2e_expect_line "confirmed moved sent posts 4 dropped lines 3"
e2e_expect_equal "1" "$(printf '%s\n' "$E2E_OUT" | grep -c '^line INTENT_CHANGED=')" "INTENT_CHANGED lines (only the notice edited to pending_confirm)"

_flow_test_begin "factory github: a confirm or park line before a record of the same id does not count after it (GH39)"
gw_start gh39-rerecord needs_info
e2e_describe "plan 2.3 confirm case 3 and Q16 (intent_confirmed is written after the intent was recorded), plan B6 step 7, and plan 2.2 ('Dedupe before recording', k from items and write_seq): a process dies while writing the item of notice issue-7-j1-4-1, after its intent_recorded line (as GH27). Then an intent_confirmed and an intent_pending_confirm line of job issue-7-j1 name that id, and the same notice is recorded again (the same id, a second intent_recorded line). Edited to status confirmed under issueUpdate confirm: INTENT_CHANGED=<id> recorded=<hash> current=<hash> field=status and nothing posted, since the confirmation came before the record it would confirm. Restored to recorded, with the job moved to intake and the key journal: it is a recorded notice, not a parked one, so it is sent (WRITE_SENT, one post, no intent_dropped line; plan B14 step 8)"
read -r -d '' GW_CODE <<'PY' || true
job = J()
real_write = G._atomic_write
def dying(path, *a, **k):
    if path.endswith('.json'):
        os._exit(9)
    return real_write(path, *a, **k)
G._atomic_write = dying
record(job, '4', 'comment', G.literal_comment(REPO, 7), 'First.', ['issueUpdate'], False)
print('survived')
PY
gw_py "$GW_CODE"
e2e_expect_no_line "survived"
read -r -d '' GW_CODE <<'PY' || true
print('left items %d records %d' % (len(items()), len(events('intent_recorded'))))
with jobs.job_lock(P, 7):
    for t in ('intent_confirmed', 'intent_pending_confirm'):
        jobs.append_event(P, 7, {'type': t, 'job': 'issue-7-j1', 'time': ff.utc_now(), 'id': 'issue-7-j1-4-1'})
job = J()
i = record(job, '4', 'comment', G.literal_comment(REPO, 7), 'Second.', ['issueUpdate'], False)
print('id %s records %d' % (i, len(events('intent_recorded'))))
it = items()[i]
h = want(it['argv'], body_of(it))
put(dict(it, status='confirmed'))
drain(job, tiers(issueUpdate='confirm'))
print('confirmed expected INTENT_CHANGED=%s recorded=%s current=%s field=status' % (i, h, h))
print('confirmed posts %d' % len(posts()))
put(it)
drain(dict(job, state='intake'), tiers())
print('moved posts %d dropped lines %d' % (len(posts()), len(events('intent_dropped'))))
PY
gw_py "$GW_CODE"
e2e_expect_line "left items 0 records 1"
e2e_expect_line "id issue-7-j1-4-1 records 2"
e2e_expect_line "line $(printf '%s\n' "$E2E_OUT" | sed -n 's/^confirmed expected //p')"
e2e_expect_line "confirmed posts 0"
e2e_expect_line "line WRITE_SENT job=issue-7-j1 intent=issue-7-j1-4-1 kind=comment"
e2e_expect_line "moved posts 1 dropped lines 0"

_flow_test_begin "factory github: the write_recorded line, not the item file, says an item was sent (GH40)"
gw_start gh40-sent-line needs_info
e2e_describe "plan 2.2 ('Who runs an item'; an item that ran becomes sent with a write_recorded line, 5.3) and plan 'Outbox file edited -> INTENT_CHANGED; nothing runs', read with design person_channels L42: a write that ran is recorded by appending its write_recorded line first and then saving the item as sent (Inferred order, as intent_dropped and intent_pending_confirm), so the line is what says it ran. (1) A process dies after a label_add of flow:in-progress ran (one post) and while the item is being saved as sent. A person then removes the label from issue 7, so a look-first finds nothing. The next drain prints no line, makes no gh call and posts nothing (still one post), there is one write_recorded line, and the item is saved as sent with effect {label: flow:in-progress} and validates. (2) A notice made pending_confirm under issueUpdate confirm (issue-7-j1-4-2) and then edited to sent with no write_recorded line (only an edit makes one): INTENT_CHANGED=<id> recorded=<hash> current=<hash> field=status (the plan 2.2 hash, computed here), nothing posted. (3) A recorded comment (issue-7-j1-4-3) edited to sent with no write_recorded line: the same refusal for its id, nothing posted. Two INTENT_CHANGED lines in all. (4) The notice dropped with drop_intent and the comment restored to recorded: the comment is sent (WRITE_SENT, the second post)"
read -r -d '' GW_CODE <<'PY' || true
job = J()
i = record(job, '4', 'label_add', G.literal_label_add(REPO, 7, LABEL), None, ['issueUpdate'], False)
print('recorded %s' % i)
PY
gw_py "$GW_CODE"
e2e_expect_line "recorded issue-7-j1-4-1"
read -r -d '' GW_CODE <<'PY' || true
real_write = G._atomic_write
def dying(path, *a, **k):
    if path.endswith('issue-7-j1-4-1.json'):
        os._exit(9)
    return real_write(path, *a, **k)
G._atomic_write = dying
drain(J(), tiers())
print('survived')
PY
gw_py "$GW_CODE"
e2e_expect_no_line "survived"
read -r -d '' GW_CODE <<'PY' || true
i = 'issue-7-j1-4-1'
print('died %s posts %d' % (items()[i]['status'], len(posts())))
w = world()
w['issues']['7']['labels'] = []
with open(os.environ['FE_WORLD'], 'w') as fh:
    json.dump(w, fh)
open(os.path.join(BIN, 'fe-gh-calls.log'), 'w').close()
job = J()
drain(job, tiers())
with open(os.path.join(BIN, 'fe-gh-calls.log')) as fh:
    calls = len(fh.read().splitlines())
it = check(i)
print('repaired %s %s posts %d gh calls %d write_recorded %d' % (it['status'], it['effect'], len(posts()), calls, len(events('write_recorded'))))
n = record(job, '4', 'comment', G.literal_comment(REPO, 7), 'N.', ['issueUpdate'], False)
drain(job, tiers(issueUpdate='confirm'))
itn = items()[n]
hn = want(itn['argv'], body_of(itn))
put(dict(itn, status='sent', effect={'comment_id': 98}))
drain(job, tiers(issueUpdate='confirm'))
print('parked expected INTENT_CHANGED=%s recorded=%s current=%s field=status' % (n, hn, hn))
print('parked posts %d' % len(posts()))
put(itn)
c = record(job, '4', 'comment', G.literal_comment(REPO, 7), 'C.', ['issueUpdate'], False)
itc = items()[c]
hc = want(itc['argv'], body_of(itc))
put(dict(itc, status='sent', effect={'comment_id': 99}))
drain(job, tiers(issueUpdate='confirm'))
print('unbacked expected INTENT_CHANGED=%s recorded=%s current=%s field=status' % (c, hc, hc))
print('unbacked posts %d' % len(posts()))
with jobs.job_lock(P, 7):
    G.drop_intent(P, job, n)
put(itc)
drain(job, tiers())
print('end %s posts %d' % (items()[c]['status'], len(posts())))
PY
gw_py "$GW_CODE"
e2e_expect_line "died recorded posts 1"
e2e_expect_line "valid issue-7-j1-4-1 []"
e2e_expect_line "repaired sent {'label': 'flow:in-progress'} posts 1 gh calls 0 write_recorded 1"
e2e_expect_line "line PENDING_CONFIRM job=issue-7-j1 intent=issue-7-j1-4-2 kind=comment"
e2e_expect_line "line $(printf '%s\n' "$E2E_OUT" | sed -n 's/^parked expected //p')"
e2e_expect_line "parked posts 1"
e2e_expect_line "line $(printf '%s\n' "$E2E_OUT" | sed -n 's/^unbacked expected //p')"
e2e_expect_line "unbacked posts 1"
e2e_expect_line "line WRITE_SENT job=issue-7-j1 intent=issue-7-j1-4-3 kind=comment"
e2e_expect_line "end sent posts 2"
e2e_expect_equal "2" "$(printf '%s\n' "$E2E_OUT" | grep -c '^line INTENT_CHANGED=')" "INTENT_CHANGED lines (the notice once, the comment once)"

_flow_test_begin "factory github: a pull request write left recorded is not drained, and the next one drops it (GH41)"
gw_start gh41-pr-leftover open_pr
e2e_describe "review finding PR-3 and design-step E-15 ('When the write runs': row 21 records the PR write blocking and runs it at once; a parked one is released by row 41). (1) A pr_create of row 21 (issue-7-j1-21-1) recorded and never run, as a process that died before run_recorded leaves it: the drain prints no line, makes no gh call and leaves it recorded. (2) The next PR write recorded, a pr_edit of PR 12 (issue-7-j1-21-2): one intent_dropped line, naming issue-7-j1-21-1, whose item is saved as dropped. (3) The drain again: no line, no gh call, nothing posted, the pr_edit still recorded. (4) A comment notice (issue-7-j1-4-3), then a pr_create of row 40 (issue-7-j1-40-4) recorded while the pr_edit is the job's pending intent: the pending intent and the comment are not dropped, so the intent_dropped lines still name issue-7-j1-21-1 only. (5) A pr_create of row 21 (issue-7-j1-21-5) with no pending intent: the dropped ids are now issue-7-j1-21-1, issue-7-j1-21-2 and issue-7-j1-40-4, and the comment is still recorded"
read -r -d '' GW_CODE <<'PY' || true
job = J()
LOG = os.path.join(BIN, 'fe-gh-calls.log')
def calls():
    try:
        with open(LOG) as fh:
            return len(fh.read().splitlines())
    except OSError:
        return 0
def quiet(j):
    open(LOG, 'w').close()
    with jobs.job_lock(P, 7):
        got = G.drain(P, j, GH, tiers(), LOGIN)
    return '%d %s %d' % (len(got), json.dumps(got), calls())
def dropped():
    return sorted(d['id'] for d in events('intent_dropped'))
def create(j, row='21'):
    return record(j, row, 'pr_create', G.literal_pr_create(REPO, job['branch'], job['base'], 'Add a port setting'),
                  'Closes #7', ['prCreate'], True)
c = create(job)
print('create %s' % c)
print('drain create %s status %s' % (quiet(job), items()[c]['status']))
withpr = dict(job, pr=12)
e = record(withpr, '21', 'pr_edit', G.literal_pr_edit(REPO, 12), 'Closes #7', ['issueUpdate'], True)
print('edit %s dropped %s create status %s' % (e, dropped(), items()[c]['status']))
print('drain edit %s status %s posts %d' % (quiet(withpr), items()[e]['status'], len(posts())))
n = record(job, '4', 'comment', G.literal_comment(REPO, 7), 'Please answer NI-1.', ['issueUpdate'], False)
pend = create(dict(withpr, pending_intent={'id': e, 'kind': 'pr_edit', 'key': ['issueUpdate']}), row='40')
print('comment %s parked %s dropped %s edit %s comment %s' % (n, pend, dropped(), items()[e]['status'], items()[n]['status']))
q = create(job)
print('new %s dropped %s comment %s' % (q, dropped(), items()[n]['status']))
PY
gw_py "$GW_CODE"
e2e_expect_line "create issue-7-j1-21-1"
e2e_expect_line "drain create 0 [] 0 status recorded"
e2e_expect_line "edit issue-7-j1-21-2 dropped ['issue-7-j1-21-1'] create status dropped"
e2e_expect_line "drain edit 0 [] 0 status recorded posts 0"
e2e_expect_line "comment issue-7-j1-4-3 parked issue-7-j1-40-4 dropped ['issue-7-j1-21-1'] edit recorded comment recorded"
e2e_expect_line "new issue-7-j1-21-5 dropped ['issue-7-j1-21-1', 'issue-7-j1-21-2', 'issue-7-j1-40-4'] comment recorded"

# The three marker kinds (plan 1f W2-3, design-step F-11). gw_pr <name> — a
# gw_start scenario whose job issue-7-j1 is in review with PR 12, and the
# world's open PR 12 by the engine login.
gw_pr() {
  gw_start "$1" review "d['pr'] = 12"
  fe_world_pull 12 feature/issue-7-x-2 flow-e2e-engine write "Closes #7"
}

# The Python the marker scenarios add after GW_PRE. The literals are written
# here from design-step F-11, never built by the module.
read -r -d '' GW_MK <<'PY' || true
D1 = 'issue-7-j1-review-1'
D2 = 'issue-7-j1-review-2'
LIT = {'pr_review': ['gh', 'api', '--method', 'POST', 'repos/flow-e2e/scratch/pulls/12/reviews', '-f', 'event=COMMENT'],
       'pr_comment': ['gh', 'api', '--method', 'POST', 'repos/flow-e2e/scratch/issues/12/comments']}
def reply_lit(cid):
    return ['gh', 'api', '--method', 'POST', 'repos/flow-e2e/scratch/pulls/12/comments/%d/replies' % cid]
MK = {'pr_review': 'review', 'pr_comment': 'resolution', 'pr_reply': 'reply'}
CALLS = os.path.join(BIN, 'fe-gh-calls.log')
def mrecord(job, kind, rest, directive=D1, argv=None, row='26'):
    with jobs.job_lock(P, 7):
        return G.record_job_intent(P, job, row, kind, argv or LIT[kind], None, ['issueUpdate'], True, repo=REPO,
                                   directive=directive, marker_kind=MK[kind], rest=rest)
def mrun(job, iid, answer=None, lists=None):
    with jobs.job_lock(P, 7):
        try:
            return 'effect %s' % json.dumps(G.run_recorded(P, job, iid, GH, LOGIN, answer=answer, lists=lists),
                                            sort_keys=True)
        except Exception as e:
            return '%s %s' % (type(e).__name__, str(e).split(':')[0])
def knob(name, value):
    w = world()
    w['knobs'][name] = value
    with open(os.environ['FE_WORLD'], 'w', encoding='utf-8') as fh:
        json.dump(w, fh)
def reviews():
    return world().get('reviews', {}).get('12', [])
def review_posts():
    return [p for p in posts() if p['path'].endswith('/pulls/12/reviews')]
def rest_of(b):
    return b.split(b'\n', 1)[1]
def calls(part):
    try:
        with open(CALLS, encoding='utf-8') as fh:
            return sum(1 for ln in fh if part in ln)
    except OSError:
        return 0
def stub_fail(argv, text):
    # The gh stand-in's fixture for the call run_recorded makes: the item's
    # argv after gh, its body pair rewritten to body=@- (F-11), as the key
    # tests/fixtures/factory/engine/gh builds from it.
    args = argv[1:-1] + ['body=@-']
    key = ' '.join(args).replace('/', '_').replace(' ', '_')
    os.makedirs(os.path.join(BIN, 'fe-gh'), exist_ok=True)
    path = os.path.join(BIN, 'fe-gh', key + '.json')
    with open(path, 'w', encoding='utf-8') as fh:
        fh.write('fail 1 ' + text + '\n')
    return path
PY

# gw_mk <code> — gw_py with GW_MK before the code.
gw_mk() { gw_py "$GW_MK
$1"; }

_flow_test_begin "factory github: the argv, body and record of the three marker kinds (GH42)"
gw_pr gh42-marker-argv
e2e_describe "design-step F-11 and spec.md contracts: for a job with PR 12, pr_review is gh api --method POST repos/O/R/pulls/12/reviews -f event=COMMENT -F body=@<file>, pr_comment is gh api --method POST repos/O/R/issues/12/comments -F body=@<file>, and pr_reply to inline comment 77 is gh api --method POST repos/O/R/pulls/12/comments/77/replies -F body=@<file>, the body pair last; each item validates against the outbox schema with ref null, directive issue-7-j1-review-1 and marker review, resolution or reply; the body file's line 1 is <!-- FLOW_FACTORY job=issue-7-j1 event=<the recorded id> --> and the bytes after it are the rest passed in; the intent_recorded line holds directive and marker; nothing posted; the module's builders literal_pr_review, literal_pr_comment and literal_pr_reply give the same three literals"
read -r -d '' GW_CODE <<'PY' || true
job = J()
for kind, rest, argv in (('pr_review', 'Review text.\n<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[] -->', None),
                         ('pr_comment', 'Resolution.\n<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[] ESCALATED:[] DISPUTED:[] -->', None),
                         ('pr_reply', 'Fixed in the last commit.', reply_lit(77))):
    i = mrecord(job, kind, rest, argv=argv)
    it = check(i)
    full = (argv or LIT[kind]) + ['-F', 'body=@' + os.path.join(OUT, i + '.body.md')]
    b = body_of(it)
    rec = [d for d in events('intent_recorded') if d['id'] == i][0]
    print('%s argv %s ref %s directive %s marker %s' % (kind, it['argv'] == full, it['ref'], it['directive'], it['marker']))
    print('%s line1 %s' % (kind, b.split(b'\n', 1)[0] == ('<!-- FLOW_FACTORY job=issue-7-j1 event=%s -->' % i).encode()))
    print('%s rest %s' % (kind, rest_of(b) == rest.encode('utf-8')))
    print('%s record %s %s %s' % (kind, rec['directive'], rec['marker'], rec['sha256'] == want(full, b)))
print('posts %d' % len(posts()))
print('builders %s %s %s' % (G.literal_pr_review(REPO, 12) == LIT['pr_review'], G.literal_pr_comment(REPO, 12) == LIT['pr_comment'],
                             G.literal_pr_reply(REPO, 12, 77) == reply_lit(77)))
PY
gw_mk "$GW_CODE"
e2e_expect_line "builders True True True"
e2e_expect_line "valid issue-7-j1-26-1 []"
e2e_expect_line "pr_review argv True ref None directive issue-7-j1-review-1 marker review"
e2e_expect_line "pr_review line1 True"
e2e_expect_line "pr_review rest True"
e2e_expect_line "pr_review record issue-7-j1-review-1 review True"
e2e_expect_line "valid issue-7-j1-26-2 []"
e2e_expect_line "pr_comment argv True ref None directive issue-7-j1-review-1 marker resolution"
e2e_expect_line "pr_comment line1 True"
e2e_expect_line "pr_comment rest True"
e2e_expect_line "pr_comment record issue-7-j1-review-1 resolution True"
e2e_expect_line "valid issue-7-j1-26-3 []"
e2e_expect_line "pr_reply argv True ref None directive issue-7-j1-review-1 marker reply"
e2e_expect_line "pr_reply line1 True"
e2e_expect_line "pr_reply rest True"
e2e_expect_line "pr_reply record issue-7-j1-review-1 reply True"
e2e_expect_line "posts 0"

_flow_test_begin "factory github: a posted pr_review returns review_id, and answer holds the stored body and association (GH43)"
gw_pr gh43-review-post
e2e_describe "design-step F-11: run_recorded of a pr_review posts one review on PR 12 with event COMMENT (the -f event=COMMENT pair kept by the body=@- rewrite) and returns {review_id: <the world's review id>}; answer holds body equal to the stored review's body (the body file's bytes, as the world stores what it is sent) and author_association OWNER (the world answers OWNER for the engine login, gh_world.py associations); the write_recorded line holds the effect"
read -r -d '' GW_CODE <<'PY' || true
job = J()
i = mrecord(job, 'pr_review', 'Review text.\n<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[] -->')
ans = {}
got = mrun(job, i, answer=ans)
r = reviews()
print('reviews %d' % len(r))
print('got is review id %s' % (got == 'effect ' + json.dumps({'review_id': r[0]['id']})))
print('stored is body file %s' % (r[0]['body'].encode('utf-8') == body_of(items()[i])))
print('answer body %s association %s keys %s' % (ans.get('body') == r[0]['body'], ans.get('author_association'), sorted(ans)))
p = review_posts()
print('posts %d event %s' % (len(p), p[0]['fields'].get('event') if p else None))
w = [d for d in events('write_recorded') if d['id'] == i]
print('write_recorded %d %s' % (len(w), w[0]['effect'] == {'review_id': r[0]['id']} if w else None))
PY
gw_mk "$GW_CODE"
e2e_expect_line "reviews 1"
e2e_expect_line "got is review id True"
e2e_expect_line "stored is body file True"
e2e_expect_line "answer body True association OWNER keys ['author_association', 'body']"
e2e_expect_line "posts 1 event COMMENT"
e2e_expect_line "write_recorded 1 True"

_flow_test_begin "factory github: a review whose answer was lost is adopted by the replay under a new id (GH44)"
gw_pr gh44-lost-answer
e2e_describe "design-step F-11 look-first and spec.md further mutant row 'a post after a lost answer' (a): the world stores the first review POST and drops its answer (drop-answer-once), so run_recorded raises write_failed; the replay records a new intent id with the same kind, directive and marker, and its run_recorded posts nothing: the review is adopted (effect {review_id: the stored id}), exactly one review in the world and one review POST, and answer holds the found review's body and its author_association OWNER"
read -r -d '' GW_CODE <<'PY' || true
job = J()
rest = 'Review text.\n<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[] -->'
knob('drop-answer-once', True)
a = mrecord(job, 'pr_review', rest)
print('first %s' % mrun(job, a))
b = mrecord(job, 'pr_review', rest)
ans = {}
got = mrun(job, b, answer=ans)
r = reviews()
print('ids differ %s' % (a != b))
print('reviews %d posts %d' % (len(r), len(review_posts())))
print('adopted %s' % (got == 'effect ' + json.dumps({'review_id': r[0]['id']})))
print('answer body %s association %s' % (ans.get('body') == r[0]['body'], ans.get('author_association')))
PY
gw_mk "$GW_CODE"
e2e_expect_line "first Refused write_failed issue-7-j1-26-1"
e2e_expect_line "ids differ True"
e2e_expect_line "reviews 1 posts 1"
e2e_expect_line "adopted True"
e2e_expect_line "answer body True association OWNER"

_flow_test_begin "factory github: a found review whose body differs is not adopted (GH45)"
gw_pr gh45-changed-body
e2e_describe "design-step F-11 adoption byte check and spec.md further mutant row (c): the world stores the first review POST with its last character changed (store-body-changed-once) and drops the answer; the replay under a new intent id finds that review, of the same kind, directive and marker, whose bytes after line 1 differ from its own body's, and raises StageFails marker_adopt_refused <the stored review's id>; no second POST"
read -r -d '' GW_CODE <<'PY' || true
job = J()
rest = 'Review text.\n<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[] -->'
knob('drop-answer-once', True)
knob('store-body-changed-once', True)
a = mrecord(job, 'pr_review', rest)
print('first %s' % mrun(job, a))
b = mrecord(job, 'pr_review', rest)
ans = {}
got = mrun(job, b, answer=ans)
print('replay is refusal of the stored id %s' % (got == 'StageFails marker_adopt_refused %d' % reviews()[0]['id']))
print('replay %s' % got.split(' ')[:2])
print('reviews %d posts %d answer %s' % (len(reviews()), len(review_posts()), ans))
PY
gw_mk "$GW_CODE"
e2e_expect_line "first Refused write_failed issue-7-j1-26-1"
e2e_expect_line "replay is refusal of the stored id True"
e2e_expect_line "reviews 1 posts 1 answer {}"

_flow_test_begin "factory github: round 1's review is not adopted for round 2's directive (GH46)"
gw_pr gh46-two-directives
e2e_describe "design-step F-11 (the directive filter) and spec.md further mutant row (b): two pr_review intents of directives issue-7-j1-review-1 and issue-7-j1-review-2 with the same rest, each run: two reviews in the world and two review POSTs, two different review ids"
read -r -d '' GW_CODE <<'PY' || true
job = J()
rest = 'Review text.\n<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[] -->'
a = mrecord(job, 'pr_review', rest, directive=D1)
ga = mrun(job, a)
b = mrecord(job, 'pr_review', rest, directive=D2)
gb = mrun(job, b)
print('reviews %d posts %d differ %s' % (len(reviews()), len(review_posts()), ga != gb))
PY
gw_mk "$GW_CODE"
e2e_expect_line "reviews 2 posts 2 differ True"

_flow_test_begin "factory github: which refusals fail the stage and which are replayed (GH47)"
gw_pr gh47-refusals
e2e_describe "design-step F-11 'Refusals': for a pr_review, a 422 is StageFails marker_write_refused 422; 408 and 429 are write_failed; a 403 whose gh standard error says 'API rate limit exceeded for user' is write_failed, and one that says 'Resource not accessible by integration' is StageFails marker_write_refused 403; for pr_edit a 403 with 'You have exceeded a secondary rate limit' is write_failed and a plain 403 stays pr_write_refused 403 (1e); for pr_create a 403 with 'API rate limit exceeded' is write_failed and a plain 403 pr_write_refused 403. The 4xx statuses come from the world's answer-status-once; the 403 texts from a gh stand-in fixture that prints gh's line 'gh: <message> (HTTP 403)'. Nothing is stored in the world"
read -r -d '' GW_CODE <<'PY' || true
job = J()
r = mrecord(job, 'pr_review', 'Review text.\n<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[] -->')
for code in (422, 408, 429):
    knob('answer-status-once', code)
    print('review %d %s' % (code, mrun(job, r)))
argv = items()[r]['argv']
for text in ('gh: API rate limit exceeded for user ID 1. (HTTP 403)',
             'gh: Resource not accessible by integration (HTTP 403)'):
    f = stub_fail(argv, text)
    print('review 403 %s: %s' % (text.split(' ')[1], mrun(job, r)))
    os.remove(f)
e = record(job, '21', 'pr_edit', G.literal_pr_edit(REPO, 12), 'Closes #7', ['issueUpdate'], True)
eargv = items()[e]['argv']
for text in ('gh: You have exceeded a secondary rate limit. (HTTP 403)', 'gh: Forbidden (HTTP 403)'):
    f = stub_fail(eargv, text)
    print('pr_edit 403 %s: %s' % (text.split(' ')[1], mrun(job, e)))
    os.remove(f)
# Another branch than PR 12's, so the look-first finds no open PR there.
nopr = dict(job, pr=None, branch='feature/issue-7-y')
c = record(nopr, '21', 'pr_create', G.literal_pr_create(REPO, nopr['branch'], job['base'], 'Add a port setting'),
           'Closes #7', ['prCreate'], True)
cargv = items()[c]['argv']
for text in ('gh: API rate limit exceeded for user ID 1. (HTTP 403)', 'gh: Forbidden (HTTP 403)'):
    f = stub_fail(cargv, text)
    print('pr_create 403 %s: %s' % (text.split(' ')[1], mrun(nopr, c)))
    os.remove(f)
print('reviews %d' % len(reviews()))
PY
gw_mk "$GW_CODE"
e2e_expect_line "review 422 StageFails marker_write_refused 422"
e2e_expect_line "review 408 Refused write_failed issue-7-j1-26-1"
e2e_expect_line "review 429 Refused write_failed issue-7-j1-26-1"
e2e_expect_line "review 403 API: Refused write_failed issue-7-j1-26-1"
e2e_expect_line "review 403 Resource: StageFails marker_write_refused 403"
e2e_expect_line "pr_edit 403 You: Refused write_failed issue-7-j1-21-2"
e2e_expect_line "pr_edit 403 Forbidden: StageFails pr_write_refused 403"
e2e_expect_line "pr_create 403 API: Refused write_failed issue-7-j1-21-3"
e2e_expect_line "pr_create 403 Forbidden: StageFails pr_write_refused 403"
e2e_expect_line "reviews 0"

_flow_test_begin "factory github: pr_comment posts on the PR; comment still acts only on the issue (GH48)"
gw_pr gh48-pr-comment
e2e_describe "design-step F-11: a pr_comment posts to repos/O/R/issues/12/comments (the PR's conversation, kept by GitHub under the PR number) and returns {comment_id}; a pr_comment literal naming issue 7 is refused (ValueError: the literal acts on the job's PR 12); a comment literal naming 12 is still refused (ValueError: it acts only on the job's issue 7, github.py:465)"
read -r -d '' GW_CODE <<'PY' || true
job = J()
i = mrecord(job, 'pr_comment', 'Resolution.\n<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[] ESCALATED:[] DISPUTED:[] -->')
got = mrun(job, i)
p = posts()
cs = world()['comments'].get('12', [])
print('posts %d path %s' % (len(p), p[0]['path'] if p else None))
print('comment on 12 %d effect is its id %s' % (len(cs), got == 'effect ' + json.dumps({'comment_id': cs[0]['id']}) if cs else None))
for name, kind, argv in (('pr_comment on 7', 'pr_comment', G.literal_comment(REPO, 7)),):
    try:
        mrecord(job, kind, 'x', argv=argv)
        print('%s recorded' % name)
    except ValueError as e:
        print('%s ValueError %s' % (name, e))
try:
    record(job, '4', 'comment', G.literal_comment(REPO, 12), 'Not on the PR.', ['issueUpdate'], False)
    print('comment on 12 recorded')
except ValueError as e:
    print('comment on 12 ValueError %s' % e)
PY
gw_mk "$GW_CODE"
e2e_expect_line "posts 1 path repos/flow-e2e/scratch/issues/12/comments"
e2e_expect_line "comment on 12 1 effect is its id True"
e2e_expect_line "pr_comment on 7 ValueError literal for #7, not the job's #12"
e2e_expect_line "comment on 12 ValueError literal for #12, not the job's #7"

_flow_test_begin "factory github: a reply goes to its inline comment, is adopted by in_reply_to_id, and one lists dict reads the list once (GH49)"
gw_pr gh49-replies
e2e_describe "design-step F-11: a pr_reply to inline comment 77 posts to repos/O/R/pulls/12/comments/77/replies and returns {comment_id}; with its answer dropped, the replay under a new id adopts the reply whose in_reply_to_id is 77 (one reply POST, not two), while a reply of the same directive to comment 78 is not taken for it; three replies (to 78, 79 and 80) run with one lists dict read repos/O/R/pulls/12/comments once (the gh stand-in's call log)"
read -r -d '' GW_CODE <<'PY' || true
job = J()
w = world()
w['inline'] = {'12': [{'id': n, 'author': {'login': 'reviewer', 'type': 'User'}, 'path': 'README.md',
                       'body': 'Please fix %d.' % n, 'in_reply_to_id': None, 'created_at': '2026-11-16T00:00:00Z',
                       'updated_at': '2026-11-16T00:00:00Z'} for n in (77, 78, 79, 80)]}
w['next_id'] = 100
with open(os.environ['FE_WORLD'], 'w', encoding='utf-8') as fh:
    json.dump(w, fh)
knob('drop-answer-once', True)
a = mrecord(job, 'pr_reply', 'Fixed.', argv=reply_lit(77))
print('first %s' % mrun(job, a))
p = posts()
print('posts %d path %s' % (len(p), p[0]['path']))
b = mrecord(job, 'pr_reply', 'Fixed.', argv=reply_lit(77))
got = mrun(job, b)
mine = [c for c in world()['inline']['12'] if c['in_reply_to_id'] == 77]
print('replay adopted %s replies to 77 %d posts %d' % (got == 'effect ' + json.dumps({'comment_id': mine[0]['id']}), len(mine), len(posts())))
open(CALLS, 'w').close()
lists = {}
for n in (78, 79, 80):
    i = mrecord(job, 'pr_reply', 'Fixed %d.' % n, argv=reply_lit(n))
    print('reply %d %s' % (n, mrun(job, i, lists=lists).split(' ')[0]))
print('list reads %d' % calls('repos/flow-e2e/scratch/pulls/12/comments?'))
print('replies %d posts %d' % (len([c for c in world()['inline']['12'] if c['in_reply_to_id']]), len(posts())))
PY
gw_mk "$GW_CODE"
e2e_expect_line "first Refused write_failed issue-7-j1-26-1"
e2e_expect_line "posts 1 path repos/flow-e2e/scratch/pulls/12/comments/77/replies"
e2e_expect_line "replay adopted True replies to 77 1 posts 1"
e2e_expect_line "reply 78 effect"
e2e_expect_line "reply 79 effect"
e2e_expect_line "reply 80 effect"
e2e_expect_line "list reads 1"
e2e_expect_line "replies 4 posts 4"

_flow_test_begin "factory github: the sent short-circuit reads the stored review back (GH50)"
gw_pr gh50-short-circuit
e2e_describe "design-step F-11 (the body reaches the ledger on every path): a pr_review posted, then run_recorded again for the same intent (it has a write_recorded line): no POST, the effect, answer body equal to the stored review's body and author_association OWNER; with the reviews list failing (reviews_list_fails [12]) Refused write_failed; with the stored review's text after line 1 edited (as fe_world_patch leaves it) StageFails marker_adopt_refused <id> and answer left empty; with the review deleted (fe_world_delete review <id>) StageFails marker_adopt_refused <id> missing, no POST and answer left empty"
read -r -d '' GW_CODE <<'PY' || true
job = J()
i = mrecord(job, 'pr_review', 'Review text.\n<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[] -->')
first = mrun(job, i)
rid = reviews()[0]['id']
ans = {}
again = mrun(job, i, answer=ans)
print('again same %s posts %d' % (again == first, len(review_posts())))
print('answer body %s association %s' % (ans.get('body') == reviews()[0]['body'], ans.get('author_association')))
knob('reviews_list_fails', [12])
print('list fails %s' % mrun(job, i, answer={}))
knob('reviews_list_fails', [])
w = world()
w['reviews']['12'][0]['body'] = w['reviews']['12'][0]['body'].split('\n', 1)[0] + '\nA person edited this.'
with open(os.environ['FE_WORLD'], 'w', encoding='utf-8') as fh:
    json.dump(w, fh)
ans = {}
got = mrun(job, i, answer=ans)
print('edited is refusal %s answer %s' % (got == 'StageFails marker_adopt_refused %d' % rid, ans))
with open(os.path.join(E2E, 'rid'), 'w') as fh:
    fh.write(str(rid))
PY
gw_mk "E2E = '$E2E_DIR'
$GW_CODE"
e2e_expect_line "again same True posts 1"
e2e_expect_line "answer body True association OWNER"
e2e_expect_line "list fails Refused write_failed issue-7-j1-26-1"
e2e_expect_line "edited is refusal True answer {}"
fe_world_delete review "$(cat "$E2E_DIR/rid")"
read -r -d '' GW_CODE <<'PY' || true
job = J()
ans = {}
got = mrun(job, 'issue-7-j1-26-1', answer=ans)
with open(os.path.join(E2E, 'rid')) as fh:
    rid = fh.read()
print('deleted is missing refusal %s answer %s posts %d reviews %d' % (got == 'StageFails marker_adopt_refused %s missing' % rid, ans, len(review_posts()), len(reviews())))
PY
gw_mk "E2E = '$E2E_DIR'
$GW_CODE"
e2e_expect_line "deleted is missing refusal True answer {} posts 1 reviews 0"

_flow_test_begin "factory github: a list item that is not an object is skipped by the look-first read (GH50b)"
gw_pr gh50b-null-item
e2e_describe "design-step F-11 (a list item that is not a JSON object is skipped, as _look's comment branch skips one, github.py:955-957): the world stores the first review POST and drops its answer; the scenario reads the reviews list through the gh stand-in once (the world's answer), puts null first in its first page and writes that as the stand-in's fixture for the look-first call; the replay under a new id adopts the stored review, with no second POST and no exception"
read -r -d '' GW_CODE <<'PY' || true
import subprocess
job = J()
rest = 'Review text.\n<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[] -->'
knob('drop-answer-once', True)
a = mrecord(job, 'pr_review', rest)
print('first %s' % mrun(job, a))
args = ['api', '--paginate', '--slurp', 'repos/flow-e2e/scratch/pulls/12/reviews?per_page=100']
pages = json.loads(subprocess.run([GH] + args, capture_output=True, text=True, check=True).stdout)
pages[0].insert(0, None)
key = ' '.join(args).replace('/', '_').replace(' ', '_')
os.makedirs(os.path.join(BIN, 'fe-gh'), exist_ok=True)
with open(os.path.join(BIN, 'fe-gh', key + '.json'), 'w', encoding='utf-8') as fh:
    json.dump(pages, fh)
b = mrecord(job, 'pr_review', rest)
got = mrun(job, b)
print('replay %s' % got.split(' ')[0])
print('adopted %s reviews %d posts %d' % (got == 'effect ' + json.dumps({'review_id': reviews()[0]['id']}), len(reviews()), len(review_posts())))
PY
gw_mk "$GW_CODE"
e2e_expect_line "first Refused write_failed issue-7-j1-26-1"
e2e_expect_line "replay effect"
e2e_expect_line "adopted True reviews 1 posts 1"

_flow_test_begin "factory github: an outbox item and line written before 1f still run; a directive the line lacks is refused (GH51)"
gw_pr gh51-old-lines
e2e_describe "design-step F-11 (_checked reads an absent directive or marker as null on the line and on the item): a comment item whose file and intent_recorded line both lack directive and marker (as 1e wrote them) validates against the outbox schema and the drain sends it; a pr_review item whose directive is set, against an intent_recorded line with the directive key removed, raises IntentChanged field=directive"
read -r -d '' GW_CODE <<'PY' || true
job = J()
c = record(job, '4', 'comment', G.literal_comment(REPO, 7), 'Please answer NI-1.', ['issueUpdate'], False)
r = mrecord(job, 'pr_review', 'Review text.\n<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[] -->')
it = items()[c]
it.pop('directive', None)
it.pop('marker', None)
put(it)
lines = []
with open(os.path.join(JD, 'events.jsonl'), encoding='utf-8') as fh:
    for ln in fh:
        d = json.loads(ln)
        if d.get('type') == 'intent_recorded' and d['id'] == c:
            d.pop('directive', None)
            d.pop('marker', None)
        if d.get('type') == 'intent_recorded' and d['id'] == r:
            d.pop('directive', None)
        lines.append(json.dumps(d))
with open(os.path.join(JD, 'events.jsonl'), 'w', encoding='utf-8') as fh:
    fh.write('\n'.join(lines) + '\n')
print('old keys %s' % sorted(k for k in items()[c] if k in ('directive', 'marker')))
check(c)
drain(job, tiers())
print('comment %s' % items()[c]['status'])
with jobs.job_lock(P, 7):
    try:
        G.run_recorded(P, job, r, GH, LOGIN)
        print('review ran')
    except G.IntentChanged as e:
        print('review %s' % e.line.split(' ')[-1])
print('reviews %d' % len(reviews()))
PY
gw_mk "$GW_CODE"
e2e_expect_line "old keys []"
e2e_expect_line "valid issue-7-j1-4-1 []"
e2e_expect_line "line WRITE_SENT job=issue-7-j1 intent=issue-7-j1-4-1 kind=comment"
e2e_expect_line "comment sent"
e2e_expect_line "review field=directive"
e2e_expect_line "reviews 0"

_flow_test_begin "factory github: a failed look-first read after a lost answer is write_failed, never a second POST (GH52)"
gw_pr gh52-read-fails
e2e_describe "design-step F-11 and F-12 ('A failed look-first read inside these writes is write_failed'): the world stores the first review POST and drops its answer; the replay under a new intent id with the reviews list failing (reviews_list_fails [12]) raises write_failed, with no second POST and exactly one review in the world"
read -r -d '' GW_CODE <<'PY' || true
job = J()
rest = 'Review text.\n<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[] -->'
knob('drop-answer-once', True)
a = mrecord(job, 'pr_review', rest)
print('first %s' % mrun(job, a))
knob('reviews_list_fails', [12])
b = mrecord(job, 'pr_review', rest)
print('replay %s' % mrun(job, b))
print('reviews %d posts %d' % (len(reviews()), len(review_posts())))
PY
gw_mk "$GW_CODE"
e2e_expect_line "first Refused write_failed issue-7-j1-26-1"
e2e_expect_line "replay Refused write_failed issue-7-j1-26-2"
e2e_expect_line "reviews 1 posts 1"

_flow_test_begin "factory github: a marker item left recorded is not drained, and the next one of its kind, directive and marker drops it (GH53)"
gw_pr gh53-leftover
e2e_describe "design-step F-11 ('Who runs them'): a pr_review recorded and never run (a process that died before run_recorded): the drain makes no POST and leaves it recorded; a pr_review of another directive is recorded; a new pr_review of the first one's kind, directive and marker writes one intent_dropped line, naming the leftover only, and its run posts exactly one review"
read -r -d '' GW_CODE <<'PY' || true
job = J()
rest = 'Review text.\n<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[] -->'
a = mrecord(job, 'pr_review', rest)
drain(job, tiers())
print('after drain posts %d status %s' % (len(posts()), items()[a]['status']))
other = mrecord(job, 'pr_review', rest, directive=D2)
b = mrecord(job, 'pr_review', rest)
print('dropped %s' % [d['id'] for d in events('intent_dropped')])
print('status %s %s' % (items()[a]['status'], items()[other]['status']))
print('run %s' % mrun(job, b).split(' ')[0])
print('reviews %d posts %d' % (len(reviews()), len(review_posts())))
PY
gw_mk "$GW_CODE"
e2e_expect_line "lines 0"
e2e_expect_line "after drain posts 0 status recorded"
e2e_expect_line "dropped ['issue-7-j1-26-1']"
e2e_expect_line "status dropped recorded"
e2e_expect_line "run effect"
e2e_expect_line "reviews 1 posts 1"
