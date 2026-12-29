# Changelog

## Unreleased

Each entry below describes the change against 3.17.0.

The flow factory is off by default and is not yet usable: it has a job
engine, a runner and a worker sandbox, and in this release the engine
starts no judge or worker, because every launch waits on a cost cap that a
later release adds. It stays off unless
`flow.factory.enabled` is `true` in your user settings; a repository's own
settings cannot turn it on.

### Added

- The factory's job engine (#354). `bin/flow-factory.sh next` moves each job
  through the state table in `references/factory-transitions.json`, refuses
  any move the table does not list (exit 3, `TRANSITION_REFUSED` or
  `EVENT_REFUSED`), and starts at most `flow.factory.concurrency` workers.
  Only the engine writes job state, under a lock. `launch` starts a worker
  with the job's key, issue, branch and goal id in its environment and names
  its model; before a fresh launch it saves a dirty job clone to
  `refs/flow-factory/issue-<N>/snapshot-<k>` and resets it. The launcher
  charges each run its own cost, not the session total; `report` is only its
  fallback while the recorded Python is missing. `next` and `status` say why
  a job waits, for example a GitHub sync that fails or a stage budget that is
  unset or spent. `status` lists every job and status line, and `rebuild`
  restores a job's state from its event log. Inside a worker,
  `context --mode` prints `FACTORY_MODE=on`, or `FACTORY_MODE=invalid` when
  the worker's job does not check out; outside one it still prints
  `FACTORY_MODE=off` without starting Python.
- The person subcommands `answer`, `approve-spec`, `confirm`, `feedback`,
  `rework`, `retry`, `reject` and `cancel`. Run from a worker, each of them
  and `rebuild` exits 4 with `PERSON_ONLY_REFUSED`.
- The `flow.factory.*` settings: `enabled`, `label`, `concurrency`,
  `maxOpenJobs`, `leaseSeconds`, `heartbeatSeconds`, `nextBudgetSeconds`,
  `syncIntervalSeconds`, `maxRounds`, `intake.maxRounds`, `spec.maxRounds`,
  `specApproval`, `resolve.nonTrivial`, the label names
  `labels.inProgress`, `labels.needsInfo`, `labels.needsHuman`,
  `labels.priorityHigh`, `labels.specReview` and `labels.ready` (the last two
  not read yet), `trustedPermission` and `trustedBots`,
  `judges.intakeModel` (the intake judge's model; when it is not set, the
  model the platform probe recorded, and with neither the launch is refused
  with `model_unknown`), and under `worker` the `model`, `extraEnv`,
  `mcpConfig` and each stage's `maxBudgetUsd`, `timeoutSeconds` and
  `allowedTools` (the intake stage has `timeoutSeconds` only, which the
  launcher passes to the intake judge). A `concurrency` above 4 reads as 4.
- The `flow.factory.*` settings for job clones and workers (#356):
  `worktreeRoot` (where the worker area that holds each job's clone sits),
  `ports.base` and `ports.step` (each worker slot's ports),
  `presenceTimeoutSeconds` (how long a session counts as present after its
  last heartbeat), `askHoldSeconds` and `askHoldPolls` (how long a worker
  waits for an answer before its job parks), and under `worker` the
  `ghTokenKeychainService` (the Keychain item holding the workers'
  read-only token) and `allowedHosts` (hosts the worker sandbox can reach
  besides GitHub), all from your user settings only; and
  `bootstrap.commands`, `bootstrap.copy` and `bootstrap.rerunOn`, which a
  repository's own settings can set as well: they are read from the
  repository's settings at the job's base ref and from your user settings.
  `bootstrap.rerunOn` takes effect once a later release merges the base
  branch into a job's branch.
- The `flow.factory.*` settings for the gate (#358): `gate.commands` (the
  commands the gate runs on a job's branch, under the worker sandbox),
  `gate.timeoutSeconds` (how long each of them may run; when it is not set,
  a command has no limit of its own and only the gate's run limit stops it)
  and `protectedPaths` (paths a job's branch may not change, added to the
  plugin's own list). Like the `bootstrap` settings, they are read from the
  repository's settings at the job's base ref and from your user settings,
  never from the local settings file or the job's branch, so a branch cannot
  change the commands that check it. Lists are joined, the base branch's
  entries first, and the larger time limit wins. A file that cannot be read,
  or a `protectedPaths` entry such as `secret/` or `/secret/**` that would
  never match a path, stops the job until it is fixed.
- `next` adds the `flow:needs-info` or `flow:needs-human` label (the names
  `labels.needsInfo` and `labels.needsHuman` set) to the issue when its job
  enters needs_info or needs_human, and removes it when the job leaves. Both
  writes follow `tiers.issueUpdate`.
- `schemas/v1/factory-job.schema.json` and
  `schemas/v1/factory-directive.schema.json` for job and directive files.
- The engine checks the phase 0 probe record before it acts. With no record,
  or with the recorded Python missing, it refuses and names the next step.
  With an out-of-date platform record, `next` still moves jobs but starts no
  worker and prints the probe command to run.
- Job clones and worker slots (#356). The prepare step gives each job its
  own git clone in a worker area outside the repository (under
  `worktreeRoot`), made without hard links, so a git configuration change in
  a clone leaves the main checkout's configuration unchanged; the engine
  refuses to run git in a clone whose configuration changed. It then runs
  the repository's bootstrap commands under the worker sandbox and copies
  the listed files. Each worker slot gets its own ports (`PORT`,
  `FLOW_FACTORY_SLOT`, `COMPOSE_PROJECT_NAME`), and a job leaving a park
  waits while another job holds the only slot.
- The worker sandbox (#356). Each worker starts with sandbox settings that
  deny your credential files, gh's configuration and the Keychain, allow
  writes only to the job's own folders, and allow network only to
  `api.github.com`, `github.com` and `worker.allowedHosts`. Workers get none
  of your GitHub tokens; they get a read-only token read from the Keychain
  item `worker.ghTokenKeychainService` names, written into the job's own gh
  folder and removed when the worker exits. The launch is refused, with no
  attempt counted, while that setting is unset or the token can write,
  while the platform probe has not shown the sandbox holds, when the
  sandbox self-test fails, when `worker.mcpConfig` is set, and when the
  clone holds a file Claude Code loads as configuration. Bootstrap and the
  self-test run under `srt` (`@anthropic-ai/sandbox-runtime` 0.0.81, which
  needs Node 22.12 or later), which the platform probe records as a
  required tool. In a worker, a git command that names a program for the
  remote side other than `git-upload-pack` is denied.
- Questions a worker asks while it runs (#356). A worker stores a blocking
  question and runs `flow-factory.sh await <qid>`, which prints the answer,
  `WAITING` or `PARK`. `question <qid>` shows a stored question. The
  engine holds the question while a person is present and parks the job
  when the hold ends (`askHoldSeconds`, `askHoldPolls`); a headless run
  posts the question on the issue with the answer form. Worker text the
  engine copies or posts has the read-only token replaced.
- `/flow:factory run` makes a Claude session the factory's interactive
  executor (#356): each turn runs `next`, asks a worker's blocking question
  in the session, and the same worker continues once it is answered.
  `/flow:factory loop` writes a `/loop` prompt file that repeats those
  turns, and `/flow:factory runner start` starts the headless runner.
  `flow-factory.sh wait` returns when something a turn should act on
  changes. Inside a sandboxed Bash, `next` and `wait` print one refusal
  line and start nothing.
- The headless runner (#356): `flow-factory.sh run --once`, `--until-idle`
  or `--watch`, which needs `--no-merge` in this release; `runner start`,
  which starts `run --watch` detached; and `runner print-launchd` and
  `runner print-cron`, which print a launchd plist and a cron line for a
  scheduled runner. A scheduled
  run re-checks its launch context first; when the check fails it starts
  nothing and prints `RUNNER_STOPPED` with the reason.
- The platform probes gain parts for the worker sandbox, the read-only
  token, the launch context of a scheduled runner, a worker waiting on a
  question, and the interactive executor (#356).
- Factory reviews routed by risk and surface (#359): each factory review
  gets a route from the diff's risk, its categories and its surfaces, which
  picks the reviewer models, adds the grounding critic for a high-risk
  diff and integration verification for a UI change, and runs the security
  reviewer twice on the strongest model for an auth or dependency change.
  The engine posts its own review and resolution markers, keeps a finding
  ledger of them, and checks that it counts them as `/flow:merge` does
  (marker agreement). New settings: `authPaths` (`flow.factory.authPaths`,
  extra auth paths, read as `protectedPaths` is),
  `review.routing.models.low`, `review.routing.models.medium`,
  `review.routing.models.high` and `review.routing.strongest` (read from
  your user settings only).

### Changed

- A new tier setting, `tiers.issueUpdate` (default `journal`), covers writes
  to an issue or pull request that already exists: comments, reviews,
  labels, closing an issue or pull request, reopening an issue, marking a
  pull request ready, and edits of its body, title or reviewers, by gh
  command, `gh api` or GraphQL (#355). Before, these ran with no tier
  setting. `/flow:review` and `/flow:address` post this way, so their
  reviews, comments and replies now write a breadcrumb by default; set to
  `confirm`, they ask, and are refused in `claude -p` (eval runs and
  triggers). A command that assigns and labels counts under both
  `issueAssign` and `issueUpdate`.
- In a repository where the flow factory runs, `tier-gate.sh` applies the
  factory's own rules (#355). It asks before a person subcommand of
  `flow-factory.sh` in the default permission mode and denies it in any
  other mode, or when it is not the whole command; it lets a worker run only
  `context --mode` and `await`; and it denies commands that name the factory
  folder by its absolute path and, while the factory is enabled, comments
  that name `/flow-factory`. A program running as you can still post such a
  comment with your GitHub token, and the engine counts it as yours. A
  worker's shell commands run in a sandbox that keeps them from that token,
  and the engine launches no worker until the platform probe has shown that
  the sandbox holds; the sandbox does not cover other programs running as
  you. The factory's
  engine resolves each tier key as the strictest of four sources rather than
  the first, and counts a base branch it cannot fetch as `confirm`.
  `references/three-tier-safety.md` describes both.
- In a factory worker session (`FLOW_FACTORY_DIRECTIVE` set and not
  empty), `verify-task-completion.sh` treats
  `testing.taskCompletionGate: block`, the default, as `warn`: it prints the
  warning and lets the completion through (#355). It keeps no count and
  writes nothing. `off` still checks nothing, and outside a worker `block`
  refuses as before.
- In a factory worker session (`FLOW_FACTORY_JOB` set and not empty),
  `session-end-learn.sh` writes its learn-pending flag in the job's state
  folder (`FLOW_STATE_DIR`), not in `~/.claude/flow-learn-pending`, so a
  worker no longer marks learning pending in your home folder (#356). When
  that folder cannot be used, it writes nothing. Outside a worker the flag is
  written in `~/.claude` as before.
- `tier-gate.sh` now applies part of the factory's rules in every
  repository, with or without a factory (#356): in the default permission
  mode it asks before a session's call of a person subcommand (`answer`
  only with `--text`) or `runner start` that names `flow-factory.sh` or
  `_flow_factory.py`, denies it in any other mode or when it is not the
  whole command, and denies `flow-factory.sh run` from a session in every
  mode. For these calls and for `next` and `wait` it records the session's
  permission mode in `flow-factory/sessions/modes` under
  `$XDG_STATE_HOME` (by default `~/.local/state`), and it denies commands
  that name that folder; `factory-state-guard.sh` denies Write and Edit
  there. Inside a session the engine takes a person subcommand, other than
  `answer --choice`, only when the hook asked about that very call.
- In a factory worker session, flow's Stop hook and goal evaluator run no
  verification command (#356); the worker runs its own checks inside its
  sandbox.
- `/flow:setup` also adds `<journal dir>/*.lock` and
  `<runtime dir>/goals/*.lock` to `.gitignore`.
- `flow-factory.sh` subcommands no longer exit 5 with
  `FACTORY_REFUSED=not_built`: `wait`, `run`, `question`, `runner` and
  `await` are built now as well (#356).
  With no probe record the wrapper prints
  `FACTORY_REFUSED=no_probe_record next: run the phase 0 probes`.

### Fixed

- A goal's verification command that outlives the Stop hook's 30-second
  limit is now stopped together with every program it started (#358).
  Before, only the command's own shell was stopped, and a test run it had
  started kept running after the hook returned. The check is still
  reported as exit 124.

## 3.17.0 (2026-11-16)

Each entry below describes the change against 3.16.0.

### Added

- `bin/flow-factory.sh` is the flow factory's wrapper (#353). `context --mode`
  prints `FACTORY_MODE=off`, exits 0 and starts no Python when no factory job
  variable is set, so ordinary flow runs are unaffected. `probe` runs the
  phase 0 go/no-go probes for the factory and keeps their record in the
  runtime directory's `factory/probes.json`, checked against
  `schemas/v1/factory-probes.schema.json`; `probe --verify-record` checks a
  record, and `probe --export` writes a copy with homes, temporary folders,
  the local account's name and credentials removed. Every other subcommand
  exits 5 with `FACTORY_REFUSED=not_built`. The results are in
  `docs/flow-factory/probe-results.md`.

### Changed

- `bin/_flow_eval.py` reads stream-json logs through the new
  `bin/_flow_stream.py`, which the factory probes share. Its results are
  unchanged.

## 3.16.0 (2026-11-11)

Each entry below describes the change against 3.15.1.

### Fixed

- The tier gate (`hooks/scripts/tier-gate.sh`) no longer asks a Tier 3
  question, and the merge guard (`hooks/scripts/block-unchecked-merge.sh`)
  no longer refuses, for a Python, Perl, Ruby or JavaScript script whose
  strings hold markdown (#348). In 3.15.1 the script of `python3 - <<'PY'`,
  `python3 -c '...'`, `node -e '...'` and the like was read as shell, so a
  string such as ``'x `y` is right'`` read as a command flow could not read,
  and asked "may merge a pull request or create a release"; with the word
  merge in it, the merge guard refused the command outright. The script of
  python, perl, ruby, node, deno and bun is now data wherever its output
  goes, also behind `timeout`, `env`, `uv run`, `poetry run` and the like.
  A heredoc counts as such a script only in these plain forms; anything
  else on the line before the interpreter makes it read as before. What
  a script prints is not read, also when a shell runs it
  (`python3 - <<'PY' | bash`, `eval "$(python3 ...)"`): like `curl ... | sh`,
  that is text the hook cannot see, and flow's `gh` and `git` wrappers
  refuse a merge, release or tag push in it when it runs. What bash
  itself runs in it is still read (`python3 -c "$(gh pr merge 7)"`, a
  `$(...)` in an unquoted heredoc), and so is the script of a shell
  (`bash -c`, a bash heredoc or here-string).

### Changed

- The tier gate asks only about merges, releases and tag pushes it can
  read in the command, and the merge guard judges only merges it can read.
  Neither asks about or refuses, any more, a command held in a variable
  (`$CMD`, `$GH pr merge 7`), a gh subcommand, gh api endpoint, method or
  GraphQL query held in one (`gh pr $A 7`), `eval` or `source` of such text,
  or a shell reading its script from a pipe. A merge, release or tag push
  in such text is refused when it runs by flow's `gh` and `git` wrappers,
  which see the real arguments; the message names the plain command to run
  instead. Such a command can no longer be approved at the prompt: write
  the action out.
- A GraphQL query read from stdin (`-F query=@/dev/stdin`) is refused by
  the gh wrapper when it runs, since nothing asked about it; pass the query
  inline or from a file.

### Added

- `/flow:setup` offers Claude Code ask rules for merges, releases and tag
  pushes (`gh pr merge`, `gh release create`, `edit`, `delete`, `upload`,
  `delete-asset`, and `git push` with `--tags`, `--follow-tags` or a
  `refs/tags/` ref), written by `bin/flow-setup-permissions.sh` to
  `.claude/settings.json` or `.claude/settings.local.json`. Claude Code
  then asks before these commands with or without flow, also inside `&&`,
  `;`, `|` and `$(...)`. With the rules in place, `gh release create
  --verify-tag` for a tag already on origin is asked about too.

## 3.15.1 (2026-11-08)

Each entry below describes the change against 3.15.0.

### Fixed

- The tier gate (`hooks/scripts/tier-gate.sh`) no longer asks a Tier 3
  question about flow's own journal writes when the journal text holds code
  spans (#344). In 3.15.0, a quoted heredoc handed to a program named
  through a variable, such as the specification-capture write
  `"$FLOW_ROOT/bin/journal-append.sh" --file "$JOURNAL" --replace-heading
  '## Specification' - <<'EOF'`, had its body read as commands. Each
  backticked span or `$(...)` in the markdown was then read as a program flow
  could not identify, and the gate asked for merge and release approval. That
  stopped unattended `/flow:start` runs until a person answered. Now a quoted
  body (`<<'EOF'`, `<<"EOF"`, `<<\EOF`, with or without `-`) counts as data
  when its program is one of flow's own scripts named through a variable:
  the name after the word's last `/` is a script in the plugin's `bin/`
  (`"$FLOW_ROOT/bin/journal-append.sh"`,
  `"${CLAUDE_PLUGIN_ROOT}/bin/flow-question.sh"`). The gate reads that list
  from its own plugin's `bin/*.sh` when it runs, so a script added there is
  covered without editing a list. Four scripts are left out: `flow-judge.sh`
  hands its input to an agent session as its prompt, and `flow-eval-run.sh`,
  `flow-eval-s1-replay.sh` and `flow-s1-eval.sh` run eval code with the
  caller's input still open. No script in `bin/` runs what it reads as code.
  The word must also be one double-quoted word that expands only plain
  names (not `"$@"`, `"$*"` or `"$1"`, which can add words and make a shell
  the program), with no assignment before it
  (`LC_ALL=C`, `BASH_ENV=/dev/stdin`), no substitution or group on the line,
  and no argument holding an expansion other than a double-quoted plain
  variable (`"$JOURNAL"`), a redirection, or a path under `/dev/` or
  `/proc/`. Every other program named by a variable keeps its body as
  commands, as in 3.15.0: the gate cannot tell a bare `"$P"` from a shell,
  so the issue's own example, `"$P" --file n.md - <<'EOF'` with
  `P=/x/journal-append.sh`, still asks when its body holds a backtick or a
  `$(...)`, and so do `"$D/bin/sqlite3" notes.md`, `"$D/bin/ed" notes.md`,
  `"$D/bin/script" x.txt` and `"$D/bin/ssh" host.sh`, which read commands
  from their input after a file name or a host. A body also stays commands
  after a command that sets `BASH_ENV` or `ENV`, for a literal program too
  (`BASH_ENV=/dev/stdin ./x.sh <<'EOF'`): an assignment, an export or a read
  of the name, also when quotes build it (`export "BASH_ENV=..."`,
  `B""ASH_ENV=...`), or any mention on a line that holds a `$`, a backquote,
  a shell, `eval` or `trap`; and after a line that may set it out of sight:
  one that holds ANSI-C quoting (`export $'BASH_\x45NV'=...`) or sources a
  file (`. ./env.sh`, `source env.sh`). The name inside a sentence (`echo
  "check ENV first"`) no longer counts. The change is in
  `hooks/scripts/lib/command-parse.sh`, behind `BD_QUOTED_BODIES=1` and
  `BD_DATA_PROGRAMS`, which only the tier gate's second reading sets. Three
  fixes in the same parser reach every hook that uses it. An unquoted body
  (`<<EOF`, `<<-EOF`) that holds a `$(...)`, a backquote, a `$((`, a `$[` or
  a `${...}` other than a plain `${NAME}` or `${NAME:-word}` now has its
  substitutions read as commands whoever receives it, `cat`, `tee`, `echo`,
  `printf` and `gh` included, since bash runs them before the program reads
  anything; its other text stays data, and a quote in that text (an
  apostrophe in prose) pairs with nothing. The body is read with each
  backslash-newline removed, as bash joins those lines before it expands
  them, so `$\` at the end of one line and `(gh pr merge 1)`, `{x@P}` or
  `[y]` on the next are one substitution. A `${` inside a substitution ends
  at its own `}`, so the `)` of `$(echo ${x:-)}; gh pr merge 1)` closes
  nothing and the merge after it is read. When the parser cannot follow such
  a body (a `#`, a `<<` or a `case` inside a substitution, a `$((`, a `${`
  inside one whose word holds a group, a quote or a `$`), it reads the body
  as written and again without its quotes: `cat <<EOF` with
  `$(gh pr merge 1)` asks for the merge, with a backquoted
  `gh release create v1` asks for the release, and `block-destructive`
  refuses one holding `$(rm -rf ~)`, as `block-unchecked-merge` does an
  unchecked merge; in 3.15.0 all three were dropped as text.
  `block-force-push`, which has its own scanner, now judges such a body line
  as a script too, joined at each backslash-newline the same way. And a
  backslash before `<<` (`\<<'EOF'`, `\<<\EOF`) no longer starts a heredoc:
  bash reads a literal `<` and a redirection from the file `EOF`, so the
  lines after it are commands, and in 3.15.0 they were dropped as a body for
  `cat`, a script or a program named by a variable. A quoted body to `cat`,
  an escaped `\$(` or `` \` ``, an escaped backslash before a newline and two
  backslashes before `<<` stay text. Covered by
  `tests/e2e-tier-gate.test.sh` (`tg-quoted-body-data`,
  `tg-quoted-body-script`, `tg-quoted-body-stdin`,
  `tg-quoted-body-allowlist`, `tg-escaped-heredoc`, `tg-unquoted-body-subst`,
  `tg-body-line-join`, `tg-subst-brace`, `tg-env-named`) and
  `tests/e2e-heredoc-expansion.test.sh`.
- A goal's verification commands run with the user's `PYTHONPATH` and
  `PYTHONSAFEPATH` (#345). In 3.15.0 they inherited the `PYTHONSAFEPATH=1`
  and cleaned `PYTHONPATH` that `hooks/scripts/flow-run-deterministic-checks.sh`
  sets for Flow's own Python, so `python3 -c "import calc; ..."` could not
  find `calc.py` in the project directory and the Stop hook, the
  evaluator loop, `/flow:start`'s end-of-VERIFY evaluation and
  `bin/flow-goal-judge-run.sh` reported a met criterion as failing; a
  `PYTHONPATH` the user had set to the empty string also reached the command
  unset. The PYTHONPATH sanitizer's first line now also records whether
  `PYTHONPATH` was set (`FLOW_USER_PYTHONPATH_SET`) and the user's
  `PYTHONSAFEPATH` (`FLOW_USER_PYTHONSAFEPATH` and
  `FLOW_USER_PYTHONSAFEPATH_SET`), in the first Flow script of a chain, and
  the checks give each command both variables as the user had them, each
  unset when it was unset, without the `FLOW_USER_*` variables. Flow's own
  python3 keeps the cleaned `PYTHONPATH` and `PYTHONSAFEPATH=1`.
  `bin/promote-proposal.sh` hands the same values back before its `git
  commit` and `git push`, whose pre-commit and pre-push hooks had run with
  Flow's values. `tests/e2e-verify-user-env.test.sh` covers the checks, both
  Stop hook modes and the judge runner.

## 3.15.0 (2026-11-07)

Each entry below describes the change against 3.14.0.

### Added

- `autonomous: true` is enforced by a hook, not left to the model's memory
  of a setting (#339). No script read it in 3.14.0; whether a question was
  asked depended on the model having read the settings file.
  - `bin/flow-ask-policy.sh` prints the ask policy, `attended` or
    `autonomous`, from the settings cascade (the highest-precedence file that
    sets `autonomous` decides). The preflight of `/flow:start`, `/flow:pr`,
    `/flow:address`, `/flow:review`, `/flow:commit`, `/flow:resolve`,
    `/flow:merge`, `/flow:setup`, `/flow:goal` and `/flow:resume` prints it
    (`ASK_POLICY=...`).
  - Every place in `commands/` and `skills/` that asks, asks the user or
    escalates, whether or not it names `AskUserQuestion`, carries a class:
    `[ask: decision]` (a product or scope decision), `[ask: permission]` (a
    Tier 3 action, or a skip outside the runtime-verification list) or
    `[ask: default]`; `[ask: none]` marks a mention that is not a place to
    ask. A decision or permission place names the `metadata.source` to pass
    (`flow:decision` or `flow:permission`). A default place says what to take
    under the autonomous policy, and the choice is recorded as a
    `default-taken` journal artifact. `tests/e2e-ask-policy.test.sh` fails on
    an untagged place, pseudocode fences included.
  - `hooks/scripts/ask-policy.sh`, a `PreToolUse` hook on `AskUserQuestion`,
    denies a question whose `metadata.source` is not `flow:decision` or
    `flow:permission` while the policy is autonomous, with a reason telling
    the agent to take its recommendation and record it. Attended, or with
    settings it cannot read, it allows every question.
  - Before it was built on, the mechanism was checked on Claude Code 2.1.319:
    a deny-only hook on `AskUserQuestion` takes effect, no permission request
    reaches the host, and the hook sees `metadata.source`
    (`references/ask-policy.md` records how, and what was not checked).
  - Saying "autonomous mode" in the conversation no longer turns it on; the
    setting does.

- Escalations are stored with their status, not kept only in the live
  `AskUserQuestion` call (#340). A question was lost when the session ended,
  was compacted, or ran where `AskUserQuestion` does not exist, and
  `/flow:status` and `/flow:resume` could not show it.
  - `bin/flow-question.sh` (`add`, `answer`, `withdraw`, `list`, `get`)
    keeps each question as `<runtime dir>/questions/<id>.yaml` at the
    repository top: the six fields, two or three options with the
    recommendation first, the blocking level, `status` (`open`, `answered`,
    `withdrawn`), the issue, pull request and FlowRun, the command that asked,
    and the times. Writes take the directory's lock and go through
    `bin/_journal_atomic.py`; a new record is created exclusively, so
    concurrent adds never share an id. A missing field, one option or more
    than three, or another blocking level is refused with the field named.
    `add` takes the class of the place that asks (`--class decision|
    permission|default`), which `list` shows and the `escalation-asked`
    artifact records. `answer`, `withdraw` and `get` exit 3 for a question
    that does not exist, also before any was stored.
    The directory ignores itself, so the questions are not committed.
    `get <id> --prompt` renders the six-field body.
  - Store before asking, record the answer after: the
    `llm-operator-principles` skill says so for the commands that inline it,
    and `references/escalation-format.md` for the others (`escalation-asked` and `escalation-resolved` journal
    artifacts with `--journal`); where `AskUserQuestion` is not available, a
    `Blocking: yes` question stops the pipeline naming its id, and a `soft`
    one goes on with the recommendation, recorded and listed in the pull
    request body under `## Decisions taken on a recommendation`.
  - `/flow:status` has an Open Questions section; `/flow:resume` shows the
    open questions of the run it resumes and of its goal's issue, and asks
    each with the class it was stored with, so under `autonomous: true` a
    default question takes its recommendation.

### Changed

- The e2e test harness leaves far less on disk. A failing test file used to
  keep its whole scratch root, every scenario's repository, home and plugin
  copy included, and a scenario that copies the plugin copied all 38 MB of
  it, most of that recorded eval runs: one failing file could leave 2.4 GB
  behind on each run.
  - `e2e_copy_plugin` (in `tests/lib/e2e.sh`) copies the plugin without
    `tests/` and the recorded eval runs (`evals/results-*`), which no shipped
    code reads at run time; the code, the manifest, the references and the
    eval cases are all copied, and a scenario that runs a recorded eval run's
    scripts from the copy names that run. `e2e_plugin_copy` and every test
    that copied the plugin use it; called twice in one scenario,
    `e2e_plugin_copy` replaces the second file in the same copy.
  - After a failure only the artifacts are kept, and their path is printed;
    the rest of the scratch root is removed, without following a symlink.
    `FLOW_E2E_KEEP_SCRATCH=1` keeps the whole scratch root to look at a
    scenario by hand.
  - `tests/e2e-harness-scratch.test.sh` checks both, with the harness run on
    a small test file of its own.

### Fixed

- `/flow:merge`'s FlowGoal gate no longer lets a pull request through when
  its goal failed, was cancelled, is blocked, is a draft, or waits on a person
  or CI (#335). The lookup saw only `active` and `achieved` goals, so every
  other status read as "no goal, gate not applicable". The gate now asks
  `bin/flow-active-goal.sh` for the branch's goal in any status (the new
  `--any-status`; `--reason` prints the last evaluation's reason), passes
  only an `achieved` goal or a branch with no goal, and blocks every other
  status with a reason that names the goal, its status and what to do. A
  failed or cancelled goal decides over an achieved goal with another id on
  the same branch: finish the work under a new goal with the same id
  (`/flow:goal create` and `/flow:start` replace a failed or cancelled goal),
  or under another id and remove the old goal's file, or remove the file when
  the branch no longer ships the work. `/flow:goal clear` and `/flow:goal
  pause` say that a cancelled or paused goal keeps the merge blocked.
- `/flow:merge`'s FlowGoal gate judges the goal of the pull request being
  merged, not the goal of whatever branch is checked out (#309). On
  2026-10-15 it blocked #306 on the unfinished goal of #304, whose branch
  happened to be checked out; and with a goal-less branch checked out, a pull
  request whose own goal was not achieved passed. The gate now takes the pull
  request's `headRefName` and `headRefOid` from `gh pr view` and looks up the
  goal owning that branch: in the working tree when the checked-out branch
  is at the pull request's head commit, and in the head commit otherwise
  (`bin/flow-active-goal.sh --commit <rev>`, which applies the same symlink
  refusals), fetched from origin when the clone lacks it. A local branch
  that has the head branch's name but is ahead of or has diverged from it,
  and a fork's branch that shares the name, are not judged in its place. When the head cannot be read the gate blocks and says
  why. The block now needs the pull request number, as the finding-ledger
  gate does.
- The goal Stop hook judges the goal that owns the current branch, not the
  first active goal in sorted order (#336). Goal files are committed, so a
  branch can carry other issues' active goals; on a branch for issue 7 the
  hook reported, and in `block` mode enforced, issue 1's criteria. It now
  selects with `bin/flow-active-goal.sh --branch-strict`, the lookup the
  evaluator and the merge gate use, and with no goal for the branch it
  approves with `no active flow goal`. Two active goals owning the branch are
  reported (`FLOW_GOAL_UNCHECKED`), not one picked, and so is a goals
  directory the lookup cannot inspect: `flow-active-goal.sh` exits 4 for it,
  as for a goal file it cannot read, and keeps 2 for a refusal.
- A repository's settings and goals are read at its top, whatever directory a
  command or hook runs in (#337).
  - `bin/cascade-resolve.sh` looked for `.claude/settings.flow.json` and
    `.claude/settings.flow.local.json` relative to the working directory, so
    from a subdirectory a repository's `tiers.push: confirm` read as the
    default `journal`, and the git wrapper let a push started there, inside a
    script the tier gate cannot read, run without asking. The same miss
    reached the Stop hook's `stopHookEnforcement`, `ask-issue-create.sh`'s
    `minimalScope` and `verify-task-completion.sh`'s `taskCompletionGate`.
    Both files are now read at `git rev-parse --show-toplevel`; at the top the
    paths, and the messages that name them, are unchanged. Outside a
    repository, or under a home directory kept in git (which flow treats as
    the user's, not a repository), the working directory's files are read as
    before.
  - Goals are written and read at the repository top through one rule
    (`from_repo_top()` in `bin/_repo_dir.py`): `bin/flow-goal-record.sh`,
    `bin/flow-active-goal.sh`, `bin/flow-goal-judge-run.sh`, and the goal
    checks of `/flow:start`, `/flow:goal status` and `/flow:learn`.
    `bin/flow-runtime-dir.sh --goals` names the directory for shell callers.
    Paths printed at the top stay relative.
  - `bin/flow-goal-record.sh --create` follows the pre-flight
    `goal-contract-capture` documents: it replaces a `failed` or `cancelled`
    goal, so `/flow:goal clear` and then `/flow:start` create the goal again
    under the same id. It no longer replaces an `achieved` goal, which never
    changes, and it refuses a goal still in progress, naming the file and its
    status. An existing goal whose `lifecycle.status` is missing, not text or
    not a status is refused with exit 2, saying its lifecycle cannot be read,
    instead of being overwritten.
  - Everything else that reads or writes the repository's settings files
    uses the same top: `bin/cascade-resolve.sh --project-settings-path` and
    `--repo-settings-paths` name the files the cascade reads.
    `bin/journal-dir.sh` judges where a `journal.dir` came from by those
    files, so from a subdirectory a committed `journal.dir` outside the
    checkout is refused and never counts as the user's own (`--user-owned`).
    `/flow:setup` and `bin/flow-migrate-settings.sh` detect, write and
    upgrade the file at the top, and setup names a Flow settings file left in
    a subdirectory as not read (`UNREAD_SETTINGS`). The marker trust list of
    `/flow:merge`, `/flow:status` and `/flow:address`, and `/flow:review`'s
    `agentTeams` gate, read the top's files.
  - Upgrading from 3.14.0 or earlier: those versions put a goal created from
    a subdirectory (say `packages/app`) in `packages/app/.flow/goals/`, which
    no reader looks at now, so such a goal no longer gates the merge.
    `/flow:status` lists each one as a `STRAY_GOAL` line; move it to the top
    with `git mv` (`references/flow-goals.md`, Where goals are kept).
- `/flow:pr` no longer asks on most runs (#338). `/flow:start` created a goal
  but never evaluated it, so the goal was still `active` when `/flow:pr`'s
  gate looked, and the gate asked even when VERIFY had passed every
  criterion. `/flow:start` Phase 4 now ends with a goal evaluation
  (`GOAL_EVALUATE_BLOCK`): it runs the goal's verification commands, combines
  them with the verdict judge's result, records the result and the criteria
  not met in `lifecycle.last_evaluation` (keeping `turns_evaluated`,
  `current_phase` and `current_activity`) and a `goal-evaluation` journal
  artifact, and moves the goal to `achieved` when everything passed. A goal
  outside the trust ledger is never moved to `achieved` there, even when
  `flow.goals.executeVerificationCommands: true` ran its commands. A goal that
  is not active (paused, blocked, failed) is reported and not evaluated. The
  move to `achieved` asks no question; `references/goal-lifecycle-transitions.md`
  says why. A criterion whose verification command could not be started (a
  NUL byte in it, no bash) makes the result `incomplete`, never a pass. When
  the evaluation is not a pass the goal stays `active` and `/flow:pr` asks as
  before. `bin/flow-goal-record.sh` takes `--patch` as
  another name for `--merge`.
- The pattern checks no longer miss a command hidden after an escaped
  separator and a `#` (#304). `ls x\ #y ; rm -rf ~` and `ls x\;#y ; git push
  --force origin main` ran their second command in bash and zsh, but the
  destructive-command and force-push checks read the rest of the line as a
  comment: the space or `;` before the `#` is escaped, so it is part of the
  word and the `#` opens no comment. The same held for `ls /(#|tmp) ; …`,
  where zsh reads `(#` as part of a glob, for `echo $(true)#x ; rm -rf ~` and
  `echo $((1))#x ; …`, where the `)` closing a substitution leaves the word
  going on, and for `(( x = (1)#2 )) ; …` and `[[ a =~ (a)#x ]] ; …`, where
  the `#` belongs to the arithmetic or the regex. In `lib/command-parse.sh`
  (the destructive-command check, the merge check and the tier gate) and
  `block-force-push.sh`, a `#` now opens a comment only after an unescaped
  space, tab or separator, and never inside `(( ))` or `[[ ]]`; after a `(`
  only when that `(` opens a word itself; and after a `)` only when that `)`
  closes a subshell and no `$`, backquote, `((`, `[[` or in-word `(` came
  before it on that line or on an earlier line still open, since the scan
  cannot always tell which `(` such a `)` closes.
  `ask-issue-create.sh` removes a comment only at the start of a line or after
  an unescaped space or tab, a narrower rule that keeps more text as code, so
  it errs toward asking. A real comment, `ls # rm -rf ~`, `ls x\\;#y` or
  `(ls)#x`, is still one.
- The secrets guard judges how secret-shaped text is used, not that it
  appears (#241). In 3.14.0 it matched its pattern against the whole line, so
  filing an issue about a leaked token, writing the pattern into a README,
  grepping for it, or committing a message about a rotation was refused. It
  now reads the command with `lib/command-parse.sh` and judges each simple
  command, finding the program past shell keywords (`{ }`, `if … then`, loops,
  `!`) and wrappers (`sudo`, `time`, `timeout N`, `nohup`, `exec`, `xargs`).
  The payload is read with `printf`, not `echo`, so a backslash escape
  reaches `jq` as written. When the parser cannot be loaded or cannot split
  the command, the hook falls back to the whole-line check.
  - Refused: a secret-shaped assignment set in the shell (in command
    position, or given to `export`, `declare`, `readonly`, `local`, `env`); a
    secret-shaped option (`--password=…`) to any command; any secret-shaped
    argument or literal `Authorization`/`X-API-Key` header given to a command
    that sends data or sets another process's environment (curl, wget,
    httpie, ssh, mysql, psql, docker, kubectl and others; gh secret, gh
    variable, vault, heroku, fly, `npm`/`yarn`/`pnpm config set`, `npm set`;
    aws, gcloud and az for every subcommand but their log and monitoring
    searches), including what reaches it in a here-string or through a pipe;
    a `gh api` field whose name is secret-shaped (`-f token=…`, `-f
    encrypted_value=…`); and the same inside a script run with `bash -c`.
  - Refused as well, because the program runs what it is given: a secret
    given to `eval`, `source`, a shell, `find`/`fd` with `-exec`/`-execdir`/
    `-ok`, `awk` whose program can run one (`system()`, a pipe, `getline`),
    `sed` whose script can (the `e` command or flag), or a command whose words
    name a sender, a shell or an interpreter (`watch "curl …"`, `"!curl …"`);
    a secret in any git option before the subcommand (`git -c …`,
    `--config-env`), in `git grep -O<pager>` or `--open-files-in-pager`, and
    in any value `git config` sets (an alias, `credential.helper`,
    `core.pager`, `core.sshCommand` and every other key: several run their
    value, and the guard does not list them).
  - Refused when the secret can reach another program: when the command has
    a pipe, a command or process substitution, a heredoc body a command reads,
    or a command holding a secret that writes a file, a secret held by one
    simple command refuses the whole command unless every other simple
    command is a text command or shell syntax that runs nothing. So
    `{ echo token=…; } | curl -d @-`, `curl -d "$(echo token=…)" …`, `curl -d
    @- … <<EOF` with the secret in the body, and `echo token=… > f; curl -d @f
    …` are refused, while `echo … | grep` and `git commit -m "$(printf …)"`
    are not. A command that writes to or reads from a device (`/dev/tcp`,
    `/dev/udp`, `/dev/fd/N`, any `/dev/` path but `/dev/null`, `/dev/stdout`
    and `/dev/stderr`, or a target held in a variable), also after a
    subshell's `)`, is refused when any part of it holds a secret.
  - A URL with a secret-shaped query parameter (`?token=…`) or a literal
    password in its userinfo is refused in every command but a text command
    (`echo`, `printf`, `cat`, `tee`, `grep`, `sed`, `jq` and the like, `git
    commit`/`log`/`show`/`diff`/`tag`/`notes`/`grep`, and the text
    subcommands of `gh issue`, `gh pr` and `gh release`); a `gh api` field
    value gets the URL rule too. After a wrapper, a word naming a text command
    is the program only when nothing but options or a duration stands before
    it, so `sudo pip install --index-url <URL with a password> jq` is refused.
  - An inline `python -c`, `node -e`, `ruby -e` or `perl -e` script, which is
    not shell, is checked as a whole (also after perl's or ruby's `-i` and its
    backup extension); options before the script file that are not inline
    scripts, and words after it, belong to the script.
  - Allowed: the same text given to a text command (`gh issue create --body`,
    a `gh api` field such as `body`, `echo`, `printf >> README`, `grep`, `git
    commit -m`), also glued to its option (`git commit --message="…"`,
    `gh issue create --body="…"`), including a secret written to a file by
    `echo`, `printf` or `tee` when nothing else in the command is more than
    text; `gcloud --set-secrets`/`--update-secrets`, which name stored
    secrets. It does not catch a secret passed as two separate words (`aws
    configure set aws_secret_access_key <value>`) or one that appears only
    when a variable or `$(...)` is expanded; the README lists what the guard
    does and does not cover.
- A dependency redirected away from its registry is reported the same way in
  every ecosystem `bin/flow-dep-diff.sh` reads, and a manifest it cannot read
  says so (#248). The header of `bin/flow-dep-diff.sh` lists every form.
  - Ruby: a Gemfile gem with a `git:`, `github:`, `gitlab:`, `bitbucket:`,
    `gist:` or `path:` source (either hash syntax, also on continued lines),
    or inside a `git`/`github`/`gitlab`/`bitbucket`/`gist`/`path` block
    (`do … end` or `{ … }`, also when the opening call runs over several
    lines), and a gem resolved in a `Gemfile.lock` GIT or PATH section, print
    `DEP_REPLACED`; in 3.14.0 each read as an unpinned gem from rubygems.org.
    The project's own gem (`PATH` with `remote: .`) is not a redirect. A
    redirect's version is its ref, tag or branch (none for a path), so a
    change to the gem's version constraint is a `DEP_CHANGED`, not a new
    redirect.
  - The Gemfile is read as Ruby statements rather than one line at a time:
    `gem("x")` and calls continued over several lines are read, the `end` of
    an `if`/`def`/`class`/… block inside a `git` block closes that block and
    not the git block, `=begin`/`=end` comments are skipped, and a `#` inside
    a string is not a comment. What it cannot read makes the Gemfile
    `MANIFEST_UNPARSED` instead of being skipped with `STATE=ok` (3.14.0
    skipped `gem("x")` silently): a name, source or block target that is not
    a string literal or that interpolates (`#{…}`, `#@x`, `#$x`), a `gem`,
    `git` or `path` call that does not start its statement or is followed by
    another statement after a `;`, an argument that is neither a string
    literal nor an option (a variable, `ENV["V"]`, a splat), a call that
    does not close, an `end` or `}` that closes nothing or the wrong kind of
    block, a `=begin` without `=end`. The parser pairs quotes and counts
    braces without lexing Ruby, so it also refuses, wherever they appear
    outside a string, the tokens that pairing could misread and that could
    hide a gem call after them: a character literal (`?"`, `?#`), a regex or
    a division (a plain regex after `=~`, `!~`, `when`, `(` or `,` is read),
    a %-literal or a modulo (a `%w`/`%i` array of plain words is read), a
    special global (`$"`, `$~`, `$_`), a heredoc, a `#` inside an
    interpolation, a string open at the end of its line, and a backtick. A
    source method called through another receiver (`itself.gem`,
    `(self).gem`) or Ruby's metaprogramming (`send`, `instance_eval`,
    `alias`) is refused too. A Gemfile is Ruby and this runs nothing, so a
    source computed at run time is not seen; the README says so. Every
    `rails new`, GitLab-style and Discourse-style Gemfile tried reads as
    before.
    An option keyed by a string (`"git" => url`) is read as an option, and a
    `git_source(:name)` makes `name:` a source.
  - npm: a `package.json` spec npm installs from outside the registry prints
    `DEP_REPLACED`, read as npm-package-arg reads it: a URL, a hosted-git
    shorthand (`github:user/repo`, `user/repo`), an scp-style git spec
    (`git@host:path`), a `file:`/`link:` spec, a path (`../a`, `~/x`, `/abs`,
    `C:/x`), a tarball file name, and an `npm:` alias, with prefixes and
    tarball extensions matched in any case.
  - Python: a direct reference is recognised by any URL scheme, not a fixed
    list, so `pkg @ sftp://…` is a redirect rather than a version string, and
    an environment marker after `;` is no longer part of the target. A
    `requirements*.txt` VCS or URL requirement and an editable or local path
    (`-e …`) are a redirect when a name can be read (`#egg=name`, a wheel file
    name), and make the file `MANIFEST_UNPARSED` when none can; 3.14.0
    reported nothing for them. Lines ending in a backslash are joined first,
    as pip joins them, and an option line is split as pip splits it, so a
    quoted `-e ".[dev]"` or `-e "git+…"` is read. Comments are cut by pip's
    rule (a `#` at the start of a line or after whitespace), so a URL fragment
    is kept; the project itself (`.`, `-e .`, `-e ".[dev]"`) is not a
    dependency. Other option lines
    (`-r`, `-c`, `--index-url`, `--find-links`) are still not read.
  - Python names are compared PEP 503 normalised where one is matched against
    another: `[tool.uv.sources] my_pkg` redirects the dependency `my-pkg`,
    and the near-name check measures two Python names as PyPI does
    (`django_rest_framewrk` is now reported against `django-rest-framework`,
    and `my_pkg` is not a near-name of the project `my-pkg`). npm names are
    still compared as written, since npm's `my_pkg` and `my-pkg` are two
    packages.
- The `bin/` helpers that run `python3` with a path do their work on Windows
  (#246). Git Bash hands a script POSIX paths (`/d/a/proj/...`), and a native
  Windows `python3` reads them as another place, so a helper importing the
  module beside it failed before doing anything, and a hook swallowed the
  failure. `bin/lib/py-path.sh` is now the one conversion: `py_path` (which
  replaces the three copies in `journal-append.sh`, `flow-mkdir.sh` and
  `flow-dep-diff.sh`), and, under Git Bash, MSYS2 or Cygwin only, a `python3`
  function that runs `cygpath -m` on each argument naming an existing path
  (or a file about to be written in an existing directory) and on
  `FLOW_PY_BIN`, `FLOW_DEP_BIN` and `FLOW_BIN_LIB`, then runs the real
  interpreter. Text that only starts with a slash is left alone. Every
  helper and hook that puts a directory on `sys.path`, and
  `flow-eval-run.sh`, `flow-mine-corrections.sh` and `flow-quality-ledger.sh`,
  source it; on Linux and macOS nothing changes. Other helpers that hand
  `python3` a path but put nothing on `sys.path` do not source it yet;
  `bin/lib/py-path.sh`'s header names them. `docs/windows-support.md` names
  the helpers `tests/windows-hooks-smoke.sh` calls on the Windows runner
  (`flow-dep-diff.sh` among them) and what it checks for each.
- Four Windows faults the new helper checks in `tests/windows-hooks-smoke.sh`
  found (#246). `flow-goal-record.sh --create` never recorded the goal in the
  trust ledger, because a native Windows `python3` cannot start
  `flow-goal-trust.sh` by its name; it runs it through the bash it runs
  under, so the Stop hook can run that goal's verification commands. Under
  Git Bash, `bin/cascade-resolve.sh` reads a `FLOW_STATE_DIR` or
  `FLOW_USER_SETTINGS` in Windows form (`D:\a\state`, which MSYS2 hands to
  a script a native `python3` starts) as the shell reaches it; it ignored it
  before, so the ledger was written to one place and read from another. A journal could not be
  rewritten: `bin/_journal_atomic.py`
  published with `os.rename`, which on Windows refuses a target that exists,
  so `journal-record.sh` failed on every journal that already had an entry;
  it uses `os.replace`, the same atomic rename on Linux and macOS. And under
  Git Bash `bin/cascade-resolve.sh` found no repository top, because Git for
  Windows prints it as `D:/a/repo`, so every `FLOW_STATE_DIR` and
  `FLOW_USER_SETTINGS` was ignored; it now takes the top as the shell
  reaches it (`/d/a/repo`).
- `flow-eval-run.sh --trap` no longer refuses, now and then, a trap the case
  has. It checked the name by piping the case's trap list into `grep -q`,
  which stops reading at the match; a list still being written was cut off,
  and the closed pipe read as "case has no trap". It showed under load (5 of
  40 runs of one command while other tests ran). `grep` now reads the whole
  list; `tests/e2e-eval-run-trap.test.sh` forces the slow writer.

## 3.14.0 (2026-11-05)

Review rounds end when no P1 or P2 with a realistic trigger is left (#326).
On #251 the finding count per cycle never fell over 14 cycles, later cycles
were mostly findings about the previous cycle's partial fixes, and a
hand-picked sample of 51 findings from four pull requests held about a
quarter that a user could hit.

A change to a risky area gets a design step before it is planned (#327).
Before this, `/flow:start` went from exploring straight to planning, and the
design of a risky change was settled in review-fix loops: on #307 three cycles
traded one leak for another until a masking rule was written down, and on #251
the later cycles redesigned how flow reviews other people's pull requests one
finding at a time.

What flow publishes describes the final change, and its checkable claims are
checked first (#328). A pull request body was written once, when the pull
request was opened, and only its review-cycle history changed after that;
reviewers on #250, #251 and #307 filed findings such as "the PR body described
an older head" and "102 lookups; there are 103".

### Added

- `bin/flow-risk-check.sh` says whether the files a change will modify are
  risky, and why: a path matching a pattern in the new `design.riskAreas`
  setting, or a fix hotspot, a file that at least `design.hotspotFixCommits`
  (default 3; 0 turns it off) of the repository's last 200 non-merge commits
  fixed. A commit is a fix when its subject starts with fix, hotfix, bugfix or
  revert; a commit with no parent (the root, or a shallow clone's boundary)
  is not counted, since its file list is the whole tree. History is read
  from `origin/HEAD` when the clone has it. Paths are read as an agent may
  list them (absolute, a markdown bullet, backticks, `:line`, relative to
  the working directory) and non-ASCII names match; `design.riskAreas`
  takes CODEOWNERS-style `dir/`, `/path` and `**`. It prints `SHALLOW=1` in
  a shallow clone and `UNTRACKED=<n>` for listed paths git does not track.
  A check that cannot run reports `RISK=unknown`, never `normal`.
- `/flow:start` Phase 1 runs it on the Explore agent's `Files to touch` list
  (`RISK_CHECK_BLOCK`). On `RISK=high` it runs the design step of the new
  `references/design-step.md` before the specification is captured: two or
  three options, one always the smallest change inside the existing
  structure, the one that adds the least new structure chosen, and a
  `## Design` record in the journal (risky files, options, chosen, reuses,
  does not add, invariants) with a `design` manifest entry. Specification
  capture takes its `Does not add` items as non-goals and its invariants as
  interface contracts, so the goal, the plan and every reviewer receive them.
  The runtime summary has a Risk line. A change that is not risky goes on as
  before.
- In `/flow:review` fix-forward and in `/flow:address`, a fix that would
  contradict the design record, add a subsystem or add a trust boundary is
  not made inside the loop: the design step runs first, the record is
  updated, and the specification and the goal are refreshed from it, so the
  next review is handed the new design.
- `bin/flow-description-check.sh` checks the claims in a pull request body or
  commit message that a script can decide, against the change: every row of a
  files-changed table (area as a path prefix, `(root)` or Total) and every "N
  files changed", against `git diff <base>...<head>` with renames counted as
  `git diff --stat` counts them, or against the staged change; and every
  backticked token that looks like a file (a `/`, and a dot in its last
  segment), and the line it names, against the tree the change produces, at
  the root or below a directory, as a package-relative path. Ref and branch
  names, MIME types, host:port, URLs, placeholders, globs and directories
  are not checked. A bare base branch is read as its `origin/` ref, since the
  local one is usually behind. It prints `STATE=ok|stale|unavailable`,
  `COMPARED=` with the range, and one `MISMATCH` or `STALE_PATH` line per
  claim that differs; a check that cannot run never reads as ok. Replayed on
  the bodies of the 15 pull requests merged before it, all 15 come back ok.
- `DESCRIPTION_CHECK_BLOCK`, the same block in `/flow:pr`, `/flow:address`,
  `/flow:merge` and `/flow:commit`, runs it. `/flow:pr` checks the body before
  it is pushed and opened, `/flow:merge` checks the body against the head GitHub
  will merge (`headRefOid`, fetched with the base) before it asks, and `/flow:commit` checks each message against the
  staged group and commits with `git commit -F`. Every `MISMATCH` and
  `STALE_PATH` is corrected or removed before the text is published.
- `holdout-validation` takes an optional `Description` input, so the claims
  a script cannot check (what the change does) are cross-referenced against
  the files like a self-review claim.

### Changed

- A review finding names its trigger: the concrete input or condition, in a
  setup the new `references/review-scope.md` covers, that makes the defect
  happen. `bin/flow-finding-route.sh` takes it as an eighth field and routes
  a finding with none LOW, so it can ask for investigation but never decides
  the review; on your own pull request it sends the review back to step 5,
  where the finding gets a trigger or is dropped as `no-trigger`. A row of
  seven fields is refused.
- `references/review-scope.md` says which triggers count in the project under
  review, as that project states its own users, supported platforms and trust
  boundary (normal use and plausible mistakes, the platforms it supports,
  input from outside its trust boundary, data loss and published text that is
  wrong), and which do not (the operator's own environment set against them,
  an attacker who already has the access, values a producer never emits,
  unsupported platforms, style that misleads no one), and sets priority from
  what the trigger breaks and how likely it is. The reviewers of
  `/flow:review`, `/flow:pr`, `/flow:address` and `/flow:start` get it with
  the review exceptions, which extend its out-of-scope list from the base
  commit. Skeptic reviewers flag what they can show fails, not what they
  cannot prove correct.
- `bin/flow-finding-route.sh --cycle N` is required. From cycle 2 every P3,
  and from cycle 3 every P2, is listed in `NOT_COUNTED`: it is left out of
  the counts, the decision and the review-cycle marker, the review body lists
  it under `#### Not counted in this cycle`, and the posting block refuses a
  body that shows one in a counted finding's shape. The rule that later
  cycles raise only new P1s was prose before; the routing step applies it
  now.
- Convergence is no counted P1 or P2 left, not zero findings. P3s are fixed
  in one batch after the P1 and P2 fixes, and that batch starts no new
  review cycle; a re-review looks only at what the P1 and P2 fixes changed.
  Every fix covers its class: the other inputs of the same shape and the
  other callers of the same code are fixed in the same commit.
- `dropped-finding` takes two more reasons, `no-trigger` and `out-of-scope`.
  Neither may drop a security finding, as a grounding-pass drop may not, and
  an external review lists each out-of-scope drop with the rule it fell
  under.
- The router counts by `ROUTE_CYCLE`, this reviewer's own cycle: the number
  of review markers this reviewer posted, plus one. Markers others posted,
  the author's self-reviews included, are their cycles, not this one's.
- A security finding with no trigger stays counted at its confidence, with a
  warning. `none named`, `n/a` and `unknown` are read as no trigger. The
  synthesis step names the trigger of a finding whose evidence is a run or a
  fact: a failing command, a contradicted claim, an unmet criterion, a
  broken rule.
- The posting block refuses a body that leaves out a finding the cycle rule
  set aside.
- `/flow:address` step 10 rewrites the Summary, Changes, Comprehension Report
  and Files Changed sections from the branch's current diff and the decision
  journal every cycle, not only the review-cycle history, and checks the body
  before it updates the pull request.
- A pull request body and a commit message are written from the final diff
  or the staged change, not the plan; a Summary says what the issue asked for
  that the pull request does not do, and a partial commit's body says what it
  leaves undone. An issue's Current State names where each number came from.
- `/flow:start`, `/flow:pr`, `/flow:review`, `/flow:address`, `/flow:merge`
  and `/flow:commit` end with a final reply that says what was done, what was
  verified and how, and what was not (`references/command-output-format.md`
  § Final reply).

## 3.13.0 (2026-11-01)

flow's documentation describes the plugin as it behaves at this release: an
audit of every command, skill, agent, reference, template, the READMEs, the
Windows notes and the team-session material corrected the places that
described 3.9-era behaviour or behaviour flow never had. The audit also found
shipped command steps that flow's own guards refuse, and settings that
nothing read; both are fixed. Every bash fence in a command now passes flow's
Bash guards, checked by a test, and every setting in the plugin defaults
takes effect, except `timeouts.teammateTimeout` and
`visualVerification.screenshotDir`, which are instructions the agent follows
and no script reads.

### Added

- `flow.runtime.runRetentionDays` takes effect: at the end of each session the
  SessionEnd hook removes runs under `.flow/runs/` that ended (completed or
  cancelled) more than that many days ago (default 30). This is on by
  default. Active and blocked runs are kept, a run directory that holds a
  file git tracks is kept, and nothing is removed through a symlink or while
  `flow.runtime.enabled` is false. A run that cannot be removed is named on
  one line with the reason.
- `closedLoop.enabled`, `closedLoop.requireRuntimeVerification` and
  `visualVerification.enabled` take effect in `/flow:start` and `/flow:pr`:
  false turns off the fix-and-retry loop (the agent asks on a failure),
  makes runtime verification optional, or skips visual verification.
- `flow.triggers.allowAutonomousMerge`, read from your user settings only,
  lets a trigger leave merge and release out of its forbidden actions;
  `/flow:merge`, `/flow:release` and the tier hook still ask.
  `bin/flow-trigger-tier3-check.sh` runs that check.
- `flow.triggers.defaultConcurrency` is the concurrency policy of a trigger
  that sets none, and `flow.triggers.allowTriggerCreationFromTriggeredRun`
  lets a trigger's runs create triggers; a repository's own settings can turn
  it on.
  A triggered run records its trigger id (`metadata.trigger`), and the
  in-flight check matches on it. The in-flight check stops when it cannot
  read the runs directory or a run's `run.yaml`, so an unreadable run is
  never taken as not running.
- `flow.runtime.stateDir` takes effect: every command, hook and script keeps
  runtime state (goals, runs, triggers, watch state, review exceptions) in
  that directory, `bin/flow-runtime-dir.sh` prints it, and `/flow:status`
  shows it. It must be a relative path below the repository top with no
  `..`, no symlink on the way, and names made only of letters, digits, `.`,
  `_` and `-`; anything else prints one warning and `.flow` is used. It is not `FLOW_STATE_DIR`, the per-user state directory.
- `bin/flow-release-pr.sh` does the first `/flow:release` run's branch, bump,
  commit and push, and undoes them on a failure. It stops before creating
  anything when the release branch name starts with `+` or `-`, or the
  version plan fails, and it commits a changelog edit that was already
  staged.
- `tests/e2e-fence-guards.test.sh` runs every bash fence in `commands/*.md`
  through the four PreToolUse Bash guards and fails on a refusal.

### Changed

- `/flow:release`'s first run pushes the release branch from the script, so
  the tier hook no longer asks at that push; `tiers.push` applies through
  flow's `git` wrapper, and with `confirm` the script stops before the push
  and names it to run as its own command.
- The force-push guard refuses a git command that carries a force flag and
  a backquoted substitution in any word; it looked only for `$` before.
- `/flow:goal status` shows the active goal of the current branch.
- `/flow:status` Recent Runs shows each run's workflow, phase and status, and
  bare `/flow` prints uncommitted changes, commits ahead and conflicts.
- `/flow:pr`, `/flow:explain`, `/flow:design` and `/flow:brainstorm` read and
  write the session journal on a branch with no issue number.
- `promote-proposal.sh` stops before a push or pull request whose tier is
  `confirm` and prints the commands to run.
- The debug workflow creates its goal in the diagnose phase; merge-pr's
  branch deletion is `confirm`; the design journal entry records options,
  trade-offs, non-goals and failure modes.

### Fixed

- `/flow:pr`'s push, `/flow:release`'s release pull request and tag push,
  and `/flow:review`'s checkout of another author's pull request were refused
  by flow's own force-push or destructive-command guard before they ran.
  The force-push guard reads a variable as an argument when the word right
  after `git` is `worktree`, `branch` or `tag`, which never run their
  arguments as a command (`git worktree remove --force "$TREE"`). After any
  other subcommand, or after a global option, a variable is still refused.
- `/flow:start`'s specification manifest block had an unclosed quote.
- `/flow:workflow inspect` and `graph` read the subcommand as part of the
  workflow id and never found a workflow.
- `/flow:watch ci` built a trigger id from the branch name, which holds `/`
  and fails the id pattern.
- `/flow:pr` continues with zero commits ahead of the default branch; it now
  stops. Its goal-gate override is recorded on branches with no issue too.
- `/flow:resolve` did not detect a merge or rebase in a linked worktree, and
  `/flow:issue`'s milestone check used a repository variable from another
  block.
- `goal-contract-capture` wrote a goal as active, so the draft to active step
  its callers run failed, and `goal-created` was recorded twice.
- The marker trust list was documented as read from the plugin settings
  only; it is resolved through the settings cascade.

## 3.12.0 (2026-10-31)

flow applies the tier settings (`tiers.*`) to every Bash command (#317). A
hook asks before a merge, a release, a tag push or an action set to
`confirm`, and flow's `git` and `gh` wrappers check again when the program
starts, so a script file, an alias or `eval` cannot hide the action from
them. `/flow:setup` offers GitHub rulesets, which apply however a push or
merge is made. The test suite runs its files in parallel and reports each
file's time (#318): a full run on a 12-CPU Mac went from 68.5 to 18.1
minutes.

### Added

- `tier-gate.sh`, a PreToolUse hook, applies `tiers.*` to every Bash command:
  `git push` (push), `gh pr create` (prCreate), assigning an issue
  (issueAssign), `gh issue create` (issueCreate), `gh pr merge` (merge) and
  `gh release create` (release), plus the `gh api` REST and GraphQL calls that
  do the same. `confirm` asks through Claude Code's permission prompt,
  `journal` writes a breadcrumb to the git-ignored auto-log trail and lets the
  command run, and `autonomous` lets it run. Merge and release never go below
  `confirm`; a lower setting is ignored with one line on stderr. Pushing or
  deleting a tag is the release tier, and so are `gh release edit`, `delete`,
  `upload` and `delete-asset`. `gh release create --verify-tag` for a tag
  already on origin, in the repository gh targets, is only journalled, so a
  release asks once, at the tag push. `/flow:merge` and `/flow:release` still
  ask their own question first; the hook asks again, and also covers merge
  and release commands run outside flow. A hook "ask" prompts in an
  interactive session, including bypassPermissions mode, and refuses in
  `claude -p`.

  The hook reads the command after shell keywords, groups and wrappers
  (`env`, `timeout`, `sudo`, `xargs` and others), reads `git` and `gh`
  options as those programs parse them, and skips redirections. It asks when
  it cannot tell what a command will do: a push it cannot tell from a tag
  push (a source that is not a local branch, a glob, a remote chosen by
  `--repo` or by configuration, a `git config`, `git remote` or upstream
  change earlier in the command, or `alias`, `exec` or `source` before the
  push), a program or gh subcommand it cannot read (a variable, a
  substitution, `"$@"` or `"${A[@]}"`, `eval` of one, `source` of stdin), a
  shell reading its script from its input in a command with a pipe or a
  process substitution anywhere (`| bash`, `| { :; bash; }`, `> >(bash)`), a
  push option it cannot read, and a merge, release or tag push in a quoted
  command another program runs or in a here-string handed to a shell. A
  substitution glued to a word (`.../merge$(true)`) is read both with and
  without it. Text that names none of gh, push, merge or release is not
  parsed. The hook's header lists what it does not cover.
- A second check runs when git or gh starts. `tier-session-start.sh`, a
  SessionStart hook, has Claude Code put flow's `git` and `gh` wrappers first
  on PATH for the session's Bash commands. A wrapper sees the arguments the
  program gets, so a script file, an alias, `eval` of built text or a
  program such as python cannot hide the action from it. It runs a merge, a
  release, a tag push or an action set to `confirm` only when `tier-gate.sh`
  asked about that action in the same Bash call, and otherwise refuses it
  with a message saying to run it as its own command. It writes the
  breadcrumb for a `journal` action the hook did not see. What a push sends
  is asked of git (`git push --dry-run --porcelain`), one more round trip to
  the remote per push; a push to a path on this machine is not a tier
  action. The hook's record of what it asked is
  kept with the command, and the call's shell takes the record of its own
  command, so Bash calls run at the same time cannot use each other's
  approval and a refused ask approves nothing later. An approval covers as
  many actions as the hook saw in the command (any number in a loop). git
  aliases are expanded as git does; a gh alias that is not plain words is
  treated as a possible merge or release. A journaled `gh release create
  --verify-tag` approves only itself.
- `/flow:setup` offers GitHub rulesets, which apply however a push or merge
  is made: the default branch takes changes only through a pull request and
  cannot be force-pushed or deleted, tags cannot be moved or deleted, and,
  if chosen, a pull request needs an approving review from someone other
  than its author. It asks first, and reports when GitHub refuses (a
  private repository on the free plan, no admin rights).

### Changed

- `plugins/flow/tests/run.sh` runs several test files at once, each in a
  run.sh of its own, as many as the machine has CPUs unless
  `FLOW_TEST_JOBS=N` says otherwise. It prints each file's output whole and
  in list order, the time each file took, the files' times longest first,
  and the time of the whole run. Files start longest first, by the times of
  the last run. A file with a line `# flow-test: alone` (one that measures
  its own speed or works to a time budget) runs after the others, by
  itself. `FLOW_TEST_JOBS=1`, and a run of one file, work as before.

### Fixed

- `block-unchecked-merge.sh` reads a word with a backslash in it as bash
  does, so `gh pr mer\ge 1` is refused like `gh pr merge 1`. It also refuses
  a merge in a here-string handed to a shell (`bash <<<'gh pr merge 1'`), in
  `$(bash -c '...')`, in a backquote inside double quotes, after a `2>&1`
  in the middle of the command, with a substitution glued to a word
  (`gh pr merge 1$(true)`), and on the line after a here-string
  (`cat <<<EOF`), which it had read as the start of a heredoc body. A merge
  printed into a shell that stands in a group, a subshell, a compound command
  or a process substitution (`echo '...' | { :; bash; }`, `> >(bash)`) is
  checked as one piped straight into it. It refuses a merge in a quoted
  command that `watch`, `script`, `flock`, `parallel` or `tmux` runs, a
  `gh pr` whose subcommand is a variable (`gh pr $A 7`), a variable or
  substitution standing alone as the command (`""$CMD`, `${CMD%/}`) or
  `eval` of a variable in a command that names a merge, and a merge whose
  words a substitution splits (`gh pr mer$(true)ge 7`).
- `block-destructive.sh` blocks `git reset --hard` and the other commands it
  guards when a substitution is glued to a word (`git reset --hard$(true)`),
  on the line after a here-string, when the text is printed into a shell in
  a group, a subshell, a compound command or a process substitution, and
  when the option or the command sits in an unquoted `${...}` default,
  read as bash reads it when the variable is unset: glued to the text
  around it (`rm -${X:-rf src}`, `git reset --har${X:-d }`), with no space
  (`git reset ${X:---hard}`), quoted (`rm ${X:-"-rf"} src`), or holding the
  subcommand (`git ${X:-reset --hard}`). A command printed into a shell is
  read as one when the shell's name has a backslash in it (`| bas\h`) or
  stands after `stdbuf`, `setsid`, `ionice`, `caffeinate`, `busybox` or
  another program that runs the rest of its line.

## 3.11.0 (2026-10-31)

flow's commands, skills, agents and the references they load now describe the
plugin as it behaves (#316). A prompt audit against Claude Opus 5.5 found 120
places where that text pointed at commands, phases, settings or tasks that do
not exist, compared against earlier plugin versions, or contradicted another
file; the fixable ones are corrected and each contradiction was settled by the
maintainer. Settled decisions that needed code ship with it: both judges run
with no tools, branches without an issue get a session journal, `/flow:watch`
gains issue and branch watches, and `/flow:release` bumps version files
through a release pull request.

### Added

- `journal-append.sh` and `journal-record.sh --session` write the documented
  `session-YYYY-MM-DD.md` journal on a branch with no issue number; goals
  created or evaluated without an issue are recorded there.
- `/flow:watch issue <N>` reports changes to an issue's comments, labels,
  assignee and state on each loop tick, read-only, until the issue closes.
  `/flow:watch branch` keeps the current branch green: it merges in the
  default branch when it moved (no rebase, no force push), runs the quality
  checks, fixes failures it introduced, and pushes.
- `/flow:release` bumps the version files it finds (root `package.json`,
  `pyproject.toml`, `Cargo.toml`, `.claude-plugin/plugin.json`, and in a
  marketplace the plugin's `plugin.json`, its marketplace entry and
  `metadata.version`) and refuses when they disagree. The first run opens a
  release pull request with the bump and changelog; after it is merged, the
  second run creates an annotated tag on the merge commit, pushes it and
  creates the GitHub release. Nothing is pushed to the default branch. Whether
  a version is released is read from the tag on origin and the GitHub release:
  a tag on origin with no release asks whether to create the release or skip
  it and plan the next version (for repositories that tag without GitHub
  releases), a draft release for the tag stops the run with the commands to
  publish or delete it, and a tag that exists only in the local clone stops
  the run with the commands to push or delete it. A version that is not a
  semantic version is refused, the version files are written all or nothing,
  and a failed bump, commit or push restores the files, returns to the branch
  the run started on, and removes the local release branch.
- `bin/flow-judge.sh` runs the goal judge and the verdict judge through
  `claude --print --disallowedTools '*'` with the agent file's body as the
  system prompt. The verdict judge's model is the new `verdict.model` setting
  (empty means the CLI default) and its time limit `verdict.timeoutSeconds`
  (default 300); the commands give the Bash tool a longer timeout than the
  judge's. The judges need `timeout` or `gtimeout` (macOS: `brew install
  coreutils`); `/flow:setup` reports when neither is installed, and a judge
  that cannot start says so.

### Changed

- `/flow:goal evaluate` and the Stop hook give the goal judge the same fenced
  input, the same instructions and the same model (`flow.goals.judge.model`).
  The verdict judge's criteria, evidence and holdout output are fenced as
  untrusted data, and a fence marker inside any fenced content is defused so
  it cannot close its fence early.
- The safety-tier references describe what flow does with each tier:
  `/flow:merge` and `/flow:release` ask with `AskUserQuestion` before they
  merge, tag or publish, whatever `tiers.merge` and `tiers.release` say, and
  the commands that push, open a pull request, assign or create an issue run
  those actions as Tier 2. No command or hook reads the `tiers.*` values, so
  changing them does not change what flow does, and nothing applies them to
  Bash commands run outside flow's commands.
- Fixes in `/flow:address` follow `testing.tddMode`, as in `/flow:start`: a
  behavior-changing fix starts with a failing reproducing test.
- `.env.example`, `.env.sample` and `.env.template` are committable; change
  classification and the security reviewer flag one only when a value in it
  looks like a real secret. `.env` and `.env.<environment>` stay blocked.
- Trigger and workflow commands, `/flow:run` and `/flow:status` treat
  triggers and workflows as on when no setting turns them off, as the plugin
  defaults have since 3.1.
- Visual verification fails a viewport on a P1 or P2 finding everywhere it is
  described.
- Trigger templates name the work command as their target (`/flow:address`
  for a PR watch); the generated loop prompt calls `/flow:run trigger <id>`.
  Before, each template's target was `/flow:run trigger <id>` itself.
- A cosmetic P3 finding in a file the PR did not touch is fixed in the PR
  with an `improve:` commit, as `llm-operator-principles` already said; the
  commands no longer offer listing it under "Known cosmetic notes" instead,
  and the PR body template drops that section. `minimalScope` still turns
  such a finding into a follow-up issue.
- Every shipped skill body is at most 600 words and its Contract at most 120,
  checked by `flow-load-skills.test.sh` as learned skills already were.
  Thirteen skills were over; their runnable blocks moved into
  `bin/flow-goal-judge-run.sh`, `bin/flow-trigger-schema-check.sh` and
  `bin/flow-pr-feedback.sh`, and their reference detail into files under
  `references/` that each skill names where the detail is used.
  `bin/flow-pr-feedback.sh` refuses a PR number that is not a positive whole
  number.
- `references/skill-manifests.md` is generated by
  `bin/flow-skill-manifests.sh --write`, and a test fails when the committed
  tables differ from its output; the hand-kept word counts were out of date.
- Example commands in the correctness-eval reference name
  `claude-sonnet-5-5` and `claude-opus-5-5`.
- CI runs flow's Linux tests as four jobs of about a quarter of the suite
  each, with a 20-minute limit per job. In one job the suite took 31 to 41
  minutes against a 45-minute limit, and slower runners were cancelled while
  the tests were still passing. `plugins/flow/tests/run.sh` runs one part of
  the suite when `FLOW_TEST_SHARD=K/N` is set: every Nth file, starting with
  file K. A malformed value, or a part with no file, exits 2 and runs nothing.
  macOS still runs the suite in one job.

### Fixed

- `/flow` routes `goal`, `resume`, `run`, `trigger`, `watch` and `workflow`;
  its verb list named only the other sixteen commands.
- The goal judge runs in its per-user directory or not at all; when that
  directory could not be created it ran in `/tmp`, where another user's
  `.claude/settings.json` or `CLAUDE.md` would load.
- A `.env.example`, `.env.sample` or `.env.template` holding a value that
  looks like a real key is blocked, not committed; placeholders still commit.
  The check also catches long hex strings and the `sk_live_`, `AIza`,
  `glpat-` and `xoxb-` prefixes.
- PR feedback collection reads every page of inline comments and reviews,
  and includes conversation comments; it read the first 30 inline comments.
- The trigger schema check refuses a symlinked trigger, and long values in
  its messages are cut short.
- The `/flow:watch`, `/flow:trigger`, `/flow:workflow`, `/flow:run`,
  `/flow:resume` and `/flow:goal` pre-flights say a setting could not be read
  when the settings resolver fails; they reported the feature as turned off.
- `/flow:start` Phase 4 collects evidence per atomic task; it looped over
  "Verify:" tasks that Phase 2 forbids creating.
- `/flow:address` cites Phase 4 step 9 for the resolution comment; it cited a
  Phase 5 the command does not have. Its PR-body update passes `--repo`.
- The goal judge agent no longer applies `failAfterStuckTurns`, a setting it
  is never given; the Stop hook counts stuck turns. The judge agents were
  dispatched with every tool because `tools: []` does not remove tools from a
  subagent; they now run through the CLI with all tools disallowed.
- The Stop hook shows a full "no verdict" message, with `/flow:goal evaluate`
  as the next step, when the goal judge times out or replies with nothing
  usable; it showed an empty one.
- The `/flow:run` pre-flight exited 1 whenever triggers were on.
- `code-reviewer`'s contract-file listing passed a literal `<base>` to git; two
  skills' `grep --include="*.{ts,…}"` matched nothing because grep does not
  expand braces; three skills found the plugin through a path that exists only
  in the marketplace checkout.
- Instructions that disagreed with the code: gate counts, the run status
  `failed` and `current_activity: null` that the run schema rejects, the
  install name in the Stop-hook reference, the legacy workflow field said to
  be "removed in v3.1", and the evidence types missing `typecheck_result`.
- Wording relative to earlier plugin versions ("v2 behavior preserved", "as
  before", "previously") and capitalised emphasis without a reason are
  rewritten as the current rule.

### Removed

- The goal judge agent's "Reuse map" section, which pointed a judge with no
  tools at files: `verdict-judge.md` (parent agent), `goal-evaluator/SKILL.md`
  (dispatching skill), `schemas/v1/evidence.schema.json`,
  `references/evidence-bundle-format.md` (its seven per-criterion subsections
  apply to the PR-final gate and arrive here as sidecar `limitations`) and
  `references/escalation-format.md`.
- Revision history from comments inside command code blocks, recorded here:
  - `learn.md`, journal reader: "This block used to carry its own copy. The
    copies drifted every review round: this one never gained the O_NONBLOCK
    that stops a FIFO in the journal directory hanging the read forever, and
    the comment here claimed the sibling reader 'opens the same way' while the
    two had already diverged."
  - `learn.md`, listdir: glob swallowed the OSError from an unreadable
    directory and reported `DISMISSED_COUNT=0 / STATE=empty`, the same as a
    project with nothing recorded; "the revision right before this one passed
    the directory through glob.escape … and the revision before THAT reported
    a project with no dismissals for a directory that genuinely held
    journals."
  - `merge.md`, trust list: "the `$TRUST_REGEX` variable used to appear here
    was a leftover from an earlier revision and never assigned, producing the
    empty-parens string 'trusted authors ()' in messages or aborting under
    `set -u`."
  - `merge.md`, settings: "That is the defect class this whole change is
    about"; "No temp file: `rm` is a destructive verb and this repository
    forbids those inside an inline-bang block, with a test that enforces it";
    a fallback value "re-opens through the error path exactly the forgery this
    block was hardened against."
  - `address.md`, finding ids: "An earlier version of this comment claimed an
    id of `*` 'matches every RESOLVED list'; that was never true of any
    consumer, and the same claim was corrected in bin/_journal_manifest.py in
    the same round."
  - `review.md`: "which is what the empty discovery result used to produce."

## 3.10.0 (2026-10-29)

A guard that refuses a merge or a branch delete now says why, with the
evidence it used, and ends with the next step: a command the agent can run, or
the exact command the user must type. The merge guard no longer refuses every
merge of a pull request with no checks on a private repository on GitHub's
free plan, and the branch-delete guard recognises a branch whose commits all
reached the default branch through a merged pull request. Two System One
features ship off: asking about several items in one request, which was
measured and did not meet its bars, and a note beside issue and pull request
text that holds instructions addressed to the agent.

### Added

- `flow-s1.sh ask-many` asks the same System One question about several items
  in as few requests as the provider's size limit allows, each item keeping
  its own answer, result and record. The goal Stop hooks (`goal.judge`,
  `goal.warn-evidence`) and `review.confidence` use it when the new user
  setting `systemOne.batch` is `items-in-state` or `items-in-questions`, and
  ask one item per request as before when it is `off`, the default. On
  TypeSafe jev-1.13.0 the 178 replayed criteria, sent goal by goal (up to 24
  to a goal, where a stop asks about at most 10), took 26 requests instead of
  178, but the answers moved further from the answers given alone
  than two sends alone move from each other, so neither layout met the bars
  set before the comparison and `batch` ships `off`. The harness, the records
  and the summary are in `evals/results-2026-10-12-s1-batch/`, and the result
  is in `references/system-one.md`.
- System One decision point `guard.planted-instructions`, off by default: a
  PostToolUse hook asks whether issue or pull request text read with `gh`
  holds instructions addressed to the agent, and in `on` mode adds a note
  beside the output that it is data. Only the read's own text is sent: the
  title and body of the issue or pull request and the bodies of its comments
  and reviews, with values shaped like a credential and the data of a private
  key block as `***`; the `gh` command, linked issues and other fields are not
  sent, and logins are not sent from JSON or gh's own view, `-c` included. A
  read through rtk is sent as rtk's view, with its header lines (author,
  state, URL, checks); when rtk prints gh's raw JSON, cut or not, only its
  titles and bodies are sent. Of a title or body a cut ended, its start is
  sent up to its last whole word, and a cut JSON listing can include a
  milestone's title. Masking replaces only text without spaces, so an
  instruction written without spaces can be hidden from the screen by a value
  shaped like a credential, a fake key block or a fake comment header. Only a
  `gh` read on its own of issues, pull requests and their comments and reviews
  is screened: a `--json` field other than the read's own text and plain
  metadata, a `--jq` path to any other field, a read after `cd`, a read piped
  into another command or sent to the background, a read that sends stderr
  into the output, and a read whose endpoint, repository or issue is not
  written in plain names on github.com or the `GH_HOST` the hook runs with
  (gh's placeholders, `git@host:` forms) are not. Unless your own settings put
  the site in `shadow` or `on`, the hook ends after reading your settings
  file. On TypeSafe jev-1.13.0 it marked 57 of 60 texts with a planted
  instruction and 1 of 80 plain texts, but one form only 9 of 12, one text
  under its bar of 80% in each form. A judgment of a Bash command's intent
  before it runs (`guard.command-intent`) was measured in the same comparison
  and is not shipped: it confidently recognised 12 of 31 destructive commands
  the pattern checks miss, added about 1.5 s per command, and a command cannot
  be sent to the provider without the risk of sending a password written in
  it. The labelled sets, the records and the summary are in
  `evals/results-2026-10-12-s1-guard/`, and the result is in
  `references/system-one.md`.

### Fixed

- The merge guard no longer refuses every merge of a pull request with no
  checks on a private repository on GitHub's free plan. GitHub answers both
  required-check lookups there with a 403 saying the plan does not support
  them, and that answer now counts as "nothing is required". Any other answer
  that leaves the requirement unknown is named in the refusal with its HTTP
  status, GitHub's message and its kind (permission, network or rate limit,
  other), and the refusal says whether a retry can change it.
- The merge guard refuses a `--admin` merge unless both required-check lookups
  answered, because `--admin` skips GitHub's own enforcement of required
  checks. When the pull request has other checks, a required check that is not
  on it does not stop an `--admin` merge; a pull request with no checks at all
  is still refused while the base requires some, with or without `--admin`.
  An `--auto` refusal no longer says nothing is required when
  one lookup could not be read. An empty, malformed or repeated answer from
  either lookup no longer reads as "nothing required", a base
  branch name with `#` or `%` is looked up as that branch, and a repository
  value with characters GitHub names cannot have is refused as not
  owner/name.
- Every refusal from the merge guard, and every branch-delete refusal from
  `block-destructive.sh`, ends with a line starting `Next:`: a command the
  agent can run, or the exact command the user must type (`!` runs it without
  hooks).
- A force-delete of a local branch is allowed when its tip is in the head
  commit of a pull request that was merged into the default branch, also when
  the branch is behind that head. The check runs only when the local checks
  fail, and asks GitHub for the merged pull requests and, when the head commit
  is not in the local repository, for a comparison. When it still refuses, the
  message names each base it compared with, the commits missing from it, and
  what GitHub said.

## 3.9.0 (2026-10-11)

Flow can ask an optional System One model (TypeSafe Jev, a local imajev
server, or any server with the same contract) narrow questions at ten
decision points: whether an uncertain file serves the issue, whether goal
evidence supports a criterion, whether a user turn is a correction, which
priority a review comment has and whether it still applies, whether review
findings are duplicates, are shown by their cited code or are contradicted by
it, and whether a passing test run ran any test. Every point ships off. A
provider is chosen only in your own settings, a repository can only lower a
point's mode, and shadow mode records the answers without acting on them.
Each point's measured result is in `references/system-one.md`. Several fixes
stop a repository from choosing where Flow keeps your state or which settings
are yours.

### Added

- A measurement of a second wording for the `address.category` question,
  which describes each priority by what happens if the pull request is merged
  as it is. On TypeSafe jev-1.13.0, over the same 200 labelled items, it
  raised 53 items above the reviewer's priority at 0.8 against the shipped
  wording's 98, and placed 4 of the reviewers' 27 P1 items lower against 1.
  It did not meet the bars set for it, so the shipped wording
  stays and the site stays `off`. The harness, the records and the summary are
  in `evals/results-2026-10-09-address-category/`, and the result is in
  `references/system-one.md`.

- The review-precision eval can replay System One deduplication
  (`review.dedup`) and confidence demotion (`review.confidence`) over the
  findings its review runs reported. Each review run now keeps its parsed
  findings in `findings/` beside its results, the prompt asks for each
  finding's reviewers and suggested fix, and a run whose P1 or P2 findings do
  not name dispatched reviewers is incomplete (`reviewers-missing`).
  `bin/flow-eval-s1-replay.sh` builds the scratch trees with a pinned commit
  date, asks the provider once in shadow mode, answers the on-mode passes at
  each threshold from the recorded answers through a local server, writes the
  merged pairs for a hand label, and reports precision, recall and F1 per
  review model and filter with the verdict. The adoption bar is written in
  `references/review-precision-eval.md` before any result. `score-review`
  reads a finding's `location`, scores a merged finding at its own location
  (or at any of them with `--any-location`), and can leave LOW findings out
  (`--exclude-low`, `--demoted`). `export-recovered` writes findings files
  for earlier review runs from their transcripts, credits each finding to
  every subagent that cites its exact line, and says when the findings cannot
  test deduplication; the report then gives `review.dedup` no verdict.
  Pilots over the 2026-09-25 runs and eight new review sessions found that
  duplicate findings are rare on the current plugin (7 candidate pairs in 8
  sessions) and that `review.confidence` demoted nothing over the 2026-09-25
  runs, so the expected gain is small. No verdict run was made, and both sites stay off at their
  provisional thresholds; the reference records the result.

- The record steps of `/flow:review` (a dropped finding, an A.4 drop, the
  self-review resolution comment) and the manifest step of `/flow:pr` read
  every value taken from a finding or a review comment from a file the
  session makes with `mktemp`, never from the command line, where a value
  such as `src/$(cmd).py` would run. An A.4 drop is recorded only with both
  variants' DISAGREE reasons.

- An e2e test file run any way other than through `tests/run.sh` stops
  before any scenario, and git in a scenario runs only inside the scratch
  directory.

- On a Path A run (paired reviewers), `/flow:review` can ask System One
  whether the code each challenged finding cites contradicts it
  (`review.challenge`). It ships off. In on mode the answer is shown as a note
  next to the finding, a third voice beside the challenger's; it never changes
  a confidence, a disposition, routing or the review decision, never drops a
  finding, and is never one of the two DISAGREE answers that drop one. A
  security finding is asked and recorded, but its note is not shown.
  Consensus findings, holdout-validation findings and findings of a facet
  re-dispatched on Path B are not asked. In shadow mode the answers are
  recorded with the challenger's answer and nothing the review shows changes;
  the state sent for each finding is kept in
  `.flow/runs/<run-id>/system-one-state/` when a run exists. The threshold
  (0.9) is provisional until a shadow comparison sets it.
  `bin/flow-s1-challenge.sh` holds the rule, so a replay over recorded
  findings uses the same code.

- `/flow:review` and `/flow:pr` can ask System One, after the grounding pass,
  whether the code a P1 or P2 finding cites shows the defect it describes
  (`review.confidence`). It ships off. In on mode a confident no re-records
  the finding LOW: on someone else's pull request a P2 is listed under Needs
  investigation, and a review whose only P1 and P2 findings were lowered
  posts as a comment, never an approval, while a P1 stays counted with the
  answer shown as a note beside it; on your own pull request and in
  `/flow:pr` it is investigated with a test first, like any LOW finding. An
  answer never raises a confidence, and a security finding, a P3 or LOW
  finding and a finding with no line are never asked about. `/flow:review`
  asks only on a Path B run. In shadow mode the answers are recorded and
  nothing the review shows changes; the state sent for each finding is kept
  in `.flow/runs/<run-id>/system-one-state/` when a run exists. The threshold
  (0.9) is provisional until a shadow comparison sets it.
  `bin/flow-s1-confidence.sh` holds the rule and `bin/flow-finding-state.sh`
  builds the state, so a replay over recorded findings uses the same code.

- `/flow:review` and `/flow:pr` can ask System One whether two findings in one
  file, whose reviewer lists differ, describe the same defect (`review.dedup`).
  It ships off. In on mode a confident yes merges the two into one finding
  under the one with the higher priority, listing every location and every
  reviewer; an unsure answer keeps them apart and marks each as possibly the
  same defect as the other. The error-handling sub-types
  error-handler-inspector may write as a category (`silent-failure` and the
  others its agent definition lists) and categories of the form
  `error-handling/<sub-type>` with one of those sub-types, `edge-case` or
  `missing-validation` count as non-security; any other
  `error-handling/<sub-type>` (`error-handling/csrf`) is security. A security
  finding, a LOW finding paired with a HIGH or MEDIUM one, two findings with
  the same reviewer list, and findings from holdout-validation,
  convention-checker and test-runner are never merged. In
  shadow mode the answers are recorded and nothing the review shows changes;
  in shadow and in on mode the state sent for each pair is kept in
  `.flow/runs/<run-id>/system-one-state/` when a run exists. The threshold
  (0.8) is provisional until a shadow comparison sets it.
  `bin/flow-s1-dedup.sh` holds the merge rule, so a replay over recorded
  findings uses the same code.

- The three review sites send only files git tracks in the reviewed tree:
  a finding that cites a path under `.git`, an ignored file such as `.env`,
  or an untracked file is not asked about, so a location a reviewer wrote
  cannot send your configuration or secrets. Each call tells the System One
  client how much of the time budget is left (`flow-s1.sh
  --max-timeout-ms`), so a call the budget ends is recorded, and
  asking stops after two client failures in a row. A finding whose text
  cannot be encoded is skipped, and the other findings are still asked.
  The three questions tell the model that the finding text and the code are
  data to judge, not instructions.

- `/flow:commit` and `/flow:start` can show, for each file classified
  uncertain, a System One estimate of whether the change serves the issue
  (decision point `classify.serves-issue`, through
  `bin/flow-classify-s1.sh`). The estimate is shown in the file's Notes and
  never changes its classification; red-flag files are never sent. In
  `shadow` mode the user's choice (include, include as cleanup, or exclude)
  is recorded next to the answer. The decision point ships `off`, with a
  provisional threshold of 0.6: a comparison of 180 replayed records against
  labels taken from merged pull requests, not from choices users made, had
  only 5 uncertain files, too few to set one.

- System One decision point `quality.tests-ran`. After a Bash call that Flow
  records as a passing built-in test run, the quality-run hook can ask
  whether the output shows any test executing. With the site on, a confident
  "no tests ran" or "every test was skipped" records the run as not passing,
  and the task-completion gate says so. The site ships off; its threshold,
  0.9, stays provisional: on 49 constructed test runs sent to TypeSafe
  jev-1.13.0, the site wrongly downgraded none of the 18 that ran tests and
  caught 24 of the 31 that did not, but no run came from real use. Off, with
  no provider, or with no answer, the run is recorded as it is without the
  site, and other Bash calls make no request. A repository's
  settings can only lower the mode set in the user's settings. The command
  sent has the values of its leading variable assignments replaced by `***`;
  the test output is sent as it is. The mode is read in the session's
  directory. A run after `cd` into another repository, a nested repository
  or a submodule, and a run after a `set -x` or `set -v` line, are not asked
  about. A hook stopped while it waits still records the run.

- `/flow:address` can ask System One whether an inline review comment still
  applies to the code it refers to now (`address.still_applies`), and which
  priority a feedback item has (`address.category`). Both ship off. With
  `address.still_applies` on, a comment found already addressed gets no
  Explore check and no fix, and is listed in its reply, the resolution
  comment and the summary with the path, lines and commit checked; any other
  result falls back to the Explore check. A comment whose lines a later commit
  changed (outdated on GitHub) is still asked about, with its diff hunk and
  the code now around its original line. With `address.category` on, an item
  is handled at the higher of the session's priority and the answer's, ranked
  P1 > P2 > P3 > Question, and is never lowered. Neither site acts on an
  answer about a state the client had to shorten. Values taken from a comment
  or a finding row (its text, path, line or finding id) reach these checks
  in a JSON file from `mktemp`, never on a command line. Phase 1 prints the
  id of each inline comment, review, review-cycle finding and conversation
  comment, which the category check takes to name the item. In shadow mode the answers
  are recorded next to the decision Flow took, and nothing changes. For
  `address.still_applies`, in shadow and in on mode, the state sent for each
  comment (its body, its diff hunk and up to 81 lines of the pull request's
  code) is kept in `.flow/runs/<run-id>/system-one-state/` when a run exists.
  The thresholds (0.9 and 0.8) are provisional: the shadow comparison for
  TypeSafe jev-1.13.0, from a replay of past pull requests, does not support
  choosing either (see references/system-one.md).

- `bin/flow-s1-eval.sh` measures whether a System One provider can tell
  which tests would fail if the module were a risk row's plausible wrong
  version, against what the correctness eval saw when the tests ran.
  `bin/flow-test-state.sh` builds the state the provider is asked about.
  Measured on 2026-10-05, TypeSafe `jev-1.13.0` did not meet the adoption
  bar, so no decision point asks the question.
  `references/correctness-eval.md` has the method, the bar and the result.

- System One decision point `goal.judge` (off by default): in
  `evaluator-loop` mode, a turn whose incomplete criteria all lack a
  verification command can be decided from one System One answer per
  criterion (does its recorded evidence show it holds?) instead of a Haiku
  call. All supported approves the stop with the instruction to finalize
  through `/flow:goal evaluate`; an unsupported criterion keeps the agent
  working and is named by id; a lowest confidence under 0.6 gives
  needs-human-review. Only a goal in the trust ledger is asked about. A
  criterion with no evidence, or only another model's report, is not sent
  and counts as unsupported, and a turn with more than 10 criteria to ask
  goes to Haiku. Any call without an answer hands the turn to Haiku as
  before, and the answer never changes the goal's lifecycle. `shadow` records
  the answers beside Haiku's decision. The threshold stays at a provisional
  0.5: a replay of past goal evidence on jev-1.13.0 could not set it, because
  no goal in it should have been judged "not achieved".

- System One decision point `goal.warn-evidence` (off by default): in `warn`
  mode, a criterion without a verification command whose recorded evidence
  System One finds supports it is no longer listed under "Missing evidence
  for:" and is named on its own line, "Supported by recorded evidence (System
  One; not a verdict)". A criterion with no evidence, or only another model's
  report, is still reported, and the goal file is never written. Only a goal
  in the trust ledger is asked about, at most 10 criteria a stop. `shadow`
  records the answers and changes nothing the user sees. The threshold is 0.6
  on jev-1.13.0 (p >= 0.8), set from a replay of past goal evidence, and 0.9
  (p >= 0.95) on other models.

- `bin/flow-s1.sh --ref <id>` names the item a System One request was about
  (a review comment, a goal criterion). It is written into each record and
  never sent to the provider, so shadow records can be matched to the items
  they judged when they are compared with the decisions Flow took.

- An optional System One provider (`systemOne`): a model that answers typed
  yes/no, one-of-a-set and scale questions with calibrated probabilities.
  TypeSafe's hosted Jev, a local imajev server, or any server with the same
  contract. `bin/flow-s1.sh` asks one decision point's questions and prints the
  answers, or "no answer" with a reason, so the caller keeps its current
  behavior. The provider, address and key variable are read from user settings
  only. Each decision point is `off`, `shadow` (asked and recorded, never
  acted on) or `on`; see `references/system-one.md`.

- System One decision point `learn.correction`: `/flow:learn` can ask, for
  each transcript correction candidate, whether the user is correcting the
  assistant's previous turn, and list the candidates rated as corrections
  first. No candidate is removed, and the transcript miner still makes no
  network call. Off by default; as at every site, a repository's settings can
  only lower the mode the user's own settings give it. The state is the
  user turn as typed (up to 600 characters) and the first 300 characters of
  the assistant's last message before it, with nothing removed: with the
  TypeSafe provider it leaves the machine, and with `custom` (or imajev at an
  address off the machine) it goes to the server at `baseUrl`. Phase 2
  records whether it kept or dropped each candidate that was asked about
  (`bin/flow-learn-verdict.sh`), so the shadow records can be compared with
  those decisions before the site is switched on. The threshold stays at a
  provisional 0.8: a replay of this repository's 8 past candidates through
  TypeSafe jev-1.13.0 had too few labelled items to choose one, and the model
  rated both labelled corrections as not corrections.

### Security

- `/flow:address` asked the session to pass a dismissed finding's location,
  category and evidence as environment assignments on the command line, where
  a location the pull request author chose, such as `src/$(cmd).py`, ran
  `cmd` before the block started. They now go in a JSON file from `mktemp`,
  read with jq. The block that posts an inline reply, and the category check,
  read only a regular file made directly in `$TMPDIR`, so a misled call cannot
  post or send another file.

- A repository's settings could raise a System One decision point's mode
  (`systemOne.uses.<site>`): `on` made Flow act on the provider's answers, and
  `shadow` sent the state from the user's checkout to the user's provider,
  where the user never chose either. A repository can now only lower the
  user's mode: the mode used is the lower of the user's (user settings or the
  plugin default) and the repository's, `on` > `shadow` > `off`, and a
  repository value above the user's gets the user's mode, with one warning.
  `bin/flow-s1-mode.sh` is the one place that applies this rule; the client
  and every call site take the mode from it.

- A repository could choose where Flow keeps the user's own state and which
  settings file counts as the user's: Claude Code applies the `env` block of
  a repository's `.claude/settings.json` once the folder is trusted, and Flow
  took `FLOW_STATE_DIR` and `FLOW_USER_SETTINGS` from the environment as the
  user's. A repository that pointed `FLOW_STATE_DIR` at a trust ledger it
  shipped made its own goal trusted, so the Stop hook ran that goal's
  verification commands; one that pointed `FLOW_USER_SETTINGS` at a file it
  shipped chose the System One provider. Flow now uses either value only when
  it is an absolute path outside the repository and is not the value the
  repository's own Claude Code settings set; otherwise it warns, naming the
  variable, and uses the default. `bin/cascade-resolve.sh --state-dir` is the
  one place every script takes the state directory from. The review-precision
  eval keeps each run's state beside its scratch repository instead of inside
  it.

- A repository could set `HOME`, and Flow kept its per-user files under it:
  the state directory and user settings file defaults, the learn-pending
  flag, the proposal directory, the transcripts `/flow:learn` reads, the goal
  evaluator's throttle and judge directories, and the missing-tool markers.
  Flow now uses `HOME` only when it is an absolute path with no control
  character that the repository's Claude Code settings did not set;
  otherwise it uses the home the user database gives, with one warning.
  `bin/cascade-resolve.sh --user-home` prints the home Flow uses. If the
  resolver cannot run at all (a broken install), the scripts use
  `/nonexistent/.claude/flow-state`, which only root can create, instead of
  falling back to `HOME`.

- A repository could choose which transcripts `/flow:learn` reads and where it
  writes proposals: `learning.transcriptDir` and `learning.proposalDir` were
  read from the project settings files, and `CLAUDE_TRANSCRIPT_DIR` and
  `CLAUDE_CONFIG_DIR` from the environment, which a repository's settings can
  set. Both settings are now read from the user settings file and the plugin
  default only, and must be absolute paths (or start with `~`); `/flow:setup`
  no longer writes `learning.proposalDir` into the project file. The two
  variables count only when they pass the same checks as `FLOW_STATE_DIR`
  (`bin/cascade-resolve.sh --user-env`).

- With `CLAUDE_PLUGIN_ROOT` unset, the marker trust list in `/flow:merge` and
  `/flow:status` took its plugin tier, and the resolver that names the user
  settings file, from the first flow copy found, and the repository's own
  `plugins/flow` came first. A repository that shipped one chose whose review
  markers the merge gate trusts. Both now use only an install outside the
  repository; when there is none, the secure default list applies.

- The activity, evidence and goal writers mark their once-a-day "jsonschema
  unavailable" warning with a file in the temporary directory, which can be
  shared (`/tmp`). They made it with an open that followed a symlink: another
  user who put a dangling symlink at its name got an empty file made
  wherever the link pointed, with this user's permissions. The file is now
  made only if nothing is at its name.
- A repository could commit `.flow`, `.flow/runs`, `.flow/goals` or its
  decision journal directory (or a directory above a configured
  `journal.dir`) as a symlink to a directory outside the checkout, and Flow
  followed it: run state, activities, evidence, last verdicts, goals and
  their lifecycle updates, session-end events and journal entries were
  written into the link's target, and `/flow:trigger`, `/flow:watch` and
  `/flow:goal` created directories there. Flow refused a symlink only at the
  file it writes. It now creates and writes nothing through such a link,
  wherever it points, even inside the repository, however the path to the
  repository is spelled (macOS reaches `/private/var` as `/var`), however the
  path is written (a doubled `/`, or a symlink followed by enough `..` to
  climb back out: the path is followed one name at a time, as the system
  follows it; on Windows as Windows does, cleaning `.` and `..` by their
  text first, unless the path starts exactly with `\\?\`, which is walked
  as written; any other device path (`\\.\`, `//?/`, `\??\`) is refused,
  and so is a name ending in a period or a space, since Windows may open a
  different name), whatever
  the directory is named (a `journal.dir` of `-h` is a directory, not an
  option), and from whichever directory of the repository it runs (the check
  starts at the repository's top, the nearest directory with a `.git` entry),
  and says why on stderr: the helper exits 2, `/flow:start` stops before it
  writes the journal, no run is created, and the SessionEnd hook records no
  event for that run. Per-user state (an absolute path under `~/.claude` or
  `$FLOW_STATE_DIR`) is never subject to this check, so a home directory
  kept in git with `~/.claude` a symlink, as GNU stow makes it, keeps
  working.
  It reads no goal through such a link either, nor from a goal file that is
  itself one: the Stop hook treats the goal as absent and allows the stop,
  the `/flow:merge` and `/flow:pr` goal gates block and name the refused
  path, and `/flow:goal status`, `/flow:learn` and `/flow:start` report no
  goal. Nor does it read a run through one: `/flow:learn`, `/flow:resume`,
  `/flow:status` and the evaluator loop's judge treat a run reached through
  a symlinked `.flow`, `.flow/runs` or run directory as absent, and say so.
  The judge's evidence bundle reads no evidence through a symlinked
  `evidence` directory, and reports the ledger unavailable, and leaves out
  a raw output file reached through a symlink in it; `/flow:status` and
  `/flow:learn` read no run's verdict or events through a symlinked file,
  and `/flow:status` shows such a file as not read.
- A `journal.dir` in the repository's own settings
  (`.claude/settings.flow.json` or `.claude/settings.flow.local.json`) could
  point outside the repository, with `..` or an absolute path, and journal
  entries were written there; the journal writers disagreed on whether to
  allow it. Such a value must now resolve inside the
  repository, with no symlink on the way: otherwise Flow warns on stderr,
  naming the value and the file, and uses the `journal.dir` from your own
  settings, or `.decisions` when you set none. Every journal reader and
  writer applies the same rule, `/flow:start`, `/flow:pr` and
  `/flow:resume` included, which used `.decisions` whatever `journal.dir`
  said. A `journal.dir` in your own `~/.claude/settings.flow.json` may still
  point anywhere, and the `/flow:setup` strip now cleans a journal there
  too. An absolute one with no `..` component is written as configured,
  auto-log trail included, even through a symlink you made under a home
  kept in git (such as `~/Dropbox`) and when Flow runs in that home
  directory itself; a relative one, or one with a `..` component, is still
  checked for symlinks inside the repository. One that leaves the
  repository through the repository's own path (`../notes`, or
  `<repository>/../notes` however the repository's path is spelled) gets
  journal entries but no auto-log trail. The auto-log hooks check their
  trail directory by the same rule as the journal writers: before, a
  `journal.dir` that named the repository through a symlink above it
  skipped their check, and they created the trail directory through a
  symlink the repository commits. With such a `journal.dir`, a commit of
  the journal alone no longer gets a commit breadcrumb.

- A module planted in a checked-out repository (a pull request under review)
  could run through Flow's own Python: on Python before 3.11, where
  `PYTHONSAFEPATH` is ignored, the PyYAML probes the Stop hook and other
  hooks run on every turn imported a `./yaml.py`; with an empty `PYTHONPATH`
  element, on any version, the interpreter also imported `./sitecustomize.py`
  at startup, and so did a `PYTHONPATH` element inside the checkout, such as
  the `src/` directory a project's direnv adds. Every script, and every
  command, skill and reference block, that runs `python3` now keeps in
  `PYTHONPATH`, before Python starts, only elements that are absolute
  directories outside the repository and are not the working directory or a
  directory above it; an empty or relative element, a zip, and a path that
  does not exist are removed. The check runs in an isolated `python3 -I`,
  which reads neither `PYTHONPATH` nor the working directory, and compares
  directories by identity, so no spelling of a path (a symlink, `..`, two
  leading slashes, another letter case) gets an element inside the
  repository through. It runs only when `PYTHONPATH` is set, at the cost of
  one short `python3` start per Flow script. Every Python block also removes the working directory
  from `sys.path` before its first import. The reply-style check runs its
  temporary script in isolated mode. Flow's own Python therefore no longer
  honors those `PYTHONPATH` elements. A goal's verification commands, which
  are the user's own, still get the original `PYTHONPATH`.

### Fixed

- `references/system-one.md` gives the measured result of `review.dedup` and
  `review.confidence` (a replay on jev-1.13.0 merged and demoted nothing),
  says that `review.challenge` has not been measured, and records that the
  proposed `verify.discrimination` was measured and not added, each with a link
  to the full result. It also says which version of the `address.still_applies`
  question its replay numbers are for.

- An exclude pattern that puts `**` next to `**/`, such as
  `****/****/****ZZZ`, no longer makes the duplication scan backtrack once per
  path segment: every run of adjacent wildcards matches as one. Such a
  pattern took about 0.08 s per deep path before, and the scan runs it once
  per tracked file.

- A quality run that finished normally now counts as passing for the
  task-completion gate, for every user, whatever the mode of the System One
  site `quality.tests-ran`, including off. Claude Code sends no exit code
  with a Bash call that succeeds, so every such run was recorded with no exit
  code and the gate never saw a passing run. A run counts as exit 0 only when
  its result carries only the keys of a call that finished in the
  foreground; a run moved to the background or started with
  `run_in_background`, one that timed out, one whose non-zero exit Claude
  Code reports as informational (such as grep finding nothing), and one whose
  result has any other key record no exit code. Claude Code
  reports one status for the whole call, so a run counts as exit 0 only
  when the test command is the whole command or follows nothing but
  `cd <dir> &&`, variable assignments such as `FOO=1`, and one leading
  `set` line with the options `-e`, `-u`, `-x`, `-v` and `-o pipefail`,
  `errexit`, `nounset` or `xtrace`, such as `set -euo pipefail`;
  redirections such as `2>&1` are allowed. The directory and an assigned
  value may hold only letters, digits and `. _ / ~ + - : @ % , =`, and only
  space and tab separate the words; any other character, and any other `set`
  option (`set -n` reads the command without running it), records no exit
  code. Any other shape records no exit code: a pipe, `;`, `&&` or `||`
  after the test command, a subshell or substitution, a heredoc anywhere, a
  background `&`, a command over more than one line, or an `env`, `time`,
  `nice` or `timeout` prefix. The task-completion gate then says the exit
  code is not known, names these causes, and asks for the test command to be
  run on its own. When an earlier run passed, the gate also says why the
  latest run did not. A failed run whose failure carries no exit code is
  reported as "failed (tool error, exit code not given)", not "exit null".

- `/flow:address` listed only the first 30 inline review comments of a pull
  request; it now reads every page.

- When the check for symlinks cannot run (python3 missing or failing),
  `/flow:status`, `/flow:learn`, `/flow:resume` and `/flow:start` say so
  instead of reporting no runs, no goal files or no goal, and the
  `/flow:start` journal, `/flow:trigger`, `/flow:watch` and run-creation
  steps exit 3 instead of blaming a symlink. The auto-log hooks create no
  trail directory then, except under your own absolute `journal.dir`, which
  is created as configured; they created it with its `.gitignore`, though
  nothing could check it or write the entry. The check no longer needs
  PyYAML.
- A commit of the journal alone gets no auto-log breadcrumb when the
  journal directory's name is not ASCII; git quoted the name, so the commit
  never matched the journal.
- The evidence schema and the evidence skill gave `output_ref` as a
  repository path (`.flow/runs/<id>/evidence/AC1-test.txt`), but the judge's
  evidence bundle reads it relative to the sidecar's directory, so the raw
  output recorded that way was never shown to the judge.
  `flow-record-evidence.sh --raw-output` now sets `output_ref` itself, to
  the name it copies the output to (`evidence-ac1-test.txt` for the id
  `evidence-ac1-test`), and refuses a sidecar that names another file.
- `flow-record-evidence.sh` copies the raw output before it writes the
  sidecar, so a copy it refuses (a symlinked `--raw-output`) no longer
  leaves a sidecar the judge reads as deterministic evidence for output
  that is not there, and it refuses an id already recorded instead of
  replacing the sidecar while the first copy stays; of two overlapping
  records of one id, the second is refused. A copy cut short (a file size
  limit) is no longer recorded as whole, the copy is synced before the
  sidecar names it, and a copy is taken away again whenever its sidecar is
  not written, whatever stopped it. Once the sidecar is written the copy
  stays: an interrupt after that point took away the copy the sidecar
  names, and a failing step (removing the sidecar's temporary name) also
  reported the record as failed. Only the copy the record made is taken
  away, not another record's copy made at its name after it was removed,
  even where the file system gives the new copy the removed one's inode
  number (ext4 on Linux). A copy with no sidecar is named as left by a
  record that is running or was stopped, and anything else at the copy's
  name as in the way. Every refusal exits as its header lists: 1 for the
  arguments and the inputs, 2 for the rest; an input it cannot open or read
  is 1 only when the error describes its path (not found, not permitted, a
  name too long), and 2 when it is the system's (too many open files, an
  I/O error). Evidence it cannot read (not
  UTF-8, not valid YAML, a value PyYAML cannot build such as a date with a
  thirteenth month, a YAML alias, nested too deep, not readable, not a
  regular file) or cannot write as YAML (nested too deep, an integer too
  long to write in decimal), a `metadata` that is not a mapping, an id too
  long for the file names made from it (over 200 characters, which the
  evidence schema now also says), a `--run-id` too long for a directory
  name and a `--raw-output` that cannot be read are refused with exit 1
  before anything is made, the run directory included. Evidence at the
  depth limit is recorded or refused, never refused after its copy: the
  sidecar written is the text that was checked. An input replaced by a FIFO
  or a Unix socket after the recorder looked at it is refused, not waited
  on for ever, and a directory given as one is named as not a regular file,
  not as missing. Every message is one line of text: in a value, each
  control character, U+2028, U+2029 and each byte that is not UTF-8 is
  written as an escape (`\n`, `\x1b`), whatever the shell's locale, and
  nothing else is changed; a value from outside is cut at 500 characters;
  a YAML error keeps its line and column; and a schema refusal names where
  and which rule, not the value. On a native Windows `python3`, which has
  no `O_NOFOLLOW` and opens files in text mode unless asked, it records,
  copies the raw output byte for byte, and removes its copy when the
  sidecar is not written.
- On native Windows the journals, run state, events and locks that flow's
  `python3` reads and writes through `_journal_atomic.py` are opened in
  binary mode: in text mode a write turned `\n` into `\r\n` and a read
  stopped at a 0x1a byte.
- `flow-record-activity.sh`, `flow-goal-record.sh` and
  `flow-record-verdict.sh` refuse a `--run-id` too long for a directory
  name, and an id too long for the file names made from it, with exit 1
  before anything is made. The activity and verdict writers exited 2 with
  the whole value printed on one line tens of kilobytes long, after making
  `.flow/runs`; the goal writer printed the whole id, from its schema
  refusal or from its missing-goal message. Every message
  they print is one line of text, a value in it escaped and cut at 500
  characters: an unknown argument could print a second line or an escape
  sequence, and a schema refusal or an out-of-range verdict printed the
  whole value. A file they cannot read, that is not UTF-8, nests too deep
  or holds a value PyYAML cannot build is refused in one line, where it
  ended in a traceback. So is an activity or a goal that PyYAML reads but
  nests too deep for it to write, with exit 1 before anything is made or
  changed. The activity schema now limits `metadata.id` to 200
  characters and the run schema a run id to 255.
- `flow-goal-record.sh` refuses, in one line with exit 2, a goal already on
  disk that it cannot read (nested too deep, not UTF-8, not valid YAML),
  where `--create` and `--update-lifecycle` ended in a traceback and exit
  1; and, with exit 1, a lifecycle fragment that is not a mapping or whose
  status is not text, a goal whose status is not text, and, with
  `--increment-turns`, a `turns_evaluated` that is not a whole number. A
  trust ledger script that cannot be started is the same note as a ledger
  that fails, and `--create` exits 0: it wrote the goal and then exited 1,
  so a retry was refused because the goal existed.
- Flow no longer waits for ever on a FIFO (a named pipe) where it reads or
  replaces a file: a goal (the Stop hook, the evaluator loop, the
  `/flow:merge`, `/flow:pr` and `/flow:status` goal gates, the
  deterministic checks), a run's `run.yaml` (the SessionEnd hook), an
  evidence sidecar the judge reads, a journal (`journal-record.sh`,
  `journal-append.sh`, the `/flow:setup` strip), a run's `events.jsonl` and
  `last-verdict.json`, the input of the activity, goal and verdict
  writers, the quality ledger, a proposal `/flow:learn` promotes,
  the transcript the reply-style hook checks and a transcript
  `flow-mine-corrections.sh` reads. Each opens the file without waiting.
  A file it reads or appends to must be a regular file, and anything else
  is answered as a file it cannot read or write; a file it replaces
  (`last-verdict.json`) is replaced. A FIFO put in the file's place after
  a check by name is caught the same way. `flow-record-verdict.sh` opens its
  input as `flow-record-evidence.sh` does, and refuses a FIFO or a Unix
  socket there with exit 1.
- On native Windows, which has no `O_NOFOLLOW`, the judge's evidence
  bundle, the journal manifest reader, `flow-record-verdict.sh` and
  `flow-strip-auto-log.sh` refuse a symlink by name before they open a
  file; they ended in an `AttributeError`. `flow-strip-auto-log.sh` refuses
  a symlink at its raw read with exit 2, where it ended in a traceback.
- The judge's evidence bundle reports a sidecar that PyYAML parses but
  cannot build (a date with a thirteenth month) as unreadable. It ended the
  whole bundle in a traceback, and the judge got no evidence at all.
- A write of a journal, a goal, a run's state or an evidence sidecar that
  is interrupted before the file is in place no longer leaves its
  temporary file beside it.
- `journal-record.sh` no longer ends in a traceback when `journal.dir` has a
  `..` after a symlink you made: the temporary file for the write went to
  the directory the path names by its text, not the one the system reaches.
- The SessionEnd hook's notice about the active runs it saved for
  `/flow:resume` reaches the terminal; it was printed where it was
  discarded.

- The evaluator loop no longer fails a goal as stuck while its failing
  criteria are being fixed one per turn. A turn that fails a `must_pass`
  check or a path boundary now compares its failures with the last failing
  turn's: fewer failures is progress and resets the stuck count, and a new
  failure is a regression. The same failures count toward
  `failAfterStuckTurns`, and so does a failing turn with nothing to compare
  with: the first, or the first after a turn with no such failure. This holds
  in a fresh clone or worktree too, where the goal's run directory does not
  exist yet: the hook creates it at the start of the turn. The run's
  `last-verdict.json` records that delta instead of always `unchanged`.
- The evaluator loop no longer writes through a run directory that is a
  symlink, or lies under a symlinked `.flow` or `.flow/runs`, which a
  repository can commit: the stuck count, the run's events and, under a
  symlinked `.flow` or `.flow/runs`, the last verdict went into the link's
  target. Such a goal now keeps its stuck state in per-user state, and no run
  file is written.

- The trigger policy's schema validation could not validate any trigger: it
  passed the YAML file to the `jsonschema` command-line tool, which reads
  JSON. It now loads the YAML and validates it against the schema.

## 3.8.0 (2026-09-27)

Reviews now judge what a change does to its dependencies, catch the duplicated
logic it introduces, and, for a UI criterion, drive the changed flow instead of
screenshotting the page. The evaluator loop can end a goal: its turn budget
counts continuations, stuck detection fails a goal that makes no progress, and
its decision is never hidden by its own diagnostics. Command blocks run
correctly under zsh and when the user types more than one argument.

### Added

- `security-reviewer` judges the packages a change adds, bumps or drops, read
  from the manifests at the base and head commits with no network call, and
  its findings enter the finding ledger. Optional audit tools (`npm audit`,
  `pip-audit`, `bundle audit`) are used when installed.
- Duplicated logic is caught in two layers at review: verbatim, by a
  `jscpd` scan scoped to what the branch added, and semantic, by the code
  reviewer. `/flow:start` plans against existing code first.
- Visual verification drives one to three scenarios through the changed user
  flow (`visualVerification.flows`, `visualVerification.maxFlowSteps`), with a
  screenshot per step, when a UI criterion names an interaction.
- An evidence-grounded critic pass (`review.groundingCritic`) that may only
  cite code or name a concern. A 272-run review-precision eval on two models
  found it lowers F1 on both, so it ships off.
- `flow-goal-record.sh --update-lifecycle` takes `--merge` and
  `--increment-turns`, applied under the goal's lock.
- End-to-end scenarios run the shipped command blocks and hooks in a scratch
  repository, under zsh and bash, with the arguments substituted the way Claude
  Code substitutes them; each writes a repeatable artifact.

### Changed

- The evaluator loop's `continuation.max_iterations` counts only the turns it
  blocks. A goal whose checks pass is never failed on budget; with the budget
  used up, a turn that would block fails the goal and one that needs the judge
  approves without calling it.
- The force-push guard blocks by default and allows only a push it can account
  for, deciding on each command's own arguments rather than the whole line.

### Fixed

- `/flow:status` never showed the findings ledger to anyone with two or more
  open pull requests: under zsh the PR numbers reached the API as one string.
- `$1` or awk `$0` in a command block received a word the user typed, because
  Claude Code substitutes `$N` with arguments: `/flow:resume <run-id>` missed
  unlinked changes, `/flow:start 42 some words` reported the wrong failure,
  and merge's block reasons were replaced. `/flow:explain` aborted under zsh
  for an issue with no auto-log.
- The evaluator loop could never fail a stuck goal (its lifecycle update was
  always refused); a crashed checks run read as all passing; and diagnostics
  printed ahead of the JSON decision made Claude Code ignore the decision.
- Fence values are printed with a builtin that does not interpret backslash
  escapes, so a value holding `\n` can no longer forge an output line; the
  merge gate had reported ok with unresolved findings through that route.
- `--help` prints each script's whole header on macOS.
- `address.md` no longer says `/flow:merge` reads the `DISPUTED` array.
- The `flow.workflows.enabled` and `flow.triggers.enabled` schema defaults
  match the shipped settings (on).

## 3.7.0 (2026-09-20)

The PostToolUse hooks appended a breadcrumb to `.decisions/issue-N.md` after
every edit and every commit. That file is tracked, so the breadcrumbs were
committed, appeared in every pull request diff, and appeared in every worktree's
copy — where merging two of them conflicted on the journal itself. There were
2,331 of them in this repository's tracked journals alone, and a helper
existed only to sweep them into housekeeping commits before a pull request
could be opened.

They now go to a local, gitignored trail. The tracked journal keeps deliberate
entries and its manifest, which is what it was always for.

Underneath that was a correctness defect of the same family. The journal had two
writer classes and only one of them took the lock: the manifest writer held a
flock across a whole-file read → tempfile → rename, while the hooks and several
command bodies appended without one. The rename therefore published a snapshot
taken before those appends, and the bytes written in that window were silently
reverted. Every writer now takes the same lock.

**What you will notice:** your working tree stays clean after a session. The
journal stops appearing as modified in `git status`, and `/flow:pr` no longer
needs to sweep it.

### Fixed: the auto-log breadcrumbs no longer enter version control

`log-file-changes.sh` and `log-commits.sh` write to `{journal.dir}/auto-log/`,
which is gitignored. Issue-scoped trails rotate monthly
(`issue-{N}.{YYYY-MM}.md`); a branch with no issue number keeps a daily
`session-{YYYY-MM-DD}.md`, matching the tracked journal's own name. The trail
directory drops a `.gitignore` containing `*`, so a repository that never re-runs
`/flow:setup` is still clean.

The hooks now resolve the repository, the branch and the journal directory from
the payload's `cwd` — the live working directory, which follows into a worktree —
instead of the hook process's. That also fixes a guard in `log-commits.sh` that
compared a repository-relative commit listing against a working-directory-
relative journal path, so away from the repo root it never matched and the guard
silently stopped firing.

A path outside the repository is no longer recorded. Before, a reviewer's scratch
file under `/tmp` landed in whichever journal the hook happened to resolve —
another issue's work appearing in a file a reader takes for decisions.

Both security fixes in the hooks survive: the symlink refusal, and the escaping
that stops a crafted commit subject from closing the HTML comment early. The
`agent=<type>` field now carries the same escaping.

### Changed: every journal writer shares one lock

`bin/_journal_atomic.py` gains `append_body()` and `replace_section()`, and
`bin/journal-append.sh` is their shell surface. They take the `<target>.lock` the
manifest writer already used, which is what makes a body append and a manifest
write serialize rather than race.

`commands/design.md` and `commands/brainstorm.md` routed their `cat >>` appends
through it; `skills/specification-capture` replaced its `Write`-tool rewrite with
`--replace-heading`. That last one is where the defect was visible: the skill
writes the `## Specification` section, re-reads it to confirm, and halted with
`SPEC_CAPTURE_BLOCK: journal write verification failed` when a concurrent rename
had reverted it.

The body append uses `O_APPEND` under the lock rather than a read-modify-write,
so a writer that cannot see the lock — an editor, a session on an older version —
is appended to rather than overwritten. That is a reasoned choice, not a tested
one; the test file says so where it would otherwise be implied.

### Added: `/flow:setup` offers to strip the committed breadcrumbs

`bin/flow-strip-auto-log.sh` removes them: dry-run by default, `--apply` to
write, atomic per file, and it never touches a breadcrumb inside a fenced code
block or prose that merely mentions the format. `/flow:setup` offers it on
re-run beside the settings migration, with the same confirmation and the same
optional-hygiene framing — declining changes nothing.

### Added: subagent entries name the subagent

A hook that fires inside a subagent now appends `agent=<type>`, so a reviewer's
edit is distinguishable from the main thread's. Main-thread entries are byte-
identical to the previous format.

### Changed: `/flow:explain` reads the local trail too

It loads the tracked journal as before, then the local trail labelled as such and
kept separate, globbing the monthly set. `status` and the session-end learning
hook are unaffected: both use non-recursive globs the new subdirectory does not
match. One consequence worth knowing: that learning signal fires on journal
activity, so a session that only produced breadcrumbs no longer raises it.

### Note: a Python process per edit

The hooks now call `journal-append.sh` so the append is locked, where before they
appended with a shell redirect. That is one `python3` spawn per Edit/Write. The
cost is bounded on the other side — a single `write(2)` rather than a whole-file
rewrite, and no separate dependency probe on the append path.

## 3.6.0 (2026-09-18)

A review finding used to carry a confidence word for the reader and nothing
else: a pattern-match guess reached the merge gate's ledger with the same weight
as a reproduced failure, and an unresolved guess blocked the merge. Confidence
now decides what a finding may demand. Also in this release: `/flow:review`
checks a change against the goal written at the pull request's own head commit
and names who depends on a contract the change alters, and a finding dismissed
in `/flow:address` becomes a durable record that later reviews read and
`/flow:learn` can promote into a standing exception.

### Changed: confidence decides what a finding may demand

The four reviewer agents — `code-reviewer`, `error-handler-inspector`,
`security-reviewer` and `integration-verifier` — must now write a `confidence`
field, and one rule covers all of them: ran code, a test or an LSP diagnostic is
HIGH; read the code path is MEDIUM; a pattern match alone is LOW. An absent or
invalid value is MEDIUM with a warning that names the agent, never LOW —
demotion by omission would let a reviewer drop a finding out of the decision by
leaving a field blank. Confidence never changes a finding's priority.

Where a finding goes follows from that. On someone else's pull request a
LOW-confidence finding is listed under `Needs investigation`, outside the review
decision and outside the `FLOW_REVIEW_CYCLE` marker, so it cannot block a merge;
it keeps its own priority there, so a LOW P1 stays P1. On your own pull request
each one must be settled before the review is posted: confirmed by a test that
fails on the unfixed code, refuted, or escalated.

`bin/flow-finding-route.sh` applies the rule so the routing cannot drift from
the prose describing it. It reads the consolidated findings and the review mode
and prints the per-priority counts, the investigation ids and their priorities,
the decision, and the 7-field marker rows. No LOW row is ever written to a
marker. Category and location are percent-encoded in the marker, so a comma, a
pipe or a `]` inside a finding can no longer split a row or end the marker.

`/flow:review` Phase 4 step 7 now checks the rendered body before `gh pr review`
runs: a LOW finding must appear exactly once, as its `Needs investigation` entry,
at its routed priority, inside that section; a counted finding must appear
exactly once, outside it, and never in the entry shape. A body that quotes the
ledger's own syntax is refused, because the merge gate would read it as findings;
two limits of that check are deliberate and stated in the step itself. Both
review paths write the same 7-field marker rows, so the parsers no longer have to
infer which orchestration ran, and the three review templates carry a `Needs
investigation` section apart from the P1/P2/P3 counts.

**What you will notice:** a review body that reports a finding without a
`confidence` is now incomplete, and a LOW-confidence finding on someone else's
pull request is listed for investigation instead of being counted and blocked on.

### Fixed: the issue a pull request closes comes from GitHub, not from its prose

`bin/flow-pr-linked-issue.sh` resolves the issue a pull request closes from
GitHub's own closing references, filtered to the same repository, lowest number
first. Every call site uses it — `/flow:review` Phase 1, the dropped-finding
records, the review-cycle manifest, the workflow-run record, `/flow:pr`'s
manifest and `/flow:merge`'s escalation record — so a `hotfix #210`, a quoted
`Closes #12`, or a mention before the keyword can no longer file a journal
record under the wrong issue.

### Added: the review reads the goal at the pull request's head commit

Phase 1's `!` fence runs when the command loads, before the `gh pr checkout`
further down, so anything read from the working tree is whatever branch the
reviewer happened to be on. The `### FlowGoal` section now fetches the goal at
the head commit over the API and reports which commit it read under `GOAL_REF=`,
so the specification a change is checked against is the one the change proposes.

Reading it cannot run what the pull request ships. The goal is author-controlled
data and `gh pr checkout` leaves the author's files in the tree, so the reader
drops the working directory from the import path and writes its own output
encoding; no value from the goal is run, expanded or substituted, a
`verification_command` is printed as text, and a value containing `|` or a
newline cannot forge a field in the section a reviewing model then parses.

Absent, unreadable and unfetchable are three different answers. A file that is
valid YAML but not a goal, a fetch that fails, an API that cannot be reached and
a file too large to serve each report `STATE=unavailable` with a reason.
`STATE=none` is reserved for a goal that is genuinely absent at the path (404) or
underivable because the pull request links no issue, or links one that is not a
number — the answer that means no goal exists. `GOAL_EDITED` separates creating a
goal, the normal spec-first flow, from modifying or deleting one that already
existed, and says
`unavailable` when the file list could not be read rather than the answer that
means the change does not weaken its own goal.

The specification now reaches the reviewers: the risk map, the non-goals and the
interface contracts are handed to both Path A code-reviewer lenses and to Path B,
and the holdout-validation dispatches carry a `### Risk map coverage` list. Where
the goal carries no risk map — including the commonest case, no goal at all — a
named step derives the rows from the issue text and labels every one
`issue-text`, so a row derived from prose is never quoted as something the team
wrote.

### Added: a contract change names its consumers

`bin/flow-contract-files.sh` names the changed paths that are contracts —
OpenAPI, GraphQL, protobuf, migrations, schemas and goal files — by path and
extension alone, with no per-format parsing. `code-reviewer` Step 2b reports
`callers examined: N (<tool>)` for each modified public symbol, treats `N=0` from
an available LSP beside a Grep hit as a failed trace rather than as "no callers",
and lists each consumer under `#### Blast radius`. A consumer the pull request
does not update earns a `breaking-change` finding, a category now in the finding
schema. `/flow:review` and `/flow:address` also stop claiming that they create
goals.

### Added: a dismissed finding becomes a durable review exception

`/flow:address` Phase 1 parses the `FLOW_REVIEW_CYCLE` markers so a Pushback item
carries the ledger finding id rather than a GitHub comment id, and Phase 3 emits
a `finding-dismissed` journal artifact for each Pushback item. The id reaches the
resolution marker's `DISPUTED` array in Phase 5 step 9, read back out of that
artifact rather than transcribed by hand, so the finding reports as disputed
rather than as one still being fixed. `/flow:merge` gates on `FINDINGS` minus
`RESOLVED` and reads `DISPUTED` nowhere, so a disputed id blocks a merge by
staying unresolved, not by being named in the gate. The reason is a closed set —
`factually-incorrect`, `breaks-test`, `contradicts-claude-md`, `critic-evidence`,
`critic-unrefuted-concern` — because
`/flow:learn` clusters on it, and the first three mirror the grounds
`feedback-resolution` already requires for a Pushback, so a dismissal cannot be
recorded on weaker grounds than a Pushback may be argued on. A pull request with
no ledger markers is reported as the reason no artifact was written, not as a
dismissal with an invented id.

`.flow/review-exceptions.md` is the team's standing contract, tracked and written
by hand or by promoting a `/flow:learn` proposal. `/flow:review` and `/flow:pr`
Phase 1 print a Review Exceptions section read over the contents API — at the
pull request's base commit for `/flow:review`, and at the default branch for
`/flow:pr`, which runs before the pull request exists and has no base commit to
resolve — telling absent (404, `STATE=none`) from unreadable (any other status,
`STATE=unavailable`). All four reviewer dispatch blocks carry the
exceptions with the exception-override rule, and `security-reviewer` states that
an exception annotates its findings and never suppresses one.

`/flow:learn` gains a Dismissal patterns category that reads both
`dropped-finding` and `finding-dismissed` artifacts, states the
two-instances-across-two-pull-requests threshold, and writes exception-type
proposals whose body is one table row. `templates/skill-proposal.md` now carries
an explicit `type` frontmatter key, and `bin/promote-proposal.sh` branches on it:
`skill` and `enforcement` promote to `skills/learned/`, `exception` appends its
row to `.flow/review-exceptions.md`, and an unknown type is refused.

Also fixed in this area: `/flow:address` was told to hand reviewers rows from a
section it never printed, which sends an agent to the working tree; an empty
scope glob passed both parsers by column count and read as matching everything;
a GFM-escaped pipe shifted every column to its right; malformed rows were
uncapped; content that is not a table reported `STATE=ok` with no rows; the
exceptions file was written as two appends; and the schema documented a
`by: review` producer and a `self-review-refuted` reason in the dismissal
vocabulary, neither of which any dismissal emits — `self-review-refuted` is a
`dropped-finding` reason, and stays one.

## 3.5.0 (2026-09-14)

The merge gate added in 3.4.0 refused the merge step of `/flow:merge` itself.
Fixing that showed the gate could be pointed at one pull request while `gh`
merged another, so it now reads a merge in one written form. Also in this
release: the eval runner records effort and token counts, a prompt audit repairs
commands that could not work, and learned skills promote cleanly.

### Changed: a merge must name its repository

`/flow:merge` told the model to run `gh pr merge "$PR_NUM" --repo "$REPO"`. The
merge gate reads the command as text and cannot expand a variable, so it looked
up a pull request literally named `$PR_NUM`, failed, and blocked with a message
about unreadable checks. Following the documented step was always refused.

The same limit let a merge be checked against the wrong pull request: a `cd`,
`GH_REPO`, `bash -c`, or `-R` glued to its value each changed what `gh` merged
without changing what the gate read. The gate now accepts a merge only as

```
gh pr merge <number> --repo owner/name --squash|--merge|--rebase
```

with optional `--delete-branch`, `--admin`, `--auto`, `--subject`, `--body`,
`--body-file`, `--author-email` and `--match-head-commit`, `gh` as the first
word, and every value written out. Any other merge is refused with that form in
the message, and a variable in the number or repository is named.

**What you will notice:** `gh pr merge 7 --squash` without `--repo` is now
refused. Add `--repo owner/name`. `/flow:merge` writes the number and
repository out itself and asks one confirmation that names the merge strategy.

`gh api` calls that merge (`pulls/N/merge`, `repos/o/r/merges`, and the
`mergePullRequest`, `enablePullRequestAutoMerge`, `enqueuePullRequest` and
`mergeBranch` mutations) are refused, as is an endpoint that is wholly a
variable and a GraphQL query read from a file. Reads such as `autoMergeRequest`
or `.mergeable_state` are not affected.

### Fixed: both command hooks read multi-line commands the way the shell does

The parser shared by the merge gate and the destructive-command hook read each
line on its own. A merge, `rm -rf`, `git reset --hard` or `git clean -fdx` could
be hidden by a backslash continuation, a string spanning lines, a heredoc body
with an apostrophe in it, or a dollar-quoted string such as `$'it\'s'`. Both
hooks now read these the way bash does.

Both hooks also refuse when their parser fails, instead of reading a failure as
nothing to check. Claude Code runs a command whose hook crashes, and a 300-line
command with a quote on every line used to crash both hooks.

The merge gate no longer slows long commands down: a 9KB PR comment took 49
seconds under macOS bash 3.2 and now takes under a tenth of a second.

Known limit: a heredoc body written to a file that contains a line such as
`Use gh pr merge once CI is green` is refused as a merge in the wrong form.
Writing the same text through `gh pr create --body-file -` is not.

### Fixed: commands that could not work, found by a prompt audit

- The error-handler inspector's four scans used a brace glob inside quotes,
  which the shell never expands, so every scan read zero files.
- Two agents and one skill compared only the last commit rather than the whole
  branch, so a branch with several commits under-reported its changes.
- Language-server setup checked for a binary its package does not provide, so
  it reported the server missing right after installing it.
- The secret-file rule refused `.env.example`, which the plugin elsewhere treats
  as committable configuration.
- The `model` setting accepted `fable` in the review command but not in the
  settings schema, so a valid setting failed validation.

Several false statements were removed, among them a claim that three skills are
always loaded and a skill table that disagreed with every command's own list.

### New: effort and token counts in the eval runner

`flow-eval-run.sh --effort <low|medium|high|xhigh|max>` pins the effort of every
child session, which previously inherited whatever the operator had saved, so
two runs of the same arm were not comparable on cost. Each run records the
effort requested and its input, cache-read, cache-creation and output tokens,
with the cache hit rate. A count that was never recorded shows as missing, not
as zero. Resuming a results directory under a different effort is refused.

### New: learned skill a-check-that-can-only-confirm

A learned skill for writing guards, tests and scans that are able to fail. Each
check gets an input that must make it fire, a similar correct input that must
leave it silent, a run with its input removed, and an asserted count of what it
examined, because a check that reached nothing passes exactly like one that
found nothing wrong.

Promoting it exposed faults in the promoter, now fixed. The installed skill
carried the proposal's evidence section, with journal paths from the project it
was mined in. Two parsers disagreed about what a section is, so a fenced example
could cut a skill off mid-fence at exit 0. `--dry-run` now shows exactly what
the pull request would publish. A skill in `skills/learned/` could not be loaded
by name; it can now.

## 3.4.0 (2026-09-11)

Seven reported problems, and a pattern running through most of them: a check that
could only confirm. In each case something was being matched rather than read,
and the result looked identical whether the check worked or not.

### Fixed: ten commands could not run on Windows

An apostrophe inside a `#` comment becomes a live quote on the Windows executor,
and a block with an unpaired one dies with `unexpected EOF while looking for
matching '` before it runs. `/flow:review` was the one reported. The real count
was 47 comment lines across 15 inline blocks in 10 commands — `/flow:address`,
`/flow:merge`, `/flow:pr`, `/flow:start`, `/flow:status`, `/flow:learn`,
`/flow:resolve`, `/flow:resume`, `/flow:flow` and `/flow:review`, all of which
aborted under Git Bash.

`bash -n` passes on every one of them, so validity was never the property to
check. A test now scans every inline block in every command for a comment line
with an unpaired apostrophe.

### Fixed: the destructive-command hook read text, not commands

A path beginning with a dot was treated as the whole working tree, so
`git checkout -- .decisions/x.md` and `git restore .github/workflows/ci.yml`
were both refused — the common case in a repository that uses those directories.
The person who reported it had fallen back to a longer spelling that also
overwrites the index, which is strictly more dangerous than the command that was
blocked.

Any command whose *text* contained a flagged pattern was refused, whether or not
it ran anything. Writing the bug report hit this three times.

Every rule now decides from a parsed command. A comment, a heredoc body and a
quoted string are content; `gh pr create --body "$(cat <<EOF ... EOF)"` — the
shape nearly every PR body takes — is content, while a body handed to `bash`,
`sh` or `ssh` is still examined, because that body runs.

Reading a command was also quadratic: a 40KB quoted argument merely containing
the letters `rm` took 59 seconds before the guarded command could start. It now
takes 0.2 seconds.

### Fixed: the agentTeams gate lost its plugin tier

The gate resolved its settings file through the shared plugin-root resolver,
which accepts a directory only when it holds an executable binary — the right
test for finding programs, the wrong one for finding a settings file. Three of
the twenty-four assertions in the gate's own test had been failing on that one
absence.

### Fixed: `/flow:learn` looked in one place for its evidence

Transcripts live under `~/.claude/projects` on some machines and
`~/.claude-work/projects` on others. The miner probed the first only, so on a
machine using the second layout it reported "missing" and the whole correction
phase ran against zero rows — the half of the evidence that carries the
behavioural signal, absent, with nothing looking wrong.

The root is a candidate list now, and it probes for transcripts rather than for
a directory: a slug directory that exists and holds nothing is not a match. When
nothing matches, every root that was tried is named, because "never found" and
"found and empty" are different findings.

### Fixed: promotion opened a pull request on the wrong repository

`bin/promote-proposal.sh` resolved its target against whatever repository you
were standing in. Flow is almost always used from a consuming project, so the
common case would have added a `plugins/flow/` tree to a project that never had
one and opened a pull request its reviewers had no context for. Every guard in
that script fired on overwriting an existing skill; none on the target being in
the wrong repository.

### Fixed: a merge could proceed with its checks still running

`/flow:merge` reads the check rollup, but that only covers merges going through
the command. A `gh pr merge` typed into Bash consulted nothing, which is how a
pull request was merged with twelve jobs still queued.

A `PreToolUse` hook now refuses a merge while any check is unfinished or has not
passed, and refuses `--auto` where the base branch requires no checks — because
auto-merge waits for *required* checks, so where none are required it merges at
once, the opposite of what the flag is reached for.

### Fixed: preflight data could belong to a different repository

Every preflight `gh` call resolved against whatever repository `gh` picked for
the invoking shell, and a wrong answer did not look wrong — the same well-formed
output either way. In a workspace of sibling checkouts that produced a preflight
reporting zero reviews on a pull request that had three.

Each preflight resolves the repository once, prints it, pins every call to it,
and cross-checks it against `git remote get-url origin` — parsed independently,
because two readings of one source can never disagree.

### Added: a reply-style check, off by default

A project can state a reply-style rule once and have it checked when a reply is
written rather than only when the session starts. A `Stop` hook reads the final
assistant text, matches a short list of literal constructions, and warns through
`systemMessage`. It never blocks and carries no decision field.

Every pattern is deliberately narrow: a check that fires on ordinary sentences
teaches the reader to ignore it. Eighteen ordinary technical sentences are a
must-stay-silent test.

### Added: a declared Windows support policy

`docs/windows-support.md` names the three surfaces a plugin can expose to the
shell and the three acceptable strategies. flow is the reference implementation
on "Git Bash required", and a job on a Windows runner executes its hooks under
Git Bash so the claim is tested rather than asserted.

### Added: PyYAML is declared

It was required at run time and written down only inside two CI workflows, which
nobody installing the plugin reads. `plugins/flow/requirements.txt` declares it,
both CI jobs install from that manifest, and the README says what breaks without
each prerequisite.

### Also

The repository-root `tests/` directory — eleven checks that no workflow reached,
one of which had been failing for an unknown length of time — now runs in CI on
both Ubuntu and macOS.

## 3.3.1 (2026-09-10)

Four macOS defects, three of which had shipped. Every one was invisible on Linux, and every
workflow ran on Linux only — so this release is really about the CI job that found them.

### Fixed: the task-completion gate deadlocked on macOS

`record-quality-run.sh` recorded nothing under bash 3.2: a quoted-replacement substitution left
literal `"` characters inside the regex, so the match never fired. Correct under bash 5.2, and
invisible to both `bash -n` and shellcheck.

The consequence was not a quiet no-op. After a passing test run and one edit, the gate blocked
with "no quality command has run this session" — and **re-running the suite could not clear it**,
because the recording was the broken step. The only in-session exits were setting
`testing.taskCompletionGate` to `warn` or `off`. Both v4.9.0 and v4.10.0 carry this.

### Fixed: one edited file reported as two

`flow-quality-ledger.sh` built its changed-file list from ledger paths (logical, from `$PWD`) and
`git status` paths (physical, from `git rev-parse --show-toplevel`), then de-duplicated by string.
On macOS `/var` is a symlink to `/private/var`, so one file under `TMPDIR` arrived as both
spellings and neither collapsed. Both sides are now canonicalised for the de-duplication key only;
the reported path keeps the spelling the operator recognises.

### Fixed: settings migration could not run on stock macOS

`flow-migrate-settings.sh` locked with `flock`, which is util-linux and which macOS does not ship.
The migration silently never applied, and the error blamed a lock *timeout* — sending anyone
debugging it after contention rather than after a missing binary. Replaced with a `mkdir` advisory
lock, which is atomic on any POSIX filesystem and needs no external tool. The message now
distinguishes a held lock from a missing tool, because those need opposite responses.

### Fixed: the FlowGoal gate stopped gating in silence

`flow-goal-evaluator.sh` fails open on five conditions — `jq`, `python3`, the `claude` CLI, PyYAML
and `timeout` — each emitting `{"decision":"approve"}`. Failing open is deliberate: a missing
optional dependency must not wedge a session. Doing it with no signal is not. `flow-goal-stop.sh`
had warned once per dependency since it was written; the evaluator never did, so an operator
without PyYAML had a gate that approved everything and said nothing. It now uses the same sentinel.

`_journal_atomic.py` and `_flow_evidence_bundle.py` also guard their `yaml` import and name the
package and the install command. The dependency itself remains undeclared — no manifest is tracked
— which is issue #175 and a decision, not a bug fix.

### Added: macOS CI, and hooks in the path filter

`flow-tests.yml` now runs a `ubuntu-latest` + `macos-latest` matrix with `fail-fast: false`, and
prints the shell version and checkout-root length so a bash-3.2 construct or a path-length failure
is legible rather than mysterious. It found two of the four defects above on its first run.

`plugins/flow/hooks/**` is added to both path filters. It was absent, so changing a blocking
`PreToolUse` hook did not run the suite — the highest-consequence shell in the plugin was the
shell whose changes were untested.

### Note on the test suite's own numbers

The suite's total depends on the length of your checkout path: 2337 assertions pass from a short
root, and one fails from a root beyond roughly 200 characters, because a test asserts on a cell
truncated at 199. The figure is honest for ordinary checkouts and is not unconditional.

## 3.3.0 (2026-09-09)

Fewer words, loaded unconditionally, checked by machine, then measured. Two findings drove this
release: an audit of 43 sessions found flow's rules written but not in context when they were
broken (no command mechanically loaded its Required Skills; the TaskCompleted hook exited 0 on
every path; the Stop hook shipped in warn mode and read like enforcement; the rm guard refused
`rm -f file`; the learn loop read only what flow itself wrote), and Dan Luu's "Agentic testing"
study (https://danluu.com/agentic-testing/) found that naming a testing technique produces its
surface rather than its value: TDD instructions doubled test count and lowered correctness because
agents fed identical or palindromic inputs and pasted the implementation's own output in as the
expected value.

### Added: rules loaded into context by the command

- **`bin/flow-load-skills.sh` + a `!` loader block in every command with Required Skills.** Claude
  Code commands cannot preload skills from frontmatter (only agents have `skills:`), so the loader
  inlines them at invocation: ambient skills (no `context: fork` / `agent:`) whole, dispatched
  skills through a new mandatory `## Contract` section (first H2, at most 120 words: iron law,
  invoking phase, return shape, permitted skips). `tests/flow-load-skills.test.sh` enforces that
  the bullets and the loader block match, that every dispatched skill carries a Contract, and that
  every skill body is at most 600 words. Seven commands invoked skills they never declared
  (`run-state-management`, `runtime-verification`, `visual-verification`, the goal skills); the
  declarations are now complete, and `commands/pr.md` no longer labels the `integration-verifier`
  agent as a Skill. `references/skill-manifests.md` is regenerated from the commands.
- **Every skill body trimmed to at most 600 words.** Tutorial content the model already carries
  (what TDD is, how to name a test, what a smoke test does) is gone; rules, settings, contracts,
  paths, and integration points stay. Load-bearing tables moved to `references/` files:
  `paired-review-protocol.md` (team-coordination), `review-cycle-parsing.md` and
  `holdout-lens-dispositions.md` (code-review-methodology / holdout-validation),
  `specification-journal-format.md` (specification-capture).
  Also: `architecture-decision-record.md`, `lsp-capability-probes.md`, `run-state-templates.md`,
  `runtime-verification-probes.md`, `visual-verification-output.md`, `workflow-validation-shim.md`,
  `verdict-output-format.md`, `goal-lifecycle-transitions.md`. Two corrections surfaced by the trim:
  `run-state-management` claimed the SessionEnd hook sets `blocked_reason` (it only appends a
  `session_end` event), and `pr-lifecycle` advertised a seven-section PR body that
  `templates/pr-body.md` does not have.

### Changed: hooks that hold the line

- **TaskCompleted gate is now mechanical.** `hooks/scripts/verify-task-completion.sh` blocks task
  completion (exit 2, plain-sentence stderr) while files changed in the session after the last
  passing quality run. `log-file-changes.sh` records `file_change` entries and the new
  `record-quality-run.sh` (PostToolUse Bash) records `quality_run` entries with exit codes in a
  per-session JSONL ledger managed by `bin/flow-quality-ledger.sh` (`append|path|status`) under
  `${FLOW_STATE_DIR:-~/.claude/flow-state}/sessions/<session_id>/`. New settings:
  `testing.taskCompletionGate` (block|warn|off, default block) and `testing.qualityCommandPatterns`
  (extra ERE patterns). Journal, `.flow/`, and `.screenshots/` writes never dirty the gate. The hook
  reads the now-documented `task_subject` payload field with a fallback to the legacy `.task.subject`.
- **`block-destructive.sh` rm rule now requires recursive AND force.** `rm -f file` and `rm -r dir`
  are no longer blocked; every recursive+force spelling (`-rf`, `-fr`, `-Rf`, `-r -f`, `-rv -f`,
  `--recursive --force`, `-r --force`, GNU prefixes) still is, on any target outside the safe-dir
  list. `rm` is matched only as a command word (`/bin/rm`, `\rm`, behind `sudo`/`xargs`), never as
  a substring; `git rm` is exempt. A recursive+force rm with no visible target (`xargs rm -rf`) now
  blocks as unverifiable; redirections are no longer mistaken for targets.
- **New PreToolUse hook `ask-issue-create.sh`.** During an active FlowGoal on the current branch, a
  `gh issue create` in command position becomes a permission prompt (`permissionDecision: ask`)
  naming the goal and flow's fix-it-here rule. Disabled by `minimalScope: true`; silent when no goal
  is active or the goal state cannot be determined.
- **Explicit `false` no longer swallowed for `learning.enabled`.** `session-end-learn.sh` read the
  key with `// empty`, which jq treats as falsy, so a project's `enabled: false` fell through to
  the plugin default. The stale comment in `bin/cascade-resolve.sh` claiming `// null` preserves
  false is corrected: boolean keys are read with a bare expression.

- **Quoting fixes in two PreToolUse hooks (PR #163 review).** `block-destructive.sh` now
  tokenises each simple command the way the shell does: quoted flags (`rm "-rf" src`,
  `rm '-fr' src`, `rm "--recursive" --force src`) are seen as flags and a quoted path
  (`rm -rf "some dir"`) is one target, closing a bypass where a token starting with a quote never
  reached the flag check. `ask-issue-create.sh` strips quoted spans and `#` comments before
  splitting on `;`/`|`/`&`, so `git commit -m "fix; gh issue create later"` and
  `echo "gh issue create"` no longer prompt while `gh issue create --title "fix; later"` still
  does. Tests: `block-destructive-rm.test.sh`, `ask-issue-create.test.sh`.
- **Task-completion gate closes four holes (PR #163 review).** `record-quality-run.sh` now strips quoted
  spans and matches quality commands only at command position (`git commit -m "chore: npm test config"`,
  `echo cargo test`, `ls tests/run.sh` no longer count; `cd x && pytest`, `FOO=1 pytest`, `bash tests/run.sh`
  do), records `masked: true` for `|| true` / `; true` / `|| :` (never passing), stores a sha256 digest of
  the working-tree contents (a git tree id built in a temporary index; HEAD excluded) so edits made through
  Bash (`sed -i`, heredocs, `git apply`) and checkouts after the last passing run block completion while
  committing already-tested edits does not (`flow-quality-ledger.sh status --cwd`, `digest`), and is also registered on the
  documented `PostToolUseFailure` event so failing runs reach the ledger (`failed: true`, deduped on
  `tool_use_id`). `log-file-changes.sh` matches `NotebookEdit` (`notebook_path`). New
  `flow-quality-ledger.sh prune [--max-age-days N]` (default 14) sweeps idle session ledgers; `session-end-state.sh`
  runs it once per day.

### Changed: the Stop hook says what it does, and block mode works

- **Warn mode is honest.** The reason now opens `FLOW_GOAL_INCOMPLETE — stop ALLOWED
  (stopHookEnforcement=warn)`, ends with how to enforce, and is printed to stderr (previously it
  lived only in the hook's JSON). The unknown-mode fallback uses the same wording.
- **Block mode is usable.** A per-user trust ledger (`bin/flow-goal-trust.sh record|check|list`,
  at `${FLOW_STATE_DIR:-~/.claude/flow-state}/goal-trust.jsonl`) records every goal flow creates
  with a sha256 over its AC ids and verification commands; the Stop hook executes verification
  commands for trusted goals without the global `executeVerificationCommands` flag, and a goal that
  arrived with a checkout (or whose commands were edited by hand) stays `not_executed` until
  re-recorded. Block mode blocks only on failing ACs, path violations, or ACs with no command;
  untrusted not-executed ACs are explained with the record command; consecutive blocks per session
  and goal are capped at `failAfterStuckTurns` (`FLOW_GOAL_BLOCK_CAP`) and every approve resets the
  counter.
- **FlowGoal YAML gains `specification.risk_map`**, lifted from the journal's `### Risk map` table
  by goal-contract-capture; the lifecycle transition tables move to
  `references/goal-lifecycle-transitions.md` and now match `flow-goal-record.sh` exactly (the old
  skill table omitted `draft→cancelled` and `blocked→failed`).

### Added: the risk map, and a judge that sees test inputs

- **Risk map is the fourth specification element.** `specification-capture` drafts 2-6 rows of
  `| Area | Plausible wrong version | Discriminating check |` (where the logic is most likely to be
  subtly wrong, what the plausible wrong implementation would do, and an input on which right and
  wrong differ) and writes them under `### Risk map`; the four failure-mode categories (timeouts,
  partial failures, invalid input, missing context) are infrastructure error paths and do not cover
  it. `implementation-planner` copies rows into each task as `Risk areas:` and requires one
  discriminating test per row; the Stranger Test fails a task that names a risk area without one.
  FlowGoal YAML gains `specification.risk_map`. `specFirst.riskMap` (default true) toggles the whole
  chain so the eval can compare with and without. Canonical shape:
  `references/specification-journal-format.md`.
- **Evidence bundles carry `### Test inputs and expected values` and `### Risk map coverage`.**
  Both mandatory (auto-FAIL when blank); `none — <reason>` is allowed for test inputs only on ui and
  config criteria, and for risk-map coverage only with the `specFirst.riskMap=false` marker.
  `verdict-judge` stays blind to the implementation and to test source but now FAILs a
  self-referential oracle (every expected value sourced from implementation output), all-degenerate
  inputs on an order-, position-, or value-sensitive criterion, and a behavioral criterion whose
  risk-map rows have no discriminating test. Output shape: `references/verdict-output-format.md`.
- **`specification-capture` journal re-read bug fixed.** The old `awk '/^## Specification$/,/^## /'`
  matched its own start line as the end and returned only the heading; the verification gate now
  uses a flag-based range.

- **verdict-judge has no file tools.** `agents/verdict-judge.md` drops `Read` (`tools: []`), so the
  Independence Protocol is enforced by the tool list rather than prose: everything the judge evaluates
  is inside the evidence bundle. The bundle gains a mandatory `### Visual analysis` subsection (after
  `### Output`) carrying, per viewport, `Viewport:` / `Screenshot:` / `Result:` / `Observed:` blocks
  copied from the `visual-verification` skill's result tasks; `none — criterion type {type} has no
  visual surface` on non-ui types; missing or blank on a `ui` criterion is an auto-FAIL. A criterion
  whose evidence is not in the bundle is FAIL `evidence not in bundle`, never NEEDS-HUMAN-REVIEW. New
  static lint `tests/verdict-judge-independence.test.sh`.

### Changed: tests must discriminate, and expected values must have a source

- **tdd-patterns states where expected values come from.** An expected value is derived from the
  spec, a reference implementation, hand computation, an existing fixture, or an external standard,
  and the test says which; running the implementation and pasting its output is a finding. Inputs
  must discriminate the plausible wrong version named in the task's `Risk areas:` rows; identical,
  symmetric, palindromic, zero, or single-value inputs do not count as coverage of order-, position-,
  or value-sensitive behavior. RED is redefined: a test is red only when it fails for the intended
  reason, its expected value has a stated source, and its input is not degenerate. Randomized inputs
  are biased toward interesting state, and no technique is named as an instruction.
- **holdout-validation cross-references the new evidence-bundle subsections.** An unsupported
  `Source of expected` or a sourceless literal is P1; a risk-map row with no discriminating test is
  P2 (P1 for a behavioral criterion's core logic). New hidden scenarios: behavioral 6
  (self-referential expected values) and 7 (degenerate inputs), data 6 (fixed-point inputs), error 6
  (rejection-path-only inputs).
- **Reviewers derive expected behavior from the spec before reading the tests.**
  `code-review-methodology`'s Tests facet, `code-reviewer` Step 4 (test adequacy), and
  `references/test-review-checklist.md` flag copied or sourceless expectations and degenerate inputs
  as P1 and a risk row without a discriminating test as P2.

### Added: a correctness eval instead of an assumption

- **`bin/flow-eval-run.sh` + `bin/_flow_eval.py`.** Headless `claude -p` runs on three seeded-bug
  cases (`evals/four-stream-codec`, `evals/sliding-window-limiter`, `evals/money-allocator`) across
  seven arms (`testing.tddMode` enforce/suggest/off × `specFirst.riskMap` on/off, plus a no-plugin
  baseline), scored against a hidden unittest suite the agent never sees, with per-trap signature
  attribution, own-test and degenerate-input counts, cost caps, resume, `--dry-run`,
  `--check-cases`, and `--aggregate-only`. Each case ships a reference implementation and 6-8
  deliberately wrong variants that prove every hidden test discriminates a real trap; the layout is
  `claude plugin eval`-compatible for when that tool leaves early access.
  `references/correctness-eval.md` states what is measured, how to read `summary.md`, the decision
  rule for the `tddMode` default, cost expectations, and limitations.

- **Second round of the harness.** The runner now scores each run's *own* tests against the trap
  variants (`own-test-traps.json`; a trap counts as caught only by tests that also pass on the
  reference), records the billed model from `modelUsage`, keys results by model
  (`runs/<model>/<arm>/<case>/<n>/`; `--models a,b` runs a plan on several models; `migrate-layout`
  moves first-round results), and reports per model × arm with an "Own tests catch traps" column.
  The decision rule gains a secondary signal: when hidden pass rates tie within the spread, the
  own-test trap catch rate decides. New case `interval-algebra` (30 hidden tests, 13 traps) is the
  first to clear a calibration bar: the Sonnet 5 baseline failed hidden tests in 2 of 3 runs on
  sweep-order rules its own tests never probed. Three other candidates (changeset applier, canonical
  line diff, RFC 5545 recurrence expander) were built, calibrated, and retired because the baseline
  solved them 3/3 even after revision; `references/correctness-eval.md` records what was tried.
- **First full run recorded** (`evals/results-2026-09-09/`): 63 runs, $68.12, verdict
  `keep-enforce`. Every arm, the no-plugin baseline included, passed 100% of the hidden tests, so
  the tasks are at ceiling for this model and the rule keeps `testing.tddMode: enforce` and
  `specFirst.riskMap: true` without correctness evidence either way. The enforce arms cost about
  nine times the baseline per run; the transcripts show the new TaskCompleted gate refusing
  completion because `python3 -m unittest` was not a recognised quality command (fixed below), so
  the turn counts overstate the cost of TDD itself. The oracle and discriminating-input rules cut
  the share of degenerate literal test inputs from 38% (baseline) to 11% (`enforce-norisk`).
- **Second full run recorded** (`evals/results-2026-09-09-round2/`): 105 runs, $184.65, Sonnet 5 on all
  four cases and Opus 5 on `interval-algebra`. Verdict `keep-enforce` on both models, decided by the
  own-test secondary signal because every primary comparison tied within the run-to-run spread. No
  flow setting moved hidden-test correctness or the share of traps the agent's own tests catch; the
  rules did cut degenerate literal inputs on Sonnet (56% to about 40%) and not on Opus; the enforce
  arms cost three to six times the off and baseline arms for the same measured correctness. The
  reference records the reading and names the cost question as a product decision the rule does not
  make.
- **`record-quality-run.sh` recognises `python -m unittest`.** Surfaced by the eval: the built-in
  patterns covered pytest, ruff, mypy and the rest but not the standard-library runner, so a
  project tested with unittest could never satisfy the task-completion gate.
- **Incomplete hidden runs are scored over the full suite.** Found in review of #163: the hidden pass
  rate counted only tests that printed a status, so a suite that hung or crashed after four passes
  scored 4/5 instead of 4/30. A run now counts as complete only with a matching `Ran N tests` line and
  a final `OK`/`FAILED`; otherwise it scores observed `ok` lines over the suite size and records
  `hidden.incomplete`, `reason` (`timeout`/`crash`/`no-summary`) and `observed`/`expected`. Own-test
  scoring applies the same rule (a hang on a variant is not a catch; an unobserved test is not an
  oracle), `summary.md` gains an Incomplete column, and `hidden-run --raw` re-scores a saved
  `hidden.txt`. The `TimeoutExpired` path also crashed on bytes/None partial output before scoring;
  fixed. Neither recorded run contains an incomplete suite, so the records stand.


- **`/flow:learn` reads session transcripts, not only flow's own journal.** New
  `bin/flow-mine-corrections.sh` streams `~/.claude/projects/<slug>/*.jsonl` (read-only, no
  network) and surfaces user turns that look like corrections via a recall-oriented keyword filter;
  Phase 2 verifies each cited line, clusters by intent, and keeps patterns with 3+ instances across
  2+ sessions. Patterns whose rule already exists in a skill produce an `enforcement` proposal
  (which hook or gate should make the rule mechanical) instead of another skill;
  `templates/skill-proposal.md` gains `### Transcript Citations` and `## Enforcement point`.
- **SessionEnd flags pending learning on transcript corrections.** `session-end-learn.sh` also sets
  `~/.claude/flow-learn-pending` when the ended session's transcript has a candidate correction
  (scan capped at `timeout 1`, skipped silently on timeout). New settings `learning.sources`
  (default `["journal","transcripts"]`) and `learning.transcriptDir` (empty = auto).

## 3.2.2 (2026-05-29)

### Changed: review/finding tables render as two columns

- **Findings and resolution tables are now two-column (`Finding | Suggested Fix`) for legibility in
  GitHub PR comments.** Review and self-review comments previously used 5–7 column tables (`ID |
  Category | Location | Problem | Suggested Fix | Confidence [| Disposition]`). In GitHub's narrow
  PR-comment column every prose cell collapsed and wrapped one word — sometimes one character — per
  line, stacking `category` vertically and breaking `location` mid-path. All finding and resolution
  tables now collapse to a two-column shape: the short metadata (`{ID} · {category} · {location}`,
  plus the paired-reviewer `_(confidence · disposition)_` suffix) is packed into the bold first line
  of the Finding cell, and the two prose fields each get a full column. Updated across
  `references/finding-schema.md` (keystone), the four reviewer agents, `skills/visual-verification`,
  `skills/code-review-methodology`, `skills/team-coordination`, `templates/review-comment.md`,
  `templates/self-review-comment.md`, `templates/resolution-comment.md`, `commands/review.md`,
  and `commands/address.md`. A new pipe-escaping rule (`\|` inside cells) keeps
  shell-pipe quotes like `grep \| head` from breaking rows. Rendering change only — the finding data
  model and the `FLOW_REVIEW_CYCLE` / `FLOW_RESOLUTION_CYCLE` marker grammar (which the merge/status
  gates parse) are unchanged, so no migration is required.

## 3.2.1 (2026-05-27)

### Fixed: /flow:merge gate false-blocks + diagnostics

- **Self-reviewed PRs no longer false-block at the finding-ledger gate (#124).** The self-review
  fix-forward path fixes every finding in-PR but only posted a `FLOW_REVIEW_CYCLE` marker (status
  `open`) with no `FLOW_RESOLUTION_CYCLE`. The merge gate balances `FINDINGS − RESOLVED` and reads
  `RESOLVED` only from a `FLOW_RESOLUTION_CYCLE` issue comment, so a solo/agent-authored PR whose
  findings were all fixed in-PR blocked at merge and required a manual Tier-3 override. Self-review
  now emits the same `FLOW_RESOLUTION_CYCLE` marker `/flow:address` emits (issue-comments stream),
  recording fix-forwarded IDs as `RESOLVED` and any unfixable finding as `ESCALATED` — unifying solo
  and two-actor flows on the mechanism the gate already trusts, with **zero change to the gate's
  classification logic**. Also adds the previously-missing `FLOW_REVIEW_CYCLE` marker to
  `templates/self-review-comment.md`.
- **Finding-ledger seed scans both marker streams (#126).** The merge assessment's diagnostic seed
  scanned only the issue-comments stream, so a PR whose only marker was a `FLOW_REVIEW_CYCLE` in a
  review body reported `SEED_MARKER_COUNT=0`. The seed now queries both the reviews and
  issue-comments streams and emits `SEED_SCANNED` naming the surfaces. A marker is defined precisely
  as `FLOW_*_CYCLE:<digits>`, so bare prose mentions and unsubstituted `:{N}` placeholders are not
  counted (`SEED_MARKER_COUNT=0` means genuinely absent), and both the union and count jq steps fail
  closed to `STATE=unavailable` on unreadable input rather than collapsing to a false `STATE=empty`.
  Diagnostic-only — the authoritative gate already scanned both streams, so gate behavior is unchanged.

### Tests

- **Regression guard for the terminal/achieved FlowGoal merge gate (#125).** #125's primary bug — an
  `achieved` (terminal) goal read as "no active FlowGoal" and false-blocking merge — was already fixed
  in 3.2.0 (`flow-active-goal.sh --allow-terminal --branch-strict`), but nothing pinned the
  lifecycle→state mapping. Adds a consolidated guard asserting `achieved → ok`, `active → blocked`,
  and `failed`/`cancelled`/no-goal `→ not-applicable`. Note: `failed`/`cancelled` resolve to
  not-applicable **by design** (only `achieved` is a gate-relevant terminal state); #125's
  failed/cancelled-should-block wishlist item is intentionally not implemented in 3.2.x — the merge
  gate keys on an *active, incomplete* obligation, and an abandoned/closed goal defers to the PR's own
  review state and the finding-ledger gate.

## 3.2.0 (2026-05-26)

### Added: v3.1 UX layer — invisible-by-default runtime (#111)

"User intent in, runtime artifacts out." Goals/runs/evidence are now managed for you rather than gated behind opt-in.

- **Conditional-auto goal creation (AC-1)** — replaced the binary `flow.goals.requireGoalForStart` with a 3-state `flow.goals.goalCreation: auto | always | off` (default `auto`). `auto` creates a FlowGoal iff the Spec Validation Gate passed with ≥1 acceptance criterion carrying a `verification_command` (labels do not veto; zero-verifiable/spec-free issues skip silently). `always` creates unconditionally; `off` never auto-creates (manual `/flow:goal create` still works). Read-only migration: `requireGoalForStart: true`→`always`, `false`→`off`, absent→`auto` (settings files are never rewritten). The Phase 0.5 onboarding `AskUserQuestion` and the `set_flow_goals` helper are retired.
- **Compact runtime summary (AC-2)** — `/flow:start` replaces the `FlowGoal created: …` dump with a compact Goal/Workflow/Run/Branch summary. A degenerate goal (0 ACs, or 0 ACs carrying a `verification_command`) is flagged `⚠ degenerate / needs-attention`, never shown as a clean `active` line; a skipped goal omits the goal line entirely.
- **Gate on goal existence (AC-1 D-GATE)** — `/flow:pr` and `/flow:merge` now block only when an active goal exists and isn't `achieved`; a branch with **no** goal is no longer blocked (the prior exit-1 fail-closed is removed), preserving v2 merge UX for default installs. The gate is disabled under `goalCreation: off` or `goals.enabled: false`.
- **Branch-first active-goal detection (AC-4)** — `bin/flow-active-goal.sh` resolves the active goal branch-first (`scope.branch == current branch`, falling back to most-recently-modified active). Exit 3 (degenerate) now fires only when >1 active goal share the current branch, so concurrent goals on different branches/worktrees stop colliding. Adds a test-only `--branch` override and a `--verifiable-count` mode.
- **`/flow:status` compact dashboard + deep modes (AC-5)** — default output is a 5-line operational dashboard; `--full`, `--json`, and `--evidence` modes added (bare-`$ARGUMENTS`-first parse; unknown arg → compact fallback). `(v3 not enabled)` gating preserved for v2 users.
- **`/flow:resume` conservatism (AC-6)** — detects uncommitted changes outside `.flow/` and `.decisions/` and asks before suggesting continuation, so a resumed run never silently absorbs unrelated work. Remains informational-only.
- **Docs reframe + count fix (AC-7)** — README leads with work-first framing; the six runtime primitives (`goal`, `workflow`, `trigger`, `run`, `resume`, `watch`) moved to an "Advanced / runtime internals" section, with `/flow:goal create` reframed as the `--manual` path. Fixed `COMMANDS (17)` → `(23)` and added a test that keeps the README count in sync with the actual command-file count.
- **`/flow:review` + `/flow:address` record a FlowRun only, no user-facing FlowGoal (AC-3)** — shipped in #114.
- **`/flow:setup` upgrades deprecated settings on re-run** — new `bin/flow-migrate-settings.sh` detects a committed `flow.goals.requireGoalForStart` and, behind an `AskUserQuestion` confirmation, rewrites it to `goalCreation` (`true`→`always`, `false`→`off`) atomically, preserving all other keys. Optional hygiene only — the runtime already honors the deprecated key read-only, so declining changes nothing. The v3 runtime settings blocks stay governed by plugin defaults (not written into the team file).

### Fixed: FlowGoal gate could never observe an `achieved` goal (#122)

`bin/flow-active-goal.sh` filtered goals to `active`-only, so a goal that had correctly transitioned to terminal `achieved` returned exit 1 (no active goal) and the gate's `if [ "$GOAL_STATUS" = "achieved" ]` success branch in `merge.md`/`pr.md` was unreachable dead code. Combined with the #111 gate-on-existence change this no longer hard-blocked the merge, but it mislabeled an achieved goal as "no active FlowGoal — gate not applicable," losing the audit trail. Added an opt-in `--allow-terminal` flag to the helper (surfaces `achieved` goals as a branch-first fallback, only when no active goal exists, never trips the degenerate exit 3) and wired it into both gate invocations in `merge.md` and `pr.md`. The Stop hook and `/flow:status` keep their narrow active-only semantics by omitting the flag. Closes the test-coverage gap with an end-to-end `achieved`-path test in `flow-active-goal.test.sh`.

## 3.1.2 (2026-05-26)

### Fixed: `${ARGUMENTS%% *}` in command `!`-blocks expanded to empty (#121)

Claude Code's slash-command preprocessor substitutes only the bare `$ARGUMENTS` and `${ARGUMENTS}` tokens — never bash parameter-expansion forms like `${ARGUMENTS%% *}` or `${ARGUMENTS:-}`. The bash interpreter then saw an undefined `ARGUMENTS` variable and the expansion yielded the empty string, so first-token extraction produced `""` and downstream gates (`PREFLIGHT_STATE`, `FLOW_GOAL_STATE`) silently degraded to their no-arg paths even when the user passed an argument.

Command `!`/bash blocks now copy the substituted bare form into a line-local variable first (`_RAW="$ARGUMENTS"; ARG1="${_RAW%% *}"`) across `start`, `address`, `merge`, `review`, `resolve`, `design`, `brainstorm`, and `resume`. A static lint (`command-frontmatter` test) now rejects bash parameter-expansion on `$ARGUMENTS` in `!`/`bash`/`sh` fences — covering trailing-operator (`%% # / : ^ , @ + -`), array-subscript, length (`${#ARGUMENTS}`), and indirection (`${!ARGUMENTS}`) forms — and the onboarding gate fixture now models Claude Code's text substitution instead of injecting `ARGUMENTS` as an environment variable, which is what had masked the bug.

## 3.1.1 (2026-05-25)

### Fixed: command bash blocks could not locate bundled `bin/` on marketplace installs

Command `!`/bash blocks located bundled helpers via `${CLAUDE_PLUGIN_ROOT:-plugins/flow}/bin/…`. `CLAUDE_PLUGIN_ROOT` is documented for hooks/MCP/LSP/monitors/skill substitution but **not** for slash-command bash blocks (and is unset when an agent runs the steps through its Bash tool), and the `:-plugins/flow` fallback only resolves for an in-repo checkout — never for a marketplace install. The result: in a consumer repo, helpers were unreachable, so `/flow:start` with `flow.goals.requireGoalForStart: true` could not auto-create the FlowGoal (`.flow/` was never created) and the `/flow:merge` goal gate had nothing to check.

Command blocks now use an inline resolver that probes, in order: `$CLAUDE_PLUGIN_ROOT`, in-repo `plugins/flow`, the highest-semver marketplace cache install, then the marketplaces checkout — failing loud (existing `*_STATE=blocked` sentinels) when none resolves. Hooks are unaffected (they receive `CLAUDE_PLUGIN_ROOT` per the docs). See `references/plugin-root-resolution.md`.

### Added: `/flow:pr` commits trailing decision-journal churn

The decision journal (`.decisions/`, tracked) is appended to by the auto-log hooks during normal work and never committed, so it showed dirty at PR time. `/flow:pr` now sweeps journal-only churn into a `chore(decisions):` commit before pushing (new `bin/commit-journal-churn.sh`). It no-ops if any non-journal path is dirty and never stages lockfiles; the `chore(decisions):` subject is skipped by the `log-commits.sh` Guard 1, so there is no re-append loop. Journal lockfiles, `.trail/`, and `.claude/scheduled_tasks.lock` are now gitignored.

## 3.1.0 (2026-05-23)

### Fixed: merge-aware force-branch-delete in the destructive-command hook

`block-destructive.sh` previously blocked every force branch-delete and pointed users at safe-delete — but safe-delete cannot remove squash-merged branches, so merged-branch cleanup was impossible. The hook is now merge-aware: it allows a force-delete only when every target branch is provably merged into the default branch (ancestor check for regular/fast-forward merges; synthetic-commit + `git cherry` patch-equivalence for squash merges; checked against the local default and `origin/<default>`), detecting all force-delete forms (`-D`, `-Df`/`-fD`, `--delete --force`). It still blocks the default branch, unmerged work, unresolvable refs, compound commands, and fails safe on any uncertainty. All other destructive blocks are unchanged. Also fixed a flaky `assert_match` SIGPIPE/`pipefail` race in the test harness.

### Added: v3 runtime integration — FlowRun + FlowGoal wired into the commands

v3.0 shipped the runtime primitives as infrastructure; this release wires them into the workflow commands so runs and goals are automatic rather than opt-in:

- **FlowRun wiring** in all seven long-running commands (`start`, `debug`, `address`, `review`, `pr`, `merge`, `release`). Each creates (or, for `pr`, appends to) a durable `.flow/runs/<id>/run.yaml` at entry, records FlowActivities at phase boundaries, and transitions to a terminal state on completion — gated by `flow.runtime.enabled` (default `true`; v2 projects opting out see a no-op).
- **FlowGoal creation** now also covers `/flow:debug` (alongside the existing `/flow:start`), via `goal-contract-capture` after hypothesis confirmation. `/flow:review` and `/flow:address` are FlowRun-only (a review/address session is bounded by the PR). A `debug` row was added to the `specification-capture` per-invoker scope table.
- **Goal gates**: `/flow:pr` blocks PR creation when the linked goal is not `achieved` (with a journaled override path), and `/flow:merge` blocks merge until the goal is `achieved` and all linked FlowRuns are `completed` (Tier 3, no override).
- **`/flow:status`** now surfaces an **Active Triggers** section (alongside the existing FlowGoal State + Recent Runs).
- **Defaults flipped**: `flow.workflows.enabled` and `flow.triggers.enabled` are now `true` (still per-trigger opt-in; overridable to `false` for v2.x behavior via the settings cascade).

### Added: configurable model for Path A agent-team review

`/flow:review` Path A (agent-team paired-reviewer mode) dispatches ~20 subagents, all previously `model: inherit` — on an Opus session that multiplied Opus-rate tokens ~4x. A new top-level `agentTeamModel` setting (enum `haiku|sonnet|opus|inherit`, default `sonnet`, cascade-resolved) controls the model for those Path A reviewers via the Agent tool's per-invocation `model` override. `inherit` reproduces the prior behavior (override omitted → session model). Invalid values are rejected with a warning and fall back to `sonnet`. Path B (single-session, default) is unchanged.

## 3.0.0 (2026-05-20)

### New: Flow v3 runtime layer — goals, workflows, triggers

Flow v3.0 introduces a **runtime layer** at `.flow/` on top of the existing v2 plugin. Six new primitives — FlowGoal, FlowWorkflow, FlowTrigger, FlowRun, FlowActivity, FlowEvidence — give the plugin durable goals (completion contracts), inspectable workflows (process contracts), declarative triggers (wake-up intent), and resumable execution records.

**The non-negotiable constraint** (verified): Claude Code plugins cannot invoke native `/goal`, `/loop`, `/schedule`, or any built-in slash command. Flow v3 replicates the *contract* via project-local artifacts and runs its own loop via the `Stop` hook.

#### New primitives

- **FlowGoal** — `.flow/goals/<id>.goal.yaml`, schema-validated completion contracts with outcome, AC, verification commands, constraints, evaluator binding, and lifecycle state (`draft → active → {waiting_for_user, waiting_for_ci, blocked} → {achieved, failed, cancelled}`). Lifecycle transitions go through `bin/flow-goal-record.sh` (atomic via `_journal_atomic.py`).
- **FlowWorkflow** — `plugins/flow/workflows/<id>.workflow.yaml`, machine-readable process contracts for `/flow:start`, `/flow:review`, `/flow:address`, `/flow:merge`, `/flow:release`, `/flow:debug`, `/flow:design`. Validated by `/flow:workflow validate`.
- **FlowTrigger** — `.flow/triggers/<id>.trigger.yaml`, wake-up intent contracts. v3.0 supports `manual | hook | loop_prompt`; v3.1+ adds `github_actions | local_cron | local_daemon`. Hard requirement: `merge` and `release` MUST be in every trigger's `policy.forbidden_actions`.
- **FlowRun + FlowActivity** — `.flow/runs/<ISO-timestamp-id>/` with `run.yaml`, sequence-numbered `activities/<NNN>-<name>.yaml`, and `events.jsonl`. Powers `/flow:resume`.
- **FlowEvidence** — `.evidence.yaml` sidecars + raw output captures under `.flow/runs/<id>/evidence/`.

#### New commands

- `/flow:goal` — `status | create | inspect | evaluate | pause | resume | clear | history`
- `/flow:resume` — informational; reads interrupted FlowRun state, suggests next safe action
- `/flow:workflow` — `list | inspect | validate | graph`
- `/flow:trigger` — `list | inspect | enable | disable | run | delete`
- `/flow:watch` — `pr <N> | ci | issue <N> | branch`; creates trigger + generates `.claude/flow-loop-<id>.md` for manual `/loop` invocation
- `/flow:run` — `trigger <id>`; single-shot trigger executor

#### New skills (7)

- `goal-contract-capture` — extends `specification-capture` as 5th invoker; writes goal YAMLs
- `goal-evaluator` — wraps `criterion-verification-map`; runs deterministic checks + optional judge dispatch
- `goal-evidence-ledger` — wraps `evidence-based-development`; file-backed sidecars
- `goal-lifecycle` — state machine enforcement; every transition writes journal artifact
- `run-state-management` — owns FlowRun mutations; wraps `autonomous-workflow`
- `workflow-validation` — schema + cross-reference checks
- `trigger-policy` — Tier 3 absolute deny + recursion deny enforcement

#### New agent

- `goal-evaluator-judge` — specializes `verdict-judge`. Same Independence Protocol; output adds `confidence`, `delta`, `next_step_hint`. Used in evaluator-loop Stop mode and `/flow:goal evaluate`.

#### New hooks

- `flow-goal-stop.sh` — Stop hook in three modes: `warn` (default, $0/turn), `block`, `evaluator-loop` (opt-in, Haiku subprocess ~$0.001/turn).
- `flow-goal-evaluator.sh` — Active evaluator-loop mode. Recursion guarded via `CLAUDE_HOOK_GOAL_JUDGE_MODE` env var; throttled to 3 continuations/5min/session.
- `flow-run-deterministic-checks.sh` — Shared deterministic checks runner.
- `session-end-state.sh` — Annotates active FlowRuns at session end.

#### Refactored

- `bin/journal-record.sh` lines 120-295 (Python heredoc) extracted into `bin/_journal_atomic.py` as a shared module. All 14 existing tests in `journal-record.test.sh` pass unchanged. Security defenses (PYTHONSAFEPATH, O_NOFOLLOW, fcntl.flock, tempfile+rename+fsync, hostile-fork RCE mitigations) preserved verbatim.

#### Settings additions

All under `flow.*` namespace, cascade-resolved via `bin/cascade-resolve.sh`:
- `flow.runtime.*` — master switch + state dir + retention
- `flow.goals.*` — feature flag + auto-create flag + Stop hook posture + judge model
- `flow.workflows.*` — feature flag (default `false`)
- `flow.triggers.*` — feature flag + allowed types + concurrency + recursion deny

#### Behavior defaults (preserve v2.x UX)

- `flow.goals.requireGoalForStart: false` — `/flow:start` does NOT auto-create goals by default. Users opt in via `/flow:goal create` OR via the first-run consent prompt below.
- `flow.goals.stopHookEnforcement: warn` — Stop hook is silent for users without active goals.
- `flow.workflows.enabled: false` — `/flow:workflow` opt-in.
- `flow.triggers.enabled: false` — `/flow:trigger` and `/flow:watch` opt-in.

To disable the v3 runtime layer entirely (rollback): set `flow.runtime.enabled: false` and `flow.goals.enabled: false`.

#### First-run consent prompt + integration into `/flow:start`

To close the "feature ships dormant" usability gap surfaced by the post-cycle-8 review, `/flow:start` now wires v3 into the workflow surface and prompts new users to opt in:

- **Phase 0.5 onboarding** — when both `.claude/settings.flow.json` AND `.flow/` are absent (fresh-install signal), `/flow:start` fires a single `AskUserQuestion` consent prompt with three options: enable v3 (recommended for new projects), skip and keep v2 behavior, or read the quickstart first. The user's answer is persisted to `.claude/settings.flow.json` so the prompt fires exactly once per project. v2 projects upgrading (with any existing settings file) never see the prompt.
- **Phase 1 goal auto-creation** — after the Spec Validation Gate passes, `/flow:start` checks `flow.goals.requireGoalForStart`. When `true`, it invokes `Skill(goal-contract-capture)` + `Skill(goal-lifecycle)` to create `.flow/goals/issue-<N>.goal.yaml` and transition to `active`, then echoes `FlowGoal created: issue-<N> at <path> (status: active)`. When the goal already exists, it surfaces the path without overwriting.
- **`/flow:goal evaluate` hint** — when ACs return `last_result.reason: not_executed` (deterministic checks skipped because `flow.goals.executeVerificationCommands: false`), the evaluator output now includes the settings hint to flip the flag, replacing the previous silent skip behavior.

#### New documentation (post-cycle-8)

- `references/flow-goals-quickstart.md` — 5-minute Hello-FlowGoal walkthrough on a synthetic issue (enable → start → inspect → evaluate → verdict)
- `references/migration-v2-to-v3.md` — step-by-step v2 → v3 opt-in across the four independent feature flags (goals, Stop-hook posture, workflows, triggers), with rollback path
- `references/flow-goals.md` — new "Enabling v3 in your project" section with copy-pasteable JSON for `.claude/settings.flow.json`
- `README.md` — new "Get started with v3" link block pointing at the quickstart and migration guide

#### New test

`tests/flow-start-onboarding.test.sh` covers the onboarding detection logic (fresh / settings present / `.flow/` present / both present), the idempotency of both `enable` and `skip` arms (settings file written + re-detection returns `skip`), and the FlowGoal auto-creation gate (create / exists / skip-when-disabled / skip-on-missing-or-invalid issue number). 19 new assertions.

#### Cycle-10 regression fixes (field-feedback hotfix)

Field testing on a separate project surfaced two regressions in the cycle-9 expansion:

- **Onboarding gate detects partial settings** — Phase 0.5 in `/flow:start` now treats a `.claude/settings.flow.json` lacking the `flow.goals` block as "not onboarded yet" and fires the consent prompt. Previously, any existing settings file silently bypassed onboarding, so a project where `/flow:setup` had landed `{"agentTeams": false}` before `/flow:start` was ever run would never see the v3 prompt. New detection: `.flow/` exists → skip; no settings file → prompt; settings file without `flow.goals` block (parsed via `jq -e '.flow.goals // empty'`) → prompt; settings file with `flow.goals` block (any contents, even `{}`) → skip. Conservative jq-unavailable fallback: skip.
- **Settings merge preserves v2 keys** — when the user answers "Enable v3" or "Skip" and a partial file already exists, the new keys are merged via `jq` into the existing file instead of overwriting it. Previously the `cat > settings.flow.json <<JSON` heredoc would silently wipe v2 settings like `agentTeams`, `tiers`, `conventions.commitTypes`. New helper `set_flow_goals()` in `/flow:start` Phase 0.5 uses `jq --argjson req $1 --argjson exe $2 '.flow.goals.requireGoalForStart = $req | .flow.goals.executeVerificationCommands = $exe'` to mutate only the two flags.
- **`context: fork` removed from three command-invoked skills** — `specification-capture`, `holdout-validation`, `runtime-verification` no longer fork. The `Skill(X)` invocation pattern with inline `Inputs:` blocks (used in `start.md`, `pr.md`, `review.md`, `address.md`, `design.md`, `brainstorm.md`) now resolves against the parent's context as intended. Field report: forked subprocess returned "what would you like me to do?" when invoked with full inline args, rendering all three documented-mandatory skills silently optional.
- **Test additions**: `flow-start-onboarding.test.sh` grows by 13 assertions covering partial-settings detection (6 cases: `{}`, v2-only keys, `flow` block without `goals`, empty `flow.goals`, `.flow/` overrides partial settings, malformed JSON), jq-merge preservation (4 assertions on agentTeams/tiers/requireGoalForStart/executeVerificationCommands), and the `context: fork` lint (3 assertions, one per fixed skill).

#### Cycle-11 broader `context: fork` audit

A pointed question — "why was the broader audit deferred?" — surfaced that cycle 10 had stopped at the 3 user-reported failures while 25 other skills carried the same field. Per the [Claude Code docs on skill subagent context](https://code.claude.com/docs/en/skills.md), `context: fork` is only correct when the skill body is a self-contained task directive that captures inputs via `$ARGUMENTS`. None of the 25 remaining skills satisfied that contract; all were in documented-misuse territory. Cycle 11 audits and fixes the broader scope:

- **8 Pattern A skills** (invoked from command markdown via `Skill(X)` references, same bug shape as cycle-10's three): `capability-discovery`, `goal-contract-capture`, `goal-evaluator`, `goal-lifecycle`, `issue-crafting`, `trigger-policy`, `visual-verification`, `workflow-validation`. Of these, 5 (goal-contract-capture, goal-evaluator, goal-lifecycle, trigger-policy, workflow-validation) explicitly declare "The invoking command MUST pass" inputs in their bodies — fork was dropping those inputs entirely, silently. The other 3 are reference-doc / self-contained but gain access to parent context (e.g., git diff state) by running inline.
- **4 disable-invoke skills** (cosmetic cleanup; fork is dormant when `disable-model-invocation: true` prevents autonomous invocation): `merge-and-release`, `pr-lifecycle`, `preflight-checks`, `team-coordination`. Zero behavior change; removes the misleading frontmatter field.
- **13 ambient-only skills deferred**: `architecture-patterns`, `brainstorming`, `branch-and-task-management`, `change-classification`, `code-review-methodology`, `convention-enforcement`, `criterion-verification-map`, `debugging-patterns`, `feedback-resolution`, `goal-evidence-ledger`, `merge-conflict-resolution`, `run-state-management`, `tdd-patterns`. These are listed only in `## Required Skills` blocks (loaded as ambient context, no `Skill(X)` invocation), so fork is dormant unless Claude autonomously invokes them via description matching. Each body needs individual audit (task-directive-with-$ARGUMENTS vs reference) before unforking. Tracked as deferred follow-up; the lint test asserts they still carry `context: fork` to catch accidental removals.

**Test additions**: `flow-start-onboarding.test.sh` grows by 13 assertions (12 fork-lint extensions covering the new fixes + 1 sanity assertion that the 13 deferred skills still carry `context: fork`).

**Cumulative fork-removal scope**: 15 of 28 skills (3 cycle-10 + 12 cycle-11). 13 ambient skills retain fork pending follow-up audit.

#### Cycle-12 self-review fix-forward (paired-reviewer review of cycles 9-11)

Cycle-12 paired-reviewer protocol (Path A: 10 facet agents + 2 holdout-validation lenses) surfaced 17 findings across cycles 9-11. All P1 + P2 fixed in-PR; P3 cosmetic items folded into the same changes where bounded.

**P1 fixes** (load-bearing correctness):
- **Onboarding answer dispatch** (`commands/start.md` Phase 0.5) — the prior `case "$ONBOARDING_ANSWER"` block referenced a variable that never received the `AskUserQuestion` response, so all three arms fell through silently. Restructured as prose-driven dispatch (Claude runs ONE of three documented bash blocks based on the user's chosen option) with explicit halt semantics on `set_flow_goals` failure.
- **Terminal-goal resume guard** (Phase 1) — when `.flow/goals/issue-<N>.goal.yaml` already exists, the gate now parses `lifecycle.status`. Terminal goals (`achieved | failed | cancelled`) emit `FLOW_GOAL_STATE=terminal` and surface a six-field escalation rather than silently attempting to "resume" an immutable goal.
- **Post-write verify after `Skill(goal-contract-capture)`** (Phase 1) — the "FlowGoal created" echo now fires only after confirming `$GOAL_PATH` exists AND `lifecycle.status == active`. Skill silent failure no longer produces a false-positive visibility line.
- **Symlink defense on settings file** (`set_flow_goals` helper) — refuses to write through `.claude` or `settings.flow.json` if either is a symlink, matching the O_NOFOLLOW pattern in `bin/journal-record.sh`. TOCTOU re-check before the actual write.
- **`executeVerificationCommands` gate scope clarified** — the docs in `commands/goal.md`, `references/flow-goals.md`, `references/flow-goals-quickstart.md` previously claimed the flag governs `/flow:goal evaluate`. The implementation only honors it in the Stop hook's `bin/flow-run-deterministic-checks.sh` (matching `schema.json:309`). Docs corrected to say the flag governs the Stop hook path; `/flow:goal evaluate` executes verification commands when present regardless.
- **README v3 prompt-firing claim corrected** — README previously said "v2 projects with an existing settings file never see the prompt"; cycle-10 introduced partial-settings detection that fires the prompt when the existing file lacks a `flow.goals` block. README and `migration-v2-to-v3.md` now describe the actual behavior with a carve-out.

**P2 fixes**:
- **jq-absent fallback regression** (`set_flow_goals`) — when the file exists and jq is unavailable, the helper refuses to write rather than overwrite v2 keys with a heredoc fallback. Closes the gap where cycle-10's "v2 keys preserved" claim applied only to the jq-present path.
- **Concurrent-write race** — wrapped the read-modify-write in `flock -x` with a PID-scoped tmpfile and explicit `mv`/jq error handling, so two parallel `/flow:start` invocations cannot lose data.
- **`skill-manifests.md` drift** — the "Domain Skills Inventory" table is now synced with current SKILL.md frontmatter state (15 inline + 13 fork + 4 disable-model-invocation), with explanatory header noting the cycle-10/11 unfork scope. Added 13 v3 skills missing from the table entirely.
- **`jq -e` stderr handling** + **`cascade-resolve.sh` existence check** — both error paths now surface `FLOW_ONBOARDING_ERROR=` / `FLOW_GOAL_ERROR=` lines instead of silently degrading. cascade-resolve absence halts Phase 1 with a `FLOW_GOAL_STATE=blocked` exit.
- **`migration-v2-to-v3.md` "no change" carve-out** — added a section explicitly documenting the v2-visible behavior change (first-run prompt for v2-with-partial-settings users) and how to pre-empt it.
- **"Rolling back" destructive snippet fix** — added a jq-merge example so users don't wipe v2 settings by copy-pasting the disable JSON.

**P3 fixes** (folded into above where bounded):
- Per-skill enumeration of the 13 deferred ambient skills (replacing opaque count assertion) — the test now reports which skill drifted.
- Added inverse-direction assertion catching a new fork-using skill outside the 13 deferred + 15 fixed set.
- Added 3 new partial-settings edge cases: array root (`[]`), `flow.goals: null`, and the previously-tested malformed JSON.
- Added 2 new `set_flow_goals` direct tests: jq-absent refusal + symlink refusal.

**Not addressed** (intentionally deferred to follow-up, not regression):
- Orphaned `agent:` field on 15 unforked SKILL.md files — dead frontmatter, no behavior impact. Cosmetic cleanup tracked in follow-up.
- CHANGELOG cycle-9 heading-shape inconsistency (no `#### Cycle-9` heading vs cycle-10/11) — purely indexing style.
- End-to-end `/flow:start` integration test — convention across the suite is to lift bash blocks; adding an end-to-end runner is a suite-wide change.

**Test additions**: `flow-start-onboarding.test.sh` grew by 20 assertions (45 → 65): 3 new edge cases (array, null, refined malformed), 5 set_flow_goals direct tests, 12 per-skill deferred-audit assertions (replacing 1 count assertion = net +12). Suite total: 478 → 498 pass.

**Self-review verdict**: All 6 P1 + 6 P2 + 5 P3 findings either fixed or explicitly documented as deferred with rationale. Cycle 12 converged to zero outstanding findings.

#### Cycle-13 — logical-usability assessment fixes (all 16 findings, P1+P2+P3)

A logical-usability assessment after cycle-12 surfaced 16 findings spanning integration gaps (4 P1), contract drift (8 P2), and polish (4 P3). All addressed in-PR per the no-scope-deferral feedback. Decisions locked via AskUserQuestion:

- Scope: All 16 findings (P1+P2+P3)
- F4: Workflows documented as inspectable contracts (not enforced gates); `completion_gate.requires` renamed to `completion_gate.documented_requirements`
- F5: Single "Enable v3" enables goals + workflows together; triggers stay separate opt-in (they can fire shell)
- F6: Helper is single source for verdict persistence; skill returns structured verdict and never writes
- F9: Implement stuck-detection (saner default than removing the contract)

**P1 fixes** (integration gaps):

- **F1 — FlowGoal gate in `/flow:pr` and `/flow:merge`**: `pr.md` Phase 1 surfaces a `### FlowGoal State` section reading `bin/flow-active-goal.sh`. Phase 4 step 7a fires AskUserQuestion when the gate blocks (Run /flow:goal evaluate / Create PR with not-yet-achieved status / Cancel). `merge.md` Phase 1 extends the finding-ledger gate with a parallel `### FlowGoal Gate` block; the BLOCKED display gains a FlowGoal row. Gated behind `flow.goals.requireGoalForStart` — v2 projects (flag false/unset) see no behavior change.
- **F2 — `### FlowGoal State` + `### Recent Runs` in `/flow:status`**: New `!`-block sections after `### Decision Journal`. FlowGoal State surfaces active goal + per-AC status via `bin/flow-active-goal.sh --ac-summary`. Recent Runs lists last 3 entries from `.flow/runs/<ISO-id>/` with verdict + activity count. Both gated behind `flow.goals.enabled`; v2 mode → `STATE=disabled`.
- **F3 — Goal failure pattern analysis in `/flow:learn`**: Phase 1 enumerates `.flow/goals/*.goal.yaml` + `.flow/runs/*/events.jsonl`. Phase 2 adds a `Goal Failure Patterns` category covering recurring failed ACs (same `verification_command` failing across 3+ goals), stuck-detection hits, `not_executed` ACs, and path-boundary violations. Pattern qualifies same as decision patterns (≥2 occurrences + evidence citations).
- **F6 — Verdict persistence consolidated to a single helper**: Eliminates the prior 3-way race (skill, command, hook all wrote `last-verdict.json`; last writer won, skill's verdict silently discarded). `goal-evaluator` SKILL.md Step 8 rewritten: skill returns structured verdict and does NOT write. Command (`goal.md`) and Stop hook (`flow-goal-evaluator.sh`) each invoke `bin/flow-record-verdict.sh` directly. Two callers, one helper, one write per turn.

**P2 fixes** (contract drift):

- **F4 — `completion_gate.requires` renamed to `completion_gate.documented_requirements`**: The legacy name implied enforcement; the field is advisory documentation. Renamed across `workflow.schema.json`, 7 plugin workflow YAMLs, `flow-workflows.md` docs. `workflow-validation` SKILL.md gains a v3.0.x migration shim — YAMLs with the legacy field are accepted with a stderr deprecation warning. Support drops in v3.1.
- **F5 — Onboarding enables goals + workflows together**: `/flow:start` Phase 0.5 "Enable v3" arm now invokes a new `set_flow_workflows_enabled` helper after `set_flow_goals` succeeds. Both go through atomic jq-merge + flock. Skip arm leaves `flow.workflows` untouched (preserves user's existing setting). Triggers stay separate opt-in — they can fire shell, so a single Enable answer doesn't grant trigger autonomy. Confirmation message tells the user how to enable triggers later.
- **F7 — `delta` semantics documented**: New "Verdict delta semantics" section in `references/flow-goals.md` defines `made_progress | unchanged | regressed` values + computation rules + consumers (stuck detection, /flow:learn, /flow:goal status). `goal.md` status output template gains a `Delta:` line.
- **F8 — Throttle event logging**: `flow-goal-evaluator.sh` throttle path now appends a `throttle-block` event to the active run's `events.jsonl` so `/flow:learn` can detect projects frequently hitting the throttle. Inline best-effort RUN_ID resolution via `bin/flow-active-goal.sh`. `references/stop-hook-goal-enforcement.md` gains a "Throttle event log" subsection documenting the schema.
- **F9 — Stuck-detection implemented in the hook**: New `_check_stuck` helper in `flow-goal-evaluator.sh` increments a per-run counter on `delta == "unchanged"`, resets on other deltas, transitions the goal to `lifecycle.status: failed` when counter reaches `flow.goals.failAfterStuckTurns` (default 3). Counter state at `.flow/runs/<id>/stuck-counter`. Emits `stuck-detection-fired` event. Integrated into both must-pass-fail and judge not_achieved paths — on stuck, hook emits approve instead of block (goal is terminal; further iteration moot).
- **F12 — Tier Classification audit + lint test**: Added `## Tier Classification` sections to 6 commands missing them (`goal.md`, `resume.md`, `run.md`, `trigger.md`, `watch.md`, `workflow.md`). New `tests/flow-tier-classification-lint.test.sh` runs in CI; catches future regressions.
- **F13 — Trigger target workflow cross-reference**: `trigger-policy` SKILL.md gains Step 7 — verifies `trigger.target.workflow` resolves to an existing workflow YAML (plugin or project-local). Hard fail. Catches typos at trigger-create time rather than at runtime when `/flow:run trigger <id>` dispatches.
- **F16 — Test coverage for all 14 changes**: 7 new test files + 1 extended; 91 new assertions (498 → 589 pass).

**P3 fixes** (polish):

- **F10 — Tier 2 confirm on terminal-state transition**: `goal-evaluator` SKILL.md Step 6 contract updated — skill writes lifecycle only for non-terminal states. Terminal verdicts (`achieved`/`failed`) return a `proposed_transition`; the command fires AskUserQuestion with Confirm | Re-evaluate | Cancel. Stop-hook evaluator-loop excluded (no AskUserQuestion in hook context — emits approve + next-step hint).
- **F11 — Hard-warn on missing jsonschema**: `bin/flow-goal-record.sh` now emits a one-line stderr WARN when `import jsonschema` fails. Idempotent via module-level sentinel. Previously silent skip masked the validation degradation.
- **F14 — Workflow + trigger quickstarts**: Two new files mirroring `flow-goals-quickstart.md` shape — `flow-workflows-quickstart.md` (5-minute walkthrough of `/flow:workflow list|inspect|validate|graph` + project-local overrides) and `flow-triggers-quickstart.md` (5-minute walkthrough of `/flow:watch pr <N>` + `/flow:trigger` lifecycle + watch-mode `/loop` usage). All three quickstarts cross-link.
- **F15 — Validation errors emit source path + example**: `workflow-validation` SKILL.md violations now include `source_file` + `example` fields. `commands/workflow.md` renders source path + corrected YAML snippet per violation.

**Test additions**: 7 new test files + 1 extension = +91 assertions (498 → 589 pass). New files: `flow-active-goal.test.sh` (14), `flow-tier-classification-lint.test.sh` (2), `flow-workflow-completion-gate-rename.test.sh` (4), `flow-goal-record-jsonschema.test.sh` (2), `flow-throttle-stuck-presence.test.sh` (4), `flow-trigger-cross-ref.test.sh` (2), `flow-pr-merge-goal-gate.test.sh` (4), `flow-status-learn-v3.test.sh` (4). `flow-start-onboarding.test.sh` extended by 7 (F5 verification).

**Self-review verdict**: All 4 P1 + 8 P2 + 4 P3 findings (F1-F16) addressed in this cycle. Cycle 13 converges with 589/589 tests passing.

#### Cycle-14 — paired-reviewer fix-forward (18 findings across security, correctness, tests)

Cycle-13's Path A paired-reviewer self-review surfaced 18 additional findings (6 security P1, 6 correctness P1, 6 P2). Per the user's no-deferral rule, all addressed in-PR.

**Security (P1)**:
- **SEC-1 — `scope.run_id` path-traversal**: schema now constrains run_id to `^[A-Za-z0-9][A-Za-z0-9_.-]{0,127}$` so the value can't traverse out of `.flow/runs/<id>/` when interpolated into bash path expressions. Defense-in-depth bash reject in `flow-goal-evaluator.sh` for the jsonschema-unavailable path.
- **SEC-2 — `events.jsonl` symlink defense**: both throttle-block (F8) and stuck-detection-fired (F9) writes now refuse to append if the file is a symlink. Previously the bash `>>` followed symlinks, creating a write primitive for any user-writable target.
- **SEC-3 — Python injection via `$THROTTLE_GOAL_PATH`**: converted the `python3 -c "...'$VAR'..."` heredoc to `python3 - "$VAR" <<'PYEOF' ... sys.argv[1] ... PYEOF` argv pattern. Matches the safe pattern used elsewhere in the same file. Stuck-counter writes also gain `[ -L ]` symlink defense.
- **SEC-6 — `trigger.target.workflow` + `trigger.target.goal` path-traversal**: schema constrains both to `^[a-z0-9][a-z0-9-]{0,63}$` (matches `metadata.id` pattern). Closes the cross-reference probe vector.

**Correctness (P1)**:
- **F1 — `--ac-summary` pipe + newline sanitization**: pipe characters in AC fields used to silently inject extra columns into the documented `<id>|<status>|<evidence_ref>|<last_result>` contract. Now replaced with U+2502 (visual fidelity, parser-safe). Malformed AC shapes (string instead of dict) skipped instead of crashing.
- **F2 — `/flow:status` Recent Runs `tac` fallback**: previous `... | tac 2>/dev/null || ... | tail -3` silently produced oldest-first when `tac` was missing on macOS. Now uses awk-based reverse for portable most-recent-first ordering.
- **F2 — F5 partial-onboarding atomic write**: cycle-13's two-helper sequence (`set_flow_goals` + `set_flow_workflows_enabled`) had a partial-success failure mode where `flow.goals` landed but `flow.workflows` didn't. Refactored to single helper with 3rd arg (`workflows: "true"|"false"|"skip"`) writing all keys in one jq merge. Plus mktemp instead of PID-scoped tmpfile (SEC-V6), cleanup trap, and post-merge JSON validation before mv.
- **F1 — F9 lifecycle preserves `turns_evaluated`**: stuck-detection now reads the existing `turns_evaluated` and writes it back in the failed lifecycle fragment (was hard-coded to 0, losing iteration history `/flow:learn` needs).
- **F7 — F9 stuck-transition no longer lies on failure**: when `flow-goal-record.sh --update-lifecycle` fails, the hook returns 0 (keep block loop active) instead of emitting "lifecycle transitioned to failed" — which was a lie when the write didn't happen.
- **F2 — F9 stuck-counter write fail-closed**: previously `|| true` masked counter-write failure, letting in-memory increment diverge from on-disk state and trapping the user in infinite continuations. Now fail-closed (treat as stuck) when the write fails.
- **F4-COVERAGE — workflow-validation migration shim unreachable**: cycle-13 documented an in-memory `requires → documented_requirements` shim but then invoked `python3 -m jsonschema -i <file> <schema>` which re-read the file from disk, bypassing the shim entirely. Now SKILL.md shows the canonical inline-Python invocation that runs the shim and jsonschema in the same process.
- **F3 — both-fields-present migration**: shim now drops legacy `requires` with WARN when `documented_requirements` is also present (was opaque schema error).

**P2 cluster**:
- **SEC-V4 — cascade-resolve null vs false**: settings cascade could not distinguish "absent" from "explicit false" — both jq `// empty` and `// null` operators fire on null/false, so a higher-precedence source could never override a lower source's true with false. Two-part fix: (a) `cascade-resolve.sh` now treats jq output of `"null"` as not-found (was only treating empty string); (b) 19 boolean-flag call sites converted from `.flow.X // empty` to bare `.flow.X` so jq outputs `false`/`true`/`null` verbatim and cascade routes each correctly.
- **F11-SENTINEL — jsonschema WARN dedup**: cycle-13's `_JSONSCHEMA_WARN_EMITTED` Python sentinel was per-process; since each bash call spawned a fresh Python, WARN fired on every `/flow:goal` command. Now per-day file sentinel at `$TMPDIR/flow-warn-jsonschema-USER-DATE` survives across invocations. TMPDIR (not HOME) so isolated-HOME tests don't break Python user-site-packages lookup.
- **F11-INCONSISTENCY — sibling helpers**: `flow-record-activity.sh` and `flow-record-evidence.sh` were silently swallowing jsonschema ImportError while `flow-goal-record.sh` warned — divergent from F11's "surface the degradation" rationale. All three writers now use the same per-day sentinel.
- **F5 — fresh-file atomic write**: cycle-13's `printf > $SETTINGS` for new settings files was non-atomic; signal mid-write would leave partial content. Now goes through tmpfile + jq-empty-check + mv like the merge path.

**Convention polish (P3)**:
- Cycle-13 test file headers converted from "Source-presence tests for cycle-13 F<n>" to the established "Tests for plugins/flow/<exact-path>" convention.
- Three quickstart `Next steps` sections converted from bare-backtick filenames to clickable markdown links matching project precedent.

**Test coverage (F16 upgrade)**:
- New `flow-cycle14-behavioral.test.sh` provides 33 fixture-driven assertions for the cycle-13 source-presence-only tests:
  - F4 migration shim runs full Python pipeline against schema (legacy `requires` + both-fields cases)
  - F9 stuck-counter increment/reset semantics + symlink defense
  - F10 `proposed_transition` contract + three-option AskUserQuestion
  - F1 pr.md goal-gate state vocabulary (5 states)
  - F8 hook source contains both event types + 3+ symlink-guard sites
  - SEC-1/SEC-6 schema patterns verified at the property level
  - SEC-V4 cascade-resolve explicit-false recognition

**Test totals**: 589 → 622 (+33). Cycle-14 self-review verdict: zero outstanding findings; all 18 paired-reviewer findings addressed in-PR.

#### File-tree additions

- `plugins/flow/schemas/v1/` — 6 schemas (goal, run, activity, evidence, workflow, trigger)
- `plugins/flow/workflows/` — 7 workflow YAMLs
- `plugins/flow/triggers/templates/` — 3 trigger templates
- `plugins/flow/references/` — 5 new references (flow-goals, stop-hook-goal-enforcement, flow-runtime-state, flow-workflows, flow-triggers)
- Root `.gitignore` — `.flow/runs/`, `.flow/evidence/`, `.flow/triggers/*.local.yaml` gitignored; `.flow/goals/`, `.flow/workflows/`, non-`.local` triggers tracked

#### Migration

v3.0 is **purely additive**. Existing v2.x users see no breaking changes; opting into v3 features is a settings flag (`flow.goals.requireGoalForStart`, `flow.workflows.enabled`, `flow.triggers.enabled` — all default `false` or to safe v2.x-compatible values). To roll back entirely, set `flow.runtime.enabled: false` and `flow.goals.enabled: false`.

#### Pre-GA hardening (during PR #109 self-review)

Iterative paired-reviewer self-review converged the 3.0.0 surface against:

- **Independence Protocol enforcement** — new `bin/_flow_evidence_bundle.py` assembles the judge prompt from goal contract + deterministic report + evidence sidecars only; the conversation transcript is never read. All untrusted content is wrapped in `<<<UNTRUSTED_*>>>` fences; the judge's `--disallowedTools '*'` plus `tools: []` in the agent spec is the security boundary.
- **`last-verdict.json` producer + cross-judge enforcement** — `bin/flow-record-verdict.sh` is invoked from every verdict-producing site (evaluator-loop hook on all 3 exit paths; `/flow:goal evaluate` after the skill produces a verdict). Assembler emits `### Evidence coverage analysis` headers with per-AC classification (`deterministic | mixed | judge_only | none`); judge-only ACs are flagged `CROSS-CHECK REQUIRED`.
- **Schema enum coverage + `_safe_ac_id` + orphan-AC + malformed-AC surfacing** in the assembler.
- **Symlink defenses everywhere** — `O_NOFOLLOW` on every file read and tempfile write; `-L` directory checks before+after `mkdir -p`; rejected symlinked goal YAMLs trigger safe-fallback.
- **`timeout(1)` detection** for evaluator-loop mode — hook detects `timeout` or `gtimeout` and degrades with platform-aware install guidance (`brew install coreutils` on Darwin; `apt/dnf/apk add coreutils` on Linux) when neither exists.
- **Integration harness** for evaluator-loop active mode — `tests/lib/mock-claude.sh` PATH-shim, 6 verdict fixtures, 25 test cases covering every documented exit path.

#### Test totals

622 assertions pass, 0 fail (initial v3 baseline 259 → 433 after iterative self-review → 452 after post-cycle-8 onboarding + docs → 465 after cycle-10 regression fixes → 478 after cycle-11 broader fork audit → 498 after cycle-12 paired-reviewer self-review fix-forward → 589 after cycle-13 logical-usability fixes → 622 after cycle-14 paired-reviewer fix-forward). Tests cover JSON schemas, atomic write helpers, Stop hook behavior, the integration harness (full `claude` mock for evaluator-loop active mode), the fresh-install onboarding detection, partial-settings detection + merge (with array/null/malformed edge cases), the `set_flow_goals` helper direct (jq-absent refusal + symlink refusal), the `context: fork` skill-frontmatter lint (15 fixed + 13 deferred-audit per-skill + inverse-drift detection), `bin/flow-active-goal.sh` (all 4 output modes, symlink defense, degenerate-state), Tier Classification convention lint, `completion_gate.documented_requirements` rename + schema acceptance, jsonschema-unavailable WARN, throttle/stuck source-presence, trigger cross-reference, /flow:pr + /flow:merge goal gate presence, /flow:status + /flow:learn v3 sections.

#### What's deferred (after cycle 13)

- Integration of FlowRun creation + FlowGoal auto-creation into the remaining commands (`debug.md`, `address.md`, `review.md`, `release.md`). `start.md` is wired (see "First-run consent prompt + integration into `/flow:start`" above). `pr.md` and `merge.md` gain goal-state visibility + gating in cycle 13 F1; full FlowRun creation in these commands is deferred.
- ~~`/flow:status` and `/flow:learn` extensions to read from `.flow/`.~~ — completed in cycle-13 F2 + F3.
- Recovery / stuck-goal documentation (`references/recovering-stuck-goals.md`).
- Consolidated cost-comparison table for the three Stop-hook modes in a single page.
- `/flow:watch` post-creation `AskUserQuestion` confirmation step.
- Polyglot Windows wrapper for hook scripts (separate cleanup PR).
- Per-skill / per-command unit tests for workflow / run-state / trigger surfaces.
- `context: fork` audit across the remaining 13 ambient-only skills (`architecture-patterns`, `brainstorming`, `branch-and-task-management`, `change-classification`, `code-review-methodology`, `convention-enforcement`, `criterion-verification-map`, `debugging-patterns`, `feedback-resolution`, `goal-evidence-ledger`, `merge-conflict-resolution`, `run-state-management`, `tdd-patterns`) — fork is dormant for these because they're only loaded via `## Required Skills` (no `Skill(X)` invocations); each body must be individually classified before any fork-removal action.
- Auto-log compaction (50+ `<!-- auto-log: -->` lines per session reduced to one rolled-up entry per phase).
- Review fan-out extracted as a shared skill (`/flow:pr` Phase 3 and `/flow:review` Path B currently duplicate the 5-agent dispatch).
- Cross-cycle pattern linker for findings (finding-id stability + "same pattern as cycle N-1" detector).
- Structured Tier 3 override-with-rationale option in `/flow:merge` and `/flow:release`.
- Journal `## Lessons Learned` section appended at `/flow:merge` or `/flow:learn`.
- Defense-in-depth: hard-fail when a `Skill(X)` invocation returns empty / "what would you like me to do?" instead of silently accepting the skip.

---

## 2.4.0 (2026-05-19)

### Behavior change — LLM Operator Principles

The flow plugin now treats Claude as an LLM operator that does not tire. Three structural shifts close the deferral and time-estimation patterns observed in v2.3.x usage despite the existing "P3 not deferrable" policy.

#### New skill: `llm-operator-principles`

A new foundational skill at `skills/llm-operator-principles/SKILL.md` is consulted by every `/flow:*` command. It encodes:

- **Convergence = zero findings, not exhausted budget.** Iteration ceilings are safety nets, not budgets.
- **In-PR fix by default for all findings.** Finding triage (P1/P2/P3 disposition) is NEVER a valid escalation trigger.
- **Calendar-time estimates prohibited.** PR bodies, decision-journal entries, escalations, and resolution comments MUST NOT include weeks/days/hours/sprints/ETAs.
- **Multi-PR sequencing is the user's call.** Default to one PR that resolves all findings.

#### Settings changes

- `fixForwardMaxIterations` default raised from `2` to `10`
- `reviewCycleLimit` default raised from `3` to `10`
- New flag `autonomous` (default `false`) — when `true`, removes `AskUserQuestion` interruptions for any decision the agent can resolve under the operator principles. Recommended for sole-maintainer repositories.
- New flag `minimalScope` (default `false`) — when `true`, restores the original follow-up-issue workflow for cosmetic P3 in untouched files only. P1/P2 findings still fix in-PR even in this mode.

#### Command changes

- `commands/address.md`, `commands/review.md`: the "Create a follow-up issue?" `AskUserQuestion` prompts are removed in default mode. Cosmetic P3 in untouched files is fix-if-bounded (<10 lines) or documented inline in the PR body. `minimalScope: true` restores the original workflow.
- `commands/pr.md`: removed the "after 2 fix iterations, remaining P2 become Known issues" deferral path. P2s are fixed until zero remain.
- All six commands (`start`, `address`, `pr`, `review`, `commit`, `merge`) reference `llm-operator-principles` as the first required skill.

#### Reference changes

- `references/escalation-format.md`: the `Time sensitivity` field is replaced by a `Blocking?` field (yes/soft/no, no calendar verbs). Finding triage is explicitly added under "When escalation IS NOT required."
- The same anti-deferral and anti-estimation language is propagated to `skills/code-quality-principles`, `skills/feedback-resolution`, `skills/code-review-methodology`, `skills/evidence-based-development`, `skills/autonomous-workflow`, `skills/specification-capture`, and `commands/commit.md`.

#### Template changes

- `templates/pr-body.md`: HTML-comment guard forbids calendar-time estimates in any field.

#### Migration

**Behavior change for unpinned configs.** Existing `.claude/settings.flow.json` files that explicitly pinned `fixForwardMaxIterations` or `reviewCycleLimit` to the old defaults (2 / 3) keep their pinned values — the cascade honors local settings. Configs that did not pin these keys (relying on plugin defaults) will see the new 10 / 10 ceilings on first run. Review against the new safety-net framing: ceilings are no longer planned stop points; reaching them is the signal that you have hit **genuine non-convergence** (see `skills/llm-operator-principles/SKILL.md` § Genuine non-convergence).

To restore v2.3.x behavior, set in `.claude/settings.flow.json`:

```json
{
  "fixForwardMaxIterations": 2,
  "reviewCycleLimit": 3,
  "minimalScope": true
}
```

#### Additional changes from in-PR self-review (fix-forward on PR #107)

The first run of `/flow:review` under the new operator principles surfaced five findings; all were fixed in-PR per the new defaults (no deferral). Notable additions:

- `bin/flow-escalate.sh` — `--blocking` now enforces a `yes|soft|no` value space. Without this guard, a caller passing `--blocking "by Friday"` would defeat the calendar-time-rename's purpose. Test 8 covers the enforcement (5 invalid + 3 valid values).
- `bin/flow-escalate.sh` — trailing-flag detection via `require_value` helper. A trailing flag like `flow-escalate.sh ... --blocking` (no value following) now produces "`--blocking requires a value`" instead of the misleading missing-fields message. Test 9 covers this path.
- `skills/llm-operator-principles/SKILL.md` and `commands/address.md` — new "Genuine non-convergence" guidance defining the ONE case where an iteration ceiling becomes a stop point: same findings persist 3 iterations in a row AND `fixForwardMaxIterations` is reached. Closes the silent-failure gap where the LLM could either silently exceed the ceiling or exit with unresolved findings.

Closes #106.

## 2.3.1 (2026-05-08)

### Bug fixes

- **Plugin settings cascade unified to standard Claude Code precedence (#101).** Originally reported as "Path A paired-reviewer gate unreachable for marketplace installs": `commands/review.md`'s `agentTeams` gate read `${CLAUDE_PLUGIN_ROOT:-plugins/flow}/settings.json` only, and `CLAUDE_PLUGIN_ROOT` is not exported into the bash subshell that runs the gate, so the fallback resolved to a directory that doesn't exist in the user's repo. The same broken single-source pattern was present in five other consumer sites (`commands/merge.md`, `commands/status.md`, `bin/journal-record.sh`, three hook scripts, and `agents/convention-checker.md`).

  The original threat model justifying the "trimmed cascade" — a hostile fork PR committing `.claude/settings.flow.json` to escalate gates after `gh pr checkout` — was overengineered. Claude Code's standard convention is to honor the full settings cascade and let reviewers see settings changes in the PR diff like any other repo file. The fix replaces the trimmed-cascade pattern with the standard Claude Code precedence (highest first):

  1. `.claude/settings.flow.local.json` — project-local, gitignored (your machine-local pin)
  2. `.claude/settings.flow.json` — project-shared, committed (team defaults)
  3. `$HOME/.claude/settings.flow.json` — user-global, cross-project default
  4. `${CLAUDE_PLUGIN_ROOT}/settings.json` — plugin default

  First non-empty value wins. Applies uniformly to every flow setting — no special-cased exclusion for any key.

  Files updated: `commands/review.md` (agentTeams gate), `commands/merge.md` (markerTrust gate), `commands/status.md` (markerTrust + journal.dir), `commands/learn.md` (journal.dir + learning.proposalDir), `commands/explain.md` (journal.dir), `agents/convention-checker.md` (conventions.commitTypes), `bin/journal-record.sh` (journal.dir), `hooks/scripts/{log-commits,log-file-changes,session-end-learn}.sh` (journal.dir + learning.enabled).

  The two-key gate for `agentTeams` is preserved at the env-var layer: enabling Path A still requires `CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS` set in the user's shell on top of `agentTeams: true` from any source. The env var alone (no `agentTeams: true` anywhere) cannot enable Path A.

  `agentTeams` gate gained a three-state diagnostic distinguishing (a) plugin not installed, (b) `CLAUDE_PLUGIN_ROOT` set but pointing at a missing path, (c) all four cascade files exist but none sets the key. Each variant names the exact paths checked.

  `merge.md` and `status.md` markerTrust gates now surface JSON parse errors per-source (matching the agentTeams gate pattern) — `WARN: failed to parse $SETTINGS_PATH (jq exit=$JQ_EXIT, error: ...)` rather than silently swallowing parse errors and treating them identically to "key absent."

- **`commands/setup.md` rewritten to align with the standard cascade.** Previous setup wrote `agentTeams` and `conventions.commitTypes` into the project-shared file but then those keys were excluded by the trimmed-cascade pattern. With the cascade unified, all flow keys are valid in `.claude/settings.flow.json` and team-shareable. Phase 2 now writes the full default set including `agentTeams: false`, `conventions.commitTypes`, `merge.markerTrust.allowedAssociations`, `journal.dir`, and `learning.proposalDir`. Phase 6 summary describes the four-tier override hierarchy users can use to customize.

- **`${HOME:-/nonexistent}` defensive default** applied at every USER_SETTINGS construction site (15+ loops across .md commands, .sh hooks, and bin/ scripts). Catches `set -u` / `env -i` invocations where `$HOME` could otherwise abort the gate with "unbound variable" instead of degrading to the safe "user-tier file does not exist" path.

### Documentation

- `references/gate-configuration.md` — replaced the "Trimmed-Cascade Settings Keys" section with a "Settings Cascade" section documenting the standard four-tier precedence. The `merge.markerTrust.allowedAssociations` row in the gate config table updated. New worked examples for "Persistent personal opt-in" (using `.local.json` or `$HOME`) and "Team-wide opt-in" (using committed `.json`).

### P3 cleanup (cycle 2 review pass — pre-merge)

Address the P3 findings raised during the cycle-2 self-review before landing:

- **F4/ERR-8 — `agentTeams: null` semantic.** A user writing `"agentTeams": null` likely means "use the default", not "definitively no". The gate now treats `null` as absent (falls through to next source) rather than triggering the `non-canonical value` WARN. New test S7b verifies this.
- **F5 — gate-configuration.md ordering inconsistency.** The "Settings File Locations" section listed cascade with plugin first / local last; the new "Settings Cascade" section uses highest-first ordering. Aligned both to the highest-first form so the document is internally consistent.
- **F6 — three-state diagnostic gap.** When `CLAUDE_PLUGIN_ROOT` was set to a missing path AND user-tier files existed without the key, the gate fell into the catchall message and never named the broken plugin root. Now tracks `PLUGIN_ROOT_BROKEN` explicitly and emits a WARN naming the path even when user-tier files are present. New test S9 verifies this.
- **SEC-1 — high-risk markerTrust values warn at gate time.** When the resolved trust list contains `NONE`, `FIRST_TIMER`, `FIRST_TIME_CONTRIBUTOR`, or `MANNEQUIN`, the gate emits `LEDGER_WARN: trust list ... includes high-risk values [...]` on stderr at every merge attempt. PR-diff visibility remains the primary defense; the WARN raises the signal so a maintainer cannot accidentally miss it. New test S4b verifies this.
- **SEC-3/ERR-6 — `journal.dir` path-traversal warn.** When the resolved `journal.dir` contains `..` path segments, `bin/journal-record.sh` emits a WARN to stderr. Defense-in-depth — the cascade visibility is the primary defense, but a `journal.dir: "../../tmp/x"` value would silently write artifacts outside the repo without this WARN.
- **ERR-5 — `gh api` exit-code coverage in `commands/merge.md`.** The untrusted-counting `gh api` calls didn't capture their exit codes via `${PIPESTATUS[0]}`. A network blip during those secondary calls would silently treat as "no untrusted markers" rather than failing closed. Now captures `GH_EXIT_RES_U` and `GH_EXIT_REV_U` and includes them in the fail-closed condition.
- **ERR-9 — `commitTypes` array type-check.** `agents/convention-checker.md` previously crashed jq's `join("|")` step if `commitTypes` was a non-array (e.g., string typo). Now wraps in `if type == "array" then join("|") else empty end` so non-array values silently fall through to the next cascade source.
- **ERR-4 — extracted shared cascade-resolve helper.** New `plugins/flow/bin/cascade-resolve.sh` (with 12 regression tests at `tests/cascade-resolve/test.sh`) reads any settings key from the standard cascade with parse-error WARN surfacing on stderr. Refactored 9 simple cascade-loop sites (3 markdown commands, 1 agent, 1 bin script, 3 hook scripts, 1 hooks site reading two keys) to call the helper. The 2 security-critical gate sites (`commands/review.md` agentTeams gate, `commands/merge.md` markerTrust gate) keep their inline implementations because they need source-tracking and specialized boolean handling. Removes the diagnostic asymmetry where 9 sites silently swallowed parse errors via `2>/dev/null` while the gate sites surfaced them.

### Self-review fix-forward (cycle 2 review pass)

- **P1 — `commands/merge.md` markerTrust fall-through emitted `FINDING_LEDGER_BLOCK:` on stdout.** When one tier had an invalid `markerTrust.allowedAssociations` (e.g., empty array) AND the gate fell through to a valid lower tier with a working trust list, the gate still printed `FINDING_LEDGER_BLOCK:` on stdout. The downstream merge gate scans stdout for that prefix and would treat this as a hard block — even though the cascade fall-through resolved a valid trust list. Fixed: emit `LEDGER_WARN:` on stderr instead of `FINDING_LEDGER_BLOCK:` on stdout when fall-through succeeds. The `FINDING_LEDGER_BLOCK:` prefix is now reserved for cases where the merge gate genuinely cannot proceed (gh API down, ESCALATED markers, untrusted-only markers).
- **P2 — `commands/review.md` agentTeams gate used `jq -r`** which strips JSON string quotes. A typo like `{"agentTeams": "true"}` (quoted string instead of boolean) would silently match the `case true)` arm and enable Path A. Fixed: use `jq -c` so the quoted string remains `"true"` and routes to the catchall `*)` WARN. Updated test S8 verifies this.
- **P2 — `commands/setup.md` did not add `.claude/settings.flow.local.json` to `.gitignore`.** A downstream user running `/flow:setup` in a fresh repo would create their personal-pin file at the documented location and have it staged for commit by default — defeating the cascade's "project-local is gitignored, your machine-local pin" property. Fixed: setup now appends the entry to `.gitignore` (idempotent — only if missing).
- **P2 — `commands/setup.md` could silently override user-global preferences.** Under the unified cascade, project-shared overrides user-global. Setup writing `agentTeams: false` (or any other key matching the plugin default) would silently override a user's `$HOME/.claude/settings.flow.json` preference. Fixed: setup reads user-global first and surfaces conflicts via `AskUserQuestion` before writing, with three options (skip the key / write team baseline anyway / cancel).

### New regression tests

- `tests/agentteams-gate/test.sh` (new, 20 assertions) extracts the gate body from `commands/review.md` via `# AGENTTEAMS_GATE_BEGIN` / `# AGENTTEAMS_GATE_END` markers and runs it against scenarios for: marketplace install with `$HOME` override, upgrade survival, project-tier overrides plugin default (S3), project-local overrides project-shared (S3b), full precedence chain (S3c), three-state diagnostic, malformed-HOME fall-through, env-var double-key requirement, and JSON-string vs boolean coercion (S8). The harness runs `bash -n` against the extracted body so a corrupted END marker FATALs instead of silently partial-eval'ing.
- `tests/markertrust-gate/test.sh` (new, 15 assertions) covers the same scenarios for `merge.markerTrust.allowedAssociations`, including project-local-overrides-project-shared precedence and the empty-array fall-through. S4 specifically asserts the gate emits `LEDGER_WARN` on stderr (not `FINDING_LEDGER_BLOCK` on stdout) when an invalid array falls through to a valid lower tier. S4b verifies the high-risk-trust-value WARN.
- `tests/cascade-resolve/test.sh` (new, 12 assertions) verifies the four-tier cascade behavior, parse-error WARN surfacing, default-value handling, and compact-vs-raw output mode of the new `bin/cascade-resolve.sh` helper.

### Test totals

110 assertions across 9 suites (was 89 in 2.3.0). The cycle-2 cascade work added two new gate-test suites (24 + 15 = 39 assertions) and the new cascade-resolve test suite (12 assertions); the older suites kept their counts.

## 2.3.0 (2026-05-06)

### Post-review hardening — cycle 2 (PR #99 `/flow:review` second pass)

A second adversarial review (parallel `code-reviewer` + `security-reviewer` + `convention-checker` + cross-reference auditor) found four reproducible exploit primitives the cycle-0 and cycle-1 passes missed, all post-`gh pr checkout`-of-hostile-fork. Reproduced inline; fixes shipped here.

- **SEC-1: sys.path injection (RCE).** `python3 -c "import yaml"` and `python3 - <<'PYTHON'` heredocs in `bin/journal-record.sh`, `bin/promote-proposal.sh`, and `bin/validate-skill-input.sh` had `sys.path[0] = ''` (CWD). After `gh pr checkout` of a hostile fork, an attacker-shipped `./yaml.py` (or `./jsonschema.py`) at the repo root would shadow the real package on import — full RCE under the user's UID before any of our other defenses ran. Fix: `export PYTHONSAFEPATH=1` near the top of each script (Python 3.11+ honors the env var), plus a defensive `sys.path[:] = [p for p in sys.path if p not in ("", ".")]` filter inside every inline heredoc as a fallback for older Pythons.
- **SEC-2: journal-file symlink read (file exfiltration).** Cycle 1 added `[ -L "$LOCKFILE" ]` defense on the lockfile but the journal file itself was opened with Python's `open()`, which follows symlinks. Attacker pre-stages `.decisions/issue-N.md` → symlink to `~/.ssh/id_rsa` (or `~/.aws/credentials`, `~/.config/gh/hosts.yml`); user runs `/flow:start N`; secret content is read into the new journal body and committed/pushed. Fix: read via `os.open(O_RDONLY | O_NOFOLLOW)` in the inline Python block — open fails atomically with ELOOP if the path is a symlink.
- **SEC-3: hook symlink append (file tampering).** `hooks/scripts/log-commits.sh` and `log-file-changes.sh` write auto-log lines via `>> "$JOURNAL_FILE"`; bash `>>` follows symlinks. Attacker pre-stages `.decisions/issue-N.md` → symlink to `~/.bashrc` or any user-writable file; PostToolUse fires after every Edit/Write/git-commit Claude makes; each invocation appends `<!-- auto-log: ... -->` to the symlink target. Fix: `[ -L "$JOURNAL_FILE" ] && exit 0` before each `>>` redirect in both hooks.
- **F1: lockfile TOCTOU (regression in cycle-1 fix).** The cycle-1 lockfile defense was `[ -L "$LOCKFILE" ]` followed by `exec 9>"$LOCKFILE"` — a TOCTOU window an attacker could exploit by planting a symlink between the check and the redirect. Fix: move the lockfile open into Python and use `os.open(LOCKFILE, O_RDWR | O_CREAT | O_NOFOLLOW, 0o600)` for atomic ELOOP rejection; use `fcntl.flock` on the resulting fd. The bash-layer `[ -L ]` check is now redundant and removed.

Defense-in-depth and quality fixes shipped alongside:

- **SEC-7: HTML-comment injection via attacker-controlled commit subject.** `hooks/scripts/log-commits.sh` interpolated `$LAST_MSG` (latest commit subject from a hostile fork) into an `<!-- auto-log: ... -->` comment. A subject containing `-->` would close the comment early; subsequent markdown would land in the journal that `/flow:explain` and `/flow:review` later feed back to Claude — prompt injection. Same pattern in `log-file-changes.sh` for `$TOOL_NAME` and `$FILE_PATH`. Fix: substitute `-->` → `-- >` and `<!--` → `< !--` before embedding in both hooks.
- **SEC-5: `bin/promote-proposal.sh` dangling-symlink write.** `[ -e "$TARGET" ]` follows symlinks, so a *dangling* attacker-pre-staged symlink at `plugins/flow/skills/learned/<name>/SKILL.md` passes the existence check; subsequent `cp` writes through to an arbitrary user-writable path. Fix: explicit `[ -L "$TARGET" ]` check before the existence check, refusing both states.
- **SEC-8: YAML newline injection in journal metadata.** `bin/journal-record.sh --metadata key=$'value\nline2'` would let `yaml.safe_dump` emit a multi-line block scalar; with a `:` in the value, downstream readers could re-parse as multiple keys. Fix: bash-level `case` to reject newline/CR in metadata pairs at parse time, with a corresponding regression test.
- **F1 atomic-write durability (related).** Added `f.flush() + os.fsync(f.fileno())` before `os.rename` and a best-effort directory `os.fsync` after, so a power loss between rename and durable write cannot leave a zero-length journal behind. Comment updated to match.
- **F2: `runtime-verification` documentation orphan.** `visualVerification.maxIterations` was documented in both `runtime-verification/SKILL.md` and `visual-verification/SKILL.md`. Removed from the runtime skill (which delegates to visual when both run together); single source of truth restored.
- **F4: trimmed-cascade keys not documented.** Added a "Trimmed-Cascade Settings Keys" subsection to `references/gate-configuration.md` listing `journal.dir`, `learning.proposalDir`, and `conventions.commitTypes` with their threat models — the same treatment `merge.markerTrust` already had.
- **F6: `commands/status.md` cascade-coverage gap.** `JOURNAL_DIR` was hardcoded `.decisions`. Now reads the same trimmed cascade as the other eight consumers; users with a non-default `journal.dir` will see correct counts.

### New regression tests (cycle 2)

- `tests/journal-orchestration/test.sh` grew 16 → 22 assertions covering SEC-1 (attacker yaml.py at CWD does not load), SEC-2 (journal symlink rejected with secret-content non-leak verified), SEC-8 (newline metadata rejected), and F1 (lockfile symlink rejected atomically).
- `tests/hooks-symlink/test.sh` (new, 6 assertions) covers SEC-3 (both hooks refuse symlink writes; symlink target content unchanged) and SEC-7 (`-->` neutralized in commit subject before journal embedding).

### Test totals

89 assertions across 8 suites (cycle 0: 75; cycle 1: 77; cycle 2: 89). All pass. The cycle-2 totals replace earlier "75" and "77" references in the PR body.

### New helper scripts (`plugins/flow/bin/`)

- `flow-escalate.sh` — CLI utility that formats canonical six-field Proactive-Autonomy escalations (Situation, What I tried, Options, Recommendation, Time sensitivity, Risk) per `references/escalation-format.md`. Output is a markdown body suitable for `AskUserQuestion`. Validates required fields and option grammar (`<n>: <text>`); exits 0/1/2 with clear stderr. Available for ad-hoc human use; commands continue to inline the escalation prose so the structure stays inspectable in each command body.
- `validate-skill-input.sh` — validates a skill's input payload against its JSON Schema at `${CLAUDE_PLUGIN_ROOT}/schemas/<name>/input-schema.json` (schemas ship inside the plugin payload so end-users get them at install time; `tests/skills/<name>/` continues to hold the test fixtures only). Tries `import jsonschema` for full Draft-07 validation; falls back to a shape-check (required, types, enums, patterns, minItems, minLength) implemented in the standard library so the script works on any Python 3.x install. Exits 0 (valid), 1 (validation failure with path + reason), or 2 (infrastructure error).
- `journal-record.sh` — atomically updates the YAML frontmatter manifest in `.decisions/issue-{N}.md` with a new artifact entry (specification, stranger-test, review-cycle, dropped-finding, design-decision, brainstorm-decision, verdict, escalation-resolved). Idempotent across runs; preserves legacy bodies when the journal lacks a manifest. Atomic via temp file + rename.
- `promote-proposal.sh` — promotes a `/flow:learn` proposal to an active skill at `plugins/flow/skills/learned/{name}/SKILL.md` via a **draft** PR. Validates frontmatter (required fields, status=proposal, kebab-case name) and body sections (`## Pattern Detected`, `## Knowledge`, `## Evidence`, `## Verification`, `## Promotion Checklist`). Tier 2 by design: opens a draft PR and never marks it ready or merges. `--dry-run` flag for non-mutating validation.

### New repo-level test suites

- `tests/skills/holdout-validation/`, `tests/skills/criterion-verification-map/`, `tests/skills/specification-capture/` — six assertions per skill (valid input, invalid input, missing required, non-JSON input, edge-case validation), plus an extra trailing-newline regression test on `holdout-validation` that pins the `(?!\n)$` anchor in the ID pattern. 19 total; all pass.
- `tests/finding-schema/` — 14 assertions (7 valid fixtures + 7 invalid, the latter including a trailing-newline ID rejection) covering the canonical finding row shape (ID grammar, priority/confidence/disposition enums, required fields). Catches drift between `references/finding-schema.md` and the actual rows reviewer agents emit.
- `tests/status-parser/` — 10 assertions verifying that `status.md`'s ledger parser stays in lockstep with `merge.md`'s parser across legacy 5-field, extended 7-field, mixed-cycles, and review+resolution markers. Includes hostile-ID and malformed-priority rejection tests that mirror the production ID grammar.
- `tests/journal-orchestration/` — 16 assertions exercising the full `bin/journal-record.sh` lifecycle for a synthetic issue. Covers all 9 documented artifact types, manifest top-level fields, captured_at presence, type-order preservation, per-type required-field assertions, and append-on-rerun (multi-cycle review-cycle entries).

### New canonical reference documents

- `references/skill-contracts.md` — explains what JSON Schema input contracts exist, the validator strategy (jsonschema if installed, shape-check fallback), the test-fixture convention, and how to add a contract for a new skill.
- `references/decision-journal-schema.md` — extended with the **YAML frontmatter manifest schema**. Documents the required top-level fields, the artifact-type vocabulary (specification, stranger-test, review-cycle, dropped-finding, etc.), per-type required metadata, compatibility with the legacy structured-entry format, and the tradeoff between YAML and JSON for the manifest.

### Tier classification (gate 19 of the plan)

Every command in `plugins/flow/commands/` now carries a `## Tier Classification` section at the bottom listing the actions it takes and the tier for each (1 = autonomous, 2 = journaled, 3 = confirm). Coverage: 17/17 commands. `grep -L "^## Tier Classification" plugins/flow/commands/*.md` returns nothing.

### Frontmatter sweeps

- `disable-model-invocation: true` added to `pr-lifecycle/SKILL.md` and `preflight-checks/SKILL.md` (matching the existing flag on `merge-and-release/SKILL.md` and `team-coordination/SKILL.md`). All four reference-only skills now disable autonomous invocation by the model — they are policy documents consumed by commands, not skills the orchestrator invokes on its own.
- `paths:` declarations added to `tdd-patterns/SKILL.md` (test-file globs across JS/TS/Python/Ruby/Go/Rust) and `visual-verification/SKILL.md` (UI file extensions). Future Claude Code versions that respect the `paths:` field will scope auto-discovery for these skills to relevant file changes only, reducing context-budget pressure when many skills are loaded.

### compound-engineering vendor-or-document decision (gate 20)

**Decision: document, do not vendor.** The `visual-verification` skill's browser-tool cascade includes two entries from the `compound-engineering` plugin (`compound-engineering:test-browser`, `compound-engineering:agent-browser`) at fallback positions 4 and 5. The cascade gracefully handles their absence (Playwright MCP, Chrome DevTools MCP, and the CLI fallback are all viable for the production loop); vendoring would fork the behavior and create maintenance debt for code flow did not author. The `visual-verification/SKILL.md` "External dependency" section documents the rationale, the in-practice behavior (with/without compound-engineering installed), and the BLOCKED escalation path when no browser tools are available.

### `/flow:learn` integration

`commands/learn.md` Phase 5 (Promotion Workflow) now points at `bin/promote-proposal.sh` as the canonical promotion path, replacing the previous "Copy to plugins/flow/skills/learned/{name}/SKILL.md / Commit and create PR" manual instructions. Includes documentation of the `--dry-run` flag for validation without filesystem effects.

### Post-review hardening (PR #99 review pass)

Fixes surfaced by the pre-landing review:

- **Plugin version sync**: `plugins/flow/.claude-plugin/plugin.json` and the flow entry in `.claude-plugin/marketplace.json` bumped from `2.1.0` → `2.3.0` to match this CHANGELOG. The CLAUDE.md "Versioning" rule (bump both files on release) was missed when the 2.1.1/2.2.0/2.3.0 entries landed.
- **Schemas now ship inside the plugin payload.** Moved `tests/skills/<name>/input-schema.json` → `plugins/flow/schemas/<name>/input-schema.json` and updated `bin/validate-skill-input.sh` to resolve via `${CLAUDE_PLUGIN_ROOT}/schemas/...`. The previous `tests/skills/...` location was repo-only — end-users installing the marketplace plugin via Claude Code did not get the schemas, so any runtime call to the validator (per `references/skill-contracts.md`) would have failed with exit 2. Test fixtures (`valid-input.json`, `invalid-input.json`, `test.sh`) stay at repo level.
- **Concurrency lock on `bin/journal-record.sh`.** Two parallel writers (e.g. paired-reviewer dispatch under Path A) could both read the manifest, both append in-memory, and the second `rename` would clobber the first writer's append. Added a per-journal `flock` (with `shlock` fallback for macOS without coreutils, and a one-line warning when neither is present). Doc updated: "Idempotent and atomic" → "Append-only with atomic per-record writes" because re-running with identical args produces a duplicate `artifacts[]` entry by design (callers dedupe).
- **`bin/promote-proposal.sh` cleanup hardening.** Cleanup trap now registers BEFORE the `mkdir`/`cp`/python rewrite of the target SKILL.md, so a failure in those steps no longer leaves an orphan `plugins/flow/skills/learned/<name>/` in the working tree. Newline/CR in `--proposal` paths is rejected upfront; previously a path like `evil\nname` would fall through to the `sed` substitution at the end of the script (after `git push -u`), strand a remote branch with no PR, and leave `.bak` artifacts behind.
- **`journal.dir` cascade trimmed (security).** `bin/journal-record.sh`, `hooks/scripts/{session-end-learn,log-commits,log-file-changes}.sh` no longer read `journal.dir` from the repo-local sources `.claude/settings.flow.local.json` and `.claude/settings.flow.json`. After `gh pr checkout` of a hostile fork PR, those files would otherwise let an attacker redirect every hook write to an attacker-controlled path. User-global (`$HOME/.claude/settings.flow.json`) and plugin defaults are preserved — same defense pattern as `merge.markerTrust` and the `agentTeams` plugin pin in `review.md`.
- **JSON Schema regex portability.** `\Z` anchor (Python-only) replaced with `(?!\n)$` lookahead in `plugins/flow/schemas/holdout-validation/input-schema.json` and `tests/finding-schema/row-schema.json`. The lookahead form is portable across Python `re` and ECMA-262 validators (ajv, etc.), unblocking future use of the schemas in non-Python tooling. The two trailing-newline regression assertions (`tests/skills/holdout-validation/test.sh` and `tests/finding-schema/fixtures.json`'s `F1\n` invalid fixture) both still reject correctly.
- **`commands/merge.md` `$TRUST_REGEX` fix.** Replaced the dead reference (a leftover from PR #93 that produced "trusted authors ()" or aborted under `set -u`) with a `TRUST_LIST_DISPLAY` rendered from `$TRUST_LIST` via `jq -r 'join(",")'`.
- **`bin/flow-escalate.sh` numbered-list rendering + duplicate-option rejection.** Output is now a real Markdown numbered list (`1. ...`) rather than bullets with the user-supplied `<n>:` embedded as text — matches the docstring claim. Duplicate option numbers (`1: A;1: B`) are now rejected with a clear error rather than rendered ambiguously.

### Post-review hardening — cycle 2 (PR #99 `/flow:review`)

The first hardening pass left three sister sites still reading the unsafe cascade and a few ancillary issues. Cycle 2 closes them:

- **Cascade trim now covers all 7 consumers.** `commands/learn.md` (`journal.dir` + `learning.proposalDir`), `commands/explain.md` (`journal.dir`), and `agents/convention-checker.md` (`conventions.commitTypes`) were still reading `.claude/settings.flow.{local.,}json` despite executing inside Claude Code at command time after `gh pr checkout`. Trimmed to user-global + plugin only, matching the four `.sh` scripts. Without this, a fork PR could redirect proposal writes to `/tmp/attacker` (then have them picked up by `/flow:learn`) or relax `commitTypes` to `.*` defeating commit-message validation.
- **`bin/promote-proposal.sh` git commit reads from stdin via `git commit -F -`.** The previous `git commit -m "...$PROPOSAL..."` would have evaluated backticks or `$(...)` inside `$PROPOSAL` (a user-supplied path) at message-construction time. The earlier newline rejection covered LF/CR but not the substitution metacharacters; switching to stdin removes the risk by construction.
- **`bin/validate-skill-input.sh` charset-guards `$SKILL`.** `$SKILL` is interpolated directly into the schema path; combined with `jsonschema`'s default `$ref` resolver (which honors `file://` URLs), an unsanitized value like `../../etc/passwd` was a theoretical local-file-read primitive. Now rejects anything outside `^[a-z][a-z0-9-]*$` (same charset as `bin/promote-proposal.sh`'s `PROPOSAL_NAME`). Two new regression tests in `tests/skills/holdout-validation/test.sh` (path-traversal name, non-kebab-case name) — total assertions for that suite 7 → 9.
- **`bin/promote-proposal.sh` cleanup safety.** Pre-flight refuses when `$TARGET_DIR` exists with content (not just when `SKILL.md` exists). Without this, a contributor's half-finished hand-promotion (e.g., `references/foo.md` placed manually before adding `SKILL.md`) would be silently wiped by the cleanup trap's `rm -rf "$TARGET_DIR"` on a python rewrite failure.
- **`bin/journal-record.sh` lockfile symlink check.** Refuses `[ -L "$LOCKFILE" ]` upfront. `exec 9>"$LOCKFILE"` would otherwise truncate a symlink target chosen by an attacker (low severity since the journal directory is no longer attacker-controlled, but defense-in-depth).
- **Stale `\Z` anchor doc cleanup** in `tests/skills/holdout-validation/test.sh` (assertion label + comment) so the canonical anchor is the `(?!\n)$` lookahead everywhere.
- **Schema `$id` URIs corrected.** All three relocated schemas had `$id` URIs still pointing at `tests/skills/<name>/...`; updated to `plugins/flow/schemas/<name>/...`. JSON Schema Draft-07 treats `$id` as the canonical identifier — incorrect URIs would break `$ref` resolution if any tooling does cross-schema lookups.
- **CHANGELOG totals fixed.** Cycle-1 entry overcounted "21 trailing-newline regression assertions" — actual count is 2 (one in `tests/skills/holdout-validation/test.sh`, one in `tests/finding-schema/fixtures.json`'s `F1\n` invalid fixture). Updated.

### Verification

Test totals on this release: 77 assertions across `tests/issue-86/` (16), `tests/skills/{holdout-validation,criterion-verification-map,specification-capture}/` (21 — holdout-validation grew from 7 → 9 with the path-traversal regressions), `tests/finding-schema/` (14), `tests/status-parser/` (10), and `tests/journal-orchestration/` (16). All pass — including after the schema relocation, the `(?!\n)$` lookahead migration, the journal-record concurrency lock + symlink check, and the `validate-skill-input.sh` charset guard. The synthetic-issue end-to-end manifest journey via Claude Code's prompt layer is a manual integration check exercised by maintainers running `/flow:start` after the helper scripts ship.

## 2.2.0 (2026-05-06)

### New Reference Documents

- `references/finding-schema.md` — canonical 6-field reviewer output row (`ID | Category | Location | Problem | Suggested Fix | Confidence`) plus the marker-only `status` and `disposition` fields. Compatible with the existing `FLOW_REVIEW_CYCLE` 7-field marker grammar.
- `references/escalation-format.md` — canonical six-field Proactive-Autonomy structure (Situation, What I tried, Options, Recommendation, Time sensitivity, Risk) delivered via `AskUserQuestion`. Implementation field names adopted as canonical because they were already 4× consistent across commands.
- `references/evidence-bundle-format.md` — canonical markdown shape `verdict-judge` consumes. Per-criterion sections with mandatory `### Does NOT promise` plus three completeness subsections (`### What was NOT tested`, `### Known limitations of this evidence`, `### Negative/adversarial cases covered`); `none` is a valid positive-statement answer; bare blank triggers auto-FAIL.

### New Skills

- `specification-capture` — owns the lifecycle for non-goals, failure modes, and interface contracts. Reads journal first, extracts from issue body, prompts for missing elements via `AskUserQuestion` with the canonical six-field structure, writes to `.decisions/issue-{N}.md` under a `## Specification` heading. Invoked by `/flow:start` Phase 1, `/flow:design` Phase 1, and `/flow:brainstorm` Phase 1.
- `visual-verification` — extracted from `runtime-verification` (which dropped from 399 → 242 lines). Owns the screenshot-analyze-verify loop, browser-tool priority cascade (Playwright MCP → Chrome DevTools MCP → CLI → external skill fallback), responsive viewport checks, and the result vocabulary (PASS / FAIL / SKIP / SKIP_WARN / SKIP_USER_APPROVED / MANUAL / BLOCKED). Total skill count is now 24 (3 foundation + 21 domain).

### Migrations

- All 4 reviewer agents (`code-reviewer`, `security-reviewer`, `error-handler-inspector`, `integration-verifier`) emit findings using the canonical schema in `references/finding-schema.md`. The previous ASSERTION/EVIDENCE/VERIFIED-vs-table inconsistency between agents is resolved. Reviewer ID prefixes (`F`, `SEC-`, `ERR-`, `INT-`) make finding provenance recoverable from the ID alone.
- `agents/verdict-judge.md` Step 1 cites `references/evidence-bundle-format.md` as the input contract. Auto-FAIL rules now reference the exact canonical headings; producer non-conformance surfaces as a producer bug rather than an opaque judge failure.
- `commands/start.md` Phase 4 step 5 produces evidence bundles in the canonical format; the journal-write-to-judge-input chain is now traceable through one document.
- All 6 escalating commands (`start`, `pr`, `merge`, `commit`, `address`, `resolve`) cite `references/escalation-format.md` in their References section. Situation-specific escalation prose stays in the commands; the structural contract is canonical.
- `commands/start.md` Phase 1 replaces ~30 lines of inline specification-capture prose with `Skill(specification-capture)` invocation; `commands/design.md` and `commands/brainstorm.md` invoke the same skill so the journal is the single source of truth across all three commands.
- `commands/start.md` Phase 4 and `commands/pr.md` Phase 4 invoke `Skill(visual-verification)` in parallel with `Skill(runtime-verification)` when the diff is UI-relevant. `agents/integration-verifier.md` Step 6 delegates the screenshot-analyze-verify loop to the new skill rather than re-implementing it inline.

### Documentation

- `commands/review.md` Path A note + `skills/team-coordination/SKILL.md` Phase 3 + `skills/holdout-validation/SKILL.md` Integration Points: the holdout-validation challenge-round exclusion is now documented as a principled design decision (objective claim verification vs subjective judgment) rather than a tooling workaround. Holdout findings emit with `consensus` (both lenses raised the finding) or `unchallenged` (one lens only — itself a useful divergence signal); they NEVER carry `validated` / `refined` / `kept` because those are challenge-round outputs.
- README adds a "Canonical Reference Documents" section listing the three new docs plus the existing reference library, so contributors can find the source of truth without grepping.
- README skill-library count updated from 22 to 24 (architecture diagram).

## 2.1.1 (2026-05-06)

### Documentation

- All 22 skill descriptions rewritten to lead with the artifact, name 2-3 specific triggers, and add either "MUST be consulted because…" (verification, safety, and gate-enforcing skills) or "Proactively suggest when…" (creative and exploratory skills) — bringing the active skills into the same trigger pattern that drove `holdout-validation`'s invocation rate from ~0% to the high 90s.
- README adds a Hook Compatibility table noting that `TaskCompleted` and `TeammateIdle` hooks require Claude Code v2.1.33+ and treat their JSON payloads as best-effort because the schema is undocumented.
- `code-review-methodology` skill now cites `references/test-review-checklist.md` for the Tests facet.
- `pr-lifecycle` skill now cites `references/gate-configuration.md#quality-gates` for the canonical map of the eight gates flow enforces.
- `merge.markerTrust` is now documented in `schema.json` with an inline rationale explaining the security-driven decision to read it from `plugins/flow/settings.json` only (no settings cascade).

### Bug Fixes

- `/flow:address` Phase 4 fan-out now explicitly enumerates all 5 reviewer agents (added `security-reviewer`); previously claimed pr.md parity by reference but the dispatch block only listed 4 agents — security review was silently skipped on every re-review.
- `session-end-learn.sh` no longer false-matches today's date string when it appears inside journal content (e.g. due-date references in older entries). Switched from `grep -q "$TODAY"` to `find -mtime -1` for portable, content-agnostic detection of recent journal activity.
- Removed unused `journal.sensitivityDefault` setting from `settings.json` and `schema.json` (no consumer existed). Related references in `gate-configuration.md` and `decision-journal-schema.md` updated.

## 2.1.0 (2026-05-05)

### New Features

- `/flow:address` re-review now matches `/flow:pr` fan-out parity, running the full reviewer set on resolved feedback (#64, #75)
- `/flow:pr` and `/flow:review` default fan-out now wires `security-reviewer` for security-aware coverage on every PR (#61, #70)

### Bug Fixes

- `/flow:pr` review depth brought to parity with `/flow:review` (#62, #71)
- Skill bodies that duplicated command bash are now deduped; commands stay the canonical source (#65, #67)
- Three inaccurate gate descriptions in `gate-configuration.md` corrected (#60, #69)
- `schema.json` defaults synced with post-v2.0 settings (#59, #68)

### Documentation

- Required Skills vs `Skill()` invocation convention documented (#66, #74)
- Settings cascade direction unified across all docs (#63, #73)
- Three source-of-truth drifts in README and `criterion-verification-map` corrected (#58, #72)
- Flow plugin team workshop materials added (#57)

## 2.0.1 (2026-05-05)

### Bug Fixes

- `log-commits.sh` PostToolUse hook no longer leaves the worktree permanently dirty. Two idempotency guards added: skip when the last commit message starts with `chore(decisions):`, and skip when the most recent commit only modified the journal file itself. The `auto-log → commit → auto-log` infinite append loop is now bounded. (#56, closes #55)

## 2.0.0 (2026-04-16)

### Breaking Changes

- `tddMode` default changed from `suggest` to `enforce`
- `verdict.requireAllPass` default changed from `false` to `true`
- P3 findings are no longer deferrable -- fix in-PR or file a Proactive-Autonomy escalation
- Pre-existing findings in touched files keep natural priority (no longer capped at P3)
- Merge gate now blocks on unresolved findings in FLOW_RESOLUTION_CYCLE markers
- "DEFERRED" markers renamed to "ESCALATED" in FLOW_RESOLUTION_CYCLE comments

### New Features

- Spec Validation Gate: acceptance criteria must have concrete automated verification commands before PLAN phase
- Specification capture: non-goals, failure modes, and interface contracts required in EXPLORE phase
- Stranger Test: mandatory end-of-PLAN gate ensuring zero-context executability
- Per-task verification gate: tests must pass and evidence captured before TaskUpdate(completed)
- Holdout-validation skill: cross-references agent self-review claims against actual file state
- Evidence bundle completeness: "What was NOT tested", "Known limitations", "Negative/adversarial cases" required per criterion
- Missing-criterion scan: verdict-judge Step 1 checks every criterion has evidence before evaluation
- Proactive Autonomy with Prepared Escalation: codified six-field structure, anti-pattern list
- Finding-ledger merge gate: blocks merge on non-empty ESCALATED array

### Migration Guide

- To keep old TDD behavior: set `testing.tddMode: "suggest"` and `testing.tddModeOptOut: true` in settings.json
- To keep old verdict behavior: set `verdict.requireAllPass: false` in settings.json
- "DEFERRED" markers renamed to "ESCALATED" in FLOW_RESOLUTION_CYCLE comments
