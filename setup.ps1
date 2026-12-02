<#
.SYNOPSIS
    One-command Windows setup for Job Search Agent Skills.
    Safely creates local personal files from templates (never overwrites existing ones),
    checks prerequisites (Chrome/Edge, Poppler or Python pypdf/pymupdf), optionally sets up
    .claude/skills for Claude Code (via Directory Junction with Copy fallback), and runs a
    1-page ATS PDF smoke test.

.PARAMETER Claude
    Link .agents/skills into .claude/skills (via Directory Junction, falling back to Copy)
    for Claude Code slash-command discovery.

.PARAMETER SkipTest
    Skip the sample PDF export smoke test at the end of setup.
#>
param(
    [switch]$Claude,
    [switch]$SkipTest
)

$ErrorActionPreference = "Stop"

$repoRoot = $PSScriptRoot

Write-Host "============================================================"
Write-Host "  Job Search Agent Skills — Windows Quick Setup"
Write-Host "============================================================"
Write-Host ""

# 1. Create local personal files from templates (idempotent — never overwrite!)
Write-Host "[1/4] Preparing local personal files (gitignored)..."
$templates = @(
    @{ Src = "config.example.md"; Dst = "config.md" },
    @{ Src = "Master-Profile.example.md"; Dst = "Master-Profile.md" },
    @{ Src = "Pre-Screening-Answers.example.md"; Dst = "Pre-Screening-Answers.md" }
)

foreach ($pair in $templates) {
    $srcPath = Join-Path $repoRoot $pair.Src
    $dstPath = Join-Path $repoRoot $pair.Dst
    if (-not (Test-Path -LiteralPath $srcPath -PathType Leaf)) {
        throw "Required template not found: $srcPath"
    }
    if (Test-Path -LiteralPath $dstPath -PathType Leaf) {
        Write-Host "  [SKIP] $($pair.Dst) already exists (kept intact)."
    }
    else {
        Copy-Item -LiteralPath $srcPath -Destination $dstPath
        Write-Host "  [OK]   Created $($pair.Dst) from $($pair.Src)"
    }
}

# Ensure working folders exist
foreach ($folder in @("Applications", "Companies", "Generated-CVs", "Skills-Radar")) {
    $folderPath = Join-Path $repoRoot $folder
    if (-not (Test-Path -LiteralPath $folderPath -PathType Container)) {
        New-Item -ItemType Directory -Force -Path $folderPath | Out-Null
    }
}

# 2. Optional Claude Code .claude/skills link (Directory Junction preferred, Copy fallback)
Write-Host ""
Write-Host "[2/4] Agent workspace setup..."
if ($Claude) {
    $skillsSrc = Join-Path $repoRoot ".agents\skills"
    $claudeDir = Join-Path $repoRoot ".claude"
    $claudeSkills = Join-Path $claudeDir "skills"
    if (-not (Test-Path -LiteralPath $claudeDir -PathType Container)) {
        New-Item -ItemType Directory -Force -Path $claudeDir | Out-Null
    }
    if (Test-Path -LiteralPath $claudeSkills) {
        Write-Host "  [SKIP] .claude\skills already exists."
    }
    else {
        try {
            New-Item -ItemType Junction -Path $claudeSkills -Target $skillsSrc | Out-Null
            Write-Host "  [OK]   Linked .claude\skills -> .agents\skills via Junction (live-synced for Claude Code)"
        }
        catch {
            Copy-Item -LiteralPath $skillsSrc -Destination $claudeSkills -Recurse
            Write-Host "  [OK]   Copied .agents\skills -> .claude\skills (for Claude Code; Junction unavailable)"
        }
    }
}
else {
    Write-Host "  [INFO] Using standard .agents\skills + AGENTS.md + CLAUDE.md"
    Write-Host "         (Re-run with -Claude if you want .claude\skills slash commands.)"
}

# 3. Environment & prerequisite checks
Write-Host ""
Write-Host "[3/4] Checking prerequisites..."
$readyForPdf = $true

# Browser check (guard empty LOCALAPPDATA)
$browserCandidates = @(
    "C:\Program Files\Google\Chrome\Application\chrome.exe",
    "C:\Program Files (x86)\Google\Chrome\Application\chrome.exe",
    "C:\Program Files\Microsoft\Edge\Application\msedge.exe",
    "C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe"
)
if ($env:LOCALAPPDATA) {
    $browserCandidates = @(
        "C:\Program Files\Google\Chrome\Application\chrome.exe",
        "C:\Program Files (x86)\Google\Chrome\Application\chrome.exe",
        (Join-Path $env:LOCALAPPDATA "Google\Chrome\Application\chrome.exe"),
        "C:\Program Files\Microsoft\Edge\Application\msedge.exe",
        "C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
        (Join-Path $env:LOCALAPPDATA "Microsoft\Edge\Application\msedge.exe")
    )
}
$browser = $browserCandidates | Where-Object { $_ -and (Test-Path -LiteralPath $_ -PathType Leaf) } | Select-Object -First 1
if (-not $browser) {
    foreach ($cmdName in @("chrome", "msedge")) {
        $found = Get-Command $cmdName -ErrorAction SilentlyContinue
        if ($found -and $found.Source) { $browser = $found.Source; break }
    }
}
if ($browser) {
    Write-Host "  [OK]   Headless browser found: $browser"
}
else {
    Write-Host "  [WARN] Google Chrome / Microsoft Edge not found. Install Chrome or Edge for PDF export."
    $readyForPdf = $false
}

# PDF verifier check (Poppler or Python fitz/pypdf/PyPDF2 — skip WindowsApps stub & try all candidates)
$hasVerifier = $false
if ((Get-Command pdfinfo -ErrorAction SilentlyContinue) -and (Get-Command pdftotext -ErrorAction SilentlyContinue)) {
    Write-Host "  [OK]   ATS PDF verifier found: Poppler (pdfinfo + pdftotext)"
    $hasVerifier = $true
}
else {
    $prevEap = $ErrorActionPreference
    try {
        $ErrorActionPreference = "Continue"
        foreach ($candidate in @("python", "py", "python3")) {
            $cmdObj = Get-Command $candidate -ErrorAction SilentlyContinue
            if (-not $cmdObj -or -not $cmdObj.Source) { continue }
            if ($cmdObj.Source -like "*\WindowsApps\python*.exe") { continue }

            $pyMod = (& $cmdObj.Source -c "import importlib.util as u; print(next((m for m in ('fitz','pypdf','PyPDF2') if u.find_spec(m)), 'NONE'))" 2>$null | Out-String).Trim()
            if ($pyMod -and $pyMod -ne "NONE") {
                Write-Host "  [OK]   ATS PDF verifier found: Python ($pyMod via $candidate)"
                $hasVerifier = $true
                break
            }
        }
    }
    finally {
        $ErrorActionPreference = $prevEap
    }
}
if (-not $hasVerifier) {
    Write-Host "  [WARN] No ATS PDF verifier found (Poppler or Python pypdf/pymupdf)."
    Write-Host "         Install one with:  python -m pip install pypdf"
    $readyForPdf = $false
}

# Optional Antigravity CLIs
$hasGmail = [bool](Get-Command gmail -ErrorAction SilentlyContinue)
$hasSheets = [bool](Get-Command gsheets -ErrorAction SilentlyContinue)
if ($hasGmail) {
    Write-Host "  [OK]   Optional Gmail CLI detected."
}
else {
    Write-Host "  [INFO] Gmail CLI not detected (fine for local-only mode or MCP setup — see docs/setup-integrations.md)."
}
if ($hasSheets) {
    Write-Host "  [OK]   Optional Google Sheets CLI detected."
}
else {
    Write-Host "  [INFO] Google Sheets CLI not detected (set sheets_enabled: false in config.md or connect Sheets MCP)."
}

# 4. Smoke test on examples/sample-cv.html
Write-Host ""
Write-Host "[4/4] Running 1-page ATS PDF smoke test..."
if ($SkipTest) {
    Write-Host "  [SKIP] Smoke test skipped via -SkipTest."
}
elseif (-not $readyForPdf) {
    Write-Host "  [SKIP] Smoke test skipped because browser or PDF verifier is missing above."
}
else {
    $pdfScript = Join-Path $repoRoot ".agents\skills\tailor-cv\scripts\html-to-pdf.ps1"
    $sampleHtml = Join-Path $repoRoot "examples\sample-cv.html"
    $samplePdf = Join-Path $repoRoot "Generated-CVs\sample-test.pdf"
    $out = (& $pdfScript -InputHtml $sampleHtml -OutputPdf $samplePdf *>&1) | Out-String
    if ($out -match "STATUS:\s+OK") {
        Write-Host "  [OK]   Sample 1-page ATS PDF generated & verified: Generated-CVs\sample-test.pdf"
    }
    else {
        throw "Smoke test did not return STATUS: OK.`n$out"
    }
}

Write-Host ""
Write-Host "============================================================"
Write-Host "  Setup Complete! Next steps:"
Write-Host "============================================================"
Write-Host "  1. Open and edit 'config.md' (city, commute radius, hours, sheets_enabled)."
Write-Host "  2. Open and edit 'Master-Profile.md' with ONLY your real verified info."
Write-Host "  3. Open and edit 'Pre-Screening-Answers.md' with your reusable answers."
Write-Host "  4. Open this folder in Antigravity, Claude Code, Cursor, or Codex"
Write-Host "     (and optionally in Obsidian for Graph View)."
Write-Host ""
