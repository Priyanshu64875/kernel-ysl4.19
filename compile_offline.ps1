[CmdletBinding()]
param(
    [ValidateSet("KSU", "NonKSU")]
    [string]$Variant = "KSU",
    [switch]$Clean,
    [switch]$Setup
)

$ErrorActionPreference = "Stop"
$RepoDir = Split-Path -Parent $MyInvocation.MyCommand.Path

if ($Setup) {
    & (Join-Path $RepoDir "setup_offline_wsl.ps1")
    exit $LASTEXITCODE
}

$prevEap = $ErrorActionPreference
$ErrorActionPreference = "Continue"
$wslOutput = (& wsl.exe --list --quiet 2>&1 | Out-String)
$wslExit = $LASTEXITCODE
$ErrorActionPreference = $prevEap
$targetDistro = $null
if ($wslExit -eq 0) {
    foreach ($line in ($wslOutput -split "`r?`n")) {
        $clean = ($line -replace "`0", "").Trim()
        if ($clean -match "Ubuntu") {
            $targetDistro = $clean
            break
        }
    }
}

if (-not $targetDistro) {
    Write-Host "[!] WSL Ubuntu is not installed yet on this PC." -ForegroundColor Red
    Write-Host "    Run .\setup_offline_wsl.ps1 once (online) to install Ubuntu + cache Clang & AnyKernel3." -ForegroundColor Yellow
    exit 1
}

$repoWsl = (& wsl.exe -d $targetDistro wslpath -u "$RepoDir").Trim()
if (-not $repoWsl) {
    throw "Failed to convert '$RepoDir' to a WSL path."
}

$cleanArg = if ($Clean) { "--clean" } else { "" }
Write-Host "[+] Compiling $Variant offline using WSL ($targetDistro)..." -ForegroundColor Cyan

& wsl.exe -d $targetDistro bash -lc "export WIN_REPO_DIR='$repoWsl'; sed -i 's/\r$//' '$repoWsl/offline_compile.sh' '$repoWsl/build_ysl.sh'; bash '$repoWsl/offline_compile.sh' '$Variant' '$cleanArg'"

if ($LASTEXITCODE -ne 0) {
    Write-Host "[!] Build failed! Check $RepoDir\builds\build-$Variant.log for details." -ForegroundColor Red
    exit $LASTEXITCODE
}

Write-Host ""
Write-Host "[OK] Flashable zip(s) saved in: $RepoDir\builds\" -ForegroundColor Green
Get-ChildItem -Path (Join-Path $RepoDir "builds") -Filter "*.zip" | Select-Object Name, Length, LastWriteTime
