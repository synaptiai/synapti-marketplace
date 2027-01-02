"""Witnesses for the factory's state table, from the docs checker alone (plan
1a T13): for every row, a (state, fact assignment) under which that row wins
its (state, event) pair, and how a test seeds the factory directory so the
engine's `next` raises that event with those facts.

Usage:
  witness.py [--table <transitions.json>] rows            one witness per row id
  witness.py [--table <transitions.json>] all             one per (row, state) win
  witness.py [--table <transitions.json>] fence <state> <event>
  witness.py [--table <transitions.json>] contradictions
  witness.py [--table <transitions.json>] row <id> [<state>]

`rows` and `all` print one JSON object per line, then a last line
`coverage ids <covered>/<row ids> pairs <witnesses>/<wins>`. `row` prints the
cheapest witness of one row id (in one state when given). `fence` prints the
first unbuilt fact, in sorted order, that the pair reads, and its phase.
`contradictions` prints, for each (state, event) pair, every assignment that
the fact dependencies forbid under which no row matches and no no_move_ok
entry agrees, as one JSON object per line, then `contradictions <n>`.

Nothing here reads the engine (bin/): the winners, the facts a pair reads and
the dependencies come from docs/flow-factory/check_transitions.py's Checker,
run over the table; the split of facts into built (1a) and unbuilt comes from
plan 2.11, written out below. A wrong split shows up in the test, not here:
the test entry point refuses a seam that names a built fact as unbuilt
(SEAM_REFUSED, exit 2), and an unbuilt fact the seam leaves out blocks the
pair (SEAM_MISSING).

The choice among the assignments under which a row wins: an assignment the
engine cannot produce is skipped (both derived facts true; slot_free true with
slot_available false; tree_dirty true with clone_config_changed true;
executor_can_confirm true in approve; a PR
change fact true for an event other than github_change, because a pending
change raises github_change first in the pass), and of the rest the one with
the lowest seeding cost wins, the first in the checker's order on a tie. The
cost counts what makes a scenario slow or adds a process: a dirty clone, a
changed clone config, a live orphan group, a second job holding the slot, a
stale probe record, and above all a real worker launch.
"""

# Keep the working directory off sys.path before any other import, as the
# plugin's Python units do (tests/syspath-guard.test.sh describes why).
# ruff: noqa: E401, E402
import os, sys
try:
    _flow_cwd = os.path.realpath(os.getcwd())
except OSError:
    _flow_cwd = None
sys.path[:] = [p for p in sys.path if p and os.path.isabs(p) and os.path.realpath(p) != _flow_cwd]

# Importing the checker must not write docs/flow-factory/__pycache__ into the
# repository (plan 2.16, Bytecode).
sys.dont_write_bytecode = True

import hashlib
import itertools
import json

HERE = os.path.dirname(os.path.realpath(__file__))
REPO_ROOT = os.path.realpath(os.path.join(HERE, "..", "..", "..", "..", ".."))
sys.path.insert(0, os.path.join(REPO_ROOT, "docs", "flow-factory"))
import check_transitions as ct  # noqa: E402

DEFAULT_TABLE = os.path.join(REPO_ROOT, "plugins", "flow", "references", "factory-transitions.json")

# Plan 2.11 "Built providers in 1a": every other fact of the table, except the
# two derived ones, is unbuilt in 1a and comes from the seam.
BUILT_1A = (
    "probes_stale", "group_gone", "orphan_group_alive", "attempts_exhausted", "slot_free", "slot_available",
    "tree_dirty", "clone_config_changed", "unvouched_session_action", "build_started", "blocked_before_spec",
    "reason_needs_info_exhausted", "round_limit_reached", "pr_exists", "pr_merged_by_person",
    "pr_closed_by_person", "foreign_head_change",
)
# Plan 1b (B13, B14 step 0): the facts phase 1b builds. A witness gives each
# one through the inputs the engine reads: the gh stand-in's world (the issue
# facts), job.json fields, the stored event's facts, or a settings file (the
# tier facts and the confirm input of blocking_write_confirm), never the seam.
BUILT_1B = (
    "issue_changed", "untrusted_edit", "needs_info_answer", "untrusted_needs_info_answer",
    "intake_rounds_exhausted", "cancel_signal", "untrusted_close", "via_comment", "retry_by_triage_only",
    "tier_confirm_blocking", "park_tier_confirm", "intent_effect_observed", "intent_key_not_confirm",
    "pending_intent_stale", "dependency_open", "creation_allowed",
)
# Plan 1c B12: the four facts phase 1c builds. A witness gives each one
# through what the engine reads (seed_1c): a live session's heartbeat, the
# session itself running next --executor interactive, a hold record, or the
# prepare result's terminal_reason, never the seam.
BUILT_1C = ("interactive_presence", "held_question", "executor_can_confirm", "failure_needs_person")
# Plan W3-2 (design-step D-09, D-17, D-18, D-34): the five facts phase 1d
# builds. A witness gives each one through what the engine reads (seed_1d):
# J/spec/risk.json, job.json's spec fields, the job clone's journal at HEAD,
# the approve event's arguments and the build result's verdict, never the
# seam.
BUILT_1D = ("spec_approval_required", "spec_change_needs_approval", "approval_matches_current",
            "spec_rounds_exhausted", "build_criteria_changed")
# Design-step E-08, E-10, E-19: the six facts phase 1e builds. A witness
# gives each one through what the engine reads (seed_1e): the gate stage
# result's record for the five gate facts, job.gate with the clone, the
# local bare origin's job branch and the PR head for gate_at_head, and the
# seam's built_inputs for prelaunch_protected_failed (E-19 adds it to the
# built facts a seam may give, so a test need not build a violation).
BUILT_1E = ("protected_change", "gate_commands_missing", "gate_pass", "diff_risk_needs_approval", "gate_at_head",
            "prelaunch_protected_failed")
# #359 design-step F-02, F-03: the six facts phase 1f builds. A witness gives
# each one through the seam's built_inputs (seed_1f; F-03 adds them to the
# built facts a seam may give), not through a ledger and review copies the
# test would build: EN1's seeding is W5-1's to change (plan W4-1).
BUILT_1F = ("valid_review_at_head", "ledger_passes", "marker_agreement", "escalated", "unresolved_findings",
            "head_moved")
# The D-07 text of a journal with none of the three marked sections, and its
# sha256: a fresh clone's HEAD holds no journal (design-step D-07 steps 1, 5).
ABSENT_TEXT = "## Specification\n<absent>\n## Factory criteria\n<absent>\n## Design\n<absent>\n"
ABSENT_HASH = hashlib.sha256(ABSENT_TEXT.encode("utf-8")).hexdigest()
# The rows whose 1d handlers read the clone's journal (spec_record,
# spec_rehash) or post the spec-approval notice (a world names the
# repository the notice is recorded for).
SPEC_CLONE_ROWS = ("13", "14", "20b", "20c", "52s")
SPEC_NOTICE_ROWS = ("14", "20b", "20c", "52s")
# A worker question's id (flow-question.sh's form), answered in a stage
# state (rows 67c, 67d), and the prepare kinds the result names
# (T:facts.failure_needs_person; the prepare directive's kinds as the plan's
# B7 notes list them: fetch_failed is one a retry can change).
WORKER_QID = "q-20261116T000000Z-0000a1"
PREPARE_KIND = {True: "bootstrap_failed", False: "fetch_failed"}
# The issue facts: read from the sync's issue reads, so a pair that reads one
# needs a world for the gh stand-in (plan 3.1).
ISSUE_FACTS = ("untrusted_edit", "needs_info_answer", "untrusted_needs_info_answer", "cancel_signal",
               "untrusted_close", "dependency_open")
# Journal wave 1, Tiers: the keys of the blocking writes left on the path to
# ready from each state.
PATH_KEYS = {}
for _s in ("intake", "prepare"):
    PATH_KEYS[_s] = ("issueAssign", "issueUpdate", "push", "prCreate")
for _s in ("spec", "build", "open_pr"):
    PATH_KEYS[_s] = ("push", "prCreate", "issueUpdate")
for _s in ("gate", "review", "rework", "sync", "resolve"):
    PATH_KEYS[_s] = ("push", "issueUpdate")
for _s in ("ready", "approve"):
    PATH_KEYS[_s] = ("issueUpdate",)
# Plan 5.3, write kind to tier key (PR create or edit is prCreate with no PR).
WRITE_KEYS = {"assignment": "issueAssign", "in-progress label": "issueUpdate", "push": "push",
              "PR create or edit": "prCreate", "review marker": "issueUpdate", "resolution marker": "issueUpdate",
              "replies": "issueUpdate", "ready mark": "issueUpdate", "undo of ready": "issueUpdate"}
VOUCH_AT = "2026-11-16T00:00:00Z"
# The id record_job_intent gives the first intent a fresh job records for
# row 40 (plan 2.2: issue-N-j<seq>-<row>-<k>, k = 1).
INTENT_ID = "issue-%d-j1-40-1"
# An intake judge reply that passes plan 5.3's output schema, per decision.
JUDGE = {
    "judge_accept": {"decision": "ACCEPT", "risk": "low", "surfaces": ["config"], "scope": "one setting",
                     "proposed_criteria": ["the port is read from the settings file"], "questions": [],
                     "reason": "clear"},
    "judge_needs_info": {"decision": "NEEDS_INFO", "risk": "low", "surfaces": [], "scope": "unclear",
                         "proposed_criteria": [], "questions": ["Which port?"], "reason": "a port is not named"},
    "judge_reject": {"decision": "REJECT", "risk": "high", "surfaces": [], "scope": "none",
                     "proposed_criteria": [], "questions": [], "reason": "out of scope"},
}
# Plan 2.11 seam kind 3, and design-step E-19 and F-03: the built facts a seam
# may give.
SEAM_BUILT = ("group_gone", "unvouched_session_action", "prelaunch_protected_failed") + BUILT_1F
# Plan 3.2, through plan 2.11: the phase that builds each unbuilt fact, for the
# fence's expected line. Only the facts a fence scenario can name are needed;
# the test checks the one it uses against the engine's output.
UNBUILT_PHASE = {
    "1g": ("base_moved", "merge_conflict", "conflict_protected", "question_already_answered",
           "resolve_repeat_blocked", "ready_mark_missing", "pending_undo_ready", "trusted_changes_requested",
           "open_questions_remaining", "cost_cap_reached"),
    "2": ("automerge_enabled", "automerge_switch_off", "automerge_tried_at_head", "precheck_passes",
          "checks_pending", "merge_done", "checks_all_success", "check_failed", "approval_valid_at_head",
          "ci_timeout"),
}
PR_CHANGE_FACTS = ("pr_merged_by_person", "pr_closed_by_person", "foreign_head_change")
# Job.json facts the plan's github_change seed leaves out of pending_changes.
JOB_FACTS = ("build_started", "round_limit_reached", "blocked_before_spec", "reason_needs_info_exhausted")
COMPUTED = ("resume_state", "blocked_stage")
ISSUE = 7
HEAD = "a" * 40
FOREIGN_HEAD = "b" * 40
PR = 12
# The arguments a person subcommand stores with its event (plan T13 seeds;
# plan B14 step 11: a current NI id with text, and the pending intent's id).
PERSON_ARGS = {"person_answer": {"qid": "NI-1", "text": "use port 8080"},
               "person_confirm": {"intent": INTENT_ID % ISSUE}}


def load(path):
    with open(path, encoding="utf-8") as f:
        data = json.load(f, object_pairs_hook=ct.no_duplicates)
    c = ct.Checker(data)
    if not c.run():
        raise SystemExit("witness.py: the checker refuses the table: %s" % "; ".join(c.errors[:3]))
    return data, c


def unbuilt_facts(data, c):
    derived = {c.bw_fact, c.pk["fact"] if c.pk else None}
    return set(f for f in data["facts"]
               if f not in BUILT_1A and f not in BUILT_1B and f not in BUILT_1C and f not in BUILT_1D
               and f not in BUILT_1E and f not in BUILT_1F and f not in derived)


def reads(data, c, state, event):
    """The facts the pair reads, as plan 2.11 defines facts_read: the guard
    facts of its rows, its no_move_ok "when" facts and, for the pass_first
    event, pass_first's "when" facts, closed under fact_dependencies, less
    the derived facts. Computed from the table with the checker's own
    closure, not from the engine."""
    rows = [r for r in c.rows if state in r["from"] and r.get("event") == event]
    facts = set()
    for r in rows:
        facts.update(r.get("guard", {}))
    for nm in data["events"][event].get("no_move_ok", []):
        if state in nm.get("states", []):
            facts.update(nm.get("when", {}))
    pf = data.get("pass_first") or {}
    if pf.get("event") == event:
        facts.update(pf.get("when", {}))
    facts = set(c.closure(facts, c.deps_for(state)))
    return sorted(facts - {c.bw_fact, c.pk["fact"] if c.pk else None})


def forced(c, state):
    """Facts a dependency with an empty "if" fixes in this state."""
    out = {}
    for dep in c.deps_for(state):
        if not dep["if"]:
            out.update(dep["then"])
    return out


def is_launch(row):
    """A launching row (T6: 66, 66b, 66bp, 66i, 66m, 66p): a launch_due row
    with an effect that starts with "launch"."""
    return row["event"] == "launch_due" and any(e.startswith("launch") for e in row.get("effects", []))


def recorded_values(c, row, key):
    """The values the parking rows a computed-target row resumes from record
    for key (the checker's records, read from the table)."""
    parked = row["from"][0]
    rf = row.get("resume_from")
    if rf == "*":
        srcs = [x for x in c.rows if x.get("to") == parked and not x.get("stay") and key in x.get("records", {})]
    else:
        srcs = [c.by_id[i] for i in (rf or []) if i in c.by_id]
    out = set()
    for x in srcs:
        m = x.get("records", {}).get(key)
        if m is None:
            continue
        for fs in x["from"]:
            v = m.get(fs, m.get("default")) if isinstance(m, dict) else m
            if v is None:
                continue
            for y in (v if isinstance(v, list) else [v]):
                out.add(fs if y == "$from" else y)
    return out


def resume_seed(c, row, a):
    """The value a computed-target row moves to: the first of its resume list
    that a parking row records and that agrees with blocked_before_spec when
    the pair reads it. None when no value fits."""
    key = row["to"]
    values = recorded_values(c, row, key)
    for v in row.get("resume", []):
        if v not in values:
            continue
        if key == "blocked_stage" and "blocked_before_spec" in a and (v in ("intake", "prepare")) != a["blocked_before_spec"]:
            continue
        return v
    return None


def realizable(c, row, state, event, a, rd):
    """Why the engine cannot produce this assignment, or None."""
    bwf, pkf = c.bw_fact, (c.pk["fact"] if c.pk else None)
    if a.get(bwf) and a.get(pkf):
        return "both derived facts true"
    if a.get("slot_free") is True and a.get("slot_available") is False:
        return "slot_free true needs a free slot, which makes slot_available true"
    if a.get("tree_dirty") is True and a.get("clone_config_changed") is True:
        return "tree_dirty reads false when clone_config_changed is true"
    if a.get("executor_can_confirm") is True and state == "approve":
        # Plan 1c B12 interface contract (map-seams R3).
        return "executor_can_confirm is false in approve"
    if event != "github_change" and any(a.get(f) for f in PR_CHANGE_FACTS if f in rd):
        return "a pending PR change raises github_change first"
    if row is not None and row.get("to") in COMPUTED and resume_seed(c, row, a) is None:
        return "no recorded resume value agrees with the facts"
    # One gate record has one result (design-step E-10): protected and
    # gate_commands_missing are not both true, and a diff risk needs an
    # approval only for a record that passed.
    if a.get("protected_change") is True and a.get("gate_commands_missing") is True:
        return "a gate record is either protected or gate_commands_missing"
    if a.get("diff_risk_needs_approval") is True and a.get("gate_pass") is not True:
        return "diff_risk_needs_approval is false for a record that did not pass"
    return None


def cost(data, c, row, state, event, a, rd):
    k = 0
    if "tree_dirty" in rd or "clone_config_changed" in rd:
        k += 2
    k += 3 * bool(a.get("tree_dirty")) + 3 * bool(a.get("clone_config_changed"))
    k += 4 * bool(a.get("orphan_group_alive"))
    k += 2 * (a.get("slot_free") is False) + 2 * (a.get("slot_available") is False)
    k += 1 * bool(a.get("probes_stale"))
    if event == "lease_expired":
        k += 1
    if row is not None and is_launch(row) and data["states"][state].get("run_by") == "worker":
        k += 20
    # Plan 1c B7, B12: the prepare directive runs for real (a clone, a
    # launcher process); the seam may not give it a body.
    if row is not None and is_launch(row) and state in ("prepare", "gate"):
        # The gate directive runs for real too (design-step E-19).
        k += 20
    # gate_at_head true needs a clone, a local bare origin with the job
    # branch at the clone's HEAD and the PR head there (seed_1e).
    k += 4 * bool(a.get("gate_at_head"))
    # A session stub for executor_can_confirm or interactive_presence.
    k += 2 * bool(a.get("executor_can_confirm")) + 2 * bool(a.get("interactive_presence"))
    # A clone with a spec recorded against it, or a journal commit for the
    # criteria a build changed (seed_1d).
    k += 2 * bool(a.get("spec_change_needs_approval")) + 2 * bool(a.get("build_criteria_changed"))
    return k


def derived_inputs(c, rows, state, a):
    bwf, pkf = c.bw_fact, (c.pk["fact"] if c.pk else None)
    a0 = dict(a)
    a0[bwf] = False
    if pkf:
        a0[pkf] = False
    top0 = c.top_rows(rows, a0)
    if a.get(pkf):
        return {"prepush_fails": True}
    if pkf and len(top0) == 1 and c.pk["write"] in c.writes_for(top0[0], state):
        # With no seam value the engine runs the real pre-push check
        # (design-step E-13), which needs a clone and an origin; the
        # witness gives the input it means instead.
        return {"prepush_fails": False}
    if not (a.get(bwf) or a.get(pkf)):
        return {}
    # The confirm input comes from the tier keys of the winner's writes, set
    # to confirm in a settings file (plan 3.3); the seam gives none.
    return {}


def confirm_tiers(c, rows, state, a):
    """{tier key: "confirm"} for each write of the row that wins with
    blocking_write_confirm false, when the witness needs it true (plan 3.3,
    witness.py)."""
    bwf = c.bw_fact
    if not a.get(bwf):
        return {}
    a0 = dict(a)
    a0[bwf] = False
    if c.pk:
        a0[c.pk["fact"]] = False
    top0 = c.top_rows(rows, a0)
    return {WRITE_KEYS[w]: "confirm" for w in c.writes_for(top0[0], state)}


def candidates(data, c):
    """Every (row id, state) win as (cost, order, witness), in the checker's
    pair order and assignment order."""
    order = 0
    for (state, event), (rows, facts, deps) in c.pair_info.items():
        rd = reads(data, c, state, event)
        bwf, pkf = c.bw_fact, (c.pk["fact"] if c.pk else None)
        for a in c.assignments_of(facts, deps):
            # The checker's derived-fact filters (check_transitions.py, the
            # blocking_write and push_check blocks of coverage()).
            if bwf in a and a[bwf]:
                a0 = dict(a)
                a0[bwf] = False
                if not c.consistent(a0, deps):
                    continue
                top0 = c.top_rows(rows, a0)
                if len(top0) != 1 or not c.writes_for(top0[0], state):
                    continue
            if pkf in a and a[pkf]:
                a1 = dict(a)
                a1[pkf] = False
                if not c.consistent(a1, deps):
                    continue
                top1 = c.top_rows(rows, a1)
                if len(top1) != 1 or c.pk["write"] not in c.writes_for(top1[0], state):
                    continue
            top = c.top_rows(rows, a)
            if len(top) != 1:
                continue
            row = top[0]
            order += 1
            if realizable(c, row, state, event, a, rd) is not None:
                continue
            yield (cost(data, c, row, state, event, a, rd), order,
                   witness(data, c, rows, row, state, event, a, rd))


def witness(data, c, rows, row, state, event, a, rd, issue=ISSUE):
    """The witness of row (None for a contradiction: no row wins) in state
    for event under assignment a, with its seeds for job issue-<issue>-j1."""
    key = "issue-%d-j1" % issue
    unbuilt = unbuilt_facts(data, c)
    read_a = {f: a[f] for f in rd}
    w = {"id": row["id"] if row is not None else None, "issue": issue, "key": key, "state": state, "event": event,
         "assignment": read_a,
         "unbuilt": {f: v for f, v in read_a.items() if f in unbuilt},
         "built": {f: v for f, v in read_a.items() if f in BUILT_1A},
         "built_1b": {f: v for f, v in read_a.items() if f in BUILT_1B},
         "built_1c": {f: v for f, v in read_a.items() if f in BUILT_1C},
         "built_1d": {f: v for f, v in read_a.items() if f in BUILT_1D},
         "built_1e": {f: v for f, v in read_a.items() if f in BUILT_1E},
         "built_1f": {f: v for f, v in read_a.items() if f in BUILT_1F},
         "derived_inputs": derived_inputs(c, rows, state, a),
         "built_inputs": {}}
    run_by = data["states"][state].get("run_by")
    built = w["built"]
    # The seam gives group_gone (the kill-and-confirm result) and, for an
    # engine event, unvouched_session_action; a person event carries the
    # latter in its pending file, as the person subcommand stores it.
    if "group_gone" in built:
        w["built_inputs"]["group_gone"] = built["group_gone"]
    person = event.startswith("person_")
    if "unvouched_session_action" in built and not person:
        w["built_inputs"]["unvouched_session_action"] = built["unvouched_session_action"]

    job = {}
    fix = dict(forced(c, state))
    fix.update(read_a)
    if "build_started" in fix:
        job["build_started"] = bool(fix["build_started"])
    if fix.get("attempts_exhausted") is True:
        job["attempt"] = 2
    if "round_limit_reached" in fix:
        job["round"], job["round_limit"] = (1, 1) if fix["round_limit_reached"] else (0, 3)
    if fix.get("reason_needs_info_exhausted") is True:
        job["reason"] = "needs_info_exhausted"
    if "blocked_before_spec" in fix:
        job["blocked_stage"] = "intake" if fix["blocked_before_spec"] else "build"
    pr_facts = {f: bool(read_a.get(f)) for f in PR_CHANGE_FACTS}
    pr_fixture = None
    if read_a.get("pr_exists") is True or any(pr_facts.values()):
        job["pr"] = PR
        job["head_sha"] = HEAD
        merged, closed = pr_facts["pr_merged_by_person"], pr_facts["pr_closed_by_person"]
        pr_fixture = {"key": "api_repos_flow-e2e_scratch_pulls_%d" % PR,
                      "json": {"number": PR, "state": "closed" if (merged or closed) else "open",
                               "merged": merged, "merged_at": "2026-11-16T09:00:00Z" if merged else None,
                               "head": {"sha": FOREIGN_HEAD if pr_facts["foreign_head_change"] else HEAD}}}
    elif "pr_exists" in fix and fix["pr_exists"] is False:
        job["pr"] = None
    slot = None
    if "slot_free" in read_a or "slot_available" in read_a:
        if read_a.get("slot_available") is False or (read_a.get("slot_free") is False
                                                       and "slot_available" not in read_a):
            slot = "other_job"
            job["holds_slot"] = False
        elif read_a.get("slot_free") is False:
            slot = "own"
            job["holds_slot"] = True
        else:
            job["holds_slot"] = False
    expect = {"row": row["id"] if row is not None else None}
    if row is None:
        expect["refused"] = "TRANSITION_REFUSED=%s->?: no row wins for event %s" % (state, event)
    elif row.get("stay"):
        expect["stay"] = True
    elif row["to"] in COMPUTED:
        v = resume_seed(c, row, a)
        job[row["to"]] = v
        expect["to"] = v
        expect["resume_seed"] = {row["to"]: v}
    else:
        expect["to"] = row["to"]
    if expect.get("to") is not None:
        kind = data["states"][expect["to"]]["kind"]
        if expect["to"] == data["rules"].get("goal_state") or kind in ("parked", "terminal"):
            expect["holds_slot"] = False

    did = "%s-%s-1" % (key, state) if state in data["events"]["launch_due"]["occurs_in"] else None
    seed = {"job": job, "slot": slot, "pr_fixture": pr_fixture,
            "clone": "tree_dirty" in rd or "clone_config_changed" in rd,
            "dirty": read_a.get("tree_dirty") is True,
            "config_change": read_a.get("clone_config_changed") is True,
            "orphan": read_a.get("orphan_group_alive") is True,
            "stale_probes": read_a.get("probes_stale") is True,
            "pending": None, "directive": None, "result": None, "lease": False,
            "bodies": {}, "worker_launch": False, "judge_launch": None, "issue_md": False,
            "world": None, "tiers": {}, "pending_intent": None, "question": None,
            "session": None, "heartbeat": False, "hold": None}
    if event == "github_change":
        guard = row.get("guard", {}) if row is not None else a
        names = [f for f, v in guard.items() if v is True and f in rd and f not in JOB_FACTS
                 and f not in PR_CHANGE_FACTS and f != "pr_exists" and (f in unbuilt or f in BUILT_1F)]
        if not names and not any(pr_facts.values()):
            names = ["issue_changed"]
        job["pending_changes"] = names
    elif person:
        args = {"intent": INTENT_ID % issue} if event == "person_confirm" else PERSON_ARGS.get(event, {})
        if event == "person_answer" and "held_question" in read_a:
            # A worker's question, answered by choice (plan 1c B12).
            args = {"qid": WORKER_QID, "choice": 1}
        seed["pending"] = {"event": event, "channel": "terminal", "args": args,
                           "facts": {"unvouched_session_action": bool(read_a.get("unvouched_session_action", False)),
                                     "via_comment": bool(read_a.get("via_comment", False)),
                                     "retry_by_triage_only": bool(read_a.get("retry_by_triage_only", False))}}
    elif event.startswith("judge_") or event in ("stage_succeeded", "stage_failed"):
        seed["directive"] = {"id": did, "kind": run_by, "stage": state, "max_budget_usd": 0.5}
        ok = event != "stage_failed"
        seed["result"] = {"outcome": "completed" if ok else "error",
                          "event": event if event in ("stage_succeeded", "stage_failed") else None}
        if event in JUDGE and state == "intake":
            # Rows 4, 5 and 6 read the judge reply from the result file (plan
            # 5.3 Context); row 6 reads the comment and answer ids from the
            # issue.md the judge read (B14 step 11).
            seed["result"]["judge"] = JUDGE[event]
            seed["issue_md"] = event == "judge_accept"
        seed["pending"] = {"event": event, "channel": "launcher", "args": {"directive": did}, "facts": {}}
        job["directive"] = did
        job["holds_slot"] = job.get("holds_slot", True)
    elif event == "lease_expired":
        seed["directive"] = {"id": did, "kind": run_by, "stage": state, "max_budget_usd": 0.5}
        seed["lease"] = True
        job["directive"] = did
        job["holds_slot"] = job.get("holds_slot", True)
    elif event == "worker_parked":
        # A park the launcher decided carries its run's result, as a stage
        # event does (plan 1c B13 step 3): the current directive, a result
        # whose event is worker_parked, and the qid.
        seed["directive"] = {"id": did, "kind": run_by, "stage": state, "max_budget_usd": 0.5}
        seed["result"] = {"outcome": "no_result", "event": "worker_parked", "parked_qid": WORKER_QID}
        seed["pending"] = {"event": event, "channel": "launcher", "args": {"directive": did, "qid": WORKER_QID},
                           "facts": {}}
        job["directive"] = did
        job["holds_slot"] = job.get("holds_slot", True)
    elif event == "question_stored":
        seed["pending"] = {"event": event, "channel": "launcher", "args": {}, "facts": {}}
    elif event == "launch_due":
        job["directive"] = None
        if row is not None and is_launch(row):
            if run_by == "worker":
                # A worker runs in the job clone (the launcher's cwd).
                seed["worker_launch"] = True
                seed["clone"] = True
            elif run_by == "judge" and state == "intake":
                # The intake judge is launched for real (B14 step 11): the
                # sync writes the issue set row 66i reads, and the judge
                # stand-in answers ACCEPT.
                seed["judge_launch"] = JUDGE["judge_accept"]
            else:
                seed["bodies"] = {"%s:%s" % (run_by, state): "judge_approve" if run_by == "judge" else "succeeded"}
    seed_1b(c, rows, row, state, event, read_a, job, seed, a)
    seed_1c(state, event, read_a, job, seed, key)
    seed_1d(row, state, event, read_a, job, seed)
    seed_1e(row, state, event, read_a, job, seed, w)
    seed_1f(read_a, w)
    # sync_tick needs nothing beyond the state: the pass raises it in every
    # state where it occurs.
    w["seed"] = seed
    w["expect"] = expect
    w["fixture"] = {"unbuilt": {key: w["unbuilt"]}}
    if w["derived_inputs"]:
        w["fixture"]["derived_inputs"] = w["derived_inputs"]
    if w["built_inputs"]:
        w["fixture"]["built_inputs"] = w["built_inputs"]
    if seed["bodies"]:
        w["fixture"]["bodies"] = seed["bodies"]
    w["to_text"] = "refused" if row is None else "stay" if expect.get("stay") else expect["to"]
    return w


def seed_1b(c, rows, row, state, event, a, job, seed, full):
    """The inputs of the 1b facts the witness reads (plan 3.3, witness.py):
    seed["world"] for the gh stand-in when the pair reads an issue fact or
    needs GitHub (the sync of row 66i, a pending intent's lookup and run);
    seed["tiers"] for the settings file; job.json fields for the facts the
    table computes; seed["pending_intent"] and seed["question"] for the
    records the caller handlers read."""
    tiers = confirm_tiers(c, rows, state, full)
    world = None
    if set(a) & set(ISSUE_FACTS) or seed.get("judge_launch"):
        world = {}
    if "needs_info_answer" in a or "untrusted_needs_info_answer" in a or (
            event == "person_answer" and "held_question" not in a):
        job["needs_info"] = {"asked_at": "2026-11-16T00:30:00Z", "questions": ["NI-1"], "round": 1, "earlier": []}
        seed["question"] = "NI-1"
    if "issue_changed" in a:
        if a["issue_changed"]:
            job.update(baseline_pending=False, baseline_digest="0" * 64, issue_digest="1" * 64)
        else:
            job["baseline_pending"] = True
    if "intake_rounds_exhausted" in a:
        job["intake_round"] = 3 if a["intake_rounds_exhausted"] else 0
    if state == "waiting_operator" and "park_tier_confirm" in a:
        job["reason"] = "tier_confirm" if a["park_tier_confirm"] else "write_confirm"
    if a.get("tier_confirm_blocking"):
        path = state if state != "waiting_operator" else job.get("resume_state")
        keys = PATH_KEYS.get(path, PATH_KEYS["intake"])
        tiers[keys[-1]] = "confirm"
    intent = state == "waiting_operator" and a.get("park_tier_confirm") is not True and (
        set(a) & {"intent_effect_observed", "intent_key_not_confirm", "pending_intent_stale"}
        or event == "person_confirm")
    if intent:
        kind = "comment" if a.get("pending_intent_stale") else "assign_label"
        seed["pending_intent"] = {"kind": kind, "observed": bool(a.get("intent_effect_observed"))}
        if a.get("intent_key_not_confirm") is False:
            tiers["issueUpdate" if kind == "comment" else "issueAssign"] = "confirm"
        if a.get("pending_intent_stale"):
            changes = list(job.get("pending_changes") or [])
            if "foreign_head_change" not in changes:
                job["pending_changes"] = changes + ["foreign_head_change"]
        world = world if world is not None else {}
    if world is not None:
        world.update({"untrusted_edit": bool(a.get("untrusted_edit")),
                      "trusted_reply": bool(a.get("needs_info_answer")),
                      "untrusted_reply": bool(a.get("untrusted_needs_info_answer")),
                      "cancel": bool(a.get("cancel_signal")), "untrusted_close": bool(a.get("untrusted_close")),
                      "blocker_open": bool(a.get("dependency_open")),
                      "observed": bool(a.get("intent_effect_observed"))})
        job["vouch_at"] = VOUCH_AT
    seed["world"] = world
    seed["tiers"] = tiers


def seed_1c(state, event, a, job, seed, key):
    """The inputs of the 1c facts the witness reads (plan 1c B12):
    seed["session"] "default" runs next --executor interactive below a
    session stub whose default-mode record is written just before, for
    executor_can_confirm true (false needs nothing: the headless pass gives
    it); seed["heartbeat"] a heartbeat of a live session stub, written by the
    engine's own writer, for interactive_presence true (the probe record says
    P14 passed); seed["hold"] the hold record for the answered worker
    question, held, naming the job's current directive, for held_question
    true; the prepare result's terminal_reason for failure_needs_person."""
    if a.get("executor_can_confirm") is True:
        seed["session"] = "default"
    if a.get("interactive_presence") is True:
        seed["heartbeat"] = True
    if a.get("held_question") is True:
        did = "%s-%s-1" % (key, state)
        job["directive"] = did
        job["holds_slot"] = job.get("holds_slot", True)
        seed["directive"] = {"id": did, "kind": "worker", "stage": state, "max_budget_usd": 0.5}
        seed["hold"] = {"qid": WORKER_QID, "directive": did, "stage": state}
        # Row 67c's handler answers the question in the clone's store with
        # flow-question.sh (plan 1c B13 step 2), so the clone holds it.
        seed["clone"] = True
        # The engine's poll count runs before the answer is decided and
        # parks a held question at a pass with no interactive presence, so
        # the pass has a live session's heartbeat.
        seed["heartbeat"] = True
    if "failure_needs_person" in a and isinstance(seed.get("result"), dict):
        seed["result"]["terminal_reason"] = PREPARE_KIND[bool(a["failure_needs_person"])]
    if state == "waiting_operator" and a.get("park_tier_confirm") is True and "tier_confirm_blocking" not in a \
            and not job.get("resume_state"):
        # A tier_confirm park that stays (row 41n) records no resume_state.
        # The pass's later sync_tick now reads executor_can_confirm for real
        # (false in a headless pass), so a confirm key on the path keeps it a
        # no-move (T:events.sync_tick no_move_ok) instead of resuming into a
        # state no parking row recorded; a real tier_confirm park has one.
        seed["tiers"][PATH_KEYS["intake"][-1]] = "confirm"


def seed_1d(row, state, event, a, job, seed):
    """The inputs of the 1d facts the witness reads (plan W3-2 step 6):
    seed["spec_risk_file"] the check J/spec/risk.json holds (high for
    spec_approval_required true, normal for false; intake risk low);
    spec_change_needs_approval through job.spec_hash (none: the fact is false
    without a read; "0"*64 with spec_risk effective high: the hash at the
    clone's HEAD differs); approval_matches_current through the approve
    event's spec_hash against job.spec_hash, which is the hash of the
    clone's HEAD (no journal, ABSENT_HASH), and, when resume_state is gate,
    seed["approve_head"] (the event names the clone's HEAD);
    spec_rounds_exhausted through job.spec_round against the default
    maxRounds 3; build_criteria_changed through seed["criteria_commit"]: the
    test commits a journal with a marked criteria item on the clone's HEAD
    and gives the result a verdict whose criteria_commit is the commit
    before it (true), or gives no verdict (false). A row whose handlers read
    the clone or post the spec notice gets the clone and a world."""
    rid = row["id"] if row is not None else None
    if "spec_approval_required" in a:
        seed["spec_risk_file"] = "high" if a["spec_approval_required"] else "normal"
        job["intake"] = {"risk": "low", "surfaces": [], "scope": "s"}
    if a.get("spec_change_needs_approval") is True:
        job["spec_hash"] = "0" * 64
        job["spec_risk"] = {"intake": "high", "check": "high", "effective": "high"}
        seed["clone"] = True
    if a.get("build_criteria_changed") is True:
        seed["criteria_commit"] = True
        seed["clone"] = True
    if "spec_rounds_exhausted" in a:
        job["spec_round"] = 3 if a["spec_rounds_exhausted"] else 0
    if "approval_matches_current" in a:
        job["spec_hash"] = ABSENT_HASH
        seed["clone"] = True
        args = {"spec_hash": ABSENT_HASH[:12] if a["approval_matches_current"] else "0" * 12}
        if isinstance(seed.get("pending"), dict):
            seed["pending"]["args"] = args
        seed["approve_head"] = job.get("resume_state") == "gate"
    if rid in SPEC_CLONE_ROWS:
        seed["clone"] = True
    if rid in SPEC_NOTICE_ROWS and seed.get("world") is None:
        seed["world"] = {"untrusted_edit": False, "trusted_reply": False, "untrusted_reply": False, "cancel": False,
                         "untrusted_close": False, "blocker_open": False, "observed": False}
        job["vouch_at"] = VOUCH_AT


def gate_record(a):
    """The gate record a gate stage result carries for the assignment
    (design-step E-09 record fields; E-10's facts read result,
    protected_violations, goal_hash_ok and diff_risk)."""
    if a.get("protected_change") is True:
        result = "protected"
    elif a.get("gate_commands_missing") is True:
        result = "gate_commands_missing"
    elif a.get("gate_pass") is True:
        result = "pass"
    else:
        result = "fail"
    risk = None
    if result == "pass":
        level = "high" if a.get("diff_risk_needs_approval") else "normal"
        risk = {"level": level, "high": level == "high", "reason": None, "files": ["b.txt"]}
    found = [{"path": ".github/workflows/x.yml", "change": "A", "set": "protected", "when": "gate"}] \
        if result == "protected" else []
    return {"head_sha": HEAD, "base_sha": HEAD, "merge_base": HEAD,
            "gate_def_ref": "refs/remotes/origin/main@%s none" % HEAD, "interpreter": "/usr/bin/python3",
            "commands": [], "advisory_checks": [], "protected_violations": found, "goal_status": None,
            "goal_hash_ok": None, "diff_risk": risk, "timeout_seconds": None, "round": 0,
            "ran_at": VOUCH_AT, "reused_from": None, "definition_sha256": "0" * 64, "result": result}


def seed_1e(row, state, event, a, job, seed, w):
    """The inputs of the 1e facts the witness reads (design-step E-08, E-10,
    E-19): the four facts of the gate result through the record in the
    stored gate result (seed["result"]["gate"]); gate_at_head false through
    job.gate null (the fact then reads no git), true through
    seed["gate_at_head"]: the test makes a local bare origin whose job
    branch is the clone's HEAD and sets job.gate, job.head_sha and the PR
    fixture's head to that commit; prelaunch_protected_failed through the
    seam's built_inputs. Row 23b's notice needs a world."""
    rid = row["id"] if row is not None else None
    if isinstance(seed.get("result"), dict) and state == "gate" and \
            set(a) & {"protected_change", "gate_commands_missing", "gate_pass", "diff_risk_needs_approval"}:
        seed["result"]["gate"] = gate_record(a)
    if "gate_at_head" in a:
        if a["gate_at_head"]:
            seed["gate_at_head"] = True
            seed["clone"] = True
            # The fact compares the PR head the sync read this pass, so the
            # job has a PR and the gh stand-in answers for it (the test sets
            # its head to the clone's HEAD).
            job["pr"] = PR
            job["head_sha"] = HEAD
            if seed.get("pr_fixture") is None:
                seed["pr_fixture"] = {"key": "api_repos_flow-e2e_scratch_pulls_%d" % PR,
                                      "json": {"number": PR, "state": "open", "merged": False, "merged_at": None,
                                               "head": {"sha": HEAD}}}
        else:
            job["gate"] = None
    if "prelaunch_protected_failed" in a:
        w["built_inputs"]["prelaunch_protected_failed"] = a["prelaunch_protected_failed"]
    # Plan W5-1 (design-step E-12, E-15): a row with the push effect (21, 30,
    # 34) pushes for real, so its stage result needs a clone, a local bare
    # origin for the push, and the result's head at the clone's HEAD (else
    # push_head_not_stage_head); row 21 also writes the PR from the engine
    # copy J/pr/<did>.md into a gh world.
    effects = row.get("effects", []) if row is not None else []
    if event == "stage_succeeded" and "push" in effects:
        seed["push"] = True
        seed["clone"] = True
        if any(e.startswith("create the draft PR") for e in effects):
            seed["pr_copy"] = True
            if seed.get("world") is None:
                seed["world"] = {"untrusted_edit": False, "trusted_reply": False, "untrusted_reply": False,
                                 "cancel": False, "untrusted_close": False, "blocker_open": False,
                                 "observed": False}
                job["vouch_at"] = VOUCH_AT
    if rid == "23b" and seed.get("world") is None:
        seed["world"] = {"untrusted_edit": False, "trusted_reply": False, "untrusted_reply": False, "cancel": False,
                         "untrusted_close": False, "blocker_open": False, "observed": False}
        job["vouch_at"] = VOUCH_AT
    # Plan W5-1 (#359 design-step F-12): a review, rework or resolve
    # stage_succeeded whose row (not 40, not 21f) lists writes makes the
    # stage's writes: a push when the writes list push (pushed for real, as
    # above), and the review and resolution markers on the job's PR, posted
    # from the engine copies of the stage's out files into a gh world
    # (seed["posts"] names the stage; the test writes the copies, the PR and,
    # for a review, the launch's route.env).
    writes = row.get("writes") if row is not None else None
    if isinstance(writes, dict):
        writes = writes.get(state, writes.get("default", []))
    writes = list(writes or [])
    if event == "stage_succeeded" and state in ("review", "rework", "resolve") and rid not in ("40", "21f") \
            and writes:
        if "push" in writes:
            seed["push"] = True
            seed["clone"] = True
        if set(writes) & {"review marker", "resolution marker", "replies"}:
            seed["posts"] = state
            job["pr"] = PR
            if seed.get("world") is None:
                seed["world"] = {"untrusted_edit": False, "trusted_reply": False, "untrusted_reply": False,
                                 "cancel": False, "untrusted_close": False, "blocker_open": False,
                                 "observed": False}
                job["vouch_at"] = VOUCH_AT


def seed_1f(a, w):
    """The 1f facts the witness reads, given through the seam's built_inputs
    (#359 design-step F-03)."""
    for f in BUILT_1F:
        if f in a:
            w["built_inputs"][f] = a[f]


def best_per(cands, keyfn):
    best = {}
    for k, order, w in cands:
        key = keyfn(w)
        if key not in best or (k, order) < best[key][:2]:
            best[key] = (k, order, w)
    return best


def summary(data, c, covered, count):
    ids = sorted(set(r["id"] for r in c.rows), key=ct.id_key)
    return "coverage ids %d/%d pairs %d/%d" % (len(covered), len(ids), count, len(c.wins))


def first_unbuilt(data, c, state, event):
    rd = reads(data, c, state, event)
    unbuilt = unbuilt_facts(data, c)
    for f in rd:
        if f in unbuilt:
            for phase, facts in UNBUILT_PHASE.items():
                if f in facts:
                    return f, phase
            return f, "?"
    return None, None


def contradictions(data, c):
    """Per (state, event) pair, the cheapest assignment of the facts the pair
    reads that the fact dependencies forbid, under which no row matches and
    no no_move_ok entry agrees, and that the engine can still be given; as a
    witness with row None for job issue-<101 + i>."""
    out = []
    for (state, event), (rows, facts, deps) in c.pair_info.items():
        nmo = [nm for nm in data["events"][event].get("no_move_ok", []) if state in nm.get("states", [])]
        rd = reads(data, c, state, event)
        best = None
        for order, bits in enumerate(itertools.product((False, True), repeat=len(rd))):
            a = dict(zip(rd, bits))
            if c.consistent(a, deps):
                continue
            a2 = dict(a)
            a2[c.bw_fact] = False
            if c.pk:
                a2[c.pk["fact"]] = False
            if c.top_rows(rows, a2):
                continue
            if any(c.agrees(nm.get("when", {}), a2) for nm in nmo):
                continue
            if realizable(c, None, state, event, a, rd) is not None:
                continue
            k = cost(data, c, None, state, event, a, rd)
            if best is None or (k, order) < best[:2]:
                best = (k, order, a)
        if best is not None:
            out.append(witness(data, c, rows, None, state, event, best[2], rd, issue=101 + len(out)))
    return out


def main(argv):
    table = DEFAULT_TABLE
    if argv[:1] == ["--table"]:
        table, argv = argv[1], argv[2:]
    data, c = load(table)
    cmd = argv[0] if argv else "rows"
    if cmd in ("rows", "all"):
        cands = list(candidates(data, c))
        pairs = best_per(cands, lambda w: (w["id"], w["state"]))
        best = pairs if cmd == "all" else best_per(cands, lambda w: w["id"])
        items = sorted(best.values(), key=lambda t: (ct.id_key(t[2]["id"]), t[2]["state"]))
        for _, _, w in items:
            print(json.dumps(w, sort_keys=True, separators=(",", ":")))
        print(summary(data, c, set(w["id"] for _, _, w in items), len(pairs)))
        return 0
    if cmd == "row":
        rid = argv[1]
        state = argv[2] if len(argv) > 2 else None
        best = None
        for k, order, w in candidates(data, c):
            if w["id"] == rid and (state is None or w["state"] == state) and (best is None or (k, order) < best[:2]):
                best = (k, order, w)
        if best is None:
            print("no witness for row %s%s" % (rid, " in " + state if state else ""), file=sys.stderr)
            return 1
        print(json.dumps(best[2], sort_keys=True, separators=(",", ":")))
        return 0
    if cmd == "fence":
        f, phase = first_unbuilt(data, c, argv[1], argv[2])
        print("%s %s" % (f, phase))
        return 0
    if cmd == "contradictions":
        found = contradictions(data, c)
        for x in found:
            print(json.dumps(x, sort_keys=True, separators=(",", ":")))
        print("contradictions %d" % len(found))
        return 0
    print("witness.py: unknown command %s" % cmd, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
