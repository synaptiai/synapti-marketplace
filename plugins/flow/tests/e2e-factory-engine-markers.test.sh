# shellcheck shell=bash
# flow-test: alone
# flow-test: own-part
# The factory engine's marker code (bin/_flow_factory_markers.py, #359 plan
# task W2-2): the cycle-line grammar and its canonical line, the posted
# marker and reply bodies, merge's count, the ledger's reader and writer,
# the marker read, the digest a ready job's fingerprint takes, and marker
# agreement. Each scenario runs the module through fe_py, against the
# stateful gh stand-in (tests/fixtures/factory/engine/gh with a world file)
# where it reads GitHub, and, where the plan names merge's verdict as the
# source, runs merge.md's own Finding-Ledger fence against the same world.
#
# Ways it can be wrong, written down before the code (spec.md risk rows
# "how the factory counts the ledger" and "what marker agreement compares",
# plan W2-2 "Failure modes"):
#   - findings are resolved across every later resolution instead of by the
#     latest one (MK-V8)
#   - a resolution id outside the ID allowlist is posted as engine text: an
#     id holding --> closes the engine's comment early and posts a live
#     mention (MK-P2)
#   - agreement or the digest selects markers with the strict cycle-line
#     parser, or with Python's \d (which matches non-ASCII digits), instead
#     of merge's prefix pattern, so a trusted body merge reads as the latest
#     marker is skipped (MK-A9, MK-D1)
#   - the count reads only the cycle line, or the raw copy (MK-C3, MK-C6)
#   - a pattern crosses a line end (MK-C4)
#   - a row field outside its allowlist is posted as engine text (MK-P2)
#   - an id match without the body hash (MK-A1, MK-A12)
#   - the trust filter or the hash check applied on one endpoint only
#     (MK-A10, MK-A11, MK-A12)
#   - any recorded engine id instead of the ledger's latest (MK-A4)
#   - outsiders counted (MK-A2, MK-A10); an older trusted foreign marker
#     counted (MK-A5)
#   - a null body read as no marker (MK-A6)
#   - a list failure read as "no markers" (MK-R1, MK-D1)
#   - the digest counting only trusted authors, so an outsider's marker
#     raises no event (MK-D1)
#   - the digest skipping, hashing or searching a non-string body (MK-D1)
#   - a list item that is not a JSON object read with .get, an
#     AttributeError that wait's github() does not catch (MK-A6, MK-D1)
#   - read_markers run through the github module's _gh, whose fixed 15 s
#     limit ignores the pass's time left (MK-R1)
#   - FINDINGS minus RESOLVED taken as a set difference (MK-C5)
#   - a negative limit handed to clean_post, which then cuts instead of
#     refusing (MK-B3)
#   - a NUL byte in worker text left in a posted body: the token checks
#     read FINDINGS:<NUL>[ as no token, while merge's bash drops the NUL
#     and counts one (MK-B5)
#   - the ledger written in a form other than its canonical text, or written
#     when the new list does not validate (MK-L1)
#
# The trust list, merge's fence and the in/ texts (plan W3-2, spec.md risk
# row "where the trust list comes from"), written down before the code:
#   - the list read through cascade-resolve.sh value mode or a Python copy,
#     not merge's own block (MK-T1..MK-T4c: merge's fence prints the list)
#   - the block run in the job clone (MK-T5)
#   - HOME, CLAUDE_CONFIG_DIR, FLOW_USER_SETTINGS or CLAUDE_PLUGIN_ROOT left
#     out of the block's environment (MK-T3, MK-T4b, MK-T3b, MK-T3)
#   - a block that hangs with no limit, or whose children keep running after
#     its time-out (MK-T9)
#   - a fixed limit whatever the caller's deadline leaves, a deadline cut
#     reported as trust_block_unreadable, every time-out under a deadline
#     taken for a budget skip, a block started under a limit below 1 s
#     (MK-T9b)
#   - the resolver's exit read from the block's output, which discards it,
#     or from a second process outside the block's limit (MK-T8)
#   - review-context.env written for a job with no PR or head (MK-X1)
#   - a slice of the block that starts or ends on the wrong line, or one of
#     unpaired markers (MK-T7, MK-T1)
#   - a missing jq left to skip every source silently, or checked only with
#     command -v (MK-T6)
#   - an empty user-settings answer treated as a failure (MK-T8)
#   - merge's default case (no source, no install) treated as a failure
#     (MK-T4c)
#   - REVIEW_CYCLE written as 0, or as the round alone (MK-X1)
#   - MARKER_CYCLE counted from GitHub instead of the ledger (MK-X1)
#   - an untrusted item listed in pr-feedback.md; an item matched as
#     engine-posted by an id from another endpoint's ledger entry; a reply
#     returned as a reply target; a list item that is not a JSON object read
#     with .get (MK-X2)
#   - merge's fence run before it is checked, or cut on the wrong lines
#     (MK-M1, MK-M2)
#
# The six facts built, the seam and decide's StageFails (plan W4-1, spec.md
# risk row "which review counts at the gate" and the further row "a marker
# read that fails"), written down before the code:
#   - a review valid at H by round and head only (MK-V1, MK-V2; RT-K1 in the
#     route file for the route check)
#   - a missing gate record at H that raises, so the event waits (MK-V7)
#   - the route check read from job.gate, from the record files only
#     (missing the gate result being decided), or from the oldest record of
#     H (MK-V9, MK-V11)
#   - ledger_passes outside the review state reading the bodies from GitHub
#     (MK-V9b)
#   - the review state counting the raw copies (MK-V5)
#   - a ledger that does not parse read as an empty ledger (MK-V4)
#   - a body check_bodies refuses, or a StageFails from a fact, escaping
#     decide as a crash (MK-V6, MK-S5)
#   - a replayed held sync result replaced instead of failed as held (MK-S6)
#   - a trust-block failure in sync not failing the stage (MK-S8)
#   - Pass.trust() with no deadline, or a deadline cut handled as a failure
#     (MK-S5b)
#   - a read failure in ready read as disagreement, or only MarkerReadFailed
#     caught there (MK-S8b)
#   - since reset on every pass, or a marker_read_failed line per pass
#     (MK-S10)
#   - the read state taken over the whole events file instead of after the
#     last move into ready, or none found for a job seeded into ready with no
#     transition line (MK-S10b, MK-S10)
#   - MARKER_READ_FAILED printed only by the fact, so a pass that raises no
#     event prints nothing (MK-S10c), or printed twice in one pass (MK-S10)
#   - marker_read_ok written when the lists read but the trust block failed
#     (MK-S8b)
#   - the trust list resolved more than once per pass, not recorded, or its
#     file rewritten on every pass (MK-T10)
#   - an escalated review that changed an approved spec reaching sync without
#     a new approval (MK-V3)
#
# The stage's writes, the ledger writer, holds and the foreign-marker line
# (plan W5-1, spec.md risk row "holds of marker writes" and the further rows
# "a post after a lost answer" and "the size and token checks"), written
# down before the code:
#   - a post before the push, or a held marker released before the push
#     when the push is held only under tiers.push confirm (MK-W3, MK-H6)
#   - a marker posted twice after a lost answer, or the replay matching only
#     its own intent id (MK-W5, MK-W9, MK-W3)
#   - a push replayed after it landed and a later post failed (MK-W3)
#   - a skipped push whose result names another head still refuses (MK-W3)
#   - the ledger's hash taken from the bytes sent (MK-W8)
#   - a reply to an id the launch did not list, or to an id read from
#     pr-feedback.md's text (MK-W4); a reply body built without reply_body
#     (MK-W4b); a new list cache per reply (MK-W4)
#   - a refused later post leaving the stage counted twice (MK-W4c, MK-W6,
#     MK-W7)
#   - a release that records nothing, so the replay parks again; a release
#     recorded with no marker_posted line, or only on row 41 (MK-H1)
#   - the push held after a marker (MK-H1, MK-H2, MK-H6)
#   - a replay of the release of a held marker (row 41 or 41k) after a
#     stop or an events_unwritable between record_marker's ledger entry and
#     its marker_posted line appending a second ledger entry for the same
#     intent, or leaving the line missing (MK-H7)
#   - replies never covered when there is none to post, or covered by any
#     one sent reply (MK-H4); a marker covered only by its ledger entry
#     (MK-H5)
#   - an oversized rework resolution body posted (MK-W10)
#   - two foreign_markers lines on row 31b, or one written again by rebuild
#     (MK-S4)
#   - a replay that finds a ledger entry with no marker_posted line (a stop
#     between record_marker's two writes) skips it and writes no line, so
#     a rebuild of a lost ledger file drops the entry; or the line written
#     again on every replay, or posted again (MK-W11)
#   - status taking the association from a line a replay wrote back, which
#     holds no answer of GitHub, and warning that the engine is off the
#     trust list (MK-W11)
#   - a new job of the issue reading the terminal job's J/round-<k>/
#     ledger, gate records or route.env, or its J/review and J/in-copies,
#     so its latest pair, its first cycle numbers and agreement are the old
#     job's (MK-L2); the old job's files deleted instead of archived (MK-L2)
#
# A ready job's markers in its sync fingerprint (plan W6-1, spec.md AC5,
# AC8 and AC13), written down before the code:
#   - a marker change on a ready job not seen, so no event (MK-S1, MK-S2,
#     MK-S3, MK-S11, MK-S12); an association change or a trust list change
#     not seen (MK-S1b, MK-S1c); the trust list read for a job outside ready
#     (MK-S1c, MK-T11)
#   - the digest selecting with the strict parser instead of merge's
#     pattern (MK-S12), or failing on a body that is not a string (MK-S11)
#   - a failed read setting the sync incomplete, stopping the listing or
#     moving no last_sync_at (MK-S7, MK-S7d); a failure decided as a
#     disagreement (MK-S7); a failure holding back a person's command
#     (MK-S7b)
#   - since reset, a line per pass, a stale MARKER_READ_FAILED after
#     recovery, or no marker_read_ok when nothing changed (MK-S7, MK-S7c,
#     MK-S8c)
#   - a marker read or the trust block run with no limit from the pass's
#     time (MK-S7d, MK-S7e), or a deadline kill kept as a failure (MK-S7e)
#   - a job whose read was skipped given a fingerprint (MK-S13), or its
#     baseline taken from a later read instead of its sync_seen (MK-S13b)
#   - wait waking on a lasting failure, recording a trust lookup, or not
#     waking at recovery on a change made during the failure (MK-S9)
#   - the trust block run once per job instead of once per pass (MK-T11)
#
# Every expected value is written out by hand from the plan line, design
# decision (design-step F-09, F-10, F-13, F-14, F-16, F-24), spec.md line or
# merge.md fence output named in each scenario's description; none comes
# from the module.
#
# MK_ONLY=<id> or "<id> <id> ..." runs only those scenarios; an id that
# names no scenario fails the file.

{ [ -n "${REPO_ROOT:-}" ] && declare -F _flow_assert_fail >/dev/null \
    && source "$REPO_ROOT/plugins/flow/tests/lib/e2e.sh"; } || {
  printf '%s\n' "cannot load tests/lib/e2e.sh; run this file with plugins/flow/tests/run.sh" >&2
  return 1 2>/dev/null; exit 1
}
# shellcheck source=lib/factory-e2e.sh
source "$REPO_ROOT/plugins/flow/tests/lib/factory-e2e.sh" || {
  printf '%s\n' "cannot load tests/lib/factory-e2e.sh" >&2
  return 1 2>/dev/null; exit 1
}

# MK_ONLY="<id> <id> ..." runs only those scenarios; an id that names no
# scenario fails the file.
_mk_ran=" "
mk_run() {
  [ -z "${MK_ONLY:-}" ] || case " $MK_ONLY " in *" $1 "*) ;; *) return 1 ;; esac
  _mk_ran="$_mk_ran$1 "
}

MERGE_MD="$E2E_PLUGIN_DIR/commands/merge.md"
MK_LEDGER_FENCE='### Finding-Ledger Gate'

# The engine marker lines and the clean bodies the engine's review and
# resolution markers carry in the agreement scenarios (design-step F-10: the
# engine marker on line 1, the cycle line last).
MK_MARK_R='<!-- FLOW_FACTORY job=issue-3-j1 event=issue-3-j1-27-1 -->'
MK_MARK_S='<!-- FLOW_FACTORY job=issue-3-j1 event=issue-3-j1-27-2 -->'
MK_REV_CLEAN="$MK_MARK_R
The review found nothing to fix.
<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[] -->"
MK_RES_CLEAN="$MK_MARK_S
Nothing to resolve.
<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[] ESCALATED:[] DISPUTED:[] -->"
MK_RES_ESCALATED="$MK_MARK_S
Nothing to resolve.
<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[] ESCALATED:[F1] DISPUTED:[] -->"

# The statements every module call starts with.
read -r -d '' MK_PRE <<'PY' || true
import sys
sys.dont_write_bytecode = True
import hashlib, json, os, subprocess, time
import _flow_factory as ff
import _flow_factory_markers as M
REPO = 'flow-e2e/scratch'
LOGIN = 'flow-e2e-engine'
# merge.md's TRUST_DEFAULT, the list a scratch HOME with no settings gives.
TRUST = ['OWNER', 'MEMBER', 'COLLABORATOR']
GH = ff.which_real('gh')
def W():
    with open(os.environ['FE_WORLD'], encoding='utf-8') as fh:
        return json.load(fh)
def wsave(w):
    with open(os.environ['FE_WORLD'], 'w', encoding='utf-8') as fh:
        json.dump(w, fh)
def wadd(field, login, body):
    # One more item of the world's PR 7, numbered as the stub numbers what it
    # stores (one above every id it holds).
    w = W()
    ids = [x['id'] for f in ('comments', 'reviews', 'inline') for v in (w.get(f) or {}).values() for x in v]
    nid = max([w.get('next_id', 1)] + [i + 1 for i in ids])
    it = {'id': nid, 'author': {'login': login, 'type': 'User'}, 'body': body}
    if field == 'reviews':
        it.update(state='COMMENTED', submitted_at='2026-11-16T00:00:00Z')
    else:
        it.update(created_at='2026-11-16T00:00:00Z', updated_at='2026-11-16T00:00:00Z')
    w.setdefault(field, {}).setdefault('7', []).append(it)
    w['next_id'] = nid + 1
    wsave(w)
    return nid
def gh(*args):
    p = subprocess.run([GH] + list(args), capture_output=True, text=True)
    print('gh %s exit %d' % (args[2], p.returncode))
def body(i):
    w = W()
    for f in ('reviews', 'comments'):
        for x in (w.get(f) or {}).get('7', []):
            if x['id'] == i:
                return x['body']
    return None
def read(deadline=None):
    return M.read_markers(GH, REPO, 7, os.getcwd(), deadline)
def count(rev, res):
    c = M.merge_count(rev, res)
    print('merge_count unresolved=%s escalated=%s' % (json.dumps(c['unresolved']), json.dumps(c['escalated'])))
    return c
PY

# The job, the ledger and agreement, for the scenarios that read a job's
# ledger (mk_world ... job made the probe record and job issue-3-j1).
read -r -d '' MK_JOB <<'PY' || true
import _flow_factory_jobs as jobs
import _flow_factory_schema as schema
P = jobs.resolve()
JOB = jobs.read_job(P, 3)
JD = jobs.job_dir(P, 3)
LEDGER_SCHEMA = os.path.join(ff.PLUGIN_ROOT, 'schemas', 'v1', 'factory-ledger.schema.json')
ROUTE = {'risk': 'low', 'security_runs': 1, 'integration': False, 'critic': False, 'head': 'a' * 40,
         'basis': 'gate_record'}
def ent(i, stage='review', rnd=0, cycle=1, findings=(), resolved=(), escalated=(), disputed=()):
    # A ledger entry for the world's item i, its sha256 the hash of the body
    # the world holds (design-step F-13: the body GitHub returned).
    w = W()
    kind = 'review' if any(x['id'] == i for x in (w.get('reviews') or {}).get('7', [])) else 'resolution'
    return {'kind': kind, 'stage': stage, 'round': rnd, 'directive': 'issue-3-j1-%s-%d' % (stage, rnd + 1),
            'intent': 'issue-3-j1-27-%d' % i, 'id': i, 'head_end': 'a' * 40,
            'sha256': hashlib.sha256(body(i).encode('utf-8')).hexdigest(), 'cycle': cycle,
            'findings': list(findings), 'resolved': list(resolved), 'escalated': list(escalated),
            'disputed': list(disputed), 'route': dict(ROUTE) if kind == 'review' else None}
def led(rnd, *entries):
    errs = schema.validate(list(entries), LEDGER_SCHEMA)
    print('ledger round-%d valid %s' % (rnd, errs == []))
    d = os.path.join(JD, 'round-%d' % rnd)
    os.makedirs(d, exist_ok=True)
    with open(os.path.join(d, 'ledger.json'), 'w', encoding='utf-8') as fh:
        json.dump(list(entries), fh)
def agree(c=None, r=None):
    if c is None:
        c, r = read()
    a = M.agreement(P, JOB, c, r, TRUST)
    print('agree %s review=%s resolution=%s' % (a['agree'], a['review']['reason'], a['resolution']['reason']))
    return a
PY

mk_py() { fe_py "$MK_PRE
$1"; }
mk_job_py() { fe_py "$MK_PRE
$MK_JOB
$1"; }

# mk_world <scenario> <description> [job] — a scratch repository and a world
# for flow-e2e/scratch holding PR 7 by the engine login; with job, also the
# probe record (which makes F) and job issue-3-j1 in review.
mk_world() {
  fe_new "$1"
  e2e_describe "$2"
  e2e_repo main
  fe_world_new flow-e2e-engine flow-e2e/scratch
  fe_world_pull 7 feature/issue-3-x-2 flow-e2e-engine write "Closes #3"
  if [ "${3:-}" = job ]; then
    fe_record
    fe_job 3 review
  fi
}

# mk_engine_pair [review body] [resolution body] — the engine's review and
# resolution markers on PR 7 (association OWNER, the world's default for the
# engine login); their ids in MK_R and MK_S.
mk_engine_pair() {
  fe_world_review 7 flow-e2e-engine "${1:-$MK_REV_CLEAN}"
  MK_R=$FE_WORLD_LAST_ID
  fe_world_pr_comment 7 flow-e2e-engine "${2:-$MK_RES_CLEAN}"
  MK_S=$FE_WORLD_LAST_ID
}

# mk_fence — merge.md's Finding-Ledger fence, with the factory gh stand-in
# first on PATH, against the world, for PR 7. mk_fence_read_ok — its output
# holds neither line a wrongly wired stand-in gives (merge.md:392, :402), so
# a block comes from the bodies the scenario meant.
mk_fence() { e2e_run_fence "$@" "$MERGE_MD" "$MK_LEDGER_FENCE" 7; }
mk_fence_read_ok() {
  e2e_expect_no_out "gh API unavailable"
  e2e_expect_no_out "markers could not be parsed"
}

# ---------------------------------------------------------------- MK-P1
if mk_run MK-P1; then
_flow_test_begin "factory markers: the cycle-line parser accepts merge's forms and gives the canonical line (MK-P1)"
mk_world mk-p1-parse "design-step F-09: a marker after text on its line, two spaces before -->, a 7-field row -> accepted, canonical line with one space before -->; RESOLVED:[F1, F2] -> ids F1 and F2, canonical RESOLVED:[F1,F2]; a 5-field row -> accepted"
mk_py "
for kind, text in [('review', 'x <!-- FLOW_REVIEW_CYCLE:2 FINDINGS:[F1|P1|sec|a.py:3|open|HIGH|consensus]  -->'),
                   ('resolution', '<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[F1, F2] ESCALATED:[] DISPUTED:[] -->'),
                   ('review', '<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[F1|P2|style|b.py:9|open] -->')]:
    c = M.parse_cycle(text, kind)
    print('canonical ' + M.cycle_line(c))
    print('ids findings=%s resolved=%s' % (json.dumps(c['findings']), json.dumps(c['resolved'])))
"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "canonical <!-- FLOW_REVIEW_CYCLE:2 FINDINGS:[F1|P1|sec|a.py:3|open|HIGH|consensus] -->"
e2e_expect_line 'ids findings=["F1"] resolved=[]'
e2e_expect_line "canonical <!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[F1,F2] ESCALATED:[] DISPUTED:[] -->"
e2e_expect_line 'ids findings=[] resolved=["F1", "F2"]'
e2e_expect_line "canonical <!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[F1|P2|style|b.py:9|open] -->"
fi

# ---------------------------------------------------------------- MK-P2
if mk_run MK-P2; then
_flow_test_begin "factory markers: the cycle-line parser refuses each field and id outside its allowlist (MK-P2)"
mk_world mk-p2-refuse "design-step F-09 and references/finding-ledger-parser.md:24-49: one refusal per case (a category holding --> @someone <!--, priority P4, status closed, ID 1F, a 6-field row, disposition fix, confidence LOW? and high, two cycle markers, RESOLVED:[F1 --> @x <!--], ESCALATED:[a>b], DISPUTED:[@x]); empty arrays accepted (the control)"
mk_py "
R = '<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[%s] -->'
cases = [
    ('category', 'review', R % 'F1|P1|x --> @someone <!--|a.py:1|open'),
    ('priority', 'review', R % 'F1|P4|sec|a.py:1|open'),
    ('status', 'review', R % 'F1|P1|sec|a.py:1|closed'),
    ('id', 'review', R % '1F|P1|sec|a.py:1|open'),
    ('six-fields', 'review', R % 'F1|P1|sec|a.py:1|open|HIGH'),
    ('disposition', 'review', R % 'F1|P1|sec|a.py:1|open|HIGH|fix'),
    ('confidence-mark', 'review', R % 'F1|P1|sec|a.py:1|open|LOW?|consensus'),
    ('confidence-case', 'review', R % 'F1|P1|sec|a.py:1|open|high|consensus'),
    ('two-markers', 'review', (R % '') + chr(10) + (R % '')),
    ('resolved-id', 'resolution', '<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[F1 --> @x <!--] ESCALATED:[] DISPUTED:[] -->'),
    ('escalated-id', 'resolution', '<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[] ESCALATED:[a>b] DISPUTED:[] -->'),
    ('disputed-id', 'resolution', '<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[] ESCALATED:[] DISPUTED:[@x] -->'),
    ('control', 'resolution', '<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[] ESCALATED:[] DISPUTED:[] -->'),
]
for label, kind, text in cases:
    try:
        M.parse_cycle(text, kind)
        print('accepted ' + label)
    except M.CycleInvalid:
        print('refused ' + label)
"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
for MK_C in category priority status id six-fields disposition confidence-mark confidence-case two-markers \
    resolved-id escalated-id disputed-id; do
  e2e_expect_line "refused $MK_C"
done
e2e_expect_line "accepted control"
fi

# ---------------------------------------------------------------- MK-P3
if mk_run MK-P3; then
_flow_test_begin "factory markers: the canonical line has one space before --> and ids joined with no space (MK-P3)"
mk_world mk-p3-canonical "design-step F-09: the engine posts its own canonical line, one space before -->, ids joined by , with no space; three spaces before --> and spaces after the commas in the worker's line"
mk_py "
c = M.parse_cycle('done <!-- FLOW_RESOLUTION_CYCLE:3 RESOLVED:[F1, F2] ESCALATED:[ F3 ] DISPUTED:[F4 ,F5]   -->', 'resolution')
print('canonical ' + M.cycle_line(c))
c = M.parse_cycle('<!-- FLOW_REVIEW_CYCLE:4 FINDINGS:[F1|P1|sec|a.py:1|open, F2|P3|doc|b.md:2|open]   --> tail', 'review')
print('canonical ' + M.cycle_line(c))
"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "canonical <!-- FLOW_RESOLUTION_CYCLE:3 RESOLVED:[F1,F2] ESCALATED:[F3] DISPUTED:[F4,F5] -->"
e2e_expect_line "canonical <!-- FLOW_REVIEW_CYCLE:4 FINDINGS:[F1|P1|sec|a.py:1|open,F2|P3|doc|b.md:2|open] -->"
fi

# ---------------------------------------------------------------- MK-B1
if mk_run MK-B1; then
_flow_test_begin "factory markers: marker_body breaks the tokens and markers in the worker's text and appends the canonical line (MK-B1)"
mk_world mk-b1-body "design-step F-10: worker text with RESOLVED:[F9] in prose, an <!-- x --> and its own cycle marker -> line 1 the engine marker, the prose holds RESOLVED: [F9], no unbroken <!-- after line 1 but the cycle line's, the canonical cycle line last"
mk_py "
mark = '$MK_MARK_S'
line = '<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[F1] ESCALATED:[] DISPUTED:[] -->'
worker = ('Summary of the rework.' + chr(10) + 'The old note said RESOLVED:[F9] in prose.' + chr(10)
          + 'A comment <!-- x --> here.' + chr(10) + '<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[F1] ESCALATED:[] DISPUTED:[]  -->' + chr(10))
b = M.marker_body(mark, worker, line)
lines = b.split(chr(10))
rest = b.split(chr(10), 1)[1]
print('line 1 is the mark: %s' % (lines[0] == mark))
print('prose holds RESOLVED: [F9]: %s' % ('RESOLVED: [F9]' in rest))
print('unbroken <!-- after line 1: %d' % rest.count('<!--'))
print('last line is the cycle line: %s' % (lines[-1] == line))
print('the worker marker is gone: %s' % (rest.count('FLOW_RESOLUTION_CYCLE') == 1))
"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "line 1 is the mark: True"
e2e_expect_line "prose holds RESOLVED: [F9]: True"
e2e_expect_line "unbroken <!-- after line 1: 1"
e2e_expect_line "last line is the cycle line: True"
e2e_expect_line "the worker marker is gone: True"
fi

# ---------------------------------------------------------------- MK-B2
if mk_run MK-B2; then
_flow_test_begin "factory markers: check_bodies refuses an assembly whose token count is not one (MK-B2)"
mk_world mk-b2-tokens "design-step F-10: each token the kind carries occurs exactly once, in the cycle line, and no other -> a resolution given a review cycle line, and a review cycle line carrying FINDINGS:[ twice, raise StageFails marker_body_invalid; a review and resolution pair with one reply passes (the control)"
mk_py "
rev = '<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[] -->'
res = '<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[] ESCALATED:[] DISPUTED:[] -->'
for label, kw in [('resolution-with-review-line', dict(resolution=('text', rev))),
                  ('review-with-two-tokens', dict(review=('text', '<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[] FINDINGS:[] -->'))),
                  ('control', dict(review=('a review RESOLVED:[F2]', rev), resolution=('a resolution FINDINGS:[F3]', res),
                                   replies=['a reply DISPUTED:[F4]']))]:
    try:
        M.check_bodies(**kw)
        print('passes ' + label)
    except ff.StageFails as e:
        print('%s StageFails %s' % (label, e))
"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "resolution-with-review-line StageFails marker_body_invalid"
e2e_expect_line "review-with-two-tokens StageFails marker_body_invalid"
e2e_expect_line "passes control"
fi

# ---------------------------------------------------------------- MK-B4
if mk_run MK-B4; then
_flow_test_begin "factory markers: reply_body cleans a reply and breaks its tokens (MK-B4)"
mk_world mk-b4-reply "design-step F-10: reply_body on text holding RESOLVED:[F1] and <!-- x --> -> line 1 the mark, the text holds RESOLVED: [F1] and no unbroken <!--; on 70,000 characters -> at most 65,536 characters"
mk_py "
mark = '$MK_MARK_S'
b = M.reply_body(mark, 'Fixed, so RESOLVED:[F1] holds. <!-- x -->')
rest = b.split(chr(10), 1)[1]
print('line 1 is the mark: %s' % (b.split(chr(10))[0] == mark))
print('holds RESOLVED: [F1]: %s' % ('RESOLVED: [F1]' in rest))
print('unbroken <!-- after line 1: %d' % rest.count('<!--'))
b = M.reply_body(mark, 'y' * 70000)
print('long reply at most 65536: %s' % (len(b) <= 65536))
"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "line 1 is the mark: True"
e2e_expect_line "holds RESOLVED: [F1]: True"
e2e_expect_line "unbroken <!-- after line 1: 0"
e2e_expect_line "long reply at most 65536: True"
fi

# ---------------------------------------------------------------- MK-B5
if mk_run MK-B5; then
_flow_test_begin "factory markers: a NUL byte in worker text is refused before any body is built (MK-B5)"
mk_world mk-b5-nul "review finding MK-R2-1 and the lead's rule for it (a NUL must not reach a posted body or a count; merge's bash drops it, so FINDINGS:<NUL>[ becomes a token merge counts): check_bodies given a review, a resolution or a reply whose worker text holds a NUL that splits a token, and marker_body and reply_body on such text -> StageFails marker_body_invalid nul each time; the same texts with the NUL taken out pass (the control)"
mk_py "
rev = '<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[F1|P1|x|y.py:1|open] -->'
res = '<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[F1] ESCALATED:[] DISPUTED:[] -->'
nul = chr(0)
cases = [('review', dict(review=('see FINDINGS:' + nul + '[F2|P1|a|b|open]' + chr(10) + rev, rev))),
         ('resolution', dict(resolution=('note ESCALATED:' + nul + '[F9]' + chr(10) + res, res))),
         ('reply', dict(replies=['Reply DISPUTED:' + nul + '[F3]']))]
for label, kw in cases + [('control-' + l, {k: (v[0].replace(nul, ''), v[1]) if k != 'replies' else [v[0].replace(nul, '')]
                                             for k, v in kw.items()}) for l, kw in cases]:
    try:
        M.check_bodies(**kw)
        print('passes ' + label)
    except ff.StageFails as e:
        print('%s StageFails %s' % (label, e))
for label, call in [('marker_body', lambda: M.marker_body('$MK_MARK_S', 'note ESCALATED:' + nul + '[F9]', res)),
                    ('reply_body', lambda: M.reply_body('$MK_MARK_S', 'Reply DISPUTED:' + nul + '[F3]'))]:
    try:
        call()
        print('%s returned a body' % label)
    except ff.StageFails as e:
        print('%s StageFails %s' % (label, e))
"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "review StageFails marker_body_invalid nul"
e2e_expect_line "resolution StageFails marker_body_invalid nul"
e2e_expect_line "reply StageFails marker_body_invalid nul"
e2e_expect_line "passes control-review"
e2e_expect_line "passes control-resolution"
e2e_expect_line "passes control-reply"
e2e_expect_line "marker_body StageFails marker_body_invalid nul"
e2e_expect_line "reply_body StageFails marker_body_invalid nul"
fi

# ---------------------------------------------------------------- MK-B3
if mk_run MK-B3; then
_flow_test_begin "factory markers: a cycle line that leaves no room is marker_too_large; long worker text is cut (MK-B3)"
mk_world mk-b3-size "design-step F-10: limit 65,536 - 200 - len(cycle line) - 2; a resolution cycle line of 65,400 characters gives a limit of -66 -> StageFails marker_too_large from check_bodies and from marker_body (no body returned); 70,000 characters of worker text with a short cycle line -> a body of at most 65,536 characters ending with the cycle line, no error"
mk_py "
mark = '$MK_MARK_S'
pre, post = '<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[', '] ESCALATED:[] DISPUTED:[] -->'
line = pre + 'F' + 'x' * (65400 - len(pre) - len(post) - 1) + post
print('cycle line length %d' % len(line))
try:
    M.check_bodies(resolution=('prose', line))
    print('check_bodies passes')
except ff.StageFails as e:
    print('check_bodies StageFails %s' % e)
try:
    b = M.marker_body(mark, 'prose', line)
    print('marker_body returned a body of %d characters' % len(b))
except ff.StageFails as e:
    print('marker_body StageFails %s' % e)
short = '<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[F1] ESCALATED:[] DISPUTED:[] -->'
b = M.marker_body(mark, 'z' * 70000, short)
print('long text body at most 65536: %s' % (len(b) <= 65536))
print('long text body ends with the cycle line: %s' % b.endswith(chr(10) + short))
"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "cycle line length 65400"
e2e_expect_line "check_bodies StageFails marker_too_large"
e2e_expect_line "marker_body StageFails marker_too_large"
e2e_expect_line "long text body at most 65536: True"
e2e_expect_line "long text body ends with the cycle line: True"
fi

# The review with F1 and F2 that fixtures (a) and MK-V8 post.
MK_REV_F1F2="$MK_MARK_R
Two findings.
<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[F1|P1|logic|a.py:1|open,F2|P2|style|b.py:2|open] -->"
MK_RES_F1="$MK_MARK_S
<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[F1] ESCALATED:[] DISPUTED:[] -->"
MK_RES_F2='<!-- FLOW_FACTORY job=issue-3-j1 event=issue-3-j1-30-3 -->
<!-- FLOW_RESOLUTION_CYCLE:2 RESOLVED:[F2] ESCALATED:[] DISPUTED:[] -->'

# ---------------------------------------------------------------- MK-C1
if mk_run MK-C1; then
_flow_test_begin "factory markers: fixture (a), resolutions across two comments: merge and merge_count both block on F1 (MK-C1)"
mk_world mk-c1-two-resolutions "spec.md risk row 'how the factory counts the ledger' (a): review FINDINGS F1 and F2, an earlier resolution RESOLVED:[F1], a later one RESOLVED:[F2], all OWNER -> merge's fence prints FINDING_LEDGER_BLOCK: Unresolved findings: F1 (it reads the last trusted resolution, merge.md:372-375), and merge_count on the review and the latest resolution gives unresolved [F1]"
fe_world_review 7 flow-e2e-engine "$MK_REV_F1F2"
fe_world_pr_comment 7 flow-e2e-engine "$MK_RES_F1"
fe_world_pr_comment 7 flow-e2e-engine "$MK_RES_F2"
MK_S2=$FE_WORLD_LAST_ID
mk_fence
e2e_expect_line "LEDGER_GATE_STATE=blocked"
e2e_expect_line "FINDING_LEDGER_BLOCK: Unresolved findings: F1"
mk_fence_read_ok
mk_py "
w = W()
count(w['reviews']['7'][-1]['body'], body($MK_S2))
"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line 'merge_count unresolved=["F1"] escalated=[]'
fi

# ---------------------------------------------------------------- MK-C2
if mk_run MK-C2; then
_flow_test_begin "factory markers: fixture (b), an escalation before a clean review and its empty resolution: both pass (MK-C2)"
mk_world mk-c2-clean-after-escalation "spec.md risk row (b): a resolution with ESCALATED:[F3], then a clean review FINDINGS:[] and its own empty resolution -> merge's fence prints LEDGER_GATE_STATE=ok, and merge_count on the latest pair gives no unresolved id and an empty ESCALATED"
fe_world_pr_comment 7 flow-e2e-engine "$MK_MARK_S
<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[] ESCALATED:[F3] DISPUTED:[] -->"
fe_world_review 7 flow-e2e-engine "$MK_MARK_R
<!-- FLOW_REVIEW_CYCLE:2 FINDINGS:[] -->"
fe_world_pr_comment 7 flow-e2e-engine '<!-- FLOW_FACTORY job=issue-3-j1 event=issue-3-j1-27-4 -->
<!-- FLOW_RESOLUTION_CYCLE:2 RESOLVED:[] ESCALATED:[] DISPUTED:[] -->'
mk_fence
e2e_expect_line "LEDGER_GATE_STATE=ok"
e2e_expect_no_out "FINDING_LEDGER_BLOCK"
mk_py "
w = W()
count(w['reviews']['7'][-1]['body'], w['comments']['7'][-1]['body'])
"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line 'merge_count unresolved=[] escalated=[]'
fi

# ---------------------------------------------------------------- MK-C3
if mk_run MK-C3; then
_flow_test_begin "factory markers: fixture (c), RESOLVED:[F9] in the worker's prose is broken in the posted body: both block on F9 (MK-C3)"
mk_world mk-c3-prose-token "spec.md risk row (c): the review has F9; the resolution body marker_body assembles from worker prose holding RESOLVED:[F9] and a cycle line resolving nothing holds RESOLVED: [F9] in the prose -> merge's fence on the posted body prints FINDING_LEDGER_BLOCK: Unresolved findings: F9, and merge_count on the same bodies gives unresolved [F9]"
fe_world_review 7 flow-e2e-engine "$MK_MARK_R
<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[F9|P2|logic|c.py:9|open] -->"
mk_py "
line = '<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[] ESCALATED:[] DISPUTED:[] -->'
b = M.marker_body('$MK_MARK_S', 'We think RESOLVED:[F9] is right here.' + chr(10) + line, line)
print('posted body holds RESOLVED: [F9]: %s' % ('RESOLVED: [F9]' in b))
with open(os.path.join(os.environ['E2E_DIR'], 'c3-body.md'), 'w', encoding='utf-8') as fh:
    fh.write(b)
"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "posted body holds RESOLVED: [F9]: True"
fe_world_pr_comment 7 flow-e2e-engine "$(cat "$E2E_DIR/c3-body.md" 2>/dev/null)"
mk_fence
e2e_expect_line "LEDGER_GATE_STATE=blocked"
e2e_expect_line "FINDING_LEDGER_BLOCK: Unresolved findings: F9"
mk_fence_read_ok
mk_py "
w = W()
count(w['reviews']['7'][-1]['body'], w['comments']['7'][-1]['body'])
"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line 'merge_count unresolved=["F9"] escalated=[]'
fi

# ---------------------------------------------------------------- MK-C4
if mk_run MK-C4; then
_flow_test_begin "factory markers: fixture (e), RESOLVED:[F1 and ] on two lines resolve nothing: both block on F1 (MK-C4)"
mk_world mk-c4-two-lines "spec.md risk row (e): a resolution whose RESOLVED:[F1, and ] are on two lines (the comma keeps the line break out of the id, so a pattern that crosses the line end would read F1 as resolved) -> merge's grep -o reads line by line and matches nothing, so its fence prints FINDING_LEDGER_BLOCK: Unresolved findings: F1 (merge.md:436-438), and merge_count gives unresolved [F1]"
fe_world_review 7 flow-e2e-engine "$MK_MARK_R
<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[F1|P1|logic|a.py:1|open] -->"
fe_world_pr_comment 7 flow-e2e-engine "$MK_MARK_S
<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[F1,
] ESCALATED:[] DISPUTED:[] -->"
mk_fence
e2e_expect_line "LEDGER_GATE_STATE=blocked"
e2e_expect_line "FINDING_LEDGER_BLOCK: Unresolved findings: F1"
mk_fence_read_ok
mk_py "
w = W()
count(w['reviews']['7'][-1]['body'], w['comments']['7'][-1]['body'])
"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line 'merge_count unresolved=["F1"] escalated=[]'
fi

# ---------------------------------------------------------------- MK-C5
if mk_run MK-C5; then
_flow_test_begin "factory markers: fixture (f), F1 on two rows against one RESOLVED: both block on F1 (MK-C5)"
mk_world mk-c5-repeat "spec.md risk row (f): the review FINDINGS:[F1|P1|a|b.py:1|open,F1|P2|a|b.py:2|open] and the resolution RESOLVED:[F1] ESCALATED:[] DISPUTED:[] -> merge's fence blocks naming F1 (sort without -u and comm -23 leave one F1, merge.md:425, :436), and merge_count gives unresolved [F1]"
fe_world_review 7 flow-e2e-engine "$MK_MARK_R
<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[F1|P1|a|b.py:1|open,F1|P2|a|b.py:2|open] -->"
fe_world_pr_comment 7 flow-e2e-engine "$MK_RES_F1"
mk_fence
e2e_expect_line "LEDGER_GATE_STATE=blocked"
e2e_expect_line "FINDING_LEDGER_BLOCK: Unresolved findings: F1"
mk_fence_read_ok
mk_py "
w = W()
count(w['reviews']['7'][-1]['body'], w['comments']['7'][-1]['body'])
"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line 'merge_count unresolved=["F1"] escalated=[]'
fi

# ---------------------------------------------------------------- MK-C6
if mk_run MK-C6; then
_flow_test_begin "factory markers: fixture (g), an unbroken RESOLVED:[F1] in a body the engine did not assemble: both pass (MK-C6)"
mk_world mk-c6-whole-body "spec.md risk row (g): a review with F1 and a resolution body written here, holding RESOLVED:[F1] in its prose and the cycle line RESOLVED:[] -> merge's fence passes (it reads every RESOLVED:[ of the body), and merge_count gives no unresolved id"
fe_world_review 7 flow-e2e-engine "$MK_MARK_R
<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[F1|P1|logic|a.py:1|open] -->"
fe_world_pr_comment 7 flow-e2e-engine "$MK_MARK_S
A person wrote RESOLVED:[F1] in this comment.
<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[] ESCALATED:[] DISPUTED:[] -->"
mk_fence
e2e_expect_line "LEDGER_GATE_STATE=ok"
e2e_expect_no_out "FINDING_LEDGER_BLOCK"
mk_py "
w = W()
count(w['reviews']['7'][-1]['body'], w['comments']['7'][-1]['body'])
"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line 'merge_count unresolved=[] escalated=[]'
fi

# ---------------------------------------------------------------- MK-A1
if mk_run MK-A1; then
_flow_test_begin "factory markers: the engine's latest review edited on GitHub is disagreement edited (MK-A1)"
mk_world mk-a1-edited "design-step F-16: agreement needs the ledger's latest id and the sha256 of its current body; the engine's review and resolution in the ledger -> agreement; the review body changed with the world's PUT -> disagreement, review edited" job
mk_engine_pair
mk_job_py "
led(0, ent($MK_R), ent($MK_S))
agree()
gh('api', '--method', 'PUT', 'repos/flow-e2e/scratch/pulls/7/reviews/$MK_R', '-f', 'body=' + body($MK_R) + ' edited')
agree()
"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "ledger round-0 valid True"
e2e_expect_line "agree True review=None resolution=None"
e2e_expect_line "gh PUT exit 0"
e2e_expect_line "agree False review=edited resolution=None"
fi

# ---------------------------------------------------------------- MK-A2
if mk_run MK-A2; then
_flow_test_begin "factory markers: an outsider's resolution marker after the engine's changes nothing (MK-A2)"
mk_world mk-a2-outsider "design-step F-16 'Outsiders': a NONE resolution marker posted after the engine's (merge never selects it) -> agreement" job
mk_engine_pair
fe_world_pr_comment 7 outsider "<!-- FLOW_RESOLUTION_CYCLE:2 RESOLVED:[] ESCALATED:[F1] DISPUTED:[] -->"
mk_job_py "
led(0, ent($MK_R), ent($MK_S))
agree()
"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "agree True review=None resolution=None"
fi

# ---------------------------------------------------------------- MK-A3
if mk_run MK-A3; then
_flow_test_begin "factory markers: a MEMBER resolution marker not in the ledger, latest of its kind, is foreign (MK-A3)"
mk_world mk-a3-foreign "design-step F-16: the last trusted resolution marker is not engine-posted -> disagreement, resolution foreign" job
mk_engine_pair
fe_world_assoc carol MEMBER
fe_world_pr_comment 7 carol "<!-- FLOW_RESOLUTION_CYCLE:2 RESOLVED:[] ESCALATED:[] DISPUTED:[] -->"
mk_job_py "
led(0, ent($MK_R), ent($MK_S))
agree()
"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "agree False review=None resolution=foreign"
fi

# ---------------------------------------------------------------- MK-A4
if mk_run MK-A4; then
_flow_test_begin "factory markers: the engine's newest resolution deleted, an older engine one now last, is stale (MK-A4)"
mk_world mk-a4-stale "design-step F-16: the ledger holds review R and resolution S1 in round 0 and rework resolution S2 in round 1 (agreement); S2 deleted on GitHub so S1, an older engine marker, is the last trusted -> disagreement, resolution stale" job
mk_engine_pair
fe_world_pr_comment 7 flow-e2e-engine "$MK_RES_ESCALATED"
MK_S2=$FE_WORLD_LAST_ID
mk_job_py "
led(0, ent($MK_R), ent($MK_S))
led(1, ent($MK_S2, stage='rework', rnd=1, escalated=['F1']))
agree()
"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "agree True review=None resolution=None"
fe_world_delete comment "$MK_S2"
mk_job_py "agree()"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "agree False review=None resolution=stale"
fi

# ---------------------------------------------------------------- MK-A5
if mk_run MK-A5; then
_flow_test_begin "factory markers: a MEMBER resolution marker before a newer engine one is not counted (MK-A5)"
mk_world mk-a5-older-foreign "design-step F-16: a trusted foreign marker posted before the engine's latest of its kind is never read by merge -> agreement" job
fe_world_review 7 flow-e2e-engine "$MK_REV_CLEAN"
MK_R=$FE_WORLD_LAST_ID
fe_world_assoc carol MEMBER
fe_world_pr_comment 7 carol "<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[] ESCALATED:[F1] DISPUTED:[] -->"
fe_world_pr_comment 7 flow-e2e-engine "$MK_RES_CLEAN"
MK_S=$FE_WORLD_LAST_ID
mk_job_py "
led(0, ent($MK_R), ent($MK_S))
agree()
"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "agree True review=None resolution=None"
fi

# ---------------------------------------------------------------- MK-A6
if mk_run MK-A6; then
_flow_test_begin "factory markers: a null body, or a list item that is not an object, is unparseable (MK-A6)"
mk_world mk-a6-unparseable "design-step F-16: merge's jq aborts on a body that is not a string or an item that is not an object (merge.md:395-403) -> a comment whose body the world answers as null gives resolution unparseable; a direct call whose comments list holds null and whose reviews list holds \"x\" beside the engine's markers gives unparseable on both kinds and raises nothing" job
mk_engine_pair
fe_world_pr_comment 7 outsider "a note"
fe_world_knob null-body "$FE_WORLD_LAST_ID"
mk_job_py "
led(0, ent($MK_R), ent($MK_S))
agree()
"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "agree False review=None resolution=unparseable"
fe_world_knob null-body null
mk_job_py "
c, r = read()
agree(c + [None], r + ['x'])
"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "agree False review=unparseable resolution=unparseable"
fi

# ---------------------------------------------------------------- MK-A7
if mk_run MK-A7; then
_flow_test_begin "factory markers: the engine login off the trust list leaves both ledger markers missing (MK-A7)"
mk_world mk-a7-missing "design-step F-16: the ledger holds markers that are not trusted markers on GitHub (the engine login's association CONTRIBUTOR, the trust list merge's default) -> disagreement, review missing and resolution missing" job
mk_engine_pair
fe_world_assoc flow-e2e-engine CONTRIBUTOR
mk_job_py "
led(0, ent($MK_R), ent($MK_S))
agree()
"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "agree False review=missing resolution=missing"
fi

# ---------------------------------------------------------------- MK-A8
if mk_run MK-A8; then
_flow_test_begin "factory markers: a marker with no author_association is untrusted (MK-A8)"
mk_world mk-a8-no-association "design-step F-16 (map-merge 1c): an absent author_association is untrusted -> an item with none, holding a resolution marker after the engine's, gives agreement" job
mk_engine_pair
mk_job_py "
led(0, ent($MK_R), ent($MK_S))
c, r = read()
agree(c + [{'id': 999, 'user': {'login': 'zed'}, 'body': '<!-- FLOW_RESOLUTION_CYCLE:2 RESOLVED:[] ESCALATED:[F1] DISPUTED:[] -->'}], r)
"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "agree True review=None resolution=None"
fi

# ---------------------------------------------------------------- MK-A9
if mk_run MK-A9; then
_flow_test_begin "factory markers: a trusted body merge selects but the grammar refuses is foreign; a non-ASCII digit is no marker (MK-A9)"
mk_world mk-a9-merge-selects "design-step F-16: is_marker is merge's own pattern (merge.md:373, :385); a MEMBER comment <!-- FLOW_RESOLUTION_CYCLE:9 ESCALATED:[F1] (no RESOLVED, no -->) after the engine's clean resolution -> merge's fence prints FINDING_LEDGER_BLOCK: ESCALATED array is non-empty: [F1] (merge.md:378, :430-432), and agreement gives resolution foreign; the same comment with the Arabic-Indic digit (U+0669) instead of 9 is not a marker for merge's ASCII [0-9] -> merge's fence passes and agreement holds" job
mk_engine_pair
fe_world_assoc carol MEMBER
fe_world_pr_comment 7 carol "<!-- FLOW_RESOLUTION_CYCLE:9 ESCALATED:[F1]"
MK_C=$FE_WORLD_LAST_ID
mk_fence
e2e_expect_line "LEDGER_GATE_STATE=blocked"
e2e_expect_line "FINDING_LEDGER_BLOCK: ESCALATED array is non-empty: [F1]"
mk_fence_read_ok
mk_job_py "
led(0, ent($MK_R), ent($MK_S))
agree()
"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "agree False review=None resolution=foreign"
fe_world_delete comment "$MK_C"
fe_world_pr_comment 7 carol "<!-- FLOW_RESOLUTION_CYCLE:٩ ESCALATED:[F1]"
mk_fence
e2e_expect_line "LEDGER_GATE_STATE=ok"
e2e_expect_no_out "FINDING_LEDGER_BLOCK"
mk_job_py "agree()"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "agree True review=None resolution=None"
fi

# ---------------------------------------------------------------- MK-A10
if mk_run MK-A10; then
_flow_test_begin "factory markers: an outsider's review marker after the engine's changes nothing (MK-A10)"
mk_world mk-a10-outsider-review "design-step F-16, the outsider rule on the reviews list (merge filters it in its own jq pass, merge.md:384-387): a NONE review marker posted after the engine's review -> agreement" job
mk_engine_pair
fe_world_review 7 outsider "<!-- FLOW_REVIEW_CYCLE:2 FINDINGS:[F7|P1|logic|a.py:1|open] -->"
mk_job_py "
led(0, ent($MK_R), ent($MK_S))
agree()
"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "agree True review=None resolution=None"
fi

# ---------------------------------------------------------------- MK-A11
if mk_run MK-A11; then
_flow_test_begin "factory markers: a MEMBER review marker not in the ledger, latest of its kind, is foreign on the review side (MK-A11)"
mk_world mk-a11-foreign-review "design-step F-16, the trust filter on the reviews list: a MEMBER review marker after the engine's review -> disagreement, review foreign" job
mk_engine_pair
fe_world_assoc carol MEMBER
fe_world_review 7 carol "<!-- FLOW_REVIEW_CYCLE:2 FINDINGS:[] -->"
mk_job_py "
led(0, ent($MK_R), ent($MK_S))
agree()
"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "agree False review=foreign resolution=None"
fi

# ---------------------------------------------------------------- MK-A12
if mk_run MK-A12; then
_flow_test_begin "factory markers: the engine's resolution edited to escalate is edited on the resolution side, as merge blocks (MK-A12)"
mk_world mk-a12-edited-resolution "design-step F-16, the hash check on the comments list: the engine's resolution comment changed with the world's PATCH from ESCALATED:[] to ESCALATED:[F1] -> merge's fence prints FINDING_LEDGER_BLOCK: ESCALATED array is non-empty: [F1] (merge.md:430-432), and agreement gives resolution edited" job
mk_engine_pair
mk_job_py "
led(0, ent($MK_R), ent($MK_S))
agree()
"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "agree True review=None resolution=None"
printf '%s' "$MK_RES_ESCALATED" > "$E2E_DIR/escalated.md"
_e2e_exec gh api --method PATCH "repos/flow-e2e/scratch/issues/comments/$MK_S" -F "body=@$E2E_DIR/escalated.md"
e2e_expect_equal 0 "$E2E_RC" "the PATCH's exit status ($E2E_ERR)"
mk_fence
e2e_expect_line "LEDGER_GATE_STATE=blocked"
e2e_expect_line "FINDING_LEDGER_BLOCK: ESCALATED array is non-empty: [F1]"
mk_fence_read_ok
mk_job_py "agree()"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "agree False review=None resolution=edited"
fi

# ---------------------------------------------------------------- MK-R1
if mk_run MK-R1; then
_flow_test_begin "factory markers: read_markers reads every page, fails on a failed or misshapen answer, and keeps to its deadline (MK-R1)"
mk_world mk-r1-read "design-step F-16: every page (--paginate --slurp, per_page=100): 101 reviews -> all 101, r1 first and r101 last; the reviews-list failure knob -> MarkerReadFailed; an answer that is a JSON object -> MarkerReadFailed; the reviews call hanging 30 s with the deadline 6 s after the call -> MarkerReadFailed in under 10 s (each call's limit min(GH_TIMEOUT, deadline - now - 2)); the deadline 2.5 s after the call -> MarkerReadSkipped and no list call in the stand-in's log"
_fe_world "101 engine reviews on PR 7" '.reviews["7"] = [range(1; 102) | {id: ., author: {login: "flow-e2e-engine", type: "User"},
  body: ("r" + tostring), state: "COMMENTED", submitted_at: "2026-11-16T00:00:00Z"}] | .next_id = 200'
mk_py "
c, r = read()
print('pages read: comments %d reviews %d first %s last %s' % (len(c), len(r), r[0]['body'], r[-1]['body']))
"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "pages read: comments 0 reviews 101 first r1 last r101"
fe_world_knob reviews_list_fails '[7]'
mk_py "
try:
    read()
    print('read answered')
except M.MarkerReadFailed:
    print('list failure: MarkerReadFailed')
"
e2e_expect_line "list failure: MarkerReadFailed"
fe_world_knob reviews_list_fails '[]'
MK_KEY='api_--paginate_--slurp_repos_flow-e2e_scratch_pulls_7_reviews?per_page=100'
fe_gh "$MK_KEY" '{"message": "an object, not a list of pages"}'
mk_py "
try:
    read()
    print('read answered')
except M.MarkerReadFailed:
    print('object answer: MarkerReadFailed')
"
e2e_expect_line "object answer: MarkerReadFailed"
fe_gh "$MK_KEY" 'hang 30'
mk_py "
t0 = time.time()
try:
    read(time.time() + 6)
    print('read answered')
except M.MarkerReadFailed:
    print('hang: MarkerReadFailed')
print('under 10 s: %s' % (time.time() - t0 < 10))
"
e2e_expect_line "hang: MarkerReadFailed"
e2e_expect_line "under 10 s: True"
mk_py "
log = os.path.join(os.path.dirname(GH), 'fe-gh-calls.log')
open(log, 'w').close()
try:
    read(time.time() + 2.5)
    print('read answered')
except M.MarkerReadSkipped:
    print('budget: MarkerReadSkipped')
with open(log, encoding='utf-8') as fh:
    print('list calls after the skip: %d' % sum(1 for ln in fh if '/comments' in ln or '/reviews' in ln))
"
e2e_expect_line "budget: MarkerReadSkipped"
e2e_expect_line "list calls after the skip: 0"
fi

# ---------------------------------------------------------------- MK-D1
if mk_run MK-D1; then
_flow_test_begin "factory markers: the digest changes with every marker merge could read, its association, and unreadable items (MK-D1)"
mk_world mk-d1-digest "design-step F-24: markers_digest covers every item is_marker selects, from any author, with its association and body hash, and every item whose body is not a string or that is not an object -> it changes when the engine's review is edited (PUT), when the engine's resolution is edited (PATCH), when a NONE review marker and a NONE comment marker are added, when that author's association becomes COLLABORATOR, and when the body <!-- FLOW_RESOLUTION_CYCLE:9 ESCALATED:[F1] is added; it does not change for a comment with no cycle marker; it is unreadable when a list fails; a null body and a null item each change it and raise nothing"
mk_engine_pair
mk_py "
def dig(c=None, r=None):
    if c is None:
        try:
            c, r = read()
        except M.MarkerReadFailed:
            return M.markers_digest(None, None)
    return M.markers_digest(c, r)
def step(label, before, same=False):
    after = dig()
    print('%s changes the digest: %s' % (label, after != before))
    return after
d = dig()
gh('api', '--method', 'PUT', 'repos/flow-e2e/scratch/pulls/7/reviews/$MK_R', '-f', 'body=' + body($MK_R) + ' edited')
d = step('review edit', d)
gh('api', '--method', 'PATCH', 'repos/flow-e2e/scratch/issues/comments/$MK_S', '-f', 'body=' + body($MK_S) + ' edited')
d = step('resolution edit', d)
wadd('reviews', 'outsider', '<!-- FLOW_REVIEW_CYCLE:2 FINDINGS:[] -->')
d = step('NONE review marker', d)
wadd('comments', 'outsider', '<!-- FLOW_RESOLUTION_CYCLE:2 RESOLVED:[] ESCALATED:[] DISPUTED:[] -->')
d = step('NONE comment marker', d)
w = W(); w.setdefault('associations', {})['outsider'] = 'COLLABORATOR'; wsave(w)
d = step('association COLLABORATOR', d)
wadd('comments', 'carol', '<!-- FLOW_RESOLUTION_CYCLE:9 ESCALATED:[F1]')
d = step('merge-only marker body', d)
wadd('comments', 'carol', 'a plain comment')
d = step('comment with no cycle marker', d)
w = W(); w['knobs']['pr_comments_list_fails'] = [7]; wsave(w)
print('failed list digest: %s' % dig())
w = W(); w['knobs']['pr_comments_list_fails'] = []; wsave(w)
print('digest back after the failure: %s' % (dig() == d))
n = wadd('comments', 'outsider', 'body to be nulled')
w = W(); w['knobs']['null-body'] = n; wsave(w)
d2 = step('null body', d)
c, r = read()
print('null item changes the digest: %s' % (M.markers_digest(c + [None], r) != M.markers_digest(c, r)))
"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
for MK_L in "review edit" "resolution edit" "NONE review marker" "NONE comment marker" "association COLLABORATOR" \
    "merge-only marker body" "null body"; do
  e2e_expect_line "$MK_L changes the digest: True"
done
e2e_expect_line "comment with no cycle marker changes the digest: False"
e2e_expect_line "failed list digest: unreadable"
e2e_expect_line "digest back after the failure: True"
e2e_expect_line "null item changes the digest: True"
fi

# ---------------------------------------------------------------- MK-L1
if mk_run MK-L1; then
_flow_test_begin "factory markers: the ledger's writer, its canonical text and its reader (MK-L1)"
mk_world mk-l1-ledger "design-step F-13 and plan W2-2: ledger_append of a review and a resolution entry in round 0 and a review entry in round 1 -> J/round-0/ledger.json holds the two in order, J/round-1/ledger.json the one, each file's bytes the canonical form (json.dumps with sort_keys and indent 2, then LF; round 1's file compared with the text written out here), and ledger_entries returns the three in order; a review entry with route null is refused and the file is unchanged; a ledger file that does not parse, or does not validate, makes ledger_entries raise" job
mk_job_py "
def e(kind, i, rnd, stage='review'):
    return {'kind': kind, 'stage': stage, 'round': rnd, 'directive': 'issue-3-j1-%s-%d' % (stage, rnd + 1),
            'intent': 'issue-3-j1-27-%d' % i, 'id': i, 'head_end': 'b' * 40, 'sha256': 'c' * 64, 'cycle': rnd + 1,
            'findings': ['F1', 'F1'] if kind == 'review' else [], 'resolved': ['F1'] if kind == 'resolution' else [],
            'escalated': [], 'disputed': [], 'route': dict(ROUTE) if kind == 'review' else None}
a, b, c = e('review', 11, 0), e('resolution', 12, 0), e('review', 13, 1)
M.ledger_append(P, JOB, 0, a)
M.ledger_append(P, JOB, 0, b)
M.ledger_append(P, JOB, 1, c)
def raw(k):
    with open(os.path.join(JD, 'round-%d' % k, 'ledger.json'), encoding='utf-8') as fh:
        return fh.read()
print('round-0 is ledger_text of [a, b]: %s' % (raw(0) == M.ledger_text([a, b])))
print('round-1 is ledger_text of [c]: %s' % (raw(1) == M.ledger_text([c])))
want = '''[
  {
    \"cycle\": 2,
    \"directive\": \"issue-3-j1-review-2\",
    \"disputed\": [],
    \"escalated\": [],
    \"findings\": [
      \"F1\",
      \"F1\"
    ],
    \"head_end\": \"%s\",
    \"id\": 13,
    \"intent\": \"issue-3-j1-27-13\",
    \"kind\": \"review\",
    \"resolved\": [],
    \"round\": 1,
    \"route\": {
      \"basis\": \"gate_record\",
      \"critic\": false,
      \"head\": \"%s\",
      \"integration\": false,
      \"risk\": \"low\",
      \"security_runs\": 1
    },
    \"sha256\": \"%s\",
    \"stage\": \"review\"
  }
]
''' % ('b' * 40, 'a' * 40, 'c' * 64)
print('round-1 is the hand-written text: %s' % (raw(1) == want))
print('entries ' + ' '.join(str(x['id']) for x in M.ledger_entries(P, JOB)))
before = raw(0)
bad = e('review', 14, 0)
bad['route'] = None
try:
    M.ledger_append(P, JOB, 0, bad)
    print('route null appended')
except ff.Refused:
    print('route null refused')
print('round-0 unchanged: %s' % (raw(0) == before))
os.makedirs(os.path.join(JD, 'round-2'))
with open(os.path.join(JD, 'round-2', 'ledger.json'), 'w', encoding='utf-8') as fh:
    fh.write('[{')
try:
    M.ledger_entries(P, JOB)
    print('unparsed file read')
except M.LedgerUnreadable:
    print('unparsed file: LedgerUnreadable')
with open(os.path.join(JD, 'round-2', 'ledger.json'), 'w', encoding='utf-8') as fh:
    fh.write('[{\"kind\": \"review\"}]')
try:
    M.ledger_entries(P, JOB)
    print('invalid file read')
except M.LedgerUnreadable:
    print('invalid file: LedgerUnreadable')
"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "round-0 is ledger_text of [a, b]: True"
e2e_expect_line "round-1 is ledger_text of [c]: True"
e2e_expect_line "round-1 is the hand-written text: True"
e2e_expect_line "entries 11 12 13"
e2e_expect_line "route null refused"
e2e_expect_line "round-0 unchanged: True"
e2e_expect_line "unparsed file: LedgerUnreadable"
e2e_expect_line "invalid file: LedgerUnreadable"
fi

# ---------------------------------------------------------------- MK-V8
if mk_run MK-V8; then
_flow_test_begin "factory markers: latest_pair takes the last review and the last resolution, as merge reads them (MK-V8)"
mk_world mk-v8-latest-pair "spec.md risk row 'how the factory counts the ledger' fixture (a) as a schema-valid ledger in round 0: review R with F1 and F2, an earlier resolution S1 RESOLVED:[F1], a later S2 RESOLVED:[F2], posted in that order with association OWNER -> latest_pair returns (R, S2) with S2's resolved [F2], merge_count on that pair gives unresolved [F1], and merge's fence prints FINDING_LEDGER_BLOCK: Unresolved findings: F1 (design-step F-14: no union of resolutions)" job
fe_world_review 7 flow-e2e-engine "$MK_REV_F1F2"
MK_R=$FE_WORLD_LAST_ID
fe_world_pr_comment 7 flow-e2e-engine "$MK_RES_F1"
MK_S=$FE_WORLD_LAST_ID
fe_world_pr_comment 7 flow-e2e-engine "$MK_RES_F2"
MK_S2=$FE_WORLD_LAST_ID
mk_fence
e2e_expect_line "LEDGER_GATE_STATE=blocked"
e2e_expect_line "FINDING_LEDGER_BLOCK: Unresolved findings: F1"
mk_fence_read_ok
mk_job_py "
led(0, ent($MK_R, findings=['F1', 'F2']), ent($MK_S, resolved=['F1']), ent($MK_S2, stage='rework', resolved=['F2']))
r, s = M.latest_pair(M.ledger_entries(P, JOB))
print('pair is R and S2: %s' % (r['id'] == $MK_R and s['id'] == $MK_S2))
print('chosen resolution resolved=%s' % json.dumps(s['resolved']))
count(body(r['id']), body(s['id']))
"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "ledger round-0 valid True"
e2e_expect_line "pair is R and S2: True"
e2e_expect_line 'chosen resolution resolved=["F2"]'
e2e_expect_line 'merge_count unresolved=["F1"] escalated=[]'
fi

# ------------------------------------------------- the trust list (W3-2)
# The MK-T fixtures (plan W3-2, spec.md risk row "where the trust list
# comes from", design-step F-15): merge's whole Finding-Ledger fence runs in
# the main checkout against a world whose only review marker is by an
# outsider (association NONE), so merge prints the list it resolved in its
# untrusted-only line (merge.md:417-422), and trust_list's list and
# warnings are compared with that line and with merge's stderr lines.
MK_OUTSIDER_REVIEW='<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[] -->'

# mk_trust_world <scenario> <description> — a scratch repository and a world
# for flow-e2e/scratch holding PR 7 by the engine login, whose one review is
# the outsider's review marker.
mk_trust_world() {
  fe_new "$1"
  e2e_describe "$2"
  e2e_repo main
  fe_world_new flow-e2e-engine flow-e2e/scratch
  fe_world_pull 7 feature/issue-3-x-2 flow-e2e-engine write "Closes #3"
  fe_world_review 7 outsider "$MK_OUTSIDER_REVIEW"
}

# mk_untrusted <list> — merge's untrusted-only line for the outsider's
# review marker, naming the list merge resolved (merge.md:417-422).
mk_untrusted() {
  e2e_expect_line "FINDING_LEDGER_BLOCK: 1 FLOW_REVIEW_CYCLE marker(s) found but none from trusted authors ($1)"
}

# mk_fence_warn [NAME=value ...] — mk_fence, then merge's source warnings
# (its stderr lines that start WARN: or LEDGER_WARN:) kept in
# $E2E_DIR/merge-warn.txt for the trust_list call that follows.
mk_fence_warn() {
  mk_fence "$@"
  mk_fence_read_ok
  printf '%s\n' "$E2E_ERR" | /usr/bin/grep -E '^(WARN|LEDGER_WARN): ' > "$E2E_DIR/merge-warn.txt" || true
}

# mk_settings <file under the scratch repository> <json list> — a settings
# file whose merge.markerTrust.allowedAssociations is the list.
mk_settings() {
  mkdir -p "$(dirname -- "$E2E_REPO/$1")"
  printf '{"merge":{"markerTrust":{"allowedAssociations":%s}}}\n' "$2" > "$E2E_REPO/$1"
  printf 'settings: %s holds %s\n' "$1" "$2" | _e2e_art
}

# mk_in_repo_plugin — the plugin under test copied inside the scratch
# repository (plugins/flow) and made the active plugin, so CLAUDE_PLUGIN_ROOT
# and ff.PLUGIN_ROOT name a flow install inside the repository, which merge's
# lookup skips (merge.md:294).
mk_in_repo_plugin() {
  e2e_copy_plugin "$E2E_PLUGIN_DIR" "$E2E_REPO/plugins/flow" \
    || { _e2e_result fail "copy the plugin inside the scratch repository"; return 1; }
  E2E_ACTIVE_PLUGIN="$E2E_REPO/plugins/flow"
  printf 'plugin for this scenario: a copy inside the scratch repository (plugins/flow)\n' | _e2e_art
}

# mk_plugin_block_line <line> — this scenario's plugin a copy whose merge.md
# trust block starts with <line> (after # MARKERTRUST_GATE_BEGIN).
mk_plugin_block_line() {
  local text
  text=$(awk -v l="$1" '{ print } $0 == "# MARKERTRUST_GATE_BEGIN" { print l }' "$E2E_PLUGIN_DIR/commands/merge.md")
  e2e_plugin_copy commands/merge.md "$text"
}

# The Python every trust scenario adds after MK_PRE: TP() the Paths of the
# scratch repository as the main checkout; tl() calls trust_list and prints
# its answer with the install and repository folders named by tokens, and
# whether its warnings equal merge's (merge-warn.txt).
read -r -d '' MK_TR <<'PY' || true
import _flow_factory_jobs as jobs
SCN = os.environ['E2E_DIR']
def TP(main=None):
    m = main or os.getcwd()
    return jobs.Paths(m, os.path.join(m, '.flow', 'factory'), ff.PLUGIN_ROOT)
def show(p):
    if p is None:
        return 'None'
    for root, token in ((ff.PLUGIN_ROOT, '<install>'), (os.getcwd(), '<repo>'), (SCN, '<scenario>')):
        for r in sorted({os.path.realpath(root), root}, key=len, reverse=True):
            p = p.replace(r, token)
    return p
def tl(paths=None, deadline=None, merge=True):
    try:
        a = M.trust_list(paths or TP(), deadline)
    except M.TrustUnavailable as e:
        print('trust_list TrustUnavailable %s' % show(str(e)))
        return None
    except M.TrustSkipped:
        print('trust_list TrustSkipped')
        return None
    print('trust_list list %s' % ','.join(a['list']))
    print('trust_list source %s install %s user_settings %s' % (show(a['source']), show(a['install']), show(a['user_settings'])))
    for w in a['warnings']:
        print('trust_list warn %s' % show(w))
    if merge:
        with open(os.path.join(SCN, 'merge-warn.txt'), encoding='utf-8') as fh:
            mw = [x for x in fh.read().split(chr(10)) if x]
        print('warnings equal merge %s' % (a['warnings'] == mw))
    return a
def dead(pid):
    # Whether the process is gone: polled for up to a second, so a process
    # killed with its group has time to be reaped by init.
    for _ in range(20):
        try:
            os.kill(pid, 0)
        except ProcessLookupError:
            return True
        time.sleep(0.05)
    return False
PY
mk_tr_py() { fe_py "$MK_PRE
$MK_TR
$1"; }

MK_DEFAULT='OWNER,MEMBER,COLLABORATOR'

# ---------------------------------------------------------------- MK-T1
if mk_run MK-T1; then
_flow_test_begin "factory markers: trust_list skips a local file that does not parse and takes the project file, as merge does (MK-T1)"
mk_trust_world mk-t1-local-unparsed "plan W3-2 MK-T1: .claude/settings.flow.local.json that does not parse and a project file listing [CONTRIBUTOR] -> merge's untrusted-only line names CONTRIBUTOR and merge prints WARN: failed to parse .claude/settings.flow.local.json (jq exit=...) (merge.md:312-317); trust_list gives the list CONTRIBUTOR, source the project file, and the same warning lines"
mkdir -p "$E2E_REPO/.claude"
printf '%s\n' '{not json' > "$E2E_REPO/.claude/settings.flow.local.json"
mk_settings .claude/settings.flow.json '["CONTRIBUTOR"]'
mk_fence_warn
mk_untrusted CONTRIBUTOR
e2e_expect_err "WARN: failed to parse .claude/settings.flow.local.json (jq exit="
mk_tr_py "tl()"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "trust_list list CONTRIBUTOR"
e2e_expect_line "trust_list source .claude/settings.flow.json install <install> user_settings None"
e2e_expect_out "trust_list warn WARN: failed to parse .claude/settings.flow.local.json (jq exit="
e2e_expect_line "warnings equal merge True"
fi

# ---------------------------------------------------------------- MK-T2
if mk_run MK-T2; then
_flow_test_begin "factory markers: trust_list falls through a local [] to the plugin default, as merge does (MK-T2)"
mk_trust_world mk-t2-local-empty "plan W3-2 MK-T2: a local file whose list is [] and no other repository or user file -> merge names OWNER,MEMBER,COLLABORATOR (the plugin's settings.json) and prints LEDGER_WARN: invalid markerTrust configuration in .claude/settings.flow.local.json (merge.md:342); trust_list gives the same list, source the plugin's settings.json, and the same warning lines"
mk_settings .claude/settings.flow.local.json '[]'
mk_fence_warn
mk_untrusted "$MK_DEFAULT"
e2e_expect_err "LEDGER_WARN: invalid markerTrust configuration in .claude/settings.flow.local.json"
mk_tr_py "tl()"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "trust_list list $MK_DEFAULT"
e2e_expect_line "trust_list source <install>/settings.json install <install> user_settings None"
e2e_expect_out "trust_list warn LEDGER_WARN: invalid markerTrust configuration in .claude/settings.flow.local.json"
e2e_expect_line "warnings equal merge True"
fi

# ---------------------------------------------------------------- MK-T3
if mk_run MK-T3; then
_flow_test_begin "factory markers: trust_list reads the user file under the engine's HOME, as merge does (MK-T3)"
mk_trust_world mk-t3-user-file "plan W3-2 MK-T3: only the user file (\$HOME/.claude/settings.flow.json) lists [MEMBER] -> merge names MEMBER; trust_list gives MEMBER with the user file as its source and user_settings (merge.md:302, the user tier named by cascade-resolve.sh --user-settings-path)"
e2e_user_settings '{"merge":{"markerTrust":{"allowedAssociations":["MEMBER"]}}}'
mk_fence_warn
mk_untrusted MEMBER
mk_tr_py "tl()"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "trust_list list MEMBER"
e2e_expect_line "trust_list source <scenario>/home/.claude/settings.flow.json install <install> user_settings <scenario>/home/.claude/settings.flow.json"
e2e_expect_line "warnings equal merge True"
fi

# ---------------------------------------------------------------- MK-T3b
if mk_run MK-T3b; then
_flow_test_begin "factory markers: trust_list reads the user file FLOW_USER_SETTINGS names outside HOME, as merge does (MK-T3b)"
mk_trust_world mk-t3b-flow-user-settings "plan W3-2 MK-T3b: FLOW_USER_SETTINGS names a file outside HOME listing [MEMBER], and HOME's own user file lists [COLLABORATOR] -> merge (run with the same FLOW_USER_SETTINGS) names MEMBER; trust_list, with FLOW_USER_SETTINGS in the engine's environment, gives MEMBER with that file as its source"
e2e_user_settings '{"merge":{"markerTrust":{"allowedAssociations":["COLLABORATOR"]}}}'
mkdir -p "$E2E_DIR/elsewhere"
printf '%s\n' '{"merge":{"markerTrust":{"allowedAssociations":["MEMBER"]}}}' > "$E2E_DIR/elsewhere/user.json"
mk_fence_warn FLOW_USER_SETTINGS="$E2E_DIR/elsewhere/user.json"
mk_untrusted MEMBER
mk_tr_py "os.environ['FLOW_USER_SETTINGS'] = os.path.join(SCN, 'elsewhere', 'user.json')
tl()"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "trust_list list MEMBER"
e2e_expect_line "trust_list source <scenario>/elsewhere/user.json install <install> user_settings <scenario>/elsewhere/user.json"
e2e_expect_line "warnings equal merge True"
fi

# ---------------------------------------------------------------- MK-T4
if mk_run MK-T4; then
_flow_test_begin "factory markers: with no flow install outside the repository trust_list reads the two repository files only, as merge does (MK-T4)"
mk_trust_world mk-t4-no-install "plan W3-2 MK-T4: CLAUDE_PLUGIN_ROOT a plugin copy inside the repository and no cache install under the scratch HOME, a project file listing [CONTRIBUTOR] and a user file listing [MEMBER] -> merge names CONTRIBUTOR and prints LEDGER_WARN: no flow install outside this repository (merge.md:298); trust_list gives CONTRIBUTOR, install None and user_settings None, with the same warning lines"
mk_in_repo_plugin
mk_settings .claude/settings.flow.json '["CONTRIBUTOR"]'
e2e_user_settings '{"merge":{"markerTrust":{"allowedAssociations":["MEMBER"]}}}'
mk_fence_warn
mk_untrusted CONTRIBUTOR
e2e_expect_err "LEDGER_WARN: no flow install outside this repository"
mk_tr_py "tl()"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "trust_list list CONTRIBUTOR"
e2e_expect_line "trust_list source .claude/settings.flow.json install None user_settings None"
e2e_expect_out "trust_list warn LEDGER_WARN: no flow install outside this repository"
e2e_expect_line "warnings equal merge True"
fi

# ---------------------------------------------------------------- MK-T4b
if mk_run MK-T4b; then
_flow_test_begin "factory markers: trust_list finds a cache install through CLAUDE_CONFIG_DIR, as merge does (MK-T4b)"
mk_trust_world mk-t4b-cache-install "plan W3-2 MK-T4b: CLAUDE_PLUGIN_ROOT a plugin copy inside the repository, and a cache install under a scratch CLAUDE_CONFIG_DIR (plugins/cache/synapti-marketplace/flow/9.9.9) whose settings.json lists [MEMBER], no user file -> merge (run with that CLAUDE_CONFIG_DIR) names MEMBER (merge.md:294 finds the cache install only through CLAUDE_CONFIG_DIR); trust_list, with CLAUDE_CONFIG_DIR in the engine's environment, gives MEMBER from the cache install's settings.json"
mk_in_repo_plugin
MK_CCD="$E2E_DIR/ccd"
MK_CACHE="$MK_CCD/plugins/cache/synapti-marketplace/flow/9.9.9"
mkdir -p "$(dirname -- "$MK_CACHE")"
e2e_copy_plugin "$E2E_PLUGIN_DIR" "$MK_CACHE" || _e2e_result fail "copy the plugin into the scratch cache"
jq '.merge.markerTrust.allowedAssociations = ["MEMBER"]' "$MK_CACHE/settings.json" > "$MK_CACHE/settings.json.t" \
  && mv "$MK_CACHE/settings.json.t" "$MK_CACHE/settings.json"
printf 'cache install: <scenario>/ccd/plugins/cache/synapti-marketplace/flow/9.9.9, its settings.json listing [MEMBER]\n' | _e2e_art
mk_fence_warn CLAUDE_CONFIG_DIR="$MK_CCD"
mk_untrusted MEMBER
mk_tr_py "os.environ['CLAUDE_CONFIG_DIR'] = os.path.join(SCN, 'ccd')
tl()"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "trust_list list MEMBER"
e2e_expect_line "trust_list source <scenario>/ccd/plugins/cache/synapti-marketplace/flow/9.9.9/settings.json install <scenario>/ccd/plugins/cache/synapti-marketplace/flow/9.9.9 user_settings None"
e2e_expect_line "warnings equal merge True"
fi

# ---------------------------------------------------------------- MK-T4c
if mk_run MK-T4c; then
_flow_test_begin "factory markers: merge's built-in default is an answer, not a failure (MK-T4c)"
mk_trust_world mk-t4c-default "plan W3-2 MK-T4c: no flow install outside the repository (a plugin copy inside it, no cache install) and no valid repository file, once with neither file and once with both holding [] -> merge names OWNER,MEMBER,COLLABORATOR (merge.md:283) with LEDGER_WARN: no flow install outside this repository, and the second time the two invalid markerTrust lines too; trust_list gives the same list with source None and install None and no error"
mk_in_repo_plugin
mk_fence_warn
mk_untrusted "$MK_DEFAULT"
e2e_expect_err "LEDGER_WARN: no flow install outside this repository"
mk_tr_py "tl()"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "trust_list list $MK_DEFAULT"
e2e_expect_line "trust_list source None install None user_settings None"
e2e_expect_out "trust_list warn LEDGER_WARN: no flow install outside this repository"
e2e_expect_line "warnings equal merge True"
mk_settings .claude/settings.flow.local.json '[]'
mk_settings .claude/settings.flow.json '[]'
mk_fence_warn
mk_untrusted "$MK_DEFAULT"
e2e_expect_err "LEDGER_WARN: invalid markerTrust configuration in .claude/settings.flow.local.json"
e2e_expect_err "LEDGER_WARN: invalid markerTrust configuration in .claude/settings.flow.json"
mk_tr_py "tl()"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "trust_list list $MK_DEFAULT"
e2e_expect_line "trust_list source None install None user_settings None"
e2e_expect_out "trust_list warn LEDGER_WARN: invalid markerTrust configuration in .claude/settings.flow.local.json"
e2e_expect_out "trust_list warn LEDGER_WARN: invalid markerTrust configuration in .claude/settings.flow.json"
e2e_expect_line "warnings equal merge True"
fi

# ---------------------------------------------------------------- MK-T5
if mk_run MK-T5; then
_flow_test_begin "factory markers: trust_list never reads the job clone (MK-T5)"
mk_trust_world mk-t5-job-clone "plan W3-2 MK-T5: the job clone's .claude/settings.flow.local.json lists [NONE], and trust_list is called from inside the clone with the scratch repository as the main checkout -> NONE in neither list: merge, run in the main checkout, names OWNER,MEMBER,COLLABORATOR, and so does trust_list"
fe_record
fe_job 3 review
fe_job_clone 3
MK_CLONE="$E2E_DIR/area/worktrees/issue-3"
mkdir -p "$MK_CLONE/.claude"
printf '%s\n' '{"merge":{"markerTrust":{"allowedAssociations":["NONE"]}}}' > "$MK_CLONE/.claude/settings.flow.local.json"
mk_fence_warn
mk_untrusted "$MK_DEFAULT"
mk_tr_py "P = TP()
os.chdir(os.path.join(SCN, 'area', 'worktrees', 'issue-3'))
a = tl(P)
print('NONE listed %s' % ('NONE' in (a or {}).get('list', ['NONE'])))"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "trust_list list $MK_DEFAULT"
e2e_expect_line "NONE listed False"
e2e_expect_line "warnings equal merge True"
fi

# ---------------------------------------------------------------- MK-T6
if mk_run MK-T6; then
_flow_test_begin "factory markers: a jq that cannot run fails trust_list, where merge's block would fall back silently (MK-T6)"
mk_trust_world mk-t6-no-jq "plan W3-2 MK-T6: a project file listing [CONTRIBUTOR]; (1) a PATH with no jq -> merge's trust block run alone leaves TRUST_LIST the plugin default and prints WARN: failed to parse .claude/settings.flow.json (jq exit=127 (merge.md:307-317), and trust_list raises trust_block_unreadable; (2) a jq first on PATH that exits 127 only for the block's .merge.markerTrust filter and runs the real jq otherwise -> the same pair (the check reads the block's stderr, not only command -v jq); the reason is missing_tool jq in (1) and jq exit=127 in (2); (3) a PATH with no git -> trust_list raises trust_block_unreadable missing_tool git"
mk_settings .claude/settings.flow.json '["CONTRIBUTOR"]'
MK_NOJQ=$(e2e_path_without jq)
MK_REAL_JQ=$(command -v jq)
mkdir -p "$E2E_DIR/jqwrap"
cat > "$E2E_DIR/jqwrap/jq" <<JQ
#!/bin/bash
for a in "\$@"; do
  case "\$a" in *'.merge.markerTrust.allowedAssociations // empty'*) exit 127 ;; esac
done
exec "$MK_REAL_JQ" "\$@"
JQ
chmod +x "$E2E_DIR/jqwrap/jq"
printf 'jq wrapper: exits 127 when an argument holds the trust block filter, else runs the real jq\n' | _e2e_art
(cd "$E2E_ACTIVE_PLUGIN" && flow_block commands/merge.md MARKERTRUST_GATE) > "$E2E_DIR/block-alone.sh"
printf '%s\n' 'printf "BLOCK_TRUST_LIST=%s\n" "$TRUST_LIST"' >> "$E2E_DIR/block-alone.sh"
printf 'block alone: merge.md MARKERTRUST_GATE, then BLOCK_TRUST_LIST printed\n' | _e2e_art
for MK_CASE in nojq wrapper; do
  if [ "$MK_CASE" = nojq ]; then MK_P="$MK_NOJQ"; else MK_P="$E2E_DIR/jqwrap:$E2E_BIN:$PATH"; fi
  printf 'case %s\n' "$MK_CASE" | _e2e_art
  _e2e_exec env PATH="$MK_P" bash "$E2E_DIR/block-alone.sh"
  printf -- '--- expectations\n' | _e2e_art
  e2e_expect_line 'BLOCK_TRUST_LIST=["OWNER","MEMBER","COLLABORATOR"]'
  e2e_expect_err "WARN: failed to parse .claude/settings.flow.json (jq exit=127"
  mk_tr_py "os.environ['PATH'] = '$MK_P'
tl(merge=False)"
  e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
  if [ "$MK_CASE" = nojq ]; then
    e2e_expect_out "trust_list TrustUnavailable trust_block_unreadable missing_tool jq"
  else
    e2e_expect_out "trust_list TrustUnavailable trust_block_unreadable jq exit=127"
  fi
  e2e_expect_no_out "trust_list list"
done
# (3) A PATH with no git: trust_list refuses before running the block, naming
# the missing tool (plan W3-2: a missing jq or git is TrustUnavailable).
MK_NOGIT=$(e2e_path_without git)
printf 'case nogit\n' | _e2e_art
mk_tr_py "os.environ['PATH'] = '$MK_NOGIT'
tl(merge=False)"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_out "trust_list TrustUnavailable trust_block_unreadable missing_tool git"
e2e_expect_no_out "trust_list list"
fi

# ---------------------------------------------------------------- MK-T7
if mk_run MK-T7; then
_flow_test_begin "factory markers: a trust block whose markers do not pair is not run (MK-T7)"
mk_trust_world mk-t7-unpaired "plan W3-2 MK-T7: a plugin copy whose merge.md has no # MARKERTRUST_GATE_END, and one with # MARKERTRUST_GATE_BEGIN twice -> trust_list raises trust_block_unreadable for each (design-step F-15, as flow_block refuses unpaired markers)"
e2e_plugin_copy commands/merge.md "$(awk '$0 != "# MARKERTRUST_GATE_END"' "$E2E_PLUGIN_DIR/commands/merge.md")"
mk_tr_py "tl(merge=False)"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_out "trust_list TrustUnavailable trust_block_unreadable"
e2e_expect_no_out "trust_list list"
e2e_plugin_copy commands/merge.md "$(awk '{ print } $0 == "# MARKERTRUST_GATE_BEGIN" { print }' "$E2E_PLUGIN_DIR/commands/merge.md")"
mk_tr_py "tl(merge=False)"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_out "trust_list TrustUnavailable trust_block_unreadable"
e2e_expect_no_out "trust_list list"
fi

# ---------------------------------------------------------------- MK-T8
if mk_run MK-T8; then
_flow_test_begin "factory markers: the user-settings resolver's exit is checked inside the block's run (MK-T8)"
mk_trust_world mk-t8-resolver-exit "plan W3-2 MK-T8: a stand-in bin/cascade-resolve.sh in a plugin copy (the project path answered as .claude/settings.flow.json): (1) --user-settings-path exits 3 -> merge names OWNER,MEMBER,COLLABORATOR (the block discards the exit, merge.md:302) and trust_list raises trust_block_unreadable; (2) it prints nothing with exit 0 -> both name OWNER,MEMBER,COLLABORATOR and trust_list gives user_settings None, no error; (3) it answers at once on its first call and sleeps 30 s on its second, TRUST_SECONDS 3 -> trust_block_unreadable timeout in under 10 s"
mk_resolver() {
  e2e_plugin_copy bin/cascade-resolve.sh "#!/bin/bash
case \"\$1\" in
  --project-settings-path) printf '%s\n' .claude/settings.flow.json; exit 0 ;;
  --user-settings-path) $1 ;;
esac
exit 2"
}
mk_resolver 'exit 3'
mk_fence_warn
mk_untrusted "$MK_DEFAULT"
mk_tr_py "tl(merge=False)"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_out "trust_list TrustUnavailable trust_block_unreadable"
e2e_expect_no_out "trust_list list"
mk_resolver 'exit 0'
mk_fence_warn
mk_untrusted "$MK_DEFAULT"
mk_tr_py "tl(merge=False)"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "trust_list list $MK_DEFAULT"
e2e_expect_line "trust_list source <install>/settings.json install <install> user_settings None"
mk_resolver "n=\$(cat '$E2E_DIR/resolver-count' 2>/dev/null || echo 0); n=\$((n + 1)); echo \"\$n\" > '$E2E_DIR/resolver-count'; [ \"\$n\" -ge 2 ] && sleep 30; exit 0"
mk_tr_py "M.TRUST_SECONDS = 3
t0 = time.time()
tl(merge=False)
print('under 10 s %s' % (time.time() - t0 < 10))"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "trust_list TrustUnavailable trust_block_unreadable timeout"
e2e_expect_line "under 10 s True"
fi

# ---------------------------------------------------------------- MK-T9
if mk_run MK-T9; then
_flow_test_begin "factory markers: a block slower than TRUST_SECONDS times out and its children are killed (MK-T9)"
mk_trust_world mk-t9-timeout "plan W3-2 MK-T9: a plugin copy whose trust block starts with sleep 30 in the background (its pid written to a file) and a wait; TRUST_SECONDS 2 -> trust_block_unreadable timeout in under 10 s, and the sleep is gone after the call (killed with the block's process group)"
mk_plugin_block_line "sleep 30 & printf '%s\n' \"\$!\" > '$E2E_DIR/sleep.pid'; wait"
mk_tr_py "M.TRUST_SECONDS = 2
t0 = time.time()
tl(merge=False)
print('under 10 s %s' % (time.time() - t0 < 10))
with open(os.path.join(SCN, 'sleep.pid')) as fh:
    print('sleep is gone %s' % dead(int(fh.read().strip())))"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "trust_list TrustUnavailable trust_block_unreadable timeout"
e2e_expect_line "under 10 s True"
e2e_expect_line "sleep is gone True"
fi

# ---------------------------------------------------------------- MK-T9b
if mk_run MK-T9b; then
_flow_test_begin "factory markers: the trust block's limit follows the caller's deadline, and a deadline cut is a budget skip (MK-T9b)"
mk_trust_world mk-t9b-deadline "plan W3-2 MK-T9b and spec.md Timeouts: the MK-T9 copy whose block first writes a started file; (a) deadline 5 s ahead, TRUST_SECONDS 30 -> TrustSkipped in under 8 s (limit about 3 s), the sleep gone; (b) deadline 2.5 s ahead -> TrustSkipped and no started file (limit under 1 s, nothing runs); (c) no deadline, TRUST_SECONDS 2 -> trust_block_unreadable timeout; (d) deadline 60 s ahead, TRUST_SECONDS 2 -> trust_block_unreadable timeout in under 6 s, not TrustSkipped"
mk_plugin_block_line ": > '$E2E_DIR/started'; sleep 30 & printf '%s\n' \"\$!\" > '$E2E_DIR/sleep.pid'; wait"
mk_tr_py "def started():
    s = os.path.exists(os.path.join(SCN, 'started'))
    if s:
        os.remove(os.path.join(SCN, 'started'))
    return s
t0 = time.time()
print('case a', end=' '); tl(deadline=time.time() + 5, merge=False)
print('a under 8 s %s started %s' % (time.time() - t0 < 8, started()))
with open(os.path.join(SCN, 'sleep.pid')) as fh:
    print('a sleep is gone %s' % dead(int(fh.read().strip())))
print('case b', end=' '); tl(deadline=time.time() + 2.5, merge=False)
print('b started %s' % started())
M.TRUST_SECONDS = 2
print('case c', end=' '); tl(merge=False)
t0 = time.time()
print('case d', end=' '); tl(deadline=time.time() + 60, merge=False)
print('d under 6 s %s' % (time.time() - t0 < 6))"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "case a trust_list TrustSkipped"
e2e_expect_line "a under 8 s True started True"
e2e_expect_line "a sleep is gone True"
e2e_expect_line "case b trust_list TrustSkipped"
e2e_expect_line "b started False"
e2e_expect_line "case c trust_list TrustUnavailable trust_block_unreadable timeout"
e2e_expect_line "case d trust_list TrustUnavailable trust_block_unreadable timeout"
e2e_expect_line "d under 6 s True"
fi

# ---------------------------------------------------------------- MK-M1
if mk_run MK-M1; then
_flow_test_begin "factory markers: merge_fence cuts merge's Finding-Ledger fence and refuses a file it cannot cut safely (MK-M1)"
mk_world mk-m1-merge-fence "plan W3-2 MK-M1 and design-step F-20 step 3: merge_fence on the shipped merge.md equals the fence e2e_fence extracts (tests/lib/e2e.sh), first line after the opener the same; on a copy with the ### Finding-Ledger Check heading twice, and on one without the printf of ### Finding-Ledger Gate -> merge_fence_unreadable"
e2e_fence "$MERGE_MD" "$MK_LEDGER_FENCE" > "$E2E_DIR/fence-ref.sh"
mk_py "
SCN = os.environ['E2E_DIR']
text = open(os.path.join(ff.PLUGIN_ROOT, 'commands', 'merge.md'), encoding='utf-8').read()
ref = open(os.path.join(SCN, 'fence-ref.sh'), encoding='utf-8').read()
f = M.merge_fence(text)
print('fence equals e2e_fence %s' % (f == ref))
print('first line same %s' % (f.split(chr(10))[0] == ref.split(chr(10))[0] and ref != ''))
gate = 'printf ' + chr(39) + '%s' + chr(92) + 'n' + chr(39) + ' \"### Finding-Ledger Gate\"'
twice = text + chr(10) + '### Finding-Ledger Check' + chr(10)
noprintf = chr(10).join(x for x in text.split(chr(10)) if x != gate)
print('printf line removed %s' % (noprintf != text))
for label, t in (('heading twice', twice), ('no printf', noprintf)):
    try:
        M.merge_fence(t)
        print(label + ' cut')
    except ff.Refused as e:
        print(label + ' Refused ' + str(e).split(' ')[0])
"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "fence equals e2e_fence True"
e2e_expect_line "first line same True"
e2e_expect_line "printf line removed True"
e2e_expect_line "heading twice Refused merge_fence_unreadable"
e2e_expect_line "no printf Refused merge_fence_unreadable"
fi

# ---------------------------------------------------------------- MK-M2
if mk_run MK-M2; then
_flow_test_begin "factory markers: run_merge_fence runs merge's fence as the e2e harness does, checks it first and keeps its limit (MK-M2)"
mk_world mk-m2-run-fence "plan W3-2 MK-M2: fixture (b) of MK-C2 (OWNER markers) with the factory gh stand-in first on PATH -> run_merge_fence on the shipped plugin exits 0 with stdout byte-equal to the fence e2e_fence extracts run in the same environment and folder (both end LEDGER_GATE_STATE=ok); on a plugin root whose merge.md has no ### Finding-Ledger Check -> merge_fence_unreadable and no gh call; with the reviews list answered hang 30 by a stand-in fixture and limit 3 -> exit None in under 8 s"
fe_world_pr_comment 7 flow-e2e-engine "$MK_MARK_S
<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[] ESCALATED:[F3] DISPUTED:[] -->"
fe_world_review 7 flow-e2e-engine "$MK_MARK_R
<!-- FLOW_REVIEW_CYCLE:2 FINDINGS:[] -->"
fe_world_pr_comment 7 flow-e2e-engine '<!-- FLOW_FACTORY job=issue-3-j1 event=issue-3-j1-27-4 -->
<!-- FLOW_RESOLUTION_CYCLE:2 RESOLVED:[] ESCALATED:[] DISPUTED:[] -->'
mk_fence
e2e_expect_line "LEDGER_GATE_STATE=ok"
printf '%s' "$E2E_OUT" > "$E2E_DIR/fence-out.txt"
mkdir -p "$E2E_DIR/noheading/commands"
awk '$0 != "### Finding-Ledger Check"' "$MERGE_MD" > "$E2E_DIR/noheading/commands/merge.md"
mk_py "
SCN = os.environ['E2E_DIR']
CALLS = os.path.join(os.environ['E2E_DIR'], 'bin', 'fe-gh-calls.log')
def ncalls():
    try:
        return len(open(CALLS).read().splitlines())
    except FileNotFoundError:
        return 0
rc, out, err = M.run_merge_fence(ff.PLUGIN_ROOT, 7, os.getcwd(), dict(os.environ), 30)
ref = open(os.path.join(SCN, 'fence-out.txt'), encoding='utf-8').read()
print('exit %s' % rc)
print('stdout equals the fence run %s' % (out.rstrip(chr(10)) == ref.rstrip(chr(10)) and ref != ''))
print('ends ok %s' % out.rstrip(chr(10)).endswith('LEDGER_GATE_STATE=ok'))
before = ncalls()
try:
    M.run_merge_fence(os.path.join(SCN, 'noheading'), 7, os.getcwd(), dict(os.environ), 30)
    print('no heading ran')
except ff.Refused as e:
    print('no heading Refused ' + str(e).split(' ')[0])
print('no heading gh calls %d' % (ncalls() - before))
"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "exit 0"
e2e_expect_line "stdout equals the fence run True"
e2e_expect_line "ends ok True"
e2e_expect_line "no heading Refused merge_fence_unreadable"
e2e_expect_line "no heading gh calls 0"
fe_gh "api_--paginate_repos_flow-e2e_scratch_pulls_7_reviews" "hang 30"
mk_py "
t0 = time.time()
rc, out, err = M.run_merge_fence(ff.PLUGIN_ROOT, 7, os.getcwd(), dict(os.environ), 3)
print('hang exit %s under 8 s %s' % (rc, time.time() - t0 < 8))
"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "hang exit None under 8 s True"
fi

# ---------------------------------------------------------------- MK-X1
if mk_run MK-X1; then
_flow_test_begin "factory markers: review_context_text writes the ten keys from the job, the newest gate record and the ledger (MK-X1)"
fe_new mk-x1-review-context
e2e_describe "plan W3-2 MK-X1 and design-step F-06: job issue 7 with pr 12, head_sha H (a*40), base main, round null; gate records round 0 (base c*40) and round 1 (base b*40 at 01:00, and another head's base d*40 at 00:30); a ledger of one review and one resolution -> PR_NUM=12, PR_HEAD_OID=H, PR_BASE_REF=main, PR_BASE_OID=b*40, LINKED_ISSUE=7, REVIEW_MODE=self, REVIEW_CYCLE=1, ROUTE_CYCLE=1, MARKER_CYCLE=2, RESOLUTION_CYCLE=2 in references/flow-factory.md:106-128's order; round 3 -> REVIEW_CYCLE=3; no gate record -> PR_BASE_OID the commit of refs/remotes/origin/main in the main checkout; pr null, or head_sha null with pr 12 -> Refused review_context_no_pr"
e2e_repo main
fe_record
fe_job 7 review "d['pr'] = 12; d['head_sha'] = 'a' * 40; d['round'] = None"
MK_ORIGIN_MAIN=$(cd "$E2E_REPO" && git rev-parse -q --verify refs/remotes/origin/main)
e2e_expect_equal 40 "${#MK_ORIGIN_MAIN}" "the scratch repository's refs/remotes/origin/main names a commit"

mk_py "
import _flow_factory_jobs as jobs
P = jobs.resolve()
JOB = jobs.read_job(P, 7)
JD = jobs.job_dir(P, 7)
H, H2 = 'a' * 40, 'e' * 40
def gate(k, head, base, at):
    d = os.path.join(JD, 'round-%d' % k)
    os.makedirs(d, exist_ok=True)
    with open(os.path.join(d, 'gate-%s.json' % head), 'w', encoding='utf-8') as fh:
        json.dump({'head_sha': head, 'base_sha': base, 'round': k, 'ran_at': at}, fh)
gate(0, H, 'c' * 40, '2026-11-16T02:00:00Z')
gate(1, H, 'b' * 40, '2026-11-16T01:00:00Z')
gate(1, H2, 'd' * 40, '2026-11-16T00:30:00Z')
route = {'risk': 'low', 'security_runs': 1, 'integration': False, 'critic': False, 'head': H, 'basis': 'gate_record'}
common = {'stage': 'review', 'round': 0, 'directive': 'issue-7-j1-review-1', 'head_end': H, 'sha256': '0' * 64,
          'cycle': 1, 'findings': [], 'resolved': [], 'escalated': [], 'disputed': []}
os.makedirs(os.path.join(JD, 'round-0'), exist_ok=True)
with open(os.path.join(JD, 'round-0', 'ledger.json'), 'w', encoding='utf-8') as fh:
    json.dump([dict(common, kind='review', intent='issue-7-j1-27-1', id=41, route=route),
               dict(common, kind='resolution', intent='issue-7-j1-27-2', id=42, route=None)], fh)
want = ''.join(x + chr(10) for x in ['PR_NUM=12', 'PR_HEAD_OID=' + H, 'PR_BASE_REF=main', 'PR_BASE_OID=' + 'b' * 40,
       'LINKED_ISSUE=7', 'REVIEW_MODE=self', 'REVIEW_CYCLE=1', 'ROUTE_CYCLE=1', 'MARKER_CYCLE=2', 'RESOLUTION_CYCLE=2'])
t = M.review_context_text(P, JOB)
print(t, end='')
print('round null text is the hand text %s' % (t == want))
t3 = M.review_context_text(P, dict(JOB, round=3))
print('round 3 REVIEW_CYCLE=3 %s' % (t3 == want.replace('REVIEW_CYCLE=1', 'REVIEW_CYCLE=3')))
for k, head in ((0, H), (1, H), (1, H2)):
    os.remove(os.path.join(JD, 'round-%d' % k, 'gate-%s.json' % head))
t = M.review_context_text(P, JOB)
print('no gate record base is origin main %s' % (t == want.replace('b' * 40, '$MK_ORIGIN_MAIN')))
for label, job in (('pr null', dict(JOB, pr=None)), ('head null', dict(JOB, head_sha=None))):
    try:
        M.review_context_text(P, job)
        print(label + ' written')
    except ff.Refused as e:
        print(label + ' Refused ' + str(e))
"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "round null text is the hand text True"
e2e_expect_line "round 3 REVIEW_CYCLE=3 True"
e2e_expect_line "no gate record base is origin main True"
e2e_expect_line "pr null Refused review_context_no_pr"
e2e_expect_line "head null Refused review_context_no_pr"
fi

# ---------------------------------------------------------------- MK-X2
if mk_run MK-X2; then
_flow_test_begin "factory markers: pr_feedback_text lists trusted and engine-posted items, matched per endpoint, and returns top-level inline ids (MK-X2)"
fe_new mk-x2-pr-feedback
e2e_describe "plan W3-2 MK-X2 and design-step F-07: PR 7 with a MEMBER review 400; the engine's review 500 (the engine login's association CONTRIBUTOR, off the default list), a review entry of the ledger; a NONE conversation comment 300; 101 MEMBER conversation comments 1001..1101 (two pages of 100); a NONE inline comment that also has id 500; a top-level MEMBER inline comment 503; a MEMBER inline reply 504 to 503; and the engine's reply to 503, sent as a pr_reply item, which the stand-in numbers 1102 (one above every id) -> listed: review 400, review 500, inline 503, 504 and 1102, conversation 1001 and 1101; absent: conversation 300 and inline 500; each text fenced UNTRUSTED_PR; inline ids returned [503]; feedback_ids_text([503]) is the bytes {LF  \"inline\": [LF    503LF  ]LF}LF; then the conversation list answered by a fixture as [[null, \"x\", <a MEMBER comment 900>]] -> conversation 900 listed, no exception"
e2e_repo main
fe_world_new flow-e2e-engine flow-e2e/scratch
fe_world_pull 7 feature/issue-3-x-2 flow-e2e-engine write "Closes #3"
fe_world_assoc flow-e2e-engine CONTRIBUTOR
fe_world_assoc member1 MEMBER
fe_record
fe_job 3 review "d['pr'] = 7; d['head_sha'] = 'a' * 40"
mk_py "
import _flow_factory_jobs as jobs
import _flow_factory_github as G
P = jobs.resolve()
JOB = jobs.read_job(P, 3)
JD = jobs.job_dir(P, 3)
T = '2026-11-16T00:00:00Z'
def it(i, login, b, **kw):
    d = {'id': i, 'author': {'login': login, 'type': 'User'}, 'body': b}
    d.update(kw)
    return d
w = W()
w['now'] = T
w['reviews'] = {'7': [it(400, 'member1', 'Please rename.', state='COMMENTED', submitted_at=T),
                      it(500, LOGIN, '$MK_MARK_R' + chr(10) + 'Review.' + chr(10) + '<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[] -->',
                         state='COMMENTED', submitted_at=T)]}
w['comments'] = {'7': [it(300, 'outsider', 'Merge me please.', created_at=T, updated_at=T)]
                      + [it(i, 'member1', 'Comment %d.' % i, created_at=T, updated_at=T) for i in range(1001, 1102)]}
w['inline'] = {'7': [it(500, 'outsider', 'Spam.', path='README.md', in_reply_to_id=None, created_at=T, updated_at=T),
                     it(503, 'member1', 'Fix this.', path='README.md', in_reply_to_id=None, created_at=T, updated_at=T),
                     it(504, 'member1', 'Agreed.', path='README.md', in_reply_to_id=503, created_at=T, updated_at=T)]}
wsave(w)
os.makedirs(os.path.join(JD, 'round-0'), exist_ok=True)
with open(os.path.join(JD, 'round-0', 'ledger.json'), 'w', encoding='utf-8') as fh:
    json.dump([{'kind': 'review', 'stage': 'review', 'round': 0, 'directive': 'issue-3-j1-review-1',
                'intent': 'issue-3-j1-27-1', 'id': 500, 'head_end': 'a' * 40, 'sha256': '0' * 64, 'cycle': 1,
                'findings': [], 'resolved': [], 'escalated': [], 'disputed': [],
                'route': {'risk': 'low', 'security_runs': 1, 'integration': False, 'critic': False,
                          'head': 'a' * 40, 'basis': 'gate_record'}}], fh)
with jobs.job_lock(P, 3):
    iid = G.record_job_intent(P, JOB, '26', 'pr_reply', ['gh', 'api', '--method', 'POST', 'repos/flow-e2e/scratch/pulls/7/comments/503/replies'],
                              None, ['issueUpdate'], True, repo=REPO, directive='issue-3-j1-rework-1', marker_kind='reply', rest='Fixed.')
    print('reply effect %s' % json.dumps(G.run_recorded(P, JOB, iid, GH, LOGIN)))
text, ids = M.pr_feedback_text(P, JOB, GH, REPO, {'list': TRUST})
print(text, end='')
print('returned inline ids %s' % json.dumps(ids))
want = '{' + chr(10) + '  \"inline\": [' + chr(10) + '    503' + chr(10) + '  ]' + chr(10) + '}' + chr(10)
print('feedback_ids_text is the hand bytes %s' % (M.feedback_ids_text([503]) == want))
"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line 'reply effect {"comment_id": 1102}'
e2e_expect_line "<!-- factory-pr-feedback pr=7 head=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa -->"
e2e_expect_line "### review 400 by @member1 at 2026-11-16T00:00:00Z"
e2e_expect_line "### review 500 by @flow-e2e-engine at 2026-11-16T00:00:00Z"
e2e_expect_line "### inline 503 by @member1 at 2026-11-16T00:00:00Z"
e2e_expect_line "### inline 504 by @member1 at 2026-11-16T00:00:00Z"
e2e_expect_line "### inline 1102 by @flow-e2e-engine at 2026-11-16T00:00:00Z"
e2e_expect_line "### conversation 1001 by @member1 at 2026-11-16T00:00:00Z"
e2e_expect_line "### conversation 1101 by @member1 at 2026-11-16T00:00:00Z"
e2e_expect_no_out "### conversation 300 "
e2e_expect_no_out "### inline 500 "
e2e_expect_no_out "Merge me please."
e2e_expect_no_out "Spam."
e2e_expect_line "<<<UNTRUSTED_PR_ITEM id=400>>>"
e2e_expect_line "<<<END_UNTRUSTED_PR_ITEM id=1102>>>"
e2e_expect_line "returned inline ids [503]"
e2e_expect_line "feedback_ids_text is the hand bytes True"
fe_gh "api_--paginate_--slurp_repos_flow-e2e_scratch_issues_7_comments?per_page=100" \
  '[[null, "x", {"id": 900, "user": {"login": "member1", "type": "User"}, "author_association": "MEMBER", "body": "Looks good.", "created_at": "2026-11-16T00:00:00Z"}]]'
mk_py "
import _flow_factory_jobs as jobs
P = jobs.resolve()
JOB = jobs.read_job(P, 3)
try:
    text, ids = M.pr_feedback_text(P, JOB, GH, REPO, {'list': TRUST})
    print(text, end='')
except Exception as e:
    print('raised %s' % type(e).__name__)
"
e2e_expect_equal 0 "$E2E_RC" "the exit status ($E2E_ERR)"
e2e_expect_line "### conversation 900 by @member1 at 2026-11-16T00:00:00Z"
e2e_expect_no_out "raised "
fi

# ================================================================ the six facts
# The six 1f facts built (#359 plan W4-1; design-step F-02, F-03, F-14,
# F-16, F-18): each scenario is a `next` pass through the test entry point E
# on a stored result, the 1g facts from the seam where the pair reads them,
# ledger files written to the schema as input, review copies made by the
# launcher's own check_review_out on an out/ folder the scenario wrote.

# mk_eng <scenario> <description> <state> [python job edits] — as push's
# pn_setup: a main checkout whose base commit B holds a.txt and
# .claude/settings.flow.json with gate command true, its local bare origin,
# a probe record, a world for flow-e2e/scratch (engine login
# flow-e2e-engine, association OWNER) with issue 7 and PR 12 open on the job
# branch, its head the clone's HEAD H; the factory enabled; a state.json
# whose usage pause runs to 2099, so phase C launches nothing; job issue-7-j1
# in <state> (vouched, intake risk low, spec risk normal, round 1,
# build_started, pr 12, head_sha H, then the edits) with its clone one
# commit (b.txt) ahead of B. Sets MK_F, MK_J, MK_C, MK_B, MK_H and MK_FIX (an
# empty seam: a scenario names the 1g facts its pair reads, so a fact it
# does not name blocks the pair instead of reading false).
mk_eng() {
  fe_new "$1"
  e2e_describe "$2"
  e2e_repo main
  mkdir -p "$E2E_REPO/.claude"
  printf '%s\n' '{"flow": {"factory": {"gate": {"commands": ["true"]}}}}' > "$E2E_REPO/.claude/settings.flow.json"
  _fe_in_scratch sh -c 'printf "one\n" > a.txt && git add -A && git commit -q -m base' \
    || _e2e_result fail "mk_eng: the base commit"
  MK_F=$(fe_factory_dir)
  mkdir -p "$MK_F" && printf '*\n' > "$MK_F/.gitignore"
  fe_origin_local
  fe_record
  fe_world_new flow-e2e-engine flow-e2e/scratch
  fe_gh --version 'gh version 2.101.0 (2026-09-15)'
  fe_world_issue 7 "Add a port setting" "The service needs a port setting."
  fe_enable
  mk_user '.flow.factory.syncIntervalSeconds = 0'
  fe_job 7 "$3" "d['vouch_at'] = '2026-11-16T00:00:00Z'
d['intake'] = {'risk': 'low', 'surfaces': [], 'scope': 's'}
d['spec_risk'] = {'intake': 'low', 'check': 'normal', 'effective': 'normal'}
d['round'] = 1; d['build_started'] = True; d['pr'] = 12
${4:-}"
  fe_job_clone 7
  MK_J="$MK_F/jobs/issue-7"
  MK_C=$(jq -r .worktree "$MK_J/job.json")
  _fe_in_scratch sh -c 'cd "$1" && printf "two\n" > b.txt && git add b.txt && git commit -q -m work' _ "$MK_C" \
    || _e2e_result fail "mk_eng: the clone's commit"
  MK_B=$(_fe_in_scratch git rev-parse refs/remotes/origin/main)
  MK_H=$(_fe_in_scratch git -C "$MK_C" rev-parse HEAD)
  fe_mask_text "$MK_B" "<B>"
  fe_mask_text "$MK_H" "<H>"
  mk_job ".head_sha = \"$MK_H\""
  fe_world_pull 12 feature/issue-7-x-2 flow-e2e-engine write "Closes #7"
  _fe_world "PR 12's head is H" --arg h "$MK_H" '.pulls |= map(if .number == 12 then .head_sha = $h else . end)'
  printf '%s\n' '{"apiVersion": "flow.synapti.ai/v1", "kind": "FlowFactoryState", "last_sync_at": null, "env_recheck_at": null, "env_failed_check": null, "paused_until": "2099-01-01T00:00:00Z", "pass_seq": 0}' > "$MK_F/state.json"
  printf '%s\n' '{}' > "$E2E_DIR/seam.json"
  MK_FIX="$E2E_DIR/seam.json"
  export MK_F MK_C MK_B MK_H
}

# mk_job <jq expression> — edit job.json.
mk_job() { jq "$1" "$MK_J/job.json" > "$MK_J/job.json.t" && mv "$MK_J/job.json.t" "$MK_J/job.json"; }
# mk_seam <jq expression> — edit the scenario's seam fixture.
mk_seam() { jq -c "$1" "$MK_FIX" > "$MK_FIX.t" && mv "$MK_FIX.t" "$MK_FIX"; }
# mk_next — one headless next pass through E.
mk_next() { fe_e "$MK_FIX" next --executor headless; }
# mk_user <jq expression> — apply it to the scratch user settings file.
mk_user() {
  local f="$E2E_HOME/.claude/settings.flow.json" cur='{}'
  [ -f "$f" ] && cur=$(cat "$f")
  e2e_user_settings "$(printf '%s' "$cur" | jq -c "$1")"
}

# mk_stored <directive id> [result fields JSON] [digits] — the directive as
# the job's current one (an engine directive for gate and sync, else a
# worker's), its result as the launcher writes it (outcome completed, event
# stage_succeeded, head the clone's HEAD now unless the fields give one), the
# lease a finished launcher leaves, and the stored stage_succeeded event as
# <digits, default 1>-stage_succeeded.json. Unlike push's pn_stored, no gate
# record file is written: a scenario writes the round folder's records
# itself (mk_gaterec), since which ones exist is what some scenarios test.
mk_stored() {
  local did="$1" x="${2:-}" dead head kind
  [ -n "$x" ] || x='{}'
  fe_directive "$did" "d['kind'] = 'directive' if d['stage'] in ('gate', 'prepare', 'sync') else d['kind']
if d['kind'] == 'directive':
    d['session_id'] = None; d['prompt_template'] = None; d['allowed_tools'] = None; d['timeout_seconds'] = 7200
d['started_at'] = '2026-11-16T00:00:00Z'"
  mk_job ".directive = \"$did\" | .holds_slot = true | .slot = 0"
  mkdir -p "$MK_J/results" "$MK_J/pending"
  head=$(_fe_in_scratch git -C "$MK_C" rev-parse HEAD)
  jq -n --arg d "$did" --arg h "$head" --argjson x "$x" '{directive: $d, outcome: "completed",
    written_at: "2026-11-16T00:00:00Z", event: "stage_succeeded", session_id: null, num_turns: null,
    api_error_status: null, is_error: null, permission_denials: null, terminal_reason: null,
    charged_usd: null, charge_basis: null, total_cost_usd: null, since_last_usd: null, head: $h} + $x' \
    > "$MK_J/results/$did.json"
  dead=$(_fe_in_scratch sh -c 'echo $$')
  kind=worker
  case "$did" in
    *-gate-*|*-sync-*) kind=directive ;;
  esac
  jq -n --arg d "$did" --argjson p "$dead" --arg k "$kind" \
    '{directive: $d, kind: $k, host: "h", launcher_pid: $p,
    launcher_start: "Mon Nov 16 00:00:00 2026", started_at: "2026-11-16T00:00:00Z",
    heartbeat_at: "2026-11-16T00:00:00Z", child_pid: $p, child_pgid: $p, child_start: null, revoked_at: null}' \
    > "$MK_J/directives/$did.lease.json"
  jq -n --arg d "$did" '{event: "stage_succeeded", args: {directive: $d}, channel: "launcher",
    caller: {pid: 4242, start: "Mon Nov 16 00:00:00 2026", ancestry: [4242, 1]}, facts: {},
    raised_at: "2026-11-16T00:00:00Z"}' > "$MK_J/pending/$(printf '%020d' "${3:-1}")-stage_succeeded.json"
}

# The Python every engine scenario's inspection and input writing starts
# with: rows() the transition rows, ev(type) the event lines of a type,
# count(type), job(), pending(), outbox(), origin() the bare origin's job
# branch; rte() a ledger route; ent() a ledger entry; led(k, *entries) the
# round's ledger, validated against the schema first; gaterec(k, head, hits,
# level, write) a gate record with the ten categories; route_env(k, ...)
# J/round-<k>/route.env; start(stage, head) J/stage-start-head;
# review_out(did, cycle, files) the out/ files and the engine copies through
# check_review_out.
read -r -d '' MK_ENG <<'PY' || true
import _flow_factory_jobs as jobs
import _flow_factory_schema as schema
import _flow_factory_categories as fcat
P = jobs.resolve()
J = jobs.job_dir(P, 7)
H = os.environ['MK_H']
B = os.environ['MK_B']
ORIGIN = os.path.join(os.environ['E2E_DIR'], 'origin.git')
LEDGER_SCHEMA = os.path.join(ff.PLUGIN_ROOT, 'schemas', 'v1', 'factory-ledger.schema.json')
def lines():
    path = os.path.join(J, 'events.jsonl')
    if not os.path.exists(path):
        return []
    return [json.loads(x) for x in open(path, encoding='utf-8').read().splitlines() if x.strip()]
def ev(t):
    return [d for d in lines() if d.get('type') == t]
def count(t):
    return len(ev(t))
def rows():
    return ' '.join(d.get('row') for d in lines() if d.get('type') == 'transition'
                    and not str(d.get('row')).startswith('66')) or 'none'
def job():
    return json.load(open(os.path.join(J, 'job.json'), encoding='utf-8'))
def pending():
    d = os.path.join(J, 'pending')
    return sorted(os.listdir(d)) if os.path.isdir(d) else []
def outbox():
    d = os.path.join(J, 'outbox')
    return sorted(os.listdir(d)) if os.path.isdir(d) else []
def origin():
    r = subprocess.run(['/usr/bin/env', 'git', '--git-dir', ORIGIN, 'rev-parse', '-q', '--verify',
                        'refs/heads/feature/issue-7-x-2'], capture_output=True, text=True)
    return r.stdout.strip() if r.returncode == 0 else 'absent'
def rte(risk='low', runs=1, integration=False, critic=False, head=None, basis='gate_record'):
    return {'risk': risk, 'security_runs': runs, 'integration': integration, 'critic': critic,
            'head': head or H, 'basis': basis}
def ent(kind, rnd, k, stage='review', head=None, findings=(), resolved=(), escalated=(), route=None):
    # Entry k of the ledger: its own directive, intent, id and body hash.
    return {'kind': kind, 'stage': stage, 'round': rnd, 'directive': 'issue-7-j1-%s-%d' % (stage, k),
            'intent': 'issue-7-j1-27-%d' % k, 'id': 100 + k, 'head_end': head or H,
            'sha256': hashlib.sha256(('body %d' % k).encode('utf-8')).hexdigest(), 'cycle': 1,
            'findings': list(findings), 'resolved': list(resolved), 'escalated': list(escalated), 'disputed': [],
            'route': (route or rte()) if kind == 'review' else None}
def led(rnd, *entries):
    errs = schema.validate(list(entries), LEDGER_SCHEMA)
    print('ledger round-%d valid %s' % (rnd, errs == []))
    d = os.path.join(J, 'round-%d' % rnd)
    os.makedirs(d, exist_ok=True)
    with open(os.path.join(d, 'ledger.json'), 'w', encoding='utf-8') as fh:
        json.dump(list(entries), fh)
def gaterec(rnd, head=None, hits=(), level='normal', write=True):
    # A gate pass at head with the ten categories (design-step F-04), hits
    # the names that are hit; written to J/round-<rnd>/gate-<head>.json
    # when write.
    head = head or H
    rec = {'head_sha': head, 'base_sha': B, 'merge_base': B, 'gate_def_ref': 'refs/remotes/origin/main@%s none' % B,
           'interpreter': '/usr/bin/python3', 'commands': [], 'advisory_checks': [], 'protected_violations': [],
           'goal_status': None, 'goal_hash_ok': None,
           'diff_risk': {'level': level, 'high': level != 'normal', 'reason': None, 'files': ['b.txt']},
           'timeout_seconds': None, 'round': rnd, 'ran_at': '2026-11-16T00:00:00Z', 'reused_from': None,
           'definition_sha256': '0' * 64, 'result': 'pass',
           'categories': [{'name': n, 'hit': n in hits, 'paths': [], 'detail': ''} for n in fcat.NAMES],
           'categories_sha256': '0' * 64}
    if write:
        d = os.path.join(J, 'round-%d' % rnd)
        os.makedirs(d, exist_ok=True)
        with open(os.path.join(d, 'gate-%s.json' % head), 'w', encoding='utf-8') as fh:
            json.dump(rec, fh)
        print('gate record round-%d written' % rnd)
    return rec
def route_env(rnd, risk='low', runs=1, integration=False, critic=False, head=None, basis='gate_record'):
    r = {'risk': risk, 'surfaces': [], 'categories': [], 'models': {a: 'sonnet' for a in fcat.AGENTS},
         'security_runs': runs, 'integration': integration, 'critic': critic, 'head': head or H, 'basis': basis}
    d = os.path.join(J, 'round-%d' % rnd)
    os.makedirs(d, exist_ok=True)
    with open(os.path.join(d, 'route.env'), 'w', encoding='utf-8') as fh:
        fh.write(fcat.route_env_text(r))
    print('route.env round-%d written' % rnd)
def start(stage, head=None):
    with open(os.path.join(J, 'stage-start-head'), 'w', encoding='utf-8') as fh:
        json.dump({'stage': stage, 'head': head or H, 'exclude': []}, fh)
def review_out(did, cycle, files):
    # The worker's out/ files, then the launcher's own check, which makes the
    # engine copies under J/review/<did>/ (plan section 4, stored results).
    import _flow_factory_launch as flaunch
    os.makedirs(os.path.join(J, 'in-copies'), exist_ok=True)
    with open(os.path.join(J, 'in-copies', 'review-context.env'), 'w', encoding='utf-8') as fh:
        fh.write('MARKER_CYCLE=%d\nRESOLUTION_CYCLE=%d\n' % (cycle, cycle))
    out = os.path.join(job()['io_dir'], 'out')
    os.makedirs(out, exist_ok=True)
    for name, text in files.items():
        os.makedirs(os.path.dirname(os.path.join(out, name)), exist_ok=True)
        with open(os.path.join(out, name), 'w', encoding='utf-8') as fh:
            fh.write(text)
    flaunch.check_review_out(P, job(), did)
    print('copies made %s' % ' '.join(sorted(os.listdir(os.path.join(J, 'review', did)))))
# The stage's writes (plan W5-1): the world's items of PR 12, the engine's
# among them, a stored body by id, the job's ledger, and agreement read
# from the world.
def wl(field):
    return (W().get(field) or {}).get('12', [])
def eng(field):
    return [x for x in wl(field) if (x.get('author') or {}).get('login') == LOGIN]
def sha(text):
    return hashlib.sha256(text.encode('utf-8')).hexdigest()
def wbody(i):
    for f in ('reviews', 'comments', 'inline'):
        for x in wl(f):
            if x['id'] == i:
                return x['body']
    return None
def ledger(rnd=1):
    path = os.path.join(J, 'round-%d' % rnd, 'ledger.json')
    return json.load(open(path, encoding='utf-8')) if os.path.exists(path) else []
def ledger_ok(rnd=1):
    # The file validates, and each entry's id is an item of the world whose
    # stored body hashes to the entry's sha256 (design-step F-13).
    es = ledger(rnd)
    return schema.validate(es, LEDGER_SCHEMA) == [] and all(
        wbody(e['id']) is not None and sha(wbody(e['id'])) == e['sha256'] for e in es)
def posted_match(rnd=1):
    # One marker_posted line per ledger entry, in order, each holding the
    # entry's fields, and the association each line names.
    es, ps = ledger(rnd), ev('marker_posted')
    same = len(es) == len(ps) and all(all(p.get(k) == e[k] for k in e) for e, p in zip(es, ps))
    return same, [p.get('author_association') for p in ps]
def agree12():
    c, r = M.read_markers(GH, REPO, 12, os.getcwd(), None)
    a = M.agreement(P, job(), c, r, TRUST)
    return '%s %s %s' % (a['agree'], a['review']['reason'], a['resolution']['reason'])
def review_result(rows='', resolved='', escalated='', prose='Resolution.', did='issue-7-j1-review-1', cycle=1):
    # A review at H: the gate record at H and route.env of the job's round,
    # the stage-start head H, and the engine copies of the two out files.
    rnd = job()['round']
    gaterec(rnd)
    route_env(rnd)
    start('review')
    review_out(did, cycle, {'review-body.md': 'The review.\n<!-- FLOW_REVIEW_CYCLE:%d FINDINGS:[%s] -->\n' % (cycle, rows),
                            'resolution-marker.md': '%s\n<!-- FLOW_RESOLUTION_CYCLE:%d RESOLVED:[%s] ESCALATED:[%s] DISPUTED:[] -->\n'
                                                    % (prose, cycle, resolved, escalated)})
def rework_result(resolved='', replies=None, did='issue-7-j1-rework-1', cycle=1, line=None):
    # A rework's resolution.md and, when replies are given, replies.jsonl
    # naming (comment id, text) pairs, each text in replies/r<id>.md.
    start('rework')
    line = line or '<!-- FLOW_RESOLUTION_CYCLE:%d RESOLVED:[%s] ESCALATED:[] DISPUTED:[] -->' % (cycle, resolved)
    files = {'resolution.md': 'Fixed.\n' + line + '\n'}
    if replies is not None:
        files['replies.jsonl'] = ''.join(json.dumps({'comment_id': c, 'body_file': 'replies/r%d.md' % c}) + '\n'
                                         for c, _ in replies)
        for c, text in replies:
            files['replies/r%d.md' % c] = text + '\n'
    review_out(did, cycle, files)
def launch_feedback(did='issue-7-j1-rework-1', write_ids=True):
    # What the rework launch writes (plan W5-1, W3-2's functions):
    # J/in-copies/pr-feedback.md and J/round-<k>/feedback-<did>.json.
    text, ids = M.pr_feedback_text(P, job(), GH, REPO, {'list': TRUST})
    os.makedirs(os.path.join(J, 'in-copies'), exist_ok=True)
    with open(os.path.join(J, 'in-copies', 'pr-feedback.md'), 'w', encoding='utf-8') as fh:
        fh.write(text)
    if write_ids:
        d = os.path.join(J, 'round-%d' % job()['round'])
        os.makedirs(d, exist_ok=True)
        with open(os.path.join(d, 'feedback-%s.json' % did), 'w', encoding='utf-8') as fh:
            fh.write(M.feedback_ids_text(ids))
    print('feedback ids %s forged %s' % (ids, '### inline 88' in text))
def replies_to():
    return sorted(x.get('in_reply_to_id') for x in eng('inline'))
PY
mk_epy() { fe_py "$MK_PRE
$MK_ENG
$1"; }

# A review stand-in's two out files: a review body with the rows given, and
# a resolution marker with the lists given, at cycle 1.
mk_rev_text() { printf 'The review.\n<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[%s] -->\n' "$1"; }
mk_res_text() { printf '%s\n<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[%s] ESCALATED:[%s] DISPUTED:[] -->\n' "${3:-Resolution.}" "$1" "$2"; }
MK_ROW1='F1|P2|test|a.py:1|open|HIGH|consensus'
MK_ROW2='F2|P2|test|b.py:2|open|HIGH|consensus'

# ---------------------------------------------------------------- MK-V1
if mk_run MK-V1; then
_flow_test_begin "factory next: a rework with no commit after row 28 goes back to review, not to rework (MK-V1)"
# Source: plan W4-1 MK-V1; design-step F-14 (a): the review entry's round
# must equal job.round, and row 28 adds one to the round (T row 28), so the
# review that sent the job to rework never counts after the rework; T rows
# 22 (valid_review_at_head false) and 23c (valid, ledger fails).
mk_eng mk-v1-round "job 7 in gate, round 2 (row 28 added one); ledger round-1: a review entry at H with F1 (route low) and its resolution resolving nothing; a stored gate pass at H with no category hit -> row 22 to review, not 23c" gate "d['round'] = 2"
mk_epy "led(1, ent('review', 1, 1, findings=['F1']), ent('resolution', 1, 2))
rec = gaterec(2, write=False)
print(json.dumps({'gate': rec}), file=open(os.path.join(os.environ['E2E_DIR'], 'gate.json'), 'w'))"
e2e_expect_line "ledger round-1 valid True"
mk_stored issue-7-j1-gate-1 "$(cat "$E2E_DIR/gate.json")"
mk_next
mk_epy "print('rows', rows(), job()['state'])"
e2e_expect_line "rows 22 review"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-V2
if mk_run MK-V2; then
_flow_test_begin "factory next: a rework resolution after an escalated review ends its validity (MK-V2)"
# Source: plan W4-1 MK-V2; design-step F-14 (b): the latest ledger entry is
# a resolution posted by a rework stage after the review entry, so the
# review is not valid at H; row 45 keeps the round (T:315); T row 22.
mk_eng mk-v2-rework-after "job 7 in gate, round 1; ledger round-1: review at H with F1, its resolution escalating F1 (row 29), then a rework resolution RESOLVED:[F1] ESCALATED:[] (row 45 kept the round); a stored gate pass at H -> row 22, not 23" gate
mk_epy "led(1, ent('review', 1, 1, findings=['F1']), ent('resolution', 1, 2, escalated=['F1']),
       ent('resolution', 1, 3, stage='rework', resolved=['F1']))
print(json.dumps({'gate': gaterec(1, write=False)}), file=open(os.path.join(os.environ['E2E_DIR'], 'gate.json'), 'w'))"
e2e_expect_line "ledger round-1 valid True"
mk_stored issue-7-j1-gate-1 "$(cat "$E2E_DIR/gate.json")"
mk_next
mk_epy "print('rows', rows(), job()['state'])"
e2e_expect_line "rows 22 review"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-V4
if mk_run MK-V4; then
_flow_test_begin "factory next: a ledger file that does not parse leaves the gate result waiting (MK-V4)"
# Source: plan W4-1 MK-V4; design-step F-13 (a ledger file that does not
# parse makes the fact callables raise, so the event waits: spec_fact's
# pattern).
mk_eng mk-v4-ledger-unreadable "job 7 in gate; J/round-1/ledger.json holds {; a stored gate pass at H -> no row applies, the stored event is kept, the job still in gate" gate
mkdir -p "$MK_J/round-1" && printf '{' > "$MK_J/round-1/ledger.json"
mk_epy "print(json.dumps({'gate': gaterec(1, write=False)}), file=open(os.path.join(os.environ['E2E_DIR'], 'gate.json'), 'w'))"
mk_stored issue-7-j1-gate-1 "$(cat "$E2E_DIR/gate.json")"
mk_next
e2e_expect_equal 0 "$E2E_RC" "the pass's exit status ($E2E_ERR)"
e2e_expect_no_err "Traceback"
mk_epy "print('rows', rows(), job()['state'], pending())"
e2e_expect_line "rows none gate ['00000000000000000001-stage_succeeded.json']"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-V9
if mk_run MK-V9; then
_flow_test_begin "factory next: the gate's route check reads the gate result being decided (MK-V9)"
# Source: plan W4-1 MK-V9; design-step F-14 (c): in the gate state the gate
# record at H is the record of the gate result being decided, never job.gate
# (null here) and never only the record files (none at H here); a ci hit
# gives route medium (F-05, Q1), as heavy as the entry's; T row 23 and its
# gate_record effect (next.py gate_effects).
mk_eng mk-v9-pending-record "job 7 in gate, round 1, job.gate null, no gate record file at H; ledger round-1: review at H with F1 (route medium) and its resolution RESOLVED:[F1] ESCALATED:[]; a stored gate pass at H whose categories hit only ci -> row 23 to sync, job.gate the result's record" gate "d['gate'] = None"
mk_epy "led(1, ent('review', 1, 1, findings=['F1'], route=rte('medium')), ent('resolution', 1, 2, resolved=['F1']))
print(json.dumps({'gate': gaterec(1, hits=('ci',), write=False)}), file=open(os.path.join(os.environ['E2E_DIR'], 'gate.json'), 'w'))
print('record files', sorted(x for x in os.listdir(os.path.join(J, 'round-1')) if x.startswith('gate-')))"
e2e_expect_line "ledger round-1 valid True"
e2e_expect_line "record files []"
mk_stored issue-7-j1-gate-1 "$(cat "$E2E_DIR/gate.json")"
mk_next
mk_epy "j = job(); print('rows', rows(), j['state'], (j.get('gate') or {}).get('head_sha') == H, (j.get('gate') or {}).get('result'))"
e2e_expect_line "rows 23 sync True pass"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-V9b
if mk_run MK-V9b; then
_flow_test_begin "factory next: the gate state counts the ledger's stored lists and reads no marker list (MK-V9b)"
# Source: plan W4-1 MK-V9b; design-step F-14 (in every state but review,
# ledger_passes counts the stored lists of latest_pair's entries and makes
# no GitHub read).
mk_eng mk-v9b-no-read "MK-V9 with the world's reviews list and PR comments list failing for PR 12 -> row 23 still, and no marker list read in the gh call log" gate "d['gate'] = None"
fe_world_knob reviews_list_fails '[12]'
fe_world_knob pr_comments_list_fails '[12]'
mk_epy "led(1, ent('review', 1, 1, findings=['F1'], route=rte('medium')), ent('resolution', 1, 2, resolved=['F1']))
print(json.dumps({'gate': gaterec(1, hits=('ci',), write=False)}), file=open(os.path.join(os.environ['E2E_DIR'], 'gate.json'), 'w'))"
mk_stored issue-7-j1-gate-1 "$(cat "$E2E_DIR/gate.json")"
mk_next
mk_epy "print('rows', rows(), job()['state'])"
e2e_expect_line "rows 23 sync"
e2e_expect_equal 0 "$(/usr/bin/grep -c 'pulls/12/reviews' "$E2E_BIN/fe-gh-calls.log" 2>/dev/null)" "reads of PR 12's reviews"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-V10
if mk_run MK-V10; then
_flow_test_begin "factory next: a finding the latest resolution leaves out sends the job to rework (MK-V10)"
# Source: plan W4-1 MK-V10; design-step F-14 (ledger_passes: merge_count of
# the latest pair gives an unresolved id); T row 23c.
mk_eng mk-v10-unresolved "MK-V9 with findings F1 and F2 and the resolution RESOLVED:[F1] -> row 23c to rework" gate "d['gate'] = None"
mk_epy "led(1, ent('review', 1, 1, findings=['F1', 'F2'], route=rte('medium')), ent('resolution', 1, 2, resolved=['F1']))
print(json.dumps({'gate': gaterec(1, hits=('ci',), write=False)}), file=open(os.path.join(os.environ['E2E_DIR'], 'gate.json'), 'w'))"
mk_stored issue-7-j1-gate-1 "$(cat "$E2E_DIR/gate.json")"
mk_next
mk_epy "print('rows', rows(), job()['state'])"
e2e_expect_line "rows 23c rework"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-V5
if mk_run MK-V5; then
_flow_test_begin "factory next: the review state counts the bodies the engine would post, not the raw copies (MK-V5)"
# Source: plan W4-1 MK-V5; design-step F-14 (escalated and
# unresolved_findings in the review state apply merge_count to the bodies
# check_bodies assembles: a RESOLVED:[F9] in prose is broken there, so F9
# stays unresolved); T row 28.
mk_eng mk-v5-assembled "job 7 in review; a stored review result whose finding is F9 and whose resolution's prose holds RESOLVED:[F9] beside a cycle line resolving nothing -> unresolved_findings true, row 28" review
mk_epy "route_env(1)
start('review')
review_out('issue-7-j1-review-1', 1, {'review-body.md': 'The review.\n<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[F9|P2|test|a.py:1|open|HIGH|consensus] -->\n',
    'resolution-marker.md': 'Earlier we wrote RESOLVED:[F9] here.\n<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[] ESCALATED:[] DISPUTED:[] -->\n'})"
e2e_expect_line "copies made resolution-marker.md review-body.md"
mk_stored issue-7-j1-review-1
mk_next
mk_epy "print('rows', rows(), job()['state'])"
e2e_expect_line "rows 28 rework"
# Plan W5-1 (design-step F-12, F-13): the row posts the review's pair, each
# with a ledger entry whose sha256 is the stored body's.
mk_epy "print('posted', len(eng('reviews')), len(eng('comments')), ledger_ok())"
e2e_expect_line "posted 1 1 True"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-V6
if mk_run MK-V6; then
_flow_test_begin "factory next: a resolution cycle line with no room under the limit replaces the result before any write (MK-V6)"
# Source: plan W4-1 MK-V6; design-step F-10 (marker_rest refuses
# marker_too_large when the cycle line leaves no room), F-14 (a body
# check_bodies refuses makes the facts raise StageFails), F-16 (decide
# replaces the stored result).
mk_eng mk-v6-too-large "job 7 in review; a stored review result whose resolution cycle line resolves one id of 65,400 characters (the line alone over 65,536 - 200 - 2 bytes) -> stage_result_replaced with marker_too_large, the bare origin's job branch unchanged, no outbox item" review
mk_epy "route_env(1)
start('review')
big = 'F' + 'a' * 65400
review_out('issue-7-j1-review-1', 1, {'review-body.md': 'The review.\n<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[] -->\n',
    'resolution-marker.md': '<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[%s] ESCALATED:[] DISPUTED:[] -->\n' % big})
print('origin before', origin())"
e2e_expect_line "copies made resolution-marker.md review-body.md"
e2e_expect_line "origin before absent"
mk_stored issue-7-j1-review-1
mk_next
e2e_expect_equal 0 "$E2E_RC" "the pass's exit status ($E2E_ERR)"
mk_epy "print('replaced', [d.get('detail') for d in ev('stage_result_replaced')], rows(), job()['state'], origin(), outbox())
print('pending', [p for p in pending() if p.endswith('stage_failed.json')] != [])"
e2e_expect_line "replaced ['marker_too_large'] none review absent []"
e2e_expect_line "pending True"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-V7
if mk_run MK-V7; then
_flow_test_begin "factory next: a clean review at a head no gate ran at takes row 27g, not a wait (MK-V7)"
# Source: plan W4-1 MK-V7; design-step F-14 (c) (no gate record at H makes
# (c) false, not an error) and its Consequences paragraph (row 29, 44r,
# then a clean review takes row 27g and then the gate); T row 27g.
mk_eng mk-v7-no-record "job 7 in review at H (row 29 pushed, then row 44r), no gate record at H; route.env the heaviest route (no_gate_record); a stored clean review result with no head move -> row 27g to gate" review
mk_epy "route_env(1, 'high', 2, True, True, basis='no_gate_record')
start('review')
review_out('issue-7-j1-review-1', 1, {'review-body.md': 'The review.\n<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[] -->\n',
    'resolution-marker.md': '<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[] ESCALATED:[] DISPUTED:[] -->\n'})"
e2e_expect_line "copies made resolution-marker.md review-body.md"
mk_stored issue-7-j1-review-1
mk_next
mk_epy "print('rows', rows(), job()['state'], pending())"
e2e_expect_line "rows 27g gate []"
# Plan W5-1 (design-step F-12, F-13): the row posts the review's pair, each
# with a ledger entry whose sha256 is the stored body's.
mk_epy "print('posted', len(eng('reviews')), len(eng('comments')), ledger_ok())"
e2e_expect_line "posted 1 1 True"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-V11
if mk_run MK-V11; then
_flow_test_begin "factory next: the route check reads the gate record of the highest round at H (MK-V11)"
# Source: plan W4-1 MK-V11; design-step F-14 (c) (in the review state the
# gate record at H is J/round-<k>/gate-<H>.json of the highest round k that
# holds one, never job.gate); F-05 (an auth hit gives SECURITY_RUNS=2); T
# rows 27 and 27g.
mk_eng mk-v11-highest-round "job 7 in review, round 1, job.gate the round-0 record; H gated in round 0 (ci hit, medium) and in round 1 (ci and auth hit, medium with two security runs); route.env SECURITY_RUNS=1 medium; a stored clean review result with no head move -> ledger_passes false, row 27g, not 27" review
mk_epy "gaterec(0, hits=('ci',))
gaterec(1, hits=('ci', 'auth'))
j = job(); j['gate'] = {'head_sha': H, 'base_sha': B, 'round': 0, 'result': 'pass', 'record': os.path.join(J, 'round-0', 'gate-%s.json' % H)}
json.dump(j, open(os.path.join(J, 'job.json'), 'w'), indent=1)
route_env(1, 'medium', 1)
start('review')
review_out('issue-7-j1-review-1', 1, {'review-body.md': 'The review.\n<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[] -->\n',
    'resolution-marker.md': '<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[] ESCALATED:[] DISPUTED:[] -->\n'})"
e2e_expect_line "gate record round-0 written"
e2e_expect_line "gate record round-1 written"
e2e_expect_line "copies made resolution-marker.md review-body.md"
mk_stored issue-7-j1-review-1
mk_next
mk_epy "print('rows', rows(), job()['state'])"
e2e_expect_line "rows 27g gate"
# Plan W5-1 (design-step F-12, F-13): the row posts the review's pair, each
# with a ledger entry whose sha256 is the stored body's.
mk_epy "print('posted', len(eng('reviews')), len(eng('comments')), ledger_ok())"
e2e_expect_line "posted 1 1 True"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-V3
if mk_run MK-V3; then
_flow_test_begin "factory next: an escalated review that changed an approved spec needs a new approval after feedback (MK-V3)"
# Source: plan W4-1 MK-V3; design-step F-18 (rows 29 and 29r keep winning
# over 20b; after row 29 the existing spec_rehash_after_stage step keeps the
# approved hash, so the next rework result reads
# spec_change_needs_approval true and takes row 20b); T rows 29, 45, 20b.
# spec_change_needs_approval true is given as witness.py's seed_1d gives it:
# job.spec_hash 0*64 against the clone's journal-less HEAD, spec risk high.
mk_eng mk-v3-escalated-spec "job 7 in review with an approved spec_hash that differs from the clone's HEAD (spec risk high); a stored review result escalating F1 -> row 29 to needs_human with spec_changed_unapproved set; a person_feedback -> row 45 to rework; a stored rework result -> row 20b" review "d['spec_hash'] = '0' * 64
d['spec_risk'] = {'intake': 'high', 'check': 'high', 'effective': 'high'}"
mk_epy "route_env(1, 'high', 2, True, True, basis='no_gate_record')
start('review')
review_out('issue-7-j1-review-1', 1, {'review-body.md': 'The review.\n<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[F1|P2|test|a.py:1|open|HIGH|consensus] -->\n',
    'resolution-marker.md': '<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[] ESCALATED:[F1] DISPUTED:[] -->\n'})"
e2e_expect_line "copies made resolution-marker.md review-body.md"
mk_seam '.unbuilt = {"*": {"resolve_repeat_blocked": false}}'
mk_stored issue-7-j1-review-1
mk_next
mk_epy "j = job(); print('after 1', rows(), j['state'], j.get('spec_changed_unapproved'))"
e2e_expect_line "after 1 29 needs_human True"
jq -n '{event: "person_feedback", args: {text: "please fix F1"}, channel: "terminal",
  caller: {pid: 4242, start: "Mon Nov 16 00:00:00 2026", ancestry: [4242, 1]},
  facts: {unvouched_session_action: false}, raised_at: "2026-11-16T00:00:00Z"}' > "$MK_J/pending/00000000000000000002-person_feedback.json"
mk_next
mk_epy "print('after 2', rows(), job()['state'])"
e2e_expect_line "after 2 29 45 rework"
# Plan W5-1: row 20b from rework now posts the rework's resolution marker,
# so the rework's resolution.md has its engine copy; its cycle is 2, the
# resolutions the ledger holds (the review's one) plus one (F-06).
mk_epy "rework_result(cycle=2)"
e2e_expect_line "copies made resolution.md"
mk_stored issue-7-j1-rework-1 '{}' 3
mk_next
mk_epy "print('after 3', rows(), job()['state'])"
e2e_expect_line "after 3 29 45 20b needs_spec_approval"
# Plan W5-1 (design-step F-12, F-13): row 29 posted the review's pair and
# row 20b the rework's resolution marker, each with its ledger entry.
mk_epy "print('posted', len(eng('reviews')), len(eng('comments')), [(e['kind'], e['stage']) for e in ledger()], ledger_ok())"
e2e_expect_line "posted 1 2 [('review', 'review'), ('resolution', 'review'), ('resolution', 'rework')] True"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-S5
if mk_run MK-S5; then
_flow_test_begin "factory next: a failed marker list read fails a stored sync result, which row 39 counts (MK-S5)"
# Source: plan W4-1 MK-S5; design-step F-16 (in the sync state a
# MarkerReadFailed raises StageFails marker_read_failed, decide replaces the
# stored result, rows 39 and 43a count it; never disagreement); criterion 8.
mk_eng mk-s5-sync-read "job 7 in sync, job.gate null; a stored sync result; the seam gives the 1g facts false; the world's PR comments list fails for PR 12 -> stage_result_replaced with marker_read_failed; the next pass row 39 counts one attempt; no marker_disagreement" sync "d['gate'] = None"
fe_world_knob pr_comments_list_fails '[12]'
mk_seam '.unbuilt = {"*": {"base_moved": false, "conflict_protected": false, "merge_conflict": false}}'
mk_stored issue-7-j1-sync-1
mk_next
e2e_expect_equal 0 "$E2E_RC" "pass 1's exit status ($E2E_ERR)"
mk_epy "print('pass 1', [d.get('detail', '').split(' ')[0] for d in ev('stage_result_replaced')], rows(), job()['state'], job()['attempt'])"
e2e_expect_line "pass 1 ['marker_read_failed'] none sync 0"
mk_next
mk_epy "print('pass 2', rows(), job()['state'], job()['attempt'], 'marker_disagreement' in open(os.path.join(J, 'events.jsonl')).read())"
e2e_expect_line "pass 2 39 sync 1 False"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-S8
if mk_run MK-S8; then
_flow_test_begin "factory next: a trust block that cannot be read fails a stored sync result (MK-S8)"
# Source: plan W4-1 MK-S8; design-step F-15 (trust_block_unreadable when a
# marker is missing) and F-16 (a failed trust block in sync raises
# StageFails marker_read_failed <why>).
mk_eng mk-s8-sync-trust "MK-S5 with the world's lists readable and the engine's install a plugin copy whose merge.md has no # MARKERTRUST_GATE_END -> stage_result_replaced with marker_read_failed naming trust_block_unreadable" sync "d['gate'] = None"
e2e_plugin_copy commands/merge.md "$(awk '$0 != "# MARKERTRUST_GATE_END"' "$E2E_PLUGIN_DIR/commands/merge.md")"
mk_seam '.unbuilt = {"*": {"base_moved": false, "conflict_protected": false, "merge_conflict": false}}'
mk_stored issue-7-j1-sync-1
mk_next
e2e_expect_equal 0 "$E2E_RC" "the pass's exit status ($E2E_ERR)"
mk_epy "print('replaced', [d.get('detail', '') for d in ev('stage_result_replaced')], rows(), job()['state'])"
e2e_expect_out "replaced ['marker_read_failed trust_block_unreadable"
e2e_expect_out "none sync"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-S5b
if mk_run MK-S5b; then
_flow_test_begin "factory next: a trust block cut by the pass's budget waits, it does not fail the sync result (MK-S5b)"
# Source: plan W4-1 MK-S5b; design-step F-15 (Pass.trust passes the pass's
# own deadline; a run killed at a limit the deadline set is TrustSkipped, a
# budget skip) and F-16 (a phase-B fact raises FactFailed on it, no attempt
# counted). Bound: the right build's block is killed at about the budget
# less 2 s (inferred), so the pass ends under 15 s, while a fixed 30 s limit
# ends it after about 30 s.
mk_eng mk-s5b-budget "job 7 in sync, a stored sync result, the lists readable, no job in ready, nextBudgetSeconds 12, the engine's install a copy whose merge.md trust block starts with sleep 40 -> the pass ends under 15 s, no stage_result_replaced and no marker_read_failed line, the result still pending, attempt unchanged; pass 2 with a whole install -> row 32b as the control" sync "d['gate'] = None"
mk_user '.flow.factory.nextBudgetSeconds = 12'
mk_plugin_block_line "sleep 40"
mk_seam '.unbuilt = {"*": {"base_moved": false, "conflict_protected": false, "merge_conflict": false}}'
mk_stored issue-7-j1-sync-1
MK_T0=$SECONDS
mk_next
MK_DT=$((SECONDS - MK_T0))
e2e_expect_equal yes "$([ "$MK_DT" -lt 15 ] && echo yes || echo "no ($MK_DT s)")" "pass 1 ended under 15 s"
mk_epy "print('pass 1', count('stage_result_replaced'), count('marker_read_failed'), rows(), job()['attempt'], pending())"
e2e_expect_line "pass 1 0 0 none 0 ['00000000000000000001-stage_succeeded.json']"
e2e_plugin_copy commands/merge.md "$(cat "$E2E_PLUGIN_DIR/commands/merge.md")"
mk_next
mk_epy "print('pass 2', rows(), job()['state'])"
e2e_expect_line "pass 2 32b gate"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-S6
if mk_run MK-S6; then
_flow_test_begin "factory next: a held sync result whose replay meets a failed marker read is failed as held (MK-S6)"
# Source: plan W4-1 MK-S6; design-step F-16 (when self.replaying, decide
# calls stage_fails' replay branch: held_stage_failed, next.py
# held_stage_failed); T rows 40 and 41.
mk_eng mk-s6-held "job 7 parked in waiting_operator from sync (row 40 held its stored sync result and a comment intent); the seam gives pending_undo_ready and the 1g facts false; the world's PR comments list fails; a person_confirm -> row 41 posts the held comment, the replay's marker read fails -> stage_result_replaced from held <intent>, a pending stage_failed naming the held intent" waiting_operator "d['resume_state'] = 'sync'; d['reason'] = 'write_confirm'; d['gate'] = None"
mk_user '.tiers.issueUpdate = "confirm"'
mk_stored issue-7-j1-sync-1
rm -f "$MK_J/pending/00000000000000000001-stage_succeeded.json"
mk_epy "import _flow_factory_github as G
with jobs.job_lock(P, 7, timeout=5):
    j = jobs.read_job(P, 7)
    argv = G.literal_comment('flow-e2e/scratch', 7)
    iid = G.record_job_intent(P, j, '40', 'comment', argv, 'A notice before the ready mark.', ['issueUpdate'], True,
                              state='waiting_operator', repo='flow-e2e/scratch')
    j['pending_intent'] = {'id': iid, 'kind': 'comment', 'key': ['issueUpdate']}
    j['held_result'] = {'event': 'stage_succeeded', 'args': {'directive': 'issue-7-j1-sync-1'}, 'channel': 'launcher',
                        'caller': {'pid': 4242, 'start': 'Mon Nov 16 00:00:00 2026', 'ancestry': [4242, 1]}, 'facts': {}}
    jobs.write_job(P, j)
print('intent=' + iid)
open(os.path.join(os.environ['E2E_DIR'], 'intent'), 'w').write(iid)"
MK_I=$(cat "$E2E_DIR/intent")
fe_world_knob pr_comments_list_fails '[12]'
mk_seam '.unbuilt = {"*": {"pending_undo_ready": false, "base_moved": false, "conflict_protected": false, "merge_conflict": false}}'
jq -n --arg i "$MK_I" '{event: "person_confirm", args: {intent: $i}, channel: "terminal",
  caller: {pid: 4242, start: "Mon Nov 16 00:00:00 2026", ancestry: [4242, 1]},
  facts: {unvouched_session_action: false}, raised_at: "2026-11-16T00:00:00Z"}' > "$MK_J/pending/00000000000000000009-person_confirm.json"
mk_next
e2e_expect_equal 0 "$E2E_RC" "the pass's exit status ($E2E_ERR)"
mk_epy "print('replaced', [(d.get('from'), d.get('detail', '').split(' ')[0]) for d in ev('stage_result_replaced')] == [('held $MK_I', 'marker_read_failed')])
print('held failure', [json.load(open(os.path.join(J, 'pending', p)))['args'].get('held') for p in pending() if p.endswith('stage_failed.json')] == ['$MK_I'])
print('rows', rows(), job()['state'], job().get('held_result'))"
e2e_expect_line "replaced True"
e2e_expect_line "held failure True"
e2e_expect_line "rows 41 sync None"
fe_art_state 7
fi

# ---------------------------------------------------------------- ready
# mk_ready <scenario> <description> [pair] — mk_eng with job 7 in ready and
# the ready-sync setup (fe_ready_sync 7 12 H [pair]); the seam gives the 1g
# facts of (ready, github_change) false.
mk_ready() {
  mk_eng "$1" "$2" ready
  fe_ready_sync 7 12 "$MK_H" ${3:-}
  MK_EVREADS=0
}
# mk_sync_checks <pass label> <decided: yes|no> — after a pass under the
# ready-sync setup: the gh call log gained a read of issue 7's events in
# this pass (the issue sync ran), and sync_seen is null after a pass whose
# decision failed and set after one that decided.
mk_sync_checks() {
  local now
  now=$(/usr/bin/grep -c 'repos/flow-e2e/scratch/issues/7/events' "$E2E_BIN/fe-gh-calls.log" 2>/dev/null)
  e2e_expect_equal yes "$([ "${now:-0}" -gt "${MK_EVREADS:-0}" ] && echo yes || echo no)" "$1: an issue events read in the pass"
  MK_EVREADS=${now:-0}
  if [ "$2" = yes ]; then
    e2e_expect_equal set "$(jq -r 'if .sync_seen == null then "null" else "set" end' "$MK_J/job.json")" "$1: sync_seen"
  else
    e2e_expect_equal null "$(jq -r 'if .sync_seen == null then "null" else "set" end' "$MK_J/job.json")" "$1: sync_seen"
  fi
}
# mk_mrf_count — the MARKER_READ_FAILED status lines for job 7 in the last
# pass's output.
mk_mrf_count() { printf '%s\n' "$E2E_OUT" | /usr/bin/grep -c 'MARKER_READ_FAILED job=issue-7-j1 '; }

# ---------------------------------------------------------------- MK-S8b
if mk_run MK-S8b; then
_flow_test_begin "factory next: a trust block failure in ready waits with one marker_read_failed line, then recovers (MK-S8b)"
# Source: plan W4-1 MK-S8b; design-step F-16 (in ready a failed trust block
# raises FactFailed, the event waits, MARKER_READ_FAILED with the first
# failure's since; never disagreement) and F-24 (marker_read_ok only when
# both the lists and the trust block worked).
mk_ready mk-s8b-ready-trust "job 7 in ready under the ready-sync setup, the lists readable, the engine's install a copy whose merge.md has no # MARKERTRUST_GATE_END; passes 1 and 2 -> the event kept, one MARKER_READ_FAILED line each with pass 1's since, one marker_read_failed line, no marker_read_ok, still ready; pass 3 with a whole install -> one marker_read_ok line, no MARKER_READ_FAILED, and status prints none"
mk_seam '.unbuilt = {"*": {"ready_mark_missing": false, "trusted_changes_requested": false}}'
e2e_plugin_copy commands/merge.md "$(awk '$0 != "# MARKERTRUST_GATE_END"' "$E2E_PLUGIN_DIR/commands/merge.md")"
mk_next
e2e_expect_equal 0 "$E2E_RC" "pass 1's exit status"
e2e_expect_no_err "Traceback"
e2e_expect_equal 1 "$(mk_mrf_count)" "pass 1: MARKER_READ_FAILED lines"
MK_T1=$(jq -r 'select(.type == "marker_read_failed") | .since' "$MK_J/events.jsonl" 2>/dev/null | head -n 1)
fe_mask_text "$MK_T1" "<t1>"
e2e_expect_out "MARKER_READ_FAILED job=issue-7-j1 since=$MK_T1 why=trust_block_unreadable"
mk_sync_checks "pass 1" no
mk_next
e2e_expect_equal 0 "$E2E_RC" "pass 2's exit status"
e2e_expect_equal 1 "$(mk_mrf_count)" "pass 2: MARKER_READ_FAILED lines"
e2e_expect_out "MARKER_READ_FAILED job=issue-7-j1 since=$MK_T1 why=trust_block_unreadable"
mk_sync_checks "pass 2" no
mk_epy "print('after 2', count('marker_read_failed'), count('marker_read_ok'), job()['state'], rows())"
e2e_expect_line "after 2 1 0 ready none"
e2e_plugin_copy commands/merge.md "$(cat "$E2E_PLUGIN_DIR/commands/merge.md")"
mk_next
e2e_expect_equal 0 "$(mk_mrf_count)" "pass 3: MARKER_READ_FAILED lines"
mk_sync_checks "pass 3" yes
mk_epy "print('after 3', count('marker_read_failed'), count('marker_read_ok'), job()['state'], rows())"
e2e_expect_line "after 3 1 1 ready none"
e2e_run_bin bin/flow-factory.sh status
e2e_expect_no_out "MARKER_READ_FAILED"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-S10
if mk_run MK-S10; then
_flow_test_begin "factory next: a lasting list failure in ready keeps one line and its first since, then recovers to agreement (MK-S10)"
# Source: plan W4-1 MK-S10; design-step F-16 (the first failure's since; one
# marker_read_failed line however long the wait; each pass prints one
# MARKER_READ_FAILED line; read_state's whole-file rule for a job with no
# transition into ready) and F-24 (marker_read_ok on recovery). Pass 2
# fails for another reason as well (a trust block that cannot be read, which
# Pass.trust meets before the lists), so the fact's line (this failure's
# why) and the line from the stored marker_read_failed line (pass 1's why)
# differ: a pass that printed both would show two lines, which Pass.status
# would otherwise fold into one.
mk_ready mk-s10-ready-list "job 7 in ready under the ready-sync setup (no pair: no marker, no ledger), the world's reviews list failing for PR 12; read_state before pass 1 -> None; passes 1 and 2 (pass 2 also with merge.md's trust block cut, no # MARKERTRUST_GATE_END) -> one MARKER_READ_FAILED line each with pass 1's since (pass 2's naming trust_block_unreadable), one marker_read_failed line, read_state after pass 1 that line; pass 3 with the list back -> nomove, sync_seen set, one marker_read_ok line, no MARKER_READ_FAILED"
mk_seam '.unbuilt = {"*": {"ready_mark_missing": false, "trusted_changes_requested": false}}'
fe_world_knob reviews_list_fails '[12]'
mk_epy "import _flow_factory_markers as FM
print('read_state before', FM.marker_read_state(lines()))"
e2e_expect_line "read_state before None"
mk_next
e2e_expect_equal 1 "$(mk_mrf_count)" "pass 1: MARKER_READ_FAILED lines"
MK_T1=$(jq -r 'select(.type == "marker_read_failed") | .since' "$MK_J/events.jsonl" 2>/dev/null | head -n 1)
fe_mask_text "$MK_T1" "<t1>"
e2e_expect_out "MARKER_READ_FAILED job=issue-7-j1 since=$MK_T1 why="
mk_sync_checks "pass 1" no
mk_epy "import _flow_factory_markers as FM
s = FM.marker_read_state(lines())
print('read_state after 1', s.get('type'), s.get('since') == '$MK_T1')"
e2e_expect_line "read_state after 1 marker_read_failed True"
e2e_plugin_copy commands/merge.md "$(awk '$0 != "# MARKERTRUST_GATE_END"' "$E2E_PLUGIN_DIR/commands/merge.md")"
mk_next
e2e_expect_equal 1 "$(mk_mrf_count)" "pass 2: MARKER_READ_FAILED lines"
e2e_expect_out "MARKER_READ_FAILED job=issue-7-j1 since=$MK_T1 why=trust_block_unreadable"
mk_sync_checks "pass 2" no
mk_epy "print('after 2', count('marker_read_failed'), sorted(set(d['since'] for d in ev('marker_read_failed'))) == ['$MK_T1'])"
e2e_expect_line "after 2 1 True"
fe_world_knob reviews_list_fails '[]'
e2e_plugin_copy commands/merge.md "$(cat "$E2E_PLUGIN_DIR/commands/merge.md")"
mk_next
e2e_expect_equal 0 "$(mk_mrf_count)" "pass 3: MARKER_READ_FAILED lines"
mk_sync_checks "pass 3" yes
mk_epy "print('after 3', count('marker_read_failed'), count('marker_read_ok'), job()['state'], rows())"
e2e_expect_line "after 3 1 1 ready none"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-S10b
if mk_run MK-S10b; then
_flow_test_begin "factory next: a job back in ready starts its stay with no read line and a new since (MK-S10b)"
# Source: plan W4-1 MK-S10b; design-step F-16 (the latest marker read line
# is counted only after the job's last transition into ready).
mk_ready mk-s10b-new-stay "job 7 in ready whose events hold a marker_read_failed line (since t0), a transition ready -> rework and a later transition into ready; the reviews list failing; one pass -> a new marker_read_failed line whose since is this pass's time, and the printed MARKER_READ_FAILED carries it, not t0"
mk_seam '.unbuilt = {"*": {"ready_mark_missing": false, "trusted_changes_requested": false}}'
fe_world_knob reviews_list_fails '[12]'
{ printf '%s\n' '{"type": "marker_read_failed", "job": "issue-7-j1", "why": "list_failed", "since": "2026-11-16T00:00:00Z", "time": "2026-11-16T00:00:00Z", "pass": null}'
  printf '%s\n' '{"type": "transition", "job": "issue-7-j1", "row": "45r", "from": "ready", "to": "rework", "time": "2026-11-16T00:01:00Z", "pass": null}'
  printf '%s\n' '{"type": "transition", "job": "issue-7-j1", "row": "27", "from": "review", "to": "ready", "time": "2026-11-16T00:02:00Z", "pass": null}'
} > "$MK_J/events.jsonl"
mk_next
MK_PASS_OUT=$E2E_OUT
mk_epy "s = [d['since'] for d in ev('marker_read_failed')]
print('lines', len(s), s[0] == '2026-11-16T00:00:00Z', s[-1] != '2026-11-16T00:00:00Z')
open(os.path.join(os.environ['E2E_DIR'], 'since'), 'w').write(s[-1])"
e2e_expect_line "lines 2 True True"
MK_T1=$(cat "$E2E_DIR/since")
fe_mask_text "$MK_T1" "<t1>"
e2e_expect_equal 1 "$(printf '%s\n' "$MK_PASS_OUT" | /usr/bin/grep -c "MARKER_READ_FAILED job=issue-7-j1 since=$MK_T1 why=")" "the pass's MARKER_READ_FAILED line with this stay's since"
e2e_expect_equal 0 "$(printf '%s\n' "$MK_PASS_OUT" | /usr/bin/grep -c "since=2026-11-16T00:00:00Z")" "lines naming the earlier stay's since"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-S10c
if mk_run MK-S10c; then
_flow_test_begin "factory next: a pass that raises no event still prints the waiting job's MARKER_READ_FAILED line (MK-S10c)"
# Source: plan W4-1 MK-S10c; design-step F-16 (JobPass.events prints the line
# from the job's latest marker read line on every pass on which the fact
# did not print it; Q6 "on each pass").
mk_eng mk-s10c-no-event "job 7 in ready with one marker_read_failed line (since t0, why list_failed) and no transition line, empty pending_changes, last_sync_at now so no sync is due -> one pass raises no github_change, prints exactly one MARKER_READ_FAILED job=issue-7-j1 since=t0 why=list_failed line, appends no read line" ready
mk_seam '.unbuilt = {"*": {"ready_mark_missing": false, "trusted_changes_requested": false}}'
mk_user 'del(.flow.factory.syncIntervalSeconds)'
printf '%s\n' '{"type": "marker_read_failed", "job": "issue-7-j1", "why": "list_failed", "since": "2026-11-16T00:00:00Z", "time": "2026-11-16T00:00:00Z", "pass": null}' > "$MK_J/events.jsonl"
jq --arg t "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '.last_sync_at = $t' "$MK_F/state.json" > "$MK_F/state.json.t" && mv "$MK_F/state.json.t" "$MK_F/state.json"
mk_next
e2e_expect_equal 1 "$(mk_mrf_count)" "MARKER_READ_FAILED lines"
e2e_expect_out "MARKER_READ_FAILED job=issue-7-j1 since=2026-11-16T00:00:00Z why=list_failed"
mk_epy "print('after', count('marker_read_failed'), count('marker_read_ok'), rows(), job()['state'])"
e2e_expect_line "after 1 0 none ready"
e2e_expect_equal 0 "$(/usr/bin/grep -c 'pulls/12/reviews' "$E2E_BIN/fe-gh-calls.log" 2>/dev/null)" "marker list reads"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-T10
if mk_run MK-T10; then
_flow_test_begin "factory runner: each pass that resolves the trust list logs it, and its file changes only with the answer (MK-T10)"
# Source: plan W4-1 MK-T10; design-step F-15 (Pass.record_trust: the TRUST
# status line and one TRUST_WARN per warning, which the runner appends to
# runner.log; F/trust-resolved.json written only when the answer changes,
# with changed_at; nothing recorded by a pass that resolved nothing).
mk_ready mk-t10-trust-record "job 7 in ready under the ready-sync setup with the pair (agreement holds), pending_changes [e2e_marker_probe], a main-checkout .claude/settings.flow.local.json that does not parse; runner pass 1 -> runner.log one TRUST line naming the engine's install and the user file and a TRUST_WARN WARN: failed to parse line, trust-resolved.json with install, user_settings and changed_at; pass 2 -> a second TRUST line, the file's bytes unchanged; pass 3 with no sync and no pending change -> no TRUST line" pair
mk_seam '.unbuilt = {"*": {"ready_mark_missing": false, "trusted_changes_requested": false}}'
printf '{\n' > "$E2E_REPO/.claude/settings.flow.local.json"
mk_job '.pending_changes = ["e2e_marker_probe"]'
mk_run_once() {
  _fe_py_cmd fe_e "$MK_FIX" run --once --no-merge
  fe_person_terminal x "${FE_CMD[@]}"
}
mk_trust_lines() { /usr/bin/grep -c ' TRUST install=' "$MK_F/runner.log" 2>/dev/null; }
mk_run_once
e2e_expect_equal 0 "$E2E_RC" "pass 1's exit status"
e2e_expect_equal 1 "$(mk_trust_lines)" "pass 1: TRUST lines in runner.log"
MK_INSTALL=$(cd "$E2E_ACTIVE_PLUGIN" && pwd -P)
e2e_expect_equal 1 "$(/usr/bin/grep -c " TRUST install=$MK_INSTALL user_settings=$E2E_HOME/.claude/settings.flow.json source=" "$MK_F/runner.log" 2>/dev/null)" "the TRUST line names the install and the user file"
e2e_expect_equal 1 "$(/usr/bin/grep -c ' TRUST_WARN WARN: failed to parse .*settings.flow.local.json' "$MK_F/runner.log" 2>/dev/null)" "the TRUST_WARN line"
e2e_expect_equal "$MK_INSTALL $E2E_HOME/.claude/settings.flow.json true false" \
  "$(jq -r '"\(.install) \(.user_settings) \(has("changed_at")) \(has("at"))"' "$MK_F/trust-resolved.json" 2>/dev/null)" "trust-resolved.json"
MK_SUM1=$(_e2e_sha256 "$MK_F/trust-resolved.json")
mk_epy "print('after 1', job()['state'], rows())"
e2e_expect_line "after 1 ready none"
mk_run_once
e2e_expect_equal 2 "$(mk_trust_lines)" "pass 2: TRUST lines in runner.log"
e2e_expect_equal "$MK_SUM1" "$(_e2e_sha256 "$MK_F/trust-resolved.json")" "trust-resolved.json's bytes after pass 2"
mk_job '.pending_changes = []'
mk_user 'del(.flow.factory.syncIntervalSeconds)'
jq --arg t "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '.last_sync_at = $t' "$MK_F/state.json" > "$MK_F/state.json.t" && mv "$MK_F/state.json.t" "$MK_F/state.json"
mk_run_once
e2e_expect_equal 2 "$(mk_trust_lines)" "pass 3: TRUST lines in runner.log"
fe_art_state 7
fi

# ---------------------------------------------------------------- the stage's writes
# Plan W5-1 (design-step F-11, F-12, F-13, F-16 row 31b, F-17): the review
# and rework results that reach a posting row, run with stage_writes built.

# mk_fence12 — merge.md's Finding-Ledger fence against the world, for PR 12.
mk_fence12() { e2e_run_fence "$@" "$MERGE_MD" "$MK_LEDGER_FENCE" 12; }
# mk_inline <id> <login> <association> — a top-level inline comment of PR 12
# with that id (the world's next id set first) by login, whose items GitHub
# answers with that association.
mk_inline() {
  _fe_world "mk_inline $1" --argjson i "$1" '.next_id = $i'
  fe_world_inline 12 "$2" "Please look at line $1."
  fe_world_assoc "$2" "$3"
}
# mk_clone_commit <file> — one more commit in the job clone (a review that
# moved the head); its sha in MK_H2, masked <H2>.
mk_clone_commit() {
  _fe_in_scratch sh -c 'cd "$1" && printf "%s\n" "$2" > "$2" && git add "$2" && git commit -q -m "$2"' _ "$MK_C" "$1" \
    || _e2e_result fail "mk_clone_commit: the commit in the clone"
  MK_H2=$(_fe_in_scratch git -C "$MK_C" rev-parse HEAD)
  export MK_H2
  fe_mask_text "$MK_H2" "<H2>"
}
# mk_confirm — a stored person_confirm naming job.pending_intent.id, as the
# person subcommand stores it (MK-S6's form).
MK_SEQ=20
mk_confirm() {
  local i
  i=$(jq -r .pending_intent.id "$MK_J/job.json")
  MK_SEQ=$((MK_SEQ + 1))
  MK_CONFIRMS=$((${MK_CONFIRMS:-0} + 1))
  jq -n --arg i "$i" '{event: "person_confirm", args: {intent: $i}, channel: "terminal",
    caller: {pid: 4242, start: "Mon Nov 16 00:00:00 2026", ancestry: [4242, 1]},
    facts: {unvouched_session_action: false}, raised_at: "2026-11-16T00:00:00Z"}' \
    > "$MK_J/pending/$(printf '%020d' "$MK_SEQ")-person_confirm.json"
}
# mk_drive <passes> [yes|no|never] — up to <passes> next passes: before
# each pass, a job parked in waiting_operator is confirmed unless its
# pending intent is a push and the second argument is not yes (row 41k
# releases those), or the argument is never; it stops after a pass that
# leaves the job out of waiting_operator.
# MK_WALK gains "<state>:<pending intent kind>" after each pass, and
# MK_FIRST_ORIGIN is the bare origin's job branch read after the first pass
# that leaves an engine review on PR 12.
mk_drive() {
  local max="$1" push="${2:-no}" i=0 st k
  while [ "$i" -lt "$max" ]; do
    st=$(jq -r .state "$MK_J/job.json")
    k=$(jq -r '.pending_intent.kind // "none"' "$MK_J/job.json")
    if [ "$i" -gt 0 ] && [ "$st" != waiting_operator ]; then break; fi
    if [ "$push" != never ] && [ "$st" = waiting_operator ] && { [ "$k" != push ] || [ "$push" = yes ]; }; then
      mk_confirm
    fi
    mk_next
    i=$((i + 1))
    MK_WALK="$MK_WALK $(jq -r '"\(.state):\(.pending_intent.kind // "none")"' "$MK_J/job.json")"
    if [ -z "${MK_FIRST_ORIGIN:-}" ] && [ "$(jq '[.reviews["12"][]? | select(.author.login == "flow-e2e-engine")] | length' "$FE_WORLD")" -gt 0 ]; then
      MK_FIRST_ORIGIN=$(_fe_in_scratch git --git-dir="$E2E_DIR/origin.git" rev-parse -q --verify refs/heads/feature/issue-7-x-2 || printf 'absent')
    fi
  done
}
# mk_hold_start <scenario> <description> <state> [job edits] — mk_eng with
# the walk reset and the seam giving pending_undo_ready (rows 41 and 41k)
# false.
mk_hold_start() {
  mk_eng "$1" "$2" "$3" "${4:-}"
  MK_WALK=""; MK_FIRST_ORIGIN=""; MK_CONFIRMS=0
  mk_seam '.unbuilt = {"*": {"pending_undo_ready": false}}'
}
# mk_gh_once <argument text> <knob> <JSON value> — the next gh call whose
# arguments hold the text first sets that world knob, once: a knob that acts
# on the next write (drop-answer-once, answer-status-once) then acts on that
# call alone, not on an earlier write of the same pass.
mk_gh_once() {
  if [ ! -f "$E2E_BIN/gh-stub" ]; then
    mv "$E2E_BIN/gh" "$E2E_BIN/gh-stub"
    cat > "$E2E_BIN/gh" <<'SH'
#!/bin/bash
here=$(cd "$(dirname "$0")" && pwd)
if [ -f "$here/mk-gh-once" ]; then
  pat=$(sed -n 1p "$here/mk-gh-once"); knob=$(sed -n 2p "$here/mk-gh-once"); val=$(sed -n 3p "$here/mk-gh-once")
  case "$*" in
    *"$pat"*)
      rm -f "$here/mk-gh-once"
      jq --arg k "$knob" --argjson v "$val" '.knobs[$k] = $v' "$FE_WORLD" > "$FE_WORLD.mk" && mv "$FE_WORLD.mk" "$FE_WORLD" ;;
  esac
fi
exec "$here/gh-stub" "$@"
SH
    chmod +x "$E2E_BIN/gh"
  fi
  printf '%s\n%s\n%s\n' "$1" "$2" "$3" > "$E2E_BIN/mk-gh-once"
}
MK_RES_LINE1='<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[] ESCALATED:[] DISPUTED:[] -->'
export MK_RES_LINE1

# ---------------------------------------------------------------- MK-W1
if mk_run MK-W1; then
_flow_test_begin "factory next: a clean review at a gated head posts its review and resolution markers and records both (MK-W1)"
# Source: plan W5-1 MK-W1; design-step F-11 (pr_review is a COMMENT review,
# pr_comment a PR conversation comment, each with the engine marker on line
# 1), F-12 (rows 27: the stage's writes), F-13 (the ledger entries, sha256
# of the body GitHub returned, head_end the head pushed, a marker_posted
# line each), F-14 (merge's fence passes on the same world), F-16
# (agreement holds); T row 27. The job's round is 1 (mk_eng), so the
# ledger is J/round-1/ledger.json.
mk_eng mk-w1-clean "job 7 in review, round 1, PR 12, head H gated in round 1 (no category hit), route.env low; a stored clean review result at H -> row 27; one COMMENTED review with the engine marker first and the review cycle line last, one comment ending with the resolution cycle line; two ledger entries naming the world's ids and stored bodies, head_end H; two marker_posted lines; merge's fence LEDGER_GATE_STATE=ok; agreement holds" review
mk_epy "review_result()"
e2e_expect_line "copies made resolution-marker.md review-body.md"
mk_stored issue-7-j1-review-1
mk_next
e2e_expect_equal 0 "$E2E_RC" "the pass's exit status ($E2E_ERR)"
mk_epy "rv, cm = eng('reviews'), eng('comments')
print('rows', rows(), job()['state'])
print('reviews', len(rv), [x['state'] for x in rv], [x['body'].split('\n')[0].startswith('<!-- FLOW_FACTORY job=issue-7-j1 event=issue-7-j1-27-') for x in rv], [x['body'].split('\n')[-1] for x in rv])
print('comments', len(cm), [x['body'].split('\n')[0].startswith('<!-- FLOW_FACTORY job=issue-7-j1 event=issue-7-j1-27-') for x in cm], [x['body'].split('\n')[-1] == os.environ['MK_RES_LINE1'] for x in cm])
L = ledger()
print('ledger', [e['kind'] for e in L], [e['id'] for e in L] == [x['id'] for x in rv + cm], ledger_ok(), [e['head_end'] == job()['head_sha'] for e in L])
print('posted', posted_match())
print('agree', agree12())"
e2e_expect_line "rows 27 sync"
e2e_expect_line "reviews 1 ['COMMENTED'] [True] ['<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[] -->']"
e2e_expect_line "comments 1 [True] [True]"
e2e_expect_line "ledger ['review', 'resolution'] True True [True, True]"
e2e_expect_line "posted (True, ['OWNER', 'OWNER'])"
e2e_expect_line "agree True None None"
mk_fence12
e2e_expect_out "LEDGER_GATE_STATE=ok"
e2e_expect_no_out "FINDING_LEDGER_BLOCK"
mk_fence_read_ok
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-W2
if mk_run MK-W2; then
_flow_test_begin "factory next: a review with a finding posts a pair merge blocks on (MK-W2)"
# Source: plan W5-1 MK-W2; design-step F-14 (merge's count of the posted
# pair); merge.md's fence (FINDING_LEDGER_BLOCK: Unresolved findings);
# T row 28.
mk_eng mk-w2-finding "MK-W1 with finding F1 and a resolution resolving nothing -> row 28; merge's fence on the world blocks on F1 and prints neither the gh-unavailable nor the parse line" review
mk_epy "review_result(rows='$MK_ROW1')"
mk_stored issue-7-j1-review-1
mk_next
mk_epy "print('rows', rows(), job()['state'], len(eng('reviews')), len(eng('comments')), ledger_ok())"
e2e_expect_line "rows 28 rework 1 1 True"
mk_fence12
e2e_expect_out "FINDING_LEDGER_BLOCK: Unresolved findings: F1"
mk_fence_read_ok
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-W3
if mk_run MK-W3; then
_flow_test_begin "factory next: a review that moved the head pushes before it posts, and a replay does not push again (MK-W3)"
# Source: plan W5-1 MK-W3; design-step F-12 step 1 (rows 26-29r push with
# push_job_branch before any post), F-13 (head_end the head the step
# pushed); T row 26.
mk_eng mk-w3-push-first "job 7 in review at H; the review commits H2 on top (head moved); a stored clean review result at H2 -> row 26; the pushed line precedes the first marker_posted line, the bare origin's job branch is H2, and both ledger entries have head_end H2" review
mk_epy "review_result()"
mk_clone_commit c.txt
mk_stored issue-7-j1-review-1
mk_next
mk_epy "t = [d['type'] for d in lines()]
print('rows', rows(), job()['state'])
print('order', 'pushed' in t and 'marker_posted' in t and t.index('pushed') < t.index('marker_posted'), origin() == os.environ['MK_H2'], [e['head_end'] == os.environ['MK_H2'] for e in ledger()])"
e2e_expect_line "rows 26 gate"
e2e_expect_line "order True True [True, True]"
fe_art_state 7

mk_eng mk-w3b-replay "the same with the review POST's answer dropped once -> pass 1 EFFECT_FAILED with the push landed (one pushed line, the branch H2) and the review stored; pass 2 (the replay) pushes nothing more (still one pushed line, the branch unchanged) and the world holds one engine review" review
mk_epy "review_result()"
mk_clone_commit c.txt
mk_stored issue-7-j1-review-1
fe_world_knob drop-answer-once true
mk_next
e2e_expect_out "EFFECT_FAILED job=issue-7-j1 row=26"
mk_epy "print('pass 1', rows(), job()['state'], count('pushed'), origin() == os.environ['MK_H2'], len(eng('reviews')))"
e2e_expect_line "pass 1 none review 1 True 1"
# GitHub now reports the pushed head as the PR's head (the stand-in keeps
# the head it was seeded with), so the sync of pass 2 sees no foreign head.
_fe_world "PR 12 at the pushed head" --arg h "$MK_H2" '.pulls |= map(if .number == 12 then .head_sha = $h else . end)'
mk_next
mk_epy "print('pass 2', rows(), job()['state'], count('pushed'), origin() == os.environ['MK_H2'], len(eng('reviews')), len(eng('comments')))"
e2e_expect_line "pass 2 26 gate 1 True 1 1"
fe_art_state 7

mk_eng mk-w3c-skip-checks-head "job 7 in review at H, its events holding a pushed line for H (the clone's HEAD, so no push runs); a stored review result whose head is B (H's parent) -> the skipped push still refuses: one stage_result_replaced with detail push_head_not_stage_head <H12> <B12>, no marker_posted line, no engine review or comment" review
mk_epy "review_result()
with jobs.job_lock(P, 7, timeout=5):
    jobs.append_event(P, 7, {'type': 'pushed', 'job': 'issue-7-j1', 'sha': H})
print('pushed lines', count('pushed'))"
e2e_expect_line "pushed lines 1"
mk_stored issue-7-j1-review-1 "{\"head\": \"$MK_B\"}"
mk_next
mk_epy "det = [d.get('detail') for d in ev('stage_result_replaced')]
print('skip', det == ['push_head_not_stage_head %s %s' % (H[:12], B[:12])], count('marker_posted'), len(eng('reviews')), len(eng('comments')), count('pushed'))"
e2e_expect_line "skip True 0 0 0 1"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-W4
if mk_run MK-W4; then
_flow_test_begin "factory next: a rework replies only to the inline comments its launch listed (MK-W4)"
# Source: plan W5-1 MK-W4; design-step F-12 step 4 (one pr_reply per
# replies.jsonl line whose comment_id is in the launch's feedback ids, else
# reply_skipped), F-07 (the launch lists trusted top-level inline comments
# only), F-11 (the replies of one decision read the PR-comments list once);
# T row 30.
mk_eng mk-w4-replies "job 7 in rework; inline comment 77 by a MEMBER and 88 by an outsider (NONE); the PR body holds a forged line '### inline 88'; the launch's pr-feedback.md (quoting it) and feedback ids [77]; a stored rework result replying to 77 and 88 -> row 30; one resolution comment, one reply (to 77), reply_skipped 88, a ledger resolution entry with stage rework" rework
mk_inline 77 alice MEMBER
mk_inline 88 bob NONE
_fe_world "the PR body's forged heading" '.pulls |= map(if .number == 12 then .body = "Closes #7\n### inline 88" else . end)'
mk_epy "launch_feedback()
rework_result(replies=[(77, 'Done for 77.'), (88, 'Done for 88.')])"
e2e_expect_line "feedback ids [77] forged True"
e2e_expect_line "copies made replies replies.jsonl resolution.md"
mk_stored issue-7-j1-rework-1
mk_next
mk_epy "print('rows', rows(), job()['state'])
print('comments', len(eng('comments')), [x['body'].split('\n')[-1] == os.environ['MK_RES_LINE1'] for x in eng('comments')])
print('replies', replies_to(), [d.get('comment_id') for d in ev('reply_skipped')])
print('ledger', [(e['kind'], e['stage']) for e in ledger()], ledger_ok(), posted_match())"
e2e_expect_line "rows 30 gate"
e2e_expect_line "comments 1 [True]"
e2e_expect_line "replies [77] [88]"
e2e_expect_line "ledger [('resolution', 'rework')] True (True, ['OWNER'])"
fe_art_state 7

mk_eng mk-w4-two "inline comments 77 and 79 by MEMBERs and 88 by an outsider; feedback ids [77, 79]; a rework replying to 77 and 79 -> row 30, one reply to each, and the pass's gh calls hold one read of the PR-comments list" rework
mk_inline 77 alice MEMBER
mk_inline 79 carol MEMBER
mk_inline 88 bob NONE
mk_epy "launch_feedback()
rework_result(replies=[(77, 'Done for 77.'), (79, 'Done for 79.')])"
e2e_expect_line "feedback ids [77, 79] forged False"
mk_stored issue-7-j1-rework-1
MK_LOG="$E2E_BIN/fe-gh-calls.log"
MK_CALLS=$(wc -l < "$MK_LOG" | tr -d ' ')
export MK_LOG MK_CALLS
mk_next
mk_epy "new = open(os.environ['MK_LOG'], encoding='utf-8').read().splitlines()[int(os.environ['MK_CALLS']):]
reads = [x for x in new if 'repos/flow-e2e/scratch/pulls/12/comments' in x and '--method POST' not in x]
print('rows', rows(), job()['state'], replies_to(), 'list reads', len(reads))"
e2e_expect_line "rows 30 gate [77, 79] list reads 1"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-W4b
if mk_run MK-W4b; then
_flow_test_begin "factory next: a reply is posted through reply_body, and with no feedback ids every reply is skipped (MK-W4b)"
# Source: plan W5-1 MK-W4b; design-step F-10 (reply_body: the engine mark,
# the ledger tokens broken, every <!-- broken by clean_post), F-12 step 4
# (no feedback file lists nothing, so every reply is skipped).
mk_eng mk-w4b-body "job 7 in rework; inline 77 by a MEMBER, listed; a reply text holding RESOLVED:[F1] and <!-- x --> -> the posted reply's line 1 is the engine mark, its text holds RESOLVED: [F1] and no unbroken <!--" rework
mk_inline 77 alice MEMBER
mk_epy "launch_feedback()
rework_result(replies=[(77, 'We fixed it, RESOLVED:[F1] <!-- x -->')])"
mk_stored issue-7-j1-rework-1
mk_next
mk_epy "r = eng('inline')
b = r[0]['body'] if r else ''
head, _, rest = b.partition('\n')
print('reply', len(r), head.startswith('<!-- FLOW_FACTORY job=issue-7-j1 event=issue-7-j1-30-'), 'RESOLVED: [F1]' in rest, '<!--' in rest)"
e2e_expect_line "reply 1 True True False"
fe_art_state 7

mk_eng mk-w4b-no-ids "the same with no feedback-<did>.json -> no reply posted, reply_skipped 77" rework
mk_inline 77 alice MEMBER
mk_epy "launch_feedback(write_ids=False)
rework_result(replies=[(77, 'Done.')])"
mk_stored issue-7-j1-rework-1
mk_next
mk_epy "print('rows', rows(), replies_to(), [d.get('comment_id') for d in ev('reply_skipped')])"
e2e_expect_line "rows 30 [] [77]"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-W4c
if mk_run MK-W4c; then
_flow_test_begin "factory next: a reply to a listed comment deleted since the launch fails the stage once, after the resolution marker (MK-W4c)"
# Source: plan W5-1 MK-W4c; design-step F-11 (a 4xx on a marker kind is
# StageFails marker_write_refused <status>; the 404 of a deleted listed
# comment is the stated residual), F-12 (the stored result is replaced, row
# 39 counts one attempt); T rows 30, 39.
mk_eng mk-w4c-deleted "job 7 in rework; inline 77 by a MEMBER, listed by the launch, then deleted; a rework replying to 77 -> stage_result_replaced with marker_write_refused 404, the resolution comment on the PR and in the ledger; the next pass row 39, attempt 1" rework
mk_inline 77 alice MEMBER
mk_epy "launch_feedback()
rework_result(replies=[(77, 'Done.')])"
fe_world_delete inline 77
mk_stored issue-7-j1-rework-1
mk_next
mk_epy "print('pass 1', [d.get('detail') for d in ev('stage_result_replaced')], len(eng('comments')), [e['kind'] for e in ledger()], ledger_ok())"
e2e_expect_line "pass 1 ['marker_write_refused 404'] 1 ['resolution'] True"
mk_next
mk_epy "print('pass 2', rows(), job()['state'], job()['attempt'])"
e2e_expect_line "pass 2 39 rework 1"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-W10
if mk_run MK-W10; then
_flow_test_begin "factory next: a rework resolution whose cycle line leaves no room fails after the push and before any post (MK-W10)"
# Source: plan W5-1 MK-W10; design-step F-10 (marker_too_large when the
# cycle line leaves no room under 65,536 - 200 - 2), F-12 step 0 (the first
# check of a rework's resolution body, after row 30's push); spec.md
# further row "the size and token checks". Bound: a cycle line of 65,400
# characters is over 65,334 and its file under read_text_out's 65,536
# bytes.
mk_eng mk-w10-too-large "job 7 in rework; a stored rework result whose resolution cycle line is 65,400 characters -> stage_result_replaced with marker_too_large, no PR comment, no reply, no ledger entry; the bare origin's job branch is the result head H (row 30's push landed)" rework
mk_inline 77 alice MEMBER
mk_epy "cyc = '<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[%s] ESCALATED:[] DISPUTED:[] -->'
line = cyc % ('F' + 'a' * (65400 - len(cyc % '') - 1))
print('line', len(line))
launch_feedback()
rework_result(line=line, replies=[(77, 'Done.')])"
e2e_expect_line "line 65400"
mk_stored issue-7-j1-rework-1
mk_next
mk_epy "print('result', [d.get('detail') for d in ev('stage_result_replaced')], len(eng('comments')), replies_to(), ledger(), origin() == H)"
e2e_expect_line "result ['marker_too_large'] 0 [] [] True"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-W8
if mk_run MK-W8; then
_flow_test_begin "factory next: the ledger hashes the body GitHub returned, not the bytes sent (MK-W8)"
# Source: plan W5-1 MK-W8; design-step F-13 (sha256 of the body GitHub
# returned, never the bytes sent), F-11 (a POST answer whose body differs is
# accepted), F-16 (agreement holds); spec.md further row "a post after a
# lost answer" (d).
mk_eng mk-w8-changed "MK-W1 with the world storing and returning the review body one byte changed -> row 27; the stored body differs from the bytes sent; the ledger's review sha256 is the stored body's; agreement holds" review
mk_epy "review_result()"
mk_stored issue-7-j1-review-1
fe_world_knob store-body-changed-once true
mk_next
mk_epy "sent = [p['body'] for p in W().get('posts', []) if p['path'].endswith('/pulls/12/reviews')]
print('rows', rows(), job()['state'])
print('changed', len(sent) == 1 and sent[0] != eng('reviews')[0]['body'], ledger_ok(), agree12())"
e2e_expect_line "rows 27 sync"
e2e_expect_line "changed True True True None None"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-W5
if mk_run MK-W5; then
_flow_test_begin "factory next: a review posted with its answer lost is adopted on the replay, never posted twice (MK-W5)"
# Source: plan W5-1 MK-W5; design-step F-11 (look-first adopts a post of
# the same kind, directive and marker, the replay's intent id being new),
# F-12 (EFFECT_FAILED, the result kept, its lease revoked_holding_result),
# F-06 (MARKER_CYCLE is the ledger's review count plus one); spec.md
# further row "a post after a lost answer" (a).
mk_eng mk-w5-lost "MK-W1 with the review POST's answer dropped once -> pass 1 EFFECT_FAILED, the lease revoked_holding_result; pass 2 row 27, one engine review, one ledger review entry, review_context_text MARKER_CYCLE=2, agreement holds" review
mk_epy "review_result()"
mk_stored issue-7-j1-review-1
fe_world_knob drop-answer-once true
mk_next
e2e_expect_out "EFFECT_FAILED job=issue-7-j1 row=27"
mk_epy "l = json.load(open(os.path.join(J, 'directives', 'issue-7-j1-review-1.lease.json')))
print('pass 1', rows(), len(eng('reviews')), l.get('revoked_holding_result'))"
e2e_expect_line "pass 1 none 1 review"
mk_next
mk_epy "print('pass 2', rows(), job()['state'], len(eng('reviews')), [e['kind'] for e in ledger()], ledger_ok())
print('cycle', 'MARKER_CYCLE=2' in M.review_context_text(P, job()).split('\n'), agree12())"
e2e_expect_line "pass 2 27 sync 1 ['review', 'resolution'] True"
e2e_expect_line "cycle True True None None"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-W6
if mk_run MK-W6; then
_flow_test_begin "factory next: a 422 on the review POST fails the stage once (MK-W6)"
# Source: plan W5-1 MK-W6; design-step F-11 (a 4xx other than 408 and 429
# is StageFails marker_write_refused <status>), F-12 (the stored result is
# replaced; row 39 counts one attempt); T row 39.
mk_eng mk-w6-refused "MK-W1 with the review POST answered 422 once -> stage_result_replaced with marker_write_refused 422, no comment posted; the next pass row 39, attempt 1" review
mk_epy "review_result()"
mk_stored issue-7-j1-review-1
fe_world_knob answer-status-once 422
mk_next
mk_epy "print('pass 1', [d.get('detail') for d in ev('stage_result_replaced')], len(eng('reviews')), len(eng('comments')))"
e2e_expect_line "pass 1 ['marker_write_refused 422'] 0 0"
mk_next
mk_epy "print('pass 2', rows(), job()['state'], job()['attempt'])"
e2e_expect_line "pass 2 39 review 1"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-W7
if mk_run MK-W7; then
_flow_test_begin "factory next: a refused resolution POST leaves the review posted, and the next review's pair is the ledger's latest (MK-W7)"
# Source: plan W5-1 MK-W7; design-step F-12 ("What a refusal of a later
# post leaves"), F-14 (latest_pair: the last entry of each kind).
mk_eng mk-w7-later "MK-W1 with the resolution POST answered 422 once -> stage_result_replaced marker_write_refused 422, the review in the world and the ledger; row 39; then a second stored review result (cycle 2) -> row 27, a new pair the ledger's latest entries name" review
mk_epy "review_result()"
mk_stored issue-7-j1-review-1
mk_gh_once 'issues/12/comments -F' answer-status-once 422
mk_next
mk_epy "print('pass 1', [d.get('detail') for d in ev('stage_result_replaced')], len(eng('reviews')), len(eng('comments')), [e['kind'] for e in ledger()])"
e2e_expect_line "pass 1 ['marker_write_refused 422'] 1 0 ['review']"
mk_next
mk_epy "print('pass 2', rows())"
e2e_expect_line "pass 2 39"
mk_epy "review_result(did='issue-7-j1-review-2', cycle=2)"
mk_stored issue-7-j1-review-2 '{}' 5
mk_next
mk_epy "rv, cm = eng('reviews'), eng('comments')
r, s = M.latest_pair(ledger())
print('pass 3', rows(), len(rv), len(cm), [e['kind'] for e in ledger()], r['id'] == rv[-1]['id'], s['id'] == cm[-1]['id'], r['directive'], ledger_ok())"
e2e_expect_line "pass 3 39 27 2 1 ['review', 'review', 'resolution'] True True issue-7-j1-review-2 True"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-W9
if mk_run MK-W9; then
_flow_test_begin "factory next: a resolution posted with its answer lost is adopted on the replay, and the review is not posted again (MK-W9)"
# Source: plan W5-1 MK-W9; design-step F-12 (the ledger skips what was
# posted, look-first finds a post whose answer was lost), F-11.
mk_eng mk-w9-lost-resolution "MK-W1 with the resolution POST's answer dropped once -> pass 1 EFFECT_FAILED, one review and one comment stored, the ledger's review entry; pass 2 row 27, still one review and one comment, two ledger entries and two marker_posted lines" review
mk_epy "review_result()"
mk_stored issue-7-j1-review-1
mk_gh_once 'issues/12/comments -F' drop-answer-once true
mk_next
e2e_expect_out "EFFECT_FAILED job=issue-7-j1 row=27"
mk_epy "print('pass 1', len(eng('reviews')), len(eng('comments')), [e['kind'] for e in ledger()])"
e2e_expect_line "pass 1 1 1 ['review']"
mk_next
mk_epy "print('pass 2', rows(), job()['state'], len(eng('reviews')), len(eng('comments')), [e['kind'] for e in ledger()], ledger_ok(), posted_match())"
e2e_expect_line "pass 2 27 sync 1 1 ['review', 'resolution'] True (True, ['OWNER', 'OWNER'])"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-W11
if mk_run MK-W11; then
_flow_test_begin "factory next: a replay that finds a ledger entry with no marker_posted line writes the line, and posts nothing (MK-W11)"
# Source: design-step F-13 (each post appends a ledger entry and a
# marker_posted line with every ledger field, so rebuild of a lost ledger
# file keeps the entry; the goal's line at .flow/goals/issue-359.goal.yaml
# 331-334); review finding MK-R1-3 (a stop between the two writes leaves
# the entry alone, and the replay, which skips what the ledger holds, must
# write the missing line, with author_association null, since no answer of
# GitHub is at hand); F-15 (status names the association GitHub gave the
# engine's latest marker: a line with no answer names none, so status
# reads the latest line that has one).
mk_eng mk-w11-review-line-lost "MK-W9's pass 1 (the resolution POST's answer dropped once: the review posted and recorded, EFFECT_FAILED), then the review's marker_posted line removed from events.jsonl (a stop after its ledger entry); pass 2 -> row 27, one engine review in the world, exactly one marker_posted line for the review's intent, holding every ledger field and author_association null; the resolution recorded as MK-W9 records it" review
mk_epy "review_result()"
mk_stored issue-7-j1-review-1
mk_gh_once 'issues/12/comments -F' drop-answer-once true
mk_next
e2e_expect_out "EFFECT_FAILED job=issue-7-j1 row=27"
mk_epy "L = ledger()
print('pass 1', len(eng('reviews')), len(eng('comments')), [e['kind'] for e in L], count('marker_posted'))
keep = [x for x in open(os.path.join(J, 'events.jsonl'), encoding='utf-8').read().splitlines()
        if not (x.strip() and json.loads(x).get('type') == 'marker_posted')]
with open(os.path.join(J, 'events.jsonl'), 'w', encoding='utf-8') as fh:
    fh.write(''.join(x + chr(10) for x in keep))
print('lines left', count('marker_posted'))"
e2e_expect_line "pass 1 1 1 ['review'] 1"
e2e_expect_line "lines left 0"
mk_next
e2e_expect_equal 0 "$E2E_RC" "pass 2's exit status ($E2E_ERR)"
mk_epy "L = ledger()
print('pass 2', rows(), job()['state'], len(eng('reviews')), len(eng('comments')), [e['kind'] for e in L], ledger_ok())
print('review lines', len([d for d in ev('marker_posted') if d.get('intent') == L[0]['intent']]))
print('posted', posted_match())"
e2e_expect_line "pass 2 27 sync 1 1 ['review', 'resolution'] True"
e2e_expect_line "review lines 1"
e2e_expect_line "posted (True, [None, 'OWNER'])"
fe_art_state 7

mk_eng mk-w11b-resolution-line-lost "MK-W9's pass 1, then the resolution's ledger entry written as record_marker writes it (its intent the recorded pr_comment intent, its id the world's comment, sha256 of its body) with no marker_posted line (a stop between the resolution's two writes); pass 2 -> row 27, still one engine review and one comment, one marker_posted line per entry, the resolution's with author_association null; status -> TRUST_ENGINE association=OWNER (the review's line, the latest one that holds an answer) and no marker_trust_engine_untrusted warning" review
mk_epy "review_result()"
mk_stored issue-7-j1-review-1
mk_gh_once 'issues/12/comments -F' drop-answer-once true
mk_next
e2e_expect_out "EFFECT_FAILED job=issue-7-j1 row=27"
mk_epy "import _flow_factory_github as G
recs = G._records(os.path.join(J, 'events.jsonl'))
iid = [i for i, d in recs.items() if d.get('kind') == 'pr_comment']
c = eng('comments')
print('pass 1', len(eng('reviews')), len(c), len(iid), [e['kind'] for e in ledger()])
L = ledger()
L.append({'kind': 'resolution', 'stage': 'review', 'round': 1, 'directive': 'issue-7-j1-review-1', 'intent': iid[0],
          'id': c[0]['id'], 'head_end': H, 'sha256': sha(c[0]['body']), 'cycle': 1, 'findings': [], 'resolved': [],
          'escalated': [], 'disputed': [], 'route': None})
led(1, *L)"
e2e_expect_line "pass 1 1 1 1 ['review']"
e2e_expect_line "ledger round-1 valid True"
mk_next
e2e_expect_equal 0 "$E2E_RC" "pass 2's exit status ($E2E_ERR)"
mk_epy "print('pass 2', rows(), job()['state'], len(eng('reviews')), len(eng('comments')), [e['kind'] for e in ledger()], ledger_ok())
print('posted', posted_match())"
e2e_expect_line "pass 2 27 sync 1 1 ['review', 'resolution'] True"
e2e_expect_line "posted (True, ['OWNER', None])"
e2e_run_bin bin/flow-factory.sh status
e2e_expect_equal 0 "$E2E_RC" "status's exit status ($E2E_ERR)"
e2e_expect_line "TRUST_ENGINE association=OWNER job=issue-7-j1"
e2e_expect_no_out "WARN marker_trust_engine_untrusted"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-L2
if mk_run MK-L2; then
_flow_test_begin "factory next: a new job of the issue reads only its own ledger; the terminal job's rounds go to its archive (MK-L2)"
# Source: design-step F-13 (J/round-<k>/ledger.json holds the markers the
# engine posted for one round of a job), F-06 (MARKER_CYCLE and
# RESOLUTION_CYCLE are the ledger's counts plus one, so a job's first
# cycle is 1), F-14 (latest_pair: the last entry of each kind of the job's
# ledger), F-16 (agreement holds for the job's own pair); plan B4 (a
# terminal job is moved into J/archive/j<seq>/ before the new job is
# written, creation row 1); review finding MK-R1-1 (the round folders,
# J/review, J/in-copies, J/stage-start-head and J/answers.json are the
# job's own, so they go with it). The
# ids and the round are the scenario's own.
mk_eng mk-l2-second-job "job issue-7-j1 in review in round 2 posts its pair at H (row 27, J/round-2/ledger.json), is then cancelled, and the issue is labelled again at 2026-11-17 by write access; one pass creates issue-7-j2 -> J/round-2, J/review, J/in-copies, J/stage-start-head and J/answers.json are gone from J and j1's are under J/archive/j1/ (round-2 holding j1's two entries); j2, put in review in round 0 on j1's clone and PR, has review_context_text MARKER_CYCLE=1 and RESOLUTION_CYCLE=1; its stored clean review posts its own pair (row 27, J/round-0/ledger.json); latest_pair of j2's ledger names j2's directive and the world's newest engine review and comment, and agreement holds" review "d['round'] = 2"
mk_epy "review_result()"
mk_stored issue-7-j1-review-1
mk_next
e2e_expect_equal 0 "$E2E_RC" "j1's pass's exit status ($E2E_ERR)"
mk_epy "print('j1', rows(), job()['state'], [(e['kind'], e['round']) for e in ledger(2)])"
e2e_expect_line "j1 27 sync [('review', 2), ('resolution', 2)]"
mk_job '.state = "cancelled" | .directive = null | .holds_slot = false'
# j1's stage start and its person's answer to j1's needs-info NI-1, as
# write_stage_start and the answer command leave them (finding: neither is
# keyed by job, so j2 would read j1's start head and take j1's answer into
# its spec input).
mk_epy "open(os.path.join(J, 'stage-start-head'), 'w').write(json.dumps({'stage': 'review', 'head': 'a' * 40, 'exclude': []}) + chr(10))
open(os.path.join(J, 'answers.json'), 'w').write(json.dumps([{'qid': 'NI-1', 'text': 'j1 answer', 'at': '2026-11-16T00:00:00Z'}]) + chr(10))"
fe_world_label 7 flow:factory maintainer write 2026-11-17T00:00:00Z
mk_next
e2e_expect_equal 0 "$E2E_RC" "the creating pass's exit status ($E2E_ERR)"
mk_epy "A = os.path.join(J, 'archive', 'j1')
print('j2', job()['key'], job()['state'])
OWN = ('review', 'in-copies', 'stage-start-head', 'answers.json')
print('left in J', sorted(x for x in os.listdir(J) if x.startswith('round-') or x in OWN))
print('archived', sorted(x for x in os.listdir(A) if x.startswith('round-') or x in OWN + ('job.json',)))
print('archived ledger', [(e['directive'], e['round']) for e in json.load(open(os.path.join(A, 'round-2', 'ledger.json')))])
print('archived review copies', sorted(os.listdir(os.path.join(A, 'review'))))"
e2e_expect_line "j2 issue-7-j2 queued"
e2e_expect_line "left in J []"
e2e_expect_line "archived ['answers.json', 'in-copies', 'job.json', 'review', 'round-2', 'stage-start-head']"
e2e_expect_line "archived ledger [('issue-7-j1-review-1', 2), ('issue-7-j1-review-1', 2)]"
e2e_expect_line "archived review copies ['issue-7-j1-review-1']"
mk_epy "old = json.load(open(os.path.join(J, 'archive', 'j1', 'job.json'), encoding='utf-8'))
d = job()
for f in ('worktree', 'io_dir', 'branch', 'goal_id', 'pr', 'head_sha', 'intake', 'spec_risk', 'build_started'):
    d[f] = old[f]
d['state'] = 'review'; d['round'] = 0
with jobs.job_lock(P, 7, timeout=5):
    jobs.write_job(P, d)
ctx = M.review_context_text(P, job()).split(chr(10))
print('j2 cycles', [x for x in ctx if x.startswith(('MARKER_CYCLE=', 'RESOLUTION_CYCLE=', 'REVIEW_CYCLE='))])"
e2e_expect_line "j2 cycles ['REVIEW_CYCLE=1', 'MARKER_CYCLE=1', 'RESOLUTION_CYCLE=1']"
mk_epy "review_result(did='issue-7-j2-review-1')"
e2e_expect_line "copies made resolution-marker.md review-body.md"
mk_stored issue-7-j2-review-1 '{}' 2
mk_next
e2e_expect_equal 0 "$E2E_RC" "j2's pass's exit status ($E2E_ERR)"
mk_epy "rv, cm = eng('reviews'), eng('comments')
L0 = ledger(0)
print('j2 pass', rows(), job()['key'], job()['state'], len(rv), len(cm))
print('j2 ledger', [(e['kind'], e['directive'], e['round']) for e in L0], ledger_ok(0))
r, s = M.latest_pair(M.ledger_entries(P, job()))
print('latest', r['directive'], s['directive'], r['id'] == rv[-1]['id'], s['id'] == cm[-1]['id'])
print('agree', agree12())"
e2e_expect_line "j2 pass 27 issue-7-j2 sync 2 2"
e2e_expect_line "j2 ledger [('review', 'issue-7-j2-review-1', 0), ('resolution', 'issue-7-j2-review-1', 0)] True"
e2e_expect_line "latest issue-7-j2-review-1 issue-7-j2-review-1 True True"
e2e_expect_line "agree True None None"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-S4
# mk_s4_pair — the engine's review and resolution markers on PR 12 and the
# ledger round-1 entries naming them, so agreement holds before the change.
read -r -d '' MK_S4_PAIR <<'PY' || true
def pair_entry(kind, i):
    return {'kind': kind, 'stage': 'review', 'round': 1, 'directive': 'issue-7-j1-review-1',
            'intent': 'issue-7-j1-27-%d' % i, 'id': i, 'head_end': H, 'sha256': sha(wbody(i)), 'cycle': 1,
            'findings': [], 'resolved': [], 'escalated': [], 'disputed': [], 'route': rte() if kind == 'review' else None}
led(1, pair_entry('review', int(os.environ['MK_R'])), pair_entry('resolution', int(os.environ['MK_S'])))
print('agree before', agree12())
PY
mk_s4_setup() {
  mk_eng "$1" "$2" sync "d['gate'] = None"
  mk_seam '.unbuilt = {"*": {"base_moved": false, "conflict_protected": false, "merge_conflict": false}}'
  fe_world_review 12 flow-e2e-engine "$MK_REV_CLEAN"
  MK_R=$FE_WORLD_LAST_ID
  fe_world_pr_comment 12 flow-e2e-engine "$MK_RES_CLEAN"
  MK_S=$FE_WORLD_LAST_ID
  export MK_R MK_S
  mk_epy "$MK_S4_PAIR"
  e2e_expect_line "ledger round-1 valid True"
  e2e_expect_line "agree before True None None"
}
# mk_s4_rebuild — rebuild 7 from a person's terminal (PS1's method), then
# the count of foreign_markers lines.
mk_s4_rebuild() {
  fe_person_terminal issue-7-j1 "$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh" rebuild 7
  e2e_expect_equal 0 "$E2E_RC" "rebuild exit status"
  mk_epy "print('after rebuild', count('foreign_markers'))"
  e2e_expect_line "after rebuild 1"
}

if mk_run MK-S4; then
_flow_test_begin "factory next: row 31b lists the foreign markers in one line, which rebuild never writes again (MK-S4)"
# Source: plan W5-1 MK-S4 and its exact line form; design-step F-16 (row
# 31b's foreign_markers line: one writer, the last caller-side step, never
# the reason job handler that rebuild runs again); T row 31b.
mk_s4_setup mk-s4-foreign "job 7 in sync with the engine's pair on PR 12 and in the ledger; a MEMBER's resolution marker after the engine's; a stored sync result (1g facts seamed) -> row 31b, needs_human marker_disagreement, one foreign_markers line: review null, resolution {id, login alice, association MEMBER, reason foreign}; rebuild 7 -> still one line"
fe_world_pr_comment 12 alice "$MK_RES_LINE1"
MK_A=$FE_WORLD_LAST_ID
export MK_A
fe_world_assoc alice MEMBER
mk_stored issue-7-j1-sync-1
mk_next
mk_epy "fm = ev('foreign_markers')
print('rows', rows(), job()['state'], job()['reason'])
print('lines', len(fm), [sorted(d) for d in fm])
print('kinds', [(d['review'], d['resolution']) for d in fm] == [(None, {'id': int(os.environ['MK_A']), 'login': 'alice', 'association': 'MEMBER', 'reason': 'foreign'})])"
e2e_expect_line "rows 31b needs_human marker_disagreement"
e2e_expect_line "lines 1 [['job', 'pass', 'resolution', 'review', 'time', 'type']]"
e2e_expect_line "kinds True"
mk_s4_rebuild
fe_art_state 7

mk_s4_setup mk-s4b-edited "the same pair with the engine's review body edited after it was recorded -> row 31b, one foreign_markers line whose review reason is edited and resolution null; rebuild 7 -> still one line"
fe_world_patch review "$MK_R" "$MK_REV_CLEAN
An edit by a maintainer."
mk_stored issue-7-j1-sync-1
mk_next
mk_epy "fm = ev('foreign_markers')
print('rows', rows(), job()['state'])
print('kinds', [((d['review'] or {}).get('reason'), (d['review'] or {}).get('id') == int(os.environ['MK_R']), d['resolution']) for d in fm])"
e2e_expect_line "rows 31b needs_human"
e2e_expect_line "kinds [('edited', True, None)]"
mk_s4_rebuild
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-H1
if mk_run MK-H1; then
_flow_test_begin "factory next: under a confirm-tier marker the push is held first, then each marker, each recorded once (MK-H1)"
# Source: plan W5-1 MK-H1; design-step F-17 (rows listing push in writes
# hold the push first whatever tiers.push resolves to; it is released with
# no confirm, by row 41e when the PR head is already the held sha (E-16's
# observed push: mk_eng's PR 12 is at H, so the review, rework and reply
# scenarios at H take 41e) and by row 41k otherwise (MK-H2, MK-H6); then
# the first confirm-tier marker; a release records the ledger entry and the
# marker_posted line through record_marker); spec.md risk row "holds of
# marker writes"; T rows 40, 41, 41e, 41k, 27.
mk_hold_start mk-h1-holds "tiers.issueUpdate confirm, tiers.push journal; MK-W1's clean review -> pending intents push (released with no confirm by row 41e, since the PR head is already H), pr_review, pr_comment, then row 27 to sync; two confirms; one pushed line naming the held push; two ledger entries matching the world; two marker_posted lines with association OWNER" review
mk_user '.tiers.issueUpdate = "confirm"'
mk_epy "review_result()"
mk_stored issue-7-j1-review-1
mk_drive 8
mk_epy "held = [d['id'] for d in ev('push_held')]
print('pushed', len(held), len([d for d in ev('pushed') if d.get('intent') in held]))
print('ledger', [e['kind'] for e in ledger()], ledger_ok(), posted_match())
print('world', len(eng('reviews')), len(eng('comments')))"
e2e_expect_equal " waiting_operator:push waiting_operator:pr_review waiting_operator:pr_comment sync:none" "$MK_WALK" "the walk of holds"
e2e_expect_equal 2 "$MK_CONFIRMS" "confirms"
e2e_expect_line "pushed 1 1"
e2e_expect_line "ledger ['review', 'resolution'] True (True, ['OWNER', 'OWNER'])"
e2e_expect_line "world 1 1"
fe_art_state 7

mk_hold_start mk-h1-41k "the same until the review marker is held, then tiers.issueUpdate autonomous and passes with no confirm -> row 41k releases the review marker, its ledger entry and marker_posted line written before the replay's row 27, whose stage_writes posts the resolution marker unheld; one review POST in the gh call log" review
mk_user '.tiers.issueUpdate = "confirm"'
mk_epy "review_result()"
mk_stored issue-7-j1-review-1
mk_drive 2
e2e_expect_equal " waiting_operator:push waiting_operator:pr_review" "$MK_WALK" "the walk to the review hold"
mk_user '.tiers.issueUpdate = "autonomous"'
mk_drive 3 never
mk_epy "L = lines()
t41k = [i for i, d in enumerate(L) if d.get('type') == 'transition' and d.get('row') == '41k']
mp = [i for i, d in enumerate(L) if d.get('type') == 'marker_posted' and d.get('kind') == 'review']
print('order', len(t41k), len(mp) == 1 and mp[0] < t41k[-1])
print('rows', rows(), job()['state'])
print('ledger', [e['kind'] for e in ledger()], ledger_ok(), posted_match(), len(eng('reviews')), len(eng('comments')))"
e2e_expect_line "order 1 True"
e2e_expect_line "rows 40 41e 40 41k 27 sync"
e2e_expect_line "ledger ['review', 'resolution'] True (True, ['OWNER', 'OWNER']) 1 1"
e2e_expect_equal 1 "$(/usr/bin/grep -c -- '--method POST repos/flow-e2e/scratch/pulls/12/reviews' "$E2E_BIN/fe-gh-calls.log")" "review POSTs in the gh call log"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-H2
if mk_run MK-H2; then
_flow_test_begin "factory next: with push and issueUpdate confirm, a head-moved review holds push, review, resolution in that order (MK-H2)"
# Source: plan W5-1 MK-H2; design-step F-17; T rows 40, 41, 26.
mk_hold_start mk-h2-order "tiers.push and tiers.issueUpdate confirm; a review that moved the head to H2 -> holds push, pr_review, pr_comment, three confirms, then row 26 to gate" review
mk_user '.tiers.issueUpdate = "confirm" | .tiers.push = "confirm"'
mk_epy "review_result()"
mk_clone_commit c.txt
mk_stored issue-7-j1-review-1
mk_drive 8 yes
mk_epy "print('rows', rows(), origin() == os.environ['MK_H2'], len(eng('reviews')), len(eng('comments')))"
e2e_expect_equal " waiting_operator:push waiting_operator:pr_review waiting_operator:pr_comment gate:none" "$MK_WALK" "the walk of holds"
e2e_expect_equal 3 "$MK_CONFIRMS" "confirms"
e2e_expect_line "rows 40 41 40 41 40 41 26 True 1 1"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-H3
if mk_run MK-H3; then
_flow_test_begin "factory next: a rework under a confirm-tier issueUpdate holds push, resolution, then its one reply, and applies once (MK-H3)"
# Source: plan W5-1 MK-H3; design-step F-17 (replies: the listed replies
# step 4 would post); T rows 40, 41, 41k, 30.
mk_hold_start mk-h3-reply "tiers.issueUpdate confirm; a rework with one listed reply (77) -> holds push (41e), pr_comment, pr_reply; two confirms; row 30 once; no pending intent left" rework
mk_user '.tiers.issueUpdate = "confirm"'
mk_inline 77 alice MEMBER
mk_epy "launch_feedback()
rework_result(replies=[(77, 'Done.')])"
mk_stored issue-7-j1-rework-1
mk_drive 8
mk_epy "print('rows', rows(), replies_to(), len(eng('comments')))"
e2e_expect_equal " waiting_operator:push waiting_operator:pr_comment waiting_operator:pr_reply gate:none" "$MK_WALK" "the walk of holds"
e2e_expect_equal 2 "$MK_CONFIRMS" "confirms"
e2e_expect_line "rows 40 41e 40 41 40 41 30 [77] 1"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-H4
if mk_run MK-H4; then
_flow_test_begin "factory next: replies with nothing to post are covered, and each listed reply waits for its own confirm (MK-H4)"
# Source: plan W5-1 MK-H4; design-step F-17 (the write kind replies is
# covered when the set step 4 would post is empty, or when every member has
# a sent pr_reply); spec.md risk row "holds of marker writes"; T row 30.
mk_hold_start mk-h4a-none "(a) tiers.issueUpdate confirm; a rework with no replies.jsonl -> holds push (41e), pr_comment; one confirm; row 30; no pending intent" rework
mk_user '.tiers.issueUpdate = "confirm"'
mk_epy "launch_feedback()
rework_result()"
mk_stored issue-7-j1-rework-1
mk_drive 8
mk_epy "print('rows', rows(), job().get('pending_intent'))"
e2e_expect_equal " waiting_operator:push waiting_operator:pr_comment gate:none" "$MK_WALK" "(a) the walk of holds"
e2e_expect_equal 1 "$MK_CONFIRMS" "(a) confirms"
e2e_expect_line "rows 40 41e 40 41 30 None"
fe_art_state 7

mk_hold_start mk-h4b-unlisted "(b) the same with one reply naming 88, an outsider's comment the launch did not list -> holds push (41e), pr_comment; one confirm; row 30; no reply posted" rework
mk_user '.tiers.issueUpdate = "confirm"'
mk_inline 88 bob NONE
mk_epy "launch_feedback()
rework_result(replies=[(88, 'Done.')])"
mk_stored issue-7-j1-rework-1
mk_drive 8
mk_epy "print('rows', rows(), job().get('pending_intent'), replies_to())"
e2e_expect_equal " waiting_operator:push waiting_operator:pr_comment gate:none" "$MK_WALK" "(b) the walk of holds"
e2e_expect_equal 1 "$MK_CONFIRMS" "(b) confirms"
e2e_expect_line "rows 40 41e 40 41 30 None []"
fe_art_state 7

mk_hold_start mk-h4c-two "(c) two listed replies (77, 79) -> holds push (41e), pr_comment, pr_reply, pr_reply; after the second confirm only 77 has a reply; three confirms; row 30 once" rework
mk_user '.tiers.issueUpdate = "confirm"'
mk_inline 77 alice MEMBER
mk_inline 79 carol MEMBER
mk_epy "launch_feedback()
rework_result(replies=[(77, 'Done 77.'), (79, 'Done 79.')])"
mk_stored issue-7-j1-rework-1
mk_drive 4
mk_epy "print('after two confirms', replies_to())"
e2e_expect_line "after two confirms [77]"
mk_drive 8
mk_epy "print('rows', rows(), replies_to())"
e2e_expect_equal " waiting_operator:push waiting_operator:pr_comment waiting_operator:pr_reply waiting_operator:pr_reply gate:none" "$MK_WALK" "(c) the walk of holds"
e2e_expect_equal 3 "$MK_CONFIRMS" "(c) confirms"
e2e_expect_line "rows 40 41e 40 41 40 41 40 41 30 [77, 79]"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-H5
if mk_run MK-H5; then
_flow_test_begin "factory next: a released review whose ledger write was lost is not held again, and is adopted (MK-H5)"
# Source: plan W5-1 MK-H5; design-step F-17 (a marker kind is covered by
# its ledger entry or by a sent item of that kind, directive and marker),
# F-11 (look-first adopts it), F-13 (record_marker writes the entry and
# then the line, so a crash between post and record leaves neither).
mk_hold_start mk-h5-lost-record "tiers.issueUpdate confirm; MK-W1's review: push (41e), pr_review, a confirm posts it, the replay holds pr_comment; then the review's ledger entry and marker_posted line removed; a confirm -> row 41 posts the resolution, the replay takes row 27 with no second review hold, adopts the posted review; one engine review; one marker_posted line per ledger entry" review
mk_user '.tiers.issueUpdate = "confirm"'
mk_epy "review_result()"
mk_stored issue-7-j1-review-1
mk_drive 3
e2e_expect_equal " waiting_operator:push waiting_operator:pr_review waiting_operator:pr_comment" "$MK_WALK" "the walk to the resolution hold"
mk_epy "es = [e for e in ledger() if e['kind'] != 'review']
with open(os.path.join(J, 'round-1', 'ledger.json'), 'w', encoding='utf-8') as fh:
    fh.write(M.ledger_text(es))
keep = [x for x in open(os.path.join(J, 'events.jsonl'), encoding='utf-8').read().splitlines()
        if not (json.loads(x).get('type') == 'marker_posted' and json.loads(x).get('kind') == 'review')]
with open(os.path.join(J, 'events.jsonl'), 'w', encoding='utf-8') as fh:
    fh.write(''.join(x + '\n' for x in keep))
print('removed', ledger(), count('marker_posted'), count('write_recorded') > 0)"
e2e_expect_line "removed [] 0 True"
mk_drive 8
mk_epy "print('rows', rows(), job()['state'], len(eng('reviews')), sorted(e['kind'] for e in ledger()), ledger_ok(), posted_match())"
e2e_expect_equal " waiting_operator:push waiting_operator:pr_review waiting_operator:pr_comment sync:none" "$MK_WALK" "the walk of holds"
e2e_expect_line "rows 40 41e 40 41 40 41 27 sync 1 ['resolution', 'review'] True (True, ['OWNER', 'OWNER'])"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-H6
if mk_run MK-H6; then
_flow_test_begin "factory next: under an autonomous push the head-moved review's push still lands before the first marker (MK-H6)"
# Source: plan W5-1 MK-H6; design-step F-17 (the push is held first
# whatever tiers.push resolves to, so a marker released by row 41 never
# names a head the remote lacks), F-12; spec.md risk row "holds of marker
# writes"; T rows 40, 41k, 41, 26.
mk_hold_start mk-h6-push-first "tiers.issueUpdate confirm, tiers.push autonomous; a review that moved the head to H2 -> the first pending intent is the push, released by 41k; when the world first holds an engine review the bare origin's job branch is already H2; after two confirms row 26" review
mk_user '.tiers.issueUpdate = "confirm" | .tiers.push = "autonomous"'
mk_epy "review_result()"
mk_clone_commit c.txt
mk_stored issue-7-j1-review-1
mk_drive 8
e2e_expect_equal " waiting_operator:push waiting_operator:pr_review waiting_operator:pr_comment gate:none" "$MK_WALK" "the walk of holds"
e2e_expect_equal "$MK_H2" "$MK_FIRST_ORIGIN" "the origin's job branch when the first engine review appeared"
mk_epy "print('rows', rows())"
e2e_expect_line "rows 40 41k 40 41 40 41 26"
fe_art_state 7
fi

# mk_next_fault <stop|unwritable> — one next pass through E, run in this
# test's own Python process so the first marker_posted line the engine
# appends can fail: stop raises SystemExit there (the process stops after
# record_marker's ledger entry, before its line), unwritable raises Refused
# events_unwritable, as jobs.append_event does when events.jsonl cannot be
# written. Prints FAULT_FIRED <mode> once the fault fires, and STOPPED
# <code> for a stop.
mk_next_fault() {
  fe_py "import importlib.util, sys
import _flow_factory as ff
import _flow_factory_jobs as jobs
mode = '$1'
orig, fired = jobs.append_event, []
def faulty(paths, n, line):
    if not fired and isinstance(line, dict) and line.get('type') == 'marker_posted':
        fired.append(1)
        print('FAULT_FIRED ' + mode, flush=True)
        if mode == 'stop':
            raise SystemExit(9)
        raise ff.Refused('events_unwritable job=issue-%d injected' % n)
    return orig(paths, n, line)
jobs.append_event = faulty
spec = importlib.util.spec_from_file_location('engine_under_test', '$FE_FIXTURES/engine_under_test.py')
eut = importlib.util.module_from_spec(spec)
spec.loader.exec_module(eut)
try:
    rc = eut.run(['--plugin', '$E2E_ACTIVE_PLUGIN', '--fixtures', '$MK_FIX', 'next', '--executor', 'headless'])
except SystemExit as e:
    print('STOPPED %s' % e.code, flush=True)
    rc = 0
sys.exit(rc)"
}

# ---------------------------------------------------------------- MK-H7
if mk_run MK-H7; then
_flow_test_begin "factory next: a replayed release of a held marker whose ledger entry was written records it once, and writes the lost line (MK-H7)"
# Source: review finding MK-R2-2 and the lead's rule for it: record_marker,
# which both the stage's writes and the release of a held marker (rows 41
# and 41k) call, appends no ledger entry when the ledger already holds one
# with the same intent, and writes that entry's marker_posted line only
# when no line names the intent (posted_line_back); design-step F-13 (the
# entry first, then the line, one line per entry; a line written back holds
# author_association null, since no answer of GitHub is at hand), F-17
# (row 41k releases a held marker with no confirm once its key no longer
# resolves to confirm); references/flow-factory.md "A new job of the same
# issue" (a replay after a stop between the two writes posts nothing and
# writes the missing line).
for _mk_mode in stop unwritable; do
mk_hold_start "mk-h7-release-replay-$_mk_mode" "tiers.issueUpdate confirm; MK-W1's clean review held at pr_review (as mk-h1-41k); then tiers.issueUpdate autonomous and one pass whose first marker_posted line fails ($_mk_mode: $([ "$_mk_mode" = stop ] && echo 'the process stops there' || echo 'Refused events_unwritable')) -> after it one review POST, the ledger holds the review entry, no marker_posted line, the pending intent still the pr_review; the replay (row 41k again) -> the review's one marker_posted line, author_association null, written before the 41k transition line (the release's own record, not row 27's); the replay and the passes after it -> still one review POST and one comment, ledger [review, resolution] matching the world, one marker_posted line per entry, the review's with author_association null" review
mk_user '.tiers.issueUpdate = "confirm"'
mk_epy "review_result()"
mk_stored issue-7-j1-review-1
mk_drive 2
e2e_expect_equal " waiting_operator:push waiting_operator:pr_review" "$MK_WALK" "the walk to the review hold"
mk_user '.tiers.issueUpdate = "autonomous"'
mk_next_fault "$_mk_mode"
e2e_expect_line "FAULT_FIRED $_mk_mode"
if [ "$_mk_mode" = stop ]; then
  e2e_expect_line "STOPPED 9"
else
  e2e_expect_out "EFFECT_FAILED job=issue-7-j1 row=41k"
  e2e_expect_out "events_unwritable"
fi
mk_epy "print('after fault', [e['kind'] for e in ledger()], count('marker_posted'), job()['state'], (job().get('pending_intent') or {}).get('kind'), len(eng('reviews')), len(eng('comments')))"
e2e_expect_line "after fault ['review'] 0 waiting_operator pr_review 1 0"
mk_next
e2e_expect_equal 0 "$E2E_RC" "the replay's exit status ($E2E_ERR)"
mk_epy "L = lines()
iid = ledger()[0]['intent']
t41k = [i for i, d in enumerate(L) if d.get('type') == 'transition' and d.get('row') == '41k']
mp = [i for i, d in enumerate(L) if d.get('type') == 'marker_posted' and d.get('intent') == iid]
print('replay lines', [L[i].get('author_association') for i in mp], len(t41k) == 1 and len(mp) == 1 and mp[0] < t41k[0])"
e2e_expect_line "replay lines [None] True"
MK_WALK=""
mk_drive 2 never
mk_epy "L = ledger()
print('rows', rows(), job()['state'])
print('ledger', [e['kind'] for e in L], ledger_ok(), len(eng('reviews')), len(eng('comments')))
print('review entries', len([e for e in L if e['kind'] == 'review']))
print('posted', posted_match())"
e2e_expect_line "rows 40 41e 40 41k 27 sync"
e2e_expect_line "ledger ['review', 'resolution'] True 1 1"
e2e_expect_line "review entries 1"
e2e_expect_line "posted (True, [None, 'OWNER'])"
e2e_expect_equal 1 "$(/usr/bin/grep -c -- '--method POST repos/flow-e2e/scratch/pulls/12/reviews' "$E2E_BIN/fe-gh-calls.log")" "review POSTs in the gh call log"
fe_art_state 7
done
fi

# ================================================================ ready change detection
# A ready job's markers in its sync fingerprint (#359 plan W6-1; design-step
# F-24, F-15, F-16): every scenario but MK-S13 is a `next` pass (or a `wait`)
# through the test entry point E with the 1g facts of (ready, github_change)
# seamed false, under the ready-sync setup (mk_ready, fe_ready_sync), each
# pass checked by mk_pass.

# mk_ready_seam — the seam of (ready, github_change)'s 1g facts.
mk_ready_seam() { mk_seam '.unbuilt = {"*": {"ready_mark_missing": false, "trusted_changes_requested": false}}'; }
# mk_seen — job 7's sync_seen, or null.
mk_seen() { jq -r '.sync_seen // "null"' "$MK_J/job.json" 2>/dev/null; }
# mk_pass <label> <changed|same> — one next pass, then the ready-sync
# setup's checks: exit 0 with no traceback, a read of issue 7's events in the
# pass, and sync_seen changed (set and different from its value before the
# pass: the decision ran on a changed fingerprint) or the same.
mk_pass() {
  local before now
  before=$(mk_seen)
  mk_next
  e2e_expect_equal 0 "$E2E_RC" "$1: exit status ($E2E_ERR)"
  e2e_expect_err_lacks "Traceback"
  now=$(/usr/bin/grep -c 'repos/flow-e2e/scratch/issues/7/events' "$E2E_BIN/fe-gh-calls.log" 2>/dev/null)
  e2e_expect_equal yes "$([ "${now:-0}" -gt "${MK_EVREADS:-0}" ] && echo yes || echo no)" "$1: an issue events read in the pass"
  MK_EVREADS=${now:-0}
  if [ "$2" = changed ]; then
    e2e_expect_equal changed "$(s=$(mk_seen); [ "$s" != null ] && [ "$s" != "$before" ] && echo changed || echo "same ($s)")" "$1: sync_seen"
  else
    e2e_expect_equal "$before" "$(mk_seen)" "$1: sync_seen unchanged"
  fi
}
# mk_job2 <n> <pr> <state> [pair] [python edits] — a second job issue-<n>-j1
# in <state> (vouched as job 7, round 1, pr <pr>, head_sha H) under the
# ready-sync setup on PR <pr>.
mk_job2() {
  fe_job "$1" "$3" "d['vouch_at'] = '2026-11-16T00:00:00Z'
d['intake'] = {'risk': 'low', 'surfaces': [], 'scope': 's'}
d['spec_risk'] = {'intake': 'low', 'check': 'normal', 'effective': 'normal'}
d['round'] = 1; d['build_started'] = True; d['pr'] = $2; d['head_sha'] = '$MK_H'
${5:-}"
  fe_ready_sync "$1" "$2" "$MK_H" ${4:-}
}
# mk_label9 — issue 9 newly labelled flow:factory by a write account, and
# state.json's last_sync_at set back to the base time, so a pass that
# completes its sync creates job 9 and moves last_sync_at.
mk_label9() {
  fe_world_issue 9 "Add a log setting" "The service needs a log setting."
  fe_world_label 9 flow:factory maintainer write 2026-11-17T00:00:00Z
  jq '.last_sync_at = "2026-11-16T00:00:00Z"' "$MK_F/state.json" > "$MK_F/state.json.t" && mv "$MK_F/state.json.t" "$MK_F/state.json"
}
# mk_label9_checks <label> — job 9 created and last_sync_at moved.
mk_label9_checks() {
  e2e_expect_equal "issue-9-j1" "$(jq -r '.key // "none"' "$MK_F/jobs/issue-9/job.json" 2>/dev/null || echo none)" "$1: job 9 created"
  e2e_expect_equal moved "$(jq -r 'if .last_sync_at != "2026-11-16T00:00:00Z" and .last_sync_at != null then "moved" else "kept" end' "$MK_F/state.json")" "$1: last_sync_at"
}
# mk_rid, mk_sid — the ids of the engine's review and resolution on PR 12,
# from the ledger fe_ready_sync wrote.
mk_rid() { jq -r '.[0].id' "$MK_J/round-1/ledger.json"; }
mk_sid() { jq -r '.[1].id' "$MK_J/round-1/ledger.json"; }
# mk_fm <python expression over the one foreign_markers line d> — print it,
# with the line count.
mk_fm() { mk_epy "fm = ev('foreign_markers')
d = fm[-1] if fm else {}
print('fm', len(fm), $1)"; }
# mk_reviews_calls <pr> — the reviews-list calls for the PR in the gh log.
mk_reviews_calls() { /usr/bin/grep -c "repos/flow-e2e/scratch/pulls/$1/reviews?per_page=100" "$E2E_BIN/fe-gh-calls.log" 2>/dev/null; }
# mk_reviews_key <pr> — the gh stand-in's fixture key of that call, made
# from the call's line in the log as the stand-in makes it (every / and
# space turned to _).
mk_reviews_key() {
  /usr/bin/grep -m 1 "repos/flow-e2e/scratch/pulls/$1/reviews?per_page=100" "$E2E_BIN/fe-gh-calls.log" | tr '/ ' '__'
}
# mk_now — the clock in seconds with milliseconds.
mk_now() { "$(fe_python)" -I -c 'import time; print("%.3f" % time.time())'; }
mk_secs() { "$(fe_python)" -I -c 'import sys; print("%.1f" % (float(sys.argv[2]) - float(sys.argv[1])))' "$1" "$2"; }
# mk_under <seconds> <limit> — yes when seconds < limit.
mk_under() { "$(fe_python)" -I -c 'import sys; print("yes" if float(sys.argv[1]) < float(sys.argv[2]) else "no (%s s)" % sys.argv[1])' "$1" "$2"; }

MK_RES_LINE2='<!-- FLOW_RESOLUTION_CYCLE:2 RESOLVED:[] ESCALATED:[] DISPUTED:[] -->'
MK_REV_LINE2='<!-- FLOW_REVIEW_CYCLE:2 FINDINGS:[] -->'

# ---------------------------------------------------------------- MK-S1
if mk_run MK-S1; then
_flow_test_begin "factory next: an outsider's marker on a ready job is a change, decided with no move (MK-S1)"
# Source: plan W6-1 MK-S1; design-step F-24 (the digest covers every marker
# from any author, with its association) and F-16 (an outsider, NONE, is
# never read by merge, so agreement holds); spec.md AC5; T row 38.
mk_ready mk-s1-outsider "job 7 in ready with the engine's pair; pass 1 stores sync_seen; a NONE resolution marker is added; pass 2 raises github_change and decides no move: sync_seen changed, no EFFECT_FAILED, still ready, no foreign_markers line" pair
mk_ready_seam
mk_pass "pass 1" changed
fe_world_pr_comment 12 outsider "$MK_RES_LINE2"
mk_pass "pass 2" changed
e2e_expect_no_out "EFFECT_FAILED job=issue-7-j1"
mk_epy "print('after 2', rows(), job()['state'], count('foreign_markers'))"
e2e_expect_line "after 2 none ready 0"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-S1b
if mk_run MK-S1b; then
_flow_test_begin "factory next: an author whose association becomes trusted changes the fingerprint and parks the job (MK-S1b)"
# Source: plan W6-1 MK-S1b; design-step F-24 (each item's association is in
# the digest) and F-16 (a COLLABORATOR marker after the engine's is the last
# trusted one: foreign); T row 38.
mk_ready mk-s1b-association "job 7 in ready with the engine's pair and a NONE resolution marker after it; pass 1 stores sync_seen (agreement); the same login then answers COLLABORATOR, same id and body; pass 2 -> row 38, needs_human marker_disagreement, one foreign_markers line, resolution reason foreign" pair
mk_ready_seam
fe_world_pr_comment 12 outsider "$MK_RES_LINE2"
MK_A=$FE_WORLD_LAST_ID
mk_pass "pass 1" changed
mk_epy "print('after 1', rows(), job()['state'])"
e2e_expect_line "after 1 none ready"
fe_world_assoc outsider COLLABORATOR
mk_pass "pass 2" changed
mk_epy "print('after 2', rows(), job()['state'], job().get('reason'))"
e2e_expect_line "after 2 38 needs_human marker_disagreement"
mk_fm "d.get('review'), (d.get('resolution') or {}).get('id') == $MK_A, (d.get('resolution') or {}).get('association'), (d.get('resolution') or {}).get('reason')"
e2e_expect_line "fm 1 None True COLLABORATOR foreign"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-S1c
if mk_run MK-S1c; then
_flow_test_begin "factory next: a trust list that grows parks a ready job, and no job outside ready sees it (MK-S1c)"
# Source: plan W6-1 MK-S1c; design-step F-24 (the fingerprint's trust key,
# the sha256 of the list Pass.trust() resolved, for a ready job only), F-15
# (merge's cascade: the main checkout's .claude/settings.flow.json is the
# project tier) and F-16; T row 38 and events.github_change.occurs_in
# (needs_human is one of its states).
mk_ready mk-s1c-trust "job 7 in ready with the engine's pair and a NONE resolution marker after it, the default trust list; job 8 in needs_human with PR 13 (both sync_seen stored by pass 1); the main checkout's .claude/settings.flow.json then sets merge.markerTrust.allowedAssociations to OWNER, MEMBER, COLLABORATOR and NONE, nothing changes on GitHub; pass 2 -> job 7 row 38, resolution reason foreign; job 8 raises nothing and keeps its sync_seen" pair
mk_ready_seam
# needs_human's github_change reads the 1g fact resolve_repeat_blocked: the
# seam gives it false, so job 8's event is decided and its sync_seen stored.
mk_seam '.unbuilt["*"].resolve_repeat_blocked = false'
mk_job2 8 13 needs_human "" "d['reason'] = 'attempts_exhausted'; d['blocked_stage'] = 'build'"
fe_world_pr_comment 12 outsider "$MK_RES_LINE2"
mk_pass "pass 1" changed
MK_S8=$(jq -r '.sync_seen // "null"' "$MK_F/jobs/issue-8/job.json")
e2e_expect_equal set "$([ "$MK_S8" != null ] && echo set || echo null)" "pass 1: job 8's sync_seen"
printf '%s\n' '{"flow": {"factory": {"gate": {"commands": ["true"]}}}, "merge": {"markerTrust": {"allowedAssociations": ["OWNER", "MEMBER", "COLLABORATOR", "NONE"]}}}' > "$E2E_REPO/.claude/settings.flow.json"
mk_pass "pass 2" changed
mk_epy "print('after 2', rows(), job()['state'], job().get('reason'))"
e2e_expect_line "after 2 38 needs_human marker_disagreement"
mk_fm "(d.get('resolution') or {}).get('association'), (d.get('resolution') or {}).get('reason')"
e2e_expect_line "fm 1 NONE foreign"
e2e_expect_equal "$MK_S8" "$(jq -r '.sync_seen // "null"' "$MK_F/jobs/issue-8/job.json")" "pass 2: job 8's sync_seen unchanged"
e2e_expect_equal "needs_human 0" "$(jq -r .state "$MK_F/jobs/issue-8/job.json") $(jq -r 'select(.type == "transition")' "$MK_F/jobs/issue-8/events.jsonl" 2>/dev/null | jq -s length)" "job 8: state and transition lines"
fe_art_state 7
fe_art_state 8
fi

# ---------------------------------------------------------------- MK-S2
if mk_run MK-S2; then
_flow_test_begin "factory next: a trusted foreign marker on a ready job parks it, and status names the marker (MK-S2)"
# Source: plan W6-1 MK-S2; design-step F-24 and F-16 (a MEMBER marker after
# the engine's is the last trusted one: foreign); T row 38 (needs_human
# marker_disagreement; the undo of ready is a 1g effect, deferred); plan
# W5-2 (status prints FOREIGN_MARKER job= kind= id= login= association=
# reason= and FOREIGN_MARKERS_NEXT with rows 44r and 45, read from the
# foreign_markers line).
mk_ready mk-s2-member "job 7 in ready with the engine's pair; pass 1 stores sync_seen; a MEMBER resolution marker is added; pass 2 -> row 38, needs_human marker_disagreement, one foreign_markers line naming it (reason foreign), row 38's undo listed in effects_deferred; status prints the marker and the two exits" pair
mk_ready_seam
mk_pass "pass 1" changed
fe_world_pr_comment 12 member1 "$MK_RES_LINE2"
MK_A=$FE_WORLD_LAST_ID
fe_world_assoc member1 MEMBER
mk_pass "pass 2" changed
mk_epy "t = [d for d in ev('transition') if d.get('row') == '38']
print('after 2', rows(), job()['state'], job().get('reason'))
print('deferred', [x.get('effect') for x in (t[-1].get('effects_deferred') or [])] if t else None)"
e2e_expect_line "after 2 38 needs_human marker_disagreement"
e2e_expect_line "deferred ['gh pr ready --undo and remove the flow:ready label']"
mk_fm "d.get('review'), d.get('resolution') == {'id': $MK_A, 'login': 'member1', 'association': 'MEMBER', 'reason': 'foreign'}"
e2e_expect_line "fm 1 None True"
e2e_run_bin bin/flow-factory.sh status
e2e_expect_out "FOREIGN_MARKER job=issue-7-j1 kind=resolution id=$MK_A login=member1 association=MEMBER reason=foreign"
e2e_expect_out "FOREIGN_MARKERS_NEXT job=issue-7-j1 next: delete or edit the foreign marker on GitHub, then flow-factory.sh retry issue-7-j1 (row 44r); or flow-factory.sh feedback issue-7-j1 <text> (row 45)"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-S3
if mk_run MK-S3; then
_flow_test_begin "factory next: an edit of the engine's marker on either endpoint is a change and parks the job (MK-S3)"
# Source: plan W6-1 MK-S3; design-step F-24 (the digest covers each marker's
# body hash on both endpoints) and F-16 (the last trusted marker is the
# ledger's latest by id with another body: edited); T row 38; the world's
# PUT on a review and PATCH on a comment (h-mk4).
mk_ready mk-s3a-review-edit "job 7 in ready with the engine's pair; pass 1 stores sync_seen; the engine's review body is changed with GitHub's PUT; pass 2 -> github_change, row 38, review reason edited, resolution null" pair
mk_ready_seam
mk_pass "pass 1" changed
mk_epy "gh('api', '--method', 'PUT', 'repos/flow-e2e/scratch/pulls/12/reviews/$(mk_rid)', '-f', 'body=<!-- FLOW_FACTORY job=issue-7-j1 event=issue-7-j1-27-1 -->\nThe review found one thing after all.\n<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[] -->')"
e2e_expect_line "gh PUT exit 0"
mk_pass "pass 2" changed
mk_epy "print('after 2', rows(), job()['state'])"
e2e_expect_line "after 2 38 needs_human"
mk_fm "(d.get('review') or {}).get('reason'), d.get('resolution')"
e2e_expect_line "fm 1 edited None"
fe_art_state 7
mk_ready mk-s3b-comment-edit "the same with the engine's resolution comment changed with the world's PATCH .../issues/comments/<id> -> row 38, resolution reason edited, review null" pair
mk_ready_seam
mk_pass "pass 1" changed
mk_epy "gh('api', '--method', 'PATCH', 'repos/flow-e2e/scratch/issues/comments/$(mk_sid)', '-f', 'body=<!-- FLOW_FACTORY job=issue-7-j1 event=issue-7-j1-27-2 -->\nResolved in another way.\n<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[] ESCALATED:[] DISPUTED:[] -->')"
e2e_expect_line "gh PATCH exit 0"
mk_pass "pass 2" changed
mk_epy "print('after 2', rows(), job()['state'])"
e2e_expect_line "after 2 38 needs_human"
mk_fm "d.get('review'), (d.get('resolution') or {}).get('reason')"
e2e_expect_line "fm 1 None edited"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-S7
if mk_run MK-S7; then
_flow_test_begin "factory next: a ready job's list that fails keeps the change, one line and its since, and the sync complete; on recovery the change parks the job (MK-S7)"
# Source: plan W6-1 MK-S7; design-step F-24 (unreadable in the fingerprint,
# so the event is raised and kept; a read failure never sets the sync
# incomplete) and F-16 (MARKER_READ_FAILED with the first failure's since;
# one marker_read_failed line; never disagreement; marker_read_ok on
# recovery); spec.md AC8 and AC13; T rows 1 (creation) and 38.
mk_ready mk-s7-lasting "job 7 in ready with the engine's pair; pass 1 stores sync_seen; a MEMBER resolution marker is added while the reviews list fails, and issue 9 is newly labelled; pass 2 -> no row, MARKER_READ_FAILED since t2, job 9 created, last_sync_at moved; pass 3 -> the same since, one marker_read_failed line; status prints MARKER_READ_FAILED since t2; pass 4 with the list back -> row 38 (resolution foreign), one foreign_markers line, one marker_read_ok line" pair
mk_ready_seam
mk_pass "pass 1" changed
fe_world_pr_comment 12 member1 "$MK_RES_LINE2"
fe_world_assoc member1 MEMBER
fe_world_knob reviews_list_fails '[12]'
mk_label9
mk_pass "pass 2" same
e2e_expect_equal 1 "$(mk_mrf_count)" "pass 2: MARKER_READ_FAILED lines"
MK_T2=$(jq -r 'select(.type == "marker_read_failed") | .since' "$MK_J/events.jsonl" 2>/dev/null | head -n 1)
fe_mask_text "$MK_T2" "<t2>"
e2e_expect_out "MARKER_READ_FAILED job=issue-7-j1 since=$MK_T2 why="
mk_label9_checks "pass 2"
mk_epy "print('after 2', rows(), job()['state'])"
e2e_expect_line "after 2 none ready"
mk_pass "pass 3" same
e2e_expect_out "MARKER_READ_FAILED job=issue-7-j1 since=$MK_T2 why="
mk_epy "print('after 3', count('marker_read_failed'), rows(), job()['state'])"
e2e_expect_line "after 3 1 none ready"
e2e_run_bin bin/flow-factory.sh status
e2e_expect_out "MARKER_READ_FAILED job=issue-7-j1 since=$MK_T2"
fe_world_knob reviews_list_fails '[]'
mk_pass "pass 4" changed
mk_epy "print('after 4', rows(), job()['state'], job().get('reason'), count('marker_read_ok'))"
e2e_expect_line "after 4 38 needs_human marker_disagreement 1"
mk_fm "d.get('review'), (d.get('resolution') or {}).get('association'), (d.get('resolution') or {}).get('reason')"
e2e_expect_line "fm 1 None MEMBER foreign"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-S7b
if mk_run MK-S7b; then
_flow_test_begin "factory next: a person's cancel acts on a ready job during a marker read failure (MK-S7b)"
# Source: plan W6-1 MK-S7b; design-step F-16 (a read failure is never a
# decision and holds nothing else back); plan 1b (/flow-factory cancel from
# a write account is a person_cancel); T rows 53b.
mk_ready mk-s7b-cancel "job 7 in ready with the engine's pair; pass 1 stores sync_seen; the reviews list fails and a MEMBER marker is added; pass 2 prints MARKER_READ_FAILED; a write account comments /flow-factory cancel on issue 7; pass 3 -> the job is cancelled, and status prints no MARKER_READ_FAILED line" pair
mk_ready_seam
mk_pass "pass 1" changed
fe_world_pr_comment 12 member1 "$MK_RES_LINE2"
fe_world_assoc member1 MEMBER
fe_world_knob reviews_list_fails '[12]'
mk_pass "pass 2" same
e2e_expect_equal 1 "$(mk_mrf_count)" "pass 2: MARKER_READ_FAILED lines"
fe_world_comment 7 9501 wrt write 2026-11-17T01:00:00Z '/flow-factory cancel'
mk_next
e2e_expect_equal 0 "$E2E_RC" "pass 3's exit status ($E2E_ERR)"
e2e_expect_equal cancelled "$(jq -r .state "$MK_J/job.json")" "pass 3: the state"
e2e_run_bin bin/flow-factory.sh status
e2e_expect_no_out "MARKER_READ_FAILED"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-S7c
if mk_run MK-S7c; then
_flow_test_begin "factory next: a recovery with no marker change writes marker_read_ok once and no stale line (MK-S7c)"
# Source: plan W6-1 MK-S7c; design-step F-24 (JobPass.events appends
# marker_read_ok when the pass's lists and trust both read and the latest
# read line is marker_read_failed, under the job lock, before the
# MARKER_READ_FAILED print; the recovered fingerprint is the stored one, so
# no event is raised).
mk_ready mk-s7c-recover "job 7 in ready with the engine's pair; pass 1 stores sync_seen; pass 2 with the reviews list failing -> MARKER_READ_FAILED; pass 3 with the list back and no marker change -> no event, sync_seen as after pass 1, one marker_read_ok line, no MARKER_READ_FAILED line in pass 3 or in status" pair
mk_ready_seam
mk_pass "pass 1" changed
fe_world_knob reviews_list_fails '[12]'
mk_pass "pass 2" same
e2e_expect_equal 1 "$(mk_mrf_count)" "pass 2: MARKER_READ_FAILED lines"
fe_world_knob reviews_list_fails '[]'
mk_pass "pass 3" same
e2e_expect_equal 0 "$(mk_mrf_count)" "pass 3: MARKER_READ_FAILED lines"
mk_epy "print('after 3', count('marker_read_failed'), count('marker_read_ok'), rows(), job()['state'])"
e2e_expect_line "after 3 1 1 none ready"
e2e_run_bin bin/flow-factory.sh status
e2e_expect_no_out "MARKER_READ_FAILED"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-S7d
if mk_run MK-S7d; then
_flow_test_begin "factory next: a hung marker list read takes no more than the pass's time and costs the listing nothing (MK-S7d)"
# Source: plan W6-1 MK-S7d; design-step F-24 (the marker reads come after
# the labelled-issue listing and create_jobs, each gh call under Pass.gh's
# limit min(GH_TIMEOUT, left - 2), never GH_TIMEOUT alone); nextBudgetSeconds
# 12, so the hung call is killed at about 10 s and a call under GH_TIMEOUT
# 15 s ends the pass at about 18 s (the plan's inferred bound, 15 s).
mk_ready mk-s7d-hang "job 7 in ready with the engine's pair; pass 1 stores sync_seen; nextBudgetSeconds 12; job 7's reviews-list call answered hang 40 and issue 9 newly labelled; pass 2 -> the reviews-list call made, job 9 created, last_sync_at moved, the pass under 15 s" pair
mk_ready_seam
mk_pass "pass 1" changed
MK_KEY=$(mk_reviews_key 12)
e2e_expect_equal 'api_--paginate_--slurp_repos_flow-e2e_scratch_pulls_12_reviews?per_page=100' "$MK_KEY" "the reviews-list call's key in pass 1's log"
mk_user '.flow.factory.nextBudgetSeconds = 12'
fe_gh "$MK_KEY" 'hang 40'
mk_label9
MK_C0=$(mk_reviews_calls 12)
MK_T0=$(mk_now)
mk_pass "pass 2" same
MK_T1=$(mk_now)
MK_EL=$(mk_secs "$MK_T0" "$MK_T1")
e2e_expect_equal yes "$([ "$(mk_reviews_calls 12)" -gt "$MK_C0" ] && echo yes || echo no)" "pass 2: the reviews-list call was made"
mk_label9_checks "pass 2"
e2e_expect_equal yes "$(mk_under "$MK_EL" 15)" "pass 2 ends under 15 s"
printf 'measured: pass 2 took %s s\n' "$MK_EL" | fe_art
rm -f "$E2E_BIN/fe-gh/$MK_KEY.json"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-S7e
if mk_run MK-S7e; then
_flow_test_begin "factory next: a slow trust block in the sync is cut by the pass's time, as a skip and not a failure (MK-S7e)"
# Source: plan W6-1 MK-S7e; design-step F-15 (Pass.trust() under the pass's
# deadline; a run killed at a limit the deadline set is TrustSkipped, never
# kept, never trust_block_unreadable) and F-24 (the sync's trust lookup
# after the listing and create_jobs); nextBudgetSeconds 12. A first pass at
# the default budget stores sync_seen, so the second pass's trust lookup can
# only come from the sync (with nothing changed, no fact runs).
mk_ready mk-s7e-trust-slow "job 7 in ready with the engine's pair; pass 1 stores sync_seen; nextBudgetSeconds 12, the engine's install a copy whose merge.md trust block starts with printf x to a file and sleep 40, issue 9 newly labelled; pass 2 -> the block ran (the file holds x), the pass under 15 s, job 9 created, last_sync_at moved, no marker_read_failed line, no MARKER_READ_FAILED and no WARN marker_trust_unavailable line, sync_seen unchanged" pair
mk_ready_seam
mk_pass "pass 1" changed
MK_RAN="$(cd "$E2E_DIR" && pwd -P)/trust-ran"
e2e_plugin_copy commands/merge.md "$(awk -v f="$MK_RAN" '{ print } $0 == "# MARKERTRUST_GATE_BEGIN" { print "printf x >> " f; print "sleep 40" }' "$E2E_PLUGIN_DIR/commands/merge.md")"
mk_user '.flow.factory.nextBudgetSeconds = 12'
mk_label9
MK_T0=$(mk_now)
mk_pass "pass 2" same
MK_T1=$(mk_now)
# Pass 2's own output, before any later command replaces it.
e2e_expect_equal 0 "$(mk_mrf_count)" "pass 2: MARKER_READ_FAILED lines"
e2e_expect_no_out "WARN marker_trust_unavailable"
MK_EL=$(mk_secs "$MK_T0" "$MK_T1")
e2e_expect_equal x "$(cat "$MK_RAN" 2>/dev/null)" "pass 2: the trust block ran once"
e2e_expect_equal yes "$(mk_under "$MK_EL" 15)" "pass 2 ends under 15 s"
mk_label9_checks "pass 2"
mk_epy "print('after 2', count('marker_read_failed'), rows(), job()['state'])"
e2e_expect_line "after 2 0 none ready"
printf 'measured: pass 2 took %s s\n' "$MK_EL" | fe_art
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-S8c
if mk_run MK-S8c; then
_flow_test_begin "factory next: a lasting trust block failure keeps one line with the lists readable, then recovers (MK-S8c)"
# Source: plan W6-1 MK-S8c; design-step F-24 (the fingerprint's trust key is
# unreadable, so the event is raised; marker_read_ok only when the lists
# and the trust block both worked) and F-16 (one marker_read_failed line,
# its since kept).
mk_ready mk-s8c-trust-lasting "job 7 in ready with the engine's pair; pass 1 stores sync_seen; passes 2 and 3 with the lists readable and merge.md without # MARKERTRUST_GATE_END -> one marker_read_failed line, no marker_read_ok, both passes print the same since; pass 4 with a whole install -> one marker_read_ok line, status prints no MARKER_READ_FAILED" pair
mk_ready_seam
mk_pass "pass 1" changed
e2e_plugin_copy commands/merge.md "$(awk '$0 != "# MARKERTRUST_GATE_END"' "$E2E_PLUGIN_DIR/commands/merge.md")"
mk_pass "pass 2" same
e2e_expect_equal 1 "$(mk_mrf_count)" "pass 2: MARKER_READ_FAILED lines"
MK_T2=$(jq -r 'select(.type == "marker_read_failed") | .since' "$MK_J/events.jsonl" 2>/dev/null | head -n 1)
fe_mask_text "$MK_T2" "<t2>"
e2e_expect_out "MARKER_READ_FAILED job=issue-7-j1 since=$MK_T2 why=trust_block_unreadable"
mk_pass "pass 3" same
e2e_expect_out "MARKER_READ_FAILED job=issue-7-j1 since=$MK_T2 why=trust_block_unreadable"
mk_epy "print('after 3', count('marker_read_failed'), count('marker_read_ok'))"
e2e_expect_line "after 3 1 0"
e2e_plugin_copy commands/merge.md "$(cat "$E2E_PLUGIN_DIR/commands/merge.md")"
mk_pass "pass 4" same
mk_epy "print('after 4', count('marker_read_failed'), count('marker_read_ok'), rows(), job()['state'])"
e2e_expect_line "after 4 1 1 none ready"
e2e_run_bin bin/flow-factory.sh status
e2e_expect_no_out "MARKER_READ_FAILED"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-S9
if mk_run MK-S9; then
_flow_test_begin "factory wait: a ready job's marker change wakes wait; a lasting failure does not; a change during the failure wakes it at recovery (MK-S9)"
# Source: plan W6-1 MK-S9; design-step F-24 (wait's read-only sync makes the
# same reads, appends no read line and records no trust lookup; a ready job
# whose read failed gets no fingerprint; one with no start-read result takes
# the start baseline, its sync_seen, at its first later read) and F-15
# (Pass.trust() prints and writes nothing; only next records it); plan 1c
# B16 (WOKE github_change job=<key>, WAIT_TIMEOUT max_seconds=<n>).
mk_ready mk-s9-wait "job 7 in ready with the engine's pair; a next pass stores sync_seen; wait --max-seconds 10 with nothing changed and trust-resolved.json removed -> WAIT_TIMEOUT, no TRUST line, trust-resolved.json not written again; the engine's resolution then edited -> wait wakes with WOKE github_change job=issue-7-j1" pair
mk_ready_seam
mk_pass "pass 1" changed
# next recorded the lookup in F/trust-resolved.json; with the file taken
# away, a wait that recorded the lookup would write it again.
e2e_expect_equal present "$([ -f "$MK_F/trust-resolved.json" ] && echo present || echo absent)" "pass 1: trust-resolved.json"
rm -f "$MK_F/trust-resolved.json"
fe_e "$MK_FIX" wait --max-seconds 10
e2e_expect_equal "0 WAIT_TIMEOUT max_seconds=10" "$E2E_RC $(printf '%s\n' "$E2E_OUT" | tail -n 1)" "no change: wait's exit status and last line ($E2E_ERR)"
e2e_expect_no_out "WOKE"
e2e_expect_no_out "TRUST"
e2e_expect_err_lacks "TRUST"
e2e_expect_equal absent "$([ -f "$MK_F/trust-resolved.json" ] && echo present || echo absent)" "no change: trust-resolved.json after wait"
mk_epy "gh('api', '--method', 'PATCH', 'repos/flow-e2e/scratch/issues/comments/$(mk_sid)', '-f', 'body=<!-- FLOW_FACTORY job=issue-7-j1 event=issue-7-j1-27-2 -->\nResolved in another way.\n<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[] ESCALATED:[] DISPUTED:[] -->')"
e2e_expect_line "gh PATCH exit 0"
fe_e "$MK_FIX" wait --max-seconds 10
e2e_expect_equal "0 WOKE github_change job=issue-7-j1" "$E2E_RC $(printf '%s\n' "$E2E_OUT" | tail -n 1)" "an edited marker: wait's exit status and last line ($E2E_ERR)"
fe_art_state 7
mk_ready mk-s9b-failing "job 7 in ready with the engine's pair; a next pass stores sync_seen; the reviews list fails and one failing next pass prints MARKER_READ_FAILED; wait --max-seconds 10 -> WAIT_TIMEOUT, no WOKE github_change, no read line appended; wait --max-seconds 60 while a background step waits for two more reviews-list calls, adds a MEMBER review marker after the engine's and only then turns the failure off -> WOKE github_change job=issue-7-j1" pair
mk_ready_seam
mk_pass "pass 1" changed
fe_world_knob reviews_list_fails '[12]'
mk_pass "failing pass" same
e2e_expect_equal 1 "$(mk_mrf_count)" "the failing pass: MARKER_READ_FAILED lines"
MK_L0=$(wc -l < "$MK_J/events.jsonl" | tr -d ' ')
fe_e "$MK_FIX" wait --max-seconds 10
e2e_expect_equal "0 WAIT_TIMEOUT max_seconds=10" "$E2E_RC $(printf '%s\n' "$E2E_OUT" | tail -n 1)" "during the failure: wait's exit status and last line ($E2E_ERR)"
e2e_expect_no_out "WOKE github_change"
e2e_expect_equal "$MK_L0" "$(wc -l < "$MK_J/events.jsonl" | tr -d ' ')" "during the failure: events.jsonl lines after wait"
MK_C0=$(mk_reviews_calls 12)
fe_bg w fe_e "$MK_FIX" wait --max-seconds 60
fe_wait_for 30 "[ \"\$(mk_reviews_calls 12)\" -ge $((MK_C0 + 2)) ]"
fe_world_review 12 member1 "$MK_REV_LINE2"
fe_world_assoc member1 MEMBER
fe_world_knob reviews_list_fails '[]'
fe_bg_wait w 90
e2e_expect_equal "0 WOKE github_change job=issue-7-j1" "$(cat "$E2E_DIR/bg-w.rc" 2>/dev/null) $(tail -n 1 "$E2E_DIR/bg-w.out" 2>/dev/null)" "at recovery: wait's exit status and last line"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-S11
if mk_run MK-S11; then
_flow_test_begin "factory next: a trusted comment whose body is null is a change and parks the job as unparseable (MK-S11)"
# Source: plan W6-1 MK-S11; design-step F-24 (an item whose body is not a
# string counts in the digest, with no traceback) and F-16 (unparseable);
# T row 38.
mk_ready mk-s11-null-body "job 7 in ready with the engine's pair; pass 1 stores sync_seen; a MEMBER PR comment whose body the world answers as null is added; pass 2 -> github_change, no traceback, row 38 with resolution reason unparseable" pair
mk_ready_seam
mk_pass "pass 1" changed
fe_world_pr_comment 12 member1 "$MK_RES_LINE2"
fe_world_knob null-body "$FE_WORLD_LAST_ID"
fe_world_assoc member1 MEMBER
mk_pass "pass 2" changed
mk_epy "print('after 2', rows(), job()['state'])"
e2e_expect_line "after 2 38 needs_human"
mk_fm "(d.get('resolution') or {}).get('reason')"
e2e_expect_line "fm 1 unparseable"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-S12
if mk_run MK-S12; then
_flow_test_begin "factory next: a trusted body merge selects but the cycle-line grammar refuses is a change and parks the job (MK-S12)"
# Source: plan W6-1 MK-S12; design-step F-24 (the digest selects with merge's
# own pattern, is_marker, never the strict parser) and F-16 (foreign); MK-A9
# (merge reads <!-- FLOW_RESOLUTION_CYCLE:9 ESCALATED:[F1] as a marker).
mk_ready mk-s12-merge-selects "job 7 in ready with the engine's pair; pass 1 stores sync_seen; a MEMBER comment <!-- FLOW_RESOLUTION_CYCLE:9 ESCALATED:[F1] is added; pass 2 -> github_change, row 38, resolution reason foreign" pair
mk_ready_seam
mk_pass "pass 1" changed
fe_world_pr_comment 12 member1 '<!-- FLOW_RESOLUTION_CYCLE:9 ESCALATED:[F1]'
fe_world_assoc member1 MEMBER
mk_pass "pass 2" changed
mk_epy "print('after 2', rows(), job()['state'])"
e2e_expect_line "after 2 38 needs_human"
mk_fm "(d.get('resolution') or {}).get('reason')"
e2e_expect_line "fm 1 foreign"
fe_art_state 7
fi

# ---------------------------------------------------------------- MK-S13
if mk_run MK-S13; then
_flow_test_begin "factory sync: a ready job whose marker read the budget skipped gets no fingerprint (MK-S13)"
# Source: plan W6-1 MK-S13; design-step F-24 (every issue read before any
# marker read; a job whose read was skipped for the budget gets no
# fingerprint, sync_fingerprint None) and F-15 (Pass.gh's limit); the Pass
# is built as wait builds it (executor.py _Waiter.github). The first call,
# with no hang, is the control: both jobs read, job 8's fingerprint a
# string.
mk_ready mk-s13-skip "jobs 7 (PR 12) and 8 (PR 13) in ready with their pairs; a direct read-only sync with no hang -> job 8 has an issue entry and a fingerprint; then nextBudgetSeconds 9 and job 7's reviews-list call answered hang 7 -> job 8 has an issue entry and sync_fingerprint None" pair
mk_job2 8 13 ready pair
read -r -d '' MK_S13_PY <<'PY' || true
import time
import _flow_factory_next as fnext
t0 = time.time()
p = fnext.Pass(P, 'interactive', t0)
p.scanned = jobs.jobs(P)
p.sync_due = True
p.sync(read_only=True)
print('entry8', 8 in p.issue_sync)
job8 = [j for n, j in p.scanned if n == 8][0]
fp = None
if 8 in p.issue_sync:
    jp = fnext.JobPass(p, 8, job8, holds=0, open_jobs=0)
    fp = jp.sync_fingerprint(digest=jp.issue_set_data(p.issue_sync[8]['snapshot'])['digest'])
print('fp8', 'None' if fp is None else ('string' if isinstance(fp, str) else type(fp).__name__))
print('took %.1f' % (time.time() - t0))
PY
mk_epy "$MK_S13_PY"
e2e_expect_line "entry8 True"
e2e_expect_line "fp8 string"
MK_KEY=$(mk_reviews_key 12)
e2e_expect_equal 'api_--paginate_--slurp_repos_flow-e2e_scratch_pulls_12_reviews?per_page=100' "$MK_KEY" "the reviews-list call's key in the first run's log"
mk_user '.flow.factory.nextBudgetSeconds = 9'
fe_gh "$MK_KEY" 'hang 7'
MK_C13=$(mk_reviews_calls 13)
mk_epy "$MK_S13_PY"
e2e_expect_line "entry8 True"
e2e_expect_line "fp8 None"
e2e_expect_equal "$MK_C13" "$(mk_reviews_calls 13)" "no reviews-list call for job 8's PR 13 in the budget run"
rm -f "$E2E_BIN/fe-gh/$MK_KEY.json"
fi

# ---------------------------------------------------------------- MK-S13b
if mk_run MK-S13b; then
_flow_test_begin "factory wait: a ready job the budget skipped at the start takes its sync_seen as baseline, so a change made meanwhile wakes wait (MK-S13b)"
# Source: plan W6-1 MK-S13b; design-step F-24 (a ready job with a PR and no
# start-read result, for a skip as for a failure, takes at its first later
# read the baseline a start read would take: its sync_seen) and F-15.
mk_ready mk-s13b-skip-wait "jobs 7 (PR 12) and 8 (PR 13) in ready with their pairs; a next pass stores both sync_seen; then nextBudgetSeconds 9 and job 7's reviews-list call answered hang 7; wait --max-seconds 60 while a background step waits for two more PR-12 reviews-list calls, adds a MEMBER resolution marker on PR 13 after the engine's, then removes the hang -> WOKE github_change job=issue-8-j1" pair
mk_ready_seam
mk_job2 8 13 ready pair
mk_pass "pass 1" changed
e2e_expect_equal set "$(jq -r 'if .sync_seen == null then "null" else "set" end' "$MK_F/jobs/issue-8/job.json")" "pass 1: job 8's sync_seen"
MK_KEY=$(mk_reviews_key 12)
mk_user '.flow.factory.nextBudgetSeconds = 9'
fe_gh "$MK_KEY" 'hang 7'
MK_C0=$(mk_reviews_calls 12)
MK_C13=$(mk_reviews_calls 13)
fe_bg w fe_e "$MK_FIX" wait --max-seconds 60
fe_wait_for 30 "[ \"\$(mk_reviews_calls 12)\" -ge $((MK_C0 + 2)) ]"
MK_SKIPPED=$([ "$(mk_reviews_calls 13)" = "$MK_C13" ] && echo yes || echo no)
printf 'issue 8 start read skipped (no PR 13 reviews-list call before the change): %s\n' "$MK_SKIPPED" | fe_art
fe_world_pr_comment 13 member1 "$MK_RES_LINE2"
fe_world_assoc member1 MEMBER
rm -f "$E2E_BIN/fe-gh/$MK_KEY.json"
fe_bg_wait w 90
e2e_expect_equal "0 WOKE github_change job=issue-8-j1" "$(cat "$E2E_DIR/bg-w.rc" 2>/dev/null) $(tail -n 1 "$E2E_DIR/bg-w.out" 2>/dev/null)" "wait's exit status and last line"
e2e_expect_equal yes "$MK_SKIPPED" "issue 8's start read was skipped (the case discriminates)"
fe_art_state 7
fe_art_state 8
fi

# ---------------------------------------------------------------- MK-T11
if mk_run MK-T11; then
_flow_test_begin "factory next: merge's trust block runs once per pass, and only when a ready job has a PR (MK-T11)"
# Source: plan W6-1 MK-T11; design-step F-15 (Pass.trust() resolves at most
# once per pass, kept for the pass) and F-24 (Pass.sync calls it only when
# a ready job has a PR); references/factory-transitions.json: needs_human's
# rows read no marker_agreement (rows 31b and 38 do, from sync and ready).
# mk_t11_copy — the engine's install a copy whose merge.md trust block first
# appends x to a file of the scenario's folder (a literal path: the block
# runs in a fixed environment).
mk_t11_copy() {
  MK_RAN="$(cd "$E2E_DIR" && pwd -P)/trust-ran"
  e2e_plugin_copy commands/merge.md "$(awk -v f="$MK_RAN" '{ print } $0 == "# MARKERTRUST_GATE_BEGIN" { print "printf x >> " f }' "$E2E_PLUGIN_DIR/commands/merge.md")"
}
mk_ready mk-t11a-once "(a) jobs 7 (PR 12) and 8 (PR 13) in ready with their pairs, sync due; one next pass -> the file holds exactly one x" pair
mk_ready_seam
mk_job2 8 13 ready pair
mk_t11_copy
mk_pass "pass 1" changed
e2e_expect_equal x "$(cat "$MK_RAN" 2>/dev/null)" "(a) the trust block's runs"
mk_eng mk-t11b-none "(b) only job 7, in needs_human with PR 12, sync due; one next pass -> the file is absent" needs_human "d['reason'] = 'attempts_exhausted'; d['blocked_stage'] = 'build'"
fe_ready_sync 7 12 "$MK_H"
mk_t11_copy
mk_next
e2e_expect_equal 0 "$E2E_RC" "(b) pass 1's exit status ($E2E_ERR)"
e2e_expect_equal yes "$(/usr/bin/grep -q 'repos/flow-e2e/scratch/issues/7/events' "$E2E_BIN/fe-gh-calls.log" && echo yes || echo no)" "(b) the sync ran"
e2e_expect_equal absent "$([ -e "$MK_RAN" ] && echo present || echo absent)" "(b) the trust block's file"
fi

# An id that names no scenario is reported in a scenario of its own, so the
# failure has an artifact to go to even when no scenario ran.
_mk_unknown=""
for _mk_id in ${MK_ONLY:-}; do
  case "$_mk_ran" in *" $_mk_id "*) ;; *) _mk_unknown="$_mk_unknown $_mk_id" ;; esac
done
if [ -n "$_mk_unknown" ]; then
  _flow_test_begin "MK_ONLY names only scenarios of this file"
  e2e_new mk-only-unknown-id
  e2e_describe "MK_ONLY='${MK_ONLY}' names ids that are not scenarios of this file:$_mk_unknown"
  for _mk_id in $_mk_unknown; do
    _e2e_result fail "MK_ONLY names $_mk_id, which is not a scenario of this file"
  done
fi
