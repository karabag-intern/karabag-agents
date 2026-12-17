# KARABAG agents

The marketplace `karabag-agents` with Atlas, Finn, Vinci and Enzo for Claude (Chat, Cowork, Claude Code) and Codex.

- **Claude:** claude.ai → Customize → Plugins → Add marketplace → `karabag-intern/karabag-agents`, then install the agents.
- **Codex:** in the Codex app, add the marketplace `karabag-intern/karabag-agents`, then install the agents.

The plugins hold what runs on the computer: scripts, hooks, design frames, media, the company rules, templates and
examples with placeholder data. They hold no agent instructions (skills and their references) and no confidential
company data (letterheads, bank, register and tax details): every command fetches its instructions from Karabag
Flows, which serves them only to a signed-in person with the grant for that agent. Without it, a command does nothing.

This repository is generated from the agents' sources; changes come only from the owner. Bundled third-party
works keep their licenses: THIRD_PARTY_NOTICES.md.
