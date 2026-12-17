#!/usr/bin/env sh
# POSIX sh converter for .rtf documents (transcripts, certificates, etc.) -> .pdf.
# Uses LibreOffice (soffice / libreoffice) in headless mode on Linux and macOS.
# Validates paths/extensions strictly and cleans up temporary conversion directories on exit.

set -eu

INPUT_RTF=""
OUTPUT_PDF=""

usage() {
  cat <<'EOF'
Usage: sh ./.agents/scripts/rtf-to-pdf.sh --input <file.rtf> --output <file.pdf>

Options:
  -i, --input   Path to source .rtf file
  -o, --output  Destination .pdf path
  -h, --help    Show this help message
EOF
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    -i|--input)
      if [ "$#" -lt 2 ]; then echo "ERROR: Missing value for $1" >&2; exit 1; fi
      INPUT_RTF="$2"
      shift 2
      ;;
    -o|--output)
      if [ "$#" -lt 2 ]; then echo "ERROR: Missing value for $1" >&2; exit 1; fi
      OUTPUT_PDF="$2"
      shift 2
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

if [ -z "$INPUT_RTF" ] || [ -z "$OUTPUT_PDF" ]; then
  echo "ERROR: Both --input and --output are required." >&2
  usage >&2
  exit 1
fi

# Reject quotes or ASCII control characters in paths
for path_val in "$INPUT_RTF" "$OUTPUT_PDF"; do
  if printf '%s' "$path_val" | LC_ALL=C grep -Eq '["[:cntrl:]]'; then
    echo "SECURITY CHECK FAILED: Path contains disallowed quote or control characters." >&2
    exit 1
  fi
done

if [ ! -f "$INPUT_RTF" ]; then
  echo "ERROR: Input RTF file not found: $INPUT_RTF" >&2
  exit 1
fi

case "$(printf '%s' "$INPUT_RTF" | tr '[:upper:]' '[:lower:]')" in
  *.rtf) ;;
  *)
    echo "ERROR: Input file must have a .rtf extension: $INPUT_RTF" >&2
    exit 1
    ;;
esac

case "$(printf '%s' "$OUTPUT_PDF" | tr '[:upper:]' '[:lower:]')" in
  *.pdf) ;;
  *)
    echo "ERROR: Output path must have a .pdf extension: $OUTPUT_PDF" >&2
    exit 1
    ;;
esac

SOFFICE_BIN=""
if [ -n "${SOFFICE_PATH:-}" ] && [ -x "$SOFFICE_PATH" ]; then
  SOFFICE_BIN="$SOFFICE_PATH"
else
  for candidate in \
    libreoffice \
    soffice \
    "/Applications/LibreOffice.app/Contents/MacOS/soffice"; do
    if [ -x "$candidate" ]; then
      SOFFICE_BIN="$candidate"
      break
    elif command -v "$candidate" >/dev/null 2>&1; then
      SOFFICE_BIN=$(command -v "$candidate")
      break
    fi
  done
fi

if [ -z "$SOFFICE_BIN" ]; then
  echo "ERROR: LibreOffice (libreoffice / soffice) not found." >&2
  echo "       Install with: sudo apt install libreoffice-writer (Linux) or brew install --cask libreoffice (macOS)." >&2
  exit 1
fi

IN_DIR=$(cd -- "$(dirname -- "$INPUT_RTF")" && pwd)
IN_BASE=$(basename -- "$INPUT_RTF")
RESOLVED_IN="${IN_DIR}/${IN_BASE}"

OUT_DIR=$(dirname -- "$OUTPUT_PDF")
OUT_BASE=$(basename -- "$OUTPUT_PDF")
mkdir -p -- "$OUT_DIR"
OUT_DIR_ABS=$(cd -- "$OUT_DIR" && pwd)
RESOLVED_OUT="${OUT_DIR_ABS}/${OUT_BASE}"

BASE_TMP="${TMPDIR:-/tmp}"
BASE_TMP="${BASE_TMP%/}"
WORK_DIR=$(mktemp -d "${BASE_TMP}/rtf-to-pdf-XXXXXX")
PROFILE_DIR="${WORK_DIR}/lo-profile"
mkdir -p -- "$PROFILE_DIR"

cleanup() {
  rm -rf -- "$WORK_DIR"
}
trap cleanup EXIT HUP INT TERM

"$SOFFICE_BIN" \
  "-env:UserInstallation=file://${PROFILE_DIR}" \
  --headless \
  --norestore \
  --nolockcheck \
  --convert-to pdf \
  --outdir "$WORK_DIR" \
  "$RESOLVED_IN" >/dev/null 2>&1

CONVERTED_PDF=$(find "$WORK_DIR" -maxdepth 1 -type f -name '*.pdf' | head -n 1 || true)
if [ -z "$CONVERTED_PDF" ] || [ ! -s "$CONVERTED_PDF" ]; then
  echo "ERROR: LibreOffice conversion did not produce a non-empty PDF." >&2
  exit 1
fi

mv -f -- "$CONVERTED_PDF" "$RESOLVED_OUT"
echo "PDF:    $RESOLVED_OUT"
echo "STATUS: OK (RTF converted via LibreOffice headless)"
