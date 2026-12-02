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


def write(name, state, text=""):
    """Line 1: the state. Line 2 (optional): what the agent is doing, shown in the mascot's speech bubble."""
    name = clean(name)
    if not name:
        return
    os.makedirs(STATUS, exist_ok=True)
    text = " ".join(str(text or "").split())
    if len(text) > 90:
        text = text[:89].rstrip() + "…"
    with open(os.path.join(STATUS, name), "w") as f:
        f.write(state + ("\n" + text if text else ""))


def base(path):
    return os.path.basename(str(path or "").rstrip("/")) or "arquivo"


# MCP tool suffix -> bubble text (Jira, Confluence, Figma)
MCP_TEXT = {
    "getJiraIssue": lambda i: "Lendo {} no Jira".format(i.get("issueIdOrKey") or "a tarefa"),
    "searchJiraIssuesUsingJql": lambda i: "Buscando tarefas no Jira",
    "listJiraIssueComments": lambda i: "Lendo comentários no Jira",
    "getConfluenceContent": lambda i: "Lendo página no Confluence",
    "searchConfluence": lambda i: "Buscando no Confluence",
    "create_session": lambda i: "Abrindo o arquivo no Figma",
    "get_metadata": lambda i: "Lendo a estrutura do Figma",
    "get_screenshot": lambda i: "Olhando a tela no Figma",
    "get_design_context": lambda i: "Lendo o design no Figma",
    "get_variable_defs": lambda i: "Lendo os tokens do Figma",
    "search_design_system": lambda i: "Buscando componentes no Figma",
    "get_libraries": lambda i: "Vendo as bibliotecas do Figma",
    "use_figma": lambda i: i.get("description") or "Desenhando no Figma",
    "generate_figma_design": lambda i: "Gerando tela no Figma",
    "generate_diagram": lambda i: "Montando diagrama no FigJam",
}


def activity(tool, i):
    """A short Portuguese sentence for the bubble, from the tool being called."""
    i = i if isinstance(i, dict) else {}
    if tool == "Read":
        return "Lendo " + base(i.get("file_path"))
    if tool in ("Write", "Edit", "MultiEdit", "NotebookEdit"):
        return "Escrevendo " + base(i.get("file_path") or i.get("notebook_path"))
    if tool == "Bash":
        return i.get("description") or "Rodando um comando"
    if tool in ("Grep", "Glob"):
        return "Procurando nos arquivos"
    if tool == "WebSearch":
        return "Pesquisando: " + str(i.get("query") or "na web")
    if tool == "WebFetch":
        return "Lendo uma página da web"
    if tool == "Skill":
        return "Usando a skill " + str(i.get("skill") or "")
    if tool == "ToolSearch":
        return "Preparando ferramentas"
    if tool in AGENT_TOOLS:
        return "Chamando " + str(i.get("subagent_type") or "um agente")
    if tool in ASK_TOOLS:
        return "Tenho uma pergunta para você"
    if tool.startswith("mcp__"):
        suffix = tool.split("__")[-1]
        if suffix in MCP_TEXT:
            return MCP_TEXT[suffix](i)
        return "Usando " + suffix.replace("_", " ")
    return "Trabalhando"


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
            write(n, "pensando", "Lendo seu pedido…")

    elif event == "SubagentStart" and agent:
        write(agent, "pensando", "Começando…")

    elif event == "PreToolUse":
        text = activity(tool, tool_input)
        if tool in AGENT_TOOLS:
            write(tool_input.get("subagent_type"), "pensando", "Recebi: " + str(tool_input.get("description") or "uma tarefa"))
            for n in doers:              # the agent that delegated keeps working
                write(n, "trabalhando", text)
        elif tool in ASK_TOOLS:
            for n in doers:
                write(n, "esperando", text)
        else:
            for n in doers:
                write(n, "trabalhando", text)

    elif event == "PostToolUse":
        if tool in AGENT_TOOLS and not tool_input.get("run_in_background"):
            write(tool_input.get("subagent_type"), "concluido", "Pronto, entreguei")
        elif tool in ASK_TOOLS:
            for n in doers:
                write(n, "trabalhando", "Recebi sua resposta")

    elif event == "SubagentStop" and agent:
        write(agent, "concluido", "Pronto, entreguei")

    elif event == "Notification":
        if doers:
            for n in doers:
                write(n, "esperando", "Esperando você")
        else:
            write("_all", "esperando")   # the app only applies this to mascots that are busy

    elif event == "Stop":
        for n in doers:
            write(n, "concluido", "Pronto")
        save_active(data, [])


if __name__ == "__main__":
    try:
        main()
    except Exception:
        pass
    sys.exit(0)
