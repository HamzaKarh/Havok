# Build and install Havok on Windows (user-level, no admin).
#
# Usage:
#   .\install.ps1              # build release and install
#   .\install.ps1 -SkipBuild   # install from existing build\windows\x64\runner\Release\
#   .\install.ps1 -Uninstall   # remove everything this script installed
#
# If PowerShell blocks the script, run once in an admin shell:
#   Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned

[CmdletBinding()]
param(
    [switch]$SkipBuild,
    [switch]$Uninstall
)

$ErrorActionPreference = 'Stop'

$AppName    = 'havok'
$AppDisplay = 'Havok'
$AppExe     = 'havok.exe'

$ScriptDir   = Split-Path -Parent $MyInvocation.MyCommand.Path
$BundleSrc   = Join-Path $ScriptDir 'build\windows\x64\runner\Release'
$InstallDir  = Join-Path $env:LOCALAPPDATA "Programs\$AppDisplay"
$InstallExe  = Join-Path $InstallDir $AppExe
$StartMenu   = Join-Path $env:APPDATA  'Microsoft\Windows\Start Menu\Programs'
$ShortcutLnk = Join-Path $StartMenu    "$AppDisplay.lnk"
$UninstKey   = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\$AppDisplay"

function Write-Step($msg) { Write-Host "==> $msg" -ForegroundColor Cyan }
function Write-Warn($msg) { Write-Host "!!  $msg" -ForegroundColor Yellow }
function Die($msg)        { Write-Host "xx  $msg" -ForegroundColor Red; exit 1 }

function New-Shortcut {
    param([string]$LnkPath, [string]$TargetExe, [string]$WorkDir)
    $shell = New-Object -ComObject WScript.Shell
    $sc = $shell.CreateShortcut($LnkPath)
    $sc.TargetPath       = $TargetExe
    $sc.WorkingDirectory = $WorkDir
    $sc.IconLocation     = "$TargetExe,0"
    $sc.Description      = "$AppDisplay - Matrix client"
    $sc.Save()
}

if ($Uninstall) {
    Write-Step "Removing $InstallDir"
    if (Test-Path $InstallDir) { Remove-Item -Recurse -Force $InstallDir }

    Write-Step "Removing Start Menu shortcut"
    if (Test-Path $ShortcutLnk) { Remove-Item -Force $ShortcutLnk }

    Write-Step "Removing uninstall registry entry"
    if (Test-Path $UninstKey) { Remove-Item -Recurse -Force $UninstKey }

    Write-Step "Uninstall complete."
    exit 0
}

if (-not $SkipBuild) {
    if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
        Die "flutter not found on PATH"
    }
    Push-Location $ScriptDir
    try {
        Write-Step "Fetching dependencies"
        flutter pub get
        if ($LASTEXITCODE -ne 0) { Die "flutter pub get failed" }

        Write-Step "Building Windows release"
        flutter build windows --release
        if ($LASTEXITCODE -ne 0) { Die "flutter build windows failed" }
    } finally {
        Pop-Location
    }
}

$BuiltExe = Join-Path $BundleSrc $AppExe
if (-not (Test-Path $BuiltExe)) {
    Die "Build output not found at $BuiltExe"
}

Write-Step "Installing bundle to $InstallDir"
if (Test-Path $InstallDir) { Remove-Item -Recurse -Force $InstallDir }
New-Item -ItemType Directory -Force -Path $InstallDir | Out-Null
Copy-Item -Recurse -Force "$BundleSrc\*" $InstallDir

Write-Step "Creating Start Menu shortcut at $ShortcutLnk"
New-Item -ItemType Directory -Force -Path $StartMenu | Out-Null
New-Shortcut -LnkPath $ShortcutLnk -TargetExe $InstallExe -WorkDir $InstallDir

Write-Step "Registering uninstaller entry (Apps & features)"
New-Item -Path $UninstKey -Force | Out-Null
$pwsh = (Get-Command powershell).Source
$uninstCmd = "`"$pwsh`" -ExecutionPolicy Bypass -File `"$ScriptDir\install.ps1`" -Uninstall"
Set-ItemProperty $UninstKey -Name 'DisplayName'     -Value $AppDisplay
Set-ItemProperty $UninstKey -Name 'DisplayIcon'     -Value "$InstallExe,0"
Set-ItemProperty $UninstKey -Name 'InstallLocation' -Value $InstallDir
Set-ItemProperty $UninstKey -Name 'Publisher'       -Value 'dev.hamzakarhat'
Set-ItemProperty $UninstKey -Name 'UninstallString' -Value $uninstCmd
Set-ItemProperty $UninstKey -Name 'NoModify'        -Value 1 -Type DWord
Set-ItemProperty $UninstKey -Name 'NoRepair'        -Value 1 -Type DWord

Write-Step "$AppDisplay installed."
Write-Host "    Launch from the Start Menu, or run: `"$InstallExe`""
Write-Host "    Uninstall via Settings > Apps, or:  .\install.ps1 -Uninstall"
Write-Host ""
Write-Warn "Soundboard transcoding needs ffmpeg. To bundle it, run:"
Write-Host "       .\scripts\fetch_ffmpeg_windows.ps1   (before install)"
Write-Host "    Otherwise Havok falls back to ffmpeg on PATH if present."
