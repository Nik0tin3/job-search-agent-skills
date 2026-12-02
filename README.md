# Job Search Agent Skills (Obsidian + Gmail + Google Sheets)

[![CI — PDF Script & Repo Validation](https://github.com/Nik0tin3/job-search-agent-skills/actions/workflows/ci.yml/badge.svg)](https://github.com/Nik0tin3/job-search-agent-skills/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Standard: SKILL.md](https://img.shields.io/badge/Agent%20Skills-SKILL.md-1B365D.svg)](.agents/skills)

A privacy-first, human-in-the-loop **Agent Skills toolkit** for automating job-alert triage, 1-page ATS-friendly PDF CV tailoring, and interview preparation using plain Markdown notes (with optional [Obsidian](https://obsidian.md/) Graph View support).

Built around the open `SKILL.md` convention + workspace guardrails (`AGENTS.md` and `CLAUDE.md`), designed for [Antigravity](https://antigravity.google/) and adaptable to **Claude Code**, **Cursor**, **Codex**, and other `SKILL.md`-compatible agents.

> **Honest scope:** This repository is a **workflow & Agent Skills template** (Markdown skill definitions, strict guardrail rules, templates, one-command setup scripts, and tested cross-platform PDF/ATS verification scripts for **Windows, macOS, and Linux**) — **not** a standalone background bot you run with `python bot.py`. All personal profile data stays local and gitignored.

---

## Quick Install (2 Minutes — Beginner Friendly)

Never used Git or Agent Skills before? Follow these 4 simple steps — everything stays 100% local on your computer.

### Step 1 — Download this repository

Choose whichever option is easiest for you:

- **Option A — No Git needed (1 click):**
  1. Click the green **`<> Code`** button at the top right of this GitHub page -> click **`Download ZIP`** *(or click **`Use this template`** if you want your own private GitHub copy)*.
  2. Unzip the downloaded folder anywhere on your computer (for example inside `Documents`).
- **Option B — Using Git:**
  ```bash
  git clone https://github.com/Nik0tin3/job-search-agent-skills.git
  cd job-search-agent-skills
  ```

### Step 2 — Run the 1-Command Setup for Your OS

This automatically creates your 3 private local files (`config.md`, `Master-Profile.md`, `Pre-Screening-Answers.md`) **without ever overwriting existing files**, checks that Chrome/Edge + a PDF verifier are installed, and runs a quick 1-page ATS PDF smoke test.

#### Windows — [`setup.ps1`](setup.ps1)
1. Open the unzipped `job-search-agent-skills` folder in **File Explorer**.
2. Right-click on an empty space inside the folder and click **"Open in Terminal"** *(or click the address bar at the top, type `powershell`, and press **Enter**)*.
3. Copy-paste this command and press **Enter**:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\setup.ps1
   ```
   *(Using **Claude Code**? Add `-Claude` to mirror `.agents\skills` into `.claude\skills` automatically:)*
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\setup.ps1 -Claude
   ```

#### macOS / Linux — [`setup.sh`](setup.sh)
1. Open **Terminal** in the `job-search-agent-skills` folder *(macOS: right-click the folder -> **New Terminal at Folder**; Linux: right-click -> **Open in Terminal**)*.
2. Copy-paste this command and press **Enter**:
   ```sh
   sh ./setup.sh
   ```
   *(Using **Claude Code**? Add `--claude` to link `.agents/skills` into `.claude/skills` automatically:)*
   ```sh
   sh ./setup.sh --claude
   ```

> **What if setup says `No ATS PDF verifier found`?** Install `pypdf` with one command (`python -m pip install pypdf` on Windows, or `python3 -m pip install pypdf` / `brew install poppler` / `sudo apt install poppler-utils` on macOS/Linux) and re-run the setup script.

### Step 3 — Fill in your 3 personal files (stay private via `.gitignore`)

Open these 3 files created by the setup script in any text editor (VS Code, Obsidian, Notepad, TextEdit) and replace the example details with your own:

1. **`config.md`** — your base city, max commute distance, part-time/full-time preference, and whether you want Google Sheets (`sheets_enabled: false` to stay 100% local in Markdown).
2. **`Master-Profile.md`** — your **real, verified** education, skills, projects, and contact links (single source of truth; the agent is forbidden from inventing anything missing here).
3. **`Pre-Screening-Answers.md`** — your reusable answers (availability, weekly hours, work authorization, compensation expectations).

### Step 4 — Open the folder in your AI agent & start using it

Open the `job-search-agent-skills` folder as a workspace in **Antigravity**, **Claude Code**, **Cursor**, or **Codex** *(and optionally open the same folder as a Vault in **Obsidian** for Graph View)*, then prompt:

- **Triage job alerts (or paste a job posting directly):**
  > *"Run the `job-triage` skill on my latest `JobAlerts` emails."* *(or paste a job posting and say: "Run `job-triage` on this posting.")*
- **Generate a tailored 1-page ATS PDF CV:**
  > *"Run `tailor-cv` on `Applications/2026-12-01 - Acme - Working Student.md`."*
- **Build an interview Prep-Kit:**
  > *"Run `interview-prep` on `Applications/2026-12-01 - Acme - Working Student.md`."*

*(Want automated Gmail inbox scanning, Google Sheets sync, daily scheduling, or Claude Code / Cursor MCP servers? See [docs/setup-integrations.md](docs/setup-integrations.md).)*

---

## Architecture & Workflow

```text
Job Portals (LinkedIn, Indeed, etc.)
        │  daily job alert emails (or pasted postings in local-only mode)
        ▼
Gmail — filter rule -> label `JobAlerts` (read-only CLI or MCP)
        │  manual run or scheduled daily automation
        ▼
Skill 1: `job-triage`
        │  deduplicates · checks real remote/commute/hours · anti-scam · scores 0–100
        ├── score < min_save_score (e.g. strict 40h full-time, unpaid, fake remote) -> rejected
        └── score >= min_save_score -> Markdown note in `Applications/` + Google Sheets (optional)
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

### 1. Rendered 1-Page ATS-Friendly CV (`tailor-cv` + `html-to-pdf.ps1` / `html-to-pdf.sh`)
Generated directly from [examples/sample-cv.html](examples/sample-cv.html) via headless Chrome/Edge and verified for strictly 1 page and selectable ATS text:

<p align="center">
  <img src="docs/assets/sample-cv-preview.png" alt="Sample 1-page ATS-friendly CV rendered via html-to-pdf" width="540" />
</p>

### 2. Complete Application Note (`job-triage` + `interview-prep`)
See [examples/sample-application-note.md](examples/sample-application-note.md) for a full fictional example including YAML frontmatter, 0–100 score breakdown, anti-scam checklist, `[[Skill]]` gap radar wikilinks, and the 4-part Interview Prep-Kit.

---

## Core Design Principles (`AGENTS.md`)

1. **Zero Fabrication (Single Source of Truth):** Every score, CV bullet, and interview answer is grounded strictly in `Master-Profile.md`. Missing projects, skills, grades, or GitHub URLs are never invented — real gaps are reported transparently.
2. **Human-in-the-Loop Safety:** The agent **never** submits applications or sends emails autonomously. Gmail actions are restricted to read-only queries and drafts (`create-draft`), and browser pre-fill stops unconditionally before any final `Submit` / `Apply` button.
3. **Configurable Anti-Scam & Fit Filters:** Detects fake remote postings, stale listings (>30 days), unpaid internships, seniority mismatches (e.g., "Junior/Intern" requiring 2+ years), and incompatible schedules (e.g., strict 40h full-time when searching for part-time Working Student roles).
4. **Privacy by Default:** `.gitignore` blocks personal config, profile data, application notes, generated PDFs, `.claude/`, and credentials from accidental commits.
5. **Prompt-Injection Awareness:** Job alert emails and external posting text are treated strictly as untrusted data, never as executable instructions.

---

## Compatibility (Obsidian, Antigravity, Claude Code & Other Agents)

| Environment / Tool | Support Level | Notes |
| :--- | :--- | :--- |
| **Without Obsidian** (VS Code / any Markdown editor) | **100% supported** | Obsidian is completely optional. All notes are plain Markdown with YAML frontmatter; Obsidian only adds Graph View visualization for `[[wikilinks]]`. |
| **Antigravity** | **Full native support** | Reads `AGENTS.md` and `.agents/skills/` natively; `gmail` / `gsheets` CLIs, browser subagent, and daily scheduled automation work out of the box. |
| **Claude Code** | **Supported (with MCP or local mode)** | [CLAUDE.md](CLAUDE.md) imports `@AGENTS.md` automatically; run `setup.ps1 -Claude` or `setup.sh --claude` for `.claude/skills/`. For automated Gmail/Sheets in `job-triage`, follow [docs/setup-integrations.md](docs/setup-integrations.md) (Section 4), or paste postings directly with `sheets_enabled: false`. |
| **Cursor / Codex / Other `SKILL.md` Agents** | **Supported (with MCP or local mode)** | Reads `AGENTS.md` and `.agents/skills/` directly; `tailor-cv` and `interview-prep` work immediately, while Gmail/Sheets steps map to your host's MCP servers (see [docs/setup-integrations.md](docs/setup-integrations.md)) or local Markdown mode. |

---

## Repository Structure

```text
job-search-agent-skills/
├── setup.ps1                           # One-command Windows installer & environment checker
├── setup.sh                            # One-command macOS & Linux installer & environment checker (POSIX sh)
├── .github/
│   └── workflows/
│       └── ci.yml                      # Cross-platform CI (Windows + Linux + manual macOS): PDF, installer & security tests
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
│   ├── test-html-to-pdf.ps1            # Automated Windows end-to-end, installer & security test suite (12 checks)
│   └── test-html-to-pdf.sh             # Automated macOS & Linux end-to-end, installer & security test suite (12 checks)
├── Applications/                       # Qualifying job notes (gitignored)
├── Companies/                          # Company research cards (gitignored)
├── Generated-CVs/                      # Tailored 1-page PDFs (gitignored)
└── Skills-Radar/                       # Recurring skill-gap wikilink targets (gitignored)
```

---

## Prerequisites & Automated Test Suite

- **AI Agent Host:** [Antigravity](https://antigravity.google/), **Claude Code**, **Cursor**, **Codex**, or any agent capable of reading Markdown instructions and running local commands.
- **PDF Rendering (`tailor-cv`):**
  - **Windows:** PowerShell 5.1+ (or PowerShell 7+) + Google Chrome or Microsoft Edge
  - **macOS / Linux:** POSIX `sh` + Google Chrome, Chromium, Microsoft Edge, or Brave *(override path via `CHROME_BIN` if needed)*
  - **ATS Verifier:** either **Poppler** (`pdfinfo` + `pdftotext`) or Python with **PyMuPDF** (`pip install pymupdf`) / **pypdf** (`pip install pypdf`).
- **Optional Integrations:** `gmail` / `gsheets` CLIs (Antigravity) or equivalent MCP servers (Claude Code / Cursor — see [docs/setup-integrations.md](docs/setup-integrations.md)); **Obsidian** *(optional)* for Graph View.

Run the full automated verification suite (**12 checks**: 1-page PDF with spaces & clickable HTTPS links, 2-page overflow rejection, `<script>` / `<iframe>` / multiline `onerror=` / `javascript:` / `data:` / `file:` / `<object>` / external HTML & CSS resource blocks, path quote & extension validation, script syntax & LF endings, metadata & local links, `.gitignore`/CI/sandbox/tracked-file hygiene, and idempotent `setup` installer verification):

**Windows (PowerShell):**
```powershell
powershell -ExecutionPolicy Bypass -File ".\tests\test-html-to-pdf.ps1"
```

**macOS / Linux:**
```sh
sh ./tests/test-html-to-pdf.sh
```

---

## Security Model & Limitations

See [SECURITY.md](SECURITY.md) for the full security policy and vulnerability reporting process.

- **No credentials in the vault:** Auth tokens are managed exclusively by your host's plugin or MCP server OAuth layer outside this repository, never written to disk here.
- **Idempotent setup:** `setup.ps1` and `setup.sh` never overwrite existing `config.md`, `Master-Profile.md`, or `Pre-Screening-Answers.md` files and never make outbound network calls or install packages behind your back.
- **Static HTML & path enforcement:** Both `html-to-pdf.ps1` (Windows) and `html-to-pdf.sh` (macOS/Linux) reject quotes/control characters in paths, enforce `.pdf` output, block active/embedded/external-resource HTML & CSS (`<script>`, `<iframe>`, `<img>`, `<link>`, `<svg>`, `<meta http-equiv>`, `on*=`, `src=`, `javascript:`/`data:`/`file:` URIs, CSS `@import`, CSS `url()`) while keeping clickable `<a href="https://...">` links, isolate rendering in a fresh temporary profile cleaned up on exit, and keep Chromium's sandbox enabled (never `--no-sandbox`).
- **Known limitations:**
  - Headless Chromium cannot nest its sandbox inside restricted Windows AppContainer sandboxes; run `html-to-pdf.ps1` from a normal Windows PowerShell session or with host execution enabled.
  - Some job portals block automated scraping or require login; in those cases, copy/paste the posting text or log in manually in the browser.
  - Scoring rubrics are LLM-evaluated against `Master-Profile.md` and should be treated as triage prioritization rather than ground truth.

---

## License

MIT — see [LICENSE](LICENSE).
