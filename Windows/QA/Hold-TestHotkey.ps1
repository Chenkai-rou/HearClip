# Start this script in a separate Windows PowerShell process. No hooks or key logging.
[CmdletBinding()]
param([ValidateRange(5,300)][int]$Seconds = 90)
$ErrorActionPreference = 'Stop'
if (-not ('HearClipConflictTest' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class HearClipConflictTest
{
    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool RegisterHotKey(IntPtr hWnd, int id, uint modifiers, uint key);
    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool UnregisterHotKey(IntPtr hWnd, int id);
}
'@
}
$slot = 0x51
if (-not [HearClipConflictTest]::RegisterHotKey([IntPtr]::Zero, $slot, 0x4003, 0x77)) {
    throw 'Ctrl+Alt+F8 is already in use. No hotkey registered by this test.'
}
try {
    Write-Output ("Holding Ctrl+Alt+F8 for {0} seconds. Enable the saved shortcut pair now." -f $Seconds)
    Start-Sleep -Seconds $Seconds
} finally {
    [void][HearClipConflictTest]::UnregisterHotKey([IntPtr]::Zero, $slot)
}
