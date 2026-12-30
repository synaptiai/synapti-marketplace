# shellcheck shell=bash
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
