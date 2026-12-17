# job-search-agent-skills

[![CI](https://github.com/Nik0tin3/job-search-agent-skills/actions/workflows/ci.yml/badge.svg)](https://github.com/Nik0tin3/job-search-agent-skills/actions/workflows/ci.yml)

Local Markdown workflows (`SKILL.md`) and small helper scripts for triaging job alert emails, checking recruiter/assessment replies (including Gmail Spam), generating 1-page ATS PDF resumes and cover letters, and preparing for interviews in **Claude Code**, **Antigravity**, or **Cursor**.

Personal files stay local and gitignored (`config.md`, `Master-Profile.md`, `Applications/`, `Generated-CVs/`). Nothing sends emails or submits applications automatically.

## Overview

Raw job alert emails are mostly HTML layout tables, footers, and long tracking URLs, and coding test invites regularly land in Spam. This repo separates deterministic email cleanup from LLM reasoning:

1. A local Python pre-collector (`.agents/scripts/pre-collect.py`, stdlib only, wrapped by `pre-collect.sh` and `pre-collect.ps1`) pulls new emails, strips HTML and tracking parameters, redacts JWT tokens, drops OTP/marketing noise, checks Spam, skips already-seen message IDs, and emits a compact text digest.
2. Four `SKILL.md` workflows load only when the digest contains items that need evaluation or note updates.

## Setup

Clone the repo and run the setup script for your OS. It creates `config.md`, `Master-Profile.md`, and `Pre-Screening-Answers.md` from the examples (without overwriting existing files), checks for Chrome/Chromium/Edge, Python 3.8+, and a PDF text verifier (`poppler` or `pypdf`), and runs a sample 1-page PDF check.

**Linux / macOS:**
```sh
git clone https://github.com/Nik0tin3/job-search-agent-skills.git
cd job-search-agent-skills
sh ./setup.sh --claude
```

**Windows (PowerShell):**
```powershell
git clone https://github.com/Nik0tin3/job-search-agent-skills.git
cd job-search-agent-skills
powershell -ExecutionPolicy Bypass -File .\setup.ps1 -Claude
```

*(Omit `--claude` / `-Claude` if you do not want `.claude/skills` linked. If no PDF text verifier is installed, install `poppler-utils` on Linux, `poppler` via Homebrew on macOS, or `pip install pypdf`.)*

Fill in the three gitignored files in the workspace root:
- `config.md`: target role mode (`full-time`, `junior`, or `student-internship`), base city, commute radius, optional language/keyword pre-filters, and optional Google Sheet ID.
- `Master-Profile.md`: verified experience, projects, education, and skills.
- `Pre-Screening-Answers.md`: reusable answers for application forms.

Obsidian is optional. Notes are plain Markdown with YAML frontmatter; opening the directory in Obsidian adds Graph View for `[[Skill]]` links.

## Pipeline

```text
Gmail alerts + reply channels (`in:anywhere`, including Spam)
  |
  v
Local pre-collector (`pre-collect.py` via `pre-collect.sh` / `pre-collect.ps1`)
  - indexes `Applications/*.md` + optional Google Sheets (retries 429, falls back locally)
  - tracks seen message IDs in `.agents/state/processed-emails.json`
  - strips HTML/tracking, redacts JWTs, drops OTP/marketing/social noise
  - runs configurable pre-filters (with a software-title safeguard)
  |
  +-- FAST_EXIT=true  -> mark filtered noise IDs processed and exit
  +-- FAST_EXIT=false -> load only the needed skill(s):
        |-- `reply-monitor`   (classify replies, flag Spam hits, update status, portal reminders)
        |-- `job-triage`      (score postings, check live external URLs, extract benefits, archive notes)
        |-- `tailor-cv`       (1-page ATS PDF resume, optional cover letter and `.rtf -> .pdf`)
        +-- `interview-prep`  (company notes, clarifying questions, interview Q&As, safe form pre-fill)
```

### Example pre-collector output

```text
=== DAILY_PREFLIGHT_DIGEST ===
DATE: 2026-12-07 19:00 (Monday) | WINDOW: 3d | MONDAY_PORTAL_REMINDER: true
COUNTS: NEW_REPLIES=1 | CANDIDATE_OFFERS=2 | PRE_REJECTED=2 | ALREADY_SEEN=4 | NOISE_SKIPPED=3 | FAST_EXIT=false

[PHASE1_NEW_REPLIES] (1)
- ID=msg_oa_0004 | CH=OA_SCHEDULE | SPAM=YES | FROM=assessments@hackerrank.com | SUBJ=Coding Assessment - Deadline Dec 12
  BODY: Online coding assessment invitation... Link: https://ats.example.com/start?jwt=[REDACTED_TOKEN]

[PHASE2_CANDIDATE_OFFERS] (2)
1. [LinkedIn|alert_li_0001] Junior Backend Engineer - Retail Analytics | Kestrel Data | Remote (US) | https://www.linkedin.com/jobs/view/4444444444/
2. [Indeed-Alert|alert_in_0002] Backend Developer (Python / PostgreSQL) | Clearline Systems | Remote (US) | https://www.indeed.com/viewjob?jk=in777888999

[PHASE2_PRE_REJECTED] (2)
- Junior Backend Engineer | Clearline Systems | Remote (US) | [DUPLICATE_TRACKED]
- Warehouse Worker | Redwood Freight | Portland, OR | [NON_IT_HARD_REJECT]
```

## Components

| Path | Role |
| :--- | :--- |
| `.agents/skills/reply-monitor/SKILL.md` | Checks tracked companies/ATS, coding assessment platforms, and LinkedIn/Indeed messages using `in:anywhere`. Surfaces urgent replies and Spam hits first, collapses rejections to one line, syncs status, and lists stale applications for portal checks. |
| `.agents/skills/job-triage/SKILL.md` | Evaluates postings against `Master-Profile.md`, filters out mismatched schedules/locations/unpaid/expired roles, extracts compensation and benefits, and writes Markdown notes (plus optional Sheets rows). |
| `.agents/skills/tailor-cv/SKILL.md` | Generates a 1-page single-column ATS PDF resume from verified profile data via headless Chrome/Chromium/Edge (`html-to-pdf.sh` / `.ps1`). Also supports optional GitHub omission, half-page cover letters, and `.rtf -> .pdf` conversion (`rtf-to-pdf.sh` / `.ps1`). |
| `.agents/skills/interview-prep/SKILL.md` | Adds company notes, questions for unmentioned benefits, 6 interview Q&As, a short outreach draft, and optional browser pre-fill that always stops before submission. |
| `.agents/scripts/pre-collect.py` | Cross-platform Python 3 stdlib pre-collector supporting Antigravity CLIs, built-in read-only IMAP (`--imap`, with RFC 6154 `\Junk`/`\All` discovery), and piped MCP JSON (`--from-stdin-json` / `--input-json`). |
| `automation/` | Daily 19:00 headless Claude Code runner (`run-daily-claude.sh`, `daily-prompt.md`, `crontab.example`, `systemd` user units) and an opt-in `notify-alert.sh` hook (`desktop`, `ntfy`, `telegram`, `discord`). |

## Sample outputs

Rendered from [examples/sample-cv.html](examples/sample-cv.html) and [examples/sample-cover-letter.html](examples/sample-cover-letter.html):

<p align="center">
  <img src="docs/assets/sample-cv-preview.png" alt="Sample 1-page resume preview" width="420" />
  <img src="docs/assets/sample-cover-letter-preview.png" alt="Sample half-page cover letter preview" width="420" />
</p>

See [examples/sample-application-note.md](examples/sample-application-note.md) for a full fictional note with benefits breakdown, score, `[[Skill]]` gaps, and interview prep kit.

## Integrations and scheduling

See [docs/setup-integrations.md](docs/setup-integrations.md) for Gmail filters, Google Sheets setup, read-only IMAP (`--imap`), MCP JSON piping, `systemd`/`cron` scheduling, and optional alert hooks.

## Tests

**Linux / macOS:**
```sh
ruff check --target-version py310 .agents/scripts/pre-collect.py tests/test-pre-collector.py
sh ./tests/test-html-to-pdf.sh
python3 -m unittest -v tests/test-pre-collector.py
```

**Windows (PowerShell):**
```powershell
powershell -ExecutionPolicy Bypass -File ".\tests\test-html-to-pdf.ps1"
python -m unittest -v tests/test-pre-collector.py
```

## Notes and security

- Runs locally on your machine (via `systemd`, `cron`, or Antigravity), not on hosted servers.
- Headless Chromium cannot nest its sandbox inside restricted Windows AppContainer sandboxes; run `html-to-pdf.ps1` from normal PowerShell.
- Portals that require authentication or block scraping need manual copy/paste or manual browser login.
- See [SECURITY.md](SECURITY.md) for credential handling, HTML/path restrictions, and vulnerability reporting.

## License

MIT. See [LICENSE](LICENSE).
