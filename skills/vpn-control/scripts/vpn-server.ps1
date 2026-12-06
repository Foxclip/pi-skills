param(
  [Parameter(Mandatory = $true)][string]$Server,   # country name as shown in the app, e.g. "Poland"
  [switch]$Reconnect                               # stay connected after switching
)

# Switch the AmneziaVPN server, fully windowless (UIA only, no foregrounding, no mouse):
#   1. disconnect if connected (Amnezia refuses server changes while connected)
#   2. open the server picker (invoke the country button in the connect bar)
#   3. select the target country — INVOKE, not SelectionItem.Select (Select() does not commit)
#   4. verify the bar now shows the target server
#   5. reconnect if requested
#
# Exit codes: 0 = ok, 1 = step failed, 2 = AmneziaVPN window not found (app not running).

. (Join-Path $PSScriptRoot "vpn-lib.ps1")

$win = Find-AmneziaWindow
if (-not $win) { Write-Output "ERROR: AmneziaVPN window not found (is the app running?)"; exit 2 }

$btn = Get-ConnectBtn $win
if (-not $btn) {
  if (Restore-AmneziaWindow $win) { $btn = Get-ConnectBtn $win }
}
if (-not $btn) { Write-Output "ERROR: connect button not found"; Dump-AmzTree $win; exit 2 }

# --- step 1: disconnect if connected (wait until fully down before touching the picker;
# mid-transition is what makes the picker stick open)
if ($btn.Current.Name -match '^Connected$') {
  Write-Output "disconnected (was: $($btn.Current.Name))"
  Invoke-AmzEl $btn
  $ok = Wait-AmzState $win { $b = Get-ConnectBtn $win; $b -and $b.Current.Name -match '^Connect$' } 90
  if (-not $ok) { Write-Output "ERROR: did not fully disconnect within 90s"; exit 1 }
  Write-Output "now: Connect"
}

# --- step 2: open the server picker via the country button in the connect bar.
# If the first invoke doesn't open the picker (stuck view), reset via the Home tab and retry once.
$targetRadio = $null
for ($attempt = 1; $attempt -le 2 -and -not $targetRadio; $attempt++) {
  $srvBtn = Get-ServerBtn $win
  if (-not $srvBtn) { Write-Output "ERROR: server button not found"; Dump-AmzTree $win; exit 1 }
  Write-Output "opening picker via server button '$($srvBtn.Current.Name)'"
  Invoke-AmzEl $srvBtn
  $targetRadio = Wait-AmzState $win { Get-CountryItem $win $Server } 10
  if (-not $targetRadio) {
    Write-Output "picker did not open; resetting view via Home tab"
    $homeTab = Find-AmzEl $win { param($e) $e.Current.ControlType.ProgrammaticName -eq 'ControlType.TabItem' -and $e.Current.Name -eq 'Home' }
    if ($homeTab) { Invoke-AmzEl $homeTab; Start-Sleep -Seconds 2 }
  }
}
if (-not $targetRadio) { Write-Output "ERROR: server '$Server' not found in picker (check the country name)"; exit 1 }

# --- step 3: select target server.
# IMPORTANT: SelectionItemPattern.Select() marks the item but does NOT commit it in this app —
# InvokePattern.Invoke() is what commits (picker closes, bar updates). Invoke first, Select as fallback.
$committed = $false
try {
  Invoke-AmzEl $targetRadio
  Write-Output "invoked '$Server' list item"
} catch {
  Write-Output "invoke failed ($_); trying SelectionItemPattern"
  try {
    $targetRadio.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select()
  } catch { Write-Output "ERROR: cannot select '$Server'"; exit 1 }
}
$committed = Wait-AmzState $win { $srv = Get-ServerBtn $win; $srv -and $srv.Current.Name -eq $Server } 15
if (-not $committed) { Write-Output "ERROR: selection not committed (picker stuck?)"; Dump-AmzTree $win; exit 1 }
Write-Output "bar shows '$Server'"

# --- step 4: reconnect if requested
if ($Reconnect) {
  $btn = Get-ConnectBtn $win
  if (-not $btn) { Write-Output "ERROR: connect button gone before reconnect"; exit 1 }
  Invoke-AmzEl $btn
  $up = Wait-AmzState $win { $b = Get-ConnectBtn $win; $b -and $b.Current.Name -match '^Connected$' } 90
  if (-not $up) { Write-Output "ERROR: did not reconnect within 90s"; exit 1 }
  Write-Output "reconnected to $Server"
  exit 0
}
Write-Output "DONE (disconnected, server=$Server)"
exit 0