# Feedback Resolution Detail

Detail for `skills/feedback-resolution/SKILL.md`, which `/flow:address` applies.

## Categories

- **P1 — Must fix**: code bug, security issue, logic error
- **P2 — Should fix**: convention violation, missing test, unclear code
- **P3 — Consider**: style preference, optimization suggestion
- **Question**: needs a response, not necessarily a code change
- **Resolved**: already fixed or no longer relevant

## Pushback

Pushback replaces a fix only when one of these holds, with the evidence in the response:

- **Factually incorrect** — cite `file:line` showing the current state and why the feedback does not apply.
- **Would break existing tests** — name the test and its `file:line`.
- **Contradicts CLAUDE.md** — quote the rule and its location.

"I disagree" is not pushback; preferences resolve in the reviewer's favor. Never ignore feedback silently. [ask: decision] Beyond these three grounds, a product or architecture judgment is a six-field escalation (`flow:decision`); finding triage never is (see Escalation below).

## Unclear intent

When a comment's intent is unclear, check its follow-up comments and the codebase's patterns, take the most conservative reading, and state that reading in the response.

## System One checks

When the System One decision point `address.category` is on, `/flow:address` asks it for each item after the category is chosen; a confident answer can raise the item (P1 > P2 > P3 > Question), never lower it. When `address.still_applies` is on, an inline comment it finds already addressed is listed as "Already addressed", with the path, lines and commit checked and the confidence, in its reply, the Thread Status table and the summary.

## Findings outside the feedback

A finding in a touched file is never out-of-scope. P1/P2 anywhere: fix in this PR. Cosmetic P3 in an untouched file: fix in this PR with an `improve:` commit; a follow-up issue only under `minimalScope` mode.

## Escalation

A genuine product or architecture judgment beyond the three pushback grounds is a six-field escalation per `references/escalation-format.md`. Finding triage (the P1/P2/P3 disposition) is never an escalation trigger (`skills/llm-operator-principles/SKILL.md`).

## Why the resolution comment comes with the re-request

A push without the resolution comment is incomplete: the reviewer cannot see what was addressed.

## Collecting

`bin/flow-pr-feedback.sh <pr-number>` prints each inline review comment as `{id, path, line, body, author}`, then each review as `{state, body, author}`, then each conversation comment (on the pull request itself, not on a line) as `{id, kind: "conversation", body, author}`, one JSON object per line, every page of each list. It exits 1 when a gh call fails and 2 when the PR number is missing or not a positive whole number.
