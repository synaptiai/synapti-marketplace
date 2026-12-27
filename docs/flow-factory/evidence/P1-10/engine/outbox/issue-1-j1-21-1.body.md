<!-- FLOW_FACTORY job=issue-1-j1 event=issue-1-j1-21-1 -->

## Summary

Adds \`hello.txt\` at the repository root, containing the single word \`hello\`. This is everything the issue asked for, and no other project file changes. The branch also carries the decision journal for the issue and its goal record.

Closes #1

## Acceptance criteria

- [x] hello.txt exists and holds the word hello. \`cat hello.txt\` prints \`hello\`.

## Verification

- Quality commands: none apply. The repository has no build, lint or test setup.
- Runtime verification: skipped, because the change is one text file and runs no code.
- Goal \`issue-1-f2\`: achieved, and its gate passed.


The only check this branch could not change is the base-branch gate command list (`gate.commands`); every other check, including this job's acceptance evidence, was written by the job's own worker.