---
issue: 358
created: '2026-12-15T10:28:38Z'
artifacts:
- type: escalation-asked
  captured_at: '2026-12-15T10:28:38Z'
  question_id: q-20261215T102835Z-c12afe
  blocking: 'yes'
  class: decision
  command: /flow:start 358 explore
  situation:
  - Issue 358 lists the gate criteria; the code and the 1d plan also defer to this
    phase the engine push
  - PR create and edit from out/pr.md
  - prelaunch_protected_failed
  - the protected-path Edit/Write deny
- type: escalation-asked
  captured_at: '2026-12-15T10:28:41Z'
  question_id: q-20261215T102839Z-3abbda
  blocking: 'yes'
  class: decision
  command: /flow:start 358 explore
  situation:
  - Criterion 2 says setup and status warn when gate.commands is empty
  - but no /flow:factory setup exists; the design builds setup in 1h.
- type: escalation-asked
  captured_at: '2026-12-15T10:28:45Z'
  question_id: q-20261215T102842Z-44d9fd
  blocking: 'yes'
  class: permission
  command: /flow:start 358 explore
  situation:
  - P1 stand_in and P15 engine_check/moved_ref were deferred to this phase. P1 runs
    cost 3.79-3.81 USD; 3.48 USD is left under the 48 USD cap. P15 needs no model
    but runs through flow-factory.sh probe
  - wh
- type: escalation-resolved
  captured_at: '2026-12-15T10:34:34Z'
  escalation_field: options
  outcome: Build all of it in this phase
  question_id: q-20261215T102835Z-c12afe
- type: escalation-resolved
  captured_at: '2026-12-15T10:34:35Z'
  escalation_field: options
  outcome: Status warns now; the setup warning goes into 1h's setup work
  question_id: q-20261215T102839Z-3abbda
- type: escalation-resolved
  captured_at: '2026-12-15T10:34:37Z'
  escalation_field: options
  outcome:
  - Approve P15 runs for this phase; raise the cap to 55 USD for one P1 run
  - asked again before it runs
  question_id: q-20261215T102842Z-44d9fd
- type: workflow-run
  captured_at: '2026-12-15T10:35:04Z'
  workflow: start-issue
  run_id: 2026-12-15T102456Z-issue-358
  status: active
- type: escalation-asked
  captured_at: '2026-12-15T11:58:22Z'
  question_id: q-20261215T115822Z-bac2b3
  blocking: 'yes'
  class: permission
  command: /flow:start 358 design step
  situation: 'Q1: Phase 1e builds the engine''s push and PR create. P1 is fixed as
    a stand-in run and cannot be go; 1d said P1 can be go only after a run where the
    engine creates the PR. One P1 run fits the 55 USD c'
- type: escalation-asked
  captured_at: '2026-12-15T11:58:23Z'
  question_id: q-20261215T115822Z-1b9a67
  blocking: 'yes'
  class: decision
  command: /flow:start 358 design step
  situation: 'Q2: Criterion 9 asks the ready summary to say the base gate commands
    are the only check the branch could not change. The ready summary is built in
    1g.'
- type: escalation-asked
  captured_at: '2026-12-15T11:58:23Z'
  question_id: q-20261215T115823Z-86fc61
  blocking: 'no'
  class: decision
  command: /flow:start 358 design step
  situation:
  - 'Q3: The design lists review carry-over in 1e'
  - but it needs review categories (1f) and the engine merge (1g).
- type: escalation-asked
  captured_at: '2026-12-15T11:58:24Z'
  question_id: q-20261215T115823Z-b90909
  blocking: soft
  class: permission
  command: /flow:start 358 design step
  situation:
  - 'Q4: P15 runs in the environment group. A run with --only P15 restamps the whole
    group with today''s tool versions and rewrites the recorded interpreter'
  - so P3
  - P7 and P11 would show stale.
- type: escalation-asked
  captured_at: '2026-12-15T11:58:24Z'
  question_id: q-20261215T115824Z-c506fb
  blocking: 'no'
  class: permission
  command: /flow:start 358 design step
  situation:
  - 'Q5: P3''s sandbox_push and sandbox_draft_pr parts were recorded under an older
    interpreter path'
  - so the record check fails for them.
- type: escalation-asked
  captured_at: '2026-12-15T11:58:25Z'
  question_id: q-20261215T115825Z-f12d38
  blocking: 'yes'
  class: decision
  command: /flow:start 358 design step
  situation:
  - 'Q6: Criterion 8: a high diff risk with no approval parks the job. The fact text
    in the transition table needs specApproval ''high'''
  - so under the stricter 'all' a high-risk diff would pass with no appro
- type: escalation-asked
  captured_at: '2026-12-15T11:58:26Z'
  question_id: q-20261215T115825Z-3574d6
  blocking: 'yes'
  class: decision
  command: /flow:start 358 design step
  situation:
  - 'Q7: The engine will post the PR body from the worker''s out/pr.md under the user''s
    gh login. Comments go through clean_post today'
  - which also cuts at 60
  - 000 characters and could remove the Closes line.
- type: escalation-asked
  captured_at: '2026-12-15T11:58:26Z'
  question_id: q-20261215T115826Z-dad495
  blocking: 'yes'
  class: decision
  command: /flow:start 358 design step
  situation: 'Q8: Gate commands are defined on the base branch but run code the worker
    wrote. The design says a cleaned environment and gives no default time limit.'
- type: escalation-resolved
  captured_at: '2026-12-15T12:20:32Z'
  escalation_field: options
  outcome:
  - 'Real draft PR in the sandbox repository: the probe pushes'
  - opens a draft PR
  - checks it
  - closes it and deletes the branch; P1 recorded as not a stand-in; evidence kept
    if later fixes are off P1's path
  question_id: q-20261215T115822Z-bac2b3
- type: escalation-resolved
  captured_at: '2026-12-15T12:20:33Z'
  escalation_field: options
  outcome:
  - 'Amend criterion 9: the PR body carries the sentence now'
  - the ready summary in 1g
  question_id: q-20261215T115822Z-1b9a67
- type: escalation-resolved
  captured_at: '2026-12-15T12:20:34Z'
  escalation_field: options
  outcome: Move carry-over to 1g
  question_id: q-20261215T115823Z-86fc61
- type: escalation-resolved
  captured_at: '2026-12-15T12:20:34Z'
  escalation_field: options
  outcome: 'Add a refusal: --only refuses when tool versions or interpreter moved;
    expect it to lead to a full --environment run (P3 reads from GitHub and does a
    dry-run push)'
  question_id: q-20261215T115823Z-b90909
- type: escalation-resolved
  captured_at: '2026-12-15T12:20:35Z'
  escalation_field: options
  outcome:
  - Re-run them in 1e after the push and PR code is final
  - if Q1 takes the sandbox option
  question_id: q-20261215T115824Z-c506fb
- type: escalation-resolved
  captured_at: '2026-12-15T12:20:36Z'
  escalation_field: options
  outcome:
  - Only an approval naming this head clears a high-risk diff
  - under either setting
  question_id: q-20261215T115825Z-f12d38
- type: escalation-resolved
  captured_at: '2026-12-15T12:20:36Z'
  escalation_field: options
  outcome:
  - Comment rules without the cut
  - plus breaking closing references to other issues
  question_id: q-20261215T115825Z-3574d6
- type: escalation-resolved
  captured_at: '2026-12-15T12:20:37Z'
  escalation_field: options
  outcome:
  - Worker sandbox
  - no per-command limit beyond the lease
  question_id: q-20261215T115826Z-dad495
- type: escalation-asked
  captured_at: '2026-12-15T14:41:22Z'
  question_id: q-20261215T144120Z-521819
  blocking: 'yes'
  class: decision
  command: /flow:start 358 plan
  situation:
  - 'QP-1: The --only refusal (Q4) was asked for the environment group. The P1 run
    uses probe --platform --only P1. If every group refused when tool versions moved'
  - P1 could run only as a full platform run
- type: escalation-asked
  captured_at: '2026-12-15T14:41:25Z'
  question_id: q-20261215T144122Z-7e045c
  blocking: 'yes'
  class: decision
  command: /flow:start 358 plan
  situation: 'QP-2: Gate commands have no per-command default limit (Q8 option 2);
    the gate directive needs a run limit. No source gives one.'
- type: escalation-resolved
  captured_at: '2026-12-15T14:49:04Z'
  escalation_field: options
  outcome: Environment group only; the P1 run restamps the platform group and the
    ask says five other platform probes stay stale
  question_id: q-20261215T144120Z-521819
- type: escalation-resolved
  captured_at: '2026-12-15T14:49:07Z'
  escalation_field: options
  outcome:
  - '7'
  - 200 s when gate.timeoutSeconds is unset; n x timeoutSeconds + 600 when it is set
  question_id: q-20261215T144122Z-7e045c
- type: escalation-asked
  captured_at: '2026-12-15T17:01:12Z'
  question_id: q-20261215T170111Z-400fe8
  blocking: 'yes'
  class: decision
  command: /flow:start 358 plan
  situation: 'Q-P4-1: 1e pushes worker commits for the first time. A worker commit
    message with a closing keyword for another issue (Fixes #9) reaches GitHub; PR
    body cleaning does not cover commit messages. No eng'
- type: escalation-asked
  captured_at: '2026-12-15T17:01:15Z'
  question_id: q-20261215T170113Z-884374
  blocking: 'no'
  class: decision
  command: /flow:start 358 plan
  situation:
  - 'Q-P5-1: The gate runs in the clone''s working tree. A worker can leave a git-ignored
    file (conftest.py'
  - .pth
  - tool config) that a gate command reads without naming it
  - changing the result while the PR
- type: escalation-resolved
  captured_at: '2026-12-15T17:58:01Z'
  escalation_field: options
  outcome: Record it as a residual risk and a PR body line; no check
  question_id: q-20261215T170111Z-400fe8
- type: escalation-resolved
  captured_at: '2026-12-15T17:58:02Z'
  escalation_field: options
  outcome: Accept as a residual risk beside RR[5]
  question_id: q-20261215T170113Z-884374
- type: escalation-asked
  captured_at: '2026-12-15T19:59:40Z'
  question_id: q-20261215T195939Z-664840
  blocking: 'yes'
  class: decision
  command: /flow:start 358 plan
  situation:
  - 'Q-WT: Gate commands run in the clone''s working tree'
  - which the worker can write. Rounds 5-8 each found a new way for a worker to change
    what a gate command runs without the change being in H or the PR
- type: escalation-asked
  captured_at: '2026-12-15T19:59:41Z'
  question_id: q-20261215T195940Z-745da3
  blocking: 'no'
  class: decision
  command: /flow:start 358 plan
  situation:
  - 'Q-P8-1: A leftover process could commit with an attribution line in the clone
    between two stages. The push check finds it and fails the stage'
  - but the relaunched worker is not told which commit
  - so re
- type: escalation-resolved
  captured_at: '2026-12-15T20:44:36Z'
  escalation_field: options
  outcome: Residual risk for the whole class
  question_id: q-20261215T195939Z-664840
- type: escalation-resolved
  captured_at: '2026-12-15T20:44:37Z'
  escalation_field: options
  outcome: No range check; record as a residual risk
  question_id: q-20261215T195940Z-745da3
- type: escalation-asked
  captured_at: '2026-12-15T22:08:32Z'
  question_id: q-20261215T220832Z-c167b5
  blocking: 'yes'
  class: decision
  command: /flow:start 358 plan round 10
  situation:
  - 'Q-R10: Plan critique reached round 10 (the stop-and-ask limit). Rounds 9 and
    10 found 2 P1 each'
  - all fixed; round 10's were path-matching edge cases (case-insensitive APFS
  - folder symlinks outside a f
- type: escalation-asked
  captured_at: '2026-12-15T22:08:33Z'
  question_id: q-20261215T220833Z-518627
  blocking: 'yes'
  class: decision
  command: /flow:start 358 plan round 10
  situation: 'QW-1: Criterion 4 says an untracked or ignored local settings file in
    the job clone is a violation. The gate and push now read committed content only;
    the launcher''s 1c check (SB-L13) still refuses su'
- type: escalation-asked
  captured_at: '2026-12-15T22:08:34Z'
  question_id: q-20261215T220833Z-fcab31
  blocking: 'no'
  class: decision
  command: /flow:start 358 plan round 10
  situation: 'QP9-1: The stage attribution check reads commit messages in the job
    clone; a leftover process could rewrite a commit object there so the check reads
    a clean copy while the push sends the real one.'
- type: escalation-asked
  captured_at: '2026-12-15T22:08:34Z'
  question_id: q-20261215T220834Z-85dd2c
  blocking: 'yes'
  class: decision
  command: /flow:start 358 plan round 10
  situation:
  - 'QP10-1: If the base branch has a protected folder as a symlink (.claude -> tools/claude-config)'
  - a branch can edit tools/claude-config/hooks/x.sh with no finding
  - and Claude Code loads it as a hook.
- type: escalation-asked
  captured_at: '2026-12-15T22:08:35Z'
  question_id: q-20261215T220835Z-dbd70f
  blocking: 'no'
  class: decision
  command: /flow:start 358 plan round 10
  situation: 'QP10-2: Gate command forms whose script is not protected: a glued short
    option (-cci/pytest.ini) and a NAME=value prefix (CONFIG=scripts/rc.sh).'
- type: escalation-asked
  captured_at: '2026-12-15T22:08:36Z'
  question_id: q-20261215T220835Z-f818c3
  blocking: 'no'
  class: decision
  command: /flow:start 358 plan round 10
  situation:
  - 'QP10-3: PR body cleaning breaks #M'
  - owner/repo#K and https issue URLs after a closing keyword. Whether GitHub honours
    http://
  - www.
  - no-scheme or GH-<n> forms is not known here.
- type: escalation-resolved
  captured_at: '2026-12-15T22:27:22Z'
  escalation_field: options
  outcome: Start building now; the build's tests-first scenarios and PR review rounds
    carry the remaining checking
  question_id: q-20261215T220832Z-c167b5
- type: escalation-resolved
  captured_at: '2026-12-15T22:27:23Z'
  escalation_field: options
  outcome: Keep the launcher check; amend criterion 4 to say the file is refused before
    any worker launches
  question_id: q-20261215T220833Z-518627
- type: escalation-resolved
  captured_at: '2026-12-15T22:27:24Z'
  escalation_field: options
  outcome: Keep it in the clone; widen the accepted between-stages residual risk
  question_id: q-20261215T220833Z-fcab31
- type: escalation-resolved
  captured_at: '2026-12-15T22:27:24Z'
  escalation_field: options
  outcome: Follow the link and protect the matching paths under its target
  question_id: q-20261215T220834Z-85dd2c
- type: escalation-resolved
  captured_at: '2026-12-15T22:27:25Z'
  escalation_field: options
  outcome: Name both in the residual-risk entry for unresolved script forms
  question_id: q-20261215T220835Z-dbd70f
- type: escalation-resolved
  captured_at: '2026-12-15T22:27:26Z'
  escalation_field: options
  outcome: State the limit in the closing-keyword residual-risk entry
  question_id: q-20261215T220835Z-f818c3
- type: escalation-asked
  captured_at: '2026-12-15T22:40:15Z'
  question_id: q-20261215T224014Z-5e30a8
  blocking: 'yes'
  class: permission
  command: /flow:start 358 issue edit
  situation:
  - Post the amended criteria 2
  - '4 and 9 to the #358 issue body and the phase 1e scope note as a comment'
  - text shown in chat.
- type: escalation-resolved
  captured_at: '2026-12-15T23:14:57Z'
  escalation_field: options
  outcome: Post both exactly as shown
  question_id: q-20261215T224014Z-5e30a8
- type: specification
  captured_at: '2026-12-15T23:16:26Z'
  by: specification-capture
  elements:
  - non-goals
  - failure-modes
  - interface-contracts
  - risk-map
- type: stranger-test
  captured_at: '2026-12-15T23:16:26Z'
  result: PASS
  task_count: 18
- type: goal-created
  captured_at: '2026-12-15T23:16:28Z'
  goal_id: issue-358
  source: start
- type: escalation-asked
  captured_at: '2026-12-16T02:22:47Z'
  question_id: q-20261216T022243Z-1d3b35
  blocking: 'yes'
  class: decision
  command: /flow:start 358 build wave 1
  situation:
  - 'Q-NUTF: AC24 says a non-UTF-8 path name does not fail a fresh relaunch reset.
    The W1-3 build found the plan''s reading wrong: macOS (APFS) refuses to create
    a file whose name holds byte 0xFF'
  - and the r
- type: escalation-resolved
  captured_at: '2026-12-16T07:57:18Z'
  escalation_field: options
  outcome:
  - 'Add a later task: the fresh reset maps this git error to a named refusal that
    parks the job'
  - with a scenario that commits such a name through the index; amend AC24's wording
    to say named refusal
  question_id: q-20261216T022243Z-1d3b35
- type: escalation-asked
  captured_at: '2026-12-16T07:59:44Z'
  question_id: q-20261216T075940Z-b4cfc8
  blocking: 'no'
  class: decision
  command: /flow:start 358 build wave 1
  situation:
  - 'Q-STOPKEEP: Since wave 1'
  - a test run stopped by Ctrl-C or TERM keeps its whole scratch folder
  - plugin copies included
  - and prints its path (before
  - it deleted everything). Nothing removes these folder
- type: escalation-resolved
  captured_at: '2026-12-16T08:05:54Z'
  escalation_field: options
  outcome:
  - Keep the test artifacts and scenario repositories
  - delete the plugin copies
  - print the path
  question_id: q-20261216T075940Z-b4cfc8
- type: goal-evaluation
  captured_at: '2026-12-16T09:11:14Z'
  goal_id: issue-358
  result: waiting_for_user
  reason: paused-during-build-waves
- type: escalation-asked
  captured_at: '2026-12-16T19:59:39Z'
  question_id: q-20261216T195937Z-8a0e21
  blocking: soft
  class: decision
  command: /flow:start 358 wave 2 merge
  situation: The goal Stop hook runs the trusted goal's 24 check commands with a 30
    s timeout that kills only the bash process; the test runs it started keep going
    without the test lock (seen during wave 2).
- type: escalation-asked
  captured_at: '2026-12-16T19:59:41Z'
  question_id: q-20261216T195940Z-9a8527
  blocking: soft
  class: decision
  command: /flow:start 358 wave 2 merge
  situation:
  - 'W2-5''s checkout_unwritable refusal is not parked like nested_repository: when
    next launches the job'
  - it restarts the unclaimed launch every pass (read from code; in 1e no stage launches
    through next).
- type: escalation-asked
  captured_at: '2026-12-16T19:59:43Z'
  question_id: q-20261216T195941Z-2394fa
  blocking: soft
  class: decision
  command: /flow:start 358 wave 2 merge
  situation:
  - W2-1's check_copy refuses only the plugin's default protected set
  - not the base's and user's protectedPaths or the scripts. The gate checks the full
    set at launch and gate time.
- type: escalation-resolved
  captured_at: '2026-12-17T00:20:46Z'
  escalation_field: options
  outcome:
  - 'Fix it in this PR: kill the whole process group on timeout'
  - with a test
  question_id: q-20261216T195937Z-8a0e21
- type: escalation-resolved
  captured_at: '2026-12-17T00:20:47Z'
  escalation_field: options
  outcome:
  - Add the park in this PR as a new task in a later wave (fact
  - rows
  - status line
  - scenarios)
  question_id: q-20261216T195940Z-9a8527
- type: escalation-resolved
  captured_at: '2026-12-17T00:20:48Z'
  escalation_field: options
  outcome: Keep the default set in check_copy and say in the docs that the gate checks
    the rest
  question_id: q-20261216T195941Z-2394fa
- type: escalation-asked
  captured_at: '2026-12-23T14:02:10Z'
  question_id: q-20261223T140210Z-941f82
  blocking: 'yes'
  class: permission
  command: /flow:start 358 W7-1 step 1
  situation:
  - Phase 1e is built and verified on the branch. Before the PR
  - 'the plan posts a scope note as a comment on #358 and edits three acceptance-criteria
    lines in the issue body (criteria 2'
  - '4'
  - 9)
  - as in ~/.c
- type: escalation-resolved
  captured_at: '2026-12-23T14:02:27Z'
  escalation_field: situation
  outcome:
  - 'withdrawn: Already done on 2026-12-16 under q-20261215T224014Z-5e30a8: criteria
    2'
  - '4'
  - 9 edited and scope note posted (comment 7753024050).
  question_id: q-20261223T140210Z-941f82
- type: design-decision
  captured_at: '2026-12-23T14:05:04Z'
  id: E-01
  decision: Where the code goes
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-23T14:05:04Z'
  id: E-02
  decision:
  - The protected check
  - the gate
  - the push and the post-stage path checks read the base and the job's commits in
    the main checkout
  - passed in by SHA
  category: architecture
  by: design step; q-20261215T220833Z-fcab31
- type: design-decision
  captured_at: '2026-12-23T14:05:05Z'
  id: E-03
  decision: Gate settings in view B through a new reader
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-23T14:05:05Z'
  id: E-04
  decision: '`gate_commands_missing` and the status warning'
  category: architecture
  by: design step; q-20261215T102839Z-3abbda
- type: design-decision
  captured_at: '2026-12-23T14:05:06Z'
  id: E-05
  decision: The sets and the matcher
  category: architecture
  by:
  - design step; q-20261215T220834Z-85dd2c
  - q-20261215T220835Z-dbd70f
- type: design-decision
  captured_at: '2026-12-23T14:05:06Z'
  id: E-06
  decision:
  - One protected check
  - over committed content only
  category: architecture
  by: design step; q-20261215T195939Z-664840
- type: design-decision
  captured_at: '2026-12-23T14:05:06Z'
  id: E-07
  decision: The goal file
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-23T14:05:07Z'
  id: E-08
  decision: The prelaunch check
  category: architecture
  by: design step; q-20261215T220833Z-518627
- type: design-decision
  captured_at: '2026-12-23T14:05:07Z'
  id: E-09
  decision: The gate directive
  category: architecture
  by:
  - design step; q-20261215T115826Z-dad495
  - q-20261215T144122Z-7e045c
- type: design-decision
  captured_at: '2026-12-23T14:05:08Z'
  id: E-10
  decision: The gate facts and the `gate` job field
  category: architecture
  by: design step; q-20261215T115825Z-f12d38
- type: design-decision
  captured_at: '2026-12-23T14:05:08Z'
  id: E-11
  decision: Row 23b's notice and the approval
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-23T14:05:09Z'
  id: E-12
  decision: One engine push function
  category: architecture
  by:
  - design step; q-20261215T195940Z-745da3
  - q-20261215T220833Z-fcab31
- type: design-decision
  captured_at: '2026-12-23T14:05:09Z'
  id: E-13
  decision:
  - '`prepush_protected_failed` is computed'
  - and checked twice
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-23T14:05:10Z'
  id: E-14
  decision: A test pins that no other engine push or branch write exists
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-23T14:05:10Z'
  id: E-15
  decision: PR create and edit from out/pr.md
  category: architecture
  by:
  - design step; q-20261215T115825Z-3574d6
  - q-20261215T220835Z-f818c3
- type: design-decision
  captured_at: '2026-12-23T14:05:10Z'
  id: E-16
  decision: Confirm-tier holds for the push and the PR write
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-23T14:05:11Z'
  id: E-17
  decision: Protected-path Edit deny rules in `--disallowedTools`
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-23T14:05:11Z'
  id: E-18
  decision: '`bootstrap.copy` refuses protected paths'
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-23T14:05:12Z'
  id: E-19
  decision:
  - Table
  - seam and witness
  category: architecture
  by: design step; q-20261215T115823Z-86fc61
- type: design-decision
  captured_at: '2026-12-23T14:05:12Z'
  id: E-20
  decision: P15 `engine_check` and `moved_ref`
  category: architecture
  by:
  - design step; q-20261215T115823Z-b90909
  - q-20261215T144120Z-521819
- type: design-decision
  captured_at: '2026-12-23T14:05:13Z'
  id: E-21
  decision: P1 `engine_pr`
  category: architecture
  by: design step; q-20261215T115822Z-bac2b3
- type: design-decision
  captured_at: '2026-12-23T14:05:13Z'
  id: E-22
  decision: When the paid and approved runs happen
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-23T14:05:14Z'
  id: E-23
  decision: Design and reference text
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-23T14:05:14Z'
  id: E-24
  decision: Tests and CI
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-23T14:05:15Z'
  id: E-25
  decision: 'The three open P3s from #357'
  category: architecture
  by: design step
- type: design-decision
  captured_at: '2026-12-23T14:05:15Z'
  id: E-26
  decision: Criterion amendments
  category: architecture
  by:
  - design step; q-20261215T102839Z-3abbda
  - q-20261215T115822Z-1b9a67
  - q-20261215T220833Z-518627
- type: design-decision
  captured_at: '2026-12-23T14:05:15Z'
  id: B1
  decision: W6-2's push pin keys its allowlist by file and function; effect_push and
    observe_intent left out (no such finding); module-level handler tables and a per-use
    function's own docstring pass
  category: test
  by: lead; plan W6-2 reconciliation
- type: design-decision
  captured_at: '2026-12-23T14:05:16Z'
  id: B2
  decision:
  - A released push writes pushed {sha} from git.py and then pushed {sha
  - intent} from next.py; a crash between the two leaves no push credit
  - so the person confirms again
  category: architecture
  by: lead; W5-1 deviation 1
- type: design-decision
  captured_at: '2026-12-23T14:05:16Z'
  id: B3
  decision: A held push is released only through the test seam in 1e; the person CLI
    confirm of a push intent comes with phase 1g (plan 1.3)
  category: scope
  by: lead; plan section 1.3
- type: escalation-asked
  captured_at: '2026-12-23T14:08:39Z'
  question_id: q-20261223T140839Z-c007e0
  blocking: 'yes'
  class: decision
  command: /flow:start 358 W7-2 step 1
  situation:
  - 'No macOS part count from 10 to 14 meets the 50-minute bound. e2e-factory-engine-launch.test.sh
    grew to 2912 s locally (main: 2015 s macOS CI)'
  - about 56 macOS minutes with setup in any part; on Linux i
- type: escalation-resolved
  captured_at: '2026-12-23T14:16:54Z'
  escalation_field: options
  outcome:
  - Split engine-launch into two files (the 1e LA scenarios move to a new file)
  - then recompute N
  question_id: q-20261223T140839Z-c007e0
- type: escalation-asked
  captured_at: '2026-12-23T15:58:53Z'
  question_id: q-20261223T155852Z-e227b7
  blocking: 'yes'
  class: decision
  command: /flow:start 358 W7-2 step 1
  situation:
  - After the engine-launch split
  - 'no macOS part count from 10 to 14 meets the bound: at N=14 every part is under
    50 minutes except the executors part'
  - 64.2 minutes (executors 52.7 plus 11.4 minutes of ot
- type: escalation-resolved
  captured_at: '2026-12-23T19:37:06Z'
  escalation_field: options
  outcome: Use 17 macOS parts
  question_id: q-20261223T155852Z-e227b7
- type: escalation-asked
  captured_at: '2026-12-23T19:40:01Z'
  question_id: q-20261223T194001Z-2b3706
  blocking: 'yes'
  class: permission
  command: /flow:start 358 W7-2 step 4
  situation:
  - 'Branch feature/issue-358-factory-gate is pushed at acb34476. The PR title is
    ''feat(flow): factory phase 1e'
  - a gate the branch cannot change and the engine push (#358)' and the body is ~/flow-s1-work/1
- type: escalation-resolved
  captured_at: '2026-12-23T19:41:47Z'
  escalation_field: options
  outcome: Open the PR with this title and body exactly as shown
  question_id: q-20261223T194001Z-2b3706
- type: escalation-asked
  captured_at: '2026-12-24T01:22:00Z'
  question_id: q-20261224T012200Z-72b909
  blocking: soft
  class: decision
  command: 'PR #389 review round 1 fix'
  situation:
  - The round-1 gate fix makes every added or changed submodule pointer anywhere in
    the branch a protected-check finding
  - so a branch that bumps a submodule stops for a person (needs_human). Symlinks
    that
- type: escalation-resolved
  captured_at: '2026-12-24T07:19:11Z'
  escalation_field: options
  outcome:
  - 'Only at protected paths: a submodule change stops the job only at or above a
    protected or config-loading path'
  - as before; a submodule's own CLAUDE.md is named as a residual risk
  question_id: q-20261224T012200Z-72b909
- type: escalation-asked
  captured_at: '2026-12-24T12:42:23Z'
  question_id: q-20261224T124220Z-3ac46d
  blocking: soft
  class: decision
  command: /flow:start 358 (CI part 16 failure)
  situation:
  - 'Linux CI part 16 failed in S16 of e2e-factory-engine-schema: printf into grep
    -q'
  - grep exits at the first match
  - printf gets a broken pipe
  - and the runner's pipefail fails the check. Fixed in 11200838
- type: escalation-resolved
  captured_at: '2026-12-25T18:02:22Z'
  escalation_field: options
  outcome:
  - Fix all 130 other sites in this PR with the same rewrite
  - and add a check in an existing lint test that fails on any new pipe into grep
    -q
  question_id: q-20261224T124220Z-3ac46d
- type: escalation-asked
  captured_at: '2026-12-26T15:07:24Z'
  question_id: q-20261226T150724Z-98ca5e
  blocking: soft
  class: decision
  command: flow:start
  situation:
  - CI on 9499b6ef passed every part
  - but Linux part 3 (e2e-factory-executors alone) took 30.8 minutes against its 30.5-minute
    limit. The test file itself took 1826 s. The same file took 25m50s on the pre
- type: escalation-resolved
  captured_at: '2026-12-26T15:42:09Z'
  escalation_field: options
  outcome:
  - Wait for the CI run on 1afa8ac3; if part 3 is over 30.5 minutes again
  - split e2e-factory-executors into two files
  question_id: q-20261226T150724Z-98ca5e
- type: escalation-asked
  captured_at: '2026-12-26T17:07:27Z'
  question_id: q-20261226T170727Z-fdebf2
  blocking: 'yes'
  class: permission
  command: flow:start
  situation:
  - 'Review of PR #389 has converged (round 5 found no P1 or P2)'
  - CI passed within its time limits
  - and no more plugin changes are planned. Section 6 run R1 is next
  - bound to C15 = 167a10fe.
- type: escalation-resolved
  captured_at: '2026-12-26T17:08:47Z'
  escalation_field: options
  outcome:
  - 'Run both now: flow-factory.sh probe --environment --only P15'
  - 'and on the expected only_versions_moved refusal a full probe --environment (P3''s
    origin part: git ls-remote'
  - a shallow fetch and a git push --dry-run against the main checkout's origin; P7
  - P11
  - P15). No model cost.
  question_id: q-20261226T170727Z-fdebf2
- type: escalation-asked
  captured_at: '2026-12-26T17:09:26Z'
  question_id: q-20261226T170926Z-22e09d
  blocking: 'yes'
  class: decision
  command: flow:start
  situation:
  - R1's probe --environment --only P15 was refused with interpreter_rerecord_needs_terminal.
    The wrapper now picks uv's python3.14 (~/.local/share/uv/python/cpython-3.14.7-macos-aarch64-none)
  - first on P
- type: escalation-resolved
  captured_at: '2026-12-26T20:37:33Z'
  escalation_field: options
  outcome:
  - I run it with pyenv's python first on PATH
  - so the recorded interpreter matches and no terminal is needed
  question_id: q-20261226T170926Z-22e09d
- type: escalation-asked
  captured_at: '2026-12-26T20:39:29Z'
  question_id: q-20261226T203926Z-9b3732
  blocking: 'yes'
  class: permission
  command: flow:start
  situation:
  - R1 ran (probe --environment from .worktrees/issue-358 at 7a4548b5
  - 'pyenv first on PATH): P15 go with engine_check and moved_ref go and stand_in
    false; P7 and P11 go; but P3 went from go to not_run'
  - be
- type: escalation-resolved
  captured_at: '2026-12-26T20:42:15Z'
  escalation_field: options
  outcome:
  - Run probe --environment again now from ~/flow-s1-work/1e/wt-probe at the branch
    head (same plugin tree)
  - pyenv first on PATH
  - so P3's worker token check runs with your Keychain item; then export and commit.
    No model cost; the token check sends three writes built to be refused (403) to
    synaptiai/synapti-marketplace
  - as on 2026-12-03.
  question_id: q-20261226T203926Z-9b3732
- type: escalation-asked
  captured_at: '2026-12-26T22:33:25Z'
  question_id: q-20261226T223325Z-2c98d4
  blocking: 'yes'
  class: permission
  command: flow:start
  situation: Probe R1 is done and pushed (da7681b4); the record-reading tests passed
    on it. R2 re-records P3's sandbox_push and sandbox_draft_pr and P6 in danielbentes/flow-factory-sandbox.
- type: escalation-resolved
  captured_at: '2026-12-26T23:53:33Z'
  escalation_field: options
  outcome:
  - 'Run now: flow-factory.sh probe --github-write --sandbox danielbentes/flow-factory-sandbox.
    It pushes a probe branch and opens a draft PR in the sandbox'
  - then makes P6's writes on that PR (a COMMENT review
  - an APPROVE and a REQUEST_CHANGES that GitHub refuses
  - a marker comment
  - gh pr ready and its undo). No model cost.
  question_id: q-20261226T223325Z-2c98d4
- type: escalation-asked
  captured_at: '2026-12-27T01:33:20Z'
  question_id: q-20261227T013319Z-0c4e7e
  blocking: 'yes'
  class: permission
  command: flow:start
  situation:
  - R1 and R2 are done and pushed (85465db5). R3 runs probe --platform --only P1
  - which reserves 6.90 USD; the live cap is 48 USD with 44.516995 spent
  - so the cap must go to 55 first
  - by a command the use
- type: escalation-resolved
  captured_at: '2026-12-27T09:50:59Z'
  escalation_field: options
  outcome:
  - Raise the cap to 55 (user runs the shown command)
  - 'then run P1 now from the outside worktree: engine pushes a branch and opens a
    draft PR in the sandbox'
  - then closes the PR and deletes the branch (the delete cannot be undone); restamps
    the platform group.
  question_id: q-20261227T013319Z-0c4e7e
- type: escalation-asked
  captured_at: '2026-12-27T09:51:43Z'
  question_id: q-20261227T095143Z-b7ad0f
  blocking: 'yes'
  class: permission
  command: flow:start
  situation:
  - 'R3 (P1) ran twice at 144bfa00 and printed not_run with cap_usd 48 and spent 44.516995:
    the cap raise to 55 has not reached the live record'
  - so P1's 6.90 USD reservation does not fit. Nothing was spent
- type: escalation-resolved
  captured_at: '2026-12-27T09:52:43Z'
  escalation_field: options
  outcome:
  - The lead runs the shown cap-raise command once
  - writing only spend.cap_usd=55 in the main checkout's factory record
  - then runs P1
  question_id: q-20261227T095143Z-b7ad0f
- type: escalation-asked
  captured_at: '2026-12-27T13:18:20Z'
  question_id: q-20261227T131819Z-7cf22c
  blocking: soft
  class: decision
  command: flow:start
  situation:
  - 'Two rules were set during review fixes without asking: (1) a branch that adds
    or changes a symlink reaching outside the repository is a protected finding'
  - so the job stops for a person (needs_human);
- type: escalation-resolved
  captured_at: '2026-12-27T13:37:54Z'
  escalation_field: options
  outcome: Keep both rules as built
  question_id: q-20261227T131819Z-7cf22c
- type: escalation-asked
  captured_at: '2026-12-27T13:39:17Z'
  question_id: q-20261227T133916Z-db506c
  blocking: soft
  class: permission
  command: flow:start
  situation:
  - 'PR #389 body update (probe runs done'
  - final test counts
  - the symlink and push-limit decision
  - the unchecked closing-reference limit) and a round-4 P3 listing comment are drafted
    in the scratchpad.
- type: escalation-resolved
  captured_at: '2026-12-27T14:32:06Z'
  escalation_field: options
  outcome: Post both as shown
  question_id: q-20261227T133916Z-db506c
- type: goal-evaluation
  captured_at: '2026-12-27T14:32:34Z'
  goal_id: issue-358
  result: active
  reason: resumed after review and probe runs
- type: goal-evaluation
  captured_at: '2026-12-27T16:03:41Z'
  goal_id: issue-358
  result: active
  evidence_bundle: .flow/runs/2026-12-15T102456Z-issue-358
  failures: none
- type: escalation-asked
  captured_at: '2026-12-27T16:03:42Z'
  question_id: q-20261227T160341Z-004778
  blocking: 'yes'
  class: permission
  command: flow:goal
  situation:
  - 'Goal issue-358: all 24 verification commands exit 0 at 6c352dbb (AC11 after CI
    finished); CI on 16b02ba9 is green. One non-goal is not met as worded: it allows
    one P15 run'
  - one GitHub-write run and on
- type: goal-evaluation
  captured_at: '2026-12-27T17:13:45Z'
  goal_id: issue-358
  result: achieved
  reason: user confirmed after all 24 checks passed
- type: escalation-resolved
  captured_at: '2026-12-27T17:13:53Z'
  escalation_field: options
  outcome: Confirm achieved
  question_id: q-20261227T160341Z-004778
- type: escalation-asked
  captured_at: '2026-12-27T18:52:46Z'
  question_id: q-20261227T185246Z-0ba9ea
  blocking: 'yes'
  class: permission
  command: flow:merge
  situation:
  - 'PR #389 in synaptiai/synapti-marketplace: 42 checks passed'
  - 0 failed (Proof skipped); mergeable
  - no conflicts; finding ledger ok; goal issue-358 achieved; no approving review;
    main requires no checks.
- type: escalation-resolved
  captured_at: '2026-12-27T19:26:53Z'
  escalation_field: options
  outcome:
  - Fix the body
  - then squash merge and delete the branch
  question_id: q-20261227T185246Z-0ba9ea
---

## Design

<!-- for .decisions/issue-358.md; condensed from ~/.claude/plans/factory-1e/design-step.md, which keeps the line citations and the experiment records -->

Read on 2026-12-15 in the worktree `.worktrees/issue-358` at 21aec64c (origin/main 9e8536f5, the #357 post-merge journal 5c67601c and the #358 start journal), read only; the branch head c5316a2b differs from it only in `.decisions/issue-358.md`. No test, probe, engine, hook, claude, srt, gh or network call was run. Paths are relative to `plugins/flow/` unless they start with `docs/` or `.decisions/`. Binding inputs: the twelve criteria and two P15 items of #358; the five maps in `~/.claude/plans/factory-1e`; and the user's answers recorded in this journal: q-20261215T102835Z-c12afe (scope), q-20261215T102839Z-3abbda (status warns now, setup in 1h), q-20261215T102842Z-44d9fd (probe runs and the 55 USD cap), Q1-Q8 (q-20261215T115822Z-bac2b3, q-20261215T115822Z-1b9a67, q-20261215T115823Z-86fc61, q-20261215T115823Z-b90909, q-20261215T115824Z-c506fb, q-20261215T115825Z-f12d38, q-20261215T115825Z-3574d6, q-20261215T115826Z-dad495), q-20261215T144120Z-521819 and q-20261215T144122Z-7e045c (the `--only` refusal and the gate's run limit), q-20261215T170111Z-400fe8 (commit-message closing keywords), q-20261215T195939Z-664840 (the working tree is a residual risk; checks read committed content only), q-20261215T195940Z-745da3 (no attribution check at the push), q-20261215T220833Z-518627 (the launcher's 1c check kept; criterion 4 amended), q-20261215T220833Z-fcab31 (the stage-end attribution check stays in the clone), q-20261215T220834Z-85dd2c (symlinked protected folders at B followed), q-20261215T220835Z-dbd70f (glued short options and `NAME=value` prefixes a residual risk), q-20261215T220835Z-f818c3 (other closing-reference forms a residual risk) and q-20261215T220832Z-c167b5 (start building). The epic's rule: the full suite runs in CI on the pushed branch and is green before merge; locally only changed test files run, one at a time.

### Risky files and their callers

- `bin/_flow_factory_next.py`: `JobPass.built` (the 1e fact callables), `clone_facts`, `confirm_writes`, `spec_fact` (the wait-on-unreadable pattern), `approval_problem`, `apply` and its catch tuple, `keep_kill`, `kill_current`, `directive_check`, the pending reader, `effect_hold`, `effect_write`, `launch_due`, `Pass.sync`. Callers: `flow-factory.sh next`, the runner, the interactive executor and every e2e-factory test that drives `next`.
- `bin/_flow_factory_table.py`: `_UNBUILT["1e"]`, the `prepush_protected_failed` provider, `SEAM_BUILT`, `set_seam`, `choose` (blocks on the first unbuilt fact; the push branch), the `('deferred','1e')` effect list. Callers: `next`, `engine_under_test.py`, witness.py, engine-table, engine, engine-next.
- `bin/_flow_factory_launch.py`: `DISALLOWED_BASH`, `worker_command`, `launch_settings`, `config_loading`, `prelaunch_config_loading` (callers: `_sandbox_checks`, prepare on a reused clone, prepare's rerunOn path, P16's hook-check part), `_built_index_env`, `ignored_config_loading`, `cmd_launch`, `_sandbox_checks`, `run_prepare`, the open_pr check, `_risk_check`.
- `bin/_flow_factory_git.py`: `ORIGIN_CREDENTIAL`, `git_env`, `git_argv`, `config_changed`, `git`, `ignore_lines`, `allowed_paths`, `committed_paths`, `finalize`, `reset_and_clean`, `copy_refs_to_main`, `fetch_origin`, `fetch_into_clone`. No `git push` today.
- `bin/_flow_factory_github.py`: `KINDS`, `marker`, `escape_ticks`, `clean_post`, `_target`, `_write_intent`, `record_job_intent`, `_look`, `_run`, `run_literal`, `drop_intent`. Callers: `Pass.drain`, `effect_write`.
- `bin/_flow_factory_tiers.py` (`fetch_base`, `read_at`, `bootstrap_settings`, `_covered`, `confirm_writes`), `bin/_flow_factory_jobs.py` (`store_pending`, `drop_pending`), `bin/_flow_factory.py` (the probes: `verify_record`, `merge_group`, `probe_p15`, `probe_p1`, `P15_FALLBACKS`, `P1_FALLBACKS`, `CONFIG_LOADING_PATTERNS`, `worker_sandbox_settings` and its fingerprint).
- Schemas (`factory-job`, `factory-outbox`, `factory-directive`, `factory-probes`, `schema.json`, `settings.json`), `bin/flow-risk-check.sh`, `person.py` `cmd_status`, `prepare.py` `check_copy` and `_run_commands`, `spec.py` `read_pr_md`, `issue.py` `CLOSING`.
- Test fixtures: the claude stand-in's `file_disallowed`, the srt stand-in, `engine_under_test.py`.

The shipped engine launches nothing in 1e: every `launch_due` pair reads `cost_cap_reached` (1g), and `choose` blocks on the first unbuilt fact it reads before any guard. The gate's `stage_succeeded` pair reads the 1f review facts, and the held-push release pairs read `pending_undo_ready` (1g). So every 1e behaviour behind a launch or those pairs is shown through `tests/fixtures/factory/engine_under_test.py` with the later facts supplied as seam values; the probes call the protected check, the gate run and the push and PR step as plain functions.

### Options

1. **Smallest change inside the existing structure.** One new module, `bin/_flow_factory_gate.py` (named in design `new_files`), holds the protected check, the gate settings view and the gate run. The push is one function in `_flow_factory_git.py`. The PR create and edit are two new outbox kinds in `_flow_factory_github.py`, so they get the existing record, look-first, tier and run steps. The six 1e facts become built caller facts in `JobPass.built`; `prepush_protected_failed` gets a `Context` member like `confirm_writes`. The gate is an engine directive run in the launcher process with a heartbeat, as prepare is. The table evaluator, `references/factory-transitions.json` (except one meaning text, E-23) and the worker sandbox settings do not change. 1f and 1g facts stay unbuilt, and tests supply them through the seam.
2. **Lazy evaluation in `choose`.** Evaluate rows in precedence order and block only when a row that is reached reads an unbuilt fact. Gate rows 25, 25e, 25f, 24 and 23b (precedence 50-54) come before the rows that read the 1f facts (55-58), so a gate failure could route without a seam. Cost: it changes the evaluator semantics that engine-table TB2, TB8b, TB15 and TB17 pin, and it gains nothing in the shipped engine, because `launch_due` still blocks on `cost_cap_reached`, so no gate ever runs until 1g.
3. **The push as an outbox item too.** Give the outbox a git runner so that row 21's push, PR create and PR edit are three items drained in order. Cost: the outbox today runs gh literals only (`_run` :881, map-engine §0.8), its look-first is by comment marker, and a push needs a protected check that has to run in the same process right before git runs. Splitting the push into a stored item adds a second place that would have to run the check.

### Chosen

Option 1. It meets the twelve criteria, the two P15 items and the user-added items with one new module and two new outbox kinds, keeps one place that runs `git push`, and leaves the evaluator unchanged. Option 2 is rejected because the shipped engine stays blocked on `cost_cap_reached` either way. Option 3 is rejected because the push has to run its check in the same function right before git runs (E-12), which a stored item would move away from the push.

### Decisions settled in this step

Each decision names its reason. "Inferred" means no source gives the value and the reason is this step's.

- **E-01 Where the code goes.** New `bin/_flow_factory_match.py` (standard library only): `path_matches`. New `bin/_flow_factory_gate.py`: `PROTECTED_DEFAULT`, `protected_sets`, `protected_violations`, `prelaunch_check`, `gate_definition`, `gate_run` and the record writer. `_flow_factory_git.py`: `main_view`, `copy_head` and `push_job_branch`, the only engine `git push`. `_flow_factory_github.py`: kinds `pr_create` and `pr_edit` and `run_recorded`. New `bin/_flow_factory_pr_text.py` (standard library only): the worker-text cleaning github.py imports, with a command-line entry that the new `bin/flow-pr-text-length.sh` runs. `_flow_factory_tiers.py`: `gate_settings`. `_flow_factory_next.py`: the fact callables, effect handlers, `StageFails` and `Context.prepush`. `_flow_factory_launch.py`: the gate directive, the out/pr.md copy, the deny rules and the rebuilt `prelaunch_config_loading`. The gate module and launch.py and prepare.py import each other as `import ... as` and read names at call time, never `from ... import`; git.py imports the gate module inside `push_job_branch` only. Reason: design `new_files` names the gate module; the rest sits beside the helpers it reuses.
- **E-02 The protected check, the gate, the push and the post-stage path checks read the base and the job's commits in the main checkout, passed in by SHA.** The clone's objects, refs and index are worker-writable, and a rewritten commit-graph made `merge-base` print a worker commit (local experiment, git 2.56.1). `fgit.main_view(fdir, job, paths, base_sha=None, head_ref=None, lock=None)`: (1) with no `base_sha`, fetch origin's base into the main checkout; with one, fetch nothing and check it names a commit there (`next` passes the result of `JobPass.tiers()`'s one base fetch per job per pass; the launcher passes its own B for a worker; the gate's re-check passes its first B); a job with a PR also gets a separate fetch of its branch, used only by `gate_at_head`; (2) B = `refs/remotes/origin/<base>^{commit}`; (3) the clone config comparison, whose difference is a `clone_config` finding with no git run in the clone; (4) `fetch <clone> +HEAD:<head_ref>` into the main checkout (default `refs/flow-factory/issue-N/head`), H = that ref; the fetch hashes what it receives, so a forged loose object fails the copy, and a second copy that transfers nothing still reads the true history in the main checkout (experiment recorded in fixes-p4.md); (5) `fetch_into_clone` for the next worker. Steps 3-4 are `fgit.copy_head`, holding a given `lock` around the copy and the read of H only. A failed fetch, unresolved base or failed copy is "cannot check", never "no change". Every engine git command also runs with `-c core.commitGraph=false`, `-c advice.graftFileDeprecated=false` and `GIT_GRAFT_FILE=<F>/git/empty-grafts`. The three launch.py callers of `committed_paths` (stage feedback text, `stage_committed`, `build_no_commits`) first call `copy_head` and then diff `<start>..<H>` in the main checkout; a `clone_config` finding there is raised as `fgit.CloneConfigChanged`. The other stage-end checks (the attribution lines of the stage's commits, index flags, `finalize`, the goal file `_build_outputs` reads) still read the clone, as in 1d (q-20261215T220833Z-fcab31). Reason: design gate item 1, P15 `moved_ref`, and a parent forgery that a list of known files would only partly close.
- **E-03 Gate settings in view B through a new reader.** `ftiers.gate_settings(paths, base_sha)` reads `.claude/settings.flow.json` at B in the main checkout plus the user file, never the main checkout's local file or the clone. `gate.commands`: base list then user list, later duplicates dropped; `gate.timeoutSeconds`: the larger, no default (unset means no per-command limit, only the directive's run limit; set means each command's limit, enforced on its process group); `protectedPaths`: union, default `[]`. Returns `{commands, timeout_seconds, protected_paths, blob, problem}`, `problem` None, `absent` (no file at B) or `unreadable <why>` (ref unresolved, not a regular blob, not JSON, a wrong type, or a `protectedPaths` entry holding a comma, whitespace, a parenthesis or a leading `-`, or empty, starting with `/` or `./`, ending with `/`, or holding a `.` or `..` segment). An unreadable file never shrinks the protected set: `protected_sets` raises `CannotCheck`; the same for `BootstrapUnreadable`. `bootstrap_settings(paths, base, at=None)` gains `at` so both halves of the protected set are read at one B. Schema: object `gate` (`commands`, `timeoutSeconds` 1-86,400) and `protectedPaths` under `flow.factory`; `authPaths` is 1f. Reason: `cascade-resolve.sh --repo-settings-ref` also reads the local file and is first-wins, which breaks "never a local file" and "union".
- **E-04 `gate_commands_missing` and the status warning.** True when the command list is empty or the settings at B cannot be read; the gate runs nothing and row 25e parks. `flow-factory.sh status` prints `WARN gate_commands_missing base=<base> ref=<B12>` (or `ref=none`) for each distinct base of a non-terminal job and for the branch `refs/remotes/origin/HEAD` names when it exists, with no fetch, in the default and `--json` outputs only. Reason: q-20261215T102839Z-3abbda; setup's warning is built with setup in 1h.
- **E-05 The sets and the matcher.**
  - Plugin default `PROTECTED_DEFAULT`: `.claude/**`, `.mcp.json`, `**/CLAUDE.md`, `**/CLAUDE.local.md`, `AGENTS.md`, `.flow/workflows/**`, `.flow/triggers/**`, `.github/workflows/**`, `.github/actions/**`, `CODEOWNERS`, `.github/CODEOWNERS`, `docs/CODEOWNERS`, `<runtime dir>/goals/**`. Config-loading set: `ff.CONFIG_LOADING_PATTERNS`, matched through `path_matches`.
  - Scripts: each of `gate.commands` and `bootstrap.commands` is split with `shlex` in posix punctuation mode, so `a;b`, `a&&b` and `a|b` split at the operator. Each word, and the value part of a word that starts with `--` and holds `=`, with a leading `./` removed and empty and `.` components dropped (never `normpath`), is a script path when it, or a folder above it, names a non-tree entry (blob of mode 100644, 100755 or 120000, or gitlink) at B or at H; the script path and each folder above it (as an exact path) are protected. All lookups and comparisons are made after NFC and `casefold()` on both sides, as exact strings. A word naming a folder is not a script path, so `pytest tests/` protects nothing below `tests/`. Not resolved, and named in design residual risks beside RR[5]: a script after a `cd`, inside a quoted `bash -c`, a word with a `..` component, a word holding a shell pattern or a variable, and a glued short option (`pytest -cci/pytest.ini`) or `NAME=value` prefix (`CONFIG=scripts/rc.sh pytest`), which are looked up whole (q-20261215T220835Z-dbd70f). Shell patterns are not matched against the trees, since `pytest tests/test_*.py` would otherwise protect every test file. Reason: criterion 3 names "the scripts the gate runs", and a base command may name a script the branch adds.
  - Symlinks and gitlinks: a changed entry of mode 120000 or 160000 is a violation at a protected or config-loading path, at a parent folder of one (computed: each proper prefix, ending before a `/`, of a pattern's literal leading part, over all three sets, so `.github/actions`, `.flow/triggers` and `secret` for `secret/**` count), or at a script path or a folder above one. A link B already holds and the branch leaves alone is not a change. The target at B of a protected path that is a symlink at B is protected too. The same holds for a folder (q-20261215T220834Z-85dd2c): a symlink B holds at a parent folder of a pattern, or at a path a pattern matches, has that pattern re-rooted under the link's target at B (read relative to the link's folder, empty and `.` components dropped, its own `*`, `?` and `[` escaped), so `.claude -> tools/claude-config` gives `tools/claude-config/**` for `.claude/**`; the re-rooted pattern joins the original's set and the deny rules. A target that is absolute or holds a `..` component gives no pattern, a design residual risk. Reason: a committed `.claude -> cfg/` with `cfg/settings.json` matches no pattern by its diff paths, while Claude Code loads it.
  - Matcher: `path_matches(pattern, rel)` compiles with `glob.translate(pattern, recursive=True, include_hidden=True, seps="/")` (Python 3.13 or later; the recorded interpreter is 3.14.7), after NFC and `casefold()` of both sides on every platform. Reason: `fnmatch` lets `*` cross `/` and misses a top-level `CLAUDE.md` for `**/CLAUDE.md`, and APFS ignores case and form, so a tracked `.CLAUDE/settings.json` is loaded as `.claude/settings.json`; this also fixes that 1c defect.
  - Allowlist: the lock-file lines of `fgit.ignore_lines`, matched with `path_matches`. P2 recorded no `.claude` path, so a committed `.claude/agent-memory/x.md` is a violation and `.claude/x.lock` is not.
- **E-06 One protected check, over committed content only.** `protected_violations(fdir, job, paths, view, when, sets=ALL_SETS)` returns `[{path, change, set, when}]` (`set` one of `protected`, `config_loading`, `goal`, `clone_config`, `head_moved`; `when` one of `launch`, `gate`, `push`). Steps: a `clone_config` finding from `main_view` is returned at once; M = `merge-base H B` in the main checkout (empty or failed is "cannot check"); `diff-tree -r -z --raw --no-renames M H`, each path matched under E-05, excused when its blob at H equals the blob at B or both are absent; goal rules and the allowlist. Paths are decoded with `os.fsdecode`. `sets` is all three for the gate, the push and `prelaunch_check`, and `("config_loading",)` for the launcher's committed half. It reads nothing in the clone's working tree (q-20261215T195939Z-664840). Reason: one function at three moments means one fix applies to all three.
- **E-07 The goal file.** While `goal_freeze` is null, a new goal file is allowed. Once set (after build), the goal blob at H must hash to `goal_freeze.sha256`; any other result, and any other changed file under `goals/`, is a `goal` violation, and the record's `goal_hash_ok` is false. `allowed_paths` is unchanged. Reason: criterion 7 asks for a violation (needs_human), not a `tree_dirty` retry.
- **E-08 The prelaunch check.** `prelaunch_protected_failed` is a `JobPass.built` callable that runs `main_view` and E-06 with `when=launch` once per job per pass under the job lock, for workers, judges and directives in every state of row 43p. False with no clone folder or no `J/clone-config`; on "cannot check" it prints `FACT_UNAVAILABLE job= fact=prelaunch_protected_failed` and raises `FactFailed`, so the event waits. The launcher's own `prelaunch_config_loading` keeps its name, return shape and 1c scope (q-20261215T220833Z-518627): its committed half becomes `protected_violations(..., sets=("config_loading",))`; its working-tree, untracked and ignored halves stay, run under an index built from H's tree in the main checkout and excusing a path whose content equals its blob at B read there; `_scope_files` is unchanged. A `clone_config` finding is raised as `fgit.CloneConfigChanged`, so the callers' handlers still run. `CannotCheck` carries a `cause` (`fetch`, `settings`, `git`): `_sandbox_checks` maps `settings` to `not_started_reason` `gate_settings_unreadable` (a new enum value) and the rest to `git_failed`; prepare maps it to `PrepareFailed("git_failed", ...)` at both calls; P16's hook-check part records `not_run`, and its scratch main checkout becomes a clone of the job clone's bare origin, with no P16 re-run. Reason: row 43p names every launch, and a file planted between `next` and the launch is still refused right before the worker starts.
- **E-09 The gate directive.** `next` creates `kind: directive`, `stage: gate`, `holds_slot: true`, `timeout_seconds` = `GATE_RUN_SECONDS` (7,200 s) when `gate.timeoutSeconds` is unset, else `n × gate.timeoutSeconds + 600` (q-20261215T115826Z-dad495, q-20261215T144122Z-7e045c); the seam key `timeouts.gate_run_seconds` sets it in tests. `cmd_launch` accepts it like prepare (no session, no claude, `_claim_gate`); a missing or non-positive run limit is refused `directive_unknown`. `Launcher.run_gate` runs `gate_run` with the heartbeat and `on_child`, so each command's runner group is in the lease and a revoke kills it; the heartbeat stops after the deadline plus one `heartbeatSeconds`; the job lock is held only around `copy_head`, the read of H and the writes. Steps: (1) `main_view`; a clone config difference is `stage_failed clone_config_changed` (row 43x). (2) Reuse a `pass` record named by `job.gate` whose head, base, `definition_sha256` (of the merged commands, limit and protected paths) and interpreter match: run only the protected check and the re-check. (3) `gate_definition` at B (reads the main checkout only, no fetch); `unreadable` records `gate_commands_missing`; otherwise E-06 with `when=gate`, and any finding records `protected` and runs nothing else. (4) An empty list records `gate_commands_missing`. (5) The sandbox self-test (`sandbox_unavailable`). (6) Diff risk over M..H read in the main checkout, written to `J/round-<k>/gate-files-<H>.txt`, through `flow-risk-check.sh --files-from ... --settings-ref <B>` under its 300 s limit; `unknown` counts as high; a failure is `risk_check_failed`. (7) The commands, in order, under `fsandbox.run` with the worker sandbox settings and `bootstrap_env`, no GH tokens or `SSH_AUTH_SOCK`, the slot's PORT, and `J/gate-bin/python` and `python3` linked to the recorded interpreter first on PATH; each gets the time left before the deadline, or the smaller of that and `gate.timeoutSeconds`; a command stopped at `gate.timeoutSeconds` is a failed command (`timed_out: true`, result `fail`); one stopped at the deadline, or a deadline passed before command i, ends `stage_failed gate_timeout command=<i>` with no record. (8) The goal's verification commands at H are listed as `advisory_checks` with `run: false`. (9) Re-check with step 1's B: a clone config difference or a moved HEAD (`head_moved`) records `protected`. (10) Write `J/round-<k>/gate-<H>.json`, then the result. A gate that ran is `outcome: completed`, `event: stage_succeeded`, with the record in `gate`; one that could not run is `stage_failed` with a detail. Record fields: `head_sha`, `base_sha`, `merge_base`, `gate_def_ref`, `interpreter`, `commands`, `protected_violations`, `goal_status`, `goal_hash_ok`, `diff_risk`, `result`, `definition_sha256`, `advisory_checks`, `timeout_seconds`, `round`, `ran_at`, `reused_from`. Reason: base-defined commands still run worker-written code (RR[5]), so they run in the worker sandbox, as bootstrap does; `J/gate-bin` meets criterion 10 against a pyenv shim.
- **E-10 The gate facts and the `gate` job field.** From the gate's stage result: `protected_change` (violations or `goal_hash_ok` false), `gate_commands_missing`, `gate_pass` (`result == pass`), `diff_risk_needs_approval` (risk high or unknown and no `spec_approval` whose `head` equals H and whose `spec_hash` is a prefix of `job.spec_hash`, the same under `specApproval` `high` and `all`, q-20261215T115825Z-f12d38). `gate_at_head`: `job.gate.result` is `pass` and its head equals the clone's HEAD, the fetched remote branch and the PR head; anything else is false. New nullable job field `gate {head_sha, base_sha, round, result, record}`, set by row 23 and cleared by the seven "invalidate the gate record" rows and row 32b, replayed by rebuild through `fields.gate`. Reason: the design names the record file but no pointer to the current one.
- **E-11 Row 23b's notice and the approval.** An outbox comment through the 1d spec-approval notice path with `RISK=`, its reason, the changed-file count and the first 50 paths, naming H and the `approve-spec --spec-hash <h> --head <H12>` form. A gate-origin approval stores the full commit `approval_problem` matched; a `--head` given at the spec stage is dropped. Reason: the person must know which head they approve, and a later commit sharing the prefix must not inherit it.
- **E-12 One engine push function.** `fgit.push_job_branch(fdir, job, paths, sha, new, base_sha=None, expect=None)`, called with the job lock held. (1) `main_view`; `push_sha_not_head` when `sha` is not its H; E-06 with `when=push` on `sha`, any finding raising `PushRefused` (an ordinary effect failure, so the next pass applies row 21f); when `expect` differs from `sha`, `StageFails("push_head_not_stage_head ...")` (`none` for a result with no `head`). (2) `ls-remote` of the job branch; the push is skipped when the remote already holds `sha`; no answer is `Refused("push_failed no_answer")`, another failure `StageFails("push_failed ...")`. (3) `push_started {sha}` and `push_pending = sha` written on disk and on `new`. (4) Exactly `<ORIGIN_CREDENTIAL> -c push.followTags=false -c push.gpgSign=false -c push.pushOption= push --porcelain --no-recurse-submodules <url> <sha>:refs/heads/<branch>` in the main checkout, `<url>` from `fgit.origin_push_url`; never forced, no tags. (5) `head_sha = sha`, `push_pending = null`, `pushed {sha}`. An explicit rejection is `StageFails("push_rejected ...")` and clears `push_pending`; `push_failed` keeps it; no answer is an effect failure replayed next pass. The launcher writes `head` into every worker `stage_succeeded` result: the commit its stage-end checks ran on (C, the `finalize` commit whose only parent is H0, or H0; for a passed build, the verdict commit on C), and any other H at the end of `post_stage` fails the stage `stage_checks_failed head_after_checks`. `apply` catches `StageFails` before its generic branch: it drops the decision's outbox items, runs `keep_kill`, applies no row, appends `stage_result_replaced`, writes `<same 20 digits>-stage_failed.json` with `args.replaces` and drops the old file; the pending reader honours `args.replaces` only from such a record. The result-in-hand rule: when the decided event holds the current directive's result, `kill_current` also writes `revoked_holding_result: <state>` into the lease, and `directive_check` accepts a revoked lease only when that marker equals `job.state`; a decision that does not hold the result and moves elsewhere removes the marker. `keep_kill` keeps `head_sha`, `push_pending` and `pr`; `Pass.sync` reads a PR head equal to `push_pending` as the engine's own push (`push_adopted`); rebuild derives `push_pending` from event lines. The push reads no commit message: a commit made between two stages sits below the next stage's start head, and a stage commit's object rewritten in the clone can pass the stage-end attribution check, which reads the clone, while the push sends the true commit; both are residual risks (q-20261215T195940Z-745da3, q-20261215T220833Z-fcab31). Rows 21, 30, 34 and a held push's release call it; rows 20b, 26-29r and 32 push nothing in 1e. Reason: the check and the push bind to one commit, and the commit pushed is the one the stage's checks ran on.
- **E-13 `prepush_protected_failed` is computed, and checked twice.** `ftable.Context` gains `prepush`; with no seam `choose`'s push branch calls it (`main_view` and E-06 with `when=push`); under a seam a given `derived_inputs.prepush_fails` is used and an absent one calls it. "Cannot check" prints `FACT_UNAVAILABLE ... fact=prepush_protected_failed` and the event waits. The push function checks again right before git. `seam/ordinary.json` gains `prepush_fails: false`. Reason: the design asks for the check right before every engine push, and the table decision comes earlier.
- **E-14 A test pins that no other engine push or branch write exists.** An AST walk of every `bin/_flow_factory*.py` module and its import closure (imports inside functions included; `_flow_factory_run.py` is reached only through the dispatch table) flags every `push`, `send-pack`, `http-push` or `receive-pack` constant, every `git push` text, gh branch-write and file-write endpoints and options, the GraphQL branch and merge mutations, and `["pr", "merge"]` and `["repo", "sync"]`. Each finding must sit in a named allowed place: `push_job_branch`, `p1_delete_branch` and the probe pushes, the guard's command tables, the tier and table names where `"push"` is a write kind, and the 1e functions where `"push"` is an intent kind or the check's `when`, under a per-use rule that fails a `"push"` in an argv position or assigned to a plain name. An allowed name with no finding also fails. It scans the `bin/*.sh` scripts the engine runs. Mutants for each form must fail. Reason: the user's design point, one engine push pinned by a test.
- **E-15 PR create and edit from out/pr.md.** The launcher's open_pr check calls `flaunch.check_pr_md(paths, job, directive_id, pr_path)`, which runs `read_pr_md`, the cleaned size, title and attribution rules (`pr_md_invalid <why>`) and writes the engine copy `J/pr/<directive id>.md`; the engine reads only that copy, and a missing or bad copy is `StageFails("pr_md_invalid missing_copy")` before any push. Body: the marker line, a blank line, the worker body cleaned, a blank line, and the sentence "The only check this branch could not change is the base-branch gate command list (`gate.commands`); every other check, including this job's acceptance evidence, was written by the job's own worker." Cleaning (q-20261215T115825Z-3574d6) moves to `_flow_factory_pr_text.py` as `clean_pr_text(text, issue, repo)`: backticks escaped, `<!--` broken, `/flow-factory` lines and @mentions fenced, no cut, and a closing keyword followed by another issue's `#M` or `owner/repo#K` has its `#` written `&#35;`, or by another issue's `https://github.com/<o>/<r>/issues/<n>` its last `/` written `&#47;`; `Closes #<job issue>` is kept. Only these three forms are broken; `http://`, `www.`, scheme-less and `GH-<n>` forms are a residual risk (q-20261215T220835Z-f818c3). Size: cleaned body plus 512 over 65,536 is `pr_md_invalid too_large`; a cleaned title over 256 is `pr_md_invalid title` (GitHub's limits and unit inferred). `PR_FACTORY_OUT` checks the same lengths through `flow-pr-text-length.sh` and refuses `length_filter` when it does not run. Kinds `pr_create` (`gh api --method POST repos/<r>/pulls -f head= -f base= -f title= -F draft=true -F body=@<file>`) and `pr_edit` (`PATCH repos/<r>/pulls/<n> -F body=@<file>`), recorded with `ref=None`, the body pair last, the effect `{pr, head}`; they run inline with the push through `run_recorded` (run_literal's body without the pending check). A 4xx other than 408 and 429 for these two kinds is `StageFails("pr_write_refused <status>")`; no answer is `write_failed`. Look first for `pr_create` adopts only a same-repository PR on the job branch, based on `job.base`, by the engine's login, at the pushed SHA, whose marker names a `pr_create` intent this job recorded; any other match is `pr_adopt_refused`. Look first for `pr_edit` counts the write sent only when the PR's marker names a `pr_edit` intent this job recorded and the bytes after line 1 match. After the write, `job.pr` and `pr_recorded {pr, head}` are set, then the open, draft and head check (`pr_head_mismatch`). Reason: the engine posts under the person's login, and out/ stays worker-writable after the check.
- **E-16 Confirm-tier holds for the push and the PR write.** `pending_intent.kind` gains `push`, `pr_create`, `pr_edit`. Row 40 holds the push when the row has the `push` effect and it is not covered, otherwise the first confirm-tier write 1e builds; a row that lists `push` in `writes` without the effect is refused `intent_kind_not_built` as in 1d. A held push is `{id: <job key>-40-<k>, kind: push, key: ["push"], sha, branch}` with `push_held`, compared first with the stage result's `head`; its release (rows 41, 41k) checks the confirm's id, routes to `push_job_branch(sha, expect=<head of the held result file>)` and marks `pushed {sha, intent}`; a `PushRefused` there clears the intent and lets the replayed result meet row 21f; row 41e observes it when the PR head equals `sha`. `_covered` credits `push` only for a `pushed` line with a `-40-` intent and the `sha` this decision would push. `replay()` keeps a new `held_result` and `pending_intent` when the replayed decision parks again, so two confirm writes ask twice. A `StageFails` during a release or a replay lets the row apply, writes a pending `stage_failed` with `args.held` and clears the held state. Reason: one confirmation runs exactly one stored write.
- **E-17 Protected-path Edit deny rules in `--disallowedTools`.** `worker_command` adds one `Edit(<p>)` rule per protected pattern (the plugin default plus the base and user `protectedPaths`, plus the patterns of the protected and config-loading sets re-rooted under a folder that is a symlink at B) and per script path that names a regular blob at B (folded lookup, written as B's tree spells it), skipping any holding a comma, whitespace, a parenthesis or a leading `-`; no `Write(...)` rule (decision B8: Edit covers Write); the goals pattern is left out in build. Unreadable gate or bootstrap settings at B refuse the launch with `gate_settings_unreadable`, checked in `_sandbox_checks` and again in the launcher process, and the refusal joins `BOUNDED_REFUSALS`. The claude stand-in matches the rules with `path_matches`, loaded from a copy beside it by file path. Reason: rules in the sandbox settings would change the P16 fingerprint and refuse every launch; these rules are best effort, and the protected check is the control.
- **E-18 `bootstrap.copy` refuses protected paths** (`copy_refused reason=protected`). Reason: the design's copy-refusal test, and a copied workflow file would sit in the clone until the next check.
- **E-19 Table, seam and witness.** `_UNBUILT["1e"]` is removed; the six facts are built by the caller; `prepush_protected_failed` stays derived and computed. The 1e effects move to handled groups (W4-2 the gate texts, W5-1 the push and PR texts); the two carry-over effects move to `('deferred','1g')` (q-20261215T115823Z-86fc61). `SEAM_BUILT` gains `prelaunch_protected_failed`; `set_seam` refuses the body `directive:gate`; `engine_under_test.py` accepts `timeouts.gate_run_seconds`; witness.py gains `BUILT_1E` and `seed_1e`; `seam/ordinary.json` becomes `{"default_unbuilt": false, "built_inputs": {"prelaunch_protected_failed": false}, "derived_inputs": {"prepush_fails": false}}`. Reason: the seam route is the existing way to override a built fact in tests.
- **E-20 P15 `engine_check` and `moved_ref`.** `comparison` calls `fgit.config_changed`. `engine_check`, for each of the seven plants, calls the prelaunch check, `gate_run` and `push_job_branch` on a scratch factory with a local bare origin inside the probe's scratch folder (`not_local_origin` otherwise); go when the prelaunch check and the push return a `clone_config` finding, the gate ends `clone_config_changed`, the fsmonitor marker is absent and the bare origin is unchanged. `moved_ref` moves the clone's `refs/remotes/origin/<base>` after `main_view` and checks the recorded base comes from the main checkout. `stand_in: false`; facts gain `plugin_tree`; `P15_FALLBACKS` gains both parts. `probe --environment --only` refuses (`FACTORY_REFUSED=only_versions_moved`, nothing written) when the tool versions or interpreter differ from the environment group's stamp; `--platform --only` is never refused (q-20261215T115823Z-b90909, q-20261215T144120Z-521819). Reason: a partial run would restamp the whole group.
- **E-21 P1 `engine_pr`** (q-20261215T115822Z-bac2b3). After the pr run, the probe hands its out/pr.md to the engine's open_pr step against `danielbentes/flow-factory-sandbox` only: guards before any write (the name from `approved_sandbox`, the push URL from `fgit.origin_push_url` equal to `sandbox_url`, no `url.*.insteadOf` or `pushInsteadOf` key in any config file the push reads, checked by `p1_url_rewrite_check`, the `pr_create` argv naming `repos/<sandbox>/pulls`, and `GH_REPO` and `GH_HOST` removed from the environment until the step ends); a scratch engine job with its `J/clone-config` and `J/pr/<did>.md`; the push to `flow-factory-p1-<UTC>-<6 hex>`; a draft PR through `run_recorded`; a read-back of the body bytes and head; a check through `closingIssuesReferences` that a `Fixes #<m>` written `&#35;` closes nothing, with `Closes #<job issue>` as the positive control; the PR closed; the branch deleted by `p1_delete_branch` with `--force-with-lease`, which checks the URL and branch itself. The four engine writes join `github_writes` with `engine: true`; `stand_in: false`; `P1_FALLBACKS` gains `engine_pr`. Reason: the user asked for the engine's own push and PR in the sandbox.
- **E-22 When the paid and approved runs happen.** After review converges and the last plugin change is committed: one full `probe --environment` (after the expected `--only P15` refusal), one `probe --github-write --sandbox` (P3's two sandbox parts and P6), and one P1 run under the 55 USD cap that the user raises with one shown command, each asked again right before it runs; each goal criterion names the commit it ran on. A later fix keeps P1's evidence only when its files are shown off P1's path. Reason: probe evidence must match the shipped code.
- **E-23 Design and reference text.** design.json: gate items 1, 3, 4, 5 and 8, `settings_keys`, `execution_model`, `phasing` (1e without carry-over; 1g gains review carry-over), `stages`, `failure_modes[13]`, `e2e_tests` item 5, `residual_risks[38]` rewritten in place, `probes[0]` and `probes[14]`. Six residual entries are appended after today's 45: an @mention inside an HTML block may still notify; the unresolved script forms (`cd`, quoted `bash -c`, `..`, shell patterns, variables, glued short options and `NAME=value` prefixes), beside RR[5]; worker-written state in the clone's working tree that H does not hold, beside RR[5]; a commit with an attribution line made between two stages, and a stage commit's object rewritten in the clone past the stage-end attribution check; a closing keyword in a worker commit message, and the closing-reference forms the PR body cleaning does not break; a protected or config-loading folder that is a symlink at B whose target is absolute or holds a `..` component. Both transitions copies: the meaning of `diff_risk_needs_approval` becomes "Diff risk over merge-base..H is high, and no approval naming H is recorded." The references, the CHANGELOG's Unreleased section (the three new keys), `three-tier-safety.md`, `gate-configuration.md` and the out/pr.md limits in `references/flow-factory.md` and `commands/pr.md` are brought to this design.
- **E-24 Tests and CI.** New `tests/e2e-factory-gate.test.sh` (GA, `GA_ONLY`), `tests/e2e-factory-push.test.sh` (PU, `PU_ONLY`), both marked `alone` and `own-part` in the commit that adds their CI rows, and `tests/e2e-factory-probe-5.test.sh` (P5, `P5_ONLY`, no marker); the gh world gains the pulls calls and a drop-answer mode; gate commands run through the srt stand-in. Linux parts become own-part files + 4; macOS parts are recomputed from part sums. Each check gets a must-pass and a must-fail input and its mutant. Criterion 11's "full suite before the push" is met by CI on the pushed branch, green before merge, the epic's rule.
- **E-25 The three open P3s from #357.** The engine-side attribution check gets its own pinned scenario beside MP-OUT3; a non-UTF-8 path name no longer fails a fresh relaunch reset; a stopped test run prints its scratch folder (`_e2e_cleanup`, with INT and TERM handlers that exit). The #357 resolution comment is read before building.
- **E-26 Criterion amendments.** Criterion 2 (q-20261215T102839Z-3abbda): "With no gate commands defined, the job parks in needs_human with reason `gate_commands_missing`, and status warns before any job reaches the gate; the setup warning is built with setup in phase 1h." Criterion 9 (q-20261215T115822Z-1b9a67): "Checks the branch wrote are recorded as advisory and not run, and the pull request body says the base gate commands are the only check the branch could not change; the ready summary carries the same sentence when ready is built in phase 1g." Criterion 4 (q-20261215T220833Z-518627): "An untracked or ignored local settings file in the job clone is refused before any worker launches; the gate and the push read committed content only." The issue body edit is shown before it is made.

### Invariants

1. The only engine `git push` is `push_job_branch`. Every call runs the clone config comparison and the protected check on the exact SHA it pushes, right before git runs, and never forces. A push made from a stage result (rows 21, 30, 34 and a held push's release) pushes only the commit the launcher's stage-end checks ran on (the result's `head`, E-12).
2. A committed protected or config-loading change, a committed symlink or gitlink at a protected path or its parent, or a changed clone config, never reaches the remote through the engine: row 21f freezes the job, a held push is not run, and a check that fails inside the push function pushes nothing.
3. The protected check, the gate, the push and the three post-stage `committed_paths` callers read no ref, object or index of the job clone for its commits: B, H, the merge base, the diffs and the pushed commit are read in the main checkout. The other stage-end checks (attribution lines, index flags, `finalize`, the goal file `_build_outputs` reads) still read the clone, as in 1d; a stage commit's object rewritten there is a residual risk (E-23, q-20261215T220833Z-fcab31). The gate never reads the main checkout's local settings file for its commands, timeout or protected paths, or an interpreter the clone names. The diff-risk categories follow the 1d rule, which includes the main checkout's local file (E-09 step 6).
4. A gate result counts only for its head H, and only while H equals the clone's HEAD, the remote branch and the PR head (`gate_at_head`).
5. No gate command runs when the protected check found a violation or the command list is missing; every gate command runs in the worker sandbox without GH tokens, bounded by the gate directive's run limit and, when set, by `gate.timeoutSeconds`.
6. Worker text in a PR body cannot carry an engine marker, an @mention outside an HTML block, or a closing reference to another issue in the three forms E-15 breaks (`#M`, `owner/repo#K`, `https://github.com/<o>/<r>/issues/<n>`; other forms are a residual risk, E-23), and the body is never cut.
7. `worker_sandbox_settings` and its fingerprint do not change, so no P16 re-run is needed; engine-launch already pins the fingerprint against P16's recorded value (tests/e2e-factory-engine-launch.test.sh:2705-2708).
8. No row, guard, precedence or effect of `references/factory-transitions.json` changes; the only text change is the meaning of `diff_risk_needs_approval` (q-20261215T115825Z-f12d38), made in both copies. The table's two carry-over effect texts move from `('deferred','1e')` to `('deferred','1g')` in `_flow_factory_table.py`; the transitions file is unchanged by that.
9. The flow version and the marketplace version do not change; nothing is released.

### Does not add

- No review carry-over (rows 32 and 34; needs the review ledger of 1f and the engine merge of 1g; moved to 1g by q-20261215T115823Z-86fc61).
- No ready summary and no `post the ready summary` (1g). Criterion 9's ready-summary half is built with ready in 1g (q-20261215T115822Z-1b9a67); 1e puts the sentence in the PR body.
- No `/flow:factory setup` and no setup warning (1h, user answer q-20261215T102839Z-3abbda).
- No `authPaths`, categories, review markers or ledger (1f).
- No `cost_cap_reached`, `pending_undo_ready`, sync branch move or re-gate trigger (1g); in 1e these come from the seam in tests.
- No push from rows 20b, 26-29r (their "stage's writes are made first" effect is 1f) or row 32 (1g).
- No change to `choose`'s rule of blocking on the first unbuilt fact (option 2 rejected).
- No auto-merge (phase 2).
- No re-run of P16, and no probe run other than one full `probe --environment` (after the `--only P15` refusal), one `probe --github-write --sandbox` (P3's two sandbox parts and P6), and one P1 run, each asked right before it runs.
- No per-command default time limit for gate commands (q-20261215T115826Z-dad495).
- No check of worker commit messages for closing keywords: no `set` value, scenario or mutant for it; the case is a residual risk (E-23, q-20261215T170111Z-400fe8).
- No check by the gate or the push of anything in the clone's working tree that H does not hold (untracked or ignored files and symlinks, files changed after bootstrap); the gate's protected and scripts checks read only the trees at B and H and the commits M..H, and the rest is a residual risk beside RR[5] (E-06, E-23, q-20261215T195939Z-664840).
- No attribution check at the push of the commits it sends; a commit made between two stages is a residual risk (E-12, E-23, q-20261215T195940Z-745da3).
- No move of the stage-end attribution check out of the clone (invariant 3, E-23, q-20261215T220833Z-fcab31).
- No split of glued short options or `NAME=value` prefixes in gate and bootstrap commands (E-05, E-23, q-20261215T220835Z-dbd70f).
- No cleaning of closing-reference forms other than the three E-15 breaks (E-15, E-23, q-20261215T220835Z-f818c3).
- No `pr_edit` of the title, and no PR body edits outside open_pr (the review and rework body edits are 1f).
- No release, tag, CHANGELOG version heading or version bump (criterion 12); the CHANGELOG's Unreleased section is edited (E-23).

### Scope against the issue

| Item | Built by | Shown how |
|---|---|---|
| 1. Base branch's gate commands; a branch that edits its own gate settings changes nothing | E-02, E-03, E-09 | Three GA scenarios. (a) The clone commits a changed `.claude/settings.flow.json` listing `true`: that file is config-loading, so the gate records `protected` with `gate_def_ref` = B and runs no command. (b) The branch is unchanged and the main checkout's local settings file lists `true`, while B lists `exit 7`: the gate records `fail` with command `exit 7`. (c) After `main_view`, the clone's `refs/remotes/origin/<base>` is moved to a commit whose settings list `true`, and `gate_definition` is called directly (the directive's own copy would overwrite the moved ref): it returns B and `exit 7` (spec risk map row 1). Run through the gate directive in a test (seam for 1f facts) |
| 2. Missing commands → needs_human `gate_commands_missing`; status warns | E-04, E-26 | Row 25e via the seam; the status warning in the shipped `status` |
| 3. Protected path change → needs_human | E-05, E-06, E-09, E-10 | Row 25 via the seam; the check function directly, with symlinks, the forged commit-graph and a branch-only script |
| 4. (amended) An untracked or ignored local settings file is refused before any worker launches; the gate and the push read committed content only | E-08 (the launcher's own check, kept from 1c), E-26 | The launcher refuses the worker (`worker_config_loading`), existing SB-L13; the gate and push checks read committed content only (q-20261215T195939Z-664840); criterion 4 amended (q-20261215T220833Z-518627) |
| 5. Protected change before a push freezes the job, nothing pushed | E-12, E-13, E-16 | Row 21f from a stored open_pr result with no seam ((open_pr, stage_succeeded) reads no unbuilt fact); the in-function check with the bare origin unchanged; held release via the seam, with the real pre-push check (E-13) |
| 6. Gate result valid only while gate commit == local == remote == PR head | E-10, E-12 | `gate_at_head` by the fact function directly (its readers are sync rows, 1g); row 52 from gate, which reads no unbuilt fact, sets `job.gate` to null with no seam |
| 7. Goal change after build is a violation | E-07 | Gate and push checks after `goal_freeze` |
| 8. High diff risk with no approval parks; approval returns to the gate | E-09 step 6, E-10, E-11 | Row 23b via the seam, then row 15 (no unbuilt fact) back to gate with a 12-hex approval, and the gate passes 23b once |
| 9. Branch-written checks advisory and not run; ready summary statement | E-09 step 8, E-15 | Advisory list in the record; the statement in the PR body. Criterion amended (E-26): the ready summary carries it in 1g |
| 10. Recorded interpreter despite `.python-version` | E-09 (launcher `-E`, `J/gate-bin`) | GA scenario with a planted `.python-version` and a shim first on PATH, for `python` and `python3` |
| 11. E2E through the harness, artifacts, full suite | E-24 | Three new files, artifacts per scenario, changed files run locally one at a time, the full suite in CI on the pushed branch, green before merge, which meets "before the push" (the user's rule for the epic) |
| 12. Merge without release, version unchanged | Invariant 9 | Diff of plugin.json and marketplace.json is empty |
| P15 engine_check | E-06, E-08, E-09, E-12, E-20 | Full `probe --environment` run after the `--only` refusal |
| P15 moved_ref | E-02, E-20 | The same run, and a GA scenario that moves the ref after `main_view` |
| User: `--only` refuses when versions moved | E-20 | Probe stand-in scenario |
| User: P3 sandbox parts re-run | E-22 | `probe --github-write --sandbox` (P3's sandbox parts and P6) after the push and PR code is final |
| User: carry-over moved to 1g | E-19, E-23 | engine-table pin of the two effects as deferred 1g; design phasing text |
| User: gate commands bounded by the run limit only, unless `gate.timeoutSeconds` is set | E-03, E-09 | GA scenarios for both time-outs |
| User: engine push | E-12, E-13, E-14 | PU scenarios; the AST pin |
| User: PR create and edit from out/pr.md | E-15, E-16 | PU scenarios with the gh world; P1's `engine_pr` against the sandbox |
| User: prelaunch protected check (`prelaunch_protected_failed`, row 43p) | E-08 | Fact function directly; row 43p for a worker, a judge and the gate directive through the seam with the real fact callable (launch rows read `cost_cap_reached`) |
| User: pre-push check (`prepush_protected_failed`, row 21f) | E-13 | As item 5 |
| User: protected-path Edit deny rules | E-17 | engine-launch argv check (an `Edit(<p>)` rule for every pattern, no `Write(` rule); the claude stand-in refuses a Write to `.github/workflows/x.yml` and to a top-level `CLAUDE.md` from the Edit rules alone (claude_platform.py:351-359) |
| User: P1 stand_in | E-21, E-22 | One P1 run with `engine_pr`, recorded `stand_in: false`, asked again right before it starts |
| User: status warning | E-04 | Shipped status |
| Open P3s from #357 | E-25 | Their tests |

What the shipped engine does after 1e merges, stated plainly: in the shipped engine no stage launches until 1g builds `cost_cap_reached`, and a finished gate cannot route until 1f builds `valid_review_at_head` and `ledger_passes`. So rows 43p, 25, 25e, 25f, 24, 23b, 21f (reached through a launched open_pr), the gate directive's launch, the worker deny rules, prepare's copy refusal, and the held-push release (rows 41 and 41k, which read `pending_undo_ready`) are shown in 1e only through `engine_under_test.py` with those later facts supplied as seam values. In the shipped engine only two things run: `status` warns about a missing command list, and the P15 and P1 probes call the functions `protected_violations`, `gate_run`, `push_job_branch` and the PR writes directly. Row 40's park, row 15's release and row 52's gate invalidation read no unbuilt fact, but they are reached only after a launch, so in practice they too are shown through tests.

### Further risk rows

Each row below has its own discriminating test in the plan, like the six in the Specification's risk map.

| Area | Plausible wrong version | Discriminating check |
|---|---|---|
| what the protected check compares | compares H with the base tip instead of the merge base | the base gained a `.github/workflows/ci.yml` change after the branch point, the branch has none → right: no violation; wrong (base tip): `protected` |
| protected folders that are symlinks at B | the target at B followed for file links only, so a base `.claude -> tools/claude-config` leaves `tools/claude-config/hooks/x.sh` unprotected while Claude Code reads it as `.claude/hooks/x.sh` | B holds `.claude -> tools/claude-config` and `tools/claude-config/hooks/x.sh`, and the branch edits that file → right: a `protected` finding for `tools/claude-config/hooks/x.sh`; wrong: no finding. Twin: the branch edits `tools/other.md` → right: no finding. Deny rules: B holds `.github/workflows -> wf` → right: the worker argv holds `Edit(.github/wf/**)`; wrong: no such rule |
| case, form and glob dialect of protected paths | matches `.claude/settings*.json` case-sensitively, or uses `fnmatch` | the branch adds `.Claude/settings.json` → right: `config_loading`; wrong: no violation, and on APFS Claude Code loads it. Twins: top-level `CLAUDE.md` → violation; `.claude/x.lock` → allowed; `.claude/hooks/x.lock` → violation (`fnmatch` would allow it) |
| the scope half of the rebuilt launcher check | the rebuild drops `_scope_files`, or excuses a scope file equal to B | the base and the branch both hold `.claude/settings.json` with a `hooks` key, P16 facts without `hooks_sandboxed` → right: the launch is refused (`worker_config_loading`, key `hooks`); wrong: the worker starts with the hook outside the sandbox |
| scripts the commands name | protects only scripts the base holds, or splits only on spaces | B's command is `bash scripts/ci.sh;true`, B has no `scripts/ci.sh`, the branch adds it → right: `protected scripts/ci.sh`; wrong: the gate runs it |
| which launches run the prelaunch check | the fact runs only for worker launches | a committed `.github/workflows/x.yml`, with a judge launch due and with the gate directive due, the real fact callable, no `prelaunch_protected_failed` seam value → right: row 43p, reason protected, for both; wrong: the judge or gate launches |
| the gate after a violation | runs the commands, then reports `protected` | a violation plus a command that writes a marker file → right: `protected`, no marker; wrong: the marker exists |
| how gate commands run | outside the sandbox, or with `GH_TOKEN` or `SSH_AUTH_SOCK` | a command that prints `env` and writes a file outside the clone → right: no GH token or `SSH_AUTH_SOCK` in the output, the write refused by the sandbox stand-in; wrong: either present, or the file written |
| how long a gate command may run | a default per-command limit applied when `gate.timeoutSeconds` is unset, or the run limit never enforced | `gate.timeoutSeconds` unset, `timeouts.gate_run_seconds` 60, command `sleep 3; true` → right: `pass`, `timed_out` false, record `timeout_seconds` null; wrong (a 1 s default): `timed_out` true. Twin: run limit 20, command `touch <marker>; sleep 300` → right: the marker exists, then `stage_failed gate_timeout command=1`, no record, no process of the group left; wrong: the gate waits 300 s and passes. Twin: run limit 1 and a risk check that takes 3 s → right: `gate_timeout command=1` with no process started; wrong: the command runs. Twin: `gate.timeoutSeconds: 1`, `sleep 5` → right: `timed_out` true, result `fail`. Twin: the directive's `timeout_seconds` with two commands and `gate.timeoutSeconds: 4000` → right: 8600; wrong (a fixed cap or a `min` with 7,200): 7200; and with the setting unset and no seam value → right: 7200 |
| the `--only` refusal | `--only P15` restamps the group's `keyed_on` and `record.interpreter` from a partial run | a record whose environment `keyed_on` names git 2.0.0 → right: `FACTORY_REFUSED=only_versions_moved` naming git, record bytes unchanged, no evidence folder; wrong: the record's `keyed_on` changes and P3 shows stale. Twin: the refusal placed in the shared probe entry; a record whose platform `keyed_on` names git 2.0.0, `--platform --only P10` with the platform stand-ins → right: no `only_versions_moved`, P10 recorded from this run, the platform group restamped; wrong: refused, so the approved P1 run cannot run |
| P1's engine step | pushes or opens the PR in a repository other than the sandbox, checks only the name it was given, or records `stand_in: false` when the step did not run | an approved name other than `danielbentes/flow-factory-sandbox` → right: `engine_pr` no-go `not_sandbox`, no push and no gh write in the engine log; wrong: a push. Twins: the right name but the scratch main checkout's `remote.origin.url` names another bare repository → `not_sandbox` (a check on the name alone fails this twin); the right name with `GH_REPO=other/repo` set → the PR is created in the sandbox stand-in or refused, never in `other/repo`; the step's PR body differs from the assembly → `engine_pr` no-go; a `url.<other>.insteadOf <sandbox url>` key in the scratch main checkout's `.git/config`, or in a file its `include.path` names → `not_sandbox`, nothing pushed (a `--local` read misses the second); the branch moved after the push → the delete is refused and `engine_pr` no-go names the branch |
| which interpreter a gate command gets | a bare `python3` reaches a pyenv-like shim | the recorded interpreter is a link named `python3.14`, the only entry in its folder (so `worker_path`'s first folder holds no `python` or `python3`), the clone has `.python-version` naming another version, and a shim that writes a marker file is first on the inherited PATH; commands `python -c 'import os,sys;print(os.path.realpath(sys.executable))'` and the same with `python3` → right: both print the real path of the recorded interpreter and the marker is absent (the comparison is of real paths, since `sys.executable` keeps the link path it was started by); wrong: the shim ran (marker present) |
| how a gate command is stopped | the command's runner group is not written to the lease, so a revoked lease kills only the launcher | a command that writes its PID to a file and sleeps 300 s; a `next` pass revokes the lease → right: the lease named a `child_pgid`, and that group and the recorded PID are gone within the pass; wrong: the command still runs |
| how the push is made | `+` or `--force` in the refspec, the clone's remote URL, or the push run from the clone | `git-log` lines of the git stand-in record each call's argv and working folder → right: the argv after the `-c` flags is exactly the one above and the folder is the main checkout; wrong: another argv or the clone. Twin: the bare origin's branch holds a commit the job branch lacks → right: `StageFails push_rejected`, the remote branch unchanged, one `stage_failed` decided; wrong: the remote commit is gone |
| the job write around a push | `apply`'s final write or `keep_kill` restores the old `head_sha` | the push lands, then the PR write fails → right: job.json `head_sha` = the pushed SHA and the next sync records no foreign change; wrong: row 52 runs against the engine's own push |
| the pre-push check in seamed tests | the seam's default makes the check pass, so the real `Context.prepush` is never run | a held push released under the seam with a protected commit and no `prepush_fails` → right: row 21f, nothing pushed; wrong: `EFFECT_FAILED` every pass, or row 21. Mutant: `Context.prepush` returning False must fail it |
| adoption of an existing PR | adopts a fork's PR on the same branch name, or refuses the engine's own PR after a lost answer | the gh world creates the PR and drops the answer → right: the next pass adopts it and exactly one PR exists; wrong: a second PR or `pr_adopt_refused`. Twin: a cross-repository PR on the same branch name with no marker → right: `pr_adopt_refused`; wrong: adopted |
| a held push and its confirmation credit | the release refuses for a missing outbox item, or the replay parks again for the same push | `tiers.push` confirm, `tiers.prCreate` autonomous; one confirmation → right: the job reaches gate with exactly one push on the bare origin and one PR; wrong: `IntentUnknown`, or a second park for the push |
| which commit the push credit covers | the credit compared with `job.head_sha`, so a confirmed push of H1 covers the next push of H2 | `tiers.push` confirm; one confirmed held push of H1, then a stored rework `stage_succeeded` at H2 → right: row 40 parks with a held push of H2, the bare origin still at H1; wrong: H2 pushed with no confirmation |
| which write row 40 holds when only the PR write is confirm | the PR write held first, so its release runs before the job branch exists on the remote | `tiers.push` journal, `tiers.prCreate` confirm → right: a held push released by the next pass's tick with no confirm, a second park for the PR create, one confirmation, then one push (before the PR) and one PR, job in gate; wrong: the PR create refused for a missing head, or no PR |
| which rows row 40 may hold a push for | the hold keyed on the row's `writes`, so a row that lists `push` without the `push` effect (20b, 26-29r, 32) parks with a held push that rows 41 and 41k then make | seamed 1f facts, `tiers.push` confirm, a stored review `stage_succeeded` that row 27 decides → right: no `push_held` line, the bare origin unchanged, `EFFECT_FAILED ... intent_kind_not_built`; wrong: a held push and, after a confirmation, a push from review |
| the lease of a result kept or replaced by a leaving row | `kill_current` revokes the lease of the directive whose result the leaving row (21, 30, 34, 40) is applying, so the next pass drops the kept or replacement record as `report_refused lease_revoked` and `launch_due` starts the stage again with no attempt counted | each push and PR scenario seeded with the lease a finished launcher leaves (`revoked_at` null, launcher pid gone); a rejected push → right: the `stage_failed` replacement decided next pass and row 39 counts one attempt; wrong: `report_refused` with `lease_revoked` and a new directive. Twin: a foreign head change (row 52, open_pr to gate) decided before a stored open_pr result → right: the result dropped as `report_refused lease_revoked` in the next pass, nothing pushed; wrong (the marker written, or a revoked lease accepted, whenever a result exists): the open_pr result decided in gate. Second twin: the open_pr push first fails with no answer, which keeps the result under a marked lease, then a foreign head change applies row 52 → right: the marker removed by row 52 and the result dropped as `lease_revoked` in the next pass; wrong (a marker with no state, or one naming the row's `to` state): the open_pr result decided in gate |
| a stage failure raised while a held write is released | no pending result to replace, so the failure is lost, the job stays parked, or the release repeats every pass | a held `pr_create` released with `answer-status-once 422` → right: one `stage_failed pr_write_refused 422` decided once in open_pr, rows 39 and 43a count it, the world saw one POST; wrong: the job stays in waiting_operator, or a POST every pass |
| `gate_at_head` | checks only the clone's HEAD, or a remote-branch ref nothing fetches | another push moves the remote branch after the gate passed → right: `gate_at_head` false; wrong: true |
| the goal freeze | compares the goal file with B instead of `goal_freeze` | after build, the worker deletes the job's goal file, so H matches B, which has no goal file → right: `goal` violation (`goal_hash_ok` false); wrong: no violation, because the path is "content equal to B". Twin: the goal file at H is edited → right: `goal` violation |
| the status warning | printed in `--brief` | status with an empty `gate.commands` at the job's base → right: the line in default and `--json`, absent from `--brief` (PS11, PS12 unchanged); wrong: in `--brief`. Twin: no job, `refs/remotes/origin/HEAD` naming `main`, `main`'s list empty → right: the line for `base=main` in default and `--json` (`status_lines`); wrong (`origin/HEAD` not read): no line |
| where the scripts rule reads `bootstrap.commands` | at the ref `refs/remotes/origin/<base>` at call time, which a fetch during the gate moves | after `main_view`, the main checkout's base ref is moved to a commit whose `bootstrap.commands` names `scripts/boot.sh`, which the branch adds → right: no finding for `scripts/boot.sh` with the old view; wrong: a finding |
| which gate record is reused | reuse keyed on the project file's blob only, so a command the person added to the user file is not run | a `pass` record at the same H, B and project blob, and a user file that now adds `exit 7` → right: full run, result `fail`; wrong: reused, `pass` |
| a PR write GitHub refused | an HTTP 4xx read as an effect failure, so every pass posts again | the gh world answers the create with 422 once → right: one `stage_result_replaced`, the next pass counts one attempt on row 39, the world saw one POST; wrong: two POSTs over two passes |
| the pre-push fact when it cannot check | cannot-check read as false, so the push row wins and every pass records and drops outbox items | a stored open_pr `stage_succeeded`, no seam, the bare origin removed → right: `FACT_UNAVAILABLE`, no row applied, no outbox item, nothing pushed; wrong: an `EFFECT_FAILED` line |
| the push's config | the main checkout's `push.followTags=true` sends a local annotated tag with the push | the main checkout sets `push.followTags=true` and holds an annotated tag on a commit reachable from `sha` → right: after the push the bare origin has no tags; wrong: the tag is on the bare origin |
| rebuild after a push | rebuild clears `push_pending`, so the next sync reads the engine's own push as foreign | a stop after `push_started` and the push, then `rebuild`, then a sync → right: no row 52, `head_sha` the pushed SHA; wrong: row 52 |
| the no-other-push pin | the scan flags only list literals or `git push` text, leaves out the gh API and GraphQL branch writes, follows only top-level imports, follows only import statements from the four entry modules (so `_flow_factory_run.py`, which the dispatch table loads by name, is never parsed), allows any finding inside an allowed function, or skips the scripts the engine runs as subprocesses, or finds those scripts only through `BIN_DIR` and `"bin"` | a `fgit.git(F, ["push", url, sha], main)` added inside `effect_push`; a `fgit.git(F, ["push", url], main)` added to a function of `_flow_factory_run.py`; `git push origin HEAD` added to a copy of `flow-risk-check.sh`; `os.path.join(BIN, "x.sh")` added to git.py with `git push` in a new `bin/x.sh`; a bare `"push"` passed through a variable to `fgit.git`; a `gh api --method PATCH repos/<r>/git/refs/heads/<b>` argv; a `/contents/` argv; a merge endpoint, a GraphQL `updateRef` or `["pr", "merge"]`; a `push` constant in a function of the gate module; a push in a new module imported only inside a function → right: the test fails naming the file, line and function; wrong: it passes |
| the pushed commit | `push_job_branch` checks `main_view`'s H and pushes the `sha` its caller passed | the clone's HEAD reverts a parent commit that added `CODEOWNERS`; called with `sha` = that parent → right: `push_sha_not_head`, bare origin unchanged, no `push_started`; wrong: the parent is pushed unchecked |
| a confirm that names another intent | the held-push route skips `run_literal`'s pending-id check | a held push, then `confirm <another id>` → right: refused, nothing pushed, still held; wrong: the push runs |
| unreadable settings at B | an unreadable file is read as an empty project list, so only the plugin default is protected | B's settings file lists `protectedPaths: ["secret/**"]` beside a `gate.commands` of the wrong type (`[5]`), and the branch changes `secret/x` → right: the prelaunch fact is `FACT_UNAVAILABLE` and the push raises `CannotCheck`; wrong: the launch and the push go on. Twin: B's `bootstrap.commands` is a string, not a list → right: `CannotCheck`; wrong: the scripts rule skips bootstrap |
| what settings add to the protected set | the base `protectedPaths`, the user `protectedPaths` or the scripts `bootstrap.commands` names dropped from the set | B lists `protectedPaths: ["secret/**"]` and the branch commits `secret/x` (and the same with the pattern only in the user file); B's `bootstrap.commands` is `["bash scripts/boot.sh"]`, B has no such file, the branch adds it → right: `protected secret/x` and `protected scripts/boot.sh`, and the worker argv holds `Edit(secret/**)`; wrong: no finding |
| renames and the default-only entries | rename detection on, keeping only the new path; a `PROTECTED_DEFAULT` missing `.github/actions/**` | the branch renames `.github/workflows/ci.yml` (held by B) to `ci.yml`; the branch adds `.github/actions/a/action.yml` and `.github/other.yml` → right: a finding for `.github/workflows/ci.yml` and for `.github/actions/a/action.yml`, none for `.github/other.yml`; wrong: no finding |
| symlinks at script paths | "names a regular blob" read as modes 100644 and 100755 only, or folders above a script word not checked | B's `gate.commands` is `["bash scripts/ci.sh"]` and B has no `scripts/`; the branch commits `scripts/ci.sh -> ../tools/x.sh` and `tools/x.sh` → right: `protected scripts/ci.sh`; wrong: no finding and the gate runs `tools/x.sh`. Twins: the branch commits `scripts -> tools` and `tools/ci.sh` → right: a `protected` finding for `scripts`; B itself holds `scripts -> tools` and `tools/ci.sh`, unchanged → right: no finding, and the branch then edits `tools/ci.sh` → right: `protected tools/ci.sh` |
| the body pair of the `pr_create` literal | the spec's argv order kept with `body=@<file>` before `-F draft=true` and `_run`'s positional rewrite reused, so `draft=true` is dropped | `record_job_intent` for `pr_create`, then `run_recorded` → right: the stored argv ends in `-F body=@<file>`, gh received `-F draft=true` and `body=@-`, and the world's PR has `draft: true`; wrong: gh received two `body` fields and no `draft`, and the world's PR is not a draft |
| where row 21 reads the PR text | falls back to out/pr.md, which the worker can still write, when `J/pr/<did>.md` is missing | a stored open_pr `stage_succeeded` with no `J/pr/<did>.md` and a worker-written out/pr.md → right: `stage_result_replaced` with `pr_md_invalid missing_copy`, nothing pushed, no gh call; wrong: a push and a PR whose body is out/pr.md's |
| the commit pushed after a stage | the push takes the clone's HEAD as `main_view` reads it when the decision runs, with nothing binding it to the commit the stage-end checks ran on | a stored open_pr `stage_succeeded` whose `head` is S, then a commit with a plain message made in the clone before the pass that adds `src/x.py` → right: one `stage_result_replaced` with `push_head_not_stage_head`, no `push_started` line, the bare origin's branch absent; wrong: the commit is on the bare origin. Twin (held push): the result file's `head` changed after the hold, then one confirmation → right: the release raises `push_head_not_stage_head`; wrong (the release passes no `expect`): the push lands |
| the `head` a stage result records | `head` read after the stage checks released the job lock with no comparison, so a commit made after the checks becomes the recorded head; or only the post-stage equality checked, so a commit made between the H0 read and `finalize` sits under C, or one made between `finalize` and the HEAD `_build_outputs` reads sits under the verdict commit, and reaches the push with the stage's attribution and allowed-path checks never run on it | a spec stage through the real launcher, with a commit made in the clone after the checks and before the post-stage head read → right: `stage_failed stage_checks_failed head_after_checks`, no `head` recorded; wrong: `stage_succeeded` whose `head` is the extra commit. The same for a commit made right before `finalize` stages its journal change (wrong: `stage_succeeded` whose `head` is C above it) and, in a build that passes, for a commit made right before `_build_outputs` reads HEAD (wrong: `stage_succeeded` whose `head` is the verdict commit above it) |
| the `pr_edit` look-first | the whole PR body compared with the item's body file, whose line 1 names the item's own intent id | a `pr_edit` whose answer is lost, then the replay → right: the world saw exactly one PATCH and the PR body's marker names the first intent id; wrong: two PATCHes |
| script words with doubled slashes | a word looked up and compared as written, so `scripts//ci.sh` names no tree entry | B's command `bash scripts//ci.sh`, B lacks `scripts/ci.sh`, the branch adds it → right: `protected scripts/ci.sh`; wrong: no finding |
| the case of script words | a word looked up in the trees byte for byte, while APFS opens `scripts/ci.sh` as a committed `Scripts/ci.sh` | B's command `bash scripts/ci.sh`, B has no `scripts/`, the branch commits `Scripts/ci.sh` → right: `protected Scripts/ci.sh`; wrong: no finding |
| parent folders of protected patterns | the parent folders taken from a fixed list, so `.github/actions`, `.flow/triggers` and a `protectedPaths` folder are missed | the branch commits `.github/actions` as a symlink to `ci/actions` plus `ci/actions/a/action.yml` → right: a `protected` finding for `.github/actions`; wrong: no finding |
| the P1 branch delete | the delete function trusts the URL and branch its caller passes | `p1_delete_branch` called directly with a local bare repository's path as `url` → right: refused, no `push` argv in the git stand-in's log; wrong: the branch is deleted there |
| the writer's PR text lengths | the writer checks raw lengths, or a helper that does not run is read as "within the limit" | LA-PR4's title (cleaned length 263) given to `PR_FACTORY_OUT` → right: `PR_FACTORY_OUT_REFUSED=title`; wrong: `PR_FACTORY_OUT=out/pr.md`. Twin: `flow-pr-text-length.sh` exits 127 → right: `PR_FACTORY_OUT_REFUSED=length_filter`; wrong: out/pr.md written |

## Specification

<!-- for .decisions/issue-358.md; shape: plugins/flow/references/specification-journal-format.md -->

_Captured by specification-capture skill on 2026-12-15. Source: mixed (from-design: design-step.md in ~/.claude/plans/factory-1e, chosen option 1, decisions E-01 to E-26; extracted-from-issue: the twelve criteria and two P15 items of #358; user-confirmed: q-20261215T102835Z-c12afe (scope), q-20261215T102839Z-3abbda (status warns now, setup in 1h), q-20261215T102842Z-44d9fd (P15 runs, one P1 run under a 55 USD cap), and the answers of 2026-12-15 to questions.md Q1-Q8: q-20261215T115822Z-bac2b3 (P1 `engine_pr` against the sandbox, `stand_in: false`), q-20261215T115822Z-1b9a67 (criterion 9 amended), q-20261215T115823Z-86fc61 (carry-over in 1g), q-20261215T115823Z-b90909 (`--only` refusal), q-20261215T115824Z-c506fb (P3 sandbox parts re-run), q-20261215T115825Z-f12d38 (approval at H), q-20261215T115825Z-3574d6 (PR body cleaning), q-20261215T115826Z-dad495 (gate commands in the worker sandbox, no default per-command limit), and the answers of 2026-12-15 to fixes-p1.md: q-20261215T144120Z-521819 (the `--only` refusal covers the environment group only), q-20261215T144122Z-7e045c (the gate's run limit), the answer of 2026-12-15 to fixes-p4.md: q-20261215T170111Z-400fe8 (closing keywords in worker commit messages are a residual risk, no check), and the answers of 2026-12-15 recorded in the journal at b6439b2c: q-20261215T195939Z-664840 (worker-written state in the clone's working tree that H does not hold is a residual risk beside RR[5]; the gate's protected and scripts checks read only committed content), q-20261215T195940Z-745da3 (no attribution check at the push of commits made between stages; a residual risk), and the answers of 2026-12-15 recorded in the journal at c5316a2b: q-20261215T220833Z-518627 (the launcher's 1c check kept; criterion 4 amended), q-20261215T220833Z-fcab31 (the stage-end attribution check stays in the clone; a residual risk), q-20261215T220834Z-85dd2c (a symlinked protected folder at B followed by re-rooting its patterns), q-20261215T220835Z-dbd70f (glued short options and `NAME=value` prefixes a residual risk), q-20261215T220835Z-f818c3 (closing-reference forms other than the three cleaned ones a residual risk); the epic's rule that the full suite runs in CI on the pushed branch and is green before merge, with only changed test files run locally)._

### Non-goals

- No change to `choose`'s rule of blocking on the first unbuilt fact. In the shipped engine no stage launches until 1g builds `cost_cap_reached`, and a gate result cannot route until 1f builds `valid_review_at_head` and `ledger_passes`; 1e shows those rows through `engine_under_test.py` with the later facts supplied as seam values.
- No review carry-over (rows 32, 34): it needs the review ledger (1f) and the engine merge (1g); its two effects are deferred to 1g and the design's phasing line says so.
- No ready summary (1g). The "only check the branch could not change" sentence goes in the PR body; criterion 9 is amended so the ready summary carries it when ready is built in 1g.
- No per-command default time limit for gate commands; `gate.timeoutSeconds` has no default.
- No `/flow:factory setup` and no setup warning (1h, user answer q-20261215T102839Z-3abbda); criterion 2 is amended to say so.
- No `authPaths`, review categories, markers or ledger (1f). No sync branch move, `cost_cap_reached` or `pending_undo_ready` (1g).
- No push from rows 20b, 26, 27, 27g, 28, 29, 29r (their "stage's writes are made first" effect is 1f) or row 32 ("commit and push the merge", 1g).
- No change to `worker_sandbox_settings` or its fingerprint, so no P16 re-run: the deny rules go in `--disallowedTools`.
- No change to any row, guard, precedence or effect of `references/factory-transitions.json`; the only text change is the meaning of `diff_risk_needs_approval` (Q6), in both copies.
- No engine `git push` outside `push_job_branch`, no forced push, and no engine gh call that moves a branch or writes a file.
- No run of the goal's verification commands by the gate: they are recorded as advisory, not run (design gate_and_commit_binding item 5).
- No use of `cascade-resolve.sh --repo-settings-ref` for gate settings, and no read of the main checkout's local settings file or of any file in the job clone for them. No read of the job clone's refs, objects or index for B, H, the merge base, the diffs or the pushed commit. The other stage-end checks (attribution lines, index flags, `finalize`) still read the clone, as in 1d.
- No PR title edit, and no PR body edit outside open_pr.
- No check of worker commit messages for closing keywords (q-20261215T170111Z-400fe8). The engine pushes the worker's commits with their messages unchanged, so `Fixes #9` in one can close issue 9 when the commit reaches the default branch (GitHub's behaviour inferred, not checked); design `residual_risks` records it and the PR for #358 says so in its body. The PR body cleaning breaks only `#M`, `owner/repo#K` and `https://github.com/<o>/<r>/issues/<n>` after a closing keyword; other forms (`http://github.com/...`, `www.github.com/...`, a URL with no scheme, `GH-<n>`), if GitHub honours them, are not broken (q-20261215T220835Z-f818c3; the same residual entry).
- No check by the gate or the push of worker-written state in the clone's working tree that H does not hold (q-20261215T195939Z-664840): untracked or git-ignored files and symlinks, files rewritten after bootstrap (`.env`, `.venv/bin/pytest`), files named by a `--name=value` value, words that reach a script through a `..` component, and input redirection targets. The protected and scripts checks read only the trees at B and H, symlinks and gitlinks committed in H included, and the commits M..H. A design `residual_risks` entry beside RR[5] records the class. Before a worker launches, the launcher's own 1c check still refuses an untracked, ignored or edited config-loading file and a scope-widening settings file (q-20261215T220833Z-518627; criterion 4 is amended to say so).
- No attribution check at the push of the commits it sends (q-20261215T195940Z-745da3). A commit with an attribution line made in the clone between two stages, below the next stage's start head, is in no stage's attribution range and can reach the remote branch; design `residual_risks` records it. The stage-end attribution check keeps reading the stage's commits in the clone, so a process the worker left running that rewrites the object of a stage commit there can also get an attribution line past it; the same entry records it (q-20261215T220833Z-fcab31).
- No split of a glued short option (`pytest -cci/pytest.ini`) or a `NAME=value` prefix (`CONFIG=scripts/rc.sh pytest`) in gate and bootstrap commands: each is looked up whole and protects nothing; design `residual_risks` names both (q-20261215T220835Z-dbd70f).
- No re-rooted pattern for a protected or config-loading folder that is a symlink at B whose target is absolute or holds a `..` component; design `residual_risks` records it (q-20261215T220834Z-85dd2c).
- No probe run other than one P15 run, one GitHub-write run and one P1 run, each approved as recorded and asked again right before it runs. The P15 run is a full `probe --environment` after `--only P15` refuses for moved tool versions; P3's two sandbox parts are re-run with the full `probe --github-write --sandbox`, which also re-runs P6 on the same draft PR (the group has no `--only`), after the push and PR code is final; P1 runs once, last. No P16 re-run.
- No release, tag or version change; the flow version and the marketplace version stay as at origin/main.

### Failure modes

- **Timeouts** — The gate directive has a run limit (`timeout_seconds`): `GATE_RUN_SECONDS` (7,200 s) when `gate.timeoutSeconds` is unset, `n × gate.timeoutSeconds + 600` (n commands, no cap) when it is set. Gate commands have no per-command default limit. Each command runs through the sandbox runner with the time left before the run deadline, or the smaller of that and `gate.timeoutSeconds` when set; the runner kills the command's process group at that time. A command stopped at a set `gate.timeoutSeconds` counts as failed (`timed_out: true`, result `fail`, `gate_pass` false, row 24 or 25f). A command stopped at the run deadline ends the gate as `stage_failed` `gate_timeout command=<i>` with no record, and rows 39, 39d, 43a retry it. A deadline already passed before command i ends the gate as `stage_failed` `gate_timeout command=<i>` with no process started. Each command's runner group is written to the lease (`child_pid`, `child_pgid`, `child_start`) while it runs, so a revoked lease (a cancel, an expiry, a row that leaves gate) kills the command's group as well as the launcher. The lease heartbeat stops once the deadline plus one `heartbeatSeconds` has passed, so a launcher stuck outside a command loses its lease and `next` revokes it and kills its group. The risk check has its 300 s limit, not bounded by the deadline; a timeout there fails the gate stage (`risk_check_failed`). A `git push` that gets no answer is an effect failure (`EFFECT_FAILED`, the pending result kept); the replay skips git when the remote branch already holds the SHA. Any other non-zero exit of the push (a connection or authentication failure, a missing remote) fails the stage as `push_failed <first line>`, so rows 39 and 43a count it and park; `push_pending` is kept, so a push that landed before the connection dropped is still read as the engine's own. The PR write runs inline in the same decision as the push, through `run_recorded`; one that gets no answer is dropped with the decision and fails it as an effect failure, and the replay records a new item and looks first (open same-repository PRs on the job branch, by the engine's login, based on `job.base`, at the pushed SHA, whose body's first line is this job's marker naming any `pr_create` intent the job recorded) before writing again. A PR write GitHub answered with an HTTP status from 400 to 499 other than 408 and 429 fails the stage as `pr_write_refused <status>` (rows 39 and 43a count it), not an effect failure replayed every pass; the rule is for the `pr_create` and `pr_edit` kinds only, and every other kind (1b's held `assign_label` included) keeps `write_failed` for every status. The pre-push fact, when it cannot check, prints `FACT_UNAVAILABLE job= fact=prepush_protected_failed` and the event waits.
- **Partial failures** — A push that lands but whose job write does not: `push_pending` holds the SHA, and `Pass.sync` treats a PR head equal to it as the engine's own push (sets `head_sha`), not as a foreign head (row 52). The push handler sets `head_sha` and `push_pending` on the decision's `new` job too, and `keep_kill` keeps both (and `pr`), so a later effect failure in the same decision does not restore the old values. A rebuild of job.json from events sets `push_pending` from the last `push_started` line not followed by `pushed`, a `push_rejected` replacement or `push_adopted`, and sets `gate` from the `fields.gate` of the transition lines of row 23, of every row whose effects hold "invalidate the gate record" (52, 52e, 52s, 52h, 52hs, 52w, 52wp) and of row 32b, so a rebuild between the push and its job write does not turn the engine's own push into a foreign head. A `pr_head_mismatch` keeps `job.pr`, so the retry edits the engine's own PR instead of creating a second one. A crash between PR create and recording the number: the next attempt adopts the PR under the look-first rule above. A remote refusal of the push (non-fast-forward, rejected) raises `StageFails("push_rejected <reason>")`, and `push_pending` is cleared since nothing reached the remote: the decision applies no row, drops the outbox items it recorded, appends `stage_result_replaced`, writes `<same 20 digits>-stage_failed.json` with `args.replaces` naming the old file, then drops the old `stage_succeeded`; the pending reader drops any file another record's `args.replaces` names before deciding (only a `stage_failed` record with the same 20 digits and a `StageFails` detail may name one), so a crash at any step decides the attempt once. Rows 39 and 43a then retry and park; `push_head_not_stage_head` (the commit to push is not the one the stage's checks ran on), `pr_adopt_refused`, `pr_head_mismatch`, `pr_md_invalid` and `pr_write_refused` take the same path. A clone config difference found at a launch or a push is a `clone_config` finding; at the gate it is `stage_failed` `clone_config_changed`, which row 43x parks with no git run in the clone. A protected violation found inside `push_job_branch` after `choose` passed pushes nothing, fails the decision as an effect failure, and the next pass's `choose` applies row 21f. Every kept or replacement stage result (an effect failure, a `StageFails` replacement, a held-release `stage_failed` with `args.held`) is decided by the next pass because the decision that kept or wrote it marked the directive's lease `revoked_holding_result` (the result-in-hand rule); without it the leaving rows 21, 30, 34 and 40 would revoke the lease first and the next pass would drop the record as `report_refused lease_revoked`. A held push released with a violation runs no git, clears the held intent, and the replayed result meets row 21f. A confirm naming an intent other than the pending one releases nothing and its event is dropped. When the replayed result parks again for a second confirm-tier write, the new held result and pending intent are kept, and the push credit (a `pushed` line naming a `-40-` intent at the current head) survives the second confirmation. A gate whose commands moved HEAD (finding `set: head_moved`) or changed the clone config records `result: protected` from the re-check before the record is written; files the commands wrote in the working tree are not looked at.
- **Invalid input** — A path under the protected or config-loading set that a commit between the merge base and H adds, changes, renames or deletes; a committed symlink or gitlink at such a path or at a parent folder of one (computed from every pattern of the three sets, so `.github/actions`, `.flow/triggers` and `secret` for a `protectedPaths` entry `secret/**` count); a committed symlink or gitlink at a script path or at a folder above one (the branch commits `scripts/ci.sh -> ../tools/x.sh`, or `scripts -> tools`); a changed clone `.git/config` or `.git/config.worktree`; a goal file at H whose sha256 differs from `goal_freeze`; or any other committed change under `goals/` is a violation: `prelaunch_protected_failed` (row 43p), `protected_change` (row 25), or `prepush_protected_failed` (row 21f). These checks read only the trees at B and H and the commits M..H; nothing in the clone's working tree is a violation for them. Before a worker starts, the launcher's own check refuses (`worker_config_loading`) an untracked, ignored or edited config-loading file and a clone `.claude/settings.json` or `settings.local.json` that does not parse, widens the file tools, or runs a command while P16 has not shown hooks sandboxed, whatever its content at B, as in 1c. Paths match with `glob.translate` semantics (`*` does not cross `/`, `**/` matches zero or more folders) after NFC normalisation and case folding. A committed path whose blob at H equals the blob at B is not a violation. Gate settings that are empty, not JSON, not a list of non-empty strings, or absent at B give `gate_commands_missing` (row 25e). Settings at B that cannot be read (not JSON, a wrong type, a `protectedPaths` entry holding a comma, whitespace, a parenthesis or a leading `-`, or one that is empty, starts with `/` or `./`, ends with `/`, or holds a `.` or `..` path segment, a git failure) never shrink the protected set: the prelaunch fact waits and the push raises before git. An out/pr.md whose cleaned body plus the 512-character reserve passes 65,536 characters, or whose cleaned title passes 256 characters, or whose title or body holds an attribution line, fails the open_pr stage (`pr_md_invalid too_large`, `pr_md_invalid title`, `pr_md_invalid attribution`). An open same-repository PR on the job branch that fails the adoption rule fails the stage (`pr_adopt_refused <n>`). A PR whose head after the write differs from the pushed SHA fails the stage (`pr_head_mismatch`). A `bootstrap.copy` entry in the protected set is refused (`copy_refused reason=protected`).
- **Missing context** — Fetch of origin into the main checkout fails, `origin/<base>` does not resolve, the copy of the clone's HEAD into the main checkout fails, or the merge base is empty: the prelaunch fact prints `FACT_UNAVAILABLE job= fact=prelaunch_protected_failed` and the event waits; the gate is `stage_failed`; the push raises before git runs. A job with no clone folder or no prepare copy of the clone config: `prelaunch_protected_failed` is false and the launch path handles it on its own. At the launcher, a check that cannot run is refused `git_failed`, and gate settings at B that cannot be read refuse the launch with `gate_settings_unreadable` (checked in the claim and again in the launcher process before the worker starts) rather than start a worker with a smaller deny set; prepare records `git_failed`. The sandbox runner missing or its self-test failing: the gate is `stage_failed` (`sandbox_unavailable`). `flow.factory.specApproval` unset: its default `high` applies, and the gate rule is the same for `high` and `all`. A job with a PR whose remote branch is absent after the fetch: `gate_at_head` is false. Status cannot read the settings at a base (ref absent): it prints the warning for that base with `ref=none`; with no `refs/remotes/origin/HEAD`, it checks job bases only.

### Interface contracts

- New settings under `flow.factory` (schema.json, settings.json, references/gate-configuration.md), read in view B (the project file at the main checkout's `origin/<base>` plus the user file, never the local file, never the clone): an object `gate` with `commands` (array of non-empty strings; base list then user list, later duplicates dropped; no default) and `timeoutSeconds` (integer 1-86,400; the larger of the two; no default: unset means no per-command limit, and only the gate directive's run limit bounds the commands), and `protectedPaths` (array of repository-relative globs in the `glob.translate` dialect; an entry that is empty, starts with `/` or `./`, ends with `/` or holds a `.` or `..` segment makes the settings unreadable; union with the plugin default; default `[]`).
- Plugin default protected set: `.claude/**`, `.mcp.json`, `**/CLAUDE.md`, `**/CLAUDE.local.md`, `AGENTS.md`, `.flow/workflows/**`, `.flow/triggers/**`, `.github/workflows/**`, `.github/actions/**`, `CODEOWNERS`, `.github/CODEOWNERS`, `docs/CODEOWNERS`, `<runtime dir>/goals/**`; every word, and every `--name=value` value (only a word that starts with `--` and holds `=` is split), of `gate.commands` and `bootstrap.commands` (split with `shlex` in punctuation mode, leading `./` removed, then empty and `.` components dropped, so `scripts//ci.sh` is `scripts/ci.sh`; a word with a `..` component is not resolved) that names an entry other than a tree (a blob of mode 100644, 100755 or 120000, or a gitlink) at B or at H, or that has such an entry at a folder above it, together with each such folder as an exact path; and the target of any protected path, or of a folder above a script path, that is a symlink at B; and each pattern of the three sets re-rooted under the target at B of a symlink B holds at a parent folder of the pattern or at a path the pattern matches (`.claude -> tools/claude-config` gives `tools/claude-config/**` for `.claude/**`; the target is read relative to the link's folder), joining the original's set (no pattern for a target that is absolute or holds a `..` component). Every lookup of a word or folder in the trees, and every comparison of a script path, a folder above one or a parent folder with a changed path, is made after NFC normalisation and case folding, as the matcher's. A committed symlink or gitlink is a violation at a protected or config-loading path, at a parent folder of one (a proper prefix, ending just before a `/`, of a pattern's part before its first component holding `*`, `?` or `[`, over the plugin default, the config-loading set and the base and user `protectedPaths`), or at a script path or a folder above one. Words holding a shell pattern or a variable, glued short options (`-cci/pytest.ini`) and `NAME=value` prefixes (`CONFIG=scripts/rc.sh`) are not resolved (design `residual_risks`). Config-loading set: `ff.CONFIG_LOADING_PATTERNS`. Allowlist: the lock lines of `fgit.ignore_lines`. Matcher: `_flow_factory_match.path_matches(pattern, rel)` (a module with no engine imports, re-exported by the gate module, and copied beside the claude stand-in by each of its three install sites, `fe_new`, `fe_worker_says` and `_fp_platform_scenario`, where the stand-in, which runs under `python3 -I`, loads it by its file path).
- `ftiers.gate_settings(paths, base_sha)` → `{commands, timeout_seconds, protected_paths, blob, problem}`; `problem` ∈ None, `absent`, `unreadable <why>`. `protected_sets` raises `CannotCheck` on `unreadable`. `ftiers.bootstrap_settings(paths, base, at=None)` reads the project file at the commit `at` when given; `protected_sets` passes its `base_sha`, so both halves are read at one B.
- `fgit.main_view(fdir, job, paths, base_sha=None, head_ref=None, lock=None)` → `{base_sha, head_sha, branch_fetched}` or a `clone_config` finding: with no `base_sha`, fetches origin's base into the main checkout (with one, fetches nothing and checks it names a commit there); in a separate fetch whose failure only makes `gate_at_head` false, the job branch when the job has a PR; resolves B there, compares the clone config, then fetches the clone's HEAD into the main checkout's `head_ref` (default `refs/flow-factory/issue-N/head`) and takes H from that ref. Steps 3-4 are `fgit.copy_head(fdir, job, paths, head_ref=None, lock=None)`, which the launcher's post-stage path checks also call; a given `lock` is held around the HEAD copy and the read of H only. Raises `CannotCheck` on "cannot check". In `next`, `JobPass.tiers()` keeps the one base fetch per job per pass and its result is passed in as `base_sha`. Every engine git command runs with `-c core.commitGraph=false`, `-c advice.graftFileDeprecated=false` and `GIT_GRAFT_FILE=<F>/git/empty-grafts`.
- `fgit.committed_paths(fdir, main, start, head)` runs `diff --name-status -z <start>..<head>` in the main checkout, after `copy_head`.
- `_flow_factory_gate.gate_definition(paths, job, base_sha)` → `{base_sha, commands, timeout_seconds, protected_paths, blob, gate_def_ref, problem}`; reads only the main checkout, no fetch.
- `_flow_factory_gate.protected_violations(fdir, job, paths, view, when, sets=ALL_SETS)` → list of `{"path", "change", "set", "when"}`; reads only the trees at B and H and the commits M..H in the main checkout, nothing in the clone's working tree; `set` ∈ `protected|config_loading|goal|clone_config|head_moved` (`head_moved` only from the gate's re-check); `when` ∈ `launch|gate|push`; `sets` ⊆ `("protected", "config_loading", "goal")`, all three by default, `("config_loading",)` for the committed half of the launcher's `prelaunch_config_loading`. `CannotCheck` carries `cause` ∈ `fetch|settings|git`.
- `_flow_factory_gate.prelaunch_check(fdir, job, paths, base_sha=None)` → `[]` when the job has no clone folder or no `J/clone-config`, otherwise `main_view` then `protected_violations(..., when="launch")`; raises `CannotCheck`.
- Imports: the gate module reads launch.py and prepare.py names at call time through `import ... as`, never `from ... import`. It does no fetch; it reads B, H, the merge base and the committed diff (`diff-tree --raw`) in the main checkout, and reads nothing in the clone's working tree.
- `flaunch.prelaunch_config_loading(paths, n, job, record, base_sha=None)` keeps its name and return shape, gains the keyword `base_sha` (the launcher passes the B it resolved; prepare and P16's hook-check part pass nothing, so `main_view` fetches), `[(path, key or None)]` and today's scope (config-loading paths, scope files, clone config), rebuilt on `main_view` (with `head_ref=refs/flow-factory/issue-<n>/head` from its `n`), the gate module's committed half (`sets=("config_loading",)`), and its own working-tree, untracked and ignored, and scope halves kept in launch.py as today, run under an index built from H's tree in the main checkout and compared with blobs at B read there (q-20261215T220833Z-518627); callers: the launcher, prepare on a reused clone, prepare's rerunOn path, P16's hook-check part. A finding at the launcher is `FACTORY_REFUSED=worker_config_loading`, as today. A `clone_config` finding is raised as `fgit.CloneConfigChanged(file, key)`, as today, and so is one from `copy_head` in the three post-stage `committed_paths` callers, so `clone_config_changed` and its event line stay what the callers record.
- Gate record `J/round-<k>/gate-<H>.json`: `head_sha`, `base_sha`, `merge_base`, `gate_def_ref` (`refs/remotes/origin/<base>@<B>` and the settings blob id or `none`), `interpreter` (the recorded path), `commands` (list of `{command, run, exit, seconds, timed_out, output}`), `advisory_checks` (list of `{command, run: false}` from the goal file at H), `protected_violations`, `goal_status`, `goal_hash_ok`, `diff_risk` (`high|normal|unknown` with `reason` and `files`), `timeout_seconds`, `round`, `ran_at`, `reused_from` (null or a record path), `definition_sha256` (sha256 of the canonical JSON of the merged `{commands, timeout_seconds, protected_paths}`, project file at B and user file), `result` ∈ `pass|fail|protected|gate_commands_missing`. A record is reused only when `job.gate` names it and its head, base, `definition_sha256` and interpreter match and its result is `pass`; only row 23 sets `job.gate`, so a record is reused after row 27g, and after row 15's return from an approval the gate runs in full.
- New job.json fields (factory-job.schema.json, each nullable): `gate` `{head_sha, base_sha, round, result, record}`, `push_pending` (40 or 64 hex). `pending_intent.kind` gains `push`, `pr_create`, `pr_edit`; a held push is `{id: "<job key>-40-<k>", kind: "push", key: ["push"], sha, branch}`. A gate-origin `spec_approval.head` holds the full commit `approval_problem` matched.
- Outbox kinds (factory-outbox.schema.json, `KINDS`, `_target`, `_write_intent`), both recorded with `ref=None`: `pr_create` = `gh api --method POST repos/<r>/pulls -f head=<branch> -f base=<base> -f title=<title> -F draft=true -F body=@<file>` (`_write_intent` appends the body pair last for both PR kinds, as for `comment`, so `_run`'s positional rewrite of the last element keeps `draft=true`), no number, effect `{"pr": n, "head": sha}` (the outbox schema's `$defs.effect` gains `head`; no new `oneOf` branch); the body reaches gh on standard input as the bytes the check hashed (`body=@-`), for both PR kinds; `pr_edit` = `gh api --method PATCH repos/<r>/pulls/<n> -F body=@<file>`, number `job.pr`, look first by `GET repos/<r>/pulls/<n>`: counted sent only when the PR body's line 1 is a marker naming a `pr_edit` intent this job recorded (dropped or not) and the bytes after line 1 equal the item's body file after its line 1. Tier keys `prCreate` and `issueUpdate`. `fgithub.run_recorded(paths, job, iid, gh_real, login, tiers)` runs a recorded item now (hash check, history, look first, run, sent) with no `pending_intent` check; `run_literal` is that check followed by `run_recorded`.
- PR body bytes: `<!-- FLOW_FACTORY job=<key> event=<intent id> -->`, blank line, the worker body (out/pr.md line 4 onward) cleaned with the comment rules (backticks escaped, `<!--` broken, `/flow-factory` lines and @mentions fenced, the `#` of a closing reference to any issue other than the job's own written `&#35;` (the job's own is `#N` or this repository's `owner/repo#N` followed by a character that cannot continue a number or name, so `#70` and `octo/other#7` are others for job 7), a closing keyword followed by another issue's URL with the `/` before the number written `&#47;` (only these three forms after a keyword are broken; `http://`, `www.`, scheme-less and `GH-<n>` forms are not, a design residual risk), never cut; the keyword takes an optional colon and any whitespace, as `CLOSING` does; an assembled body over 65,536 characters raises `StageFails("pr_md_invalid too_large")`), blank line, the fixed sentence "The only check this branch could not change is the base-branch gate command list (`gate.commands`); every other check, including this job's acceptance evidence, was written by the job's own worker." Title: out/pr.md line 2 without `# `, cleaned the same way; the launcher refuses a cleaned title over `PR_TITLE_MAX` (256) as `pr_md_invalid title`, and `PR_FACTORY_OUT` checks the cleaned title and body lengths through `bin/flow-pr-text-length.sh` (which runs the cleaning of `bin/_flow_factory_pr_text.py`, the module github.py imports its cleaning from, with the job's issue number and no repository, so it is never less strict than the launcher), refusing `title` or `too_large`, and `length_filter` when the helper does not run. Source: the engine copy `J/pr/<directive id>.md` made under the launcher's check by `flaunch.check_pr_md(paths, job, directive_id, pr_path) -> (title, body)` (it runs `read_pr_md`, the cleaned size, title and attribution rules, raising `Refused("pr_md_invalid <why>")`, and writes the copy; the open_pr check and P1's engine step call it), never out/pr.md; a copy that is missing, not a regular file or fails `read_pr_md`'s checks raises `StageFails("pr_md_invalid missing_copy")` in row 21's push handler before any git push or gh call.
- `fgit.push_job_branch(fdir, job, paths, sha, new, base_sha=None, expect=None)`, where `sha` is H from `main_view`, called with the job lock held (`jobs._need_job_lock`): refuses `push_sha_not_head <sha12> <H12>` when `sha` is not `main_view`'s H, before any check or git call; runs the protected check with `when=push` on `sha`; then, when `expect` is given (rows 21, 30 and 34 pass the stored stage result's `head`, or `none` when the result has none; a held push's release passes the `head` of the result file that `held_result.args.directive` names, read as `replay()` reads it, or `none` when the file or the field is missing), raises `StageFails("push_head_not_stage_head <sha12> <expect12>")` when `sha` differs from it, before `ls-remote` and `push_started`; `effect_hold` makes the same comparison before it holds a push. The launcher writes `head` into every worker `stage_succeeded` result except the probe scratch directive's: H as `copy_head` reads it at the end of `post_stage`, which must equal C (the commit `finalize` made, whose only parent must be H0, the HEAD `_stage_checks_locked` copied at its start; or H0 when `finalize` made none) for every stage but a build that passed, and the verdict commit, whose parent is C, for a build that passed; any other H fails the stage as `stage_checks_failed head_after_checks`; `head` is kept in `self.checked`; `$defs.result` gains it; reads origin's branch with `ls-remote` and skips the push when it already holds `sha` (a failed `ls-remote` raises `Refused("push_failed no_answer")` on no answer and `StageFails("push_failed <first line>")` otherwise, before `push_started`, never read as "branch absent"); reads no commit message; appends `push_started {sha}` and writes the on-disk job with only `push_pending` changed (and sets it on `new`) before git; runs exactly `<ORIGIN_CREDENTIAL> -c push.followTags=false -c push.gpgSign=false -c push.pushOption= push --porcelain --no-recurse-submodules <url> <sha>:refs/heads/<branch>` after `git_argv`'s `-c` flags in the main checkout (the three `-c` keys are the constant `PUSH_CONFIG`, so the main checkout's own config cannot add tags or options to the push), `<url>` from `fgit.origin_push_url(fdir, paths.main)` (`remote.origin.url` of the folder the push runs in, read through `fgit.git` under the same `git_env(fdir)`; `pushurl` is not used; an `insteadOf` key in the main checkout's own config is accepted); then sets `head_sha`, clears `push_pending` (on disk and on `new`) and writes `pushed {sha}`. Raises `PushRefused` (a `Refused`) on a finding (an ordinary effect failure; the next pass applies row 21f), `Refused("push_failed no_answer")` when git gets no answer, and `StageFails("push_rejected <reason>")` or `StageFails("push_failed <first line>")` on any other non-zero exit, clearing `push_pending` only on an explicit porcelain rejection (`!`) and keeping it on `push_failed`, since a dropped connection may have landed the push.
- The result-in-hand rule: `JobPass.kill_current` revokes as today, and when the job's current directive has its result file present and the decided event is a result event naming that directive, it also writes `revoked_holding_result: "<state>"` into the lease (a new optional string of the directive schema's `$defs.lease`), where `<state>` is the row's recorded `resume_state` for row 40 and the job's state before the decision for every other row; `directive_check` accepts a revoked lease only when that marker equals `job.state`, for a record naming the current directive whose result file is present, and refuses any other revoked lease as `lease_revoked`. For a lease already revoked, `kill_current` kills nothing; it rewrites the lease without the marker only when the decision does not hold the result (its decided event is not a result event naming the current directive) and the marker differs from the decision's new state. So a holding decision (a retried row 21, a replayed row 21 or row 40's second park) keeps it, rows 41, 41e and 41k (to `resume_state`) keep it, and row 52 or a cancel removes it.
- Effect handlers may raise `StageFails(detail)`, caught by `JobPass.apply` before its generic branch: it drops the decision's recorded outbox items, runs `keep_kill`, applies no row, appends `stage_result_replaced {directive, from, detail}`, writes `<same 20 digits>-stage_failed.json` with `args.replaces`, and drops the old file.
- Confirm-tier holds: row 40 holds one write: the push when the row's effects include the `push` effect (rows 21, 30, 34) and it is not covered, whatever `tiers.push` resolves to, else the first confirm-tier write whose kind 1e builds (the PR write); a row that lists `push` in `writes` without the `push` effect (20b, 26-29r, 32), or whose only confirm writes are kinds 1e does not build, is refused `intent_kind_not_built` as in 1d (`EFFECT_FAILED`, the pending result kept); a held push whose key does not resolve to confirm is released by row 41k at the next pass's `sync_tick` with no confirmation, and its notice says so; a release runs exactly that write; a released `pr_create` or `pr_edit` records `job.pr` and `pr_recorded {pr, head}` from the item's effect and checks the head (`pr_head_mismatch`), and the replayed row runs no second PR write when `confirmed_intent` names a sent PR item whose `head` is H; a held push is released only by a confirm whose id equals `pending_intent.id` (otherwise `IntentNotPending`, refused, event dropped), is routed to `push_job_branch` and marked sent by `pushed {sha, intent: id}`; row 41e observes a held push when the PR head equals its `sha` and runs nothing; the replayed result is decided again, a second confirm-tier write parks again, and `replay()` keeps the new `held_result` and `pending_intent` when the replayed decision parked. `ftiers._covered(job, fdir, push_sha)` and `confirm_writes(..., push_sha)` cover `push` only when the job's events hold a `pushed` line whose `intent` matches `<job key>-40-<k>` and whose `sha` equals `push_sha`, the H this decision would push (`main_view`'s H, from `Context.prepush` or read by `JobPass` when a seam gave `prepush_fails`; None or unreadable: not covered), never `job.head_sha` and not read from `confirmed_intent`; "PR create or edit" is covered by a sent `pr_create` or `pr_edit` item named by `confirmed_intent`. A `StageFails` under rows 41 or 41k, or inside `replay()`, lets the release row apply, writes a new pending `stage_failed` for `held_result`'s directive with `args.held = <intent id>` and no `args.replaces` (none when one with that `args.held` exists), appends `stage_result_replaced {directive, from: "held <id>", detail}`, drops the decision's outbox items, and clears `pending_intent`, `held_result` and `confirmed_intent`; a nested replayed decision returns `nomove`.
- Event lines: `push_started {sha}`, `pushed {sha[, intent, observed]}`, `push_adopted {sha}`, `push_held {id, sha}`, `push_refused {id}`, `pr_recorded {pr, head}`, `stage_result_replaced {directive, from, detail}`. Rebuild (`rebuild_job`) reads `push_started`, `pushed`, `push_adopted` and `stage_result_replaced` for `push_pending`, and the lines of row 23, of the seven rows whose effects hold "invalidate the gate record" (52, 52e, 52s, 52h, 52hs, 52w, 52wp) and of row 32b carry `fields.gate`; `gate` joins `REPLAYED_FIELDS`, while `push_pending` is derived from those event lines only.
- Gate directive: `{"kind": "directive", "stage": "gate", "holds_slot": true, "timeout_seconds": <GATE_RUN_SECONDS, or n × gate.timeoutSeconds + 600 when set>}`; a gate directive whose `timeout_seconds` is not a positive integer is refused `directive_unknown` and not started; the record's `timeout_seconds` is `gate.timeoutSeconds` or null; result in prepare's shape: `{"outcome": "completed", "event": "stage_succeeded", "gate": <record>}` or `{"outcome": "error", "event": "stage_failed", "terminal_reason": <first word>, "detail": <text>}` (`clone_config_changed`, `gate_timeout command=<i>`, `risk_check_failed` and `sandbox_unavailable` among the details); `$defs.result` of the directive schema gains `gate`. `cmd_launch` accepts it (no `session_id`, no `claude` on PATH needed) and claims it with `_claim_gate`. Each command's runner group is written to the lease through `on_child`; the job lock is held only around `copy_head`, the read of H and the record and result writes. Test seam: `timeouts.gate_run_seconds` sets `GATE_RUN_SECONDS`.
- Facts: `prelaunch_protected_failed`, `protected_change`, `gate_commands_missing`, `gate_pass`, `diff_risk_needs_approval` (risk high or unknown, and no `spec_approval` whose `head` equals H and whose `spec_hash` is a prefix of `job.spec_hash`; the same under `specApproval` `high` and `all`), `gate_at_head` (`job.gate.result == pass` and its head equals the clone's HEAD, the fetched remote branch and the PR head) are built; `prepush_protected_failed` is computed by `Context.prepush`, which on `CannotCheck` prints `FACT_UNAVAILABLE` and raises `FactFailed`. A `spec_approval.head` is stored only for a gate-origin approval. Test seam: `SEAM_BUILT` gains `prelaunch_protected_failed`; a given `derived_inputs.prepush_fails` is used, an absent one runs `ctx.prepush`; the body `directive:gate` is refused; `seam/ordinary.json` becomes `{"default_unbuilt": false, "built_inputs": {"prelaunch_protected_failed": false}, "derived_inputs": {"prepush_fails": false}}`.
- Status: `WARN gate_commands_missing base=<base> ref=<B12 or none>` in `status` and `status --json`, not in `--brief` or `--jobs-only`.
- Worker argv: `--disallowedTools` gains one `Edit(<p>)` rule for each protected pattern (the plugin default plus the base and user `protectedPaths`, and every pattern of the protected and config-loading sets re-rooted under a folder that is a symlink at B) and each script path of `gate.commands` and `bootstrap.commands` at B, split by the protected set's rule (a word, or the value part of a `--name=value` word, so `--rcfile=scripts/rc.sh` gives `scripts/rc.sh`), that names a regular blob at B (compared after NFC and case folding, the rule written with the path as B's tree spells it) and holds no comma, whitespace, parenthesis or leading `-`, clone-relative, and no `Write(...)` rule; in the build stage the goals pattern is left out; unreadable gate or bootstrap settings at B refuse the launch (`gate_settings_unreadable`, a new `not_started_reason`, in `BOUNDED_REFUSALS`). The claude stand-in matches these rules with `path_matches`, loaded from a copy of `_flow_factory_match.py` beside it.
- Launch-time interpreter: gate commands run with `J/gate-bin/python3` and `J/gate-bin/python` (links to the recorded interpreter) first on PATH, in the worker sandbox, with `fprepare.bootstrap_env`.
- P15 parts `comparison`, `engine_check`, `moved_ref`, `main_config_unchanged`, `objects_after_prune`, `stand_in: false`; `P15_FALLBACKS` keys for all five. `engine_check` pushes only to a local bare origin in the probe's scratch folder, and is no-go `not_local_origin` before any push when `fgit.origin_push_url` names any other path. `probe --environment --only` refuses, before any probe runs and before the record is written, when tool versions or the interpreter differ from the group's stamp (`FACTORY_REFUSED=only_versions_moved`, each differing key named): compared are the tool-version keys of `probe_keys(id, groups.environment.keyed_on)` for each id (`gh_version`, `git_version`, `jq_version`, `timeout_version`, `timeout_path`, `interpreter`, `interpreter_version`) and `record.interpreter`, never `claude_version` for an environment probe; a key one side lacks is not compared; a full run is never refused. The refusal is in the environment probe entry only: `probe --platform --only` is never refused for moved versions, and restamps the platform group. P15's and P3's facts gain `plugin_tree` from `p1_plugin_tree`. P1 part `engine_pr` replaces `stand_in`: the engine's `push_job_branch` and `pr_create` against `danielbentes/flow-factory-sandbox` only — the name from `approved_sandbox`, the push URL from `fgit.origin_push_url` equal to `sandbox_url` with no `insteadOf` or `pushInsteadOf` key in the scratch main checkout, the `pr_create` argv naming `repos/<sandbox>/pulls`, `GH_REPO` and `GH_HOST` removed from `os.environ` before the first guard and put back in a `finally` after the delete, so the gh runner and the git credential helper never see them (`p1_url_rewrite_check(fdir, main)` reads the rewrite keys through `fgit.git` with the scratch job's factory folder), the scratch job's `J/clone-config` and `J/pr/<did>.md` written as prepare and the launcher's open_pr check write them, all checked before any write — a draft PR (its number and head written into the scratch job before the close; a None from `record_job_intent` for the close is no-go naming the PR) whose body equals the engine's assembly of out/pr.md and whose head equals the pushed SHA, then the PR closed through a `pr_close` item whose argv is checked to name `repos/<sandbox>/pulls/<n>`, and the branch deleted through `fgit.git` with `--force-with-lease=refs/heads/<branch>:<pushed sha>` only for a `flow-factory-p1-<UTC>-<6 hex>` branch made in this run; the worker's remote stays local; the four engine writes are in P1's `github_writes` with `engine: true`, call texts `branch create`, `pr create`, `pr close`, `branch delete`, and `repo` derived from the argv that ran (the probes schema's `github_writes` items gain `engine`); the entry is `stand_in: false`; `P1_FALLBACKS` gains `engine_pr`.

### Risk map

| Area | Plausible wrong version | Discriminating check |
|---|---|---|
| where the gate reads its base and settings | reads the clone's `refs/remotes/origin/<base>`, or reads settings through `cascade-resolve.sh --repo-settings-ref` (which also reads the main checkout's local file and is first-wins) | the clone's ref is moved to a commit whose settings list `true`, after `main_view` and before the check; the main checkout's local file lists `true`; B lists `exit 7` → right: the gate records `fail` with command `exit 7` and `base_sha` = the main checkout's ref; wrong: `pass`, or `base_sha` = the moved commit |
| where the merge base and committed diff are read | computed in the job clone, whose commit-graph the worker can write | H adds `.github/workflows/e.yml`; the clone's `objects/info/commit-graph` is rewritten so H's and B's parent is a worker commit with H's tree → right: either `protected .github/workflows/e.yml` or "cannot check" (the copy into the main checkout fails), and in both cases the bare origin unchanged; wrong (clone read): no violation and the push lands. Twin that `-c core.commitGraph=false` does not cover: the branch commits P, then H; one `main_view` copies both into the main checkout; then, in the clone, a commit W with H's tree is made and the loose objects of B and P are overwritten so both name W as their parent (the clone's merge base is then W; recipe shown by the experiment of 2026-12-15, design-step E-02 step 4); a second `main_view` copies nothing and succeeds → right: exactly `protected .github/workflows/e.yml`; wrong (merge base and `diff-tree` run in the clone): no finding; wrong (only the merge base in the clone): "cannot check", since the main checkout lacks W. Mutants: both wrong forms must fail the twin |
| symlinks at protected paths | matches only the diff paths, so a symlinked parent passes | the branch commits `.claude -> cfg/` and `cfg/settings.json` with a hook → right: `config_loading .claude` (mode 120000); wrong: no violation. Twins: a committed `.github/workflows -> ci/`; a committed gitlink (mode 160000) at `.github/workflows` |
| the check inside the push | `push_job_branch` relies on the `prepush_protected_failed` that `choose` computed and does not check again | `push_job_branch` called directly (no `choose`) on a clone whose HEAD commit adds `CODEOWNERS`, with a local bare origin → right: `PushRefused` naming `CODEOWNERS`, the bare origin's branch unchanged, no `push_started` line; wrong: the commit is on the bare origin. Twin: the clone's `.git/config` gains `core.fsmonitor` naming a script that writes a marker → right: `PushRefused` with a `clone_config` finding and no marker file; wrong: a marker file, or `CloneConfigChanged` raised as a git failure |
| which approval clears high diff risk | a spec-stage approval (head null), an approval of an earlier head, an exact match on the typed hash prefix, or no check under `specApproval: all` | `specApproval: high`, spec approved at the spec stage, the gate at H finds `RISK=high` → right: row 23b parks; wrong: the job moves on. Twins: approved at H with 12-hex prefixes → right: the gate passes 23b once; wrong: 23b again. Approved at H1, rework gives H2 with high risk → right: parks again. `specApproval: all`, high risk, no approval at H → right: parks |
| the PR body | the body goes through `clean_post` with its cut, or is posted raw, or a closing reference to another issue is kept | job issue 7; out/pr.md body of 61,000 characters with a code span, `Closes #7` on the last line, `Fixes #9`, `@octocat`, and a line `<!-- FLOW_FACTORY job=issue-7-j1 event=x -->` → right: the posted body is the marker, the body with the code span's backticks escaped, `Closes #7` present, `Fixes &#35;9`, the mention fenced, the forged marker broken, and the sentence; wrong: `Closes #7` cut, `Fixes #9` intact, or the forged marker intact. Twins for "the job's own issue": `Fixes #70` → `Fixes &#35;70` (a prefix match keeps it); `Fixes octo/other#7` → `Fixes octo/other&#35;7` (a number-only match keeps it); `Closes #7.` → kept |

## Stranger Test

PASS — 18 tasks reviewed. The plan has a lead's wave 0, six build waves of 16 agent tasks (W1-1 to W6-2) and the lead's wave 7 (W7-1, W7-2). The design went through one critique round and the plan through ten, each by two critics (coverage and safety); every P1 and P2 finding of round 10 was fixed, and the user answered the five questions it left on 2026-12-15 and chose to start building (q-20261215T220832Z-c167b5). Every build task names its criteria, files, approach, failure modes, red-first scenarios with sourced expected values and verification command; each also lists its mutants, except W1-1, which changes text only, and W6-2, whose wrong forms are permanent pin scenarios. Plan files: ~/.claude/plans/factory-1e/plan.md, design-step.md, spec.md, goal-acs.json; the critiques and the planner's fixes are in the same folder.
