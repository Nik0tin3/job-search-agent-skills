# Security

- **Credentials:** Keep OAuth tokens, IMAP app passwords, and notification keys out of this repository. `--imap` and `automation/notify-alert.sh` read secrets from environment variables only, never from `config.md` or CLI flags. Personal files (`config.md`, `Master-Profile.md`, `Pre-Screening-Answers.md`, `Applications/`, `.agents/state/`, `.claude/`, `*.pdf`, `*.rtf`, `*.log`) are gitignored.
- **No autonomous sends or submits:** Skills are restricted to read-only email queries, Gmail drafts (`create-draft`), and form pre-fill that stops before Submit/Apply. `automation/run-daily-claude.sh` passes an explicit `--allowedTools` list with no `Bash(*)` wildcard.
- **Read-only IMAP and token redaction:** `--imap` connects over `IMAP4_SSL` and opens every mailbox with `readonly=True`. The pre-collector and `notify-alert.sh` redact JWTs (`eyJ...`) and token query parameters to `[REDACTED_TOKEN]`. `.agents/state/processed-emails.json` stores only message IDs and UTC timestamps (capped at 500).
- **Local HTML/RTF rendering:** `html-to-pdf.*` and `rtf-to-pdf.*` reject quotes/control characters in paths, validate file extensions, block scripts/iframes/external HTML and CSS fetches (while allowing `<a href="https://...">` links), use a disposable browser profile, and keep Chromium's sandbox enabled (never `--no-sandbox`).
- **Untrusted external content:** Email text and web job pages are treated as untrusted data. Skills validate `https://` public domains before opening links, neutralize spreadsheet formula prefixes (`=`, `+`, `-`, `@`) before writing to Sheets, and `notify-alert.sh` blocks `http://`, embedded userinfo (`@`), localhost, loopback, and private IPv4/IPv6 ranges while validating Telegram bot token format.

## Reporting an issue

Do not open a public issue with exploit details. Use GitHub Security Advisories (*Security* tab -> *Report a vulnerability*) on this repository with reproduction steps.
