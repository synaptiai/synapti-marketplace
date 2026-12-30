# shellcheck shell=bash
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
#   RT-F18 auth matches a substring instead of a whole path segment, or
#          ignores authPaths from B or from the user file (RT-C3, RT-C3b)
#   RT-F19 a top-level package.json, or a script gate.commands names, is not
#          a gate-config hit (RT-C9)
#   RT-F20 a gate that stops at the protected check still computes
#          categories (RT-G3)
#   RT-F21 the gate counts a review valid at H by round and head only,
#          so a low-route review that fixed forward into an auth path
#          reaches sync instead of review (RT-K1, plan W4-1)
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
_flow_test_begin "factory route: a nested Dockerfile and a .tf file are deploy hits (RT-C2)"
# Source: design-step F-04 deploy list (**/Dockerfile, **/*.tf).
rt_setup rt-c2-deploy
e2e_describe "H changes deploy/Dockerfile and infra/main.tf"
rt_py "v, m = case({'deploy/Dockerfile': 'FROM scratch\n', 'infra/main.tf': 'x = 1\n'})
show('c2', cats(v, m), ['deploy'])"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "c2 deploy true [deploy/Dockerfile,infra/main.tf]"
fi

# ---------------------------------------------------------------- RT-C3

if rt_run RT-C3; then
_flow_test_begin "factory route: auth matches a whole path segment split at _, not a substring (RT-C3)"
# Source: design-step F-04 auth: a segment, case-folded, split again at . _ -,
# in the built-in set; author and oauth2 are not set words.
rt_setup rt-c3-auth-segment
e2e_describe "H changes src/Auth_Service/x.py; then H changes docs/author.md and lib/OAuth2/x.py"
rt_py "v, m = case({'src/Auth_Service/x.py': 'x\n'})
show('c3-segment', cats(v, m), ['auth'])
v, m = case({'docs/author.md': 'a\n', 'lib/OAuth2/x.py': 'x\n'})
show('c3-substring', cats(v, m), ['auth'])"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "c3-segment auth true [src/Auth_Service/x.py]"
e2e_expect_line "c3-substring auth false []"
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
e2e_describe "shipped helper: db/migrations/0001.sql, api/openapi.yaml, docs/a.md; a copy printing a migration line per input line: db/schema_change.sql; a copy exiting 3: docs/a.md"
rt_py "v, m = case({'db/migrations/0001.sql': 'create table t();\n'})
show('c4-glob', cats(v, m), ['migration'])
v, m = case({'api/openapi.yaml': 'openapi: 3.0.0\n'})
show('c4-openapi', cats(v, m), ['migration'])
v, m = case({'docs/a.md': 'a\n'})
show('c4-none', cats(v, m), ['migration'])"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status (shipped helper)"
e2e_expect_line "c4-glob migration true [db/migrations/0001.sql]"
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
_flow_test_begin "factory route: package.json at any depth and a script gate.commands names are gate-config hits (RT-C9)"
# Source: design-step F-04 gate-config (package.json, **/package.json, every
# script path gate.commands names at B).
rt_setup rt-c9-gate-config '{"flow":{"factory":{"gate":{"commands":["bash scripts/check.sh"]}}}}'
e2e_describe "gate.commands [bash scripts/check.sh] at B; H changes web/package.json; then the root package.json alone; then scripts/check.sh"
rt_py "v, m = case({'web/package.json': '{}\n'})
show('c9-nested', cats(v, m), ['gate-config'])
v, m = case({'package.json': '{}\n'})
show('c9-root', cats(v, m), ['gate-config'])
v, m = case({'scripts/check.sh': 'true\n'})
show('c9-script', cats(v, m), ['gate-config'])"
e2e_expect_equal 0 "$E2E_RC" "the driver's exit status"
e2e_expect_line "c9-nested gate-config true [web/package.json]"
e2e_expect_line "c9-root gate-config true [package.json]"
e2e_expect_line "c9-script gate-config true [scripts/check.sh]"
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
e2e_expect_equal yes "$(rt_rec .categories_sha256 | grep -qE '^[0-9a-f]{64}$' && echo yes)" "categories_sha256 is 64 hex"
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
