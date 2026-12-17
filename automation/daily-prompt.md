Run the daily job-search check using the local pre-collector first:

1. **Run the pre-collector:**
   - Linux / macOS: `sh ./.agents/scripts/pre-collect.sh` (add `--imap` if `JOB_SEARCH_IMAP_USER` is set)
   - Windows: `powershell -ExecutionPolicy Bypass -File .\.agents\scripts\pre-collect.ps1`
   - Do not re-read `CLAUDE.md` or `AGENTS.md`.

2. **If `FAST_EXIT=true`** (`NEW_REPLIES=0` and `CANDIDATE_OFFERS=0` with no fetch errors):
   - Do not read `Master-Profile.md`, any `SKILL.md` file, or `Applications/*.md`.
   - If `NEW_MESSAGE_IDS_TO_MARK` is non-empty, persist those IDs with `--mark-processed "<ids>"`.
   - Print a short quiet-day summary (plus any Monday/stale portal reminder present in the digest) and stop.

3. **If `FAST_EXIT=false` (load on demand):**
   - If `NEW_REPLIES > 0`: read `.agents/skills/reply-monitor/SKILL.md`, classify `[PHASE1_NEW_REPLIES]` at the top (`POSITIVE - READ IMMEDIATELY` with deadline and `FOUND IN SPAM` when `SPAM=YES`, `NEGATIVE - SAFE TO SKIP` in 1 line, `RECEIPT CONFIRMATION`), and update matching notes / optional Sheets column `H`.
   - If `CANDIDATE_OFFERS > 0`: read `Master-Profile.md` and `.agents/skills/job-triage/SKILL.md`, glance over `[PHASE2_PRE_REJECTED]` for any false reject, and evaluate `[PHASE2_CANDIDATE_OFFERS]` under the active rules in `config.md` and `AGENTS.md`.
   - Never submit applications, send emails, or store JWT tokens (`eyJ...`) in notes or logs.

4. **Mark processed IDs only on clean completion:**
   - Run `--mark-processed "<ids>"` only after all updates succeed cleanly.
