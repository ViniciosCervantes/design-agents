#!/usr/bin/env python3
"""Claude Code hook for Orb Crew.

Reads the hook event JSON on stdin and writes the matching mascot state to
~/Library/Application Support/OrbCrew/status/<agent-name>. The Orb Crew app
maps agent names to mascots through the `aliases` in crew.json.

  Agent/Task tool starts      -> <subagent_type>: pensando
  Tool call inside a subagent -> <agent_type>:    trabalhando
  Agent/Task tool returns     -> <subagent_type>: concluido
  SubagentStop                -> <agent_type>:    concluido
  Notification (needs you)    -> _all:            esperando

It never blocks Claude Code: any error is swallowed and it always exits 0.
"""
import json
import os
import re
import sys

STATUS = os.path.expanduser("~/Library/Application Support/OrbCrew/status")
AGENT_TOOLS = {"Task", "Agent"}


def write(name, state):
    name = re.sub(r"[^A-Za-z0-9._:-]", "-", str(name or "")).strip("-.")
    if not name:
        return
    os.makedirs(STATUS, exist_ok=True)
    with open(os.path.join(STATUS, name), "w") as f:
        f.write(state)


def main():
    data = json.load(sys.stdin)
    event = data.get("hook_event_name", "")
    tool = data.get("tool_name", "")
    tool_input = data.get("tool_input") or {}
    in_subagent = data.get("agent_type") or data.get("subagent_type")

    if event == "PreToolUse" and tool in AGENT_TOOLS:
        write(tool_input.get("subagent_type"), "pensando")
    elif event == "PreToolUse" and in_subagent:
        write(in_subagent, "trabalhando")
    elif event == "PostToolUse" and tool in AGENT_TOOLS:
        write(tool_input.get("subagent_type"), "concluido")
    elif event == "SubagentStop" and in_subagent:
        write(in_subagent, "concluido")
    elif event == "Notification":
        write("_all", "esperando")


if __name__ == "__main__":
    try:
        main()
    except Exception:
        pass
    sys.exit(0)
