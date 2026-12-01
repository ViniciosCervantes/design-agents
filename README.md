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
└── skills/
    ├── product-problem-framing/SKILL.md
    ├── ux-evidence-synthesis/SKILL.md
    └── usability-test-planning/SKILL.md
```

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

## Skills and references

- Each agent may have **at most eight loadable skills**, counting both local and external ones. Reference sources and variants of the same skill do not take extra slots. At the limit, replace an existing skill only if another adds more value to the role.
- The three skills in `skills/` use the `SKILL.md` format and are included in full. Each agent states when to load a local skill and links to the source of each external integration.
- To enable an external integration, load or install the skill and its auxiliary files following the vendor's documentation. Links serve as configuration references. In chats with attachments, include the skill files the task requires. When an integration is unavailable, apply the agent's local procedure and record what remains pending.
- Use [REFERENCES.md](REFERENCES.md) for project taste and context. The Lead reads it at the start and shares only the relevant references with each role.
- Skills by Matt Pocock are labeled with the author's name. Load his version of `prototype` to follow the logic and visual modes described in the agents; if you install it, keep its auxiliary files `LOGIC.md` and `UI.md`. The operational summaries inside each agent work in chats without installation.
