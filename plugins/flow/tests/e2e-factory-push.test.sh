# shellcheck shell=bash
# flow-test: alone
# flow-test: own-part
# The engine's pull request write (design-step E-15; spec.md "PR body bytes",
# "Outbox kinds" and the risk-map rows "the PR body", "adoption of an
# existing PR", "the body pair of the pr_create literal" and "the pr_edit
# look-first"): the PR body assembly and its cleaning
# (bin/_flow_factory_pr_text.py), the outbox kinds pr_create and pr_edit,
# run_recorded and the look-first of both kinds, run in isolation through
# fe_py against the stateful gh stand-in, whose bare origin sits beside the
# world file. The last part runs `next` for the rows that push and write the
# PR (PU-N, PU-R); its own list of ways it can be wrong comes with it. Then
# the person's confirm of a held push and the push call's time limit (PU-H,
# PU-T), with their own list.
# The pin that no other engine push exists (PU-PIN, design-step E-14) comes
# before the end check, with its own list too.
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
#        is one backtick long beside an escaped code span; or worker text
#        that ends inside a block it opened ('<?', '<!' of any kind,
#        '<![CDATA[', '<pre', '<details', '<script', '<style', '<textarea'
#        in any case, or a '~~~' or '```' fence never closed) keeps that
#        opener, so the engine's sentence after it renders as code, collapsed
#        or not at all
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
# The engine push, fgit.push_job_branch (design-step E-12; spec.md risk-map
# rows "the check inside the push", "the pushed commit", "how the push is
# made", "the job write around a push", "the push's config" and "unreadable
# settings at B"), called directly with a local bare origin, the git
# stand-in (fixtures/factory/bin/git) first on PATH:
#   PU11 it relies on the check choose made and does not check again, so a
#        protected commit or a changed clone config is pushed
#   PU12 it checks main_view's H and pushes another sha its caller passed
#   PU13 expect is compared after push_started, or before the protected
#        check, or not at all
#   PU14 the refspec has a `+`, or --force or a lease flag is added, so a
#        remote commit the job lacks is lost
#   PU15 the URL is the clone's remote or the main checkout's pushurl, or
#        the push runs in the clone
#   PU16 push_pending is written after git, or left set after an explicit
#        rejection, or cleared on push_failed (a dropped connection may have
#        landed the push)
#   PU17 a clone config change is raised as a git failure, not a finding
#   PU18 an authentication failure is a Refused (an effect failure retried
#        every pass), not StageFails push_failed
#   PU19 it runs without the job lock held
#   PU20 unreadable settings at B are read as an empty project list
#   PU21 the main checkout's push.followTags sends a local annotated tag
#   PU22 a failed ls-remote is read as "branch absent", so git push runs
#   PU23 a later fast-forward push of the job branch is refused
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

if pu_run PU-B5; then
_flow_test_begin "factory push: block openers in the worker body are broken, so the sentence after them is a paragraph (PU-B5)"
pu_start pu-b5-openers "review finding PR-2 and CommonMark's block rules: an HTML block of types 1-5 ('<pre', '<script', '<style', '<textarea', '<!--', '<?', '<!' and a letter, '<![CDATA[') runs to the end of the document when it is not closed, a '<details' block leaves its element open, and a fenced code block ('~~~' or three or more backticks at the start of a line, up to three spaces in) runs to the end when it is not closed. Each '<?' and '<!' is broken the way '<!--' is (a space after its '<'), wherever it stands; each '<pre', '<details', '<script', '<style' and '<textarea' (any case) is broken the same way when that tag is left open (its openers, read in order, outnumber the closers after them that count, below), every opener of that tag then; a closed block (templates/pr-body.md writes a closed '<details>') is kept; a '~~~' fence line (any indent) gets a backslash before its first tilde, so it is plain text; a line-leading backtick fence is already broken, since every backtick is escaped. Expected values written here by hand: for each worker body 'Closes #7' + blank line + <opener>, pr_body ends with the cleaned opener, a blank line and the sentence, with no opener left before it. Cleaning cleaned text changes nothing. Control: a '<' before another tag name ('<preview>', '<b>', '<p>') and a '~~' line are left as they are. A closer counts only when it is a real end tag once rendered (the CommonMark/GFM HTML-block rules; each case below was rendered with pandoc 3.14 -f gfm, not with GitHub). It is the exact text '</name>' in any case: CommonMark ends a pre, script, style or textarea block only on that text, so after '</pre >', or '</pre' with '>' on the next line, the block runs to the end and the sentence shows as raw text with literal backticks; '</details' with no '>' is no end tag. It stands on a line of an HTML block: a line whose first column begins '<details', '</details' or a pre, script, style or textarea opener, outside a fenced code block, and the lines after it up to a blank line (details) or up to the line with the exact closer (the others). So these closers do not count and their opener is broken: '\\</details>' after a blank line and 'Notes: <pre>' then '\\</pre>' (pandoc renders them as text), '    </details>' and a tab-indented one after a blank line (indented code), one in a '~~~' or backtick fence of the worker's text (the cleaned fence line is plain text, so this one is broken on the safe side), one in a list item or block quote ('- x' then '  </details>', '>     </details>', '-     </details>', a fence opened by '> ~~~' or '- ~~~'), one in a link ('[x](</details>)' renders as href=/details, '[x]: </details>' as nothing, '[x](y \"</details>\")' as a title), and '[x](</details>)' after a closed '<pre>x</pre>' block. On a block line a closer still does not count when it is backslash-escaped ('<details>' then '\\</details>': pandoc renders it closed, and an escaped closer is never counted, the safe side), when it is inside a tag ('<a title=\"</details>\">' is an attribute value; to an HTML parser '</details</pre>' is one end tag named 'details<', so the pre stays open), or inside an open textarea or script ('</details>' is their text). Kept, and pandoc renders each closed: the '<details>' block exactly as templates/pr-body.md writes it ('</details>' on the line after a table row), a closer after a closed '~~~' block, '<details>' then '    </details>' with no blank line (that line is still in the HTML block), and 'text <details>', a blank line and '</details>'. '<details>x<textarea></textarea>' has both openers broken: once '<details' is broken the line starts no HTML block, so its '</textarea>' no longer counts, and cleaning the cleaned text must change nothing. Ways the HTML-block reading can still be wrong, written down before the code: a '<pre' line inside another HTML block (CommonMark type 6: a block tag name such as div, table or summary, at most three spaces in, opening or closing, with or without text after it; type 7: one complete open or closing tag alone on a line, such as '<span>' or '<span class=\"a\" data-x=\"b>\">', also right after a heading) is read as starting its own pre block, which spans the blank line, so a closer in indented code after it counts; that other block is not looked for inside a worker fence, whose fence lines the cleaning breaks; a line of a no-break space is read as blank, so the details or other block ends early; a closer counts inside title or iframe (RCDATA or RAWTEXT under the WHATWG tokenizer), xmp, noembed, noframes or noscript, or after plaintext, which nothing ends. Each of these is broken, pandoc 3.14 -f gfm renders the raw text with the closers as escaped code text and the sentence inside the open block: '<details>', blank, '<div>' (or '<span>', '   <div>', '</div>', '<div>x', '# h' then '<span>', the span with attributes), '<pre>', blank, '    </pre></details>'; '<div>' then '<pre>', blank, '    </pre>'; '<details>', '<div>', a no-break-space line, '<pre>'...; '<details>', a no-break-space line, '<pre>'...; '~~~', '<details>', '~~~', '<pre>', blank, '    </pre></details>'; '<details>' then '<xmp></details></xmp>' and the same for title, iframe, noembed, noframes and noscript; '<details>' then '<plaintext></plaintext></details>'; '<details>', '<xmp>', blank, '\\</xmp>', blank, '</details>' (the escaped closer is text). Kept, each rendered closed by pandoc: '<details>', blank, '<b>Output</b>', '<pre>', 'x', '</pre>', blank, '</details>' (a line with text after its tag is no type-7 start); a closed pre inside the details block as templates/pr-body.md writes one ('<details>', '<summary>Notes</summary>', blank, '<pre>', 'x', blank, '</pre>', blank, '</details>': the summary line's block ends at the blank line); and '<details>' then '<xmp>x</xmp></details>' (xmp closed by its exact closer). Round 4: a tag name is folded in ASCII only, as cmark and the HTML tokenizer fold it, so '<\\u017fcript>' (long s) and '<deta\\u0131ls>' (dotless i) start no block and the '[x](</details>)' after them does not count; and a vertical tab or form feed after a block tag name ('<div\\vclass=a>hi', '<div\\fclass=a>hi') or after a lone tag ('<span>\\f') starts a type 6 or 7 block as in cmark-gfm, so a '<pre>' line inside it starts nothing and its opener and the '<details>' are broken."
read -r -d '' PU_CODE <<'PY' || true
cases = [
    ('<details><summary>Notes</summary>', '< details><summary>Notes</summary>'),
    ('<DETAILS open>', '< DETAILS open>'),
    ('<pre>', '< pre>'), ('<PRE', '< PRE'), ('<script>', '< script>'), ('<style>', '< style>'),
    ('<textarea>', '< textarea>'), ('<?php', '< ?php'), ('<?', '< ?'), ('<!x', '< !x'),
    ('<!DOCTYPE html>', '< !DOCTYPE html>'), ('<![CDATA[', '< ![CDATA['), ('<!--', '< !--'),
    ('text <details> inline', 'text < details> inline'),
    ('~~~', '\\~~~'), ('~~~~ python', '\\~~~~ python'), ('   ~~~', '   \\~~~'), ('\t~~~', '\t\\~~~'),
    ('```', '\\`\\`\\`'), ('   ```js', '   \\`\\`\\`js'),
    ('<preview>', '<preview>'), ('<b>bold', '<b>bold'), ('<p>', '<p>'), ('~~', '~~'), ('a ~~~ b', 'a ~~~ b'),
    ('<details>\n<summary>Notes</summary>\n\nx\n\n</details>', '<details>\n<summary>Notes</summary>\n\nx\n\n</details>'),
    ('<pre>x</PRE>', '<pre>x</PRE>'),
    ('<details>a</details>\n<details>b', '< details>a</details>\n< details>b'),
    ('</details><details>', '</details>< details>'),
    ('<details>a</details><pre>', '<details>a</details>< pre>'),
    ('<details>\n<summary>more</summary>\n\nx\n\n\\</details>', '< details>\n<summary>more</summary>\n\nx\n\n\\</details>'),
    ('<details>\n<summary>more</summary>\n\nx\n\n    </details>', '< details>\n<summary>more</summary>\n\nx\n\n    </details>'),
    ('<details>\n<summary>more</summary>\n\nx\n\n\t</details>', '< details>\n<summary>more</summary>\n\nx\n\n\t</details>'),
    ('<details>\n\n<textarea>\n</details>\n</textarea>', '< details>\n\n<textarea>\n</details>\n</textarea>'),
    ('<details>\n\n<script>\n</details>\n</script>', '< details>\n\n<script>\n</details>\n</script>'),
    ('Notes: <pre>\n\nx\n\n\\</pre>', 'Notes: < pre>\n\nx\n\n\\</pre>'),
    ('<pre>\nx\n</pre >', '< pre>\nx\n</pre >'),
    ('<pre>\nx\n</pre\n>', '< pre>\nx\n</pre\n>'),
    ('<details>\nx\n</details', '< details>\nx\n</details'),
    ('<details>\n<summary>more</summary>\n\n~~~\n</details>\n~~~', '< details>\n<summary>more</summary>\n\n\\~~~\n</details>\n\\~~~'),
    ('<details>\n\n<a title="</details>">x</a>', '< details>\n\n<a title="</details>">x</a>'),
    ('<details>\n\n```\n</details>\n```', '< details>\n\n\\`\\`\\`\n</details>\n\\`\\`\\`'),
    ('<details>\n\\</details>', '< details>\n\\</details>'),
    ('<details>\n<a title="</details>">x</a>', '< details>\n<a title="</details>">x</a>'),
    ('<pre>\nx</details</pre>', '< pre>\nx</details</pre>'),
    ('<details>\n\n[x](</details>)', '< details>\n\n[x](</details>)'),
    ('<details>\n\n[x]: </details>', '< details>\n\n[x]: </details>'),
    ('<details>\n\n[x](y "</details>")', '< details>\n\n[x](y "</details>")'),
    ('<details>\n\n- x\n\n  </details>', '< details>\n\n- x\n\n  </details>'),
    ('<details>\n\n>     </details>', '< details>\n\n>     </details>'),
    ('<details>\n\n-     </details>', '< details>\n\n-     </details>'),
    ('<details>\n\n> ~~~\n> </details>\n> ~~~', '< details>\n\n> ~~~\n> </details>\n> ~~~'),
    ('<details>\n\n- ~~~\n  </details>\n  ~~~', '< details>\n\n- ~~~\n  </details>\n  \\~~~'),
    ('<details>\n\n<pre>x</pre>\n\n[x](</details>)', '< details>\n\n<pre>x</pre>\n\n[x](</details>)'),
    ('<details>x<textarea></textarea>', '< details>x< textarea></textarea>'),
    ('<details>\n\n~~~\nx\n~~~\n\n</details>', '<details>\n\n\\~~~\nx\n\\~~~\n\n</details>'),
    ('<details>\n    </details>', '<details>\n    </details>'),
    ('text <details>\n\n</details>', 'text <details>\n\n</details>'),
    ('<details>\n\n<div>\n<pre>\n\n    </pre></details>', '< details>\n\n<div>\n< pre>\n\n    </pre></details>'),
    ('<details>\n\n<span>\n<pre>\n\n    </pre></details>', '< details>\n\n<span>\n< pre>\n\n    </pre></details>'),
    ('<div>\n<pre>\n\n    </pre>', '<div>\n< pre>\n\n    </pre>'),
    ('<details>\n\n   <div>\n<pre>\n\n    </pre></details>', '< details>\n\n   <div>\n< pre>\n\n    </pre></details>'),
    ('<details>\n\n</div>\n<pre>\n\n    </pre></details>', '< details>\n\n</div>\n< pre>\n\n    </pre></details>'),
    ('<details>\n\n<div>x\n<pre>\n\n    </pre></details>', '< details>\n\n<div>x\n< pre>\n\n    </pre></details>'),
    ('<details>\n\n# h\n<span>\n<pre>\n\n    </pre></details>', '< details>\n\n# h\n<span>\n< pre>\n\n    </pre></details>'),
    ('<details>\n\n<span class="a" data-x="b>">\n<pre>\n\n    </pre></details>',
     '< details>\n\n<span class="a" data-x="b>">\n< pre>\n\n    </pre></details>'),
    ('<details>\n\n<div>\n\u00a0\n<pre>\n\n    </pre></details>', '< details>\n\n<div>\n\u00a0\n< pre>\n\n    </pre></details>'),
    ('<details>\n\u00a0\n<pre>\n\n    </pre></details>', '< details>\n\u00a0\n< pre>\n\n    </pre></details>'),
    ('~~~\n<details>\n~~~\n<pre>\n\n    </pre></details>', '\\~~~\n< details>\n\\~~~\n< pre>\n\n    </pre></details>'),
    ('<details>\n\n<b>Output</b>\n<pre>\nx\n</pre>\n\n</details>', '<details>\n\n<b>Output</b>\n<pre>\nx\n</pre>\n\n</details>'),
    ('<details>\n<summary>Notes</summary>\n\n<pre>\nx\n\n</pre>\n\n</details>', '<details>\n<summary>Notes</summary>\n\n<pre>\nx\n\n</pre>\n\n</details>'),
    ('<details>\n<xmp></details></xmp>', '< details>\n<xmp></details></xmp>'),
    ('<details>\n<title></details></title>', '< details>\n<title></details></title>'),
    ('<details>\n<iframe></details></iframe>', '< details>\n<iframe></details></iframe>'),
    ('<details>\n<noembed></details></noembed>', '< details>\n<noembed></details></noembed>'),
    ('<details>\n<noframes></details></noframes>', '< details>\n<noframes></details></noframes>'),
    ('<details>\n<noscript></details></noscript>', '< details>\n<noscript></details></noscript>'),
    ('<details>\n<plaintext></plaintext></details>', '< details>\n<plaintext></plaintext></details>'),
    ('<details>\n<xmp>x</xmp></details>', '<details>\n<xmp>x</xmp></details>'),
    ('<details>\n<xmp>\n\n\\</xmp>\n\n</details>', '< details>\n<xmp>\n\n\\</xmp>\n\n</details>'),
    ('<details>\n\n<\u017fcript>\n\n[x](</details>)', '< details>\n\n<\u017fcript>\n\n[x](</details>)'),
    ('<details>\n\n<deta\u0131ls>\n[x](</details>)', '< details>\n\n<deta\u0131ls>\n[x](</details>)'),
    ('<details>\n\n<div\u000bclass=a>hi\n<pre>\n\n[x](</pre>) [y](</details>)',
     '< details>\n\n<div\u000bclass=a>hi\n< pre>\n\n[x](</pre>) [y](</details>)'),
    ('<details>\n\n<div\u000cclass=a>hi\n<pre>\n\n[x](</pre>) [y](</details>)',
     '< details>\n\n<div\u000cclass=a>hi\n< pre>\n\n[x](</pre>) [y](</details>)'),
    ('<details>\n\n<span>\u000c\n<pre>\n\n    </pre></details>', '< details>\n\n<span>\u000c\n< pre>\n\n    </pre></details>'),
    ('<details>\n<summary>Click to expand passing criteria</summary>\n\n| # | Criterion | Evidence Summary |\n|---|-----------|-----------------|\n| 1 | a | b |\n</details>',
     '<details>\n<summary>Click to expand passing criteria</summary>\n\n| # | Criterion | Evidence Summary |\n|---|-----------|-----------------|\n| 1 | a | b |\n</details>'),
]
job = J()
for raw, cleaned in cases:
    got = G.pr_body(job, 'issue-7-j1-21-1', 'Closes #7\n\n' + raw, repo=REPO)
    want_tail = 'Closes #7\n\n' + cleaned + '\n\n' + SENTENCE
    print('opener %s %s' % (json.dumps(raw), 'ok' if got.endswith(want_tail) else 'got ' + json.dumps(got[-len(want_tail) - 20:])))
    once = T.clean_pr_text(raw, 7, REPO)
    print('again %s %s' % (json.dumps(raw), T.clean_pr_text(once, 7, REPO) == once))
# A fence closed by the worker and then reopened is broken too: every
# '~~~' line is, whether or not a later one closes it.
body = 'Closes #7\n\n~~~\ncode\n~~~\n\n~~~\nopen'
got = G.pr_body(job, 'issue-7-j1-21-1', body, repo=REPO)
print('reopened %s' % ('ok' if got.endswith('Closes #7\n\n\\~~~\ncode\n\\~~~\n\n\\~~~\nopen\n\n' + SENTENCE) else json.dumps(got)))
PY
pu_py "$PU_CODE"
for PU_X in '"<details><summary>Notes</summary>"' '"<DETAILS open>"' '"<pre>"' '"<PRE"' '"<script>"' '"<style>"' \
    '"<textarea>"' '"<?php"' '"<?"' '"<!x"' '"<!DOCTYPE html>"' '"<![CDATA["' '"<!--"' '"text <details> inline"' \
    '"~~~"' '"~~~~ python"' '"   ~~~"' '"\t~~~"' '"```"' '"   ```js"' \
    '"<preview>"' '"<b>bold"' '"<p>"' '"~~"' '"a ~~~ b"' \
    '"<details>\n<summary>Notes</summary>\n\nx\n\n</details>"' '"<pre>x</PRE>"' \
    '"<details>a</details>\n<details>b"' '"</details><details>"' '"<details>a</details><pre>"' \
    '"<details>\n<summary>more</summary>\n\nx\n\n\\</details>"' \
    '"<details>\n<summary>more</summary>\n\nx\n\n    </details>"' \
    '"<details>\n<summary>more</summary>\n\nx\n\n\t</details>"' \
    '"<details>\n\n<textarea>\n</details>\n</textarea>"' '"<details>\n\n<script>\n</details>\n</script>"' \
    '"Notes: <pre>\n\nx\n\n\\</pre>"' '"<pre>\nx\n</pre >"' '"<pre>\nx\n</pre\n>"' '"<details>\nx\n</details"' \
    '"<details>\n<summary>more</summary>\n\n~~~\n</details>\n~~~"' \
    '"<details>\n\n<a title=\"</details>\">x</a>"' \
    '"<details>\n\n```\n</details>\n```"' \
    '"<details>\n\\</details>"' \
    '"<details>\n<a title=\"</details>\">x</a>"' \
    '"<pre>\nx</details</pre>"' \
    '"<details>\n\n[x](</details>)"' \
    '"<details>\n\n[x]: </details>"' \
    '"<details>\n\n[x](y \"</details>\")"' \
    '"<details>\n\n- x\n\n  </details>"' \
    '"<details>\n\n>     </details>"' \
    '"<details>\n\n-     </details>"' \
    '"<details>\n\n> ~~~\n> </details>\n> ~~~"' \
    '"<details>\n\n- ~~~\n  </details>\n  ~~~"' \
    '"<details>\n\n<pre>x</pre>\n\n[x](</details>)"' \
    '"<details>x<textarea></textarea>"' \
    '"<details>\n\n~~~\nx\n~~~\n\n</details>"' \
    '"<details>\n    </details>"' \
    '"text <details>\n\n</details>"' \
    '"<details>\n\n<div>\n<pre>\n\n    </pre></details>"' \
    '"<details>\n\n<span>\n<pre>\n\n    </pre></details>"' \
    '"<div>\n<pre>\n\n    </pre>"' \
    '"<details>\n\n   <div>\n<pre>\n\n    </pre></details>"' \
    '"<details>\n\n</div>\n<pre>\n\n    </pre></details>"' \
    '"<details>\n\n<div>x\n<pre>\n\n    </pre></details>"' \
    '"<details>\n\n# h\n<span>\n<pre>\n\n    </pre></details>"' \
    '"<details>\n\n<span class=\"a\" data-x=\"b>\">\n<pre>\n\n    </pre></details>"' \
    '"<details>\n\n<div>\n\u00a0\n<pre>\n\n    </pre></details>"' \
    '"<details>\n\u00a0\n<pre>\n\n    </pre></details>"' \
    '"~~~\n<details>\n~~~\n<pre>\n\n    </pre></details>"' \
    '"<details>\n\n<b>Output</b>\n<pre>\nx\n</pre>\n\n</details>"' \
    '"<details>\n<summary>Notes</summary>\n\n<pre>\nx\n\n</pre>\n\n</details>"' \
    '"<details>\n<xmp></details></xmp>"' '"<details>\n<title></details></title>"' \
    '"<details>\n<iframe></details></iframe>"' '"<details>\n<noembed></details></noembed>"' \
    '"<details>\n<noframes></details></noframes>"' '"<details>\n<noscript></details></noscript>"' \
    '"<details>\n<plaintext></plaintext></details>"' '"<details>\n<xmp>x</xmp></details>"' \
    '"<details>\n<xmp>\n\n\\</xmp>\n\n</details>"' \
    '"<details>\n\n<\u017fcript>\n\n[x](</details>)"' '"<details>\n\n<deta\u0131ls>\n[x](</details>)"' \
    '"<details>\n\n<div\u000bclass=a>hi\n<pre>\n\n[x](</pre>) [y](</details>)"' \
    '"<details>\n\n<div\fclass=a>hi\n<pre>\n\n[x](</pre>) [y](</details>)"' \
    '"<details>\n\n<span>\f\n<pre>\n\n    </pre></details>"' \
    '"<details>\n<summary>Click to expand passing criteria</summary>\n\n| # | Criterion | Evidence Summary |\n|---|-----------|-----------------|\n| 1 | a | b |\n</details>"'; do
  e2e_expect_line "opener $PU_X ok"
  e2e_expect_line "again $PU_X True"
done
e2e_expect_line "reopened ok"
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

# ---------------------------------------------------------------- the engine push

# pup_setup <name> [shell command] — a main checkout whose base commit holds
# a.txt (and what the command, run there first, wrote), the local bare
# origin origin.git (branch main), job issue-7 in open_pr on
# feature/issue-7-x-2 with its clone (fe_job_clone) at the base, and the git
# stand-in first on PATH with no knob files. Sets PUP_F, PUP_C, PUP_MAIN.
pup_setup() {
  fe_new "$1"
  e2e_repo main
  _fe_in_scratch sh -c "${2:-true}" || _e2e_result fail "pup_setup: the base files"
  _fe_in_scratch sh -c 'printf "one\n" > a.txt && git add -A && git commit -q -m base' \
    || _e2e_result fail "pup_setup: the base commit"
  PUP_F=$(fe_factory_dir)
  mkdir -p "$PUP_F" && printf '*\n' > "$PUP_F/.gitignore"
  fe_origin_local
  fe_job 7 open_pr
  fe_job_clone 7
  PUP_MAIN=$(cd "$E2E_REPO" && pwd -P)
  PUP_C=$(jq -r .worktree "$PUP_F/jobs/issue-7/job.json")
  export PUP_F PUP_C PUP_MAIN E2E_BIN E2E_ACTIVE_PLUGIN
  cp "$FE_FIXTURES/bin/git" "$E2E_BIN/git"
  printf 'git stand-in: fixtures/factory/bin/git first on PATH\n' | _e2e_art
}

# The Python every push scenario starts with. The test's own git calls use
# the git after the stand-in on PATH, so they never meet a knob or the log.
#   commit(ops)         a commit in the clone: ('file', path, text) or
#                       ('rm', path); returns its SHA
#   name(sha, label)    shown() prints the SHA as <label>, its first 12 hex
#                       as <label12>
#   knob(name, text)    a knob file beside the stand-in
#   push(label, sha, expect=None, job=None, lock=True)
#                       push_job_branch with new = the job with state gate,
#                       under the job lock unless lock is False; prints the
#                       outcome (the exception class by name) and new's
#                       push_pending, head_sha and state
#   origin_head()       the bare origin's job branch, by name, or absent
#   events()            the push_started and pushed lines, by name
#   disk()              job.json's state, push_pending and head_sha
#   logged(), subs()    the stand-in's log lines, and their subcommands
read -r -d '' PUP_PRE <<'PY' || true
import sys
sys.dont_write_bytecode = True
import hashlib, json, os, subprocess
import _flow_factory as p0
import _flow_factory_git as g
import _flow_factory_jobs as jobs
F, C, MAIN, E, BIN = (os.environ['PUP_F'], os.environ['PUP_C'], os.environ['PUP_MAIN'], os.environ['E2E_DIR'],
                      os.environ['E2E_BIN'])
P = jobs.Paths(MAIN, F, os.environ['E2E_ACTIVE_PLUGIN'])
ORIGIN = os.path.join(E, 'origin.git')
BRANCH = 'feature/issue-7-x-2'
LOG = os.path.join(E, 'git.log')
WHO = {'GIT_AUTHOR_NAME': 'w', 'GIT_AUTHOR_EMAIL': 'w@example.invalid', 'GIT_COMMITTER_NAME': 'w',
       'GIT_COMMITTER_EMAIL': 'w@example.invalid'}
def _after_standin():
    here = os.path.realpath(BIN)
    for d in os.environ['PATH'].split(os.pathsep):
        if not d or not os.path.isdir(d) or os.path.realpath(d) == here:
            continue
        if os.path.isfile(os.path.join(d, '..', 'scripts', 'lib', 'tier-runtime.sh')):
            continue
        x = os.path.join(d, 'git')
        if os.path.isfile(x) and os.access(x, os.X_OK):
            return x
    raise SystemExit('no git after the stand-in on PATH')
REAL = _after_standin()
def run(args, cwd):
    r = subprocess.run([REAL] + list(args), cwd=cwd, capture_output=True, text=True, env=dict(os.environ, **WHO))
    if r.returncode:
        raise SystemExit('git %r failed: %s' % (args, r.stderr))
    return r.stdout.strip()
def commit(ops, msg='work'):
    for op in ops:
        path = os.path.join(C, op[1])
        if op[0] == 'rm':
            run(['rm', '-q', '--', op[1]], C)
            continue
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, 'w', encoding='utf-8') as fh:
            fh.write(op[2])
        run(['add', '-f', '--', op[1]], C)
    run(['commit', '-q', '-m', msg], C)
    return run(['rev-parse', 'HEAD'], C)
NAMES = {}
def name(sha, label):
    NAMES[sha] = label
def shown(text):
    text = str(text)
    for sha, label in NAMES.items():
        text = text.replace(sha, label).replace(sha[:12], '<%s12>' % label)
    return text
def knob(k, text):
    with open(os.path.join(BIN, k), 'w', encoding='utf-8') as fh:
        fh.write(text)
def origin_head(repo=ORIGIN):
    r = subprocess.run([REAL, '--git-dir', repo, 'rev-parse', '-q', '--verify', 'refs/heads/' + BRANCH],
                       capture_output=True, text=True)
    return shown(r.stdout.strip()) if r.returncode == 0 else 'absent'
def events():
    out = []
    path = os.path.join(F, 'jobs', 'issue-7', 'events.jsonl')
    lines = open(path, encoding='utf-8').read().splitlines() if os.path.exists(path) else []
    for ln in lines:
        if ln:
            d = json.loads(ln)
            if d.get('type') in ('push_started', 'pushed'):
                out.append(shown('%s %s' % (d['type'], d.get('sha'))))
    return json.dumps(out)
def J():
    return jobs.read_job(P, 7)
def disk():
    j = J()
    return 'state=%s push_pending=%s head_sha=%s' % (j['state'], shown(j.get('push_pending')),
                                                    shown(j.get('head_sha')))
def logged():
    try:
        with open(LOG, encoding='utf-8') as fh:
            return [json.loads(ln) for ln in fh]
    except OSError:
        return []
def sub(argv):
    i = 0
    while i < len(argv):
        if argv[i] in ('-c', '-C'):
            i += 2
        elif argv[i].startswith('-'):
            i += 1
        else:
            return argv[i]
    return ''
def subs():
    return [sub(e['argv']) for e in logged()]
LAST = ['']
def push(label, sha, expect=None, job=None, lock=True):
    job = job or J()
    new = dict(job)
    new['state'] = 'gate'
    LAST[0] = ''
    try:
        if lock:
            with jobs.job_lock(P, 7):
                g.push_job_branch(F, job, P, sha, new, expect=expect)
        else:
            g.push_job_branch(F, job, P, sha, new, expect=expect)
    except AttributeError as e:
        print('%s missing %s' % (label, e))
        return None
    except p0.PushRefused as e:
        LAST[0] = str(e)
        print('%s PushRefused %s' % (label, shown(e)))
        for f in e.findings:
            print('%s finding %s %s when=%s' % (label, f['set'], f['path'], f['when']))
    except p0.CannotCheck as e:
        LAST[0] = str(e)
        print('%s CannotCheck %s' % (label, e.cause))
    except p0.Refused as e:
        LAST[0] = str(e)
        print('%s Refused %s' % (label, shown(e)))
    except p0.StageFails as e:
        LAST[0] = str(e)
        print('%s StageFails %s' % (label, shown(e)))
    else:
        print('%s returned' % label)
    print('%s new push_pending=%s head_sha=%s state=%s' % (label, shown(new.get('push_pending')),
                                                          shown(new.get('head_sha')), new['state']))
    return new
PY

# pup_py <statements> — fe_py with PUP_PRE first.
pup_py() { fe_py "$PUP_PRE
$1"; }

if pu_run PU-P1; then
_flow_test_begin "factory push: a clean commit lands, head_sha is set and push_pending cleared, on disk and on new (PU-P1)"
pup_setup pu-p1-clean
e2e_describe "design-step E-12 steps 3-5: the clone commits b.txt (H); push_job_branch(sha=H) under the job lock, new = the job with state gate. The bare origin's job branch names H; events push_started H then pushed H; job.json keeps state open_pr and has push_pending null and head_sha H; new has push_pending null, head_sha H and keeps state gate"
pup_py "H = commit([('file', 'b.txt', 'two\n')]); name(H, 'H')
push('p1', H)
print('origin', origin_head())
print('events', events())
print('disk', disk())"
e2e_expect_line "p1 returned"
e2e_expect_line "p1 new push_pending=None head_sha=H state=gate"
e2e_expect_line "origin H"
e2e_expect_line 'events ["push_started H", "pushed H"]'
e2e_expect_line "disk state=open_pr push_pending=None head_sha=H"
fi

if pu_run PU-P2; then
_flow_test_begin "factory push: a commit adding CODEOWNERS is refused inside the push, nothing pushed (PU-P2)"
pup_setup pu-p2-codeowners
e2e_describe "spec.md risk map 'the check inside the push' and design-step E-12 step 1: H adds CODEOWNERS (PROTECTED_DEFAULT, E-05); push_job_branch called directly, with no choose: PushRefused naming CODEOWNERS (set protected, when push), the bare origin's branch absent, no push_started line"
pup_py "H = commit([('file', 'CODEOWNERS', '* @x\n')]); name(H, 'H')
push('p2', H)
print('origin', origin_head())
print('events', events())"
e2e_expect_line "p2 PushRefused push_refused protected CODEOWNERS"
e2e_expect_line "p2 finding protected CODEOWNERS when=push"
e2e_expect_line "origin absent"
e2e_expect_line "events []"
fi

if pu_run PU-P3; then
_flow_test_begin "factory push: a clone core.fsmonitor is a clone_config finding, and its program never runs (PU-P3)"
pup_setup pu-p3-fsmonitor
e2e_describe "spec.md risk map 'the check inside the push', twin: after H is committed, the clone's .git/config gains core.fsmonitor naming a script that writes a marker; push_job_branch: PushRefused with a clone_config finding (path config, when push), no marker file, the bare origin's branch absent, no push_started line"
pup_py "H = commit([('file', 'b.txt', 'two\n')]); name(H, 'H')
script = os.path.join(E, 'fsm.sh')
with open(script, 'w', encoding='utf-8') as fh:
    fh.write('#!/bin/sh\ntouch \"%s\"\n' % os.path.join(E, 'marker'))
os.chmod(script, 0o755)
run(['config', 'core.fsmonitor', script], C)
push('p3', H)
print('marker', os.path.exists(os.path.join(E, 'marker')))
print('origin', origin_head())
print('events', events())"
e2e_expect_line "p3 finding clone_config config when=push"
e2e_expect_line "marker False"
e2e_expect_line "origin absent"
e2e_expect_line "events []"
e2e_expect_no_out "p3 StageFails"
fi

if pu_run PU-P4; then
_flow_test_begin "factory push: a remote branch holding a commit the job lacks refuses the push; nothing forced, push_pending cleared (PU-P4)"
pup_setup pu-p4-rejected
e2e_describe "spec.md risk map 'how the push is made', twin, and design-step E-12 'Failures': the bare origin's job branch holds X, a commit on the base the job lacks; the clone commits H; push_job_branch raises StageFails whose detail starts 'push_rejected ', the remote branch still X, job.json push_pending null (the explicit rejection clears it), one push_started line and no pushed line"
pup_py "X = run(['commit-tree', run(['rev-parse', 'HEAD^{tree}'], MAIN), '-p', 'HEAD', '-m', 'other'], MAIN); name(X, 'X')
run(['push', '-q', ORIGIN, X + ':refs/heads/' + BRANCH], MAIN)
H = commit([('file', 'b.txt', 'two\n')]); name(H, 'H')
push('p4', H)
print('p4 detail push_rejected', LAST[0].startswith('push_rejected '))
print('origin', origin_head())
print('events', events())
print('disk', disk())"
e2e_expect_line "p4 detail push_rejected True"
e2e_expect_out "p4 StageFails push_rejected "
e2e_expect_line "p4 new push_pending=None head_sha=None state=gate"
e2e_expect_line "origin X"
e2e_expect_line 'events ["push_started H"]'
e2e_expect_line "disk state=open_pr push_pending=None head_sha=None"
fi

if pu_run PU-P5; then
_flow_test_begin "factory push: when the remote branch already holds sha, no git push runs and pushed is written (PU-P5)"
pup_setup pu-p5-already
e2e_describe "design-step E-12 step 2: the clone commits H and it is pushed to the bare origin's job branch by plain git; then the stand-in's git-fail lists push and git-log is set; push_job_branch: returns, no push argv in the log (an ls-remote argv there), events only pushed H, job.json head_sha H and push_pending null"
pup_py "H = commit([('file', 'b.txt', 'two\n')]); name(H, 'H')
run(['push', '-q', ORIGIN, H + ':refs/heads/' + BRANCH], C)
knob('git-fail', 'push\n')
knob('git-log', LOG + '\n')
push('p5', H)
print('push logged', 'push' in subs())
print('ls-remote logged', 'ls-remote' in subs())
print('events', events())
print('disk', disk())"
e2e_expect_line "p5 returned"
e2e_expect_line "push logged False"
e2e_expect_line "ls-remote logged True"
e2e_expect_line 'events ["pushed H"]'
e2e_expect_line "disk state=open_pr push_pending=None head_sha=H"
fi

if pu_run PU-P6; then
_flow_test_begin "factory push: a push with no answer is Refused push_failed no_answer, push_pending kept (PU-P6)"
pup_setup pu-p6-no-answer
e2e_describe "design-step E-12 'Failures': git-no-answer lists push, the call limit set to 10 s in the driver (p0.CALL_TIMEOUT); push_job_branch raises Refused push_failed no_answer (not StageFails); push_started H was written before git, so job.json keeps push_pending H"
pup_py "H = commit([('file', 'b.txt', 'two\n')]); name(H, 'H')
knob('git-no-answer', 'push\n')
p0.CALL_TIMEOUT['seconds'] = 10
push('p6', H)
print('events', events())
print('disk', disk())"
e2e_expect_line "p6 Refused push_failed no_answer"
e2e_expect_line 'events ["push_started H"]'
e2e_expect_line "disk state=open_pr push_pending=H head_sha=None"
fi

if pu_run PU-P7; then
_flow_test_begin "factory push: push_pending is on disk before git runs (PU-P7)"
pup_setup pu-p7-late
e2e_describe "design-step E-12 step 3: git-answer-late lists push (the push lands, then the stand-in sleeps); the call runs in the background and is killed, with every process below it, once the bare origin's branch names H: job.json then holds push_pending H and no pushed line, and no killed process is left"
pup_py "H = commit([('file', 'b.txt', 'two\n')])
with open(os.path.join(E, 'h'), 'w') as fh:
    fh.write(H)"
printf 'push\n' > "$E2E_BIN/git-answer-late"
PUP_H=$(cat "$E2E_DIR/h")
fe_bg p7 fe_py "$PUP_PRE
push('p7', open(os.path.join(E, 'h')).read())"
fe_wait_for 60 "[ \"\$(git --git-dir='$E2E_DIR/origin.git' rev-parse -q --verify refs/heads/feature/issue-7-x-2)\" = '$PUP_H' ]" \
  || _e2e_result fail "the bare origin's branch names H within 60 s"
_fe_cleanup
_pup_alive=""
while IFS= read -r _pup_pid; do
  [ -n "$_pup_pid" ] || continue
  case "$(/bin/ps -o stat= -p "$_pup_pid" 2>/dev/null)" in ''|Z*) ;; *) _pup_alive="$_pup_alive $_pup_pid" ;; esac
done < "$E2E_ROOT/fe-killed"
e2e_expect_equal "" "$_pup_alive" "processes of the killed call still running"
pup_py "name(open(os.path.join(E, 'h')).read(), 'H')
print('events', events())
print('disk', disk())"
e2e_expect_line 'events ["push_started H"]'
e2e_expect_line "disk state=open_pr push_pending=H head_sha=None"
fi

if pu_run PU-P8; then
_flow_test_begin "factory push: the push goes to remote.origin.url, not remote.origin.pushurl (PU-P8)"
pup_setup pu-p8-pushurl
e2e_describe "design-step E-12 step 4: the main checkout's remote.origin.pushurl names a second bare repository other.git; push_job_branch lands H on origin.git (remote.origin.url); other.git has no job branch"
pup_py "OTHER = os.path.join(E, 'other.git')
run(['init', '-q', '--bare', OTHER], E)
run(['config', 'remote.origin.pushurl', OTHER], MAIN)
H = commit([('file', 'b.txt', 'two\n')]); name(H, 'H')
push('p8', H)
print('origin', origin_head())
print('other', origin_head(OTHER))"
e2e_expect_line "p8 returned"
e2e_expect_line "origin H"
e2e_expect_line "other absent"
fi

if pu_run PU-P10; then
_flow_test_begin "factory push: a goal file edited after goal_freeze is refused inside the push (PU-P10)"
pup_setup pu-p10-goal
e2e_describe "design-step E-07 and E-12 step 1: the clone commits the job's goal file .flow/goals/issue-7-f2.goal.yaml as 'a', then edits it to 'b' (H); goal_freeze sha256 = sha256('a\\n') computed here; push_job_branch: PushRefused with a goal finding for that file, nothing pushed"
pup_py "GOAL = '.flow/goals/issue-7-f2.goal.yaml'
A = commit([('file', GOAL, 'a\n')], 'goal')
H = commit([('file', GOAL, 'b\n')], 'edit'); name(H, 'H')
job = J()
job['goal_freeze'] = {'sha256': hashlib.sha256(b'a\n').hexdigest(), 'commit': A}
push('p10', H, job=job)
print('origin', origin_head())"
e2e_expect_line "p10 finding goal .flow/goals/issue-7-f2.goal.yaml when=push"
e2e_expect_line "origin absent"
fi

if pu_run PU-P11; then
_flow_test_begin "factory push: a sha that is not main_view's H is refused before any check (PU-P11)"
pup_setup pu-p11-not-head
e2e_describe "spec.md risk map 'the pushed commit': the clone commits CODEOWNERS (Q), then removes it (H, its HEAD); push_job_branch(sha=Q): Refused push_sha_not_head <Q12> <H12> (not PushRefused), the bare origin's branch absent, no push_started"
pup_py "Q = commit([('file', 'CODEOWNERS', '* @x\n')]); name(Q, 'Q')
H = commit([('rm', 'CODEOWNERS')], 'revert'); name(H, 'H')
push('p11', Q)
print('origin', origin_head())
print('events', events())"
e2e_expect_line "p11 Refused push_sha_not_head <Q12> <H12>"
e2e_expect_line "origin absent"
e2e_expect_line "events []"
fi

if pu_run PU-P12; then
_flow_test_begin "factory push: an authentication failure of the push fails the stage, push_pending kept (PU-P12)"
pup_setup pu-p12-auth
e2e_describe "design-step E-12 'Failures': git-fail lists push and git-fail-text holds 'fatal: Authentication failed'; push_job_branch raises StageFails push_failed fatal: Authentication failed; job.json keeps push_pending H (a dropped connection may have landed the push)"
pup_py "H = commit([('file', 'b.txt', 'two\n')]); name(H, 'H')
knob('git-fail', 'push\n')
knob('git-fail-text', 'fatal: Authentication failed\n')
push('p12', H)
print('events', events())
print('disk', disk())"
e2e_expect_line "p12 StageFails push_failed fatal: Authentication failed"
e2e_expect_line "p12 new push_pending=H head_sha=None state=gate"
e2e_expect_line 'events ["push_started H"]'
e2e_expect_line "disk state=open_pr push_pending=H head_sha=None"
fi

if pu_run PU-P13; then
_flow_test_begin "factory push: the push argv is exactly the one E-12 names, run in the main checkout (PU-P13)"
pup_setup pu-p13-argv
e2e_describe "spec.md risk map 'how the push is made' and design-step E-12 step 4: git-log set; the one push call's argv after git_argv's four -c pairs is, written out here: -c credential.helper= -c 'credential.helper=!gh auth git-credential' -c push.followTags=false -c push.gpgSign=false -c push.pushOption= push --porcelain --no-recurse-submodules <E2E_DIR>/origin.git H:refs/heads/feature/issue-7-x-2, and its working folder is the main checkout (pwd -P), not the clone"
pup_py "H = commit([('file', 'b.txt', 'two\n')]); name(H, 'H')
knob('git-log', LOG + '\n')
push('p13', H)
calls = [e for e in logged() if sub(e['argv']) == 'push']
print('push calls', len(calls))
want = ['-c', 'credential.helper=', '-c', 'credential.helper=!gh auth git-credential',
        '-c', 'push.followTags=false', '-c', 'push.gpgSign=false', '-c', 'push.pushOption=',
        'push', '--porcelain', '--no-recurse-submodules', E + '/origin.git',
        H + ':refs/heads/feature/issue-7-x-2']
for c in calls:
    print('engine flags', [a.split('=', 1)[0] for a in c['argv'][1:8:2]])
    print('argv equal', c['argv'][8:] == want)
    if c['argv'][8:] != want:
        print('argv got', shown(json.dumps(c['argv'][8:])))
    print('cwd main', c['cwd'] == MAIN, 'cwd clone', c['cwd'] == os.path.realpath(C))"
e2e_expect_line "p13 returned"
e2e_expect_line "push calls 1"
e2e_expect_line "engine flags ['core.hooksPath', 'core.fsmonitor', 'core.commitGraph', 'advice.graftFileDeprecated']"
e2e_expect_line "argv equal True"
e2e_expect_line "cwd main True cwd clone False"
fi

if pu_run PU-P14; then
_flow_test_begin "factory push: settings at B that cannot be read raise CannotCheck before git (PU-P14)"
pup_setup pu-p14-unreadable "mkdir -p .claude secret && printf '%s\n' '{\"flow\": {\"factory\": {\"gate\": {\"commands\": [5]}, \"protectedPaths\": [\"secret/**\"]}}}' > .claude/settings.flow.json && printf 'a\n' > secret/x"
e2e_describe "spec.md risk map 'unreadable settings at B': B's .claude/settings.flow.json lists protectedPaths [secret/**] beside gate.commands [5]; H changes secret/x; push_job_branch raises CannotCheck (cause settings), no push_started, the bare origin's branch absent"
pup_py "H = commit([('file', 'secret/x', 'b\n')]); name(H, 'H')
push('p14', H)
print('origin', origin_head())
print('events', events())"
e2e_expect_line "p14 CannotCheck settings"
e2e_expect_line "origin absent"
e2e_expect_line "events []"
fi

if pu_run PU-P15; then
_flow_test_begin "factory push: called without the job lock it is refused and runs no git (PU-P15)"
pup_setup pu-p15-no-lock
e2e_describe "design-step E-12: the function calls jobs._need_job_lock first; called without job_lock: Refused lock_not_held lock=issue-7, and the stand-in's log (git-log set) holds no call"
pup_py "H = commit([('file', 'b.txt', 'two\n')]); name(H, 'H')
knob('git-log', LOG + '\n')
push('p15', H, lock=False)
print('calls', json.dumps(subs()))"
e2e_expect_line "p15 Refused lock_not_held lock=issue-7"
e2e_expect_line "calls []"
fi

if pu_run PU-P16; then
_flow_test_begin "factory push: the main checkout's push.followTags does not send a local tag (PU-P16)"
pup_setup pu-p16-follow-tags
e2e_describe "design-step E-12 step 4 (PUSH_CONFIG): the main checkout sets push.followTags=true in its own .git/config and holds an annotated tag v1 on the base commit, which H descends from and the bare origin has no tag for; after push_job_branch the bare origin has no tags"
pup_py "run(['config', 'push.followTags', 'true'], MAIN)
run(['tag', '-a', 'v1', '-m', 'v1', 'HEAD'], MAIN)
H = commit([('file', 'b.txt', 'two\n')]); name(H, 'H')
push('p16', H)
print('origin', origin_head())
print('tags', json.dumps(run(['--git-dir', ORIGIN, 'for-each-ref', 'refs/tags'], E).split()))"
e2e_expect_line "p16 returned"
e2e_expect_line "origin H"
e2e_expect_line "tags []"
fi

if pu_run PU-P17; then
_flow_test_begin "factory push: a later fast-forward push of the job branch lands (PU-P17)"
pup_setup pu-p17-fast-forward
e2e_describe "design stages item 6 (rows 30 and 34 push again): H1 pushed, then the clone commits H2 on it; the second push_job_branch lands H2, head_sha H2 on disk, no StageFails"
pup_py "H1 = commit([('file', 'b.txt', 'two\n')]); name(H1, 'H1')
push('first', H1)
H2 = commit([('file', 'c.txt', 'three\n')]); name(H2, 'H2')
push('second', H2)
print('origin', origin_head())
print('disk', disk())"
e2e_expect_line "first returned"
e2e_expect_line "second returned"
e2e_expect_line "origin H2"
e2e_expect_line "disk state=open_pr push_pending=None head_sha=H2"
fi

if pu_run PU-P18; then
_flow_test_begin "factory push: a failed ls-remote fails the stage before push_started and before any push (PU-P18)"
pup_setup pu-p18-ls-remote
e2e_describe "design-step E-12 step 2: git-fail lists ls-remote, git-fail-text holds 'fatal: Authentication failed', git-log set; push_job_branch raises StageFails push_failed fatal: Authentication failed; no push_started line, an ls-remote argv and no push argv in the log, push_pending null"
pup_py "H = commit([('file', 'b.txt', 'two\n')]); name(H, 'H')
knob('git-fail', 'ls-remote\n')
knob('git-fail-text', 'fatal: Authentication failed\n')
knob('git-log', LOG + '\n')
push('p18', H)
print('push logged', 'push' in subs())
print('ls-remote logged', 'ls-remote' in subs())
print('events', events())
print('disk', disk())"
e2e_expect_line "p18 StageFails push_failed fatal: Authentication failed"
e2e_expect_line "push logged False"
e2e_expect_line "ls-remote logged True"
e2e_expect_line "events []"
e2e_expect_line "disk state=open_pr push_pending=None head_sha=None"
fi

if pu_run PU-P19; then
_flow_test_begin "factory push: expect binds the pushed commit to the stage's head, after the protected check (PU-P19)"
pup_setup pu-p19-expect
e2e_describe "design-step E-12 step 1: git-log set; H is a clean commit on B (the clone's start). expect=B: StageFails push_head_not_stage_head <H12> <B12>, no push_started, no ls-remote or push argv, branch absent; expect='none': the same with none; expect=H: lands. Second case: H2 adds CODEOWNERS on H and expect=H (its parent): PushRefused naming CODEOWNERS, since the protected check comes first"
pup_py "B = run(['rev-parse', 'HEAD'], C); name(B, 'B')
H = commit([('file', 'b.txt', 'two\n')]); name(H, 'H')
knob('git-log', LOG + '\n')
push('parent', H, expect=B)
push('none', H, expect='none')
print('ls-remote or push logged', any(s in ('ls-remote', 'push') for s in subs()))
print('origin', origin_head())
print('events', events())
push('same', H, expect=H)
print('origin after same', origin_head())
H2 = commit([('file', 'CODEOWNERS', '* @x\n')]); name(H2, 'H2')
push('protected', H2, expect=H)
print('origin after protected', origin_head())"
e2e_expect_line "parent StageFails push_head_not_stage_head <H12> <B12>"
e2e_expect_line "none StageFails push_head_not_stage_head <H12> none"
e2e_expect_line "ls-remote or push logged False"
e2e_expect_line "origin absent"
e2e_expect_line "events []"
e2e_expect_line "same returned"
e2e_expect_line "origin after same H"
e2e_expect_line "protected PushRefused push_refused protected CODEOWNERS"
e2e_expect_line "origin after protected H"
fi

# ---------------------------------------------------------------- the push and PR effects in next

# Rows 21, 30, 34, 40, 41, 41e and 41k with the push and the PR write
# (design-step E-12 failures and the result-in-hand rule, E-13, E-15 "When
# the write runs" and "After the write", E-16; spec.md risk-map rows "the job
# write around a push", "the pre-push check in seamed tests", "a held push
# and its confirmation credit", "which commit the push credit covers", "which
# write row 40 holds when only the PR write is confirm", "which rows row 40
# may hold a push for", "the lease of a result kept or replaced by a leaving
# row", "a stage failure raised while a held write is released", "a confirm
# that names another intent", "adoption of an existing PR", "a PR write
# GitHub refused", "rebuild after a push", "where row 21 reads the PR text",
# "the commit pushed after a stage" and "the pr_edit look-first"). Every
# scenario runs `next` through the test entry point E with a seam that gives
# only the 1f and 1g facts, so the 1e facts and the pre-push check are
# computed for real, against the local bare origin and the gh world.
#
# Ways it can be wrong, written down before the code:
#   PN1  a leaving row (21, 30, 34, 40) revokes the lease of the result it
#        applies, so a kept or replaced result is dropped as lease_revoked
#        next pass and the stage is launched again with no attempt counted
#   PN2  the result-in-hand marker is written for a decision that does not
#        hold the result (row 52, a cancel), or names no state, or names the
#        row's to state, or stays after a later leaving row, so a stale
#        result is decided in the state a head change moved the job to
#   PN3  a StageFails is an ordinary effect failure (the same result decided
#        every pass), or is decided twice after a crash between the new
#        pending file and the old one's removal, or args.replaces is honoured
#        on any record and drops an unrelated file
#   PN4  apply's final write or keep_kill puts the old head_sha back after a
#        push landed, so the next sync reads the engine's own push as foreign
#   PN5  a push with no answer is counted as a stage failure
#   PN6  the push credit is read from confirmed_intent (lost at the next
#        confirmation) or compared with job.head_sha (covers a later commit)
#   PN7  row 40 holds a push for a row with no push effect, or holds the PR
#        write first when only prCreate is confirm, so its release names a
#        branch the remote lacks
#   PN8  the replay clears the second park's held result, or sends a second
#        PR write after a released one
#   PN9  a StageFails during a release is lost, left parked in
#        waiting_operator, or decided twice
#   PN10 a confirm naming another intent releases the held push
#   PN11 a missing engine copy J/pr/<did>.md is answered by reading out/pr.md
#   PN12 the push takes the clone's HEAD with nothing binding it to the stage
#        result's head; a held push's release reads head from held_result
#   PN13 rebuild drops push_pending or the gate field
#   PN14 the 4xx StageFails rule reaches the assign_label release
#
# Every expected row, field and count below is written from the design-step
# or spec.md entry named in each scenario's description; none comes from the
# engine's output.

export PN_SENTENCE="The only check this branch could not change is the base-branch gate command list (\`gate.commands\`); every other check, including this job's acceptance evidence, was written by the job's own worker."

# pn_setup <name> <state> [job edits] — a main checkout whose base commit B
# holds a.txt and .claude/settings.flow.json with gate command `true`; its
# local bare origin; a probe record; a world with issue 7 (gh answers from
# the world, engine login flow-e2e-engine); the factory enabled with a sync
# every pass and PN_USER (a jq expression) applied to the user settings; a
# state.json whose usage pause runs to 2099, so phase C launches nothing
# (decisions and the drain still run); job issue-7-j1 in <state> (vouched,
# intake risk low, round 1, then the edits) with its clone one commit (b.txt)
# ahead of B, H. Sets PN_F, PN_J, PN_C, PN_MAIN, PN_B, PN_H, PN_FIX (a seam
# with only default_unbuilt false).
pn_setup() {
  fe_new "$1"
  e2e_repo main
  mkdir -p "$E2E_REPO/.claude"
  printf '%s\n' '{"flow": {"factory": {"gate": {"commands": ["true"]}}}}' > "$E2E_REPO/.claude/settings.flow.json"
  _fe_in_scratch sh -c 'printf "one\n" > a.txt && git add -A && git commit -q -m base' \
    || _e2e_result fail "pn_setup: the base commit"
  PN_F=$(fe_factory_dir)
  mkdir -p "$PN_F" && printf '*\n' > "$PN_F/.gitignore"
  fe_origin_local
  fe_record
  fe_world_new flow-e2e-engine flow-e2e/scratch
  fe_gh --version 'gh version 2.101.0 (2026-09-15)'
  fe_world_issue 7 "Add a port setting" "The service needs a port setting."
  fe_enable
  pn_user '.flow.factory.syncIntervalSeconds = 0'
  # PN_USER applies to this scenario only.
  [ -n "${PN_USER:-}" ] && pn_user "$PN_USER"
  PN_USER=""
  fe_job 7 "$2" "d['vouch_at'] = '2026-11-16T00:00:00Z'
d['intake'] = {'risk': 'low', 'surfaces': [], 'scope': 's'}
d['round'] = 1; d['build_started'] = True
${3:-}"
  fe_job_clone 7
  PN_MAIN=$(cd "$E2E_REPO" && pwd -P)
  PN_J="$PN_F/jobs/issue-7"
  PN_C=$(jq -r .worktree "$PN_J/job.json")
  _fe_in_scratch sh -c 'cd "$1" && printf "two\n" > b.txt && git add b.txt && git commit -q -m work' _ "$PN_C" \
    || _e2e_result fail "pn_setup: the clone's commit"
  PN_B=$(_fe_in_scratch git rev-parse refs/remotes/origin/main)
  PN_H=$(pn_cgit rev-parse HEAD)
  fe_mask_text "$PN_B" "<B>"
  fe_mask_text "$PN_H" "<H>"
  printf '%s\n' '{"apiVersion": "flow.synapti.ai/v1", "kind": "FlowFactoryState", "last_sync_at": null, "env_recheck_at": null, "env_failed_check": null, "paused_until": "2099-01-01T00:00:00Z", "pass_seq": 0}' > "$PN_F/state.json"
  printf '%s\n' '{"default_unbuilt": false}' > "$E2E_DIR/seam.json"
  PN_FIX="$E2E_DIR/seam.json"
  export PN_F PN_C PN_B PN_H
}

# pn_user <jq expression> — apply it to the scratch user settings file.
pn_user() {
  local f="$E2E_HOME/.claude/settings.flow.json" cur='{}'
  [ -f "$f" ] && cur=$(cat "$f")
  e2e_user_settings "$(printf '%s' "$cur" | jq -c "$1")"
}

# pn_cgit <git arguments> — git in the job clone, in the scratch environment.
pn_cgit() { _fe_in_scratch git -C "$PN_C" "$@"; }

# pn_commit <path> [text] [message] — a commit in the clone adding the file;
# prints the new HEAD.
pn_commit() {
  mkdir -p "$PN_C/$(dirname "$1")"
  printf '%s\n' "${2:-x}" > "$PN_C/$1"
  pn_cgit add -f -- "$1" >/dev/null && pn_cgit commit -q -m "${3:-more}" >/dev/null \
    || _e2e_result fail "pn_commit: $1 in the clone"
  pn_cgit rev-parse HEAD
}

# pn_seam <jq expression> — edit the scenario's seam fixture.
pn_seam() { jq -c "$1" "$PN_FIX" > "$PN_FIX.t" && mv "$PN_FIX.t" "$PN_FIX"; }

# pn_next — one headless next pass through E.
pn_next() { fe_e "$PN_FIX" next --executor headless; }

# pn_job <jq expression> — edit job.json.
pn_job() { jq "$1" "$PN_J/job.json" > "$PN_J/job.json.t" && mv "$PN_J/job.json.t" "$PN_J/job.json"; }

# pn_pr_md — the engine's copy of out/pr.md a finished launcher's open_pr
# check leaves (E-15 Copy): the marker, the title, a blank line, the body
# with `Closes #7`.
pn_pr_md() {
  printf '<!-- factory-pr job=issue-7-j1 -->\n# Add a port setting\n\nAdd the port setting.\n\nCloses #7\n'
}

# pn_stored <directive id> [result fields JSON] [event] [digits] — the
# directive as the job's current one (a worker directive, or an engine
# directive for prepare and gate), its result as the launcher writes it
# (outcome completed and event stage_succeeded unless the fields say
# otherwise; head = the clone's HEAD now unless the fields give one), the
# lease a finished launcher leaves (revoked_at null, a launcher and child
# that have exited, a heartbeat in the past: the fixture form of NX25), the
# stored result event as <digits, default 1>-<event>.json, and for an
# open_pr directive the engine copy J/pr/<did>.md unless PN_NO_COPY is set.
pn_stored() {
  local did="$1" ev="${3:-stage_succeeded}" dead head x="${2:-}"
  [ -n "$x" ] || x='{}'
  fe_directive "$did" "d['kind'] = 'directive' if d['stage'] in ('gate', 'prepare', 'sync') else d['kind']
if d['kind'] == 'directive':
    d['session_id'] = None; d['prompt_template'] = None; d['allowed_tools'] = None; d['timeout_seconds'] = 7200
d['started_at'] = '2026-11-16T00:00:00Z'"
  pn_job ".directive = \"$did\" | .holds_slot = true | .slot = 0"
  mkdir -p "$PN_J/results" "$PN_J/pending" "$PN_J/round-1"
  head=$(pn_cgit rev-parse HEAD)
  jq -n --arg d "$did" --arg h "$head" --argjson x "$x" '{directive: $d, outcome: "completed",
    written_at: "2026-11-16T00:00:00Z", event: "stage_succeeded", session_id: null, num_turns: null,
    api_error_status: null, is_error: null, permission_denials: null, terminal_reason: null,
    charged_usd: null, charge_basis: null, total_cost_usd: null, since_last_usd: null, head: $h} + $x
    | with_entries(select(.value != "@absent"))' > "$PN_J/results/$did.json"
  if [ "$(jq -r '.gate | type' "$PN_J/results/$did.json")" = object ]; then
    jq '.gate' "$PN_J/results/$did.json" > "$PN_J/round-1/gate-$(jq -r .gate.head_sha "$PN_J/results/$did.json").json"
  fi
  dead=$(_fe_in_scratch sh -c 'echo $$')
  jq -n --arg d "$did" --argjson p "$dead" '{directive: $d, kind: "worker", host: "h", launcher_pid: $p,
    launcher_start: "Mon Nov 16 00:00:00 2026", started_at: "2026-11-16T00:00:00Z",
    heartbeat_at: "2026-11-16T00:00:00Z", child_pid: $p, child_pgid: $p, child_start: null, revoked_at: null}' \
    > "$PN_J/directives/$did.lease.json"
  case "$did" in *-gate-*|*-prepare-*|*-sync-*)
    jq '.kind = "directive"' "$PN_J/directives/$did.lease.json" > "$PN_J/directives/$did.lease.json.t" \
      && mv "$PN_J/directives/$did.lease.json.t" "$PN_J/directives/$did.lease.json" ;;
  esac
  jq -n --arg e "$ev" --arg d "$did" '{event: $e, args: {directive: $d}, channel: "launcher",
    caller: {pid: 4242, start: "Mon Nov 16 00:00:00 2026", ancestry: [4242, 1]}, facts: {},
    raised_at: "2026-11-16T00:00:00Z"}' > "$PN_J/pending/$(printf '%020d' "${4:-1}")-$ev.json"
  case "$did" in *-open_pr-*)
    if [ -z "${PN_NO_COPY:-}" ]; then mkdir -p "$PN_J/pr" && pn_pr_md > "$PN_J/pr/$did.md"; fi ;;
  esac
}

# pn_confirm <intent id> [digits] — a stored person_confirm naming it, as
# the confirm subcommand stores one from a terminal.
pn_confirm() {
  jq -n --arg i "$1" '{event: "person_confirm", args: {intent: $i}, channel: "terminal",
    caller: {pid: 4242, start: "Mon Nov 16 00:00:00 2026", ancestry: [4242, 1]},
    facts: {unvouched_session_action: false}, raised_at: "2026-11-16T00:00:00Z"}' \
    > "$PN_J/pending/$(printf '%020d' "${2:-9}")-person_confirm.json"
}

# pn_foreign — a commit on B that the job lacks, pushed with plain git onto
# the bare origin's job branch; its SHA in PN_X, masked as <X>.
pn_foreign() {
  _fe_in_scratch sh -c 'git checkout -q -b side && printf "f\n" > foreign.txt && git add foreign.txt \
    && git commit -q -m foreign && git push -q origin side:refs/heads/feature/issue-7-x-2 && git checkout -q main' \
    || _e2e_result fail "pn_foreign: the foreign commit on the bare origin's job branch"
  PN_X=$(_fe_in_scratch git rev-parse side)
  fe_mask_text "$PN_X" "<X>"
  export PN_X
}

# pn_pull — PR 12 on the job branch in the world (its head the bare origin's
# branch), and job.pr 12.
pn_pull() {
  fe_world_pull 12 feature/issue-7-x-2 flow-e2e-engine write "the PR"
  pn_job '.pr = 12'
}

# The inspector every next scenario reads its outcome with; it prints, never
# decides. SHAs show as <B>, <H>, <X> and <S2>, their first 12 hex as <B12>
# and so on.
read -r -d '' PN_PRE <<'PY' || true
import sys
sys.dont_write_bytecode = True
import json, os, subprocess
F, C, E = os.environ['PN_F'], os.environ['PN_C'], os.environ['E2E_DIR']
J = os.path.join(F, 'jobs', 'issue-7')
ORIGIN = os.path.join(E, 'origin.git')
BRANCH = 'feature/issue-7-x-2'
NAMES = {}
for k in ('PN_B', 'PN_H', 'PN_X', 'PN_S2'):
    v = os.environ.get(k)
    if v:
        NAMES[v] = '<%s>' % k[3:]
def shown(t):
    t = str(t)
    for sha, label in NAMES.items():
        t = t.replace(sha, label).replace(sha[:12], label[:-1] + '12>')
    return t
def lines():
    path = os.path.join(J, 'events.jsonl')
    if not os.path.exists(path):
        return []
    return [json.loads(x) for x in open(path, encoding='utf-8').read().splitlines() if x.strip()]
def ev(*types):
    out = []
    for d in lines():
        if d.get('type') in types:
            out.append(shown(json.dumps({k: d[k] for k in sorted(d) if k not in ('time', 'pass', 'job')},
                                        sort_keys=True)))
    return out
def count(t):
    return sum(1 for d in lines() if d.get('type') == t)
def rows():
    return ' '.join(d.get('row') for d in lines() if d.get('type') == 'transition'
                    and not str(d.get('row')).startswith('66'))
def job():
    return json.load(open(os.path.join(J, 'job.json'), encoding='utf-8'))
def origin():
    r = subprocess.run(['/usr/bin/env', 'git', '--git-dir', ORIGIN, 'rev-parse', '-q', '--verify',
                        'refs/heads/' + BRANCH], capture_output=True, text=True)
    return shown(r.stdout.strip()) if r.returncode == 0 else 'absent'
def world():
    return json.load(open(os.environ['FE_WORLD'], encoding='utf-8'))
def pulls():
    return world().get('pulls') or []
def posts(method, path_part):
    return sum(1 for p in world().get('posts') or [] if p.get('method') == method and path_part in p.get('path', ''))
def creates():
    path = os.path.join(os.path.dirname(os.environ['FE_WORLD']), 'pulls-create.jsonl')
    return [json.loads(x) for x in open(path, encoding='utf-8')] if os.path.exists(path) else []
def pending():
    d = os.path.join(J, 'pending')
    return sorted(os.listdir(d)) if os.path.isdir(d) else []
def lease(did):
    return json.load(open(os.path.join(J, 'directives', did + '.lease.json'), encoding='utf-8'))
def rec(name):
    return json.load(open(os.path.join(J, 'pending', name), encoding='utf-8'))
PY

# pn_py <statements> — fe_py with PN_PRE first.
pn_py() { fe_py "$PN_PRE
$1"; }

# pn_hook_commit <path> — a script that commits the file in the clone, for
# the seam's hooks.before_effect.
pn_hook_commit() {
  printf '#!/bin/sh\ncd "%s" || exit 1\nmkdir -p "$(dirname "%s")"\nprintf "x\\n" > "%s"\ngit add -f -- "%s" && git -c user.name=w -c user.email=w@example.invalid commit -q -m hook\n' \
    "$PN_C" "$1" "$1" "$1" > "$E2E_DIR/hook.sh"
  chmod +x "$E2E_DIR/hook.sh"
  printf '%s' "$E2E_DIR/hook.sh"
}

if pu_run PU-N1; then
_flow_test_begin "factory next: row 21 pushes H once and creates one draft PR from J/pr/<did>.md (PU-N1)"
pn_setup pu-n1-push open_pr
e2e_describe "design-step E-12, E-15: job 7 in open_pr, a stored open_pr stage_succeeded (head H) with its finished-launcher lease and the engine copy J/pr/<did>.md; no seam value for prepush_fails; the world's head-branch-required knob set; one next pass -> row 21: the bare origin's job branch is H, one draft PR 8 (one above issue 7) whose body is the marker naming the recorded pr_create intent, a blank line, the copy's body (lines 4 on), a blank line and the fixed sentence; job.pr 8, head_sha H, push_pending null, one pr_recorded {pr: 8, head: H} line"
fe_world_knob head-branch-required true
pn_stored issue-7-j1-open_pr-1
pn_next
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
pn_py "j = job()
print('rows', rows(), 'state', j['state'])
print('origin', origin())
ids = [d['id'] for d in lines() if d.get('type') == 'intent_recorded' and d.get('kind') == 'pr_create']
print('pr_create intents', len(ids))
want = '<!-- FLOW_FACTORY job=issue-7-j1 event=%s -->\n\nAdd the port setting.\n\nCloses #7\n\n\n' % (ids[0] if ids else '?') + os.environ['PN_SENTENCE']
ps = pulls()
print('pulls', [(p['number'], p.get('draft'), p.get('title'), p.get('body') == want) for p in ps])
print('job', j.get('pr'), shown(j.get('head_sha')), j.get('push_pending'))
print('pr_recorded', ev('pr_recorded'))
print('creates', [c.get('head_present') for c in creates()])"
e2e_expect_line "rows 21 state gate"
e2e_expect_line "origin <H>"
e2e_expect_line "pr_create intents 1"
e2e_expect_line "pulls [(8, True, 'Add a port setting', True)]"
e2e_expect_line "job 8 <H> None"
e2e_expect_line "pr_recorded ['{\"head\": \"<H>\", \"pr\": 8, \"type\": \"pr_recorded\"}']"
e2e_expect_line "creates [True]"
fe_art_state 7
fi

if pu_run PU-N2; then
_flow_test_begin "factory next: a committed workflow file takes row 21f, nothing pushed, no PR (PU-N2)"
pn_setup pu-n2-protected open_pr
e2e_describe "design-step E-13, T row 21f: as PU-N1, the clone's HEAD adds .github/workflows/x.yml (the stored result's head) -> row 21f, needs_human, reason protected, the bare origin's job branch absent, no PR"
pn_commit .github/workflows/x.yml "on: push" >/dev/null
pn_stored issue-7-j1-open_pr-1
pn_next
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
pn_py "j = job()
print('rows', rows(), j['state'], j.get('reason'))
print('origin', origin(), 'pulls', len(pulls()))"
e2e_expect_line "rows 21f needs_human protected"
e2e_expect_line "origin absent pulls 0"
fe_art_state 7
fi

if pu_run PU-N3; then
_flow_test_begin "factory next: a protected commit landing between choose and the push is refused inside the push; the next pass takes 21f (PU-N3)"
pn_setup pu-n3-between open_pr
e2e_describe "design-step E-13 (the second check right before git) and E-12 'PushRefused is an ordinary effect failure': as PU-N1, the seam's hooks.before_effect commits CODEOWNERS in the clone after choose and before the effects -> EFFECT_FAILED for row 21 naming push_refused, nothing pushed, the stored result kept; pass 2 with no hook -> row 21f"
pn_stored issue-7-j1-open_pr-1
pn_seam ".hooks.before_effect = \"$(pn_hook_commit CODEOWNERS)\""
pn_next
e2e_expect_equal 0 "$E2E_RC" "pass 1 exit status ($E2E_ERR)"
e2e_expect_equal 1 "$(printf '%s\n' "$E2E_OUT" | grep -c 'EFFECT_FAILED job=issue-7-j1 row=21 push_refused protected CODEOWNERS')" "the EFFECT_FAILED line"
pn_py "print('after 1', repr(rows()), job()['state'], origin(), pending())"
e2e_expect_line "after 1 '' open_pr absent ['00000000000000000001-stage_succeeded.json']"
pn_seam 'del(.hooks)'
pn_next
e2e_expect_equal 0 "$E2E_RC" "pass 2 exit status ($E2E_ERR)"
pn_py "print('after 2', rows(), job()['state'], origin())"
e2e_expect_line "after 2 21f needs_human absent"
fe_art_state 7
fi

if pu_run PU-N4; then
_flow_test_begin "factory next: a non-fast-forward push replaces the stored result with a stage_failed, decided once next pass (PU-N4)"
pn_setup pu-n4-rejected open_pr
e2e_describe "design-step E-12 'Failures': the bare origin's job branch holds a commit X the job lacks; a stored open_pr stage_succeeded -> pass 1: one stage_result_replaced line {directive, from: 00000000000000000001-stage_succeeded.json, detail push_rejected ...}, J/pending holds only 00000000000000000001-stage_failed.json whose args.replaces names the old file and whose args.detail starts push_rejected, the branch still X; pass 2: row 39, attempt 1, in open_pr"
pn_foreign
pn_stored issue-7-j1-open_pr-1
pn_next
e2e_expect_equal 0 "$E2E_RC" "pass 1 exit status ($E2E_ERR)"
pn_py "print('replaced', [(d['directive'], d['from'], d['detail'].split(' ')[0]) for d in lines() if d.get('type') == 'stage_result_replaced'])
print('pending', pending())
r = rec('00000000000000000001-stage_failed.json') if '00000000000000000001-stage_failed.json' in pending() else {}
a = r.get('args') or {}
print('record', r.get('event'), a.get('directive'), a.get('replaces'), str(a.get('detail')).split(' ')[0])
print('origin', origin(), 'rows', repr(rows()))"
e2e_expect_line "replaced [('issue-7-j1-open_pr-1', '00000000000000000001-stage_succeeded.json', 'push_rejected')]"
e2e_expect_line "pending ['00000000000000000001-stage_failed.json']"
e2e_expect_line "record stage_failed issue-7-j1-open_pr-1 00000000000000000001-stage_succeeded.json push_rejected"
e2e_expect_line "origin <X> rows ''"
pn_next
e2e_expect_equal 0 "$E2E_RC" "pass 2 exit status ($E2E_ERR)"
pn_py "j = job()
print('after 2', rows(), j['state'], j['attempt'], pending())"
e2e_expect_line "after 2 39 open_pr 1 []"
fe_art_state 7
fi

if pu_run PU-N5; then
_flow_test_begin "factory next: a stop between the new stage_failed file and the old file's removal decides it once (PU-N5)"
pn_setup pu-n5-stop open_pr
e2e_describe "design-step E-12 'Recovery': as PU-N4 with the seam's hooks.stop_after_replace_write, which ends the pass right after step (ii) -> both pending files present; pass 2 with no hook drops the old file (named by the new one's args.replaces) before deciding, and decides the stage_failed once: row 39, attempt 1, one stage_result_replaced line in all"
pn_foreign
pn_stored issue-7-j1-open_pr-1
pn_seam '.hooks.stop_after_replace_write = true'
pn_next
pn_py "print('stopped', pending())"
e2e_expect_line "stopped ['00000000000000000001-stage_failed.json', '00000000000000000001-stage_succeeded.json']"
pn_seam 'del(.hooks)'
pn_next
e2e_expect_equal 0 "$E2E_RC" "pass 2 exit status ($E2E_ERR)"
pn_py "j = job()
print('after 2', rows(), j['state'], j['attempt'], pending(), count('stage_result_replaced'))"
e2e_expect_line "after 2 39 open_pr 1 [] 1"
fe_art_state 7
fi

if pu_run PU-N5b; then
_flow_test_begin "factory next: args.replaces is honoured only on a StageFails stage_failed of the same digits (PU-N5b)"
# Source: design-step E-12 'Recovery' (the reader honours args.replaces only
# on a stage_failed record whose file name has the same 20 digits as the named
# file and whose detail starts with a StageFails detail).
for PN_CASE in "digits|2|push_rejected x" "detail|1|worker_error x"; do
  IFS='|' read -r PN_N PN_D PN_DETAIL <<< "$PN_CASE"
  pn_setup "pu-n5b-$PN_N" open_pr
  e2e_describe "a stored open_pr stage_succeeded A (00000000000000000001-stage_succeeded.json); a pending stage_failed at digits $PN_D whose args.replaces names A and whose detail is '$PN_DETAIL' -> A is kept and decided: row 21 applies"
  fe_world_knob head-branch-required true
  pn_stored issue-7-j1-open_pr-1
  jq -n --arg d "$PN_DETAIL" '{event: "stage_failed", args: {directive: "issue-7-j1-open_pr-1", detail: $d,
    replaces: "00000000000000000001-stage_succeeded.json"}, channel: "launcher",
    caller: {pid: 4242, start: "Mon Nov 16 00:00:00 2026", ancestry: [4242, 1]}, facts: {},
    raised_at: "2026-11-16T00:00:00Z"}' > "$PN_J/pending/$(printf '%020d' "$PN_D")-stage_failed.json"
  pn_next
  e2e_expect_equal 0 "$E2E_RC" "$PN_N: next exit status ($E2E_ERR)"
  pn_py "print('$PN_N', rows(), job()['state'], origin())"
  e2e_expect_line "$PN_N 21 gate <H>"
  fe_art_state 7
done
fi

if pu_run PU-N6; then
_flow_test_begin "factory next: a PR write that fails after the push keeps head_sha on disk, and the next pass records no foreign change (PU-N6)"
pn_setup pu-n6-keep open_pr
e2e_describe "design-step E-12 (keep_kill keeps head_sha, push_pending and pr): the world's answer-status-once 502 on the create -> pass 1: EFFECT_FAILED write_failed, the push landed (branch H), job.json head_sha H and push_pending null on disk, the result kept; pass 2 -> row 21 with no git push of its own (ls-remote finds H), one PR, no row 52"
fe_world_knob head-branch-required true
fe_world_knob answer-status-once 502
pn_stored issue-7-j1-open_pr-1
pn_next
e2e_expect_equal 0 "$E2E_RC" "pass 1 exit status ($E2E_ERR)"
e2e_expect_equal 1 "$(printf '%s\n' "$E2E_OUT" | grep -c 'EFFECT_FAILED job=issue-7-j1 row=21 write_failed')" "the EFFECT_FAILED line"
pn_py "j = job()
print('after 1', j['state'], origin(), shown(j.get('head_sha')), j.get('push_pending'), len(pulls()))"
e2e_expect_line "after 1 open_pr <H> <H> None 0"
pn_next
e2e_expect_equal 0 "$E2E_RC" "pass 2 exit status ($E2E_ERR)"
pn_py "j = job()
print('after 2', rows(), j['state'], j.get('pr'), len(pulls()), count('push_started'))"
e2e_expect_line "after 2 21 gate 8 1 1"
fe_art_state 7
fi

if pu_run PU-N7; then
_flow_test_begin "factory next: a sync reading the PR head equal to push_pending adopts it, no row 52 (PU-N7)"
pn_setup pu-n7-adopt gate
e2e_describe "design-step E-12 (Pass.sync treats a PR head equal to push_pending as the engine's own push): job 7 in gate with PR 12, head_sha B, push_pending H (a crash after the push), the bare origin's job branch H -> one pass: no row 52, head_sha H, push_pending null, one push_adopted {sha: H} line"
pn_pull
_fe_in_scratch git --git-dir="$E2E_DIR/origin.git" fetch -q "$PN_C" "+HEAD:refs/heads/feature/issue-7-x-2" \
  || _e2e_result fail "the clone's HEAD on the bare origin"
pn_job ".head_sha = \"$PN_B\" | .push_pending = \"$PN_H\""
pn_next
e2e_expect_equal 0 "$E2E_RC" "next exit status ($E2E_ERR)"
pn_py "j = job()
print('result', repr(rows()), shown(j.get('head_sha')), j.get('push_pending'), ev('push_adopted'))"
e2e_expect_line "result '' <H> None ['{\"sha\": \"<H>\", \"type\": \"push_adopted\"}']"
fe_art_state 7
fi

if pu_run PU-N8; then
_flow_test_begin "factory next: a create whose answer was lost is adopted by the replay; one PR (PU-N8)"
pn_setup pu-n8-lost open_pr
e2e_describe "design-step E-15 'Look first for pr_create': the world's drop-answer-once on the create -> pass 1 EFFECT_FAILED write_failed (the PR exists in the world); pass 2 -> row 21, the PR adopted: one PR, one POST to pulls, job.pr 8"
fe_world_knob head-branch-required true
fe_world_knob drop-answer-once true
pn_stored issue-7-j1-open_pr-1
pn_next
e2e_expect_equal 1 "$(printf '%s\n' "$E2E_OUT" | grep -c 'EFFECT_FAILED job=issue-7-j1 row=21 write_failed')" "the EFFECT_FAILED line"
pn_next
e2e_expect_equal 0 "$E2E_RC" "pass 2 exit status ($E2E_ERR)"
pn_py "j = job()
print('result', rows(), j['state'], j.get('pr'), len(pulls()), posts('POST', '/pulls'))"
e2e_expect_line "result 21 gate 8 1 1"
fe_art_state 7
fi

if pu_run PU-N9; then
_flow_test_begin "factory next: a pr_edit whose answer was lost is not sent twice (PU-N9)"
pn_setup pu-n9-edit open_pr
e2e_describe "design-step E-15 'Look first for pr_edit': job 7 with PR 12 (head the bare origin's branch); the world's drop-answer-once on the PATCH -> pass 1 EFFECT_FAILED write_failed; pass 2 -> row 21, the edit counted sent: exactly one PATCH of pulls/12 in the world, and the PR body's line 1 marker names the first pr_edit intent"
pn_pull
fe_world_knob drop-answer-once true
pn_stored issue-7-j1-open_pr-1
pn_next
e2e_expect_equal 1 "$(printf '%s\n' "$E2E_OUT" | grep -c 'EFFECT_FAILED job=issue-7-j1 row=21 write_failed')" "the EFFECT_FAILED line"
pn_next
e2e_expect_equal 0 "$E2E_RC" "pass 2 exit status ($E2E_ERR)"
pn_py "ids = [d['id'] for d in lines() if d.get('type') == 'intent_recorded' and d.get('kind') == 'pr_edit']
body = [p for p in pulls() if p['number'] == 12][0]['body']
print('result', rows(), job()['state'], posts('PATCH', '/pulls/12'), len(ids), body.split(chr(10))[0] == '<!-- FLOW_FACTORY job=issue-7-j1 event=%s -->' % ids[0])"
e2e_expect_line "result 21 gate 1 2 True"
fe_art_state 7
fi

# pn_held_push — pass 1 of a held push: tiers.push confirm in PN_USER is the
# caller's; a stored open_pr result; one pass -> row 40. Prints nothing;
# sets PN_I to the held intent's id.
pn_held_push() {
  pn_stored issue-7-j1-open_pr-1
  pn_next
  e2e_expect_equal 0 "$E2E_RC" "the parking pass's exit status ($E2E_ERR)"
  PN_I=$(jq -r '.pending_intent.id // empty' "$PN_J/job.json")
  export PN_I
}

if pu_run PU-N10; then
_flow_test_begin "factory next: tiers.push confirm parks a held push; one confirmation pushes once and creates the PR (PU-N10)"
PN_USER='.tiers.push = "confirm" | .tiers.prCreate = "autonomous"'
pn_setup pu-n10-held open_pr
e2e_describe "design-step E-16: tiers.push confirm, tiers.prCreate autonomous -> pass 1 row 40: pending_intent {kind push, key [push], sha H, branch} with an id issue-7-j1-40-<k>, one push_held line, nothing pushed; pass 2 with a stored confirm of that id -> row 41 releases the push (push_job_branch's pushed {sha} line, E-12 step 5, then the release's pushed {sha, intent} line), the replay's row 21 is covered by that credit and creates the PR (its push finds H on the remote and appends one more pushed {sha}, E-12 step 2): rows 40 41 21, the job in gate, the branch H, one PR"
fe_world_knob head-branch-required true
pn_held_push
pn_py "j = job(); pi = j.get('pending_intent') or {}
print('parked', rows(), j['state'], pi.get('kind'), pi.get('key'), shown(pi.get('sha')), pi.get('branch'), origin(), count('push_held'))"
e2e_expect_line "parked 40 waiting_operator push ['push'] <H> feature/issue-7-x-2 absent 1"
pn_confirm "$PN_I"
pn_next
e2e_expect_equal 0 "$E2E_RC" "pass 2 exit status ($E2E_ERR)"
pn_py "j = job()
print('released', rows(), j['state'], origin(), len(pulls()), [d.get('intent') == os.environ['PN_I'] for d in lines() if d.get('type') == 'pushed'])"
e2e_expect_line "released 40 41 21 gate <H> 1 [False, True, False]"
fe_art_state 7
fi

if pu_run PU-N11; then
_flow_test_begin "factory next: a held push released with a protected commit runs no git and the replay meets row 21f (PU-N11)"
PN_USER='.tiers.push = "confirm" | .tiers.prCreate = "autonomous"'
pn_setup pu-n11-protected open_pr
e2e_describe "design-step E-13, E-16 and spec.md 'the pre-push check in seamed tests': H adds CODEOWNERS; pass 1 under a seam giving prepush_fails false parks the push (row 40); pass 2, the seam with no prepush_fails and a stored confirm -> the release's own check refuses (one push_refused line), row 41 applies and the replay's real pre-push check gives row 21f: rows 40 41 21f, needs_human, nothing pushed"
pn_commit CODEOWNERS '* @x' >/dev/null
pn_seam '.derived_inputs.prepush_fails = false'
pn_held_push
pn_seam 'del(.derived_inputs)'
pn_confirm "$PN_I"
pn_next
e2e_expect_equal 0 "$E2E_RC" "pass 2 exit status ($E2E_ERR)"
pn_py "print('result', rows(), job()['state'], origin(), count('push_refused'))"
e2e_expect_line "result 40 41 21f needs_human absent 1"
fe_art_state 7
fi

if pu_run PU-N12; then
_flow_test_begin "factory next: a held push the PR head already shows is observed by row 41e, no git push (PU-N12)"
PN_USER='.tiers.push = "confirm" | .tiers.issueUpdate = "autonomous"'
pn_setup pu-n12-observed open_pr
e2e_describe "design-step E-16 (row 41e for a held push: the PR head Pass.sync read equals pending_intent.sha): job 7 with PR 12 whose head is the bare origin's branch; pass 1 parks the push of H (row 40); the person pushes H to the bare origin; pass 2 -> row 41e, one pushed {sha H, intent, observed true} line, head_sha H, pending_intent null; the replay's row 21 is covered by that line's credit, its push finds H on the remote (E-12 step 2: one pushed {sha} line, no git push) and it edits PR 12: rows 40 41e 21, and the git stand-in logged no push in pass 2"
pn_pull
pn_held_push
_fe_in_scratch git --git-dir="$E2E_DIR/origin.git" fetch -q "$PN_C" "+HEAD:refs/heads/feature/issue-7-x-2" \
  || _e2e_result fail "the person's push of H"
cp "$FE_FIXTURES/bin/git" "$E2E_BIN/git"
printf '%s\n' "$E2E_DIR/git.log" > "$E2E_BIN/git-log"
pn_next
e2e_expect_equal 0 "$E2E_RC" "pass 2 exit status ($E2E_ERR)"
pn_py "j = job()
pushes = [l for l in open(os.path.join(E, 'git.log')) if '\"push\"' in l]
print('result', rows(), shown(j.get('head_sha')), j.get('pending_intent'), [(shown(d.get('sha')), d.get('intent') == os.environ['PN_I'], d.get('observed')) for d in lines() if d.get('type') == 'pushed'], len(pushes))"
e2e_expect_line "result 40 41e 21 <H> None [('<H>', True, True), ('<H>', False, None)] 0"
fe_art_state 7
fi

if pu_run PU-N13; then
_flow_test_begin "factory next: a confirmation after the clone HEAD moved pushes nothing and stays held (PU-N13)"
PN_USER='.tiers.push = "confirm"'
pn_setup pu-n13-moved open_pr
e2e_describe "design-step E-16 (a confirm whose clone HEAD is no longer sha is refused push_head_moved): pass 1 parks the push of H; a new commit in the clone; pass 2 with a stored confirm -> a line naming push_head_moved, the job still waiting_operator holding the push of H, the bare origin's branch absent"
pn_held_push
pn_commit src/z.py >/dev/null
pn_confirm "$PN_I"
pn_next
e2e_expect_equal 1 "$(printf '%s\n' "$E2E_OUT" | grep -c 'push_head_moved')" "the push_head_moved line"
pn_py "j = job()
print('result', rows(), j['state'], j['pending_intent']['kind'], shown(j['pending_intent']['sha']), origin())"
e2e_expect_line "result 40 waiting_operator push <H> absent"
fe_art_state 7
fi

if pu_run PU-N14; then
_flow_test_begin "factory next: push and prCreate both confirm ask twice, once per write, and end with one push and one PR (PU-N14)"
PN_USER='.tiers.push = "confirm" | .tiers.prCreate = "confirm"'
pn_setup pu-n14-twice open_pr
e2e_describe "design-step E-16: pass 1 parks the push (row 40); pass 2 confirms it -> row 41, the replay's row 21 is covered for the push by the pushed line's credit and parks again for the PR create (row 40, pending_intent kind pr_create, held_result kept); pass 3 confirms the create -> row 41 runs it, the replay's row 21 records no second PR write: rows 40 41 40 41 21, the job in gate, one git push on the stand-in's log, one PR, no PATCH, job.pr 8, one pr_recorded line, held_result null"
fe_world_knob head-branch-required true
cp "$FE_FIXTURES/bin/git" "$E2E_BIN/git"
printf '%s\n' "$E2E_DIR/git.log" > "$E2E_BIN/git-log"
pn_held_push
pn_confirm "$PN_I"
pn_next
e2e_expect_equal 0 "$E2E_RC" "pass 2 exit status ($E2E_ERR)"
pn_py "j = job(); pi = j.get('pending_intent') or {}
print('second park', rows(), j['state'], pi.get('kind'), isinstance(j.get('held_result'), dict))"
e2e_expect_line "second park 40 41 40 waiting_operator pr_create True"
pn_confirm "$(jq -r .pending_intent.id "$PN_J/job.json")" 10
pn_next
e2e_expect_equal 0 "$E2E_RC" "pass 3 exit status ($E2E_ERR)"
pn_py "j = job()
pushes = [l for l in open(os.path.join(E, 'git.log')) if '\"push\", \"--porcelain\"' in l]
print('result', rows(), j['state'], len(pushes), len(pulls()), posts('PATCH', '/pulls'), j.get('pr'), count('pr_recorded'), j.get('held_result'))"
e2e_expect_line "result 40 41 40 41 21 gate 1 1 0 8 1 None"
fe_art_state 7
fi

if pu_run PU-N15; then
_flow_test_begin "factory next: a PR whose head is not the pushed commit fails the stage and keeps job.pr; the retry edits that PR (PU-N15)"
pn_setup pu-n15-mismatch open_pr
e2e_describe "design-step E-15 'After the write': the world's create-head-once set to B -> pass 1: StageFails pr_head_mismatch replaces the result (one stage_result_replaced line), job.pr 8 kept on disk with one pr_recorded line; pass 2 -> row 39; a new stored open_pr result (open_pr-2) -> pass 3 records a pr_edit of PR 8, and the world holds one PR"
fe_world_knob head-branch-required true
fe_world_knob create-head-once "\"$PN_B\""
pn_stored issue-7-j1-open_pr-1
pn_next
e2e_expect_equal 0 "$E2E_RC" "pass 1 exit status ($E2E_ERR)"
pn_py "j = job()
print('after 1', [d['detail'] for d in lines() if d.get('type') == 'stage_result_replaced'], j.get('pr'), count('pr_recorded'))"
e2e_expect_line "after 1 ['pr_head_mismatch'] 8 1"
# The answer's head was B once; from now on the PR's head follows the branch.
jq '.pulls |= map(if .number == 8 then del(.head_sha) else . end)' "$FE_WORLD" > "$FE_WORLD.t" && mv "$FE_WORLD.t" "$FE_WORLD"
pn_next
pn_py "print('after 2', rows(), job()['state'])"
e2e_expect_line "after 2 39 open_pr"
pn_stored issue-7-j1-open_pr-2 '{}' stage_succeeded 2
pn_next
pn_py "def target(i):
    argv = json.load(open(os.path.join(J, 'outbox', i + '.json'), encoding='utf-8'))['argv']
    return [a for a in argv if a.startswith('repos/')][0].split('/', 3)[-1]
print('after 3', [(d.get('kind'), target(d['id'])) for d in lines() if d.get('type') == 'intent_recorded' and d.get('kind', '').startswith('pr_')], len(pulls()))"
e2e_expect_line "after 3 [('pr_create', 'pulls'), ('pr_edit', 'pulls/8')] 1"
fe_art_state 7
fi

if pu_run PU-N16; then
_flow_test_begin "factory next: a confirm naming another intent releases nothing and leaves the push held (PU-N16)"
PN_USER='.tiers.push = "confirm"'
pn_setup pu-n16-other open_pr
e2e_describe "design-step E-16 (row 41's id must equal pending_intent.id, else IntentNotPending, refused and dropped as for a held outbox write; NX28's refusal line): pass 1 parks the push; pass 2 with a stored confirm of issue-7-j1-40-99 -> exit 3, INTENT_NOT_PENDING=issue-7-j1-40-99 pending=<the held id>, the confirm dropped, still held, nothing pushed"
pn_held_push
pn_confirm issue-7-j1-40-99
pn_next
e2e_expect_equal 3 "$E2E_RC" "pass 2 exit status (a refusal)"
e2e_expect_equal 1 "$(printf '%s\n' "$E2E_OUT" | grep -c "INTENT_NOT_PENDING=issue-7-j1-40-99 pending=$PN_I")" "the refusal line"
pn_py "j = job()
print('result', rows(), j['state'], j['pending_intent']['kind'], origin(), [p for p in pending() if 'person_confirm' in p])"
e2e_expect_line "result 40 waiting_operator push absent []"
fe_art_state 7
fi

if pu_run PU-N18; then
_flow_test_begin "factory next: a create GitHub refuses with 422 fails the stage once, no POST every pass (PU-N18)"
pn_setup pu-n18-refused open_pr
e2e_describe "design-step E-15 'When the write runs': the world's answer-status-once 422 on the create -> pass 1: one stage_result_replaced line with detail pr_write_refused 422; pass 2 -> row 39, attempt 1; the world saw one POST to pulls"
fe_world_knob head-branch-required true
fe_world_knob answer-status-once 422
pn_stored issue-7-j1-open_pr-1
pn_next
pn_py "print('after 1', [d['detail'] for d in lines() if d.get('type') == 'stage_result_replaced'])"
e2e_expect_line "after 1 ['pr_write_refused 422']"
pn_next
pn_py "j = job()
print('after 2', rows(), j['state'], j['attempt'], len(creates()))"
e2e_expect_line "after 2 39 open_pr 1 1"
fe_art_state 7
fi

if pu_run PU-N19; then
_flow_test_begin "factory next: the push credit covers only the commit confirmed; a rework commit parks again (PU-N19)"
PN_USER='.tiers.push = "confirm" | .tiers.prCreate = "autonomous"'
pn_setup pu-n19-credit open_pr
e2e_describe "design-step E-16 (the credit is a pushed line naming a row-40 intent whose sha is the commit this decision would push, never job.head_sha): pass 1 and 2 as PU-N10 (the job in gate, the branch H); the job then in rework with a stored rework stage_succeeded at a new commit S2 -> row 40 parks again with a held push of S2, the branch still H"
fe_world_knob head-branch-required true
pn_held_push
pn_confirm "$PN_I"
pn_next
pn_py "print('confirmed', rows(), job()['state'])"
e2e_expect_line "confirmed 40 41 21 gate"
PN_S2=$(pn_commit src/rework.py)
export PN_S2
fe_mask_text "$PN_S2" "<S2>"
pn_job '.state = "rework"'
pn_stored issue-7-j1-rework-1 '{}' stage_succeeded 11
pn_next
e2e_expect_equal 0 "$E2E_RC" "pass 3 exit status ($E2E_ERR)"
pn_py "j = job(); pi = j.get('pending_intent') or {}
print('result', rows(), j['state'], pi.get('kind'), shown(pi.get('sha')), origin())"
e2e_expect_line "result 40 41 21 40 waiting_operator push <S2> <H>"
fe_art_state 7
fi

if pu_run PU-N20; then
_flow_test_begin "factory next: with only prCreate confirm the push is held first and released by 41k, then the PR asks once (PU-N20)"
PN_USER='.tiers.push = "journal" | .tiers.prCreate = "confirm"'
pn_setup pu-n20-order open_pr
e2e_describe "design-step E-16: tiers.push journal, tiers.prCreate confirm -> pass 1 row 40 holds the push, and its line says it is released at the next pass with no confirmation; pass 2 -> row 41k releases it with no confirm and the replay parks for the PR create (row 40); pass 3 confirms it -> row 41: one push, made before the PR (pulls-create.jsonl holds one line, head_present true), one PR, no PATCH, the job in gate"
fe_world_knob head-branch-required true
pn_held_push
e2e_expect_equal 1 "$(printf '%s\n' "$E2E_OUT" | grep -c "PUSH_HELD job=issue-7-j1 intent=$PN_I .*released at the next pass with no confirmation")" "the hold's line"
pn_next
e2e_expect_equal 0 "$E2E_RC" "pass 2 exit status ($E2E_ERR)"
pn_py "j = job(); pi = j.get('pending_intent') or {}
print('after 2', rows(), j['state'], pi.get('kind'), origin())"
e2e_expect_line "after 2 40 41k 40 waiting_operator pr_create <H>"
pn_confirm "$(jq -r .pending_intent.id "$PN_J/job.json")" 10
pn_next
e2e_expect_equal 0 "$E2E_RC" "pass 3 exit status ($E2E_ERR)"
pn_py "j = job()
print('result', rows(), j['state'], [c.get('head_present') for c in creates()], len(pulls()), posts('PATCH', '/pulls'))"
e2e_expect_line "result 40 41k 40 41 21 gate [True] 1 0"
fe_art_state 7
fi

if pu_run PU-N21; then
_flow_test_begin "factory next: a held create GitHub refuses fails the stage through the release, decided once (PU-N21)"
PN_USER='.tiers.push = "autonomous" | .tiers.prCreate = "confirm"'
pn_setup pu-n21-release open_pr
e2e_describe "design-step E-16 (a StageFails raised while a held write is released): as PU-N20 to the second park; the world's answer-status-once 422; pass 3 confirms the create -> row 41 applies (the job in open_pr), one pending stage_failed with detail pr_write_refused 422 and args.held naming the create's intent, one stage_result_replaced line from 'held <id>', pending_intent and held_result null; pass 4 decides it once -> row 39, attempt 1; the world saw one POST to pulls"
fe_world_knob head-branch-required true
pn_held_push
pn_next
PN_I2=$(jq -r .pending_intent.id "$PN_J/job.json")
export PN_I2
fe_world_knob answer-status-once 422
pn_confirm "$PN_I2" 10
pn_next
e2e_expect_equal 0 "$E2E_RC" "pass 3 exit status ($E2E_ERR)"
pn_py "j = job()
fails = [rec(p) for p in pending() if p.endswith('-stage_failed.json')]
print('after 3', rows(), j['state'], [(f['args'].get('detail'), f['args'].get('held') == os.environ['PN_I2']) for f in fails], [(d['from'] == 'held ' + os.environ['PN_I2'], d['detail']) for d in lines() if d.get('type') == 'stage_result_replaced'], j.get('pending_intent'), j.get('held_result'))"
e2e_expect_line "after 3 40 41k 40 41 open_pr [('pr_write_refused 422', True)] [(True, 'pr_write_refused 422')] None None"
pn_next
pn_py "j = job()
print('after 4', rows(), j['state'], j['attempt'], len(creates()))"
e2e_expect_line "after 4 40 41k 40 41 39 open_pr 1 1"
fe_art_state 7
fi

if pu_run PU-N22; then
_flow_test_begin "factory next: a held push rejected at its release, the pass stopped and run again, gives one stage_failed (PU-N22)"
PN_USER='.tiers.push = "confirm"'
pn_setup pu-n22-rejected open_pr
e2e_describe "design-step E-16 steps (ii) and the args.held check: pass 1 parks the push; a foreign commit X on the bare origin's job branch; pass 2 confirms it under hooks.stop_after_replace_write (the pass ends right after the new pending file); the pass run again -> the release row applies, exactly one pending stage_failed with detail push_rejected; pass 4 decides it once -> row 39, attempt 1; the branch still X"
pn_held_push
pn_foreign
pn_confirm "$PN_I"
pn_seam '.hooks.stop_after_replace_write = true'
pn_next
pn_seam 'del(.hooks)'
pn_next
e2e_expect_equal 0 "$E2E_RC" "the run again's exit status ($E2E_ERR)"
pn_py "j = job()
fails = [rec(p) for p in pending() if p.endswith('-stage_failed.json')]
print('after rerun', rows(), j['state'], [str(f['args'].get('detail')).split(' ')[0] for f in fails], origin())"
e2e_expect_line "after rerun 40 41 open_pr ['push_rejected'] <X>"
pn_next
pn_py "j = job()
print('after 4', rows(), j['state'], j['attempt'], origin())"
e2e_expect_line "after 4 40 41 39 open_pr 1 <X>"
fe_art_state 7
fi

if pu_run PU-N23; then
_flow_test_begin "factory next: the replay's create refused after a released push gives one stage_failed and keeps head_sha (PU-N23)"
PN_USER='.tiers.push = "confirm" | .tiers.prCreate = "autonomous"'
pn_setup pu-n23-replay open_pr
e2e_describe "design-step E-16 (a StageFails inside replay()): pass 1 parks the push; the world's answer-status-once 422; pass 2 confirms -> the push lands, row 41 applies, the replayed row 21's create is refused: one pending stage_failed with detail pr_write_refused 422 and args.held naming the released intent, head_sha H on disk, held_result and confirmed_intent null; pass 3 decides it once in open_pr -> row 39, attempt 1; one POST"
fe_world_knob head-branch-required true
pn_held_push
fe_world_knob answer-status-once 422
pn_confirm "$PN_I"
pn_next
e2e_expect_equal 0 "$E2E_RC" "pass 2 exit status ($E2E_ERR)"
pn_py "j = job()
fails = [rec(p) for p in pending() if p.endswith('-stage_failed.json')]
print('after 2', rows(), j['state'], origin(), [(f['args'].get('detail'), f['args'].get('held') == os.environ['PN_I']) for f in fails], shown(j.get('head_sha')), j.get('held_result'), j.get('confirmed_intent'))"
e2e_expect_line "after 2 40 41 open_pr <H> [('pr_write_refused 422', True)] <H> None None"
pn_next
pn_py "j = job()
print('after 3', rows(), j['state'], j['attempt'], len(creates()))"
e2e_expect_line "after 3 40 41 39 open_pr 1 1"
fe_art_state 7
PN_USER='.tiers.push = "confirm" | .tiers.prCreate = "autonomous"'
pn_setup pu-n23-mismatch open_pr
e2e_describe "design-step E-15 'After the write' inside replay() (E-16: the nested StageFails keeps what landed, as keep_kill does outside a replay): pass 1 parks the push; the world's create-head-once set to B; pass 2 confirms -> the push lands, row 41 applies, the replayed row 21's create answers PR 8 with head B: one pending stage_failed with detail pr_head_mismatch and args.held naming the released intent, job.pr 8 on disk with one pr_recorded line, head_sha H"
fe_world_knob head-branch-required true
pn_held_push
fe_world_knob create-head-once "\"$PN_B\""
pn_confirm "$PN_I"
pn_next
e2e_expect_equal 0 "$E2E_RC" "case mismatch: pass 2 exit status ($E2E_ERR)"
pn_py "j = job()
fails = [rec(p) for p in pending() if p.endswith('-stage_failed.json')]
print('mismatch', rows(), j['state'], [(f['args'].get('detail', '').split(' ')[0], f['args'].get('held') == os.environ['PN_I']) for f in fails], j.get('pr'), count('pr_recorded'), shown(j.get('head_sha')))"
e2e_expect_line "mismatch 40 41 open_pr [('pr_head_mismatch', True)] 8 1 <H>"
fe_art_state 7
fi

if pu_run PU-N24; then
_flow_test_begin "factory next: a push with no answer keeps the result and its marked lease, and lands once git answers (PU-N24)"
PN_USER='.flow.factory.nextBudgetSeconds = 150'
pn_setup pu-n24-no-answer open_pr
e2e_describe "design-step E-12 (no answer is an ordinary effect failure, the result kept; the result-in-hand marker): the git stand-in's git-no-answer lists the ls-remote of the job branch that push_job_branch runs before the push call (its 60 s limit; the push call itself has 1800 s, and PU-P7 covers its no answer with a shorter driver limit) -> the same Refused push_failed no_answer; pass 1 and pass 2 -> EFFECT_FAILED ... push_failed no_answer, the stored stage_succeeded kept, no stage_result_replaced line, no report_refused line, the lease's revoked_holding_result open_pr; the knob removed, pass 3 -> row 21, the branch H"
fe_world_knob head-branch-required true
cp "$FE_FIXTURES/bin/git" "$E2E_BIN/git"
printf 'ls-remote refs/heads/feature/issue-7-x-2\n' > "$E2E_BIN/git-no-answer"
pn_stored issue-7-j1-open_pr-1
for PN_K in 1 2; do
  pn_next
  e2e_expect_equal 1 "$(printf '%s\n' "$E2E_OUT" | grep -c 'EFFECT_FAILED job=issue-7-j1 row=21 push_failed no_answer')" "pass $PN_K: the EFFECT_FAILED line"
  pn_py "print('after $PN_K', repr(rows()), pending(), count('stage_result_replaced'), count('report_refused'), lease('issue-7-j1-open_pr-1').get('revoked_holding_result'))"
  e2e_expect_line "after $PN_K '' ['00000000000000000001-stage_succeeded.json'] 0 0 open_pr"
done
rm -f "$E2E_BIN/git-no-answer"
pn_next
e2e_expect_equal 0 "$E2E_RC" "pass 3 exit status ($E2E_ERR)"
pn_py "print('after 3', rows(), job()['state'], origin())"
e2e_expect_line "after 3 21 gate <H>"
fe_art_state 7
fi

if pu_run PU-N25; then
_flow_test_begin "factory next: a head change applied before the result revokes the lease without the marker; the result is dropped (PU-N25)"
pn_setup pu-n25-stale open_pr
e2e_describe "design-step E-12 (the result-in-hand rule is limited to the decision that holds the result): job 7 in open_pr with PR 12 and head_sha H; a stored open_pr stage_succeeded; a foreign commit X on the bare origin's job branch, which the PR follows -> pass 1: row 52 (github_change comes first), the lease revoked with no revoked_holding_result; pass 2: the result dropped as report_refused lease_revoked, never decided in gate, nothing pushed"
pn_pull
pn_job ".head_sha = \"$PN_H\""
pn_stored issue-7-j1-open_pr-1
pn_foreign
pn_next
pn_py "l = lease('issue-7-j1-open_pr-1')
print('after 1', rows(), job()['state'], l['revoked_at'] is not None, 'revoked_holding_result' in l)"
e2e_expect_line "after 1 52 gate True False"
pn_next
pn_py "print('after 2', rows(), [(d['reason'], d['directive']) for d in lines() if d.get('type') == 'report_refused'], count('push_started'), origin())"
# Row 52's 'record the foreign head' is a 1g effect, so head_sha stays and
# the next sync reads the same change: row 52 applies again, in gate (T:52).
e2e_expect_line "after 2 52 52 [('lease_revoked', 'issue-7-j1-open_pr-1')] 0 <X>"
fe_art_state 7
fi

# pn_marked <name> — PU-N25b and PU-N25c's first two passes: job 7 in
# open_pr with PR 12 and head_sha H, a stored open_pr result; pass 1 under
# hooks.before_effect committing CODEOWNERS (row 21's push refused, the
# result kept); a foreign commit X on the job branch; pass 2.
pn_marked() {
  pn_setup "$1" open_pr
  pn_pull
  pn_job ".head_sha = \"$PN_H\""
  pn_stored issue-7-j1-open_pr-1
  pn_seam ".hooks.before_effect = \"$(pn_hook_commit CODEOWNERS)\""
  pn_next
  pn_seam 'del(.hooks)'
  pn_py "l = lease('issue-7-j1-open_pr-1')
print('after 1', repr(rows()), l['revoked_at'] is not None, l.get('revoked_holding_result'))"
  e2e_expect_line "after 1 '' True open_pr"
  pn_foreign
  pn_next
}

if pu_run PU-N25b; then
_flow_test_begin "factory next: a marked lease loses its marker at row 52, so the kept result is not decided in gate (PU-N25b)"
e2e_describe "design-step E-12 (the marker names a state; a later leaving row that does not hold the result removes it): pass 1 as PU-N3 keeps the result with the lease marked open_pr; a foreign commit; pass 2 -> row 52; pass 3 -> the result dropped as report_refused lease_revoked, no push_started line, the branch still X"
pn_marked pu-n25b-marked
pn_py "print('after 2', rows(), job()['state'])"
e2e_expect_line "after 2 52 gate"
pn_next
pn_py "print('after 3', rows(), [d['reason'] for d in lines() if d.get('type') == 'report_refused'], count('push_started'), origin())"
# As in PU-N25, row 52 applies again in gate, since head_sha stays (1g).
e2e_expect_line "after 3 52 52 ['lease_revoked'] 0 <X>"
fe_art_state 7
fi

if pu_run PU-N25c; then
_flow_test_begin "factory next: row 52 removes revoked_holding_result from an already revoked lease (PU-N25c)"
e2e_describe "design-step E-12: PU-N25b to its pass 2 -> the lease file has no revoked_holding_result key"
pn_marked pu-n25c-unmarked
pn_py "l = lease('issue-7-j1-open_pr-1')
print('after 2', rows(), l['revoked_at'] is not None, 'revoked_holding_result' in l)"
e2e_expect_line "after 2 52 True False"
fe_art_state 7
fi

if pu_run PU-N26; then
_flow_test_begin "factory next: row 40 holds the push first for row 27, which lists push in writes without the push effect (PU-N26)"
PN_USER='.tiers.push = "confirm"'
pn_setup pu-n26-no-effect review
e2e_describe "design-step F-17 (#359 plan W5-1: a row that lists push in writes is held as a row with the push effect is: the push first, whatever tiers.push resolves to): the seam gives the 1f facts as built_inputs (ledger_passes true, escalated, head_moved and unresolved_findings false, #359 F-03) and every unbuilt fact false; a stored review stage_succeeded that row 27 decides under tiers.push confirm -> row 40 parks with a held push of H (pending_intent kind push, one push_held line), no intent_kind_not_built, nothing pushed, the stored result consumed"
pn_seam '.built_inputs = {"ledger_passes": true, "escalated": false, "head_moved": false, "unresolved_findings": false}'
pn_stored issue-7-j1-review-1
pn_next
e2e_expect_equal 0 "$(printf '%s\n' "$E2E_OUT" | grep -c 'intent_kind_not_built')" "no intent_kind_not_built"
pn_py "j = job(); pi = j.get('pending_intent') or {}
print('result', repr(rows()), j['state'], pi.get('kind'), shown(pi.get('sha')), count('push_held'), origin(), pending())"
e2e_expect_line "result '40' waiting_operator push <H> 1 absent []"
fe_art_state 7
fi

if pu_run PU-N27; then
_flow_test_begin "factory next: a 422 on a released assign_label stays an effect failure (PU-N27)"
PN_USER='.tiers.issueAssign = "confirm"'
pn_setup pu-n27-assign prepare
e2e_describe "design-step E-15 (the 4xx rule of run_recorded is for pr_create and pr_edit only): a stored prepare stage_succeeded parks by row 40 with a held assign_label; the world's answer-status-once 422; one confirmation -> EFFECT_FAILED ... write_failed, the job still waiting_operator with pending_intent unchanged, no stage_failed pending file, no stage_result_replaced line"
pn_stored issue-7-j1-prepare-1
pn_next
PN_I=$(jq -r '.pending_intent.id // empty' "$PN_J/job.json")
pn_py "print('parked', rows(), job()['state'], (job().get('pending_intent') or {}).get('kind'))"
e2e_expect_line "parked 40 waiting_operator assign_label"
fe_world_knob answer-status-once 422
pn_confirm "$PN_I"
pn_next
e2e_expect_equal 1 "$(printf '%s\n' "$E2E_OUT" | grep -c 'EFFECT_FAILED job=issue-7-j1 row=41 write_failed')" "the EFFECT_FAILED line"
pn_py "j = job()
print('result', rows(), j['state'], j['pending_intent']['id'] == '$PN_I', [p for p in pending() if 'stage_failed' in p], count('stage_result_replaced'))"
e2e_expect_line "result 40 waiting_operator True [] 0"
fe_art_state 7
fi

if pu_run PU-N28; then
_flow_test_begin "factory next: a missing engine copy fails the stage before any push; out/pr.md is never read (PU-N28)"
pn_setup pu-n28-copy open_pr
e2e_describe "design-step E-15 Copy and spec.md 'where row 21 reads the PR text': a stored open_pr stage_succeeded with no J/pr/<did>.md and a valid out/pr.md in the job's io folder -> one stage_result_replaced line with detail pr_md_invalid missing_copy, no push_started line, the branch absent, no create in the world; pass 2 -> row 39, attempt 1"
fe_world_knob head-branch-required true
PN_NO_COPY=1 pn_stored issue-7-j1-open_pr-1
pn_pr_md > "$(jq -r .io_dir "$PN_J/job.json")/out/pr.md"
pn_next
pn_py "print('after 1', [d['detail'] for d in lines() if d.get('type') == 'stage_result_replaced'], count('push_started'), origin(), len(creates()))"
e2e_expect_line "after 1 ['pr_md_invalid missing_copy'] 0 absent 0"
pn_next
pn_py "j = job()
print('after 2', rows(), j['state'], j['attempt'])"
e2e_expect_line "after 2 39 open_pr 1"
fe_art_state 7
fi

if pu_run PU-N29; then
_flow_test_begin "factory next: the pushed commit must be the stage result's head, at the push, the hold and the release (PU-N29)"
# Source: design-step E-12 step 1 (expect) and E-16 (effect_hold compares H
# with the result's head before it holds; the release reads head from the
# result file held_result names); spec.md 'the commit pushed after a stage'.
pn_setup pu-n29-push open_pr
e2e_describe "case push: a stored open_pr result whose head is S (H at setup), then a plain commit S2 adding src/x.py -> one stage_result_replaced with detail push_head_not_stage_head <S212> <H12>, no push_started, the branch absent, no create; pass 2 -> row 39, attempt 1"
pn_stored issue-7-j1-open_pr-1
PN_S2=$(pn_commit src/x.py); export PN_S2; fe_mask_text "$PN_S2" "<S2>"
pn_next
pn_py "print('push', [shown(d['detail']) for d in lines() if d.get('type') == 'stage_result_replaced'], count('push_started'), origin(), len(creates()))"
e2e_expect_line "push ['push_head_not_stage_head <S212> <H12>'] 0 absent 0"
pn_next
pn_py "j = job(); print('push 2', rows(), j['state'], j['attempt'])"
e2e_expect_line "push 2 39 open_pr 1"
fe_art_state 7

PN_USER='.tiers.push = "confirm"'
pn_setup pu-n29-hold open_pr
e2e_describe "case hold: tiers.push confirm, the same setup -> no push_held line, the same stage_result_replaced (the comparison runs before the hold)"
pn_stored issue-7-j1-open_pr-1
PN_S2=$(pn_commit src/x.py); export PN_S2; fe_mask_text "$PN_S2" "<S2>"
pn_next
pn_py "print('hold', count('push_held'), [shown(d['detail']) for d in lines() if d.get('type') == 'stage_result_replaced'], job()['state'])"
e2e_expect_line "hold 0 ['push_head_not_stage_head <S212> <H12>'] open_pr"
fe_art_state 7

PN_USER='.tiers.push = "confirm"'
pn_setup pu-n29-release open_pr
e2e_describe "case release: tiers.push confirm, a result whose head is H -> row 40 holds the push; the result file's head rewritten to B (H's parent); one confirmation -> the release fails push_head_not_stage_head <H12> <B12>: one pending stage_failed with args.held, one stage_result_replaced from 'held <id>', the branch absent"
pn_held_push
jq --arg b "$PN_B" '.head = $b' "$PN_J/results/issue-7-j1-open_pr-1.json" > "$E2E_DIR/r.t" && mv "$E2E_DIR/r.t" "$PN_J/results/issue-7-j1-open_pr-1.json"
pn_confirm "$PN_I"
pn_next
pn_py "fails = [rec(p) for p in pending() if p.endswith('-stage_failed.json')]
print('release', rows(), job()['state'], [(shown(f['args'].get('detail')), f['args'].get('held') == os.environ['PN_I']) for f in fails], [(d['from'] == 'held ' + os.environ['PN_I']) for d in lines() if d.get('type') == 'stage_result_replaced'], origin())"
e2e_expect_line "release 40 41 open_pr [('push_head_not_stage_head <H12> <B12>', True)] [True] absent"
fe_art_state 7

pn_setup pu-n29-stop open_pr
e2e_describe "case stop: the push case's setup, pass 1 under hooks.stop_after_replace_write, then run again -> the old stage_succeeded dropped, exactly one stage_failed with detail push_head_not_stage_head <S212> <H12> decided (row 39, attempt 1), no push_started"
pn_stored issue-7-j1-open_pr-1
PN_S2=$(pn_commit src/x.py); export PN_S2; fe_mask_text "$PN_S2" "<S2>"
pn_seam '.hooks.stop_after_replace_write = true'
pn_next
pn_seam 'del(.hooks)'
pn_next
pn_py "j = job(); print('stop', rows(), j['state'], j['attempt'], pending(), count('push_started'), count('stage_result_replaced'))"
e2e_expect_line "stop 39 open_pr 1 [] 0 1"
fe_art_state 7
fi

# pn_created — a created line for the job as it is now, so rebuild starts
# from it (the person suite's ps_created form).
pn_created() {
  jq -c --arg to "$1" '{type: "created", job: .key, time: "2026-11-16T00:00:00Z", pass: "p1", row: "1",
    event: "issue_labelled", from: null, to: $to, stay: false, effects_applied: [], effects_deferred: [],
    attempt: 0, channel: "engine", caller: {pid: 4242, start: "Mon Nov 16 00:00:00 2026", ancestry: [4242, 1]},
    record: .}' "$PN_J/job.json" >> "$PN_J/events.jsonl"
}

# pn_rebuild — job.json saved as live.json, replaced by '{', and rebuilt in a
# terminal as PS13 runs it.
pn_rebuild() {
  cp "$PN_J/job.json" "$E2E_DIR/live.json"
  printf '{' > "$PN_J/job.json"
  fe_person_terminal issue-7-j1 "$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh" rebuild 7
  e2e_expect_equal 0 "$E2E_RC" "rebuild exit status"
}

if pu_run PU-R1; then
_flow_test_begin "factory next: rebuild after a push whose job write was lost keeps push_pending, so the sync adopts it (PU-R1)"
pn_setup pu-r1-rebuild open_pr
e2e_describe "design-step E-12 step 5 (rebuild derives push_pending from push_started, pushed, push_rejected replacements and push_adopted): job 7 in open_pr with PR 12 (head the bare origin's branch) and head_sha H on the branch; a later commit S2 and a stored open_pr result at S2; the git stand-in's git-answer-late lists push and the pass is killed once the bare origin's branch is S2; rebuild; a pass whose sync reads the PR head -> no row 52, head_sha S2, push_pending null"
pn_pull
_fe_in_scratch git --git-dir="$E2E_DIR/origin.git" fetch -q "$PN_C" "+HEAD:refs/heads/feature/issue-7-x-2" \
  || _e2e_result fail "H on the bare origin"
pn_job ".head_sha = \"$PN_H\""
pn_created open_pr
PN_S2=$(pn_commit src/later.py); export PN_S2; fe_mask_text "$PN_S2" "<S2>"
pn_stored issue-7-j1-open_pr-1
cp "$FE_FIXTURES/bin/git" "$E2E_BIN/git"
printf 'push\n' > "$E2E_BIN/git-answer-late"
fe_bg r1 fe_e "$PN_FIX" next --executor headless
fe_wait_for 90 "[ \"\$(git --git-dir='$E2E_DIR/origin.git' rev-parse -q --verify refs/heads/feature/issue-7-x-2)\" = '$PN_S2' ]" \
  || _e2e_result fail "the bare origin's branch names S2 within 90 s"
_fe_cleanup
rm -f "$E2E_BIN/git-answer-late"
pn_py "print('killed', count('push_started'), count('pushed'), job().get('push_pending') is None)"
e2e_expect_line "killed 1 0 False"
pn_rebuild
pn_py "print('rebuilt', shown(job().get('push_pending')))"
e2e_expect_line "rebuilt <S2>"
pn_next
pn_py "j = job()
print('result', ' '.join(r for r in rows().split() if r == '52') or 'no-52', shown(j.get('head_sha')), j.get('push_pending'))"
e2e_expect_line "result no-52 <S2> None"
fe_art_state 7
fi

if pu_run PU-R2; then
_flow_test_begin "factory next: rebuild keeps the gate field, and row 52h's null (PU-R2)"
# Source: design-step E-10 (gate joins REPLAYED_FIELDS; rows that set or
# clear job.gate carry fields.gate) and E-12 step 5; the live job.json is
# the expected value, compared as PS13 compares (every field but updated_at,
# null and absent alike).
pn_setup pu-r2-gate gate
e2e_describe "case pass: job 7 in gate, a stored gate stage_succeeded whose record is a pass at H (diff risk normal); the seam gives valid_review_at_head and ledger_passes true (built_inputs, #359 F-03) -> row 23, job.gate set; rebuild -> the rebuilt job equals the live one"
pn_seam '.built_inputs = {"valid_review_at_head": true, "ledger_passes": true}'
PN_REC=$(jq -cn --arg h "$PN_H" --arg b "$PN_B" --arg rec "$PN_J/round-1/gate-$PN_H.json" '{head_sha: $h, base_sha: $b,
  merge_base: $b, gate_def_ref: ("refs/remotes/origin/main@" + $b + " none"), interpreter: "/usr/bin/python3",
  commands: [], advisory_checks: [], protected_violations: [], goal_status: null, goal_hash_ok: null,
  diff_risk: {level: "normal", high: false, reason: null, files: ["b.txt"]}, timeout_seconds: null, round: 1,
  ran_at: "2026-11-16T00:00:00Z", reused_from: null, definition_sha256: ("0" * 64), result: "pass"}')
pn_stored issue-7-j1-gate-1 "{\"gate\": $PN_REC}"
# The created line after the directive, as the launch records it: the slot
# taken and the stage launched once, so the job the rebuild starts from is
# the job the pass decides on.
pn_job '.stage_launches = {"gate": 1}'
pn_created gate
pn_next
pn_py "j = job(); print('live', rows(), j['state'], (j.get('gate') or {}).get('result'))"
e2e_expect_line "live 23 sync pass"
pn_rebuild
# The three fields the sync writes from its issue reads, which no event line
# carries, are left out, as is what PS13 leaves out.
PN_NORM='del(.updated_at, .head_sha, .issue_digest, .priority_high, .sync_seen) | with_entries(select(.value != null))'
e2e_expect_equal "" "$(diff <(jq -S "$PN_NORM" "$E2E_DIR/live.json") <(jq -S "$PN_NORM" "$PN_J/job.json" 2>/dev/null) | grep '^[<>]' | tr '\n' ';')" "pass: fields that differ between the live and the rebuilt job"
fe_art_state 7

pn_setup pu-r2-52h needs_human "d['reason'] = 'protected'; d['blocked_stage'] = 'gate'; d['pr'] = 12"
e2e_describe "case 52h: job 7 in needs_human holding a pass gate record (as after row 23 and a later park), PR 12 and head_sha H; a foreign commit X on the job branch -> row 52h, the live gate null and the row 52h transition line carrying fields.gate null; rebuild -> the rebuilt job equals the live one"
fe_world_pull 12 feature/issue-7-x-2 flow-e2e-engine write "the PR"
pn_job ".head_sha = \"$PN_H\" | .gate = {head_sha: \"$PN_H\", base_sha: \"$PN_B\", round: 1, result: \"pass\", record: \"$PN_J/round-1/gate-$PN_H.json\"}"
pn_created needs_human
pn_foreign
pn_next
pn_py "j = job()
print('live', rows(), j['state'], j.get('gate'), [('gate' in (d.get('fields') or {}), (d.get('fields') or {}).get('gate')) for d in lines() if d.get('type') == 'transition' and d.get('row') == '52h'])"
e2e_expect_line "live 52h gate None [(True, None)]"
pn_rebuild
e2e_expect_equal "" "$(diff <(jq -S "$PN_NORM" "$E2E_DIR/live.json") <(jq -S "$PN_NORM" "$PN_J/job.json" 2>/dev/null) | grep '^[<>]' | tr '\n' ';')" "52h: fields that differ between the live and the rebuilt job"
fe_art_state 7
fi

# ---------------------------------------------------------------- the confirm of a held push, and the push's time limit

# A held push (design-step E-16) is no outbox item: row 40 records it as
# pending_intent {id <job key>-40-<k>, kind push, key [push], sha, branch}
# and one push_held {id, sha, branch} events line, and its PUSH_HELD line tells the
# person to run `flow-factory.sh confirm <id>`. The person's commands look it
# up by that id: confirm (T:41 person_confirm, plan 2.3), status --intent
# (plan 2.3, read by the hook's confirm ask, references/three-tier-safety.md
# "For confirm it also shows the stored command") and the interactive
# executor's confirm item (design interactive_executor). The engine push's
# own call gets a time limit sized for an upload (design-step E-12 step 4,
# references/flow-factory.md "The pull request").
#
# Ways it can be wrong, written down before the code:
#   PH1  confirm, status --intent or the interactive item looks a held push
#        up in J/outbox alone, so its id is intent_unknown and row 41 is
#        never raised: the job waits until the person pushes by hand
#   PH2  the held push is shown without its commit or branch, or with a
#        first line the hook does not read (INTENT id=<id> ...), so the ask
#        is denied
#   PH3  confirm stores person_confirm for a held push whose pending sha is
#        not the one its push_held line recorded, so the person approves one
#        commit and row 41 pushes another
#   PH4  a held push id is released while the job waits on another intent,
#        or after it was pushed, or an id no push_held line names is found
#   PH5  the held PR write after the push (pr_create, pr_edit) stops
#        resolving once the push lookup is added
#   PH6  the push call keeps git()'s 60 s limit for metadata calls, so a
#        push that needs longer is killed every pass (no_answer) and the job
#        never moves; or ls-remote gets the long limit too; or a push call
#        stopped at its own limit is counted as a stage failure, or loses
#        push_pending or the stored result
#   PH7  confirm checks the held push only before its prompt, so a sha, an
#        id or a branch changed while the prompt waits is stored as
#        approved; or status --intent and the interactive item show a held
#        push whose pending sha is not the recorded one
#   PH8  the interactive item of a held push carries the outbox notice, which
#        promises a stored command, a body, a sha256 and a hash check the push
#        does not have, instead of saying which commit goes to which branch
#        and what the engine checks at push time; or an outbox item loses its
#        own notice
#   PH9  the release pushes to the job's branch without comparing it with
#        the pending intent's branch, the one the person was shown, so a
#        job.json edited after the confirm sends the commit to another branch
#   PH10 the branch, or the sha, the person was shown is anchored only in
#        job.json: the push_held line records no branch, or confirm and the
#        release compare job.json's fields only with each other, so editing
#        both .branch and .pending_intent.branch (or .pending_intent.sha)
#        after the confirm sends the commit where the person never saw; or a
#        push_held line with no branch (written before the line carried one)
#        is read as a match, not as changed
#
# Every expected value is written from the design-step or plan line named
# in each scenario; none comes from the engine's output.

# ph_confirm <intent id> [typed word] — the real confirm subcommand in a
# terminal with no claude ancestor (fe_person_terminal), the job key (or
# the word) typed at the prompt.
ph_confirm() {
  fe_person_terminal "${2:-issue-7-j1}" "$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh" confirm "$1"
}

# ph_confirms — the stored person_confirm files' intent ids, in name order.
ph_confirms() {
  local f out=""
  for f in "$PN_J"/pending/*-person_confirm.json; do
    [ -f "$f" ] || continue
    out="$out$(jq -r '"\(.args.intent) \(.channel)"' "$f");"
  done
  printf '%s' "$out"
}

# ph_unbranched — the push_held line as written before it carried the
# branch: every push_held line of the job's events file without its branch
# field, every other line as it is.
ph_unbranched() {
  jq -c 'if .type == "push_held" then del(.branch) else . end' "$PN_J/events.jsonl" > "$PN_J/events.jsonl.t" \
    && mv "$PN_J/events.jsonl.t" "$PN_J/events.jsonl" || _e2e_result fail "ph_unbranched: the events file rewritten"
  e2e_expect_equal 0 "$(jq -c 'select(.type == "push_held" and has("branch"))' "$PN_J/events.jsonl" | wc -l | tr -d ' ')" "ph_unbranched: push_held lines that still carry a branch"
}

if pu_run PU-H1; then
_flow_test_begin "factory confirm: the real confirm releases a held push, then the held PR create (PU-H1)"
PN_USER='.tiers.push = "confirm" | .tiers.prCreate = "confirm"'
pn_setup pu-h1-confirm open_pr
e2e_describe "design-step E-16 and plan 2.3 (confirm <id> in a terminal stores person_confirm {intent: id} on channel terminal; T:41): tiers.push and tiers.prCreate confirm; pass 1 parks the push (row 40); flow-factory.sh confirm <held id>, the job key typed -> exit 0, RAISED person_confirm job=issue-7-j1, the terminal shows the INTENT line with the sha and the commit and branch lines; pass 2 -> row 41 pushes H and the replay parks the PR create (rows 40 41 40); confirm <held id> again -> INTENT_NOT_PENDING naming the create's id; confirm <create id> -> RAISED; pass 3 -> row 41 creates the PR (rows 40 41 40 41 21, gate, one PR); confirm <held id> once more -> EVENT_REFUSED=person_confirm state=gate"
fe_world_knob head-branch-required true
pn_held_push
pn_py "j = job(); pi = j.get('pending_intent') or {}
print('parked', rows(), j['state'], pi.get('kind'), origin())"
e2e_expect_line "parked 40 waiting_operator push absent"
e2e_expect_equal "$PN_I $PN_H feature/issue-7-x-2" "$(jq -r 'select(.type == "push_held") | "\(.id) \(.sha) \(.branch)"' "$PN_J/events.jsonl")" "the push_held line's id, sha and branch (design-step E-16; finding r3-held-branch-both-edited)"
ph_confirm "$PN_I"
e2e_expect_equal 0 "$E2E_RC" "confirm <held id> exit status"
e2e_expect_line "RAISED person_confirm job=issue-7-j1"
e2e_expect_out "INTENT id=$PN_I job=issue-7-j1 kind=push_held sha=$PN_H"
e2e_expect_out "> commit $PN_H"
e2e_expect_out "> branch feature/issue-7-x-2"
e2e_expect_out "type the job key to confirm:"
e2e_expect_equal "$PN_I terminal;" "$(ph_confirms)" "the stored person_confirm (intent, channel)"
pn_next
e2e_expect_equal 0 "$E2E_RC" "pass 2 exit status ($E2E_ERR)"
PN_I2=$(jq -r '.pending_intent.id // empty' "$PN_J/job.json")
pn_py "j = job(); pi = j.get('pending_intent') or {}
print('second park', rows(), j['state'], pi.get('kind'), origin())"
e2e_expect_line "second park 40 41 40 waiting_operator pr_create <H>"
ph_confirm "$PN_I"
e2e_expect_equal 3 "$E2E_RC" "confirm <held id> after its push: exit status"
e2e_expect_line "INTENT_NOT_PENDING=$PN_I pending=$PN_I2"
e2e_expect_no_out "type the job key"
ph_confirm "$PN_I2"
e2e_expect_equal 0 "$E2E_RC" "confirm <create id> exit status"
e2e_expect_line "RAISED person_confirm job=issue-7-j1"
pn_next
e2e_expect_equal 0 "$E2E_RC" "pass 3 exit status ($E2E_ERR)"
pn_py "j = job()
print('result', rows(), j['state'], origin(), len(pulls()), j.get('pr'))"
e2e_expect_line "result 40 41 40 41 21 gate <H> 1 8"
ph_confirm "$PN_I"
e2e_expect_equal 3 "$E2E_RC" "confirm <held id> in gate: exit status"
e2e_expect_line "EVENT_REFUSED=person_confirm state=gate"
fe_art_state 7
fi

if pu_run PU-H2; then
_flow_test_begin "factory status --intent: a held push is shown, and the hook's confirm ask carries it (PU-H2)"
PN_USER='.tiers.push = "confirm"'
pn_setup pu-h2-status open_pr
e2e_describe "plan 2.3 (status --intent <id>: 0 with the INTENT line and the fenced lines, every shown line starting '> ') and references/three-tier-safety.md (the hook's confirm ask shows what status --intent prints, and needs its first line to be INTENT id=<id> ...): pass 1 parks the push of H; status --intent <held id> -> exit 0 and exactly the INTENT line naming kind push_held and sha H, then the fence with the commit, the branch and the refspec H:refs/heads/feature/issue-7-x-2; tier-gate on the Bash call flow-factory.sh confirm <held id> in default mode -> ask, its reason holding that output; status --intent of an id no push_held line names -> INTENT_UNKNOWN"
pn_held_push
e2e_run_bin bin/flow-factory.sh status --intent "$PN_I"
e2e_expect_equal 0 "$E2E_RC" "status --intent exit status ($E2E_ERR)"
PH_WANT="INTENT id=$PN_I job=issue-7-j1 kind=push_held sha=$PN_H
<<<UNTRUSTED_INTENT>>>
> commit $PN_H
> branch feature/issue-7-x-2
> refspec $PN_H:refs/heads/feature/issue-7-x-2
<<<END_UNTRUSTED_INTENT>>>"
e2e_expect_equal "$PH_WANT" "$E2E_OUT" "status --intent's lines for the held push"
e2e_run_hook hooks/scripts/tier-gate.sh "$(jq -cn --arg cwd "$E2E_REPO" --arg c "flow-factory.sh confirm $PN_I" \
  '{session_id: "s-1", cwd: $cwd, permission_mode: "default", hook_event_name: "PreToolUse", tool_name: "Bash", tool_input: {command: $c}}')"
e2e_expect_equal "0 ask" "$E2E_RC $(printf '%s' "$E2E_OUT" | jq -r '.hookSpecificOutput.permissionDecision // "unparsed"' 2>/dev/null)" "the hook's decision on confirm <held id>"
case "$(printf '%s' "$E2E_OUT" | jq -r '.hookSpecificOutput.permissionDecisionReason // empty' 2>/dev/null)" in
  *"$PH_WANT"*) _e2e_result pass "the ask's reason holds status --intent's lines" ;;
  *) _e2e_result fail "the ask's reason holds status --intent's lines" ;;
esac
e2e_run_bin bin/flow-factory.sh status --intent issue-7-j1-40-99
e2e_expect_equal 3 "$E2E_RC" "status --intent of an unknown id: exit status"
e2e_expect_line "INTENT_UNKNOWN=issue-7-j1-40-99"
fe_art_state 7
fi

if pu_run PU-H3; then
_flow_test_begin "factory confirm: a held push whose sha or id changed is refused before the prompt (PU-H3)"
# Source: plan 2.3 (confirm refuses INTENT_CHANGED before anything is shown
# or asked, and INTENT_NOT_PENDING=<id> pending=<id> when the job waits on
# another intent, R68; exit 3, nothing stored); design-step E-16 (the held
# push's sha is recorded in its push_held line); the review finding
# r3-held-branch-both-edited (the line records the branch too, and a line
# with no branch is changed, never a match).
PN_USER='.tiers.push = "confirm"'
pn_setup pu-h3-changed open_pr
e2e_describe "pass 1 parks the push of H; (a) job.json's pending_intent.sha edited to B -> confirm <held id>: exit 3, INTENT_CHANGED=<id> recorded=H current=B field=sha, no prompt, nothing stored; status --intent <held id> gives the same line with exit 3, so the hook denies the confirm (a confirm whose stored command cannot be read is denied); an interactive pass lists no confirm item for it; (b) the sha back, pending_intent.id edited to issue-7-j1-40-98 -> confirm <held id>: exit 3, INTENT_NOT_PENDING=<held id> pending=issue-7-j1-40-98; (c) confirm issue-7-j1-40-97, which no push_held line or outbox item names: exit 5, FACTORY_REFUSED=intent_unknown intent=issue-7-j1-40-97 (the refusal F1's finding names; a Refused exits 5, as in PS17c); (d) the id back, job.json's branch edited to feature/issue-7-other -> exit 3, INTENT_CHANGED=<id> recorded=feature/issue-7-x-2 current=feature/issue-7-other field=job_branch; (e) the branch back, pending_intent.branch edited to feature/issue-7-other -> the same with field=branch; (f) pending_intent.branch back, the branch deleted from the push_held line -> exit 3, INTENT_CHANGED=<id> recorded=none current=feature/issue-7-x-2 field=branch, and status --intent gives that line with exit 3; nothing stored in any case"
pn_held_push
pn_job ".pending_intent.sha = \"$PN_B\""
ph_confirm "$PN_I"
e2e_expect_equal 3 "$E2E_RC" "(a) exit status"
e2e_expect_line "INTENT_CHANGED=$PN_I recorded=$PN_H current=$PN_B field=sha"
e2e_expect_no_out "type the job key"
e2e_expect_equal "" "$(ph_confirms)" "(a) stored person_confirm files"
e2e_run_bin bin/flow-factory.sh status --intent "$PN_I"
e2e_expect_equal 3 "$E2E_RC" "(a) status --intent exit status"
e2e_expect_line "INTENT_CHANGED=$PN_I recorded=$PN_H current=$PN_B field=sha"
e2e_run_hook hooks/scripts/tier-gate.sh "$(jq -cn --arg cwd "$E2E_REPO" --arg c "flow-factory.sh confirm $PN_I" \
  '{session_id: "s-1", cwd: $cwd, permission_mode: "default", hook_event_name: "PreToolUse", tool_name: "Bash", tool_input: {command: $c}}')"
e2e_expect_equal "0 deny" "$E2E_RC $(printf '%s' "$E2E_OUT" | jq -r '.hookSpecificOutput.permissionDecision // "unparsed"' 2>/dev/null)" "(a) the hook denies a confirm whose held push cannot be shown"
fe_e "$PN_FIX" next --executor interactive
e2e_expect_equal 0 "$(printf '%s\n' "$E2E_OUT" | grep -cE "^(run in a terminal: flow-factory.sh )?confirm $PN_I\$")" "(a) the interactive pass lists no confirm item for the changed push (neither confirm <id> nor its run in a terminal line)"
pn_job ".pending_intent.sha = \"$PN_H\" | .pending_intent.id = \"issue-7-j1-40-98\""
ph_confirm "$PN_I"
e2e_expect_equal 3 "$E2E_RC" "(b) exit status"
e2e_expect_line "INTENT_NOT_PENDING=$PN_I pending=issue-7-j1-40-98"
e2e_expect_equal "" "$(ph_confirms)" "(b) stored person_confirm files"
ph_confirm issue-7-j1-40-97
e2e_expect_equal 5 "$E2E_RC" "(c) exit status"
e2e_expect_line "FACTORY_REFUSED=intent_unknown intent=issue-7-j1-40-97"
e2e_expect_equal "" "$(ph_confirms)" "(c) stored person_confirm files"
pn_job '.pending_intent.id = env.PN_I | .branch = "feature/issue-7-other"'
ph_confirm "$PN_I"
e2e_expect_equal 3 "$E2E_RC" "(d) exit status"
e2e_expect_line "INTENT_CHANGED=$PN_I recorded=feature/issue-7-x-2 current=feature/issue-7-other field=job_branch"
e2e_expect_no_out "type the job key"
e2e_expect_equal "" "$(ph_confirms)" "(d) stored person_confirm files"
pn_job '.branch = "feature/issue-7-x-2" | .pending_intent.branch = "feature/issue-7-other"'
ph_confirm "$PN_I"
e2e_expect_equal 3 "$E2E_RC" "(e) exit status"
e2e_expect_line "INTENT_CHANGED=$PN_I recorded=feature/issue-7-x-2 current=feature/issue-7-other field=branch"
e2e_expect_no_out "type the job key"
e2e_expect_equal "" "$(ph_confirms)" "(e) stored person_confirm files"
pn_job '.pending_intent.branch = "feature/issue-7-x-2"'
ph_unbranched
ph_confirm "$PN_I"
e2e_expect_equal 3 "$E2E_RC" "(f) exit status"
e2e_expect_line "INTENT_CHANGED=$PN_I recorded=none current=feature/issue-7-x-2 field=branch"
e2e_expect_no_out "type the job key"
e2e_expect_equal "" "$(ph_confirms)" "(f) stored person_confirm files"
e2e_run_bin bin/flow-factory.sh status --intent "$PN_I"
e2e_expect_equal 3 "$E2E_RC" "(f) status --intent exit status"
e2e_expect_line "INTENT_CHANGED=$PN_I recorded=none current=feature/issue-7-x-2 field=branch"
fe_art_state 7
fi

if pu_run PU-H4; then
_flow_test_begin "factory next: the interactive executor lists the held push's confirm (PU-H4)"
# Source: design interactive_executor (each waiting_operator job's pending
# intent is a person item; with no session that can confirm it is one
# `run in a terminal: flow-factory.sh confirm <id>` line).
PN_USER='.tiers.push = "confirm"'
pn_setup pu-h4-item open_pr
e2e_describe "pass 1 (headless) parks the push of H; a next pass with --executor interactive and no session heartbeat -> one line run in a terminal: flow-factory.sh confirm <held id>"
pn_held_push
fe_e "$PN_FIX" next --executor interactive
e2e_expect_line "run in a terminal: flow-factory.sh confirm $PN_I"
fe_art_state 7
fi

if pu_run PU-H5; then
_flow_test_begin "factory status --intent: a held PR edit after the push still resolves from J/outbox (PU-H5)"
# Source: design-step E-15 and E-16 (a held pr_edit is an outbox item, plan
# 2.3 status --intent prints its INTENT line).
PN_USER='.tiers.push = "journal" | .tiers.issueUpdate = "confirm"'
pn_setup pu-h5-edit open_pr
e2e_describe "job 7 with PR 12; tiers.push journal, tiers.issueUpdate confirm: pass 1 holds the push, pass 2 releases it by row 41k and parks the PR edit (pending_intent kind pr_edit); status --intent <edit id> -> exit 0, first line INTENT id=<edit id> job=issue-7-j1 "
pn_pull
pn_held_push
pn_next
PN_I2=$(jq -r '.pending_intent.id // empty' "$PN_J/job.json")
pn_py "j = job(); pi = j.get('pending_intent') or {}
print('second park', rows(), j['state'], pi.get('kind'))"
e2e_expect_line "second park 40 41k 40 waiting_operator pr_edit"
e2e_run_bin bin/flow-factory.sh status --intent "$PN_I2"
e2e_expect_equal 0 "$E2E_RC" "status --intent <edit id> exit status ($E2E_ERR)"
e2e_expect_equal "INTENT id=$PN_I2 job=issue-7-j1 " "$(printf '%s\n' "$E2E_OUT" | head -n 1 | cut -c1-$((${#PN_I2} + 26)))" "the first line's start"
fe_art_state 7
fi

# ph_while_prompt <jq expression> — confirm <held id> in a terminal in the
# background; once its prompt shows, apply the expression to job.json, then
# type the job key (fe_person_terminal --delay 4). E2E_OUT and E2E_RC hold
# its output and exit status; PH_EARLY is yes when confirm had ended before
# the edit.
ph_while_prompt() {
  local bg
  ( fe_person_terminal --delay 4 issue-7-j1 "$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh" confirm "$PN_I" >/dev/null 2>&1 ) &
  bg=$!
  fe_wait_for 10 "grep -q 'type the job key' '$E2E_DIR/terminal-1.out' 2>/dev/null"
  pn_job "$1"
  PH_EARLY=$([ -f "$E2E_DIR/terminal-1.rc" ] && echo yes || echo no)
  wait "$bg"
  E2E_RC=$(cat "$E2E_DIR/terminal-1.rc" 2>/dev/null || printf none)
  E2E_OUT=$(tr -d '\r' < "$E2E_DIR/terminal-1.out")
}

if pu_run PU-H6; then
_flow_test_begin "factory confirm: a held push changed while the prompt waits is refused under the job lock (PU-H6)"
# Source: plan 2.3 (every check runs again under the job lock before
# anything is written; R68) and design-step E-16 (the push_held line
# records the sha and the branch; row 41 refuses push_branch_moved when the
# job's branch or pending_intent's is not the line's, PU-H8, so what was
# shown must still be what is pending; finding r3-held-branch-both-edited).
for PH_CASE in sha id branch job_branch; do
  PN_USER='.tiers.push = "confirm"'
  pn_setup "pu-h6-$PH_CASE" open_pr
  pn_held_push
  case "$PH_CASE" in
    sha)
      e2e_describe "pass 1 parks the push of H; confirm <held id> in a terminal; while the prompt waits pending_intent.sha becomes B; the key typed -> exit 3, INTENT_CHANGED=<id> recorded=H current=B field=sha, nothing stored"
      ph_while_prompt ".pending_intent.sha = \"$PN_B\""
      PH_WANT="INTENT_CHANGED=$PN_I recorded=$PN_H current=$PN_B field=sha" ;;
    id)
      e2e_describe "as case sha, but pending_intent.id becomes issue-7-j1-40-98 -> exit 3, INTENT_NOT_PENDING=<held id> pending=issue-7-j1-40-98, nothing stored"
      ph_while_prompt '.pending_intent.id = "issue-7-j1-40-98"'
      PH_WANT="INTENT_NOT_PENDING=$PN_I pending=issue-7-j1-40-98" ;;
    branch)
      e2e_describe "as case sha, but pending_intent.branch becomes feature/issue-7-other, a branch other than the one shown and the push_held line's -> exit 3, INTENT_CHANGED=<id> recorded=feature/issue-7-x-2 current=feature/issue-7-other field=branch, nothing stored"
      ph_while_prompt '.pending_intent.branch = "feature/issue-7-other"'
      PH_WANT="INTENT_CHANGED=$PN_I recorded=feature/issue-7-x-2 current=feature/issue-7-other field=branch" ;;
    job_branch)
      e2e_describe "as case sha, but job.json's branch becomes feature/issue-7-other while pending_intent.branch stays the one shown -> exit 3, INTENT_CHANGED=<id> recorded=feature/issue-7-x-2 current=feature/issue-7-other field=job_branch, nothing stored"
      ph_while_prompt '.branch = "feature/issue-7-other"'
      PH_WANT="INTENT_CHANGED=$PN_I recorded=feature/issue-7-x-2 current=feature/issue-7-other field=job_branch" ;;
  esac
  e2e_expect_equal no "$PH_EARLY" "$PH_CASE: confirm had ended before the edit"
  e2e_expect_equal 3 "$E2E_RC" "$PH_CASE: confirm exit status"
  e2e_expect_line "$PH_WANT"
  e2e_expect_no_out "RAISED person_confirm"
  e2e_expect_equal "" "$(ph_confirms)" "$PH_CASE: stored person_confirm files"
  fe_art_state 7
done
fi

# ph_items — the person item lines of the last next (plan 1c B15): its stdout
# without the {"status": ...} lines and without the final word.
ph_items() { printf '%s\n' "$E2E_OUT" | grep -v '^{"status":' | sed '$d'; }

if pu_run PU-H7; then
_flow_test_begin "factory next: a session that can confirm gets the held push's own notice, an outbox item keeps its own (PU-H7)"
# Source: design interactive_executor (an executor that can confirm lists
# `confirm <id>` and the notice); the review finding held-push-notice-text
# (a held push has no stored command, body or sha256: the engine pushes
# commit <sha> to refs/heads/<branch> on origin, never forced, only while the
# clone's HEAD is that commit and the protected check passes at push time;
# design-step E-12 steps 1 and 4, E-16); PU-H8 (the branch compare at the
# release); templates/factory/confirm-notice.comment.md for the outbox case.
for PH_CASE in push outbox; do
  case "$PH_CASE" in
    push)
      PN_USER='.tiers.push = "confirm"'
      pn_setup pu-h7-push-notice open_pr
      e2e_describe "pass 1 (headless) parks the push of H; a next pass with --executor interactive below session s1 in default mode -> the item lines are confirm <held id>, then the held push's notice: what will be pushed where, the INTENT block status --intent prints, and the confirm call with the checks the engine makes at push time; no sha256, no stored command, no body"
      pn_held_push
      PH_ID="$PN_I" ;;
    outbox)
      PN_USER='.tiers.prCreate = "confirm"'
      pn_setup pu-h7-outbox-notice open_pr
      e2e_describe "tiers.prCreate confirm: pass 1 holds the push, pass 2 releases it by row 41k and parks the PR create; a next pass with --executor interactive below session s1 in default mode -> the item lines are confirm <create id>, then the outbox notice's first sentence, and nothing of the push notice"
      pn_held_push
      pn_next
      PH_ID=$(jq -r '.pending_intent.id // empty' "$PN_J/job.json")
      e2e_expect_equal pr_create "$(jq -r '.pending_intent.kind // empty' "$PN_J/job.json")" "outbox: the pending intent's kind" ;;
  esac
  _fe_py_cmd fe_e "$PN_FIX" next --executor interactive || _e2e_result fail "$PH_CASE: the interactive next command"
  fe_session_stub s1 default "${FE_CMD[@]}"
  e2e_expect_equal 0 "$E2E_RC" "$PH_CASE: interactive pass exit status ($E2E_ERR)"
  PH_ITEMS=$(ph_items)
  # A session that cannot confirm gets the run in a terminal line instead,
  # and the notice checks below would prove nothing.
  e2e_expect_equal "confirm $PH_ID" "$(printf '%s\n' "$PH_ITEMS" | head -n 1)" "$PH_CASE: the first item line"
  case "$PH_CASE" in
    push)
      PH_WANT="confirm $PN_I
The factory waits for a confirmation before it pushes for issue-7-j1. The commit and the branch are shown between the fence lines as the engine recorded them.

INTENT id=$PN_I job=issue-7-j1 kind=push_held sha=$PN_H
<<<UNTRUSTED_INTENT>>>
> commit $PN_H
> branch feature/issue-7-x-2
> refspec $PN_H:refs/heads/feature/issue-7-x-2
<<<END_UNTRUSTED_INTENT>>>

To confirm it, run \`flow-factory.sh confirm $PN_I\` with the id only. In default permission mode tier-gate asks before that call and shows the same commit and branch; that ask is the confirmation. The engine then pushes commit $PN_H to refs/heads/feature/issue-7-x-2 on origin, never forced. It pushes only if, at push time, the job clone's HEAD is still that commit, the job's branch is still that branch, and the protected check passes."
      e2e_expect_equal "$PH_WANT" "$PH_ITEMS" "push: the item lines"
      for PH_NOT in sha256 'stored command' 'its body' 'GitHub write'; do
        case "$PH_ITEMS" in
          *"$PH_NOT"*) _e2e_result fail "push: the notice names '$PH_NOT', which a held push does not have" ;;
          *) _e2e_result pass "push: the notice does not name '$PH_NOT'" ;;
        esac
      done ;;
    outbox)
      e2e_expect_equal "The factory waits for a confirmation before it runs this GitHub write for issue-7-j1. The command and its body are shown between the fence lines exactly as the engine stored them, with the sha256 it recorded for them." \
        "$(printf '%s\n' "$PH_ITEMS" | sed -n 2p)" "outbox: the notice's first line"
      case "$PH_ITEMS" in
        *"never forced"*) _e2e_result fail "outbox: the notice carries the push notice's text" ;;
        *) _e2e_result pass "outbox: the notice carries none of the push notice's text" ;;
      esac ;;
  esac
  fe_session_stub_end s1
  fe_art_state 7
done
fi

if pu_run PU-H8; then
_flow_test_begin "factory next: a confirmed held push whose branch or sha was edited, or whose push_held line has no branch, is refused and stays held (PU-H8)"
# Source: the review findings held-branch-shown-not-pushed (the person is
# shown, and confirm compares, pending_intent.branch; the release must push
# to that branch and refuse when job.json's branch is another) and
# r3-held-branch-both-edited (the branch is anchored to the push_held line,
# as the sha is: the release refuses push_branch_moved when job.json's
# branch or pending_intent's is not the line's, and a line with no branch is
# refused, never a pass); design-step E-16 (a release that is refused keeps
# the push held, as push_head_moved does in PU-N13; the push_held line
# records the sha, so a pending sha that is not the line's is refused,
# push_sha_moved); PU-N10 for the control (rows 40 41 21, the job in gate,
# the branch H). Every refused line is written out whole below, its fields
# in the order branch (pending_intent's), job_branch (job.json's),
# held_branch (the push_held line's, none when it has none).
for PH_CASE in moved pending both unbranched sha same; do
  PN_USER='.tiers.push = "confirm" | .tiers.prCreate = "autonomous"'
  pn_setup "pu-h8-$PH_CASE" open_pr
  pn_held_push
  pn_confirm "$PN_I"
  PH_LINE="EFFECT_FAILED job=issue-7-j1 row=41 push_branch_moved intent=$PN_I"
  PH_PI_BRANCH=feature/issue-7-x-2
  PH_PI_SHA="<H>"
  case "$PH_CASE" in
    moved)
      e2e_describe "pass 1 parks the push of H to feature/issue-7-x-2; a stored confirm of it; job.json's branch then edited to feature/issue-7-other; pass 2 -> EFFECT_FAILED ... row=41 push_branch_moved intent=<held id> branch=feature/issue-7-x-2 job_branch=feature/issue-7-other held_branch=feature/issue-7-x-2, the job still waiting_operator holding the push of H to feature/issue-7-x-2, nothing on either branch of the bare origin"
      pn_job '.branch = "feature/issue-7-other"'
      PH_LINE="$PH_LINE branch=feature/issue-7-x-2 job_branch=feature/issue-7-other held_branch=feature/issue-7-x-2" ;;
    pending)
      e2e_describe "as case moved, but only pending_intent.branch edited to feature/issue-7-other -> push_branch_moved ... branch=feature/issue-7-other job_branch=feature/issue-7-x-2 held_branch=feature/issue-7-x-2, still held, nothing on either branch"
      pn_job '.pending_intent.branch = "feature/issue-7-other"'
      PH_PI_BRANCH=feature/issue-7-other
      PH_LINE="$PH_LINE branch=feature/issue-7-other job_branch=feature/issue-7-x-2 held_branch=feature/issue-7-x-2" ;;
    both)
      e2e_describe "the finding's input: as case moved, but job.json's branch and pending_intent.branch both edited to feature/issue-7-other, so they agree with each other and not with the push_held line -> push_branch_moved ... branch=feature/issue-7-other job_branch=feature/issue-7-other held_branch=feature/issue-7-x-2, still held, nothing on either branch"
      pn_job '.branch = "feature/issue-7-other" | .pending_intent.branch = "feature/issue-7-other"'
      PH_PI_BRANCH=feature/issue-7-other
      PH_LINE="$PH_LINE branch=feature/issue-7-other job_branch=feature/issue-7-other held_branch=feature/issue-7-x-2" ;;
    unbranched)
      e2e_describe "job.json left as it is, the branch deleted from the push_held line (a line written before it carried one) -> push_branch_moved ... branch=feature/issue-7-x-2 job_branch=feature/issue-7-x-2 held_branch=none, still held (the person holds it again), nothing on either branch"
      ph_unbranched
      PH_LINE="$PH_LINE branch=feature/issue-7-x-2 job_branch=feature/issue-7-x-2 held_branch=none" ;;
    sha)
      e2e_describe "job.json's branches left as they are, pending_intent.sha edited to B -> EFFECT_FAILED ... row=41 push_sha_moved intent=<held id> sha=B held_sha=H (checked before the clone HEAD), still held, nothing on either branch"
      pn_job ".pending_intent.sha = \"$PN_B\""
      PH_PI_SHA="<B>"
      PH_LINE="EFFECT_FAILED job=issue-7-j1 row=41 push_sha_moved intent=$PN_I sha=$PN_B held_sha=$PN_H" ;;
    same)
      e2e_describe "control: as case moved with job.json and the push_held line left as they are; pass 2 -> no push_branch_moved or push_sha_moved line, rows 40 41 21, gate, H on feature/issue-7-x-2, nothing on feature/issue-7-other" ;;
  esac
  pn_next
  e2e_expect_equal 0 "$E2E_RC" "$PH_CASE: pass 2 exit status ($E2E_ERR)"
  case "$PH_CASE" in
    same) e2e_expect_equal 0 "$(printf '%s\n' "$E2E_OUT" | grep -cE "push_(branch|sha)_moved")" "same: push_branch_moved and push_sha_moved lines" ;;
    *) e2e_expect_equal "$PH_LINE" "$(printf '%s\n' "$E2E_OUT" | grep -E "push_(branch|sha)_moved" | jq -r '.status // empty' 2>/dev/null)" "$PH_CASE: the refused status line, whole" ;;
  esac
  pn_py "def at(b):
    r = subprocess.run(['/usr/bin/env', 'git', '--git-dir', ORIGIN, 'rev-parse', '-q', '--verify', 'refs/heads/' + b],
                       capture_output=True, text=True)
    return shown(r.stdout.strip()) if r.returncode == 0 else 'absent'
j = job(); pi = j.get('pending_intent') or {}
print('result', rows(), j['state'], pi.get('kind'), shown(pi.get('sha')), pi.get('branch'), at('feature/issue-7-x-2'), at('feature/issue-7-other'))"
  case "$PH_CASE" in
    same) e2e_expect_line "result 40 41 21 gate None None None <H> absent" ;;
    *) e2e_expect_line "result 40 waiting_operator push $PH_PI_SHA $PH_PI_BRANCH absent absent" ;;
  esac
  fe_art_state 7
done
fi

if pu_run PU-T2; then
_flow_test_begin "factory next: a push call with no answer at its own limit keeps the result, push_pending and the lease, and lands once git answers (PU-T2)"
# Source: design-step E-12 (no answer is an ordinary effect failure: the
# result kept, push_started written before git so push_pending stays) and
# the push call's own limit (references/flow-factory.md "The pull
# request"). The plugin copy shortens PUSH_TIMEOUT to 5 s so the scenario
# does not wait 1800 s; nothing else in it changes.
pn_setup pu-t2-push-no-answer open_pr
e2e_describe "a plugin copy whose _flow_factory_git.py has PUSH_TIMEOUT = 5; the git stand-in's git-no-answer lists push; pass 1 -> EFFECT_FAILED ... push_failed no_answer, the stored stage_succeeded kept, no stage_result_replaced line, push_pending H on job.json, the lease's revoked_holding_result open_pr; the knob removed, pass 2 -> row 21, the branch H, push_pending null"
e2e_plugin_copy bin/_flow_factory_git.py "$(sed 's/^PUSH_TIMEOUT = 1800$/PUSH_TIMEOUT = 5/' "$E2E_PLUGIN_DIR/bin/_flow_factory_git.py")"
e2e_expect_equal 1 "$(grep -c '^PUSH_TIMEOUT = 5$' "$E2E_ACTIVE_PLUGIN/bin/_flow_factory_git.py")" "the copy's PUSH_TIMEOUT line"
fe_world_knob head-branch-required true
cp "$FE_FIXTURES/bin/git" "$E2E_BIN/git"
printf 'push\n' > "$E2E_BIN/git-no-answer"
pn_stored issue-7-j1-open_pr-1
pn_next
e2e_expect_equal 1 "$(printf '%s\n' "$E2E_OUT" | grep -c 'EFFECT_FAILED job=issue-7-j1 row=21 push_failed no_answer')" "pass 1: the EFFECT_FAILED line"
pn_py "j = job()
print('after 1', repr(rows()), pending(), count('stage_result_replaced'), shown(j.get('push_pending')), lease('issue-7-j1-open_pr-1').get('revoked_holding_result'))"
e2e_expect_line "after 1 '' ['00000000000000000001-stage_succeeded.json'] 0 <H> open_pr"
rm -f "$E2E_BIN/git-no-answer"
pn_next
e2e_expect_equal 0 "$E2E_RC" "pass 2 exit status ($E2E_ERR)"
pn_py "j = job()
print('after 2', rows(), j['state'], origin(), j.get('push_pending'))"
e2e_expect_line "after 2 21 gate <H> None"
fe_art_state 7
fi

if pu_run PU-T1; then
_flow_test_begin "factory push: the push call gets 1800 s, ls-remote keeps 60 s (PU-T1)"
pup_setup pu-t1-limit
e2e_describe "references/flow-factory.md 'The pull request' (the push call's time limit is 1800 seconds; metadata calls such as ls-remote keep git()'s 60 s): every git call push_job_branch makes is recorded with the time limit it is given; a clean push of H -> ls-remote with 60 and push with 1800, and H lands"
pup_py "CALLS = []
real = g._run
def recorder(argv, cwd, env, timeout, bounded=False):
    CALLS.append((sub(argv[1:]), timeout))
    return real(argv, cwd, env, timeout, bounded)
g._run = recorder
H = commit([('file', 'b.txt', 'two\n')]); name(H, 'H')
push('t1', H)
print('limits', [c for c in CALLS if c[0] in ('ls-remote', 'push')])
print('origin', origin_head())"
e2e_expect_line "t1 returned"
e2e_expect_line "limits [('ls-remote', 60), ('push', 1800)]"
e2e_expect_line "origin H"
fi

# The pin that no other engine push or branch write exists (design-step
# E-14; spec.md risk-map row "the no-other-push pin"; plan W6-2). A scan, run
# with the recorded interpreter over a plugin's bin/, parses with ast the
# import closure of every bin/_flow_factory*.py module (the four entry
# modules among them, and _flow_factory_run.py, which the dispatch table
# loads by a name held as a string) and flags every push or branch-write
# text; each finding must sit in a named allowed place. It also scans the
# scripts the engine runs as subprocesses. Every copy below is a permanent
# scenario, not a mutant. Ways the pin can be wrong, written down before
# the scan:
#   PP1 a finding outside the allowed list passes
#   PP2 an allowed name that holds no finding passes, so the list goes stale
#   PP3 the closure misses a module imported inside a function, or one the
#       dispatch table loads by name only (_flow_factory_run.py)
#   PP4 a gh API path, a gh option or a GraphQL mutation that writes a
#       branch passes
#   PP5 a git argv inside an allowed function passes: a function name
#       allows any finding instead of its stated use
#   PP6 a push added to a script the engine runs as a subprocess passes
#   PP7 a script named only through git.py's BIN is not scanned
#   PP8 a push carried through a variable (sub = "push", or an argv list
#       built in one statement and run in a later one) passes
#   PP9 a script line passes when git's global options stand between git
#       and push (git -C <dir> push, git -c <k=v> push, git --git-dir <x>
#       push), when gh's -R <repo> stands before pr merge, when the words
#       are apart by more than one space, when the push sits inside $(...),
#       or when it is split over a backslash-continued line
#   PP10 a script line fails on a near miss whose subcommand is not a push
#       (git stash push, git commit -m push), so the scan cannot be kept
#   PP11 a push argv held in one Python string ("push origin HEAD".split(),
#       "-c x=y push origin HEAD".split(), "git -C d push" run by a shell)
#       passes in any function
#   PP12 inside a per-use function, a "push" constant carried by a call
#       other than the stated forms (str("push")), by a dict value under a
#       key other than kind or key, or by an attribute passes
#   PP13 a git or gh subcommand read from a value instead of written as a
#       constant passes in a program call: a push table (CALLER_1E_PUSH[0],
#       sorted(ff.GIT_PUSHES)[1]), an intent's kind field
#       (job["pending_intent"]["kind"]), a parameter or a list built
#       elsewhere
#   PP14 a push subcommand built at run time ("pu" + "sh", f"pu{'sh'}",
#       "PUSH".lower(), "hsup"[::-1], "".join(...), b"push".decode()) or
#       written as bytes (subprocess.run([b"git", b"push", url])) passes
#   PP15 a call through a wrapper the program rule does not name
#       (fgit.git_bytes, self.gh, a nested helper) is not checked where it
#       is made; or a function that passes a parameter on to a program, not
#       named as a wrapper, passes, so a new wrapper hides its callers'
#       pushes; or a named wrapper lets through a value that is not its own
#       argv parameter
#   PP16 a name read as a constant or a list is changed elsewhere in its
#       function (bound again, +=, append, insert, pop or another method, a
#       loop, a nested function's nonlocal), or a wrapper binds its own argv
#       parameter again, so the scan reads a value it may not hold
#   PP17 a program runner held in a value (g = fgit.git, a wrapper handed to
#       another function) runs calls the scan never reads
#   PP18 an argv with more readings than the scan keeps is cut short, so a
#       reading past the cut is never checked
#   PP19 a runner stored as self.<attr>, or handed to a function of another
#       module (fissue.Permissions(self.gh, ...), fissue.read_issue(self.gh,
#       ...)), runs calls the scan never reads
#   PP20 a push defined as a git alias in the argv (-c alias.p=push p)
#       passes, as a constant or as a value the scan cannot read
#   PP21 a runner reached another way passes: an import alias (import
#       subprocess as sp), os.posix_spawn, from os import execvp, getattr on
#       subprocess or os, __import__, importlib.import_module, or asyncio's
#       create_subprocess_*
#   PP22 git run through a carrier program (env, timeout, nice, nohup,
#       xargs, stdbuf, sudo, tools["timeout"]) or through sh -c passes, its
#       argv never read
#   PP23 a program call inside a lambda stops the scan with an error
#       instead of failing it at the call's line
#
# The allowed list is design-step E-14's, reconciled with the "push"
# constant reports of W2-1, W3-1, W3-2, W4-2, W5-1 and W6-1 (plan section
# 4). Each entry is keyed by its file and qualified name. "any" keeps every
# position; "use" holds the per-use rule of E-14: there a "push" constant
# passes only in a stated use: a comparison operand (or an element of a
# tuple that is one), the value under a dict key "kind", the one element of
# a list under a dict key "key", the tier lookup tiers()("push"), the
# protected check's moment (the last argument of protected_violations) and
# a covered-set add (x.add("push")). Every other place fails, and any other
# flagged text fails unless it is the function's own docstring.
#
# A text is flagged in Python as in the scripts: a push or receive-pack
# word first; a git word followed, after git's global options, by push,
# send-pack or http-push; a gh word followed, after -R/--repo, by pr merge
# or repo sync; pr then merge or repo then sync side by side; send-pack or
# http-push anywhere. A Python string is read as though git and gh came
# before its first word, since a caller may hand it to either. Words come
# from shlex, or a whitespace split when a line does not parse, split again
# at the shell's separators. A bytes constant is decoded and read as text.
#
# The argv rule (PP13 to PP16). Text alone misses a push whose subcommand is
# a value, so every program call is read as an argv too: the calls
# runs_program names, git_argv, and every call to a wrapper named in
# WRAPPERS (each with its argv parameter and the reason it passes it on).
# The scan reads list and tuple literals, + joins, list() and tuple(),
# git_argv(fdir, args), a module-level value of a scanned module, and a
# name through the plain assignments, and the for loops over literal lists
# or tuples, of the nearest function that binds it; an argv name that +=,
# append or extend adds to ends in a part it cannot read, and a name bound
# or changed in any other way (another method call on it, an item store, a
# nonlocal or global of it in a function inside) cannot be read, nor can an
# argv with more than MAX_ALTS readings. A wrapper's argv parameter that
# the wrapper binds or changes again is no longer its argv parameter. A
# program runner named without being called (g = fgit.git, os.execv held in
# a value) fails outside an "any" place, unless it is handed to a parameter
# named in RUNNER_PARAMS, whose calls are then read as program calls. The
# program comes first, except in a
# wrapper whose argv starts at git's or gh's options: it is git or gh when
# its constant, the variable or attribute holding it, the call that gives
# it (real_git(), which_real("gh")) or a tool table's constant key says so;
# another program when a constant, a call or sys.executable names one; and
# git when nothing names it. After the program's global options the
# subcommand (and gh's second word after pr or repo) must be a str or bytes
# constant, or a name bound once to one. Anything else fails unless the call
# sits in an "any" place of ALLOWED (or in a function inside one), the part
# the scan cannot read is the argv parameter of the named wrapper the call
# sits in, or the call sits in a place named in ARGV_PLACES (an argv read
# from a checked record, or a program other than git or gh). A read of a
# push table (a module-level name of ALLOWED) or of a kind field anywhere in
# a program argv fails in every place. A named wrapper or argv place that
# allows nothing is stale, and so is a runner parameter no call hands a
# wrapper.
#
# Runners reached in other ways (PP19 to PP23). subprocess and os are read
# through every name the module imports them as, and through from os
# import; os.posix_spawn and posix_spawnp take their argv as the second
# argument. A runner parameter may be a class's __init__ (a runner handed
# to the class), reached by keyword, through a module alias or from another
# module; an __init__ that stores a runner parameter as self.<attr> makes
# every <object>.<attr>(...) call (self.gh, perms.gh, self.perms.gh) a
# program call of that form, and a method named in WRAPPERS (Pass.gh) is
# read the same way through any object. An
# attribute named for a named wrapper's last name, git or gh (self.gh), and
# a runner parameter, read without being called, handed to a runner
# parameter or stored that way, are runners held in a value; an attribute of
# a name bound only to <parser>.parse_args(...) holds a command line's word,
# not a runner. A lambda whose body runs a program holds a runner in a
# value, and its parameter is a part the scan cannot read. getattr on
# subprocess or os with a name that is not a constant or that names a
# runner, __import__ and importlib.import_module of a module the scan does
# not hold, and asyncio's create_subprocess_* are runners the scan cannot
# read: each fails outside an "any" place, and an import also passes in a
# place named in DYNAMIC_IMPORTS. A carrier program (CARRIERS: env, timeout,
# nice, nohup, stdbuf, sudo and xargs, by name or by a tool table's key) is
# skipped with its options and operands, and the argv is read from the
# program it runs, which a constant, a call or a name must then name; git or
# gh after xargs with no subcommand in the argv takes it from its input and
# fails. sh, bash and the like with -c (alone or in a cluster such as -lc)
# need a constant script, which the text rule reads. A -c or --config-env
# value needs a constant key, an alias.<name> -c value must be a constant,
# and no alias may come through --config-env, whose value names an
# environment variable (git(1)); the text rule reads the text after
# alias.<name>= (in Python and in the scripts) as a command line that git
# and gh may stand before. A named
# dynamic import that allows nothing is stale. PU-PIN1, the shipped tree, is
# the must-pass control for every allowed push site, wrapper, argv place,
# runner parameter and dynamic import.
IFS= read -r -d '' PU_PIN_PY <<'PY' || true
import ast, os, re, shlex, sys

BIN = sys.argv[1]

ALLOWED = [
    # file, qualified name, kind, reason
    ("_flow_factory.py", "<module docstring>", "any", "the module docstring names pushes in text (E-14)"),
    ("_flow_factory.py", "GH_REPO_WRITES", "any", "guard table: names gh writes to refuse them (E-14)"),
    ("_flow_factory.py", "GIT_PUSH_OPTIONS", "any", "guard table: push options, to refuse pushes (E-14)"),
    ("_flow_factory.py", "GIT_PUSH_PROGRAM_OPTS", "any", "guard table (E-14)"),
    ("_flow_factory.py", "GIT_PUSHES", "any", "guard table (E-14)"),
    ("_flow_factory.py", "GIT_SUB_PUSHES", "any", "guard table (E-14)"),
    ("_flow_factory.py", "GIT_STASH_SUBCOMMANDS", "any", "guard table: stash push is a local write (E-14)"),
    ("_flow_factory.py", "git_push_destination", "any", "guard: reads a push's destination to refuse it (E-14)"),
    ("_flow_factory.py", "token_write_checks", "any", "probe: tests a token's write access (E-14)"),
    ("_flow_factory.py", "signing_in", "any", "probe: message text (E-14)"),
    ("_flow_factory.py", "origin_parts", "any", "probe: dry-run push to origin (E-14)"),
    ("_flow_factory.py", "probe_p3", "any", "probe: push to a local bare remote (E-14)"),
    ("_flow_factory.py", "is_sandbox_write", "any", "probe: classifies a sandbox write (E-14)"),
    ("_flow_factory.py", "context_scratch_factory", "any", "probe: push to a scratch bare origin (E-14)"),
    ("_flow_factory.py", "scratch_worktree", "any", "probe: push to a scratch bare origin (E-14)"),
    ("_flow_factory.py", "p1_setup_repo", "any", "probe: push to the approved sandbox (E-14)"),
    ("_flow_factory.py", "p1_delete_branch", "any", "P1 engine step's leased branch delete (E-21 (6), W6-1)"),
    ("_flow_factory.py", "sandbox_pull_request", "any", "probe: push to the approved sandbox (E-14)"),
    ("_flow_factory_gate.py", "protected_violations", "use", "the protected check's moment when (E-06, W2-1)"),
    ("_flow_factory_git.py", "<module docstring>", "any", "the module docstring names the push in text (E-14)"),
    ("_flow_factory_git.py", "push_job_branch", "any", "the engine's one push, and its check's moment (E-12, W3-2)"),
    ("_flow_factory_github.py", "TIER_KEYS", "any", "tier names: push is a write kind (E-14)"),
    ("_flow_factory_launch.py", "DISALLOWED_BASH", "any", "guard table: names pushes to refuse them (E-14)"),
    ("_flow_factory_next.py", "CALLER_1E_PUSH", "any", "handler group names: push is a handler name (W5-1)"),
    ("_flow_factory_next.py", "JobPass.confirm_writes", "use", "write kind and tier key (W5-1)"),
    ("_flow_factory_next.py", "JobPass.built_1b.intent_effect_observed", "use", "intent kind (W5-1)"),
    ("_flow_factory_next.py", "JobPass.prepush_failed", "use", "the protected check's moment when (W4-2)"),
    ("_flow_factory_next.py", "JobPass.effect_hold", "use", "effect handler name and covered write kind (E-16, W5-1)"),
    ("_flow_factory_next.py", "JobPass.hold_push", "use", "intent kind, intent key and tier key (E-16, W5-1)"),
    ("_flow_factory_next.py", "JobPass.effect_write", "use", "intent kind (E-16, W5-1)"),
    ("_flow_factory_next.py", "JobPass.push_effects", "use", "the push effect handler: handler name (E-16, W5-1)"),
    ("_flow_factory_next.py", "JobPass.stage_writes", "use", "write kind and handler name: the stage's writes (#359 F-12, W5-1)"),
    ("_flow_factory_table.py", "HEAD_BOUND_KINDS", "any", "table names: push is a write kind (E-14)"),
    ("_flow_factory_table.py", "CALLER_HANDLERS", "any", "handler names: push is a handler name (E-14, W5-1)"),
    ("_flow_factory_table.py", "_EFFECT_GROUPS", "any", "table names (E-14)"),
    ("_flow_factory_table.py", "TIER_KEYS", "any", "tier names (E-14)"),
    ("_flow_factory_tiers.py", "_FROM_PREPARE", "any", "write kinds (E-14)"),
    ("_flow_factory_tiers.py", "_FROM_OPEN_PR", "any", "write kinds (E-14)"),
    ("_flow_factory_tiers.py", "_FROM_REVIEW", "any", "write kinds (E-14)"),
    ("_flow_factory_tiers.py", "WRITE_KINDS", "any", "write kinds and tier keys (E-14)"),
    ("_flow_factory_tiers.py", "_covered", "use", "covered write kind (E-16, W5-1)"),
]
KIND = {(f, n): k for f, n, k, _ in ALLOWED}

EXACT = {"push", "send-pack", "http-push", "receive-pack"}
CONTAINS = ("git push", "send-pack", "http-push")
GH_WRITE = re.compile(r"git/refs|/merges\b|/merge\b|merge-upstream|update-branch|/contents/|--delete-branch|/rename\b")
GRAPHQL = re.compile(r"\b(updateRef|updateRefs|createRef|deleteRef|mergePullRequest|updatePullRequestBranch"
                     r"|createCommitOnBranch|mergeBranch|enablePullRequestAutoMerge)\b")
SCRIPT_TEXT = ("git push", "send-pack", "http-push", "pr merge", "repo sync")
PAIRS = (("pr", "merge"), ("repo", "sync"))
PROGRAM_ATTRS = {"git", "_must", "git_argv", "run_cmd", "_run"}
PROGRAM_NAMES = PROGRAM_ATTRS | {"run", "call", "Popen", "check_call", "check_output"}
GIT_SUBS = {"push", "send-pack", "http-push"}
# git's global options that take the next word as their value (git(1)); any
# other word starting with "-" before the subcommand is an option alone.
GIT_OPTION_ARG = {"-C", "-c", "--git-dir", "--work-tree", "--namespace", "--super-prefix", "--config-env",
                  "--attr-source", "--list-cmds"}
GH_OPTION_ARG = {"-R", "--repo"}
SHELL_BREAK = re.compile(r"[\s;&|()`{}<>]+")


def words(text):
    """The words of a command line: shlex's, or a whitespace split when the
    line does not parse, each split again at whitespace and at the shell's
    separators, so a quoted command, $(...), `...` and ${...} give up the
    words inside them."""
    try:
        raw = shlex.split(text)
    except ValueError:
        raw = text.split()
    out = []
    for w in raw:
        for piece in SHELL_BREAK.split(w):
            piece = piece.strip("$\"'")
            if piece:
                out.append(piece)
    return out


def program(word, name):
    """True when <word> names the program <name>: the name, a path ending
    in /<name>, or a variable named for it, such as GIT or GIT_BIN."""
    base = word.rsplit("/", 1)[-1].lower()
    return base == name or base.startswith(name + "_") or base.endswith("_" + name)


def skip_options(ws, i, takes):
    """The index of the first word from i on that is not an option; an
    option in <takes> takes the word after it as its value."""
    while i < len(ws) and ws[i].startswith("-"):
        i += 2 if ws[i] in takes else 1
    return i


def command_write(ws, bare=False):
    """True when the words run git push, send-pack or http-push after git's
    global options, or gh's pr merge or repo sync after gh's options (-R or
    --repo with its value), or hold pr then merge, or repo then sync, side by
    side, or name send-pack or http-push. A bare argv (a Python string, which
    a caller may hand to git or gh) is read as though git and gh came before
    its first word."""
    gits = [i + 1 for i, w in enumerate(ws) if program(w, "git")]
    ghs = [i + 1 for i, w in enumerate(ws) if program(w, "gh")]
    if bare:
        gits.append(0)
        ghs.append(0)
    for i in gits:
        j = skip_options(ws, i, GIT_OPTION_ARG)
        if j < len(ws) and ws[j] in GIT_SUBS:
            return True
    for i in ghs:
        j = skip_options(ws, i, GH_OPTION_ARG)
        k = skip_options(ws, j + 1, GH_OPTION_ARG)
        if k < len(ws) and (ws[j], ws[k]) in PAIRS:
            return True
    return any(p in PAIRS for p in zip(ws, ws[1:])) or any(t in w for w in ws for t in ("send-pack", "http-push"))


# A git alias defined in a command line (git -c alias.<name>=<text>, or
# --config-env): git-config(1) runs <text> as a git command, or as a shell
# command when it starts with !.
ALIAS = re.compile(r"(?i)alias\.[^=\s]*=")


def alias_write(text):
    """True when an alias defined in text runs a push: the text after
    alias.<name>= is read as a command line that git and gh may stand
    before."""
    for m in ALIAS.finditer(text):
        rest = text[m.end():].lstrip("!\"'")
        ws = words(rest)
        if ws and (ws[0] in EXACT or command_write(ws, bare=True)):
            return True
    return False


def script_hit(body):
    """True when a script line (its continued lines joined) writes."""
    return (any(t in body for t in SCRIPT_TEXT) or command_write(words(body)) or alias_write(body)
            or GH_WRITE.search(body) is not None or GRAPHQL.search(body) is not None)


def flagged(text):
    first = text.split()[:1]
    return (text in EXACT or any(c in text for c in CONTAINS) or bool(first and first[0] in EXACT)
            or command_write(words(text), bare=True) or alias_write(text)
            or GH_WRITE.search(text) is not None or GRAPHQL.search(text) is not None)


def parse(path):
    with open(path, encoding="utf-8") as fh:
        source = fh.read()
    tree = ast.parse(source, path)
    tree.pu_source = source
    for node in ast.walk(tree):
        for child in ast.iter_child_nodes(node):
            child.pu_parent = node
    return tree


def closure():
    roots = sorted(f[:-3] for f in os.listdir(BIN) if f.startswith("_flow_factory") and f.endswith(".py"))
    trees, todo = {}, list(roots)
    while todo:
        name = todo.pop()
        path = os.path.join(BIN, name + ".py")
        if name in trees or not os.path.isfile(path):
            continue
        trees[name] = parse(path)
        # Every import node anywhere in the tree, inside functions included.
        for node in ast.walk(trees[name]):
            if isinstance(node, ast.Import):
                todo += [a.name.split(".")[0] for a in node.names]
            elif isinstance(node, ast.ImportFrom):
                if node.module:
                    todo.append(node.module.split(".")[0])
                else:
                    todo += [a.name for a in node.names]
    return trees


def owner(node):
    """The qualified name of the place a node sits in, and its innermost
    function (None at module or class level)."""
    names, fn, top = [], None, node
    p = getattr(node, "pu_parent", None)
    while p is not None:
        if isinstance(p, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)):
            names.append(p.name)
            if fn is None and not isinstance(p, ast.ClassDef):
                fn = p
        if isinstance(p, ast.Module):
            break
        top = p
        p = getattr(p, "pu_parent", None)
    if names:
        return ".".join(reversed(names)), fn
    mod = p
    if mod is not None and mod.body and top is mod.body[0] and isinstance(top, ast.Expr) \
            and isinstance(top.value, ast.Constant) and isinstance(top.value.value, str):
        return "<module docstring>", None
    if isinstance(top, ast.Assign):
        got = [t.id for t in top.targets if isinstance(t, ast.Name)]
        if got:
            return ",".join(got), None
    if isinstance(top, ast.AnnAssign) and isinstance(top.target, ast.Name):
        return top.target.id, None
    return "<module>", None


OS_RUNNERS = ("exec", "spawn", "system", "popen", "posix_spawn")


def module_name(node):
    """The module a name stands for through the import statements of the
    module it sits in (import subprocess as sp: sp is subprocess), or the
    name itself when no import binds it."""
    if not isinstance(node, ast.Name):
        return None
    p = node
    while not isinstance(p, ast.Module):
        p = p.pu_parent
    got = getattr(p, "pu_modules", None)
    if got is None:
        got = {}
        for n in ast.walk(p):
            if isinstance(n, ast.Import):
                for a in n.names:
                    got[a.asname or a.name.split(".")[0]] = a.name.split(".")[0]
        p.pu_modules = got
    return got.get(node.id, node.id)


def runs_program(call):
    f = call.func
    if isinstance(f, ast.Attribute):
        mod = module_name(f.value)
        if mod == "subprocess":
            return True
        if mod == "os" and f.attr.startswith(OS_RUNNERS):
            return True
        return f.attr in PROGRAM_ATTRS
    return isinstance(f, ast.Name) and f.id in PROGRAM_NAMES


def use_fault(node, fn):
    """None when a flagged node inside a per-use function is a stated use;
    otherwise why it fails."""
    p = node.pu_parent
    if isinstance(p, ast.Expr) and fn.body and fn.body[0] is p:
        return None  # the function's own docstring: text, no argv
    if not (isinstance(node, ast.Constant) and node.value == "push"):
        return "a flagged text other than the push kind or moment"
    if isinstance(p, ast.Starred):
        p = p.pu_parent
        if isinstance(p, ast.Call) and runs_program(p):
            return "a starred argument of a call that runs a program or builds a git argv"
    if isinstance(p, ast.Call) and node in p.args and runs_program(p):
        return "a positional argument of a call that runs a program or builds a git argv"
    if isinstance(p, (ast.List, ast.Tuple)):
        g = p.pu_parent
        if isinstance(p, ast.List) and len(p.elts) == 1 and isinstance(g, ast.Dict) and any(
                v is p and isinstance(k, ast.Constant) and k.value == "key" for k, v in zip(g.keys, g.values)):
            return None
        if isinstance(p, ast.Tuple) and isinstance(g, ast.Compare):
            return None
        return "an element of a list or tuple"
    if isinstance(p, ast.Assign) and p.value is node and all(isinstance(t, ast.Name) for t in p.targets):
        return "the value assigned to a plain name"
    if isinstance(p, (ast.AnnAssign, ast.NamedExpr)) and p.value is node and isinstance(p.target, ast.Name):
        return "the value assigned to a plain name"
    if isinstance(p, ast.Call):
        if stated_call(p, node):
            return None
        return "an argument of a call other than a tier lookup, the protected check's moment or a covered-set add"
    if isinstance(p, ast.Dict):
        for k, v in zip(p.keys, p.values):
            if v is node:
                if isinstance(k, ast.Constant) and k.value in ("kind", "key"):
                    return None
                return "a dict value under a key other than kind or key"
        return "a dict key"
    if isinstance(p, ast.Compare):
        return None
    # Every other place carries the text on (an attribute, a keyword, a
    # return, a set, a subscript store): none is a stated use.
    return "a place other than a stated use"


def stated_call(call, node):
    """True for the three call forms of the per-use rule, each with the
    constant as its one positional argument (the last for the protected
    check) and no keywords: the tier lookup <x>.tiers()("push"), the
    protected check's moment protected_violations(..., "push") and a
    covered-set add <name>.add("push")."""
    if call.keywords or not call.args or call.args[-1] is not node:
        return False
    f = call.func
    if isinstance(f, ast.Call) and len(call.args) == 1 and not f.args and not f.keywords:
        g = f.func
        return (isinstance(g, ast.Attribute) and g.attr == "tiers") or (isinstance(g, ast.Name) and g.id == "tiers")
    name = f.attr if isinstance(f, ast.Attribute) else f.id if isinstance(f, ast.Name) else None
    if name == "protected_violations":
        return True
    return name == "add" and len(call.args) == 1 and isinstance(f, ast.Attribute) and isinstance(f.value, ast.Name)


def findings(trees):
    out = []
    for mod in sorted(trees):
        for node in ast.walk(trees[mod]):
            shown = None
            if isinstance(node, ast.Constant) and isinstance(node.value, (str, bytes)) \
                    and flagged(word(node)):
                shown = repr(node.value)
            elif isinstance(node, (ast.List, ast.Tuple)):
                words = [e.value if isinstance(e, ast.Constant) and isinstance(e.value, str) else None
                         for e in node.elts]
                for a, b in PAIRS:
                    if a in words and b in words[words.index(a) + 1:]:
                        shown = repr([a, b])
            if shown is not None:
                out.append((mod + ".py", node.lineno, node, shown))
    return out


# The functions that pass their own argv parameter on to a program. A
# program call inside one may take its git or gh subcommand from that
# parameter; every call to one is a program call, its argv checked where it
# is made. form: "git" when the parameter starts at git's global options,
# "gh" at gh's, "argv" when it starts with the program. A function that
# passes a parameter on and is not named here fails, so a new wrapper is a
# finding until it is named.
WRAPPERS = [
    # file, qualified name, parameter, form, reason
    ("_flow_factory_git.py", "git", "args", "git", "the engine's git runner: git_argv(fdir, args)"),
    ("_flow_factory_git.py", "git_bytes", "args", "git", "git() with bytes in and out"),
    ("_flow_factory_git.py", "_must", "args", "git", "git() that raises unless git exits 0"),
    ("_flow_factory_git.py", "_run", "argv", "argv", "git()'s process runner"),
    ("_flow_factory_git.py", "_run_bytes", "argv", "argv", "git_bytes()'s process runner"),
    ("_flow_factory.py", "run_cmd", "cmd", "argv", "the probe's and engine's process runner"),
    ("_flow_factory.py", "git_out", "args", "git", "probe: git's stdout lines for one read"),
    ("_flow_factory.py", "git_config_text", "gopts", "git", "guard: a git call's own global options, then config"),
    ("_flow_factory.py", "git_config_pairs", "gopts", "git", "guard: git_config_text() with a call's own options"),
    ("_flow_factory.py", "git_config_all", "gopts", "git", "guard: git_config_text() with a call's own options"),
    ("_flow_factory.py", "default_push_remote", "gopts", "git", "guard: config reads with a call's own options"),
    ("_flow_factory.py", "remote_programs_set", "gopts", "git", "guard: git <gopts> config with a call's own options"),
    ("_flow_factory.py", "rewritten_addresses", "gopts", "git", "guard: url.*.insteadOf reads with a call's own options"),
    ("_flow_factory.py", "redirected_transports", "gopts", "git", "guard: transport config reads with a call's own options"),
    ("_flow_factory.py", "git_read", "gopts", "git", "guard: config and alias reads with a call's own options"),
    ("_flow_factory.py", "git_reaches_helper", "gopts", "git", "guard: remote helper config reads with a call's own options"),
    ("_flow_factory.py", "git_alias_texts", "gopts", "git", "guard: alias reads with a call's own options"),
    ("_flow_factory.py", "p1_git", "args", "git", "probe P1: one git read in the probe repository"),
    ("_flow_factory.py", "p1_gh", "args", "gh", "probe P1: one gh read"),
    ("_flow_factory.py", "p15_job_clone.run", "args", "git", "probe P15: one git step in the job clone"),
    ("_flow_factory.py", "p15_moved_ref.read", "args", "git", "probe P15: one git read"),
    ("_flow_factory_caller.py", "_git_line", "args", "git", "the first line of one git read"),
    ("_flow_factory_categories.py", "_run_helper", "argv", "argv", "runs flow-dep-diff.sh or flow-contract-files.sh from the engine's install with standard input"),
    ("_flow_factory_github.py", "_gh", "args", "gh", "the engine's gh runner"),
    ("_flow_factory_github.py", "_read", "args", "gh", "one gh read through _gh()"),
    ("_flow_factory_github.py", "_run_input", "cmd", "argv", "_gh()'s runner with standard input"),
    ("_flow_factory_next.py", "Pass.gh", "args", "gh", "one gh read of the next pass"),
    ("_flow_factory_prepare.py", "_new_clone.tgit", "args", "git", "git() in a new clone before its copy exists"),
    ("_flow_factory_launch.py", "Launcher._record_verdict.g", "args", "git", "git_bytes() in the job clone"),
]
# Program calls whose argv comes from a record another check reads before
# the call runs, or that run a program other than git or gh with a command
# the scan cannot read. Each holds such a call, or it is stale.
ARGV_PLACES = [
    # file, qualified name, reason
    ("_flow_factory.py", "classify_git_call", "guard: git reads with the global options its parser took from "
     "the inspected call, which end at the first word that is not an option"),
    ("_flow_factory.py", "gh_stub", "the probe's gh stub: runs jq, a parameter, with a filter"),
    ("_flow_factory.py", "launch_model_run", "runs claude, the command build_command() builds, under timeout"),
    ("_flow_factory.py", "p16_baselines", "probe P16: runs, under bash -c, the probe's command table "
     "(p16_commands() and the two built beside it), whose text the text rule reads"),
    ("_flow_factory.py", "p15_job_clone", "probe P15: its literal git steps, SIDE replaced by the side commit"),
    ("_flow_factory_github.py", "_run_answer", "runs a recorded GitHub write literal that check_item checked (E-14)"),
    ("_flow_factory_launch.py", "_spawn", "execs the recorded Python interpreter, a parameter, on the launcher"),
    ("_flow_factory_markers.py", "trust_list", "runs merge's MARKERTRUST block, read from the engine's install, under bash -c"),
    ("_flow_factory_markers.py", "run_merge_fence", "runs merge's Finding-Ledger fence, read from the engine's install, "
     "under bash -c"),
    ("_flow_factory_launch.py", "Launcher.run_worker", "runs the worker command worker_command() builds (claude)"),
    ("_flow_factory_sandbox.py", "_srt", "runs srt, the sandbox runner, with the sandboxed command as one string"),
]
# Parameters that receive a named wrapper as a value: every call to one is
# a program call of that form, read where it is made, and handing a wrapper
# to that parameter is not a runner held in a value. Each is used, or it is
# stale.
RUNNER_PARAMS = [
    # file, qualified name, parameter, form, reason
    ("_flow_factory_launch.py", "Launcher._read_back", "g", "git",
     "receives Launcher._record_verdict.g, git_bytes() in the job clone"),
    ("_flow_factory_issue.py", "Permissions.__init__", "gh", "gh",
     "receives Pass.gh, the next pass's gh read, and stores it as self.gh"),
    ("_flow_factory_issue.py", "read_issue", "gh", "gh", "receives Pass.gh for one issue's reads"),
    ("_flow_factory_issue.py", "read_unjobbed", "gh", "gh", "receives Pass.gh for one issue's reads"),
    ("_flow_factory_issue.py", "_pages", "gh", "gh", "receives read_issue's, read_unjobbed's or self.gh: all pages of one read"),
    ("_flow_factory_issue.py", "_api", "gh", "gh", "receives read_issue's or read_unjobbed's gh: one API read"),
    ("_flow_factory_issue.py", "_edits", "gh", "gh", "receives read_issue's gh: the GraphQL edit history reads"),
]
# Calls that import a module by a name the scan cannot read. Each holds
# such a call, or it is stale.
DYNAMIC_IMPORTS = [
    # file, qualified name, reason
    ("_flow_factory.py", "main", "imports the engine module the dispatch table names; every "
     "_flow_factory*.py module is a root of the scan"),
]
IMPORT_NAMES = {(f, n) for f, n, _ in DYNAMIC_IMPORTS}
RUNNER_FORMS = {(f, n, p): form for f, n, p, form, _ in RUNNER_PARAMS}
SUB = "a git or gh subcommand the scan cannot read as a constant"
WRAPPED = {(f, n, p): form for f, n, p, form, _ in WRAPPERS}
MAX_ALTS = 64


class Unknown:
    """A place in an argv the scan cannot read: site is the node shown,
    param the function and parameter name when it is one."""

    def __init__(self, site, param=None):
        self.site, self.param = site, param


def qualname(fn):
    """The dotted name of a function, class or lambda (<lambda>) and of
    those around it."""
    names, p = [getattr(fn, "name", "<lambda>")], getattr(fn, "pu_parent", None)
    while p is not None and not isinstance(p, ast.Module):
        if isinstance(p, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef, ast.Lambda)):
            names.append(getattr(p, "name", "<lambda>"))
        p = getattr(p, "pu_parent", None)
    return ".".join(reversed(names))


def scopes(node):
    """The functions around node, innermost first, then the module."""
    out, p = [], getattr(node, "pu_parent", None)
    while p is not None:
        if isinstance(p, (ast.FunctionDef, ast.AsyncFunctionDef, ast.Lambda, ast.Module)):
            out.append(p)
        p = getattr(p, "pu_parent", None)
    return out


def own_nodes(scope):
    """The nodes of a scope's own body, not those of a function, lambda or
    class inside it."""
    todo = list(scope.body) if isinstance(scope.body, list) else [scope.body]
    while todo:
        n = todo.pop()
        yield n
        if isinstance(n, (ast.FunctionDef, ast.AsyncFunctionDef, ast.Lambda, ast.ClassDef)):
            continue
        todo.extend(ast.iter_child_nodes(n))


def params(scope):
    if isinstance(scope, ast.Module):
        return set()
    a = scope.args
    names = {x.arg for x in a.posonlyargs + a.args + a.kwonlyargs}
    names |= {x.arg for x in (a.vararg, a.kwarg) if x is not None}
    return names


def loop_values(n, name):
    """The values a for loop over a literal list or tuple gives name (its
    target, or one name of a target tuple over literal tuples of that
    length), or None when the loop is not of that shape."""
    if not isinstance(n.iter, (ast.List, ast.Tuple)):
        return None
    t = n.target
    if isinstance(t, ast.Name):
        return list(n.iter.elts) if t.id == name else []
    if not isinstance(t, ast.Tuple) or not all(isinstance(x, ast.Name) for x in t.elts):
        return None
    ks = [k for k, x in enumerate(t.elts) if x.id == name]
    if not ks:
        return []
    out = []
    for e in n.iter.elts:
        if not isinstance(e, (ast.List, ast.Tuple)) or len(e.elts) != len(t.elts) \
                or any(isinstance(x, ast.Starred) for x in e.elts):
            return None
        out.append(e.elts[ks[0]])
    return out


def scope_index(scope):
    """Per name, [values, changed, tail] as bindings() states them, for
    every name the scope's own body binds or changes; built once a scope."""
    got = getattr(scope, "pu_index", None)
    if got is not None:
        return got
    idx = {}
    targets = {}  # name: ("def", node) or ("import", module, name), the first in the body
    scope.pu_targets = targets

    def rec(name):
        return idx.setdefault(name, [[], False, False])

    def stores(t):
        return [x.id for x in ast.walk(t) if isinstance(x, ast.Name) and isinstance(x.ctx, ast.Store)]

    for n in own_nodes(scope):
        if isinstance(n, ast.Assign):
            for t in n.targets:
                if isinstance(t, ast.Name):
                    rec(t.id)[0].append(n.value)
                elif isinstance(t, ast.Subscript) and isinstance(t.value, ast.Name):
                    rec(t.value.id)[1] = True
                else:
                    for x in stores(t):
                        rec(x)[1] = True
        elif isinstance(n, (ast.AnnAssign, ast.NamedExpr)) and isinstance(n.target, ast.Name):
            if n.value is not None:
                rec(n.target.id)[0].append(n.value)
        elif isinstance(n, ast.AugAssign):
            if isinstance(n.target, ast.Name):
                rec(n.target.id)[2] = True
            elif isinstance(n.target, ast.Subscript) and isinstance(n.target.value, ast.Name):
                rec(n.target.value.id)[1] = True
        elif isinstance(n, (ast.For, ast.AsyncFor, ast.withitem, ast.comprehension)):
            t = n.optional_vars if isinstance(n, ast.withitem) else n.target
            for x in (stores(t) if t is not None else []):
                vals = loop_values(n, x) if isinstance(n, (ast.For, ast.AsyncFor)) else None
                if vals is None:
                    rec(x)[1] = True
                else:
                    rec(x)[0].extend(vals)
        elif isinstance(n, ast.ExceptHandler) and n.name:
            rec(n.name)[1] = True
        elif isinstance(n, (ast.Import, ast.ImportFrom)):
            for al in n.names:
                rec(al.asname or al.name.split(".")[0])[1] = True
                if isinstance(n, ast.ImportFrom) and n.module:
                    targets.setdefault(al.asname or al.name, ("import", n.module.split(".")[0], al.name))
        elif isinstance(n, ast.Delete):
            for t in n.targets:
                for x in ast.walk(t):
                    if isinstance(x, ast.Name):
                        rec(x.id)[1] = True
        elif isinstance(n, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)):
            rec(n.name)[1] = True
            targets.setdefault(n.name, ("class" if isinstance(n, ast.ClassDef) else "def", n))
    # Changes made anywhere below the scope, in a function inside it too (a
    # closure, or one that declares the name nonlocal or global): a method
    # call on the name other than append and extend, which add to its end,
    # and a store into one of its items.
    for n in ast.walk(scope):
        if isinstance(n, (ast.Global, ast.Nonlocal)):
            for x in n.names:
                rec(x)[1] = True
        elif isinstance(n, ast.Call) and isinstance(n.func, ast.Attribute) and isinstance(n.func.value, ast.Name):
            rec(n.func.value.id)[2 if n.func.attr in ("append", "extend") else 1] = True
        elif isinstance(n, ast.Subscript) and isinstance(n.ctx, (ast.Store, ast.Del)) \
                and isinstance(n.value, ast.Name):
            rec(n.value.id)[1] = True
    scope.pu_index = idx
    return idx


def bindings(scope, name):
    """(values, changed, tail): the values a plain assignment, or a for loop
    over a literal list or tuple, gives name in the scope's own body;
    whether anything else binds or changes it (a loop or with target of
    another shape, an unpacking, a subscript store, insert, del, a def or
    an import); and whether something adds to its end (+=, append,
    extend)."""
    values, changed, tail = scope_index(scope).get(name, [[], False, False])
    return list(values), changed, tail


class Argv:
    """Reads the argv of the program calls of one module."""

    def __init__(self, trees, mod):
        self.trees, self.mod, self.tree = trees, mod, trees[mod]
        self.aliases = {}
        for n in ast.walk(self.tree):
            if isinstance(n, ast.Import):
                for a in n.names:
                    self.aliases[a.asname or a.name.split(".")[0]] = a.name.split(".")[0]
        self.seen = []  # every value node read, for the table and kind reads

    def resolve(self, name_node):
        """(values, tail) a name is bound to in the nearest scope that binds
        it, or an Unknown (a parameter when it is one)."""
        name = name_node.id
        for sc in scopes(name_node):
            values, changed, tail = bindings(sc, name)
            if name in params(sc):
                # A parameter the function binds or changes again is no
                # longer the argv its caller passed.
                return Unknown(name_node, None if values or changed or tail else (sc, name))
            if values or changed or tail:
                if changed or not values:
                    return Unknown(name_node)
                return values, tail
        return Unknown(name_node)

    def module_value(self, attr):
        """The one module-level value of <alias>.<name> in a scanned module."""
        if not isinstance(attr.value, ast.Name):
            return None
        mod = self.aliases.get(attr.value.id)
        if mod not in self.trees:
            return None
        values, changed, tail = bindings(self.trees[mod], attr.attr)
        if changed or tail or len(values) != 1:
            return None
        return values[0], mod

    def seq(self, node, depth=0, site=None):
        """The argv a node builds, as alternatives, each a list of element
        nodes ending, where it cannot be read on, in an Unknown. site, when
        given, is the node shown for every place read in another module."""
        if depth > 12:
            return [[Unknown(site or node)]]
        if site is None:
            self.seen.append(node)
        if isinstance(node, (ast.List, ast.Tuple)):
            alts = [[]]
            for e in node.elts:
                if isinstance(e, ast.Starred):
                    parts = self.seq(e.value, depth + 1, site)
                else:
                    parts = [[e if site is None else (e, site)]]
                alts = [a + p for a in alts for p in parts]
                if len(alts) > MAX_ALTS:
                    return [[Unknown(site or node)]]
            return alts
        if isinstance(node, ast.BinOp) and isinstance(node.op, ast.Add):
            left = self.seq(node.left, depth + 1, site)
            right = self.seq(node.right, depth + 1, site)
            out = []
            for a in left:
                if a and isinstance(a[-1], Unknown):
                    out.append(a)
                else:
                    out += [a + b for b in right]
            if len(out) > MAX_ALTS:
                return [[Unknown(site or node)]]
            return out
        if isinstance(node, ast.Call) and isinstance(node.func, ast.Name) and node.func.id in ("list", "tuple") \
                and len(node.args) == 1 and not node.keywords:
            return self.seq(node.args[0], depth + 1, site)
        if isinstance(node, ast.Call) and self.callee_name(node) == "git_argv" and len(node.args) >= 2:
            # git_argv(fdir, args): the real git and fixed -c options, then args.
            return [[ast.Constant(value="git")] + a for a in self.seq(node.args[1], depth + 1, site)]
        if isinstance(node, ast.Name) and site is None:
            got = self.resolve(node)
            if isinstance(got, Unknown):
                return [[got]]
            values, tail = got
            out = []
            for v in values:
                out += [a + [Unknown(node)] if tail and not (a and isinstance(a[-1], Unknown)) else a
                        for a in self.seq(v, depth + 1, None)]
            if len(out) > MAX_ALTS:
                return [[Unknown(node)]]
            return out
        if isinstance(node, ast.Attribute) and site is None:
            got = self.module_value(node)
            if got is not None:
                return self.seq(got[0], depth + 1, node)
        return [[Unknown(site or node)]]

    def element(self, item, depth=0):
        """One argv element read on through a name bound once: a Constant,
        or an Unknown."""
        if isinstance(item, Unknown):
            return item
        node, site = item if isinstance(item, tuple) else (item, None)
        if isinstance(node, ast.Constant) and isinstance(node.value, (str, bytes)):
            return node
        if isinstance(node, ast.Name) and site is None and depth < 12:
            self.seen.append(node)
            got = self.resolve(node)
            if isinstance(got, Unknown):
                return got
            values, tail = got
            if tail or len(values) != 1:
                return Unknown(node)
            self.seen.append(values[0])
            value = self.element(values[0], depth + 1)
            return Unknown(node, value.param) if isinstance(value, Unknown) else value
        return Unknown(site or node)

    def program_values(self, item, depth=0):
        """The values a program element can hold, read on through names."""
        node = raw(item.site if isinstance(item, Unknown) else item)
        if isinstance(node, ast.Name) and depth < 12:
            got = self.resolve(node)
            if isinstance(got, Unknown):
                return [got]
            out = []
            for v in got[0]:
                out += self.program_values(v, depth + 1)
            return out
        return [node]

    @staticmethod
    def callee_name(call):
        f = call.func
        return f.attr if isinstance(f, ast.Attribute) else f.id if isinstance(f, ast.Name) else None

    def name_target(self, call):
        """What a bare name call reaches: ("def", qualified name), ("value",
        values), ("import", module, name) or ("free",)."""
        node = call.func if isinstance(call, ast.Call) else call
        name = node.id
        for sc in scopes(node):
            if name in params(sc):
                return ("free",)
            if name not in scope_index(sc):
                continue
            t = sc.pu_targets.get(name)
            if t is not None and t[0] in ("def", "class"):
                return (t[0], qualname(t[1]))
            if t is not None:
                return t
            return ("value", bindings(sc, name)[0])
        return ("free",)

    def program_argv(self, call):
        """(form, argv node) of a call that runs a program, or None when it
        runs none: a call to a named wrapper, to git_argv, or one the
        program rule names (subprocess.*, os.exec*, os.spawn*, os.system,
        os.popen, a program-running name) that is not a function a scanned
        module defines."""
        f = call.func
        name = self.callee_name(call)
        if name == "git_argv":
            return "git", self.positional(call, 1, "args")
        here = self.mod + ".py"
        w = None
        osfn = None
        if isinstance(f, ast.Attribute) and isinstance(f.value, ast.Name) and f.value.id == "self":
            form = stored_runners(here, f).get(f.attr)
            if form is not None:
                return form, self.positional(call, 0, "args")
        if isinstance(f, ast.Name):
            t = self.name_target(call)
            for sc in scopes(f):
                if f.id in params(sc) and not isinstance(sc, (ast.Module, ast.Lambda)):
                    form = RUNNER_FORMS.get((here, qualname(sc), f.id))
                    if form is not None:
                        return form, self.positional(call, 0, "args")
                    break
            if t[0] == "def":
                w = (here, t[1])
                if w not in WRAPPER_NAMES:
                    return None
            elif t[0] == "import":
                if t[1] == "subprocess":
                    return "argv", self.positional(call, 0, "args")
                if t[1] == "os" and t[2].startswith(OS_RUNNERS):
                    osfn = t[2]
                if t[1] in self.trees:
                    w = (t[1] + ".py", t[2])
                    if w not in WRAPPER_NAMES:
                        return None
            elif t[0] == "value":
                if not any(isinstance(v, ast.Attribute) and module_name(v.value) in ("subprocess", "os")
                           for v in t[1]):
                    return None
        elif isinstance(f, ast.Attribute) and isinstance(f.value, ast.Name):
            if module_name(f.value) == "os":
                osfn = f.attr
            if f.value.id in self.aliases and self.aliases[f.value.id] in self.trees:
                w = (self.aliases[f.value.id] + ".py", f.attr)
                if w not in WRAPPER_NAMES:
                    return None
            elif f.value.id == "self":
                for fq, q in WRAPPER_NAMES:
                    if fq == here and "." in q and q.rsplit(".", 1)[-1] == f.attr:
                        w = (fq, q)
        if w is not None and w in WRAPPER_NAMES:
            for (fq, q, p), form in WRAPPED.items():
                if (fq, q) == w:
                    return form, self.argument(call, w, p)
        if w is None and isinstance(f, ast.Attribute) and not (
                isinstance(f.value, ast.Name) and (self.aliases.get(f.value.id) in self.trees
                                                   or module_name(f.value) in ("subprocess", "os"))):
            got = object_runners(self.trees).get(f.attr)
            if got is not None and got[0] == "stored":
                return got[1], self.positional(call, 0, "args")
            if got is not None:
                w = got[1]
                for (fq, q, p), form in WRAPPED.items():
                    if (fq, q) == w:
                        return form, self.argument(call, w, p)
        if osfn is not None and osfn.startswith(OS_RUNNERS):
            name = osfn
        elif not runs_program(call):
            return None
        if osfn is not None and osfn.startswith(OS_RUNNERS):
            if name.startswith("posix_spawn"):
                # posix_spawn(path, argv, env): the argv is the second argument.
                return "argv", self.positional(call, 1, "argv") or call
            if name.startswith(("execl", "spawnl")):
                start = 1 if name.startswith("exec") else 2
                return "argv", ast.List(elts=call.args[start:], ctx=ast.Load())
            if name.startswith(("execv", "spawnv")):
                i = 1 if name.startswith("exec") else 2
                return "argv", call.args[i] if len(call.args) > i else call
            return "shell", call.args[0] if call.args else call
        if name in ("git", "_must", "git_bytes"):
            return "git", self.positional(call, 1, "args")
        return "argv", self.positional(call, 0, "args")

    def argument(self, call, w, param):
        fq, q = w
        for n in ast.walk(self.trees[fq[:-3]]):
            if isinstance(n, (ast.FunctionDef, ast.AsyncFunctionDef)) and qualname(n) == q:
                names = [a.arg for a in n.args.posonlyargs + n.args.args]
                if names and names[0] == "self" and isinstance(call.func, ast.Attribute):
                    names = names[1:]
                if param in names:
                    return self.positional(call, names.index(param), param)
        return call

    @staticmethod
    def positional(call, i, keyword):
        """The argument at position i or under keyword; the call itself (read
        as an argv the scan cannot read) when a starred argument stands at
        or before i, or neither is there."""
        for j, a in enumerate(call.args[:i + 1]):
            if isinstance(a, ast.Starred):
                return call
        if len(call.args) > i:
            return call.args[i]
        for k in call.keywords:
            if k.arg == keyword:
                return k.value
        return None if not any(k.arg is None for k in call.keywords) else call


def skip_nodes(seq, i, takes):
    """The index of the first element from i on that is not an option: a
    constant starting with "-"; an option in <takes> takes the next."""
    while i < len(seq):
        e = raw(seq[i])
        if not (isinstance(e, ast.Constant) and isinstance(e.value, (str, bytes))):
            return i
        w = e.value.decode("utf-8", "surrogateescape") if isinstance(e.value, bytes) else e.value
        if not w.startswith("-"):
            return i
        i += 2 if w in takes else 1
    return i


def raw(e):
    """An argv element without the site a read from another module carries."""
    return e[0] if isinstance(e, tuple) else e


def word(e):
    return e.value.decode("utf-8", "surrogateescape") if isinstance(e.value, bytes) else e.value


def program_name(node):
    """The word that names the program an argv's first element holds: a
    constant; the variable or attribute name of a parameter or value the
    scan cannot read on when it names git or gh; a call's last constant
    argument (which_real("gh"), os.path.join(BIN_DIR, "x.sh")), else its
    function name (real_git()); the constant key of a table of tools
    (tools["timeout"]); sys.executable. None when nothing names it, and the
    program is then read as git."""
    if isinstance(node, Unknown):
        node = node.site
        n = node.id if isinstance(node, ast.Name) else node.attr if isinstance(node, ast.Attribute) else None
        return n if n is not None and (program(n, "git") or program(n, "gh")) else None
    if isinstance(node, ast.Constant) and isinstance(node.value, (str, bytes)):
        return word(node)
    if isinstance(node, ast.Attribute) and isinstance(node.value, ast.Name) and node.value.id == "sys" \
            and node.attr == "executable":
        return "python"
    if isinstance(node, (ast.Name, ast.Attribute)):
        n = node.id if isinstance(node, ast.Name) else node.attr
        return n if program(n, "git") or program(n, "gh") else None
    if isinstance(node, ast.Subscript) and isinstance(node.slice, ast.Constant) \
            and isinstance(node.slice.value, str):
        return node.slice.value
    if isinstance(node, ast.Call):
        consts = [a.value for a in node.args if isinstance(a, ast.Constant) and isinstance(a.value, str)]
        if consts:
            return consts[-1]
        f = node.func
        return f.attr if isinstance(f, ast.Attribute) else f.id if isinstance(f, ast.Name) else None
    return None


# Programs that run the program named after their own options and operands:
# per carrier, its options that take the next word as their value, and the
# operands it reads before the program (timeout's duration). env also skips
# NAME=VALUE words; xargs adds the words it reads to the command it runs.
CARRIERS = {
    "env": ({"-u", "--unset", "-C", "--chdir"}, 0),
    "timeout": ({"-s", "--signal", "-k", "--kill-after"}, 1),
    "nice": ({"-n", "--adjustment"}, 0),
    "nohup": (set(), 0),
    "stdbuf": ({"-i", "-o", "-e", "--input", "--output", "--error"}, 0),
    "sudo": ({"-u", "-g", "-C", "-D", "-h", "-p", "-r", "-t", "-U", "-T", "--user", "--group", "--close-from",
              "--chdir", "--host", "--prompt", "--role", "--type", "--other-user", "--command-timeout"}, 0),
    "xargs": ({"-I", "-L", "-n", "-P", "-s", "-d", "-E", "-a", "-R", "-S", "--arg-file", "--delimiter", "--eof",
               "--max-lines", "--max-args", "--max-procs", "--max-chars", "--process-slot-var"}, 0),
}
SHELLS = {"sh", "bash", "zsh", "dash", "ksh"}
ASSIGN = re.compile(r"[A-Za-z_][A-Za-z0-9_]*=")


def lead_text(e):
    """(text, whole) of an argv element: a str or bytes constant's text and
    True; the constant start of an f-string or of a + join and False; or
    (None, False)."""
    if isinstance(e, ast.Constant) and isinstance(e.value, (str, bytes)):
        return word(e), True
    if isinstance(e, ast.JoinedStr) and e.values and isinstance(e.values[0], ast.Constant):
        return e.values[0].value, False
    if isinstance(e, ast.BinOp) and isinstance(e.op, ast.Add):
        text, _ = lead_text(e.left)
        return text, False
    return None, False


def base_name(n):
    return n.rsplit("/", 1)[-1].lower() if n is not None else None


def read_on(av, item):
    """An argv element, a name read on to the constant it is bound to once."""
    node = raw(item)
    if isinstance(node, ast.Name):
        got = av.element(item)
        return got if isinstance(got, ast.Constant) else node
    return node


def skip_carrier(av, seq, k, carrier):
    """The index of the program a carrier runs, from k on, or (None, the
    element the scan cannot read past)."""
    takes, operands = CARRIERS[carrier]
    while k < len(seq):
        if isinstance(seq[k], Unknown):
            return None, seq[k]
        node = read_on(av, seq[k])
        text, whole = lead_text(node)
        if text is None or not text.startswith("-") or text == "-":
            break
        k += 1
        if text == "--":
            break
        if whole and text in takes:
            k += 1
    while carrier == "env" and k < len(seq) and not isinstance(seq[k], Unknown):
        node = read_on(av, seq[k])
        text, _ = lead_text(node)
        if text is None or not ASSIGN.match(text):
            break
        k += 1
    for _ in range(operands):
        if k < len(seq) and isinstance(seq[k], Unknown):
            return None, seq[k]
        k += 1
    return k, None


def shell_script(av, seq, k):
    """The script element of sh -c (or a cluster holding c, such as -lc)
    that the scan cannot read as a constant; a constant script is read by
    the text rule, and a shell with no -c runs a file."""
    seen_c = False
    while k < len(seq):
        if isinstance(seq[k], Unknown):
            return [seq[k]]
        e = av.element(seq[k])
        text = word(e) if isinstance(e, ast.Constant) else None
        if text is not None and text.startswith("-") and not text.startswith("--") and len(text) > 1:
            seen_c = seen_c or "c" in text[1:]
            k += 1
            continue
        if text is not None and text.startswith("--"):
            k += 1
            continue
        if not seen_c:
            return []
        return [] if isinstance(e, ast.Constant) else [e]
    return []


def program_at(av, seq, k, whole):
    """(index of the word after the program, form, findings): the program
    an argv runs, read past carrier programs. The first program is read as
    git when nothing names it; one after a carrier must be named."""
    top, xargs = True, False
    while True:
        if k >= len(seq):
            return k, None, [], xargs
        if isinstance(seq[k], Unknown):
            return k, None, [seq[k]], xargs  # the argv cannot be read from here
        names = [program_name(v) for v in av.program_values(seq[k])]
        carrier = next((base_name(n) for n in names if base_name(n) in CARRIERS), None)
        if carrier is not None:
            xargs = xargs or carrier == "xargs"
            nxt, bad = skip_carrier(av, seq, k + 1, carrier)
            if bad is not None:
                return k, None, [bad], xargs
            k, top = nxt, False
            continue
        if any(base_name(n) in SHELLS for n in names):
            return k, None, shell_script(av, seq, k + 1), xargs
        if any(n is not None and program(n, "gh") for n in names):
            return k + 1, "gh", [], xargs
        if any(n is not None and program(n, "git") for n in names) or (top and None in names):
            return k + 1, "git", [], xargs  # git, or a first program the scan cannot name
        if None in names:
            return k, None, [Unknown(seq[k][1] if isinstance(seq[k], tuple) else seq[k])], xargs
        return k, None, [], xargs  # every value names another program


def config_values(av, seq, i, j):
    """The -c and --config-env values between i and j that fail: a value
    whose key is not a constant; a -c alias value that is not a constant
    (git-config(1): alias.<name> names a command; a constant one is read by
    the text rule); any alias through --config-env, whose value is an
    environment variable's (git(1))."""
    out = []
    while i < j:
        e = raw(seq[i])
        text, whole = lead_text(read_on(av, seq[i])) if not isinstance(seq[i], Unknown) else (None, False)
        if text is not None and text.startswith("--config-env="):
            rest = text[len("--config-env="):]
            if ("=" not in rest and not whole) or rest.lower().startswith("alias."):
                out.append(Unknown(seq[i][1] if isinstance(seq[i], tuple) else e))
            i += 1
            continue
        if text == "--config-env" and whole and i + 1 < len(seq):
            v = seq[i + 1]
            vt, _ = lead_text(read_on(av, v)) if not isinstance(v, Unknown) else (None, False)
            if vt is None or "=" not in vt or vt.lower().startswith("alias."):
                out.append(v if isinstance(v, Unknown) else Unknown(v[1] if isinstance(v, tuple) else raw(v)))
            i += 2
            continue
        if isinstance(e, ast.Constant) and isinstance(e.value, (str, bytes)) \
                and word(e) == "-c" and i + 1 < len(seq):
            v = seq[i + 1]
            got = v if isinstance(v, Unknown) else av.element(v)
            if isinstance(got, Unknown):
                node = raw(v) if not isinstance(v, Unknown) else None
                text, _ = lead_text(node) if node is not None else (None, False)
                if text is None or "=" not in text or text.split("=", 1)[0].lower().startswith("alias."):
                    out.append(got)
            i += 2
            continue
        i += 1
    return out


def subcommands(av, form, seq, whole=None):
    """The elements of one argv alternative that must be constants: git's
    subcommand after its global options (and every -c value it cannot read,
    config_values), gh's first word after its options (and its second when
    the first is pr or repo); for an argv form, the program first, read past
    carrier programs and as git unless something names another program."""
    i = 0
    xargs = False
    if form == "argv":
        if not seq:
            return []
        i, form, out, xargs = program_at(av, seq, 0, whole)
        if form is None:
            return out
    if form == "git":
        j = skip_nodes(seq, i, GIT_OPTION_ARG)
        out = config_values(av, seq, i, j)
        if xargs and j >= len(seq):
            return out + [Unknown(whole if whole is not None else raw(seq[0]))]
        return out + seq[j:j + 1]
    j = skip_nodes(seq, i, GH_OPTION_ARG)
    if xargs and j >= len(seq):
        return [Unknown(whole if whole is not None else raw(seq[0]))]
    out = seq[j:j + 1]
    if out and isinstance(raw(out[0]), ast.Constant) and word(raw(out[0])) in ("pr", "repo"):
        k = skip_nodes(seq, j + 1, GH_OPTION_ARG)
        out += seq[k:k + 1]
    return out


def inside(node, call):
    p = node
    while p is not None:
        if p is call:
            return True
        p = getattr(p, "pu_parent", None)
    return False


RUNNERS = {"run", "call", "Popen", "check_call", "check_output", "getoutput", "getstatusoutput"}


def callee(av, call):
    """(file, qualified name, function node, whether its first parameter is
    self and not passed) of the function a call reaches: a
    function or class of this module (a class through its __init__), one
    imported from a scanned module, <alias>.<name> of a scanned module, or
    self.<method> of the class the call sits in; None otherwise."""
    f = call.func
    here = av.mod + ".py"
    got = None
    if isinstance(f, ast.Name):
        t = av.name_target(call)
        if t[0] in ("def", "class"):
            got = (here, t[1])
        elif t[0] == "import" and t[1] in av.trees:
            got = (t[1] + ".py", t[2])
    elif isinstance(f, ast.Attribute) and isinstance(f.value, ast.Name):
        mod = av.aliases.get(f.value.id)
        if f.value.id != "self" and mod in av.trees:
            got = (mod + ".py", f.attr)
        elif f.value.id == "self" and class_of(call) is not None:
            got = (here, qualname(class_of(call)) + "." + f.attr)
    if got is None:
        return None
    fq, q = got
    tree = av.trees[fq[:-3]]
    for n in ast.walk(tree):
        if not isinstance(n, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)):
            continue
        name = qualname(n)
        if name == q:
            if isinstance(n, ast.ClassDef):
                init = next((b for b in n.body if isinstance(b, (ast.FunctionDef, ast.AsyncFunctionDef))
                             and b.name == "__init__"), None)
                return (fq, name + ".__init__", init, True) if init is not None else None
            return fq, name, n, isinstance(f, ast.Attribute) and f.value.id == "self"
    return None


def runner_param(av, node):
    """The RUNNER_PARAMS key a node is handed to, as an argument of a call
    to that function (or class), or None."""
    p = getattr(node, "pu_parent", None)
    if isinstance(p, ast.keyword):
        kw, p = p.arg, getattr(p, "pu_parent", None)
        if not isinstance(p, ast.Call):
            return None
    elif isinstance(p, ast.Call) and node in p.args:
        kw = None
    else:
        return None
    got = callee(av, p)
    if got is None:
        return None
    fq, q, fn, drop = got
    names = [a.arg for a in fn.args.posonlyargs + fn.args.args]
    if drop and names and names[0] in ("self", "cls"):
        names = names[1:]
    param = kw if kw is not None else (names[p.args.index(node)] if p.args.index(node) < len(names) else None)
    if (fq, q, param) in RUNNER_FORMS:
        return fq, q, param
    return None


def runner_param_name(av, node):
    """The RUNNER_PARAMS key of a name that is a runner parameter of the
    function it is read in, or None."""
    if not isinstance(node, ast.Name):
        return None
    for sc in scopes(node):
        if isinstance(sc, (ast.Module, ast.Lambda)):
            continue
        if node.id in params(sc):
            key = (av.mod + ".py", qualname(sc), node.id)
            return key if key in RUNNER_FORMS else None
    return None


def class_of(node):
    p = getattr(node, "pu_parent", None)
    while p is not None and not isinstance(p, ast.ClassDef):
        p = getattr(p, "pu_parent", None)
    return p


def stored_runners(here, node):
    """{attribute: form} of the runner parameters the __init__ of the class
    node sits in stores as self.<attribute>; a call self.<attribute>(...)
    anywhere in the class runs that runner."""
    cls = class_of(node)
    return {} if cls is None else class_stored(here, cls)


OBJECT_RUNNERS = {}


def object_runners(trees):
    """{attribute: ("stored", form) or ("wrapper", (file, qualified name))}:
    the attributes an __init__ of a scanned module stores from a runner
    parameter, and the names of the methods named in WRAPPERS. A call
    <object>.<attribute>(...) through any object is a program call."""
    got = OBJECT_RUNNERS.get(id(trees))
    if got is not None:
        return got
    got = {}
    for mod in sorted(trees):
        for n in ast.walk(trees[mod]):
            if isinstance(n, ast.ClassDef):
                for attr, form in class_stored(mod + ".py", n).items():
                    got.setdefault(attr, ("stored", form))
            elif isinstance(n, (ast.FunctionDef, ast.AsyncFunctionDef)) \
                    and isinstance(getattr(n, "pu_parent", None), ast.ClassDef) \
                    and (mod + ".py", qualname(n)) in WRAPPER_NAMES:
                got.setdefault(n.name, ("wrapper", (mod + ".py", qualname(n))))
    OBJECT_RUNNERS[id(trees)] = got
    return got


def class_stored(here, cls):
    """stored_runners() of one class."""
    got = getattr(cls, "pu_stored", None)
    if got is not None:
        return got
    got = {}
    init = next((b for b in cls.body if isinstance(b, (ast.FunctionDef, ast.AsyncFunctionDef))
                 and b.name == "__init__"), None)
    if init is not None:
        for n in ast.walk(init):
            for attr, value in stored_pairs(n):
                if isinstance(value, ast.Name):
                    form = RUNNER_FORMS.get((here, qualname(init), value.id))
                    if form is not None:
                        got[attr] = form
    cls.pu_stored = got
    return got


def stored_pairs(n):
    """(attribute, value) for each self.<attribute> an assignment stores,
    pairing a tuple of targets with a tuple of values of the same length."""
    if not isinstance(n, ast.Assign):
        return []
    out = []
    for t in n.targets:
        if isinstance(t, ast.Attribute) and isinstance(t.value, ast.Name) and t.value.id == "self":
            out.append((t.attr, n.value))
        elif isinstance(t, ast.Tuple) and isinstance(n.value, ast.Tuple) and len(t.elts) == len(n.value.elts):
            for a, v in zip(t.elts, n.value.elts):
                if isinstance(a, ast.Attribute) and isinstance(a.value, ast.Name) and a.value.id == "self":
                    out.append((a.attr, v))
    return out


def stored_by_init(av, node):
    """True when node, a runner parameter of an __init__, is stored there
    as self.<attribute>."""
    key = runner_param_name(av, node)
    if key is None or not key[1].endswith(".__init__"):
        return False
    p = node.pu_parent
    a = p.pu_parent if isinstance(p, ast.Tuple) else p
    return any(v is node for _, v in stored_pairs(a))


def runner_reference(av, node):
    """True when node names a program runner without calling it: a named
    wrapper or git_argv, subprocess's runners, os.exec*, os.spawn*,
    os.system, os.popen and os.posix_spawn* (through any name the module
    imports subprocess or os as), asyncio's create_subprocess_*,
    importlib.import_module, an attribute whose name is a named wrapper's
    last name, git or gh (self.gh), and a runner parameter."""
    p = getattr(node, "pu_parent", None)
    if isinstance(p, ast.Call) and p.func is node:
        return False
    if runner_param(av, node) is not None or stored_by_init(av, node):
        return False
    if isinstance(node, ast.Attribute):
        if not isinstance(node.ctx, ast.Load):
            return False
        attr = node.attr
        if isinstance(node.value, ast.Name):
            mod = module_name(node.value)
            if mod == "subprocess":
                return attr in RUNNERS
            if mod == "os":
                return attr.startswith(OS_RUNNERS)
            if mod == "asyncio":
                return attr.startswith("create_subprocess")
            if mod == "importlib":
                return attr == "import_module"
            alias = av.aliases.get(node.value.id)
            if alias in av.trees:
                return (alias + ".py", attr) in WRAPPER_NAMES or attr == "git_argv"
            if parsed_args(av, node.value):
                return False
        return attr in RUNNER_ATTRS or attr in object_runners(av.trees)
    if isinstance(node, ast.Name) and isinstance(node.ctx, ast.Load):
        if runner_param_name(av, node) is not None:
            return True
        t = av.name_target(node)
        if t[0] == "def":
            return (av.mod + ".py", t[1]) in WRAPPER_NAMES or node.id == "git_argv"
        if t[0] == "import":
            return (t[1] == "subprocess" and t[2] in RUNNERS) \
                or (t[1] == "os" and t[2].startswith(OS_RUNNERS)) \
                or (t[1] == "asyncio" and t[2].startswith("create_subprocess")) \
                or (t[1] == "importlib" and t[2] == "import_module") \
                or (t[1] in av.trees and ((t[1] + ".py", t[2]) in WRAPPER_NAMES or t[2] == "git_argv"))
        if t[0] == "free":
            return node.id == "__import__"
    return False


def parsed_args(av, name):
    """True when a name is bound, every time, to <parser>.parse_args(...):
    its attributes hold the command line's words, not runners."""
    got = av.resolve(name)
    if isinstance(got, Unknown):
        return False
    values, tail = got
    return bool(values) and not tail and all(
        isinstance(v, ast.Call) and isinstance(v.func, ast.Attribute) and v.func.attr == "parse_args"
        for v in values)


UNREAD = "a program runner the scan cannot read"


def dynamic_runner(av, call):
    """The node to show when a call gives a runner the scan cannot read:
    getattr on subprocess or os with a name that is not a constant or that
    names a runner; __import__ or importlib.import_module of a module that
    is not scanned; asyncio's create_subprocess_*. None otherwise."""
    f = call.func
    t = av.name_target(call) if isinstance(f, ast.Name) else None
    if isinstance(f, ast.Name) and f.id == "getattr" and t == ("free",) and len(call.args) >= 2:
        mod = module_name(call.args[0])
        if mod not in ("subprocess", "os"):
            return None
        a = call.args[1]
        if not (isinstance(a, ast.Constant) and isinstance(a.value, str)):
            return call
        return call if (mod == "subprocess" and a.value in RUNNERS) or (mod == "os" and a.value.startswith(OS_RUNNERS)) \
            else None
    imp = (isinstance(f, ast.Name) and ((f.id == "__import__" and t == ("free",))
                                        or (t is not None and t[:1] == ("import",) and t[1:] == ("importlib", "import_module")))) \
        or (isinstance(f, ast.Attribute) and f.attr == "import_module" and module_name(f.value) == "importlib")
    if imp:
        a = call.args[0] if call.args else None
        if isinstance(a, ast.Constant) and isinstance(a.value, str) and a.value in av.trees:
            return None
        return call
    if (isinstance(f, ast.Attribute) and module_name(f.value) == "asyncio" and f.attr.startswith("create_subprocess")) \
            or (t is not None and t[:2] == ("import", "asyncio") and t[2].startswith("create_subprocess")):
        return f
    return None


def argv_findings(trees, sources):
    """(file, line, place, shown, why, used) for each program call whose
    git or gh subcommand is not a constant, or whose argv reads a push table
    or a kind field. used names the wrapper or argv place that allows it."""
    tables = set()
    for f, n, _, _ in ALLOWED:
        tree = trees.get(f[:-3])
        if tree is not None and n.isidentifier() and bindings(tree, n)[0]:
            tables.add(n)
    out = []
    for mod in sorted(trees):
        f = mod + ".py"
        src = sources[mod]
        av = Argv(trees, mod)
        for call in ast.walk(trees[mod]):
            if isinstance(call, (ast.Name, ast.Attribute)) and runner_param(av, call) is not None:
                out.append((f, call.lineno, owner(call)[0], "", "", ("runner",) + runner_param(av, call)))
                continue
            held = isinstance(call, (ast.Name, ast.Attribute)) and runner_reference(av, call)
            if isinstance(call, ast.Lambda):
                held = any(isinstance(c, ast.Call) and (av.program_argv(c) is not None or dynamic_runner(av, c))
                           for c in ast.walk(call.body))
            if held:
                name = owner(call)[0]
                parts = name.split(".")
                if not any(KIND.get((f, ".".join(parts[:k]))) == "any" for k in range(1, len(parts) + 1)):
                    shown = ast.get_source_segment(src, call) or ast.unparse(call)
                    out.append((f, call.lineno, name, shown, "a program runner held in a value", None))
                continue
            if not isinstance(call, ast.Call):
                continue
            dyn = dynamic_runner(av, call)
            if dyn is not None:
                name = owner(call)[0]
                parts = name.split(".")
                used = None
                if any(KIND.get((f, ".".join(parts[:k]))) == "any" for k in range(1, len(parts) + 1)):
                    used = ("any", f, name)
                elif (f, name) in IMPORT_NAMES and dyn is call and Argv.callee_name(call) != "getattr":
                    used = ("import", f, name)
                shown = ast.get_source_segment(src, dyn) or ast.unparse(dyn)
                out.append((f, call.lineno, name, shown, UNREAD, used))
                continue
            got = av.program_argv(call)
            if got is None or got[1] is None:
                continue
            form, node = got
            av.seen = []
            bad = []
            if isinstance(node, ast.Constant) and isinstance(node.value, (str, bytes)):
                pass  # one string: the program, or a shell line the text scan reads
            elif form == "shell":
                bad.append((Unknown(node), SUB))
            else:
                for alt in av.seq(node):
                    for e in subcommands(av, form, alt, node):
                        e = av.element(e)
                        # A constant read through a name is flagged where it
                        # is written, or is a push table read, below.
                        if isinstance(e, Unknown):
                            bad.append((e, SUB))
            name, _ = owner(call)
            for b, why in bad:
                used = None
                if b.param is not None:
                    sc, p = b.param
                    key = (f, qualname(sc) if not isinstance(sc, ast.Module) else "<module>", p)
                    if key in WRAPPED:
                        used = ("wrapper",) + key
                parts = name.split(".")
                if used is None and any(KIND.get((f, ".".join(parts[:k]))) == "any" for k in range(1, len(parts) + 1)):
                    used = ("any", f, name)
                if used is None and any((f, ".".join(parts[:k])) in ARGV_NAMES for k in range(1, len(parts) + 1)):
                    used = ("place", f, next(".".join(parts[:k]) for k in range(1, len(parts) + 1)
                                              if (f, ".".join(parts[:k])) in ARGV_NAMES))
                shown = ast.get_source_segment(src, b.site) or ast.unparse(b.site)
                line = b.site.lineno if inside(b.site, trees[mod]) and hasattr(b.site, "lineno") else call.lineno
                out.append((f, line, name, shown, why, used))
            reads = set()
            for v in [node] + av.seen if isinstance(node, ast.AST) else av.seen:
                for x in ast.walk(v):
                    t = x.id if isinstance(x, ast.Name) else x.attr if isinstance(x, ast.Attribute) else None
                    if t in tables:
                        reads.add((x, "a read of a push table in a program argv"))
                    key = None
                    if isinstance(x, ast.Subscript) and isinstance(x.slice, ast.Constant):
                        key = x.slice.value
                    elif isinstance(x, ast.Call) and isinstance(x.func, ast.Attribute) and x.func.attr == "get" \
                            and x.args and isinstance(x.args[0], ast.Constant):
                        key = x.args[0].value
                    if key == "kind":
                        reads.add((x, "a read of a kind field in a program argv"))
            for x, why in sorted(reads, key=lambda r: (r[0].lineno, r[0].col_offset, r[1])):
                shown = ast.get_source_segment(src, x) or ast.unparse(x)
                out.append((f, x.lineno, owner(x)[0], shown, why, None))
    return out


WRAPPER_NAMES = {(f, n) for f, n, _, _, _ in WRAPPERS}
ARGV_NAMES = {(f, n) for f, n, _ in ARGV_PLACES}
# An attribute with one of these names, read without being called, holds a
# runner: a named wrapper's last name (self.gh, self._run), git or gh.
RUNNER_ATTRS = {n.rsplit(".", 1)[-1] for _, n, _, _, _ in WRAPPERS} | {"git", "gh"}


def scripts(trees):
    """The .sh names a closure module joins with BIN_DIR, "bin", or a
    module-level name bound to the folder of the module's own file."""
    binish = {"BIN_DIR"}
    for tree in trees.values():
        for st in tree.body:
            if isinstance(st, ast.Assign) and len(st.targets) == 1 and isinstance(st.targets[0], ast.Name):
                v = st.value
                if isinstance(v, ast.Call) and isinstance(v.func, ast.Attribute) and v.func.attr == "dirname" \
                        and len(v.args) == 1 and isinstance(v.args[0], ast.Call) \
                        and isinstance(v.args[0].func, ast.Attribute) \
                        and v.args[0].func.attr in ("abspath", "realpath") \
                        and len(v.args[0].args) == 1 and isinstance(v.args[0].args[0], ast.Name) \
                        and v.args[0].args[0].id == "__file__":
                    binish.add(st.targets[0].id)

    def is_bin(a):
        return (isinstance(a, ast.Name) and a.id in binish) or (isinstance(a, ast.Attribute) and a.attr in binish) \
            or (isinstance(a, ast.Constant) and a.value == "bin")

    names = set()
    for tree in trees.values():
        for node in ast.walk(tree):
            if isinstance(node, ast.Call) and isinstance(node.func, ast.Attribute) and node.func.attr == "join" \
                    and len(node.args) >= 2 and any(is_bin(a) for a in node.args):
                for a in node.args:
                    if isinstance(a, ast.Constant) and isinstance(a.value, str) and a.value.endswith(".sh"):
                        names.add(a.value)
    return sorted(names)


def main():
    trees = closure()
    print("modules: " + " ".join(sorted(trees)))
    named = scripts(trees)
    print("scripts: " + " ".join(named))
    bad, used = [], set()
    for f, line, node, shown in findings(trees):
        name, fn = owner(node)
        kind = KIND.get((f, name))
        if kind is None:
            bad.append(f"FINDING bin/{f}:{line} {name} {shown}: not an allowed place")
            continue
        used.add((f, name))
        if kind == "use":
            why = use_fault(node, fn)
            if why:
                bad.append(f"FINDING bin/{f}:{line} {name} {shown}: {why} in an intent-kind or when function")
    for f, name, _, _ in ALLOWED:
        if (f, name) not in used:
            bad.append(f"STALE bin/{f} {name}: allowed, but holds no finding")
    sources = {m: t.pu_source for m, t in trees.items()}
    for f, line, name, shown, why, allowed in argv_findings(trees, sources):
        if allowed is not None:
            used.add(allowed)
            continue
        text = f"FINDING bin/{f}:{line} {name} {shown}: {why}"
        if text not in bad:
            bad.append(text)
    for f, name, p, _, _ in WRAPPERS:
        if ("wrapper", f, name, p) not in used:
            bad.append(f"STALE bin/{f} {name}: a named wrapper, but no call in it passes {p} on")
    for f, name, _ in ARGV_PLACES:
        if ("place", f, name) not in used:
            bad.append(f"STALE bin/{f} {name}: a named argv place, but no call in it needs one")
    for f, name, p, _, _ in RUNNER_PARAMS:
        if ("runner", f, name, p) not in used:
            bad.append(f"STALE bin/{f} {name}: a named runner parameter, but no call hands {p} a wrapper")
    for f, name, _ in DYNAMIC_IMPORTS:
        if ("import", f, name) not in used:
            bad.append(f"STALE bin/{f} {name}: a named dynamic import, but no call in it needs one")
    for s in named:
        path = os.path.join(BIN, s)
        if not os.path.isfile(path):
            bad.append(f"MISSING bin/{s}: named by the engine, not found")
            continue
        with open(path, encoding="utf-8", errors="replace") as fh:
            # A line ending in a backslash goes on in the next one: the
            # parts are joined by one space and reported at the first line.
            parts, start = [], 0
            for n, text in enumerate(fh, 1):
                body = text.strip()
                if not parts and (not body or body.startswith("#")):
                    continue
                if not parts:
                    start = n
                if body.endswith("\\"):
                    parts.append(body[:-1].rstrip())
                    continue
                body = " ".join(parts + [body]).strip()
                parts = []
                if script_hit(body):
                    bad.append(f"SCRIPT bin/{s}:{start}: {body}")
            if parts:
                body = " ".join(parts).strip()
                if script_hit(body):
                    bad.append(f"SCRIPT bin/{s}:{start}: {body}")
    with open(os.path.join(BIN, "flow-factory.sh"), encoding="utf-8", errors="replace") as fh:
        for n, text in enumerate(fh, 1):
            if "push" in text:
                bad.append(f"WRAPPER bin/flow-factory.sh:{n}: {text.strip()}")
    for b in bad:
        print(b)
    print("result: " + ("fail" if bad else "pass"))
    return 1 if bad else 0


try:
    sys.exit(main())
except SystemExit:
    raise
except BaseException as e:
    # A scan that cannot run is neither a pass nor a finding.
    print(f"scan error: {type(e).__name__}: {e}")
    sys.exit(3)
PY

# pu_pin_new <name> <description> — a scenario with a scratch repository to
# run in, and the scan written beside it.
pu_pin_new() {
  e2e_new "$1"
  e2e_describe "$2"
  e2e_repo main
  printf '%s\n' "$PU_PIN_PY" > "$E2E_DIR/pin.py"
}

# pu_pin_copy — run this scenario against a copy of the plugin (made with
# e2e_copy_plugin, so without tests/), which the edits below change in place.
pu_pin_copy() {
  if [ ! -d "$E2E_DIR/plugin" ]; then
    e2e_copy_plugin "$E2E_PLUGIN_DIR" "$E2E_DIR/plugin" \
      || { _flow_assert_fail "$E2E_NAME: cannot copy the plugin"; return 1; }
  fi
  E2E_ACTIVE_PLUGIN="$E2E_DIR/plugin"
}

# pu_pin_restore <path under the plugin> — the copy's file put back to the
# shipped one, so each case starts from the shipped tree.
pu_pin_restore() { cp "$E2E_PLUGIN_DIR/$1" "$E2E_ACTIVE_PLUGIN/$1"; }

# pu_pin_insert <file under bin> <qualified name> <code> — the copy's file
# rebuilt from the shipped one with <code> (dedented lines) put first in the
# body of that function, after its docstring. Sets PU_LINE to the line the
# code's first line lands on, computed from the shipped file, not by the
# scan; the function must exist exactly once.
pu_pin_insert() {
  PU_LINE=$("$(fe_python)" -I - "$E2E_PLUGIN_DIR/bin/$1" "$E2E_ACTIVE_PLUGIN/bin/$1" "$2" "$3" <<'PY'
import ast, sys
src, dst, qual, code = sys.argv[1:5]
text = open(src, encoding="utf-8").read()
lines = text.splitlines(keepends=True)
hits = []
def walk(node, prefix):
    for ch in ast.iter_child_nodes(node):
        if isinstance(ch, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)):
            q = prefix + ch.name
            if q == qual and not isinstance(ch, ast.ClassDef):
                hits.append(ch)
            walk(ch, q + ".")
        else:
            walk(ch, prefix)
walk(ast.parse(text), "")
if len(hits) != 1:
    sys.exit("found %d functions named %s" % (len(hits), qual))
body = hits[0].body
first = body[0]
doc = isinstance(first, ast.Expr) and isinstance(first.value, ast.Constant) and isinstance(first.value.value, str)
at = first.end_lineno if doc else first.lineno - 1
anchor = body[1] if doc else first
indent = " " * anchor.col_offset
new = [indent + c + "\n" for c in code.splitlines()]
open(dst, "w", encoding="utf-8").write("".join(lines[:at] + new + lines[at:]))
print(at + 1)
PY
  ) || { _flow_assert_fail "$E2E_NAME: cannot insert into $2 of bin/$1"; return 1; }
  printf 'plugin for this case: bin/%s with, first in %s at line %s: %s\n' "$1" "$2" "$PU_LINE" \
    "$(printf '%s' "$3" | tr '\n' ';')" | _e2e_art
}

# pu_pin_scan — run the scan over the active plugin's bin/.
pu_pin_scan() {
  printf 'code: the pin scan of this file (pin.py), over bin/ of the plugin for this case\n' | _e2e_art
  _e2e_exec "$(fe_python)" -I "$E2E_DIR/pin.py" "$E2E_ACTIVE_PLUGIN/bin"
  printf -- '--- expectations\n' | _e2e_art
}

# pu_pin_fails <line> — the scan ran, failed (exit 1) and printed <line>.
pu_pin_fails() {
  e2e_expect_equal 1 "$E2E_RC" "the scan's exit status"
  e2e_expect_line "result: fail"
  e2e_expect_line "$1"
}

# pu_pin_module <name> — the scan printed <name> in its list of modules.
pu_pin_module() {
  case " $(grep '^modules: ' <<<"$E2E_OUT" | head -1) " in
    *" $1 "*) _e2e_result pass "the scanned modules hold $1" ;;
    *) _e2e_result fail "the scanned modules hold $1" ;;
  esac
}

if pu_run PU-PIN1; then
_flow_test_begin "factory push pin: the shipped tree passes (PU-PIN1)"
# Source: design-step E-14 (the roots, the printed module list, the eleven
# scripts at fd5a9830, the scan passes on the shipped tree).
pu_pin_new pu-pin1-shipped "the scan over the shipped bin/: exit 0; the modules scanned hold the four entry modules and _flow_factory_run; the scripts found are E-14's eleven"
pu_pin_scan
e2e_expect_equal 0 "$E2E_RC" "the scan's exit status"
e2e_expect_line "result: pass"
for _pu_m in _flow_factory _flow_factory_next _flow_factory_launch _flow_factory_person _flow_factory_run \
    _flow_factory_gate; do
  pu_pin_module "$_pu_m"
done
e2e_expect_line "scripts: cascade-resolve.sh flow-contract-files.sh flow-dep-diff.sh flow-factory.sh flow-goal-record.sh flow-goal-trust.sh flow-judge.sh flow-question.sh flow-risk-check.sh flow-runtime-dir.sh flow-tier-crumb.sh flow-worker-mode.sh journal-dir.sh"
fi

if pu_run PU-PIN2; then
_flow_test_begin "factory push pin: a git push added to cmd_next fails (PU-PIN2)"
# Source: design-step E-14 mutant "a fgit.git(F, [\"push\", ...], ...) call
# added to next"; the expected line names the file, the line the code was
# put on and the function.
pu_pin_new pu-pin2-next "a copy with fgit.git(F, [\"push\", url], main) first in cmd_next of next.py -> exit 1, a finding naming the file, line and cmd_next"
pu_pin_copy
pu_pin_insert _flow_factory_next.py cmd_next 'fgit.git(F, ["push", url], main)'
pu_pin_scan
pu_pin_fails "FINDING bin/_flow_factory_next.py:$PU_LINE cmd_next 'push': not an allowed place"
fi

if pu_run PU-PIN3; then
_flow_test_begin "factory push pin: an argv list built in one statement and run in the next fails (PU-PIN3)"
# Source: design-step E-14 mutant "cmd = [git, \"push\", url] assigned in one
# statement and run in a later one", and its per-use rule (an element of a
# list fails inside an intent-kind function).
pu_pin_new pu-pin3-argv "cmd = [git, \"push\", url] then run(cmd): (a) in cmd_next -> not an allowed place; (b) in effect_write, an allowed intent-kind function -> a list element"
pu_pin_copy
pu_pin_insert _flow_factory_next.py cmd_next 'cmd = [git, "push", url]
run(cmd)'
pu_pin_scan
pu_pin_fails "FINDING bin/_flow_factory_next.py:$PU_LINE cmd_next 'push': not an allowed place"
pu_pin_restore bin/_flow_factory_next.py
pu_pin_insert _flow_factory_next.py JobPass.effect_write 'cmd = [git, "push", url]
run(cmd)'
pu_pin_scan
pu_pin_fails "FINDING bin/_flow_factory_next.py:$PU_LINE JobPass.effect_write 'push': an element of a list or tuple in an intent-kind or when function"
fi

if pu_run PU-PIN4; then
_flow_test_begin "factory push pin: \"push\" passed through a variable fails (PU-PIN4)"
# Source: design-step E-14 mutant "sub = \"push\" passed through a variable
# to fgit.git", and its per-use rule (the value assigned to a plain name).
pu_pin_new pu-pin4-variable "sub = \"push\" then fgit.git(F, [sub, url], main): (a) in cmd_next -> not an allowed place; (b) in effect_write -> the value assigned to a plain name"
pu_pin_copy
pu_pin_insert _flow_factory_next.py cmd_next 'sub = "push"
fgit.git(F, [sub, url], main)'
pu_pin_scan
pu_pin_fails "FINDING bin/_flow_factory_next.py:$PU_LINE cmd_next 'push': not an allowed place"
pu_pin_restore bin/_flow_factory_next.py
pu_pin_insert _flow_factory_next.py JobPass.effect_write 'sub = "push"
fgit.git(F, [sub, url], main)'
pu_pin_scan
pu_pin_fails "FINDING bin/_flow_factory_next.py:$PU_LINE JobPass.effect_write 'push': the value assigned to a plain name in an intent-kind or when function"
fi

if pu_run PU-PIN5; then
_flow_test_begin "factory push pin: an allowed name with no finding fails as stale (PU-PIN5)"
# Source: design-step E-14 ("an allowed name that no longer has a finding
# fails too, so the list cannot grow stale").
pu_pin_new pu-pin5-stale "a copy with push_job_branch renamed push_job_branch_gone -> exit 1, push_job_branch reported stale"
pu_pin_copy
"$(fe_python)" -I - "$E2E_ACTIVE_PLUGIN/bin/_flow_factory_git.py" <<'PY' || _flow_assert_fail "$E2E_NAME: cannot rename push_job_branch"
import sys
p = sys.argv[1]
t = open(p, encoding="utf-8").read()
assert t.count("def push_job_branch(") == 1
open(p, "w", encoding="utf-8").write(t.replace("def push_job_branch(", "def push_job_branch_gone("))
PY
printf 'plugin for this case: bin/_flow_factory_git.py with def push_job_branch( renamed def push_job_branch_gone(\n' | _e2e_art
pu_pin_scan
pu_pin_fails "STALE bin/_flow_factory_git.py push_job_branch: allowed, but holds no finding"
fi

if pu_run PU-PIN6; then
_flow_test_begin "factory push pin: a gh API ref write fails (PU-PIN6)"
# Source: design-step E-14 (git/refs; an f-string reaches the AST as its
# separate constants, so the flagged text is the part between the fields).
pu_pin_new pu-pin6-refs "a copy with cmd = [\"gh\", \"api\", \"--method\", \"PATCH\", f\"repos/{r}/git/refs/heads/{b}\"] in cmd_next -> a finding naming the file, line and cmd_next"
pu_pin_copy
pu_pin_insert _flow_factory_next.py cmd_next 'cmd = ["gh", "api", "--method", "PATCH", f"repos/{r}/git/refs/heads/{b}"]'
pu_pin_scan
pu_pin_fails "FINDING bin/_flow_factory_next.py:$PU_LINE cmd_next '/git/refs/heads/': not an allowed place"
fi

if pu_run PU-PIN7; then
_flow_test_begin "factory push pin: a gh API contents write fails (PU-PIN7)"
# Source: design-step E-14 (/contents/).
pu_pin_new pu-pin7-contents "a copy with cmd = [\"gh\", \"api\", \"--method\", \"PUT\", f\"repos/{r}/contents/{p}\"] in cmd_next -> a finding naming the file, line and cmd_next"
pu_pin_copy
pu_pin_insert _flow_factory_next.py cmd_next 'cmd = ["gh", "api", "--method", "PUT", f"repos/{r}/contents/{p}"]'
pu_pin_scan
pu_pin_fails "FINDING bin/_flow_factory_next.py:$PU_LINE cmd_next '/contents/': not an allowed place"
fi

if pu_run PU-PIN8; then
_flow_test_begin "factory push pin: a git push text in a gate module function fails (PU-PIN8)"
# Source: design-step E-14 mutant "a push constant added to a function of
# the gate module" (which push_job_branch imports inside a function).
pu_pin_new pu-pin8-gate "a copy with note = \"git push\" first in gate_definition of _flow_factory_gate.py -> a finding naming the file, line and gate_definition"
pu_pin_copy
pu_pin_insert _flow_factory_gate.py gate_definition 'note = "git push"'
pu_pin_scan
pu_pin_fails "FINDING bin/_flow_factory_gate.py:$PU_LINE gate_definition 'git push': not an allowed place"
fi

if pu_run PU-PIN9; then
_flow_test_begin "factory push pin: merge endpoints, GraphQL writes, pr merge, rename and repo sync fail (PU-PIN9)"
# Source: design-step E-14 (/merge\b, /rename\b, the GraphQL mutation
# names, "pr" followed by "merge" and "repo" followed by "sync" in a list).
pu_pin_new pu-pin9-writes "nine copies, each adding one statement first in cmd_next: a merge endpoint, GraphQL updateRef, [\"gh\", \"pr\", \"merge\", n], GraphQL createCommitOnBranch, mergeBranch, updateRefs and enablePullRequestAutoMerge, f\"repos/{r}/branches/{b}/rename\", [\"gh\", \"repo\", \"sync\", r] -> each a finding naming the file, line and cmd_next"
pu_pin_copy
for _pu_case in \
  "u = f\"repos/{r}/pulls/{n}/merge\"|'/merge'" \
  "q = \"mutation { updateRef }\"|'mutation { updateRef }'" \
  "cmd = [\"gh\", \"pr\", \"merge\", n]|['pr', 'merge']" \
  "q = \"mutation { createCommitOnBranch }\"|'mutation { createCommitOnBranch }'" \
  "q = \"mutation { mergeBranch }\"|'mutation { mergeBranch }'" \
  "q = \"mutation { updateRefs }\"|'mutation { updateRefs }'" \
  "q = \"mutation { enablePullRequestAutoMerge }\"|'mutation { enablePullRequestAutoMerge }'" \
  "u = f\"repos/{r}/branches/{b}/rename\"|'/rename'" \
  "cmd = [\"gh\", \"repo\", \"sync\", r]|['repo', 'sync']"; do
  pu_pin_insert _flow_factory_next.py cmd_next "${_pu_case%%|*}"
  pu_pin_scan
  pu_pin_fails "FINDING bin/_flow_factory_next.py:$PU_LINE cmd_next ${_pu_case#*|}: not an allowed place"
done
fi

if pu_run PU-PIN10; then
_flow_test_begin "factory push pin: a push in a module imported only inside a function fails (PU-PIN10)"
# Source: design-step E-14 (the closure follows every import node anywhere
# in a module's tree; mutant "a push in a new module that next.py imports
# only inside a function"). The module's name does not start with
# _flow_factory, so it is no root: only the import inside cmd_next reaches it.
pu_pin_new pu-pin10-lazy "a copy adding bin/_pin_lazy.py, whose lazy_push holds fgit.git(F, [\"push\", url], main) at line 5, and import _pin_lazy first in cmd_next -> a finding naming bin/_pin_lazy.py:5 and lazy_push; the modules scanned hold _pin_lazy"
pu_pin_copy
printf '%s\n' 'import _flow_factory_git as fgit' '' '' 'def lazy_push(F, url, main):' \
  '    return fgit.git(F, ["push", url], main)' > "$E2E_ACTIVE_PLUGIN/bin/_pin_lazy.py"
printf 'plugin for this case: a new bin/_pin_lazy.py: %s\n' "$(tr '\n' ';' < "$E2E_ACTIVE_PLUGIN/bin/_pin_lazy.py")" | _e2e_art
pu_pin_insert _flow_factory_next.py cmd_next 'import _pin_lazy'
pu_pin_scan
pu_pin_fails "FINDING bin/_pin_lazy.py:5 lazy_push 'push': not an allowed place"
pu_pin_module _pin_lazy
fi

if pu_run PU-PIN11; then
_flow_test_begin "factory push pin: a git push inside an allowed intent-kind function fails (PU-PIN11)"
# Source: design-step E-14 ("fgit.git(F, [\"push\", url, sha], main) added
# inside effect_push or effect_write fails"); the push effect handler is
# named push_effects in next.py (W5-1). The last case is the must-pass side
# of the per-use rule: a tuple comparison operand and the one element under
# a dict key "key" are stated uses.
pu_pin_new pu-pin11-allowed "(a) fgit.git(F, [\"push\", url, sha], main) first in push_effects -> a list element; (b) fgit.git(F, \"push\", main) first in effect_write -> a positional argument of a program call; (c) a tuple comparison operand and {\"key\": [\"push\"]} first in effect_write -> the scan passes"
pu_pin_copy
pu_pin_insert _flow_factory_next.py JobPass.push_effects 'fgit.git(F, ["push", url, sha], main)'
pu_pin_scan
pu_pin_fails "FINDING bin/_flow_factory_next.py:$PU_LINE JobPass.push_effects 'push': an element of a list or tuple in an intent-kind or when function"
pu_pin_restore bin/_flow_factory_next.py
pu_pin_insert _flow_factory_next.py JobPass.effect_write 'fgit.git(F, "push", main)'
pu_pin_scan
pu_pin_fails "FINDING bin/_flow_factory_next.py:$PU_LINE JobPass.effect_write 'push': a positional argument of a call that runs a program or builds a git argv in an intent-kind or when function"
pu_pin_restore bin/_flow_factory_next.py
pu_pin_insert _flow_factory_next.py JobPass.effect_write 'seen = kind in ("push", "comment")
item = {"kind": "push", "key": ["push"]}'
pu_pin_scan
e2e_expect_equal 0 "$E2E_RC" "the scan's exit status"
e2e_expect_line "result: pass"
fi

if pu_run PU-PIN12; then
_flow_test_begin "factory push pin: a push in a script the engine runs fails (PU-PIN12)"
# Source: design-step E-14 (the scripts named in an os.path.join with
# BIN_DIR, "bin" or git.py's BIN, their non-comment lines scanned; and
# flow-factory.sh grepped for push). The expected line numbers come from
# the shipped file's length.
pu_pin_new pu-pin12-scripts "(a) git push origin HEAD appended to bin/flow-risk-check.sh -> a finding naming the script and line; (b) the same text as a comment line -> passes; (c) os.path.join(BIN, \"x.sh\") first in origin_push_url of git.py and a new bin/x.sh with git push origin HEAD on line 2 -> a finding naming bin/x.sh:2; (d) a comment naming push appended to bin/flow-factory.sh -> a finding naming it"
pu_pin_copy
_pu_n=$(($(wc -l < "$E2E_PLUGIN_DIR/bin/flow-risk-check.sh") + 1))
printf 'git push origin HEAD\n' >> "$E2E_ACTIVE_PLUGIN/bin/flow-risk-check.sh"
printf 'plugin for this case: bin/flow-risk-check.sh with git push origin HEAD appended at line %s\n' "$_pu_n" | _e2e_art
pu_pin_scan
pu_pin_fails "SCRIPT bin/flow-risk-check.sh:$_pu_n: git push origin HEAD"
pu_pin_restore bin/flow-risk-check.sh
printf '  # git push origin HEAD\n' >> "$E2E_ACTIVE_PLUGIN/bin/flow-risk-check.sh"
printf 'plugin for this case: bin/flow-risk-check.sh with the comment line "  # git push origin HEAD" appended\n' | _e2e_art
pu_pin_scan
e2e_expect_equal 0 "$E2E_RC" "the scan's exit status"
e2e_expect_line "result: pass"
pu_pin_restore bin/flow-risk-check.sh
printf '%s\n' '#!/bin/bash' 'git push origin HEAD' > "$E2E_ACTIVE_PLUGIN/bin/x.sh"
printf 'plugin for this case: a new bin/x.sh: #!/bin/bash;git push origin HEAD;\n' | _e2e_art
pu_pin_insert _flow_factory_git.py origin_push_url 'script = os.path.join(BIN, "x.sh")'
pu_pin_scan
pu_pin_fails "SCRIPT bin/x.sh:2: git push origin HEAD"
pu_pin_restore bin/_flow_factory_git.py
rm -f "$E2E_ACTIVE_PLUGIN/bin/x.sh"
_pu_n=$(($(wc -l < "$E2E_PLUGIN_DIR/bin/flow-factory.sh") + 1))
printf '# push\n' >> "$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh"
printf 'plugin for this case: bin/flow-factory.sh with the line "# push" appended at line %s\n' "$_pu_n" | _e2e_art
pu_pin_scan
pu_pin_fails "WRAPPER bin/flow-factory.sh:$_pu_n: # push"
fi

if pu_run PU-PIN13; then
_flow_test_begin "factory push pin: a push in _flow_factory_run.py, loaded by name only, fails (PU-PIN13)"
# Source: design-step E-14 (every bin/_flow_factory*.py module is a root,
# since the dispatch table loads _flow_factory_run.py by a name held as a
# string; a closure from the four entry modules alone passes this copy).
pu_pin_new pu-pin13-run "a copy with fgit.git(F, [\"push\", url], main) first in cmd_run of _flow_factory_run.py -> a finding naming the file, line and cmd_run; the modules scanned hold _flow_factory_run"
pu_pin_copy
pu_pin_insert _flow_factory_run.py cmd_run 'fgit.git(F, ["push", url], main)'
pu_pin_scan
pu_pin_fails "FINDING bin/_flow_factory_run.py:$PU_LINE cmd_run 'push': not an allowed place"
pu_pin_module _flow_factory_run
fi

if pu_run PU-PIN14; then
_flow_test_begin "factory push pin: a script push behind git or gh options, extra spaces or a line break fails (PU-PIN14)"
# Source: review finding F3 on PR #389 (the failing inputs git -C "$d" push
# and git -c credential.helper= push in flow-goal-record.sh, a script the
# engine runs; gh -R before pr merge; extra spaces) and git's global options
# (git(1): -C <path>, -c <name>=<value>, --git-dir <path>, --no-pager, -P).
# Each case is one line appended to the shipped bin/flow-goal-record.sh, so
# its line number is the shipped file's length plus one; the finding repeats
# the line, and a backslash-continued line is reported at its first line
# with its parts joined by one space (a hand join of the two lines). The
# last case is the must-pass side: subcommands that are not a push.
pu_pin_new pu-pin14-script-options "lines appended to bin/flow-goal-record.sh: (a) git -C \"\$d\" push origin HEAD, (b) git -c credential.helper= push origin HEAD, (c) git --git-dir .git --no-pager -P push origin HEAD, (d) git with two spaces before push, (e) x=\$(git -C \"\$d\" push origin HEAD), (f) gh -R o/r pr merge 5, (g) gh with two spaces between pr and merge, (g2) gh pr -R o/r merge 5, (h) git -C \"\$d\" with a backslash and push origin HEAD on the next line -> each a SCRIPT finding naming the line; (i) git -C \"\$d\" stash push, git commit -m push and git -C \"\$d\" status -> the scan passes"
pu_pin_copy
_pu_n=$(($(wc -l < "$E2E_PLUGIN_DIR/bin/flow-goal-record.sh") + 1))
for _pu_case in \
  'git -C "$d" push origin HEAD' \
  'git -c credential.helper= push origin HEAD' \
  'git --git-dir .git --no-pager -P push origin HEAD' \
  'git  push origin HEAD' \
  'x=$(git -C "$d" push origin HEAD)' \
  'gh -R o/r pr merge 5' \
  'gh pr  merge 5' \
  'gh pr -R o/r merge 5'; do
  pu_pin_restore bin/flow-goal-record.sh
  printf '%s\n' "$_pu_case" >> "$E2E_ACTIVE_PLUGIN/bin/flow-goal-record.sh"
  printf 'plugin for this case: bin/flow-goal-record.sh with this line appended at line %s: %s\n' "$_pu_n" "$_pu_case" | _e2e_art
  pu_pin_scan
  pu_pin_fails "SCRIPT bin/flow-goal-record.sh:$_pu_n: $_pu_case"
done
pu_pin_restore bin/flow-goal-record.sh
printf '%s\n' 'git -C "$d" \' '  push origin HEAD' >> "$E2E_ACTIVE_PLUGIN/bin/flow-goal-record.sh"
printf 'plugin for this case: bin/flow-goal-record.sh with git -C "$d" and a backslash appended at line %s, and "  push origin HEAD" after it\n' "$_pu_n" | _e2e_art
pu_pin_scan
pu_pin_fails "SCRIPT bin/flow-goal-record.sh:$_pu_n: git -C \"\$d\" push origin HEAD"
pu_pin_restore bin/flow-goal-record.sh
printf '%s\n' 'git -C "$d" stash push' 'git commit -m push' 'git -C "$d" status' >> "$E2E_ACTIVE_PLUGIN/bin/flow-goal-record.sh"
printf 'plugin for this case: bin/flow-goal-record.sh with git -C "$d" stash push, git commit -m push and git -C "$d" status appended\n' | _e2e_art
pu_pin_scan
e2e_expect_equal 0 "$E2E_RC" "the scan's exit status"
e2e_expect_line "result: pass"
fi

if pu_run PU-PIN15; then
_flow_test_begin "factory push pin: a push argv in one string, or a push carried by a call or a dict, fails (PU-PIN15)"
# Source: review finding F4 on PR #389 (the failing inputs
# "push origin HEAD".split() in any function, and str("push") and a dict
# value {"sub": "push"} in JobPass.hold_push, a per-use function) and the
# per-use rule in this block's header (a stated use passes, every other
# place fails). Each expected line names the line the code was put on.
pu_pin_new pu-pin15-carriers "(a) fgit.git(F, \"push origin HEAD\".split(), main), (b) the same with \"-c x=y push origin HEAD\", (c) subprocess.run(\"git -C d push origin HEAD\", shell=True), (c2) fgit.git(F, \"receive-pack /srv/x.git\".split(), main), each first in cmd_next -> not an allowed place; first in JobPass.hold_push: (d) str(\"push\") in a git argv -> a call other than the stated forms, (e) _a = {\"sub\": \"push\"} then _a[\"sub\"] in a git argv -> a dict value under another key, (f) \"push origin HEAD\".split() -> a flagged text other than the push kind, (g) self.sub = \"push\" -> a place other than a stated use"
pu_pin_copy
for _pu_case in \
  "fgit.git(F, \"push origin HEAD\".split(), main)|'push origin HEAD'" \
  "fgit.git(F, \"-c x=y push origin HEAD\".split(), main)|'-c x=y push origin HEAD'" \
  "subprocess.run(\"git -C d push origin HEAD\", shell=True)|'git -C d push origin HEAD'" \
  "fgit.git(F, \"receive-pack /srv/x.git\".split(), main)|'receive-pack /srv/x.git'"; do
  pu_pin_insert _flow_factory_next.py cmd_next "${_pu_case%%|*}"
  pu_pin_scan
  pu_pin_fails "FINDING bin/_flow_factory_next.py:$PU_LINE cmd_next ${_pu_case#*|}: not an allowed place"
done
_pu_in="in an intent-kind or when function"
for _pu_case in \
  "fgit.git(self.paths.fdir, [\"-c\", \"x=y\", str(\"push\"), \"origin\", \"HEAD\"], self.paths.main)|'push': an argument of a call other than a tier lookup, the protected check's moment or a covered-set add" \
  "_a = {\"sub\": \"push\"}
fgit.git(self.paths.fdir, [_a[\"sub\"], \"origin\", \"HEAD\"], self.paths.main)|'push': a dict value under a key other than kind or key" \
  "fgit.git(self.paths.fdir, \"push origin HEAD\".split(), self.paths.main)|'push origin HEAD': a flagged text other than the push kind or moment" \
  "self.sub = \"push\"|'push': a place other than a stated use"; do
  pu_pin_insert _flow_factory_next.py JobPass.hold_push "${_pu_case%%|*}"
  pu_pin_scan
  pu_pin_fails "FINDING bin/_flow_factory_next.py:$PU_LINE JobPass.hold_push ${_pu_case#*|} $_pu_in"
done
fi

# The argv messages of PU-PIN16 to PU-PIN18, as the header's argv rule
# states them.
_pu_sub="a git or gh subcommand the scan cannot read as a constant"
_pu_table="a read of a push table in a program argv"
_pu_kind="a read of a kind field in a program argv"

if pu_run PU-PIN16; then
_flow_test_begin "factory push pin: a push subcommand read from a table or an intent's kind fails (PU-PIN16)"
# Source: review round 2 finding pin-table-carrier on PR #389 (its failing
# inputs (a) to (c), each a working push the scan passed) and the argv rule
# in this block's header (a subcommand that is not a constant fails outside
# an "any" place and the named wrappers; a push table or a kind field read
# in a program argv fails). Each finding names the inserted line and the
# text as written there.
pu_pin_new pu-pin16-tables "(a) fgit.git(F, [CALLER_1E_PUSH[0], url], main) first in cmd_next -> the subcommand and the push table read; (b) fgit.git(F, [job[\"pending_intent\"][\"kind\"], url, sha + \":refs/heads/\" + branch], main) first in cmd_next -> the subcommand and the kind read; (c) _run(git_argv(fdir, [sorted(ff.GIT_PUSHES)[1], url]), main, env, 60) first in origin_push_url -> the subcommand and the push table read; (d) the same as (b) first in JobPass.effect_write, an intent-kind function -> the subcommand and the kind read; (e) fgit.git_bytes(F, [CALLER_1E_PUSH[0], url], main) first in cmd_next, a call through a named wrapper -> the subcommand and the push table read"
pu_pin_copy
pu_pin_insert _flow_factory_next.py cmd_next 'fgit.git(F, [CALLER_1E_PUSH[0], url], main)'
pu_pin_scan
pu_pin_fails "FINDING bin/_flow_factory_next.py:$PU_LINE cmd_next CALLER_1E_PUSH[0]: $_pu_sub"
e2e_expect_line "FINDING bin/_flow_factory_next.py:$PU_LINE cmd_next CALLER_1E_PUSH: $_pu_table"
pu_pin_restore bin/_flow_factory_next.py
pu_pin_insert _flow_factory_next.py cmd_next 'fgit.git(F, [job["pending_intent"]["kind"], url, sha + ":refs/heads/" + branch], main)'
pu_pin_scan
pu_pin_fails "FINDING bin/_flow_factory_next.py:$PU_LINE cmd_next job[\"pending_intent\"][\"kind\"]: $_pu_sub"
e2e_expect_line "FINDING bin/_flow_factory_next.py:$PU_LINE cmd_next job[\"pending_intent\"][\"kind\"]: $_pu_kind"
pu_pin_restore bin/_flow_factory_next.py
pu_pin_insert _flow_factory_git.py origin_push_url '_run(git_argv(fdir, [sorted(ff.GIT_PUSHES)[1], url]), main, env, 60)'
pu_pin_scan
pu_pin_fails "FINDING bin/_flow_factory_git.py:$PU_LINE origin_push_url sorted(ff.GIT_PUSHES)[1]: $_pu_sub"
e2e_expect_line "FINDING bin/_flow_factory_git.py:$PU_LINE origin_push_url ff.GIT_PUSHES: $_pu_table"
pu_pin_restore bin/_flow_factory_git.py
pu_pin_insert _flow_factory_next.py JobPass.effect_write 'fgit.git(F, [job["pending_intent"]["kind"], url, sha + ":refs/heads/" + branch], main)'
pu_pin_scan
pu_pin_fails "FINDING bin/_flow_factory_next.py:$PU_LINE JobPass.effect_write job[\"pending_intent\"][\"kind\"]: $_pu_sub"
e2e_expect_line "FINDING bin/_flow_factory_next.py:$PU_LINE JobPass.effect_write job[\"pending_intent\"][\"kind\"]: $_pu_kind"
pu_pin_restore bin/_flow_factory_next.py
pu_pin_insert _flow_factory_next.py cmd_next 'fgit.git_bytes(F, [CALLER_1E_PUSH[0], url], main)'
pu_pin_scan
pu_pin_fails "FINDING bin/_flow_factory_next.py:$PU_LINE cmd_next CALLER_1E_PUSH[0]: $_pu_sub"
e2e_expect_line "FINDING bin/_flow_factory_next.py:$PU_LINE cmd_next CALLER_1E_PUSH: $_pu_table"
fi

if pu_run PU-PIN17; then
_flow_test_begin "factory push pin: a push subcommand built at run time or written as bytes fails (PU-PIN17)"
# Source: review round 2 finding pin-built-string on PR #389 (its failing
# inputs (a) to (g), each first in cmd_next) and the argv rule in this
# block's header; a bytes constant is decoded and read like a str one, so
# b"push" is the push word (subprocess takes bytes argv on POSIX). Each
# finding names the inserted line and the subcommand as written there.
pu_pin_new pu-pin17-built "first in cmd_next: fgit.git(F, [<sub>, url], main) with <sub> each of \"pu\" + \"sh\", f\"pu{'sh'}\", b\"push\".decode(), \"hsup\"[::-1], \"PUSH\".lower(), \"\".join([\"pu\", \"sh\"]) -> the subcommand; subprocess.run([b\"git\", b\"push\", url]) -> b'push' not an allowed place; ff.run_cmd([\"gh\", \"pr\", verb, n], d, env) -> the gh subcommand verb"
pu_pin_copy
for _pu_sub_text in '"pu" + "sh"' "f\"pu{'sh'}\"" 'b"push".decode()' '"hsup"[::-1]' '"PUSH".lower()' '"".join(["pu", "sh"])'; do
  pu_pin_restore bin/_flow_factory_next.py
  pu_pin_insert _flow_factory_next.py cmd_next "fgit.git(F, [$_pu_sub_text, url], main)"
  pu_pin_scan
  pu_pin_fails "FINDING bin/_flow_factory_next.py:$PU_LINE cmd_next $_pu_sub_text: $_pu_sub"
done
pu_pin_restore bin/_flow_factory_next.py
pu_pin_insert _flow_factory_next.py cmd_next 'subprocess.run([b"git", b"push", url])'
pu_pin_scan
pu_pin_fails "FINDING bin/_flow_factory_next.py:$PU_LINE cmd_next b'push': not an allowed place"
pu_pin_restore bin/_flow_factory_next.py
pu_pin_insert _flow_factory_next.py cmd_next 'ff.run_cmd(["gh", "pr", verb, n], d, env)'
pu_pin_scan
pu_pin_fails "FINDING bin/_flow_factory_next.py:$PU_LINE cmd_next verb: $_pu_sub"
fi

if pu_run PU-PIN18; then
_flow_test_begin "factory push pin: a variable subcommand passes only in an any place, a named wrapper or as a constant (PU-PIN18)"
# Source: the argv rule in this block's header (a subcommand that is not a
# constant passes in an "any" place, such as push_job_branch, and in a named
# pass-through wrapper when it comes from the wrapper's own argv parameter;
# a name bound in the same function to a constant is read as that constant;
# any other function that passes a parameter on is a new wrapper and fails).
pu_pin_new pu-pin18-wrappers "must pass: (a) git(fdir, [sub, url], main) first in push_job_branch, an any place; (b) git(fdir, list(args), cwd or clone) first in _must, a named wrapper; (c) sub = \"status\" then fgit.git(F, [sub], main) first in cmd_next; must fail: (d) git(fdir, [cwd], clone) first in _must -> cwd is not its argv parameter; (e) git(fdir, [start], main) first in committed_paths -> a function that is not a named wrapper; (f) cmd = [git, \"-C\", d] then cmd += [sub] then run_cmd(cmd, d, env) first in cmd_next -> a list the scan cannot read up to its subcommand; (g) sub = \"status\", then sub = url under an if, then fgit.git(F, [sub], main) first in cmd_next, and (g2) the same with the two values swapped -> a name bound more than once"
pu_pin_copy
for _pu_case in \
  "_flow_factory_git.py|push_job_branch|git(fdir, [sub, url], main)" \
  "_flow_factory_git.py|_must|git(fdir, list(args), cwd or clone)" \
  "_flow_factory_next.py|cmd_next|sub = \"status\"
fgit.git(F, [sub], main)"; do
  _pu_f=${_pu_case%%|*}; _pu_rest=${_pu_case#*|}
  pu_pin_restore "bin/$_pu_f"
  pu_pin_insert "$_pu_f" "${_pu_rest%%|*}" "${_pu_rest#*|}"
  pu_pin_scan
  e2e_expect_equal 0 "$E2E_RC" "the scan's exit status"
  e2e_expect_line "result: pass"
  pu_pin_restore "bin/$_pu_f"
done
pu_pin_insert _flow_factory_git.py _must 'git(fdir, [cwd], clone)'
pu_pin_scan
pu_pin_fails "FINDING bin/_flow_factory_git.py:$PU_LINE _must cwd: $_pu_sub"
pu_pin_restore bin/_flow_factory_git.py
pu_pin_insert _flow_factory_git.py committed_paths 'git(fdir, [start], main)'
pu_pin_scan
pu_pin_fails "FINDING bin/_flow_factory_git.py:$PU_LINE committed_paths start: $_pu_sub"
pu_pin_restore bin/_flow_factory_git.py
pu_pin_insert _flow_factory_next.py cmd_next 'cmd = [git, "-C", d]
cmd += [sub]
ff.run_cmd(cmd, d, env)'
pu_pin_scan
pu_pin_fails "FINDING bin/_flow_factory_next.py:$((PU_LINE + 2)) cmd_next cmd: $_pu_sub"
pu_pin_restore bin/_flow_factory_next.py
pu_pin_insert _flow_factory_next.py cmd_next 'sub = "status"
if d:
    sub = url
fgit.git(F, [sub], main)'
pu_pin_scan
pu_pin_fails "FINDING bin/_flow_factory_next.py:$((PU_LINE + 3)) cmd_next sub: $_pu_sub"
pu_pin_restore bin/_flow_factory_next.py
pu_pin_insert _flow_factory_next.py cmd_next 'sub = url
if d:
    sub = "status"
fgit.git(F, [sub], main)'
pu_pin_scan
pu_pin_fails "FINDING bin/_flow_factory_next.py:$((PU_LINE + 3)) cmd_next sub: $_pu_sub"
fi

if pu_run PU-PIN19; then
_flow_test_begin "factory push pin: a rebound wrapper parameter, a changed list, a held runner, a table read in an any place, stale wrappers and too many argv readings fail (PU-PIN19)"
# Source: the argv rule in this block's header (PP15 to PP18): a wrapper's
# parameter the wrapper binds again is not its argv parameter; a list that
# any method other than append or extend changes, or that a nested function
# binds through nonlocal, cannot be read; a program runner held in a value
# (g = fgit.git) is a finding, since its calls are not read; a push table
# read in an argv fails in an "any" place too; a named wrapper or argv place
# that allows nothing is stale; an argv with more readings than the scan
# keeps cannot be read. Each finding names the line the code puts the text
# on, counted from the inserted line.
pu_pin_new pu-pin19-holes "(a) args = [cwd] + list(args) first in _must -> args at the git() call on the next line; (b) cmd = [\"log\", sub], cmd.pop(0), fgit.git(F, cmd, main) in cmd_next -> cmd; (c) cmd = [\"log\"], a nested def binding cmd = [sub] through nonlocal, fgit.git(F, cmd, main) in cmd_next -> cmd; (d) g = fgit.git then g(F, [CALLER_1E_PUSH[0], url], main) in cmd_next -> fgit.git held in a value; (e) git(fdir, [sorted(p0.GIT_PUSHES)[1], url], main) first in push_job_branch -> the push table read only; (f) p1_git renamed p1_git_gone and gh_stub renamed gh_stub_gone -> both reported stale; (f2) Launcher._read_back renamed _read_back_gone -> its runner parameter g reported stale; (g) seven two-way for loops then cmd = [git] + t + c1 + c2 + c3 + c4 + c5 + c6 and ff.run_cmd(cmd, d, env) in cmd_next, where only t's second value [url] is not a constant -> the joined argv cannot be read"
pu_pin_copy
_pu_runner="a program runner held in a value"
pu_pin_insert _flow_factory_git.py _must 'args = [cwd] + list(args)'
pu_pin_scan
pu_pin_fails "FINDING bin/_flow_factory_git.py:$((PU_LINE + 1)) _must args: $_pu_sub"
pu_pin_restore bin/_flow_factory_git.py
pu_pin_insert _flow_factory_next.py cmd_next 'cmd = ["log", sub]
cmd.pop(0)
fgit.git(F, cmd, main)'
pu_pin_scan
pu_pin_fails "FINDING bin/_flow_factory_next.py:$((PU_LINE + 2)) cmd_next cmd: $_pu_sub"
pu_pin_restore bin/_flow_factory_next.py
pu_pin_insert _flow_factory_next.py cmd_next 'cmd = ["log"]
def _pu_set():
    nonlocal cmd
    cmd = [sub]
fgit.git(F, cmd, main)'
pu_pin_scan
pu_pin_fails "FINDING bin/_flow_factory_next.py:$((PU_LINE + 4)) cmd_next cmd: $_pu_sub"
pu_pin_restore bin/_flow_factory_next.py
pu_pin_insert _flow_factory_next.py cmd_next 'g = fgit.git
g(F, [CALLER_1E_PUSH[0], url], main)'
pu_pin_scan
pu_pin_fails "FINDING bin/_flow_factory_next.py:$PU_LINE cmd_next fgit.git: $_pu_runner"
pu_pin_restore bin/_flow_factory_next.py
pu_pin_insert _flow_factory_git.py push_job_branch 'git(fdir, [sorted(p0.GIT_PUSHES)[1], url], main)'
pu_pin_scan
pu_pin_fails "FINDING bin/_flow_factory_git.py:$PU_LINE push_job_branch p0.GIT_PUSHES: $_pu_table"
case "$E2E_OUT" in
  *"push_job_branch sorted(p0.GIT_PUSHES)[1]"*) _e2e_result fail "no subcommand finding in push_job_branch, an any place" ;;
  *) _e2e_result pass "no subcommand finding in push_job_branch, an any place" ;;
esac
pu_pin_restore bin/_flow_factory_git.py
"$(fe_python)" -I - "$E2E_ACTIVE_PLUGIN/bin/_flow_factory.py" <<'PY' || _flow_assert_fail "$E2E_NAME: cannot rename p1_git and gh_stub"
import sys
p = sys.argv[1]
t = open(p, encoding="utf-8").read()
for name in ("p1_git", "gh_stub"):
    assert t.count(f"def {name}(") == 1
    t = t.replace(f"def {name}(", f"def {name}_gone(")
open(p, "w", encoding="utf-8").write(t)
PY
printf 'plugin for this case: bin/_flow_factory.py with def p1_git( and def gh_stub( renamed def p1_git_gone( and def gh_stub_gone(\n' | _e2e_art
pu_pin_scan
pu_pin_fails "STALE bin/_flow_factory.py p1_git: a named wrapper, but no call in it passes args on"
e2e_expect_line "STALE bin/_flow_factory.py gh_stub: a named argv place, but no call in it needs one"
pu_pin_restore bin/_flow_factory.py
"$(fe_python)" -I - "$E2E_ACTIVE_PLUGIN/bin/_flow_factory_launch.py" <<'PY' || _flow_assert_fail "$E2E_NAME: cannot rename _read_back"
import sys
p = sys.argv[1]
t = open(p, encoding="utf-8").read()
assert t.count("def _read_back(") == 1
open(p, "w", encoding="utf-8").write(t.replace("def _read_back(", "def _read_back_gone("))
PY
printf 'plugin for this case: bin/_flow_factory_launch.py with def _read_back( renamed def _read_back_gone(\n' | _e2e_art
pu_pin_scan
pu_pin_fails "STALE bin/_flow_factory_launch.py Launcher._read_back: a named runner parameter, but no call hands g a wrapper"
pu_pin_restore bin/_flow_factory_launch.py
pu_pin_insert _flow_factory_next.py cmd_next 'for t in (["status"], [url]): pass
for c1 in (["-c", "a=1"], ["-c", "a=2"]): pass
for c2 in (["-c", "b=1"], ["-c", "b=2"]): pass
for c3 in (["-c", "c=1"], ["-c", "c=2"]): pass
for c4 in (["-c", "d=1"], ["-c", "d=2"]): pass
for c5 in (["-c", "e=1"], ["-c", "e=2"]): pass
for c6 in (["-c", "f=1"], ["-c", "f=2"]): pass
cmd = [git] + t + c1 + c2 + c3 + c4 + c5 + c6
ff.run_cmd(cmd, d, env)'
pu_pin_scan
pu_pin_fails "FINDING bin/_flow_factory_next.py:$((PU_LINE + 7)) cmd_next [git] + t + c1 + c2 + c3 + c4 + c5 + c6: $_pu_sub"
fi

# The messages of PU-PIN20 to PU-PIN24, as the header's argv rule states them.
_pu_runner="a program runner held in a value"
_pu_unread="a program runner the scan cannot read"

# pu_pin_case <file> <qualified name> <code> <expected line> — the copy's
# file put back to the shipped one, <code> inserted first in that function,
# the scan run, and <expected line> (with @L@ replaced by the inserted line,
# and @L1@ by the line after it) among its findings.
pu_pin_case() {
  pu_pin_restore "bin/$1"
  pu_pin_insert "$1" "$2" "$3" || return 1
  pu_pin_scan
  local want=${4//@L1@/$((PU_LINE + 1))}
  pu_pin_fails "${want//@L@/$PU_LINE}"
}

# pu_pin_passes <file> <qualified name> <code> — the same, and the scan
# passes.
pu_pin_passes() {
  pu_pin_restore "bin/$1"
  pu_pin_insert "$1" "$2" "$3" || return 1
  pu_pin_scan
  e2e_expect_equal 0 "$E2E_RC" "the scan's exit status"
  e2e_expect_line "result: pass"
}

if pu_run PU-PIN20; then
_flow_test_begin "factory push pin: a runner stored as self.gh or handed to another module's function is read where it is called (PU-PIN20)"
# Source: review round 3 finding r3-pin-held-self-gh on PR #389 (its failing
# inputs: self.gh(['pr', 'mer' + 'ge', '1']) first in Permissions._read and
# gh(['pr', job['verb'], str(n)]) first in read_issue, each a built gh
# subcommand the scan passed) and the argv rule in this block's header (PP17,
# PP19): a runner stored by __init__ as self.<attr> is called as that runner,
# each receiver of a wrapper is a runner parameter, and a runner held in any
# other value, or handed to a function that is not a runner parameter,
# fails. A call <object>.<attr>(...) is a program call when an __init__ of
# a scanned module stores a runner parameter as self.<attr>, or <attr> is
# the name of a method named in WRAPPERS (Pass.gh). The receivers of the
# shipped tree are fissue.Permissions.__init__,
# read_issue, read_unjobbed, _pages, _api and _edits, each taking gh.
pu_pin_new pu-pin20-self-gh "first in the named function: (a) self.gh(['pr', 'mer' + 'ge', '1']) in Permissions._read, (b) gh(['pr', job['verb'], str(n)]) in read_issue, (c) gh(['pr', path, '1']) in _pages, (d) gh(['pr', verb, '1']) in _edits -> the subcommand; (e) h = self.gh in Pass.counts, (f) h = self.gh in Permissions.of, (g) g2 = gh in read_issue, (h) fissue.creation_conditions(self.gh, None) in Pass.counts -> a runner held in a value; (h2) perms.gh(['pr', 'mer' + 'ge', '1']) in read_issue, self.perms.gh([...the same]) in Pass.read_issues and p.gh(['pr', verb, '1']) in read_unjobbed, each a call through an object to an attribute that an __init__ stores from a runner parameter or that names a method wrapper -> the subcommand; (i) def read_unjobbed( renamed def read_unjobbed_gone( -> its runner parameter gh is stale, and the self.gh that _flow_factory_next.py hands to fissue.read_unjobbed is a runner held in a value"
pu_pin_copy
pu_pin_case _flow_factory_issue.py Permissions._read "self.gh(['pr', 'mer' + 'ge', '1'])" \
  "FINDING bin/_flow_factory_issue.py:@L@ Permissions._read 'mer' + 'ge': $_pu_sub"
pu_pin_case _flow_factory_issue.py read_issue "gh(['pr', job['verb'], str(n)])" \
  "FINDING bin/_flow_factory_issue.py:@L@ read_issue job['verb']: $_pu_sub"
pu_pin_case _flow_factory_issue.py _pages "gh(['pr', path, '1'])" \
  "FINDING bin/_flow_factory_issue.py:@L@ _pages path: $_pu_sub"
pu_pin_case _flow_factory_issue.py _edits "gh(['pr', verb, '1'])" \
  "FINDING bin/_flow_factory_issue.py:@L@ _edits verb: $_pu_sub"
pu_pin_case _flow_factory_next.py Pass.counts "h = self.gh" \
  "FINDING bin/_flow_factory_next.py:@L@ Pass.counts self.gh: $_pu_runner"
pu_pin_case _flow_factory_issue.py Permissions.of "h = self.gh" \
  "FINDING bin/_flow_factory_issue.py:@L@ Permissions.of self.gh: $_pu_runner"
pu_pin_case _flow_factory_issue.py read_issue "g2 = gh" \
  "FINDING bin/_flow_factory_issue.py:@L@ read_issue gh: $_pu_runner"
pu_pin_case _flow_factory_next.py Pass.counts "fissue.creation_conditions(self.gh, None)" \
  "FINDING bin/_flow_factory_next.py:@L@ Pass.counts self.gh: $_pu_runner"
pu_pin_case _flow_factory_issue.py read_issue "perms.gh(['pr', 'mer' + 'ge', '1'])" \
  "FINDING bin/_flow_factory_issue.py:@L@ read_issue 'mer' + 'ge': $_pu_sub"
pu_pin_case _flow_factory_next.py Pass.read_issues "self.perms.gh(['pr', 'mer' + 'ge', '1'])" \
  "FINDING bin/_flow_factory_next.py:@L@ Pass.read_issues 'mer' + 'ge': $_pu_sub"
pu_pin_case _flow_factory_issue.py read_unjobbed "p.gh(['pr', verb, '1'])" \
  "FINDING bin/_flow_factory_issue.py:@L@ read_unjobbed verb: $_pu_sub"
pu_pin_restore bin/_flow_factory_next.py
pu_pin_restore bin/_flow_factory_issue.py
"$(fe_python)" -I - "$E2E_ACTIVE_PLUGIN/bin/_flow_factory_issue.py" <<'PY' || _flow_assert_fail "$E2E_NAME: cannot rename read_unjobbed"
import sys
p = sys.argv[1]
t = open(p, encoding="utf-8").read()
assert t.count("def read_unjobbed(") == 1
open(p, "w", encoding="utf-8").write(t.replace("def read_unjobbed(", "def read_unjobbed_gone("))
PY
printf 'plugin for this case: bin/_flow_factory_issue.py with def read_unjobbed( renamed def read_unjobbed_gone(\n' | _e2e_art
_pu_n=$(/usr/bin/grep -n 'fissue.read_unjobbed(self.gh' "$E2E_PLUGIN_DIR/bin/_flow_factory_next.py" | cut -d: -f1)
pu_pin_scan
pu_pin_fails "STALE bin/_flow_factory_issue.py read_unjobbed: a named runner parameter, but no call hands gh a wrapper"
case "$E2E_OUT" in
  *"FINDING bin/_flow_factory_next.py:$_pu_n "*" self.gh: $_pu_runner"*)
    _e2e_result pass "self.gh handed to fissue.read_unjobbed at line $_pu_n is a runner held in a value" ;;
  *) _e2e_result fail "self.gh handed to fissue.read_unjobbed at line $_pu_n is a runner held in a value" ;;
esac
fi

if pu_run PU-PIN21; then
_flow_test_begin "factory push pin: a push defined as a git alias in the argv fails (PU-PIN21)"
# Source: review round 3 finding r3-pin-git-alias-option on PR #389 (its
# failing input git(fdir, ['-c', 'alias.publish=push', 'publish', 'origin',
# 'HEAD']), which the scan passed) and git-config(1): alias.<name> names a
# command, and a value starting with ! runs a shell command; git(1):
# --config-env=<name>=<envvar> takes the value from that environment
# variable. The header's text rule reads the text after alias.<name>= of a
# -c value as a command line; the argv rule needs each -c or --config-env
# value to have a constant key, an alias's -c value to be a constant, and no
# alias to come from --config-env. Must-pass: a -c or --config-env value
# with a constant key other than alias.
pu_pin_new pu-pin21-alias "first in committed_paths: (a) git(fdir, ['-c', 'alias.publish=push', 'publish', 'origin', 'HEAD']), (b) git(fdir, ['-c', 'Alias.p=!git push', 'p']), -> the alias text is not an allowed place; (c) git(fdir, ['--config-env=alias.p=FLOW_X', 'p']) and (c2) git(fdir, ['--config-env', 'alias.p=FLOW_X', 'p']) -> an alias whose text comes from the environment; (d) git(fdir, ['-c', 'alias.p=' + sub, 'p']) and (e) git(fdir, ['-c', key + '=x', 'p']) -> a value the scan cannot read; must pass: (f) git(fdir, ['-c', 'core.hooksPath=' + hooks, 'status']), git(fdir, ['-c', f'user.name={n}', 'status']) and git(fdir, ['--config-env', 'core.editor=FLOW_X', 'status']); (g) git -c alias.p=push p origin appended to bin/flow-goal-record.sh -> a SCRIPT finding"
pu_pin_copy
pu_pin_case _flow_factory_git.py committed_paths "git(fdir, ['-c', 'alias.publish=push', 'publish', 'origin', 'HEAD'])" \
  "FINDING bin/_flow_factory_git.py:@L@ committed_paths 'alias.publish=push': not an allowed place"
pu_pin_case _flow_factory_git.py committed_paths "git(fdir, ['-c', 'Alias.p=!git push', 'p'])" \
  "FINDING bin/_flow_factory_git.py:@L@ committed_paths 'Alias.p=!git push': not an allowed place"
pu_pin_case _flow_factory_git.py committed_paths "git(fdir, ['--config-env=alias.p=FLOW_X', 'p'])" \
  "FINDING bin/_flow_factory_git.py:@L@ committed_paths '--config-env=alias.p=FLOW_X': $_pu_sub"
pu_pin_case _flow_factory_git.py committed_paths "git(fdir, ['--config-env', 'alias.p=FLOW_X', 'p'])" \
  "FINDING bin/_flow_factory_git.py:@L@ committed_paths 'alias.p=FLOW_X': $_pu_sub"
pu_pin_case _flow_factory_git.py committed_paths "git(fdir, ['-c', 'alias.p=' + sub, 'p'])" \
  "FINDING bin/_flow_factory_git.py:@L@ committed_paths 'alias.p=' + sub: $_pu_sub"
pu_pin_case _flow_factory_git.py committed_paths "git(fdir, ['-c', key + '=x', 'p'])" \
  "FINDING bin/_flow_factory_git.py:@L@ committed_paths key + '=x': $_pu_sub"
pu_pin_passes _flow_factory_git.py committed_paths "git(fdir, ['-c', 'core.hooksPath=' + hooks, 'status'])
git(fdir, ['-c', f'user.name={n}', 'status'])
git(fdir, ['--config-env', 'core.editor=FLOW_X', 'status'])"
pu_pin_restore bin/_flow_factory_git.py
_pu_n=$(($(wc -l < "$E2E_PLUGIN_DIR/bin/flow-goal-record.sh") + 1))
printf '%s\n' 'git -c alias.p=push p origin' >> "$E2E_ACTIVE_PLUGIN/bin/flow-goal-record.sh"
printf 'plugin for this case: bin/flow-goal-record.sh with git -c alias.p=push p origin appended at line %s\n' "$_pu_n" | _e2e_art
pu_pin_scan
pu_pin_fails "SCRIPT bin/flow-goal-record.sh:$_pu_n: git -c alias.p=push p origin"
fi

if pu_run PU-PIN22; then
_flow_test_begin "factory push pin: a runner reached through an alias, posix_spawn, getattr or a dynamic import fails (PU-PIN22)"
# Source: review round 3 finding r3-pin-runner-forms-missed on PR #389 (its
# failing inputs os.posix_spawnp('git', [...'pu' + 'sh'...], os.environ),
# sp.run after import subprocess as sp, getattr(subprocess, 'run')(...),
# __import__('subprocess').run(...) and asyncio.create_subprocess_exec, each
# passed by the scan) and the argv rule in this block's header (PP21):
# subprocess and os are read through every name the module imports them as
# (os.posix_spawn's argv is its second argument, Python's os docs); getattr
# on subprocess or os with a name that is not a constant, or that names a
# runner, __import__ and importlib.import_module of a module that is not
# scanned, and asyncio's create_subprocess_* are runners the scan cannot
# read. Must-pass: getattr(os, 'O_NOFOLLOW', 0), getattr(subprocess,
# 'DEVNULL') and importlib.import_module of a scanned module.
pu_pin_new pu-pin22-runner-forms "first in committed_paths: (a) os.posix_spawnp('git', ['git', '-C', fdir, 'pu' + 'sh', 'origin', 'HEAD'], os.environ), (b) os.posix_spawn(g, ['git', verb], {}), (c) import subprocess as sp then sp.run(['git', 'pu' + 'sh']), (d) import os as o2 then o2.execvp('git', ['git', verb]), (e) from os import execvp then execvp('git', ['git', verb]) -> the subcommand; (f) import subprocess as sp then h = sp.run -> a runner held in a value; (g) getattr(subprocess, 'run')(['git', 'pu' + 'sh']), (h) getattr(os, name), (i) __import__('subprocess').run(['git', 'pu' + 'sh']), (j) import importlib then importlib.import_module('subprocess').run(['git', 'pu' + 'sh']), (k) import asyncio then asyncio.create_subprocess_exec('git', 'pu' + 'sh') -> a runner the scan cannot read; must pass: (l) getattr(os, 'O_NOFOLLOW', 0), getattr(subprocess, 'DEVNULL') and importlib.import_module('_flow_factory_jobs'); (m) main's importlib.import_module(name) made a constant scanned module -> its DYNAMIC_IMPORTS entry is stale"
pu_pin_copy
pu_pin_case _flow_factory_git.py committed_paths "os.posix_spawnp('git', ['git', '-C', fdir, 'pu' + 'sh', 'origin', 'HEAD'], os.environ)" \
  "FINDING bin/_flow_factory_git.py:@L@ committed_paths 'pu' + 'sh': $_pu_sub"
pu_pin_case _flow_factory_git.py committed_paths "os.posix_spawn(g, ['git', verb], {})" \
  "FINDING bin/_flow_factory_git.py:@L@ committed_paths verb: $_pu_sub"
pu_pin_case _flow_factory_git.py committed_paths "import subprocess as sp
sp.run(['git', 'pu' + 'sh'])" \
  "FINDING bin/_flow_factory_git.py:@L1@ committed_paths 'pu' + 'sh': $_pu_sub"
pu_pin_case _flow_factory_git.py committed_paths "import os as o2
o2.execvp('git', ['git', verb])" \
  "FINDING bin/_flow_factory_git.py:@L1@ committed_paths verb: $_pu_sub"
pu_pin_case _flow_factory_git.py committed_paths "from os import execvp
execvp('git', ['git', verb])" \
  "FINDING bin/_flow_factory_git.py:@L1@ committed_paths verb: $_pu_sub"
pu_pin_case _flow_factory_git.py committed_paths "import subprocess as sp
h = sp.run" \
  "FINDING bin/_flow_factory_git.py:@L1@ committed_paths sp.run: $_pu_runner"
pu_pin_case _flow_factory_git.py committed_paths "getattr(subprocess, 'run')(['git', 'pu' + 'sh'])" \
  "FINDING bin/_flow_factory_git.py:@L@ committed_paths getattr(subprocess, 'run'): $_pu_unread"
pu_pin_case _flow_factory_git.py committed_paths "getattr(os, name)" \
  "FINDING bin/_flow_factory_git.py:@L@ committed_paths getattr(os, name): $_pu_unread"
pu_pin_case _flow_factory_git.py committed_paths "__import__('subprocess').run(['git', 'pu' + 'sh'])" \
  "FINDING bin/_flow_factory_git.py:@L@ committed_paths __import__('subprocess'): $_pu_unread"
pu_pin_case _flow_factory_git.py committed_paths "import importlib
importlib.import_module('subprocess').run(['git', 'pu' + 'sh'])" \
  "FINDING bin/_flow_factory_git.py:@L1@ committed_paths importlib.import_module('subprocess'): $_pu_unread"
pu_pin_case _flow_factory_git.py committed_paths "import asyncio
asyncio.create_subprocess_exec('git', 'pu' + 'sh')" \
  "FINDING bin/_flow_factory_git.py:@L1@ committed_paths asyncio.create_subprocess_exec: $_pu_unread"
pu_pin_passes _flow_factory_git.py committed_paths "x = getattr(os, 'O_NOFOLLOW', 0)
y = getattr(subprocess, 'DEVNULL')
import importlib
z = importlib.import_module('_flow_factory_jobs')"
pu_pin_restore bin/_flow_factory_git.py
"$(fe_python)" -I - "$E2E_ACTIVE_PLUGIN/bin/_flow_factory.py" <<'PY' || _flow_assert_fail "$E2E_NAME: cannot change main's import"
import sys
p = sys.argv[1]
t = open(p, encoding="utf-8").read()
assert t.count("importlib.import_module(name)") == 1
open(p, "w", encoding="utf-8").write(t.replace("importlib.import_module(name)", "importlib.import_module('_flow_factory_jobs')"))
PY
printf 'plugin for this case: bin/_flow_factory.py with importlib.import_module(name) in main made importlib.import_module(%s)\n' "'_flow_factory_jobs'" | _e2e_art
pu_pin_scan
pu_pin_fails "STALE bin/_flow_factory.py main: a named dynamic import, but no call in it needs one"
fi

if pu_run PU-PIN23; then
_flow_test_begin "factory push pin: git run through a carrier program or sh -c is read past the carrier (PU-PIN23)"
# Source: review round 3 finding r3-pin-carrier-programs on PR #389 (its
# failing inputs subprocess.run(['env', 'git', verb]), (['timeout', '60',
# 'git', verb]) and (['sh', '-c', 'git ' + verb]), each passed by the scan)
# and the argv rule in this block's header (PP22): a carrier's options and
# operands are skipped (env(1): NAME=VALUE and -u NAME; timeout(1): options
# and a duration; nice(1): -n N; stdbuf(1): -oL; sudo(8): -u USER; xargs(1),
# which adds the input's words to the command, so git or gh after xargs has
# no subcommand the scan can read), and the argv is read from the program
# they run; sh -c or bash -lc needs a constant script. Must-pass: a constant
# subcommand behind a carrier, a carrier that runs another program, and a
# constant sh -c script with no push.
pu_pin_new pu-pin23-carriers "first in committed_paths: subprocess.run(<argv>) with <argv> each of ['env', 'git', verb], ['timeout', '60', 'git', verb], ['env', '-u', 'X', 'A=1', 'nice', '-n', '5', 'git', verb], [tools['timeout'], '--kill-after=5', '60', 'git', verb], ['sudo', '-u', 'u', 'nohup', 'stdbuf', '-oL', 'git', verb] -> verb; ['env', x, 'git', 'status'] -> x; ['sh', '-c', 'git ' + verb] -> 'git ' + verb; ['bash', '-lc', script] -> script; ['xargs', '-0', 'git'] -> the argv; ['timeout', '60', 'sh', '-c', 'git push'] -> 'git push' not an allowed place; must pass: ['timeout', '60', 'git', 'status'], ['nice', '-n', str(n), 'git', 'status'], ['env', 'A=1', 'python3', path] and ['sh', '-c', 'echo hi']"
pu_pin_copy
for _pu_argv in "['env', 'git', verb]" "['timeout', '60', 'git', verb]" \
    "['env', '-u', 'X', 'A=1', 'nice', '-n', '5', 'git', verb]" \
    "[tools['timeout'], '--kill-after=5', '60', 'git', verb]" \
    "['sudo', '-u', 'u', 'nohup', 'stdbuf', '-oL', 'git', verb]"; do
  pu_pin_case _flow_factory_git.py committed_paths "subprocess.run($_pu_argv)" \
    "FINDING bin/_flow_factory_git.py:@L@ committed_paths verb: $_pu_sub"
done
pu_pin_case _flow_factory_git.py committed_paths "subprocess.run(['env', x, 'git', 'status'])" \
  "FINDING bin/_flow_factory_git.py:@L@ committed_paths x: $_pu_sub"
pu_pin_case _flow_factory_git.py committed_paths "subprocess.run(['sh', '-c', 'git ' + verb])" \
  "FINDING bin/_flow_factory_git.py:@L@ committed_paths 'git ' + verb: $_pu_sub"
pu_pin_case _flow_factory_git.py committed_paths "subprocess.run(['bash', '-lc', script])" \
  "FINDING bin/_flow_factory_git.py:@L@ committed_paths script: $_pu_sub"
pu_pin_case _flow_factory_git.py committed_paths "subprocess.run(['xargs', '-0', 'git'])" \
  "FINDING bin/_flow_factory_git.py:@L@ committed_paths ['xargs', '-0', 'git']: $_pu_sub"
pu_pin_case _flow_factory_git.py committed_paths "subprocess.run(['timeout', '60', 'sh', '-c', 'git push'])" \
  "FINDING bin/_flow_factory_git.py:@L@ committed_paths 'git push': not an allowed place"
pu_pin_passes _flow_factory_git.py committed_paths "subprocess.run(['timeout', '60', 'git', 'status'])
subprocess.run(['nice', '-n', str(n), 'git', 'status'])
subprocess.run(['env', 'A=1', 'python3', path])
subprocess.run(['sh', '-c', 'echo hi'])"
fi

if pu_run PU-PIN24; then
_flow_test_begin "factory push pin: a program call in a lambda fails at its line, and a lambda that runs a program is a runner held in a value (PU-PIN24)"
# Source: review round 3 finding r3-pin-lambda-crash on PR #389 (its failing
# input r = lambda a: subprocess.run(a) then r(['git', 'pu' + 'sh']), which
# stopped the scan with exit 3) and the argv rule in this block's header
# (PP17, PP23): the lambda's parameter is a part the scan cannot read, so the
# call fails at its line, and the lambda holds a runner in a value.
pu_pin_new pu-pin24-lambda "first in committed_paths: (a) r = lambda a: subprocess.run(a) then r(['git', 'pu' + 'sh']) -> exit 1, no scan error, the subcommand a and the lambda held in a value; (b) r2 = lambda: git(fdir, ['status'], main) -> the lambda held in a value only"
pu_pin_copy
pu_pin_case _flow_factory_git.py committed_paths "r = lambda a: subprocess.run(a)
r(['git', 'pu' + 'sh'])" \
  "FINDING bin/_flow_factory_git.py:@L@ committed_paths a: $_pu_sub"
e2e_expect_line "FINDING bin/_flow_factory_git.py:$PU_LINE committed_paths lambda a: subprocess.run(a): $_pu_runner"
case "$E2E_OUT" in
  *"scan error"*) _e2e_result fail "the scan ran to its end, with no scan error" ;;
  *) _e2e_result pass "the scan ran to its end, with no scan error" ;;
esac
pu_pin_case _flow_factory_git.py committed_paths "r2 = lambda: git(fdir, ['status'], main)" \
  "FINDING bin/_flow_factory_git.py:@L@ committed_paths lambda: git(fdir, ['status'], main): $_pu_runner"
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
