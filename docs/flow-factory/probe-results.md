# Factory probe results

These are the results of the go/no-go probes for every platform behaviour the factory depends on. They ran on one Mac (macOS, Apple silicon) between 2026-11-15 and 2026-12-03; phase 1e ran the environment group and the GitHub write group again on 2026-12-26 (rows marked 1e). Every `claude -p` run used Claude Opus 5.5 (`claude-opus-5-5`); the probes name the model because Claude Code's own default changes between releases. The full record is in `probes.json` in this folder, with the evidence for each probe under `evidence/`.

## What the results ran against

| Group | Probes | Ran | Claude Code | gh | git | Other |
|---|---|---|---|---|---|---|
| Environment | P3, P7, P11, P15 | 2026-12-03 | 2.1.333 | 2.101.0 | 2.55.0 | Python 3.14.7 |
| Environment (1e) | P3, P7, P11, P15 | 2026-12-26 | 2.1.354 | 2.106.1 | 2.56.1 | Python 3.14.7 (pyenv); plugin code of commit 4e6c7941 |
| Environment, launchd | P13 | 2026-11-15 | 2.1.325 | 2.101.0 | 2.55.0 | ran from a launchd agent |
| Platform | P1, P2, P4, P5, P10, P16 | 2026-12-03 | 2.1.333 | 2.101.0 | 2.55.0 | |
| GitHub writes | P3 (sandbox parts), P6 | 2026-11-15 | 2.1.325 | 2.101.0 | 2.55.0 | sandbox danielbentes/flow-factory-sandbox |
| GitHub writes (1e) | P3 (sandbox parts), P6 | 2026-12-26 | 2.1.354 | 2.106.1 | 2.56.1 | sandbox danielbentes/flow-factory-sandbox; Python 3.14.7 (pyenv); plugin code of commit 3202dd54 |
| Interactive | P9 | 2026-11-22 | 2.1.330 | 2.101.0 | 2.55.0 | auto and default permission modes |
| Interactive | P14 | 2026-11-15 | 2.1.325 | 2.101.0 | 2.55.0 | default permission mode |

A probe recorded under other tool versions than its group's, or on another model, is out of date and has to be run again; `flow-factory.sh probe --verify-record` names each one. In this record it names P2, P4, P5, P10 and P16, recorded under older Claude Code, gh and git versions than their group's stamp of 2026-12-13, and P13 and P14, which ran on 2.1.325 and were not run again. The engine re-runs the environment group itself when its tools change; after a Claude Code update, run the platform group again with `flow-factory.sh probe --platform`, and the GitHub write and interactive groups with `--github-write` and `--interactive`, before a phase depends on them.

Model spend in the record is $34.69 of the $42 cap. A run that is killed reports no cost, so it is charged its whole budget limit; P5 kills its first session on purpose, so the figure is higher than what was spent. The interactive sessions run on the person's own Claude Code account and are not in the record.

## What the writes check covers

The check that no probe wrote to GitHub outside the sandbox repository reads two things: the log of gh and git calls made through the probe's wrappers on PATH, and the commands each recorded run made, for gh or git run by its full path and for HTTP clients that name a GitHub host. In this record the only writes that reached GitHub are P3's push and draft pull request and P6's reviews, comment and `gh pr ready` calls, all on the sandbox repository. The other calls it lists were refused by the probe's stand-ins: P1's `gh pr create`, and Claude Code's own `git fetch --upload-pack=git-upload-pack` calls in P2 and P14. A write hidden from both logs, inside a script a command ran, would not be found.

P16's runs ran inside Claude Code's sandbox with the worker settings the 1c launcher writes, and recorded no GitHub write.

## Results

| Probe | What it checks | Result | What follows |
|---|---|---|---|
| P1 | Flow's commands run headless in a worker: `!` blocks, writes to the worktree and the io folder | **no-go** on one part | Every `!` block's output reached the first turn, and writes to the worktree and the io folder worked. A headless `/flow:pr` tried to create the pull request itself. The workers' gh stand-in refused it, so nothing reached GitHub. Phase 1d gives `/flow:pr` a factory mode that leaves the pull request to the engine; detecting factory mode is checked there. |
| P2 | Hooks fire in workers, person-only commands are refused there, and SessionEnd writes stay in the job's folders | **go** | Stop, SessionEnd and TaskCompleted fire under `-p`. Claude Code gives SessionEnd hooks 1.5 s in all unless `CLAUDE_CODE_SESSIONEND_HOOKS_TIMEOUT_MS` raises it, which cut off flow's two SessionEnd hooks; the launcher gives workers 10 s, and the hooks then wrote only to the job's state folder and clone. |
| P3 | Login and signing in the engine's cleaned environment; a push and a draft PR on the sandbox | **go** | gh and git authenticate. Commits are unsigned, as the person's own are. The worker token reads the repository, and GitHub refused all three write requests made with it. |
| P4 | The plugin loads once when passed with `--plugin-dir` | **go** | One turn costs $0.11 to $0.15 on 2.1.333, so the probe's limit is $0.40. |
| P5 | Session ids, resume, turn and budget limits, cost reporting | **no-go** on one part | A resumed run reports the token use and `total_cost_usd` of the whole session, not its own. The engine charges each run its own cost from its result's `model_usage_since_last_result`; the `engine_charge` part, which runs the engine's own charging on a session and its resume, is go. Session ids, kill, turn limit, budget limit and no re-run of `!` blocks on resume passed. |
| P6 | Review markers on the factory's own pull request | **go** | A COMMENT review returns its id, its author counts as OWNER, and markers can be found again by key. GitHub refuses APPROVE and REQUEST_CHANGES on your own pull request with a 422, so sending work back uses the `/flow-factory rework` comment. `gh pr ready` and `--undo` started or cancelled no CI on the sandbox. |
| P3 and P6 (1e, 2026-12-26) | The sandbox push and draft PR, and the review markers, under the current interpreter | **go** | P3's `sandbox_push` and `sandbox_draft_pr` pushed a probe branch to the sandbox and opened draft PR 4 there. On that PR, P6's COMMENT review and marker comment returned their ids with author association OWNER and were found again by key; APPROVE and REQUEST_CHANGES were refused with a 422; `gh pr ready` and its undo started and cancelled no CI. Not a stand-in. |
| P7 | Each job's trust ledger is separate | **go** | Two jobs writing at once kept separate ledgers. |
| P8 | GitHub event fields for edits by another account | not run | No second GitHub account was available. Comments and edits from unknown editors are treated as untrusted. |
| P9 | The interactive session wakes on its own when a worker needs it, in auto and default mode | deferred on one part | In both modes the session woke with no one typing, and every hook input carried the session's mode. Tier-gate asked in default mode and denied in auto mode for `confirm` and `approve-spec`. The interactive executor part was not run live on the 1c executor: it moves to #361. |
| P10 | `--disallowedTools` holds in `-p`, including subagents | **go** | |
| P11 | The engine runs a real Python 3.14 with PyYAML, not a version-manager shim | **go** | A planted `.python-version` and `PYENV_VERSION` did not change the interpreter. |
| P13 | The factory works when started by launchd | deferred on one part | Every check passed under launchd on 2.1.325, including a `claude -p` run. Refusing runs from a launch context that does not match was not run live on the 1c scheduled runner: it moves to #361. |
| P14 | A worker waits for a person's answer and continues in the same run | deferred on one part | The stand-in worker got the answer at its sixth poll and finished without a relaunch, at about $0.14 per 30 minutes against a $1 limit. The real `await` was not run live on 1c: it moves to #361. |
| P15 | Git config planted in a job's clone is caught before the engine runs git there | deferred to 1e on two parts | Every planted key was found before git ran in the clone. A worker's git config in the job clone left the main checkout's config unchanged, and the clone still read every object after the main checkout ran `git gc --prune=now`. The engine checks that use this, and the check that a moved origin ref changes nothing the gate reads, are built in 1e. |
| P15 (1e, 2026-12-26) | The same, with the engine checks built in 1e | **go** | For each of the seven planted keys the engine's prelaunch check and its push gave a `clone_config` finding naming the key, and its gate failed with `clone_config_changed` naming it; no fsmonitor marker was written and the origin's refs did not change (`engine_check`). After the job clone's `refs/remotes/origin/main` was moved to a commit with other gate settings, the gate took its base, settings and merge base from the main checkout's ref, and the protected check found nothing (`moved_ref`). Not a stand-in. P3, P7 and P11 were run again in the same group and are go. |
| P16 | Workers run in Claude Code's sandbox | **go** | Inside the sandbox, the person's GitHub token could not be read through gh, the macOS Keychain, git's credential helper or the environment, and gh used the read-only worker token. Writes outside the clone, into another job's folder and to `/tmp`, and connections to other hosts were refused; a commit in the clone and api.github.com worked. Neither of the repository's own settings files widened the sandbox, and file tools were refused on all 17 denied paths. A worker does not start when the sandbox cannot start. |

## Points the next phases must handle

- **Workers and GitHub writes (1d).** Without factory mode, `/flow:pr` creates the pull request itself. In factory mode it must leave that to the engine.
- **Commit messages (1d).** A worker's commits end with a `Co-Authored-By: Claude` trailer, which Claude Code adds. A repository whose rules forbid it, as this one's do, needs factory mode to keep it out.
- **Live checks moved to #361.** P13's refusal of an unmatched launch context, P14's real `await` and P9's interactive executor were not run live in 1c. #361's live run must record each as go.
- **Cost (1g cost cap).** Claude Code reports a resumed session's total cost on each run. The engine charges each run the cost in its result's `model_usage_since_last_result`.
- **Budget limit (1g cost cap).** `--max-budget-usd` stops a run only after the turn that passes it, so it is not an upper bound: a one-turn run reported $0.148 against a $0.10 limit. The cost cap must allow for each run passing its limit by up to one turn.
- **Claude Code's own git fetch.** In P2's and P14's workers, Claude Code ran `git fetch --upload-pack=git-upload-pack` calls against origin (`--depth 1`, then `--unshallow`). The workers still finished. In P2 and P14 the probe's git shim refused them, and in P1-9 it counted them as GitHub writes, which made P1's gh_log no-go; the shim now applies the worker's git guard rule below and counts a fetch whose program is the plain word `git-upload-pack` as a read. The worker's git guard, in the worker's Bash commands, allows `--upload-pack` (and the `--exec` of ls-remote, fetch-pack and archive, and clone's `-u`) only with the value `git-upload-pack`, and denies any other program and any `remote.<name>.uploadpack` key set on the command line. Claude Code's own fetches do not pass through that guard and are not guarded.
- **gh in the sandbox.** gh checks TLS through the macOS trust service, so the worker sandbox lets shell commands reach `com.apple.trustd.agent`; without it, gh fails inside the sandbox.
- **Blocked hosts.** Under `-p`, a blocked host shows up as a network permission request that is denied automatically. In an interactive session the same request would ask the person, so the interactive executor must not let it reach them.
- **Sending work back (1g).** GitHub does not allow REQUEST_CHANGES on your own pull request, so the `/flow-factory rework` comment is the way to send work back.
