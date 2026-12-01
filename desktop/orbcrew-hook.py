#!/usr/bin/env python3
"""Claude Code hook for Orb Crew.

Reads the hook event JSON on stdin and writes the matching mascot state to
~/Library/Application Support/OrbCrew/status/<agent-name>. The Orb Crew app
maps agent names (the ~/.claude/agents file names, ids and crew.json aliases)
to mascots.

A mascot reacts when its agent is
  - launched as a subagent (Agent/Task tool, subagent_type = its name),
  - the session's own agent (claude --agent <name>), or
  - called by name in a prompt: "@maestro ..." anywhere, or "Maestro, ..." at the start.

  prompt that calls the agent    -> pensando
  subagent launched / started    -> pensando
  each tool call while it works  -> trabalhando
  asks you a question / notifies -> esperando
  subagent returns / turn ends   -> concluido   (the app goes back to acordado after a few seconds)

It never blocks Claude Code: any error is swallowed and it always exits 0.
"""
import glob
import json
import os
import re
import sys

BASE = os.path.expanduser("~/Library/Application Support/OrbCrew")
STATUS = os.path.join(BASE, "status")
SESSIONS = os.path.join(BASE, "sessions")
AGENT_TOOLS = {"Task", "Agent"}
ASK_TOOLS = {"AskUserQuestion"}


def clean(name):
    return re.sub(r"[^A-Za-z0-9._:-]", "-", str(name or "")).strip("-.").lower()


def write(name, state):
    name = clean(name)
    if not name:
        return
    os.makedirs(STATUS, exist_ok=True)
    with open(os.path.join(STATUS, name), "w") as f:
        f.write(state)


def known_agents():
    """Names a prompt can call: ~/.claude/agents/*.md plus crew.json ids, names and aliases."""
    names = {os.path.splitext(os.path.basename(p))[0].lower() for p in glob.glob(os.path.expanduser("~/.claude/agents/*.md"))}
    try:
        with open(os.path.join(BASE, "crew.json")) as f:
            for key, entry in json.load(f).items():
                names.add(key.lower())
                if entry.get("name"):
                    names.add(clean(entry["name"]))
                names.update(a.lower() for a in entry.get("aliases") or [])
    except Exception:
        pass
    return {n for n in names if n}


def mentioned(prompt):
    """Agents called in the prompt: '@name' anywhere, or the name opening the message ("Maestro, ...")."""
    text = (prompt or "").lower()
    found = []
    for n in known_agents():
        e = re.escape(n)
        if re.search(r"@" + e + r"\b", text) or re.match(r"\s*" + e + r"\b", text):
            found.append(n)
    return found


def session_file(data):
    sid = clean(data.get("session_id"))
    return os.path.join(SESSIONS, sid) if sid else None


def load_active(data):
    path = session_file(data)
    try:
        with open(path) as f:
            return json.load(f)
    except Exception:
        return []


def save_active(data, names):
    path = session_file(data)
    if not path:
        return
    os.makedirs(SESSIONS, exist_ok=True)
    if names:
        with open(path, "w") as f:
            json.dump(sorted(set(names)), f)
    elif os.path.exists(path):
        os.remove(path)


def main():
    data = json.load(sys.stdin)
    event = data.get("hook_event_name", "")
    tool = data.get("tool_name", "")
    tool_input = data.get("tool_input") or {}
    agent = data.get("agent_type") or data.get("subagent_type")   # set inside a subagent or with --agent
    active = load_active(data)
    # who is "doing" this event: the subagent it runs in, else the agents called in this session
    doers = [agent] if agent else active

    if event == "UserPromptSubmit":
        called = mentioned(data.get("prompt"))
        if agent:
            called.append(agent)
        save_active(data, called)
        for n in called:
            write(n, "pensando")

    elif event == "SubagentStart" and agent:
        write(agent, "pensando")

    elif event == "PreToolUse":
        if tool in AGENT_TOOLS:
            write(tool_input.get("subagent_type"), "pensando")
            for n in doers:              # the agent that delegated keeps working
                write(n, "trabalhando")
        elif tool in ASK_TOOLS:
            for n in doers:
                write(n, "esperando")
        else:
            for n in doers:
                write(n, "trabalhando")

    elif event == "PostToolUse":
        if tool in AGENT_TOOLS and not tool_input.get("run_in_background"):
            write(tool_input.get("subagent_type"), "concluido")
        elif tool in ASK_TOOLS:
            for n in doers:
                write(n, "trabalhando")

    elif event == "SubagentStop" and agent:
        write(agent, "concluido")

    elif event == "Notification":
        if doers:
            for n in doers:
                write(n, "esperando")
        else:
            write("_all", "esperando")   # the app only applies this to mascots that are busy

    elif event == "Stop":
        for n in doers:
            write(n, "concluido")
        save_active(data, [])


if __name__ == "__main__":
    try:
        main()
    except Exception:
        pass
    sys.exit(0)
