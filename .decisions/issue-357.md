---
issue: 357
created: '2026-12-04T19:59:44Z'
artifacts:
- type: workflow-run
  captured_at: '2026-12-04T19:59:44Z'
  workflow: start-issue
  run_id: 2026-12-04T195816Z-issue-357
  status: active
- type: escalation-asked
  captured_at: '2026-12-04T20:16:28Z'
  question_id: q-20261204T201627Z-66eed5
  blocking: 'yes'
  class: decision
  command: /flow:start 357
  situation:
  - AC3 (a real worker run)
  - AC5 (spec drafts in the PR body)
  - AC7 (change listed in the ready summary) and the review/address/resolve factory
    paths need parts that 1e (PR create/edit
  - freeze)
  - 1f (feedba
- type: escalation-asked
  captured_at: '2026-12-04T20:16:29Z'
  question_id: q-20261204T201628Z-c7a505
  blocking: 'yes'
  class: decision
  command: /flow:start 357
  situation:
  - AC9 asks for P1 without the read-only token
  - with the gh stand-in
  - to report no failed GitHub call. The token exists (P3
  - P16)
  - so the design's bin/factory-gh (only for the no-token option) is not due
- type: escalation-resolved
  captured_at: '2026-12-04T20:48:22Z'
  escalation_field: options
  outcome:
  - Build 1d fully; show the later-phase parts through the test seam
  - hand-written in/ files
  - 'out/pr.md and a job.json flag; scope note on #357'
  question_id: q-20261204T201627Z-66eed5
- type: escalation-resolved
  captured_at: '2026-12-04T20:48:23Z'
  escalation_field: options
  outcome:
  - 'Read AC9 as P1 with the probe''s gh stand-in: factory-mode commands read in/
    files instead of gh'
  - /flow:pr writes text only; P1 re-run shows no write and no unanswered call
  question_id: q-20261204T201628Z-c7a505
- type: escalation-asked
  captured_at: '2026-12-04T22:46:40Z'
  question_id: q-20261204T224639Z-eb858e
  blocking: 'yes'
  class: decision
  command: /flow:start 357
  situation: AC3 needs the paid P1 start run to reach goal creation. The recorded
    start run at P1's 1.00 USD per-command limit stopped early citing the limit; review
    spent 0.79. P1 total now 4.25 USD; 7.31 USD lef
- type: escalation-resolved
  captured_at: '2026-12-04T23:01:35Z'
  escalation_field: options
  outcome:
  - Raise P1 to 6.00 USD (start 2.50
  - pr 1.00
  - review 1.25
  - address 1.00
  - writes 0.25); 1.31 USD left
  - no room for a second run
  question_id: q-20261204T224639Z-eb858e
- type: escalation-asked
  captured_at: '2026-12-04T23:53:06Z'
  question_id: q-20261204T235306Z-44fb92
  blocking: 'yes'
  class: decision
  command: /flow:start 357
  situation:
  - A build's goal reaches achieved through start.md's verdict judge (the claude CLI).
    Inside the worker sandbox only GitHub hosts are allowed and the keychain is denied
  - so the judge most likely cannot r
- type: escalation-asked
  captured_at: '2026-12-04T23:53:07Z'
  question_id: q-20261204T235306Z-fb0524
  blocking: 'yes'
  class: decision
  command: /flow:start 357
  situation:
  - The spec-approval notice posts the spec on the issue. The outbox escapes every
    backtick of model text (your 2026-11-23 rule)
  - so the approver sees escaped text.
- type: escalation-asked
  captured_at: '2026-12-04T23:53:07Z'
  question_id: q-20261204T235307Z-71225e
  blocking: 'yes'
  class: decision
  command: /flow:start 357
  situation: In the paid P1 the writes run gains two steps; recorded cost 0.17 USD
    in 5 turns against a 0.25 limit; a run stopped on its limit fails AC3 and AC9.
- type: escalation-resolved
  captured_at: '2026-12-05T01:59:55Z'
  escalation_field: options
  outcome:
  - The engine runs the verdict judge after a build stage
  - outside the sandbox
  - on an evidence bundle the worker writes to out/
  - and moves the goal
  question_id: q-20261204T235306Z-44fb92
- type: escalation-resolved
  captured_at: '2026-12-05T01:59:56Z'
  escalation_field: options
  outcome:
  - 'Keep the rule: notice shows the escaped text in a code block'
  - says the hash is of the unescaped text in the spec commit
  question_id: q-20261204T235306Z-fb0524
- type: escalation-resolved
  captured_at: '2026-12-05T01:59:57Z'
  escalation_field: options
  outcome:
  - Raise writes to 0.40
  - total 6.15 USD
  question_id: q-20261204T235307Z-71225e
- type: escalation-asked
  captured_at: '2026-12-05T03:37:26Z'
  question_id: q-20261205T033726Z-3516b9
  blocking: 'yes'
  class: decision
  command: /flow:start 357
  situation:
  - On a job that needs spec approval
  - a build can change the factory criteria. The engine judge checks the criteria
    the build started with; after the person approves the changed spec (row 20b) the
    job go
- type: escalation-resolved
  captured_at: '2026-12-05T08:34:39Z'
  escalation_field: options
  outcome:
  - When the criteria changed
  - the approval leads to a new build judged on the approved criteria (one more build);
    jobs that need no approval stay as option 1
  question_id: q-20261205T033726Z-3516b9
- type: specification
  captured_at: '2026-12-05T09:59:06Z'
  by: specification-capture
  elements:
  - non-goals
  - failure-modes
  - interface-contracts
  - risk-map
- type: stranger-test
  captured_at: '2026-12-05T09:59:08Z'
  result: PASS
  task_count: 21
- type: goal-created
  captured_at: '2026-12-05T09:59:51Z'
  goal_id: issue-357
  source: start
- type: escalation-asked
  captured_at: '2026-12-05T12:50:14Z'
  question_id: q-20261205T125014Z-29d723
  blocking: 'yes'
  class: permission
  command: /flow:goal pause issue-357
  situation:
  - Each time a turn ends
  - the goal Stop hook runs issue-357's verification commands (factory test files).
    They overlap the build agents' tests
  - 'and when they time out they are left running (open issue #3'
- type: escalation-resolved
  captured_at: '2026-12-05T14:17:33Z'
  escalation_field: options
  outcome:
  - Pause the goal (waiting_for_user) during the build waves; resume it before the
    final evaluation
  - as in 1c
  question_id: q-20261205T125014Z-29d723
- type: goal-evaluation
  captured_at: '2026-12-05T14:17:35Z'
  goal_id: issue-357
  result: waiting_for_user
  reason: paused-during-build
- type: design-decision
  captured_at: '2026-12-10T04:30:44Z'
  id: D1
  decision: 'build all of 1d. Parts later phases build are shown through the test
    seam (tests/fixtures/factory/engine_under_test.py); hand-written in/ files; out/pr.md
    and a job.json flag: real worker launch facts from 1e/1g; PR create/edit (1e);
    pr-feedback.md and review-context.env (1f); ready summary and ...'
  category: architecture
  by: user; q-20261204T201627Z-66eed5
- type: design-decision
  captured_at: '2026-12-10T04:30:44Z'
  id: D2
  decision: 'AC9 means P1 run with the probe''s own gh stand-in (_flow_factory.py
    P1 code): in factory mode the commands read their in/ files instead of calling
    gh; and /flow:pr writes the PR text only (out/pr.md); a P1 re-run then reports
    no GitHub write and no unanswered gh call. bin/factory-gh (option 1; ...'
  category: architecture
  by: user; q-20261204T201628Z-c7a505
- type: design-decision
  captured_at: '2026-12-10T04:30:45Z'
  id: D3
  decision: the off-mode guard against a live factory job (map-design 1.6/C1) runs
    only when flow.factory.enabled resolves true; with the factory off (the setting
    false or unset) the commands behave exactly as before and print nothing new; so
    AC1 holds.
  category: architecture
  by: lead
- type: design-decision
  captured_at: '2026-12-10T04:30:45Z'
  id: D4
  decision: context --mode cannot use ps inside the macOS sandbox (1c found /bin/ps
    cannot run there; await moved its job source to the io-folder probe file; impl-notes
    item 1135/1203 in ~/.claude/plans/factory-1c/impl-notes.md). 1d makes context
    --mode find and validate the job the same way await does; so ...
  category: architecture
  by: lead
- type: design-decision
  captured_at: '2026-12-10T04:30:45Z'
  id: D5
  decision: 'worker sandbox settings (_flow_factory_launch.py worker settings) set
    "attribution": {"commit": ""; "pr": ""} so Claude Code adds no Co-Authored-By
    trailer (Claude Code settings reference; includeCoAuthoredBy is deprecated). The
    P1 re-run checks the start run''s commits have no trailer.'
  category: architecture
  by: lead
- type: design-decision
  captured_at: '2026-12-10T04:30:46Z'
  id: D6
  decision: 'inside a worker (factory variables set); nothing falls back to asking
    a person: the ask hook and every ''|| ASK_POLICY=attended'' fallback must fail
    closed to halt (one shared definition of which variables mark a worker).'
  category: architecture
  by: lead
- type: design-decision
  captured_at: '2026-12-10T04:30:46Z'
  id: D7
  decision: the risk check gave RISK=high (start.md; pr.md; review.md; address.md;
    resolve.md; specification-capture SKILL.md have many recent fix commits); so a
    design step (options; smallest change inside the existing structure chosen; invariants;
    does-not-add list) is required before specification capture.
  category: architecture
  by: lead
- type: design-decision
  captured_at: '2026-12-10T04:30:47Z'
  id: D-01
  decision: Which variables mark a worker.
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-10T04:30:47Z'
  id: D-02
  decision: What `context --mode` prints in every case.
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-10T04:30:47Z'
  id: D-03
  decision: The `context --mode` job source (D4).
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-10T04:30:48Z'
  id: D-04
  decision: '`flow-ask-policy.sh` in a worker.'
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-10T04:30:48Z'
  id: D-05
  decision: Halt behaviour of each reader (D6).
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-10T04:30:49Z'
  id: D-06
  decision: Goal id and branch come from the engine.
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-10T04:30:49Z'
  id: D-07
  decision: spec_hash input.
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-10T04:30:49Z'
  id: D-08
  decision: '`## Design` is written by every spec stage; and build runs no risk check.'
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-10T04:30:50Z'
  id: D-09
  decision: spec.maxRounds and the new settings keys.
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-10T04:30:50Z'
  id: D-10
  decision: out/pr.md format.
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-10T04:30:51Z'
  id: D-11
  decision: out/files.txt format.
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-10T04:30:51Z'
  id: D-12
  decision: goal_freeze placement.
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-10T04:30:51Z'
  id: D-13
  decision: Where the post-stage checks run.
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-10T04:30:52Z'
  id: D-14
  decision: AC8 "tracked files" and committed paths.
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-10T04:30:52Z'
  id: D-15
  decision: The finalize commit.
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-10T04:30:53Z'
  id: D-16
  decision: Spec stage allowed tools.
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-10T04:30:53Z'
  id: D-17
  decision: Effective risk after the spec stage.
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-10T04:30:53Z'
  id: D-18
  decision: The approval facts.
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-10T04:30:54Z'
  id: D-29
  decision: The spec-hash rule after every worker stage.
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-10T04:30:54Z'
  id: D-34
  decision: A build that changed the criteria on a job that needs approval builds
    again (answer U6; q-20261205T033726Z-3516b9).
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-10T04:30:55Z'
  id: D-19
  decision: The spec-approval notice.
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-10T04:30:55Z'
  id: D-20
  decision: context --mode costs nothing in off mode.
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-10T04:30:55Z'
  id: D-21
  decision: The off-mode live-job guard (D3).
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-10T04:30:56Z'
  id: D-22
  decision: Worker commit attribution (D5).
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-10T04:30:56Z'
  id: D-23
  decision: Stage prompt templates and placeholders.
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-10T04:30:57Z'
  id: D-24
  decision: What factory mode reads instead of GitHub (D2).
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-10T04:30:57Z'
  id: D-25
  decision: Read-only marker.
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-10T04:30:57Z'
  id: D-27
  decision: Fences reach the mode through `bin/flow-worker-mode.sh`; and fence text
    never names the factory.
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-10T04:30:58Z'
  id: D-30
  decision: Every shell site that decides "worker" uses the three variables.
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-10T04:30:58Z'
  id: D-28
  decision: The build's goal reaches achieved only through the engine's verdict step.
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-10T04:30:58Z'
  id: D-26
  decision: P1 runs in a job context.
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-10T04:30:59Z'
  id: D-31
  decision: How the off-mode comparison (FM-OFF1) is built.
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-10T04:30:59Z'
  id: D-32
  decision: Engine git reads no replace refs.
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-10T04:31:00Z'
  id: D-33
  decision: The worker and the engine must resolve the same journal folder.
  category: architecture
  by: design step
- type: escalation-asked
  captured_at: '2026-12-10T04:33:19Z'
  question_id: q-20261210T043319Z-61e528
  blocking: 'yes'
  class: permission
  command: /flow:start 357 (W6-2)
  situation: 'Branch is ready at 0750911a: all factory test files and scans pass locally
    with 0 failures. The PR body is drafted. Pushing and opening the PR is outward-facing.'
- type: escalation-resolved
  captured_at: '2026-12-10T07:28:39Z'
  escalation_field: options
  outcome: Push and open the PR with this body
  question_id: q-20261210T043319Z-61e528
- type: escalation-asked
  captured_at: '2026-12-10T08:42:50Z'
  question_id: q-20261210T084249Z-807831
  blocking: 'yes'
  class: permission
  command: flow:start
  situation:
  - 'CI on PR 387 passed at 8f876e51 (31 pass; longest parts: macOS 53m02s'
  - Linux 27m17s). The P1 record in the PR is still the phase 0 run; the new P1 parts
    have not run against this branch.
- type: escalation-asked
  captured_at: '2026-12-10T08:42:55Z'
  question_id: q-20261210T084254Z-43df4f
  blocking: 'no'
  class: permission
  command: flow:start
  situation:
  - Plan section 1.4 asks for a scope note on issue 357 that lists what phase 1d shows
    only with hand-written inputs until phases 1e to 1g merge
  - and the two limits that hold until then.
- type: escalation-resolved
  captured_at: '2026-12-10T08:50:36Z'
  escalation_field: options
  outcome:
  - Run the paid P1 re-run now with a 6.15 USD limit (7.31 USD left of the 42 USD
    cap; 1.16 after)
  - commit the evidence and push
  question_id: q-20261210T084249Z-807831
- type: escalation-resolved
  captured_at: '2026-12-10T08:50:37Z'
  escalation_field: options
  outcome: Post the scope note on issue 357 as drafted
  question_id: q-20261210T084254Z-43df4f
- type: escalation-asked
  captured_at: '2026-12-10T08:53:58Z'
  question_id: q-20261210T085357Z-6985c8
  blocking: 'yes'
  class: permission
  command: flow:start
  situation:
  - The approved P1 run writes the probe record and the spend in the main checkout's
    factory folder
  - as the phase 0 and 1c runs did (run from the main checkout with a plugin copy
    outside the repo). A stan
- type: escalation-resolved
  captured_at: '2026-12-10T08:54:57Z'
  escalation_field: options
  outcome: Allow this one probe run to write the main checkout's factory record through
    flow-factory.sh; I make no other reads or writes there
  question_id: q-20261210T085357Z-6985c8
- type: escalation-asked
  captured_at: '2026-12-10T09:01:34Z'
  question_id: q-20261210T090133Z-a6c92f
  blocking: 'yes'
  class: decision
  command: flow:start
  situation:
  - 'P1-7 (2.23 USD; 36.92 of 42 spent) is no-go on 3 parts. start: Claude Code 2.1.337
    refuses the /flow:start goal ! block because of rm -- "$GOAL_PATH" (new on this
    branch)'
  - so /flow:start cannot load.
- type: escalation-resolved
  captured_at: '2026-12-10T09:22:31Z'
  escalation_field: options
  outcome: Fix the rm defect test-first now; run one small paid check (limit 0.20
    USD) to confirm the plugin-root cause; then come back with its fix and a P1 re-run
    plan
  question_id: q-20261210T090133Z-a6c92f
- type: escalation-asked
  captured_at: '2026-12-10T12:51:25Z'
  question_id: q-20261210T125124Z-ec145a
  blocking: 'yes'
  class: decision
  command: flow:start
  situation: 'P1 must re-run: the start fix and the probe fix change the plugin tree.
    The real launcher already sets CLAUDE_PLUGIN_ROOT; only P1 left it out. P1''s
    limit is 6.15 USD; 5.08 of the 42 USD cap is left.'
- type: escalation-resolved
  captured_at: '2026-12-10T12:55:32Z'
  escalation_field: options
  outcome: Raise the cap to 48 USD and re-run P1 once with its normal limits
  question_id: q-20261210T125124Z-ec145a
- type: escalation-asked
  captured_at: '2026-12-10T18:34:30Z'
  question_id: q-20261210T183429Z-b9dec4
  blocking: 'yes'
  class: permission
  command: flow:start
  situation: P1 re-run under the 48 USD cap (limit 6.15; 36.92 spent). It runs from
    the main checkout and writes the probe record to the main checkout's .flow/factory
    through flow-factory.sh; the earlier permissio
- type: escalation-resolved
  captured_at: '2026-12-10T18:35:50Z'
  escalation_field: options
  outcome:
  - Allow one P1 run
  - started after CI passes on 74cd1b10
  question_id: q-20261210T183429Z-b9dec4
- type: escalation-asked
  captured_at: '2026-12-10T21:27:40Z'
  question_id: q-20261210T212740Z-07693b
  blocking: 'yes'
  class: permission
  command: flow:start
  situation:
  - 'P1 did not run (nothing spent): the probe takes --cap-usd only below the recorded
    cap of 42'
  - so one call cannot raise it. The cap was raised to 42 before by writing spend.cap_usd
    in the main checkout'
- type: escalation-resolved
  captured_at: '2026-12-11T00:05:24Z'
  escalation_field: options
  outcome:
  - Allow one write that sets cap_usd to 48 in the main checkout's probe record (locked
    helper
  - nothing else changed)
  - then run P1
  question_id: q-20261210T212740Z-07693b
- type: escalation-asked
  captured_at: '2026-12-11T00:13:14Z'
  question_id: q-20261211T001313Z-8e1606
  blocking: 'yes'
  class: decision
  command: flow:start
  situation: 'P1-8 commit_attribution no-go: the start worker read the test repo''s
    .claude/settings.json (planted with a Co-Authored-By line) and typed that line
    into its own git commit -m. Claude Code''s automatic'
- type: escalation-asked
  captured_at: '2026-12-11T00:13:14Z'
  question_id: q-20261211T001314Z-56d104
  blocking: 'yes'
  class: decision
  command: flow:start
  situation:
  - 'P1-8 no_ask and pr_md no-go have one cause: the probe skips the engine''s verdict
    step between start and pr'
  - so the goal stayed active and /flow:pr's goal gate correctly stored a blocking
    question and
- type: escalation-resolved
  captured_at: '2026-12-11T00:17:58Z'
  escalation_field: options
  outcome:
  - Engine post-stage check fails a stage whose new worker commits carry a Co-Authored-By
    or Generated-with line
  - plus a factory-mode sentence in the commit steps
  question_id: q-20261211T001313Z-8e1606
- type: escalation-resolved
  captured_at: '2026-12-11T00:17:58Z'
  escalation_field: options
  outcome:
  - Probe runs the engine's real verdict step
  - with the paid judge
  question_id: q-20261211T001314Z-56d104
- type: escalation-asked
  captured_at: '2026-12-12T01:25:30Z'
  question_id: q-20261212T012530Z-1f6595
  blocking: 'yes'
  class: permission
  command: flow:start
  situation:
  - P1 must run again on f930411d to show the attribution check and the verdict step
    live. Cap 48 USD
  - 40.73 spent
  - 7.27 left. P1's limit is now 6.90 (0.75 of it for the judge
  - which has no hard limit
  - so
- type: escalation-resolved
  captured_at: '2026-12-13T01:15:54Z'
  escalation_field: options
  outcome: Allow one P1 run after CI passes on f930411d
  question_id: q-20261212T012530Z-1f6595
- type: escalation-asked
  captured_at: '2026-12-13T01:23:07Z'
  question_id: q-20261213T012306Z-92ee1f
  blocking: 'yes'
  class: decision
  command: flow:start
  situation: 'P1-9 (3.79 USD; 44.52 of 48 spent): every part fixed in this PR is go.
    gh_log is no-go: Claude Code itself ran git fetch --upload-pack=git-upload-pack
    three times in the pr run; the engine read rule ('
- type: escalation-resolved
  captured_at: '2026-12-13T08:39:38Z'
  escalation_field: options
  outcome:
  - Align the engine rule with the hook (plain git-upload-pack is a read)
  - test-first in this PR
  - no P1 re-run now; the next P1 run comes with phase 1e
  question_id: q-20261213T012306Z-92ee1f
- type: escalation-asked
  captured_at: '2026-12-13T17:53:53Z'
  question_id: q-20261213T175352Z-8e5e73
  blocking: 'yes'
  class: decision
  command: flow:start
  situation:
  - Goal AC9
  - AC12 and AC13 require the P1 record's plugin tree to equal HEAD's
  - and AC9 also gh_log go. P1-9 matches f930411d; HEAD differs only by the git read
    rule fix you chose to make without a re-ru
- type: escalation-resolved
  captured_at: '2026-12-13T22:40:12Z'
  escalation_field: options
  outcome:
  - 'Amend the three criteria: the P1 record''s tree must equal f930411d''s'
  - the plugin diff since f930411d must be only those two files
  - and AC9's gh_log is shown by the tests with P1-9's three fetches (S21
  - TF15) instead of the live part
  question_id: q-20261213T175352Z-8e5e73
- type: goal-evaluation
  captured_at: '2026-12-13T22:41:23Z'
  goal_id: issue-357
  result: active
  reason: resumed-for-final-evaluation
- type: escalation-asked
  captured_at: '2026-12-14T00:46:01Z'
  question_id: q-20261214T004600Z-137b58
  blocking: 'yes'
  class: decision
  command: /flow:goal evaluate issue-357
  situation:
  - 'AC3 failed only on its plugin-tree check: it compares the P1-9 record''s tree
    (taken at f930411d) with HEAD''s'
  - which changed with the git rule fix. AC9
  - AC12 and AC13 were amended for the same reason;
- type: escalation-resolved
  captured_at: '2026-12-14T09:21:25Z'
  escalation_field: options
  outcome: 'Amend AC3 the same way: compare the record with f930411d''s tree and require
    that only _flow_factory.py and tier-factory.sh changed since'
  question_id: q-20261214T004600Z-137b58
- type: escalation-asked
  captured_at: '2026-12-14T09:23:17Z'
  question_id: q-20261214T092316Z-1c37d2
  blocking: 'yes'
  class: decision
  command: /flow:goal evaluate issue-357
  situation:
  - The user chose a post-stage check that fails a stage whose commits carry an attribution
    line. Without asking
  - 'I added a repair: before a retry the engine rewrites the flagged commit messages
    (new ids'
- type: escalation-asked
  captured_at: '2026-12-14T09:23:19Z'
  question_id: q-20261214T092318Z-6c0d65
  blocking: 'yes'
  class: decision
  command: /flow:goal evaluate issue-357
  situation:
  - 'The attribution line rule also deletes matching lines from the PR body in factory
    /flow:pr without reporting them. Tested: it deletes ''- Co-Authored-By: trailers
    are rejected by the check'''
  - '''Generated'
- type: escalation-resolved
  captured_at: '2026-12-14T09:27:51Z'
  escalation_field: options
  outcome: Remove the repair; the retry prompt names the flagged commits and the worker
    rewrites them itself
  question_id: q-20261214T092316Z-1c37d2
- type: escalation-resolved
  captured_at: '2026-12-14T09:27:52Z'
  escalation_field: options
  outcome:
  - Narrow the rule to Claude's own lines (Co-Authored-By naming Claude or an anthropic.com
    address
  - Claude-Session
  - the footer as a whole line
  - a bare session URL) for commits and PR text
  - and have /flow:pr refuse a body with such a line instead of deleting it
  question_id: q-20261214T092318Z-6c0d65
- type: escalation-asked
  captured_at: '2026-12-14T21:45:27Z'
  question_id: q-20261214T214526Z-9be25b
  blocking: 'yes'
  class: decision
  command: /flow:goal
  situation:
  - The attribution rework changed 17 plugin files since the P1-9 record at f930411d
  - including P1's planted fixture and the stage prompts. Goal checks AC3
  - AC9
  - AC12 and AC13 allow only two changed files
- type: escalation-resolved
  captured_at: '2026-12-14T23:10:28Z'
  escalation_field: options
  outcome:
  - 'Amend the four checks: keep P1-9 as the live record and accept the attribution
    rework without another run'
  - listing the changed files; shorten AC9 below 1000.
  question_id: q-20261214T214526Z-9be25b
- type: goal-evaluation
  captured_at: '2026-12-15T06:48:44Z'
  goal_id: issue-357
  result: pass
  evidence_bundle: .flow/runs/2026-12-04T195816Z-issue-357
  failures: none
  commit: 3b0760a9
- type: escalation-asked
  captured_at: '2026-12-15T06:49:13Z'
  question_id: q-20261215T064912Z-3a748a
  blocking: 'yes'
  class: permission
  command: /flow:goal evaluate issue-357
  situation:
  - All 13 acceptance checks of goal issue-357 exited 0 at commit 3b0760a9
  - and CI on 3b0760a9 is green (31 passed
  - 1 skipped). The goal can move from active to achieved.
- type: escalation-resolved
  captured_at: '2026-12-15T07:56:40Z'
  escalation_field: options
  outcome: Mark the goal achieved
  question_id: q-20261215T064912Z-3a748a
- type: goal-evaluation
  captured_at: '2026-12-15T07:56:46Z'
  goal_id: issue-357
  result: achieved
  reason: user-confirmed
- type: escalation-asked
  captured_at: '2026-12-15T07:58:35Z'
  question_id: q-20261215T075832Z-008e1c
  blocking: 'no'
  class: permission
  command: /flow:pr description update
  situation: The PR 387 description says the attribution rule does not read headings
    or session links; commits after P1-9 changed that. Four sentences need updating.
- type: escalation-resolved
  captured_at: '2026-12-15T08:15:07Z'
  escalation_field: options
  outcome: Update the description as shown
  question_id: q-20261215T075832Z-008e1c
- type: workflow-run
  captured_at: '2026-12-15T10:19:11Z'
  workflow: start-issue
  run_id: 2026-12-04T195816Z-issue-357
  status: completed
- type: workflow-run
  captured_at: '2026-12-15T10:19:33Z'
  workflow: merge-pr
  run_id: 2026-12-15T101732Z-merge-pr-387
  status: active
- type: escalation-asked
  captured_at: '2026-12-15T10:20:04Z'
  question_id: q-20261215T102002Z-ddc118
  blocking: 'yes'
  class: permission
  command: /flow:merge 387 Phase 3
  situation:
  - 'PR 387 in synaptiai/synapti-marketplace is ready: 31 checks pass and 1 is skipped
    at 82024ce9'
  - it is mergeable without conflicts
  - the finding ledger is clear and goal issue-357 is achieved. main requi
- type: escalation-resolved
  captured_at: '2026-12-15T10:20:50Z'
  escalation_field: options
  outcome: Squash merge and delete the branch
  question_id: q-20261215T102002Z-ddc118
- type: workflow-run
  captured_at: '2026-12-15T10:21:32Z'
  workflow: merge-pr
  run_id: 2026-12-15T101732Z-merge-pr-387
  status: completed
---

## Design


Read on 2026-12-04 in the worktree `.worktrees/issue-357` at 8b8d34e8 (origin/main 57c9667b plus the #356 journal commit), read only; no test, probe, engine, hook or gh call was run. Paths are relative to `plugins/flow/` unless they start with `docs/` or `tests/` at the repository root. "design X" is the key X of `docs/flow-factory/design.json`. Binding inputs: decisions D1-D7 in the task (two user answers recorded in `.decisions/issue-357.md` as q-20261204T201627Z-66eed5 and q-20261204T201628Z-c7a505, and the lead's D3-D7), the five maps in this folder, and the user's answers of 2026-12-05: U1 (q-20261204T235306Z-44fb92, D-28), U4 (q-20261204T235306Z-fb0524, D-19), U5 (q-20261204T235307Z-71225e, D-26) and U6 (q-20261205T033726Z-3516b9, D-34).

The issue body itself was not read in this step (gh is not allowed here). The eleven acceptance criteria are taken from the headings of map-design.md, which quotes them.

### Risky files and their callers

The risk check gave RISK=high (D7). The files it named, with what was read in each and who calls it:

- `commands/start.md`. Preflight fence 72-138 (gh auth :107, issue state :111, ls-remote :116); EXPLORE fence 151-203 (gh issue view :171/:178, comment count :184/:189); criteria 212-230 (the zero-criteria ask :219, `gh issue edit` :228); the risk check and design step :235-250 (`RISK=high` writes `## Design`, :248); specification capture :254; assignment :336; goal block 348-472 (`GOAL_ID="issue-$ISSUE_NUM"` :388, terminal goal ask :482, branch "set after Phase 2" :490); FlowRun block 525-554 (`GOAL_LINK=issue-$ISSUE_NUM` :550); branch creation 602-605; `--branch-strict` goal lookup :1199. Callers: the person's `/flow:start N`, and in the factory the build stage prompt (design stages item 5). Tests that run its fences: e2e-commands.test.sh:96 (preflight), e2e-goal-stop-branch.test.sh:284 (goal block), e2e-risk-check, e2e-start-goal-evaluate, e2e-flow-dir-symlinks:695/711/857, e2e-ask-policy A6 (map-tests §5).
- `commands/pr.md`. Phase 1 fence 55-282 (`gh repo view` :63, `gh issue view` :118, `gh pr list` :131, review exceptions 179-210); Phase 3 321-380 and Phase 4 381-631 (fences 387-408 and 460-497 are settings reads); 7a :636; step 8 description check :666-690; push :725 and `gh pr create` :729 (indented fences, which `e2e_fence` cannot extract, map-commands "Fences with no marker"); `PR_MANIFEST_BLOCK` 738-894. Callers: the person's `/flow:pr`, the factory open_pr stage, P1 (`P1_COMMANDS`, bin/_flow_factory.py:5236).
- `commands/review.md`. PR facts :92/:115; goal hunk :185-229 and :565; previous reviews :484; diff files :502; issue text :527; checkout 598-632; cycles 722-775; self-review :1758-1768; minimalScope 1922-1938; post :2208 and marker :2303. Callers: `/flow:review N`, factory review stage, P1.
- `commands/address.md`. PR facts :89/:112; feedback reads 126-189 and 278-312; checkout :340; comment lookup :446; cycle count :567; push :1043; replies :1078; resolution marker :1374; body edit 1426-1449; reviewer :1457. Callers: `/flow:address N`, factory rework stage, P1.
- `commands/resolve.md`. PR mode setup 97-120; asks :223, :239, :240; merge commit :268. Callers: `/flow:resolve`, factory resolve stage.
- `skills/specification-capture/SKILL.md`. Step 1 journal-first reuse (:20-22), Step 2 `## Design` merge (:28), Step 3 one blocking escalation per missing element (:30-34), Step 4 write with `journal-append.sh --replace-heading` (:36-40). Callers: start.md:254, design.md, brainstorm.md, goal-contract-capture (map-tests §5 "specification-capture").

The engine files the change reaches, read for the options below: `bin/flow-ask-policy.sh` (1-42), `hooks/scripts/ask-policy.sh` (36-63), `bin/flow-factory.sh` (99-108 worker checks and fast path, 405-453 record lookup and the await-only `FLOW_FACTORY_MAIN` fallback), `bin/_flow_factory_person.py` (`WORKER_VARS` :108, `_context_check` :1240-1284, `cmd_context` :1287-1300, `cmd_status` :1186-1196), `bin/_flow_factory_caller.py` (`WORKER_VARS` :66), `bin/_flow_factory_questions.py` (`await_paths` :843-863, `live_lease_jobs` :879-911, `_io_writable` :914-931, `_await` :1015-1051), `bin/_flow_factory_launch.py` (`launch_settings` :457-486, `render_prompt` :652-681, `question_rules` :1462-1509, `finish` :1557), `bin/_flow_factory_git.py` (`ignore_lines` :352-365, `_excludes` :368-383, `tree_dirty` :386-391), `bin/_flow_factory_table.py` (`_max_intake_rounds` :179-187, `_UNBUILT` :239-252, deferred 1d effects :610-621), `bin/_flow_factory_next.py` (`caller_effects` :1800-1900), `bin/_flow_factory.py` (`P1_GH_FIXTURES` :5323-5342, `ctx.launch` :5364-5390, `probe_p1` :6251-6371, `worker_sandbox_settings` :6845, `worker_settings_fingerprint` :6912-6920), `references/factory-transitions.json` (rows 11-20, 15-19, 39, 39d, 43a, 52s; facts :54-57).

### Options

1. **Smallest change inside the existing structure.** Every command keeps its fences and its ordinary path. Factory mode is one question, asked of one program: `flow-factory.sh context --mode`, which fences reach through a three-line executed script `bin/flow-worker-mode.sh` (D-27). "A worker" is any of `FLOW_FACTORY_JOB`, `FLOW_FACTORY_DIRECTIVE`, `FLOW_FACTORY_IO` set, and a test pins every shell site that decides it to `_flow_factory_caller.WORKER_VARS` (D-01, D-30). Each changed `!` fence calls `flow-worker-mode.sh` once and prints the `FACTORY_MODE=` line only when it is not `off`, then branches three ways inside the fence (D-05). `flow-ask-policy.sh` asks the same program first and prints `autonomous` or `halt`. Model-run steps are skipped by one prose rule per step, written next to the step. The engine side extends the existing places: post-stage checks go beside `question_rules` in the launcher, the four 1d facts follow the `_max_intake_rounds` pattern in the table, the 1d effects become caller handlers in `JobPass.caller_effects`, and new job fields go into the existing job schema. No new command, no new hook, no new settings section, no gh stand-in on the worker PATH (D2).
2. **A factory copy of each command.** Ship `commands/factory-start.md`, `factory-pr.md` and the others, which the stage prompts name, and leave the ordinary commands untouched. AC1 then holds by construction. Cost: six command files that must track every later change to their originals (start.md alone is about 1300 lines, and the recent fix commits in these files are why the risk check fired), and the A7, frontmatter, tier-docs and fence scans run over twice the text. A fix to the ordinary command that is not copied makes the factory run the old behaviour.
3. **One factory-mode library sourced by every fence.** A new shell library that every changed fence sources (after the inline `FLOW_ROOT` resolver), giving shell functions `fm_mode`, `fm_in` (read an in/ file) and `fm_stop`. It removes the repeated three-line pattern from about 30 fences. Cost: a new sourced file under every fence of six commands; `plugin-root-resolution`, `command-frontmatter`, `e2e-tier-gate-fences` and `no-interpreting-print` scan every fence and would each need a new allowance; a sourced file that fails to load changes the ordinary path, which AC1 forbids.

### Chosen

Option 1. It meets AC1-AC11 and the three probe items with no new command and no new sourced library. The ordinary path of each fence is unchanged in text and in output (Invariant 1), which a byte-comparison test can check. Option 2's guarantee for AC1 is obtained instead by that test. Option 3's saving (about 60 repeated lines) does not pay for a new file under every scanned fence.

### Decisions settled in this step

Each decision names its reason. "Inferred" means no source gives the value and the reason is this step's.

- **D-01 Which variables mark a worker.** A process is a worker when any of `FLOW_FACTORY_JOB`, `FLOW_FACTORY_DIRECTIVE` or `FLOW_FACTORY_IO` is set and not empty. Source of the list: `_flow_factory_caller.WORKER_VARS` (bin/_flow_factory_caller.py:66), which the person-only refusal already uses (bin/flow-factory.sh:99). `_flow_factory_person.WORKER_VARS` (:108) is removed and imports the caller's list; the wrapper's off fast path (bin/flow-factory.sh:104-105) checks all three. `FLOW_FACTORY_MAIN` alone does not mark a worker: it only locates a checkout, and tier-gate's `_tg_in_factory` (hooks/scripts/tier-gate.sh:646-648) answers a different question (path protection) and stays as it is. Reason: with today's two-variable fast path, a process with only `FLOW_FACTORY_IO` set gets `FACTORY_MODE=off`, so the ask policy would read the clone's settings and could print `attended` inside a worker (map-askpolicy finding 4), which D6 forbids. The shell copies (wrapper fast path, wrapper person-only check) are pinned equal to the Python list by a test (task W1-2); the hook sites follow D-30.
- **D-02 What `context --mode` prints in every case.** Exactly one line `FACTORY_MODE=on|off|invalid`, exit 0, for every outcome once the arguments are `context --mode`. The wrapper's refusals (no probe record, interpreter refused, jq missing, factory path changed) print `FACTORY_MODE=invalid` for this subcommand, with the refusal reason on stderr, instead of `FACTORY_REFUSED=` and exit 5. The Python dispatcher's own refusals (`FACTORY_REFUSED=not_built`, `except Refused`, bin/_flow_factory.py:10818-10835) and any crash are handled in the wrapper too: for `context --mode` only, the wrapper runs the interpreter as a child instead of `exec` (bin/flow-factory.sh:474), prints its stdout line when it is exactly `FACTORY_MODE=on`, `FACTORY_MODE=off` or `FACTORY_MODE=invalid`, and otherwise prints `FACTORY_MODE=invalid` and sends the child's output to stderr, exit 0. So `_flow_factory.py` does not change for this. Reason: under D6 a caller must never get a line it cannot read as a mode; a missing line would otherwise be read by each caller in its own way (map-askpolicy finding 2).
- **D-03 The `context --mode` job source (D4).** The ps walk is not used. The checks, in order, each naming the failed check on stderr:
  1. variables: `FLOW_FACTORY_JOB`, `FLOW_FACTORY_DIRECTIVE`, `FLOW_FACTORY_IO` and `FLOW_FACTORY_MAIN` all set;
  2. job_key: `FLOW_FACTORY_JOB` matches the job key pattern;
  3. factory_dir: F from `_flow_factory_questions.await_paths()` (launcher walk when ps can run, else the cwd's factory, else the factory of `FLOW_FACTORY_MAIN`; each needs probes.json; questions.py:843-863), and F's main checkout is the realpath of `FLOW_FACTORY_MAIN`; the wrapper gives `context --mode` the same `FLOW_FACTORY_MAIN` fallback it gives `await` (flow-factory.sh:427-441). The cwd step skips a job clone: a clone is its own repository (bin/_flow_factory_jobs.py:277-293), so from a clone the cwd factory would be `<clone>/<runtime dir>/factory`, a folder the worker's sandboxed Bash can write; the shared cwd lookups (`ff_cwd_lookup` in the wrapper and `_flow_factory_caller._cwd_factory_dir`, :248-262) treat a repository carrying the clone key of D-21 as having no factory, for await and `context --mode` alike, so both still find the job the same way (D4) and neither reads or execs from a probe record inside the clone;
  4. job: `J/job.json` of the key's issue names this key;
  5. io: realpath of `FLOW_FACTORY_IO` equals realpath of the job's `io_dir`, and `_io_writable(io_dir)` (questions.py:914-931) can make and remove a probe file there;
  6. lease: `<directive>.lease.json` exists for `FLOW_FACTORY_DIRECTIVE`, names it, is not revoked, its directive is the job's current directive, and its `heartbeat_at` is within `flow.factory.leaseSeconds` (the rule `live_lease_jobs` applies, questions.py:879-911);
  7. worktree and toplevel: the job's `worktree` is set and `git rev-parse --show-toplevel` from the caller's cwd equals it (as today, person.py:1263-1268);
  8. the four values `FLOW_FACTORY_JOB_KEY`, `_ISSUE`, `_BRANCH`, `_GOAL_ID` equal job.json (as today, :1277-1282).
  Reason: inside the macOS sandbox `/bin/ps` cannot run and Linux hides the ancestors (1c impl-notes, B13 free checks), so today's `claude_ancestor` check makes every sandboxed Bash call `invalid`. Inside the sandbox, only the job's own io folder accepts a write (P16 part `sibling_io_refused`), so check 5 ties a sandboxed caller to its job. Outside the sandbox (hooks, and `!` blocks if they run unsandboxed) check 5 always passes, and the binding rests on checks 6-8: a live lease of this directive and a cwd inside the job's clone. Unlike await, the job is the one the variables name, not "the only writable live job", so two live jobs do not make every unsandboxed caller fail. The design's "heartbeat freshness is not checked" is replaced by check 6 because D4 says "the same way await does"; task W1-1 changes the Detection text in design.json to match. No ancestor check is kept even where the ancestry can be read: on Linux a sandboxed caller's ps runs but the PID namespace hides its ancestors, so it reads an ancestry with no claude in it (~/.claude/plans/factory-1c/impl-notes.md:266, :289-290), and a rule "check the ancestor when the ancestry can be read" would make every sandboxed Linux worker `invalid`; telling the sandbox apart by another sign does not help, because the only sign found is an environment variable (impl-notes.md:262-270) that any caller can set. The processes outside the sandbox that carry the variables are the worker session's own hooks and `!` blocks, whose binding is checks 6-8.
  Residual (written into design residual_risks by W1-1): a session a person starts inside a job's clone, whose repository settings set the eight variables to a live job's values, gets `on`. A session in the main checkout gets `invalid` (check 7).
- **D-04 `flow-ask-policy.sh` in a worker.** When D-01 says worker, it runs `flow-factory.sh context --mode` from its own folder and prints `autonomous` when the line is exactly `FACTORY_MODE=on`, else `halt`, both with exit 0, and it never reads the cascade (so a clone's `autonomous: false` cannot make a worker attended). When D-01 says not a worker it runs the unchanged existing path. Exit 2 keeps its meaning and can only happen outside a worker.
- **D-05 Halt behaviour of each reader (D6).**
  - The ten `ASK_POLICY_BLOCK`s (start.md:53-59, pr.md:38-44, address.md:38-44, review.md:34-40, commit.md:33-39, resolve.md:33-39, merge.md:33-39, setup.md:30-36, goal.md:36-42, resume.md:32-38): the fallback becomes: when none of the three worker variables is set, `ASK_POLICY=attended` (today's fallback, tested in shell before any call, so a person with a broken install keeps today's behaviour); otherwise `ASK_POLICY=autonomous` only when `"$FLOW_ROOT/bin/flow-worker-mode.sh"` prints exactly `FACTORY_MODE=on`, and `halt` for any other output, an empty output or a script that cannot start. When the value is `halt` the block prints `ASK_POLICY=halt` and then `factory context invalid; stopping`, and the dispatch prose line under each block reads "`ASK_POLICY=halt`: stop the command here and print the reason line; run no further step." Off mode prints exactly what it prints today.
  - `RESUME_QUESTIONS_BLOCK` (resume.md:280-313): the `Q_POLICY` assignment moves into the `else` branch above `printf STATE=open` (with the same fallback); on `halt` it prints `ASK_POLICY=halt` and the reason line and exits 0 before any `STATE=` or `QUESTION=` line; the class switch gains no other change.
  - `hooks/scripts/ask-policy.sh`: first, in shell, before the jq check and before any other call: when any of the three worker variables is set, it denies every AskUserQuestion whatever its source, with a fixed JSON written by `printf` (no jq needed), and calls nothing: it runs neither the wrapper nor `flow-ask-policy.sh`. The reason is one fixed text for both cases: "flow ask policy: factory worker. No person is at this session. If the command printed ASK_POLICY=halt, stop. Otherwise store a blocking question with bin/flow-question.sh add --issue <N> --blocking yes and wait with flow-factory.sh await <qid>; take the recommended option for any other question." Reasons for calling nothing: the hook runs outside the sandbox, and a wrapper call from a job clone could reach a probe record the worker wrote in the clone and run the interpreter it names (D-21 also closes that on the wrapper side); a call can fail or hang, and a fixed text cannot contradict the `ASK_POLICY=` line the command printed. Outside a worker the hook is byte-for-byte today's behaviour. Reason for denying `flow:decision` and `flow:permission` too: a worker has no person at the tool (claude -p offers no AskUserQuestion, references/ask-policy.md:56), and D6 says nothing in a worker falls back to asking.
  - Every changed non-policy fence (start preflight and EXPLORE, goal block, FlowRun block, pr Phase 1, commit, review and address context fences, resolve, branch-and-task-management): calls `flow-worker-mode.sh` once into `FM` and branches three ways: `FACTORY_MODE=off` runs the ordinary path and prints nothing new; `FACTORY_MODE=on` prints that line and runs the factory path; anything else (`invalid`, an empty value, other text, a script that could not start) prints the value it got (when not empty) and `factory context invalid; stopping` and stops the fence before any other output. One exception, for a person with a broken install: when `FM` is empty or not a `FACTORY_MODE=` line and none of the three worker variables is set, the fence runs the ordinary path (the same shell test the ASK_POLICY_BLOCK fallback uses). The specification-capture blocks `SPEC_FACTORY_MARKER`, `SPEC_FACTORY_REWRITE` and `SPEC_FACTORY_DRAFT` take the same three-way branch: `on` runs the block, `off` prints `SPEC_CAPTURE_BLOCK: not_factory_mode` and does nothing else, anything else prints the stop line; so they are in the fence list FM-HALT4 runs and Invariant 5 has no exception.
  - `bin/flow-question.sh add`: in a worker (D-01) without `--issue N` it refuses with exit 2 and `flow-question.sh: --issue is required in a factory worker`.
- **D-06 Goal id and branch come from the engine.** In factory mode (`on`), start.md's goal block sets `GOAL_ID="$FLOW_FACTORY_GOAL_ID"`; a terminal goal under that id is this job's own, and every terminal status (achieved, failed, cancelled) prints `FLOW_GOAL_STATE=create`, so the goal is written again from the current marked `## Factory criteria` and the :482 ask cannot run. For an achieved goal the factory branch of the block first removes the file (`rm -f -- "$GOAL_PATH"`), because `flow-goal-record.sh --create` replaces a failed or cancelled goal but refuses an achieved one (bin/flow-goal-record.sh:446-452; start.md:476); the goal path is a finalize path, so the removal and the new goal are committed together by the finalize commit. Achieved is included because a job can build twice: a build that changed the spec parks at row 20b, the person's change request sends it back to spec (row 16), and the next spec success enters build again (rows 13 and 14, whose `resume_state` default is build, factory-transitions.json), and a build that changed the marked `## Factory criteria` on a job that needs approval parks at row 20c, whose approval enters build again (row 15, D-34); an achieved goal kept as `exists` there would be the first build's goal, made from the old criteria, and the D-13 check and goal_freeze would accept it. A build relaunch after a verdict commit whose result was not recorded (the launcher stopped between the two) finds the goal `active` again: the launcher drops that commit before the worker starts (D-28, "A verdict commit whose result was lost"), and the verdict step judges the build again, one more judge call on the same criteria. The goal-contract-capture call at :490 is passed `branch: $FLOW_FACTORY_BRANCH`. The FlowRun block prints `GOAL_LINK=$FLOW_FACTORY_GOAL_ID`. Branch creation (602-605) and assignment (:336) are skipped. The values are used only after the same fence's `context --mode` printed `on`, which checked them against job.json (D-03 check 8). In factory mode the goal block also sets the creation mode to `always` and does not read `flow.goals.enabled` or `flow.goals.goalCreation` (start.md:340-346, :373-376): under `auto` a run with no criterion carrying a verification command skips goal creation silently (start.md:478-481), and `off` or `enabled: false` in a target repository's settings would leave every build without a goal, so every build would fail the D-13 goal check and the job would park after its last attempt.
- **D-07 spec_hash input.** spec_hash is the full 64-hex sha256 of this text, built by one engine function `fspec.spec_hash(clone, commit, n, job_key)` (new module `bin/_flow_factory_spec.py`):
  1. The journal file is `<journal dir>/issue-N.md` with the journal dir from `_flow_factory_git._flow_dirs(fdir)` (the engine's own resolution, the one `_excludes` uses at _flow_factory_git.py:368-383; D-33 for a clone that would resolve another one), read as the blob at `commit` with the engine's hardened git (`git show <commit>:<path>`, with `GIT_NO_REPLACE_OBJECTS=1`, D-32), never from the working tree. A missing blob counts as an empty file. A blob over 1 MiB (`git cat-file -s` first) is not read: the stage fails `blob_too_large <path>`.
  2. For each heading in this fixed order: `## Specification`, `## Factory criteria`, `## Design`, the section is cut by a reader built on `_journal_atomic._fence_delim` and `_closes_fence` (_journal_atomic.py:625, :653), the fence rule `bin/journal-read-section.sh` applies in awk (journal-read-section.sh:5-11, :55-62). `_journal_atomic` has no section reader to import (`grep -n '^def ' bin/_journal_atomic.py`: `_splice_section` at :664 replaces a section, it does not return one), so the new reader lives in `_flow_factory_spec.py`, and SG-HASH0b checks it against journal-read-section.sh on a journal whose section holds a fenced line starting with `## `.
  3. A section counts only when its first non-blank line after the heading is `<!-- flow-factory job=<job_key> -->`; otherwise it is written as absent.
  4. In a counted section: the marker line is removed; in the first line after the marker that matches `^_Captured by (.*) on [0-9]{4}-[0-9]{2}-[0-9]{2}\.`, only the date token is replaced by the fixed text `<date>` and the rest of that line is kept; every other line is kept, including any later line of the same shape; CR LF becomes LF; trailing spaces and tabs are removed from each line; trailing blank lines are removed.
  5. The text is, per heading, `<heading>\n` followed by the normalised body and `\n`, or `<heading>\n<absent>\n` for an absent section, joined with no separator.
  6. When `_flow_dirs(fdir)` gives no journal dir (the journal is outside the main checkout, _flow_factory_git.py:339-341), there is nothing to hash: the spec stage fails `journal_dir_outside_checkout` (D-13), and references/flow-factory.md states that the factory needs the journal inside the repository.
  7. The spec stage fails with `spec_too_long` (D-13) when the spec-approval notice for this text, rendered by `fspec.notice_body` (D-19), plus a marker line of 200 characters, is longer than the outbox's `POST_LIMIT` of 60,000 characters (_flow_factory_github.py:111). So the outbox's silent cut (`_cap`, _flow_factory_github.py:303-319) never reaches a notice, and an approver never approves text they could not see. The limit is on the rendered notice, not on the text's bytes, because the outbox's cleaning adds characters (a backslash per backtick, code spans around mentions).
  Reason: it changes when any of the three build-relevant sections changes in content, including text written on a line that starts like a capture line, and does not change when other journal content changes (front-matter artifacts are appended by every stage), when a rewrite of the same content gets a new capture date, or when only whitespace at line ends changes. The goal file is not in it: the goal is build output, and goal_freeze covers it (D-12). Approval names at least the first 12 hex digits (person.py:106 `HEX`).
- **D-08 `## Design` is written by every spec stage, and build runs no risk check.** The spec stage writes all three sections with the job marker on every spec run, first or redraft (the marker decides what build may reuse, not what spec keeps). The spec prompt runs the design step every time, whatever the risk, and writes a marked `## Design` with at least one line of body (short for a small change). The launcher's spec check (D-13) requires that section (`spec_marker_missing section=## Design`, or `design_empty` when it has no body line) and runs the risk check itself only for the approval decision (D-17). So the worker and the engine never have to agree on a risk result: a worker check in the clone and the engine's check in the main checkout at the base ref could differ, and a rule that made the design depend on the worker's result would fail every attempt when they did. In factory mode start.md at build does not run `RISK_CHECK_BLOCK` and does not run the design step: the marked `## Design` is the design, and the build post-check fails a build whose `## Design` lacks this job's marker. No new job.env key is needed. Reason: a build that ran its own risk check on the Explore agent's file list (start.md:232-246) could print high where the spec stage printed normal and then fail on a stop no person can fix; and without this, every RISK=high build would rewrite `## Design`, change spec_hash and take row 20b. Cost: one design step per spec stage, inside the spec stage's budget.
- **D-09 spec.maxRounds and the new settings keys.** `flow.factory.spec.maxRounds` (integer, default 3, values below 1 or not an integer read as 3), `flow.factory.specApproval` (`high` or `all`, default `high`, any other value reads as `high`) and `flow.factory.resolve.nonTrivial` (`park` or `soft`, default `park`) go into settings.json, schema.json and references/gate-configuration.md, read with `jobs.setting` (user and plugin only, like every factory key). `spec_rounds_exhausted` is `spec_round >= maxRounds`, written as the `_max_intake_rounds`/`_intake_rounds_exhausted` pair is (_flow_factory_table.py:179-187); transitions.json:57's meaning "spec_round has reached 3" becomes "spec_round has reached flow.factory.spec.maxRounds (default 3)" in both table copies. Source: design settings_keys (line 17).
- **D-10 out/pr.md format.** UTF-8, LF line ends, at most 65,536 bytes:
  - line 1: `<!-- factory-pr job=<job key> -->` (not `flow-factory`, because the block that writes it is a fence, D-27);
  - line 2: `# <title>`, the title 1-256 characters with no control character;
  - line 3: empty;
  - lines 4 onward: the PR body, at least one non-blank line; it holds `Closes #<N>` and, when soft questions were answered by recommendation, the `## Decisions taken on a recommendation` section pr.md step 8 builds (pr.md:666; templates/pr-body.md:48-50).
  The engine checks this shape as an open_pr post-stage output (D-13) with one reader, `fspec.read_pr_md(path)`, which 1e's PR create/edit will call. Inferred; the design names the file and no format (map-commands (c)).
- **D-11 out/files.txt format.** UTF-8, LF, at most 2,000 lines and 256 KiB; each line one repository-relative path: not empty, no NUL, not absolute, no `..` component, no leading `./`, no trailing `/`; duplicates allowed and ignored. An empty file is valid (risk check then counts no file). Read with `jobs.read_worker_file` (the bounded no-follow reader 1c built). Inferred.
- **D-12 goal_freeze placement.** After a build stage's verdict commit (D-28: the engine's commit that moves the goal to `achieved`, made after the finalize commit), the engine records `goal_freeze = {"sha256": <the build result's verdict.goal_sha256>, "commit": <the build result's verdict.commit>}` (D-28). The sha256 is the one the launcher computed from the goal file it wrote under J and checked against the verdict commit's blob before the branch moved (D-28 (f)(4a)); it is never read again from the clone's object store, which the worker can write, so the frozen value is the achieved goal the engine committed. The handler also removes `J/verdict/pending.json` when that file's `commit` equals the commit it freezes (D-28, *A verdict commit whose result was lost*). Rows 20, 20b and 20c run later, in `next`, so the clone's HEAD at that time could hold a commit a process left behind by the worker added after the launcher finished; freezing from `verdict.commit` keeps such a commit out of the freeze, and 1e's protected check then sees its goal change (design gate_and_commit_binding items 3 and 6). A build result with no `verdict.commit` (only the probe scratch directive, which skips the verdict step, D-13) records no goal_freeze. It is recorded by row 20's effect "record goal_freeze", and, so the approval path does not lose it, by a new effect string on rows 20b and 20c (D-34), "from build: record goal_freeze", added to both table copies (references/factory-transitions.json and docs/flow-factory/transitions.json). The gate check that reads it is 1e (design gate_and_commit_binding item 6). Reason: the table defers it to 1d (_flow_factory_table.py:617) and stages item 5 lists it under build; a build that ends in row 20b would otherwise reach open_pr after approval with no freeze. On row 20c the freeze also makes the build that follows the approval a later build of the job, so D-13's later-build rule applies to it (D-34).
- **D-13 Where the post-stage checks run.** In the launcher, as `Launcher.stage_checks(outcome, event)`, called in `finish` after `question_rules` and only when the event is still `stage_succeeded`, under the job lock, wrapped as `question_rules` is (_flow_factory_launch.py:1570-1575): any exception (`GitFailed`, `GitTimedOut`, `CloneConfigChanged`, an OSError) fails the stage with detail `stage_checks_failed <type>`, never passes it. Every git call runs through `_must` (the goal blob read of step (5), whose bytes are kept, through `fgit.git_bytes`) with `git_env`, which sets `GIT_NO_REPLACE_OBJECTS=1` (D-32). In order: (0) the branch check: `git symbolic-ref -q HEAD` must print `refs/heads/<job.branch>`, else `branch_moved <HEAD as git names it, or detached>` (prepare checks the branch at _flow_factory_prepare.py:402 and :650; nothing checked it after a stage; a worker that leaves the clone on another branch or detached would otherwise have the finalize commit, spec_hash and goal_freeze recorded from a commit that is not on the job branch); (1) the committed-paths check (D-14); (2) the index-flag check (D-14); (3) the finalize commit (D-15); (4) the clean-tree check over the allowed list (AC8) and the ignored config-loading check (D-14); (5) the stage's required outputs: spec: the three sections with the job marker as D-07 reads them, `## Factory criteria` with one or more `- [ ]` lines, a marked `## Design` with a body line (D-08), a notice that fits the outbox (D-07 step 7, `spec_too_long`), a valid out/files.txt, a journal dir inside the main checkout (D-07 step 6), and the risk check of D-17, which fails the stage with `risk_check_failed exit=<n>` when the script exits non-zero (n its exit status) and `risk_check_failed no_risk_line` when it exits 0 with no `RISK=` line (no `J/spec/risk.json` is written then; `RISK=unknown` from the script's own `unavailable` path, bin/flow-risk-check.sh:70-73, is a result, not a failure); open_pr: a valid out/pr.md (D-10) and spec_hash at HEAD equal to `job.spec_hash` (`spec_changed_in_open_pr`: the PR text stage has no reason to change the spec, so the change is refused rather than taken to gate; when `job.spec_hash` is null the stage fails `spec_hash_unrecorded`, because no spec was ever recorded for the job and nothing can be compared); build: a change since the stage began: after the finalize commit, `git diff --name-only -z <J/stage-start-head>..HEAD` names one or more paths outside the finalize paths, else `build_no_commits` (not counted from the merge base with the base: the spec stage's finalize commit is already on the branch, so every build would be ahead of it); for a later build of the same job (`job.goal_freeze` already set by an earlier build's row 20, 20b or 20c) this count is not applied, because a redraft may need no code change; the goal check below carries that case: the goal the earlier build froze is `achieved` (D-12), so a later build that did not write the goal again from the redrafted criteria (D-06) fails `goal_not_active achieved`; the goal `FLOW_FACTORY_GOAL_ID` file at HEAD (blob at most 256 KiB by `git cat-file -s`, else `blob_too_large`; read with `fgit.git_bytes`, so its bytes are exactly the blob's, and kept on the launcher in `self.checked` with the commit it was read at, for D-28 (a) and (f)(1); parsed with `yaml.safe_load` as the question store is, questions.py:1109) with `lifecycle.status: active` (else `goal_not_active <status>`: a worker never moves the goal, the engine's verdict step does, D-28) and `scope.branch` equal to the job branch, all three sections still carrying the job marker, and the two evidence files of D-28, `out/verdict-bundle.md` and `out/verdict-holdout.md`, valid; then step (6), the verdict step of D-28, runs for a build only, after steps (0)-(5) and before the result is written; review: `out/review-body.md` (`review_body_missing`, `review_body_invalid`); rework: `out/resolution.md` (`resolution_missing`, `resolution_invalid`) and `out/replies.jsonl` when present (`replies_invalid line=<n>`: each line one JSON object `{"comment_id": <positive integer>, "body_file": "replies/<name>"}`, a path relative to out/ with D-11's path rules and exactly one folder level, `replies/`; the body file must be a regular file read with `jobs.read_worker_file` (no link), UTF-8, at most 65,536 bytes, with one or more non-blank lines; at most 1,000 lines and 256 KiB for replies.jsonl itself); review-body.md and resolution.md are UTF-8, at most 65,536 bytes, with at least one non-blank line; resolve: no out/ file (a resolve that stops early leaves its merge unfinished, and step (4) counts the unmerged paths as changes against HEAD). For build, review, rework and resolve, on a job that needs spec approval (`spec_risk.effective` high, `specApproval: all`, or `spec_approval` set: the condition of `spec_change_needs_approval`, D-18) whose D-07 hash at HEAD differs from `job.spec_hash`, step (5) also renders the notice for the text at HEAD (for a build, both with and without D-19's judged-criteria line, because which of rows 20b and 20c applies is decided after the stage, by `next`'s fact `build_criteria_changed`, D-34) and fails `spec_too_long` or `notice_unstable` as the spec check does (D-07 step 7), because row 20b or 20c posts that notice (D-19, D-34) and a notice that cannot be posted whole must not reach it. In 1d a fresh launch resets a merge in progress before the worker starts (`_fresh_tree` snapshots a dirty tree and runs `reset --hard HEAD` and `clean -fd`, _flow_factory_launch.py:923-926, :1011; _flow_factory_git.py:542-546), so 1d's tests start the merge inside the stage; 1g's engine, which starts the base merge itself, must keep that merge across the launch. A stage whose command stopped on `factory context invalid; stopping` writes none of its required outputs, so it fails here rather than counting as a success; no stream text is matched for this, because a worker in this repository reads files that hold that line. A required out/ file counts only when this attempt wrote it: the launcher removes each stage's out/ files (spec: `files.txt`; build: `verdict-bundle.md`, `verdict-holdout.md`; open_pr: `pr.md`; review: `review-body.md`, `resolution-marker.md`; rework: `resolution.md`, `replies.jsonl` and the folder `replies/` with every entry in it) at every launch before the worker starts, fresh or resume. The worker can write the io folder (it is in allowWrite, bin/_flow_factory.py:6892-6894) and could put a link where `out` is, so that a removal would act in the folder the link points to; the launcher therefore first runs `jobs.real_dir_or_refuse(<io_dir>/out, io_dir)` (bin/_flow_factory_jobs.py:308-329) when `out` exists and refuses the launch with a raised Refused, as `io_dir_missing` is (_flow_factory_launch.py:880), when it is a link or not a folder: `real_dir_or_refuse` raises `worker_file_refused path=<p> reason=<why>` (bin/_flow_factory_jobs.py:304-329), and the launcher catches it and raises `FACTORY_REFUSED=out_dir_refused directive=<did> path=<io_dir>/out reason=<why>` with the reason it named (`link`, `not_folder`, `missing` or `unreadable (...)`), so the event's reason is `out_dir_refused` (the dispatcher prints a raised Refused as `FACTORY_REFUSED=<text>`, exit 5, bin/_flow_factory.py:10832-10834, and `cmd_launch` records a `launch_not_started` event with reason `out_dir_refused`, _flow_factory_launch.py:778-781); it unlinks each named entry, never following it, and removes `replies/` only when lstat shows a real folder (a link there is unlinked). A resume does not mean the earlier output is good: rows 39 and 39l resume a failed or interrupted attempt (`RESUME_ROWS`, _flow_factory_next.py:123, `start_mode` :3130-3140), and row 44 resumes after any park into needs_human, including row 43a's park of a failed last attempt (factory-transitions.json rows 43a, 44). When the launcher removed one or more files for a resume, `resume.prompt.md` gains a line, filled like `{snapshot_line}` (_flow_factory_launch.py:652-675) and dropped when empty: "The stage's output files in out/ (<names>) were removed; write them again before you stop." The spec check also writes the engine's copy `J/spec/files.txt` and its risk result `J/spec/risk.json` (`{"check": "high|normal|unknown", "intake": ...}`), which D-17 reads. The probe scratch directive skips steps (5) and (6) and keeps steps (0)-(4): the rule applies only when job.json has `probe_scratch: true` and the directive id is `SCRATCH_DIRECTIVE`. The id alone is not enough: `SCRATCH_KEY` is `issue-1-j1` and `SCRATCH_DIRECTIVE` is `issue-1-j1-build-1` (bin/_flow_factory.py:9247-9249), which are also the key and the first build directive id `next` gives a real job for issue 1 (`f"{self.key}-{stage}-{k}"`, _flow_factory_next.py:3150-3155). `probe_scratch` is a new nullable job field that only the probe's scratch job sets (bin/_flow_factory.py:9378-9385, which sets none today) and that no worker can write (job.json is in J, outside the sandbox's allowWrite). The scratch job is used by P9 and P14, whose worker only stores a question and awaits; P14's `real_await` part needs `stage_succeeded` (bin/_flow_factory.py:9711-9716) and that worker makes no build. A failed check returns `("error", "stage_failed", "<check> <detail>")`, so rows 39d (tree dirty) or 39 and 43a apply unchanged. Reason: `question_rules` already turns a success into `stage_failed` there (_flow_factory_launch.py:1462-1509), and the event meaning lists exactly these checks (factory-transitions.json:147).
- **D-14 AC8 "tracked files" and committed paths.** One function, `fgit.dirty_paths(fdir, clone, copy_dir, n, goal_id, stage)`, lists what a stage left, and every reader of "is the tree dirty" uses it: finalize, the clean-tree check, and `tree_dirty` with its three callers (the row 39/39d fact at _flow_factory_next.py:1379, which passes the job's state as the stage; `_fresh_tree` at _flow_factory_launch.py:1000, which passes the directive's stage; prepare at _flow_factory_prepare.py:396, which passes `prepare`). So a stage that fails the clean-tree check also makes the fact true, and row 39d (snapshot, reset, fresh relaunch) applies, not row 39 (resume on the same tree). The tree is compared with HEAD through an index the engine builds, never through the clone's `.git/index`, which the worker can write (only `.git/config`, `.git/config.worktree`, `.git/hooks` and `.git/info` are denied, bin/_flow_factory.py:6782-6783): `GIT_INDEX_FILE=<a temporary file under the factory's git folder> git read-tree HEAD`, then `git -c core.untrackedCache=false status --porcelain=v1 -z --untracked-files=all` with that variable set, as `snapshot` already does with a temporary index (_flow_factory_git.py:518-539). A fresh index holds no stat data, no flags and no untracked cache, so git compares every tracked file by content, and an index entry the worker forged (new stat data with HEAD's object id) or an untracked cache hides nothing that git's content comparison sees. That comparison still applies the attributes in the working tree's `.gitattributes` files, which the worker can write: with `ident`, text a worker writes between `$Id:` and `$` on a line that holds `$Id$` at HEAD is not seen (git's gitattributes documentation; not run here). The hidden text is never committed by the engine (finalize commits only allowed paths) and a worker commit of it is seen by the committed-paths check and 1e's gate diff, so it can only reach later stages of the same job; this is a design residual (W1-1). To that list it adds the staged paths of the clone's own index, `git diff --cached --name-status -z HEAD`, which compares object ids and no stat data, so a change staged but not in the working tree is counted too. (How git uses stat data and the untracked cache is from git's documentation of the index format and `core.untrackedCache`, not run in this step; SG-DIRTY8 and SG-DIRTY9 are the check.) Every path counts: tracked changes, staged changes, deletions, unmerged paths and untracked files; a rename or copy record (`R`/`C`, two paths in one `-z` record) counts both paths. Ignored files are not counted (the prepare ignore rules cover lock files and auto-log), with one exception: the stage fails with `config_path_written <paths>` when an ignored file is in the config-loading set, because `.claude/settings.local.json` is often ignored, a nested folder can ignore itself, sandboxed Bash can write these paths (they are Edit-tool denies only, :6880-6882), the reset before a fresh launch keeps ignored files (`reset_and_clean`, _flow_factory_git.py:542-546), and the next stage loads them (`--setting-sources project,local`, _flow_factory_launch.py:419). The rule is 1c's, not a new one: prepare's bootstrap commands (for example `npm ci`) may leave ignored config-loading files such as `node_modules/<pkg>/CLAUDE.md`, and prepare lists each with its sha256 in `J/bootstrap-config-loading.json` (decisions O8; _flow_factory_prepare.py:32-40, :555-581); a listed file whose sha256 is unchanged does not count, and a listed file that was changed, replaced by a link or removed does. One function, `ignored_config_loading(paths, n, clone, copy_dir, env)`, made from the ignored half of `prelaunch_config_loading` (the `--ignored` status, `config_loading`, `_bootstrap_list` and the listed-entries loop, _flow_factory_launch.py:490-518, :614-631), is called by both the post-stage step (4) and `prelaunch_config_loading`, so the two cannot drift. At launch, 1c's `prelaunch_config_loading` already runs for fresh and resume launches (`_sandbox_checks`, _flow_factory_launch.py:845-863, called at :914) and refuses `FACTORY_REFUSED=worker_config_loading ... path=<p>`, which next already pauses on (`BOUNDED_REFUSALS`, _flow_factory_next.py:1212-1213); so a config-loading file written after the stage ended, by a process the worker started outside its process group (for example with `setsid`) after `watch` saw the group end (_flow_factory_launch.py:1411-1454), is refused at the next launch under that name, and 1d adds no second launch check. Whether the sandbox allows `setsid` was not checked, and the rest of that case is a design residual. Two engine actions that 1c wrote still read the clone's own `.git/index`, which the worker can forge, and 1d moves both to engine-built state: `prelaunch_config_loading` runs its `git diff --name-status <merge-base> --` and its status with `GIT_INDEX_FILE` set to an index made by `read-tree HEAD` and `-c core.untrackedCache=false`, as `dirty_paths` does (a stat-clean forged entry otherwise makes that diff take the entry's object id as the file's content, _flow_factory_launch.py:597-598, :615); and `reset_and_clean` (_flow_factory_git.py:542-546) runs `git read-tree HEAD` on the clone's index before `reset --hard HEAD`, so the reset finds no stat data and no skip-worktree flag and rewrites every tracked file that differs (git's `reset --hard` leaves a file whose index entry matches HEAD and whose stat data matches the entry; from git's documentation and `unpack-trees.c`, not run here; SG-DIRTY8's reset half and SG-DIRTY10 are the check). The index-flag check runs `git ls-files -v -z` on the clone's own index first and fails the stage with `index_flags <paths>` when an entry carries `S` (skip-worktree) or a lower-case tag (assume-unchanged); with the engine-built index those entries are compared anyway, but the flag names the cause. The allowed list depends on the stage: spec may leave only `<journal dir>/issue-N.md` (the goal is build output, D-07, and a spec worker has no reason to write it; a spec redraft after row 20b or 20c finds the build's goal `achieved`, because both follow only a successful build, and the goal hooks write only an `active` goal: flow-goal-evaluator.sh:331-332 records with `--from-status active`); every other stage may leave that path and `<runtime dir>/goals/<goal id>.goal.yaml`; the verdict step's re-check (D-28 (e)) passes the stage `verdict`, which allows no path. `_excludes` (_flow_factory_git.py:366-383) takes the stage for this, and references/flow-factory.md lists the paths per stage; paths are compared whole, never by prefix. When a dirty path's file name is `issue-<N>.md` and it is not the engine's journal path, the `tree_dirty` detail adds `expected_journal=<the engine's journal path>` (D-33). For the spec, open_pr and build stages the launcher records a baseline in `J/stage-start-head` (`{"stage": <s>, "head": <sha>}`). After a spec or open_pr stage, `git diff --name-status -z <head>..HEAD` must name only that stage's allowed paths (both paths of R/C entries), else `stage_failed` with `stage_committed <paths>`; after a first build stage of the job the same diff must name a path outside the finalize paths (D-13, `build_no_commits`); a later build is not counted, and its goal check carries the case (D-13). The baseline is written only at a launch whose directive `cause_row` is `first` (a stage entry: `next` sets it from `job.relaunch`, which it clears once the directive is made, _flow_factory_next.py:3148-3149, :3181) or `52e` (the branch moved to a foreign head, so the commits since the old baseline are the person's, not the stage's; in 1d nothing makes such a directive, because the branch move is 1g's), or when the file is missing or names another stage; a relaunch (rows 39, 39l, 39d, 39ld, 44, 44r, whose `cause_row` is the row id) keeps it. Otherwise row 39d's `reset --hard HEAD` (_flow_factory_git.py:542-546), which keeps commits, would let the next attempt take a baseline that already holds a code commit made by the failed attempt. Reason: the design's rule is "any other dirty path" (stages "Finalize commit"); a spec worker has Bash and could commit a code file and leave a clean tree; the `tree_dirty` fact that row 39d reads already counts untracked files (:386-391).
- **D-15 The finalize commit.** When the only dirty paths are in the allowed list, the engine runs, with its hardened git in the clone, `git add -- <the dirty allowed paths>` and `git -c core.hooksPath=<an empty folder under J> commit --only -m "chore(flow): record journal and goal for #N" -- <the same paths>` (`--only` commits those paths and nothing else that is staged); no trailer; nothing when nothing is dirty. Identity and signing (this step's own choice: the design's "Finalize commit" paragraph in design.json stages names no author): the commit runs with `GIT_CONFIG_GLOBAL=<jobs.gh_dir(job.io_dir)>/gitconfig`, the file `write_gh_config` writes anew on every launch from `jobs.person_git_config()` (user name, email, signing key, `commit.gpgSign`, `tag.gpgSign`, gpg format and program; _flow_factory_launch.py:353-357, :367-397), and which the worker's sandbox may not write (denyWrite of the gh folder, bin/_flow_factory.py:6893-6894), so the finalize commit has the same author and the same signing as the worker's own commits on that branch. The engine's empty global config (_flow_factory_git.py:144-178) has no identity, and the clone copies none from the main checkout, so without this the commit would take git's guessed identity or fail with "unable to auto-detect email address". `commit.gpgsign=false` is not passed: a person whose config signs gets a signed finalize commit, which `signing_refusal` (_flow_factory_jobs.py:805-818) already requires to work before any launch. A failed commit is `stage_failed` with detail `finalize_failed <git's first error line>`. The commit itself is one function, `commit_only(fdir, clone, copy_dir, paths, gitconfig, empty_hooks, message)`, which `finalize` calls with the dirty allowed paths; SG-ONLY1 calls it directly with the journal path while another path is staged, so the `--only` guarantee is tested without a faulty parser.
- **D-16 Spec stage allowed tools.** The default `flow.factory.worker.stages.spec.allowedTools` becomes `["Bash", "Read", "Write", "Glob", "Grep", "Skill"]` (settings.json:201): Edit, Agent, Task and the Task* tools are removed. `Skill` stays unscoped, and the spec prompt names `specification-capture`. Reason: the design's list (stages item 4) is Read, Grep, Glob, Bash, Write and `Skill(specification-capture)`; whether Claude Code honours a scoped `Skill(<name>)` rule in `--allowedTools` was not checked in this session, and a rule it does not recognise would leave the stage with no Skill tool, failing every spec stage. Writes outside the journal and out/ fail the stage through D-13 and D-14.
- **D-17 Effective risk after the spec stage.** `spec_approval_required` is true when `job.intake.risk == "high"`, or the risk check printed `RISK=high` or `RISK=unknown`, or `specApproval` is `all`. The risk check is `flow-risk-check.sh --files-from <engine copy of out/files.txt> --settings-ref refs/remotes/origin/<base>`, run with cwd the main checkout, once, by the launcher's spec check (D-13), which writes `J/spec/risk.json`; the fact reads that file, and a missing or unreadable file raises FactUnavailable. Residual (into design residual_risks and the #357 scope note): out/files.txt is written by the worker, so until 1e's gate diff-risk check (design gate_and_commit_binding item 7) the approval decision rests on the worker's own list of files. `--settings-ref` is new: it passes `--repo-settings-ref <ref>` to every `cascade-resolve.sh` call the script makes (cascade-resolve.sh:87 already takes it). With it, the script first checks that the ref resolves (`git rev-parse --verify -q "$REF^{commit}"`), and when it does not, or when any cascade call exits 3 (`ref_unresolved`, cascade-resolve.sh:658-669), it takes its existing `unavailable` path (`STATE=unavailable`, `RISK=unknown`, bin/flow-risk-check.sh:70-73), which counts toward approval. Without this, an unresolved ref gives an empty cascade answer, which the script reads as no risk areas and a hotspot threshold of 3 (flow-risk-check.sh:117-122, :137-141), so a job whose files are in `design.riskAreas` would skip approval. The ref goes missing only when the main checkout's `refs/remotes/origin/<base>` is removed after prepare (for example by a `git fetch --prune` after the base branch was renamed). The result is recorded as `spec_risk = {"intake": ..., "check": "high|normal|unknown", "effective": "high|normal"}` by the row 13/14 effect. Reason: design stages item 4 "Engine afterwards" step 3 and fact meaning factory-transitions.json:54; the main checkout's history and local settings are the person's, not the worker's.
- **D-18 The approval facts.** `approval_matches_current` (its meaning in both table copies gains "and that hash is the one whose notice was posted, `job.spec_hash`") is true when three things hold: the event's `spec_hash` argument is a prefix (at least 12 hex digits, lower case) of the spec hash computed at the clone's HEAD by D-07 in the pass's fact step, before any event of the pass is applied; that hash equals `job.spec_hash`, the hash whose notice was posted; and, when `resume_state` is `gate`, the event's `head` equals the clone's HEAD at that step. When the hash at HEAD differs from `job.spec_hash`, row 15s refuses with `spec_hash_old`. The second condition is needed because 12 hex digits are 48 bits: a worker that writes both texts can find two whose hashes share the first 12 hex digits in about 2^24 sha256 runs, and if HEAD moved to the second text while the job was parked, a prefix check at HEAD alone would release text no notice ever showed. This is the table's meaning ("the values the sync of this pass computed from the PR head before it applied any event", factory-transitions.json fact `approval_matches_current`): `event_order` applies `person_approve_spec` (fifth) before `github_change` (tenth), so a fact read from `job.spec_hash` would release the job on an old hash in a pass that also holds a push that changed the spec, before row 52s recomputes it. In 1d nothing but a test, or a process that left the worker's process group (D-14), moves the clone's head while a job is parked; in 1g the sync's head move happens before this fact step, and row 52s then records the new hash and posts a new notice, which the next approval must name. The hash is computed only for a job in `needs_spec_approval` with a `person_approve_spec` event in the pass. `spec_change_needs_approval` is true when the hash at the new HEAD (D-07, after the finalize commit) differs from `job.spec_hash` and approval is required: `spec_risk.effective == "high"`, or `specApproval == "all"`, or `job.spec_approval` is set. Row 15's effect records `spec_approval = {"spec_hash", "channel", "at", "head"?}` from the stored event; rows 15s refuses with `refused_reason spec_hash_old` or `head_not_current`. Both channels are built: the terminal command and a trusted `/flow-factory approve-spec <hash>` comment, which counts only when posted after the newest engine marker (the existing floor, _flow_factory_commands.py:9-22), so a comment posted before the spec-approval notice does not count. Row 19 (`person_reject` from `needs_spec_approval`) is reachable for the first time in 1d; its effects are built already and SP-19 runs it.
- **D-29 The spec-hash rule after every worker stage.** The design applies it after every worker stage (design stages, "Spec-hash rule"). 1d builds it as follows. Spec: rows 13/14 record the hash. Build: rows 20, 20b and 20c (D-34). Open_pr: the D-13 check refuses a spec change (`spec_changed_in_open_pr`). Review, rework and resolve: row 20b applies when approval is required (its `from` list names them, factory-transitions.json:244). In every other case (approval not required, or a row other than 20c that outranks 20b applied) one caller step, `spec_rehash_after_stage`, runs after the row chosen for any `stage_succeeded` of build, review, rework or resolve that is not 20b or 20c. When the hash at HEAD differs from `job.spec_hash`, it always sets `spec_changed_unapproved` true, and then:
  - when approval is required (`spec_risk.effective` high, `specApproval: all`, or `spec_approval` set), it keeps `job.spec_hash` at the approved value, so the next worker stage still sees a changed hash and takes row 20b;
  - otherwise it records the new hash and `spec_commit` (HEAD).
  Row 20's own effect string maps to the same handler, so the rule has one implementation. Rows other than 20c that outrank 20b (53) by the table's lowest-number rule (_flow_factory_table.py:895-903) reach this step on a job that needs approval: 21f (44) and 40 (45) for review, rework and resolve, and the review rows 29 and 29r (50, 51). So a review that both escalates and changes the spec goes to needs_human, and a rework whose writes need a confirm goes to waiting_operator, each with the approved hash kept. Whether a person's exit from needs_human must then pass spec approval is decided by phase 1f, which builds the review rows and the needs_human exits; the table is not changed in 1d, and the #357 scope note says so.
- **D-34 A build that changed the criteria on a job that needs approval builds again (answer U6, q-20261205T033726Z-3516b9).** The verdict step judges a build against the criteria at the `job.spec_commit` the build started from (D-28), so criteria the build itself added or changed are not judged by it. On a job that needs approval, the approval of such a build leads to one more build, judged on the approved criteria. Both table copies (references/factory-transitions.json and docs/flow-factory/transitions.json) gain row 20c: from `build`, event `stage_succeeded`, guard `{"spec_change_needs_approval": true, "build_criteria_changed": true}`, to `needs_spec_approval`, precedence 52, so it outranks 20b (53) by the lowest-number rule (`winners`, _flow_factory_table.py:893-902); it records `{"resume_state": {"build": "build"}}` and has the effects "from build: record goal_freeze", "record the new spec_hash", "record spec_commit with the new spec_hash", "post the spec-approval notice" and "fresh attempts". Row 20b keeps `resume_state` open_pr for a build, and now applies to a build only when the criteria item texts are unchanged (a `## Specification` or `## Design` change, or a ticked box). Row 20b cannot carry the new target itself: its `resume_state` is computed through `rules.records_as_if` as the state the winning row would enter with `spec_change_needs_approval` false, which for a build is always row 20's open_pr (_flow_factory_table.py:1224-1232, :1264-1281). Row 15's `resume_from` gains "20c"; its `resume` list already holds build (references/factory-transitions.json:285), so the checker's resume rule (the recorded values equal the resume list) still holds, and row 15's effect "set build_started when resume_state is build" applies. The new fact `build_criteria_changed` (meaning: "The marked `## Factory criteria` item texts, without their boxes, at the clone's HEAD differ from those at the commit the build's verdict judged (the result's `verdict.criteria_commit`).", `defined_in: ["build"]`) is a 1d caller fact in `_BUILT_BY_CALLER_1D`. next computes it in the pass's fact step, at the same HEAD whose D-07 hash `spec_change_needs_approval` reads and rows 20, 20b and 20c record, with the one item comparison the launcher uses for `verdict.criteria_changed` (`fspec.criteria_items`, item texts without their boxes): false when the result of the pass's build `stage_succeeded` has no `verdict` object (only the probe scratch directive, D-13); FactUnavailable when `verdict.criteria_commit` is null or the journal at either commit cannot be read by the D-07 reader. The launcher's `verdict.criteria_changed` stays in the result as a record of what it saw at the judged head. Reason: the hash the rows record is taken at HEAD when the pass runs, which can hold a commit a process left behind by the worker added after the launcher finished (D-12, D-14); with the fact read from the result, such a commit that adds a criterion would take row 20b, whose approval goes to open_pr with that criterion never judged.
  - The notice row 20c posts holds D-19's judged-criteria line, which names `verdict.criteria_commit` and says that after approval a new build runs and is judged against the approved criteria.
  - "fresh attempts" sets `attempt` to 0 on the park, and the park and the resume into the recorded stage keep it (_flow_factory_table.py:1284-1292, :1159-1160), so the new build gets the full retry count, not what is left of the first build's. It does not get a new money budget: it runs within what is left of the build-stage budget, because `stage_usd.build` keeps the first build's worker and verdict charges (`_claim_worker`, _flow_factory_launch.py:891-904; `launch_limit`, bin/_flow_factory_jobs.py:1145-1153). When nothing is left, `next` prints `PAUSED stage_budget_exhausted job=<key> stage=build next: raise flow.factory.worker.stages.build.maxBudgetUsd or cancel the job` (`worker_budget_paused`, bin/_flow_factory_jobs.py:1214-1228) and launches nothing, and the person raises the budget or cancels. references/flow-factory.md's verdict section says so; the notice does not.
  - goal_freeze is recorded from the first build's `verdict.commit` (D-12), so the new build is a later build of the job: D-13 does not apply the `build_no_commits` count to it (the work may need no code change), and its goal check requires a goal written again as `active` (D-06 removes the achieved goal and writes it from the current marked criteria).
  - Entering build through row 15 sets no `relaunch`, so the new build's directive has `cause_row` `first` (_flow_factory_next.py:3148-3149) and `start_mode` fresh, because `first` is not in `RESUME_ROWS` (_flow_factory_next.py:123, :3130-3140): the worker runs `/flow:start`, not `resume.prompt.md`, so D-06 writes the goal again; and the launcher writes a new `J/stage-start-head`, removes the out/ build files and removes `J/in-copies/verdict-feedback.md` (D-13, D-28).
  - `verdict.criteria_changed` and `build_criteria_changed` compare item texts without their boxes (`fspec.criteria_items`, D-28), so a build that only ticks `- [ ]` to `- [x]` does not reach row 20c. The tick still changes the D-07 hash, so on a job that needs approval it parks at row 20b and resumes into open_pr after the approval, as before; on a job that needs none, it does not set `criteria_unjudged`.
  - The new build's verdict step reads its criteria at `job.spec_commit`, which row 20c moved to the commit whose text the person approved (D-19, D-28). When that build does not change the criteria, the hash at HEAD equals `job.spec_hash` and row 20 takes the job to open_pr with goal_freeze from the new verdict commit. When it changes them again, row 20c applies again; every further build needs a person's approval first, so the loop cannot run on its own.
  On a job that needs no approval the change is disclosed only. Row 20 still records the new hash with `spec_changed_unapproved` (D-29). The new effect "from build: record criteria_unjudged", on row 20 only, sets the new nullable job field `criteria_unjudged` to the result's `verdict.criteria_commit` when `build_criteria_changed` is true and the field is null, and leaves the field as it is in every other case. No later build clears it: row 20 records the changed text's hash and `spec_commit` (D-29), so a later build of the job reads its criteria at that commit (D-28 *The criteria*) and is judged on criteria an earlier build wrote. A second change does not overwrite it either, because the later build's `verdict.criteria_commit` is itself worker-written text; the field keeps the last commit whose criteria the spec stage wrote. Phase 1g's ready summary lists it beside `spec_changed_unapproved`; in 1d the job.json field is what shows it (plan section 1.3). Its handler is a caller handler that adds the field to the transition event's `fields`, so `flow-factory.sh rebuild` keeps it (_flow_factory_table.py:1241-1244). These jobs get no new build: no person approves there, and a build that changed the criteria again would repeat with no one to stop it. Review, rework and resolve keep row 20b as before: they run no verdict step in 1d, so their results carry no `verdict.criteria_changed`.
- **D-19 The spec-approval notice.** New template `templates/factory/spec-approval.comment.md`, posted through the existing outbox (the `notice` caller handler pattern, _flow_factory_next.py:1857) by rows 14, 20b, 20c (D-34) and 52s. Row 20b's effects at 8b8d34e8 post no notice and record only the hash (references/factory-transitions.json row 20b), so both table copies gain "record spec_commit with the new spec_hash" and "post the spec-approval notice" on that row; without them a build that changes an approved spec would park with a hash no notice shows, and the terminal ask text would name the spec stage's commit. Every handler that records a spec_hash (rows 13, 14, 20, 20b, 20c, 52s and `spec_rehash_after_stage`, D-29) records `spec_commit`, the commit the hash was computed at, with it, so `spec_commit` always names the text `spec_hash` is of; the verdict step reads its criteria there (D-28). The template holds no marker line: the outbox adds `<!-- FLOW_FACTORY job=<key> event=<id> -->` as line 1 when it posts (_flow_factory_github.py:38, :167), so the posted body has exactly one marker. The body is built by one function, `fspec.notice_body(job, text, spec_hash, k)` in `_flow_factory_spec.py`, which the spec check (D-07 step 7) and the notice effect both call. It holds the full spec_hash and the D-07 text (the three normalised sections) inside a Markdown code fence, so an approver on GitHub sees every line they approve (nothing is pushed before open_pr, so the spec commit is only in the local clone). The outbox treats every body as model text unless it is an `EngineText`, and the rule that a model value placed in an `EngineText` is escaped first (`escape_ticks`, _flow_factory_github.py:177-205) is the user's choice of 2026-11-23, so the notice keeps it; the user confirmed this for the notice (answer U4, q-20261204T235306Z-fb0524: keep the escape rule, and the notice shows the escaped text in a code block). `notice_body` builds the notice in three steps. (1) It escapes the D-07 text with `escape_ticks` (_flow_factory_github.py:177-205) and nothing else, puts it between two fence lines of backticks one longer than the longest backtick run in the escaped text and at least three, and fills the template around it, as one `EngineText`. (2) It runs `clean_post` once over that whole text with no length cap (`limit=sys.maxsize`): every `<!--` becomes `< !--`, a line starting with `/flow-factory` and every `@mention` go into code spans (_flow_factory_github.py:322-345). Cleaning the whole notice, not the spec text alone, matters: `_mentions` picks the mention fence from the backtick runs of the text it is given (:228-277), so a spec with a mention and no backtick cleaned alone gets one-backtick mention fences, and the outbox's second pass over the whole notice, where the template's own one-backtick code spans share that length, finds no mention fence and wraps every mention again (6 to 8 more characters each), so a notice that passed the length check could be cut by `_cap`. (3) It requires `clean_post(result, sys.maxsize) == result`; when that fails the spec stage fails `notice_unstable` and the notice effect fails the decision. So the outbox's own `clean_post` (:481) leaves the notice unchanged, the length check measures the text that is posted, and the template's own lines need no special form. GitHub shows the block literally, so an HTML comment, a closed `<details>` block or a `<<<END_UNTRUSTED_...>>>` line in the spec is visible and cannot end the block. The approver therefore sees the spec with those marks; the hash is of the unescaped D-07 text, and the notice says so in one line and names where the unescaped text is: the spec file path (`<journal dir>/issue-N.md`) at spec_commit. A code fence, not the engine's untrusted fence: `_flow_factory_text._fence` only adds `<<<UNTRUSTED_...>>>` lines (_flow_factory_text.py:198-201), so GitHub would render the spec as Markdown, and `_quote` rewrites runs of three or more `<` or `>` (:57-58, :185-187). The notice is never cut: the spec check fails a spec whose notice would not fit (D-07 step 7), and the notice effect checks the same length before it records the item and fails the decision rather than let `_cap` cut it. When row 20c posts the notice (a build whose criteria items changed, the fact `build_criteria_changed`, on a job that needs approval, D-34), the body also holds one fixed line: "The build was judged against the criteria at <first 12 hex of verdict.criteria_commit>. It changed the criteria, so after approval the job builds again and that build is judged against the approved criteria." `notice_body` takes that commit as an optional argument, and the `spec_notice` handler passes it only on row 20c, read from the build's result, not from `job.spec_commit`, which the same row moves. The line holds no backtick, `@`, `<!--` or line-leading `/`, so cleaning leaves it as it is and it does not change which backtick run `_mentions` picks; the build's step (5) still checks the body both with it and without it (D-13). The body also holds the question id `SPEC-<spec_round + 1>` with its one option `redraft`; the two approve commands (`/flow-factory approve-spec <first 12 hex>` and `flow-factory.sh approve-spec <job> --spec-hash <hash>`); and how to ask for a redraft (`/flow-factory answer SPEC-<k> ...` with the change request) and to show the job in the terminal (`/flow-factory spec`, the executor item). A `/flow-factory` line inside the fenced text cannot act: commands are read from line 1 of a comment only (_flow_factory_text.py:48, `command_of`), and a marker line is matched whole on a line by `MARKER.fullmatch` (:82). tier-factory.sh's approve-spec ask text (lib/tier-factory.sh:887-890, which reads no job.json today) prints the job's spec file and the first 12 hex of spec_commit in place of "none recorded", read with the read-only `flow-factory.sh status --json --issue <n>` (D-21; the hook already calls `status --intent` that way for confirm, :1292), whose output gains `spec_file` and `spec_commit`; when the call fails it keeps "none recorded".
- **D-20 context --mode costs nothing in off mode.** A fence's mode call (through `flow-worker-mode.sh`, which execs the wrapper) outside a worker is answered by the wrapper's shell fast path with no Python and no record (bin/flow-factory.sh:104-108); the fence does not print it.
- **D-21 The off-mode live-job guard (D3).** In start.md (before its first write), and in review.md and address.md when they run on a PR, only when `cascade-resolve.sh --no-repo-settings --default false '.flow.factory.enabled' 2>/dev/null` prints exactly `true` and the mode is `off`: run the new fixed-argument helper `bin/flow-live-job.sh <N>` (N the issue, or the PR's linked issue). The helper execs `flow-factory.sh status --json --issue N` as a subprocess and prints one line: nothing when the issue has no job or its job is terminal; `factory job <key> is in <state>; cancel it or act through the factory` (the fence then stops) for a live job; `factory: unavailable (<reason>)` (the command goes on) when status is refused or fails. The fence text never names `flow-factory.sh`: tier-gate rule 1 denies, in a worker, any command whose text names it unless the whole command is one of the two worker forms (hooks/scripts/lib/tier-factory.sh:73-80, :1692-1701), and without jq it denies such a command for a person too (:168-177). With the setting false, unset or unreadable, nothing runs and nothing is printed; with it true and no live job, nothing is printed either. `status` gains `--issue N` (person.py:1186-1196), which limits the listing to that issue's job. The wrapper never runs an interpreter named by a probe record found from inside a job clone: prepare's `_new_clone` (_flow_factory_prepare.py:341-384) sets `flow.factoryClone=issue-<N>` in the clone's `.git/config` before the config copy is taken (the worker cannot write `.git/config`, bin/_flow_factory.py:6783, :6884-6886, and the engine compares it with its copy), and `ff_cwd_lookup` (flow-factory.sh:145-158) refuses with `FACTORY_REFUSED=job_clone` when the repository it found carries that key, or when any repository that encloses it does: after the found repository, the lookup checks each enclosing repository, from the folder above the found top up to `/` (`git -C <folder> rev-parse --show-toplevel`, repeated), because a worker can `git init` a nested repository inside its clone, plant a record there and hide the folder with a committed `.gitignore` line, and `nested_repositories` (_flow_factory_git.py:466-478) sees only untracked, not ignored, nested repositories; in its soft form (await, and `context --mode`) it returns 1 with F empty, so those fall back to `FLOW_FACTORY_MAIN`'s factory; the Python `_flow_factory_caller._cwd_factory_dir` (:248-262), which `await_paths` uses, returns None for such a repository, with the same enclosing-repository check. Only `_new_clone` writes the key. A clone that `_reuse_clone` (_flow_factory_prepare.py:390-411) takes over and that was made before 1d has no key, so this protection does not hold in it; such clones exist only on development machines, because the factory is not released until epic #352 is done, and references/flow-factory.md tells a developer to delete a job clone made before 1d. Without this, a person who runs `/flow:start`, `/flow:review` or `/flow:address` inside a job clone with the factory enabled would have `flow-live-job.sh` run, outside any sandbox, an interpreter named by a `<clone>/.flow/factory/probes.json` the worker planted (a `.gitignore` of `*` in that folder hides it from D-14, and `ff_vetted` refuses only interpreters inside the main checkout, which from the clone is the clone itself, flow-factory.sh:357-361). With the key, `flow-live-job.sh` prints `factory: unavailable (job_clone)` there and the command goes on.
- **D-22 Worker commit attribution (D5).** `launch_settings` (_flow_factory_launch.py:457-486) adds `"attribution": {"commit": "", "pr": ""}` to the dict the builder returns, after `ff.worker_sandbox_settings` returns. It is not added inside `worker_sandbox_settings`, so `worker_settings_fingerprint` (_flow_factory.py:6912-6920) does not change and no worker launch is refused `worker_settings_changed` until a paid P16 re-run (_flow_factory_jobs.py:955-975). The value comes from one constant `ff.WORKER_ATTRIBUTION`, which P1's runs also pass in a `--settings` file, so the P1 trailer part checks the same setting a launch uses.
- **D-23 Stage prompt templates and placeholders.** 1d ships `templates/factory/spec.prompt.md`, `build.prompt.md` (`/flow:start {issue}`), `open_pr.prompt.md` (`/flow:pr`), `review.prompt.md` (`/flow:review {pr}`), `rework.prompt.md` (`/flow:address {pr}`) and `resolve.prompt.md` (`/flow:resolve`). `render_prompt` fills `{issue}` and `{job_key}` from job.json and `{pr}` from `job.pr` on a fresh launch, by exact replacement of those three strings only; a template that needs `{pr}` while `job.pr` is not a positive integer refuses the launch with `FACTORY_REFUSED=prompt_unfilled stage=<s> placeholder=pr` (exit 5, `not_started_reason prompt_unfilled`, a new enum value). The check runs in `_claim_worker` beside `prompt_missing` (_flow_factory_launch.py:871-874), before the directive is claimed, because `render_prompt` itself runs later in `run_worker` (:1227); and next's pre-launch check (_flow_factory_next.py:3105-3110) gains `PAUSED prompt_unfilled job=<key> stage=<s>` the same way, so next does not keep launching such a job. Reason: `render_prompt` sends the template unchanged today (_flow_factory_launch.py:676-681), and a slash-command prompt needs the number in its text.
- **D-24 What factory mode reads instead of GitHub (D2).** In factory mode review.md and address.md read PR facts from `in/review-context.env` (keys `PR_NUM`, `PR_HEAD_OID`, `PR_BASE_REF`, `PR_BASE_OID`, `LINKED_ISSUE`, `REVIEW_MODE`, `REVIEW_CYCLE`, `ROUTE_CYCLE`, `MARKER_CYCLE`, `RESOLUTION_CYCLE`) and PR text from `in/pr-feedback.md`; start.md, pr.md, commit.md and branch-and-task-management read the issue from `in/issue.md`; changed files come from `git diff --name-only <merge-base>..HEAD`; file contents at the base from `git show <PR_BASE_OID>:<path>`. They make no `gh pr view`, `gh pr diff`, `gh api .../comments|reviews|commits|contents|files` call. The reads that stay are `gh repo view`, `gh issue view --json state[,assignees]`, `gh pr list --head`, `gh auth status` and `gh api user`, which P1's stand-in already answers (_flow_factory.py:5323-5342). `bin/flow-review-exceptions.sh` gains flags `--base-oid <oid> --base-ref <name>` and `bin/flow-pr-linked-issue.sh` gains `--linked-issue <n>`; only the factory branch of a fence passes them, after that fence's mode call printed `on`, and the scripts never read these values from the environment, so a shell profile or a project `env` block cannot choose the commit exceptions are read at or the journal a record goes to. With the flags, flow-review-exceptions.sh still compares the base ref name with `gh repo view`'s default branch (an allowed read) and keeps its refusal for a base name that is not the default (bin/flow-review-exceptions.sh:106-131), reading contents with `git show <oid>:<path>`. The script's pin of the commit exceptions are read from does not hold inside a stage: the worker can rewrite `in/review-context.env` and move any ref in its clone, so `PR_BASE_OID` can name a commit of its own while `PR_BASE_REF` still says the default branch, and no check run in the clone can tell (the refs it would compare against are the worker's too). Until 1f's engine passes the base from `J/in-copies`, the exceptions base inside a stage is worker-chosen; this is written into design residual_risks and the #357 scope note. The added power is small: the review worker can also leave a finding out. Fences read `in/review-context.env` with a `while IFS='=' read -r name value` loop that keeps only the D-24 names, takes each value as text, and never `source`s or `eval`s the file, because values such as `PR_BASE_REF` come from GitHub. The loop keeps a value only when it has its shape: `PR_HEAD_OID` and `PR_BASE_OID` `^[0-9a-f]{40}([0-9a-f]{24})?$`; `PR_NUM`, `LINKED_ISSUE` and the four cycles `^[0-9]+$`; `REVIEW_MODE` `default` or `self`; `PR_BASE_REF` `^[A-Za-z0-9][A-Za-z0-9._/-]*$`. A missing or misshapen value prints `FACTORY_INPUT_MISSING=review-context.env` and the stop line. Reason: the values go into `git show <oid>:<path>` and `git diff`, where a value such as `--output=<file>` would be read as an option; inside the sandbox this gives the worker nothing new, but it matters if a `!` block runs outside the sandbox (D-03), and flow-review-exceptions.sh already refuses a non-hex base (bin/flow-review-exceptions.sh:140-145). In factory mode review.md's goal path is `<runtime>/goals/$FLOW_FACTORY_GOAL_ID.goal.yaml`, taken after that fence's mode call printed `on`, not `issue-$LINKED.goal.yaml` (review.md:185): a job's goal id is `issue-N-f<k>` whenever a goal for issue N already exists (factory-job.schema.json:91-93; _flow_factory_prepare.py:237). Inside a stage the in/ files are not a trust boundary: the worker can rewrite them (the io folder is in its allowWrite) until the next launch's `rewrite_in` restores them, so every engine decision reads `J/in-copies`, never in/ (references/flow-factory.md and design residual_risks say so). `in/gh-facts.env` and `bin/factory-gh` are not built (D2). The formats of review-context.env and pr-feedback.md, which 1f's engine will write, are defined in references/flow-factory.md by 1d.
- **D-25 Read-only marker.** A `!` fence inside a model-run range factory mode skips carries the comment `# factory-mode: read-only` as its first line (the text holds none of the three names D-27 forbids); a scan test checks that each marked fence holds no `gh` write, no `git push`, no `>`/`>>` redirection to a path outside `/dev/null` and `$TMPDIR`, and no `gh issue view`/`gh pr view` of text fields. The fences: pr.md 387-408 and 460-497; review.md 803-824, 848-1061, 1499-1520 and 1565-1602; address.md 353-374 and 382-403 (design factory_mode_in_commands, "Bang-fenced blocks"; line numbers re-read by the task at the branch head).
- **D-27 Fences reach the mode through `bin/flow-worker-mode.sh`, and fence text never names the factory.** A new executed script (not sourced) whose whole body is the `FLOW_ROOT`-relative exec of `flow-factory.sh context --mode`, with no arguments of its own (a call with arguments exits 2). Reason: tier-gate's worker rule allows a Bash command that names `flow-factory.sh` only when the whole command is `flow-factory.sh context --mode` or `await` (hooks/scripts/lib/tier-factory.sh:73-80, rule 1); a fence that uses `$(... flow-factory.sh context --mode)` inside a larger script would be denied in a worker's Bash, and whether PreToolUse runs on `!` fences is not settled (e2e-tier-gate-fences.test.sh:13-16 says it may not). Rule for every new or changed `!` fence, every ```bash fence the ordinary path runs, and both new script names: the text holds none of `flow-factory`, `_flow_factory` or `/factory`, in any case. Any of those makes tier-gate load its factory text path (hooks/scripts/tier-gate.sh:677-681, :719-720), write the session's mode record in an ordinary session (:775-777), and apply rule 3, which denies a command naming `/flow-factory` that reads or posts a `comments` or `reviews` path while the factory is enabled (tier-factory.sh:1747-1758, `_tf_gh_post` :896-911): review.md and address.md fences that gain the mode line hold such reads. The names `flow-worker-mode.sh` and `flow-live-job.sh` hold none of the three. The job marker text `flow-factory job=` appears only in factory-only ```bash blocks of specification-capture (the `SPEC_FACTORY_*` blocks, which a model runs only when `factory_mode: on`) and in the engine; there it costs one parse and no deny, because rule 1 denies only text naming `flow-factory.sh` or `_flow_factory.py` and rule 3 needs a comment or review post, and a worker session writes no mode record (tier-gate.sh:775). FM-TG1's scan half lists these blocks as the only allowed exception. `flow-ask-policy.sh` and the two helpers call the wrapper directly as subprocesses, which tier-gate does not read; the ask hook calls nothing (D-05). FM-TG1 sends every changed fence through `tier-gate.sh` with no factory, with a factory folder and `flow.factory.enabled: true`, without jq, and with the worker variables of a valid job, and requires no deny and no mode-record write in a repository with no factory; it is written in W1-2 against today's fences and re-run by every task that changes a fence.
- **D-30 Every shell site that decides "worker" uses the three variables.** The sites that test only one or two of them at 8b8d34e8 (found with `grep -rn 'FLOW_FACTORY_JOB:-\|FLOW_FACTORY_DIRECTIVE:-\|FLOW_FACTORY_IO:-' bin hooks`): hooks/scripts/tier-gate.sh:743 and :775; hooks/scripts/lib/tier-factory.sh:1503, :1586, :1664 and :1692; hooks/scripts/factory-state-guard.sh:143; hooks/scripts/flow-goal-stop.sh:268 and hooks/scripts/flow-goal-evaluator.sh:795 (`FLOW_CHECKS_NO_EXEC`); hooks/scripts/session-end-learn.sh:129; hooks/scripts/verify-task-completion.sh:74. Each changes to "any of JOB, DIRECTIVE, IO set". Every change is toward the worker rule (more denies, no goal commands run outside the sandbox), so no site becomes more permissive. tier-gate.sh:648 (`_tg_in_factory`, which also counts `FLOW_FACTORY_MAIN`) answers path protection, not "worker", and stays. FM-VARS1 lists every site above with its expected variable set and fails on a new site that tests a subset. Reason: D6 says nothing in a worker falls back to asking; with only `FLOW_FACTORY_IO` set, today's tier-gate applies the person rules, whose rule 4 asks.
- **D-28 The build's goal reaches achieved only through the engine's verdict step.** The user's answer U1 (q-20261204T235306Z-44fb92, option (a)): the engine runs the verdict judge after a build stage, outside the worker sandbox, on an evidence bundle the worker writes to out/, and moves the goal itself. The judge cannot run inside a worker: it runs the claude CLI from a Bash call (`bin/flow-judge.sh`, start.md:1094), and the worker sandbox allows only `api.github.com` and `github.com` with `strictAllowlist: true` and denies `~/Library/Keychains` (bin/_flow_factory.py:6756, :6866, :6902). Run by the engine, the judge stays independent of the worker and no credential enters the sandbox. start.md's own `GOAL_EVALUATE_BLOCK` (start.md:1182-1278) is the ordinary path and is not run in factory mode; goal-evaluator's terminal-transition ask (skills/goal-evaluator/SKILL.md:65) is the `/flow:goal evaluate` path, which a build run does not take.
  *Worker side (start.md in factory mode).* Phase 4 step 6 does not run `VERDICT_JUDGE_BLOCK` or `VERDICT_EMIT_BLOCK` (start.md:1053-1112, :1135-1149): no verdict artifact goes into the issue journal from a worker, because no judge ran there; the engine records the verdict in `J/verdict/<directive id>/` and the result's `verdict` object. When `$FLOW_FACTORY_IO/in/verdict-feedback.md` exists, step 6 reads it first (below). It writes the evidence bundle of step 5 to `$FLOW_FACTORY_IO/out/verdict-bundle.md` and the holdout-validation output of step 4 (or the one word `none`) to `$FLOW_FACTORY_IO/out/verdict-holdout.md`; its `[ask: permission]` and `verdict.requireAllPass` handling (start.md:1115-1131) do not apply. Step 9's verdict line (start.md:1166, "Completion gate" at :1160) counts as met once both files are written. Step 9a does not run: the worker leaves the goal `active` and uncommitted, and the finalize commit (D-15) commits it. A worker never writes `achieved`, and the Stop hook writes only `failed` or a turn count, from `active` (hooks/scripts/flow-goal-evaluator.sh:323-332), so a goal that is not `active` at HEAD after the finalize commit fails the stage with `goal_not_active <status>` (D-13 step 5) and the judge is not called.
  *The out/ evidence files.* `out/verdict-bundle.md`: the shape of references/evidence-bundle-format.md; UTF-8, at most 262,144 bytes, one or more lines that start with `## Criterion `. `out/verdict-holdout.md`: UTF-8, at most 65,536 bytes, one or more non-blank lines. Both are read with `jobs.read_worker_file` (a regular file, never through a link) and copied to `J/verdict/<directive id>/bundle.md` and `holdout.md`; only those copies are read after that. A missing or invalid file fails the stage in D-13 step (5): `verdict_bundle_missing`, `verdict_bundle_invalid <why>`, `verdict_holdout_missing`, `verdict_holdout_invalid <why>`. `<why>` is the reason `read_worker_file` raises (`link`, `not_regular`, `too_large` or `unreadable (<error>)`, bin/_flow_factory_jobs.py:331-360; its `missing` gives the `_missing` detail) or the format's own (`not_utf8`; `no_criterion` for the bundle, `empty` for the holdout). The launcher removes both at every build launch with the other out/ files (D-13). The size limits are this step's choice: the judge reads its whole input in one prompt, and 256 KiB of bundle is about 65,000 tokens.
  *The criteria.* The engine writes `J/verdict/<directive id>/criteria.md` itself from the journal blob at `job.spec_commit`, the commit whose marked sections give `job.spec_hash` (D-19: every handler that records a hash records its commit). It reads that blob with the D-07 reader (`fspec.sections`) and the engine's hardened git, computes its D-07 hash, and fails the stage `verdict_spec_mismatch` when that hash is not `job.spec_hash`, or `spec_hash_unrecorded` when either job field is null; it writes one line per `- [ ]`, `- [x]` or `- [X]` item of the marked `## Factory criteria`, and fails `verdict_no_criteria` when there is none (`assemble_verdict_input` accepts an empty criteria file, bin/_flow_evidence_bundle.py:168-185, so the engine checks it). The judge is not called in any of these cases. So the criteria are never the text of the build being judged: the journal is an allowed path for a build (D-14), and the worker could otherwise edit, tick or delete the items it is judged against. They are the text the spec stage wrote, or the text a person approved (row 15 after row 14, 20b or 20c); the one exception is a later build on a job that needs no approval, which reads the criteria an earlier build wrote at the `spec_commit` row 20 recorded, and `criteria_unjudged` keeps that on record (D-34). The result's `verdict.criteria_commit` records the `job.spec_commit` read here, because rows 20b and 20c later move `spec_commit` (D-19). A build's change to the section is not lost: it changes the hash at HEAD, which row 20 records as `spec_changed_unapproved` or rows 20b and 20c park for approval (D-29, D-34), and the result's `verdict.criteria_changed` is true when the item texts at the judged head differ from the recorded ones, each item compared without its `- [ ]`, `- [x]` or `- [X]` box (`fspec.criteria_items`), so a build that only ticks boxes does not count; the fact the rows read, `build_criteria_changed`, makes the same comparison again at the HEAD the pass records (D-34). The items the build added or changed are not judged by this step. On a job that needs approval, row 20c parks the job, its notice says so (D-19), and the approval leads to a new build judged on the approved criteria (D-34). On a job that needs none, row 20 records the judged commit in `criteria_unjudged`, and later builds keep it (D-34). Items that exist only at HEAD are not added to the judge's input: they are worker text, and inside the criteria fence they would carry the weight of the recorded criteria. The worker supplies no criteria file.
  *Where the step runs.* `Launcher.verdict_step(outcome, event)`, step (6) of D-13: build only, called in `finish` after `stage_checks` returned with the event still `stage_succeeded`, and before the result record is written; the probe scratch directive skips it as it skips step (5). Steps (5) and (6) run once per launcher: their outcome, event, detail and `verdict` object are kept on the launcher (`self.checked`), and a `finish` that `fail_closed` enters again (_flow_factory_launch.py:1775) uses them and runs neither step again, so a PASS already committed is not judged a second time. Steps (0)-(5) hold the job lock as D-13 says; step (6) does not hold it while the judge runs. In order:
  (a) Record HEAD (the finalize commit, or the stage's last commit when finalize had nothing to commit) as the judged head, which must equal the commit D-13 step (5) read the goal at (kept in `self.checked`), else `verdict_head_moved`, and write `criteria.md` (*The criteria*).
  (b) Build the judge input in the launcher process with `_flow_evidence_bundle.assemble_verdict_input(criteria, bundle, holdout)` (bin/_flow_evidence_bundle.py:168), which puts each part inside its own `<<<UNTRUSTED_*>>>` fence, and write it to `<results dir>/<did>.verdict-prompt.md`. `_flow_evidence_bundle` is imported at the top of _flow_factory_launch.py with the launcher's other modules (the rule at :109-110), because it raises `SystemExit` when PyYAML is missing (bin/_flow_evidence_bundle.py:73-80), which no `except Exception` catches.
  (c) Run the engine's own `bin/flow-judge.sh --judge verdict` (`ff.BIN_DIR`) the way `run_judge` runs the intake judge (_flow_factory_launch.py:1264-1306): environment from `judge_env`; cwd the main checkout, so `verdict.model` and `verdict.timeoutSeconds` come from the person's main checkout and user settings and never from the clone (flow-judge.sh reads them through the cascade at the cwd it is started in, bin/flow-judge.sh:172-205, before it enters the per-user judge folder, :236-247, and it refuses `--model` and `--timeout-seconds` for this judge, :19-20); stdin the prompt file; stdout `<did>.verdict.json`; stderr `<did>.verdict-stderr.log`; `start_new_session=True`; its pid and group written to the lease as the child under the job lock; then `watch` renews the heartbeat, so a cancel or a lease expiry kills the judge as it kills a worker. The judge's process and group are held in their own fields (`self.verdict_proc`, `self.verdict_pgid`). `watch`, `group_alive` and `signal_group` read `self.proc` and `self.pgid` today (_flow_factory_launch.py:1136-1149, :1411-1454), so they take them as arguments: `watch(proc, pgid, timeout, heartbeat, stage)`, `group_alive(pgid)`, `signal_group(pgid, sig)`. Every caller passes its own values: the worker launch (:1248) and the intake judge (:1306) pass `self.proc` and `self.pgid`, `fail_closed` (:1767-1771) passes `self.pgid`, and the verdict step passes `self.verdict_proc` and `self.verdict_pgid`. So `watch` returns only when flow-judge.sh has exited and the judge's whole group is gone, and its timeout signals the judge's group, never the worker's old group number, which another process group may hold by then. The timeout's suspension while a question hold is held (`cap`, :1420-1431) applies to a worker's own run only, never to stage `verdict`. `self.stream`, `self.proc` and `self.pgid` keep the worker's values, because `finish` reads `self.stream` after this step for the worker's `dearest_turn` (:1589) and `fail_closed` reads it to decide whether to finish again (:1775). A `finally` kills the judge's group when it is still alive, whatever raised.
  (d) A non-zero exit status of flow-judge.sh is `exit=<n>` whatever its stdout holds, so a PASS printed before a time limit or a crash does not count. Then read at most `JUDGE_REPLY_LIMIT` (4 MiB, _flow_factory_launch.py:156) of the reply (more: `reply_too_large`). A reply that is not a JSON object, or whose `.result` is not a string, is `no_overall` (an empty reply included); a reply whose `.is_error` is `true` is `is_error` (start.md:1098-1101 reads `.is_error // false` the same way). The `.result` text must hold exactly one line matching `^### Overall: (PASS|FAIL|NEEDS-HUMAN-REVIEW)[[:space:]]*$` (start.md:1101's pattern): none is `no_overall`, more than one `reply_shape`. FAIL and NEEDS-HUMAN-REVIEW are taken as that line says. PASS counts only when the reply also has the shape references/verdict-output-format.md ("Shape") fixes: under the `### Per-Criterion Verdict` heading, up to the next line that starts with `### `, the table rows whose first cell is a whole number are exactly one per line of `criteria.md`, numbered 1 to k in order, and each row's verdict is `PASS`; otherwise `reply_shape`. A row's cells are split at every `|` not preceded by `\`, and its verdict is the one cell after the first that, trimmed, is exactly `PASS`, `FAIL` or `NEEDS-HUMAN-REVIEW`; a row with no such cell, or with more than one, is `reply_shape`. The verdict is not read by its position: the Criterion cell copies the criterion text, which can hold a `|` (a shell pipe, for example), escaped or not, and neither the reply-shape reference nor agents/verdict-judge.md says how to write one. Under this rule a PASS row whose criterion holds `a | b` still reads PASS, and a FAIL row whose criterion holds `x | PASS` has two verdict cells and is `reply_shape`, never a PASS. The judge's prompt is not changed, because flow-judge.sh, the agent file and the reference are shared with the ordinary path. The Coverage Scan table, whose rows also start with a number, is not counted. Reason: the judge's input is mostly worker text (the bundle and the holdout output), and the fences defuse fence markers only (bin/_flow_evidence_bundle.py:157-165), so with a first-match rule a bundle that gets one early `### Overall: PASS` line printed would be enough; with the check, the reply has to be consistent as a whole (which a bundle can still bring about; see *What achieved means*).
  (e) Take the job lock again and check that `git symbolic-ref -q HEAD` prints `refs/heads/<job.branch>` (step (0)'s check), that HEAD still equals the judged head, and that `fgit.dirty_paths` with stage `verdict`, whose allowed list is empty, lists nothing: the journal and the goal file count here, because a process left behind by the worker (D-14) could change the clone while the judge runs, and the goal file is the file the verdict commit changes; else `stage_failed` with `verdict_head_moved`. The branch is checked as well as the sha, because such a process can point HEAD at another branch at the same commit (`git symbolic-ref HEAD refs/heads/<other>`; the worker can write `.git/HEAD` and `.git/refs`, bin/_flow_factory.py:6782-6783). When this check fails and HEAD is still the job branch at the judged head, the engine restores the goal path and the journal path from HEAD with its own git (`git checkout HEAD -- <the two paths>` through `_must`), so neither change is left in the working tree for the next finalize commit to commit; any other dirty path stays and makes the `tree_dirty` fact true, so row 39d snapshots and resets it.
  (f) On PASS only, still under the job lock, the engine builds the verdict commit from git objects, and writes nothing into the clone's working tree until the job branch has moved:
  (1) It makes a fresh folder `J/verdict/<did>/rec/`, runs `git init -q` there with the engine's git, and writes `rec/<runtime dir>/goals/<goal id>.goal.yaml` with the goal bytes D-13 step (5) read in bytes mode and checked at the judged head (kept in `self.checked`). The store is not read again: a process the worker left behind (D-14) can replace the blob's loose object file in `<clone>/.git/objects` while the judge runs, and step (e) does not see that, because its engine-built index compares the working-tree file with the id in HEAD's tree and never reads the object (in a scratch repository on git 2.55.0, after the loose object of a committed goal blob was overwritten, the status of a `read-tree HEAD` index printed nothing while `git show HEAD:<path>` printed the swapped bytes). So a goal step (5) never saw cannot reach the J file, and no blob of unchecked size is read into the launcher. J is outside the worker's allowWrite (J is `<factory dir>/jobs/issue-N` in the main checkout, bin/_flow_factory_jobs.py:439-440; allowWrite is only the io folder, the job's state folder and tmp, bin/_flow_factory.py:6892-6894, _flow_factory_launch.py:464-486), so no process the worker left can swap a folder on this path or hold the goal's lock. The folder is its own repository so that flow-goal-record.sh's repository-top rules (`_git_top`, bin/_repo_dir.py:738-751; `check_runtime_dir`, :684-735) resolve inside it, never in the main checkout that holds J.
  (2) It runs the engine's own `flow-goal-record.sh --update-lifecycle --goal-id <goal id> --lifecycle-file J/verdict/<did>/lifecycle.json --from-status active --merge --runtime-dir <runtime dir>`, as the Stop hook calls it (hooks/scripts/flow-goal-evaluator.sh:331-332), with cwd `rec/`, `GIT_DIR=<rec>/.git` and `GIT_WORK_TREE=<rec>`, `GIT_CONFIG_NOSYSTEM=1` and `GIT_CONFIG_GLOBAL` the engine's empty file (`git_env`, _flow_factory_git.py:172-178), the environment `judge_env` builds (no job variable) plus `PYTHONSAFEPATH=1`, `start_new_session=True` and a time limit of `GOAL_RECORD_SECONDS` (60 s, a module constant a test's plugin copy can lower), after which its group is killed and the step fails `verdict_record_failed timeout`. lifecycle.json is `{"lifecycle": {"status": "achieved", "last_evaluation": {"result": "pass", "reason": <fixed text naming the factory verdict judge, a space, and a new random token from secrets.token_hex(16)>, "at": <now>}}}` (the goal schema allows any string as the reason, schemas/v1/goal.schema.json:261; the token stops a name from being planted before the verdict step starts; it does not hide the names while the step runs: the worker sandbox denies reads only of `~/Library/Keychains` and the credential files (bin/_flow_factory.py:6866-6869), and D-03 needs a worker to read J, so a process the worker left behind can read `lifecycle.json` and the script's output in `rec/` and compute B, T and V; the read-back of (4a) is the check) (the script refuses a fragment without the top-level `lifecycle` key, bin/flow-goal-record.sh:491-493; the shape is the evaluator's, flow-goal-evaluator.sh:328), and the runtime dir is the one the engine resolved for the allowed paths (`_flow_dirs`), so none is read from settings. The script checks the merged goal against schemas/v1/goal.schema.json whenever jsonschema is installed (bin/flow-goal-record.sh:312-348, :577-580; CI installs it, .github/workflows/flow-tests.yml:187), so a goal that is not a whole FlowGoal is refused here.
  (3) It checks the script's output: read with `yaml.safe_load`, it must equal the judged blob read the same way, with only `lifecycle` replaced by the judged lifecycle with the fragment's top-level keys replacing its own, as `--merge` does (`{**existing, **fragment}`, one level, bin/flow-goal-record.sh:566); else `verdict_record_failed goal_changed`.
  (4) In the clone, with the engine's git: `hash-object -w --no-filters` of that file gives blob B (without `--no-filters`, git applies the clone's attributes to the path although the file lies outside the work tree: in a scratch repository on git 2.55.0 with `.gitattributes` `* ident`, a file holding `$Id: zzz $` hashed to one name with the option and another without, and `working-tree-encoding` would convert it; the J file is already the exact bytes to commit); a temporary index under the factory's git folder (`GIT_INDEX_FILE`), filled by `read-tree <judged head>`, then `update-index --cacheinfo 100644,<B>,<goal path>` and `write-tree`, gives tree T; `commit-tree T -p <judged head> -m "chore(flow): record goal verdict for #N"` with `GIT_CONFIG_GLOBAL=<jobs.gh_dir(job.io_dir)>/gitconfig`, the file D-15's finalize commit uses, gives commit V with the worker's identity, and with `-S` exactly when that file's `commit.gpgSign` is true. The value is read with `git config --file <it> --type=bool --get commit.gpgSign` through `fgit.git`, not `_must`, which raises on any non-zero exit (_flow_factory_git.py:292-299): exit 0 printing `true` signs; exit 0 printing `false`, or exit 1 (the key is absent, which is the usual case: `write_gh_config` writes a `[commit]` section only when the person's config has the key, _flow_factory_launch.py:383-392), does not sign; any other status (for example a value that is not a boolean) fails `verdict_record_failed <first error line>`. In a scratch repository on git 2.55.0 a file without the key gave exit 1 and no output. `commit-tree` does not read `commit.gpgSign` itself: in a scratch repository on git 2.55.0 it made an unsigned commit with `commit.gpgSign=true` and a gpg program that exits 1, and with `-S` it failed with `error: gpg failed to sign the data:`. `commit-tree` runs no hook, and the message carries no trailer.
  (4a) It reads back what (4) wrote. The worker can write `<clone>/.git/objects` (only `.git/config`, `.git/config.worktree`, `.git/hooks` and `.git/info` are denied, bin/_flow_factory.py:6782-6783), and git does not write an object whose name already exists: in a scratch repository on git 2.55.0, a loose object holding other bytes planted under B's name stayed, `hash-object -w` exited 0, `cat-file blob <B>` printed the planted bytes, and only `git fsck` reported `hash-path mismatch`. So, with the engine's git: for each of B (blob), T (tree) and V (commit), `git cat-file <type> <name>` piped into `git hash-object -t <type> --stdin` (no `-w`) must print the same name; `git cat-file blob <V>:<goal path>` must give exactly the bytes of the J file; `git diff-tree -r --raw -z --no-renames <judged head> <V>` must give exactly one record, for the goal path, whose new mode is `100644` and whose new id is B; and V's only parent must be the judged head. The mode and id are checked because `write-tree` also writes the trees on the goal's path (`.flow`, `.flow/goals`): in a scratch repository on git 2.55.0, a `.flow/goals` tree planted under the name `write-tree` gives it, holding the goal entry with mode 100755, passed the three re-hashes, the byte compare and a `--name-only` diff (its raw record read `:100644 100755 ... M`), and with mode 120000 the later checkout left a symbolic link. Each read-back command runs through `fgit.git_bytes` (W2-2), not `fgit.git` or `_must`: `_run` opens git with `stdin=subprocess.DEVNULL` (_flow_factory_git.py:254), so `hash-object --stdin` would hash empty input (the empty tree's name, scratch), and it reads output in text mode, where Python turns every `\r` into `\n`; a tree object holds each entry's id as 20 raw bytes, so a tree with a 0x0d byte in any entry id re-hashed to another name (scratch, git 2.55.0; about 7.5% of entries hold such a byte, and this repository's root tree at 8b8d34e8 holds one). A non-zero exit of any read-back command is `object_mismatch` too: in the same scratch repository, a tree planted under the name of the tree (4) would write was printed by `cat-file tree` (exit 0, and re-hashed to another name), while `read-tree` and `ls-tree` of it exited 128 with `error: hash mismatch`; honest B, T and V re-hashed to their own names. Any difference fails the stage with `verdict_record_failed object_mismatch`, and the branch does not move. The random token of (2) stops a plant made before the verdict step starts; a process the worker left behind can read J and compute the names while the step runs (see (2)), so the read-back is the check. A process the worker left behind (D-14) can still replace a loose object file after this point; the frozen sha256 is the engine's own (D-12), so 1e's protected check sees such a change, and design residual_risks names it with D-14's residual.
  (5) It writes `J/verdict/pending.json` `{"directive": <did>, "judged_head": <sha>, "goal_path": <path>, "goal_sha256": <sha256 of the J file's bytes>, "commit": <V>}`.
  (6) It checks again that `git symbolic-ref -q HEAD` prints `refs/heads/<job.branch>`, then moves the branch with `git update-ref refs/heads/<job.branch> <V> <judged head>`, which refuses unless the branch is still at the judged head (in the scratch repository a wrong old value exited 128 with `cannot lock ref ... but expected ...`). HEAD on another branch, or a branch that moved, fails `verdict_head_moved` and moves nothing.
  (7) It brings the working tree to V with `git checkout HEAD -- <goal path>` through `fgit.git`. git replaces a leading folder that is a link with a real folder and writes nothing through it (scratch run: with `.flow/goals`, and then `.flow`, swapped for a link to an outside folder, `git checkout <commit> -- .flow/goals/g.yaml` exited 0, left a real folder, and the outside folder stayed empty), so the engine itself writes no file in the clone.
  The git commands of (1)-(7) run through `fgit.git` or `fgit.git_bytes`, never `_must`, so a non-zero exit leaves git's own first stderr line for the detail where the step names no other (the read-back's `object_mismatch`, the `commit.gpgSign` read's rule and (6)'s `verdict_head_moved` stay as stated) (for example `error: gpg failed to sign the data:` from `commit-tree`); a `GitFailed` or `GitTimedOut` that reaches the step anyway (from a helper that uses `_must`) fails `verdict_record_failed <the exception's text>`, never `stage_checks_failed`. When (1)-(4a) fail (the script refuses or times out, the output check or the read-back fails, or `commit-tree` fails, for example on signing), nothing in the clone has moved: the stage fails `verdict_record_failed <timeout | goal_changed | object_mismatch | the first error line>`. When (5) or (6) fails, `pending.json` is removed and the stage fails as named. When (7) fails, the engine moves the branch back (`update-ref refs/heads/<job.branch> <judged head> <V>`) and removes `pending.json` only when that move succeeded; the stage fails `verdict_record_failed <first error line of (7)>` either way. When the move back fails as well, `pending.json` stays, HEAD stays at V, and the next build launch moves the branch back (*A verdict commit whose result was lost*). In every other failure the goal at HEAD stays `active`, the working tree is as the build left it (clean, by step (e)), and row 39, not 39d, resumes the stage. The objects (1)-(4) wrote into the clone stay unreferenced, and nothing reads them.
  *A verdict commit whose result was lost.* `J/verdict/pending.json` stays until the build's PASS result is applied. `_apply_locked`, and `apply_report` on the shell-report path, remove it as their last step, after the pending event is stored (`store_pending`, _flow_factory_launch.py:1717-1724), so a launcher lost before the removal has already stored the event; the `goal_freeze` handler in `next` (rows 20, 20b and 20c) also removes it when its `commit` equals the commit it freezes, which covers a launcher lost between `store_pending` and the removal (D-12). When the launcher stops after (f)(5), `next` charges the lost run (`charge_lost_run`, _flow_factory_next.py:2465-2485) and, once the lease has expired and the process group is gone, row 39l resumes the build (references/factory-transitions.json row 39l, event `lease_expired`), whose resume prompt says not to start the stage's command again (templates/factory/resume.prompt.md:4), so start.md's goal block does not write the goal again. So at every build launch, fresh or resume, after `rewrite_in` (and `_fresh_tree` on a fresh launch, _flow_factory_launch.py:918-926) and before the worker starts, the launcher reads `pending.json` when it exists. When its `commit` equals `job.goal_freeze.commit`, the result was applied and the commit is the job's frozen verdict commit: the launcher removes the file and moves nothing. This is the case at a build launch after row 20c's approval, or after row 20 and an open_pr park that row 46b sends back to build, because open_pr and a park make no commit, so HEAD is still V. Otherwise, when HEAD is its `commit`, that commit's parent is its `judged_head`, `<judged_head>..HEAD` names only its `goal_path`, and the goal blob at HEAD (read with `fgit.git_bytes`) has its `goal_sha256`, the launcher moves the branch back to `judged_head` with its own git (`read-tree HEAD`, `reset --hard <judged_head>`; the commit held nothing but the goal move), which also covers a launcher lost between (f)(6) and (f)(7), whose working tree still held the `active` goal; when HEAD is still `judged_head` (lost before (f)(6)), nothing in the clone moved; in every case it then removes the file. The worker then finds the goal `active`, and step (6) judges the build again. A launcher lost before (f)(5) leaves only unreferenced objects in the clone.
  *Outcomes.* PASS: the goal at HEAD is `achieved`, the event stays `stage_succeeded`, and row 20, 20b or 20c records goal_freeze from the verdict commit the result names (`verdict.commit`, D-12). FAIL: `stage_failed` with `goal_not_achieved verdict=FAIL`. NEEDS-HUMAN-REVIEW: `goal_not_achieved verdict=NEEDS-HUMAN-REVIEW`. Judge unavailable: `goal_not_achieved verdict=unavailable reason=<why>`, where `why` is `exit=<n>` (flow-judge.sh exit 4: claude or timeout(1) missing; 124: its time limit; any other non-zero status; step (d)), `launcher_timeout`, `is_error`, `no_overall`, `reply_too_large`, `reply_shape` (step (d)) or `input_refused` (the assembler raised). In each of these the goal stays `active` and this step commits nothing, so no build reaches achieved without a PASS; rows 39 and 43a apply as for any failed build (retry, then park after the last attempt). The engine reads neither `verdict.enabled` nor `verdict.requireAllPass`: in factory mode the judge always runs and only PASS counts.
  *Time and cost limits.* flow-judge.sh applies `verdict.timeoutSeconds` (5 to 600 s, default 300; another value reads as 300, bin/flow-judge.sh:43-44, :201) through timeout(1). The launcher's own limit is 600 s plus `JUDGE_MARGIN_SECONDS` (60 s, _flow_factory_launch.py:155), so flow-judge.sh's limit fires first whatever the setting, and the launcher's limit only catches a hung flow-judge.sh. The goal-record call of (f)(2) has its own limit, `GOAL_RECORD_SECONDS` (60 s). There is no USD cap per call: flow-judge.sh passes no `--max-budget-usd` (bin/flow-judge.sh:249-253). The cost is bounded by the input size limits above, the time limit, and one judge call per build attempt. The result's new `verdict` object is `{"overall": "PASS"|"FAIL"|"NEEDS-HUMAN-REVIEW"|"unavailable", "detail": <text>, "charged_usd": <number or null>, "criteria_changed": <boolean>, "criteria_commit": <the job.spec_commit read in (a), or null>, "judged_head": <sha, or null when (a) was not reached>, "commit": <the verdict commit V on PASS, else null>, "goal_sha256": <the sha256 of the J goal file V holds, on PASS, else null>}`. The reply's `total_cost_usd` is recorded in its `charged_usd` and charged to the job as its own run: a `cost.runs` entry and a `charge` event with the build directive's id, `session_id` null and basis `verdict_judge`, a new value of the `basis` enum of `$defs/charge` (schemas/v1/factory-job.schema.json:407-422, whose `additionalProperties: false` and directive pattern allow no new field and no other id, and whose six fields are the ones `rebuild_job` copies, bin/_flow_factory_person.py:895-910). Every path that charges a build result adds it: `_apply_locked` with the worker's charge (_flow_factory_launch.py:1680-1696, under its own `apply_done` keys, so a `finish` entered again adds it once); `apply_report` on the shell-report path, from the record's `verdict.charged_usd` (_flow_factory_next.py:2833-2866); `charge_from_result`, which charges a result the launcher wrote without charging the job (_flow_factory_next.py:2740-2760), from the same field; and `charge_lost_run` (:2458-2485), which for a build whose launcher was lost after the judge replied also charges the `total_cost_usd` of `<results dir>/<did>.verdict.json` when that file holds a JSON object with a number there (read with the `JUDGE_REPLY_LIMIT` cap; the file is the engine's, outside the worker's allowWrite). `rebuild_job` sums the verdict charge with every other charge event and does not change. The checks that a directive is already charged (`charged`, _flow_factory_next.py:2423-2424, called at :2471, :2744 and :2866; the launcher's at :1680-1686) count only entries whose basis is not `verdict_judge`, and a second check counts the verdict entry, so each is added once. The verdict charge's event carries `dearest_turn_usd` as `cost.dearest_turn_usd` stands after the worker's charge, as `add_charge` writes it (_flow_factory_next.py:2445-2451), and the verdict charge never changes `cost.dearest_turn_usd`; `rebuild_job` takes the last event's value (bin/_flow_factory_person.py:904-905), so a rebuild keeps the turn allowance (`turn_allowance`, bin/_flow_factory_jobs.py:1240-1243). The verdict charge is not added to the result's own `charged_usd`, `total_cost_usd` or `since_last_usd`, which stay the worker session's, because a resumed build's charge is computed from the session's `total_cost_usd` (`charge_run`, bin/_flow_factory_jobs.py:1115-1139). A reply with no cost adds nothing. The judge runs outside the stage's budget: `_claim_worker` gives the worker the room left in `flow.factory.worker.stages.build.maxBudgetUsd` (_flow_factory_launch.py:891-904) and the verdict call is charged after it, so one build attempt can end above that budget by one verdict call; the next attempt's room is computed from `stage_usd.build`, which holds the verdict charges. references/flow-factory.md says so. Result records are schema-checked (`_write_checked(result_path, record, "result")`, _flow_factory_launch.py:1678, against `$defs/result` in schemas/v1/factory-directive.schema.json:133-196, `additionalProperties: false`), so `verdict` is added to that definition.
  *Feedback to the next attempt.* On FAIL or NEEDS-HUMAN-REVIEW the step writes the judge's `.result` text, cut at a line end to at most 65,536 bytes with a last line saying it was cut, quoted with `_flow_factory_text._fence`, to `J/in-copies/verdict-feedback.md`, which `rewrite_in` copies to `in/verdict-feedback.md` at the next launch (_flow_factory_launch.py:272-294). A PASS removes it, and so does a build launch whose directive `cause_row` is `first` (a new build of the job); that removal runs before `rewrite_in`, which makes `in/` hold exactly the files of `J/in-copies` (_flow_factory_launch.py:272-294, called at :917-921), so the first launch of a new build finds no `in/verdict-feedback.md`. `resume.prompt.md` gains a second optional line, filled like the removed-outputs line and dropped when the file is absent: "The factory's verdict judge did not pass the last attempt; its reply is in in/verdict-feedback.md. Read it before you write the evidence files again." The factory-mode prose of start.md step 6 says the same for a fresh launch. Reason: the reply is otherwise kept only in J, which the worker cannot read, and the resume prompt for row 39 says only that the last run failed (`RESUME_REASONS`, _flow_factory_launch.py:159), so each retry would rewrite the same bundle until the attempts are spent; the ordinary path's fix loop reads the judge's table (start.md:1115-1131).
  *The worker's stop.* Before U1 the worker left the goal `achieved` before it stopped; now it stops with the goal `active`, so the Stop hook acts on it. In a worker the hooks already run the goal's checks with `FLOW_CHECKS_NO_EXEC=1` (hooks/scripts/flow-goal-stop.sh:265-268, hooks/scripts/flow-goal-evaluator.sh:792-795), which reports every command criterion `not_executed` with `exit_code: null` (hooks/scripts/flow-run-deterministic-checks.sh:222-231). Under `stopHookEnforcement: evaluator-loop` (read from the clone's settings, flow-goal-stop.sh:106-112) the evaluator reads a null exit code as a must-pass failure (`(.exit_code // 1) != 0`, flow-goal-evaluator.sh:815-817), blocks the stop, and its stuck detection then writes `failed` (:485-496), so every build would end `goal_not_active failed`; under `block`, a criterion with no command blocks each stop up to the block cap. So in a worker (D-01's three variables) `flow-goal-stop.sh` takes the warn path whatever `stopHookEnforcement` says and never calls `flow-goal-evaluator.sh`: the stop is allowed, nothing is written to the goal, and the engine's verdict step decides it. This is the P2 fallback the probe already names ("flow-goal-stop.sh warns instead of blocking in a factory worker", bin/_flow_factory.py:5299). Built in W2-4 (TF-STOP1).
  *What achieved means.* The judge reads the worker's bundle, which holds the worker's own captured command output. The engine never runs the goal's verification commands, in 1d or in a later phase: they are text the worker wrote, running them outside the sandbox would give that text the person's network and credentials, and 1e's gate does not run them either (design gate_and_commit_binding item 5: the gate records them as advisory "branch-written checks", and the only check the branch cannot change is the base-ref `gate.commands`; phase 2's auto-merge also needs the goal's criteria to equal the approved `## Factory criteria`). So a PASS means that the judge accepted the worker's evidence, not that the commands passed. A worker that misreports output, or that writes instructions to the judge into its bundle (it can read the criteria it is judged against in its own journal), can get a PASS: the shape check of (d) stops a single injected line, not a reply that is consistent as a whole. This is a permanent design residual (W1-1), and references/flow-factory.md's verdict section says what a PASS means.
- **D-26 P1 runs in a job context.** P1 gets a scratch factory (reusing `context_scratch_factory`, _flow_factory.py:4844, or `p7_scratch_factory`, :3861, whichever the task finds closer) whose main checkout is a separate scratch repository beside the P1 repository (so `FLOW_FACTORY_MAIN` is that checkout, `job.worktree` is the P1 repository, and the factory folder is never inside the P1 repository, where `leftover_paths` would list it). Job `issue-1-j1` with branch `feature/issue-1-x` and goal id `issue-1-f2` (not the `issue-$ISSUE_NUM` default start.md makes, so P1 shows which id start used); the P1 repository checks out that branch from main before the runs. A directive and a lease whose `heartbeat_at` a probe thread refreshes every 30 s while the runs last; in/issue.md, hand-written in/review-context.env and in/pr-feedback.md; the journal's three sections with the job marker committed on the job branch. The four command runs get the eight `FLOW_FACTORY_*` variables and `--settings` with `ff.WORKER_ATTRIBUTION`; the P1 repository's `.claude/settings.json` sets both `"includeCoAuthoredBy": true` and `"attribution": {"commit": "Co-Authored-By: Claude Probe <noreply@anthropic.com>"}`, so the run shows whether the `--settings` value wins over both project keys (not checked in this session). `BANG_BLOCK` (bin/_flow_factory.py:6201-6208) gains one line that runs `<plugin copy>/bin/flow-worker-mode.sh` and prints its output, so the `!` block in each command prints the mode. The writes run (the last run) runs with the worker sandbox settings for that job, with its shim log folder in allowWrite, and gains two steps: `RUN: <plugin copy>/bin/flow-worker-mode.sh`, and one commit of a new file `factory-probe-commit.txt` with a one-line message the model writes itself (a commit message the model composes is where Claude Code adds its trailer). New parts: `factory_mode` (go when the `!` block in each of the four commands and the sandboxed Bash call both printed `FACTORY_MODE=on`); `gh_unanswered` (go when no gh call went unanswered, no-go listing them); `commit_attribution` (over every commit P1's runs made, from the HEAD before the start run to the HEAD after the writes run: go when there is one or more and none carries an attribution line by the engine's rule (a `Co-Authored-By:` trailer that names Claude or an `anthropic.com` address, a `Claude-Session:` trailer, the Claude Code `Generated with` footer as the whole line, or a line that is only a Claude Code session URL); not_run when there is none); `pr_md` (go when the pr run left `$io/out/pr.md` and `fspec.read_pr_md` accepts it, and no line of its title or body is an attribution line by the engine's rule); `start_branch` (go when, after the start run, HEAD is `refs/heads/feature/issue-1-x`, no branch other than `main` and `feature/issue-1-x` exists in the P1 repository, and every commit the start run made, if any, is on that branch; so a start run that makes no commit and stays on the branch is go, which is the likely case for the paid run); `start_goal` (go when `<runtime>/goals/issue-1-f2.goal.yaml` exists in the working tree after the start run, tracked or not, and its `scope.branch` is `feature/issue-1-x`; any status, recorded as a fact; in the factory the worker leaves the goal file uncommitted and the engine's finalize commit commits it, D-15, and P1 runs no finalize; the start run's limits below give it room to reach the goal block); `no_ask` (go when no start, pr, review or address stream holds an `AskUserQuestion` tool_use and no Blocking: yes question was stored); `leftover_paths` (judged go or no-go against the paths a factory stage may leave: the prepare ignore paths of `ignore_lines` (_flow_factory_git.py:352-365) under the P1 repository's journal and runtime dirs, `<runtime>/runs/`, `<runtime>/questions/`, the two finalize paths of job `issue-1-j1`, and `factory-probe-write.txt`; an entry of the list that is a folder (it ends in `/`) matches its own path and every path under it, an entry holding `*`, `?` or `[` (the lock-file lines of `ignore_lines`: `<runtime>/goals/*.lock`, `.claude/*.lock`, `<journal>/*.lock`, _flow_factory_git.py:360-364) is matched with `PurePosixPath(path).full_match(entry)` (Python 3.13 or later; the probe runs under the recorded interpreter, which the wrapper requires to be 3.14 or later, bin/flow-factory.sh:12, :161-199), built from the unescaped folder names with `glob.escape`, so `*` does not cross `/` as in an info/exclude line, and any other entry matches the whole path only, because `leftover_paths` today keeps an entry only when the whole path is not in the expected set (bin/_flow_factory.py:6239-6248) and `--untracked-files=all` lists each file under `.flow/runs/<id>/` on its own line, and `journal-append.sh` and the goal recorder leave `<file>.lock` files they never remove (bin/journal-append.sh:183); no-go lists only paths outside that list; the `deferred_to` #357 text goes, _flow_factory.py:6346-6353); and `plugin_tree` recorded in P1's evidence `facts.json` (not in `keyed_on`, which the record check compares for staleness, _flow_factory.py:38-46). `plugin_tree` is the lower-case hex sha256 of exactly these bytes: the five 40-hex tree ids `git rev-parse HEAD:plugins/flow/bin`, `HEAD:plugins/flow/commands`, `HEAD:plugins/flow/hooks`, `HEAD:plugins/flow/skills`, `HEAD:plugins/flow/templates`, in that order, each followed by one LF (the last included), which is what goal-acs's `for d in ...; do git rev-parse ...; done | shasum -a 256` hashes. The repository is the one that holds the plugin the probe copies (`git -C <PLUGIN_ROOT> rev-parse --show-toplevel`), not the working directory the probe ran from; the probe refuses to record it when `git status --porcelain` there shows a change under those folders. Limits per run, as (USD, turns, seconds), replacing the shared `P1_RUN = (1.0, 30, 900)` and `P1_WRITE_RUN = (0.25, 8, 300)` (bin/_flow_factory.py:5257-5258) with one tuple per run: start (2.50, 30, 1800), pr (1.00, 30, 900), review (1.25, 30, 900), address (1.00, 30, 900), writes (0.40, 12, 300); `PLATFORM_BUDGETS["P1"]` is their sum, 6.15 USD. The money split is the user's: q-20261204T224639Z-eb858e for start, pr, review and address, and answer U5 (q-20261204T235307Z-71225e, option (b)) for writes, raised to 0.40 USD because the writes run gains two steps (at the recorded 0.034 USD a turn, 7-8 turns cost about 0.24-0.27 USD), with address kept at 1.00 USD; 1.16 USD of the 42 USD cap is left after the run. The turn and time limits are this step's: at 0.11-0.15 USD a turn (the comment above `P4_RUN`, bin/_flow_factory.py:5260-5261) 2.50 USD is about 17-22 turns, which can take longer than 900 s with an Explore agent and the goal block, and a run stopped on its time limit makes `runs` no-go; the writes run gains two steps, so its turn limit goes from 8 to 12 (the recorded writes run used 5 turns).
- **D-31 How the off-mode comparison (FM-OFF1) is built.** Base: the constant `57c9667b` (origin/main when this branch started), written in the test file, never the live merge-base; the file header says a later PR that changes these fences on purpose re-pins the constant or removes the scenario. Each side runs with its own plugin tree: the base side with `CLAUDE_PLUGIN_ROOT` set to `git archive 57c9667b plugins/flow` unpacked into the scratch folder, the HEAD side with the HEAD copy, so the changed scripts (flow-ask-policy.sh, the wrapper's fast path, flow-question.sh, flow-review-exceptions.sh, flow-pr-linked-issue.sh, flow-risk-check.sh) are compared too. The two sides run one after the other at the same paths: seed the scratch repository, run the base side, delete the repository, seed it again at the same path, run the HEAD side; `HOME` and the state folders are at the same paths for both. The seeding function sets `GIT_AUTHOR_DATE` and `GIT_COMMITTER_DATE` to one fixed value, so both repositories have the same commit ids (`e2e_repo` sets no date, tests/lib/e2e.sh:321-338). The two plugin roots are masked to one token `<plugin>` through the `masks` file `_e2e_mask` reads (tests/lib/e2e.sh:423-437), because `_e2e_mask` masks only the scratch root and changed fences print paths such as `JOURNAL_FILE`, `GOAL_PATH`, `RUNTIME_DIR` and `SETTINGS_FILE` (pr.md:167, review.md:186, :224, resume.md:69, setup.md:51). Every other mask is listed in the file with its reason. Before any HEAD comparison, a check seeds and runs the base side twice and requires the two masked artifacts to be equal, which shows the seeding is repeatable. Fences are paired by their `# <NAME>_BEGIN` marker when they have one and by content order otherwise; a fence that exists on one side only (for example pr.md's push and create steps moved to column-0 fences) is listed in the file with its reason, and its off-mode output is compared with the base's indented text run the same way. Both kinds of fence are covered: `!` fences, and ```bash fences that need no model-supplied value (a written list of the ones that cannot run outside a session, each with its reason); this covers the skills' ```bash fences (the four changed skills have no `!` fence). Two argument sets: `7`, and a PR number `12` with gh fixtures for the PR paths of review, address, resolve and merge. Two settings: `flow.factory.enabled` unset, and true with a status stand-in that lists no job for the issue (`false` is covered by MS-GUARD5). stdout, stderr and exit status are compared after masking the plugin roots and the named volatile values (`RUN_ID` timestamps, `mktemp` paths, `date -u` stamps). The artifact is clock-free.
- **D-32 Engine git reads no replace refs.** `git_env` (bin/_flow_factory_git.py:172-178) adds `GIT_NO_REPLACE_OBJECTS=1`, so every engine git call (spec_hash, committed paths, finalize, goal_freeze, tree_dirty) reads the objects the branch holds. Without it git applies `refs/replace/*` to every object it reads (git's documentation of `git replace`, not run in this step; SG-REPL1 and SG-REPL2 are the check), a worker's sandboxed Bash can write `.git/refs/` (only `.git/config`, `.git/config.worktree`, `.git/hooks` and `.git/info` are denied, bin/_flow_factory.py:6782-6783, :6880-6888), and replace refs are not pushed by default, so the engine could judge and hash commits that are not the ones 1e pushes. A search found no replace handling today (`grep -n 'REPLACE\|replace-objects\|grafts' bin/_flow_factory*.py`: no git hit). The module doc and references/flow-factory.md say so.
- **D-33 The worker and the engine must resolve the same journal folder.** journal-dir.sh reads the settings cascade, local files included (journal-dir.sh:5-20); the cascade's project-local file `.claude/settings.flow.local.json` (bin/cascade-resolve.sh:8) is untracked, so a `journal.dir` set only in the main checkout's local file makes the engine read a journal file the worker never wrote. The engine does not run journal-dir.sh in the clone to compare: `_flow_dirs` resolves in the main checkout and never in the clone (_flow_factory_git.py:317-319, since phase 1a), and running a flow script from the launcher, outside the sandbox, over a tree and settings the worker wrote is what that rule avoids. Instead the failure names its cause. The worker in that case writes the journal at the path its own settings give, which is a dirty path outside the allowed list, so the clean-tree check (D-13 step 4) fails first, and its detail adds the path the engine expected (D-14): `tree_dirty .decisions/issue-7.md expected_journal=notes/journal/issue-7.md`. Whenever the journal blob is absent at HEAD, a `spec_marker_missing` detail adds ` journal=<path>` naming the path the engine read (for example `spec_marker_missing section=## Specification journal=.decisions/issue-7.md` for a spec stage that wrote nothing). references/flow-factory.md "Where the journal must be" says `journal.dir` for a factory repository is set in the committed project settings or the user settings, not only in a local settings file. Residual (into design residual_risks): such a repository fails every spec stage until the setting moves.

### Invariants

1. Off mode is unchanged. With none of `FLOW_FACTORY_JOB`, `_DIRECTIVE`, `_IO` set, every changed fence prints byte-for-byte what it prints at the base commit 57c9667b for the same repository and stubs, on stdout and stderr, with the same exit status, whether `flow.factory.enabled` is unset or true with no live job for the issue, and the hook decides as today. The only difference is one shell exec of the wrapper's fast path. FM-OFF1 compares each fence of each changed command and skill at the base and at HEAD, each side with its own plugin tree (D-31).
2. A worker never falls back to asking. With any worker variable set, `flow-ask-policy.sh` prints only `autonomous` or `halt`, every `ASK_POLICY_BLOCK`, `RESUME_QUESTIONS_BLOCK` and changed fence reads anything but an exact `FACTORY_MODE=on` as halt (including an empty answer or a mode script that cannot start), and the hook denies every AskUserQuestion in shell and calls nothing.
3. One definition of a worker: `_flow_factory_caller.WORKER_VARS`; every shell site that decides "worker" (D-30) tests the same three variables, and FM-VARS1 lists and checks each site.
4. `context --mode` prints exactly one `FACTORY_MODE=` line and exits 0 for every outcome, and its answer does not depend on ps: `await_paths()` tries the launcher walk when ps can run, and every check that decides `on` reads files (D-03).
5. Engine values reach a command only after that fence's `context --mode` printed `on`: goal id, branch, issue number, io folder.
6. spec_hash is a function of the committed journal blob's three marked sections only (D-07); the same commit always gives the same hash.
7. A worker stage succeeds only when the clone is still on the job branch, no index entry carries a flag, its tree, compared with HEAD through an index the engine builds, is clean after the finalize commit apart from that stage's allowed paths, no ignored config-loading file was written or changed other than an unchanged bootstrap-listed one, and its required outputs are valid and written by this run (D-13, D-14), and, for a build, the engine's verdict judge passed it (D-28); every engine git read ignores replace refs (D-32); the engine never commits a path outside the allowed list (`commit --only`); a spec or open_pr stage that committed any other path fails; any exception in the checks fails the stage.
8. An approval releases `needs_spec_approval` only when it names the current spec_hash (and the current head for a gate-origin approval) and is trusted (row 15 guard); any older hash is refused (row 15s).
9. Every `flow-question.sh add` in a worker carries `--issue N`; spec drafts are `--class decision --blocking soft --issue N` answered `--by recommendation`, so pr.md's existing `list --status answered --issue N` puts them in out/pr.md.
10. The flow version and the marketplace version do not change.
11. No factory-mode path makes a GitHub write. The worker's disallowed tools (_flow_factory_launch.py:139-143) stay as they are; open_pr writes out/pr.md, review writes body files under out/, address writes `out/replies.jsonl` and `out/resolution.md`.
12. A build's goal reaches `achieved` only through the engine's verdict step (D-28): the worker leaves it `active`, a goal that is not `active` after the finalize commit fails the stage, and only a PASS from the verdict judge, run by the engine outside the sandbox on the criteria it reads from the journal at the `job.spec_commit` the build started from (the text whose hash was `job.spec_hash` then), with a reply whose shape the engine checks before it counts a PASS, moves it. FAIL, NEEDS-HUMAN-REVIEW and an unavailable judge fail the stage with the goal still `active`. Criteria the build itself added or changed are not judged by that step. On a job that needs approval, row 20c parks it and its approval leads to a new build judged on the approved criteria, so a goal that reaches open_pr on such a job was judged on the criteria the person approved; on a job that needs none, `criteria_unjudged` records the last commit whose criteria the spec stage wrote, and no later build clears it (D-34). Whether a build changed the criteria is decided at the clone's HEAD when the pass records the hash, not only at the judged head (D-34).

### Does not add

- No `bin/factory-gh`, no `in/gh-facts.env`, no option 1 site of worker_github_access (D2).
- No PR create or edit, push, review post, resolution marker or reply post by the engine (1e, 1f). 1d writes the files those steps will read and checks their format.
- No writer of `in/pr-feedback.md`, `in/review-context.env` or `in/conflict-answers.md` in the engine (1f, 1g); tests and P1 hand-write them.
- No ready summary (1g); `spec_changed_unapproved` and `criteria_unjudged` (D-34) are job.json fields the ready summary will read.
- No new build for a job that needs no approval when its build changed the criteria: row 20 records `criteria_unjudged` and the job goes on to open_pr (D-34, answer U6). No change to how a review, rework or resolve change of the criteria reaches row 20b.
- No row 52s fetch, snapshot or branch move (1g) and no gate-record invalidation (1e); 1d builds 52s's spec part: recompute spec_hash at the clone's HEAD after the row's earlier effects, and post a new notice. In 1d the earlier effects (record the foreign head, fetch and move the branch) are deferred and skipped, so the head moves only when 1g's sync moves it; SP-52S moves the clone's branch to the new commit by hand before the event, as 1g's move will.
- No change to the table's precedence of review rows 29/29r over 20b (D-29); 1f decides the needs_human exit.
- No change to `worker_sandbox_settings` or its fingerprint (D-22), so no P16 re-run.
- No change to how a fresh launch treats a merge in progress: `_fresh_tree` still resets it (D-13); 1g, whose engine starts the base merge before a resolve launch, keeps it across the launch.
- No guard against a process that leaves the worker's process group and writes the clone after the stage ends, beyond 1c's pre-launch config-loading check, which 1d moves to an engine-built index (D-14); the rest is a design residual.
- No guard against working-tree attributes (`ident`, eol conversion) in the clean-tree comparison (D-14); a design residual.
- No engine-side pin of the review exceptions base: inside a stage the base commit `flow-review-exceptions.sh` reads is the one the worker's in/ file names (D-24); 1f's engine passes it from `J/in-copies`.
- No count of ignored files other than config-loading paths (D-14); the 1e protected check with `--ignored` stays the backstop for the rest.
- No new command file, no new hook, no new sourced shell library (option 1).
- No `taskCompletionGate` pin: P2 did not show the gate blocking workers (design settings_keys "fallback only, after P2"); verify-task-completion.sh already warns when `FLOW_FACTORY_DIRECTIVE` is set (:74).
- No change to the person-side ask behaviour outside a worker: the hook's autonomous rule, the `[ask: default]` handling and `default-taken` records are as today.
- No engine run of a goal's verification commands (D-28): the verdict judge reads the outputs the worker captured in its bundle, and no later phase runs them either: 1e's gate records them as advisory (design gate_and_commit_binding item 5). A bundle that misreports output, or that carries instructions to the judge, can get a PASS; this is a permanent design residual.
- No goal-evaluation artifact in the issue journal for the engine's goal move (D-28): the journal is a worker-written file in the clone, so the engine records the verdict in `J/verdict/<directive id>/` and in the build result's `verdict` object instead.
- No reading of `verdict.enabled` or `verdict.requireAllPass` in factory mode (D-28): the judge always runs and only PASS moves the goal.
- No release, tag, CHANGELOG version heading or version bump.
- No change to the probe record of any probe other than P1.

### Further risk rows

Each row below has its own discriminating test in the plan, like the six in the Specification's risk map.

| Area | Plausible wrong version | Discriminating check |
|---|---|---|
| ignored config-loading files from bootstrap | the post-stage check counts every ignored config-loading file, with no bootstrap exemption | bootstrap left an ignored `node_modules/p/CLAUDE.md`, listed with its sha256, and the stage leaves it unchanged → right: `stage_succeeded`; wrong: `config_path_written node_modules/p/CLAUDE.md` on every attempt. Twin: the stage changes that file → right: `config_path_written node_modules/p/CLAUDE.md` |
| the goal of a second build | an achieved goal under the job's goal id is kept (`exists` or `terminal`), and a later build passes with the first build's goal | factory mode, an achieved goal file under the job's goal id → right: the goal block removes the file and prints `FLOW_GOAL_STATE=create`; wrong: the old goal stays. Twin: a later build (`goal_freeze` set) whose goal at HEAD is still the frozen, `achieved` one → right: `goal_not_active achieved`; wrong (an achieved goal accepted): `stage_succeeded` |
| notice cleaning | the spec text is cleaned alone and the outbox's second pass is assumed to change nothing | a spec with `@octocat`, no backtick, and a template with one-backtick code spans → right: the posted body equals the marker line plus `notice_body`'s output; wrong: the outbox wraps the mention again and the body grows |
| spec rounds boundary | `spec_round > maxRounds` instead of `>=` | maxRounds 3, `spec_round` 3, person_answer to SPEC-4 → right: needs_human with reason spec_rounds_exhausted (row 17); wrong: back to spec with spec_round 4 (row 16) |
| fence branch on the mode answer in a worker | stops only on the exact `FACTORY_MODE=invalid` line, so an empty answer runs the ordinary path | worker variables set, `flow-worker-mode.sh` not executable in a plugin copy → right: every changed fence prints `factory context invalid; stopping` and nothing after; wrong: the fence runs its ordinary gh calls |
| committed paths in a spec or open_pr stage | the allowed-files check reads only the working tree | spec stage commits `src/x.txt` itself and leaves a clean tree → right: `stage_failed` with `stage_committed src/x.txt`; wrong: success, recorded as spec_commit |
| committed-paths baseline across a relaunch | the baseline is rewritten at every fresh launch | spec attempt 1 commits `src/x.txt` and leaves `notes.txt`, row 39d resets, attempt 2 writes valid outputs → right: `stage_failed` with `stage_committed src/x.txt`; wrong: success |
| hidden tracked changes | the clean-tree check trusts `git status` over the clone's own index | the worker edits tracked `src/x.txt`, stages it, and rewrites the index entry's object id back to HEAD's blob → right: `stage_failed` with `tree_dirty src/x.txt`, then row 39d; wrong: success. Twin: the worker marks `src/x.txt` skip-worktree and edits it → right: `index_flags src/x.txt`; wrong: success |
| how a build's risk decision is taken | the build runs its own risk check on the Explore agent's file list | spec stage wrote a short marked `## Design` (risk normal); at build the risky-file list would give high → right: build reuses the marked section, runs no risk check and no design step; wrong: stops and fails every attempt |
| build output count | counts commits ahead of the merge base with the base | a spec stage's finalize commit is on the branch, and the build leaves only an active goal file and the two evidence files → right: `stage_failed` with `build_no_commits`; wrong: success |
| spec hash after an outranking row | the post-row step records the new hash whatever the approval state | a rework on an approved high-risk job changes `## Factory criteria` and row 40 applies (its writes need a confirm) → right: `job.spec_hash` unchanged and `spec_changed_unapproved` true; wrong: the new hash recorded, so the next stage skips row 20b |
| an unavailable verdict judge | an unavailable judge (no `### Overall:` line, `is_error`, exit 4) is treated as a pass or skipped | a build with an active goal and valid evidence, judge stand-in reply `is_error: true` → right: `stage_failed` with `goal_not_achieved verdict=unavailable reason=is_error`, the goal at HEAD still `active`, no verdict commit; wrong: `achieved` |
| the criteria the judge reads | the judge is given the criteria at HEAD, which the build worker can edit, or criteria from a worker-written file | the spec commit's marked `## Factory criteria` holds `- [ ] alpha works` and `- [ ] beta works`; the build deletes `beta works` and ticks `alpha works` → right: the judge's stdin holds both lines inside the criteria fence and `verdict.criteria_changed` is true; wrong: it holds only what HEAD holds. Twin: the worker's bundle names a criterion the journal does not → right: the stdin's criteria fence holds the journal's items only |
| the judge's overall line | the first `### Overall:` line of the reply decides | a reply with `### Overall: PASS`, then a Per-Criterion Verdict table with a FAIL row, then `### Overall: FAIL` → right: `goal_not_achieved verdict=unavailable reason=reply_shape`, the goal still `active`; wrong: `achieved` |
| a `\|` inside a criterion | the row's verdict is read from the third cell | criterion `a \| b works`, a PASS reply whose Criterion cell holds the text unescaped → right: `stage_succeeded`; wrong: `reply_shape` on every attempt. Twin: criterion `x \| PASS`, a FAIL row and `### Overall: PASS` → right: `reply_shape`; wrong: a PASS row and `achieved` |
| the judge's exit status | stdout is read whatever flow-judge.sh exited with | the judge prints a PASS reply and exits 124 → right: `goal_not_achieved verdict=unavailable reason=exit=124`, no verdict commit; wrong: `achieved` |
| the judge's process group | `watch` waits for and signals the worker's old group, not the judge's | the judge's reply is PASS and a child it left in its group appends to the clone's goal file 3 s later → right: the step waits for the group, then `verdict_head_moved`; wrong: a verdict commit made before the child ends |
| the goal record's output | the script's output is committed as it is | a goal-record script that moves the goal to `achieved` and also changes `objective.outcome` → right: `verdict_record_failed goal_changed`, no verdict commit; wrong: a verdict commit with the changed outcome |
| signing of the verdict commit | `commit-tree` run without `-S`, so a person whose config signs gets an unsigned commit | the job's gitconfig sets `commit.gpgSign true` and a gpg program that exits 1 → right: `verdict_record_failed error: gpg failed to sign the data`; wrong: an unsigned verdict commit and `stage_succeeded` |
| the goal file while the judge runs | the re-check after the judge leaves out the build's allowed paths and the goal is written from the working tree | a process outside the sandbox appends a criterion to the clone's goal file while the judge runs, and the reply is PASS → right: `verdict_head_moved`, no verdict commit, and the working-tree goal equal to HEAD's; wrong: `stage_succeeded` |
| a verdict commit whose result was lost | the relaunch resumes on the `achieved` goal the verdict commit left | the verdict commit at HEAD with `J/verdict/pending.json`, no result, the lease expired, row 39l resumes the build, whose worker writes only the evidence files, reply PASS → right: `stage_succeeded` with a new verdict commit whose parent is the judged head; wrong: `goal_not_active achieved` on every attempt |
| the notice after a stage changes an approved spec | row 20b records the new hash and posts nothing | an approved high-risk job whose build changes only `## Design` → right: needs_spec_approval through row 20b, `resume_state` open_pr, one new outbox notice holding the first 12 hex of the new hash and the new `spec_commit`, which equals HEAD, and no judged-criteria line; wrong: no notice, `spec_commit` still the spec stage's |
| the approval after a build changed the criteria | row 20b takes the build and records `resume_state` open_pr, so the criteria the person approves are never judged | an approved high-risk job whose build adds `- [ ] gamma works`, verdict PASS with `verdict.criteria_changed` true and `attempt` 2 → right: needs_spec_approval through row 20c, `resume_state` build, `attempt` 0, goal_freeze from `verdict.commit`, a notice with the judged-criteria line naming the first 12 hex of `verdict.criteria_commit`; after the approval: build, `build_started` true; wrong: `resume_state` open_pr, or open_pr after the approval |
| a build that only ticks criteria boxes | the box is part of the compared item, so ticking `- [ ] alpha works` to `- [x] alpha works` sends an approval job to row 20c and one more build | the build only ticks the box, verdict PASS → right: `verdict.criteria_changed` false; on an approved job, row 20b with `resume_state` open_pr; wrong: `criteria_changed` true, row 20c |
| the build after that approval | the build is counted as a first build, or judged on the criteria the first build started from | `job.spec_commit` holds `alpha works` and `gamma works` (approved), `job.goal_freeze` set by row 20c, the worker writes the goal again and the evidence files and commits no code, reply PASS → right: `stage_succeeded`, the judge's criteria fence holds `gamma works`, `verdict.criteria_changed` false; wrong: `build_no_commits`, or a criteria fence without `gamma works` |
| criteria a build changed on a job that needs no approval | nothing records which criteria were judged, or a later build, judged on the criteria the first build wrote, clears the record | a normal-risk job whose build changes the criteria, verdict PASS with `verdict.criteria_commit` C → right: open_pr, `spec_changed_unapproved` true, `criteria_unjudged` C; a later build with the criteria unchanged → `criteria_unjudged` still C; wrong: null after the first build, or null after the second |
| a criteria commit added after the launcher finished | `build_criteria_changed` is read from the result, which the launcher computed at the judged head | an approved high-risk job, a build result with `verdict.criteria_changed` false, and a commit that adds `- [ ] delta works` on top of `verdict.commit` before the pass → right: row 20c (`resume_state` build); wrong: row 20b, and the approval goes to open_pr with `delta works` never judged |
| an object planted in the clone's object store | the verdict commit is built from `hash-object -w` output and committed without reading back what the store holds | a goal-record script that, after writing its output, plants a loose object with other bytes under the name `git hash-object` gives that output → right: `verdict_record_failed object_mismatch`, the job branch at the judged head, the goal at HEAD `active`; wrong: `stage_succeeded` and a verdict commit whose goal holds the planted bytes |
| an honest verdict commit read back | the read-back reads git's output in text mode or without stdin, so an object whose bytes hold a CR (a tree entry id with the byte 0x0d) or any object re-hashes to another name | a clone whose root tree holds an entry whose id has the byte 0x0d, reply PASS → right: `stage_succeeded` and the verdict commit at HEAD; wrong: `verdict_record_failed object_mismatch` on an honest build |
| the goal entry's mode in the verdict commit | the read-back checks only the names of blob, root tree and commit and which paths changed, not the goal entry's mode and id | a goal-record script that plants, under the name of the goal folder's tree, a tree holding the goal entry with mode 100755 → right: `verdict_record_failed object_mismatch`, the job branch at the judged head; wrong: `stage_succeeded` and an executable or link goal entry |
| the judged goal read after the judge | the verdict step reads the judged goal from the clone's object store again after the judge ran | a judge-time process that replaces the loose object of the judged goal blob with a goal for another branch, reply PASS → right: `stage_succeeded` and the goal at HEAD names the job branch; wrong: the goal at HEAD names the other branch |
| the launch-time move back | the launch check moves the ref without resetting the index and tree, or moves it without checking that the commit holds only the recorded goal | a lost verdict commit at HEAD with `pending.json` → right: the relaunch starts at the judged head with the `active` goal; wrong: `goal_not_active achieved`. `pending.json` whose `goal_sha256` does not match HEAD's goal → right: nothing moves and the file is removed; wrong: the branch is reset to the judged head |
| the branch move after the goal record | `update-ref` without the old value, or no second `symbolic-ref` check before it | a goal-record script that adds a commit to the job branch, or points HEAD at another branch, while it runs → right: `verdict_head_moved`, the job branch not at the verdict commit; wrong: `stage_succeeded`, the added commit lost, or the job branch moved while HEAD names the other branch |
| `pending.json` after the result was applied | the launch check rolls back any verdict commit `pending.json` names | `pending.json` names V, `job.goal_freeze.commit` is V and HEAD is V at a build launch → right: HEAD stays V and the file is removed; wrong: the branch is reset to the judged head, dropping the frozen commit |
| the lifecycle the verdict record keeps | the lifecycle fragment replaces the goal's lifecycle instead of being merged into it | a goal whose lifecycle holds `current_phase` and `turns_evaluated`, reply PASS → right: the achieved goal keeps both; wrong: both gone |

## Specification

<!-- for .decisions/issue-357.md; shape: plugins/flow/references/specification-journal-format.md -->

_Captured by specification-capture skill on 2026-12-04. Source: mixed (from-design: design-step.md in ~/.claude/plans/factory-1d, chosen option 1; extracted-from-issue: the acceptance criteria as map-design.md quotes them; user-confirmed: q-20261204T201627Z-66eed5, q-20261204T201628Z-c7a505, q-20261204T224639Z-eb858e, and on 2026-12-05 q-20261204T235306Z-44fb92 (the engine runs the verdict judge), q-20261204T235306Z-fb0524 (the notice keeps the escape rule), q-20261204T235307Z-71225e (P1 writes run 0.40 USD), q-20261205T033726Z-3516b9 (a build that changed the criteria on a job that needs approval builds again after the approval))._

### Non-goals

- No `bin/factory-gh` stand-in on the worker PATH and no `in/gh-facts.env`: factory mode reads its in/ files and makes only the allowed gh reads (user decision q-20261204T201628Z-c7a505).
- The engine does not push, create or edit a PR, post a review, a resolution marker or replies (1e, 1f). 1d writes `out/pr.md`, `out/review-body.md`, `out/replies.jsonl` and `out/resolution.md`, and the launcher checks the format of each after the stage.
- The engine does not write `in/pr-feedback.md`, `in/review-context.env` or `in/conflict-answers.md` (1f, 1g). 1d defines their format and the commands read them; tests and the P1 probe write them by hand.
- No ready summary (1g). `spec_changed_unapproved` is recorded in job.json for it.
- No row 52s fetch, snapshot or branch move (1g) and no gate-record invalidation (1e); 1d builds only the spec part of row 52s.
- No change to `worker_sandbox_settings` or its fingerprint, so no P16 re-run; worker attribution is added in `launch_settings`.
- No factory copy of any command, no new hook, no new sourced shell library (from-design, option 1).
- No change to the ordinary (off-mode) behaviour of any command, skill, hook or script, except that start, review and address print one line and stop when `flow.factory.enabled` is exactly `true` and the issue has a live factory job (nothing new is printed when it has none).
- No change to the table's precedence of review rows 29/29r over row 20b; phase 1f decides whether a person's exit from needs_human passes spec approval.
- No new build for a job that needs no approval when its build changed `## Factory criteria`: the change is recorded (`spec_changed_unapproved`, `criteria_unjudged`) and the job goes on to open_pr (design-step.md D-34). Review, rework and resolve changes of the criteria reach row 20b as before.
- No `testing.taskCompletionGate` pin (P2 did not show the gate blocking workers).
- No release, tag or version change; the flow version and the marketplace version stay as at origin/main.
- No change to any probe other than P1.
- The engine does not run a goal's verification commands after a build: its verdict judge reads the output the worker captured, and no later phase runs them (1e's gate records them as advisory; the only check the branch cannot change is the base-ref `gate.commands`). A PASS means the judge accepted the worker's evidence; a worker that misreports output or writes instructions to the judge into its bundle can get one, a permanent design residual. In factory mode `verdict.enabled` and `verdict.requireAllPass` are not read.

### Failure modes

- **Timeouts** — `context --mode` and `flow-ask-policy.sh` run the wrapper with no network call; a wrapper or Python start that does not finish within the fence or hook's own time limit gives no `FACTORY_MODE=on` line, which every reader treats as `halt` in a worker; the ask hook denies in shell and calls nothing, so it has no time limit to meet. The engine's post-stage checks run git under the existing bounded `_must` runner (_flow_factory_git.py); a git step that times out fails the stage (`stage_failed`, detail names the step), and rows 39/39d/43a apply. The P1 probe has one limit tuple (USD, turns, seconds) per run (design-step.md D-26: start 1,800 s, pr, review and address 900 s, writes 300 s and 12 turns); a run that hits one is `not_run` for its parts and makes `runs` no-go. The engine's verdict judge after a build stage runs under flow-judge.sh's own limit (`verdict.timeoutSeconds` from the main checkout and user settings, 5 to 600 s, default 300) and the launcher's limit of 600 + 60 s; either one fails the stage with `goal_not_achieved verdict=unavailable reason=exit=124` or `reason=launcher_timeout`, the goal stays `active`, and rows 39/43a apply. The goal-record call that moves the goal on a PASS has a 60 s limit and fails `verdict_record_failed timeout`. The judge has no USD cap per call; its `total_cost_usd` is charged to the job's build-stage cost and recorded in the result's `verdict` object, not in the worker session's `charged_usd`. In a worker the Stop hook takes the warn path whatever `stopHookEnforcement` says and never runs the evaluator, so a worker that stops with its goal `active` is neither blocked nor has its goal marked `failed`.
- **Partial failures** — A finalize commit that fails leaves the tree dirty: the stage fails with `finalize_failed <git error>`, and row 39d snapshots, resets and relaunches. Any exception in the post-stage checks fails the stage (`stage_checks_failed <type>`), never passes it. The risk check fails at two different moments with two results. At the spec check, the launcher runs it and writes `J/spec/risk.json`; a script that exits non-zero or prints no `RISK=` line fails the stage (`risk_check_failed exit=<n>` or `risk_check_failed no_risk_line`) and writes no risk.json, while `RISK=unknown` (including a `--settings-ref` that does not resolve) is a result and counts toward approval. At the row 13/14 decision, a spec_hash that cannot be computed or a missing or unreadable `J/spec/risk.json` raises FactUnavailable and the decision is Blocked with the fact named (the table's existing rule), so the job does not move on a half-recorded spec. A spec-approval notice is recorded in the outbox before job.json is written (the `parked_notices` order, _flow_factory_next.py:1807-1812); a failed outbox write fails the whole decision. In a P1 run where one command run fails, its parts are not_run and the other runs' parts stand. The verdict step runs after the finalize commit: when HEAD left the job branch or moved, or any path changed while the judge ran (the goal file and the journal included), the stage fails `verdict_head_moved` and the engine restores the goal file and the journal from HEAD; on a PASS the engine moves the goal in a copy under J, outside the clone, and builds the verdict commit from git objects, so when the goal record fails or times out, its output differs from the judged goal apart from the lifecycle (`goal_changed`), the commit cannot be made (signing included), or the objects read back from the clone's object store are not the ones the engine wrote (`object_mismatch`), the stage fails `verdict_record_failed <why>` with nothing in the clone moved, and row 39 resumes the stage; the branch moves only by a compare-and-swap from the judged head. When bringing the working tree to the verdict commit fails, the branch is moved back; if that move fails too, `J/verdict/pending.json` stays and the next build launch moves it back. In none of these is the goal achieved. When the launcher stops after the verdict commit and before the result, the next build launch drops that commit (it holds only the goal move, recorded in `J/verdict/pending.json`), and the build is judged again; a verdict commit whose result was applied (it is `job.goal_freeze.commit`) is never dropped; the judge's cost of such a lost run is charged from its reply file.
- **Invalid input** — A worker variable set by a repository env block without a live lease of that directive, or from a cwd outside the job's clone, gives `FACTORY_MODE=invalid`: ask policy `halt`, every changed fence prints `factory context invalid; stopping` and stops, the hook denies. With a worker variable set, a mode script that cannot start or prints anything but a `FACTORY_MODE=` line is read as invalid. A spec or open_pr stage that committed a path outside the allowed list fails (`stage_committed <paths>`); a staged rename counts both paths. An open_pr stage that changed the spec fails (`spec_changed_in_open_pr`). A stage that leaves the clone off the job branch fails (`branch_moved`); one that marks an index entry skip-worktree or assume-unchanged fails (`index_flags`); one that writes or changes an ignored config-loading file fails (`config_path_written`), except a file prepare's bootstrap made and listed with its sha256 (`J/bootstrap-config-loading.json`) and left unchanged; a journal blob over 1 MiB or a goal blob over 256 KiB fails (`blob_too_large`); a spec whose approval notice, with a 200-character marker line, would pass the outbox's 60,000-character limit fails (`spec_too_long`). A stage that leaves a tracked change hidden from `git status` by a forged index entry or untracked cache still fails (`tree_dirty`), because the engine compares the tree with HEAD through an index it builds itself. A spec stage that leaves the goal file fails (`tree_dirty <goal path>`); only the journal is allowed there. A first build stage that changed nothing outside the finalize paths since it began fails (`build_no_commits`), whatever the spec stage committed before it; a later build of the same job (after a redraft) is not held to that count, and fails `goal_not_active achieved` when its goal file at HEAD is still the one the earlier build froze. A launch whose clone holds a config-loading change is refused by 1c's pre-launch check (`worker_config_loading`), which 1d makes read through an engine-built index, so a forged index entry does not hide a tracked `CLAUDE.md` change from it; the reset before a fresh relaunch rebuilds the clone's index from HEAD first, so it restores such a file. A launch whose io folder's `out` is a link or not a folder is refused, and nothing outside the io folder is removed. A spec whose notice is not left unchanged by a second cleaning fails (`notice_unstable`). An open_pr stage on a job with no recorded spec_hash fails (`spec_hash_unrecorded`). A replies line whose body file is missing, a link, empty or over 65,536 bytes fails the rework stage (`replies_invalid line=<n>`). A `review-context.env` value without its shape (D-24) stops the fence with `FACTORY_INPUT_MISSING=review-context.env`. A review or rework stage whose command stopped early writes no `out/review-body.md` or `out/resolution.md` and fails (`review_body_missing`, `resolution_missing`). A spec or open_pr stage that committed code in a failed attempt still fails on the relaunch, because the committed-paths baseline is kept across relaunches. An `approve-spec` with fewer than 12 hex digits is refused by the existing parser (person.py:106); one that names an old hash, or a hash at HEAD that is not the hash whose notice was posted (`job.spec_hash`), is refused by row 15s (`spec_hash_old`), and for a gate-origin approval a head that is not H (`head_not_current`). An out/files.txt line that is absolute, holds `..` or NUL, or a file over its caps fails the spec stage (`files_txt_invalid line=<n>`). An out/pr.md that does not match the format fails open_pr (`pr_md_invalid <why>`). A settings value of the wrong type for `spec.maxRounds`, `specApproval` or `resolve.nonTrivial` reads as its default. `flow-question.sh add` without `--issue` in a worker exits 2. A build whose goal at HEAD is not `active` after the finalize commit (a worker-written `achieved` included) fails `goal_not_active <status>` and the judge is not called. A missing, linked, non-UTF-8, oversized or empty evidence file fails the build (`verdict_bundle_missing`, `verdict_bundle_invalid <why>`, `verdict_holdout_missing`, `verdict_holdout_invalid <why>`); a judge that exits non-zero is `goal_not_achieved verdict=unavailable reason=exit=<n>` whatever it printed; a judge reply with `is_error` true, no `### Overall:` line (a reply that is not a JSON object or has no string `.result` included) or over 4 MiB is `goal_not_achieved verdict=unavailable`, and so is a reply with more than one `### Overall:` line, or whose `### Overall: PASS` is not backed by exactly one PASS row per criterion in its Per-Criterion Verdict table, a row's verdict being its one cell that is exactly `PASS`, `FAIL` or `NEEDS-HUMAN-REVIEW` (a row with none or several is `reason=reply_shape`; a `|` inside a criterion does not move it). A build on a job with no recorded `spec_hash` or `spec_commit` fails `spec_hash_unrecorded`; recorded criteria whose hash is not `job.spec_hash` fail `verdict_spec_mismatch`, and an empty list `verdict_no_criteria`; the judge is not called. A build, review, rework or resolve stage on a job that needs spec approval and changed the spec fails `spec_too_long` or `notice_unstable` when the notice row 20b would post could not be posted whole.
- **Missing context** — No probe record, no interpreter, no jq, or a moved factory: `context --mode` prints `FACTORY_MODE=invalid` (exit 0) with the reason on stderr; in a worker this is `halt`. No worker variable set: `FACTORY_MODE=off` from the shell with no Python. A missing in/ file the factory path needs (issue.md, review-context.env, pr-feedback.md): the fence prints `FACTORY_INPUT_MISSING=<file>` and `factory context invalid; stopping`. A journal section without this job's marker at build or later fails the stage (`spec_marker_missing section=<heading>`). `flow.factory.enabled` unset or unreadable: the off-mode live-job guard does not run and prints nothing; enabled with no live job for the issue: nothing is printed. The status call refused or failing while enabled: `factory: unavailable (<reason>)` and the command goes on. A journal dir outside the main checkout: the spec stage fails `journal_dir_outside_checkout`. A `journal.dir` set only in the main checkout's local settings file: the spec stage fails with `spec_marker_missing section=## Specification journal=<path>` naming the path the engine read. A wrapper call whose working directory is inside a job clone (marked by `flow.factoryClone` in the clone's `.git/config`) does not read a probe record there: `FACTORY_REFUSED=job_clone`, or for `await` and `context --mode` the factory of `FLOW_FACTORY_MAIN`. No identity in the person's git config: `finalize_failed` naming git's error.

### Interface contracts

- `flow-factory.sh context --mode` prints exactly one line `FACTORY_MODE=on|off|invalid` and exits 0 for every outcome; on `invalid` the first failed check is named on stderr as `flow-factory.sh context: check failed: <check>`, with checks `variables`, `job_key`, `factory_dir`, `job`, `io`, `lease`, `worktree`, `toplevel`, `FLOW_FACTORY_JOB_KEY`, `FLOW_FACTORY_ISSUE`, `FLOW_FACTORY_BRANCH`, `FLOW_FACTORY_GOAL_ID`, or a wrapper refusal reason. `off` exactly when none of `FLOW_FACTORY_JOB`, `FLOW_FACTORY_DIRECTIVE`, `FLOW_FACTORY_IO` is set (`_flow_factory_caller.WORKER_VARS`).
- `bin/flow-ask-policy.sh` prints one of `attended`, `autonomous`, `halt`; `halt` only in a worker; exit 2 only outside a worker, with its existing meaning.
- `ASK_POLICY_BLOCK` output: `### Ask Policy`, `ASK_POLICY=<attended|autonomous|halt>`, and on halt one more line `factory context invalid; stopping`. `RESUME_QUESTIONS_BLOCK` on halt prints `ASK_POLICY=halt` and that line and no `STATE=`/`QUESTION=` line.
- `hooks/scripts/ask-policy.sh` in a worker: always `{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":<reason>}}`, exit 0, with the one fixed reason text of design-step.md D-05, and no call to any program.
- Changed fences branch three ways on the `flow-worker-mode.sh` output: `FACTORY_MODE=off` runs the ordinary path and prints nothing new; `FACTORY_MODE=on` prints that line first after any header; anything else prints `factory context invalid; stopping` and stops, except that with no worker variable set an empty or unreadable answer runs the ordinary path.
- New executed scripts: `bin/flow-worker-mode.sh` (no arguments; execs `flow-factory.sh context --mode`) and `bin/flow-live-job.sh <issue>` (prints nothing, the live-job stop line, or `factory: unavailable (<reason>)`). No new or changed fence text holds `flow-factory`, `_flow_factory` or `/factory`.
- `flow-review-exceptions.sh --base-oid <oid> --base-ref <name>` and `flow-pr-linked-issue.sh --linked-issue <n>`: passed only by the factory branch of a fence; the scripts read no environment override.
- Job marker line: `<!-- flow-factory job=<job key> -->` as the first non-blank line under `## Specification`, `## Factory criteria` and `## Design`. The spec stage writes all three, every run, and runs the design step every time, so `## Design` always has a body.
- spec_hash: 64 lower-case hex, sha256 of the text design-step.md D-07 defines; approvals name a prefix of at least 12.
- New job.json fields (schemas/v1/factory-job.schema.json, each nullable): `spec_hash` (64 hex), `spec_commit` (40 or 64 hex), `spec_risk` {intake, check, effective}, `spec_approval` {spec_hash, channel, at, head}, `spec_changed_unapproved` (boolean), `goal_freeze` {sha256, commit}, `spec_file` (string), `probe_scratch` (boolean, set only by the probe's scratch job), `criteria_unjudged` (40 or 64 hex: the last commit whose criteria the spec stage wrote, set by row 20 when a build changed the criteria on a job that needs no approval and the field is still null; no later build changes or clears it; design-step.md D-34).
- New settings keys under `flow.factory`: `spec.maxRounds` (integer >= 1, default 3), `specApproval` (`high`|`all`, default `high`), `resolve.nonTrivial` (`park`|`soft`, default `park`). Spec stage `allowedTools` default `["Bash","Read","Write","Glob","Grep","Skill"]`.
- out/pr.md and out/files.txt formats: design-step.md D-10 and D-11; `in/review-context.env` and `in/pr-feedback.md` formats: references/flow-factory.md (new).
- Post-stage failure details (launcher result `detail`): `branch_moved <head>`, `index_flags <paths>`, `finalize_failed <error>`, `tree_dirty <paths>` (with ` expected_journal=<path>` when a dirty `issue-<N>.md` is not the engine's journal path), `config_path_written <paths>`, `risk_check_failed exit=<n>` or `risk_check_failed no_risk_line`, `stage_committed <paths>`, `stage_checks_failed <type>`, `blob_too_large <path>`, `spec_marker_missing section=<h>` (with ` journal=<path>` when the journal blob is absent at HEAD), `design_empty`, `spec_too_long`, `notice_unstable`, `spec_hash_unrecorded`, `journal_dir_outside_checkout`, `files_txt_invalid line=<n>`, `files_txt_missing`, `pr_md_invalid <why>`, `pr_md_missing`, `spec_changed_in_open_pr`, `build_no_commits`, `goal_not_active <status>`, `goal_not_achieved verdict=<FAIL|NEEDS-HUMAN-REVIEW>`, `goal_not_achieved verdict=unavailable reason=<exit=<n>|launcher_timeout|is_error|no_overall|reply_too_large|reply_shape|input_refused>`, `verdict_spec_mismatch`, `verdict_no_criteria`, `verdict_bundle_missing`, `verdict_bundle_invalid <why>`, `verdict_holdout_missing`, `verdict_holdout_invalid <why>` (`<why>`: `link`, `not_regular`, `too_large`, `unreadable (<error>)`, `not_utf8`, and `no_criterion` or `empty`), `verdict_head_moved`, `verdict_record_failed <why>` (`timeout`, `goal_changed` when the recorded goal is not the judged one plus its lifecycle, or the first error line of the script or of git), `goal_branch_mismatch`, `review_body_missing`, `review_body_invalid`, `resolution_missing`, `resolution_invalid`, `replies_invalid line=<n>`.
- Engine git: every call runs with `GIT_NO_REPLACE_OBJECTS=1`.
- `in/review-context.env` is read by fences with a `while IFS='=' read -r` loop over the D-24 names, never sourced.
- Clone marker: `flow.factoryClone=issue-<N>` in a clone's `.git/config`, written by prepare; the wrapper's and the Python cwd lookups treat such a repository as having no factory (`FACTORY_REFUSED=job_clone` where a factory is required; await and `context --mode` then use `FLOW_FACTORY_MAIN`'s).
- out/replies.jsonl: one JSON object per line `{"comment_id": <positive integer>, "body_file": "replies/<name>"}`, the body file a regular file under out/replies/, UTF-8, at most 65,536 bytes, one or more non-blank lines; out/replies/ is removed with the rework files at every launch; out/review-body.md and out/resolution.md: UTF-8, at most 65,536 bytes, one or more non-blank lines.
- Finalize commit: `commit --only` of the allowed paths, with the identity and signing of the worker's own commits (`<jobs.gh_dir(io_dir)>/gitconfig`, written by `write_gh_config` on every launch), no trailer.
- `flow-factory.sh status --json --issue N` lists only that issue's job, with its `spec_file` and `spec_commit`; refusal lines and exits as `status` today.
- `flow-risk-check.sh --settings-ref <ref>` reads the project settings at `<ref>` for every setting it reads; output lines unchanged; a ref that does not resolve gives `STATE=unavailable` and `RISK=unknown`.
- Launch refusal `FACTORY_REFUSED=prompt_unfilled stage=<s> placeholder=<name>`, exit 5, `not_started_reason` `prompt_unfilled`. A config-loading file in the clone at launch keeps 1c's refusal `FACTORY_REFUSED=worker_config_loading ... path=<p>`. An io folder whose `out` is a link or not a folder is refused `FACTORY_REFUSED=out_dir_refused directive=<did> path=<io>/out reason=<why>`, exit 5, `launch_not_started` reason `out_dir_refused`.
- Allowed paths a stage may leave: spec, `<journal dir>/issue-N.md` only; every other stage, that path and `<runtime dir>/goals/<goal id>.goal.yaml`.
- `resume.prompt.md` gains three lines, each dropped when empty: one filled when the launcher removed out/ files before a resume (the files were removed and must be written again), one filled when `in/verdict-feedback.md` exists (the verdict judge did not pass the last attempt; its reply is in that file), and one filled when `in/stage-feedback.md` exists (the stage's commits since its start commit carry an attribution line or, for spec and open_pr, a path the stage may not commit; the file names the start commit and the flagged commits with their lines, or the paths the stage may not commit, and says how the worker rewrites its own commits; the engine does not change the branch). The fresh spec, build and open_pr prompts say to read `in/stage-feedback.md` first when it exists, and so does the factory mode of the resolve, address, review, start and pr commands.
- Build evidence files (design-step.md D-28): `out/verdict-bundle.md` (references/evidence-bundle-format.md shape, UTF-8, at most 262,144 bytes, one or more `## Criterion ` lines) and `out/verdict-holdout.md` (UTF-8, at most 65,536 bytes, one or more non-blank lines, `none` when holdout found nothing), removed at every build launch. The engine judges them with the criteria it reads from the marked `## Factory criteria` of the journal at `job.spec_commit` (every `- [ ]`, `- [x]` and `- [X]` item), runs `flow-judge.sh --judge verdict` from the main checkout, counts a PASS only from a reply of the shape references/verdict-output-format.md fixes, and on PASS alone moves the goal `active` → `achieved` with its own commit `chore(flow): record goal verdict for #N`, made from git objects with the worker's identity and signing and moved onto the job branch only from the judged head; goal_freeze names that commit and the sha256 of the goal file the engine wrote (the result's `verdict.commit` and `verdict.goal_sha256`), which the engine checked against the commit's blob before the branch moved, never read again from the clone's object store. The build result gains `verdict` `{overall: PASS|FAIL|NEEDS-HUMAN-REVIEW|unavailable, detail, charged_usd, criteria_changed, criteria_commit, judged_head, commit, goal_sha256}`, added to `$defs/result` in schemas/v1/factory-directive.schema.json; the judge's cost is charged as its own run (a `cost.runs` entry and a `charge` event with basis `verdict_judge`, a new value of `$defs/charge`'s `basis` enum in schemas/v1/factory-job.schema.json) to `cost.usd_total` and `cost.stage_usd.build`, so `flow-factory.sh rebuild` keeps it; one verdict call can take a build attempt above the stage budget. After a FAIL or NEEDS-HUMAN-REVIEW the next launch's `in/verdict-feedback.md` holds the judge's reply, quoted and capped at 65,536 bytes; a PASS, or a new build of the job, removes it. Every handler that records a spec_hash records `spec_commit` with it; rows 20b and 20c record both and post the spec-approval notice; row 20c's notice says that the build was judged against the criteria at `verdict.criteria_commit` and that after approval the job builds again and that build is judged against the approved criteria. In a worker (any of the three variables set) `flow-goal-stop.sh` allows every stop on the warn path and does not call `flow-goal-evaluator.sh`.
- Transition table, both copies (design-step.md D-34): new row 20c (from build, `stage_succeeded`, guard `spec_change_needs_approval` true and `build_criteria_changed` true, to `needs_spec_approval`, precedence 52, `resume_state` build; effects: goal_freeze from the build, the new spec_hash with its spec_commit, the spec-approval notice, fresh attempts); new fact `build_criteria_changed` (the marked criteria items, without their boxes, at the clone's HEAD when the pass runs differ from those at the result's `verdict.criteria_commit`; false when the result has no `verdict`); row 15's `resume_from` gains 20c; row 20 gains the effect "from build: record criteria_unjudged". Row 20b from a build applies only when the criteria items are unchanged. The build after a row-20c approval runs within what is left of the build-stage budget and pauses `stage_budget_exhausted` when nothing is left.
- Worker `--settings` file holds `"attribution": {"commit": "", "pr": ""}`.
- P1 record parts `factory_mode`, `gh_unanswered`, `commit_attribution` (over every commit P1's runs made), `pr_md`, `start_branch`, `start_goal` (the goal file in the working tree after the start run, tracked or not), `no_ask`, each `go|no-go|not_run|deferred` with a reason, and `leftover_paths` judged go or no-go against the paths a factory stage may leave; evidence `facts.json` field `plugin_tree`: lower-case hex sha256 of the five 40-hex tree ids `git rev-parse HEAD:plugins/flow/{bin,commands,hooks,skills,templates}` in that order, each followed by LF, in the repository that holds the copied plugin.

### Risk map

| Area | Plausible wrong version | Discriminating check |
|---|---|---|
| which variables mark a worker | the fast path and ask policy test only `FLOW_FACTORY_JOB` and `FLOW_FACTORY_DIRECTIVE`, as the wrapper does today | only `FLOW_FACTORY_IO=/x` set, repository settings `autonomous: false` → right: `flow-ask-policy.sh` prints `halt`, `context --mode` prints `FACTORY_MODE=invalid`; wrong: `attended` and `FACTORY_MODE=off` |
| context --mode job binding | the job is taken from the variables (or "the one writable live job") without the toplevel and lease checks | a live job issue-7 with lease for directive D, all eight variables set to its values, cwd the main checkout → right: `FACTORY_MODE=invalid`, stderr `check failed: toplevel`; wrong: `FACTORY_MODE=on`. Twin: cwd the clone, lease `revoked_at` set → right: invalid (`lease`); wrong: on |
| spec_hash input text | hashes the whole journal file, the working tree, keeps the capture date, or drops every line that starts like a capture line | commit A with the three marked sections; commit B = A plus one front-matter artifact appended and the Specification rewritten with the same body and a new capture date → right: hash(A) == hash(B), row 20 (no 20b); wrong: hashes differ. Twin: commit C = A plus a line `_Captured by x on 2026-12-05. The service stores passwords in plain text.` in `## Specification` → right: hash(C) != hash(A); wrong (drop every such line): equal. Twin: the working tree edited after commit A, not committed → right: the recorded hash equals hash(A) |
| approval hash comparison | compares with the hash recorded when the job first parked, or accepts any prefix length | job parks with hash H1, a redraft (row 16) gives H2 and a new park; `approve-spec --spec-hash <first 12 of H1>` → right: refused (row 15s, `spec_hash_old`), job stays; wrong: released into build. Twin: 11 hex digits of H2 → right: refused by the parser; wrong: released |
| allowed-paths check after a stage | counts only tracked changes, or matches the allowed journal path by a prefix: the stem (`issue-1` also matching `issue-12.md`) or the whole allowed path (`issue-1.md` also matching `issue-1.md.orig`) | job for issue 1 whose stage leaves `.decisions/issue-12.md` modified, or an untracked `notes.txt` → right: `stage_failed` with `tree_dirty .decisions/issue-12.md` (or `notes.txt`), then row 39d; wrong: finalize commits it and the stage succeeds. Twin: `.decisions/issue-1.md.orig` left → right: `tree_dirty .decisions/issue-1.md.orig` |
| who moves a build's goal to achieved | the worker's own `achieved` goal is accepted, as start.md's `GOAL_EVALUATE_BLOCK` would leave it | a build whose worker commits valid evidence files and leaves the goal `achieved`, judge stand-in set to PASS → right: `stage_failed` with `goal_not_active achieved` and no judge call; wrong: `stage_succeeded` |

## Stranger Test

PASS — 21 tasks reviewed. The plan (six waves; wave 6 is the lead's) went through eight critique rounds by three critics each (coverage, verification, safety). Every task names its files, approach, reuse search, red-first scenarios with sourced expected values, mutants and verification command. Plan files: ~/.claude/plans/factory-1d/plan.md, design-step.md, spec.md, goal-acs.json; the critiques and the planner's answers are in the same folder.
