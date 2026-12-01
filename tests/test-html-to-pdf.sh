#!/usr/bin/env sh
# Automated cross-platform verification & security test suite (macOS / Linux / POSIX sh).
# Validates html-to-pdf.sh (happy path with spaces, 2-page overflow rejection,
# HTML security blocks including multiline attributes, extension validation),
# shell syntax + LF endings, repository metadata & links, and security/privacy hygiene.

set -eu

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
REPO_ROOT=$(cd "${SCRIPT_DIR}/.." && pwd)
PDF_SCRIPT="${REPO_ROOT}/.agents/skills/tailor-cv/scripts/html-to-pdf.sh"
SAMPLE_HTML="${REPO_ROOT}/examples/sample-cv.html"

BASE_TMP="${TMPDIR:-/tmp}"
BASE_TMP="${BASE_TMP%/}"
TEMP_DIR=$(mktemp -d "${BASE_TMP}/job-search-ci-XXXXXX")
cleanup() {
  rm -rf "$TEMP_DIR"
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

# Test 1: Valid 1-page CV export with spaces in output path
T1="1. Valid 1-page CV export (output path with spaces)"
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

# Test 5: Inline event handler (including multiline tag) rejected
T5="5. Security block: inline event handler (multiline onerror=) rejected"
printf 'RUN  %s\n' "$T5"
BAD3="${TEMP_DIR}/bad-event.html"
printf '<!DOCTYPE html><html><body><img\n  src="x"\n  onerror="alert(1)"><p>Test</p></body></html>\n' > "$BAD3"
if OUT5=$(sh "$PDF_SCRIPT" --input "$BAD3" --output "${TEMP_DIR}/b3.pdf" 2>&1); then
  fail_test "$T5" "Inline multiline onerror= handler was not blocked."
elif printf '%s\n' "$OUT5" | grep -q 'SECURITY CHECK FAILED'; then
  pass_test "$T5"
else
  fail_test "$T5" "Unexpected error output: $OUT5"
fi

# Test 6: javascript: URI and <object>/<embed> rejected
T6="6. Security block: javascript: URI and <object>/<embed> rejected"
printf 'RUN  %s\n' "$T6"
T6_OK=1
T6_ERR=""
printf '<!DOCTYPE html><html><body><a href="javascript:alert(1)">Link</a></body></html>\n' > "${TEMP_DIR}/bad-js.html"
printf '<!DOCTYPE html><html><body><object data="https://example.com/a.swf"></object></body></html>\n' > "${TEMP_DIR}/bad-obj.html"
printf '<!DOCTYPE html><html><body><embed src="https://example.com/a.pdf"></body></html>\n' > "${TEMP_DIR}/bad-emb.html"
for badfile in "${TEMP_DIR}/bad-js.html" "${TEMP_DIR}/bad-obj.html" "${TEMP_DIR}/bad-emb.html"; do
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

# Test 7: Non-HTML file extension rejected
T7="7. Input validation: non-HTML file extension rejected"
printf 'RUN  %s\n' "$T7"
BAD_EXT="${TEMP_DIR}/not-html.txt"
printf 'plain text\n' > "$BAD_EXT"
if OUT7=$(sh "$PDF_SCRIPT" --input "$BAD_EXT" --output "${TEMP_DIR}/b7.pdf" 2>&1); then
  fail_test "$T7" "Non-HTML file extension was not rejected."
elif printf '%s\n' "$OUT7" | grep -q '\.html or \.htm'; then
  pass_test "$T7"
else
  fail_test "$T7" "Unexpected error output: $OUT7"
fi

# Test 8: POSIX sh syntax check & Unix LF line endings on all .sh scripts
T8="8. POSIX sh syntax check & Unix LF line endings on all .sh scripts"
printf 'RUN  %s\n' "$T8"
T8_OK=1
T8_ERR=""
for shfile in "$PDF_SCRIPT" "${REPO_ROOT}/setup.sh" "${REPO_ROOT}/tests/test-html-to-pdf.sh"; do
  if ! sh -n "$shfile" 2>/dev/null; then
    T8_OK=0
    T8_ERR="Syntax error in $shfile"
    break
  fi
  if LC_ALL=C grep -q "$(printf '\r')" "$shfile"; then
    T8_OK=0
    T8_ERR="CRLF line ending detected in $shfile (must be Unix LF)"
    break
  fi
done
if [ "$T8_OK" -eq 1 ]; then
  pass_test "$T8"
else
  fail_test "$T8" "$T8_ERR"
fi

# Test 9: Repository structure, CLAUDE.md & SKILL.md frontmatter
T9="9. Repo structure, CLAUDE.md & SKILL.md frontmatter"
printf 'RUN  %s\n' "$T9"
T9_OK=1
T9_ERR=""
for rel in \
  "README.md" \
  "AGENTS.md" \
  "CLAUDE.md" \
  "LICENSE" \
  "SECURITY.md" \
  "setup.ps1" \
  "setup.sh" \
  ".gitignore" \
  ".gitattributes" \
  ".github/workflows/ci.yml" \
  "config.example.md" \
  "Master-Profile.example.md" \
  "Pre-Screening-Answers.example.md" \
  "Templates/Application-Template.md" \
  "examples/sample-cv.html" \
  "examples/sample-application-note.md" \
  "docs/setup-integrations.md" \
  "docs/assets/sample-cv-preview.png" \
  ".agents/skills/tailor-cv/scripts/html-to-pdf.ps1" \
  ".agents/skills/tailor-cv/scripts/html-to-pdf.sh"; do
  if [ ! -f "${REPO_ROOT}/${rel}" ]; then
    T9_OK=0
    T9_ERR="Missing required file: $rel"
    break
  fi
done
if [ "$T9_OK" -eq 1 ]; then
  if ! grep -Eq '^@AGENTS\.md$' "${REPO_ROOT}/CLAUDE.md"; then
    T9_OK=0
    T9_ERR="CLAUDE.md must import @AGENTS.md on its own line."
  fi
fi
if [ "$T9_OK" -eq 1 ]; then
  for skill in \
    ".agents/skills/job-triage/SKILL.md" \
    ".agents/skills/tailor-cv/SKILL.md" \
    ".agents/skills/interview-prep/SKILL.md"; do
    sfull="${REPO_ROOT}/${skill}"
    if [ ! -f "$sfull" ] \
      || ! head -n 1 "$sfull" | grep -Eq '^---$' \
      || ! grep -Eq '^name:[[:space:]]+[^[:space:]]+' "$sfull" \
      || ! grep -Eq '^description:' "$sfull"; then
      T9_OK=0
      T9_ERR="Invalid YAML frontmatter in $skill"
      break
    fi
  done
fi
if [ "$T9_OK" -eq 1 ]; then
  pass_test "$T9"
else
  fail_test "$T9" "$T9_ERR"
fi

# Test 10: Security & privacy hygiene (.gitignore, CI permissions, sandbox & secrets)
T10="10. Security & privacy hygiene (.gitignore, CI permissions, sandbox & secrets)"
printf 'RUN  %s\n' "$T10"
T10_OK=1
T10_ERR=""
for rule in "config.md" "Master-Profile.md" "Pre-Screening-Answers.md" ".claude/" "*.pdf" ".env" "*.key" "*.pem"; do
  if ! grep -Fq -- "$rule" "${REPO_ROOT}/.gitignore"; then
    T10_OK=0
    T10_ERR="Missing mandatory pattern '$rule' in .gitignore"
    break
  fi
done
if [ "$T10_OK" -eq 1 ]; then
  if ! grep -Eq '^[[:space:]]*contents:[[:space:]]*read$' "${REPO_ROOT}/.github/workflows/ci.yml"; then
    T10_OK=0
    T10_ERR="ci.yml must enforce least-privilege 'contents: read'."
  fi
fi
if [ "$T10_OK" -eq 1 ]; then
  # Ensure neither script disables Chromium's sandbox
  NO_SB="--no-""sandbox"
  for sc in \
    "${REPO_ROOT}/.agents/skills/tailor-cv/scripts/html-to-pdf.ps1" \
    "${REPO_ROOT}/.agents/skills/tailor-cv/scripts/html-to-pdf.sh"; do
    if grep -Fq -- "$NO_SB" "$sc"; then
      T10_OK=0
      T10_ERR="Disallowed sandbox-disable flag found in $sc"
      break
    fi
  done
fi
if [ "$T10_OK" -eq 1 ]; then
  # Scan repo text files for common secret tokens or unreplaced placeholders
  PAT_GHP="ghp""_[A-Za-z0-9]{20,}"
  PAT_GPAT="github""_pat_[A-Za-z0-9_]{20,}"
  PAT_AIZA="AIza""Sy[A-Za-z0-9_-]{20,}"
  PAT_AKIA="AKIA""[0-9A-Z]{16}"
  PAT_KEY="-----BEGIN"" (RSA |EC |OPENSSH )?PRIVATE KEY-----"
  PAT_PH1="<your-""username>"
  PAT_PH2="<Nik""0tin3>"
  PAT_PH3="\[Your ""Name\]"
  COMBINED_PAT="${PAT_GHP}|${PAT_GPAT}|${PAT_AIZA}|${PAT_AKIA}|${PAT_KEY}|${PAT_PH1}|${PAT_PH2}|${PAT_PH3}"
  if grep -rnE --exclude-dir=.git --exclude='*.png' --exclude='*.pdf' "$COMBINED_PAT" "$REPO_ROOT" >/dev/null 2>&1; then
    T10_OK=0
    T10_ERR="Disallowed secret token or unreplaced placeholder detected in repository."
  fi
fi
if [ "$T10_OK" -eq 1 ]; then
  pass_test "$T10"
else
  fail_test "$T10" "$T10_ERR"
fi

# Test 11: One-command POSIX installer (setup.sh --claude) end-to-end & non-overwrite safety
T11="11. One-command installer (setup.sh --claude) & non-overwrite safety"
printf 'RUN  %s\n' "$T11"
T11_OK=1
T11_ERR=""
STAGE_DIR="${TEMP_DIR}/setup-stage"
mkdir -p "$STAGE_DIR"
cp "${REPO_ROOT}/setup.sh" \
   "${REPO_ROOT}/config.example.md" \
   "${REPO_ROOT}/Master-Profile.example.md" \
   "${REPO_ROOT}/Pre-Screening-Answers.example.md" \
   "$STAGE_DIR/"
cp -R "${REPO_ROOT}/.agents" "$STAGE_DIR/.agents"
cp -R "${REPO_ROOT}/examples" "$STAGE_DIR/examples"

if ! OUT11=$(sh "${STAGE_DIR}/setup.sh" --claude 2>&1); then
  T11_OK=0
  T11_ERR="setup.sh --claude failed: $OUT11"
fi

if [ "$T11_OK" -eq 1 ]; then
  for exp in "config.md" "Master-Profile.md" "Pre-Screening-Answers.md" "Generated-CVs/sample-test.pdf" ".claude/skills/tailor-cv/SKILL.md"; do
    if [ ! -f "${STAGE_DIR}/${exp}" ]; then
      T11_OK=0
      T11_ERR="Expected setup artifact missing: $exp"
      break
    fi
  done
fi

if [ "$T11_OK" -eq 1 ]; then
  printf '\n# USER_CUSTOM_SENTINEL\n' >> "${STAGE_DIR}/config.md"
  if ! OUT11_RERUN=$(sh "${STAGE_DIR}/setup.sh" --claude --skip-test 2>&1); then
    T11_OK=0
    T11_ERR="setup.sh second run failed: $OUT11_RERUN"
  elif ! grep -Fq 'USER_CUSTOM_SENTINEL' "${STAGE_DIR}/config.md"; then
    T11_OK=0
    T11_ERR="SAFETY FAILURE: setup.sh overwrote existing config.md on re-run!"
  elif ! printf '%s\n' "$OUT11_RERUN" | grep -Fq '[SKIP] config.md already exists'; then
    T11_OK=0
    T11_ERR="Expected [SKIP] notice on second setup.sh run."
  fi
fi

if [ "$T11_OK" -eq 1 ]; then
  pass_test "$T11"
else
  fail_test "$T11" "$T11_ERR"
fi

printf '\nSUMMARY: %d passed, %d failed\n' "$PASSED" "$FAILED"
if [ "$FAILED" -gt 0 ]; then
  exit 1
fi
