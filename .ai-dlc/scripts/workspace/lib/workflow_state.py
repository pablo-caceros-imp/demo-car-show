#!/usr/bin/env python3
"""
JSON persistence engine for scripts/workspace/orchestration-state.sh.

This module owns all reads/writes of a ticket's workflow directory:

    .ai-dlc/workflow/<TICKET_ID>/
        state.json      current snapshot (rewritten in place)
        events.jsonl    lifecycle transition history only (append-only)
        messages.jsonl  agent/human conversation feed (append-only)
        runs/run-NNN.json  one file per agent execution

It is intentionally the *only* place that knows the on-disk shape of
these files. orchestration-state.sh is a thin bash CLI (usage text, flag
parsing, ticket-id validation, error formatting) that shells out to this
module for every command; agents never touch these files directly.

Invocation: `python3 workflow_state.py <command>` with a single JSON
object of parameters on stdin (`{"workflowDir": "...", ...command
params...}`). Prints one JSON object to stdout on success and exits 0;
prints a plain-text error to stderr and exits 1 on failure.
"""
import json
import os
import sys
from datetime import datetime, timezone

VALID_STATES = [
    "PLANNING", "READY_FOR_IMPLEMENTATION", "IMPLEMENTING",
    "READY_FOR_REVIEW", "REVIEWING", "CHANGES_REQUIRED", "READY_TO_MERGE",
    "RESOLVING_CONFLICTS", "COMPLETED", "BLOCKED",
]
VALID_ACTORS = ["orchestrator", "developer", "reviewer", "conflict-resolver", "human"]
TERMINAL_STATES = {"COMPLETED"}
# "FROM -> TO": allowed actors
TRANSITIONS = {
    ("PLANNING", "READY_FOR_IMPLEMENTATION"): {"orchestrator"},
    ("READY_FOR_IMPLEMENTATION", "IMPLEMENTING"): {"orchestrator"},
    ("IMPLEMENTING", "READY_FOR_REVIEW"): {"developer"},
    ("READY_FOR_REVIEW", "REVIEWING"): {"orchestrator"},
    ("REVIEWING", "READY_TO_MERGE"): {"reviewer"},
    ("REVIEWING", "CHANGES_REQUIRED"): {"reviewer"},
    ("CHANGES_REQUIRED", "IMPLEMENTING"): {"orchestrator"},
    ("READY_TO_MERGE", "COMPLETED"): {"orchestrator"},
    ("READY_TO_MERGE", "RESOLVING_CONFLICTS"): {"orchestrator"},
    ("RESOLVING_CONFLICTS", "READY_FOR_REVIEW"): {"conflict-resolver"},
}

VALID_ROLES = [
    "researcher", "architect", "backend-developer", "frontend-developer",
    "reviewer", "conflict-resolver",
]

VALID_RUN_STATUSES = ["RUNNING", "COMPLETED", "FAILED", "INTERRUPTED"]
VALID_MESSAGE_TYPES = [
    "IMPLEMENTATION_PROGRESS", "REVIEW_FEEDBACK", "CONFLICT_RESOLUTION",
    "NOTE", "BLOCKER",
]


class UserError(Exception):
    pass


def now_iso():
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def state_path(workflow_dir):
    return os.path.join(workflow_dir, "state.json")


def events_path(workflow_dir):
    return os.path.join(workflow_dir, "events.jsonl")


def messages_path(workflow_dir):
    return os.path.join(workflow_dir, "messages.jsonl")


def runs_dir(workflow_dir):
    return os.path.join(workflow_dir, "runs")


def run_path(workflow_dir, run_id):
    return os.path.join(runs_dir(workflow_dir), f"{run_id}.json")


def load_state(workflow_dir):
    path = state_path(workflow_dir)
    if not os.path.isfile(path):
        raise UserError(f"No workflow state found at {path}. Run 'init' first.")
    with open(path) as f:
        return json.load(f)


def write_state(workflow_dir, data):
    path = state_path(workflow_dir)
    tmp = path + ".tmp"
    with open(tmp, "w") as f:
        json.dump(data, f, indent=2)
        f.write("\n")
    os.replace(tmp, path)


def append_jsonl(path, obj):
    with open(path, "a") as f:
        f.write(json.dumps(obj) + "\n")


def read_jsonl(path):
    if not os.path.isfile(path):
        return []
    out = []
    with open(path) as f:
        for line in f:
            line = line.strip()
            if line:
                out.append(json.loads(line))
    return out


def next_sequential_id(dir_or_file, prefix, count_lines=False):
    if count_lines:
        n = len(read_jsonl(dir_or_file))
    else:
        n = 0
        if os.path.isdir(dir_or_file):
            n = len([f for f in os.listdir(dir_or_file) if f.endswith(".json")])
    return f"{prefix}-{n + 1:03d}"


# --- Commands ---------------------------------------------------------------

def cmd_init(p):
    workflow_dir = p["workflowDir"]
    os.makedirs(runs_dir(workflow_dir), exist_ok=True)
    path = state_path(workflow_dir)
    if os.path.isfile(path):
        return {"created": False, **load_state(workflow_dir)}

    ts = now_iso()
    data = {
        "ticket": {
            "id": p["ticketId"],
            "provider": p.get("ticketProvider") or None,
            "status": p.get("ticketStatus") or "PLANNING",
        },
        "lifecycle": {"status": "PLANNING", "blockedFrom": None, "cycle": 1},
        "openSpec": {"change": p.get("openSpecChange") or None},
        "implementation": {"branch": None, "worktree": None, "pr": None},
        "review": {"latestVerdict": None, "latestFeedback": None, "cycle": 0},
        "activeAgent": None,
        "lastMessage": None,
        "createdAt": ts,
        "updatedAt": ts,
    }
    write_state(workflow_dir, data)
    append_jsonl(events_path(workflow_dir), {
        "at": ts, "type": "LIFECYCLE_CHANGED", "from": None, "to": "PLANNING",
        "actor": "orchestrator", "note": "initialized",
    })
    # Touch messages.jsonl so the directory shape is complete even before
    # any agent has published anything.
    open(messages_path(workflow_dir), "a").close()
    return {"created": True, **data}


def cmd_get(p):
    return load_state(p["workflowDir"])


def cmd_context(p):
    data = load_state(p["workflowDir"])
    role = p.get("role") or None
    if role and role not in VALID_ROLES:
        raise UserError(f"Unknown role '{role}'. Must be one of: {', '.join(VALID_ROLES)}.")
    review = data["review"]
    previous_feedback = review["latestFeedback"] if review["latestVerdict"] == "CHANGES_REQUIRED" else None
    return {
        "workItemId": data["ticket"]["id"],
        "role": role,
        "lifecycleStatus": data["lifecycle"]["status"],
        "ticketStatus": data["ticket"]["status"],
        "openSpecChange": data["openSpec"]["change"],
        "branch": data["implementation"]["branch"],
        "worktree": data["implementation"]["worktree"],
        "prUrl": (data["implementation"]["pr"] or {}).get("url"),
        "reviewCycle": review["cycle"],
        "previousReviewFeedback": previous_feedback,
    }


def cmd_set_lifecycle(p):
    workflow_dir = p["workflowDir"]
    data = load_state(workflow_dir)
    state = p["state"]
    actor = p["actor"]

    if state not in VALID_STATES:
        raise UserError(f"Unknown state '{state}'. Must be one of: {', '.join(VALID_STATES)}.")
    if actor not in VALID_ACTORS:
        raise UserError(f"Unknown actor '{actor}'. Must be one of: {', '.join(VALID_ACTORS)}.")

    current = data["lifecycle"]["status"]
    blocked_from = data["lifecycle"]["blockedFrom"]

    if state == "BLOCKED":
        if current in TERMINAL_STATES:
            raise UserError(f"Cannot block a terminal state ({current}).")
        if actor not in ("orchestrator", "human"):
            raise UserError(f"Transition '{current}' -> 'BLOCKED' by actor '{actor}' is not allowed.")
    elif current == "BLOCKED":
        if actor != "human":
            raise UserError(f"Only 'human' can resume from BLOCKED (got actor '{actor}').")
        if state != blocked_from:
            raise UserError(f"From BLOCKED, the only valid target is the state it was blocked from ('{blocked_from}'), not '{state}'.")
    else:
        allowed_actors = TRANSITIONS.get((current, state))
        if not allowed_actors or actor not in allowed_actors:
            raise UserError(f"Transition '{current}' -> '{state}' by actor '{actor}' is not allowed.")

    ts = now_iso()
    new_blocked_from = blocked_from
    if state == "BLOCKED":
        new_blocked_from = current
    elif current == "BLOCKED":
        new_blocked_from = None

    # Implementation-cycle counter: bump only when re-entering IMPLEMENTING
    # from CHANGES_REQUIRED (a redo). The first READY_FOR_IMPLEMENTATION ->
    # IMPLEMENTING transition just consumes the cycle number set at init.
    if state == "IMPLEMENTING" and current == "CHANGES_REQUIRED":
        data["lifecycle"]["cycle"] = data["lifecycle"]["cycle"] + 1

    data["lifecycle"]["status"] = state
    data["lifecycle"]["blockedFrom"] = new_blocked_from
    if p.get("branch"):
        data["implementation"]["branch"] = p["branch"]
    if p.get("worktree"):
        data["implementation"]["worktree"] = p["worktree"]
    data["updatedAt"] = ts

    write_state(workflow_dir, data)
    append_jsonl(events_path(workflow_dir), {
        "at": ts, "type": "LIFECYCLE_CHANGED", "from": current, "to": state,
        "actor": actor, "note": p.get("note") or None,
    })
    return data


def cmd_set_ticket_status(p):
    workflow_dir = p["workflowDir"]
    data = load_state(workflow_dir)
    data["ticket"]["status"] = p["status"]
    data["updatedAt"] = now_iso()
    write_state(workflow_dir, data)
    return data


def cmd_set_pr(p):
    workflow_dir = p["workflowDir"]
    data = load_state(workflow_dir)
    pr = data["implementation"].get("pr") or {}
    if p.get("url"):
        pr["url"] = p["url"]
    if p.get("number") is not None:
        pr["number"] = p["number"]
    if p.get("status"):
        pr["status"] = p["status"]
    data["implementation"]["pr"] = pr
    data["updatedAt"] = now_iso()
    write_state(workflow_dir, data)
    return data


def cmd_start_run(p):
    workflow_dir = p["workflowDir"]
    data = load_state(workflow_dir)
    role = p["role"]
    if role not in VALID_ROLES:
        raise UserError(f"Unknown role '{role}'. Must be one of: {', '.join(VALID_ROLES)}.")

    run_id = next_sequential_id(runs_dir(workflow_dir), "run")
    ts = now_iso()
    run = {
        "id": run_id,
        "ticketId": data["ticket"]["id"],
        "role": role,
        "status": "RUNNING",
        "startedAt": ts,
        "completedAt": None,
        "input": p.get("input"),
        "result": None,
    }
    os.makedirs(runs_dir(workflow_dir), exist_ok=True)
    with open(run_path(workflow_dir, run_id), "w") as f:
        json.dump(run, f, indent=2)
        f.write("\n")

    data["activeAgent"] = {"role": role, "runId": run_id}
    data["updatedAt"] = ts
    write_state(workflow_dir, data)
    return run


def _load_run(workflow_dir, run_id):
    path = run_path(workflow_dir, run_id)
    if not os.path.isfile(path):
        raise UserError(f"No run found with id '{run_id}' in {runs_dir(workflow_dir)}.")
    with open(path) as f:
        return json.load(f)


def _finish_run(p, status):
    workflow_dir = p["workflowDir"]
    run_id = p["runId"]
    run = _load_run(workflow_dir, run_id)
    if run["status"] != "RUNNING":
        raise UserError(f"Run '{run_id}' is already '{run['status']}', not RUNNING.")

    ts = now_iso()
    run["status"] = status
    run["completedAt"] = ts
    if status == "COMPLETED":
        run["result"] = p.get("output")
    else:
        run["result"] = {"reason": p.get("reason")} if p.get("reason") else None

    with open(run_path(workflow_dir, run_id), "w") as f:
        json.dump(run, f, indent=2)
        f.write("\n")

    data = load_state(workflow_dir)
    active = data.get("activeAgent")
    if active and active.get("runId") == run_id:
        data["activeAgent"] = None
        data["updatedAt"] = ts
        write_state(workflow_dir, data)
    return run


def cmd_complete_run(p):
    return _finish_run(p, "COMPLETED")


def cmd_fail_run(p):
    return _finish_run(p, "FAILED")


def cmd_interrupt_run(p):
    return _finish_run(p, "INTERRUPTED")


def cmd_record_message(p):
    workflow_dir = p["workflowDir"]
    data = load_state(workflow_dir)
    msg_type = p["type"]
    if msg_type not in VALID_MESSAGE_TYPES:
        raise UserError(f"Unknown message type '{msg_type}'. Must be one of: {', '.join(VALID_MESSAGE_TYPES)}.")
    role = p["role"]
    if role not in VALID_ROLES and role != "orchestrator":
        raise UserError(f"Unknown role '{role}'.")
    run_id = p.get("runId")
    if run_id:
        _load_run(workflow_dir, run_id)  # validates it exists

    ts = now_iso()
    msg_id = next_sequential_id(messages_path(workflow_dir), "msg", count_lines=True)

    if msg_type == "REVIEW_FEEDBACK":
        cycle = data["review"]["cycle"] + 1
        data["review"]["cycle"] = cycle
        data["review"]["latestVerdict"] = p.get("verdict")
        data["review"]["latestFeedback"] = p.get("message")
    else:
        cycle = p.get("cycle") if p.get("cycle") is not None else data["lifecycle"]["cycle"]

    msg = {
        "id": msg_id,
        "at": ts,
        "actor": {"type": p.get("actorType") or "agent", "role": role, "runId": run_id},
        "type": msg_type,
        "cycle": cycle,
        "message": p["message"],
    }
    if p.get("verdict"):
        msg["verdict"] = p["verdict"]
    if p.get("prUrl"):
        msg["pr"] = {"url": p["prUrl"]}
        pr = data["implementation"].get("pr") or {}
        pr["url"] = p["prUrl"]
        data["implementation"]["pr"] = pr

    published_to = {}
    if p.get("publishedProvider") and p.get("publishedExternalId"):
        published_to["taskManager"] = {
            "provider": p["publishedProvider"],
            "externalId": p["publishedExternalId"],
        }
    if p.get("prReviewExternalId"):
        published_to["pullRequest"] = {"externalId": p["prReviewExternalId"]}
    if published_to:
        msg["publishedTo"] = published_to

    append_jsonl(messages_path(workflow_dir), msg)

    data["lastMessage"] = {"id": msg_id, "at": ts, "actor": role, "type": msg_type, "message": p["message"]}
    data["updatedAt"] = ts
    write_state(workflow_dir, data)
    return msg


def cmd_latest_message(p):
    messages = read_jsonl(messages_path(p["workflowDir"]))
    msg_type = p.get("type")
    role = p.get("role")
    for msg in reversed(messages):
        if msg_type and msg.get("type") != msg_type:
            continue
        if role and msg.get("actor", {}).get("role") != role:
            continue
        return msg
    return None


def cmd_latest_review(p):
    data = load_state(p["workflowDir"])
    return data["review"]


COMMANDS = {
    "init": cmd_init,
    "get": cmd_get,
    "context": cmd_context,
    "set-lifecycle": cmd_set_lifecycle,
    "set-ticket-status": cmd_set_ticket_status,
    "set-pr": cmd_set_pr,
    "start-run": cmd_start_run,
    "complete-run": cmd_complete_run,
    "fail-run": cmd_fail_run,
    "interrupt-run": cmd_interrupt_run,
    "record-message": cmd_record_message,
    "latest-message": cmd_latest_message,
    "latest-review": cmd_latest_review,
}


def main():
    if len(sys.argv) != 2 or sys.argv[1] not in COMMANDS:
        print(f"Usage: {sys.argv[0]} <{'|'.join(COMMANDS.keys())}> (params as JSON on stdin)", file=sys.stderr)
        sys.exit(1)
    command = sys.argv[1]
    try:
        params = json.load(sys.stdin)
    except Exception as e:
        print(f"Invalid JSON params on stdin: {e}", file=sys.stderr)
        sys.exit(1)
    try:
        result = COMMANDS[command](params)
    except UserError as e:
        print(str(e), file=sys.stderr)
        sys.exit(1)
    except Exception as e:
        print(f"Internal error running '{command}': {e}", file=sys.stderr)
        sys.exit(1)
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main()
