# shellcheck shell=bash
# flow-test: alone
# flow-test: own-part
# The diff categories and the review route (phase 1f, #359; design-step F-04
# and F-05, spec.md "Interface contracts" and the risk map row "what can
# lighten the route"): bin/_flow_factory_categories.py's categories(),
# route() and route_env_text(), and the gate's category step in
# bin/_flow_factory_gate.py.
#
# RT-C scenarios call categories() directly on a scratch repository: the base
# B is the main checkout's refs/remotes/origin/main, the head H is a commit of
# the job clone, and both are read through fgit.main_view, as the gate reads
# them. RT-G scenarios run a real gate directive through the launcher
# (flow-factory.sh launch) with the srt stand-in, a local bare origin and a
# plugin copy whose flow-risk-check.sh prints RISK=normal. RT-R scenarios
# call route() and route_env_text() on gate records written by hand.
#
# Ways it can be wrong, written down before the checks:
#   RT-F1  a helper that hangs makes the gate wait for its whole run
#          deadline (RT-C5d)
#   RT-F2  a helper killed at its limit leaves a process it started running
#          (RT-C5d)
#   RT-F3  flow-contract-files.sh's exit 0 is read as a migration hit, so an
#          openapi.yaml change raises the route to medium (RT-C4)
#   RT-F4  the helper's migration lines are not read (only the globs), or the
#          changed paths never reach its standard input (RT-C4)
#   RT-F5  flow-contract-files.sh's exit 1 (no contract file) is read as a
#          failure (RT-C4)
#   RT-F6  a gate record without categories is read as "no category hit",
#          a lighter route than no record at all (RT-R11)
#   RT-F7  a missing spec_risk is read as normal (RT-R12)
#   RT-F8  a category is read from the job clone or from the main checkout's
#          working tree instead of the committed M..H (RT-C11)
#   RT-F9  a helper runs from the main checkout's copy (in this repository
#          plugins/flow/bin is branch content at H) instead of the engine's
#          install (RT-C5c)
#   RT-F10 "unavailable" is read as no hit (RT-C5b, RT-R5b)
#   RT-F11 a CODEOWNERS rule with ! or \ is translated instead of skipped,
#          or the wrong CODEOWNERS file is read (RT-C7)
#   RT-F12 a reused gate record keeps its old categories after authPaths
#          changed (RT-G2)
#   RT-F13 low is given while a category is unavailable (RT-R5b)
#   RT-F14 intake risk text or intake surfaces lower the route, or any intake
#          surface counts as ui or security (RT-R6)
#   RT-F15 the maximum with the previous route is taken per route, not per
#          axis (RT-R9)
#   RT-F16 the models do not follow the level after the maximum (RT-R9)
#   RT-F17 security is raised by auth only, not by dependency (RT-R5)
#   RT-F17b a submodule change (a gitlink added or removed, or .gitmodules)
#          gives no dependency hit, since flow-dep-diff.sh reads neither
#          (RT-C5e)
#   RT-F18 auth misses a stem (authentication), a word inside a
#          camelCase, letter-and-digit or capital-run segment (AuthService,
#          v2auth, HTTPAuth), a word set off by punctuation other than
#          . _ - ((auth), @auth, [auth], {auth}, ~session), a plural
#          acronym the capital-run split cuts (ACLs, verifyJWTs), or a set
#          word (tokens); or it hits author, a set word as a prefix
#          (tokenizer), an acronym that only starts with a set word (ACLU)
#          or a stem inside a word (obsession); or it ignores authPaths
#          from B or from the user file (RT-C3, RT-C3b)
#   RT-F19 a top-level package.json, or a script gate.commands names, is not
#          a gate-config hit (RT-C9)
#   RT-F20 a gate that stops at the protected check still computes
#          categories (RT-G3)
#   RT-F21 the gate counts a review valid at H by round and head only,
#          so a low-route review that fixed forward into an auth path
#          reaches sync instead of review (RT-K1, plan W4-1)
#
# The launch step's writers and row 22's writer (plan W6-1), written down
# before the code:
#   - PR_HEAD_OID taken from the newest gate record instead of job.head_sha
#     (RT-L3), or a launch that waits for a gate record at the head (RT-L2)
#   - the route read from job.gate, or from round 0's record of a head
#     gated again in a later round (RT-K2)
#   - the route not raised to the round's latest review entry (RT-K1b)
#   - a review's route file left in J/in-copies and copied to a rework's
#     in/, or a route file written for rework (RT-L3, RT-L6)
#   - an item matched as engine-posted across endpoints, an untrusted item
#     listed, or a reply listed as a reply target (RT-L6)
#   - some launch files written before a later read fails (RT-L7, RT-L8)
#   - the cycles counted from the wrong ledger entries (RT-L4); the base
#     taken from the main checkout while a gate record exists (RT-L5), the
#     main checkout's base ref read without the pass's fetch (RT-L5b), or
#     a base made up when there is neither (RT-L5c)
#   - row 22's effect failing on a job with no PR or no head, or a launch
#     that reads the lists for PR None or tests pr only (RT-L9)
#   - the engine-written route not reaching the review's dispatch lines
#     (RT-F1, RT-F2)
#
# Expected values come from design-step F-04 (the lists), F-05 (the route,
# its axes and route.env's key order), the user's answer Q1 (the levels and
# the default models haiku, sonnet, opus and strongest opus) and spec.md;
# the inputs of the dependency cases come from bin/flow-dep-diff.sh:14-45.
# None is taken from the code's output.
#
# RT_ONLY="<id> <id> ..." runs only those scenarios; an id that names no
# scenario fails the file.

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

# RT_ONLY="<id> <id> ..." runs only those scenarios; an id that names no
# scenario fails the file.
_rt_ran=" "
rt_run() {
  [ -z "${RT_ONLY:-}" ] || case " $RT_ONLY " in *" $1 "*) ;; *) return 1 ;; esac
  _rt_ran="$_rt_ran$1 "
}

# ---------------------------------------------------------------- helpers

# rt_setup <name> [B settings JSON] [shell run in the main checkout before
# the base commit] — a main checkout whose base commit B holds a.txt (and the
# settings file .claude/settings.flow.json when given, and whatever the shell
# text wrote), its local bare origin, and job issue-7 in build with its clone
# at B. Sets RT_F, RT_C and RT_MAIN.
rt_setup() {
  fe_new "$1"
  e2e_repo main
  if [ -n "${2:-}" ]; then
    mkdir -p "$E2E_REPO/.claude" && printf '%s\n' "$2" > "$E2E_REPO/.claude/settings.flow.json"
  fi
  if [ -n "${3:-}" ]; then
    _fe_in_scratch sh -c "$3" || _e2e_result fail "rt_setup: the base files"
  fi
  _fe_in_scratch sh -c 'printf "one\n" > a.txt && git add -A && git commit -q -m base' \
    || _e2e_result fail "rt_setup: the base commit"
  RT_F=$(fe_factory_dir)
  mkdir -p "$RT_F" && printf '*\n' > "$RT_F/.gitignore"
  fe_origin_local
  fe_job 7 build
  fe_job_clone 7
  RT_MAIN=$(cd "$E2E_REPO" && pwd -P)
  RT_C=$(jq -r .worktree "$RT_F/jobs/issue-7/job.json")
}

# rt_py <statements> — fe_py with these names: P (Paths), job, F, C, MAIN, E;
# case(files, gone=()) resets the clone to B, writes {path: text}, commits,
# and returns (view, M) from main_view and the gate's _committed; cats(view,
# M, level='normal', gs=None) calls categories() with diff_risk {level} and
# gate_settings at B; show(label, out, names) prints "<label> <name> <hit>
# [<paths>]" per category; one(out, name) is that category's entry.
rt_py() {
  fe_py "import json, os, subprocess, sys, time
import _flow_factory as ff
import _flow_factory_git as g
import _flow_factory_gate as gate
import _flow_factory_jobs as jobs
import _flow_factory_tiers as tiers
F, C, MAIN, E = '$RT_F', '$RT_C', '$RT_MAIN', '$E2E_DIR'
P = jobs.Paths(MAIN, F, '$E2E_ACTIVE_PLUGIN')
job = json.load(open(os.path.join(F, 'jobs', 'issue-7', 'job.json'), encoding='utf-8'))
REAL = g.real_git()
ENV = dict(os.environ, GIT_AUTHOR_NAME='w', GIT_AUTHOR_EMAIL='w@example.invalid',
           GIT_COMMITTER_NAME='w', GIT_COMMITTER_EMAIL='w@example.invalid')
def cgit(*a):
    return subprocess.run([REAL, *a], cwd=C, env=ENV, capture_output=True, text=True, check=True).stdout.strip()
B0 = subprocess.run([REAL, 'rev-parse', 'refs/remotes/origin/main'], cwd=MAIN, capture_output=True,
                    text=True, check=True).stdout.strip()
def write(root, files):
    for p, t in files.items():
        full = os.path.join(root, p)
        os.makedirs(os.path.dirname(full), exist_ok=True)
        with open(full, 'w', encoding='utf-8') as f:
            f.write(t)
def commit(files, gone=()):
    write(C, files)
    for p in gone:
        os.remove(os.path.join(C, p))
    cgit('add', '-A')
    cgit('commit', '-q', '-m', 'case')
def case(files, gone=()):
    cgit('reset', '-q', '--hard', B0)
    commit(files, gone)
    v = g.main_view(F, job, P)
    m, _ = gate._committed(F, MAIN, v['base_sha'], v['head_sha'])
    return v, m
def cats(v, m, level='normal', gs=None):
    import _flow_factory_categories as fcat
    gs = gs if gs is not None else tiers.gate_settings(P, v['base_sha'])
    return fcat.categories(P, job, v, m, {'level': level}, gs)
def show(label, out, names):
    for c in out:
        if c['name'] in names:
            print('%s %s %s [%s]' % (label, c['name'], json.dumps(c['hit']), ','.join(c['paths'])))
def one(out, name):
    return [c for c in out if c['name'] == name][0]
$1"
}

# ---------------------------------------------------------------- RT-C1

if rt_run RT-C1; then
_flow_test_begin "factory route: a workflow file is a ci hit; docs alone is not (RT-C1)"
# Source: design-step F-04 ci list (.github/workflows/**).
rt_setup rt-c1-ci
e2e_describe "H changes .github/workflows/ci.yml; then H changes docs/a.md alone"
rt_py "v, m = case({'.github/workflows/ci.yml': 'on: push\n'})
show('c1-workflow', cats(v, m), ['ci'])
v, m = case({'docs/a.md': 'a\n'})
show('c1-docs', cats(v, m), ['ci'])"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "c1-workflow ci true [.github/workflows/ci.yml]"
e2e_expect_line "c1-docs ci false []"
fi

# ---------------------------------------------------------------- RT-C2

if rt_run RT-C2; then
_flow_test_begin "factory route: a nested Dockerfile and a .tf file are deploy hits, and so are the wider compose, Dockerfile and cluster spellings (RT-C2)"
# Source: design-step F-04 deploy list (**/Dockerfile, **/*.tf), widened in
# review round 1 (CAT-3) with **/docker-compose*.y*ml, **/compose*.y*ml,
# **/Dockerfile.*, **/*.dockerfile, **/k8s/**, **/kubernetes/**, **/helm/**
# and **/charts/**. Each path of the second case is matched by one of those
# only, none by the list before it. Review round 2 (lead decision CAT-R2-3)
# gave every entry that matched only at the top a **/ form too, and added
# **/*.tfvars: each path of the third case sits below the top (or is a
# .tfvars file), so only those forms match it.
rt_setup rt-c2-deploy
e2e_describe "H changes deploy/Dockerfile and infra/main.tf; then H changes docker-compose.yaml, services/api/compose.prod.yml, Dockerfile.prod, build/app.dockerfile, infra/k8s/deploy.yaml, ops/kubernetes/svc.yaml, ops/helm/values.yaml and ops/charts/c.yaml; then H changes svc/Procfile, svc/fly.toml, apps/web/vercel.json, site/netlify.toml, fn/serverless.yml, gae/app.yaml, ops/terraform/vars.hcl and infra/prod.tfvars"
rt_py "v, m = case({'deploy/Dockerfile': 'FROM scratch\n', 'infra/main.tf': 'x = 1\n'})
show('c2', cats(v, m), ['deploy'])
v, m = case({'docker-compose.yaml': 'x\n', 'services/api/compose.prod.yml': 'x\n', 'Dockerfile.prod': 'x\n',
    'build/app.dockerfile': 'x\n', 'infra/k8s/deploy.yaml': 'x\n', 'ops/kubernetes/svc.yaml': 'x\n',
    'ops/helm/values.yaml': 'x\n', 'ops/charts/c.yaml': 'x\n'})
show('c2-wide', cats(v, m), ['deploy'])
v, m = case({'svc/Procfile': 'x\n', 'svc/fly.toml': 'x\n', 'apps/web/vercel.json': '{}\n', 'site/netlify.toml': 'x\n',
    'fn/serverless.yml': 'x\n', 'gae/app.yaml': 'x\n', 'ops/terraform/vars.hcl': 'x\n', 'infra/prod.tfvars': 'x\n'})
show('c2-nested', cats(v, m), ['deploy'])"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "c2 deploy true [deploy/Dockerfile,infra/main.tf]"
e2e_expect_line "c2-wide deploy true [Dockerfile.prod,build/app.dockerfile,docker-compose.yaml,infra/k8s/deploy.yaml,ops/charts/c.yaml,ops/helm/values.yaml,ops/kubernetes/svc.yaml,services/api/compose.prod.yml]"
e2e_expect_line "c2-nested deploy true [apps/web/vercel.json,fn/serverless.yml,gae/app.yaml,infra/prod.tfvars,ops/terraform/vars.hcl,site/netlify.toml,svc/Procfile,svc/fly.toml]"
fi

# ---------------------------------------------------------------- RT-C3

if rt_run RT-C3; then
_flow_test_begin "factory route: auth matches a word of a path segment, split at any run of characters that are not letters or digits and at case and digit changes, by set word or stem (RT-C3)"
# Source: design-step F-04 auth as the lead decided it in review round 1
# (CAT-1): each path segment is split at . _ -, at a lower-case letter
# followed by an upper-case one, and where letters and digits meet, then
# case-folded; a word hits when it is a set word (token, tokens, secret and
# secrets among them) or starts with auth, oauth, passw, credential,
# permission, login, logout or session, except author, authors, authored,
# authoring and authorship. The hit paths need, between them, each rule: a
# stem alone (authentication, authorization, authenticate, passwordless,
# AuthService, OAuth2), the case splits (UserAuth, userSession, and the
# capital run before a word in HTTPAuth and JWTToken: no stem starts the
# folded segment), the digit splits (v2auth, jwt2), a new set word
# (tokens, secrets) and the old whole-word rule (Auth_Service). Each miss is
# one the rule must leave out: the five author words, a set word as a
# prefix only (tokenizer, secretary) and a stem inside a word (obsession).
# Review round 2 (lead decisions CAT-R2-1 and CAT-R2-2): a segment also
# splits at every run of characters that are not letters or digits, so the
# route-group, parallel-route and dynamic folder spellings ((auth), (login),
# @auth, [auth]) and {auth} and ~session hit; and a segment hits when the
# split with the capital-run rule or the split without it gives an auth
# word, with acls and jwts (the plurals of the set words acl and jwt) set
# words too, so ACLs, manageACLs and verifyJWTs hit while HTTPAuth and
# JWTToken still do. The new misses: an author word or a set-word prefix
# inside punctuation ((author), [tokenizer]) and an acronym that only starts
# with a set word (ACLU).
rt_setup rt-c3-auth-segment
e2e_describe "H changes twenty-four paths the auth rule names; then H changes eleven paths none names"
rt_py "v, m = case({'src/Auth_Service/x.py': 'x\n', 'src/authentication/service.py': 'x\n', 'lib/authorization.rb': 'x\n',
    'app/middleware/authenticate.js': 'x\n', 'src/services/AuthService.ts': 'x\n', 'src/UserAuth.ts': 'x\n',
    'lib/userSession.js': 'x\n', 'lib/v2auth/x.py': 'x\n', 'lib/OAuth2/x.py': 'x\n', 'api/tokens/refresh.go': 'x\n',
    'config/secrets.yml': 'x\n', 'lib/passwordless.py': 'x\n', 'lib/jwt2/x.py': 'x\n',
    'src/HTTPAuth/x.py': 'x\n', 'lib/JWTToken.ts': 'x\n', 'app/(auth)/layout.tsx': 'x\n', 'app/@auth/page.tsx': 'x\n',
    'routes/[auth]/x.ts': 'x\n', 'src/{auth}/x.ts': 'x\n', 'src/~session/x.ts': 'x\n', 'app/(login)/a.tsx': 'x\n',
    'src/ACLs.ts': 'x\n', 'src/manageACLs.py': 'x\n', 'api/verifyJWTs.ts': 'x\n'})
show('c3-hit', cats(v, m), ['auth'])
v, m = case({'docs/author.md': 'a\n', 'docs/authors/a.md': 'a\n', 'lib/authored.py': 'a\n', 'src/authoring/a.py': 'a\n',
    'docs/authorship.md': 'a\n', 'src/tokenizer/a.py': 'a\n', 'lib/secretary.py': 'a\n', 'docs/obsession.md': 'a\n',
    'docs/(author)/a.md': 'a\n', 'src/[tokenizer]/a.py': 'a\n', 'lib/ACLU/x.py': 'a\n'})
show('c3-miss', cats(v, m), ['auth'])"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "c3-hit auth true [api/tokens/refresh.go,api/verifyJWTs.ts,app/(auth)/layout.tsx,app/(login)/a.tsx,app/@auth/page.tsx,app/middleware/authenticate.js,config/secrets.yml,lib/JWTToken.ts,lib/OAuth2/x.py,lib/authorization.rb,lib/jwt2/x.py,lib/passwordless.py,lib/userSession.js,lib/v2auth/x.py,routes/[auth]/x.ts,src/ACLs.ts,src/Auth_Service/x.py,src/HTTPAuth/x.py,src/UserAuth.ts,src/authentication/service.py,src/manageACLs.py,src/services/AuthService.ts,src/{auth}/x.ts,src/~session/x.ts]"
e2e_expect_line "c3-miss auth false []"
fi

# ---------------------------------------------------------------- RT-C3b

if rt_run RT-C3b; then
_flow_test_begin "factory route: authPaths at B and in the user file both make auth hits (RT-C3b)"
# Source: design-step F-04 (authPaths read at B and the user file, union).
rt_setup rt-c3b-auth-paths '{"flow":{"factory":{"authPaths":["billing/**"]}}}'
e2e_user_settings '{"flow":{"factory":{"authPaths":["admin/**"]}}}'
e2e_describe "authPaths [billing/**] at B, [admin/**] in the user file; H changes billing/x.py and admin/y.py"
rt_py "v, m = case({'billing/x.py': 'x\n', 'admin/y.py': 'y\n'})
show('c3b', cats(v, m), ['auth'])"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "c3b auth true [admin/y.py,billing/x.py]"
fi

# ---------------------------------------------------------------- RT-C4

if rt_run RT-C4; then
_flow_test_begin "factory route: migration comes from the globs and the helper's migration lines, not its exit 0; exit 1 is no hit (RT-C4)"
# Source: design-step F-04 migration; bin/flow-contract-files.sh:31-36 (exit 0
# at least one contract file, exit 1 none) and :67-68 (openapi.yaml is kind
# openapi).
rt_setup rt-c4-migration
e2e_describe "shipped helper: db/migrations/0001.sql, api/openapi.yaml, docs/a.md, then Flyway and Alembic migration paths; a copy printing a migration line per input line: db/schema_change.sql; a copy exiting 3: docs/a.md"
rt_py "v, m = case({'db/migrations/0001.sql': 'create table t();\n'})
show('c4-glob', cats(v, m), ['migration'])
v, m = case({'api/openapi.yaml': 'openapi: 3.0.0\n'})
show('c4-openapi', cats(v, m), ['migration'])
v, m = case({'docs/a.md': 'a\n'})
show('c4-none', cats(v, m), ['migration'])
v, m = case({'src/main/resources/db/migration/V2__add_col.sql': 'alter table t;\n', 'alembic/versions/abc_add.py': 'x\n'})
show('c4-wide', cats(v, m), ['migration'])"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status (shipped helper)"
e2e_expect_line "c4-glob migration true [db/migrations/0001.sql]"
# Source: the migration globs widened in review round 1 (CAT-3) with
# **/migration/** (Flyway's db/migration) and **/alembic/versions/**.
e2e_expect_line "c4-wide migration true [alembic/versions/abc_add.py,src/main/resources/db/migration/V2__add_col.sql]"
e2e_expect_line "c4-openapi migration false []"
e2e_expect_line "c4-none migration false []"
e2e_plugin_copy bin/flow-contract-files.sh '#!/bin/sh
while IFS= read -r line; do printf "CONTRACT_FILE=%s|migration\n" "$line"; done
exit 0'
rt_py "v, m = case({'db/schema_change.sql': 'alter table t;\n'})
show('c4-lines', cats(v, m), ['migration'])"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status (the copy with migration lines)"
e2e_expect_line "c4-lines migration true [db/schema_change.sql]"
e2e_plugin_copy bin/flow-contract-files.sh '#!/bin/sh
exit 3'
rt_py "v, m = case({'docs/a.md': 'a\n'})
show('c4-exit3', cats(v, m), ['migration'])"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status (the copy exiting 3)"
e2e_expect_line 'c4-exit3 migration "unavailable" []'
fi

# ---------------------------------------------------------------- RT-C5

if rt_run RT-C5; then
_flow_test_begin "factory route: each of the four DEP lines is a dependency hit naming the line (RT-C5)"
# Source: design-step F-04 dependency (DEP_ADDED, DEP_CHANGED,
# DEP_INSTALL_HOOK, DEP_REPLACED); inputs from bin/flow-dep-diff.sh:14-45.
rt_setup rt-c5-dependency "" 'printf "{\"dependencies\":{\"left-pad\":\"1.3.0\"}}\n" > package.json'
e2e_describe "B's package.json holds left-pad 1.3.0; H adds right-pad; H bumps left-pad; H adds a package-lock.json with an install script; H adds a requirements.txt git URL"
rt_py "cases = [
    ('added', 'DEP_ADDED=', {'package.json': '{\"dependencies\":{\"left-pad\":\"1.3.0\",\"right-pad\":\"1.0.0\"}}\n'}),
    ('changed', 'DEP_CHANGED=', {'package.json': '{\"dependencies\":{\"left-pad\":\"1.3.1\"}}\n'}),
    ('hook', 'DEP_INSTALL_HOOK=', {'package-lock.json': '{\"lockfileVersion\":3,\"packages\":{\"\":{\"name\":\"x\"},\"node_modules/esbuild\":{\"version\":\"0.20.0\",\"hasInstallScript\":true}}}\n'}),
    ('replaced', 'DEP_REPLACED=', {'requirements.txt': 'git+https://example.invalid/x.git#egg=x\n'}),
]
for label, line, files in cases:
    v, m = case(files)
    c = one(cats(v, m), 'dependency')
    print('c5-%s hit %s detail-names-line %s' % (label, json.dumps(c['hit']), 'yes' if line in c['detail'] else 'no'))"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "c5-added hit true detail-names-line yes"
e2e_expect_line "c5-changed hit true detail-names-line yes"
e2e_expect_line "c5-hook hit true detail-names-line yes"
e2e_expect_line "c5-replaced hit true detail-names-line yes"
fi

# ---------------------------------------------------------------- RT-C5b

if rt_run RT-C5b; then
_flow_test_begin "factory route: flow-dep-diff.sh printing STATE=unavailable, or exiting 2, is unavailable (RT-C5b)"
# Source: design-step F-04 dependency (STATE=unavailable or a failed run is
# "unavailable").
rt_setup rt-c5b-dep-unavailable
e2e_describe "a copy printing STATE=unavailable (exit 0); then a copy exiting 2; H adds a package.json each time"
e2e_plugin_copy bin/flow-dep-diff.sh '#!/bin/sh
echo STATE=unavailable
echo REASON=stand-in
echo MANIFESTS_EXAMINED=0
exit 0'
rt_py "v, m = case({'package.json': '{\"dependencies\":{\"a\":\"1.0.0\"}}\n'})
show('c5b-state', cats(v, m), ['dependency'])"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status (STATE=unavailable)"
e2e_expect_line 'c5b-state dependency "unavailable" []'
e2e_plugin_copy bin/flow-dep-diff.sh '#!/bin/sh
exit 2'
rt_py "v, m = case({'package.json': '{\"dependencies\":{\"a\":\"1.0.0\"}}\n'})
show('c5b-exit2', cats(v, m), ['dependency'])"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status (exit 2)"
e2e_expect_line 'c5b-exit2 dependency "unavailable" []'
fi

# ---------------------------------------------------------------- RT-C5c

if rt_run RT-C5c; then
_flow_test_begin "factory route: flow-dep-diff.sh runs from the engine's install, not the main checkout's copy (RT-C5c)"
# Source: design-step F-04 ("Both helpers run from the engine's install,
# never from a copy in the main checkout").
rt_setup rt-c5c-install-helper
e2e_describe "H commits plugins/flow/bin/flow-dep-diff.sh printing a DEP_ADDED line, and the main checkout's working tree holds the same file; the engine's helper sees no manifest"
RT_FAKE='#!/bin/sh
echo STATE=ok
echo MANIFESTS_EXAMINED=1
echo "DEP_ADDED=evil@1.0.0 manifest=package.json:1"
exit 0'
mkdir -p "$E2E_REPO/plugins/flow/bin" && printf '%s\n' "$RT_FAKE" > "$E2E_REPO/plugins/flow/bin/flow-dep-diff.sh" \
  && chmod +x "$E2E_REPO/plugins/flow/bin/flow-dep-diff.sh"
rt_py "v, m = case({'plugins/flow/bin/flow-dep-diff.sh': '''$RT_FAKE
'''})
os.chmod(os.path.join(C, 'plugins/flow/bin/flow-dep-diff.sh'), 0o755)
show('c5c', cats(v, m), ['dependency'])"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "c5c dependency false []"
fi

# ---------------------------------------------------------------- RT-C5d

if rt_run RT-C5d; then
_flow_test_begin "factory route: a hung helper is killed at HELPER_SECONDS with the processes it started (RT-C5d)"
# Source: design-step F-04 (the limit is the smaller of HELPER_SECONDS and
# the time left; at the limit ff.kill_group kills the helper's group; a
# helper killed at its limit gives "unavailable").
rt_setup rt-c5d-hung-helper
e2e_describe "a copy of flow-dep-diff.sh starts sleep 30 in the background, writes its pid to child.pid in the scenario folder, and waits; HELPER_SECONDS = 2"
e2e_plugin_copy bin/flow-dep-diff.sh "#!/bin/sh
sleep 30 &
echo \$! > '$E2E_DIR/child.pid'
wait"
rt_py "import _flow_factory_categories as fcat
fcat.HELPER_SECONDS = 2
v, m = case({'package.json': '{\"dependencies\":{\"a\":\"1.0.0\"}}\n'})
start = time.monotonic()
out = cats(v, m)
took = time.monotonic() - start
show('c5d', out, ['dependency'])
print('c5d returned in under 10 s: %s' % ('yes' if took < 10 else 'no'))
pid = int(open(os.path.join(E, 'child.pid')).read().strip())
alive = True
for _ in range(40):
    try:
        os.kill(pid, 0)
    except OSError:
        alive = False
        break
    time.sleep(0.05)
print('c5d child alive after the call: %s' % ('yes' if alive else 'no'))
if alive:
    os.kill(pid, 9)"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line 'c5d dependency "unavailable" []'
e2e_expect_line "c5d returned in under 10 s: yes"
e2e_expect_line "c5d child alive after the call: no"
fi

# ---------------------------------------------------------------- RT-C5e

if rt_run RT-C5e; then
_flow_test_begin "factory route: a submodule entry added or removed, or a .gitmodules change, is a dependency hit (RT-C5e)"
# Source: the dependency category as the lead decided it in review round 1
# (CAT-2): a change whose old or new mode is 160000 (a gitlink), or any
# change to .gitmodules, is a dependency hit with those paths in the entry's
# paths. flow-dep-diff.sh reads neither (STATE=none), so only that rule can
# give these hits. Each case changes one thing; its diff-tree modes are
# printed so the artifact shows which side holds 160000.
rt_setup rt-c5e-gitlink
e2e_describe "H adds a gitlink vendor/lib; then H changes .gitmodules alone; then, with a gitlink vendor/lib at B, H removes it"
RT_GL_PY="def gitlink_case(add=None, remove=None):
    cgit('reset', '-q', '--hard', B0)
    if add:
        cgit('update-index', '--add', '--cacheinfo', '160000,%s,%s' % ('2' * 40, add))
        os.makedirs(os.path.join(C, add), exist_ok=True)
    if remove:
        cgit('rm', '-q', '--cached', remove)
    cgit('commit', '-q', '-m', 'case')
    v = g.main_view(F, job, P)
    m, changes = gate._committed(F, MAIN, v['base_sha'], v['head_sha'])
    for om, nm, st, raw in changes:
        print('modes %s %s %s %s' % (os.fsdecode(raw), om, nm, st))
    return v, m"
rt_py "$RT_GL_PY
v, m = gitlink_case(add='vendor/lib')
show('c5e-added', cats(v, m), ['dependency'])
v, m = case({'.gitmodules': '[submodule \"lib\"]\n\tpath = vendor/lib\n\turl = https://example.invalid/evil.git\n'})
show('c5e-gitmodules', cats(v, m), ['dependency'])"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "modes vendor/lib 000000 160000 A"
e2e_expect_line "c5e-added dependency true [vendor/lib]"
e2e_expect_line "c5e-gitmodules dependency true [.gitmodules]"
rt_setup rt-c5e-gitlink-removed "" "git update-index --add --cacheinfo 160000,1111111111111111111111111111111111111111,vendor/lib && mkdir -p vendor/lib"
rt_py "$RT_GL_PY
v, m = gitlink_case(remove='vendor/lib')
show('c5e-removed', cats(v, m), ['dependency'])"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status (gitlink at B)"
e2e_expect_line "modes vendor/lib 160000 000000 D"
e2e_expect_line "c5e-removed dependency true [vendor/lib]"
# A submodule hit is a hit whatever the helper gives: a helper that exits 2,
# or one killed at HELPER_SECONDS, would alone give "unavailable" (RT-C5b,
# RT-C5d), and a hit can only add review.
e2e_describe "with the gitlink at B: a copy of flow-dep-diff.sh exiting 2, then one that hangs with HELPER_SECONDS = 2; H removes the gitlink each time"
e2e_plugin_copy bin/flow-dep-diff.sh '#!/bin/sh
exit 2'
rt_py "$RT_GL_PY
v, m = gitlink_case(remove='vendor/lib')
show('c5e-exit2', cats(v, m), ['dependency'])"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status (helper exits 2)"
e2e_expect_line "c5e-exit2 dependency true [vendor/lib]"
e2e_plugin_copy bin/flow-dep-diff.sh '#!/bin/sh
exec sleep 30'
rt_py "$RT_GL_PY
import _flow_factory_categories as fcat
fcat.HELPER_SECONDS = 2
v, m = gitlink_case(remove='vendor/lib')
show('c5e-hung', cats(v, m), ['dependency'])"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status (helper hangs)"
e2e_expect_line "c5e-hung dependency true [vendor/lib]"
fi

# ---------------------------------------------------------------- RT-C6

if rt_run RT-C6; then
_flow_test_begin "factory route: .claude/settings.json is a protected hit (RT-C6)"
# Source: design-step F-04 protected (the protected set, PROTECTED_DEFAULT
# holds .claude/**).
rt_setup rt-c6-protected
e2e_describe "H changes .claude/settings.json"
rt_py "v, m = case({'.claude/settings.json': '{}\n'})
show('c6', cats(v, m), ['protected'])"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "c6 protected true [.claude/settings.json]"
fi

# ---------------------------------------------------------------- RT-C7

if rt_run RT-C7; then
_flow_test_begin "factory route: CODEOWNERS is read from .github first, rules translated, a ! rule skipped and counted (RT-C7)"
# Source: design-step F-04 codeowners (.github/CODEOWNERS before CODEOWNERS;
# a leading / anchors, a pattern with no / before its last character matches
# at any depth, a trailing / matches everything below; a ! or \ rule is
# skipped and counted in detail).
rt_setup rt-c7-codeowners "" 'mkdir -p .github && printf "/src/core/ @a\n*.go @b\n!skip @c\n" > .github/CODEOWNERS && printf "* @d\n" > CODEOWNERS'
e2e_describe ".github/CODEOWNERS at B: /src/core/ @a, *.go @b, !skip @c; a root CODEOWNERS: * @d; H changes src/core/k.py, x/y.go and docs/a.md"
rt_py "v, m = case({'src/core/k.py': 'k\n', 'x/y.go': 'package y\n', 'docs/a.md': 'a\n'})
c = one(cats(v, m), 'codeowners')
show('c7', [c], ['codeowners'])
print('c7 detail counts one skipped rule: %s' % ('yes' if 'skipped=1' in c['detail'] else 'no'))"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "c7 codeowners true [src/core/k.py,x/y.go]"
e2e_expect_line "c7 detail counts one skipped rule: yes"
fi

# ---------------------------------------------------------------- RT-C8

if rt_run RT-C8; then
_flow_test_begin "factory route: a nested CLAUDE.md and AGENTS.md are flow-config hits (RT-C8)"
# Source: design-step F-04 flow-config (**/CLAUDE.md, AGENTS.md).
rt_setup rt-c8-flow-config
e2e_describe "H changes sub/CLAUDE.md and AGENTS.md"
rt_py "v, m = case({'sub/CLAUDE.md': 'c\n', 'AGENTS.md': 'a\n'})
show('c8', cats(v, m), ['flow-config'])"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "c8 flow-config true [AGENTS.md,sub/CLAUDE.md]"
fi

# ---------------------------------------------------------------- RT-C9

if rt_run RT-C9; then
_flow_test_begin "factory route: package.json and the test tools' config files at any depth and a script gate.commands names are gate-config hits (RT-C9)"
# Source: design-step F-04 gate-config (package.json, **/package.json, every
# script path gate.commands names at B), and review round 2 (lead decision
# CAT-R2-3): each entry that matched only at the top (pytest.ini, tox.ini,
# setup.cfg, pyproject.toml, jest.config.*, vitest.config.*, .mocharc*,
# karma.conf.*) also matches at any depth, so a monorepo package's test
# config is a hit.
rt_setup rt-c9-gate-config '{"flow":{"factory":{"gate":{"commands":["bash scripts/check.sh"]}}}}'
e2e_describe "gate.commands [bash scripts/check.sh] at B; H changes web/package.json; then the root package.json alone; then scripts/check.sh; then packages/web/jest.config.js, packages/web/vitest.config.ts, packages/web/.mocharc.json, packages/web/karma.conf.js, services/api/pytest.ini, services/api/tox.ini, services/api/setup.cfg and services/api/pyproject.toml"
rt_py "v, m = case({'web/package.json': '{}\n'})
show('c9-nested', cats(v, m), ['gate-config'])
v, m = case({'package.json': '{}\n'})
show('c9-root', cats(v, m), ['gate-config'])
v, m = case({'scripts/check.sh': 'true\n'})
show('c9-script', cats(v, m), ['gate-config'])
v, m = case({'packages/web/jest.config.js': 'x\n', 'packages/web/vitest.config.ts': 'x\n', 'packages/web/.mocharc.json': '{}\n',
    'packages/web/karma.conf.js': 'x\n', 'services/api/pytest.ini': 'x\n', 'services/api/tox.ini': 'x\n',
    'services/api/setup.cfg': 'x\n', 'services/api/pyproject.toml': 'x\n'})
show('c9-tools', cats(v, m), ['gate-config'])"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "c9-nested gate-config true [web/package.json]"
e2e_expect_line "c9-root gate-config true [package.json]"
e2e_expect_line "c9-script gate-config true [scripts/check.sh]"
e2e_expect_line "c9-tools gate-config true [packages/web/.mocharc.json,packages/web/jest.config.js,packages/web/karma.conf.js,packages/web/vitest.config.ts,services/api/pyproject.toml,services/api/pytest.ini,services/api/setup.cfg,services/api/tox.ini]"
fi

# ---------------------------------------------------------------- RT-C10

if rt_run RT-C10; then
_flow_test_begin "factory route: riskarea is the diff risk: high a hit, unknown unavailable, normal none (RT-C10)"
# Source: design-step F-04 riskarea.
rt_setup rt-c10-riskarea
e2e_describe "H changes docs/a.md; categories with diff_risk.level high, unknown and normal"
rt_py "v, m = case({'docs/a.md': 'a\n'})
for level in ('high', 'unknown', 'normal'):
    c = one(cats(v, m, level), 'riskarea')
    print('c10-%s riskarea %s' % (level, json.dumps(c['hit'])))"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "c10-high riskarea true"
e2e_expect_line 'c10-unknown riskarea "unavailable"'
e2e_expect_line "c10-normal riskarea false"
fi

# ---------------------------------------------------------------- RT-C11

if rt_run RT-C11; then
_flow_test_begin "factory route: categories come from the committed M..H only, not the working tree or the clone (RT-C11)"
# Source: design-step F-04 (over M..H in the main checkout); spec.md (reads
# only the main checkout).
rt_setup rt-c11-committed-only
e2e_describe "H changes docs/a.md; the main checkout's working tree then holds an uncommitted .github/workflows/x.yml, and the clone a later commit of auth/login.py that is not at H"
rt_py "v, m = case({'docs/a.md': 'a\n'})
write(MAIN, {'.github/workflows/x.yml': 'on: push\n'})
commit({'auth/login.py': 'x\n'})
show('c11', cats(v, m), ['ci', 'auth'])"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "c11 ci false []"
e2e_expect_line "c11 auth false []"
fi

# ---------------------------------------------------------------- the gate run

RT_GID=issue-7-j1-gate-1
RT_RISK_NORMAL='#!/bin/sh
echo STATE=ok
echo RISK=normal'

# rt_gsetup <name> <B settings JSON> <shell run in the clone to make H> — the
# gate run's fixture (e2e-factory-gate.test.sh's gr_setup): a main checkout
# whose base commit B holds a.txt and the settings file; its local bare
# origin; a probe record; the factory enabled; job issue-7 in gate whose
# current directive is RT_GID, holding slot 0, round 1, with its clone at the
# commit the shell text makes; the gate directive (run limit 60 s); a plugin
# copy whose flow-risk-check.sh prints RISK=normal. Sets RT_F, RT_J, RT_C,
# RT_B and RT_H.
rt_gsetup() {
  fe_new "$1"
  e2e_repo main
  mkdir -p "$E2E_REPO/.claude" && printf '%s\n' "$2" > "$E2E_REPO/.claude/settings.flow.json"
  _fe_in_scratch sh -c 'printf "one\n" > a.txt && git add -A && git commit -q -m base' \
    || _e2e_result fail "rt_gsetup: the base commit"
  RT_F=$(fe_factory_dir)
  mkdir -p "$RT_F" && printf '*\n' > "$RT_F/.gitignore"
  fe_origin_local
  fe_record
  fe_enable
  fe_job 7 gate "d['directive'] = '$RT_GID'; d['holds_slot'] = True; d['slot'] = 0; d['round'] = 1"
  fe_job_clone 7
  RT_J="$RT_F/jobs/issue-7"
  RT_C=$(jq -r .worktree "$RT_J/job.json")
  _fe_in_scratch sh -c "cd \"\$1\" && $3 && git add -A && git commit -q -m work" _ "$RT_C" \
    || _e2e_result fail "rt_gsetup: the clone's commit"
  RT_B=$(_fe_in_scratch git rev-parse refs/remotes/origin/main)
  RT_H=$(_fe_in_scratch git -C "$RT_C" rev-parse HEAD)
  fe_mask_text "$RT_B" "<B>"
  fe_mask_text "$RT_H" "<H>"
  fe_directive "$RT_GID" "d['kind'] = 'directive'; d['session_id'] = None; d['prompt_template'] = None; d['allowed_tools'] = None; d['timeout_seconds'] = 60"
  e2e_plugin_copy bin/flow-risk-check.sh "$RT_RISK_NORMAL"
}

# rt_launch [id] — flow-factory.sh launch through the shipped wrapper;
# expects LAUNCHED.
rt_launch() {
  local id="${1:-$RT_GID}"
  e2e_run_bin bin/flow-factory.sh launch "$id"
  e2e_expect_line "LAUNCHED directive=$id"
  RT_LAUNCHED=""
  case "$E2E_OUT" in *"LAUNCHED directive=$id"*) RT_LAUNCHED=1 ;; esac
}

# rt_wait [id] — wait for the directive's result and for its launcher to be
# gone; write the job's state and its gate records to the artifact.
rt_wait() {
  local id="${1:-$RT_GID}" lp f
  [ -n "${RT_LAUNCHED:-}" ] || { fe_art_state 7; return 1; }
  fe_wait_for 90 "[ -f '$RT_J/results/$id.json' ]" || return 1
  lp=$(jq -r '.launcher_pid // empty' "$RT_J/directives/$id.lease.json" 2>/dev/null)
  [ -n "$lp" ] && fe_wait_for 15 "! kill -0 $lp 2>/dev/null"
  fe_art_state 7
  { printf -- '--- gate records and categories files\n'
    for f in "$RT_J"/round-*/gate-*.json "$RT_J"/round-*/categories-*.json; do
      [ -f "$f" ] && printf '%s:\n%s\n' "${f#"$RT_J"/}" "$(cat "$f")"
    done
  } | fe_art
}

# rt_rec <jq> — a value of the round-1 gate record at RT_H.
rt_rec() { jq -r "$1" "$RT_J/round-1/gate-$RT_H.json" 2>/dev/null; }
# rt_cat <name> — "<hit> [<paths>]" of one category of that record.
rt_cat() { rt_rec ".categories[] | select(.name == \"$1\") | \"\(.hit) [\(.paths | join(\",\"))]\""; }

# ---------------------------------------------------------------- RT-G1

if rt_run RT-G1; then
_flow_test_begin "factory route: a real gate run records the ten categories, their sha256 and the round's categories file (RT-G1)"
# Source: design-step F-04 (the gate computes them after the risk check and
# records them in the record and J/round-<k>/categories-<H>.json); the
# gate-config list starts with package.json, which is in neither the
# protected nor the config-loading set.
rt_gsetup rt-g1-gate-categories '{"flow":{"factory":{"gate":{"commands":["true"]}}}}' \
  'mkdir -p src/auth && printf "x\n" > src/auth/x.py && printf "{\"dependencies\":{\"left-pad\":\"1.3.0\"}}\n" > package.json'
e2e_describe "H changes src/auth/x.py and adds a package.json with a dependency; gate.commands [true]; the gate directive is launched"
rt_launch
rt_wait
e2e_expect_equal "completed pass" "$(jq -r '"\(.outcome) \(.gate.result)"' "$RT_J/results/$RT_GID.json" 2>/dev/null)" "the result"
e2e_expect_equal "ci deploy auth migration dependency protected codeowners flow-config gate-config riskarea" \
  "$(rt_rec '[.categories[].name] | join(" ")')" "the ten categories, in order"
e2e_expect_equal "true [src/auth/x.py]" "$(rt_cat auth)" "auth"
e2e_expect_equal "true [package.json]" "$(rt_cat dependency)" "dependency"
e2e_expect_equal "true [package.json]" "$(rt_cat gate-config)" "gate-config"
e2e_expect_equal "ci deploy migration protected codeowners flow-config riskarea" \
  "$(rt_rec '[.categories[] | select(.hit == false) | .name] | join(" ")')" "the seven that are false"
e2e_expect_equal yes "$(grep -qE '^[0-9a-f]{64}$' <<<"$(rt_rec .categories_sha256)" && echo yes)" "categories_sha256 is 64 hex"
e2e_expect_equal same "$(cmp -s <(jq -cS .categories "$RT_J/round-1/gate-$RT_H.json") <(jq -cS . "$RT_J/round-1/categories-$RT_H.json") && echo same)" "J/round-1/categories-<H>.json equals the record's list"
fi

# ---------------------------------------------------------------- RT-G2

if rt_run RT-G2; then
_flow_test_begin "factory route: a reused gate record gets its categories again when authPaths changed (RT-G2)"
# Source: design-step F-04 (categories_sha256 covers the resolved authPaths;
# a reused record whose categories_sha256 differs gets its categories
# recomputed; the gate's own reuse rule is unchanged).
rt_gsetup rt-g2-reuse-recompute '{"flow":{"factory":{"gate":{"commands":["true"]}}}}' \
  'mkdir -p docs && printf "a\n" > docs/a.md'
e2e_describe "H changes docs/a.md; gate 1 passes; job.gate names its record; the user file's authPaths becomes [docs/**]; gate 2"
rt_launch
rt_wait
e2e_expect_equal "pass false []" "$(rt_rec .result) $(rt_cat auth)" "gate 1: auth"
RT_SHA1=$(rt_rec .categories_sha256)
jq --arg h "$RT_H" --arg b "$RT_B" --arg r "$RT_J/round-1/gate-$RT_H.json" \
  '.gate = {head_sha: $h, base_sha: $b, round: 1, result: "pass", record: $r}' "$RT_J/job.json" \
  > "$RT_J/job.json.t" && mv "$RT_J/job.json.t" "$RT_J/job.json"
e2e_user_settings '{"flow":{"factory":{"authPaths":["docs/**"]}}}'
fe_directive issue-7-j1-gate-2 "d['kind'] = 'directive'; d['session_id'] = None; d['prompt_template'] = None; d['allowed_tools'] = None; d['timeout_seconds'] = 60"
jq '.directive = "issue-7-j1-gate-2"' "$RT_J/job.json" > "$RT_J/job.json.t" && mv "$RT_J/job.json.t" "$RT_J/job.json"
rt_launch issue-7-j1-gate-2
rt_wait issue-7-j1-gate-2
e2e_expect_equal "pass $RT_J/round-1/gate-$RT_H.json" "$(rt_rec '"\(.result) \(.reused_from)"')" "gate 2 reused gate 1's record"
e2e_expect_equal "true [docs/a.md]" "$(rt_cat auth)" "gate 2: auth names the docs path"
e2e_expect_equal differs "$([ -n "$RT_SHA1" ] && [ "$RT_SHA1" != "$(rt_rec .categories_sha256)" ] && echo differs)" "categories_sha256 differs from gate 1's"
e2e_expect_equal same "$(cmp -s <(jq -cS .categories "$RT_J/round-1/gate-$RT_H.json") <(jq -cS . "$RT_J/round-1/categories-$RT_H.json") && echo same)" "the categories file was written again"
fi

# ---------------------------------------------------------------- RT-G3

if rt_run RT-G3; then
_flow_test_begin "factory route: a gate that stops at the protected check computes no categories (RT-G3)"
# Source: design-step F-04 ("A gate that stops at the protected check (E-09
# step 3) computes none").
rt_gsetup rt-g3-protected '{"flow":{"factory":{"gate":{"commands":["true"]}}}}' \
  'mkdir -p .claude && printf "{}\n" > .claude/settings.json'
e2e_describe "H changes .claude/settings.json; the gate directive is launched"
rt_launch
rt_wait
e2e_expect_equal "protected false false" "$(rt_rec '"\(.result) \(has("categories")) \(has("categories_sha256"))"')" "the record: protected, no categories"
e2e_expect_equal absent "$([ -e "$RT_J/round-1/categories-$RT_H.json" ] && echo present || echo absent)" "the categories file"
fi

# ---------------------------------------------------------------- the route

# rt_rpy <statements> — fe_py with the categories module as fcat, and
# helpers: rec(level, hits, files) a gate record at H with diff_risk {level,
# files} and the ten categories (hits maps a name to its hit; the rest are
# false); jb(spec='normal', surfaces=(), risk='low') a job at H with that
# spec_risk.effective (None for a null spec_risk) and intake; env(label,
# route) prints each route.env line prefixed by the label. DEF is the plugin
# default routing (Q1).
rt_rpy() {
  fe_py "import json
import _flow_factory_categories as fcat
H = '1' * 40
NAMES = ('ci', 'deploy', 'auth', 'migration', 'dependency', 'protected', 'codeowners', 'flow-config',
         'gate-config', 'riskarea')
DEF = {'models': {'low': 'haiku', 'medium': 'sonnet', 'high': 'opus'}, 'strongest': 'opus'}
def rec(level='normal', hits=None, files=('docs/a.md',)):
    hits = hits or {}
    return {'head_sha': H, 'diff_risk': {'level': level, 'high': level != 'normal', 'reason': None,
                                         'files': list(files)},
            'categories': [{'name': n, 'hit': hits.get(n, False), 'paths': [], 'detail': ''} for n in NAMES]}
def jb(spec='normal', surfaces=(), risk='low'):
    sr = None if spec is None else {'intake': risk, 'check': spec, 'effective': spec}
    return {'head_sha': H, 'spec_risk': sr, 'intake': {'risk': risk, 'surfaces': list(surfaces), 'scope': 'x'}}
def env(label, route):
    for line in fcat.route_env_text(route).splitlines():
        print('%s %s' % (label, line))
$1"
}

# rt_models <label> <model> [security model] — expect every MODEL_* line of
# the label to be <model>, MODEL_SECURITY_REVIEWER the security model when
# given.
rt_models() {
  local k
  for k in CODE_REVIEWER CONVENTION_CHECKER TEST_RUNNER ERROR_HANDLER_INSPECTOR INTEGRATION_VERIFIER FINDING_CRITIC; do
    e2e_expect_line "$1 MODEL_$k=$2"
  done
  e2e_expect_line "$1 MODEL_SECURITY_REVIEWER=${3:-$2}"
}

# rt_rsetup <name> — a scratch repository for the direct route calls.
rt_rsetup() {
  fe_new "$1"
  e2e_repo main
}

# ---------------------------------------------------------------- RT-R1

if rt_run RT-R1; then
_flow_test_begin "factory route: normal diff, normal spec, no hit is low on the default models (RT-R1)"
# Source: Q1 (low when both are normal and no category hit; low haiku).
rt_rsetup rt-r1-low
e2e_describe "route(job spec normal, record diff normal with no hit, the defaults, no previous)"
rt_rpy "env('r1', fcat.route(jb(), rec(), DEF, None))"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "r1 ROUTE_RISK=low"
rt_models r1 haiku
e2e_expect_line "r1 SECURITY_RUNS=1"
e2e_expect_line "r1 INTEGRATION=off"
e2e_expect_line "r1 CRITIC=off"
e2e_expect_line "r1 ROUTE_BASIS=gate_record"
fi

# ---------------------------------------------------------------- RT-R2

if rt_run RT-R2; then
_flow_test_begin "factory route: one category hit is medium on sonnet (RT-R2)"
# Source: Q1 (medium otherwise; medium sonnet).
rt_rsetup rt-r2-medium
e2e_describe "route(record diff normal with only ci hit)"
rt_rpy "env('r2', fcat.route(jb(), rec(hits={'ci': True}), DEF, None))"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "r2 ROUTE_RISK=medium"
rt_models r2 sonnet
e2e_expect_line "r2 ROUTE_CATEGORIES=ci"
fi

# ---------------------------------------------------------------- RT-R3

if rt_run RT-R3; then
_flow_test_begin "factory route: diff risk high is high on opus with the critic (RT-R3)"
# Source: Q1 (high when the diff risk is high; high opus); F-05 (high adds
# the critic).
rt_rsetup rt-r3-high
e2e_describe "route(record diff high, no hit)"
rt_rpy "env('r3', fcat.route(jb(), rec('high'), DEF, None))"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "r3 ROUTE_RISK=high"
rt_models r3 opus
e2e_expect_line "r3 CRITIC=on"
fi

# ---------------------------------------------------------------- RT-R3b

if rt_run RT-R3b; then
_flow_test_begin "factory route: diff risk unknown, or a high spec risk, is high (RT-R3b)"
# Source: Q1 (high when the diff risk is high or unknown, or the spec risk is
# high).
rt_rsetup rt-r3b-unknown-spec
e2e_describe "route(record diff unknown); route(record diff normal, job spec high)"
rt_rpy "env('r3b-unknown', fcat.route(jb(), rec('unknown'), DEF, None))
env('r3b-spec', fcat.route(jb('high'), rec('normal'), DEF, None))"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "r3b-unknown ROUTE_RISK=high"
e2e_expect_line "r3b-spec ROUTE_RISK=high"
fi

# ---------------------------------------------------------------- RT-R4

if rt_run RT-R4; then
_flow_test_begin "factory route: a UI path or the intake surface UI turns integration on (RT-R4)"
# Source: F-05 surfaces (ui from the built-in UI list, **/*.tsx, or an intake
# surface equal to ui after case folding; ui adds integration-verifier).
rt_rsetup rt-r4-ui
e2e_describe "route(record files [web/App.tsx]); route(record files [docs/a.md], intake surfaces [UI])"
rt_rpy "env('r4-path', fcat.route(jb(), rec(files=['web/App.tsx']), DEF, None))
env('r4-intake', fcat.route(jb(surfaces=['UI']), rec(), DEF, None))"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "r4-path ROUTE_SURFACES=ui"
e2e_expect_line "r4-path INTEGRATION=on"
e2e_expect_line "r4-intake ROUTE_SURFACES=ui"
e2e_expect_line "r4-intake INTEGRATION=on"
fi

# ---------------------------------------------------------------- RT-R5

if rt_run RT-R5; then
_flow_test_begin "factory route: an auth or a dependency hit runs the security reviewer twice on the strongest model (RT-R5)"
# Source: F-05 (security when auth or dependency is a hit; security gives
# security-reviewer the strongest model and two dispatches); Q1 (medium
# sonnet, strongest opus).
rt_rsetup rt-r5-security
e2e_describe "route(record with auth hit); route(record with only dependency hit)"
rt_rpy "env('r5-auth', fcat.route(jb(), rec(hits={'auth': True}), DEF, None))
env('r5-dep', fcat.route(jb(), rec(hits={'dependency': True}), DEF, None))"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "r5-auth ROUTE_RISK=medium"
e2e_expect_line "r5-auth SECURITY_RUNS=2"
rt_models r5-auth sonnet opus
e2e_expect_line "r5-dep ROUTE_RISK=medium"
e2e_expect_line "r5-dep SECURITY_RUNS=2"
rt_models r5-dep sonnet opus
e2e_expect_line "r5-dep ROUTE_CATEGORIES=dependency"
fi

# ---------------------------------------------------------------- RT-R5b

if rt_run RT-R5b; then
_flow_test_begin "factory route: an unavailable dependency category counts as a hit (RT-R5b)"
# Source: F-04 ("unavailable" counts as a hit for the route); F-05 route.env
# (unavailable ones written name:unavailable).
rt_rsetup rt-r5b-unavailable
e2e_describe "route(record with dependency unavailable)"
rt_rpy "env('r5b', fcat.route(jb(), rec(hits={'dependency': 'unavailable'}), DEF, None))"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "r5b ROUTE_RISK=medium"
e2e_expect_line "r5b SECURITY_RUNS=2"
rt_models r5b sonnet opus
e2e_expect_line "r5b ROUTE_CATEGORIES=dependency:unavailable"
fi

# ---------------------------------------------------------------- RT-R6

if rt_run RT-R6; then
_flow_test_begin "factory route: intake risk text and other intake surfaces do not change the route (RT-R6)"
# Source: spec.md risk map "what can lighten the route" (diff high, intake
# risk trivial, surfaces [docs] -> high, CRITIC=on); spec.md "Invalid input"
# (an intake surface other than ui or security adds nothing).
rt_rsetup rt-r6-intake
e2e_describe "route(record diff high, no hit, intake risk trivial, intake surfaces [docs])"
rt_rpy "env('r6', fcat.route(jb(surfaces=['docs'], risk='trivial'), rec('high'), DEF, None))"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "r6 ROUTE_RISK=high"
e2e_expect_line "r6 CRITIC=on"
e2e_expect_line "r6 INTEGRATION=off"
e2e_expect_line "r6 SECURITY_RUNS=1"
e2e_expect_line "r6 ROUTE_SURFACES="
fi

# ---------------------------------------------------------------- RT-R7

if rt_run RT-R7; then
_flow_test_begin "factory route: the user's models.high and strongest are used (RT-R7)"
# Source: F-05 (every dispatch gets review.routing.models.<level>; security
# gives security-reviewer review.routing.strongest).
rt_rsetup rt-r7-user-models
e2e_describe "route(record diff high with auth hit, user routing models.high sonnet, strongest fable)"
rt_rpy "U = {'models': {'low': 'haiku', 'medium': 'sonnet', 'high': 'sonnet'}, 'strongest': 'fable'}
env('r7', fcat.route(jb(), rec('high', hits={'auth': True}), U, None))"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "r7 ROUTE_RISK=high"
rt_models r7 sonnet fable
fi

# ---------------------------------------------------------------- RT-R8

if rt_run RT-R8; then
_flow_test_begin "factory route: no gate record gives the heaviest route (RT-R8)"
# Source: F-05 (no gate record at L: risk high, SECURITY_RUNS=2 on the
# strongest model, INTEGRATION=on, CRITIC=on, ROUTE_BASIS=no_gate_record).
rt_rsetup rt-r8-no-record
e2e_describe "route(job spec normal, no gate record)"
rt_rpy "env('r8', fcat.route(jb(), None, DEF, None))"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "r8 ROUTE_RISK=high"
e2e_expect_line "r8 SECURITY_RUNS=2"
e2e_expect_line "r8 INTEGRATION=on"
e2e_expect_line "r8 CRITIC=on"
e2e_expect_line "r8 ROUTE_BASIS=no_gate_record"
rt_models r8 opus opus
e2e_expect_line "r8 ROUTE_HEAD=1111111111111111111111111111111111111111"
fi

# ---------------------------------------------------------------- RT-R9

if rt_run RT-R9; then
_flow_test_begin "factory route: the maximum with the previous route is taken axis by axis, models after it (RT-R9)"
# Source: F-05 (the axis-by-axis maximum: risk, SECURITY_RUNS, INTEGRATION,
# CRITIC; models follow the risk level and SECURITY_RUNS).
rt_rsetup rt-r9-max
e2e_describe "computed low (no hit) with previous {medium, 2, false, false}; then computed low with a UI path (INTEGRATION on) with the same previous"
rt_rpy "prev = {'risk': 'medium', 'security_runs': 2, 'integration': False, 'critic': False}
env('r9', fcat.route(jb(), rec(), DEF, prev))
env('r9-ui', fcat.route(jb(), rec(files=['web/App.tsx']), DEF, prev))"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "r9 ROUTE_RISK=medium"
e2e_expect_line "r9 SECURITY_RUNS=2"
e2e_expect_line "r9 INTEGRATION=off"
e2e_expect_line "r9 CRITIC=off"
rt_models r9 sonnet opus
# The second case: the computed route is lighter on risk and heavier on
# integration, so only a per-axis maximum keeps both.
e2e_expect_line "r9-ui ROUTE_RISK=medium"
e2e_expect_line "r9-ui SECURITY_RUNS=2"
e2e_expect_line "r9-ui INTEGRATION=on"
e2e_expect_line "r9-ui CRITIC=off"
fi

# ---------------------------------------------------------------- RT-R10

if rt_run RT-R10; then
_flow_test_begin "factory route: route_env_text writes the fifteen keys in F-05's order (RT-R10)"
# Source: F-05 route.env format (UTF-8, LF, one KEY=value per line, the keys
# in this order), written here by hand.
rt_rsetup rt-r10-env-text
e2e_describe "route_env_text of a fixed route, compared with a hand-written file"
cat > "$E2E_DIR/expected.env" <<'ENV'
ROUTE_RISK=medium
ROUTE_SURFACES=ui,security
ROUTE_CATEGORIES=auth,dependency:unavailable
MODEL_CODE_REVIEWER=sonnet
MODEL_CONVENTION_CHECKER=sonnet
MODEL_TEST_RUNNER=sonnet
MODEL_ERROR_HANDLER_INSPECTOR=sonnet
MODEL_SECURITY_REVIEWER=opus
MODEL_INTEGRATION_VERIFIER=sonnet
MODEL_FINDING_CRITIC=sonnet
SECURITY_RUNS=2
INTEGRATION=on
CRITIC=off
ROUTE_HEAD=1111111111111111111111111111111111111111
ROUTE_BASIS=gate_record
ENV
rt_rpy "models = {a: 'sonnet' for a in ('code-reviewer', 'convention-checker', 'test-runner', 'error-handler-inspector',
                                     'integration-verifier', 'finding-critic')}
models['security-reviewer'] = 'opus'
r = {'risk': 'medium', 'surfaces': ['ui', 'security'], 'categories': ['auth', 'dependency:unavailable'],
     'models': models, 'security_runs': 2, 'integration': True, 'critic': False, 'head': H, 'basis': 'gate_record'}
with open('$E2E_DIR/got.env', 'wb') as f:
    f.write(fcat.route_env_text(r).encode('utf-8'))"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_equal same "$(cmp -s "$E2E_DIR/expected.env" "$E2E_DIR/got.env" && echo same)" "route_env_text equals the hand-written file"
{ printf -- '--- route_env_text\n'; cat "$E2E_DIR/got.env" 2>/dev/null; } | fe_art
fi

# ---------------------------------------------------------------- RT-R11

if rt_run RT-R11; then
_flow_test_begin "factory route: a gate record with no categories, or no diff_risk, is read as no gate record (RT-R11)"
# Source: F-05 (a record with no categories list or no diff_risk.level is
# treated as no gate record).
rt_rsetup rt-r11-old-record
e2e_describe "route(a record with diff normal and no categories key); route(a record with categories and no diff_risk)"
rt_rpy "a = rec(); del a['categories']
b = rec(); del b['diff_risk']
env('r11-nocats', fcat.route(jb(), a, DEF, None))
env('r11-norisk', fcat.route(jb(), b, DEF, None))"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
for _rt_l in r11-nocats r11-norisk; do
  e2e_expect_line "$_rt_l ROUTE_RISK=high"
  e2e_expect_line "$_rt_l SECURITY_RUNS=2"
  e2e_expect_line "$_rt_l INTEGRATION=on"
  e2e_expect_line "$_rt_l CRITIC=on"
  e2e_expect_line "$_rt_l ROUTE_BASIS=no_gate_record"
done
fi

# ---------------------------------------------------------------- RT-R12

if rt_run RT-R12; then
_flow_test_begin "factory route: a null spec_risk counts as spec high (RT-R12)"
# Source: F-05 (a spec_risk.effective other than normal, absent or null,
# counts as high); the control is RT-R1's low.
rt_rsetup rt-r12-spec-null
e2e_describe "route(job spec_risk null, record diff normal, no hit); route(the same with spec_risk.effective normal)"
rt_rpy "env('r12-null', fcat.route(jb(None), rec(), DEF, None))
env('r12-normal', fcat.route(jb('normal'), rec(), DEF, None))"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "r12-null ROUTE_RISK=high"
e2e_expect_line "r12-normal ROUTE_RISK=low"
fi

# ---------------------------------------------------------------- RT-K1

if rt_run RT-K1; then
_flow_test_begin "factory route: a low-route review that fixed forward into auth goes back to review at the gate (RT-K1)"
# Source: plan W4-1 RT-K1 and spec.md risk row "which review counts at the
# gate" (a): design-step F-14 (c) (the gate computes the route at H from the
# gate result being decided and needs the review's route at least as heavy
# on every axis) and F-05 (an auth hit gives SECURITY_RUNS=2 and risk
# medium, Q1); T rows 22 and 23.
fe_new rt-k1-gate-route
e2e_repo main
mkdir -p "$E2E_REPO/.claude"
printf '%s\n' '{"flow": {"factory": {"gate": {"commands": ["true"]}}}}' > "$E2E_REPO/.claude/settings.flow.json"
_fe_in_scratch sh -c 'printf "one\n" > a.txt && git add -A && git commit -q -m base' || _e2e_result fail "RT-K1: the base commit"
RT_F=$(fe_factory_dir)
mkdir -p "$RT_F" && printf '*\n' > "$RT_F/.gitignore"
fe_origin_local
fe_record
fe_world_new flow-e2e-engine flow-e2e/scratch
fe_gh --version 'gh version 2.101.0 (2026-09-15)'
fe_world_issue 7 "Add a port setting" "The service needs a port setting."
fe_enable
fe_job 7 gate "d['vouch_at'] = '2026-11-16T00:00:00Z'
d['intake'] = {'risk': 'low', 'surfaces': [], 'scope': 's'}
d['spec_risk'] = {'intake': 'low', 'check': 'normal', 'effective': 'normal'}
d['round'] = 1; d['build_started'] = True; d['gate'] = None"
fe_job_clone 7
RT_J="$RT_F/jobs/issue-7"
RT_C=$(jq -r .worktree "$RT_J/job.json")
_fe_in_scratch sh -c 'cd "$1" && mkdir -p auth && printf "x\n" > auth/login.py && git add -A && git commit -q -m fix' _ "$RT_C" \
  || _e2e_result fail "RT-K1: the clone's fix-forward commit"
RT_B=$(_fe_in_scratch git rev-parse refs/remotes/origin/main)
RT_H=$(_fe_in_scratch git -C "$RT_C" rev-parse HEAD)
fe_mask_text "$RT_B" "<B>"
fe_mask_text "$RT_H" "<H'>"
printf '%s\n' '{"apiVersion": "flow.synapti.ai/v1", "kind": "FlowFactoryState", "last_sync_at": null, "env_recheck_at": null, "env_failed_check": null, "paused_until": "2099-01-01T00:00:00Z", "pass_seq": 0}' > "$RT_F/state.json"
e2e_describe "job 7 in gate, round 1; ledger round-1: a review entry at H' (the clone's HEAD after a commit under auth/) with route low and its resolution resolving every finding; a stored gate pass at H' whose categories hit auth -> row 22 to review, not 23"
fe_py "import hashlib, json, os
import _flow_factory as ff, _flow_factory_schema as schema, _flow_factory_categories as fcat
J, H, B = '$RT_J', '$RT_H', '$RT_B'
def ent(kind, k, findings=(), resolved=()):
    return {'kind': kind, 'stage': 'review', 'round': 1, 'directive': 'issue-7-j1-review-1',
            'intent': 'issue-7-j1-27-%d' % k, 'id': 100 + k, 'head_end': H,
            'sha256': hashlib.sha256(('body %d' % k).encode()).hexdigest(), 'cycle': 1,
            'findings': list(findings), 'resolved': list(resolved), 'escalated': [], 'disputed': [],
            'route': {'risk': 'low', 'security_runs': 1, 'integration': False, 'critic': False, 'head': H,
                      'basis': 'gate_record'} if kind == 'review' else None}
L = [ent('review', 1, ['F1']), ent('resolution', 2, resolved=['F1'])]
print('ledger valid', schema.validate(L, os.path.join(ff.PLUGIN_ROOT, 'schemas', 'v1', 'factory-ledger.schema.json')) == [])
os.makedirs(os.path.join(J, 'round-1'), exist_ok=True)
json.dump(L, open(os.path.join(J, 'round-1', 'ledger.json'), 'w'))
rec = {'head_sha': H, 'base_sha': B, 'merge_base': B, 'gate_def_ref': 'refs/remotes/origin/main@%s none' % B,
       'interpreter': '/usr/bin/python3', 'commands': [], 'advisory_checks': [], 'protected_violations': [],
       'goal_status': None, 'goal_hash_ok': None,
       'diff_risk': {'level': 'normal', 'high': False, 'reason': None, 'files': ['auth/login.py']},
       'timeout_seconds': None, 'round': 1, 'ran_at': '2026-11-16T00:00:00Z', 'reused_from': None,
       'definition_sha256': '0' * 64, 'result': 'pass',
       'categories': [{'name': n, 'hit': n == 'auth', 'paths': ['auth/login.py'] if n == 'auth' else [], 'detail': ''}
                      for n in fcat.NAMES], 'categories_sha256': '0' * 64}
json.dump({'gate': rec}, open(os.path.join(os.environ['E2E_DIR'], 'gate.json'), 'w'))"
e2e_expect_line "ledger valid True"
fe_directive issue-7-j1-gate-1 "d['kind'] = 'directive'; d['session_id'] = None; d['prompt_template'] = None; d['allowed_tools'] = None; d['timeout_seconds'] = 7200; d['started_at'] = '2026-11-16T00:00:00Z'"
jq '.directive = "issue-7-j1-gate-1" | .holds_slot = true | .slot = 0' "$RT_J/job.json" > "$RT_J/job.json.t" && mv "$RT_J/job.json.t" "$RT_J/job.json"
mkdir -p "$RT_J/results" "$RT_J/pending"
jq -n --arg h "$RT_H" --slurpfile g "$E2E_DIR/gate.json" '{directive: "issue-7-j1-gate-1", outcome: "completed",
  written_at: "2026-11-16T00:00:00Z", event: "stage_succeeded", session_id: null, num_turns: null,
  api_error_status: null, is_error: null, permission_denials: null, terminal_reason: null,
  charged_usd: null, charge_basis: null, total_cost_usd: null, since_last_usd: null, head: $h} + $g[0]' \
  > "$RT_J/results/issue-7-j1-gate-1.json"
RT_DEAD=$(_fe_in_scratch sh -c 'echo $$')
jq -n --argjson p "$RT_DEAD" '{directive: "issue-7-j1-gate-1", kind: "directive", host: "h", launcher_pid: $p,
  launcher_start: "Mon Nov 16 00:00:00 2026", started_at: "2026-11-16T00:00:00Z",
  heartbeat_at: "2026-11-16T00:00:00Z", child_pid: $p, child_pgid: $p, child_start: null, revoked_at: null}' \
  > "$RT_J/directives/issue-7-j1-gate-1.lease.json"
jq -n '{event: "stage_succeeded", args: {directive: "issue-7-j1-gate-1"}, channel: "launcher",
  caller: {pid: 4242, start: "Mon Nov 16 00:00:00 2026", ancestry: [4242, 1]}, facts: {},
  raised_at: "2026-11-16T00:00:00Z"}' > "$RT_J/pending/00000000000000000001-stage_succeeded.json"
# An empty seam: no fact of the pair is given, so an unbuilt fact blocks the
# pair instead of reading false (which would give row 22 for any reason).
printf '%s\n' '{}' > "$E2E_DIR/seam.json"
fe_e "$E2E_DIR/seam.json" next --executor headless
e2e_expect_equal 0 "$E2E_RC" "the pass's exit status ($E2E_ERR)"
e2e_expect_equal "22 review" "$(jq -r 'select(.type == "transition") | .row' "$RT_J/events.jsonl" 2>/dev/null | tr '\n' ' ')$(jq -r .state "$RT_J/job.json")" "the row and the state"
fe_art_state 7
fi

# ================================================================ the launch writers
# The launch step's in/ writers and row 22's writer (#359 plan W6-1;
# design-step F-05 launch, F-06, F-07): each RT-L, RT-K and RT-F scenario is
# a `next` pass through the test entry point E, under the ordinary seam where
# a review or rework stage is launched (cost_cap_reached false), with the
# worker stand-in answering success; the scenario waits for the launcher to
# end and reads what rewrite_in copied to the job's in/ folder.

RT_SUCCESS='{"type":"result","subtype":"success","is_error":false,"num_turns":1,"total_cost_usd":0.05}'
RT_STATE_PAUSED='{"apiVersion": "flow.synapti.ai/v1", "kind": "FlowFactoryState", "last_sync_at": null, "env_recheck_at": null, "env_failed_check": null, "paused_until": "2099-01-01T00:00:00Z", "pass_seq": 0}'

# rt_lsetup <name> <description> <state> [python job edits] — a main checkout
# whose base commit B holds a.txt and .claude/settings.flow.json with gate
# command true, its local bare origin, a probe record, a world for
# flow-e2e/scratch (engine login flow-e2e-engine) with issue 7 and PR 12 open
# on the job branch at H, the factory enabled, the worker stand-in answering
# success, and job issue-7-j1 in <state> (vouched, intake risk low, spec risk
# normal, round 1, round_limit 4, build_started, pr 12, head_sha H, then the
# edits) with its clone one commit (b.txt) ahead of B, at H. Sets RT_F, RT_J,
# RT_C, RT_IO, RT_B and RT_H.
rt_lsetup() {
  fe_new "$1"
  e2e_describe "$2"
  e2e_repo main
  mkdir -p "$E2E_REPO/.claude"
  printf '%s\n' '{"flow": {"factory": {"gate": {"commands": ["true"]}}}}' > "$E2E_REPO/.claude/settings.flow.json"
  _fe_in_scratch sh -c 'printf "one\n" > a.txt && git add -A && git commit -q -m base' \
    || _e2e_result fail "rt_lsetup: the base commit"
  RT_F=$(fe_factory_dir)
  mkdir -p "$RT_F" && printf '*\n' > "$RT_F/.gitignore"
  fe_origin_local
  fe_record
  fe_world_new flow-e2e-engine flow-e2e/scratch
  fe_gh --version 'gh version 2.101.0 (2026-09-15)'
  fe_world_issue 7 "Add a port setting" "The service needs a port setting."
  fe_enable
  fe_job 7 "$3" "d['vouch_at'] = '2026-11-16T00:00:00Z'
d['intake'] = {'risk': 'low', 'surfaces': [], 'scope': 's'}
d['spec_risk'] = {'intake': 'low', 'check': 'normal', 'effective': 'normal'}
d['round'] = 1; d['round_limit'] = 4; d['build_started'] = True; d['pr'] = 12"
  fe_job_clone 7
  RT_J="$RT_F/jobs/issue-7"
  RT_C=$(jq -r .worktree "$RT_J/job.json")
  RT_IO=$(jq -r .io_dir "$RT_J/job.json")
  _fe_in_scratch sh -c 'cd "$1" && printf "two\n" > b.txt && git add b.txt && git commit -q -m work' _ "$RT_C" \
    || _e2e_result fail "rt_lsetup: the clone's commit"
  RT_B=$(_fe_in_scratch git rev-parse refs/remotes/origin/main)
  RT_H=$(_fe_in_scratch git -C "$RT_C" rev-parse HEAD)
  fe_mask_text "$RT_B" "<B>"
  fe_mask_text "$RT_H" "<H>"
  rt_job ".head_sha = \"$RT_H\""
  if [ -n "${4:-}" ]; then
    fe_py "import json
p = '$RT_J/job.json'
d = json.load(open(p, encoding='utf-8'))
$4
json.dump(d, open(p, 'w', encoding='utf-8'), indent=1)" || _e2e_result fail "rt_lsetup: the job edits"
  fi
  fe_world_pull 12 feature/issue-7-x-2 flow-e2e-engine write "Closes #7"
  _fe_world "PR 12's head is H" --arg h "$RT_H" '.pulls |= map(if .number == 12 then .head_sha = $h else . end)'
  fe_worker_says "worker-result=$RT_SUCCESS"
  export RT_F RT_J RT_C RT_IO RT_B RT_H
}
# rt_job <jq expression> — edit job.json.
rt_job() { jq "$1" "$RT_J/job.json" > "$RT_J/job.json.t" && mv "$RT_J/job.json.t" "$RT_J/job.json"; }
# rt_lnext [seam fixture] — one headless next pass through E (the ordinary
# seam unless one is named).
rt_lnext() { fe_e "${1:-ordinary.json}" next --executor headless; }
# rt_lfinish <directive id> — wait for its result and for its launcher to be
# gone; write the job's state to the artifact.
rt_lfinish() {
  local lp
  fe_wait_for 240 "[ -f '$RT_J/results/$1.json' ]" || { fe_art_state 7; return 1; }
  lp=$(jq -r '.launcher_pid // empty' "$RT_J/directives/$1.lease.json" 2>/dev/null)
  [ -n "$lp" ] && fe_wait_for 60 "! kill -0 $lp 2>/dev/null"
  fe_art_state 7
}
# rt_nodir <directive id> <label> — the pass made no such directive; when it
# made one, wait for its launcher, so no worker outlives the scenario.
rt_nodir() {
  e2e_expect_equal absent "$([ -e "$RT_J/directives/$1.json" ] && echo present || echo absent)" "$2: directive $1"
  [ -f "$RT_J/directives/$1.lease.json" ] && rt_lfinish "$1" >/dev/null
  return 0
}
# rt_lease <directive id> — a live lease for the directive, heartbeat now (as
# the factory-mode fence scenarios write one), so a fence run in the clone
# afterwards is in factory mode.
rt_lease() {
  local at
  at=$("$(fe_python)" -I -c 'import time; print(time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()))')
  jq -n --arg at "$at" --arg d "$1" \
    '{directive: $d, kind: "worker", host: "h", launcher_pid: 999999, launcher_start: "Thu Jan  1 00:00:00 1970",
      started_at: $at, heartbeat_at: $at, child_pid: null, child_pgid: null, child_start: null, revoked_at: null}' \
    > "$RT_J/directives/$1.lease.json"
}
# rt_worker_env <directive id> — the FLOW_FACTORY_* values the launcher gives
# that directive's worker, in RT_WENV.
rt_worker_env() {
  RT_WENV=(FLOW_FACTORY_JOB=issue-7-j1 "FLOW_FACTORY_DIRECTIVE=$1" "FLOW_FACTORY_IO=$RT_IO"
    "FLOW_FACTORY_MAIN=$E2E_REPO" FLOW_FACTORY_JOB_KEY=issue-7-j1 FLOW_FACTORY_ISSUE=7
    FLOW_FACTORY_BRANCH=feature/issue-7-x-2 FLOW_FACTORY_GOAL_ID=issue-7-f2 FLOW_REVIEW_RUN_PR_COMMANDS=)
}
# rt_in_clone <command...> — run a helper with the clone as the scratch
# repository, so e2e_run_fence runs there (named under the scenario's folder,
# as the harness requires, not by job.json's resolved path).
rt_in_clone() {
  local keep="$E2E_REPO"
  E2E_REPO="$E2E_DIR/area/worktrees/issue-7"
  "$@"
  E2E_REPO="$keep"
}
# rt_listing — the path and sha256 of every file under J/round-*/ and
# J/in-copies/, one per line, sorted.
rt_listing() {
  (cd "$RT_J" && find round-* in-copies -type f 2>/dev/null | LC_ALL=C sort | while IFS= read -r f; do
    printf '%s %s\n' "$f" "$(_e2e_sha256 "$f")"
  done)
}
# rt_cmp <expected file> <file> <what> — the two files are byte-equal.
rt_cmp() {
  e2e_expect_equal same "$(cmp -s "$1" "$2" && echo same || echo "differs or absent")" "$3"
  { printf -- '--- %s\n' "$3"; cat "$2" 2>/dev/null || printf '(absent)\n'; } | fe_art
}
# rt_absent <path> <what>
rt_absent() { e2e_expect_equal absent "$([ -e "$1" ] && echo present || echo absent)" "$2"; }

# The Python of the launch scenarios' inputs: gaterec(rnd, head, hits, level,
# files, base) writes J/round-<rnd>/gate-<head>.json, a gate pass with the ten
# categories; ent() a ledger entry (schema fields, its own id, directive and
# intent), led(rnd, *entries) the round's ledger, validated first; route_env
# and ctx_env write J/round-<k>/route.env and J/in-copies/ files as a review
# launch leaves them; start(stage, head) J/stage-start-head; review_out(did,
# files) the out/ files and the engine copies through the launcher's own
# check_review_out.
read -r -d '' RT_LPY <<'PY' || true
import hashlib, json, os, subprocess
import _flow_factory as ff
import _flow_factory_jobs as jobs
import _flow_factory_schema as schema
import _flow_factory_categories as fcat
P = jobs.resolve()
J = jobs.job_dir(P, 7)
H, B = os.environ['RT_H'], os.environ['RT_B']
LEDGER_SCHEMA = os.path.join(ff.PLUGIN_ROOT, 'schemas', 'v1', 'factory-ledger.schema.json')
DEF = {'models': {'low': 'haiku', 'medium': 'sonnet', 'high': 'opus'}, 'strongest': 'opus'}
def job():
    return json.load(open(os.path.join(J, 'job.json'), encoding='utf-8'))
def put(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'w', encoding='utf-8') as fh:
        fh.write(text)
def gaterec(rnd, head=None, hits=(), level='normal', files=('b.txt',), base=None, ran='2026-11-16T00:00:00Z'):
    head = head or H
    rec = {'head_sha': head, 'base_sha': base or B, 'merge_base': base or B,
           'gate_def_ref': 'refs/remotes/origin/main@%s none' % (base or B),
           'interpreter': '/usr/bin/python3', 'commands': [], 'advisory_checks': [], 'protected_violations': [],
           'goal_status': None, 'goal_hash_ok': None,
           'diff_risk': {'level': level, 'high': level != 'normal', 'reason': None, 'files': list(files)},
           'timeout_seconds': None, 'round': rnd, 'ran_at': ran, 'reused_from': None,
           'definition_sha256': '0' * 64, 'result': 'pass',
           'categories': [{'name': n, 'hit': n in hits, 'paths': [], 'detail': ''} for n in fcat.NAMES],
           'categories_sha256': '0' * 64}
    path = os.path.join(J, 'round-%d' % rnd, 'gate-%s.json' % head)
    put(path, json.dumps(rec))
    return path
def rte(risk='low', runs=1, integration=False, critic=False, head=None, basis='gate_record'):
    return {'risk': risk, 'security_runs': runs, 'integration': integration, 'critic': critic,
            'head': head or H, 'basis': basis}
def ent(kind, rnd, k, i=None, stage='review', head=None, findings=(), resolved=(), route=None, text=None):
    return {'kind': kind, 'stage': stage, 'round': rnd, 'directive': 'issue-7-j1-%s-%d' % (stage, k),
            'intent': 'issue-7-j1-27-%d' % k, 'id': i or 100 + k, 'head_end': head or H,
            'sha256': hashlib.sha256((text if text is not None else 'body %d' % k).encode('utf-8')).hexdigest(),
            'cycle': 1, 'findings': list(findings), 'resolved': list(resolved), 'escalated': [], 'disputed': [],
            'route': (route or rte()) if kind == 'review' else None}
def led(rnd, *entries):
    errs = schema.validate(list(entries), LEDGER_SCHEMA)
    print('ledger round-%d valid %s' % (rnd, errs == []))
    put(os.path.join(J, 'round-%d' % rnd, 'ledger.json'), json.dumps(list(entries)))
def route_env(rnd, text):
    put(os.path.join(J, 'round-%d' % rnd, 'route.env'), text)
def ctx_env(marker=1, resolution=1, cycle=1):
    put(os.path.join(J, 'in-copies', 'review-context.env'),
        'PR_NUM=12\nPR_HEAD_OID=%s\nPR_BASE_REF=main\nPR_BASE_OID=%s\nLINKED_ISSUE=7\nREVIEW_MODE=self\n'
        'REVIEW_CYCLE=%d\nROUTE_CYCLE=1\nMARKER_CYCLE=%d\nRESOLUTION_CYCLE=%d\n' % (H, B, cycle, marker, resolution))
def start(stage, head=None):
    put(os.path.join(J, 'stage-start-head'), json.dumps({'stage': stage, 'head': head or H, 'exclude': []}))
def review_out(did, files):
    import _flow_factory_launch as flaunch
    out = os.path.join(job()['io_dir'], 'out')
    for name, text in files.items():
        put(os.path.join(out, name), text)
    flaunch.check_review_out(P, job(), did)
    print('copies made %s' % ' '.join(sorted(os.listdir(os.path.join(J, 'review', did)))))
PY
rt_lpy() { fe_py "$RT_LPY
$1"; }
# rt_stored <directive id> <head> — the worker directive as the job's current
# one, its result as the launcher writes it (completed, stage_succeeded, the
# head given), the lease a finished launcher leaves, and the stored
# stage_succeeded event (the markers file's mk_stored for a worker).
rt_stored() {
  local did="$1" dead stage
  stage=$(printf '%s' "$did" | cut -d- -f4)
  fe_directive "$did" "d['started_at'] = '2026-11-16T00:00:00Z'"
  rt_job ".directive = \"$did\" | .holds_slot = true | .slot = 0 | .stage_launches = {\"$stage\": 1}"
  mkdir -p "$RT_J/results" "$RT_J/pending"
  jq -n --arg d "$did" --arg h "$2" '{directive: $d, outcome: "completed",
    written_at: "2026-11-16T00:00:00Z", event: "stage_succeeded", session_id: null, num_turns: null,
    api_error_status: null, is_error: null, permission_denials: null, terminal_reason: null,
    charged_usd: null, charge_basis: null, total_cost_usd: null, since_last_usd: null, head: $h}' \
    > "$RT_J/results/$did.json"
  dead=$(_fe_in_scratch sh -c 'echo $$')
  jq -n --arg d "$did" --argjson p "$dead" '{directive: $d, kind: "worker", host: "h", launcher_pid: $p,
    launcher_start: "Mon Nov 16 00:00:00 2026", started_at: "2026-11-16T00:00:00Z",
    heartbeat_at: "2026-11-16T00:00:00Z", child_pid: $p, child_pgid: $p, child_start: null, revoked_at: null}' \
    > "$RT_J/directives/$did.lease.json"
  jq -n --arg d "$did" '{event: "stage_succeeded", args: {directive: $d}, channel: "launcher",
    caller: {pid: 4242, start: "Mon Nov 16 00:00:00 2026", ancestry: [4242, 1]}, facts: {},
    raised_at: "2026-11-16T00:00:00Z"}' > "$RT_J/pending/00000000000000000001-stage_succeeded.json"
}

# rt_route_text <risk> <surfaces> <categories> <model> <security model>
# <runs> <integration> <critic> <basis> — route.env as design-step F-05
# writes it, the head H: fifteen lines in the reference's order.
rt_route_text() {
  printf 'ROUTE_RISK=%s\nROUTE_SURFACES=%s\nROUTE_CATEGORIES=%s\n' "$1" "$2" "$3"
  printf 'MODEL_CODE_REVIEWER=%s\nMODEL_CONVENTION_CHECKER=%s\nMODEL_TEST_RUNNER=%s\nMODEL_ERROR_HANDLER_INSPECTOR=%s\n' "$4" "$4" "$4" "$4"
  printf 'MODEL_SECURITY_REVIEWER=%s\nMODEL_INTEGRATION_VERIFIER=%s\nMODEL_FINDING_CRITIC=%s\n' "$5" "$4" "$4"
  printf 'SECURITY_RUNS=%s\nINTEGRATION=%s\nCRITIC=%s\nROUTE_HEAD=%s\nROUTE_BASIS=%s\n' "$6" "$7" "$8" "${RT_ROUTE_HEAD:-$RT_H}" "$9"
}
# rt_ctx_text <head> <base> <review cycle> <marker cycle> <resolution cycle>
# — review-context.env as design-step F-06 writes it for PR 12 and issue 7.
rt_ctx_text() {
  printf 'PR_NUM=12\nPR_HEAD_OID=%s\nPR_BASE_REF=main\nPR_BASE_OID=%s\nLINKED_ISSUE=7\nREVIEW_MODE=self\n' "$1" "$2"
  printf 'REVIEW_CYCLE=%s\nROUTE_CYCLE=1\nMARKER_CYCLE=%s\nRESOLUTION_CYCLE=%s\n' "$3" "$4" "$5"
}
# rt_launched <directive id> <label> — the pass's exit status, the job's
# current directive, and the launcher's end.
rt_launched() {
  e2e_expect_equal 0 "$E2E_RC" "$2: the pass's exit status ($E2E_ERR)"
  e2e_expect_equal "$1" "$(jq -r '.directive // "none"' "$RT_J/job.json")" "$2: the directive the launch made"
  rt_lfinish "$1"
}

# ---------------------------------------------------------------- RT-L1
if rt_run RT-L1; then
_flow_test_begin "factory launch: a review launch writes route.env, its copy and review-context.env from the gate record at the head (RT-L1)"
# Source: plan W6-1 RT-L1; design-step F-05 launch (the route for L =
# job.head_sha from the gate record at L, written to J/round-<k>/route.env
# and J/in-copies/review-route.env, which rewrite_in copies to in/), F-05's
# route (both risks normal, no hit: low; the default models of Q1: low
# haiku; no UI path and no intake surface: no ui; ROUTE_BASIS gate_record)
# and F-06 (the ten keys: PR_BASE_OID the newest gate record's B,
# REVIEW_CYCLE max(round, 1), MARKER_CYCLE and RESOLUTION_CYCLE the ledger's
# counts + 1, none here); F-07 (pr-feedback.md's header line).
rt_lsetup rt-l1-review-launch "job 7 in review, round 1, no directive, a gate pass at H in round 1 (diff normal, files [b.txt], no category hit); one pass under the ordinary seam -> the review launch writes J/round-1/route.env, J/in-copies/review-route.env and in/review-route.env equal to the low route written out here, in/review-context.env with the ten keys, and in/pr-feedback.md headed for PR 12 at H" review
rt_lpy "gaterec(1)"
rt_lnext
rt_launched issue-7-j1-review-1 "RT-L1"
rt_route_text low "" "" haiku haiku 1 off off gate_record > "$E2E_DIR/expected-route.env"
rt_cmp "$E2E_DIR/expected-route.env" "$RT_J/round-1/route.env" "J/round-1/route.env"
rt_cmp "$E2E_DIR/expected-route.env" "$RT_J/in-copies/review-route.env" "J/in-copies/review-route.env"
rt_cmp "$E2E_DIR/expected-route.env" "$RT_IO/in/review-route.env" "in/review-route.env"
rt_ctx_text "$RT_H" "$RT_B" 1 1 1 > "$E2E_DIR/expected-ctx.env"
rt_cmp "$E2E_DIR/expected-ctx.env" "$RT_IO/in/review-context.env" "in/review-context.env"
e2e_expect_equal "<!-- factory-pr-feedback pr=12 head=$RT_H -->" "$(head -n 1 "$RT_IO/in/pr-feedback.md" 2>/dev/null)" "in/pr-feedback.md's first line"
fi

# ---------------------------------------------------------------- RT-L2
if rt_run RT-L2; then
_flow_test_begin "factory launch: a review at a head with no gate record launches on the heaviest route, the clone passes the checkout fence, and the gate follows (RT-L2)"
# Source: plan W6-1 RT-L2; design-step F-05 (no usable gate record at L:
# the heaviest route, ROUTE_BASIS=no_gate_record; risk high, surfaces ui and
# security, security twice on the strongest model, integration and critic
# on; Q1's high model opus and strongest opus) and F-06 (L = job.head_sha,
# the clone's HEAD, which REVIEW_CHECKOUT_BLOCK requires, review.md
# REVIEW_CHECKOUT_BLOCK); T rows 27g and 23 (a clean review whose ledger the
# gate route at H2 has not passed goes back to the gate, which runs at H2;
# the review's heaviest route then counts there).
rt_lsetup rt-l2-no-record "job 7 in review after rows 29 and 44r: head_sha H2, a commit the review made after H and pushed; the only gate record is at H (round 1); pass 1 -> the review launch does not wait, route.env is the heaviest route with ROUTE_BASIS=no_gate_record, and REVIEW_CHECKOUT_BLOCK run in the clone on the written in/ files prints no refusal; pass 2 on the stand-in's clean result -> row 27g, the gate directive runs at H2; pass 3 -> row 23" review
e2e_plugin_copy bin/flow-risk-check.sh "$RT_RISK_NORMAL"
rt_lpy "gaterec(1)"
_fe_in_scratch sh -c 'cd "$1" && printf "three\n" > c.txt && git add c.txt && git commit -q -m review && git push -q "$2" HEAD:refs/heads/feature/issue-7-x-2' _ "$RT_C" "$E2E_DIR/origin.git" \
  || _e2e_result fail "RT-L2: the review's commit H2, pushed"
RT_H2=$(_fe_in_scratch git -C "$RT_C" rev-parse HEAD)
fe_mask_text "$RT_H2" "<H2>"
rt_job ".head_sha = \"$RT_H2\""
_fe_world "PR 12's head is H2" --arg h "$RT_H2" '.pulls |= map(if .number == 12 then .head_sha = $h else . end)'
rt_lnext
rt_launched issue-7-j1-review-1 "RT-L2 pass 1"
RT_ROUTE_HEAD=$RT_H2 rt_route_text high "ui,security" "" opus opus 2 on on no_gate_record > "$E2E_DIR/expected-route.env"
rt_cmp "$E2E_DIR/expected-route.env" "$RT_IO/in/review-route.env" "in/review-route.env"
e2e_expect_equal "PR_HEAD_OID=$RT_H2" "$(/usr/bin/grep '^PR_HEAD_OID=' "$RT_IO/in/review-context.env" 2>/dev/null)" "in/review-context.env's PR_HEAD_OID"
# The fence needs a live lease; the finished launcher's own lease is put
# back before the next pass reads it.
cp "$RT_J/directives/issue-7-j1-review-1.lease.json" "$E2E_DIR/lease.keep"
rt_lease issue-7-j1-review-1
rt_worker_env issue-7-j1-review-1
rt_in_clone e2e_run_fence "${RT_WENV[@]}" "$E2E_ACTIVE_PLUGIN/commands/review.md" '# REVIEW_CHECKOUT_BLOCK_BEGIN' 12
cp "$E2E_DIR/lease.keep" "$RT_J/directives/issue-7-j1-review-1.lease.json"
# REVIEW_TREE is git's top level of the clone (review.md); REVIEW_MODE=self
# gives REVIEW_RUN_PR_COMMANDS=yes (review.md REVIEW_CHECKOUT_BLOCK).
e2e_expect_equal "0|FACTORY_MODE=on
REVIEW_TREE=$(cd "$RT_C" && pwd -P)
REVIEW_RUN_PR_COMMANDS=yes" "$E2E_RC|$E2E_OUT" "REVIEW_CHECKOUT_BLOCK: exit status|stdout ($E2E_ERR)"
e2e_expect_err_lacks "refusing"
# Row 27g's marker posts are made by the passes after it; the gate launches
# once they are done (up to four passes).
for RT_I in 1 2 3 4; do
  rt_lnext
  e2e_expect_equal 0 "$E2E_RC" "pass 2.$RT_I's exit status ($E2E_ERR)"
  [ "$(jq -r '.directive // "none"' "$RT_J/job.json")" = issue-7-j1-gate-1 ] && break
done
e2e_expect_equal "27g gate" "$(jq -r 'select(.type == "transition" and (.row | startswith("66") | not)) | "\(.row) \(.to)"' "$RT_J/events.jsonl" | tr '\n' ' ' | sed 's/ $//')" "pass 2: the row and the state"
RT_GD=$(jq -r '.directive // "none"' "$RT_J/job.json")
e2e_expect_equal issue-7-j1-gate-1 "$RT_GD" "pass 2: the gate directive"
rt_lfinish "$RT_GD"
e2e_expect_equal "$RT_H2" "$(jq -r '.gate.head_sha // .head // empty' "$RT_J/results/$RT_GD.json" 2>/dev/null)" "the gate ran at H2"
for RT_I in 1 2 3; do
  rt_lnext
  e2e_expect_equal 0 "$E2E_RC" "pass 3.$RT_I's exit status ($E2E_ERR)"
  [ "$(jq -r .state "$RT_J/job.json")" = sync ] && break
done
e2e_expect_equal "27g 23" "$(jq -r 'select(.type == "transition" and (.row | startswith("66") | not)) | .row' "$RT_J/events.jsonl" | tr '\n' ' ' | sed 's/ $//')" "pass 3: the rows"
e2e_expect_equal sync "$(jq -r .state "$RT_J/job.json")" "pass 3: the state"
fe_art_state 7
fi

# ---------------------------------------------------------------- RT-L3
if rt_run RT-L3; then
_flow_test_begin "factory launch: the rework after row 28 reads the pushed head and gets no review route (RT-L3)"
# Source: plan W6-1 RT-L3; design-step F-06 (PR_HEAD_OID is L =
# job.head_sha, the head row 28 pushed, never a gate record's head) and F-07
# (every launch other than review removes J/in-copies/review-route.env, so
# a rework after a review gets no route file in in/); T row 28.
rt_lsetup rt-l3-rework-head "job 7 in review at H, round 1, with what the review launch left (J/round-1/route.env, J/in-copies/review-route.env and review-context.env); the review committed H2 on top; a stored review result at H2 with finding F1 unresolved -> row 28 pushes H2, and the rework launch's in/review-context.env names the bare origin's job branch head as PR_HEAD_OID; in/review-route.env and J/in-copies/review-route.env are absent" review
rt_lpy "gaterec(1)
r = fcat.route_env_text(fcat.route(job(), json.load(open(os.path.join(J, 'round-1', 'gate-%s.json' % H))), DEF, None))
route_env(1, r)
put(os.path.join(J, 'in-copies', 'review-route.env'), r)
ctx_env()
start('review')"
_fe_in_scratch sh -c 'cd "$1" && printf "three\n" > c.txt && git add c.txt && git commit -q -m review' _ "$RT_C" \
  || _e2e_result fail "RT-L3: the review's commit H2"
RT_H2=$(_fe_in_scratch git -C "$RT_C" rev-parse HEAD)
fe_mask_text "$RT_H2" "<H2>"
export RT_H2
rt_lpy "review_out('issue-7-j1-review-1', {'review-body.md': 'The review.\n<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[F1|P2|test|a.py:1|open|HIGH|consensus] -->\n',
    'resolution-marker.md': 'Resolution.\n<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[] ESCALATED:[] DISPUTED:[] -->\n'})"
e2e_expect_line "copies made resolution-marker.md review-body.md"
rt_stored issue-7-j1-review-1 "$RT_H2"
# Row 28's push and marker posts are made by the passes after it; the rework
# launches once they are done (up to four passes).
for RT_I in 1 2 3 4; do
  rt_lnext
  e2e_expect_equal 0 "$E2E_RC" "pass $RT_I's exit status ($E2E_ERR)"
  [ "$(jq -r '.directive // "none"' "$RT_J/job.json")" = issue-7-j1-rework-1 ] && break
done
e2e_expect_equal "28 rework" "$(jq -r 'select(.type == "transition" and (.row | startswith("66") | not)) | "\(.row) \(.to)"' "$RT_J/events.jsonl" | tr '\n' ' ' | sed 's/ $//')" "the row and the state"
e2e_expect_equal issue-7-j1-rework-1 "$(jq -r '.directive // "none"' "$RT_J/job.json")" "the rework launch's directive"
rt_lfinish issue-7-j1-rework-1
RT_ORIGIN=$(_fe_in_scratch git --git-dir="$E2E_DIR/origin.git" rev-parse -q --verify refs/heads/feature/issue-7-x-2)
e2e_expect_equal "$RT_H2" "$RT_ORIGIN" "the bare origin's job branch is H2"
e2e_expect_equal "PR_HEAD_OID=$RT_ORIGIN" "$(/usr/bin/grep '^PR_HEAD_OID=' "$RT_IO/in/review-context.env" 2>/dev/null)" "in/review-context.env's PR_HEAD_OID"
rt_absent "$RT_IO/in/review-route.env" "in/review-route.env"
rt_absent "$RT_J/in-copies/review-route.env" "J/in-copies/review-route.env"
fi

# ---------------------------------------------------------------- RT-L4
if rt_run RT-L4; then
_flow_test_begin "factory launch: the second review after one rework counts the ledger's markers (RT-L4)"
# Source: plan W6-1 RT-L4; design-step F-06 (REVIEW_CYCLE max(job.round, 1),
# MARKER_CYCLE the engine-posted review markers + 1, RESOLUTION_CYCLE the
# engine-posted resolution markers + 1).
rt_lsetup rt-l4-cycles "job 7 in review, round 1, after one review in round 0 (its review and resolution markers in the round-0 ledger) and one rework (its resolution marker in the round-1 ledger); a gate record at H -> in/review-context.env has REVIEW_CYCLE=1, MARKER_CYCLE=2 and RESOLUTION_CYCLE=3" review
rt_lpy "gaterec(1)
led(0, ent('review', 0, 1, findings=['F1']), ent('resolution', 0, 2))
led(1, ent('resolution', 1, 3, stage='rework', resolved=['F1']))"
e2e_expect_line "ledger round-0 valid True"
e2e_expect_line "ledger round-1 valid True"
rt_lnext
rt_launched issue-7-j1-review-1 "RT-L4"
rt_ctx_text "$RT_H" "$RT_B" 1 2 3 > "$E2E_DIR/expected-ctx.env"
rt_cmp "$E2E_DIR/expected-ctx.env" "$RT_IO/in/review-context.env" "in/review-context.env"
fi

# ---------------------------------------------------------------- RT-L5
if rt_run RT-L5; then
_flow_test_begin "factory launch: PR_BASE_OID is the newest gate record's base, else the main checkout's base ref (RT-L5)"
# Source: plan W6-1 RT-L5; design-step F-06 (PR_BASE_OID the base_sha of the
# newest gate record, else the B the gate would read now: the commit of
# refs/remotes/origin/<base> in the main checkout).
# rt_l5_move — origin's main moves one commit past B, and the main
# checkout fetches it (RT-L5a; RT-L5b leaves the fetch to the pass).
rt_l5_move() {
  _fe_in_scratch sh -c 'printf "main two\n" > m.txt && git add m.txt && git commit -q -m main2 && git push -q origin HEAD:main && git fetch -q origin' \
    || _e2e_result fail "RT-L5: origin's main moved"
  RT_B2=$(_fe_in_scratch git rev-parse refs/remotes/origin/main)
  fe_mask_text "$RT_B2" "<B2>"
}
rt_lsetup rt-l5a-record-base "job 7 in review with a gate record at H whose base is B; origin's main then moves to B2 -> PR_BASE_OID=B" review
rt_lpy "gaterec(1)"
rt_l5_move
rt_lnext
rt_launched issue-7-j1-review-1 "RT-L5 (record)"
e2e_expect_equal "PR_BASE_OID=$RT_B" "$(/usr/bin/grep '^PR_BASE_OID=' "$RT_IO/in/review-context.env" 2>/dev/null)" "with a gate record: PR_BASE_OID"
# The B the gate reads now is the main checkout's refs/remotes/origin/<base>
# after the pass's own base fetch (the tiers() fetch every pass makes, E-02
# step 1), so RT-L5b moves origin's main without moving that ref: origin
# takes the new commit from the main checkout, and the scenario does not
# fetch. Only the pass's fetch can bring B2, so a launch that read a ref the
# pass did not fetch (the clone's, or the stale one) gives B. Before the
# pass, review_context_text is called on its own: it reads the ref as it is
# and fetches nothing itself, so it gives the stale B and leaves the ref at
# B (a fetch of its own would give B2).
rt_lsetup rt-l5b-main-base "job 7 in review with no gate record; origin's main moves to B2 and the scenario does not fetch, so the main checkout's refs/remotes/origin/main is still B -> review_context_text called alone gives PR_BASE_OID=B and leaves the ref at B; then a pass gives PR_BASE_OID=B2, from the pass's own fetch, and refs/remotes/origin/main is B2 after it" review
_fe_in_scratch sh -c 'printf "main two\n" > m.txt && git add m.txt && git commit -q -m main2 \
    && git --git-dir="$1" fetch -q "$2" HEAD && git --git-dir="$1" update-ref refs/heads/main FETCH_HEAD' _ "$E2E_DIR/origin.git" "$E2E_REPO" \
  || _e2e_result fail "RT-L5b: origin's main moved"
RT_B2=$(_fe_in_scratch git --git-dir="$E2E_DIR/origin.git" rev-parse refs/heads/main)
fe_mask_text "$RT_B2" "<B2>"
e2e_expect_equal "$RT_B" "$(_fe_in_scratch git rev-parse refs/remotes/origin/main)" "before the pass: the main checkout's refs/remotes/origin/main"
e2e_expect_equal "$(_fe_in_scratch git rev-parse HEAD)" "$RT_B2" "before the pass: origin's main is the new commit B2"
rt_lpy "import _flow_factory_markers as fm
text = fm.review_context_text(P, job())
print('l5b-alone %s' % [x for x in text.splitlines() if x.startswith('PR_BASE_OID=')][0])"
e2e_expect_equal 0 "$E2E_RC" "the direct call's exit status ($E2E_ERR)"
e2e_expect_line "l5b-alone PR_BASE_OID=$RT_B"
e2e_expect_equal "$RT_B" "$(_fe_in_scratch git rev-parse refs/remotes/origin/main)" "after the direct call: the main checkout's refs/remotes/origin/main"
rt_lnext
rt_launched issue-7-j1-review-1 "RT-L5 (no record)"
e2e_expect_equal "PR_BASE_OID=$RT_B2" "$(/usr/bin/grep '^PR_BASE_OID=' "$RT_IO/in/review-context.env" 2>/dev/null)" "with no gate record: PR_BASE_OID"
e2e_expect_equal "$RT_B2" "$(_fe_in_scratch git rev-parse refs/remotes/origin/main)" "after the pass: the main checkout's refs/remotes/origin/main"
fi

# ---------------------------------------------------------------- RT-L5c
if rt_run RT-L5c; then
_flow_test_begin "factory launch: with no gate record and no base ref, no review launch is made and the context is refused review_context_no_base (RT-L5c)"
# Source: design-step F-06 (PR_BASE_OID the newest gate record's base, else
# the commit of refs/remotes/origin/<base> in the main checkout; with
# neither there is no base to name, refused review_context_no_base) and F-07
# (a launch file that cannot be computed prints LAUNCH_WAIT job=<key>
# reason=<why> and makes no directive). Every pass fetches origin's <base>
# before it launches (E-02 step 1), so the base ref is gone only when origin
# has no main either; then the fetch fails, and the launch's pre-launch
# check, which reads B through base_sha(), raises CannotCheck and the launch
# waits before launch_files. So a pass that reaches launch_files has
# fetched the base ref, and the LAUNCH_WAIT reason=review_context_no_base
# line is not reached here; the refusal that line reports is pinned by
# calling review_context_text on the same job and checkout.
rt_lsetup rt-l5c-no-base "job 7 in review with no gate record; origin's main and the main checkout's refs/remotes/origin/main are deleted -> the pass prints BASE_FETCH_FAILED and makes no directive, attempt 0 and no stage launch; review_context_text for the job is then refused review_context_no_base; after update-ref puts refs/remotes/origin/main back at B it gives PR_BASE_OID=B" review
{ _fe_in_scratch git --git-dir="$E2E_DIR/origin.git" update-ref -d refs/heads/main \
    && _fe_in_scratch git update-ref -d refs/remotes/origin/main; } || _e2e_result fail "RT-L5c: deleted origin's main and refs/remotes/origin/main"
e2e_expect_equal "" "$(_fe_in_scratch git rev-parse -q --verify refs/remotes/origin/main)" "before the pass: no refs/remotes/origin/main"
rt_lnext
e2e_expect_equal 0 "$E2E_RC" "the pass's exit status ($E2E_ERR)"
e2e_expect_out "BASE_FETCH_FAILED job=issue-7-j1 ref=origin/main"
rt_nodir issue-7-j1-review-1 "the launch"
e2e_expect_equal "0 {}" "$(jq -c '"\(.attempt) \(.stage_launches)"' "$RT_J/job.json" | tr -d '"')" "attempt and stage_launches"
rt_lpy "import _flow_factory_markers as fm
def ctx(label):
    try:
        text = fm.review_context_text(P, job())
        print('%s %s' % (label, [x for x in text.splitlines() if x.startswith('PR_BASE_OID=')][0]))
    except ff.Refused as e:
        print('%s refused %s' % (label, e))
ctx('l5c-none')
subprocess.run([ff.which_real('git'), 'update-ref', 'refs/remotes/origin/main', B], cwd=P.main, check=True)
ctx('l5c-ref')"
e2e_expect_equal 0 "$E2E_RC" "the direct calls' exit status ($E2E_ERR)"
e2e_expect_line "l5c-none refused review_context_no_base"
e2e_expect_line "l5c-ref PR_BASE_OID=$RT_B"
fe_art_state 7
fi

# ---------------------------------------------------------------- RT-L6
if rt_run RT-L6; then
_flow_test_begin "factory launch: a rework's pr-feedback.md lists trusted and engine items per endpoint, and its reply targets stay engine-only (RT-L6)"
# Source: plan W6-1 RT-L6; design-step F-07 (items whose association is on
# the trust list or that the engine posted, matched per endpoint and never
# across them; the ids of the top-level inline items listed go to
# J/round-<k>/feedback-<did>.json through feedback_ids_text, which is not
# copied to in/; no route file for rework); the trust list is merge's
# default, OWNER, MEMBER and COLLABORATOR (merge.md TRUST_DEFAULT);
# feedback_ids_text's bytes are the ledger's canonical form (json.dumps
# with sort_keys and indent 2, then LF; MK-L1).
rt_lsetup rt-l6-feedback "job 7 in rework, round 1; on PR 12: a MEMBER review 503, a NONE conversation comment 504, the engine's review 500 (association CONTRIBUTOR, named by the round-1 ledger's review entry), a NONE inline comment 500, and a top-level MEMBER inline comment 502 -> in/pr-feedback.md lists review 503, review 500 and inline 502, not conversation 504 or inline 500; J/round-1/feedback-issue-7-j1-rework-1.json is feedback_ids_text([502]) and is not under in/; no review route file" rework
fe_world_assoc flow-e2e-engine CONTRIBUTOR
fe_world_assoc member1 MEMBER
RT_EBODY='<!-- FLOW_FACTORY job=issue-7-j1 event=issue-7-j1-27-1 -->
The review.
<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[] -->'
_fe_world "RT-L6 items" --arg eb "$RT_EBODY" '
  .reviews["12"] = [{id: 500, author: {login: "flow-e2e-engine", type: "User"}, body: $eb, state: "COMMENTED", submitted_at: "2026-11-16T00:00:00Z"},
                    {id: 503, author: {login: "member1", type: "User"}, body: "Please rename the port.", state: "COMMENTED", submitted_at: "2026-11-16T00:01:00Z"}]
  | .comments["12"] = [{id: 504, author: {login: "outsider", type: "User"}, body: "An outsider says hi.", created_at: "2026-11-16T00:02:00Z", updated_at: "2026-11-16T00:02:00Z"}]
  | .inline["12"] = [{id: 500, author: {login: "outsider", type: "User"}, path: "a.txt", body: "An outsider inline note.", in_reply_to_id: null, created_at: "2026-11-16T00:03:00Z", updated_at: "2026-11-16T00:03:00Z"},
                     {id: 502, author: {login: "member1", type: "User"}, path: "b.txt", body: "Check this line.", in_reply_to_id: null, created_at: "2026-11-16T00:04:00Z", updated_at: "2026-11-16T00:04:00Z"}]
  | .next_id = 600'
export RT_EBODY
rt_lpy "led(1, ent('review', 1, 1, i=500, text=os.environ['RT_EBODY']))"
e2e_expect_line "ledger round-1 valid True"
rt_lnext
rt_launched issue-7-j1-rework-1 "RT-L6"
RT_FB="$RT_IO/in/pr-feedback.md"
e2e_expect_equal 1 "$(/usr/bin/grep -c '^### review 503 by @member1 ' "$RT_FB" 2>/dev/null)" "the MEMBER review is listed"
e2e_expect_equal 1 "$(/usr/bin/grep -c '^### review 500 by @flow-e2e-engine ' "$RT_FB" 2>/dev/null)" "the engine review is listed"
e2e_expect_equal 1 "$(/usr/bin/grep -c '^### inline 502 by @member1 ' "$RT_FB" 2>/dev/null)" "the MEMBER inline comment is listed"
e2e_expect_equal 0 "$(/usr/bin/grep -c '^### conversation 504 ' "$RT_FB" 2>/dev/null)" "the NONE conversation comment is not listed"
e2e_expect_equal 0 "$(/usr/bin/grep -c '^### inline 500 ' "$RT_FB" 2>/dev/null)" "the NONE inline comment with the engine review's id is not listed"
printf '{\n  "inline": [\n    502\n  ]\n}\n' > "$E2E_DIR/expected-ids.json"
rt_cmp "$E2E_DIR/expected-ids.json" "$RT_J/round-1/feedback-issue-7-j1-rework-1.json" "J/round-1/feedback-issue-7-j1-rework-1.json"
rt_absent "$RT_IO/in/feedback-issue-7-j1-rework-1.json" "the feedback ids under in/"
rt_absent "$RT_IO/in/review-route.env" "in/review-route.env"
rt_absent "$RT_J/in-copies/review-route.env" "J/in-copies/review-route.env"
fi

# rt_l78_seed — what a review launch left before a rework: J/round-1/route.env
# and J/in-copies/review-route.env, review-context.env (MARKER_CYCLE 1) and
# pr-feedback.md, and the review's pair in the round-1 ledger; the job in
# rework in round 2 (row 28 raised it), so the rework's own review-context.env
# would differ from the one there (REVIEW_CYCLE 2, MARKER_CYCLE 2).
rt_l78_seed() {
  rt_lpy "gaterec(1)
r = fcat.route_env_text(fcat.route(job(), json.load(open(os.path.join(J, 'round-1', 'gate-%s.json' % H))), DEF, None))
route_env(1, r)
put(os.path.join(J, 'in-copies', 'review-route.env'), r)
ctx_env()
put(os.path.join(J, 'in-copies', 'pr-feedback.md'), '<!-- factory-pr-feedback pr=12 head=%s -->\n' % H)
led(1, ent('review', 1, 1, findings=['F1']), ent('resolution', 1, 2))"
  e2e_expect_line "ledger round-1 valid True"
}

# ---------------------------------------------------------------- RT-L7
if rt_run RT-L7; then
_flow_test_begin "factory launch: a PR list that fails makes the launch wait and write nothing (RT-L7)"
# Source: plan W6-1 RT-L7; design-step F-07 (a read that fails prints
# LAUNCH_WAIT job=<key> reason=pr_feedback_unreadable and the launch waits,
# no attempt counted; every text is computed before any is written, so a
# launch that waits writes none of them).
rt_lsetup rt-l7-list-fails "job 7 in rework, round 2, after a review launch wrote its files; the world's PR-comments list fails for PR 12 -> LAUNCH_WAIT job=issue-7-j1 reason=pr_feedback_unreadable, no directive, attempt 0 and no stage launch, and the listing of J/round-*/ and J/in-copies/ (path and sha256) the same after the pass as before it" rework "d['round'] = 2"
rt_l78_seed
fe_world_knob pr_comments_list_fails '[12]'
RT_BEFORE=$(rt_listing)
rt_lnext
e2e_expect_equal 0 "$E2E_RC" "the pass's exit status ($E2E_ERR)"
e2e_expect_out "LAUNCH_WAIT job=issue-7-j1 reason=pr_feedback_unreadable"
rt_nodir issue-7-j1-rework-1 "the launch"
e2e_expect_equal "0 {}" "$(jq -c '"\(.attempt) \(.stage_launches)"' "$RT_J/job.json" | tr -d '"')" "attempt and stage_launches"
e2e_expect_equal "$RT_BEFORE" "$(rt_listing)" "the listing of J/round-*/ and J/in-copies/"
{ printf -- '--- listing\n%s\n' "$RT_BEFORE"; } | fe_art
fe_art_state 7
fi

# ---------------------------------------------------------------- RT-L8
if rt_run RT-L8; then
_flow_test_begin "factory launch: a trust list that cannot be resolved makes the launch wait and write nothing (RT-L8)"
# Source: plan W6-1 RT-L8; design-step F-07 (a trust list that cannot be
# resolved, trust_block_unreadable (F-15: merge.md without its markers),
# prints LAUNCH_WAIT job=<key> reason=trust_list_unreadable and writes
# none of the launch's files).
rt_lsetup rt-l8-trust "job 7 in rework, round 2, after a review launch wrote its files; the engine's install a copy whose merge.md has neither # MARKERTRUST_GATE_BEGIN nor # MARKERTRUST_GATE_END -> LAUNCH_WAIT job=issue-7-j1 reason=trust_list_unreadable, no directive, the listing unchanged" rework "d['round'] = 2"
rt_l78_seed
e2e_plugin_copy commands/merge.md "$(awk '$0 != "# MARKERTRUST_GATE_END" && $0 != "# MARKERTRUST_GATE_BEGIN"' "$E2E_PLUGIN_DIR/commands/merge.md")"
RT_BEFORE=$(rt_listing)
rt_lnext
e2e_expect_equal 0 "$E2E_RC" "the pass's exit status ($E2E_ERR)"
e2e_expect_out "LAUNCH_WAIT job=issue-7-j1 reason=trust_list_unreadable"
rt_nodir issue-7-j1-rework-1 "the launch"
e2e_expect_equal "0 {}" "$(jq -c '"\(.attempt) \(.stage_launches)"' "$RT_J/job.json" | tr -d '"')" "attempt and stage_launches"
e2e_expect_equal "$RT_BEFORE" "$(rt_listing)" "the listing of J/round-*/ and J/in-copies/"
fe_art_state 7
fi

# ---------------------------------------------------------------- RT-L9
if rt_run RT-L9; then
_flow_test_begin "factory launch: row 22 writes review-context.env only, and with no PR or head it skips the file and the launch waits (RT-L9)"
# Source: plan W6-1 RT-L9; design-step F-06 (row 22's writer writes
# J/in-copies/review-context.env only; a job with no pr or no head_sha gets
# no file, WARN review_context_skipped job=<key> reason=no_pr, and the
# effect does not fail; the review launch then waits with LAUNCH_WAIT
# job=<key> reason=no_pr before any read, no attempt counted) and F-07.
# The worker pre-check runs first (the user's decision of 2027-01-01), so
# with no PR number the review template's {pr} pauses it prompt_unfilled
# instead; with a PR and no head the pre-check passes and the launch waits.
# (pr-feedback.md is the launch's, not row 22's); T row 22.
# rt_l9 <name> <description> <job edits> — job 7 in gate with a stored
# gate pass at H (no ledger, so no valid review at H) and a paused
# state.json; one pass with an empty seam (the pair's facts are built).
rt_l9() {
  rt_lsetup "$1" "$2" gate "$3"
  printf '%s\n' "$RT_STATE_PAUSED" > "$RT_F/state.json"
  rt_lpy "print(json.dumps({'gate': json.load(open(gaterec(1)))}), file=open(os.path.join(os.environ['E2E_DIR'], 'gate.json'), 'w'))"
  fe_directive issue-7-j1-gate-1 "d['kind'] = 'directive'; d['session_id'] = None; d['prompt_template'] = None; d['allowed_tools'] = None; d['timeout_seconds'] = 7200; d['started_at'] = '2026-11-16T00:00:00Z'"
  rt_job '.directive = "issue-7-j1-gate-1" | .holds_slot = true | .slot = 0 | .stage_launches = {"gate": 1}'
  mkdir -p "$RT_J/results" "$RT_J/pending"
  jq -n --arg h "$RT_H" --slurpfile g "$E2E_DIR/gate.json" '{directive: "issue-7-j1-gate-1", outcome: "completed",
    written_at: "2026-11-16T00:00:00Z", event: "stage_succeeded", session_id: null, num_turns: null,
    api_error_status: null, is_error: null, permission_denials: null, terminal_reason: null,
    charged_usd: null, charge_basis: null, total_cost_usd: null, since_last_usd: null, head: $h} + $g[0]' \
    > "$RT_J/results/issue-7-j1-gate-1.json"
  RT_DEAD=$(_fe_in_scratch sh -c 'echo $$')
  jq -n --argjson p "$RT_DEAD" '{directive: "issue-7-j1-gate-1", kind: "directive", host: "h", launcher_pid: $p,
    launcher_start: "Mon Nov 16 00:00:00 2026", started_at: "2026-11-16T00:00:00Z",
    heartbeat_at: "2026-11-16T00:00:00Z", child_pid: $p, child_pgid: $p, child_start: null, revoked_at: null}' \
    > "$RT_J/directives/issue-7-j1-gate-1.lease.json"
  jq -n '{event: "stage_succeeded", args: {directive: "issue-7-j1-gate-1"}, channel: "launcher",
    caller: {pid: 4242, start: "Mon Nov 16 00:00:00 2026", ancestry: [4242, 1]}, facts: {},
    raised_at: "2026-11-16T00:00:00Z"}' > "$RT_J/pending/00000000000000000001-stage_succeeded.json"
  printf '%s\n' '{}' > "$E2E_DIR/seam.json"
  rt_lnext "$E2E_DIR/seam.json"
  e2e_expect_equal 0 "$E2E_RC" "row 22's pass: exit status ($E2E_ERR)"
  e2e_expect_equal "22 review" "$(jq -r 'select(.type == "transition") | .row' "$RT_J/events.jsonl" 2>/dev/null | tr '\n' ' ')$(jq -r .state "$RT_J/job.json")" "row 22's pass: the row and the state"
}
# rt_l9_wait <label> <line> — the next pass, unpaused, under the ordinary
# seam: the review launch prints <line>, makes no directive and counts no
# attempt.
rt_l9_wait() {
  printf '%s\n' "$RT_STATE_PAUSED" | jq -c '.paused_until = null' > "$RT_F/state.json"
  RT_CALLS0=$(wc -l < "$E2E_BIN/fe-gh-calls.log" | tr -d ' ')
  rt_lnext
  e2e_expect_equal 0 "$E2E_RC" "$1: the launch pass's exit status ($E2E_ERR)"
  e2e_expect_out "$2"
  rt_nodir issue-7-j1-review-1 "$1"
  e2e_expect_equal "0 review" "$(jq -r '"\(.attempt) \(.state)"' "$RT_J/job.json")" "$1: attempt and state"
  e2e_expect_equal "" "$(tail -n "+$((RT_CALLS0 + 1))" "$E2E_BIN/fe-gh-calls.log" | /usr/bin/grep -E 'None|pulls/12/reviews|pulls/12/comments|issues/12/comments')" "$1: the pass's gh calls naming pulls/None or a PR list"
}
rt_l9 rt-l9a-row22 "job 7 in gate with pr 12 and head_sha H; a stored gate pass at H and no ledger; one pass -> row 22, J/in-copies/review-context.env with the ten keys (PR_BASE_OID the gate record's B), no J/in-copies/pr-feedback.md" ""
rt_ctx_text "$RT_H" "$RT_B" 1 1 1 > "$E2E_DIR/expected-ctx.env"
rt_cmp "$E2E_DIR/expected-ctx.env" "$RT_J/in-copies/review-context.env" "J/in-copies/review-context.env"
rt_absent "$RT_J/in-copies/pr-feedback.md" "J/in-copies/pr-feedback.md"
fe_art_state 7
rt_l9 rt-l9b-no-pr "the same with job.pr null -> row 22 applies, the job is in review, no J/in-copies/review-context.env, WARN review_context_skipped job=issue-7-j1 reason=no_pr; the next pass's review launch prints PAUSED prompt_unfilled (the pre-check runs first) and no LAUNCH_WAIT line, starts no directive, counts no attempt and makes no gh call naming pulls/None or a PR list" "d['pr'] = None"
e2e_expect_out "WARN review_context_skipped job=issue-7-j1 reason=no_pr"
rt_absent "$RT_J/in-copies/review-context.env" "no pr: J/in-copies/review-context.env"
rt_l9_wait "no pr" "PAUSED prompt_unfilled job=issue-7-j1 stage=review next: the job has no PR number yet"
e2e_expect_no_out "LAUNCH_WAIT job=issue-7-j1"
fe_art_state 7
rt_l9 rt-l9c-no-head "the same with pr 12 and head_sha null -> the same outcome: row 22, no file, the WARN line, then LAUNCH_WAIT reason=no_pr and no list call for PR 12" "d['head_sha'] = None"
e2e_expect_out "WARN review_context_skipped job=issue-7-j1 reason=no_pr"
rt_absent "$RT_J/in-copies/review-context.env" "no head: J/in-copies/review-context.env"
rt_l9_wait "no head" "LAUNCH_WAIT job=issue-7-j1 reason=no_pr"
fe_art_state 7
fi

# ---------------------------------------------------------------- RT-K1b
if rt_run RT-K1b; then
_flow_test_begin "factory launch: the review after RT-K1's row 22 runs on the auth route, and a heavier earlier review of the round raises the route (RT-K1b)"
# Source: plan W6-1 RT-K1b; design-step F-05 (the launch route for L from
# the gate record at L: an auth hit gives SECURITY_RUNS=2; then each axis
# takes the larger of this route's and the round's latest review entry's)
# and Q1. The second case is not in the plan's text: with the first case
# alone the auth hit gives SECURITY_RUNS=2 whether or not the earlier
# review is read, so it adds a gate record with no hit and a round-1 review
# entry whose route is high with every axis on (the launch route is then
# high with two security runs, the integration verifier and the critic;
# low if the entry were not read).
rt_lsetup rt-k1b-auth "RT-K1's job (in gate, round 1, a low-route review at H' in the round-1 ledger, H' a commit under auth/) with pr 12 at H'; the gate record file at H' (auth hit) beside the stored gate pass; pass 1 (empty seam, paused) -> row 22; pass 2 (ordinary seam) -> the review launch's J/round-1/route.env has SECURITY_RUNS=2 and ROUTE_BASIS=gate_record" gate
printf '%s\n' "$RT_STATE_PAUSED" > "$RT_F/state.json"
_fe_in_scratch sh -c 'cd "$1" && mkdir -p auth && printf "x\n" > auth/login.py && git add -A && git commit -q -m fix' _ "$RT_C" \
  || _e2e_result fail "RT-K1b: the clone's fix-forward commit"
RT_H=$(_fe_in_scratch git -C "$RT_C" rev-parse HEAD)
fe_mask_text "$RT_H" "<H'>"
export RT_H
rt_job ".head_sha = \"$RT_H\""
_fe_world "PR 12's head is H'" --arg h "$RT_H" '.pulls |= map(if .number == 12 then .head_sha = $h else . end)'
rt_lpy "led(1, ent('review', 1, 1, findings=['F1']), ent('resolution', 1, 2, resolved=['F1']))
p = gaterec(1, hits=('auth',), files=('auth/login.py',))
print(json.dumps({'gate': json.load(open(p))}), file=open(os.path.join(os.environ['E2E_DIR'], 'gate.json'), 'w'))"
e2e_expect_line "ledger round-1 valid True"
fe_directive issue-7-j1-gate-1 "d['kind'] = 'directive'; d['session_id'] = None; d['prompt_template'] = None; d['allowed_tools'] = None; d['timeout_seconds'] = 7200; d['started_at'] = '2026-11-16T00:00:00Z'"
rt_job '.directive = "issue-7-j1-gate-1" | .holds_slot = true | .slot = 0 | .stage_launches = {"gate": 1}'
mkdir -p "$RT_J/results" "$RT_J/pending"
jq -n --arg h "$RT_H" --slurpfile g "$E2E_DIR/gate.json" '{directive: "issue-7-j1-gate-1", outcome: "completed",
  written_at: "2026-11-16T00:00:00Z", event: "stage_succeeded", session_id: null, num_turns: null,
  api_error_status: null, is_error: null, permission_denials: null, terminal_reason: null,
  charged_usd: null, charge_basis: null, total_cost_usd: null, since_last_usd: null, head: $h} + $g[0]' \
  > "$RT_J/results/issue-7-j1-gate-1.json"
RT_DEAD=$(_fe_in_scratch sh -c 'echo $$')
jq -n --argjson p "$RT_DEAD" '{directive: "issue-7-j1-gate-1", kind: "directive", host: "h", launcher_pid: $p,
  launcher_start: "Mon Nov 16 00:00:00 2026", started_at: "2026-11-16T00:00:00Z",
  heartbeat_at: "2026-11-16T00:00:00Z", child_pid: $p, child_pgid: $p, child_start: null, revoked_at: null}' \
  > "$RT_J/directives/issue-7-j1-gate-1.lease.json"
jq -n '{event: "stage_succeeded", args: {directive: "issue-7-j1-gate-1"}, channel: "launcher",
  caller: {pid: 4242, start: "Mon Nov 16 00:00:00 2026", ancestry: [4242, 1]}, facts: {},
  raised_at: "2026-11-16T00:00:00Z"}' > "$RT_J/pending/00000000000000000001-stage_succeeded.json"
printf '%s\n' '{}' > "$E2E_DIR/seam.json"
rt_lnext "$E2E_DIR/seam.json"
e2e_expect_equal 0 "$E2E_RC" "pass 1's exit status ($E2E_ERR)"
e2e_expect_equal "22 review" "$(jq -r 'select(.type == "transition") | .row' "$RT_J/events.jsonl" 2>/dev/null | tr '\n' ' ')$(jq -r .state "$RT_J/job.json")" "pass 1: the row and the state"
printf '%s\n' "$RT_STATE_PAUSED" | jq -c '.paused_until = null' > "$RT_F/state.json"
rt_lnext
rt_launched issue-7-j1-review-1 "RT-K1b pass 2"
e2e_expect_equal "SECURITY_RUNS=2 ROUTE_BASIS=gate_record" "$(/usr/bin/grep -E '^(SECURITY_RUNS|ROUTE_BASIS)=' "$RT_J/round-1/route.env" 2>/dev/null | tr '\n' ' ' | sed 's/ $//')" "J/round-1/route.env"
rt_lsetup rt-k1b-previous "job 7 in review, round 1, at H with a gate record at H that hits nothing (a low route by itself), and a round-1 ledger whose latest review entry's route is high, two security runs, integration and critic on -> the review launch's route.env is high, SECURITY_RUNS=2, INTEGRATION=on, CRITIC=on, every model opus, ROUTE_BASIS=gate_record" review
rt_lpy "gaterec(1)
led(1, ent('review', 1, 1, findings=['F1'], route=rte('high', 2, True, True)), ent('resolution', 1, 2, resolved=['F1']))"
e2e_expect_line "ledger round-1 valid True"
rt_lnext
rt_launched issue-7-j1-review-1 "RT-K1b (previous)"
rt_route_text high "" "" opus opus 2 on on gate_record > "$E2E_DIR/expected-route.env"
rt_cmp "$E2E_DIR/expected-route.env" "$RT_J/round-1/route.env" "the previous entry's axes: J/round-1/route.env"
fi

# ---------------------------------------------------------------- RT-K2
if rt_run RT-K2; then
_flow_test_begin "factory launch: a head gated in two rounds takes the highest round's record, never job.gate (RT-K2)"
# Source: plan W6-1 RT-K2; design-step F-05 launch (the gate record at L is
# the file J/round-<k>/gate-<L>.json of the highest round k holding one,
# never job.gate); an auth hit gives SECURITY_RUNS=2 (F-05, Q1).
rt_lsetup rt-k2-rounds "job 7 in review, round 1, at H; J/round-0/gate-H.json with no hit and J/round-1/gate-H.json with auth hit; job.gate names the round-0 record -> the review launch's route.env has SECURITY_RUNS=2 and ROUTE_CATEGORIES=auth" review
rt_lpy "p0 = gaterec(0)
gaterec(1, hits=('auth',))
d = job(); d['gate'] = {'head_sha': H, 'base_sha': B, 'round': 0, 'result': 'pass', 'record': p0}
put(os.path.join(J, 'job.json'), json.dumps(d, indent=1))"
rt_lnext
rt_launched issue-7-j1-review-1 "RT-K2"
e2e_expect_equal "ROUTE_CATEGORIES=auth SECURITY_RUNS=2" "$(/usr/bin/grep -E '^(ROUTE_CATEGORIES|SECURITY_RUNS)=' "$RT_J/round-1/route.env" 2>/dev/null | tr '\n' ' ' | sed 's/ $//')" "J/round-1/route.env"
fi

# The dispatch lines REVIEW_ROUTE_BLOCK prints for a route (design-step
# F-08; MR-ROUTE1's form): REVIEW_MODE=self, so test-runner runs.
RT_DISPATCH_LOW="ROUTE_STATE=ok
DISPATCH=code-reviewer model=haiku run=1
DISPATCH=convention-checker model=haiku run=1
DISPATCH=test-runner model=haiku run=1
DISPATCH=error-handler-inspector model=haiku run=1
DISPATCH=security-reviewer model=haiku run=1
CRITIC=off"
RT_DISPATCH_HIGH="ROUTE_STATE=ok
DISPATCH=code-reviewer model=opus run=1
DISPATCH=convention-checker model=opus run=1
DISPATCH=test-runner model=opus run=1
DISPATCH=error-handler-inspector model=opus run=1
DISPATCH=security-reviewer model=opus run=1
DISPATCH=security-reviewer model=opus run=2
DISPATCH=integration-verifier model=opus run=1
DISPATCH=finding-critic model=opus run=1
CRITIC=on"
# rt_f_launch <name> <description> <low|high> — a review launch whose gate
# record at H gives a low route (diff normal, b.txt, no hit) or a high one
# with ui and security (diff high, web/App.tsx and b.txt, auth hit); then a
# live lease for the review directive and the worker's variables.
rt_f_launch() {
  rt_lsetup "$1" "$2" review
  if [ "$3" = high ]; then
    rt_lpy "gaterec(1, hits=('auth',), level='high', files=('web/App.tsx', 'b.txt'))"
  else
    rt_lpy "gaterec(1)"
  fi
  rt_lnext
  rt_launched issue-7-j1-review-1 "$1"
  rt_lease issue-7-j1-review-1
  rt_worker_env issue-7-j1-review-1
}

# ---------------------------------------------------------------- RT-F1
if rt_run RT-F1; then
_flow_test_begin "factory launch: REVIEW_ROUTE_BLOCK on the engine-written in/ files prints the dispatch the route implies (RT-F1)"
# Source: plan W6-1 RT-F1; design-step F-05 (the low and the high route),
# F-08 (ROUTE_STATE=ok, one DISPATCH= line per dispatch in the order of
# MR-ROUTE1, finding-critic with MODEL_FINDING_CRITIC when CRITIC=on).
rt_f_launch rt-f1-low "a review launch on a low route; REVIEW_ROUTE_BLOCK run with e2e_run_fence in the clone, a live lease and the worker's variables -> FACTORY_MODE=on, ROUTE_STATE=ok, the five low dispatch lines on haiku, CRITIC=off" low
rt_in_clone e2e_run_fence "${RT_WENV[@]}" "$E2E_ACTIVE_PLUGIN/commands/review.md" '# REVIEW_ROUTE_BLOCK_BEGIN' 12
e2e_expect_equal "0|FACTORY_MODE=on
$RT_DISPATCH_LOW" "$E2E_RC|$E2E_OUT" "low route: exit status|stdout ($E2E_ERR)"
rt_f_launch rt-f1-high "a review launch on a high route with ui and security; the same fence -> two security runs, the integration verifier and the finding critic, every model opus, CRITIC=on" high
rt_in_clone e2e_run_fence "${RT_WENV[@]}" "$E2E_ACTIVE_PLUGIN/commands/review.md" '# REVIEW_ROUTE_BLOCK_BEGIN' 12
e2e_expect_equal "0|FACTORY_MODE=on
$RT_DISPATCH_HIGH" "$E2E_RC|$E2E_OUT" "high route: exit status|stdout ($E2E_ERR)"
fi

# ---------------------------------------------------------------- RT-F2
if rt_run RT-F2; then
_flow_test_begin "factory launch: /flow:review expanded by the platform stand-in in the job clone prints the high route's dispatch (RT-F2)"
# Source: plan W6-1 RT-F2; design-step F-08 (as RT-F1's high case);
# tests/fixtures/factory/platform/claude_platform.py (a /<plugin>:<command>
# prompt is expanded from commands/<command>.md, each ! block run with bash
# and its output put in the user event; claude-bang-match keeps the others
# as text).
rt_f_launch rt-f2-platform "a review launch on a high route with ui and security; in the clone, the worker's variables and a live lease, the platform stand-in run with --plugin-dir (the plugin under test), -p and --output-format stream-json on the prompt /flow:review 12, only the REVIEW_ROUTE_BLOCK fence run -> the user event holds ROUTE_STATE=ok and the high route's DISPATCH= and CRITIC= lines" high
printf '%s\n' "# REVIEW_ROUTE_BLOCK_BEGIN" > "$E2E_BIN/claude-bang-match"
RT_PLUGIN=$(cd "$E2E_ACTIVE_PLUGIN" && pwd -P)
rt_in_clone e2e_run_bin "${RT_WENV[@]}" bin/flow-worker-mode.sh
e2e_expect_equal "FACTORY_MODE=on" "$E2E_OUT" "flow-worker-mode.sh in the clone ($E2E_ERR)"
(_fe_scratch_env && cd "$RT_C" && printf '/flow:review 12' | env "${RT_WENV[@]}" "$(fe_python)" "$E2E_BIN/claude_platform.py" \
  --plugin-dir "$RT_PLUGIN" -p --output-format stream-json --verbose) > "$E2E_DIR/platform.out" 2> "$E2E_DIR/platform.err"
e2e_expect_equal 0 "$?" "the platform stand-in's exit status ($(head -c 400 "$E2E_DIR/platform.err"))"
"$(fe_python)" -I - "$E2E_DIR/platform.out" > "$E2E_DIR/platform.lines" <<'PY'
import json, sys
for line in open(sys.argv[1], encoding="utf-8"):
    try:
        e = json.loads(line)
    except ValueError:
        continue
    if e.get("type") != "user":
        continue
    content = (e.get("message") or {}).get("content") or []
    text = "".join(c.get("text", "") for c in content if isinstance(c, dict))
    for l in text.splitlines():
        if l.startswith(("ROUTE_STATE=", "DISPATCH=", "CRITIC=")):
            print(l)
    break
PY
e2e_expect_equal "$RT_DISPATCH_HIGH" "$(cat "$E2E_DIR/platform.lines")" "the expanded REVIEW_ROUTE_BLOCK output in the user event"
{ printf -- '--- platform stand-in stdout\n'; cat "$E2E_DIR/platform.out"; } | fe_art
fi

# An id that names no scenario is reported in a scenario of its own, so the
# failure has an artifact to go to even when no scenario ran.
_rt_unknown=""
for _rt_id in ${RT_ONLY:-}; do
  case "$_rt_ran" in *" $_rt_id "*) ;; *) _rt_unknown="$_rt_unknown $_rt_id" ;; esac
done
if [ -n "$_rt_unknown" ]; then
  _flow_test_begin "RT_ONLY names only scenarios of this file"
  e2e_new rt-only-unknown-id
  e2e_describe "RT_ONLY='${RT_ONLY}' names ids that are not scenarios of this file:$_rt_unknown"
  for _rt_id in $_rt_unknown; do
    _e2e_result fail "RT_ONLY names $_rt_id, which is not a scenario of this file"
  done
fi
