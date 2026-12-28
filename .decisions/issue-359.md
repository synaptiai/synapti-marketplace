---
issue: 359
created: '2026-12-27T19:27:56Z'
artifacts:
- type: workflow-run
  captured_at: '2026-12-27T19:27:56Z'
  workflow: start-issue
  run_id: 2026-12-27T192728Z-issue-359
  status: active
- type: escalation-asked
  captured_at: '2026-12-27T20:53:36Z'
  question_id: q-20261227T205335Z-763098
  blocking: 'no'
  class: decision
  command: flow:start
  situation: Review routing needs low/medium/high risk levels and a default model
    for each; no source defines low or medium.
- type: escalation-asked
  captured_at: '2026-12-27T20:53:36Z'
  question_id: q-20261227T205336Z-f01a81
  blocking: 'no'
  class: permission
  command: flow:start
  situation: No probe shows Claude Code runs a review dispatch on the model it is
    given; the design makes the model half of routing wait for a P1 check.
- type: escalation-asked
  captured_at: '2026-12-27T20:53:37Z'
  question_id: q-20261227T205336Z-fd5237
  blocking: 'yes'
  class: decision
  command: flow:start
  situation:
  - Criterion 7 needs the trust list to resolve like /flow:merge's; design item 5
    records your paths via setup
  - which is phase 1h and does not exist.
- type: escalation-asked
  captured_at: '2026-12-27T20:53:37Z'
  question_id: q-20261227T205337Z-e80b3a
  blocking: 'yes'
  class: decision
  command: flow:start
  situation:
  - Row 30 (rework) posts the resolution marker and replies; the table classes it
    1f
  - the design phasing says 1g. The marker is settled as 1f by criterion 3; replies
    are named by no criterion.
- type: escalation-asked
  captured_at: '2026-12-27T20:53:38Z'
  question_id: q-20261227T205338Z-e22a59
  blocking: 'yes'
  class: permission
  command: flow:start
  situation: The P6 item needs /flow:merge to read the engine's markers; the recorded
    P6 posted only FLOW_FACTORY markers. A new part merge_reads_marker needs a GitHub-write
    sandbox run.
- type: escalation-asked
  captured_at: '2026-12-27T20:53:39Z'
  question_id: q-20261227T205338Z-8bfce9
  blocking: 'no'
  class: decision
  command: flow:start
  situation:
  - On a ready job
  - sync never raises github_change for new or edited PR markers
  - so criteria 5 and 6 cannot fire; the design names no behaviour for a lasting marker
    read failure.
- type: escalation-asked
  captured_at: '2026-12-27T20:53:40Z'
  question_id: q-20261227T205339Z-4292f6
  blocking: 'no'
  class: decision
  command: flow:start
  situation: Design item 4 counts any later resolution marker (merge reads only the
    last); stages item 8 names out files and env keys that differ from shipped code;
    the 1e journal mentions review/rework PR body ed
- type: escalation-resolved
  captured_at: '2026-12-27T23:11:21Z'
  escalation_field: options
  outcome:
  - 'Three levels: low=haiku'
  - medium=sonnet
  - high and strongest=opus; low only when no category hits and both risk checks are
    normal
  question_id: q-20261227T205335Z-763098
- type: escalation-resolved
  captured_at: '2026-12-27T23:11:22Z'
  escalation_field: options
  outcome: No paid run; build the model half and document it as not checked
  question_id: q-20261227T205336Z-f01a81
- type: escalation-resolved
  captured_at: '2026-12-27T23:11:22Z'
  escalation_field: options
  outcome: Engine uses its own lookup in 1f; status and runner.log name the install
    and user file it read
  question_id: q-20261227T205336Z-fd5237
- type: escalation-resolved
  captured_at: '2026-12-27T23:11:23Z'
  escalation_field: options
  outcome:
  - Build replies in 1f
  - as the table classes them
  question_id: q-20261227T205337Z-e80b3a
- type: escalation-resolved
  captured_at: '2026-12-27T23:11:24Z'
  escalation_field: options
  outcome:
  - Approve one run after review converges
  - asked again right before it starts
  question_id: q-20261227T205338Z-e22a59
- type: escalation-resolved
  captured_at: '2026-12-27T23:11:25Z'
  escalation_field: options
  outcome: Build detection in 1f; a lasting read failure waits with no bound and prints
    MARKER_READ_FAILED
  question_id: q-20261227T205338Z-8bfce9
- type: escalation-resolved
  captured_at: '2026-12-27T23:11:26Z'
  escalation_field: options
  outcome:
  - 'Edit the design: latest marker only'
  - shipped file names and keys
  - route in in/review-route.env
  - no PR body edit
  question_id: q-20261227T205339Z-4292f6
- type: escalation-asked
  captured_at: '2026-12-28T03:15:01Z'
  question_id: q-20261228T031500Z-3ee836
  blocking: 'yes'
  class: permission
  command: flow:start
  situation:
  - A macOS CI part is fixed by a test file's sorted position mod 17. With the name
    e2e-factory-markers.test.sh
  - two macOS parts come to about 77 and 67 minutes
  - over the 60-minute job limit.
- type: escalation-asked
  captured_at: '2026-12-28T03:15:02Z'
  question_id: q-20261228T031501Z-2a1453
  blocking: 'no'
  class: decision
  command: flow:start
  situation:
  - The markers file is estimated at 30.4 Linux minutes
  - 0.4 over the 30-minute bound
  - on estimated rates.
- type: escalation-resolved
  captured_at: '2026-12-28T11:20:02Z'
  escalation_field: options
  outcome: Rename to e2e-factory-engine-markers.test.sh (no part known to be over
    the limit)
  question_id: q-20261228T031500Z-3ee836
- type: escalation-resolved
  captured_at: '2026-12-28T11:20:03Z'
  escalation_field: options
  outcome: Name the third file now in W0; create it only if the wave-5 measurement
    is over the bound
  question_id: q-20261228T031501Z-2a1453
---
