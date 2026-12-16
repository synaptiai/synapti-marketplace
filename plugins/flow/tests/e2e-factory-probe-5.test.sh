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
