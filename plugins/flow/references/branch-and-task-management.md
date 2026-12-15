# Branch and Task Management in factory mode

Detail for `skills/branch-and-task-management/SKILL.md` in a factory worker: a process with any of `FLOW_FACTORY_JOB`, `FLOW_FACTORY_DIRECTIVE` or `FLOW_FACTORY_IO` set. Outside a worker nothing here applies.

## Pre-Conditions

Run the block below before the Pre-Conditions: the skill runs in a fork and does not see the command's `FACTORY_MODE=` line, so it checks the mode itself. It prints nothing outside a factory worker; then follow the skill's Pre-Conditions. `FACTORY_MODE=on` with `FACTORY_PRECONDITIONS=ok`: factory mode, where the engine has already checked the issue, its criteria and the job's branch, so the Pre-Conditions confirmations are not made. `factory context invalid; stopping`: stop the skill there.

```bash
# BTM_FACTORY_PRECONDITIONS_BEGIN
FLOW_ROOT="$(__fr="${CLAUDE_PLUGIN_ROOT:-}";[ -x "$__fr/bin/cascade-resolve.sh" ]||__fr=$({ printf '%s\n' plugins/flow;ls -d "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/plugins/cache/synapti-marketplace/flow/*/ 2>/dev/null|sort -Vr;printf '%s\n' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/marketplaces/synapti-marketplace/plugins/flow"; }|while read -r __p;do [ -x "${__p%/}/bin/cascade-resolve.sh" ]&&{ printf '%s\n' "${__p%/}";break;};done);printf '%s\n' "$__fr")"
FM=$("$FLOW_ROOT/bin/flow-worker-mode.sh" 2>/dev/null)
case "$FM" in
  FACTORY_MODE=on) BTM_GO=factory ;;
  FACTORY_MODE=off) BTM_GO=ordinary ;;
  *) if [ -n "${FLOW_FACTORY_JOB:-}${FLOW_FACTORY_DIRECTIVE:-}${FLOW_FACTORY_IO:-}" ]; then BTM_GO=stop; else BTM_GO=ordinary; fi ;;
esac
if [ "$BTM_GO" = factory ]; then
  printf '%s\n' "$FM" "FACTORY_PRECONDITIONS=ok"
elif [ "$BTM_GO" = stop ]; then
  [ -z "$FM" ] || printf '%s\n' "$FM"
  printf '%s\n' "factory context invalid; stopping"
fi
true
# BTM_FACTORY_PRECONDITIONS_END
```

## Branch Creation

In factory mode the Branch Creation block prints `FACTORY_MODE=on` and `FACTORY_BRANCH=<branch>` and fetches and creates nothing: the engine made the job's clone on that branch before the launch, and it is the branch to work on. `factory context invalid; stopping`: stop the skill there.

## Issue Context Loading

In factory mode read `$FLOW_FACTORY_IO/in/issue.md` instead of the two gh calls: it holds the issue's title, body and comments as the engine read them. Make no gh call for the issue. When the file is missing, print `FACTORY_INPUT_MISSING=in/issue.md` and `factory context invalid; stopping` and stop.
