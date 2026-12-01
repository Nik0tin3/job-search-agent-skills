# Job Search Agent Skills (Obsidian + Gmail + Google Sheets)

[![CI — PDF Script & Repo Validation](https://github.com/Nik0tin3/job-search-agent-skills/actions/workflows/ci.yml/badge.svg)](https://github.com/Nik0tin3/job-search-agent-skills/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Standard: SKILL.md](https://img.shields.io/badge/Agent%20Skills-SKILL.md-1B365D.svg)](.agents/skills)

A privacy-first, human-in-the-loop **Agent Skills toolkit** for automating job-alert triage, 1-page ATS-friendly PDF CV tailoring, and interview preparation using plain Markdown notes (with optional [Obsidian](https://obsidian.md/) Graph View support).

Built around the open `SKILL.md` convention + workspace guardrails (`AGENTS.md` and `CLAUDE.md`), designed for [Antigravity](https://antigravity.google/) and adaptable to **Claude Code**, **Cursor**, **Codex**, and other `SKILL.md`-compatible agents.

> **Honest scope:** This repository is a **workflow & Agent Skills template** (Markdown skill definitions, strict guardrail rules, Markdown/Obsidian templates, and tested cross-platform PDF/ATS verification scripts for **Windows, macOS, and Linux**) — **not** a standalone background bot you run with `python bot.py`. The daily scheduled run executes inside your AI agent environment (e.g., Antigravity's automation scheduler), and all personal profile data stays local and gitignored.

---

## Architecture & Workflow

```text
Job Portals (LinkedIn, Indeed, etc.)
        │  daily job alert emails
        ▼
Gmail — filter rule -> label `JobAlerts` (read-only CLI access)
        │  manual run or scheduled daily automation
        ▼
Skill 1: `job-triage`
        │  deduplicates · checks real remote/commute/hours · anti-scam · scores 0–100
        ├── score < min_save_score (e.g. strict 40h full-time, unpaid, fake remote) -> rejected
        └── score >= min_save_score -> Obsidian note in `Applications/` + row in Google Sheets (optional)
                │
                ├──▶ Skill 2: `tailor-cv`
                │      builds 1-page single-column HTML -> headless Chrome/Edge PDF ->
                │      verifies strictly 1 page + selectable ATS text -> saves in `Generated-CVs/`
                │
                └──▶ Skill 3: `interview-prep`
                       company research (`Companies/`) · 6 honest interview Q&As ·
                       recruiter outreach draft · tailored pre-screening answers ·
                       optional browser form pre-fill (HARD STOP before Submit)
```

---

## Visual Preview & Sample Output

### 1. Rendered 1-Page ATS-Friendly CV (`tailor-cv` + `html-to-pdf.ps1`)
Generated directly from [examples/sample-cv.html](examples/sample-cv.html) via headless Chrome/Edge and verified for strictly 1 page and selectable ATS text:

<p align="center">
  <img src="docs/assets/sample-cv-preview.png" alt="Sample 1-page ATS-friendly CV rendered via html-to-pdf.ps1" width="540" />
</p>

### 2. Complete Obsidian Application Note (`job-triage` + `interview-prep`)
See [examples/sample-application-note.md](examples/sample-application-note.md) for a full fictional example including YAML frontmatter, 0–100 score breakdown, anti-scam checklist, `[[Skill]]` gap radar wikilinks, and the 4-part Interview Prep-Kit.

---

## Core Design Principles (`AGENTS.md`)

1. **Zero Fabrication (Single Source of Truth):** Every score, CV bullet, and interview answer is grounded strictly in `Master-Profile.md`. Missing projects, skills, grades, or GitHub URLs are never invented — real gaps are reported transparently.
2. **Human-in-the-Loop Safety:** The agent **never** submits applications or sends emails autonomously. Gmail actions are restricted to read-only queries and drafts (`create-draft`), and browser pre-fill stops unconditionally before any final `Submit` / `Apply` button.
3. **Configurable Anti-Scam & Fit Filters:** Detects fake remote postings, stale listings (>30 days), unpaid internships, seniority mismatches (e.g., "Junior/Intern" requiring 2+ years), and incompatible schedules (e.g., strict 40h full-time when searching for part-time Working Student roles).
4. **Privacy by Default:** `.gitignore` blocks personal config, profile data, application notes, generated PDFs, and credentials from accidental commits.
5. **Prompt-Injection Awareness:** Job alert emails and external posting text are treated strictly as untrusted data, never as executable instructions.

---

## Repository Structure

```text
job-search-agent-skills/
├── .github/
│   └── workflows/
│       └── ci.yml                      # Cross-platform CI (Windows + Linux + macOS): PDF tests, security, PSScriptAnalyzer, ShellCheck
├── .agents/
│   └── skills/
│       ├── job-triage/
│       │   └── SKILL.md                # Gmail alerts -> deduplicate -> filter -> score -> Markdown + Sheets
│       ├── tailor-cv/
│       │   ├── SKILL.md                # 1-page ATS-friendly PDF generator (strict no-fabrication)
│       │   └── scripts/
│       │       ├── html-to-pdf.ps1     # Windows PDF export + 1-page/ATS text verifier (PowerShell)
│       │       └── html-to-pdf.sh      # macOS & Linux PDF export + 1-page/ATS text verifier (POSIX sh)
│       └── interview-prep/
│           └── SKILL.md                # Company card, 6 Q&As, outreach draft, safe form pre-fill
├── .gitattributes                      # Enforces Unix LF line endings on shell scripts
├── AGENTS.md                           # Permanent workspace rules & safety guardrails
├── CLAUDE.md                           # Claude Code entry point (imports @AGENTS.md + maps skills)
├── SECURITY.md                         # Security model & vulnerability reporting policy
├── LICENSE                             # MIT License
├── config.example.md                   # Template for Gmail, Sheets, commute/schedule settings
├── Master-Profile.example.md           # Fictional candidate profile template (single source of truth)
├── Pre-Screening-Answers.example.md    # Reusable pre-screening Q&A template
├── Templates/
│   └── Application-Template.md         # Markdown / Obsidian note template with YAML frontmatter & wikilinks
├── examples/
│   ├── sample-cv.html                  # Fictional HTML CV to test PDF export immediately
│   └── sample-application-note.md      # Full example of an application note + Prep-Kit
├── docs/
│   ├── setup-integrations.md           # Gmail filter, Google Sheets schema, daily schedule & MCP setup
│   └── assets/
│       └── sample-cv-preview.png       # Rendered preview of `examples/sample-cv.html`
├── tests/
│   ├── test-html-to-pdf.ps1            # Automated Windows end-to-end & security test suite (10 checks)
│   └── test-html-to-pdf.sh             # Automated macOS & Linux end-to-end & security test suite (10 checks)
├── Applications/                       # Qualifying job notes (gitignored)
├── Companies/                          # Company research cards (gitignored)
├── Generated-CVs/                      # Tailored 1-page PDFs (gitignored)
└── Skills-Radar/                       # Recurring skill-gap wikilink targets (gitignored)
```

---

## Compatibility (Obsidian, Antigravity, Claude Code & Other Agents)

| Environment / Tool | Support Level | Notes |
| :--- | :--- | :--- |
| **Without Obsidian** (VS Code / any Markdown editor) | **100% supported** | Obsidian is completely optional. All notes are plain Markdown with YAML frontmatter; Obsidian only adds Graph View visualization for `[[wikilinks]]`. |
| **Antigravity** | **Full native support** | Reads `AGENTS.md` and `.agents/skills/` natively; `gmail` / `gsheets` CLIs, browser subagent, and daily scheduled automation work out of the box. |
| **Claude Code** | **Supported (with MCP or local mode)** | [CLAUDE.md](CLAUDE.md) imports `@AGENTS.md` automatically. `tailor-cv` (`html-to-pdf.ps1` / `html-to-pdf.sh`) and `interview-prep` work out of the box. For automated Gmail/Sheets in `job-triage`, follow the MCP setup step in [docs/setup-integrations.md](docs/setup-integrations.md) (Section 4), or paste postings directly with `sheets_enabled: false`. |
| **Cursor / Codex / Other `SKILL.md` Agents** | **Supported (with MCP or local mode)** | Reads `AGENTS.md` and `.agents/skills/` directly; `tailor-cv` and `interview-prep` work immediately, while Gmail/Sheets steps map to your host's MCP servers (see [docs/setup-integrations.md](docs/setup-integrations.md)) or local Markdown mode. |

---

## Prerequisites

- **AI Agent Host:** [Antigravity](https://antigravity.google/), **Claude Code**, **Cursor**, **Codex**, or any agent capable of reading Markdown instructions and running local commands.
- **Plugins / Integrations:**
  - `gmail` CLI (Antigravity plugin) or equivalent read-only Gmail MCP — required only for automated inbox scanning in `job-triage` and email drafts (optional if you paste job postings manually).
  - `gsheets` CLI (Antigravity plugin) or equivalent Sheets MCP — optional; set `sheets_enabled: false` in `config.md` to stay 100% local in Markdown.
- **Obsidian** *(optional)* — open this folder as a vault to visualize `[[Technology]]` skill gaps and `[[Companies/...]]` links in Graph View. Not required to run any skill.
- **For `tailor-cv` PDF rendering (Windows, macOS & Linux):**
  - **Windows:** PowerShell 5.1+ (or PowerShell 7+) + Google Chrome or Microsoft Edge
  - **macOS / Linux:** POSIX `sh` + Google Chrome, Chromium, Microsoft Edge, or Brave *(override path via `CHROME_BIN` if needed)*
  - **Automated 1-page + selectable-text verification:** either **Poppler** (`pdfinfo` + `pdftotext`) or Python with **PyMuPDF** (`pip install pymupdf`) / **pypdf** (`pip install pypdf`).

---

## Quick Start

### 1. Clone & Create Local Personal Files

```bash
git clone https://github.com/Nik0tin3/job-search-agent-skills.git
cd job-search-agent-skills
```

Copy the three example files into their local (gitignored) counterparts:

**Windows (PowerShell):**
```powershell
Copy-Item config.example.md config.md
Copy-Item Master-Profile.example.md Master-Profile.md
Copy-Item Pre-Screening-Answers.example.md Pre-Screening-Answers.md
```

**macOS / Linux:**
```sh
cp config.example.md config.md
cp Master-Profile.example.md Master-Profile.md
cp Pre-Screening-Answers.example.md Pre-Screening-Answers.md
```

Edit `config.md`, `Master-Profile.md`, and `Pre-Screening-Answers.md` with your real preferences and verified background.

### 2. Configure Gmail, Optional Google Sheets & Non-Antigravity MCP Servers

Follow [docs/setup-integrations.md](docs/setup-integrations.md) to:
- Create the Gmail `JobAlerts` filter for LinkedIn/Indeed alerts;
- *(Optional)* Set up a 2-tab Google Sheet (`Applications` and `Skill-Gap`) and paste its Spreadsheet ID into `config.md`;
- *(Optional — Antigravity)* Configure a daily scheduled automation to run `job-triage` automatically;
- *(Optional — Claude Code / Cursor / Codex)* Connect equivalent Gmail & Google Sheets **MCP servers** (Section 4) or run in zero-plugin local Markdown mode.

### 3. Test the PDF & ATS Verification Pipeline

Run a single sample export (output is gitignored):

**Windows (PowerShell):**
```powershell
powershell -ExecutionPolicy Bypass -File ".\.agents\skills\tailor-cv\scripts\html-to-pdf.ps1" `
  -InputHtml ".\examples\sample-cv.html" `
  -OutputPdf ".\Generated-CVs\sample-test.pdf"
```

**macOS / Linux:**
```sh
sh ./.agents/skills/tailor-cv/scripts/html-to-pdf.sh \
  --input "./examples/sample-cv.html" \
  --output "./Generated-CVs/sample-test.pdf"
```

Or run the full automated test suite (10 checks covering 1-page export with spaces, 2-page overflow rejection, `<script>` / `<iframe>` / `onerror=` / `javascript:` / `<object>` security blocks, extension validation, script syntax, `CLAUDE.md` & `SKILL.md` metadata, local link integrity, and `.gitignore`/CI/secret hygiene):

**Windows (PowerShell):**
```powershell
powershell -ExecutionPolicy Bypass -File ".\tests\test-html-to-pdf.ps1"
```

**macOS / Linux:**
```sh
sh ./tests/test-html-to-pdf.sh
```

### 4. Run the Skills in Your Agent Workspace

- **Scan & triage alerts:** *"Run the `job-triage` skill on my latest `JobAlerts` emails."*
- **Generate a tailored 1-page CV:** *"Run `tailor-cv` on `Applications/2026-12-01 - Acme - Working Student.md`."*
- **Build an interview Prep-Kit:** *"Run `interview-prep` on `Applications/2026-12-01 - Acme - Working Student.md`."*

---

## Security Model & Limitations

See [SECURITY.md](SECURITY.md) for the full security policy and vulnerability reporting process.

- **No credentials in the vault:** Auth tokens are managed exclusively by your host's plugin or MCP server OAuth layer outside this repository, never written to disk here.
- **Static HTML enforcement:** Both `html-to-pdf.ps1` (Windows) and `html-to-pdf.sh` (macOS/Linux) reject any HTML containing `<script>`, `<iframe>`, `<object>`, `<embed>`, `javascript:` URIs, or inline `on*=` event handlers before launching headless Chrome/Chromium/Edge, use a fresh temporary browser profile cleaned up automatically on exit, and keep Chromium's sandbox enabled (never `--no-sandbox`).
- **Known limitations:**
  - Headless Chromium cannot nest its sandbox inside restricted Windows AppContainer sandboxes; run `html-to-pdf.ps1` from a normal Windows PowerShell session or with host execution enabled.
  - Some job portals block automated scraping or require login; in those cases, copy/paste the posting text or log in manually in the browser.
  - Scoring rubrics are LLM-evaluated against `Master-Profile.md` and should be treated as triage prioritization rather than ground truth.

---

## License

MIT — see [LICENSE](LICENSE).
