# Security Policy

## Security Model

This repository is a privacy-first template of Agent Skills and cross-platform local PDF exporters (`html-to-pdf.ps1` for Windows, `html-to-pdf.sh` for macOS/Linux). Key design boundaries:

- **No credentials stored in the workspace:** OAuth tokens for Gmail and Google Sheets are managed strictly by the host agent's plugin or MCP server layer outside this repository, never stored in Markdown notes, config files, or Git.
- **Human-in-the-loop lock:** The skills strictly forbid autonomous email sending (`gmail mutate send` / MCP send tools) and autonomous form submission (mandatory stop before final `Submit`/`Apply` buttons).
- **Static HTML & path enforcement:** Both `html-to-pdf.ps1` and `html-to-pdf.sh` reject quotes/control characters in paths, enforce `.html`/`.htm` input and `.pdf` output, and block active, embedded, or external-resource HTML/CSS (`<script>`, `<iframe>`, `<object>`, `<embed>`, `<img>`, `<link>`, `<svg>`, `<base>`, `<form>`, `<meta http-equiv>`, inline `on*=` handlers, `src=`/`srcset=`, `javascript:`/`vbscript:`/`data:`/`file:` URIs, CSS `@import`, and CSS `url()`) while preserving clickable `<a href="https://...">` and `mailto:` links. Rendering runs in a fresh temporary browser profile cleaned up automatically on exit with Chromium's sandbox enabled (never `--no-sandbox`).
- **Prompt-injection, SSRF & Formula Injection defenses:** External job alert emails and web job postings are treated strictly as untrusted data. Skills enforce `https://`-only public URLs (rejecting local/private IPs and verifying company/ATS domains before pre-fill) and neutralize spreadsheet formula triggers (`=`, `+`, `-`, `@`) before writing to Google Sheets. Because LLM prompt rules are probabilistic guardrails rather than OS-level enforcement, always pair these skills with read-only email permissions and manual submission review.
- **Local privacy via `.gitignore`:** Personal configuration (`config.md`), candidate profiles (`Master-Profile.md`), pre-screening answers (`Pre-Screening-Answers.md`), application notes, and generated PDFs are excluded from version control by default.

## Reporting a Vulnerability

If you discover a security issue in `html-to-pdf.ps1`, `html-to-pdf.sh`, the CI workflow, or the workspace guardrails:

1. **Do not** open a public GitHub Issue with exploit details.
2. Report it privately using GitHub's **Security Advisories** (*Security* tab -> *Report a vulnerability*) on this repository.
3. Include clear reproduction steps and expected vs. actual behavior.
