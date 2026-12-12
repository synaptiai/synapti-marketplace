---
name: branch-and-task-management
description: "Create feature branches with naming conventions, load full issue context and impact analysis, and decompose acceptance criteria into atomic parallel tasks with dependencies. Use when starting work on a GitHub issue. This skill MUST be consulted because starting code without context causes misaligned implementations and wasted effort."
allowed-tools: Bash, Read, Write, Edit, Grep, Glob, TaskCreate, TaskList, TaskUpdate, TaskGet
context: fork
agent: general-purpose
---

# Branch and Task Management

## Contract

Iron law: no code before context — read the issue body and comments, load history, understand scope, then create the branch. Invoked by `/flow:start` (Phase 1 EXPLORE through Phase 2 PLAN) and by the `implementation-planner` agent for task decomposition. Returns: a feature branch named per `conventions.branchPatterns` checked out from the default branch, one TaskCreate task per acceptance criterion with dependencies set, and an initialized decision journal at `{JOURNAL_DIR}/issue-{N}.md`. Permitted skips: none — an issue without acceptance criteria is not decomposed; it goes back to the user (or `Skill(issue-crafting)`) first.

## Pre-Conditions

[ask: decision] Before creating a branch, confirm: the issue exists and is OPEN; it has acceptance criteria (otherwise ask the user, with `metadata.source` `flow:decision`, or create them); no existing branch already addresses it; you have read the full body AND comments.

In a factory worker, run `BTM_FACTORY_PRECONDITIONS` of `references/branch-and-task-management.md` first.

## Branch Creation

```bash
FLOW_ROOT="$(__fr="${CLAUDE_PLUGIN_ROOT:-}";[ -x "$__fr/bin/cascade-resolve.sh" ]||__fr=$({ printf '%s\n' plugins/flow;ls -d "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/plugins/cache/synapti-marketplace/flow/*/ 2>/dev/null|sort -Vr;printf '%s\n' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/marketplaces/synapti-marketplace/plugins/flow"; }|while read -r __p;do [ -x "${__p%/}/bin/cascade-resolve.sh" ]&&{ printf '%s\n' "${__p%/}";break;};done);printf '%s\n' "$__fr")"
FM=$("$FLOW_ROOT/bin/flow-worker-mode.sh" 2>/dev/null)
case "$FM" in
  FACTORY_MODE=on) BTM_GO=factory ;;
  FACTORY_MODE=off) BTM_GO=ordinary ;;
  *) if [ -n "${FLOW_FACTORY_JOB:-}${FLOW_FACTORY_DIRECTIVE:-}${FLOW_FACTORY_IO:-}" ]; then BTM_GO=stop; else BTM_GO=ordinary; fi ;;
esac
if [ "$BTM_GO" = factory ]; then
  printf '%s\n' "$FM" "FACTORY_BRANCH=$FLOW_FACTORY_BRANCH"
elif [ "$BTM_GO" = stop ]; then
  [ -z "$FM" ] || printf '%s\n' "$FM"
  printf '%s\n' "factory context invalid; stopping"
else
DEFAULT_BRANCH=$(gh repo view --json defaultBranchRef --jq '.defaultBranchRef.name' 2>/dev/null || printf '%s\n' "main")
git fetch origin "$DEFAULT_BRANCH"
git checkout -b "feature/issue-{N}-{desc}" "origin/$DEFAULT_BRANCH"
fi
```

Factory mode: the block prints `FACTORY_BRANCH=<branch>`, the job's branch, and creates nothing (`references/branch-and-task-management.md`).

Patterns from `settings.json` → `conventions.branchPatterns`: `feature/issue-{N}-{desc}`, `fix/issue-{N}-{desc}`, `docs/issue-{N}-{desc}`. `{desc}` is 3-5 kebab-case words.

## Issue Context Loading

Fetch in parallel: `gh issue view $N --json title,body,labels,assignees,milestone` and `gh issue view $N --comments`. Factory mode: read `$FLOW_FACTORY_IO/in/issue.md` instead (same reference). Extract: title; acceptance criteria (each `- [ ]` item becomes a task); labels (inform approach); related issues.

## Impact Analysis

Grep for issue keywords and check `git log --oneline -10 -- <related path>`. Map acceptance criteria to likely file changes. Flag when the issue touches multiple modules (coordination), shared utilities (side-effect risk), or test fixtures (cross-suite updates).

## Task Decomposition

One atomic task per acceptance criterion: implementation, test and verification evidence in the same task, never split into sibling tasks (`commands/start.md` Phase 2). The task fields (criterion, non-goals, failure modes, interface contract, risk areas, reuse check, outline, test plan, verification command, expected evidence) are in `agents/implementation-planner.md` Step 3.

Rules: at least one task per criterion; add infrastructure tasks (migrations, config) when needed; add a final "Run quality checks and self-review" task; set dependencies with addBlockedBy for sequential work.

## Parallel Task Detection

Different files with no shared imports, or different directories → parallelizable. Same file → sequential dependency. If agent teams are enabled and >5 criteria have independent file sets → suggest team dispatch.

## Decision Journal Init

Create `{JOURNAL_DIR}/issue-{N}.md` (default `.decisions/`):

```markdown
# Decision Journal: Issue #{N} — {title}
**Issue**: #{N} | **Branch**: {branch-name} | **Started**: {YYYY-MM-DD}
---
```

The autonomous-workflow skill governs ongoing entry format (Init/Log/Summarize).

## Verification

Branch setup is valid when: the branch name matches a convention pattern; issue details loaded; at least one task per acceptance criterion; no circular dependencies; journal initialized.
