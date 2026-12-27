The factory waits for a confirmation before it pushes for {job}. The commit and the branch are shown between the fence lines as the engine recorded them.

{intent}

To confirm it, run `flow-factory.sh confirm {id}` with the id only. In default permission mode tier-gate asks before that call and shows the same commit and branch; that ask is the confirmation. The engine then pushes commit {sha} to refs/heads/{branch} on origin, never forced. It pushes only if, at push time, the job clone's HEAD is still that commit, the job's branch is still that branch, and the protected check passes.
