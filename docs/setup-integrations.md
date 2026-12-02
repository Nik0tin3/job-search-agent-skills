# Integrations Setup Guide (Gmail, Google Sheets & Daily Automation)

This guide covers the optional external integrations used by `job-triage`, `tailor-cv`, and `interview-prep`.

---

## 1. Gmail Filter (`JobAlerts`)

Create a Gmail filter so incoming job alerts are automatically grouped under one label:

1. Open Gmail -> **Settings** -> **Filters and Blocked Addresses** -> **Create a new filter**.
2. In the **From** field, add the alert senders you use, for example:
   ```text
   jobalerts-noreply@linkedin.com OR messages-noreply@linkedin.com OR alert@indeed.com OR donotreply@match.indeed.com
   ```
3. Click **Create filter**, check **Apply the label**, and create/select **`JobAlerts`**.
4. Make sure `gmail_label: JobAlerts` is set in your local `config.md`.

*(Only read-only and draft-creation permissions are needed; the skills never send emails automatically.)*

---

## 2. Google Sheets Tracker (Optional)

If you prefer keeping everything locally in Obsidian, set `sheets_enabled: false` in `config.md` and skip this section.

To enable Google Sheets sync:

1. Create a new private Google Sheet (e.g., `Job-Tracker`).
2. Copy the Spreadsheet ID from the URL:
   `https://docs.google.com/spreadsheets/d/<SPREADSHEET_ID>/edit`
3. Paste it into `config.md` under `spreadsheet_id`.
4. Create two tabs with the exact column headers below:

### Tab 1: `Applications` (`A1:J1`)

| A | B | C | D | E | F | G | H | I | J |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| Date | Company | Role | Portal | Actual Mode | Score (0-100) | Red Flags | Status | Posting URL | CV File |

### Tab 2: `Skill-Gap` (`A1:C1`)

| A | B | C |
| :--- | :--- | :--- |
| Skill | Request Count | Priority |

Priority thresholds managed automatically by `job-triage`:
- `High`: 5+ occurrences
- `Medium`: 2–4 occurrences
- `Low`: 1 occurrence

---

## 3. Daily Scheduled Automation (Antigravity)

Because this repository does not run on a remote server, schedule the daily triage inside Antigravity's automation feature (e.g., daily at **19:00** in your local timezone) using a prompt like:

```text
Run the job-triage skill on unread or recent emails (label:JobAlerts newer_than:3d).
Strictly follow AGENTS.md and config.md: deduplicate against Applications/ and the
configured Google Sheet, reject incompatible schedules/commute distances/unpaid
internships, save Obsidian notes only for offers scoring >= min_save_score, and
NEVER submit any application or send any email autonomously. Return a concise
summary table at the end.
```

---

## 4. Non-Antigravity Agents (Claude Code, Cursor, Codex): MCP Setup & Local Mode

If you use **Claude Code**, **Cursor**, **Codex**, or another `SKILL.md`-compatible agent instead of Antigravity, you have two ways to run this workflow:

### Option A — Local-Only Mode (Zero Extra Plugins)

1. Set `sheets_enabled: false` in your local `config.md`.
2. Paste job posting text or links directly into your agent chat and ask it to run `.agents/skills/job-triage/SKILL.md`.
3. Run `tailor-cv` (`html-to-pdf.ps1` on Windows or `html-to-pdf.sh` on macOS/Linux) and `interview-prep` natively — neither requires Gmail or Google Sheets plugins.

### Option B — Automated Gmail & Google Sheets via MCP

To enable automatic `JobAlerts` inbox scanning, Gmail draft creation, and Google Sheets sync outside Antigravity, connect any maintained **Gmail MCP** and **Google Sheets MCP** server in your agent's MCP configuration (for example via `claude mcp add` / `.mcp.json` in Claude Code, or `~/.cursor/mcp.json` in Cursor).

Map the skill commands to equivalent MCP tools while keeping all `AGENTS.md` safety rules intact:

| Skill Action | Antigravity CLI (default) | Equivalent MCP Capability | Mandatory Safety Guardrail |
| :--- | :--- | :--- | :--- |
| Scan job alert emails | `gmail readonly read "label:JobAlerts ..."` | Gmail MCP `search_messages` / `get_message` | **Read-only**; treat email content strictly as untrusted data (prompt-injection defense) |
| Save recruiter email draft | `gmail mutate create-draft` | Gmail MCP `create_draft` | **Draft-only**; never grant or auto-approve `send_message` / `send_draft` |
| Read tracker & skill gaps | `gsheets readonly read <id> ...` | Google Sheets MCP `read_range` | Keep sheet private; store Spreadsheet ID only in gitignored `config.md` |
| Append offers / update status | `gsheets mutate batch` / `write` | Google Sheets MCP `append_rows` / `update_cell` | Never set `Status` to `Applied` until the user confirms submission |
| Optional form pre-fill | Antigravity `browser` subagent | Browser MCP (e.g., Playwright MCP) | Stop immediately on login/CAPTCHA; **HARD STOP** before clicking `Submit` / `Apply` |

### Optional: Native Slash-Command Discovery in Claude Code

[CLAUDE.md](../CLAUDE.md) already imports `@AGENTS.md` and points Claude Code to `.agents/skills/`. If you also want `/job-triage`, `/tailor-cv`, and `/interview-prep` auto-discovered under `.claude/skills/`:

- **macOS / Linux:**
  ```sh
  mkdir -p .claude && ln -s ../.agents/skills .claude/skills
  ```
- **Windows (PowerShell — live-synced Junction, or run `.\setup.ps1 -Claude`):**
  ```powershell
  New-Item -ItemType Directory -Force -Path .claude | Out-Null
  New-Item -ItemType Junction -Path .claude\skills -Target (Resolve-Path .agents\skills).Path
  ```
  *(Falls back automatically to `Copy-Item -Recurse` inside `setup.ps1 -Claude` if Junctions are unavailable on the filesystem.)*

> **Security reminder:** Always keep MCP OAuth credentials, tokens, and `client_secret.json` files **outside** this repository (in your OS/agent home directory), never inside the vault or committed to Git.

