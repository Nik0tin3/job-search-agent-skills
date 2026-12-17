#!/usr/bin/env sh
# Automated verification and security test suite for macOS / Linux (POSIX sh).
# Validates html-to-pdf.sh, shell syntax + LF endings, repository metadata and
# local Markdown links, tracked-file hygiene, and idempotent setup.sh execution.

set -eu

SCRIPT_DIR=$(cd -- "$(dirname -- "$0")" && pwd)
REPO_ROOT=$(cd -- "${SCRIPT_DIR}/.." && pwd)
PDF_SCRIPT="${REPO_ROOT}/.agents/skills/tailor-cv/scripts/html-to-pdf.sh"
SAMPLE_HTML="${REPO_ROOT}/examples/sample-cv.html"

BASE_TMP="${TMPDIR:-/tmp}"
BASE_TMP="${BASE_TMP%/}"
TEMP_DIR=$(mktemp -d "${BASE_TMP}/job-search-ci-XXXXXX")
cleanup() {
  rm -rf -- "$TEMP_DIR"
}
trap cleanup EXIT HUP INT TERM

PASSED=0
FAILED=0

pass_test() {
  printf 'PASS %s\n' "$1"
  PASSED=$((PASSED + 1))
}

fail_test() {
  printf 'FAIL %s : %s\n' "$1" "$2" >&2
  FAILED=$((FAILED + 1))
}

# Test 1: Valid 1-page CV export with spaces in output path and clickable HTTPS/mailto links
T1="1. Valid 1-page CV export (spaces in path + clickable HTTPS/mailto links)"
printf 'RUN  %s\n' "$T1"
OUT_PDF="${TEMP_DIR}/sample output with spaces.pdf"
if OUT_TXT=$(sh "$PDF_SCRIPT" --input "$SAMPLE_HTML" --output "$OUT_PDF" 2>&1) \
  && [ -f "$OUT_PDF" ] \
  && printf '%s\n' "$OUT_TXT" | grep -Eq 'STATUS:[[:space:]]+OK' \
  && printf '%s\n' "$OUT_TXT" | grep -Eq 'PAGES:[[:space:]]+1([[:space:]]|$)'; then
  pass_test "$T1"
else
  fail_test "$T1" "Expected STATUS: OK and PAGES: 1. Output: ${OUT_TXT:-none}"
fi

# Test 2: 2-page HTML overflow rejected
T2="2. 2-page HTML overflow rejected"
printf 'RUN  %s\n' "$T2"
TWO_PAGE_HTML="${TEMP_DIR}/two-page.html"
TWO_PAGE_PDF="${TEMP_DIR}/two-page.pdf"
cat <<'EOF' > "$TWO_PAGE_HTML"
<!DOCTYPE html>
<html lang="en">
<head><meta charset="UTF-8"><style>@page { size: A4; margin: 15mm; } .pb { page-break-after: always; }</style></head>
<body>
  <div class="pb"><h1>Page One</h1><p>Enough selectable content to pass minimum character thresholds on page one of this test document.</p></div>
  <div><h1>Page Two</h1><p>Additional content forced onto page two to verify that the strict single-page ATS check catches overflow.</p></div>
</body>
</html>
EOF
if OUT2=$(sh "$PDF_SCRIPT" --input "$TWO_PAGE_HTML" --output "$TWO_PAGE_PDF" 2>&1); then
  fail_test "$T2" "Expected 2-page document to fail, but script succeeded."
elif printf '%s\n' "$OUT2" | grep -q 'ATS 1-PAGE CHECK FAILED'; then
  pass_test "$T2"
else
  fail_test "$T2" "Unexpected error output: $OUT2"
fi

# Test 3: <script> tag rejected
T3="3. Security block: <script> tag rejected"
printf 'RUN  %s\n' "$T3"
BAD1="${TEMP_DIR}/bad-script.html"
printf '<!DOCTYPE html><html><body><script>alert(1)</script><p>Test</p></body></html>\n' > "$BAD1"
if OUT3=$(sh "$PDF_SCRIPT" --input "$BAD1" --output "${TEMP_DIR}/b1.pdf" 2>&1); then
  fail_test "$T3" "<script> HTML was not blocked."
elif printf '%s\n' "$OUT3" | grep -q 'SECURITY CHECK FAILED'; then
  pass_test "$T3"
else
  fail_test "$T3" "Unexpected error output: $OUT3"
fi

# Test 4: <iframe> tag rejected
T4="4. Security block: <iframe> tag rejected"
printf 'RUN  %s\n' "$T4"
BAD2="${TEMP_DIR}/bad-iframe.html"
printf '<!DOCTYPE html><html><body><iframe src="https://example.com"></iframe><p>Test</p></body></html>\n' > "$BAD2"
if OUT4=$(sh "$PDF_SCRIPT" --input "$BAD2" --output "${TEMP_DIR}/b2.pdf" 2>&1); then
  fail_test "$T4" "<iframe> HTML was not blocked."
elif printf '%s\n' "$OUT4" | grep -q 'SECURITY CHECK FAILED'; then
  pass_test "$T4"
else
  fail_test "$T4" "Unexpected error output: $OUT4"
fi

# Test 5: Multiline inline event handler rejected
T5="5. Security block: multiline inline event handler (onerror=) rejected"
printf 'RUN  %s\n' "$T5"
BAD3="${TEMP_DIR}/bad-event.html"
printf '<!DOCTYPE html><html><body><div\n  id="x"\n  onerror="alert(1)"><p>Test</p></div></body></html>\n' > "$BAD3"
if OUT5=$(sh "$PDF_SCRIPT" --input "$BAD3" --output "${TEMP_DIR}/b3.pdf" 2>&1); then
  fail_test "$T5" "Inline multiline onerror= handler was not blocked."
elif printf '%s\n' "$OUT5" | grep -q 'SECURITY CHECK FAILED'; then
  pass_test "$T5"
else
  fail_test "$T5" "Unexpected error output: $OUT5"
fi

# Test 6: javascript:/data:/file: URIs and <object>/<embed> rejected
T6="6. Security block: javascript:/data:/file: URIs and <object>/<embed> rejected"
printf 'RUN  %s\n' "$T6"
T6_OK=1
T6_ERR=""
printf '<!DOCTYPE html><html><body><a href="javascript:alert(1)">Link</a></body></html>\n' > "${TEMP_DIR}/bad-js.html"
printf '<!DOCTYPE html><html><body><a href="data:text/html,<h1>x</h1>">Link</a></body></html>\n' > "${TEMP_DIR}/bad-data.html"
printf '<!DOCTYPE html><html><body><a href="file:///etc/passwd">Link</a></body></html>\n' > "${TEMP_DIR}/bad-file.html"
printf '<!DOCTYPE html><html><body><object data="https://example.com/a.swf"></object></body></html>\n' > "${TEMP_DIR}/bad-obj.html"
printf '<!DOCTYPE html><html><body><embed src="https://example.com/a.pdf"></body></html>\n' > "${TEMP_DIR}/bad-emb.html"
for badfile in "${TEMP_DIR}/bad-js.html" "${TEMP_DIR}/bad-data.html" "${TEMP_DIR}/bad-file.html" "${TEMP_DIR}/bad-obj.html" "${TEMP_DIR}/bad-emb.html"; do
  if OUT6=$(sh "$PDF_SCRIPT" --input "$badfile" --output "${TEMP_DIR}/b6.pdf" 2>&1); then
    T6_OK=0
    T6_ERR="Payload not blocked: $badfile"
    break
  elif ! printf '%s\n' "$OUT6" | grep -q 'SECURITY CHECK FAILED'; then
    T6_OK=0
    T6_ERR="Unexpected error for $badfile: $OUT6"
    break
  fi
done
if [ "$T6_OK" -eq 1 ]; then
  pass_test "$T6"
else
  fail_test "$T6" "$T6_ERR"
fi

# Test 7: External HTML/CSS resources blocked, while prose 'Data:' + <a href="https://..."> pass
T7="7. Security block: external HTML/CSS resources blocked (HTTPS links & prose allowed)"
printf 'RUN  %s\n' "$T7"
T7_OK=1
T7_ERR=""
printf '<!DOCTYPE html><html><body><img src="https://example.com/pixel.png"><p>Test</p></body></html>\n' > "${TEMP_DIR}/ext-1.html"
printf '<!DOCTYPE html><html><head><link rel="stylesheet" href="https://example.com/a.css"></head><body><p>Test</p></body></html>\n' > "${TEMP_DIR}/ext-2.html"
printf '<!DOCTYPE html><html><head><meta http-equiv="refresh" content="0;url=https://example.com"></head><body><p>Test</p></body></html>\n' > "${TEMP_DIR}/ext-3.html"
printf '<!DOCTYPE html><html><body><svg><rect width="10" height="10"/></svg></body></html>\n' > "${TEMP_DIR}/ext-4.html"
printf '<!DOCTYPE html><html><head><base href="https://example.com/"></head><body><p>Test</p></body></html>\n' > "${TEMP_DIR}/ext-5.html"
printf '<!DOCTYPE html><html><body><form action="https://example.com"><input></form></body></html>\n' > "${TEMP_DIR}/ext-6.html"
printf '<!DOCTYPE html><html><head><style>@import url("https://example.com/f.css");</style></head><body><p>Test</p></body></html>\n' > "${TEMP_DIR}/ext-7.html"
printf '<!DOCTYPE html><html><head><style>body { background: url(https://example.com/bg.png); }</style></head><body><p>Test</p></body></html>\n' > "${TEMP_DIR}/ext-8.html"
for extfile in "${TEMP_DIR}"/ext-*.html; do
  if OUT7E=$(sh "$PDF_SCRIPT" --input "$extfile" --output "${TEMP_DIR}/b7e.pdf" 2>&1); then
    T7_OK=0
    T7_ERR="External resource payload not blocked: $extfile"
    break
  elif ! printf '%s\n' "$OUT7E" | grep -q 'SECURITY CHECK FAILED'; then
    T7_OK=0
    T7_ERR="Unexpected error for $extfile: $OUT7E"
    break
  fi
done
if [ "$T7_OK" -eq 1 ]; then
  SAFE_HTML="${TEMP_DIR}/safe-links-prose.html"
  SAFE_PDF="${TEMP_DIR}/safe-links-prose.pdf"
  cat <<'EOF' > "$SAFE_HTML"
<!DOCTYPE html>
<html lang="en">
<head><meta charset="UTF-8"><style>@page { size: A4; margin: 15mm; } body { font-family: Arial, sans-serif; font-size: 10pt; }</style></head>
<body>
  <h1>Jordan Taylor</h1>
  <p>Links: <a href="https://github.com/jordan-taylor-example">GitHub</a> &middot; <a href="https://www.linkedin.com/in/jordan-taylor-example/">LinkedIn</a> &middot; <a href="mailto:jordan.taylor@example.com">Email</a></p>
  <p><strong>Data:</strong> PostgreSQL, REST APIs, File: verified resume prose without external fetches or embedded scripts.</p>
</body>
</html>
EOF
  if ! OUT7S=$(sh "$PDF_SCRIPT" --input "$SAFE_HTML" --output "$SAFE_PDF" 2>&1) || ! printf '%s\n' "$OUT7S" | grep -Eq 'STATUS:[[:space:]]+OK'; then
    T7_OK=0
    T7_ERR="Legitimate HTML with HTTPS links and 'Data:' prose was rejected: ${OUT7S:-none}"
  fi
fi
if [ "$T7_OK" -eq 1 ]; then
  pass_test "$T7"
else
  fail_test "$T7" "$T7_ERR"
fi

# Test 8: Input & path validation (non-HTML input, non-PDF output, quote in path)
T8="8. Input & path validation: bad extensions and quote injection rejected"
printf 'RUN  %s\n' "$T8"
T8_OK=1
T8_ERR=""
BAD_EXT="${TEMP_DIR}/not-html.txt"
printf 'plain text\n' > "$BAD_EXT"
if OUT8A=$(sh "$PDF_SCRIPT" --input "$BAD_EXT" --output "${TEMP_DIR}/b8.pdf" 2>&1); then
  T8_OK=0
  T8_ERR="Non-HTML file extension was not rejected."
elif ! printf '%s\n' "$OUT8A" | grep -q '\.html or \.htm'; then
  T8_OK=0
  T8_ERR="Unexpected error for non-HTML input: $OUT8A"
fi
if [ "$T8_OK" -eq 1 ]; then
  if OUT8B=$(sh "$PDF_SCRIPT" --input "$SAMPLE_HTML" --output "${TEMP_DIR}/wrong-ext.txt" 2>&1); then
    T8_OK=0
    T8_ERR="Non-PDF output extension was not rejected."
  elif ! printf '%s\n' "$OUT8B" | grep -q '\.pdf extension'; then
    T8_OK=0
    T8_ERR="Unexpected error for non-PDF output: $OUT8B"
  fi
fi
if [ "$T8_OK" -eq 1 ]; then
  if OUT8C=$(sh "$PDF_SCRIPT" --input "$SAMPLE_HTML" --output "${TEMP_DIR}/out.pdf\" --injected-flag \"x.pdf" 2>&1); then
    T8_OK=0
    T8_ERR="Quote character in --output was not rejected."
  elif ! printf '%s\n' "$OUT8C" | grep -q 'SECURITY CHECK FAILED'; then
    T8_OK=0
    T8_ERR="Unexpected error for quote in output path: $OUT8C"
  fi
fi
if [ "$T8_OK" -eq 1 ]; then
  pass_test "$T8"
else
  fail_test "$T8" "$T8_ERR"
fi

# Test 9: POSIX sh syntax check and Unix LF line endings on all .sh scripts
T9="9. POSIX sh syntax check & Unix LF line endings on all .sh scripts"
printf 'RUN  %s\n' "$T9"
T9_OK=1
T9_ERR=""
for shfile in \
  "$PDF_SCRIPT" \
  "${REPO_ROOT}/setup.sh" \
  "${REPO_ROOT}/.agents/scripts/pre-collect.sh" \
  "${REPO_ROOT}/.agents/scripts/rtf-to-pdf.sh" \
  "${REPO_ROOT}/automation/run-daily-claude.sh" \
  "${REPO_ROOT}/automation/notify-alert.sh" \
  "${REPO_ROOT}/tests/test-html-to-pdf.sh"; do
  if ! sh -n "$shfile" 2>/dev/null; then
    T9_OK=0
    T9_ERR="Syntax error in $shfile"
    break
  fi
  if LC_ALL=C grep -q "$(printf '\r')" "$shfile"; then
    T9_OK=0
    T9_ERR="CRLF line ending detected in $shfile (must be Unix LF)"
    break
  fi
done
if [ "$T9_OK" -eq 1 ]; then
  pass_test "$T9"
else
  fail_test "$T9" "$T9_ERR"
fi

# Test 10: Core files, CLAUDE.md import, SKILL.md frontmatter, and relative Markdown links
T10="10. Core repo files, CLAUDE.md, SKILL.md frontmatter & local links"
printf 'RUN  %s\n' "$T10"
T10_OK=1
T10_ERR=""
for rel in \
  "README.md" \
  "AGENTS.md" \
  "CLAUDE.md" \
  "LICENSE" \
  "SECURITY.md" \
  "setup.ps1" \
  "setup.sh" \
  ".gitignore" \
  ".github/workflows/ci.yml" \
  ".agents/scripts/pre-collect.py" \
  "examples/sample-cv.html"; do
  if [ ! -f "${REPO_ROOT}/${rel}" ]; then
    T10_OK=0
    T10_ERR="Missing required file: $rel"
    break
  fi
done
if [ "$T10_OK" -eq 1 ]; then
  if ! grep -Eq '^@AGENTS\.md$' "${REPO_ROOT}/CLAUDE.md"; then
    T10_OK=0
    T10_ERR="CLAUDE.md must import @AGENTS.md on its own line."
  fi
fi
if [ "$T10_OK" -eq 1 ]; then
  SKILL_COUNT=0
  for sfull in "${REPO_ROOT}"/.agents/skills/*/SKILL.md; do
    if [ ! -f "$sfull" ]; then
      continue
    fi
    SKILL_COUNT=$((SKILL_COUNT + 1))
    if ! head -n 1 "$sfull" | grep -Eq '^---$' \
      || ! grep -Eq '^name:[[:space:]]+[^[:space:]]+' "$sfull" \
      || ! grep -Eq '^description:' "$sfull"; then
      T10_OK=0
      T10_ERR="Invalid YAML frontmatter in $sfull"
      break
    fi
  done
  if [ "$T10_OK" -eq 1 ] && [ "$SKILL_COUNT" -lt 4 ]; then
    T10_OK=0
    T10_ERR="Expected at least 4 SKILL.md files under .agents/skills/."
  fi
fi
if [ "$T10_OK" -eq 1 ]; then
  for doc_rel in "README.md" "CLAUDE.md" "SECURITY.md" "docs/setup-integrations.md" "Templates/Cover-Letter-Template.md"; do
    doc_full="${REPO_ROOT}/${doc_rel}"
    doc_dir=$(dirname -- "$doc_full")
    if ! (grep -Eo '\]\([^)#[:space:]]+' "$doc_full" 2>/dev/null | sed 's/^](//' || true) | while IFS= read -r target; do
      case "$target" in
        http://*|https://*|mailto:*|"") continue ;;
      esac
      if [ ! -e "${doc_dir}/${target}" ]; then
        printf 'Broken relative link %s in %s\n' "$target" "$doc_rel" >&2
        exit 1
      fi
    done; then
      T10_OK=0
      T10_ERR="Broken relative link detected in $doc_rel"
      break
    fi
  done
fi
if [ "$T10_OK" -eq 1 ]; then
  pass_test "$T10"
else
  fail_test "$T10" "$T10_ERR"
fi

# Test 11: Security and privacy hygiene (line-anchored .gitignore, CI permissions, sandbox & tracked files)
T11="11. Security & privacy hygiene (.gitignore, CI permissions, sandbox & tracked files)"
printf 'RUN  %s\n' "$T11"
T11_OK=1
T11_ERR=""
GITIGNORE_CLEAN=$(tr -d '\r' < "${REPO_ROOT}/.gitignore")
for rule in "config.md" "Master-Profile.md" "Pre-Screening-Answers.md" ".agents/state/" ".claude/" "*.pdf" "*.rtf" "*.html" "*.htm" ".obsidian/plugins/*/data.json" ".env" "*.key" "*.pem" "*credentials*.json" "*token*.json"; do
  if ! printf '%s\n' "$GITIGNORE_CLEAN" | grep -Fxq -- "$rule"; then
    T11_OK=0
    T11_ERR="Missing exact line '$rule' in .gitignore"
    break
  fi
done
if [ "$T11_OK" -eq 1 ]; then
  if ! grep -Eq '^[[:space:]]*contents:[[:space:]]*read$' "${REPO_ROOT}/.github/workflows/ci.yml"; then
    T11_OK=0
    T11_ERR="ci.yml must enforce least-privilege 'contents: read'."
  fi
fi
if [ "$T11_OK" -eq 1 ]; then
  NO_SB="--no-""sandbox"
  for sc in \
    "${REPO_ROOT}/.agents/skills/tailor-cv/scripts/html-to-pdf.ps1" \
    "${REPO_ROOT}/.agents/skills/tailor-cv/scripts/html-to-pdf.sh"; do
    if grep -Fq -- "$NO_SB" "$sc"; then
      T11_OK=0
      T11_ERR="Disallowed sandbox-disable flag found in $sc"
      break
    fi
  done
fi
if [ "$T11_OK" -eq 1 ]; then
  PAT_GHP="ghp""_[A-Za-z0-9]{20,}"
  PAT_GPAT="github""_pat_[A-Za-z0-9_]{20,}"
  PAT_AIZA="AIza""Sy[A-Za-z0-9_-]{20,}"
  PAT_AKIA="AKIA""[0-9A-Z]{16}"
  PAT_KEY="-----BEGIN"" (RSA |EC |OPENSSH )?PRIVATE KEY-----"
  PAT_JWT="eyJ""[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{8,}"
  PAT_PH1="<your-""username>"
  PAT_PH2="\[Your ""Name\]"
  COMBINED_PAT="${PAT_GHP}|${PAT_GPAT}|${PAT_AIZA}|${PAT_AKIA}|${PAT_KEY}|${PAT_JWT}|${PAT_PH1}|${PAT_PH2}"

  if command -v git >/dev/null 2>&1 && [ -d "${REPO_ROOT}/.git" ]; then
    if ! git -C "$REPO_ROOT" ls-files | while IFS= read -r tracked; do
      case "$tracked" in
        *.png|*.jpg|*.jpeg|*.pdf|*.webp|"") continue ;;
      esac
      fpath="${REPO_ROOT}/${tracked}"
      [ -f "$fpath" ] || continue
      if grep -Eq -- "$COMBINED_PAT" "$fpath"; then
        printf 'Disallowed pattern matched in %s\n' "$tracked" >&2
        exit 1
      fi
    done; then
      T11_OK=0
      T11_ERR="Disallowed secret token or unreplaced placeholder detected in tracked files."
    fi
  else
    if grep -rnE \
      --exclude-dir=.git --exclude-dir=.claude --exclude-dir=.obsidian \
      --exclude-dir=Applications --exclude-dir=Companies --exclude-dir=Generated-CVs --exclude-dir=Skills-Radar \
      --exclude='config.md' --exclude='Master-Profile.md' --exclude='Pre-Screening-Answers.md' --exclude='.env*' \
      --exclude='*.png' --exclude='*.jpg' --exclude='*.jpeg' --exclude='*.pdf' --exclude='*.webp' \
      -- "$COMBINED_PAT" "$REPO_ROOT" >/dev/null 2>&1; then
      T11_OK=0
      T11_ERR="Disallowed secret token or unreplaced placeholder detected in repository."
    fi
  fi
fi
if [ "$T11_OK" -eq 1 ]; then
  pass_test "$T11"
else
  fail_test "$T11" "$T11_ERR"
fi

# Test 12: POSIX setup script (setup.sh --claude) end-to-end and non-overwrite safety
T12="12. POSIX installer (setup.sh --claude) & non-overwrite safety"
printf 'RUN  %s\n' "$T12"
T12_OK=1
T12_ERR=""
STAGE_DIR="${TEMP_DIR}/setup-stage"
mkdir -p -- "$STAGE_DIR"
cp "${REPO_ROOT}/setup.sh" \
   "${REPO_ROOT}/config.example.md" \
   "${REPO_ROOT}/Master-Profile.example.md" \
   "${REPO_ROOT}/Pre-Screening-Answers.example.md" \
   "$STAGE_DIR/"
cp -R "${REPO_ROOT}/.agents" "$STAGE_DIR/.agents"
cp -R "${REPO_ROOT}/examples" "$STAGE_DIR/examples"

if ! OUT12=$(sh "${STAGE_DIR}/setup.sh" --claude 2>&1); then
  T12_OK=0
  T12_ERR="setup.sh --claude failed: $OUT12"
fi

if [ "$T12_OK" -eq 1 ]; then
  for exp in "config.md" "Master-Profile.md" "Pre-Screening-Answers.md" "Generated-CVs/sample-test.pdf" ".claude/skills/tailor-cv/SKILL.md" ".claude/skills/reply-monitor/SKILL.md"; do
    if [ ! -f "${STAGE_DIR}/${exp}" ]; then
      T12_OK=0
      T12_ERR="Expected setup artifact missing: $exp"
      break
    fi
  done
  if [ "$T12_OK" -eq 1 ] && [ ! -d "${STAGE_DIR}/.agents/state" ]; then
    T12_OK=0
    T12_ERR="Expected .agents/state directory to be created by setup.sh."
  fi
fi

if [ "$T12_OK" -eq 1 ]; then
  printf '\n# USER_CUSTOM_SENTINEL\n' >> "${STAGE_DIR}/config.md"
  if ! OUT12_RERUN=$(sh "${STAGE_DIR}/setup.sh" --claude --skip-test 2>&1); then
    T12_OK=0
    T12_ERR="setup.sh second run failed: $OUT12_RERUN"
  elif ! grep -Fq 'USER_CUSTOM_SENTINEL' "${STAGE_DIR}/config.md"; then
    T12_OK=0
    T12_ERR="SAFETY FAILURE: setup.sh overwrote existing config.md on re-run."
  elif ! printf '%s\n' "$OUT12_RERUN" | grep -Fq '[SKIP] config.md already exists'; then
    T12_OK=0
    T12_ERR="Expected [SKIP] notice on second setup.sh run."
  fi
fi

if [ "$T12_OK" -eq 1 ]; then
  pass_test "$T12"
else
  fail_test "$T12" "$T12_ERR"
fi

printf '\nSUMMARY: %d passed, %d failed\n' "$PASSED" "$FAILED"
if [ "$FAILED" -gt 0 ]; then
  exit 1
fi
