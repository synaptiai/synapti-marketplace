Draft the specification for issue {issue} (job {job_key}). When in/stage-feedback.md exists, read it first: the factory checks failed on the commits of this stage, and the file says how to fix them. Follow these steps in order.

1. Read `$FLOW_FACTORY_IO/in/issue.md` and `$FLOW_FACTORY_IO/in/intake.json`. When `$FLOW_FACTORY_IO/in/spec-change.md` exists, it is a person's change request for this redraft: apply it. When `$FLOW_FACTORY_IO/in/snapshot.md` exists, it names a git ref holding the edits an earlier session of this stage left; read them with `git show` and reuse what still fits.
2. Write the repository-relative paths of the files you expect the change to touch to `$FLOW_FACTORY_IO/out/files.txt`, one path per line: no leading `./`, no trailing `/`, no absolute path and no `..`. An empty file is allowed.
3. Run the design step (`$CLAUDE_PLUGIN_ROOT/references/design-step.md`) every time, whatever the risk; keep it short for a small change. Write its result to the issue's decision journal as `## Design`, with this line first, before any other text in the section:
   <!-- flow-factory job={job_key} -->
4. Run the skill specification-capture with `factory_mode: on`, `factory_stage: spec`, `job_key: {job_key}` and issue {issue}. It rewrites `## Specification`.
5. Write `## Factory criteria` with `"$CLAUDE_PLUGIN_ROOT/bin/journal-append.sh" --issue {issue} --replace-heading "## Factory criteria"`: the same marker line first, then the issue's acceptance criteria, one `- [ ] <criterion>` line each.

Rewrite all three sections (`## Design`, `## Specification` and `## Factory criteria`) on every run, the first one and every redraft. Do not commit, and do not edit any file other than the decision journal and `$FLOW_FACTORY_IO/out/files.txt`. A blocking question follows `$CLAUDE_PLUGIN_ROOT/references/escalation-format.md`, delivery contract item 3.
