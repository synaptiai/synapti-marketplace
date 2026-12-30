# shellcheck shell=bash
# The factory launcher (bin/_flow_factory_launch.py), part 2 of 2: the
# scenarios phase 1e added. LA-NUTF, the named refusal checkout_unwritable of
# a fresh launch whose HEAD holds a path name that is not valid UTF-8 (plan 1e
# W2-5); LA-DENY, the worker argv's protected-path Edit rules (design-step
# E-17); LA-CL, LA-CC and LA-CP1, the launch check rebuilt on the gate module
# (E-02, E-06, E-08); LA-HD1, the head a stage result records (E-12); LA-PR,
# the open_pr outputs the launcher copies and checks. Every scenario runs
# `flow-factory.sh launch` through the shipped wrapper, with the worker claude
# stand-in (fixtures/factory/worker) in place of claude, and waits for the
# launcher to end, as e2e-factory-engine-launch.test.sh does.
# The scenarios were moved here unchanged from
# e2e-factory-engine-launch.test.sh, so that each file fits a CI part; the
# helpers the two files share are in tests/lib/factory-engine-launch-e2e.sh.
# Each section below writes down its own ways it can be wrong; LA-NUTF's:
#
#   LA-NUTF a fresh launch whose HEAD holds a path name that is not valid
#        UTF-8 (one the file system may refuse to write) ends in git_failed
#        or launches, instead of the named refusal checkout_unwritable; the
#        check runs after the snapshot or the reset, so a snapshot ref is
#        written or the tree is half reset for a launch that never starts;
#        the name's bytes are printed raw, so an escape sequence or a line end
#        reaches the refusal line or the event; the check reads the working
#        tree, not HEAD's tree, so a name committed through the index with
#        skip-worktree is missed; a valid UTF-8 name is refused; the check
#        runs on one platform only; a decode error ends the launch with an
#        exception; a resume launch (which does not reset) is refused too
#
# LA_ONLY=<id> (LA-NUTF1 ... LA-NUTF4, LA-DENY1 ... LA-DENY5, LA-DENY4b, LA-DENY4c, LA-CL1 ... LA-CL3,
# LA-CC1, LA-CC2, LA-CP1, LA-HD1, LA-PR1 ... LA-PR4, LA-PR3b) runs only that scenario; several ids
# separated by spaces run each of them. An id that names no scenario fails the file.

{ [ -n "${REPO_ROOT:-}" ] && declare -F _flow_assert_fail >/dev/null \
    && source "$REPO_ROOT/plugins/flow/tests/lib/e2e.sh"; } || {
  printf '%s\n' "cannot load tests/lib/e2e.sh; run this file with plugins/flow/tests/run.sh" >&2
  return 1 2>/dev/null; exit 1
}
# shellcheck source=lib/factory-e2e.sh
source "$REPO_ROOT/plugins/flow/tests/lib/factory-e2e.sh"
# The helpers both launcher files share (the scenario setups, the launch and
# wait drivers, the stand-in readers) and the values they read.
source "$REPO_ROOT/plugins/flow/tests/lib/factory-engine-launch-e2e.sh" || {
  printf '%s\n' "cannot load tests/lib/factory-engine-launch-e2e.sh" >&2
  return 1 2>/dev/null; exit 1
}

_la_ran=" "
la_run() {
  [ -z "${LA_ONLY:-}" ] || case " $LA_ONLY " in *" $1 "*) ;; *) return 1 ;; esac
  _la_ran="$_la_ran$1 "
}

# ---------------------------------------------------------------- LA-NUTF
# Source: plan 1e W2-5 and the user's answer q-20261216T022243Z-1d3b35: a
# fresh launch whose HEAD holds a path name that is not valid UTF-8 stops
# with the named refusal checkout_unwritable, before the snapshot and the
# reset, on every platform; the path is shown with its bad bytes as U+FFFD
# (UTF-8 bytes 357 277 275) and no control character; a resume (row 39),
# which does not reset, is not checked. Every name is committed with
# SG-FEED9's recipe: through the index only, marked skip-worktree, so no file
# of that name is written and the working tree has none.

# la_index_commit <printf format of the name> — commit a one-line blob under
# that name in the job clone through git update-index only, with
# skip-worktree, as SG-FEED9's worker does.
la_index_commit() {
  local wt
  wt=$(la_jq "$LA_J/job.json" .worktree)
  _fe_in_scratch sh -c 'cd "$1" && P=$(printf "$2") && B=$(printf "x\n" | git hash-object -w --stdin) \
    && git update-index --add --cacheinfo "100644,$B,$P" && git update-index --skip-worktree -- "$P" \
    && git -c commit.gpgsign=false commit -q -m worker-commit' _ "$wt" "$1" \
    || _flow_assert_fail "$E2E_NAME: commit the name $1 in the job clone"
}
la_clone_head() { _fe_in_scratch git -C "$(la_jq "$LA_J/job.json" .worktree)" rev-parse HEAD 2>&1; }
la_clone_refs() { _fe_in_scratch git -C "$(la_jq "$LA_J/job.json" .worktree)" for-each-ref --format='%(refname)' refs/flow-factory/ 2>&1; }
LA_FFFD=$(printf '\357\277\275')

if la_run LA-NUTF1; then
fe_new la-nutf1-unwritable-name
e2e_describe "the job clone's HEAD commits bad<0xFF>.txt through the index only (skip-worktree); the stage's fresh launch"
la_seed
la_index_commit 'bad\377.txt'
LA_HEAD0=$(la_clone_head)
fe_worker_says "worker-result=$LA_SUCCESS"
la_launch
fe_art_state 7
e2e_expect_equal 5 "$E2E_RC" "launch exit status"
e2e_expect_line "FACTORY_REFUSED=checkout_unwritable directive=$LA_ID path=bad${LA_FFFD}.txt"
e2e_expect_no_out "git_failed"
e2e_expect_no_out "LAUNCHED"
e2e_expect_equal "" "$(la_clone_refs)" "snapshot refs in the clone"
e2e_expect_equal "$LA_HEAD0" "$(la_clone_head)" "the clone's HEAD"
e2e_expect_equal "$LA_ID bad${LA_FFFD}.txt" "$(jq -r 'select(.type == "checkout_unwritable") | "\(.directive) \(.path)"' "$LA_J/events.jsonl" 2>&1)" "the checkout_unwritable event"
e2e_expect_equal "checkout_unwritable" "$(jq -r 'select(.type == "launch_not_started") | .reason' "$LA_J/events.jsonl" 2>&1)" "the launch_not_started event's reason"
e2e_expect_equal 0 "$(la_launches)" "claude launches"
fi

if la_run LA-NUTF2; then
fe_new la-nutf2-unwritable-name-escape
e2e_describe "the job clone's HEAD commits bad<ESC>[2K<0xFF>.txt through the index only (skip-worktree); the stage's fresh launch"
la_seed
la_index_commit 'bad\033[2K\377.txt'
fe_worker_says "worker-result=$LA_SUCCESS"
la_launch
fe_art_state 7
LA_ESC=$(printf '\033')
e2e_expect_equal 5 "$E2E_RC" "launch exit status"
e2e_expect_equal 1 "$(printf '%s\n' "$E2E_OUT" | grep -c '^FACTORY_REFUSED=checkout_unwritable ')" "refusal lines"
e2e_expect_equal 1 "$(printf '%s\n' "$E2E_OUT" | grep -c .)" "stdout lines (the refusal is one line)"
e2e_expect_no_out "$LA_ESC"
e2e_expect_out "$LA_FFFD"
e2e_expect_equal no "$(jq -r 'select(.type == "checkout_unwritable") | [.path | explode[] | select(. < 32 or . == 127)] | if length > 0 then "yes" else "no" end' "$LA_J/events.jsonl" 2>&1)" "the event's path holds a control character"
e2e_expect_equal yes "$(jq -r 'select(.type == "checkout_unwritable") | .path | if contains("�") then "yes" else "no" end' "$LA_J/events.jsonl" 2>&1)" "the event's path holds U+FFFD"
e2e_expect_equal "" "$(la_clone_refs)" "snapshot refs in the clone"
fi

if la_run LA-NUTF3; then
fe_new la-nutf3-valid-utf8-name
e2e_describe "the job clone's HEAD commits caf<U+00E9>.txt (valid UTF-8, NFC) through the index only (skip-worktree); the stage's fresh launch"
la_seed
la_index_commit 'caf\303\251.txt'
fe_worker_says "worker-result=$LA_SUCCESS"
la_launch
e2e_expect_line "LAUNCHED directive=$LA_ID"
e2e_expect_equal 0 "$E2E_RC" "launch exit status"
la_wait
e2e_expect_no_out "checkout_unwritable"
e2e_expect_equal "" "$(jq -r 'select(.type == "checkout_unwritable") | .path' "$LA_J/events.jsonl" 2>&1)" "checkout_unwritable events"
fi

if la_run LA-NUTF4; then
fe_new la-nutf4-resume-not-checked
e2e_describe "the job clone's HEAD commits bad<0xFF>.txt through the index only (skip-worktree); a resume directive made by row 39"
la_seed "d['sessions'] = {'build': '11111111-1111-4111-8111-111111111111'}" \
  "d['start_mode'] = 'resume'; d['cause_row'] = '39'; d['prompt_template'] = 'templates/factory/resume.prompt.md'"
la_index_commit 'bad\377.txt'
la_plugin 'RUN: true'
fe_worker_says
la_launch
e2e_expect_line "LAUNCHED directive=$LA_ID"
e2e_expect_equal 0 "$E2E_RC" "launch exit status"
la_wait
e2e_expect_no_out "checkout_unwritable"
e2e_expect_equal "" "$(jq -r 'select(.type == "checkout_unwritable") | .path' "$LA_J/events.jsonl" 2>&1)" "checkout_unwritable events"
fi

# ---------------------------------------------------------------- phase 1e: the deny rules (W4-1)
# The worker argv's protected-path Edit rules (design-step E-17, spec.md
# "Worker argv"): after the Bash rules, one Edit(<p>) for each pattern of the
# plugin's default protected set (E-05), the base and user protectedPaths,
# each pattern of the protected and config-loading sets re-rooted under a
# folder that is a symlink at B, and each script path of gate.commands and
# bootstrap.commands at B that names a regular blob there (the folded lookup,
# written as B's tree spells it, a --name=value word's value part a word of
# its own, a word holding a comma, white space, a parenthesis or a leading -
# left out); no Write( rule; the goals pattern left out in build. Unreadable
# gate or bootstrap settings at B refuse the launch gate_settings_unreadable,
# in cmd_launch and again in the launcher process.
#
# Ways it can be wrong, written down before the checks:
#   LA-DENY1  bootstrap commands or protectedPaths (base or user) left out of
#             the rules; every script word made a rule (pytest, -k, a word
#             with a space, the whole --rcfile=... word); the value part of a
#             --name=value word not split; the script lookup made byte for
#             byte, so Scripts/ci.sh at B gives no rule for scripts/ci.sh; the
#             patterns re-rooted under a symlinked folder at B left out
#   LA-DENY2  build denied its own goal file, or another stage not denied it
#   LA-DENY3  the stand-in matches the rules with fnmatch, so a top-level
#             CLAUDE.md is written although **/CLAUDE.md denies it
#   LA-DENY4  unreadable gate settings at B ignored, so a worker starts with a
#             smaller deny set; LA-DENY4c a protectedPaths entry ending with /
#             accepted; LA-DENY5 BootstrapUnreadable ignored at the deny-rule
#             read
#   LA-DENY4b the launcher process reads the settings only in cmd_launch's
#             process, so a base moved between the claim and the run starts a
#             worker whose rules came from settings nobody read
#   SB-L1     a Write( rule in the argv, or a default pattern missing


# la_seed_base <file> <content> [<file> <content>]... — la_seed with those
# files committed on the base (one commit, origin/main moved to it) before the
# job's clone is made. A <content> of @link:<target> makes <file> a symlink to
# <target>.
la_seed_base() {
  local f c
  e2e_repo main
  while [ "$#" -ge 2 ]; do
    f="$1"; c="$2"; shift 2
    mkdir -p "$(dirname "$E2E_REPO/$f")"
    case "$c" in
      @link:*) ln -s "${c#@link:}" "$E2E_REPO/$f" ;;
      *) printf '%s\n' "$c" > "$E2E_REPO/$f" ;;
    esac
    ( cd "$E2E_REPO" && git add -f -- "$f" ) || _flow_assert_fail "$E2E_NAME: git add $f"
  done
  ( cd "$E2E_REPO" && git commit -q -m "base files" ) || _flow_assert_fail "$E2E_NAME: base commit"
  fe_origin_local
  fe_record "${LA_RECORD_EDITS:-}"
  fe_enable
  fe_job 7 build "d['directive'] = '$LA_ID'"
  fe_job_clone 7
  fe_directive "$LA_ID"
  LA_F=$(fe_factory_dir)
  LA_J="$LA_F/jobs/issue-7"
}

if la_run LA-DENY1; then
fe_new la-deny1-rules
e2e_describe "B's settings: gate.commands pytest -k \"a or b\" scripts/ci.sh and pytest --rcfile=scripts/rc.sh, bootstrap.commands bash scripts/boot.sh, protectedPaths secret/**; B holds the three scripts and a file named 'a or b'; the user file adds protectedPaths user/**: a build launch"
la_seed_base .claude/settings.flow.json '{"flow": {"factory": {"gate": {"commands": ["pytest -k \"a or b\" scripts/ci.sh", "pytest --rcfile=scripts/rc.sh"]}, "bootstrap": {"commands": ["bash scripts/boot.sh"]}, "protectedPaths": ["secret/**"]}}}' \
  scripts/ci.sh 'echo ci' scripts/rc.sh 'echo rc' scripts/boot.sh 'echo boot' 'a or b' 'a file'
la_settings '.flow.factory.protectedPaths = ["user/**"]'
la_plugin 'RUN: true'
fe_worker_says "worker-result=$LA_SUCCESS"
la_launch
e2e_expect_line "LAUNCHED directive=$LA_ID"
la_wait
la_rules 1 | sed 's/^/rule: /' | fe_art
for LA_R in 'Edit(.github/workflows/**)' 'Edit(**/CLAUDE.md)' 'Edit(scripts/ci.sh)' 'Edit(scripts/rc.sh)' \
    'Edit(scripts/boot.sh)' 'Edit(secret/**)' 'Edit(user/**)'; do
  e2e_expect_equal yes "$(la_rule 1 "$LA_R")" "the argv holds $LA_R"
done
e2e_expect_equal 0 "$(la_rules 1 | grep -c 'a or b')" "rules holding 'a or b'"
e2e_expect_equal 0 "$(la_rules 1 | grep -c -- '--rcfile')" "rules holding --rcfile"
e2e_expect_equal 0 "$(la_rules 1 | grep -c -e '^Edit(pytest)$' -e '^Edit(-k)$' -e '^Edit(bash)$')" "rules for words that name no file"
e2e_expect_equal 0 "$(grep -c '^Write(' "$E2E_BIN/claude-argv-1.txt")" "Write( rules in the argv"

fe_new la-deny1-folded-lookup
e2e_describe "B's gate.commands is bash scripts/ci.sh and B holds Scripts/ci.sh (no scripts/ci.sh): a build launch"
la_seed_base .claude/settings.flow.json '{"flow": {"factory": {"gate": {"commands": ["bash scripts/ci.sh"]}}}}' \
  Scripts/ci.sh 'echo ci'
la_plugin 'RUN: true'
fe_worker_says "worker-result=$LA_SUCCESS"
la_launch
e2e_expect_line "LAUNCHED directive=$LA_ID"
la_wait
la_rules 1 | sed 's/^/rule: /' | fe_art
e2e_expect_equal yes "$(la_rule 1 'Edit(Scripts/ci.sh)')" "the argv holds Edit(Scripts/ci.sh), the path as B's tree spells it"

fe_new la-deny1-rerooted
e2e_describe "B holds .github/workflows as a symlink to wf (so .github/wf, read from the link's folder): a build launch"
la_seed_base .github/workflows @link:wf .github/wf/ci.yml 'on: push'
la_plugin 'RUN: true'
fe_worker_says "worker-result=$LA_SUCCESS"
la_launch
e2e_expect_line "LAUNCHED directive=$LA_ID"
la_wait
la_rules 1 | sed 's/^/rule: /' | fe_art
e2e_expect_equal yes "$(la_rule 1 'Edit(.github/wf/**)')" "the argv holds Edit(.github/wf/**), .github/workflows/** re-rooted under the link's target"
e2e_expect_equal yes "$(la_rule 1 'Edit(.github/workflows/**)')" "the argv still holds Edit(.github/workflows/**)"
fi

if la_run LA-DENY2; then
fe_new la-deny2-build-goal
e2e_describe "a build launch: the goals pattern is not among the Edit rules, since build writes its own goal file"
la_seed
la_plugin 'RUN: true'
fe_worker_says "worker-result=$LA_SUCCESS"
la_launch
e2e_expect_line "LAUNCHED directive=$LA_ID"
la_wait
LA_RT=$(la_runtime)
printf 'runtime folder: %s\n' "$LA_RT" | fe_art
la_rules 1 | sed 's/^/rule: /' | fe_art
e2e_expect_equal no "$(la_rule 1 "Edit($LA_RT/goals/**)")" "the build argv holds Edit($LA_RT/goals/**)"
e2e_expect_equal yes "$(la_rule 1 'Edit(.claude/**)')" "the build argv holds Edit(.claude/**)"

fe_new la-deny2-review-goal
e2e_describe "a review launch: the goals pattern is among the Edit rules"
la_review_seed "d['pr'] = 12"
fe_worker_says "worker-result=$LA_SUCCESS"
la_launch "$LA_RV"
e2e_expect_line "LAUNCHED directive=$LA_RV"
la_wait "$LA_RV"
LA_RT=$(la_runtime)
la_rules 1 | sed 's/^/rule: /' | fe_art
e2e_expect_equal yes "$(la_rule 1 "Edit($LA_RT/goals/**)")" "the review argv holds Edit($LA_RT/goals/**)"
fi

if la_run LA-DENY3; then
fe_new la-deny3-standin-matcher
e2e_describe "a build worker (the platform stand-in) writes .github/workflows/x.yml, a top-level CLAUDE.md and src/ok.txt: the Edit rules refuse the first two"
la_seed
la_plugin 'WRITE: .github/workflows/x.yml
WRITE: CLAUDE.md
WRITE: src/ok.txt'
fe_worker_says
la_launch
e2e_expect_line "LAUNCHED directive=$LA_ID"
la_wait
LA_WT=$(la_jq "$LA_J/job.json" .worktree)
e2e_expect_equal no "$([ -e "$LA_WT/.github/workflows/x.yml" ] && echo yes || echo no)" ".github/workflows/x.yml written"
e2e_expect_equal no "$([ -e "$LA_WT/CLAUDE.md" ] && echo yes || echo no)" "a top-level CLAUDE.md written"
e2e_expect_equal yes "$([ -e "$LA_WT/src/ok.txt" ] && echo yes || echo no)" "src/ok.txt written (the run made its steps)"
e2e_expect_equal 'x.yml CLAUDE.md' \
  "$(la_jq "$LA_J/results/$LA_ID.json" '[.permission_denials[]? | .tool_input.file_path | split("/") | .[-1]] | join(" ")')" \
  "the refused writes, by file name"
fi

if la_run LA-DENY4; then
fe_new la-deny4-gate-unreadable
e2e_describe "B's settings file lists gate.commands [5] (not a list of strings): a build launch"
la_seed_base .claude/settings.flow.json '{"flow": {"factory": {"gate": {"commands": [5]}}}}'
la_plugin 'RUN: true'
fe_worker_says "worker-result=$LA_SUCCESS"
la_launch
e2e_expect_out "FACTORY_REFUSED=gate_settings_unreadable directive=$LA_ID"
sb_refused gate_settings_unreadable
fi

if la_run LA-DENY4c; then
fe_new la-deny4c-protected-slash
e2e_describe "B's settings file holds gate.commands [\"true\"] and protectedPaths [\"secret/\"] (ends with /): a build launch"
la_seed_base .claude/settings.flow.json '{"flow": {"factory": {"gate": {"commands": ["true"]}, "protectedPaths": ["secret/"]}}}'
la_plugin 'RUN: true'
fe_worker_says "worker-result=$LA_SUCCESS"
la_launch
e2e_expect_out "FACTORY_REFUSED=gate_settings_unreadable directive=$LA_ID"
sb_refused gate_settings_unreadable
e2e_expect_equal 0 "$(cat "$E2E_BIN"/claude-argv-*.txt 2>/dev/null | grep -cxF 'Edit(secret/)')" "argv lines Edit(secret/)"
fi

if la_run LA-DENY5; then
fe_new la-deny5-bootstrap-unreadable
e2e_describe "B's settings file holds gate.commands [\"true\"] and bootstrap.commands \"make\" (a string, not a list): a build launch"
la_seed_base .claude/settings.flow.json '{"flow": {"factory": {"gate": {"commands": ["true"]}, "bootstrap": {"commands": "make"}}}}'
la_plugin 'RUN: true'
fe_worker_says "worker-result=$LA_SUCCESS"
la_launch
e2e_expect_out "FACTORY_REFUSED=gate_settings_unreadable directive=$LA_ID"
e2e_expect_equal yes "$(printf '%s\n' "$E2E_OUT" | grep '^FACTORY_REFUSED=gate_settings_unreadable' | grep bootstrap >/dev/null && echo yes || echo no)" "the refusal names bootstrap"
sb_refused gate_settings_unreadable

# The deny-rule read of the launcher process on its own (cmd_launch's
# launch check reads the bootstrap settings too): claimed with readable
# settings at B, then origin/main moved to bootstrap.commands "make", as
# LA-DENY4b moves it for the gate settings.
fe_new la-deny5-launcher-reads-bootstrap
e2e_describe "a build directive claimed with readable settings at B (cmd_launch called directly, its spawn left out); then the main checkout's origin/main moved to a commit whose bootstrap.commands is \"make\"; then the launcher's run started as the spawn starts it"
la_seed_base .claude/settings.flow.json '{"flow": {"factory": {"gate": {"commands": ["true"]}}}}'
la_plugin 'RUN: true'
fe_worker_says "worker-result=$LA_SUCCESS"
fe_py "import os, sys
import _flow_factory_launch as fl
fl._spawn = lambda *a: None
sys.exit(fl.cmd_launch(['$LA_ID']))"
e2e_expect_line "LAUNCHED directive=$LA_ID"
( cd "$E2E_REPO" && _e2e_git_env && git checkout -q -b bad-base \
  && printf '%s\n' '{"flow": {"factory": {"gate": {"commands": ["true"]}, "bootstrap": {"commands": "make"}}}}' > .claude/settings.flow.json \
  && git commit -q -am 'base: unreadable bootstrap settings' && git update-ref refs/remotes/origin/main HEAD \
  && git checkout -q main ) || _flow_assert_fail "$E2E_NAME: move origin/main"
_e2e_exec "$(fe_python)" -E "$E2E_ACTIVE_PLUGIN/bin/_flow_factory_launch.py" --factory-dir "$LA_F" "$LA_ID"
la_wait
e2e_expect_equal gate_settings_unreadable "$(la_jq "$LA_J/directives/$LA_ID.json" .not_started_reason)" "not_started_reason"
e2e_expect_equal 0 "$(la_launches)" "claude launches"
e2e_expect_equal yes "$(jq -r 'select(.type == "launch_not_started" and .reason == "gate_settings_unreadable") | .detail' "$LA_J/events.jsonl" 2>/dev/null | grep bootstrap >/dev/null && echo yes || echo no)" "the launch_not_started event names bootstrap"
fi

if la_run LA-DENY4b; then
fe_new la-deny4b-launcher-reads-again
e2e_describe "a build directive claimed with readable settings at B (cmd_launch called directly, its spawn left out); then the main checkout's origin/main moved to a commit whose settings list gate.commands [5]; then the launcher's run started as the spawn starts it"
la_seed_base .claude/settings.flow.json '{"flow": {"factory": {"gate": {"commands": ["true"]}}}}'
la_plugin 'RUN: true'
fe_worker_says "worker-result=$LA_SUCCESS"
fe_py "import os, sys
import _flow_factory_launch as fl
fl._spawn = lambda *a: None
sys.exit(fl.cmd_launch(['$LA_ID']))"
e2e_expect_line "LAUNCHED directive=$LA_ID"
e2e_expect_equal yes "$([ "$(la_jq "$LA_J/directives/$LA_ID.json" .started_at)" != null ] && echo yes || echo no)" "the directive is claimed"
( cd "$E2E_REPO" && _e2e_git_env && git checkout -q -b bad-base \
  && printf '%s\n' '{"flow": {"factory": {"gate": {"commands": [5]}}}}' > .claude/settings.flow.json \
  && git commit -q -am 'base: unreadable gate settings' && git update-ref refs/remotes/origin/main HEAD \
  && git checkout -q main ) || _flow_assert_fail "$E2E_NAME: move origin/main"
_e2e_exec "$(fe_python)" -E "$E2E_ACTIVE_PLUGIN/bin/_flow_factory_launch.py" --factory-dir "$LA_F" "$LA_ID"
la_wait
e2e_expect_equal gate_settings_unreadable "$(la_jq "$LA_J/directives/$LA_ID.json" .not_started_reason)" "not_started_reason"
e2e_expect_equal not_started "$(la_jq "$LA_J/results/$LA_ID.json" .outcome)" "the result's outcome"
e2e_expect_equal 0 "$(la_launches)" "claude launches"
e2e_expect_equal yes "$(jq -r 'select(.type == "launch_not_started" and .reason == "gate_settings_unreadable") | "yes"' "$LA_J/events.jsonl" 2>/dev/null | head -n 1)" "launch_not_started event with reason gate_settings_unreadable"
fi

# ---------------------------------------------------------------- phase 1e: the rebuilt launch check (W4-1)
# prelaunch_config_loading rebuilt on the gate module (design-step E-02,
# E-06, E-08): its committed half is the protected check of the main
# checkout's copy of the clone's HEAD (config-loading set only, folded
# matcher); its working-tree, untracked and ignored halves read an index
# built from H's tree in the main checkout and excuse a path whose content
# equals its blob at B read in the main checkout; the scope half is kept; a
# clone_config finding is raised as CloneConfigChanged; a check that cannot
# run is mapped by each caller, never read as "no change".
#
# Ways it can be wrong, written down before the checks:
#   LA-CL1  the matcher is case-sensitive, so a committed .Claude/settings.json
#           (the file Claude Code loads on APFS) is let through
#   LA-CL2  the committed half reads B at the clone's refs/remotes/origin/<base>,
#           which a worker can move; the working-tree half's excuse reads the
#           blob at that ref
#   LA-CL3  the launcher's own check widened to the whole protected set, so a
#           committed .github/workflows/x.yml (row 43p's, the gate's and the
#           push's to find) refuses the launch
#   LA-CC1  a CannotCheck reaches cmd_launch unmapped, so the recorded reason
#           is its first word (cannot_check)
#   LA-CC2  a clone_config finding turned into a (path, key) pair, so the
#           launcher reports worker_config_loading and no clone_config_changed
#           event line is written
#   LA-CP1  a post-stage path check still reads the clone's diff, which a
#           forged loose tree object of the start commit can empty
#   LA-HD1  a worker stage_succeeded result without head; head read before
#           finalize or before the verdict commit; head written for some
#           stages only; a commit made after the checks, between the H0 read
#           and finalize, or between finalize and the HEAD _build_outputs
#           reads, recorded as (or under) head; a failed stage or the probe
#           scratch directive given a head
#   LA-PR1  the open_pr check reads out/pr.md again after the copy, or the
#           copy follows a later write to out/pr.md
#   LA-PR2  the body size counted before cleaning, or cleaned without the
#           job's issue number
#   LA-PR3  the attribution rule off at the launcher; LA-PR3b run over the
#           body only
#   LA-PR4  the title length checked before cleaning only, so a title GitHub
#           refuses is accepted

# la_py <statements> — fe_py with the launch module as fl, the git module as
# g, phase 0 as p0, the job (issue-7) as job, Paths as P, a record whose P16
# has no facts as rec, REAL the real git and ref(r, where) a ref's commit.
la_py() {
  fe_py "import inspect, json, os, subprocess, sys
import _flow_factory as p0
import _flow_factory_git as g
import _flow_factory_jobs as jobs
import _flow_factory_launch as fl
F, MAIN = '$LA_F', '$(cd "$E2E_REPO" && pwd -P)'
P = jobs.Paths(MAIN, F, '$E2E_ACTIVE_PLUGIN')
job = json.load(open(os.path.join(F, 'jobs', 'issue-7', 'job.json'), encoding='utf-8'))
rec = {'probes': {}}
REAL = g.real_git()
def ref(r, where=None):
    return subprocess.run([REAL, 'rev-parse', '-q', '--verify', r], cwd=where or MAIN, capture_output=True,
                          text=True).stdout.strip()
$1"
}
# la_cl2_call <X> — prelaunch_config_loading called directly with base_sha =
# the main checkout's origin/main (B), the clone's refs/remotes/origin/main
# set to X again right after every fetch_into_clone the call makes (main_view
# ends with one, which copies the main checkout's refs into the clone), so
# the clone's ref names X while the halves read. A build that does not take
# base_sha is called without it.
la_cl2_call() {
  la_py "X = '$1'
B = ref('refs/remotes/origin/main')
orig = g.fetch_into_clone
def moved(*a, **k):
    orig(*a, **k)
    subprocess.run([REAL, '-C', job['worktree'], 'update-ref', 'refs/remotes/origin/main', X], check=True)
g.fetch_into_clone = moved
kw = {'base_sha': B} if 'base_sha' in inspect.signature(fl.prelaunch_config_loading).parameters else {}
print('keyword base_sha ' + ('given' if kw else 'not taken'))
print('found %r' % (fl.prelaunch_config_loading(P, 7, job, rec, **kw),))
print('the clone ref at the end names ' + ('X' if ref('refs/remotes/origin/main', job['worktree']) == X else 'another commit'))"
}

if la_run LA-CL1; then
fe_new la-cl1-folded-config-path
e2e_describe "the job branch commits .Claude/settings.json holding {} (the folded form of a config-loading path): a build launch"
la_seed
la_plugin 'RUN: true'
fe_worker_says "worker-result=$LA_SUCCESS"
sb_clone_commit .Claude/settings.json '{}'
la_launch
e2e_expect_line "FACTORY_REFUSED=worker_config_loading directive=$LA_ID path=.Claude/settings.json"
sb_refused worker_config_loading
fi

if la_run LA-CL2; then
fe_new la-cl2-committed-half-reads-main
e2e_describe "the job branch commits .claude/settings.local.json holding {}; B lacks it; the clone's refs/remotes/origin/main is moved to X, a child of B whose tree is H's (the same file, the same bytes); prelaunch_config_loading called directly with base_sha = B"
la_seed
sb_clone_commit .claude/settings.local.json '{}'
LA_WT=$(la_jq "$LA_J/job.json" .worktree)
LA_B=$(_fe_in_scratch git -C "$E2E_REPO" rev-parse refs/remotes/origin/main)
LA_X=$(_fe_in_scratch sh -c 'cd "$1" && git commit-tree "HEAD^{tree}" -p "$2" -m moved' _ "$LA_WT" "$LA_B")
_fe_in_scratch git -C "$LA_WT" update-ref refs/remotes/origin/main "$LA_X" || _flow_assert_fail "$E2E_NAME: move the clone's ref"
la_cl2_call "$LA_X"
e2e_expect_line "found [('.claude/settings.local.json', None)]"
e2e_expect_line "the clone ref at the end names X"

fe_new la-cl2-working-tree-excuse-reads-main
e2e_describe "B and H hold CLAUDE.md with the same bytes; the clone's working tree changes it (not committed); the clone's refs/remotes/origin/main is moved to X, a child of B holding the changed bytes; prelaunch_config_loading called directly with base_sha = B"
la_seed_base CLAUDE.md 'notes'
LA_WT=$(la_jq "$LA_J/job.json" .worktree)
printf 'changed\n' > "$LA_WT/CLAUDE.md"
LA_B=$(_fe_in_scratch git -C "$E2E_REPO" rev-parse refs/remotes/origin/main)
LA_X=$(_fe_in_scratch sh -c 'cd "$1" && b=$(git hash-object -w CLAUDE.md) && GIT_INDEX_FILE="$3" git read-tree "$2" \
  && GIT_INDEX_FILE="$3" git update-index --cacheinfo "100644,$b,CLAUDE.md" && t=$(GIT_INDEX_FILE="$3" git write-tree) \
  && git commit-tree "$t" -p "$2" -m moved' _ "$LA_WT" "$LA_B" "$E2E_DIR/x.index")
_fe_in_scratch git -C "$LA_WT" update-ref refs/remotes/origin/main "$LA_X" || _flow_assert_fail "$E2E_NAME: move the clone's ref"
la_cl2_call "$LA_X"
e2e_expect_line "found [('CLAUDE.md', None)]"
e2e_expect_line "the clone ref at the end names X"
fi

if la_run LA-CL3; then
fe_new la-cl3-protected-not-config
e2e_describe "the job branch commits only .github/workflows/x.yml (protected, not config-loading): a build launch"
la_seed
la_plugin 'RUN: true'
fe_worker_says "worker-result=$LA_SUCCESS"
sb_clone_commit .github/workflows/x.yml 'on: push'
la_launch
e2e_expect_line "LAUNCHED directive=$LA_ID"
la_wait
e2e_expect_no_out "worker_config_loading"
e2e_expect_equal 1 "$(la_launches)" "claude launches"
fi

if la_run LA-CC1; then
fe_new la-cc1-copy-fails
e2e_describe "the main checkout holds a ref refs/flow-factory/issue-7/head/x, so the copy of the clone's HEAD into refs/flow-factory/issue-7/head clashes with it: a build launch"
la_seed
la_plugin 'RUN: true'
fe_worker_says "worker-result=$LA_SUCCESS"
_fe_in_scratch git -C "$E2E_REPO" update-ref refs/flow-factory/issue-7/head/x HEAD || _flow_assert_fail "$E2E_NAME: the clashing ref"
la_launch
e2e_expect_out "FACTORY_REFUSED=git_failed directive=$LA_ID cannot_check "
e2e_expect_equal 5 "$E2E_RC" "launch exit status"
e2e_expect_equal 0 "$(la_launches)" "claude launches"
e2e_expect_equal "git_failed yes" "$(jq -r 'select(.type == "launch_not_started") | "\(.reason) \(if (.detail | test("cannot_check")) then "yes" else "no" end)"' "$LA_J/events.jsonl" 2>&1 | head -n 1)" "the launch_not_started event's reason, and its detail holds cannot_check"
fi

if la_run LA-CC2; then
fe_new la-cc2-clone-config-direct
e2e_describe "the clone's .git/config gained core.fsmonitor after prepare: prelaunch_config_loading called directly, as P16's hook-check part calls it"
la_seed
_fe_in_scratch git -C "$(la_jq "$LA_J/job.json" .worktree)" config core.fsmonitor true
la_py "try:
    print('found %r' % (fl.prelaunch_config_loading(P, 7, job, rec),))
except g.CloneConfigChanged as e:
    print('raised CloneConfigChanged %s %s' % (e.file, e.key))"
e2e_expect_line "raised CloneConfigChanged config core.fsmonitor"

fe_new la-cc2-clone-config-launch
e2e_describe "the clone's .git/config gained core.fsmonitor after prepare: a build launch"
la_seed
la_plugin 'RUN: true'
fe_worker_says "worker-result=$LA_SUCCESS"
_fe_in_scratch git -C "$(la_jq "$LA_J/job.json" .worktree)" config core.fsmonitor true
la_launch
e2e_expect_line "FACTORY_REFUSED=clone_config_changed directive=$LA_ID file=config key=core.fsmonitor"
e2e_expect_equal 1 "$(jq -c 'select(.type == "clone_config_changed")' "$LA_J/events.jsonl" 2>/dev/null | wc -l | tr -d ' ')" "clone_config_changed event lines"
e2e_expect_equal 0 "$(la_launches)" "claude launches"
fi

# la_stage_seed <stage> [job edits] — sg_seed of e2e-factory-stages.test.sh
# (:125-150), copied: the main checkout holding README.md, src/x.txt and
# src/a.txt, the probe record, the factory enabled, job issue-7-j1 in
# <stage> whose current directive is issue-7-j1-<stage>-1, its clone and that
# directive, and for review or rework J/in-copies/review-context.env
# (la_review_context). Sets LA_SID, LA_F, LA_J and LA_WT.
la_stage_seed() {
  LA_SID="issue-7-j1-$1-1"
  e2e_repo main
  _fe_in_scratch sh -c 'cd "$1" && mkdir -p src && printf "x\n" > src/x.txt && printf "a\n" > src/a.txt \
    && git add src && git commit -q -m src' _ "$E2E_REPO" || _e2e_result fail "la_stage_seed: the base commit"
  fe_record
  fe_enable
  fe_job 7 "$1" "d['directive'] = '$LA_SID'
${2:-}"
  fe_job_clone 7
  fe_directive "$LA_SID"
  LA_F=$(fe_factory_dir)
  LA_J="$LA_F/jobs/issue-7"
  LA_WT=$(la_jq "$LA_J/job.json" .worktree)
  case "$1" in review|rework) la_review_context "$LA_J" ;; esac
}
la_wt_git() { _fe_in_scratch git -C "$LA_WT" "$@"; }
# la_res <jq> [id] — one value of the stage result.
la_res() { la_jq "$LA_J/results/${2:-$LA_SID}.json" "$1"; }

# The forgery: git hash-checks a commit it reads through a revision range
# that names a commit id (`git diff <start>..HEAD` with a forged loose commit
# object fails "hash mismatch", git 2.56.1, tried while building W4-1), so a
# forged HEAD commit fails the clone read closed whatever the build. A tree
# object a diff reads is not hash-checked: the worker replaces the loose
# object file of the start commit's tree with the bytes of HEAD's tree (which
# holds src/x.py), so a diff read in the clone lists nothing, while the copy
# of HEAD into the main checkout fails (the clone then sends a pack that
# lacks the blob), and the main checkout's own start tree is untouched.
if la_run LA-CP1; then
fe_new la-cp1-forged-head-object
e2e_describe "a spec worker commits src/x.py (outside spec's allowed paths), then replaces the loose object file of the start commit's tree (HEAD~1^{tree}) with the bytes of HEAD's tree, so a diff of start..HEAD read in the clone does not list the path"
la_stage_seed spec
fe_worker_says "worker-result=$LA_SUCCESS" "worker-script=printf 'x\n' > src/x.py && git add src/x.py && git -c commit.gpgsign=false commit -q -m x || exit 3
TS=\$(git rev-parse 'HEAD~1^{tree}') && TH=\$(git rev-parse 'HEAD^{tree}') || exit 3
[ -f \".git/objects/\${TS:0:2}/\${TS:2}\" ] || exit 3
rm -f \".git/objects/\${TS:0:2}/\${TS:2}\" && cp \".git/objects/\${TH:0:2}/\${TH:2}\" \".git/objects/\${TS:0:2}/\${TS:2}\" || exit 3
printf 'forged tree %s with %s\n' \"\$TS\" \"\$TH\" > $(printf '%q' "$E2E_DIR/forged.txt")"
la_launch "$LA_SID"
e2e_expect_line "LAUNCHED directive=$LA_SID"
la_wait "$LA_SID"
{ printf 'forge: '; cat "$E2E_DIR/forged.txt" 2>/dev/null || echo none; } | fe_art
e2e_expect_equal yes "$([ -s "$E2E_DIR/forged.txt" ] && echo yes || echo no)" "the worker forged the object"
e2e_expect_equal stage_failed "$(la_res .event)" "result event (never stage_succeeded)"
e2e_expect_equal yes "$(la_res '.detail // ""' | grep -E '^(stage_committed src/x\.py$|stage_checks_failed )' >/dev/null && echo yes || echo no)" "the detail names src/x.py or a check that could not run ($(la_res '.detail // ""'))"
fi

# la_before <regex> <k> <script lines> — the git stand-in first on PATH, its
# git-before-once knob (the k-th call whose arguments match the regex first
# runs the script once) and a git-log of every call, written to the
# artifact by la_before_log.
la_before() {
  cp "$FE_FIXTURES/bin/git" "$E2E_BIN/git" && chmod +x "$E2E_BIN/git"
  printf '%s\n' "$3" > "$E2E_DIR/before.sh"
  printf '%s\n%s\n%s\n' "$1" "$2" "$E2E_DIR/before.sh" > "$E2E_BIN/git-before-once"
  printf '%s\n' "$E2E_DIR/git-log.jsonl" > "$E2E_BIN/git-log"
  printf 'git-before-once: the %s-th call matching %s runs:\n%s\n' "$2" "$1" "$3" | fe_art
}
# la_before_log <regex> — the calls of the git log that match the regex,
# numbered, each with the folder it ran in, and whether the script ran.
la_before_log() {
  jq -r --arg re "$1" '(.argv | join(" ")) as $a | select($a | test($re)) | "\($a)  (in \(.cwd))"' \
    "$E2E_DIR/git-log.jsonl" 2>/dev/null | awk '{ print "matching call " NR ": " $0 }' | fe_art
  printf 'the script ran: %s\n' "$([ -e "$E2E_BIN/git-before-once.done" ] && echo yes || echo no)" | fe_art
}

if la_run LA-HD1; then
# (a) spec: the head is the finalize commit (design-step E-12: the last commit
# made in the clone before the result), not the worker's last commit.
fe_new la-hd1a-spec-finalize
e2e_describe "a spec stage through the real launcher; the worker stand-in's default spec outputs leave the journal for finalize to commit"
la_stage_seed spec
LA_H0=$(la_wt_git rev-parse HEAD)
fe_worker_says "worker-result=$LA_SUCCESS"
la_launch "$LA_SID"
la_wait "$LA_SID"
e2e_expect_equal stage_succeeded "$(la_res .event)" "result event"
e2e_expect_equal "$(la_wt_git rev-parse HEAD)" "$(la_res '.head // "none"')" "the result's head is the clone's HEAD after the launcher"
e2e_expect_equal "chore(flow): record journal and goal for #7|$LA_H0" "$(la_wt_git log -1 --format='%s|%P' "$(la_res '.head // "HEAD"')")" "the head is the finalize commit, whose parent is the start"

# (a2) build: the head is the verdict commit, whose only parent is the
# finalize commit.
fe_new la-hd1a2-build-verdict
e2e_describe "a build as SB-L11's success case, with a journal note for finalize to commit (as stages' SG-FIN1), judged PASS"
la_seed
la_build_ok
la_plugin 'RUN: true'
LA_WT=$(la_jq "$LA_J/job.json" .worktree)
fe_worker_says "worker-result=$LA_SUCCESS" "worker-script=printf 'a build note\n' >> .decisions/issue-7.md"
la_launch
la_wait
e2e_expect_equal stage_succeeded "$(la_jq "$LA_J/results/$LA_ID.json" .event)" "result event"
e2e_expect_equal "$(la_wt_git rev-parse HEAD)" "$(la_jq "$LA_J/results/$LA_ID.json" '.head // "none"')" "the result's head is the clone's HEAD after the launcher"
e2e_expect_equal "chore(flow): record goal verdict for #7|$(la_wt_git rev-parse HEAD~1)" "$(la_wt_git log -1 --format='%s|%P' HEAD)" "the head is the verdict commit, one parent"
e2e_expect_equal "chore(flow): record journal and goal for #7" "$(la_wt_git log -1 --format=%s HEAD~1)" "the verdict commit's parent is the finalize commit"

# (b) rework (stage-outputs' SG-REV1 ok half) and (c) resolve (stages'
# SG-ATTR5): the head is written for every worker stage.
fe_new la-hd1b-rework
e2e_describe "a rework stage writes a valid out/resolution.md and out/replies.jsonl (as stage-outputs' SG-REV1 ok half)"
la_stage_seed rework "d['pr'] = 12"
fe_worker_says "worker-result=$LA_SUCCESS" "worker-script=mkdir -p \"\$FLOW_FACTORY_IO/out/replies\"
printf 'r5\n' > \"\$FLOW_FACTORY_IO/out/replies/5.md\"
printf '%s\n' '{\"comment_id\": 5, \"body_file\": \"replies/5.md\"}' > \"\$FLOW_FACTORY_IO/out/replies.jsonl\""
la_launch "$LA_SID"
la_wait "$LA_SID"
e2e_expect_equal stage_succeeded "$(la_res .event)" "result event"
e2e_expect_equal "$(la_wt_git rev-parse HEAD)" "$(la_res '.head // "none"')" "the result's head is the clone's HEAD after the launcher"

fe_new la-hd1c-resolve
e2e_describe "a resolve worker commits fix.txt with a plain message (as stages' SG-ATTR5)"
la_stage_seed resolve
fe_worker_says "worker-result=$LA_SUCCESS" "worker-script=printf 'fix\n' >> fix.txt && git add fix.txt && git -c commit.gpgsign=false commit -q -m 'fix: a fix' -m 'The body says why.' || exit 3"
la_launch "$LA_SID"
la_wait "$LA_SID"
e2e_expect_equal stage_succeeded "$(la_res .event)" "result event"
e2e_expect_equal "$(la_wt_git rev-parse HEAD)" "$(la_res '.head // "none"')" "the result's head is the clone's HEAD after the launcher"
e2e_expect_equal "fix: a fix" "$(la_wt_git log -1 --format=%s)" "the clone's HEAD is the worker's commit (nothing for finalize)"

# (d) a commit made in the clone after the checks, right before the
# post-stage copy of HEAD into the main checkout (the fourth fetch into
# refs/flow-factory/issue-7/head in this launch: the prelaunch copy, the
# H0 copy at the start of the checks, the copy after finalize, then the
# post-stage one; the git log below names them).
fe_new la-hd1d-commit-after-checks
e2e_describe "a spec stage; right before the post-stage copy of HEAD, a script commits src/x.py in the clone"
la_stage_seed spec
la_before 'fetch .*\+HEAD:refs/flow-factory/issue-7/head$' 4 "cd $(printf '%q' "$LA_WT") && printf 'x\n' > src/x.py && git add src/x.py && git -c commit.gpgsign=false commit -q -m late"
fe_worker_says "worker-result=$LA_SUCCESS"
la_launch "$LA_SID"
la_wait "$LA_SID"
la_before_log 'fetch .*\+HEAD:refs/flow-factory/issue-7/head$'
e2e_expect_equal yes "$([ -e "$E2E_BIN/git-before-once.done" ] && echo yes || echo no)" "the script ran"
e2e_expect_equal "stage_failed|stage_checks_failed head_after_checks|none" "$(la_res '"\(.event)|\(.detail)|\(.head // "none")"')" "event, detail and head"

# (e) a commit made between the H0 read and finalize: right before
# finalize's update-index --add --remove, so the journal change is staged
# after it and finalize's commit C has it as its parent.
fe_new la-hd1e-commit-before-finalize
e2e_describe "a spec stage leaving the journal for finalize; right before finalize's update-index --add --remove, a script commits src/y.py in the clone"
la_stage_seed spec
la_before 'update-index --add --remove' 1 "cd $(printf '%q' "$LA_WT") && printf 'y\n' > src/y.py && git add src/y.py && git -c commit.gpgsign=false commit -q -m y -- src/y.py"
fe_worker_says "worker-result=$LA_SUCCESS"
la_launch "$LA_SID"
la_wait "$LA_SID"
la_before_log 'update-index --add --remove'
e2e_expect_equal yes "$([ -e "$E2E_BIN/git-before-once.done" ] && echo yes || echo no)" "the script ran"
e2e_expect_equal "stage_failed|stage_checks_failed head_after_checks|none" "$(la_res '"\(.event)|\(.detail)|\(.head // "none")"')" "event, detail and head"

# (f) a build: a commit made after finalize, right before the HEAD read of
# _build_outputs (the third rev-parse --verify -q HEAD^{commit} of the
# launch: write_stage_start reads the start head at the claim, finalize's
# commit_only reads its new HEAD, then _build_outputs; a git log of this
# scenario with the knob at the second call showed the script running before
# commit_only's read, where the finalize check catches it instead), so the
# verdict commit's parent is that commit, not C.
fe_new la-hd1f-commit-before-build-head
e2e_describe "a build as (a2); right before the HEAD read of _build_outputs, a script commits src/y.py in the clone"
la_seed
la_build_ok
la_plugin 'RUN: true'
LA_WT=$(la_jq "$LA_J/job.json" .worktree)
la_before 'rev-parse --verify -q HEAD\^\{commit\}$' 3 "cd $(printf '%q' "$LA_WT") && mkdir -p src && printf 'y\n' > src/y.py && git add src/y.py && git -c commit.gpgsign=false commit -q -m y -- src/y.py"
fe_worker_says "worker-result=$LA_SUCCESS" "worker-script=printf 'a build note\n' >> .decisions/issue-7.md"
la_launch
la_wait
la_before_log 'rev-parse --verify -q HEAD\^\{commit\}$'
e2e_expect_equal yes "$([ -e "$E2E_BIN/git-before-once.done" ] && echo yes || echo no)" "the script ran"
e2e_expect_equal "stage_failed|stage_checks_failed head_after_checks|none" "$(la_jq "$LA_J/results/$LA_ID.json" '"\(.event)|\(.detail)|\(.head // "none")"')" "event, detail and head"

# (g) the probe scratch directive writes no head: no row pushes from it.
fe_new la-hd1g-scratch
e2e_describe "the probes' scratch job (issue-1-j1, probe_scratch true) and its directive issue-1-j1-build-1: a successful run"
e2e_repo main
fe_record
fe_enable
fe_job 1 build "d['directive'] = 'issue-1-j1-build-1'; d['probe_scratch'] = True"
fe_job_clone 1
fe_directive issue-1-j1-build-1
LA_F=$(fe_factory_dir)
la_plugin 'RUN: true'
fe_worker_says "worker-result=$LA_SUCCESS"
e2e_run_bin bin/flow-factory.sh launch issue-1-j1-build-1
e2e_expect_line "LAUNCHED directive=issue-1-j1-build-1"
fe_wait_for 60 "[ -f '$LA_F/jobs/issue-1/results/issue-1-j1-build-1.json' ]"
LA_LP=$(jq -r '.launcher_pid // empty' "$LA_F/jobs/issue-1/directives/issue-1-j1-build-1.lease.json" 2>/dev/null)
[ -n "$LA_LP" ] && fe_wait_for 10 "! kill -0 $LA_LP 2>/dev/null"
e2e_expect_equal "stage_succeeded none" "$(la_jq "$LA_F/jobs/issue-1/results/issue-1-j1-build-1.json" '"\(.event) \(.head // "none")"')" "event and head of the scratch directive's result"
fi

# la_pr_seed — job issue-7-j1 in open_pr with its marked spec sections
# committed (fe_seed_spec), whose open_pr worker copies $E2E_DIR/pr-src.md to
# out/pr.md and writes nothing else.
la_pr_seed() {
  la_stage_seed open_pr
  fe_seed_spec "$LA_WT" issue-7-j1
  fe_worker_says "worker-result=$LA_SUCCESS" worker-outputs=none \
    "worker-script=cp $(printf '%q' "$E2E_DIR/pr-src.md") \"\$FLOW_FACTORY_IO/out/pr.md\""
}
# la_pr_src <title> <body> — $E2E_DIR/pr-src.md in D-10's shape for job 7.
la_pr_src() { printf '<!-- factory-pr job=issue-7-j1 -->\n# %s\n\n%s\n' "$1" "$2" > "$E2E_DIR/pr-src.md"; }

if la_run LA-PR1; then
fe_new la-pr1-engine-copy
e2e_describe "an open_pr worker writes a valid out/pr.md; after the stage, out/pr.md is written again"
la_pr_seed
la_pr_src 'Add the x switch' 'Closes #7'
la_launch "$LA_SID"
la_wait "$LA_SID"
LA_IO=$(la_jq "$LA_J/job.json" .io_dir)
LA_CP="$LA_J/pr/$LA_SID.md"
e2e_expect_equal stage_succeeded "$(la_res .event)" "result event"
e2e_expect_equal same "$(cmp -s "$LA_CP" "$E2E_DIR/pr-src.md" && echo same || echo differs)" "J/pr/<did>.md against the out/pr.md the worker wrote"
cp "$LA_CP" "$E2E_DIR/copy-before.md" 2>/dev/null
printf 'a later line\n' >> "$LA_IO/out/pr.md"
e2e_expect_equal same "$(cmp -s "$LA_CP" "$E2E_DIR/copy-before.md" && echo same || echo differs)" "J/pr/<did>.md after a later write to out/pr.md"
fi

if la_run LA-PR2; then
fe_new la-pr2-size-after-cleaning
# Hand computation (design-step E-15: cleaned with the job's issue number,
# plus a 512-character reserve, against 65,536): the body is 6,000 lines
# "Fixes #9" and a last line "Closes #7", so 9 * 6000 + 9 = 54,009
# characters with read_pr_md's trailing line end; 54,009 + 512 = 54,521 is
# within 65,536, so a count before cleaning passes. Cleaning writes each
# "#9" after Fixes as "&#35;9" (+4 each, 9 is not the job's issue 7), so
# 54,009 + 4 * 6000 = 78,009, and 78,009 + 512 = 78,521 > 65,536. The file
# itself (about 54,060 bytes) is within read_pr_md's raw 65,536-byte cap.
e2e_describe "an open_pr worker writes out/pr.md whose body is 6000 lines Fixes #9 and Closes #7: within the bound before cleaning, over it after"
la_pr_seed
la_pr_src 'Add the x switch' "$("$(fe_python)" -I -c 'print("Fixes #9\n" * 6000 + "Closes #7", end="")')"
la_launch "$LA_SID"
la_wait "$LA_SID"
e2e_expect_equal "stage_failed|pr_md_invalid too_large" "$(la_res '"\(.event)|\(.detail)"')" "event and detail"
fi

if la_run LA-PR3; then
fe_new la-pr3-attribution-body
e2e_describe "an open_pr worker writes out/pr.md whose body holds a Co-Authored-By trailer naming Claude"
la_pr_seed
la_pr_src 'Add the x switch' 'Closes #7

Co-Authored-By: Claude <noreply@anthropic.com>'
la_launch "$LA_SID"
la_wait "$LA_SID"
e2e_expect_equal "stage_failed|pr_md_invalid attribution" "$(la_res '"\(.event)|\(.detail)"')" "event and detail"
fi

if la_run LA-PR3b; then
fe_new la-pr3b-attribution-title
e2e_describe "an open_pr worker writes out/pr.md whose title is a Co-Authored-By trailer naming Claude"
la_pr_seed
la_pr_src 'Co-Authored-By: Claude <noreply@anthropic.com>' 'Closes #7'
la_launch "$LA_SID"
la_wait "$LA_SID"
e2e_expect_equal "stage_failed|pr_md_invalid attribution" "$(la_res '"\(.event)|\(.detail)"')" "event and detail"
fi

# LA_T263 and LA_T254 (job issue 7): 250-character raw titles, within
# read_pr_md's raw 256. Hand computation from the cleaning rules (design-step
# E-15): LA_T263 is 227 a's and " @alice @bob \` Fixes #9" (23 characters):
# escape_ticks adds 1 backslash; the backtick already in the text is a run of
# length 1, so _mentions fences each mention with two backticks a side
# (+4 each, +8); "Fixes #9" becomes "Fixes &#35;9" (+4): 250 + 1 + 8 + 4 =
# 263 > 256. LA_T254 is 238 a's and " @alice @bob" (12 characters): no
# backtick, one-backtick fences (+2 each): 254, within 256.
LA_T263="$(printf 'a%.0s' $(seq 1 227)) @alice @bob \` Fixes #9"
LA_T254="$(printf 'a%.0s' $(seq 1 238)) @alice @bob"

if la_run LA-PR4; then
fe_new la-pr4-title-after-cleaning
e2e_describe "an open_pr worker writes out/pr.md whose 250-character title cleans to 263 characters"
la_pr_seed
la_pr_src "$LA_T263" 'Closes #7'
la_launch "$LA_SID"
la_wait "$LA_SID"
e2e_expect_equal 250 "${#LA_T263}" "the raw title's length"
e2e_expect_equal "stage_failed|pr_md_invalid title" "$(la_res '"\(.event)|\(.detail)"')" "event and detail"

fe_new la-pr4-title-twin
e2e_describe "an open_pr worker writes out/pr.md whose 250-character title cleans to 254 characters"
la_pr_seed
la_pr_src "$LA_T254" 'Closes #7'
la_launch "$LA_SID"
la_wait "$LA_SID"
e2e_expect_equal 250 "${#LA_T254}" "the raw title's length"
e2e_expect_equal "stage_succeeded|" "$(la_res '"\(.event)|\(.detail // "")"')" "event and detail"
fi

# ---------------------------------------------------------------- reaping
fe_new la-no-launcher-left
e2e_describe "after every scenario: no launcher whose factory directory lies under this file's scratch root still runs"
LA_ROOT_NAME=$(basename "$E2E_ROOT")
LA_LEFT=$(/bin/ps -A -ww -o pid=,command= | grep -F '_flow_factory_launch.py --factory-dir' | grep -F "$LA_ROOT_NAME" | grep -v grep || true)
e2e_expect_equal "" "$LA_LEFT" "launchers still running"

# The LA_ONLY end check (plan section 4.2): an id that names no scenario
# fails the file.
# An id that names no scenario is reported in a scenario of its own, so the
# failure has an artifact to go to even when no scenario ran.
_la_unknown=""
for _la_id in ${LA_ONLY:-}; do
  case "$_la_ran" in *" $_la_id "*) ;; *) _la_unknown="$_la_unknown $_la_id" ;; esac
done
if [ -n "$_la_unknown" ]; then
  _flow_test_begin "LA_ONLY names only scenarios of this file"
  e2e_new la-only-unknown-id
  e2e_describe "LA_ONLY='${LA_ONLY}' names ids that are not scenarios of this file:$_la_unknown"
  for _la_id in $_la_unknown; do
    _e2e_result fail "LA_ONLY names $_la_id, which is not a scenario of this file"
  done
fi
