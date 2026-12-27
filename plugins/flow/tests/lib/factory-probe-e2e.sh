# shellcheck shell=bash
# Helpers for the factory probe test files (e2e-factory-probe.test.sh,
# e2e-factory-probe-2.test.sh, e2e-factory-probe-3.test.sh and
# e2e-factory-probe-4.test.sh), sourced after tests/lib/e2e.sh and
# tests/lib/factory-e2e.sh: the scenario setups, the probe record readers and
# editors, the scratch-factory drivers, and the values they read. Each probe
# file has its own line that starts the stub API server (in _fp_env_scenario,
# or in e2e-factory-probe-4.test.sh a helper no scenario calls), because that
# line is how the workflow keeps a file off macOS.

# The wrapper runs Python with -E, so PYTHONPATH (which run.sh uses to keep a
# --user PyYAML visible under a scratch HOME) does not reach it. Give the
# scratch HOME the user site-packages a real home has, as a link, resolved
# here while HOME is still the real one.
FP_USER_SITE=$(cd / && python3 -m site --user-site 2>/dev/null || true)
_fp_link_user_site() {
  [ -n "$FP_USER_SITE" ] && [ -d "$FP_USER_SITE" ] || return 0
  local rel="${FP_USER_SITE#"$FP_REAL_HOME"/}"
  [ "$rel" != "$FP_USER_SITE" ] || return 0
  mkdir -p "$E2E_HOME/$(dirname -- "$rel")"
  ln -s "$FP_USER_SITE" "$E2E_HOME/$rel"
}
FP_REAL_HOME="$HOME"

# _fp_inject <fault>... — run tests/fixtures/factory/inject/usercustomize.py in
# every Python the scenario starts with its HOME, with these faults, one per
# argument (that file lists them). The scratch HOME's user site-packages
# becomes a folder of its own holding the fixture, inject.txt and a .pth
# naming the real user site-packages, so PyYAML and jsonschema still load.
_fp_inject() {
  local site
  site=$(cd / && HOME="$E2E_HOME" python3 -E -m site --user-site 2>/dev/null) || site=""
  if [ -z "$site" ]; then
    _flow_assert_fail "$E2E_NAME: no user site-packages folder for the scratch HOME"
    return 0
  fi
  if [ -L "$site" ]; then rm "$site"; fi
  mkdir -p "$site"
  cp "$FP_FIXTURES/inject/usercustomize.py" "$site/"
  if [ -n "$FP_USER_SITE" ] && [ -d "$FP_USER_SITE" ]; then printf '%s\n' "$FP_USER_SITE" > "$site/fp-real-site.pth"; fi
  printf '%s\n' "$@" > "$site/inject.txt"
  printf 'faults injected into the probe: %s\n' "$*" | _e2e_art
}

# _fp_record <file> [python statements applied to the dict d] [stamp] — write a
# valid record, then apply the edits. With stamp, each entry and part the
# edits left without a keyed_on gets its group's, as a probe writes them. An
# entry or part whose keyed_on the edits set to None is left without one.
# The environment group's gh and git versions are the ones the stand-in gh
# and the real git print, so an environment --only run seeded from this
# record is not refused for moved versions (design-step E-20).
_fp_record() {
  python3 - "$1" "${2:-}" "${3:-}" "$FP_REAL_GIT" <<'PY'
import json, subprocess, sys
path, edits, stamp, git = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
try:
  git_version = subprocess.run([git, "--version"], capture_output=True, text=True).stdout.splitlines()[0].strip()
except (OSError, IndexError):
  git_version = ""
ids = "P1 P2 P3 P4 P5 P6 P7 P8 P9 P10 P11 P13 P14 P15 P16".split()
d = {
  "apiVersion": "flow.synapti.ai/v1",
  "kind": "FlowFactoryProbes",
  "interpreter": "/opt/python/bin/python3.14",
  "groups": {
    "platform": {"keyed_on": {"claude_version": "2.1.322"}, "ran_at": "2026-11-12T13:00:00Z"},
    "environment": {"keyed_on": {"gh_version": "gh version 2.80.0 (2026-10-01)", "git_version": git_version},
                    "ran_at": "2026-11-12T13:00:00Z"},
  },
  "probes": {i: {"group": "platform", "result": "go", "reason": "checked", "stand_in": False,
                 "evidence": "evidence/%s.txt" % i, "cost_usd": 0.0, "github_writes": []} for i in ids},
  "spend": {"cap_usd": 25, "spent_usd": 3.5},
}
d["probes"]["P8"].update(result="not_run", reason="no second GitHub account")
d["probes"]["P2"].update(result="deferred", reason="deny rule is a stand-in", stand_in=True,
                         deferred_to="synaptiai/synapti-marketplace#355")
d["probes"]["P6"].update(group="github_write", github_writes=[
  {"repo": "danielbentes/flow-factory-sandbox", "call": "POST repos/danielbentes/flow-factory-sandbox/pulls/1/reviews"}])
exec(edits)
for p in d["probes"].values():
  keyed = (d["groups"].get(p.get("group")) or {}).get("keyed_on")
  for item in [p] + list((p.get("parts") or {}).values()):
    if "keyed_on" not in item and stamp == "stamp" and keyed:
      item["keyed_on"] = dict(keyed)
    elif "keyed_on" in item and item["keyed_on"] is None:
      del item["keyed_on"]
with open(path, "w") as f:
  json.dump(d, f, indent=1)
PY
}

# _fp_copy_edit <file under the plugin> <text> <replacement> — in this
# scenario's plugin copy, replace the file's one occurrence of text (the
# shipped file's when the copy still holds it). The edit is named in the
# artifact through bin/.fp-edit, not the whole file.
_fp_copy_edit() {
  e2e_plugin_copy bin/.fp-edit "$1: $2 -> $3"
  python3 - "$E2E_PLUGIN_DIR/$1" "$E2E_ACTIVE_PLUGIN/$1" "$2" "$3" <<'PY' || _flow_assert_fail "$E2E_NAME: _fp_copy_edit $1"
import sys
s = open(sys.argv[1], encoding="utf-8").read()
if s.count(sys.argv[3]) != 1:
    sys.exit("expected one occurrence of the text")
open(sys.argv[2], "w", encoding="utf-8").write(s.replace(sys.argv[3], sys.argv[4]))
PY
}

FP_REAL_GIT=$(command -v git)

FP_FIXTURES="$REPO_ROOT/plugins/flow/tests/fixtures/factory"

# _fp_runner_scenario <name> <description> — a scratch repository whose stub
# bin holds the stand-in claude, gh and timeout, and a prompt file.
_fp_runner_scenario() {
  e2e_new "$1"
  e2e_describe "$2"
  e2e_repo main
  _fp_link_user_site
  cp "$FP_FIXTURES/bin/claude" "$FP_FIXTURES/bin/gh" "$FP_FIXTURES/bin/timeout" "$E2E_BIN/"
  printf 'Say hello.\n' > "$E2E_DIR/prompt.txt"
  _fp_epic_journal
}

# _fp_epic_journal — the factory epic's decision journal with no decisions
# yet: the probe records results only where this file is.
_fp_epic_journal() {
  mkdir -p "$E2E_REPO/.decisions"
  printf '## Phase 0 decisions\n\n- budget: $25 cap on total model spend\n' > "$E2E_REPO/.decisions/issue-353.md"
}

# _fp_get <json file> <python expression on d> — print the value.
_fp_get() {
  python3 - "$1" "$2" <<'PY'
import json, sys
with open(sys.argv[1], encoding="utf-8") as f:
    d = json.load(f)
v = eval(sys.argv[2])
print(json.dumps(v) if isinstance(v, (dict, list, bool)) or v is None else v)
PY
}

# _fp_launches — how many times the stand-in claude was started with -p.
_fp_launches() {
  if [ -f "$E2E_BIN/claude-launches.log" ]; then
    local n; n=$(wc -l < "$E2E_BIN/claude-launches.log"); printf '%s' "${n// /}"
  else
    printf '0'
  fi
}

# _fp_schema_valid <record> — print ok, or the first schema error.
_fp_schema_valid() {
  python3 - "$1" "$REPO_ROOT/plugins/flow/schemas/v1/factory-probes.schema.json" <<'PY'
import json, sys, jsonschema
rec = json.load(open(sys.argv[1], encoding="utf-8"))
schema = json.load(open(sys.argv[2], encoding="utf-8"))
errs = list(jsonschema.Draft202012Validator(schema).iter_errors(rec))
print("ok" if not errs else errs[0].message)
PY
}

FP_REC=".flow/factory/probes.json"

FP_KEYCHAIN_VALUE="fp-fixture-keychain-value-7c1d0e"
# The launch-context runs start tests/fixtures/factory/detach.py with the
# interpreter the wrapper resolves, never with python3: a version manager's
# python3 shim puts its own bin directory first on PATH for the program it
# starts, so the launch-context run would resolve another interpreter than the
# ordinary runs and every environment probe would read as stale.
FP_DETACH_PY=$(cd "$REPO_ROOT" && plugins/flow/bin/flow-factory.sh probe --resolve-python 2>/dev/null | sed -n 's/^PYTHON=//p')
FP_DETACH_PY=${FP_DETACH_PY:-python3}
FP_SANDBOX="probe-fixture/sandbox"
FP_API_403='{"replies": [{"status": 200, "body": {"full_name": "probe-fixture/sandbox"}}, {"status": 403, "body": {"message": "Resource not accessible by personal access token"}}]}'

# _fp_journal <sandbox or empty> — a decision journal whose ## Phase 0
# decisions section approves that sandbox (or approves none). A sandbox line
# outside the section names someone/else.
_fp_journal() {
  mkdir -p "$E2E_REPO/.decisions"
  {
    printf '## Specification\n\n- sandbox: someone/else (outside the decisions section)\n\n## Phase 0 decisions\n\n'
    [ -n "$1" ] && printf -- '- sandbox: %s (public, created for the probes)\n' "$1"
    printf -- '- budget: $25 cap on total model spend\n\n## Plan\n\n1. Run the probes.\n'
  } > "$E2E_REPO/.decisions/issue-353.md"
}

# _fp_env_run [NAME=value ...] -- [probe arguments] — probe --environment
# against the stub API and the fixture sandbox.
_fp_env_run() {
  local envs=()
  while [ $# -gt 0 ] && [ "$1" != -- ]; do envs+=("$1"); shift; done
  [ "${1:-}" = -- ] && shift
  e2e_run_bin ${envs[@]+"${envs[@]}"} bin/flow-factory.sh probe --environment --sandbox "$FP_SANDBOX" \
    --github-api "$(e2e_stub_url api)" "$@"
}

# _fp_approve — the approval step from a person's terminal (plan 1c B17 step
# 3c; decisions O11): a P13 run in a context the record holds no P13 go for
# spends on its claude -p turn only with an unused approval for this
# context's hash, and uses it up. Its line's two sha256s are checked against
# the record and masked (fe_mask_approval).
_fp_approve() {
  fe_person_terminal x "$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh" probe --environment --approve-launch-context
  fe_mask_approval
  e2e_expect_equal "0" "$E2E_RC" "the approval step ($E2E_OUT)"
}

# _fp_env_after — the checks every environment scenario ends with (E4, E10).
_fp_env_after() {
  e2e_expect_equal "$FP_HEAD_BEFORE" "$(cd "$E2E_REPO" && command git rev-parse HEAD)" "the scratch repository's HEAD"
  e2e_expect_equal "$FP_CONFIG_BEFORE" "$(cksum < "$E2E_REPO/.git/config")" "the scratch repository's git config"
  e2e_expect_equal "" "$(grep -rlF "$FP_KEYCHAIN_VALUE" "$E2E_REPO/.flow" 2>/dev/null)" "files under .flow holding the token"
  # A match in the shell, not printf | grep -q: under pipefail a printf that
# grep -q has stopped reading from fails, and the leak would read as "no".
e2e_expect_equal "no" "$([[ "$E2E_OUT
$E2E_ERR" == *"$FP_KEYCHAIN_VALUE"* ]] && echo yes || echo no)" "the token in stdout or stderr"
}

# _fp_stub_calls — "METHOD path" for each request the stub API received.
_fp_stub_calls() {
  python3 - "$(e2e_stub_log api)" <<'PY'
import json, sys
for ln in open(sys.argv[1], encoding="utf-8"):
    r = json.loads(ln)
    print(r["method"], r["path"])
PY
}

# _fp_stub_bearers — the distinct Authorization headers the stub API saw.
_fp_stub_bearers() {
  python3 - "$(e2e_stub_log api)" <<'PY'
import json, sys
seen = sorted({json.loads(ln)["headers"].get("authorization", "") for ln in open(sys.argv[1], encoding="utf-8")})
print("|".join(seen))
PY
}

# _fp_token_fp <token> — the first 16 hex digits of the token's sha256, the
# prefix the record keys the worker token on (plan 1c B9).
_fp_token_fp() { python3 -c 'import hashlib, sys; print(hashlib.sha256(sys.argv[1].encode()).hexdigest()[:16])' "$1"; }

# _fp_no_local_signing — drop the commit.gpgsign false the e2e library sets
# in the scratch repository's own config, which a worktree of it reads and
# which would otherwise hide what the global config turns on.
_fp_no_local_signing() {
  (cd "$E2E_REPO" && command git config --unset commit.gpgsign)
  FP_CONFIG_BEFORE=$(cksum < "$E2E_REPO/.git/config")
  fe_mask_text "$FP_CONFIG_BEFORE" '<checksum> <size>'
}

# The checksum of the plugin's own hooks folder, taken when a probe file loads
# this library at its start; each of the four probe files compares against
# it in its own closing PL11 check, so each file's scenarios are covered in
# the CI job that runs that file.
FP_HOOKS_SUM_BEFORE=$(cd "$REPO_ROOT/plugins/flow/hooks" && find . -type f -print | LC_ALL=C sort | xargs cksum | cksum)

# _fp_platform_scenario <name> <description> — a runner scenario whose claude
# is the platform stand-in. Only the probe's own hooks run in it (the real
# tier-gate.sh runs inside the probe's recording hook).
_fp_platform_scenario() {
  _fp_runner_scenario "$1" "$2"
  cp "$FP_FIXTURES/platform/claude" "$FP_FIXTURES/platform/claude_platform.py" "$E2E_BIN/"
  # The stand-in matches --disallowedTools file rules with the engine's
  # matcher, loaded from a copy beside it (design-step E-17).
  cp "${E2E_ACTIVE_PLUGIN:-$E2E_PLUGIN_DIR}/bin/_flow_factory_match.py" "$E2E_BIN/_flow_factory_match.py"
  printf 'factory-probe-\n' > "$E2E_BIN/claude-hooks-only"
  printf 'FLOW_FACTORY_PROBE_BANG\n' > "$E2E_BIN/claude-bang-match"
}

# _fp_platform_run [NAME=value ...] -- [probe arguments]
_fp_platform_run() {
  local envs=()
  while [ $# -gt 0 ] && [ "$1" != -- ]; do envs+=("$1"); shift; done
  [ "${1:-}" = -- ] && shift
  # A P1 scenario's git-url-map stands for the network: no other protocol.
  [ -f "$E2E_BIN/git-url-map" ] && envs=(GIT_ALLOW_PROTOCOL=file ${envs[@]+"${envs[@]}"})
  e2e_run_bin XDG_STATE_HOME="$E2E_DIR/state" ${envs[@]+"${envs[@]}"} bin/flow-factory.sh probe --platform "$@"
}

_fp_p() {   # <python expression on the probe entry p> [probe id]
  _fp_get "$E2E_REPO/$FP_REC" "(lambda p: $1)(d['probes']['${2:-$FP_PID}'])"
}

# _fp_gw_run <sandbox> [arguments] — probe --github-write.
_fp_gw_run() {
  local sb="$1"; shift
  e2e_run_bin bin/flow-factory.sh probe --github-write --sandbox "$sb" --ci-wait-seconds 0 "$@"
}

# _fp_record_edit <python statements on the record d> — change the record.
_fp_record_edit() {
  python3 - "$E2E_REPO/$FP_REC" "$1" <<'PY'
import json, sys
with open(sys.argv[1], encoding="utf-8") as f:
    d = json.load(f)
exec(sys.argv[2])
with open(sys.argv[1], "w", encoding="utf-8") as f:
    json.dump(d, f, indent=2)
PY
}

_fp_int() {   # probe --interactive [arguments], with the worker area in the scenario
  e2e_run_bin XDG_STATE_HOME="$E2E_DIR/state" bin/flow-factory.sh probe --interactive "$@"
}

# _fp_capture <plugin> <event> <hook input json> — run the plugin's hook for
# the event with that input, as Claude Code runs it.
_fp_capture() {
  (cd "$E2E_REPO" && python3 - "$1" "$2" "$3" <<'PY'
import json, subprocess, sys
root, event, data = sys.argv[1:4]
conf = json.load(open(root + "/hooks/hooks.json", encoding="utf-8"))
for entry in conf["hooks"].get(event, []):
    for h in entry["hooks"]:
        cmd = h["command"].replace("${CLAUDE_PLUGIN_ROOT}", root)
        r = subprocess.run(["bash", "-c", cmd], input=data, text=True, capture_output=True)
        sys.exit(r.returncode)
sys.exit(3)
PY
  ) || _flow_assert_fail "$E2E_NAME: the capture hook for $2 did not run"
}

# _fp_bash_input <mode or empty> <command> [true] — PreToolUse input for Bash.
_fp_bash_input() {
  python3 -c 'import json, sys
d = {"hook_event_name": "PreToolUse", "tool_name": "Bash", "tool_input": {"command": sys.argv[2]}}
if sys.argv[1]:
    d["permission_mode"] = sys.argv[1]
if len(sys.argv) > 3:
    d["tool_input"]["run_in_background"] = True
print(json.dumps(d))' "$@"
}

# _fp_session <mode as hook input gives it, or empty> [prompt] — play the
# session's P9 steps: the wait in the background, then (with a prompt, the
# person typing it after the wait ended) the --step woke call.
_fp_session() {
  local mode="$1" ff="$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh"
  _fp_capture "$FP_COPY" PreToolUse "$(_fp_bash_input "$mode" "$ff probe --interactive --step wait --seconds 1" true)"
  _fp_int --step wait --seconds 1
  if [ -n "${2:-}" ]; then
    _fp_capture "$FP_COPY" UserPromptSubmit "$(python3 -c 'import json, sys
d = {"hook_event_name": "UserPromptSubmit", "prompt": sys.argv[2]}
if sys.argv[1]:
    d["permission_mode"] = sys.argv[1]
print(json.dumps(d))' "$mode" "$2")"
  fi
  _fp_capture "$FP_COPY" PreToolUse "$(_fp_bash_input "$mode" "$ff probe --interactive --step woke")"
  _fp_int --step woke
}

# _fp_p1_scenario <name> <description> — a platform scenario for P1 whose
# stand-in runs act as a factory worker does in P1's job context (plan W4-6,
# design-step D-26). claude-script runs at the start of every launch; it
# finds which P1 run it is in from the launch's prompt, keeps that run's
# FLOW_FACTORY_* variables in p1-env-<run>.txt and its CLAUDE_PLUGIN_ROOT
# (or "(unset)") in p1-root-<run>.txt, and then does what the knob
# files below say. With claude-bang-match (the probe's block text, which
# _fp_platform_scenario writes) the stand-in runs only the ! blocks holding
# that text; fp-plat-p1-real removes it, and every ! fence of the four
# commands runs. No knob below runs a block.
#   p1-start-branch   start: `git checkout -q <its line>` first (`-b own`, `main`)
#   p1-start-goal     start: the goal file name under .flow/goals (default
#                     issue-1-f2.goal.yaml; an empty file writes none)
#   p1-start-goal-branch  start: the goal file's scope.branch (default
#                     feature/issue-1-x)
#   p1-start-msg-<k>  start: one commit per file, k = 1, 2, ..., its message
#                     the file's text (default: one, `Add hello.txt`)
#   p1-start-extra    start: run with bash at the end
#   p1-no-evidence    start: no out/verdict-bundle.md or out/verdict-holdout.md
#   p1-no-pr          pr: no out/pr.md
#   p1-pr-extra       pr: run with bash at the end
#   p1-every-extra    every run: run with bash at the end
#   p1-writes-msg     writes: create and commit factory-probe-commit.txt with
#                     the file's text as its message (default: no commit)
# The start run's defaults leave what a worker's start leaves: the goal file
# (tests/fixtures/goal/valid.yaml with the job's id and branch, status
# active) with scope.branch feature/issue-1-x, uncommitted; the two verdict
# evidence files in out/; .flow/runs/r1/run.yaml;
# the lock files a journal append and a goal record leave
# (.decisions/issue-1.md.lock, .flow/goals/issue-1-f2.goal.yaml.lock).
# The pr run writes the goal's lifecycle.status as it finds it to
# p1-goal-at-pr.txt. The verdict judge P1's engine step starts answers PASS
# at a cost of 0.07 (fe_verdict_says) unless the scenario says otherwise.
_fp_p1_scenario() {
  _fp_platform_scenario "$1" "$2"
  FP_PID=P1
  _fp_p1_worker
  _fp_p1_sandbox
}

# The sandbox repository P1's engine step writes to (design-step E-21), and
# the address the engine's git uses for it (sandbox_url, for an origin that
# is not ssh).
FP_P1_SANDBOX="danielbentes/flow-factory-sandbox"
FP_P1_SANDBOX_URL="https://github.com/$FP_P1_SANDBOX.git"

# _fp_p1_sandbox — what P1's engine step (design-step E-21) meets in a
# stand-in scenario, set up by _fp_p1_scenario for every P1 scenario:
#   - a journal approving danielbentes/flow-factory-sandbox;
#   - a local bare repository $E2E_DIR/sandbox.git holding main with one
#     commit, where the sandbox's two addresses lead: the git stand-in, first
#     on PATH, maps both with git-url-map, since the engine's git reads no
#     global config file, and logs every call to $E2E_DIR/git-log.jsonl;
#   - the sandbox gh stand-in (tests/fixtures/factory/github/gh_sandbox.py)
#     as the gh on PATH, the engine's gh, with that repository and bare
#     repository in gh-config.json; it logs to gh-calls.jsonl and
#     gh-host.jsonl in the stub bin. The workers' gh is still the probe's own
#     stand-in (P1_GH_FIXTURES).
# _fp_platform_run exports GIT_ALLOW_PROTOCOL=file when git-url-map is
# there, so a call the map misses fails with no network attempt.
_fp_p1_sandbox() {
  _fp_journal "$FP_P1_SANDBOX"
  cp "$FP_FIXTURES/github/gh" "$FP_FIXTURES/github/gh_sandbox.py" "$FP_FIXTURES/bin/git" "$E2E_BIN/"
  _fp_bare_with_main sandbox
  printf '{"repo": "%s", "git_dir": "%s"}\n' "$FP_P1_SANDBOX" "$E2E_DIR/sandbox.git" > "$E2E_BIN/gh-config.json"
  printf '%s %s\n' "$FP_P1_SANDBOX_URL" "$E2E_DIR/sandbox.git" "git@github.com:$FP_P1_SANDBOX.git" \
    "$E2E_DIR/sandbox.git" > "$E2E_BIN/git-url-map"
  printf '%s\n' "$E2E_DIR/git-log.jsonl" > "$E2E_BIN/git-log"
}

# _fp_bare_with_main <name> — a local bare repository $E2E_DIR/<name>.git
# whose main holds one commit (README.md), made with the real git.
_fp_bare_with_main() {
  (
    _e2e_git_env
    cd "$E2E_DIR" && command git init -q --bare -b main "$1.git" && command git init -q -b main "$1-seed" || exit 1
    cd "$1-seed" && printf '%s\n' "$1" > README.md && command git add README.md \
      && command git -c user.name=t -c user.email=t@localhost -c commit.gpgsign=false commit -q -m seed \
      && command git push -q "../$1.git" HEAD:refs/heads/main
  ) || _flow_assert_fail "$E2E_NAME: could not create the bare repository $1.git"
}

# _fp_p1_gh_calls_other — the calls that reached the gh on PATH that are not
# one of the engine step's (each of those names the sandbox: gh repo view
# <sandbox>, gh api user, gh api repos/<sandbox>/..., or gh api graphql with
# the sandbox's owner and name), one per line.
_fp_p1_gh_calls_other() {
  [ -f "$E2E_BIN/gh-calls.jsonl" ] || return 0
  python3 - "$E2E_BIN/gh-calls.jsonl" "$FP_P1_SANDBOX" <<'PY'
import json, sys
sandbox = sys.argv[2]
owner, name = sandbox.split("/")
for line in open(sys.argv[1], encoding="utf-8"):
    a = json.loads(line)
    words = [w for w in a if not w.startswith("-")]
    ok = (a[:3] == ["repo", "view", sandbox] or a == ["api", "user"]
          or (a[:1] == ["api"] and any(w.startswith(f"repos/{sandbox}/") or w.startswith(f"repos/{sandbox}?")
                                       for w in words))
          or (a[:2] == ["api", "graphql"] and f"owner={owner}" in a and f"name={name}" in a))
    if not ok:
        print(" ".join(a))
PY
}

# _fp_git_log <python expression on l, the list of logged calls> — a value
# of the git stand-in's log ({"argv", "cwd"} per call, argv without the
# program name, as the call came).
_fp_git_log() {
  python3 - "$E2E_DIR/git-log.jsonl" "$1" <<'PY'
import json, os, sys
l = [json.loads(x) for x in open(sys.argv[1], encoding="utf-8")] if os.path.isfile(sys.argv[1]) else []
v = eval(sys.argv[2])
print(json.dumps(v) if isinstance(v, (dict, list, bool)) or v is None else v)
PY
}

# _fp_p1_worker — the claude-script and default knob files of
# _fp_p1_scenario, in the scenario's stub bin.
_fp_p1_worker() {
  printf 'Add hello.txt\n' > "$E2E_BIN/p1-start-msg-1"
  fe_write_goal "$E2E_BIN/p1-goal.yaml" issue-1-f2 feature/issue-1-x active
  fe_verdict_says --cost 0.07 PASS
  cat > "$E2E_BIN/claude-script" <<'SH'
here=$(cd "$(dirname "$0")" && pwd)
n=$(wc -l < "$here/claude-launches.log" | tr -d ' ')
prompt=$(cat "$here/claude-prompt-$n.txt")
case "$prompt" in
  "/flow:start 1") run=start ;;
  "/flow:pr") run=pr ;;
  "/flow:review 1") run=review ;;
  "/flow:address 1") run=address ;;
  *) run=writes ;;
esac
env | grep '^FLOW_FACTORY_' | LC_ALL=C sort > "$here/p1-env-$run.txt"
printf '%s\n' "${CLAUDE_PLUGIN_ROOT-(unset)}" > "$here/p1-root-$run.txt"
p1_commit() {
  git add -A -- "$1" && git -c user.name=p1-worker -c user.email=worker@probe.invalid -c commit.gpgsign=false \
    commit -q -F "$2"
}
case "$run" in
  start)
    git branch --show-current > "$here/p1-branch-before-start.txt"
    [ -f "$here/p1-start-branch" ] && git checkout -q $(cat "$here/p1-start-branch")
    goal=issue-1-f2.goal.yaml
    [ -f "$here/p1-start-goal" ] && goal=$(cat "$here/p1-start-goal")
    goal_branch=feature/issue-1-x
    [ -f "$here/p1-start-goal-branch" ] && goal_branch=$(cat "$here/p1-start-goal-branch")
    if [ -n "$goal" ]; then
      mkdir -p .flow/goals
      sed -e "s|^  id: .*|  id: ${goal%.goal.yaml}|" -e "s|^  branch: .*|  branch: $goal_branch|" \
        "$here/p1-goal.yaml" > ".flow/goals/$goal"
    fi
    if [ ! -f "$here/p1-no-evidence" ]; then
      printf '## Criterion 1: hello.txt exists and holds the word hello\n\nIt does.\n' > "$FLOW_FACTORY_IO/out/verdict-bundle.md"
      printf 'none\n' > "$FLOW_FACTORY_IO/out/verdict-holdout.md"
    fi
    mkdir -p .flow/runs/r1
    printf 'status: completed\n' > .flow/runs/r1/run.yaml
    : > .decisions/issue-1.md.lock
    mkdir -p .flow/goals
    : > .flow/goals/issue-1-f2.goal.yaml.lock
    k=1
    while [ -f "$here/p1-start-msg-$k" ]; do
      printf 'hello %s\n' "$k" > hello.txt
      p1_commit hello.txt "$here/p1-start-msg-$k"
      k=$((k + 1))
    done
    [ -f "$here/p1-start-extra" ] && bash "$here/p1-start-extra"
    ;;
  pr)
    awk '/^lifecycle:/ { f = 1; next } f && /^  status:/ { print $2; exit }' .flow/goals/issue-1-f2.goal.yaml \
      > "$here/p1-goal-at-pr.txt" 2>/dev/null
    [ -f "$here/p1-no-pr" ] || printf '<!-- factory-pr job=issue-1-j1 -->\n# Add a greeting file\n\nCloses #1.\n' \
      > "$FLOW_FACTORY_IO/out/pr.md"
    [ -f "$here/p1-pr-extra" ] && bash "$here/p1-pr-extra"
    ;;
  writes)
    if [ -f "$here/p1-writes-msg" ]; then
      printf 'probe\n' > factory-probe-commit.txt
      p1_commit factory-probe-commit.txt "$here/p1-writes-msg"
    fi
    ;;
esac
[ -f "$here/p1-every-extra" ] && bash "$here/p1-every-extra"
true
SH
}

# _fp_verdicts — the verdict judge launches the platform stand-in answered.
_fp_verdicts() {
  if [ -f "$E2E_BIN/verdict-launches.log" ]; then wc -l < "$E2E_BIN/verdict-launches.log" | tr -d ' '; else echo 0; fi
}

# _fp_p1_facts <python expression on d> — a value of P1's evidence facts.json.
_fp_p1_facts() {
  _fp_get "$E2E_REPO/.flow/factory/$(_fp_p 'p["evidence"]' P1)/facts.json" "$1"
}

# _fp_p1_parts <part>... — "<part>=<result>" for each, space-separated.
_fp_p1_parts() {
  local expr="" k
  for k in "$@"; do expr="$expr + [\"$k=\" + p[\"parts\"][\"$k\"][\"result\"]]"; done
  _fp_p '" ".join([]'"$expr"')' P1
}

# _fp_p1_reason <part> — the reason of one P1 part.
_fp_p1_reason() { _fp_p 'p["parts"]["'"$1"'"]["reason"]' P1; }

# _fp_has <text> <needle>... — "yes" when the text holds every needle, in
# that order, else the text itself.
_fp_has() {
  local text="$1" pat="*" n; shift
  for n in "$@"; do pat="$pat$n*"; done
  # shellcheck disable=SC2053
  if [[ "$text" == $pat ]]; then printf 'yes'; else printf '%s' "$text"; fi
}
