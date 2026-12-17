#!/usr/bin/env sh
# Exports a self-contained single-column HTML CV to a 1-page ATS-friendly PDF
# via headless Google Chrome / Chromium / Edge on macOS and Linux (POSIX sh),
# and verifies strictly 1 page + selectable ATS-readable text.

set -eu

INPUT_HTML=""
OUTPUT_PDF=""
SKIP_VERIFICATION=0

usage() {
  cat <<'EOF'
Usage: html-to-pdf.sh --input <cv.html> --output <cv.pdf> [--skip-verification]

Options:
  -i, --input <path>        Local .html or .htm CV file (self-contained static HTML+CSS only)
  -o, --output <path>       Destination .pdf path
      --skip-verification   Skip automated 1-page & ATS text checks
  -h, --help                Show this help message

Environment:
  CHROME_BIN                Optional explicit path to Chrome/Chromium/Edge binary
EOF
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    -i|--input)
      if [ "$#" -lt 2 ]; then
        echo "ERROR: Missing value for $1" >&2
        exit 1
      fi
      INPUT_HTML="$2"
      shift 2
      ;;
    -o|--output)
      if [ "$#" -lt 2 ]; then
        echo "ERROR: Missing value for $1" >&2
        exit 1
      fi
      OUTPUT_PDF="$2"
      shift 2
      ;;
    --skip-verification)
      SKIP_VERIFICATION=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "ERROR: Unknown argument: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

if [ -z "$INPUT_HTML" ] || [ -z "$OUTPUT_PDF" ]; then
  echo "ERROR: Both --input and --output are required." >&2
  usage >&2
  exit 1
fi

# 1. Validate paths (reject quotes/control chars, enforce extensions)
for path_val in "$INPUT_HTML" "$OUTPUT_PDF"; do
  if printf '%s' "$path_val" | LC_ALL=C grep -Eq '["[:cntrl:]]'; then
    echo "SECURITY CHECK FAILED: Path contains disallowed quote or control characters." >&2
    exit 1
  fi
done

if [ ! -f "$INPUT_HTML" ]; then
  echo "ERROR: Input HTML not found: $INPUT_HTML" >&2
  exit 1
fi

EXT_LOWER=$(printf '%s' "$INPUT_HTML" | tr '[:upper:]' '[:lower:]')
case "$EXT_LOWER" in
  *.html|*.htm) ;;
  *)
    echo "ERROR: Input file must have a .html or .htm extension (got '$INPUT_HTML')." >&2
    exit 1
    ;;
esac

OUT_LOWER=$(printf '%s' "$OUTPUT_PDF" | tr '[:upper:]' '[:lower:]')
case "$OUT_LOWER" in
  *.pdf) ;;
  *)
    echo "ERROR: Output file must have a .pdf extension (got '$OUTPUT_PDF')." >&2
    exit 1
    ;;
esac

# Static HTML security check (collapse newlines so multiline tags are caught; allow clickable <a href="https://...">)
if tr '\r\n' '  ' < "$INPUT_HTML" | grep -Eiq \
  -e '<[[:space:]]*(script|iframe|object|embed|img|link|svg|base|form|video|audio|source|picture|applet|frame|frameset)([[:space:]/>]|$)' \
  -e '<[[:space:]]*meta([[:space:]][^>]*)?[[:space:]]http-equiv[[:space:]]*=' \
  -e '<[^>]*[[:space:]]on[[:alpha:]]{2,}[[:space:]]*=' \
  -e '<[^>]*[[:space:]]src(set)?[[:space:]]*=' \
  -e '<[^>]*[^[:alnum:]_>-](javascript|vbscript|data|file)[[:space:]]*:' \
  -e '@import([[:space:]"(]|$)' \
  -e "@import'" \
  -e '(^|[^[:alnum:]_-])url[[:space:]]*\('; then
  echo "SECURITY CHECK FAILED: Input HTML contains disallowed active, embedded, or external-resource content (e.g., <script>, <iframe>, <img>, <link>, <svg>, <meta http-equiv>, inline on*= handler, src=, javascript:/data:/file: URI, CSS @import, or CSS url()). CV HTML must be self-contained static HTML+CSS only." >&2
  exit 1
fi

# 2. Resolve absolute paths portably (safe for leading '-' names via --)
INPUT_DIR=$(cd -- "$(dirname -- "$INPUT_HTML")" && pwd)
RESOLVED_HTML="${INPUT_DIR}/$(basename -- "$INPUT_HTML")"

OUT_DIR_RAW=$(dirname -- "$OUTPUT_PDF")
mkdir -p -- "$OUT_DIR_RAW"
OUT_DIR=$(cd -- "$OUT_DIR_RAW" && pwd)
RESOLVED_PDF="${OUT_DIR}/$(basename -- "$OUTPUT_PDF")"

# 3. Locate headless-capable Chromium browser
BROWSER=""
if [ -n "${CHROME_BIN:-}" ] && [ -x "$CHROME_BIN" ]; then
  BROWSER="$CHROME_BIN"
else
  # macOS standard application bundles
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

  # Linux / PATH binaries
  if [ -z "$BROWSER" ]; then
    for cmd in google-chrome google-chrome-stable chromium chromium-browser microsoft-edge microsoft-edge-stable; do
      if command -v "$cmd" >/dev/null 2>&1; then
        BROWSER=$(command -v "$cmd")
        break
      fi
    done
  fi

  # Fallback for Git Bash / MSYS / MinGit on Windows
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

if [ -z "$BROWSER" ]; then
  echo "ERROR: No supported browser found (Google Chrome, Chromium, Microsoft Edge, or Brave). Set CHROME_BIN to override." >&2
  exit 1
fi

# 4. Export PDF using an isolated temporary browser profile (sandbox enabled)
BASE_TMP="${TMPDIR:-/tmp}"
BASE_TMP="${BASE_TMP%/}"
TEMP_PROFILE=$(mktemp -d "${BASE_TMP}/cv-pdf-XXXXXX")
TEMP_PY=""

cleanup() {
  rm -rf -- "$TEMP_PROFILE"
  if [ -n "${TEMP_PY:-}" ] && [ -f "$TEMP_PY" ]; then
    rm -f -- "$TEMP_PY"
  fi
}
trap cleanup EXIT HUP INT TERM

BROWSER_PROFILE="$TEMP_PROFILE"
BROWSER_OUT_PDF="$RESOLVED_PDF"
VERIFY_PDF="$RESOLVED_PDF"

OS_NAME=$(uname -s 2>/dev/null || printf 'unknown')
case "$OS_NAME" in
  MINGW*|MSYS*|CYGWIN*)
    if command -v cygpath >/dev/null 2>&1; then
      BROWSER_PROFILE=$(cygpath -w "$TEMP_PROFILE")
      BROWSER_OUT_PDF=$(cygpath -w "$RESOLVED_PDF")
      VERIFY_PDF="$BROWSER_OUT_PDF"
      NATIVE_HTML=$(cygpath -m "$RESOLVED_HTML")
    else
      # shellcheck disable=SC3045
      WIN_TEMP=$(cd -- "$TEMP_PROFILE" && pwd -W)
      # shellcheck disable=SC3045
      WIN_OUT_DIR=$(cd -- "$OUT_DIR" && pwd -W)
      # shellcheck disable=SC3045
      WIN_IN_DIR=$(cd -- "$INPUT_DIR" && pwd -W)
      BROWSER_PROFILE=$(printf '%s' "$WIN_TEMP" | sed 's|/|\\|g')
      BROWSER_OUT_PDF=$(printf '%s\\%s' "$(printf '%s' "$WIN_OUT_DIR" | sed 's|/|\\|g')" "$(basename -- "$OUTPUT_PDF")")
      VERIFY_PDF="$BROWSER_OUT_PDF"
      NATIVE_HTML="${WIN_IN_DIR}/$(basename -- "$INPUT_HTML")"
    fi
    ENCODED_HTML=$(printf '%s' "$NATIVE_HTML" | sed 's/%/%25/g; s/ /%20/g; s/#/%23/g; s/?/%3F/g')
    FILE_URI="file:///${ENCODED_HTML}"
    ;;
  *)
    ENCODED_HTML=$(printf '%s' "$RESOLVED_HTML" | sed 's/%/%25/g; s/ /%20/g; s/#/%23/g; s/?/%3F/g')
    FILE_URI="file://${ENCODED_HTML}"
    ;;
esac

"$BROWSER" \
  --headless=new \
  --disable-gpu \
  --disable-dev-shm-usage \
  --disable-extensions \
  --disable-background-networking \
  --no-first-run \
  --no-default-browser-check \
  --user-data-dir="$BROWSER_PROFILE" \
  --no-pdf-header-footer \
  --print-to-pdf="$BROWSER_OUT_PDF" \
  "$FILE_URI"

if [ ! -f "$RESOLVED_PDF" ]; then
  echo "ERROR: PDF was not generated at: $RESOLVED_PDF" >&2
  exit 1
fi

SIZE_BYTES=$(wc -c < "$RESOLVED_PDF" | tr -d '[:space:]')
if [ "$SIZE_BYTES" -lt 1000 ]; then
  echo "ERROR: Generated PDF appears empty or corrupted ($SIZE_BYTES bytes)." >&2
  exit 1
fi

# 5. Verify strictly 1 page & selectable ATS-readable text (consistent non-whitespace char count)
PAGE_COUNT=""
EXTRACTED_CHARS=""
VERIFIER_USED="none"

if [ "$SKIP_VERIFICATION" -eq 0 ]; then
  if command -v pdfinfo >/dev/null 2>&1; then
    INFO_OUT=$(pdfinfo "$VERIFY_PDF" 2>/dev/null || true)
    PARSED_PAGES=$(printf '%s\n' "$INFO_OUT" | awk '/^Pages:/ { print $2; exit }')
    if [ -n "$PARSED_PAGES" ]; then
      PAGE_COUNT="$PARSED_PAGES"
      VERIFIER_USED="poppler"
    fi
  fi

  if command -v pdftotext >/dev/null 2>&1; then
    if TXT_OUT=$(pdftotext "$VERIFY_PDF" - 2>/dev/null); then
      TRIMMED_LEN=$(printf '%s' "$TXT_OUT" | tr -d '[:space:]' | wc -m | tr -d '[:space:]')
      EXTRACTED_CHARS="$TRIMMED_LEN"
      if [ "$VERIFIER_USED" = "none" ]; then
        VERIFIER_USED="poppler"
      fi
    fi
  fi

  if [ -z "$PAGE_COUNT" ] || [ -z "$EXTRACTED_CHARS" ]; then
    TEMP_PY=$(mktemp "${BASE_TMP}/cv-verify-XXXXXX")
    cat <<'PYEOF' > "$TEMP_PY"
import sys
path = sys.argv[1]
for mod in ("fitz", "pypdf", "PyPDF2"):
    try:
        if mod == "fitz":
            import fitz
            doc = fitz.open(path)
            pages = len(doc)
            text = "".join(p.get_text() for p in doc)
            chars = len("".join(text.split()))
            print(f"fitz|{pages}|{chars}")
            sys.exit(0)
        elif mod == "pypdf":
            from pypdf import PdfReader
            reader = PdfReader(path)
            pages = len(reader.pages)
            text = "".join((p.extract_text() or "") for p in reader.pages)
            chars = len("".join(text.split()))
            print(f"pypdf|{pages}|{chars}")
            sys.exit(0)
        elif mod == "PyPDF2":
            from PyPDF2 import PdfReader
            reader = PdfReader(path)
            pages = len(reader.pages)
            text = "".join((p.extract_text() or "") for p in reader.pages)
            chars = len("".join(text.split()))
            print(f"PyPDF2|{pages}|{chars}")
            sys.exit(0)
    except ImportError:
        continue
print("NONE")
PYEOF
    for py_candidate in python3 python; do
      if ! command -v "$py_candidate" >/dev/null 2>&1; then
        continue
      fi
      PY_PATH=$(command -v "$py_candidate")
      case "$PY_PATH" in
        */WindowsApps/python*) continue ;;
      esac
      PY_RESULT=$("$py_candidate" "$TEMP_PY" "$VERIFY_PDF" 2>/dev/null || true)
      case "$PY_RESULT" in
        *\|*\|*)
          VERIFIER_USED=$(printf '%s' "$PY_RESULT" | cut -d'|' -f1)
          PY_PAGES=$(printf '%s' "$PY_RESULT" | cut -d'|' -f2)
          PY_CHARS=$(printf '%s' "$PY_RESULT" | cut -d'|' -f3)
          [ -n "$PAGE_COUNT" ] || PAGE_COUNT="$PY_PAGES"
          [ -n "$EXTRACTED_CHARS" ] || EXTRACTED_CHARS="$PY_CHARS"
          break
          ;;
      esac
    done
  fi
fi

echo "PDF_PATH: $RESOLVED_PDF"
echo "SIZE_BYTES: $SIZE_BYTES"
echo "BROWSER: $BROWSER"
echo "VERIFIER: $VERIFIER_USED"
echo "PAGES: ${PAGE_COUNT:-unknown}"
echo "SELECTABLE_TEXT_CHARS: ${EXTRACTED_CHARS:-unknown}"

if [ "$SKIP_VERIFICATION" -eq 1 ]; then
  echo "STATUS: GENERATED (automated ATS verification skipped via --skip-verification)"
  exit 0
fi

if [ -z "$PAGE_COUNT" ] || [ -z "$EXTRACTED_CHARS" ]; then
  echo "VERIFICATION TOOL MISSING: Install Poppler (pdfinfo/pdftotext) or Python 'pymupdf'/'pypdf' to run automated 1-page & ATS text checks, or pass --skip-verification to verify manually." >&2
  exit 1
fi

if [ "$PAGE_COUNT" -ne 1 ]; then
  echo "ATS 1-PAGE CHECK FAILED: Generated PDF has $PAGE_COUNT pages (expected strictly 1). Tighten CSS spacing/margins or wording and regenerate." >&2
  exit 1
fi

if [ "$EXTRACTED_CHARS" -lt 100 ]; then
  echo "ATS TEXT CHECK FAILED: Extracted selectable text too short ($EXTRACTED_CHARS chars)." >&2
  exit 1
fi

echo "STATUS: OK (1 page, ATS-friendly selectable text verified)"
