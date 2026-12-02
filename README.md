# Product Design Agent Team

Five role-based agents for planning, designing, building, and reviewing digital products. Each agent file defines a role, its core competencies, the inputs it needs, the workflow it follows, the deliverable it must produce, and the skills it may load.

Every agent's core instructions are self-contained. External skills listed under **Loadable skills** are optional: use them when available, otherwise follow the agent's local procedure.

## Repository layout

```
.
├── README.md                    # This file: team overview, handoffs, shared contract
├── REFERENCES.md                # Visual/interaction reference library (taste curation)
├── agents/
│   ├── 01-product-design-lead.md
│   ├── 02-ux-research-interaction.md
│   ├── 03-ui-design-systems.md
│   ├── 04-design-engineer.md
│   └── 05-design-reviewer.md
├── skills/
│   ├── product-problem-framing/SKILL.md
│   ├── ux-evidence-synthesis/SKILL.md
│   └── usability-test-planning/SKILL.md
├── mascots/index.html           # Orb Crew: character lineup, builder, and badges (web)
└── desktop/                     # Orb Crew: floating desktop mascots (macOS app)
```

## Mascots (Orb Crew)

Each agent has a mascot: a geometric shape with a glossy visor and expressive eyes. **[Open Orb Crew →](https://vinicioscervantes.github.io/design-agents/mascots/)**

| Agent | Mascot | Shape · eyes |
|---|---|---|
| Product Design Lead | **Maestro** | White drop · happy |
| UX Research & Interaction | **Rota** | Cyan cloud · curious |
| UI & Design Systems | **Forma** | Orange circle · curious |
| Design Engineer | **Forja** | Blue diamond · focused |
| Design Reviewer | **Lupa** | Green triangle · alert |

- **Web — [live page](https://vinicioscervantes.github.io/design-agents/mascots/) · source [`mascots/index.html`](mascots/index.html):** an agent workspace. The left sidebar lists the team and your own agents (search, filters, **+** to create). The center editor sets color, shape, eyes, visor, name, "what should this agent help with?" and model, with **Salvar/Criar agente**; team agents link to their file on GitHub, and your agents export a ready-to-use `.md` for `~/.claude/agents/`. Suggestions along the bottom start new agents, and a dock on the right edge jumps between agents. *Elenco* and *Crachás* (left rail) show the lineup and badges; the rail's monitor icon copies the crew config for the desktop app.
- **Desktop — [`desktop/`](desktop/):** a native macOS app that keeps the mascots floating above all windows. Drag to move, click to poke, right-click for options; the menu bar icon toggles each mascot. Eyes follow the cursor.

  ```bash
  ./desktop/build.sh && open desktop/build/OrbCrew.app
  ```

  Requires Xcode command-line tools (macOS 13+). To apply your own crew, paste the JSON from *Ateliê* into **Edit configuration…** (menu bar) and choose **Reload**. The user copy lives at `~/Library/Application Support/OrbCrew/crew.json`; `desktop/crew.json` holds the defaults.

  **Menu bar options:** size (miniature, extra small, small, medium, large, huge; names show in a native label on hover or click, so they stay readable at every size), layout (bottom row right/left, top row, right/left column, corner arc, corner group, **side dock** — a pill on the right edge with a **+** that opens the web workspace — or free; dragging switches to free), auto-sleep delay, wake/sleep all, and a state demo.

  **In the macOS Dock:** the app has its own Dock icon. Click it, or press ⌥⌘O anywhere, to show or hide the crew; right-click it for quick actions and **Open at login**.

  **Side dock:** drag the dock by its tab to any display. Dropped near the left or right edge it glues to it (optionally the top and bottom edges too, where it turns horizontal); dropped anywhere else it floats. Drag a mascot within the dock to change the order; drop it outside to switch to free placement. The **Dock** menu (menu bar, the Dock icon, or right-click the dock's tab) sets:
  - position: right, left, top, bottom, or floating;
  - what happens when dropped near an edge: glue where dropped, glue and center, glue at the start or end, or never glue;
  - which edges glue (left/right only, or all four) and the floating orientation;
  - style: tab glued to the edge, dark pill, translucent glass, or minimal (mascots only).

  Mascots stay fully active in the dock (eyes, states, clicks).

  **Mascot = agent.** The app keeps one Claude Code agent file per mascot in `~/.claude/agents/`, named after the mascot: *Maestro* becomes `maestro.md` with `name: maestro`, and the file tells the agent "your name is Maestro". Rename a mascot and the app rewrites its file and removes the old one, so the agent answers to the new name in the next session, and the mascot reacts when that agent runs. Team agents are generated from `~/design-agents/agents/` (or the copy bundled in the app); your own agents are generated from the editor. Generated files end with `<!-- orb-crew:<id> -->`; files without that marker are never touched.

  **Create or edit:** the **+** in the side dock (or **New mascot and agent…** in the menu bar, ⌘N) opens a native editor: look, name, what the agent should help with, role, and model. It shows the agent's Claude Code name live and blocks duplicate names. Right-click a mascot → **Edit mascot and agent…** to change or rename it; your own agents can be deleted there.

  **States** show what each agent is doing:

  | State | Looks like | Set by |
  |---|---|---|
  | `dormindo` | Closed eyes, dimmed, floating "z z Z" | Launch, or no activity for the auto-sleep delay |
  | `acordado` | Normal; eyes follow the cursor | Clicking a sleeping mascot, or after `concluido` |
  | `pensando` | Eyes up, swaying, thought bubble "…" | The agent was invoked |
  | `trabalhando` | Focused eyes, quick bob, orbiting sparks | The agent is running tools |
  | `esperando` | Curious eyes, "?" bubble | Claude Code needs your input |
  | `concluido` | Happy eyes, hop, sparkle burst, "✓" | The agent finished (returns to `acordado` after 6 s) |

  Anything can set a state by writing one word to `~/Library/Application Support/OrbCrew/status/<agent>`, where `<agent>` is an id (`lead`, `ux`, `ui`, `eng`, `rev`), an alias from `crew.json` (for example `product-design-lead`), or `_all`. From the terminal:

  ```bash
  ./desktop/orbcrew lead pensando
  ```

  The app writes every mascot's current state to `~/Library/Application Support/OrbCrew/current.json`.

  **Claude Code integration:** the app installs `orbcrew-hook.py` into `~/Library/Application Support/OrbCrew/`. Add it to `~/.claude/settings.json` so mascots react when their agents are used:

  ```json
  {
    "hooks": {
      "UserPromptSubmit": [{ "hooks": [{ "type": "command", "command": "python3 \"$HOME/Library/Application Support/OrbCrew/orbcrew-hook.py\"" }] }],
      "PreToolUse":      [{ "matcher": "*", "hooks": [{ "type": "command", "command": "python3 \"$HOME/Library/Application Support/OrbCrew/orbcrew-hook.py\"" }] }],
      "PostToolUse":     [{ "matcher": "*", "hooks": [{ "type": "command", "command": "python3 \"$HOME/Library/Application Support/OrbCrew/orbcrew-hook.py\"" }] }],
      "SubagentStart":   [{ "hooks": [{ "type": "command", "command": "python3 \"$HOME/Library/Application Support/OrbCrew/orbcrew-hook.py\"" }] }],
      "SubagentStop":    [{ "hooks": [{ "type": "command", "command": "python3 \"$HOME/Library/Application Support/OrbCrew/orbcrew-hook.py\"" }] }],
      "Notification":    [{ "hooks": [{ "type": "command", "command": "python3 \"$HOME/Library/Application Support/OrbCrew/orbcrew-hook.py\"" }] }],
      "Stop":            [{ "hooks": [{ "type": "command", "command": "python3 \"$HOME/Library/Application Support/OrbCrew/orbcrew-hook.py\"" }] }]
    }
  }
  ```

  A mascot reacts when its agent runs as a subagent, is the session's agent (`claude --agent maestro`), or is called in a prompt: `@lupa` anywhere, or the name opening the message ("Maestro, …"). Calling it sets `pensando`; each tool call while it works sets `trabalhando`; a question to you or a notification sets `esperando`; the subagent returning or the turn ending sets `concluido`. The hook never blocks Claude Code and always exits 0.

  `desktop/mascot.html` duplicates the renderer from `mascots/index.html`; update both when changing shapes or eyes.

## The team

| # | Agent | Owns | Hands off to |
|---|---|---|---|
| 1 | **Product Design Lead** | Problem framing, scope, success criteria, coordination | UX, UI |
| 2 | **UX Research & Interaction Designer** | Research, flows, information architecture, states, copy, usability tests | UI, Engineering |
| 3 | **UI & Design Systems Designer** | Visual direction, layout, components, responsive rules, visual accessibility | Engineering |
| 4 | **Design Engineer** | Implementation, behavior, motion, accessibility, browser verification | Reviewer |
| 5 | **Design Reviewer** | Independent usability, accessibility, and visual review; re-verification | Lead |

## How to use

- **In a chat:** attach the files, or paste the instructions for the chosen role. To use the full team, include all five agent files and start by asking the Lead to coordinate. In a single chat, the model plays each role in sequence.
- **In an environment with subagents (e.g. Claude Code):** register one agent per file and let the Lead delegate. Place each file's Markdown in that role's system instructions and grant only the tools the role needs. For Claude Code, copy `agents/*.md` to `.claude/agents/` (project) or `~/.claude/agents/` (user), and `skills/*` to `.claude/skills/` or `~/.claude/skills/`.
- **Via an API:** load the agent Markdown as the system prompt and pass the brief and prior-stage outputs as separate inputs. The caller decides stage order and persists deliverables.

A Git repository only stores and versions these files; it does not run the agents.

### Starter prompt (fictional test case)

> Act as the Product Design Lead and use the roles defined in the attached files. We have a benefits app and want to investigate the hypothesis that users abandon redemption because the rules appear too late. We have no data yet. Propose the investigation and an initial mobile flow, including error and expired-offer states. Build a prototype only if the environment allows it. Then evaluate the result as the Reviewer and state what was verified and what still needs validation.

## Workflow and handoffs

1. **Lead → UX and UI:** task, audience, constraints, available evidence, success criteria.
2. **UX → UI and Engineering:** flow, content, states, open questions. UI and Engineering may join while the flow is being developed.
3. **UI → Engineering:** visual reference, components, states, responsive rules.
4. **Engineering → Reviewer:** version, link or file, access instructions, reproducible scenarios.
5. **Reviewer → Lead:** issues, evidence, impact, and what was not verified. The Lead routes fixes to the owner and requests re-verification of affected areas.

For small changes, the Lead may skip stages and use only the relevant roles. When possible, give the Reviewer a separate session and have it walk through the task **before** reading the team's decisions. When tools or product access are missing, deliver what can be verified and record the limitations.

## Shared contract (applies to every agent)

- Every handoff records **decisions, evidence, open items, and acceptance criteria**.
- Distinguish **observations** from **hypotheses**.
- Fictional data may be used to demonstrate flows; never present it as real.
- Separate tests **actually run** from verifications **proposed**.
- Respect previously approved decisions and preserve existing product conventions unless the request requires a change.

## Figma across the team

Figma is the team's shared workspace. Every agent has a **Figma touchpoint** section stating what it reads, what it writes, and its fallback when the Figma MCP is unavailable.

| Agent | Reads | Writes |
|---|---|---|
| Lead | Existing screens (`get_screenshot`, `get_metadata`) | Brief as a Figma spec, FigJam plan board, scope diagrams |
| UX | Screens, FigJam boards, screen recordings | User flows, journey maps, state machines, synthesis boards in FigJam |
| UI | Design system: libraries, components, variables | Screens, components, tokens, motion specs in Figma |
| Engineer | Design context, variables, motion | Code Connect mappings; built pages pushed back to Figma for comparison |
| Reviewer | Approved frames, variables, comments | Annotated findings on a *Review* page |

Rules:

- Load `figma:figma-use` before any `use_figma` call, `figma:figma-design-to-code` before `get_design_context`, `figma:figma-generate-diagram` before `generate_diagram`, and `figma:figma-create-new-file` before `create_new_file`.
- The Lead records the Figma file key in the brief; every handoff passes file key + node IDs, not just screenshots.
- Figma skills come from the [Figma plugin](https://github.com/figma/mcp-server-guide) (Figma MCP server + skills).

## Skills and references

- Each agent may have **at most eight loadable skills**, counting both local and external ones. Reference sources and variants of the same skill do not take extra slots. **Figma skills are a required integration family and do not count toward the eight** — they live in each agent's *Figma touchpoint* section. At the limit, replace an existing skill only if another adds more value to the role.
- The three skills in `skills/` use the `SKILL.md` format and are included in full. Each agent states when to load a local skill and links to the source of each external integration.
- To enable an external integration, load or install the skill and its auxiliary files following the vendor's documentation. Links serve as configuration references. In chats with attachments, include the skill files the task requires. When an integration is unavailable, apply the agent's local procedure and record what remains pending.
- Use [REFERENCES.md](REFERENCES.md) for project taste and context. The Lead reads it at the start and shares only the relevant references with each role.
- Skills by Matt Pocock are labeled with the author's name. The UX agent uses his `prototype` in **logic** mode; if you install it, keep its auxiliary files `LOGIC.md` and `UI.md`. The UI agent uses Emil Kowalski's `prototype` (visual variants behind a picker). The operational summaries inside each agent work in chats without installation.

### Skill sources

| Source | Skills used | Used by |
|---|---|---|
| Local (`skills/`) | `product-problem-framing`, `ux-evidence-synthesis`, `usability-test-planning` | Lead, UX |
| [Figma plugin](https://github.com/figma/mcp-server-guide) | `figma-use`, `figma-spec`, `figma-use-figjam`, `figma-generate-diagram`, `generate-project-plan`, `video-interaction-mapper`, `figma-generate-design`, `figma-generate-library`, `figma-use-motion`, `figma-design-to-code`, `figma-implement-motion`, `figma-code-connect`, `figma-code-workflows`, `figma-create-new-file` | All |
| [cuellarfr/design-skills](https://github.com/cuellarfr/design-skills) | `ux-strategy`, `design-ops`, `ux-research`, `journey-mapping`, `interaction-design`, `ux-writing`, `design-systems`, `design-critique`, `accessibility-audit` | Lead, UX, UI, Reviewer |
| [Anthropic design plugin](https://github.com/anthropics/knowledge-work-plugins) | `research-synthesis`, `user-research`, `ux-copy`, `design-system`, `design-critique`, `accessibility-review` (variants) | UX, UI, Reviewer |
| [anthropics/skills](https://github.com/anthropics/skills) | `frontend-design` | UI |
| [emilkowalski/skills](https://github.com/emilkowalski/skills) | `learn-taste`, `apple-design`, `prototype`, `animate`, `animation-performance`, `emil-design-eng`, `break-ui`, `review-animations` | Lead, UI, Engineer, Reviewer |
| [jakubkrehel/skills](https://github.com/jakubkrehel/skills) | `better-typography`, `better-accessibility` | UI, Engineer, Reviewer |
| [pbakaus/impeccable](https://github.com/pbakaus/impeccable) | `typeset`, `layout`, `polish`, `critique`, `audit` | UI, Reviewer |
| [Leonxlnx/taste-skill](https://github.com/Leonxlnx/taste-skill) | `design-taste-frontend` | UI |
| [Shift Nudge](https://shiftnudge.com/skill) | `nudge` | UI |
| [shadcn-ui/ui](https://github.com/shadcn-ui/ui) | `shadcn` | Engineer |
| [vercel-labs/agent-skills](https://github.com/vercel-labs/agent-skills) | `vercel-react-best-practices`, `vercel-composition-patterns`, `web-design-guidelines` | Engineer, Reviewer |
| [microsoft/playwright-cli](https://github.com/microsoft/playwright-cli) | `playwright-cli` | Engineer, Reviewer |
| [mattpocock/skills](https://github.com/mattpocock/skills) | `grilling`, `prototype`, `diagnosing-bugs`, `tdd`, `code-review` | Lead, UX, Engineer, Reviewer |
| [BMad Method](https://docs.bmad-method.org/) | `bmad-agent-pm`, Sally | Lead, UX |
