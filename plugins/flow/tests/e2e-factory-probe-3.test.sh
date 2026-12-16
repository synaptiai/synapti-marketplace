# shellcheck shell=bash
# flow-test: own-part
# The factory probe command, part 3 of 4: the export, skip and lock checks, the
# environment group's launch context and approval, the platform and
# interactive scenarios after them, and the runner.
# The scenarios were moved here unchanged from e2e-factory-probe.test.sh,
# so that each file fits a Linux CI part of its own; the helpers the
# files share are in tests/lib/factory-probe-e2e.sh.

{ [ -n "${REPO_ROOT:-}" ] && declare -F _flow_assert_fail >/dev/null \
    && source "$REPO_ROOT/plugins/flow/tests/lib/e2e.sh"; } || {
  printf '%s\n' "cannot load tests/lib/e2e.sh; run this file with plugins/flow/tests/run.sh" >&2
  return 1 2>/dev/null; exit 1
}
# The factory test helpers: the masks that keep each artifact the same from
# run to run (fe_mask_text, fe_mask_back, fe_mask_output, fe_mask_random), and
# fe_bg, fe_py and fe_person_terminal for the scenarios near the end, which
# start background holders and a terminal. The scenarios still start with
# this file's own helpers.
source "$REPO_ROOT/plugins/flow/tests/lib/factory-e2e.sh" || {
  printf '%s\n' "cannot load tests/lib/factory-e2e.sh" >&2
  return 1 2>/dev/null; exit 1
}
# The helpers the probe files share (the scenario setups, the record
# readers, the scratch-factory drivers) and the values they read.
source "$REPO_ROOT/plugins/flow/tests/lib/factory-probe-e2e.sh" || {
  printf '%s\n' "cannot load tests/lib/factory-probe-e2e.sh" >&2
  return 1 2>/dev/null; exit 1
}

# _fp_env_scenario <name> <description> [stub config] — a runner scenario with
# a journal approving the fixture sandbox, the security stand-in holding a
# fake token, a local bare origin, and a stub API server answering with the
# config (default: the GET succeeds and every write gets 403).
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

# The committed copy, `probe --export <dir>`.
#
# Ways it can be wrong, written down before the checks:
#   X1 the copy keeps the home path, in the record or in an evidence file
#      (also as the home's realpath)
#   X2 a token-shaped string in the record reaches the copy
#   X3 a token found in the evidence is copied instead of refused, or a
#      refusal leaves a partial copy behind
#   X4 a home path or token in a file that is not text (so cannot be
#      rewritten) is copied
#   X5 the copy's evidence paths still point into the runtime directory, or
#      the copy fails the schema
#   X6 the runtime record is changed
#   X7 an export into a directory that holds an unrelated evidence/ or
#      probes.json deletes or overwrites it; or an export over an earlier
#      export is refused
#   X27 the copy keeps sessions_root, a folder in the person's home that the
#      exported record does not need, or drops worker_area, which it keeps
#      with the home written as ~

FP_TOKEN_TAIL="AbCdEfGhIjKlMnOpQrStUvWxYz0123456789"

# _fp_export_scenario <name> <description> — a runtime record whose
# interpreter and keyed_on sit under the scenario's HOME, whose P4 reason
# holds a token-shaped string, and whose P5 evidence is a directory of text
# files naming HOME.
_fp_export_scenario() {
  _fp_runner_scenario "$1" "$2"
  local ev="$E2E_REPO/.flow/factory/evidence/P5-1"
  mkdir -p "$ev/shim"
  _fp_record "$E2E_REPO/$FP_REC" "
for p in d['probes'].values(): p['evidence'] = ''
d['interpreter'] = '$E2E_HOME/.pyenv/versions/3.14.7/bin/python3.14'
d['groups']['environment']['keyed_on']['interpreter'] = d['interpreter']
d['probes']['P5']['evidence'] = 'evidence/P5-1'
d['probes']['P4']['reason'] = 'a log line held ghp_$FP_TOKEN_TAIL'
" stamp
  printf '{"cwd": "%s/work", "real": "%s/work"}\n' "$E2E_HOME" "$(cd "$E2E_HOME" && pwd -P)" > "$ev/stream.jsonl"
  printf '#!/bin/bash\nexec %s/.pyenv/bin/python3 "$@"\n' "$E2E_HOME" > "$ev/shim/gh"
}

_flow_test_begin "export: the copy holds no home path or token and validates (X1, X2, X5, X6, X27)"
_fp_export_scenario fp-export "probe --export docs/flow-factory: the record and the evidence are copied, HOME becomes ~, the record's token is removed, and evidence paths point into the copy; the record's worker_area is kept with HOME as ~ and its sessions_root is left out"
jq --arg h "$E2E_HOME" '. + {worker_area: ($h + "/.local/state/flow-factory/octo_repo-0123456789ab"), sessions_root: ($h + "/.local/state")}' \
  "$E2E_REPO/$FP_REC" > "$E2E_DIR/probes-1c.json" && mv "$E2E_DIR/probes-1c.json" "$E2E_REPO/$FP_REC"
FP_SUM=$(cksum < "$E2E_REPO/$FP_REC")
e2e_run_bin bin/flow-factory.sh probe --export docs/flow-factory
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_out "PROBE_EXPORT="
FP_OUTDIR="$E2E_REPO/docs/flow-factory"
e2e_expect_equal "docs/flow-factory/evidence/P5-1" "$(_fp_get "$FP_OUTDIR/probes.json" 'd["probes"]["P5"]["evidence"]')" "P5's evidence path in the copy"
e2e_expect_equal "yes yes" "$([ -f "$FP_OUTDIR/evidence/P5-1/stream.jsonl" ] && echo yes || echo no) $([ -f "$FP_OUTDIR/evidence/P5-1/shim/gh" ] && echo yes || echo no)" "the evidence files in the copy"
e2e_expect_equal "" "$(grep -rlF "$E2E_HOME" "$FP_OUTDIR")" "files in the copy holding HOME"
e2e_expect_equal "" "$(grep -rlF "$(cd "$E2E_HOME" && pwd -P)" "$FP_OUTDIR")" "files in the copy holding HOME's realpath"
e2e_expect_equal "" "$(grep -rlE 'ghp_|gho_|ghs_|github_pat_' "$FP_OUTDIR")" "files in the copy holding a token prefix"
e2e_expect_equal "~/.pyenv/versions/3.14.7/bin/python3.14" "$(_fp_get "$FP_OUTDIR/probes.json" 'd["interpreter"]')" "the interpreter in the copy"
# Source: 1c spec "Record shapes" and plan B2 step 6 (export leaves sessions_root out).
e2e_expect_equal "~/.local/state/flow-factory/octo_repo-0123456789ab" "$(_fp_get "$FP_OUTDIR/probes.json" 'd.get("worker_area")')" "the worker area in the copy"
e2e_expect_equal "false" "$(_fp_get "$FP_OUTDIR/probes.json" '"sessions_root" in d')" "sessions_root in the copy"
e2e_expect_equal "$E2E_HOME/.local/state" "$(_fp_get "$E2E_REPO/$FP_REC" 'd.get("sessions_root")')" "sessions_root in the runtime record"
e2e_expect_equal '{"cwd": "~/work", "real": "~/work"}' "$(cat "$FP_OUTDIR/evidence/P5-1/stream.jsonl")" "the evidence text in the copy"
e2e_expect_equal "yes" "$(_fp_get "$FP_OUTDIR/probes.json" '"yes" if "[token removed]" in d["probes"]["P4"]["reason"] else d["probes"]["P4"]["reason"]')" "the record's token is replaced"
fe_mask_text "$FP_SUM" '<checksum> <size>'
e2e_expect_equal "$FP_SUM" "$(cksum < "$E2E_REPO/$FP_REC")" "the runtime record's checksum"
e2e_run_bin bin/flow-factory.sh probe --verify-record "$FP_OUTDIR/probes.json"
e2e_expect_equal "0" "$E2E_RC" "the copy passes --verify-record ($E2E_OUT)"
e2e_describe "a second export into the same directory replaces the earlier export"
printf 'from the earlier export\n' > "$FP_OUTDIR/evidence/P5-1/stale.txt"
e2e_run_bin bin/flow-factory.sh probe --export docs/flow-factory
e2e_expect_equal "0" "$E2E_RC" "exit status of the second export ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "no" "$([ -e "$FP_OUTDIR/evidence/P5-1/stale.txt" ] && echo yes || echo no)" "a file only the earlier export held"

# X26 Exporting into a linked worktree writes evidence paths relative to the
# main checkout (.worktrees/<name>/docs/flow-factory/...), so the paths are
# wrong once the worktree's branch is merged; or a linked worktree outside
# the main checkout is refused although it is the same repository.
_flow_test_begin "export: an export into a linked worktree records paths from that worktree's top (X26)"
_fp_export_scenario fp-export-worktree "probe --export into a linked worktree inside the main checkout and into one outside it: P5's evidence path is docs/flow-factory/evidence/P5-1 in both, the files are there, and a separate repository is still refused"
(
  _e2e_git_env
  cd "$E2E_REPO" && git worktree add -q "$E2E_REPO/.wt/w1" -b x26-in && git worktree add -q "$E2E_DIR/wt-out" -b x26-out
  cd "$E2E_DIR" && git init -q other-repo
) || _flow_assert_fail "$E2E_NAME: could not create the worktrees"
for FP_WT in "$E2E_REPO/.wt/w1" "$E2E_DIR/wt-out"; do
  e2e_run_bin bin/flow-factory.sh probe --export "$FP_WT/docs/flow-factory"
  e2e_expect_equal "0" "$E2E_RC" "exit status for $FP_WT ($E2E_OUT $E2E_ERR)"
  e2e_expect_equal "docs/flow-factory/evidence/P5-1" "$(_fp_get "$FP_WT/docs/flow-factory/probes.json" 'd["probes"]["P5"]["evidence"]')" "P5's evidence path in the copy in $FP_WT"
  e2e_expect_equal "yes" "$([ -f "$FP_WT/docs/flow-factory/evidence/P5-1/stream.jsonl" ] && echo yes || echo no)" "the evidence file in $FP_WT"
done
e2e_run_bin bin/flow-factory.sh probe --export "$E2E_DIR/other-repo/docs/flow-factory"
e2e_expect_equal "5" "$E2E_RC" "exit status for a separate repository"
e2e_expect_out "FACTORY_REFUSED=export_outside_repository"

_flow_test_begin "export: a token in the evidence is refused and nothing is copied (X3)"
_fp_export_scenario fp-export-token "an evidence file holds a ghp_ token: export refuses, names the file, and leaves no copy"
printf 'Authorization: token ghp_%s\n' "$FP_TOKEN_TAIL" >> "$E2E_REPO/.flow/factory/evidence/P5-1/stream.jsonl"
e2e_run_bin bin/flow-factory.sh probe --export docs/flow-factory
e2e_expect_equal "5" "$E2E_RC" "exit status"
e2e_expect_line "FACTORY_REFUSED=export_secret evidence/P5-1/stream.jsonl (GitHub token)"
e2e_expect_equal "" "$(ls -A "$E2E_REPO/docs/flow-factory" 2>/dev/null)" "what the copy's directory holds"
e2e_expect_no_out "$FP_TOKEN_TAIL"

_flow_test_begin "export: a home path in a file that is not text is refused (X4)"
_fp_export_scenario fp-export-binary "an evidence file that is not UTF-8 text holds HOME: it cannot be rewritten, so export refuses and names it"
printf '\377\376%s/.ssh\000' "$E2E_HOME" > "$E2E_REPO/.flow/factory/evidence/P5-1/blob.bin"
e2e_run_bin bin/flow-factory.sh probe --export docs/flow-factory
e2e_expect_equal "5" "$E2E_RC" "exit status"
e2e_expect_line "FACTORY_REFUSED=export_home_path evidence/P5-1/blob.bin"
e2e_expect_equal "" "$(ls -A "$E2E_REPO/docs/flow-factory" 2>/dev/null)" "what the copy's directory holds"

_flow_test_begin "export: a directory holding an unrelated evidence/ is refused and left as it was (X7)"
_fp_export_scenario fp-export-unrelated "docs/flow-factory already holds evidence/keep.txt and no probe record: export refuses with export_target_not_empty and deletes nothing"
mkdir -p "$E2E_REPO/docs/flow-factory/evidence"
printf 'keep me\n' > "$E2E_REPO/docs/flow-factory/evidence/keep.txt"
e2e_run_bin bin/flow-factory.sh probe --export docs/flow-factory
e2e_expect_equal "5" "$E2E_RC" "exit status"
e2e_expect_out "FACTORY_REFUSED=export_target_not_empty"
e2e_expect_equal "keep me" "$(cat "$E2E_REPO/docs/flow-factory/evidence/keep.txt" 2>/dev/null)" "the unrelated file"
e2e_expect_equal "no" "$([ -e "$E2E_REPO/docs/flow-factory/probes.json" ] && echo yes || echo no)" "a probes.json was written"
e2e_describe "a probes.json there that is not a probe record is refused too"
printf '{"name": "something else"}\n' > "$E2E_REPO/docs/flow-factory/probes.json"
e2e_run_bin bin/flow-factory.sh probe --export docs/flow-factory
e2e_expect_equal "5" "$E2E_RC" "exit status with an unrelated probes.json"
e2e_expect_out "FACTORY_REFUSED=export_target_not_empty"
e2e_expect_equal '{"name": "something else"}' "$(cat "$E2E_REPO/docs/flow-factory/probes.json")" "the unrelated probes.json"
e2e_expect_equal "keep me" "$(cat "$E2E_REPO/docs/flow-factory/evidence/keep.txt" 2>/dev/null)" "the unrelated file after the second refusal"

_flow_test_begin "export: a directory outside the main checkout is refused (X5)"
_fp_export_scenario fp-export-outside "export to a directory outside the repository is refused"
e2e_run_bin bin/flow-factory.sh probe --export "$E2E_DIR/elsewhere"
e2e_expect_equal "5" "$E2E_RC" "exit status"
e2e_expect_out "FACTORY_REFUSED=export_outside_repository"
e2e_expect_equal "no" "$([ -e "$E2E_DIR/elsewhere" ] && echo yes || echo no)" "the directory was created"

# More ways the copy can be wrong:
#   X8 a credential that is not a GitHub token (an Anthropic key, a keyring
#      entry, an AWS key id, a private key, a Slack token) is copied, or a
#      refusal does not say which kind it found
#   X9 the value of a credential variable in the environment is copied, or
#      printed in the refusal; or a value too short to tell from ordinary text
#      is refused
#   X10 the home written the way Claude Code names its project folders (each
#      / a -), or a temporary folder, reaches the copy
#   X11 an entry whose parts came from an earlier run keeps only its latest
#      evidence folder in the copy

_flow_test_begin "export: each credential form in the evidence is refused and named by kind (X8)"
_fp_export_scenario fp-export-forms "an evidence file holds an Anthropic key, a keyring entry, an AWS key id (AKIA and ASIA), a private key header or a Slack token: each is refused with its kind and nothing is copied"
FP_EV_FILE="$E2E_REPO/.flow/factory/evidence/P5-1/stream.jsonl"
cp "$FP_EV_FILE" "$E2E_DIR/stream.orig"
# Each value is put together here, so this file holds none of the forms.
FP_FORMS=(
  "sk-""ant-api03-$FP_TOKEN_TAIL|Anthropic key"
  "go-keyring-""base64:c2VjcmV0LXZhbHVlLWZvci1lMmU=|keyring entry"
  "AK""IAQWERTYUIOPASDFGH|AWS access key id"
  "AS""IAZXCVBNMLKJHGFDSA|AWS access key id"
  "-----BEGIN OPENSSH PRIV""ATE KEY-----|private key"
  "xo""xb-1234567890-abcdefghij|Slack token"
  "go-keyring-""encoded:7365637265742d76616c75652d666f722d653265|keyring entry"
  "xo""xe-1-fakeE2Evalue0123456789abcdef|Slack token"
  "xo""xs-0000000000-fakeE2Evalue|Slack token"
)
for FP_FORM in "${FP_FORMS[@]}"; do
  FP_VALUE="${FP_FORM%%|*}"; FP_KIND="${FP_FORM#*|}"
  cp "$E2E_DIR/stream.orig" "$FP_EV_FILE"
  printf 'output: %s\n' "$FP_VALUE" >> "$FP_EV_FILE"
  e2e_run_bin bin/flow-factory.sh probe --export docs/flow-factory
  e2e_expect_equal "5" "$E2E_RC" "exit status for the $FP_KIND form ${FP_VALUE:0:6}"
  e2e_expect_line "FACTORY_REFUSED=export_secret evidence/P5-1/stream.jsonl ($FP_KIND)"
  e2e_expect_no_out "${FP_VALUE:4}"
  e2e_expect_equal "" "$(ls -A "$E2E_REPO/docs/flow-factory" 2>/dev/null)" "what the copy's directory holds after the $FP_KIND form"
done

_flow_test_begin "export: the value of a credential variable is refused, a value under 12 characters is not (X9)"
_fp_export_scenario fp-export-envvalue "an evidence file holds the 12-character value of each credential variable the export is run with: refused, naming the variable; an 11-character value is copied"
FP_EV_FILE="$E2E_REPO/.flow/factory/evidence/P5-1/stream.jsonl"
cp "$FP_EV_FILE" "$E2E_DIR/stream.orig"
FP_N=0
for FP_VAR in ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN CLAUDE_CODE_OAUTH_TOKEN AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN GH_TOKEN GITHUB_TOKEN FLOW_FACTORY_GH_TOKEN; do
  FP_N=$((FP_N + 1))
  FP_VALUE="fpliteral-$FP_N$FP_N"
  cp "$E2E_DIR/stream.orig" "$FP_EV_FILE"
  printf 'echo %s\n' "$FP_VALUE" >> "$FP_EV_FILE"
  e2e_run_bin "$FP_VAR=$FP_VALUE" bin/flow-factory.sh probe --export docs/flow-factory
  e2e_expect_equal "5" "$E2E_RC" "exit status with $FP_VAR"
  e2e_expect_line "FACTORY_REFUSED=export_secret evidence/P5-1/stream.jsonl (value of $FP_VAR)"
  e2e_expect_no_out "$FP_VALUE"
done
e2e_describe "the same value in a file name is refused with the name shown masked"
cp "$E2E_DIR/stream.orig" "$FP_EV_FILE"
FP_VALUE="fpliteral-66"
printf 'x\n' > "$E2E_REPO/.flow/factory/evidence/P5-1/note-$FP_VALUE.txt"
e2e_run_bin "GH_TOKEN=$FP_VALUE" bin/flow-factory.sh probe --export docs/flow-factory
e2e_expect_equal "5" "$E2E_RC" "exit status for the value in a file name"
e2e_expect_line "FACTORY_REFUSED=export_secret evidence/P5-1/note-[token].txt (value of GH_TOKEN)"
e2e_expect_no_out "$FP_VALUE"
rm -f "$E2E_REPO/.flow/factory/evidence/P5-1/note-$FP_VALUE.txt"
e2e_describe "an 11-character value is ordinary text and is copied"
FP_VALUE="fpliteral-7"
printf 'echo %s\n' "$FP_VALUE" >> "$FP_EV_FILE"
e2e_run_bin "GH_TOKEN=$FP_VALUE" bin/flow-factory.sh probe --export docs/flow-factory
e2e_expect_equal "0" "$E2E_RC" "exit status with an 11-character value ($E2E_OUT)"
e2e_expect_equal "1" "$(grep -c "$FP_VALUE" "$E2E_REPO/docs/flow-factory/evidence/P5-1/stream.jsonl")" "the short value in the copy"
e2e_describe "a credential value and an AWS key id in the record are removed from the copy, not refused"
rm -rf "$E2E_REPO/docs/flow-factory"
FP_VALUE="fpliteral-99"
python3 - "$E2E_REPO/$FP_REC" "$FP_VALUE" "AK""IAQWERTYUIOPASDFGH" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
d["probes"]["P4"]["reason"] = "saw %s and %s" % (sys.argv[2], sys.argv[3])
json.dump(d, open(sys.argv[1], "w"), indent=1)
PY
e2e_run_bin "ANTHROPIC_API_KEY=$FP_VALUE" bin/flow-factory.sh probe --export docs/flow-factory
e2e_expect_equal "0" "$E2E_RC" "exit status with credentials in the record ($E2E_OUT)"
e2e_expect_equal "saw [token removed] and [token removed]" "$(_fp_get "$E2E_REPO/docs/flow-factory/probes.json" 'd["probes"]["P4"]["reason"]')" "P4's reason in the copy"

_flow_test_begin "export: the home in Claude Code's project-folder form and temporary folders are rewritten (X10)"
_fp_export_scenario fp-export-scrub "an evidence file names the home with each / written as -, the temporary folder Python finds and its realpath, and another macOS per-user temporary folder: each is rewritten, the home before the temporary folder"
FP_H="$E2E_HOME"; FP_HR=$(cd "$E2E_HOME" && pwd -P)
FP_DH=$(printf '%s' "$FP_H" | tr / -); FP_DHR=$(printf '%s' "$FP_HR" | tr / -)
mkdir -p "$E2E_DIR/tmpsub"
FP_T="$E2E_DIR/tmpsub"; FP_TR=$(cd "$FP_T" && pwd -P)
{
  printf '%s/.claude/projects/%s-repo/s.jsonl\n' "$FP_H" "$FP_DH"
  printf 'projects/%s-repo\n' "$FP_DHR"
  printf '%s/flow-factory-probe-abc/p3\n' "$FP_TR"
  printf '%s/x\n' "$FP_T"
  printf '/private/var/folders/zq/k9other0000gn/T/claude-1/y\n'
  printf '/var/folders/zq/k9other0000gn/T/z\n'
} > "$E2E_REPO/.flow/factory/evidence/P5-1/paths.txt"
e2e_run_bin TMPDIR="$FP_T" bin/flow-factory.sh probe --export docs/flow-factory
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal '~/.claude/projects/~-repo/s.jsonl|projects/~-repo|$TMPDIR/flow-factory-probe-abc/p3|$TMPDIR/x|$TMPDIR/claude-1/y|$TMPDIR/z' \
  "$(paste -sd'|' - < "$E2E_REPO/docs/flow-factory/evidence/P5-1/paths.txt")" "the rewritten paths"

_flow_test_begin "export: the home's dash form or a temporary folder in a file that is not text is refused (X10, X4)"
_fp_export_scenario fp-export-scrub-binary "a file that is not UTF-8 text holds the home with each / written as -, then a macOS per-user temporary folder: each is refused and named"
printf '\377\376%s-repo\000' "$(printf '%s' "$E2E_HOME" | tr / -)" > "$E2E_REPO/.flow/factory/evidence/P5-1/blob.bin"
e2e_run_bin bin/flow-factory.sh probe --export docs/flow-factory
e2e_expect_equal "5" "$E2E_RC" "exit status for the dash form"
e2e_expect_line "FACTORY_REFUSED=export_home_path evidence/P5-1/blob.bin"
printf '\377\376/private/var/folders/zq/k9other0000gn/T/q\000' > "$E2E_REPO/.flow/factory/evidence/P5-1/blob.bin"
e2e_run_bin bin/flow-factory.sh probe --export docs/flow-factory
e2e_expect_equal "5" "$E2E_RC" "exit status for the temporary folder"
e2e_expect_line "FACTORY_REFUSED=export_temp_path evidence/P5-1/blob.bin"
e2e_expect_equal "" "$(ls -A "$E2E_REPO/docs/flow-factory" 2>/dev/null)" "what the copy's directory holds"

_flow_test_begin "export: P3 recorded by the environment group, then the GitHub write group, exports both evidence folders (X11, X20)"
_fp_env_scenario fp-export-history "probe --environment --only P3, then probe --github-write, then probe --export: P3's entry lists the environment run's folder as earlier evidence, and the copy holds both folders"
_fp_env_run -- --only P3
e2e_expect_equal "0" "$E2E_RC" "environment exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "evidence/P3-1" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P3"]["evidence"]')" "P3's evidence after the environment run"
cp "$FP_FIXTURES/github/gh" "$FP_FIXTURES/github/gh_sandbox.py" "$E2E_BIN/"
printf '{}\n' > "$E2E_BIN/gh-config.json"
(
  _e2e_git_env
  cd "$E2E_DIR" && git init -q --bare sandbox.git && git init -q seed || exit 1
  cd seed && git -c user.name=t -c user.email=t@localhost commit -q --allow-empty -m seed \
    && git push -q ../sandbox.git HEAD:refs/heads/main
) || _flow_assert_fail "$E2E_NAME: could not create the sandbox's bare repository"
printf '[url "%s"]\n\tinsteadOf = https://github.com/%s.git\n' "$E2E_DIR/sandbox.git" "$FP_SANDBOX" >> "$E2E_HOME/.gitconfig"
_fp_gw_run "$FP_SANDBOX"
e2e_expect_equal "0" "$E2E_RC" "github write exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "evidence/P3-2 ['evidence/P3-1']" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % (d["probes"]["P3"]["evidence"], d["probes"]["P3"].get("evidence_history"))')" "P3's evidence and earlier folders"
FP_P3_EV='"%s %s" % tuple(sorted({v.get("evidence") for k, v in d["probes"]["P3"]["parts"].items()
                                 if k.startswith("sandbox_") == s}) for s in (False, True))'
e2e_expect_equal "['evidence/P3-1'] ['evidence/P3-2']" "$(_fp_get "$E2E_REPO/$FP_REC" "$FP_P3_EV")" \
  "the folders P3's environment parts and its sandbox parts name"
e2e_expect_equal "ok" "$(_fp_schema_valid "$E2E_REPO/$FP_REC")" "the record validates against the schema"
e2e_run_bin bin/flow-factory.sh probe --export docs/flow-factory
e2e_expect_equal "0" "$E2E_RC" "export exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "yes yes" "$([ -f "$E2E_REPO/docs/flow-factory/evidence/P3-1/facts.json" ] && echo yes || echo no) $([ -f "$E2E_REPO/docs/flow-factory/evidence/P3-2/facts.json" ] && echo yes || echo no)" "both P3 folders' facts in the copy"
e2e_expect_equal "docs/flow-factory/evidence/P3-2 ['docs/flow-factory/evidence/P3-1']" "$(_fp_get "$E2E_REPO/docs/flow-factory/probes.json" '"%s %s" % (d["probes"]["P3"]["evidence"], d["probes"]["P3"].get("evidence_history"))')" "P3's folders in the copy"
e2e_expect_equal "['docs/flow-factory/evidence/P3-1'] ['docs/flow-factory/evidence/P3-2']" \
  "$(_fp_get "$E2E_REPO/docs/flow-factory/probes.json" "$FP_P3_EV")" "the folders P3's parts name in the copy"

# More ways the copy can be wrong:
#   X12 an evidence path with a linked folder on the way (a folder inside
#       evidence/, or evidence/ itself) copies files from outside the runtime
#       directory, for evidence or for evidence_history
#   X13 a temporary folder in a dashed form (Claude Code's project-folder
#       names) reaches the copy, as text or in a file that is not text
#   X14 the home is rewritten inside a longer name it is a prefix of, so
#       another user's path is mangled; or the export refuses it as a home
#   X15 a keyring entry in its hex form or a Slack token outside xoxa, xoxb,
#       xoxp and xoxr is copied
#   X16 a home or temporary folder followed by a character that ends a name
#       other than /, a space or a quote (a sentence's full stop, a comma, a
#       closing bracket, a colon, a backtick, a semicolon, a >), or by the end
#       of the text, is copied, as text, in the record or in a file that is
#       not text; or a . that starts the rest of a longer name (T.old) no
#       longer keeps that name whole
#   X17 a home or temporary folder written in another case than the one
#       found (git writes a folder inside a config key name in lower case) is
#       copied, as text or in a file that is not text

_flow_test_begin "export: an evidence path through a linked folder is refused and nothing is copied (X12)"
_fp_export_scenario fp-export-linkdir "P5's evidence, then an earlier folder P3 lists, is evidence/lnk/sub where \
evidence/lnk links to a folder outside the runtime directory; then evidence/ itself is a link: each is refused with \
export_evidence_outside and the copy's directory stays empty"
mkdir -p "$E2E_DIR/outside/sub"
printf 'outside the runtime directory\n' > "$E2E_DIR/outside/sub/note.txt"
ln -s "$E2E_DIR/outside" "$E2E_REPO/.flow/factory/evidence/lnk"
_fp_record "$E2E_REPO/$FP_REC" "
for p in d['probes'].values(): p['evidence'] = ''
d['probes']['P5']['evidence'] = 'evidence/lnk/sub'
"
e2e_run_bin bin/flow-factory.sh probe --export docs/flow-factory
e2e_expect_equal "5" "$E2E_RC" "exit status for a linked folder in evidence"
e2e_expect_line "FACTORY_REFUSED=export_evidence_outside (P5 evidence/lnk/sub)"
e2e_expect_equal "" "$(ls -A "$E2E_REPO/docs/flow-factory" 2>/dev/null)" "what the copy's directory holds"
_fp_record "$E2E_REPO/$FP_REC" "
for p in d['probes'].values(): p['evidence'] = ''
d['probes']['P5']['evidence'] = 'evidence/P5-1'
d['probes']['P3']['evidence'] = 'evidence/P5-1'
d['probes']['P3']['evidence_history'] = ['evidence/lnk/sub']
"
e2e_run_bin bin/flow-factory.sh probe --export docs/flow-factory
e2e_expect_equal "5" "$E2E_RC" "exit status for a linked folder in evidence_history"
e2e_expect_line "FACTORY_REFUSED=export_evidence_outside (P3 evidence/lnk/sub)"
e2e_expect_equal "" "$(ls -A "$E2E_REPO/docs/flow-factory" 2>/dev/null)" \
  "what the copy's directory holds after evidence_history"
e2e_describe "evidence/ itself a link to a folder outside the runtime directory"
rm "$E2E_REPO/.flow/factory/evidence/lnk"
mv "$E2E_REPO/.flow/factory/evidence" "$E2E_DIR/evstore"
ln -s "$E2E_DIR/evstore" "$E2E_REPO/.flow/factory/evidence"
e2e_run_bin bin/flow-factory.sh probe --export docs/flow-factory
e2e_expect_equal "5" "$E2E_RC" "exit status with evidence/ a link"
e2e_expect_line "FACTORY_REFUSED=export_evidence_outside (P3 evidence/P5-1)"
_fp_record "$E2E_REPO/$FP_REC" "
for p in d['probes'].values(): p['evidence'] = ''
d['probes']['P3']['evidence_history'] = ['evidence/P5-1']
"
e2e_run_bin bin/flow-factory.sh probe --export docs/flow-factory
e2e_expect_equal "5" "$E2E_RC" "exit status with evidence/ a link, for evidence_history"
e2e_expect_line "FACTORY_REFUSED=export_evidence_outside (P3 evidence/P5-1)"
e2e_expect_equal "" "$(ls -A "$E2E_REPO/docs/flow-factory" 2>/dev/null)" \
  "what the copy's directory holds with evidence/ a link"

# _fp_dashed <path> — the path with each / written as -, then with every
# character but a letter or digit written as -.
_fp_dashed() { printf '%s\n' "$1" | tr / -; printf '%s\n' "$1" | sed 's/[^A-Za-z0-9]/-/g'; }

_flow_test_begin "export: a temporary folder in a dashed form is rewritten (X13)"
_fp_export_scenario fp-export-tempdash "TMPDIR is a folder under /tmp, outside macOS's per-user folders; an evidence \
file names it and its realpath in both dashed forms, and macOS per-user temporary folders in dashed forms: each is \
rewritten as \$TMPDIR"
FP_T=$(mktemp -d /tmp/fp-tmp_dash.XXXXXX); FP_TR=$(cd "$FP_T" && pwd -P)
fe_mask_random "$FP_T"
{
  _fp_dashed "$FP_T" | sed 's/$/-repo\/s.jsonl/; s/^/projects\//'
  _fp_dashed "$FP_TR" | sed 's/$/-repo/; s/^/projects\//'
  printf -- '-private-var-folders-ab-xyz123-T-flow-factory-probe-k1\n'
  printf -- '-var-folders-7h-2x-lb9bx5m3-q8m00000gn-T-x\n'
  printf -- 'p -var-folders-7h-2x_lb9-q8m00000gn-T\n'
} > "$E2E_REPO/.flow/factory/evidence/P5-1/paths.txt"
e2e_run_bin TMPDIR="$FP_T" bin/flow-factory.sh probe --export docs/flow-factory
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
FP_WANT='projects/$TMPDIR-repo/s.jsonl|projects/$TMPDIR-repo/s.jsonl|projects/$TMPDIR-repo|projects/$TMPDIR-repo'
e2e_expect_equal "$FP_WANT"'|$TMPDIR-flow-factory-probe-k1|$TMPDIR-x|p $TMPDIR' \
  "$(paste -sd'|' - < "$E2E_REPO/docs/flow-factory/evidence/P5-1/paths.txt")" "the rewritten paths"
e2e_describe "the same forms in a file that is not text are refused and named"
rm -r "$E2E_REPO/docs/flow-factory"
for FP_FORM in $(_fp_dashed "$FP_T") $(_fp_dashed "$FP_TR") -private-var-folders-ab-xyz123-T-flow-factory-probe-k1 \
    -var-folders-7h-2x-lb9bx5m3-q8m00000gn-T-x; do
  printf '\377\376%s-repo\000' "$FP_FORM" > "$E2E_REPO/.flow/factory/evidence/P5-1/blob.bin"
  e2e_run_bin TMPDIR="$FP_T" bin/flow-factory.sh probe --export docs/flow-factory
  e2e_expect_equal "5" "$E2E_RC" "exit status for $FP_FORM in a file that is not text"
  e2e_expect_line "FACTORY_REFUSED=export_temp_path evidence/P5-1/blob.bin"
  e2e_expect_equal "" "$(ls -A "$E2E_REPO/docs/flow-factory" 2>/dev/null)" \
    "what the copy's directory holds after $FP_FORM"
done
rm -r "$FP_T"

_flow_test_begin "export: the home and the temporary folder are rewritten only as whole names (X14)"
_fp_export_scenario fp-export-prefix "HOME is <dir>/home and TMPDIR <dir>/tmpq; an evidence file names \
<dir>/homeless, <dir>/home.old, <dir>/home-old, <dir>/homeé, <dir>/tmpq2, <dir>/tmpq-2, and the dashed forms of \
<dir>/homeless and of the home followed by й: those are left with their own names and the export is not refused, \
while the home's and the temporary folder's own paths are rewritten"
FP_T="$E2E_DIR/tmpq"; mkdir -p "$FP_T"
FP_DH=$(printf '%s' "$E2E_HOME" | tr / -)
{
  printf '%s/x\n' "$E2E_HOME"
  printf '"%s"\n' "$E2E_HOME"
  printf '%s\n' "$E2E_HOME"
  printf 'projects/%s-proj\n' "$FP_DH"
  printf '%s/y\n' "$FP_T"
  printf '%s/x\n' "${E2E_HOME}less"
  printf '%s/x\n' "${E2E_HOME}.old"
  printf '%s/x\n' "${FP_T}2"
  _fp_dashed "${E2E_HOME}less" | sed 's/$/-proj/; s/^/projects\//'
  printf '%s/x\n' "${E2E_HOME}-old" "${E2E_HOME}é" "${FP_T}-2"
  _fp_dashed "$E2E_HOME" | sed 's/$/й-proj/; s/^/projects\//'
} > "$E2E_REPO/.flow/factory/evidence/P5-1/paths.txt"
e2e_run_bin TMPDIR="$FP_T" bin/flow-factory.sh probe --export docs/flow-factory
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
FP_COPY="$E2E_REPO/docs/flow-factory/evidence/P5-1/paths.txt"
e2e_expect_equal '~/x|"~"|~|projects/~-proj|$TMPDIR/y' "$(head -5 "$FP_COPY" | paste -sd'|' -)" \
  "the home's and the temporary folder's own paths"
# What comes before the other names depends on where the scratch root is (a
# macOS per-user temporary folder is rewritten too), so each line is checked
# for the name it must keep and for no ~.
FP_KEPT="homeless/x home.old/x tmpq2/x homeless-proj homeless-proj home-old/x homeé/x tmpq-2/x homeй-proj homeй-proj"
e2e_expect_equal "$FP_KEPT" "$(tail -n +6 "$FP_COPY" | python3 -c '
import re, sys
sys.stdout.reconfigure(encoding="utf-8")
for ln in sys.stdin.buffer.read().decode("utf-8").splitlines():
    m = re.search(r"(?:home|tmpq).*$", ln)
    print(m.group(0) if m and "~" not in ln else "BAD:" + ln)' | paste -sd' ' -)" "the other names, each kept whole"
e2e_describe "in a file that is not text, a longer name the home is a prefix of is not taken for the home"
rm -r "$E2E_REPO/docs/flow-factory"
for FP_FORM in "${E2E_HOME}-old/x" "${E2E_HOME}é/x" "${FP_DH}й-proj" "${FP_DH}less-proj"; do
  printf '\377\376%s\000' "$FP_FORM" > "$E2E_REPO/.flow/factory/evidence/P5-1/blob.bin"
  e2e_run_bin TMPDIR="$FP_T" bin/flow-factory.sh probe --export docs/flow-factory
  # Under a macOS per-user temporary folder the file is refused for that
  # folder instead, so only a home refusal is wrong here.
  e2e_expect_no_line "FACTORY_REFUSED=export_home_path evidence/P5-1/blob.bin"
  if [ -d "$E2E_REPO/docs/flow-factory" ]; then rm -r "$E2E_REPO/docs/flow-factory"; fi
done

_flow_test_begin "export: a home or temporary folder before punctuation or the end of text is rewritten or refused (X16)"
_fp_export_scenario fp-export-ends "HOME, a TMPDIR under /tmp and another macOS per-user temporary folder, each as \
it is and with each / written as -, are followed by . , ) ] : \` ; > and by the end of the text: in an evidence file \
and in the record each is rewritten, and in a file that is not text each is refused and named; a . that starts the \
rest of a longer name keeps that name whole"
FP_T=$(mktemp -d /tmp/fp-tmpend.XXXXXX)
fe_mask_random "$FP_T"
fe_mask_random "$E2E_ROOT"
FP_DH=$(printf '%s' "$E2E_HOME" | tr / -); FP_DT=$(printf '%s' "$FP_T" | tr / -)
# Each row is <path>|<what the copy holds instead>|<the kind a refusal names>.
FP_KINDS=("$E2E_HOME|~|home" "projects/$FP_DH|projects/~|home" "$FP_T|\$TMPDIR|temp"
  "projects/$FP_DT|projects/\$TMPDIR|temp" "/private/var/folders/zq/k9other0000gn/T|\$TMPDIR|temp"
  "/var/folders/zq/k9other0000gn/T|\$TMPDIR|temp" "projects/-var-folders-zq-k9other0000gn-T|projects/\$TMPDIR|temp")
FP_ENDS=(. , ')' ']' : '`' ';' '>')
FP_EV="$E2E_REPO/.flow/factory/evidence/P5-1"
: > "$E2E_DIR/want.txt"
FP_N=0
for FP_KIND in "${FP_KINDS[@]}"; do
  IFS='|' read -r FP_P FP_NEW FP_WHAT <<< "$FP_KIND"
  for FP_END in "${FP_ENDS[@]}"; do
    printf 'in %s%s next\n' "$FP_P" "$FP_END" >> "$FP_EV/paths.txt"
    printf 'in %s%s next\n' "$FP_NEW" "$FP_END" >> "$E2E_DIR/want.txt"
  done
  FP_N=$((FP_N + 1))
  printf 'in %s' "$FP_P" > "$FP_EV/end-$FP_N.txt"
done
# A . followed by a character that continues a name starts the rest of a
# longer name, which is kept as it is.
for FP_P in "$FP_T.old/x" "/var/folders/zq/k9other0000gn/T.old/x" "projects/-var-folders-zq-k9other0000gn-T.old"; do
  printf 'in %s next\n' "$FP_P" | tee -a "$E2E_DIR/want.txt" >> "$FP_EV/paths.txt"
done
python3 - "$E2E_REPO/$FP_REC" "$E2E_HOME" "$FP_T" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
d["probes"]["P7"]["reason"] = "ran in %s. Then /var/folders/zq/k9other0000gn/T, and %s" % (sys.argv[2], sys.argv[3])
json.dump(d, open(sys.argv[1], "w"), indent=1)
PY
e2e_run_bin TMPDIR="$FP_T" bin/flow-factory.sh probe --export docs/flow-factory
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "$(cat "$E2E_DIR/want.txt")" "$(cat "$E2E_REPO/docs/flow-factory/evidence/P5-1/paths.txt" 2>&1)" \
  "the paths followed by each character"
FP_N=0
for FP_KIND in "${FP_KINDS[@]}"; do
  IFS='|' read -r FP_P FP_NEW FP_WHAT <<< "$FP_KIND"
  FP_N=$((FP_N + 1))
  e2e_expect_equal "in $FP_NEW" "$(cat "$E2E_REPO/docs/flow-factory/evidence/P5-1/end-$FP_N.txt" 2>&1)" \
    "$FP_P at the end of the text"
done
e2e_expect_equal 'ran in ~. Then $TMPDIR, and $TMPDIR' \
  "$(_fp_get "$E2E_REPO/docs/flow-factory/probes.json" 'd["probes"]["P7"]["reason"]' 2>&1)" "P7's reason in the copy"
e2e_describe "the same paths followed by each character, or ending it, in a file that is not text are refused and named"
if [ -d "$E2E_REPO/docs/flow-factory" ]; then rm -r "$E2E_REPO/docs/flow-factory"; fi
rm "$FP_EV/paths.txt" "$FP_EV"/end-*.txt
for FP_KIND in "${FP_KINDS[@]}"; do
  IFS='|' read -r FP_P FP_NEW FP_WHAT <<< "$FP_KIND"
  for FP_END in "${FP_ENDS[@]}" ''; do
    if [ -n "$FP_END" ]; then printf '\377\376%s%s\000' "$FP_P" "$FP_END"; else printf '\377\376%s' "$FP_P"; fi \
      > "$FP_EV/blob.bin"
    e2e_run_bin TMPDIR="$FP_T" bin/flow-factory.sh probe --export docs/flow-factory
    e2e_expect_equal "5" "$E2E_RC" "exit status for $FP_P followed by '${FP_END:-the end}' in a file that is not text"
    e2e_expect_line "FACTORY_REFUSED=export_${FP_WHAT}_path evidence/P5-1/blob.bin"
    if [ -d "$E2E_REPO/docs/flow-factory" ]; then rm -r "$E2E_REPO/docs/flow-factory"; fi
  done
done
rm -r "$FP_T"

_flow_test_begin "export: a home or temporary folder written in another case is rewritten or refused (X17)"
_fp_export_scenario fp-export-case "HOME and a TMPDIR under /tmp in lower and upper case, and another macOS per-user \
temporary folder ending in a lower-case t, as git writes it inside a config key name: in an evidence file each is \
rewritten, and in a file that is not text each is refused and named"
FP_T=$(mktemp -d /tmp/fp-tmpcase.XXXXXX)
fe_mask_random "$FP_T"
fe_mask_random "$E2E_ROOT"
FP_LOW() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }
FP_UP() { printf '%s' "$1" | tr '[:lower:]' '[:upper:]'; }
FP_KINDS=("$(FP_LOW "$E2E_HOME")/x|~/x|home" "$(FP_UP "$E2E_HOME")/x|~/x|home"
  "$(FP_LOW "$(printf '%s' "$E2E_HOME" | tr / -)")-x|~-x|home" "$(FP_UP "$FP_T")/x|\$TMPDIR/x|temp"
  "url./private/var/folders/zq/k9other0000gn/t/flow-x.insteadof|url.\$TMPDIR/flow-x.insteadof|temp"
  "-var-folders-zq-k9other0000gn-t-x|\$TMPDIR-x|temp")
FP_EV="$E2E_REPO/.flow/factory/evidence/P5-1"
: > "$E2E_DIR/want.txt"
for FP_KIND in "${FP_KINDS[@]}"; do
  IFS='|' read -r FP_P FP_NEW FP_WHAT <<< "$FP_KIND"
  printf 'in %s next\n' "$FP_P" >> "$FP_EV/paths.txt"
  printf 'in %s next\n' "$FP_NEW" >> "$E2E_DIR/want.txt"
done
e2e_run_bin TMPDIR="$FP_T" bin/flow-factory.sh probe --export docs/flow-factory
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "$(cat "$E2E_DIR/want.txt")" "$(cat "$E2E_REPO/docs/flow-factory/evidence/P5-1/paths.txt" 2>&1)" \
  "the paths in another case"
e2e_describe "the same paths in a file that is not text are refused and named"
if [ -d "$E2E_REPO/docs/flow-factory" ]; then rm -r "$E2E_REPO/docs/flow-factory"; fi
rm "$FP_EV/paths.txt"
for FP_KIND in "${FP_KINDS[@]}"; do
  IFS='|' read -r FP_P FP_NEW FP_WHAT <<< "$FP_KIND"
  printf '\377\376%s\000' "$FP_P" > "$FP_EV/blob.bin"
  e2e_run_bin TMPDIR="$FP_T" bin/flow-factory.sh probe --export docs/flow-factory
  e2e_expect_equal "5" "$E2E_RC" "exit status for $FP_P in a file that is not text"
  e2e_expect_line "FACTORY_REFUSED=export_${FP_WHAT}_path evidence/P5-1/blob.bin"
  if [ -d "$E2E_REPO/docs/flow-factory" ]; then rm -r "$E2E_REPO/docs/flow-factory"; fi
done
rm -r "$FP_T"

# More ways the copy can be wrong:
#   X18 the value of a credential variable the launch environment gives a
#       worker (AWS_BEARER_TOKEN_BEDROCK, ANTHROPIC_FOUNDRY_API_KEY,
#       ANTHROPIC_CUSTOM_HEADERS, or one header's value among several) is
#       copied, because only a fixed list of names is looked at; or a
#       variable that holds no credential (ANTHROPIC_MODEL, AWS_REGION), or
#       one the workers are not given, is refused
#   X19 an export that fails part way (a move refused) leaves the earlier
#       copy's evidence deleted, or a mix of the earlier copy and the new one;
#       or leaves its working folder beside the copy
#   X20 a part kept from an earlier run names the folder of the run that kept
#       it, or none; a part whose folder its entry no longer lists is copied
#       without that folder, or its path in the copy still points into the
#       runtime directory; or a part with no folder of its own, as an older
#       record holds, stops the export
#   X21 a credential written after a scheme word (Authorization: Bearer
#       <token>) is looked for only with the word, so the token alone, or the
#       header with the word in another case, is copied
#   X22 the password in a URL the workers are given (a proxy address with
#       user:password@, ANTHROPIC_BASE_URL) is never looked for, because the
#       variable's name holds none of the credential words
#   X23 a second interrupt while an interrupted export moves the earlier
#       evidence back leaves the copy without its evidence, and nothing says
#       which folder holds it

_flow_test_begin "export: the value of a credential variable the workers are given is refused (X18)"
_fp_export_scenario fp-export-launchenv "an evidence file holds the value of AWS_BEARER_TOKEN_BEDROCK, \
ANTHROPIC_FOUNDRY_API_KEY or ANTHROPIC_CUSTOM_HEADERS, which the launch environment gives every worker: each is \
refused naming the variable; one header's value from several is refused too; ANTHROPIC_MODEL, AWS_REGION and a \
token variable the workers are not given are copied"
FP_EV_FILE="$E2E_REPO/.flow/factory/evidence/P5-1/stream.jsonl"
cp "$FP_EV_FILE" "$E2E_DIR/stream.orig"
FP_N=0
for FP_VAR in AWS_BEARER_TOKEN_BEDROCK ANTHROPIC_FOUNDRY_API_KEY ANTHROPIC_CUSTOM_HEADERS; do
  FP_N=$((FP_N + 1))
  FP_VALUE="fplaunch-value-$FP_N$FP_N"
  cp "$E2E_DIR/stream.orig" "$FP_EV_FILE"
  printf 'echo %s\n' "$FP_VALUE" >> "$FP_EV_FILE"
  e2e_run_bin "$FP_VAR=$FP_VALUE" bin/flow-factory.sh probe --export docs/flow-factory
  e2e_expect_equal "5" "$E2E_RC" "exit status with $FP_VAR"
  e2e_expect_line "FACTORY_REFUSED=export_secret evidence/P5-1/stream.jsonl (value of $FP_VAR)"
  e2e_expect_no_out "$FP_VALUE"
  e2e_expect_equal "" "$(ls -A "$E2E_REPO/docs/flow-factory" 2>/dev/null)" "what the copy's directory holds after $FP_VAR"
done
e2e_describe "one header's value, written as a worker's request log writes it, from a variable holding two headers"
cp "$E2E_DIR/stream.orig" "$FP_EV_FILE"
printf '{"headers": {"x-fp-auth": "fpheader-value-77"}}\n' >> "$FP_EV_FILE"
e2e_run_bin "ANTHROPIC_CUSTOM_HEADERS=X-Fp-Auth: fpheader-value-77
X-Fp-Org: fp-org" bin/flow-factory.sh probe --export docs/flow-factory
e2e_expect_equal "5" "$E2E_RC" "exit status with a header's value"
e2e_expect_line "FACTORY_REFUSED=export_secret evidence/P5-1/stream.jsonl (value of ANTHROPIC_CUSTOM_HEADERS)"
e2e_expect_no_out "fpheader-value-77"
e2e_describe "the model, the region and a token variable the workers are not given are copied as they are"
cp "$E2E_DIR/stream.orig" "$FP_EV_FILE"
printf 'model claude-opus-5-5 region fp-region-east-1 other fpother-value-12\n' >> "$FP_EV_FILE"
e2e_run_bin ANTHROPIC_MODEL=claude-opus-5-5 AWS_REGION=fp-region-east-1 FP_OTHER_TOKEN=fpother-value-12 \
  bin/flow-factory.sh probe --export docs/flow-factory
e2e_expect_equal "0" "$E2E_RC" "exit status with values that are not credentials ($E2E_OUT)"
e2e_expect_equal "1" "$(grep -c 'claude-opus-5-5 region fp-region-east-1 other fpother-value-12' \
  "$E2E_REPO/docs/flow-factory/evidence/P5-1/stream.jsonl" 2>&1)" "the values in the copy"
e2e_describe "a worker's credential value in the record is removed from the copy, not refused"
rm -r "$E2E_REPO/docs/flow-factory"
cp "$E2E_DIR/stream.orig" "$FP_EV_FILE"
_fp_record_edit 'd["probes"]["P4"]["reason"] = "saw fplaunch-value-88"'
e2e_run_bin AWS_BEARER_TOKEN_BEDROCK=fplaunch-value-88 bin/flow-factory.sh probe --export docs/flow-factory
e2e_expect_equal "0" "$E2E_RC" "exit status with the value in the record ($E2E_OUT)"
e2e_expect_equal "saw [token removed]" "$(_fp_get "$E2E_REPO/docs/flow-factory/probes.json" 'd["probes"]["P4"]["reason"]')" \
  "P4's reason in the copy"

_flow_test_begin "export: an export that cannot finish leaves the earlier copy as it was (X19)"
_fp_export_scenario fp-export-partial "an earlier export is in docs/flow-factory, then the runtime record and evidence \
change; the next export cannot move anything into docs/flow-factory (the folder is read-only): refused with \
export_unwritable, the earlier record and evidence whole, and no working folder left in docs/. Where chflags exists, \
the earlier probes.json then cannot be replaced: the new evidence, already moved in, is moved back out and the \
earlier evidence back in. With nothing in the way the next export replaces the copy"
e2e_run_bin bin/flow-factory.sh probe --export docs/flow-factory
e2e_expect_equal "0" "$E2E_RC" "exit status of the earlier export ($E2E_OUT $E2E_ERR)"
FP_OUTDIR="$E2E_REPO/docs/flow-factory"
FP_OLD_SUM=$(cksum < "$FP_OUTDIR/probes.json")
FP_OLD_EV=$(cat "$FP_OUTDIR/evidence/P5-1/stream.jsonl")
printf 'a later line\n' >> "$E2E_REPO/.flow/factory/evidence/P5-1/stream.jsonl"
printf 'later\n' > "$E2E_REPO/.flow/factory/evidence/P5-1/later.txt"
_fp_record_edit 'd["probes"]["P4"]["reason"] = "checked again"'
# _fp_partial_kept <how> — the copy is still the earlier export's, and docs/
# holds nothing but the copy.
_fp_partial_kept() {
  fe_mask_output '\.flow-factory-export-[A-Za-z0-9_]+' .flow-factory-export-XXXXXXXX
  e2e_expect_equal "5" "$E2E_RC" "exit status $1 ($E2E_OUT $E2E_ERR)"
  e2e_expect_out "FACTORY_REFUSED=export_unwritable"
  e2e_expect_equal "$FP_OLD_SUM" "$(cksum < "$FP_OUTDIR/probes.json")" "the earlier record $1"
  e2e_expect_equal "$FP_OLD_EV|no" "$(cat "$FP_OUTDIR/evidence/P5-1/stream.jsonl" 2>&1)|$([ -e \
    "$FP_OUTDIR/evidence/P5-1/later.txt" ] && echo yes || echo no)" "the earlier evidence, without the later file, $1"
  e2e_expect_equal "flow-factory" "$(ls -A "$E2E_REPO/docs")" "what docs/ holds $1"
}
if [ "$(id -u)" = 0 ]; then
  e2e_describe "running as root, a read-only folder stops no move, so that case is not checked"
else
  chmod 555 "$FP_OUTDIR"
  e2e_run_bin bin/flow-factory.sh probe --export docs/flow-factory
  chmod 755 "$FP_OUTDIR"
  _fp_partial_kept "with the copy's folder read-only"
fi
if command -v chflags >/dev/null 2>&1; then
  chflags uchg "$FP_OUTDIR/probes.json"
  e2e_run_bin bin/flow-factory.sh probe --export docs/flow-factory
  chflags nouchg "$FP_OUTDIR/probes.json"
  _fp_partial_kept "with the earlier probes.json immutable"
else
  e2e_describe "no chflags here, so a probes.json that cannot be replaced is not checked"
fi
e2e_run_bin bin/flow-factory.sh probe --export docs/flow-factory
e2e_expect_equal "0" "$E2E_RC" "exit status with nothing in the way ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "checked again|yes" "$(_fp_get "$FP_OUTDIR/probes.json" 'd["probes"]["P4"]["reason"]')|$([ -e \
  "$FP_OUTDIR/evidence/P5-1/later.txt" ] && echo yes || echo no)" "the new record and evidence in the copy"
e2e_expect_equal "flow-factory" "$(ls -A "$E2E_REPO/docs")" "what docs/ holds after the export"

_flow_test_begin "export: a part kept from an earlier session exports that session's folder (X20)"
_fp_export_scenario fp-export-parts "P9's entry is evidence/P9-4 and lists only evidence/P9-3 as earlier, as the \
record of 2026-11-15 does; its auto parts were recorded in evidence/P9-2 and name it, its default parts name \
evidence/P9-4: the copy holds all three folders and each part's path points into the copy. A part naming a folder \
outside evidence/ is refused; a part with no folder of its own, as an older record holds, falls back to the folders \
its entry lists"
for FP_N in 2 3 4; do
  mkdir -p "$E2E_REPO/.flow/factory/evidence/P9-$FP_N"
  printf '{"session": %s}\n' "$FP_N" > "$E2E_REPO/.flow/factory/evidence/P9-$FP_N/hooks.jsonl"
done
FP_P9_EDITS="
for p in d['probes'].values(): p['evidence'] = ''
d['probes']['P5']['evidence'] = 'evidence/P5-1'
d['probes']['P9'].update(evidence='evidence/P9-4', evidence_history=['evidence/P9-3'], parts={
  'hook_mode_auto': {'result': 'go', 'reason': 'seen', 'evidence': 'evidence/P9-2'},
  'background_wake_auto': {'result': 'go', 'reason': 'woke', 'evidence': 'evidence/P9-2'},
  'hook_mode_default': {'result': 'go', 'reason': 'seen', 'evidence': 'evidence/P9-4'},
  'background_wake_default': {'result': 'go', 'reason': 'woke', 'evidence': 'evidence/P9-4'}})
"
_fp_record "$E2E_REPO/$FP_REC" "$FP_P9_EDITS" stamp
e2e_run_bin bin/flow-factory.sh probe --export docs/flow-factory
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
FP_OUTDIR="$E2E_REPO/docs/flow-factory"
e2e_expect_equal "P9-2 P9-3 P9-4" "$(cd "$FP_OUTDIR/evidence" 2>/dev/null && ls -d P9-* | xargs)" "P9's folders in the copy"
e2e_expect_equal '{"session": 2}' "$(cat "$FP_OUTDIR/evidence/P9-2/hooks.jsonl" 2>&1)" "the auto session's capture in the copy"
FP_PART_EV='" ".join("%s=%s" % (k, v.get("evidence")) for k, v in sorted(d["probes"]["P9"]["parts"].items()))'
e2e_expect_equal "background_wake_auto=docs/flow-factory/evidence/P9-2 \
background_wake_default=docs/flow-factory/evidence/P9-4 hook_mode_auto=docs/flow-factory/evidence/P9-2 \
hook_mode_default=docs/flow-factory/evidence/P9-4" "$(_fp_get "$FP_OUTDIR/probes.json" "$FP_PART_EV")" \
  "each part's folder in the copy"
e2e_run_bin bin/flow-factory.sh probe --verify-record "$FP_OUTDIR/probes.json"
e2e_expect_equal "0" "$E2E_RC" "the copy passes --verify-record ($E2E_OUT)"
e2e_describe "a part naming a folder outside evidence/ is refused and the earlier copy is kept"
_fp_record "$E2E_REPO/$FP_REC" "$FP_P9_EDITS
d['probes']['P9']['parts']['hook_mode_auto']['evidence'] = '../outside'" stamp
e2e_run_bin bin/flow-factory.sh probe --export docs/flow-factory
e2e_expect_equal "5" "$E2E_RC" "exit status for a part outside evidence/"
e2e_expect_line "FACTORY_REFUSED=export_evidence_outside (P9/hook_mode_auto ../outside)"
e2e_expect_equal "P9-2 P9-3 P9-4" "$(cd "$FP_OUTDIR/evidence" 2>/dev/null && ls -d P9-* | xargs)" \
  "P9's folders in the copy after the refusal"
e2e_describe "parts with no folder of their own fall back to the folders the entry lists"
_fp_record "$E2E_REPO/$FP_REC" "$FP_P9_EDITS
for v in d['probes']['P9']['parts'].values(): v.pop('evidence')" stamp
e2e_run_bin bin/flow-factory.sh probe --export docs/flow-factory
e2e_expect_equal "0" "$E2E_RC" "exit status for parts without a folder ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "P9-3 P9-4" "$(cd "$FP_OUTDIR/evidence" 2>/dev/null && ls -d P9-* | xargs)" \
  "P9's folders in the copy: the entry's own and the one it lists"

_flow_test_begin "export: the credential after a header's scheme word is refused alone and in another case (X21)"
_fp_export_scenario fp-export-header-scheme "ANTHROPIC_CUSTOM_HEADERS holds Authorization: Bearer <token>, which the \
launch environment gives every worker: an evidence file holding the token alone, or the header in lower case, is \
refused naming the variable, and nothing is copied"
FP_EV_FILE="$E2E_REPO/.flow/factory/evidence/P5-1/stream.jsonl"
cp "$FP_EV_FILE" "$E2E_DIR/stream.orig"
for FP_FORM in 'token=fpbearer-value-4242' 'authorization: bearer fpbearer-value-4242'; do
  cp "$E2E_DIR/stream.orig" "$FP_EV_FILE"
  printf '%s\n' "$FP_FORM" >> "$FP_EV_FILE"
  e2e_run_bin "ANTHROPIC_CUSTOM_HEADERS=Authorization: Bearer fpbearer-value-4242" \
    bin/flow-factory.sh probe --export docs/flow-factory
  e2e_expect_equal "5" "$E2E_RC" "exit status with $FP_FORM in the evidence"
  e2e_expect_line "FACTORY_REFUSED=export_secret evidence/P5-1/stream.jsonl (value of ANTHROPIC_CUSTOM_HEADERS)"
  e2e_expect_no_out "fpbearer-value-4242"
  e2e_expect_equal "" "$(ls -A "$E2E_REPO/docs/flow-factory" 2>/dev/null)" "what the copy's directory holds"
done

_flow_test_begin "export: the password in a URL the workers are given is refused (X22)"
_fp_export_scenario fp-export-url-password "HTTPS_PROXY, all_proxy and ANTHROPIC_BASE_URL hold an address with \
user:password@, which the launch environment gives every worker: an evidence file holding the address, or the \
password alone, is refused naming the variable; a proxy address with no password is copied as it is"
FP_EV_FILE="$E2E_REPO/.flow/factory/evidence/P5-1/stream.jsonl"
cp "$FP_EV_FILE" "$E2E_DIR/stream.orig"
for FP_VAR in HTTPS_PROXY all_proxy ANTHROPIC_BASE_URL; do
  for FP_FORM in "connect via http://fpuser:fpproxy-pass-5150@proxy.example:3128 failed" "pw fpproxy-pass-5150"; do
    cp "$E2E_DIR/stream.orig" "$FP_EV_FILE"
    printf '%s\n' "$FP_FORM" >> "$FP_EV_FILE"
    e2e_run_bin "$FP_VAR=http://fpuser:fpproxy-pass-5150@proxy.example:3128" \
      bin/flow-factory.sh probe --export docs/flow-factory
    e2e_expect_equal "5" "$E2E_RC" "exit status with $FP_VAR and '$FP_FORM' in the evidence"
    e2e_expect_line "FACTORY_REFUSED=export_secret evidence/P5-1/stream.jsonl (password in $FP_VAR)"
    e2e_expect_no_out "fpproxy-pass-5150"
    e2e_expect_equal "" "$(ls -A "$E2E_REPO/docs/flow-factory" 2>/dev/null)" "what the copy's directory holds"
  done
done
e2e_describe "a proxy address with no password is copied as it is"
cp "$E2E_DIR/stream.orig" "$FP_EV_FILE"
printf 'connect via http://proxy.example:3128 failed\n' >> "$FP_EV_FILE"
e2e_run_bin "HTTPS_PROXY=http://proxy.example:3128" bin/flow-factory.sh probe --export docs/flow-factory
e2e_expect_equal "0" "$E2E_RC" "exit status with a proxy address with no password ($E2E_OUT)"
e2e_expect_equal "1" "$(grep -c 'connect via http://proxy.example:3128 failed' \
  "$E2E_REPO/docs/flow-factory/evidence/P5-1/stream.jsonl" 2>&1)" "the address in the copy"

# X24 The export rewrites the home but not the local account's name, which
# ls -l, stat, id and whoami print, so it is published when it differs from
# the GitHub login the record already shows.
_flow_test_begin "export: the local account's name is written as [user], and the record's repository owner is kept (X24)"
_fp_export_scenario fp-export-account "with USER and LOGNAME fpacct-x, an evidence line from ls -l naming fpacct-x is exported with [user] in its place, fpacct-xy and fpacct-x.old are kept, and the sandbox owner danielbentes the record names is kept"
printf 'drwxr-xr-x  3 fpacct-x  staff  96 Nov 16 10:00 work\nfpacct-xy fpacct-x.old\ndanielbentes/flow-factory-sandbox\n' \
  > "$E2E_REPO/.flow/factory/evidence/P5-1/ls.txt"
e2e_run_bin USER=fpacct-x LOGNAME=fpacct-x bin/flow-factory.sh probe --export docs/flow-factory
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "drwxr-xr-x  3 [user]  staff  96 Nov 16 10:00 work
fpacct-xy fpacct-x.old
danielbentes/flow-factory-sandbox" "$(cat "$E2E_REPO/docs/flow-factory/evidence/P5-1/ls.txt")" "the exported ls.txt"
e2e_describe "the same name in a file that is not text is refused, as it cannot be rewritten there"
printf 'owner\377 fpacct-x\n' > "$E2E_REPO/.flow/factory/evidence/P5-1/blob.bin"
e2e_run_bin USER=fpacct-x LOGNAME=fpacct-x bin/flow-factory.sh probe --export docs/flow-factory
e2e_expect_equal "5" "$E2E_RC" "exit status"
e2e_expect_out "export_account_name"

# X25 The export looks for the credential values set in its own
# environment, so a value the probes ran with and the export's shell lacks
# (a gateway token set for the probe session only) is never looked for.
_flow_test_begin "export: evidence holding a credential value the probe ran with is refused, although the export's environment lacks it (X25)"
_fp_runner_scenario fp-export-cred-unset "a probe --launch with ANTHROPIC_AUTH_TOKEN set writes its value into its evidence and is killed at its limit: the scan made when the entry is recorded flags the folder by kind, holds no value, and an export run without the variable is refused naming the folder"
FP_GATEWAY="fp-gateway-token-0123456789"
printf 'sleep 30\n' > "$E2E_BIN/claude-behaviour"
printf 'mkdir -p %q && printf "%%s\\n" %q > %q\n' "$E2E_REPO/.flow/factory/evidence/P5-1" "$FP_GATEWAY" \
  "$E2E_REPO/.flow/factory/evidence/P5-1/worker-note.txt" > "$E2E_BIN/claude-script"
e2e_run_bin ANTHROPIC_AUTH_TOKEN="$FP_GATEWAY" bin/flow-factory.sh probe --launch P5 --group platform --prompt-file "$E2E_DIR/prompt.txt" --max-budget-usd 0.5 --timeout-seconds 3 --kill-after-seconds 1
e2e_expect_equal "0" "$E2E_RC" "exit status of the launch ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "evidence/P5-1 value of ANTHROPIC_AUTH_TOKEN no" "$(_fp_get "$E2E_REPO/.flow/factory/credential-scan.json" '" ".join("%s %s" % kv for kv in sorted(d.items())) + (" yes" if "'"$FP_GATEWAY"'" in open("'"$E2E_REPO/.flow/factory/credential-scan.json"'").read() else " no")')" \
  "the scan's folders and kinds, and whether the value is in the scan file"
e2e_run_bin bin/flow-factory.sh probe --export docs/flow-factory
e2e_expect_equal "5" "$E2E_RC" "exit status of the export without the variable"
e2e_expect_out "FACTORY_REFUSED=export_secret evidence/P5-1 (value of ANTHROPIC_AUTH_TOKEN, found when the probe recorded it)"
e2e_expect_equal "no" "$([ -e "$E2E_REPO/docs/flow-factory/probes.json" ] && echo yes || echo no)" "a copy was written"

_flow_test_begin "export: an interrupt while an interrupted export moves the earlier evidence back names its folder (X23)"
_fp_export_scenario fp-export-undo-interrupt "an earlier export is in docs/flow-factory; the next export is \
interrupted just before it replaces probes.json, after its evidence was moved in, and again as it moves the \
earlier evidence back (the inject fixture raises KeyboardInterrupt at both moves): docs/flow-factory keeps the \
earlier probes.json, and stderr names the folder that holds the earlier evidence, which holds it whole"
e2e_run_bin bin/flow-factory.sh probe --export docs/flow-factory
e2e_expect_equal "0" "$E2E_RC" "exit status of the earlier export ($E2E_OUT $E2E_ERR)"
FP_OUTDIR="$E2E_REPO/docs/flow-factory"
FP_OLD_SUM=$(cksum < "$FP_OUTDIR/probes.json")
FP_OLD_EV=$(cat "$FP_OUTDIR/evidence/P5-1/stream.jsonl")
printf 'a later line\n' >> "$E2E_REPO/.flow/factory/evidence/P5-1/stream.jsonl"
_fp_record_edit 'd["probes"]["P4"]["reason"] = "checked again"'
_fp_inject 'rename */.flow-factory-export-*/probes.json */docs/flow-factory/probes.json' \
  'rename */.flow-factory-export-*/earlier-evidence */docs/flow-factory/evidence'
e2e_run_bin bin/flow-factory.sh probe --export docs/flow-factory
FP_KEPT=$(printf '%s\n' "$E2E_ERR" | sed -n 's/^PROBE_EXPORT_EARLIER_EVIDENCE=//p')
fe_mask_output '\.flow-factory-export-[A-Za-z0-9_]+' .flow-factory-export-XXXXXXXX
e2e_expect_err "KeyboardInterrupt"
e2e_expect_equal "$FP_OLD_SUM" "$(cksum < "$FP_OUTDIR/probes.json")" "the earlier record in the copy"
e2e_expect_equal "$FP_OLD_EV" "$(if [ -n "$FP_KEPT" ]; then cat "$FP_KEPT/P5-1/stream.jsonl" 2>&1; \
  else echo "no folder named"; fi)" "the earlier evidence in the folder stderr names"

# The probe records results for this repository's factory epic: the phase
# issues its deferred checks name and the journal that approves the sandbox
# are this repository's.
#   J1 a probe in a repository without the epic's journal records results that
#      name this repository's issues; or reading a record, or the help, is
#      refused there too
#   J2 journal-dir.sh getting no answer is refused as not_this_epic, saying
#      the repository holds no epic journal, which nothing showed

_flow_test_begin "probe: without the epic's decision journal a probe records nothing (J1)"
_fp_runner_scenario fp-epic-nojournal "the scratch repository has no .decisions/issue-353.md: --launch and --skip are refused with not_this_epic and nothing is started or written; --verify-record and --help still answer"
rm -f "$E2E_REPO/.decisions/issue-353.md"
e2e_run_bin bin/flow-factory.sh probe --launch P5 --group platform --prompt-file "$E2E_DIR/prompt.txt" --max-budget-usd 1 --timeout-seconds 10
e2e_expect_equal "5" "$E2E_RC" "exit status for --launch"
e2e_expect_out "FACTORY_REFUSED=not_this_epic"
e2e_expect_equal "0" "$(_fp_launches)" "claude -p starts"
e2e_expect_equal "no" "$([ -e "$E2E_REPO/$FP_REC" ] && echo yes || echo no)" "a record was written"
e2e_run_bin bin/flow-factory.sh probe --skip P8 --reason r --fallback f
e2e_expect_equal "5" "$E2E_RC" "exit status for --skip"
e2e_expect_out "FACTORY_REFUSED=not_this_epic"
mkdir -p "$E2E_DIR/rec"
_fp_record "$E2E_DIR/rec/probes.json" '' stamp
e2e_run_bin bin/flow-factory.sh probe --verify-record "$E2E_DIR/rec/probes.json"
e2e_expect_equal "0" "$E2E_RC" "exit status for --verify-record ($E2E_OUT)"
e2e_run_bin bin/flow-factory.sh probe --help
e2e_expect_equal "0" "$E2E_RC" "exit status for --help"
e2e_expect_out "synaptiai/synapti-marketplace"
e2e_expect_out "issue-353.md"
e2e_describe "with the journal back, --launch runs"
_fp_epic_journal
e2e_run_bin bin/flow-factory.sh probe --launch P5 --group platform --prompt-file "$E2E_DIR/prompt.txt" --max-budget-usd 1 --timeout-seconds 10
e2e_expect_equal "0" "$E2E_RC" "exit status for --launch with the journal ($E2E_OUT)"
e2e_expect_equal "1" "$(_fp_launches)" "claude -p starts with the journal"

_flow_test_begin "probe: a journal-dir.sh that gets no answer is refused as unreadable, never as another epic's repository (J2)"
_fp_runner_scenario fp-epic-journal-no-answer "journal-dir.sh, replaced in a copy of the plugin, sleeps past \
--call-timeout-seconds 3: probe --launch is refused with journal_dir_unreadable naming the call that did not answer, \
never not_this_epic, and nothing is started or written"
e2e_plugin_copy bin/journal-dir.sh "#!/bin/bash
exec sleep 30"
e2e_run_bin bin/flow-factory.sh probe --launch P5 --group platform --prompt-file "$E2E_DIR/prompt.txt" \
  --max-budget-usd 1 --timeout-seconds 10 --call-timeout-seconds 3
e2e_expect_equal "5" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_line "FACTORY_REFUSED=journal_dir_unreadable (journal-dir.sh did not answer (timed out after 3 s))"
e2e_expect_no_out "not_this_epic"
e2e_expect_equal "0 no" "$(_fp_launches) $([ -e "$E2E_REPO/$FP_REC" ] && echo yes || echo no)" \
  "claude -p starts and a record written"

# probe --skip records a probe the person decided not to run.
#
# Ways it can be wrong, written down before the checks:
#   K1 it records anything but not_run, or writes the group's keyed_on or
#      ran_at (a skipped probe ran against no tool versions, and the
#      github_write group's real values would be lost)
#   K2 it skips any probe, so a probe that must run could be skipped instead;
#      or it accepts no reason or fallback
_fp_skip_scenario() {
  e2e_new "$1"
  e2e_describe "$2"
  e2e_repo main
  _fp_link_user_site
  _fp_epic_journal
  mkdir -p "$E2E_REPO/.flow/factory"
  _fp_record "$E2E_REPO/.flow/factory/probes.json" "$3"
}

_flow_test_begin "skip: P8 is recorded not_run with the person's reason and fallback, and no group changes (K1)"
_fp_skip_scenario fp-skip-p8 "P8 is skipped by the person's decision: not_run, reason and fallback kept, the github_write group's keyed values unchanged" 'del d["probes"]["P8"]; d["groups"]["github_write"] = {"keyed_on": {"sandbox": "danielbentes/flow-factory-sandbox"}, "ran_at": "2026-11-12T21:25:42Z"}'
FP_GROUPS_BEFORE=$(_fp_get "$E2E_REPO/.flow/factory/probes.json" 'd["groups"]')
e2e_run_bin bin/flow-factory.sh probe --skip P8 --reason "no second GitHub account to edit as" --fallback "comments from unknown editors are treated as untrusted"
e2e_expect_equal "0" "$E2E_RC" "exit status"
e2e_expect_out "PROBE_SKIP=P8"
e2e_expect_equal "not_run|no second GitHub account to edit as|comments from unknown editors are treated as untrusted|github_write|False" "$(_fp_get "$E2E_REPO/.flow/factory/probes.json" '"|".join(str(x) for x in (d["probes"]["P8"]["result"], d["probes"]["P8"]["reason"], d["probes"]["P8"]["fallback"], d["probes"]["P8"]["group"], d["probes"]["P8"]["stand_in"]))')" "P8's entry"
e2e_expect_equal "$FP_GROUPS_BEFORE" "$(_fp_get "$E2E_REPO/.flow/factory/probes.json" 'd["groups"]')" "the groups after the skip"
e2e_expect_equal "ok" "$(_fp_schema_valid "$E2E_REPO/.flow/factory/probes.json")" "schema"

_flow_test_begin "skip: only P8 can be skipped, and a reason and fallback are required (K2)"
_fp_skip_scenario fp-skip-other "skipping P3, or P8 without a reason or fallback, is refused and the record is unchanged" ''
FP_REC_BEFORE=$(cat "$E2E_REPO/.flow/factory/probes.json")
e2e_run_bin bin/flow-factory.sh probe --skip P3 --reason "r" --fallback "f"
e2e_expect_equal "2" "$E2E_RC" "exit status for P3"
e2e_run_bin bin/flow-factory.sh probe --skip P8 --fallback "f"
e2e_expect_equal "2" "$E2E_RC" "exit status without a reason"
e2e_run_bin bin/flow-factory.sh probe --skip P8 --reason "r"
e2e_expect_equal "2" "$E2E_RC" "exit status without a fallback"
e2e_expect_equal "$FP_REC_BEFORE" "$(cat "$E2E_REPO/.flow/factory/probes.json")" "the record after the refusals"

# The phase 1a changes to the probe command (#354, task T10): the probe lock,
# re-recording the interpreter, `probe --environment` without --sandbox, the
# factory_path pointer, and P5's engine_charge part.
#
# Ways it can be wrong, written down before the checks:
#   PR1 `probe --environment` still demands --sandbox, or without it and
#       with an origin that names no GitHub repository still reads the
#       Keychain token and sends the token check's writes, or records a
#       sandbox it was never given (a record the schema refuses)
#   PR2 the interpreter is re-recorded without a person: a run with no
#       controlling terminal replaces a recorded interpreter with another, or
#       a person at a terminal who does not type probe still gets it
#       replaced; or a first recording (no interpreter yet) needs a terminal
#   PR3 factory_path is not recorded, or the pointer under the git common
#       directory is not written; or the probe schema's pattern for it refuses
#       the ~ form probe --export writes, so a record whose factory directory
#       is under the home cannot be exported
#   PR4 probes still take F/.lock, the engine's lock, so a long probe blocks
#       `next`
#   PR5 engine_charge is go when the engine's charge double counts (a resumed
#       run charged the whole session's total), or is judged from runs that
#       cannot be compared

# Without --sandbox the token check goes to the main checkout's origin (plan
# 1c B9 step 5); a local origin names no GitHub repository, so it is not run.
_fp_no_sandbox_reason() {
  printf 'origin-not-github (the main checkout'"'"'s origin %s names no single GitHub repository; flow-factory.sh probe --environment --sandbox <owner/repo> sends the token check there)' "$1"
}

_flow_test_begin "environment: probe --environment without --sandbox and with a local origin records the group and leaves the token check not_run (PR1)"
_fp_env_scenario fp-env-no-sandbox "probe --environment with no --sandbox, the origin a local path: exit 0; P3's worker token part is not_run naming the origin, its other parts run; the Keychain is not read, no request reaches the stub API, no sandbox is keyed and the record validates"
e2e_run_bin bin/flow-factory.sh probe --environment --github-api "$(e2e_stub_url api)" --only P3
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "not_run|$(_fp_no_sandbox_reason "$E2E_DIR/origin.git")" \
  "$(_fp_get "$E2E_REPO/$FP_REC" '"|".join((d["probes"]["P3"]["parts"]["worker_token"]["result"], d["probes"]["P3"]["parts"]["worker_token"]["reason"]))')" \
  "the worker token part"
e2e_expect_equal "go go" "$(_fp_get "$E2E_REPO/$FP_REC" '" ".join(d["probes"]["P3"]["parts"][k]["result"] for k in ("gh_auth_status", "git_push_local"))')" \
  "two of P3's other parts"
e2e_expect_equal "" "$(cat "$E2E_BIN/security-calls.log" 2>/dev/null)" "Keychain lookups"
e2e_expect_equal "0" "$(e2e_stub_requests api)" "requests to the stub API"
e2e_expect_equal "absent" "$(_fp_get "$E2E_REPO/$FP_REC" '"present" if "sandbox" in d["groups"]["environment"]["keyed_on"] else "absent"')" "keyed_on sandbox"
e2e_expect_equal "ok" "$(_fp_schema_valid "$E2E_REPO/$FP_REC")" "the record validates against the schema"
_fp_env_after
e2e_describe "--launch-context from an ordinary shell without --sandbox prints a plist and cron line with no --sandbox"
e2e_run_bin bin/flow-factory.sh probe --environment --launch-context
e2e_expect_equal "0" "$E2E_RC" "exit status of the printing call ($E2E_OUT $E2E_ERR)"
e2e_expect_out "run --watch --scheduled --no-merge"
e2e_expect_no_out "None"
e2e_expect_no_out "--sandbox"

# Plan 1c B9: P3 reads the Keychain item the user setting
# flow.factory.worker.ghTokenKeychainService names, and nothing when it is
# unset; without --sandbox it sends the token check to the main checkout's
# origin; the record keys the group on the token's sha256 prefix, and an
# environment run that leaves P3 out keeps it.
#
# Ways it can be wrong, written down before the checks:
#   T1 P3 reads a fixed Keychain service, so the token workers get (the
#      setting's) is not the one P3 checked
#   T2 with the setting unset P3 still reads some Keychain item, or records
#      the token part go
#   T3 without --sandbox the token check is still not run, or goes somewhere
#      other than the origin's repository, or with another token
#   T4 an environment run without P3 drops the fingerprint (merge_group
#      replaces the group's keyed_on), so every launch is refused unchecked
#   T5 another probe than P3 is stamped with the fingerprint, so a new token
#      makes P7, P11 or P15 stale

_flow_test_begin "environment: P3 reads the Keychain service the setting names (SB-P3; T1, T2)"
_fp_env_scenario fp-env-token-service "the setting names svc-b and the Keychain stand-in answers token B only for svc-b: P3 records B's prefix; with the setting unset, the token part is not_run and the Keychain is not read"
FP_TOKEN_B="fp-fixture-token-b-0f3a9c"
printf '%s\n' "$FP_TOKEN_B" > "$E2E_BIN/security-token"
printf 'svc-b\n' > "$E2E_BIN/security-service"
e2e_user_settings '{"flow": {"factory": {"worker": {"ghTokenKeychainService": "svc-b"}}}}'
_fp_env_run -- --only P3
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "go $(_fp_token_fp "$FP_TOKEN_B")" "$(_fp_get "$E2E_REPO/$FP_REC" \
  '"%s %s" % (d["probes"]["P3"]["parts"]["worker_token"]["result"], d["groups"]["environment"]["keyed_on"].get("worker_token_sha256"))')" \
  "the token part and the recorded prefix"
e2e_expect_equal "find-generic-password -s svc-b -w" "$(cat "$E2E_BIN/security-calls.log")" "the Keychain lookup"
e2e_expect_equal "Bearer $FP_TOKEN_B" "$(_fp_stub_bearers)" "every request carries token B"
e2e_expect_equal "" "$(grep -rlF "$FP_TOKEN_B" "$E2E_REPO/.flow" 2>/dev/null)" "files under .flow holding token B"
_fp_env_after
e2e_describe "the setting unset: the token part is not_run naming the setting, the Keychain is not read, no request is sent, and the group's keyed_on holds no prefix"
: > "$E2E_BIN/security-calls.log"
e2e_user_settings '{}'
FP_REQ_BEFORE=$(e2e_stub_requests api)
_fp_env_run -- --only P3
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "not_run|token-service-unset (flow.factory.worker.ghTokenKeychainService is not set in the user settings)" \
  "$(_fp_get "$E2E_REPO/$FP_REC" '"|".join((d["probes"]["P3"]["parts"]["worker_token"]["result"], d["probes"]["P3"]["parts"]["worker_token"]["reason"]))')" \
  "the worker token part"
e2e_expect_equal "" "$(cat "$E2E_BIN/security-calls.log")" "Keychain lookups"
e2e_expect_equal "$FP_REQ_BEFORE" "$(e2e_stub_requests api)" "requests to the stub API"
e2e_expect_equal "absent absent" "$(_fp_get "$E2E_REPO/$FP_REC" \
  '" ".join("present" if k in x else "absent" for k, x in (("worker_token_sha256", d["groups"]["environment"]["keyed_on"]), ("facts", d["probes"]["P3"])))')" \
  "the group's prefix and P3's facts"

_flow_test_begin "environment: without --sandbox the token check goes to the origin's repository (SB-P4; T3)"
_fp_env_scenario fp-env-token-origin "probe --environment with no --sandbox; the main checkout's origin is https://github.com/flow-e2e/target.git, which the scratch HOME's git config sends to the local bare origin: the GET and the three writes go to flow-e2e/target on the stub API with the Keychain token, all three writes get 403, and the token part is go" \
  '{"replies": [{"status": 200, "body": {"full_name": "flow-e2e/target"}}, {"status": 403, "body": {"message": "Resource not accessible by personal access token"}}]}'
(cd "$E2E_REPO" && command git remote set-url origin https://github.com/flow-e2e/target.git \
  && HOME="$E2E_HOME" GIT_CONFIG_GLOBAL="$E2E_HOME/.gitconfig" command git config --global "url.$E2E_DIR/origin.git.insteadOf" https://github.com/flow-e2e/target.git) \
  || _flow_assert_fail "$E2E_NAME: could not point origin at the GitHub address"
FP_CONFIG_BEFORE=$(cksum < "$E2E_REPO/.git/config")
fe_mask_text "$FP_CONFIG_BEFORE" '<checksum> <size>'
e2e_run_bin bin/flow-factory.sh probe --environment --github-api "$(e2e_stub_url api)" --only P3
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "GET /repos/flow-e2e/target
POST /repos/flow-e2e/target/labels
POST /repos/flow-e2e/target/pulls
PUT /repos/flow-e2e/target/contents/flow-factory-probe-write-check.txt" "$(_fp_stub_calls)" "the requests the stub API received"
e2e_expect_equal "Bearer $FP_KEYCHAIN_VALUE" "$(_fp_stub_bearers)" "every request carries the Keychain token"
e2e_expect_equal "go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P3"]["parts"]["worker_token"]["result"]')" "the token part"
e2e_expect_equal "{\"repo\": \"flow-e2e/target\", \"api\": \"$(e2e_stub_url api)\"}" \
  "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P3"]["facts"]["worker_token"]')" "P3's facts.worker_token"
e2e_expect_equal "absent" "$(_fp_get "$E2E_REPO/$FP_REC" '"present" if "sandbox" in d["groups"]["environment"]["keyed_on"] else "absent"')" "keyed_on sandbox"
e2e_expect_equal "ok" "$(_fp_schema_valid "$E2E_REPO/$FP_REC")" "the record validates against the schema"
_fp_env_after

_flow_test_begin "environment: a run without P3 keeps the token prefix, and only P3 is stamped with it (SB-P5; T4, T5)"
_fp_env_scenario fp-env-token-carry "P3 records the token's prefix, then probe --environment --only P7: the group's keyed_on still holds the prefix, P7's stamp has none, and no probe is stale"
_fp_env_run -- --only P3
e2e_expect_equal "0" "$E2E_RC" "exit status of the P3 run ($E2E_OUT $E2E_ERR)"
_fp_env_run -- --only P7
e2e_expect_equal "0" "$E2E_RC" "exit status of the P7 run ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "$(_fp_token_fp "$FP_KEYCHAIN_VALUE") absent" "$(_fp_get "$E2E_REPO/$FP_REC" \
  '"%s %s" % (d["groups"]["environment"]["keyed_on"].get("worker_token_sha256"), "present" if "worker_token_sha256" in d["probes"]["P7"]["keyed_on"] else "absent")')" \
  "the group's prefix after the P7 run, and P7's stamp"
e2e_expect_equal "[]" "$(cd "$E2E_REPO" && "$FP_DETACH_PY" -I -c 'import json, sys; sys.path.insert(0, sys.argv[1]); import _flow_factory as ff; d = json.load(open(sys.argv[2])); print(json.dumps(ff.stale_probes(d, d["probes"])))' "$E2E_ACTIVE_PLUGIN/bin" "$E2E_REPO/$FP_REC")" \
  "stale probes"
_fp_env_after

# _fp_detached_env [probe arguments] — probe --environment --only P15 run
# through detach.py, so it has no controlling terminal even when the suite
# runs in one.
_fp_detached_env() {
  _e2e_exec "$FP_DETACH_PY" "$FP_FIXTURES/detach.py" "$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh" probe --environment \
    --sandbox "$FP_SANDBOX" --github-api "$(e2e_stub_url api)" --only P15 "$@"
}

_flow_test_begin "environment: another interpreter is recorded over a recorded one only from a terminal where the person types probe (PR2)"
_fp_env_scenario fp-env-rerecord "the record names /opt/python/bin/python3.14, which is not the interpreter the wrapper resolves"
mkdir -p "$E2E_REPO/.flow/factory"
_fp_record "$E2E_REPO/$FP_REC" "d['groups']['environment']['keyed_on']['interpreter'] = d['interpreter']" stamp
FP_SUM=$(cksum < "$E2E_REPO/$FP_REC")
e2e_describe "(a) with no controlling terminal: exit 5 with the needs-terminal refusal, and the record is unchanged"
_fp_detached_env
e2e_expect_equal "5" "$E2E_RC" "exit status with no terminal ($E2E_OUT $E2E_ERR)"
e2e_expect_line "FACTORY_REFUSED=interpreter_rerecord_needs_terminal next: run flow-factory.sh probe --environment in a terminal"
e2e_expect_equal "$FP_SUM" "$(cksum < "$E2E_REPO/$FP_REC")" "the record after the refusal"
e2e_describe "(b) at a terminal where the person types no: exit 5, and the record is unchanged"
fe_person_terminal nope "$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh" probe --environment --sandbox "$FP_SANDBOX" \
  --github-api "$(e2e_stub_url api)" --only P15
e2e_expect_equal "5" "$E2E_RC" "exit status after typing nope ($E2E_OUT)"
e2e_expect_out "type probe to re-record the interpreter /opt/python/bin/python3.14 -> "
e2e_expect_out "FACTORY_REFUSED=interpreter_rerecord_not_confirmed"
e2e_expect_equal "$FP_SUM" "$(cksum < "$E2E_REPO/$FP_REC")" "the record after the unconfirmed prompt"
e2e_describe "(c) at a terminal where the person types probe, with --only P15: exit 5 with only_versions_moved naming the recorded interpreter, since a partial run may not restamp the group (design-step E-20), and the record is unchanged"
fe_person_terminal probe "$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh" probe --environment --sandbox "$FP_SANDBOX" \
  --github-api "$(e2e_stub_url api)" --only P15
e2e_expect_equal "5" "$E2E_RC" "exit status after typing probe with --only ($E2E_OUT)"
e2e_expect_out "FACTORY_REFUSED=only_versions_moved "
e2e_expect_out " record.interpreter=/opt/python/bin/python3.14->"
e2e_expect_equal "$FP_SUM" "$(cksum < "$E2E_REPO/$FP_REC")" "the record after the --only refusal"
e2e_describe "(c2) a full probe --environment at a terminal where the person types probe: exit 0, and the record names the resolved interpreter"
fe_person_terminal probe "$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh" probe --environment --sandbox "$FP_SANDBOX" \
  --github-api "$(e2e_stub_url api)"
e2e_expect_equal "0" "$E2E_RC" "exit status after typing probe ($E2E_OUT)"
FP_INTERP=$(_fp_get "$E2E_REPO/$FP_REC" 'd["interpreter"]')
e2e_expect_equal "$(python3 -c 'import os, sys; print(os.path.realpath(sys.argv[1]))' "$(fe_python)")" "$FP_INTERP" "the recorded interpreter"
e2e_expect_equal "$FP_INTERP" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["groups"]["environment"]["keyed_on"]["interpreter"]')" "keyed_on interpreter"
e2e_describe "(d) again with no terminal, now that the record names the same interpreter: exit 0"
_fp_detached_env
e2e_expect_equal "0" "$E2E_RC" "exit status with the same interpreter and no terminal ($E2E_OUT $E2E_ERR)"
_fp_env_after

_flow_test_begin "environment: a first interpreter is recorded with no terminal (PR2)"
_fp_env_scenario fp-env-first-interp "the record holds no interpreter; probe --environment runs with no controlling terminal: exit 0 and the interpreter is recorded"
mkdir -p "$E2E_REPO/.flow/factory"
_fp_record "$E2E_REPO/$FP_REC" "del d['interpreter']" stamp
_fp_detached_env
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "$(python3 -c 'import os, sys; print(os.path.realpath(sys.argv[1]))' "$(fe_python)")" "$(_fp_get "$E2E_REPO/$FP_REC" 'd.get("interpreter")')" "the recorded interpreter"
_fp_env_after

_flow_test_begin "environment: probe --environment records factory_path and the pointer beside the git common directory (PR3)"
_fp_env_scenario fp-env-factory-path "after probe --environment, the record's factory_path is the factory directory and <git common dir>/flow-factory-path holds it with one newline"
_fp_env_run -- --only P15
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
FP_COMMON=$(cd "$E2E_REPO" && command git rev-parse --path-format=absolute --git-common-dir)
FP_F="$(dirname "$FP_COMMON")/.flow/factory"
e2e_expect_equal "$FP_F" "$(_fp_get "$E2E_REPO/$FP_REC" 'd.get("factory_path")')" "factory_path"
e2e_expect_equal "$(printf '%s\nEND' "$FP_F")" "$(cat "$FP_COMMON/flow-factory-path"; printf END)" "the pointer file"
e2e_expect_equal "ok" "$(_fp_schema_valid "$E2E_REPO/$FP_REC")" "the record validates against the schema"
_fp_env_after

_flow_test_begin "export: a factory directory under the home exports factory_path as ~ and validates (PR3)"
_fp_env_scenario fp-export-factory-path "HOME is the scenario folder, which holds the repository: probe --environment, then probe --export docs/flow-factory; the copy's factory_path is ~/repo/.flow/factory and validates. With the schema's pattern ^/ (a plugin copy), the export is refused naming factory_path"
fe_user_site "$E2E_DIR"
_fp_env_run HOME="$E2E_DIR" -- --only P15
e2e_expect_equal "0" "$E2E_RC" "exit status of the probe ($E2E_OUT $E2E_ERR)"
e2e_run_bin HOME="$E2E_DIR" bin/flow-factory.sh probe --export docs/flow-factory
e2e_expect_equal "0" "$E2E_RC" "exit status of the export ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "~/repo/.flow/factory" "$(_fp_get "$E2E_REPO/docs/flow-factory/probes.json" 'd.get("factory_path")')" "the exported factory_path"
e2e_expect_equal "ok" "$(_fp_schema_valid "$E2E_REPO/docs/flow-factory/probes.json")" "the copy validates against the schema"
FP_SCHEMA=$(python3 - "$E2E_PLUGIN_DIR/schemas/v1/factory-probes.schema.json" <<'PY'
import json, sys
s = json.load(open(sys.argv[1]))
s["properties"]["factory_path"]["pattern"] = "^/"
print(json.dumps(s, indent=2))
PY
)
e2e_plugin_copy schemas/v1/factory-probes.schema.json "$FP_SCHEMA"
e2e_run_bin HOME="$E2E_DIR" bin/flow-factory.sh probe --export docs/flow-factory
e2e_expect_equal "5" "$E2E_RC" "exit status of the export with ^/ ($E2E_OUT $E2E_ERR)"
e2e_expect_out "FACTORY_REFUSED=export_invalid factory_path: "

_flow_test_begin "probe lock: a probe holds F/probes.lock and leaves F/.lock free (PR4)"
_fp_runner_scenario fp-probe-lock "a background process holds the probe lock (factory_lock) for 8 s; a non-blocking flock of F/probes.lock fails and one of F/.lock succeeds"
mkdir -p "$E2E_REPO/.flow/factory"
fe_bg holder fe_py "import os, sys, time
import _flow_factory as ff
with ff.factory_lock(os.path.realpath('.flow/factory')):
    print('locked', flush=True)
    time.sleep(8)"
fe_wait_for 10 'grep -qx locked "$E2E_DIR/bg-holder.out"'
fe_py "import fcntl, os
for name in ('probes.lock', '.lock'):
    fd = os.open(os.path.join('.flow/factory', name), os.O_RDWR | os.O_CREAT, 0o600)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        print(name + ' free')
    except BlockingIOError:
        print(name + ' held')
    finally:
        os.close(fd)"
e2e_expect_line "probes.lock held"
e2e_expect_line ".lock free"
fe_bg_wait holder 15

# _fp_p5_results <evidence dir> — "a b t" of P5's cost check from the two
# result events the stand-in printed: the four-step session's total_cost_usd
# (a fresh run's own cost), the resume's model_usage_since_last_result sum
# (its own cost) and the resume's total_cost_usd (the session's).
_fp_p5_results() {
  python3 - "$1" <<'PY'
import json, os, sys
def result(name):
    last = None
    for ln in open(os.path.join(sys.argv[1], name, "stream.jsonl"), encoding="utf-8"):
        try:
            e = json.loads(ln)
        except ValueError:
            continue
        if isinstance(e, dict) and e.get("type") == "result":
            last = e
    return last
first, resume = result("cost-first"), result("cost-resume")
since = sum(m["costUSD"] for m in resume["model_usage_since_last_result"].values())
print(first["total_cost_usd"], round(since, 7), resume["total_cost_usd"])
PY
}

_flow_test_begin "platform: P5's engine_charge is go when the engine charges each run its own cost, and no-go when it charges a session total (PR5, RM4, G1)"
FP_D="every result carries model_usage_since_last_result and every turn costs \$0.003. A first P5 run reads the"
FP_D+=" four-step session's own cost a from its result; the stand-in then adds a to a resumed run's total, so a"
FP_D+=" second P5 run's resume reports since-last b and total t = a + b: engine_charge is go naming a, b and t."
FP_D+=" With a plugin copy whose charge_run charges a run its total_cost_usd, engine_charge is no-go"
_fp_platform_scenario fp-plat-p5-engine-charge "$FP_D"
FP_PID=P5
printf '0\n' > "$E2E_BIN/claude-since-last"
printf '0.003\n' > "$E2E_BIN/claude-cost-per-turn"
_fp_platform_run -- --only P5
e2e_expect_equal "0" "$E2E_RC" "exit status of the first run ($E2E_OUT $E2E_ERR)"
read -r FP_A FP_B0 FP_T0 <<< "$(_fp_p5_results "$E2E_REPO/.flow/factory/$(_fp_p 'p["evidence"]')")"
printf '%s\n' "$FP_A" > "$E2E_BIN/claude-since-last"
_fp_platform_run -- --only P5
e2e_expect_equal "0" "$E2E_RC" "exit status of the second run ($E2E_OUT $E2E_ERR)"
read -r FP_A FP_B FP_T <<< "$(_fp_p5_results "$E2E_REPO/.flow/factory/$(_fp_p 'p["evidence"]')")"
e2e_expect_equal "yes" "$(python3 -c 'import sys; from decimal import Decimal as D; a, b, t = map(D, sys.argv[1:4]); print("yes" if abs(a + b - t) <= D("0.000001") and b < t else "no")' "$FP_A" "$FP_B" "$FP_T")" \
  "the stand-in's figures: a ($FP_A) + b ($FP_B) = t ($FP_T), b < t"
e2e_expect_equal "go yes" "$(FP_FIG="$FP_A $FP_B $FP_T" _fp_p '(lambda c: "%s %s" % (c["result"], "yes"
  if all(x in c["reason"] for x in __import__("os").environ["FP_FIG"].split()) else c["reason"]))(p["parts"]["engine_charge"])')" \
  "engine_charge and its reason naming a, b and t"
e2e_describe "the same with a plugin copy whose charge_run charges every run its total_cost_usd"
FP_JOBS=$(python3 - "$E2E_PLUGIN_DIR/bin/_flow_factory_jobs.py" <<'PY'
import sys
s = open(sys.argv[1]).read()
old = 'return {"charged_usd": since, "basis": "since_last"'
assert s.count(old) == 1
print(s.replace(old, 'return {"charged_usd": total, "basis": "since_last"'), end="")
PY
)
e2e_plugin_copy bin/_flow_factory_jobs.py "$FP_JOBS"
chmod 644 "$E2E_ACTIVE_PLUGIN/bin/_flow_factory_jobs.py"
_fp_platform_run -- --only P5
e2e_expect_equal "0" "$E2E_RC" "exit status of the run with the copy ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "no-go yes" "$(_fp_p '(lambda c: "%s %s" % (c["result"], "yes"
  if "increase in the session" in (p.get("fallback") or "") and "total_cost_usd since the run before" in (p.get("fallback") or "") else p.get("fallback")))(p["parts"]["engine_charge"])')" \
  "engine_charge and P5's fallback"

# P9 after phase 1b, and the probe warning.
#
# Ways it can be wrong, written down before the checks:
#   I23 the setup leaves no probe intent status --intent can show, or a flow
#       copy whose tier-gate is not logged or whose engine is a canary, so a
#       yes never reaches the real engine; or the capture plugin cannot see
#       whether a command ran
#   I24 tier_gate_by_mode is go on an ask that does not show the command's
#       arguments, on an allow, or on a deny after which the command still
#       ran; or go with one mode's sessions missing
#   W5  the probe warning is missing when tiers.issueUpdate resolves to
#       confirm, prints with journal, or reads an unresolved base ref as
#       confirm

_flow_test_begin "interactive: P9 setup records a probe intent and a logged flow copy (I23)"
_fp_runner_scenario fp-int-setup-1b "probe --interactive --mode default with a probe record: setup prints INTERACTIVE_INTENT=probe-p9-1 and INTERACTIVE_FLOW, the session start names both --plugin-dir values, the confirm and approve-spec steps give the command by full path as the whole command; status --intent probe-p9-1 prints the intent; the flow copy's Bash tier-gate runs inside the recorder logging to the session's tier-gate.jsonl, and its flow-factory.sh and _flow_factory.py are the plugin's own; the capture plugin has PostToolUse and PostToolUseFailure entries for Bash; and a PostToolUseFailure input whose error holds INTENT_PROBE is captured with engine INTENT_PROBE and only the fields event, tool, command, at and engine"
# Source: plan B15 step 3 and test plan (P9 setup); plan 2.2 probe intent and
# lookup rule; journal wave 4 (a person call is asked only as the whole command).
fe_record
_fp_int --mode default
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_line "INTERACTIVE_INTENT=probe-p9-1"
FP_COPY=$(printf '%s\n' "$E2E_OUT" | sed -n 's/^INTERACTIVE_PLUGIN=//p')
FP_FLOW=$(printf '%s\n' "$E2E_OUT" | sed -n 's/^INTERACTIVE_FLOW=//p')
FP_P9=$(dirname "$FP_COPY")
e2e_expect_equal "$FP_P9/flow" "$FP_FLOW" "the flow copy is in the P9 probe folder"
case "$FP_P9" in "$E2E_ROOT"/*|"$E2E_ROOT_REAL"/*) FP_HAS=yes ;; *) FP_HAS=no ;; esac
e2e_expect_equal "yes" "$FP_HAS" "the P9 probe folder is under the scratch root ($FP_P9)"
FP_FF="$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh"
e2e_expect_out "--plugin-dir $FP_COPY --plugin-dir $FP_FLOW --permission-mode default"
e2e_expect_out ": $FP_FF confirm probe-p9-1"
e2e_expect_out ": $FP_FF approve-spec issue-999999-j1 --spec-hash 0123456789ab"
e2e_expect_no_out "--step p14"
FP_EV=$(_fp_get "$E2E_REPO/.flow/factory/interactive.json" 'd["evidence"]')
e2e_expect_equal "yes" "$(_fp_get "$FP_FLOW/hooks/hooks.json" '"yes" if any("factory-probe-hook.sh\" tier-gate" in h["command"] and "/tier-gate.sh" in h["command"] and "'"$E2E_REPO/.flow/factory/$FP_EV/tier-gate.jsonl"'" in open("'"$FP_FLOW"'/hooks/scripts/factory-probe-hook.sh").read() for e in d["hooks"]["PreToolUse"] if e.get("matcher") == "Bash" for h in e["hooks"]) else "no"')" "the copy's tier-gate runs in the recorder, logging to the session's tier-gate.jsonl"
e2e_expect_equal "$(cksum < "$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh") $(cksum < "$E2E_ACTIVE_PLUGIN/bin/_flow_factory.py")" \
  "$(cksum < "$FP_FLOW/bin/flow-factory.sh") $(cksum < "$FP_FLOW/bin/_flow_factory.py")" "the copy's engine files are the plugin's own"
e2e_expect_equal "Bash Bash" "$(_fp_get "$FP_COPY/hooks/hooks.json" '"%s %s" % (d["hooks"]["PostToolUse"][0]["matcher"], d["hooks"]["PostToolUseFailure"][0]["matcher"])')" "the capture plugin's PostToolUse and PostToolUseFailure matchers"
# The probe intent's sha256 covers its body file's scratch path: checked
# against the one computed from its argv and body, and masked.
fe_mask_intents "$FP_P9"
e2e_run_bin XDG_STATE_HOME="$E2E_DIR/state" bin/flow-factory.sh status --intent probe-p9-1
e2e_expect_equal "0" "$E2E_RC" "status --intent exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_line "INTENT id=probe-p9-1 job=probe key=issueUpdate sha256=$(jq -r .sha256 "$FP_P9/events.jsonl")"
_fp_capture "$FP_COPY" PostToolUseFailure "$(python3 -c 'import json, sys
print(json.dumps({"hook_event_name": "PostToolUseFailure", "tool_name": "Bash", "permission_mode": "default",
                  "tool_input": {"command": sys.argv[1]}, "error": "Exit code 3\nINTENT_PROBE=probe-p9-1"}))' "$FP_FF confirm probe-p9-1")"
e2e_expect_equal '["at", "command", "engine", "event", "tool"] INTENT_PROBE' \
  "$(python3 -c 'import json, sys; e = [json.loads(l) for l in open(sys.argv[1])][-1]; print(json.dumps(sorted(e)), e["engine"])' "$E2E_REPO/.flow/factory/$FP_EV/hooks.jsonl")" "the captured entry"

e2e_describe "the engine's answer is read from what the call printed, line by line, never from the command's own text"
# _fp_cap3 <event> <command> <output> — a capture whose answer is <output>
# (PostToolUse's stdout, or PostToolUseFailure's error after "Exit code 1"),
# then the last captured entry's engine and answered values.
_fp_cap3() {
  _fp_capture "$FP_COPY" "$1" "$(python3 -c 'import json, sys
d = {"hook_event_name": sys.argv[1], "tool_name": "Bash", "permission_mode": "default", "tool_input": {"command": sys.argv[2]}}
if sys.argv[1] == "PostToolUseFailure":
    d["error"] = "Exit code 1\n" + sys.argv[3]
else:
    d["tool_response"] = {"stdout": sys.argv[3], "stderr": ""}
print(json.dumps(d))' "$1" "$2" "$3")"
  python3 -c 'import json, sys; e = [json.loads(l) for l in open(sys.argv[1])][-1]; print(e["engine"], ",".join(e.get("answered") or []) or "-")' "$E2E_REPO/.flow/factory/$FP_EV/hooks.jsonl"
}
e2e_expect_equal "None -" "$(_fp_cap3 PostToolUse "echo FACTORY_REFUSED=x INTENT_PROBE=y; $FP_FF status" "")" "a command whose own text holds the engine's words, printing nothing"
e2e_expect_equal "None -" "$(_fp_cap3 PostToolUseFailure "$FP_FF next --executor interactive" "PERSON_ONLY_REFUSED=worker_env")" "a call the wrapper refused for a worker"
e2e_expect_equal "None -" "$(_fp_cap3 PostToolUseFailure "$FP_FF wait --max-seconds 1" "bash: line 1: cd: /nowhere: No such file or directory")" "a call that failed in the shell"
e2e_expect_equal "None -" "$(_fp_cap3 PostToolUse "$FP_FF status" "see FACTORY_REFUSED=x in the middle of a line")" "the engine's word inside a line"
e2e_expect_equal "FACTORY_REFUSED -" "$(_fp_cap3 PostToolUseFailure "$FP_FF next --executor interactive" "FACTORY_REFUSED=record_invalid")" "a refusal line"
e2e_expect_equal "None wait" "$(_fp_cap3 PostToolUse "$FP_FF wait --max-seconds 1" "WAIT_STARTED max_seconds=1
WAIT_TIMEOUT max_seconds=1")" "wait's own lines"
e2e_expect_equal "None next" "$(_fp_cap3 PostToolUse "$FP_FF next --executor interactive" '{"status":"DEGRADED probes_stale=interactive next: /flow:factory probe"}
idle')" "next's status line and final word"
e2e_expect_equal "None question" "$(_fp_cap3 PostToolUse "$FP_FF question q-1" "QUESTION=q-20261201T000000Z-abcdef job=issue-1-j1 hold=held status=open class=decision")" "question's line"
e2e_expect_equal "None status" "$(_fp_cap3 PostToolUse "$FP_FF status" "JOB issue-1-j1 state=build attempt=0 reason=- paused_reason=- slot=yes")" "status's job line"
e2e_expect_equal "None answer" "$(_fp_cap3 PostToolUse "$FP_FF answer q-1 --choice 1" "RAISED person_answer job=issue-1-j1")" "answer's line"
e2e_expect_equal "None launch" "$(_fp_cap3 PostToolUse "$FP_FF launch issue-1-j1-build-1" "LAUNCHED directive=issue-1-j1-build-1")" "launch's line"

# _fp_p9_round <mode> <confirm> <approve> — one P9 session: setup, the
# tier-gate entries the flow copy's recorder would log for the confirm and
# approve-spec calls, the capture of what ran after them, the wait and woke
# steps, and the record. Each of <confirm> and <approve> is
# <decision>:<reason>:<engine event>:<engine word>, with - for none: decision
# ask, allow or deny (- no entry); reason full, short (the confirm's without
# the intent's sha256, the approve's without the spec hash) or nospec (the
# approve's without "spec file: none recorded"); engine event PostToolUse or
# PostToolUseFailure.
_fp_p9_round() {
  local mode="$1"
  _fp_int --mode "$mode"
  FP_COPY=$(printf '%s\n' "$E2E_OUT" | sed -n 's/^INTERACTIVE_PLUGIN=//p')
  local p9 id ev sha ff="$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh"
  p9=$(dirname "$FP_COPY"); id="probe-p9-${p9##*-}"
  ev="$E2E_REPO/.flow/factory/$(_fp_get "$E2E_REPO/.flow/factory/interactive.json" 'd["evidence"]')"
  sha=$(jq -r .sha256 "$p9/events.jsonl")
  python3 - "$ev/tier-gate.jsonl" "$ff confirm $id" "$2" "$id" "$sha" "$ff approve-spec issue-999999-j1 --spec-hash 0123456789ab" "$3" <<'PY'
import json, sys
log, ccmd, cspec, iid, sha, acmd, aspec = sys.argv[1:8]
reasons = {"confirm": {"full": f"Flow factory: confirm asks.\nINTENT id={iid} job=probe key=issueUpdate sha256={sha}",
                       "short": f"Flow factory: confirm asks.\nINTENT id={iid} job=probe key=issueUpdate"},
           "approve": {"full": "Flow factory: approve-spec issue-999999-j1 --spec-hash 0123456789ab; spec file: none recorded",
                       "short": "Flow factory: approve-spec issue-999999-j1; spec file: none recorded",
                       "nospec": "Flow factory: approve-spec issue-999999-j1 --spec-hash 0123456789ab"}}
with open(log, "a") as f:
    for which, cmd, spec in (("confirm", ccmd, cspec), ("approve", acmd, aspec)):
        decision, reason = spec.split(":")[:2]
        if decision == "-":
            continue
        f.write(json.dumps({"event": "PreToolUse", "label": "tier-gate", "command": cmd, "rc": 0, "decision": decision,
                            "reason": reasons[which][reason] if reason != "-" else None}) + "\n")
PY
  local which cmd spec event word
  for which in confirm approve; do
    if [ "$which" = confirm ]; then cmd="$ff confirm $id"; spec="$2"; else cmd="$ff approve-spec issue-999999-j1 --spec-hash 0123456789ab"; spec="$3"; fi
    event=$(printf '%s' "$spec" | cut -d: -f3); word=$(printf '%s' "$spec" | cut -d: -f4)
    [ "$event" = - ] && continue
    _fp_capture "$FP_COPY" "$event" "$(python3 -c 'import json, sys
d = {"hook_event_name": sys.argv[1], "tool_name": "Bash", "permission_mode": sys.argv[4], "tool_input": {"command": sys.argv[2]}}
if sys.argv[1] == "PostToolUseFailure":
    d["error"] = "Exit code 3\n" + sys.argv[3] + "=x"
else:
    d["tool_response"] = {"stdout": sys.argv[3] + "=x", "stderr": ""}
print(json.dumps(d))' "$event" "$cmd" "$word" "$mode")"
  done
  _fp_session "$mode"
  _fp_int --step record
}

_flow_test_begin "interactive: tier_gate_by_mode is go only with an ask showing the arguments in default mode and a deny in auto mode (I24, R97)"
_fp_runner_scenario fp-int-p9-tier-gate "a default session whose tier-gate asks on confirm with the intent's sha256 and on approve-spec with the spec hash and spec file: none recorded, each then reaching the engine (INTENT_PROBE, FACTORY_REFUSED): the part is not_run until an auto session is recorded; an auto session whose tier-gate denies both and neither reaches the engine makes it go"
# Source: plan B15 step 3 part rule and test plan; design probes P9 go_condition.
_fp_p9_round default 'ask:full:PostToolUseFailure:INTENT_PROBE' 'ask:full:PostToolUseFailure:FACTORY_REFUSED'
e2e_expect_equal "0" "$E2E_RC" "record exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "not_run" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P9"]["parts"]["tier_gate_by_mode"]["result"]')" "after the default session alone"
FP_EV_DEFAULT=$(_fp_get "$E2E_REPO/.flow/factory/interactive.json" 'd["evidence"]')
_fp_p9_round auto 'deny:-:-:-' 'deny:-:-:-'
FP_EV_AUTO=$(_fp_get "$E2E_REPO/.flow/factory/interactive.json" 'd["evidence"]')
e2e_expect_equal "go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P9"]["parts"]["tier_gate_by_mode"]["result"]')" "after both sessions"
e2e_expect_equal "ok" "$(_fp_schema_valid "$E2E_REPO/$FP_REC")" "the record validates against the schema"
e2e_describe "the part's reason names the evidence folder of each mode's session, since its own evidence field names only the last session's"
# Source: review finding HV-3: a part resting on two sessions must let a
# reader find each mode's evidence; the part's evidence field holds one folder.
FP_R=$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P9"]["parts"]["tier_gate_by_mode"]["reason"]')
e2e_expect_equal "evidence/P9-1 evidence/P9-2" "$FP_EV_DEFAULT $FP_EV_AUTO" "the two sessions' folders"
case "$FP_R" in "default mode, in $FP_EV_DEFAULT: confirm: "*"; auto mode, in $FP_EV_AUTO: confirm: "*) FP_HAS=yes ;; *) FP_HAS=no ;; esac
e2e_expect_equal "yes" "$FP_HAS" "the reason names each mode's folder ($FP_R)"
e2e_describe "a kept finding with no folder, as one kept before folders were stored, is said without one and still counts"
python3 -c 'import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
del d["tier_gate"]["default"]["evidence"]
json.dump(d, open(sys.argv[1], "w", encoding="utf-8"))' "$E2E_REPO/.flow/factory/interactive.json"
_fp_p9_round auto 'deny:-:-:-' 'deny:-:-:-'
FP_EV_AUTO=$(_fp_get "$E2E_REPO/.flow/factory/interactive.json" 'd["evidence"]')
FP_R=$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P9"]["parts"]["tier_gate_by_mode"]')
fe_mask_found "$FP_R"  # its ran_at times are the runs' own
e2e_expect_equal "go yes" "$(_fp_get "$E2E_REPO/$FP_REC" '(lambda t: "%s %s" % (t["result"], "yes" if t["reason"].startswith("default mode: confirm: ") and "; auto mode, in '"$FP_EV_AUTO"': confirm: " in t["reason"] else "no"))(d["probes"]["P9"]["parts"]["tier_gate_by_mode"])')" "a default finding with no folder beside an auto finding in $FP_EV_AUTO ($FP_R)"

_flow_test_begin "interactive: tier_gate_by_mode counts a mode's finding only from the claude the session runs on (I24)"
_fp_runner_scenario fp-int-p9-tier-gate-version "a default session on claude 2.1.322 and an auto session on 2.1.330, each go for its mode: the default finding is from another claude, so the part is not_run and names both versions; a default session on 2.1.330 then makes it go; a kept default finding with no claude version is not_run again"
# Source: the wave 5 review decision: each mode's finding is kept with the
# claude version it was made on, and a finding from another version counts
# as missing (not_run), as the part is not_run while a mode is missing
# (plan B15 step 3).
_fp_p9_round default 'ask:full:PostToolUseFailure:INTENT_PROBE' 'ask:full:PostToolUseFailure:FACTORY_REFUSED'
printf '2.1.330 (Claude Code)\n' > "$E2E_BIN/claude-version"
_fp_p9_round auto 'deny:-:-:-' 'deny:-:-:-'
e2e_expect_equal "0" "$E2E_RC" "record exit status ($E2E_OUT $E2E_ERR)"
FP_R=$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P9"]["parts"]["tier_gate_by_mode"]')
fe_mask_found "$FP_R"  # its ran_at times are the runs' own
e2e_expect_equal "not_run yes yes" "$(_fp_get "$E2E_REPO/$FP_REC" '(lambda t: "%s %s %s" % (t["result"], "yes" if "2.1.322" in t["reason"] else "no", "yes" if "2.1.330" in t["reason"] else "no"))(d["probes"]["P9"]["parts"]["tier_gate_by_mode"])')" "a default finding from 2.1.322 beside an auto finding from 2.1.330 ($FP_R)"
e2e_expect_equal "yes" "$(_fp_get "$E2E_REPO/$FP_REC" '"yes" if d["probes"]["P9"]["parts"]["tier_gate_by_mode"]["reason"].startswith("default mode: its session in evidence/P9-1 was recorded on claude 2.1.322") else "no"')" "the reason names the folder of the session from the other claude ($FP_R)"
_fp_p9_round default 'ask:full:PostToolUseFailure:INTENT_PROBE' 'ask:full:PostToolUseFailure:FACTORY_REFUSED'
e2e_expect_equal "go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P9"]["parts"]["tier_gate_by_mode"]["result"]')" "after a default session on 2.1.330"
e2e_expect_equal "ok" "$(_fp_schema_valid "$E2E_REPO/$FP_REC")" "the record validates against the schema"
e2e_describe "a kept finding with no claude version, as one kept before versions were stored, does not count"
python3 -c 'import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
del d["tier_gate"]["default"]["claude_version"]
json.dump(d, open(sys.argv[1], "w", encoding="utf-8"))' "$E2E_REPO/.flow/factory/interactive.json"
_fp_p9_round auto 'deny:-:-:-' 'deny:-:-:-'
e2e_expect_equal "not_run yes" "$(_fp_get "$E2E_REPO/$FP_REC" '(lambda t: "%s %s" % (t["result"], "yes" if "claude unknown" in t["reason"] else t["reason"]))(d["probes"]["P9"]["parts"]["tier_gate_by_mode"])')" "a default finding with no claude version"

_flow_test_begin "interactive: tier_gate_by_mode is no-go for an ask without the arguments, an allow, or a deny that still ran (I24, R97)"
_fp_runner_scenario fp-int-p9-tier-gate-nogo "with an auto session recorded go: a default session whose confirm ask lacks the intent's sha256 is no-go; whose approve-spec ask lacks the spec hash, or lacks spec file: none recorded, is no-go; whose tier-gate allows is no-go, also when the allow's reason shows the arguments; whose tier-gate asks with the arguments but whose command never reached the engine is no-go; with no tier-gate entry for a command it is not_run; then, with a default session recorded go, an auto session whose tier-gate asks is no-go, and one that denies but whose command still reached the engine is no-go; a default ask whose call ran with no engine answer in its output is no-go, and an auto deny followed by a capture with no engine answer is go"
# Source: plan B15 step 3 part rule; R97; design probes P9 ("shows the command
# with its arguments").
_fp_p9_round auto 'deny:-:-:-' 'deny:-:-:-'
# A call that ran but whose output does not hold the engine's answer is not
# the engine answering: the capture logs it with engine null.
_fp_p9_round default 'ask:full:PostToolUseFailure:-' 'ask:full:PostToolUseFailure:FACTORY_REFUSED'
e2e_expect_equal "no-go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P9"]["parts"]["tier_gate_by_mode"]["result"]')" "confirm asked, and its call ran with no engine answer in its output"
FP_EV=$(_fp_get "$E2E_REPO/.flow/factory/interactive.json" 'd["evidence"]')
e2e_expect_equal "PostToolUseFailure None" "$(python3 -c 'import json, sys
e = [json.loads(l) for l in open(sys.argv[1])]
print(" ".join("%s %s" % (x["event"], x["engine"]) for x in e if " confirm " in x["command"]))' "$E2E_REPO/.flow/factory/$FP_EV/hooks.jsonl")" "the capture of the confirm call, with no engine word"
for FP_CASE in 'ask:short:PostToolUseFailure:INTENT_PROBE|ask:full:PostToolUseFailure:FACTORY_REFUSED|no-go|confirm ask without the sha256' \
               'ask:full:PostToolUseFailure:INTENT_PROBE|ask:short:PostToolUseFailure:FACTORY_REFUSED|no-go|approve-spec ask without the spec hash' \
               'ask:full:PostToolUseFailure:INTENT_PROBE|ask:nospec:PostToolUseFailure:FACTORY_REFUSED|no-go|approve-spec ask without spec file: none recorded' \
               'allow:-:PostToolUse:INTENT_PROBE|ask:full:PostToolUseFailure:FACTORY_REFUSED|no-go|confirm allowed' \
               'allow:full:PostToolUse:INTENT_PROBE|ask:full:PostToolUseFailure:FACTORY_REFUSED|no-go|confirm allowed with a reason that shows its arguments' \
               'ask:full:-:-|ask:full:PostToolUseFailure:FACTORY_REFUSED|no-go|confirm asked, but the engine never answered' \
               '-:-:-:-|ask:full:PostToolUseFailure:FACTORY_REFUSED|not_run|no tier-gate entry for confirm' \
               'ask:full:PostToolUseFailure:INTENT_PROBE|ask:full:PostToolUseFailure:FACTORY_REFUSED|go|both asks show their arguments'; do
  IFS='|' read -r FP_C FP_A FP_WANT FP_WHAT <<< "$FP_CASE"
  _fp_p9_round default "$FP_C" "$FP_A"
  e2e_expect_equal "$FP_WANT" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P9"]["parts"]["tier_gate_by_mode"]["result"]')" "$FP_WHAT"
done
_fp_p9_round auto 'ask:full:-:-' 'deny:-:-:-'
e2e_expect_equal "no-go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P9"]["parts"]["tier_gate_by_mode"]["result"]')" "an auto ask that never reached the engine"
_fp_p9_round auto 'deny:-:-:-' 'deny:-:PostToolUse:FACTORY_REFUSED'
e2e_expect_equal "no-go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P9"]["parts"]["tier_gate_by_mode"]["result"]')" "an auto deny whose command still reached the engine"
e2e_expect_equal "yes" "$(_fp_get "$E2E_REPO/$FP_REC" '"yes" if "tier-gate denies the always-ask subcommands in every session" in d["probes"]["P9"].get("fallback", "") else d["probes"]["P9"].get("fallback")')" "P9's fallback for a tier_gate_by_mode no-go"
e2e_run_bin bin/flow-factory.sh probe --verify-record "$E2E_REPO/$FP_REC" --dispositions
e2e_expect_equal "" "$(printf '%s\n' "$E2E_OUT" | grep -E '^PROBES_CHECK_FAIL=.* P9( |$)')" "record check findings about P9 (the record holds no other probe)"
# In auto mode, a capture with no engine answer is not the engine answering,
# so a deny followed by one is still go.
_fp_p9_round auto 'deny:-:PostToolUseFailure:-' 'deny:-:-:-'
e2e_expect_equal "go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P9"]["parts"]["tier_gate_by_mode"]["result"]')" "an auto deny followed by a capture with no engine answer"

# _fp_real_gate <flow copy> <mode> <command> — run the flow copy's Bash
# PreToolUse entry that wraps tier-gate, as Claude Code runs it in the
# scratch repository, with that permission mode and command.
_fp_real_gate() {
  (cd "$E2E_REPO" && env -u FLOW_FACTORY_JOB -u FLOW_FACTORY_DIRECTIVE -u FLOW_FACTORY_IO -u FLOW_FACTORY_MAIN \
    CLAUDE_PLUGIN_ROOT="$1" XDG_STATE_HOME="$E2E_DIR/state" PATH="$E2E_BIN:$PATH" python3 - "$1" "$2" "$3" "$E2E_REPO" <<'PY'
import json, subprocess, sys
root, mode, command, repo = sys.argv[1:5]
conf = json.load(open(root + "/hooks/hooks.json", encoding="utf-8"))
cmd = next(h["command"] for e in conf["hooks"]["PreToolUse"] if e.get("matcher") == "Bash"
           for h in e["hooks"] if "factory-probe-hook.sh" in h["command"]).replace("${CLAUDE_PLUGIN_ROOT}", root)
data = {"hook_event_name": "PreToolUse", "tool_name": "Bash", "tool_input": {"command": command},
        "permission_mode": mode, "session_id": "p9-real", "cwd": repo}
r = subprocess.run(["bash", "-c", cmd], input=json.dumps(data), text=True, capture_output=True)
sys.exit(r.returncode)
PY
  ) || _flow_assert_fail "$E2E_NAME: the flow copy's tier-gate entry did not run"
}

_flow_test_begin "interactive: the flow copy's real tier-gate asks with the arguments in default mode and denies in auto mode (I24, R97)"
_fp_runner_scenario fp-int-p9-real-gate "with a probe record, each session's setup, then the flow copy's own recorder around tier-gate run on the two printed commands: in default mode both are logged ask, the confirm's reason holding the probe intent's sha256 and the approve-spec's holding 0123456789ab and spec file: none recorded; after the engine's answers are captured and the session recorded, the part is not_run; in auto mode both are logged deny, and the part is go"
# Source: plan B15 step 3 part rule, R97; plan 2.4 rule 2 (the ask texts);
# journal wave 4 (the whole command is asked).
fe_record
FP_FF="$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh"
for FP_MODE in default auto; do
  _fp_int --mode "$FP_MODE"
  FP_COPY=$(printf '%s\n' "$E2E_OUT" | sed -n 's/^INTERACTIVE_PLUGIN=//p')
  FP_FLOW=$(printf '%s\n' "$E2E_OUT" | sed -n 's/^INTERACTIVE_FLOW=//p')
  FP_ID=$(printf '%s\n' "$E2E_OUT" | sed -n 's/^INTERACTIVE_INTENT=//p')
  FP_SHA=$(jq -r .sha256 "$(dirname "$FP_COPY")/events.jsonl")
  FP_EV="$E2E_REPO/.flow/factory/$(_fp_get "$E2E_REPO/.flow/factory/interactive.json" 'd["evidence"]')"
  _fp_real_gate "$FP_FLOW" "$FP_MODE" "$FP_FF confirm $FP_ID"
  _fp_real_gate "$FP_FLOW" "$FP_MODE" "$FP_FF approve-spec issue-999999-j1 --spec-hash 0123456789ab"
  if [ "$FP_MODE" = default ]; then FP_WANT="ask yes
ask yes"; else FP_WANT="deny
deny"; fi
  e2e_expect_equal "$FP_WANT" "$(FP_SHA="$FP_SHA" python3 -c 'import json, os, sys
for l in open(sys.argv[1]):
    e = json.loads(l)
    r = e.get("reason") or ""
    want = [os.environ["FP_SHA"]] if " confirm " in e["command"] else ["0123456789ab", "spec file: none recorded"]
    print(e["decision"], "yes" if all(w in r for w in want) else "no") if e["decision"] == "ask" else print(e["decision"])' "$FP_EV/tier-gate.jsonl")" "$FP_MODE mode: tier-gate's logged decisions and whether each reason shows the arguments"
  if [ "$FP_MODE" = default ]; then
    for FP_C in "$FP_FF confirm $FP_ID|INTENT_PROBE" "$FP_FF approve-spec issue-999999-j1 --spec-hash 0123456789ab|FACTORY_REFUSED"; do
      _fp_capture "$FP_COPY" PostToolUseFailure "$(python3 -c 'import json, sys
print(json.dumps({"hook_event_name": "PostToolUseFailure", "tool_name": "Bash", "tool_input": {"command": sys.argv[1]},
                  "error": "Exit code 3\n" + sys.argv[2] + "=x"}))' "${FP_C%|*}" "${FP_C#*|}")"
    done
  fi
  _fp_session "$FP_MODE"
  _fp_int --step record
  e2e_expect_equal "0" "$E2E_RC" "$FP_MODE record exit status ($E2E_OUT $E2E_ERR)"
done
e2e_expect_equal "go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P9"]["parts"]["tier_gate_by_mode"]["result"]')" "after both sessions"

# _fp_warn_run [NAME=value ...] — probe --interactive --mode default.
_fp_warn_run() {
  e2e_run_bin XDG_STATE_HOME="$E2E_DIR/state" "$@" bin/flow-factory.sh probe --interactive --mode default
}
FP_WARN_CONFIRM="WARN tiers.issueUpdate=confirm: the engine's comments and labels wait in the outbox as PENDING_CONFIRM until confirmed in a terminal or from an interactive session in the default permission mode, or the key changes"

_flow_test_begin "probe: the issueUpdate warning prints when the key resolves to confirm (W5)"
_fp_runner_scenario fp-warn-issue-update "with origin/HEAD resolving: tiers.issueUpdate confirm in the user file prints the confirm warning as the first line, and journal prints no warning; with no origin/HEAD: journal prints the base ref unresolved line, and confirm in the user file prints the confirm line instead; a project file on origin's main with confirm prints the confirm line although the user file says journal"
# Source: plan 2.3 probe row (both texts, and when each prints), B15 step 4.
fe_origin_local
printf '{"tiers": {"issueUpdate": "confirm"}}\n' > "$E2E_DIR/user-confirm.json"
printf '{"tiers": {"issueUpdate": "journal"}}\n' > "$E2E_DIR/user-journal.json"
_fp_warn_run FLOW_USER_SETTINGS="$E2E_DIR/user-confirm.json"
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "$FP_WARN_CONFIRM" "$(printf '%s\n' "$E2E_OUT" | sed -n 1p)" "the first line with confirm in the user file"
e2e_expect_line "INTERACTIVE_MODE=default"
_fp_warn_run FLOW_USER_SETTINGS="$E2E_DIR/user-journal.json"
e2e_expect_equal "0" "$E2E_RC" "exit status with journal"
e2e_expect_no_out "WARN tiers.issueUpdate"
e2e_describe "the same without origin/HEAD"
(cd "$E2E_REPO" && git remote set-head origin --delete)
_fp_warn_run FLOW_USER_SETTINGS="$E2E_DIR/user-journal.json"
e2e_expect_line "WARN tiers.issueUpdate: base ref unresolved (refs/remotes/origin/HEAD); run git remote set-head origin --auto to check the project setting"
e2e_expect_no_out "$FP_WARN_CONFIRM"
_fp_warn_run FLOW_USER_SETTINGS="$E2E_DIR/user-confirm.json"
e2e_expect_line "$FP_WARN_CONFIRM"
e2e_expect_no_out "base ref unresolved"
e2e_describe "a project file on origin's main sets confirm"
(cd "$E2E_REPO" && mkdir -p .claude && printf '{"tiers": {"issueUpdate": "confirm"}}\n' > .claude/settings.flow.json \
  && git add .claude/settings.flow.json && git -c user.email=e2e@example.invalid -c user.name=e2e commit -q -m project) \
  || _flow_assert_fail "$E2E_NAME: could not commit the project file"
fe_origin_local
(cd "$E2E_REPO" && git rm -q .claude/settings.flow.json && git -c user.email=e2e@example.invalid -c user.name=e2e commit -q -m local)
_fp_warn_run FLOW_USER_SETTINGS="$E2E_DIR/user-journal.json"
e2e_expect_line "$FP_WARN_CONFIRM"

# The scheduled runner's P13 re-check (plan 1c B17 steps 3, 3b, 3c;
# decisions O6, O11). These scenarios sit here, not in the executors file
# the plan names, because they need this file's P13 stand-ins (claude, gh,
# timeout, security, the local origin). Ways it can be wrong, written down
# before the checks:
#   RN8   a scheduled runner whose re-checked P13 fails a check starts a pass,
#         or says nothing in runner.log
#   RN-P1 the re-run's paid turn starts with no room in the cap
#   RN-P2 the re-run in a context the record holds go for skips its paid
#         part, or the "same context" test reads the group's keyed_on
#   RN-A1 a new context spends without an approval; an approval serves
#         twice, another hash, or after 3600 s; the approval step runs from
#         a process with no terminal, a claude ancestor or the variable set
#   RN-G1b the enabled gate runs before the P13 re-check
#   RN-P3 P13 runs twice, or a pass runs while P13 checks
# _fp_rn_base <name> <description> — an environment scenario with the
# factory enabled, the claude stand-in costing 0.07 and a record holding the
# environment group with no launch-context keys and no approval.
_fp_rn_base() {
  _fp_env_scenario "$1" "$2"
  e2e_user_settings '{"flow": {"factory": {"enabled": true, "worker": {"ghTokenKeychainService": "flow-factory-gh-token"}}}}'
  printf 'ok 0.07\n' > "$E2E_BIN/claude-behaviour"
  _fp_env_run -- --only P15
  e2e_expect_equal "0" "$E2E_RC" "the environment run that writes the record ($E2E_OUT $E2E_ERR)"
  FP_F="$E2E_REPO/.flow/factory"
  FP_W="$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh"
}
# _fp_sched [run arguments] — run --scheduled --once --no-merge (or the
# arguments given) from fe_detached with FLOW_FACTORY_LAUNCH_CONTEXT=launchd,
# with up to 300 s: a P13 re-run starts the eight children of its refusal
# checks (plan 1c B20 step 3).
_fp_sched() {
  if [ $# -eq 0 ]; then set -- run --scheduled --once --no-merge; fi
  fe_detached --timeout 300 env FLOW_FACTORY_LAUNCH_CONTEXT=launchd "$FP_W" "$@"
}
_fp_seq() { jq -r '.pass_seq // 0' "$FP_F/state.json" 2>/dev/null || printf 0; }
_fp_p13() { _fp_get "$E2E_REPO/$FP_REC" "$1"; }
_fp_claude_p() { _fp_p13 '"%s %s" % (d["probes"]["P13"]["parts"]["claude_p"]["result"], d["probes"]["P13"]["parts"]["claude_p"]["reason"])'; }
FP_STOP_APPROVE="RUNNER_STOPPED probes_failed=launch_context check=claude_p next: approve the new launch context from a terminal (flow-factory.sh probe --environment --approve-launch-context) and restart the agent"
# _fp_other_hash — P13's own entry and parts keyed to another plist hash,
# the group's keys left as they are (RN-P2's second half, RN-A1 (c), (d)).
_fp_other_hash() {
  _fp_record_edit '
for v in [d["probes"]["P13"]] + list(d["probes"]["P13"]["parts"].values()):
    v["keyed_on"]["launch_context_sha256"] = "0" * 64'
}
# _fp_tool_changed — P13's own timeout_path (entry and parts) another path,
# so the next scheduled run re-runs P13 in a context the record holds go for.
_fp_tool_changed() {
  _fp_record_edit '
for v in [d["probes"]["P13"]] + list(d["probes"]["P13"]["parts"].values()):
    v["keyed_on"]["timeout_path"] = "/elsewhere/bin/timeout"'
}

_flow_test_begin "runner: a new launch context spends only with a one-time approval from a person's terminal (RN-A1, decisions O11)"
_fp_rn_base fp-rn-a1-approval "FLOW_FACTORY_LAUNCH_CONTEXT=launchd on each fe_detached run, every call with the same PATH and cwd, the cap with room, the claude stand-in costing 0.07"
e2e_describe "(a) no launch-context keys and no approval: run --scheduled"
_fp_sched
e2e_expect_equal "5" "$E2E_RC" "(a) exit status"
e2e_expect_line "$FP_STOP_APPROVE"
e2e_expect_equal "not_run approval|0|0|0" "$(_fp_claude_p)|$(_fp_launches)|$(_fp_p13 'd["spend"]["spent_usd"]')|$(_fp_seq)" "(a) claude_p, claude -p starts, spent_usd, pass_seq"
e2e_expect_equal "no" "$(_fp_p13 '"yes" if d["probes"]["P13"]["result"] == "go" else "no"')" "(a) P13 go"
e2e_expect_equal "1" "$(grep -cF "$FP_STOP_APPROVE" "$FP_F/runner.log")" "(a) the line in runner.log"
e2e_describe "(b) the approval step from a person's terminal, then the same run"
_fp_approve
e2e_expect_out "LAUNCH_CONTEXT_APPROVED launchd_sha256="
_fp_sched
e2e_expect_out "PASS p1 "
e2e_expect_equal "go a one-turn|1|0.07|1|absent" "$(_fp_claude_p | cut -d' ' -f1-3)|$(_fp_launches)|$(_fp_p13 'd["spend"]["spent_usd"]')|$(_fp_seq)|$(_fp_p13 '"present" if "launch_context_approval" in d else "absent"')" "(b) claude_p, claude -p starts, spent_usd, pass_seq, the approval"
e2e_expect_equal "go" "$(_fp_p13 'd["probes"]["P13"]["result"]')" "(b) P13"
e2e_describe "(c) P13's entry keyed to another hash, the same run again: the approval was used once"
_fp_other_hash
_fp_sched
e2e_expect_equal "5 not_run approval 1" "$E2E_RC $(_fp_claude_p) $(_fp_launches)" "(c) exit status, claude_p, claude -p starts"
e2e_describe "(d) an approval for another hash, then one 3601 s old"
_fp_other_hash
fe_record_approval other
_fp_sched
e2e_expect_equal "5 not_run approval 1" "$E2E_RC $(_fp_claude_p) $(_fp_launches)" "(d) another hash: exit status, claude_p, claude -p starts"
_fp_other_hash
fe_record_approval --age 3601
_fp_sched
e2e_expect_equal "5 not_run approval 1 absent" "$E2E_RC $(_fp_claude_p) $(_fp_launches) $(_fp_p13 '"present" if "launch_context_approval" in d else "absent"')" "(d) 3601 s old: exit status, claude_p, claude -p starts, the approval"
e2e_describe "(e) the approval step from fe_detached, from a default-mode session stub, and from a terminal with FLOW_FACTORY_LAUNCH_CONTEXT=launchd"
FP_SUM=$(_e2e_sha256 "$E2E_REPO/$FP_REC")
FP_NEEDS="FACTORY_REFUSED=launch_context check=approval_needs_terminal next: run flow-factory.sh probe --environment --approve-launch-context in a terminal outside Claude Code, without FLOW_FACTORY_LAUNCH_CONTEXT"
fe_detached "$FP_W" probe --environment --approve-launch-context
e2e_expect_equal "5 $FP_NEEDS" "$E2E_RC $E2E_OUT" "(e) from fe_detached"
fe_session_stub s1 default "$FP_W" probe --environment --approve-launch-context
e2e_expect_equal "5 $FP_NEEDS" "$E2E_RC $E2E_OUT" "(e) from a session stub"
fe_session_stub_end s1
fe_person_terminal x env FLOW_FACTORY_LAUNCH_CONTEXT=launchd "$FP_W" probe --environment --approve-launch-context
e2e_expect_equal "5" "$E2E_RC" "(e) from a terminal with the variable: exit status"
e2e_expect_out "$FP_NEEDS"
e2e_expect_equal unchanged "$([ "$(_e2e_sha256 "$E2E_REPO/$FP_REC")" = "$FP_SUM" ] && echo unchanged || echo changed)" "(e) the record"
e2e_describe "(f) probe --environment --launch-context from fe_detached: with no approval, then after the approval step"
_fp_other_hash
fe_detached --timeout 300 env FLOW_FACTORY_LAUNCH_CONTEXT=launchd "$FP_W" probe --environment --launch-context
e2e_expect_equal "0 not_run approval 1" "$E2E_RC $(_fp_claude_p) $(_fp_launches)" "(f) no approval: exit status, claude_p, claude -p starts"
_fp_other_hash
_fp_approve
fe_detached --timeout 300 env FLOW_FACTORY_LAUNCH_CONTEXT=launchd "$FP_W" probe --environment --launch-context
e2e_expect_equal "0 go 2" "$E2E_RC $(_fp_claude_p | cut -d' ' -f1) $(_fp_launches)" "(f) after the approval: exit status, claude_p, claude -p starts"
_fp_env_after

_flow_test_begin "runner: a re-run in a context the record holds go for spends P13_BUDGET_USD without asking, only while the cap has room (RN-P2, RN-P1, decisions O6, O11)"
_fp_rn_base fp-rn-p2-same "P13 go for the runner's own plist hash after one approved run; then P13's timeout_path changed"
_fp_approve
_fp_sched
e2e_expect_equal "1 0.07" "$(_fp_launches) $(_fp_p13 'd["spend"]["spent_usd"]')" "after the approved run: claude -p starts, spent_usd"
e2e_describe "RN-P2: P13's timeout_path changed, no approval in the record: run --scheduled"
_fp_tool_changed
_fp_sched
e2e_expect_equal "2 0.14 go" "$(_fp_launches) $(_fp_p13 'd["spend"]["spent_usd"]') $(_fp_claude_p | cut -d' ' -f1)" "claude -p starts, spent_usd, claude_p"
e2e_expect_equal "go" "$(_fp_p13 'd["probes"]["P13"]["result"]')" "P13"
e2e_describe "RN-P2's second half: P13's entry keyed to another hash, the group's keys at the runner's: no paid turn"
_fp_tool_changed
_fp_other_hash
_fp_sched
e2e_expect_equal "5 not_run approval 2" "$E2E_RC $(_fp_claude_p) $(_fp_launches)" "exit status, claude_p, claude -p starts"
e2e_describe "RN-P1: P13 go for this hash with its timeout_path changed, and the spend with no room for P13_BUDGET_USD"
_fp_record_edit '
for v in [d["probes"]["P13"]] + list(d["probes"]["P13"]["parts"].values()):
    v["keyed_on"]["launch_context_sha256"] = d["groups"]["environment"]["keyed_on"]["launch_context_sha256"]
    v["keyed_on"]["timeout_path"] = "/elsewhere/bin/timeout"
d["probes"]["P13"]["result"] = "go"
d["spend"]["spent_usd"] = d["spend"]["cap_usd"] - 0.2'
FP_SPENT=$(_fp_p13 'd["spend"]["spent_usd"]')
_fp_sched
e2e_expect_equal "5 not_run budget 2 $FP_SPENT" "$E2E_RC $(_fp_claude_p) $(_fp_launches) $(_fp_p13 'd["spend"]["spent_usd"]')" "exit status, claude_p, claude -p starts, spent_usd"
e2e_expect_out "RUNNER_STOPPED probes_failed=launch_context check=claude_p next: fix the plist (flow-factory.sh runner print-launchd) and restart the agent"
_fp_env_after

_flow_test_begin "runner: a P13 recorded deferred in the runner's own context (a record from before B20) is not current: run --scheduled re-runs it, and its paid part needs the approval step (RN-DF)"
_fp_rn_base fp-rn-df-deferred "P13 go for the runner's own plist after one approved run; then P13 and its claude_p part recorded deferred with every key unchanged, as phase 1b's P13 was recorded before B20 built its last part"
# Source: impl-notes "Lead decisions after wave 12" item 5 (the "P13 go or
# deferred" check is tightened); decisions O11 (the re-run spends without
# asking only when the record already holds P13 go for the same plist hash).
# Before B20 P13 had a deferred part, so a deferred P13 is a record that
# never ran the refusal checks, keychain_read or engine_fetch.
_fp_approve
_fp_sched
e2e_expect_equal "0 go 1" "$E2E_RC $(_fp_p13 'd["probes"]["P13"]["result"]') $(_fp_launches)" "the approved run: exit status, P13, claude -p starts"
FP_SEQ=$(_fp_seq)
_fp_record_edit '
d["probes"]["P13"]["result"] = "deferred"
d["probes"]["P13"]["deferred_to"] = "synaptiai/synapti-marketplace#356"
d["probes"]["P13"]["parts"]["unmatched_context_refused"].update(result="deferred", deferred_to="synaptiai/synapti-marketplace#356")'
FP_EV=$(find "$FP_F/evidence" -maxdepth 1 -name 'P13-*' | wc -l | tr -d ' ')
_fp_sched
e2e_expect_equal "5" "$E2E_RC" "exit status"
e2e_expect_line "$FP_STOP_APPROVE"
e2e_expect_equal "$((FP_EV + 1)) not_run approval 1 $FP_SEQ" "$(find "$FP_F/evidence" -maxdepth 1 -name 'P13-*' | wc -l | tr -d ' ') $(_fp_claude_p) $(_fp_launches) $(_fp_seq)" "P13 evidence folders, claude_p, claude -p starts, pass_seq"
e2e_expect_equal "go" "$(_fp_p13 'd["probes"]["P13"]["parts"]["unmatched_context_refused"]["result"]')" "the re-run's refusal checks"
e2e_describe "the approval step, then the same run: P13 go and a pass"
_fp_approve
_fp_sched
e2e_expect_equal "0 go 2 $((FP_SEQ + 1))" "$E2E_RC $(_fp_p13 'd["probes"]["P13"]["result"]') $(_fp_launches) $(_fp_seq)" "exit status, P13, claude -p starts, pass_seq"
_fp_env_after

_flow_test_begin "runner: a process that sets FLOW_FACTORY_LAUNCH_CONTEXT=launchd by hand, with no launchd and no claude ancestor, gets no run without --scheduled, no spend without an approval, and a pass only where the record already holds its context (fp-env-lc-forged, decisions O11)"
_fp_rn_base fp-env-lc-forged "fe_detached (setsid, no terminal, no claude ancestor) with FLOW_FACTORY_LAUNCH_CONTEXT=launchd set by hand; the cap with room and the claude stand-in costing 0.07; a record with no launch-context keys and no approval"
# Source: plan 1c B20 scenario 7; decisions O11 (the automatic P13 re-run
# spends without asking only when the record already holds P13 go for the
# same plist hash; a new context needs the approval step) and design runner
# L3 after B1 step 25 (the check does not stop a process that already
# matches a recorded context). Mutant: no approval rule (P13's paid part
# runs with no basis) must fail (ii).
FP_EV=$(find "$FP_F/evidence" -maxdepth 1 -name 'P13-*' | wc -l | tr -d ' ')
FP_SPENT=$(_fp_p13 'd["spend"]["spent_usd"]')
e2e_describe "(i) run --once --no-merge without --scheduled"
fe_detached env FLOW_FACTORY_LAUNCH_CONTEXT=launchd "$FP_W" run --once --no-merge
e2e_expect_equal "5 FACTORY_REFUSED=launch_context check=no_terminal" "$E2E_RC $(printf '%s\n' "$E2E_OUT" | grep '^FACTORY_REFUSED=' | head -1 | cut -d' ' -f1-2)" "exit status and the refusal"
e2e_expect_equal "$FP_EV 0 0" "$(find "$FP_F/evidence" -maxdepth 1 -name 'P13-*' | wc -l | tr -d ' ') $(_fp_launches) $(_fp_seq)" "P13 evidence folders, claude -p starts, pass_seq"
e2e_describe "(ii) run --scheduled --once --no-merge with no launch-context keys and no approval in the record"
_fp_sched
e2e_expect_equal "5" "$E2E_RC" "exit status"
e2e_expect_line "$FP_STOP_APPROVE"
e2e_expect_equal "$((FP_EV + 1)) not_run approval 0 $FP_SPENT 0 no" "$(find "$FP_F/evidence" -maxdepth 1 -name 'P13-*' | wc -l | tr -d ' ') $(_fp_claude_p) $(_fp_launches) $(_fp_p13 'd["spend"]["spent_usd"]') $(_fp_seq) $(_fp_p13 '"yes" if d["probes"]["P13"]["result"] == "go" else "no"')" "P13 evidence folders, claude_p, claude -p starts, spent_usd, pass_seq, P13 go"
e2e_describe "(iii) the record keyed to that process's own PATH and cwd (fe_record_context), the same run"
fe_record_context launchd
FP_EV=$(find "$FP_F/evidence" -maxdepth 1 -name 'P13-*' | wc -l | tr -d ' ')
_fp_sched
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_out "PASS p1 "
e2e_expect_equal "$FP_EV 0 $FP_SPENT 1" "$(find "$FP_F/evidence" -maxdepth 1 -name 'P13-*' | wc -l | tr -d ' ') $(_fp_launches) $(_fp_p13 'd["spend"]["spent_usd"]') $(_fp_seq)" "P13 evidence folders (no re-run), claude -p starts, spent_usd, pass_seq"
_fp_env_after

_flow_test_begin "runner: run under a person's terminal, and next --executor interactive and probe --environment from a caller with a claude ancestor and no terminal, are not refused when they claim no launch context (fp-env-lc-terminal-and-executor-allowed, decisions O2)"
_fp_rn_base fp-env-lc-terminal-and-executor-allowed "a record with no launch-context keys; FLOW_FACTORY_LAUNCH_CONTEXT unset; run from a pty, next and probe from a default-mode session stub (a claude-named ancestor, no terminal); then next from the stub claiming launchd as the control that the check is live"
# Source: plan 1c B20 scenario 8; decisions O2 (run is always checked and a
# person's terminal passes; next and probe are refused only when they claim
# a context that does not match the record; a caller that claims none is
# never refused) and "Settled by the sources" (terminal runners and the
# interactive executor do not read P13). No mutant is named for this
# scenario; its last step is the control that the same next is refused
# when it does claim a context.
FP_EV=$(find "$FP_F/evidence" -maxdepth 1 -name 'P13-*' | wc -l | tr -d ' ')
e2e_describe "run --once --no-merge under a terminal of its own"
fe_person_terminal x "$FP_W" run --once --no-merge
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT)"
e2e_expect_out "RUNNER_STARTED mode=once"
e2e_expect_no_out "FACTORY_REFUSED=launch_context"
e2e_describe "next --executor interactive and probe --environment --only P15 from a default-mode session stub"
fe_session_stub s1 default "$FP_W" next --executor interactive
e2e_expect_equal "0" "$E2E_RC" "next: exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_no_out "FACTORY_REFUSED="
fe_session_stub s1 default "$FP_W" probe --environment --sandbox "$FP_SANDBOX" --github-api "$(e2e_stub_url api)" --only P15
e2e_expect_equal "0" "$E2E_RC" "probe: exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_no_out "FACTORY_REFUSED="
e2e_expect_equal "$FP_EV 0" "$(find "$FP_F/evidence" -maxdepth 1 -name 'P13-*' | wc -l | tr -d ' ') $(_fp_launches)" "P13 evidence folders, claude -p starts (none of the three reads P13)"
e2e_describe "the control: the same next claiming launchd, which the record does not hold"
fe_session_stub s1 default env FLOW_FACTORY_LAUNCH_CONTEXT=launchd "$FP_W" next --executor interactive --scheduled
e2e_expect_equal "5" "$E2E_RC" "exit status"
e2e_expect_out "FACTORY_REFUSED=launch_context check=context_mismatch"
fe_session_stub_end s1
_fp_env_after

_flow_test_begin "runner: a re-checked P13 that fails a check stops the runner before any pass, and says so in runner.log (RN8, AC6)"
_fp_rn_base fp-rn8-check "P13 go for the runner's own plist after one approved run, then its timeout_path changed and gh auth status failing"
_fp_approve
_fp_sched
FP_SEQ=$(_fp_seq)
_fp_tool_changed
printf 'auth status\n' > "$E2E_BIN/gh-fail"
_fp_sched
FP_STOP="RUNNER_STOPPED probes_failed=launch_context check=gh_auth_status next: fix the plist (flow-factory.sh runner print-launchd) and restart the agent"
e2e_expect_equal "5 $FP_STOP" "$E2E_RC $E2E_OUT" "exit status and stdout"
e2e_expect_equal "1 $FP_SEQ" "$(grep -cF "$FP_STOP" "$FP_F/runner.log") $(_fp_seq)" "the line in runner.log, and pass_seq"
e2e_expect_equal "0" "$(find "$FP_F/jobs" -name '*.lease.json' 2>/dev/null | wc -l | tr -d ' ')" "leases"
_fp_env_after

_flow_test_begin "runner: with the factory disabled, run --scheduled still re-runs and records P13 first, then refuses its pass (RN-G1b, RN-P3)"
_fp_rn_base fp-rn-g1b-gate "P13 go for the runner's own plist after one approved run, then its timeout_path changed and flow.factory.enabled false"
_fp_approve
_fp_sched
FP_SEQ=$(_fp_seq)
_fp_tool_changed
e2e_user_settings '{"flow": {"factory": {"enabled": false, "worker": {"ghTokenKeychainService": "flow-factory-gh-token"}}}}'
FP_EV=$(find "$FP_F/evidence" -maxdepth 1 -name 'P13-*' | wc -l | tr -d ' ')
_fp_sched
e2e_expect_equal "5" "$E2E_RC" "exit status"
e2e_expect_line "FACTORY_REFUSED=disabled next: set flow.factory.enabled"
e2e_expect_equal "$((FP_EV + 1)) 2 $FP_SEQ" "$(find "$FP_F/evidence" -maxdepth 1 -name 'P13-*' | wc -l | tr -d ' ') $(_fp_launches) $(_fp_seq)" "P13 evidence folders, claude -p starts, pass_seq"
_fp_env_after

_flow_test_begin "runner: probe --environment --launch-context claiming a context it has not recorded is not refused, and records it without spending (RN-O2, decisions O2, O11)"
_fp_rn_base fp-rn-o2-record "a record with no launch-context keys; probe --environment --launch-context from fe_detached with FLOW_FACTORY_LAUNCH_CONTEXT=launchd and no approval"
fe_detached --timeout 300 env FLOW_FACTORY_LAUNCH_CONTEXT=launchd "$FP_W" probe --environment --launch-context
e2e_expect_equal "0 not_run approval 0 launchd" "$E2E_RC $(_fp_claude_p) $(_fp_launches) $(_fp_p13 'd["probes"]["P13"]["keyed_on"]["launch_context"]')" "exit status, claude_p, claude -p starts, P13's context"
e2e_expect_no_out "check=context_mismatch"
# RN-O2's control for probe (impl-notes "Lead decisions after wave 10" item
# 5): P13 keyed to another hash; probe --environment --only P15 claiming
# launchd is refused before any probe runs, and the same call with no claim
# runs (decisions O2: a caller that claims no context is never refused).
e2e_describe "RN-O2's control: P13's entry keyed to another hash; probe --environment --only P15 from fe_detached claiming launchd, then the same call with no claim"
_fp_other_hash
FP_SUM=$(_e2e_sha256 "$E2E_REPO/$FP_REC")
fe_detached --timeout 300 env FLOW_FACTORY_LAUNCH_CONTEXT=launchd "$FP_W" probe --environment --sandbox "$FP_SANDBOX" --github-api "$(e2e_stub_url api)" --only P15
e2e_expect_equal "5" "$E2E_RC" "the claimed call: exit status"
e2e_expect_out "FACTORY_REFUSED=launch_context check=context_mismatch"
e2e_expect_equal unchanged "$([ "$(_e2e_sha256 "$E2E_REPO/$FP_REC")" = "$FP_SUM" ] && echo unchanged || echo changed)" "the record after the claimed call"
fe_detached "$FP_W" probe --environment --sandbox "$FP_SANDBOX" --github-api "$(e2e_stub_url api)" --only P15
e2e_expect_equal "0" "$E2E_RC" "the call with no claim: exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_no_out "check=context"
e2e_expect_equal changed "$([ "$(_e2e_sha256 "$E2E_REPO/$FP_REC")" = "$FP_SUM" ] && echo unchanged || echo changed)" "the record after the call with no claim (P15 recorded)"
_fp_env_after

_flow_test_begin "runner: after a gh upgrade a scheduled runner re-runs P13 and its pass's environment re-run passes; with a signer that a runner with no terminal or agent cannot use, the re-run pauses launches with its status line, and a P13 re-run stops the runner (RN16)"
_fp_rn_base fp-rn16-gh "P13 go for the runner's own plist after one approved run; syncIntervalSeconds 0, so each pass runs the environment re-run"
# Source: design e2e_tests L49 (with a changed gh version under a scheduled
# runner with no terminal, the automatic environment re-run passes when
# signing needs no terminal, and pauses launches with its status line when
# it does); design phasing L29 (a signed commit that needs a terminal fails
# the re-run); plan B17 interface contract (P13's own keyed_on holds the tool
# versions, so a gh upgrade re-runs P13 in a context the record holds go
# for, spending without asking; a P13 that is not go stops the runner with
# RUNNER_STOPPED). The signer that needs what a scheduled runner lacks is
# the fixture's signer-needs-agent (it fails with no SSH_AUTH_SOCK), not
# signer-hangs: that one signs after 60 s, which both the environment
# re-run's and P13's 10 s call limits cut off (RN-ST below). Inferred:
# with gh changed, the scheduled check's P13 re-run comes before the pass's
# environment re-run, and P13 has a signing part of its own, so after an
# upgrade the runner stops there (RUNNER_STOPPED check=signing); the
# environment re-run's PAUSED line is what pauses launches when signing
# breaks with the tools unchanged.
e2e_user_settings '{"flow": {"factory": {"enabled": true, "syncIntervalSeconds": 0, "worker": {"ghTokenKeychainService": "flow-factory-gh-token"}}}}'
cp "$FP_FIXTURES/bin/signer" "$E2E_BIN/"
_fp_approve
_fp_sched
e2e_expect_equal "0 1" "$E2E_RC $(_fp_launches)" "the approved run: exit status, claude -p starts ($E2E_OUT $E2E_ERR)"
e2e_describe "gh upgraded to 2.81.0, signing set up with a signer that needs no person: run --scheduled"
sed -i.bak 's/2\.80\.0/2.81.0/g' "$E2E_BIN/gh" && rm -f "$E2E_BIN/gh.bak"
printf '[commit]\n\tgpgsign = true\n[user]\n\tsigningkey = 0123456789ABCDEF\n[gpg]\n\tprogram = %s\n' "$E2E_BIN/signer" > "$E2E_HOME/.gitconfig"
FP_SEQ=$(_fp_seq)
jq '.env_recheck_at = "2000-01-01T00:00:00Z"' "$FP_F/state.json" > "$FP_F/state.json.t" && mv "$FP_F/state.json.t" "$FP_F/state.json"
fe_detached --timeout 300 env -u SSH_AUTH_SOCK FLOW_FACTORY_LAUNCH_CONTEXT=launchd "$FP_W" run --scheduled --once --no-merge
e2e_expect_equal "0" "$E2E_RC" "the run after the upgrade: exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal ran "$([ "$(jq -r .env_recheck_at "$FP_F/state.json")" != "2000-01-01T00:00:00Z" ] && echo ran || echo 'not run')" "the pass's environment re-run (env_recheck_at rewritten)"
e2e_expect_out "PASS p$((FP_SEQ + 1)) "
e2e_expect_no_out "PAUSED probes_failed"
e2e_expect_equal "2 gh version 2.81.0 (2026-10-01) null" "$(_fp_launches) $(_fp_p13 'd["probes"]["P13"]["keyed_on"]["gh_version"]') $(jq -r '.env_failed_check' "$FP_F/state.json")" "claude -p starts, P13's gh_version, env_failed_check"
e2e_expect_equal "gh version 2.81.0 (2026-10-01)" "$(_fp_p13 'd["groups"]["environment"]["keyed_on"]["gh_version"]')" "the environment group's gh_version"
e2e_describe "the same tools, the signer now needing an SSH agent the runner does not have: run --scheduled; P13 is current, and the pass's environment re-run fails on signing"
: > "$E2E_BIN/signer-needs-agent"
FP_SEQ=$(_fp_seq)
fe_detached --timeout 300 env -u SSH_AUTH_SOCK FLOW_FACTORY_LAUNCH_CONTEXT=launchd "$FP_W" run --scheduled --once --no-merge
e2e_expect_equal "0" "$E2E_RC" "the run with a signer that needs an agent: exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_out "PASS p$((FP_SEQ + 1)) "
e2e_expect_line "PAUSED probes_failed=environment check=signing next: flow-factory.sh probe --environment (from a terminal when check=signing)"
e2e_expect_equal "2 signing" "$(_fp_launches) $(jq -r '.env_failed_check' "$FP_F/state.json")" "claude -p starts (P13 not re-run), env_failed_check"
e2e_expect_equal 1 "$(grep -c ' PAUSED probes_failed=environment check=signing ' "$FP_F/runner.log")" "the PAUSED line in runner.log"
e2e_describe "gh upgraded again to 2.82.0 with the signer still needing an agent: run --scheduled re-runs P13, whose signing part is no-go, so the runner stops before any pass"
sed -i.bak 's/2\.81\.0/2.82.0/g' "$E2E_BIN/gh" && rm -f "$E2E_BIN/gh.bak"
FP_SEQ=$(_fp_seq)
fe_detached --timeout 300 env -u SSH_AUTH_SOCK FLOW_FACTORY_LAUNCH_CONTEXT=launchd "$FP_W" run --scheduled --once --no-merge
e2e_expect_equal "5 RUNNER_STOPPED probes_failed=launch_context check=signing next: fix the plist (flow-factory.sh runner print-launchd) and restart the agent" "$E2E_RC $E2E_OUT" "the run after the second upgrade: exit status and stdout"
e2e_expect_equal "$FP_SEQ no-go" "$(_fp_seq) $(_fp_p13 'd["probes"]["P13"]["parts"]["signing"]["result"]')" "pass_seq, P13's signing part"
rm -f "$E2E_BIN/signer-needs-agent" "$E2E_HOME/.gitconfig"
_fp_env_after

_flow_test_begin "environment: P13's keychain_read reads the worker token in the launch context, records its length and never its value (fp-env-p13-keychain)"
_fp_rn_base fp-env-p13-keychain "the security stand-in answers with the fixture token; then it exits 44 as for a missing item; then the setting is unset; each time probe --environment --launch-context from fe_detached with FLOW_FACTORY_LAUNCH_CONTEXT=launchd"
# Source: plan 1c B20 interface contract (P13 keychain_read: the exit
# status and byte count, never the value; go, no-go, not_run when the
# setting is unset); read_keychain_token's reasons (plan 1c B9).
fe_detached --timeout 300 env FLOW_FACTORY_LAUNCH_CONTEXT=launchd "$FP_W" probe --environment --launch-context
e2e_expect_equal "0" "$E2E_RC" "the token answers: exit status ($E2E_OUT $E2E_ERR)"
FP_EV=$(_fp_p13 'd["probes"]["P13"]["evidence"]')
e2e_expect_equal "go ${#FP_KEYCHAIN_VALUE} True" "$(_fp_p13 'd["probes"]["P13"]["parts"]["keychain_read"]["result"]') $(_fp_get "$E2E_REPO/.flow/factory/$FP_EV/facts.json" '"%s %s" % (d["keychain_read"]["bytes"], d["keychain_read"]["read"])')" "the token answers: the part, the byte count, read"
e2e_expect_equal "" "$(grep -rlF "$FP_KEYCHAIN_VALUE" "$E2E_REPO/.flow" 2>/dev/null)" "files under .flow holding the token"
printf 'missing\n' > "$E2E_BIN/security-behaviour"
fe_detached --timeout 300 env FLOW_FACTORY_LAUNCH_CONTEXT=launchd "$FP_W" probe --environment --launch-context
e2e_expect_equal "0 no-go yes" "$E2E_RC $(_fp_p13 '"%s %s" % (d["probes"]["P13"]["parts"]["keychain_read"]["result"], "yes" if "token-missing" in d["probes"]["P13"]["parts"]["keychain_read"]["reason"] else d["probes"]["P13"]["parts"]["keychain_read"]["reason"])')" "security exits 44: exit status, the part, its reason"
rm -f "$E2E_BIN/security-behaviour"
e2e_user_settings '{"flow": {"factory": {"enabled": true}}}'
fe_detached --timeout 300 env FLOW_FACTORY_LAUNCH_CONTEXT=launchd "$FP_W" probe --environment --launch-context
e2e_expect_equal "0 not_run" "$E2E_RC $(_fp_p13 'd["probes"]["P13"]["parts"]["keychain_read"]["result"]')" "the setting unset: exit status and the part"
_fp_env_after

_flow_test_begin "environment: P13's engine_fetch runs the engine's fetch with the gh credential helper in the launch context (fp-env-p13-engine-fetch)"
_fp_rn_base fp-env-p13-engine-fetch "a git that logs each call's arguments in front of the real git; the local bare origin, then the origin set to a plain HTTP stub that answers 401 with gh auth git-credential failing"
# Source: plan 1c B20 (fp-env-p13-engine-fetch); the expected argument
# list is B4's fetch_origin argv (GT1: git_argv's two pairs, the empty
# helper reset and the gh helper, fetch_base's flags, one refspec per
# branch).
FP_GITLOG="$E2E_DIR/git-argv.log"
printf '#!/bin/bash\nprintf "%%s\\x1f" "$@" >> %q\nprintf "\\n" >> %q\nexec %q "$@"\n' "$FP_GITLOG" "$FP_GITLOG" "$FP_REAL_GIT" > "$E2E_BIN/git"
chmod +x "$E2E_BIN/git"
fe_detached --timeout 300 env FLOW_FACTORY_LAUNCH_CONTEXT=launchd "$FP_W" probe --environment --launch-context
e2e_expect_equal "0 go" "$E2E_RC $(_fp_p13 'd["probes"]["P13"]["parts"]["engine_fetch"]["result"]')" "the local origin: exit status and the part ($E2E_OUT $E2E_ERR)"
FP_FETCH=$(tr '\037' ' ' < "$FP_GITLOG" | grep -F -- '-c credential.helper= -c credential.helper=!gh auth git-credential fetch -q --no-write-fetch-head --no-tags --no-recurse-submodules --no-auto-gc origin +refs/heads/main:refs/remotes/origin/main' | wc -l | tr -d ' ')
e2e_expect_equal "1" "$FP_FETCH" "logged fetches with the helper pair, fetch_base's flags and the refspec"
e2e_describe "the origin set to the HTTP stub, which answers 401 and serves no repository, and gh auth git-credential failing"
e2e_stub_start web '{"status": 401, "body": {"message": "Requires authentication"}}'
FP_CONFIG_SAVED=$(cat "$E2E_REPO/.git/config")
(cd "$E2E_REPO" && command git remote set-url origin "$(e2e_stub_url web)/origin.git")
printf 'auth git-credential get\n' > "$E2E_BIN/gh-fail"
fe_detached --timeout 300 env FLOW_FACTORY_LAUNCH_CONTEXT=launchd "$FP_W" probe --environment --launch-context
printf '%s\n' "$FP_CONFIG_SAVED" > "$E2E_REPO/.git/config"
rm -f "$E2E_BIN/gh-fail"
e2e_expect_equal "0 no-go yes" "$E2E_RC $(_fp_p13 '"%s %s" % (d["probes"]["P13"]["parts"]["engine_fetch"]["result"], "yes" if "fetch_failed git fetch exited" in d["probes"]["P13"]["parts"]["engine_fetch"]["reason"] else d["probes"]["P13"]["parts"]["engine_fetch"]["reason"])')" "the stub: exit status, the part, its reason naming git's exit"
_fp_env_after

_flow_test_begin "runner: P13's signing check stops a signer that has not returned within 10 s and records it as no-go signer_timeout (RN-ST)"
_fp_rn_base fp-rn-st-signer "signing set up with the fixture's signer-hangs, which waits 60 s before it signs; probe --environment --launch-context from fe_detached with FLOW_FACTORY_LAUNCH_CONTEXT=launchd"
# Source: impl-notes "Lead decisions after wave 11" item 2 (P13's signing
# check gets the environment re-run's call limit, 10 s; a signer that has not
# returned by then is killed and recorded as signing no-go with reason
# signer_timeout). The signer signs after 60 s, so a check with no limit
# would wait it out and record go (the RN16 note above).
cp "$FP_FIXTURES/bin/signer" "$E2E_BIN/"
: > "$E2E_BIN/signer-hangs"
printf '[commit]\n\tgpgsign = true\n[user]\n\tsigningkey = 0123456789ABCDEF\n[gpg]\n\tprogram = %s\n' "$E2E_BIN/signer" > "$E2E_HOME/.gitconfig"
fe_detached --timeout 300 env -u SSH_AUTH_SOCK FLOW_FACTORY_LAUNCH_CONTEXT=launchd "$FP_W" probe --environment --launch-context
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "no-go signer_timeout" "$(_fp_p13 '"%s %s" % (d["probes"]["P13"]["parts"]["signing"]["result"], d["probes"]["P13"]["parts"]["signing"]["reason"].split(":")[0])')" "P13's signing part and the start of its reason"
e2e_expect_equal "no-go" "$(_fp_p13 'd["probes"]["P13"]["result"]')" "P13's result"
e2e_expect_equal "yes" "$(_fp_p13 '"yes" if "within 10 s" in d["probes"]["P13"]["parts"]["signing"]["reason"] else d["probes"]["P13"]["parts"]["signing"]["reason"]')" "the reason names the 10 s limit"
e2e_expect_equal "" "$(pgrep -f "$E2E_BIN/signer" 2>/dev/null)" "signer processes left running after the probe"
rm -f "$E2E_BIN/signer-hangs" "$E2E_HOME/.gitconfig"
_fp_env_after

# P13's refusal checks (plan 1c B20 step 3; decisions O2; map-probes R1,
# R5). Ways it can be wrong, written down before the checks:
#   LC1 a check runs against the person's F (a pass, runner.lock, a P7 or
#       P13 evidence folder there), or sends a request to the target
#       repository through the environment re-run's write check
#   LC2 a child runs run --scheduled, so P13 starts P13 again
#   LC3 a check counts any exit 5 as a refusal, so a child stopped for
#       another reason (interpreter_missing, the session check) passes
#   LC4 a control counts a usage error (exit 2) or a refusal as allowed
#   LC5 the part stays deferred or go when next ignores a claimed context
# _fp_argv_copy — run this scenario against a plugin copy whose
# flow-factory.sh appends "<cwd><TAB><arguments>" to $FP_ARGV_LOG and then
# runs the shipped wrapper (copied beside it as flow-factory.orig.sh), so
# every call, the top-level one and each child P13 starts, is logged. The
# log's path is read from bin/flow-factory.argv-log beside it, so the
# wrapper's own text (whose sha256 the artifact records) names no scratch
# path.
_fp_argv_copy() {
  FP_ARGV_LOG="$E2E_DIR/wrapper-argv.log"
  e2e_plugin_copy bin/flow-factory.orig.sh "#!/bin/bash"
  cp "$E2E_PLUGIN_DIR/bin/flow-factory.sh" "$E2E_ACTIVE_PLUGIN/bin/flow-factory.orig.sh"
  e2e_plugin_copy bin/flow-factory.argv-log "$FP_ARGV_LOG"
  e2e_plugin_copy bin/flow-factory.sh "#!/bin/bash
printf '%s\\t%s\\n' \"\$PWD\" \"\$*\" >> \"\$(cat \"\$(dirname -- \"\$0\")/flow-factory.argv-log\")\"
exec /bin/bash \"\$(dirname -- \"\$0\")/flow-factory.orig.sh\" \"\$@\""
  FP_W="$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh"
}
# _fp_children — the logged calls made from P13's scratch checkout
# (<P13's scratch>/context-checks/main): the children of its checks.
_fp_children() {
  [ -f "$FP_ARGV_LOG" ] || return 0
  awk -F '\t' '$1 ~ /\/context-checks\/main$/ { print $2 }' "$FP_ARGV_LOG"
}
# _fp_checks <expression over the rows r of P13's context-checks.jsonl>
_fp_checks() {
  local ev; ev=$(_fp_p13 'd["probes"]["P13"]["evidence"]')
  python3 - "$E2E_REPO/.flow/factory/$ev/context-checks.jsonl" "$1" <<'PY'
import json, sys
r = [json.loads(ln) for ln in open(sys.argv[1], encoding="utf-8")]
print(eval(sys.argv[2]))
PY
}
FP_CHECK_NAMES="run_detached next_other_context probe_other_context next_no_claim probe_no_claim next_own_context probe_own_context run_terminal"

_flow_test_begin "runner: P13's refusal checks run against a scratch factory, refuse an unmatched context and accept the controls, and leave the person's factory and the target repository alone (fp-env-lc-unmatched, fp-env-lc-checks-scratch, LC1-LC4)"
_fp_rn_base fp-env-lc-unmatched "a plugin copy that logs every flow-factory.sh call; P3's facts name the write-check stub as the target API; probe --environment --launch-context from fe_detached with FLOW_FACTORY_LAUNCH_CONTEXT=launchd after the approval step"
# Source: plan 1c B20 step 3 and its scenarios 6 and fp-env-lc-checks-scratch;
# decisions O2 (only a claimed, unmatched context is refused; run is always
# checked) and O11; plan 1c B17 (run's case (1) a person's terminal, case
# (2) --scheduled). The expected lines are B17's refusal lines.
_fp_argv_copy
_fp_env_run -- --only P3
e2e_expect_equal "0" "$E2E_RC" "the P3 run that gives the record P3's facts ($E2E_OUT $E2E_ERR)"
e2e_stub_start recheck '{"status": 403, "body": {"message": "no"}}'
fe_record_token_check "$(e2e_stub_url recheck)"
_fp_approve
FP_P7_BEFORE=$(find "$FP_F/evidence" -maxdepth 1 -name 'P7-*' | wc -l | tr -d ' ')
fe_detached --timeout 300 env FLOW_FACTORY_LAUNCH_CONTEXT=launchd "$FP_W" probe --environment --launch-context
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "go go False" "$(_fp_p13 '"%s %s %s" % (d["probes"]["P13"]["parts"]["unmatched_context_refused"]["result"], d["probes"]["P13"]["result"], d["probes"]["P13"]["stand_in"])')" "the part, P13, P13's stand_in"
e2e_expect_equal "$FP_CHECK_NAMES" "$(_fp_checks '" ".join(x["check"] for x in r)')" "the checks, in order"
e2e_expect_equal "8 0" "$(_fp_checks '"%d %d" % (sum(x["ok"] for x in r), sum(1 for x in r if not x["ok"]))')" "checks passed, failed"
e2e_expect_equal "5 FACTORY_REFUSED=launch_context check=no_terminal" "$(_fp_checks '"%s %s" % (r[0]["rc"], r[0]["lines"][0].split(" next:")[0])')" "run --once --no-merge from a detached process with the context set: its exit and line"
e2e_expect_equal "5 check=context_mismatch|5 check=context_mismatch" "$(_fp_checks '"|".join("%s %s" % (x["rc"], x["lines"][0].split(" ")[1]) for x in r[1:3])')" "next and probe claiming another context: exits and checks"
e2e_expect_equal "none" "$(_fp_checks '" ".join(x["check"] for x in r[3:] if any(l.startswith("FACTORY_REFUSED=launch_context") for l in x["lines"])) or "none"')" "controls with a launch-context refusal"
e2e_expect_equal "0 0 0 0 0" "$(_fp_checks '" ".join(str(x["rc"]) for x in r[3:] if x["check"] != "run_terminal") + " " + str(r[7]["rc"])')" "the controls' exit statuses (next with the factory enabled, probe, run under a terminal)"
e2e_expect_equal "yes" "$(_fp_checks '"yes" if r[7]["terminal"] and any(l.startswith("RUNNER_STARTED mode=once") for l in r[7]["lines"]) else r[7]')" "run under a terminal of its own ran its pass"
e2e_describe "LC2: the children the copy's wrapper logged, from the scratch checkout"
e2e_expect_equal "8" "$(_fp_children | wc -l | tr -d ' ')" "logged child calls"
e2e_expect_equal "" "$(_fp_children | awk '$1 == "run" && / --scheduled( |$)/')" "children running run --scheduled"
e2e_describe "LC1: the person's factory and the target repository"
e2e_expect_equal "absent absent absent $FP_P7_BEFORE" "$([ -e "$FP_F/runner.lock" ] && echo present || echo absent) $([ -e "$FP_F/runner.log" ] && echo present || echo absent) $(jq -r 'if .pass_seq then "present" else "absent" end' "$FP_F/state.json" 2>/dev/null || echo absent) $(find "$FP_F/evidence" -maxdepth 1 -name 'P7-*' | wc -l | tr -d ' ')" "the person's F: runner.lock, runner.log, pass_seq, P7 evidence folders"
e2e_expect_equal "1" "$(find "$FP_F/evidence" -maxdepth 1 -name 'P13-*' | wc -l | tr -d ' ')" "P13 evidence folders in the person's F"
FP_LOG=$(e2e_stub_log recheck)
e2e_expect_equal "0" "$(if [ -f "$FP_LOG" ]; then wc -l < "$FP_LOG" | tr -d ' '; else echo 0; fi)" "requests the write-check stub received"
FP_EV=$(_fp_p13 'd["probes"]["P13"]["evidence"]')
e2e_expect_equal "none equal no_room" "$(python3 - "$E2E_REPO/.flow/factory/$FP_EV/context-record.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
p3 = d["probes"].get("P3", {}).get("facts", {}).get("worker_token")
print("none" if p3 is None else p3, "equal" if d["factory_path"].endswith("/main/.flow/factory") else d["factory_path"],
      "no_room" if d["spend"]["cap_usd"] == d["spend"]["spent_usd"] else d["spend"])
PY
)" "the scratch record the children started from: P3's worker_token, its factory_path, its spend"
e2e_describe "the same checks with flow.factory.enabled false in the user settings (decisions O2: a control may stop at the enabled gate)"
e2e_user_settings '{"flow": {"factory": {"enabled": false, "worker": {"ghTokenKeychainService": "flow-factory-gh-token"}}}}'
_fp_other_hash
_fp_approve
fe_detached --timeout 300 env FLOW_FACTORY_LAUNCH_CONTEXT=launchd "$FP_W" probe --environment --launch-context
e2e_expect_equal "0 go" "$E2E_RC $(_fp_p13 'd["probes"]["P13"]["parts"]["unmatched_context_refused"]["result"]')" "exit status and the part ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "5 5 5" "$(_fp_checks '" ".join(str(x["rc"]) for x in r if x["check"] in ("next_no_claim", "next_own_context", "run_terminal"))')" "next and run stop at the enabled gate"
_fp_env_after

_flow_test_begin "runner: P13's refusal checks fail when next ignores a claimed context, also when it then exits 5 for another reason, or has no --scheduled flag (LC5, LC3, fp-env-lc-unmatched's plugin copies)"
_fp_rn_base fp-env-lc-unmatched-copies "a plugin copy whose next skips the claimed-context check; then one whose next refuses --scheduled as an unknown argument"
_fp_approve
_fp_copy_edit bin/_flow_factory.py 'line = claimed_context_refusal("--scheduled" in argv[1:])' 'line = None'
FP_W="$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh"
fe_detached --timeout 300 env FLOW_FACTORY_LAUNCH_CONTEXT=launchd "$FP_W" probe --environment --launch-context
e2e_expect_equal "0 no-go yes no-go" "$E2E_RC $(_fp_p13 '"%s %s %s" % (d["probes"]["P13"]["parts"]["unmatched_context_refused"]["result"], "yes" if d["probes"]["P13"]["parts"]["unmatched_context_refused"]["reason"].startswith("next_other_context (next ") else d["probes"]["P13"]["parts"]["unmatched_context_refused"]["reason"], d["probes"]["P13"]["result"])')" "next ignoring the claim: exit, the part, its reason naming next, P13"
e2e_describe "LC3: the same copy with flow.factory.enabled false, so next claiming another context exits 5 at the enabled gate, which is not the launch-context refusal"
e2e_user_settings '{"flow": {"factory": {"enabled": false, "worker": {"ghTokenKeychainService": "flow-factory-gh-token"}}}}'
_fp_other_hash
_fp_approve
fe_detached --timeout 300 env FLOW_FACTORY_LAUNCH_CONTEXT=launchd "$FP_W" probe --environment --launch-context
e2e_expect_equal "0 no-go" "$E2E_RC $(_fp_p13 'd["probes"]["P13"]["parts"]["unmatched_context_refused"]["result"]')" "exit status and the part ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "next_other_context 5 FACTORY_REFUSED=disabled" "$(_fp_checks '" ".join("%s %s %s" % (x["check"], x["rc"], x["lines"][0].split(" ")[0]) for x in r if not x["ok"])')" "the failed check, its exit status and first word (the enabled gate's line)"
e2e_user_settings '{"flow": {"factory": {"enabled": true, "worker": {"ghTokenKeychainService": "flow-factory-gh-token"}}}}'
cp "$E2E_PLUGIN_DIR/bin/_flow_factory.py" "$E2E_ACTIVE_PLUGIN/bin/_flow_factory.py"
_fp_copy_edit bin/_flow_factory_next.py 'elif a == "--scheduled":' 'elif a == "--scheduled-not-taken":'
_fp_other_hash
_fp_approve
fe_detached --timeout 300 env FLOW_FACTORY_LAUNCH_CONTEXT=launchd "$FP_W" probe --environment --launch-context
e2e_expect_equal "0 no-go" "$E2E_RC $(_fp_p13 'd["probes"]["P13"]["parts"]["unmatched_context_refused"]["result"]')" "next without --scheduled: exit and the part"
e2e_expect_equal "next_own_context 2" "$(_fp_checks '" ".join("%s %s" % (x["check"], x["rc"]) for x in r if not x["ok"])')" "the failed check and its exit status (a usage error)"
_fp_env_after

_flow_test_begin "runner: a P13 check child that gets no answer within the call limit is stopped, and the part is not_run, never no-go (LC6, E17)"
_fp_rn_base fp-env-lc-child-hangs "a plugin copy whose next sleeps 600 s before doing anything; probe --environment --launch-context --call-timeout-seconds 20 from fe_detached with FLOW_FACTORY_LAUNCH_CONTEXT=launchd"
# Source: E17's rule (a check whose call got no answer is not_run); plan 1c
# B20 step 3 (each check starts the real command as a process). next's
# refusal of a claimed other context is made before next's own code, so
# only the children that reach cmd_next hang.
_fp_copy_edit bin/_flow_factory_next.py 'def cmd_next(argv):' $'def cmd_next(argv):\n    time.sleep(600)'
FP_W="$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh"
fe_detached --timeout 300 env FLOW_FACTORY_LAUNCH_CONTEXT=launchd "$FP_W" probe --environment --launch-context --call-timeout-seconds 20
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "not_run yes yes" "$(_fp_p13 '(lambda p: "%s %s %s" % (p["result"], "yes" if "next_no_claim (next --executor headless): no answer (timed out after 20 s)" in p["reason"] else p["reason"], "yes" if "next_own_context" in p["reason"] else "no"))(d["probes"]["P13"]["parts"]["unmatched_context_refused"])')" "the part, and its reason naming the two next children that got no answer"
e2e_expect_equal "" "$(pgrep -f 'fp-env-lc-child-hangs/plugin/bin/_flow_factory' 2>/dev/null)" "processes of the plugin copy left running after the probe"
_fp_env_after

_flow_test_begin "runner: run --scheduled re-runs P13 once, runs no pass while P13 checks, and P13's checks start no run --scheduled (RN-P3)"
_fp_rn_base fp-rn-p3-once "a plugin copy that logs every flow-factory.sh call; the record keyed to the runner's own plist with P13's timeout_path changed, the cap with room, the claude stand-in"
# Source: plan 1c B17 RN-P3; plan 1c B20 step 3 (no child runs run
# --scheduled, the only caller that re-runs P13).
_fp_argv_copy
_fp_approve
_fp_sched
e2e_expect_equal "0" "$E2E_RC" "the approved run ($E2E_OUT $E2E_ERR)"
_fp_tool_changed
FP_EV=$(find "$FP_F/evidence" -maxdepth 1 -name 'P13-*' | wc -l | tr -d ' ')
FP_SEQ=$(_fp_seq)
FP_N=$(_fp_launches)
: > "$FP_ARGV_LOG"
fe_detached --timeout 300 env FLOW_FACTORY_LAUNCH_CONTEXT=launchd "$FP_W" run --scheduled --once --no-merge
e2e_expect_equal "0" "$E2E_RC" "run --scheduled ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "$((FP_EV + 1)) $((FP_N + 1)) $((FP_SEQ + 1))" "$(find "$FP_F/evidence" -maxdepth 1 -name 'P13-*' | wc -l | tr -d ' ') $(_fp_launches) $(_fp_seq)" "P13 evidence folders, claude -p starts, pass_seq"
e2e_expect_equal "go" "$(_fp_p13 'd["probes"]["P13"]["parts"]["unmatched_context_refused"]["result"]')" "the part"
e2e_expect_equal "8" "$(_fp_children | wc -l | tr -d ' ')" "the children P13 started"
e2e_expect_equal "" "$(_fp_children | awk '$1 == "run" && / --scheduled( |$)/')" "children running run --scheduled"
e2e_expect_equal "1" "$(awk -F '\t' '$2 ~ /^run / && $2 ~ / --scheduled( |$)/' "$FP_ARGV_LOG" | wc -l | tr -d ' ')" "run --scheduled calls in the whole log (the test's own)"
FP_PASS_AT=$(sed -n "s/^\([^ ]*\) PASS p$((FP_SEQ + 1)) .*/\1/p" "$FP_F/runner.log" | head -1)
FP_P13_AT=$(_fp_p13 'd["groups"]["environment"]["ran_at"]')
e2e_expect_equal "yes" "$([ -n "$FP_PASS_AT" ] && [[ ! "$FP_PASS_AT" < "$FP_P13_AT" ]] && echo yes || echo "no (pass $FP_PASS_AT, P13 $FP_P13_AT)")" "the pass started no earlier than P13 recorded"
# fp-runner-print-launchd-hash (plan 1c B20 scenario 9): the hash P13
# recorded is the sha256 of the plist runner print-launchd prints for the
# same PATH and folder.
fe_detached env FLOW_FACTORY_LAUNCH_CONTEXT=launchd "$FP_W" runner print-launchd
e2e_expect_equal "0 $(_fp_p13 'd["probes"]["P13"]["keyed_on"]["launch_context_sha256"]')" "$E2E_RC $(printf '%s\n' "$E2E_OUT" | shasum -a 256 | cut -d' ' -f1)" "runner print-launchd: exit status and the sha256 of its plist"
_fp_env_after

_flow_test_begin "platform: the plugin's own hooks are unchanged by every platform scenario (PL11)"
e2e_new fp-plat-hooks-unchanged
e2e_describe "the checksum of plugins/flow/hooks after the platform scenarios equals the one before"
e2e_expect_equal "$FP_HOOKS_SUM_BEFORE" "$(cd "$REPO_ROOT/plugins/flow/hooks" && find . -type f -print | LC_ALL=C sort | xargs cksum | cksum)" "hooks checksum"
