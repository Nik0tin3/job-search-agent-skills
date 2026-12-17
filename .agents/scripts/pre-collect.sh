#!/usr/bin/env sh
# POSIX sh wrapper for .agents/scripts/pre-collect.py (Python 3.8+ stdlib only).

set -eu

SCRIPT_DIR=$(cd -- "$(dirname -- "$0")" && pwd)
PY_SCRIPT="${SCRIPT_DIR}/pre-collect.py"

if [ ! -f "$PY_SCRIPT" ]; then
  echo "ERROR: pre-collect.py not found at $PY_SCRIPT" >&2
  exit 1
fi

PYTHON_BIN=""
for candidate in python3 python; do
  if ! command -v "$candidate" >/dev/null 2>&1; then
    continue
  fi
  CAND_PATH=$(command -v "$candidate")
  case "$CAND_PATH" in
    */WindowsApps/python*) continue ;;
  esac
  if "$candidate" -c "import sys; assert sys.version_info >= (3, 8)" >/dev/null 2>&1; then
    PYTHON_BIN="$candidate"
    break
  fi
done

if [ -z "$PYTHON_BIN" ]; then
  echo "ERROR: Python 3.8+ is required for pre-collect.sh (stdlib only, no pip packages needed)." >&2
  exit 1
fi

exec "$PYTHON_BIN" "$PY_SCRIPT" "$@"
