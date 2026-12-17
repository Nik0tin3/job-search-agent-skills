<#
.SYNOPSIS
    PowerShell wrapper for .agents/scripts/pre-collect.py (Python 3.8+ stdlib only).
    Skips Microsoft Store WindowsApps python.exe stubs and forwards all arguments.
#>
[CmdletBinding()]
param(
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$ForwardArgs
)

$ErrorActionPreference = "Stop"
$pyScript = Join-Path $PSScriptRoot "pre-collect.py"

if (-not (Test-Path -LiteralPath $pyScript -PathType Leaf)) {
    throw "pre-collect.py not found at $pyScript"
}

$pythonBin = $null
$prevEap = $ErrorActionPreference
try {
    $ErrorActionPreference = "Continue"
    foreach ($candidate in @("python", "python3", "py")) {
        $cmd = Get-Command $candidate -ErrorAction SilentlyContinue
        if (-not $cmd -or -not $cmd.Source) { continue }
        # Skip Microsoft Store App Execution Alias stubs that fail without running Python
        if ($cmd.Source -like "*\WindowsApps\python*.exe") { continue }
        & $cmd.Source -c "import sys; assert sys.version_info >= (3, 8)" 2>$null
        if ($LASTEXITCODE -eq 0) {
            $pythonBin = $cmd.Source
            break
        }
    }
}
finally {
    $ErrorActionPreference = $prevEap
}

if (-not $pythonBin) {
    Write-Error "Python 3.8+ is required to run pre-collect.py (stdlib only, no pip packages needed)."
    exit 1
}

& $pythonBin $pyScript @ForwardArgs
exit $LASTEXITCODE
