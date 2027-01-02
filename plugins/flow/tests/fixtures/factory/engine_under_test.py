"""The factory's test entry point (E): runs the engine's own main with a seam
of fixture inputs registered.

Usage:
  engine_under_test.py --plugin <plugin dir> --fixtures <file.json> <subcommand> [args]

The shipped wrapper cannot reach this file: it lives under tests/, which a
plugin install does not carry, and nothing under the plugin's bin/, hooks/ or
commands/ names it (tests/e2e-factory-engine-seam.test.sh checks that). It
reads nothing from the environment; the fixture comes only from --fixtures.

The fixture is a JSON object with at most these keys (plan 2.11):
  unbuilt          {"<job key or *>": {fact: bool}}, unbuilt facts only
  default_unbuilt  bool, the value of every unbuilt fact the fixture does not name
  derived_inputs   {"prepush_fails": bool}; when the key is absent, the
                   real pre-push check runs (design-step E-13)
  built_inputs     {"group_gone": bool, "unvouched_session_action": bool,
                   "prelaunch_protected_failed": bool, and the six 1f facts
                   valid_review_at_head, ledger_passes, marker_agreement,
                   escalated, unresolved_findings, head_moved: bool}; when
                   prelaunch_protected_failed is absent, the real protected
                   check runs before each launch (design-step E-08), and a
                   1f fact that is absent is computed from the ledger, the
                   review copies and the PR's markers (#359 F-03)
  bodies           {"<kind>:<stage>": outcome}, never judge:intake (1b),
                   directive:prepare (1c) or directive:gate (1e), which run
                   for real
  timeouts         {"bootstrap_seconds": <whole number of at least 1>,
                   "gate_run_seconds": <whole number of at least 1>,
                   "pass_seconds": <number above 0>}: the prepare
                   directive's per-command bootstrap timeout and the gate
                   directive's run limit when gate.timeoutSeconds is unset
                   (GATE_RUN_SECONDS, design-step E-09), which E sets in the
                   engine's own process before main runs, so next writes
                   them into the directives it creates (plan 1c B7); and the
                   runner's sleep between passes, PASS_SLEEP_SECONDS of
                   _flow_factory_run, where run's loop runs (plan 1c B17)
  hooks            {"before_effect": "<shell command>",
                   "stop_after_replace_write": true}: test hooks the
                   entry point installs by wrapping engine methods, so
                   nothing under bin/ knows of them. before_effect runs the
                   command with /bin/sh once, at the first decision of the
                   process that decides a stage result, after choose and
                   kill_current and before the effect handlers (the caller
                   effects); stop_after_replace_write raises SystemExit right
                   after JobPass.write_replacement (step (ii) of design-step
                   E-12's replacement: the new pending stage_failed file
                   written, the old one not yet dropped) and right after
                   JobPass.write_held_failure (step (ii) of E-16's held case).
                   A hook whose engine method is missing exits 2.
Any other key, a name under timeouts other than those three, a fact
under unbuilt or built_inputs that the seam may not give (the 1c facts
interactive_presence, held_question, executor_can_confirm and
failure_needs_person are built, plan 1c B12), or one of those two bodies
(SEAM_REFUSED=bodies:<kind>:<stage> provider=built), prints
SEAM_REFUSED=<name> provider=<built|derived|unknown_key> and exits 2 before
main runs. A fixture that cannot be read, is not JSON or has a value of the
wrong shape prints one line on stderr and exits 2.

While main runs, a decision Blocked because the seam gives no value for an
unbuilt fact the pair reads writes SEAM_MISSING=<fact> state=<s> event=<e>
to stderr. Creation row 1 has no from state, so its line says state=none.
"""

# The guard below must stay verbatim (tests/syspath-guard.test.sh matches it)
# and must run before the other imports, so ruff's rules on one import per
# line and imports at the top do not apply to this file.
# ruff: noqa: E401, E402
# Keep the working directory (the repository) off sys.path before any other
# import; tests/syspath-guard.test.sh has the reasons.
import os, sys
try:
    _flow_cwd = os.path.realpath(os.getcwd())
except OSError:
    _flow_cwd = None
sys.path[:] = [p for p in sys.path if p and os.path.isabs(p) and os.path.realpath(p) != _flow_cwd]

import argparse
import json

PROG = "engine_under_test.py"
SEAM_KEYS = ("unbuilt", "default_unbuilt", "derived_inputs", "built_inputs", "bodies", "timeouts", "hooks")
# The test hooks (design-step W5-1): the engine methods they wrap.
HOOK_NAMES = ("before_effect", "stop_after_replace_write")
# The timeouts E may shorten (plan 1c B7, B17; design-step E-09).
TIMEOUT_NAMES = ("bootstrap_seconds", "gate_run_seconds", "pass_seconds")


def _usage_error(message):
    sys.stderr.write("%s: %s\n" % (PROG, message))
    return 2


def _load_fixture(path):
    """The fixture object, or a string saying why it cannot be used."""
    try:
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
    except OSError as e:
        return "cannot read the fixture %s: %s" % (path, e.strerror or e)
    except ValueError as e:
        return "the fixture %s is not JSON: %s" % (path, e)
    if not isinstance(data, dict):
        return "the fixture %s is not a JSON object" % path
    return data


def _report_missing(table_module):
    """Wrap choose and choose_creation so a Blocked decision whose fact the
    seam gives no value for writes the SEAM_MISSING line. The wrappers replace
    the module's attributes before main imports any engine module, so a later
    `from _flow_factory_table import choose` and the module's own calls get
    them too."""
    choose, choose_creation = table_module.choose, table_module.choose_creation

    def missing(decision, state, event):
        if isinstance(decision, table_module.Blocked) and decision.missing:
            sys.stderr.write("SEAM_MISSING=%s state=%s event=%s\n" % (decision.fact, state, event))
            sys.stderr.flush()
        return decision

    def choose_reporting(table, job, event, ctx):
        return missing(choose(table, job, event, ctx), job.get("state"), event)

    def choose_creation_reporting(table, key, ctx):
        return missing(choose_creation(table, key, ctx), "none", table.creation[0].get("event"))

    table_module.choose = choose_reporting
    table_module.choose_creation = choose_creation_reporting


def run(argv):
    parser = argparse.ArgumentParser(prog=PROG)
    parser.add_argument("--plugin", required=True)
    parser.add_argument("--fixtures", required=True)
    parser.add_argument("rest", nargs=argparse.REMAINDER)
    a = parser.parse_args(argv)
    if not a.rest:
        return _usage_error("no subcommand")

    # The engine comes from --plugin's bin/ and from nowhere else: this file's
    # own folder (the test fixtures) leaves sys.path, and bin/ goes first.
    here = os.path.dirname(os.path.realpath(__file__))
    bin_dir = os.path.realpath(os.path.join(a.plugin, "bin"))
    if not os.path.isfile(os.path.join(bin_dir, "_flow_factory.py")):
        return _usage_error("no bin/_flow_factory.py under --plugin %s" % a.plugin)
    sys.path[:] = [bin_dir] + [p for p in sys.path if os.path.realpath(p) not in (here, bin_dir)]

    fixture = _load_fixture(a.fixtures)
    if not isinstance(fixture, dict):
        return _usage_error(fixture)
    unknown = sorted(k for k in fixture if k not in SEAM_KEYS)
    if unknown:
        print("SEAM_REFUSED=%s provider=unknown_key" % unknown[0])
        return 2

    timeouts = fixture.pop("timeouts", {})
    if not isinstance(timeouts, dict):
        return _usage_error("the fixture %s: timeouts is not an object" % a.fixtures)
    for name in sorted(timeouts):
        if name not in TIMEOUT_NAMES:
            print("SEAM_REFUSED=timeouts.%s provider=unknown_key" % name)
            return 2
        v = timeouts[name]
        if name == "pass_seconds":
            # The runner's sleep between passes: any number above 0, so a
            # drain under E does not wait 15 s per pass.
            if isinstance(v, bool) or not isinstance(v, (int, float)) or not v > 0 or v != v or v == float("inf"):
                return _usage_error("the fixture %s: timeouts.pass_seconds is not a number above 0" % a.fixtures)
            continue
        if isinstance(v, bool) or not isinstance(v, int) or v < 1:
            return _usage_error("the fixture %s: timeouts.%s is not a whole number of at least 1" % (a.fixtures, name))

    hooks = fixture.pop("hooks", {})
    if not isinstance(hooks, dict):
        return _usage_error("the fixture %s: hooks is not an object" % a.fixtures)
    for name in sorted(hooks):
        if name not in HOOK_NAMES:
            print("SEAM_REFUSED=hooks.%s provider=unknown_key" % name)
            return 2
    if "before_effect" in hooks and not (isinstance(hooks["before_effect"], str) and hooks["before_effect"]):
        return _usage_error("the fixture %s: hooks.before_effect is not a command" % a.fixtures)
    if "stop_after_replace_write" in hooks and hooks["stop_after_replace_write"] is not True:
        return _usage_error("the fixture %s: hooks.stop_after_replace_write is not true" % a.fixtures)

    import _flow_factory
    import _flow_factory_table
    for m in (_flow_factory, _flow_factory_table):
        if os.path.dirname(os.path.realpath(m.__file__)) != bin_dir:
            return _usage_error("%s loaded from %s, not from %s" % (m.__name__, m.__file__, bin_dir))
    # One copy of _flow_factory for every engine module (plan 2.7's identity
    # rule): imported by name here, it is already the entry under that name.
    sys.modules["_flow_factory"] = _flow_factory

    try:
        _flow_factory_table.set_seam(fixture)
    except _flow_factory_table.SeamRefused as r:
        print(r.line)
        return 2
    except ValueError as e:
        return _usage_error("the fixture %s: %s" % (a.fixtures, e))
    _report_missing(_flow_factory_table)
    if "bootstrap_seconds" in timeouts:
        import _flow_factory_next
        _flow_factory_next.BOOTSTRAP_TIMEOUT_SECONDS = timeouts["bootstrap_seconds"]
    if "gate_run_seconds" in timeouts:
        import _flow_factory_next
        _flow_factory_next.GATE_RUN_SECONDS = timeouts["gate_run_seconds"]
    if "pass_seconds" in timeouts:
        import _flow_factory_run
        _flow_factory_run.PASS_SLEEP_SECONDS = timeouts["pass_seconds"]

    if hooks:
        why = _install_hooks(hooks)
        if why:
            return _usage_error("the fixture %s: %s" % (a.fixtures, why))

    return _flow_factory.main(list(a.rest))


def _install_hooks(hooks):
    """Wrap the engine methods the hooks name; a string saying why when a
    method is missing, so a hook never passes silently."""
    import subprocess
    import _flow_factory_next as nxt
    jp = nxt.JobPass
    if "before_effect" in hooks:
        if not hasattr(jp, "caller_effects"):
            return "hooks.before_effect: JobPass.caller_effects is missing"
        effects, fired = jp.caller_effects, []

        def caller_effects(self, d, *rest, **kw):
            if not fired and (d.event in nxt.RESULT_EVENTS or d.event.startswith("judge_")):
                fired.append(True)
                subprocess.run(["/bin/sh", "-c", hooks["before_effect"]], stdin=subprocess.DEVNULL, check=False)
            return effects(self, d, *rest, **kw)
        jp.caller_effects = caller_effects
    if "stop_after_replace_write" in hooks:
        for name in ("write_replacement", "write_held_failure"):
            if not hasattr(jp, name):
                return "hooks.stop_after_replace_write: JobPass.%s is missing" % name
            jp_method = getattr(jp, name)

            def stopping(self, *args, _m=jp_method, _name=name, **kw):
                _m(self, *args, **kw)
                sys.stderr.write("HOOK_STOP after %s\n" % _name)
                sys.stderr.flush()
                raise SystemExit(9)
            setattr(jp, name, stopping)
    return None


if __name__ == "__main__":
    sys.exit(run(sys.argv[1:]))
