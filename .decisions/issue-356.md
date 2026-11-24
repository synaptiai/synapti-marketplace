---
issue: 356
created: '2026-11-24T08:05:59Z'
artifacts:
- type: workflow-run
  captured_at: '2026-11-24T08:05:59Z'
  workflow: start-issue
  run_id: 2026-11-24T080439Z-issue-356
  status: active
- type: escalation-asked
  captured_at: '2026-11-24T08:27:42Z'
  question_id: q-20261124T082742Z-3602c7
  blocking: 'yes'
  class: decision
  command: /flow:start 356 (plan)
  situation:
  - After 1c every launch row still reads cost_cap_reached (1g)
  - so the shipped next launches nothing; AC5
  - AC7 and AC8 can only run through the test entry point
  - and the headless answer path after a park
- type: escalation-asked
  captured_at: '2026-11-24T08:27:43Z'
  question_id: q-20261124T082742Z-ae0331
  blocking: 'yes'
  class: decision
  command: /flow:start 356 (plan)
  situation:
  - The platform probe group was recorded on Claude Code 2.1.326; 2.1.330 is installed
  - so the launch gate refuses workers until it is re-run. The record shows 23.06
    USD of a 30 USD cap spent; 1c's re-run
- type: escalation-asked
  captured_at: '2026-11-24T08:27:43Z'
  question_id: q-20261124T082743Z-ce13e1
  blocking: 'yes'
  class: decision
  command: /flow:start 356 (plan)
  situation:
  - Design option 2 sets GH_TOKEN in the worker from the variable worker.ghTokenEnv
    names
  - but the sandbox P16 checked denies GH_TOKEN
  - and a launchd plist would hold the token in plain text.
- type: escalation-asked
  captured_at: '2026-11-24T08:27:44Z'
  question_id: q-20261124T082743Z-127b57
  blocking: 'yes'
  class: decision
  command: /flow:start 356 (plan)
  situation:
  - The engine fetches origin before every launch and gate
  - but its git loads no credential helper
  - so a private https origin fails every fetch.
- type: escalation-asked
  captured_at: '2026-11-24T08:27:44Z'
  question_id: q-20261124T082744Z-1536ce
  blocking: 'yes'
  class: decision
  command: /flow:start 356 (plan)
  situation:
  - Bootstrap runs rerunOn install hooks that the job branch can change
  - outside the worker sandbox (design worktrees L39)
  - so they could read the person's keyring token.
- type: escalation-asked
  captured_at: '2026-11-24T08:27:45Z'
  question_id: q-20261124T082744Z-1bc0eb
  blocking: 'yes'
  class: decision
  command: /flow:start 356 (plan)
  situation:
  - Design execution_model L36 has the worker's await write the question's hold record
    in the factory folder
  - but the worker sandbox allows writes only to the clone
  - io and state folders.
- type: escalation-resolved
  captured_at: '2026-11-24T08:55:45Z'
  escalation_field: options
  outcome:
  - 'Test entry point plus a scope note on #356; build the headless answer path in
    1c'
  - taking the 1g facts from the seam
  question_id: q-20261124T082742Z-3602c7
- type: escalation-resolved
  captured_at: '2026-11-24T08:55:46Z'
  escalation_field: options
  outcome: Raise the cap to 40 USD; each paid run still asks first
  question_id: q-20261124T082742Z-ae0331
- type: escalation-resolved
  captured_at: '2026-11-24T08:55:46Z'
  escalation_field: options
  outcome:
  - Read the token from a macOS Keychain item named in a user setting
  - and write it into the per-job gh config folder
  question_id: q-20261124T082743Z-ce13e1
- type: escalation-resolved
  captured_at: '2026-11-24T08:55:47Z'
  escalation_field: options
  outcome: Give the engine's own git a per-call credential.helper using the person's
    gh login
  question_id: q-20261124T082743Z-127b57
- type: escalation-resolved
  captured_at: '2026-11-24T08:55:47Z'
  escalation_field: options
  outcome:
  - Run bootstrap under the worker sandbox settings
  - with network to the allowed hosts
  question_id: q-20261124T082744Z-1536ce
- type: escalation-resolved
  captured_at: '2026-11-24T08:55:48Z'
  escalation_field: options
  outcome: await writes its poll into the job's io folder; the engine checks it and
    owns the hold record
  question_id: q-20261124T082744Z-1bc0eb
- type: escalation-asked
  captured_at: '2026-11-24T10:51:25Z'
  question_id: q-20261124T105124Z-22c48e
  blocking: 'yes'
  class: decision
  command: /flow:start 356 (plan)
  situation:
  - 'Design probes L77 and the #356 P13 item say the launch-context check refuses
    run'
  - next and probe; design phasing L31 says only run --scheduled checks it. The two
    sources disagree.
- type: escalation-asked
  captured_at: '2026-11-24T10:51:25Z'
  question_id: q-20261124T105125Z-53766d
  blocking: 'yes'
  class: decision
  command: /flow:start 356 (plan)
  situation:
  - The P2 go condition says SessionEnd writes only to the job's state folder
  - but session-end-state.sh appends run events inside the clone today.
- type: escalation-asked
  captured_at: '2026-11-24T10:51:26Z'
  question_id: q-20261124T105125Z-121ae3
  blocking: 'yes'
  class: decision
  command: /flow:start 356 (plan)
  situation: run --scheduled re-runs P13 by itself when the record does not match;
    P13 has one paid claude -p turn capped at 0.50 USD. Q2 said each paid probe run
    asks first.
- type: escalation-asked
  captured_at: '2026-11-24T10:51:26Z'
  question_id: q-20261124T105126Z-93c5bc
  blocking: 'yes'
  class: decision
  command: /flow:start 356 (plan)
  situation:
  - P14 real_await needs a worker that stores a question and calls await. The shipped
    prompt rule for that comes in 1d
  - so in 1c only a probe prompt can make the worker do it.
- type: escalation-resolved
  captured_at: '2026-11-24T13:01:16Z'
  escalation_field: options
  outcome: Refuse run always; refuse next and probe only when they claim a launch
    context that does not match
  question_id: q-20261124T105124Z-22c48e
- type: escalation-resolved
  captured_at: '2026-11-24T13:01:17Z'
  escalation_field: options
  outcome: Allow writes inside the job's own clone; reword design L11 and the P2 item
  question_id: q-20261124T105125Z-53766d
- type: escalation-resolved
  captured_at: '2026-11-24T13:01:18Z'
  escalation_field: options
  outcome:
  - Allow the automatic re-run to spend up to 0.50 USD under the cap
  - and record it
  question_id: q-20261124T105125Z-121ae3
- type: escalation-resolved
  captured_at: '2026-11-24T13:01:18Z'
  escalation_field: options
  outcome: 'Count it: everything else is shipped code; probe-results.md says the prompt
    is the probe''s'
  question_id: q-20261124T105126Z-93c5bc
- type: escalation-asked
  captured_at: '2026-11-24T14:38:26Z'
  question_id: q-20261124T143826Z-bef787
  blocking: 'yes'
  class: decision
  command: /flow:start 356 (plan)
  situation:
  - A process a Claude session detaches can pass run --scheduled's check (nothing
    confirms launchd or cron started it)
  - and under O6 its automatic P13 re-run may spend up to 0.50 USD without asking.
- type: escalation-resolved
  captured_at: '2026-11-24T15:34:27Z'
  escalation_field: options
  outcome: Allow the unasked re-run only for a context already in the record; a new
    context needs a one-time approval step run from a terminal
  question_id: q-20261124T143826Z-bef787
- type: escalation-asked
  captured_at: '2026-11-24T18:20:01Z'
  question_id: q-20261124T182001Z-5db5c0
  blocking: 'yes'
  class: decision
  command: /flow:start 356 (plan)
  situation:
  - Review fixes moved tier-gate's factory-person rules ahead of its in-a-factory
    check
  - so in any repository a session's flow-factory.sh call gets an ask (default mode)
    or a denial (auto mode
  - chained ca
- type: escalation-asked
  captured_at: '2026-11-24T18:20:02Z'
  question_id: q-20261124T182001Z-65e7b8
  blocking: 'yes'
  class: decision
  command: /flow:start 356 (plan)
  situation:
  - factory-state-guard.sh would deny an ordinary session's Write or Edit of any path
    containing flow-factory/sessions or sessions/modes
  - in every repository.
- type: escalation-asked
  captured_at: '2026-11-24T18:20:02Z'
  question_id: q-20261124T182002Z-a9af38
  blocking: 'yes'
  class: decision
  command: /flow:start 356 (plan)
  situation: The O11 one-time approval for a new launch context expires after 3600
    seconds and is used once; the user did not set a limit.
- type: escalation-resolved
  captured_at: '2026-11-24T19:31:50Z'
  escalation_field: options
  outcome:
  - 'Keep it: every session flow-factory.sh call is checked'
  - in any repository
  question_id: q-20261124T182001Z-5db5c0
- type: escalation-resolved
  captured_at: '2026-11-24T19:31:51Z'
  escalation_field: options
  outcome: Keep it in every repository
  question_id: q-20261124T182001Z-65e7b8
- type: escalation-resolved
  captured_at: '2026-11-24T19:31:52Z'
  escalation_field: options
  outcome:
  - Expire after 1 hour
  - used once
  question_id: q-20261124T182002Z-a9af38
- type: specification
  captured_at: '2026-11-24T19:32:43Z'
  by: specification-capture
  elements:
  - non-goals
  - failure-modes
  - interface-contracts
  - risk-map
- type: stranger-test
  captured_at: '2026-11-24T19:32:44Z'
  result: PASS
  task_count: 27
  rounds: 8
- type: goal-created
  captured_at: '2026-11-24T19:32:53Z'
  goal_id: issue-356
  source: start
---

## Specification


_Captured by specification-capture skill on 2026-11-24. Source: mixed (issue #356, decisions.md, design.json and transitions.json at a3fed669, and the reviewed plan at ~/.claude/plans/factory-1c/plan.md sections 1 and 2; full text in ~/.claude/plans/factory-1c/spec.md)._

### Non-goals

- The shipped `next` launches no worker or judge after 1c: every launching row still reads `cost_cap_reached` (1g). AC5, AC7 and AC8 are shown through the test entry point, and #356 gets a scope note (Q1).
- No 1d-1g fact is built: `open_questions_remaining`, `resolve_repeat_blocked`, `cost_cap_reached` and `prelaunch_protected_failed` come from the seam in tests.
- No merge path: `run` without `--no-merge` is refused, naming phase 2.
- No spec item from `next` and no escalation-format change (1d); no `/flow:factory` verbs beyond `run`, `loop` and `runner start` (1h).
- No change to any SessionEnd hook unless P2 measures no-go (O4).
- No guard on Claude Code's own fetches; only the worker's Bash git is guarded for `--upload-pack`.
- Workers never get the engine's credential helper, and no worker runs inside the person's session; workers stay `claude -p`.
- No 1c check that merge and push asks reach the person in auto mode: P9 gets a deferred part.
- No launch while P16 is no-go or its `unavailable_refused` part is not go.
- No probe spend above the 40 USD cap, and no paid probe run without the user's go-ahead, except the scheduled runner's P13 re-run within `P13_BUDGET_USD` in an approved or already-go context (O6, O11).
- No `worker.ghTokenEnv`, no token in an environment variable, plist or crontab; no runner, bootstrap-timeout or later-phase settings keys; no new schema file.
- No release and no version change (AC11).

### Failure modes

- **Timeouts** — a bootstrap command past the fixed timeout fails `bootstrap_failed` and T:12 parks the job in needs_human; an unanswered worker question parks when askHoldSeconds pass since `held_since` or when `await`'s poll count reaches askHoldPolls (call 18), giving `worker_parked` and T:43; a heartbeat older than presenceTimeoutSeconds (300 s) counts the session absent, and the engine's hold record holds the one decision `await` reads; the hold reserve that does not fit the stage budget refuses the launch `stage_budget_exhausted`.
- **Partial failures** — prepare failing after the clone exists: the next prepare reuses the clone, snapshots a dirty tree to `refs/flow-factory/issue-N/snapshot-<k>` and resets it; bootstrap failing writes no assignment and no label; a worker that changed the clone's config makes the next engine git command raise `clone_config_changed` (T:43x) and run nothing; the worker exiting after `PARK` is mapped to `worker_parked` only after the launcher re-validates the qid and the park condition from engine state; a stage that ends with an unanswered blocking question stored during the run fails; a SIGKILLed runner frees runner.lock at once; an `answer` with no `next` yet waits in J/pending.
- **Invalid input** — a `worktreeRoot` that is relative or resolves under `~/.claude`, `$CLAUDE_CONFIG_DIR` or the main checkout is refused and no clone is made; a `bootstrap.copy` entry that is a link, outside the repository, config-loading or not ignored fails `copy_refused`; a `worker.allowedHosts` entry that is not a DNS host name refuses every worker launch `sandbox_unchecked` naming `allowed_host`; `worker.mcpConfig` set refuses `worker_mcp_unchecked`; a config-loading file in the clone, or project settings that widen the file tools, refuse `worker_config_loading`; a question file that is a link, over 64 KiB, misnamed or another job's qid is not raised (`question_store_refused`); an `answer` for a qid not in the job's `blocked_questions` or hold record is refused with the job unchanged; `run` with none or two of `--once`, `--until-idle`, `--watch` exits 2.
- **Missing context** — Keychain token setting unset or item empty: no launch, `worker_token_missing`, no attempt counted; token differs from the one P3 checked: `worker_token_unchecked`; write check 401, 422 or no answer: no launch; the sandbox cannot start: `sandbox_unavailable`; the worker settings builder changed since P16: every worker launch refused `sandbox_unchecked` naming `worker_settings_changed`; gh logged out on a private origin: `fetch_failed`, no launch; `run --scheduled` from an unmatched launch context: `RUNNER_STOPPED probes_failed=launch_context ...`, exit 5, nothing started; `next` or `wait` inside a sandboxed Bash: one refusal line, exit 5; the interpreter or factory gone at `await`: `PARK`, exit 0; the interactive probe group stale: in-session person actions refused, no question held.

### Interface contracts

- `flow-factory.sh run --once|--until-idle|--watch [--detach] --no-merge [--scheduled]`: status and runner.log lines; exit 0 at idle and when runner.lock is held; exit 5 `RUNNER_STOPPED probes_failed=launch_context check=<name> next: <fix>` on a failed scheduled check.
- `runner start` (`run --watch --detach --no-merge`; from a session only in default mode behind tier-gate's ask); `runner print-launchd` (plistlib-parsable, ProgramArguments `/bin/bash <wrapper> run --watch --scheduled --no-merge`, no shims on PATH) and `print-cron` (escapes `%`).
- `next --executor interactive|headless [--scheduled]`: interactive adds `ask <qid>`, `confirm <intent>` when executor_can_confirm, else `run in a terminal: <command>`; writes the heartbeat once per pass.
- `wait --max-seconds <n>`, `question <qid> --prompt` (fenced `UNTRUSTED_WORKER_TEXT`, 4,000-character cap), `await <qid> --max-seconds <n>` (prints exactly one of `ANSWERED <choice>`, `WAITING`, `PARK`; exit 0), `answer <qid> --choice <n>`.
- `probe --environment --approve-launch-context` and `--reset-worker-area`: terminal-only, exit 5 otherwise.
- Worker launch refusals: `FACTORY_REFUSED=<reason>`, a `launch_not_started` event, no attempt counted, status line `PAUSED <reason> job=<key> stage=<stage> next: <fix>`; reasons `worker_token_missing`, `worker_token_unchecked`, `sandbox_unchecked`, `sandbox_unavailable`, `worker_config_loading`, `worker_mcp_unchecked`, `worker_signing_unavailable`, `fetch_failed`.
- Exit codes are 1a's; 1c adds none (0 done, 2 usage, 3 refused action, 4 person-only or confirm required, 5 refused factory call).
- Records: job.json `slot` (0-3 or null), `blocked_questions`, `branch`, `goal_id`, `worktree`, `io_dir`; events `{"type":"slot",...,"index":<s>}`; `J/questions/<qid>.json` hold record (`hold` held, parked, answered or null; `held_since`, `polls`, `answer_event`); `F/executors/interactive.json` heartbeat; mode record `<state root>/flow-factory/sessions/modes/<pid>-<k>.json`; `J/sandbox-settings.json` per launch; per-job gh folder with `hosts.yml` (0600) and `gitconfig`; `J/questions-final/` at a terminal state; probes.json `worker_area`, `sessions_root`, `launch_context_approval`, `keyed_on.worker_token_sha256`, `keyed_on.worker_settings_sha256` and the new P16, P13 and P9 parts.
- Settings under `flow.factory`: `worktreeRoot`, `ports.base` 5100, `ports.step` 10, `presenceTimeoutSeconds` 300, `askHoldSeconds` 1800, `askHoldPolls` 18, `worker.ghTokenKeychainService`, `worker.allowedHosts` [] (view U, through `jobs.setting`); `bootstrap.commands`, `bootstrap.copy`, `bootstrap.rerunOn` (view B, read at origin/<base>, project then user).
- Worker environment, set after extraEnv: FLOW_STATE_DIR, PORT `base + step*slot`, FLOW_FACTORY_PORT_BASE, FLOW_FACTORY_SLOT, COMPOSE_PROJECT_NAME `<repo>-issue-<N>`, GH_CONFIG_DIR, XDG_CONFIG_HOME, GIT_CONFIG_GLOBAL.
- Test runner: a `# flow-test: own-part` line gives a file its own Linux part under `FLOW_TEST_OWN_PARTS=1` with `FLOW_TEST_SHARD=K/N`; any value other than `1` or unset exits 2.

### Risk map

| Area | Plausible wrong version | Discriminating check |
|---|---|---|
| Slot index and ports | slot is the count of holders, not the lowest free index | concurrency 2: A holds 0, B holds 1, A parks, C launches → right: C gets slot 0, PORT 5100; wrong: slot 1, PORT 5110 |
| Bootstrap settings (view B) | read through `jobs.setting` or from the clone or job branch | origin/main sets marker A, job branch sets marker B → right: A only; wrong: neither, or B |
| executor_can_confirm under headless | computed from the heartbeat alone | live default-mode heartbeat, `tiers.push=confirm`, `next --executor headless` → right: T:40b, tier_confirm; wrong: T:66bp |
| Worker token | person's GH_TOKEN survives, or the read-only token misses GH_CONFIG_DIR | GH_TOKEN=t1, GITHUB_TOKEN=t2, Keychain r1 → right: no t1 or t2 in env or gh folder, r1 in it; wrong: t1 present or no r1 |
| Question hold and answer | `await` takes ANSWERED or the poll count from a worker-writable file | worker writes its own store answer and poll record → right: no ANSWERED, stage fails; wrong: ANSWERED |
| Launch-context check | every caller without a terminal is refused, `next` included | `next` from a claude ancestor with no terminal, `run --once` detached with no record → right: `next` runs, `run` refused; wrong: both refused or both run |

## Stranger Test


_2026-11-24. Plan: ~/.claude/plans/factory-1c/plan.md (tasks B1-B25 with B10a and B23a), checked against a3fed669._

- Rounds 1-7: the outside reader or the design critique blocked each round (BLOCK or P1 findings); every finding was checked against the cited lines and fixed, or sent to the user.
- The user answered 6 scope questions, 5 plan questions (O2, O4, O6, O7, O11) and 3 questions on review-fix choices that reach outside the factory; the rest of the plan's choices are in ~/.claude/plans/factory-1c/decisions.md.
- Round 8: the outside reader passed with 8 notes; the critique found no P1 and one P2 (the bootstrap claude turn's setting sources), all fixed.
- A mechanical check of the wave order (check-waves.py) passes after moving B5 steps 3-4 to wave 4.
- Result: PASS (no open blocking or P1 finding).
