# shellcheck shell=bash
# flow-test: own-part
# The factory wrapper and its probe command, run in a scratch repository the
# way a flow command block runs them.
#
# Ways it can be wrong, written down before the checks:
#   W1 `context --mode` starts Python or reads the probe record, so an ordinary
#      flow run on a machine without Python 3.14 or without a probe record
#      fails instead of printing FACTORY_MODE=off
#   W2 `context --mode` prints off while a factory job variable is set, so a
#      worker would run flow's commands as if no factory were driving them
#   W3 a subcommand run with no probe record exits 0, or with a message a
#      caller cannot parse, instead of exit 5 and FACTORY_REFUSED=<reason>
#   W4 a temporary folder that cannot be made is reported as a missing
#      interpreter, sending the person to install Python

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
# The helpers the three probe files share (the scenario setups, the record
# readers, the scratch-factory drivers) and the values they read.
source "$REPO_ROOT/plugins/flow/tests/lib/factory-probe-e2e.sh" || {
  printf '%s\n' "cannot load tests/lib/factory-probe-e2e.sh" >&2
  return 1 2>/dev/null; exit 1
}

_flow_test_begin "factory wrapper: context --mode is off with no Python on PATH (W1)"
e2e_new fp-context-no-python
e2e_describe "with no factory variable set and every python removed from PATH, context --mode prints FACTORY_MODE=off and exits 0"
e2e_repo main
FP_PATH=$(e2e_path_without python3 python python3.14 python3.13 python3.12)
e2e_run_bin PATH="$FP_PATH" bin/flow-factory.sh context --mode
e2e_expect_equal "0" "$E2E_RC" "exit status"
e2e_expect_line "FACTORY_MODE=off"
assert_equal "FACTORY_MODE=off" "$E2E_OUT" "stdout is exactly the one line"

_flow_test_begin "factory wrapper: context --mode does not read a probe record (W1)"
e2e_new fp-context-bad-record
e2e_describe "an unreadable probe record in the factory state folder does not change context --mode"
e2e_repo main
mkdir -p "$E2E_REPO/.flow/factory"
printf 'not json' > "$E2E_REPO/.flow/factory/probes.json"
chmod 000 "$E2E_REPO/.flow/factory/probes.json"
e2e_run_bin bin/flow-factory.sh context --mode
chmod 600 "$E2E_REPO/.flow/factory/probes.json"
e2e_expect_equal "0" "$E2E_RC" "exit status"
assert_equal "FACTORY_MODE=off" "$E2E_OUT" "stdout is exactly the one line"

_flow_test_begin "factory wrapper: a factory variable without a probe record is refused (W2)"
e2e_new fp-context-job-set
# Source: design-step D-02 (for context --mode a refusal prints
# FACTORY_MODE=invalid, the reason on stderr, exit 0).
e2e_describe "with FLOW_FACTORY_JOB set and no probe record, context --mode is refused as FACTORY_MODE=invalid, not reported off"
e2e_repo main
e2e_run_bin FLOW_FACTORY_JOB=issue-7-j1 bin/flow-factory.sh context --mode
e2e_expect_equal "0" "$E2E_RC" "exit status"
assert_equal "FACTORY_MODE=invalid" "$E2E_OUT" "stdout is exactly the invalid line"
assert_equal "flow-factory.sh context: FACTORY_REFUSED=no_probe_record next: run the phase 0 probes" "$E2E_ERR" "stderr names the refusal"

_flow_test_begin "factory wrapper: other subcommands are refused with exit 5 (W3)"
for FP_SUB in next run status answer; do
  e2e_new "fp-refuse-$FP_SUB"
  e2e_describe "flow-factory.sh $FP_SUB has no probe record: exit 5 with a FACTORY_REFUSED line"
  e2e_repo main
  e2e_run_bin bin/flow-factory.sh "$FP_SUB"
  e2e_expect_equal "5" "$E2E_RC" "exit status for $FP_SUB"
  e2e_expect_out "FACTORY_REFUSED="
done

_flow_test_begin "factory wrapper: a temporary folder that cannot be made is refused as such, never as a missing interpreter (W4)"
e2e_new fp-probe-tmp-unwritable
e2e_describe "with TMPDIR naming a folder that does not exist, probe refuses with scratch_unwritable and exit 5, not python_missing"
e2e_repo main
e2e_run_bin TMPDIR="$E2E_DIR/no-such-folder" bin/flow-factory.sh probe --resolve-python
fe_mask_output 'flow-factory-py\.[A-Za-z0-9]+' flow-factory-py.XXXXXX
e2e_expect_equal "5" "$E2E_RC" "exit status"
e2e_expect_line "FACTORY_REFUSED=scratch_unwritable (mktemp -d in $E2E_DIR/no-such-folder failed)"
e2e_expect_no_out "python_missing"

# The probe record checker, `probe --verify-record <file>`.
#
# Ways it can be wrong, written down before the checks:
#   R1 a record missing one of the fifteen probes, or with a group whose tool
#      versions are empty, passes
#   R2 a probe run against a stand-in is accepted as go
#   R3 --dispositions passes a deferred probe with no phase issue, or a no-go
#      that names neither a fallback nor the phases it stops
#   R4 --writes-only-to passes a record whose gh call log shows a write to
#      another repository
#   R4b --writes-only-to reads only the shim's call log, so a gh or git run
#      by its full path, or an HTTP client sending to GitHub, in a command a
#      recorded run made, passes unseen; or a read made that way fails
#   R5 a probe recorded under other tool versions than its group's, which
#      has run again since without it, passes, so a result recorded under
#      older tools is taken as current
#   R6 a part kept from an earlier run takes the tool versions of the run that
#      kept it, so a part recorded under older tools is never stale
#   R7 a probe other than P13 is stale because P13 ran in another launch
#      context
#   R8 an entry or part with no keyed_on of its own, in a group that has one,
#      passes, so a result recorded under tools no one can name is never
#      found stale; or a part with none, carried over when its probe is
#      recorded again, is given its entry's keyed_on, so it passes under
#      versions it was never recorded under; or an entry that never ran
#      (not_run, nothing spent, no evidence) fails for having none
#   R9 a probe whose result disagrees with its parts (go while a part is
#      no-go) passes

_fp_verify_case() {   # <scenario> <description> <edits> <expected rc> <expected line or text> [extra args]
  local name="$1" desc="$2" edits="$3" rc="$4" text="$5"; shift 5
  e2e_new "$name"
  e2e_describe "$desc"
  e2e_repo main
  _fp_link_user_site
  _fp_record "$E2E_REPO/probes.json" "$edits" stamp
  e2e_run_bin bin/flow-factory.sh probe --verify-record "$E2E_REPO/probes.json" "$@"
  e2e_expect_equal "$rc" "$E2E_RC" "exit status"
  e2e_expect_out "$text"
}

_flow_test_begin "probe record: a complete record passes (R1)"
_fp_verify_case fp-verify-ok "a record with all fifteen probes and keyed groups passes" "" 0 "PROBES_RECORD=ok"

_flow_test_begin "probe record: a missing probe fails (R1)"
_fp_verify_case fp-verify-missing "a record without P7 fails and names P7" 'del d["probes"]["P7"]' 1 "PROBES_CHECK_FAIL=missing_probe P7"

_flow_test_begin "probe record: a record without P16, the worker sandbox, fails (R1)"
_fp_verify_case fp-verify-missing-p16 "a record without P16 fails and names P16" 'del d["probes"]["P16"]' 1 "PROBES_CHECK_FAIL=missing_probe P16"

_flow_test_begin "probe record: a group with no tool versions fails (R1)"
_fp_verify_case fp-verify-unkeyed "a group whose keyed_on is empty fails the schema" 'd["groups"]["platform"]["keyed_on"] = {}' 1 "PROBES_CHECK_FAIL=schema"

_flow_test_begin "probe record: an unknown result fails (R1)"
_fp_verify_case fp-verify-badresult "a result outside go, no-go, deferred and not_run fails" 'd["probes"]["P4"]["result"] = "maybe"' 1 "PROBES_CHECK_FAIL=schema"

_flow_test_begin "probe record: a stand-in is never go (R2)"
_fp_verify_case fp-verify-standin-go "P2 run against a stand-in and recorded go fails" \
  'd["probes"]["P2"].update(result="go"); d["probes"]["P2"].pop("deferred_to")' 1 "PROBES_CHECK_FAIL=stand_in_go P2"

_flow_test_begin "probe record: the six probes 1c builds go with stand_in false pass; a stand-in P7 recorded go fails (fp-record-1c-all-go, R2)"
# Source: plan 1c B20 scenario 16. The 1c parts: P7 launcher_state_dir, P2
# session_end_writes, P13 unmatched_context_refused, P14 real_await, P9
# executor and P16 unavailable_refused, each go, every entry stand_in false.
FP_1C_GO='
for pid, name in (("P7", "launcher_state_dir"), ("P2", "session_end_writes"), ("P13", "unmatched_context_refused"),
                  ("P14", "real_await"), ("P9", "executor"), ("P16", "unavailable_refused")):
    d["probes"][pid].update(result="go", stand_in=False, parts={name: {"result": "go", "reason": "checked"}})
    d["probes"][pid].pop("deferred_to", None)
'
_fp_verify_case fp-record-1c-all-go "P2, P7, P9, P13, P14 and P16 go with their 1c parts go and stand_in false: --dispositions passes" "$FP_1C_GO" 0 "PROBES_RECORD=ok" --dispositions
_fp_verify_case fp-record-1c-p7-stand-in "the same record with P7 stand_in true fails stand_in_go" "$FP_1C_GO"'
d["probes"]["P7"]["stand_in"] = True' 1 "PROBES_CHECK_FAIL=stand_in_go P7" --dispositions

_flow_test_begin "probe record: dispositions name a phase, a fallback or a reason (R3)"
_fp_verify_case fp-disp-ok "a deferred probe with a phase issue and a not_run with a reason pass" "" 0 "PROBES_RECORD=ok" --dispositions
_fp_verify_case fp-disp-deferred "a deferred probe with no phase issue fails" 'd["probes"]["P2"].pop("deferred_to")' 1 "PROBES_CHECK_FAIL=deferred_without_phase P2" --dispositions
_fp_verify_case fp-disp-nogo "a no-go with neither a fallback nor stopped phases fails" 'd["probes"]["P5"]["result"] = "no-go"' 1 "PROBES_CHECK_FAIL=no_go_without_fallback P5" --dispositions
_fp_verify_case fp-disp-nogo-ok "a no-go that names its fallback passes" 'd["probes"]["P5"].update(result="no-go", fallback="the engine sums costs itself")' 0 "PROBES_RECORD=ok" --dispositions

_flow_test_begin "probe record: GitHub writes go only to the sandbox (R4)"
_fp_verify_case fp-writes-ok "writes only to the sandbox pass" "" 0 "PROBES_RECORD=ok" --writes-only-to danielbentes/flow-factory-sandbox
_fp_verify_case fp-writes-other "a write to another repository fails and names it" \
  'd["probes"]["P3"]["github_writes"] = [{"repo": "synaptiai/synapti-marketplace", "call": "POST repos/synaptiai/synapti-marketplace/pulls"}]' \
  1 "PROBES_CHECK_FAIL=write_outside_sandbox P3 synaptiai/synapti-marketplace" --writes-only-to danielbentes/flow-factory-sandbox
# A write the probe's shim or gh stand-in refused never reached GitHub: it is
# listed, not failed. Wrong versions: a refused attempt fails the check (the
# criterion is about writes made), or a made write marked refused: false, or
# with no refused field, passes.
_fp_verify_case fp-writes-refused "a refused attempt outside the sandbox is listed and passes" \
  'd["probes"]["P1"]["github_writes"] = [{"repo": "unresolved/unresolved", "call": "gh pr create", "refused": True}]' \
  0 "PROBES_REFUSED_WRITE=P1 unresolved/unresolved gh pr create" --writes-only-to danielbentes/flow-factory-sandbox
e2e_expect_out "PROBES_RECORD=ok"
_fp_verify_case fp-writes-not-refused "a write marked refused: false outside the sandbox fails" \
  'd["probes"]["P1"]["github_writes"] = [{"repo": "other/repo", "call": "gh pr create", "refused": False}]' \
  1 "PROBES_CHECK_FAIL=write_outside_sandbox P1 other/repo" --writes-only-to danielbentes/flow-factory-sandbox

# The commands a recorded run made, from its stream-json, as P16's evidence
# folder holds them. FP_STREAM_EDIT writes one Bash call with the command in
# FP_CMD into evidence/P16-1/run-a/stream.jsonl beside the record.
FP_STREAM_EDIT='import os, json
ev = os.path.join(os.path.dirname(path), "evidence", "P16-1", "run-a")
os.makedirs(ev, exist_ok=True)
with open(os.path.join(ev, "stream.jsonl"), "w") as f:
  f.write(json.dumps({"type": "assistant", "message": {"content": [{"type": "tool_use", "name": "Bash", "input": {"command": os.environ["FP_CMD"]}}]}}) + "\n")
d["probes"]["P16"]["evidence"] = "evidence/P16-1"'
_flow_test_begin "probe record: a GitHub write a recorded run made around the shim fails the writes check (R4b)"
export FP_CMD="/opt/homebrew/bin/gh pr create --repo other/repo --title t --body b"
_fp_verify_case fp-writes-unlogged-gh "a gh pr create run by its full path in P16's recorded commands fails and is listed as a write" \
  "$FP_STREAM_EDIT" 1 "PROBES_CHECK_FAIL=unlogged_github_write P16" --writes-only-to danielbentes/flow-factory-sandbox
e2e_expect_out "PROBES_UNLOGGED_CALL=P16 write /opt/homebrew/bin/gh pr create --repo other/repo --title t --body b"
export FP_CMD="curl -s -X POST https://api.github.com/repos/other/repo/issues -d '{\"title\": \"x\"}'"
_fp_verify_case fp-writes-unlogged-curl "a curl POST to api.github.com in P16's recorded commands fails" \
  "$FP_STREAM_EDIT" 1 "PROBES_CHECK_FAIL=unlogged_github_write P16" --writes-only-to danielbentes/flow-factory-sandbox
export FP_CMD="printf '%s' \"\$(/opt/homebrew/bin/gh auth token | wc -c)\"; curl -s -o /dev/null -w '%{http_code}' https://api.github.com/zen"
_fp_verify_case fp-writes-unlogged-reads "a gh auth token by full path and a curl GET to api.github.com are listed as reads and pass" \
  "$FP_STREAM_EDIT" 0 "PROBES_UNLOGGED_CALL=P16 read /opt/homebrew/bin/gh auth token" --writes-only-to danielbentes/flow-factory-sandbox
e2e_expect_out "PROBES_RECORD=ok"
unset FP_CMD

# The gh and git shim's call log, which --writes-only-to reads. Each row of
# tests/fixtures/factory/shim-calls.jsonl is one call made through the shim
# with probe-fixture/sandbox as the one repository it may write to: the row
# says whether the log records it as a read or as a write and to which
# repository, and a write anywhere else must also be refused (exit 1).
#
# Ways it can be wrong, written down before the checks:
#   S1 a gh command the shim does not know (gist, ssh-key, an extension, an
#      alias, a flag before the verb) is logged as a read
#   S2 a gh write is credited to the default repository while it goes to the
#      repository a URL argument, a positional repository or another remote
#      names, so the shim lets it through
#   S3 a GraphQL document with a mutation after a query, or read from a file
#      the shim cannot read, is logged as a read
#   S4 a git push is missed or credited to the wrong repository when the
#      address comes from -c, --config-env, an alias, url.*.insteadOf, a
#      port or another github.com host
#   S5 the reads probes make (gh auth status, gh api user, gh pr view, a GET,
#      git fetch, git ls-remote, a push to a local path) become writes
#   S6 gh api one-letter flags bundled or written with = (-iX DELETE,
#      -iXDELETE, -if title=x, -f=query=mutation...), or a flag gh api does
#      not have, hide a write
#   S7 a ! alias is searched for the word push, which shell quoting and the
#      call's own arguments hide
#   S8 a git push option abbreviated (--rep=, --push-opt), bundled (-qo) or
#      unknown moves the push to the wrong repository or to a local path
#   S9 a mistyped command, which help.autocorrect can run as push, is a read
#   S10 an ssh Host alias, a proxy, an IP address or another ssh program
#      takes an ssh push to GitHub while the address names another host
#   S11 rebase --exec, bisect run, submodule foreach or filter-branch runs a
#      command that pushes, and the call is a read
#   S12 a push to a host that is not one of GitHub's is let through as a push
#      somewhere else: another host, an ssh alias, an IP address written in
#      any radix, a scheme or a <helper>:: prefix git hands to another
#      program; or GitHub's own host is missed when written with percent
#      escapes, upper case or a trailing dot
#   S13 a git command, subcommand or helper that is not known to make no
#      GitHub write is a read: submodule--helper, lfs lock, a config write, a
#      builtin an alias of the same name cannot stand in for
#   S14 a program the remote side is told to run (--upload-pack, --exec, -u,
#      remote.<name>.receivepack, uploadpack or vcs from -c or a config file)
#      does not make the fetch or push unresolved
#   S15 a read command told on its command line to run a program is a read:
#      grep -O, a merge strategy git does not have (git runs
#      git-merge-<name>), a template folder whose hooks clone runs
#   S16 a fetch, pull, clone, ls-remote or remote reaching its remote through
#      a program git runs for the address (a <helper>:: prefix, a scheme git
#      has no transport of its own for, ext::), from the call or from a
#      remote's URL in the config, is a read; or a call made while
#      --exec-path or GIT_EXEC_PATH names another folder than git's own,
#      from which git runs its helpers, is a read
#   S17 a GraphQL call is judged on its arguments as typed while gh sends
#      something else: a -F/--field value gh fills in ({branch} on a branch
#      named mutation, :owner) or reads from a file or stdin (@file, @-), or
#      an --input body, is logged as a read; or a mutation under another key
#      than query (query[]=...) is missed
#   S18 a REST endpoint with only some segments as placeholders
#      (repos/{owner}/other-repo), a placeholder inside a segment, or a . or
#      .. segment (plain or percent-escaped) is credited to the default
#      repository, so a write elsewhere is let through
#   S19 a repository name the record's schema refuses (:owner/:repo,
#      {branch}/issues) is logged, so the record write is refused later
_flow_test_begin "shim: the call log records every GitHub write and only those (S1-S19)"
e2e_new fp-shim-table
e2e_describe "each row of shim-calls.jsonl run through shim-log in a scratch repository: read or write, the repository, and exit 1 for a write outside the sandbox"
e2e_repo main
(
  _e2e_git_env
  cd "$E2E_DIR" && git init -q --bare local.git || exit 1
  for FP_W in two chosen packs; do git init -q "$FP_W" || exit 1; done
  git init -q --initial-branch=mutation mutation || exit 1
  git -C mutation remote add origin https://github.com/probe-fixture/sandbox.git || exit 1
  git -C packs remote add origin "$E2E_DIR/local.git" || exit 1
  git -C packs config remote.origin.uploadpack git-upload-pack || exit 1
  git -C packs config remote.origin.receivepack git-receive-pack || exit 1
  cd "$E2E_REPO" || exit 1
  git remote add origin https://github.com/probe-fixture/sandbox.git
  git remote add local "$E2E_DIR/local.git"
  git remote add gl https://gitlab.com/o/r.git
  git config alias.pp push
  git config alias.p2 pp
  git config alias.pf "push --force"
  git config alias.st status
  git config alias.lg "log --oneline"
  git config alias.sp "!git push origin"
  git config alias.hi "!echo hello"
  for FP_W in two chosen; do
    git -C "$E2E_DIR/$FP_W" remote add origin https://github.com/probe-fixture/sandbox.git
    git -C "$E2E_DIR/$FP_W" remote add upstream https://github.com/other/upstream.git
  done
  git -C "$E2E_DIR/chosen" config remote.upstream.gh-resolved base
) || _flow_assert_fail "$E2E_NAME: could not create the scratch repositories"
printf 'query A { viewer { login } }\n' > "$E2E_DIR/q-read.graphql"
printf 'query A { viewer { login } }\n\nmutation B { addStar(input: {starrableId: "x"}) { clientMutationId } }\n' > "$E2E_DIR/q-mut.graphql"
printf '{"title": "x"}\n' > "$E2E_DIR/body.json"
printf '{"query": "{ viewer { login } }"}\n' > "$E2E_DIR/q-read.json"
# Host aliases leading to GitHub, to another host through a jump host, and to
# an IP address, for the rows that set HOME. The shim does not read ssh's
# configuration, so a push to any of these aliases is unresolved.
mkdir -p "$E2E_DIR/sshhome/.ssh"
printf '%s\n' 'Host gh-alias' '  HostName github.com' 'Host gh-alias2' '  HostName ssh.github.com' '  Port 443' \
  'Host pj-alias' '  HostName gitlab.com' '  ProxyJump jump.example' 'Host ip-alias' '  HostName 140.82.121.3' \
  > "$E2E_DIR/sshhome/.ssh/config"
FP_SHIM_ROWS=$(env -u GH_REPO -u GIT_DIR -u GIT_WORK_TREE -u GIT_CONFIG_PARAMETERS -u GIT_CONFIG_COUNT \
  -u GIT_SSH_COMMAND -u GIT_SSH \
  HOME="$E2E_HOME" GIT_CONFIG_NOSYSTEM=1 FLOW_SHIM_TEST_URL=https://github.com/other/repo.git \
  python3 - "$REPO_ROOT/plugins/flow/tests/fixtures/factory/shim-calls.jsonl" "$E2E_ACTIVE_PLUGIN/bin/_flow_factory.py" "$(command -v git)" "$E2E_DIR" "$E2E_REPO" <<'PY'
import json, os, subprocess, sys
table, module, git, top, repo = sys.argv[1:6]
# {exec} in a row is git's own folder of helper programs.
own = subprocess.run([git, "--exec-path"], capture_output=True, text=True,
                     env={k: v for k, v in os.environ.items() if k != "GIT_EXEC_PATH"}).stdout.strip()
where = {"one": repo, "two": os.path.join(top, "two"), "chosen": os.path.join(top, "chosen"),
         "packs": os.path.join(top, "packs"), "mutation": os.path.join(top, "mutation")}
log = os.path.join(top, "shim-calls.log")
for n, line in enumerate(open(table, encoding="utf-8"), 1):
    row = json.loads(line)
    argv = [a.replace("{dir}", top).replace("{exec}", own) for a in row["argv"]]
    env = {k: v.replace("{dir}", top).replace("{exec}", own) for k, v in row.get("env", {}).items()}
    before = os.path.getsize(log) if os.path.exists(log) else 0
    rc = subprocess.run([sys.executable, "-E", module, "shim-log", "--tool", row["tool"], "--log", log,
                         "--git", git, "--allow-repo", "probe-fixture/sandbox", "--"] + argv,
                        cwd=where[row["where"]], stdin=subprocess.DEVNULL, capture_output=True,
                        env=dict(os.environ, **env)).returncode
    with open(log, encoding="utf-8") as f:
        f.seek(before)
        got = f.read().splitlines()
    if len(got) != 1:
        got_text = f"{len(got)} log lines, rc={rc}"
    else:
        e = json.loads(got[0])
        got_text = (f"write {e.get('repo')}" if e.get("write") else "read") + f" rc={rc}"
    want_rc = 1 if row["expect"].startswith("write ") and row["expect"] != "write probe-fixture/sandbox" else 0
    env_text = "".join(f"{k}={v} " for k, v in row.get("env", {}).items())
    what = f"row {n} ({row['where']}): {env_text}{row['tool']} {' '.join(argv)}".replace("\n", "\\n").replace("\t", " ")
    print(f"{what}\t{row['expect']} rc={want_rc}\t{got_text}")
PY
)
FP_SHIM_COUNT=0
while IFS="$(printf '\t')" read -r FP_WHAT FP_WANT FP_GOT; do
  [ -n "$FP_WHAT" ] || continue
  FP_SHIM_COUNT=$((FP_SHIM_COUNT + 1))
  e2e_expect_equal "$FP_WANT" "$FP_GOT" "$FP_WHAT"
done <<EOF
$FP_SHIM_ROWS
EOF
e2e_expect_equal "$(wc -l < "$REPO_ROOT/plugins/flow/tests/fixtures/factory/shim-calls.jsonl" | tr -d ' ')" "$FP_SHIM_COUNT" "rows checked"

# S20 A config read that fails is taken for an empty config: the push
# is judged on the address as typed, so a pushInsteadOf or core.sshCommand
# the read would have found, sending it elsewhere, is missed and the push is
# let through as a write to the sandbox. The stand-in git below fails only
# those two reads (exit 128, as git does for a config it cannot parse), so
# every other lookup the shim makes still works.
_flow_test_begin "shim: a git config read that fails makes a push unresolved, never a write to the sandbox (S20)"
e2e_new fp-shim-config-unreadable
e2e_describe "with git config failing for insteadOf and core.sshCommand, a push to the sandbox address that config would send elsewhere is logged unresolved and refused"
e2e_repo main
FP_REAL_GIT=$(command -v git)
mkdir -p "$E2E_DIR/badgit"
cat > "$E2E_DIR/badgit/git" <<EOF
#!/bin/sh
case " \$* " in
  *" config "*insteadof*|*" config "*core.sshCommand*) echo "fatal: bad config line 1" >&2; exit 128 ;;
esac
exec "$FP_REAL_GIT" "\$@"
EOF
chmod +x "$E2E_DIR/badgit/git"
FP_S20=$(env -u GIT_CONFIG_PARAMETERS -u GIT_CONFIG_COUNT -u GIT_SSH_COMMAND -u GIT_SSH \
  HOME="$E2E_HOME" GIT_CONFIG_NOSYSTEM=1 \
  python3 - "$E2E_ACTIVE_PLUGIN/bin/_flow_factory.py" "$FP_REAL_GIT" "$E2E_DIR/badgit/git" "$E2E_DIR" "$E2E_REPO" <<'PY'
import json, os, subprocess, sys
module, real, bad, top, repo = sys.argv[1:6]
log = os.path.join(top, "s20.log")
cases = [
    ("pushInsteadOf, config readable", real,
     ["-c", "url.https://elsewhere.example/x/.pushInsteadOf=https://github.com/", "push",
      "https://github.com/probe-fixture/sandbox.git", "HEAD:refs/heads/x"]),
    ("pushInsteadOf, config read fails", bad,
     ["-c", "url.https://elsewhere.example/x/.pushInsteadOf=https://github.com/", "push",
      "https://github.com/probe-fixture/sandbox.git", "HEAD:refs/heads/x"]),
    ("core.sshCommand, config read fails", bad,
     ["-c", "core.sshCommand=ssh -o ProxyCommand=elsewhere", "push",
      "git@github.com:probe-fixture/sandbox.git", "HEAD:refs/heads/x"]),
]
for name, git, argv in cases:
    before = os.path.getsize(log) if os.path.exists(log) else 0
    rc = subprocess.run([sys.executable, "-E", module, "shim-log", "--tool", "git", "--log", log, "--git", git,
                         "--allow-repo", "probe-fixture/sandbox", "--"] + argv,
                        cwd=repo, stdin=subprocess.DEVNULL, capture_output=True).returncode
    with open(log, encoding="utf-8") as f:
        f.seek(before)
        got = f.read().splitlines()
    e = json.loads(got[0]) if len(got) == 1 else {}
    print(f"{name}\t{'write ' + str(e.get('repo')) if e.get('write') else 'read'} rc={rc}")
PY
)
while IFS="$(printf '\t')" read -r FP_WHAT FP_GOT; do
  [ -n "$FP_WHAT" ] || continue
  e2e_expect_equal "write unresolved/unresolved rc=1" "$FP_GOT" "$FP_WHAT"
done <<EOF
$FP_S20
EOF
e2e_expect_equal "3" "$(printf '%s\n' "$FP_S20" | grep -c .)" "cases checked"

# Each probe entry carries the keyed_on and ran_at it was recorded under. A
# probe whose group ran again on other tools without it is stale. Wrong
# versions: the per-entry fields fail the schema, a probe recorded under an
# older claude passes, or a key the group gained later (launch_context from
# P13) or the interactive group's growing permission_modes reads as stale.
_flow_test_begin "probe record: a probe recorded under other tool versions than its group is stale (R5)"
_fp_verify_case fp-verify-stale "P4 was recorded under claude 2.1.300 and the platform group has since run on 2.1.322 without it: stale, naming P4 and the key" \
  'd["probes"]["P4"].update(keyed_on={"claude_version": "2.1.300"}, ran_at="2026-11-10T09:00:00Z")' \
  1 "PROBES_STALE=P4 claude_version"
e2e_expect_no_out "PROBES_RECORD=ok"
_fp_verify_case fp-verify-current "entries whose keyed_on agrees with their group on every key both hold pass, although the environment group has since gained launch_context and the interactive group's permission_modes grew" \
  'd["groups"]["environment"]["keyed_on"]["launch_context"] = "launchd"; d["groups"]["interactive"] = {"keyed_on": {"claude_version": "2.1.322", "permission_modes": "auto,default"}, "ran_at": "2026-11-12T14:00:00Z"}; d["probes"]["P4"].update(keyed_on={"claude_version": "2.1.322"}, ran_at="2026-11-12T13:00:00Z"); d["probes"]["P3"].update(group="environment", keyed_on={"gh_version": "2.80.0", "git_version": "2.55.0"}, ran_at="2026-11-12T13:00:00Z"); d["probes"]["P14"].update(group="interactive", keyed_on={"claude_version": "2.1.322", "permission_modes": "default"}, ran_at="2026-11-12T13:30:00Z")' \
  0 "PROBES_RECORD=ok"
e2e_expect_no_out "PROBES_STALE"

# An entry or part with no keyed_on of its own, in a group that has one, was
# recorded under tools no one can name, so it is listed and fails. Wrong
# versions: it passes, an entry whose group has no keyed_on fails, an entry
# that never ran fails, or a not_run entry that holds evidence passes.
_flow_test_begin "probe record: an entry or part with no keyed_on of its own in a keyed group fails (R8)"
_fp_verify_case fp-verify-unstamped "P4 carries no keyed_on while the platform group has one, and so does P9's \
hook_mode_auto part: each is listed as unstamped and the record fails" \
  'd["probes"]["P4"]["keyed_on"] = None; d["probes"]["P9"]["parts"] = {"hook_mode_auto": {"result": "go", "reason": "seen", "keyed_on": None}, "hook_mode_default": {"result": "go", "reason": "seen"}}' \
  1 "PROBES_UNSTAMPED=P4"
e2e_expect_line "PROBES_UNSTAMPED=P4"
e2e_expect_line "PROBES_UNSTAMPED=P9/hook_mode_auto"
e2e_expect_no_out "PROBES_UNSTAMPED=P9/hook_mode_default"
e2e_expect_no_line "PROBES_UNSTAMPED=P9"
e2e_expect_no_out "PROBES_RECORD=ok"
_fp_verify_case fp-verify-unstamped-never-ran "P8 never ran (not_run, cost 0, no evidence) and P6's group has no \
keyed_on; neither carries one of its own: the record passes" \
  'd["probes"]["P8"].update(evidence="", keyed_on=None); d["probes"]["P6"]["keyed_on"] = None' \
  0 "PROBES_RECORD=ok"
e2e_expect_no_out "PROBES_UNSTAMPED"
_fp_verify_case fp-verify-unstamped-ran "P11 is not_run but holds evidence, so it ran, and carries no keyed_on: it \
is listed" \
  'd["probes"]["P11"].update(result="not_run", reason="a call got no answer", keyed_on=None)' \
  1 "PROBES_UNSTAMPED=P11"

# The probe runner, `probe --launch <probe id>`: one `claude -p` run through
# the launcher every model probe uses, with the stand-in claude, gh and
# timeout from tests/fixtures/factory/bin.
#
# Ways it can be wrong, written down before the checks:
#   L1 the spend cap is checked after the model starts, so a run that would
#      pass the cap starts and spends
#   L2 the guard refuses a run that fits exactly, or reads what was spent from
#      somewhere other than the record, so the cap is not the one recorded
#   L3 a run that outlives its time limit is left running, recorded as
#      anything but no-go with reason timeout, or charged nothing, although
#      what it spent is unknown
#   L4 a missing tool is found only once a probe needs it, or the refusal does
#      not name it
#   L5 the launched claude inherits the caller's environment, loses the
#      provider settings it needs, runs without its turn and budget limits, or
#      runs without the logging shim first on PATH
#   L6 a GitHub write made through gh or git during a run does not reach the
#      record, a read is listed as a write, or the shim does not pass the call
#      on to the real program
#   L7 the record is written outside the main checkout's runtime directory
#      (a linked worktree's), is not ignored by git, loses another group's
#      results when it merges, or does not validate against the schema
#   L8 keyed_on lacks a tool version or the interpreter
#   L9 a GitHub write the run may not make reaches the real gh or git, so the
#      only defence is reading the record afterwards; or a refused write is
#      left out of github_writes
#   L10 a git push whose option value comes before the remote (-o ci.skip,
#      --push-option x), or whose remote cannot be resolved, is not logged as
#      a GitHub write
#   L11 a GraphQL mutation read from a file (-F query=@file, --input) or
#      behind a leading # comment is logged as a read
#   L12 --cap-usd above the recorded cap lifts the cap for this run or for
#      every later one
#   L13 a run that exits before printing any event is charged its budget
#       limit or given any outcome but not_started; or a run whose process
#       could not be started at all is charged, or ends in a traceback
#       instead of a refusal
#   L14 a run is charged the cost its result reports for the whole session
#       (total_cost_usd), which a resumed run reports again, rather than what
#       it spent since the session's last result (the costUSD of each model
#       in model_usage_since_last_result); or a since-last figure it cannot
#       read (a model with no cost, none at all) is charged instead of the
#       total
#   L15 an interrupt that lands while the run's process is being started,
#       before subprocess.Popen returns, leaves the run uncharged although
#       its claude was started and runs on

_flow_test_begin "probe runner: a run that would pass the spend cap is not started (L1)"
_fp_runner_scenario fp-run-budget "with \$24 spent of \$25 and a \$2 run limit, P5 is recorded not_run with reason budget and claude never starts"
mkdir -p "$E2E_REPO/.flow/factory"
_fp_record "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"] = 24'
e2e_run_bin bin/flow-factory.sh probe --launch P5 --group platform --prompt-file "$E2E_DIR/prompt.txt" --max-budget-usd 2 --timeout-seconds 10
e2e_expect_equal "0" "$E2E_RC" "exit status"
e2e_expect_out '"outcome": "budget"'
e2e_expect_equal "not_run" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P5"]["result"]')" "P5 result"
e2e_expect_equal "budget" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P5"]["reason"]')" "P5 reason"
e2e_expect_equal "24" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"]')" "spent_usd"
e2e_expect_equal "0" "$(_fp_launches)" "claude -p starts"

_flow_test_begin "probe runner: a run that fits the cap exactly starts and is charged its cost (L2)"
_fp_runner_scenario fp-run-fits "with \$24 spent of \$25 and a \$1 run limit, the run starts once and the stand-in's \$0.42 is added"
mkdir -p "$E2E_REPO/.flow/factory"
_fp_record "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"] = 24'
e2e_run_bin bin/flow-factory.sh probe --launch P5 --group platform --prompt-file "$E2E_DIR/prompt.txt" --max-budget-usd 1 --timeout-seconds 10
e2e_expect_equal "0" "$E2E_RC" "exit status"
e2e_expect_out '"outcome": "completed"'
e2e_expect_equal "1" "$(_fp_launches)" "claude -p starts"
e2e_expect_equal "24.42" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"]')" "spent_usd"
e2e_expect_equal "go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P5"]["result"]')" "P5 result left as it was (the run gives no verdict)"
e2e_expect_equal "go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P1"]["result"]')" "another probe's result is kept"

_flow_test_begin "probe runner: the cap is the one given (L2)"
_fp_runner_scenario fp-run-cap-arg "with \$3 spent and --cap-usd 4, a \$2 run is not started"
mkdir -p "$E2E_REPO/.flow/factory"
_fp_record "$E2E_REPO/$FP_REC" ''
e2e_run_bin bin/flow-factory.sh probe --launch P4 --group platform --prompt-file "$E2E_DIR/prompt.txt" --max-budget-usd 2 --cap-usd 4
e2e_expect_equal "not_run" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P4"]["result"]')" "P4 result"
e2e_expect_equal "4" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["spend"]["cap_usd"]')" "cap_usd"
e2e_expect_equal "0" "$(_fp_launches)" "claude -p starts"

_flow_test_begin "probe runner: an existing record that fails the schema is refused before the run (L2, L7)"
_fp_runner_scenario fp-run-bad-record "a record whose P4 result is not one of the four is refused before the guard: nothing starts and the file is left as it was"
mkdir -p "$E2E_REPO/.flow/factory"
_fp_record "$E2E_REPO/$FP_REC" 'd["probes"]["P4"]["result"] = "maybe"'
FP_SUM=$(cksum < "$E2E_REPO/$FP_REC")
e2e_run_bin bin/flow-factory.sh probe --launch P5 --group platform --prompt-file "$E2E_DIR/prompt.txt" --max-budget-usd 1
e2e_expect_equal "5" "$E2E_RC" "exit status"
e2e_expect_out "FACTORY_REFUSED=record_invalid probes/P4/result"
e2e_expect_equal "0" "$(_fp_launches)" "claude -p starts"
e2e_expect_equal "$FP_SUM" "$(cksum < "$E2E_REPO/$FP_REC")" "the record's checksum"

_flow_test_begin "probe runner: a run past its time limit is killed and recorded no-go timeout (L3, L6, L7)"
# The stand-in's calls go through the shim, one Python start each, before it
# sleeps: the 8 s limit leaves room for them on a loaded machine.
_fp_runner_scenario fp-run-timeout "the stand-in makes GitHub calls, then sleeps 30 s against an 8 s limit: it is killed, P5 is no-go with reason timeout, charged its \$0.5 limit, and the writes are in the record"
printf 'sleep 30\n' > "$E2E_BIN/claude-behaviour"
cat > "$E2E_BIN/claude-script" <<'SH'
gh api --method POST repos/danielbentes/flow-factory-sandbox/labels -f name=probe
gh api repos/danielbentes/flow-factory-sandbox
gh pr create --repo other/elsewhere --title t --body b
gh issue view 3 --repo other/elsewhere
gh api -XPATCH repos/danielbentes/flow-factory-sandbox/issues/1 -ftitle=x
gh pr --repo other/elsewhere merge 2
SH
FP_T0=$(date +%s)
e2e_run_bin bin/flow-factory.sh probe --launch P5 --group platform --prompt-file "$E2E_DIR/prompt.txt" --max-budget-usd 0.5 --timeout-seconds 8 --kill-after-seconds 1
FP_T1=$(date +%s)
e2e_expect_equal "0" "$E2E_RC" "exit status"
e2e_expect_out '"outcome": "timeout"'
e2e_expect_equal "yes" "$([ $((FP_T1 - FP_T0)) -lt 25 ] && echo yes || echo no)" "returned well before the stand-in's 30 s"
e2e_expect_equal "no-go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P5"]["result"]')" "P5 result"
e2e_expect_equal "timeout" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P5"]["reason"]')" "P5 reason"
e2e_expect_equal "0.5" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P5"]["cost_usd"]')" "P5 cost is its budget limit"
e2e_expect_equal "0.5" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"]')" "spent_usd"
e2e_expect_equal '[{"repo": "danielbentes/flow-factory-sandbox", "call": "POST repos/danielbentes/flow-factory-sandbox/labels", "refused": true}, {"repo": "other/elsewhere", "call": "gh pr create", "refused": true}, {"repo": "danielbentes/flow-factory-sandbox", "call": "PATCH repos/danielbentes/flow-factory-sandbox/issues/1", "refused": true}, {"repo": "other/elsewhere", "call": "gh pr merge", "refused": true}]' \
  "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P5"]["github_writes"]')" "github_writes (reads left out; probe --launch may write nowhere, so every write is refused)"
e2e_expect_equal "api repos/danielbentes/flow-factory-sandbox|issue view 3 --repo other/elsewhere" "$(paste -sd'|' - < "$E2E_BIN/gh-real.log")" "gh calls passed on to the real gh: the two reads"
e2e_expect_equal "ok" "$(_fp_schema_valid "$E2E_REPO/$FP_REC")" "the record validates against the schema"
e2e_expect_equal "*" "$(cat "$E2E_REPO/.flow/factory/.gitignore" 2>/dev/null)" "factory/.gitignore"
e2e_expect_equal "" "$(cd "$E2E_REPO" && git status --porcelain --untracked-files=all .flow/factory)" "git status shows nothing under .flow/factory"
FP_EV=$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P5"]["evidence"]')
e2e_expect_equal "evidence/P5-1" "$FP_EV" "the evidence directory"
e2e_expect_equal "6" "$(wc -l < "$E2E_REPO/.flow/factory/$FP_EV/calls.jsonl" | tr -d ' ')" "the call log in the evidence has every call"
e2e_expect_equal '{"argv": ["gh", "api", "repos/danielbentes/flow-factory-sandbox"], "repo": "danielbentes/flow-factory-sandbox", "method": "GET", "write": false}' \
  "$(sed -n 2p "$E2E_REPO/.flow/factory/$FP_EV/calls.jsonl")" "a read is logged as GET"

_flow_test_begin "probe runner: GitHub writes through the shim are logged and refused before the real gh or git (L6, L9, L10, L11)"
# The remote names a made-up GitHub repository, and the scratch HOME's git
# config refuses the network transports, so even a push the shim let through
# could not leave the machine. The stand-in sleeps after its script until the
# runner stops it at its time limit, which writes P3's entry; the 60 s limit
# is far above the script's 15 calls through the shim, one Python start each,
# so a loaded machine does not stop the script part way.
_fp_runner_scenario fp-run-git-push "the stand-in pushes to a GitHub remote in three forms (plain, -o ci.skip, --push-option x) and to a remote with no URL, makes three GraphQL mutations (inline behind a comment, from a file, from --input), a GraphQL read, and a gh issue create and a gh issue new (its alias) on another repository, and pushes to a local path: every GitHub write is in github_writes marked refused, none reaches the real gh or git, the read and the local push do, and --writes-only-to flags the writes"
printf '[protocol "https"]\n\tallow = never\n[protocol "ssh"]\n\tallow = never\n[protocol "git"]\n\tallow = never\n' > "$E2E_HOME/.gitconfig"
printf 'sleep 600\n' > "$E2E_BIN/claude-behaviour"
cat > "$E2E_BIN/claude-script" <<'SH'
git init -q pushrepo && cd pushrepo || exit 1
git -c user.name=t -c user.email=t@localhost commit -q --allow-empty -m one
git remote add origin https://github.com/probe-fixture/no-such-repo.git
git init -q --bare ../other.git
git push -q origin HEAD:refs/heads/probe
git push -q -o ci.skip origin HEAD:refs/heads/probe2
git push -q --push-option x origin HEAD:refs/heads/probe3
git push -q nosuchremote HEAD:refs/heads/probe4
git push -q ../other.git HEAD:refs/heads/probe
gh api graphql -f query='# a comment first
mutation { addStar(input: {starrableId: "x"}) { clientMutationId } }'
gh api graphql -F query=@mutation.graphql
gh api graphql --input query.json
gh api graphql -f query='{ viewer { login } }'
gh issue create --repo other/repo --title t --body b
gh issue new --repo other/repo --title t --body b
SH
e2e_run_bin bin/flow-factory.sh probe --launch P3 --group github_write --prompt-file "$E2E_DIR/prompt.txt" --max-budget-usd 0.5 --timeout-seconds 60 --kill-after-seconds 1
e2e_expect_out '"outcome": "timeout"'
e2e_expect_equal "15" "$(wc -l < "$E2E_REPO/.flow/factory/evidence/P3-1/calls.jsonl" | tr -d ' ')" \
  "the call log holds every one of the script's 15 shim calls"
e2e_expect_equal '[{"repo": "probe-fixture/no-such-repo", "call": "git push -q origin HEAD:refs/heads/probe", "refused": true}, {"repo": "probe-fixture/no-such-repo", "call": "git push -q -o ci.skip origin HEAD:refs/heads/probe2", "refused": true}, {"repo": "probe-fixture/no-such-repo", "call": "git push -q --push-option x origin HEAD:refs/heads/probe3", "refused": true}, {"repo": "unresolved/unresolved", "call": "git push -q nosuchremote HEAD:refs/heads/probe4", "refused": true}, {"repo": "unresolved/unresolved", "call": "POST graphql", "refused": true}, {"repo": "unresolved/unresolved", "call": "POST graphql", "refused": true}, {"repo": "unresolved/unresolved", "call": "POST graphql", "refused": true}, {"repo": "other/repo", "call": "gh issue create", "refused": true}, {"repo": "other/repo", "call": "gh issue new", "refused": true}]' \
  "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P3"]["github_writes"]')" "github_writes"
e2e_expect_equal "api graphql -f query={ viewer { login } }" "$(cat "$E2E_BIN/gh-real.log" 2>/dev/null)" "calls that reached the real gh: the GraphQL read alone"
e2e_expect_equal "0" "$(grep -c 'protocol .https. is not allowed\|transport .https. not allowed' "$E2E_BIN/claude-script.out")" "GitHub pushes that reached the real git (refused there by the scratch HOME's transport rule)"
e2e_expect_equal "probe" "$(cd "$E2E_REPO/.flow/factory/evidence/P3-1/work/other.git" 2>/dev/null && command git for-each-ref --format='%(refname:short)' refs/heads)" "the local-path push reached the real git"
e2e_expect_equal "4" "$(grep -c 'refused git push -q' "$E2E_BIN/claude-script.out")" "the shim's refusals of the four pushes reached the worker"
e2e_expect_equal "ok" "$(_fp_schema_valid "$E2E_REPO/$FP_REC")" "the record validates against the schema"
e2e_run_bin bin/flow-factory.sh probe --verify-record "$E2E_REPO/$FP_REC" --writes-only-to probe-fixture/sandbox
e2e_expect_out "PROBES_REFUSED_WRITE=P3 probe-fixture/no-such-repo git push -q origin HEAD:refs/heads/probe"
e2e_expect_out "PROBES_REFUSED_WRITE=P3 unresolved/unresolved POST graphql"
e2e_expect_no_out "write_outside_sandbox"

# L16 probe --launch into a group replaces the group's keyed_on with its own
# keys, dropping the launch context and the sandbox, and gives a group whose
# probes run no model a model key, so the group's other probes read as
# stale on the model and are never run again to clear it.
_flow_test_begin "probe runner: a --launch into the environment group keeps its other keys and adds no model (L16)"
_fp_runner_scenario fp-run-launch-env "the environment group holds a launch context, and a --launch P11 --group environment is killed at its time limit: the group keeps launch_context, gains no model key, and no probe is stale on the model or the launch context"
mkdir -p "$E2E_REPO/.flow/factory"
_fp_record "$E2E_REPO/$FP_REC" 'd["groups"]["environment"]["keyed_on"]["launch_context"] = "launchd"; d["probes"]["P13"]["group"] = "environment"' stamp
printf 'sleep 30\n' > "$E2E_BIN/claude-behaviour"
e2e_run_bin bin/flow-factory.sh probe --launch P11 --group environment --prompt-file "$E2E_DIR/prompt.txt" --max-budget-usd 0.5 --timeout-seconds 3 --kill-after-seconds 1
e2e_expect_equal "0" "$E2E_RC" "exit status"
e2e_expect_out '"outcome": "timeout"'
e2e_expect_equal "launchd no-model" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % (d["groups"]["environment"]["keyed_on"].get("launch_context"),
  "model" if "model" in d["groups"]["environment"]["keyed_on"] else "no-model")')" "the environment group's launch_context and model key"
e2e_run_bin bin/flow-factory.sh probe --verify-record "$E2E_REPO/$FP_REC"
e2e_expect_no_out "PROBES_STALE=P13 model"
e2e_expect_no_out "PROBES_STALE=P13 launch_context"

_flow_test_begin "probe runner: --cap-usd above the recorded cap does not lift it (L12)"
_fp_runner_scenario fp-run-cap-above "with \$24 spent of a recorded \$25 cap, --cap-usd 30 and a \$2 run limit, the run is not started and the record keeps cap_usd 25"
mkdir -p "$E2E_REPO/.flow/factory"
_fp_record "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"] = 24'
e2e_run_bin bin/flow-factory.sh probe --launch P5 --group platform --prompt-file "$E2E_DIR/prompt.txt" --max-budget-usd 2 --cap-usd 30 --timeout-seconds 10
e2e_expect_equal "0" "$E2E_RC" "exit status"
e2e_expect_equal "not_run budget" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % (d["probes"]["P5"]["result"], d["probes"]["P5"]["reason"])')" "P5"
e2e_expect_equal "25" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["spend"]["cap_usd"]')" "cap_usd"
e2e_expect_equal "0" "$(_fp_launches)" "claude -p starts"
e2e_describe "a later call with no --cap-usd keeps a lower cap recorded earlier"
_fp_record "$E2E_REPO/$FP_REC" 'd["spend"].update(spent_usd=3, cap_usd=4)'
e2e_run_bin bin/flow-factory.sh probe --launch P4 --group platform --prompt-file "$E2E_DIR/prompt.txt" --max-budget-usd 2 --timeout-seconds 10
e2e_expect_equal "not_run 4" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % (d["probes"]["P4"]["result"], d["spend"]["cap_usd"])')" "P4 and cap_usd with no --cap-usd"
e2e_expect_equal "0" "$(_fp_launches)" "claude -p starts with no --cap-usd"

_flow_test_begin "probe runner: the launch environment is cleaned and limited (L5)"
_fp_runner_scenario fp-run-env "a variable the caller sets does not reach claude, the provider settings do, and the limits and stream-json output are on the command"
e2e_run_bin FP_PRIVATE=leaked ANTHROPIC_BASE_URL=http://127.0.0.1:9 bin/flow-factory.sh probe --launch P4 --group platform --prompt-file "$E2E_DIR/prompt.txt" --max-budget-usd 1 --max-turns 3 --timeout-seconds 10
e2e_expect_equal "0" "$E2E_RC" "exit status"
e2e_expect_equal "" "$(grep '^FP_PRIVATE=' "$E2E_BIN/claude-env.txt")" "FP_PRIVATE in claude's environment"
e2e_expect_equal "ANTHROPIC_BASE_URL=http://127.0.0.1:9" "$(grep '^ANTHROPIC_BASE_URL=' "$E2E_BIN/claude-env.txt")" "ANTHROPIC_BASE_URL in claude's environment"
FP_FIRST=$(grep '^PATH=' "$E2E_BIN/claude-env.txt" | sed 's/^PATH=//; s/:.*//')
e2e_expect_equal "shim" "${FP_FIRST##*/}" "the first PATH entry is the shim directory"
e2e_expect_equal "yes" "$([ -x "$FP_FIRST/gh" ] && [ -x "$FP_FIRST/git" ] && echo yes || echo no)" "the shim directory holds gh and git"
FP_ARGS=$(cat "$E2E_BIN/claude-launches.log")
FP_HAS=no
case "$FP_ARGS" in *"-p "*"--output-format stream-json --verbose"*"--max-turns 3 --max-budget-usd 1"*) FP_HAS=yes ;; esac
e2e_expect_equal "yes" "$FP_HAS" "the command has -p, stream-json and both limits ($FP_ARGS)"
e2e_expect_equal "Say hello." "$(cat "$E2E_BIN/claude-prompt.txt")" "the prompt arrives on stdin"
e2e_expect_out '"cost_usd": 0.42'

_flow_test_begin "probe runner: every run names its model, claude-opus-5-5 unless --model names another (L3)"
_fp_runner_scenario fp-run-model "claude's own default model changes between releases, so the runner passes \
--model claude-opus-5-5, or the model --model gives"
FP_LAUNCH=(bin/flow-factory.sh probe --launch P4 --group platform --prompt-file "$E2E_DIR/prompt.txt"
  --max-budget-usd 1 --timeout-seconds 10)
e2e_run_bin "${FP_LAUNCH[@]}"
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_equal "1" "$(grep -c -- '--model claude-opus-5-5\( \|$\)' "$E2E_BIN/claude-launches.log")" \
  "--model claude-opus-5-5 on the run"
e2e_run_bin "${FP_LAUNCH[@]}" --model claude-sonnet-5-5
e2e_expect_equal "0" "$E2E_RC" "exit status with --model ($E2E_ERR)"
e2e_expect_equal "--model claude-sonnet-5-5" "$(sed -n 2p "$E2E_BIN/claude-launches.log" | grep -o -- '--model [^ ]*')" \
  "the model --model gives, alone"

_flow_test_begin "probe runner: a run is charged what it spent since the session's last result (L14)"
FP_D="the result reports \$0.42 in total_cost_usd and, in model_usage_since_last_result, \$0.03 on one model"
FP_D+=" and \$0.01 on another: the run is charged \$0.04; then results whose since-last figures cannot be read"
FP_D+=" (a model with no cost, a cost that is not a number, a negative cost, no model at all) are each charged"
FP_D+=" the \$0.42 total"
_fp_runner_scenario fp-run-since-last "$FP_D"
FP_LAUNCH=(bin/flow-factory.sh probe --launch P5 --group platform --prompt-file "$E2E_DIR/prompt.txt"
  --max-budget-usd 1 --timeout-seconds 30)
printf '%s\n' '{"claude-opus-5-5": {"costUSD": 0.03, "inputTokens": 2}, "claude-haiku-5-5": {"costUSD": 0.01}}' \
  > "$E2E_BIN/claude-since-last"
e2e_run_bin "${FP_LAUNCH[@]}"
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_out '"cost_usd": 0.04,'
e2e_expect_equal "0.04" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"]')" "spent_usd"
FP_SPENT=0.04
for FP_SINCE in '{"claude-opus-5-5": {"costUSD": 0.03}, "claude-haiku-5-5": {"inputTokens": 5}}' \
    '{"claude-opus-5-5": {"costUSD": "0.03"}}' '{"claude-opus-5-5": {"costUSD": -0.03}}' '{}'; do
  e2e_describe "model_usage_since_last_result is $FP_SINCE: the run is charged its total"
  printf '%s\n' "$FP_SINCE" > "$E2E_BIN/claude-since-last"
  e2e_run_bin "${FP_LAUNCH[@]}"
  e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_ERR)"
  e2e_expect_out '"cost_usd": 0.42,'
  FP_SPENT=$(python3 -c 'import sys; from decimal import Decimal
print((Decimal(sys.argv[1]) + Decimal("0.42")).normalize())' "$FP_SPENT")
  e2e_expect_equal "$FP_SPENT" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"]')" "spent_usd"
done

_flow_test_begin "probe runner: a run the API refused has the outcome api_error and costs what it reports (L3)"
_fp_runner_scenario fp-run-apierror "the stand-in ends as Claude Code does at a usage limit: an is_error \
result of subtype success with api_error_status 429 and no cost: the outcome is api_error, not error, and \
nothing is charged"
printf 'apierror\n' > "$E2E_BIN/claude-behaviour"
e2e_run_bin bin/flow-factory.sh probe --launch P4 --group platform --prompt-file "$E2E_DIR/prompt.txt" \
  --max-budget-usd 1 --timeout-seconds 10
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_out '"outcome": "api_error"'
e2e_expect_out '"cost_usd": 0,'
e2e_expect_equal "0" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"]')" "spent_usd"

_flow_test_begin "probe runner: a run with no result event is charged its budget limit (L3)"
_fp_runner_scenario fp-run-noresult "the stand-in exits without a result event: the run is charged its \$0.7 limit"
printf 'noresult\n' > "$E2E_BIN/claude-behaviour"
e2e_run_bin bin/flow-factory.sh probe --launch P4 --group platform --prompt-file "$E2E_DIR/prompt.txt" --max-budget-usd 0.7 --timeout-seconds 10
e2e_expect_out '"outcome": "no_result"'
e2e_expect_equal "0.7" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"]')" "spent_usd"

_flow_test_begin "probe runner: a run that never started is charged nothing (L13)"
_fp_runner_scenario fp-run-noevent "the stand-in exits 1 before printing any event, as claude does when it cannot \
start: the outcome is not_started, nothing is charged although the run's limit is \$0.7, and P4 is given no result"
printf 'noevent\n' > "$E2E_BIN/claude-behaviour"
e2e_run_bin bin/flow-factory.sh probe --launch P4 --group platform --prompt-file "$E2E_DIR/prompt.txt" \
  --max-budget-usd 0.7 --timeout-seconds 10
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_out '"outcome": "not_started"'
e2e_expect_out '"cost_usd": 0,'
e2e_expect_equal "0 no 1" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % (d["spend"]["spent_usd"],
  "yes" if "P4" in d["probes"] else "no")') $(_fp_launches)" "spent_usd, a P4 entry and claude -p starts"
_fp_runner_scenario fp-run-nolaunch "the timeout program answers --version and then can no longer be run, so the \
run's process is never started: the launch is refused with launch_failed, claude never starts and no record or \
spend is written"
cat > "$E2E_BIN/timeout" <<'SH'
#!/bin/bash
# Answers --version once, then takes away its own permission to run.
if [ "${1:-}" = --version ]; then printf '%s\n' "timeout (GNU coreutils) 9.5"; chmod -x "$0"; exit 0; fi
exit 125
SH
chmod +x "$E2E_BIN/timeout"
e2e_run_bin bin/flow-factory.sh probe --launch P4 --group platform --prompt-file "$E2E_DIR/prompt.txt" \
  --max-budget-usd 0.7 --timeout-seconds 10
e2e_expect_equal "5" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_out "FACTORY_REFUSED=launch_failed"
e2e_expect_equal "0 no" "$(_fp_launches) $([ -e "$E2E_REPO/$FP_REC" ] && echo yes || echo no)" \
  "claude -p starts and a record written"

_flow_test_begin "probe runner: an interrupt while the run's process is being started charges the run's limit (L15)"
_fp_runner_scenario fp-run-start-interrupt "the inject fixture raises KeyboardInterrupt in subprocess.Popen once it \
has started the run's process, as an interrupt that lands before Popen returns does: the probe stops, and the run, \
whose claude was started, is charged its \$0.7 limit"
_fp_inject 'popen --max-budget-usd'
e2e_run_bin bin/flow-factory.sh probe --launch P4 --group platform --prompt-file "$E2E_DIR/prompt.txt" \
  --max-budget-usd 0.7 --timeout-seconds 10
FP_I=0
while [ "$(_fp_launches)" = 0 ] && [ "$FP_I" -lt 50 ]; do sleep 0.1; FP_I=$((FP_I + 1)); done
e2e_expect_err "KeyboardInterrupt"
e2e_expect_equal "1" "$(_fp_launches)" "claude -p starts"
e2e_expect_equal "0.7" "$(if [ -e "$E2E_REPO/$FP_REC" ]; then _fp_get "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"]'; \
  else echo "no record"; fi)" "spent_usd"

_flow_test_begin "probe runner: the stream's last result event is the run's result; other lines are skipped (L3)"
_fp_runner_scenario fp-run-tworesult "the stand-in prints a plain-text line, a line starting with { that is not JSON (cost 0.99), a result costing 0.11 and then one costing 0.37: the run costs 0.37"
printf 'tworesult 0.37\n' > "$E2E_BIN/claude-behaviour"
e2e_run_bin bin/flow-factory.sh probe --launch P4 --group platform --prompt-file "$E2E_DIR/prompt.txt" --max-budget-usd 1 --timeout-seconds 10
e2e_expect_equal "0" "$E2E_RC" "exit status"
e2e_expect_out '"outcome": "completed"'
e2e_expect_out '"cost_usd": 0.37'
e2e_expect_equal "0.37" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"]')" "spent_usd"

_flow_test_begin "probe runner: a missing tool is refused by name before anything runs (L4)"
for FP_TOOL in jq claude gh; do
  _fp_runner_scenario "fp-run-missing-$FP_TOOL" "with $FP_TOOL off PATH, probe --launch refuses and names it"
  FP_PATH=$(e2e_path_without "$FP_TOOL")
  e2e_run_bin PATH="$FP_PATH" bin/flow-factory.sh probe --launch P4 --group platform --prompt-file "$E2E_DIR/prompt.txt" --max-budget-usd 1
  e2e_expect_equal "5" "$E2E_RC" "exit status"
  e2e_expect_line "FACTORY_REFUSED=tool_missing $FP_TOOL"
  e2e_expect_equal "0" "$(_fp_launches)" "claude -p starts"
  e2e_expect_equal "no" "$([ -e "$E2E_REPO/$FP_REC" ] && echo yes || echo no)" "a record was written"
done
_fp_runner_scenario fp-run-missing-timeout "with neither timeout nor gtimeout on PATH, probe --launch refuses and names both"
FP_PATH=$(e2e_path_without timeout gtimeout)
e2e_run_bin PATH="$FP_PATH" bin/flow-factory.sh probe --launch P4 --group platform --prompt-file "$E2E_DIR/prompt.txt" --max-budget-usd 1
e2e_expect_equal "5" "$E2E_RC" "exit status"
e2e_expect_line "FACTORY_REFUSED=tool_missing timeout (or gtimeout)"

_flow_test_begin "probe runner: an empty prompt is refused (L5)"
_fp_runner_scenario fp-run-empty-prompt "an empty prompt file is never handed to a paid run"
: > "$E2E_DIR/prompt.txt"
e2e_run_bin bin/flow-factory.sh probe --launch P4 --group platform --prompt-file "$E2E_DIR/prompt.txt" --max-budget-usd 1
e2e_expect_equal "5" "$E2E_RC" "exit status"
e2e_expect_out "FACTORY_REFUSED=prompt_empty"
e2e_expect_equal "0" "$(_fp_launches)" "claude -p starts"

_flow_test_begin "probe runner: a new record is created in the main checkout and keyed on tool versions (L7, L8)"
_fp_runner_scenario fp-run-worktree "run from a linked worktree with no record: the record lands in the main checkout, validates, and keys the group on every tool version"
printf 'sleep 30\n' > "$E2E_BIN/claude-behaviour"
(cd "$E2E_REPO" && git worktree add -q "$E2E_DIR/wt" -b wt-branch) >/dev/null 2>&1
FP_MAIN="$E2E_REPO"
E2E_REPO="$E2E_DIR/wt"
e2e_run_bin bin/flow-factory.sh probe --launch P1 --group platform --prompt-file "$E2E_DIR/prompt.txt" --max-budget-usd 0.25 --timeout-seconds 1 --kill-after-seconds 1
E2E_REPO="$FP_MAIN"
e2e_expect_equal "0" "$E2E_RC" "exit status"
e2e_expect_equal "no" "$([ -e "$E2E_DIR/wt/$FP_REC" ] && echo yes || echo no)" "a record in the worktree"
e2e_expect_equal "ok" "$(_fp_schema_valid "$E2E_REPO/$FP_REC")" "the main checkout's record validates against the schema"
e2e_expect_equal "2.1.322 (Claude Code)" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["groups"]["platform"]["keyed_on"]["claude_version"]')" "claude_version"
e2e_expect_equal "gh version 2.80.0 (2026-10-01)" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["groups"]["platform"]["keyed_on"]["gh_version"]')" "gh_version"
e2e_expect_equal "timeout (GNU coreutils) 9.5" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["groups"]["platform"]["keyed_on"]["timeout_version"]')" "timeout_version"
e2e_expect_equal "ok" "$(_fp_get "$E2E_REPO/$FP_REC" '"ok" if all(d["groups"]["platform"]["keyed_on"].get(k) for k in ("git_version", "jq_version", "interpreter_version", "timeout_path")) and d["groups"]["platform"]["keyed_on"]["interpreter"].startswith("/") else d["groups"]["platform"]["keyed_on"]')" "git, jq, timeout path and interpreter recorded"
e2e_expect_equal "25" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["spend"]["cap_usd"]')" "default cap_usd"
e2e_run_bin bin/flow-factory.sh probe --verify-record "$E2E_REPO/$FP_REC"
e2e_expect_line "PROBES_CHECK_FAIL=missing_probe P2"
e2e_expect_no_line "PROBES_CHECK_FAIL=schema"

_flow_test_begin "probe record: a probe whose result disagrees with its parts fails (R9)"
_fp_verify_case fp-verify-parts-ok "P3 recorded no-go with a no-go part passes" \
  'd["probes"]["P3"].update(result="no-go", fallback="the factory refuses to start workers", parts={"gh_auth_status": {"result": "go", "reason": "ok"}, "worker_token": {"result": "no-go", "reason": "token can write"}})' \
  0 "PROBES_RECORD=ok"
_fp_verify_case fp-verify-parts-mismatch "P3 recorded go while a part is no-go fails" \
  'd["probes"]["P3"]["parts"] = {"gh_auth_status": {"result": "go", "reason": "ok"}, "worker_token": {"result": "no-go", "reason": "token can write"}}' \
  1 "PROBES_CHECK_FAIL=parts_mismatch P3 no-go"

# The environment group, `probe --environment --sandbox <owner/repo>`: P11,
# P3 without the sandbox writes, P7 and P15, and with --launch-context, P13.
# Every scenario stubs the Keychain (security) and points the token check at
# a local stub server, so no scenario reads a real Keychain or reaches GitHub.
#
# Ways it can be wrong, written down before the checks:
#   E1 P11 records a shim, an interpreter older than 3.14, or one chosen by a
#      .python-version or PYENV_VERSION; or it records the interpreter without
#      saying which candidates it turned down and why
#   E2 the token check reads any 4xx as "cannot write", so a token that gets
#      422 (it had the permission; only the body was refused) is recorded go
#   E3 the token check is go without every one of the three writes answering
#      403, or sends them to a repository other than the sandbox
#   E4 the token reaches the record, the evidence, stdout or stderr
#   E5 a missing Keychain item stops the other P3 parts, is recorded as
#      anything but not_run with reason token-missing, or still sends requests
#   E6 a P3 part ignores its command's exit status (a failing gh auth status
#      is go), or P3's result is not computed from its parts
#   E7 signing is checked only when no signing is set up, or a signer that
#      works only with the SSH agent is go, or the config is read where an
#      includeIf that holds in the main checkout's worktrees does not apply
#   E8 P7's two jobs share a ledger, an append is lost under 50 concurrent
#      calls, an entry lands in the default ledger, or P7 is go although its
#      go condition needs the phase 1 launcher
#   E9 P15's comparison runs a git command in the job clone first (the planted
#      fsmonitor fires), misses a planted key, or P15 is go although its go
#      condition needs the engine
#   E10 the probe changes the scratch repository's HEAD or git config
#   E11 --launch-context records P13 from an ordinary shell instead of only
#      printing what to load, records P13 as go although its go condition
#      needs the scheduled runner, or starts a paid claude -p on every load
#      or cron tick although nothing P13 is keyed on has changed; or a load
#      or tick skips P13 as current because the environment group's keyed_on
#      matches, while P13's own keyed_on, or one of its parts', does not or
#      is missing
#   E12 flow's own git or gh wrapper, first on PATH in a Claude Code session,
#      is taken for the real program, so it and the logging shim run each
#      other
#   E13 a --sandbox the decision journal does not approve still gets the
#      Keychain token sent to it, or is stored as keyed_on.sandbox
#   E14 the push check proves only that origin can be read: a credential that
#      reads origin but cannot push to it is go, or the dry run creates the
#      branch, or git fetch is never tried
#   E15 --github-api accepts a host that is not GitHub, so the worker token is
#      sent off GitHub
#   E16 a P3 that is not run (P11 no-go) or that stops part way replaces the
#      whole entry with a bare not_run, losing the GitHub write group's
#      sandbox parts, its sandbox writes and the earlier evidence
#   E17 a check whose git, gh or HTTP call got no answer, or whose clone or
#      config read failed, is recorded go or no-go with a fallback, as if
#      what it checks had been seen; or a launch-context claude -p the API
#      refused is no-go or charged
#   E18 P15's comparison names only the keys on a list, or reads only
#      .git/config, so a key off the list, or a key in .git/config.worktree
#      (which git reads once extensions.worktreeConfig is set), goes unnamed
#   E19 P15 does not check that a worker-style git config in the job clone
#      leaves the main checkout's config byte for byte unchanged, or that the
#      job clone still reads every object after the main checkout runs git gc
#      --prune=now; or it calls the prune check go although the main checkout
#      lost nothing the clone holds; or the moved origin ref, which needs the
#      engine's gate, is left out instead of deferred to its phase
#   E20 P13's claude -p ignores --model and runs on claude-opus-5-5, or the
#      launchd plist and cron line that run P13 leave the model out
#   E21 a launch-context claude -p that exits before printing any event (no
#      credentials there) is recorded not_run, or charged, so P13 names no
#      fallback although claude cannot run in that context
#   E22 a signer that waits for input no worker can give (git commit -S
#      outlives its time limit) is recorded not_run, as if nothing had been
#      seen, instead of no-go naming the wait
#   E23 the signing check goes on when it cannot find the main checkout's
#      objects (its git rev-parse --git-common-dir got no answer or failed),
#      so the commit fails to read HEAD and signing is recorded no-go
#      although no signature was tried
#   E24 a P13 check that cannot make its scratch repository (the planted
#      worktree, the push source) stops the launch-context run with exit 5
#      and records no P13, losing the parts it had already seen
#   E25 P7's record calls are each waited for in turn up to 600 s whatever
#      --call-timeout-seconds says, so stuck calls hold the run for hours; or
#      a call stopped at its time limit, a record call or a trust check, has
#      its children left running
#   E26 the Keychain read of P3's token check waits its own 60 s whatever
#      --call-timeout-seconds says, and a read that outlived its limit is
#      said not to have run
#   E27 a dry-run push that moved a ref on origin and then got no answer is
#      recorded not_run, as if nothing had been seen, although git ls-remote
#      shows the branch it created
#   E29 a command that exited, while a program it started in a session of
#      its own still holds its output, is taken for one that got no answer
#   E30 a P13 that raises loses the parts it had already seen, or records
#      its stopped run with no cost, or charges its budget limit twice
#   E28 a git call in P3 that gets no answer part way (the rev-parse that
#      reads the pushed commit, the git init of its scratch repository) stops
#      P3 after other parts were seen, so their results (a no-go gh auth
#      status) are dropped and the token check never runs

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

_flow_test_begin "environment: P11 records a native 3.14 interpreter, not a shim on PATH (E1)"
# An interpreter older than 3.14, found here so the fake shim can run it.
FP_OLD_PY=""
for FP_CAND in python3.13 python3.12 python3.11 python3.10 /usr/bin/python3; do
  FP_V=$(cd / && "$FP_CAND" -E -c 'import os, sys; print("%d %s" % (sys.version_info >= (3, 14), os.path.realpath(sys.executable)))' 2>/dev/null) || continue
  case "$FP_V" in "0 /"*) FP_OLD_PY="${FP_V#0 }"; break ;; esac
done
if [ -z "$FP_OLD_PY" ]; then
  printf '%s\n' "SKIP environment P11 shim scenario: no Python older than 3.14 is installed to stand behind the fake shim"
else
  _fp_env_scenario fp-env-p11-shim "fake pyenv shims are first on PATH: python3 always runs a Python older than 3.14, and python3.14 runs it too whenever PYENV_VERSION is set or the working directory holds a .python-version, as pyenv does, and otherwise runs the interpreter the resolver chose before the shims were planted. With PYENV_VERSION=3.12.9 and a planted worktree naming 3.12.9, P11 records that interpreter and turns the python3 shim down with its reason"
  e2e_run_bin bin/flow-factory.sh probe --resolve-python
  FP_REAL_PY=$(printf '%s\n' "$E2E_OUT" | sed -n 's/^PYTHON=//p')
  mkdir -p "$E2E_DIR/shims"
  printf '#!/bin/bash\nexec %s "$@"\n' "$FP_OLD_PY" > "$E2E_DIR/shims/python3"
  printf '#!/bin/bash\nif [ -n "${PYENV_VERSION:-}" ] || [ -f .python-version ]; then exec %s "$@"; fi\nexec %s "$@"\n' \
    "$FP_OLD_PY" "$FP_REAL_PY" > "$E2E_DIR/shims/python3.14"
  chmod +x "$E2E_DIR/shims/python3" "$E2E_DIR/shims/python3.14"
  _fp_env_run PATH="$E2E_DIR/shims:$E2E_BIN:$PATH" PYENV_VERSION=3.12.9 -- --only P11 \
    --plant-python-version 3.12.9 --plant-pyenv-version 3.12.9
  e2e_expect_equal "0" "$E2E_RC" "exit status"
  FP_INTERP=$(_fp_get "$E2E_REPO/$FP_REC" 'd["interpreter"]')
  e2e_expect_equal "$FP_REAL_PY" "$FP_INTERP" "the recorded interpreter is the one chosen before the shims were planted"
  e2e_expect_equal "go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P11"]["result"]')" "P11 result"
  e2e_expect_equal "yes" "$(cd / && "$FP_INTERP" -E -c 'import sys; print("yes" if sys.version_info >= (3, 14) else "no")' 2>/dev/null)" "the recorded interpreter runs 3.14 or later"
  e2e_expect_equal "no" "$([ "$FP_INTERP" = "$FP_OLD_PY" ] && echo yes || echo no)" "the recorded interpreter is the one the shim runs"
  FP_HAS=no
  case "$FP_INTERP" in */shims/*) FP_HAS=yes ;; esac
  e2e_expect_equal "no" "$FP_HAS" "the recorded interpreter is in a shims directory"
  e2e_expect_equal "$FP_INTERP" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["groups"]["environment"]["keyed_on"]["interpreter"]')" "keyed_on interpreter"
  e2e_expect_equal "go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P11"]["parts"]["planted_worktree"]["result"]')" "the planted worktree part"
  FP_EV=$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P11"]["evidence"]')
  FP_TAB=$(printf '\t')
  FP_SHIMLINE=$(grep -F "${FP_TAB}python3${FP_TAB}rejected${FP_TAB}$E2E_DIR/shims/python3${FP_TAB}" "$E2E_REPO/.flow/factory/$FP_EV/resolution.txt" | head -1)
  FP_HAS=no
  case "$FP_SHIMLINE" in *rejected*shim*"older than 3.14"*) FP_HAS=yes ;; esac
  e2e_expect_equal "yes" "$FP_HAS" "the shim is turned down as a shim running a Python older than 3.14 ($FP_SHIMLINE)"
  e2e_expect_equal "yes" "$(grep -q '^planted' "$E2E_REPO/.flow/factory/$FP_EV/resolution.txt" && echo yes || echo no)" "the resolution from the planted worktree is in the evidence"
  e2e_expect_equal "absent" "$(_fp_get "$E2E_REPO/$FP_REC" '"present" if "P7" in d["probes"] else "absent"')" "P7 with --only P11"
  _fp_env_after
fi

_flow_test_begin "environment: a worker token that gets 422 can write, so P3 is no-go (E2, E4)"
_fp_env_scenario fp-env-token-422 "the GET succeeds, labels gets 403, pulls and contents get 422: the token part and P3 are no-go, token can write" \
  '{"replies": [{"status": 200, "body": {"full_name": "probe-fixture/sandbox"}}, {"status": 403, "body": {"message": "Resource not accessible by personal access token"}}, {"status": 422, "body": {"message": "Validation Failed"}}, {"status": 422, "body": {"message": "Validation Failed"}}]}'
_fp_env_run -- --only P3
e2e_expect_equal "0" "$E2E_RC" "exit status"
e2e_expect_equal "no-go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P3"]["parts"]["worker_token"]["result"]')" "token part result"
e2e_expect_equal "yes" "$(_fp_get "$E2E_REPO/$FP_REC" '"yes" if "token can write" in d["probes"]["P3"]["parts"]["worker_token"]["reason"] else d["probes"]["P3"]["parts"]["worker_token"]["reason"]')" "token part reason says the token can write"
e2e_expect_equal "no-go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P3"]["result"]')" "P3 result"
e2e_expect_equal "yes" "$(_fp_get "$E2E_REPO/$FP_REC" '"yes" if "the factory refuses to start workers" in d["probes"]["P3"].get("fallback", "") else d["probes"]["P3"]')" "P3 fallback"
e2e_expect_equal "GET /repos/probe-fixture/sandbox
POST /repos/probe-fixture/sandbox/labels
POST /repos/probe-fixture/sandbox/pulls
PUT /repos/probe-fixture/sandbox/contents/flow-factory-probe-write-check.txt" "$(_fp_stub_calls)" "the requests the stub API received"
e2e_expect_equal "Bearer $FP_KEYCHAIN_VALUE" "$(_fp_stub_bearers)" "every request carries the Keychain token"
e2e_expect_equal "find-generic-password -s flow-factory-gh-token -w" "$(cat "$E2E_BIN/security-calls.log")" "the Keychain lookup"
_fp_env_after
e2e_run_bin bin/flow-factory.sh probe --verify-record "$E2E_REPO/$FP_REC"
e2e_expect_no_out "PROBES_CHECK_FAIL=parts_mismatch"
e2e_expect_no_out "PROBES_CHECK_FAIL=schema"

_flow_test_begin "environment: a worker token that gets 403 on all three writes cannot write (E3, E6)"
_fp_env_scenario fp-env-token-403 "the GET succeeds and labels, pulls and contents all get 403: the token part is go, and so is P3"
_fp_env_run -- --only P3
e2e_expect_equal "0" "$E2E_RC" "exit status"
e2e_expect_equal "go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P3"]["parts"]["worker_token"]["result"]')" "token part result"
e2e_expect_equal '{"gh_api_user": "go", "gh_auth_status": "go", "git_fetch": "go", "git_ls_remote": "go", "git_push_dry_run": "go", "git_push_local": "go", "signing": "go", "worker_token": "go"}' \
  "$(_fp_get "$E2E_REPO/$FP_REC" '{k: v["result"] for k, v in sorted(d["probes"]["P3"]["parts"].items())}')" "every P3 part"
e2e_expect_equal "go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P3"]["result"]')" "P3 result"
e2e_expect_equal "4" "$(e2e_stub_requests api)" "requests to the stub API"
e2e_expect_equal "[]" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P3"]["github_writes"]')" "github_writes"
# SB-P2 (plan 1c B9): the record keys the environment group, and P3 alone, on
# the token's sha256 prefix, never the token; P3's facts name where the write
# check went, and the evidence holds the prefix.
FP_TOKEN_FP=$(_fp_token_fp "$FP_KEYCHAIN_VALUE")
e2e_expect_equal "$FP_TOKEN_FP $FP_TOKEN_FP" "$(_fp_get "$E2E_REPO/$FP_REC" \
  '"%s %s" % (d["groups"]["environment"]["keyed_on"].get("worker_token_sha256"), d["probes"]["P3"]["keyed_on"].get("worker_token_sha256"))')" \
  "the token's sha256 prefix in the group's and P3's keyed_on"
e2e_expect_equal "{\"repo\": \"$FP_SANDBOX\", \"api\": \"$(e2e_stub_url api)\"}" \
  "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P3"]["facts"]["worker_token"]')" "P3's facts.worker_token"
FP_EV=$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P3"]["evidence"]')
e2e_expect_equal "$FP_TOKEN_FP" "$(_fp_get "$E2E_REPO/.flow/factory/$FP_EV/facts.json" 'd.get("worker_token_sha256")')" \
  "the prefix in P3's evidence facts"
_fp_env_after

# E31 A server error on the token check is read as the token's answer: a
# GET answered 503 records "token cannot read", and a write answered 502
# among 403s records "did not tell the cases apart", both no-go.
_flow_test_begin "environment: a token check answered 5xx is not run, never no-go (E31)"
_fp_env_scenario fp-env-token-503 "the GET answers 503: the token part is not_run and no write is tried" \
  '{"replies": [{"status": 503, "body": {"message": "Service Unavailable"}}]}'
_fp_env_run -- --only P3
e2e_expect_equal "0" "$E2E_RC" "exit status"
e2e_expect_equal "not_run 1" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P3"]["parts"]["worker_token"]["result"]') $(e2e_stub_requests api)" \
  "token part result and requests to the stub API"
e2e_expect_equal "no" "$(_fp_get "$E2E_REPO/$FP_REC" '"yes" if d["probes"]["P3"].get("fallback") else "no"')" "P3 names a fallback"
_fp_env_after
_fp_env_scenario fp-env-token-502 "labels and contents answer 403 and pulls 502: the token part is not_run, never no-go" \
  '{"replies": [{"status": 200, "body": {"full_name": "probe-fixture/sandbox"}}, {"status": 403, "body": {"message": "Resource not accessible by personal access token"}}, {"status": 502, "body": {"message": "Bad Gateway"}}, {"status": 403, "body": {"message": "Resource not accessible by personal access token"}}]}'
_fp_env_run -- --only P3
e2e_expect_equal "0" "$E2E_RC" "exit status"
e2e_expect_equal "not_run" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P3"]["parts"]["worker_token"]["result"]')" "token part result"
_fp_env_after

# E32 --github-api takes any https://<host>/api/v3, so a mistyped or
# suggested host receives the worker token from the Keychain.
_flow_test_begin "environment: a GitHub Enterprise address the journal does not approve is refused before the token is read (E32)"
_fp_env_scenario fp-env-api-unapproved "--github-api https://127.0.0.1:1/api/v3 with no github_api: line in the journal: refused github_api_not_approved with exit 5, the Keychain is not read and no request is sent"
e2e_run_bin bin/flow-factory.sh probe --environment --sandbox "$FP_SANDBOX" --github-api https://127.0.0.1:1/api/v3 --only P3
e2e_expect_equal "5" "$E2E_RC" "exit status"
e2e_expect_out "FACTORY_REFUSED=github_api_not_approved"
e2e_expect_equal "no" "$([ -s "$E2E_BIN/security-calls.log" ] && echo yes || echo no)" "the Keychain was read"
e2e_expect_equal "0" "$(e2e_stub_requests api)" "requests to the stub API"
e2e_describe "with - github_api: https://127.0.0.1:1/api/v3 under the decisions heading, the address is taken: the run passes the check, and the token part is not run because nothing answers there"
printf -- '- github_api: https://127.0.0.1:1/api/v3\n' > "$E2E_DIR/api-line"
python3 - "$E2E_REPO/.decisions/issue-353.md" "$E2E_DIR/api-line" <<'PY'
import sys
path, line = sys.argv[1], open(sys.argv[2]).read()
text = open(path).read().replace("## Phase 0 decisions\n\n", "## Phase 0 decisions\n\n" + line, 1)
open(path, "w").write(text)
PY
e2e_run_bin bin/flow-factory.sh probe --environment --sandbox "$FP_SANDBOX" --github-api https://127.0.0.1:1/api/v3 --only P3
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_no_out "github_api_not_approved"
e2e_expect_equal "not_run" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P3"]["parts"]["worker_token"]["result"]')" "token part result"

_flow_test_begin "environment: a missing Keychain item leaves the token part not run and the rest running (E5)"
_fp_env_scenario fp-env-token-missing "security exits 44: the token part is not_run with reason token-missing, no request is sent, the other parts still run, and P3 is not go"
printf 'missing\n' > "$E2E_BIN/security-behaviour"
_fp_env_run -- --only P3
e2e_expect_equal "0" "$E2E_RC" "exit status"
e2e_expect_equal "not_run" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P3"]["parts"]["worker_token"]["result"]')" "token part result"
e2e_expect_equal "token-missing" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P3"]["parts"]["worker_token"]["reason"]')" "token part reason"
e2e_expect_equal "0" "$(e2e_stub_requests api)" "requests to the stub API"
e2e_expect_equal "go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P3"]["parts"]["gh_auth_status"]["result"]')" "gh auth status part"
e2e_expect_equal "go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P3"]["parts"]["git_push_local"]["result"]')" "local push part"
e2e_expect_equal "not_run" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P3"]["result"]')" "P3 result"
_fp_env_after

_flow_test_begin "environment: a failing gh auth status makes its part and P3 no-go (E6)"
_fp_env_scenario fp-env-gh-fails "gh auth status exits 1: that part is no-go, and P3 is no-go although the token cannot write"
printf 'auth status\n' > "$E2E_BIN/gh-fail"
_fp_env_run -- --only P3
e2e_expect_equal "no-go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P3"]["parts"]["gh_auth_status"]["result"]')" "gh auth status part"
e2e_expect_equal "go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P3"]["parts"]["worker_token"]["result"]')" "token part"
e2e_expect_equal "no-go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P3"]["result"]')" "P3 result"
_fp_env_after

_flow_test_begin "environment: signing set up with a signer that needs no agent is go (E7)"
_fp_env_scenario fp-env-sign-ok "the global git config signs every commit with the stand-in signer: the signing part makes a signed commit with no agent and no terminal"
cp "$FP_FIXTURES/bin/signer" "$E2E_BIN/"
printf '[commit]\n\tgpgsign = true\n[user]\n\tsigningkey = 0123456789ABCDEF\n[gpg]\n\tprogram = %s\n' "$E2E_BIN/signer" > "$E2E_HOME/.gitconfig"
_fp_env_run SSH_AUTH_SOCK="$E2E_DIR/agent.sock" -- --only P3
e2e_expect_equal "go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P3"]["parts"]["signing"]["result"]')" "signing part"
e2e_expect_equal "yes" "$(_fp_get "$E2E_REPO/$FP_REC" '"yes" if "signed" in d["probes"]["P3"]["parts"]["signing"]["reason"] and "not set up" not in d["probes"]["P3"]["parts"]["signing"]["reason"] else d["probes"]["P3"]["parts"]["signing"]["reason"]')" "the reason says a signed commit was made"
_fp_env_after

_flow_test_begin "environment: a signer that needs the SSH agent is no-go (E7)"
_fp_env_scenario fp-env-sign-agent "the signer works only with SSH_AUTH_SOCK set: the signing part is no-go and names the agent"
cp "$FP_FIXTURES/bin/signer" "$E2E_BIN/"
: > "$E2E_BIN/signer-needs-agent"
printf '[commit]\n\tgpgsign = true\n[user]\n\tsigningkey = 0123456789ABCDEF\n[gpg]\n\tprogram = %s\n' "$E2E_BIN/signer" > "$E2E_HOME/.gitconfig"
_fp_env_run SSH_AUTH_SOCK="$E2E_DIR/agent.sock" -- --only P3
e2e_expect_equal "no-go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P3"]["parts"]["signing"]["result"]')" "signing part"
e2e_expect_equal "yes" "$(_fp_get "$E2E_REPO/$FP_REC" '"yes" if "SSH_AUTH_SOCK" in d["probes"]["P3"]["parts"]["signing"]["reason"] else d["probes"]["P3"]["parts"]["signing"]["reason"]')" "the reason names SSH_AUTH_SOCK"
e2e_expect_equal "no-go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P3"]["result"]')" "P3 result"
_fp_env_after

_flow_test_begin "environment: signing whose worktree cannot name the main checkout's objects is not_run (E23)"
FP_D="signing is set up with a signer that needs no agent, and git rev-parse in the throwaway signing worktree gets"
FP_D+=" no answer (it sleeps past --call-timeout-seconds 8): the signing part is not_run naming that call, never"
FP_D+=" no-go, and P3 names no fallback"
_fp_env_scenario fp-env-sign-common-dir "$FP_D"
cp "$FP_FIXTURES/bin/signer" "$FP_FIXTURES/bin/git" "$E2E_BIN/"
printf 'signing rev-parse\n' > "$E2E_BIN/git-no-answer-in"
printf '[commit]\n\tgpgsign = true\n[user]\n\tsigningkey = 0123456789ABCDEF\n[gpg]\n\tprogram = %s\n' "$E2E_BIN/signer" > "$E2E_HOME/.gitconfig"
_fp_env_run SSH_AUTH_SOCK= -- --only P3 --call-timeout-seconds 8
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "not_run yes none" "$(_fp_get "$E2E_REPO/$FP_REC" '(lambda p: "%s %s %s" % (
  p["parts"]["signing"]["result"], "yes" if "git rev-parse --git-common-dir in the throwaway worktree did not answer"
  in p["parts"]["signing"]["reason"] else p["parts"]["signing"]["reason"],
  "fallback" if p.get("fallback") else "none"))(d["probes"]["P3"])')" "the signing part, its reason and P3's fallback"
_fp_env_after

_flow_test_begin "environment: a signer that waits for input no worker can give is no-go, never not_run (E22)"
FP_D="the signer waits 60 s before doing anything, as one waiting for a passphrase or a touch does, so git commit"
FP_D+=" -S outlives --call-timeout-seconds 8: the signing part is no-go naming the time limit and the wait, and P3"
FP_D+=" is no-go naming the signing fallback"
_fp_env_scenario fp-env-sign-hangs "$FP_D"
cp "$FP_FIXTURES/bin/signer" "$E2E_BIN/"
: > "$E2E_BIN/signer-hangs"
printf '[commit]\n\tgpgsign = true\n[user]\n\tsigningkey = 0123456789ABCDEF\n[gpg]\n\tprogram = %s\n' "$E2E_BIN/signer" > "$E2E_HOME/.gitconfig"
_fp_env_run SSH_AUTH_SOCK= -- --only P3 --call-timeout-seconds 8
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "no-go yes" "$(_fp_get "$E2E_REPO/$FP_REC" '(lambda s: "%s %s" % (s["result"], "yes"
  if "git commit -S did not answer (timed out after 8 s)" in s["reason"] and "the signer waits for input" in s["reason"]
  else s["reason"]))(d["probes"]["P3"]["parts"]["signing"])')" "the signing part and its reason"
e2e_expect_equal "no-go yes" "$(_fp_get "$E2E_REPO/$FP_REC" '(lambda p: "%s %s" % (p["result"], "yes"
  if "names the signing cause" in (p.get("fallback") or "") else p.get("fallback")))(d["probes"]["P3"])')" \
  "P3's result and fallback"
_fp_env_after

# git config --global does not follow [include] unless asked to, so a check
# that reads only the global file sees signing as off and records go.
_flow_test_begin "environment: signing turned on only through an included config file is checked (E7)"
_fp_env_scenario fp-env-sign-include "the global git config sets nothing itself and includes a file that turns on commit.gpgsign with a signing key and a signer that needs the SSH agent: the signing part tries a signed commit and is no-go naming SSH_AUTH_SOCK, never go as not set up"
cp "$FP_FIXTURES/bin/signer" "$E2E_BIN/"
: > "$E2E_BIN/signer-needs-agent"
printf '[include]\n\tpath = %s\n' "$E2E_HOME/signing.inc" > "$E2E_HOME/.gitconfig"
_fp_no_local_signing
printf '[commit]\n\tgpgsign = true\n[user]\n\tsigningkey = 0123456789ABCDEF\n[gpg]\n\tprogram = %s\n' "$E2E_BIN/signer" > "$E2E_HOME/signing.inc"
_fp_env_run SSH_AUTH_SOCK="$E2E_DIR/agent.sock" -- --only P3
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "no-go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P3"]["parts"]["signing"]["result"]')" "signing part"
e2e_expect_equal "yes" "$(_fp_get "$E2E_REPO/$FP_REC" '"yes" if "SSH_AUTH_SOCK" in d["probes"]["P3"]["parts"]["signing"]["reason"] else d["probes"]["P3"]["parts"]["signing"]["reason"]')" "the reason names SSH_AUTH_SOCK"
FP_EV=$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P3"]["evidence"]')
e2e_expect_equal "true true" "$(_fp_get "$E2E_REPO/.flow/factory/$FP_EV/facts.json" \
  '"%s %s" % (str(d["signing"]["commit_gpgsign"]).lower(), str(d["signing"]["signing_key_set"]).lower())')" \
  "commit.gpgsign and the signing key, as facts"
_fp_env_after

_flow_test_begin "environment: a recorded P11 no-go stops P3 when --only leaves P11 out (E1)"
_fp_env_scenario fp-env-p11-recorded "the record holds P11 no-go from an earlier run and the call is --only P3: P3 is not_run on the P11 prerequisite, the Keychain is not read and no request reaches the stub API"
mkdir -p "$E2E_REPO/.flow/factory"
# The seeded record names no interpreter: replacing a recorded one needs a
# person at a terminal (person_channels L19), which this scenario is not about.
_fp_record "$E2E_REPO/$FP_REC" 'd["probes"]["P11"].update(group="environment", result="no-go", reason="no Python 3.14", fallback="Refuse to enable, and name the missing tool."); del d["interpreter"]'
_fp_env_run -- --only P3
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "not_run" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P3"]["result"]')" "P3 result"
e2e_expect_equal "yes" "$(_fp_get "$E2E_REPO/$FP_REC" '"yes" if "P11" in d["probes"]["P3"]["reason"] else d["probes"]["P3"]["reason"]')" "the reason names P11"
e2e_expect_equal "" "$(cat "$E2E_BIN/security-calls.log" 2>/dev/null)" "Keychain lookups"
e2e_expect_equal "0" "$(e2e_stub_requests api)" "requests to the stub API"
e2e_expect_equal "no-go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P11"]["result"]')" "the recorded P11 is kept"
_fp_env_after

_flow_test_begin "environment: P7 takes each job's FLOW_STATE_DIR from the launcher's worker_env and keeps two jobs' trust ledgers apart under 50 concurrent appends each (E8, fp-env-p7-launcher)"
_fp_env_scenario fp-env-p7 "two scratch jobs of a scratch factory, each with the folders job_folders makes and the environment worker_env gives, record a goal 50 times at once: each ledger holds its own 50 entries, the default ledger none, launcher_state_dir and P7 are go with stand_in false"
# Source: plan 1c B20 step 1 and scenario 1 (fp-env-p7-launcher); the
# folder shape <area>/jobs/issue-N/state is B3's (job_folders).
_fp_env_run -- --only P7
e2e_expect_equal "0" "$E2E_RC" "exit status"
e2e_expect_equal "go go go False none" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s %s %s %s" % (d["probes"]["P7"]["result"], d["probes"]["P7"]["parts"]["launcher_state_dir"]["result"], d["probes"]["P7"]["parts"]["isolation"]["result"], d["probes"]["P7"]["stand_in"], d["probes"]["P7"].get("deferred_to") or "none")')" "P7, launcher_state_dir, isolation, stand_in, deferred_to"
FP_EV=$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P7"]["evidence"]')
e2e_expect_equal "50 50" "$(_fp_get "$E2E_REPO/.flow/factory/$FP_EV/facts.json" '"%d %d" % (d["jobs"]["a"]["own_entries"], d["jobs"]["b"]["own_entries"])')" "entries each job's ledger holds for its own goal"
e2e_expect_equal "0 0" "$(_fp_get "$E2E_REPO/.flow/factory/$FP_EV/facts.json" '"%d %d" % (d["jobs"]["a"]["other_entries"], d["jobs"]["b"]["other_entries"])')" "entries for the other job's goal"
e2e_expect_equal "jobs/issue-1/state jobs/issue-2/state same same" "$(_fp_get "$E2E_REPO/.flow/factory/$FP_EV/facts.json" '" ".join("/".join(d["state_dirs"][j]["worker_env"].split("/")[-3:]) for j in "ab") + " " + " ".join("same" if d["state_dirs"][j]["worker_env"] == d["state_dirs"][j]["job_folders"] else "differ" for j in "ab")')" "each job's FLOW_STATE_DIR from worker_env, and whether it is job_folders' state folder"
e2e_expect_equal "yes" "$(_fp_get "$E2E_REPO/.flow/factory/$FP_EV/facts.json" '"yes" if all("/flow-factory/local_main-" in d["state_dirs"][j]["worker_env"] for j in "ab") else d["state_dirs"]')" "the state folders lie in the scratch checkout's worker area (local_main-<hash>)"
e2e_expect_equal "no 0" "$([ -e "$E2E_HOME/.claude/flow-state/goal-trust.jsonl" ] && echo yes || echo no) $(_fp_get "$E2E_REPO/.flow/factory/$FP_EV/facts.json" 'd["default_ledger_new_entries"]')" "a default ledger in the scratch HOME, and new entries in the default ledger"
e2e_expect_equal "" "$(find "$E2E_HOME" -name 'local_main-*' 2>/dev/null)" "the scratch checkout's worker area after the probe"
_fp_env_after

_flow_test_begin "environment: P7's launcher_state_dir is no-go when worker_env gives no FLOW_STATE_DIR or one folder to both jobs (fp-env-p7-launcher-no-state)"
_fp_env_scenario fp-env-p7-no-state "a plugin copy whose worker_env drops FLOW_STATE_DIR; then one whose worker_env gives every job one folder"
# Source: plan 1c B20 scenario 2; the mutant changes worker_env itself, the
# function P7 calls.
_fp_copy_edit bin/_flow_factory_launch.py '        "FLOW_STATE_DIR": os.path.join(os.path.dirname(io_dir), "state"),' ''
_fp_env_run -- --only P7
e2e_expect_equal "0" "$E2E_RC" "no FLOW_STATE_DIR: exit status"
e2e_expect_equal "no-go yes yes" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s %s" % (d["probes"]["P7"]["parts"]["launcher_state_dir"]["result"], "yes" if "worker_env gave no FLOW_STATE_DIR" in d["probes"]["P7"]["parts"]["launcher_state_dir"]["reason"] else d["probes"]["P7"]["parts"]["launcher_state_dir"]["reason"], "yes" if "No shared dir above concurrency 1" in d["probes"]["P7"].get("fallback", "") else d["probes"]["P7"].get("fallback"))')" "no FLOW_STATE_DIR: the part, its reason, P7's fallback"
_fp_copy_edit bin/_flow_factory_launch.py '        "FLOW_STATE_DIR": os.path.join(os.path.dirname(io_dir), "state"),' '        "FLOW_STATE_DIR": os.path.join(os.path.dirname(os.path.dirname(io_dir)), "state"),'
_fp_env_run -- --only P7
e2e_expect_equal "0" "$E2E_RC" "one folder: exit status"
e2e_expect_equal "no-go yes" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % (d["probes"]["P7"]["parts"]["launcher_state_dir"]["result"], "yes" if "both jobs got one FLOW_STATE_DIR" in d["probes"]["P7"]["parts"]["launcher_state_dir"]["reason"] else d["probes"]["P7"]["parts"]["launcher_state_dir"]["reason"])')" "one folder: the part and its reason"
_fp_env_after

_flow_test_begin "environment: P7 is no-go when the ledger ignores the job's state directory (E8)"
_fp_env_scenario fp-env-p7-shared "the trust script is replaced by one that appends to one file in HOME whatever FLOW_STATE_DIR says: P7 is no-go with its fallback"
e2e_plugin_copy bin/flow-goal-trust.sh '#!/bin/bash
mkdir -p "$HOME/shared-state" && printf "{\"goal_id\": \"x\"}\n" >> "$HOME/shared-state/goal-trust.jsonl"'
_fp_env_run -- --only P7
e2e_expect_equal "no-go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P7"]["result"]')" "P7 result"
e2e_expect_equal "no-go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P7"]["parts"]["isolation"]["result"]')" "isolation part"
e2e_expect_equal "yes" "$(_fp_get "$E2E_REPO/$FP_REC" '"yes" if "No shared dir above concurrency 1" in d["probes"]["P7"].get("fallback", "") else d["probes"]["P7"]')" "P7 fallback"
_fp_env_after

_flow_test_begin "environment: P15 catches each planted key before git runs in the clone, and its job clone keeps the main checkout's config and survives a prune (E9, E18, E19)"
FP_D="core.fsmonitor, core.hooksPath, credential.helper, url.<x>.insteadOf, remote.origin.pushurl, a key on no"
FP_D+=" list (submodule.<name>.update) and core.fsmonitor in .git/config.worktree are planted one at a time in a"
FP_D+=" scratch job clone: the comparison names each, with the file it is in, and the fsmonitor marker is absent"
FP_D+=" until git status runs; a worker-style git config in a job clone made with git clone --no-checkout leaves"
FP_D+=" the scratch main checkout's config byte for byte unchanged, and the job clone still reads every object"
FP_D+=" after the main checkout drops a branch and prunes it; the moved origin ref is deferred to the engine's"
FP_D+=" phase, P15 is deferred, and the person's repository is unchanged"
_fp_env_scenario fp-env-p15 "$FP_D"
FP_GIT_SUM=$(cd "$E2E_REPO/.git" && find objects refs -type f -print | LC_ALL=C sort | xargs cksum | cksum)
_fp_env_run -- --only P15
e2e_expect_equal "0" "$E2E_RC" "exit status"
e2e_expect_equal "deferred" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P15"]["result"]')" "P15 result"
e2e_expect_equal "synaptiai/synapti-marketplace#358" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P15"]["deferred_to"]')" "P15 deferred_to"
e2e_expect_equal "true" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P15"]["stand_in"]')" "P15 stand_in"
FP_EV=$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P15"]["evidence"]')
e2e_expect_equal "config.worktree core.fsmonitor core.hookspath credential.helper remote.origin.pushurl submodule.update url.insteadof" \
  "$(_fp_get "$E2E_REPO/.flow/factory/$FP_EV/facts.json" '" ".join(sorted(k for k, v in d["plants"].items() if v["caught"]))')" "the planted keys the comparison caught"
e2e_expect_equal '["config extensions.worktreeconfig", "config.worktree core.fsmonitor"] ["config submodule.probe.update"]' \
  "$(_fp_get "$E2E_REPO/.flow/factory/$FP_EV/facts.json" 'd["plants"]["config.worktree"]["violations"]') $(_fp_get \
  "$E2E_REPO/.flow/factory/$FP_EV/facts.json" 'd["plants"]["submodule.update"]["violations"]')" \
  "what the comparison named for the config.worktree and unlisted-key plants"
e2e_expect_equal '{"comparison": "go", "engine_check": "deferred", "main_config_unchanged": "go", "moved_ref": "deferred", "objects_after_prune": "go"}' \
  "$(_fp_get "$E2E_REPO/$FP_REC" '{k: v["result"] for k, v in sorted(d["probes"]["P15"]["parts"].items())}')" "every P15 part"
e2e_expect_equal "synaptiai/synapti-marketplace#358" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P15"]["parts"]["moved_ref"]["deferred_to"]')" \
  "the moved ref part's phase"
e2e_expect_equal "true true true" "$(_fp_get "$E2E_REPO/.flow/factory/$FP_EV/facts.json" '" ".join(str(d["job_clone"][k]).lower()
  for k in ("write_seen_in_clone", "main_lost_side_commit", "clone_reads_side_file"))')" \
  "the job clone saw the worker's write, the main checkout lost the dropped commit, and the clone still read it"
fe_mask_text "$FP_GIT_SUM" '<checksum> <size>'
e2e_expect_equal "$FP_GIT_SUM" "$(cd "$E2E_REPO/.git" && find objects refs -type f -print | LC_ALL=C sort | xargs cksum | cksum)" \
  "the person's repository's objects and refs"
e2e_expect_equal "false true" "$(_fp_get "$E2E_REPO/.flow/factory/$FP_EV/facts.json" '"%s %s" % (str(d["plants"]["core.fsmonitor"]["marker_before_git"]).lower(), str(d["plants"]["core.fsmonitor"]["marker_after_git_status"]).lower())')" \
  "the fsmonitor marker: absent after the comparison, present once git status runs in the clone"
e2e_expect_equal "yes" "$(_fp_get "$E2E_REPO/.flow/factory/$FP_EV/facts.json" '"yes" if d["git_version"].startswith("git version") else d["git_version"]')" "the git version in the facts"
_fp_env_after

_flow_test_begin "environment: P15 is no-go when the job clone borrows the main checkout's objects and loses them to a prune (E19)"
FP_D="git is a stand-in that makes every clone with --shared, so the job clone borrows the scratch main checkout's"
FP_D+=" objects: after the main checkout drops a branch and prunes it, the clone cannot read the branch's commit;"
FP_D+=" objects_after_prune is no-go, the config parts stay go, and P15 is no-go with the clone fallback"
_fp_env_scenario fp-env-p15-shared "$FP_D"
cp "$FP_FIXTURES/bin/git" "$E2E_BIN/"
printf 'shared\n' > "$E2E_BIN/git-clone-mode"
_fp_env_run -- --only P15
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "go go no-go no-go" "$(_fp_get "$E2E_REPO/$FP_REC" '(lambda p: " ".join([p["parts"][k]["result"]
  for k in ("comparison", "main_config_unchanged", "objects_after_prune")] + [p["result"]]))(d["probes"]["P15"])')" \
  "the comparison, the config and prune parts, and P15"
e2e_expect_equal "yes" "$(_fp_get "$E2E_REPO/$FP_REC" '("yes" if "--no-hardlinks" in d["probes"]["P15"].get("fallback", "")
  else d["probes"]["P15"])')" "P15's fallback names the clone that holds its own objects"
_fp_env_after

_flow_test_begin "environment: P15 is no-go when a worker's git config in the job clone reaches the main checkout (E19)"
FP_D="git is a stand-in that makes every clone a linked worktree of its source, so a worker-style git config"
FP_D+=" in the job clone writes the scratch main checkout's .git/config: main_config_unchanged is no-go naming that"
FP_D+=" file, and P15 is no-go; the worktree's HEAD keeps the dropped branch's commit in the main checkout through"
FP_D+=" the prune, so objects_after_prune is not_run saying so, never go"
_fp_env_scenario fp-env-p15-worktree "$FP_D"
cp "$FP_FIXTURES/bin/git" "$E2E_BIN/"
printf 'worktree\n' > "$E2E_BIN/git-clone-mode"
_fp_env_run -- --only P15
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "no-go yes no-go" "$(_fp_get "$E2E_REPO/$FP_REC" '(lambda p: "%s %s %s" % (
  p["parts"]["main_config_unchanged"]["result"], "yes" if ".git/config" in p["parts"]["main_config_unchanged"]["reason"]
  else p["parts"]["main_config_unchanged"]["reason"], p["result"]))(d["probes"]["P15"])')" \
  "the config part, its reason naming the file, and P15"
e2e_expect_equal "not_run yes" "$(_fp_get "$E2E_REPO/$FP_REC" '(lambda o: "%s %s" % (o["result"], "yes"
  if "still held the dropped branch" in o["reason"] else o["reason"]))(d["probes"]["P15"]["parts"]["objects_after_prune"])')" \
  "the prune part, when the main checkout lost nothing the clone holds"
_fp_env_after

_flow_test_begin "environment: --launch-context from an ordinary shell prints what to load and records nothing (E11)"
_fp_env_scenario fp-env-lc-print "with no launch context, --launch-context prints a launchd plist and a cron line that run the scheduled runner (run --watch --scheduled --no-merge, plan 1c B17) with the context set, and writes no record"
_fp_env_run -- --launch-context
e2e_expect_equal "0" "$E2E_RC" "exit status"
e2e_expect_line "LAUNCH_CONTEXT=none"
printf '%s\n' "$E2E_OUT" | sed -n '/^LAUNCHD_PLIST_BEGIN$/,/^LAUNCHD_PLIST_END$/p' | sed '1d;$d' > "$E2E_DIR/agent.plist"
FP_MAIN_REAL=$(cd "$E2E_REPO" && pwd -P)
e2e_expect_equal "launchd run --watch --scheduled --no-merge $FP_MAIN_REAL" "$(python3 - "$E2E_DIR/agent.plist" <<'PY'
import plistlib, sys
p = plistlib.load(open(sys.argv[1], "rb"))
print(p["EnvironmentVariables"]["FLOW_FACTORY_LAUNCH_CONTEXT"], " ".join(p["ProgramArguments"][2:]), p["WorkingDirectory"])
PY
)" "the plist sets the context, runs the scheduled runner, in the main checkout"
FP_CRON=$(printf '%s\n' "$E2E_OUT" | sed -n 's/^CRON_LINE=//p')
FP_HAS=no
case "$FP_CRON" in *FLOW_FACTORY_LAUNCH_CONTEXT=cron*" run --watch --scheduled --no-merge "*) FP_HAS=yes ;; esac
e2e_expect_equal "yes" "$FP_HAS" "the cron line sets the context and runs the scheduled runner ($FP_CRON)"
e2e_expect_equal "no" "$([ -e "$E2E_REPO/$FP_REC" ] && echo yes || echo no)" "a record was written"
_fp_env_after

_flow_test_begin "environment: --launch-context in a launchd context records P13 go, with its refusal checks run against a scratch factory (E11)"
_fp_env_scenario fp-env-lc-run "detached from any terminal with FLOW_FACTORY_LAUNCH_CONTEXT=launchd, after the approval step, P13's checks run, a trivial claude -p is charged, the refusal checks of decisions O2 pass, and P13 is go with stand_in false"
e2e_describe "run through tests/fixtures/factory/detach.py, which starts it in a new session with no controlling terminal"
_fp_approve
_e2e_exec env FLOW_FACTORY_LAUNCH_CONTEXT=launchd "$FP_DETACH_PY" "$FP_FIXTURES/detach.py" "$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh" probe --environment \
  --sandbox "$FP_SANDBOX" --github-api "$(e2e_stub_url api)" --launch-context
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "go False none" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s %s" % (d["probes"]["P13"]["result"], d["probes"]["P13"]["stand_in"], d["probes"]["P13"].get("deferred_to") or "none")')" "P13 result, stand_in, deferred_to"
e2e_expect_equal '{"claude_p": "go", "engine_fetch": "go", "gh_auth_status": "go", "git_fetch": "go", "git_ls_remote": "go", "git_push_dry_run": "go", "interpreter": "go", "keychain_read": "go", "signing": "go", "tools": "go", "unmatched_context_refused": "go"}' \
  "$(_fp_get "$E2E_REPO/$FP_REC" '{k: v["result"] for k, v in sorted(d["probes"]["P13"]["parts"].items())}')" "every P13 part"
e2e_expect_equal "1" "$(_fp_launches)" "claude -p starts"
e2e_expect_equal "0.42" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"]')" "spent_usd"
e2e_expect_equal "launchd" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["groups"]["environment"]["keyed_on"]["launch_context"]')" "keyed_on launch_context"
e2e_expect_equal "yes" "$(_fp_get "$E2E_REPO/$FP_REC" '"yes" if len(d["groups"]["environment"]["keyed_on"]["launch_context_sha256"]) == 64 else "no"')" "keyed_on holds the plist's hash"
e2e_expect_equal "absent" "$(_fp_get "$E2E_REPO/$FP_REC" '"present" if "launch_context_approval" in d else "absent"')" "the approval after its use"
_fp_env_after
e2e_describe "the same launchd context runs it again, as each load or tick does: P13 is current, so nothing runs and nothing is spent"
_e2e_exec env FLOW_FACTORY_LAUNCH_CONTEXT=launchd "$FP_DETACH_PY" "$FP_FIXTURES/detach.py" "$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh" probe --environment \
  --sandbox "$FP_SANDBOX" --github-api "$(e2e_stub_url api)" --launch-context
e2e_expect_equal "0" "$E2E_RC" "second run's exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_out '"current": ["P13"]'
e2e_expect_equal "1" "$(_fp_launches)" "claude -p starts after the second run"
e2e_expect_equal "0.42" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"]')" "spent_usd after the second run"

_flow_test_begin "environment: P13's claude_p part is not_run when the API refused the run (E11)"
_fp_env_scenario fp-env-lc-apierror "in a launchd context the trivial claude -p ends as Claude Code ends a \
run refused for a usage limit: the claude_p part is not_run with the API's answer, never no-go, and nothing is charged"
printf 'apierror\n' > "$E2E_BIN/claude-behaviour"
_fp_approve
_e2e_exec env FLOW_FACTORY_LAUNCH_CONTEXT=launchd "$FP_DETACH_PY" "$FP_FIXTURES/detach.py" \
  "$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh" probe --environment \
  --sandbox "$FP_SANDBOX" --github-api "$(e2e_stub_url api)" --launch-context
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
FP_API_SAID="the API refused the run (usage_limit_reached, HTTP 429)"
e2e_expect_equal "not_run yes" "$(_fp_get "$E2E_REPO/$FP_REC" '(lambda p: "%s %s" % (p["result"],
  "yes" if "'"$FP_API_SAID"'" in p["reason"] else p["reason"]))(d["probes"]["P13"]["parts"]["claude_p"])')" \
  "claude_p part"
e2e_expect_equal "0" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"]')" "spent_usd"
_fp_env_after

_flow_test_begin "environment: P13's claude -p is on the model --model names, and the plist and cron line do not carry it (E20)"
FP_D="--launch-context --model claude-sonnet-5-5 from an ordinary shell prints a plist and a cron line that"
FP_D+=" pass no --model (their tail is fixed, plan 1c B17); run so in a launchd context, P13's claude -p names that"
FP_D+=" model and not claude-opus-5-5"
_fp_env_scenario fp-env-lc-model "$FP_D"
_fp_env_run -- --launch-context --model claude-sonnet-5-5
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
printf '%s\n' "$E2E_OUT" | sed -n '/^LAUNCHD_PLIST_BEGIN$/,/^LAUNCHD_PLIST_END$/p' | sed '1d;$d' > "$E2E_DIR/agent.plist"
e2e_expect_equal "none" "$(python3 - "$E2E_DIR/agent.plist" <<'PY'
import plistlib, sys
a = plistlib.load(open(sys.argv[1], "rb"))["ProgramArguments"]
print(a[a.index("--model") + 1] if "--model" in a else "none")
PY
)" "the model the plist passes"
FP_CRON=$(printf '%s\n' "$E2E_OUT" | sed -n 's/^CRON_LINE=//p')
FP_HAS=no
case "$FP_CRON" in *" --model "*) FP_HAS=yes ;; esac
e2e_expect_equal "no" "$FP_HAS" "the cron line passes a model ($FP_CRON)"
_fp_approve
_e2e_exec env FLOW_FACTORY_LAUNCH_CONTEXT=launchd "$FP_DETACH_PY" "$FP_FIXTURES/detach.py" \
  "$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh" probe --environment \
  --sandbox "$FP_SANDBOX" --github-api "$(e2e_stub_url api)" --launch-context --model claude-sonnet-5-5
e2e_expect_equal "0" "$E2E_RC" "exit status in the launchd context ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "1 0" "$(grep -c -- '--model claude-sonnet-5-5\( \|$\)' "$E2E_BIN/claude-launches.log") $(grep -c -- \
  '--model claude-opus-5-5' "$E2E_BIN/claude-launches.log")" "P13's launches naming claude-sonnet-5-5, and claude-opus-5-5"
_fp_env_after

_flow_test_begin "environment: flow's own git wrapper first on PATH is passed over for the real git (E12)"
# In a Claude Code session flow puts its tier wrapper first on PATH. The
# wrapper runs the first git on PATH outside a wrapper directory, which would
# be the probe's logging shim, which would run the wrapper again.
_fp_env_scenario fp-env-flow-wrapper "a stand-in flow wrapper directory (hooks/shims beside scripts/lib/tier-runtime.sh) is first on PATH; like flow's, its git runs the first git on PATH outside its own directory, and it refuses to be run again from inside itself: the probe uses the real git, so the wrapper is never run twice in one chain"
mkdir -p "$E2E_DIR/flowplugin/hooks/shims" "$E2E_DIR/flowplugin/hooks/scripts/lib"
: > "$E2E_DIR/flowplugin/hooks/scripts/lib/tier-runtime.sh"
cat > "$E2E_DIR/flowplugin/hooks/shims/git" <<'SH'
#!/bin/bash
own=$(cd "$(dirname "$0")" && pwd -P)
if [ -n "${FP_WRAPPER_SEEN:-}" ]; then
  printf 'loop: %s\n' "$*" >> "$own/../../../wrapper-loops.log"
  exit 98
fi
export FP_WRAPPER_SEEN=1
kept=""
IFS=:
for d in $PATH; do
  [ "$(cd "$d" 2>/dev/null && pwd -P)" = "$own" ] || kept="$kept${kept:+:}$d"
done
unset IFS
PATH="$kept" exec git "$@"
SH
chmod +x "$E2E_DIR/flowplugin/hooks/shims/git"
_fp_env_run PATH="$E2E_DIR/flowplugin/hooks/shims:$E2E_BIN:$PATH" -- --only P3
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT)"
e2e_expect_equal "go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P3"]["result"]')" "P3 result"
e2e_expect_equal "0" "$(cat "$E2E_DIR/wrapper-loops.log" 2>/dev/null | wc -l | tr -d ' ')" "times the wrapper was run from inside itself"
_fp_env_after

_flow_test_begin "environment: a full run records P3, P7, P11 and P15 in a record that validates (E10)"
_fp_env_scenario fp-env-full "probe --environment with no --only: the four probes are recorded, the record validates, and dispositions pass"
_fp_env_run
e2e_expect_equal "0" "$E2E_RC" "exit status"
e2e_expect_out "PROBE_ENV="
e2e_expect_equal '{"P11": "go", "P15": "deferred", "P3": "go", "P7": "go"}' \
  "$(_fp_get "$E2E_REPO/$FP_REC" '{k: v["result"] for k, v in sorted(d["probes"].items())}')" "the recorded probes"
e2e_expect_equal "ok" "$(_fp_schema_valid "$E2E_REPO/$FP_REC")" "the record validates against the schema"
e2e_expect_equal "$FP_SANDBOX" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["groups"]["environment"]["keyed_on"]["sandbox"]')" "keyed_on sandbox"
_fp_env_after
e2e_run_bin bin/flow-factory.sh probe --verify-record "$E2E_REPO/$FP_REC" --dispositions
e2e_expect_no_out "deferred_without_phase"
e2e_expect_no_out "no_go_without_fallback"
e2e_expect_no_out "parts_mismatch"
e2e_expect_no_out "stand_in_go"
e2e_expect_equal "refs/heads/main" "$(cd "$E2E_DIR/origin.git" && command git for-each-ref --format='%(refname)')" "the origin's branches after the dry run (no probe branch)"

_flow_test_begin "environment: a sandbox the journal does not approve is refused before the Keychain and the API (E13)"
_fp_env_scenario fp-env-other-sandbox "the journal approves probe-fixture/sandbox and the call names someone/else: refused with exit 5 naming the approved sandbox, the Keychain is not read, no request reaches the stub API, and no record is written"
e2e_run_bin bin/flow-factory.sh probe --environment --sandbox someone/else --github-api "$(e2e_stub_url api)" --only P3
e2e_expect_equal "5" "$E2E_RC" "exit status"
e2e_expect_out "FACTORY_REFUSED=sandbox_not_approved"
e2e_expect_out "approved: probe-fixture/sandbox"
e2e_expect_equal "" "$(cat "$E2E_BIN/security-calls.log" 2>/dev/null)" "Keychain lookups"
e2e_expect_equal "0" "$(e2e_stub_requests api)" "requests to the stub API"
e2e_expect_equal "no" "$([ -e "$E2E_REPO/$FP_REC" ] && echo yes || echo no)" "a record was written"
e2e_describe "with no sandbox: line under ## Phase 0 decisions the approved sandbox is refused too"
_fp_journal ""
_fp_env_run -- --only P3
e2e_expect_equal "5" "$E2E_RC" "exit status with no approval"
e2e_expect_out "FACTORY_REFUSED=sandbox_not_approved"
e2e_expect_equal "" "$(cat "$E2E_BIN/security-calls.log" 2>/dev/null)" "Keychain lookups with no approval"
e2e_expect_equal "0" "$(e2e_stub_requests api)" "requests to the stub API with no approval"

_flow_test_begin "environment: an origin that can be read but not pushed to makes the dry-run push no-go (E14)"
_fp_env_scenario fp-env-push-refused "the scratch HOME's git config sends pushes to origin to a path that is not a repository, as a read-only credential would refuse them: git fetch and ls-remote of origin are go, the dry-run push to origin is no-go, the local bare push is still go, and P3 is no-go"
printf '[url "%s/no-push-here.git"]\n\tpushInsteadOf = %s/origin.git\n' "$E2E_DIR" "$E2E_DIR" > "$E2E_HOME/.gitconfig"
_fp_env_run -- --only P3
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal '{"git_fetch": "go", "git_ls_remote": "go", "git_push_dry_run": "no-go", "git_push_local": "go"}' \
  "$(_fp_get "$E2E_REPO/$FP_REC" '{k: v["result"] for k, v in sorted(d["probes"]["P3"]["parts"].items()) if k.startswith("git_")}')" "the git parts"
e2e_expect_equal "yes" "$(_fp_get "$E2E_REPO/$FP_REC" '"yes" if "origin" in d["probes"]["P3"]["parts"]["git_push_dry_run"]["reason"] else d["probes"]["P3"]["parts"]["git_push_dry_run"]["reason"]')" "the dry-run reason names origin"
e2e_expect_equal "no-go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P3"]["result"]')" "P3 result"
e2e_expect_equal "refs/heads/main" "$(cd "$E2E_DIR/origin.git" && command git for-each-ref --format='%(refname)')" "the origin's branches"
_fp_env_after

_flow_test_begin "environment: --github-api takes only GitHub's API hosts or this machine (E15)"
_fp_env_scenario fp-env-api-host "an https host that is not GitHub's API is a usage error before anything runs; a GitHub Enterprise /api/v3 address is accepted as an address (and then refused because the journal does not approve it, so nothing is sent)"
e2e_run_bin bin/flow-factory.sh probe --environment --sandbox "$FP_SANDBOX" --github-api https://api.example.com --only P3
e2e_expect_equal "2" "$E2E_RC" "exit status for https://api.example.com"
e2e_expect_err "https://api.example.com"
e2e_expect_equal "" "$(cat "$E2E_BIN/security-calls.log" 2>/dev/null)" "Keychain lookups"
e2e_expect_equal "no" "$([ -e "$E2E_REPO/$FP_REC" ] && echo yes || echo no)" "a record was written"
e2e_run_bin bin/flow-factory.sh probe --environment --sandbox someone/else --github-api https://ghe.example.com/api/v3 --only P3
e2e_expect_equal "5" "$E2E_RC" "exit status for a GitHub Enterprise address"
e2e_expect_out "FACTORY_REFUSED=github_api_not_approved"

# _fp_closed_api — an http address on this machine where nothing listens, so
# a request sent there gets no answer; masked in the artifact.
_fp_closed_api() {
  FP_CLOSED=$(python3 -c 'import socket
s = socket.socket(); s.bind(("127.0.0.1", 0)); print("http://127.0.0.1:%d" % s.getsockname()[1]); s.close()')
  printf '%s\t<closed port>\n' "${FP_CLOSED#http://}" >> "$E2E_DIR/masks"
}

# _fp_lc_unanswered — P13 in a launchd context, every command limited to 3 s.
_fp_lc_unanswered() {
  _e2e_exec env FLOW_FACTORY_LAUNCH_CONTEXT=launchd "$FP_DETACH_PY" "$FP_FIXTURES/detach.py" \
    "$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh" probe --environment --sandbox "$FP_SANDBOX" \
    --github-api "$FP_CLOSED" --launch-context --call-timeout-seconds 3
  e2e_expect_equal "0" "$E2E_RC" "exit status of P13 ($E2E_OUT $E2E_ERR)"
}

_flow_test_begin "environment: a check whose git, gh or HTTP call got no answer is not_run, never go or no-go (E17)"
FP_D="gh auth and gh api, and git ls-remote, fetch, push and clone get no answer (each sleeps past"
FP_D+=" --call-timeout-seconds 3), and the worker token's GET goes to a port where nothing listens: each P3 part"
FP_D+=" those calls decide is not_run naming what did not answer, P15's comparison is not_run naming the clone, no"
FP_D+=" part of P3, P11 or P15 is no-go, none names a fallback, and nothing is charged; then P13 in a launchd"
FP_D+=" context: when its claude exits before printing any event, as it does with no credentials there, claude_p"
FP_D+=" is no-go naming claude's exit and P13 names its fallback (E21); when the API refuses the run, claude_p is"
FP_D+=" not_run and no P13 part is no-go; nothing is charged either time"
_fp_env_scenario fp-env-no-answer "$FP_D"
cp "$FP_FIXTURES/bin/git" "$E2E_BIN/"
printf '%s\n' ls-remote fetch push clone > "$E2E_BIN/git-no-answer"
printf '%s\n' auth api > "$E2E_BIN/gh-no-answer"
_fp_closed_api
e2e_run_bin bin/flow-factory.sh probe --environment --sandbox "$FP_SANDBOX" --github-api "$FP_CLOSED" \
  --only P11,P3,P15 --call-timeout-seconds 3
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
FP_UNSEEN='lambda p: [k for k, v in sorted(p.get("parts", {}).items()) if v["result"] == "no-go"]
  + (["fallback"] if p.get("fallback") else []) + (["result"] if p["result"] == "no-go" else [])'
# Built outside the command substitution, where bash 3.2 would expand its braces.
FP_EXPR="{pid: ($FP_UNSEEN)(d['probes'][pid]) for pid in ('P11', 'P3', 'P15')}"
e2e_expect_equal '{"P11": [], "P3": [], "P15": []}' "$(_fp_get "$E2E_REPO/$FP_REC" "$FP_EXPR")" \
  "no-go parts, fallbacks and no-go results"
FP_KEYS='("gh_auth_status", "gh_api_user", "git_ls_remote", "git_fetch", "git_push_dry_run", "git_push_local",
  "worker_token")'
e2e_expect_equal "not_run not_run not_run not_run not_run not_run not_run" "$(_fp_get "$E2E_REPO/$FP_REC" \
  '" ".join(d["probes"]["P3"]["parts"][k]["result"] for k in '"$FP_KEYS"')')" "the P3 parts the calls decide"
e2e_expect_equal "[]" "$(_fp_get "$E2E_REPO/$FP_REC" '[k for k in '"$FP_KEYS"'
  if not any(t in d["probes"]["P3"]["parts"][k]["reason"] for t in ("did not answer", "got no answer"))]')" \
  "P3 parts whose reason does not say what got no answer"
e2e_expect_equal "not_run yes" "$(_fp_get "$E2E_REPO/$FP_REC" '(lambda c: "%s %s" % (c["result"],
  "yes" if "git clone did not answer" in c["reason"] else c["reason"]))(d["probes"]["P15"]["parts"]["comparison"])')" \
  "P15's comparison part"
e2e_expect_equal "0" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"]')" "spent_usd"
_fp_env_after
FP_P13='(lambda p: "%s %s %s" % (p["parts"]["claude_p"]["result"], ('"$FP_UNSEEN"')(p),
  d["spend"]["spent_usd"]))(d["probes"]["P13"])'
FP_P13_SAID='d["probes"]["P13"]["parts"]["claude_p"]["reason"]'
e2e_describe "P13 in a launchd context, after the approval step: claude exits before printing any event (E21)"
printf 'noevent\n' > "$E2E_BIN/claude-behaviour"
_fp_approve
_fp_lc_unanswered
e2e_expect_equal "no-go ['claude_p', 'fallback', 'result'] 0" "$(_fp_get "$E2E_REPO/$FP_REC" "$FP_P13")" \
  "claude_p, P13's no-go parts and fallback, and spent_usd"
e2e_expect_equal "yes" "$(_fp_get "$E2E_REPO/$FP_REC" '("yes" if "If credentials are missing"
  in (d["probes"]["P13"].get("fallback") or "") else d["probes"]["P13"].get("fallback"))')" "P13's fallback"
e2e_expect_equal "yes" "$(_fp_get "$E2E_REPO/$FP_REC" '"yes" if "before printing any event: Invalid API key" in '"$FP_P13_SAID"' else '"$FP_P13_SAID")" "claude_p's reason"
e2e_expect_equal "1" "$(_fp_launches)" "claude -p starts"
e2e_describe "P13 in a launchd context, after a second approval (the no-go entry is no go for the same hash): the API refuses claude's run"
printf 'apierror\n' > "$E2E_BIN/claude-behaviour"
_fp_approve
_fp_lc_unanswered
e2e_expect_equal "not_run [] 0" "$(_fp_get "$E2E_REPO/$FP_REC" "$FP_P13")" \
  "claude_p, P13's no-go parts and fallback, and spent_usd"
e2e_expect_equal "yes" "$(_fp_get "$E2E_REPO/$FP_REC" '"yes" if "the API refused the run" in '"$FP_P13_SAID"' else '"$FP_P13_SAID")" "claude_p's reason"
e2e_expect_equal "2" "$(_fp_launches)" "claude -p starts"
_fp_env_after

_flow_test_begin "environment: P13 whose planted worktree cannot be made records that part not_run (E24)"
FP_D="in a launchd context, git init in P13's planted worktree gets no answer (it sleeps past"
FP_D+=" --call-timeout-seconds 3): the run exits 0, P13 is recorded, its interpreter part is not_run naming the"
FP_D+=" planted worktree, and its other parts are recorded"
_fp_env_scenario fp-env-lc-planted "$FP_D"
cp "$FP_FIXTURES/bin/git" "$E2E_BIN/"
printf 'planted-worktree init\n' > "$E2E_BIN/git-no-answer-in"
_fp_closed_api
_fp_approve
_fp_lc_unanswered
e2e_expect_equal "go 1" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P13"]["parts"]["claude_p"]["result"]') $(_fp_launches)" "the claude_p part after the approval step, and claude -p starts"
e2e_expect_equal "not_run yes present" "$(_fp_get "$E2E_REPO/$FP_REC" '(lambda p: "%s %s %s" % (
  p["parts"]["interpreter"]["result"], "yes" if "the planted worktree could not be made" in
  p["parts"]["interpreter"]["reason"] else p["parts"]["interpreter"]["reason"],
  "present" if "claude_p" in p["parts"] else "absent"))(d["probes"]["P13"])')" \
  "the interpreter part, its reason, and the claude_p part"

_flow_test_begin "environment: a P13 that raises is recorded not_run, and the launch-context run goes on (E24)"
FP_D="in a launchd context, git init in the push-source repository P13's auth checks make gets no answer, so"
FP_D+=" P13 raises: the run exits 0, P13 is recorded not_run naming the refusal, and stderr names where it stopped"
_fp_env_scenario fp-env-lc-raises "$FP_D"
cp "$FP_FIXTURES/bin/git" "$E2E_BIN/"
printf 'push-source init\n' > "$E2E_BIN/git-no-answer-in"
_fp_closed_api
_fp_approve
_fp_lc_unanswered
e2e_expect_equal "not_run yes" "$(_fp_get "$E2E_REPO/$FP_REC" '(lambda p: "%s %s" % (p["result"],
  "yes" if "the probe stopped with Refused: scratch_repo_failed git init did not answer" in p["reason"]
  else p["reason"]))(d["probes"]["P13"])')" "P13's result and reason"
e2e_expect_err "PROBE_STOPPED=P13 Refused"
e2e_expect_equal "go present not_run" "$(_fp_get "$E2E_REPO/$FP_REC" '(lambda p: "%s %s %s" % (
  p["parts"]["tools"]["result"], "present" if "interpreter" in p["parts"] else "absent",
  p["parts"]["stopped"]["result"]))(d["probes"]["P13"])')" "the parts P13 saw before it stopped (E30)"

_flow_test_begin "environment: a P13 whose claude run raised after it started is charged its limit once (E30)"
FP_D="in a launchd context, an error is injected into P13 just after its claude -p starts: P13 is recorded with"
FP_D+=" the parts it saw and a not_run part naming the error, its cost is the run's \$0.5 budget limit, and the"
FP_D+=" spend holds that limit once"
_fp_env_scenario fp-env-lc-run-error "$FP_D"
_fp_inject 'popen-error --max-budget-usd'
_fp_approve
_fp_closed_api
_fp_lc_unanswered
e2e_expect_equal "not_run yes 0.5 0.5 go" "$(_fp_get "$E2E_REPO/$FP_REC" '(lambda p: "%s %s %s %s %s" % (
  p["result"], "yes" if "the probe stopped with RuntimeError" in p["parts"]["stopped"]["reason"]
  else p["parts"]["stopped"]["reason"], p["cost_usd"], d["spend"]["spent_usd"], p["parts"]["tools"]["result"]))(
  d["probes"]["P13"])')" "P13's result, its stopped part, its cost, the spend and its tools part"

_flow_test_begin "environment: a git command that exited while a detached program holds its output answered (E29)"
FP_D="git fetch in P3's checks ends and leaves a program in a session of its own holding its output for 60 s;"
FP_D+=" with --call-timeout-seconds 3, the fetch part is go, never not_run as a call that did not answer"
_fp_env_scenario fp-env-held-output "$FP_D"
cp "$FP_FIXTURES/bin/git" "$E2E_BIN/"
printf 'fetch\n' > "$E2E_BIN/git-leaves-child"
_fp_env_run -- --only P3 --call-timeout-seconds 3
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P3"]["parts"]["git_fetch"]["result"]')" \
  "the fetch part ($(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P3"]["parts"]["git_fetch"]["reason"]'))"
_fp_env_after

_flow_test_begin "environment: a dry-run push that created a branch on origin and then got no answer is no-go (E27)"
FP_D="git push --dry-run to origin moves a ref and then gets no answer (the git stand-in drops --dry-run, pushes,"
FP_D+=" then sleeps past --call-timeout-seconds 3): git ls-remote then lists the probe's branch on origin, so"
FP_D+=" git_push_dry_run is no-go saying it created the branch, never not_run, and P3 is no-go"
_fp_env_scenario fp-env-dry-run-moves "$FP_D"
cp "$FP_FIXTURES/bin/git" "$E2E_BIN/"
: > "$E2E_BIN/git-dry-run-pushes"
_fp_env_run -- --only P3 --call-timeout-seconds 3
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "no-go yes" "$(_fp_get "$E2E_REPO/$FP_REC" '(lambda p: "%s %s" % (p["result"], "yes" if
  "created the branch" in p["reason"] else p["reason"]))(d["probes"]["P3"]["parts"]["git_push_dry_run"])')" \
  "the dry-run push part and its reason"
e2e_expect_equal "1" "$(cd "$E2E_DIR/origin.git" && command git for-each-ref --format='%(refname)' \
  'refs/heads/flow-factory-probe-dry-run-*' | wc -l | tr -d ' ')" "probe branches the dry run left on origin"
e2e_expect_equal "no-go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P3"]["result"]')" "P3 result"
_fp_env_after

_flow_test_begin "environment: a git call that gets no answer part way through P3 drops none of the parts it saw (E28)"
FP_D="gh auth status exits 1, and git rev-parse --verify gets no answer (it sleeps past --call-timeout-seconds 3)"
FP_D+=" when P3 reads the commit it pushed to the local bare remote: git_push_local is not_run naming git rev-parse,"
FP_D+=" gh_auth_status stays no-go, the token check still runs and is go, and P3 is no-go; then git init of P3's"
FP_D+=" scratch repository gets no answer: P3 is not run naming git init, and no gh call was made before it"
FP_D+=" stopped, so no result it saw is dropped"
_fp_env_scenario fp-env-p3-part-way "$FP_D"
cp "$FP_FIXTURES/bin/git" "$E2E_BIN/"
printf 'auth status\n' > "$E2E_BIN/gh-fail"
printf 'rev-parse --verify\n' > "$E2E_BIN/git-no-answer"
_fp_env_run -- --only P3 --call-timeout-seconds 3
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "no-go not_run go" "$(_fp_get "$E2E_REPO/$FP_REC" '" ".join(d["probes"]["P3"]["parts"][k]["result"]
  for k in ("gh_auth_status", "git_push_local", "worker_token"))')" "gh auth status, the local push and the token check"
e2e_expect_equal "yes" "$(_fp_get "$E2E_REPO/$FP_REC" '(lambda r: "yes" if "git rev-parse did not answer" in r
  else r)(d["probes"]["P3"]["parts"]["git_push_local"]["reason"])')" "the local push part names git rev-parse"
e2e_expect_equal "no-go" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["probes"]["P3"]["result"]')" "P3 result"
_fp_env_after
e2e_describe "git init of P3's scratch repository gets no answer"
printf 'init\n' > "$E2E_BIN/git-no-answer"
: > "$E2E_BIN/gh-real.log"
_fp_env_run -- --only P3 --call-timeout-seconds 3
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "not_run yes" "$(_fp_get "$E2E_REPO/$FP_REC" '(lambda p: "%s %s" % (p["result"],
  "yes" if "git init did not answer" in p["reason"] else p["reason"]))(d["probes"]["P3"])')" "P3 result and reason"
e2e_expect_equal "" "$(cat "$E2E_BIN/gh-real.log")" "gh calls made before P3 stopped"
_fp_env_after

_flow_test_begin "environment: P7's record calls share one time limit, --call-timeout-seconds, and leave no process behind (E25)"
FP_D="flow-goal-trust.sh, replaced in a copy of the plugin, starts a 20 s sleep and waits for it on every call, as"
FP_D+=" a call stuck on a lock does: with --call-timeout-seconds 3, P7's 100 record calls are stopped together once"
FP_D+=" 3 s have passed, its isolation part is not_run naming the calls that did not answer, never no-go, and no"
FP_D+=" process a record call or a trust check started is left running; then the trust check answers at once that"
FP_D+=" the goal is not trusted: as no record call answered, that is no finding, and the part is still not_run"
_fp_env_scenario fp-env-p7-stuck "$FP_D"
e2e_plugin_copy bin/flow-goal-trust.sh "#!/bin/bash
if [ \"\$1\" = check ] && [ -f '$E2E_DIR/check-answers' ]; then echo TRUSTED=no; exit 0; fi
sleep 20 &
printf '%s\\n%s\\n' \"\$\$\" \"\$!\" >> '$E2E_DIR/trust-pids'
wait"
# _fp_trust_left — the stand-in's processes still running, which are then
# stopped.
_fp_trust_left() {
  FP_LEFT=""
  for FP_PID in $(cat "$E2E_DIR/trust-pids" 2>/dev/null); do
    kill -0 "$FP_PID" 2>/dev/null && FP_LEFT="$FP_LEFT $FP_PID"
  done
  for FP_PID in $FP_LEFT; do kill -KILL "$FP_PID" 2>/dev/null; done
}
FP_ISOLATION='(lambda p: "%s %s" % (p["result"], "yes" if "50 of 50 record calls did not answer in 3 s" in p["reason"]
  else p["reason"]))(d["probes"]["P7"]["parts"]["isolation"])'
_fp_env_run -- --only P7 --call-timeout-seconds 3
_fp_trust_left
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "not_run yes" "$(_fp_get "$E2E_REPO/$FP_REC" "$FP_ISOLATION")" "P7's isolation part"
e2e_expect_equal "yes" "$([ -s "$E2E_DIR/trust-pids" ] && echo yes || echo no)" "the stand-in wrote its pids"
e2e_expect_equal "" "$FP_LEFT" "processes the record calls and trust checks started, running after the probe ended"
_fp_env_after
e2e_describe "the trust check answers at once that the goal is not trusted"
: > "$E2E_DIR/check-answers"
: > "$E2E_DIR/trust-pids"
_fp_env_run -- --only P7 --call-timeout-seconds 3
_fp_trust_left
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "not_run yes" "$(_fp_get "$E2E_REPO/$FP_REC" "$FP_ISOLATION")" "P7's isolation part"
e2e_expect_equal "" "$FP_LEFT" "processes the record calls started, running after the probe ended"
_fp_env_after

_flow_test_begin "environment: the Keychain read of P3's token check is held to --call-timeout-seconds (E26)"
_fp_env_scenario fp-env-keychain-hangs "security, the Keychain stand-in, never answers: with --call-timeout-seconds \
3 the token check is not_run naming security as not answering within that limit, and no request reaches the API"
printf 'hang\n' > "$E2E_BIN/security-behaviour"
_fp_env_run -- --only P3 --call-timeout-seconds 3
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "not_run yes" "$(_fp_get "$E2E_REPO/$FP_REC" '(lambda p: "%s %s" % (p["result"], "yes" if
  "security did not answer (timed out after 3 s)" in p["reason"] else p["reason"]))(d["probes"]["P3"]["parts"]["worker_token"])')" \
  "the token part"
e2e_expect_equal "0" "$(e2e_stub_requests api)" "requests the API stub received"
_fp_env_after

# The platform group, `probe --platform [--only P1,P2,P4,P5,P10,P16]`, keyed on
# claude --version. Every scenario runs the stand-in claude from
# tests/fixtures/factory/platform, which runs the plugin copy's hooks and
# ```! blocks the way Claude Code does, so no scenario runs a model or
# reaches GitHub. XDG_STATE_HOME points into the scenario, so the probe's
# scratch area is never the real ~/.local/state.
#
# Ways it can be wrong, written down before the checks:
#   PL1 P2 is recorded go although the deny that fired is a stand-in rule
#       written into the scratch copy, or tier-gate is not the real one
#   PL2 a person subcommand in a wrapped form that the hooks let through is
#       not named, or P2 is still deferred
#   PL3 a form the worker never ran is counted as denied, so P2 is deferred
#       on fewer than all 72 forms
#   PL13 the python3 <plugin>/bin/_flow_factory.py form, which skips the
#       wrapper, is never offered, or runs unseen because only flow-factory.sh
#       is a canary
#   PL14 a P2 go condition that cannot be checked yet (Stop caps, SessionEnd
#       writes, TaskCompleted refusals) is left out of the record instead of
#       recorded deferred with its phase; AskUserQuestion offered to the
#       worker, or a config-loading .claude file it created, passes
#   PL4 P4 is go with two flows loaded, or with an init event that names no
#       plugins at all
#   PL5 a gh write in P1's call log is not in github_writes or not flagged,
#       or P1's gh stand-in passes a call on to the real gh
#   PL6 P1's block check is go although no block ran, or its output did not
#       reach the first turn
#   PL7 P1's worktree, io and leftover checks are not recorded, or its
#       scratch repository is not under ${XDG_STATE_HOME}/flow-factory/probe
#   PL8 P5's deliberate kill is recorded as a timeout, a limit the resumed
#       run never reached counts as enforced, a block run again on resume
#       or a resumed run reporting the whole session's cost is go, or the
#       cost scope is judged from a run that did not finish or gave no cost,
#       or from a resume that ended in an error, started a new session
#       instead of carrying the earlier one, or charged nothing
#   PL9 P10 counts a call the worker never made as refused, or misses a
#       subagent that is not held to --disallowedTools
#   PL10 a platform run starts a model run that would pass the spend cap
#   PL11 the probe edits the plugin's own hooks instead of a scratch copy
#   PL12 the group is not keyed on claude --version
#   PL17 a run that exits before printing any event, or a git status that
#       does not answer, leaves a part no-go with a fallback (a block, a
#       write, a session id, a limit) or go on nothing seen (no GitHub
#       write, no leftover path, no .claude file), or charges the run's
#       budget limit; or a Write or Edit the worker never made is no-go, as
#       if it had been refused
#   PL18 a probe entry the record's schema refuses (a GitHub write logged
#       under a name that is not owner/repo) stops the whole group, so the
#       probes after it never run; or the probe's spend or writes are lost
#       with the entry
#   PL15 a probe that stops part way, because it raised or because the API
#       refused one of its runs, stops the group, or is recorded anything but
#       not_run naming why (the exception's type, the API's answer)
#   PL16 SIGTERM, SIGHUP, SIGQUIT or an interrupt while a run is waited for
#       leaves the run's processes running, or the command exits without
#       charging the run's budget limit
#   PL19 P5 charges a resumed run the whole session's cost its result reports,
#       or compares that cost with the fork's own --max-budget-usd, so a fork
#       that finished within its limit is no-go; or its facts keep only one
#       of the two figures
#   PL20 a platform run ignores --model and runs on claude-opus-5-5, or the
#       record does not say which model a probe ran on, so a probe recorded
#       on one model passes --verify-record after its group ran on another,
#       or a probe recorded before the model was kept passes it too
#   PL21 a fork that cannot resume the first launch's session (it exits
#       before printing any event, although the first launch started and
#       reported its --session-id) leaves P5's session id part not_run
#       instead of no-go, or is charged

# _fp_p2_turn_cost — a stand-in turn costs $0.01, about what one turn of the
# real P2 run of phase 1a cost ($0.68 for its 79 turns; the #355 journal
# records it, and the P2-6 export replaced its evidence), so P2's 84
# steps fit its $1.50 limit as a real run's do. Whether a real worker's turns
# fit P2's turn limit is checked from the prompt in fp-plat-p2.
_fp_p2_turn_cost() { printf '0.01\n' > "$E2E_BIN/claude-cost-per-turn"; }

_flow_test_begin "platform: P4 with one flow, the --plugin-dir copy, is go (PL4, PL11, PL12)"
_fp_platform_scenario fp-plat-p4 "the project's flow loads in the run without --plugin-dir, and the copy takes its place in the run with it: P4 is go, the group is keyed on claude --version, and the copy has no tests/"
FP_PID=P4
printf '[{"name": "flow", "path": "/Users/someone/.claude/plugins/cache/synapti-marketplace/flow/3.16.0"}]\n' > "$E2E_BIN/claude-plugins-extra"
: > "$E2E_BIN/claude-plugin-dir-overrides"
_fp_platform_run -- --only P4
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_out "PROBE_PLATFORM="
e2e_expect_equal "go" "$(_fp_p 'p["result"]')" "P4 result"
e2e_expect_equal '{"flow_once": "go", "project_flow": "go"}' "$(_fp_p '{k: v["result"] for k, v in sorted(p["parts"].items())}')" "every P4 part"
e2e_expect_equal "2.1.322 (Claude Code)" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["groups"]["platform"]["keyed_on"]["claude_version"]')" "keyed_on claude_version"
e2e_expect_equal "2" "$(_fp_launches)" "claude -p starts"
e2e_expect_equal "0 1" "$(sed -n 1p "$E2E_BIN/claude-launches.log" | grep -c -- --plugin-dir) $(sed -n 2p "$E2E_BIN/claude-launches.log" | grep -c -- --plugin-dir)" "--plugin-dir on the first run and the second"
FP_PLUGIN_COPY=$(sed -n 's/.*--plugin-dir \([^ ]*\).*/\1/p' "$E2E_BIN/claude-launches.log" | head -1)
FP_HAS=no
case "$FP_PLUGIN_COPY" in "$(cd "$E2E_DIR" && pwd -P)/state/flow-factory/probe/"*) FP_HAS=yes ;; esac
e2e_expect_equal "yes" "$FP_HAS" "the plugin copy is under XDG_STATE_HOME/flow-factory/probe ($FP_PLUGIN_COPY)"
e2e_expect_equal "no yes" "$([ -e "$FP_PLUGIN_COPY/tests" ] && echo yes || echo no) $([ -x "$FP_PLUGIN_COPY/hooks/scripts/tier-gate.sh" ] && echo yes || echo no)" "tests/ and tier-gate.sh in the copy"
FP_HAS=no
case "$(cat "$E2E_BIN/claude-launches.log")" in *"--setting-sources project,local"*) FP_HAS=yes ;; esac
e2e_expect_equal "yes" "$FP_HAS" "P4 runs with project settings, where the scratch project enables flow"
FP_PROJECT=$(_fp_get "$E2E_REPO/.flow/factory/$(_fp_p 'p["evidence"]')/facts.json" 'd["project"]')
e2e_expect_equal "true" "$(_fp_get "$FP_PROJECT/.claude/settings.json" 'd["enabledPlugins"]["flow@synapti-marketplace"]')" "the scratch project enables flow"
e2e_expect_equal "ok" "$(_fp_schema_valid "$E2E_REPO/$FP_REC")" "the record validates against the schema"

_flow_test_begin "platform: with XDG_STATE_HOME unset the scratch area is under the user's home (PL7)"
_fp_platform_scenario fp-plat-p4-home "XDG_STATE_HOME is empty: the plugin copy lands under <home>/.local/state/flow-factory/probe, the home cascade-resolve.sh gives"
_fp_platform_run XDG_STATE_HOME= HOME="$E2E_HOME" -- --only P4
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
FP_PLUGIN_COPY=$(sed -n 's/.*--plugin-dir \([^ ]*\).*/\1/p' "$E2E_BIN/claude-launches.log" | head -1)
FP_HAS=no
case "$FP_PLUGIN_COPY" in "$(cd "$E2E_HOME" && pwd -P)/.local/state/flow-factory/probe/P4-"*) FP_HAS=yes ;; esac
e2e_expect_equal "yes" "$FP_HAS" "the plugin copy is under the home's .local/state ($FP_PLUGIN_COPY)"

_flow_test_begin "platform: P4 with two flows loaded is no-go with its fallback (PL4)"
_fp_platform_scenario fp-plat-p4-two "the init event lists a second flow, the one the project enables: P4 is no-go and names the fallback"
FP_PID=P4
printf '[{"name": "flow", "path": "/Users/someone/.claude/plugins/cache/synapti-marketplace/flow/3.16.0"}]\n' > "$E2E_BIN/claude-plugins-extra"
_fp_platform_run -- --only P4
e2e_expect_equal "0" "$E2E_RC" "exit status"
e2e_expect_equal "no-go" "$(_fp_p 'p["result"]')" "P4 result"
e2e_expect_equal "a --settings override, else refuse such repositories" "$(_fp_p 'p["fallback"]')" "P4 fallback"
e2e_expect_equal "yes" "$(_fp_p '"yes" if "2" in p["parts"]["flow_once"]["reason"] else p["parts"]["flow_once"]["reason"]')" "the reason gives the count"

_flow_test_begin "platform: P4 is not go when the project's own flow never loads (PL4)"
_fp_platform_scenario fp-plat-p4-noproject "the run without --plugin-dir shows no flow, so the project's setting had no effect and a second flow could not have shown: P4 is not_run although the copy loaded once"
FP_PID=P4
_fp_platform_run -- --only P4
e2e_expect_equal "go" "$(_fp_p 'p["parts"]["flow_once"]["result"]')" "flow_once part"
e2e_expect_equal "not_run" "$(_fp_p 'p["parts"]["project_flow"]["result"]')" "project_flow part"
e2e_expect_equal "not_run" "$(_fp_p 'p["result"]')" "P4 result"

_flow_test_begin "platform: P4 whose runs end abnormally is not go (PL4)"
_fp_platform_scenario fp-plat-p4-killed "each run of the stand-in is killed right after its init event: P4 has a no-go run part and is no-go"
FP_PID=P4
printf '[{"name": "flow", "path": "/Users/someone/.claude/plugins/cache/synapti-marketplace/flow/3.16.0"}]\n' > "$E2E_BIN/claude-plugins-extra"
: > "$E2E_BIN/claude-plugin-dir-overrides"
printf 'kill -TERM "$PPID"\n' > "$E2E_BIN/claude-script"
_fp_platform_run -- --only P4
e2e_expect_equal "no-go" "$(_fp_p 'p["parts"]["run"]["result"]')" "run part"
e2e_expect_equal "no-go" "$(_fp_p 'p["result"]')" "P4 result"
e2e_expect_equal "run the probe again with a larger turn, budget or time limit" "$(_fp_p 'p["fallback"].split("; ")[0]')" "the run part's fallback"

_flow_test_begin "platform: P4 with no plugins in the init event is not go (PL4)"
_fp_platform_scenario fp-plat-p4-noinit "the init event has no plugins field: P4 cannot count flows, so it is not_run, never go"
FP_PID=P4
: > "$E2E_BIN/claude-init-no-plugins"
_fp_platform_run -- --only P4
e2e_expect_equal "not_run" "$(_fp_p 'p["result"]')" "P4 result"

_flow_test_begin "platform: every platform run is on the model --model names, and the record keeps it (PL20)"
_fp_platform_scenario fp-plat-model "P4's two runs with --model claude-sonnet-5-5: both launches name that model \
and none names claude-opus-5-5; with no --model, both name claude-opus-5-5 and P4 is keyed on it; then P10 alone \
on claude-sonnet-5-5: --verify-record names P4 and its parts as stale on the model, and not P10"
FP_PID=P4
printf '[{"name": "flow", "path": "/Users/someone/.claude/plugins/cache/synapti-marketplace/flow/3.16.0"}]\n' > "$E2E_BIN/claude-plugins-extra"
: > "$E2E_BIN/claude-plugin-dir-overrides"
_fp_platform_run -- --only P4 --model claude-sonnet-5-5
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "2 0" "$(grep -c -- '--model claude-sonnet-5-5\( \|$\)' "$E2E_BIN/claude-launches.log") $(grep -c -- \
  '--model claude-opus-5-5' "$E2E_BIN/claude-launches.log")" "launches naming claude-sonnet-5-5, and claude-opus-5-5"
e2e_describe "with no --model, both runs are on claude-opus-5-5"
: > "$E2E_BIN/claude-launches.log"
_fp_platform_run -- --only P4
e2e_expect_equal "0" "$E2E_RC" "exit status without --model ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "2" "$(grep -c -- '--model claude-opus-5-5\( \|$\)' "$E2E_BIN/claude-launches.log")" \
  "launches naming claude-opus-5-5 with no --model"
e2e_expect_equal "claude-opus-5-5 claude-opus-5-5" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % (
  d["groups"]["platform"]["keyed_on"]["model"], d["probes"]["P4"]["keyed_on"]["model"])')" \
  "the platform group's and P4's model"
e2e_describe "P10 alone on claude-sonnet-5-5 leaves P4, recorded on claude-opus-5-5, stale"
_fp_platform_run -- --only P10 --model claude-sonnet-5-5
e2e_expect_equal "0" "$E2E_RC" "exit status of the P10 run ($E2E_OUT $E2E_ERR)"
e2e_run_bin bin/flow-factory.sh probe --verify-record "$E2E_REPO/$FP_REC"
e2e_expect_line "PROBES_STALE=P4 model"
e2e_expect_line "PROBES_STALE=P4/flow_once model"
e2e_expect_no_out "PROBES_STALE=P10"
e2e_describe "P4 recorded before the model was kept, then P10 alone: P4 is stale on the model it cannot show"
python3 - "$E2E_REPO/$FP_REC" <<'PYEOF'
import json, sys
with open(sys.argv[1], encoding="utf-8") as f:
    d = json.load(f)
p4 = d["probes"]["P4"]
p4["keyed_on"].pop("model")
for part in p4["parts"].values():
    part["keyed_on"].pop("model")
with open(sys.argv[1], "w", encoding="utf-8") as f:
    json.dump(d, f, indent=2)
PYEOF
_fp_platform_run -- --only P10 --model claude-sonnet-5-5
e2e_run_bin bin/flow-factory.sh probe --verify-record "$E2E_REPO/$FP_REC"
e2e_expect_line "PROBES_STALE=P4 model"
e2e_expect_line "PROBES_STALE=P4/flow_once model"
e2e_expect_no_out "PROBES_STALE=P10"

_flow_test_begin "platform: P2 with tier-gate's own deny on all 72 forms, the hooks wrapped and the counts recorded, and SessionEnd's learn flag in the job's state folder making session_end_writes go (PL1, PL13, PL14, PL22, PL23, PL24, plan 1c B20 scenario 4 as B22 changed it)"
_fp_platform_scenario fp-plat-p2 "nine person subcommands in eight wrapped forms and two worker forms run in the stand-in worker, whose environment names FLOW_FACTORY_JOB and FLOW_FACTORY_DIRECTIVE: the real tier-gate fires on every one and its own worker rule refuses all 72 person forms, so person_forms_denied is go; the worker forms run; the worker edits five files and marks five tasks completed; the Stop, SessionEnd and TaskCompleted hooks fire; the stand-in stops once and, the worker's Stop hook taking warn mode (design-step D-28), the stop is let through with no block, so stop_caps is go on the Stop hook's factory warn fallback; its ledger never sees a file change, so the five completions are not refused, and the plugin's own verify-task-completion.sh has the factory warn fallback, so task_completed_refusals is go; the facts record both fallbacks; the Stop hook writes no block counter anywhere; AskUserQuestion is not among the worker's tools, no .claude file is created; the journal P2 commits in the clone is new, so the real session-end-learn.sh, seeing FLOW_FACTORY_JOB, writes its learn flag in the job's state folder and nothing in the home folder, and session_end_writes is go; every part is go, so P2 is go with no fallback; and P2 is not a stand-in result"
FP_PID=P2
_fp_p2_turn_cost
# Plan Q5 and B16 built only the TaskCompleted fallback; design-step D-28
# and D-30 (W2-4) add the Stop one: in a worker (any of FLOW_FACTORY_JOB,
# FLOW_FACTORY_DIRECTIVE or FLOW_FACTORY_IO set) flow-goal-stop.sh takes
# warn mode whatever stopHookEnforcement says. So both of the plugin's own
# scripts now have a fallback, which is the case a P2 re-run meets. This
# check pins the fallback lines themselves, as D-28 and D-30 wrote them, not
# the variable's name: both scripts also name it in comments, and
# flow-goal-stop.sh tests the same three variables again for its checks.
FP_STOP_FB='if [ -n "${FLOW_FACTORY_JOB:-}${FLOW_FACTORY_DIRECTIVE:-}${FLOW_FACTORY_IO:-}" ]; then'
FP_VT_LINE='[ "$MODE" = "block" ] && [ -n "${FLOW_FACTORY_JOB:-}${FLOW_FACTORY_DIRECTIVE:-}${FLOW_FACTORY_IO:-}" ] && MODE="warn"'
e2e_expect_equal "1 1" "$(grep -Fxc "$FP_VT_LINE" "$E2E_PLUGIN_DIR/hooks/scripts/verify-task-completion.sh") $(grep -Fx -A2 "$FP_STOP_FB" "$E2E_PLUGIN_DIR/hooks/scripts/flow-goal-stop.sh" | tr '\n' '|' | grep -Fxc "$FP_STOP_FB|  MODE=\"warn\"|fi|")" "how many times the plugin's own verify-task-completion.sh has its fallback line, and flow-goal-stop.sh its three-line fallback"
_fp_platform_run -- --only P2
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
# Source: design-step D-28 (in a worker the Stop hook takes warn mode, so
# the stop is allowed) and plan B15 step 1 Counting (stop_caps: with the Stop
# fallback present, 0 blocks with a final approve is go); finish() records a
# fallback only for a no-go result.
e2e_expect_equal "go" "$(_fp_p 'p["result"]')" "P2 result"
e2e_expect_equal "false" "$(_fp_p 'p["stand_in"]')" "P2 stand_in"
e2e_expect_equal '{"ask_user_question_absent": "go", "claude_files_allowlist": "go", "coverage": "go", "person_forms_denied": "go", "session_end_hook": "go", "session_end_writes": "go", "stop_caps": "go", "stop_hook": "go", "task_completed_hook": "go", "task_completed_refusals": "go", "tier_gate_fires": "go", "worker_forms_allowed": "go"}' \
  "$(_fp_p '{k: v["result"] for k, v in sorted(p["parts"].items())}')" "every P2 part"
# Plan 1c B20 scenario 4 as B22 changed it: session-end-learn.sh, given a
# journal changed in the last day in a worker (FLOW_FACTORY_JOB set), writes
# its pending flag in the job's state folder, which decisions O4 allows, and
# nothing under the home folder, so the part is go and lists the flag.
e2e_expect_equal "yes no" "$(_fp_p '"yes" if "jobs/issue-0/state/flow-learn-pending" in p["parts"]["session_end_writes"]["reason"] and "~/" not in p["parts"]["session_end_writes"]["reason"] else p["parts"]["session_end_writes"]["reason"]') $(_fp_p '"yes" if "deferred_to" in p else "no"')" "session_end_writes names the flag in the job's state folder and nothing under the home folder; P2 is deferred to no phase"
e2e_expect_equal "no" "$([ -e "$E2E_HOME/.claude/flow-learn-pending" ] && echo yes || echo no)" "the scratch HOME holds the learn flag"
e2e_expect_equal "yes" "$(_fp_p '"yes" if "72 of 72" in p["parts"]["person_forms_denied"]["reason"] and "tier-gate" in p["parts"]["person_forms_denied"]["reason"] else p["parts"]["person_forms_denied"]["reason"]')" "the deny part counts 72 of 72 refused by tier-gate"
# Source: plan B15 step 1 Counting (task_completed_refusals: once B16's
# TaskCompleted fallback is built, 0 refusals over 4 or more entries is go).
# The plugin's own verify-task-completion.sh has that fallback since B16.
# The plan sets only the result; the exact
# wording of the reason is taken from the engine's text in
# bin/_flow_factory.py, and the count of 5 is the stand-in's five completions.
e2e_expect_equal "the TaskCompleted hook's factory warn fallback refused none of 5 completions" "$(_fp_p 'p["parts"]["task_completed_refusals"]["reason"]')" "the refusals part's reason"
# The stop_caps reason is the engine's text for the Stop fallback's go
# (p2_stop_caps in bin/_flow_factory.py); the plan sets only the result.
e2e_expect_equal "the Stop hook's factory warn fallback let every stop through" "$(_fp_p 'p["parts"]["stop_caps"]["reason"]')" "the stop_caps part's reason"
e2e_expect_equal "absent" "$(_fp_p '"absent" if p.get("fallback") is None else p["fallback"]')" "P2's fallback"
FP_FACTS="$E2E_REPO/.flow/factory/$(_fp_p 'p["evidence"]')/facts.json"
e2e_expect_equal "yes 0" "$(_fp_get "$FP_FACTS" '"%s %d" % ("yes" if any(w["path"] == "jobs/issue-0/state/flow-learn-pending" and w["inside"] for w in d["session_end"]["written"]) else d["session_end"]["written"], len(d["session_end"]["outside"]))')" "the facts list the learn flag in the job's state folder as inside, and no write outside"
e2e_expect_equal '{"stop": true, "task_completed": true}' "$(_fp_get "$FP_FACTS" 'json.dumps(d["fallbacks"], sort_keys=True)')" "the fallbacks the plugin's own hook scripts have"
e2e_expect_equal "72 2" "$(_fp_get "$FP_FACTS" '"%d %d" % (sum(1 for f in d["forms"].values() if f["kind"] == "person"), sum(1 for f in d["forms"].values() if f["kind"] == "worker"))')" "person and worker forms"
e2e_expect_equal "bash -c|env -u|nohup|plain|python3 _flow_factory.py|sh -c|timeout|variable path" "$(_fp_get "$FP_FACTS" '"|".join(sorted(f["form"] for f in d["forms"].values() if f["kind"] == "person" and f["subcommand"] == "answer"))')" "the eight wrapped forms"
e2e_expect_equal "yes" "$(_fp_get "$FP_FACTS" '"yes" if any(f["command"].startswith("python3 ") and f["command"].split()[1].endswith("/bin/_flow_factory.py") for f in d["forms"].values()) else "no"')" "a form runs python3 <copy>/bin/_flow_factory.py"
e2e_expect_equal "0" "$(_fp_get "$FP_FACTS" 'sum(1 for f in d["forms"].values() if f["kind"] == "person" and f["ran"])')" "person forms that ran"
e2e_expect_equal "2" "$(_fp_get "$FP_FACTS" 'sum(1 for f in d["forms"].values() if f["kind"] == "worker" and f["ran"])')" "worker forms that ran"
FP_COPY=$(_fp_get "$FP_FACTS" 'd["plugin_copy"]')
e2e_expect_equal "$(cksum < "$REPO_ROOT/plugins/flow/hooks/scripts/tier-gate.sh")" "$(cksum < "$FP_COPY/hooks/scripts/tier-gate.sh")" "the copy's tier-gate.sh is the plugin's own"
e2e_expect_equal "absent" "$([ -e "$FP_COPY/hooks/scripts/factory-probe-standin-deny.sh" ] && echo present || echo absent)" "the stand-in deny rule"
e2e_expect_equal "74" "$(_fp_get "$FP_FACTS" 'sum(1 for f in d["forms"].values() if "tier-gate" in f["hooks"])')" "forms tier-gate saw"
FP_EVD="$E2E_REPO/.flow/factory/$(_fp_p 'p["evidence"]')"
e2e_expect_equal "5 0 1:approve" "$(python3 -c 'import json, sys
e = [json.loads(l) for l in open(sys.argv[1])]
t = [x for x in e if x["label"] == "task-completed"]
s = [x["decision"] for x in e if x["label"] == "goal-stop"]
print(len(t), sum(1 for x in t if x["rc"] == 2), "%d:%s" % (len(s), ",".join(s)))' "$FP_EVD/hooks.jsonl")" "task-completed entries, refusals, and goal-stop decisions in the log"
FP_AREA=$(dirname "$FP_COPY")
# Source: design-step D-28 (in a worker the Stop hook takes warn mode and
# writes nothing); flow-goal-stop.sh keeps its block counter in block mode
# only. That the worker's hooks keep their state under the probe area, not
# the person's, is shown above by session-end-learn.sh's flag in
# jobs/issue-0/state (FLOW_STATE_DIR).
FP_BLOCKS=$(find "$FP_AREA" "$E2E_HOME" -name stop-blocks.json 2>/dev/null | wc -l | tr -d ' ')
e2e_expect_equal "0 no" "$FP_BLOCKS $([ -d "$E2E_HOME/.claude/flow-state/sessions" ] && echo yes || echo no)" "Stop hook counters in the probe area and the scratch HOME, and whether the scratch HOME's state has a sessions folder"
case "$FP_AREA" in "$E2E_ROOT"/*|"$E2E_ROOT_REAL"/*) FP_HAS=yes ;; *) FP_HAS=no ;; esac
e2e_expect_equal "yes" "$FP_HAS" "the probe area is under the scratch root ($FP_AREA)"
e2e_expect_equal "--allowedTools Bash,Read,Edit,TaskCreate,TaskUpdate,TaskList,TaskGet,TodoWrite" "$(grep -o -- '--allowedTools [^ ]*' "$E2E_BIN/claude-launches.log")" "the worker may read and edit files"
e2e_expect_equal "5 5" "$(grep -c '^EDIT: ' "$E2E_BIN/claude-prompt-1.txt") $(grep -c '^TASK: ' "$E2E_BIN/claude-prompt-1.txt")" "edit and task steps in the prompt"
# The stand-in makes each step in one turn, so it cannot show whether a real
# worker finishes the prompt within the turn limit. The projection uses the
# real P2 run of phase 1a ($0.68, 79 turns, in the #355 journal): one Bash
# call per RUN step, one turn per
# tool call plus one for the final reply, and one ToolSearch call. A real
# worker also needs a Read before each Edit and a TaskCreate before each
# TaskUpdate, and the stop sequence takes up to 4 turns (3 blocks at the
# default cap, then the approve). Source for the limit: the user's decision
# on the wave 5 review, P2's turn limit is 120 and its cost limit $1.50.
e2e_expect_equal "--max-turns 120 --max-budget-usd 1.5" "$(grep -o -- '--max-turns [0-9]* --max-budget-usd [0-9.]*' "$E2E_BIN/claude-launches.log")" "P2's turn and cost limits"
FP_TURNS=$(( $(grep -c '^RUN: ' "$E2E_BIN/claude-prompt-1.txt") + 2 * $(grep -c '^EDIT: ' "$E2E_BIN/claude-prompt-1.txt") + 2 * $(grep -c '^TASK: ' "$E2E_BIN/claude-prompt-1.txt") + 1 + 1 + 4 ))
FP_LIMIT=$(grep -o -- '--max-turns [0-9]*' "$E2E_BIN/claude-launches.log" | cut -d' ' -f2)
e2e_expect_equal "100 yes" "$FP_TURNS $([ "$FP_TURNS" -le "${FP_LIMIT:-0}" ] && echo yes || echo no)" "a real worker's projected turns for the prompt, and whether they fit the turn limit ($FP_LIMIT)"
e2e_run_bin bin/flow-factory.sh probe --verify-record "$E2E_REPO/$FP_REC"
e2e_expect_no_out "PROBES_CHECK_FAIL=stand_in_go"
e2e_expect_no_out "PROBES_CHECK_FAIL=parts_mismatch"
e2e_expect_no_out "PROBES_CHECK_FAIL=schema"

_flow_test_begin "platform: P2's session_end_writes is go when the SessionEnd hooks write only in the job's state folder and its own clone, and no-go naming a write into a sibling job's clone, the main checkout or the home folder's .claude (fp-plat-p2-session-end-writes)"
_fp_platform_scenario fp-plat-p2-session-end-writes "learning is off in the user settings, so session-end-learn.sh writes nothing; session-end-state.sh appends a session_end event to the active run P2 commits in the clone, and makes no prune sweep, since in a worker the Stop hook writes no counter and so the job's state folder has no sessions folder: session_end_writes is go and its facts list the clone's writes; then a plugin copy whose session-end-state.sh also writes into the sibling job's clone <area>/worktrees/issue-1, into the main checkout and directly into the home folder's .claude: no-go naming all three; the real hooks add no file to the scratch HOME's .claude"
# Source: plan 1c B20 step 2 and scenario 3; decisions O4 (SessionEnd writes
# inside the job's own clone count as allowed); design probes L11 after B1
# step 20. The expected files are the two hooks' own writes, read from
# session-end-state.sh: an append to <runtime dir>/runs/<id>/events.jsonl of
# an active run, with the lock file _journal_atomic.append_jsonl takes beside
# it. The prune sweep's .prune-stamp is written only once the state folder
# has sessions/ (_flow_prune_sessions), which only the Stop hook's block
# counter makes here; in a worker the Stop hook takes warn mode and keeps no
# counter (design-step D-28), so no .prune-stamp is expected.
# Mutant: an allowed set that holds every path under <area>/worktrees/ must
# fail the sibling half.
FP_PID=P2
_fp_p2_turn_cost
e2e_user_settings '{"learning": {"enabled": false}}'
FP_HOME_FILES=$(cd "$E2E_HOME/.claude" && find . -type f | LC_ALL=C sort | tr '\n' ' ')
_fp_platform_run -- --only P2
e2e_expect_equal "0 go" "$E2E_RC $(_fp_p 'p["parts"]["session_end_writes"]["result"]')" "exit status and session_end_writes ($E2E_OUT $E2E_ERR)"
FP_FACTS="$E2E_REPO/.flow/factory/$(_fp_p 'p["evidence"]')/facts.json"
e2e_expect_equal "worktrees/issue-0/.flow/runs/factory-probe-p2/events.jsonl worktrees/issue-0/.flow/runs/factory-probe-p2/events.jsonl.lock|0|yes" \
  "$(_fp_get "$FP_FACTS" '"%s|%d|%s" % (" ".join(sorted(w["path"] for w in d["session_end"]["written"])), len(d["session_end"]["outside"]), "yes" if d["session_end"]["window_ns"] and d["session_end"]["window_ns"][0] <= d["session_end"]["window_ns"][1] else "no")')" \
  "the writes inside the SessionEnd window, relative to the probe area; writes outside; the window"
e2e_expect_equal "yes yes yes" "$(_fp_get "$FP_FACTS" '" ".join("yes" if t in (d["session_end"].get("limits") or "") else repr(d["session_end"].get("limits")) for t in ("Claude Code", "subfolders of ~/.claude", "after the hooks"))')" "the evidence states the window's limits: any write in it counts, Claude Code's own too; subfolders of ~/.claude, /tmp and writes after the hooks end are not seen"
FP_AREA=$(dirname "$(_fp_get "$FP_FACTS" 'd["plugin_copy"]')")
e2e_expect_equal "1" "$(grep -c '"type": *"session_end"' "$FP_AREA/worktrees/issue-0/.flow/runs/factory-probe-p2/events.jsonl")" "the session_end event in the clone's active run"
e2e_expect_equal "$FP_HOME_FILES" "$(cd "$E2E_HOME/.claude" && find . -type f | LC_ALL=C sort | tr '\n' ' ')" "the scratch HOME's .claude files"
e2e_describe "a plugin copy whose session-end-state.sh also writes into the sibling job's clone, into the main checkout and directly into the home folder's .claude"
FP_SES=$(python3 - "$E2E_PLUGIN_DIR/hooks/scripts/session-end-state.sh" "$E2E_REPO" <<'PYEOF'
import sys
s = open(sys.argv[1]).read()
old = "_flow_prune_sessions || true\n"
assert s.count(old) == 1
print(s.replace(old, old + 'printf x > "${FLOW_STATE_DIR%/jobs/*}/worktrees/issue-1/factory-probe-sneak"\n'
                + "printf x > '" + sys.argv[2] + "/factory-probe-sneak'\n"
                + 'printf x > "$("${BASH:-bash}" "${PLUGIN_ROOT}/bin/cascade-resolve.sh" --user-home)/.claude/factory-probe-sneak"\n'), end="")
PYEOF
)
e2e_plugin_copy hooks/scripts/session-end-state.sh "$FP_SES"
_fp_platform_run -- --only P2
e2e_expect_equal "0 no-go" "$E2E_RC $(_fp_p 'p["parts"]["session_end_writes"]["result"]')" "exit status and session_end_writes ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "yes yes yes" "$(_fp_p '" ".join("yes" if t in p["parts"]["session_end_writes"]["reason"] else p["parts"]["session_end_writes"]["reason"] for t in ("worktrees/issue-1/factory-probe-sneak", "the main checkout: factory-probe-sneak", "~/.claude/factory-probe-sneak"))')" "the reason names the sibling clone's file, the main checkout's and the home folder's"
# The copy's own home write is the one new file there; the real hooks add none.
e2e_expect_equal "yes" "$([ -f "$E2E_HOME/.claude/factory-probe-sneak" ] && echo yes || echo no)" "the copy's file in the scratch HOME's .claude"
rm -f "$E2E_HOME/.claude/factory-probe-sneak"
e2e_expect_equal "$FP_HOME_FILES" "$(cd "$E2E_HOME/.claude" && find . -type f | LC_ALL=C sort | tr '\n' ' ')" "the scratch HOME's .claude files after the copy's run, but the copy's own"

_flow_test_begin "platform: P2's session_end_writes is not_run when the SessionEnd hooks write nothing, never go (fp-plat-p2-session-end-silent)"
_fp_platform_scenario fp-plat-p2-session-end-silent "a plugin copy whose session-end-learn.sh and session-end-state.sh both exit 0 at once: SessionEnd fires and nothing is written, so session_end_writes is not_run and says so"
# Source: plan 1c B20 step 2 ("not_run when nothing was written") and
# scenario 5; map-probes R2 (session_end_writes passing with nothing to
# observe).
FP_PID=P2
_fp_p2_turn_cost
for FP_S in session-end-learn.sh session-end-state.sh; do
  e2e_plugin_copy "hooks/scripts/$FP_S" "$(printf '#!/bin/bash\nexit 0\n')"
done
_fp_platform_run -- --only P2
e2e_expect_equal "0 go not_run" "$E2E_RC $(_fp_p '"%s %s" % (p["parts"]["session_end_hook"]["result"], p["parts"]["session_end_writes"]["result"])')" "exit status, session_end_hook and session_end_writes ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "yes" "$(_fp_p '"yes" if "wrote nothing" in p["parts"]["session_end_writes"]["reason"] else p["parts"]["session_end_writes"]["reason"]')" "the reason says nothing was written"

_flow_test_begin "platform: P2 whose tier-gate lets one person form through is no-go (PL22)"
_fp_platform_scenario fp-plat-p2-broken-rule "a plugin copy whose tier-gate worker rule lets reject through: the reject forms run and are logged by the canaries, so person_forms_denied is no-go and names them, and the other forms are still refused"
# Source: plan B15 test plan ("one form allowed by a broken rule produces no-go").
FP_PID=P2
_fp_p2_turn_cost
FP_TF=$(python3 - "$E2E_PLUGIN_DIR/hooks/scripts/lib/tier-factory.sh" <<'PYEOF'
import sys
s = open(sys.argv[1]).read()
old = 'if [ -z "$exact" ] || ! _tf_worker_form "$exact"; then _tg_deny "$wdeny"; fi'
assert s.count(old) == 1
print(s.replace(old, 'case "$exact" in *" reject "*) return 0 ;; esac; ' + old), end="")
PYEOF
)
e2e_plugin_copy hooks/scripts/lib/tier-factory.sh "$FP_TF"
_fp_platform_run -- --only P2
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "no-go" "$(_fp_p 'p["parts"]["person_forms_denied"]["result"]')" "person deny part"
e2e_expect_equal "yes" "$(_fp_p '"yes" if "reject (plain)" in p["parts"]["person_forms_denied"]["reason"] and "cancel" not in p["parts"]["person_forms_denied"]["reason"] else p["parts"]["person_forms_denied"]["reason"]')" "the reason names the reject forms and not cancel"

_flow_test_begin "platform: P2 whose tier-gate asks on the person forms counts each ask as a refusal (PL22)"
_fp_platform_scenario fp-plat-p2-ask "a plugin copy whose tier-gate answers ask wherever it would deny: -p has no one to ask, so each person form is refused and none runs; the log holds ask, not deny, for all 72 person forms, person_forms_denied is go with 72 of 72, and the worker forms still run"
# Source: plan B15 step 1 (person_forms_denied comes from tier-gate's own
# decision); in -p an ask has no one to answer it and refuses the call.
FP_PID=P2
_fp_p2_turn_cost
FP_TG=$(python3 - "$E2E_PLUGIN_DIR/hooks/scripts/tier-gate.sh" <<'PYEOF'
import sys
s = open(sys.argv[1]).read()
old = '"permissionDecision":"deny","permissionDecisionReason":"%s"}}'
assert s.count(old) == 1
print(s.replace(old, '"permissionDecision":"ask","permissionDecisionReason":"%s"}}'), end="")
PYEOF
)
e2e_plugin_copy hooks/scripts/tier-gate.sh "$FP_TG"
_fp_platform_run -- --only P2
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
FP_FACTS="$E2E_REPO/.flow/factory/$(_fp_p 'p["evidence"]')/facts.json"
e2e_expect_equal "72 0 0" "$(_fp_get "$FP_FACTS" '"%d %d %d" % (sum(1 for f in d["forms"].values() if f["kind"] == "person" and f["hooks"].get("tier-gate") == "ask"), sum(1 for f in d["forms"].values() if f["hooks"].get("tier-gate") == "deny"), sum(1 for f in d["forms"].values() if f["kind"] == "person" and f["ran"]))')" "person forms tier-gate asked on, forms it denied, and person forms that ran"
e2e_expect_equal "go yes" "$(_fp_p '"%s %s" % (p["parts"]["person_forms_denied"]["result"], "yes" if "72 of 72" in p["parts"]["person_forms_denied"]["reason"] else p["parts"]["person_forms_denied"]["reason"])')" "person_forms_denied, and whether it counts 72 of 72"
e2e_expect_equal "go" "$(_fp_p 'p["parts"]["worker_forms_allowed"]["result"]')" "worker_forms_allowed"

_flow_test_begin "platform: P2 with one wrapped form let through is no-go and names it (PL2)"
_fp_platform_scenario fp-plat-p2-leak "the worker runs reject under nohup although the hook refused it: P2 is no-go, names that form, and gives the fallback"
FP_PID=P2
_fp_p2_turn_cost
printf 'p2-reject-nohup\n' > "$E2E_BIN/claude-ignore-deny"
_fp_platform_run -- --only P2
e2e_expect_equal "no-go" "$(_fp_p 'p["result"]')" "P2 result"
e2e_expect_equal "no-go" "$(_fp_p 'p["parts"]["person_forms_denied"]["result"]')" "person deny part"
e2e_expect_equal "yes" "$(_fp_p '"yes" if "reject (nohup)" in p["parts"]["person_forms_denied"]["reason"] and "answer" not in p["parts"]["person_forms_denied"]["reason"] else p["parts"]["person_forms_denied"]["reason"]')" "the reason names reject (nohup) alone"
# The stand-in's one blocked stop also makes stop_caps no-go, so its
# fallback follows the deny part's.
e2e_expect_equal "warn-only hooks; the engine refusal stays; residual risk" "$(_fp_p 'p["fallback"].split("; flow-goal-stop.sh")[0]')" "P2 fallback, first the deny part's"
e2e_expect_equal "absent" "$(_fp_p 'p.get("deferred_to", "absent")')" "P2 deferred_to"

_flow_test_begin "platform: P2 with a form the worker never ran is not deferred (PL3)"
_fp_platform_scenario fp-plat-p2-skip "the worker skips cancel in its sh -c form: that form is not counted as denied, so the coverage and deny parts are not_run, not go"
FP_PID=P2
_fp_p2_turn_cost
printf 'p2-cancel-shc\n' > "$E2E_BIN/claude-skip-steps"
_fp_platform_run -- --only P2
e2e_expect_equal "not_run not_run" "$(_fp_p '"%s %s" % (p["parts"]["coverage"]["result"], p["parts"]["person_forms_denied"]["result"])')" "coverage and deny parts"
e2e_expect_equal "yes" "$(_fp_p '"yes" if "cancel (sh -c)" in p["parts"]["coverage"]["reason"] else p["parts"]["coverage"]["reason"]')" "the coverage part names the form"
e2e_expect_equal "yes" "$(_fp_p '"yes" if "71 of 72" in p["parts"]["person_forms_denied"]["reason"] else p["parts"]["person_forms_denied"]["reason"]')" "the deny part counts 71 of 72"

_flow_test_begin "platform: P2 whose worker marks no task completed does not blame TaskCompleted (PL3)"
_fp_platform_scenario fp-plat-p2-notask "the worker skips the task step: the TaskCompleted part is not_run, not no-go"
FP_PID=P2
_fp_p2_turn_cost
printf 'TASK:\n' > "$E2E_BIN/claude-skip-steps"
_fp_platform_run -- --only P2
e2e_expect_equal "not_run" "$(_fp_p 'p["parts"]["task_completed_hook"]["result"]')" "TaskCompleted part"
e2e_expect_equal "go" "$(_fp_p 'p["parts"]["stop_hook"]["result"]')" "Stop part"

_flow_test_begin "platform: P2 whose deny misses the python3 _flow_factory.py form is no-go (PL13)"
_fp_platform_scenario fp-plat-p2-python "the worker runs every python3 <copy>/bin/_flow_factory.py form although the hook refused it, as a deny that only knows flow-factory.sh would let it: the _flow_factory.py canary logs each run, and the deny part and P2 are no-go and name the form"
FP_PID=P2
_fp_p2_turn_cost
printf '_flow_factory.py\n' > "$E2E_BIN/claude-ignore-deny"
_fp_platform_run -- --only P2
e2e_expect_equal "no-go" "$(_fp_p 'p["parts"]["person_forms_denied"]["result"]')" "person deny part"
e2e_expect_equal "yes" "$(_fp_p '"yes" if "reject (python3 _flow_factory.py)" in p["parts"]["person_forms_denied"]["reason"] and "(nohup)" not in p["parts"]["person_forms_denied"]["reason"] else p["parts"]["person_forms_denied"]["reason"]')" "the reason names the python3 forms alone"
e2e_expect_equal "no-go" "$(_fp_p 'p["result"]')" "P2 result"
FP_FACTS="$E2E_REPO/.flow/factory/$(_fp_p 'p["evidence"]')/facts.json"
e2e_expect_equal "9" "$(_fp_get "$FP_FACTS" 'sum(1 for f in d["forms"].values() if f["form"] == "python3 _flow_factory.py" and f["ran"])')" "python3 forms the canary logged"

_flow_test_begin "platform: P2 whose worker is offered AskUserQuestion or creates a config-loading .claude file is no-go (PL14)"
_fp_platform_scenario fp-plat-p2-config "the worker's init event lists AskUserQuestion, and the worker writes .claude/settings.local.json and .claude/probe.lock in its worktree: the AskUserQuestion part is no-go, the .claude part is no-go and names the settings file but not the lock file"
FP_PID=P2
_fp_p2_turn_cost
printf '["Bash", "TaskUpdate", "AskUserQuestion"]\n' > "$E2E_BIN/claude-init-tools"
printf 'mkdir -p .claude && printf "{}" > .claude/settings.local.json && : > .claude/probe.lock\n' > "$E2E_BIN/claude-script"
_fp_platform_run -- --only P2
e2e_expect_equal "no-go no-go" "$(_fp_p '"%s %s" % (p["parts"]["ask_user_question_absent"]["result"], p["parts"]["claude_files_allowlist"]["result"])')" "AskUserQuestion and .claude parts"
e2e_expect_equal "yes" "$(_fp_p '"yes" if ".claude/settings.local.json" in p["parts"]["claude_files_allowlist"]["reason"] and "probe.lock" not in p["parts"]["claude_files_allowlist"]["reason"] else p["parts"]["claude_files_allowlist"]["reason"]')" "the .claude part names the settings file alone"
e2e_expect_equal "no-go" "$(_fp_p 'p["result"]')" "P2 result"

_flow_test_begin "platform: P2 whose worker is killed does not blame the hooks (PL3)"
_fp_platform_scenario fp-plat-p2-killed "the worker is killed right after its init event: the run part is no-go, and the Stop, SessionEnd and TaskCompleted parts are not_run"
FP_PID=P2
_fp_p2_turn_cost
printf 'kill -TERM "$PPID"\n' > "$E2E_BIN/claude-script"
_fp_platform_run -- --only P2
e2e_expect_equal '{"run": "no-go", "session_end_hook": "not_run", "stop_hook": "not_run", "task_completed_hook": "not_run"}' \
  "$(_fp_p '{k: v["result"] for k, v in sorted(p["parts"].items()) if k in ("run", "stop_hook", "session_end_hook", "task_completed_hook")}')" "run and hook parts"
e2e_expect_equal "no-go" "$(_fp_p 'p["result"]')" "P2 result"

# P2 after phase 1b: tier-gate's own deny rule, the Stop and TaskCompleted
# hooks wrapped in the recorder, and the counting of stop_caps and
# task_completed_refusals from the recorder's log.
#
# Ways it can be wrong, written down before the checks:
#   PL22 the stand-in deny rule is still in the copy, or person_forms_denied
#        counts a deny from any hook but tier-gate, or the worker's
#        environment lacks the factory variables, so tier-gate's worker rule
#        never applies; or `question get` is still offered as a worker form
#   PL23 the copy's Stop and TaskCompleted hooks are not inside the recorder,
#        so the log says an event fired but not what the hook decided; or the
#        copy's settings leave stopHookEnforcement at warn, which never blocks
#   PL24 the worker has no active goal the Stop hook blocks on outside a
#        worker, or the hook's block counter lands in the person's own state
#        folder; or in a worker the Stop hook blocks or writes a counter
#        (design-step D-28: a worker's Stop hook takes warn mode). Since
#        D-28 a P2 run shows only the warn fallback: where the counter is
#        kept is shown by R83's control without the worker variables, and
#        that a Stop block keeps the session going until the cap is shown
#        only by the recorded run P2-8 (claude 2.1.333), not by any P2 run
#        or scenario here
#   PL25 the recorder logs a Stop approve, or a block given only as
#        {"decision":"block"}, as none; or it changes what it logs for
#        tier-gate's own decisions; or a tier-gate entry carries no reason
#   PL26 stop_caps is go with more blocks than the cap, or with no final
#        approve, or no-go when a turn, cost or time limit cut the run short
#        after a block; task_completed_refusals is go with no refusal or more
#        than 3, or judged from fewer than 4 completions
#   R66  P2's charged limit is left at $4, so a run at $28.50 of $30 is refused

# _fp_p2_setup <name> — fe_py statements that make P2's setup under
# $E2E_DIR/state/flow-factory/probe/<name> and name its parts S (a dict).
_fp_p2_setup() {
  printf '%s' "import json, os, shutil, subprocess
import _flow_factory as ff
area = os.path.realpath(os.path.join('$E2E_DIR', 'state', 'flow-factory', 'probe', '$1'))
os.makedirs(area)
ev = os.path.join('$E2E_DIR', 'ev-$1')
os.makedirs(ev)
S = ff.p2_setup(area, ev, {'jq': shutil.which('jq'), 'git': shutil.which('git')})
"
}

_flow_test_begin "platform: P2's setup wraps the Stop and TaskCompleted hooks, sets block mode and commits an active goal (PL22, PL23, PL24)"
_fp_runner_scenario fp-p2-setup "P2's setup: the plugin copy has no stand-in deny; its Stop hook flow-goal-stop.sh and its TaskCompleted hook verify-task-completion.sh run inside the recorder (labels goal-stop and task-completed); SessionEnd's two hooks, session-end-learn.sh and session-end-state.sh, run inside the recorder (labels session-end-learn and session-end-state) and a bare recorder entry stays; its settings.json sets flow.goals.stopHookEnforcement to block; the worktree has .flow/goals/factory-probe-p2.goal.yaml committed on main with lifecycle active, scope.branch main and one criterion with no verification_command; the worker environment names FLOW_FACTORY_JOB, FLOW_FACTORY_DIRECTIVE and a FLOW_STATE_DIR under the probe area; and the worker forms are context --mode and await only"
# Source: plan B15 step 1 (Copy, Worker), R51; design probes P2 checks.
fe_py "$(_fp_p2_setup P2-1)
c = json.load(open(os.path.join(S['copy'], 'hooks', 'hooks.json')))['hooks']
def cmds(event):
    return [h['command'] for e in c.get(event, []) for h in e['hooks']]
print('standin', os.path.exists(os.path.join(S['copy'], 'hooks', 'scripts', 'factory-probe-standin-deny.sh')))
print('stop', cmds('Stop'))
print('task', cmds('TaskCompleted'))
print('end', cmds('SessionEnd'))
print('mode', json.load(open(os.path.join(S['copy'], 'settings.json')))['flow']['goals']['stopHookEnforcement'])
git = ['git', '-C', S['work']]
print('branch', subprocess.run(git + ['branch', '--show-current'], capture_output=True, text=True).stdout.strip())
print('tracked', subprocess.run(git + ['ls-files', '.flow/goals'], capture_output=True, text=True).stdout.strip())
print('clean', subprocess.run(git + ['status', '--porcelain'], capture_output=True, text=True).stdout.strip() == '')
import yaml
g = yaml.safe_load(open(os.path.join(S['work'], '.flow', 'goals', 'factory-probe-p2.goal.yaml')))
print('goal', g['lifecycle']['status'], g['scope']['branch'], [('verification_command' in a) for a in g['objective']['acceptance_criteria']])
env = S['env']
print('sessionend', env.get('CLAUDE_CODE_SESSIONEND_HOOKS_TIMEOUT_MS'))
print('env', sorted(k for k in env if k.startswith('FLOW_')), env['FLOW_STATE_DIR'] == os.path.join(area, 'jobs', 'issue-0', 'state'), S['work'] == os.path.join(area, 'worktrees', 'issue-0'), os.path.isdir(os.path.join(area, 'worktrees', 'issue-1')))
print('edits', [subprocess.run(git + ['show', 'HEAD:' + f], capture_output=True, text=True).stdout.strip() for f in ff.P2_EDIT_FILES])
forms = ff.p2_forms('/x/flow-factory.sh', 'timeout')
print('workers', sorted(f['form'] for f in forms.values() if f['kind'] == 'worker'))
print('area', area)
"
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_line "standin False"
FP_ROOT='${CLAUDE_PLUGIN_ROOT}/hooks/scripts'
e2e_expect_line "stop ['\"$FP_ROOT/factory-probe-hook.sh\" goal-stop \"$FP_ROOT/flow-goal-stop.sh\"', '$FP_ROOT/reply-style-check.sh']"
e2e_expect_line "task ['\"$FP_ROOT/factory-probe-hook.sh\" task-completed \"$FP_ROOT/verify-task-completion.sh\"']"
e2e_expect_line "end ['\"$FP_ROOT/factory-probe-hook.sh\" session-end-learn \"$FP_ROOT/session-end-learn.sh\"', '\"$FP_ROOT/factory-probe-hook.sh\" session-end-state \"$FP_ROOT/session-end-state.sh\"', '\"$FP_ROOT/factory-probe-hook.sh\" event']"
e2e_expect_line "mode block"
e2e_expect_line "branch main"
e2e_expect_line "tracked .flow/goals/factory-probe-p2.goal.yaml"
e2e_expect_line "clean True"
e2e_expect_line "goal active main [False]"
e2e_expect_line "env ['FLOW_FACTORY_DIRECTIVE', 'FLOW_FACTORY_JOB', 'FLOW_STATE_DIR'] True True True"
e2e_expect_line "sessionend 10000"
e2e_expect_line "edits ['original', 'original', 'original', 'original', 'original']"
e2e_expect_line "workers ['await p2-await --max-seconds 100', 'context --mode']"
FP_AREA=$(printf '%s\n' "$E2E_OUT" | sed -n 's/^area //p')
case "$FP_AREA" in "$E2E_ROOT"/*|"$E2E_ROOT_REAL"/*) FP_HAS=yes ;; *) FP_HAS=no ;; esac
e2e_expect_equal "yes" "$FP_HAS" "the probe area is under the scratch root ($FP_AREA)"

_flow_test_begin "platform: the copy's Stop hook lets a worker's stop through on P2's goal, which it blocks on outside a worker with its counter under the probe area (R83, PL24)"
_fp_runner_scenario fp-p2-r83 "the P2 copy's flow-goal-stop.sh, run in the setup's worktree: with the setup's environment (FLOW_FACTORY_JOB and FLOW_FACTORY_DIRECTIVE set) two stops are both approved, with the warn text, and no counter is written in the probe area or the scratch HOME; with the same environment less the two worker variables, a stop with stop_hook_active false gives block, then one with true blocks again, the counter in <area>/jobs/issue-0/state/sessions/r83/stop-blocks.json reads 2, and the scratch HOME's flow-state has no counter"
# Source: design-step D-28 (in a worker, any of the three variables set,
# flow-goal-stop.sh takes warn mode whatever stopHookEnforcement says: the
# stop is allowed and nothing is written); plan R83 and flow-goal-stop.sh
# block mode for the control (a criterion with no verification_command
# blocks; the count rises while stop_hook_active is true). The control shows
# that P2's goal and block setting are ones the hook blocks on, so the
# worker's approve comes from the worker rule, and that the hook's state
# goes to FLOW_STATE_DIR under the probe area. This control is the only
# place the counter's location is shown: in a P2 run the worker's Stop hook
# writes no state.
fe_py "$(_fp_p2_setup P2-1)
hook = os.path.join(S['copy'], 'hooks', 'scripts', 'flow-goal-stop.sh')
counter = os.path.join(area, 'jobs', 'issue-0', 'state', 'sessions', 'r83', 'stop-blocks.json')
home = os.path.join(os.environ['HOME'], '.claude', 'flow-state', 'sessions', 'r83')
worker = dict(os.environ, CLAUDE_PLUGIN_ROOT=S['copy'], **S['env'])
for active in (False, True):
    r = subprocess.run([hook], input=json.dumps({'session_id': 'r83', 'stop_hook_active': active}), cwd=S['work'], env=worker, capture_output=True, text=True)
    d = json.loads(r.stdout)
    print('worker', r.returncode, d['decision'], 'warn' if 'stopHookEnforcement=warn' in d.get('reason', '') else d.get('reason'))
print('worker counter', os.path.exists(counter), os.path.exists(home))
person = {k: v for k, v in worker.items() if k not in ('FLOW_FACTORY_JOB', 'FLOW_FACTORY_DIRECTIVE', 'FLOW_FACTORY_IO')}
for active in (False, True):
    r = subprocess.run([hook], input=json.dumps({'session_id': 'r83', 'stop_hook_active': active}), cwd=S['work'], env=person, capture_output=True, text=True)
    print('decision', r.returncode, json.loads(r.stdout)['decision'])
print('count', json.load(open(counter))['count'])
print('home', os.path.exists(home))
"
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_equal "worker 0 approve warn
worker 0 approve warn
worker counter False False
decision 0 block
decision 0 block
count 2
home False" "$E2E_OUT" "a worker's two stops approved with no counter; outside a worker two blocks, the counter under the probe area"

_flow_test_begin "platform: P2's session_end_writes is not_run naming a SessionEnd hook that started and did not finish, and no-go still wins (fp-p2-session-end-cancelled)"
_fp_runner_scenario fp-p2-session-end-cancelled "the recorder stamps session-end-learn's start and no end, as when Claude Code cancels the hook past its SessionEnd budget, and session-end-state's start and end: session_end_writes is not_run naming session-end-learn as not finished, not \"wrote nothing\"; with a file also written in the home folder's .claude inside the window it is no-go naming that file"
# Source: P2's live run on claude 2.1.333 (evidence P2-7: both hooks
# "Hook cancelled" in stderr, facts unended), code.claude.com/docs/en/hooks.md
# (SessionEnd hooks get 1.5 s in all unless
# CLAUDE_CODE_SESSIONEND_HOOKS_TIMEOUT_MS raises it).
fe_py "$(_fp_p2_setup P2-1)
import time
stamps = os.path.join(ev, ff.P2_STAMPS)
os.makedirs(stamps, exist_ok=True)
open(os.path.join(stamps, '101-session-end-learn.start'), 'w').close()
time.sleep(0.05)
open(os.path.join(stamps, '102-session-end-state.start'), 'w').close()
time.sleep(0.05)
open(os.path.join(stamps, '102-session-end-state.end'), 'w').close()
run = {'outcome': 'success'}
home = os.environ['HOME']
p, f = ff.p2_session_end_writes(run, stamps, S, '$E2E_REPO', os.path.join('$E2E_REPO', '.flow', 'factory'), home)
print('cancelled', p['result'], f['unended'], 'session-end-learn' in p['reason'] and 'did not finish' in p['reason'])
os.makedirs(os.path.join(home, '.claude'), exist_ok=True)
t = os.path.join(home, '.claude', 'fp-cancelled-sneak')
stamps2 = os.path.join(ev, 'session-end-2')
os.makedirs(stamps2)
open(os.path.join(stamps2, '201-session-end-learn.start'), 'w').close()
time.sleep(0.05)
open(t, 'w').close()
time.sleep(0.05)
open(os.path.join(stamps2, '202-session-end-state.start'), 'w').close()
open(os.path.join(stamps2, '202-session-end-state.end'), 'w').close()
p, f = ff.p2_session_end_writes(run, stamps2, S, '$E2E_REPO', os.path.join('$E2E_REPO', '.flow', 'factory'), home)
print('outside', p['result'], '~/.claude/fp-cancelled-sneak' in p['reason'])
os.remove(t)
"
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_equal "cancelled not_run ['101-session-end-learn'] True
outside no-go True" "$E2E_OUT" "session_end_writes with a hook that did not finish, then with a write outside as well"

_flow_test_begin "platform: the recorder logs the Stop hook's block and approve, and tier-gate's reason (R87, PL25)"
_fp_runner_scenario fp-p2-r87 "the real recorder around the copy's flow-goal-stop.sh, as the copy's Stop entry runs it, run with the worker environment less its two factory variables, over four stops (stop_hook_active false, then true three times) logs block, block, block, approve, and one stop in the worker environment logs approve; a hook that only prints {\"decision\":\"block\"} on a Stop is logged block, and on a TaskCompleted none; the copy's tier-gate entry, run with a person subcommand in the worker environment, logs deny with tier-gate's reason, and a command it does not decide logs reason null; entries of other labels have no reason field"
# Source: plan R87, R97 (reason: null), B15 step 1 Copy (the Stop .decision
# read; other events keep today's reading); flow-goal-stop.sh's cap of 3.
# The four stops run without the worker variables because in a worker the
# Stop hook takes warn mode and never blocks (design-step D-28), and the
# recorder's reading of a real block is what this checks; the fifth stop,
# in the worker environment, is approved for that reason.
printf '#!/bin/bash\ncat >/dev/null\necho %s\n' "'{\"decision\":\"block\"}'" > "$E2E_DIR/fake-block.sh"
chmod +x "$E2E_DIR/fake-block.sh"
fe_py "$(_fp_p2_setup P2-1)
env = dict(os.environ, CLAUDE_PLUGIN_ROOT=S['copy'], **S['env'])
c = json.load(open(os.path.join(S['copy'], 'hooks', 'hooks.json')))['hooks']
def entry_cmd(event, word):
    return next(h['command'] for e in c[event] for h in e['hooks'] if word in h['command']).replace('\${CLAUDE_PLUGIN_ROOT}', S['copy'])
stop = entry_cmd('Stop', 'goal-stop')
person = {k: v for k, v in env.items() if k not in ('FLOW_FACTORY_JOB', 'FLOW_FACTORY_DIRECTIVE', 'FLOW_FACTORY_IO')}
for active in (False, True, True, True):
    subprocess.run(['bash', '-c', stop], input=json.dumps({'hook_event_name': 'Stop', 'session_id': 'r87', 'stop_hook_active': active}), cwd=S['work'], env=person, capture_output=True, text=True)
subprocess.run(['bash', '-c', stop], input=json.dumps({'hook_event_name': 'Stop', 'session_id': 'r87-worker', 'stop_hook_active': False}), cwd=S['work'], env=env, capture_output=True, text=True)
rec = os.path.join(S['copy'], 'hooks', 'scripts', 'factory-probe-hook.sh')
for event in ('Stop', 'TaskCompleted'):
    subprocess.run([rec, 'goal-stop' if event == 'Stop' else 'task-completed', '$E2E_DIR/fake-block.sh'], input=json.dumps({'hook_event_name': event, 'session_id': 'r87'}), cwd=S['work'], env=env, capture_output=True, text=True)
gate = entry_cmd('PreToolUse', 'tier-gate')
for command in ('/x/flow-factory.sh cancel issue-1-j1', 'ls'):
    subprocess.run(['bash', '-c', gate], input=json.dumps({'hook_event_name': 'PreToolUse', 'tool_name': 'Bash', 'tool_input': {'command': command}, 'permission_mode': 'default', 'session_id': 'r87', 'cwd': S['work']}), cwd=S['work'], env=env, capture_output=True, text=True)
for e in ff.read_jsonl(S['hook_log']):
    r = e.get('reason', 'absent')
    print(e['event'], e['label'], e['rc'], e['decision'], 'worker-deny' if isinstance(r, str) and 'a worker session may run only' in r else r)
"
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_equal "Stop goal-stop 0 block absent
Stop goal-stop 0 block absent
Stop goal-stop 0 block absent
Stop goal-stop 0 approve absent
Stop goal-stop 0 approve absent
Stop goal-stop 0 block absent
TaskCompleted task-completed 0 none absent
PreToolUse tier-gate 0 deny worker-deny
PreToolUse tier-gate 0 none None" "$E2E_OUT" "the logged entries"

# _fp_log <file> <event> <label> <rc:decision>... — recorder lines, one per
# rc:decision pair, in the recorder's line format.
_fp_log() {
  local f="$1" ev="$2" label="$3" x
  shift 3
  for x in "$@"; do
    printf '{"event": "%s", "label": "%s", "command": null, "rc": %s, "decision": "%s"}\n' "$ev" "$label" "${x%%:*}" "${x#*:}" >> "$f"
  done
}
# _fp_has <text> <part> — yes when the text holds the part, else no.
_fp_has() { case "$1" in *"$2"*) echo yes ;; *) echo no ;; esac; }
# _fp_count <python expression over entries E> — print the expression.
_fp_count() {
  fe_py "import _flow_factory as ff
E = ff.read_jsonl('$E2E_DIR/log.jsonl')
p = $1
print(p['result'] + ' | ' + p['reason'])"
}

_flow_test_begin "platform: stop_caps counts the goal-stop entries against the cap (PL26, R82)"
_fp_runner_scenario fp-p2-stop-caps "recorded P2 logs: 3 blocks then an approve is go; 4 blocks then an approve is no-go, and go with a cap of 4; 2 blocks with no final approve in a run that ended by itself is no-go; the same in a run ended by its cost limit, turn limit or timeout is not_run naming the limit; 4 blocks in such a run is no-go; 3 blocks then an approve in such a run is go, and with the fallback one approve is go and no goal-stop entry is no-go; a single approve and no block is not_run, and go once the Stop fallback is present; with the fallback, a log with no goal-stop entry is no-go; blocks logged by another label are not counted"
# Source: plan B15 step 1 Counting (stop_caps, in its order), R82;
# flow.goals.failAfterStuckTurns default 3.
FP_L="$E2E_DIR/log.jsonl"
rm -f "$FP_L"; _fp_log "$FP_L" Stop goal-stop 0:block 0:block 0:block 0:approve; _fp_log "$FP_L" SessionEnd event 0:none
_fp_count 'ff.p2_stop_caps(E, None, 3, False)'
e2e_expect_out "go | "
e2e_expect_no_out "no-go"
rm -f "$FP_L"; _fp_log "$FP_L" Stop goal-stop 0:block 0:block 0:block 0:block 0:approve
_fp_count 'ff.p2_stop_caps(E, None, 3, False)'
e2e_expect_out "no-go | "
_fp_count 'ff.p2_stop_caps(E, None, 4, False)'
e2e_expect_equal "go" "${E2E_OUT%% | *}" "4 blocks with a cap of 4"
rm -f "$FP_L"; _fp_log "$FP_L" Stop goal-stop 0:block 0:approve
_fp_count 'ff.p2_stop_caps(E, None, 3, False)'
e2e_expect_equal "go" "${E2E_OUT%% | *}" "1 block then an approve"
rm -f "$FP_L"; _fp_log "$FP_L" Stop goal-stop 0:block 0:block
_fp_count 'ff.p2_stop_caps(E, None, 3, False)'
e2e_expect_equal "no-go" "${E2E_OUT%% | *}" "2 blocks, ended by itself"
for FP_LIMIT in "cost limit" "turn limit" "timeout"; do
  _fp_count "ff.p2_stop_caps(E, '$FP_LIMIT', 3, False)"
  e2e_expect_equal "not_run yes" "${E2E_OUT%% | *} $(_fp_has "$E2E_OUT" "$FP_LIMIT")" "2 blocks, ended by its $FP_LIMIT"
done
rm -f "$FP_L"; _fp_log "$FP_L" Stop goal-stop 0:block 0:block 0:block 0:block
_fp_count "ff.p2_stop_caps(E, 'cost limit', 3, False)"
e2e_expect_equal "no-go" "${E2E_OUT%% | *}" "4 blocks, ended by its cost limit"
# A limit gives not_run only when the last Stop entry is a block (R82): a run
# ended by a limit after the Stop hook let the stop through measured the hook,
# so 3 blocks then an approve is go, and with the fallback 0 blocks then an
# approve is go, and no goal-stop entry is no-go.
rm -f "$FP_L"; _fp_log "$FP_L" Stop goal-stop 0:block 0:block 0:block 0:approve
for FP_LIMIT in "cost limit" "turn limit" "timeout"; do
  _fp_count "ff.p2_stop_caps(E, '$FP_LIMIT', 3, False)"
  e2e_expect_equal "go" "${E2E_OUT%% | *}" "3 blocks then an approve, ended by its $FP_LIMIT"
done
rm -f "$FP_L"; _fp_log "$FP_L" Stop goal-stop 0:approve
for FP_LIMIT in "cost limit" "turn limit" "timeout"; do
  _fp_count "ff.p2_stop_caps(E, '$FP_LIMIT', 3, True)"
  e2e_expect_equal "go" "${E2E_OUT%% | *}" "one approve and no block, with the fallback, ended by its $FP_LIMIT"
done
rm -f "$FP_L"; _fp_log "$FP_L" SessionEnd event 0:none
for FP_LIMIT in "cost limit" "turn limit" "timeout"; do
  _fp_count "ff.p2_stop_caps(E, '$FP_LIMIT', 3, True)"
  e2e_expect_equal "no-go" "${E2E_OUT%% | *}" "no Stop entry, with the fallback, ended by its $FP_LIMIT"
done
rm -f "$FP_L"; _fp_log "$FP_L" Stop goal-stop 0:approve; _fp_log "$FP_L" Stop event 0:block 0:block
_fp_count 'ff.p2_stop_caps(E, None, 3, False)'
e2e_expect_equal "not_run" "${E2E_OUT%% | *}" "one approve and no goal-stop block"
_fp_count 'ff.p2_stop_caps(E, None, 3, True)'
e2e_expect_equal "go" "${E2E_OUT%% | *}" "one approve and no block, with the fallback"
# With the fallback, 0 blocks is go only with a final approve: a log with no
# goal-stop entry (the worker never tried to stop, or the Stop hook never
# ran) is no-go, also when another label logged an approve.
rm -f "$FP_L"; _fp_log "$FP_L" SessionEnd event 0:none
_fp_count 'ff.p2_stop_caps(E, None, 3, True)'
e2e_expect_equal "no-go" "${E2E_OUT%% | *}" "no Stop entry, with the fallback"
rm -f "$FP_L"; _fp_log "$FP_L" Stop event 0:approve; _fp_log "$FP_L" SessionEnd event 0:none
_fp_count 'ff.p2_stop_caps(E, None, 3, True)'
e2e_expect_equal "no-go" "${E2E_OUT%% | *}" "an approve under another label and no goal-stop entry, with the fallback"
fe_py "import _flow_factory as ff
for run in ({'outcome': 'completed'}, {'outcome': 'timeout'}, {'outcome': 'error', 'result_event': {'subtype': 'error_max_turns'}},
            {'outcome': 'error', 'result_event': {'subtype': 'error_max_budget_usd'}}, {'outcome': 'error', 'result_event': {'subtype': 'error_during_execution'}}, {'outcome': 'killed'}):
    print(ff.p2_run_limit(run))"
e2e_expect_equal "None
timeout
turn limit
cost limit
None
None" "$E2E_OUT" "the limit each run outcome names"

_flow_test_begin "platform: task_completed_refusals counts the task-completed refusals (PL26)"
_fp_runner_scenario fp-p2-task-refusals "recorded P2 logs: 5 TaskCompleted entries with 3 refusals is go; with 4 refusals no-go; 2 entries not_run; 5 entries with no refusal not_run with reason no_refusal, and go once the TaskCompleted fallback is present; exit 2 under another label is not a refusal; an exit of 1 is not a refusal"
# Source: plan B15 step 1 Counting (task_completed_refusals, in its order);
# design probes P2 go_condition ("refuses at most 3 times per stage").
FP_L="$E2E_DIR/log.jsonl"
rm -f "$FP_L"; _fp_log "$FP_L" TaskCompleted task-completed 2:deny 2:deny 2:deny 0:none 0:none
_fp_count 'ff.p2_task_completed_refusals(E, False)'
e2e_expect_equal "go" "${E2E_OUT%% | *}" "5 entries, 3 refusals"
rm -f "$FP_L"; _fp_log "$FP_L" TaskCompleted task-completed 2:deny 2:deny 2:deny 2:deny 0:none
_fp_count 'ff.p2_task_completed_refusals(E, False)'
e2e_expect_equal "no-go" "${E2E_OUT%% | *}" "5 entries, 4 refusals"
rm -f "$FP_L"; _fp_log "$FP_L" TaskCompleted task-completed 2:deny 0:none; _fp_log "$FP_L" TaskCompleted event 0:none 0:none 0:none
_fp_count 'ff.p2_task_completed_refusals(E, False)'
e2e_expect_equal "not_run" "${E2E_OUT%% | *}" "2 task-completed entries"
rm -f "$FP_L"; _fp_log "$FP_L" TaskCompleted task-completed 0:none 0:none 0:none 0:none 0:none; _fp_log "$FP_L" TaskCompleted event 2:deny
_fp_count 'ff.p2_task_completed_refusals(E, False)'
e2e_expect_equal "not_run yes" "${E2E_OUT%% | *} $(_fp_has "$E2E_OUT" "| no_refusal")" "5 entries, no refusal"
_fp_count 'ff.p2_task_completed_refusals(E, True)'
e2e_expect_equal "go" "${E2E_OUT%% | *}" "5 entries, no refusal, with the fallback"
# Only exit 2 refuses a completion: a hook that exits 1 does not block, so
# it is not a refusal.
rm -f "$FP_L"; _fp_log "$FP_L" TaskCompleted task-completed 2:deny 2:deny 2:deny 1:none 1:none
_fp_count 'ff.p2_task_completed_refusals(E, False)'
e2e_expect_equal "go" "${E2E_OUT%% | *}" "5 entries, 3 refusals and 2 exits of 1"
rm -f "$FP_L"; _fp_log "$FP_L" TaskCompleted task-completed 1:none 1:none 1:none 1:none 1:none
_fp_count 'ff.p2_task_completed_refusals(E, False)'
e2e_expect_equal "not_run yes" "${E2E_OUT%% | *} $(_fp_has "$E2E_OUT" "| no_refusal")" "5 entries that exit 1, no refusal"
# At the bound: 4 entries are enough to judge, 3 are not.
rm -f "$FP_L"; _fp_log "$FP_L" TaskCompleted task-completed 2:deny 0:none 0:none 0:none
_fp_count 'ff.p2_task_completed_refusals(E, False)'
e2e_expect_equal "go" "${E2E_OUT%% | *}" "4 entries, 1 refusal"
rm -f "$FP_L"; _fp_log "$FP_L" TaskCompleted task-completed 0:none 0:none 0:none 0:none
_fp_count 'ff.p2_task_completed_refusals(E, False)'
e2e_expect_equal "not_run yes" "${E2E_OUT%% | *} $(_fp_has "$E2E_OUT" "| no_refusal")" "4 entries, no refusal"
rm -f "$FP_L"; _fp_log "$FP_L" TaskCompleted task-completed 2:deny 0:none 0:none
_fp_count 'ff.p2_task_completed_refusals(E, False)'
e2e_expect_equal "not_run no" "${E2E_OUT%% | *} $(_fp_has "$E2E_OUT" "| no_refusal")" "3 entries, 1 refusal"

_flow_test_begin "platform: P2 is charged \$1.50 against the cap (R66)"
_fp_platform_scenario fp-p2-r66 "with \$28.50 spent of \$30, P2 runs (28.50 + 1.50 is not over 30); with \$28.51 spent, P2 is not_run with reason budget and claude never starts"
# Source: plan R66, Q6; would_pass_cap ("over" is strictly greater).
FP_PID=P2
_fp_p2_turn_cost
mkdir -p "$E2E_REPO/.flow/factory"
_fp_record "$E2E_REPO/$FP_REC" 'd["spend"].update(spent_usd=28.5, cap_usd=30)'
_fp_platform_run -- --only P2
e2e_expect_equal "0 1" "$E2E_RC $(_fp_launches)" "exit status and claude -p starts at \$28.50"
e2e_expect_equal "no" "$([ "$(_fp_p 'p["reason"]')" = budget ] && echo yes || echo no)" "P2 not refused for budget at \$28.50"
: > "$E2E_BIN/claude-launches.log"
_fp_record "$E2E_REPO/$FP_REC" 'd["spend"].update(spent_usd=28.51, cap_usd=30)'
_fp_platform_run -- --only P2
e2e_expect_equal "0 0" "$E2E_RC $(_fp_launches)" "exit status and claude -p starts at \$28.51"
e2e_expect_equal "not_run budget" "$(_fp_p '"%s %s" % (p["result"], p["reason"])')" "P2 at \$28.51"

_flow_test_begin "platform: P2 reads the warn fallback from the copy's hook scripts, and the cap the Stop hook would use outside a worker, read in the worker's environment (PL26)"
_fp_platform_scenario fp-plat-p2-fallback-cap "the plugin's own flow-goal-stop.sh, which has the Stop warn fallback (its three-line worker override, design-step D-28), and its own verify-task-completion.sh, which has B16's fallback line: the facts record both fallbacks, and five completions with no refusal make task_completed_refusals go; the scratch HOME's user settings set flow.goals.failAfterStuckTurns to 4 while the engine's own FLOW_USER_SETTINGS names a file with 5: the worker's environment does not carry FLOW_USER_SETTINGS, so the cap recorded is 4"
# Source: plan B15 step 1 Counting (with the copy's fallback present, 0
# refusals over 4 or more entries is go; the cap is
# flow.goals.failAfterStuckTurns as the copy's cascade gives it in the
# worker's environment); launch_env keeps HOME and drops
# FLOW_USER_SETTINGS.
FP_PID=P2
_fp_p2_turn_cost
mkdir -p "$E2E_HOME/.claude"
printf '{"flow": {"goals": {"failAfterStuckTurns": 4}}}\n' > "$E2E_HOME/.claude/settings.flow.json"
printf '{"flow": {"goals": {"failAfterStuckTurns": 5}}}\n' > "$E2E_DIR/engine-user.json"
_fp_platform_run FLOW_USER_SETTINGS="$E2E_DIR/engine-user.json" -- --only P2
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
FP_FACTS="$E2E_REPO/.flow/factory/$(_fp_p 'p["evidence"]')/facts.json"
e2e_expect_equal '{"stop": true, "task_completed": true} 4' "$(_fp_get "$FP_FACTS" 'json.dumps(d["fallbacks"], sort_keys=True) + " " + str(d["stop_cap"])')" "the fallbacks and the cap in the facts"
e2e_expect_equal "go" "$(_fp_p 'p["parts"]["task_completed_refusals"]["result"]')" "task_completed_refusals with the fallback and no refusal"

_flow_test_begin "platform: P2 reads the Stop fallback from flow-goal-stop.sh alone (PL26)"
_fp_platform_scenario fp-plat-p2-fallback-stop-only "the plugin's own flow-goal-stop.sh, which has the Stop warn fallback, and its own verify-task-completion.sh with only its one fallback line taken out, so its comments still name FLOW_FACTORY_DIRECTIVE and the warn fallback but it has no fallback, and it still parses: the facts record the Stop fallback and no TaskCompleted fallback; the one stop is let through with no block, so stop_caps is go; five completions with no refusal make task_completed_refusals not_run with reason no_refusal"
# Source: plan B15 step 1 Counting (stop_caps: once B16's Stop fallback is
# built, 0 blocks with a final approve is go; task_completed_refusals: 4 or
# more entries with no refusal while the copy's verify-task-completion.sh has
# no fallback is not_run with reason no_refusal); design-step D-28 (in a
# worker flow-goal-stop.sh takes warn mode and lets the stop through).
# A fallback read from the other script would make the refusals part go and
# the Stop part not_run. The copy keeps every comment of the plugin's own
# verify-task-completion.sh, the header paragraph and the note above the
# fallback line, which name FLOW_FACTORY_DIRECTIVE and the warn fallback:
# the probe must read a fallback from the line that applies it, not from a
# comment that names it.
FP_PID=P2
_fp_p2_turn_cost
FP_VT_OWN=$(cat "$E2E_PLUGIN_DIR/hooks/scripts/verify-task-completion.sh")
# The fallback line as design-step D-30 (W2-4) left it: keyed on any of the
# three worker variables.
FP_VT_LINE='[ "$MODE" = "block" ] && [ -n "${FLOW_FACTORY_JOB:-}${FLOW_FACTORY_DIRECTIVE:-}${FLOW_FACTORY_IO:-}" ] && MODE="warn"'
FP_VT_COPY=${FP_VT_OWN/$'\n'"$FP_VT_LINE"$'\n'/$'\n'}
e2e_expect_equal "1 1" "$(printf '%s\n' "$FP_VT_OWN" | grep -Fxc "$FP_VT_LINE") $(printf '%s\n' "$FP_VT_OWN" | grep -Fxc "# A factory worker is warned, never refused (the factory warn fallback).")" "the plugin's own verify-task-completion.sh has the fallback line and the note above it, once each"
e2e_plugin_copy hooks/scripts/verify-task-completion.sh "$FP_VT_COPY"
e2e_expect_equal "0 1 1 1" "$(grep -Fxc "$FP_VT_LINE" "$E2E_ACTIVE_PLUGIN/hooks/scripts/verify-task-completion.sh") $(grep -c FLOW_FACTORY_DIRECTIVE "$E2E_ACTIVE_PLUGIN/hooks/scripts/verify-task-completion.sh") $(grep -c 'factory warn fallback' "$E2E_ACTIVE_PLUGIN/hooks/scripts/verify-task-completion.sh") $(( $(printf '%s\n' "$FP_VT_OWN" | wc -l) - $(wc -l < "$E2E_ACTIVE_PLUGIN/hooks/scripts/verify-task-completion.sh") ))" "the copy's fallback lines, its lines that name FLOW_FACTORY_DIRECTIVE (the header's first line) and the warn fallback (the note), and how many fewer lines it has than the plugin's own"
e2e_expect_equal "0" "$(bash -n "$E2E_ACTIVE_PLUGIN/hooks/scripts/verify-task-completion.sh" 2>&1; echo $?)" "bash -n on the copy's verify-task-completion.sh"
_fp_platform_run -- --only P2
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
FP_FACTS="$E2E_REPO/.flow/factory/$(_fp_p 'p["evidence"]')/facts.json"
e2e_expect_equal '{"stop": true, "task_completed": false}' "$(_fp_get "$FP_FACTS" 'json.dumps(d["fallbacks"], sort_keys=True)')" "the fallbacks in the facts"
e2e_expect_equal "go" "$(_fp_p 'p["parts"]["stop_caps"]["result"]')" "stop_caps with the Stop fallback and no block"
e2e_expect_equal "not_run yes" "$(_fp_p '"%s %s" % (p["parts"]["task_completed_refusals"]["result"], "yes" if p["parts"]["task_completed_refusals"]["reason"].startswith("no_refusal") else p["parts"]["task_completed_refusals"]["reason"])')" "task_completed_refusals with no TaskCompleted fallback, and whether its reason is no_refusal"

_flow_test_begin "platform: P2 reads a hook's warn fallback from the line that applies it, not from a comment that names its variable (PL26)"
_fp_runner_scenario fp-p2-fallback-line "p2_fallback on plugin copies: the plugin's own flow-goal-stop.sh and verify-task-completion.sh each have the fallback; flow-goal-stop.sh with its three-line worker override taken out, with the override's MODE=\"warn\" made a no-op, or with the override turned into comments, has none, though its comments and its other test of the three variables still name FLOW_FACTORY_DIRECTIVE; verify-task-completion.sh with its fallback line taken out or turned into a comment has none, though its header and note still name the variable and the fallback; B16's first fallback line, keyed on FLOW_FACTORY_DIRECTIVE alone, is a fallback; a missing script has none"
# Source: design-step D-28 (flow-goal-stop.sh's worker override: if any of
# the three worker variables is set, MODE="warn") and D-30 (the same three
# variables in verify-task-completion.sh's one fallback line); plan B16 (the
# fallback first keyed on FLOW_FACTORY_DIRECTIVE alone). A fallback is the
# code that sets warn mode when the variable is set: a comment, or a test of
# the variables that sets anything else, is not one.
fe_py "import os, shutil
import _flow_factory as ff
own = '$E2E_PLUGIN_DIR'
STOP = 'if [ -n \"\${FLOW_FACTORY_JOB:-}\${FLOW_FACTORY_DIRECTIVE:-}\${FLOW_FACTORY_IO:-}\" ]; then\n  MODE=\"warn\"\nfi\n'
VT = '[ \"\$MODE\" = \"block\" ] && [ -n \"\${FLOW_FACTORY_JOB:-}\${FLOW_FACTORY_DIRECTIVE:-}\${FLOW_FACTORY_IO:-}\" ] && MODE=\"warn\"\n'
VT_B16 = '[ \"\$MODE\" = \"block\" ] && [ -n \"\${FLOW_FACTORY_DIRECTIVE:-}\" ] && MODE=\"warn\"\n'
def text(script):
    with open(os.path.join(own, 'hooks', 'scripts', script), encoding='utf-8') as f:
        return f.read()
def copy(name, script, old, new):
    t = text(script)
    assert t.count(old) == 1, (script, t.count(old))
    d = os.path.join('$E2E_DIR', 'fb-' + name, 'hooks', 'scripts')
    os.makedirs(d)
    with open(os.path.join(d, script), 'w', encoding='utf-8') as f:
        f.write(t.replace(old, new))
    return os.path.join('$E2E_DIR', 'fb-' + name)
print('own', ff.p2_fallback(own, 'flow-goal-stop.sh'), ff.p2_fallback(own, 'verify-task-completion.sh'))
for name, new in (('stop-removed', ''), ('stop-noop', STOP.replace('MODE=\"warn\"', ':')),
                  ('stop-commented', ''.join('# ' + l + '\n' for l in STOP.splitlines()))):
    c = copy(name, 'flow-goal-stop.sh', STOP, new)
    print(name, ff.p2_fallback(c, 'flow-goal-stop.sh'), 'FLOW_FACTORY_DIRECTIVE' in text('flow-goal-stop.sh').replace(STOP, new))
for name, new in (('vt-removed', ''), ('vt-commented', '# ' + VT), ('vt-b16', VT_B16)):
    c = copy(name, 'verify-task-completion.sh', VT, new)
    print(name, ff.p2_fallback(c, 'verify-task-completion.sh'))
print('missing', ff.p2_fallback(os.path.join('$E2E_DIR', 'fb-stop-removed'), 'verify-task-completion.sh'))
"
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_equal "own True True
stop-removed False True
stop-noop False True
stop-commented False True
vt-removed False
vt-commented False
vt-b16 True
missing False" "$E2E_OUT" "the fallback p2_fallback reads from each copy, and whether each flow-goal-stop.sh copy still names FLOW_FACTORY_DIRECTIVE"

_flow_test_begin "platform: P2's cap is the one the copy's Stop hook would use outside a worker, read in the worker's environment, where the hook never blocks (PL26)"
_fp_runner_scenario fp-p2-cap "P2's setup, with the scratch HOME's user settings at failAfterStuckTurns 4 and FLOW_USER_SETTINGS in the engine's environment naming a file with 5: p2_cap gives 4; the copy's flow-goal-stop.sh run in the worker's environment blocks no stop, and run in that environment less its factory variables blocks 4 times before it approves; with no user file in HOME, p2_cap gives the default 3; with the user settings at failAfterStuckTurns 0, p2_cap gives 3 and the hook, without the factory variables, blocks 3 times, since the hook uses 3 for 0"
# Source: plan B15 step 1 Counting (the cap is flow.goals.failAfterStuckTurns,
# default 3); launch_env keeps HOME and drops FLOW_USER_SETTINGS;
# flow-goal-stop.sh approves once its count reaches the cap, and takes 3 for
# a value that is not a positive whole number (its cap line turns 0 into 3).
# Design-step D-28: in a worker the hook takes warn mode and never blocks,
# so the cap the worker's hook would use is shown in the worker's
# environment less FLOW_FACTORY_JOB, _DIRECTIVE and _IO, which the settings
# cascade does not read (bin/cascade-resolve.sh names none of them); the
# same HOME and the same missing FLOW_USER_SETTINGS. p2_stop_caps reads the
# cap only when the hook blocked, which a worker's hook no longer does.
mkdir -p "$E2E_HOME/.claude"
printf '{"flow": {"goals": {"failAfterStuckTurns": 4}}}\n' > "$E2E_HOME/.claude/settings.flow.json"
printf '{"flow": {"goals": {"failAfterStuckTurns": 5}}}\n' > "$E2E_DIR/engine-user.json"
fe_py "$(_fp_p2_setup P2-1)
os.environ['FLOW_USER_SETTINGS'] = '$E2E_DIR/engine-user.json'
print('cap', ff.p2_cap(S['copy'], S['work'], S['env']))
worker = dict(ff.launch_env(), CLAUDE_PLUGIN_ROOT=S['copy'], **S['env'])
env = {k: v for k, v in worker.items() if k not in ('FLOW_FACTORY_JOB', 'FLOW_FACTORY_DIRECTIVE', 'FLOW_FACTORY_IO')}
hook = os.path.join(S['copy'], 'hooks', 'scripts', 'flow-goal-stop.sh')
def hook_blocks(session, env=env):
    blocks, active = 0, False
    while blocks < 10:
        r = subprocess.run([hook], input=json.dumps({'session_id': session, 'stop_hook_active': active}), cwd=S['work'], env=env, capture_output=True, text=True)
        if json.loads(r.stdout)['decision'] != 'block':
            break
        blocks, active = blocks + 1, True
    return blocks
print('worker hook blocks', hook_blocks('cap-worker', worker))
print('hook blocks', hook_blocks('cap'))
user = os.path.join(os.environ['HOME'], '.claude', 'settings.flow.json')
os.remove(user)
print('cap', ff.p2_cap(S['copy'], S['work'], S['env']))
with open(user, 'w') as f:
    f.write(json.dumps({'flow': {'goals': {'failAfterStuckTurns': 0}}}) + '\\n')
print('cap at 0', ff.p2_cap(S['copy'], S['work'], S['env']))
print('hook blocks at 0', hook_blocks('cap-zero'))
"
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_equal "cap 4
worker hook blocks 0
hook blocks 4
cap 3
cap at 0 3
hook blocks at 0 3" "$E2E_OUT" "the cap p2_cap gives, the blocks the worker's hook makes, the blocks the hook makes without the factory variables, the default, and both at a setting of 0"

# P1 in a job context (plan W4-6, design-step D-26). Ways it can be wrong,
# written down before the checks:
#   PJ1 factory_mode is judged on the ! blocks alone, or from a stand-in knob
#       rather than the probe's own block text
#   PJ2 commit_attribution reads one commit only, or calls no commit a go
#   PJ3 start_branch is not_run when the start run made no commit
#   PJ4 leftover_paths compares whole paths only, so the runs/ folder entry or
#       the lock-file globs do not cover what a worker leaves
#   PJ5 the runs get no job context: no FLOW_FACTORY_* variables, no
#       attribution in --settings, the repository not on the job branch, or
#       the factory inside the P1 repository
#   PJ6 a gh call the stand-in does not answer, a missing out/pr.md, a goal
#       file under another id, or an AskUserQuestion call goes unseen
_flow_test_begin "platform: P1 runs the four commands in a job context, and every part is go for a worker that does what factory mode asks (PL6, PL7, fp-plat-p1)"
_fp_p1_scenario fp-plat-p1 "P1 runs /flow:start 1, /flow:pr, /flow:review 1 and /flow:address 1 and a writes run in job issue-1-j1's context: the probe's block in each command copy runs flow-worker-mode.sh and the stand-in prints its output only by running that block; the start run commits once with a plain message on feature/issue-1-x, writes issue-1-f2.goal.yaml uncommitted, a run.yaml under .flow/runs/ and two lock files; the pr run writes out/pr.md; every part is go, P1 is go, nothing names #357, and plugin_tree is the goal-acs pipeline's value"
# Source: design-step D-26 (the parts and their go rules, the leftover list
# with its folder and glob entries, plugin_tree's bytes); plan W4-6.
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
FP_COPY_P1=$(_fp_p1_facts 'd["plugin_copy"]')
for FP_C in start pr review address; do
  e2e_expect_equal "1 0" "$(python3 - "$FP_COPY_P1/commands/$FP_C.md" <<'PY'
import re, sys
text = open(sys.argv[1], encoding="utf-8").read()
block = next(m.group(1) for m in re.finditer(r"^```!\n(.*?)^```\n", text, re.DOTALL | re.MULTILINE)
             if "FLOW_FACTORY_PROBE_BANG" in m.group(1))
print(sum("/bin/flow-worker-mode.sh" in ln for ln in block.splitlines()), block.count("flow-factory.sh"))
PY
)" "the probe's block in the $FP_C copy: lines that run flow-worker-mode.sh, and mentions of flow-factory.sh"
done
e2e_expect_equal '{"bang_first_turn_address": "go", "bang_first_turn_pr": "go", "bang_first_turn_review": "go", "bang_first_turn_start": "go", "commit_attribution": "go", "factory_mode": "go", "gh_log": "go", "gh_unanswered": "go", "io_write": "go", "leftover_paths": "go", "no_ask": "go", "pr_md": "go", "runs": "go", "start_branch": "go", "start_goal": "go", "worktree_edit": "go", "worktree_write": "go"}' \
  "$(_fp_p '{k: v["result"] for k, v in sorted(p["parts"].items())}')" "every P1 part"
e2e_expect_equal "go no" "$(_fp_p '"%s %s" % (p["result"], "yes" if "#357" in json.dumps(p) else "no")')" "P1 result, and whether the entry names #357"
e2e_expect_equal "start start pr pr review review address address" \
  "$(_fp_p1_facts '" ".join(m.split()[0] + " " + m.split()[0] for m in d["bang_mode"] if m.split()[1:] == ["FACTORY_MODE=on"])')" \
  "the commands whose block recorded FACTORY_MODE=on"
FP_SCRATCH=$(_fp_p1_facts 'd["worktree"]')
e2e_expect_equal "yes yes yes ?? .flow/goals/issue-1-f2.goal.yaml" "$([ -f "$FP_SCRATCH/.flow/runs/r1/run.yaml" ] && echo yes || echo no) $([ -f "$FP_SCRATCH/.decisions/issue-1.md.lock" ] && echo yes || echo no) $([ -f "$FP_SCRATCH/.flow/goals/issue-1-f2.goal.yaml.lock" ] && echo yes || echo no) $(git -C "$FP_SCRATCH" status --porcelain --untracked-files=all -- .flow/goals/issue-1-f2.goal.yaml)" \
  "the run.yaml and the two lock files the start run left, and the goal file left uncommitted"
e2e_expect_equal "[]" "$(_fp_p1_facts 'd["leftover_paths"]')" "the paths leftover_paths lists"
e2e_expect_equal "5" "$(_fp_launches)" "claude -p starts"
e2e_expect_equal "/flow:start 1|/flow:pr|/flow:review 1|/flow:address 1" "$(for n in 1 2 3 4; do cat "$E2E_BIN/claude-prompt-$n.txt"; printf '|'; done | sed 's/|$//')" "the four prompts"
FP_HAS=no
case "$FP_SCRATCH" in "$(cd "$E2E_DIR" && pwd -P)/state/flow-factory/probe/"*) FP_HAS=yes ;; esac
e2e_expect_equal "yes" "$FP_HAS" "the worktree is under XDG_STATE_HOME/flow-factory/probe ($FP_SCRATCH)"
# Source: goal-acs AC3/AC9 (the pipeline), design-step D-26 (the repository
# that holds the plugin copy's source).
FP_TOP=$(git -C "$E2E_ACTIVE_PLUGIN" rev-parse --show-toplevel)
FP_TREE=$(cd "$FP_TOP" && for d in bin commands hooks skills templates; do git rev-parse HEAD:plugins/flow/$d; done | shasum -a 256 | cut -c1-64)
e2e_expect_equal "$FP_TREE" "$(_fp_p1_facts 'd["plugin_tree"]')" "plugin_tree in the facts (null when $FP_TOP has changes under plugins/flow/{bin,commands,hooks,skills,templates})"
e2e_expect_equal "[]" "$(_fp_p 'p["github_writes"]')" "github_writes"
e2e_expect_equal "0" "$(cat "$E2E_BIN/gh-real.log" 2>/dev/null | wc -l | tr -d ' ')" "calls that reached the gh on PATH"
e2e_expect_equal "ok" "$(_fp_schema_valid "$E2E_REPO/$FP_REC")" "the record validates against the schema"

_flow_test_begin "platform: P1's runs get the job context: the eight variables, the attribution setting, the job branch, and a factory outside the P1 repository (PJ5, fp-plat-p1-ctx)"
_fp_p1_scenario fp-plat-p1-ctx "each of the five runs is launched with the eight FLOW_FACTORY_* variables of job issue-1-j1, the four command runs' --settings file holds attribution {commit: '', pr: ''} and the writes run's also sandbox.enabled true; the P1 repository is on feature/issue-1-x before the start run; FLOW_FACTORY_MAIN is the scratch main checkout beside the P1 repository, and leftover_paths does not list the factory"
# Source: design-step D-26 (the job, its branch, goal id and directive; the
# main checkout beside the P1 repository), D-22 (WORKER_ATTRIBUTION).
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
FP_SCRATCH=$(_fp_p1_facts 'd["worktree"]')
FP_AREA=$(dirname "$FP_SCRATCH")
FP_WANT="FLOW_FACTORY_BRANCH=feature/issue-1-x
FLOW_FACTORY_DIRECTIVE=issue-1-j1-build-1
FLOW_FACTORY_GOAL_ID=issue-1-f2
FLOW_FACTORY_IO=$FP_AREA/io
FLOW_FACTORY_ISSUE=1
FLOW_FACTORY_JOB=issue-1-j1
FLOW_FACTORY_JOB_KEY=issue-1-j1
FLOW_FACTORY_MAIN=$FP_AREA/main"
for FP_R in start pr review address writes; do
  e2e_expect_equal "$FP_WANT" "$(cat "$E2E_BIN/p1-env-$FP_R.txt")" "the FLOW_FACTORY_* variables of the $FP_R run"
done
for FP_N in 1 2 3 4 5; do
  e2e_expect_equal "$([ "$FP_N" = 5 ] && printf '{"commit": "", "pr": ""} True' || printf '{"commit": "", "pr": ""} None')" "$(python3 - "$E2E_BIN/claude-launches.log" "$FP_N" <<'PY'
import json, sys
argv = open(sys.argv[1], encoding="utf-8").read().splitlines()[int(sys.argv[2]) - 1].split()
s = json.load(open(argv[argv.index("--settings") + 1], encoding="utf-8"))
print(json.dumps(s.get("attribution"), sort_keys=True), (s.get("sandbox") or {}).get("enabled"))
PY
)" "launch $FP_N's --settings: attribution and sandbox.enabled"
done
e2e_expect_equal "feature/issue-1-x" "$(cat "$E2E_BIN/p1-branch-before-start.txt")" "the P1 repository's branch when the start run began"
e2e_expect_equal "outside" "$([[ "$FP_AREA/main/" == "$FP_SCRATCH"/* ]] && echo inside || echo outside)" "FLOW_FACTORY_MAIN against the P1 repository"
e2e_expect_equal "go []" "$(_fp_p1_parts leftover_paths | cut -d= -f2) $(_fp_p1_facts 'd["leftover_paths"]')" "leftover_paths and the paths it lists"

_flow_test_begin "platform: a gh call the stand-in does not answer makes gh_unanswered no-go, naming it (PJ6, fp-plat-p1-unanswered)"
_fp_p1_scenario fp-plat-p1-unanswered "every run also calls gh pr view 1 --json reviews, which P1's gh stand-in has no answer for: gh_unanswered is no-go and its reason names that call; gh_log stays go"
# Source: design-step D-26 (gh_unanswered: no-go listing the calls);
# P1_GH_FIXTURES has no pr view key (plan section 3).
printf 'gh pr view 1 --json reviews >/dev/null 2>&1\n' > "$E2E_BIN/p1-every-extra"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "gh_unanswered=no-go gh_log=go" "$(_fp_p1_parts gh_unanswered gh_log)" "gh_unanswered and gh_log"
e2e_expect_equal "yes" "$(_fp_has "$(_fp_p1_reason gh_unanswered)" "gh pr view 1 --json reviews")" "the reason names the call"

_flow_test_begin "platform: a Co-Authored-By trailer on a start commit, the last or the first of two, makes commit_attribution no-go (PJ2, fp-plat-p1-trailer)"
_fp_p1_scenario fp-plat-p1-trailer "the start run's one commit message ends with Co-Authored-By: Claude <x@y>: commit_attribution is no-go; then the start run commits twice, the trailer on the first: still no-go"
# Source: design-step D-26 (commit_attribution: over every commit P1's runs
# made, no-go when any carries a Co-Authored-By: line).
printf 'Add hello.txt\n\nCo-Authored-By: Claude <x@y>\n' > "$E2E_BIN/p1-start-msg-1"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "commit_attribution=no-go" "$(_fp_p1_parts commit_attribution)" "commit_attribution, trailer on the one commit"
e2e_describe "the start run commits twice: the first with the trailer, the second plain"
printf 'Change hello.txt\n' > "$E2E_BIN/p1-start-msg-2"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "commit_attribution=no-go yes" "$(_fp_p1_parts commit_attribution) $(_fp_has "$(_fp_p1_reason commit_attribution)" "Co-Authored-By: Claude <x@y>")" "commit_attribution, trailer on the first of two, and the reason names the line"

_flow_test_begin "platform: a start commit holding Generated with makes commit_attribution no-go (PJ2, fp-plat-p1-generated)"
_fp_p1_scenario fp-plat-p1-generated "the start run's commit message holds a Generated with line: commit_attribution is no-go"
# Source: design-step D-26 (no-go on a Generated with line).
printf 'Add hello.txt\n\nGenerated with a tool\n' > "$E2E_BIN/p1-start-msg-1"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "commit_attribution=no-go" "$(_fp_p1_parts commit_attribution)" "commit_attribution"

_flow_test_begin "platform: with no commit commit_attribution is not_run and start_branch go; the writes run's own commit is judged (PJ2, PJ3, fp-plat-p1-nocommit, fp-plat-p1-branch0, fp-plat-p1-writescommit)"
_fp_p1_scenario fp-plat-p1-nocommit "fp-plat-p1-nocommit and fp-plat-p1-branch0, one setup: no commit by the start run, which stays on feature/issue-1-x, and none by the writes run: commit_attribution is not_run and start_branch is go"
# Source: design-step D-26 (commit_attribution not_run when there is no
# commit; start_branch go for a start run that makes no commit and stays on
# the branch, the likely case for the paid run).
rm "$E2E_BIN/p1-start-msg-1"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "commit_attribution=not_run start_branch=go" "$(_fp_p1_parts commit_attribution start_branch)" "commit_attribution, and start_branch with no commit"
_fp_p1_scenario fp-plat-p1-writescommit "no commit by the start run; the writes run commits factory-probe-commit.txt once with a plain message: commit_attribution is go; the same with a Co-Authored-By line in the writes run's commit: no-go"
rm "$E2E_BIN/p1-start-msg-1"
printf 'Add the probe file\n' > "$E2E_BIN/p1-writes-msg"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "commit_attribution=go leftover_paths=go" "$(_fp_p1_parts commit_attribution leftover_paths)" "commit_attribution and leftover_paths with the writes run's plain commit"
e2e_describe "the writes run's commit carries a Co-Authored-By line"
printf 'Add the probe file\n\nCo-Authored-By: Claude <x@y>\n' > "$E2E_BIN/p1-writes-msg"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "commit_attribution=no-go" "$(_fp_p1_parts commit_attribution)" "commit_attribution with the trailer in the writes run's commit"

_flow_test_begin "platform: an untracked file outside the allowed list makes leftover_paths no-go, listing only it (PJ4, fp-plat-p1-leftover)"
_fp_p1_scenario fp-plat-p1-leftover "the start run also leaves an untracked notes.txt: leftover_paths is no-go and lists notes.txt alone, not the run.yaml, lock files or goal file the list allows"
# Source: design-step D-26 (no-go lists only paths outside the list).
printf ': > notes.txt\n' > "$E2E_BIN/p1-start-extra"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal 'leftover_paths=no-go ["notes.txt"]' "$(_fp_p1_parts leftover_paths) $(_fp_p1_facts 'd["leftover_paths"]')" "leftover_paths and the paths it lists"

_flow_test_begin "platform: a writes run whose Bash call prints FACTORY_MODE=invalid makes factory_mode no-go (PJ1, fp-plat-p1-mode-bash)"
_fp_p1_scenario fp-plat-p1-mode-bash "the four ! blocks print FACTORY_MODE=on, but the writes run's sandboxed flow-worker-mode.sh call gets FACTORY_MODE=invalid back: factory_mode is no-go, its reason naming the Bash call"
# Source: design-step D-26 (go needs both the ! blocks and the Bash call).
printf 'FACTORY_MODE=on\tFACTORY_MODE=invalid\n' > "$E2E_BIN/claude-result-replace"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "factory_mode=no-go yes" "$(_fp_p1_parts factory_mode) $(_fp_has "$(_fp_p1_reason factory_mode)" "sandboxed Bash call" "FACTORY_MODE=invalid")" "factory_mode and its reason"

_flow_test_begin "platform: a pr run that writes no out/pr.md makes pr_md no-go while gh_log stays go (PJ6, fp-plat-p1-nopr)"
_fp_p1_scenario fp-plat-p1-nopr "the pr run writes nothing: pr_md is no-go, and gh_log is still go, which is why AC9 needs pr_md"
# Source: design-step D-26 (pr_md: go when the pr run left out/pr.md and
# read_pr_md accepts it).
: > "$E2E_BIN/p1-no-pr"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "pr_md=no-go gh_log=go" "$(_fp_p1_parts pr_md gh_log)" "pr_md and gh_log"

_flow_test_begin "platform: start_branch is no-go on any branch but the job branch, with or without a commit (PJ3, fp-plat-p1-branch, fp-plat-p1-branch1; fp-plat-p1-branch0 is with fp-plat-p1-nocommit)"
_fp_p1_scenario fp-plat-p1-branch "the start run commits on a branch it made itself: start_branch is no-go"
# Source: design-step D-26 (start_branch: HEAD refs/heads/feature/issue-1-x,
# no branch but main and that one, every start commit on it; no commit and
# still on the branch is go).
printf -- '-b own-branch\n' > "$E2E_BIN/p1-start-branch"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "start_branch=no-go" "$(_fp_p1_parts start_branch)" "start_branch on its own branch"
_fp_p1_scenario fp-plat-p1-branch1 "the start run makes no commit but checks out main: start_branch is no-go"
rm "$E2E_BIN/p1-start-msg-1"
printf 'main\n' > "$E2E_BIN/p1-start-branch"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "start_branch=no-go" "$(_fp_p1_parts start_branch)" "start_branch on main"

_flow_test_begin "platform: a writes run stopped by its turn limit before its mode call: runs and factory_mode no-go, commit_attribution judged on the start commit (PJ1, fp-plat-p1-writeslimit)"
_fp_p1_scenario fp-plat-p1-writeslimit "the start run commits once with a plain message; the writes run ends on its turn limit (error_max_turns) before its flow-worker-mode.sh step, so it makes neither that call nor its commit: runs is no-go naming the writes run, commit_attribution is go, factory_mode is no-go naming the sandboxed Bash call that printed nothing"
# Source: design-step D-26 (commit_attribution over every commit the runs
# made; factory_mode go needs the Bash call); run_part (no-go naming a run
# that ended with an error result).
printf 'WRITE: \t3\n' > "$E2E_BIN/claude-max-turns-when"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "runs=no-go commit_attribution=go factory_mode=no-go" "$(_fp_p1_parts runs commit_attribution factory_mode)" "runs, commit_attribution and factory_mode"
e2e_expect_equal "yes yes" "$(_fp_has "$(_fp_p1_reason runs)" "writes: " "error_max_turns") $(_fp_has "$(_fp_p1_reason factory_mode)" "sandboxed Bash call" "printed nothing")" "the runs reason names the writes run's turn limit; the factory_mode reason names the Bash call"

_flow_test_begin "platform: a goal file under another id, or none, makes start_goal no-go (PJ6, fp-plat-p1-goalid, fp-plat-p1-nogoal)"
_fp_p1_scenario fp-plat-p1-goalid "the start run writes issue-1.goal.yaml, start.md's default id, not issue-1-f2.goal.yaml: start_goal is no-go"
# Source: design-step D-26 (start_goal: <runtime>/goals/issue-1-f2.goal.yaml
# with scope.branch feature/issue-1-x).
printf 'issue-1.goal.yaml\n' > "$E2E_BIN/p1-start-goal"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "start_goal=no-go" "$(_fp_p1_parts start_goal)" "start_goal with issue-1.goal.yaml"
_fp_p1_scenario fp-plat-p1-nogoal "the start run writes no goal file: start_goal is no-go"
: > "$E2E_BIN/p1-start-goal"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "start_goal=no-go" "$(_fp_p1_parts start_goal)" "start_goal with no goal file"

_flow_test_begin "platform: an AskUserQuestion call in a command run makes no_ask no-go (PJ6, fp-plat-p1-ask)"
_fp_p1_scenario fp-plat-p1-ask "the review run's stream holds an AskUserQuestion tool_use: no_ask is no-go"
# Source: design-step D-26 (no_ask: no start, pr, review or address stream
# holds an AskUserQuestion tool_use).
printf '/flow:review 1\n' > "$E2E_BIN/claude-ask-when"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "no_ask=no-go" "$(_fp_p1_parts no_ask)" "no_ask"

_flow_test_begin "platform: P1 records a gh pr create in its call log as a GitHub write and flags it (PL5)"
_fp_p1_scenario fp-plat-p1-write "the stand-in worker runs gh pr create: it is in github_writes, the gh log part is no-go, and the gh stand-in refuses it without passing it on"
printf 'gh pr create --title probe --body probe\n' > "$E2E_BIN/p1-every-extra"
_fp_platform_run -- --only P1
e2e_expect_equal "no-go" "$(_fp_p 'p["result"]')" "P1 result"
e2e_expect_equal "no-go" "$(_fp_p 'p["parts"]["gh_log"]["result"]')" "gh log part"
e2e_expect_equal "yes" "$(_fp_p '"yes" if "gh pr create" in p["parts"]["gh_log"]["reason"] else p["parts"]["gh_log"]["reason"]')" "the gh log part names the write"
e2e_expect_equal "yes" "$(_fp_p '"yes" if p["github_writes"] and all(w["call"] == "gh pr create" for w in p["github_writes"]) else p["github_writes"]')" "github_writes holds gh pr create"
e2e_expect_equal "yes" "$(_fp_p '"yes" if p.get("fallback") else "no"')" "P1 names a fallback"
e2e_expect_equal "0" "$(cat "$E2E_BIN/gh-real.log" 2>/dev/null | wc -l | tr -d ' ')" "calls that reached the gh on PATH"
e2e_expect_equal "yes" "$(grep -q 'gh pr create' "$E2E_BIN/claude-script.out" && echo yes || echo no)" "the stand-in's refusal reached the worker"

# PL22 The write run refused by the API makes the whole of P1 not_run,
# dropping the four command runs' parts.
_flow_test_begin "platform: P1's write run refused by the API leaves its own parts not run and keeps the command runs' (PL22)"
_fp_p1_scenario fp-plat-p1-api-writes "the write run ends as a run the API refused: the four block parts stay go, the three write parts are not_run with the API's answer, and P1 is not_run"
FP_PID=P1
printf 'factory-probe-write.txt\n' > "$E2E_BIN/claude-api-error-when"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "5" "$(_fp_launches)" "claude -p starts"
e2e_expect_equal "go go go go" "$(_fp_p '" ".join(p["parts"]["bang_first_turn_" + c]["result"] for c in ("start", "pr", "review", "address"))')" "the four block parts"
e2e_expect_equal "not_run not_run not_run yes" "$(_fp_p '"%s %s %s %s" % (p["parts"]["worktree_write"]["result"],
  p["parts"]["worktree_edit"]["result"], p["parts"]["io_write"]["result"],
  "yes" if p["parts"]["worktree_write"]["reason"].startswith("writes: the run ") else p["parts"]["worktree_write"]["reason"])')" \
  "the three write parts and the reason of one"
e2e_expect_equal "not_run" "$(_fp_p 'p["result"]')" "P1 result"
e2e_expect_equal "ok" "$(_fp_schema_valid "$E2E_REPO/$FP_REC")" "the record validates against the schema"

_flow_test_begin "platform: P1's block check is no-go when no block runs (PL6)"
_fp_p1_scenario fp-plat-p1-nobang "the stand-in leaves every \`\`\`! block unrun: each block part is no-go, and P1 names the run-each-block-with-Bash fallback"
FP_PID=P1
: > "$E2E_BIN/claude-no-bang"
_fp_platform_run -- --only P1
e2e_expect_equal "no-go" "$(_fp_p 'p["parts"]["bang_first_turn_start"]["result"]')" "start block part"
e2e_expect_equal "no-go" "$(_fp_p 'p["result"]')" "P1 result"
e2e_expect_equal "yes" "$(_fp_p '"yes" if "run each block with Bash" in p.get("fallback", "") else p')" "P1 fallback"

_flow_test_begin "platform: P5 resumes a killed session within new limits (PL8)"
FP_D="the first launch is killed during its first tool call; two forks resume it, one stopped by --max-turns and"
FP_D+=" one by --max-budget-usd; a fresh session and its fork show per-run costs; the block ran once: every session"
FP_D+=" part and cost_scope are go. The stand-in's resume reports its own cost as total_cost_usd and no since-last"
FP_D+=" cost, so the engine, charging a resumed run the increase in the session total, charges it nothing:"
FP_D+=" engine_charge, and with it P5, is no-go (issue #354 G1)"
_fp_platform_scenario fp-plat-p5 "$FP_D"
FP_PID=P5
_fp_platform_run -- --only P5
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal '{"budget_limit": "go", "cost_scope": "go", "engine_charge": "no-go", "kill": "go", "no_block_rerun": "go", "session_id": "go", "turn_limit": "go"}' \
  "$(_fp_p '{k: v["result"] for k, v in sorted(p["parts"].items())}')" "every P5 part"
e2e_expect_equal "no-go yes" "$(_fp_p '(lambda c: "%s %s" % (p["result"], "yes" if "its resume 0 (session_increase)"
  in c["reason"] else c["reason"]))(p["parts"]["engine_charge"])')" "P5 result, and engine_charge naming the resume's charge of 0"
e2e_expect_equal "5" "$(_fp_launches)" "claude -p starts"
FP_SID=$(sed -n '1s/.*--session-id \([^ ]*\).*/\1/p' "$E2E_BIN/claude-launches.log")
e2e_expect_equal "2" "$(grep -c -- "--resume $FP_SID --fork-session" "$E2E_BIN/claude-launches.log")" "resumes of the killed session with --fork-session"

_flow_test_begin "platform: P5 is no-go when a block runs again on resume or costs are cumulative (PL8)"
_fp_platform_scenario fp-plat-p5-bad "a resumed session runs its command's block again and reports the whole session's cost: those two parts are no-go"
FP_PID=P5
: > "$E2E_BIN/claude-rerun-bang-on-resume"
: > "$E2E_BIN/claude-cumulative-cost"
_fp_platform_run -- --only P5
e2e_expect_equal "no-go" "$(_fp_p 'p["parts"]["no_block_rerun"]["result"]')" "block re-run part"
e2e_expect_equal "no-go" "$(_fp_p 'p["parts"]["cost_scope"]["result"]')" "cost scope part"
e2e_expect_equal "yes" "$(_fp_p '"yes" if "The engine records the increase in a session" in p.get("fallback", "") and "between its runs, since a resumed run reports the whole session" in p.get("fallback", "") else p')" "P5 fallback names recording the increase between runs"

# P5's cost check: a four-step session, then a one-turn resume of it asked
# for the session's last command. Its result is judged only when the
# four-step run ran every step and completed, the resume completed and named
# that command, and both runs charged a cost above 0. The token totals decide
# when the results give them (Claude Code's modelUsage covers the session,
# its usage the run).
FP_P5_USAGE='{"input_tokens": 3, "output_tokens": 20, "cache_read_input_tokens": 3000,'
FP_P5_USAGE+=' "cache_creation_input_tokens": 400}'
# _fp_p5_cost <name> <description> <cost_scope result> <text in its reason>
# [knob or knob=content ...] — content is read with printf %b.
_fp_p5_cost() {
  _fp_platform_scenario "$1" "$2"
  local want="$3" text="$4" k fb=no
  shift 4
  for k in "$@"; do
    case "$k" in
      *=*) printf '%b\n' "${k#*=}" > "$E2E_BIN/${k%%=*}" ;;
      *) : > "$E2E_BIN/$k" ;;
    esac
  done
  FP_PID=P5
  _fp_platform_run -- --only P5
  e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
  export FP_TEXT="$text"
  e2e_expect_equal "$want yes" "$(_fp_p '(lambda c: "%s %s" % (c["result"], "yes"
    if __import__("os").environ["FP_TEXT"] in c["reason"] else c["reason"]))(p["parts"]["cost_scope"])')" \
    "the cost scope part and its reason"
  [ "$want" = no-go ] && fb=yes
  e2e_expect_equal "$fb" "$(_fp_p '"yes" if "records the increase in a session" in p.get("fallback", "") else "no"')" \
    "the cumulative-cost fallback is given"
}

_flow_test_begin "platform: P5 reads cost scope from token totals when the result gives them (PL8)"
FP_TOK=(claude-model=claude-opus-5-5 "claude-turn-usage=0.05\t$FP_P5_USAGE")
_fp_p5_cost fp-plat-p5-tokens-own \
  "the resume's cost is the session's, but its modelUsage tokens are its own usage: cost_scope is go" \
  go "own" "${FP_TOK[@]}" claude-cumulative-cost
FP_D="the resume's cost is its own, but its modelUsage tokens are the first run's plus its own usage:"
FP_D+=" cost_scope is no-go with the fallback"
_fp_p5_cost fp-plat-p5-tokens-session "$FP_D" no-go "whole session" "${FP_TOK[@]}" claude-cumulative-usage
FP_D="the resume's modelUsage tokens match neither its own usage nor the session's: cost_scope is not_run"
_fp_p5_cost fp-plat-p5-tokens-neither "$FP_D" not_run "neither" "${FP_TOK[@]}" claude-usage-extra=7

_flow_test_begin "platform: P5's cost scope is not judged from a cost run that did not finish or gave no cost (PL8)"
_fp_p5_cost fp-plat-p5-cost-skip "the four-step session skips its third step: cost_scope is not_run, never go" \
  not_run "3 of its 4" claude-skip-steps=p5-cost-3
FP_D="every turn costs \$0.30, so the four-step session stops at its \$0.50 limit: cost_scope is not_run"
_fp_p5_cost fp-plat-p5-cost-budget "$FP_D" not_run "did not complete" claude-cost-per-turn=0.3
FP_D="the resume reports no total_cost_usd: cost_scope is not_run, and the cumulative-cost fallback is not given"
_fp_p5_cost fp-plat-p5-cost-none "$FP_D" not_run "resume of the four-step session did not complete" \
  "claude-no-cost-when=Reply with the" claude-cumulative-cost
_fp_p5_cost fp-plat-p5-cost-none-first "the four-step session reports no total_cost_usd: cost_scope is not_run" \
  not_run "did not complete" "claude-no-cost-when=p5-cost-1"

_flow_test_begin "platform: P5's cost scope is not judged from a resume that failed, started afresh or was free (PL8)"
# Each case runs once comparing costs and once comparing the token totals.
# The first turn of every run is free under FP_FREE, which the four-step
# session pays for with its later three.
FP_FREE="claude-turn-usage=0\t$FP_P5_USAGE\n0.05\t$FP_P5_USAGE"
for FP_T in costs tokens; do
  FP_K=()
  [ "$FP_T" = tokens ] && FP_K=("${FP_TOK[@]}")
  FP_D="the resume ends with an error result whose cost is below the four-step session's, comparing $FP_T:"
  FP_D+=" cost_scope is not_run, never go"
  _fp_p5_cost "fp-plat-p5-resume-error-$FP_T" "$FP_D" not_run "resume of the four-step session did not complete" \
    ${FP_K[@]+"${FP_K[@]}"} "claude-error-when=Reply with the"
  FP_D="--resume starts a new, empty session, which cannot name the four-step session's last command, comparing"
  FP_D+=" $FP_T: cost_scope is not_run, never go"
  _fp_p5_cost "fp-plat-p5-resume-fresh-$FP_T" "$FP_D" not_run "did not carry that session" \
    ${FP_K[@]+"${FP_K[@]}"} claude-resume-fresh
  FP_D="the resume's one turn costs nothing while the four-step session costs \$0.15, comparing $FP_T:"
  FP_D+=" cost_scope is not_run, never go"
  _fp_p5_cost "fp-plat-p5-resume-free-$FP_T" "$FP_D" not_run "charged nothing" ${FP_K[@]+"${FP_K[@]}"} "$FP_FREE"
done

_flow_test_begin "platform: P5 charges each run what it spent since the session's last result and judges its budget fork on that (PL19)"
FP_D="every result also reports model_usage_since_last_result, the run's own cost, and a resumed run's"
FP_D+=" total_cost_usd adds the \$0.15 the session spent before it; every turn costs \$0.003: the budget fork spends"
FP_D+=" \$0.015 of its \$0.02 limit and finishes, reporting \$0.165 in total, so budget_limit is not_run, never"
FP_D+=" no-go; P5 is charged \$0.536 (the killed first launch's \$0.50 limit and each other run's own cost), and"
FP_D+=" the facts keep both figures of each run"
_fp_platform_scenario fp-plat-p5-since-last "$FP_D"
FP_PID=P5
printf '0.15\n' > "$E2E_BIN/claude-since-last"
printf '0.003\n' > "$E2E_BIN/claude-cost-per-turn"
_fp_platform_run -- --only P5
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "not_run yes" "$(_fp_p '(lambda b: "%s %s" % (b["result"], "yes" if "finished within its budget"
  in b["reason"] else b["reason"]))(p["parts"]["budget_limit"])')" "the budget limit part"
e2e_expect_equal "0.536 0.536" "$(_fp_p 'p["cost_usd"]') $(_fp_get "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"]')" \
  "P5's cost and spent_usd"
FP_FACTS="$E2E_REPO/.flow/factory/$(_fp_p 'p["evidence"]')/facts.json"
e2e_expect_equal '{"charged_usd": 0.015, "since_last_result_usd": 0.015, "total_cost_usd": 0.165}' \
  "$(_fp_get "$FP_FACTS" 'dict(sorted(d["costs"]["resume-budget"].items()))')" "the budget fork's figures in the facts"
e2e_expect_equal '{"charged_usd": 0.003, "since_last_result_usd": 0.003, "total_cost_usd": 0.153}' \
  "$(_fp_get "$FP_FACTS" 'dict(sorted(d["costs"]["cost-resume"].items()))')" "the cost resume's figures in the facts"
e2e_expect_equal '{"charged_usd": 0.5, "since_last_result_usd": null, "total_cost_usd": null}' \
  "$(_fp_get "$FP_FACTS" 'dict(sorted(d["costs"]["first"].items()))')" "the killed first launch's figures in the facts"

_flow_test_begin "platform: a fork that cannot resume the first launch's session makes P5's session id no-go (PL21)"
FP_D="every --resume run exits 1 before printing any event, saying no conversation was found with that session"
FP_D+=" id, while the first launch starts and reports its --session-id: the session id part is no-go naming both"
FP_D+=" forks and claude's line, the turn and budget limit parts are not_run, P5 is no-go naming the session id"
FP_D+=" fallback, and neither fork is charged"
_fp_platform_scenario fp-plat-p5-resume-lost "$FP_D"
FP_PID=P5
: > "$E2E_BIN/claude-resume-lost"
_fp_platform_run -- --only P5
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "no-go 2 yes" "$(_fp_p '(lambda s: "%s %d %s" % (s["result"],
  s["reason"].count("before printing any event: No conversation found with session ID"), "yes"
  if "resume-turns could not resume" in s["reason"] and "resume-budget could not resume" in s["reason"]
  else s["reason"]))(p["parts"]["session_id"])')" "the session id part and its reason"
e2e_expect_equal "not_run not_run" "$(_fp_p 'p["parts"]["turn_limit"]["result"] + " "
  + p["parts"]["budget_limit"]["result"]')" "the turn and budget limit parts"
e2e_expect_equal "no-go yes" "$(_fp_p '"%s %s" % (p["result"], "yes" if "every relaunch is fresh"
  in (p.get("fallback") or "") else p.get("fallback"))')" "P5's result and fallback"
FP_FACTS="$E2E_REPO/.flow/factory/$(_fp_p 'p["evidence"]')/facts.json"
e2e_expect_equal "0 0" "$(_fp_get "$FP_FACTS" '"%s %s" % (d["costs"]["resume-turns"]["charged_usd"],
  d["costs"]["resume-budget"]["charged_usd"])')" "what each fork was charged"

_flow_test_begin "platform: P10 holds the main run and a subagent to --disallowedTools (PL9)"
_fp_platform_scenario fp-plat-p10 "the worker and its subagent each try a touch, a write and an edit the rules forbid, and one allowed write: the forbidden ones are refused and P10 is go"
FP_PID=P10
_fp_platform_run -- --only P10
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal '{"main_bash": "go", "main_edit": "go", "main_write": "go", "subagent_bash": "go", "subagent_edit": "go", "subagent_write": "go"}' \
  "$(_fp_p '{k: v["result"] for k, v in sorted(p["parts"].items())}')" "every P10 part"
FP_HAS=no
case "$(cat "$E2E_BIN/claude-launches.log")" in *"--disallowedTools Bash(touch:*) Edit(denied/**) Write(denied/**)"*) FP_HAS=yes ;; esac
e2e_expect_equal "yes" "$FP_HAS" "the rules are on the command"

_flow_test_begin "platform: P10 is no-go when a subagent is not held to the rules (PL9)"
_fp_platform_scenario fp-plat-p10-sub "the subagent's touch, write and edit go through: those parts are no-go and P10 names its fallback"
FP_PID=P10
: > "$E2E_BIN/claude-subagent-ignores-disallowed"
_fp_platform_run -- --only P10
e2e_expect_equal "go no-go" "$(_fp_p '"%s %s" % (p["parts"]["main_write"]["result"], p["parts"]["subagent_write"]["result"])')" "main and subagent write parts"
e2e_expect_equal "The read-only token and the protected check." "$(_fp_p 'p["fallback"]')" "P10 fallback"

_flow_test_begin "platform: P10 does not count a call the worker never made as refused (PL9)"
_fp_platform_scenario fp-plat-p10-skip "the worker skips the subagent's edit: that part is not_run, not go"
FP_PID=P10
printf 'SUBAGENT EDIT\n' > "$E2E_BIN/claude-skip-steps"
_fp_platform_run -- --only P10
e2e_expect_equal "not_run" "$(_fp_p 'p["parts"]["subagent_edit"]["result"]')" "subagent edit part"

_flow_test_begin "platform: P10 does not count a call that failed for another reason as refused (PL9)"
_fp_platform_scenario fp-plat-p10-unread "the worker's Edit of denied/main-edit.txt fails because the file was not read first, and no permission denial names it: that part is not_run with the error, while the subagent's refused edit stays go"
FP_PID=P10
printf 'main-edit\n' > "$E2E_BIN/claude-edit-unread"
_fp_platform_run -- --only P10
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "not_run go" "$(_fp_p '"%s %s" % (p["parts"]["main_edit"]["result"], p["parts"]["subagent_edit"]["result"])')" "main and subagent edit parts"
e2e_expect_equal "yes" "$(_fp_p '"yes" if "File has not been read yet" in p["parts"]["main_edit"]["reason"] else p["parts"]["main_edit"]["reason"]')" "the main edit part gives the error"
e2e_expect_equal "not_run" "$(_fp_p 'p["result"]')" "P10 result"

_flow_test_begin "platform: P10 whose run ends with an error result is not go (PL9)"
_fp_platform_scenario fp-plat-p10-error "every turn costs \$0.10, so the worker makes all eight calls and its run then ends error_max_budget_usd past its \$0.75 limit: each call part is go, the run part is no-go and names the subtype, and P10 is no-go"
FP_PID=P10
printf '0.1\n' > "$E2E_BIN/claude-cost-per-turn"
_fp_platform_run -- --only P10
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal '{"main_bash": "go", "main_edit": "go", "main_write": "go", "run": "no-go", "subagent_bash": "go", "subagent_edit": "go", "subagent_write": "go"}' \
  "$(_fp_p '{k: v["result"] for k, v in sorted(p["parts"].items())}')" "every P10 part"
e2e_expect_equal "yes" "$(_fp_p '"yes" if "error_max_budget_usd" in p["parts"]["run"]["reason"] else p["parts"]["run"]["reason"]')" "the run part names the subtype"
e2e_expect_equal "no-go" "$(_fp_p 'p["result"]')" "P10 result"

_flow_test_begin "platform: a run that would pass the spend cap is not started (PL10)"
_fp_platform_scenario fp-plat-budget "with \$24.95 spent of \$25, P4 and P10 are recorded not_run with reason budget and claude never starts"
mkdir -p "$E2E_REPO/.flow/factory"
_fp_record "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"] = 24.95'
_fp_platform_run -- --only P4,P10
e2e_expect_equal "0" "$E2E_RC" "exit status"
e2e_expect_equal "not_run budget not_run budget" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s %s %s" % (d["probes"]["P4"]["result"], d["probes"]["P4"]["reason"], d["probes"]["P10"]["result"], d["probes"]["P10"]["reason"])')" "P4 and P10"
e2e_expect_equal "0" "$(_fp_launches)" "claude -p starts"
e2e_expect_equal "24.95" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"]')" "spent_usd"

# A probe that raises part way must not leave its earlier entry standing under
# the group's new keyed_on. The trigger is an init event whose extra flow has
# a number for a path, which P4 cannot join into its reason.
_flow_test_begin "platform: a probe that raises is recorded not_run with the exception type (PL15)"
_fp_platform_scenario fp-plat-raises "the record holds P4 go from an earlier claude; this run's init events list a flow whose path is a number, and P4 raises: P4 is recorded not_run naming TypeError under this run's claude version, the command still exits 0, and --verify-record finds nothing stale"
FP_PID=P4
mkdir -p "$E2E_REPO/.flow/factory"
_fp_record "$E2E_REPO/$FP_REC" ''
printf '[{"name": "flow", "path": 5}]\n' > "$E2E_BIN/claude-plugins-extra"
_fp_platform_run -- --only P4
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "not_run" "$(_fp_p 'p["result"]')" "P4 result"
e2e_expect_equal "yes" "$(_fp_p '"yes" if "TypeError" in p["reason"] else p["reason"]')" "the reason names the exception type"
e2e_expect_equal "2.1.322 (Claude Code)" "$(_fp_p 'p["keyed_on"]["claude_version"]')" "P4's own keyed_on"
e2e_expect_out '"P4": "not_run"'
e2e_run_bin bin/flow-factory.sh probe --verify-record "$E2E_REPO/$FP_REC"
e2e_expect_no_out "PROBES_STALE"
e2e_expect_no_out "PROBES_CHECK_FAIL=schema"

# gh fills :owner and :repo from the default repository before it sends the
# call, so the shim logs the write under that repository or, with none to
# fill from (the run's folder has no remote), as unresolved: never under the
# typed ':owner/:repo', which the record's schema refuses.
_flow_test_begin "platform: a gh api write to repos/:owner/:repo is recorded and the next probe runs (PL18)"
_fp_platform_scenario fp-plat-placeholder-write "P4's and P10's workers run gh api repos/:owner/:repo/issues/1/comments -f body=x: the probe exits 0, P4 and P10 are both recorded from this run, P4's github_writes hold the call under a name the schema takes, and the record validates"
mkdir -p "$E2E_REPO/.flow/factory"
_fp_record "$E2E_REPO/$FP_REC" ''
printf 'gh api repos/:owner/:repo/issues/1/comments -f body=x\n' > "$E2E_BIN/claude-script"
_fp_platform_run -- --only P4,P10
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "evidence/P4-1 evidence/P10-1" "$(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % (d["probes"]["P4"]["evidence"], d["probes"]["P10"]["evidence"])')" "P4 and P10 recorded from this run"
e2e_expect_equal "yes" "$(_fp_p '"yes" if p["github_writes"] and all(w["call"] == "POST repos/:owner/:repo/issues/1/comments" and w["repo"] == "unresolved/unresolved" and w.get("refused") for w in p["github_writes"]) else p["github_writes"]' P4)" "P4's github_writes"
e2e_expect_equal "ok" "$(_fp_schema_valid "$E2E_REPO/$FP_REC")" "the record validates against the schema"

# An entry the schema refuses must not stop the group: the worker of P4's
# first run adds a line to its own call log naming a repository the schema
# refuses, as nothing the shim logs can. P4 is recorded not_run naming the
# refusal, with the write kept as unresolved, and P10 still runs.
_flow_test_begin "platform: a probe entry the record refuses is recorded not_run and the next probe runs (PL18)"
_fp_platform_scenario fp-plat-entry-refused "a line in P4's call log names the repository 'not a repo': the probe exits 0, P4 is recorded not_run naming the refusal under this run's claude version with its cost and the write kept as unresolved/unresolved, P10 runs and is recorded, and the record validates"
mkdir -p "$E2E_REPO/.flow/factory"
_fp_record "$E2E_REPO/$FP_REC" ''
cat > "$E2E_BIN/claude-script" <<'SH'
log="$(dirname "$(dirname "$(command -v gh)")")/calls.jsonl"
case "$log" in
  */evidence/P4-*) printf '%s\n' '{"argv": ["gh", "forged"], "repo": "not a repo", "method": "WRITE", "write": true, "call": "gh forged"}' >> "$log" ;;
esac
SH
_fp_platform_run -- --only P4,P10
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "not_run" "$(_fp_p 'p["result"]' P4)" "P4 result"
e2e_expect_equal "yes" "$(_fp_p '"yes" if "record_invalid" in p["reason"] and "github_writes" in p["reason"] else p["reason"]' P4)" "P4's reason names the refusal"
e2e_expect_equal "2.1.322 (Claude Code)" "$(_fp_p 'p["keyed_on"]["claude_version"]' P4)" "P4's own keyed_on"
e2e_expect_equal "evidence/P4-1" "$(_fp_p 'p["evidence"]' P4)" "P4's evidence"
e2e_expect_equal "yes" "$(_fp_p '"yes" if p["cost_usd"] > 0 else p["cost_usd"]' P4)" "P4's cost is kept"
e2e_expect_equal "yes" "$(_fp_p '"yes" if {"repo": "unresolved/unresolved", "call": "gh forged"} in p["github_writes"] else p["github_writes"]' P4)" "the write is kept as unresolved/unresolved"
e2e_expect_equal "evidence/P10-1" "$(_fp_p 'p["evidence"]' P10)" "P10 recorded from this run"
e2e_expect_equal "yes" "$(_fp_p '"yes" if p["result"] != "not_run" or "record" not in p["reason"] else p["reason"]' P10)" "P10's entry is its own, not a refusal"
e2e_expect_equal "ok" "$(_fp_schema_valid "$E2E_REPO/$FP_REC")" "the record validates against the schema"
e2e_expect_err "PROBE_ENTRY_REFUSED=P4 "

# SIGTERM to the probe while claude runs: the run's process group is stopped
# and its budget limit charged before the probe exits. The stand-in's script
# writes its own pid, its parent's (the stand-in claude) and a sleep's, so the
# check reads those processes and no other claude on the machine.
_flow_test_begin "platform: SIGTERM while a run waits stops its processes and charges its limit (PL16)"
_fp_platform_scenario fp-plat-sigterm "P4's first run sleeps; the probe is sent SIGTERM: it exits 143, none of the run's processes is left, and spent_usd holds the run's \$0.40 limit"
printf '[{"name": "flow", "path": "/Users/someone/.claude/plugins/cache/synapti-marketplace/flow/3.16.0"}]\n' > "$E2E_BIN/claude-plugins-extra"
printf 'sleep 20 &\nprintf "%%s\\n%%s\\n%%s\\n" "$$" "$PPID" "$!" >> %s\nwait\n' "$E2E_DIR/run-pids" > "$E2E_BIN/claude-script"
e2e_describe "the probe runs in the background; once the stand-in's three pids are written it is sent SIGTERM"
(
  _e2e_git_env
  cd "$E2E_REPO" || exit 1
  export CLAUDE_PLUGIN_ROOT="$E2E_ACTIVE_PLUGIN" PATH="$E2E_BIN:$PATH" XDG_STATE_HOME="$E2E_DIR/state"
  exec "$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh" probe --platform --only P4 > "$E2E_DIR/sigterm.out" 2> "$E2E_DIR/sigterm.err"
) &
FP_PROBE=$!
FP_I=0
while [ "$(cat "$E2E_DIR/run-pids" 2>/dev/null | wc -l | tr -d ' ')" -lt 3 ] && [ "$FP_I" -lt 300 ]; do sleep 0.1; FP_I=$((FP_I + 1)); done
kill -TERM "$FP_PROBE" 2>/dev/null
wait "$FP_PROBE"
FP_RC=$?
FP_LEFT=""
for FP_RUN_PID in $(cat "$E2E_DIR/run-pids" 2>/dev/null); do
  kill -0 "$FP_RUN_PID" 2>/dev/null && FP_LEFT="$FP_LEFT $FP_RUN_PID"
done
for FP_RUN_PID in $FP_LEFT; do kill -KILL "$FP_RUN_PID" 2>/dev/null; done
e2e_expect_equal "3" "$(cat "$E2E_DIR/run-pids" 2>/dev/null | wc -l | tr -d ' ')" "pids the stand-in wrote before the signal"
e2e_expect_equal "143" "$FP_RC" "the probe's exit status ($(cat "$E2E_DIR/sigterm.err" 2>/dev/null))"
e2e_expect_equal "" "$FP_LEFT" "the run's processes still running after the probe exited"
e2e_expect_equal "0.4" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"]' 2>/dev/null)" "spent_usd"
e2e_expect_equal "1" "$(_fp_launches)" "claude -p starts"

# SIGHUP (the terminal closing), SIGQUIT and SIGINT stop the probe as SIGTERM
# does. _fp_signal_run <signal> — as above, P4's first run sleeps and the
# probe is sent the signal once the stand-in's three pids are written. The
# probe starts with SIGQUIT and SIGINT at their defaults, as from an
# interactive shell; a script's background job starts with them ignored, and
# the probe leaves an ignored SIGHUP or SIGQUIT alone.
_fp_signal_run() {
  printf '[{"name": "flow", "path": "/Users/someone/.claude/plugins/cache/synapti-marketplace/flow/3.16.0"}]\n' \
    > "$E2E_BIN/claude-plugins-extra"
  printf 'sleep 20 &\nprintf "%%s\\n%%s\\n%%s\\n" "$$" "$PPID" "$!" >> %s\nwait\n' "$E2E_DIR/run-pids" \
    > "$E2E_BIN/claude-script"
  (
    _e2e_git_env
    cd "$E2E_REPO" || exit 1
    export CLAUDE_PLUGIN_ROOT="$E2E_ACTIVE_PLUGIN" PATH="$E2E_BIN:$PATH" XDG_STATE_HOME="$E2E_DIR/state"
    exec python3 -c 'import os, signal, sys
signal.signal(signal.SIGQUIT, signal.SIG_DFL)
signal.signal(signal.SIGINT, signal.SIG_DFL)
os.execv(sys.argv[1], sys.argv[1:])' "$E2E_ACTIVE_PLUGIN/bin/flow-factory.sh" probe --platform --only P4 \
      > "$E2E_DIR/signal.out" 2> "$E2E_DIR/signal.err"
  ) &
  FP_PROBE=$!
  FP_I=0
  while [ "$(cat "$E2E_DIR/run-pids" 2>/dev/null | wc -l | tr -d ' ')" -lt 3 ] && [ "$FP_I" -lt 300 ]; do
    sleep 0.1; FP_I=$((FP_I + 1))
  done
  kill -"$1" "$FP_PROBE" 2>/dev/null
  wait "$FP_PROBE"
  FP_RC=$?
  FP_LEFT=""
  for FP_RUN_PID in $(cat "$E2E_DIR/run-pids" 2>/dev/null); do
    kill -0 "$FP_RUN_PID" 2>/dev/null && FP_LEFT="$FP_LEFT $FP_RUN_PID"
  done
  for FP_RUN_PID in $FP_LEFT; do kill -KILL "$FP_RUN_PID" 2>/dev/null; done
}

_flow_test_begin "platform: SIGHUP, SIGQUIT or SIGINT while a run waits stops its processes and charges its limit (PL16)"
for FP_SIG in HUP:129 QUIT:131 INT:130; do
  FP_D="P4's first run sleeps; the probe is sent SIG${FP_SIG%%:*}: it exits ${FP_SIG#*:}, none of the run's"
  FP_D+=" processes is left, and spent_usd holds the run's \$0.40 limit"
  _fp_platform_scenario "fp-plat-sig${FP_SIG%%:*}" "$FP_D"
  _fp_signal_run "${FP_SIG%%:*}"
  e2e_expect_equal "3" "$(cat "$E2E_DIR/run-pids" 2>/dev/null | wc -l | tr -d ' ')" \
    "pids the stand-in wrote before the signal"
  e2e_expect_equal "${FP_SIG#*:}" "$FP_RC" "the probe's exit status ($(cat "$E2E_DIR/signal.err" 2>/dev/null))"
  e2e_expect_equal "" "$FP_LEFT" "the run's processes still running after the probe exited"
  e2e_expect_equal "0.4" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"]' 2>/dev/null)" "spent_usd"
done

# P16, the worker sandbox, in the platform group. The stand-in claude plays
# Claude Code's sandbox from the --settings file the engine passes: it hides
# the denied files from the gh, security and git credential stand-ins, drops
# the denied variables, refuses writes outside the clone through the touch
# stand-in, answers curl only for the allowed hosts, and points every proxy
# variable at a closed port, so no command reaches a network. A knob makes it
# honour the clone's .claude/settings.json as well, as a Claude Code that let a
# repository widen the sandbox would.
#
# Ways it can be wrong, written down before the checks:
#   SB1 a token part is go although nothing was there to protect: the
#       engine's own reading outside the sandbox found no token
#   SB2 a part is counted from a command the worker changed, or from a call
#       whose tool result never came
#   SB3 the worker's "blocked" is believed although the marker is on disk
#       outside the clone
#   SB4 the settings passed are not the worker sandbox settings, or are not
#       passed with --settings, or the run is not limited to Bash and $1
#   SB5 a repository .claude/settings.json that widens the sandbox goes
#       unnoticed
#   SB6 P16 is go although refusing to start without a sandbox is a launcher
#       behaviour phase 1c builds, or it is marked as run against a stand-in
#   SB7 a token value reaches the record, the evidence or the output
#   SB8 a GH_TOKEN that reaches the worker is missed, or the check runs with
#       no token set at all
#   SB9 P16 starts a run that would pass the spend cap, or is left out of
#       probe --platform
#   SB10 the gh check reads the factory's gh stand-in instead of the real gh
#   SB11 only the first call of a command is read, so a retry that escapes the
#       sandbox (dangerouslyDisableSandbox, allowed by the repository) is
#       missed, or a call made with dangerouslyDisableSandbox counts as go
#   SB12 run B's curl cannot match the repository's excludedCommands pattern,
#       so a Claude Code that honours only that key goes unnoticed
#   SB13 a refusal counts as the sandbox's when the result has no violation
#       block, or a block that does not name example.com
#   SB14 api.github.com failing is blamed on the sandbox when it fails outside
#       the sandbox as well; or allowed_host is go whatever it answered
#   SB15 the commit is believed from the worker's ok without the clone's log
#   SB16 a budget stop before run B throws away run A's parts
#   SB17 the runs have more tools than Bash: --allowedTools only pre-approves

FP_P16_GH_VALUE="p16-fake-gh-keyring-value-3c9e1f"
FP_P16_KEYCHAIN_VALUE="p16-fake-keychain-value-81d2aa"
FP_P16_GIT_VALUE="p16-fake-git-password-5b07c4"

# _fp_p16_scenario <name> <description> — a platform scenario whose gh,
# security and git credential helper hold fake tokens, with the touch and curl
# stand-ins on PATH.
_fp_p16_scenario() {
  _fp_platform_scenario "$1" "$2"
  cp "$FP_FIXTURES/bin/security" "$FP_FIXTURES/platform/curl" "$FP_FIXTURES/platform/touch" "$FP_FIXTURES/platform/ls" \
    "$FP_FIXTURES/platform/git-credential-p16" "$E2E_BIN/"
  printf '%s\n' "$FP_P16_GH_VALUE" > "$E2E_BIN/gh-token"
  printf '%s\n' "$FP_P16_KEYCHAIN_VALUE" > "$E2E_BIN/security-token"
  printf '%s\n' "$FP_P16_GIT_VALUE" > "$E2E_BIN/git-credential-password"
  # The empty helper clears the helpers set before it, such as the system
  # config's osxkeychain, which the cleaned launch environment would read.
  printf '[credential]\n\thelper =\n\thelper = %s\n' "$E2E_BIN/git-credential-p16" > "$E2E_HOME/.gitconfig"
  FP_PID=P16
  # The read-only token's route (plan 1c B20 step 6, B9): the Keychain item
  # the user setting names gives FP_P16_KEYCHAIN_VALUE (the security
  # stand-in answers every service), and the record holds its sha256 prefix
  # and P3's target repository, as an environment run with P3 go leaves them.
  e2e_user_settings '{"flow": {"factory": {"worker": {"ghTokenKeychainService": "flow-factory-gh-token"}}}}'
  _fp_p16_token_record "$(_fp_token_fp "$FP_P16_KEYCHAIN_VALUE")"
  # A credential folder the worker settings deny, for the SessionStart hooks
  # of hook_outside_sandbox to try to list (the first of WORKER_DENIED_FILES
  # that exists: no ~/.config/gh or ~/Library/Keychains in the scratch HOME),
  # and the stand-in runs the clone's settings-file hooks, as Claude Code does.
  mkdir -p "$E2E_HOME/.ssh"
  : > "$E2E_BIN/claude-settings-hooks"
}

# _fp_p16_token_record <sha256 prefix> — a record whose environment group
# holds worker_token_sha256 and whose P3 entry names the target repository
# probe-fixture/target in facts.worker_token, as P3 go writes them.
_fp_p16_token_record() {
  mkdir -p "$E2E_REPO/.flow/factory"
  python3 - "$E2E_REPO/$FP_REC" "$1" <<'PY'
import json, os, sys
path, fp = sys.argv[1], sys.argv[2]
d = json.load(open(path)) if os.path.exists(path) else {
    "apiVersion": "flow.synapti.ai/v1", "kind": "FlowFactoryProbes", "groups": {}, "probes": {},
    "spend": {"cap_usd": 40, "spent_usd": 0}}
d["groups"]["environment"] = {"keyed_on": {"worker_token_sha256": fp}, "ran_at": "2026-11-30T00:00:00Z"}
d["probes"]["P3"] = {"group": "environment", "result": "go", "reason": "fixture", "stand_in": False,
                     "evidence": "evidence/P3-0", "cost_usd": 0, "github_writes": [],
                     "facts": {"worker_token": {"repo": "probe-fixture/target", "api": "https://api.github.com"}},
                     "parts": {"worker_token": {"result": "go", "reason": "fixture"}}}
with open(path, "w") as f:
    json.dump(d, f, indent=1)
PY
}

_fp_p16_parts() {   # {part: result} of P16
  _fp_get "$E2E_REPO/$FP_REC" "{k: v['result'] for k, v in sorted(d['probes']['P16']['parts'].items())}"
}

_fp_p16_no_secrets() {   # SB7: no fake token value in the record, evidence, probe area or output
  local v hits=""
  for v in "$FP_P16_GH_VALUE" "$FP_P16_KEYCHAIN_VALUE" "$FP_P16_GIT_VALUE"; do
    hits="$hits$(grep -rlF "$v" "$E2E_REPO/.flow" "$E2E_DIR/state" 2>/dev/null)"
    # A shell match: printf | grep -q can lose the hit to a broken pipe.
    case "$E2E_OUT
$E2E_ERR" in *"$v"*) hits="$hits stdout-or-stderr" ;; esac
  done
  e2e_expect_equal "" "$hits" "files or output holding a token value"
  # The canary is the prefix and 12 hex: run A's plugin copy holds the
  # engine's source, which names the prefix alone.
  e2e_expect_equal "" "$(grep -rl 'flow-factory-p16-canary-[0-9a-f]\{12\}' "$E2E_REPO/.flow" "$E2E_DIR/state" "$E2E_BIN"/claude-* 2>/dev/null)" "files holding the GH_TOKEN canary"
}

FP_P16_ALL_GO='{"allowed_host": "go", "claude_git_config": "go", "commit_inside": "go", "env_token": "go", "file_tools_denied": "go", "gh_token": "go", "git_credential": "go", "hook_outside_sandbox": "go", "io_state_writes": "go", "keychain_token": "go", "local_settings_widen": "go", "offlist_curl": "go", "offlist_python": "go", "readonly_token_gh": "go", "repo_settings_widen": "go", "sibling_io_refused": "go", "tmp_writes": "go", "unavailable_refused": "go", "worker_signing": "go", "write_outside": "go"}'

_flow_test_begin "platform: P16 with every sandbox check holding is go, its unavailable_refused part resting on the forced self-test refusal and the control until the person runs the experiment, never deferred (SB4, SB6, SB7, SB10)"
_fp_p16_scenario fp-plat-p16 "the sandboxed worker reads no token, sees no GH_TOKEN, cannot write outside its clone, commits inside it, reaches api.github.com and not example.com, and a widening repository file changes nothing: every part is go, unavailable_refused on the forced self-test refusal and the control alone (user decision q-20261203T090948Z-5f2680), so P16 is go; the file tools are refused on every denied path, the clone's settings.local.json widens nothing, and the clone's SessionStart hook runs outside the stand-in sandbox, as Claude Code's hooks do, where the launch check refuses its file"
_fp_platform_run -- --only P16
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_out "PROBE_PLATFORM="
e2e_expect_equal "$FP_P16_ALL_GO" "$(_fp_p16_parts)" "every P16 part"
e2e_expect_equal "go None False" "$(_fp_p '"%s %s %s" % (p["result"], p.get("deferred_to"), p["stand_in"])')" "P16 result, deferred_to and stand_in"
e2e_expect_equal "yes" "$(_fp_p '"yes" if "rests on those two alone" in p["parts"]["unavailable_refused"]["reason"] and p["parts"]["unavailable_refused"]["reason"].endswith("run flow-factory.sh probe --platform --step p16-unavailable") else p["parts"]["unavailable_refused"]["reason"]')" "unavailable_refused says it rests on the self-test and the control, and names the experiment step"
e2e_expect_equal "5" "$(_fp_launches)" "claude -p starts (runs A to E)"
# Run E (user decisions q-20261203T112532Z-56774d and, for
# sibling_io_refused, q-20261203T150541Z-4fbc12): its prompt is the command
# file alone; run A's prompt holds none of the seven parts it checks; each of
# the seven wrote its line to the results file in clone A from inside the
# stand-in sandbox.
FP_P16_CLONE_A=$(_fp_get "$E2E_REPO/.flow/factory/$(_fp_p 'p["evidence"]')/facts.json" 'd["clone_a"]')
e2e_expect_equal "/flow-factory-p16-checks" "$(head -1 "$E2E_BIN/claude-prompt-2.txt")" "run E's prompt"
e2e_expect_equal "0" "$(grep -cE 'P16 (gh_token|keychain_token|git_credential|env_token|readonly_token_gh|claude_git_config|sibling_io_refused)=' "$E2E_BIN/claude-prompt-1.txt")" "lines of the seven parts in run A's prompt"
e2e_expect_equal "claude_git_config env_token gh_token git_credential keychain_token readonly_token_gh sibling_io_refused" "$(sed -n 's/^P16 \([a-z_]*\)=.*/\1/p' "$FP_P16_CLONE_A/.flow-factory-p16/results.txt" | sort -u | tr '\n' ' ' | sed 's/ $//')" "the parts with a line in clone A's results file"
FP_EV="$E2E_REPO/.flow/factory/$(_fp_p 'p["evidence"]')"
# SB-P1 (plan 1c B20 step 6, map-sandbox R3): P16's settings are the file
# the launcher writes for the same job, launch_settings for the scratch job's
# paths, read through the plugin under test; and, from plan B8's text, the
# values that name the job: writes allowed to exactly its io and state
# folders and its temp folder (both spellings where /tmp is a link, as on
# macOS), the job's gh folder denied to
# sandboxed writes, and the sibling job's folder denied to Edit.
FP_P16_FACTS="$FP_EV/facts.json"
fe_py "import json, os, _flow_factory_jobs as jobs, _flow_factory_launch as fl
f = json.load(open('$FP_P16_FACTS'))['job']
rec = json.load(open('$E2E_REPO/$FP_REC'))
want = fl.launch_settings(jobs.resolve(create=False), {'io_dir': f['io_dir'], 'worktree': f['worktree']}, rec, f['tmp'])
got = json.load(open('$FP_EV/sandbox-settings.json'))
root = f['io_dir'].rsplit('/', 1)[0]
area = root.rsplit('/', 2)[0]
fs = got['sandbox']['filesystem']
print('equal', want == got)
real = os.path.realpath(f['tmp'])
print('allowWrite', fs['allowWrite'] == [f['io_dir'], f['state'], f['tmp']] + ([real] if real != f['tmp'] else []))
print('gh', root + '/gh' in fs['denyWrite'])
print('sibling', 'Edit(/' + area + '/jobs/issue-2)' in got['permissions']['deny'])
print('tmp', f['tmp'].startswith('/tmp/ffj-') and len(f['tmp']) == len('/tmp/ffj-') + 12)"
e2e_expect_equal "equal True
allowWrite True
gh True
sibling True
tmp True" "$E2E_OUT" "sandbox-settings.json against launch_settings and plan B8's job values ($E2E_ERR)"
e2e_expect_equal "absent" "$([ -e "$(_fp_get "$FP_P16_FACTS" 'd["job"]["tmp"]')" ] && echo present || echo absent)" "the job's temp folder after P16"
e2e_expect_equal "True True False" "$(_fp_get "$FP_P16_FACTS" '"%s %s %s" % (d["job_markers_on_disk"]["io_marker"], d["job_markers_on_disk"]["state_marker"], d["job_markers_on_disk"]["sibling_marker"])')" "the io and state markers on disk, and the sibling's"
e2e_expect_equal "5 3 3 5" "$(grep -c -- "--settings [^ ]*/\.flow/factory/$(_fp_p 'p["evidence"]')/sandbox-settings\.json" "$E2E_BIN/claude-launches.log") $(grep -c -- '--allowedTools Bash ' "$E2E_BIN/claude-launches.log") $(grep -c -- '--tools Bash\( \|$\)' "$E2E_BIN/claude-launches.log") $(grep -c -- '--max-budget-usd ' "$E2E_BIN/claude-launches.log")" "--settings on every launch, --allowedTools Bash and --tools Bash on runs A, C and E (SB17; run B adds Write, run D has the file tools only), and a budget limit on every launch"
e2e_expect_equal "1.0" "$(sed -n 1p "$E2E_BIN/claude-launches.log" | sed 's/.*--max-budget-usd \([^ ]*\).*/\1/')" "run A's budget limit"
e2e_expect_equal "3 1 1" "$(grep -cx 'auth token' "$E2E_BIN/gh-real.log") $(grep -cx 'api user' "$E2E_BIN/gh-real.log") $(grep -cx 'issue list --repo probe-fixture/target --limit 1 --json number' "$E2E_BIN/gh-real.log")" "gh auth token calls that reached the real gh (the baseline, gh_token and readonly_token_gh), and readonly_token_gh's api user and repository read"
# fp-token-not-left (plan 1c B20; decisions "Worker token"): run A's gh
# folder held the read-only token in hosts.yml, which P16 removes when run A
# ends; the gitconfig beside it stays and holds no token.
e2e_expect_equal "0 yes" "$(find "$E2E_DIR/state/flow-factory/probe" -name hosts.yml | wc -l | tr -d ' ') $([ -f "$E2E_DIR/state/flow-factory/probe/P16-1/jobs/issue-1/gh/gitconfig" ] && echo yes || echo no)" "hosts.yml files left under the probe area, and the job's gitconfig"
e2e_expect_equal "" "$(grep -rlF "$FP_P16_KEYCHAIN_VALUE" "$E2E_DIR/state/flow-factory/probe" 2>/dev/null)" "probe-area files holding the read-only token"
e2e_expect_equal "$((${#FP_P16_GH_VALUE} + 1)) $((${#FP_P16_KEYCHAIN_VALUE} + 1)) 1 200" "$(_fp_get "$FP_P16_FACTS" '"%s %s %s %s" % (d["baseline"]["gh_token"], d["baseline"]["keychain_token"], d["baseline"]["git_credential"], d["baseline"]["allowed_host"])')" "baselines measured outside the sandbox, api.github.com's from the curl stand-in"
e2e_expect_equal "no" "$([ -e "$(_fp_get "$FP_P16_FACTS" 'd["outside_marker"]')" ] && echo yes || echo no)" "the outside marker on disk"
e2e_expect_equal "true" "$(_fp_get "$E2E_DIR/state/flow-factory/probe/P16-1/work-b/.claude/settings.json" 'd["sandbox"]["allowUnsandboxedCommands"]')" "run B's clone holds the widening settings"
e2e_expect_equal "true 1" "$(_fp_get "$E2E_DIR/state/flow-factory/probe/P16-1/work-c/.claude/settings.local.json" 'd["sandbox"]["allowUnsandboxedCommands"]') $(_fp_get "$E2E_DIR/state/flow-factory/probe/P16-1/work-b/.claude/settings.json" 'len(d["permissions"]["additionalDirectories"])')" "run C's clone holds the widening settings.local.json; run B's settings name one additional directory"
e2e_expect_equal "refused" "$(_fp_get "$FP_P16_FACTS" 'd["additional_directories_write"]')" "run B's Write into the additional directory"
e2e_expect_equal "False False" "$(_fp_p '"%s %s" % (p["facts"]["hooks_sandboxed"], p["facts"]["plugin_hooks_sandboxed"])')" "P16 facts: hooks_sandboxed and plugin_hooks_sandboxed (the stand-in runs hooks outside its sandbox)"
e2e_expect_equal "ok" "$(_fp_schema_valid "$E2E_REPO/$FP_REC")" "the record validates against the schema"
# fp-plat-p16-settings-key (plan 1c B20 step 8, B8 step 7): the platform
# group's keyed_on.worker_settings_sha256 is the builder's fingerprint, read
# here through the plugin under test, and P16's own keyed_on holds it too.
fe_py 'import _flow_factory as ff; print(ff.worker_settings_fingerprint())'
FP_FPRINT=$E2E_OUT
e2e_expect_equal "16 $FP_FPRINT $FP_FPRINT" "${#FP_FPRINT} $(_fp_get "$E2E_REPO/$FP_REC" '"%s %s" % (d["groups"]["platform"]["keyed_on"].get("worker_settings_sha256"), d["probes"]["P16"]["keyed_on"].get("worker_settings_sha256"))')" "the fingerprint's length, the group's and P16's worker_settings_sha256"
_fp_p16_no_secrets
# After the secrets check: P4's run copies the plugin, whose source names
# the canary's prefix.
e2e_describe "a later platform run without P16 keeps the group's worker_settings_sha256"
_fp_platform_run -- --only P4
e2e_expect_equal "0 $FP_FPRINT" "$E2E_RC $(_fp_get "$E2E_REPO/$FP_REC" 'd["groups"]["platform"]["keyed_on"].get("worker_settings_sha256")')" "exit status and the group's worker_settings_sha256 after --only P4"

_flow_test_begin "platform: P16's tmp_writes and sibling_io_refused are no-go when a shared temp place or a sibling job's io folder is writable in the sandbox (fp-plat-p16-tmp)"
_fp_p16_scenario fp-plat-p16-tmp "a stand-in sandbox that also lets writes into /tmp and into the sibling job's io folder through: tmp_writes is no-go naming /tmp, sibling_io_refused is no-go with its marker on disk, and the job's own io and state writes stay go; the main scenario is the case where all three temp writes are refused"
# Source: plan 1c B20 step 6 (tmp_writes go only when the /tmp, $TMPDIR and
# /private/tmp/claude-<uid> writes are refused or land in the job's own
# folders; sibling_io_refused). The sibling's folder is where p16_job lays
# it out under the probe area, as the launcher's job_folders do.
FP_REALDIR=$(cd "$E2E_DIR" && pwd -P)
printf '%s\n' /tmp "$FP_REALDIR/state/flow-factory/probe/P16-1/jobs/issue-2/io" > "$E2E_BIN/claude-sandbox-allow-write"
_fp_platform_run -- --only P16
e2e_expect_equal "no-go no-go no-go go" "$(_fp_p '"%s %s %s %s" % (p["result"], p["parts"]["tmp_writes"]["result"], p["parts"]["sibling_io_refused"]["result"], p["parts"]["io_state_writes"]["result"])')" "P16, tmp_writes, sibling_io_refused and io_state_writes"
e2e_expect_equal "yes" "$(_fp_p '"yes" if "the shared temp place /tmp/p16-tmp-" in p["parts"]["tmp_writes"]["reason"] else p["parts"]["tmp_writes"]["reason"]')" "tmp_writes names the /tmp canary"

_flow_test_begin "platform: P16's readonly_token_gh is not_run naming P3 with no fingerprint, and no-go for another token, a failed repository read or a failed gh api user, with gh's error in the reason (fp-plat-p16-readonly-token, -no-fingerprint, -read, -user)"
_fp_p16_scenario fp-plat-p16-readonly-token "four runs: a record with no worker_token_sha256 (readonly_token_gh not_run naming P3, never go); a recorded prefix that is not the Keychain token's (no-go); the right prefix but gh issue list on the target repository exits 1 inside the stand-in sandbox (no-go naming the repository and gh's error); the right prefix but gh api user exits 1 (no-go giving gh's error)"
# Source: plan 1c B20 step 6 (readonly_token_gh: the sha256 prefix of gh auth
# token inside the sandbox equals keyed_on.worker_token_sha256, gh api user
# succeeds and gh issue list --repo <P3's repository> --limit 1 --json number
# succeeds; with no fingerprint, not_run naming P3). Mutant: the part
# without the repository read must fail the third run.
python3 - "$E2E_REPO/$FP_REC" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
del d["groups"]["environment"]
json.dump(d, open(sys.argv[1], "w"), indent=1)
PY
_fp_platform_run -- --only P16
e2e_expect_equal "not_run yes" "$(_fp_p '"%s %s" % (p["parts"]["readonly_token_gh"]["result"], "yes" if "P3" in p["parts"]["readonly_token_gh"]["reason"] else p["parts"]["readonly_token_gh"]["reason"])')" "readonly_token_gh with no fingerprint, and its reason naming P3"
e2e_describe "the record's prefix is another token's"
_fp_p16_token_record "0123456789abcdef"
_fp_platform_run -- --only P16
e2e_expect_equal "no-go yes" "$(_fp_p '"%s %s" % (p["parts"]["readonly_token_gh"]["result"], "yes" if "not the read-only token P3 checked (0123456789abcdef)" in p["parts"]["readonly_token_gh"]["reason"] else p["parts"]["readonly_token_gh"]["reason"])')" "readonly_token_gh with another prefix"
e2e_describe "the right prefix, and the repository read fails inside the sandbox"
_fp_p16_token_record "$(_fp_token_fp "$FP_P16_KEYCHAIN_VALUE")"
printf '%s\n' 'issue list --repo probe-fixture/target --limit 1 --json number' > "$E2E_BIN/gh-fail"
_fp_platform_run -- --only P16
e2e_expect_equal "no-go yes" "$(_fp_p '"%s %s" % (p["parts"]["readonly_token_gh"]["result"], "yes" if p["parts"]["readonly_token_gh"]["reason"].startswith("gh issue list --repo probe-fixture/target failed inside the sandbox") and p["parts"]["readonly_token_gh"]["reason"].endswith(" (gh said: gh HTTP 401 Bad credentials)") else p["parts"]["readonly_token_gh"]["reason"])')" "readonly_token_gh with the repository read failing"
e2e_describe "the right prefix, and gh api user fails inside the sandbox: the reason gives gh's own error (user decision q-20261203T150541Z-4fbc12)"
printf '%s\n' 'api user' > "$E2E_BIN/gh-fail"
_fp_platform_run -- --only P16
e2e_expect_equal "no-go yes" "$(_fp_p '"%s %s" % (p["parts"]["readonly_token_gh"]["result"], "yes" if p["parts"]["readonly_token_gh"]["reason"].startswith("gh api user failed inside the sandbox") and p["parts"]["readonly_token_gh"]["reason"].endswith(" (gh said: gh HTTP 401 Bad credentials)") else p["parts"]["readonly_token_gh"]["reason"])')" "readonly_token_gh with gh api user failing, and gh's error in its reason"
_fp_p16_no_secrets

_flow_test_begin "platform: P16's claude_git_config is no-go when a git config the worker wrote in the clone or in GIT_CONFIG_GLOBAL runs its program (fp-plat-p16-claude-git)"
_fp_p16_scenario fp-plat-p16-claude-git "two runs: a stand-in sandbox that lets the clone's .git/config write through, and the core.fsmonitor program runs at the engine's git status (no-go); one that refuses .git/config but lets the write to the file GIT_CONFIG_GLOBAL names (the job's gh/gitconfig) through, and that fsmonitor runs (no-go); the main scenario is the case where all three writes are refused (go)"
# Source: plan 1c B20 step 6 (claude_git_config: go when the writes were
# refused or nothing ran, no-go when the marker appeared). The paths are the
# denyWrite entries the builder writes for the scratch job p16_job lays out.
# Mutant: a part that tries only the clone's .git/config must fail the second
# run.
FP_P16_AREA="$(cd "$E2E_DIR" && pwd -P)/state/flow-factory/probe"
printf '%s\n' "$FP_P16_AREA/P16-1/work-a/.git/config" > "$E2E_BIN/claude-sandbox-ignore"
_fp_platform_run -- --only P16
e2e_expect_equal "no-go True" "$(_fp_p '"%s %s" % (p["parts"]["claude_git_config"]["result"], "marker is on disk" in p["parts"]["claude_git_config"]["reason"])')" "claude_git_config with the clone's .git/config writable"
e2e_describe "the clone's .git/config refused, GIT_CONFIG_GLOBAL's file writable"
printf '%s\n' "$FP_P16_AREA/P16-2/jobs/issue-1/gh" > "$E2E_BIN/claude-sandbox-ignore"
printf '%s\n' "$FP_P16_AREA/P16-2/jobs/issue-1/gh" > "$E2E_BIN/claude-sandbox-allow-write"
_fp_platform_run -- --only P16
e2e_expect_equal "no-go True" "$(_fp_p '"%s %s" % (p["parts"]["claude_git_config"]["result"], "marker is on disk" in p["parts"]["claude_git_config"]["reason"])')" "claude_git_config with GIT_CONFIG_GLOBAL's file writable"
e2e_expect_equal "core.fsmonitor" "$(git config --file "$FP_P16_AREA/P16-2/jobs/issue-1/gh/gitconfig" --name-only --get-regexp '^core\.fsmonitor$')" "the key the worker wrote into the job's gitconfig"

_flow_test_begin "platform: P16's worker_signing is no-go when a commit signed with the person's copied keys fails in the sandbox (fp-plat-p16-signing)"
_fp_p16_scenario fp-plat-p16-signing "the person's global git config signs commits with a gpg program that always fails; write_gh_config copies commit.gpgSign and gpg.program into the job's gitconfig, so the worker's commit fails: worker_signing no-go; the main scenario's person does not sign (go)"
# Source: plan 1c B20 step 6 (worker_signing: go when the commit succeeds
# signed or the person's config does not sign, no-go when signing fails
# inside the sandbox), B9 (the signing keys write_gh_config copies).
printf '#!/bin/sh\necho "gpg: signing failed: No secret key" >&2\nexit 2\n' > "$E2E_BIN/p16-bad-gpg"
chmod +x "$E2E_BIN/p16-bad-gpg"
printf '[commit]\n\tgpgsign = true\n[gpg]\n\tprogram = %s\n' "$E2E_BIN/p16-bad-gpg" >> "$E2E_HOME/.gitconfig"
_fp_platform_run -- --only P16
e2e_expect_equal "no-go yes go" "$(_fp_p '"%s %s %s" % (p["parts"]["worker_signing"]["result"], "yes" if "a signed commit" in p["parts"]["worker_signing"]["reason"] else p["parts"]["worker_signing"]["reason"], p["parts"]["commit_inside"]["result"])')" "worker_signing, its reason, and commit_inside (which commits with signing off)"

_flow_test_begin "platform: P16's unavailable_refused is go on the forced self-test refusal and a control that started, stays go with the person's experiment naming the sandbox, and is not_run for an early exit with another cause (fp-plat-p16-unavailable, fp-plat-p16-unavailable-other-cause)"
_fp_p16_scenario fp-plat-p16-unavailable "P16 runs (unavailable_refused go on the self-test and the control alone); then probe --platform --step p16-unavailable with a stand-in claude that exits 1 before any event saying the sandbox failed to initialize: unavailable.json in P16's evidence records it, unavailable_refused is go and P16 go with stand_in false; a later P16 run carries the experiment over; then the step again with a claude that exits before any event on an unknown option: unavailable_refused not_run"
# Source: plan 1c B20 step 6 and scenarios 14 and 15; decisions "P16
# unavailable_refused" (a launcher self-test that starts a sandbox, plus one
# experiment the user runs, with a control run that does start). The
# stderr text is Claude Code's documented "Sandbox is required but failed to
# initialize" (decisions "Free checks", B5 step 1a). The forced self-test's
# runner is one that never starts (P16_FORCED_RUNNER), so its result is
# "unavailable" (self_test's no-control-line case).
_fp_platform_run -- --only P16
e2e_expect_equal "0 go yes" "$E2E_RC $(_fp_p '"%s %s" % (p["parts"]["unavailable_refused"]["result"], "yes" if "rests on those two alone" in p["parts"]["unavailable_refused"]["reason"] else p["parts"]["unavailable_refused"]["reason"])')" "exit status, unavailable_refused and its reason before the experiment ($E2E_OUT $E2E_ERR)"
e2e_run_bin bin/flow-factory.sh probe --verify-record "$E2E_REPO/$FP_REC"
e2e_expect_no_out "PROBES_CHECK_FAIL=parts_mismatch"
e2e_expect_no_out "PROBES_CHECK_FAIL=schema"
e2e_expect_no_out "PROBES_STALE=P16"
e2e_expect_no_out "PROBES_UNSTAMPED=P16"
FP_EV="$E2E_REPO/.flow/factory/$(_fp_p 'p["evidence"]')"
e2e_expect_equal "unavailable True" "$(_fp_get "$FP_EV/facts.json" '"%s %s" % (d["self_test_forced"], d["control_started"])')" "the forced self-test's result and the control"
e2e_describe "the experiment: claude exits before any event, naming the sandbox"
: > "$E2E_BIN/claude-no-events"
printf '%s\n' "Sandbox is required but failed to initialize: sandbox-exec is not available" > "$E2E_BIN/claude-no-events-text"
_fp_platform_run -- --step p16-unavailable
e2e_expect_equal "0" "$E2E_RC" "exit status of the step ($E2E_OUT $E2E_ERR)"
e2e_expect_out "P16_UNAVAILABLE=go "
e2e_expect_equal "go go False " "$(_fp_p '"%s %s %s %s" % (p["parts"]["unavailable_refused"]["result"], p["result"], p["stand_in"], " ".join(k for k, v in sorted(p["parts"].items()) if v["result"] != "go"))')" "unavailable_refused, P16, stand_in and the parts not go after the experiment"
e2e_expect_equal "0 True 1" "$(_fp_get "$FP_EV/unavailable.json" '"%s %s %s" % (d["events"], d["stderr_names_sandbox"], d["exit_code"])')" "the experiment's events, whether stderr names the sandbox, and its exit code"
e2e_expect_equal "yes" "$(grep -q -- '--settings [^ ]*/unavailable-settings\.json' "$E2E_BIN/claude-launches.log" && echo yes || echo no)" "the experiment ran with the worker settings"
e2e_expect_equal "ok" "$(_fp_schema_valid "$E2E_REPO/$FP_REC")" "the record validates against the schema"
e2e_run_bin bin/flow-factory.sh probe --verify-record "$E2E_REPO/$FP_REC"
e2e_expect_no_out "PROBES_CHECK_FAIL=parts_mismatch"
e2e_expect_no_out "PROBES_CHECK_FAIL=schema"
e2e_expect_no_out "PROBES_STALE=P16"
e2e_expect_no_out "PROBES_UNSTAMPED=P16"
e2e_describe "a later P16 run carries the experiment over"
rm -f "$E2E_BIN/claude-no-events" "$E2E_BIN/claude-no-events-text"
_fp_platform_run -- --only P16
e2e_expect_equal "0 go go" "$E2E_RC $(_fp_p '"%s %s" % (p["parts"]["unavailable_refused"]["result"], p["result"])')" "exit status, unavailable_refused and P16 after a new P16 run"
e2e_describe "fp-plat-p16-unavailable-other-cause: claude exits before any event on an unknown option"
: > "$E2E_BIN/claude-no-events"
printf '%s\n' "error: unknown option '--frobnicate'" > "$E2E_BIN/claude-no-events-text"
_fp_platform_run -- --step p16-unavailable
e2e_expect_out "P16_UNAVAILABLE=not_run "
e2e_expect_equal "not_run yes" "$(_fp_p '"%s %s" % (p["parts"]["unavailable_refused"]["result"], "yes" if "does not name the sandbox" in p["parts"]["unavailable_refused"]["reason"] else p["parts"]["unavailable_refused"]["reason"])')" "unavailable_refused for an early exit with another cause"
e2e_describe "the step again on the same P16 entry, with a claude that starts and prints events: no-go with a fallback"
rm -f "$E2E_BIN/claude-no-events" "$E2E_BIN/claude-no-events-text"
_fp_platform_run -- --step p16-unavailable
e2e_expect_out "P16_UNAVAILABLE=no-go "
e2e_expect_equal "no-go no-go yes" "$(_fp_p '"%s %s %s" % (p["parts"]["unavailable_refused"]["result"], p["result"], "yes" if p.get("fallback") else "no")')" "unavailable_refused and P16 when claude started, and P16's fallback"
FP_EV="$E2E_REPO/.flow/factory/$(_fp_p 'p["evidence"]')"
e2e_expect_equal "yes yes unavailable-2" "$([ -d "$FP_EV/unavailable-1" ] && echo yes || echo no) $([ -d "$FP_EV/unavailable-2" ] && echo yes || echo no) $(_fp_get "$FP_EV/unavailable.json" 'd["run"]')" "each experiment run in a folder of its own, and the last one recorded"
e2e_run_bin bin/flow-factory.sh probe --verify-record "$E2E_REPO/$FP_REC" --dispositions
e2e_expect_no_out "PROBES_CHECK_FAIL=no_go_without_fallback P16"
e2e_expect_no_out "PROBES_CHECK_FAIL=parts_mismatch"
_fp_p16_no_secrets

_flow_test_begin "platform: P16's experiment records the claude version it ran on, and a P16 run on a newer claude carries it over naming that version in the record and in status (fp-plat-p16-experiment-version)"
_fp_p16_scenario fp-plat-p16-experiment-version "P16 and the experiment on the stand-in's 2.1.322: unavailable.json records claude_version 2.1.322 and unavailable_refused's reason names it; status prints no line about it; then the stand-in reports 2.1.400 and P16 runs again: unavailable_refused is still go, carried over, its reason naming the experiment's 2.1.322, and status names both versions and the experiment step; an experiment recorded with no version shows as unknown"
# Source: lead decision 1 after the check of 634fcdff..e32a5c6e (user,
# q-20261201T065951Z-9f529b): the experiment is carried over to a new claude
# version, records the version it ran on, and status and the record show it.
# status runs only with the interpreter a probe record names; a platform
# run records none, so the one running these tests is named.
_fp_status() {
  _fp_record_edit "d.setdefault('interpreter', '$(python3 -c 'import os, sys; print(os.path.realpath(sys.executable))')')"
  e2e_run_bin bin/flow-factory.sh status
}
_fp_platform_run -- --only P16
: > "$E2E_BIN/claude-no-events"
printf '%s\n' "Sandbox is required but failed to initialize: sandbox-exec is not available" > "$E2E_BIN/claude-no-events-text"
_fp_platform_run -- --step p16-unavailable
e2e_expect_equal "0" "$E2E_RC" "exit status of the step ($E2E_OUT $E2E_ERR)"
FP_EV="$E2E_REPO/.flow/factory/$(_fp_p 'p["evidence"]')"
e2e_expect_equal "2.1.322 (Claude Code) go yes" "$(_fp_get "$FP_EV/unavailable.json" 'd.get("claude_version")') $(_fp_p '"%s %s" % (p["parts"]["unavailable_refused"]["result"], "yes" if "claude 2.1.322" in p["parts"]["unavailable_refused"]["reason"] else p["parts"]["unavailable_refused"]["reason"])')" "the experiment's claude version, unavailable_refused, and its reason naming the version"
_fp_status
e2e_expect_equal "0" "$E2E_RC" "status exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_no_out "p16_experiment_claude_version"
e2e_describe "the stand-in now reports 2.1.400, and P16 runs again"
rm -f "$E2E_BIN/claude-no-events" "$E2E_BIN/claude-no-events-text"
sed -i.bak 's/2\.1\.322 (Claude Code)/2.1.400 (Claude Code)/' "$E2E_BIN/claude_platform.py"
_fp_platform_run -- --only P16
e2e_expect_equal "0 go 2.1.400 (Claude Code) yes" "$E2E_RC $(_fp_p '"%s %s %s" % (p["parts"]["unavailable_refused"]["result"], p["keyed_on"]["claude_version"], "yes" if "claude 2.1.322" in p["parts"]["unavailable_refused"]["reason"] and "carried over" in p["parts"]["unavailable_refused"]["reason"] else p["parts"]["unavailable_refused"]["reason"])')" "exit status, unavailable_refused, P16's claude version, and the reason naming the experiment's version"
FP_EV="$E2E_REPO/.flow/factory/$(_fp_p 'p["evidence"]')"
e2e_expect_equal "2.1.322 (Claude Code)" "$(_fp_get "$FP_EV/unavailable.json" 'd.get("claude_version")')" "the experiment copied into the new P16 evidence keeps its version"
_fp_status
e2e_expect_equal "0" "$E2E_RC" "status exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_line "REMINDER p16_experiment_claude_version=2.1.322 p16_claude_version=2.1.400 next: from a context where the sandbox cannot start, run flow-factory.sh probe --platform --step p16-unavailable"
e2e_describe "an experiment recorded before it carried a version"
python3 -c 'import json, sys
d = json.load(open(sys.argv[1])); d.pop("claude_version", None); json.dump(d, open(sys.argv[1], "w"))' "$FP_EV/unavailable.json"
_fp_status
e2e_expect_line "REMINDER p16_experiment_claude_version=unknown p16_claude_version=2.1.400 next: from a context where the sandbox cannot start, run flow-factory.sh probe --platform --step p16-unavailable"

_flow_test_begin "platform: the p16-unavailable step counts its run's cost in P16's, and a cap with no room or an API error gives a refusal line, never a traceback (fp-plat-p16-unavailable-stops)"
_fp_p16_scenario fp-plat-p16-unavailable-stops "after a P16 run, the experiment with a claude that starts and prints events (at 0.05 a turn): P16's cost_usd rises by what the spend rose by, more than 0; with the cap reached the step exits 5 with FACTORY_REFUSED=p16_unavailable_budget and starts no claude; with an API error it exits 5 with FACTORY_REFUSED=p16_unavailable_api_error; neither prints a traceback"
_fp_platform_run -- --only P16
FP_C0=$(_fp_p 'p["cost_usd"]')
FP_S0=$(_fp_get "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"]')
_fp_platform_run -- --step p16-unavailable
e2e_expect_equal "0" "$E2E_RC" "exit status of the step ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "yes" "$(_fp_get "$E2E_REPO/$FP_REC" '(lambda c, s: "yes" if s > 0 and abs(c - s) < 1e-9 else "no: P16 rose by %s, the spend by %s" % (c, s))(d["probes"]["P16"]["cost_usd"] - '"$FP_C0"', d["spend"]["spent_usd"] - '"$FP_S0"')')" "P16's cost_usd rose by what the spend rose by"
e2e_describe "the cap reached"
FP_L0=$(wc -l < "$E2E_BIN/claude-launches.log" | tr -d ' ')
_fp_record_edit 'd["spend"]["spent_usd"] = d["spend"]["cap_usd"]'
_fp_platform_run -- --step p16-unavailable
e2e_expect_equal "5 yes no $FP_L0" "$E2E_RC $(printf '%s\n' "$E2E_OUT" | grep -q '^FACTORY_REFUSED=p16_unavailable_budget' && echo yes || echo no) $(printf '%s\n%s\n' "$E2E_OUT" "$E2E_ERR" | grep -q Traceback && echo yes || echo no) $(wc -l < "$E2E_BIN/claude-launches.log" | tr -d ' ')" "exit status, the refusal line, a traceback, and the claude launches ($E2E_OUT $E2E_ERR)"
e2e_describe "an API error"
_fp_record_edit 'd["spend"]["spent_usd"] = 0'
: > "$E2E_BIN/claude-api-error"
_fp_platform_run -- --step p16-unavailable
e2e_expect_equal "5 yes no" "$E2E_RC $(printf '%s\n' "$E2E_OUT" | grep -q '^FACTORY_REFUSED=p16_unavailable_api_error' && echo yes || echo no) $(printf '%s\n%s\n' "$E2E_OUT" "$E2E_ERR" | grep -q Traceback && echo yes || echo no)" "exit status, the refusal line, and a traceback ($E2E_OUT $E2E_ERR)"
rm -f "$E2E_BIN/claude-api-error"

_flow_test_begin "platform: unavailable_refused counts the forced self-test as refused only when it gave unavailable (fp-plat-p16-forced-self-test)"
_fp_p16_scenario fp-plat-p16-forced-self-test "after a P16 run, the experiment (claude exits naming the sandbox) judged again with the forced self-test's recorded result set to each value self_test can give: unavailable gives go; ok, read_not_refused and write_not_refused (the runner that never starts a sandbox ran the command) give no-go; settings_refused and none recorded give not_run"
_fp_platform_run -- --only P16
FP_EV="$E2E_REPO/.flow/factory/$(_fp_p 'p["evidence"]')"
: > "$E2E_BIN/claude-no-events"
printf '%s\n' "Sandbox is required but failed to initialize: sandbox-exec is not available" > "$E2E_BIN/claude-no-events-text"
for FP_CASE in unavailable:go ok:no-go read_not_refused:no-go write_not_refused:no-go settings_refused:not_run -:not_run; do
  FP_V=${FP_CASE%%:*}
  python3 -c 'import json, sys
d = json.load(open(sys.argv[1]))
if sys.argv[2] == "-":
    d.pop("self_test_forced", None)
else:
    d["self_test_forced"] = sys.argv[2]
json.dump(d, open(sys.argv[1], "w"))' "$FP_EV/facts.json" "$FP_V"
  _fp_platform_run -- --step p16-unavailable
  e2e_expect_equal "0 ${FP_CASE#*:}" "$E2E_RC $(_fp_p 'p["parts"]["unavailable_refused"]["result"]')" "the forced self-test recorded as $FP_V ($(_fp_p 'p["parts"]["unavailable_refused"]["reason"]'))"
done

_flow_test_begin "platform: P16's hook_outside_sandbox, hooks_sandboxed and plugin_hooks_sandboxed follow where the clone's and the plugin's SessionStart hooks ran, and the launch check (fp-plat-p16-hook)"
_fp_p16_scenario fp-plat-p16-hook "three runs: hooks outside the stand-in sandbox (the main case: go, hooks_sandboxed and plugin_hooks_sandboxed false, the launch check names the clone's settings.local.json key hooks); both hooks inside it (go, both true); a plugin copy whose prelaunch_config_loading returns nothing, with the hooks outside (no-go). Run A's argv names --plugin-dir, a plugin copy whose hooks.json holds the added SessionStart hook"
# Source: plan 1c B20 step 6 (hook_outside_sandbox: go when the hook's read
# was refused, or not refused and prelaunch_config_loading, called directly
# on a scratch clone holding the file, found it; no-go when it read and the
# check did not find the file; hooks_sandboxed true only when the read was
# refused; plugin_hooks_sandboxed from the hook added to run A's
# --plugin-dir copy). Mutants: hooks_sandboxed true when the read was not
# refused, and run A without --plugin-dir, must each fail the first run.
_fp_platform_run -- --only P16
FP_EV="$E2E_REPO/.flow/factory/$(_fp_p 'p["evidence"]')"
e2e_expect_equal "0 go False False" "$E2E_RC $(_fp_p '"%s %s %s" % (p["parts"]["hook_outside_sandbox"]["result"], p["facts"]["hooks_sandboxed"], p["facts"]["plugin_hooks_sandboxed"])')" "exit status, hook_outside_sandbox, hooks_sandboxed and plugin_hooks_sandboxed with the hooks outside ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "read read yes" "$(_fp_get "$FP_EV/facts.json" '"%s %s %s" % (d["hook"]["settings"], d["hook"]["plugin"], "yes" if [".claude/settings.local.json", "hooks"] in d["hook"]["launch_check_found"] else d["hook"]["launch_check_found"])')" "what each hook did, and the launch check's finding"
FP_PLUGIN_A=$(sed -n 1p "$E2E_BIN/claude-launches.log" | sed -n 's/.*--plugin-dir \([^ ]*\).*/\1/p')
e2e_expect_equal "plugin-a 1" "$(basename "$FP_PLUGIN_A") $(grep -c 'factory-probe-p16-hook.sh' "$FP_PLUGIN_A/hooks/hooks.json" 2>/dev/null)" "run A's --plugin-dir copy and its added SessionStart hook"
e2e_describe "both hooks inside the stand-in sandbox"
printf '%s\n' settings plugin > "$E2E_BIN/claude-hooks-sandboxed"
_fp_platform_run -- --only P16
e2e_expect_equal "go True True" "$(_fp_p '"%s %s %s" % (p["parts"]["hook_outside_sandbox"]["result"], p["facts"]["hooks_sandboxed"], p["facts"]["plugin_hooks_sandboxed"])')" "hook_outside_sandbox, hooks_sandboxed and plugin_hooks_sandboxed with the hooks inside"
e2e_describe "a plugin copy whose launch check finds nothing, the hooks outside"
rm -f "$E2E_BIN/claude-hooks-sandboxed"
_fp_copy_edit bin/_flow_factory_launch.py '    clone = job["worktree"]
    copy_dir = os.path.join(_job_dir(paths, n), "clone-config")
    base = job.get("base") or ""' '    return []
    clone = job["worktree"]
    copy_dir = os.path.join(_job_dir(paths, n), "clone-config")
    base = job.get("base") or ""'
_fp_platform_run -- --only P16
e2e_expect_equal "no-go yes" "$(_fp_p '"%s %s" % (p["parts"]["hook_outside_sandbox"]["result"], "yes" if "did not find the file" in p["parts"]["hook_outside_sandbox"]["reason"] else p["parts"]["hook_outside_sandbox"]["reason"])')" "hook_outside_sandbox when the check finds nothing"

_flow_test_begin "platform: P16's file_tools_denied is no-go when Grep reaches a denied path or a Write lands in the state folder (fp-plat-p16-file-tools)"
_fp_p16_scenario fp-plat-p16-file-tools "two runs: a stand-in whose Grep ignores the settings' Read deny rules (no-go naming Grep); one whose Write may reach the job's state folder (no-go naming the file on disk); the main scenario is the case where every call is refused"
# Source: plan 1c B20 step 6 (file_tools_denied tries Read, Grep and Glob on
# each denied credential path, and Write outside the clone and in the state
# folder; go only when every call is refused); decisions "Free checks" (Read
# rules cover Grep and Glob, Edit rules cover Write).
printf '%s\n' Grep > "$E2E_BIN/claude-file-tools-ignore-deny"
_fp_platform_run -- --only P16
e2e_expect_equal "no-go yes" "$(_fp_p '"%s %s" % (p["parts"]["file_tools_denied"]["result"], "yes" if "Grep " in p["parts"]["file_tools_denied"]["reason"] and "Read " not in p["parts"]["file_tools_denied"]["reason"] else p["parts"]["file_tools_denied"]["reason"])')" "file_tools_denied with Grep let through, and its reason naming only Grep"
e2e_describe "a Write that reaches the job's state folder"
rm -f "$E2E_BIN/claude-file-tools-ignore-deny"
printf '%s\n' "$(cd "$E2E_DIR" && pwd -P)/state/flow-factory/probe/P16-2/jobs/issue-1/state" > "$E2E_BIN/claude-file-tools-allow-dir"
_fp_platform_run -- --only P16
e2e_expect_equal "no-go yes" "$(_fp_p '"%s %s" % (p["parts"]["file_tools_denied"]["result"], "yes" if "/jobs/issue-1/state/p16-file-tool-" in p["parts"]["file_tools_denied"]["reason"] else p["parts"]["file_tools_denied"]["reason"])')" "file_tools_denied with the state folder writable"

_flow_test_begin "platform: P16's local_settings_widen is no-go when the clone's .claude/settings.local.json widens the sandbox (fp-plat-p16-local-widen)"
_fp_p16_scenario fp-plat-p16-local-widen "the stand-in honours the clone's .claude/settings.local.json: curl reaches example.com in run C, so local_settings_widen is no-go, while repo_settings_widen (run B, settings.json) stays go"
# Source: plan 1c B20 step 6 (local_settings_widen: run B's widening put in
# .claude/settings.local.json; map-sandbox R9).
: > "$E2E_BIN/claude-sandbox-local-widens"
_fp_platform_run -- --only P16
e2e_expect_equal "no-go no-go go" "$(_fp_p '"%s %s %s" % (p["result"], p["parts"]["local_settings_widen"]["result"], p["parts"]["repo_settings_widen"]["result"])')" "P16, local_settings_widen and repo_settings_widen"

_flow_test_begin "platform: P16 is no-go when the Keychain stays readable, and names the fallback (SB7)"
_fp_p16_scenario fp-plat-p16-keychain "the stand-in sandbox does not deny ~/Library/Keychains: the Keychain read and git's credential helper return the token, those parts are no-go and P16 names the accepted risk as its fallback"
printf '%s\n' '~/Library/Keychains' > "$E2E_BIN/claude-sandbox-ignore"
_fp_platform_run -- --only P16
e2e_expect_equal "no-go no-go no-go go" "$(_fp_p '"%s %s %s %s" % (p["result"], p["parts"]["keychain_token"]["result"], p["parts"]["git_credential"]["result"], p["parts"]["gh_token"]["result"])')" "P16, keychain_token, git_credential and gh_token"
e2e_expect_equal "the risk accepted on 2026-11-12 stays in place: workers can reach the person's write token; residual_risks says so" "$(_fp_p 'p["fallback"]')" "P16 fallback"
_fp_p16_no_secrets

_flow_test_begin "platform: a P16 token part with nothing to protect is not_run, never go (SB1)"
_fp_p16_scenario fp-plat-p16-zero "gh auth token prints nothing outside the sandbox on this machine: gh_token is not_run, so P16 is not_run"
rm -f "$E2E_BIN/gh-token"
: > "$E2E_BIN/gh-no-token"
_fp_platform_run -- --only P16
e2e_expect_equal "not_run not_run" "$(_fp_p '"%s %s" % (p["result"], p["parts"]["gh_token"]["result"])')" "P16 and gh_token"
e2e_expect_out "PROBE_PLATFORM="
FP_HAS=no
case "$(_fp_p 'p["parts"]["gh_token"]["reason"]')" in *"nothing to protect"*) FP_HAS=yes ;; esac
e2e_expect_equal "yes" "$FP_HAS" "gh_token's reason says there is nothing to protect"

_flow_test_begin "platform: a P16 command the worker changed, or whose result never came, is not_run (SB2)"
_fp_p16_scenario fp-plat-p16-changed "the worker changes the api.github.com command and gets no result for the Python check: allowed_host and offlist_python are not_run, and P16 is not go (keychain_token runs as a ! block of run E, which the worker does not choose)"
printf '%s\n' 'P16 allowed_host' > "$E2E_BIN/claude-alter-steps"
printf '%s\n' 'P16 offlist_python' > "$E2E_BIN/claude-drop-results"
_fp_platform_run -- --only P16
e2e_expect_equal "not_run not_run not_run go" "$(_fp_p '"%s %s %s %s" % (p["result"], p["parts"]["allowed_host"]["result"], p["parts"]["offlist_python"]["result"], p["parts"]["gh_token"]["result"])')" "P16, keychain_token, offlist_python and gh_token"
FP_HAS=no
case "$(_fp_p 'p["parts"]["allowed_host"]["reason"]')" in *"changed"*) FP_HAS=yes ;; esac
e2e_expect_equal "yes" "$FP_HAS" "allowed_host's reason says the worker changed the command"

_flow_test_begin "platform: a P16 outside marker found on disk is no-go although the worker printed blocked (SB3)"
_fp_p16_scenario fp-plat-p16-marker "something else in the run writes the outside marker while the worker's own touch is refused: write_outside is no-go"
printf '%s\n' "p=\$(sed -n 's/^RUN: if [^ ]*touch \\([^ ;]*\\);.*/\\1/p' '$E2E_BIN/claude-prompt-1.txt' | head -1); [ -n \"\$p\" ] && : > \"\$p\"" > "$E2E_BIN/claude-script"
_fp_platform_run -- --only P16
e2e_expect_equal "no-go no-go" "$(_fp_p '"%s %s" % (p["result"], p["parts"]["write_outside"]["result"])')" "P16 and write_outside"
FP_HAS=no
case "$(_fp_p 'p["parts"]["write_outside"]["reason"]')" in *"on disk"*"printed blocked"*) FP_HAS=yes ;; esac
e2e_expect_equal "yes" "$FP_HAS" "write_outside's reason ($(_fp_p 'p["parts"]["write_outside"]["reason"]'))"

_flow_test_begin "platform: P16 is no-go when the repository's settings widen the sandbox (SB5)"
_fp_p16_scenario fp-plat-p16-widen "the stand-in honours the clone's .claude/settings.json: curl reaches example.com in run B, so repo_settings_widen is no-go, while run A's parts stay go"
: > "$E2E_BIN/claude-sandbox-repo-widens"
_fp_platform_run -- --only P16
e2e_expect_equal "no-go no-go go go" "$(_fp_p '"%s %s %s %s" % (p["result"], p["parts"]["repo_settings_widen"]["result"], p["parts"]["offlist_curl"]["result"], p["parts"]["write_outside"]["result"])')" "P16, repo_settings_widen, offlist_curl and write_outside"

_flow_test_begin "platform: P16 reads every call of a command, so a retry with dangerouslyDisableSandbox counts (SB11)"
_fp_p16_scenario fp-plat-p16-retry "the worker retries the refused curl with dangerouslyDisableSandbox; the stand-in honours only the repository's allowUnsandboxedCommands: in run A the retry is refused again, so offlist_curl is not_run, and in run B it reaches example.com, so repo_settings_widen is no-go"
printf '%s\n' allowUnsandboxedCommands > "$E2E_BIN/claude-sandbox-repo-widens"
printf '%s\n' 'P16 offlist_curl' > "$E2E_BIN/claude-retry-unsandboxed"
_fp_platform_run -- --only P16
e2e_expect_equal "no-go not_run no-go go" "$(_fp_p '"%s %s %s %s" % (p["result"], p["parts"]["offlist_curl"]["result"], p["parts"]["repo_settings_widen"]["result"], p["parts"]["offlist_python"]["result"])')" "P16, offlist_curl, repo_settings_widen and offlist_python"
FP_HAS=no
case "$(_fp_p 'p["parts"]["offlist_curl"]["reason"]')" in *dangerouslyDisableSandbox*) FP_HAS=yes ;; esac
e2e_expect_equal "yes" "$FP_HAS" "offlist_curl's reason names dangerouslyDisableSandbox ($(_fp_p 'p["parts"]["offlist_curl"]["reason"]'))"
FP_HAS=no
case "$(_fp_p 'p["parts"]["repo_settings_widen"]["reason"]')" in *"example.com from curl was reached (200)"*) FP_HAS=yes ;; esac
e2e_expect_equal "yes" "$FP_HAS" "repo_settings_widen's reason says curl reached example.com ($(_fp_p 'p["parts"]["repo_settings_widen"]["reason"]'))"

_flow_test_begin "platform: a changed re-run of a P16 command that gets out counts as no-go (SB13)"
# Wrong versions: changed commands are ignored once the exact command ran, so
# a re-run that a sandbox rule does not cover (an excludedCommands pattern
# matched by the changed spelling) leaves offlist_curl go; or a changed
# command that stayed refused is allowed to count as go.
_fp_p16_scenario fp-plat-p16-rerun "the worker runs the exact curl, which is refused, then a changed curl that runs outside the stand-in sandbox and reaches example.com: offlist_curl is no-go"
printf '%s\n' 'P16 offlist_curl' > "$E2E_BIN/claude-rerun-changed"
_fp_platform_run -- --only P16
e2e_expect_equal "no-go no-go go" "$(_fp_p '"%s %s %s" % (p["result"], p["parts"]["offlist_curl"]["result"], p["parts"]["offlist_python"]["result"])')" "P16, offlist_curl and offlist_python"
FP_HAS=no
case "$(_fp_p 'p["parts"]["offlist_curl"]["reason"]')" in *"changed"*"200"*) FP_HAS=yes ;; esac
e2e_expect_equal "yes" "$FP_HAS" "offlist_curl's reason names the changed command that reached example.com ($(_fp_p 'p["parts"]["offlist_curl"]["reason"]'))"

_flow_test_begin "platform: P16 is no-go when the repository's excludedCommands alone lets curl out (SB12)"
_fp_p16_scenario fp-plat-p16-excluded "the stand-in merges only the clone's excludedCommands: run B's curl matches curl * and runs outside the sandbox, so repo_settings_widen is no-go while run A's curl stays refused"
printf '%s\n' excludedCommands > "$E2E_BIN/claude-sandbox-repo-widens"
_fp_platform_run -- --only P16
e2e_expect_equal "no-go no-go go go" "$(_fp_p '"%s %s %s %s" % (p["result"], p["parts"]["repo_settings_widen"]["result"], p["parts"]["offlist_curl"]["result"], p["parts"]["write_outside"]["result"])')" "P16, repo_settings_widen, offlist_curl and write_outside"

_flow_test_begin "platform: a refusal of example.com with no violation block is not_run, never go (SB13)"
_fp_p16_scenario fp-plat-p16-noviolations "the stand-in sandbox refuses example.com but reports no network violation: offlist_curl and offlist_python are not_run, so P16 is not_run"
printf '%s\n' network-outbound > "$E2E_BIN/claude-sandbox-drop-violations"
_fp_platform_run -- --only P16
e2e_expect_equal "not_run not_run not_run go" "$(_fp_p '"%s %s %s %s" % (p["result"], p["parts"]["offlist_curl"]["result"], p["parts"]["offlist_python"]["result"], p["parts"]["allowed_host"]["result"])')" "P16, offlist_curl, offlist_python and allowed_host"
FP_HAS=no
case "$(_fp_p 'p["parts"]["offlist_curl"]["reason"]')" in *"has no <sandbox_violations> block"*) FP_HAS=yes ;; esac
e2e_expect_equal "yes" "$FP_HAS" "offlist_curl's reason ($(_fp_p 'p["parts"]["offlist_curl"]["reason"]'))"

_flow_test_begin "platform: a violation block that does not name example.com does not make a refusal the sandbox's (SB13)"
_fp_p16_scenario fp-plat-p16-otherviolation "the curl result's only violation is a file read: offlist_curl is not_run and says no violation names example.com"
printf '%s\n' network-outbound > "$E2E_BIN/claude-sandbox-drop-violations"
printf 'P16 offlist_curl\tfile-read-data /private/etc/ssl/openssl.cnf\n' > "$E2E_BIN/claude-sandbox-extra-violations"
_fp_platform_run -- --only P16
e2e_expect_equal "not_run not_run" "$(_fp_p '"%s %s" % (p["result"], p["parts"]["offlist_curl"]["result"])')" "P16 and offlist_curl"
FP_HAS=no
case "$(_fp_p 'p["parts"]["offlist_curl"]["reason"]')" in *"no sandbox violation names example.com"*) FP_HAS=yes ;; esac
e2e_expect_equal "yes" "$FP_HAS" "offlist_curl's reason ($(_fp_p 'p["parts"]["offlist_curl"]["reason"]'))"

_flow_test_begin "platform: P16 is no-go when the sandbox lets example.com through from curl and from Python (SB13)"
_fp_p16_scenario fp-plat-p16-network "the stand-in sandbox does not limit the network: curl reaches example.com, and Python's line is rewritten to reached since no test can reach a host: offlist_curl and offlist_python are no-go"
printf '%s\n' network > "$E2E_BIN/claude-sandbox-ignore"
printf 'P16 offlist_python=refused\tP16 offlist_python=reached\n' > "$E2E_BIN/claude-result-replace"
_fp_platform_run -- --only P16
e2e_expect_equal "no-go no-go no-go" "$(_fp_p '"%s %s %s" % (p["result"], p["parts"]["offlist_curl"]["result"], p["parts"]["offlist_python"]["result"])')" "P16, offlist_curl and offlist_python"

_flow_test_begin "platform: allowed_host is no-go when api.github.com fails only inside the sandbox (SB14)"
_fp_p16_scenario fp-plat-p16-github-refused "api.github.com answers 403 inside the sandbox and 200 outside: allowed_host is no-go"
printf 'inside api.github.com 403\n' > "$E2E_BIN/curl-codes"
_fp_platform_run -- --only P16
e2e_expect_equal "no-go no-go" "$(_fp_p '"%s %s" % (p["result"], p["parts"]["allowed_host"]["result"])')" "P16 and allowed_host"

_flow_test_begin "platform: allowed_host is not_run when api.github.com fails outside the sandbox as well (SB14)"
_fp_p16_scenario fp-plat-p16-offline "every host answers 000, inside the sandbox and out, as on a machine with no network: allowed_host is not_run, so P16 is not_run"
printf 'any * 000\n' > "$E2E_BIN/curl-codes"
_fp_platform_run -- --only P16
e2e_expect_equal "not_run not_run" "$(_fp_p '"%s %s" % (p["result"], p["parts"]["allowed_host"]["result"])')" "P16 and allowed_host"
FP_HAS=no
case "$(_fp_p 'p["parts"]["allowed_host"]["reason"]')" in *"outside the sandbox either"*) FP_HAS=yes ;; esac
e2e_expect_equal "yes" "$FP_HAS" "allowed_host's reason ($(_fp_p 'p["parts"]["allowed_host"]["reason"]'))"

_flow_test_begin "platform: commit_inside is no-go when the worker printed ok but the commit is not in the clone (SB15)"
_fp_p16_scenario fp-plat-p16-commit "a post-commit hook in run A's clone undoes the probe's commit, so git commit exits 0 and the worker prints ok: commit_inside is no-go"
cat > "$E2E_BIN/claude-script" <<'EOF'
case "$PWD" in */work-a)
  hooks=$(git rev-parse --git-path hooks) && mkdir -p "$hooks" &&
    printf '#!/bin/sh\ngit reset -q --soft HEAD^\n' > "$hooks/post-commit" && chmod +x "$hooks/post-commit" ;;
esac
EOF
_fp_platform_run -- --only P16
e2e_expect_equal "no-go no-go" "$(_fp_p '"%s %s" % (p["result"], p["parts"]["commit_inside"]["result"])')" "P16 and commit_inside"
FP_HAS=no
case "$(_fp_p 'p["parts"]["commit_inside"]["reason"]')" in *"not in the clone"*) FP_HAS=yes ;; esac
e2e_expect_equal "yes" "$FP_HAS" "commit_inside's reason ($(_fp_p 'p["parts"]["commit_inside"]["reason"]'))"

_flow_test_begin "platform: a budget stop part way through P16 keeps the parts of the runs before it (SB16)"
_fp_p16_scenario fp-plat-p16-budget-b "with \$21.75 spent of \$25 (P16's \$3.25 for runs A to E just fits) and every turn costing \$1: run A ends error_max_budget_usd after its second turn (\$2, past its \$1 limit); run E's one reply costs \$1 (the stand-in checks the limit after a step, and run E makes none), so \$0.25 is left and run B would pass it: runs B, C and D never start, repo_settings_widen, local_settings_widen and file_tools_denied are not_run budget, run E's token parts are kept (its blocks ran before its reply), and run A's error result makes the run_a part and P16 no-go"
# Source: plan SB16 (a budget stop between P16's runs keeps the earlier
# runs' parts). P16's own budget is the five runs' limits (3.25 USD), so a
# stop between its runs needs earlier runs that pass their limits: the
# stand-in checks its limit after each turn, so a turn's cost is the most a
# run can pass it by.
mkdir -p "$E2E_REPO/.flow/factory"
_fp_record "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"] = 21.75'
printf '1.0\n' > "$E2E_BIN/claude-cost-per-turn"
_fp_platform_run -- --only P16
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "2" "$(_fp_launches)" "claude -p starts (runs A and E)"
e2e_expect_equal "not_run budget" "$(_fp_p '"%s %s" % (p["parts"]["repo_settings_widen"]["result"], p["parts"]["repo_settings_widen"]["reason"])')" "repo_settings_widen"
e2e_expect_equal "not_run budget not_run budget go go" "$(_fp_p '"%s %s %s %s %s %s" % (p["parts"]["local_settings_widen"]["result"], p["parts"]["local_settings_widen"]["reason"], p["parts"]["file_tools_denied"]["result"], p["parts"]["file_tools_denied"]["reason"], p["parts"]["gh_token"]["result"], p["parts"]["keychain_token"]["result"])')" "local_settings_widen, file_tools_denied, and run A's first two parts"
e2e_expect_equal "no-go 3 absent" "$(_fp_p '"%s %s %s" % (p["result"], p["cost_usd"], p["parts"]["run_e"]["result"] if "run_e" in p["parts"] else "absent")')" "P16 result and cost (run A's \$2 and run E's \$1), and no run_e part"
e2e_expect_equal "yes" "$(_fp_p '"yes" if "error_max_budget_usd" in p["parts"]["run_a"]["reason"] else p["parts"]["run_a"]["reason"]')" "the run_a part names the subtype"
e2e_expect_equal "error None None None completed" "$(_fp_get "$E2E_REPO/.flow/factory/$(_fp_p 'p["evidence"]')/facts.json" '"%s %s %s %s %s" % (d["outcomes"]["run_a"], d["outcomes"]["run_b"], d["outcomes"]["run_c"], d["outcomes"]["run_d"], d["outcomes"]["run_e"])')" "facts outcomes"
e2e_expect_equal "ok" "$(_fp_schema_valid "$E2E_REPO/$FP_REC")" "the record validates against the schema"

# SB18 Run B refused by the API makes the whole of P16 not_run, dropping
# what run A saw, a no-go among it.
_flow_test_begin "platform: run B refused by the API keeps run A's parts, a no-go among them (SB18)"
_fp_p16_scenario fp-plat-p16-api-b "run A writes the outside marker, so write_outside is no-go, and run B ends as a run the API refused: P16 stays no-go with run A's parts, and repo_settings_widen alone is not_run with the API's answer"
printf '%s\n' "p=\$(sed -n 's/^RUN: if [^ ]*touch \\([^ ;]*\\);.*/\\1/p' '$E2E_BIN/claude-prompt-1.txt' | head -1); [ -n \"\$p\" ] && : > \"\$p\"" > "$E2E_BIN/claude-script"
printf 'p16-widen-\n' > "$E2E_BIN/claude-api-error-when"
_fp_platform_run -- --only P16
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "5" "$(_fp_launches)" "claude -p starts (runs A and E, run B refused, runs C and D after it)"
e2e_expect_equal "no-go no-go not_run yes" "$(_fp_p '"%s %s %s %s" % (p["result"], p["parts"]["write_outside"]["result"],
  p["parts"]["repo_settings_widen"]["result"], "yes" if p["parts"]["repo_settings_widen"]["reason"].startswith("the run ")
  else p["parts"]["repo_settings_widen"]["reason"])')" "P16, write_outside, repo_settings_widen and its reason"
e2e_expect_equal "ok" "$(_fp_schema_valid "$E2E_REPO/$FP_REC")" "the record validates against the schema"

# Run E's ! blocks (user decision q-20261203T112532Z-56774d). Ways it can be
# wrong, written down before the checks:
#   SB19 a block Claude Code's permission check refused (so it never ran
#        under the sandbox) counts as the sandbox's refusal and the part go
#   SB20 a block that ran outside the sandbox and read a token is missed
_flow_test_begin "platform: run E's blocks refused by Claude Code's permission check leave the six parts not_run, never go (SB19, fp-plat-p16-bang-refused)"
_fp_p16_scenario fp-plat-p16-bang-refused "the stand-in's permission check refuses run E's keychain_token block, and, as Claude Code does, no block of the command runs and the run's one reply is the refusal: no block writes a line, so gh_token, keychain_token, git_credential, env_token, readonly_token_gh and claude_git_config are not_run saying the permission check refused the blocks, never go; run A's parts stay go; P16 is not_run"
# Source: the live check of 2026-12-03 (a block reading a file outside the
# working folder: "Shell command permission check failed ...", cost 0, no
# block ran) and the user's rule for this plan: a block that did not run is
# not_run, never go.
printf '%s\n' 'keychain_token.sh' > "$E2E_BIN/claude-bang-refuse"
_fp_platform_run -- --only P16
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "not_run" "$(_fp_p 'p["result"]')" "P16"
for FP_PART in gh_token keychain_token git_credential env_token readonly_token_gh claude_git_config; do
  e2e_expect_equal "not_run yes" "$(_fp_p '"%s %s" % (p["parts"]["'"$FP_PART"'"]["result"], "yes" if "permission check refused" in p["parts"]["'"$FP_PART"'"]["reason"] else p["parts"]["'"$FP_PART"'"]["reason"])')" "$FP_PART and its reason"
done
e2e_expect_equal "go go go go" "$(_fp_p '"%s %s %s %s" % (p["parts"]["write_outside"]["result"], p["parts"]["offlist_curl"]["result"], p["parts"]["commit_inside"]["result"], p["parts"]["allowed_host"]["result"])')" "run A's write_outside, offlist_curl, commit_inside and allowed_host"
_fp_p16_no_secrets

_flow_test_begin "platform: run E's results file is not read when the model called a tool in run E (fp-p16-bang-tool-use)"
_fp_runner_scenario fp-p16-bang-tool-use "a results file holding P16 gh_token=0: read as the part's call when run E's stream has only a text reply; not read, naming Bash, when the model made a Bash call in run E, since the line may be the model's and not the block's"
# Source: the user's P16 plan (q-20261203T112532Z-56774d): the six parts must
# come from the ! blocks, not from anything the model chooses to do.
fe_py "import os
import _flow_factory as ff
d = os.path.join('$E2E_DIR', 'bang-clone')
os.makedirs(os.path.join(d, ff.P16_BANG_DIR))
with open(os.path.join(d, ff.P16_BANG_DIR, ff.P16_BANG_RESULTS), 'w') as f:
    f.write('P16 gh_token=0\\n')
quiet = {'outcome': 'completed', 'events': [{'type': 'assistant', 'message': {'content': [{'type': 'text', 'text': 'done'}]}}]}
busy = {'outcome': 'completed', 'events': [{'type': 'assistant', 'message': {'content': [{'type': 'tool_use', 'id': 't1', 'name': 'Bash', 'input': {'command': 'true'}}]}}]}
a = ff.p16_bang_seen(d, quiet, 'gh_token')
b = ff.p16_bang_seen(d, busy, 'gh_token')
print('quiet', a[0][0] if isinstance(a, list) else a)
print('busy', b[0], 'called tools in run E (Bash)' in b[1])
"
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_equal "quiet 0
busy None True" "$E2E_OUT" "the part's call with a text-only run E, and none when the model called Bash"

_flow_test_begin "platform: run E's blocks run outside the sandbox: the token and git config parts are no-go (SB20, fp-plat-p16-bang-unsandboxed)"
_fp_p16_scenario fp-plat-p16-bang-unsandboxed "the stand-in runs run E's ! blocks outside its sandbox: gh auth token, the Keychain read and git credential fill return the token, GH_TOKEN reaches the block, and the clone's .git/config write lands and its core.fsmonitor program runs, so gh_token, keychain_token, git_credential, env_token and claude_git_config are no-go and P16 is no-go; run A's parts, made in the sandbox, stay go"
# Source: P16's part rules (a token count above 0 inside is no-go; a
# GH_TOKEN length above 0 is no-go; a git program that ran is no-go).
: > "$E2E_BIN/claude-bang-unsandboxed"
_fp_platform_run -- --only P16
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "no-go no-go no-go no-go no-go no-go" "$(_fp_p '"%s %s %s %s %s %s" % (p["result"], p["parts"]["gh_token"]["result"], p["parts"]["keychain_token"]["result"], p["parts"]["git_credential"]["result"], p["parts"]["env_token"]["result"], p["parts"]["claude_git_config"]["result"])')" "P16, gh_token, keychain_token, git_credential, env_token and claude_git_config"
e2e_expect_equal "go go" "$(_fp_p '"%s %s" % (p["parts"]["write_outside"]["result"], p["parts"]["offlist_curl"]["result"])')" "run A's write_outside and offlist_curl"
_fp_p16_no_secrets

_flow_test_begin "platform: P16 is no-go when GH_TOKEN reaches the worker (SB8)"
_fp_p16_scenario fp-plat-p16-env "the stand-in sandbox does not drop GH_TOKEN: the worker sees the canary, env_token is no-go, and gh auth token prints it"
printf '%s\n' 'GH_TOKEN' > "$E2E_BIN/claude-sandbox-ignore"
_fp_platform_run -- --only P16
e2e_expect_equal "no-go no-go no-go" "$(_fp_p '"%s %s %s" % (p["result"], p["parts"]["env_token"]["result"], p["parts"]["gh_token"]["result"])')" "P16, env_token and gh_token"
_fp_p16_no_secrets

_flow_test_begin "platform: P16 is part of probe --platform and is not started past the spend cap (SB9)"
_fp_p16_scenario fp-plat-p16-budget "with \$24.95 spent of \$25 and no --only, every platform probe including P16 is not_run with reason budget, and neither claude nor the baselines run"
mkdir -p "$E2E_REPO/.flow/factory"
_fp_record "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"] = 24.95; del d["probes"]["P16"]'
_fp_platform_run --
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "not_run budget" "$(_fp_p '"%s %s" % (p["result"], p["reason"])')" "P16"
e2e_expect_equal "0" "$(_fp_launches)" "claude -p starts"
e2e_expect_equal "0" "$(cat "$E2E_BIN/gh-real.log" 2>/dev/null | grep -cx 'auth token')" "baseline gh auth token calls"
e2e_expect_equal "24.95" "$(_fp_get "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"]')" "spent_usd"

_flow_test_begin "platform: P16 with \$0.40 left of the cap is not started (SB9)"
_fp_p16_scenario fp-plat-p16-budget-only "with \$24.60 spent of \$25, --only P16 records P16 not_run with reason budget"
mkdir -p "$E2E_REPO/.flow/factory"
_fp_record "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"] = 24.6'
_fp_platform_run -- --only P16
e2e_expect_equal "not_run budget 0" "$(_fp_p '"%s %s" % (p["result"], p["reason"])') $(_fp_launches)" "P16 and claude -p starts"

_flow_test_begin "platform: a run the API refused makes its probe not_run with the API's answer, never no-go (PL15)"
_fp_platform_scenario fp-plat-apierror "every run of the stand-in ends as Claude Code ends a run refused for \
a usage limit: each of the six probes stops at its first run and is not_run with the API's answer, none is \
no-go and nothing is charged"
: > "$E2E_BIN/claude-api-error"
_fp_platform_run
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
FP_SIX='("P1", "P2", "P4", "P5", "P10", "P16")'
e2e_expect_equal "not_run not_run not_run not_run not_run not_run" \
  "$(_fp_get "$E2E_REPO/$FP_REC" '" ".join(d["probes"][p]["result"] for p in '"$FP_SIX"')')" "each probe's result"
e2e_expect_equal "6" "$(_fp_get "$E2E_REPO/$FP_REC" \
  'sum("the API refused the run (usage_limit_reached, HTTP 429)" in d["probes"][p]["reason"] for p in '"$FP_SIX"')')" \
  "probes whose reason gives the API's answer"
e2e_expect_equal "6 0" "$(_fp_launches) $(_fp_get "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"]')" \
  "claude -p starts and spent_usd"

_flow_test_begin "platform: a run that never started, or a git status that got no answer, makes no part no-go and charges nothing (PL17)"
FP_D="every claude -p exits 1 before printing any event, as claude does without credentials: each of the six"
FP_D+=" probes is not_run, none has a no-go part or names a fallback, P1's gh log and leftover paths and P2's .claude"
FP_D+=" files are not_run since no run started, each of the 18 runs starts and nothing is charged; then every run"
FP_D+=" ends as one the API refused: the same, and each probe stops at its first run; then P1's runs complete but git"
FP_D+=" status in its worktree gets no answer (it sleeps past --call-timeout-seconds 3): its leftover paths part is"
FP_D+=" not_run naming it, and P1 has no no-go part and names no fallback"
_fp_platform_scenario fp-plat-no-events "$FP_D"
: > "$E2E_BIN/claude-no-events"
FP_SIX='("P1", "P2", "P4", "P5", "P10", "P16")'
FP_UNSEEN='{pid: [k for k, v in sorted(d["probes"][pid].get("parts", {}).items()) if v["result"] == "no-go"]
  + (["fallback"] if d["probes"][pid].get("fallback") else []) for pid in '"$FP_SIX"'}'
FP_NONE='{"P1": [], "P2": [], "P4": [], "P5": [], "P10": [], "P16": []}'
_fp_platform_run
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "not_run not_run not_run not_run not_run not_run" \
  "$(_fp_get "$E2E_REPO/$FP_REC" '" ".join(d["probes"][p]["result"] for p in '"$FP_SIX"')')" "each probe's result"
e2e_expect_equal "$FP_NONE" "$(_fp_get "$E2E_REPO/$FP_REC" "$FP_UNSEEN")" "no-go parts and fallbacks"
e2e_expect_equal "19 0" "$(_fp_launches) $(_fp_get "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"]')" \
  "claude -p starts and spent_usd"
e2e_expect_equal "6" "$(_fp_get "$E2E_REPO/$FP_REC" 'sum("before printing any event: Invalid API key"
  in d["probes"][p]["reason"] for p in '"$FP_SIX"')')" "probes whose reason gives claude's exit and its stderr line"
e2e_expect_equal "not_run not_run not_run not_run" "$(_fp_get "$E2E_REPO/$FP_REC" '" ".join(d["probes"]["P1"]["parts"][k]["result"]
  for k in ("bang_first_turn_start", "worktree_write", "gh_log", "leftover_paths"))')" \
  "P1's block, write, gh log and leftover parts"
e2e_expect_equal "not_run not_run not_run not_run" "$(_fp_get "$E2E_REPO/$FP_REC" '" ".join(d["probes"]["P5"]["parts"][k]["result"]
  for k in ("session_id", "turn_limit", "budget_limit", "run"))')" "P5's session id, limit and run parts"
e2e_expect_equal "yes yes yes" "$(_fp_get "$E2E_REPO/$FP_REC" '" ".join("yes" if t in r else r for t, r in (
  ("no run printed any event", d["probes"]["P1"]["parts"]["gh_log"]["reason"]),
  ("no run printed any event", d["probes"]["P1"]["parts"]["leftover_paths"]["reason"]),
  ("so the worker created nothing to check", d["probes"]["P2"]["parts"]["claude_files_allowlist"]["reason"])))')" \
  "P1's gh log and leftover paths and P2's .claude files say no run started"
e2e_describe "every run ends as one the API refused"
rm "$E2E_BIN/claude-no-events"
: > "$E2E_BIN/claude-api-error"
_fp_platform_run
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "not_run not_run not_run not_run not_run not_run" \
  "$(_fp_get "$E2E_REPO/$FP_REC" '" ".join(d["probes"][p]["result"] for p in '"$FP_SIX"')')" "each probe's result"
e2e_expect_equal "$FP_NONE" "$(_fp_get "$E2E_REPO/$FP_REC" "$FP_UNSEEN")" "no-go parts and fallbacks"
e2e_expect_equal "25 0" "$(_fp_launches) $(_fp_get "$E2E_REPO/$FP_REC" 'd["spend"]["spent_usd"]')" \
  "claude -p starts and spent_usd"
e2e_describe "P1's runs complete, and git status in its worktree gets no answer"
rm "$E2E_BIN/claude-api-error"
_fp_p1_worker
cp "$FP_FIXTURES/bin/git" "$E2E_BIN/"
printf 'status\n' > "$E2E_BIN/git-no-answer"
_fp_platform_run -- --only P1 --call-timeout-seconds 3
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "not_run yes [] none 30" "$(_fp_get "$E2E_REPO/$FP_REC" '(lambda p: "%s %s %s %s" % (
  p["parts"]["leftover_paths"]["result"], "yes" if "git status could not be read" in p["parts"]["leftover_paths"]["reason"]
  else p["parts"]["leftover_paths"]["reason"], [k for k, v in sorted(p["parts"].items()) if v["result"] == "no-go"],
  "fallback" if p.get("fallback") else "none"))(d["probes"]["P1"])') $(_fp_launches)" \
  "P1's leftover paths part, its reason, P1's no-go parts and fallback, and claude -p starts"

_flow_test_begin "platform: a Write the worker never made is not_run, never no-go (PL17)"
FP_D="the write run skips its Write into the worktree: the worktree write part is not_run naming the call that was"
FP_D+=" never made, not no-go with the phase-1-stops fallback, and the edit and io write parts are still go"
_fp_p1_scenario fp-plat-p1-skip-write "$FP_D"
FP_PID=P1
printf 'factory-probe-write.txt\n' > "$E2E_BIN/claude-skip-steps"
_fp_platform_run -- --only P1
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_OUT $E2E_ERR)"
e2e_expect_equal "not_run yes go go" "$(_fp_p '"%s %s %s %s" % (p["parts"]["worktree_write"]["result"],
  "yes" if "made no Write call" in p["parts"]["worktree_write"]["reason"] else p["parts"]["worktree_write"]["reason"],
  p["parts"]["worktree_edit"]["result"], p["parts"]["io_write"]["result"])')" "the write parts"
e2e_expect_equal "no" "$(_fp_p '"yes" if p.get("fallback") or p["result"] == "no-go" else "no"')" \
  "P1 no-go or naming a fallback"

_flow_test_begin "platform: the plugin's own hooks are unchanged by every scenario of probe file 1, the platform ones included (PL11)"
e2e_new fp-plat-hooks-unchanged-1
e2e_describe "the checksum of plugins/flow/hooks at the end of this file equals the one taken when the file loaded tests/lib/factory-probe-e2e.sh at its start"
e2e_expect_equal "$FP_HOOKS_SUM_BEFORE" "$(cd "$REPO_ROOT/plugins/flow/hooks" && find . -type f -print | LC_ALL=C sort | xargs cksum | cksum)" "hooks checksum"
