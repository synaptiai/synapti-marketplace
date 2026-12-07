---
description: "Resolve merge conflicts on the current branch or for a pull request. Detects conflict types, analyzes both sides, applies per-file resolution strategies, and verifies the result compiles and passes tests."
argument-hint: [pr-number-or-branch] [free-form context]
allowed-tools: Bash, Read, Write, Edit, Agent, Skill, AskUserQuestion, TaskCreate, TaskList, TaskUpdate, TaskGet, Grep, Glob
---

# Resolve Merge Conflicts

4-phase EXPLORE > PLAN > CODE > VERIFY workflow for merge conflict resolution.

## Required Skills

- `merge-conflict-resolution` — conflict detection, classification, and resolution strategies
- `capability-discovery` — discover build/test/lint commands
- `debugging-patterns` — on-demand if resolution breaks the build

```!
# Inline the Required Skills above so their rules are in context before the
# first phase runs (commands cannot preload skills from frontmatter). Ambient
# skills load whole; dispatched skills (context: fork / agent:) load their
# `## Contract` section and run in full when this command invokes
# Skill(<name>). Output per `references/command-output-format.md`.
"$(__fr="${CLAUDE_PLUGIN_ROOT:-}";[ -x "$__fr/bin/cascade-resolve.sh" ]||__fr=$({ printf '%s\n' plugins/flow;ls -d "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/plugins/cache/synapti-marketplace/flow/*/ 2>/dev/null|sort -Vr;printf '%s\n' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/marketplaces/synapti-marketplace/plugins/flow"; }|while read -r __p;do [ -x "${__p%/}/bin/cascade-resolve.sh" ]&&{ printf '%s\n' "${__p%/}";break;};done);printf '%s\n' "$__fr")/bin/flow-load-skills.sh" merge-conflict-resolution capability-discovery debugging-patterns

true
```

## Ask Policy

Which questions reach the person ([`references/ask-policy.md`](../references/ask-policy.md)). Every place below that asks carries a tag. Under `ASK_POLICY=autonomous` (`autonomous: true`), an `[ask: default]` place does not ask: take its recommended option, record it with `bin/journal-record.sh --type default-taken`, and list it in the summary. `[ask: decision]` and `[ask: permission]` places ask under either policy, with `metadata: {"source": "flow:decision"}` or `{"source": "flow:permission"}` in the `AskUserQuestion` input; the `ask-policy.sh` hook denies any other question while the policy is autonomous.

```!
# ASK_POLICY_BLOCK_BEGIN
printf '%s\n' "### Ask Policy"
FLOW_ROOT="$(__fr="${CLAUDE_PLUGIN_ROOT:-}";[ -x "$__fr/bin/cascade-resolve.sh" ]||__fr=$({ printf '%s\n' plugins/flow;ls -d "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/plugins/cache/synapti-marketplace/flow/*/ 2>/dev/null|sort -Vr;printf '%s\n' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/marketplaces/synapti-marketplace/plugins/flow"; }|while read -r __p;do [ -x "${__p%/}/bin/cascade-resolve.sh" ]&&{ printf '%s\n' "${__p%/}";break;};done);printf '%s\n' "$__fr")"
# Settings that cannot be read leave the policy attended: a person is there.
# In a factory worker nobody is: autonomous only for a valid job context.
ASK_POLICY=$("$FLOW_ROOT/bin/flow-ask-policy.sh" 2>/dev/null) || {
  if [ -z "${FLOW_FACTORY_JOB:-}${FLOW_FACTORY_DIRECTIVE:-}${FLOW_FACTORY_IO:-}" ]; then ASK_POLICY=attended
  elif [ "$("$FLOW_ROOT/bin/flow-worker-mode.sh" 2>/dev/null < /dev/null)" = FACTORY_MODE=on ]; then ASK_POLICY=autonomous
  else ASK_POLICY=halt; fi
}
printf '%s\n' "ASK_POLICY=$ASK_POLICY"
if [ "$ASK_POLICY" = halt ]; then printf '%s\n' "factory context invalid; stopping"; fi
# ASK_POLICY_BLOCK_END
true
```

`ASK_POLICY=halt`: stop the command here and print the reason line; run no further step.

## References

- [`references/escalation-format.md`](../references/escalation-format.md) — canonical six-field structure used by the max-conflict-files escalation (Phase 1) and any semantic/structural/delete-modify escalation surfaced during resolution. Store each escalation before asking it: `bin/flow-question.sh add --journal --class <the place's tag> ...` prints `QUESTION_ID`; record the answer after with `bin/flow-question.sh answer <id> --choice <n> --journal` (§ Every escalation is stored)

## Phase 0: Pre-Flight

Determine invocation mode from `$ARGUMENTS`:

1. **No args + active conflict markers** → resolve in-progress merge/rebase
2. **PR number** → fetch PR, attempt merge against base, resolve conflicts
3. **Branch name** → resolve conflicts for that branch against default branch

### Validation

```!
# Take the first whitespace-separated token; accept only if it matches the
# safe set [a-zA-Z0-9._/-] (covers digit-only PR numbers AND typical branch
# names like `feature/foo-bar.v2`). A token containing shell metacharacters
# (`;`, `|`, `$`, spaces, etc.) is rejected with empty RESOLVE_TARGET so the
# trailing context cannot reach downstream shell. Trailing prose after the
# first whitespace is fine.
#
# Output: `###`-headed sections + KEY=value per
# `references/command-output-format.md`.
_RAW="$ARGUMENTS"  # Claude Code substitutes the bare arg token, not bash parameter-expansion
ARG1="${_RAW%% *}"
case "$ARG1" in
  ''|*[!a-zA-Z0-9._/-]*) RESOLVE_TARGET="" ;;
  *) RESOLVE_TARGET="$ARG1" ;;
esac

printf '%s\n' "### Resolve Mode"
# Quote parenthesized fallback per command-output-format.md rule 2.
printf '%s\n' "RESOLVE_TARGET=${RESOLVE_TARGET:-\"(none — in-progress merge mode)\"}"
# git rev-parse --git-path names the files in the git directory of this checkout,
# which in a linked worktree is not .git (there .git is a file).
MERGE_HEAD_PATH=$(git rev-parse --git-path MERGE_HEAD 2>/dev/null)
REBASE_MERGE_PATH=$(git rev-parse --git-path rebase-merge 2>/dev/null)
REBASE_APPLY_PATH=$(git rev-parse --git-path rebase-apply 2>/dev/null)
if { [ -n "$MERGE_HEAD_PATH" ] && [ -f "$MERGE_HEAD_PATH" ]; } ||
   { [ -n "$REBASE_MERGE_PATH" ] && [ -d "$REBASE_MERGE_PATH" ]; } ||
   { [ -n "$REBASE_APPLY_PATH" ] && [ -d "$REBASE_APPLY_PATH" ]; }; then
  printf '%s\n' "CONFLICT_STATE=active"
else
  printf '%s\n' "CONFLICT_STATE=inactive"
fi

true
```

- `CONFLICT_STATE` is `active` while a merge (`MERGE_HEAD`) or rebase (`rebase-merge`, `rebase-apply`) is in progress in this checkout's git directory, found with `git rev-parse --git-path`, so it holds in a linked worktree too.
- If mode is PR: verify `gh auth status` succeeds
- Warn if there are uncommitted changes (`git status --porcelain` is non-empty and no active conflict)

### PR Mode Setup

```bash
# $REPO does not survive from the preflight block: each fence is its own
# shell. Resolved again here, because `gh --repo ""` falls back to the default
# resolution of gh without complaining — an unset REPO reads as pinned and behaves
# as unpinned, which is the failure this pinning exists to prevent.
REPO=$(gh repo view --json nameWithOwner --jq '.nameWithOwner' 2>/dev/null)
[ -n "$REPO" ] || { printf '%s\n' "ERROR: cannot resolve the repository; refusing to act on an unattributable pull request" >&2; exit 1; }
# Fetch PR details and attempt merge. Uses $RESOLVE_TARGET extracted by the
# Phase 0 `!` block above (digit-or-safe-branch-name; trailing context stripped).
gh pr view "$RESOLVE_TARGET" --repo "$REPO" --json headRefName,baseRefName,mergeable,title
git fetch origin
git checkout <headRefName>
git merge origin/<baseRefName> --no-commit --no-ff
```

If `mergeable == "MERGEABLE"` (no conflicts), report "No conflicts found" and exit.

## Phase 1: EXPLORE

Run these in parallel:

**1a. List conflicted files and classify types** (pre-executed via `!`):

```!
# Output: `###`-headed section + labeled records per
# `references/command-output-format.md`.

printf '%s\n' "### Conflicted Files"
CONFLICTED=$(git diff --name-only --diff-filter=U 2>/dev/null)
# Note: `grep -c '.' || echo 0` produces a multi-line `0\n0` on empty input
# (grep exits 1, the `||` ALSO fires) — use explicit empty-check instead.
if [ -z "$CONFLICTED" ]; then
  CONFLICTED_COUNT=0
else
  CONFLICTED_COUNT=$(printf '%s\n' "$CONFLICTED" | wc -l | tr -d ' ')
fi
printf '%s\n' "CONFLICTED_COUNT=$CONFLICTED_COUNT"
if [ "$CONFLICTED_COUNT" = "0" ]; then
  printf '%s\n' "STATE=empty"
else
  printf '%s\n' "$CONFLICTED" | sed 's/^/CONFLICTED_FILE=/'
fi

printf '%s\n' ""
printf '%s\n' "#### Status filter (UU/UD/AU types)"
# Capture into a var so an empty match emits an explicit STATE=empty sentinel
# rather than a silent heading.
STATUS_LINES=$(git status --porcelain 2>/dev/null | grep "^[UAD][UAD] " || true)
if [ -z "$STATUS_LINES" ]; then
  printf '%s\n' "STATE=empty"
else
  printf '%s\n' "$STATUS_LINES" | sed 's/^/STATUS=/'
fi

true
```

**1b. Count conflict hunks per file** (pre-executed via `!`):

```!
# Output: `###`-headed section + one record per file per
# `references/command-output-format.md`.

printf '%s\n' "### Hunks Per Conflicted File"
# Capture into a var so the loop runs in the parent shell, not a pipe
# subshell: ANY_EXISTING set inside the loop must still be set after it, or
# STATE=empty would print beside HUNKS records.
CONFLICTED_LIST=$(git diff --name-only --diff-filter=U 2>/dev/null)
ANY_EXISTING=0
if [ -n "$CONFLICTED_LIST" ]; then
  while IFS= read -r f; do
    if [ -f "$f" ]; then
      # `grep -c` always prints a number; the `|| echo 0` form would ALSO
      # fire on grep exit 1 (no matches) and produce a multi-line `0\n0`.
      HUNKS=$(grep -c '<<<<<<<' "$f" 2>/dev/null || true)
      [ -z "$HUNKS" ] && HUNKS=0
      printf '%s\n' "HUNKS=file=$f count=$HUNKS"
      ANY_EXISTING=1
    fi
  done <<< "$CONFLICTED_LIST"
fi
[ "$ANY_EXISTING" = "0" ] && printf '%s\n' "STATE=empty"

true
```

**1c. Discover build/test commands** via capability-discovery skill.

**1d. Read settings for conflict resolution config:**

Resolve `conflictResolution.autoResolveTrivial` (default `true`) and `conflictResolution.maxConflictFiles` (default `20`) through the settings cascade with `bin/cascade-resolve.sh`, so a value set in `.claude/settings.flow.json` or `.claude/settings.flow.local.json` is honored.

### Max File Check

If conflicted file count exceeds `maxConflictFiles` (default: 20):

[ask: default] Use AskUserQuestion: "There are {N} conflicted files (limit: {max}). This may indicate the branches have diverged significantly. Options: 1) Proceed anyway, 2) Abort and consider rebasing in smaller steps." Under `ASK_POLICY=autonomous`, do not ask: proceed with the resolution, since every resolved file is verified afterwards, record it with `--type default-taken` ([`references/ask-policy.md`](../references/ask-policy.md)), and list it in the summary.

## Phase 2: PLAN

Create a task per conflicted file:

```
TaskCreate: "Resolve {filename}"
  - Type: {UU|AA|UD|DU|AU|UA}
  - Complexity: {trivial|semantic|structural|delete-modify}
  - Strategy: {accept-ours|accept-theirs|manual-merge|ask-user}
  - Hunks: {N}
```

Display conflict analysis table:

```markdown
## Conflict Analysis

| File | Type | Complexity | Strategy | Hunks |
|------|------|------------|----------|-------|
| src/foo.ts | UU | trivial | manual-merge | 2 |
| src/bar.ts | UU | semantic | manual-merge | 1 |
| README.md | UD | delete-modify | ask user | 1 |
```

**Auto-proceed** for trivial conflicts if `autoResolveTrivial` is true (default).

[ask: decision] **AskUserQuestion** for semantic, structural, or delete-modify conflicts — show both sides and proposed strategy before proceeding.

## Phase 3: CODE

Resolve conflicts in order: trivial first, then semantic/structural, then delete-modify.

For each conflicted file:

1. **TaskUpdate** → `in_progress`
2. **Read** the file with conflict markers
3. **Parse** ours/theirs blocks per hunk
4. **Apply strategy**:
   - `accept-ours`: keep content between `<<<<<<<` and `=======`
   - `accept-theirs`: keep content between `=======` and `>>>>>>>`
   - `manual-merge`: combine both sides, removing markers
     - For **compatible changes**: merge both
     - [ask: decision] For **competing changes**: use AskUserQuestion showing both sides with context
5. [ask: decision] For **delete-modify** conflicts: use AskUserQuestion — "File {name} was deleted on one side and modified on the other. Keep modified version or accept deletion?"
6. **Verify** no orphaned conflict markers remain in the file:
   ```bash
   grep -n '<<<<<<<\|=======\|>>>>>>>' "$FILE"
   ```
7. **Stage** the resolved file: `git add "$FILE"`
8. **TaskUpdate** → `completed`

## Phase 4: VERIFY

### 1. Orphaned Marker Audit

```bash
# Must return zero results across entire repo
grep -rn '<<<<<<<\|=======\|>>>>>>>' --include='*' . 2>/dev/null | grep -v '.git/' | grep -v 'node_modules/'
```

If any markers found, go back to Phase 3 for those files.

### 2. Complete Merge/Rebase

```bash
# Complete the merge or rebase. git rev-parse --git-path finds this checkout's
# git directory, which in a linked worktree is not .git.
MERGE_HEAD_PATH=$(git rev-parse --git-path MERGE_HEAD 2>/dev/null)
REBASE_MERGE_PATH=$(git rev-parse --git-path rebase-merge 2>/dev/null)
REBASE_APPLY_PATH=$(git rev-parse --git-path rebase-apply 2>/dev/null)
if [ -n "$MERGE_HEAD_PATH" ] && [ -f "$MERGE_HEAD_PATH" ]; then
  git commit -q --no-edit
elif { [ -n "$REBASE_MERGE_PATH" ] && [ -d "$REBASE_MERGE_PATH" ]; } ||
     { [ -n "$REBASE_APPLY_PATH" ] && [ -d "$REBASE_APPLY_PATH" ]; }; then
  GIT_EDITOR=true git rebase --continue
fi
```

### 3. Quality Verification

Run quality commands in parallel (discovered in Phase 1):

- Lint
- Tests
- Type checking

If any fail, use debugging-patterns skill to diagnose and fix. Loop up to `closedLoop.maxBuildIterations` times.

### 4. Resolution Summary

Display a summary table:

```markdown
## Resolution Summary

| File | Strategy | Result |
|------|----------|--------|
| src/foo.ts | manual-merge | Resolved (2 hunks) |
| src/bar.ts | accept-theirs | Resolved (1 hunk) |
| README.md | keep-modified | Resolved |

Quality: lint PASS | tests PASS | typecheck PASS
```

## Tier Classification

| Action | Tier | Behavior |
|--------|------|----------|
| Conflict analysis | 1 | Autonomous |
| Trivial resolution | 1 | Autonomous |
| Semantic/structural resolution | 1 | Autonomous, local file edit; show the rationale and ask (Phase 2) before applying |
| Delete-modify decisions | n/a | User-driven decision via AskUserQuestion; the resolution is a local file edit |
| Post-resolution commit | 1 | Autonomous |
