# shellcheck shell=bash
# End-to-end: the risk check of /flow:start Phase 1 (issue #327).
# RISK_CHECK_BLOCK from commands/start.md runs in a scratch repository, the
# way Claude Code runs it, on the files a change will modify, and says whether
# the change touches a risky area: a path matching the repository's declared
# design.riskAreas, or a fix hotspot, a file that at least
# design.hotspotFixCommits of the last 200 commits fixed. A risky change gets
# the design step before it is planned (references/design-step.md).
#
# The scratch repository's history, written below, is the source of every
# expected value: src/billing.sh has three fix commits (one a `fix(scope):`,
# one git's own `Revert "..."`, one written `Fix:`) and one `fixture:` commit,
# which is not a fix; src/ui.sh one feat; config/prod/app.yml none.
#
# Ways it can be wrong, written down before the scenarios:
#   K1 a file matching a declared risk area, or a hotspot, is reported normal
#   K2 a commit is counted as a fix by a substring (`fixture:`) or missed for
#      its letter case or git's Revert subject
#   K3 the threshold is off by one, or 0 does not turn the hotspot signal off
#   K4 a check that could not run (no files list, an empty one, not a git
#      repository) reports RISK=normal, which reads as "nothing risky"
#   K5 a risk-area pattern matches only one directory level, so a file deeper
#      below the declared directory is missed
#   K6 a setting of the wrong type stops the check instead of falling back
#   K7 a path written as an agent writes it (absolute, a markdown bullet, in
#      backticks, with :line) matches nothing and reads as not risky
#   K8 in a shallow clone the boundary commit, whose file list is the whole
#      tree, counts as a fix to every file
#   K9 a path with a non-ASCII name never matches git's quoted output
#   K10 a CODEOWNERS-style pattern (lib/, /src/x, **/) silently matches nothing
#   K11 --settings-ref is read but not passed to every settings read, so the
#      working tree's settings decide instead of the ref's (design-step D-17)
#   K12 a --settings-ref that does not resolve, or a settings read at the ref
#      that exits 3, reads as empty settings (no risk areas, threshold 3) and
#      reports RISK=normal instead of STATE=unavailable and RISK=unknown
#   K13 under --settings-ref, a settings read that fails with any other
#      non-zero exit (2: the file at the ref is not a regular file, read-tree
#      refused the commit, the file is unreadable) falls back to the default
#      with a WARN, or only one of the two reads checks its exit, so the check
#      reports a risk from settings it could not read
#
# One artifact per scenario goes to $FLOW_E2E_ARTIFACT_DIR.
# FLOW_E2E_SCENARIOS=a,b runs only the named scenarios.

# Only tests/run.sh runs this file: it sets REPO_ROOT and loads assert.sh. Run
# any other way, the file stops here with a non-zero exit, because `return`
# alone does not stop a script that is executed rather than sourced, and the
# scenarios below would then run git in the current directory.
{ [ -n "${REPO_ROOT:-}" ] && declare -F _flow_assert_fail >/dev/null \
    && source "$REPO_ROOT/plugins/flow/tests/lib/e2e.sh"; } || {
  printf '%s\n' "cannot load tests/lib/e2e.sh; run this file with plugins/flow/tests/run.sh" >&2
  return 1 2>/dev/null; exit 1
}

_want() {
  case ",${FLOW_E2E_SCENARIOS:-}," in
    ",,") return 0 ;;
    *",$1,"*) return 0 ;;
  esac
  return 1
}

# _rk_setup <scenario> <purpose> — the scratch repository with the history
# described in the header.
_rk_setup() {
  e2e_new "$1"
  e2e_describe "$2"
  e2e_repo feature/issue-327-x
  (
    _e2e_git_env
    cd "$E2E_REPO" || exit 1
    mkdir -p src config/prod
    _c() { printf '%s\n' "$2" >> "$1"; git add "$1"; git commit -q -m "$3"; }
    _c src/billing.sh one 'feat(billing): charge the card'
    _c src/billing.sh two 'fix(billing): round half up, not down'
    _c src/ui.sh one 'feat(ui): show the total'
    _c src/billing.sh three 'Revert "feat(billing): retry a declined card"'
    _c src/billing.sh five 'fixture: add a sample cart'
    _c src/billing.sh four 'Fix: refund twice'
    _c config/prod/app.yml one 'chore: production settings'
  ) || _flow_assert_fail "$1: could not write the history"
  printf '%s\n' src/billing.sh ./src/ui.sh '' config/prod/app.yml > "$E2E_DIR/files"
  printf 'files list: %s\n' "$(tr '\n' ';' < "$E2E_DIR/files")" | _e2e_art
}

_rk_repo_settings() {
  mkdir -p "$E2E_REPO/.claude"
  printf '%s\n' "$1" > "$E2E_REPO/.claude/settings.flow.json"
  printf 'repository settings: %s\n' "$1" | _e2e_art
}

_rk_run() { e2e_run_block "$@" commands/start.md RISK_CHECK_BLOCK; }

if _want risk-high; then
  _flow_test_begin "risk-high"
  _rk_setup risk-high "a declared risk area (config/*) and a fix hotspot (src/billing.sh, three fixes): RISK=high naming both files and why; the fixture: commit on src/billing.sh is not counted; src/ui.sh, with one feat, is not risky (K1, K2, K5)"
  _rk_repo_settings '{"design":{"riskAreas":["config/*"]}}'
  _rk_run RISK_FILES="$E2E_DIR/files"
  e2e_expect_equal 0 "$E2E_RC" "exit status"
  e2e_expect_line "### Risk check"
  e2e_expect_line "STATE=ok"
  e2e_expect_line "RISK=high"
  e2e_expect_line "FILES_CHECKED=3"
  e2e_expect_line "HOTSPOT_WINDOW=8"
  e2e_expect_line "RISK_FILE=src/billing.sh|3 fix commits among the last 8 commits"
  e2e_expect_line "RISK_FILE=config/prod/app.yml|risk area config/*"
  e2e_expect_no_out "RISK_FILE=src/ui.sh"
  e2e_expect_clean_edges
fi

if _want risk-normal; then
  _flow_test_begin "risk-normal"
  _rk_setup risk-normal "no declared risk areas and the hotspot threshold at 4: no file is risky, RISK=normal and no RISK_FILE line (K1, K3)"
  _rk_repo_settings '{"design":{"hotspotFixCommits":4}}'
  _rk_run RISK_FILES="$E2E_DIR/files"
  e2e_expect_equal 0 "$E2E_RC" "exit status"
  e2e_expect_line "RISK=normal"
  e2e_expect_no_out "RISK_FILE="
  e2e_expect_clean_edges
fi

if _want hotspot-off; then
  _flow_test_begin "hotspot-off"
  _rk_setup hotspot-off "design.hotspotFixCommits 0 turns the hotspot signal off: src/billing.sh is not risky and no history is read; the plugin default (3) makes it risky again (K3)"
  _rk_repo_settings '{"design":{"hotspotFixCommits":0}}'
  _rk_run RISK_FILES="$E2E_DIR/files"
  e2e_expect_line "RISK=normal"
  e2e_expect_line "HOTSPOT_WINDOW=0"
  rm -f "$E2E_REPO/.claude/settings.flow.json"
  _rk_run RISK_FILES="$E2E_DIR/files"
  e2e_expect_line "RISK=high"
  e2e_expect_line "RISK_FILE=src/billing.sh|3 fix commits among the last 8 commits"
  e2e_expect_clean_edges
fi

if _want not-run; then
  _flow_test_begin "not-run"
  _rk_setup not-run "a check that could not run says so and reports RISK=unknown, never normal: no RISK_FILES, an empty files list, and git finding no repository (K4)"
  _rk_run
  e2e_expect_equal 0 "$E2E_RC" "exit status with no RISK_FILES"
  e2e_expect_line "STATE=unavailable"
  e2e_expect_line "RISK=unknown"
  : > "$E2E_DIR/empty"
  _rk_run RISK_FILES="$E2E_DIR/empty"
  e2e_expect_line "STATE=unavailable"
  e2e_expect_line "RISK=unknown"
  e2e_expect_out "REASON=the files list is empty"
  # GIT_DIR naming no repository makes git find none, as in a plain directory.
  _rk_run RISK_FILES="$E2E_DIR/files" GIT_DIR="$E2E_DIR/no-such-repo"
  e2e_expect_line "RISK=unknown"
  e2e_expect_out "REASON=not inside a git work tree"
  e2e_expect_clean_edges
fi

if _want bad-settings; then
  _flow_test_begin "bad-settings"
  _rk_setup bad-settings "design.riskAreas that is not a list, and a hotspotFixCommits that is not a number: each is named in a WARN and its default used, and the check still runs (K6)"
  _rk_repo_settings '{"design":{"riskAreas":"config/*","hotspotFixCommits":"three"}}'
  _rk_run RISK_FILES="$E2E_DIR/files"
  e2e_expect_equal 0 "$E2E_RC" "exit status"
  e2e_expect_err "WARN: design.riskAreas is not a list of strings"
  e2e_expect_err "WARN: design.hotspotFixCommits is not a whole number; 3 is used"
  e2e_expect_line "RISK=high"
  e2e_expect_line "RISK_FILE=src/billing.sh|3 fix commits among the last 8 commits"
  e2e_expect_no_out "RISK_FILE=config/prod/app.yml"
  e2e_expect_clean_edges
fi

if _want agent-paths; then
  _flow_test_begin "agent-paths"
  _rk_setup agent-paths "the files list as an agent may write it: an absolute path, a markdown bullet in backticks, and a path with :line; each is read as the repository-relative path, so src/billing.sh is still the hotspot, and a path nothing names is counted as untracked (K7)"
  printf '%s\n' "$E2E_REPO/src/billing.sh" '- `src/ui.sh`' 'config/prod/app.yml:3' 'src/new-module.sh' > "$E2E_DIR/files"
  _rk_repo_settings '{"design":{"riskAreas":["config/*"]}}'
  _rk_run RISK_FILES="$E2E_DIR/files"
  e2e_expect_line "RISK=high"
  e2e_expect_line "FILES_CHECKED=4"
  e2e_expect_line "RISK_FILE=src/billing.sh|3 fix commits among the last 8 commits"
  e2e_expect_line "RISK_FILE=config/prod/app.yml|risk area config/*"
  e2e_expect_line "UNTRACKED=1"
  e2e_expect_line "HISTORY=HEAD"
  e2e_expect_clean_edges
fi

if _want shallow-boundary; then
  _flow_test_begin "shallow-boundary"
  _rk_setup shallow-boundary "a clone 4 commits deep whose boundary commit is the Revert fix: that commit's file list is the whole tree, so it is not counted; with the threshold at 1 src/billing.sh is a hotspot from its one fix inside the window (Fix:), src/ui.sh is not, and SHALLOW=1 says the window is short (K8)"
  ( _e2e_git_env; cd "$E2E_DIR" && git clone -q --depth 4 "file://$E2E_REPO" shallow ) || _flow_assert_fail "shallow-boundary: clone"
  E2E_REPO="$E2E_DIR/shallow"
  _rk_repo_settings '{"design":{"hotspotFixCommits":1}}'
  _rk_run RISK_FILES="$E2E_DIR/files"
  e2e_expect_line "SHALLOW=1"
  e2e_expect_line "RISK_FILE=src/billing.sh|1 fix commits among the last 4 commits"
  e2e_expect_no_out "RISK_FILE=src/ui.sh"
  e2e_expect_clean_edges
fi

if _want non-ascii; then
  _flow_test_begin "non-ascii"
  _rk_setup non-ascii "three fix commits on src/café.sh make it a hotspot: git prints the name unquoted for the check (K9)"
  (
    _e2e_git_env
    cd "$E2E_REPO" || exit 1
    for n in 1 2 3; do printf '%s\n' "$n" >> "src/café.sh"; git add "src/café.sh"; git commit -q -m "fix: café $n"; done
  ) || _flow_assert_fail "non-ascii: commits"
  printf '%s\n' "src/café.sh" > "$E2E_DIR/files"
  _rk_run RISK_FILES="$E2E_DIR/files"
  e2e_expect_line "RISK=high"
  e2e_expect_line "RISK_FILE=src/café.sh|3 fix commits among the last 11 commits"
  e2e_expect_clean_edges
fi

if _want pattern-styles; then
  _flow_test_begin "pattern-styles"
  _rk_setup pattern-styles "CODEOWNERS-style patterns match as their writer means: config/ (a directory) and /src/** (root-anchored, **); src/billing.sh then has two reasons, joined with '; ' (K10)"
  _rk_repo_settings '{"design":{"riskAreas":["config/","/src/**"]}}'
  _rk_run RISK_FILES="$E2E_DIR/files"
  e2e_expect_line "RISK_FILE=config/prod/app.yml|risk area config/"
  e2e_expect_line "RISK_FILE=src/billing.sh|risk area /src/**; 3 fix commits among the last 8 commits"
  e2e_expect_line "RISK_FILE=src/ui.sh|risk area /src/**"
  e2e_expect_clean_edges
fi

# _rk_ref_setup <scenario> <purpose> — a repository whose project settings at
# refs/remotes/origin/main declare src/* a risk area and set the hotspot
# threshold to 1, while the working tree's settings declare none and set it
# to 0; src/a.py has one fix commit. The files list names src/a.py only.
_rk_ref_setup() {
  e2e_new "$1"
  e2e_describe "$2"
  e2e_repo feature/issue-357-x
  (
    _e2e_git_env
    cd "$E2E_REPO" || exit 1
    mkdir -p src .claude
    printf 'one\n' > src/a.py; git add src/a.py; git commit -q -m 'fix: a'
    printf '%s\n' '{"design":{"riskAreas":["src/*"],"hotspotFixCommits":1}}' > .claude/settings.flow.json
    git add .claude/settings.flow.json; git commit -q -m 'chore: settings'
    git update-ref refs/remotes/origin/main HEAD
    printf '%s\n' '{"design":{"riskAreas":[],"hotspotFixCommits":0}}' > .claude/settings.flow.json
  ) || _flow_assert_fail "$1: could not write the history"
  printf '%s\n' src/a.py > "$E2E_DIR/files"
  printf 'settings at origin/main: riskAreas ["src/*"], hotspotFixCommits 1; working tree: riskAreas [], hotspotFixCommits 0; files: src/a.py\n' | _e2e_art
}

if _want RC-REF1; then
  _flow_test_begin "RC-REF1"
  # Expected values: the script header's rule (a file matching a declared
  # risk area, or with at least hotspotFixCommits fix commits, is risky) over
  # the settings each run reads (design-step D-17: --settings-ref reads the
  # project settings at the ref for every setting).
  _rk_ref_setup RC-REF1 "with --settings-ref refs/remotes/origin/main the project settings are the ref's for both settings: src/a.py is risky by the risk area and by its one fix commit; without it the working tree's settings make it normal (K11)"
  e2e_run_bin bin/flow-risk-check.sh --files-from "$E2E_DIR/files" --settings-ref refs/remotes/origin/main
  e2e_expect_equal 0 "$E2E_RC" "exit status with --settings-ref"
  e2e_expect_line "STATE=ok"
  e2e_expect_line "RISK=high"
  e2e_expect_line "RISK_FILE=src/a.py|risk area src/*; 1 fix commits among the last 3 commits"
  e2e_run_bin bin/flow-risk-check.sh --files-from "$E2E_DIR/files"
  e2e_expect_equal 0 "$E2E_RC" "exit status without --settings-ref"
  e2e_expect_line "STATE=ok"
  e2e_expect_line "RISK=normal"
  e2e_expect_no_out "RISK_FILE="
  e2e_expect_clean_edges
fi

if _want RC-REF2; then
  _flow_test_begin "RC-REF2"
  # Expected values: design-step D-17 (a ref that does not resolve, or a
  # cascade call that exits 3, takes the script's unavailable path).
  _rk_ref_setup RC-REF2 "a --settings-ref that does not resolve gives STATE=unavailable and RISK=unknown; so does a ref that resolves when the settings read at it exits 3 (a cascade-resolve.sh that always exits 3 with ref_unresolved, in a plugin copy); an empty --settings-ref also does not resolve (K12)"
  e2e_run_bin bin/flow-risk-check.sh --files-from "$E2E_DIR/files" --settings-ref refs/remotes/origin/nope
  e2e_expect_equal 0 "$E2E_RC" "exit status with an unresolved ref"
  e2e_expect_line "STATE=unavailable"
  e2e_expect_line "RISK=unknown"
  e2e_expect_no_out "RISK=normal"
  e2e_run_bin bin/flow-risk-check.sh --files-from "$E2E_DIR/files" --settings-ref ""
  e2e_expect_equal 0 "$E2E_RC" "exit status with an empty ref"
  e2e_expect_line "STATE=unavailable"
  e2e_expect_line "RISK=unknown"
  e2e_plugin_copy bin/cascade-resolve.sh "#!/usr/bin/env bash
printf 'cascade-resolve: ref_unresolved %s\\n' stand-in >&2
exit 3"
  e2e_run_bin bin/flow-risk-check.sh --files-from "$E2E_DIR/files" --settings-ref refs/remotes/origin/main
  e2e_expect_equal 0 "$E2E_RC" "exit status when the settings read exits 3"
  e2e_expect_line "STATE=unavailable"
  e2e_expect_line "RISK=unknown"
  e2e_expect_no_out "RISK=normal"
  e2e_expect_clean_edges
fi

# _rk_one_key_fails <key> <code> — a cascade-resolve.sh stand-in, in a plugin
# copy, that exits <code> with a message for the read of <key> only and runs
# the real script for every other read, so each read's own exit check is
# exercised on its own.
_rk_one_key_fails() {
  e2e_plugin_copy bin/cascade-resolve.sh "#!/usr/bin/env bash
for a in \"\$@\"; do
  if [ \"\$a\" = '$1' ]; then
    printf 'cascade-resolve: ERROR: stand-in fails the read of %s\\n' '$1' >&2
    exit $2
  fi
done
exec '$E2E_PLUGIN_DIR/bin/cascade-resolve.sh' \"\$@\""
}

if _want RC-REF3; then
  _flow_test_begin "RC-REF3"
  # Expected values: design-step D-17 (with --settings-ref, settings that could
  # not be read at the ref are not empty settings: the check takes its
  # unavailable path, STATE=unavailable and RISK=unknown, which counts toward
  # approval) applied to every non-zero exit of either settings read. With the
  # other read working, the fallback this guards against still gives
  # RISK=high here (src/a.py matches src/* and has one fix commit against a
  # threshold of 1 at the ref), so STATE=ok is the wrong answer each part
  # catches.
  _rk_ref_setup RC-REF3 "with --settings-ref, a cascade read that exits 2 or 3 for design.riskAreas only, or for design.hotspotFixCommits only, gives STATE=unavailable and RISK=unknown, not a risk from the other setting; so does the real cascade-resolve.sh at a ref whose settings file is a symbolic link (K13)"
  for _rk_key in .design.riskAreas .design.hotspotFixCommits; do
    for _rk_code in 2 3; do
      _rk_one_key_fails "$_rk_key" "$_rk_code"
      e2e_run_bin bin/flow-risk-check.sh --files-from "$E2E_DIR/files" --settings-ref refs/remotes/origin/main
      e2e_expect_equal 0 "$E2E_RC" "exit status when the read of $_rk_key exits $_rk_code"
      e2e_expect_line "STATE=unavailable"
      e2e_expect_line "RISK=unknown"
      e2e_expect_no_out "STATE=ok"
    done
  done
  # The real cascade-resolve.sh, no stand-in: at refs/remotes/origin/linked
  # the project settings file is a symbolic link, which it refuses with exit
  # 2 ("is not a regular file"; probed 2026-12-05). The read used to fall
  # back to the defaults, and with a threshold of 3 the one fix commit made
  # src/a.py normal.
  E2E_ACTIVE_PLUGIN="$E2E_PLUGIN_DIR"
  (
    _e2e_git_env
    cd "$E2E_REPO" || exit 1
    rm -f .claude/settings.flow.json
    ln -s ../src/a.py .claude/settings.flow.json
    git add .claude/settings.flow.json && git commit -q -m 'chore: settings as a link'
    git update-ref refs/remotes/origin/linked HEAD
  ) || _flow_assert_fail "RC-REF3: could not write the linked settings commit"
  printf 'refs/remotes/origin/linked: .claude/settings.flow.json is a symbolic link to ../src/a.py; the real cascade-resolve.sh\n' | _e2e_art
  e2e_run_bin bin/flow-risk-check.sh --files-from "$E2E_DIR/files" --settings-ref refs/remotes/origin/linked
  e2e_expect_equal 0 "$E2E_RC" "exit status when the settings file at the ref is a link"
  e2e_expect_line "STATE=unavailable"
  e2e_expect_line "RISK=unknown"
  e2e_expect_no_out "RISK=normal"
  e2e_expect_clean_edges
fi
