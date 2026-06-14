#requires -Version 5.0
# Fetches ffmpeg.exe and ffprobe.exe from gyan.dev's "release-essentials"
# build and places them under assets/bin/. Run from any directory; the
# script resolves paths relative to itself.
#
# Usage (from PowerShell):
#   .\scripts\fetch_ffmpeg_windows.ps1
#
# Re-running is a no-op if both binaries are already present.

$ErrorActionPreference = 'Stop'

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot  = Split-Path -Parent $scriptDir
$assetsBin = Join-Path $repoRoot 'assets\bin'
$ffmpeg    = Join-Path $assetsBin 'ffmpeg.exe'
$ffprobe   = Join-Path $assetsBin 'ffprobe.exe'

if ((Test-Path $ffmpeg) -and (Test-Path $ffprobe)) {
    Write-Host "ffmpeg.exe and ffprobe.exe already present in assets\bin\, nothing to do."
    exit 0
}

if (-not (Test-Path $assetsBin)) {
    New-Item -ItemType Directory -Path $assetsBin | Out-Null
}

$url = 'https://www.gyan.dev/ffmpeg/builds/ffmpeg-release-essentials.zip'
$tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("havok_ffmpeg_" + [guid]::NewGuid().ToString('N'))
$zip = "$tmp.zip"

Write-Host "Downloading $url ..."
# TLS 1.2 for older PowerShell on Windows
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
Invoke-WebRequest -Uri $url -OutFile $zip -UseBasicParsing

Write-Host "Extracting ..."
Expand-Archive -Path $zip -DestinationPath $tmp -Force

# Archive layout: ffmpeg-<version>-essentials_build\bin\{ffmpeg,ffprobe,ffplay}.exe
$srcFfmpeg  = Get-ChildItem -Path $tmp -Recurse -Filter 'ffmpeg.exe'  | Select-Object -First 1
$srcFfprobe = Get-ChildItem -Path $tmp -Recurse -Filter 'ffprobe.exe' | Select-Object -First 1

if (-not $srcFfmpeg -or -not $srcFfprobe) {
    throw "Could not locate ffmpeg.exe/ffprobe.exe inside extracted archive at $tmp"
}

Copy-Item $srcFfmpeg.FullName  $ffmpeg  -Force
Copy-Item $srcFfprobe.FullName $ffprobe -Force

Remove-Item $zip -Force
Remove-Item $tmp -Recurse -Force

$ffmpegSize  = [math]::Round((Get-Item $ffmpeg).Length  / 1MB, 1)
$ffprobeSize = [math]::Round((Get-Item $ffprobe).Length / 1MB, 1)
Write-Host "Wrote assets\bin\ffmpeg.exe  ($ffmpegSize MB)"
Write-Host "Wrote assets\bin\ffprobe.exe ($ffprobeSize MB)"
Write-Host "Done."
