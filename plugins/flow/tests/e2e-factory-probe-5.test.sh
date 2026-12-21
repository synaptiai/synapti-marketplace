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
