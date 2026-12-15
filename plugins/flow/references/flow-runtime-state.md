# Flow runtime state — the `.flow/` directory

The flow plugin's runtime layer stores project-local execution state in the runtime directory: `flow.runtime.stateDir`, default `.flow`, a path relative to the repository top. Every reader and writer takes it from `bin/flow-runtime-dir.sh` (Python callers from `runtime_dir()` in `bin/_repo_dir.py`). A value that is absolute, starts with `~`, has a `..` component, or does not end inside the repository with no symlink on the way prints one warning naming the setting and `.flow` is used. In this document and the other references, `.flow/` stands for the runtime directory. It is not the per-user state directory (`FLOW_STATE_DIR`, default `~/.claude/flow-state`). This document describes what lives there, what's tracked vs gitignored, and how the layer composes with the existing decision journal at `.decisions/`.

## Directory layout

```
.flow/
├── goals/<id>.goal.yaml              # FlowGoal contracts (tracked)
├── workflows/<id>.workflow.yaml       # FlowWorkflow definitions (tracked; rare overrides)
├── triggers/<id>.trigger.yaml         # FlowTrigger configs (tracked)
├── watch/                             # issue-watch snapshots (ignored by a `.gitignore` of `*` that flow writes inside it)
├── questions/<id>.yaml                # stored escalations: bin/flow-question.sh (not committed: a `.gitignore` of `*` that flow writes inside it)
└── runs/<ISO-timestamp-id>/           # FlowRun records (per-developer; see Gitignore policy)
    ├── run.yaml                       # the run document
    ├── activities/<NNN>-<name>.yaml   # sequence-numbered FlowActivity records
    ├── events.jsonl                   # append-only event ledger
    ├── .lock                          # flock target for activity/evidence appends
    ├── last-verdict.json              # most-recent evaluator verdict (replace-semantics; consumed by next-turn delta computation)
    ├── .verdict.lock                  # per-target flock for verdict writes (separate from .lock so replace and append progress concurrently)
    └── evidence/                      # FlowEvidence sidecars + raw output
        ├── <id>.evidence.yaml
        └── <id>.txt
```

## Gitignore policy

`/flow:setup` adds these lines to the project's `.gitignore` when they are missing:

```
.claude/settings.flow.local.json
.claude/*.lock
.flow/watch/
<journal dir>/auto-log/
<journal dir>/*.lock
.flow/goals/*.lock
```

The two lock lines cover the `<journal dir>/issue-N.md.lock` that `bin/journal-append.sh` leaves beside a journal and the `<id>.goal.yaml.lock` that `bin/flow-goal-record.sh` leaves beside a goal file.

It does not ignore `.flow/runs/`. Add that line yourself to keep run records out of commits:

```
# Per-developer runtime records (add this line yourself)
.flow/runs/

# Team-shared contracts (tracked)
# .flow/goals/*.goal.yaml
# .flow/workflows/*.workflow.yaml
# .flow/triggers/*.trigger.yaml
# .flow/review-exceptions.md
```

Rationale:
- **`runs/`** (activities, events and evidence sidecars) is session-bound, per-developer execution noise. Committing it would bloat history and surface non-reproducible artifacts.
- **`goals/`** and **`workflows/`** are intentional team contracts — teams may want to share goal contracts across developers (e.g., a project-wide quality goal). The schemas keep these files diff-friendly.
- **`questions/`** holds the escalations `bin/flow-question.sh` stores (`references/escalation-format.md`): one `<id>.yaml` per question, with the six fields, the options with the recommendation first, the blocking level, the `class` of the place that asked (`decision`, `permission` or `default`, `references/ask-policy.md`), `status` (`open`, `answered`, `withdrawn`), the issue, pull request and FlowRun, the command that asked, and when it was asked and answered or withdrawn. The helper reads and writes them at the repository top, from any directory below it (`from_repo_top()` in `bin/_repo_dir.py`, as for the goals), so a question added in `packages/app` is the one `/flow:status` and `/flow:resume` list at the top. They are per-developer state and are not committed: the directory ignores itself with a `.gitignore` of `*`, written the first time a question is stored, so a repository that never ran `/flow:setup` does not commit them either. Writes take `questions/.lock` (and `questions/.update.lock` around an answer or a withdrawal) and go through `bin/_journal_atomic.py`; a new record is created exclusively, so two concurrent `add` calls never share an id.
- **`triggers/`** holds `<id>.trigger.yaml` files, the shared trigger configs. Flow reads only files with that suffix; it has no per-developer trigger file.

Teams wanting fully-private goals add `.flow/goals/` to their personal `.gitignore`. The helper writes don't depend on git state.

## The factory's job clones

The factory (`bin/flow-factory.sh`) runs each job in a clone of its own, outside the repository, in the worker area: `<root>/<owner>_<repo>-<12 hex digits>/`, where the root is `flow.factory.worktreeRoot`, else `$XDG_STATE_HOME/flow-factory`, else `~/.local/state/flow-factory`, and the hex digits are the start of the sha256 of the main checkout's real path. Below it, `worktrees/issue-N/` is job N's clone and `jobs/issue-N/` holds its `io/in`, `io/out` and `state` folders (mode 0700). A worker also gets a short temp folder of its own outside the worker area, `/tmp/ffj-<12 hex digits>` (the start of the sha256 of the job's `io` folder path, mode 0700), named by `CLAUDE_CODE_TMPDIR`; a launch is refused while a link, a file or another user's folder is in its place, and the folder is removed when the job ends. The prepare step writes two ignore rules into each clone, so the files flow leaves there never make its tree dirty: `<runtime dir>/runs/.gitignore` holding `*`, and these lines in the clone's `.git/info/exclude`, each added once:

```
<runtime dir>/goals/*.lock
<runtime dir>/watch/
.claude/*.lock
<journal dir>/*.lock
<journal dir>/auto-log/
```

Neither is a tracked file, so neither reaches a commit.

## Atomic writes

All `.flow/` writes go through `bin/_journal_atomic.py` (or one of its wrappers):

| Helper | Writes |
|---|---|
| `bin/flow-goal-record.sh` | `.flow/goals/<id>.goal.yaml` (create and update-lifecycle modes; remove-achieved removes it, for a factory worker only), at the repository top wherever below it the helper runs: the directory `bin/flow-active-goal.sh` (and so the Stop hook and the merge gate) reads, and `bin/flow-runtime-dir.sh --goals` names (`from_repo_top()` in `bin/_repo_dir.py`) |
| `bin/flow-record-activity.sh` | `.flow/runs/<id>/activities/<NNN>-<name>.yaml` + appends `events.jsonl` |
| `bin/flow-record-evidence.sh` | `.flow/runs/<id>/evidence/<id>.evidence.yaml` + optional `<id>.txt` |
| `bin/journal-record.sh` | `.decisions/issue-N.md` (or `session-YYYY-MM-DD.md` with `--session`) manifest entries (not `.flow/`) |

Atomicity guarantees:
- `O_NOFOLLOW` on lockfile + target — symlinks rejected atomically
- No write through a symlinked directory: when `.flow`, `.flow/runs`, a run directory, `.flow/goals` or the journal directory is a symlink (a repository can commit one pointing outside the checkout), the helper creates and writes nothing and exits 2. Command blocks create these directories with `bin/flow-mkdir.sh`, which applies the same rule, never with `mkdir -p`
- `fcntl.flock(LOCK_EX)` — serializes concurrent writes
- `tempfile.mkstemp` + `os.rename` — POSIX-atomic publish
- `os.fsync` on file + directory fds — durable across power loss

If your code needs to write under `.flow/`, use one of these helpers. Direct file writes will work but skip the atomicity defenses, which becomes painful at scale.

## Composition with `.decisions/`

The decision journal at `.decisions/issue-{N}.md` remains the primary audit trail. The `.flow/` runtime layer COMPLEMENTS it:

| Question | Lives in |
|---|---|
| What decisions were made and why? | `.decisions/issue-{N}.md` (manifest frontmatter + body) |
| What activities ran in this execution attempt? | `.flow/runs/<id>/activities/*.yaml` |
| What's the goal's contract + lifecycle state? | `.flow/goals/<id>.goal.yaml` |
| What evidence proves AC1? | `.flow/runs/<id>/evidence/<id>.evidence.yaml` |
| When did the goal transition from active to achieved? | `.decisions/issue-{N}.md` manifest (`goal-evaluation` artifact) |

Every `.flow/` mutation that has long-term significance ALSO writes a journal manifest artifact (`goal-created`, `goal-evaluation`, `workflow-run`, `evidence-captured`, `trigger-fired`). The journal is the cross-PR, multi-session source of truth; `.flow/` is the in-flight working state.

## The factory's session folder (outside `.flow/`)

The flow factory keeps one folder per user outside any repository: `<state root>/flow-factory/sessions/modes/`, where `<state root>` is `$XDG_STATE_HOME` when it is an absolute path, else `~/.local/state`. It holds one record per Claude Code session, `<claude pid>-<k>.json`: the session's `claude` process id and start time, the session id, its permission mode, when the record was written, and, for a person command the session asked about, that command. `<k>` is the first 12 hex digits of the sha256 of the start time as `ps -o lstart=` prints it.

- **Writers.** flow's PreToolUse hook for Bash (`hooks/scripts/tier-gate.sh`) writes a session's record on each `flow-factory.sh next`, `wait`, `runner start` and person command of that session, from any repository, before it decides on the command. The factory's engine (`bin/_flow_factory_executor.py`) rewrites a record only to remove the asked command once that call has used it. These are the only writers of a factory record that run outside the engine's own folder. The folders are made with mode 0700.
- **Reader.** The engine reads the record of the session it runs in, found by its nearest `claude` ancestor process, under the root the factory's probe record names (`sessions_root`), never under its caller's `XDG_STATE_HOME` or `HOME`.
- **Kept out.** A session's Bash command, Write, Edit or NotebookEdit naming a path that holds `flow-factory/sessions` or `sessions/modes` is denied in every repository; a factory worker is kept out by its sandbox settings.
- **What remains.** A command that builds the path at run time is not seen by the hook's text match. A session that moves `HOME` or `XDG_STATE_HOME` for the first factory call that records the worker area records that root, and the hook then writes where the engine does not read, so no session counts as able to confirm until `flow-factory.sh probe --environment --reset-worker-area` is run in a terminal.

## What `.flow/` is NOT

1. **Not a database.** No queries beyond `glob.glob` + per-file YAML parsing. Adding query semantics is out of scope.
2. **Not a CI artifact store.** Use existing CI artifact mechanisms; `.flow/runs/` is for local resumability.
3. **Not Temporal.** No exactly-once execution. No deterministic replay. Resume reads `state.completed_activities[]` and tells the user where to pick up — the user decides whether to re-run partially-completed phases.
4. **Not a long-term archive.** At the end of each session the SessionEnd hook removes runs that ended (`completed` or `cancelled`) and whose `run.yaml` was last written more than `flow.runtime.runRetentionDays` days ago (default 30; a value that is not a whole number of at least 1 means 30). Active and blocked runs are kept, and so is a run whose `run.yaml` cannot be parsed and any run directory that holds a file git tracks, so a team that commits its runs never sees them deleted. Nothing is removed while `flow.runtime.enabled` is false, or through a symlinked `.flow`, `.flow/runs` or run directory.

## Resumability

`/flow:resume` reads `.flow/runs/<id>/run.yaml` for runs with `state.status` in `{active, blocked}` and reports:
- which phase the run was in
- which activity was current
- what completed activities exist
- what `events.jsonl` shows for recent activity

The command is **informational only** — it never auto-executes the next phase. The user decides whether to continue, restart, or cancel.

When SessionEnd fires (`hooks/scripts/session-end-state.sh`), every active FlowRun gets a `session_end` event appended to its `events.jsonl`. No `run.yaml` mutations — those are user decisions via `/flow:resume`.

## Settings

FlowRun records are gated by `flow.runtime.enabled` (cascade-resolved; default `true`). When disabled:
- `/flow:start`, `/flow:debug`, `/flow:review`, `/flow:address`, `/flow:merge` and `/flow:release` create no FlowRun (`FLOW_RUN_STATE=skip`)
- Existing `.flow/` files remain readable
- `/flow:resume` prints a notice and exits 0, and the SessionEnd hook records nothing
- `/flow:goal` and the Stop hook do not read this switch; `/flow:goal` follows `flow.goals.enabled`
- `/flow:watch`, `/flow:trigger` and `/flow:run` do not read this switch; they follow `flow.triggers.enabled` and still write `.flow/triggers/` and `.flow/watch/`

This switch turns off run records only; the per-feature switches (`flow.goals.enabled`, `flow.workflows.enabled`, `flow.triggers.enabled`) provide finer-grained control.

## References

- `plugins/flow/schemas/v1/` — JSON Schemas for goal, run, activity, evidence, workflow, trigger.
- `plugins/flow/bin/_journal_atomic.py` — atomicity primitives.
- `plugins/flow/skills/run-state-management/SKILL.md` — owns run state mutations.
- `plugins/flow/commands/resume.md` — `/flow:resume` command.
- `plugins/flow/hooks/scripts/session-end-state.sh` — SessionEnd persistence.
- `plugins/flow/references/flow-goals.md` — FlowGoal model documentation.
- `plugins/flow/references/stop-hook-goal-enforcement.md` — Stop hook architecture.
- `plugins/flow/references/decision-journal-schema.md` — `.decisions/` manifest + journal artifact types.
