# Downloads the standalone yt-dlp (folder build) into windows/bundle/yt-dlp,
# where the Windows build picks it up (see windows/CMakeLists.txt).
# Run from anywhere:  powershell -ExecutionPolicy Bypass -File windowsapp\tool\fetch_yt_dlp.ps1
$ErrorActionPreference = 'Stop'
$target = Join-Path $PSScriptRoot '..\windows\bundle\yt-dlp'
$zip = Join-Path $env:TEMP 'yt-dlp_win.zip'

Invoke-WebRequest 'https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp_win.zip' -OutFile $zip
if (Test-Path $target) { Remove-Item $target -Recurse -Force }
New-Item -ItemType Directory -Force $target | Out-Null
Expand-Archive $zip -DestinationPath $target
Remove-Item $zip

# Some releases wrap everything in one folder; flatten it
$exe = Get-ChildItem $target -Recurse -Filter 'yt-dlp.exe' | Select-Object -First 1
if ($exe.DirectoryName -ne (Resolve-Path $target).Path) {
  Get-ChildItem $exe.DirectoryName | Move-Item -Destination $target
}
Write-Host "yt-dlp ready in $target"
