#!/usr/bin/env sh
# One-command macOS & Linux setup for Job Search Agent Skills (POSIX sh).
# Safely creates local personal files from templates (never overwrites existing ones),
# checks prerequisites (Chrome/Chromium/Edge/Brave, Poppler or Python pypdf/pymupdf),
# optionally links .claude/skills for Claude Code, and runs a 1-page ATS PDF smoke test.

set -eu

CLAUDE_MODE=0
SKIP_TEST=0

usage() {
  cat <<'EOF'
Usage: sh ./setup.sh [--claude] [--skip-test]

Options:
  --claude      Link .agents/skills -> .claude/skills for Claude Code discovery
  --skip-test   Skip the sample 1-page ATS PDF smoke test
  -h, --help    Show this help message
EOF
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --claude)
      CLAUDE_MODE=1
      shift
      ;;
    --skip-test)
      SKIP_TEST=1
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

REPO_ROOT=$(cd "$(dirname "$0")" && pwd)

echo "============================================================"
echo "  Job Search Agent Skills — macOS / Linux Quick Setup"
echo "============================================================"
echo ""

# 1. Create local personal files from templates (idempotent — never overwrite!)
echo "[1/4] Preparing local personal files (gitignored)..."
copy_if_missing() {
  src_file="${REPO_ROOT}/$1"
  dst_file="${REPO_ROOT}/$2"
  if [ ! -f "$src_file" ]; then
    echo "ERROR: Required template not found: $src_file" >&2
    exit 1
  fi
  if [ -f "$dst_file" ]; then
    echo "  [SKIP] $2 already exists (kept intact)."
  else
    cp "$src_file" "$dst_file"
    echo "  [OK]   Created $2 from $1"
  fi
}

copy_if_missing "config.example.md" "config.md"
copy_if_missing "Master-Profile.example.md" "Master-Profile.md"
copy_if_missing "Pre-Screening-Answers.example.md" "Pre-Screening-Answers.md"

for folder in Applications Companies Generated-CVs Skills-Radar; do
  mkdir -p "${REPO_ROOT}/${folder}"
done

# 2. Optional Claude Code .claude/skills setup
echo ""
echo "[2/4] Agent workspace setup..."
if [ "$CLAUDE_MODE" -eq 1 ]; then
  mkdir -p "${REPO_ROOT}/.claude"
  CLAUDE_SKILLS="${REPO_ROOT}/.claude/skills"
  if [ -e "$CLAUDE_SKILLS" ] || [ -L "$CLAUDE_SKILLS" ]; then
    echo "  [SKIP] .claude/skills already exists."
  else
    if ln -s "../.agents/skills" "$CLAUDE_SKILLS" 2>/dev/null; then
      echo "  [OK]   Linked .claude/skills -> ../.agents/skills (for Claude Code)"
    else
      cp -R "${REPO_ROOT}/.agents/skills" "$CLAUDE_SKILLS"
      echo "  [OK]   Copied .agents/skills -> .claude/skills (for Claude Code)"
    fi
  fi
else
  echo "  [INFO] Using standard .agents/skills + AGENTS.md + CLAUDE.md"
  echo "         (Re-run with --claude if you want .claude/skills slash commands.)"
fi

# 3. Environment & prerequisite checks
echo ""
echo "[3/4] Checking prerequisites..."
READY_FOR_PDF=1

BROWSER=""
if [ -n "${CHROME_BIN:-}" ] && [ -x "$CHROME_BIN" ]; then
  BROWSER="$CHROME_BIN"
else
  for candidate in \
    "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" \
    "/Applications/Chromium.app/Contents/MacOS/Chromium" \
    "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge" \
    "/Applications/Brave Browser.app/Contents/MacOS/Brave Browser"; do
    if [ -x "$candidate" ]; then
      BROWSER="$candidate"
      break
    fi
  done
  if [ -z "$BROWSER" ]; then
    for cmd in google-chrome google-chrome-stable chromium chromium-browser microsoft-edge microsoft-edge-stable; do
      if command -v "$cmd" >/dev/null 2>&1; then
        BROWSER=$(command -v "$cmd")
        break
      fi
    done
  fi
  if [ -z "$BROWSER" ]; then
    for win_candidate in \
      "/c/Program Files/Google/Chrome/Application/chrome.exe" \
      "/c/Program Files (x86)/Google/Chrome/Application/chrome.exe" \
      "/c/Program Files/Microsoft/Edge/Application/msedge.exe" \
      "/c/Program Files (x86)/Microsoft/Edge/Application/msedge.exe"; do
      if [ -x "$win_candidate" ]; then
        BROWSER="$win_candidate"
        break
      fi
    done
  fi
fi

if [ -n "$BROWSER" ]; then
  echo "  [OK]   Headless browser found: $BROWSER"
else
  echo "  [WARN] No supported browser found (Chrome, Chromium, Edge, or Brave)."
  echo "         Install Google Chrome/Chromium or set CHROME_BIN."
  READY_FOR_PDF=0
fi

HAS_VERIFIER=0
if command -v pdfinfo >/dev/null 2>&1 && command -v pdftotext >/dev/null 2>&1; then
  echo "  [OK]   ATS PDF verifier found: Poppler (pdfinfo + pdftotext)"
  HAS_VERIFIER=1
else
  for py_candidate in python3 python; do
    if ! command -v "$py_candidate" >/dev/null 2>&1; then
      continue
    fi
    PY_PATH=$(command -v "$py_candidate")
    case "$PY_PATH" in
      */WindowsApps/python*) continue ;;
    esac
    PY_MOD=$("$py_candidate" -c "import importlib.util as u; print(next((m for m in ('fitz','pypdf','PyPDF2') if u.find_spec(m)), 'NONE'))" 2>/dev/null || printf 'NONE')
    if [ -n "$PY_MOD" ] && [ "$PY_MOD" != "NONE" ]; then
      echo "  [OK]   ATS PDF verifier found: Python ($PY_MOD via $py_candidate)"
      HAS_VERIFIER=1
      break
    fi
  done
fi

if [ "$HAS_VERIFIER" -eq 0 ]; then
  echo "  [WARN] No ATS PDF verifier found (Poppler or Python pypdf/pymupdf)."
  echo "         Install one with:  brew install poppler   (macOS)"
  echo "                            sudo apt install poppler-utils  (Ubuntu/Debian)"
  echo "                            python3 -m pip install pypdf    (any OS)"
  READY_FOR_PDF=0
fi

if command -v gmail >/dev/null 2>&1; then
  echo "  [OK]   Optional Gmail CLI detected."
else
  echo "  [INFO] Gmail CLI not detected (fine for local-only mode or MCP setup — see docs/setup-integrations.md)."
fi
if command -v gsheets >/dev/null 2>&1; then
  echo "  [OK]   Optional Google Sheets CLI detected."
else
  echo "  [INFO] Google Sheets CLI not detected (set sheets_enabled: false in config.md or connect Sheets MCP)."
fi

# 4. Smoke test on examples/sample-cv.html
echo ""
echo "[4/4] Running 1-page ATS PDF smoke test..."
if [ "$SKIP_TEST" -eq 1 ]; then
  echo "  [SKIP] Smoke test skipped via --skip-test."
elif [ "$READY_FOR_PDF" -eq 0 ]; then
  echo "  [SKIP] Smoke test skipped because browser or PDF verifier is missing above."
else
  PDF_SCRIPT="${REPO_ROOT}/.agents/skills/tailor-cv/scripts/html-to-pdf.sh"
  SAMPLE_HTML="${REPO_ROOT}/examples/sample-cv.html"
  SAMPLE_PDF="${REPO_ROOT}/Generated-CVs/sample-test.pdf"
  OUT_TXT=$(sh "$PDF_SCRIPT" --input "$SAMPLE_HTML" --output "$SAMPLE_PDF" 2>&1 || true)
  if printf '%s\n' "$OUT_TXT" | grep -Eq 'STATUS:[[:space:]]+OK'; then
    echo "  [OK]   Sample 1-page ATS PDF generated & verified: Generated-CVs/sample-test.pdf"
  else
    echo "ERROR: Smoke test did not return STATUS: OK." >&2
    printf '%s\n' "$OUT_TXT" >&2
    exit 1
  fi
fi

echo ""
echo "============================================================"
echo "  Setup Complete! Next steps:"
echo "============================================================"
echo "  1. Open and edit 'config.md' (city, commute radius, hours, sheets_enabled)."
echo "  2. Open and edit 'Master-Profile.md' with ONLY your real verified info."
echo "  3. Open and edit 'Pre-Screening-Answers.md' with your reusable answers."
echo "  4. Open this folder in Antigravity, Claude Code, Cursor, or Codex"
echo "     (and optionally in Obsidian for Graph View)."
echo ""
