# Integrations and Scheduling

Setup notes for Gmail filters, Google Sheets, IMAP/MCP connectors, and daily Linux runs.

## 1. Gmail `JobAlerts` filter

Route job-alert digests into one label so `reply-monitor` can exclude them with `-label:JobAlerts`:

1. Open Gmail -> **Settings** -> **Filters and Blocked Addresses** -> **Create a new filter**.
2. Set **From** to:
   ```text
   jobalerts-noreply@linkedin.com OR donotreply@jobalert.indeed.com OR donotreply@match.indeed.com OR alert@indeed.com
   ```
3. Apply label **`JobAlerts`** and confirm `gmail_label: JobAlerts` and `default_lookback: 3d` in `config.md`.

Do **not** route `messages-noreply@linkedin.com`, `inmail-hit-reply@linkedin.com`, `jobs-noreply@linkedin.com`, or `messages@indeed.com` into `JobAlerts`; `reply-monitor` scans those separately for recruiter messages.

Example job alerts to set up (tailor search keywords to your own role and stack):
- LinkedIn: local/hybrid search within `max_commute_km` of `<YOUR_CITY>`, Daily.
- LinkedIn: domestic Remote search for your target role and primary languages, Daily.
- LinkedIn: regional/international Remote search (or seasonal internships if applicable), Daily.
- Indeed: local and remote alerts with negative exclusions (`-sales -warehouse -call center`), Daily.

## 2. Google Sheets tracker (optional)

Leave `sheets_enabled: false` in `config.md` to keep everything in local Markdown.

To sync with Google Sheets, create a private sheet, put `<SPREADSHEET_ID>` into `config.md`, and add two tabs:

**Tab `Applications` (`A1:J1`):**
| A | B | C | D | E | F | G | H | I | J |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| Date | Company | Role | Portal | Actual Mode | Score (0-100) | Red Flags | Status | Posting URL | CV File |

**Tab `Skill-Gap` (`A1:C1`):**
| A | B | C |
| :--- | :--- | :--- |
| Skill | Request Count | Priority |

Priority thresholds: `High` (>= 5), `Medium` (2-4), `Low` (1). On transient `429` errors, the pre-collector retries once and falls back to `Applications/*.md`.

## 3. Pre-collector connectors (IMAP or MCP JSON)

`.agents/scripts/pre-collect.py` runs on Linux, macOS, and Windows with Python 3.8+ stdlib only (`pre-collect.sh` / `pre-collect.ps1`). If you are not using Antigravity's `gmail` CLI, choose either option:

**Option A: Read-only IMAP (`--imap`)**

Uses `imaplib.IMAP4_SSL` with `readonly=True` on every mailbox and discovers Spam/All-Mail folders via RFC 6154 `\Junk` / `\All` attributes (or optional `JOB_SEARCH_IMAP_SPAM_MAILBOX` / `JOB_SEARCH_IMAP_ALL_MAILBOX` overrides). Store credentials in an env file outside the repo (e.g. `~/.config/job-search.env` with `chmod 600`), never in `config.md`:

```sh
export JOB_SEARCH_IMAP_USER="you@example.com"
export JOB_SEARCH_IMAP_APP_PASSWORD="<your-app-password>"
sh ./.agents/scripts/pre-collect.sh --imap
```

**Option B: Pipe JSON from Gmail/Sheets MCP (`--from-stdin-json` / `--input-json`)**

Pass a JSON object `{"replies": [...], "alerts": [...], "sheets": {...}}` into `pre-collect.sh --from-stdin-json` (or `pre-collect.ps1 --input-json <file>`) to clean HTML, canonicalize URLs, redact JWTs, and apply pre-filters locally.

## 4. Daily 19:00 run on Linux (Claude Code)

[`automation/run-daily-claude.sh`](../automation/run-daily-claude.sh) runs `claude -p` with [`automation/daily-prompt.md`](../automation/daily-prompt.md), an atomic lockfile, logs in `.agents/state/daily-run.log`, exit-code propagation, and an explicit `--allowedTools` list.

Verify with a dry run first:
```sh
sh ./automation/run-daily-claude.sh --dry-run
```

**`systemd --user` (`Persistent=true` catches up missed runs after boot):**
```sh
mkdir -p ~/.config/systemd/user
cp automation/job-search-daily.service automation/job-search-daily.timer ~/.config/systemd/user/
systemctl --user daemon-reload
systemctl --user enable --now job-search-daily.timer
systemctl --user list-timers --all | grep job-search-daily
```

**`cron`:** copy [`automation/crontab.example`](../automation/crontab.example) into `crontab -e` and replace `<PATH_TO_REPO>`.

### Optional alert hook (`notify-alert.sh`)

Off by default. Set `NOTIFY_BACKEND` in your cron/systemd environment to notify on positive or Spam replies:

- Local desktop (`notify-send` / `osascript`): `NOTIFY_BACKEND=desktop`
- ntfy (`https://` public URL only): `NOTIFY_BACKEND=ntfy NTFY_URL="https://ntfy.sh/<topic>"`
- Telegram: `NOTIFY_BACKEND=telegram TELEGRAM_BOT_TOKEN="..." TELEGRAM_CHAT_ID="..."`
- Discord: `NOTIFY_BACKEND=discord DISCORD_WEBHOOK_URL="https://discord.com/api/webhooks/..."`

Test offline:
```sh
sh ./automation/notify-alert.sh --backend desktop --message "Test alert" --dry-run
```

### Passing read-only MCP tools

```sh
EXTRA_ALLOWED_TOOLS="mcp__gmail__search_messages,mcp__gmail__get_message,mcp__gsheets__read_range" \
  sh ./automation/run-daily-claude.sh
```

Never add email-sending tools to `EXTRA_ALLOWED_TOOLS`.

## 5. Antigravity and MCP mapping

In Antigravity, paste [`automation/daily-prompt.md`](../automation/daily-prompt.md) into a daily schedule.

| Action | Antigravity CLI | MCP equivalent | Rule |
| :--- | :--- | :--- | :--- |
| Scan replies (`in:anywhere`) / alerts | `gmail readonly search` / `get` | Gmail MCP `search_messages` / `get_message` | Read-only, include `in:anywhere` for Spam, redact JWTs |
| Save outreach draft | `gmail mutate create-draft` | Gmail MCP `create_draft` | Draft only, no auto-send |
| Read tracker / skill gaps | `gsheets readonly read <id> ...` | Google Sheets MCP `read_range` | Keep sheet private |
| Update rows / status | `gsheets mutate batch` / `write` | Google Sheets MCP `append_rows` / `update_cell` | Prefix leading `=`, `+`, `-`, `@` with `'` |
| Optional form pre-fill | `browser` subagent | Playwright MCP | Stop on login/CAPTCHA and before Submit |
