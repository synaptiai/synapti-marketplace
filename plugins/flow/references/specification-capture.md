# Specification Capture: detail

Detail for `skills/specification-capture/SKILL.md`. The first two sections, Step 2's cues and Step 3's risk map draft, apply in every mode. Every later section is factory mode: it applies only when the skill's invoker passes `factory_mode: on`, and without it nothing in those sections applies.

## Step 2: the cues of each element (every mode)

Non-goals: `## Non-goals`, `## Out of scope`, "Does NOT". Failure modes: `## Failure modes`, `## Error cases`, "timeout", "fallback". Interface contracts: `## API`, `## Schema`, `## Contract`, type definitions, signatures. Risk map: `## Risks`, `## Tricky parts`, "edge", "subtle", "off-by-one".

## Step 3: the risk map draft (every mode)

Risk map draft: 2-6 rows from the issue and the touched files. Each: where the logic is likeliest subtly wrong; what the plausible wrong version does (reversed order, off-by-one, wrong precedence, wrong empty case); one input where right and wrong differ.

## Inputs

In a factory worker, `commands/start.md` also passes `factory_mode: on`, `factory_stage` (`spec` or `build`) and `job_key` (the job's `FLOW_FACTORY_JOB_KEY`). Only then are the sections from here on and the three `SPEC_FACTORY_*` blocks used. Each block runs `bin/flow-worker-mode.sh` itself and reads the job key and issue number from the worker environment only after it printed `FACTORY_MODE=on`; a model-supplied key or number is never used, and the journal is `<journal dir>/issue-<N>.md` for the job's issue. A block that prints `SPEC_CAPTURE_BLOCK: not_factory_mode` ran outside a worker and did nothing; one that prints `factory context invalid; stopping` stops the command there.

## Step 1: the job marker

In factory mode the `updatedAt` staleness rule is not applied: the engine owns staleness through the job's issue digest. A `## Specification`, `## Factory criteria` or `## Design` section counts as present only when its first non-blank line after the heading is the job marker `<!-- flow-factory job=<job key> -->`; any other section, one carrying another job's marker among them, counts as absent. Run the block below with `FACTORY_STAGE` set to the stage:

- `spec`: it prints `SPEC_SECTION_MARKED=` or `SPEC_SECTION_ABSENT=` for each heading, and the run goes on whatever it prints. The spec stage rewrites all three sections (Step 4) on every run, first run or redraft, marked or not: the marker decides what build may reuse, not what spec keeps.
- `build`: a section without this job's marker prints `SPEC_CAPTURE_BLOCK: spec_marker_missing <heading>`; stop the command there, and the engine's post-stage check fails the stage. With all three marked (`SPEC_SECTION_MARKED=` three times), return the marked sections as they are.

```bash
# SPEC_FACTORY_MARKER_BEGIN
FLOW_ROOT="$(__fr="${CLAUDE_PLUGIN_ROOT:-}";[ -x "$__fr/bin/cascade-resolve.sh" ]||__fr=$({ printf '%s\n' plugins/flow;ls -d "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/plugins/cache/synapti-marketplace/flow/*/ 2>/dev/null|sort -Vr;printf '%s\n' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/marketplaces/synapti-marketplace/plugins/flow"; }|while read -r __p;do [ -x "${__p%/}/bin/cascade-resolve.sh" ]&&{ printf '%s\n' "${__p%/}";break;};done);printf '%s\n' "$__fr")"
FM=$("$FLOW_ROOT/bin/flow-worker-mode.sh" 2>/dev/null)
case "$FM" in
  FACTORY_MODE=on) SPEC_GO=on ;;
  FACTORY_MODE=off) SPEC_GO=off ;;
  *) if [ -n "${FLOW_FACTORY_JOB:-}${FLOW_FACTORY_DIRECTIVE:-}${FLOW_FACTORY_IO:-}" ]; then SPEC_GO=stop; else SPEC_GO=off; fi ;;
esac
if [ "$SPEC_GO" = off ]; then
  printf '%s\n' "SPEC_CAPTURE_BLOCK: not_factory_mode"
elif [ "$SPEC_GO" = stop ]; then
  [ -z "$FM" ] || printf '%s\n' "$FM"
  printf '%s\n' "factory context invalid; stopping"
else
  printf '%s\n' "$FM"
  SPEC_MARK="<!-- flow-factory job=$FLOW_FACTORY_JOB_KEY -->"
  SPEC_JDIR=$("$FLOW_ROOT/bin/journal-dir.sh" 2>/dev/null)
  SPEC_JOURNAL="$SPEC_JDIR/issue-$FLOW_FACTORY_ISSUE.md"
  if [ -z "$SPEC_JDIR" ]; then
    printf '%s\n' "SPEC_CAPTURE_BLOCK: missing input journal"
  elif [ "${FACTORY_STAGE:-}" != spec ] && [ "${FACTORY_STAGE:-}" != build ]; then
    printf '%s\n' "SPEC_CAPTURE_BLOCK: missing input factory_stage"
  else
    for SPEC_H in '## Specification' '## Factory criteria' '## Design'; do
      SPEC_FIRST=""
      [ -f "$SPEC_JOURNAL" ] && SPEC_FIRST=$("$FLOW_ROOT/bin/journal-read-section.sh" --file "$SPEC_JOURNAL" --heading "$SPEC_H" 2>/dev/null | sed 1d | tr -d '\r' | awk 'NF { sub(/[ \t]+$/, ""); print; exit }')
      if [ "$SPEC_FIRST" = "$SPEC_MARK" ]; then
        printf '%s\n' "SPEC_SECTION_MARKED=$SPEC_H"
      elif [ "$FACTORY_STAGE" = build ]; then
        printf '%s\n' "SPEC_CAPTURE_BLOCK: spec_marker_missing $SPEC_H"
      else
        printf '%s\n' "SPEC_SECTION_ABSENT=$SPEC_H"
      fi
    done
  fi
fi
true
# SPEC_FACTORY_MARKER_END
```

## Step 2: no Design merge at build

In factory mode at build the `## Design` merge is not applied: the marked `## Design` is the design, and build runs no risk check and no design step of its own. A `## Design` written in factory mode carries the job marker (Step 4).

## Step 3: drafts, without AskUserQuestion

[ask: none] In factory mode no AskUserQuestion is made: no person is at a worker session. Draft each missing element, mark it `drafted-by-factory` in the section, and record it as a soft decision answered by its recommendation: run the block below once per drafted element, with `SPEC_ELEMENT` the element's name (`Non-goals`, `Failure modes`, `Interface contracts` or `Risk map`) and `SPEC_DRAFT` a one-line summary of the draft. It stores the question with `--issue` set to the job's issue and answers it with option 1, so `/flow:pr` lists the draft under the decisions taken on a recommendation; it prints `SPEC_DRAFT_QUESTION=<id> answered`.

```bash
# SPEC_FACTORY_DRAFT_BEGIN
FLOW_ROOT="$(__fr="${CLAUDE_PLUGIN_ROOT:-}";[ -x "$__fr/bin/cascade-resolve.sh" ]||__fr=$({ printf '%s\n' plugins/flow;ls -d "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/plugins/cache/synapti-marketplace/flow/*/ 2>/dev/null|sort -Vr;printf '%s\n' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/marketplaces/synapti-marketplace/plugins/flow"; }|while read -r __p;do [ -x "${__p%/}/bin/cascade-resolve.sh" ]&&{ printf '%s\n' "${__p%/}";break;};done);printf '%s\n' "$__fr")"
FM=$("$FLOW_ROOT/bin/flow-worker-mode.sh" 2>/dev/null)
case "$FM" in
  FACTORY_MODE=on) SPEC_GO=on ;;
  FACTORY_MODE=off) SPEC_GO=off ;;
  *) if [ -n "${FLOW_FACTORY_JOB:-}${FLOW_FACTORY_DIRECTIVE:-}${FLOW_FACTORY_IO:-}" ]; then SPEC_GO=stop; else SPEC_GO=off; fi ;;
esac
if [ "$SPEC_GO" = off ]; then
  printf '%s\n' "SPEC_CAPTURE_BLOCK: not_factory_mode"
elif [ "$SPEC_GO" = stop ]; then
  [ -z "$FM" ] || printf '%s\n' "$FM"
  printf '%s\n' "factory context invalid; stopping"
else
  printf '%s\n' "$FM"
  SPEC_MARK="<!-- flow-factory job=$FLOW_FACTORY_JOB_KEY -->"
  SPEC_JDIR=$("$FLOW_ROOT/bin/journal-dir.sh" 2>/dev/null)
  SPEC_JOURNAL="$SPEC_JDIR/issue-$FLOW_FACTORY_ISSUE.md"
  if [ -z "${SPEC_ELEMENT:-}" ]; then
    printf '%s\n' "SPEC_CAPTURE_BLOCK: missing input SPEC_ELEMENT"
  elif [ -z "${SPEC_DRAFT:-}" ]; then
    printf '%s\n' "SPEC_CAPTURE_BLOCK: missing input SPEC_DRAFT"
  else
    SPEC_QOUT=$("$FLOW_ROOT/bin/flow-question.sh" add --journal --class decision --blocking soft --issue "$FLOW_FACTORY_ISSUE" \
      --situation "Issue #$FLOW_FACTORY_ISSUE does not state its $SPEC_ELEMENT, so the factory drafted it (drafted-by-factory): $SPEC_DRAFT" \
      --tried "Read the issue text and the journal for the $SPEC_ELEMENT; neither states it." \
      --option "accept draft" --option "edit" --option "reject" --recommendation "accept draft" \
      --risk "A wrong $SPEC_ELEMENT fences the build by something the issue did not ask for; the pull request lists the draft under the decisions taken on a recommendation." \
      --command "/flow:start $FLOW_FACTORY_ISSUE")
    SPEC_RC=$?
    SPEC_QID=$(printf '%s\n' "$SPEC_QOUT" | sed -n 's/^QUESTION_ID=//p')
    if [ "$SPEC_RC" -ne 0 ] || [ -z "$SPEC_QID" ]; then
      printf '%s\n' "SPEC_CAPTURE_BLOCK: question store failed (exit $SPEC_RC)"
    else
      "$FLOW_ROOT/bin/flow-question.sh" answer "$SPEC_QID" --choice 1 --by recommendation --journal >/dev/null
      SPEC_RC=$?
      if [ "$SPEC_RC" -ne 0 ]; then
        printf '%s\n' "SPEC_CAPTURE_BLOCK: question answer failed (exit $SPEC_RC) $SPEC_QID"
      else
        printf '%s\n' "SPEC_DRAFT_QUESTION=$SPEC_QID answered"
      fi
    fi
  fi
fi
true
# SPEC_FACTORY_DRAFT_END
```

## Step 4: the rewrite at the spec stage

In factory mode, at the spec stage, the three sections are written by the block below and not by the command of SKILL.md Step 4: `SPEC_BODY`, `CRITERIA_BODY` and `DESIGN_BODY` hold the bodies of `## Specification`, `## Factory criteria` and `## Design`, each without its heading (the `## Design` body is at least one line). It writes each section with the job marker as its first line through `bin/journal-append.sh --replace-heading`, whether or not a marked section is already there, re-reads it, and prints `SPEC_SECTION_WRITTEN=<heading>` for each; a failure prints `SPEC_CAPTURE_BLOCK: <reason>` and stops the command.

```bash
# SPEC_FACTORY_REWRITE_BEGIN
FLOW_ROOT="$(__fr="${CLAUDE_PLUGIN_ROOT:-}";[ -x "$__fr/bin/cascade-resolve.sh" ]||__fr=$({ printf '%s\n' plugins/flow;ls -d "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/plugins/cache/synapti-marketplace/flow/*/ 2>/dev/null|sort -Vr;printf '%s\n' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/marketplaces/synapti-marketplace/plugins/flow"; }|while read -r __p;do [ -x "${__p%/}/bin/cascade-resolve.sh" ]&&{ printf '%s\n' "${__p%/}";break;};done);printf '%s\n' "$__fr")"
FM=$("$FLOW_ROOT/bin/flow-worker-mode.sh" 2>/dev/null)
case "$FM" in
  FACTORY_MODE=on) SPEC_GO=on ;;
  FACTORY_MODE=off) SPEC_GO=off ;;
  *) if [ -n "${FLOW_FACTORY_JOB:-}${FLOW_FACTORY_DIRECTIVE:-}${FLOW_FACTORY_IO:-}" ]; then SPEC_GO=stop; else SPEC_GO=off; fi ;;
esac
if [ "$SPEC_GO" = off ]; then
  printf '%s\n' "SPEC_CAPTURE_BLOCK: not_factory_mode"
elif [ "$SPEC_GO" = stop ]; then
  [ -z "$FM" ] || printf '%s\n' "$FM"
  printf '%s\n' "factory context invalid; stopping"
else
  printf '%s\n' "$FM"
  SPEC_MARK="<!-- flow-factory job=$FLOW_FACTORY_JOB_KEY -->"
  SPEC_JDIR=$("$FLOW_ROOT/bin/journal-dir.sh" 2>/dev/null)
  SPEC_JOURNAL="$SPEC_JDIR/issue-$FLOW_FACTORY_ISSUE.md"
  SPEC_FAIL=""
  [ -n "$SPEC_JDIR" ] || SPEC_FAIL="missing input journal"
  [ -n "$SPEC_FAIL" ] || [ -n "${SPEC_BODY:-}" ] || SPEC_FAIL="missing input SPEC_BODY"
  [ -n "$SPEC_FAIL" ] || [ -n "${CRITERIA_BODY:-}" ] || SPEC_FAIL="missing input CRITERIA_BODY"
  [ -n "$SPEC_FAIL" ] || [ -n "${DESIGN_BODY:-}" ] || SPEC_FAIL="missing input DESIGN_BODY"
  for SPEC_H in '## Specification' '## Factory criteria' '## Design'; do
    [ -z "$SPEC_FAIL" ] || break
    case "$SPEC_H" in
      '## Specification') SPEC_B="$SPEC_BODY" ;;
      '## Factory criteria') SPEC_B="$CRITERIA_BODY" ;;
      *) SPEC_B="$DESIGN_BODY" ;;
    esac
    printf '%s\n%s\n' "$SPEC_MARK" "$SPEC_B" | "$FLOW_ROOT/bin/journal-append.sh" --file "$SPEC_JOURNAL" --replace-heading "$SPEC_H" - >/dev/null
    SPEC_RC=$?
    if [ "$SPEC_RC" -ne 0 ]; then
      SPEC_FAIL="journal write failed (exit $SPEC_RC)"
    elif [ "$("$FLOW_ROOT/bin/journal-read-section.sh" --file "$SPEC_JOURNAL" --heading "$SPEC_H" 2>/dev/null | sed 1d | tr -d '\r' | awk 'NF { sub(/[ \t]+$/, ""); print; exit }')" != "$SPEC_MARK" ]; then
      SPEC_FAIL="journal write verification failed"
    else
      printf '%s\n' "SPEC_SECTION_WRITTEN=$SPEC_H"
    fi
  done
  [ -z "$SPEC_FAIL" ] || printf '%s\n' "SPEC_CAPTURE_BLOCK: $SPEC_FAIL"
fi
true
# SPEC_FACTORY_REWRITE_END
```
