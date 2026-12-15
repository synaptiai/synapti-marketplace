# Ask policy

Flow asks a person with `AskUserQuestion` at the points its commands and skills name. Some of those questions only a person can answer; others only ask for a default the agent could take itself. The ask policy says which ones reach the person.

| Policy | Set by | Questions asked |
|---|---|---|
| `attended` | the default (`autonomous: false`) | every question |
| `autonomous` | `autonomous: true` from the settings cascade (`bin/cascade-resolve.sh`: the highest-precedence file that sets it; a project `false` overrides a user `true`); in a factory worker, a valid job context, whatever the settings say | decisions and permissions only; a default is taken, recorded and reported |
| `halt` | a factory worker whose job context is not valid | none: the command stops and prints why |

A factory worker is a process with any of `FLOW_FACTORY_JOB`, `FLOW_FACTORY_DIRECTIVE` or `FLOW_FACTORY_IO` set and not empty. In a worker `bin/flow-ask-policy.sh` does not read the settings cascade: it runs `flow-factory.sh context --mode` and prints `autonomous` when that prints exactly `FACTORY_MODE=on`, and `halt` for any other answer, both with exit 0, so a job clone's `autonomous: false` cannot make a worker attended. Outside a worker it never prints `halt`.

`bin/flow-ask-policy.sh` prints the policy. The preflight of the six pipeline commands, `/flow:start`, `/flow:pr`, `/flow:address`, `/flow:review`, `/flow:commit` and `/flow:resolve`, and of `/flow:merge`, `/flow:setup`, `/flow:goal` and `/flow:resume`, prints it as `ASK_POLICY=attended`, `ASK_POLICY=autonomous` or, in a factory worker whose job context is not valid, `ASK_POLICY=halt`, and `hooks/scripts/ask-policy.sh` enforces it.

## Question classes

Every place in `commands/` and `skills/` that tells the agent to ask the person carries one tag: a line that names `AskUserQuestion`, says to ask the user, or says to escalate (a six-field escalation is delivered with `AskUserQuestion`, [`escalation-format.md`](escalation-format.md)), whether or not it names the tool. A line of that kind that is not a place to ask (a rule such as "finding triage is never an escalation", a description of another step) carries `[ask: none]`. The one place that asks questions of more than one class, `/flow:resume` asking stored questions, carries the tag of each class it can ask with and asks each question with the class it was stored with (`bin/flow-question.sh add --class`). `tests/e2e-ask-policy.test.sh` (A7) scans for all three kinds of line, outside the frontmatter, fenced code, tables, headings and References or Required Skills entries.

| Tag | Class | What the agent does |
|---|---|---|
| `[ask: decision]` | a product or scope decision only a person can make: what the issue means, which approach, which side of a competing conflict, whether criteria the verdict judge could not decide are met | asks in both policies, with `metadata: {"source": "flow:decision"}` |
| `[ask: permission]` | a Tier 3 action (merge, release, a tag push, deleting a trigger, a terminal goal transition, creating rulesets), or a skip outside the runtime-verification list (a required visual or runtime check that cannot run) | asks in both policies, with `metadata: {"source": "flow:permission"}` |
| `[ask: default]` | a question whose answer the agent can take: which uncommitted files to include, whether to fix a closed-loop failure now, whether to go on above a conflict-count limit, whether to apply a settings migration | `attended`: asks (no metadata needed). `autonomous`: takes the recommended option, records it, and says so in the summary |

`metadata` is a field of the `AskUserQuestion` tool input; the person does not see it. Every `[ask: decision]` and `[ask: permission]` place names the source to pass: the six pipeline commands in the paragraph after their preflight, which covers every place below it, and every other command and skill on the tagged line itself (`tests/e2e-ask-policy.test.sh` checks both). `/flow:merge`, `/flow:setup`, `/flow:goal` and `/flow:resume` carry the same paragraph after their preflight and name the source on the tagged line as well. A place that named no source would be denied under `autonomous` as if it were a default.

## Recording a default that was taken

Under `ASK_POLICY=autonomous`, a `[ask: default]` site records the choice in the decision journal before going on, so the person can see afterwards what was decided for them:

```bash
"$FLOW_ROOT/bin/journal-record.sh" --issue "$ISSUE_NUM" --type default-taken \
  --metadata site="<command>: <step>" \
  --metadata question="<the question that was not asked>" \
  --metadata choice="<the option taken>"
```

On a branch with no issue number, pass `--session` in place of `--issue "$ISSUE_NUM"`. `FLOW_ROOT` is the plugin root as the command's blocks resolve it. The command's summary or final reply lists every default taken.

## The hook

`hooks/scripts/ask-policy.sh` is a `PreToolUse` hook on `AskUserQuestion`:

| Situation | Decision |
|---|---|
| a factory worker, whatever the question's source, the job context or the policy | deny, with one fixed reason: no person is at the session; if the command printed `ASK_POLICY=halt`, stop; otherwise store a blocking question with `bin/flow-question.sh add --issue <N> --blocking yes` and wait for it with `flow-factory.sh await <qid>`, and take the recommended option for any other question |
| the payload cannot be read, or the policy cannot be read | allow: a person is there to answer |
| `attended` | allow |
| `autonomous`, `metadata.source` is `flow:decision` or `flow:permission` | allow |
| `autonomous`, any other question | deny, with a reason that tells the agent to take its recommendation, record it with `--type default-taken`, and continue |

In a worker the hook decides with a shell test before it reads the payload, writes the deny without `jq`, and runs nothing: neither the wrapper nor `bin/flow-ask-policy.sh`. A worker has no person at the tool (in `claude -p`, `AskUserQuestion` is not offered; see below), and nothing in a worker falls back to asking, so decisions and permissions are denied as well.

Under `autonomous` the hook judges every `AskUserQuestion` in the session, not only flow's: a question from another plugin or from the conversation that does not declare a class is denied the same way. Set `autonomous: false` (the default) to be asked everything.

Tier 3 actions keep their own confirmation as well: `tier-gate.sh` asks when a merge, release or tag push runs, whatever the ask policy.

## How the hook was checked

Before the hook was built on, its mechanism was checked on Claude Code 2.1.319 (`claude --version`), on 2026-11-07:

- In `claude -p`, `AskUserQuestion` is not among the session's tools (the `init` event's tool list).
- With `--input-format stream-json --permission-prompt-tool stdio` (the way a host such as the Agent SDK runs a session and answers its questions in place of the terminal), `AskUserQuestion` is offered.
- In that session, with a `PreToolUse` hook on `AskUserQuestion` that only prints `permissionDecision: "deny"`, the model's call was denied: no permission request reached the host, and the tool result the model received was the hook's reason.
- The hook's payload held `tool_input.metadata.source` exactly as the model wrote it (`"flow:decision"`).

The interactive terminal session itself was not driven in that check, because the environment it ran in had no terminal for it. Claude Code runs `PreToolUse` hooks before its permission rules and before any prompt, in every mode, so the terminal session takes the same path; if a release changes that, the check above is the one to run again.

## Related

- `skills/llm-operator-principles/SKILL.md` — valid escalation triggers and autonomous mode
- `references/escalation-format.md` — the six fields every escalation keeps
- `references/three-tier-safety.md` — Tier 3 actions
- `references/decision-journal-schema.md` — the `default-taken` artifact
