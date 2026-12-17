<#
.SYNOPSIS
    Exports a self-contained single-column HTML CV to a 1-page ATS-friendly PDF
    via headless Google Chrome or Microsoft Edge, and verifies page count + selectable text.

.PARAMETER InputHtml
    Path to the local .html / .htm CV file (must be self-contained static HTML+CSS only).

.PARAMETER OutputPdf
    Destination path for the generated .pdf file.

.PARAMETER SkipVerification
    Optional switch to skip automated page-count and selectable-text verification
    when neither Poppler (pdfinfo/pdftotext) nor Python (pymupdf/pypdf) is installed.
#>
param(
    [Parameter(Mandatory = $true)]
    [string]$InputHtml,

    [Parameter(Mandatory = $true)]
    [string]$OutputPdf,

    [switch]$SkipVerification
)

$ErrorActionPreference = "Stop"

# 1. Validate paths (prevent quote/control-char argument injection on PowerShell 7+ & enforce extensions)
foreach ($pair in @(@("InputHtml", $InputHtml), @("OutputPdf", $OutputPdf))) {
    if ($pair[1] -match '["\x00-\x1F]') {
        throw "SECURITY CHECK FAILED: $($pair[0]) contains disallowed quote or control characters."
    }
}

if (-not (Test-Path -LiteralPath $InputHtml -PathType Leaf)) {
    throw "Input HTML not found: $InputHtml"
}

$resolvedHtml = (Resolve-Path -LiteralPath $InputHtml).Path
if ($resolvedHtml -match '["\x00-\x1F]') {
    throw "SECURITY CHECK FAILED: Resolved input path contains disallowed quote or control characters."
}

$ext = [System.IO.Path]::GetExtension($resolvedHtml).ToLowerInvariant()
if ($ext -ne ".html" -and $ext -ne ".htm") {
    throw "Input file must have a .html or .htm extension (got '$ext')."
}

$resolvedPdf = [System.IO.Path]::GetFullPath($OutputPdf)
if ($resolvedPdf -match '["\x00-\x1F]') {
    throw "SECURITY CHECK FAILED: Resolved output path contains disallowed quote or control characters."
}

$pdfExt = [System.IO.Path]::GetExtension($resolvedPdf).ToLowerInvariant()
if ($pdfExt -ne ".pdf") {
    throw "Output file must have a .pdf extension (got '$pdfExt')."
}

# Static HTML security check (collapse newlines so multiline tags are caught; allow clickable <a href="https://...">)
$htmlContent = Get-Content -LiteralPath $resolvedHtml -Raw -Encoding UTF8
$normalizedHtml = $htmlContent -replace "\r|\n", " "
$htmlBlockPatterns = @(
    '(?i)<\s*(script|iframe|object|embed|img|link|svg|base|form|video|audio|source|picture|applet|frame|frameset)\b',
    '(?i)<\s*meta\b[^>]*\bhttp-equiv\s*=',
    '(?i)<[^>]*\s+on[a-z]{2,}\s*=',
    '(?i)<[^>]*\s+src(?:set)?\s*=',
    '(?i)<[^>]*\b(?:javascript|vbscript|data|file)\s*:',
    '(?i)@import\b',
    '(?i)\burl\s*\('
)
foreach ($blockPat in $htmlBlockPatterns) {
    if ($normalizedHtml -match $blockPat) {
        throw "SECURITY CHECK FAILED: Input HTML contains disallowed active, embedded, or external-resource content (e.g., <script>, <iframe>, <img>, <link>, <svg>, <meta http-equiv>, inline on*= handler, src=, javascript:/data:/file: URI, CSS @import, or CSS url()). CV HTML must be self-contained static HTML+CSS only."
    }
}

$outDir = Split-Path -Parent $resolvedPdf
if ($outDir -and -not (Test-Path -LiteralPath $outDir)) {
    New-Item -ItemType Directory -Force -Path $outDir | Out-Null
}

# 2. Locate headless-capable Chromium browser (Chrome preferred, Edge fallback)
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
        if ($found -and $found.Source) {
            $browser = $found.Source
            break
        }
    }
}
if (-not $browser) {
    throw "Neither Google Chrome nor Microsoft Edge was found for headless PDF export."
}

# 3. Export PDF using an isolated temporary browser profile (sandbox enabled)
$fileUri = ([System.Uri]$resolvedHtml).AbsoluteUri
$tempProfile = Join-Path ([System.IO.Path]::GetTempPath()) ("cv-pdf-" + [Guid]::NewGuid().ToString("N"))
if ($tempProfile -match '["\x00-\x1F]') {
    throw "SECURITY CHECK FAILED: Temporary profile path contains disallowed characters."
}
New-Item -ItemType Directory -Force -Path $tempProfile | Out-Null

try {
    # Quote path-bearing arguments safely so paths with spaces work reliably on PowerShell 5.1 & 7+
    $argString = @(
        "--headless=new",
        "--disable-gpu",
        "--disable-extensions",
        "--disable-background-networking",
        "--no-first-run",
        "--no-default-browser-check",
        "--user-data-dir=`"$tempProfile`"",
        "--no-pdf-header-footer",
        "--print-to-pdf=`"$resolvedPdf`"",
        "`"$fileUri`""
    ) -join " "

    $proc = Start-Process -FilePath $browser -ArgumentList $argString -NoNewWindow -PassThru -Wait
    if ($proc.ExitCode -ne 0) {
        throw "Browser PDF export exited with code $($proc.ExitCode)."
    }
}
finally {
    Remove-Item -LiteralPath $tempProfile -Recurse -Force -ErrorAction SilentlyContinue
}

if (-not (Test-Path -LiteralPath $resolvedPdf -PathType Leaf)) {
    throw "PDF was not generated at: $resolvedPdf"
}

$pdfInfo = Get-Item -LiteralPath $resolvedPdf
if ($pdfInfo.Length -lt 1000) {
    throw "Generated PDF appears empty or corrupted ($($pdfInfo.Length) bytes)."
}

# 4. Verify strictly 1 page & selectable ATS-readable text (consistent non-whitespace char count)
$pageCount = $null
$extractedChars = $null
$verifierUsed = "none"

if (-not $SkipVerification) {
    $prevEap = $ErrorActionPreference
    try {
        $ErrorActionPreference = "Continue"

        if (Get-Command pdfinfo -ErrorAction SilentlyContinue) {
            $infoOut = & pdfinfo $resolvedPdf 2>$null | Out-String
            if ($infoOut -match "Pages:\s+(\d+)") {
                $pageCount = [int]$Matches[1]
                $verifierUsed = "poppler"
            }
        }
        if (Get-Command pdftotext -ErrorAction SilentlyContinue) {
            $txtOut = & pdftotext $resolvedPdf - 2>$null | Out-String
            if ($LASTEXITCODE -eq 0) {
                $extractedChars = ($txtOut -replace "\s+", "").Length
                if ($verifierUsed -eq "none") { $verifierUsed = "poppler" }
            }
        }

        if ($null -eq $pageCount -or $null -eq $extractedChars) {
            $tempPy = Join-Path ([System.IO.Path]::GetTempPath()) ("cv-verify-" + [Guid]::NewGuid().ToString("N") + ".py")
            $pyScript = @'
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
'@
            try {
                Set-Content -LiteralPath $tempPy -Value $pyScript -Encoding UTF8
                foreach ($candidate in @("python", "py", "python3")) {
                    $cmdObj = Get-Command $candidate -ErrorAction SilentlyContinue
                    if (-not $cmdObj -or -not $cmdObj.Source) { continue }
                    # Skip Microsoft Store App Execution Alias stub
                    if ($cmdObj.Source -like "*\WindowsApps\python*.exe") { continue }

                    $pyResult = (& $cmdObj.Source $tempPy $resolvedPdf 2>$null | Out-String).Trim()
                    if ($pyResult -and $pyResult -ne "NONE" -and $pyResult -match "^([^|]+)\|(\d+)\|(\d+)$") {
                        $verifierUsed = $Matches[1]
                        if ($null -eq $pageCount) { $pageCount = [int]$Matches[2] }
                        if ($null -eq $extractedChars) { $extractedChars = [int]$Matches[3] }
                        break
                    }
                }
            }
            finally {
                Remove-Item -LiteralPath $tempPy -Force -ErrorAction SilentlyContinue
            }
        }
    }
    finally {
        $ErrorActionPreference = $prevEap
    }
}

Write-Host "PDF_PATH: $resolvedPdf"
Write-Host "SIZE_BYTES: $($pdfInfo.Length)"
Write-Host "BROWSER: $browser"
Write-Host "VERIFIER: $verifierUsed"
Write-Host "PAGES: $pageCount"
Write-Host "SELECTABLE_TEXT_CHARS: $extractedChars"

if ($SkipVerification) {
    Write-Host "STATUS: GENERATED (automated ATS verification skipped via -SkipVerification)"
    exit 0
}

if ($null -eq $pageCount -or $null -eq $extractedChars) {
    throw "VERIFICATION TOOL MISSING: Install Poppler (pdfinfo/pdftotext) or Python 'pymupdf'/'pypdf' to run automated 1-page & ATS text checks, or pass -SkipVerification to verify manually."
}

if ($pageCount -ne 1) {
    throw "ATS 1-PAGE CHECK FAILED: Generated PDF has $pageCount pages (expected strictly 1). Tighten CSS spacing/margins or wording and regenerate."
}

if ($extractedChars -lt 100) {
    throw "ATS TEXT CHECK FAILED: Extracted selectable text too short ($extractedChars chars)."
}

Write-Host "STATUS: OK (1 page, ATS-friendly selectable text verified)"
