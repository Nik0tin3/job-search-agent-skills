<#
.SYNOPSIS
    Converts an .rtf document (such as a transcript or certificate) to .pdf on Windows.
    Uses Microsoft Word COM automation (headless) when installed, falling back
    automatically to LibreOffice (soffice.exe --headless --convert-to pdf).

.PARAMETER InputRtf
    Path to the source .rtf file.

.PARAMETER OutputPdf
    Destination .pdf path.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$InputRtf,

    [Parameter(Mandatory = $true)]
    [string]$OutputPdf
)

$ErrorActionPreference = "Stop"

foreach ($rawPath in @($InputRtf, $OutputPdf)) {
    if ($rawPath -match '["\x00-\x1F]') {
        throw "SECURITY CHECK FAILED: Path contains disallowed quote or control character."
    }
}

if (-not (Test-Path -LiteralPath $InputRtf -PathType Leaf)) {
    throw "Input RTF file not found: $InputRtf"
}

$resolvedIn = (Resolve-Path -LiteralPath $InputRtf).Path
if ([System.IO.Path]::GetExtension($resolvedIn).ToLowerInvariant() -ne ".rtf") {
    throw "Input file must have a .rtf extension: $resolvedIn"
}

$resolvedOut = [System.IO.Path]::GetFullPath($OutputPdf)
if ([System.IO.Path]::GetExtension($resolvedOut).ToLowerInvariant() -ne ".pdf") {
    throw "Output path must have a .pdf extension: $resolvedOut"
}

$outDir = Split-Path -Parent $resolvedOut
if ($outDir -and (-not (Test-Path -LiteralPath $outDir -PathType Container))) {
    New-Item -ItemType Directory -Force -Path $outDir | Out-Null
}

# 1) Try Microsoft Word COM automation first
$wordConverted = $false
$wordApp = $null
$doc = $null
try {
    $wordApp = New-Object -ComObject Word.Application
    $wordApp.Visible = $false
    $wordApp.DisplayAlerts = 0
    # Open(FileName, ConfirmConversions=false, ReadOnly=true)
    $doc = $wordApp.Documents.Open($resolvedIn, $false, $true)
    # wdFormatPDF = 17
    $doc.SaveAs2($resolvedOut, 17)
    $wordConverted = $true
}
catch {
    Write-Verbose "Word COM unavailable ($($_.Exception.Message)); attempting LibreOffice fallback."
}
finally {
    if ($doc) {
        try { $doc.Close($false) } catch { Write-Verbose "Ignoring doc close error." }
        [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($doc)
    }
    if ($wordApp) {
        try { $wordApp.Quit() } catch { Write-Verbose "Ignoring Word quit error." }
        [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($wordApp)
    }
}

if ($wordConverted -and (Test-Path -LiteralPath $resolvedOut -PathType Leaf) -and ((Get-Item -LiteralPath $resolvedOut).Length -gt 0)) {
    Write-Output "PDF:    $resolvedOut"
    Write-Output "STATUS: OK (RTF converted via Microsoft Word COM)"
    exit 0
}

# 2) Fallback: LibreOffice headless
$sofficeCandidates = @(
    "C:\Program Files\LibreOffice\program\soffice.exe",
    "C:\Program Files (x86)\LibreOffice\program\soffice.exe"
)
$soffice = $sofficeCandidates | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
if (-not $soffice) {
    $cmd = Get-Command soffice -ErrorAction SilentlyContinue
    if ($cmd -and $cmd.Source) { $soffice = $cmd.Source }
}
if (-not $soffice) {
    throw "Neither Microsoft Word COM nor LibreOffice (soffice.exe) was found. Install Microsoft Word or LibreOffice to convert .rtf to .pdf."
}

$workDir = Join-Path ([System.IO.Path]::GetTempPath()) ("rtf-to-pdf-" + [Guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Force -Path $workDir | Out-Null
try {
    $proc = Start-Process -FilePath $soffice -ArgumentList @("--headless", "--norestore", "--convert-to", "pdf", "--outdir", $workDir, $resolvedIn) -Wait -PassThru -WindowStyle Hidden
    if ($proc.ExitCode -ne 0) {
        throw "LibreOffice exited with code $($proc.ExitCode)."
    }
    $generated = Get-ChildItem -LiteralPath $workDir -Filter "*.pdf" -File | Select-Object -First 1
    if (-not $generated -or $generated.Length -eq 0) {
        throw "LibreOffice conversion did not produce a non-empty PDF."
    }
    Move-Item -LiteralPath $generated.FullName -Destination $resolvedOut -Force
    Write-Output "PDF:    $resolvedOut"
    Write-Output "STATUS: OK (RTF converted via LibreOffice headless)"
}
finally {
    Remove-Item -LiteralPath $workDir -Recurse -Force -ErrorAction SilentlyContinue
}
