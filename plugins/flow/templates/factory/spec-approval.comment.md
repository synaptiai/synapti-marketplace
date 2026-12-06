The factory's spec stage for this issue wrote the specification below, and the job waits until a person approves it.

Spec hash: `{spec_hash}`
{criteria_line}

The block holds the text the hash covers, with every backtick shown escaped. The hash is of the text without those escapes, which is in {spec_file} at the job's recorded spec commit.

{spec_block}

Question {qid} has one option: 1, `redraft`.

To approve, comment `/flow-factory approve-spec {spec_hash12}`, or run `flow-factory.sh approve-spec {job_key} --spec-hash {spec_hash}` in a terminal. An approval counts only when its author has write access or higher and it is posted after this comment.

To ask for a redraft, comment `/flow-factory answer {qid} 1` and write the change you want on the lines after it. To show the job in a terminal, comment `/flow-factory spec`.
