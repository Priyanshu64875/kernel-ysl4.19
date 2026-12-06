[CmdletBinding()]
param(
    [string]$DistroName = "Ubuntu-24.04"
)

$ErrorActionPreference = "Stop"
$RepoDir = Split-Path -Parent $MyInvocation.MyCommand.Path

Write-Host "=== Redmi Y2 (ysl) Offline Kernel Build Setup ===" -ForegroundColor Cyan

# Check WSL availability and installed distributions
$prevEap = $ErrorActionPreference
$ErrorActionPreference = "Continue"
$wslOutput = (& wsl.exe --list --quiet 2>&1 | Out-String)
$wslExit = $LASTEXITCODE
$ErrorActionPreference = $prevEap
$hasDistro = $false
$targetDistro = $null

if ($wslExit -eq 0) {
    foreach ($line in ($wslOutput -split "`r?`n")) {
        $clean = ($line -replace "`0", "").Trim()
        if ($clean -match "Ubuntu") {
            $hasDistro = $true
            $targetDistro = $clean
            break
        }
    }
}

if (-not $hasDistro) {
    Write-Host "[!] No Ubuntu WSL2 distribution detected on this PC." -ForegroundColor Yellow
    Write-Host "    Windows requires WSL2 (Ubuntu Linux) once to run the offline kernel compiler cleanly." -ForegroundColor Gray
    Write-Host ""
    $ans = Read-Host "Install $DistroName via wsl.exe now? (Y/N)"
    if ($ans -match '^[Yy]') {
        Write-Host "[+] Launching: wsl --install -d $DistroName" -ForegroundColor Green
        & wsl.exe --install -d $DistroName
        Write-Host ""
        Write-Host "[IMPORTANT] If Windows installed WSL features for the first time, REBOOT your PC," -ForegroundColor Yellow
        Write-Host "complete the Ubuntu username/password prompt, then run .\setup_offline_wsl.ps1 again!" -ForegroundColor Yellow
        exit 0
    } else {
        Write-Host "Aborted. Run 'wsl --install -d $DistroName' in an Administrator PowerShell, reboot, then re-run this script."
        exit 1
    }
}

Write-Host "[+] Found WSL Ubuntu distro: $targetDistro" -ForegroundColor Green

# Convert Windows path to WSL /mnt/... path and run one-time offline cache setup
$repoWsl = (& wsl.exe -d $targetDistro wslpath -u "$RepoDir").Trim()
if (-not $repoWsl) {
    throw "Failed to resolve WSL path for $RepoDir"
}

Write-Host "[+] Preparing Linux dependencies, ZyC Clang 12, and AnyKernel3 cache inside $targetDistro..." -ForegroundColor Cyan
& wsl.exe -d $targetDistro bash -lc "export WIN_REPO_DIR='$repoWsl'; dos2unix -q '$repoWsl/offline_compile.sh' '$repoWsl/build_ysl.sh' 2>/dev/null || sed -i 's/\r$//' '$repoWsl/offline_compile.sh' '$repoWsl/build_ysl.sh'; bash '$repoWsl/offline_compile.sh' --setup"

if ($LASTEXITCODE -ne 0) {
    throw "Offline WSL setup failed with exit code $LASTEXITCODE."
}

Write-Host ""
Write-Host "[OK] Setup finished! You can now compile anytime with ZERO internet using:" -ForegroundColor Green
Write-Host "     .\compile_offline.bat" -ForegroundColor White
Write-Host "     .\compile_offline.bat NonKSU" -ForegroundColor White
