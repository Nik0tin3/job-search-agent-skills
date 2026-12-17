#!/usr/bin/env sh
# Headless daily 19:00 runner for Claude Code (POSIX sh).
# Runs `claude -p` with automation/daily-prompt.md and an explicit --allowedTools list.
#
# Usage:
#   sh ./automation/run-daily-claude.sh [--dry-run]
#
# Environment variables (optional):
#   CLAUDE_BIN          Path to claude CLI (default: claude from PATH)
#   EXTRA_ALLOWED_TOOLS Optional comma-separated read-only MCP tool names
#                       (e.g., "mcp__gmail__search_messages,mcp__gmail__get_message")
#   NOTIFY_BACKEND      Optional alert backend on positive/Spam replies:
#                       desktop | ntfy | telegram | discord (disabled when unset)

set -eu

DRY_RUN=0
while [ "$#" -gt 0 ]; do
  case "$1" in
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    -h|--help)
      printf 'Usage: sh ./automation/run-daily-claude.sh [--dry-run]\n'
      exit 0
      ;;
    *)
      echo "ERROR: Unknown option: $1" >&2
      exit 1
      ;;
  esac
done

SCRIPT_DIR=$(cd -- "$(dirname -- "$0")" && pwd)
REPO_ROOT=$(cd -- "${SCRIPT_DIR}/.." && pwd)
PROMPT_FILE="${REPO_ROOT}/automation/daily-prompt.md"
STATE_DIR="${REPO_ROOT}/.agents/state"
LOG_FILE="${STATE_DIR}/daily-run.log"

if [ ! -f "$PROMPT_FILE" ]; then
  echo "ERROR: Prompt file missing: $PROMPT_FILE" >&2
  exit 1
fi

if [ ! -f "${REPO_ROOT}/config.md" ] || [ ! -f "${REPO_ROOT}/Master-Profile.md" ]; then
  echo "ERROR: config.md and Master-Profile.md must exist before running automation." >&2
  echo "       Run 'sh ./setup.sh' and fill in your personal settings first." >&2
  exit 1
fi

mkdir -p -- "$STATE_DIR"

# Atomic directory lock so overlapping cron/systemd triggers do not collide
BASE_TMP="${TMPDIR:-/tmp}"
BASE_TMP="${BASE_TMP%/}"
LOCK_DIR="${BASE_TMP}/job-search-daily.lock"
if ! mkdir -- "$LOCK_DIR" 2>/dev/null; then
  echo "INFO: Another daily run is already active ($LOCK_DIR). Exiting." >&2
  exit 0
fi

RUN_OUT=""
# shellcheck disable=SC2329
cleanup() {
  if [ -n "$RUN_OUT" ]; then
    rm -f -- "$RUN_OUT"
  fi
  rmdir -- "$LOCK_DIR" 2>/dev/null || true
}
trap cleanup EXIT HUP INT TERM

ALLOWED_TOOLS="Read,Glob,Grep,Edit(Applications/**),Write(Applications/**),Edit(Companies/**),Write(Companies/**),Edit(Skills-Radar/**),Write(Skills-Radar/**),Bash(sh ./.agents/scripts/pre-collect.sh),Bash(sh ./.agents/scripts/pre-collect.sh --imap*),Bash(sh ./.agents/scripts/pre-collect.sh --from-stdin-json*),Bash(sh ./.agents/scripts/pre-collect.sh --input-json *),Bash(sh ./.agents/scripts/pre-collect.sh --mark-processed *),Bash(sh ./.agents/scripts/pre-collect.sh --dry-run*)"
if [ -n "${EXTRA_ALLOWED_TOOLS:-}" ]; then
  ALLOWED_TOOLS="${ALLOWED_TOOLS},${EXTRA_ALLOWED_TOOLS}"
fi

CLAUDE_CLI="${CLAUDE_BIN:-claude}"
PROMPT_TEXT=$(cat -- "$PROMPT_FILE")

if [ "$DRY_RUN" -eq 1 ]; then
  printf 'DRY_RUN=true\n'
  printf 'REPO_ROOT=%s\n' "$REPO_ROOT"
  printf 'CLAUDE_CLI=%s\n' "$CLAUDE_CLI"
  printf 'ALLOWED_TOOLS=%s\n' "$ALLOWED_TOOLS"
  printf 'PROMPT_FILE=%s\n' "$PROMPT_FILE"
  exit 0
fi

if ! command -v "$CLAUDE_CLI" >/dev/null 2>&1; then
  echo "ERROR: Claude Code CLI ('$CLAUDE_CLI') not found in PATH." >&2
  exit 1
fi

cd -- "$REPO_ROOT"
RUN_OUT=$(mktemp "${BASE_TMP}/job-search-run-out-XXXXXX.txt")

printf '\n=== Daily Run Started: %s ===\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" >> "$LOG_FILE"

CLAUDE_RC=0
"$CLAUDE_CLI" -p "$PROMPT_TEXT" \
  --allowedTools "$ALLOWED_TOOLS" \
  --max-turns 12 > "$RUN_OUT" 2>&1 || CLAUDE_RC=$?

cat -- "$RUN_OUT" >> "$LOG_FILE"
printf '=== Daily Run Finished: %s (exit_code=%s) ===\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" "$CLAUDE_RC" >> "$LOG_FILE"

# Trigger optional alert when a positive or Spam-folder reply was reported
if [ -n "${NOTIFY_BACKEND:-}" ] && [ "${NOTIFY_BACKEND:-}" != "none" ]; then
  HAS_SPAM_HIT=0
  HAS_POS_HIT=0
  if grep -Eiq 'FOUND IN SPAM' "$RUN_OUT"; then
    HAS_SPAM_HIT=1
  fi
  if grep -Eiq 'POSITIVE.*READ IMMEDIATELY' "$RUN_OUT" \
    && ! grep -Eiq 'No new positive replies' "$RUN_OUT"; then
    HAS_POS_HIT=1
  fi
  if [ "$HAS_SPAM_HIT" -eq 1 ] || [ "$HAS_POS_HIT" -eq 1 ]; then
    ALERT_TITLE="Job Search: Positive Reply Detected"
    ALERT_MSG="Check .agents/state/daily-run.log for an interview, assessment, or recruiter reply."
    if [ "$HAS_SPAM_HIT" -eq 1 ]; then
      ALERT_TITLE="URGENT: Job Reply Found in SPAM"
      ALERT_MSG="A positive reply or coding assessment was caught in Spam. Move it to Inbox and check deadlines."
    fi
    sh "${SCRIPT_DIR}/notify-alert.sh" --title "$ALERT_TITLE" --message "$ALERT_MSG" || true
  fi
fi

exit "$CLAUDE_RC"
