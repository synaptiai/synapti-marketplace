# Gate Configuration

Configuration reference for flow's safety gates and tier settings.

## Settings File Locations

Settings cascade — highest precedence first; first non-empty value wins:

1. `.claude/settings.flow.local.json` — project-local; gitignored (your machine-local pin for this repo)
2. `.claude/settings.flow.json` — project-shared; committed (team defaults)
3. `~/.claude/settings.flow.json` — user-global; cross-project default
4. `${CLAUDE_PLUGIN_ROOT}/settings.json` — plugin default; bundled with flow

The two project files are read at the top of the repository (`git rev-parse --show-toplevel`), whatever directory a command, hook or the git and gh wrappers run in, by `bin/cascade-resolve.sh` and by the command blocks that read them directly (the marker trust list of `/flow:merge`, `/flow:status` and `/flow:address`, and the `agentTeams` gate of `/flow:review`, which take the path from `bin/cascade-resolve.sh --project-settings-path`), so a setting such as `tiers.push: confirm` holds for a push started in a subdirectory. Outside a git repository, or when git's top is your home directory (a home kept in git is yours, not a repository), they are read in the working directory. `/flow:setup` writes and upgrades the project file in the same place (`bin/cascade-resolve.sh --project-settings-path` names it), from whatever directory it runs in, and reports a `.claude/settings.flow*.json` in the working directory or in `CLAUDE_PROJECT_DIR` below the top, which is not read.

See [Settings Cascade](#settings-cascade) below for the full precedence rules and worked examples.

## Tier Settings

```json
{
  "tiers": {
    "push": "journal",
    "prCreate": "journal",
    "issueAssign": "journal",
    "issueUpdate": "journal",
    "issueCreate": "journal",
    "merge": "confirm",
    "release": "confirm"
  }
}
```

The schema accepts `autonomous`, `journal` or `confirm` for each key. Tier 2 actions push, PR creation, issue creation, issue assignment and writes to an existing issue or pull request follow `tiers.push`, `tiers.prCreate`, `tiers.issueCreate`, `tiers.issueAssign`, `tiers.issueUpdate` (default journal: run and write one breadcrumb to the git-ignored auto-log trail; autonomous runs; confirm asks). Merge, release and pushing or deleting a tag are always confirm.

| Value | Behavior |
|-------|----------|
| `autonomous` | Execute without any user interaction |
| `journal` | Execute, and write one breadcrumb (UTC time, setting, command) to the git-ignored auto-log trail: `<journal dir>/auto-log/issue-{N}.{YYYY-MM}.md` on a branch naming issue N, `auto-log/session-{YYYY-MM-DD}.md` otherwise. Nothing is written in a repository with no journal directory, and the tracked journal is not touched. |
| `confirm` | Ask first: a permission prompt that names the action, its setting and the command. In `claude -p` it is a refusal. |

The `tier-gate.sh` PreToolUse hook applies these values to every Bash command that runs one of the actions below, and flow's `git` and `gh` wrappers check them again when the program starts. See [`three-tier-safety.md`](three-tier-safety.md) for how each reads a command and what neither covers.

### Actions

| Key | Default | Allowed values | Action |
|-----|---------|----------------|--------|
| `push` | journal | autonomous, journal, confirm | `git push` of branches to a remote |
| `prCreate` | journal | autonomous, journal, confirm | `gh pr create` (`gh pr new`); `gh api` POST to `.../pulls`; GraphQL `createPullRequest` |
| `issueAssign` | journal | autonomous, journal, confirm | `gh issue edit --add-assignee`; `gh api` POST to `.../issues/{n}/assignees`, PATCH or PUT on `.../issues/{n}` with an assignee field; GraphQL `addAssigneesToAssignable` |
| `issueUpdate` | journal | autonomous, journal, confirm | Writes to an issue or pull request that already exists: `gh issue comment`, `gh issue close`, `gh issue reopen`; `gh pr comment`, `gh pr review`, `gh pr ready` (and `--undo`), `gh pr close`; `gh issue edit` and `gh pr edit` with a label, body, title or reviewer option; `gh label create`; `gh api` POST to `.../issues/{n}/comments`, PATCH or DELETE on `.../issues/comments/{id}`, POST to `.../pulls/{n}/reviews`, `.../pulls/{n}/comments`, `.../pulls/{n}/comments/{id}/replies` or `.../pulls/{n}/requested_reviewers`, PATCH or DELETE on `.../pulls/comments/{id}`, POST, PUT or DELETE on `.../issues/{n}/labels`, DELETE on `.../issues/{n}/labels/{name}`, PATCH on `.../pulls/{n}` with a state, body or title field, and PATCH on `.../issues/{n}`; GraphQL `addComment`, `updateIssueComment`, `addPullRequestReview`, `submitPullRequestReview`, `addPullRequestReviewComment`, `addPullRequestReviewThreadReply`, `addLabelsToLabelable`, `removeLabelsFromLabelable`, `markPullRequestReadyForReview`, `convertPullRequestToDraft`, `closePullRequest`, `updatePullRequest`, `requestReviews`, `updateIssue`, `closeIssue`, `reopenIssue`. A command that also assigns counts under `issueAssign` as well |
| `issueCreate` | journal | autonomous, journal, confirm | `gh issue create` (`gh issue new`); `gh api` POST to `.../issues`; GraphQL `createIssue` |
| `merge` | confirm | confirm (floor) | `gh pr merge`; `gh api` PUT or POST to `.../pulls/{n}/merge` or `.../merges`; GraphQL `mergePullRequest`, `enablePullRequestAutoMerge`, `enqueuePullRequest`, and any mutation whose name holds Merge |
| `release` | confirm | confirm (floor) | `gh release create` (`gh release new`), journaled with `--verify-tag` when the tag is already on origin (below); `gh release edit`, `delete`, `upload`, `delete-asset`; `gh api` POST to `.../releases` or `.../releases/{id}/assets`, PATCH on `.../releases/{id}`, DELETE on `.../releases/{id}` or `.../releases/assets/{id}`; GraphQL `createRelease`, `updateRelease`, and any mutation whose name holds Release or Ref; pushing a tag (below) |

Pushing a tag is the `release` tier, not `push`: `git push` with `--tags`, `--follow-tags`, `--mirror` or `-c push.followTags=true`, or any push in a repository whose git configuration sets `push.followTags` to true (a `-c` on the command line overrides it); `git push <remote> tag <name>`; a refspec with `refs/tags/` on either side (`HEAD:refs/tags/v1`); a refspec whose source or destination is a tag that exists in the repository (`git push origin v1.2.0`, while a branch named `v1-fix` stays `push`), or a `tags/<name>` source; a push to a remote whose configuration sets `remote.<name>.mirror`, or whose `remote.<name>.push` refspecs send tags when the command names no refspec; and `gh api` POST to `.../git/refs` with a `refs/tags/` ref. Options are read as git reads them, so an abbreviation git accepts (`--tag`, `--mirr`, `--follow-tag`, `--del`) or a bundle of short options (`-qd`) counts. Deleting a tag is `release` too: `git push <remote> :<tag>`, `--delete`/`-d <tag>`, and `gh api` DELETE or PATCH on `.../git/refs/tags/<tag>`; deleting a name that is neither a tag nor a known branch (local, or remote-tracking on that remote) asks, since it may be a tag on the remote. A command that pushes a branch and a tag is `release`. A push whose source is not a local branch may push a tag, so it asks too: a name that does not exist yet (`git tag v7 && git push origin v7`), a glob (`refs/*:refs/*`), a commit, or a variable (`git push origin "$TAG"`). So does setting a remote's `mirror` or `push` for one command (`-c`, `--config-env`, `GIT_CONFIG_*`). `git -C <dir>`, `--git-dir`, `--work-tree`, and `GIT_DIR=` or `GIT_WORK_TREE=` before git name the repository the push acts on: its tags, its `push.followTags`, its remotes' configuration and its auto-log trail are used. When that repository cannot be found, the push asks.

`gh release create <tag> --verify-tag` is journaled instead of asked when gh creates the release in origin's repository and `git ls-remote --tags origin` finds the tag there within 5 seconds: that tag's push was already confirmed. The repository gh uses is `-R`/`--repo`, else `GH_REPO`, else the remote `gh repo set-default` chose or the only remote, and it must be origin's. Without `--verify-tag`, with the tag missing from origin, when the check fails or times out, when the repository cannot be confirmed to be origin's, with `GH_HOST` set, or after a `cd` or a `GH_REPO` setting earlier in the same command, it asks.

`gh release edit` (which publishes a draft with `--draft=false`), `gh release delete`, `gh release upload` and `gh release delete-asset` are `release`: each changes a release, or the files people download from it. `gh api` also counts for these: PATCH on `.../releases/{id}`, DELETE on `.../releases/{id}` or `.../releases/assets/{id}`, and POST to `.../releases/{id}/assets` are `release`; PATCH or PUT on `.../issues/{n}` with an `assignee` or `assignees` field is `issueAssign`; the writes in the `issueUpdate` row above are `issueUpdate`; and a GraphQL mutation named `mergePullRequest` or `enablePullRequestAutoMerge` (`merge`), `createRelease` or `updateRelease` (`release`), `createPullRequest` (`prCreate`), `createIssue` (`issueCreate`), `addAssigneesToAssignable` (`issueAssign`) or one of those in the `issueUpdate` row (`issueUpdate`), read from `-f`/`-F query=...`, `query=@file` or `--input file`. Any other mutation field whose name holds Merge, in any case, or is `enqueuePullRequest`, is `merge`, and one whose name holds Release or Ref (`createRef`, `updateRef`, `deleteRef`, `deleteRelease`) is `release`. A GraphQL query the hook cannot read (a variable, stdin, a missing file) names no action for it; the gh wrapper reads the query gh is given when it runs.

`merge` and `release` cannot be lowered: a value below `confirm` is ignored with one warning on stderr naming the setting, and the action still asks. A value outside the three for the other keys, or a setting the cascade cannot read, lets the action run with one warning.

## Timeout Settings

```json
{
  "timeouts": {
    "devServerStartup": 30,
    "e2eTest": 120,
    "qualityCheckMaxIterations": 3,
    "teammateTimeout": 300
  }
}
```

| Key | Default | Unit | Purpose |
|-----|---------|------|---------|
| `devServerStartup` | 30 | seconds | Max wait for dev server |
| `e2eTest` | 120 | seconds | Max E2E test suite time |
| `qualityCheckMaxIterations` | 3 | count | Max fix-and-retry loops |
| `teammateTimeout` | 300 | seconds | How long a Path A review variant may take before its facet falls back to the other variant (guidance the agent applies; no script reads it) |

## Convention Settings

```json
{
  "conventions": {
    "commitTypes": ["feat", "fix", "docs", "..."],
    "branchPatterns": {
      "feature": "feature/issue-{N}-{desc}",
      "fix": "fix/issue-{N}-{desc}",
      "docs": "docs/issue-{N}-{desc}"
    }
  }
}
```

`/flow:release` names its release branch with `conventions.branchPatterns.release`, `{version}` replaced by the version; when the key is not set it uses `chore/release-{version}`.

## Journal Settings

```json
{
  "journal": {
    "dir": ".decisions"
  }
}
```

## Learning Settings

```json
{
  "learning": {
    "enabled": true,
    "proposalDir": "~/.claude/flow-proposals"
  }
}
```

`learning.proposalDir` and `learning.transcriptDir` are read from your user settings file (`~/.claude/settings.flow.json`, or `FLOW_USER_SETTINGS`) and the plugin default only. A value in the project files is not used, and neither is a value that is not an absolute path (or one starting with `~`).

## Settings Reference

One row per setting. The default is the value in the plugin's `settings.json` (or the schema default where `settings.json` does not set the key). "What reads it" names the script that resolves the value, or the command, skill or agent whose instructions tell the agent to apply it.

| Key | Default | What reads it |
|-----|---------|---------------|
| `agentTeams` | `false` | `/flow:review` Phase 3 Path A gate |
| `agentTeamModel` | `sonnet` | `/flow:review` Path A dispatch |
| `tiers.push`, `tiers.prCreate`, `tiers.issueAssign`, `tiers.issueUpdate`, `tiers.issueCreate` | `journal` | `hooks/scripts/tier-gate.sh` and the `git`/`gh` wrappers (`hooks/scripts/lib/tier-runtime.sh`), which take the first source that has a value; and, when the factory is enabled, the factory engine (`bin/_flow_factory_tiers.py`), which takes the strictest of the base branch's project file, the local file, the user file and the plugin default ([`three-tier-safety.md`](three-tier-safety.md#the-flow-factorys-own-checks)) |
| `tiers.merge`, `tiers.release` | `confirm` (floor) | same; a lower value is ignored with a warning |
| `timeouts.devServerStartup` | `30` | `integration-verifier` agent, `runtime-verification` skill |
| `timeouts.e2eTest` | `120` | `integration-verifier` agent, `runtime-verification` skill |
| `timeouts.qualityCheckMaxIterations` | `3` | `/flow:start` Phase 3 quality loop (agent instruction) |
| `timeouts.teammateTimeout` | `300` | `team-coordination` skill (agent instruction; no script reads it) |
| `conventions.commitTypes` | `feat`, `fix`, `docs`, `style`, `refactor`, `test`, `chore`, `perf`, `ci`, `build`, `revert`, `improve` | `convention-checker` agent, `convention-enforcement` skill, `/flow:setup` |
| `conventions.branchPatterns` | `feature`, `fix`, `docs` patterns (`{type}/issue-{N}-{desc}`) | `convention-enforcement` and `branch-and-task-management` skills, `/flow:setup` |
| `conventions.branchPatterns.release` | not set; `/flow:release` uses `chore/release-{version}` | `/flow:release` Phase 2 |
| `merge.strategy` | `squash` | `/flow:merge` |
| `merge.deleteBranch` | `true` | `/flow:merge` |
| `merge.markerTrust.allowedAssociations` | `["OWNER","MEMBER","COLLABORATOR"]` | `/flow:merge`, `/flow:status` (finding-ledger marker filter), and the factory engine, which runs `/flow:merge`'s own trust block from its own install in the main checkout |
| `conflictResolution.autoResolveTrivial` | `true` | `/flow:resolve`, `merge-conflict-resolution` skill |
| `conflictResolution.maxConflictFiles` | `20` | `/flow:resolve`, `merge-conflict-resolution` skill |
| `release.tagPrefix` | `v` | `/flow:release` Phase 2 |
| `learning.enabled` | `true` | `hooks/scripts/session-end-learn.sh` |
| `learning.proposalDir` | `~/.claude/flow-proposals` | `/flow:learn` (user settings and plugin default only) |
| `learning.sources` | `["journal","transcripts"]` | `/flow:learn`, `session-end-learn.sh` |
| `learning.transcriptDir` | `""` (Claude Code's transcript directory) | `/flow:learn`, `session-end-learn.sh` (user settings and plugin default only) |
| `journal.dir` | `.decisions` | `bin/journal-dir.sh`, and every command and hook that writes the journal through it |
| `design.riskAreas` | `[]` | `/flow:start` Phase 1 risk check (`bin/flow-risk-check.sh`): shell patterns of areas that get the design step |
| `design.hotspotFixCommits` | `3` | `/flow:start` Phase 1 risk check: fix commits among the last 200 that make a file a hotspot; `0` turns it off |
| `specFirst.requireAcceptanceCriteria` | `true` | `/flow:start` Phase 1 |
| `specFirst.allowSpecFreeLabels` | `["documentation","chore"]` | `/flow:start` Phase 1 |
| `specFirst.riskMap` | `true` | `/flow:start`, `specification-capture` skill |
| `verdict.enabled` | `true` | `/flow:start` Phase 4 step 6 |
| `verdict.requireAllPass` | `true` | `/flow:start` Phase 4 (NEEDS-HUMAN-REVIEW handling) |
| `verdict.model` | `""` (no `--model`; the claude CLI's default) | `bin/flow-judge.sh --judge verdict`; allowed `haiku`, `sonnet`, `opus` |
| `verdict.timeoutSeconds` | `300` | `bin/flow-judge.sh --judge verdict`; a whole number from 5 to 600, otherwise the default |
| `review.groundingCritic` | `off` | `/flow:review` (Path B), `/flow:pr` (user settings and plugin default only). A factory review does not read it: its route turns the grounding critic on for a high-risk diff and off otherwise |
| `review.routing.models.low` | `haiku` | `bin/_flow_factory_tiers.py` (`review_routing`): the model of every reviewer dispatch of a low-risk factory review (the diff risk and the spec risk both normal, and no diff category a hit or unavailable; a later review in the same round never goes below the level of the round's latest route). Read from the user settings file and the plugin default only, never from a repository's settings files or a job clone; one of `haiku`, `sonnet`, `opus`, `fable`, `inherit`, any other value being replaced by the default with `WARN review_routing_invalid` |
| `review.routing.models.medium` | `sonnet` | `bin/_flow_factory_tiers.py` (`review_routing`): the model of every reviewer dispatch of a medium-risk factory review (neither low nor high), read as `review.routing.models.low` is |
| `review.routing.models.high` | `opus` | `bin/_flow_factory_tiers.py` (`review_routing`): the model of every reviewer dispatch of a high-risk factory review (the diff risk high or unknown, or the spec risk anything but normal, a missing one included), read as `review.routing.models.low` is |
| `review.routing.strongest` | `opus` | `bin/_flow_factory_tiers.py` (`review_routing`): the model of the security reviewer's two dispatches, which a factory review runs when the auth or dependency category is a hit or unavailable, when the intake names the security surface, or when the round's latest route already ran the security reviewer twice; read as `review.routing.models.low` is. When the user settings file cannot be read (including a `~/.claude/settings.flow.json` that is there but is not a regular file, such as a symbolic link to nothing or a folder, while `FLOW_USER_SETTINGS` is not set), every level takes this model and `WARN review_routing_unreadable` is printed |
| `systemOne.provider`, `baseUrl`, `model`, `apiKeyEnv`, `timeoutMs`, `stateTokenCap` | `none`, `""`, `""`, `""`, `3000`, `0` | `bin/_flow_s1.py`, `bin/flow-s1-mode.sh` (user settings and plugin default only); see [System One](system-one.md#configure-it) |
| `systemOne.batch` | `off` | `bin/flow-s1.sh` (user settings and plugin default only) |
| `systemOne.uses.<site>` | `off` for every site | `bin/flow-s1-mode.sh`, `hooks/scripts/lib/s1-guard.sh`; a repository can only lower your mode |
| `testing.tddMode` | `enforce` | `/flow:start` Phase 3, `/flow:address`, `tdd-patterns` skill |
| `testing.tddModeOptOut` | `false` | `/flow:start` Phase 3, `tdd-patterns` skill (`suggest` only with this set to `true`) |
| `testing.taskCompletionGate` | `block` | `hooks/scripts/verify-task-completion.sh` |
| `testing.qualityCommandPatterns` | `[]` | `hooks/scripts/record-quality-run.sh` |
| `debugging.maxHypotheses` | `3` | `debugging-patterns` skill |
| `reviewCycleLimit` | `10` | `/flow:address`, `llm-operator-principles` skill |
| `fixForwardMaxIterations` | `10` | `/flow:start`, `/flow:pr`, `/flow:review`, `/flow:address` fix loops |
| `autonomous` | `false` | `bin/flow-ask-policy.sh`, the `ask-policy.sh` hook on `AskUserQuestion`, `llm-operator-principles`: `true` sets the ask policy to autonomous, so a question that only asks for a default is not asked (the agent takes its recommendation and records it); decisions and permissions, merge and release among them, still ask. Not read in a factory worker (any of `FLOW_FACTORY_JOB`, `FLOW_FACTORY_DIRECTIVE` or `FLOW_FACTORY_IO` set): there the policy is `autonomous` when the job context is valid and `halt` otherwise, and the hook denies every question ([`ask-policy.md`](ask-policy.md)) |
| `minimalScope` | `false` | `hooks/scripts/ask-issue-create.sh`, `/flow:review`, `/flow:address` |
| `closedLoop.enabled` | `true` | `/flow:start` and `/flow:pr` verification settings blocks (`CLOSED_LOOP=`): false runs each build-and-run and runtime check once and asks on a failure |
| `closedLoop.requireRuntimeVerification` | `true` | `/flow:start` and `/flow:pr` verification settings blocks (`RUNTIME_VERIFICATION=`): false lets Phase 4 skip runtime verification without an escalation |
| `closedLoop.maxBuildIterations` | `5` | `/flow:start` Phase 3, `/flow:resolve`, `runtime-verification` skill |
| `closedLoop.maxServerRetries` | `3` | `/flow:start`, `runtime-verification` skill |
| `closedLoop.maxDebugIterations` | `5` | `/flow:start` Phase 3, `debugging-patterns` skill |
| `lsp.enabled` | `true` | `capability-discovery` and `runtime-verification` skills |
| `lsp.timeout` | `5000` (ms) | `capability-discovery` and `runtime-verification` skills |
| `lsp.diagnosticsAsQuality` | `true` | `runtime-verification` and `autonomous-workflow` skills |
| `visualVerification.enabled` | `true` | `/flow:start` and `/flow:pr` verification settings blocks (`VISUAL_VERIFICATION=`): false skips visual verification, recorded as SKIP |
| `visualVerification.viewports` | desktop 1280×720, tablet 768×1024, mobile 375×812 | `visual-verification` skill |
| `visualVerification.maxIterations` | `3` | `integration-verifier` agent |
| `visualVerification.requireVisualVerification` | `false` | `/flow:pr` Phase 4 |
| `visualVerification.flows` | `on` | `visual-verification` skill |
| `visualVerification.maxFlowSteps` | `8` | `visual-verification` skill |
| `visualVerification.screenshotDir` | `.screenshots` | [`visual-verification-output.md`](visual-verification-output.md) (agent instruction) |
| `duplication.enabled`, `minLines`, `minTokens`, `excludePaths` | `true`, `5`, `20`, test, vendor, build, journal and `.flow` paths | `bin/flow-clone-scan.sh`, run by `/flow:pr` and `/flow:review` With `flow.runtime.stateDir` set, add that directory to `excludePaths`; the default lists `.flow` only. |
| `flow.runtime.enabled` | `true` | every command that creates a FlowRun, `hooks/scripts/session-end-state.sh` |
| `flow.runtime.stateDir` | `.flow` | `bin/flow-runtime-dir.sh` and `runtime_dir()` in `bin/_repo_dir.py`, which every reader and writer of runtime state (goals, runs, triggers, watch state, workflow overrides, review exceptions) uses: a relative path with no `..` component that ends inside the repository with no symlink on the way, any other value warns once and `.flow` is used. Not `FLOW_STATE_DIR`, the per-user state directory |
| `flow.runtime.runRetentionDays` | `30` | `hooks/scripts/session-end-state.sh`: removes runs that ended (completed or cancelled), whose `run.yaml` was last written more than this many days ago, and that git does not track |
| `flow.goals.enabled` | `true` | `/flow:goal`, `/flow:start`, `/flow:pr`, `/flow:merge`, `/flow:status`, `/flow:learn` |
| `flow.goals.goalCreation` | `auto` | `/flow:start`, `/flow:pr`, `/flow:merge`, `/flow:setup` |
| `flow.goals.requireGoalForStart` | not set (deprecated) | read only to map onto `goalCreation` (`bin/flow-migrate-settings.sh`, `/flow:start`) |
| `flow.goals.stopHookEnforcement` | `warn` | `hooks/scripts/flow-goal-stop.sh` |
| `flow.goals.failAfterStuckTurns` | `3` | `flow-goal-stop.sh`, `flow-goal-evaluator.sh` |
| `flow.goals.executeVerificationCommands` | `false` | `hooks/scripts/flow-run-deterministic-checks.sh` |
| `flow.goals.judge.model` | `haiku` | `bin/flow-judge.sh --judge goal`; allowed `haiku`, `sonnet`, `opus` |
| `flow.goals.judge.timeoutSeconds` | `60` | `bin/flow-judge.sh --judge goal`; a whole number from 5 to 600, otherwise the default |
| `flow.workflows.enabled` | `true` | `/flow:workflow` |
| `flow.triggers.enabled` | `true` | `/flow:trigger`, `/flow:watch`, `/flow:run`, `/flow:status` |
| `flow.triggers.allowedTypes` | `["manual","hook","loop_prompt"]` | `/flow:trigger`, `trigger-policy` skill |
| `flow.triggers.maxActiveTriggers` | `5` | `trigger-policy` skill |
| `flow.triggers.allowAutonomousMerge` | `false` | `trigger-policy` skill step 2 (`bin/flow-trigger-tier3-check.sh`), from the user settings only: `true` accepts a trigger that does not forbid merge or release; the tier hook still asks |
| `flow.triggers.allowTriggerCreationFromTriggeredRun` | `false` | `trigger-policy` skill (step 3, `bin/flow-trigger-recursion-check.sh`) |
| `flow.triggers.defaultConcurrency` | `skip_if_running` | `/flow:run trigger`, `/flow:trigger run` (`bin/flow-trigger-concurrency.sh`), `trigger-policy` skill (step 6) |
| `flow.factory.enabled` | `false` | `bin/_flow_factory.py` (the engine, run by `bin/flow-factory.sh`): unless `true`, `next` and the person subcommands that act on a job (answer, approve-spec, confirm, feedback, rework, retry, reject, cancel) refuse with `FACTORY_REFUSED=disabled`; `status`, `rebuild`, `probe` and `context --mode` always work. `bin/_flow_factory_run.py`: `run` (and `runner start`) applies the same refusal after its argument and launch-context checks and runner.lock, before each pass; `runner print-launchd` and `print-cron` do not read it. Every `flow.factory.*` key except `flow.factory.bootstrap.*`, `flow.factory.gate.*` and `flow.factory.protectedPaths` is read from the user settings or this plugin's defaults only (`cascade-resolve.sh --no-repo-settings`), so a repository's own settings cannot set it. Those three are the exceptions: each is read from the repository's `.claude/settings.flow.json` at the job's base ref and from the user settings, never from the local settings file or the job's branch |
| `flow.factory.label` | `flow:factory` | `bin/_flow_factory_next.py` and `bin/_flow_factory_issue.py`: the label that makes an open issue a factory job. The issue module takes vouch_at from the latest event that added it, and reads a trusted removal of it after vouch_at as a cancel |
| `flow.factory.concurrency` | `1` | `bin/_flow_factory_next.py`: jobs holding a worker slot at once, 1 to 4; a value above 4 reads as 4, and one below 1 as `1` |
| `flow.factory.maxOpenJobs` | `5` | `bin/_flow_factory_next.py`: open jobs at once |
| `flow.factory.leaseSeconds` | `180` | `bin/_flow_factory_next.py`: a lease with no heartbeat for this long has expired. `bin/_flow_factory_questions.py`: a worker's `await` counts only leases whose heartbeat is younger than this. `bin/_flow_factory_executor.py`: `wait` returns when a lease that had a heartbeat younger than this stops having one. `bin/_flow_factory.py`: in the scratch factory of `probe --step scratch`, a claimed worker run whose launcher has written no lease after this long has failed to start |
| `flow.factory.heartbeatSeconds` | `60` | `bin/_flow_factory_launch.py`: how often a launcher renews its lease. `bin/_flow_factory_next.py`: the grace time; when a lease has gone `leaseSeconds` without a heartbeat but its launcher is still running, `next` waits this long once more before it revokes the lease and stops the run |
| `flow.factory.nextBudgetSeconds` | `60` | `bin/_flow_factory_next.py`: the time one `next` pass may take |
| `flow.factory.syncIntervalSeconds` | `60` | `bin/_flow_factory_next.py`: the least time between two GitHub syncs; `0` syncs every pass. `bin/_flow_factory_staleness.py`: also the least time between two re-runs of the environment check. `bin/_flow_factory_executor.py`: while a sync is due, `wait` makes the sync's GitHub reads at most once per this many seconds, without writing anything; it also makes them once at its start, so each `wait` call makes one more set of GitHub reads. When no sync is due yet, that start read only takes each job's baseline (wakes nothing, does not count toward this interval). The baseline is the job's `sync_seen` where `next` rewrites it, so a change made after the last `next` and before `wait` started wakes `wait` at the first due read; elsewhere it is the start read's own fingerprint |
| `flow.factory.maxRounds` | `3` | `bin/_flow_factory_table.py`: review rounds before a job parks (`round_limit = round + maxRounds`) |
| `flow.factory.worktreeRoot` | not set | `bin/_flow_factory_jobs.py`: the folder that holds every repository's worker area, an absolute path. When not set, the engine uses `$XDG_STATE_HOME/flow-factory` when `XDG_STATE_HOME` is an absolute path, else `~/.local/state/flow-factory`. A root that is not absolute, or whose real path is under `~/.claude`, `$CLAUDE_CONFIG_DIR` or the main checkout, is refused (`worker_area_refused`). Each repository's area is `<root>/<owner>_<repo>-<hash of the main checkout's path>`, or `local_<folder name>-<hash>` when the origin is not on GitHub. The area is recorded in the probe record the first time; a later, different area is refused (`worker_area_changed`) until `flow-factory.sh probe --environment --reset-worker-area` is run in a terminal |
| `flow.factory.ports.base` | `5100` | `bin/_flow_factory_jobs.py`: the first port of worker slot 0; slot `s` gets `base + step * s` and the two ports after it, as `PORT` and `FLOW_FACTORY_PORT_BASE` in the worker's environment, with `FLOW_FACTORY_SLOT` and `COMPOSE_PROJECT_NAME` (`<repo>-issue-<N>`). A value outside 1024 to 65535 reads as the default, and so does a base that puts slot 3's last port above 65535 with the default step |
| `flow.factory.ports.step` | `10` | `bin/_flow_factory_jobs.py`: the distance between two slots' first ports, at least `3`. A smaller value, or one that puts slot 3's last port above 65535, reads as the default |
| `flow.factory.presenceTimeoutSeconds` | `300` | `bin/_flow_factory_executor.py`: how long after the interactive session's last heartbeat (`<factory>/executors/interactive.json`, written by each `next --executor interactive`) the session still counts as present. At least `1`; any other value reads as the default |
| `flow.factory.askHoldSeconds` | `1800` | `bin/_flow_factory_jobs.py`: how long a worker may hold its run open waiting for an answer before it parks, counted from when the engine marked the question held; while the question is held the launcher (`bin/_flow_factory_launch.py`) adds the time held, up to this value, to the stage timeout. At least `1`; any other value reads as the default |
| `flow.factory.askHoldPolls` | `18` | `bin/_flow_factory_jobs.py`: how many times a waiting worker may ask for the answer; the poll that reaches this number parks. It also sets the hold reserve: while the P14 probe passed, each worker run keeps this many polls' worth of P14's per-poll cost out of its share of the stage budget, and a stage whose share has no room for the turn allowance plus that reserve does not launch. At least `1`; any other value reads as the default |
| `flow.factory.intake.maxRounds` | `3` | `bin/_flow_factory_table.py`: the needs-info rounds a job may take in intake. Once the job's intake round reaches it, an answer, a trusted issue edit or a retry in needs_info parks the job in needs_human (reason `needs_info_exhausted`) instead of returning it to intake. At least `1`; any other value counts as `3` |
| `flow.factory.spec.maxRounds` | `3` | `bin/_flow_factory_table.py`: the spec rounds a job may take. Once the job's spec round reaches it, a person's answer to a spec waiting in needs_spec_approval parks the job in needs_human (reason `spec_rounds_exhausted`) instead of sending it back to the spec stage with the change request. At least `1`; any other value counts as `3` |
| `flow.factory.specApproval` | `high` | `bin/_flow_factory_next.py` and `bin/_flow_factory_launch.py`: which specs wait in needs_spec_approval for a person's approval before the build, and which later spec changes need a new approval (`next` decides; the launcher's checks use the same rule). `high`: a spec whose effective risk is high, that is, the intake judge said high, or the risk check after the spec stage printed `RISK=high` or `RISK=unknown`. `all`: every spec. Any other value counts as `high` |
| `flow.factory.resolve.nonTrivial` | `park` | not read yet by the engine's own code; `commands/resolve.md` reads it in its `RESOLVE_FACTORY_ASK` block (from the user settings and the plugin default only): in a factory worker, how the question about a conflict that is not trivial is stored. `park`: `Blocking: yes`, so the worker waits for an answer or the job parks for a person. `soft`: a semantic or structural conflict's question is stored `Blocking: soft` and answered at once with the recommended resolution, and the worker goes on; a delete-modify or competing conflict's question stays `Blocking: yes`. Any other value counts as `park` |
| `flow.factory.labels.inProgress` | `flow:in-progress` | `bin/_flow_factory_issue.py`: an issue carrying this label gets no new job unless it already has a local job. `bin/_flow_factory_next.py`: when a job's prepare stage succeeds, the engine adds this label together with its own assignment, as one `gh issue edit` that counts under both `issueAssign` and `issueUpdate`. `bin/_flow_factory_tiers.py`: a sent label write that names this label counts as the confirmation of the in-progress label |
| `flow.factory.labels.needsInfo` | `flow:needs-info` | `bin/_flow_factory_next.py`: the label `next` adds to the issue when its job enters needs_info to wait for answers. When the job leaves needs_info or needs_human, `next` removes each label it added on entering either, by the names it recorded then. Both writes are notices under `tiers.issueUpdate` |
| `flow.factory.labels.needsHuman` | `flow:needs-human` | `bin/_flow_factory_next.py`: the label `next` adds to the issue, with the needs-human notice, when its job enters needs_human. When the job leaves needs_info or needs_human, `next` removes each label it added on entering either, by the names it recorded then. Both writes are notices under `tiers.issueUpdate` |
| `flow.factory.labels.specReview` | `flow:spec-review` | not read yet: the label that will mark a job whose spec waits for a person's approval; the spec-approval stage that sets it comes in a later release |
| `flow.factory.labels.ready` | `flow:ready` | not read yet: the label that will be added with `gh pr ready` when a job's pull request is ready for a person, and removed with `gh pr ready --undo` when the job leaves the ready stage; that stage comes in a later release |
| `flow.factory.labels.priorityHigh` | `flow:priority-high` | `bin/_flow_factory_next.py`: a label the engine reads and never adds. Each pass visits the jobs whose issue carries it first, then the rest, each group by issue number |
| `flow.factory.trustedPermission` | `write` | `bin/_flow_factory_issue.py` (`Permissions`), whose trust test the issue facts use, and `bin/_flow_factory_commands.py`, whose comment commands use it: the least repository role (`write`, `maintain` or `admin`) whose removal of the queue label, issue edits, replies, close and `/flow-factory` comment commands the engine trusts. Adding the queue label (the vouch) needs only triage or higher. `triage` and `read` are refused by the schema, and the engine applies the higher of `write` and this value, so a lower value never lowers the bar. A triage role may still send `/flow-factory retry` |
| `flow.factory.trustedBots` | `[]` | `bin/_flow_factory_issue.py` (`Permissions`), whose trust test the issue facts use, and `bin/_flow_factory_commands.py`, whose comment commands use it: bot logins whose repository role is checked like a person's. Every other bot (a login ending in `[bot]`, or an account of type Bot) is untrusted whatever its role |
| `flow.factory.judges.intakeModel` | not set | `bin/_flow_factory_launch.py`: the model the intake judge runs, read from the user settings only and passed as `--model` to `flow-judge.sh --judge intake`, which accepts an alias or a full model id there. When it is not set, the model the platform probe recorded; never `flow.factory.worker.model`. With neither, the launcher refuses the launch with `model_unknown` and names this key and `flow-factory.sh probe --platform` |
| `flow.factory.worker.model` | not set | `bin/_flow_factory_launch.py`: the model every worker runs; when not set, the model the platform probe recorded. `bin/_flow_factory_staleness.py`: when set and different from the model the platform probe recorded, workers pause until the probe is run again with this model |
| `flow.factory.worker.mcpConfig` | not set | `bin/_flow_factory_jobs.py` and `bin/_flow_factory_launch.py`: JSON text passed to each worker as its MCP configuration. The platform probe checks no MCP server, so while it is set every worker launch is refused (`worker_mcp_unchecked`) and `next` pauses the job with a line naming this key |
| `flow.factory.worker.extraEnv` | `[]` | `bin/_flow_factory_launch.py`: names of further environment variables passed to each worker. `bin/_flow_factory_prepare.py` passes the same names to the bootstrap commands. `bin/_flow_factory_questions.py`: when it does not name `FLOW_USER_SETTINGS`, the engine finds a worker's question store without that variable, as the worker does. `bin/_flow_factory.py`: the runner's plist and cron line (`runner print-launchd`, `print-cron`) set each of these names the printing process has a value for |
| `flow.factory.worker.ghTokenKeychainService` | not set | `bin/_flow_factory.py`, `bin/_flow_factory_jobs.py` and `bin/_flow_factory_launch.py`: the service name of the macOS Keychain item holding the workers' read-only GitHub token, read from the user settings only. `probe --environment` reads that item for P3's token check, which sends three writes built to be refused to the `--sandbox` repository, or without `--sandbox` to the main checkout's origin, and records the first 16 hex digits of the token's sha256, never the token. Each worker launch reads the item again, refuses a token whose prefix is not the one P3 checked (`worker_token_unchecked`), and writes it into the job's own gh config folder (`GH_CONFIG_DIR`), which is removed when the worker exits. While it is not set, or the item is empty, no worker launches (`worker_token_missing`); workers never get the person's own GitHub token |
| `flow.factory.worker.allowedHosts` | `[]` | `bin/_flow_factory_jobs.py` and `bin/_flow_factory_launch.py`: host names the worker sandbox can reach besides `api.github.com` and `github.com`, such as a package registry, read from the user settings only. Each must be a DNS host name with at least one dot; `localhost`, IP addresses and wildcards are refused, and an entry that is not a host name stops every worker launch (`sandbox_unchecked allowed_host=<entry>`) rather than being dropped |
| `flow.factory.worker.stages.<stage>.maxBudgetUsd` | spec `5`, build `20`, open_pr `5`, review `10`, rework `10`, resolve `5` | `bin/_flow_factory_next.py`, `bin/_flow_factory_launch.py`, `bin/_flow_factory_person.py` and `bin/_flow_factory_jobs.py`: the stage's budget for all its runs; each run's `--max-budget-usd` is the smaller of a third of it (rounded down to the cent) and what is left, less the overshoot allowance (twice the job's dearest turn, at least $0.50); no run starts when that is $0 or less. `next` pauses the job before it writes a launch, the launcher refuses a launch when the budget is not set, and `status` prints the same pause line |
| `flow.factory.worker.stages.<stage>.timeoutSeconds` | `1800`, build `3600` | `bin/_flow_factory_next.py`: how long one run of the stage may take, written into the run's directive, from which `bin/_flow_factory_launch.py` reads it. For intake, `bin/_flow_factory_launch.py` reads the key itself and passes it to `flow-judge.sh --judge intake` as `--timeout-seconds`, without the 5-600 s limit of the goal and verdict judges. `bin/_flow_factory.py`: the build stage's value is written into the directive of the scratch factory's one worker run (`probe --step scratch`) |
| `flow.factory.worker.stages.<stage>.allowedTools` | spec `Bash`, `Read`, `Write`, `Glob`, `Grep`, `Skill`; every other stage `Bash`, `Read`, `Write`, `Edit`, `Glob`, `Grep`, `Agent`, `Task`, `Skill`, `TaskCreate`, `TaskUpdate`, `TaskList`, `TaskGet` | `bin/_flow_factory_next.py`: the worker's `--allowedTools` in that stage, written into the run's directive, from which `bin/_flow_factory_launch.py` reads it. The intake stage has no such key: its judge runs with no tools |
| `flow.factory.bootstrap.commands` | not set | `bin/_flow_factory_tiers.py` (`bootstrap_settings`), which `bin/_flow_factory_prepare.py` calls when it prepares a job: commands run in the job clone, in order, each with a timeout, under the worker sandbox with network to `api.github.com`, `github.com` and `worker.allowedHosts` only, with no GitHub token or SSH agent, the job slot's `PORT`, and package caches in the job's state folder. A command that fails, or that needs a host off the list, fails the prepare (`bootstrap_failed`, naming the host or the refused write) and the job waits for a person. Read from the repository's `.claude/settings.flow.json` at the job's base ref and from the user settings, never from the local settings file or the job clone; the project's entries come first, then the user's, without duplicates (as for the two keys below) |
| `flow.factory.bootstrap.copy` | not set | `bin/_flow_factory_tiers.py` and `bin/_flow_factory_prepare.py`: files copied from the main checkout into the job clone after the commands. An entry that is a symbolic link, a path outside the repository, a config-loading path, a path in the plugin's default protected set or a file the clone's git does not ignore (a tracked file included) is refused (`copy_refused`) before any command runs, and the job waits for a person. Only the plugin's default protected set is checked here, not the `protectedPaths` lists or the scripts the gate and bootstrap commands name; the protected check before every launch, at the gate and before every push covers those |
| `flow.factory.bootstrap.rerunOn` | not set | `bin/_flow_factory_tiers.py` and `bin/_flow_factory_prepare.py`: globs of paths in a job clone. Once the engine merges the base branch into a job's branch (a later release), a merge that changes a matching file makes it run the bootstrap commands again |
| `flow.factory.gate.commands` | not set | `bin/_flow_factory_tiers.py` (`gate_settings`): the commands the gate runs in the job clone, in order, under the worker sandbox (no GitHub token or SSH agent, the job slot's `PORT`), stopping at the first that fails. Read from the repository's `.claude/settings.flow.json` at the base commit (`refs/remotes/origin/<base>` in the main checkout) and from the user settings, never from the local settings file, the job clone or the job's branch, so a branch cannot change the commands that check it. The project's entries come first, then the user's, without duplicates. With no commands the gate records `gate_commands_missing` and the job waits for a person. When either file cannot be read (a value of the wrong type, a file that is not JSON or not a regular file at the base commit, or a `~/.claude/settings.flow.json` that is there but is not a regular file while `FLOW_USER_SETTINGS` is not set) the list is empty and the engine does not launch, gate or push the job until the file is fixed |
| `flow.factory.gate.timeoutSeconds` | not set | `bin/_flow_factory_tiers.py` (`gate_settings`): how long each gate command may run, in seconds, 1 to 86,400; the larger of the project's and the user's value, read as `flow.factory.gate.commands` is. A command stopped at this limit counts as a failed command. When neither file sets it, a gate command has no limit of its own, and only the gate's run limit (two hours, or the number of commands times this value plus ten minutes when it is set) stops it |
| `flow.factory.protectedPaths` | `[]` | `bin/_flow_factory_tiers.py` (`gate_settings`): globs of repository paths (in the dialect of Python's `glob.translate`, so `**` matches across folders) that a job's branch may not add, change, rename or delete, added to the plugin's own protected list. The project's list and the user's are joined, read as `flow.factory.gate.commands` is. An entry in either file makes the settings unreadable, and the job waits until it is fixed, when it holds a character that cannot go into a worker's `Edit(...)` deny rule (a comma, white space, a parenthesis, or a leading `-`), or has a shape that never matches a repository path (empty, starting with `/` or `./`, ending with `/`, or holding a `.` or `..` path segment): write `secret/**`, not `secret/` or `/secret/**` |
| `flow.factory.authPaths` | `[]` | `bin/_flow_factory_tiers.py` (`gate_settings`): globs of repository paths, in `flow.factory.protectedPaths`' dialect, that count as auth code when the factory routes a review; a change to one is an `auth` category hit, which runs the security reviewer twice on `review.routing.strongest`. The project's list, then the user's, a later repeat dropped, read as `flow.factory.gate.commands` is (never the local settings file or the job branch). An entry `flow.factory.protectedPaths` would refuse makes the gate settings unreadable in the same way. Without any entry, a path is already an `auth` hit when a word of one of its segments is auth code: each segment is split at every run of characters that are not letters or digits (`.`, `_`, `-`, and the `(`, `)`, `@`, `[`, `]`, `{`, `}` and `~` of route-group, parallel-route and dynamic folder names), between a lower-case and an upper-case letter, and where letters and digits meet, then case-folded; it is split a second time the same way and also before the last capital of a run of capitals followed by a lower-case letter, and a word of either split counts when it is one of `auth`, `authn`, `authz`, `login`, `logout`, `session`, `sessions`, `oauth`, `sso`, `saml`, `oidc`, `jwt`, `jwts`, `password`, `passwords`, `credential`, `credentials`, `permission`, `permissions`, `acl`, `acls`, `rbac`, `token`, `tokens`, `secret` and `secrets`, or starts with `auth`, `oauth`, `passw`, `credential`, `permission`, `login`, `logout` or `session` and is not `author`, `authors`, `authored`, `authoring` or `authorship`. So `src/authentication/`, `AuthService.ts`, `HTTPAuth.ts`, `lib/OAuth2/`, `app/(auth)/`, `routes/[auth]/` and `ACLs.ts` are hits, and `docs/author.md` and `tokenizer/` are not |
| `replyStyle.enabled`, `constructions`, `extraPatterns` | `false`, not set, not set | `hooks/scripts/reply-style-check.sh` |

## Quality Gates

Flow enforces twelve quality gates across the workflow lifecycle. Gates are structural -- they block progression until satisfied.

### 1. Spec Validation Gate (EXPLORE phase)

Validates that every acceptance criterion has a concrete, automated verification command before the workflow transitions to PLAN. Rejects vague criteria (e.g., "works correctly") and requires specification of non-goals, failure modes, and interface contracts.

**Blocks:** EXPLORE -> PLAN transition
**Override:** None for an issue with acceptance criteria: fix the spec. An issue with no acceptance criteria may proceed without a spec when `specFirst.requireAcceptanceCriteria` is `false`, or when the issue carries a label listed in `specFirst.allowSpecFreeLabels` (default `documentation`, `chore`) and the user chooses the spec-free option, which is logged to the decision journal.

### 2. Stranger Test Gate (end of PLAN)

Ensures the plan is executable by someone with zero prior context. Every task must have explicit inputs, expected outputs, and verification steps. Implicit assumptions, undefined references, and "you know what I mean" instructions fail the gate.

**Blocks:** PLAN -> CODE transition
**Override:** None. Rewrite until zero-context executable.

### 3. Per-Task Verification Gate (CODE phase)

Tests must pass and evidence must be captured before `TaskUpdate(completed)` is accepted. When `tddMode: "enforce"`, tests must exist before the implementation is written.

**Blocks:** Individual task completion
**Override:** Set `testing.tddMode: "suggest"` and `testing.tddModeOptOut: true`

### 4. Runtime Verification Whitelist (VERIFY phase)

Runtime verification (dev server startup, API smoke tests, E2E tests, browser checks) is mandatory for every change. The only permitted skips are three enumerated categories: `markdown-only`, `config-only`, and `dependency-bump-only`. Any skip outside this whitelist requires a Proactive-Autonomy escalation. Diagnostics from LSP servers are treated as quality signals (errors -> P1, warnings -> P2) when `lsp.diagnosticsAsQuality` is true.

**Blocks:** VERIFY phase completion
**Configuration:** `lsp.diagnosticsAsQuality`. Skip categories are enumerated in `runtime-verification/SKILL.md` (not user-configurable).

### 5. Evidence Completeness (VERIFY phase)

Every criterion's evidence bundle must include a non-blank `### Does NOT promise` subsection (the criterion's non-goals; `none` counts as present) and five completeness subsections: "What was NOT tested," "Known limitations," "Negative/adversarial cases," "Test inputs and expected values" (with the source of each expected value), and "Risk map coverage." The verdict-judge FAILs any criterion whose evidence is missing these subsections, whose expected values are self-referential (copied from the implementation), or whose risk-map rows have no discriminating test. A `ui` criterion must additionally carry `### Visual analysis` (one `Viewport:` / `Screenshot:` / `Result:` / `Observed:` block per configured viewport copied from the visual-verification result). When the criterion describes an action a user performs, it must also carry the `Step:` blocks of the driven flow, or a `Flows: none — {reason}` line saying why no flow ran. The verdict-judge has no file tools and judges the `Observed:` sentences, never the image.

**Blocks:** PASS verdict on the affected criterion (judge-side, not pre-submission)
**Override:** None. Add the missing subsections.

### 6. Missing-Criterion Scan (verdict-judge)

Step 1 of verdict evaluation checks that every acceptance criterion from the issue has a corresponding evidence entry. Criteria without evidence are flagged as `FAIL` before any evaluation begins, and any `FAIL` sends `/flow:start` into its fix loop.

**Blocks:** Verdict evaluation
**Override:** None for a missing criterion. `verdict.requireAllPass` decides how a `NEEDS-HUMAN-REVIEW` verdict is handled: `true` (default) treats it as `FAIL`; `false` shows the verdict table and asks the user to approve or reject.

### 7. Holdout Validation (VERIFY + review + address phases)

Cross-references agent self-review claims against actual file state. Runs inline during verification, code review, and feedback resolution. Detects claims that are not grounded in the codebase (e.g., "all edge cases handled" when error paths are uncovered).

**Blocks:** Self-review acceptance
**Override:** None. Fix the claims or fix the code.

### 8. Finding-Ledger Merge Gate (merge)

Reads the `FLOW_REVIEW_CYCLE` and `FLOW_RESOLUTION_CYCLE` markers from the pull request's review bodies and comments. Blocks merge when the markers contain unresolved or escalated items. An item that is not fixed carries the status "ESCALATED": deferral without a structured escalation is not permitted.

**Blocks:** `gh pr merge` / `/flow:merge`
**Override:** Resolve all findings or complete Proactive Autonomy escalation for each.

**Marker trust filter:** Both `/flow:merge` and `/flow:status` filter markers by GitHub `author_association` before honoring them — see the Trust Boundary section of [`finding-ledger-parser.md`](finding-ledger-parser.md) for the threat model.

| Setting | Default | Notes |
|---------|---------|-------|
| `merge.markerTrust.allowedAssociations` | `["OWNER","MEMBER","COLLABORATOR"]` | Read from the standard cascade (see "Settings Cascade" below). Used by `commands/merge.md` and `commands/status.md` to filter forgeable `FLOW_REVIEW_CYCLE` / `FLOW_RESOLUTION_CYCLE` markers by GitHub `author_association`, and by the factory engine, which runs `commands/merge.md`'s own trust block from its own install in the main checkout, so it counts the same markers. |

### 9. Task-Completion Quality Ledger (every session)

`hooks/scripts/verify-task-completion.sh` (TaskCompleted) refuses to mark a task complete while the working tree changed in this session after the last PASSING quality-command run. The per-session ledger under `<state dir>/sessions/<session_id>/quality-ledger.jsonl` (the per-user state directory: `~/.claude/flow-state`, or a `FLOW_STATE_DIR` you set; see [README: Per-user locations](../README.md#per-user-locations)) is written by `log-file-changes.sh` (PostToolUse `Edit|Write|NotebookEdit`) and `record-quality-run.sh` (PostToolUse **and** PostToolUseFailure `Bash`: test/lint/typecheck/build commands matched at command position only, with their exit code, a `masked` flag for `|| true`, a `failed` flag for the failure event, and a sha256 digest of the git working tree). A run passes only when it exited 0, unmasked, and did not fail, and System One did not find that no test ran or every test was skipped (the `quality.tests-ran` decision point, off by default; see [System One](system-one.md#qualitytests-ran)). The digest is a git tree id of the working tree contents (HEAD excluded), recomputed by the gate, so edits made through Bash (`sed -i`, heredocs, `git apply`) and checkouts after the last passing run block too, while committing the edits that run already tested does not. Journal, `.flow/`, and `.screenshots/` writes never dirty the gate (they are excluded from the digest as well). `session-end-state.sh` prunes session ledgers idle for 14 days once per day. This is the one gate that runs with or without a FlowGoal.

**Blocks:** `TaskUpdate(completed)` (exit 2, the changed paths named on stderr)
**Configuration:** `testing.taskCompletionGate` = `block` (default) / `warn` / `off`; `testing.qualityCommandPatterns` adds project-specific ERE patterns. In a factory worker session (any of `FLOW_FACTORY_JOB`, `FLOW_FACTORY_DIRECTIVE` or `FLOW_FACTORY_IO` set and not empty), `block` acts as `warn`; `off` stays off.

### 10. Issue-Create Ask Gate (active FlowGoal)

`hooks/scripts/ask-issue-create.sh` (PreToolUse, Bash) turns `gh issue create` into a permission prompt while a FlowGoal is active, naming the goal and the operator rule (findings are fixed in this PR, not filed as follow-ups). Approve for a genuine product decision or work outside the goal's scope; deny and fix it here otherwise.

**Blocks:** nothing on its own; it asks. Never fires when `minimalScope: true` or when no goal is active.
**Override:** `minimalScope: true`.

### 11. Unchecked-Merge Gate (every session)

`hooks/scripts/block-unchecked-merge.sh` (PreToolUse, Bash) refuses a merge while any of its checks is queued, running or failed, and refuses `--auto` on a base branch that requires no checks, because auto-merge then merges at once. It applies to merges typed into Bash, not only to `/flow:merge`.

A pull request with no checks is merged when the base branch requires none. To know that, it asks GitHub for the base branch's protection and rulesets. A 404, or the 403 GitHub gives a private repository on the free plan ("Upgrade to GitHub Pro or make this repository public"), means nothing is required. When neither answer is definite, the refusal lists each lookup's HTTP status, GitHub's message and the kind of failure (permission, network or rate limit, other), and says whether a retry can change it. Every refusal ends with a `Next:` line: a command the agent can run, or the exact command the user must type, such as `! gh pr merge 58 --repo owner/name --squash` (`!` runs it without hooks).

It reads the command as text, so it checks a merge in one shape only: `gh pr merge <number> --repo owner/name --squash|--merge|--rebase`, with gh as the first word, long options, and literal values. `--repo` is required because it outranks `GH_REPO`, `GH_HOST`, the working directory and `gh repo set-default`, none of which the hook can see. Any other merge is refused with the shape to use, and a variable or substitution in the pull request or repository is named. A merge inside a command whose quotes do not balance is refused, because where it ends cannot be read. `gh api` is refused on a merge endpoint or merge mutation written out.

It judges only a merge it can read. A gh word or subcommand held in a variable (`$GH pr merge 7`, `gh pr $A 7`), a whole command held in one, eval of one, a gh api endpoint or GraphQL query it cannot read, and the script of a Python, Perl, Ruby or JavaScript interpreter are not read as a merge; the tier gate does not ask about them either, and the gh wrapper refuses a merge nobody approved when it runs. It is not a defence against deliberate evasion (an alias, a gh extension, curl to the REST API). Required status checks on the base branch are.

**Blocks:** `gh pr merge` in Bash, `gh api` merge calls
**Override:** None in settings. Merge a pull request whose checks have finished, in the shape above.

### 12. Tier Gate (every session)

`hooks/scripts/tier-gate.sh` (PreToolUse, Bash) applies the tier settings to every Bash command, whether a flow command or the agent wrote it. Tier 2 actions push, PR creation, issue creation, issue assignment and writes to an existing issue or pull request follow `tiers.push`, `tiers.prCreate`, `tiers.issueCreate`, `tiers.issueAssign`, `tiers.issueUpdate` (default journal: run and write one breadcrumb to the git-ignored auto-log trail; autonomous runs; confirm asks). Merge, release and pushing or deleting a tag are always confirm. `hooks/scripts/tier-session-start.sh` (SessionStart) puts flow's `git` and `gh` wrappers (`hooks/shims/`) first on PATH, and each wrapper refuses a `confirm` action that `tier-gate.sh` did not ask about in the same Bash call. The hook asks only about actions it can read in the command text; text it cannot read (a command held in a variable, eval of one, a shell reading a pipe, a Python, Perl, Ruby or JavaScript script) gets no prompt, and a merge or release in it is refused by the wrappers when it runs. `/flow:setup` can also add Claude Code ask rules for merges, releases and tag pushes, which work without flow, and GitHub rulesets, which stop a merge or release that reaches GitHub. The actions each tier covers are in [Actions](#actions) above; how the hook and the wrappers read a command, and what neither covers, is in [`three-tier-safety.md`](three-tier-safety.md). In a repository where the flow factory runs, the hook also applies the factory's own rules to commands that name `flow-factory.sh`: it asks before a person subcommand in the default permission mode, denies one in any other mode, and in a worker session denies every command naming the factory's scripts except `context --mode` and `await`; [`three-tier-safety.md`](three-tier-safety.md#the-flow-factorys-own-checks) has the details.

**Blocks:** nothing on its own; it asks (a refusal in `claude -p`) before a merge, a release, a tag push and any action set to `confirm`.
**Override:** `tiers.push`, `tiers.prCreate`, `tiers.issueCreate`, `tiers.issueAssign`, `tiers.issueUpdate`. `tiers.merge` and `tiers.release` cannot go below `confirm`.

### Stop hook posture (FlowGoal evidence)

`hooks/scripts/flow-goal-stop.sh` ships in `warn` mode and says so: the reason starts with `FLOW_GOAL_INCOMPLETE — stop ALLOWED (stopHookEnforcement=warn)` and is echoed to stderr. `block` is opt-in (`flow.goals.stopHookEnforcement: block`). In block mode, verification commands execute only for goals recorded in the user-local trust ledger (`bin/flow-goal-trust.sh`, written automatically when flow creates the goal) or when `flow.goals.executeVerificationCommands` is true; consecutive blocks are capped by `flow.goals.failAfterStuckTurns`. See [`stop-hook-goal-enforcement.md`](stop-hook-goal-enforcement.md).

### Settings Cascade

Flow follows the standard Claude Code settings precedence (highest first):

1. `.claude/settings.flow.local.json` — project-local; gitignored. Personal pins for this project that should not be shared with the team.
2. `.claude/settings.flow.json` — project-shared; committed. Team-wide defaults.
3. the user settings file (`~/.claude/settings.flow.json`, or `FLOW_USER_SETTINGS`; see the README's Per-user locations) — user-global; cross-project defaults across all repositories.
4. `${CLAUDE_PLUGIN_ROOT}/settings.json` — plugin default; bundled with the plugin.

**First non-empty value wins.** A user setting `agentTeams: true` in `.claude/settings.flow.local.json` overrides the same key in `.claude/settings.flow.json`, which overrides the user settings file, which overrides the plugin default.

Most settings follow this order. A few are read only from the user settings file and the plugin default, because a repository must not choose them: the System One provider settings and whether a System One site is `on`, `review.groundingCritic` during a review, the `review.routing` models of a factory review, and `learning.proposalDir` and `learning.transcriptDir` (where `/flow:learn` writes proposals and which transcripts it reads). For the rest, the threat model relies on Claude Code's standard review surface: changes to `.claude/settings.flow.json` appear in the PR diff like any other repo file, and reviewers can spot a permissive `merge.markerTrust.allowedAssociations` or a flipped `agentTeams: true` in normal review.

#### Persistent personal opt-in

To enable a setting just for yourself (not committed to the team's project file), write it to either:

- `.claude/settings.flow.local.json` — applies only to this repository, gitignored
- `~/.claude/settings.flow.json` (or `FLOW_USER_SETTINGS`) — applies across all your projects

Example: enabling Path A paired-reviewer mode for yourself in this project only:

```json
// .claude/settings.flow.local.json (gitignored)
{
  "agentTeams": true
}
```

(Note: `agentTeams: true` also requires `CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS` set in your shell environment — the env var is the user-side opt-in for the experimental feature.)

**Path A review model (`agentTeamModel`).** Path A dispatches ~20 review agents (paired skeptic/verifier × 5 facets + a challenge round), all of which would otherwise inherit the session model. To avoid running an Opus session's rate across that fan-out, the model is configurable via the top-level `agentTeamModel` key (enum `haiku|sonnet|opus|fable|inherit`, default `sonnet`), resolved through this same cascade. An invalid value is rejected with a WARN and falls back to `sonnet`. Use `inherit` to run Path A agents on the session model. This is scoped to Path A only — Path B (single-session) agents always inherit the session model.

```json
// .claude/settings.flow.local.json (gitignored) — pin a higher model for a hard review
{
  "agentTeams": true,
  "agentTeamModel": "opus"
}
```

#### Team-wide opt-in

To enable a setting for the whole team via the committed project-shared file:

```json
// .claude/settings.flow.json (committed)
{
  "agentTeams": true,
  "merge": {
    "markerTrust": {
      "allowedAssociations": ["OWNER", "MEMBER", "COLLABORATOR", "CONTRIBUTOR"]
    }
  }
}
```

Reviewers will see the change in the PR diff. Anyone can override with their own `.claude/settings.flow.local.json` or `$HOME` setting if they don't want the team-wide value.

## Gate Summary

| # | Gate | Phase | Blocks |
|---|------|-------|--------|
| 1 | Spec Validation | EXPLORE | PLAN transition |
| 2 | Stranger Test | PLAN | CODE transition |
| 3 | Per-Task Verification | CODE | Task completion |
| 4 | Runtime Verification | VERIFY | Phase completion |
| 5 | Evidence Completeness | VERIFY | PASS verdict (judge-side) |
| 6 | Missing-Criterion Scan | Verdict | Verdict evaluation |
| 7 | Holdout Validation | VERIFY/review/address | Self-review acceptance |
| 8 | Finding-Ledger Merge | Merge | PR merge |
| 9 | Task-Completion Quality Ledger | Every session | Task completion |
| 10 | Issue-Create Ask Gate | Active goal | Asks before `gh issue create` |
| 11 | Unchecked-Merge Gate | Every session | `gh pr merge` with unfinished checks, or in another shape |
| 12 | Tier Gate | Every session | Asks before merge, release, tag push and any action set to `confirm` |

## Hook Override

Hook scripts always run. These settings change what a hook does: `tiers.*` (`tier-gate.sh` and the `git`/`gh` wrappers), `testing.taskCompletionGate` (`verify-task-completion.sh`), `testing.qualityCommandPatterns` (`record-quality-run.sh`), `minimalScope` (`ask-issue-create.sh`), `flow.goals.stopHookEnforcement`, `flow.goals.failAfterStuckTurns` and `flow.goals.executeVerificationCommands` (the Stop hook scripts), `flow.runtime.enabled` and `flow.runtime.runRetentionDays` (`session-end-state.sh`), `learning.enabled`, `learning.sources` and `learning.transcriptDir` (`session-end-learn.sh`), `replyStyle.*` (`reply-style-check.sh`), and `systemOne.uses` for the `quality.tests-ran`, `guard.planted-instructions`, `goal.judge` and `goal.warn-evidence` sites (`record-quality-run.sh`, `s1-screen-text.sh`, the Stop hook scripts). To change anything else, edit the script in `plugins/flow/hooks/scripts/`.
