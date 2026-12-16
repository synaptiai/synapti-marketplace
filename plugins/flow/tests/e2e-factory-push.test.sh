# shellcheck shell=bash
# The engine's pull request write (design-step E-15; spec.md "PR body bytes",
# "Outbox kinds" and the risk-map rows "the PR body", "adoption of an
# existing PR", "the body pair of the pr_create literal" and "the pr_edit
# look-first"): the PR body assembly and its cleaning
# (bin/_flow_factory_pr_text.py), the outbox kinds pr_create and pr_edit,
# run_recorded and the look-first of both kinds, run in isolation through
# fe_py against the stateful gh stand-in, whose bare origin sits beside the
# world file. Later tasks add the push and the rows that make these writes.
#
# Ways it can be wrong, written down before the code:
#   PU1  the 60,000-character cut of clean_post is applied to the PR body,
#        so a long body loses its last line, `Closes #<job>` included
#   PU2  `Closes #<job issue>` is broken, or a closing reference to another
#        issue (`#M`, `owner/repo#K`, an issue URL) is kept, so the PR closes
#        that issue at merge; the keyword is read without its colon form or
#        without a line break after it
#   PU3  the job's own issue is decided by a prefix (`#70` kept for job 7),
#        by the number alone (`octo/other#7` kept), or every `owner/repo#K`
#        and issue URL is broken, the job's own included
#   PU4  a forged engine marker in the worker text is left intact, a mention
#        is left unfenced, a backtick is left unescaped, or the mention fence
#        is one backtick long beside an escaped code span
#   PU5  an assembled body over 65,536 characters reaches gh
#   PU6  the body reaches gh as the file rather than as the hashed bytes on
#        standard input, or the body pair sits before `-F draft=true`, so
#        gh gets two body fields and the PR is not a draft
#   PU7  every 4xx answer is read as write_failed (a new POST every pass),
#        or the 4xx rule reaches other kinds than pr_create and pr_edit
#   PU8  the adoption after a lost answer matches the exact intent id, so
#        the engine's own PR is refused; or a fork's PR, or a PR whose marker
#        names another job, is adopted
#   PU9  the pr_edit look-first compares the whole body, whose line 1 names
#        the item's own intent, so a lost answer always gives a second
#        PATCH; or it accepts a marker naming any intent of the job
#   PU10 a rule changed while the cleaning moved into its own module
#        (e2e-factory-github, -intake and -spec pin today's comment cleaning)
#
# Every expected value is written out by hand from the design-step or spec
# line named in each scenario's description; none comes from the module.
#
# PU_ONLY=<id> or "<id> <id> ..." runs only those scenarios.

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

# PU_ONLY="<id> <id> ..." runs only those scenarios; an id that names no
# scenario fails the file.
_pu_ran=" "
pu_run() {
  [ -z "${PU_ONLY:-}" ] || case " $PU_ONLY " in *" $1 "*) ;; *) return 1 ;; esac
  _pu_ran="$_pu_ran$1 "
}

# pu_start <name> <description> — a scratch repository whose origin is the
# local bare repository beside the world file (so the world reads a PR's
# head from it), the world (engine login flow-e2e-engine, repository
# flow-e2e/scratch, open issue 7), the probe record, and job issue-7-j1 in
# open_pr on branch feature/issue-7-x-2 with base main (fe_job).
pu_start() {
  fe_new "$1"
  e2e_describe "$2"
  e2e_repo main
  # The origin first: fe_world_new names the repository in the origin's
  # config, and a remote with that key and no URL cannot be added after.
  fe_origin_local
  fe_world_new flow-e2e-engine flow-e2e/scratch
  fe_record
  fe_world_issue 7 "Add a port setting" "The service needs a port setting."
  fe_job 7 open_pr
}

# pu_push — a new commit pushed with plain git to feature/issue-7-x-2 of the
# bare origin; its SHA is masked as <pushed> and kept in PU_SHA.
pu_push() {
  printf 'work\n' > "$E2E_REPO/work.txt"
  _fe_in_scratch git add work.txt
  _fe_in_scratch git commit -q -m work
  _fe_in_scratch git push -q origin "HEAD:refs/heads/feature/issue-7-x-2" \
    || _e2e_result fail "pu_push pushed feature/issue-7-x-2 to the bare origin"
  PU_SHA=$(git -C "$E2E_REPO" rev-parse HEAD)
  export PU_SHA
  fe_mask_text "$PU_SHA" "<pushed>"
  printf 'pushed feature/issue-7-x-2 to the bare origin\n' | _e2e_art
}

# The Python every scenario starts with.
read -r -d '' PU_PRE <<'PY' || true
import sys
sys.dont_write_bytecode = True
import json, os
import _flow_factory as ff
import _flow_factory_jobs as jobs
import _flow_factory_github as G
try:
    import _flow_factory_pr_text as T
except ImportError as e:
    # Each scenario then fails at its own first call of the module.
    print('no pr_text module: %s' % e)
    T = None
from _flow_factory import Refused, StageFails
P = jobs.resolve()
REPO = 'flow-e2e/scratch'
JD = os.path.join(P.fdir, 'jobs', 'issue-7')
OUT = os.path.join(JD, 'outbox')
GH = ff.which_real('gh')
LOGIN = 'flow-e2e-engine'
BRANCH = 'feature/issue-7-x-2'
SHA = os.environ.get('PU_SHA')
WORLD_DIR = os.path.dirname(os.environ['FE_WORLD'])
# design-step E-15 and spec.md "PR body bytes": the fixed sentence, copied here.
SENTENCE = ("The only check this branch could not change is the base-branch gate command list "
            "(`gate.commands`); every other check, including this job's acceptance evidence, was "
            "written by the job's own worker.")
def J():
    return jobs.read_job(P, 7)
def save(job):
    with jobs.job_lock(P, 7):
        jobs.write_job(P, job)
def world():
    with open(os.environ['FE_WORLD'], encoding='utf-8') as fh:
        return json.load(fh)
def set_world(f):
    w = world()
    f(w)
    with open(os.environ['FE_WORLD'], 'w', encoding='utf-8') as fh:
        json.dump(w, fh)
def knob(k, v):
    set_world(lambda w: w['knobs'].__setitem__(k, v))
def methods():
    return [p['method'] + ' ' + p['path'] for p in world()['posts']]
def creates():
    try:
        with open(os.path.join(WORLD_DIR, 'pulls-create.jsonl'), encoding='utf-8') as fh:
            return [json.loads(ln) for ln in fh]
    except OSError:
        return []
def events(t=None):
    out = []
    with open(os.path.join(JD, 'events.jsonl'), encoding='utf-8') as fh:
        for ln in fh:
            d = json.loads(ln)
            if t is None or d.get('type') == t:
                out.append(d)
    return out
def item(i):
    with open(os.path.join(OUT, i + '.json'), encoding='utf-8') as fh:
        return json.load(fh)
def body_of(i):
    with open(os.path.join(OUT, item(i)['body_file']), 'rb') as fh:
        return fh.read()
def tiers(key):
    return 'journal'
def record(job, kind, argv, body, key, row='21'):
    with jobs.job_lock(P, 7):
        return G.record_job_intent(P, job, row, kind, argv, body, key, True, repo=REPO)
def create(job, body, title='Add a port setting'):
    return record(job, 'pr_create', G.literal_pr_create(REPO, BRANCH, 'main', title), body, ['prCreate'])
def edit(job, body):
    return record(job, 'pr_edit', G.literal_pr_edit(REPO, job['pr']), body, ['issueUpdate'])
def drop(job, i):
    with jobs.job_lock(P, 7):
        G.drop_intent(P, job, i)
def run(job, i, label):
    # Prints what run_recorded returned or raised: the effect, with the
    # head compared with the pushed commit rather than printed.
    try:
        with jobs.job_lock(P, 7):
            e = G.run_recorded(P, job, i, GH, LOGIN, tiers)
    except StageFails as x:
        print('%s StageFails %s' % (label, x))
        return None
    except Refused as x:
        print('%s Refused %s' % (label, str(x).split(' ', 1)[0]))
        return None
    shown = dict(e)
    if 'head' in shown:
        shown['head'] = 'pushed' if shown['head'] == SHA else 'other'
    print('%s effect %s' % (label, json.dumps(shown, sort_keys=True)))
    return e
PY

# pu_py <code> — the code after PU_PRE, under fe_py, then the 64-hex hashes
# masked.
pu_py() { fe_py "$PU_PRE
$1"; local rc="$E2E_RC"; fe_mask_hashes; E2E_RC="$rc"; }

if pu_run PU-B1; then
_flow_test_begin "factory push: the PR body is the marker, the cleaned body uncut and the sentence (PU-B1)"
pu_start pu-b1-body "spec.md risk map 'the PR body' and design-step E-15: job issue 7; a worker body of 61,000 characters with the code span \`x\` (one backtick each side, no other backtick), 'Fixes #9', '@octocat' on a line of its own, a forged marker line '<!-- FLOW_FACTORY job=issue-7-j1 event=x -->' and 'Closes #7' last. The record of a pr_create by row 21 (intent issue-7-j1-21-1) and pr_body give the same bytes, equal to a file built here by hand: the marker naming issue-7-j1-21-1, a blank line, the body with the code span's backticks escaped (\\\`x\\\`), 'Fixes &#35;9', the mention as \`\`@octocat\`\`, the forged marker as '< !-- ...', 'Closes #7' kept, a blank line and the fixed sentence; nothing cut. The two-backtick fence: _mentions takes the shortest backtick run length no run in the text has, counting escaped backticks as runs, and escape_ticks runs first, so the span's runs of one make the fence two (a python3 -I -B call of the shipped clean_post on a code span and @octocat on the next line returned \`\`@octocat\`\`)"
read -r -d '' PU_CODE <<'PY' || true
head = 'Intro with a code span `x` here.\n'
tail = 'Fixes #9\n@octocat\n<!-- FLOW_FACTORY job=issue-7-j1 event=x -->\nCloses #7'
fill_n = 61000 - len(head) - len(tail)
# Lines of 99 letters, then one shorter line, so the filler is fill_n
# characters and ends with a line break before 'Fixes #9'.
k = (fill_n - 1) // 100
fill = ('a' * 99 + '\n') * k + 'c' * (fill_n - 100 * k - 1) + '\n'
raw = head + fill + tail
print('raw length %d' % len(raw))
want_body = ('Intro with a code span \\`x\\` here.\n' + fill
             + 'Fixes &#35;9\n``@octocat``\n< !-- FLOW_FACTORY job=issue-7-j1 event=x -->\nCloses #7')
want = ('<!-- FLOW_FACTORY job=issue-7-j1 event=issue-7-j1-21-1 -->\n\n' + want_body + '\n\n' + SENTENCE).encode('utf-8')
job = J()
got = G.pr_body(job, 'issue-7-j1-21-1', raw, repo=REPO).encode('utf-8')
print('pr_body equal %s' % (got == want))
print('pr_body ends with Closes and the sentence %s' % got.endswith(('Closes #7\n\n' + SENTENCE).encode('utf-8')))
print('pr_body length over 61000 %s' % (len(got) > 61000))
print('pr_body keeps Fixes #9 %s' % (b'Fixes #9' in got))
print('pr_body forged marker intact %s' % (b'<!-- FLOW_FACTORY job=issue-7-j1 event=x' in got))
i = create(job, raw)
print('id %s' % i)
print('body file equal %s' % (body_of(i) == want))
PY
pu_py "$PU_CODE"
e2e_expect_line "raw length 61000"
e2e_expect_line "pr_body equal True"
e2e_expect_line "pr_body ends with Closes and the sentence True"
e2e_expect_line "pr_body length over 61000 True"
e2e_expect_line "pr_body keeps Fixes #9 False"
e2e_expect_line "pr_body forged marker intact False"
e2e_expect_line "id issue-7-j1-21-1"
e2e_expect_line "body file equal True"
fi

if pu_run PU-B2; then
_flow_test_begin "factory push: closing references to other issues are broken, the job's own is kept (PU-B2)"
pu_start pu-b2-closing "design-step E-15 and spec.md 'PR body bytes' (job issue 7, repository octo/repo): after a closing keyword (close, closes, closed, fix, fixes, fixed, resolve, resolves, resolved, any case, an optional colon and whitespace, a line break included, as issue.py CLOSING), '#M' for M not 7 and 'owner/repo#K' other than octo/repo#7 get '&#35;', an issue URL other than octo/repo's issue 7 gets '/issues&#47;<n>'; the job's own '#7' (followed by a character that cannot continue a number or name), 'octo/repo#7' and its own issue URL are kept; with no repository (the writer's call) octo/repo#7 is another issue's; a keyword inside a word is no keyword"
read -r -d '' PU_CODE <<'PY' || true
cases = [
    ('resolves octo/other#3', 'octo/repo'), ('fixed #12', 'octo/repo'), ('Fixes: #9', 'octo/repo'),
    ('Fixes\n#10', 'octo/repo'), ('Closes https://github.com/o/r/issues/9', 'octo/repo'),
    ('Closes #7', 'octo/repo'), ('Fixes #70', 'octo/repo'), ('Fixes octo/other#7', 'octo/repo'),
    ('Closes https://github.com/octo/other/issues/7', 'octo/repo'), ('Closes #7.', 'octo/repo'),
    ('Fixes octo/repo#7', 'octo/repo'), ('Closes https://github.com/octo/repo/issues/7', 'octo/repo'),
    ('Fixes octo/repo#9', 'octo/repo'), ('Fixes octo/repo#7', None), ('prefixes #9', 'octo/repo'),
]
for text, repo in cases:
    print('clean %s %s => %s' % (repo, json.dumps(text), json.dumps(T.clean_pr_text(text, 7, repo))))
PY
pu_py "$PU_CODE"
e2e_expect_line 'clean octo/repo "resolves octo/other#3" => "resolves octo/other&#35;3"'
e2e_expect_line 'clean octo/repo "fixed #12" => "fixed &#35;12"'
e2e_expect_line 'clean octo/repo "Fixes: #9" => "Fixes: &#35;9"'
e2e_expect_line 'clean octo/repo "Fixes\n#10" => "Fixes\n&#35;10"'
e2e_expect_line 'clean octo/repo "Closes https://github.com/o/r/issues/9" => "Closes https://github.com/o/r/issues&#47;9"'
e2e_expect_line 'clean octo/repo "Closes #7" => "Closes #7"'
e2e_expect_line 'clean octo/repo "Fixes #70" => "Fixes &#35;70"'
e2e_expect_line 'clean octo/repo "Fixes octo/other#7" => "Fixes octo/other&#35;7"'
e2e_expect_line 'clean octo/repo "Closes https://github.com/octo/other/issues/7" => "Closes https://github.com/octo/other/issues&#47;7"'
e2e_expect_line 'clean octo/repo "Closes #7." => "Closes #7."'
e2e_expect_line 'clean octo/repo "Fixes octo/repo#7" => "Fixes octo/repo#7"'
e2e_expect_line 'clean octo/repo "Closes https://github.com/octo/repo/issues/7" => "Closes https://github.com/octo/repo/issues/7"'
e2e_expect_line 'clean octo/repo "Fixes octo/repo#9" => "Fixes octo/repo&#35;9"'
e2e_expect_line 'clean None "Fixes octo/repo#7" => "Fixes octo/repo&#35;7"'
e2e_expect_line 'clean octo/repo "prefixes #9" => "prefixes #9"'
fi

if pu_run PU-B3; then
_flow_test_begin "factory push: the title is out/pr.md line 2 cleaned the same way (PU-B3)"
pu_start pu-b3-title "design-step E-15: the title is out/pr.md line 2 without '# ', cleaned as the body is. An out/pr.md whose line 2 is '# Add @team support' read with read_pr_md gives 'Add @team support', cleaned to 'Add \`@team\` support' (no backtick in the text, so the fence is one backtick); the pr_create literal carries it as '-f title=Add \`@team\` support' before '-F draft=true'"
read -r -d '' PU_CODE <<'PY' || true
import _flow_factory_spec as spec
pr = os.path.join(os.environ['E2E_DIR'], 'pr.md')
with open(pr, 'w', encoding='utf-8') as fh:
    fh.write('<!-- factory-pr job=issue-7-j1 -->\n# Add @team support\n\nCloses #7\n')
title, _ = spec.read_pr_md(pr, 'issue-7-j1')
cleaned = T.clean_pr_text(title, 7, REPO)
print('title %s' % json.dumps(cleaned))
print('literal %s' % json.dumps(G.literal_pr_create(REPO, BRANCH, 'main', cleaned)))
PY
pu_py "$PU_CODE"
e2e_expect_line 'title "Add `@team` support"'
e2e_expect_line 'literal ["gh", "api", "--method", "POST", "repos/flow-e2e/scratch/pulls", "-f", "head=feature/issue-7-x-2", "-f", "base=main", "-f", "title=Add `@team` support", "-F", "draft=true"]'
fi

if pu_run PU-B4; then
_flow_test_begin "factory push: an assembled body over 65,536 characters is refused before gh (PU-B4)"
pu_start pu-b4-size "design-step E-15 'Size': an assembled body over 65,536 characters raises StageFails('pr_md_invalid too_large') before any gh call. The overhead is computed here from the marker of issue-7-j1-21-1, two blank-line joins and the sentence; a worker body of 65,536 - overhead + 1 letters raises it when the pr_create is recorded, leaving no item, no intent_recorded line and no gh call; one of 65,536 - overhead letters (exactly 65,536 assembled) is recorded"
read -r -d '' PU_CODE <<'PY' || true
mark = '<!-- FLOW_FACTORY job=issue-7-j1 event=issue-7-j1-21-1 -->'
overhead = len(mark) + 2 + 2 + len(SENTENCE)
job = J()
try:
    create(job, 'a' * (65536 - overhead + 1))
    print('over recorded')
except StageFails as x:
    print('over StageFails %s' % x)
print('items %d' % len([f for f in (os.listdir(OUT) if os.path.isdir(OUT) else []) if f.endswith('.json')]))
print('records %d' % len([d for d in (events('intent_recorded') if os.path.exists(os.path.join(JD, 'events.jsonl')) else [])]))
print('posts %d' % len(world()['posts']))
i = create(job, 'a' * (65536 - overhead))
print('at limit %s %d' % (i, len(body_of(i).decode('utf-8'))))
PY
pu_py "$PU_CODE"
e2e_expect_line "over StageFails pr_md_invalid too_large"
e2e_expect_line "items 0"
e2e_expect_line "records 0"
e2e_expect_line "posts 0"
e2e_expect_line "at limit issue-7-j1-21-1 65536"
fi

if pu_run PU-K1; then
_flow_test_begin "factory push: pr_create ends in the body pair and gh gets draft=true and the body on stdin (PU-K1)"
pu_start pu-k1-create "spec.md 'Outbox kinds' and the risk-map row 'the body pair of the pr_create literal': the branch pushed; record_job_intent for pr_create stores gh api --method POST repos/flow-e2e/scratch/pulls -f head=feature/issue-7-x-2 -f base=main -f title=Add a port setting -F draft=true -F body=@<the item's body file>, ref null; run_recorded runs it: the gh world's pulls-create.jsonl line holds draft=true and body=@- and one body field, the PR body is byte-equal to the item's body file, the PR is a draft; the effect is {pr: 8 (one above issue 7, the world's numbering), head: the pushed commit}, and a write_recorded line names the intent"
pu_push
read -r -d '' PU_CODE <<'PY' || true
job = J()
i = create(job, 'Adds the port setting.\n\nCloses #7')
it = item(i)
print('id %s kind %s ref %s' % (i, it['kind'], it['ref']))
print('argv %s' % json.dumps(it['argv'][:-1] + ['body=@<file>' if it['argv'][-1] == 'body=@' + os.path.join(OUT, it['body_file']) else it['argv'][-1]]))
run(job, i, 'run')
c = creates()
print('creates %d' % len(c))
print('create argv %s' % json.dumps(c[0]['argv']))
print('body fields %d' % len([a for a in c[0]['argv'] if a.startswith('body=')]))
pr = world()['pulls'][-1]
print('pr draft %s body equal %s' % (pr['draft'], pr['body'].encode('utf-8') == body_of(i)))
w = events('write_recorded')
print('write_recorded %d %s' % (len(w), w[0]['id'] == i))
PY
pu_py "$PU_CODE"
e2e_expect_line "id issue-7-j1-21-1 kind pr_create ref None"
e2e_expect_line 'argv ["gh", "api", "--method", "POST", "repos/flow-e2e/scratch/pulls", "-f", "head=feature/issue-7-x-2", "-f", "base=main", "-f", "title=Add a port setting", "-F", "draft=true", "-F", "body=@<file>"]'
e2e_expect_line 'run effect {"head": "pushed", "pr": 8}'
e2e_expect_line "creates 1"
e2e_expect_line 'create argv ["api", "--method", "POST", "repos/flow-e2e/scratch/pulls", "-f", "head=feature/issue-7-x-2", "-f", "base=main", "-f", "title=Add a port setting", "-F", "draft=true", "-F", "body=@-"]'
e2e_expect_line "body fields 1"
e2e_expect_line "pr draft True body equal True"
e2e_expect_line "write_recorded 1 True"
fi

if pu_run PU-K2; then
_flow_test_begin "factory push: the pr_edit look-first compares the body after its marker line (PU-K2)"
pu_start pu-k2-edit "design-step E-15 'Look first for pr_edit' and the risk-map row 'the pr_edit look-first': job pr 12, a world PR 12 on the job branch (pushed). A pr_edit recorded and dropped (its intent_recorded line kept); the PR's body set to that item's body file (its marker names the dropped intent); a second pr_edit with the same worker body run with run_recorded: counted sent, effect {pr: 12, head: the pushed commit}, no PATCH, the PR body unchanged. Twin: the PR body equal after line 1 but its line 1 a marker naming a pr_create intent of this job; a third pr_edit: one PATCH, and the PR body is then that item's body file"
pu_push
fe_world_pull 12 feature/issue-7-x-2 flow-e2e-engine write "old body"
read -r -d '' PU_CODE <<'PY' || true
job = J()
job['pr'] = 12
save(job)
job = J()
text = 'Updated body.\n\nCloses #7'
i1 = edit(job, text)
drop(job, i1)
first = body_of(i1).decode('utf-8')
def set_body(b):
    set_world(lambda w: [p.__setitem__('body', b) for p in w['pulls'] if p['number'] == 12])
set_body(first)
i2 = edit(job, text)
run(job, i2, 'replay')
print('patches %d' % methods().count('PATCH repos/flow-e2e/scratch/pulls/12'))
print('body still first %s' % ([p['body'] for p in world()['pulls'] if p['number'] == 12][0] == first))
ic = create(job, text)
drop(job, ic)
set_body(G.marker('issue-7-j1', ic) + '\n' + first.split('\n', 1)[1])
i3 = edit(job, text)
run(job, i3, 'twin')
print('patches %d' % methods().count('PATCH repos/flow-e2e/scratch/pulls/12'))
print('body now third %s' % ([p['body'] for p in world()['pulls'] if p['number'] == 12][0].encode('utf-8') == body_of(i3)))
PY
pu_py "$PU_CODE"
e2e_expect_line 'replay effect {"head": "pushed", "pr": 12}'
e2e_expect_line "patches 0"
e2e_expect_line "body still first True"
e2e_expect_line 'twin effect {"head": "pushed", "pr": 12}'
e2e_expect_line "patches 1"
e2e_expect_line "body now third True"
fi

if pu_run PU-K3; then
_flow_test_begin "factory push: a 4xx answer to a PR write fails the stage, other answers and other kinds stay write_failed (PU-K3)"
pu_start pu-k3-status "design-step E-15 'When the write runs': for pr_create and pr_edit only, a gh exit whose stderr holds (HTTP <status>) with 400 <= status <= 499, not 408 or 429, raises StageFails('pr_write_refused <status>'); any other failure of those kinds, and every failure of every other kind, stays Refused('write_failed ...'). The branch pushed; the world's answer-status-once 422 on a pr_create: StageFails pr_write_refused 422 and no PR; answer-status-once 502 on another pr_create: Refused write_failed; an assign_label recorded with record_job_intent and run with run_recorded under answer-status-once 422: Refused write_failed"
pu_push
read -r -d '' PU_CODE <<'PY' || true
job = J()
knob('answer-status-once', 422)
run(job, create(job, 'Closes #7'), 'create 422')
print('pulls %d' % len(world()['pulls']))
knob('answer-status-once', 502)
run(job, create(job, 'Closes #7'), 'create 502')
knob('answer-status-once', 422)
i = record(job, 'assign_label', G.literal_assign_label(REPO, 7, LOGIN, 'flow:in-progress'), None, ['issueAssign'], row='1')
run(job, i, 'assign 422')
print('pulls %d' % len(world()['pulls']))
PY
pu_py "$PU_CODE"
e2e_expect_line "create 422 StageFails pr_write_refused 422"
e2e_expect_line "create 502 Refused write_failed"
e2e_expect_line "assign 422 Refused write_failed"
e2e_expect_line "pulls 0"
fi

if pu_run PU-A1; then
_flow_test_begin "factory push: after a lost create answer the replay adopts the engine's own PR (PU-A1)"
pu_start pu-a1-adopt "design-step E-15 'Look first for pr_create' and the risk-map row 'adoption of an existing PR': the branch pushed and job head_sha set to the pushed commit (E-12: the push handler sets head_sha); a pr_create run under drop-answer-once: Refused write_failed, and the item dropped as apply drops it; a second pr_create with a new intent id run with run_recorded: the open PR on the branch (same repository, base main, author the engine login, line 1 a marker naming the dropped pr_create intent, head the pushed commit) is adopted: effect {pr: 8, head: the pushed commit}, exactly one PR and one POST in the world"
pu_push
read -r -d '' PU_CODE <<'PY' || true
job = J()
job['head_sha'] = SHA
save(job)
job = J()
knob('drop-answer-once', True)
i1 = create(job, 'Closes #7')
run(job, i1, 'first')
drop(job, i1)
i2 = create(job, 'Closes #7')
print('new id %s' % (i2 != i1))
run(job, i2, 'replay')
print('pulls %d' % len(world()['pulls']))
print('posts %s' % json.dumps(methods()))
PY
pu_py "$PU_CODE"
e2e_expect_line "first Refused write_failed"
e2e_expect_line "new id True"
e2e_expect_line 'replay effect {"head": "pushed", "pr": 8}'
e2e_expect_line "pulls 1"
e2e_expect_line 'posts ["POST repos/flow-e2e/scratch/pulls"]'
fi

if pu_run PU-A2; then
_flow_test_begin "factory push: a fork's PR on the job branch name is not adopted (PU-A2)"
pu_start pu-a2-fork "design-step E-15: an open PR on the branch whose head repository is not this repository fails the adoption rule: StageFails('pr_adopt_refused <n>'). The branch pushed and job head_sha set; PR 20 from the fork F/R on feature/issue-7-x-2 with no marker; a pr_create run with run_recorded: pr_adopt_refused 20, no POST. Twin, so the head-repository check alone decides: PR 20 closed, and PR 22 from the fork F/R on the same branch name, by the engine login, base main, head the pushed commit, whose body starts with this job's marker naming a pr_create intent the job recorded (and dropped); a second pr_create: pr_adopt_refused 22, no POST"
pu_push
fe_world_pull 20 feature/issue-7-x-2 outsider read "from a fork" cross:F/R
read -r -d '' PU_CODE <<'PY' || true
job = J()
job['head_sha'] = SHA
save(job)
job = J()
run(job, create(job, 'Closes #7'), 'create')
print('creates first %d' % len(creates()))
lost = create(job, 'Closes #7')
drop(job, lost)
def fork(w):
    for p in w['pulls']:
        if p['number'] == 20:
            p['state'] = 'closed'
    w['pulls'].append({'number': 22, 'head_ref': BRANCH, 'body': G.marker('issue-7-j1', lost) + '\n\nCloses #7',
                       'state': 'open', 'author': LOGIN, 'isCrossRepository': True, 'head_repo': 'F/R'})
set_world(fork)
run(job, create(job, 'Closes #7'), 'twin')
print('creates twin %d' % len(creates()))
PY
pu_py "$PU_CODE"
e2e_expect_line "create StageFails pr_adopt_refused 20"
e2e_expect_line "creates first 0"
e2e_expect_line "twin StageFails pr_adopt_refused 22"
e2e_expect_line "creates twin 0"
fi

if pu_run PU-A3; then
_flow_test_begin "factory push: a same-repository PR whose marker names another job is not adopted (PU-A3)"
pu_start pu-a3-other-job "design-step E-15: line 1 of an adopted PR's body must be a marker naming this job and a pr_create intent it recorded. The branch pushed and job head_sha set; PR 21 on feature/issue-7-x-2 in this repository, by the engine login, whose body starts with the marker of job issue-8-j1 intent issue-8-j1-21-1; a pr_create run with run_recorded: pr_adopt_refused 21, no POST"
pu_push
fe_world_pull 21 feature/issue-7-x-2 flow-e2e-engine write "$(printf '%s\n\n%s' '<!-- FLOW_FACTORY job=issue-8-j1 event=issue-8-j1-21-1 -->' 'Closes #8')"
read -r -d '' PU_CODE <<'PY' || true
job = J()
job['head_sha'] = SHA
save(job)
job = J()
run(job, create(job, 'Closes #7'), 'create')
print('creates %d' % len(creates()))
PY
pu_py "$PU_CODE"
e2e_expect_line "create StageFails pr_adopt_refused 21"
e2e_expect_line "creates 0"
fi

# An id that names no scenario is reported in a scenario of its own, so the
# failure has an artifact to go to even when no scenario ran.
_pu_unknown=""
for _pu_id in ${PU_ONLY:-}; do
  case "$_pu_ran" in *" $_pu_id "*) ;; *) _pu_unknown="$_pu_unknown $_pu_id" ;; esac
done
if [ -n "$_pu_unknown" ]; then
  _flow_test_begin "PU_ONLY names only scenarios of this file"
  e2e_new pu-only-unknown-id
  e2e_describe "PU_ONLY='${PU_ONLY}' names ids that are not scenarios of this file:$_pu_unknown"
  for _pu_id in $_pu_unknown; do
    _e2e_result fail "PU_ONLY names $_pu_id, which is not a scenario of this file"
  done
fi
