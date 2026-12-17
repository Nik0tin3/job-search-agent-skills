#!/usr/bin/env sh
# Optional alert hook for headless runs (off unless NOTIFY_BACKEND is set).
# Redacts JWTs, strips control chars, trims to 350 chars, and blocks unsafe URLs.
#
# Usage:
#   NOTIFY_BACKEND=desktop sh ./automation/notify-alert.sh --title "..." --message "..." [--dry-run]
#
# Supported NOTIFY_BACKEND values (configured via environment variables):
#   desktop   - Local OS notification (Linux notify-send / macOS osascript)
#   ntfy      - Requires NTFY_URL="https://ntfy.sh/<topic>"
#   telegram  - Requires TELEGRAM_BOT_TOKEN and TELEGRAM_CHAT_ID
#   discord   - Requires DISCORD_WEBHOOK_URL="https://discord.com/api/webhooks/..."

set -eu

TITLE="Job Search Alert"
MESSAGE=""
DRY_RUN=0
BACKEND="${NOTIFY_BACKEND:-}"

usage() {
  cat <<'EOF'
Usage: sh ./automation/notify-alert.sh --title <text> --message <text> [--backend <mode>] [--dry-run]

Backends (via --backend or NOTIFY_BACKEND env var):
  desktop | ntfy | telegram | discord | none (default)
EOF
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    -t|--title)
      if [ "$#" -lt 2 ]; then echo "ERROR: Missing value for $1" >&2; exit 1; fi
      TITLE="$2"
      shift 2
      ;;
    -m|--message)
      if [ "$#" -lt 2 ]; then echo "ERROR: Missing value for $1" >&2; exit 1; fi
      MESSAGE="$2"
      shift 2
      ;;
    -b|--backend)
      if [ "$#" -lt 2 ]; then echo "ERROR: Missing value for $1" >&2; exit 1; fi
      BACKEND="$2"
      shift 2
      ;;
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "ERROR: Unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

if [ -z "$BACKEND" ] || [ "$BACKEND" = "none" ]; then
  exit 0
fi

if [ -z "$MESSAGE" ]; then
  echo "ERROR: --message is required when a notification backend is active." >&2
  exit 1
fi

# Strip all ASCII control characters, redact JWTs, and cap length to 350 chars
sanitize_text() {
  printf '%s' "$1" \
    | LC_ALL=C tr '\000-\037' ' ' \
    | sed -E 's/eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{8,}/[REDACTED_TOKEN]/g' \
    | cut -c1-350
}

validate_public_https_url() {
  url_val="$1"
  nl='
'
  case "$url_val" in
    *"$nl"*)
      echo "SECURITY CHECK FAILED: Notification URL must not contain newlines." >&2
      exit 1
      ;;
  esac
  if printf '%s' "$url_val" | LC_ALL=C grep -Eq '[[:cntrl:][:space:]]'; then
    echo "SECURITY CHECK FAILED: Notification URL contains whitespace or control characters." >&2
    exit 1
  fi
  case "$url_val" in
    https://*) ;;
    *)
      echo "SECURITY CHECK FAILED: Notification URL must use https://." >&2
      exit 1
      ;;
  esac

  authority=$(printf '%s' "$url_val" | sed -E 's|^https://([^/?#]+).*|\1|')
  case "$authority" in
    *@*)
      echo "SECURITY CHECK FAILED: Userinfo (@) in notification URL is not allowed." >&2
      exit 1
      ;;
  esac

  auth_low=$(printf '%s' "$authority" | tr '[:upper:]' '[:lower:]')
  case "$auth_low" in
    \[*\]*)
      host_only="${auth_low#\[}"
      host_only="${host_only%%\]*}"
      ;;
    *:*:*)
      host_only="$auth_low"
      ;;
    *)
      host_only="${auth_low%%:*}"
      ;;
  esac

  case "$host_only" in
    ""|localhost|*.local|127.*|10.*|169.254.*|192.168.*|0.0.0.0)
      echo "SECURITY CHECK FAILED: Private or loopback notification host is not allowed." >&2
      exit 1
      ;;
    172.1[6-9].*|172.2[0-9].*|172.3[0-1].*)
      echo "SECURITY CHECK FAILED: Private RFC1918 notification host is not allowed." >&2
      exit 1
      ;;
    ::|::1|0:*|fc*:*|fd*:*|fe[89ab]*:*|::ffff:*)
      echo "SECURITY CHECK FAILED: Private or loopback IPv6 notification host is not allowed." >&2
      exit 1
      ;;
  esac
}

SAFE_TITLE=$(sanitize_text "$TITLE")
SAFE_MSG=$(sanitize_text "$MESSAGE")

case "$BACKEND" in
  desktop)
    if [ "$DRY_RUN" -eq 1 ]; then
      printf 'NOTIFY_DRY_RUN backend=desktop title=%s message=%s\n' "$SAFE_TITLE" "$SAFE_MSG"
      exit 0
    fi
    if command -v notify-send >/dev/null 2>&1; then
      notify-send --urgency=normal "$SAFE_TITLE" "$SAFE_MSG"
    elif command -v osascript >/dev/null 2>&1; then
      ESC_TITLE=$(printf '%s' "$SAFE_TITLE" | sed 's/\\/\\\\/g; s/"/\\"/g')
      ESC_MSG=$(printf '%s' "$SAFE_MSG" | sed 's/\\/\\\\/g; s/"/\\"/g')
      osascript -e "display notification \"${ESC_MSG}\" with title \"${ESC_TITLE}\""
    else
      echo "WARN: Neither notify-send nor osascript found for desktop notifications." >&2
      exit 0
    fi
    ;;

  ntfy)
    if [ -z "${NTFY_URL:-}" ]; then
      echo "ERROR: NTFY_URL env var is required for NOTIFY_BACKEND=ntfy." >&2
      exit 1
    fi
    validate_public_https_url "$NTFY_URL"
    if [ "$DRY_RUN" -eq 1 ]; then
      printf 'NOTIFY_DRY_RUN backend=ntfy url=%s title=%s message=%s\n' "$NTFY_URL" "$SAFE_TITLE" "$SAFE_MSG"
      exit 0
    fi
    curl -fsS --max-time 15 \
      -H "Title: ${SAFE_TITLE}" \
      -H "Priority: high" \
      --data-binary "$SAFE_MSG" \
      "$NTFY_URL" >/dev/null
    ;;

  telegram)
    if [ -z "${TELEGRAM_BOT_TOKEN:-}" ] || [ -z "${TELEGRAM_CHAT_ID:-}" ]; then
      echo "ERROR: TELEGRAM_BOT_TOKEN and TELEGRAM_CHAT_ID env vars are required for NOTIFY_BACKEND=telegram." >&2
      exit 1
    fi
    case "$TELEGRAM_BOT_TOKEN" in
      *[!0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz_:-]*|*:*:*)
        echo "SECURITY CHECK FAILED: Malformed TELEGRAM_BOT_TOKEN." >&2
        exit 1
        ;;
    esac
    if ! printf '%s' "$TELEGRAM_BOT_TOKEN" | LC_ALL=C grep -Eq '^[0-9]+:[A-Za-z0-9_-]+$'; then
      echo "SECURITY CHECK FAILED: Malformed TELEGRAM_BOT_TOKEN." >&2
      exit 1
    fi
    if [ "$DRY_RUN" -eq 1 ]; then
      printf 'NOTIFY_DRY_RUN backend=telegram chat_id=%s title=%s message=%s\n' "$TELEGRAM_CHAT_ID" "$SAFE_TITLE" "$SAFE_MSG"
      exit 0
    fi
    # Pass URL via stdin (-K -) so the token stays out of process arguments
    printf 'url = "https://api.telegram.org/bot%s/sendMessage"\n' "$TELEGRAM_BOT_TOKEN" | \
      curl -fsS --max-time 15 -K - \
        --data-urlencode "chat_id=${TELEGRAM_CHAT_ID}" \
        --data-urlencode "text=${SAFE_TITLE}: ${SAFE_MSG}" >/dev/null
    ;;

  discord)
    if [ -z "${DISCORD_WEBHOOK_URL:-}" ]; then
      echo "ERROR: DISCORD_WEBHOOK_URL env var is required for NOTIFY_BACKEND=discord." >&2
      exit 1
    fi
    validate_public_https_url "$DISCORD_WEBHOOK_URL"
    case "$DISCORD_WEBHOOK_URL" in
      https://discord.com/api/webhooks/*|https://discordapp.com/api/webhooks/*) ;;
      *)
        echo "SECURITY CHECK FAILED: DISCORD_WEBHOOK_URL must be an official Discord webhook URL." >&2
        exit 1
        ;;
    esac
    ESC_CONTENT=$(printf '%s: %s' "$SAFE_TITLE" "$SAFE_MSG" | sed 's/\\/\\\\/g; s/"/\\"/g')
    if [ "$DRY_RUN" -eq 1 ]; then
      printf 'NOTIFY_DRY_RUN backend=discord content=%s\n' "$ESC_CONTENT"
      exit 0
    fi
    curl -fsS --max-time 15 \
      -H "Content-Type: application/json" \
      --data "{\"content\":\"${ESC_CONTENT}\"}" \
      "$DISCORD_WEBHOOK_URL" >/dev/null
    ;;

  *)
    echo "ERROR: Unsupported NOTIFY_BACKEND: $BACKEND (use desktop, ntfy, telegram, discord, or none)." >&2
    exit 1
    ;;
esac
