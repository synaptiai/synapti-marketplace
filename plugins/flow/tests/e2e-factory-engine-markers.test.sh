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
mk_fence() { e2e_run_fence "$MERGE_MD" "$MK_LEDGER_FENCE" 7; }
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
