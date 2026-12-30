# shellcheck shell=bash
# The factory probe command, part 5: the probe scenarios of phase 1e (#358)
# that the goal's commands run by name. This part holds the refusal of
# probe --environment --only when the tool versions or the interpreter moved
# since the environment group was recorded (design-step E-20; user answers
# q-20261215T115823Z-b90909 and q-20261215T144120Z-521819). The helpers the
# probe files share are in tests/lib/factory-probe-e2e.sh.
#
# Ways the --only refusal can be wrong, written down before the checks:
#   O1 the refusal comes after merge_group has written the record, so the
#      group's keyed_on and record.interpreter are restamped from a partial
#      run anyway (P5-ONLY1, record bytes compared)
#   O2 the interpreter is not compared, so a run under another Python
#      restamps the group (P5-ONLY2)
#   O3 claude_version is compared, so a claude update refuses --only P15,
#      although no environment probe but P13 starts claude (P5-ONLY4)
#   O4 a key the record does not hold, or a record with no environment
#      keyed_on and no interpreter, is read as a difference (P5-ONLY5)
#   O5 a full probe --environment is refused too, so nothing can restamp the
#      group (P5-ONLY6)
#   O6 the seeded base record differs from the stand-in tools, so every
#      --only scenario seeded from it is refused (P5-ONLY3, and the other
#      probe files' seeded --only runs)
#   O7 the refusal sits in the shared probe entry, so probe --platform --only
#      is refused and the approved --platform --only P1 run cannot run
#      (P5-ONLY7)
#
# This part also holds P15's two engine parts and the plugin_tree of P15's
# and P3's facts (design-step E-20; design probes[14]). Ways they can be
# wrong, written down before the checks:
#   E1 engine_check is go when one of the three entry points (the prelaunch
#      check, the gate, the push) ran git in the clone or did not name the
#      planted key (P5-15a reads each answer for each plant; P5-15b's copy
#      skips the push's comparison)
#   E2 the fsmonitor marker is read before the push is called, so a push
#      that runs git in the clone still passes (P5-15a reads the marker after
#      all three)
#   E3 moved_ref moves the clone's ref before main_view, whose
#      fetch_into_clone puts it back, so nothing moved is ever read (P5-15c
#      checks the clone's ref still names the moved commit when the check
#      runs)
#   E4 a gate that reads the base from the clone's ref passes moved_ref
#      (P5-15c's copy, P5-FB1)
#   E5 stand_in is left true, so a go P15 fails --verify-record (P5-15d)
#   E6 plugin_tree is taken from the scratch copy, by a second
#      implementation whose bytes differ, or while the plugin's folders have
#      changes not committed (P5-15d, P5-3a: the two-branch form)
#   E7 a missing fallback key turns a no-go into not_run (P5-FB1 for
#      moved_ref, P5-15b for engine_check)
#   E8 engine_check sends to an origin outside the probe's scratch folder
#      (P5-15e: no-go not_local_origin, the other repository unchanged)
#   E9 a plant the comparison misses lets the gate reach its commands with a
#      scratch job that has no io_dir, so a KeyError escapes and P15 is
#      not_run with its other parts and facts lost, instead of the gate
#      answering (P5-15f); or any other exception from one entry point stops
#      engine_check instead of being that entry point's answer, so the part
#      is not_run rather than no-go (P5-15g; review finding P15-gate-keyerror)
#
# This part also holds P1's engine step, engine_pr, which replaces P1's
# stand_in part (design-step E-21; user answer q-20261215T115822Z-bac2b3).
# Every P1 scenario gets the sandbox stand-ins of _fp_p1_sandbox
# (tests/lib/factory-probe-e2e.sh): a journal approving
# danielbentes/flow-factory-sandbox, a local bare repository the git
# stand-in's git-url-map sends the sandbox's address to, the sandbox gh
# stand-in, and GIT_ALLOW_PROTOCOL=file. Ways the step can be wrong, written
# down before the checks:
#   S1 it pushes to a repository other than the sandbox (P5-1b, P5-1e)
#   S2 GH_HOST is left in os.environ, so the git credential helper and gh
#      send to another host (P5-1f: gh-host.jsonl)
#   S3 the scratch job lacks J/clone-config, so push_job_branch refuses
#      (P5-1a), or J/pr/<did>.md, so the body is not the launcher's copy
#   S4 the guard checks the given name only, so the URL the push uses or the
#      repository gh picks is not checked (P5-1e, P5-1f)
#   S5 GH_REPO steers the pull request create (P5-1f)
#   S6 a URL rewrite in the scratch main checkout, in .git/config or in a
#      file its include.path names, sends the push elsewhere; the read of
#      the rewrite keys takes a non-zero exit as no key, or exit 1 as a
#      failure (P5-1g)
#   S7 the body is compared with the worker's file, not with the assembly
#      (P5-1a reads the body the stand-in received; P5-1c)
#   S8 the head is not compared (P5-1a reads head.sha against the pushed
#      commit)
#   S9 the close or the delete is skipped after a failed check (P5-1c,
#      P5-1i)
#   S10 the delete removes a branch someone moved (P5-1h), or a branch this
#      run did not make, or one at an address other than the sandbox's
#      (P5-1j)
#   S11 stand_in is false when the step did not run, or true when it did
#      (P5-1a; the runner's not_run entries in e2e-factory-probe-4.test.sh)
#   S12 the engine's calls are counted in gh_log, or its writes are missing
#      from github_writes (P5-1a)
#   S13 the worker's remote is GitHub, not the local bare origin (P5-1a)
#   S14 a closing reference to another issue survives the cleaning and is
#      not caught, an empty closingIssuesReferences list counts as a passed
#      check, or a sandbox with no other open issue is no-go (P5-1i)
#   S15 an engine entry of github_writes names the approved sandbox, not the
#      repository the push went to, so a push elsewhere would be reported as
#      the sandbox's (P5-1k)
#
# P5_ONLY="<id> <id> ..." runs only those scenarios; an id that names no
# scenario fails the file.

{ [ -n "${REPO_ROOT:-}" ] && declare -F _flow_assert_fail >/dev/null \
    && source "$REPO_ROOT/plugins/flow/tests/lib/e2e.sh"; } || {
  printf '%s\n' "cannot load tests/lib/e2e.sh; run this file with plugins/flow/tests/run.sh" >&2
  return 1 2>/dev/null; exit 1
}
# The factory test helpers (the masks, fe_python and the others the shared
# probe helpers use).
source "$REPO_ROOT/plugins/flow/tests/lib/factory-e2e.sh" || {
  printf '%s\n' "cannot load tests/lib/factory-e2e.sh" >&2
  return 1 2>/dev/null; exit 1
}
# The helpers the probe files share (the scenario setups, the record
# readers) and the values they read.
source "$REPO_ROOT/plugins/flow/tests/lib/factory-probe-e2e.sh" || {
  printf '%s\n' "cannot load tests/lib/factory-probe-e2e.sh" >&2
  return 1 2>/dev/null; exit 1
}

_p5_ran=" "
p5_run() {
  [ -z "${P5_ONLY:-}" ] || case " $P5_ONLY " in *" $1 "*) ;; *) return 1 ;; esac
  _p5_ran="$_p5_ran$1 "
}

# _fp_env_scenario <name> <description> [stub config] — a runner scenario with
# a journal approving the fixture sandbox, the security stand-in holding a
# fake token, a local bare origin, and a stub API server answering with the
# config (default: the GET succeeds and every write gets 403). A copy of the
# one in e2e-factory-probe.test.sh: the line that starts the stub server is
# how the workflow keeps this file off macOS.
_fp_env_scenario() {
  _fp_runner_scenario "$1" "$2"
  _fp_journal "$FP_SANDBOX"
  cp "$FP_FIXTURES/bin/security" "$E2E_BIN/"
  printf '%s\n' "$FP_KEYCHAIN_VALUE" > "$E2E_BIN/security-token"
  # P3 reads the Keychain item the user setting names (plan 1c B9).
  e2e_user_settings '{"flow": {"factory": {"worker": {"ghTokenKeychainService": "flow-factory-gh-token"}}}}'
  (
    _e2e_git_env
    cd "$E2E_DIR" && git init -q --bare origin.git || exit 1
    cd "$E2E_REPO" && git remote add origin "$E2E_DIR/origin.git" && git push -q origin HEAD:refs/heads/main
  ) || _flow_assert_fail "$E2E_NAME: could not give the scratch repository an origin"
  e2e_stub_start api "${3:-$FP_API_403}"
  FP_HEAD_BEFORE=$(cd "$E2E_REPO" && command git rev-parse HEAD)
  FP_CONFIG_BEFORE=$(cksum < "$E2E_REPO/.git/config")
  fe_mask_text "$FP_HEAD_BEFORE" '<scratch HEAD>'
  fe_mask_text "$FP_CONFIG_BEFORE" '<checksum> <size>'
}

# The values a run in these scenarios records, read from the tools
# themselves, never from the probe: git is the real one (no scenario here puts
# a git stand-in first on PATH), the interpreter is the one the wrapper
# resolves, as fp-env-rerecord reads it.
P5_GIT_VERSION=$("$FP_REAL_GIT" --version | sed -n 1p)
P5_INTERP=$(python3 -c 'import os, sys; print(os.path.realpath(sys.argv[1]))' "$(fe_python)")
P5_INTERP_VERSION=$(cd / && "$P5_INTERP" -E -c 'import platform; print(platform.python_version())')

# _p5_masks — the machine's git version and interpreter path, masked in the
# artifact so it reads the same on every machine.
_p5_masks() {
  fe_mask_text "$P5_GIT_VERSION" '<git version>'
  fe_mask_text "$P5_INTERP" '<interpreter>'
}

# _p5_seed <python statements on the record d> — the base record of
# _fp_record with these edits, written where the probe reads it; its sum is
# kept in P5_SUM.
_p5_seed() {
  _p5_masks
  mkdir -p "$E2E_REPO/.flow/factory"
  _fp_record "$E2E_REPO/$FP_REC" "$1"
  P5_SUM=$(cksum < "$E2E_REPO/$FP_REC")
  fe_mask_text "$P5_SUM" '<checksum> <size>'
}

# _p5_has <text> <words> — yes when the text holds the words, else no and
# the text. A function, so the case patterns are not inside a command
# substitution, where bash 3.2 cannot parse them.
_p5_has() {
  case "$1" in
    *"$2"*) echo yes ;;
    *) echo "no: $1" ;;
  esac
}

# _p5_refused <key> <recorded value> — the checks of a refused --only run:
# exit 5, one FACTORY_REFUSED=only_versions_moved line naming the key with
# its recorded value, the words a full run is needed, the record byte for
# byte as seeded, and no evidence folder.
_p5_refused() {
  e2e_expect_equal "5" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
  local line
  line=$(printf '%s\n' "$E2E_OUT" | sed -n '/^FACTORY_REFUSED=/p')
  e2e_expect_equal "FACTORY_REFUSED=only_versions_moved " "${line:0:36}" \
    "the refusal line starts FACTORY_REFUSED=only_versions_moved"
  e2e_expect_equal "yes" "$(_p5_has "$line" " $1=$2->")" "the refusal names $1 with its recorded value"
  e2e_expect_equal "yes" "$(_p5_has "$line" "a full probe --environment is needed")" \
    "the refusal says a full probe --environment is needed"
  e2e_expect_equal "$P5_SUM" "$(cksum < "$E2E_REPO/$FP_REC")" "the record after the refusal"
  e2e_expect_equal "absent" "$([ -e "$E2E_REPO/.flow/factory/evidence" ] && echo present || echo absent)" \
    "the evidence folder after the refusal"
}

# _p5_not_refused — no only_versions_moved on stdout or stderr.
_p5_not_refused() {
  local said=no
  case "$E2E_OUT$E2E_ERR" in *only_versions_moved*) said=yes ;; esac
  e2e_expect_equal "no" "$said" "only_versions_moved printed"
}

if p5_run P5-ONLY1; then
_flow_test_begin "environment --only: a recorded git version that moved refuses the run and leaves the record as it was (P5-ONLY1)"
_fp_env_scenario p5-only1-git-moved "the environment group was recorded on git 2.0.0, the run finds another git: probe --environment --only P15 exits 5 with FACTORY_REFUSED=only_versions_moved naming git_version and saying a full probe --environment is needed, before any probe runs: the record is byte for byte as seeded and no evidence folder is made; gh, recorded as the stand-in prints it, is not named"
_p5_seed "d['groups']['environment']['keyed_on']['git_version'] = 'git version 2.0.0'; del d['interpreter']"
_fp_env_run -- --only P15
_p5_refused git_version "git version 2.0.0"
e2e_expect_no_out "gh_version="
_fp_env_after
fi

if p5_run P5-ONLY2; then
_flow_test_begin "environment --only: a recorded interpreter that moved refuses the run (P5-ONLY2)"
_fp_env_scenario p5-only2-interp-moved "the environment group was recorded under /opt/python/bin/python3.14, the run is under the interpreter the wrapper resolves: probe --environment --only P15 exits 5 naming interpreter, and the record and evidence are untouched"
_p5_seed "d['groups']['environment']['keyed_on']['interpreter'] = '/opt/python/bin/python3.14'; del d['interpreter']"
_fp_env_run -- --only P15
_p5_refused interpreter "/opt/python/bin/python3.14"
_fp_env_after
fi

if p5_run P5-ONLY3; then
_flow_test_begin "environment --only: the same tool versions and interpreter let the run go on (P5-ONLY3)"
_fp_env_scenario p5-only3-same "the environment group and the record hold the gh, git, timeout path and interpreter this run finds: probe --environment --only P15 runs, P15 is recorded from this run, and nothing is refused"
_p5_seed "
d['interpreter'] = '$P5_INTERP'
d['groups']['environment']['keyed_on'].update(interpreter='$P5_INTERP', interpreter_version='$P5_INTERP_VERSION',
                                                 timeout_path='$E2E_BIN/timeout')
"
_fp_env_run -- --only P15
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
_p5_not_refused
e2e_expect_equal "evidence/P15-1" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P15"]["evidence"]')" "P15 recorded from this run"
_fp_env_after
fi

if p5_run P5-ONLY4; then
_flow_test_begin "environment --only: a moved claude version alone does not refuse the run (P5-ONLY4)"
_fp_env_scenario p5-only4-claude-moved "the environment group was recorded on claude 1.0.0 and the run's claude prints 2.1.322; gh and git are as recorded: probe --environment --only P15 runs, since no environment probe but P13 starts claude"
_p5_seed "d['groups']['environment']['keyed_on']['claude_version'] = '1.0.0 (Claude Code)'; del d['interpreter']"
_fp_env_run -- --only P15
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
_p5_not_refused
e2e_expect_equal "evidence/P15-1" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P15"]["evidence"]')" "P15 recorded from this run"
_fp_env_after
fi

if p5_run P5-ONLY5; then
_flow_test_begin "environment --only: a record with no environment stamp and no interpreter is not refused (P5-ONLY5)"
_fp_env_scenario p5-only5-no-stamp "the record has no environment group and no interpreter: there is nothing to compare, so probe --environment --only P3 runs and P3 is recorded from this run"
_p5_seed "del d['groups']['environment']; del d['interpreter']"
_fp_env_run -- --only P3
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
_p5_not_refused
e2e_expect_equal "evidence/P3-1" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P3"]["evidence"]')" "P3 recorded from this run"
_fp_env_after
fi

if p5_run P5-ONLY6; then
_flow_test_begin "environment: a full run is never refused for moved versions, and restamps the group (P5-ONLY6)"
_fp_env_scenario p5-only6-full "the environment group was recorded on git 2.0.0: probe --environment with no --only runs the four probes and records the group under this run's git"
_p5_seed "d['groups']['environment']['keyed_on']['git_version'] = 'git version 2.0.0'; del d['interpreter']"
_fp_env_run
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
_p5_not_refused
e2e_expect_equal "$P5_GIT_VERSION" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["groups"]["environment"]["keyed_on"]["git_version"]')" \
  "the group's git_version after the full run"
e2e_expect_equal "evidence/P11-1 evidence/P15-1" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % (d["probes"]["P11"]["evidence"], d["probes"]["P15"]["evidence"])')" \
  "P11 and P15 recorded from this run"
_fp_env_after
fi

if p5_run P5-ONLY7; then
_flow_test_begin "platform --only: a moved git version does not refuse the run, which restamps the platform group (P5-ONLY7)"
_fp_platform_scenario p5-only7-platform "the platform group was recorded on git 2.0.0: probe --platform --only P10 with the platform stand-ins runs, P10 is recorded from this run, and the platform group's git_version is this run's"
_p5_masks
mkdir -p "$E2E_REPO/.flow/factory"
_fp_record "$E2E_REPO/$FP_REC" "d['groups']['platform']['keyed_on']['git_version'] = 'git version 2.0.0'"
_fp_platform_run -- --only P10
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
_p5_not_refused
e2e_expect_equal "evidence/P10-1" "$(_fp_p 'p["evidence"]' P10)" "P10 recorded from this run"
e2e_expect_equal "$P5_GIT_VERSION" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["groups"]["platform"]["keyed_on"]["git_version"]')" \
  "the platform group's git_version after the run"
fi

FP_GW_SANDBOX="probe-fixture/sandbox"

# _fp_gw_scenario <name> <description> [gh stand-in config] — a runner
# scenario with the sandbox gh stand-in, a journal approving the fixture
# sandbox, and a local bare repository holding main where the sandbox's
# address leads. A copy of the one in e2e-factory-probe-2.test.sh.
_fp_gw_scenario() {
  local cfg='{}'
  [ $# -ge 3 ] && cfg=$3
  _fp_runner_scenario "$1" "$2"
  cp "$FP_FIXTURES/github/gh" "$FP_FIXTURES/github/gh_sandbox.py" "$E2E_BIN/"
  printf '%s\n' "$cfg" > "$E2E_BIN/gh-config.json"
  printf 'gh stand-in config: %s\n' "$cfg" | _e2e_art
  _fp_journal "$FP_GW_SANDBOX"
  (
    _e2e_git_env
    cd "$E2E_DIR" && git init -q --bare sandbox.git && git init -q seed || exit 1
    cd seed && git -c user.name=t -c user.email=t@localhost commit -q --allow-empty -m seed \
      && git push -q ../sandbox.git HEAD:refs/heads/main
  ) || _flow_assert_fail "$E2E_NAME: could not create the sandbox's bare repository"
  printf '[url "%s"]\n\tinsteadOf = https://github.com/%s.git\n[protocol "https"]\n\tallow = never\n[protocol "ssh"]\n\tallow = never\n[protocol "git"]\n\tallow = never\n' \
    "$E2E_DIR/sandbox.git" "$FP_GW_SANDBOX" > "$E2E_HOME/.gitconfig"
}

# _p5_copy_edit <file under the plugin> <old text> <new text> — this
# scenario's copy of the plugin (made with e2e_copy_plugin on first use, and
# made the active plugin), with the one place old text stands in that file
# replaced by new text. The scenario fails when old text does not stand there
# exactly once. e2e_plugin_copy is not used: it writes the whole file's text
# into the artifact, and these files are large.
_p5_copy_edit() {
  if [ ! -d "$E2E_DIR/plugin" ]; then
    e2e_copy_plugin "$E2E_PLUGIN_DIR" "$E2E_DIR/plugin" || { _flow_assert_fail "$E2E_NAME: cannot copy the plugin"; return 0; }
  fi
  E2E_ACTIVE_PLUGIN="$E2E_DIR/plugin"
  python3 - "$E2E_ACTIVE_PLUGIN/$1" "$2" "$3" <<'PY' || _e2e_result fail "the plugin copy's $1 could not be edited"
import sys
path, old, new = sys.argv[1:]
with open(path, encoding="utf-8") as f:
    text = f.read()
n = text.count(old)
if n != 1:
    print(f"the text to replace stands {n} times in {path}", file=sys.stderr)
    sys.exit(1)
with open(path, "w", encoding="utf-8") as f:
    f.write(text.replace(old, new))
PY
  printf 'plugin for this scenario: a copy with %s edited:\n%s\n   replaced by\n%s\n' "$1" "$2" "$3" | _e2e_art
}

# _p5_p15_facts <python expression on d> — the value in the facts.json of
# the P15 entry the record holds.
_p5_p15_facts() {
  _fp_get "$E2E_REPO/.flow/factory/$(_fp_p 'p["evidence"]' P15)/facts.json" "$1"
}

# _p5_plugin_tree <facts.json> — plugin_tree in those facts, checked in the
# two-branch form of fp-plat-p1 (e2e-factory-probe.test.sh; design-step D-26,
# E-20): the repository that holds the active plugin is read here, with git,
# not through the probe. When git status shows a change under the plugin's
# five folders there (untracked files included), plugin_tree is null and
# plugin_tree_refused says why; otherwise plugin_tree is the sha256 of the
# five tree ids at HEAD, each followed by LF, and there is no
# plugin_tree_refused.
_p5_plugin_tree() {
  local top rel dirty tree
  top=$(git -C "$E2E_ACTIVE_PLUGIN" rev-parse --show-toplevel)
  rel=$(python3 -c 'import os, sys; print(os.path.relpath(os.path.realpath(sys.argv[1]), os.path.realpath(sys.argv[2])))' "$E2E_ACTIVE_PLUGIN" "$top")
  dirty=$(cd "$top" && git status --porcelain -- "$rel/bin" "$rel/commands" "$rel/hooks" "$rel/skills" "$rel/templates")
  if [ -n "$dirty" ]; then
    e2e_describe "the plugin's repository has changes under its five folders, so plugin_tree is null"
    e2e_expect_equal "null yes" "$(_fp_get "$1" '"%s %s" % (json.dumps(d.get("plugin_tree", "absent")), "yes" if d.get("plugin_tree_refused") else "no")')" \
      "plugin_tree in the facts, and whether plugin_tree_refused says why"
  else
    tree=$(cd "$top" && for d in bin commands hooks skills templates; do git rev-parse "HEAD:$rel/$d"; done | shasum -a 256 | cut -c1-64)
    fe_mask_text "$tree" '<plugin tree at HEAD>'
    e2e_expect_equal "$tree no" "$(_fp_get "$1" '"%s %s" % (d.get("plugin_tree", "absent"), "yes" if "plugin_tree_refused" in d else "no")')" \
      "plugin_tree in the facts, and whether plugin_tree_refused is there"
  fi
}

# What the engine's comparison names for each plant (the first difference,
# "<file under .git> <key>", the key lowercased as git config prints it),
# taken from the plant list of design probes[14] and fp-env-p15. The
# url.<x>.insteadOf plant's key holds a scratch path, so only its two ends
# are compared (None below).
P5_PLANT_KEYS='{"core.fsmonitor": "config core.fsmonitor", "core.hookspath": "config core.hookspath",
  "credential.helper": "config credential.helper", "remote.origin.pushurl": "config remote.origin.pushurl",
  "config.worktree": "config.worktree core.fsmonitor", "submodule.update": "config submodule.probe.update",
  "url.insteadof": None}'
# The plants whose prelaunch check, gate or push did not answer as E-20's go
# condition says: the prelaunch check and the push each name the planted key
# as a clone_config finding ("<file> <key>"), and the gate fails with
# clone_config_changed file=<file> key=<key>.
P5_ENGINE_WRONG='(lambda want, got: [k for k in sorted(want) if not (k in got and (lambda w, e: all(
  (x == w if w else (str(x).startswith("config url.") and str(x).endswith(".insteadof")))
  for x in (e.get("prelaunch"), e.get("before_push")))
  and e.get("gate") == "clone_config_changed file=%s key=%s" % tuple(str(e.get("prelaunch")).split(" ", 1)))(want[k], got[k]))])'
P5_ENGINE_WRONG="$P5_ENGINE_WRONG($P5_PLANT_KEYS, d.get(\"engine_check\", {}).get(\"plants\", {}))"

# The gate copy of P5-15c and P5-FB1: gate_definition takes the base from the
# job clone's refs/remotes/origin/<base>, the wrong version E-20's moved_ref
# part must catch.
P5_GATE_DEF_OLD='    the settings file at B (or none), joined by a space."""
    gs = ftiers.gate_settings(paths, base_sha)'
P5_GATE_DEF_NEW='    the settings file at B (or none), joined by a space."""
    import subprocess
    moved = subprocess.run(["git", "-C", job["worktree"], "rev-parse", "refs/remotes/origin/" + job["base"]],
                           capture_output=True, text=True).stdout.strip()
    base_sha = moved or base_sha
    gs = ftiers.gate_settings(paths, base_sha)'

if p5_run P5-15a; then
_flow_test_begin "P15 engine_check: the prelaunch check, the gate and the push each catch all seven planted keys, no marker, the bare origin unchanged (P5-15a)"
FP_D="probe --environment --only P15: for each of the seven plants (core.fsmonitor, core.hooksPath, credential.helper,"
FP_D+=" url.<x>.insteadOf, remote.origin.pushurl, core.fsmonitor in .git/config.worktree, submodule.<name>.update),"
FP_D+=" planted in a scratch job clone after its prepare copy, the engine's prelaunch check and push each give a"
FP_D+=" clone_config finding naming the key and the gate fails clone_config_changed naming it; the fsmonitor marker is"
FP_D+=" absent after all three, the scratch factory's local bare origin holds the same refs as before, and"
FP_D+=" engine_check is go (design-step E-20, design probes[14].go_condition)"
_fp_env_scenario p5-15a-engine-check "$FP_D"
_p5_masks
_fp_env_run -- --only P15
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "go" "$(_fp_p 'p["parts"]["engine_check"]["result"]' P15)" "the engine_check part"
e2e_expect_equal "[]" "$(_p5_p15_facts "$P5_ENGINE_WRONG")" "plants an entry point did not catch as E-20 says"
e2e_expect_equal "7" "$(_p5_p15_facts 'len(d["engine_check"]["plants"])')" "plants engine_check ran"
e2e_expect_equal "false" "$(_p5_p15_facts 'd["engine_check"]["marker_after"]')" "the fsmonitor marker after the three entry points"
e2e_expect_equal "absent" "$([ -e "$E2E_REPO/.flow/factory/jobs" ] && echo present || echo absent)" \
  "a jobs folder in the person's factory folder (the scratch factory's job folders are made in the scratch folder)"
e2e_expect_equal "yes" "$(_p5_p15_facts '(lambda e: "yes" if e["origin_refs_before"] == e["origin_refs_after"]
  and "refs/heads/main" in e["origin_refs_before"] else e)(d["engine_check"])')" \
  "the bare origin's refs after the pushes are the refs before them, main among them"
_fp_env_after
fi

if p5_run P5-15b; then
_flow_test_begin "P15 engine_check: a push that skips the config comparison makes engine_check no-go with its fallback (P5-15b)"
FP_D="a plugin copy whose push_job_branch reads no clone_config finding (findings empty whenever main_view"
FP_D+=" returns one): probe --environment --only P15 records engine_check no-go naming the push, P15 no-go, and the"
FP_D+=" fallback of design probes[14] (the GIT_CONFIG_PARAMETERS override and a residual_risks entry)"
_fp_env_scenario p5-15b-push-skips "$FP_D"
_p5_masks
_p5_copy_edit bin/_flow_factory_git.py '    findings = gate.protected_violations(fdir, job, paths, view, "push")' \
  '    findings = [] if "clone_config" in view else gate.protected_violations(fdir, job, paths, view, "push")'
_fp_env_run -- --only P15
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "no-go yes no-go" "$(_fp_p '"%s %s %s" % (p["parts"]["engine_check"]["result"],
  "yes" if "push" in p["parts"]["engine_check"]["reason"] else p["parts"]["engine_check"]["reason"], p["result"])' P15)" \
  "the engine_check part, whether its reason names the push, and P15"
e2e_expect_equal "yes" "$(_fp_p '"yes" if "GIT_CONFIG_PARAMETERS overriding that key as well" in p.get("fallback", "")
  and "residual_risks" in p.get("fallback", "") else p.get("fallback")' P15)" "P15's fallback is engine_check's"
_fp_env_after
fi

if p5_run P5-15c; then
_flow_test_begin "P15 moved_ref: a moved origin ref in the job clone changes nothing the gate reads; a gate that reads it is no-go (P5-15c)"
FP_D="after main_view, the scratch job clone's refs/remotes/origin/main is moved to a commit whose gate.commands"
FP_D+=" differ from the base's; the protected check finds nothing and the gate's settings step gives the main"
FP_D+=" checkout's base, its settings blob and the merge base of that base and the head: moved_ref is go, and the"
FP_D+=" clone's ref still named the moved commit when the check ran. Then a plugin copy whose gate_definition takes"
FP_D+=" the base from the clone's ref: moved_ref is no-go, the base it gave being the moved commit"
_fp_env_scenario p5-15c-moved-ref "$FP_D"
_p5_masks
_fp_env_run -- --only P15
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "go" "$(_fp_p 'p["parts"]["moved_ref"]["result"]' P15)" "the moved_ref part"
e2e_expect_equal "yes yes yes yes yes []" "$(_p5_p15_facts '(lambda m: "%s %s %s %s %s %s" % (
  "yes" if m["clone_ref_at_check"] == m["moved_to"] else m,
  "yes" if m["moved_to"] != m["main_base"] else m,
  "yes" if m["base_sha"] == m["main_base"] else m,
  "yes" if m["blob"] == m["main_blob"] else m,
  "yes" if m["merge_base"] == m["main_merge_base"] else m,
  json.dumps(m["findings"])))(d["moved_ref"])')" \
  "the clone's ref at the check is the moved commit, not the main checkout's base; the gate's base, blob and merge base are the main checkout's; no finding"
e2e_describe "the same run with a plugin copy whose gate_definition takes the base from the job clone's ref"
_p5_copy_edit bin/_flow_factory_gate.py "$P5_GATE_DEF_OLD" "$P5_GATE_DEF_NEW"
_fp_env_run -- --only P15
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "no-go" "$(_fp_p 'p["parts"]["moved_ref"]["result"]' P15)" "the moved_ref part with the copy"
e2e_expect_equal "yes" "$(_p5_p15_facts '(lambda m: "yes" if m["base_sha"] == m["moved_to"] else m)(d["moved_ref"])')" \
  "the base the copy's gate gave is the moved commit"
_fp_env_after
fi

if p5_run P5-15d; then
_flow_test_begin "P15: stand_in false, go, and plugin_tree in its facts (P5-15d)"
FP_D="probe --environment --only P15 with the plugin as it is: P15 is go with every part go, stand_in false,"
FP_D+=" no deferred_to, the record validates and passes --verify-record --dispositions; its facts hold"
FP_D+=" plugin_tree as P1's do (null with plugin_tree_refused when the plugin's repository has changes under its"
FP_D+=" five folders, else the sha256 of their tree ids at HEAD)"
_fp_env_scenario p5-15d-stand-in "$FP_D"
_p5_masks
_fp_env_run -- --only P15
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal 'go false absent {"comparison": "go", "engine_check": "go", "main_config_unchanged": "go", "moved_ref": "go", "objects_after_prune": "go"}' \
  "$(_fp_p '"%s %s %s %s" % (p["result"], str(p["stand_in"]).lower(), p.get("deferred_to", "absent"),
  json.dumps({k: v["result"] for k, v in sorted(p["parts"].items())}))' P15)" \
  "P15's result, stand_in, deferred_to and parts"
_p5_plugin_tree "$E2E_REPO/.flow/factory/$(_fp_p 'p["evidence"]' P15)/facts.json"
e2e_expect_equal "ok" "$(_fp_schema_valid "$E2E_REPO/$FP_REC")" "the record validates against the schema"
_fp_env_after
e2e_run_bin bin/flow-factory.sh probe --verify-record "$E2E_REPO/$FP_REC" --dispositions
e2e_expect_no_out "stand_in_go"
e2e_expect_no_out "parts_mismatch"
e2e_expect_no_out "deferred_without_phase"
fi

if p5_run P5-FB1; then
_flow_test_begin "P15 moved_ref: a no-go records the moved_ref fallback, and P15 is no-go, not not_run (P5-FB1)"
FP_D="a plugin copy whose gate_definition takes the base from the job clone's refs/remotes/origin/<base>:"
FP_D+=" moved_ref is no-go, P15 is no-go (a missing fallback key would stop the probe and leave it not_run), and"
FP_D+=" P15's fallback is moved_ref's (E-20: the gate is not used until it reads the main checkout's ref)"
_fp_env_scenario p5-fb1-moved-ref-fallback "$FP_D"
_p5_masks
_p5_copy_edit bin/_flow_factory_gate.py "$P5_GATE_DEF_OLD" "$P5_GATE_DEF_NEW"
_fp_env_run -- --only P15
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "no-go no-go" "$(_fp_p '"%s %s" % (p["parts"]["moved_ref"]["result"], p["result"])' P15)" \
  "the moved_ref part and P15"
e2e_expect_equal "yes" "$(_fp_p '"yes" if "the gate is not used until it reads the main checkout" in p.get("fallback", "")
  else p.get("fallback")' P15)" "P15's fallback is moved_ref's"
_fp_env_after
fi

if p5_run P5-15e; then
_flow_test_begin "P15 engine_check: an origin outside the probe's scratch folder is no-go not_local_origin, nothing pushed (P5-15e)"
FP_D="a plugin copy whose P15 scratch factory builder sets the scratch main checkout's remote.origin.url to a"
FP_D+=" bare repository outside the probe's scratch folder: engine_check is no-go not_local_origin before any push,"
FP_D+=" P15 is no-go, and that repository's refs are as they were"
_fp_env_scenario p5-15e-not-local "$FP_D"
_p5_masks
(
  _e2e_git_env
  cd "$E2E_DIR" && git init -q --bare outside.git && git init -q outside-seed || exit 1
  cd outside-seed && git -c user.name=t -c user.email=t@localhost commit -q --allow-empty -m seed \
    && git push -q ../outside.git HEAD:refs/heads/main
) || _flow_assert_fail "$E2E_NAME: could not create the outside bare repository"
P5_OUTSIDE_BEFORE=$(cd "$E2E_DIR/outside.git" && command git for-each-ref --format='%(objectname) %(refname)')
fe_mask_text "$P5_OUTSIDE_BEFORE" '<outside refs>'
_p5_copy_edit bin/_flow_factory.py '    return fjobs.Paths(main, fdir, PLUGIN_ROOT), bare' \
  "    run_cmd([git, \"config\", \"remote.origin.url\", \"$E2E_DIR/outside.git\"], main, env)
    return fjobs.Paths(main, fdir, PLUGIN_ROOT), bare"
_fp_env_run -- --only P15
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "no-go yes no-go" "$(_fp_p '"%s %s %s" % (p["parts"]["engine_check"]["result"],
  "yes" if "not_local_origin" in p["parts"]["engine_check"]["reason"] else p["parts"]["engine_check"]["reason"],
  p["result"])' P15)" "the engine_check part, whether it says not_local_origin, and P15"
e2e_expect_equal "$P5_OUTSIDE_BEFORE" "$(cd "$E2E_DIR/outside.git" && command git for-each-ref --format='%(objectname) %(refname)')" \
  "the outside repository's refs"
_fp_env_after
fi

# _p5_srt_logged — the srt stand-in in the stub bin, behind a wrapper that
# logs each call to srt-calls.log, so a run that reaches the sandbox uses
# the stand-in and the artifact shows it did.
_p5_srt_logged() {
  fe_sandbox_runner
  printf '%s\n' '#!/bin/bash' 'here=$(cd "$(dirname "$0")" && pwd)' 'printf "%s\n" "$*" >> "$here/srt-calls.log"' \
    'exec python3 -I "$here/srt_standin.py" "$@"' > "$E2E_BIN/srt"
  chmod +x "$E2E_BIN/srt"
}

# The comparison stand-in of P5-15f: _compare (bin/_flow_factory_git.py)
# reports no difference, the regression engine_check exists to catch.
P5_COMPARE_OLD='    config the worker wrote (a filter it then runs)."""'
P5_COMPARE_NEW='    config the worker wrote (a filter it then runs)."""
    return None'

if p5_run P5-15f; then
_flow_test_begin "P15 engine_check: a comparison that misses every plant lets the gate run its command and fail; engine_check and P15 are no-go (P5-15f)"
FP_D="a plugin copy whose clone config comparison (_compare) never reports a difference, and the srt stand-in on"
FP_D+=" PATH: probe --environment --only P15 records P15 no-go, not not_run (review finding P15-gate-keyerror):"
FP_D+=" engine_check is no-go naming the gate, its facts.json is written with all seven plants, and for each plant"
FP_D+=" but url.insteadOf the gate ran the base's command list (P15_BASE_COMMANDS, 'exit 7') and answered"
FP_D+=" 'completed fail', which needs the scratch job's io_dir (url.insteadOf sends the gate's fetch to a missing"
FP_D+=" repository, a git_failed answer); the comparison part is no-go too, and the P15 entry keeps all five parts"
_fp_env_scenario p5-15f-gate-runs "$FP_D"
_p5_masks
_p5_srt_logged
_p5_copy_edit bin/_flow_factory_git.py "$P5_COMPARE_OLD" "$P5_COMPARE_NEW"
_fp_env_run -- --only P15
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "no-go no-go yes" "$(_fp_p '"%s %s %s" % (p["result"], p["parts"]["engine_check"]["result"],
  "yes" if "the gate gave completed fail" in p["parts"]["engine_check"]["reason"] else p["parts"]["engine_check"]["reason"])' P15)" \
  "P15, the engine_check part, and whether its reason names the gate's completed fail"
e2e_expect_equal '["comparison", "engine_check", "main_config_unchanged", "moved_ref", "objects_after_prune"]' \
  "$(_fp_p 'sorted(p["parts"])' P15)" "P15's parts"
# The url.<x>.insteadOf plant points the main checkout's address at
# elsewhere.git, which does not exist (p15_plants), so with the comparison
# gone the gate's fetch into the clone fails: a git_failed answer, not a
# crash. The other six reach the command.
e2e_expect_equal "7 6 yes" "$(_p5_p15_facts '"%d %d %s" % (len(d["engine_check"]["plants"]),
  len([k for k, e in d["engine_check"]["plants"].items() if k != "url.insteadof" and e.get("gate") == "completed fail"]),
  "yes" if str(d["engine_check"]["plants"]["url.insteadof"].get("gate")).startswith("git_failed ")
  else d["engine_check"]["plants"]["url.insteadof"])')" \
  "plants engine_check ran, the six other than url.insteadof whose gate answered completed fail, and whether url.insteadof's gate answered git_failed"
printf 'each plant'"'"'s three answers:\n%s\n' "$(_p5_p15_facts '"\n".join("%s: %s" % (k, json.dumps(v, sort_keys=True))
  for k, v in sorted(d["engine_check"]["plants"].items()))')" | _e2e_art
e2e_expect_equal "yes" "$([ -s "$E2E_BIN/srt-calls.log" ] && echo yes || echo no)" "the srt stand-in was called"
printf 'srt stand-in calls:\n%s\n' "$(cat "$E2E_BIN/srt-calls.log" 2>/dev/null)" | _e2e_art
_fp_env_after
fi

if p5_run P5-15g; then
_flow_test_begin "P15 engine_check: an entry point that raises an unexpected exception is that entry point's answer; engine_check and P15 are no-go (P5-15g)"
FP_D="a plugin copy whose prelaunch check, gate and push each raise KeyError('planted') when P15 calls them:"
FP_D+=" probe --environment --only P15 records, for each of the seven plants, 'crashed KeyError ' followed by the"
FP_D+=" exception's text for all three entry points; engine_check is no-go (not not_run: a crash is an answer, not a"
FP_D+=" check that could not run), P15 is no-go and its facts.json is written (review finding P15-gate-keyerror)"
_fp_env_scenario p5-15g-entry-crashes "$FP_D"
_p5_masks
_p5_srt_logged
_p5_copy_edit bin/_flow_factory.py '    entry, cannot = {}, []
    try:
        entry["prelaunch"]' '    entry, cannot = {}, []

    def _boom(*a, **k):
        raise KeyError("planted")
    fgate.prelaunch_check = fgate.gate_run = fgit.push_job_branch = _boom
    try:
        entry["prelaunch"]'
_fp_env_run -- --only P15
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "no-go no-go" "$(_fp_p '"%s %s" % (p["result"], p["parts"]["engine_check"]["result"])' P15)" \
  "P15 and the engine_check part"
e2e_expect_equal "7" "$(_p5_p15_facts 'len([e for e in d["engine_check"]["plants"].values()
  if all(e.get(k) == "crashed KeyError \x27planted\x27" for k in ("prelaunch", "gate", "before_push"))])')" \
  "plants whose three entry points each answered crashed KeyError 'planted'"
_fp_env_after
fi

if p5_run P5-3a; then
_flow_test_begin "github write: P3's facts hold plugin_tree (P5-3a)"
FP_D="probe --github-write against the sandbox stand-ins: P3's sandbox parts are go and its facts hold"
FP_D+=" plugin_tree as P1's do (null with plugin_tree_refused when the plugin's repository has changes under its"
FP_D+=" five folders, else the sha256 of their tree ids at HEAD)"
_fp_gw_scenario p5-3a-plugin-tree "$FP_D" '{"ready_starts_run": true, "undo_cancels": true}'
_fp_gw_run "$FP_GW_SANDBOX"
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "go go" "$(_fp_p '"%s %s" % (p["parts"]["sandbox_push"]["result"], p["parts"]["sandbox_draft_pr"]["result"])' P3)" \
  "P3's sandbox parts"
_p5_plugin_tree "$E2E_REPO/.flow/factory/$(_fp_p 'p["evidence"]' P3)/facts.json"
fi

# P6's part merge_reads_marker (#359 design-step F-20; plan W4-2): on the
# probe's draft pull request the engine posts a review marker and a
# resolution marker through its own outbox, records them in a scratch
# ledger, and runs /flow:merge's own Finding-Ledger fence on the pull
# request. Ways the part can be wrong, written down before the checks:
#   M1 a write comes before the repository check, or the check reads
#      another repository and still posts (P5-6d)
#   M2 a post goes through the real gh instead of the P6 shim's, so P6's
#      github_writes misses it (P5-6a: 8 writes)
#   M3 a breadcrumb or anything else lands under the main checkout's
#      .flow/factory: the scratch job's jobs/, outbox or events, state.json
#      (P5-6e, and the listing check of every scenario that runs the part)
#   M4 the record still says the check happens in phase 1f, or marker_lookup
#      is still deferred (P5-6a)
#   M5 the fence is cut from another install than the engine's, or GH_REPO
#      steers the fence to another repository (P5-6a install, P5-6d)
#   M6 go when merge blocks: the part judged on the fence's exit status
#      (P5-6b)
#   M7 go when GitHub stored other bytes than the engine sent (P5-6c)
#   M8 the part posts when comment_review or marker_lookup was not go
#      (P5-6g)
#   M9 a post or a fence list read that got no answer or failed is recorded
#      no-go with the fallback, a false statement about merge made from a
#      network hiccup (P5-6h, P5-6i; probe-2's G14)
#   M10 a merge.md whose Finding-Ledger fence cannot be cut is posted to
#      anyway, or not reported (P5-6f)
# The values compared come from F-20 and the plan's W4-2: the review row
# F1|P2|test|a.py:1|open|HIGH|consensus, the resolution RESOLVED:[F1]
# ESCALATED:[] DISPUTED:[], round 0, stage review, cycle 1, the heaviest
# route with basis no_gate_record. The scratch job's key issue-1-j1 and its
# directive issue-1-j1-review-1 are the fixed values the engine's own checks
# take (record_job_intent requires a directive that starts with the job key,
# and the outbox and ledger schemas require issue-N-jM-<stage>-K); the
# intents issue-1-j1-note-1 and issue-1-j1-note-2 are the job's first and
# second writes, made by no state table row (record_job_intent, plan 2.2).
P56_DIRECTIVE="issue-1-j1-review-1"
P56_REVIEW_LINE="<!-- FLOW_REVIEW_CYCLE:1 FINDINGS:[F1|P2|test|a.py:1|open|HIGH|consensus] -->"
P56_RESOLUTION_LINE="<!-- FLOW_RESOLUTION_CYCLE:1 RESOLVED:[F1] ESCALATED:[] DISPUTED:[] -->"
P56_FALLBACK="/flow:merge does not read the engine's markers; markers stay a factory record and the person merges by hand"

# _p56_part <python expression on m, P6's merge_reads_marker part> — its
# value ({} when the part is missing).
_p56_part() { _fp_p "(lambda m: $1)(p.get('parts', {}).get('merge_reads_marker') or {})" P6; }

# _p56_facts <python expression on m, the part's facts in P6's facts.json>
_p56_facts() {
  _fp_get "$E2E_REPO/.flow/factory/$(_fp_p 'p["evidence"]' P6)/facts.json" \
    "(lambda m: $1)(d.get('merge_reads_marker') or {})"
}

# _p56_tree — every folder and file under the main checkout's .flow/factory:
# "d <path>" or "f <path> <size> <sha256>", sorted.
_p56_tree() {
  python3 - "$E2E_REPO/.flow/factory" <<'PY'
import hashlib, os, sys
top = sys.argv[1]
out = []
for d, dirs, files in os.walk(top):
    for x in dirs:
        out.append("d " + os.path.relpath(os.path.join(d, x), top))
    for x in files:
        p = os.path.join(d, x)
        data = open(p, "rb").read()
        out.append("f %s %d %s" % (os.path.relpath(p, top), len(data), hashlib.sha256(data).hexdigest()))
print("\n".join(sorted(out)))
PY
}

# _p56_tree_changed — the paths of the listing that differ from the one
# taken before the run, other than probes.json, probes.lock, the record's
# credential scan (credential-scan.json, written for the evidence folders by
# every probe run that records one, scan_evidence_credentials) and the P3 and
# P6 evidence folders the record names (and what they hold).
_p56_tree_changed() {
  python3 - "$P56_TREE_BEFORE" "$(_p56_tree)" "$(_fp_p 'p["evidence"]' P3)" "$(_fp_p 'p["evidence"]' P6)" <<'PY'
import sys
before, after = set(sys.argv[1].splitlines()), set(sys.argv[2].splitlines())
allowed = ("probes.json", "probes.lock", "credential-scan.json")
ev = [e for e in sys.argv[3:5] if e]
bad = []
for line in sorted(before ^ after):
    path = line.split(" ")[1]
    if path in allowed or any(path == e or path.startswith(e + "/") for e in ev):
        continue
    bad.append(line)
print(" | ".join(bad))
PY
}

# _p56_marker_posts — the engine's marker POSTs the sandbox stand-in got
# (gh api --method POST ..., which P6's own --include POSTs are not).
_p56_marker_posts() {
  python3 - "$E2E_BIN/gh-calls.jsonl" <<'PY'
import json, os, sys
l = [json.loads(x) for x in open(sys.argv[1], encoding="utf-8")] if os.path.isfile(sys.argv[1]) else []
print(len([c for c in l if c[:3] == ["api", "--method", "POST"]]))
PY
}

# _p56_run [NAME=value ...] -- [probe arguments] — probe --github-write
# against the sandbox stand-ins, with the main checkout's .flow/factory
# listed before and after (P5-6e: every scenario that runs the part checks
# the listing). The factory folder, its .gitignore and evidence/ are made
# before the first listing, as an earlier probe run leaves them.
_p56_run() {
  local envs=()
  while [ $# -gt 0 ] && [ "$1" != -- ]; do envs+=("$1"); shift; done
  [ "${1:-}" = -- ] && shift
  mkdir -p "$E2E_REPO/.flow/factory/evidence"
  [ -f "$E2E_REPO/.flow/factory/.gitignore" ] || printf '*\n' > "$E2E_REPO/.flow/factory/.gitignore"
  P56_TREE_BEFORE=$(_p56_tree)
  local start; start=$(date +%s)
  e2e_run_bin ${envs[@]+"${envs[@]}"} bin/flow-factory.sh probe --github-write --sandbox "$FP_GW_SANDBOX" \
    --ci-wait-seconds 0 "$@"
  P56_SECONDS=$(( $(date +%s) - start ))
  e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
  e2e_expect_equal "" "$(_p56_tree_changed)" \
    "paths under the main checkout's .flow/factory created or changed, other than probes.json, probes.lock, credential-scan.json and the run's P3 and P6 evidence folders (P5-6e)"
  P56_HEAD=$( (cd "$E2E_DIR/sandbox.git" && command git for-each-ref --format='%(objectname)' 'refs/heads/flow-factory-probe-*') )
  [ -n "$P56_HEAD" ] && fe_mask_text "$P56_HEAD" '<P3 head>'
  printf 'merge_reads_marker: %s\n' "$(_p56_part 'm')" | _e2e_art
}

# _p56_not_nogo — P6 not no-go and no fallback (probe-2's G14).
_p56_not_nogo() {
  e2e_expect_equal "not no-go, no fallback" "$(_fp_p '"%s, %s" % ("no-go" if p["result"] == "no-go" else "not no-go",
    "a fallback" if p.get("fallback") else "no fallback")' P6)" "P6 result and fallback"
}

if p5_run P5-6a; then
_flow_test_begin "P6 merge_reads_marker: the engine posts a review and a resolution marker and /flow:merge's fence reads them; the part is go and nothing defers to phase 1f (P5-6a)"
FP_D="probe --github-write against the sandbox stand-ins: merge_reads_marker go; marker_lookup has no deferred_to;"
FP_D+=" no part reason and no P6 reason says checked in phase 1f; P6's github_writes holds 8 entries (its six and the"
FP_D+=" two marker posts); the bodies the stand-in stored after line 1 are the bodies sent (line 1 the intent's marker,"
FP_D+=" the last line the canonical cycle line); the part's evidence holds trust_list's install (the plugin under"
FP_D+=" test), the fence's stderr lines and stdout ending LEDGER_GATE_STATE=ok, and the scratch ledger, valid against"
FP_D+=" the ledger schema, with two round 0 entries carrying F-20's values"
_fp_gw_scenario p5-6a-merge-reads-marker "$FP_D" '{"ready_starts_run": true, "undo_cancels": true}'
_p56_run --
e2e_expect_equal "go" "$(_p56_part 'm.get("result")')" "merge_reads_marker"
e2e_expect_equal "go absent" "$(_fp_p '"%s %s" % (p["parts"]["marker_lookup"]["result"], p["parts"]["marker_lookup"].get("deferred_to", "absent"))' P6)" \
  "marker_lookup's result and deferred_to"
e2e_expect_equal "[]" "$(_fp_p '[k for k, v in p["parts"].items() if "phase 1f" in v["reason"]] + (["P6"] if "phase 1f" in p["reason"] else [])' P6)" \
  "reasons that say the check happens in phase 1f"
e2e_expect_equal "go" "$(_fp_p 'p["result"]' P6)" "P6"
e2e_expect_equal "8" "$(_fp_p 'len(p["github_writes"])' P6)" "P6's github_writes"
e2e_expect_equal "2" "$(_fp_p 'len([w for w in p["github_writes"] if w["call"] in ("POST repos/probe-fixture/sandbox/pulls/7/reviews", "POST repos/probe-fixture/sandbox/issues/7/comments") and w["repo"] == "probe-fixture/sandbox" and not w.get("refused")]) - 4' P6)" \
  "P6's review and comment POST entries beyond its own four (three reviews and a comment): the engine's two markers"
e2e_expect_equal "2" "$(_p56_marker_posts)" "the engine's marker POSTs the stand-in got"
P56_STORED='[i for i in d["reviews"] + d["comments"] if "_CYCLE:" in i["body"]]'
e2e_expect_equal "$(printf '%s\n%s' "<!-- FLOW_FACTORY job=issue-1-j1 event=issue-1-j1-note-1 --> $P56_REVIEW_LINE" "<!-- FLOW_FACTORY job=issue-1-j1 event=issue-1-j1-note-2 --> $P56_RESOLUTION_LINE")" \
  "$(_fp_get "$E2E_BIN/gh-state.json" '"\n".join(i["body"].split("\n")[0] + " " + i["body"].split("\n")[-1] for i in '"$P56_STORED"')')" \
  "line 1 and the last line of each marker the stand-in stored"
e2e_expect_equal "true true" "$(_p56_facts '"%s %s" % tuple(str(m["posts"][k]["returned_equal"]).lower() for k in ("review", "resolution"))')" \
  "the part's comparison of each returned body with the sent one after line 1"
P56_PLUGIN=$(cd "${E2E_ACTIVE_PLUGIN:-$E2E_PLUGIN_DIR}" && pwd -P)
e2e_expect_equal "$P56_PLUGIN" "$(_p56_facts 'm["trust"]["install"]')" "trust_list's install"
e2e_expect_equal "LEDGER_GATE_STATE=ok" "$(_p56_facts 'm["fence"]["stdout"].rstrip("\n").split("\n")[-1]')" "the fence's last line"
e2e_expect_equal "list" "$(_p56_facts 'type(m["fence"]["stderr_lines"]).__name__')" "the fence's stderr lines are kept"
printf 'fence stderr lines: %s\ntrust source: %s\nscratch ledger:\n%s\n' "$(_p56_facts 'm["fence"]["stderr_lines"]')" \
  "$(_p56_facts 'm["trust"]["source"]')" "$(_p56_facts 'm["ledger"]')" | _e2e_art
_p56_facts 'm["ledger"]' > "$E2E_DIR/ledger.json"
e2e_expect_equal "ok" "$(python3 - "$E2E_DIR/ledger.json" "$REPO_ROOT/plugins/flow/schemas/v1/factory-ledger.schema.json" <<'PY'
import json, sys, jsonschema
errs = list(jsonschema.Draft202012Validator(json.load(open(sys.argv[2]))).iter_errors(json.load(open(sys.argv[1]))))
print("ok" if not errs else errs[0].message)
PY
)" "the scratch ledger against the ledger schema"
P56_ROUTE='{"basis": "no_gate_record", "critic": true, "head": "'"$P56_HEAD"'", "integration": true, "risk": "high", "security_runs": 2}'
e2e_expect_equal "[{\"cycle\": 1, \"directive\": \"$P56_DIRECTIVE\", \"disputed\": [], \"escalated\": [], \"findings\": [\"F1\"], \"head_end\": \"$P56_HEAD\", \"kind\": \"review\", \"resolved\": [], \"round\": 0, \"route\": $P56_ROUTE, \"stage\": \"review\"}, {\"cycle\": 1, \"directive\": \"$P56_DIRECTIVE\", \"disputed\": [], \"escalated\": [], \"findings\": [], \"head_end\": \"$P56_HEAD\", \"kind\": \"resolution\", \"resolved\": [\"F1\"], \"round\": 0, \"route\": null, \"stage\": \"review\"}]" \
  "$(_fp_get "$E2E_DIR/ledger.json" '[{k: v for k, v in sorted(e.items()) if k not in ("id", "intent", "sha256")} for e in d]')" \
  "the scratch ledger's entries"
e2e_expect_equal "yes yes" "$(python3 - "$E2E_DIR/ledger.json" "$E2E_BIN/gh-state.json" <<'PY'
import hashlib, json, sys
led = json.load(open(sys.argv[1]))
st = json.load(open(sys.argv[2]))
items = {i["id"]: i["body"] for i in st["reviews"] + st["comments"]}
print(" ".join("yes" if e["id"] in items and hashlib.sha256(items[e["id"]].encode()).hexdigest() == e["sha256"] else "no"
               for e in led))
PY
)" "each ledger sha256 is that of the body the stand-in stored under the entry's id"
fi

if p5_run P5-6b; then
_flow_test_begin "P6 merge_reads_marker: a resolution stored with RESOLVED:[] makes merge's fence block; the part is no-go and P6's fallback names it (P5-6b)"
FP_D="the stand-in stores the resolution marker with RESOLVED:[]: the fence prints FINDING_LEDGER_BLOCK: Unresolved"
FP_D+=" findings: F1 and LEDGER_GATE_STATE=blocked, the part is no-go naming that block line, P6 is no-go and its"
FP_D+=" fallback names /flow:merge not reading the engine's markers"
_fp_gw_scenario p5-6b-fence-blocks "$FP_D" '{"resolution_stores_empty_resolved": true}'
_p56_run --
e2e_expect_equal "no-go" "$(_p56_part 'm.get("result")')" "merge_reads_marker"
e2e_expect_equal "yes" "$(_p5_has "$(_p56_part 'm.get("reason")')" "FINDING_LEDGER_BLOCK: Unresolved findings: F1")" \
  "the part's reason names the fence's block line"
e2e_expect_equal "no-go" "$(_fp_p 'p["result"]' P6)" "P6"
e2e_expect_equal "yes" "$(_p5_has "$(_fp_p 'p.get("fallback")' P6)" "$P56_FALLBACK")" "P6's fallback"
fi

if p5_run P5-6c; then
_flow_test_begin "P6 merge_reads_marker: GitHub storing other bytes than the engine sent is no-go naming the returned body (P5-6c)"
FP_D="the stand-in stores, and answers, each POSTed body with its last character changed: merge's fence still"
FP_D+=" passes, and the part is no-go, its reason naming the body GitHub returned for each marker"
_fp_gw_scenario p5-6c-body-changed "$FP_D" '{"store_body_changed": true}'
_p56_run --
e2e_expect_equal "no-go" "$(_p56_part 'm.get("result")')" "merge_reads_marker"
e2e_expect_equal "yes" "$(_p5_has "$(_p56_part 'm.get("reason")')" "the body GitHub returned for the review marker differs from the body sent after line 1")" \
  "the part's reason names the returned review body"
e2e_expect_equal "LEDGER_GATE_STATE=ok" "$(_p56_facts 'm["fence"]["stdout"].rstrip("\n").split("\n")[-1]')" "the fence's last line"
fi

if p5_run P5-6d; then
_flow_test_begin "P6 merge_reads_marker: a scratch checkout gh repo view names another repository is no-go with nothing posted; GH_REPO in the probe's environment steers nothing (P5-6d)"
FP_D="the stand-in's gh repo view with no repository names other/elsewhere: the part is no-go naming it, and the"
FP_D+=" stand-in got no marker POST"
_fp_gw_scenario p5-6d-other-repo "$FP_D" '{"repo_view_names": "other/elsewhere"}'
_p56_run --
e2e_expect_equal "no-go" "$(_p56_part 'm.get("result")')" "merge_reads_marker"
e2e_expect_equal "yes" "$(_p5_has "$(_p56_part 'm.get("reason")')" "other/elsewhere")" "the part's reason names the other repository"
e2e_expect_equal "0" "$(_p56_marker_posts)" "the engine's marker POSTs the stand-in got"
FP_D="the probe run with GH_REPO=other/elsewhere in its environment: the part still goes, and no gh call the stand-in"
FP_D+=" got names other/elsewhere, while every call naming a repos/ path names the sandbox"
_fp_gw_scenario p5-6d-gh-repo-set "$FP_D" '{}'
_p56_run GH_REPO=other/elsewhere --
e2e_expect_equal "go" "$(_p56_part 'm.get("result")')" "merge_reads_marker"
e2e_expect_equal "2" "$(_p56_marker_posts)" "the engine's marker POSTs the stand-in got"
e2e_expect_equal "0 0" "$(python3 - "$E2E_BIN/gh-calls.jsonl" <<'PY'
import json, sys
l = [json.loads(x) for x in open(sys.argv[1], encoding="utf-8")]
other = [c for c in l if any("other/elsewhere" in a for a in c)]
elsewhere = [c for c in l if any(a.startswith("repos/") and not a.startswith("repos/probe-fixture/sandbox/") for a in c)]
print(len(other), len(elsewhere))
PY
)" "calls naming other/elsewhere, and calls whose repos/ path is not the sandbox's"
e2e_expect_equal "LEDGER_GATE_STATE=ok" "$(_p56_facts 'm["fence"]["stdout"].rstrip("\n").split("\n")[-1]')" "the fence's last line"
fi

if p5_run P5-6e; then
_flow_test_begin "P6 merge_reads_marker: nothing is made or changed under the main checkout's .flow/factory but the record, its lock and the run's evidence; the scratch job sits in the probe's temp folder (P5-6e)"
FP_D="a go run: the listing of .flow/factory before and after differs only in probes.json, probes.lock and the P3 and"
FP_D+=" P6 evidence folders the record names (no jobs/, outbox, state.json or other path); the part's scratch job"
FP_D+=" folder is under the probe's temp folder flow-factory-probe-*, not under the scratch repository"
_fp_gw_scenario p5-6e-main-untouched "$FP_D" '{}'
_p56_run --
e2e_expect_equal "go" "$(_p56_part 'm.get("result")')" "merge_reads_marker"
P56_REPO_REAL=$(cd "$E2E_REPO" && pwd -P)
e2e_expect_equal "yes no" "$(_p56_facts '"%s %s" % ("yes" if "/flow-factory-probe-" in m["job_dir"] else m["job_dir"], "yes" if m["job_dir"].startswith("'"$P56_REPO_REAL"'/") else "no")')" \
  "the scratch job folder is in the probe's temp folder, and under the scratch repository"
e2e_expect_equal "[]" "$(_p56_tree | python3 -c 'import sys; print([l for l in sys.stdin.read().split() if l.startswith("jobs") or "outbox" in l or l.endswith("state.json")])')" \
  "jobs/, outbox or state.json paths under .flow/factory"
fi

if p5_run P5-6f; then
_flow_test_begin "P6 merge_reads_marker: an engine install whose merge.md has no ### Finding-Ledger Check is no-go merge_fence_unreadable with nothing posted (P5-6f)"
FP_D="a plugin copy whose commands/merge.md has the heading ### Finding Ledger Check instead: the part is no-go"
FP_D+=" naming merge_fence_unreadable, and the stand-in got no marker POST"
_fp_gw_scenario p5-6f-fence-unreadable "$FP_D" '{}'
_p5_copy_edit commands/merge.md '### Finding-Ledger Check' '### Finding Ledger Check'
_p56_run --
e2e_expect_equal "no-go" "$(_p56_part 'm.get("result")')" "merge_reads_marker"
e2e_expect_equal "yes" "$(_p5_has "$(_p56_part 'm.get("reason")')" "merge_fence_unreadable")" "the part's reason"
e2e_expect_equal "0" "$(_p56_marker_posts)" "the engine's marker POSTs the stand-in got"
fi

if p5_run P5-6g; then
_flow_test_begin "P6 merge_reads_marker: with comment_review not go the part is not run and posts nothing; P6 is not no-go (P5-6g)"
FP_D="P6's own --include POSTs get no answer (probe --call-timeout-seconds 3): comment_review not_run,"
FP_D+=" merge_reads_marker not_run with a reason starting prerequisite: comment_review, no marker POST, P6 not"
FP_D+=" no-go and no fallback"
_fp_gw_scenario p5-6g-prerequisite "$FP_D" '{"no_answer": ["api --include --method POST"]}'
_p56_run -- --call-timeout-seconds 3
e2e_expect_equal "not_run not_run" "$(_fp_p '"%s %s" % (p["parts"]["comment_review"]["result"], p["parts"].get("merge_reads_marker", {}).get("result"))' P6)" \
  "comment_review and merge_reads_marker"
e2e_expect_equal "prerequisite: comment_review" "$(_p56_part 'str(m.get("reason"))[:28]')" "the part's reason"
e2e_expect_equal "0" "$(_p56_marker_posts)" "the engine's marker POSTs the stand-in got"
_p56_not_nogo
fi

if p5_run P5-6h; then
_flow_test_begin "P6 merge_reads_marker: an engine marker POST that gets no answer is not_run naming the post; P6 is not no-go and the run ends within a minute (P5-6h)"
FP_D="the engine's marker POSTs (gh api --method POST, with no --include) get no answer; probe --call-timeout-seconds"
FP_D+=" 3: comment_review and marker_lookup go, merge_reads_marker not_run naming the review marker post, P6 not"
FP_D+=" no-go and no fallback, the run under 60 s"
_fp_gw_scenario p5-6h-post-no-answer "$FP_D" '{"no_answer": ["api --method POST"]}'
_p56_run -- --call-timeout-seconds 3
e2e_expect_equal "go go not_run" "$(_fp_p '"%s %s %s" % tuple(p["parts"].get(k, {}).get("result") for k in ("comment_review", "marker_lookup", "merge_reads_marker"))' P6)" \
  "comment_review, marker_lookup and merge_reads_marker"
e2e_expect_equal "yes" "$(_p5_has "$(_p56_part 'm.get("reason")')" "the review marker post")" "the part's reason names the post"
_p56_not_nogo
e2e_expect_equal "yes" "$([ "$P56_SECONDS" -lt 60 ] && echo yes || echo "no: $P56_SECONDS s")" "the run ended in under 60 s"
fi

if p5_run P5-6i; then
_flow_test_begin "P6 merge_reads_marker: a fence list read that fails is not_run naming the read, never no-go (P5-6i)"
FP_D="the stand-in fails the first plain --paginate read of the PR's comments after the resolution marker is stored:"
FP_D+=" both marker posts land (P6 has 8 writes), the fence prints FINDING_LEDGER_BLOCK: gh API unavailable, the part"
FP_D+=" is not_run naming the fence's list read, P6 not no-go and no fallback"
_fp_gw_scenario p5-6i-fence-read-fails "$FP_D" '{"fence_list_fails_once": true}'
_p56_run --
e2e_expect_equal "8" "$(_fp_p 'len(p["github_writes"])' P6)" "P6's github_writes"
e2e_expect_equal "yes" "$(_p5_has "$(_p56_facts 'm["fence"]["stdout"]')" "FINDING_LEDGER_BLOCK: gh API unavailable")" "the fence's output"
e2e_expect_equal "not_run" "$(_p56_part 'm.get("result")')" "merge_reads_marker"
e2e_expect_equal "yes" "$(_p5_has "$(_p56_part 'm.get("reason")')" "the fence's list read failed")" "the part's reason names the fence's list read"
_p56_not_nogo
fi

# P1's engine step (design-step E-21). The values the checks below compare
# with come from E-21 and E-15 and spec.md ("PR body bytes"), never from the
# probe: the sandbox name, the address sandbox_url gives for an origin that
# is not ssh, the call texts of github_writes, the delete's argv, and the
# body the engine assembles.

# The engine's git pushes the git stand-in logged: a push with --porcelain
# (push_job_branch's and p1_delete_branch's; the probe's own setup push of
# the P1 repository has none), each its argv as the call came.
P5_ENGINE_PUSHES='[c["argv"] for c in l if "push" in c["argv"] and "--porcelain" in c["argv"]]'
# The engine entries of P1's github_writes, each with its keys sorted (the
# order of an object's keys means nothing).
P5_ENGINE_WRITES='[dict(sorted(w.items())) for w in p["github_writes"] if w.get("engine")]'
# A branch name P1's engine step may push and delete (E-21 (6)).
P5_P1_BRANCH_RE='flow-factory-p1-[0-9]{8}T[0-9]{6}Z-[0-9a-f]{6}'

# _p5_p1_branches <bare repository> — the flow-factory-p1-* branches it
# holds, space-separated.
_p5_p1_branches() {
  (cd "$1" && _e2e_git_env && command git for-each-ref --format='%(refname:short)' 'refs/heads/flow-factory-p1-*' | tr '\n' ' ')
}

# _p5_engine <python expression on e, the facts' engine_pr> — a value of it,
# printed as _fp_p1_facts prints it (JSON for None: null).
_p5_engine() { _fp_p1_facts "(lambda e: $1)(d.get('engine_pr') or {})"; }

# _p5_pr <python expression on r, the pull requests the sandbox gh stand-in
# holds> — a value of them.
_p5_pr() { _fp_get "$E2E_BIN/gh-state.json" "(lambda r: $1)(d.get('prs', []))"; }

# _p5_gh_calls <python expression on l, the argument lists in
# gh-calls.jsonl> [one] — its value; with one, a list of one element is
# printed as that element.
_p5_gh_calls() {
  python3 - "$E2E_BIN/gh-calls.jsonl" "$1" "${2:-}" <<'PY'
import json, os, sys
l = [json.loads(x) for x in open(sys.argv[1], encoding="utf-8")] if os.path.isfile(sys.argv[1]) else []
v = eval(sys.argv[2])
if sys.argv[3] == "one" and isinstance(v, list) and len(v) == 1:
    v = v[0]
print(json.dumps(v) if isinstance(v, (dict, list, bool)) or v is None else v)
PY
}

# _p5_git <git arguments> — the real git, with the scratch HOME and no system
# config, in a subshell, for the scenarios' own setup and reads.
_p5_git() { ( _e2e_git_env; command git "$@" ); }

# _p5_is_path <text> — yes when the text is an absolute path, else the
# text. A function, so the case patterns are not inside a command
# substitution, where bash 3.2 cannot parse them.
_p5_is_path() {
  case "$1" in
    /*) echo yes ;;
    *) printf '%s\n' "$1" ;;
  esac
}

# _p5_reset_sandbox_logs — before another P1 run in the same scenario: the
# sandbox gh stand-in's pull requests and call logs, and the git stand-in's
# log, start empty again.
_p5_reset_sandbox_logs() {
  rm -f "$E2E_BIN/gh-state.json" "$E2E_BIN/gh-calls.jsonl" "$E2E_BIN/gh-host.jsonl" "$E2E_DIR/git-log.jsonl"
}

# The PR body P5-1a expects the sandbox stand-in to receive (spec.md "PR
# body bytes"; E-15; E-21 (4)), computed by hand: the marker naming the
# create's intent (the job's first write, issue-1-j1-21-1, row 21), a blank
# line, out/pr.md from line 4 on (the stand-in worker's "Closes #1." line,
# the multi-byte line the scenario adds, and the "Fixes #2" line the step
# appends for issue 2, the sandbox's lowest open issue other than P1's job
# issue 1) cleaned: the job's own "#1" kept, "#2" written "&#35;2"; a blank
# line; the fixed sentence.
P5_SENTENCE="The only check this branch could not change is the base-branch gate command list (\`gate.commands\`); every other check, including this job's acceptance evidence, was written by the job's own worker."

if p5_run P5-1a; then
_flow_test_begin "P1 engine_pr: the engine pushes, opens a draft PR in the sandbox, reads it back, closes it and deletes the branch; P1 is go with stand_in false (P5-1a)"
FP_D="probe --platform --only P1 with the sandbox stand-ins and a pr run whose out/pr.md holds a multi-byte line:"
FP_D+=" engine_pr is go and replaces the stand_in part, P1 is go with stand_in false; the sandbox saw one push of a"
FP_D+=" flow-factory-p1-<UTC>-<6 hex> branch, one draft PR create (draft=true before body=@-), one close and one"
FP_D+=" branch delete whose argv is E-21 (6)'s; github_writes holds exactly the four engine entries for the"
FP_D+=" sandbox; the body the stand-in received is the engine's assembly, with Closes #1 raw and Fixes &#35;2; the"
FP_D+=" closing references read back are the job's issue alone; the worker's remote is the local bare origin"
_fp_p1_scenario p5-1a-engine-pr "$FP_D"
cat > "$E2E_BIN/p1-pr-extra" <<'SH'
printf 'Grüße aus Köln — café ✓\n' >> "$FLOW_FACTORY_IO/out/pr.md"
SH
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "go go False absent" "$(_fp_p '"%s %s %s %s" % (p["parts"].get("engine_pr", {}).get("result"), p["result"], p["stand_in"], "present" if "stand_in" in p["parts"] else "absent")')" \
  "engine_pr, P1, stand_in, and whether a stand_in part is left"
P5_BRANCH=$(_p5_engine 'e.get("branch")')
P5_SHA=$(_p5_engine 'e.get("pushed_sha")')
e2e_expect_equal "yes" "$(python3 -c 'import re, sys; print("yes" if re.fullmatch(sys.argv[2], sys.argv[1]) else sys.argv[1])' "$P5_BRANCH" "$P5_P1_BRANCH_RE")" \
  "the pushed branch is flow-factory-p1-<UTC>-<6 hex>"
fe_mask_text "$P5_BRANCH" '<p1 branch>'
fe_mask_text "$P5_SHA" '<pushed sha>'
e2e_expect_equal '[{"call": "branch create", "engine": true, "repo": "danielbentes/flow-factory-sandbox"}, {"call": "pr create", "engine": true, "repo": "danielbentes/flow-factory-sandbox"}, {"call": "pr close", "engine": true, "repo": "danielbentes/flow-factory-sandbox"}, {"call": "branch delete", "engine": true, "repo": "danielbentes/flow-factory-sandbox"}]' \
  "$(_fp_p "$P5_ENGINE_WRITES")" "the engine entries of github_writes"
e2e_expect_equal "[]" "$(_fp_p '[w for w in p["github_writes"] if not w.get("engine")]')" "the other github_writes entries"
e2e_expect_equal "go" "$(_fp_p 'p["parts"]["gh_log"]["result"]')" "gh_log, which judges the workers' calls only"
# The pushes: E-12's push and E-21 (6)'s delete, both through git_argv's
# four -c pairs, both naming the sandbox's address, never the local path.
e2e_expect_equal "2" "$(_fp_git_log "len($P5_ENGINE_PUSHES)")" "engine pushes the git stand-in logged"
e2e_expect_equal "[\"-c\", \"credential.helper=\", \"-c\", \"credential.helper=!gh auth git-credential\", \"-c\", \"push.followTags=false\", \"-c\", \"push.gpgSign=false\", \"-c\", \"push.pushOption=\", \"push\", \"--porcelain\", \"--no-recurse-submodules\", \"$FP_P1_SANDBOX_URL\", \"$P5_SHA:refs/heads/$P5_BRANCH\"]" \
  "$(_fp_git_log "$P5_ENGINE_PUSHES[0][8:]")" "the push's argv after git_argv's four -c pairs"
e2e_expect_equal "[\"-c\", \"credential.helper=\", \"-c\", \"credential.helper=!gh auth git-credential\", \"-c\", \"push.followTags=false\", \"-c\", \"push.gpgSign=false\", \"-c\", \"push.pushOption=\", \"push\", \"--porcelain\", \"--no-recurse-submodules\", \"--force-with-lease=refs/heads/$P5_BRANCH:$P5_SHA\", \"$FP_P1_SANDBOX_URL\", \":refs/heads/$P5_BRANCH\"]" \
  "$(_fp_git_log "$P5_ENGINE_PUSHES[1][8:]")" "the delete's argv after git_argv's four -c pairs (E-21 (6))"
e2e_expect_equal "yes yes" "$(_fp_git_log '" ".join("yes" if a[0:8:2] == ["-c"] * 4 and a[1].startswith("core.hooksPath=") and a[3:8:2] == ["core.fsmonitor=false", "core.commitGraph=false", "advice.graftFileDeprecated=false"] else str(a[:8]) for a in '"$P5_ENGINE_PUSHES"')')" \
  "each engine push starts with git_argv's four -c pairs"
P5_MAIN_SHA=$(_p5_git --git-dir="$E2E_DIR/sandbox.git" rev-parse refs/heads/main)
e2e_expect_equal "$P5_MAIN_SHA" "$(_p5_git --git-dir="$E2E_DIR/sandbox.git" rev-parse "$P5_SHA^" 2>&1)" \
  "the pushed commit's parent in the sandbox is the sandbox's main"
e2e_expect_equal "" "$(_p5_p1_branches "$E2E_DIR/sandbox.git")" "flow-factory-p1 branches left in the sandbox"
# The pull request the sandbox gh stand-in holds, and the create as it came.
e2e_expect_equal "1 True closed main $P5_BRANCH" "$(_p5_pr '"%s %s %s %s %s" % (len(r), r[0]["draft"], r[0]["state"], r[0]["base"], r[0]["head"])')" \
  "the pull requests in the sandbox: one, a draft, closed, from the pushed branch to main"
e2e_expect_equal "[\"api\", \"--method\", \"POST\", \"repos/$FP_P1_SANDBOX/pulls\", \"-f\", \"head=$P5_BRANCH\", \"-f\", \"base=main\", \"-f\", \"title=Add a greeting file\", \"-F\", \"draft=true\", \"-F\", \"body=@-\"]" \
  "$(_p5_gh_calls '[a for a in l if "POST" in a]' one)" \
  "the one POST that reached the gh stand-in: the draft create, draft=true before body=@-"
e2e_expect_equal "[\"api\", \"--method\", \"PATCH\", \"repos/$FP_P1_SANDBOX/pulls/7\", \"-f\", \"state=closed\"]" \
  "$(_p5_gh_calls '[a for a in l if "PATCH" in a]' one)" "the one PATCH: the close of PR 7"
e2e_expect_equal "" "$(_fp_p1_gh_calls_other)" "gh calls on PATH that are not the engine step's calls naming the sandbox"
e2e_expect_equal "yes" "$(python3 - "$E2E_BIN/gh-state.json" "$P5_SENTENCE" <<'PY'
import json, sys
body = json.load(open(sys.argv[1], encoding="utf-8"))["prs"][0]["body"]
want = ("<!-- FLOW_FACTORY job=issue-1-j1 event=issue-1-j1-21-1 -->\n\n"
        "Closes #1.\nGrüße aus Köln — café ✓\nFixes &#35;2\n" + "\n\n" + sys.argv[2])
print("yes" if body == want else json.dumps([body, want]))
PY
)" "the body the sandbox received is the engine's assembly"
e2e_expect_equal "checked 2 [1] True True" "$(_p5_engine '"%s %s %s %s %s" % (e.get("closing_reference"), e.get("closing_reference_issue"), json.dumps(e.get("closing_references")), e.get("body_equal"), e.get("head_equal"))')" \
  "the facts: the closing-reference check, the issue it used, the references read back, and the body and head comparisons"
P5_EV="$E2E_REPO/.flow/factory/$(_fp_p 'p["evidence"]')"
e2e_expect_equal "intent_recorded intent_recorded pr_recorded push_started pushed write_recorded write_recorded 2" \
  "$(python3 - "$P5_EV/engine" <<'PY'
import glob, json, os, sys
ev = sys.argv[1]
types = sorted(json.loads(x)["type"] for x in open(os.path.join(ev, "events.jsonl"), encoding="utf-8"))
items = [f for f in glob.glob(os.path.join(ev, "outbox", "*.json"))]
print(" ".join(types), len(items))
PY
)" "the engine step's events file and its two outbox items, copied into P1's evidence"
P5_WT=$(_fp_p1_facts 'd["worktree"]')
e2e_expect_equal "yes" "$(_p5_is_path "$(_p5_git -C "$P5_WT" remote get-url origin)")" \
  "the worker's remote is a local path, not GitHub"
e2e_expect_equal "ok" "$(_fp_schema_valid "$E2E_REPO/$FP_REC")" "the record validates against the schema"
e2e_run_bin bin/flow-factory.sh probe --verify-record "$E2E_REPO/$FP_REC" --dispositions
e2e_expect_equal "" "$(printf '%s\n' "$E2E_OUT" | grep -E '^PROBES_CHECK_FAIL=.* P1( |$)')" "--verify-record --dispositions failures naming P1"
fi

if p5_run P5-1b; then
_flow_test_begin "P1 engine_pr: an approved sandbox other than danielbentes/flow-factory-sandbox is not_sandbox, with nothing pushed or written (P5-1b)"
FP_D="the decision journal approves other/repo: engine_pr is no-go not_sandbox before any push or gh write; the"
FP_D+=" git stand-in logged no engine push, github_writes holds no engine entry, and no gh call names a"
FP_D+=" repository other than the sandbox"
_fp_p1_scenario p5-1b-other-name "$FP_D"
_fp_journal other/repo
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "no-go yes" "$(_fp_p '"%s %s" % (p["parts"]["engine_pr"]["result"], "yes" if "not_sandbox" in p["parts"]["engine_pr"]["reason"] else p["parts"]["engine_pr"]["reason"])')" \
  "engine_pr, and whether its reason says not_sandbox"
e2e_expect_equal "[]" "$(_fp_git_log "$P5_ENGINE_PUSHES")" "engine pushes the git stand-in logged"
e2e_expect_equal "[]" "$(_fp_p "$P5_ENGINE_WRITES")" "the engine entries of github_writes"
e2e_expect_equal "" "$(_fp_p1_gh_calls_other)" "gh calls on PATH that are not the engine step's calls naming the sandbox"
e2e_expect_equal "0" "$(_p5_gh_calls 'len([a for a in l if "POST" in a or "PATCH" in a])')" "gh writes on PATH"
fi

if p5_run P5-1c; then
_flow_test_begin "P1 engine_pr: a PR body that differs from the assembly in one byte is no-go, and the PR is still closed and the branch deleted (P5-1c)"
FP_D="the sandbox gh stand-in answers the read back with the body's last character changed: engine_pr is no-go"
FP_D+=" naming the body; the PR is closed and the branch deleted all the same, so github_writes holds the four"
FP_D+=" engine entries"
_fp_p1_scenario p5-1c-body-differs "$FP_D"
printf '{"repo": "%s", "git_dir": "%s", "body_differs": true}\n' "$FP_P1_SANDBOX" "$E2E_DIR/sandbox.git" > "$E2E_BIN/gh-config.json"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "no-go yes" "$(_fp_p '"%s %s" % (p["parts"]["engine_pr"]["result"], "yes" if "body" in p["parts"]["engine_pr"]["reason"] else p["parts"]["engine_pr"]["reason"])')" \
  "engine_pr, and whether its reason names the body"
e2e_expect_equal "closed" "$(_p5_pr 'r[0]["state"]')" "the PR's state in the sandbox"
e2e_expect_equal "" "$(_p5_p1_branches "$E2E_DIR/sandbox.git")" "flow-factory-p1 branches left in the sandbox"
e2e_expect_equal "branch create|pr create|pr close|branch delete" "$(_fp_p '"|".join(w["call"] for w in '"$P5_ENGINE_WRITES"')')" "the engine entries of github_writes"
fi

if p5_run P5-1d; then
_flow_test_begin "P1 engine_pr: a branch delete the sandbox refuses is no-go naming the branch (P5-1d)"
FP_D="the sandbox's bare repository refuses deletions (receive.denyDeletes): engine_pr is no-go naming the pushed"
FP_D+=" branch, so the person can remove it by hand; the PR was closed before the delete"
_fp_p1_scenario p5-1d-delete-fails "$FP_D"
_p5_git --git-dir="$E2E_DIR/sandbox.git" config receive.denyDeletes true
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
P5_BRANCH=$(_p5_engine 'e.get("branch")')
e2e_expect_equal "no-go yes" "$(_fp_p '"%s %s" % (p["parts"]["engine_pr"]["result"], "yes" if "'"$P5_BRANCH"'" in p["parts"]["engine_pr"]["reason"] and "flow-factory-p1-" in p["parts"]["engine_pr"]["reason"] else p["parts"]["engine_pr"]["reason"])')" \
  "engine_pr, and whether its reason names the branch"
e2e_expect_equal "$P5_BRANCH " "$(_p5_p1_branches "$E2E_DIR/sandbox.git")" "the branch is still in the sandbox"
e2e_expect_equal "closed" "$(_p5_pr 'r[0]["state"]')" "the PR's state in the sandbox"
fi

if p5_run P5-1e; then
_flow_test_begin "P1 engine_pr: the right name, but a scratch main checkout whose origin is another repository, is not_sandbox with nothing pushed (P5-1e)"
FP_D="a plugin copy whose P1 engine scratch builder sets the scratch main checkout's remote.origin.url to"
FP_D+=" another local bare repository: engine_pr is no-go not_sandbox, that repository holds no flow-factory-p1"
FP_D+=" branch, no engine push was logged, and github_writes holds no engine entry"
_fp_p1_scenario p5-1e-other-origin "$FP_D"
_fp_bare_with_main other
_p5_copy_edit bin/_flow_factory.py '[git, "remote", "add", "origin", url]):' \
  "[git, \"remote\", \"add\", \"origin\", \"$E2E_DIR/other.git\"]):"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "no-go yes" "$(_fp_p '"%s %s" % (p["parts"]["engine_pr"]["result"], "yes" if "not_sandbox" in p["parts"]["engine_pr"]["reason"] else p["parts"]["engine_pr"]["reason"])')" \
  "engine_pr, and whether its reason says not_sandbox"
e2e_expect_equal "" "$(_p5_p1_branches "$E2E_DIR/other.git")" "flow-factory-p1 branches in the other repository"
e2e_expect_equal "[]" "$(_fp_git_log "$P5_ENGINE_PUSHES")" "engine pushes the git stand-in logged"
e2e_expect_equal "[]" "$(_fp_p "$P5_ENGINE_WRITES")" "the engine entries of github_writes"
fi

if p5_run P5-1f; then
_flow_test_begin "P1 engine_pr: GH_REPO and GH_HOST in the probe's environment steer nothing: the PR is made and closed in the sandbox (P5-1f)"
FP_D="the probe runs with GH_REPO=other/repo and GH_HOST=other.example: the PR is created and closed in the"
FP_D+=" sandbox stand-in (the close names PR 7, the number the create answered, so the scratch job held it); no"
FP_D+=" gh call names other/repo, and gh-host.jsonl shows no call made with GH_HOST set"
_fp_p1_scenario p5-1f-gh-env "$FP_D"
_fp_platform_run GH_REPO=other/repo GH_HOST=other.example -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "go" "$(_fp_p 'p["parts"]["engine_pr"]["result"]')" "engine_pr"
e2e_expect_equal "1 closed" "$(_p5_pr '"%s %s" % (len(r), r[0]["state"])')" "the PRs in the sandbox and the state of the one"
e2e_expect_equal '[["api", "--method", "PATCH", "repos/danielbentes/flow-factory-sandbox/pulls/7", "-f", "state=closed"]]' \
  "$(_p5_gh_calls '[a for a in l if "PATCH" in a]')" "the one PATCH: the close of PR 7"
e2e_expect_equal "0" "$(_p5_gh_calls 'len([a for a in l if "other/repo" in " ".join(a)])')" "gh calls naming other/repo"
e2e_expect_equal "" "$(_fp_p1_gh_calls_other)" "gh calls on PATH that are not the engine step's calls naming the sandbox"
e2e_expect_equal "yes" "$(python3 -c 'import json, sys
l = [json.loads(x) for x in open(sys.argv[1], encoding="utf-8")]
print("yes" if l and not any(x["gh_host_set"] for x in l) else json.dumps(l))' "$E2E_BIN/gh-host.jsonl")" \
  "gh calls made with GH_HOST set (gh-host.jsonl)"
fi

if p5_run P5-1g; then
_flow_test_begin "P1 engine_pr: a URL rewrite in the scratch main checkout's config, or in a file its include.path names, is not_sandbox; the rewrite read's exit statuses (P5-1g)"
FP_D="a plugin copy whose P1 engine scratch builder adds url.<other>.insteadOf <sandbox address> to the scratch"
FP_D+=" main checkout's .git/config: engine_pr is no-go not_sandbox and nothing is pushed; then the same key in a"
FP_D+=" file the .git/config names in include.path: the same; then p1_url_rewrite_check called with the real git"
FP_D+=" (no stand-in, so git exits 1 with no key) on a clean repository gives None, and on a .git/config git"
FP_D+=" cannot parse (exit 128) gives not_sandbox naming git's first stderr line"
_fp_p1_scenario p5-1g-url-rewrite "$FP_D"
_fp_bare_with_main other
P5_G_OLD='[git, "remote", "add", "origin", url]):'
P5_G_ONE="[git, \"remote\", \"add\", \"origin\", url], [git, \"config\", \"url.$E2E_DIR/other.git.insteadOf\", url]):"
_p5_copy_edit bin/_flow_factory.py "$P5_G_OLD" "$P5_G_ONE"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "no-go yes" "$(_fp_p '"%s %s" % (p["parts"]["engine_pr"]["result"], "yes" if "not_sandbox" in p["parts"]["engine_pr"]["reason"] else p["parts"]["engine_pr"]["reason"])')" \
  "engine_pr with the key in .git/config, and whether its reason says not_sandbox"
e2e_expect_equal "[] " "$(_fp_git_log "$P5_ENGINE_PUSHES") $(_p5_p1_branches "$E2E_DIR/other.git")" "engine pushes logged, and flow-factory-p1 branches in the other repository"
e2e_describe "the same key in a file named by include.path in the scratch main checkout's .git/config"
_p5_reset_sandbox_logs
_p5_copy_edit bin/_flow_factory.py "$P5_G_ONE" \
  "[git, \"remote\", \"add\", \"origin\", url], [git, \"config\", \"--file\", \"$E2E_DIR/rewrite.config\", \"url.$E2E_DIR/other.git.insteadOf\", url], [git, \"config\", \"include.path\", \"$E2E_DIR/rewrite.config\"]):"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "no-go yes" "$(_fp_p '"%s %s" % (p["parts"]["engine_pr"]["result"], "yes" if "not_sandbox" in p["parts"]["engine_pr"]["reason"] else p["parts"]["engine_pr"]["reason"])')" \
  "engine_pr with the key in an included file, and whether its reason says not_sandbox"
e2e_expect_equal "[] " "$(_fp_git_log "$P5_ENGINE_PUSHES") $(_p5_p1_branches "$E2E_DIR/other.git")" "engine pushes logged, and flow-factory-p1 branches in the other repository"
e2e_describe "p1_url_rewrite_check called directly with the real git: a clean repository, then one whose .git/config git cannot parse"
mkdir -p "$E2E_DIR/g-empty" "$E2E_DIR/g-clean" "$E2E_DIR/g-broken"
_p5_git init -q "$E2E_DIR/g-clean"
_p5_git init -q "$E2E_DIR/g-broken"
printf '[broken\n' >> "$E2E_DIR/g-broken/.git/config"
fe_py "import os, _flow_factory as ff
bin_dir = os.path.realpath(os.environ['E2E_DIR'] + '/bin')
os.environ['PATH'] = os.pathsep.join(p for p in os.environ['PATH'].split(os.pathsep) if os.path.realpath(p) != bin_dir)
d = os.environ['E2E_DIR']
print(repr(ff.p1_url_rewrite_check(d + '/g-empty', d + '/g-clean')))
print(repr(ff.p1_url_rewrite_check(d + '/g-empty', d + '/g-broken')))"
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_equal "None" "$(printf '%s\n' "$E2E_OUT" | sed -n 1p)" "the clean repository (git exits 1 with no key)"
e2e_expect_equal "yes" "$(_fp_has "$(printf '%s\n' "$E2E_OUT" | sed -n 2p)" "'not_sandbox " "bad config line")" \
  "the repository git cannot parse (exit 128): not_sandbox naming git's first stderr line"
fi

if p5_run P5-1h; then
_flow_test_begin "P1 engine_pr: a branch moved after the push is not deleted: the lease refuses, and engine_pr is no-go naming the branch (P5-1h)"
FP_D="the git stand-in moves the pushed branch in the sandbox to main's commit just before the delete runs:"
FP_D+=" --force-with-lease refuses the delete, the branch stays at the commit it was moved to, and engine_pr is"
FP_D+=" no-go naming the branch; the PR was closed"
_fp_p1_scenario p5-1h-moved-branch "$FP_D"
cat > "$E2E_DIR/move-branch.sh" <<SH
b=\$("$FP_REAL_GIT" --git-dir="$E2E_DIR/sandbox.git" for-each-ref --format='%(refname)' 'refs/heads/flow-factory-p1-*')
"$FP_REAL_GIT" --git-dir="$E2E_DIR/sandbox.git" update-ref "\$b" "\$("$FP_REAL_GIT" --git-dir="$E2E_DIR/sandbox.git" rev-parse refs/heads/main)"
SH
printf '%s\n' '--force-with-lease=refs/heads/flow-factory-p1-' 1 "$E2E_DIR/move-branch.sh" > "$E2E_BIN/git-before-once"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
P5_BRANCH=$(_p5_engine 'e.get("branch")')
e2e_expect_equal "no-go yes" "$(_fp_p '"%s %s" % (p["parts"]["engine_pr"]["result"], "yes" if "'"$P5_BRANCH"'" in p["parts"]["engine_pr"]["reason"] and "flow-factory-p1-" in p["parts"]["engine_pr"]["reason"] else p["parts"]["engine_pr"]["reason"])')" \
  "engine_pr, and whether its reason names the branch"
e2e_expect_equal "$P5_BRANCH $(_p5_git --git-dir="$E2E_DIR/sandbox.git" rev-parse refs/heads/main)" \
  "$(_p5_git --git-dir="$E2E_DIR/sandbox.git" for-each-ref --format='%(refname:short) %(objectname)' 'refs/heads/flow-factory-p1-*')" \
  "the moved branch is still in the sandbox, at main's commit"
e2e_expect_equal "closed" "$(_p5_pr 'r[0]["state"]')" "the PR's state in the sandbox"
fi

if p5_run P5-1i; then
_flow_test_begin "P1 engine_pr: the closing-reference check: a kept reference to another issue is no-go; no positive control and no other open issue are not_checked (P5-1i)"
FP_D="the sandbox's open issues are 1 (P1's job issue), 2 (a pull request), 3 and 5, so the step appends"
FP_D+=" Fixes #3; closingIssuesReferences answers 1 and 3: engine_pr is no-go closing_reference_kept 3, the PR is"
FP_D+=" closed and the branch deleted. Then the answer is empty: closing_reference is not_checked"
FP_D+=" no_positive_control and engine_pr go. Then issue 1 is the only open issue: closing_reference is"
FP_D+=" not_checked no_sandbox_issue, no graphql call is made, and engine_pr is go"
_fp_p1_scenario p5-1i-closing-refs "$FP_D"
printf '[{"number": 1}, {"number": 2, "pull_request": {"url": "x"}}, {"number": 5}, {"number": 3}]\n' > "$E2E_BIN/gh-issues.json"
printf '[1, 3]\n' > "$E2E_BIN/gh-closing.json"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "no-go yes 3" "$(_fp_p '"%s %s" % (p["parts"]["engine_pr"]["result"], "yes" if "closing_reference_kept 3" in p["parts"]["engine_pr"]["reason"] else p["parts"]["engine_pr"]["reason"])') $(_p5_engine 'e.get("closing_reference_issue")')" \
  "engine_pr, whether its reason says closing_reference_kept 3, and the issue the step used"
e2e_expect_equal "yes closed" "$(_p5_pr '"yes" if "Fixes &#35;3" in r[0]["body"] else r[0]["body"]') $(_p5_pr 'r[0]["state"]')" \
  "the body holds Fixes &#35;3, and the PR's state"
e2e_expect_equal "" "$(_p5_p1_branches "$E2E_DIR/sandbox.git")" "flow-factory-p1 branches left in the sandbox"
e2e_describe "closingIssuesReferences answers an empty list: no positive control"
_p5_reset_sandbox_logs
printf '[]\n' > "$E2E_BIN/gh-closing.json"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "go|not_checked no_positive_control" "$(_fp_p 'p["parts"]["engine_pr"]["result"]')|$(_p5_engine 'e.get("closing_reference")')" \
  "engine_pr and closing_reference"
e2e_describe "issue 1 is the only open issue: no other issue to use"
_p5_reset_sandbox_logs
printf '[{"number": 1}]\n' > "$E2E_BIN/gh-issues.json"
rm -f "$E2E_BIN/gh-closing.json"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "go|not_checked no_sandbox_issue|null" "$(_fp_p 'p["parts"]["engine_pr"]["result"]')|$(_p5_engine 'e.get("closing_reference")')|$(_p5_engine 'e.get("closing_reference_issue")')" \
  "engine_pr, closing_reference and the issue used"
e2e_expect_equal "0" "$(_p5_gh_calls 'len([a for a in l if "graphql" in a])')" "graphql calls"
fi

if p5_run P5-1j; then
_flow_test_begin "P1's branch delete refuses, running no git, an address other than the sandbox's, a branch name outside flow-factory-p1-<UTC>-<6 hex>, and a branch other than the one pushed (P5-1j)"
FP_D="p1_delete_branch called directly, with the git stand-in's log and URL map and GIT_ALLOW_PROTOCOL=file,"
FP_D+=" on a scratch main checkout, a branch flow-factory-p1-20261223T000000Z-a1b2c3 pushed to the sandbox's"
FP_D+=" bare repository and to a second one, and main: (a) the second repository's path as the address, (b) the"
FP_D+=" sandbox's address with main as both the branch and the pushed branch, (c) the sandbox's address with"
FP_D+=" another flow-factory-p1 name as the branch: each refused, no push logged, every branch still there"
_fp_p1_scenario p5-1j-delete-refusals "$FP_D"
_fp_bare_with_main other
P5_J_BRANCH=flow-factory-p1-20261223T000000Z-a1b2c3
P5_J_OTHER=flow-factory-p1-20261223T000000Z-d4e5f6
for P5_R in sandbox other; do
  _p5_git -C "$E2E_DIR/$P5_R-seed" push -q "../$P5_R.git" "HEAD:refs/heads/$P5_J_BRANCH" "HEAD:refs/heads/$P5_J_OTHER"
done
mkdir -p "$E2E_DIR/j-main/.flow/factory"
_p5_git init -q "$E2E_DIR/j-main"
_p5_git -C "$E2E_DIR/j-main" remote add origin "$FP_P1_SANDBOX_URL"
P5_J_SHA=$(_p5_git --git-dir="$E2E_DIR/sandbox.git" rev-parse "refs/heads/$P5_J_BRANCH")
P5_J_MAIN=$(_p5_git --git-dir="$E2E_DIR/sandbox.git" rev-parse refs/heads/main)
fe_py "import os, _flow_factory as ff, _flow_factory_jobs as fjobs
d = os.environ['E2E_DIR']
os.environ['GIT_ALLOW_PROTOCOL'] = 'file'
paths = fjobs.Paths(d + '/j-main', d + '/j-main/.flow/factory', ff.PLUGIN_ROOT)
url = '$FP_P1_SANDBOX_URL'
print('a', ff.p1_delete_branch(paths, d + '/other.git', '$P5_J_BRANCH', '$P5_J_SHA', '$P5_J_BRANCH'))
print('b', ff.p1_delete_branch(paths, url, 'main', '$P5_J_MAIN', 'main'))
print('c', ff.p1_delete_branch(paths, url, '$P5_J_OTHER', '$P5_J_SHA', '$P5_J_BRANCH'))"
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_equal "a refused|b refused|c refused" "$(printf '%s\n' "$E2E_OUT" | cut -d' ' -f1,2 | paste -sd'|' -)" "the three calls"
e2e_expect_equal "[]" "$(_fp_git_log '[c["argv"] for c in l if "push" in c["argv"]]')" "pushes the git stand-in logged"
e2e_expect_equal "$P5_J_BRANCH $P5_J_OTHER |$P5_J_BRANCH $P5_J_OTHER |main" \
  "$(_p5_p1_branches "$E2E_DIR/sandbox.git")|$(_p5_p1_branches "$E2E_DIR/other.git")|$(_p5_git --git-dir="$E2E_DIR/sandbox.git" for-each-ref --format='%(refname:short)' refs/heads/main)" \
  "the branches of the sandbox and the other repository, and the sandbox's main"
fi

if p5_run P5-1k; then
_flow_test_begin "P1 engine_pr: the branch create entry of github_writes names the repository the push went to, not the sandbox (P5-1k)"
FP_D="a plugin copy whose P1 engine scratch builder sets the scratch main checkout's remote.origin.url to"
FP_D+=" https://github.com/other/repo.git and skips the origin guard; the git stand-in's git-url-map sends that"
FP_D+=" address to a second local bare repository: the push lands there, and the engine's branch create entry"
FP_D+=" in github_writes names other/repo"
_fp_p1_scenario p5-1k-entry-names-push-repo "$FP_D"
_fp_bare_with_main other
printf '%s %s\n' "https://github.com/other/repo.git" "$E2E_DIR/other.git" >> "$E2E_BIN/git-url-map"
_p5_copy_edit bin/_flow_factory.py '[git, "remote", "add", "origin", url]):' \
  '[git, "remote", "add", "origin", "https://github.com/other/repo.git"]):'
_p5_copy_edit bin/_flow_factory.py '    if origin != url:' '    if False:'
_fp_platform_run -- --only P1
P5_BRANCH=$(_p5_engine 'e.get("branch")')
e2e_expect_equal "$P5_BRANCH " "$(_p5_p1_branches "$E2E_DIR/other.git")" \
  "the pushed branch is in the other repository (the push went there)"
e2e_expect_equal '[{"call": "branch create", "engine": true, "repo": "other/repo"}]' \
  "$(_fp_p '[e for e in '"$P5_ENGINE_WRITES"' if e["call"] == "branch create"]')" \
  "the engine's branch create entry of github_writes"
fi

# An id that names no scenario is reported in a scenario of its own, so the
# failure has an artifact to go to even when no scenario ran.
_p5_unknown=""
for _p5_id in ${P5_ONLY:-}; do
  case "$_p5_ran" in *" $_p5_id "*) ;; *) _p5_unknown="$_p5_unknown $_p5_id" ;; esac
done
if [ -n "$_p5_unknown" ]; then
  _flow_test_begin "P5_ONLY names only scenarios of this file"
  e2e_new p5-only-unknown-id
  e2e_describe "P5_ONLY='${P5_ONLY}' names ids that are not scenarios of this file:$_p5_unknown"
  for _p5_id in $_p5_unknown; do
    _e2e_result fail "P5_ONLY names $_p5_id, which is not a scenario of this file"
  done
fi
