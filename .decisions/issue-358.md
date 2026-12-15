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
---
