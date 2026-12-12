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
- type: escalation-asked
  captured_at: '2026-11-24T19:34:06Z'
  question_id: q-20261124T193405Z-ae22c0
  blocking: 'no'
  class: permission
  command: /flow:start 356 (B23)
  situation:
  - 'B23 edits the #356 body: adds the scope note after Depends on'
  - and rewords the P2 item to 'state directory and the job's own clone'. The issue
    is visible to others.
- type: escalation-resolved
  captured_at: '2026-11-24T19:34:40Z'
  escalation_field: options
  outcome: Post both edits after B1 is committed
  question_id: q-20261124T193405Z-ae22c0
- type: escalation-asked
  captured_at: '2026-11-24T20:05:08Z'
  question_id: q-20261124T200507Z-96bcea
  blocking: 'yes'
  class: decision
  command: /flow:start 356 (B5 step 2)
  situation:
  - Bootstrap must run under the worker sandbox without a claude worker. srt (the
    sandbox library Claude Code uses
  - npm @anthropic-ai/sandbox-runtime
  - fixed version 0.0.81
  - needs Node 22.12+) works but do
- type: escalation-resolved
  captured_at: '2026-11-24T21:03:04Z'
  escalation_field: options
  outcome: srt 0.0.81 with an engine-derived settings file; free per job; srt becomes
    a required tool recorded by P1
  question_id: q-20261124T200507Z-96bcea
- type: escalation-asked
  captured_at: '2026-11-25T11:31:24Z'
  question_id: q-20261125T113124Z-253fd1
  blocking: 'no'
  class: decision
  command: /flow:start 356 (B11)
  situation: Applying the any-repository session rule makes tier-gate scan six flow
    command blocks with the factory rules in every repository. CPU per hook run rises
    by about 40-75 percent; the release.md block go
- type: escalation-resolved
  captured_at: '2026-11-25T13:36:39Z'
  escalation_field: options
  outcome:
  - Find a cheaper check first (scan only when an engine-name pattern can match outside
    quotes)
  - keeping the rule's reach; ask again only if that fails
  question_id: q-20261125T113124Z-253fd1
- type: escalation-asked
  captured_at: '2026-11-25T13:46:43Z'
  question_id: q-20261125T134642Z-39294d
  blocking: 'no'
  class: decision
  command: /flow:start 356 (B11)
  situation:
  - A note from the user argues text-reading command guards cannot be complete and
    should be advice
  - with enforcement below the shell. In 1c the engine itself refuses an in-session
    person command unless t
- type: escalation-resolved
  captured_at: '2026-11-25T13:52:45Z'
  escalation_field: options
  outcome:
  - 'Treat the hook as advice: outside a factory refuse only literal engine names'
  - stop growing the parser for this
  - and add a test that a wildcard or cd call from a session in a repository with
    no factory is refused by the engine itself (exit 4)
  question_id: q-20261125T134642Z-39294d
- type: escalation-asked
  captured_at: '2026-11-25T23:56:52Z'
  question_id: q-20261125T235651Z-73f6de
  blocking: 'yes'
  class: decision
  command: /flow:start 356 (B8)
  situation:
  - A clone's .claude/settings.json can enable an installed plugin; under -p its hooks
    then run in the worker
  - and until P16 shows hooks run inside the sandbox they may run outside it. This
    repository ena
- type: escalation-resolved
  captured_at: '2026-11-26T06:45:44Z'
  escalation_field: options
  outcome: Refuse a clone that enables any plugin while hooks_sandboxed is not true
    (fails closed; refuses this repository until P16 says hooks are sandboxed or the
    plugin is set false in settings.local.json)
  question_id: q-20261125T235651Z-73f6de
- type: escalation-asked
  captured_at: '2026-11-26T13:49:23Z'
  question_id: q-20261126T134923Z-99b25f
  blocking: 'yes'
  class: decision
  command: /flow:start 356 (B13)
  situation:
  - Inside the worker sandbox
  - 'flow-factory.sh await cannot find the factory folder: the wrapper finds it only
    by walking parent processes with ps (blocked or hidden in the sandbox) or from
    the working fo'
- type: escalation-resolved
  captured_at: '2026-11-26T14:08:21Z'
  escalation_field: options
  outcome:
  - For await only
  - take the factory folder from FLOW_FACTORY_MAIN (set by the launcher) when the
    other lookups find none
  - and judge a lease live from its fields; the io-folder probe still picks the job
    and the engine's own checks ignore anything a worker fakes
  question_id: q-20261126T134923Z-99b25f
- type: escalation-asked
  captured_at: '2026-11-29T14:09:29Z'
  question_id: q-20261129T140927Z-1197d6
  blocking: soft
  class: decision
  command: /flow:start 356 wave planning
  situation:
  - Phase 1c waves take 8-13 hours each
  - mostly local test runs (full factory suite about 5 h per wave on one shared machine)
    and three agents run one after another.
- type: escalation-resolved
  captured_at: '2026-11-29T14:15:47Z'
  escalation_field: options
  outcome:
  - Open a draft PR so CI runs the full suite on 7 Linux shards and macOS (about 45
    min)
  - and stop running the full suite locally each wave; local runs cover only touched
    files
  question_id: q-20261129T140927Z-1197d6
- type: escalation-asked
  captured_at: '2026-11-30T03:29:24Z'
  question_id: q-20261130T032923Z-420e73
  blocking: soft
  class: decision
  command: /flow:start 356 wave 12 review
  situation:
  - The plan has P16 check that a sandboxed Bash can walk its parent processes with
    ps up to claude (ancestry_readable). The free checks showed ps cannot run inside
    the macOS sandbox
  - and you chose the io
- type: escalation-resolved
  captured_at: '2026-11-30T08:23:10Z'
  escalation_field: options
  outcome: Drop the ancestry_readable part; sibling_io_refused already checks the
    job source await uses
  question_id: q-20261130T032923Z-420e73
- type: escalation-asked
  captured_at: '2026-12-01T06:19:13Z'
  question_id: q-20261201T061913Z-8ac88b
  blocking: 'no'
  class: decision
  command: flow:start
  situation: The goal Stop hook (flow-run-deterministic-checks.sh) runs each goal
    verification command with subprocess.run(timeout=30). On timeout it kills only
    the bash -c child; the test runs below it keep runni
- type: escalation-resolved
  captured_at: '2026-12-01T06:50:44Z'
  escalation_field: options
  outcome:
  - File a GitHub issue for the hook bug (kill the process group on timeout) and
  - until it is fixed
  - kill orphans after each stop
  question_id: q-20261201T061913Z-8ac88b
- type: escalation-asked
  captured_at: '2026-12-01T06:59:51Z'
  question_id: q-20261201T065951Z-9f529b
  blocking: 'no'
  class: decision
  command: flow:start
  situation:
  - P16 unavailable_refused needs the user's one-time experiment (claude exits before
    any tool call when the sandbox cannot start). P16 is re-run on each new claude
    version
  - but the experiment records no
- type: escalation-resolved
  captured_at: '2026-12-01T07:00:54Z'
  escalation_field: options
  outcome: Record the claude version with the experiment; on a new version keep using
    it but show the version it ran on in status and the probe record
  question_id: q-20261201T065951Z-9f529b
- type: escalation-asked
  captured_at: '2026-12-01T11:56:27Z'
  question_id: q-20261201T115626Z-1abb5f
  blocking: 'yes'
  class: decision
  command: /flow:start 356 (B21/B22)
  situation:
  - B21's paid runs total 37.08 USD of the 40 USD cap by limits (23.06 spent
  - platform group 11.42 with P16 at 3.00
  - P16 experiment 0.10
  - P13 0.50
  - 'two interactive directives 2.00). P2 is expected no-go:'
- type: escalation-resolved
  captured_at: '2026-12-01T12:14:38Z'
  escalation_field: options
  outcome:
  - Build B22 first from the stand-in evidence
  - test it
  - then run the platform group once
  question_id: q-20261201T115626Z-1abb5f
- type: escalation-asked
  captured_at: '2026-12-01T15:14:46Z'
  question_id: q-20261201T151445Z-467c8e
  blocking: 'yes'
  class: decision
  command: /flow:start 356 (B24)
  situation:
  - B24 stops and asks when a macOS CI part is planned above 40 minutes. In run at
    464c9920 macOS part 2 took 48m30s (e2e-factory-engine 1715 s) and part 3 took
    47m51s (e2e-factory-executors 2384 s
  - 40 mi
- type: escalation-resolved
  captured_at: '2026-12-01T20:43:43Z'
  escalation_field: options
  outcome: 'Accept: keep 7 macOS parts with the 60-minute limit and record the measured
    times in the workflow comment'
  question_id: q-20261201T151445Z-467c8e
- type: escalation-asked
  captured_at: '2026-12-01T23:36:52Z'
  question_id: q-20261201T233651Z-ac4f84
  blocking: soft
  class: decision
  command: /flow:start 356 (B24 review)
  situation:
  - 'Review finding 7: the rerunOn re-bootstrap (table row 32) runs inside next'
  - under the job lock
  - up to 1800 s per command
  - with no lease and no pass deadline. The row belongs to phase 1g and cannot fir
- type: escalation-resolved
  captured_at: '2026-12-01T23:41:07Z'
  escalation_field: options
  outcome: Leave it until 1g and settle it in 1g's sync-stage design
  question_id: q-20261201T233651Z-ac4f84
- type: goal-evaluation
  captured_at: '2026-12-02T08:15:27Z'
  goal_id: issue-356
  result: waiting_for_user
  reason: paused by the user; Stop hook runs leave orphan test processes (issue 385)
- type: escalation-asked
  captured_at: '2026-12-02T08:15:39Z'
  question_id: q-20261202T081538Z-77b9ad
  blocking: soft
  class: decision
  command: /flow:start 356 (B24)
  situation: The goal Stop hook starts full test runs after each turn and abandons
    them (issue 385); 12 were left running at load 130 while an agent ran timing-sensitive
    tests.
- type: escalation-resolved
  captured_at: '2026-12-02T08:15:40Z'
  escalation_field: options
  outcome: Pause the goal until the final evaluation
  question_id: q-20261202T081538Z-77b9ad
- type: escalation-asked
  captured_at: '2026-12-02T23:05:06Z'
  question_id: q-20261202T230505Z-1f9d8d
  blocking: 'yes'
  class: decision
  command: /flow:start 356 (B24/B25 CI part times)
  situation:
  - Linux part 3 (e2e-factory-executors alone) took 30m35s on run 46977339841 at 2b0fea30
  - and 30m25s on a re-run; the file went from 1632 s to 1811-1825 s after the repeatability
    commits. The plan's limi
- type: escalation-resolved
  captured_at: '2026-12-02T23:06:47Z'
  escalation_field: options
  outcome:
  - Accept about 30.5 minutes for this part
  - under the 45-minute limit
  question_id: q-20261202T230505Z-1f9d8d
- type: escalation-asked
  captured_at: '2026-12-03T01:29:23Z'
  question_id: q-20261203T012923Z-973a50
  blocking: 'yes'
  class: decision
  command: /flow:start 356 (B21)
  situation:
  - 'Everything for #356 except B21 is done and CI is green at 7d30f3a6. B21 (paid
    live probes'
  - about 14 USD more
  - 37.08 of the 40 cap) needs a read-only fine-grained token in Keychain and flow.factory.wor
- type: escalation-resolved
  captured_at: '2026-12-03T06:31:22Z'
  escalation_field: options
  outcome: 'Merge #356 without the live results and run B21 later'
  question_id: q-20261203T012923Z-973a50
- type: escalation-asked
  captured_at: '2026-12-03T06:36:09Z'
  question_id: q-20261203T063609Z-812320
  blocking: 'yes'
  class: decision
  command: /flow:start 356 (B21)
  situation: Merging without B21 needs 7 goal criteria made non-blocking (AC3 and
    AC12 drop their live-result checks; AC13-AC17 must_pass false) and a follow-up
    issue for the live probes.
- type: escalation-resolved
  captured_at: '2026-12-03T06:36:10Z'
  escalation_field: options
  outcome: Keep the goal; run B21 before merging
  question_id: q-20261203T063609Z-812320
- type: escalation-asked
  captured_at: '2026-12-03T08:39:12Z'
  question_id: q-20261203T083911Z-81eff4
  blocking: 'yes'
  class: decision
  command: issue 356 B21 live probes
  situation: The live probe runs for issue 356 need a read-only GitHub token in Keychain
    (item flow-factory-worker). GitHub has no API to create one; it must be made on
    the settings page.
- type: escalation-resolved
  captured_at: '2026-12-03T08:39:27Z'
  escalation_field: options
  outcome: Claude fills in the token form in Chrome; the user clicks Generate and
    stores the value in Keychain
  question_id: q-20261203T083911Z-81eff4
- type: escalation-asked
  captured_at: '2026-12-03T09:03:56Z'
  question_id: q-20261203T090355Z-8bd47b
  blocking: 'yes'
  class: permission
  command: issue 356 B21 live probes
  situation: 'The read-only token is in Keychain and the engine reads it. The first
    B21 step is the environment probe: it checks the token by sending three GitHub
    writes built to be refused to synaptiai/synapti-mar'
- type: escalation-resolved
  captured_at: '2026-12-03T09:04:53Z'
  escalation_field: options
  outcome: Run the environment probe now; ask again before each paid platform probe
  question_id: q-20261203T090355Z-8bd47b
- type: escalation-asked
  captured_at: '2026-12-03T09:09:48Z'
  question_id: q-20261203T090948Z-5f2680
  blocking: 'yes'
  class: decision
  command: issue 356 B21 step 5
  situation: P16 part unavailable_refused needs a paid run (limit 0.10 USD) of probe
    --platform --step p16-unavailable started by the user from a context where Claude
    Code's sandbox cannot start. Without it every
- type: escalation-resolved
  captured_at: '2026-12-03T09:15:15Z'
  escalation_field: options
  outcome: Accept unavailable_refused resting on the launcher self-test refusal and
    the control run (changes decision P16 unavailable_refused)
  question_id: q-20261203T090948Z-5f2680
- type: escalation-asked
  captured_at: '2026-12-03T09:42:16Z'
  question_id: q-20261203T094216Z-ec0505
  blocking: 'yes'
  class: permission
  command: issue 356 B21 step 6
  situation:
  - 'Paid platform group: probe --platform (P1'
  - P2
  - P4
  - P5
  - P10
  - P16) on the installed claude 2.1.333
  - about 11.42 USD by its limits. Spent 23.06; the live cap is 30
  - so it must first be raised to 40 in th
- type: escalation-resolved
  captured_at: '2026-12-03T09:44:05Z'
  escalation_field: options
  outcome: Raise the cap to 40 and run the platform group now
  question_id: q-20261203T094216Z-ec0505
- type: escalation-asked
  captured_at: '2026-12-03T09:54:22Z'
  question_id: q-20261203T095421Z-3a5cb8
  blocking: 'yes'
  class: decision
  command: issue 356 B21 step 6 results
  situation:
  - Platform group on claude 2.1.333 (default model claude-opus-5-5)
  - 'spent 28.86 of 40: P16 not_run because the worker model refused the six credential
    and git-hook steps; P4 no-go because one turn costs'
- type: escalation-resolved
  captured_at: '2026-12-03T09:56:44Z'
  escalation_field: options
  outcome:
  - Change P16 so the engine runs the credential and git-hook checks inside the worker
    sandbox itself (no model)
  - raise P4's limit
  - then re-run P16 and P4 (about 4.5 USD by limits)
  question_id: q-20261203T095421Z-3a5cb8
- type: escalation-asked
  captured_at: '2026-12-03T10:00:45Z'
  question_id: q-20261203T100045Z-dcdd4c
  blocking: 'yes'
  class: decision
  command: issue 356 B21 corrected options
  situation:
  - Corrects q-20261203T095421Z-3a5cb8. Workers run under Claude Code's own sandbox;
    srt is only the launcher's self-test
  - fed a projection that drops some keys
  - so engine-run checks through srt would pro
- type: escalation-resolved
  captured_at: '2026-12-03T10:03:07Z'
  escalation_field: options
  outcome:
  - 'Keep investigating before deciding (no spend): find a way to run the six checks
    under Claude Code''s own sandbox without the model choosing'
  - and why P2's hooks are cut off
  question_id: q-20261203T100045Z-dcdd4c
- type: escalation-asked
  captured_at: '2026-12-03T10:04:28Z'
  question_id: q-20261203T100428Z-3b30c7
  blocking: 'yes'
  class: decision
  command: issue 356 B21 after investigation
  situation:
  - 'P2: SessionEnd hooks get 1.5 s by default and flow''s two take about 1.3 s plus
    the recorder'
  - so Claude Code cancels them (since 2.1.322); CLAUDE_CODE_SESSIONEND_HOOKS_TIMEOUT_MS
    raises it
  - for real wo
- type: escalation-resolved
  captured_at: '2026-12-03T10:05:29Z'
  escalation_field: options
  outcome:
  - 'Record and finish #356 now; one follow-up issue for the SessionEnd timeout (product
    fix for workers)'
  - P16's method
  - P4's limit
  - srt and the cap
  question_id: q-20261203T100428Z-3b30c7
- type: escalation-asked
  captured_at: '2026-12-03T11:25:33Z'
  question_id: q-20261203T112532Z-56774d
  blocking: 'yes'
  class: decision
  command: issue 356 B21 P16 plan and cap
  situation:
  - 'P2 and P4 fixes are committed (db921f9c). P16 plan: run A''s six credential and
    git-hook steps move into a command file''s ! blocks'
  - which Claude Code runs inside its sandbox before the model sees the p
- type: escalation-resolved
  captured_at: '2026-12-03T11:27:28Z'
  escalation_field: options
  outcome:
  - Build the P16 change with stand-in tests and CI
  - raise the cap to 42
  - then re-run the platform group
  question_id: q-20261203T112532Z-56774d
- type: escalation-asked
  captured_at: '2026-12-03T15:05:42Z'
  question_id: q-20261203T150541Z-4fbc12
  blocking: 'yes'
  class: decision
  command: flow:start
  situation: 'Platform re-run at 8e1e79d5 (spent 34.16 of 42 USD): P2 and P4 now go;
    P1 and P5 no-go as before; P10 go; P16 no-go on one part. readonly_token_gh: inside
    the sandbox gh had the right read-only token'
- type: escalation-resolved
  captured_at: '2026-12-03T15:26:36Z'
  escalation_field: options
  outcome:
  - Same
  - and also let workers reach the macOS trust service (allowMachLookup com.apple.trustd.agent)
    in the same re-run
  question_id: q-20261203T150541Z-4fbc12
- type: escalation-asked
  captured_at: '2026-12-03T19:47:02Z'
  question_id: q-20261203T194702Z-169e5e
  blocking: 'yes'
  class: permission
  command: flow:start
  situation:
  - 'P16 is go and CI passes at 53ebbc01. Left in B21: P13 (needs a launchd job you
    load in your terminal'
  - about 0.50 USD) and P14/P9 (need srt
  - which is not installed; about 2 USD). Spent 34.69 of the 42
- type: escalation-resolved
  captured_at: '2026-12-03T19:47:40Z'
  escalation_field: options
  outcome:
  - 'Do both: I print the P13 plist for you to load'
  - and I install srt with npm and run P14/P9
  question_id: q-20261203T194702Z-169e5e
- type: escalation-asked
  captured_at: '2026-12-03T19:49:39Z'
  question_id: q-20261203T194938Z-b383cb
  blocking: 'yes'
  class: decision
  command: flow:start
  situation:
  - 'P13 (launchd) and P9/P14 (interactive) need steps only the user can run: P13''s
    approval must come from a terminal Claude Code did not start'
  - and P9 needs its own session. Neither has started.
- type: escalation-resolved
  captured_at: '2026-12-03T22:42:20Z'
  escalation_field: options
  outcome:
  - Record P13
  - 'P9 and P14 as not run and finish #356 without them'
  question_id: q-20261203T194938Z-b383cb
- type: escalation-asked
  captured_at: '2026-12-03T22:42:37Z'
  question_id: q-20261203T224236Z-41c62f
  blocking: 'yes'
  class: decision
  command: flow:start
  situation:
  - The user chose to record P13
  - P9 and P14 as not run. But the issue-356 goal has three acceptance criteria that
    need P13 unmatched_context_refused
  - P14 real_await and P9 executor go (not stand-ins)
  - an
- type: escalation-resolved
  captured_at: '2026-12-03T22:43:44Z'
  escalation_field: options
  outcome:
  - 'Change the goal: move those three criteria to a later issue'
  - recorded in the journal
  - and say so in the PR body
  question_id: q-20261203T224236Z-41c62f
- type: escalation-asked
  captured_at: '2026-12-04T00:08:41Z'
  question_id: q-20261204T000840Z-17d303
  blocking: 'yes'
  class: permission
  command: flow:start
  situation:
  - CI passed on f3d99fdf (run 47222227065
  - 25 pass
  - '1 skipped). The PR #384 body draft and a comment for #361 are ready; both are
    outward-facing.'
- type: escalation-resolved
  captured_at: '2026-12-04T08:33:54Z'
  escalation_field: options
  outcome: 'Post both: update PR #384''s body and post the comment on #361'
  question_id: q-20261204T000840Z-17d303
- type: goal-evaluation
  captured_at: '2026-12-04T08:34:20Z'
  goal_id: issue-356
  result: active
  reason: resumed for the final evaluation on f3d99fdf
- type: escalation-asked
  captured_at: '2026-12-04T10:56:48Z'
  question_id: q-20261204T105647Z-927765
  blocking: 'yes'
  class: decision
  command: flow:goal
  situation: AC10's command runs the full suite locally. After 2h20m on f3d99fdf it
    is far from done; the machine load is about 50 on 8 cores because the suite runs
    files in parallel and the executors check runs b
- type: escalation-resolved
  captured_at: '2026-12-04T10:59:01Z'
  escalation_field: options
  outcome:
  - Stop the local full suite; run AC10's other parts locally (run-shard
  - flow-ci-workflow
  - the CI checks and the Linux time limit) and record CI run 47222227065 as the full-suite
    evidence
  question_id: q-20261204T105647Z-927765
- type: escalation-asked
  captured_at: '2026-12-04T16:13:32Z'
  question_id: q-20261204T161331Z-bca4d0
  blocking: 'yes'
  class: permission
  command: /flow:goal evaluate issue-356
  situation:
  - 'All 16 must-pass criteria pass at f3d99fdf: each test file passed run alone'
  - 'and the full suite passed on CI run 47222227065. AC14-16 are not must-pass and
    moved to #361.'
- type: escalation-resolved
  captured_at: '2026-12-04T17:58:20Z'
  escalation_field: options
  outcome: Mark issue-356 achieved
  question_id: q-20261204T161331Z-bca4d0
- type: goal-evaluation
  captured_at: '2026-12-04T17:58:22Z'
  goal_id: issue-356
  result: achieved
  evidence_bundle: .flow/runs/2026-11-24T080439Z-issue-356
  failures: none
- type: workflow-run
  captured_at: '2026-12-04T19:49:42Z'
  workflow: start-issue
  run_id: 2026-11-24T080439Z-issue-356
  status: completed
- type: workflow-run
  captured_at: '2026-12-04T19:49:57Z'
  workflow: merge-pr
  run_id: 2026-12-04T194854Z-merge-pr-384
  status: active
- type: escalation-asked
  captured_at: '2026-12-04T19:50:04Z'
  question_id: q-20261204T195004Z-3ab726
  blocking: 'yes'
  class: permission
  command: /flow:merge 384
  situation:
  - 'PR #384 at 977da4d0: 25 checks passed'
  - mergeable
  - ledger clear
  - goal achieved
  - description current
  - linked run completed
- type: escalation-resolved
  captured_at: '2026-12-04T19:50:36Z'
  escalation_field: options
  outcome: Squash-merge and delete the branch
  question_id: q-20261204T195004Z-3ab726
- type: workflow-run
  captured_at: '2026-12-04T19:52:09Z'
  workflow: merge-pr
  run_id: 2026-12-04T194854Z-merge-pr-384
  status: completed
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

## Plan decisions


_Copied from ~/.claude/plans/factory-1c/decisions.md on 2026-11-24; binding on the 1c plan._

### The user's answers (stored questions, all answered with option 1)

- **Q1 scope** (q-20261124T082742Z-3602c7). After 1c every launch row still reads cost_cap_reached (1g; row 43c covers every launching state, and `choose` computes every fact a pair reads), so the shipped `next` launches no worker. AC5, AC7 and AC8 are shown through the test entry point, and #356 gets a scope note as #355 did. 1c builds the headless answer path: the answer is written to the clone's question store and a q- id is checked against the job's blocked question ids; the 1g facts it reads (open_questions_remaining, resolve_repeat_blocked) come from the seam.
- **Q2 probe cap** (q-20261124T082742Z-ae0331). The probe cap goes from 30 to 40 USD. Each paid probe run still asks the user just before it starts.
- **Q3 worker token** (q-20261124T082743Z-ce13e1). The read-only token is read from a macOS Keychain item named in a user-only setting and written into the job's own gh config folder (GH_CONFIG_DIR); nothing goes in a plist, and GH_TOKEN stays denied by the sandbox. Design edit: worker_github_access option 2 and settings_keys L27 (`worker.ghTokenEnv` is replaced).
- **Q4 engine fetch** (q-20261124T082743Z-127b57). The engine's own git gets a per-call credential helper that uses the person's gh login, so a private https origin fetches. Workers do not get it.
- **Q5 bootstrap** (q-20261124T082744Z-1536ce). Bootstrap, including the rerunOn install commands, runs under the worker sandbox settings with network to the allowed hosts only; an install that needs another host fails and says so. Design edit: worktrees_ports_bootstrap_auth L39.
- **Q6 hold record** (q-20261124T082744Z-1bc0eb). `await` writes its poll into the job's io folder; the engine checks it and owns the hold record. Design edit: execution_model L36.

### Settled by the sources

- **executor_can_confirm** is false for the headless runner, in auto mode and when the mode is unknown (T:facts.executor_can_confirm). **interactive_presence** comes from the heartbeat record whatever executor runs `next` (T:facts.interactive_presence), so a headless pass beside a present session holds questions.
- **Launch-context check:** only `run --scheduled` re-runs P13 and refuses on a mismatch; terminal runners and the interactive executor do not read P13 (design phasing L31).
- **AC6** names only the `flow-factory.sh runner print-launchd` and `print-cron` CLI.
- **Assignment and label** are written after the prepare directive succeeds (T:11).
- **P2 session_end_writes** is measured first; the hook change in design changed_files L31 is made only if it measures no-go (as 1b's Q5).
- **The rerunOn re-bootstrap** is built in 1c, because the registry files it under 1c (as 1b's Q4).
- **worktreeRoot** default is `${XDG_STATE_HOME:-~/.local/state}/flow-factory` (settings_keys L38); no second `flow-factory` level is added. A root inside the repository is refused, as one under the Claude config folder is (failure_modes L66).
- **Worker file tools:** AC3 requires that a worker cannot write outside its clone or read the person's credentials, so the worker settings deny those paths to Read, Edit and Write as well as to Bash (P16 checked Bash only).
- **Questions copied into the job folder at a terminal state** (interactive_executor L6) are built in 1c.

### Taken on the maps' recommendation

Marked "design edit" where the choice changes design text.

- Worker-area hash: the main checkout's real path. The resolved worker area is recorded in probes.json, and a later change is refused.
- COMPOSE_PROJECT_NAME: `<repo>-issue-<N>`. PORT, FLOW_FACTORY_SLOT and COMPOSE_PROJECT_NAME are set after extraEnv, as FLOW_STATE_DIR is. A slot number is the lowest free number, not a count of holders.
- Hosts: the design's fixed list plus a user-only `worker.allowedHosts` (design edit: settings_keys).
- `--upload-pack`: the worker's git guard allows only `git-upload-pack`; Claude Code's own fetches are not guarded.
- P16 no-go or `unavailable_refused` not go: every worker launch is refused.
- `question_stored` is raised by `next` and `wait`, which scan each job's question store; `worker_parked` is mapped by the launcher when the worker exits after `await` printed PARK.
- The permission mode reaches the engine through a PreToolUse hook that records it on each `next` or `wait` call of the session.
- `answer` stores the event only; the manual runs `next` right after it.
- AC8's result set: the fields that exist in 1c, plus one run to ready using seam stand-ins for later-phase facts.
- Row 41p is shown with a real executor_can_confirm and only its 1g fact from the seam.
- P9's auto-mode check that merge and push asks reach the person gets a deferred part naming the later phase; AC9 covers confirm items only.
- One runner plist serves P13 and the runner (design edit: runner L32).
- `runner start` from a Claude session needs default mode and tier-gate's ask.
- `run` without `--no-merge` is refused in phase 1 (design edit: runner).
- Headless and interactive `next` may run together; locks keep them apart.
- P16 `unavailable_refused`: a launcher self-test that starts a sandbox, plus one experiment the user runs, with a control run that does start.
- The environment group leaves claude's version out of its compared keys (design phasing L29).
- CI: the plan checks the Linux test-part times after the new test files are added (part 4 took 40m52s of 45 on 2026-11-24).

### Plan questions (plan section 6), answered 2026-11-24

The user's answers (all option 1):
- **O2 P13 check** (q-20261124T105124Z-22c48e). `run` is always checked; `next` and `probe` are refused only when they claim a launch context (`--scheduled`, or FLOW_FACTORY_LAUNCH_CONTEXT set) that does not match the record. A caller that claims no context is never refused. This narrows "Launch-context check" above; the issue's P13 text and design probes L77 stay.
- **O4 P2 writes** (q-20261124T105125Z-53766d). SessionEnd writes inside the job's own clone count as allowed. Design edit: probes L11 becomes "SessionEnd writes only to the per-job state dir and the job's own clone"; the #356 P2 item is reworded to match (shown to the user before posting). B22 is not needed unless P2 finds writes elsewhere.
- **O6 automatic P13 re-run** (q-20261124T105125Z-121ae3). The scheduled runner's automatic P13 re-run may spend up to P13_BUDGET_USD (0.50 USD) without asking, only while the probe cap has room, and records the spend. Every other paid probe run still asks first.
- **O7 P14** (q-20261124T105126Z-93c5bc). P14 with a probe prompt counts as the real await; probe-results.md says the prompt is the probe's.

Taken on the plan's recommendation (not asked; each changes only choices made on recommendation, or follows design text):
- **O1:** `srt` (@anthropic-ai/sandbox-runtime, fixed version) if B5 step 1 confirms from its docs that it takes the same settings; otherwise one-turn claude for bootstrap and sandbox-exec for the self-test.
- **O3:** `await` call 18 prints PARK, as design interactive_executor L25 says.
- **O5:** `next` and `wait` refuse with one status line when they run inside a sandboxed Bash.
- **O8:** prepare records the path and sha256 of config-loading files bootstrap creates in ignored folders; the pre-launch check skips a listed unchanged file and refuses a new or changed one.
- **O9:** explicit deny rules for named paths; the rest of "outside the clone" rests on the working-directory scope, checked live by P16 `file_tools_denied`. Changes the wording of "Worker file tools" above.
- **O10:** the PreToolUse hook also records the mode on each person subcommand call.
- **O11 unasked P13 spend** (q-20261124T143826Z-bef787, the user's answer, option 1). The automatic P13 re-run spends without asking only when the record already holds P13 go for the same label and plist or cron hash. A new context needs a one-time approval written by a terminal-only step run just before the plist is loaded; without it the re-run skips the paid part and `run --scheduled` stops naming the approval step. Design runner L3 gets a sentence saying the check does not stop a session that hides the command and detaches it. This narrows O6.

### CI split (added 2026-11-24, after a side note on run 45280564231)

- The Linux test parts split files by position (index mod N, `tests/run.sh:158-193`), and part 4 holds both long factory files (e2e-factory-probe ~1,299 s, e2e-factory-engine ~363 s, run alone). Part 4 took 40m52s of its 45-minute limit on 5c8215f4. 1c adds factory test files, which also shift positions.
- 1c changes the split so that no Linux part is planned above 30 minutes, without raising the 45-minute limit: the long factory files each get a part of their own (for example a file marker run.sh reads, or a separate CI job for them), with a test of run.sh's selection, and B25 checks every part's measured time on the PR's CI run against 30 minutes.

### Choices made by the review fixes (rounds 3-8)

Collected 2026-11-24 from fixes-3.md to fixes-8.md and the plan text they point to, at a3fed669. Each bullet gives the choice, the task, the source, and two checks: whether it changes a user answer above ("answer"), and whether it changes behaviour for an ordinary flow session with no FLOW_FACTORY_JOB set ("outside"). Two items the task named come from round 1 or from the plan itself; their source says so. Test-only plumbing (fixture keys, stand-in knobs, harness helpers) is left out, except where it splits a test file.

Clones, prepare and bootstrap
- The clone is made with `--no-hardlinks`, and CL1 checks a link count of 1; design edit stages L49. B1 step 23a, B7. fixes-4 P1-1. Answer: no. Outside: no.
- The launch-time fetch runs before the job lock; a failed fetch is a new not_started reason, `fetch_failed`. B2, B4, B8 step 3. fixes-3 P3-4. Answer: no. Outside: no.
- `fetch_origin(main, branches)` fetches one `+refs/heads/<b>:refs/remotes/origin/<b>` per branch with `fetch_base`'s flags, and `_branch_ok` moves into `_flow_factory_git.py`. B4. fixes-5 NOTE 5. Answer: no. Outside: no.
- The worker-area name reuses `git_address`: `<owner>_<repo>`, or `local_<basename>` for a local or unknown origin. B3. fixes-4 NOTE 1. Answer: no. Outside: no.
- Under O1's claude branch, bootstrap is a script the engine writes, with the outcome read from a file, never from the model; the script and outcome files are removed and rewritten under the no-link rule before each bootstrap. B5 step 2, B7. fixes-3 P2-6, fixes-4 P3-2. Answer: no. Outside: no.
- The bootstrap claude turn has a budget, `BOOTSTRAP_BUDGET_USD`, charged to the job's cost under stage `prepare`; it does not ask first (it is a job cost, not a probe run). B5 step 2, B7. fixes-6 P3-5. Answer: no (Q2 covers probe runs). Outside: no.
- The bootstrap turn loads no user, project or local setting source and no plugin, allows exactly `Bash(bash <script>)` and runs with `--permission-prompts none`; if an empty `--setting-sources` is refused it uses a scratch `CLAUDE_CONFIG_DIR` under J; if neither works B5 stops and asks the user. The residual that the model can write `bootstrap.jsonl` itself is appended to design residual_risks. B5 step 2. fixes-8 P2-1. Answer: no. Outside: no.
- Bootstrap's settings deny reads of every job's `gh/` folder. B8. fixes-3 P3-5. Answer: no. Outside: no.
- Bootstrap sets `XDG_CACHE_HOME`, `npm_config_cache` and `PIP_CACHE_DIR` to `<state>/cache`, and a refused write path is recorded as `refused_write`. B5 step 2, B7. fixes-6 P3-7. Answer: no (fits Q5). Outside: no.
- A prepare needs no `claude` unless its bootstrap turn runs under O1's claude branch; there a missing `claude` fails prepare `bootstrap_failed`/`claude_missing`. B7 step 2. fixes-8 NOTE 1. Answer: no. Outside: no.
- The config-loading part of 1e's protected check is built in 1c (`prelaunch_config_loading`, reason `worker_config_loading`); 1e keeps `prelaunch_protected_failed`. The list covers `.claude/`, `.mcp.json`, `**/CLAUDE.md`, `**/CLAUDE.local.md`, `.flow/workflows/**` and `.flow/triggers/**`, and the check also runs before bootstrap on a reused clone. B8, B7. fixes-1 P1-1 (round 1), fixes-3 P2-6, fixes-5 NOTE 6. Answer: no. Outside: no.

Worker sandbox and settings
- If a temporary folder is writable by default, `TMPDIR` moves under the job's state folder and the shared temporary folders are denied; P16 gains `tmp_writes`; B8 stops and asks if neither is possible. B8 step 0, B20. fixes-3 P2-7. Answer: no. Outside: no.
- The sandbox runner is found by name through the launching process's PATH, not an absolute path. B5. fixes-4 BLOCK 2. Answer: no. Outside: no.
- P16 records a worker-settings fingerprint; when the builder's settings differ, every worker launch is refused `sandbox_unchecked` naming `worker_settings_changed`; design edit worker_github_access L102. B8 step 7, B20. fixes-4 P2-3. Answer: no. Outside: no.
- A clone whose project settings, base content included, hold `permissions.additionalDirectories` or an Edit or Write allow rule outside the clone gets no worker launch. B8 (SB-L7b). fixes-5 P3-4. Answer: no (O9 rests on the scope; this keeps the scope from widening). Outside: no.
- While P16 does not show hooks run inside the sandbox, a clone whose settings hold `hooks` or another key that runs a command is refused; if project `enabledPlugins` loads a plugin's hooks into the worker, B8 stops and asks the user (this repository's base settings enable one plugin). B8, B20 (`hooks_sandboxed`). fixes-6 P2-4. Answer: no. Outside: no.
- P16 run A loads a scratch plugin copy with one added SessionStart hook and records `plugin_hooks_sandboxed`; a not-true value after B21's live run stops and asks the user. B8 step 9, B20. fixes-7 P1-1. Answer: no. Outside: no.
- Flow's Stop hook (`flow-goal-stop.sh`) and goal evaluator (`flow-goal-evaluator.sh`), when FLOW_FACTORY_JOB is set and not empty, run the deterministic checks with a variable (`FLOW_CHECKS_NO_EXEC=1`, name Inferred) under which no verification command runs, whatever the trust ledger or `executeVerificationCommands` says. The worker's own sandboxed run of the checks is unchanged; `.flow/goals/**` is not denied. B8 step 8. fixes-7 P1-1. Answer: no. Outside: no, with one scope note. Checked at a3fed669: the Stop hook runs the checks at `hooks/scripts/flow-goal-stop.sh:265`; the evaluator is reached only from the Stop hook's evaluator-loop branch (`flow-goal-stop.sh:473-485`) and runs the checks at `flow-goal-evaluator.sh:792`. Outside tests, only the launcher sets FLOW_FACTORY_JOB (`bin/_flow_factory_launch.py:304`), plus P2's own probe session (`bin/_flow_factory.py:4989`), so an ordinary session takes the unchanged branch. The new variable is read by `flow-run-deterministic-checks.sh`, which ordinary sessions also run (the Stop hook, `commands/start.md:1214`, `bin/flow-goal-judge-run.sh:83`); a session whose own environment already held that variable would skip its commands, and nothing in flow sets it on that path.
- A `worker.allowedHosts` entry that does not match a host-name pattern (dot-separated labels, last label starting with a letter) refuses worker launches `sandbox_unchecked` naming `allowed_host` and fails prepare's bootstrap; the entry is never dropped. B2, B7, B8. fixes-8 P3-2. Answer: no (narrows the recommendation "Hosts"). Outside: no.
- The engine reads worker-writable files only through `read_worker_file` (no link, regular file, size cap: 64 KiB for store files and `bootstrap.jsonl`, askHoldPolls x 512 bytes and at least 64 KiB for the poll record, 1 MiB for hashed config-loading files), and checks each folder level with `real_dir_or_refuse`; a refused poll record parks naming `question_store_refused`. B3, B5, B7, B8, B13. fixes-5 P2-1, fixes-6 NOTE 4. Answer: no. Outside: no.
- `probe --environment --reset-worker-area` is a terminal-only way back from `worker_area_changed`, refused while a non-terminal job's clone is under the recorded area. B3. fixes-6 P3-4. Answer: no. Outside: no.

Worker token
- The gh-config writer is split out as `write_gh_config`; P7 writes no token, and P16 run A writes the read-only token into its own probe gh folder and removes `hosts.yml` when it ends. B9 step 2, B20. fixes-3 P2-2, fixes-4 P3-1. Answer: no, read as the test of Q3's worker setup; Q3 names only the job's gh folder, so the probe folder is a second, short-lived place. Outside: no.
- `hosts.yml` is removed in `revoke_and_kill` and in `liveness`'s no-lease branch, so a killed launcher does not leave the token while the job is parked. B9. fixes-6 P3-3. Answer: no. Outside: no.
- If gh needs a writable folder, only GH_CONFIG_DIR (with `hosts.yml`) moves to `state/gh/`; `gitconfig`, GIT_CONFIG_GLOBAL and XDG_CONFIG_HOME stay in the launcher-written `gh/`, which is denied to Edit, Write and sandboxed writes. B9, B8, B20. fixes-7 P2-1. Answer: no (still the job's own gh folder). Outside: no.
- `readonly_token_gh` is go only when `gh issue list` also succeeds inside the sandbox with the per-job gh folder; design worker_github_access L105 names P16 only. B1 step 10, B20. fixes-6 P2-1. Answer: no. Outside: no.
- Worker text the engine copies or posts has the token replaced (`redact_token`: the literal value and GitHub's token forms): the `J/questions-final/` copy, the hold record's `text`, the relaunch prompt's question line and the `question` notice. The worker's raw stream file in `J/results/` and an encoded token are stated residuals, appended to design residual_risks. B13, B14, B1 step 27. fixes-3 P3-7, fixes-8 NOTE 7 and P3-1. Answer: no (option (b), which would leave the token in J, was rejected to keep Q3). Outside: no.
- P13 gains `keychain_read` and `engine_fetch`, and the runner's PATH gains `security`'s directory (design edit runner L28, B1 step 16a). B1, B17, B20. fixes-3 P3-6, fixes-4 P3-8. Answer: no. Outside: no.
- P13's control children use a scratch record copy with `facts.worker_token` removed, so they send no write-check request. B20 step 3. fixes-4 P3-3. Answer: no. Outside: no.

Questions, hold and await
- The launcher validates a worker's park hint with the scan's own reader and writes the hold record when none exists; the scan raises `question_stored` only for a qid with no hold record. B13. fixes-3 P1-1. Answer: no (fits Q6: the engine owns the hold record). Outside: no.
- The post-stage check fails a stage for every blocking question stored during the run with no engine answer (store ids at start recorded in the directive as `questions_at_start`), and for any question whose hold record is `held` with `answer_event` null. B2, B13. fixes-3 P2-1, fixes-6 NOTE 2. Answer: no. Outside: no.
- The hold reserve is taken from the run's share: `--max-budget-usd` is `limit + reserve`, the same reserve enters `worker_budget_paused`, and B21 step 8 asks the user if any stage has no room. The PAUSED line gains `reserve=` only when the reserve is above 0. B1 step 17c, B13, B21. fixes-3 P2-3, fixes-8 NOTE 6. Answer: no (keeps phase 1a's A.10). Outside: no.
- `await` takes the job from the caller's lease, checks the qid pattern first, and prints PARK with no lease or a foreign qid. B13. fixes-4 P3-6. Answer: no. Outside: no.
- `await` prints PARK, exit 0, when the wrapper finds no factory, and in place of any refusal from the dispatch's checks; `await` and `question` are outside the enabled gate. B13 steps 6a and 7. fixes-5 P2-2, fixes-7 NOTE 1. Answer: no. Outside: no (only callers of `flow-factory.sh await`).
- B13 step 0 checks, before later tasks build on it, that `ps` from a sandboxed Bash reaches the session's claude; if it stops short, the implementer stops and asks the user. P16 gains `ancestry_readable`. B13, B20. fixes-5 P2-2. Answer: no. Outside: no.
- The resolve-stage park goes through T:43qr or T:44b, which read a 1g fact. B13. fixes-5 P3-5. Answer: no. Outside: no.
- The scan covers each job in a `question_stored` state whose job.json names a `worktree`, with or without a live lease. B13. fixes-5 NOTE 7. Answer: no. Outside: no.
- The engine parses the question store itself with `yaml.safe_load`; `flow-question.sh answer` runs with `F/python-bin/python3` (a two-line script that execs the recorded interpreter) first on PATH; new reasons `question_store_unreadable` and `question_store_unwritable`. B13, B14. fixes-6 P2-3. Answer: no. Outside: no.

Mode records and session calls
- Mode records live in one folder per user, `<state root>/flow-factory/sessions/modes/`, outside every F; the hook writes before every one of its decisions. B11. fixes-3 NOTE 10 and P3-3. Answer: no (refines the recommendation on the PreToolUse hook). Outside: see the next two bullets.
- A mode record is accepted when its `at` is at most 10 s before the caller's start, or later. For calls tier-gate asks about (`runner start`, in-session `confirm`, the always-ask subcommands, `answer --text`) the hook also records the parsed `command`; the engine accepts those calls only on a record whose `command` equals the call, for up to 900 s, and clears `command` after one use. Stated remaining limit: a declined ask leaves a record that a call hidden from tier-gate could use within 900 s. B11, B15, B17. fixes-4 P2-1, fixes-6 P1-1. Answer: no. Outside: no by itself.
- The mode-record writer, the sessions-folder rule, the person-call rule and the `runner start` and `run` rules run in `tier-gate.sh` before its in-a-factory check, for every non-worker payload that passes its pre-filter (`flow-factory`, `_flow_factory` or `/factory` in the command). So from any repository, with or without a factory, a bare person call asks in default mode and is denied in auto mode, a chained person call is denied in every mode, and calls the hook writes for leave a mode record under the user's state root. B11 step 2, B17 step 5. fixes-4 P2-1, fixes-6 P1-1. Answer: no. Outside: yes, for sessions that run or name `flow-factory.sh` in a repository with no factory.
- `factory-state-guard.sh` denies Write and Edit of a path holding `flow-factory/sessions` or `sessions/modes`, under any root, before its early exit for a repository with no factory; tier-factory's rule 2 denies session commands naming that folder. B11 step 2a. fixes-4 P2-1, fixes-7 P2-2. Answer: no. Outside: yes, an ordinary session's Write or Edit of any such path is denied in every repository.
- The engine reads the mode-record root from probes.json `sessions_root`, recorded once with `worker_area` and removed only by the reset step; no `sessions_root` means no record is read (executor_can_confirm false). B2 step 6, B3, B11. fixes-7 P2-2. Answer: no. Outside: no.
- `answer --choice` from a session is accepted in every mode; with no record in the window the channel is `session:pid-<claude pid>-<k>`; it is refused while the interactive group is stale. B15. fixes-4 P2-2. Answer: no. Outside: no.

Runner, launch context and gates
- The plist's argument tail is fixed at `run --watch --scheduled --no-merge`; `--sandbox`, `--github-api` and `--model` no longer enter it. B17. fixes-3 NOTE 2. Answer: no. Outside: no.
- P13's matched controls start real processes against a scratch factory with no room in the cap, and `next`'s launch-context check is placed before the enabled gate. B17, B20. fixes-3 P2-5. Answer: no (fits O2). Outside: no.
- `next` and `probe` gain a `--scheduled` flag that claims the context FLOW_FACTORY_LAUNCH_CONTEXT names and is refused, exit 5, when that variable is unset. B17 step 3a. fixes-6 P2-2. Answer: no (fits O2). Outside: no.
- The O11 approval is single use (removed before the paid turn starts, whatever P13 then records), a new approval replaces an unused one, and an approval older than 3600 seconds is ignored and removed (window Inferred from "just before the plist is loaded"). B17 step 3b. Source: plan B17 interface, written when O11 was applied, not a fixes file. Answer: narrows O11, which named no time limit. Outside: no.
- `wait` is behind the enabled gate, as `next` is; `run` and `runner` are dispatched outside it (`runner print-launchd|print-cron` never reads `flow.factory.enabled`). B16, B17 step 6. fixes-7 NOTE 1. Answer: no. Outside: no.
- `wait` runs the sync's reads read only and wakes on a changed `sync_fingerprint` (with the issue digest computed in memory), a PR change or a labelled issue with no job; it writes nothing. B16. fixes-5 NOTE 4, fixes-6 NOTE 7. Answer: no. Outside: no.
- Once it holds the lock, the runner writes `F/runner.pid`; a `--watch` runner whose pass `factory_path_check` refuses exits 5; a `--watch` runner does not stop when F is removed, only on a signal; the `--no-merge` refusal is part of `run`'s argument check. B17 steps 1 and 7. fixes-8 NOTE 4. Answer: no. Outside: no.
- A probe run with a worker or judge directive reserves the cap in the live record's spend under the lock before it prints the launch step; the directive field `max_budget_cap_usd` is applied as `min(limit + reserve, cap)`. B2, B13, B20, B21. fixes-4 P1-2. Answer: no (keeps Q2's 40 USD cap and the ask before each paid run). Outside: no.
- B21 runs the environment group before P16, and P16 gives not_run naming P3 when no token fingerprint is recorded. B21 steps 4-6. fixes-3 P2-2. Answer: no. Outside: no.

Design text and tests
- Design edits made on a reviewer's recommendation, not on a user answer: stages L49 (`--no-hardlinks`), worker_github_access L102 (settings fingerprint) and L105 (P16 only), runner L28 (`security`'s directory), person_channels L46 and residual_risks[2] (a path built at run time and the session mode record), and appended residual_risks entries for the raw stream file, an encoded token and, under O1's claude branch, a model-written `bootstrap.jsonl`. B1 steps 9, 10, 16a, 23a, 26, 27; B5 step 2. fixes-3 P3-6, fixes-4, fixes-5, fixes-6 P2-1, fixes-8 NOTE 7, P2-1, P3-1. Answer: no. Outside: no.
- The write-check scenarios move to a new Linux-only file, `tests/e2e-factory-engine-token-check.test.sh`, with its own `e2e_stub_start recheck` line; `_fe_record` starts no stub. B9. fixes-7 BLOCK 1. Answer: no. Outside: no.
- `tests/e2e-factory-probe.test.sh` is split in two after B9, B17 and B20, into the new `tests/e2e-factory-probe-2.test.sh` with shared helpers in `tests/lib/factory-probe-e2e.sh`, each file planned at 25 minutes or less; both stay Linux only. B23a step 7. Source: plan B23a step 7 (listed in fixes-8 NOTE 8). Answer: no (carries out the CI split above). Outside: no.
- A task that edits an existing script under `hooks/` runs every `*.test.sh` that names it. Plan section 3. fixes-8 NOTE 2. Answer: no. Outside: no.

### Review-fix choices confirmed by the user (2026-11-24, all option 1)

- q-20261124T182001Z-5db5c0: tier-gate checks every session `flow-factory.sh` call in any repository (ask in default mode, deny in auto mode and for chained calls), and writes the mode record.
- q-20261124T182001Z-65e7b8: factory-state-guard denies Write and Edit of paths holding `flow-factory/sessions` or `sessions/modes` in every repository.
- q-20261124T182002Z-a9af38: the O11 approval is used once and expires after 3600 seconds.

### Bootstrap runner cost (2026-11-24)

- O1's fallback (bootstrap as a one-turn `claude -p`) would charge a model call to every prepare and re-bootstrap without asking, and pass the commands through a model. If B5 step 1 rules out `srt`, the choice goes to the user before B5 step 2 is built; it is not taken on recommendation.

### Free checks (2026-11-24; findings in impl-notes.md "Free checks")

- **Runner (user's answer, q-20261124T200507Z-96bcea, option 1):** bootstrap and the launcher self-test use srt (@anthropic-ai/sandbox-runtime 0.0.81, Node 22.12 or later), with an srt settings file the engine derives from `worker_sandbox_settings`. srt is a required tool that P1 records; no claude -p bootstrap branch is built.
- **Startup text (B5 step 1a), taken without asking:** no paid run (no documented way to make the sandbox fail at start on macOS). SB-L11 maps an exit before any event, and also maps the documented runtime text "Sandbox is required but failed to initialize" in the worker's stream to `sandbox_unavailable`.
- **Temp folder (B8 step 0), taken without asking:** the launcher sets `CLAUDE_CODE_TMPDIR` to a short per-job path under the state folder (TMPDIR is reset by Claude Code); P16 `tmp_writes` checks it live, and a path the docs' length rule would ignore refuses the launch.
- **Deny rules (B8, replaces O9's form), taken without asking:** only `Read(...)` and `Edit(...)` deny rules are written (Write, Grep and Glob rules do not match; Read covers Grep and Glob, Edit covers Write), with absolute paths as `//path`. The worker settings also set `permissions.blockWritesOutsideWorkingDirectories` (Claude Code 2.1.314 or later), so writes outside the clone and the added io folder are refused without a catch-all deny. `network.strictAllowlist` is set. SB-L16 keeps explicit Edit denies for `.git/info/**` and `.git/config.worktree`.
- **`await`'s job (B13 step 0), taken without asking:** `ps` cannot run inside the macOS sandbox and Linux hides ancestors, so `await` finds its job by writing a probe file into each live lease's io folder; the one folder it can write is its own job (the sandbox allows writes only to the job's own io and state). Fail closed: no writable folder or more than one gives PARK.
- **Sandboxed-Bash sign (B18 step 0), taken without asking:** the documented proxy variables (localhost with an `srt` user name), plus `SANDBOX_RUNTIME=1`; no ancestor sign, so step 0a is not built. The live confirmation is part of the user's P9 sessions in B21.

## CI part plan

## CI part plan

- Planned Linux parts (step 6), computed 2026-11-24 from the "=== durations" blocks of every Linux part of run 45352943133 (a3fed669) and run 45347434358 (5c8215f4), each file's slower time of the two, and for e2e-factory-engine and e2e-factory-probe also part 4 of run 45280564231 (cc2018a0). Every log said "up to 4 at a time". File list: the branch head before B23a (162 files; the same test files as a3fed669, which differs only in fixtures). Own part = file seconds + 60 s. Shared part = max(longest non-alone file, sum of non-alone files / 4) + sum of its alone files + 180 s.

| Part | Contents | Planned |
|---|---|---|
| 1 of 6 | e2e-factory-engine.test.sh, 551 s (run 45347434358) | 10.2 min |
| 2 of 6 | e2e-factory-probe.test.sh, 1709 s (run 45347434358) | 29.5 min |
| 3 of 6 | 40 shared files, longest 453 s, sum 2150 s | 12.0 min |
| 4 of 6 | 40 shared files, longest 249 s, sum 1018 s; alone: e2e-factory-engine-next 662 s, e2e-eval-s1-replay 144 s, e2e-review-dedup 93 s | 22.2 min |
| 5 of 6 | 40 shared files, longest 382 s, sum 2467 s | 13.3 min |
| 6 of 6 | 40 shared files, longest 177 s, sum 1302 s; alone: block-unchecked-merge 38 s | 9.1 min |

No shared part is above 30 minutes, so WF_REST_PARTS stays 4. These equal the plan's figures. The same numbers are in the comment above the matrix in flow-tests.yml.
