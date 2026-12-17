<#
.SYNOPSIS
    Automated verification and security test suite for Windows.
    Validates html-to-pdf.ps1, rtf-to-pdf.ps1 path/extension checks, PowerShell AST syntax,
    repository metadata and local Markdown links, tracked-file hygiene, and setup.ps1 idempotency.
#>
$ErrorActionPreference = "Stop"

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$pdfScript = Join-Path $repoRoot ".agents\skills\tailor-cv\scripts\html-to-pdf.ps1"
$rtfScript = Join-Path $repoRoot ".agents\scripts\rtf-to-pdf.ps1"
$sampleHtml = Join-Path $repoRoot "examples\sample-cv.html"

$tempDir = Join-Path ([System.IO.Path]::GetTempPath()) ("job-search-ci-" + [Guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Force -Path $tempDir | Out-Null

$passed = 0
$failed = 0

function Invoke-TestCase {
    param(
        [string]$Name,
        [scriptblock]$Body
    )
    Write-Host "RUN  $Name"
    try {
        & $Body
        Write-Host "PASS $Name" -ForegroundColor Green
        $script:passed++
    }
    catch {
        Write-Host "FAIL $Name : $($_.Exception.Message)" -ForegroundColor Red
        $script:failed++
    }
}

try {
    # Test 1: Valid 1-page CV export with spaces in output path and clickable HTTPS/mailto links
    Invoke-TestCase "1. Valid 1-page CV export (spaces in path + clickable HTTPS/mailto links)" {
        $outPdf = Join-Path $tempDir "sample output with spaces.pdf"
        $output = (& $pdfScript -InputHtml $sampleHtml -OutputPdf $outPdf *>&1) | Out-String
        if (-not (Test-Path -LiteralPath $outPdf -PathType Leaf)) {
            throw "Expected PDF was not created at $outPdf"
        }
        if ($output -notmatch "STATUS:\s+OK") {
            throw "Expected 'STATUS: OK' in output, got:`n$output"
        }
        if ($output -notmatch "PAGES:\s+1\b") {
            throw "Expected 'PAGES: 1' in output, got:`n$output"
        }
    }

    # Test 2: 2-page HTML must be rejected by ATS 1-page check
    Invoke-TestCase "2. 2-page HTML overflow rejected" {
        $twoPageHtml = Join-Path $tempDir "two-page.html"
        $twoPagePdf = Join-Path $tempDir "two-page.pdf"
        @'
<!DOCTYPE html>
<html lang="en">
<head><meta charset="UTF-8"><style>@page { size: A4; margin: 15mm; } .pb { page-break-after: always; }</style></head>
<body>
  <div class="pb"><h1>Page One</h1><p>Enough selectable content to pass minimum character thresholds on page one of this test document.</p></div>
  <div><h1>Page Two</h1><p>Additional content forced onto page two to verify that the strict single-page ATS check catches overflow.</p></div>
</body>
</html>
'@ | Set-Content -LiteralPath $twoPageHtml -Encoding UTF8

        $threw = $false
        try {
            & $pdfScript -InputHtml $twoPageHtml -OutputPdf $twoPagePdf | Out-Null
        }
        catch {
            if ($_.Exception.Message -match "ATS 1-PAGE CHECK FAILED") {
                $threw = $true
            }
            else {
                throw "Unexpected error: $($_.Exception.Message)"
            }
        }
        if (-not $threw) {
            throw "Expected ATS 1-PAGE CHECK FAILED for 2-page document, but script succeeded."
        }
    }

    # Test 3: <script> tag rejected
    Invoke-TestCase "3. Security block: <script> tag rejected" {
        $badHtml = Join-Path $tempDir "bad-script.html"
        '<!DOCTYPE html><html><body><script>alert(1)</script><p>Test</p></body></html>' | Set-Content -LiteralPath $badHtml -Encoding UTF8
        $blocked = $false
        try {
            & $pdfScript -InputHtml $badHtml -OutputPdf (Join-Path $tempDir "blocked1.pdf") | Out-Null
        }
        catch {
            if ($_.Exception.Message -match "SECURITY CHECK FAILED") { $blocked = $true }
            else { throw }
        }
        if (-not $blocked) { throw "<script> HTML was not blocked." }
    }

    # Test 4: <iframe> tag rejected
    Invoke-TestCase "4. Security block: <iframe> tag rejected" {
        $badHtml = Join-Path $tempDir "bad-iframe.html"
        '<!DOCTYPE html><html><body><iframe src="https://example.com"></iframe><p>Test</p></body></html>' | Set-Content -LiteralPath $badHtml -Encoding UTF8
        $blocked = $false
        try {
            & $pdfScript -InputHtml $badHtml -OutputPdf (Join-Path $tempDir "blocked2.pdf") | Out-Null
        }
        catch {
            if ($_.Exception.Message -match "SECURITY CHECK FAILED") { $blocked = $true }
            else { throw }
        }
        if (-not $blocked) { throw "<iframe> HTML was not blocked." }
    }

    # Test 5: Multiline inline event handler rejected
    Invoke-TestCase "5. Security block: multiline inline event handler (onerror=) rejected" {
        $badHtml = Join-Path $tempDir "bad-event.html"
        "<!DOCTYPE html><html><body><div`n  id=`"x`"`n  onerror=`"alert(1)`"><p>Test</p></div></body></html>" | Set-Content -LiteralPath $badHtml -Encoding UTF8
        $blocked = $false
        try {
            & $pdfScript -InputHtml $badHtml -OutputPdf (Join-Path $tempDir "blocked3.pdf") | Out-Null
        }
        catch {
            if ($_.Exception.Message -match "SECURITY CHECK FAILED") { $blocked = $true }
            else { throw }
        }
        if (-not $blocked) { throw "Multiline inline onerror= handler was not blocked." }
    }

    # Test 6: javascript:/data:/file: URIs and <object>/<embed> rejected
    Invoke-TestCase "6. Security block: javascript:/data:/file: URIs and <object>/<embed> rejected" {
        $cases = @(
            '<!DOCTYPE html><html><body><a href="javascript:alert(1)">Link</a></body></html>',
            '<!DOCTYPE html><html><body><a href="data:text/html,<h1>x</h1>">Link</a></body></html>',
            '<!DOCTYPE html><html><body><a href="file:///etc/passwd">Link</a></body></html>',
            '<!DOCTYPE html><html><body><object data="https://example.com/a.swf"></object></body></html>',
            '<!DOCTYPE html><html><body><embed src="https://example.com/a.pdf"></body></html>'
        )
        $idx = 0
        foreach ($payload in $cases) {
            $idx++
            $badHtml = Join-Path $tempDir "bad-active-$idx.html"
            $payload | Set-Content -LiteralPath $badHtml -Encoding UTF8
            $blocked = $false
            try {
                & $pdfScript -InputHtml $badHtml -OutputPdf (Join-Path $tempDir "blocked-active-$idx.pdf") | Out-Null
            }
            catch {
                if ($_.Exception.Message -match "SECURITY CHECK FAILED") { $blocked = $true }
                else { throw }
            }
            if (-not $blocked) { throw "Active HTML payload #$idx was not blocked." }
        }
    }

    # Test 7: External HTML/CSS resources blocked, while prose 'Data:' + <a href="https://..."> pass
    Invoke-TestCase "7. Security block: external HTML/CSS resources blocked (HTTPS links & prose allowed)" {
        $externalPayloads = @(
            '<!DOCTYPE html><html><body><img src="https://example.com/pixel.png"><p>Test</p></body></html>',
            '<!DOCTYPE html><html><head><link rel="stylesheet" href="https://example.com/a.css"></head><body><p>Test</p></body></html>',
            '<!DOCTYPE html><html><head><meta http-equiv="refresh" content="0;url=https://example.com"></head><body><p>Test</p></body></html>',
            '<!DOCTYPE html><html><body><svg><rect width="10" height="10"/></svg></body></html>',
            '<!DOCTYPE html><html><head><base href="https://example.com/"></head><body><p>Test</p></body></html>',
            '<!DOCTYPE html><html><body><form action="https://example.com"><input></form></body></html>',
            '<!DOCTYPE html><html><head><style>@import url("https://example.com/f.css");</style></head><body><p>Test</p></body></html>',
            '<!DOCTYPE html><html><head><style>body { background: url(https://example.com/bg.png); }</style></head><body><p>Test</p></body></html>'
        )
        $idx = 0
        foreach ($payload in $externalPayloads) {
            $idx++
            $badHtml = Join-Path $tempDir "bad-ext-$idx.html"
            $payload | Set-Content -LiteralPath $badHtml -Encoding UTF8
            $blocked = $false
            try {
                & $pdfScript -InputHtml $badHtml -OutputPdf (Join-Path $tempDir "blocked-ext-$idx.pdf") | Out-Null
            }
            catch {
                if ($_.Exception.Message -match "SECURITY CHECK FAILED") { $blocked = $true }
                else { throw }
            }
            if (-not $blocked) { throw "External resource payload #$idx was not blocked." }
        }

        $safeHtml = Join-Path $tempDir "safe-links-prose.html"
        $safePdf = Join-Path $tempDir "safe-links-prose.pdf"
        @'
<!DOCTYPE html>
<html lang="en">
<head><meta charset="UTF-8"><style>@page { size: A4; margin: 15mm; } body { font-family: Arial, sans-serif; font-size: 10pt; }</style></head>
<body>
  <h1>Jordan Taylor</h1>
  <p>Links: <a href="https://github.com/jordan-taylor-example">GitHub</a> &middot; <a href="https://www.linkedin.com/in/jordan-taylor-example/">LinkedIn</a> &middot; <a href="mailto:jordan.taylor@example.com">Email</a></p>
  <p><strong>Data:</strong> PostgreSQL, REST APIs, File: verified resume prose without external fetches or embedded scripts.</p>
</body>
</html>
'@ | Set-Content -LiteralPath $safeHtml -Encoding UTF8
        $safeOut = (& $pdfScript -InputHtml $safeHtml -OutputPdf $safePdf *>&1) | Out-String
        if ($safeOut -notmatch "STATUS:\s+OK") {
            throw "Legitimate HTML with HTTPS links and 'Data:' prose was rejected:`n$safeOut"
        }
    }

    # Test 8: Path & extension validation for html-to-pdf.ps1 and rtf-to-pdf.ps1
    Invoke-TestCase "8. Input & path validation (html-to-pdf.ps1 + rtf-to-pdf.ps1)" {
        $badExt = Join-Path $tempDir "not-html.txt"
        'plain text' | Set-Content -LiteralPath $badExt -Encoding UTF8
        $rejected = $false
        try {
            & $pdfScript -InputHtml $badExt -OutputPdf (Join-Path $tempDir "blocked4.pdf") | Out-Null
        }
        catch {
            if ($_.Exception.Message -match "\.html or \.htm") { $rejected = $true }
            else { throw }
        }
        if (-not $rejected) { throw "Non-HTML input extension was not rejected." }

        $badOutRejected = $false
        try {
            & $pdfScript -InputHtml $sampleHtml -OutputPdf (Join-Path $tempDir "wrong-ext.txt") | Out-Null
        }
        catch {
            if ($_.Exception.Message -match "\.pdf extension") { $badOutRejected = $true }
            else { throw }
        }
        if (-not $badOutRejected) { throw "Non-PDF output extension was not rejected." }

        $quoteRejected = $false
        try {
            $evilOut = Join-Path $tempDir ('out.pdf" --injected-flag "x.pdf')
            & $pdfScript -InputHtml $sampleHtml -OutputPdf $evilOut | Out-Null
        }
        catch {
            if ($_.Exception.Message -match "SECURITY CHECK FAILED") { $quoteRejected = $true }
            else { throw }
        }
        if (-not $quoteRejected) { throw "Quote character in html-to-pdf OutputPdf was not rejected." }

        # rtf-to-pdf.ps1 validation
        $rtfBadExt = $false
        try {
            & $rtfScript -InputRtf $badExt -OutputPdf (Join-Path $tempDir "out.pdf") | Out-Null
        }
        catch {
            if ($_.Exception.Message -match "\.rtf extension") { $rtfBadExt = $true }
            else { throw }
        }
        if (-not $rtfBadExt) { throw "rtf-to-pdf.ps1 did not reject non-.rtf input." }

        $goodRtf = Join-Path $tempDir "doc.rtf"
        '{\rtf1\ansi Test}' | Set-Content -LiteralPath $goodRtf -Encoding ASCII
        $rtfBadOut = $false
        try {
            & $rtfScript -InputRtf $goodRtf -OutputPdf (Join-Path $tempDir "out.txt") | Out-Null
        }
        catch {
            if ($_.Exception.Message -match "\.pdf extension") { $rtfBadOut = $true }
            else { throw }
        }
        if (-not $rtfBadOut) { throw "rtf-to-pdf.ps1 did not reject non-.pdf output." }

        $rtfQuote = $false
        try {
            $evilRtfOut = Join-Path $tempDir ('bad"out.pdf')
            & $rtfScript -InputRtf $goodRtf -OutputPdf $evilRtfOut | Out-Null
        }
        catch {
            if ($_.Exception.Message -match "SECURITY CHECK FAILED") { $rtfQuote = $true }
            else { throw }
        }
        if (-not $rtfQuote) { throw "rtf-to-pdf.ps1 did not reject quote character in OutputPdf." }
    }

    # Test 9: PowerShell AST syntax validation across all .ps1 scripts
    Invoke-TestCase "9. PowerShell syntax / AST check on all .ps1 scripts" {
        $psScripts = Get-ChildItem -LiteralPath $repoRoot -Recurse -Filter "*.ps1" -File | Where-Object {
            $_.FullName -notmatch "\\(\.git|\.claude)\\"
        }
        if ($psScripts.Count -lt 5) {
            throw "Expected at least 5 PowerShell scripts in repository."
        }
        foreach ($scriptFile in $psScripts) {
            $tokens = $null
            $parseErrors = $null
            [void][System.Management.Automation.Language.Parser]::ParseFile($scriptFile.FullName, [ref]$tokens, [ref]$parseErrors)
            if ($parseErrors -and $parseErrors.Count -gt 0) {
                $msgs = ($parseErrors | ForEach-Object { $_.Message }) -join "; "
                throw "Parse errors in $($scriptFile.Name): $msgs"
            }
        }
    }

    # Test 10: Core files, LF on .sh/.py, CLAUDE.md import, SKILL.md frontmatter, and relative Markdown links
    Invoke-TestCase "10. Core repo files, LF line endings, SKILL.md frontmatter & local links" {
        foreach ($rel in @("README.md", "AGENTS.md", "CLAUDE.md", "LICENSE", "SECURITY.md", "setup.ps1", "setup.sh", ".gitignore", ".github\workflows\ci.yml", ".agents\scripts\pre-collect.py", "examples\sample-cv.html")) {
            if (-not (Test-Path -LiteralPath (Join-Path $repoRoot $rel) -PathType Leaf)) {
                throw "Missing required repository file: $rel"
            }
        }

        $unixFiles = Get-ChildItem -LiteralPath $repoRoot -Recurse -File | Where-Object {
            ($_.Extension -in @(".sh", ".py")) -and ($_.FullName -notmatch "\\(\.git|\.claude)\\")
        }
        foreach ($uf in $unixFiles) {
            $bytes = [System.IO.File]::ReadAllBytes($uf.FullName)
            if ($bytes -contains 13) {
                throw "CRLF (CR byte 0x0D) found in $($uf.Name); Unix scripts must use LF."
            }
        }

        $claudeContent = Get-Content -LiteralPath (Join-Path $repoRoot "CLAUDE.md") -Raw -Encoding UTF8
        if ($claudeContent -notmatch "(?m)^@AGENTS\.md\r?$") {
            throw "CLAUDE.md must import @AGENTS.md on its own line."
        }
        if ($claudeContent -notmatch "\.agents/skills/") {
            throw "CLAUDE.md must reference .agents/skills/."
        }

        $skillFiles = Get-ChildItem -LiteralPath (Join-Path $repoRoot ".agents\skills") -Recurse -Filter "SKILL.md" -File
        if ($skillFiles.Count -lt 4) {
            throw "Expected at least 4 SKILL.md files under .agents\skills."
        }
        foreach ($sf in $skillFiles) {
            $raw = Get-Content -LiteralPath $sf.FullName -Raw -Encoding UTF8
            if ($raw -notmatch "(?s)\A---\r?\n.*?name:\s*\S+.*?description:\s*.+?---\r?\n") {
                throw "Invalid or missing YAML frontmatter (name/description) in $($sf.FullName)"
            }
        }

        $docFiles = @("README.md", "CLAUDE.md", "SECURITY.md", "docs\setup-integrations.md", "Templates\Cover-Letter-Template.md")
        foreach ($docRel in $docFiles) {
            $docFull = Join-Path $repoRoot $docRel
            $docDir = Split-Path -Parent $docFull
            $docText = Get-Content -LiteralPath $docFull -Raw -Encoding UTF8
            $linkMatches = [regex]::Matches($docText, '\[[^\]]+\]\(([^)#\s]+)')
            foreach ($m in $linkMatches) {
                $target = $m.Groups[1].Value
                if ($target -match '^(https?://|mailto:)') { continue }
                $resolved = Join-Path $docDir ($target -replace '/', '\')
                if (-not (Test-Path -LiteralPath $resolved)) {
                    throw "Broken relative link '$target' in $docRel"
                }
            }
        }
    }

    # Test 11: Security and privacy hygiene (.gitignore, CI permissions, sandbox, tracked-files secret scan)
    Invoke-TestCase "11. Security & privacy hygiene (.gitignore, CI permissions, sandbox & tracked files)" {
        $gitignoreLines = (Get-Content -LiteralPath (Join-Path $repoRoot ".gitignore") -Encoding UTF8) | ForEach-Object { $_.Trim() }
        $requiredIgnores = @(
            "config.md", "Master-Profile.md", "Pre-Screening-Answers.md",
            ".agents/state/", ".claude/", "*.pdf", "*.rtf", "*.html", "*.htm", ".obsidian/plugins/*/data.json",
            ".env", "*.key", "*.pem", "*credentials*.json", "*token*.json"
        )
        foreach ($rule in $requiredIgnores) {
            if ($gitignoreLines -notcontains $rule) {
                throw "Missing exact line '$rule' in .gitignore"
            }
        }

        $ciYaml = Get-Content -LiteralPath (Join-Path $repoRoot ".github\workflows\ci.yml") -Raw -Encoding UTF8
        if ($ciYaml -notmatch "(?s)permissions:\s*\r?\n\s+contents:\s+read") {
            throw "ci.yml must explicitly enforce least-privilege 'permissions: contents: read'."
        }

        $noSb = "--no-" + "sandbox"
        foreach ($scRel in @(".agents\skills\tailor-cv\scripts\html-to-pdf.ps1", ".agents\skills\tailor-cv\scripts\html-to-pdf.sh")) {
            $scRaw = Get-Content -LiteralPath (Join-Path $repoRoot $scRel) -Raw -Encoding UTF8
            if ($scRaw.Contains($noSb)) {
                throw "Disallowed sandbox-disable flag found in $scRel"
            }
        }

        $secretPatterns = @(
            ("ghp" + "_[A-Za-z0-9]{20,}"),
            ("github" + "_pat_[A-Za-z0-9_]{20,}"),
            ("AIza" + "Sy[A-Za-z0-9_-]{20,}"),
            ("AKIA" + "[0-9A-Z]{16}"),
            ("-----BEGIN" + " (RSA |EC |OPENSSH )?PRIVATE KEY-----"),
            ("eyJ" + "[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{8,}"),
            ("<your-" + "username>"),
            ("\[Your " + "Name\]")
        )

        $filesToScan = @()
        if ((Get-Command git -ErrorAction SilentlyContinue) -and (Test-Path -LiteralPath (Join-Path $repoRoot ".git"))) {
            $tracked = & git -C $repoRoot ls-files
            foreach ($relPath in $tracked) {
                if (-not $relPath) { continue }
                $fullPath = Join-Path $repoRoot ($relPath -replace '/', '\')
                if (Test-Path -LiteralPath $fullPath -PathType Leaf) {
                    $ext = [System.IO.Path]::GetExtension($fullPath).ToLowerInvariant()
                    if ($ext -notin @(".png", ".jpg", ".jpeg", ".pdf", ".webp")) {
                        $filesToScan += $fullPath
                    }
                }
            }
        }
        else {
            $filesToScan = (Get-ChildItem -LiteralPath $repoRoot -Recurse -Force -File | Where-Object {
                $_.FullName -notmatch "\\(\.git|\.claude|\.obsidian|Applications|Companies|Generated-CVs|Skills-Radar)\\" -and
                $_.Name -notin @("config.md", "Master-Profile.md", "Pre-Screening-Answers.md") -and
                $_.Name -notlike ".env*" -and
                $_.Extension -notin @(".png", ".jpg", ".jpeg", ".pdf", ".webp")
            }) | ForEach-Object { $_.FullName }
        }

        foreach ($tfPath in $filesToScan) {
            $txt = Get-Content -LiteralPath $tfPath -Raw -ErrorAction SilentlyContinue
            if (-not $txt) { continue }
            foreach ($pat in $secretPatterns) {
                if ($txt -match $pat) {
                    throw "Disallowed secret/placeholder pattern '$pat' matched in $tfPath"
                }
            }
        }
    }

    # Test 12: Windows setup script (setup.ps1 -Claude) end-to-end and non-overwrite safety
    Invoke-TestCase "12. Windows installer (setup.ps1 -Claude) & non-overwrite safety" {
        $stageDir = Join-Path $tempDir "setup-stage"
        New-Item -ItemType Directory -Force -Path $stageDir | Out-Null
        foreach ($item in @("setup.ps1", "config.example.md", "Master-Profile.example.md", "Pre-Screening-Answers.example.md")) {
            Copy-Item -LiteralPath (Join-Path $repoRoot $item) -Destination (Join-Path $stageDir $item)
        }
        Copy-Item -LiteralPath (Join-Path $repoRoot ".agents") -Destination (Join-Path $stageDir ".agents") -Recurse
        Copy-Item -LiteralPath (Join-Path $repoRoot "examples") -Destination (Join-Path $stageDir "examples") -Recurse

        $setupScript = Join-Path $stageDir "setup.ps1"
        $setupOut = (& $setupScript -Claude *>&1) | Out-String
        if ($setupOut -notmatch "Setup complete\.") {
            throw "setup.ps1 did not complete cleanly:`n$setupOut"
        }
        foreach ($expected in @("config.md", "Master-Profile.md", "Pre-Screening-Answers.md", "Generated-CVs\sample-test.pdf", ".claude\skills\tailor-cv\SKILL.md", ".claude\skills\reply-monitor\SKILL.md")) {
            if (-not (Test-Path -LiteralPath (Join-Path $stageDir $expected) -PathType Leaf)) {
                throw "Expected setup artifact missing: $expected"
            }
        }
        if (-not (Test-Path -LiteralPath (Join-Path $stageDir ".agents\state") -PathType Container)) {
            throw "Expected .agents\state directory to be created by setup.ps1."
        }

        $cfgPath = Join-Path $stageDir "config.md"
        Add-Content -LiteralPath $cfgPath -Value "`n# USER_CUSTOM_SENTINEL" -Encoding UTF8
        $rerunOut = (& $setupScript -Claude -SkipTest *>&1) | Out-String
        $cfgAfter = Get-Content -LiteralPath $cfgPath -Raw -Encoding UTF8
        if ($cfgAfter -notmatch "USER_CUSTOM_SENTINEL") {
            throw "SAFETY FAILURE: setup.ps1 overwrote existing config.md on re-run."
        }
        if ($rerunOut -notmatch "\[SKIP\] config\.md already exists") {
            throw "Expected [SKIP] notice on second setup.ps1 run."
        }
    }
}
finally {
    Remove-Item -LiteralPath $tempDir -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host ""
Write-Host "SUMMARY: $passed passed, $failed failed"
if ($failed -gt 0) {
    exit 1
}
