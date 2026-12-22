# Run in Windows PowerShell from the source tree after a normal installation.
[CmdletBinding()]
param([string] $InstallDir = (Join-Path $env:LOCALAPPDATA 'Programs\HearClip'))
$ErrorActionPreference = "Stop"
if (-not [Environment]::Is64BitOperatingSystem) { throw 'Windows x64 is required.' }
$manifest = Join-Path $PSScriptRoot 'payload.sha256'
$count = 0
$fail = @()
foreach ($line in Get-Content -LiteralPath $manifest -Encoding UTF8) {
    if ($line -notmatch '^([a-f0-9]{64})  (.+)$') { throw 'Malformed payload checksum line.' }
    $expected = $Matches[1]
    $name = $Matches[2]
    if ($name -match '(^[\\/]|:|(^|[\\/])\.\.([\\/]|$))') { throw 'Unsafe relative path.' }
    $file = Join-Path $InstallDir $name
    if (-not (Test-Path -LiteralPath $file -PathType Leaf) -or
        (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne $expected) { $fail += $name }
    $count++
}
if ($count -lt 1 -or $fail.Count -gt 0) { throw ("Missing or changed files: " + ($fail -join ', ')) }
if (-not (Test-Path -LiteralPath (Join-Path $InstallDir 'Uninstall.exe'))) { throw 'Uninstaller is absent.' }
$key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\HearClip'
$entry = Get-ItemProperty -LiteralPath $key
if ($entry.InstallLocation -ne $InstallDir) { throw 'Wrong installation path in uninstall registry.' }
Write-Output ("PASS installed payload ({0} files), uninstall entry, version {1}" -f $count, $entry.DisplayVersion)
Write-Output 'This check does not test WASAPI or speech. Run the separate two-tone test in the app.'
