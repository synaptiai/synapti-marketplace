# shellcheck shell=bash
# The automatic environment re-run's write check (plan 1c B9 step 4; design
# phasing L29, worker_github_access L81-L82): when
# flow.factory.worker.ghTokenKeychainService is set and P3's facts name the
# repository and API base its token check went to, the re-run reads the
# read-only token and sends the three writes built to be refused; any answer
# but 403, or none within the re-run's deadline, fails it with
# check=worker_token, which pauses every launch.
#
# This file starts a local HTTP stub (the `e2e_stub_start recheck` lines), so
# the CI workflow keeps it off the macOS runner, where a stub scenario takes
# 13 s or more; the other staleness scenarios stay in
# e2e-factory-engine-staleness.test.sh.
#
# Ways it can be wrong, written down before the checks:
#   TC1 the re-run passes when a write is accepted (2xx), or answered 422,
#       401 or not at all, so a token that can write still starts workers
#   TC2 the requests carry the person's token, or none, instead of the
#       Keychain's read-only token
#   TC3 with the setting unset the re-run still sends requests, or fails,
#       although no worker could launch anyway
#   TC4 a Keychain read that never answers holds the re-run past its
#       deadline, or passes it

{ [ -n "${REPO_ROOT:-}" ] && declare -F _flow_assert_fail >/dev/null \
    && source "$REPO_ROOT/plugins/flow/tests/lib/e2e.sh"; } || {
  printf '%s\n' "cannot load tests/lib/e2e.sh; run this file with plugins/flow/tests/run.sh" >&2
  return 1 2>/dev/null; exit 1
}
source "$REPO_ROOT/plugins/flow/tests/lib/factory-e2e.sh" || {
  printf '%s\n' "cannot load tests/lib/factory-e2e.sh" >&2
  return 1 2>/dev/null; exit 1
}

TC_PERSON="fe-person-gh-token-tc-5e21"
TC_403='{"status": 403, "body": {"message": "Resource not accessible by personal access token"}}'

# tc_seed — the person's token masked as <t1> in the artifact, the scratch
# repository, the harness record with P3's facts naming the recheck stub,
# and the token setting.
tc_seed() {
  fe_mask_text "$TC_PERSON" '<t1>'
  e2e_repo main
  fe_record
  fe_enable
  fe_record_token_check "$(e2e_stub_url recheck)"
}

# tc_recheck <seconds> — environment_recheck with that deadline, under the
# global lock, with the person's GH_TOKEN in the environment; prints its
# answer, state.json's env_failed_check, launch_gate for a worker, the
# environment status line, and how long it took in whole seconds.
tc_recheck() {
  fe_py "import json, os, sys, time
os.environ['GH_TOKEN'] = '$TC_PERSON'
import _flow_factory_jobs as j, _flow_factory_staleness as s
p = j.resolve()
t0 = time.time()
with j.global_lock(p, 5):
    r = s.environment_recheck(p.fdir, t0 + $1)
took = time.time() - t0
print('recheck=%s' % json.dumps(r, sort_keys=True))
print('failed=%s' % j.read_state(p).get('env_failed_check'))
print('gate=%s' % s.launch_gate(p.fdir, 'worker', j.setting))
print('lines=%s' % [ln for ln in s.status_lines(p.fdir, j.setting) if 'environment' in ln])
print('within=%s' % (took <= $1 + 1))"
}

# tc_calls — "METHOD path" of each request the recheck stub received.
tc_calls() { jq -r '.method + " " + .path' "$(e2e_stub_log recheck)"; }
tc_bearers() { jq -r '.headers.authorization // ""' "$(e2e_stub_log recheck)" | sort -u | tr '\n' '|'; }

TC_FAILED_LINE="lines=['PAUSED probes_failed=environment check=worker_token next: flow-factory.sh probe --environment (from a terminal when check=signing)']"

_flow_test_begin "token check: three 403s pass the re-run, with the Keychain's token on every request (ST-T1; TC1, TC2)"
fe_new tc-403
e2e_describe "the stub answers 403 to every request; P3's facts name flow-e2e/scratch on the stub: the re-run passes, and the stub saw the three writes, each with the read-only token, never the person's"
e2e_stub_start recheck "$TC_403"
tc_seed
tc_recheck 20
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_line 'recheck={"check": null, "ok": true, "recorded": true}'
e2e_expect_line "failed=None"
e2e_expect_line "gate=None"
e2e_expect_equal "POST /repos/flow-e2e/scratch/labels
POST /repos/flow-e2e/scratch/pulls
PUT /repos/flow-e2e/scratch/contents/flow-factory-probe-write-check.txt" "$(tc_calls)" "the requests the stub received"
e2e_expect_equal "Bearer $FE_TOKEN|" "$(tc_bearers)" "the Authorization headers"

_flow_test_begin "token check: a 422, a 401 or no answer fails the re-run with check=worker_token and pauses launches (ST-T1; TC1)"
for TC_CASE in 422 401 none; do
  fe_new "tc-$TC_CASE"
  case "$TC_CASE" in
    422)
      e2e_describe "the stub answers 403, then 422 to the pulls write, then 403: the re-run fails with check=worker_token, and launches are refused"
      e2e_stub_start recheck '{"replies": [{"status": 403, "body": {"message": "no"}}, {"status": 422, "body": {"message": "Validation Failed"}}, {"status": 403, "body": {"message": "no"}}]}' ;;
    401)
      e2e_describe "the stub answers 401 to every request: the re-run fails with check=worker_token, and launches are refused"
      e2e_stub_start recheck '{"status": 401, "body": {"message": "Bad credentials"}}' ;;
    none)
      e2e_describe "the stub waits 30 s before any answer and the re-run has 6 s: the re-run fails with check=worker_token within its deadline, and launches are refused"
      e2e_stub_start recheck '{"status": 403, "delay_ms": 30000, "body": {"message": "no"}}' ;;
  esac
  tc_seed
  tc_recheck 6
  e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_ERR)"
  e2e_expect_line 'recheck={"check": "worker_token", "ok": false, "recorded": true}'
  e2e_expect_line "failed=worker_token"
  e2e_expect_line "gate=PROBES_STALE=environment"
  e2e_expect_line "$TC_FAILED_LINE"
  e2e_expect_line "within=True"
done

_flow_test_begin "token check: with the setting unset the re-run sends nothing and passes (ST-T2; TC3)"
fe_new tc-setting-unset
e2e_describe "flow.factory.worker.ghTokenKeychainService null in the user file, P3's facts name the stub: the re-run passes and the stub receives no request"
e2e_stub_start recheck "$TC_403"
tc_seed
fe_settings '{"flow": {"factory": {"enabled": true, "worker": {"ghTokenKeychainService": null}}}}'
tc_recheck 20
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_line 'recheck={"check": null, "ok": true, "recorded": true}'
e2e_expect_equal "0" "$(e2e_stub_requests recheck)" "requests to the stub"
e2e_expect_equal "" "$(cat "$E2E_BIN/security-calls.log" 2>/dev/null)" "Keychain lookups"

_flow_test_begin "token check: a Keychain read that never answers fails the re-run within its deadline (ST-T3; TC4)"
fe_new tc-keychain-hangs
e2e_describe "the Keychain stand-in never answers; the re-run has 6 s: it ends within them with check=worker_token, and the stub receives no request"
e2e_stub_start recheck "$TC_403"
tc_seed
printf 'hang\n' > "$E2E_BIN/security-behaviour"
tc_recheck 6
e2e_expect_equal "0" "$E2E_RC" "exit status ($E2E_ERR)"
e2e_expect_line 'recheck={"check": "worker_token", "ok": false, "recorded": true}'
e2e_expect_line "within=True"
e2e_expect_equal "0" "$(e2e_stub_requests recheck)" "requests to the stub"
