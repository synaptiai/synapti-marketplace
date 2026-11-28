The factory waits for a confirmation before it runs this GitHub write for {job}. The command and its body are shown between the fence lines exactly as the engine stored them, with the sha256 it recorded for them.

{intent}

To confirm it, run `flow-factory.sh confirm {id}` with the id only. In default permission mode tier-gate asks before that call and shows the same command and hash; that ask is the confirmation. The engine then runs the stored command only if its hash is still the recorded one.
