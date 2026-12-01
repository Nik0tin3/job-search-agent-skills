# Claude Code Workspace Instructions

@AGENTS.md

## Agent Skills Location

This repository stores its reusable skills under `.agents/skills/` using the open `SKILL.md` convention:

- `.agents/skills/job-triage/SKILL.md` — job alert triage, anti-scam filtering, 0–100 scoring, and Markdown note creation
- `.agents/skills/tailor-cv/SKILL.md` — 1-page ATS-friendly PDF CV generation (`scripts/html-to-pdf.ps1`)
- `.agents/skills/interview-prep/SKILL.md` — company research, 6 honest interview Q&As, outreach draft, and pre-screening answers

## Claude Code Notes

- **Obsidian is optional:** all notes in `Applications/`, `Companies/`, and `Skills-Radar/` are plain Markdown files with YAML frontmatter and work in any editor.
- **`tailor-cv` PDF export (cross-platform):** works out of the box on **Windows** (`scripts/html-to-pdf.ps1`) and **macOS / Linux** (`scripts/html-to-pdf.sh`) using headless Chrome/Chromium/Edge + Poppler or Python `pypdf`/`pymupdf`.
- **Gmail & Google Sheets integrations:** `job-triage` and `interview-prep` reference Antigravity's `gmail` and `gsheets` CLIs by default. In Claude Code, see [docs/setup-integrations.md](docs/setup-integrations.md) (Section 4) to either:
  1. Connect equivalent **Gmail MCP** / **Google Sheets MCP** servers (keeping read-only + draft-only safety rules intact), or
  2. Set `sheets_enabled: false` in `config.md` and pass job posting text/URLs directly in chat for local-only Markdown triage.
- **Optional skill discovery:** if you want slash-command discovery in Claude Code, mirror or symlink `.agents/skills/` into `.claude/skills/`.
