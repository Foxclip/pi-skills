param([ValidateSet("on","off","status")][string]$Mode = "status")

# Toggle the AmneziaVPN desktop app's VPN via UI Automation.
# Requires the AmneziaVPN GUI (AmneziaVPN.exe) to be running.
# Exit codes: 0 = OK, 1 = state not reached in time, 2 = app window not found.

. (Join-Path $PSScriptRoot "vpn-lib.ps1")

$win = Find-AmneziaWindow
if (-not $win) { Write-Output "ERROR: AmneziaVPN window not found (is the app running?)"; exit 2 }

$btn = Get-ConnectBtn $win
if (-not $btn) {
  # A minimized window hides its children from UIA — restore and retry once.
  if (Restore-AmneziaWindow $win) { $btn = Get-ConnectBtn $win }
}
if (-not $btn) { Write-Output "ERROR: connect button not found"; Dump-AmzTree $win; exit 2 }

$name = $btn.Current.Name
$connected = ($name -match "Connected")

if ($Mode -eq "status") { Write-Output $name; exit 0 }

$wantOn = ($Mode -eq "on")
if ($wantOn -eq $connected) {
  Write-Output "already $name"
  exit 0
}

Invoke-AmzEl $btn

$target = if ($wantOn) { '^Connected$' } else { '^Connect$' }
$ok = Wait-AmzState $win { $b = Get-ConnectBtn $win; $b -and $b.Current.Name -match $target } 45
if ($ok) { Write-Output (Get-ConnectBtn $win).Current.Name; exit 0 }
$last = (Get-ConnectBtn $win).Current.Name
Write-Output "ERROR: VPN did not reach '$Mode' state within 45s (last button name: '$last')"
exit 1