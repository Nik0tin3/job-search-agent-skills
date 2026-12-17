# Claude Code Instructions

@AGENTS.md

## Skills

Skills live in `.agents/skills/` (run `sh ./setup.sh --claude` on Linux/macOS or `.\setup.ps1 -Claude` on Windows to link `.claude/skills` for slash commands):

- `.agents/skills/reply-monitor/SKILL.md`: checks 3 Gmail channels (`in:anywhere`, including Spam) for replies, updates status, and lists stale applications
- `.agents/skills/job-triage/SKILL.md`: evaluates and scores new postings, verifies external links, extracts benefits, and writes Markdown notes
- `.agents/skills/tailor-cv/SKILL.md`: builds 1-page ATS PDF resumes, optional cover letters, and `.rtf -> .pdf` conversions
- `.agents/skills/interview-prep/SKILL.md`: adds company research, missing-benefits questions, interview Q&As, outreach draft, and safe form pre-fill

## Daily Run Order

1. Run `.agents/scripts/pre-collect.sh` (or `pre-collect.ps1` on Windows; add `--imap` or `--from-stdin-json` when not using the `gmail` CLI).
2. On `FAST_EXIT=true`, skip reading `AGENTS.md`, `CLAUDE.md`, `Master-Profile.md`, `SKILL.md`, and `Applications/`; mark pending noise IDs via `--mark-processed` and finish.
3. On `FAST_EXIT=false`, read only what the digest requires (`reply-monitor` if `NEW_REPLIES > 0`; `Master-Profile.md` and `job-triage` if `CANDIDATE_OFFERS > 0`). Do not re-fetch emails already cleaned in the digest.
4. Persist seen message IDs via `--mark-processed` only after updates finish cleanly.

## Notes

- Obsidian is optional; all notes are standard Markdown with YAML frontmatter.
- See [docs/setup-integrations.md](docs/setup-integrations.md) for IMAP, MCP servers, `systemd`/`cron`, and optional alerts.
