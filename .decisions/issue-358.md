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
---
