# Flow Factory Interface

Reference document. What a factory worker session receives from the engine, what it must leave
behind, and the checks the engine applies to a stage before it counts the stage as done. The state
table the engine runs is `references/factory-transitions.json`; this document covers the files,
variables and paths between the engine and the flow commands a worker runs.

Command line numbers below are the sites as they stand before factory mode is added to each command;
the factory-mode change to each command replaces the read named there.

## Who is a worker

A process is a factory worker when any of `FLOW_FACTORY_JOB`, `FLOW_FACTORY_DIRECTIVE` or
`FLOW_FACTORY_IO` is set and not empty. The list is `WORKER_VARS` in
`bin/_flow_factory_caller.py`; the Python callers import it, and every shell site that decides
"worker" tests the same three variables: the wrapper's off fast path and its person-only refusal
(`bin/flow-factory.sh`), `bin/flow-ask-policy.sh`, `bin/flow-question.sh`, the ask hook
(`hooks/scripts/ask-policy.sh`), `hooks/scripts/tier-gate.sh` and `hooks/scripts/lib/tier-factory.sh`,
`hooks/scripts/factory-state-guard.sh`, `hooks/scripts/flow-goal-stop.sh`,
`hooks/scripts/flow-goal-evaluator.sh`, `hooks/scripts/session-end-learn.sh` and
`hooks/scripts/verify-task-completion.sh`. A test lists each site with its variable set and fails on a
new site that tests fewer.

`FLOW_FACTORY_MAIN` alone does not mark a worker. It only locates the main checkout, and tier-gate's
path protection (`_tg_in_factory`) counts it for that other question.

In a worker nothing falls back to asking a person: the ask policy is `autonomous` or `halt`, the ask
hook denies every AskUserQuestion, and `flow-question.sh add` requires `--issue N`.

## context --mode

`flow-factory.sh context --mode` prints exactly one line, `FACTORY_MODE=on`, `FACTORY_MODE=off` or
`FACTORY_MODE=invalid`, and exits 0 for every outcome.

- **off:** none of the three worker variables is set. The wrapper answers from shell, with no Python
  and no probe record, so a command outside the factory pays one shell exec.
- **on:** every check below holds.
- **invalid:** a worker variable is set and a check fails. The first failed check is named on stderr
  as `flow-factory.sh context: check failed: <check>`. The wrapper also prints
  `FACTORY_MODE=invalid` (exit 0, reason on stderr) when it refuses (no probe record, interpreter
  refused, jq missing, factory path changed) and when the interpreter refuses, crashes or prints
  anything but one of the three lines.

The checks, in order:

1. `variables`: `FLOW_FACTORY_JOB`, `FLOW_FACTORY_DIRECTIVE`, `FLOW_FACTORY_IO` and
   `FLOW_FACTORY_MAIN` are all set.
2. `job_key`: `FLOW_FACTORY_JOB` matches the job key pattern `issue-<N>-j<k>`.
3. `factory_dir`: the factory directory is found as `await` finds it (`await_paths` in
   `bin/_flow_factory_questions.py`: the launcher walk when ps can run, else the caller's working
   directory, else the factory of the main checkout `FLOW_FACTORY_MAIN` names; each needs
   `probes.json`), and its main checkout is the real path of `FLOW_FACTORY_MAIN`. A job clone, or a
   repository inside one, counts as having no factory (see *Job clones*).
4. `job`: the `job.json` of the key's issue names this key.
5. `io`: the real path of `FLOW_FACTORY_IO` is the job's `io_dir`, and a probe file can be made and
   removed there.
6. `lease`: the lease file of `FLOW_FACTORY_DIRECTIVE` exists, names it, is not revoked, its
   directive is the job's current directive, and its `heartbeat_at` is within
   `flow.factory.leaseSeconds` (the live-lease rule `await` applies).
7. `worktree`, `toplevel`: the job's `worktree` is set, and `git rev-parse --show-toplevel` from the
   caller's working directory equals it.
8. `FLOW_FACTORY_JOB_KEY`, `FLOW_FACTORY_ISSUE`, `FLOW_FACTORY_BRANCH`, `FLOW_FACTORY_GOAL_ID`: each
   equals the value in `job.json`.

No check reads the process tree. Inside the macOS sandbox `ps` cannot run, and on Linux the sandbox
hides the caller's ancestors. Inside the sandbox only the job's own io folder accepts a write, so
check 5 ties a sandboxed caller to its job. Outside the sandbox (hooks, and `!` blocks when they run
unsandboxed) check 5 always passes, and checks 6 to 8 bind the caller: a live lease of this directive
and a working directory inside the job's clone. A session a person starts inside a job's clone whose
repository settings set all eight variables to a live job's values gets `on`; a session in the main
checkout gets `invalid` (check 7).

Commands reach the mode through `bin/flow-worker-mode.sh`, which takes no arguments and execs the
wrapper's `context --mode`. A command's fence branches three ways on its output: `FACTORY_MODE=off`
runs the ordinary path and prints nothing new; `FACTORY_MODE=on` prints that line and runs the factory
path; anything else prints `factory context invalid; stopping` and stops. The one exception is a
person with a broken install: with no worker variable set, an empty or unreadable answer runs the
ordinary path. Engine values (goal id, branch, issue number, io folder) are used only after the same
fence's mode call printed `on`.

## The in/ files

The engine keeps its own copy of every in/ file in `J/in-copies/` (J is the job folder,
`<factory dir>/jobs/issue-<N>`, which the worker sandbox cannot write). At every launch, fresh or
resume, `rewrite_in` (`bin/_flow_factory_launch.py`) makes `<io_dir>/in/` hold exactly the files of
`J/in-copies/`: any other entry is removed, a link is unlinked and never followed.

| File | Producer | Consumers |
|---|---|---|
| `in/issue.md` | `effect_issue_md` (`bin/_flow_factory_next.py`): the issue's spec-input set, each item quoted inside an `<<<UNTRUSTED_ISSUE_...>>>` fence, then the other comments listed by author, date and length | start.md EXPLORE (:171-189, the `gh issue view` and comment reads, :184); pr.md Phase 1 (:118); commit.md (:92); branch-and-task-management (:31); the spec stage prompt |
| `in/intake.json` | `effect_accept` (`bin/_flow_factory_intake.py`, on the intake accept): the intake judge's reply | the spec stage prompt (`templates/factory/spec.prompt.md`) |
| `in/job.env` | `job_env_text` through `rewrite_in` at every launch, and prepare when it makes the io folder (`bin/_flow_factory_prepare.py`) | no command reads it; the same four values reach a command as variables, which `context --mode` check 8 compares with `job.json` |
| `in/spec-change.md` | row 16's `spec_redraft` effect (`bin/_flow_factory_next.py`): the person's change request for a redraft, quoted inside an `<<<UNTRUSTED_ISSUE_SPEC_CHANGE>>>` fence; the `spec_record` effect of rows 13 and 14 removes it | the spec stage prompt (`templates/factory/spec.prompt.md`), which applies it to the redraft |
| `in/verdict-feedback.md` | the verdict step (see *The verdict step*), after a FAIL or NEEDS-HUMAN-REVIEW | start.md Phase 4 step 6 in factory mode (before :1053, `VERDICT_JUDGE_BLOCK`); the resume prompt's verdict line |
| `in/stage-feedback.md` | `write_stage_feedback` (`bin/_flow_factory_launch.py`) at a relaunch while the stage's commits would fail `commit_attribution` or `stage_committed` (see *What the worker is told after a failed commit check*) | the fresh spec, build and open_pr prompts and the factory mode of the resolve, address, review, start and pr commands, which say to read it first; the resume prompt's feedback line |
| `in/snapshot.md` | `snapshot_note` (`bin/_flow_factory_launch.py`) at a fresh launch whose directive names a snapshot ref (the launch's own snapshot of a dirty tree, or the job's last snapshot for a row 39d or 39ld relaunch): one line naming the ref; a fresh launch with no ref removes it, and a resume keeps the note of the fresh launch it continues. The stage prompt never names the ref: a fresh prompt is the template and nothing after its slash command | start.md (the factory-mode sentence after the `in/issue.md` one), address.md (Phase 1's checkout step), resolve.md (the factory-mode mode line) and the spec prompt (`templates/factory/spec.prompt.md`, step 1), which read it when it exists |
| `in/review-context.env` | the engine: row 22 (the gate passed and no valid review is at the head) and every review and rework launch write `J/in-copies/review-context.env` | review.md: the PR context `!` fence (PR facts, linked issue, goal path, the exceptions base, Previous Reviews, Diff Files), `PREVIOUS_CYCLES_BLOCK` (cycles), `REVIEW_CHECKOUT_BLOCK` (`PR_HEAD_OID`), `REVIEW_MODE_BLOCK`, `REVIEW_CYCLE_MANIFEST_BLOCK` (`LINKED_ISSUE`); address.md: the Phase 1 `!` fence (PR facts, exceptions base), the Review Cycle `!` fence, `FINDING_DISMISSED_BLOCK` and `DISPUTED_ARRAY_BLOCK` (`LINKED_ISSUE`); `flow-pr-linked-issue.sh --linked-issue` is called by review.md's PR context fence and `REVIEW_CYCLE_MANIFEST_BLOCK`, and by address.md's `FINDING_DISMISSED_BLOCK` and `DISPUTED_ARRAY_BLOCK` |
| `in/review-route.env` | the engine: every review launch writes `J/in-copies/review-route.env` (the route of the launch head), and every other launch removes it | review.md: `REVIEW_ROUTE_BLOCK` (the dispatch plan: each reviewer's model, the `security-reviewer` runs, `integration-verifier`, the critic) and the factory branch of the `GROUNDING_CRITIC` fence (`CRITIC`) |
| `in/pr-feedback.md` | the engine: every review and rework launch writes `J/in-copies/pr-feedback.md` | review.md: the PR context `!` fence (header check, Previous Reviews); address.md: the Phase 1 `!` fence (header check, the item rows, Review-Cycle Findings), `STILL_APPLIES_BLOCK` (an inline item by id); feedback-resolution's Collect fence (header check, then the file) |
| `in/conflict-answers.md` | phase 1g (no engine writer in phase 1d; tests write it by hand) | resolve.md's `RESOLVE_FACTORY_ANSWER` block, which resolve.md's Phase 2 and Phase 3 and merge-conflict-resolution's pointer before *Resolve Each Hunk* run before any question |

### in/job.env

One `NAME=value` line each, LF ends, in this order: `FLOW_FACTORY_JOB_KEY`, `FLOW_FACTORY_ISSUE`,
`FLOW_FACTORY_BRANCH`, `FLOW_FACTORY_GOAL_ID`. A null value is written as an empty value.

### in/review-context.env

UTF-8, LF ends, one `KEY=value` line per key, no quoting, no blank lines and no comments. The keys,
each with the only shape a reader keeps:

| Key | Shape | Meaning |
|---|---|---|
| `PR_NUM` | `^[0-9]+$` | the pull request number |
| `PR_HEAD_OID` | `^[0-9a-f]{40}([0-9a-f]{24})?$` | the head commit the review is of |
| `PR_BASE_REF` | `^[A-Za-z0-9][A-Za-z0-9._/-]*$` | the base branch name |
| `PR_BASE_OID` | `^[0-9a-f]{40}([0-9a-f]{24})?$` | the base commit; exceptions and base file contents are read there (`git show <PR_BASE_OID>:<path>`) |
| `LINKED_ISSUE` | `^[0-9]+$` | the issue the pull request closes |
| `REVIEW_MODE` | `default` or `self` | `self` when the worker's identity is the pull request's author |
| `REVIEW_CYCLE` | `^[0-9]+$` | the review cycle |
| `ROUTE_CYCLE` | `^[0-9]+$` | the cycle the finding router counts by |
| `MARKER_CYCLE` | `^[0-9]+$` | the cycle the review marker carries |
| `RESOLUTION_CYCLE` | `^[0-9]+$` | the resolution cycle |

The cycles come from the engine's own ledger, never from counts of GitHub reviews or comments.

**Reading it.** A fence reads the file with a `while IFS='=' read -r name value` loop that keeps
only the ten names above, takes each value as text, and keeps a value only when it has its shape. It
never `source`s or `eval`s the file: values such as `PR_BASE_REF` come from GitHub, and a value such
as `--output=<file>` would be read as an option by `git show` or `git diff`. A missing or misshapen
value prints `FACTORY_INPUT_MISSING=review-context.env` and the stop line.

**A relaunch.** `rewrite_in` copies `J/in-copies/` into `in/` at every launch, so a relaunched review
reads whatever `J/in-copies/review-context.env` holds then. The engine writes it again before each
review and rework launch with `PR_HEAD_OID` the job's head, the head the stage starts from:
`REVIEW_CHECKOUT_BLOCK` refuses to go on when the clone's `HEAD` is not `PR_HEAD_OID`, which a file
kept from an earlier launch would cause after fix-forward commits. A launch that cannot compute every
in/ file it writes (no PR or head yet, a PR list that cannot be read, a trust list that cannot be
resolved) prints `LAUNCH_WAIT job=<key> reason=<why>`, writes none of them and waits for a later pass,
with no attempt counted.

The base and the linked issue reach the helper scripts only as flags, passed by the factory branch of
a fence after its mode call printed `on`: `flow-review-exceptions.sh --base-oid <oid> --base-ref
<name>` and `flow-pr-linked-issue.sh --linked-issue <n>`. Neither script reads these values from the
environment.

### in/review-route.env

UTF-8, LF ends, one `KEY=value` line per key, no quoting, no blank lines and no comments: the route
the engine computed for the review of one head, written before each review launch. The keys, in this order, each with the only
shape a reader keeps:

| Key | Shape | Meaning |
|---|---|---|
| `ROUTE_RISK` | `low`, `medium` or `high` | the risk level, which the models follow |
| `ROUTE_SURFACES` | `^([a-z:-]+(,[a-z:-]+)*)?$` | the surfaces, `ui` and `security`, comma-separated; empty for none |
| `ROUTE_CATEGORIES` | `^([a-z:-]+(,[a-z:-]+)*)?$` | the diff categories that hit, one that could not be read written `<name>:unavailable`; empty for none |
| `MODEL_CODE_REVIEWER` | `haiku`, `sonnet`, `opus`, `fable` or `inherit` | the model of each `code-reviewer` dispatch; `inherit` passes none |
| `MODEL_CONVENTION_CHECKER` | `haiku`, `sonnet`, `opus`, `fable` or `inherit` | the model of each `convention-checker` dispatch; `inherit` passes none |
| `MODEL_TEST_RUNNER` | `haiku`, `sonnet`, `opus`, `fable` or `inherit` | the model of each `test-runner` dispatch; `inherit` passes none |
| `MODEL_ERROR_HANDLER_INSPECTOR` | `haiku`, `sonnet`, `opus`, `fable` or `inherit` | the model of each `error-handler-inspector` dispatch; `inherit` passes none |
| `MODEL_SECURITY_REVIEWER` | `haiku`, `sonnet`, `opus`, `fable` or `inherit` | the model of each `security-reviewer` dispatch; `inherit` passes none |
| `MODEL_INTEGRATION_VERIFIER` | `haiku`, `sonnet`, `opus`, `fable` or `inherit` | the model of each `integration-verifier` dispatch; `inherit` passes none |
| `MODEL_FINDING_CRITIC` | `haiku`, `sonnet`, `opus`, `fable` or `inherit` | the model of each `finding-critic` dispatch; `inherit` passes none |
| `SECURITY_RUNS` | `1` or `2` | how many `security-reviewer` dispatches run |
| `INTEGRATION` | `on` or `off` | whether `integration-verifier` is dispatched |
| `CRITIC` | `on` or `off` | whether the grounding critic runs |
| `ROUTE_HEAD` | `^[0-9a-f]{40}([0-9a-f]{24})?$` | the head the route is for |
| `ROUTE_BASIS` | `gate_record` or `no_gate_record` | whether a gate record at that head gave the route, or none did and the route is the heaviest |

**Reading it.** `REVIEW_ROUTE_BLOCK` reads the file with a `while IFS='=' read -r name value` loop
and never `source`s or `eval`s it. Every key must be present with its shape, and `ROUTE_HEAD` must be
both the `PR_HEAD_OID` of review-context.env and the clone's `HEAD`. Anything else prints
`FACTORY_INPUT_MISSING=review-route.env` and the stop line, and the review stops; it never falls back
to `PATH_B_MODEL`. The factory branch of the `GROUNDING_CRITIC` fence reads only `CRITIC`, and reads a
missing file or a missing or misshapen value as `on`. A worker can rewrite the file inside its own
stage, as it can every in/ file; removing it stops the review rather than making it lighter.

### in/pr-feedback.md

UTF-8, LF ends. Line 1 is the header:

```text
<!-- factory-pr-feedback pr=<n> head=<oid> -->
```

Then the PR's title and body, each in its own fence and each followed by one empty line:

```text
<<<UNTRUSTED_PR_TITLE>>>
> <the PR title, on one line>
<<<END_UNTRUSTED_PR_TITLE>>>

<<<UNTRUSTED_PR_BODY>>>
> <the PR body, each line quoted>
<<<END_UNTRUSTED_PR_BODY>>>

```

The title is one quoted line. The body holds one quoted line per line of the PR body, and a single
`> ` line when the PR has no body. Both blocks are always present, and they come before the first
item.

Then one block per item, in the order the engine lists them:

```text
### <kind> <id> by @<login> at <time>
path: <path> line: <n>
<<<UNTRUSTED_PR_<NAME>>>
<the item's text>
<<<END_UNTRUSTED_PR_<NAME>>>
```

`<kind>` is `review`, `inline` or `conversation`; `<id>` is GitHub's id of the review or comment;
`<time>` is its creation time in UTC ISO 8601. The `path:` line is present for `inline` items only.
The text is quoted with the engine's untrusted fence (`_fence` in `bin/_flow_factory_text.py` with the
prefix `UNTRUSTED_PR`), as the issue text in `in/issue.md` is quoted, followed by one empty line.
`<NAME>` is `ITEM id=<id>`, with the same `<id>` as the item's `###` line, so the fence lines of
item 42 are `<<<UNTRUSTED_PR_ITEM id=42>>>` and `<<<END_UNTRUSTED_PR_ITEM id=42>>>` (as `in/issue.md`
fences a comment as `COMMENT id=<id>`).
Readers treat everything inside a fence as data. The header names no factory command or script, so a
fence may print it.

The items carry no author association, so in factory mode address.md's Review-Cycle Findings do not
apply the marker trust list: they take the finding ids from the last `review` item whose text holds a
review-cycle marker, each id checked against the ledger's shape. So the engine lists only the items
`/flow:merge` would trust: each review, inline comment and conversation comment whose author
association is on merge's marker trust list, or that the engine posted, matched per endpoint (a
review by a review entry of the ledger, a conversation comment by a resolution entry, an inline
comment by a reply the engine sent); an id is never matched across endpoints. The ids of the
top-level inline comments listed go to an engine-only file, never to in/, and only those get a
reply.

### in/conflict-answers.md

UTF-8, LF ends. One block per answered conflict:

```text
### <path> base=<base sha> hunk=<hunk hash>
choice: <the chosen option's text>
```

`<base sha>` is the base commit of the merge (40 or 64 lower-case hex). `<hunk hash>` is the sha256,
in 64 lower-case hex, of the lines of one conflict region of the working-tree file, from its
`<<<<<<< ` line through its `>>>>>>> ` line, each ending in LF. Each region of a file has its own
block (two regions with the same lines share one). A delete-modify conflict has no region, so its
hash is that of zero bytes, `e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855`. A reader takes the last two
space-separated fields of the heading as `base=` and `hunk=`, and the rest, after `### `, as the path.
An answer is applied only when path, base sha and hunk hash all match; otherwise the conflict is
handled as if no answer exists. The engine builds the file from its own `person_answer` events only,
never from answers in the question store.

### in/verdict-feedback.md

The verdict judge's reply text from the last build attempt, cut at a line end to at most 65,536 bytes
with a last line saying it was cut, quoted with the engine's untrusted fence. It exists only after a
FAIL or NEEDS-HUMAN-REVIEW: a PASS removes it, and so does the first launch of a new build of the job.

### in/stage-feedback.md

The stage's start commit, the commits since then whose message holds an attribution line (each with
those lines) or the committed paths the stage may not commit (with the paths it may), and how to
rewrite the commits; every worker line and path is quoted in an `UNTRUSTED_WORKER` fence, each cut at
1,000 characters, and the file stays within 65,536 bytes. It exists only at a relaunch (cause row
not `first` or `52e`) while the stage's commits since its start commit would fail `commit_attribution`
or `stage_committed`: a pass removes it, and so does a stage entry or a launch with nothing flagged.

## FLOW_FACTORY_* variables

`worker_env` (`bin/_flow_factory_launch.py`) builds the worker environment from nothing and sets
eight factory variables, and the two slot variables of a job that holds a worker slot:

| Variable | Value | Consumers |
|---|---|---|
| `FLOW_FACTORY_JOB` | the job key | worker test (all sites in *Who is a worker*); `context --mode` checks 1, 2 |
| `FLOW_FACTORY_DIRECTIVE` | the directive id | worker test; `context --mode` checks 1, 6 |
| `FLOW_FACTORY_IO` | the job's io folder | worker test; `context --mode` checks 1, 5; commands read `$FLOW_FACTORY_IO/in/` and write `$FLOW_FACTORY_IO/out/` after `on` |
| `FLOW_FACTORY_MAIN` | the main checkout | `context --mode` checks 1, 3 and the `await` fallback; factory-state-guard and tier-factory locate the factory with it; tier-gate's path protection |
| `FLOW_FACTORY_JOB_KEY` | the job key | `context --mode` check 8 |
| `FLOW_FACTORY_ISSUE` | the issue number | `context --mode` check 8; commands' issue number after `on` |
| `FLOW_FACTORY_BRANCH` | the job branch | `context --mode` check 8; start.md passes it to goal-contract-capture as `branch` (:490) after `on` |
| `FLOW_FACTORY_GOAL_ID` | the job's goal id | `context --mode` check 8; start.md's goal block (`GOAL_ID`), the FlowRun block (`GOAL_LINK`, :550) and review.md's goal path (:185) after `on` |
| `FLOW_FACTORY_PORT_BASE` | the first port of the job's worker slot (`jobs.slot_env`; set only when the job holds a slot) | the project's own servers and tests; no flow command reads it |
| `FLOW_FACTORY_SLOT` | the job's worker slot index (`jobs.slot_env`; set only when the job holds a slot) | the project's own servers and tests; no flow command reads it |

A job's goal id is `issue-<N>` or, when a goal for issue N already exists, `issue-<N>-f<k>`, so no
command derives it from the issue number.

## Trust inside a stage

The in/ files are not a trust boundary inside a stage. The io folder is in the worker sandbox's
allowed writes, so the worker can rewrite any in/ file until the next launch's `rewrite_in` restores
it. Every engine decision reads `J/in-copies/`, never `in/`. Two consequences hold:

- Every launch starts with the engine's exceptions base: `PR_BASE_OID` in `J/in-copies/` is the
  engine's base. Inside a stage the worker can still rewrite its in/ files, `in/review-context.env`
  and `in/review-route.env` included, and can move any ref in its clone, so the base
  `flow-review-exceptions.sh` reads exceptions at, and the route, are the worker's choice until the
  next launch.
- Out files are written by the worker and read by the engine only through `read_worker_file`
  (`bin/_flow_factory_jobs.py`), which refuses a link or a file that is not regular, and only up to
  each file's size limit.

## Where the journal must be

The engine resolves the journal folder in the main checkout (`_flow_dirs` in
`bin/_flow_factory_git.py`) and never runs a flow script in the clone to compare. So:

- The factory needs the journal inside the repository. When the journal folder is outside the main
  checkout, every spec stage fails `journal_dir_outside_checkout`.
- Set `journal.dir` for a factory repository in the committed project settings or in the user
  settings, not only in the main checkout's local settings file (`.claude/settings.flow.local.json`).
  That file is untracked, so the clone has no copy of it, and the worker writes the journal at another
  path. The stage then fails `tree_dirty <path> expected_journal=<the engine's journal path>`, and a
  `spec_marker_missing` detail names ` journal=<path>` when the journal is absent at HEAD.

## Job marker

A `## Specification`, `## Factory criteria` or `## Design` section of the journal belongs to a job
only when its first non-blank line after the heading is `<!-- flow-factory job=<job key> -->`. A
section without this job's marker counts as absent. The spec stage writes all three sections with the
marker on every run, first run or redraft, and runs the design step every time, so `## Design` always
has a body. From build on, the marked sections are the specification, the criteria and the design: a
build runs no risk check and no design step, and fails a stage whose sections lost the marker.

## spec_hash

spec_hash is the full 64-hex sha256 of a text built from the committed journal, never from the
working tree:

1. The journal is `<journal dir>/issue-N.md`, read as the blob at a commit with the engine's git. A
   missing blob counts as an empty file; a blob over 1 MiB fails the stage `blob_too_large <path>`.
2. For each heading in this order, `## Specification`, `## Factory criteria`, `## Design`, the section
   is cut with the fence rule `bin/journal-read-section.sh` applies: a heading inside a fenced block
   is content.
3. A section counts only with this job's marker (*Job marker*); otherwise it is written as absent.
4. In a counted section the marker line is removed; in the first line after it that matches
   `^_Captured by (.*) on [0-9]{4}-[0-9]{2}-[0-9]{2}\.`, only the date is replaced by `<date>`; CR LF
   becomes LF; trailing spaces and tabs are removed from each line; trailing blank lines are removed.
5. Per heading the text is `<heading>\n` and the body and `\n`, or `<heading>\n<absent>\n`, joined
   with no separator.

The hash changes when any of the three sections changes in content and does not change when other
journal content changes, when a rewrite gets a new capture date, or when only spaces at line ends
change. The goal file is not part of it. An approval names a prefix of at least 12 hex digits, and
counts only when the hash at the clone's HEAD is the job's recorded `spec_hash`, the one whose
spec-approval notice was posted. Every record of a spec_hash also records `spec_commit`, the commit
the hash was computed at.

## Out files

The worker writes its outputs to `$FLOW_FACTORY_IO/out/`. A required out file counts only when this
attempt wrote it: at every launch, fresh or resume, before the worker starts, the launcher removes the
stage's out files. When `out` is a link or not a folder the launch is refused
`FACTORY_REFUSED=out_dir_refused directive=<did> path=<io_dir>/out reason=<why>`. When files were
removed for a resume, the resume prompt says which ones and that they must be written again.

| Stage | Files removed at launch and required at the end |
|---|---|
| spec | `files.txt` |
| build | `verdict-bundle.md`, `verdict-holdout.md` |
| open_pr | `pr.md` |
| review | `review-body.md`, `resolution-marker.md` |
| rework | `resolution.md`, and `replies.jsonl` with the folder `replies/` when present |
| resolve | none |

- **`out/files.txt`** (spec): UTF-8, LF, at most 2,000 lines and 256 KiB. Each line is one
  repository-relative path: not empty, no NUL, not absolute, no `..` component, no leading `./`, no
  trailing `/`. Duplicates are ignored. An empty file is valid. The engine copies it to
  `J/spec/files.txt` and runs the risk check on that copy for the approval decision.
- **`out/pr.md`** (open_pr): UTF-8, LF, at most 65,536 bytes. Line 1 is
  `<!-- factory-pr job=<job key> -->`; line 2 is `# <title>`, 1 to 256 characters with no control
  character; line 3 is empty; lines 4 onward are the pull request body, with one or more non-blank
  lines, holding `Closes #<N>` and, when soft questions were answered by recommendation, the
  `## Decisions taken on a recommendation` section. `/flow:pr` writes this file and stops; the engine
  pushes the branch and creates the draft pull request, or edits its body (see
  [The pull request](#the-pull-request)). At the end of the stage the launcher checks the file again
  and refuses it as `pr_md_invalid <why>` when the title, cleaned as the engine cleans it, is over 256
  characters (`title`); when the body, cleaned the same way, is over 65,024 characters, which is
  65,536 less 512 characters kept for the marker line, the blank lines and the sentence the engine
  adds (`too_large`); or when the title or body holds an attribution line (`attribution`). GitHub's
  title limit of 256 characters and its body limit of 65,536, and whether GitHub counts the body in
  characters or bytes, are inferred from GitHub's documentation, not checked.
- **`out/review-body.md`** and **`out/resolution-marker.md`** (review) and **`out/resolution.md`**
  (rework): UTF-8, at most 65,536 bytes, one or more non-blank lines, and exactly one cycle marker of
  the file's kind (see [The review and rework checks](#the-review-and-rework-checks)).
- **`out/replies.jsonl`** (rework, optional): at most 1,000 lines and 256 KiB; each line one JSON
  object `{"comment_id": <positive integer>, "body_file": "replies/<name>"}`, each `comment_id` on
  one line only. The body file is a regular file directly under `out/replies/`, a real folder and not
  a link, UTF-8, at most 65,536 bytes, with one or more non-blank lines.
- **`out/verdict-bundle.md`** (build): the shape of `references/evidence-bundle-format.md`; UTF-8, at
  most 262,144 bytes, one or more lines that start with `## Criterion `.
- **`out/verdict-holdout.md`** (build): the holdout-validation output, or the one word `none`; UTF-8,
  at most 65,536 bytes, one or more non-blank lines.
- **`out/await-polls.jsonl`**: the record `flow-factory.sh await` keeps of its polls; it is the only
  file await writes, and the launcher does not remove it.

A missing or invalid file fails the stage with the file's own detail, for example `files_txt_missing`,
`files_txt_invalid line=<n>`, `pr_md_missing`, `pr_md_invalid <why>` or `verdict_bundle_missing`; a
review or rework file fails it as `review_out_invalid <file> <why>`, for example
`review_out_invalid resolution-marker.md missing` or
`review_out_invalid replies.jsonl replies_invalid line=<n>`.

### The review and rework checks

At the end of a review or rework stage the launcher checks its out files in this order, so that what
it checks is exactly what it keeps:

1. It reads each out file once, without following a link: `review-body.md` and
   `resolution-marker.md` for review; `resolution.md`, then, when present, `replies.jsonl` for
   rework. The `replies.jsonl` bytes must pass the line rules above (at most 1,000 lines, each line's
   shape) before any reply body is read. Before each body read `out/replies` and every folder above
   it up to `out/` must be a real folder, not a link (`replies_folder=<why>`), and each body named on
   several lines is read once. A body name that is an earlier line's spelt another way, the same
   after case folding and Unicode NFC (`replies/r1.md` and `replies/R1.md`), is refused at its line
   (`replies_invalid line=<n>`) before it is read: on a disk that ignores case or normalisation, as
   macOS does by default, the two names are one file.
2. It writes those bytes into a new temporary folder under `J/review/`. A copy that cannot be
   written, for example on a full disk, is `review_out_invalid <file> unwritable`.
3. It runs every check on that folder, never on `out/`:
   - `review-body.md` holds exactly one marker
     `<!-- FLOW_REVIEW_CYCLE:<N> FINDINGS:[<rows>] -->`; `resolution-marker.md` (review) and
     `resolution.md` (rework) each hold exactly one marker
     `<!-- FLOW_RESOLUTION_CYCLE:<N> RESOLVED:[<ids>] ESCALATED:[<ids>] DISPUTED:[<ids>] -->`. A
     marker may share its line with other text, and any number of spaces may stand before `-->`.
   - `<N>` is `MARKER_CYCLE` for both review files and `RESOLUTION_CYCLE` for rework, read from the
     engine's own `J/in-copies/review-context.env`, never from the worker's copy
     (`cycle_mismatch`; `review_out_invalid review-context.env <why>` when that file is missing or
     does not hold the value).
   - Each FINDINGS row has 5 or 7 fields separated by `|` (`references/finding-ledger-parser.md`),
     each on its allowlist: the ID `[A-Za-z][A-Za-z0-9_-]*`, the priority `P1`, `P2` or `P3`, the
     category and the location only the characters `A-Z a-z 0-9 . _ ~ / : @ + = %`, space and `-`,
     the status `open`, the confidence `HIGH`, `MEDIUM` or `LOW`, and the disposition one of
     `consensus`, `validated`, `refined`, `kept` or `unchallenged`. Every id of the three resolution
     arrays matches the same ID pattern, spaces after commas removed; an empty array is allowed. The
     cycle line is posted as engine text that is never cleaned, so no field can carry `-->`, `<`,
     `>`, a backtick or a line break.
   - No FINDINGS ID stands on two rows of the one cycle line (`duplicate_finding_id`): merge counts
     the findings left open as a multiset.
   - For rework, `replies.jsonl` passes the reader's rules again on the copy, and no `comment_id`
     stands on two lines (`duplicate_comment_id`).
4. Only when every check passes it renames the temporary folder to `J/review/<directive id>/`
   (`review-body.md` and `resolution-marker.md`, or `resolution.md`, `replies.jsonl` and
   `replies/<name>`). On a refusal the temporary folder is removed, so no copy is left.

These copies are the only out files the engine reads after the stage: a later write to `out/` changes
nothing. When the engine posts a marker it takes the matched marker out of the worker's text and
appends its own canonical cycle line rebuilt from the parsed fields (one space before `-->`, ids
joined by `,` with no space), so the cycle line GitHub shows is always the engine's.

## Paths a worker stage may leave changed

After a stage the engine lists what the stage left with one function, `dirty_paths`, which every
reader of "is the tree dirty" uses. Every path counts: tracked changes, staged changes, deletions,
unmerged paths and untracked files; a rename or copy counts both paths. Paths are compared whole,
never by prefix.

| Stage | Allowed paths |
|---|---|
| spec | `<journal dir>/issue-N.md` |
| build, open_pr, review, rework, resolve | `<journal dir>/issue-N.md` and `<runtime dir>/goals/<goal id>.goal.yaml` |
| the verdict step's re-check | none |

- **Engine-built index.** The tree is compared with HEAD through an index the engine builds
  (`read-tree HEAD` into a temporary index, then `status` with `core.untrackedCache=false`), never
  through the clone's `.git/index`, which the worker can write. The staged paths of the clone's own
  index are added (`git diff --cached`). The reset before a fresh relaunch first rebuilds the clone's
  index from HEAD, so it rewrites every tracked file that differs.
- **A committed name the file system cannot write.** Before that snapshot and reset, a fresh launch
  lists the paths of HEAD's tree in the clone. When one of them is not valid UTF-8 (APFS, for one,
  refuses such a name, so the reset would fail), the launch is refused
  `FACTORY_REFUSED=checkout_unwritable directive=<did> path=<p>`, nothing is snapshotted or reset, and
  a `checkout_unwritable` event names the path. In both, each byte that is not UTF-8 is shown as
  U+FFFD, each control character other than tab as `\xNN`, and each format character as
  `\u{xxxx}`. The check is the same on every platform, so a job is refused even where the file system
  could write the name. A resume launch does not reset and is not checked. `next` parks such a job
  as it parks one holding a nested repository: after a stage by rows 43x and 43y, and at the next
  launch by row 43p (the prelaunch fact counts the name), each with reason `protected`, a
  `CHECKOUT_UNWRITABLE job=<key> path=<p>` line and a `clone_config_changed` event whose
  `checkout_unwritable` field holds the path; `status` prints the same line. A person resolves it by
  removing the commit that adds the name.
- **Index flags.** An entry of the clone's index that carries skip-worktree or assume-unchanged fails
  the stage `index_flags <paths>`.
- **Ignored config-loading files.** Ignored files are not counted, except a file in the config-loading
  set (for example `.claude/settings.local.json` or a nested `CLAUDE.md`): writing one fails the stage
  `config_path_written <paths>`. Files prepare's bootstrap left, listed with their sha256 in
  `J/bootstrap-config-loading.json`, do not count while unchanged. The pre-launch config-loading check
  uses the same function on an engine-built index and refuses a launch
  `FACTORY_REFUSED=worker_config_loading ... path=<p>`. A worker launch whose gate or bootstrap
  settings at the base (`flow.factory.gate`, `flow.factory.bootstrap`, `flow.factory.protectedPaths`
  in the base's `.claude/settings.flow.json`, or the user settings file) cannot be read is refused
  `FACTORY_REFUSED=gate_settings_unreadable` (`not_started_reason` `gate_settings_unreadable`), at the
  launch and again in the launcher process right before claude starts, since the worker's
  protected-path `Edit` deny rules are built from them and are never built from a smaller set.
- Any other dirty path fails the stage `tree_dirty <paths>`; the stage is then snapshotted, reset and
  relaunched fresh.

## Committed paths

For every worker stage the launcher records the HEAD a stage began at in `J/stage-start-head`, with
the commits the clone's `refs/remotes/origin/<base>` and `refs/remotes/origin/<job branch>` name at
that moment, those that exist; a relaunch keeps the head and adds the origin commits it finds then. After
a spec or open_pr stage, the commits since then may change only that
stage's allowed paths, else the stage fails `stage_committed <paths>`. After the first build of a job,
they must change a path outside the allowed paths, else `build_no_commits`; a later build of the same
job is not counted, and its goal check carries that case. The start head is taken anew only at a
launch whose cause row is `first` or `52e`, or when the file is missing or names another stage. Every
other relaunch keeps the head and rewrites only the exclude list, so a failed attempt's commits are
not taken as a new start.

## Attribution lines in worker commits

The worker's commits in a stage are the commits reachable from HEAD, read before the finalize commit,
and not from the stage's start head or from either origin commit recorded with it. Since a relaunch
keeps the start head, they include an earlier attempt's commits and that attempt's finalize commit,
whose message has no attribution line. The commits a merge of the base branch brings in are left
out, so another person's trailer there does not count. A commit whose message has an attribution
line fails the stage `commit_attribution <commit>...`, each commit by its first 12 characters, oldest
first. Case does not matter. A message is split into lines at every line end of its raw bytes: CR LF, a
lone CR and a lone LF each end a line. A line is then read as markdown: HTML character references such
as `&lt;` and `&gt;` are decoded; the zero-width characters U+200B, U+200C, U+200D, U+2060 and the byte
order mark are taken out; the dashes U+2010 to U+2015 and the minus sign U+2212 become `-`, and the
fullwidth colon U+FF1A becomes `:`; a `<code>`, `<kbd>`, `<samp>` or `<tt>` tag becomes a backtick, so
its span reads as a code span; a `<br>`, `<p>`, `<div>` or `<h1>` to `<h6>` tag becomes a space; other
simple inline HTML tags such as `<sub>`, `<b>` and `</sub>` are taken out; leading block markers go, one
at a time and in any order, with the whitespace around them (a quote `>`, a heading marker `#` to
`######`, a bullet `-`, `+` or `*`, an ordered item `N.` or `N)`, a task box `[ ]` or `[x]`); every `*`
and `_` is taken out; and each run of whitespace becomes one space. A `Claude-Session` value and a
session URL are read with their `*` and `_` kept, since a session id holds an underscore.

The line is an attribution line when it is then one of these:

- a `Co-Authored-By` trailer whose name holds the word `claude` or whose address is at
  `anthropic.com` or a subdomain of it. A trailer is the key (with an optional space before the
  colon), the colon, an optional name, an address, at most one `.`, `,`, `;` or `!`, and nothing else.
  The address is `<local@domain>` or a bare `local@domain`. The name is at most four words, and no
  word holds any of `, ; : ? ! ( ) [ ] < >`, except that a word may end in one `[...]` suffix
  (`claude[bot]`). One parenthetical such as `(1M context)` may stand between the name and the
  address and is not counted as name words. Examples:
  `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`,
  `Co-Authored-By: Claude Opus 4.6 (1M context) <noreply@anthropic.com>`,
  `Co-Authored-By: Claude noreply@anthropic.com.` and `Co-Authored-By: <noreply@anthropic.com>`. A
  person whose name in the trailer holds the word Claude is counted too;
- a `Claude-Session` trailer: the key (with an optional space before the colon), the colon, and then
  no value, a value that starts with a Claude Code session URL (bare, in angle brackets or as the
  target of a markdown link) whatever follows it, or a value of one word that holds a digit or an
  underscore once one closing `.`, `,`, `;` or `!` and the emphasis around it are taken off
  (`Claude-Session: https://claude.ai/code/session_<id>`, `Claude-Session: 01Jea2V`);
- the Claude Code footer as the whole line: an optional emoji or emoji shortcode such as `:robot:`,
  then `Generated with` followed by `[Claude Code]` (with or without its link) or `Claude Code`, and
  at most one `.` or `!` after it (`🤖 Generated with [Claude Code](<url>)`);
- only a Claude Code session URL (`https://claude.ai/code/session_<id>`), bare, in angle brackets, in
  a code span, or as a markdown link whose text and target are both such a URL.

These lines pass: a human co-author's trailer such as `Co-authored-by: Jane Doe <jane@example.com>`,
also without angle brackets, or when only its address holds the word claude; a line that starts with
`Co-Authored-By:` and does not fit the trailer form, such as a sentence with no address
(`Co-Authored-By: trailers are rejected by Claude's check`), words after the address
(`Co-Authored-By: Claude <noreply@anthropic.com> # bot`), a name with a comma
(`Co-Authored-By: when a name has Claude, the trailer <x@y.z> fails`) or a name of more than four words
(`Co-Authored-By: questions about Claude go to jane@example.com`); a `Claude-Session:` key followed by
one word with no digit and no underscore (`Claude-Session: TBD`) or by a sentence
(`<b>Claude-Session:</b> is a trailer the check rejects`); a footer with more text after it
(`Generated with Claude Code, then edited by hand.`); a line that mentions co-authored-by after other
text, or says "generated with" and "claude" in any other way (such as "fixtures regenerated with the
claude stand-in"); a session URL inside a sentence; and a line that starts with a code span, in
backticks or in a `<code>`, `<kbd>`, `<samp>` or `<tt>` tag (`<code>Claude-Session:</code> names the
key`).

The probe's P1 (on commits and on
`out/pr.md`) and the pr command's `pr.md` writer (`bin/flow-attribution-lines.sh --check`) use the same
rule; the writer refuses a body with such a line (`PR_FACTORY_OUT_REFUSED=attribution_line`, each
line printed) instead of taking the line out. `PR_FACTORY_OUT` also checks the cleaned lengths with
`bin/flow-pr-text-length.sh` (the cleaning of `bin/_flow_factory_pr_text.py`, the job's issue
number, no repository) and refuses `PR_FACTORY_OUT_REFUSED=length_filter` when that helper does not
run or prints anything but its two lines.
The check runs before the finalize commit, so the engine's own commits (finalize and verdict) are never the ones it fails on.

## What the worker is told after a failed commit check

A relaunch keeps the start head, so the commits that failed a stage `commit_attribution` or
`stage_committed` stay in range, and a retry that does not change them fails the same way. The engine
does not change the job branch; the worker rewrites its own commits. At every launch of the stage
whose cause row is not `first` or `52e` and that has the stage's start commit, the engine reads the
clone and, when it finds such commits or paths, writes `in/stage-feedback.md` (first to
`J/in-copies/`, which every launch copies to `in/`), whatever the last attempt's result was, so an
attempt that ends with no result or fails another way does not take the file away while the commits
are still in range. The file holds:

- the stage's start commit;
- the commits in the range (HEAD, less the start head and the commits origin holds then) whose message
  has an attribution line, each by its full id with those lines;
- for spec and open_pr, the committed paths outside the stage's allowed paths, and the allowed paths;
- fixed instructions: rewrite the commits made since the start commit so that no message holds such a
  line and no commit adds or changes those paths (for example `git reset --soft <start>`, put each
  listed path back as it was at the start commit, and commit again with a clean message); the factory
  checks the commits again when the stage ends.

Every line and path the worker wrote is quoted inside an `UNTRUSTED_WORKER` fence, each cut at 1,000
characters (a path that is not UTF-8 has each bad byte written as U+FFFD). The file stays within
65,536 bytes: commits and paths that do not fit are left out and counted, and the start commit and the
instructions always stay. A resume prompt gets a fixed line naming the file; the fresh spec, build and
open_pr prompts say to read it first when it exists, and so does the factory mode of the resolve,
address, review, start and pr commands, since a fresh resolve, review or rework prompt is the bare
command. The file is removed when the stage passes, at a stage entry (cause row `first` or `52e`), and
at any launch that finds nothing to name. The failed attempt still counts.

## The finalize commit

When the only dirty paths are allowed paths, the engine commits them in the clone:
`git add -- <paths>` and `git -c core.hooksPath=<an empty folder> commit --only -m "chore(flow): record
journal and goal for #N" -- <paths>`. `--only` commits those paths and nothing else that is staged.
The commit carries no trailer and runs with `GIT_CONFIG_GLOBAL=<the job's gh folder>/gitconfig`, the
file the launcher writes from the person's git identity and signing settings at every launch, so it
has the same author and signing as the worker's own commits. A failed commit fails the stage
`finalize_failed <git's first error line>`.

Worker commits follow the repository's rules: the worker's settings file sets
`"attribution": {"commit": "", "pr": ""}`, so Claude Code adds no attribution line, and the commands'
factory mode tells the worker not to type one either: attribution keys in a repository's `.claude`
settings files are Claude Code configuration, not a commit convention. The post-stage check above
fails a stage whose commits still carry one.

## The verdict step

A build's goal reaches `achieved` only through the engine. The worker leaves the goal `active`, writes
its evidence to `out/verdict-bundle.md` and `out/verdict-holdout.md`, and stops; in a worker the Stop
hook allows the stop and writes nothing to the goal. After the post-stage checks pass, the engine:

1. **Reads the criteria** from the journal blob at the job's `spec_commit`, checks that its spec_hash
   is the job's `spec_hash` (else `verdict_spec_mismatch`, or `spec_hash_unrecorded` when either is
   missing), and writes one line per `- [ ]`, `- [x]` or `- [X]` item of the marked
   `## Factory criteria` (none fails `verdict_no_criteria`). The criteria are never the text of the
   build being judged: they are what the spec stage wrote or a person approved.
2. **Runs the judge** outside the sandbox: `bin/flow-judge.sh --judge verdict` from the engine's own
   plugin, with the main checkout as working directory, so `verdict.model` and `verdict.timeoutSeconds`
   come from the person's settings and never from the clone. The input holds the criteria, the
   bundle and the holdout output, each in its own untrusted fence.
3. **Reads the reply.** A non-zero exit counts as unavailable whatever the output holds. The reply
   must hold exactly one `### Overall: PASS|FAIL|NEEDS-HUMAN-REVIEW` line. A PASS counts only when the
   per-criterion table has exactly one row per criterion, numbered 1 to k, each `PASS`.
4. **On PASS only**, under the job lock and only when the clone is still on the job branch at the
   judged head with nothing dirty, builds a commit `chore(flow): record goal verdict for #N` from git
   objects with the worker's identity and signing, moving the goal from `active` to `achieved`; reads
   every object back and compares it; then moves the branch from the judged head to that commit.
   `goal_freeze` records that commit and the sha256 of the goal file the engine wrote, never read
   again from the clone.

Outcomes: PASS leaves the stage succeeded. FAIL fails it `goal_not_achieved verdict=FAIL`,
NEEDS-HUMAN-REVIEW `goal_not_achieved verdict=NEEDS-HUMAN-REVIEW`, and an unavailable judge
`goal_not_achieved verdict=unavailable reason=<why>`. In each failure the goal stays `active`, nothing
is committed, and the stage is retried and then parked like any failed build. The engine reads neither
`verdict.enabled` nor `verdict.requireAllPass`: in factory mode the judge always runs and only PASS
counts. After a FAIL or NEEDS-HUMAN-REVIEW the next launch finds the reply in
`in/verdict-feedback.md`.

**What a PASS means.** The judge reads the worker's bundle, which holds the worker's own captured
command output. No engine step runs the goal's verification commands: they are text the worker wrote,
and running them outside the sandbox would give that text the person's network and credentials. So a
PASS means the judge accepted the worker's evidence, not that the commands passed. A worker that
misreports output, or that writes instructions to the judge into its bundle, can get a PASS; the reply
shape check stops a single injected line, not a reply that is consistent as a whole.

**Criteria a build changed.** A build is judged against the criteria at the commit it started from,
so items the build itself added or changed are not judged by it (ticking a box does not count as a
change). On a job that needs spec approval, such a build parks for approval, and its notice says so;
after the approval the job builds again, and that build is judged against the approved criteria. That
build gets the full retry count, but it runs within what is left of the build-stage budget: when
nothing is left, `next` pauses `stage_budget_exhausted` and launches nothing until the person raises
`flow.factory.worker.stages.build.maxBudgetUsd` or cancels the job. On a job that needs no approval the
change is disclosed only: the job field `criteria_unjudged` records the commit whose criteria were
judged, and no later build clears it.

**Time and cost.** `flow-judge.sh` applies `verdict.timeoutSeconds` (5 to 600 s, default 300); the
launcher's own limit is 600 s plus a margin, so it only catches a hung judge. Recording the goal has
its own 60 s limit. There is no USD cap per judge call; the cost is bounded by the size limits of the
input files, the time limit and one call per build attempt. The judge's cost is charged to the job as
its own run (basis `verdict_judge`) and counts toward the build stage's spend. The worker gets the
room left in the build-stage budget and the verdict call is charged after it, so one build attempt can
end above that budget by one verdict call.

**A verdict commit whose result was lost.** Before moving the branch the engine writes
`J/verdict/pending.json` (directive, judged head, goal path, goal sha256, commit). It is removed once
the build's PASS result is applied. When a launcher stops between the branch move and that, the next
build launch reads the file: when the commit is the job's frozen verdict commit it only removes the
file; when HEAD is that commit and the commit holds nothing but the goal move, it moves the branch back
to the judged head; then it removes the file. The worker then finds the goal `active`, and the build
is judged again.

## The gate

The gate is an engine directive: it starts no worker and no session. It runs in the launcher process
and holds the job's worker slot, so its commands get the slot's `PORT`.

- **Settings at the base.** `flow.factory.gate.commands`, `flow.factory.gate.timeoutSeconds` and
  `flow.factory.protectedPaths` are read from `.claude/settings.flow.json` at the base commit B and from
  your user settings, never from a local settings file or from the job clone. B is the commit the main
  checkout's `refs/remotes/origin/<base>` names after the engine's own fetch. The commands are the
  base list followed by your list, a later duplicate dropped; the larger of the two timeouts counts;
  the two `protectedPaths` lists are joined.
- **Committed content only.** The engine copies the clone's HEAD into the main checkout as
  `refs/flow-factory/issue-<N>/head` and calls that commit H. The protected check reads the changes
  from the merge base of H and B to H there, never the clone's objects, refs, index or working tree.
- **Protected check.** A committed change under a protected or config-loading path, under a script
  a base gate or bootstrap command names, or to the job's goal file after build sends the job to
  needs_human with reason `protected`, and no command runs. So does a symlink or submodule committed
  at such a path or at a folder above one, and a symlink added or changed anywhere whose target is
  absolute or leaves the repository, since Claude Code would load a `CLAUDE.md` through it from
  outside. Targets are walked as the operating system walks them: each `..` applies to the folder
  the links before it reach, and a link is followed only by its exact name. The check cannot run
  when a symlink's name, at the base or at H, differs from another name in the same tree, or from a
  folder above one, only in case or Unicode form, or a folder above a symlink differs so from
  another entry's name, or when a walk names a link in another case: which of the two a path reaches
  differs between a case-insensitive checkout and Linux. Names that differ only in case with no
  symlink among them are compared as usual. Nor can it run for a symlink target longer than 4096
  bytes, a walk that reaches a longer path, or a longer path in a tree that holds a symlink, since
  no checkout holds one. When the branch changes a symlink or submodule, every symlink it holds is
  walked again, and one it left alone counts too if it now leaves the repository and did not at the
  base, or now reaches another place outside the repository than it did at the base. A submodule
  elsewhere is not a finding: job clones never check submodules out. Links
  the base holds are followed, link after link, to the files they reach. The plugin's protected set is `.claude/**`, `.mcp.json`,
  `**/CLAUDE.md`, `**/CLAUDE.local.md`, `AGENTS.md`, `.flow/workflows/**`, `.flow/triggers/**`,
  `.github/workflows/**`, `.github/actions/**`, `CODEOWNERS`, `.github/CODEOWNERS`,
  `docs/CODEOWNERS` and `<runtime dir>/goals/**`, plus the `protectedPaths` lists. Paths are compared
  without regard to case or Unicode normal form. The same check runs before every launch and right
  before every engine push.
- **No commands.** With no gate commands at B, or with settings at B the engine cannot read, the job
  parks in needs_human with reason `gate_commands_missing`. Before any job gets there,
  `flow-factory.sh status` prints `WARN gate_commands_missing base=<base> ref=<first 12 hex of B>`
  for each base of a job that is not finished, and for the branch `refs/remotes/origin/HEAD` names,
  whose list at B is empty or cannot be read (`ref=none` when the base's ref does not resolve).
  Status fetches nothing, so B is the base ref as the main checkout last fetched it.
- **Running the commands.** In the job clone, under the worker sandbox, with no GitHub token and no
  `SSH_AUTH_SOCK`, and with `python` and `python3` linked to the recorded interpreter. They run in
  order and stop at the first failure. A command has no time limit of its own unless
  `gate.timeoutSeconds` is set, and then that is each command's limit. The gate as a whole stops after
  7,200 seconds, or, when `gate.timeoutSeconds` is set, after that many seconds for each command plus
  600.
- **Branch-written checks.** The verification commands of the job's goal file are listed as advisory
  checks and not run: the base gate commands are the only check the branch could not change.
- **Diff risk.** The risk check runs over the paths changed from the merge base to H. A high risk
  (an unknown risk counts as high) with no approval naming H parks the job in needs_spec_approval,
  whether `specApproval` is `high` or `all`; an approval at H returns it to the gate.
- **The record.** Each run writes `J/round-<k>/gate-<H>.json`: the head, the base, the merge base,
  the settings it read, the interpreter, each command with its exit status, time and output tail, the
  protected findings, the goal status, the diff risk, the advisory checks and the result (`pass`,
  `fail`, `protected` or `gate_commands_missing`). A pass counts only while H is the clone's HEAD, the
  remote job branch and the pull request's head.

## The pull request

The engine pushes the job branch itself, with one push function that runs the clone config comparison
and the protected check on the exact commit right before git, and never forces. The push call has a
time limit of 1800 seconds, so a large first upload or a slow link has time to finish; the
`ls-remote` before it, which looks for the commit on origin, keeps the 60-second limit of the
engine's other short git calls. A push stopped at its limit is tried again at the next pass. After
the push the engine creates a
draft pull request, or edits the body of the job's pull request, from the launcher's copy of
`out/pr.md`, never from `out/pr.md` itself.

- **Title.** Line 2 without `# `, cleaned as below.
- **Body.** Line 1 is the engine's marker `<!-- FLOW_FACTORY job=<job key> event=<intent id> -->`,
  then a blank line, the worker's body (lines 4 onward) cleaned as below, a blank line, and the
  sentence "The only check this branch could not change is the base-branch gate command list
  (`gate.commands`); every other check, including this job's acceptance evidence, was written by the
  job's own worker."
- **Cleaning.** The rules of the engine's comments, without their cut: every backtick is escaped,
  `<!--` is broken, a line starting `/flow-factory` and every @mention are put in a code span. So
  that worker text does not leave one of these blocks open around the sentence after it, every `<?`
  and `<!` gets a space after its `<`; every `<pre`, `<details`, `<script`, `<style` and `<textarea`
  (in any case, folding A-Z only: `<ſcript` with a long s, U+017F, is no tag) gets one too when
  that tag is left open (more openers than closers after them, read in order), so a closed
  `<details>` block is kept; and a line starting with `~~~` gets a backslash before it; a backtick
  fence never opens, since its backticks are escaped. A closer counts only when it is a real end
  tag once rendered: the exact text `</details>`, `</pre>` and so on (any
  case; so `</pre >` or `</details` with no `>` does not count), on a line of an HTML block (a line
  whose first column begins `<details`, `</details`, `<pre`, `<script`, `<style` or `<textarea`,
  outside a fenced code block of the worker's text, and the lines after it up to a blank line for
  `<details>`, or up to the line with the exact closer for the others), not escaped with a
  backslash, not inside another tag (an attribute value), and not while another tag whose content
  an HTML parser reads as text is open: `<pre>`, `<script>`, `<style>`, `<textarea>`, `<title>`,
  `<xmp>`, `<iframe>`, `<noembed>`, `<noframes>` or `<noscript>` until its own exact closer, and
  `<plaintext>` to the end. A blank line is one of spaces and tabs only. A `<pre`, `<script`,
  `<style` or `<textarea` line starts no block while another HTML block is open from a line that
  starts (after at most three spaces) with an HTML block tag name such as `<div` or `</table`, or
  that holds one complete open or closing tag alone, such as `<span>`, up to the next blank line
  (a vertical tab or form feed counts as a space after the tag name, as in GitHub's cmark-gfm, and
  also after the lone tag, which may veto more than cmark-gfm does, the safe side):
  CommonMark reads that line as part of the open block. Such a start is looked for on every line,
  fence lines included, and also after a paragraph line, where CommonMark would not start a block
  for a lone tag; both stay on the safe side. A closer anywhere else (indented code, a list item or
  block quote, a link, a paragraph) does not count: when it is in doubt whether a closer is real,
  the opener is broken. Other tags left open (for example `<s>`, `<table>`, `<div>` or `<xmp>`) are
  left as written and can still change how the sentence renders, and so can a tag whose quoted
  value is never closed, a residual risk. These rules follow the CommonMark and GFM HTML-block
  rules on the safe side and were checked with pandoc's GFM reader, not with GitHub itself.
  A closing keyword (close,
  closes, closed, fix, fixes, fixed, resolve, resolves, resolved) followed directly by another
  issue's `#M`, `owner/repo#K` or `https://github.com/<o>/<r>/issues/<n>` has the `#` written as
  `&#35;`, or the `/` before the number as `&#47;`, so none of those three forms closes another
  issue. Other forms are left as written: a reference wrapped in markdown or HTML (`[#9](...)`,
  `**#9**`, `<https://...>`), one right after the colon with no space, `http://`, `www.`, a link
  with no scheme and `GH-<n>`. If GitHub honours one of them, it can close another issue at merge, a
  residual risk the design records. `Closes #<N>` for the job's own issue is kept.
- **Size.** The body is never cut. An assembled body over 65,536 characters fails the stage
  `pr_md_invalid too_large` before any GitHub call.

## Engine git

Every engine git call runs with `GIT_NO_REPLACE_OBJECTS=1`. The worker can write `.git/refs/` in its
clone, and replace refs are not pushed by default, so without this the engine could hash and judge
objects other than the ones the branch holds.

## Job clones

Prepare writes `flow.factoryClone=issue-<N>` into a new job clone's `.git/config`, which the worker
cannot write. The wrapper's working-directory lookup refuses `FACTORY_REFUSED=job_clone` when the
repository it found carries that key, or when any repository that encloses it does (a worker can make
a nested repository inside its clone and hide it with a committed `.gitignore` line). `await` and
`context --mode` then fall back to the factory of `FLOW_FACTORY_MAIN`; the Python lookup applies the
same rule. So no probe record and no interpreter it names is read from inside a job clone.

A job clone made before this key existed has no key, and the protection does not hold in it. Delete
such a clone by hand.

### A new job of the same issue

When an issue whose job is terminal gets a new job, the engine first moves the old job's own files in
the job folder J into `J/archive/j<seq>/`, in this order: each `J/round-<k>/` (ledger, gate records,
`route.env`, feedback files), `J/review/`, `J/in-copies/`, `stage-start-head`, `answers.json`, then
`job.json`, `events.jsonl` and `pending/`. A name already in the archive folder stays where it is, and
a creation that stops part way keeps `job.json` in J, so the next creation archives the rest. The new
job's ledger, cycle numbers, marker agreement, stage start and spec input then read only its own
files. The new job reuses the clone, so the clone's files (`clone-config/`,
`bootstrap-config-loading.json`) stay, and so do `questions/` and the files keyed by job or directive.

If a stop or a failed write falls between a marker's ledger entry and its `marker_posted` line, the
next replay posts nothing, adds no second ledger entry and writes the missing line with
`author_association` null. This holds for the stage's writes and for the release of a held marker
(rows 41 and 41k). Status names the association from the latest line that has one.

Rebuild writes each missing `J/round-<k>/ledger.json` whole, in one atomic write, so a stopped rebuild
leaves the file absent or complete.

## The off-mode live-job guard

`bin/flow-live-job.sh <N>` tells a person's command whether issue N has a live factory job. It reads
`flow-factory.sh status --json --issue <N> --jobs-only` (only the `jobs` and `unreadable` lists; none of the status lines, so no `claude --version` or `gh --version` runs) and prints nothing when the issue has no job or its job is
terminal, `factory job <key> is in <state>; cancel it or act through the factory` for a live job, and
`factory: unavailable (<reason>)` when it cannot tell, and the caller goes on. `<reason>` is one of:

- `plugin_unreadable`: the script could not find its own folder.
- `jq_missing next: install jq`: `jq` is not on `PATH`.
- the text after `FACTORY_REFUSED=` when the status call refuses.
- `status_failed exit=<n>`: the status call exited with another status.
- `status_output_unreadable`: the status call printed output that is not its JSON.
- `job_unreadable`: the status call could not read the issue's job file.

Outside a worker and only when `flow.factory.enabled` is `true`, `/flow:start` (its preflight, before
its first write), and `/flow:review` and `/flow:address` on a pull request (their pull request context
fence, with the pull request's linked issue), run it: a live job stops the command, and
`factory: unavailable` lets it go on.

## Questions in a worker

A worker stores every question with `flow-question.sh add --journal --issue <N> ...`. `Blocking: yes`
(and a decision or permission site with no Blocking level) is then followed by
`flow-factory.sh await <qid>` in a loop: `WAITING` means call it again, `ANSWERED <choice> <text>`
gives the answer, and on `PARK` the worker stops. `Blocking: soft` and `Blocking: no` take the recommended option at once, recorded with
`answer <id> --choice 1 --by recommendation --journal`; the pull request body lists the soft ones. See
`references/escalation-format.md`, `## Delivery contract`.
